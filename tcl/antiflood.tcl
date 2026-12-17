# Copyright (C) 2026 seantmelon1971@gmail.com
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

# antiflood.tcl -- kick + ban channel flooders (Eggdrop)
#
# Enable per channel:   .chanset #channel +antiflood
# Disable:              .chanset #channel -antiflood
#
# Detects:
#   1. Too many lines in a short window
#   2. Same line repeated
#   3. Overlong lines
#   4. Same word repeated many times within one line
#      (e.g. "^DarkWizard^ dirty pig ^DarkWizard^ dirty pig ...")
# Bot must be opped.
# Exempt: the bot itself, any user in the bot's user file,
#         channel ops (+o), halfops (+h), voiced users (+v).
# Never exempt: anyone whose nick!user@host matches a user file entry flagged
#         +d (deop) or +k (kick), globally or on that channel -- even if
#         they are opped, halfopped or voiced.

namespace eval antiflood {
    # --- settings ---
    variable lines     5      ;# max lines allowed ...
    variable secs      4      ;# ... within this many seconds
    variable repeats   3      ;# identical lines allowed within repwin
    variable repwin    30     ;# seconds for the repeat check
    variable maxlen    400    ;# max characters in a single line
    variable wordrep   8      ;# max times one word may appear in one line
    variable wordmin   3      ;# only count words at least this long
    variable bantime   60     ;# ban length in minutes (0 = permanent)
    variable banmask   2      ;# maskhost type (2 = *!*@host, 3 = *!*user@*.host)
    variable reason    "Flooding"
    variable exemptusers   1  ;# 1 = anyone in the bot's user file is exempt
    variable exemptops     1  ;# 1 = channel ops (+o) exempt
    variable exempthalfops 1 ;# 1 = channel halfops (+h) exempt
    variable exemptvoice   1  ;# 1 = voiced users (+v) exempt

    variable hist
    variable done
    array set hist {}
    array set done {}
}

setudef flag antiflood

# Lower case, no colour/bold codes, no invisible characters, one space between
# words. Otherwise "spam", "\x02spam" and "s​pam" would count as different
# lines and words, and a flooder could get past the repeat checks.
proc antiflood::normalize {text} {
    regsub -all {\x03(\d{1,2}(,\d{1,2})?)?} $text {} text
    regsub -all {\x04([0-9A-Fa-f]{6}(,[0-9A-Fa-f]{6})?)?} $text {} text
    regsub -all {[\x00-\x1f­​-‏‪-‮⁠-⁤⁦-⁩﻿]} $text {} text
    regsub -all {\s+} [string tolower [string trim $text]] { } text
    return $text
}

proc antiflood::check {nick uhost hand chan text} {
    variable lines; variable secs; variable repeats; variable repwin
    variable maxlen; variable wordrep; variable wordmin
    variable exemptusers; variable exemptops; variable exempthalfops
    variable exemptvoice
    variable hist; variable done

    if {![validchan $chan] || ![channel get $chan antiflood]} { return 0 }
    if {![botisop $chan]} { return 0 }
    if {[isbotnick $nick]} { return 0 }
    if {![onchan $nick $chan]} { return 0 }
    # +d / +k users lose every exemption below
    set known [expr {$hand ne "*" && $hand ne "" && [validuser $hand]}]
    if {!$known || !([matchattr $hand "d|d" $chan] || [matchattr $hand "k|k" $chan])} {
        if {$exemptusers && $known} { return 0 }
        if {$exemptops && [isop $nick $chan]} { return 0 }
        if {$exempthalfops && [ishalfop $nick $chan]} { return 0 }
        if {$exemptvoice && [isvoice $nick $chan]} { return 0 }
    }

    set now [clock seconds]
    set key [string tolower "$chan,$uhost"]

    # already punished moments ago; queued lines still arriving
    if {[info exists done($key)] && ($now - $done($key)) < 10} { return 0 }

    set norm [normalize $text]

    # prune + append history
    set keep [list]
    set window [expr {$secs > $repwin ? $secs : $repwin}]
    if {[info exists hist($key)]} {
        foreach e $hist($key) {
            if {($now - [lindex $e 0]) <= $window} { lappend keep $e }
        }
    }
    lappend keep [list $now $norm]
    set hist($key) $keep

    set why ""

    # 3. overlong line
    if {[string length $text] > $maxlen} {
        set why "long line"
    }

    # 4. same word repeated within one line
    if {$why eq ""} {
        array unset wc
        foreach w [split $norm] {
            if {[string length $w] < $wordmin} { continue }
            if {![info exists wc($w)]} { set wc($w) 0 }
            if {[incr wc($w)] >= $wordrep} { set why "word repeat"; break }
        }
        array unset wc
    }

    # 1. line rate
    if {$why eq ""} {
        set n 0
        foreach e $keep {
            if {($now - [lindex $e 0]) <= $secs} { incr n }
        }
        if {$n >= $lines} { set why "line rate" }
    }

    # 2. identical lines
    if {$why eq ""} {
        set n 0
        foreach e $keep {
            if {[lindex $e 1] eq $norm} { incr n }
        }
        if {$n >= $repeats} { set why "repeat" }
    }

    if {$why ne ""} { punish $nick $uhost $chan $why }
    return 0
}

proc antiflood::punish {nick uhost chan why} {
    variable reason; variable bantime; variable banmask
    variable hist; variable done

    set key [string tolower "$chan,$uhost"]
    set done($key) [clock seconds]
    catch {unset hist($key)}

    set mask [maskhost "$nick!$uhost" $banmask]
    # Never ban a mask that would also hit the bot, or one so wide that it
    # hits everybody (a broken or empty host). Kick only, then.
    if {[string match {*!*@} $mask] || [string match {*@\*} $mask] ||
            [matchaddr $mask $::botname]} {
        putkick $chan $nick $reason
        putlog "antiflood: $nick!$uhost kicked on $chan ($why), not banned: $mask is too wide"
        return
    }
    if {[catch {newchanban $chan $mask antiflood "$reason ($why)" $bantime} err]} {
        putlog "antiflood: can't ban $mask on $chan: $err"
    }
    putkick $chan $nick $reason
    putlog "antiflood: $nick!$uhost banned on $chan ($why)"
}

proc antiflood::purge {min hour day month year} {
    variable hist; variable done; variable secs; variable repwin
    set now [clock seconds]
    set window [expr {$secs > $repwin ? $secs : $repwin}]
    foreach k [array names hist] {
        set last [lindex [lindex $hist($k) end] 0]
        if {$last eq "" || ($now - $last) > $window} { unset hist($k) }
    }
    foreach k [array names done] {
        if {($now - $done($k)) > 60} { unset done($k) }
    }
}

# actions (/me) count too
proc antiflood::act {nick uhost hand dest key text} {
    if {![string match {[#&!+]*} $dest]} { return 0 }
    check $nick $uhost $hand $dest $text
    return 0
}

catch {unbind pubm - * antiflood::check}
catch {unbind act  - * antiflood::act}
catch {unbind ctcp - ACTION antiflood::act}
catch {unbind time - * antiflood::purge}
bind pubm - *             antiflood::check
# A channel /me is a CTCP ACTION. "act" is a partyline/botnet action with
# different arguments, so /me floods were never counted.
bind ctcp - ACTION        antiflood::act
bind time - *             antiflood::purge

putlog "antiflood.tcl loaded -- .chanset #chan +antiflood to enable"
