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
#  bsdhelp.tcl - "!bsdhelp" BSD command reference
#
#  Covers three BSDs, each sourced from its own official reference:
#    freebsd  - https://docs.freebsd.org/en/books/handbook/
#    openbsd  - https://www.openbsdhandbook.com/
#    netbsd   - https://www.netbsd.org/docs/guide/en/
#
#  All topic/command DATA lives in bsd_data.tcl (same directory).
#  This file is bot LOGIC only -- edit bsd_data.tcl to add or
#  change topics/commands without touching anything below.
#
#  Usage:
#    !bsdhelp                    -> helpfile: how to reach each OS's lookup
#    !bsdhelp <anything>         -> same helpfile, no matter what follows --
#                                    !bsdhelp does NOT do topic/OS lookups
#                                    itself; see "!bsdhelp only ever shows
#                                    the helpfile" below.
#    !fbsdhelp                   -> list FreeBSD topics
#    !fbsdhelp <topic>           -> FreeBSD topic detail, e.g. "pkg"
#                                    !fbsdhelp <topic> <command> -> in-depth command write-up when available
#    !obsdhelp                   -> list OpenBSD topics
#    !obsdhelp <topic>           -> OpenBSD topic detail, e.g. "pf"
#                                    !obsdhelp <topic> <command> -> in-depth command write-up when available
#    !nbsdhelp                   -> list NetBSD topics
#    !nbsdhelp <topic>           -> NetBSD topic detail, e.g. "pkgsrc"
#                                    !nbsdhelp <topic> <command> -> in-depth command write-up when available
#
#  !bsdhelp only ever shows the helpfile: it used to also perform the
#  actual topic/OS lookup -- "!bsdhelp pkg" (default OS), "!bsdhelp
#  freebsd", "!bsdhelp openbsd pf" all worked directly. That's gone.
#  !bsdhelp with ANY argument now shows exactly what a bare !bsdhelp does;
#  every real lookup lives only under !fbsdhelp/!obsdhelp/!nbsdhelp
#  (bsdhelp::cmd_os).
#
#  There is deliberately NO public/IRC command to change where responses go
#  or which channels this responds in -- both are config, edited directly
#  in this file by whoever maintains the bot:
#
#    variable output        -- single hardcoded mode for ALL replies, shared
#                               by !bsdhelp and all three OS shortcuts:
#                               channel = reply in the channel
#                               notice  = NOTICE to the caller (private)
#                               msg     = PRIVMSG to the caller (private)
#    variable allowed_chans -- the only channels !bsdhelp/!fbsdhelp/
#                               !obsdhelp/!nbsdhelp respond in. A query/PM/
#                               DCC call (chan eq "") always works
#                               regardless of this list.
#
#  bsdhelp::chan_allowed checks $chan against allowed_chans before
#  anything else, in both bsdhelp::cmd (the bare trigger) and
#  bsdhelp::cmd_os (shared by all three OS shortcuts) -- an unlisted
#  channel gets total silence, not an error.
#
#  Rate limiting, the safe()/single-switch send(), and the bind/unbind
#  hardening below are the same patterns masterhelp.tcl uses for !bhelp,
#  carried over here for consistency across the bot's help commands.
#
#  Hardening pass (this revision):
#   - list_topics/print_index/show_topic's header now bold the
#     topic/OS-name portion of each line, matching debhelp.tcl's and
#     winhelp.tcl's convention (bold_entry already bolded the command
#     column inside show_topic's body; the topic-listing and index
#     lines were the one place left unbolded).
#   - safe() was stripping the full \x00-\x1f control-byte range, which
#     silently ate \x02 (bold) along with everything else -- every
#     bolded FreeBSD/OpenBSD/NetBSD name, topic name, and command in
#     print_index/list_topics/show_topic/bold_entry went out unbolded
#     because send() scrubbed it right back out before transmission.
#     Narrowed to just \r\n\001 (buntuhelp.tcl's/debhelp.tcl's safe()),
#     the same bytes this proc actually needs to strip, so bold
#     formatting survives.
#   - show_topic now falls back to a command search (find_command) when the
#     word given isn't a chapter name. Topics are chapters ("pkg",
#     "network"), not a command index, so "!bsdhelp wget" used to just say
#     "Unknown topic" even though wget is documented inside the network
#     chapter's entries for all three OSes. "!fbsdhelp wget" etc. now finds it there (matched
#     as a whole token against each entry's command column, not a bare
#     substring, and capped at 10 hits) instead of coming back empty.
#     Topic/command data itself lives in bsd_data.tcl, per the header
#     above -- this is bot logic reacting to whatever's there, not new
#     data baked into this file.
#   - !bsdhelp no longer does topic/OS lookups at all -- see "!bsdhelp only
#     ever shows the helpfile" above. bsdhelp::cmd's OS-resolution/
#     show_topic/list_topics dispatch was removed; ANY argument to
#     !bsdhelp (a topic, an OS name, garbage) now shows the same helpfile
#     as a bare !bsdhelp, rate-limited under that same "index" key so a
#     different nonsense argument each time can't be used to dodge a
#     percmd-scoped cooldown. print_index/list_topics/show_topic's own
#     "use !bsdhelp <os> <topic>" pointers were updated to point at the
#     matching shortcut (!fbsdhelp/!obsdhelp/!nbsdhelp) via the new
#     bsdhelp::os_shortcut, since !bsdhelp itself no longer does anything
#     with what follows it.
#   - Removed "!bsdhelp set"/"!bsdhelp mode" entirely, along with
#     output_bychan, effective_output, load_mode/save_mode, and the
#     bsdhelp.state file. There is no runtime/IRC path to change output
#     mode or channel scope anymore -- see the header usage note above.
#   - Added bsdhelp::chan_allowed + a hardcoded `allowed_chans` list,
#     checked before anything else in both bsdhelp::cmd and
#     bsdhelp::cmd_os. Edit `allowed_chans` in this file to add/remove
#     channels.
#   - trigger/flags/output/allowed_chans/trigger_fbsd/trigger_obsd/
#     trigger_nbsd/shortcut_flags/footer/ratelimit_* are set with plain
#     `set`, which re-applies the file's current literal on every
#     (re)source, so editing one of these and running .rehash takes
#     effect immediately.
#   - bsdhelp::reset_data now also unsets ::<os>_help_detail for each OS,
#     not just _help/_topic_desc/_topic_chapter. bsd_data.tcl's own
#     `array set ::<os>_help_detail {}` is a no-op MERGE, not a reset (see
#     the "Load topic/command data" comment below), so without this a
#     write-up removed or renamed in bsd_data.tcl kept answering from
#     stale in-memory data indefinitely across rehashes instead of
#     disappearing -- the exact class of array/rehash leak this file
#     otherwise guards against for the other three arrays.
# ============================================================

namespace eval bsdhelp {
    # NOTE on `set` vs `variable` below: these are hardcoded config knobs,
    # meant to be changed only by editing this file and running .rehash --
    # no runtime command touches them. Plain `set` applies the current
    # literal on the initial load and on every rehash. last_global/
    # last_percmd/bound_binds below are the opposite: they must survive a
    # rehash, so they are declared with a bare `variable` plus an
    # existence guard.
    set trigger "!bsdhelp"
    # `flags` needs an explicit `variable` declaration before the `set`:
    # if a GLOBAL ::flags exists, a bare `set flags` inside `namespace eval`
    # writes that global instead of creating ::bsdhelp::flags (the old
    # "can't read bsdhelp::flags" crash). That global was created by the
    # global-scope `foreach {trig flags proc_name}` bind loops at the
    # bottom of this file and its sibling help scripts -- this file now
    # binds from inside a proc, so it no longer creates one.
    variable flags
    set flags   "-|-"      ;# who may use !bsdhelp: -|- everyone
    set output  "notice"  ;# channel | msg | notice -- HARDCODED. Edit
                            # this value directly to change where every
                            # reply goes (shared by !bsdhelp and all
                            # three OS shortcuts); there is no IRC
                            # command that changes it at runtime.

    # The only channels !bsdhelp/!fbsdhelp/!obsdhelp/!nbsdhelp will respond
    # in. Lowercase or not, matching is case-insensitive (see
    # bsdhelp::chan_allowed). Edit this list directly -- there is no
    # public/IRC command that changes it. A call with no channel (query/PM/
    # DCC) always passes, regardless of this list.
    set allowed_chans {#yourchannel #debian #mafia #yourchannel2}

    ;# Per-OS shortcut triggers: !fbsdhelp/!obsdhelp/!nbsdhelp behave like
    ;# "!bsdhelp <os> ..." but with the OS name baked in, so the caller
    ;# just supplies the topic (or nothing, for the topic listing).
    set trigger_fbsd "!fbsdhelp"
    set trigger_obsd "!obsdhelp"
    set trigger_nbsd "!nbsdhelp"
    set shortcut_flags "-|-"   ;# who may use the shortcuts: -|- everyone

    # --- rate limiting (same scheme as masterhelp.tcl) ---
    set ratelimit_secs        10
    set ratelimit_scope       "both"   ;# global | percmd | both
    set ratelimit_cleanup_secs 3600
    set ratelimit_maxentries  5000

    variable last_global               ;# array: id -> unixtime of last use (any arg)
    variable last_percmd               ;# array: id,topic -> unixtime of last use of that topic
    if {![array exists last_global]} { array set last_global {} }
    if {![array exists last_percmd]} { array set last_percmd {} }

    # Track what was actually bound, so a rehash that edits any of the
    # trigger/flags variables unbinds the OLD registrations correctly
    # instead of no-op'ing against the new values (same leak class
    # masterhelp.tcl guards against). Each entry is a {trigger flags}
    # pair; covers the main trigger plus the three OS shortcuts.
    variable bound_binds
    if {![info exists bound_binds]} { set bound_binds {} }

    # Printed after a topic listing.
    set footer "Other handbooks: !fbsdhelp (FreeBSD), !obsdhelp (OpenBSD), !nbsdhelp (NetBSD). Sources: FreeBSD/OpenBSD/NetBSD project docs linked in each OS's listing."

    # ---- Validate config at load time (same defensive style as masterhelp.tcl) ----
    if {$ratelimit_scope ni {global percmd both}} {
        putlog "bsdhelp.tcl: invalid ratelimit_scope \"$ratelimit_scope\"; forcing both."
        set ratelimit_scope "both"
    }
    if {![string is integer -strict $ratelimit_secs] || $ratelimit_secs < 0} {
        putlog "bsdhelp.tcl: invalid ratelimit_secs; forcing 10."
        set ratelimit_secs 10
    }
    if {![string is integer -strict $ratelimit_cleanup_secs] || $ratelimit_cleanup_secs < 60} {
        putlog "bsdhelp.tcl: invalid ratelimit_cleanup_secs; forcing 3600."
        set ratelimit_cleanup_secs 3600
    }
    if {![string is integer -strict $ratelimit_maxentries] || $ratelimit_maxentries < 100} {
        putlog "bsdhelp.tcl: invalid ratelimit_maxentries; forcing 5000."
        set ratelimit_maxentries 5000
    }
    if {$output ni {channel msg notice}} {
        putlog "bsdhelp.tcl: invalid output \"$output\"; forcing channel."
        set output "channel"
    }
    if {[string trim $trigger] eq ""} {
        putlog "bsdhelp.tcl: empty trigger; forcing !bsdhelp."
        set trigger "!bsdhelp"
    }
}

# ---- Load topic/command data (freebsd_help/openbsd_help/netbsd_help etc.) ----
# Cleared and re-sourced fresh every time this file loads (initial load AND
# rehash), rather than merged into whatever was already there -- same
# reasoning as debhelp.tcl/winhelp.tcl: a plain `source` with no clearing
# step means a topic removed from bsd_data.tcl would silently keep
# answering from stale in-memory data after a rehash.
set ::bsdhelp_datafile \
    [file join [file dirname [info script]] "bsd_data.tcl"]

# Every global the data file defines: the per-OS arrays and topic lists
# (for the three known OSes plus whatever the current data lists), and
# the OS registry itself.
proc bsdhelp::data_vars {} {
    set oses {freebsd openbsd netbsd}
    if {[info exists ::bsdhelp_oses]} {
        foreach os $::bsdhelp_oses { if {$os ni $oses} { lappend oses $os } }
    }
    set arrs {::bsdhelp_osname ::bsdhelp_osref}
    set scalars {::bsdhelp_oses}
    foreach os $oses {
        foreach s {help topic_desc topic_chapter help_detail} { lappend arrs "::${os}_$s" }
        lappend scalars "::${os}_topics"
    }
    return [list $arrs $scalars]
}

proc bsdhelp::reset_data {} {
    lassign [bsdhelp::data_vars] arrs scalars
    foreach a $arrs { catch { array unset $a }; array set $a {} }
    foreach v $scalars { set $v {} }
}

# A syntax error (or anything else that throws) partway through
# bsd_data.tcl is caught, so it can't abort the rest of this file (the
# procs and binds below). On a failed (re)load the data that was loaded
# before is put back, so a broken edit + .rehash keeps serving the last
# good handbooks; on the very first load it degrades to "no OSes
# loaded". Runs in a proc so its working variables stay out of the
# global namespace.
proc bsdhelp::load_data {} {
    lassign [bsdhelp::data_vars] arrs scalars
    set saved {}
    foreach a $arrs {
        if {[array exists $a]} { lappend saved [array get $a] } else { lappend saved {} }
    }
    foreach v $scalars {
        if {[info exists $v]} { lappend saved [set $v] } else { lappend saved {} }
    }
    bsdhelp::reset_data
    set ok 0
    if {![file isfile $::bsdhelp_datafile]} {
        putlog "bsdhelp.tcl: ERROR - could not find $::bsdhelp_datafile"
    } elseif {[catch {uplevel #0 [list source $::bsdhelp_datafile]} err]} {
        putlog "bsdhelp.tcl: ERROR - failed to source $::bsdhelp_datafile: $err"
    } else {
        set ok 1
    }
    if {!$ok} {
        bsdhelp::reset_data
        set i 0
        foreach a $arrs { array set $a [lindex $saved $i]; incr i }
        foreach v $scalars { set $v [lindex $saved $i]; incr i }
        if {[llength $::bsdhelp_oses]} {
            putlog "bsdhelp.tcl: keeping the handbook data loaded before ([join $::bsdhelp_oses {, }])."
        }
    }
    return $ok
}
bsdhelp::load_data

# Is $chan on the hardcoded allow-list? A query/PM/DCC call (chan eq "")
# always passes -- the list only restricts which CHANNELS the triggers
# work in. Case-insensitive so #Foo in allowed_chans matches #foo. Shared
# by !bsdhelp and all three OS shortcuts.
proc bsdhelp::chan_allowed {chan} {
    variable allowed_chans
    if {$chan eq ""} { return 1 }
    foreach c $allowed_chans {
        if {[string equal -nocase $chan $c]} { return 1 }
    }
    return 0
}

proc bsdhelp::id {nick host} {
    set nick [string range $nick 0 64]
    set host [string range $host 0 128]
    return [string tolower "$nick!$host"]
}

# Returns 1 (and does NOT record a hit) if the user is still on cooldown.
# Returns 0 and records this hit if they're clear to proceed. Identical
# scheme to masterhelp::ratelimited.
proc bsdhelp::ratelimited {nick host topickey} {
    variable ratelimit_secs
    variable ratelimit_scope
    variable ratelimit_maxentries
    variable last_global
    variable last_percmd

    set now [clock seconds]
    set id  [bsdhelp::id $nick $host]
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
                bsdhelp::evict_oldest last_global
            }
            set last_global($id) $now
        }
        if {$use_percmd} {
            if {[array size last_percmd] >= $ratelimit_maxentries} {
                bsdhelp::evict_oldest last_percmd
            }
            set last_percmd($key) $now
        }
    }
    return $blocked
}

proc bsdhelp::evict_oldest {arrname} {
    upvar #0 ::bsdhelp::$arrname arr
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

# Strips every control byte EXCEPT \x02 (bold, used by the topic/command
# formatting): \r/\n (line injection), \001 (CTCP), and colour/reset
# codes a caller could otherwise have echoed back in an unknown topic.
# Length is handled by send, which splits long lines instead of cutting.
proc bsdhelp::safe {s} {
    regsub -all {[\x00\x01\x03-\x1f\x7f-\x9f\u2028-\u202e\u2066-\u2069]} $s "" s
    return $s
}

# Split text into chunks of at most $max bytes (UTF-8), breaking at a
# space where possible, so a long line is sent in full over several
# lines instead of being cut off at the IRC line limit.
proc bsdhelp::chunks {s {max 400}} {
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

# True if bsd_data.tcl loaded successfully (at least one OS registered),
# and, given an OS, that this OS in particular is fully registered. Every
# path that dereferences ::bsdhelp_osname/::bsdhelp_osref or an
# <os>_topics list checks this first, so a missing/broken data file (or
# one that dropped an OS) degrades to a clear message instead of an
# uncaught "no such element"/"no such variable" error.
proc bsdhelp::data_loaded {{os ""}} {
    if {![llength $::bsdhelp_oses]} { return 0 }
    if {$os eq ""} { return 1 }
    return [expr {$os in $::bsdhelp_oses
        && [info exists ::bsdhelp_osname($os)]
        && [info exists ::bsdhelp_osref($os)]
        && [info exists ::${os}_topics]}]
}

# Bolds the command/keyword portion of a help entry -- everything before
# the first " - " -- leaving its description plain, same convention as
# debhelp.tcl/winhelp.tcl. Entries with no " - " separator are sent as-is.
proc bsdhelp::bold_entry {entry} {
    set idx [string first " - " $entry]
    if {$idx == -1} { return $entry }
    set cmd  [string range $entry 0 [expr {$idx - 1}]]
    set rest [string range $entry $idx end]
    return "\002$cmd\002$rest"
}

# Escapes a string for safe use inside a Tcl regexp pattern. $word below
# comes straight from the user (whatever they typed after !bsdhelp), so it
# has to be neutralized before being spliced into find_command's pattern --
# otherwise something like "!bsdhelp a(" would build a malformed/expensive
# pattern instead of just failing to match.
proc bsdhelp::re_escape {s} {
    return [regsub -all {[][(){}.^$|*+?\\]} $s {\\&}]
}

# Topics are chapters, not a command index -- "pkg" finds the packaging
# chapter, but "wget" (a command mentioned INSIDE that chapter, and others)
# is not itself a topic, so the exact-key lookup in show_topic finds
# nothing and used to just say so. This is the fallback: search every
# entry's command column (the part before " - ", same split bold_entry
# uses) across every topic in $os for $word as a whole token -- not a bare
# substring match, so "wget" doesn't also light up on some unrelated entry
# that merely contains those letters ("targetwget" wouldn't match, but
# "pkg install wget" and "wget <url>" both would). Bounded to 10 hits so a
# very common word can't turn one reply into a topic-listing-sized dump.
proc bsdhelp::find_command {os word} {
    set helparr   "::${os}_help"
    set topicsvar "::${os}_topics"
    set hits {}
    set word [string trim $word]
    if {$word eq ""} { return $hits }
    set pat "(^|\[^a-zA-Z0-9_-\])[bsdhelp::re_escape $word](\[^a-zA-Z0-9_-\]|$)"
    foreach t [set $topicsvar] {
        foreach entry [set ${helparr}($t)] {
            set idx [string first " - " $entry]
            set cmdpart [expr {$idx == -1 ? $entry : [string range $entry 0 [expr {$idx - 1}]]}]
            if {[catch { regexp -nocase -- $pat $cmdpart } m]} { continue }
            if {$m} {
                lappend hits [list $t $entry]
                if {[llength $hits] >= 10} { return $hits }
            }
        }
    }
    return $hits
}

# One switch for target+verb, same reasoning as masterhelp::send: picking
# them via two separate switches let the cases silently drift apart.
proc bsdhelp::send {nick chan text} {
    variable output
    set mode $output
    set text [bsdhelp::safe $text]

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
    foreach line [bsdhelp::chunks $text] {
        puthelp "$verb $target :$line"
    }
}

# Arm/re-arm the stale rate-limit-entry sweep, killing any previously
# scheduled one first so a rehash can't stack duplicate timers.
proc bsdhelp::schedule_cleanup {} {
    variable ratelimit_cleanup_secs
    catch {
        foreach t [utimers] {
            if {[lindex $t 1] eq "bsdhelp::cleanup"} { killutimer [lindex $t 2] }
        }
    }
    catch { utimer $ratelimit_cleanup_secs bsdhelp::cleanup }
}

proc bsdhelp::cleanup {} {
    # Re-armed FIRST: it used to be the last line, so one error in the
    # sweep below ended the periodic cleanup until the next restart.
    bsdhelp::schedule_cleanup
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

# Which trigger actually performs a lookup for $os now that !bsdhelp itself
# doesn't (see the file header). Used by list_topics/show_topic so their own
# "see ... for more" pointers send the caller somewhere that still works,
# instead of dangling into a !bsdhelp argument that's now ignored.
proc bsdhelp::os_shortcut {os} {
    switch -- $os {
        freebsd { variable trigger_fbsd; return $trigger_fbsd }
        openbsd { variable trigger_obsd; return $trigger_obsd }
        netbsd  { variable trigger_nbsd; return $trigger_nbsd }
        default { variable trigger; return $trigger }
    }
}

proc bsdhelp::list_topics {nick chan os} {
    variable footer
    set name $::bsdhelp_osname($os)
    set ref  $::bsdhelp_osref($os)
    bsdhelp::send $nick $chan "\002$name\002 Handbook topics (use \x02[bsdhelp::os_shortcut $os] <topic>\x02): -- $ref"

    set topicsvar "::${os}_topics"
    set descarr   "::${os}_topic_desc"
    foreach t [set $topicsvar] {
        set desc ""
        if {[info exists ${descarr}($t)]} {
            set desc " - [set ${descarr}($t)]"
        }
        bsdhelp::send $nick $chan "  \002$t\002$desc"
    }
    bsdhelp::send $nick $chan $footer
}


# Return normalized command words from a BSD help entry.
proc bsdhelp::entry_cmd_words {entry} {
    set idx [string first " - " $entry]
    set cmdpart [expr {$idx == -1 ? $entry : [string range $entry 0 [expr {$idx - 1}]]}]
    return [regexp -all -inline {\S+} [string tolower [regsub -all {<[^>]*>} $cmdpart ""]]]
}

# Index of the entry in $topic whose command starts with $argwords, or -1.
# An EXACT match wins over a prefix match anywhere in the topic, so
# "kldload" finds "kldload <module>" and not a longer entry listed first.
proc bsdhelp::match_entry {os topic argwords} {
    set helparr "::${os}_help"
    if {![info exists ${helparr}($topic)]} { return -1 }
    set entries [set ${helparr}($topic)]
    set prefix -1
    for {set i 0} {$i < [llength $entries]} {incr i} {
        set words [bsdhelp::entry_cmd_words [lindex $entries $i]]
        set candidates [list $words]
        if {[llength $words] > 1 && [lindex $words 0] eq $topic} {
            lappend candidates [lrange $words 1 end]
        }
        foreach cand $candidates {
            if {[llength $cand] >= [llength $argwords] &&
                [lrange $cand 0 [expr {[llength $argwords]-1}]] eq $argwords} {
                if {[llength $cand] == [llength $argwords]} { return $i }
                if {$prefix < 0} { set prefix $i }
            }
        }
    }
    return $prefix
}

proc bsdhelp::show_command {nick chan os topic argwords} {
    set idx [bsdhelp::match_entry $os $topic $argwords]
    if {$idx == -1} {
        bsdhelp::send $nick $chan "Unknown command '[join $argwords { }]' under BSD topic '\002$topic\002'."
        return
    }
    set helparr "::${os}_help"
    set entry [lindex [set ${helparr}($topic)] $idx]
    bsdhelp::send $nick $chan "== \002$::bsdhelp_osname($os)\002 Help: \002$topic\002 -> [bsdhelp::bold_entry $entry] =="
    set detailarr "::${os}_help_detail"
    set detail ""
    if {[info exists ${detailarr}($topic)]} {
        set dl [set ${detailarr}($topic)]
        if {$idx < [llength $dl]} { set detail [lindex $dl $idx] }
    }
    if {$detail ne ""} {
        foreach line [split $detail "\n"] { bsdhelp::send $nick $chan $line }
    } else {
        bsdhelp::send $nick $chan [bsdhelp::bold_entry $entry]
    }
}

proc bsdhelp::show_topic {nick chan os topic} {
    set helparr    "::${os}_help"
    set chapterarr "::${os}_topic_chapter"
    set topicsvar  "::${os}_topics"
    set name $::bsdhelp_osname($os)

    if {![info exists ${helparr}($topic)]} {
        # Not a chapter name -- see if it's a command mentioned inside one
        # (e.g. "wget", which lives in the network chapter, not a chapter
        # of its own) before giving up on it.
        set hits [bsdhelp::find_command $os $topic]
        if {[llength $hits]} {
            bsdhelp::send $nick $chan \
                "'$topic' isn't a $name topic on its own, but it turned up in:"
            foreach hit $hits {
                lassign $hit t entry
                bsdhelp::send $nick $chan \
                    "  \002$t\002: [bsdhelp::bold_entry $entry]"
            }
            bsdhelp::send $nick $chan \
                "See \x02[bsdhelp::os_shortcut $os] <topic>\x02 above for the rest of that chapter."
            return
        }
        bsdhelp::send $nick $chan \
            "Unknown $name topic '$topic'. Available topics: [join [set $topicsvar] {, }]"
        return
    }

    set header "== \002$name\002 Handbook: \002$topic\002 =="
    if {[info exists ${chapterarr}($topic)]} {
        append header " ([set ${chapterarr}($topic)])"
    }
    bsdhelp::send $nick $chan $header

    foreach entry [set ${helparr}($topic)] {
        bsdhelp::send $nick $chan [bsdhelp::bold_entry $entry]
    }
}

;# Printed for a totally bare "!bsdhelp" (no OS, no topic): an index of
;# all three handbooks and how to reach each one, rather than dumping the
;# full FreeBSD topic list on people who just typed the trigger to see
;# what it does.
proc bsdhelp::print_index {nick chan} {
    variable trigger
    variable trigger_fbsd
    variable trigger_obsd
    variable trigger_nbsd

    if {![bsdhelp::data_loaded]} {
        bsdhelp::send $nick $chan \
            "$trigger: no BSD handbook data loaded -- bsd_data.tcl is missing or failed to load. Ask the bot owner to check the partyline log."
        return
    }

    bsdhelp::send $nick $chan "BSD Handbooks:"
    bsdhelp::send $nick $chan "1. \002FreeBSD\002: $trigger_fbsd \[topic\] -- $::bsdhelp_osref(freebsd)"
    bsdhelp::send $nick $chan "2. \002OpenBSD\002: $trigger_obsd \[topic\] -- $::bsdhelp_osref(openbsd)"
    bsdhelp::send $nick $chan "3. \002NetBSD\002: $trigger_nbsd \[topic\] -- $::bsdhelp_osref(netbsd)"
    bsdhelp::send $nick $chan "4. $trigger_fbsd/$trigger_obsd/$trigger_nbsd with no topic lists that OS's topics; with a topic, shows that topic's detail. $trigger itself only ever shows this helpfile."
}

# Shared by the three OS shortcut triggers: same topic-listing/topic-detail
# behavior as bsdhelp::cmd, but the OS is fixed by which trigger was used
# instead of being parsed out of the argument text.
proc bsdhelp::cmd_os {os nick host hand chan arg} {
    # Hardcoded channel allow-list, checked before anything else -- an
    # unlisted channel gets total silence (no rate-limit hit recorded,
    # no reply of any kind). See `allowed_chans` at the top of this file.
    if {![bsdhelp::chan_allowed $chan]} { return }

    # \S+ tokenizing (not [split]) so a run of more than one space/tab
    # doesn't produce empty-string list elements -- same fix as debhelp.tcl/
    # winhelp.tcl. Previously this also had a real lookup bug: topic was
    # set to the WHOLE trimmed argument rather than just its first word, so
    # "!fbsdhelp pkg update" looked up the topic "pkg update" (never found)
    # instead of "pkg".
    set args  [regexp -all -inline {\S+} $arg]
    set topic [lindex $args 0]

    # Capped so arbitrary typed text can't make the cooldown keys huge.
    if {[bsdhelp::ratelimited $nick $host [string range [string tolower "${os}:$topic"] 0 99]]} { return }

    if {![bsdhelp::data_loaded $os]} {
        bsdhelp::send $nick $chan \
            "No BSD handbook data loaded -- bsd_data.tcl is missing or failed to load. Ask the bot owner to check the partyline log."
        return
    }

    if {$topic eq ""} {
        bsdhelp::list_topics $nick $chan $os
        return
    }
    # "<topic> <command>" only for a real topic; otherwise show_topic's
    # command search handles it (e.g. "!fbsdhelp wget <url>").
    if {[llength $args] > 1 && [info exists ::${os}_help([string tolower $topic])]} {
        # entry_cmd_words lowercases every entry's command words before
        # match_entry compares them with `eq`, so the words typed here
        # must be lowercased too -- otherwise "!fbsdhelp pkg INSTALL" (or
        # any non-lowercase command word) fails to match the "pkg install"
        # entry and wrongly reports it as unknown. Same fix already
        # applied in archhelp.tcl's cmd().
        set argwords {}
        foreach w [lrange $args 1 end] { lappend argwords [string tolower $w] }
        bsdhelp::show_command $nick $chan $os [string tolower $topic] $argwords
        return
    }
    bsdhelp::show_topic $nick $chan $os [string tolower $topic]
}

proc bsdhelp::cmd_fbsd {nick host hand chan arg} { bsdhelp::cmd_os freebsd $nick $host $hand $chan $arg }
proc bsdhelp::cmd_obsd {nick host hand chan arg} { bsdhelp::cmd_os openbsd $nick $host $hand $chan $arg }
proc bsdhelp::cmd_nbsd {nick host hand chan arg} { bsdhelp::cmd_os netbsd  $nick $host $hand $chan $arg }

proc bsdhelp::cmd {nick host hand chan arg} {
    # Hardcoded channel allow-list, checked before anything else -- an
    # unlisted channel gets total silence (no rate-limit hit recorded,
    # no reply of any kind). See `allowed_chans` at the top of this file.
    if {![bsdhelp::chan_allowed $chan]} { return }

    # !bsdhelp does not perform topic/OS lookups (see the file header):
    # ANY argument -- a topic, an OS name, garbage, whatever the caller
    # typed -- shows exactly the same helpfile a bare !bsdhelp does. Real
    # lookups live only under !fbsdhelp/!obsdhelp/!nbsdhelp
    # (bsdhelp::cmd_os). Rate-limited under the fixed "index" key so a
    # different nonsense word each time can't be used to dodge a
    # percmd-scoped cooldown.
    if {[bsdhelp::ratelimited $nick $host "index"]} { return }
    bsdhelp::print_index $nick $chan
}

# Unbind whatever was actually bound last time, not the current
# trigger/flags variables, then bind and record the new registrations.
# Each bound triple is unbound from the proc it was paired with at bind
# time, so this works regardless of which of the 4 procs it maps to.
# Done in a proc: the old global-scope `foreach {trig flags proc_name}`
# loop left ::trig/::flags/::proc_name/::err (and ::btrigger/::bflags/
# ::bproc) behind as globals -- and a global ::flags is exactly what
# breaks a bare `set flags` in a sibling script (see the note at the top).
proc bsdhelp::rebind {} {
    variable bound_binds
    variable trigger
    variable flags
    variable trigger_fbsd
    variable trigger_obsd
    variable trigger_nbsd
    variable shortcut_flags
    foreach {t f p} $bound_binds {
        catch { unbind pub $f $t $p }
    }
    set bound_binds {}
    foreach {t f p} [list \
            $trigger      $flags          bsdhelp::cmd \
            $trigger_fbsd $shortcut_flags bsdhelp::cmd_fbsd \
            $trigger_obsd $shortcut_flags bsdhelp::cmd_obsd \
            $trigger_nbsd $shortcut_flags bsdhelp::cmd_nbsd \
        ] {
        if {[string trim $t] eq ""} {
            putlog "bsdhelp.tcl: skipping empty trigger for $p."
            continue
        }
        if {[catch {bind pub $f $t $p} err]} {
            putlog "bsdhelp.tcl: failed to bind $t (flags \"$f\"): $err"
        } else {
            lappend bound_binds $t $f $p
        }
    }
}
bsdhelp::rebind

putlog "bsdhelp.tcl loaded (trigger=$bsdhelp::trigger, shortcuts=$bsdhelp::trigger_fbsd/$bsdhelp::trigger_obsd/$bsdhelp::trigger_nbsd, flags=$bsdhelp::flags, output=$bsdhelp::output, allowed_chans=[join $bsdhelp::allowed_chans {, }]): [llength $::bsdhelp_oses] OSes ([join $::bsdhelp_oses {, }])"

bsdhelp::schedule_cleanup
