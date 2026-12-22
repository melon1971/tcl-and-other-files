# Copyright (C) 2026 Eggdrop Scripts Project
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

# cribbage.tcl - Two-player Cribbage for Eggdrop
# ---------------------------------------------------------------------------
# Classic 2-handed Cribbage (play to 121, or pass a target e.g. !crib 61).
# Play human-vs-human, or solo against the bot ("Crabby").
#
# Faithful rules: 6-card deal, discard 2 to the dealer's crib, starter cut
# (his heels = 2 for a Jack turned), the play/pegging (15s, 31s, pairs, runs,
# go / last-card), then the show counted pone -> dealer -> crib (15s, pairs,
# runs, flush, his nobs). Dealer alternates each hand.
#
# Private hands are sent by NOTICE so your opponent can't see them.
#
# Output modes (config variable `outmode`, or `!crib output <mode>` live):
#   Replies aimed at a single player -- help text, error/usage messages,
#   !cribshow and !cribtop -- don't have to be dumped into the channel. Pick:
#     notice    NOTICE to the player only (default)
#     msg       private PRIVMSG to the player only
#     channel   PRIVMSG in the channel (the original behaviour)
#     chnotice  NOTICE to the whole channel
#   Game events everyone follows (deals, plays, pegging, the show, scores,
#   winners) always stay in the channel. Private hands are never sent to the
#   channel: they go by NOTICE, or by PRIVMSG when outmode is "msg".
#
# Drop into your eggdrop scripts/ folder and add to your config:
#   source scripts/cribbage.tcl
#
# Commands:
#   !cribbage / !crib [target]  start a game (opens a join window). target is
#                                optional, 30-121, defaults to 121.
#   !crib stop                  alias for !cribstop
#   !crib output [mode]         show / change where replies to ONE player go
#                                (bot owners/masters only: it is bot-wide)
#   !crib enable|disable [#chan|default|*]
#                                turn the game on/off per channel (channel
#                                ops or bot owners only)
#   !crib active [#chan|default|*]
#                                show the current per-channel setting
#   !join                       join as the second player (shared with other
#                                games: silent when no cribbage game waits)
#   !discard <c1> <c2>          discard two cards to the crib
#   !play <card>                play a card during the pegging
#   !go                         declare "go" (usually auto-detected)
#   !hand / !cards              re-show your hand privately
#   !cribshow                   show the board (scores / whose turn)
#   !cribstop                   stop the game (either player or a channel op)
#   !cribtop                    wins leaderboard
#   !cribhelp / !cribbagehelp   command help [topic] (start|join|discard|
#                                play|show|stop|top)
#
# A game idle for more than 5 minutes waiting on a human (no !discard/!play/
# !go) is automatically stopped so an AFK player can't block the channel.
# ---------------------------------------------------------------------------

# saved data lives in <eggdrop>/data, see datadir.tcl
source [file join [file dirname [file normalize [info script]]] datadir.tcl]
namespace eval ::cribbage {
    variable g
    variable wins
    variable winfile   [file join [::datadir::dir cribbage scripts/cribbage_*.dat*] cribbage_wins.dat]
    variable cpu_name  "Crabby"
    variable join_time 30
    variable def_target 121
    variable idle_ms   300000  ;# 5 min: auto-stop a game stalled on a human
    # Wins only count toward !cribtop when the game target is at least this
    # (stops 30-point speed-farming of the leaderboard against the bot).
    variable rank_min_target 61
    # Minimum gap between info commands (!cribhelp/!cribtop/!cribshow/!hand)
    # per nick, in ms. Keeps one user from flooding the bot's output queue.
    variable cmd_gap_ms 2000
    # INITIAL where single-player replies go: notice | msg | channel | chnotice.
    # After the first run, a live "!crib output" change is saved to the chans
    # file and survives .rehash and restart; that saved value wins over this.
    variable outmode_init "notice"
    variable outmode          ;# bare: preserved across rehash
    variable wins_loaded      ;# bare: preserves across rehash, unset on first load
    variable warned_weak      ;# bare: warn about a missing CSPRNG only once

    variable chanfile  [file join [::datadir::dir cribbage] cribbage_chans.dat]
    variable enabled_default
    variable enabled_bychan
    variable chans_loaded    ;# bare: preserves across rehash, unset on first load
    variable last_use
    if {![info exists enabled_default]} { set enabled_default 1 }
    if {![array exists enabled_bychan]} { array set enabled_bychan {} }
    if {![array exists last_use]}       { array set last_use {} }
    if {![info exists outmode]}         { set outmode $outmode_init }

    # array set on an existing array only adds; live games survive a rehash.
    array set g    {}
    array set wins {}

    set outmode [string tolower [string trim $outmode]]
    if {[lsearch -exact {notice msg channel chnotice} $outmode] < 0} {
        putlog "cribbage.tcl: outmode must be notice, msg, channel or chnotice; using notice."
        set outmode notice
    }
}

# ===========================================================================
# Wins persistence
# ===========================================================================
# Read a small state file into a list of lines. Never throws; the fd is always
# closed; a runaway file is capped so it cannot eat memory.
proc ::cribbage::read_lines {file} {
    set out {}
    if {![file exists $file]} { return $out }
    if {[catch {::datadir::reader $file} fd]} {
        putlog "cribbage.tcl: couldn't read $file: $fd"
        return $out
    }
    catch {
        while {[gets $fd line] >= 0 && [llength $out] < 100000} { lappend out $line }
    }
    catch {close $fd}
    return $out
}
# Atomic write (tmp + rename, mode 0600): a crash or full disk mid-write can
# never leave a truncated state file behind. Returns 1 on success.
proc ::cribbage::write_atomic {file lines} {
    set tmp ""
    if {[catch {::datadir::temp $file tmp} fd]} {
        putlog "cribbage.tcl: couldn't write $tmp: $fd"
        return 0
    }
    set bad [catch {foreach l $lines { puts $fd $l }; flush $fd}]
    if {[catch {close $fd}]} { set bad 1 }
    if {$bad} {
        catch {file delete -- $tmp}
        putlog "cribbage.tcl: write to $tmp failed; $file left unchanged"
        return 0
    }
    if {[catch {::datadir::commit $tmp $file} err]} {
        catch {file delete -- $tmp}
        putlog "cribbage.tcl: couldn't replace $file: $err"
        return 0
    }
    return 1
}
proc ::cribbage::load_wins {} {
    variable wins
    variable winfile
    foreach line [read_lines $winfile] {
        if {[catch {llength $line} ll] || $ll != 2} { continue }
        lassign $line n wc
        # plain decimal only: "010" must not be read as octal, "0x1F" not at all
        if {![regexp {^[0-9]{1,9}$} $wc]} { continue }
        scan $wc %d wc
        set wins([string tolower $n]) $wc
    }
}
proc ::cribbage::save_wins {} {
    variable wins
    variable winfile
    # Never throws (called mid-game from award); a disk problem costs a
    # leaderboard write, not the game.
    set lines {}
    foreach n [array names wins] { lappend lines [list $n $wins($n)] }
    write_atomic $winfile $lines
}
proc ::cribbage::add_win {nick} {
    variable wins
    set l [string tolower $nick]
    if {![info exists wins($l)]} { set wins($l) 0 }
    incr wins($l)
    save_wins
}
# ===========================================================================
# Per-channel on/off persistence
# ===========================================================================
proc ::cribbage::channel_enabled {chan} {
    variable enabled_default
    variable enabled_bychan
    set key [string tolower $chan]
    if {[info exists enabled_bychan($key)]} { return $enabled_bychan($key) }
    return $enabled_default
}
proc ::cribbage::load_chans {} {
    variable enabled_default
    variable enabled_bychan
    variable chanfile
    variable outmode
    foreach line [read_lines $chanfile] {
        if {[catch {llength $line} ll] || $ll != 2} { continue }
        lassign $line k v
        if {$k eq "outmode"} {
            set v [string tolower $v]
            if {[lsearch -exact {notice msg channel chnotice} $v] >= 0} { set outmode $v }
            continue
        }
        if {![string is boolean -strict $v]} { continue }
        set v [expr {$v ? 1 : 0}]
        if {$k eq "default"} {
            set enabled_default $v
        } else {
            set enabled_bychan([string tolower $k]) $v
        }
    }
}
proc ::cribbage::save_chans {} {
    variable enabled_default
    variable enabled_bychan
    variable chanfile
    variable outmode
    set lines [list [list default $enabled_default] [list outmode $outmode]]
    foreach k [array names enabled_bychan] { lappend lines [list $k $enabled_bychan($k)] }
    write_atomic $chanfile $lines
}
# Bot owner/master (global n or m). Needed for anything bot-wide.
proc ::cribbage::is_owner {nick uhost} {
    set h [finduser $nick!$uhost]
    if {$h eq "" || $h eq "*"} { return 0 }
    return [expr {[matchattr $h n] || [matchattr $h m]}]
}
# Channel op in THIS channel, or bot owner/master.
proc ::cribbage::is_admin {nick uhost chan} {
    return [expr {[is_owner $nick $uhost] || [isop $nick $chan]}]
}
proc ::cribbage::cmd_chanset {nick uhost chan sub target} {
    variable enabled_default
    variable enabled_bychan
    if {[throttled $nick cfg]} return
    set tgt [string trim $target]
    set ltgt [string tolower $tgt]
    if {$sub eq "active"} {
        # Listing every channel / probing other channels discloses which
        # channels the bot is in (incl. private ones): owners only.
        if {$tgt eq "" || $ltgt eq [string tolower $chan]} {
            to_player $nick $chan "Cribbage is [expr {[channel_enabled $chan] ? {\002on\002} : {\002off\002}}] in $chan."
        } elseif {![is_owner $nick $uhost]} {
            to_player $nick $chan "$nick: Only bot owners can query other channels or the bot-wide settings."
        } elseif {$tgt eq "*"} {
            set on {}; set off {}
            foreach c [channels] {
                if {[channel_enabled $c]} { lappend on $c } else { lappend off $c }
            }
            to_player $nick $chan "Cribbage on: [expr {[llength $on] ? [join $on { }] : {(none)}}] | off: [expr {[llength $off] ? [join $off { }] : {(none)}}] | default: [expr {$enabled_default ? {on} : {off}}]"
        } elseif {$ltgt eq "default"} {
            to_player $nick $chan "Cribbage default (channels with no explicit setting): [expr {$enabled_default ? {\002on\002} : {\002off\002}}]"
        } elseif {![validchan $tgt]} {
            to_player $nick $chan "Not a known channel: $tgt"
        } else {
            to_player $nick $chan "Cribbage is [expr {[channel_enabled $tgt] ? {\002on\002} : {\002off\002}}] in $tgt."
        }
        return
    }
    # enable / disable. Dispatched before the channel_enabled gate so a
    # disabled channel can never lock out its own re-enable command.
    if {$tgt eq ""} { set tgt $chan }
    set ltgt [string tolower $tgt]
    if {$ltgt eq "default" || $tgt eq "*"} {
        # bot-wide: owners only (a single channel op must not be able to
        # switch the game off for every other channel)
        set ok [is_owner $nick $uhost]
    } elseif {![validchan $tgt]} {
        to_player $nick $chan "Not a known channel: $tgt"
        return
    } else {
        # a channel op may only change a channel they are opped in
        set ok [expr {[is_owner $nick $uhost] || [isop $nick $tgt]}]
    }
    if {!$ok} {
        to_player $nick $chan "$nick: You lack the access to change that."
        return
    }
    set val [expr {$sub eq "enable" ? 1 : 0}]
    if {$ltgt eq "default"} {
        set enabled_default $val
        to_player $nick $chan "Cribbage default is now [expr {$val ? {on} : {off}}] for channels with no explicit setting."
    } elseif {$tgt eq "*"} {
        foreach c [channels] { set enabled_bychan([string tolower $c]) $val }
        to_player $nick $chan "Cribbage [expr {$val ? {enabled} : {disabled}}] on all channels."
    } else {
        set enabled_bychan($ltgt) $val
        to_player $nick $chan "Cribbage [expr {$val ? {enabled} : {disabled}}] in $tgt."
    }
    save_chans
}
# ===========================================================================
# IRC output helpers
# ===========================================================================
# Strip line-terminating / NUL control chars so no user-derived string (nicks,
# etc.) can inject a second IRC command into a putserv line. Intended IRC
# formatting codes (\002 bold, \003 color) are preserved.
proc ::cribbage::irc_clean {s} {
    # CR/LF/NUL: no injected second IRC line. \x01: no CTCP smuggling.
    return [string map [list \r "" \n "" \x00 "" \x01 ""] $s]
}
proc ::cribbage::msg  {chan text} { putserv "PRIVMSG [irc_clean $chan] :[irc_clean $text]" }
# notice: PRIVATE info (hands, cards). Never goes to the channel, whatever
# outmode is: it is a NOTICE, or a PRIVMSG when outmode is "msg".
proc ::cribbage::notice {nick text} {
    variable outmode
    set verb [expr {$outmode eq "msg" ? "PRIVMSG" : "NOTICE"}]
    putserv "$verb [irc_clean $nick] :[irc_clean $text]"
}
# to_player: a reply meant for ONE player, routed by outmode so it need not
# flood the channel. chan is only used by the two channel modes.
proc ::cribbage::to_player {nick chan text} {
    variable outmode
    switch -- $outmode {
        msg      { putserv "PRIVMSG [irc_clean $nick] :[irc_clean $text]" }
        channel  { msg $chan $text }
        chnotice { putserv "NOTICE [irc_clean $chan] :[irc_clean $text]" }
        default  { putserv "NOTICE [irc_clean $nick] :[irc_clean $text]" }
    }
}
# !crib output [mode]: anyone can look; only bot owners/masters can change it
# (it is a bot-wide setting, so a single channel's op must not be able to).
proc ::cribbage::cmd_output {nick uhost chan arg} {
    variable outmode
    if {[throttled $nick cfg]} return
    set m [string tolower [string trim $arg]]
    if {$m eq ""} {
        to_player $nick $chan "Output mode is [bold $outmode]. Options: notice, msg, channel, chnotice."
        return
    }
    if {![is_owner $nick $uhost]} {
        to_player $nick $chan "$nick: Only bot owners can change the output mode (it is bot-wide)."
        return
    }
    if {[lsearch -exact {notice msg channel chnotice} $m] < 0} {
        to_player $nick $chan "$nick: Unknown mode. Options: notice, msg, channel, chnotice."
        return
    }
    set outmode $m
    save_chans
    to_player $nick $chan "Output mode is now [bold $m] (saved)."
}
proc ::cribbage::bold {text}  { return "\002${text}\002" }
proc ::cribbage::color {fg text} { return "\003${fg}${text}\003" }

proc ::cribbage::suit_color {suit} {
    switch -- $suit { H - D { return 04 } default { return 01 } }
}
proc ::cribbage::format_card {card} {
    set rank [string index $card 0]
    set suit [string index $card 1]
    switch -- $suit {
        H { set sym "\u2665" }
        D { set sym "\u2666" }
        C { set sym "\u2663" }
        S { set sym "\u2660" }
        default { set sym "?" }
    }
    set r [expr {$rank eq "T" ? "10" : $rank}]
    return [color [suit_color $suit] "${r}${sym}"]
}
proc ::cribbage::format_hand {hand} {
    set out {}
    foreach c $hand { lappend out "\[[format_card $c]\]" }
    return [join $out " "]
}
# Hand with 1-based index labels, for private prompts.
proc ::cribbage::format_hand_idx {hand} {
    set out {}
    set i 1
    foreach c $hand { lappend out "${i}:\[[format_card $c]\]"; incr i }
    return [join $out " "]
}

# ===========================================================================
# Error containment, throttling, player identity
# ===========================================================================
# Any unexpected Tcl error inside a game must not leave a half-initialised
# game blocking the channel forever: log it, tear the game down, tell the room.
proc ::cribbage::on_error {chan where err info} {
    putlog "cribbage.tcl: internal error in $where: $err"
    putlog "cribbage.tcl: [string map [list \n { | }] $info]"
    if {$chan ne "" && [is_chan_game $chan]} {
        cleanup $chan
        msg $chan "Cribbage: internal error - game stopped."
    }
}
# Entry point for every channel command. Channel names are case-insensitive on
# IRC, so the game key is always the lower-cased name (#Foo and #foo must not
# be two separate games).
proc ::cribbage::dispatch {p nick uhost hand chan arg} {
    set chan [string tolower $chan]
    # Someone wearing the CPU's nick is seated as the CPU in any bot game:
    # they must not be able to stop it, play for it, or read its hand.
    if {[reserved $nick] && $p in {pub_join pub_discard pub_play pub_go pub_myhand pub_stop}} { return }
    if {[catch {::cribbage::$p $nick $uhost $hand $chan $arg} err opts]} {
        if {$p in {pub_start pub_join pub_discard pub_play pub_go}} {
            on_error $chan $p $err [dict get $opts -errorinfo]
        } else {
            putlog "cribbage.tcl: error in $p: $err"
        }
    }
}
# Same for timers.
proc ::cribbage::timer_call {chan p} {
    if {[catch {$p $chan} err opts]} {
        on_error $chan $p $err [dict get $opts -errorinfo]
    }
}
proc ::cribbage::throttled {nick {what info}} {
    variable last_use
    variable cmd_gap_ms
    set now [clock milliseconds]
    set k "$what,[string tolower $nick]"
    if {[info exists last_use($k)] && $now - $last_use($k) < $cmd_gap_ms} { return 1 }
    set last_use($k) $now
    if {[array size last_use] > 200} {       ;# prune: bounded memory
        foreach n [array names last_use] {
            if {$now - $last_use($n) > 60000} { unset last_use($n) }
        }
    }
    return 0
}
# Channels in which this nick is seated (a nick may play only one game at a
# time, so private hand notices are never ambiguous).
proc ::cribbage::games_of {nick} {
    variable g
    set out {}
    foreach key [array names g] {
        if {[string match {*,players} $key]} {
            set c [string range $key 0 end-8]
            if {[is_chan_game $c] && [lsearch -exact -nocase $g($key) $nick] >= 0} { lappend out $c }
        }
    }
    return $out
}
# A seated human left (part / quit / kick / split / nick change). The game is
# keyed on nicknames, so if we kept going somebody else could take the vacated
# nick and be sent the hand. Stop instead.
proc ::cribbage::player_left {chan nick why} {
    variable g
    set chan [string tolower $chan]
    if {![is_chan_game $chan]} return
    if {[isbotnick $nick]} { cleanup $chan; return }
    if {[lsearch -exact -nocase $g($chan,players) $nick] < 0} return
    if {[is_cpu $chan $nick]} return
    cleanup $chan
    msg $chan "[bold Cribbage:] $nick $why - game stopped."
}
proc ::cribbage::h_left {nick uhost hand chan args} { catch {::cribbage::player_left $chan $nick "left"} }
proc ::cribbage::h_nick {nick uhost hand chan newnick} { catch {::cribbage::player_left $chan $nick "changed nick"} }
proc ::cribbage::h_kick {nick uhost hand chan target reason} { catch {::cribbage::player_left $chan $target "was kicked"} }
# Bot shutting down / restarting: cancel every timer and drop every game so
# nothing dangles. Wins/settings are already on disk (written on every
# change). putnow, not the queue: the bot may be gone before a queued line
# would go out.
proc ::cribbage::abort_all {why} {
    variable g
    foreach key [array names g] {
        if {[string match {*,players} $key]} {
            set c [string range $key 0 end-8]
            catch {putnow "PRIVMSG [irc_clean $c] :Cribbage: game stopped - $why."}
            cleanup $c
        }
    }
}
proc ::cribbage::h_evnt {type} {
    switch -- $type {
        prerestart - die - sigterm - sigquit - sigill { catch {::cribbage::abort_all "bot going down"} }
    }
    return 0
}

# ===========================================================================
# Card maths
# ===========================================================================
# pip value used for fifteens / the play count
proc ::cribbage::pip {card} {
    set r [string index $card 0]
    if {$r eq "A"} { return 1 }
    if {$r in {T J Q K}} { return 10 }
    return $r
}
# rank order A=1 .. K=13, used for runs
proc ::cribbage::rorder {card} {
    return [expr {[string first [string index $card 0] "A23456789TJQK"] + 1}]
}
proc ::cribbage::crank {card} { return [string index $card 0] }
proc ::cribbage::csuit {card} { return [string index $card 1] }

proc ::cribbage::create_deck {} {
    set deck {}
    foreach suit {H D C S} {
        foreach rank {A 2 3 4 5 6 7 8 9 T J Q K} { lappend deck "$rank$suit" }
    }
    return $deck
}
# Uniform random integer in the range 0..n-1 from the OS CSPRNG.
# SECURITY: Tcl's rand() is a predictable PRNG (deterministic default seed,
# reconstructable state). In a hidden-hand card game the shuffle order fixes the
# opponent's concealed cards, the crib and the starter, so a predictable deck
# lets an opponent read those and rig the leaderboard. Draw from /dev/urandom
# with rejection sampling (no modulo bias). Fall back to a best-effort seed only
# if the device is unavailable.
proc ::cribbage::secure_rand {n} {
    variable warned_weak
    if {$n <= 1} { return 0 }
    set result ""
    if {![catch {open /dev/urandom r} fd]} {
        catch {fconfigure $fd -translation binary -buffering none -buffersize 16}
        set range 4294967296                          ;# 2**32
        set limit [expr {$range - ($range % $n)}]     ;# reject the biased tail
        for {set tries 0} {$tries < 64} {incr tries} {
            if {[catch {read $fd 4} data]} break
            if {[string length $data] != 4} break
            binary scan $data Iu v
            if {$v < $limit} { set result [expr {$v % $n}]; break }
        }
        catch {close $fd}
    }
    if {$result ne ""} { return $result }
    if {![info exists warned_weak]} {
        set warned_weak 1
        putlog "cribbage.tcl: WARNING /dev/urandom unavailable - shuffles are NOT cryptographically secure."
    }
    variable seeded
    if {![info exists seeded]} {
        catch {expr {srand([clock microseconds] ^ [pid])}}
        set seeded 1
    }
    return [expr {int(rand()*$n)}]
}
proc ::cribbage::shuffle {deck} {
    set len [llength $deck]
    for {set i [expr {$len-1}]} {$i > 0} {incr i -1} {
        set j [secure_rand [expr {$i+1}]]
        set tmp [lindex $deck $i]
        lset deck $i [lindex $deck $j]
        lset deck $j $tmp
    }
    return $deck
}

# ===========================================================================
# Hand scoring (the show): 4 cards + starter. Validated against known hands.
# Returns a list: {total breakdown_string}
# ===========================================================================
proc ::cribbage::score_hand {hand4 starter is_crib} {
    set cards [concat $hand4 [list $starter]]
    set n [llength $cards]
    set total 0
    set parts {}

    # --- fifteens (all subsets, bitmask) ---
    set f 0
    for {set m 1} {$m < (1 << $n)} {incr m} {
        set sum 0; set cnt 0
        for {set i 0} {$i < $n} {incr i} {
            if {$m & (1 << $i)} { incr sum [pip [lindex $cards $i]]; incr cnt }
        }
        if {$cnt >= 2 && $sum == 15} { incr f 2 }
    }
    if {$f} { incr total $f; lappend parts "fifteen=$f" }

    # --- pairs ---
    set p 0
    for {set i 0} {$i < $n} {incr i} {
        for {set j [expr {$i+1}]} {$j < $n} {incr j} {
            if {[crank [lindex $cards $i]] eq [crank [lindex $cards $j]]} { incr p 2 }
        }
    }
    if {$p} { incr total $p; lappend parts "pairs=$p" }

    # --- runs (consecutive blocks of present ranks, multiplied by duplicates) ---
    array set hist {}
    foreach c $cards {
        set ro [rorder $c]
        if {[info exists hist($ro)]} { incr hist($ro) } else { set hist($ro) 1 }
    }
    set present [lsort -integer [array names hist]]
    set L [llength $present]
    set runpts 0
    set i 0
    while {$i < $L} {
        set j $i
        while {$j+1 < $L && [lindex $present [expr {$j+1}]] == [lindex $present $j] + 1} { incr j }
        set blen [expr {$j - $i + 1}]
        if {$blen >= 3} {
            set mult 1
            for {set k $i} {$k <= $j} {incr k} { set mult [expr {$mult * $hist([lindex $present $k])}] }
            incr runpts [expr {$blen * $mult}]
        }
        set i [expr {$j + 1}]
    }
    array unset hist
    if {$runpts} { incr total $runpts; lappend parts "run=$runpts" }

    # --- flush ---
    set fl 0
    set s0 [csuit [lindex $hand4 0]]
    set allsame 1
    foreach c $hand4 { if {[csuit $c] ne $s0} { set allsame 0; break } }
    if {$allsame} {
        if {[csuit $starter] eq $s0} {
            set fl 5
        } elseif {!$is_crib} {
            set fl 4
        }
    }
    if {$fl} { incr total $fl; lappend parts "flush=$fl" }

    # --- his nobs ---
    set nb 0
    foreach c $hand4 {
        if {[crank $c] eq "J" && [csuit $c] eq [csuit $starter]} { set nb 1 }
    }
    if {$nb} { incr total $nb; lappend parts "nobs=$nb" }

    if {[llength $parts] == 0} { set parts {nothing} }
    return [list $total [join $parts ", "]]
}

# ===========================================================================
# Pegging scoring for the just-played card. Returns {points reasons}
# pile = cards in the current count, in order (last = just played).
# ===========================================================================
proc ::cribbage::peg_score {pile total} {
    set pts 0
    set why {}
    if {$total == 15} { incr pts 2; lappend why "fifteen for 2" }
    if {$total == 31} { incr pts 2; lappend why "thirty-one for 2" }

    # pairs at the tail
    set last [crank [lindex $pile end]]
    set k 0
    for {set i [expr {[llength $pile]-1}]} {$i >= 0} {incr i -1} {
        if {[crank [lindex $pile $i]] eq $last} { incr k } else { break }
    }
    if {$k >= 2} {
        set pp [expr {$k * ($k-1)}]
        incr pts $pp
        lappend why "[lindex {_ _ pair pair-royal double-pair-royal} $k] for $pp"
    }

    # run: longest suffix (len>=3) of distinct consecutive ranks
    set plen [llength $pile]
    set best 0
    for {set len $plen} {$len >= 3} {incr len -1} {
        set seg [lrange $pile [expr {$plen-$len}] end]
        set ros {}
        foreach c $seg { lappend ros [rorder $c] }
        set uniq [lsort -unique -integer $ros]
        if {[llength $uniq] == $len && [expr {[lindex $uniq end]-[lindex $uniq 0]}] == $len-1} {
            set best $len
            break
        }
    }
    if {$best >= 3} { incr pts $best; lappend why "run of $best for $best" }

    return [list $pts [join $why ", "]]
}

# ===========================================================================
# Small game-state helpers
# ===========================================================================
proc ::cribbage::is_chan_game {chan} {
    variable g
    return [expr {[info exists g($chan,state)] && $g($chan,state) ne "none"}]
}
proc ::cribbage::other {chan nick} {
    variable g
    foreach p $g($chan,players) { if {$p ne $nick} { return $p } }
    return ""
}
proc ::cribbage::is_cpu {chan nick} {
    variable g
    return [expr {[info exists g($chan,iscpu,$nick)] && $g($chan,iscpu,$nick)}]
}
# The CPU's nick is reserved: a human wearing it could corrupt the player list
# (self-game becomes {Crabby Crabby}) or read the bot's hand. IRC nicks are
# case-insensitive, so compare -nocase.
proc ::cribbage::reserved {nick} {
    variable cpu_name
    return [string equal -nocase $nick $cpu_name]
}
# match a user card spec ("5h","th","10s","jc") against a hand; "" if no match
proc ::cribbage::match_card {hand spec} {
    set s [string toupper [string trim $spec]]
    if {[string match "10*" $s]} { set s "T[string range $s 2 end]" }
    if {[string length $s] != 2} { return "" }
    foreach c $hand { if {[string toupper $c] eq $s} { return $c } }
    return ""
}

# ===========================================================================
# Start / join / lobby
# ===========================================================================
proc ::cribbage::pub_start {nick uhost hand chan arg} {
    variable g
    variable join_time
    variable def_target

    set arg [string trim $arg]
    set lc [string tolower $arg]
    # enable/disable/active/output/stop are dispatched before the
    # channel_enabled gate so a disabled channel can never lock out its own
    # re-enable command.
    if {$lc eq "enable" || [string match "enable *" $lc]} {
        cmd_chanset $nick $uhost $chan enable [string range $arg 6 end]
        return
    }
    if {$lc eq "disable" || [string match "disable *" $lc]} {
        cmd_chanset $nick $uhost $chan disable [string range $arg 7 end]
        return
    }
    if {$lc eq "active" || [string match "active *" $lc]} {
        cmd_chanset $nick $uhost $chan active [string range $arg 6 end]
        return
    }
    if {$lc eq "output" || [string match "output *" $lc]} {
        cmd_output $nick $uhost $chan [string range $arg 6 end]
        return
    }
    if {$lc eq "stop"} { pub_stop $nick $uhost $hand $chan ""; return }
    if {![channel_enabled $chan]} { return }
    set refuse ""
    if {[reserved $nick]} {
        set refuse "$nick: that nick is reserved for the bot player."
    } elseif {[is_chan_game $chan]} {
        set refuse "$nick: A cribbage game is already in progress here. Use [bold !join] or [bold !cribstop]."
    } elseif {[llength [set busy [games_of $nick]]]} {
        set refuse "$nick: You're already in a cribbage game in [lindex $busy 0]."
    }
    if {$refuse ne ""} {
        if {![throttled $nick refuse]} { to_player $nick $chan $refuse }
        return
    }

    set target $def_target
    if {$arg ne ""} {
        # strict decimal 1-3 digits: "061" / "0x3D" / "+61" are not targets
        if {[regexp {^[0-9]{1,3}$} $arg] && [scan $arg %d t] == 1 && $t >= 30 && $t <= 121} {
            set target $t
        } else {
            to_player $nick $chan "$nick: target must be an integer from 30 to 121 - using $def_target."
        }
    }

    set g($chan,state)   "waiting"
    set g($chan,players) [list $nick]
    set g($chan,starter_nick) $nick
    set g($chan,target)  $target
    set g($chan,iscpu,$nick) 0

    msg $chan "[bold $nick] starts Cribbage to [bold $target]! Type [bold !join] within $join_time s to play, or the bot will."
    set g($chan,timer) [after [expr {$join_time*1000}] [list ::cribbage::timer_call $chan ::cribbage::lobby_fill]]
}
# "!join" is shared with other games on this bot (battleship.tcl binds
# "pub !join"), and Eggdrop keeps only ONE pub bind per command -- whichever
# script loaded last took !join from the other. So it's a stackable pubm here,
# and silent when no cribbage game is waiting: that !join was for another game.
proc ::cribbage::h_pubm_join {nick uhost hand chan text} {
    if {[regexp -nocase {^\s*!join(?:\s+(.*))?$} $text -> arg]} {
        ::cribbage::dispatch pub_join $nick $uhost $hand $chan $arg
    }
    return 0
}
proc ::cribbage::pub_join {nick uhost hand chan arg} {
    variable g
    if {![is_chan_game $chan]} return
    set refuse ""
    if {$g($chan,state) ne "waiting"} {
        set refuse "$nick: This cribbage game is already under way."
    } elseif {[lsearch -exact -nocase $g($chan,players) $nick] >= 0} {
        set refuse "$nick: You're already in."
    } elseif {[llength $g($chan,players)] >= 2} {
        set refuse "$nick: Cribbage is two-handed - this game is full."
    } elseif {[llength [set busy [games_of $nick]]]} {
        set refuse "$nick: You're already in a cribbage game in [lindex $busy 0]."
    }
    if {$refuse ne ""} {
        if {![throttled $nick refuse]} { to_player $nick $chan $refuse }
        return
    }

    lappend g($chan,players) $nick
    set g($chan,iscpu,$nick) 0
    if {[info exists g($chan,timer)]} { catch {after cancel $g($chan,timer)}; unset g($chan,timer) }
    msg $chan "[bold $nick] joins! Let's play."
    begin_match $chan
}
proc ::cribbage::lobby_fill {chan} {
    variable g
    variable cpu_name
    if {![info exists g($chan,state)] || $g($chan,state) ne "waiting"} { return }
    if {[info exists g($chan,timer)]} { unset g($chan,timer) }
    if {[llength $g($chan,players)] == 1} {
        lappend g($chan,players) $cpu_name
        set g($chan,iscpu,$cpu_name) 1
        msg $chan "No challenger - [bold $cpu_name] (the bot) sits down to play."
    }
    begin_match $chan
}

# Cut for first deal: low card deals (Ace low). Then start hand 1.
proc ::cribbage::begin_match {chan} {
    variable g
    set deck [shuffle [create_deck]]
    lassign $g($chan,players) p1 p2
    while 1 {
        set c1 [lindex $deck 0]
        set c2 [lindex $deck 1]
        set deck [lrange $deck 2 end]
        if {[rorder $c1] != [rorder $c2]} break
        set deck [shuffle [create_deck]]
    }
    msg $chan "Cut for deal: $p1 [format_card $c1]  vs  $p2 [format_card $c2]."
    if {[rorder $c1] < [rorder $c2]} { set dealer $p1 } else { set dealer $p2 }

    set g($chan,score,$p1) 0
    set g($chan,score,$p2) 0
    set g($chan,dealer) $dealer
    msg $chan "[bold $dealer] deals first. First to [bold $g($chan,target)] wins. (Hands sent by NOTICE.)"
    new_hand $chan
}

# ===========================================================================
# A hand: deal 6 each, discard phase
# ===========================================================================
proc ::cribbage::new_hand {chan} {
    variable g
    if {![info exists g($chan,state)] || $g($chan,state) eq "none"} { return }
    set dealer $g($chan,dealer)
    set pone [other $chan $dealer]
    set g($chan,pone) $pone

    set deck [shuffle [create_deck]]
    set g($chan,deck) $deck
    # deal 6 each, alternating starting with pone
    set h1 {}; set h2 {}
    for {set i 0} {$i < 6} {incr i} {
        lappend h1 [lindex $g($chan,deck) 0]
        set g($chan,deck) [lrange $g($chan,deck) 1 end]
        lappend h2 [lindex $g($chan,deck) 0]
        set g($chan,deck) [lrange $g($chan,deck) 1 end]
    }
    set g($chan,hand,$pone)   $h1
    set g($chan,hand,$dealer) $h2
    set g($chan,crib) {}
    set g($chan,disc,$pone)   0
    set g($chan,disc,$dealer) 0
    set g($chan,state) "discard"

    msg $chan "[bold {--- New hand ---}] Dealer: [bold $dealer]. Crib is $dealer's. Everyone [bold {!discard <c1> <c2>}] to the crib."
    foreach p $g($chan,players) {
        if {[is_cpu $chan $p]} {
            cpu_discard $chan $p
        } else {
            notice $p "Your hand: [format_hand_idx $g($chan,hand,$p)] - discard two to the crib, e.g. !discard 5h 9c (or privately: /msg $::botnick discard 5h 9c)"
        }
    }
    if {![is_chan_game $chan]} return
    arm_idle $chan
    check_discards_done $chan
}

proc ::cribbage::pub_discard {nick uhost hand chan arg} {
    variable g
    if {![is_chan_game $chan] || $g($chan,state) ne "discard"} { return }
    if {[lsearch -exact $g($chan,players) $nick] < 0} { return }
    discard_core $chan $nick $arg
}
# /msg <bot> discard 5h 9c : keeps the crib discards out of the channel, so
# the opponent can't see what you threw.
proc ::cribbage::msg_discard {nick uhost hand arg} {
    variable g
    set cands {}
    foreach c [games_of $nick] {
        if {$g($c,state) eq "discard" && [info exists g($c,disc,$nick)] && !$g($c,disc,$nick)} { lappend cands $c }
    }
    if {[llength $cands] != 1} {
        # anyone can /msg this: throttled so it can't drive a NOTICE flood
        if {![throttled $nick refuse]} { notice $nick "You have no discard pending." }
        return
    }
    discard_core [lindex $cands 0] $nick $arg
}
proc ::cribbage::h_msg_discard {nick uhost hand arg} {
    if {[catch {::cribbage::msg_discard $nick $uhost $hand $arg} err opts]} {
        putlog "cribbage.tcl: error in msg_discard: $err"
        foreach c [::cribbage::games_of $nick] { ::cribbage::on_error $c msg_discard $err [dict get $opts -errorinfo] }
    }
}
proc ::cribbage::discard_core {chan nick arg} {
    variable g
    if {$g($chan,disc,$nick)} { to_player $nick $chan "$nick: You've already discarded."; return }
    # \S+ tolerates repeated spaces ("5h  9c")
    set specs [regexp -all -inline {\S+} $arg]
    if {[llength $specs] != 2} { notice $nick "Discard exactly two cards, e.g. !discard 5h 9c"; return }
    set c1 [match_card $g($chan,hand,$nick) [lindex $specs 0]]
    set c2 [match_card $g($chan,hand,$nick) [lindex $specs 1]]
    if {$c1 eq "" || $c2 eq "" || $c1 eq $c2} {
        notice $nick "Couldn't match those two cards. Your hand: [format_hand_idx $g($chan,hand,$nick)]"
        return
    }
    do_discard $chan $nick $c1 $c2
}
proc ::cribbage::do_discard {chan nick c1 c2} {
    variable g
    set newhand {}
    foreach c $g($chan,hand,$nick) { if {$c ne $c1 && $c ne $c2} { lappend newhand $c } }
    set g($chan,hand,$nick) $newhand
    lappend g($chan,crib) $c1 $c2
    set g($chan,disc,$nick) 1
    if {![is_cpu $chan $nick]} {
        notice $nick "You keep: [format_hand $newhand]"
    }
    msg $chan "$nick discards two to the crib."
    check_discards_done $chan
}

proc ::cribbage::cpu_discard {chan nick} {
    variable g
    set h $g($chan,hand,$nick)
    # Choose the 2-discard that maximises the kept 4-card score (no starter).
    set best -1; set bestpair {}
    set n [llength $h]
    for {set i 0} {$i < $n} {incr i} {
        for {set j [expr {$i+1}]} {$j < $n} {incr j} {
            set keep {}
            for {set k 0} {$k < $n} {incr k} {
                if {$k != $i && $k != $j} { lappend keep [lindex $h $k] }
            }
            # score keep as a 4-card hand by appending each kept card as a
            # pseudo-starter is overkill; approximate with kept-only combos:
            set sc [score_keep $keep]
            if {$sc > $best} { set best $sc; set bestpair [list [lindex $h $i] [lindex $h $j]] }
        }
    }
    do_discard $chan $nick [lindex $bestpair 0] [lindex $bestpair 1]
}

# Quick heuristic value of a 4-card kept hand (fifteens + pairs + runs only).
proc ::cribbage::score_keep {keep} {
    set n [llength $keep]
    set pts 0
    for {set m 1} {$m < (1 << $n)} {incr m} {
        set sum 0; set cnt 0
        for {set i 0} {$i < $n} {incr i} {
            if {$m & (1 << $i)} { incr sum [pip [lindex $keep $i]]; incr cnt }
        }
        if {$cnt >= 2 && $sum == 15} { incr pts 2 }
    }
    for {set i 0} {$i < $n} {incr i} {
        for {set j [expr {$i+1}]} {$j < $n} {incr j} {
            if {[crank [lindex $keep $i]] eq [crank [lindex $keep $j]]} { incr pts 2 }
        }
    }
    array set hist {}
    foreach c $keep { set ro [rorder $c]; if {[info exists hist($ro)]} {incr hist($ro)} else {set hist($ro) 1} }
    set present [lsort -integer [array names hist]]
    set L [llength $present]; set i 0
    while {$i < $L} {
        set j $i
        while {$j+1 < $L && [lindex $present [expr {$j+1}]] == [lindex $present $j]+1} { incr j }
        set blen [expr {$j-$i+1}]
        if {$blen >= 3} {
            set mult 1
            for {set k $i} {$k <= $j} {incr k} { set mult [expr {$mult*$hist([lindex $present $k])}] }
            incr pts [expr {$blen*$mult}]
        }
        set i [expr {$j+1}]
    }
    array unset hist
    return $pts
}

proc ::cribbage::check_discards_done {chan} {
    variable g
    foreach p $g($chan,players) { if {!$g($chan,disc,$p)} { return } }
    # both discarded -> cut the starter
    set starter [lindex $g($chan,deck) 0]
    set g($chan,deck) [lrange $g($chan,deck) 1 end]
    set g($chan,starter) $starter
    msg $chan "Starter cut: [format_card $starter]."
    if {[crank $starter] eq "J"} {
        set dealer $g($chan,dealer)
        msg $chan "[bold {His heels!}] $dealer pegs 2 for the Jack turned."
        if {[award $chan $dealer 2 "his heels"]} return
    }
    start_play $chan
}

# ===========================================================================
# The play (pegging)
# ===========================================================================
proc ::cribbage::start_play {chan} {
    variable g
    set pone   $g($chan,pone)
    foreach p $g($chan,players) {
        set g($chan,toplay,$p) $g($chan,hand,$p)   ;# 4 cards to play out
        set g($chan,passed,$p) 0
    }
    set g($chan,pile)  {}
    set g($chan,count) 0
    set g($chan,last)  ""
    set g($chan,turn)  $pone
    set g($chan,state) "play"
    msg $chan "[bold {--- The play ---}] Count starts at 0. [bold $pone] leads. ([bold {!play <card>}])"
    peg_advance $chan
}

# Does this player hold a legal card (keeps count <= 31)?
proc ::cribbage::has_legal {chan nick} {
    variable g
    set room [expr {31 - $g($chan,count)}]
    foreach c $g($chan,toplay,$nick) { if {[pip $c] <= $room} { return 1 } }
    return 0
}

# Drive the play forward: auto-handle gos and CPU plays, stop for a human.
proc ::cribbage::peg_advance {chan} {
    variable g
    while 1 {
        if {![info exists g($chan,state)] || $g($chan,state) ne "play"} return
        lassign $g($chan,players) p1 p2
        if {[llength $g($chan,toplay,$p1)] == 0 && [llength $g($chan,toplay,$p2)] == 0} {
            # Last card of the play: the player who played it pegs 1, unless the
            # final count already resolved on a 31 or a go (pile cleared by then).
            if {[llength $g($chan,pile)] > 0 && $g($chan,last) ne ""} {
                msg $chan "[bold $g($chan,last)] pegs 1 for the last card."
                if {[award $chan $g($chan,last) 1 "last card"]} return
            }
            go_to_show $chan
            return
        }
        set cur $g($chan,turn)
        if {[llength $g($chan,toplay,$cur)] > 0 && [has_legal $chan $cur]} {
            if {[is_cpu $chan $cur]} {
                set card [cpu_pick $chan $cur]
                do_play $chan $cur $card
                continue
            } else {
                set room [expr {31 - $g($chan,count)}]
                set opts {}
                foreach c $g($chan,toplay,$cur) { if {[pip $c] <= $room} { lappend opts $c } }
                notice $cur "Your cards: [format_hand $g($chan,toplay,$cur)] | count $g($chan,count) | playable: [format_hand $opts]"
                msg $chan "[bold ${cur}'s] turn - count is [bold $g($chan,count)]. [bold {!play <card>}]"
                arm_idle $chan
                return
            }
        } else {
            handle_go $chan $cur
            continue
        }
    }
}

proc ::cribbage::pub_play {nick uhost hand chan arg} {
    variable g
    if {![is_chan_game $chan] || $g($chan,state) ne "play"} { return }
    if {[lsearch -exact $g($chan,players) $nick] < 0} { return }
    if {$nick ne $g($chan,turn)} {
        if {![throttled $nick turn]} { to_player $nick $chan "$nick: It's [bold $g($chan,turn)]'s turn." }
        return
    }
    set card [match_card $g($chan,toplay,$nick) [string trim $arg]]
    if {$card eq ""} { notice $nick "You don't hold that. Your cards: [format_hand $g($chan,toplay,$nick)]"; return }
    if {[pip $card] > [expr {31 - $g($chan,count)}]} {
        notice $nick "That would pass 31 (count $g($chan,count)). Pick another or you'll be told to go."
        return
    }
    do_play $chan $nick $card
    peg_advance $chan
}

proc ::cribbage::do_play {chan nick card} {
    variable g
    # remove from hand, add to pile
    set nh {}
    foreach c $g($chan,toplay,$nick) { if {$c ne $card} { lappend nh $c } }
    set g($chan,toplay,$nick) $nh
    lappend g($chan,pile) $card
    incr g($chan,count) [pip $card]
    set g($chan,last) $nick

    set res [peg_score $g($chan,pile) $g($chan,count)]
    lassign $res pts why
    set extra ""
    if {$pts > 0} { set extra " - [bold $why] (+$pts)" }
    msg $chan "$nick plays [format_card $card] - count [bold $g($chan,count)]$extra"
    if {$pts > 0} { if {[award $chan $nick $pts "play"]} return }

    if {$g($chan,count) == 31} {
        reset_count $chan
        set g($chan,turn) [other $chan $nick]
    } else {
        if {$g($chan,passed,[other $chan $nick])} {
            set g($chan,turn) $nick           ;# opponent is blocked; keep going
        } else {
            set g($chan,turn) [other $chan $nick]
        }
    }
}

proc ::cribbage::pub_go {nick uhost hand chan arg} {
    variable g
    if {![is_chan_game $chan] || $g($chan,state) ne "play"} { return }
    if {$nick ne $g($chan,turn)} { return }
    if {[has_legal $chan $nick]} { notice $nick "You still have a playable card - you can't go yet."; return }
    handle_go $chan $nick
    peg_advance $chan
}

proc ::cribbage::handle_go {chan nick} {
    variable g
    set opp [other $chan $nick]
    set g($chan,passed,$nick) 1
    if {$g($chan,passed,$opp)} {
        # both blocked -> last to play pegs 1 for the go / last card
        set last $g($chan,last)
        if {$last ne ""} {
            msg $chan "Go - [bold $last] pegs 1 for the last card."
            if {[award $chan $last 1 "go"]} return
        }
        reset_count $chan
        if {$last ne ""} { set g($chan,turn) [other $chan $last] }
    } else {
        msg $chan "$nick says [bold GO]."
        set g($chan,turn) $opp
    }
}

proc ::cribbage::reset_count {chan} {
    variable g
    set g($chan,pile)  {}
    set g($chan,count) 0
    foreach p $g($chan,players) { set g($chan,passed,$p) 0 }
}

# CPU picks a play: maximise immediate peg points, else avoid leaving 5/21,
# else play the highest legal card to shed big cards early.
proc ::cribbage::cpu_pick {chan nick} {
    variable g
    set room [expr {31 - $g($chan,count)}]
    # bestscore must start below any achievable adj. adj can go negative (the
    # 5/21 penalty drives it to roughly -190), so a -1 sentinel could leave
    # 'best' empty when every legal card lands on 5 or 21 with no points -
    # which would later crash do_play on [pip ""]. Use a floor no real adj hits.
    set best ""; set bestscore -1000000000
    foreach c $g($chan,toplay,$nick) {
        if {[pip $c] > $room} continue
        set newpile [concat $g($chan,pile) [list $c]]
        set newtot  [expr {$g($chan,count) + [pip $c]}]
        lassign [peg_score $newpile $newtot] pts why
        # discourage leaving the count at 5 or 21 (lets opponent reach 15/31)
        set adj $pts
        if {$newtot == 5 || $newtot == 21} { set adj [expr {$adj - 2}] }
        # mild preference to play higher cards when nothing scores
        set adj [expr {$adj*100 + [pip $c]}]
        if {$adj > $bestscore} { set bestscore $adj; set best $c }
    }
    # Safety net: never hand back an empty card (callers only invoke this when a
    # legal play exists, but corrupting the pile/count must be impossible).
    if {$best eq ""} {
        foreach c $g($chan,toplay,$nick) { if {[pip $c] <= $room} { set best $c; break } }
    }
    return $best
}

# ===========================================================================
# The show: count pone, dealer, then crib. Order matters for the win.
# ===========================================================================
proc ::cribbage::go_to_show {chan} {
    variable g
    set g($chan,state) "show"
    set dealer $g($chan,dealer)
    set pone   $g($chan,pone)
    set starter $g($chan,starter)
    msg $chan "[bold {--- The show ---}] Starter: [format_card $starter]"

    # pone first
    lassign [score_hand $g($chan,hand,$pone) $starter 0] sp dp
    msg $chan "[bold $pone] (hand): [format_hand $g($chan,hand,$pone)] = [bold $sp] ($dp)"
    if {[award $chan $pone $sp "hand"]} return

    # dealer next
    lassign [score_hand $g($chan,hand,$dealer) $starter 0] sd dd
    msg $chan "[bold $dealer] (hand): [format_hand $g($chan,hand,$dealer)] = [bold $sd] ($dd)"
    if {[award $chan $dealer $sd "hand"]} return

    # crib (dealer's)
    lassign [score_hand $g($chan,crib) $starter 1] sc dc
    msg $chan "[bold $dealer] (crib): [format_hand $g($chan,crib)] = [bold $sc] ($dc)"
    if {[award $chan $dealer $sc "crib"]} return

    end_hand $chan
}

proc ::cribbage::end_hand {chan} {
    variable g
    lassign $g($chan,players) p1 p2
    msg $chan "Scores - [bold $p1]: $g($chan,score,$p1) | [bold $p2]: $g($chan,score,$p2) (to $g($chan,target))"
    # swap dealer and deal the next hand
    set g($chan,dealer) [other $chan $g($chan,dealer)]
    set g($chan,timer) [after 2000 [list ::cribbage::timer_call $chan ::cribbage::new_hand]]
}

# ===========================================================================
# Award points; returns 1 if this ended the game (so callers can bail).
# ===========================================================================
proc ::cribbage::award {chan nick pts reason} {
    variable g
    if {$pts <= 0} { return 0 }
    incr g($chan,score,$nick) $pts
    if {$g($chan,score,$nick) >= $g($chan,target)} {
        set loser [other $chan $nick]
        set skunk ""
        if {$g($chan,score,$loser) < 91 && $g($chan,target) == 121} { set skunk " [bold {- SKUNK!}]" }
        msg $chan "[bold {*** GAME ***}] [bold $nick] reaches $g($chan,score,$nick) and wins!$skunk"
        variable rank_min_target
        if {![is_cpu $chan $nick]} {
            if {$g($chan,target) >= $rank_min_target} {
                add_win $nick
            } else {
                msg $chan "(Games to fewer than $rank_min_target don't count toward !cribtop.)"
            }
        }
        cleanup $chan
        return 1
    }
    return 0
}

# ===========================================================================
# Show / stop / help / leaderboard
# ===========================================================================
proc ::cribbage::pub_show {nick uhost hand chan arg} {
    variable g
    if {![is_chan_game $chan] && ![channel_enabled $chan]} return
    if {[throttled $nick]} return
    if {![is_chan_game $chan]} { to_player $nick $chan "No cribbage game running. Start one with [bold !crib]."; return }
    if {$g($chan,state) eq "waiting"} { to_player $nick $chan "Waiting for a second player ([llength $g($chan,players)]/2)."; return }
    lassign $g($chan,players) p1 p2
    to_player $nick $chan "[bold Cribbage] to $g($chan,target) - [bold $p1]: $g($chan,score,$p1) | [bold $p2]: $g($chan,score,$p2) | dealer: $g($chan,dealer) | phase: $g($chan,state)"
    if {$g($chan,state) eq "play"} {
        to_player $nick $chan "Count: [bold $g($chan,count)] | pile: [format_hand $g($chan,pile)] | turn: [bold $g($chan,turn)]"
    }
}

proc ::cribbage::pub_myhand {nick uhost hand chan arg} {
    variable g
    if {![is_chan_game $chan] || [lsearch -exact $g($chan,players) $nick] < 0} { return }
    if {[throttled $nick]} return
    # A human who /nicks to the CPU's name would otherwise be NOTICEd the
    # bot's full hand here. The CPU never needs its hand shown.
    if {[is_cpu $chan $nick]} { return }
    switch -- $g($chan,state) {
        discard { notice $nick "Your hand: [format_hand_idx $g($chan,hand,$nick)] (discard two: !discard <c1> <c2>)" }
        play    { notice $nick "Your cards: [format_hand $g($chan,toplay,$nick)] | count $g($chan,count)" }
        waiting { notice $nick "The game hasn't started yet - no cards dealt. Waiting for a second player." }
        default {
            if {[info exists g($chan,hand,$nick)]} {
                notice $nick "Your hand: [format_hand $g($chan,hand,$nick)]"
            } else {
                notice $nick "No hand to show right now."
            }
        }
    }
}

proc ::cribbage::pub_stop {nick uhost hand chan arg} {
    variable g
    if {![is_chan_game $chan]} {
        if {[channel_enabled $chan] && ![throttled $nick refuse]} { to_player $nick $chan "$nick: No game to stop." }
        return
    }
    if {[lsearch -exact $g($chan,players) $nick] < 0 && ![is_admin $nick $uhost $chan]} {
        if {![throttled $nick refuse]} { to_player $nick $chan "$nick: Only a player in the game or a channel op can stop it." }
        return
    }
    cleanup $chan
    msg $chan "[bold $nick] stopped the cribbage game."
}
proc ::cribbage::pub_top {nick uhost hand chan arg} {
    variable wins
    if {![channel_enabled $chan]} return
    if {[throttled $nick]} return
    if {[array size wins] == 0} { to_player $nick $chan "No cribbage wins recorded yet."; return }
    set pairs {}
    foreach {n v} [array get wins] { lappend pairs [list $n $v] }
    set pairs [lsort -integer -decreasing -index 1 $pairs]
    set out "[bold {Cribbage wins:}] "
    set rank 1
    foreach pr [lrange $pairs 0 4] {
        append out "${rank}. [lindex $pr 0] ([lindex $pr 1])  "
        incr rank
    }
    to_player $nick $chan $out
}

proc ::cribbage::cmd_help {nick chan {topic ""}} {
    switch -- [string tolower [string trim $topic]] {
        start -
        crib -
        cribbage {
            to_player $nick $chan "[bold {Cribbage - start:}] !cribbage or !crib \[target\] opens a join window (target is optional, 30-121, defaults to 121)."
            to_player $nick $chan "e.g. !crib 61 - starts a race to 61 instead of the default 121."
        }
        join {
            to_player $nick $chan "[bold {Cribbage - join:}] !join takes the open second seat and deals you in."
        }
        discard {
            to_player $nick $chan "[bold {Cribbage - discard:}] !discard <c1> <c2> sends two of your cards to the dealer's crib."
            to_player $nick $chan "Cards look like 5h, th, 10s, jc, ad (rank+suit; th/10 both work for ten)."
        }
        play {
            to_player $nick $chan "[bold {Cribbage - play:}] !play <card> plays that card during the pegging (15s, runs, pairs, 31s)."
        }
        go {
            to_player $nick $chan "[bold {Cribbage - go:}] !go declares \"go\" when you can't play without going over 31 (usually auto-detected)."
        }
        hand -
        cards {
            to_player $nick $chan "[bold {Cribbage - hand:}] !hand (or !cards) re-sends your current hand to you privately by NOTICE."
        }
        show -
        cribshow -
        status {
            to_player $nick $chan "[bold {Cribbage - show:}] !cribshow prints the board: both players' scores and whose turn it is."
        }
        stop -
        cribstop {
            to_player $nick $chan "[bold {Cribbage - stop:}] !cribstop (or !crib stop) ends the current game. Usable by either player or a channel op."
        }
        top -
        cribtop {
            to_player $nick $chan "[bold {Cribbage - top:}] !cribtop shows the wins leaderboard."
        }
        output {
            to_player $nick $chan "[bold {Cribbage - output:}] !crib output shows where replies to a single player go (help, errors, !cribshow, !cribtop); bot owners/masters can set it to notice, msg, channel or chnotice."
        }
        enable -
        disable -
        active -
        chan {
            to_player $nick $chan "[bold {Cribbage - channel:}] !crib enable|disable \[#channel|default|*\] turns the game on or off per channel (channel ops or bot owners only; * = every channel the bot is on). !crib active \[#channel|default|*\] shows the current setting. No target defaults to this channel."
        }
        default {
            to_player $nick $chan "[bold {Cribbage:}] !crib \[target 30-121\] start | !join | !discard <c1> <c2> | !play <card> | !go | !hand (or !cards) | !cribshow | !cribstop | !cribtop"
            to_player $nick $chan "Cards like 5h, th, 10s, jc, ad. Play to 121 by default (15s, runs, pairs, flush, nobs, pegging). Hands are sent by NOTICE. Idle games auto-stop after 5 min."
            to_player $nick $chan "!cribbagehelp <topic> for details: start, join, discard, play, go, hand, show, stop, top, output, enable/disable/active."
        }
    }
}

proc ::cribbage::pub_help {nick uhost hand chan arg} {
    if {![channel_enabled $chan]} return
    if {[throttled $nick]} return
    cmd_help $nick $chan [string trim $arg]
}

proc ::cribbage::cleanup {chan} {
    variable g
    if {[info exists g($chan,timer)]} { catch {after cancel $g($chan,timer)} }
    if {[info exists g($chan,idle)]}  { catch {after cancel $g($chan,idle)} }
    # Unset EVERY key for this channel (string-prefix match: channel names can
    # contain glob characters, so no glob patterns here). The state key goes
    # too, so nothing at all is left behind per channel.
    set pfx "$chan,"
    foreach key [array names g] { if {[string first $pfx $key] == 0} { unset g($key) } }
}
# ---------------------------------------------------------------------------
# Inactivity timeout: whenever we're waiting on a human's !discard/!play/!go,
# arm_idle (re)starts a single clock for the channel. If nothing arrives
# before it fires, the game is stopped rather than sitting in memory forever
# blocking a new !crib in that channel. Any real action moves the game to
# another wait point (which calls arm_idle again) or ends it via cleanup
# (which cancels this), so there's never more than one live idle timer per
# channel.
proc ::cribbage::arm_idle {chan} {
    variable g
    variable idle_ms
    if {![is_chan_game $chan]} return       ;# never arm a timer for a dead game
    if {[info exists g($chan,idle)]} { catch {after cancel $g($chan,idle)} }
    set g($chan,idle) [after $idle_ms [list ::cribbage::timer_call $chan ::cribbage::idle_expire]]
}
proc ::cribbage::idle_expire {chan} {
    variable g
    if {![is_chan_game $chan]} { return }
    msg $chan "[bold {Cribbage:}] game stopped - no move for a while."
    cleanup $chan
}

# ===========================================================================
# Bindings
# ===========================================================================
# Every command goes through ::cribbage::dispatch (error containment, channel
# case-folding). Re-sourcing on .rehash is idempotent: each (type, mask, proc)
# is unbound before being bound, including the pre-hardening direct bindings
# (::cribbage::pub_*) so upgrading via .rehash cannot leave duplicates that
# would make every command fire twice.
foreach ::cribbage::_p {pub_start pub_join pub_discard pub_play pub_go pub_myhand
                        pub_show pub_stop pub_top pub_help} {
    proc ::cribbage::h_$::cribbage::_p {nick uhost hand chan arg} \
        "::cribbage::dispatch $::cribbage::_p \$nick \$uhost \$hand \$chan \$arg"
}
proc ::cribbage::rebind {type mask newproc {oldproc ""}} {
    foreach p [list $newproc $oldproc] {
        if {$p ne ""} { catch {unbind $type - $mask $p} }
    }
    bind $type - $mask $newproc
}
foreach {::cribbage::_cmd ::cribbage::_p} {
    !cribbage pub_start   !crib pub_start
    !discard pub_discard  !play pub_play    !go pub_go
    !hand pub_myhand      !cards pub_myhand !cribshow pub_show
    !cribstop pub_stop    !cribtop pub_top
    !cribhelp pub_help    !cribbagehelp pub_help
} {
    ::cribbage::rebind pub $::cribbage::_cmd ::cribbage::h_$::cribbage::_p ::cribbage::$::cribbage::_p
}
# !join moved from pub to pubm (see h_pubm_join): drop the old pub binds.
catch {unbind pub - !join ::cribbage::h_pub_join}
catch {unbind pub - !join ::cribbage::pub_join}
::cribbage::rebind pubm "% !join*" ::cribbage::h_pubm_join
::cribbage::rebind msg discard  ::cribbage::h_msg_discard
::cribbage::rebind msg !discard ::cribbage::h_msg_discard
::cribbage::rebind part *  ::cribbage::h_left
::cribbage::rebind sign *  ::cribbage::h_left
::cribbage::rebind splt *  ::cribbage::h_left
::cribbage::rebind nick *  ::cribbage::h_nick
::cribbage::rebind kick *  ::cribbage::h_kick
foreach ::cribbage::_t {prerestart die sigterm sigquit sigill} {
    ::cribbage::rebind evnt $::cribbage::_t ::cribbage::h_evnt
}
unset -nocomplain ::cribbage::_p ::cribbage::_cmd ::cribbage::_t

# Load persisted state once per process (not per rehash): the in-memory arrays
# are the source of truth after first load, and a rehash must not clobber a
# newer in-memory value with an older on-disk one.
if {![info exists ::cribbage::wins_loaded]} {
    ::cribbage::load_wins
    set ::cribbage::wins_loaded 1
}
if {![info exists ::cribbage::chans_loaded]} {
    ::cribbage::load_chans
    set ::cribbage::chans_loaded 1
}
putlog "cribbage.tcl loaded - !crib to play (2-handed, vs bot or a friend). !cribbagehelp for commands."
