# Copyright (C) 2026 Eggdrop Scripts Project
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

# nickserv.tcl — DalNet NickServ auto-identify for Eggdrop
#
# Identifies the bot to DalNet NickServ on connect and whenever
# NickServ requests identification. Optional GHOST recovery if the
# registered nick is taken. Re-identifies after a netsplit heals.
#
# PING-OUT FIX
# ------------
# The original raw-433 handler re-sent NICK on every "nickname in use"
# reply AND stacked a fresh NICK + IDENTIFY timer each time. If the nick
# stayed taken (a real user holding it, a wrong GHOST password, or a fight
# with Eggdrop's own keep-nick), that became an unbounded, accelerating
# NICK/GHOST/IDENTIFY burst — which the server killed as excess flood or
# let time out. Recovery is now single-flight (one attempt in flight at a
# time), capped per connection, and self-terminating.
#
# NETSPLIT RE-IDENTIFY
# --------------------
# When servers split and rejoin, services can drop our identified state and
# our nick can end up held by a ghost from the other side. We detect the
# netsplit QUIT signature (a quit message that is exactly two server names),
# and after a short settle delay re-identify once and re-arm nick recovery.
# It's debounced (one re-identify per split burst) and reuses the same bounded
# recovery path, so it can never turn into the flood described above.
#
# SPOOFING FIX
# ------------
# The notice handler used to trust any sender whose *nick* was "NickServ".
# A user who grabbed that nick could send fake "type /identify" notices and
# poke the bot's identify logic. We now also verify the sender's host matches
# the configured services host before acting on a notice.

namespace eval nickserv {
    # ---------------- Configuration ----------------
    # HARDENED: these were all `variable name value`, which only applies
    # its initial value the FIRST time the variable is created -- a
    # .rehash re-sources this whole file, and since every name below
    # already existed by then, the value argument was silently ignored on
    # every rehash. Editing password/nick/service/delay/ghost/ghost_max/
    # netsplit_delay and running .rehash therefore had NO effect until a
    # full bot restart -- the same bug class already fixed in
    # restrict.tcl/sysinfo.tcl/sendnotice.tcl and the help-bot siblings.
    # Plain `set` always applies the current literal, on both the initial
    # load and every rehash, so these now use `set`. This is the opposite
    # of done/ghost_tries/recovering/split_pending/conn_epoch below, which
    # deliberately keep `variable` (with an existence guard) BECAUSE they
    # must survive a rehash unchanged -- see the comment there.
    # FIX: these MUST be namespace-qualified. In a `namespace eval` body an
    # unqualified `set nick ...` falls back to the GLOBAL ::nick (Eggdrop's
    # own config variable) when the namespace has no such variable yet --
    # so the plain `set` above overwrote ::nick and never created
    # ::nickserv::nick, and every proc doing `variable nick` then died with
    # 'can't read "nick": no such variable'. Qualified names always target
    # this namespace, and still re-apply on every rehash.
    set ::nickserv::password  ""                ;# NickServ password
    set ::nickserv::nick      ""                    ;# registered nick; "" = use bot's nick
    set ::nickserv::service   "NickServ@services.dal.net"  ;# PRIVMSG target used to message services
    set ::nickserv::service_host "dal.net"  ;# expected hostname (or parent domain) that
                                       ;# legitimate NickServ notices actually arrive
                                       ;# from. On DALnet this is NOT the same as the
                                       ;# host in $service above (services replies
                                       ;# come from service@dal.net, not
                                       ;# NickServ@services.dal.net) -- kept separate
                                       ;# so fixing one can't silently break the other.
    set ::nickserv::delay     3                             ;# seconds to wait after connect
    set ::nickserv::ghost     1                             ;# 1 = GHOST a stuck nick, 0 = off
    set ::nickserv::ghost_max 3                             ;# max reclaim attempts per connect
    set ::nickserv::netsplit_delay 20                       ;# seconds after a netsplit before re-identify
    # -----------------------------------------------
    # These persist across .rehash on purpose. CORRECTED NOTE: an earlier
    # version of this comment claimed `variable name value` "resets to
    # that value every time this block re-executes" -- that is backwards.
    # Tcl's `variable` only applies its value argument the FIRST time the
    # variable is created; once it exists, a later `variable name value`
    # for the same name leaves the current value untouched. (That
    # backwards belief is exactly why the CONFIG block above went
    # unfixed for so long: it was left on `variable name value` on the
    # assumption that doing so was needed to let a rehash pick up an
    # edited literal -- when in fact it was the one thing guaranteeing a
    # rehash could NOT pick it up. See the CONFIG section above, now on
    # `set`.) For done/ghost_tries/recovering/split_pending/conn_epoch
    # below, the existence-guarded form is what's actually needed, but
    # not because "variable name value" would otherwise reset them on a
    # rehash -- it already wouldn't. It matters here because these are
    # ARRAYS-OF-ONE conceptually: initializing them unconditionally with
    # a bare `variable name` (no value) and a separate `set` guarded by
    # `info exists` is what makes "leave the running value alone if it's
    # already there, else give it a starting value" explicit and
    # obviously correct to a reader, rather than relying on the same
    # implicit first-time-only behavior that made the CONFIG bug easy to
    # miss above. Guarded exactly like the persistent arrays in the other
    # scripts on this bot.
    variable done
    if {![info exists done]} { set done 0 }
    variable ghost_tries
    if {![info exists ghost_tries]} { set ghost_tries 0 }
    variable recovering
    if {![info exists recovering]} { set recovering 0 }
    variable split_pending
    if {![info exists split_pending]} { set split_pending 0 }
    # Bumped once per init-server (each new connection is a new
    # "generation"). Neither the try_nick nor the after_nick utimer scheduled
    # by recover() is ever killed on disconnect -- there's no id stored to
    # kill them by -- so a GHOST cycle still in flight when the link drops
    # and reconnects would otherwise have its try_nick/after_nick fire AFTER
    # on_connect has already reset recovering/ghost_tries for the new
    # connection: clobbering that fresh cycle's recovering flag mid-attempt
    # and letting a subsequent 433 on the new connection spin up a second,
    # concurrent GHOST/NICK chain -- the exact stacked-recovery flood this
    # script exists to prevent, just triggered by a reconnect instead of a
    # rehash. recover()'s scheduled callbacks capture the epoch and check it
    # before touching any recovery state, so a stale one is a no-op instead.
    variable conn_epoch
    if {![info exists conn_epoch]} { set conn_epoch 0 }

    # ---- Validate config at load time ----------------------------------
    # None of these were checked before. delay/netsplit_delay feed
    # `utimer` and ghost_max feeds a numeric comparison, all from bind
    # callbacks (init-server/433/QUIT) -- a bad value (a typo, an empty
    # string) would throw INSIDE that callback rather than degrading, the
    # same "one bad config value takes out the handler" failure class
    # already fixed elsewhere on this bot.
    if {![string is integer -strict $delay] || $delay < 0} {
        putlog "nickserv.tcl: invalid delay; forcing 3."
        set delay 3
    }
    if {$ghost ni {0 1}} {
        putlog "nickserv.tcl: invalid ghost; forcing 1."
        set ghost 1
    }
    if {![string is integer -strict $ghost_max] || $ghost_max < 0} {
        putlog "nickserv.tcl: invalid ghost_max; forcing 3."
        set ghost_max 3
    }
    if {![string is integer -strict $netsplit_delay] || $netsplit_delay < 0} {
        putlog "nickserv.tcl: invalid netsplit_delay; forcing 20."
        set netsplit_delay 20
    }
}

proc nickserv::ready {} {
    variable password
    if {$password eq "" || $password eq "your_password_here"} {
        putlog "nickserv.tcl: password not set; skipping identify"
        return 0
    }
    return 1
}

proc nickserv::wantnick {} {
    variable nick
    return [expr {$nick eq "" ? $::botnick : $nick}]
}

# Verify a message really came from the configured services host, not merely
# from someone using the nick "NickServ". $uhost is "ident@host".
#
# NOTE: the expected host comes from $service_host, NOT from parsing the host
# out of $service. $service is the PRIVMSG target used to message NickServ
# (e.g. "NickServ@services.dal.net") and on DALnet that is a different host
# than the one real notices are sent from (service@dal.net). Deriving the
# expected host from $service made every genuine notice look "spoofed".
proc nickserv::is_from_service {uhost} {
    variable service_host
    set svchost $service_host
    if {$svchost eq ""} { return 1 }        ;# malformed config: don't over-block
    set host [lindex [split $uhost @] 1]
    if {$host eq ""} { return 0 }
    return [expr {[string equal -nocase $host $svchost] ||
                  [string match -nocase "*.$svchost" $host]}]
}

proc nickserv::identify {{epoch ""}} {
    variable conn_epoch
    if {$epoch ne "" && $epoch != $conn_epoch} return
    variable nick
    variable password
    variable service
    variable done
    if {![ready]} return
    if {$done} return
    set done 1
    if {$nick eq "" || [string equal -nocase $nick $::botnick]} {
        putquick "PRIVMSG $service :IDENTIFY $password"
    } else {
        putquick "PRIVMSG $service :IDENTIFY $nick $password"
    }
    putlog "nickserv.tcl: sent IDENTIFY to $service"
}

# Identify shortly after connecting; reset per-connection recovery state so a
# fresh connect always gets a fresh set of attempts.
proc nickserv::on_connect {type} {
    variable delay
    variable done
    variable ghost_tries
    variable recovering
    variable split_pending
    variable conn_epoch
    set done          0
    set ghost_tries   0
    set recovering    0
    set split_pending 0
    incr conn_epoch
    utimer $delay [list nickserv::identify $conn_epoch]
}

# Re-identify when NickServ prompts. Validate both the nick AND the source host
# so a spoofed "NickServ" can't drive this handler.
proc nickserv::on_notice {n uhost hand text {dest ""}} {
    if {![string equal -nocase $n "NickServ"]} return
    if {![is_from_service $uhost]} {
        putlog "nickserv.tcl: ignoring NickServ notice from spoofed source ($uhost)"
        return
    }
    if {[string match -nocase "*is registered*" $text] ||
        [string match -nocase "*registered and protected*" $text] ||
        [string match -nocase "*type*identify*" $text]} {
        identify
    }
}

# Reclaim the registered nick if it's in use (raw 433).
# Bounded + single-flight: at most one attempt in flight, capped at ghost_max
# per connection. Extra 433s that arrive mid-attempt are ignored rather than
# stacking more NICK/GHOST timers (that stacking was the flood that dropped
# the bot).
proc nickserv::on_inuse {from key text} {
    variable ghost
    variable ghost_max
    variable ghost_tries
    variable recovering
    if {!$ghost || ![ready]}         { return 0 }
    if {$recovering}                 { return 0 }   ;# an attempt is already running
    if {$ghost_tries >= $ghost_max} {
        putlog "nickserv.tcl: giving up on [wantnick] after $ghost_max attempts"
        return 0
    }
    nickserv::recover
    return 0
}

# One GHOST + delayed NICK attempt. Never called while another is in flight.
proc nickserv::recover {} {
    variable password
    variable service
    variable done
    variable ghost_tries
    variable ghost_max
    variable recovering
    variable conn_epoch
    incr ghost_tries
    set recovering 1
    set done 0
    set want [wantnick]
    putlog "nickserv.tcl: $want in use — GHOST attempt $ghost_tries/$ghost_max"
    putquick "PRIVMSG $service :GHOST $want $password"
    utimer 2 [list nickserv::try_nick $want $conn_epoch]
}

proc nickserv::try_nick {want epoch} {
    variable conn_epoch
    # A reconnect happened since this was scheduled -- on_connect already
    # reset recovering/ghost_tries for the new connection, so this callback
    # belongs to a cycle that no longer exists. Do nothing rather than
    # touching state a fresh cycle may already be using.
    if {$epoch != $conn_epoch} return
    putquick "NICK $want"
    utimer 2 [list nickserv::after_nick $epoch]
}

# Decide once, after the NICK has had time to take, whether we succeeded.
# Retry only if we still don't hold the nick AND we're under the cap — so the
# loop is bounded and can never turn into a flood.
proc nickserv::after_nick {epoch} {
    variable conn_epoch
    if {$epoch != $conn_epoch} return   ;# stale -- see try_nick
    variable ghost_tries
    variable ghost_max
    variable recovering
    set recovering 0
    if {[string equal -nocase $::botnick [wantnick]]} {
        nickserv::identify
    } elseif {$ghost_tries < $ghost_max} {
        nickserv::recover
    } else {
        putlog "nickserv.tcl: could not reclaim [wantnick]; staying as $::botnick"
        nickserv::identify
    }
}

# ---- Re-identify after a netsplit ----
# A netsplit quit message is two server hostnames separated by a single space,
# e.g. "hub.dal.net leaf.dal.net". Both tokens must look like hostnames.
proc nickserv::is_netsplit {msg} {
    return [regexp {^[^ ]+\.[^ ]+ [^ ]+\.[^ ]+$} $msg]
}

# Watch QUITs for the netsplit signature. Debounced: only one re-identify is
# scheduled per split burst, no matter how many users the split takes out.
proc nickserv::on_quit {from key text} {
    variable split_pending
    variable netsplit_delay
    if {$split_pending} { return 0 }
    set msg [string trimleft $text ":"]
    if {[nickserv::is_netsplit $msg]} {
        set split_pending 1
        putlog "nickserv.tcl: netsplit detected — re-identify in ${netsplit_delay}s"
        utimer $netsplit_delay [list nickserv::after_split $::nickserv::conn_epoch]
    }
    return 0
}

# After the net has had time to settle, re-identify once and re-arm nick
# recovery. Does not touch an in-flight reclaim (recovering); the bounded 433
# path still guards against flooding if the nick is held by a ghost.
proc nickserv::after_split {{epoch ""}} {
    variable conn_epoch
    if {$epoch ne "" && $epoch != $conn_epoch} return
    variable done
    variable ghost_tries
    variable split_pending
    set split_pending 0
    set done        0    ;# allow identify to fire again
    set ghost_tries 0    ;# fresh nick-recovery budget for the healed net
    putlog "nickserv.tcl: post-netsplit re-identify"
    nickserv::identify
}

# ---- Load-once guard ----
# .rehash re-sources this whole file. Redefining the procs above on every
# rehash is fine, but re-running `bind` on top of already-registered
# binds is not: each rehash would add ANOTHER copy of every bind below,
# so a single init-server/notice/433/QUIT would fire the corresponding
# proc once per rehash since the last full restart -- e.g. every QUIT on
# the network re-running on_quit N times, and a single 433 spinning up N
# independent recover()/utimer chains at once. Guarded here so only a
# full restart (which clears nickserv::loaded along with everything
# else) re-registers them.
# Idempotent instead of load-once: unbind exactly what was registered,
# then bind. Eggdrop never stacks an identical bind, so this cannot
# double-fire on a rehash -- and unlike the old ::nickserv::loaded guard it
# cannot leave the bot without its binds if a restart or an in-place
# reload drops them while that variable survives (auto-identify, GHOST
# recovery and netsplit re-identify would all go silently dead).
foreach _ns_b {
    {evnt - init-server nickserv::on_connect}
    {notc - *           nickserv::on_notice}
    {raw  - 433         nickserv::on_inuse}
    {raw  - QUIT        nickserv::on_quit}
} {
    catch { unbind {*}$_ns_b }
    if {[catch { bind {*}$_ns_b } _ns_err]} {
        putlog "nickserv.tcl: failed to bind [lindex $_ns_b 0] [lindex $_ns_b 2]: $_ns_err"
    }
}
unset -nocomplain _ns_b _ns_err
set ::nickserv::loaded 1

putlog "nickserv.tcl loaded (DalNet auto-identify)"
