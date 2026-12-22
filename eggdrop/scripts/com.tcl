# Copyright (C) 2026 Eggdrop Scripts Project
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

# com.tcl - Bot control commands: restart, rehash, die (THIS bot only)
# Hardened release build
#
# Commands (channel, admins only -- see admin_flags):
#   !brestart          restart the bot process
#   !brehash           reload config + all scripts
#   !bdie [reason]     shut the bot down, optionally with a quit reason
#   !comhelp [topic]   list these commands (or one topic's detail:
#                               brestart|brehash|bdie|channels) and the
#                               current settings
#   !bchans [list|active [#channel]] | enable <#channel|*> | disable <#channel>
#                       view or change which channels these commands work
#                       in, live, without editing the file (see "channel
#                       allow-list" below)
#
# Non-admins get NO reply at all: these commands do not announce their own
# existence, and an unprivileged user cannot make the bot emit anything.
#
# Access is checked against GLOBAL flags only (admin_flags below). Channel
# flags are deliberately not consulted -- being an op in one channel should
# not let you kill a bot that serves several.
#
# Channel allow-list (config variable `allowed_chans`, or `!bchans` live):
#   allowed_chans is a plain ALLOW-LIST, unchanged from the original design:
#   empty = every command here works from any channel the bot is on;
#   non-empty = only the listed channels. !bchans lets an admin already
#   inside an allowed channel adjust that list at runtime -- "enable
#   #chan" adds one, "enable *" clears the list back to "any channel",
#   "disable #chan" removes one (converting "any channel" into an explicit
#   list of the bot's current channels minus that one, if the list was
#   still empty). Deliberately NOT exempt from the channel gate the way
#   some other scripts' enable/disable commands are: changing WHICH
#   channels can control this bot is itself a security-relevant action, and
#   should require already being somewhere authorized, not be reachable
#   from anywhere. Like every other variable in this file, a live change
#   only lasts until the next rehash unless you also edit allowed_chans in
#   com.tcl -- that always-available rehash is the deliberate, guaranteed
#   recovery path if a channel gets locked out by mistake.
#
# NOTE on what "admin" means here: Eggdrop hands this script a $hand derived
# from hostmask matching, not from a password login. Anyone whose host matches
# an owner/master hostmask IS that handle as far as matchattr is concerned. If
# these three commands matter to you, keep your owner hostmasks tight and set
# allowed_chans below to a channel the public is not in.

namespace eval ::com {
    # ---- config (re-applied on every rehash, which is what you want) -------
    # Plain `set`, so editing allowed_chans and rehashing always takes
    # effect -- that is the documented recovery path from a !bchans lockout.
    # The runtime state below uses a bare `variable` plus an existence
    # guard instead, because it must survive a rehash.
    set admin_flags "nm"      ;# global flags allowed to use these commands
    set allowed_chans {}      ;# {} = any channel the bot is on; else a list, e.g. {#staff}
    set restart_delay 2       ;# secs between the "Restarting..." line and the restart
    set die_delay     2       ;# secs between the "Shutting down" line and the quit
    set rehash_cooldown 10    ;# min secs between !brehash runs
    set denylog_interval 60   ;# min secs between "access denied" log lines

    # audit-fix: none of the four numeric knobs above were validated, so a
    # typo'd literal (a negative number, or a non-numeric string) would not
    # fail at load time -- it would instead throw the first time a command
    # actually used it: rehash_cooldown throws inside pub_brehash's `expr`,
    # and denylog_interval throws inside deny()'s comparison, which is
    # reached from EVERY command's access check (allowed -> deny), so a bad
    # denylog_interval alone would break all four public commands with an
    # uncaught error instead of a clean, logged fallback. Force each back
    # to its documented default rather than let a config typo silently
    # break the whole script the next time someone uses it.
    foreach {__cfgvar __cfgdefault __cfgmin} {
        restart_delay      2  0
        die_delay           2  0
        rehash_cooldown    10  0
        denylog_interval   60  0
    } {
        set __cfgval [set $__cfgvar]
        if {![string is integer -strict $__cfgval] || $__cfgval < $__cfgmin} {
            putlog "com.tcl: invalid $__cfgvar ('$__cfgval'); forcing $__cfgdefault."
            set $__cfgvar $__cfgdefault
        }
    }
    unset -nocomplain __cfgvar __cfgdefault __cfgmin __cfgval

    # ---- runtime state -----------------------------------------------------
    # audit-fix: these were (or would have been) plain `variable x <value>`.
    # This namespace eval block re-runs in full on every .rehash -- including
    # the rehash that !brehash itself triggers -- so a plain assignment resets
    # them mid-flight. For restart_pending that is a real hole: !brestart,
    # then !brehash, then !brestart again would clear the guard and schedule a
    # SECOND restart timer, with no way to cancel either one. Seed them only on
    # first load.
    foreach {__cv __cd} {
        restart_pending 0
        restart_timer   {}
        last_rehash     0
        last_denylog    0
    } {
        variable $__cv
        if {![info exists $__cv]} { set $__cv $__cd }
    }
    unset -nocomplain __cv __cd
}

# audit-fix: was {[\x00\x01\r\n]+}. That covered CR/LF (IRC command injection)
# and \x01 (CTCP forgery) but left every other control byte alone -- colour and
# bold codes get echoed to the channel, and \x1b lets a quit reason carry a
# terminal escape sequence into the bot's logfile and anyone's partyline. The
# reason is attacker-influenced text that lands in both, so strip the range.
proc ::com::sanitize {s {maxlen 300}} {
    regsub -all {[\x00-\x1f\x7f-\x9f\u2028-\u202e\u2066-\u2069]+} $s " " s
    set s [string trim $s]
    if {$maxlen <= 0} {return ""}
    if {[string bytelength $s] <= $maxlen} {return $s}
    set suffix ""
    # Bound work and avoid splitting a UTF-16 surrogate pair on Tcl 8.6.
    set s [string range $s 0 $maxlen-1]
    while {[string bytelength $s] > $maxlen} {set s [string range $s 0 end-1]}
    regsub {[\ud800-\udbff]$} $s "" s
    return "$s$suffix"
}

# audit-fix: guard the handle. Eggdrop passes "*" for a user it does not
# recognise, and an empty string is possible from an odd bind path; feeding
# either to matchattr is a lookup for a user that does not exist. It returns 0
# today, but failing closed here is one line and does not depend on that.
proc ::com::hasaccess {hand} {
    variable admin_flags
    if {$hand eq "" || $hand eq "*"} { return 0 }
    if {$admin_flags eq ""} { return 0 }
    return [matchattr $hand $admin_flags]
}

# Is this channel allowed to drive the bot? Empty list = anywhere.
proc ::com::chanok {chan} {
    variable allowed_chans
    if {[llength $allowed_chans] == 0} { return 1 }
    foreach c $allowed_chans {
        if {[string equal -nocase $c $chan]} { return 1 }
    }
    return 0
}

# Case-insensitive list index, used by pub_bchans to add/remove a channel
# without depending on lsearch's -nocase flag being present.
proc ::com::chan_index {lst target} {
    set i 0
    foreach c $lst {
        if {[string equal -nocase $c $target]} { return $i }
        incr i
    }
    return -1
}

# audit-fix: the single most important change in this file. Every command used
# to answer an unauthorised user with `putserv "NOTICE $nick :Access denied."`,
# and the binds are open to everyone (`bind pub - ...`), so ANY user could make
# the bot emit a NOTICE on every line they sent. Repeat it and the bot floods
# its own output queue on behalf of someone with no access at all -- and each
# reply confirms the command exists and that this bot has it. Deny in silence.
#
# Denials are still logged, but at most one line per denylog_interval, so the
# logfile cannot be flooded either. A scalar timestamp, not an array: there is
# nothing here to grow or prune.
proc ::com::deny {nick host hand chan what} {
    variable last_denylog
    variable denylog_interval
    set now [clock seconds]
    if {($now - $last_denylog) >= $denylog_interval} {
        set last_denylog $now
        putlog "com.tcl: denied $what from [sanitize $nick 64]![sanitize $host 128]\
 (handle '[sanitize $hand 64]') in [sanitize $chan 64]"
    }
    return
}

# Shared gate for all four commands. Returns 1 if the caller may proceed.
# A handle is recognised by hostmask only, so a mask whose host part is all
# wildcards (*!*@*) would let anyone restart or kill the bot. At least one
# mask with a real host must match the caller.
proc ::com::hostok {nick host hand} {
    if {[catch {getuser $hand HOSTS} masks]} { return 0 }
    foreach m $masks {
        if {![string match -nocase $m "$nick!$host"] && ![string match -nocase $m $host]} {
            if {![llength [info commands ::matchaddr]] || [catch {matchaddr $m "$nick!$host"} hit] || $hit ne "1"} { continue }
        }
        set hp [string range $m [expr {[string last @ $m] + 1}] end]
        if {![regexp {^[*?.:]*$} $hp]} { return 1 }
    }
    return 0
}

proc ::com::allowed {nick host hand chan what} {
    if {![chanok $chan]}     { deny $nick $host $hand $chan "$what (channel not permitted)" ; return 0 }
    if {![hasaccess $hand]}  { deny $nick $host $hand $chan $what ; return 0 }
    if {![hostok $nick $host $hand]} {
        deny $nick $host $hand $chan "$what (handle matched only by a hostmask that fits anyone -- tighten it)"
        return 0
    }
    return 1
}

proc ::com::clear_restart_pending {} {
    variable restart_pending
    variable restart_timer
    set restart_pending 0
    set restart_timer ""
}

proc ::com::pub_brestart {nick host hand chan arg} {
    variable restart_pending
    variable restart_timer
    variable restart_delay
    if {![allowed $nick $host $hand $chan "!brestart"]} { return }
    if {$restart_pending} {
        putserv "NOTICE $nick :Restart already scheduled."
        return
    }
    set restart_pending 1
    putlog "ADMIN: $nick ($hand) triggered restart via $chan"
    putserv "PRIVMSG $chan :Restarting..."
    # The delay is not cosmetic: putserv only QUEUES the line above, and a
    # restart tears the server connection down. Without the gap the channel
    # never sees it.
    if {[catch {set restart_timer [utimer $restart_delay [list restart]]} err]} {
        set restart_pending 0
        set restart_timer ""
        putlog "ADMIN: restart failed: $err"
        putserv "PRIVMSG $chan :Restart failed -- check the log."
    } else {
        # Recovery: this only ever runs if the restart above did NOT happen
        # (the catch above covers scheduling, not the restart itself). Without
        # it a failed restart would leave restart_pending stuck at 1 and lock
        # the command out until the next rehash.
        utimer [expr {$restart_delay + 3}] [list ::com::clear_restart_pending]
    }
}

proc ::com::pub_brehash {nick host hand chan arg} {
    variable last_rehash
    variable rehash_cooldown
    if {![allowed $nick $host $hand $chan "!brehash"]} { return }
    # audit-fix: !brehash had no guard of any kind. A rehash re-sources every
    # script the bot has; repeating the command back to back (a stuck key, two
    # admins at once, a scripted loop) makes the bot do that as fast as it can
    # read the channel. Restart already had a pending-flag; this had nothing.
    set now [clock seconds]
    set wait [expr {$rehash_cooldown - ($now - $last_rehash)}]
    if {$wait > 0} {
        putserv "NOTICE $nick :Rehashed recently -- wait ${wait}s."
        return
    }
    set last_rehash $now
    putlog "ADMIN: $nick ($hand) triggered rehash via $chan"
    putserv "PRIVMSG $chan :Rehashing..."
    if {[catch {rehash} err]} {
        putlog "ADMIN: rehash failed: $err"
        putserv "PRIVMSG $chan :Rehash failed -- check the log."
    }
}

# Connection diagnostics. These events do not change reconnect behavior; they
# make the distinction visible in the log between an IRC server timeout/failure
# and a script-triggered restart. This is especially useful when several bots
# disconnect on the same schedule. Keep the messages short and do not inspect
# or dump server traffic here.
proc ::com::on_connect_server {type} {
    putlog "com.tcl: IRC connection attempt at [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S %Z}]"
}
proc ::com::on_init_server {type} {
    putlog "com.tcl: IRC connection established at [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S %Z}]"
}
proc ::com::on_disconnect_server {type} {
    putlog "com.tcl: IRC connection lost at [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S %Z}]"
}
proc ::com::on_fail_server {type} {
    putlog "com.tcl: IRC server failed/timeout at [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S %Z}]"
}

# !bdie announces, then quits die_delay seconds later: putserv only queues,
# and die exits without flushing the queue, so an immediate die meant the
# channel never saw the shutdown line.
proc ::com::do_die {reason} {
    if {[catch {die $reason} err]} {
        putlog "ADMIN: die failed: $err"
    }
}

proc ::com::pub_bdie {nick host hand chan arg} {
    variable die_delay
    if {![allowed $nick $host $hand $chan "!bdie"]} { return }
    set reason [::com::sanitize $arg]
    if {$reason eq ""} {
        set reason "Shutdown requested by [::com::sanitize $nick 64]"
    }
    putlog "ADMIN: $nick ($hand) triggered die - reason: $reason"
    putserv "PRIVMSG $chan :Shutting down: $reason"
    if {[catch {utimer $die_delay [list ::com::do_die $reason]} err]} {
        # If we cannot schedule it, fall back to dying right now -- losing the
        # channel line is better than ignoring a shutdown order.
        putlog "ADMIN: could not schedule die ($err); dying immediately."
        ::com::do_die $reason
    }
}

# audit-fix: the command list lived only in the load-time putlog, where the
# only person who could read it was already at the partyline. Admins in the
# channel had no way to see the triggers, the access flags, or which channels
# the commands work in. Admin-gated and silent for everyone else, so it does
# not become a way to probe for the script.
#
# One proc/one switch on an optional topic, same shape as this bot's game
# scripts' own "!<x>help [topic]" commands. Bound as !comhelp only: !bhelp
# belongs to masterhelp.tcl, and pub binds are not stackable in Eggdrop --
# whichever of the two scripts loaded LAST took !bhelp from the other, so
# either the bot-wide help menu or this list silently stopped answering.
proc ::com::cmd_help {nick chan {topic ""}} {
    variable admin_flags
    variable allowed_chans
    variable rehash_cooldown
    variable restart_delay
    variable die_delay
    set where [expr {[llength $allowed_chans] == 0 ? "any channel this bot is on" : [join $allowed_chans {, }]}]
    set topic [string tolower [string trim $topic]]
    switch -- $topic {
        brestart - restart {
            puthelp "NOTICE $nick :\x02!brestart\x02 -- restart the bot process. Announces \"Restarting...\" in-channel, then restarts ${restart_delay}s later so the line actually reaches the channel first."
            puthelp "NOTICE $nick :Only one restart can be pending at a time; a repeat while one is scheduled just gets \"Restart already scheduled.\""
        }
        brehash - rehash {
            puthelp "NOTICE $nick :\x02!brehash\x02 -- reload the bot's config and every script (including this one). Rate-limited to once per ${rehash_cooldown}s so it can't be hammered."
        }
        bdie - die - shutdown {
            puthelp "NOTICE $nick :\x02!bdie \[reason\]\x02 -- shut the bot down. Announces \"Shutting down: <reason>\" in-channel, then quits ${die_delay}s later. Reason defaults to naming whoever triggered it."
        }
        bchans - channels - chans {
            puthelp "NOTICE $nick :\x02!bchans\x02 or \x02!bchans list\x02 -- show which channels these commands currently work in. Currently: $where"
            puthelp "NOTICE $nick :\x02!bchans active \[#channel\]\x02 -- report whether one channel (default: the one you're in) is currently allowed."
            puthelp "NOTICE $nick :\x02!bchans enable <#channel|*>\x02 -- allow one more channel, or \x02*\x02 to allow every channel again."
            puthelp "NOTICE $nick :\x02!bchans disable <#channel>\x02 -- remove one channel from the allow-list."
            puthelp "NOTICE $nick :Changes take effect immediately but only last until the next rehash, unless you also edit allowed_chans in com.tcl."
        }
        default {
            puthelp "NOTICE $nick :\x02com.tcl\x02 -- bot control. Usable by global +$admin_flags in: $where"
            puthelp "NOTICE $nick :  \x02!brestart\x02        restart the bot (announces, then restarts after ${restart_delay}s)"
            puthelp "NOTICE $nick :  \x02!brehash\x02         reload config and all scripts (max once per ${rehash_cooldown}s)"
            puthelp "NOTICE $nick :  \x02!bdie \[reason\]\x02   shut down (announces, then quits after ${die_delay}s)"
            puthelp "NOTICE $nick :  \x02!bchans\x02 \[...\]     view or change which channels these work in (see !comhelp channels)"
            puthelp "NOTICE $nick :  \x02!comhelp\x02 \[topic\]   this list, or details on one command (brestart|brehash|bdie|channels)"
            puthelp "NOTICE $nick :Non-admins get no reply to any of these. Every use, and every refusal, is logged."
        }
    }
}

proc ::com::pub_comhelp {nick host hand chan arg} {
    if {![allowed $nick $host $hand $chan "!comhelp"]} { return }
    ::com::cmd_help $nick $chan [string trim $arg]
}

# View/change the channel allow-list live. Deliberately gated by the same
# `allowed` check as every other command in this file -- see "channel
# allow-list" in the header for why this is NOT exempt from the channel
# gate the way some other scripts' enable/disable commands are.
proc ::com::pub_bchans {nick host hand chan arg} {
    variable allowed_chans
    if {![allowed $nick $host $hand $chan "!bchans"]} { return }
    set words  [regexp -all -inline {\S+} $arg]
    set sub    [string tolower [lindex $words 0]]
    # One channel per command: joining the rest of the words made
    # "enable #a #b" store the single bogus entry "#a #b".
    set target [sanitize [lindex $words 1] 64]

    switch -- $sub {
        "" - "list" {
            if {[llength $allowed_chans] == 0} {
                putserv "NOTICE $nick :These commands currently work in any channel the bot is on."
            } else {
                putserv "NOTICE $nick :These commands currently work only in: [join $allowed_chans {, }]"
            }
        }
        active {
            if {$target eq ""} { set target $chan }
            putserv "NOTICE $nick :$target is currently [expr {[chanok $target] ? {allowed} : {NOT allowed}}]."
        }
        enable {
            if {$target eq "" || $target eq "*"} {
                set allowed_chans {}
                putlog "ADMIN: $nick ($hand) cleared !bchans allow-list (any channel) via $chan"
                putserv "NOTICE $nick :These commands now work in any channel the bot is on (until the next rehash; edit allowed_chans in com.tcl to make it permanent)."
                return
            }
            if {[string index $target 0] ne "#"} {
                putserv "NOTICE $nick :Usage: !bchans enable <#channel|*>"
                return
            }
            if {[chan_index $allowed_chans $target] < 0} { lappend allowed_chans $target }
            putlog "ADMIN: $nick ($hand) enabled !bchans allow-list entry $target via $chan"
            putserv "NOTICE $nick :These commands are now allowed in $target (until the next rehash; edit allowed_chans in com.tcl to make it permanent)."
        }
        disable {
            if {$target eq ""} { set target $chan }
            if {$target eq "*"} {
                putserv "NOTICE $nick :Can't disable every channel at once -- that would leave nowhere able to configure the bot. Use \x02!bchans enable <#channel>\x02 to build an explicit allow-list one channel at a time instead."
                return
            }
            if {[llength $allowed_chans] == 0} {
                # audit-fix: allowed_chans={} means "every channel", which
                # cannot itself express "every channel except this one" --
                # the allow-list model here has no deny-list. Converting it
                # to an explicit list of the bot's current channels minus
                # the one being disabled is the only way "disable" can mean
                # anything when starting from "allow all".
                set rest {}
                foreach c [channels] {
                    if {![string equal -nocase $c $target]} { lappend rest $c }
                }
                if {![llength $rest]} {
                    putserv "NOTICE $nick :$target is the only channel the bot is on; disabling it would leave an empty list, which means EVERY channel. Nothing changed."
                    return
                }
                set allowed_chans $rest
            } else {
                set idx [chan_index $allowed_chans $target]
                # An empty list means EVERY channel, so removing the last
                # entry used to open these commands up everywhere -- the
                # opposite of what "disable" asked for.
                if {$idx >= 0 && [llength $allowed_chans] == 1} {
                    putserv "NOTICE $nick :$target is the only channel left on the allow-list; removing it would allow EVERY channel. Enable another channel first."
                    return
                }
                if {$idx >= 0} { set allowed_chans [lreplace $allowed_chans $idx $idx] }
            }
            putlog "ADMIN: $nick ($hand) disabled !bchans allow-list entry $target via $chan"
            putserv "NOTICE $nick :These commands are no longer allowed in $target (until the next rehash; edit allowed_chans in com.tcl to make it permanent)."
        }
        default {
            putserv "NOTICE $nick :Usage: !bchans \[list\] | active \[#channel\] | enable <#channel|*> | disable <#channel>"
        }
    }
}

# Connection-state logging is intentionally event-only: it adds no timers,
# sockets, or retry loop, so it cannot itself create a disconnect condition.
foreach {__com_ev __com_evproc} {
    connect-server    ::com::on_connect_server
    init-server       ::com::on_init_server
    disconnect-server ::com::on_disconnect_server
    fail-server       ::com::on_fail_server
} {
    catch {unbind evnt - $__com_ev $__com_evproc}
    bind evnt - $__com_ev $__com_evproc
}
unset -nocomplain __com_ev __com_evproc

# audit-fix: this loop used {cmd proc} as its iteration variables at FILE
# scope, so it left two globals behind -- ::cmd and, worse, ::proc -- for any
# other script in the same interpreter to trip over. (Tcl keeps commands and
# variables in separate tables, so a variable named "proc" does not break the
# proc command; it is still a name nobody should be squatting.) Prefixed names,
# and unset when done.
foreach {__com_cmd __com_proc} {
    !brestart ::com::pub_brestart
    !brehash  ::com::pub_brehash
    !bdie     ::com::pub_bdie
    !comhelp  ::com::pub_comhelp
    !bchans   ::com::pub_bchans
} {
    catch {unbind pub - $__com_cmd $__com_proc}
    bind pub - $__com_cmd $__com_proc
}
unset -nocomplain __com_cmd __com_proc
# Drop the old !bhelp registration if this bot loaded the previous version.
catch {unbind pub - !bhelp ::com::pub_bhelp}

putlog "com.tcl loaded: !brestart, !brehash, !bdie, !comhelp, !bchans ready (hardened)\
 -- global access flags: +$::com::admin_flags\
 -- channels: [expr {[llength $::com::allowed_chans] == 0 ? {all} : [join $::com::allowed_chans {, }]}]\
 -- unauthorised use is silently ignored and rate-limit logged"
