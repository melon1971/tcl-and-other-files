# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

# shitlist.tcl -- bans and kicks listed hosts on every channel where this bot
# has ops. The list is apart from the user list: data/shitlist/<botnet-nick>.dat
#
#   !shitlist [page]                 show the list
#   !shitlist add <host> [reason]    e.g. *!*@bad.host.com
#   !shitlist remove <host|number>   take it off and lift its ban
#   !shitlisthelp                    these commands
#
# For handles with global +o. Load it on one bot per channel, or both answer.
# Never kicked: the bot, handles with exempt_flags, and anyone with +o, +h or
# +v on the channel.

source [file join [file dirname [file normalize [info script]]] datadir.tcl]

namespace eval ::shitlist {
    # Handles with any of these flags (global|channel) are left alone.
    set exempt_flags "bfmno|fmno"
    set default_reason "you are on the shitlist"
    # An entry that matches more people than this when it is added is refused.
    set max_hits 5
    set max_entries 500
    set page_size 10

    # entries(<lowercase mask>) = {mask added-by unixtime reason}
    variable entries
    if {![array exists entries]} { array set entries {} }
    # recent(<chan nick>) = when we last acted
    variable recent
    if {![array exists recent]} { array set recent {} }
    # 0: the file could not be read, and saving would wipe it
    variable can_save
    if {![info exists can_save]} { set can_save 0 }
}

proc ::shitlist::file_name {} {
    set who [expr {[info exists ::botnet-nick] && ${::botnet-nick} ne "" ? ${::botnet-nick} : "bot"}]
    regsub -all {[^A-Za-z0-9_-]} $who _ who
    return [file join [::datadir::dir shitlist] $who.dat]
}

proc ::shitlist::load {} {
    variable entries
    variable can_save
    set can_save 0
    if {[catch {
        set path [file_name]
        array unset new
        array set new {}
        if {[file exists $path]} {
            set fd [::datadir::reader $path 1048576]
            fconfigure $fd -encoding utf-8
            set lines [split [read $fd] \n]
            close $fd
            foreach line $lines {
                if {$line eq ""} { continue }
                if {[llength $line] != 4} { error "damaged line" }
                lassign $line mask by when reason
                set line [list $mask $by $when [clean $reason 150]]
                if {![is_mask $mask] || ![string is wideinteger -strict $when]} { error "damaged entry" }
                set new([string tolower $mask]) $line
            }
        }
    } err]} {
        catch {close $fd}
        putlog "\[shitlist\] the list could not be read ($err). It is left as it is, and changes are refused until that is fixed."
        return 0
    }
    array unset entries
    array set entries [array get new]
    set can_save 1
    return 1
}

# "" when saved, or why not.
proc ::shitlist::save {} {
    variable entries
    variable can_save
    if {!$can_save} { return "the list file could not be read earlier; see the bot's log" }
    set tmp ""
    if {[catch {
        set path [file_name]
        set fd [::datadir::temp $path tmp]
        fconfigure $fd -encoding utf-8
        foreach k [lsort [array names entries]] { puts $fd $entries($k) }
        close $fd
        ::datadir::commit $tmp $path
    } err]} {
        catch {close $fd}
        if {$tmp ne ""} { catch {file delete -- $tmp} }
        putlog "\[shitlist\] saving failed: $err"
        return "the list could not be saved; see the bot's log"
    }
    return ""
}

proc ::shitlist::clean {text max} {
    regsub -all {[[:cntrl:]]} $text "" text
    return [string trim [string range $text 0 [expr {$max - 1}]]]
}

# What was typed as nick!user@host; a nick on a channel becomes *!*@its.host.
proc ::shitlist::to_mask {what} {
    if {[string match *!*@* $what]} { return $what }
    if {[string match *@* $what]} { return "*!$what" }
    if {[string first ! $what] >= 0} { return "$what@*" }
    foreach chan [channels] {
        if {[catch {onchan $what $chan} on] || !$on} { continue }
        set uhost [getchanhost $what $chan]
        if {[regexp {@(.+)$} $uhost -> host]} { return "*!*@$host" }
    }
    if {[regexp {[.:]} $what]} { return "*!*@$what" }
    return ""
}

proc ::shitlist::is_mask {mask} {
    return [expr {[string length $mask] <= 160 && ![regexp {[^\x21-\x7e]} $mask]
        && [regexp {^[^!@\s,:][^!@\s,]*![^!@\s,]+@[^!@\s,]+$} $mask]}]
}

# "" for a usable mask, or what is wrong with it.
proc ::shitlist::bad_mask {mask} {
    if {![is_mask $mask]} { return "that is not a host like *!*@bad.host.com" }
    regexp {^(.+)!(.+)@(.+)$} $mask -> nick user host
    if {[regexp {^[0-9a-fA-F.:]+/[0-9]+$} $host]} { return "use a range like *!*@1.2.3.* instead of 1.2.3.0/24" }
    if {[regexp {^(?:[0-9]{1,3}\.){3}(?:\*|[0-9]{1,3})$} $host]} { return "" }
    # Without its wildcards it still has to name somebody: *!*@*.com does not.
    set n [string length [regsub -all {[^A-Za-z0-9]} $nick ""]]
    set u [string length [regsub -all {[^A-Za-z0-9]} $user ""]]
    set h [string length [regsub -all {[^A-Za-z0-9]} $host ""]]
    if {$n < 3 && $u < 3 && ($h < 5 || ([string match {*[*?]*} $host] && ($h < 6 || ![regexp {[A-Za-z0-9-]+[.:/][A-Za-z0-9-]+} $host])))} {
        return "that is too wide, it could match almost anyone"
    }
    return ""
}

# The entry that matches nick!user@host, or "".
proc ::shitlist::match {nick uhost} {
    variable entries
    if {$uhost eq ""} { return "" }
    foreach k [array names entries] {
        if {[matchaddr [lindex $entries($k) 0] $nick!$uhost]} { return $entries($k) }
    }
    return ""
}

# Why this person is safe on this channel, or "" when they are not.
proc ::shitlist::exempt {nick uhost chan} {
    variable exempt_flags
    if {[isbotnick $nick]} { return "the bot" }
    # A failed look-up means "leave alone".
    if {[catch {
        set why ""
        foreach hand [list [nick2hand $nick] [finduser $nick!$uhost]] {
            if {$hand ne "" && $hand ne "*" && [matchattr $hand $exempt_flags $chan]} {
                set why "a friend, op, master, owner or bot in my user list"
            }
        }
        if {$why eq "" && ([isop $nick $chan] || [ishalfop $nick $chan] || [isvoice $nick $chan])} {
            set why "opped, half-opped or voiced on $chan"
        }
    } err]} {
        putlog "\[shitlist\] could not look up $nick: $err"
        return "someone I could not look up"
    }
    return $why
}

proc ::shitlist::punish {nick uhost chan entry} {
    variable recent
    variable default_reason
    if {![botisop $chan]} { return 0 }
    set key [string tolower "$chan $nick"]
    set now [clock seconds]
    if {[info exists recent($key)] && $now - $recent($key) < 5} { return 0 }
    set recent($key) $now
    foreach k [array names recent] {
        if {$now - $recent($k) > 60} { unset recent($k) }
    }
    lassign $entry mask by when reason
    if {$reason eq ""} { set reason $default_reason }
    if {![ischanban $mask $chan]} { putserv "MODE $chan +b $mask" }
    putserv "KICK $chan $nick :Shitlisted: $reason"
    putlog "\[shitlist\] $nick!$uhost banned and kicked on $chan (matches $mask, added by $by)"
    return 1
}

proc ::shitlist::check {nick uhost chan} {
    set entry [match $nick $uhost]
    if {$entry eq "" || [exempt $nick $uhost $chan] ne ""} { return 0 }
    return [punish $nick $uhost $chan $entry]
}

# Everyone on the channels now; returns how many were kicked.
proc ::shitlist::sweep {{only ""}} {
    variable entries
    set n 0
    if {![array size entries]} { return 0 }
    foreach chan [expr {$only eq "" ? [channels] : [list $only]}] {
        if {[catch {botisop $chan} op] || !$op} { continue }
        foreach nick [chanlist $chan] { incr n [check $nick [getchanhost $nick $chan] $chan] }
    }
    return $n
}

proc ::shitlist::on_join {nick uhost hand chan} { check $nick $uhost $chan }

# A second later, when the bot knows the new nick and its status.
proc ::shitlist::on_nick {nick uhost hand chan newnick} {
    if {$chan ne "*" && [match $newnick $uhost] ne ""} { utimer 1 [list ::shitlist::recheck $newnick $chan] }
}

proc ::shitlist::recheck {nick chan} {
    if {![catch {onchan $nick $chan} on] && $on} { check $nick [getchanhost $nick $chan] $chan }
}

# When the bot gets ops it catches up.
proc ::shitlist::on_op {nick uhost hand chan mode {target ""}} {
    if {[isbotnick $target]} { utimer 3 [list ::shitlist::sweep $chan] }
}

proc ::shitlist::on_cron {args} { sweep }

proc ::shitlist::say {nick text} { puthelp "NOTICE $nick :$text" }

proc ::shitlist::allowed {hand} {
    return [expr {$hand ne "" && $hand ne "*" && [matchattr $hand o]}]
}

proc ::shitlist::cmd {nick uhost hand chan text} {
    if {![allowed $hand]} { return 0 }
    set words [regexp -all -inline {\S+} $text]
    set sub [string tolower [lindex $words 0]]
    set arg [lindex $words 1]
    switch -glob -- $sub {
        "" - list { show $nick [if {$sub eq ""} {string cat 1} {string cat $arg}] }
        add - +   { add $nick $uhost $hand $arg [join [lrange $words 2 end]] }
        remove - rem - del - - { remove $nick $hand $arg }
        help      { help $nick }
        default {
            if {[string is digit -strict $sub]} { show $nick $sub } else {
                say $nick "I don't know \"[clean $sub 30]\". Try !shitlisthelp"
            }
        }
    }
    return 1
}

proc ::shitlist::cmd_help {nick uhost hand chan text} {
    if {![allowed $hand]} { return 0 }
    help $nick
    return 1
}

proc ::shitlist::help {nick} {
    foreach line {
        "\002Shitlist\002 -- anyone listed is banned and kicked from every channel I have ops in. For +o users."
        "\002!shitlist\002 -- show the list. \002!shitlist 2\002 shows page 2."
        "\002!shitlist add <host> \[reason\]\002 -- e.g. !shitlist add *!*@bad.host.com spamming. The nick of someone here works too."
        "\002!shitlist remove <host or number>\002 -- take it off the list and lift its ban."
        "This list is separate from my user list. Never kicked: friends (+f), ops, masters, owners and bots in my user list, and anyone with +o, +h or +v on the channel."
    } { say $nick [subst -nocommands -novariables $line] }
}

proc ::shitlist::show {nick page} {
    variable entries
    variable page_size
    set all [lsort [array names entries]]
    set n [llength $all]
    if {!$n} { say $nick "The shitlist is empty. Add a host with: !shitlist add *!*@bad.host.com"; return }
    set pages [expr {($n + $page_size - 1) / $page_size}]
    if {![regexp {^[1-9][0-9]{0,4}$} $page]} { set page 1 }
    if {$page > $pages} { set page $pages }
    say $nick "\002Shitlist\002: $n [expr {$n == 1 ? {entry} : {entries}}], page $page of $pages"
    set i [expr {($page - 1) * $page_size}]
    foreach k [lrange $all $i [expr {$i + $page_size - 1}]] {
        lassign $entries($k) mask by when reason
        say $nick "[incr i]. $mask added by $by on [clock format $when -format {%d %b %Y}][expr {$reason ne "" ? ": $reason" : ""}]"
    }
    if {$page < $pages} { say $nick "More: !shitlist [expr {$page + 1}]" }
}

proc ::shitlist::add {nick uhost hand what reason} {
    variable entries
    variable max_entries
    variable max_hits
    if {$what eq ""} { say $nick "Usage: !shitlist add <host> \[reason\], e.g. !shitlist add *!*@bad.host.com spamming"; return }
    set mask [to_mask $what]
    if {$mask eq ""} { say $nick "I don't see [clean $what 60] on my channels. Give a host like *!*@bad.host.com"; return }
    set why [bad_mask $mask]
    if {$why ne ""} { say $nick "Not added: $why."; return }
    set key [string tolower $mask]
    if {[info exists entries($key)]} { say $nick "$mask is already on the shitlist."; return }
    if {[array size entries] >= $max_entries} { say $nick "Not added: the shitlist is full ($max_entries entries)."; return }
    if {[matchaddr $mask $nick!$uhost]} { say $nick "Not added: $mask matches you."; return }
    array set hits {}
    foreach chan [channels] {
        if {[catch {chanlist $chan} here]} { continue }
        foreach who $here {
            set there [getchanhost $who $chan]
            if {$there eq "" || ![matchaddr $mask $who!$there]} { continue }
            if {[isbotnick $who]} { say $nick "Not added: $mask matches me."; return }
            set safe [exempt $who $there $chan]
            if {$safe ne ""} {
                say $nick "Not added: $mask matches $who, who is $safe."
                return
            }
            set hits([string tolower $who]) 1
        }
    }
    if {[array size hits] > $max_hits} {
        say $nick "Not added: $mask matches [array size hits] people here right now. Use a narrower host."
        return
    }
    set entries($key) [list $mask $hand [clock seconds] [clean $reason 150]]
    set err [save]
    if {$err ne ""} { unset entries($key); say $nick "Not added: $err."; return }
    putlog "\[shitlist\] $hand added $mask"
    set n [sweep]
    say $nick "Added $mask to the shitlist.[expr {$n ? " Banned and kicked: $n." : ""}]"
}

proc ::shitlist::remove {nick hand what} {
    variable entries
    if {$what eq ""} { say $nick "Usage: !shitlist remove <host or number>"; return }
    if {[string is digit -strict $what]} {
        set key [expr {[string length $what] < 6 && $what ne "0" ? [lindex [lsort [array names entries]] [scan $what %d]-1] : ""}]
    } else {
        set key [string tolower $what]
        if {![info exists entries($key)]} { set key [string tolower [to_mask $what]] }
    }
    if {$key eq "" || ![info exists entries($key)]} { say $nick "[clean $what 160] is not on the shitlist."; return }
    set old $entries($key)
    set mask [lindex $old 0]
    unset entries($key)
    set err [save]
    if {$err ne ""} { set entries($key) $old; say $nick "Not removed: $err."; return }
    putlog "\[shitlist\] $hand removed $mask"
    set left {}
    foreach chan [channels] {
        if {[catch {ischanban $mask $chan} on] || !$on} { continue }
        if {[botisop $chan]} { putserv "MODE $chan -b $mask" } else { lappend left $chan }
    }
    say $nick "Removed $mask from the shitlist.[expr {[llength $left] ? " I have no ops on [join $left {, }], so its ban is still set there." : ""}]"
}

::shitlist::load
bind pub o !shitlist ::shitlist::cmd
bind pub o !shitlisthelp ::shitlist::cmd_help
bind join - * ::shitlist::on_join
bind rejn - * ::shitlist::on_join
bind nick - * ::shitlist::on_nick
bind mode - "* +o" ::shitlist::on_op
bind cron - "*/5 * * * *" ::shitlist::on_cron

putlog "shitlist.tcl loaded: [array size ::shitlist::entries] entries. Commands: !shitlist, !shitlisthelp (+o)"
