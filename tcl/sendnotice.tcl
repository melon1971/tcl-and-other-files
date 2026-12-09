# Copyright (C) 2026 seantmelon1971@gmail.com
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

# =====================================================================
#  dalnet_sendnotice_ratelimit.tcl
#  Optional add-on for dalnet.tcl -- a SEPARATE rate limiter that
#  applies ONLY to the send-to-another-user commands:
#       !csend <nick> <command>
#       !nsend <nick> <command>
#       !msend <nick> <command>
#
#  It does NOT touch, share state with, or slow down:
#       !dalhelp   !cshelp   !nshelp   !mshelp   !reloadhelp
#  Those keep using dalnet.tcl's own limiter (ratelimitmode /
#  ratelimitwait / allcmdwait, with state in userlast, commandlast,
#  userwarnlast and commandwarnlast), completely unaffected by anything in
#  this file. Likewise, using !csend/!nsend/!msend a lot never puts the
#  help commands on cooldown. The two limiters are fully independent in
#  both directions.
#
#  WHY A SEPARATE FILE: dalnet.tcl defines dalhelp::sendratelimited as a
#  permissive no-op (always allows the send) and calls it from sendto once
#  the target nick has been validated. Tcl lets a later `proc` with the
#  same name simply replace the earlier one, so sourcing THIS file after
#  dalnet.tcl swaps in the real rate-limit logic below, without editing
#  dalnet.tcl's core help-serving code at all.
#
#  REQUIRES a dalnet.tcl that has BOTH the permissive default AND the call
#  site in sendto. Earlier revisions of dalnet.tcl had neither, so this
#  file defined a proc nothing ever invoked: it logged a confident
#  "loaded" line on startup and enforced absolutely nothing.
#
#  That is no longer left to the reader to grep for. This file now
#  INSPECTS dalnet.tcl at load time -- the helpers it calls, and whether
#  sendto actually calls sendratelimited -- and says plainly in the log
#  whether the limiter is live or inert. `.sendlimit` on the partyline
#  reports the same thing at any time.
#
#  WHAT IT ENFORCES (all three apply independently; any one can block --
#  listed in the order they are actually checked):
#   1. Burst protection        -- default max 5 sends per rolling 60s
#                                  window per user, as a backstop that
#                                  still applies even if someone lowers
#                                  sendcooldown to something small.
#   2. Per-user cooldown       -- default 10s between send commands, for
#                                  that same user (user@host -- a /nick
#                                  does not reset it).
#   3. Per-target protection   -- default 20s before that same user may
#                                  send another notice to the SAME target
#                                  nick, even if their own cooldown has
#                                  cleared (stops "user pings target A,
#                                  A, A, A..." spam of one victim).
#
#  On a block, the bot sends the requester ONE explanatory NOTICE (never
#  the channel), e.g.:
#       NOTICE Melon :Please wait 10 seconds before using csend/nsend/msend again.
#  ONE is literal: the requester is told once per blocked streak, not once
#  per blocked attempt, and the stamp clears as soon as a send succeeds.
#  Warning on every attempt would let someone hold down the command and
#  turn this limiter into the flood it exists to prevent. The notice is
#  also sent directly rather than through dalhelp::noteto, because noteto
#  obeys the global $output setting and would post refusals to the channel
#  when that is set to "channel".
#  A blocked attempt is NOT delivered and is NOT counted against the
#  burst window (only successful sends count).
#
#  NOTE ON SCOPE: !csend/!nsend/!msend are op-gated in dalnet.tcl
#  (adminflags, default "o"), so in practice this limiter paces OPS. It is
#  defence in depth against a careless or compromised op, not the primary
#  access control.
#
#  Delivery to the target itself is unaffected by this file: dalnet.tcl's
#  sendto already forces plain IRC NOTICE to the target regardless of the
#  bot's global $output setting (see the "FORCE private IRC NOTICE
#  delivery" comment in dalnet.tcl) -- that stays exactly as-is here.
#
#  INSTALL: source this file AFTER dalnet.tcl, e.g. in eggdrop.conf:
#       source scripts/dalnet.tcl
#       source scripts/dalnet_sendnotice_ratelimit.tcl
#  Then .rehash (or restart the bot). Loading this file before dalnet.tcl,
#  or not creating the dalhelp namespace first, will fail loudly rather
#  than silently no-op.
#
#  ORDER MATTERS AT RUNTIME TOO: re-sourcing dalnet.tcl BY ITSELF (e.g.
#  `.tcl source scripts/dalnet.tcl` from the partyline) redefines
#  sendratelimited back to its permissive no-op and silently disables this
#  limiter until this file is sourced again. A normal .rehash re-sources
#  both in conf order and is fine. `.sendlimit` will tell you which of the
#  two is currently installed.
#
# ---------------------------------------------------------------------
#  Fixed / hardened in this pass
# ---------------------------------------------------------------------
#   1. UNBOUNDED STATE. sendprune only ever dropped entries once they were
#      older than the longest window, so it could not bound the tables
#      during an actual burst of distinct keys -- every entry arriving in
#      the same few seconds is by definition fresh and untouchable by a
#      time-based sweep. A hard cap with oldest-first eviction now bounds
#      all four tables. (The send commands are op-gated, so this is a
#      backstop, not the front line.)
#   2. A MISSING dalnet.tcl HELPER THREW INSIDE A BIND. sendwarn called
#      dalhelp::wire / irctarget / sanitize with no check that the loaded
#      dalnet.tcl provides them. On a revision that does not, the first
#      blocked send raised an error out of sendratelimited and therefore
#      out of sendto, so the failure mode of "explain the block" was
#      "break the command". The helpers are probed at load, the call is
#      caught, and there is a plain putserv fallback.
#   3. THE "loaded" LINE COULD STILL LIE. The header told the reader to
#      grep dalnet.tcl for the call site. That is now checked in code:
#      if sendto does not call sendratelimited, the log says the limiter
#      is NOT enforcing, instead of announcing success.
#   4. `catch {array set x {}}` HID A BROKEN RELOAD. If a name already
#      existed as a scalar, the catch swallowed the error and every later
#      `info exists x($key)` raised instead. Replaced with an explicit
#      array-exists guard that repairs the variable.
#   5. KEYS WERE FOLDED WITH string tolower, which is not IRC case
#      folding: [ ] \ ~ are equivalent to { } | ^ on IRC, so one user
#      could hold two independent cooldowns by changing nick case.
#      rfc1459 folding now, for both the user key and the target.
#   6. NO STATUS COMMAND. Added .sendlimit (master flag) -- whether the
#      limiter is actually installed and wired, the live config, the
#      table sizes, and a reset.
# =====================================================================

if {![namespace exists ::dalhelp]} {
    putlog "dalnet_sendnotice_ratelimit.tcl: dalhelp namespace not found -- source dalnet.tcl FIRST, then this file. Not loaded."
    return
}

namespace eval dalhelp {

    # Config knobs use `variable NAME value`, which assigns on every load and
    # every .rehash, so an edit here takes effect on rehash. (A bare `set`
    # inside namespace eval is NOT safe: when the namespace variable doesn't
    # exist yet but a GLOBAL of the same name does, `set` writes the global,
    # and every proc's `variable sendcooldown` then reads an unset variable.)
    # Runtime state further down is declared bare and only initialised when
    # missing, so it survives a rehash.
    # -----------------------------------------------------------------
    # CONFIG -- tune these to taste; all are in seconds unless noted.
    # -----------------------------------------------------------------

    # Per-user cooldown between !csend/!nsend/!msend uses (any target,
    # any of the three commands -- they all share this one clock per
    # user). 0 disables just this check (target/burst checks still run).
    variable sendcooldown     10

    # Per (user, target) cooldown: how long a user must wait before
    # sending ANOTHER notice to the SAME target nick, independent of
    # their general sendcooldown above. 0 disables just this check.
    variable sendtargetwait   20

    # Burst cap: at most this many successful sends per user within a
    # rolling $sendburstwindow-second window. 0 disables just this check.
    variable sendburstmax     5
    variable sendburstwindow  60

    # Hard ceiling on how many distinct keys each of the four state
    # tables may hold at once.
    #
    # sendprune is time-based: it drops an entry once it is older than the
    # longest configured window. That cannot bound the tables during a
    # burst, because everything arriving inside the same few seconds is
    # fresh and so nothing a time sweep would touch -- the tables grow
    # with the number of distinct user@host values seen in one
    # window, not with the number of users actually rate-limited. This is
    # the figure that actually bounds them; the oldest entry is evicted
    # when a new key would push a table past it.
    variable sendmaxentries   2000

    # Reject nonsense settings rather than letting them throw at request
    # time: every value below is compared arithmetically against a clock
    # delta, so a non-integer would raise inside sendratelimited on the
    # first send -- i.e. inside a bind callback, where dalnet.tcl's other
    # settings are protected by its own validation block but these were
    # not. Fail to the documented defaults and say so in the log.
    foreach {__v __d} {sendcooldown 10 sendtargetwait 20 sendburstmax 5 sendburstwindow 60} {
        if {![string is integer -strict [set $__v]] || [set $__v] < 0} {
            putlog "dalnet_sendnotice_ratelimit.tcl: invalid $__v ([set $__v]); forcing $__d."
            set $__v $__d
        }
    }
    # A zero-length window would make the burst check meaningless (every
    # stamp instantly "expired") while still looking enabled.
    if {$sendburstmax > 0 && $sendburstwindow < 1} {
        putlog "dalnet_sendnotice_ratelimit.tcl: sendburstwindow must be >= 1 when sendburstmax > 0; forcing 60."
        set sendburstwindow 60
    }
    # Only a floor was enforced here. sendmaxentries is not just a cap --
    # sendprune and sendevict both do an O(array size) scan of every state
    # table on EVERY single !csend/!nsend/!msend, so an absurdly large
    # value (a typo with an extra zero, say) turns every send into a scan
    # of however many entries were let in first, from inside a bind
    # callback. Bounded the same way talkbot_cost.tcl bounds its own
    # analogous runtime-state cap.
    if {![string is integer -strict $sendmaxentries]
            || $sendmaxentries < 100 || $sendmaxentries > 1000000} {
        putlog "dalnet_sendnotice_ratelimit.tcl: invalid sendmaxentries; forcing 2000."
        set sendmaxentries 2000
    }
    unset -nocomplain __v __d

    # -----------------------------------------------------------------
    # STATE (separate from dalnet.tcl's userlast/commandlast/userwarnlast/
    # commandwarnlast -- nothing here is read or written by the
    # help-command cooldown, and vice versa)
    #
    # Declared with an explicit array-exists guard rather than the old
    # `catch {array set x {}}`. Both preserve an existing array across a
    # re-source, which is the point -- but the catch form also silently
    # swallowed the error if the name existed as a SCALAR, leaving a
    # variable that is not an array, so every later `info exists x($key)`
    # raised inside a bind callback instead. This repairs that case.
    # -----------------------------------------------------------------
    foreach __a {sendlast sendtargetlast sendburst sendwarnlast} {
        variable $__a
        if {[info exists $__a] && ![array exists $__a]} {
            putlog "dalnet_sendnotice_ratelimit.tcl: $__a existed as a non-array; resetting it."
            unset -nocomplain $__a
        }
        if {![array exists $__a]} { array set $__a {} }
    }
    unset -nocomplain __a
    #   sendlast(key)              -> last send timestamp
    #   sendtargetlast(key|target) -> last send-to-that-target timestamp
    #   sendburst(key)             -> list of recent successful send stamps
    #   sendwarnlast(key)          -> when this user was last told they're blocked

    # Whether the loaded dalnet.tcl actually calls this limiter, and which
    # of its helpers exist. Filled in at the bottom of this file; read by
    # sendwarn and by .sendlimit.
    variable send_wired    0
    variable send_helpers  {}

    # rfc1459 case folding. `string tolower` alone is not IRC case
    # folding: on IRC [ ] \ ~ are the uppercase forms of { } | ^, so a
    # user could hold two independent cooldowns -- one as Me[lon] and one
    # as Me{lon} -- against a tolower-only key. Nick and target both fold
    # through here now.
    proc sendfold {s} {
        return [string map [list "\[" "\{" "\]" "\}" "\\" "|" "~" "^"] \
            [string tolower $s]]
    }

    # Tell the requester ONCE why they were blocked, always as a private
    # NOTICE.
    #
    # Two reasons this does not use dalhelp::noteto like the rest of the
    # script: noteto routes by the global $output setting, so with
    # output "channel" every refusal would be PRIVMSG'd into the channel --
    # contradicting this file's own "never the channel" promise and turning
    # a blocked flood into a channel flood. And the caller must warn only
    # once per blocked streak: the original code notified on EVERY blocked
    # attempt, so holding down the send command produced one bot line per
    # attempt -- an amplifier out of the very limiter meant to stop one.
    # dalnet.tcl's own ratelimited solved this with its *warnlast arrays;
    # this mirrors that, and the stamp is cleared as soon as a send is
    # allowed again so the next real block does warn.
    #
    # HARDENED: this called dalhelp::irctarget / sanitize / wire with no
    # check that the loaded dalnet.tcl defines them. On a revision that
    # does not, the FIRST BLOCKED SEND raised an error out of
    # sendratelimited and so out of sendto -- "explain the block" failing
    # as "break the command". Every helper is optional now, with a plain
    # putserv fallback, and the whole thing is caught: a limiter must
    # never be able to break the command it is limiting.
    proc sendwarn {key nick text} {
        variable sendwarnlast
        variable sendmaxentries
        if {[info exists sendwarnlast($key)]} { return }

        set n $nick
        if {[llength [info procs ::dalhelp::irctarget]]} {
            if {[catch { irctarget $nick } n2]} { set n $nick } else { set n $n2 }
        }
        if {$n eq "" || [regexp {[[:cntrl:][:space:]]} $n]} { return }

        set msg $text
        if {[llength [info procs ::dalhelp::sanitize]]} {
            catch { set msg [sanitize $text] }
        }
        # Belt and braces regardless of what sanitize does: nothing that
        # could terminate or forge an IRC line may reach putserv.
        regsub -all {[[:cntrl:]]} $msg "" msg
        set msg [string range $msg 0 400]
        if {$msg eq ""} { return }

        sendevict sendwarnlast $sendmaxentries
        set sendwarnlast($key) [clock seconds]

        if {[llength [info procs ::dalhelp::wire]]} {
            if {![catch { wire $n NOTICE $msg }]} { return }
        }
        catch { putserv "NOTICE $n :$msg" }
    }

    # Evict the single oldest entry from a state table when adding a new
    # key would push it past $max. Time-based pruning cannot do this (see
    # sendmaxentries); this is what actually bounds the tables.
    #
    # sendburst holds a LIST of stamps per key rather than one stamp, so
    # its age is the newest stamp in the list -- an entry whose newest
    # stamp is oldest is the least recently active caller.
    proc sendevict {arrname max} {
        upvar #0 ::dalhelp::$arrname arr
        if {![array exists arr]} { return }
        if {[array size arr] < $max} { return }
        set oldest_key ""
        set oldest_val 0
        foreach k [array names arr] {
            set v $arr($k)
            if {[llength $v] > 1} { set v [lindex $v end] }
            if {![string is integer -strict $v]} { set v 0 }
            if {$oldest_key eq "" || $v < $oldest_val} {
                set oldest_key $k
                set oldest_val $v
            }
        }
        if {$oldest_key ne ""} { unset -nocomplain arr($oldest_key) }
    }

    # Drop stale entries so these arrays can't grow without bound on a
    # long-running bot. Called on every check, like dalnet.tcl's own
    # prune -- cheap, since it's just a handful of array entries per
    # active user.
    proc sendprune {now} {
        variable sendlast
        variable sendtargetlast
        variable sendburst
        variable sendwarnlast
        variable sendcooldown
        variable sendtargetwait
        variable sendburstwindow

        set cutoff $sendcooldown
        if {$sendtargetwait > $cutoff} { set cutoff $sendtargetwait }
        if {$sendburstwindow > $cutoff} { set cutoff $sendburstwindow }
        incr cutoff 60

        # One pass per table. Dropped: anything that isn't an integer stamp
        # (never fed to expr from a bind callback), anything older than the
        # longest window, and anything stamped in the FUTURE -- after the
        # clock steps backwards (NTP) such a stamp made "wait" huge and
        # locked that user out for the size of the step.
        foreach arr {sendlast sendtargetlast sendwarnlast} {
            foreach k [array names $arr] {
                set t [set ${arr}($k)]
                if {![string is integer -strict $t] || $t > $now || ($now - $t) > $cutoff} {
                    unset -nocomplain ${arr}($k)
                }
            }
        }
        foreach k [array names sendburst] {
            set keep {}
            foreach t $sendburst($k) {
                if {![string is integer -strict $t]} { continue }
                if {($now - $t) < $sendburstwindow && ($now - $t) >= 0} {
                    lappend keep $t
                }
            }
            if {[llength $keep]} { set sendburst($k) $keep } else { unset -nocomplain sendburst($k) }
        }
    }

    # THE rate limiter for !csend/!nsend/!msend. Called from dalnet.tcl's
    # sendto, once the target nick has been parsed but before anything is
    # looked up or delivered. Returns 1 (and notices the requester) if
    # this send should be blocked, 0 if it's allowed -- in which case the
    # attempt is recorded against all three limits before returning.
    #
    #   trig   - "!csend" / "!nsend" / "!msend" (which command was used)
    #   nick   - requester's current nick
    #   uhost  - requester's user@host
    #   chan   - channel the command was used in
    #   target - the (already irctarget-sanitised) nick help is being sent to;
    #            may be "" if the caller typed no target at all
    #
    # trig and chan are not read: all three commands share one clock per
    # user by design, and every reply here is a private notice to the
    # requester rather than anything channel-scoped. They stay in the
    # signature because dalnet.tcl's sendto calls with five arguments.
    proc sendratelimited {trig nick uhost chan target} {
        variable sendcooldown
        variable sendtargetwait
        variable sendburstmax
        variable sendburstwindow
        variable sendmaxentries
        variable sendlast
        variable sendtargetlast
        variable sendburst
        variable sendwarnlast

        set now [clock seconds]
        # Defensive validation: this procedure is called from another script.
        # Reject malformed values before they can become unbounded array keys.
        if {$nick eq "" || [string length $nick] > 64} { return 1 }
        if {[regexp {[[:cntrl:][:space:]]} $nick]} { return 1 }
        if {[string length $uhost] > 256 || [regexp {[[:cntrl:][:space:]]} $uhost]} { return 1 }
        if {[string length $target] > 64} { set target [string range $target 0 63] }
        if {$target ne "" && [regexp {[[:cntrl:][:space:]]} $target]} { set target "" }
        # Keyed by user@host, not nick!user@host: with the nick in the key a
        # plain /nick handed the sender a fresh cooldown and burst window.
        set key [sendfold [expr {$uhost ne "" ? $uhost : $nick}]]
        set tkey ""
        if {$target ne ""} { set tkey "$key|[sendfold $target]" }
        sendprune $now

        # --- 1. burst protection ---------------------------------------
        if {$sendburstmax > 0} {
            set recent {}
            if {[info exists sendburst($key)]} {
                foreach t $sendburst($key) {
                    if {($now - $t) < $sendburstwindow} { lappend recent $t }
                }
            }
            # Only write the filtered list back for a key that already
            # exists. Writing it unconditionally created an empty entry
            # for every caller that reached this proc, including ones
            # about to be blocked by a later check, so the table briefly
            # held a key per distinct caller rather than per active
            # sender.
            if {[info exists sendburst($key)]} {
                if {[llength $recent]} {
                    set sendburst($key) $recent
                } else {
                    unset -nocomplain sendburst($key)
                }
            }
            if {[llength $recent] >= $sendburstmax} {
                sendwarn $key $nick "You're sending too fast -- max $sendburstmax csend/nsend/msend per $sendburstwindow seconds. Please slow down."
                return 1
            }
        }

        # --- 2. per-user cooldown ---------------------------------------
        if {$sendcooldown > 0 && [info exists sendlast($key)]} {
            set wait [expr {$sendcooldown - ($now - $sendlast($key))}]
            if {$wait > 0} {
                sendwarn $key $nick "Please wait $wait second(s) before using csend/nsend/msend again."
                return 1
            }
        }

        # --- 3. per-target protection ------------------------------------
        if {$tkey ne "" && $sendtargetwait > 0} {
            if {[info exists sendtargetlast($tkey)]} {
                set twait [expr {$sendtargetwait - ($now - $sendtargetlast($tkey))}]
                if {$twait > 0} {
                    sendwarn $key $nick "Please wait $twait second(s) before sending another notice to $target."
                    return 1
                }
            }
        }

        # Allowed -- clear the warn stamp so a later block warns again,
        # then record this send against every limit. Each table is capped
        # before a new key goes into it.
        unset -nocomplain sendwarnlast($key)
        if {![info exists sendlast($key)]}  { sendevict sendlast $sendmaxentries }
        if {![info exists sendburst($key)]} { sendevict sendburst $sendmaxentries }
        set sendlast($key) $now
        lappend sendburst($key) $now
        if {$tkey ne ""} {
            if {![info exists sendtargetlast($tkey)]} {
                sendevict sendtargetlast $sendmaxentries
            }
            set sendtargetlast($tkey) $now
        }
        return 0
    }

    # -----------------------------------------------------------------
    # Is the limiter actually wired into dalnet.tcl's sendto?
    #
    # The old header told the reader to go grep for this by hand, and the
    # startup line announced success either way -- so the documented
    # failure mode (a dalnet.tcl with no call site, this file enforcing
    # nothing while claiming to be loaded) was invisible unless someone
    # went looking. Check it instead.
    # -----------------------------------------------------------------
    proc sendcheck_wiring {} {
        variable send_wired
        variable send_helpers
        set send_wired 0
        set send_helpers {}
        foreach h {wire irctarget sanitize noteto} {
            if {[llength [info procs ::dalhelp::$h]]} { lappend send_helpers $h }
        }
        if {![llength [info procs ::dalhelp::sendto]]} { return 0 }
        if {[catch { info body ::dalhelp::sendto } body]} { return 0 }
        if {[string first "sendratelimited" $body] >= 0} { set send_wired 1 }
        return $send_wired
    }

    # -----------------------------------------------------------------
    # .sendlimit -- partyline status (master 'm' flag).
    #
    # There was no command at all: the only way to know whether this
    # limiter was live, or what it currently held, was to read the source
    # and the log.
    # -----------------------------------------------------------------
    proc sendlimit_cmd {hand idx text} {
        variable sendcooldown
        variable sendtargetwait
        variable sendburstmax
        variable sendburstwindow
        variable sendmaxentries
        variable sendlast
        variable sendtargetlast
        variable sendburst
        variable sendwarnlast
        variable send_helpers
        variable send_wired

        set args [regexp -all -inline {\S+} $text]
        set sub  [string tolower [lindex $args 0]]

        switch -- $sub {
            "" - "status" {
                sendcheck_wiring
                putdcc $idx "\002csend/nsend/msend rate limiter\002"
                if {$send_wired} {
                    putdcc $idx "  wiring: ACTIVE -- dalnet.tcl's sendto calls sendratelimited."
                } else {
                    putdcc $idx "  wiring: \002NOT ENFORCING\002 -- the loaded dalnet.tcl's sendto does not"
                    putdcc $idx "          call sendratelimited, so nothing here is consulted."
                }
                set helpers $send_helpers
                if {![llength $helpers]} { set helpers "none" }
                putdcc $idx "  helpers available from dalnet.tcl: $helpers"
                putdcc $idx "  per-user cooldown:   ${sendcooldown}s[expr {$sendcooldown == 0 ? " (disabled)" : ""}]"
                putdcc $idx "  per-target cooldown: ${sendtargetwait}s[expr {$sendtargetwait == 0 ? " (disabled)" : ""}]"
                if {$sendburstmax > 0} {
                    putdcc $idx "  burst cap:           $sendburstmax per ${sendburstwindow}s"
                } else {
                    putdcc $idx "  burst cap:           disabled"
                }
                putdcc $idx "  tracked: [array size sendlast] users, [array size sendtargetlast] user/target\
                    pairs, [array size sendburst] burst lists, [array size sendwarnlast] warned (cap $sendmaxentries each)"
                putdcc $idx "  Applies only to !csend !nsend !msend. Help commands use dalnet.tcl's own limiter."
            }
            "reset" {
                array unset sendlast *
                array unset sendtargetlast *
                array unset sendburst *
                array unset sendwarnlast *
                putlog "dalnet_sendnotice_ratelimit.tcl: send limiter state reset by $hand"
                putdcc $idx "Cleared all send-limiter state. Config unchanged."
            }
            default {
                putdcc $idx "Usage: .sendlimit \[status\]   -- config, wiring and table sizes"
                putdcc $idx "       .sendlimit reset      -- clear all cooldown state (config unchanged)"
            }
        }
        return 1
    }

    # Bind recorded and unbound by what was actually registered, so
    # editing the flag or command name and rehashing replaces the old
    # bind instead of leaving it live next to the new one.
    variable send_bound
    if {![info exists send_bound]} { set send_bound {} }
    foreach __b $send_bound {
        catch { unbind [lindex $__b 0] [lindex $__b 1] [lindex $__b 2] [lindex $__b 3] }
    }
    set send_bound {}
    catch { unbind dcc m sendlimit ::dalhelp::sendlimit_cmd }
    if {[catch { bind dcc m sendlimit ::dalhelp::sendlimit_cmd } __e]} {
        putlog "dalnet_sendnotice_ratelimit.tcl: failed to bind .sendlimit: $__e"
    } else {
        lappend send_bound [list dcc m sendlimit ::dalhelp::sendlimit_cmd]
    }
    unset -nocomplain __b __e

    # Say what is actually true, not just that the file was read.
    sendcheck_wiring
    if {$send_wired} {
        putlog "dalnet_sendnotice_ratelimit.tcl loaded and ACTIVE (sendcooldown=${sendcooldown}s, sendtargetwait=${sendtargetwait}s, burst=${sendburstmax}/${sendburstwindow}s) -- applies only to !csend !nsend !msend. .sendlimit for status."
    } else {
        putlog "dalnet_sendnotice_ratelimit.tcl loaded but NOT ENFORCING: the loaded dalnet.tcl's sendto does not call sendratelimited (or sendto is missing). Update dalnet.tcl or this limiter does nothing. .sendlimit for details."
    }
}
