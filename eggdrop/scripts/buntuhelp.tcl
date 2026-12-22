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
#  buntuhelp.tcl - "!buntuhelp" Ubuntu command/documentation reference
#
#  Sourced from Ubuntu's own official documentation:
#    Ubuntu Server Guide  - https://ubuntu.com/server/docs
#    Ubuntu Desktop Guide - https://help.ubuntu.com/stable/ubuntu-help/
#    Ubuntu Documentation - https://documentation.ubuntu.com/
#    Ubuntu manpages      - https://manpages.ubuntu.com/
#    Snapcraft docs       - https://snapcraft.io/docs
#    Netplan docs         - https://netplan.readthedocs.io/
#
#  All topic/command DATA lives in buntu_data.tcl (same directory).
#  This file is bot LOGIC only -- edit buntu_data.tcl to add or change
#  topics/commands without touching anything below.
#
#  This is the Ubuntu-only sibling of debhelp.tcl/bsdhelp.tcl: same
#  structure, rate limiting, output-mode switch, safe()/send() and
#  bind-hardening patterns, just scoped to Ubuntu so there's no OS-name
#  parsing. Built by copying debhelp.tcl's proven pattern and swapping
#  debhelp -> buntuhelp / debian -> ubuntu throughout, so anything fixed
#  there in the future (rate-limit scope, tokenizing, bind-leak guards)
#  is worth checking here too.
#
#  Usage:
#    !buntuhelp                    -> list all topics
#    !buntuhelp <topic>            -> show commands/info for that topic, e.g. "apt"
#    !buntuhelp <topic> <command>  -> in-depth write-up for ONE command under
#                                      that topic instead of the short-form
#                                      one-liner, e.g. "!buntuhelp users sudo"
#                                      or "!buntuhelp apt full-upgrade" (multi-
#                                      word commands work too). Falls back to
#                                      the one-liner if no write-up exists yet
#                                      for that command in buntu_data.tcl.
#
#  There is deliberately NO public/IRC command to change where responses go
#  or which channels this responds in -- both are config, edited directly
#  in this file by whoever maintains the bot:
#
#    variable output        -- single hardcoded mode for ALL replies:
#                               channel = reply in the channel
#                               notice  = NOTICE to the caller (private)
#                               msg     = PRIVMSG to the caller (private)
#    variable allowed_chans -- the only channels buntuhelp responds in.
#                               A query/PM/DCC call (chan eq "") always
#                               works regardless of this list.
#
#  buntuhelp::chan_allowed checks $chan against allowed_chans before cmd
#  does anything else -- an unlisted channel gets total silence, not an
#  error.

#  Rate limiting, the safe()/single-switch send(), and the bind/unbind
#  hardening below are the same patterns masterhelp.tcl/debhelp.tcl/
#  bsdhelp.tcl use, carried over here for consistency across the bot's
#  help commands.
#
#  Same hardening as debhelp.tcl, applied here from the start rather than
#  as a later pass:
#   - buntu_data.tcl's arrays are unset before every (re)source instead
#     of merged into whatever was already loaded, so removing a topic
#     from the data file actually removes it at runtime instead of
#     leaving a stale entry live until the next full bot restart.
#   - the source of buntu_data.tcl is caught: a syntax error in the
#     data file degrades to "no topics loaded" instead of aborting every
#     proc definition (including the bind registration) below it.
#   - !buntuhelp's argument tokenizing uses a \S+ regexp scan, not
#     [split], so a run of more than one space/tab (e.g. "apt  install")
#     can't produce an empty-string list element and silently break the
#     topic/command-word lookup.
#
#  Brought up to parity with debhelp.tcl's later hardening pass:
#   - added "!buntuhelp <topic> <command>" (see buntu_data.tcl's
#     ::ubuntu_help_detail array): looks up the one matching entry under
#     that topic by its command word(s) and prints its full, multi-line
#     write-up instead of the topic's short one-liner. Falls back to the
#     one-liner with a note if a write-up hasn't been added yet, and to a
#     per-topic "unknown command" list if the words don't match anything.
#     Rate-limited per topic+command like any other subcommand.
#   - ::ubuntu_help_detail is now unset alongside the other data arrays
#     before every (re)source of buntu_data.tcl, so a removed write-up
#     actually disappears at runtime instead of surviving until restart.
#   - unlike debhelp.tcl/archhelp.tcl, buntuhelp.tcl has no "set"/"mode"
#     (or any other) runtime subcommand -- see the header above: trigger,
#     flags, output, and allowed_chans are all hardcoded, edit-the-file-
#     and-rehash config, with no IRC command that touches them. So there
#     is no reserved word a data-file topic name could collide with, and
#     no drop/collision-logging step is needed here. ::ubuntu_topics is
#     simply built from [lsort [array names ::ubuntu_help]] right after
#     sourcing buntu_data.tcl, so the topic listing is always alphabetical
#     and always matches exactly what's currently loaded.
#
#  trigger/output/allowed_chans/ratelimit_*/footer are plain `set`, which
#  re-applies the file's current literal on every (re)source, so editing
#  one and running .rehash takes effect immediately. `flags` keeps a bare
#  `variable flags` before its `set` (see the note at the top of the
#  namespace below).
# ============================================================

namespace eval buntuhelp {
    # NOTE on `set` vs `variable` below: these are hardcoded config knobs
    # meant to be changed by editing this file and running .rehash (no
    # runtime command touches them). Plain `set` applies the current
    # literal on the initial load and on every rehash. last_global/
    # last_percmd/bound_binds below are the opposite: they must survive a
    # rehash, so they are declared with a bare `variable` plus an
    # existence guard.
    set trigger "!buntuhelp"
    # `flags` needs an explicit `variable` declaration before the `set`:
    # if a GLOBAL ::flags exists, a bare `set flags` inside `namespace eval`
    # writes that global instead of creating ::buntuhelp::flags. (Such a
    # global used to be created by the bind loops at the bottom of this
    # file and its siblings, which ran `foreach {trig flags proc_name}` at
    # global scope; this file now binds from inside a proc.)
    variable flags
    set flags   "-|-"      ;# who may use !buntuhelp: -|- everyone
    set output  "notice"  ;# channel | msg | notice -- HARDCODED. Edit
                            # this value directly to change where every
                            # reply goes; there is no IRC command that
                            # changes it at runtime.

    # The only channels buntuhelp will respond in. Lowercase or not,
    # matching is case-insensitive (see buntuhelp::chan_allowed). Edit this
    # list directly -- there is no public/IRC command that changes it. A
    # call with no channel (query/PM/DCC) always passes, regardless of
    # this list.
    set allowed_chans {#yourchannel #debian #mafia #yourchannel2}

    # --- rate limiting (same scheme as masterhelp.tcl / debhelp.tcl) ---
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
    set footer "Sources: Ubuntu Server Guide, Ubuntu Desktop Guide, and https://documentation.ubuntu.com/"

    # ---- Validate config at load time (same defensive style as masterhelp.tcl) ----
    if {$ratelimit_scope ni {global percmd both}} {
        putlog "buntuhelp.tcl: invalid ratelimit_scope \"$ratelimit_scope\"; forcing both."
        set ratelimit_scope "both"
    }
    if {![string is integer -strict $ratelimit_secs] || $ratelimit_secs < 0} {
        putlog "buntuhelp.tcl: invalid ratelimit_secs; forcing 10."
        set ratelimit_secs 10
    }
    if {![string is integer -strict $ratelimit_cleanup_secs] || $ratelimit_cleanup_secs < 60} {
        putlog "buntuhelp.tcl: invalid ratelimit_cleanup_secs; forcing 3600."
        set ratelimit_cleanup_secs 3600
    }
    if {![string is integer -strict $ratelimit_maxentries] || $ratelimit_maxentries < 100} {
        putlog "buntuhelp.tcl: invalid ratelimit_maxentries; forcing 5000."
        set ratelimit_maxentries 5000
    }
    if {$output ni {channel msg notice}} {
        putlog "buntuhelp.tcl: invalid output \"$output\"; forcing notice."
        set output "notice"
    }
    if {[string trim $trigger] eq ""} {
        putlog "buntuhelp.tcl: empty trigger; forcing !buntuhelp."
        set trigger "!buntuhelp"
    }
}

# ---- Load topic/command data (ubuntu_help/ubuntu_topic_desc/etc.) ----
# Cleared and re-sourced fresh every time this file loads (initial load
# AND rehash), rather than merged into whatever was already there. A
# plain `source` with no clearing step means a topic removed from
# buntu_data.tcl would silently keep answering from stale in-memory data
# after a rehash -- the array entry is never removed just because the
# `set ::ubuntu_help(<topic>) {...}` line for it disappeared from the
# file, since `array set arr {}` (what an accidental re-source would do)
# is a no-op merge, not a reset. Clearing first makes runtime state
# always match exactly what's in the file on disk.
set ::buntuhelp_datafile \
    [file join [file dirname [info script]] "buntu_data.tcl"]

# A syntax error (or anything else that throws) partway through
# buntu_data.tcl is caught, so it can't abort the rest of this file (the
# procs and the bind below). On a failed (re)load the data that was
# loaded before is put back, so a broken edit + .rehash keeps serving the
# last good topics; on the very first load it degrades to "no topics".
# Runs in a proc so its working variables don't leak into the global
# namespace.
proc buntuhelp::load_data {} {
    set arrs {::ubuntu_help ::ubuntu_topic_desc ::ubuntu_topic_chapter ::ubuntu_help_detail}
    set saved {}
    foreach a $arrs {
        if {[array exists $a]} { lappend saved [array get $a] } else { lappend saved {} }
        catch { array unset $a }
    }
    set ok 0
    if {![file isfile $::buntuhelp_datafile]} {
        putlog "buntuhelp.tcl: ERROR - could not find $::buntuhelp_datafile"
    } elseif {[catch {uplevel #0 [list source $::buntuhelp_datafile]} err]} {
        putlog "buntuhelp.tcl: ERROR - failed to source $::buntuhelp_datafile: $err"
    } else {
        set ok 1
    }
    if {!$ok} {
        foreach a $arrs s $saved {
            catch { array unset $a }
            array set $a $s
        }
        if {[array size ::ubuntu_help]} {
            putlog "buntuhelp.tcl: keeping the [array size ::ubuntu_help] topics loaded before."
        }
    }
    foreach a $arrs { if {![array exists $a]} { array set $a {} } }
    set ::ubuntu_topics [lsort [array names ::ubuntu_help]]
    return $ok
}
buntuhelp::load_data

# Is $chan on the hardcoded allow-list? A query/PM/DCC call (chan eq "")
# always passes -- the list only restricts which CHANNELS the trigger
# works in. Case-insensitive so #Foo in allowed_chans matches #foo.
proc buntuhelp::chan_allowed {chan} {
    variable allowed_chans
    if {$chan eq ""} { return 1 }
    foreach c $allowed_chans {
        if {[string equal -nocase $chan $c]} { return 1 }
    }
    return 0
}

proc buntuhelp::id {nick host} {
    set nick [string range $nick 0 64]
    set host [string range $host 0 128]
    return [string tolower "$nick!$host"]
}

# Returns 1 (and does NOT record a hit) if the user is still on cooldown.
# Returns 0 and records this hit if they're clear to proceed. Identical
# scheme to masterhelp::ratelimited / debhelp::ratelimited.
proc buntuhelp::ratelimited {nick host topickey} {
    variable ratelimit_secs
    variable ratelimit_scope
    variable ratelimit_maxentries
    variable last_global
    variable last_percmd

    set now [clock seconds]
    set id  [buntuhelp::id $nick $host]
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
                buntuhelp::evict_oldest last_global
            }
            set last_global($id) $now
        }
        if {$use_percmd} {
            if {[array size last_percmd] >= $ratelimit_maxentries} {
                buntuhelp::evict_oldest last_percmd
            }
            set last_percmd($key) $now
        }
    }
    return $blocked
}

proc buntuhelp::evict_oldest {arrname} {
    upvar #0 ::buntuhelp::$arrname arr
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
proc buntuhelp::safe {s} {
    regsub -all {[\x00\x01\x03-\x1f\x7f-\x9f\u2028-\u202e\u2066-\u2069]} $s "" s
    return $s
}

# Split text into chunks of at most $max bytes (UTF-8), breaking at a
# space where possible, so a long write-up is sent in full over several
# lines instead of being cut off at the IRC line limit.
proc buntuhelp::chunks {s {max 400}} {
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
# silently drift apart.
proc buntuhelp::send {nick chan text} {
    variable output
    set mode $output
    set text [buntuhelp::safe $text]

    switch -- $mode {
        channel { set target $chan; set verb PRIVMSG }
        msg     { set target $nick; set verb PRIVMSG }
        default { set target $nick; set verb NOTICE  }
    }

    if {$target eq ""} {
        set target $nick
        set verb   NOTICE
    }
    # A target is one nick or channel: no spaces, commas or controls.
    if {$target eq "" || $text eq "" || [regexp {[\x00-\x20,\x7f]} $target]} {return}

    # puthelp: help output goes on the low-priority queue, so a burst of
    # lookups can't delay the bot's own server traffic.
    foreach line [buntuhelp::chunks $text] {
        puthelp "$verb $target :$line"
    }
}

# Arm/re-arm the stale rate-limit-entry sweep, killing any previously
# scheduled one first so a rehash can't stack duplicate timers.
proc buntuhelp::schedule_cleanup {} {
    variable ratelimit_cleanup_secs
    catch {
        foreach t [utimers] {
            if {[lindex $t 1] eq "buntuhelp::cleanup"} { killutimer [lindex $t 2] }
        }
    }
    catch { utimer $ratelimit_cleanup_secs buntuhelp::cleanup }
}

proc buntuhelp::cleanup {} {
    # Re-armed FIRST: it used to be the last line, so one error in the
    # sweep below ended the periodic cleanup until the next restart.
    buntuhelp::schedule_cleanup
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

proc buntuhelp::list_topics {nick chan} {
    variable footer
    variable trigger
    buntuhelp::send $nick $chan "Ubuntu Help topics (use \x02$trigger <topic>\x02):"

    foreach t $::ubuntu_topics {
        set desc ""
        if {[info exists ::ubuntu_topic_desc($t)]} {
            set desc " - $::ubuntu_topic_desc($t)"
        }
        buntuhelp::send $nick $chan "  \002$t\002$desc"
    }
    buntuhelp::send $nick $chan $footer
}

# Bolds the command/keyword portion of a help entry -- everything before
# the first " - " -- leaving its description plain, e.g.
# "apt update - Refresh the local package index" becomes
# "\002apt update\002 - Refresh the local package index". Entries with no
# " - " separator (rare free-text notes in buntu_data.tcl) are sent as-is.
proc buntuhelp::bold_entry {entry} {
    set idx [string first " - " $entry]
    if {$idx == -1} { return $entry }
    set cmd  [string range $entry 0 [expr {$idx - 1}]]
    set rest [string range $entry $idx end]
    return "\002$cmd\002$rest"
}

proc buntuhelp::show_topic {nick chan topic} {
    if {![info exists ::ubuntu_help($topic)]} {
        set bolded {}
        foreach t $::ubuntu_topics { lappend bolded "\002$t\002" }
        buntuhelp::send $nick $chan \
            "Unknown Ubuntu topic '$topic'. Available topics: [join $bolded {, }]"
        return
    }

    set header "== Ubuntu Help: \002$topic\002 =="
    if {[info exists ::ubuntu_topic_chapter($topic)]} {
        append header " ($::ubuntu_topic_chapter($topic))"
    }
    buntuhelp::send $nick $chan $header

    foreach entry [set ::ubuntu_help($topic)] {
        buntuhelp::send $nick $chan [buntuhelp::bold_entry $entry]
    }
}

# Given a help entry like "apt install <pkg> - Install a package", return
# just its command portion, lowercased, with any <placeholder> tokens
# stripped out -- e.g. "apt install". Entries with no " - " separator
# (rare free-text notes) are returned lowercased as-is.
proc buntuhelp::entry_cmd_words {entry} {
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
# caller typed (case-insensitive, e.g. "sudo" matches "sudo <command>",
# "apt update" matches "apt update" but not "apt upgrade"). An EXACT
# match wins over a prefix match anywhere in the topic, so "kernel
# modprobe" finds "modprobe <module>", not the earlier "modprobe -r".
# Returns the matching entry's index, or -1 if nothing matches.
proc buntuhelp::match_entry {topic argwords} {
    if {![info exists ::ubuntu_help($topic)]} { return -1 }
    set n [llength $argwords]
    set entries [set ::ubuntu_help($topic)]
    set prefix -1
    for {set i 0} {$i < [llength $entries]} {incr i} {
        set words [buntuhelp::entry_cmd_words [lindex $entries $i]]

        # Many topics (apt, systemd, snap...) have every entry start with
        # the same word as the topic name itself (e.g. topic "apt", entry
        # "apt update"). Requiring the caller to repeat it back --
        # "!buntuhelp apt apt update" -- would be annoying, so if an
        # entry's first word matches the topic name, also try the match
        # against its words with that leading word dropped, letting
        # "!buntuhelp apt update" reach "apt update" directly.
        set candidates [list $words]
        if {[llength $words] > 1 && [lindex $words 0] eq $topic} {
            lappend candidates [lrange $words 1 end]
        }

        foreach cand $candidates {
            if {[llength $cand] < $n} { continue }
            if {[lrange $cand 0 [expr {$n - 1}]] eq $argwords} {
                if {[llength $cand] == $n} { return $i }
                if {$prefix < 0} { set prefix $i }
            }
        }
    }
    return $prefix
}

# "!buntuhelp <topic> <command...>" -- shows the full, in-depth write-up
# for one specific command under a topic, instead of the one-line
# summary from the topic listing. Falls back to just re-showing that
# one-liner (bolded) if no extended write-up has been added yet for it
# in ::ubuntu_help_detail, and to an "unknown command" message if the
# words given don't match any entry under that topic at all.
proc buntuhelp::show_command {nick chan topic argwords} {
    set idx [buntuhelp::match_entry $topic $argwords]
    if {$idx == -1} {
        set bolded {}
        foreach e [set ::ubuntu_help($topic)] {
            set w [buntuhelp::entry_cmd_words $e]
            if {[llength $w] > 1 && [lindex $w 0] eq $topic} {
                set w [lrange $w 1 end]
            }
            if {[llength $w]} { lappend bolded "\002[lindex $w 0]\002" }
        }
        buntuhelp::send $nick $chan \
            "Unknown command '[join $argwords { }]' under Ubuntu topic '\002$topic\002'. Commands in this topic: [join [lsort -unique $bolded] {, }]"
        return
    }

    set entry [lindex [set ::ubuntu_help($topic)] $idx]
    buntuhelp::send $nick $chan "== Ubuntu Help: \002$topic\002 -> [buntuhelp::bold_entry $entry] =="

    set detail ""
    if {[info exists ::ubuntu_help_detail($topic)]} {
        set dlist [set ::ubuntu_help_detail($topic)]
        if {$idx < [llength $dlist]} { set detail [lindex $dlist $idx] }
    }

    if {$detail ne ""} {
        foreach line [split $detail "\n"] {
            if {[string trim $line] ne ""} { buntuhelp::send $nick $chan $line }
        }
    } else {
        buntuhelp::send $nick $chan "(No extended write-up yet for this command -- here's the summary again:)"
        buntuhelp::send $nick $chan [buntuhelp::bold_entry $entry]
    }
}

proc buntuhelp::cmd {nick host hand chan arg} {
    # Hardcoded channel allow-list, checked before anything else -- an
    # unlisted channel gets total silence (no rate-limit hit recorded,
    # no reply of any kind). See `allowed_chans` at the top of this file.
    if {![buntuhelp::chan_allowed $chan]} { return }

    # regexp tokenizing instead of [split [string trim $arg]]: split
    # turns a run of spaces into empty list elements, which would break
    # the command-word match. \S+ simply ignores extra spacing.
    set args [regexp -all -inline {\S+} $arg]
    set first [lindex $args 0]

    # --- Totally bare "!buntuhelp": list all topics ---
    if {$first eq ""} {
        if {[buntuhelp::ratelimited $nick $host "index"]} { return }
        buntuhelp::list_topics $nick $chan
        return
    }

    set topic [string tolower $first]

    # --- "!buntuhelp <topic> <command...>": in-depth help for one
    #     command, rather than the whole topic's short-form listing. ---
    if {[llength $args] > 1 && [info exists ::ubuntu_help($topic)]} {
        set argwords {}
        foreach w [lrange $args 1 end] { lappend argwords [string tolower $w] }
        # Capped so arbitrary typed text can't make the cooldown keys huge.
        set rlkey [string range "$topic [join $argwords { }]" 0 99]
        if {[buntuhelp::ratelimited $nick $host $rlkey]} { return }
        buntuhelp::show_command $nick $chan $topic $argwords
        return
    }

    if {[buntuhelp::ratelimited $nick $host [string range $topic 0 99]]} { return }

    buntuhelp::show_topic $nick $chan $topic
}

# Unbind whatever was actually bound last time, not the current
# trigger/flags variables, then bind and record the new registration.
# Done in a proc: the old global-scope `foreach {trig flags proc_name}`
# loop left ::trig/::flags/::proc_name/::err (and ::btrigger/::bflags/
# ::bproc) behind as globals -- and a global ::flags is exactly what
# breaks a sibling script's bare `set flags` (see the note at the top).
proc buntuhelp::rebind {} {
    variable bound_binds
    variable trigger
    variable flags
    foreach {t f p} $bound_binds {
        catch { unbind pub $f $t $p }
    }
    set bound_binds {}
    if {[catch {bind pub $flags $trigger buntuhelp::cmd} err]} {
        putlog "buntuhelp.tcl: failed to bind $trigger (flags \"$flags\"): $err"
    } else {
        lappend bound_binds $trigger $flags buntuhelp::cmd
    }
}
buntuhelp::rebind

putlog "buntuhelp.tcl loaded (trigger=$buntuhelp::trigger, flags=$buntuhelp::flags, output=$buntuhelp::output, allowed_chans=[join $buntuhelp::allowed_chans {, }]): [llength $::ubuntu_topics] topics"

buntuhelp::schedule_cleanup
