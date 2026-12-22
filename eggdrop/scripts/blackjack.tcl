# Copyright (C) 2026 Eggdrop Scripts Project
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

# blackjack.tcl - Multiplayer blackjack game for Eggdrop
# Commands: !blackjack/!bjstart/!bj [bet], !join [bet], !hit, !stand, !double, !bjstop, !chips, !bjtop,
#           !bjhelp/!blackjackhelp [topic]
# Continuous mode: rounds restart automatically after each game. !bjstop ends the loop.
# Per-channel control (channel op or bot master):
#   !blackjack enable|disable [#channel|default|*]  -- turn the game on/off
#   !blackjack active [#channel|default]            -- check current state
# enable/disable/active are always checked first, even in a disabled channel,
# so a channel can never lock out its own re-enable command. Disabling a
# channel stops new rounds from dealing (at the next round boundary) but
# lets any hand already in progress finish normally -- see start_game.
# Drop into your eggdrop scripts/ folder and add to your config:
#   source scripts/blackjack.tcl

# Rehash-leak guard for the help trigger, same pattern baseball.tcl/
# masterhelp.tcl/battleship.tcl use for their own binds: unbind whatever was
# ACTUALLY registered last time (which may not match $helptrigger below, if
# it was edited before this rehash), not a guaranteed no-op against the new
# value. The rest of this script's binds (!blackjack, !hit, etc.) get the
# same unbind-before-bind treatment further down, right where they're
# registered (see the comment above the bind foreach loop).
# saved data lives in <eggdrop>/data, see datadir.tcl
source [file join [file dirname [file normalize [info script]]] datadir.tcl]
if {[namespace exists ::blackjack] && [info exists ::blackjack::bound_helptrigger] \
        && $::blackjack::bound_helptrigger ne ""} {
    catch { unbind pub - $::blackjack::bound_helptrigger ::blackjack::pub_bjhelp }
}

namespace eval ::blackjack {
    variable games
    variable chips
    # These are the operator-facing knobs meant to be hand-edited in this
    # file: "variable NAME; set NAME value", applied on every load and every
    # .rehash. Live state (games, chips, the on/off switches) is declared
    # without a value and only initialised when missing, so a rehash keeps
    # it.
    variable chipfile;    set chipfile    [file join [::datadir::dir blackjack scripts/blackjack_chips.dat* scripts/blackjack_channels.state*] blackjack_chips.dat]
    variable default_bet; set default_bet  10
    variable min_bet;     set min_bet       1
    variable max_bet;     set max_bet    1000
    variable starting_chips; set starting_chips 1000
    variable join_time;   set join_time    30
    variable rejoin_time; set rejoin_time  10
    variable max_idle_rounds; set max_idle_rounds 3
    # Seconds the player whose turn it is gets before the table moves on
    # without them. See arm_turn_timer: without this a player who quits,
    # parts, changes nick or simply walks away mid-hand stalls the round
    # forever, because every other seat is gated on "it's not your turn".
    variable turn_time;   set turn_time    60

    # !bjhelp / !blackjackhelp trigger. helptrigger is the configured value;
    # bound_helptrigger is what was actually bound last time, tracked
    # separately so the rehash guard above can unbind the OLD one.
    variable helptrigger; set helptrigger "!blackjackhelp"
    variable bound_helptrigger
    if {![info exists bound_helptrigger]} { set bound_helptrigger "" }

    # How the bot's multi-line help text is delivered -- "!bjhelp [topic]"
    # and "!blackjackhelp [topic]", the one command here that dumps several
    # lines into the channel at once (up to 4 for one topic). Everything
    # else in this script is a single line -- the deal, each action, results
    # -- and is the shared table state itself, so it always stays on the
    # channel regardless of this setting. This setting:
    #   chan    - PRIVMSG to the channel (default, original behavior)
    #   notice  - NOTICE to the requesting nick, off-channel
    #   msg     - PRIVMSG to the requesting nick, off-channel
    variable outmode; set outmode "notice"
    if {[lsearch -exact {chan notice msg} $outmode] < 0} { set outmode "chan" }

    # Per-channel on/off scoping, same shape as archhelp.tcl/baseball.tcl/
    # battleship.tcl: enabled_default is the global fallback, enabled_bychan
    # holds explicit per-channel overrides (keyed by lowercased channel).
    # Both are guarded so a rehash (which re-sources this file) doesn't wipe
    # a runtime toggle back to the config default.
    variable enabled_default
    if {![info exists enabled_default]} { set enabled_default 1 }
    variable enabled_bychan
    if {![array exists enabled_bychan]} { array set enabled_bychan {} }
    variable script_dir [file normalize [file dirname [info script]]]
    variable chanstatefile [file join [::datadir::dir blackjack] blackjack_channels.state]

    array set games {}
    array set chips {}
}

# ---------------------------------------------------------------------------
# Chip persistence
# ---------------------------------------------------------------------------

proc ::blackjack::load_chips {} {
    variable chips
    variable chipfile
    if {[file exists $chipfile]} {
        # Caught: this runs at source time, so an unreadable file (bad
        # permissions, a directory in its place) threw before the binds at the
        # bottom were ever registered -- the whole script silently failed to
        # load rather than starting with empty balances.
        if {[catch {::datadir::reader $chipfile} fd]} {
            putlog "blackjack.tcl: ERROR reading $chipfile: $fd"
            return
        }
        while {[gets $fd line] >= 0} {
            # Parse each record as a proper Tcl list. Guard against a malformed
            # line (e.g. a legacy/hand-edited entry with an unbalanced brace) so
            # one bad record can't throw and abort the whole load — which would
            # otherwise prevent the script from sourcing at all.
            if {[catch {llength $line} n] || $n != 2} { continue }
            set v [lindex $line 1]
            if {![string is integer -strict $v]} { continue }
            # Strip control/formatting bytes from the stored nick so a legacy or
            # hand-edited record can't later inject a CTCP/color code when it is
            # echoed by !bjtop. Drop a record that is empty once sanitized.
            set k [sanitize_name [string tolower [lindex $line 0]]]
            if {$k eq ""} { continue }
            set chips($k) $v
        }
        close $fd
    }
}

proc ::blackjack::save_chips {} {
    variable chips
    variable chipfile
    # Atomic write. The old version opened the LIVE file with "w", which
    # truncates it to zero before a single byte is written -- so a full disk,
    # a permissions change, or the bot being killed mid-write left the chip
    # file empty or half-written and wiped every player's balance. add_chips
    # calls this on every deduction and every payout, so that window was hit
    # once per player per round, all night.
    #
    # Write a temp file and rename it into place instead: rename is atomic, so
    # the real file is only ever replaced by a complete one, and a failure
    # leaves the previous good file untouched. Errors are caught and logged
    # rather than thrown, because this is called from the middle of the payout
    # loop -- an uncaught error there would abort resolve_game with some
    # players paid and the rest not.
    #
    # Opened {WRONLY CREAT EXCL} 0600 rather than plain "w": this file holds
    # every player's real chip balance, the actual stakes of the game, so it
    # gets the same lock-down as baseball.tcl's save_data/battleship.tcl's
    # save_chanstate -- permissions applied atomically at creation (no window
    # where the temp file sits at umask-default permissions), and EXCL so a
    # stale or maliciously pre-planted file at the exact temp path is refused
    # rather than silently truncated and written through.
    set tmp ""
    if {[catch { set fd [::datadir::temp $chipfile tmp] } err]} {
        putlog "blackjack.tcl: ERROR saving chips to $chipfile: $err"
        return 0
    }
    if {[catch {
        foreach nick [array names chips] {
            puts $fd [list $nick $chips($nick)]
        }
        close $fd
        ::datadir::commit $tmp $chipfile
        catch { file attributes $chipfile -permissions 0600 }
    } err]} {
        catch {close $fd}
        catch {file delete -- $tmp}
        putlog "blackjack.tcl: ERROR saving chips to $chipfile: $err"
        return 0
    }
    return 1
}

# ---------------------------------------------------------------------------
# Per-channel enable/disable persistence
#
# A separate small state file rather than reusing blackjack_chips.dat's
# nick/amount format -- that file is a flat "name value" list and mixing in
# "default on"/"channel #chan off" records would either collide with a nick
# literally named "default" or need a format bump that breaks old chip data.
# Same atomic temp-file + rename + restrictive-permissions pattern as
# save_chips above, for the same reason: a crash or full disk mid-write must
# never leave a half-written or truncated state file.
# ---------------------------------------------------------------------------

proc ::blackjack::channel_enabled {chan_} {
    variable enabled_default
    variable enabled_bychan
    set lchan [string tolower $chan_]
    if {[info exists enabled_bychan($lchan)]} { return $enabled_bychan($lchan) }
    return $enabled_default
}

# Channel op or bot master, same convention as baseball.tcl/battleship.tcl's
# isadmin -- but built from this file's own existing isop/finduser/matchattr
# idiom (see pub_bjstop) rather than importing their matchattr-on-$hand
# style, for consistency within this one file.
proc ::blackjack::isadmin {nick uhost chan_} {
    if {[isop $nick $chan_]} { return 1 }
    if {[matchattr [finduser $nick!$uhost] n]} { return 1 }
    return 0
}

proc ::blackjack::save_chanstate {} {
    variable enabled_default
    variable enabled_bychan
    variable chanstatefile
    # Same EXCL hardening as save_chips above: "w 0600" still sets
    # permissions atomically at creation, but with no EXCL it would happily
    # truncate and write through a stale or pre-planted file already sitting
    # at the exact temp path instead of refusing it.
    set tmp ""
    if {[catch { set fd [::datadir::temp $chanstatefile tmp] } err]} {
        putlog "blackjack.tcl: ERROR saving $chanstatefile: $err"
        return 0
    }
    if {[catch {
        puts $fd "default [expr {$enabled_default ? {on} : {off}}]"
        foreach chan_ [array names enabled_bychan] {
            puts $fd "channel $chan_ [expr {$enabled_bychan($chan_) ? {on} : {off}}]"
        }
        close $fd
        ::datadir::commit $tmp $chanstatefile
        catch { file attributes $chanstatefile -permissions 0600 }
    } err]} {
        catch {close $fd}
        catch {file delete -- $tmp}
        putlog "blackjack.tcl: ERROR saving $chanstatefile: $err"
        return 0
    }
    return 1
}

proc ::blackjack::load_chanstate {} {
    variable enabled_default
    variable enabled_bychan
    variable chanstatefile
    if {![file exists $chanstatefile]} { return }
    if {[catch {::datadir::reader $chanstatefile} fd]} {
        putlog "blackjack.tcl: ERROR reading $chanstatefile: $fd"
        return
    }
    while {[gets $fd line] >= 0} {
        set line [string trim $line]
        if {$line eq ""} { continue }
        if {[catch {llength $line} n] || $n < 2} { continue }
        set kind [lindex $line 0]
        if {$kind eq "default"} {
            set enabled_default [expr {[lindex $line 1] eq "on"}]
        } elseif {$kind eq "channel" && $n >= 3} {
            set enabled_bychan([string tolower [lindex $line 1]]) [expr {[lindex $line 2] eq "on"}]
        }
    }
    close $fd
}

# Admin-gated: turn a channel (or the global default) on/off. Target syntax
# matches the other 3 scripts: "#channel", "default", or "*" (every channel
# with an existing override, plus the default).
proc ::blackjack::cmd_channel_toggle {chan_ nick uhost on target} {
    if {![isadmin $nick $uhost $chan_]} {
        putserv "PRIVMSG $chan_ :$nick: Only a channel op or bot master can do that."
        return
    }
    variable enabled_default
    variable enabled_bychan
    set target [sanitize_name [string trim $target]]
    if {$target eq ""} { set target $chan_ }
    set word [expr {$on ? "enabled" : "disabled"}]
    if {$target eq "*"} {
        set enabled_default $on
        foreach c [array names enabled_bychan] { set enabled_bychan($c) $on }
        putserv "PRIVMSG $chan_ :$nick: Blackjack $word for the default and every channel with an override."
    } elseif {$target eq "default"} {
        set enabled_default $on
        putserv "PRIVMSG $chan_ :$nick: Blackjack $word by default for channels with no override."
    } else {
        set enabled_bychan([string tolower $target]) $on
        putserv "PRIVMSG $chan_ :$nick: Blackjack $word for $target."
    }
    save_chanstate
}

proc ::blackjack::cmd_channel_active {chan_ target {nick ""}} {
    variable enabled_default
    variable enabled_bychan
    # Anyone can ask and the target is echoed back: throttle and clean it.
    if {$nick ne "" && ![pub_throttle_ok $nick active]} { return }
    set target [sanitize_name [string trim $target]]
    if {$target eq ""} { set target $chan_ }
    if {$target eq "default"} {
        putserv "PRIVMSG $chan_ :Default: [expr {$enabled_default ? {on} : {off}}]"
        return
    }
    set lchan [string tolower $target]
    if {[info exists enabled_bychan($lchan)]} {
        putserv "PRIVMSG $chan_ :$target: [expr {$enabled_bychan($lchan) ? {on} : {off}}] (explicit override; default is [expr {$enabled_default ? {on} : {off}}])"
    } else {
        putserv "PRIVMSG $chan_ :$target: [expr {$enabled_default ? {on} : {off}}] (using default; no channel override set)"
    }
}

# Read-only balance lookup. Does NOT create or persist a record, so it is safe
# to call with arbitrary/attacker-supplied targets (e.g. from !chips) without
# bloating the data file or forcing a disk write on every query.
proc ::blackjack::peek_chips {nick} {
    variable chips
    variable starting_chips
    set lnick [string tolower $nick]
    if {[info exists chips($lnick)]} { return $chips($lnick) }
    return $starting_chips
}

# Ensure a player has a record and return it. Creation persists naturally on the
# next chip change (add_chips), so no save is needed here. Only call this for
# real players entering the game flow, never for a bare lookup.
proc ::blackjack::get_chips {nick} {
    variable chips
    variable starting_chips
    set lnick [string tolower $nick]
    if {![info exists chips($lnick)]} {
        set chips($lnick) $starting_chips
    }
    return $chips($lnick)
}

proc ::blackjack::add_chips {nick amount} {
    variable chips
    set lnick [string tolower $nick]
    set chips($lnick) [expr {[get_chips $nick] + $amount}]
    save_chips
}

# ---------------------------------------------------------------------------
# IRC color helpers
# ---------------------------------------------------------------------------

proc ::blackjack::color {fg text} {
    return "\003${fg}${text}\003"
}

proc ::blackjack::bold {text} {
    return "\002${text}\002"
}

# Routes one line of help output according to $outmode -- see the config
# comment above outmode's declaration. Falls back to the channel whenever no
# requesting nick is available, so this is always safe to call with nick "".
proc ::blackjack::reply {nick chan text} {
    variable outmode
    if {$nick eq ""} { puthelp "PRIVMSG $chan :$text"; return }
    switch -- $outmode {
        notice { puthelp "NOTICE $nick :$text" }
        msg    { puthelp "PRIVMSG $nick :$text" }
        default { puthelp "PRIVMSG $chan :$text" }
    }
}

# Neutralize any nick-derived string before it is stored or echoed. Strips the
# IRC control/formatting bytes (CTCP \001, bold \002, color \003, reset \017 and
# every other C0 char in 0x00-0x1f) and caps the length. Without this, a stored
# nick containing \001 turns a bot reply into a channel CTCP, and color/reset
# codes let stored data recolor or truncate the line. Applied both on the way IN
# (chip-file load) and on the way OUT (leaderboard) so a legacy/hand-edited or
# otherwise poisoned chips file can't inject through the bot.
proc ::blackjack::sanitize_name {name} {
    regsub -all {[\x00-\x1f]} $name "" name
    return [string range $name 0 31]
}

# Per-nick-per-command throttle for the public commands that emit channel
# output on demand without changing any game state (!chips, !bjtop) -- same
# gap, same fix as battleship.tcl's pub_throttle_ok: !chips/!bjtop answer
# ANY nick, in or out of a game, whether or not one is running, so without
# this a single user could drive unlimited bot traffic into the channel
# just by repeating one of them. Game-changing commands don't need this --
# they're already gated on whose turn it is or on being seated.
namespace eval ::blackjack { variable last_pub ; array set last_pub {} }
proc ::blackjack::pub_throttle_ok {nick cmd {seconds 3}} {
    variable last_pub
    set key "$cmd,[string tolower $nick]"
    set now [clock seconds]
    if {[array size last_pub] > 256} {
        foreach k [array names last_pub] {
            if {$now - $last_pub($k) > 60} { unset -nocomplain last_pub($k) }
        }
    }
    if {[info exists last_pub($key)] && $now - $last_pub($key) < $seconds} { return 0 }
    set last_pub($key) $now
    return 1
}

# Suit colors: hearts/diamonds red (04), clubs/spades black on white (01)
proc ::blackjack::suit_color {suit} {
    switch $suit {
        H - D { return 04 }
        default { return 01 }
    }
}

# ---------------------------------------------------------------------------
# Deck / card logic
# ---------------------------------------------------------------------------

proc ::blackjack::create_deck {} {
    set suits {H D C S}
    set ranks {2 3 4 5 6 7 8 9 T J Q K A}
    set deck {}
    foreach suit $suits {
        foreach rank $ranks {
            lappend deck "$rank$suit"
        }
    }
    return $deck
}

proc ::blackjack::shuffle_deck {deck} {
    set len [llength $deck]
    for {set i [expr {$len - 1}]} {$i > 0} {incr i -1} {
        set j [expr {int(rand() * ($i + 1))}]
        set tmp [lindex $deck $i]
        lset deck $i [lindex $deck $j]
        lset deck $j $tmp
    }
    return $deck
}

proc ::blackjack::draw_card {chan} {
    variable games
    # Replenish when the shoe runs dry: with unbounded hits/continuous rounds a
    # 52-card deck can empty mid-hand, and an empty draw ("") crashes hand_value
    # via [incr total ""] — wedging the game with bets already deducted.
    if {[llength $games($chan,deck)] == 0} {
        # A plain fresh 52-card deck doesn't know which cards are already
        # sitting in a hand on the table -- with up to 7 players plus the
        # dealer all still hitting, a busy round can burn through the
        # original shoe before it ends, and reshuffling a deck that still
        # contains, say, the Ace of Spades a player is already holding lets
        # that same card turn up a second time in the same round. Exclude
        # every card currently in any hand or the dealer's hand first.
        set inplay {}
        if {[info exists games($chan,hands)]} {
            dict for {ihn ih} $games($chan,hands) { foreach c $ih { lappend inplay $c } }
        }
        if {[info exists games($chan,dealer)]} {
            foreach c $games($chan,dealer) { lappend inplay $c }
        }
        set fresh {}
        foreach c [create_deck] {
            if {[lsearch -exact $inplay $c] < 0} { lappend fresh $c }
        }
        set games($chan,deck) [shuffle_deck $fresh]
        putserv "PRIVMSG $chan :[bold {-- Fresh deck shuffled in --}]"
    }
    set card [lindex $games($chan,deck) 0]
    set games($chan,deck) [lrange $games($chan,deck) 1 end]
    return $card
}

proc ::blackjack::card_value {card} {
    switch [string index $card 0] {
        A            { return 11 }
        K - Q - J - T { return 10 }
        default      { return [string index $card 0] }
    }
}

proc ::blackjack::hand_value {hand} {
    set total 0
    set aces  0
    foreach card $hand {
        incr total [card_value $card]
        if {[string index $card 0] eq "A"} { incr aces }
    }
    while {$total > 21 && $aces > 0} {
        incr total -10
        incr aces  -1
    }
    return $total
}

proc ::blackjack::format_card {card} {
    set rank [string index $card 0]
    set suit [string index $card 1]
    switch $suit {
        H { set sym "\u2665" }
        D { set sym "\u2666" }
        C { set sym "\u2663" }
        S { set sym "\u2660" }
    }
    set r [expr {$rank eq "T" ? "10" : $rank}]
    return [color [suit_color $suit] "${r}${sym}"]
}

proc ::blackjack::format_hand {hand {hide_second 0}} {
    set out {}
    set idx 0
    foreach card $hand {
        if {$hide_second && $idx == 1} {
            lappend out "\[??\]"
        } else {
            lappend out "\[[format_card $card]\]"
        }
        incr idx
    }
    return [join $out " "]
}

proc ::blackjack::is_blackjack {hand} {
    return [expr {[llength $hand] == 2 && [hand_value $hand] == 21}]
}

# ---------------------------------------------------------------------------
# Validate a bet amount
# ---------------------------------------------------------------------------

proc ::blackjack::validate_bet {nick chan raw_arg} {
    variable default_bet
    variable min_bet
    variable max_bet

    set bet $default_bet
    if {$raw_arg ne ""} {
        if {![regexp {^[0-9]+$} $raw_arg]} {
            # Previously fell straight through to $default_bet for ANY
            # non-matching text -- so "!join 1o0" (a typo for 100) or
            # "!join -5" silently staked the default 10 chips instead of
            # rejecting the bad input, which in a chip game means the
            # player's money moves without them noticing their bet wasn't
            # the one they typed.
            putserv "PRIVMSG $chan :$nick: Bet must be a whole number of chips."
            return -1
        }
        # Canonicalize to a leading-zero-free decimal string. The accept regexp
        # admits forms like 08/09/010 that Tcl's expr reads as OCTAL, which throws
        # "invalid octal number" on 08/09 (killing the command + spamming the log)
        # or silently misvalues the bet (010 -> 8, 0100 -> 64). Stripping leading
        # zeros keeps it decimal and arbitrary-precision, so the min/max checks
        # below still gate the real value.
        set bet [string trimleft $raw_arg 0]
        if {$bet eq ""} { set bet 0 }
    }

    if {$bet < $min_bet} {
        putserv "PRIVMSG $chan :$nick: Minimum bet is $min_bet chip(s)."
        return -1
    }
    if {$bet > $max_bet} {
        putserv "PRIVMSG $chan :$nick: Maximum bet is $max_bet chips."
        return -1
    }

    set have [get_chips $nick]
    if {$have < $bet} {
        putserv "PRIVMSG $chan :$nick: Not enough chips! You have [bold $have] chips."
        return -1
    }
    return $bet
}

# ---------------------------------------------------------------------------
# Public commands
# ---------------------------------------------------------------------------

proc ::blackjack::pub_blackjack {nick uhost hand chan arg} {
    variable games
    variable join_time

    set arg [string trim $arg]

    # enable/disable/active are dispatched before anything else, including
    # the channel-enabled gate below -- otherwise a channel op could disable
    # blackjack in their own channel and then have no command left to turn
    # it back on.
    set argwords [regexp -all -inline {\S+} $arg]
    set subcmd [string tolower [lindex $argwords 0]]
    if {$subcmd eq "enable" || $subcmd eq "disable"} {
        cmd_channel_toggle $chan $nick $uhost [expr {$subcmd eq "enable"}] [lindex $argwords 1]
        return
    }
    if {$subcmd eq "active"} {
        cmd_channel_active $chan [lindex $argwords 1] $nick
        return
    }

    # Allow "!blackjack stop" as an alias for !bjstop -- checked before the
    # channel-enabled gate below so a disabled channel can still emergency-
    # stop a game that was already running (pub_bjstop itself is never
    # gated, for the same reason).
    if {[string tolower $arg] eq "stop"} {
        pub_bjstop $nick $uhost $hand $chan ""
        return
    }

    if {![channel_enabled $chan]} { return }

    if {[info exists games($chan,state)] && $games($chan,state) ne "none"} {
        if {[pub_throttle_ok $nick refuse 5]} {
            putserv "PRIVMSG $chan :$nick: A game is already running. Use !join to join or wait for it to finish."
        }
        return
    }

    set bet [validate_bet $nick $chan $arg]
    if {$bet < 0} { return }

    set games($chan,state)   "waiting"
    set games($chan,players) [list $nick]
    set games($chan,bets)    [dict create $nick $bet]
    set games($chan,starter) $nick

    putserv "PRIVMSG $chan :[bold $nick] starts a Blackjack game with a [bold $bet]-chip bet! Type [bold {!join [bet]}] to join. Starting in $join_time seconds."
    set games($chan,timer) [utimer $join_time [list ::blackjack::start_game $chan]]
}

# "!join" is shared with other games on this bot (battleship.tcl binds
# "pub !join" too). Eggdrop allows only ONE pub bind per command, so whichever
# script loaded last silently took "!join" away from the other. This one is
# bound as a stackable pubm instead (see the binds at the bottom), and stays
# silent when there's no Blackjack table waiting -- that "!join" was likely
# meant for a different game.
proc ::blackjack::pubm_join {nick uhost hand chan text} {
    set text [string trim $text]
    if {![regexp -nocase {^!join(?:\s+(.*))?$} $text -> arg]} { return 0 }
    pub_join $nick $uhost $hand $chan $arg
    return 0
}

proc ::blackjack::pub_join {nick uhost hand chan arg} {
    variable games

    if {![channel_enabled $chan]} { return }

    set arg [string trim $arg]

    if {![info exists games($chan,state)] || $games($chan,state) ne "waiting"} {
        # A table mid-hand gets the hint; with no table at all, stay quiet.
        if {[info exists games($chan,state)] && $games($chan,state) ne "none"
                && [pub_throttle_ok $nick refuse 5]} {
            putserv "PRIVMSG $chan :$nick: This hand is already dealt -- !join during the next round's join window."
        }
        return
    }

    set bet [validate_bet $nick $chan $arg]
    if {$bet < 0} { return }

    if {$nick in $games($chan,players)} {
        # Already in — allow bet update
        set old_bet [dict get $games($chan,bets) $nick]
        dict set games($chan,bets) $nick $bet
        putserv "PRIVMSG $chan :$nick: Bet updated from $old_bet to [bold $bet] chip(s)."
        return
    }

    # Cap the table like a real one: bounds per-round output volume and keeps
    # a clone army from flooding the channel through the bot.
    if {[llength $games($chan,players)] >= 7} {
        putserv "PRIVMSG $chan :$nick: Table is full (7 seats). Try next round."
        return
    }

    lappend games($chan,players) $nick
    dict set games($chan,bets) $nick $bet
    # Clear a stale departed-marker: without this, a player who quit, then
    # reconnected and rejoined before the next round dealt would still be
    # silently dropped by start_game's departed-filter below.
    if {[info exists games($chan,departed)]} {
        set idx [lsearch -exact $games($chan,departed) [string tolower $nick]]
        if {$idx >= 0} { set games($chan,departed) [lreplace $games($chan,departed) $idx $idx] }
    }

    set count [llength $games($chan,players)]
    putserv "PRIVMSG $chan :[bold $nick] joins with a [bold $bet]-chip bet! ($count player[expr {$count==1?"":"s"}] in next round)"
}

proc ::blackjack::start_game {chan} {
    variable games
    variable max_idle_rounds
    variable rejoin_time

    if {![info exists games($chan,state)] || $games($chan,state) ne "waiting"} { return }

    if {[info exists games($chan,timer)]} {
        catch {killutimer $games($chan,timer)}
        unset games($chan,timer)
    }

    # start_game is the single choke point for both the initial deal and
    # every continuous-mode round restart, so gating here (rather than
    # every pub_* command) is what actually stops the loop once a channel
    # is disabled. Deliberately NOT gating !hit/!stand/!double or !bjstop:
    # a hand already dealt has real chips on the line, and the existing
    # turn-timer safety net (arm_turn_timer/turn_timeout) still needs to be
    # able to resolve it even in a disabled channel -- see the header
    # comment block and cmd_help's "channel" topic for the full rationale.
    if {![channel_enabled $chan]} {
        putserv "PRIVMSG $chan :Blackjack is disabled in this channel. Ending the loop."
        cleanup_game $chan
        return
    }

    # Drop any players who can no longer cover their bet (e.g. they went broke
    # in a previous round of continuous mode). Without this, the deduction below
    # would charge them into a negative balance. They can rejoin with an
    # affordable bet during the next waiting window.
    #
    # Also drop anyone who quit/parted since the last round: note_departure
    # defers removal of a mid-hand player to here (the one point between
    # rounds where players/bets/active_players have no positional state to
    # corrupt), rather than mutating those structures live off a nick/part/
    # sign event.
    set departed {}
    if {[info exists games($chan,departed)]} { set departed $games($chan,departed) }
    if {[info exists games($chan,players)]} {
        set affordable {}
        foreach nick $games($chan,players) {
            if {[lsearch -exact $departed [string tolower $nick]] >= 0} {
                putserv "PRIVMSG $chan :$nick left the channel earlier -- sitting out."
                set games($chan,bets) [dict remove $games($chan,bets) $nick]
                continue
            }
            set bet [dict get $games($chan,bets) $nick]
            if {[get_chips $nick] < $bet} {
                putserv "PRIVMSG $chan :$nick sits out — not enough chips to cover a $bet-chip bet."
                set games($chan,bets) [dict remove $games($chan,bets) $nick]
            } else {
                lappend affordable $nick
            }
        }
        set games($chan,players) $affordable
    }
    unset -nocomplain games($chan,departed)

    # If no players, increment idle counter and retry or give up
    if {![info exists games($chan,players)] || [llength $games($chan,players)] == 0} {
        set idle [expr {[info exists games($chan,idle)] ? $games($chan,idle) + 1 : 1}]
        if {$idle >= $max_idle_rounds} {
            putserv "PRIVMSG $chan :No players joined after $max_idle_rounds attempts. Blackjack stopped. Type !blackjack to start a new game."
            cleanup_game $chan
        } else {
            set games($chan,idle) $idle
            set remaining [expr {$max_idle_rounds - $idle}]
            putserv "PRIVMSG $chan :No players — waiting for someone to join. ($remaining attempt[expr {$remaining==1?"":"s"}] left before auto-stop)"
            set games($chan,timer) [utimer $rejoin_time [list ::blackjack::start_game $chan]]
        }
        return
    }

    # Reset idle counter when a round actually fires
    if {[info exists games($chan,idle)]} { unset games($chan,idle) }

    # Deduct bets up front
    foreach nick $games($chan,players) {
        add_chips $nick [expr {-[dict get $games($chan,bets) $nick]}]
    }

    set games($chan,deck)    [shuffle_deck [create_deck]]
    set games($chan,hands)   [dict create]
    set games($chan,doubled) [dict create]
    set games($chan,dealer)  {}
    set games($chan,current) 0
    set games($chan,state)   "playing"

    foreach nick $games($chan,players) {
        dict set games($chan,hands)   $nick [list [draw_card $chan] [draw_card $chan]]
        dict set games($chan,doubled) $nick 0
    }
    set games($chan,dealer) [list [draw_card $chan] [draw_card $chan]]

    putserv "PRIVMSG $chan :[bold {--- Dealing cards ---}]"
    putserv "PRIVMSG $chan :Dealer: [format_hand $games($chan,dealer) 1]"

    foreach nick $games($chan,players) {
        set h [dict get $games($chan,hands) $nick]
        putserv "PRIVMSG $chan :$nick: [format_hand $h] ([bold [hand_value $h]])"
    }

    check_blackjacks $chan
}

proc ::blackjack::check_blackjacks {chan} {
    variable games

    set remaining {}
    foreach nick $games($chan,players) {
        set h [dict get $games($chan,hands) $nick]
        if {[is_blackjack $h]} {
            putserv "PRIVMSG $chan :[bold $nick] has [color 08 BLACKJACK]!"
        } else {
            lappend remaining $nick
        }
    }

    set games($chan,active_players) $remaining
    set games($chan,current) 0

    if {[llength $remaining] == 0} {
        dealer_play $chan
    } else {
        prompt_player $chan
    }
}

# ---------------------------------------------------------------------------
# Turn clock
#
# The table advances only when the *current* player acts: !hit/!stand/!double
# all refuse anyone else with "It's not your turn". So if that player stops
# responding -- they quit, got netsplit, parted, changed nick (which makes
# their new nick fail the $nick ne $cur check against the old one recorded in
# active_players), or just wandered off -- the hand never ends. Bets are
# already deducted at that point, and the only way out was a channel op with
# !bjstop, because the starter is barred from stopping mid-hand.
#
# One timer per channel, keyed to the seat index and nick it was armed for, so
# a stale callback that survives an action can never stand the wrong player.
# ---------------------------------------------------------------------------
proc ::blackjack::cancel_turn_timer {chan} {
    variable games
    if {[info exists games($chan,turntimer)]} {
        catch {killutimer $games($chan,turntimer)}
        unset -nocomplain games($chan,turntimer)
    }
}

proc ::blackjack::arm_turn_timer {chan} {
    variable games
    variable turn_time
    cancel_turn_timer $chan
    if {![info exists games($chan,active_players)] || ![info exists games($chan,current)]} { return }
    set nick [lindex $games($chan,active_players) $games($chan,current)]
    if {$nick eq ""} { return }
    set games($chan,turntimer) [utimer $turn_time \
        [list ::blackjack::turn_timeout $chan $nick $games($chan,current)]]
}

proc ::blackjack::turn_timeout {chan nick idx} {
    variable games
    unset -nocomplain games($chan,turntimer)
    # Re-validate everything: the round may have ended, been stopped, or moved
    # on between this timer being armed and firing.
    if {![info exists games($chan,state)] || $games($chan,state) ne "playing"} { return }
    if {![info exists games($chan,current)] || $games($chan,current) != $idx} { return }
    if {![info exists games($chan,active_players)]} { return }
    if {[lindex $games($chan,active_players) $idx] ne $nick} { return }
    if {![dict exists $games($chan,hands) $nick]} { return }
    set val [hand_value [dict get $games($chan,hands) $nick]]
    putserv "PRIVMSG $chan :$nick took too long — standing automatically with [bold $val]."
    next_player $chan
}

proc ::blackjack::prompt_player {chan} {
    variable games

    if {$games($chan,current) >= [llength $games($chan,active_players)]} {
        dealer_play $chan
        return
    }

    set nick [lindex $games($chan,active_players) $games($chan,current)]
    set h    [dict get $games($chan,hands) $nick]
    set val  [hand_value $h]
    set bet  [dict get $games($chan,bets) $nick]

    set actions "!hit or !stand"
    # Double down available only on first two cards and if player has chips
    if {[llength $h] == 2 && [get_chips $nick] >= $bet} {
        set actions "!hit, !stand, or !double"
    }

    putserv "PRIVMSG $chan :[bold "$nick's turn"] — [format_hand $h] ([bold $val]) — $actions"
    arm_turn_timer $chan
}

proc ::blackjack::pub_hit {nick uhost hand chan arg} {
    variable games

    if {![info exists games($chan,state)] || $games($chan,state) ne "playing"} { return }
    if {![info exists games($chan,active_players)]} { return }

    set cur [lindex $games($chan,active_players) $games($chan,current)]
    if {$nick ne $cur} {
        # Answers anyone in the channel: throttled so it can't be farmed.
        if {[pub_throttle_ok $nick turn 5]} {
            putserv "PRIVMSG $chan :$nick: It's not your turn — waiting for [bold $cur]."
        }
        return
    }

    cancel_turn_timer $chan

    set h    [dict get $games($chan,hands) $nick]
    set card [draw_card $chan]
    lappend h $card
    dict set games($chan,hands) $nick $h

    set val [hand_value $h]
    putserv "PRIVMSG $chan :$nick draws [format_card $card] — [format_hand $h] ([bold $val])"

    if {$val > 21} {
        putserv "PRIVMSG $chan :[bold $nick] [color 04 BUSTS]!"
        next_player $chan
    } elseif {$val == 21} {
        putserv "PRIVMSG $chan :$nick hits 21!"
        next_player $chan
    } else {
        # Still their turn -- restart the clock rather than leaving them
        # with unlimited time after a single !hit.
        arm_turn_timer $chan
    }
}

proc ::blackjack::pub_stand {nick uhost hand chan arg} {
    variable games

    if {![info exists games($chan,state)] || $games($chan,state) ne "playing"} { return }
    if {![info exists games($chan,active_players)]} { return }

    set cur [lindex $games($chan,active_players) $games($chan,current)]
    if {$nick ne $cur} {
        # Answers anyone in the channel: throttled so it can't be farmed.
        if {[pub_throttle_ok $nick turn 5]} {
            putserv "PRIVMSG $chan :$nick: It's not your turn — waiting for [bold $cur]."
        }
        return
    }

    cancel_turn_timer $chan
    set val [hand_value [dict get $games($chan,hands) $nick]]
    putserv "PRIVMSG $chan :$nick stands with [bold $val]."
    next_player $chan
}

proc ::blackjack::pub_double {nick uhost hand chan arg} {
    variable games

    if {![info exists games($chan,state)] || $games($chan,state) ne "playing"} { return }
    if {![info exists games($chan,active_players)]} { return }

    set cur [lindex $games($chan,active_players) $games($chan,current)]
    if {$nick ne $cur} {
        # Answers anyone in the channel: throttled so it can't be farmed.
        if {[pub_throttle_ok $nick turn 5]} {
            putserv "PRIVMSG $chan :$nick: It's not your turn — waiting for [bold $cur]."
        }
        return
    }

    set h   [dict get $games($chan,hands) $nick]
    set bet [dict get $games($chan,bets) $nick]

    if {[llength $h] != 2} {
        putserv "PRIVMSG $chan :$nick: You can only double down on your first two cards."
        return
    }
    if {[get_chips $nick] < $bet} {
        putserv "PRIVMSG $chan :$nick: Not enough chips to double down!"
        return
    }

    cancel_turn_timer $chan

    # Deduct the extra bet and double the recorded bet
    add_chips $nick [expr {-$bet}]
    dict set games($chan,bets)    $nick [expr {$bet * 2}]
    dict set games($chan,doubled) $nick 1

    set card [draw_card $chan]
    lappend h $card
    dict set games($chan,hands) $nick $h

    set val [hand_value $h]
    putserv "PRIVMSG $chan :$nick [bold {DOUBLES DOWN}] (+$bet chips)! Draws [format_card $card] — [format_hand $h] ([bold $val])"

    if {$val > 21} {
        putserv "PRIVMSG $chan :[bold $nick] [color 04 BUSTS]!"
    }
    # After double you always stand regardless
    next_player $chan
}

proc ::blackjack::next_player {chan} {
    variable games
    cancel_turn_timer $chan
    incr games($chan,current)
    prompt_player $chan
}

# ---------------------------------------------------------------------------
# Dealer play and resolution
# ---------------------------------------------------------------------------

proc ::blackjack::dealer_play {chan} {
    variable games

    cancel_turn_timer $chan
    set games($chan,state) "dealer"
    putserv "PRIVMSG $chan :[bold {--- Dealer's turn ---}]"
    putserv "PRIVMSG $chan :Dealer reveals: [format_hand $games($chan,dealer)] ([bold [hand_value $games($chan,dealer)]])"

    # Check whether any non-busted non-BJ players remain to play against
    set any_active 0
    foreach nick $games($chan,players) {
        set h [dict get $games($chan,hands) $nick]
        if {[hand_value $h] <= 21 && ![is_blackjack $h]} {
            set any_active 1
            break
        }
    }

    if {$any_active} {
        while {[hand_value $games($chan,dealer)] < 17} {
            set card [draw_card $chan]
            lappend games($chan,dealer) $card
            set val [hand_value $games($chan,dealer)]
            putserv "PRIVMSG $chan :Dealer draws [format_card $card] — [format_hand $games($chan,dealer)] ([bold $val])"
        }
        set dv [hand_value $games($chan,dealer)]
        if {$dv > 21} {
            putserv "PRIVMSG $chan :Dealer [color 04 BUSTS]!"
        } else {
            putserv "PRIVMSG $chan :Dealer stands with [bold $dv]."
        }
    }

    resolve_game $chan
}

proc ::blackjack::resolve_game {chan} {
    variable games

    set dhand  $games($chan,dealer)
    set dval   [hand_value $dhand]
    set dbj    [is_blackjack $dhand]

    putserv "PRIVMSG $chan :[bold {--- Results ---}]"

    foreach nick $games($chan,players) {
        set h    [dict get $games($chan,hands) $nick]
        set val  [hand_value $h]
        set bet  [dict get $games($chan,bets) $nick]
        set pbj  [is_blackjack $h]

        if {$val > 21} {
            putserv "PRIVMSG $chan :$nick [color 04 busted] — loses [bold $bet] chip(s)."

        } elseif {$pbj && $dbj} {
            add_chips $nick $bet
            putserv "PRIVMSG $chan :$nick — [bold Push] (both Blackjack) — [bold $bet] chip(s) returned."

        } elseif {$pbj} {
            set win [expr {$bet + int($bet * 1.5)}]
            add_chips $nick $win
            putserv "PRIVMSG $chan :$nick — [color 08 BLACKJACK]! Wins [bold $win] chip(s) \[3:2\]."

        } elseif {$dbj} {
            putserv "PRIVMSG $chan :$nick loses to dealer Blackjack — loses [bold $bet] chip(s)."

        } elseif {$dval > 21} {
            set win [expr {$bet * 2}]
            add_chips $nick $win
            putserv "PRIVMSG $chan :$nick [color 03 WINS] (dealer bust) — wins [bold $bet] chip(s). Total: [bold [get_chips $nick]]"

        } elseif {$val > $dval} {
            set win [expr {$bet * 2}]
            add_chips $nick $win
            putserv "PRIVMSG $chan :$nick [color 03 WINS] ($val vs $dval) — wins [bold $bet] chip(s). Total: [bold [get_chips $nick]]"

        } elseif {$val == $dval} {
            add_chips $nick $bet
            putserv "PRIVMSG $chan :$nick — [bold Push] ($val vs $dval) — [bold $bet] chip(s) returned."

        } else {
            putserv "PRIVMSG $chan :$nick [color 04 loses] ($val vs $dval) — loses [bold $bet] chip(s). Total: [bold [get_chips $nick]]"
        }
    }

    next_round $chan
}

proc ::blackjack::next_round {chan} {
    variable games
    variable rejoin_time

    # Preserve the player list and their last bets for the next round
    set last_players $games($chan,players)
    set last_bets    $games($chan,bets)
    set starter      $games($chan,starter)
    # Carry any not-yet-processed quit/part markers across cleanup_game's
    # blanket per-channel-key wipe too, same reason as the above -- otherwise
    # a departure noted mid-hand is forgotten before start_game's filter
    # (which is what actually consumes it) ever runs.
    set departed {}
    if {[info exists games($chan,departed)]} { set departed $games($chan,departed) }

    # A doubled-down player's recorded bet is 2x what they staked at !join;
    # carrying that forward would silently auto-deduct the doubled amount
    # every subsequent round. Restore their original bet.
    if {[info exists games($chan,doubled)]} {
        dict for {n was} $games($chan,doubled) {
            if {$was && [dict exists $last_bets $n]} {
                dict set last_bets $n [expr {[dict get $last_bets $n] / 2}]
            }
        }
    }

    cleanup_game $chan

    # Carry forward players and bets into the new waiting state
    set games($chan,state)   "waiting"
    set games($chan,players) $last_players
    set games($chan,bets)    $last_bets
    set games($chan,starter) $starter
    set games($chan,idle)    0
    if {[llength $departed] > 0} { set games($chan,departed) $departed }

    putserv "PRIVMSG $chan :[bold "--- Next round starting in $rejoin_time seconds ---"] Type !join \[bet\] to join or change your bet. Type !bjstop to end."
    set games($chan,timer) [utimer $rejoin_time [list ::blackjack::start_game $chan]]
}

proc ::blackjack::cleanup_game {chan} {
    variable games
    # Cancel anything still pending BEFORE the ids are thrown away below --
    # otherwise a stopped/finished game leaves live utimer callbacks behind
    # with no handle left to cancel them.
    cancel_turn_timer $chan
    if {[info exists games($chan,timer)]} { catch {killutimer $games($chan,timer)} }

    # Literal prefix match, NOT a glob pattern. IRC channel names may contain
    # [ ] * ? and \ (RFC 2812 allows any octet but NUL/BEL/CR/LF/space/comma/
    # colon), and every one of those is a glob metacharacter. On a channel
    # like "#foo[bar]" the old [array names games "$chan,*"] compiled the
    # name into a character class, matched none of that channel's real keys,
    # and silently cleaned up nothing: the deck, hands, doubled-down flags,
    # active_players and the idle counter all survived into the next game,
    # and the entries accumulated for the life of the process.
    set prefix "$chan,"
    set plen [string length $prefix]
    foreach key [array names games] {
        if {[string equal -length $plen $prefix $key]} { unset -nocomplain games($key) }
    }
    set games($chan,state) "none"
}

# ---------------------------------------------------------------------------
# Presence tracking
#
# !hit/!stand/!double all gate on "it's the current player's turn" -- if that
# player quits, parts, or otherwise vanishes mid-hand, nothing else in the
# script ever advances past them except the turn timer (arm_turn_timer /
# turn_timeout), which does eventually stand for them. But a player who
# leaves during the "waiting" state (before cards are dealt) or who leaves
# and is never seen again would otherwise sit at the table forever in
# continuous mode -- silently re-dealt and re-charged a bet every round,
# occupying a seat, until they go broke.
#
# note_departure is deliberately conservative: players/hands/active_players/
# current are positionally load-bearing for whose turn it is, so this never
# mutates them mid-hand. A departure seen during "waiting" (no turn order
# exists yet) is removed immediately. A departure seen mid-hand ("playing"/
# "dealer") is only recorded in games($chan,departed) and is not acted on
# until start_game's between-rounds filter (the one safe checkpoint) picks
# it up.
# ---------------------------------------------------------------------------

proc ::blackjack::note_departure {chan_ nick} {
    variable games
    if {![info exists games($chan_,state)] || $games($chan_,state) eq "none"} { return }
    if {![info exists games($chan_,players)]} { return }
    set lnick [string tolower $nick]
    set idx -1
    set i 0
    foreach p $games($chan_,players) {
        if {[string equal -nocase $p $nick]} { set idx $i; break }
        incr i
    }
    if {$idx < 0} { return }

    if {$games($chan_,state) eq "waiting"} {
        # No turn order exists yet -- safe to remove immediately.
        set games($chan_,players) [lreplace $games($chan_,players) $idx $idx]
        if {[dict exists $games($chan_,bets) $nick]} {
            set games($chan_,bets) [dict remove $games($chan_,bets) $nick]
        }
        putserv "PRIVMSG $chan_ :$nick left -- removed from the next Blackjack round."
        return
    }

    # Mid-hand: defer. Track by lowercased nick since the player's own
    # capitalization may not survive a reconnect/rename.
    set dep {}
    if {[info exists games($chan_,departed)]} { set dep $games($chan_,departed) }
    if {[lsearch -exact $dep $lnick] < 0} {
        lappend dep $lnick
        set games($chan_,departed) $dep
    }
}

proc ::blackjack::evt_part {nick uhost hand chan_ args} {
    note_departure $chan_ $nick
}

# A kick is a departure too (it used to be missed).
proc ::blackjack::evt_kick {nick uhost hand chan_ target reason} {
    note_departure $chan_ $target
}

# A nick change leaves the seat under the OLD nick, which nobody holds any
# more: the turn timer stood for it every hand and it was re-dealt and
# re-charged every round in continuous mode, until that balance ran out.
# Treat it as a departure (same deferred handling as a part); the player can
# !join again under the new nick.
proc ::blackjack::evt_nick {nick uhost hand chan_ newnick} {
    if {[string equal -nocase $nick $newnick]} { return }
    note_departure $chan_ $nick
}

# Eggdrop invokes a "sign" bind once per channel the bot shares with the
# departing nick, passing that channel as the 4th argument -- same shape as
# "part" above. Still, sweep every channel with live game state for this
# nick rather than trusting only the passed channel: it's cheap, and it
# guards against this player having a stale seat on a channel the bot no
# longer shares with them (e.g. the bot parted that channel after they sat
# down) where eggdrop would never invoke this bind for it at all.
proc ::blackjack::evt_sign {nick uhost hand chan_ args} {
    variable games
    note_departure $chan_ $nick
    foreach key [array names games "*,players"] {
        set c [string range $key 0 end-8]
        if {$c ne $chan_} { note_departure $c $nick }
    }
}

# ---------------------------------------------------------------------------
# Utility commands
# ---------------------------------------------------------------------------

proc ::blackjack::pub_chips {nick uhost hand chan arg} {
    if {![channel_enabled $chan]} { return }
    if {![pub_throttle_ok $nick chips]} { return }
    # Only ever take a single whitespace-delimited token as the target, and look
    # it up read-only so a query can't create/persist junk chip records.
    set target [lindex [split [string trim $arg]] 0]
    # Strip control characters and cap length before echoing: an embedded \001
    # would turn the reply into a channel CTCP, and color/control codes or a
    # 400-char token would otherwise pass straight through the bot.
    set target [sanitize_name $target]
    if {$target eq ""} { set target $nick }
    set amount [peek_chips $target]
    putserv "PRIVMSG $chan :$target has [bold $amount] chip(s)."
}

proc ::blackjack::pub_bjtop {nick uhost hand chan arg} {
    variable chips
    if {![channel_enabled $chan]} { return }
    if {![pub_throttle_ok $nick bjtop]} { return }

    if {[array size chips] == 0} {
        putserv "PRIVMSG $chan :No chip data yet."
        return
    }

    # array get returns flat key/value pairs; rebuild as pairs
    set pairs {}
    foreach {n v} [array get chips] {
        lappend pairs [list $n $v]
    }
    set pairs [lsort -integer -decreasing -index 1 $pairs]

    set top [lrange $pairs 0 4]
    set out "[bold {Top chip counts:}] "
    set rank 1
    foreach pair $top {
        # Sanitize on the way out too: never trust that every key in the array
        # is already clean before splicing it into a channel line.
        append out "${rank}. [sanitize_name [lindex $pair 0]] ([lindex $pair 1])  "
        incr rank
    }
    putserv "PRIVMSG $chan :$out"
}

proc ::blackjack::pub_bjstop {nick uhost hand chan arg} {
    variable games

    if {![info exists games($chan,state)] || $games($chan,state) eq "none"} {
        putserv "PRIVMSG $chan :$nick: No game is running."
        return
    }

    # Only the starter, a channel op, or a bot master may stop the game
    set is_staff [expr {[isop $nick $chan] || [matchattr [finduser $nick!$uhost] n]}]
    if {$nick ne $games($chan,starter) && !$is_staff} {
        putserv "PRIVMSG $chan :$nick: Only the game starter or a channel op can stop the game."
        return
    }

    # Stopping a hand in progress refunds every deducted bet. Allow the *starter*
    # to do that only between hands (waiting state); mid-hand it would be a
    # risk-free "undo" — bail out of any hand they don't like after seeing the
    # cards and get their stake back. Ops/owners keep the emergency stop in
    # every state; the loop still ends on its own after the current round.
    if {!$is_staff && $games($chan,state) ne "waiting"} {
        putserv "PRIVMSG $chan :$nick: A hand is already in progress — only a channel op can stop it now. Use !bjstop between rounds to end the loop."
        return
    }

    # Cancel the join timer if still waiting
    if {[info exists games($chan,timer)]} {
        catch {killutimer $games($chan,timer)}
    }

    # Refund bets if chips were already deducted (playing or dealer state)
    if {$games($chan,state) ne "waiting"} {
        foreach player $games($chan,players) {
            set bet [dict get $games($chan,bets) $player]
            add_chips $player $bet
            putserv "PRIVMSG $chan :$player: $bet chip(s) refunded."
        }
    }

    cleanup_game $chan
    putserv "PRIVMSG $chan :[bold $nick] stopped the Blackjack game."
}

# "!bjhelp/!blackjackhelp [topic]" -- one proc, one switch, built directly
# into this script rather than a second help file, same shape as
# baseball.tcl's cmd_help/"!bb help [topic]": each topic is one summary
# printed straight to the channel, and a bare call prints the overview
# below it.
proc ::blackjack::cmd_help {chan {topic ""} {nick ""}} {
    variable default_bet
    variable min_bet
    variable max_bet
    variable starting_chips
    variable join_time
    variable rejoin_time
    variable turn_time
    set topic [string tolower [string trim $topic]]
    set lines {}
    switch -- $topic {
        start - bet - join {
            lappend lines "!blackjack \[bet\] (aliases: !bjstart, !bj) -- start a table with an optional bet (default $default_bet, min $min_bet, max $max_bet chips). Opens a $join_time-second join window."
            lappend lines "!join \[bet\] -- join the waiting table, or change your own bet before it deals (up to 7 seats)."
            lappend lines "Everyone starts with $starting_chips chips the first time they play; !chips shows any balance without creating one."
        }
        hit - stand - double - play {
            lappend lines "!hit -- draw a card on your turn. !stand -- hold your hand and pass the turn."
            lappend lines "!double -- double your bet, draw exactly one more card, then automatically stand. Only on your first two cards, and only if you can cover the extra bet."
            lappend lines "You have $turn_time seconds to act on your turn, or the table stands for you automatically and moves on."
            lappend lines "Blackjack (2-card 21) pays 3:2; a dealer bust or a higher hand pays even money; a tie is a push (bet returned)."
        }
        stop {
            lappend lines "!bjstop -- the game starter, a channel op, or the bot owner can stop the table."
            lappend lines "Between rounds (still waiting to deal), the starter can stop it too and everyone's stake is untouched."
            lappend lines "Mid-hand, only an op/owner can stop it -- doing so refunds every bet already deducted that round."
            lappend lines "Rounds also auto-stop if nobody joins for a few attempts in a row; !bjstart a fresh table any time."
        }
        chips - money {
            lappend lines "!chips \[nick\] -- show your own chip balance, or another player's (read-only, doesn't create a record for a name that's never played)."
            lappend lines "!bjtop -- top 5 chip balances across everyone who's played."
            lappend lines "Rounds restart automatically after each hand ($rejoin_time seconds to !join or change your bet) until !bjstop ends the loop."
        }
        channel - enable - disable - active {
            lappend lines "!blackjack enable|disable \[#channel|default|*\] -- channel op or bot master: turn Blackjack on/off. No target defaults to the current channel; \"default\" sets the fallback for channels with no override; \"*\" sets everything at once."
            lappend lines "!blackjack active \[#channel|default\] -- check whether Blackjack is on, and whether that's from an explicit override or the default."
            lappend lines "Disabling a channel stops new rounds from dealing at the next round boundary; a hand already in progress still finishes normally, and !bjstop still works everywhere."
        }
        default {
            lappend lines "\002Blackjack\002 -- !blackjack/!bj/!bjstart \[bet\] to open a table, !join \[bet\] to sit in."
            lappend lines "\002Your turn\002 -- !hit, !stand, !double. \002Between hands\002 -- !bjstop, !chips \[nick\], !bjtop."
            lappend lines "For details on any of these: !blackjackhelp \[start|hit|stop|chips|channel\]"
        }
    }
    foreach l $lines { reply $nick $chan $l }
}

proc ::blackjack::pub_bjhelp {nick uhost hand chan arg} {
    if {![channel_enabled $chan]} { return }
    if {![pub_throttle_ok $nick help 5]} { return }
    cmd_help $chan [string trim $arg] $nick
}

# On .restart/.die, refund the bets of any hand already dealt. Bets are
# deducted (and saved to the chip file) when the cards go out, and a restart
# or die throws the hand away -- so everyone at the table simply lost their
# stake. Same refund an op's mid-hand !bjstop gives.
proc ::blackjack::on_shutdown {type} {
    variable games
    foreach key [array names games "*,state"] {
        set chan [string range $key 0 end-6]
        if {$games($key) ni {playing dealer}} { continue }
        if {![info exists games($chan,players)] || ![info exists games($chan,bets)]} { continue }
        foreach player $games($chan,players) {
            if {[dict exists $games($chan,bets) $player]} {
                catch { add_chips $player [dict get $games($chan,bets) $player] }
            }
        }
        catch { putnow "PRIVMSG $chan :Blackjack interrupted by a bot $type -- every bet on the table has been refunded." }
    }
    return 0
}

# ---------------------------------------------------------------------------
# Bindings
# ---------------------------------------------------------------------------

# Unbind before bind: every mask/proc pair here is a fixed literal, so this
# removes exactly the previous copy on a .rehash. (The old pub "!join" bind
# is also removed -- it moved to pubm, see pubm_join.)
catch { unbind pub - !join ::blackjack::pub_join }
foreach {btype bflags bmask bproc} {
    pub - !blackjack ::blackjack::pub_blackjack
    pub - !bjstart   ::blackjack::pub_blackjack
    pub - !bj        ::blackjack::pub_blackjack
    pubm - "% !join*" ::blackjack::pubm_join
    pub - !hit       ::blackjack::pub_hit
    pub - !stand     ::blackjack::pub_stand
    pub - !double    ::blackjack::pub_double
    pub - !bjstop    ::blackjack::pub_bjstop
    pub - !chips     ::blackjack::pub_chips
    pub - !bjtop     ::blackjack::pub_bjtop
    pub - !bjhelp    ::blackjack::pub_bjhelp
    part -  *        ::blackjack::evt_part
    sign -  *        ::blackjack::evt_sign
    kick -  *        ::blackjack::evt_kick
    nick -  *        ::blackjack::evt_nick
    evnt -  prerestart ::blackjack::on_shutdown
    evnt -  die      ::blackjack::on_shutdown
} {
    catch { unbind $btype $bflags $bmask $bproc }
    bind $btype $bflags $bmask $bproc
}

# "!blackjackhelp" is a separate, catch-wrapped bind (same pattern as
# baseball.tcl's/battleship.tcl's help trigger) so a malformed helptrigger
# can't abort the rest of this file mid-source -- !bjhelp above is bound
# unconditionally and keeps working either way.
if {[string trim $::blackjack::helptrigger] eq ""} {
    putlog "blackjack.tcl: empty helptrigger; forcing !blackjackhelp."
    set ::blackjack::helptrigger "!blackjackhelp"
}
if {[catch {bind pub - $::blackjack::helptrigger ::blackjack::pub_bjhelp} err]} {
    putlog "blackjack.tcl: failed to bind $::blackjack::helptrigger: $err"
} else {
    set ::blackjack::bound_helptrigger $::blackjack::helptrigger
}

# ---------------------------------------------------------------------------
# Init
# ---------------------------------------------------------------------------

# Loaded once per interpreter: on a .rehash the in-memory balances and
# switches are already the newest copy, and re-reading the files would roll
# back any change whose save had failed (disk full, permissions).
if {![info exists ::blackjack::files_loaded]} {
    ::blackjack::load_chips
    ::blackjack::load_chanstate
    set ::blackjack::files_loaded 1
}
putlog "blackjack.tcl loaded — !bjstart !bj !join !hit !stand !double !bjstop !chips !bjtop !bjhelp !blackjackhelp (default=[expr {$::blackjack::enabled_default ? {on} : {off}}], chan-overrides=[array size ::blackjack::enabled_bychan])"
