# Copyright (C) 2026 Eggdrop Scripts Project
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

# ============================================================================
# poker.tcl - Eggdrop IRC Texas Hold'em poker
#
# Play-money Texas Hold'em with:
#   * turn order and betting-round tracking
#   * blinds, calls, checks, bets, raises and all-ins
#   * minimum-raise enforcement
#   * flop/turn/river board progression
#   * real showdown hand evaluation and side-pot payout
#   * per-channel table state and persistent player chips
#   * +o authorization for start/stop/blind changes
#   * abandoned-table timeout
#   * safe re-source/rehash handling
#
# Commands:
#   !poker start [smallblind] [bigblind]
#   !poker join | deal | hand | cards
#   !poker fold | check | call | bet <amount> | raise <amount>
#   !poker allin | pot | status | leave | stop
#   !pokerhelp
#
# Chips are play money. Persistent data is stored beside this script unless
# poker_data_file is changed below.
#
# By default !poker/!pokerhelp work in every channel the bot is on. Set
# ::poker::channels_cfg to a list of one or more #channel/&channel names to
# restrict it (e.g. {#yourchannel} or {#yourchannel #cardroom}); an empty list
# means every channel, same as the default.
# ============================================================================

# saved data lives in <eggdrop>/data, see datadir.tcl
source [file join [file dirname [file normalize [info script]]] datadir.tcl]
namespace eval ::poker {
    variable games
    if {![array exists games]} { array set games {} }

    variable trigger "!poker"

    # Which channel(s) !poker/!pokerhelp work in. A Tcl list of one or more
    # channel names, e.g. {#yourchannel} or {#yourchannel #cardroom}; an EMPTY
    # list (the default) means every channel the bot is on -- games() is
    # already keyed per-channel, so this is purely a listen filter, not a
    # single-shared-game lock the way it would be for a one-table-at-a-time
    # game.
    variable channels_cfg {}
    set _bad_chan 0
    foreach _c $channels_cfg {
        if {[string trim $_c] eq "" || ![string match {[#&]*} $_c]} { set _bad_chan 1 }
    }
    if {$_bad_chan} {
        putlog "poker: channels_cfg must be a list of #channel/&channel names (or an empty list for every channel); ignoring it and allowing every channel."
        set channels_cfg {}
    }
    unset -nocomplain _bad_chan _c

    variable table_timeout 3600
    variable default_sb 10
    variable default_bb 20
    variable max_players 8
    variable starting_chips 1000
    variable max_blind 100000000
    variable data_file [file join [::datadir::dir poker scripts/poker_chips.db*] poker_chips.db]
    # Seconds a player has to act before they auto-check (or fold if facing a bet).
    variable turn_secs 90
    # Per-host cooldowns for the replies anyone can trigger (help, status/pot).
    variable help_cooldown 30
    variable status_cooldown 10
    variable last_reply
    if {![array exists last_reply]} { array set last_reply {} }

    # ---------------------------- basic utilities ---------------------------

    proc clean {s} {
        regsub -all {[\r\n\001]} $s "" s
        return [string range $s 0 400]
    }

    proc msg {chan text} {
        putserv "PRIVMSG [clean $chan] :[clean $text]"
    }

    # True if $chan is one of the configured channels (or channels_cfg is
    # empty, meaning every channel is allowed). Case-insensitive.
    proc channel_allowed {chan} {
        variable channels_cfg
        if {![llength $channels_cfg]} { return 1 }
        set c [string tolower $chan]
        foreach allowed $channels_cfg {
            if {[string tolower $allowed] eq $c} { return 1 }
        }
        return 0
    }

    # Private replies go through the help queue so they can't starve
    # game output or flood the bot off the server.
    proc notice {nick text} {
        puthelp "NOTICE [clean $nick] :[clean $text]"
    }

    # 1 if $key may get another reply of this kind, else 0 (and stamps it).
    proc cooldown_ok {key secs} {
        variable last_reply
        set now [clock seconds]
        if {[array size last_reply] > 256} {
            foreach k [array names last_reply] {
                if {$now - $last_reply($k) > 60} { unset last_reply($k) }
            }
            if {[array size last_reply] > 256} { array unset last_reply }
        }
        if {[info exists last_reply($key)] && $now - $last_reply($key) < $secs} { return 0 }
        set last_reply($key) $now
        return 1
    }

    # Table administration: global or channel +o (or +m/+n). $hand is the
    # handle the pub bind passes in.
    proc is_admin {hand chan} {
        if {[catch {matchattr $hand mno|mno $chan} ok]} { return 0 }
        return [expr {$ok ? 1 : 0}]
    }

    proc canon {nick} {
        return [string tolower [string trim $nick]]
    }

    proc valid_amount {value {allow_zero 0}} {
        if {![string is integer -strict $value]} { return 0 }
        if {$allow_zero} {
            return [expr {$value >= 0 && $value <= 1000000000}]
        }
        return [expr {$value > 0 && $value <= 1000000000}]
    }

    # $count random 32-bit values from /dev/urandom in one read, falling
    # back to Tcl's rand() if it can't be opened.
    proc random_words {count} {
        set out {}
        if {![catch {open /dev/urandom r} fd]} {
            fconfigure $fd -translation binary
            set raw ""
            catch {set raw [read $fd [expr {4 * $count}]]}
            catch {close $fd}
            if {[string length $raw] == 4 * $count} { binary scan $raw Iu* out }
        }
        if {[llength $out] != $count} {
            set out {}
            for {set i 0} {$i < $count} {incr i} { lappend out [expr {int(rand() * 4294967296)}] }
        }
        return $out
    }

    proc deck {} {
        set d {}
        foreach s {S H D C} {
            foreach r {2 3 4 5 6 7 8 9 T J Q K A} {
                lappend d "$r$s"
            }
        }
        set rnd [random_words [llength $d]]
        for {set i [expr {[llength $d]-1}]} {$i > 0} {incr i -1} {
            set j [expr {[lindex $rnd $i] % ($i+1)}]
            set t [lindex $d $i]
            lset d $i [lindex $d $j]
            lset d $j $t
        }
        return $d
    }

    proc card {c} {
        set r [string index $c 0]
        set s [string index $c 1]
        array set sy {S "\u2660" H "\u2665" D "\u2666" C "\u2663"}
        if {$r eq "T"} { set r 10 }
        return "$r$sy($s)"
    }

    proc cards {hand} {
        set out {}
        foreach c $hand { lappend out "\[[card $c]\]" }
        return [join $out " "]
    }

    proc ensure {chan} {
        variable games
        variable default_sb
        variable default_bb
        if {![info exists games($chan)]} {
            set games($chan) [dict create \
                state lobby players {} names {} chips {} hand {} folded {} allin {} \
                roundbets {} totalbets {} acted {} deck {} board {} \
                dealer 0 current 0 sb $default_sb bb $default_bb \
                currentbet 0 minraise $default_bb phase lobby pot 0 \
                foldorder {} foldseq 0 ttimer "" actseq 0 \
                last_activity [clock seconds] timer ""]
        }
        return $games($chan)
    }

    proc save_game {chan g} {
        variable games
        dict set g last_activity [clock seconds]
        set games($chan) $g
        persist
        arm_timeout $chan
        arm_turn $chan
    }

    proc cancel_timer {g {key timer}} {
        if {[dict exists $g $key]} {
            set t [dict get $g $key]
            if {$t ne ""} { catch {killutimer $t} }
        }
        return [dict replace $g $key ""]
    }

    # An empty table times out too, or a table opened and never joined
    # would sit in games() forever.
    proc arm_timeout {chan} {
        variable games
        variable table_timeout
        if {![info exists games($chan)]} { return }
        set g $games($chan)
        set g [cancel_timer $g]
        set id [utimer $table_timeout [list ::poker::timeout $chan]]
        dict set g timer $id
        set games($chan) $g
    }

    # Action timer for whoever is on turn; restarted after every action.
    proc arm_turn {chan} {
        variable games
        variable turn_secs
        if {![info exists games($chan)]} { return }
        set g [cancel_timer $games($chan) ttimer]
        if {[dict get $g state] eq "playing" && [dict get $g current] >= 0} {
            dict incr g actseq
            dict set g ttimer [utimer $turn_secs [list ::poker::turn_timeout $chan [dict get $g actseq]]]
        }
        set games($chan) $g
    }

    # The player on turn didn't act: check if they can, otherwise fold.
    proc turn_timeout {chan seq} {
        variable games
        if {![info exists games($chan)]} { return }
        set g $games($chan)
        dict set g ttimer ""
        set games($chan) $g
        if {[dict get $g state] ne "playing" || [dict get $g actseq] != $seq} { return }
        set cur [dict get $g current]
        if {$cur < 0} { return }
        set p [lindex [dict get $g players] $cur]
        set tocall [expr {[dict get $g currentbet] - [dict get $g roundbets $p]}]
        set act [expr {$tocall > 0 ? "fold" : "check"}]
        msg $chan "[pname $g $p] took too long and auto-${act}s."
        pub [pname $g $p] "" * $chan $act
    }

    proc timeout {chan} {
        variable games
        variable saved_chips
        variable table_timeout
        if {![info exists games($chan)]} { return }
        set g $games($chan)
        if {[clock seconds] - [dict get $g last_activity] < $table_timeout - 10} {
            arm_timeout $chan
            return
        }
        if {[dict get $g state] eq "playing"} {
            # Do not silently redistribute a live pot. Fold everyone and
            # return committed chips to each player's persistent balance.
            foreach p [dict get $g players] {
                if {[dict exists $g totalbets $p]} {
                    set g [dincr g chips $p [dict get $g totalbets $p]]
                }
            }
        }
        # BUG FIX (severe, data loss): every other path that tears a table
        # down -- !poker leave, !poker stop -- copies each seated player's
        # current chip balance into saved_chips before the table (and its
        # live chips dict) disappears; persist only ever writes from
        # saved_chips plus whatever tables are still in games(). This path
        # used to skip that copy: it refunded any live bet into $g's
        # in-memory chips dict above, then threw that dict away with `unset
        # games($chan)` and called persist immediately after. With the table
        # already gone from games() and never copied to saved_chips, every
        # player at an idle-timed-out table silently lost their whole
        # session's winnings/losses on the very next persist -- reverting to
        # whatever they had saved before this table (or the 1000-chip
        # default if they'd never left a table cleanly before).
        load_persistence
        foreach p [dict get $g players] {
            if {[dict exists $g chips $p]} { dict set saved_chips $p [dict get $g chips $p] }
        }
        set g [cancel_timer $g]
        set g [cancel_timer $g ttimer]
        unset games($chan)
        persist
        msg $chan "Poker table timed out after inactivity and was closed."
    }

    # ------------------------------ persistence -----------------------------

    # BUG FIX (severe, data loss): this used to open the live data_file
    # directly with TRUNC and write straight into it. persist runs after
    # EVERY table action (every join/bet/fold/leave goes through save_game
    # -> persist), so that truncate-then-write window was hit constantly.
    # A bot crash, kill, or disk-full error between the open/truncate and
    # the completed write left poker_chips.db empty or partially written --
    # permanently destroying every player's chip balance, not just the
    # current hand's. Fixed the same way orpg::save/Mono::save already do
    # it: write the new content to a temp file first and only replace the
    # real data file with an atomic rename once that write is confirmed
    # good, so a failure at any point leaves the last-known-good file
    # untouched instead of a corrupted/truncated one.
    proc persist {} {
        variable games
        variable data_file

        set data [dict create version 2 chips {}]

        # saved_chips is the durable bankroll cache. During a live hand,
        # persist the bankroll before the hand (available chips + committed
        # chips) so a hard restart cannot destroy the pot.
        if {[info exists ::poker::saved_chips]} {
            dict for {p amount} $::poker::saved_chips {
                if {[valid_amount $amount 1]} {
                    dict set data chips $p $amount
                }
            }
        }

        foreach chan [array names games] {
            set g $games($chan)
            if {![dict exists $g chips]} { continue }
            foreach p [dict get $g players] {
                if {![dict exists $g chips $p]} { continue }
                set amount [dict get $g chips $p]
                if {[dict get $g state] eq "playing" && [dict exists $g totalbets $p]} {
                    set amount [expr {$amount + [dict get $g totalbets $p]}]
                }
                if {[valid_amount $amount 1]} {
                    dict set data chips $p $amount
                }
            }
        }

        set tmp ""
        if {[catch {::datadir::temp $data_file tmp} f]} { return 0 }
        catch {fconfigure $f -translation lf -encoding utf-8}
        set ok 1
        if {[catch {puts $f $data} err]} { set ok 0 }
        if {[catch {flush $f} err]} { set ok 0 }
        if {[catch {close $f}]} {set ok 0}
        if {!$ok} {
            catch {file delete -- $tmp}
            return 0
        }
        catch {file attributes $tmp -permissions 0600}
        if {[catch {::datadir::commit $tmp $data_file} err]} {
            catch {file delete -- $tmp}
            return 0
        }
        return 1
    }

    proc load_persistence {} {
        variable data_file
        variable saved_chips
        if {[info exists saved_chips]} { return }
        set saved_chips {}
        if {[catch {::datadir::reader $data_file} f]} { return }
        set raw ""
        catch {set raw [read $f]}
        catch {close $f}
        # A file that exists but can't be read back is moved aside, otherwise
        # the next persist would replace everyone's balances with this
        # session's tables only.
        if {[catch {set d $raw; dict size $d}] ||
            ![dict exists $d version] || [dict get $d version] != 2} {
            if {[string trim $raw] ne ""} {
                set bad "$data_file.bad-[clock seconds]"
                catch {file rename -force $data_file $bad}
                putlog "poker: $data_file is unreadable; moved it to $bad and starting from empty balances."
            }
            return
        }
        if {[dict exists $d chips]} {
            dict for {p amount} [dict get $d chips] {
                if {[valid_amount $amount 1]} { dict set saved_chips $p $amount }
            }
        }
    }

    proc balance_for {nick} {
        variable saved_chips
        variable starting_chips
        load_persistence
        if {[dict exists $saved_chips $nick]} {
            return [dict get $saved_chips $nick]
        }
        return $starting_chips
    }

    # ------------------------------ player state ----------------------------

    proc playerindex {g nick} {
        return [lsearch -exact [dict get $g players] [canon $nick]]
    }

    proc seated {g nick} {
        return [expr {[playerindex $g $nick] >= 0}]
    }

    proc find_player_table {nick {exclude ""}} {
        variable games
        set key [canon $nick]
        foreach chan [array names games] {
            if {$exclude ne "" && $chan eq $exclude} { continue }
            if {[seated $games($chan) $key]} { return $chan }
        }
        return ""
    }

    proc pname {g p} {
        if {[dict exists $g names $p]} { return [dict get $g names $p] }
        return $p
    }

    proc active {g} {
        set out {}
        foreach p [dict get $g players] {
            if {![dict exists $g folded $p] || ![dict get $g folded $p]} {
                lappend out $p
            }
        }
        return $out
    }

    proc actionable {g} {
        set out {}
        foreach p [active $g] {
            if {![dict exists $g allin $p] || ![dict get $g allin $p]} {
                lappend out $p
            }
        }
        return $out
    }

    proc next_actionable {g from} {
        set players [dict get $g players]
        set n [llength $players]
        if {$n == 0} { return -1 }
        for {set step 1} {$step <= $n} {incr step} {
            set ix [expr {($from + $step) % $n}]
            set p [lindex $players $ix]
            if {[lsearch -exact [active $g] $p] >= 0 &&
                (![dict exists $g allin $p] || ![dict get $g allin $p])} {
                return $ix
            }
        }
        return -1
    }

    proc first_postflop {g} {
        set players [dict get $g players]
        set n [llength $players]
        set dealer [dict get $g dealer]
        for {set step 1} {$step <= $n} {incr step} {
            set ix [expr {($dealer + $step) % $n}]
            set p [lindex $players $ix]
            if {[lsearch -exact [active $g] $p] >= 0 &&
                (![dict exists $g allin $p] || ![dict get $g allin $p])} {
                return $ix
            }
        }
        return -1
    }

    proc dincr {gVar dictkey item delta} {
        upvar 1 $gVar g
        if {![dict exists $g $dictkey $item]} { dict set g $dictkey $item 0 }
        set v [expr {[dict get $g $dictkey $item] + $delta}]
        dict set g $dictkey $item $v
        return $g
    }

    proc pay {g p amount} {
        if {$amount <= 0} { return $g }
        set g [dincr g chips $p [expr {-$amount}]]
        set g [dincr g roundbets $p $amount]
        set g [dincr g totalbets $p $amount]
        dict incr g pot $amount
        return $g
    }

    # ------------------------------ hand engine -----------------------------

    proc deal_private {g} {
        set d [dict get $g deck]
        foreach p [dict get $g players] {
            dict set g folded $p 0
            dict set g allin $p 0
            dict set g roundbets $p 0
            dict set g totalbets $p 0
            dict set g acted $p 0
            if {[dict get $g chips $p] <= 0} {
                dict set g folded $p 1
            }
        }
        # Two rounds of cards, matching Hold'em dealing.
        foreach round {0 1} {
            foreach p [dict get $g players] {
                if {[dict get $g folded $p]} { continue }
                set h {}
                if {[dict exists $g hand $p]} { set h [dict get $g hand $p] }
                lappend h [lindex $d 0]
                dict set g hand $p $h
                set d [lrange $d 1 end]
            }
        }
        dict set g deck $d
        return $g
    }

    proc post_blinds {g} {
        set players [dict get $g players]
        set n [llength $players]
        set dealer [dict get $g dealer]
        if {$n == 2} {
            set sbix $dealer
            set bbix [expr {($dealer + 1) % $n}]
        } else {
            set sbix [expr {($dealer + 1) % $n}]
            set bbix [expr {($dealer + 2) % $n}]
        }
        set sbp [lindex $players $sbix]
        set bbp [lindex $players $bbix]
        set sb [expr {min([dict get $g sb], [dict get $g chips $sbp])}]
        set bb [expr {min([dict get $g bb], [dict get $g chips $bbp])}]
        set g [pay $g $sbp $sb]
        set g [pay $g $bbp $bb]
        if {[dict get $g chips $sbp] == 0} { dict set g allin $sbp 1 }
        if {[dict get $g chips $bbp] == 0} { dict set g allin $bbp 1 }
        dict set g currentbet [expr {max($sb,$bb)}]
        dict set g minraise [dict get $g bb]
        dict set g phase preflop
        # First to act preflop is the seat after the big blind (heads-up
        # that is the dealer/small blind), not the big blind itself.
        dict set g current [next_actionable $g $bbix]
        return $g
    }

    # No more betting is possible: nobody can act, or the one player who
    # can has already matched the bet.
    proc betting_over {g} {
        set act [actionable $g]
        if {[llength $act] == 0} { return 1 }
        if {[llength $act] == 1} {
            set p [lindex $act 0]
            return [expr {[dict get $g roundbets $p] >= [dict get $g currentbet]}]
        }
        return 0
    }

    proc burn {g} {
        set d [dict get $g deck]
        if {[llength $d] > 0} { set d [lrange $d 1 end] }
        dict set g deck $d
        return $g
    }

    proc advance_board {g} {
        set phase [dict get $g phase]
        if {$phase eq "preflop"} {
            set g [burn $g]
            set d [dict get $g deck]
            dict set g board [concat [dict get $g board] [lrange $d 0 2]]
            dict set g deck [lrange $d 3 end]
            dict set g phase flop
        } elseif {$phase eq "flop"} {
            set g [burn $g]
            set d [dict get $g deck]
            dict lappend g board [lindex $d 0]
            dict set g deck [lrange $d 1 end]
            dict set g phase turn
        } elseif {$phase eq "turn"} {
            set g [burn $g]
            set d [dict get $g deck]
            dict lappend g board [lindex $d 0]
            dict set g deck [lrange $d 1 end]
            dict set g phase river
        } elseif {$phase eq "river"} {
            dict set g phase showdown
        }
        return $g
    }

    proc reset_round {g} {
        foreach p [dict get $g players] {
            dict set g roundbets $p 0
            dict set g acted $p 0
        }
        dict set g currentbet 0
        dict set g minraise [dict get $g bb]
        set ix [first_postflop $g]
        dict set g current $ix
        return $g
    }

    proc round_complete {g} {
        set act [actionable $g]
        # BUG FIX (severe, betting rule violation): this used to short-circuit
        # "complete" whenever <=1 actionable players remained, not ==0. That's
        # right when NOBODY can act any more (everyone left is folded or
        # all-in) -- but wrong whenever exactly one player besides an all-in
        # bettor is still actionable: e.g. heads-up, A bets, B raises all-in.
        # actionable(g) then excludes B (all-in), leaving only A -- length 1 --
        # so the old check declared the round complete and rushed straight to
        # the next street/showdown WITHOUT ever letting A respond to B's
        # raise. A player could be dragged into a shove they never got a
        # chance to call or fold. Only an empty actionable list (nobody left
        # who COULD act) may skip the per-player match/acted check below;
        # a single remaining actionable player still has to clear it exactly
        # like any other, which correctly requires them to have both matched
        # the current bet and acted this round.
        if {[llength $act] == 0} { return 1 }
        set target [dict get $g currentbet]
        foreach p $act {
            if {[dict get $g roundbets $p] != $target} { return 0 }
            if {![dict get $g acted $p]} { return 0 }
        }
        return 1
    }

    proc only_one_active {g} {
        set a [active $g]
        return [expr {[llength $a] == 1}]
    }

    proc advance_after_action {g} {
        if {[only_one_active $g]} {
            return [award_uncontested $g]
        }
        if {[round_complete $g]} {
            if {[dict get $g phase] eq "river"} {
                dict set g phase showdown
                return [showdown $g]
            }
            set g [advance_board $g]
            if {[dict get $g phase] eq "showdown"} {
                return [showdown $g]
            }
            set g [reset_round $g]
            if {[dict get $g current] < 0 || [betting_over $g]} {
                return [showdown $g]
            }
            return $g
        }
        set cur [dict get $g current]
        set nxt [next_actionable $g $cur]
        dict set g current $nxt
        if {$nxt < 0} { return [showdown $g] }
        return $g
    }

    # Everyone else folded. The winner takes only the layers of the pot they
    # contributed to; chips above their stake (e.g. a short all-in) go to
    # whoever stayed in that side pot longest.
    proc award_uncontested {g} {
        set a [active $g]
        if {[llength $a] != 1} { return $g }
        set winner [lindex $a 0]
        lassign [split_pots $g $a [dict create $winner {0}]] g messages
        msg [dict get $g chan] "[pname $g $winner] wins uncontested. [join $messages { | }]."
        dict set g pot 0
        return [finish_hand $g]
    }

    # ----------------------------- hand ranking -----------------------------

    proc rank_value {r} {
        array set rv {2 2 3 3 4 4 5 5 6 6 7 7 8 8 9 9 T 10 J 11 Q 12 K 13 A 14}
        return $rv($r)
    }

    proc five_rank {cs} {
        set vals {}
        set suits {}
        foreach c $cs {
            lappend vals [rank_value [string index $c 0]]
            lappend suits [string index $c 1]
        }
        set counts {}
        foreach v $vals { dict incr counts $v }
        set flush 1
        set s0 [lindex $suits 0]
        foreach s $suits { if {$s ne $s0} { set flush 0; break } }

        set uniq [lsort -integer -unique $vals]
        set straight 0
        set high 0
        if {[llength $uniq] == 5} {
            set high [lindex [lsort -integer $uniq] end]
            if {[lindex $uniq 0] == 2 && [lindex $uniq 1] == 3 &&
                [lindex $uniq 2] == 4 && [lindex $uniq 3] == 5 &&
                [lindex $uniq 4] == 14} {
                set straight 1
                set high 5
            } elseif {$high - [lindex $uniq 0] == 4} {
                set straight 1
            }
        }

        set groups {}
        dict for {v c} $counts { lappend groups [list $c $v] }
        set groups [lsort -command ::poker::cmp_group $groups]
        if {$straight && $flush} { return [list 8 $high] }
        if {[lindex [lindex $groups 0] 0] == 4} {
            set four [lindex [lindex $groups 0] 1]
            set kick [lindex [lindex $groups 1] 1]
            return [list 7 $four $kick]
        }
        if {[lindex [lindex $groups 0] 0] == 3 &&
            [lindex [lindex $groups 1] 0] == 2} {
            return [list 6 [lindex [lindex $groups 0] 1] [lindex [lindex $groups 1] 1]]
        }
        if {$flush} { return [linsert [lsort -integer -decreasing $vals] 0 5] }
        if {$straight} { return [list 4 $high] }
        if {[lindex [lindex $groups 0] 0] == 3} {
            set out [list 3 [lindex [lindex $groups 0] 1]]
            foreach v [lsort -integer -decreasing $vals] {
                if {$v != [lindex [lindex $groups 0] 1]} { lappend out $v }
            }
            return $out
        }
        if {[lindex [lindex $groups 0] 0] == 2 &&
            [lindex [lindex $groups 1] 0] == 2} {
            set p1 [lindex [lindex $groups 0] 1]
            set p2 [lindex [lindex $groups 1] 1]
            set k [lindex [lindex $groups 2] 1]
            return [list 2 [expr {max($p1,$p2)}] [expr {min($p1,$p2)}] $k]
        }
        if {[lindex [lindex $groups 0] 0] == 2} {
            set pair [lindex [lindex $groups 0] 1]
            set out [list 1 $pair]
            foreach v [lsort -integer -decreasing $vals] {
                if {$v != $pair} { lappend out $v }
            }
            return $out
        }
        return [linsert [lsort -integer -decreasing $vals] 0 0]
    }

    proc cmp_group {a b} {
        set ca [lindex $a 0]; set cb [lindex $b 0]
        if {$ca != $cb} { return [expr {$cb - $ca}] }
        return [expr {[lindex $b 1] - [lindex $a 1]}]
    }

    proc rank7 {cs} {
        set best {}
        for {set a 0} {$a < 3} {incr a} {
            for {set b [expr {$a+1}]} {$b < 4} {incr b} {
                for {set c [expr {$b+1}]} {$c < 5} {incr c} {
                    for {set d [expr {$c+1}]} {$d < 6} {incr d} {
                        for {set e [expr {$d+1}]} {$e < 7} {incr e} {
                            set r [five_rank [list [lindex $cs $a] [lindex $cs $b] [lindex $cs $c] [lindex $cs $d] [lindex $cs $e]]]
                            if {$best eq "" || [compare_rank $r $best] > 0} { set best $r }
                        }
                    }
                }
            }
        }
        return $best
    }

    proc compare_rank {a b} {
        set n [expr {max([llength $a],[llength $b])}]
        for {set i 0} {$i < $n} {incr i} {
            set av [expr {$i < [llength $a] ? [lindex $a $i] : 0}]
            set bv [expr {$i < [llength $b] ? [lindex $b $i] : 0}]
            if {$av > $bv} { return 1 }
            if {$av < $bv} { return -1 }
        }
        return 0
    }

    proc rank_name {r} {
        array set names {
            8 "Straight Flush" 7 "Four of a Kind" 6 "Full House"
            5 Flush 4 Straight 3 "Three of a Kind" 2 "Two Pair"
            1 Pair 0 "High Card"
        }
        return $names([lindex $r 0])
    }

    # ------------------------------- payouts --------------------------------

    proc showdown {g} {
        set board [dict get $g board]
        # A short all-in situation can reach showdown before all streets are
        # betting-complete. Deal remaining board cards before ranking.
        while {[llength $board] < 5} {
            set phase [dict get $g phase]
            if {$phase eq "showdown"} {
                if {[llength [dict get $g deck]] > 0} { set g [burn $g] }
                set d [dict get $g deck]
                if {[llength $d] == 0} { break }
                dict lappend g board [lindex $d 0]
                dict set g deck [lrange $d 1 end]
                set board [dict get $g board]
            } else {
                set g [advance_board $g]
                set board [dict get $g board]
            }
        }

        set contenders [active $g]
        set ranks {}
        foreach p $contenders {
            set r [rank7 [concat [dict get $g hand $p] $board]]
            dict set ranks $p $r
        }

        lassign [split_pots $g $contenders $ranks] g messages

        dict set g pot 0
        dict set g phase showdown
        if {[llength $messages] == 0} {
            msg [dict get $g chan] "Showdown complete, but there was no contestable pot."
        } else {
            msg [dict get $g chan] "Showdown: [join $messages { | }]."
            foreach p $contenders {
                msg [dict get $g chan] "[pname $g $p]: [rank_name [dict get $ranks $p]] [cards [dict get $g hand $p]]."
            }
        }
        return [finish_hand $g]
    }

    # Pay out the pot in layers by total contribution. Each layer goes to the
    # best hand among its contributors still in the hand; a layer whose
    # contributors all folded goes to the one who folded last. Returns
    # {g messages}. No chips are created or destroyed.
    proc split_pots {g contenders ranks} {
        set levels {}
        foreach p [dict get $g players] {
            if {[dict exists $g totalbets $p]} {
                set x [dict get $g totalbets $p]
                if {$x > 0 && [lsearch -exact $levels $x] < 0} { lappend levels $x }
            }
        }
        set levels [lsort -integer $levels]
        set prev 0
        set messages {}
        foreach level $levels {
            set layer [expr {$level - $prev}]
            if {$layer <= 0} { set prev $level; continue }
            set contributors {}
            foreach p [dict get $g players] {
                if {[dict get $g totalbets $p] >= $level} { lappend contributors $p }
            }
            set pot [expr {$layer * [llength $contributors]}]
            set eligible {}
            foreach p $contributors {
                if {[lsearch -exact $contenders $p] >= 0} { lappend eligible $p }
            }
            if {$pot > 0 && [llength $eligible] > 0} {
                set best [lindex $eligible 0]
                set winners [list $best]
                foreach p [lrange $eligible 1 end] {
                    set cmp [compare_rank [dict get $ranks $p] [dict get $ranks $best]]
                    if {$cmp > 0} {
                        set best $p
                        set winners [list $p]
                    } elseif {$cmp == 0} {
                        lappend winners $p
                    }
                }
                set each [expr {$pot / [llength $winners]}]
                set rem [expr {$pot % [llength $winners]}]
                foreach w $winners {
                    set g [dincr g chips $w $each]
                    if {$rem > 0} {
                        set g [dincr g chips $w 1]
                        incr rem -1
                    }
                }
                set wn {}
                foreach w $winners { lappend wn [pname $g $w] }
                lappend messages "$pot-chip pot: [join $wn {, }]"
            } elseif {$pot > 0} {
                set last ""; set lastseq -1
                foreach p $contributors {
                    if {[dict exists $g foldorder $p] && [dict get $g foldorder $p] > $lastseq} {
                        set lastseq [dict get $g foldorder $p]; set last $p
                    }
                }
                if {$last eq ""} { set last [lindex $contributors 0] }
                set g [dincr g chips $last $pot]
                lappend messages "$pot chips back to [pname $g $last]"
            }
            set prev $level
        }
        return [list $g $messages]
    }

    proc finish_hand {g} {
        # Preserve players, balances and the table timer (dropping its id
        # would orphan a utimer every hand); clear hand/table-round state.
        set g [cancel_timer $g ttimer]
        set players [dict get $g players]
        set dealer [dict get $g dealer]
        set g [dict create \
            state lobby players $players names [dict get $g names] \
            chips [dict get $g chips] hand {} folded {} allin {} \
            roundbets {} totalbets {} acted {} deck {} board {} \
            dealer $dealer sb [dict get $g sb] bb [dict get $g bb] \
            current 0 currentbet 0 minraise [dict get $g bb] \
            phase lobby pot 0 foldorder {} foldseq 0 ttimer "" \
            actseq [dict get $g actseq] chan [dict get $g chan] \
            last_activity [clock seconds] timer [dict get $g timer]]
        return $g
    }

    # -------------------------------- command --------------------------------

    proc pub {nick uhost hand chan text} {
        variable games
        variable max_players
        variable default_sb
        variable default_bb
        variable max_blind

        if {![channel_allowed $chan]} { return }

        set nickkey [canon $nick]
        set a [regexp -all -inline {\S+} $text]
        set cmd [string tolower [lindex $a 0]]
        if {$cmd eq ""} { set cmd status }

        # Only !poker start (checked for +o below) may create a table;
        # anything else used to create one as a side effect, letting anyone
        # open a table with e.g. "!poker deal" and then join it.
        if {![info exists games($chan)]} {
            if {$cmd ne "start"} {
                if {[cooldown_ok "status:[string tolower $uhost]" $::poker::status_cooldown]} {
                    notice $nick "No poker table is open. An Eggdrop +o user must use !poker start first."
                }
                return
            }
            if {![is_admin $hand $chan]} {
                notice $nick "Only users with Eggdrop +o may start tables or change blinds."
                return
            }
        }
        set g [ensure $chan]
        dict set g chan $chan
        if {[seated $g $nick]} { dict set g names $nickkey $nick }

        switch -- $cmd {
            start {
                if {![is_admin $hand $chan]} {
                    notice $nick "Only users with Eggdrop +o may start tables or change blinds."
                    return
                }
                if {[dict get $g state] eq "playing"} {
                    notice $nick "A hand is already in progress."
                    return
                }
                set sb $default_sb
                set bb $default_bb
                if {[llength $a] > 1} { set sb [lindex $a 1] }
                if {[llength $a] > 2} { set bb [lindex $a 2] }
                if {![valid_amount $sb] || ![valid_amount $bb] ||
                    $sb > $max_blind || $bb > $max_blind || $bb < $sb} {
                    notice $nick "Usage: !poker start <small blind> <big blind> (1-$max_blind, BB >= SB)"
                    return
                }
                dict set g state lobby
                dict set g sb $sb
                dict set g bb $bb
                dict set g minraise $bb
                save_game $chan $g
                msg $chan "$nick opened the poker table. Blinds: $sb/$bb. Join with !poker join."
            }

            join {
                if {[dict get $g state] ne "lobby"} {
                    notice $nick "You can only join before a hand is dealt."
                    return
                }
                if {[seated $g $nick]} {
                    notice $nick "You are already seated."
                    return
                }
                set other [find_player_table $nick $chan]
                if {$other ne ""} {
                    notice $nick "You are already seated at another poker table."
                    return
                }
                if {[llength [dict get $g players]] >= $max_players} {
                    notice $nick "The table is full."
                    return
                }
                dict lappend g players $nickkey
                dict set g names $nickkey $nick
                dict set g chips $nickkey [balance_for $nickkey]
                save_game $chan $g
                msg $chan "$nick joined the poker table ([llength [dict get $g players]]/$max_players). Balance: [dict get $g chips $nickkey]."
            }

            deal {
                if {![seated $g $nick]} {
                    notice $nick "Only a seated player may deal the hand."
                    return
                }
                if {[dict get $g state] ne "lobby"} {
                    notice $nick "The hand has already been dealt."
                    return
                }
                if {[llength [dict get $g players]] < 2} {
                    notice $nick "At least two players must join."
                    return
                }
                set eligible {}
                foreach p [dict get $g players] {
                    if {[dict get $g chips $p] > 0} { lappend eligible $p }
                }
                if {[llength $eligible] < 2} {
                    notice $nick "At least two players need chips to deal."
                    return
                }
                # Remove broke seats before assigning dealer/blinds. This
                # prevents a zero-chip player from becoming a blind.
                # Previously silent: a broke player just vanished from the
                # table with no explanation, which looked like a bug from
                # their side (no more turns, no more cards, no message).
                # Announce who was dropped so it's clearly a game rule.
                set broke {}
                foreach p [dict get $g players] {
                    if {[lsearch -exact $eligible $p] < 0} { lappend broke [pname $g $p] }
                }
                if {[llength $broke] > 0} {
                    variable saved_chips
                    variable starting_chips
                    load_persistence
                    foreach p [dict get $g players] {
                        if {[lsearch -exact $eligible $p] >= 0} { continue }
                        # Drop the seat's chips and any older saved balance,
                        # which would otherwise come back on the next join.
                        dict unset g chips $p
                        if {[dict exists $g names $p]} { dict unset g names $p }
                        if {[dict exists $saved_chips $p]} { dict unset saved_chips $p }
                    }
                    msg $chan "Seated with no chips left, so not dealt in and removed from the table: [join $broke {, }]. They can !poker join again with a fresh $starting_chips-chip stack."
                }
                dict set g players $eligible
                dict set g dealer [expr {([dict get $g dealer] + 1) % [llength $eligible]}]
                set d [deck]
                set g [dict replace $g deck $d board {} hand {} pot 0 currentbet 0 phase preflop state playing]
                set g [deal_private $g]
                set g [post_blinds $g]
                foreach p [dict get $g players] {
                    if {![dict get $g folded $p]} {
                        notice [pname $g $p] "Your private cards: [cards [dict get $g hand $p]]"
                    }
                }
                if {[dict get $g current] < 0 || [betting_over $g]} {
                    msg $chan "Hand dealt. Blinds [dict get $g sb]/[dict get $g bb]. The blinds put everyone all-in; running the board."
                    set g [showdown $g]
                    save_game $chan $g
                    return
                }
                save_game $chan $g
                set cur [dict get $g current]
                msg $chan "Hand dealt. Phase: PREFLOP. Blinds [dict get $g sb]/[dict get $g bb]. Dealer [pname $g [lindex [dict get $g players] [dict get $g dealer]]]. [pname $g [lindex [dict get $g players] $cur]] acts first."
            }

            hand - cards {
                if {[dict exists $g hand $nickkey]} {
                    notice $nick "Your private cards: [cards [dict get $g hand $nickkey]]"
                } else {
                    notice $nick "You are not in a dealt hand."
                }
            }

            fold {
                if {[dict get $g state] ne "playing"} { notice $nick "No active hand."; return }
                if {![seated $g $nick] || ![dict exists $g hand $nickkey] ||
                    [dict get $g folded $nickkey]} {
                    notice $nick "You are not active in this hand."; return
                }
                set cur [dict get $g current]
                if {$cur < 0 || [lindex [dict get $g players] $cur] ne $nickkey} {
                    notice $nick "It is not your turn."; return
                }
                dict set g folded $nickkey 1
                dict set g acted $nickkey 1
                dict incr g foldseq
                dict set g foldorder $nickkey [dict get $g foldseq]
                msg $chan "$nick folds."
                set g [advance_after_action $g]
                save_game $chan $g
                if {[dict get $g state] eq "playing"} {
                    set cur [dict get $g current]
                    if {$cur >= 0} { msg $chan "It is [pname $g [lindex [dict get $g players] $cur]]'s turn. Phase: [string toupper [dict get $g phase]]." }
                }
            }

            check - call - bet - raise - allin {
                if {[dict get $g state] ne "playing"} { notice $nick "No active hand."; return }
                if {![seated $g $nick] || ![dict exists $g hand $nickkey] ||
                    [dict get $g folded $nickkey]} {
                    notice $nick "You are not active in this hand."; return
                }
                set cur [dict get $g current]
                if {$cur < 0 || [lindex [dict get $g players] $cur] ne $nickkey} {
                    notice $nick "It is not your turn."; return
                }

                set chips [dict get $g chips $nickkey]
                set rb [dict get $g roundbets $nickkey]
                set cb [dict get $g currentbet]
                set tocall [expr {$cb - $rb}]
                if {$tocall < 0} { set tocall 0 }

                if {$cmd eq "check"} {
                    if {$tocall != 0} { notice $nick "You cannot check; you must call $tocall or fold."; return }
                    dict set g acted $nickkey 1
                    set action_text "checks"
                } elseif {$cmd eq "call"} {
                    if {$tocall == 0} {
                        dict set g acted $nickkey 1
                        set action_text "checks"
                    } else {
                        set payamt [expr {min($tocall,$chips)}]
                        set g [pay $g $nickkey $payamt]
                        if {[dict get $g chips $nickkey] == 0} { dict set g allin $nickkey 1 }
                        dict set g acted $nickkey 1
                        set action_text "calls $payamt"
                        if {$payamt < $tocall} { set action_text "is all-in for $payamt" }
                    }
                } elseif {$cmd eq "bet"} {
                    if {[llength $a] != 2 || ![valid_amount [lindex $a 1]]} {
                        notice $nick "Usage: !poker bet <amount>"; return
                    }
                    if {$cb != 0} { notice $nick "There is already a bet. Use !poker call or !poker raise <increment>."; return }
                    set amount [lindex $a 1]
                    if {$amount > $chips} { notice $nick "You only have $chips chips."; return }
                    if {$amount < [dict get $g minraise]} {
                        notice $nick "Minimum opening bet is [dict get $g minraise]."; return
                    }
                    set g [pay $g $nickkey $amount]
                    dict set g currentbet $amount
                    dict set g minraise $amount
                    dict set g acted $nickkey 1
                    if {[dict get $g chips $nickkey] == 0} { dict set g allin $nickkey 1 }
                    set action_text "bets $amount"
                } elseif {$cmd eq "raise"} {
                    if {[llength $a] != 2 || ![valid_amount [lindex $a 1]]} {
                        notice $nick "Usage: !poker raise <increment>"; return
                    }
                    if {$cb == 0} { notice $nick "There is no bet to raise. Use !poker bet <amount>."; return }
                    set inc [lindex $a 1]
                    if {$inc < [dict get $g minraise]} {
                        notice $nick "Minimum raise increment is [dict get $g minraise]."; return
                    }
                    set total [expr {$tocall + $inc}]
                    if {$total > $chips} { notice $nick "You need $total chips to call and raise by $inc."; return }
                    set g [pay $g $nickkey $total]
                    dict set g currentbet [expr {$cb + $inc}]
                    dict set g minraise $inc
                    # A raise reopens action for every other actionable player.
                    foreach p [actionable $g] { dict set g acted $p 0 }
                    dict set g acted $nickkey 1
                    if {[dict get $g chips $nickkey] == 0} { dict set g allin $nickkey 1 }
                    set action_text "raises by $inc to [dict get $g currentbet]"
                } else {
                    # Explicit all-in command.
                    if {$chips <= 0} { notice $nick "You have no chips left."; return }
                    set total [expr {$chips + $rb}]
                    if {$total <= $cb} {
                        set payamt $chips
                        set g [pay $g $nickkey $payamt]
                        dict set g allin $nickkey 1
                        dict set g acted $nickkey 1
                        set action_text "is all-in for [dict get $g roundbets $nickkey]"
                    } else {
                        set inc [expr {$total - $cb}]
                        set oldmin [dict get $g minraise]
                        set g [pay $g $nickkey $chips]
                        dict set g currentbet $total
                        if {$inc >= $oldmin} {
                            dict set g minraise $inc
                            foreach p [actionable $g] { dict set g acted $p 0 }
                        }
                        dict set g allin $nickkey 1
                        dict set g acted $nickkey 1
                        set action_text "is all-in for $total"
                    }
                }

                msg $chan "$nick $action_text. Pot: [dict get $g pot]"
                set g [advance_after_action $g]
                save_game $chan $g
                if {[dict get $g state] eq "playing"} {
                    set cur [dict get $g current]
                    if {$cur >= 0} {
                        msg $chan "Turn: [pname $g [lindex [dict get $g players] $cur]] | [string toupper [dict get $g phase]] | Board: [cards [dict get $g board]]"
                    }
                }
            }

            status - pot {
                if {![cooldown_ok "status:[string tolower $uhost]" $::poker::status_cooldown]} { return }
                set turntext "none"
                if {[dict get $g state] eq "playing" && [dict get $g current] >= 0} {
                    set turntext [pname $g [lindex [dict get $g players] [dict get $g current]]]
                }
                set plist {}
                foreach p [dict get $g players] {
                    set extra ""
                    if {[dict get $g state] eq "playing" && [dict exists $g folded $p] && [dict get $g folded $p]} { set extra " (folded)" }
                    if {[dict get $g state] eq "playing" && [dict exists $g allin $p] && [dict get $g allin $p]} { set extra " (all-in)" }
                    lappend plist "[pname $g $p]:[dict get $g chips $p]$extra"
                }
                msg $chan "Poker [string toupper [dict get $g state]] | Phase: [string toupper [dict get $g phase]] | Blinds [dict get $g sb]/[dict get $g bb] | Pot [dict get $g pot] | Board: [cards [dict get $g board]] | Turn: $turntext | Players: [join $plist {, }]"
            }

            leave {
                if {[dict get $g state] eq "playing"} {
                    notice $nick "You cannot leave during a hand; fold first."
                    return
                }
                if {[seated $g $nick]} {
                    set ix [playerindex $g $nick]
                    set gplayers [lreplace [dict get $g players] $ix $ix]
                    dict set g players $gplayers
                    if {[dict exists $g names $nickkey]} { dict unset g names $nickkey }
                    if {[dict exists $g chips $nickkey]} {
                        # Persist balance before removing it from table state.
                        variable saved_chips
                        load_persistence
                        dict set saved_chips $nickkey [dict get $g chips $nickkey]
                    }
                    dict unset g chips $nickkey
                    save_game $chan $g
                    msg $chan "$nick left the poker table."
                } else {
                    notice $nick "You are not seated at this table."
                }
            }

            stop {
                if {![is_admin $hand $chan]} {
                    notice $nick "Only users with Eggdrop +o may stop a table."
                    return
                }
                set g [cancel_timer $g]
                set g [cancel_timer $g ttimer]
                # Save balances for seated players before destroying the table.
                variable saved_chips
                load_persistence
                foreach p [dict get $g players] {
                    if {[dict exists $g chips $p]} { dict set saved_chips $p [dict get $g chips $p] }
                }
                if {[info exists games($chan)]} { unset games($chan) }
                persist
                msg $chan "$nick stopped the poker table."
            }

            default {
                if {![cooldown_ok "status:[string tolower $uhost]" $::poker::status_cooldown]} { return }
                notice $nick "Usage: !poker start \[sb\] \[bb\] | join | deal | hand | cards | fold | check | call | bet <n> | raise <increment> | allin | pot | status | leave | stop"
            }
        }
    }

    proc help {nick uhost hand chan text} {
        if {![channel_allowed $chan]} { return }
        if {![cooldown_ok "help:[string tolower $uhost]" $::poker::help_cooldown]} { return }
        notice $nick "POKER: Texas Hold'em play-money game."
        notice $nick "\002!poker start <sb> <bb>\002 | +o only; opens table or changes blinds."
        notice $nick "\002!poker join\002 | joins lobby; 2-$::poker::max_players players."
        notice $nick "\002!poker deal\002 | deals private hole cards; board is revealed flop/turn/river."
        notice $nick "\002!poker hand\002 or \002!poker cards\002 | shows your private cards by NOTICE."
        notice $nick "\002!poker fold\002 | folds when it is your turn."
        notice $nick "\002!poker check\002 | only when no call is required."
        notice $nick "\002!poker call\002 | calls the current round bet (all-in if short)."
        notice $nick "\002!poker bet <amount>\002 | opens betting; minimum is the current minimum raise."
        notice $nick "\002!poker raise <increment>\002 | raises by at least the minimum raise increment."
        notice $nick "\002!poker allin\002 | commits your remaining chips; short all-ins do not reopen betting."
        notice $nick "\002!poker status\002 or \002!poker pot\002 | table state, turn, pot, balances and visible board."
        notice $nick "\002!poker leave\002 | leaves only between hands."
        notice $nick "\002!poker stop\002 | +o only; closes table and preserves chip balances."
        notice $nick "Chips persist across bot restarts. A live hand survives a rehash; a restart cancels it and refunds the bets."
        notice $nick "Players who don't act within $::poker::turn_secs seconds auto-check or fold. Inactive tables close after 1 hour."
    }

    # -------------------------- safe re-source logic ------------------------

    # BUG FIX (severe): this used to gate the unbind on `bound`/`help_bound`
    # flags declared as plain `variable bound 0` / `variable help_bound 0` at
    # the top of this namespace eval block. A bare `variable name value`
    # resets to that value every single time the block re-executes -- which
    # is every .rehash, since Eggdrop re-sources this whole file in place --
    # so both flags were silently back to 0 before cleanup_old_bindings ever
    # ran. That made its `if {$bound} {...}` checks permanently false: the
    # previous load's !poker/!pokerhelp binds were never unbound, and the
    # unconditional bind calls below just stacked a second copy on top of
    # them, a third on the next rehash, and so on -- meaning every command
    # would fire (and print) once per accumulated rehash since the last full
    # restart. Fixed by dropping the resettable-flag indirection entirely:
    # unconditionally (and harmlessly, via catch) unbind before every single
    # bind, so it can never matter whether Tcl reset some tracking variable
    # first.
    proc cleanup_old_bindings {} {
        variable trigger
        catch {unbind pub - $trigger ::poker::pub}
        catch {unbind pub - "!pokerhelp" ::poker::help}
        catch {unbind nick - * ::poker::on_nick}
    }

    # A seated player who changes nick keeps their seat, cards and chips.
    proc on_nick {nick uhost hand chan newnick} {
        variable games
        variable saved_chips
        set old [canon $nick]
        set new [canon $newnick]
        if {![info exists games($chan)]} { return }
        set g $games($chan)
        if {![seated $g $old]} { return }
        if {$old ne $new} {
            if {[find_player_table $new] ne ""} { return }
            set ix [lsearch -exact [dict get $g players] $old]
            dict set g players [lreplace [dict get $g players] $ix $ix $new]
            foreach key {names chips hand folded allin roundbets totalbets acted foldorder} {
                if {[dict exists $g $key $old]} {
                    dict set g $key $new [dict get $g $key $old]
                    dict unset g $key $old
                }
            }
            # The bankroll moves with the seat.
            load_persistence
            if {[dict exists $saved_chips $old]} { dict unset saved_chips $old }
        }
        dict set g names $new $newnick
        save_game $chan $g
    }

    proc rearm_timers {} {
        variable games
        foreach chan [array names games] {
            set g $games($chan)
            set g [cancel_timer $g]
            set games($chan) $g
            arm_timeout $chan
        }
    }

    load_persistence
    cleanup_old_bindings
    bind pub - $trigger ::poker::pub
    bind pub - "!pokerhelp" ::poker::help
    bind nick - * ::poker::on_nick
    rearm_timers

    set ::poker_chan_desc [expr {[llength $channels_cfg] ? [join $channels_cfg ", "] : "every channel"}]
    putlog "poker.tcl loaded — allowed in: $::poker_chan_desc."
    unset -nocomplain ::poker_chan_desc
}

# Intentionally no eval/source of data files. Only the generated dict/list
# balance file is parsed with dict commands above.
