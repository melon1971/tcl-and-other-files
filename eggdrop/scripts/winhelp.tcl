# Copyright (C) 2026 Eggdrop Scripts Project
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

# ============================================================
#  winhelp.tcl - "!winhelp" Windows command/documentation reference
#
#  Sourced from Microsoft's own official documentation:
#    Windows Commands       - https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/windows-commands
#    Windows Package Manager - https://learn.microsoft.com/en-us/windows/package-manager/
#    Keyboard shortcuts      - https://support.microsoft.com/en-us/windows/keyboard-shortcuts-in-windows-dcc61a57-8ff0-cffe-9796-cb9706c75eec
#  plus the Teclast Windows 11 laptop "User Guide" (OOBE / settings
#  walkthrough) for the setup-flow topics.
#
#  All topic/command DATA lives in win_data.tcl (same directory).
#  This file is bot LOGIC only -- edit win_data.tcl to add or change
#  topics/commands without touching anything below.
#
#  This is the Windows sibling of debhelp.tcl/bsdhelp.tcl: identical
#  structure, rate limiting, output-mode switch, safe()/send() and
#  bind-hardening patterns, just scoped to Windows so there's no
#  OS-name parsing.
#
#  Usage:
#    !winhelp                    -> list all topics
#    !winhelp <topic>            -> show commands/info for that topic, e.g. "winget"
#    !winhelp <topic> <command>  -> in-depth write-up for ONE command under
#                                    that topic instead of the short-form
#                                    one-liner, e.g. "!winhelp winget upgrade"
#                                    or "!winhelp services taskkill" (multi-
#                                    word commands work too). Falls back to
#                                    the one-liner if no write-up exists yet
#                                    for that command in win_data.tcl.
#
#  There is deliberately NO public/IRC command to change where responses go
#  or which channels this responds in -- both are config, edited directly
#  in this file by whoever maintains the bot:
#
#    variable output        -- single hardcoded mode for ALL replies:
#                               channel = reply in the channel
#                               notice  = NOTICE to the caller (private)
#                               msg     = PRIVMSG to the caller (private)
#    variable allowed_chans -- the only channels winhelp responds in.
#                               A query/PM/DCC call (chan eq "") always
#                               works regardless of this list.
#
#  winhelp::chan_allowed checks $chan against allowed_chans before cmd
#  does anything else -- an unlisted channel gets total silence, not an
#  error.

#  Rate limiting, the safe()/single-switch send(), and the bind/unbind
#  hardening below are the same patterns masterhelp.tcl/bsdhelp.tcl/
#  debhelp.tcl use, carried over here for consistency across the bot's
#  help commands.
#
#  Hardening (carried over from debhelp.tcl's hardening pass):
#   - win_data.tcl's arrays are unset before every (re)source instead
#     of merged into whatever was already loaded, so removing a topic
#     from the data file actually removes it at runtime instead of
#     leaving a stale entry live until the next full bot restart.
#   - the source of win_data.tcl is caught: a syntax error in the data
#     file used to propagate up and abort every proc definition below
#     it in this file (including the bind registration itself), rather
#     than failing safely.
#   - !winhelp's argument tokenizing uses a \S+ regexp scan (not
#     [split]), so a run of more than one space/tab between words
#     (e.g. "winget  upgrade") can't produce an empty-string list
#     element and silently break the topic/command-word lookup.
#   - added "!winhelp <topic> <command>" (see win_data.tcl's
#     ::windows_help_detail array), matching debhelp.tcl: looks up the one
#     matching entry under that topic by its command word(s) and prints
#     its full, multi-line write-up instead of the topic's short
#     one-liner. Falls back to the one-liner with a note if a write-up
#     hasn't been added yet, and to a per-topic "unknown command" list if
#     the words don't match anything. Rate-limited per topic+command like
#     any other subcommand.
#
#  Brought up to parity with debhelp.tcl/buntuhelp.tcl:
#   - win_data.tcl's ::windows_help_detail array is now unset before
#     every (re)source too, alongside the other data arrays, so a
#     removed command write-up actually disappears at runtime instead of
#     surviving until the next full bot restart (matches buntuhelp.tcl/
#     debhelp.tcl/archhelp.tcl).
#   - ::windows_topics is built from [lsort [array names ::windows_help]]
#     right after that cleanup, so the topic listing is always
#     alphabetical. (This bot has no "set"/"mode" runtime subcommand --
#     see the header usage note above -- so there's no reserved name for
#     a data-file topic to collide with in the first place.)
#   - list_topics/show_topic no longer special-case a missing/broken
#     win_data.tcl with a dedicated "no topics loaded" message -- that
#     guard was unique to this file (debhelp.tcl/buntuhelp.tcl never had
#     it) and has been removed for consistency; a broken data file now
#     degrades the same way it does everywhere else (see the "Load
#     topic/command data" section below): an empty topic listing / an
#     "Unknown Windows topic" reply against an empty topic list, plus
#     the ERROR line winhelp.tcl already logs via putlog when the source
#     fails.
#
#  Consistency pass (this pass):
#   - Removed a stray `set ::windows_topics [lsort [array names
#     ::windows_help]]` that had ended up mid-file in win_data.tcl,
#     between the troubleshoot and update sections (same dead/misplaced-
#     line bug class as deb_data.tcl/linux_data.tcl/suse_data.tcl). Dead
#     on arrival: it ran before "update", "users" and "winget" were even
#     defined, so the value it computed was never complete, and
#     winhelp.tcl already rebuilds ::windows_topics authoritatively
#     (above) right after the full source finishes.
#   - Fixed extensive stale "set"/"mode" references throughout this
#     header and in cmd()'s tokenizing comment below: a "missing mode
#     argument", "'!winhelp mode' is rate-limited...", a "set"/"mode"
#     confirmation-text rewrite, and a whole paragraph describing
#     winhelp.tcl dropping data-file topics literally named "set" or
#     "mode" to avoid colliding with those "reserved subcommands" --
#     none of this exists in cmd() (only bare/topic/topic+command
#     dispatch is implemented; output/allowed_chans are hardcoded, per
#     the usage note above), and win_data.tcl has no topic named "set"
#     or "mode" to collide with in the first place. All leftover
#     phrasing from a sibling script's now-removed runtime command.
#     Reworded to describe what's actually here.
#   - winhelp::send strips spaces, commas and control bytes from its
#     target, so a crafted nick/channel can't inject a second raw IRC
#     line or a second target.
#
#  trigger/output/allowed_chans/ratelimit_*/footer are plain `set`, which
#  re-applies the file's current literal on every (re)source, so editing
#  one and running .rehash takes effect immediately. `flags` keeps a bare
#  `variable flags` before its `set` (see the note at the top of the
#  namespace below).
# ============================================================

namespace eval winhelp {
    # NOTE on `set` vs `variable` below: these are hardcoded config knobs
    # meant to be changed by editing this file and running .rehash (no
    # runtime command touches them). Plain `set` applies the current
    # literal on the initial load and on every rehash. last_global/
    # last_percmd/bound_binds below are the opposite: they must survive a
    # rehash, so they are declared with a bare `variable` plus an
    # existence guard.
    set trigger "!winhelp"
    # `flags` needs an explicit `variable` declaration before the `set`:
    # if a GLOBAL ::flags exists, a bare `set flags` inside `namespace eval`
    # writes that global instead of creating ::winhelp::flags. (Such a
    # global used to be created by the bind loops at the bottom of this
    # file and its siblings, which ran `foreach {trig flags proc_name}` at
    # global scope; this file now binds from inside a proc.)
    variable flags
    set flags   "-|-"      ;# who may use !winhelp: -|- everyone
    set output  "notice"  ;# channel | msg | notice -- HARDCODED. Edit
                            # this value directly to change where every
                            # reply goes; there is no IRC command that
                            # changes it at runtime.

    # The only channels winhelp will respond in. Lowercase or not,
    # matching is case-insensitive (see winhelp::chan_allowed). Edit this
    # list directly -- there is no public/IRC command that changes it. A
    # call with no channel (query/PM/DCC) always passes, regardless of
    # this list.
    set allowed_chans {#yourchannel #debian #mafia #yourchannel2}

    # --- rate limiting (same scheme as masterhelp.tcl / bsdhelp.tcl / debhelp.tcl) ---
    set ratelimit_secs        10
    set ratelimit_scope       "both"   ;# global | percmd | both
    set ratelimit_cleanup_secs 3600
    set ratelimit_maxentries  5000

    variable last_global               ;# array: id -> unixtime of last use (any arg)
    variable last_percmd               ;# array: id,topic -> unixtime of last use of that topic
    if {![array exists last_global]} { array set last_global {} }
    if {![array exists last_percmd]} { array set last_percmd {} }

    # Track what was actually bound, so a rehash that edits trigger/flags
    # unbinds the OLD registration correctly instead of no-op'ing against
    # the new values.
    variable bound_binds
    if {![info exists bound_binds]} { set bound_binds {} }

    # Printed after a topic listing.
    set footer "Sources: Microsoft Learn (learn.microsoft.com), Microsoft Support (support.microsoft.com), and the device manufacturer's user guide"

    # ---- Validate config at load time (same defensive style as debhelp.tcl) ----
    if {$ratelimit_scope ni {global percmd both}} {
        putlog "winhelp.tcl: invalid ratelimit_scope \"$ratelimit_scope\"; forcing both."
        set ratelimit_scope "both"
    }
    if {![string is integer -strict $ratelimit_secs] || $ratelimit_secs < 0} {
        putlog "winhelp.tcl: invalid ratelimit_secs; forcing 10."
        set ratelimit_secs 10
    }
    if {![string is integer -strict $ratelimit_cleanup_secs] || $ratelimit_cleanup_secs < 60} {
        putlog "winhelp.tcl: invalid ratelimit_cleanup_secs; forcing 3600."
        set ratelimit_cleanup_secs 3600
    }
    if {![string is integer -strict $ratelimit_maxentries] || $ratelimit_maxentries < 100} {
        putlog "winhelp.tcl: invalid ratelimit_maxentries; forcing 5000."
        set ratelimit_maxentries 5000
    }
    if {$output ni {channel msg notice}} {
        putlog "winhelp.tcl: invalid output \"$output\"; forcing channel."
        set output "channel"
    }
    if {[string trim $trigger] eq ""} {
        putlog "winhelp.tcl: empty trigger; forcing !winhelp."
        set trigger "!winhelp"
    }
}

# ---- Load topic/command data (windows_help/windows_topic_desc/etc.) ----
# Cleared and re-sourced fresh every time this file loads (initial load
# AND rehash), rather than merged into whatever was already there. A
# plain `source` with no clearing step means a topic removed from
# win_data.tcl would silently keep answering from stale in-memory data
# after a rehash -- the array entry is never removed just because the
# `set ::windows_help(<topic>) {...}` line for it disappeared from the
# file, since `array set arr {}` (what an accidental re-source would do)
# is a no-op merge, not a reset. Clearing first makes runtime state
# always match exactly what's in the file on disk.
set ::winhelp_datafile \
    [file join [file dirname [info script]] "win_data.tcl"]

# A syntax error (or anything else that throws) partway through
# win_data.tcl is caught, so it can't abort the rest of this file (the
# procs and the bind below). On a failed (re)load the data that was
# loaded before is put back, so a broken edit + .rehash keeps serving the
# last good topics; on the very first load it degrades to "no topics".
# Runs in a proc so its working variables don't leak into the global
# namespace.
proc winhelp::load_data {} {
    set arrs {::windows_help ::windows_topic_desc ::windows_topic_chapter ::windows_help_detail}
    set saved {}
    foreach a $arrs {
        if {[array exists $a]} { lappend saved [array get $a] } else { lappend saved {} }
        catch { array unset $a }
    }
    set ok 0
    if {![file isfile $::winhelp_datafile]} {
        putlog "winhelp.tcl: ERROR - could not find $::winhelp_datafile"
    } elseif {[catch {uplevel #0 [list source $::winhelp_datafile]} err]} {
        putlog "winhelp.tcl: ERROR - failed to source $::winhelp_datafile: $err"
    } else {
        set ok 1
    }
    if {!$ok} {
        foreach a $arrs s $saved {
            catch { array unset $a }
            array set $a $s
        }
        if {[array size ::windows_help]} {
            putlog "winhelp.tcl: keeping the [array size ::windows_help] topics loaded before."
        }
    }
    foreach a $arrs { if {![array exists $a]} { array set $a {} } }
    set ::windows_topics [lsort [array names ::windows_help]]
    return $ok
}
winhelp::load_data

# Is $chan on the hardcoded allow-list? A query/PM/DCC call (chan eq "")
# always passes -- the list only restricts which CHANNELS the trigger
# works in. Case-insensitive so #Foo in allowed_chans matches #foo.
proc winhelp::chan_allowed {chan} {
    variable allowed_chans
    if {$chan eq ""} { return 1 }
    foreach c $allowed_chans {
        if {[string equal -nocase $chan $c]} { return 1 }
    }
    return 0
}

proc winhelp::id {nick host} {
    set nick [string range $nick 0 64]
    set host [string range $host 0 128]
    return [string tolower "$nick!$host"]
}

# Returns 1 (and does NOT record a hit) if the user is still on cooldown.
# Returns 0 and records this hit if they're clear to proceed. Identical
# scheme to masterhelp::ratelimited / bsdhelp::ratelimited / debhelp::ratelimited.
proc winhelp::ratelimited {nick host topickey} {
    variable ratelimit_secs
    variable ratelimit_scope
    variable ratelimit_maxentries
    variable last_global
    variable last_percmd

    set now [clock seconds]
    set id  [winhelp::id $nick $host]
    set key "$id,$topickey"
    set blocked 0

    set use_global [expr {$ratelimit_scope eq "global" || $ratelimit_scope eq "both"}]
    set use_percmd [expr {$ratelimit_scope eq "percmd" || $ratelimit_scope eq "both"}]

    if {$use_global} {
        if {[info exists last_global($id)] && ($now - $last_global($id)) < $ratelimit_secs} {
            set blocked 1
        }
    }
    if {!$blocked && $use_percmd} {
        if {[info exists last_percmd($key)] && ($now - $last_percmd($key)) < $ratelimit_secs} {
            set blocked 1
        }
    }

    if {!$blocked} {
        if {$use_global} {
            if {[array size last_global] >= $ratelimit_maxentries} {
                winhelp::evict_oldest last_global
            }
            set last_global($id) $now
        }
        if {$use_percmd} {
            if {[array size last_percmd] >= $ratelimit_maxentries} {
                winhelp::evict_oldest last_percmd
            }
            set last_percmd($key) $now
        }
    }
    return $blocked
}

proc winhelp::evict_oldest {arrname} {
    upvar #0 ::winhelp::$arrname arr
    set oldest_key ""
    set oldest_val 0
    foreach k [array names arr] {
        if {$oldest_key eq "" || $arr($k) < $oldest_val} {
            set oldest_key $k
            set oldest_val $arr($k)
        }
    }
    if {$oldest_key ne ""} { unset arr($oldest_key) }
}

# Strip control characters (keeping ^B bold) so nothing a caller types
# can inject a second IRC line, CTCP or colour codes.
proc winhelp::safe {s} {
    regsub -all {[\x00\x01\x03-\x1f\x7f-\x9f\u2028-\u202e\u2066-\u2069]} $s "" s
    return $s
}

# Split text into chunks of at most $max bytes (UTF-8), breaking at a
# space where possible, so a long line is sent in full over several
# lines instead of being cut off at the IRC line limit.
proc winhelp::chunks {s {max 400}} {
    if {![string is integer -strict $max] || $max < 4} {error "invalid IRC chunk size"}
    set out {}
    while {[string length $s] > $max || [string length [encoding convertto utf-8 $s]] > $max} {
        set cut [string range $s 0 [expr {$max-1}]]
        while {[string length [encoding convertto utf-8 $cut]] > $max} {
            set cut [string range $cut 0 end-1]
        }
        regsub {[\ud800-\udbff]$} $cut "" cut
        if {$cut eq ""} {error "invalid UTF-8 boundary"}
        set sp [string last " " $cut]
        if {$sp > [expr {[string length $cut] / 2}]} { set cut [string range $cut 0 [expr {$sp - 1}]] }
        lappend out $cut
        set s [string trimleft [string range $s [string length $cut] end]]
    }
    if {$s ne ""} { lappend out $s }
    return $out
}

# One switch for target+verb, same reasoning as masterhelp::send /
# debhelp::send: picking them via two separate switches let the cases
# silently drift apart. The target is stripped of spaces, commas and
# control bytes, so a crafted nick/channel can't inject a second raw IRC
# line or a second target.
proc winhelp::send {nick chan text} {
    variable output
    set text [winhelp::safe $text]

    switch -- $output {
        channel { set target $chan; set verb PRIVMSG }
        msg     { set target $nick; set verb PRIVMSG }
        default { set target $nick; set verb NOTICE  }
    }

    # output=channel with no channel in context: notice the caller instead.
    if {$target eq ""} {
        set target $nick
        set verb   NOTICE
    }
    if {$target eq "" || $text eq "" || [regexp {[\x00-\x20,\x7f]} $target]} {return}

    # puthelp: help output goes on the low-priority queue, so a burst of
    # lookups can't delay the bot's own server traffic.
    foreach line [winhelp::chunks $text] {
        puthelp "$verb $target :$line"
    }
}

# Arm/re-arm the stale rate-limit-entry sweep, killing any previously
# scheduled one first so a rehash can't stack duplicate timers.
proc winhelp::schedule_cleanup {} {
    variable ratelimit_cleanup_secs
    catch {
        foreach t [utimers] {
            if {[lindex $t 1] eq "winhelp::cleanup"} { killutimer [lindex $t 2] }
        }
    }
    catch { utimer $ratelimit_cleanup_secs winhelp::cleanup }
}

proc winhelp::cleanup {} {
    # Re-armed FIRST: it used to be the last line, so one error in the
    # sweep below ended the periodic cleanup until the next restart.
    winhelp::schedule_cleanup
    variable last_global
    variable last_percmd
    variable ratelimit_secs

    set keep 7200
    if {($ratelimit_secs * 2) > $keep} { set keep [expr {$ratelimit_secs * 2}] }
    set cutoff [expr {[clock seconds] - $keep}]

    foreach key [array names last_global] {
        if {$last_global($key) < $cutoff} { unset last_global($key) }
    }
    foreach key [array names last_percmd] {
        if {$last_percmd($key) < $cutoff} { unset last_percmd($key) }
    }

}

proc winhelp::list_topics {nick chan} {
    variable footer
    variable trigger

    winhelp::send $nick $chan "Windows Help topics (use \x02$trigger <topic>\x02):"

    foreach t $::windows_topics {
        set desc ""
        if {[info exists ::windows_topic_desc($t)]} {
            set desc " - $::windows_topic_desc($t)"
        }
        winhelp::send $nick $chan "  \002$t\002$desc"
    }
    winhelp::send $nick $chan $footer
}

# Bolds the command/keyword portion of a help entry -- everything before
# the first " - " -- leaving its description plain, e.g.
# "winget upgrade --all - Upgrade every upgradable package" becomes
# "\002winget upgrade --all\002 - Upgrade every upgradable package".
# Entries with no " - " separator (rare free-text notes in win_data.tcl)
# are sent as-is.
proc winhelp::bold_entry {entry} {
    set idx [string first " - " $entry]
    if {$idx == -1} { return $entry }
    set cmd  [string range $entry 0 [expr {$idx - 1}]]
    set rest [string range $entry $idx end]
    return "\002$cmd\002$rest"
}

proc winhelp::show_topic {nick chan topic} {
    if {![info exists ::windows_help($topic)]} {
        set bolded {}
        foreach t $::windows_topics { lappend bolded "\002$t\002" }
        winhelp::send $nick $chan \
            "Unknown Windows topic '$topic'. Available topics: [join $bolded {, }]"
        return
    }

    set header "== Windows Help: \002$topic\002 =="
    if {[info exists ::windows_topic_chapter($topic)]} {
        append header " ($::windows_topic_chapter($topic))"
    }
    winhelp::send $nick $chan $header

    foreach entry [set ::windows_help($topic)] {
        winhelp::send $nick $chan [winhelp::bold_entry $entry]
    }
}

# Given a help entry like "winget install <id> - Install a package", return
# just its command portion, lowercased, with any <placeholder> tokens
# stripped out -- e.g. "winget install". Entries with no " - " separator
# (rare free-text notes) are returned lowercased as-is.
proc winhelp::entry_cmd_words {entry} {
    set idx [string first " - " $entry]
    if {$idx == -1} {
        set cmdpart $entry
    } else {
        set cmdpart [string range $entry 0 [expr {$idx - 1}]]
    }
    set norm [string tolower [regsub -all {<[^>]*>} $cmdpart ""]]
    return [regexp -all -inline {\S+} $norm]
}

# Finds the entry in $topic whose command starts with the words the
# caller typed (case-insensitive, e.g. "upgrade" matches "winget upgrade",
# "winget upgrade --all" matches "winget upgrade --all" but not
# "winget upgrade").
# When several entries match, the one with the FEWEST command words wins
# (first in the topic on a tie), so a shorter exact entry beats an earlier,
# longer one that merely starts with the same words (e.g. "winget install"
# finds "winget install <id>", not "winget install --id <id> --version
# <ver>"). Returns the matching entry's index, or -1 if nothing matches.
proc winhelp::match_entry {topic argwords} {
    if {![info exists ::windows_help($topic)]} { return -1 }
    set n [llength $argwords]
    set entries [set ::windows_help($topic)]
    set best -1
    set bestlen 0
    for {set i 0} {$i < [llength $entries]} {incr i} {
        set words [winhelp::entry_cmd_words [lindex $entries $i]]

        # Many topics (winget, services, disks...) have every entry start
        # with the same word as the topic name itself (e.g. topic
        # "winget", entry "winget upgrade"). Requiring the caller to
        # repeat it back -- "!winhelp winget winget upgrade" -- would be
        # annoying, so if an entry's first word matches the topic name,
        # also try the match against its words with that leading word
        # dropped, letting "!winhelp winget upgrade" reach "winget
        # upgrade" directly.
        set candidates [list $words]
        if {[llength $words] > 1 && [lindex $words 0] eq $topic} {
            lappend candidates [lrange $words 1 end]
        }

        foreach cand $candidates {
            if {[llength $cand] < $n} { continue }
            if {[lrange $cand 0 [expr {$n - 1}]] eq $argwords} {
                if {$best < 0 || [llength $cand] < $bestlen} {
                    set best $i
                    set bestlen [llength $cand]
                }
            }
        }
    }
    return $best
}

# "!winhelp <topic> <command...>" -- shows the full, in-depth write-up
# for one specific command under a topic, instead of the one-line summary
# from the topic listing. Falls back to just re-showing that one-liner
# (bolded) if no extended write-up has been added yet for it in
# ::windows_help_detail, and to an "unknown command" message if the words
# given don't match any entry under that topic at all.
proc winhelp::show_command {nick chan topic argwords} {
    set idx [winhelp::match_entry $topic $argwords]
    if {$idx == -1} {
        set bolded {}
        foreach e [set ::windows_help($topic)] {
            set w [winhelp::entry_cmd_words $e]
            if {[llength $w] > 1 && [lindex $w 0] eq $topic} {
                set w [lrange $w 1 end]
            }
            if {[llength $w]} { lappend bolded "\002[lindex $w 0]\002" }
        }
        winhelp::send $nick $chan \
            "Unknown command '[join $argwords { }]' under Windows topic '\002$topic\002'. Commands in this topic: [join [lsort -unique $bolded] {, }]"
        return
    }

    set entry [lindex [set ::windows_help($topic)] $idx]
    winhelp::send $nick $chan "== Windows Help: \002$topic\002 -> [winhelp::bold_entry $entry] =="

    set detail ""
    if {[info exists ::windows_help_detail($topic)]} {
        set dlist [set ::windows_help_detail($topic)]
        if {$idx < [llength $dlist]} { set detail [lindex $dlist $idx] }
    }

    if {$detail ne ""} {
        foreach line [split $detail "\n"] {
            if {[string trim $line] ne ""} { winhelp::send $nick $chan $line }
        }
    } else {
        winhelp::send $nick $chan "(No extended write-up yet for this command -- here's the summary again:)"
        winhelp::send $nick $chan [winhelp::bold_entry $entry]
    }
}

proc winhelp::cmd {nick host hand chan arg} {
    # Hardcoded channel allow-list, checked before anything else -- an
    # unlisted channel gets total silence (no rate-limit hit recorded,
    # no reply of any kind). See `allowed_chans` at the top of this file.
    if {![winhelp::chan_allowed $chan]} { return }

    # regexp tokenizing instead of [split [string trim $arg]]: split
    # turns a run of spaces into empty list elements, which would break
    # the command-word match. \S+ simply ignores extra spacing.
    set args [regexp -all -inline {\S+} $arg]
    set first [lindex $args 0]

    # --- Totally bare "!winhelp": list all topics ---
    if {$first eq ""} {
        if {[winhelp::ratelimited $nick $host "index"]} { return }
        winhelp::list_topics $nick $chan
        return
    }

    set topic [string tolower $first]

    # --- "!winhelp <topic> <command...>": in-depth help for one command,
    #     rather than the whole topic's short-form listing. ---
    if {[llength $args] > 1 && [info exists ::windows_help($topic)]} {
        set argwords {}
        foreach w [lrange $args 1 end] { lappend argwords [string tolower $w] }
        # Capped so arbitrary typed text can't make the cooldown keys huge.
        set rlkey [string range "$topic [join $argwords { }]" 0 99]
        if {[winhelp::ratelimited $nick $host $rlkey]} { return }
        winhelp::show_command $nick $chan $topic $argwords
        return
    }

    if {[winhelp::ratelimited $nick $host [string range $topic 0 99]]} { return }

    winhelp::show_topic $nick $chan $topic
}

# Unbind whatever was actually bound last time, not the current
# trigger/flags variables, then bind and record the new registration.
# Done in a proc: the old global-scope `foreach {trig flags proc_name}`
# loop left ::trig/::flags/::proc_name/::err (and ::btrigger/::bflags/
# ::bproc) behind as globals -- and a global ::flags is exactly what
# breaks a sibling script's bare `set flags` (see the note at the top).
proc winhelp::rebind {} {
    variable bound_binds
    variable trigger
    variable flags
    foreach {t f p} $bound_binds {
        catch { unbind pub $f $t $p }
    }
    set bound_binds {}
    if {[catch {bind pub $flags $trigger winhelp::cmd} err]} {
        putlog "winhelp.tcl: failed to bind $trigger (flags \"$flags\"): $err"
    } else {
        lappend bound_binds $trigger $flags winhelp::cmd
    }
}
winhelp::rebind

putlog "winhelp.tcl loaded (trigger=$winhelp::trigger, flags=$winhelp::flags, output=$winhelp::output, allowed_chans=[join $winhelp::allowed_chans {, }]): [llength $::windows_topics] topics"

winhelp::schedule_cleanup
