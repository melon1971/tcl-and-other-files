# Copyright (C) 2026 Eggdrop Scripts Project
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

##############################################################################
# mono.tcl — Full Monopoly for Eggdrop IRC  (Eggdrop 1.9+ / Tcl 8.5+)
#
# Up to 4 players. CPU fills empty slots. Full official rules:
#   properties, rent, houses/hotels, jail, mortgages, Chance/Community Chest,
#   bankruptcy, doubles, GO salary, auctions, trading.
#
# Channel commands:
#   !mono start               — open a 30-second join lobby
#   !mono join                — join the open lobby
#   !mono roll                — roll dice on your turn
#   !mono buy                 — buy the property you landed on
#   !mono auction             — decline to buy; triggers auction
#   !mono bid <amount>        — bid during an auction
#   !mono build <prop>        — build a house/hotel (partial name OK)
#   !mono sell <prop>         — sell a house/hotel back (half price)
#   !mono mortgage <prop>     — mortgage an unimproved property
#   !mono unmortgage <prop>   — lift a mortgage (value + 10% interest)
#   !mono trade <nick> <give>|<recv>[|cash]  — propose a trade
#   !mono accept / decline    — respond to a pending trade
#   !mono usecard             — use Get Out of Jail Free card
#   !mono paybail             — pay $50 to leave jail
#   !mono status              — show all players, cash, board positions
#   !mono props [nick]        — list your (or another player's) properties
#   !mono quit                — bankrupt yourself and leave
#   !mono stop                — (ops only) force-end the game
#   !mono help / !monohelp    — command reference [topic]
##############################################################################

# saved data lives in <eggdrop>/data, see datadir.tcl
source [file join [file dirname [file normalize [info script]]] datadir.tcl]
namespace eval Mono {

    # ── Config (never changes at runtime) ──────────────────────────────────────
    # Which channel(s) "!mono"/"!monohelp" are recognized in. A Tcl list of one
    # or more channel names, e.g. {#yourchannel} or {#yourchannel #monopoly}; an
    # EMPTY list means every channel the bot is on. Only one game can be active
    # at a time (this script has one shared set of game-state variables, not
    # one per channel) — whichever allowed channel opens a lobby with
    # "!mono start" becomes that game's channel until it ends, and "!mono ..."
    # typed in any OTHER allowed channel is ignored while that game is live, the
    # same way a disallowed channel was always silently ignored. Once idle
    # again, the next "!mono start" can open in any allowed channel.
    variable channels_cfg {"#yourchannel"}
    set _bad_chan 0
    foreach _c $channels_cfg {
        if {[string trim $_c] eq "" || ![string match {[#&]*} $_c]} { set _bad_chan 1 }
    }
    if {$_bad_chan} {
        putlog "Mono: channels_cfg must be a list of #channel/&channel names (or an empty list for every channel); using #yourchannel."
        set channels_cfg {"#yourchannel"}
    }
    unset -nocomplain _bad_chan _c

    # RUNTIME: the channel the current (or most recently started) game is
    # using — NOT config. Set by the dispatcher (pub_mono_run/pub_monohelp)
    # the moment a command from an allowed, non-conflicting channel is let
    # through; every broadcast helper (say/to_player/cmd_output's isop check/
    # cmd_end) reads this, not channels_cfg. Preserved across .rehash like
    # every other namespace variable here — see init_state's own comment for
    # why that matters — so a game survives a rehash in the same channel it
    # was already running in; a fresh load with channels_cfg non-empty
    # defaults it to the first configured channel so isolated calls before
    # any "!mono start" (e.g. a stray "!mono output" check) have a sane
    # target instead of an empty string.
    variable channel
    if {![info exists channel]} {
        set channel [expr {[llength $channels_cfg] ? [lindex $channels_cfg 0] : ""}]
    }

    # Where replies meant for ONE player go (help, status, props, and the
    # "not your turn"-style rejection replies): notice | msg | channel | chnotice
    #   notice    NOTICE to the player only (default)
    #   msg       private PRIVMSG to the player only
    #   channel   PRIVMSG in the channel (the original behaviour)
    #   chnotice  NOTICE to the whole channel
    # Game events everyone follows (turns, moves, results) always stay in the
    # channel. Ops can change it live with "!mono output <mode>".
    variable output_mode "notice"
    set output_mode [string tolower [string trim $output_mode]]
    if {[lsearch -exact {notice msg channel chnotice} $output_mode] < 0} {
        putlog "Mono: output_mode must be notice, msg, channel or chnotice; using notice."
        set output_mode notice
    }
    variable join_secs   30         ;# lobby window (seconds)
    variable turn_secs   100         ;# idle seconds before auto-roll
    variable max_players 4
    variable cpu_names   {Wilma Fred Barney Betty Jackson Shauneeqwa Dilfer}

    # Declare all runtime variables (values set by init_state below).
    variable state;         variable players
    variable pmoney;        variable ppos;        variable pjail
    variable pjailcard;     variable pdoubles;    variable pbankrupt;   variable pis_cpu
    variable cur_idx;       variable cur_phase
    variable rolled_sum;    variable last_d1;     variable last_d2
    variable prop_owner;    variable prop_houses; variable prop_mort
    variable houses_left;   variable hotels_left
    variable auc_space;     variable auc_bids;    variable auc_timer_id
    variable trade_from;    variable trade_to;    variable trade_time
    variable trade_give;    variable trade_recv;  variable trade_cash
    variable lobby_timer_id; variable turn_timer_id
    variable game_gen
    variable chance_deck;   variable chest_deck
    variable board
    variable chance_cards
    variable chest_cards
    # "railroad"/"utility" while landing from an advance-to-nearest card.
    variable advance_nearest_double
    # Human turns in a row that timed out with nobody typing anything.
    variable idle_timeouts
    # A `variable name value` line re-assigns on every source, so a rehash
    # would wipe the board and orphan the live timers. Only set missing ones.
    foreach {_v _d} {auc_timer_id "" lobby_timer_id "" turn_timer_id "" game_gen 0
                     board {} chance_cards {} chest_cards {} advance_nearest_double ""
                     idle_timeouts 0 trade_time 0} {
        if {![info exists $_v]} { set $_v $_d }
    }
    unset -nocomplain _v _d
    # Abandon a game after this many human turn timeouts in a row.
    variable max_idle_timeouts 8

    # Per-host throttle for output-heavy / rejection replies (!mono help ~20
    # lines, !mono status up to ~50, unknown-command echoes). Without this,
    # one spammer can use the bot as a flood amplifier and get it flooded off
    # the network. Anti-abuse state — deliberately NOT reset by init_state.
    variable spam_cooldown_secs 15
    variable last_spam_time
    if {![array exists last_spam_time]} { array set last_spam_time {} }

    # Host (user@host, lowercased) of the user whose command is currently being
    # dispatched. Set once per pub_mono call; read by Mono::reject to throttle
    # rejection replies per-host. Anti-abuse state — deliberately NOT reset by
    # init_state.
    variable cur_uhost ""
    # Nick of that same user (set by the dispatcher wrapper, "" outside a human
    # command) so rejection replies can reach them instead of the channel.
    variable cur_nick ""

    # A .restart or .die throws the interpreter (and every utimer) away. The
    # game is written here on the way down and picked up again on the next
    # load if it is younger than resume_max_age seconds.
    variable state_file [file join [::datadir::dir monopoly scripts/monopoly_state.dat*] monopoly_state.dat]
    variable resume_max_age 900
}

# True if $chan is one of the configured channels (or channels_cfg is empty,
# meaning every channel is allowed). Case-insensitive.
proc Mono::channel_allowed {chan} {
    variable channels_cfg
    if {![llength $channels_cfg]} { return 1 }
    set c [string tolower $chan]
    foreach allowed $channels_cfg {
        if {[string tolower $allowed] eq $c} { return 1 }
    }
    return 0
}

# Always-run initialiser — called at load time AND by end_game.
# Resets every piece of mutable state to a clean idle baseline.
# Because namespace eval variable declarations do NOT overwrite existing
# values on rehash/re-source, this proc is the only reliable way to get
# a clean slate after a .tcl reload while a game was in progress.
proc Mono::init_state {} {
    # Kill any live timers before touching state
    foreach tv {lobby_timer_id turn_timer_id auc_timer_id} {
        set ns_var "::Mono::${tv}"
        if {[set $ns_var] ne ""} { catch {killutimer [set $ns_var]} ; set $ns_var "" }
    }
    variable state;       set state       "idle"
    variable players;     set players     {}
    variable cur_idx;     set cur_idx     0
    variable cur_phase;   set cur_phase   "roll"
    variable rolled_sum;  set rolled_sum  0
    variable last_d1;     set last_d1     0
    variable last_d2;     set last_d2     0
    variable houses_left; set houses_left 32
    variable hotels_left; set hotels_left 12
    variable auc_space;   set auc_space   -1
    variable trade_from;  set trade_from  ""
    variable trade_to;    set trade_to    ""
    variable trade_give;  set trade_give  -1
    variable trade_recv;  set trade_recv  -1
    variable trade_cash;  set trade_cash  0
    variable trade_time;  set trade_time  0
    variable idle_timeouts; set idle_timeouts 0
    variable advance_nearest_double; set advance_nearest_double ""
    # game_gen is NOT reset here — it is incremented each time to invalidate stale timers.
    # Resetting to 0 would allow old timer callbacks (gen=0) to fire in the new game.
    variable chance_deck; set chance_deck {}
    variable chest_deck;  set chest_deck  {}
    foreach arr {pmoney ppos pjail pjailcard pdoubles pbankrupt pis_cpu
                 prop_owner prop_houses prop_mort auc_bids} {
        variable $arr
        array unset $arr
        array set   $arr {}
    }
}

# First source only. A rehash re-sources this file with the game state (and
# its utimers, which Eggdrop keeps) still live; on_rehash checks it afterwards.
if {![info exists ::Mono::state] || $::Mono::state eq ""} {
    Mono::init_state
}

# True if the retained game state is usable.
proc Mono::state_ok {} {
    variable state
    variable players
    variable board
    variable cur_idx
    variable cur_phase
    if {$state eq "idle"} { return 1 }
    if {$state ni {lobby running} || ![llength $players]} { return 0 }
    foreach p $players {
        if {![plain_word $p] || ![info exists ::Mono::pis_cpu($p)]} { return 0 }
        if {$state eq "running"} {
            foreach arr {pmoney ppos pjail pjailcard pdoubles pbankrupt} {
                if {![info exists ::Mono::${arr}($p)]} { return 0 }
            }
        }
    }
    if {$state eq "running"} {
        if {[llength $board] != 40 || $cur_idx < 0 || $cur_idx >= [llength $players]} { return 0 }
        if {$cur_phase ni {roll buy auction done}} { return 0 }
        if {![info exists ::Mono::prop_owner(39)]} { return 0 }
    }
    return 1
}

# evnt rehash: keep a healthy game (and its timers), reset a broken one.
proc Mono::on_rehash {type} {
    if {![state_ok]} {
        putlog "Monopoly: rehash — game state is inconsistent; resetting."
        end_game
    }
    return 0
}

# .restart / .die / SIGTERM / SIGQUIT: save the game so the next load resumes it.
proc Mono::on_shutdown {type} {
    variable state
    variable state_file
    if {$state eq "idle"} { catch {file delete $state_file}; return 0 }
    set data [dict create version 1 saved_at [unixtime]]
    foreach v {state players channel cur_idx cur_phase rolled_sum last_d1 last_d2
               houses_left hotels_left auc_space trade_from trade_to trade_give
               trade_recv trade_cash trade_time chance_deck chest_deck idle_timeouts} {
        dict set data v $v [set ::Mono::$v]
    }
    foreach arr {pmoney ppos pjail pjailcard pdoubles pbankrupt pis_cpu
                 prop_owner prop_houses prop_mort auc_bids} {
        dict set data a $arr [array get ::Mono::$arr]
    }
    set tmp ""
    if {[catch {
        set fd [::datadir::temp $state_file tmp]
        fconfigure $fd -encoding utf-8
        puts $fd $data
        close $fd
        ::datadir::commit $tmp $state_file
    } err]} {
        catch {close $fd}
        catch {file delete $tmp}
        putlog "Monopoly: could not save the game for $type: $err"
        return 0
    }
    putlog "Monopoly: game saved for $type."
    # A signal doesn't always end the process. If the bot is still running a
    # little later, the live game is authoritative, so drop the file.
    return 0
}

# Called once at load time in a fresh interpreter.
proc Mono::restore_saved_game {} {
    variable state_file
    variable resume_max_age
    variable game_gen
    if {![file exists $state_file]} return
    set rc [catch {
        set fd [::datadir::reader $state_file]
        fconfigure $fd -encoding utf-8
        set data [read $fd]
        close $fd
    } err]
    if {$rc} { catch {close $fd}; putlog "Monopoly: could not read saved game: $err"; return }
    init_board
    init_decks
    if {[catch {
        ::datadir::check_snapshot $data {state players channel cur_idx cur_phase rolled_sum last_d1 last_d2 houses_left hotels_left auc_space trade_from trade_to trade_give trade_recv trade_cash trade_time chance_deck chest_deck idle_timeouts} {pmoney ppos pjail pjailcard pdoubles pbankrupt pis_cpu prop_owner prop_houses prop_mort auc_bids}
        set age [expr {[unixtime] - [dict get $data saved_at]}]
    }]} {
        putlog "Game snapshot failed validation. Original retained."
        return
    }
    if {$age < 0 || $age > $resume_max_age} {
        putlog "Saved game expired."
        return
    }
    if {[catch {
        dict for {v val} [dict get $data v] { set ::Mono::$v $val }
        dict for {arr val} [dict get $data a] {
            array unset ::Mono::$arr
            array set ::Mono::$arr $val
        }
    } err]} {
        putlog "Monopoly: saved game unreadable ($err); not restoring."
        end_game
        return
    }
    if {$::Mono::state eq "idle"} return
    if {![channel_allowed $::Mono::channel] || ![state_ok]} {
        putlog "Monopoly: saved game failed validation; not restoring."
        end_game
        return
    }
    incr game_gen
    putlog "Monopoly: restored the $::Mono::state game in $::Mono::channel."
    catch {file delete -- $state_file}
    utimer 5 [list Mono::resume_tick $game_gen 0]
}

# Wait until the bot is back in the game channel before announcing anything.
proc Mono::resume_tick {gen tries} {
    variable game_gen
    variable state
    variable channel
    variable join_secs
    variable lobby_timer_id
    if {$gen != $game_gen || $state eq "idle"} return
    if {[catch {botonchan $channel} on] || !$on} {
        if {$tries >= 120} {
            putlog "Monopoly: not back in $channel after 10 minutes; dropping the restored game."
            end_game
            return
        }
        utimer 5 [list Mono::resume_tick $gen [incr tries]]
        return
    }
    if {$state eq "lobby"} {
        say "Monopoly lobby restored after a bot restart. Type [bold !mono join] within ${join_secs}s."
        set lobby_timer_id [utimer $join_secs [list Mono::lobby_timeout $game_gen]]
        return
    }
    say "Monopoly game restored after a bot restart. Players: [join [active_players] {, }]"
    resume_turn
}

# Re-prompt whoever is on turn for the phase they were in.
proc Mono::resume_turn {} {
    variable cur_phase
    variable ppos
    variable board
    variable auc_space
    variable auc_timer_id
    variable game_gen
    variable pis_cpu
    set nick [cur_player]
    switch -- $cur_phase {
        buy {
            say "[bold $nick]: [bold !mono buy] [dict get [lindex $board $ppos($nick)] name] or [bold !mono auction] to pass."
            start_turn_timer
            if {$pis_cpu($nick)} { utimer 2 [list Mono::cpu_take_turn $nick $game_gen] }
        }
        auction {
            say "[bold AUCTION] for [bold [dict get [lindex $board $auc_space] name]] continues (high bid \$[max_bid]). Closes in 30 seconds."
            set auc_timer_id [utimer 30 [list Mono::auction_close $game_gen]]
        }
        done    { advance_turn }
        default { set cur_phase "roll"; announce_turn $nick }
    }
}

##############################################################################
# BOARD  — 40 spaces as dicts
##############################################################################
proc Mono::make_prop {name price group hcost r0 r1 r2 r3 r4 rh} {
    return [dict create type prop name $name price $price group $group \
        hcost $hcost rent [list $r0 $r1 $r2 $r3 $r4 $rh] mort [expr {$price/2}]]
}
proc Mono::make_rr {name} {
    return [dict create type railroad name $name price 200 mort 100 \
        rent {25 50 100 200}]
}
proc Mono::make_util {name} {
    return [dict create type utility name $name price 150 mort 75]
}
proc Mono::make_special {type name args} {
    set d [dict create type $type name $name]
    foreach {k v} $args { dict set d $k $v }
    return $d
}

proc Mono::init_board {} {
    variable board
    # NOTE: this list is built with lappend (one command per line) rather than
    # a single [list \ ... ;# N] block.  Inside a [list ...] command substitution
    # the ";" terminates the command and "#" begins a comment, so the original
    # "[...] ;# N" lines silently broke the list and made every make_* result get
    # evaluated as a bogus command ("invalid command name type prop name {...}").
    set board {}
    lappend board [make_special go       "GO"]                                ;#  0
    lappend board [make_prop "Mediterranean Ave"   60  brown  50   2  10  30  90 160 250]   ;#  1
    lappend board [make_special chest    "Community Chest"]                   ;#  2
    lappend board [make_prop "Baltic Ave"          60  brown  50   4  20  60 180 320 450]   ;#  3
    lappend board [make_special tax      "Income Tax"    tax 200]             ;#  4
    lappend board [make_rr "Reading Railroad"]                                ;#  5
    lappend board [make_prop "Oriental Ave"       100  lblue  50   6  30  90 270 400 550]   ;#  6
    lappend board [make_special chance   "Chance"]                            ;#  7
    lappend board [make_prop "Vermont Ave"        100  lblue  50   6  30  90 270 400 550]   ;#  8
    lappend board [make_prop "Connecticut Ave"    120  lblue  50   8  40 100 300 450 600]   ;#  9
    lappend board [make_special jail     "Jail / Just Visiting"]              ;# 10
    lappend board [make_prop "St. Charles Place"  140  pink  100  10  50 150 450 625 750]   ;# 11
    lappend board [make_util "Electric Company"]                              ;# 12
    lappend board [make_prop "States Ave"         140  pink  100  10  50 150 450 625 750]   ;# 13
    lappend board [make_prop "Virginia Ave"       160  pink  100  12  60 180 500 700 900]   ;# 14
    lappend board [make_rr "Pennsylvania Railroad"]                           ;# 15
    lappend board [make_prop "St. James Place"    180 orange 100  14  70 200 550 750 950]   ;# 16
    lappend board [make_special chest    "Community Chest"]                   ;# 17
    lappend board [make_prop "Tennessee Ave"      180 orange 100  14  70 200 550 750 950]   ;# 18
    lappend board [make_prop "New York Ave"       200 orange 100  16  80 220 600 800 1000]  ;# 19
    lappend board [make_special parking  "Free Parking"]                      ;# 20
    lappend board [make_prop "Kentucky Ave"       220  red   150  18  90 250 700 875 1050]  ;# 21
    lappend board [make_special chance   "Chance"]                            ;# 22
    lappend board [make_prop "Indiana Ave"        220  red   150  18  90 250 700 875 1050]  ;# 23
    lappend board [make_prop "Illinois Ave"       240  red   150  20 100 300 750 925 1100]  ;# 24
    lappend board [make_rr "B&O Railroad"]                                    ;# 25
    lappend board [make_prop "Atlantic Ave"       260 yellow 150  22 110 330 800 975 1150]  ;# 26
    lappend board [make_prop "Ventnor Ave"        260 yellow 150  22 110 330 800 975 1150]  ;# 27
    lappend board [make_util "Water Works"]                                   ;# 28
    lappend board [make_prop "Marvin Gardens"     280 yellow 150  24 120 360 850 1025 1200] ;# 29
    lappend board [make_special gotojail "Go To Jail"]                        ;# 30
    lappend board [make_prop "Pacific Ave"        300  green 200  26 130 390 900 1100 1275] ;# 31
    lappend board [make_prop "North Carolina Ave" 300  green 200  26 130 390 900 1100 1275] ;# 32
    lappend board [make_special chest    "Community Chest"]                   ;# 33
    lappend board [make_prop "Pennsylvania Ave"   320  green 200  28 150 450 1000 1200 1400];# 34
    lappend board [make_rr "Short Line Railroad"]                             ;# 35
    lappend board [make_special chance   "Chance"]                            ;# 36
    lappend board [make_prop "Park Place"         350  dblue 200  35 175 500 1100 1300 1500];# 37
    lappend board [make_special tax      "Luxury Tax"    tax 100]             ;# 38
    lappend board [make_prop "Boardwalk"          400  dblue 200  50 200 600 1400 1700 2000];# 39
}

proc Mono::group_spaces {group} {
    switch -- $group {
        brown    { return {1 3} }
        lblue    { return {6 8 9} }
        pink     { return {11 13 14} }
        orange   { return {16 18 19} }
        red      { return {21 23 24} }
        yellow   { return {26 27 29} }
        green    { return {31 32 34} }
        dblue    { return {37 39} }
        railroad { return {5 15 25 35} }
        utility  { return {12 28} }
    }
    return {}
}

##############################################################################
# CARD DECKS
##############################################################################
proc Mono::init_decks {} {
    variable chance_cards
    variable chest_cards
    variable chance_deck
    variable chest_deck
    # Each card: {description action arg}
    set chance_cards {
        {"Advance to GO. Collect $200."                     advance_to   0}
        {"Advance to Illinois Ave."                         advance_to  24}
        {"Advance to St. Charles Place."                    advance_to  11}
        {"Advance to nearest Railroad. Pay double if owned." advance_nearest railroad}
        {"Advance to nearest Railroad. Pay double if owned." advance_nearest railroad}
        {"Advance to nearest Utility. Pay 10x dice if owned." advance_nearest utility}
        {"Bank pays you dividend of $50."                   collect      50}
        {"Get Out of Jail Free."                            goojf         0}
        {"Go Back 3 Spaces."                                go_back       3}
        {"Go to Jail."                                      goto_jail     0}
        {"Make general repairs: $25/house, $100/hotel."     repairs       0}
        {"Pay poor tax of $15."                             pay          15}
        {"Take a trip to Reading Railroad."                 advance_to    5}
        {"Take a walk on the Boardwalk."                    advance_to   39}
        {"You have been elected Chairman. Pay each player $50." pay_each 50}
        {"Your building loan matures. Collect $150."        collect     150}
    }
    set chest_cards {
        {"Advance to GO. Collect $200."                     advance_to    0}
        {"Bank error in your favor. Collect $200."          collect     200}
        {"Doctor's fees. Pay $50."                          pay          50}
        {"From sale of stock you get $50."                  collect      50}
        {"Get Out of Jail Free."                            goojf         0}
        {"Go to Jail."                                      goto_jail     0}
        {"Holiday fund matures. Collect $100."              collect     100}
        {"Income tax refund. Collect $20."                  collect      20}
        {"It is your birthday! Collect $10 from each player." collect_each 10}
        {"Life insurance matures. Collect $100."            collect     100}
        {"Pay hospital fees of $100."                       pay         100}
        {"Pay school fees of $50."                          pay          50}
        {"Receive $25 consultancy fee."                     collect      25}
        {"Street repairs: $40/house, $115/hotel."           repairs2      0}
        {"You won second prize in a beauty contest. Collect $10." collect  10}
        {"You inherit $100."                                collect     100}
    }
    set chance_deck [shuffle_list {0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15}]
    set chest_deck  [shuffle_list {0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15}]
}

proc Mono::shuffle_list {lst} {
    set n [llength $lst]
    for {set i [expr {$n-1}]} {$i > 0} {incr i -1} {
        set j [expr {int(rand()*($i+1))}]
        set tmp [lindex $lst $i]
        lset lst $i [lindex $lst $j]
        lset lst $j $tmp
    }
    return $lst
}

proc Mono::draw_chance {} {
    variable chance_deck
    variable chance_cards
    set idx [lindex $chance_deck 0]
    set chance_deck [concat [lrange $chance_deck 1 end] [list $idx]]
    return [lindex $chance_cards $idx]
}
proc Mono::draw_chest {} {
    variable chest_deck
    variable chest_cards
    set idx [lindex $chest_deck 0]
    set chest_deck [concat [lrange $chest_deck 1 end] [list $idx]]
    return [lindex $chest_cards $idx]
}

##############################################################################
# IRC OUTPUT
##############################################################################
proc Mono::say  {msg}   { variable channel; putserv "PRIVMSG $channel :$msg" }
# to_player: a reply meant for ONE player, routed by output_mode so it
# doesn't flood the channel. No nick (timer / CPU path) -> the channel.
proc Mono::to_player {nick msg} {
    variable channel
    variable output_mode
    regsub -all {[\r\n]} $msg "" msg
    if {$nick eq ""} { say $msg; return }
    switch -- $output_mode {
        msg      { puthelp "PRIVMSG $nick :$msg" }
        channel  { puthelp "PRIVMSG $channel :$msg" }
        chnotice { puthelp "NOTICE $channel :$msg" }
        default  { puthelp "NOTICE $nick :$msg" }
    }
}
# "!mono output [mode]": anyone can look, ops / bot owners can change it.
proc Mono::cmd_output {nick hand mode} {
    variable channel
    variable output_mode
    if {$mode eq ""} {
        to_player $nick "Output mode is [bold $output_mode]. Options: notice, msg, channel, chnotice."
        return
    }
    if {![isop $nick $channel] && ![matchattr $hand m] && ![matchattr $hand n] && ![matchattr $hand o]} {
        to_player $nick "$nick: only ops or bot owners can change the output mode."
        return
    }
    if {[lsearch -exact {notice msg channel chnotice} $mode] < 0} {
        to_player $nick "$nick: unknown mode. Options: notice, msg, channel, chnotice."
        return
    }
    set output_mode $mode
    to_player $nick "Output mode is now [bold $mode] (until the next rehash; edit output_mode in the script to make it permanent)."
}
proc Mono::bold {args}  { return "\002[join $args { }]\002" }

# Strip control characters (IRC color/formatting codes, CTCP \001, etc.) from
# user-supplied free text before it is echoed to the channel or used for
# matching. Real property names and nicks never contain these, so gameplay is
# unaffected; this only prevents a player from making the bot render spoofed
# formatting via crafted !mono arguments.
proc Mono::strip_ctrl {s} { regsub -all {[[:cntrl:]]} $s "" s; return $s }

# Safe replacement for [llength $nick]-style corruption guards. Legal IRC
# nicks may contain { } [ ] \ (RFC 1459 specials) — [llength] on a nick with
# an unbalanced open brace THROWS "unmatched open brace in list", crashing
# the caller from inside a bind or timer: a remote DoS needing nothing but a
# legal nick.
# The corruption these guards detect is board-space dict strings leaking into
# the players list, and those always contain whitespace; nicks never do.
# So: non-empty and whitespace-free = a plain player word. Never call
# [llength] on a raw nick.
proc Mono::plain_word {s} {
    return [expr {$s ne "" && ![regexp {\s} $s]}]
}

# Per-host throttle for output-heavy / rejection replies. Returns 1 if the
# host may proceed (and stamps it), 0 if still inside the cooldown window.
# The table is bounded: past 256 entries, expired records are pruned so
# unique user@hosts can't accumulate forever (slow memory exhaustion).
proc Mono::check_spam_ratelimit {key} {
    variable spam_cooldown_secs
    variable last_spam_time
    set now [unixtime]
    if {[array size last_spam_time] > 256} {
        foreach k [array names last_spam_time] {
            if {($now - $last_spam_time($k)) >= $spam_cooldown_secs} {
                unset last_spam_time($k)
            }
        }
        # Still oversized (a burst from many hosts inside one window): drop
        # the oldest entries down to the cap.
        if {[array size last_spam_time] > 256} {
            set entries {}
            foreach k [array names last_spam_time] { lappend entries [list $last_spam_time($k) $k] }
            foreach e [lrange [lsort -integer -index 0 $entries] 0 end-256] {
                unset -nocomplain last_spam_time([lindex $e 1])
            }
        }
    }
    if {[info exists last_spam_time($key)] &&
        ($now - $last_spam_time($key)) < $spam_cooldown_secs} {
        return 0
    }
    set last_spam_time($key) $now
    return 1
}

# Throttled rejection reply. Rejection / no-op replies ("not your turn", "no
# game running", "property not found", "ops only", …) are the flood-amplification
# surface: any user — including a non-player, and even when no game is running —
# can repeat such a command and make the bot echo a line to the channel each
# time. Routing them through here caps each host at one rejection reply per
# spam_cooldown_secs. It shares the last_spam_time table (and the 15s window)
# with check_spam_ratelimit, so status/props/help and every rejection path draw
# on a single per-host reply budget.
#
# Legitimate game-progress output (dice rolls, purchases, rent, turn
# announcements, card effects) is NOT routed through here and is never
# throttled — it is already self-limited by turn / phase / game state. Likewise
# internal-error notices stay on plain [say] so a corrupt-state warning always
# reaches the channel.
#
# cur_uhost is set for every human command in pub_mono. The only callers that
# reach a rejection line are synchronous with a human dispatch (CPU/timer paths
# only enter command procs when their guards pass), so cur_uhost is always the
# right host here. The empty-string guard is belt-and-suspenders: if a rejection
# is ever reached with no host on record, emit it rather than silently drop it.
proc Mono::reject {msg} {
    variable cur_uhost
    variable cur_nick
    if {$cur_uhost eq "" || [check_spam_ratelimit $cur_uhost]} { to_player $cur_nick $msg }
}

##############################################################################
# PLAYER / TURN HELPERS
##############################################################################
proc Mono::cur_player {} {
    variable players
    variable cur_idx
    return [lindex $players $cur_idx]
}

proc Mono::active_players {} {
    variable players
    variable pbankrupt
    set out {}
    foreach p $players { if {!$pbankrupt($p)} { lappend out $p } }
    return $out
}

proc Mono::advance_turn {} {
    variable players
    variable cur_idx
    variable pbankrupt
    variable cur_phase
    variable pdoubles
    set n [llength $players]
    set tries 0
    while {$tries < $n} {
        set cur_idx [expr {($cur_idx+1) % $n}]
        set next [lindex $players $cur_idx]
        if {!$pbankrupt($next)} {
            set cur_phase "roll"
            set pdoubles($next) 0
            announce_turn $next
            return
        }
        incr tries
    }
    # No active player found — shouldn't happen, but guard
    check_game_over
}

proc Mono::announce_turn {nick} {
    variable players
    variable pmoney
    variable pjail
    variable ppos
    variable board
    variable game_gen

    # Guard: $nick must be a single plain word — never a board-space dict string.
    # A dict in $nick means the players list is corrupted (stale game state
    # survived a rehash). Scheduling utimer with a dict as the callback
    # produces: "invalid command name type prop name {…} …"
    # Wipe state and abort rather than crash.
    # plain_word, NOT [llength]: llength throws on legal brace-y nicks.
    if {![plain_word $nick]} {
        putlog "Monopoly ERROR: announce_turn got corrupted nick=|$nick| — forcing a reset"
        say "Internal error: game state is corrupted. Resetting. Type [bold !mono start] for a new game."
        # end_game, not init_state directly: this runs mid-game (we're in the
        # middle of announcing a turn), so an untracked cpu_take_turn utimer
        # for the CURRENT game_gen could plausibly still be in flight. Bump
        # game_gen first so it can't fire against whatever game starts next.
        Mono::end_game
        return
    }

    set jstr [expr {[info exists pjail($nick)] && $pjail($nick) > 0 ? " \[IN JAIL — roll for doubles, !mono paybail, or !mono usecard\]" : ""}]
    say "--- [bold $nick]'s turn. Cash: \$$pmoney($nick) | [dict get [lindex $board $ppos($nick)] name]$jstr — Type [bold !mono roll]"
    start_turn_timer
    variable pis_cpu
    if {$pis_cpu($nick)} {
        utimer 2 [list Mono::cpu_take_turn $nick $game_gen]
    }
}

proc Mono::check_game_over {} {
    set alive [active_players]
    if {[llength $alive] == 1} {
        set winner [lindex $alive 0]
        variable pmoney
        say "[bold GAME OVER!] [bold $winner] is the last one standing and wins with \$$pmoney($winner)! \U0001F3C6"
        end_game
        return 1
    }
    if {[llength $alive] == 0} {
        say "[bold GAME OVER!] Everyone went bankrupt. It's a draw."
        end_game
        return 1
    }
    return 0
}

##############################################################################
# TIMER MANAGEMENT
##############################################################################
proc Mono::cancel_timer {varname} {
    # Access the namespace variable directly by name
    set ns_var "::Mono::${varname}"
    if {[set $ns_var] ne ""} {
        catch {killutimer [set $ns_var]}
        set $ns_var ""
    }
}

proc Mono::start_turn_timer {} {
    variable turn_secs
    variable turn_timer_id
    variable game_gen
    cancel_timer turn_timer_id
    set turn_timer_id [utimer $turn_secs [list Mono::turn_timeout $game_gen]]
}

proc Mono::turn_timeout {gen} {
    variable turn_timer_id
    variable state
    variable game_gen
    variable cur_phase
    variable ppos
    set turn_timer_id ""
    if {$gen != $game_gen}   return
    if {$state ne "running"} return
    set nick [cur_player]
    if {![plain_word $nick]} {
        return
    }
    variable idle_timeouts
    variable max_idle_timeouts
    if {[incr idle_timeouts] >= $max_idle_timeouts} {
        say "Nobody has played for $idle_timeouts turns — ending the game."
        end_game
        return
    }
    switch -- $cur_phase {
        roll {
            say "[bold $nick] took too long — auto-rolling!"
            do_roll $nick
        }
        buy {
            say "[bold $nick] took too long deciding — sending to auction!"
            start_auction $nick $ppos($nick)
        }
        done {
            advance_turn
        }
        auction {
            # Auction has its own auc_timer_id; turn_timeout must not interfere.
        }
        default {
            # Unknown phase — do nothing and let the game recover.
        }
    }
}

##############################################################################
# LOBBY / GAME START
##############################################################################
proc Mono::cmd_start {nick} {
    variable state
    variable players
    variable join_secs
    variable lobby_timer_id
    variable game_gen
    if {$state ne "idle"} {
        reject "A game is already [expr {$state eq {lobby} ? {open} : {running}}]. Type [bold !mono join] to join."
        return
    }
    variable cpu_names
    if {[lsearch -exact -nocase $cpu_names $nick] >= 0} {
        reject "$nick: That name is reserved for a CPU player — please use a different nick."
        return
    }
    set state "lobby"
    set players {}
    say "[bold $nick] has opened a Monopoly game! Type [bold !mono join] within ${join_secs}s (up to 4 players). CPU fills empty slots."
    cmd_join_internal $nick 0
    set lobby_timer_id [utimer $join_secs [list Mono::lobby_timeout $game_gen]]
}

proc Mono::cmd_join {nick} {
    variable state
    if {$state ne "lobby"} { reject "No open lobby. Type [bold !mono start] to begin."; return }
    cmd_join_internal $nick 0
}

proc Mono::cmd_join_internal {nick is_cpu} {
    variable players
    variable max_players
    variable pis_cpu
    variable cpu_names
    if {!$is_cpu && [lsearch -exact -nocase $cpu_names $nick] >= 0} {
        reject "$nick: That name is reserved for a CPU player — please use a different nick."
        return
    }
    if {[lsearch -exact $players $nick] >= 0} {
        if {!$is_cpu} { reject "$nick: Already in the lobby." }
        return
    }
    if {[llength $players] >= $max_players} {
        if {!$is_cpu} { reject "$nick: Game is full (4 players max)." }
        return
    }
    lappend players $nick
    set pis_cpu($nick) $is_cpu
    set label [expr {$is_cpu ? "(CPU) " : ""}]
    say "${label}[bold $nick] joined the lobby! ([llength $players]/$max_players)"
}

proc Mono::lobby_timeout {gen} {
    variable state
    variable players
    variable max_players
    variable cpu_names
    variable pis_cpu
    variable lobby_timer_id
    variable game_gen
    set lobby_timer_id ""
    if {$gen != $game_gen} return  ;# stale callback from old game

    # Need at least 2 humans or total players; fill with CPU
    if {[llength $players] == 0} {
        say "Nobody joined. Game cancelled."
        set state "idle"
        return
    }

    # Build CPU name pool excluding any real player nicks
    set pool {}
    foreach c $cpu_names {
        if {[lsearch -exact $players $c] < 0} { lappend pool $c }
    }

    while {[llength $players] < $max_players && [llength $pool] > 0} {
        set cname [lindex $pool 0]
        set pool  [lrange $pool 1 end]
        cmd_join_internal $cname 1
    }

    start_game
}

proc Mono::start_game {} {
    variable state
    variable players
    variable pmoney
    variable ppos
    variable pjail
    variable pjailcard
    variable pdoubles
    variable pbankrupt
    variable pis_cpu
    variable prop_owner
    variable prop_houses
    variable prop_mort
    variable cur_idx
    variable cur_phase
    variable houses_left
    variable hotels_left

    set state "running"
    init_board
    init_decks

    set players [shuffle_list $players]

    # Sanity check: if any entry in players is a multi-word dict string
    # (corrupted board space from a previous crash), abort cleanly.
    foreach p $players {
        if {![plain_word $p]} {
            putlog "Monopoly ERROR: start_game — corrupted players entry: |$p|"
            say "Internal error: player list is corrupted. Resetting. Type [bold !mono start] for a new game."
            # end_game, not init_state directly — see announce_turn's
            # corrupted-nick guard for why every forced mid-session reset
            # goes through end_game rather than calling init_state on its own.
            end_game
            return
        }
    }

    foreach p $players {
        set pmoney($p)    1500
        set ppos($p)      0
        set pjail($p)     0
        set pjailcard($p) 0
        set pdoubles($p)  0
        set pbankrupt($p) 0
    }

    # Clear all 40 board spaces
    for {set i 0} {$i < 40} {incr i} {
        set prop_owner($i)  ""
        set prop_houses($i) 0
        set prop_mort($i)   0
    }

    set houses_left 32
    set hotels_left 12
    set cur_idx 0
    set cur_phase "roll"

    say "[bold ══════ MONOPOLY STARTED ══════]"
    say "Players (turn order): [join $players {, }]"
    say "Each player starts with \$1,500. Collect \$200 when passing GO."
    say "Type [bold !mono help] or [bold !monohelp] for all commands."
    say "[bold ══════════════════════════════]"

    announce_turn [cur_player]
}

##############################################################################
# ROLLING
##############################################################################
proc Mono::cmd_roll {nick} {
    variable state
    variable cur_phase
    if {$state ne "running"} { reject "No game running. Type [bold !mono start]"; return }
    if {$nick ne [cur_player]}  { reject "$nick: It is not your turn."; return }
    if {$cur_phase ne "roll"}   { reject "$nick: You cannot roll right now (phase: $cur_phase)."; return }
    do_roll $nick
}

proc Mono::do_roll {nick} {
    variable rolled_sum
    variable last_d1
    variable last_d2
    variable pdoubles
    variable pjail
    variable pmoney
    variable ppos
    variable cur_phase
    variable board
    variable turn_timer_id

    cancel_timer turn_timer_id

    # Guard: only proceed if we are actually in roll phase.
    # turn_timeout (and any stale timer) can call do_roll while phase is
    # "buy" or "done"; without this guard those calls produce wrong-state
    # cascades that ultimately surface a dict-string-as-command crash.
    if {$cur_phase ne "roll"} return

    # Defensive: if player arrays were wiped (rehash/reload mid-game) abort cleanly.
    if {![info exists ppos($nick)] || ![info exists pmoney($nick)]} {
        say "Internal error: player state missing for $nick. Game may need !mono stop and restart."
        return
    }

    set d1 [expr {int(rand()*6)+1}]
    set d2 [expr {int(rand()*6)+1}]
    set last_d1 $d1
    set last_d2 $d2
    set total [expr {$d1+$d2}]
    set rolled_sum $total
    set is_doubles [expr {$d1 == $d2}]

    say "[bold $nick] rolled \[${d1}+${d2}=$total\]"

    # ── Jail handling ──────────────────────────────────────────────────────────
    set jail_escape_doubles 0
    if {![info exists pjail($nick)]} { set pjail($nick) 0 }
    if {$pjail($nick) > 0} {
        if {$is_doubles} {
            say "[bold $nick] rolled doubles — free from Jail!"
            set pjail($nick) 0
            set pdoubles($nick) 0
            set jail_escape_doubles 1  ;# escaping jail with doubles does NOT earn an extra turn
            # Intentionally fall through to normal move below
        } else {
            set turns_used [expr {3 - $pjail($nick) + 1}]
            incr pjail($nick) -1
            if {$pjail($nick) == 0} {
                # Third failed roll — must pay $50 then move
                say "[bold $nick] failed to roll doubles for the 3rd time — forced to pay \$50 bail and move."
                pay_bank $nick 50
                # pay_bank may trigger bankruptcy — guard before continuing
                variable state
                if {$state ne "running"} return
                # Now move normally (pjail is 0, fall through)
            } else {
                set turns_left $pjail($nick)
                say "[bold $nick] stays in Jail. Turn $turns_used of 3 used. $turns_left attempt(s) remaining. \[!mono paybail \$50 | !mono usecard\]"
                set cur_phase "done"
                finish_turn $nick
                return
            }
        }
    }

    # ── Doubles → extra turn (3 in a row = Jail) ──────────────────────────────
    # Note: jail_escape_doubles=1 means this roll freed the player from jail.
    # Official rules: rolling doubles to escape jail does NOT grant an extra turn.
    if {$is_doubles && $pjail($nick) == 0 && !$jail_escape_doubles} {
        incr pdoubles($nick)
        if {$pdoubles($nick) >= 3} {
            say "[bold $nick] rolled doubles 3 times in a row — GO TO JAIL!"
            goto_jail $nick
            finish_turn $nick
            return
        }
        say "[bold $nick] rolled doubles — gets another turn after this one."
    } elseif {!$is_doubles} {
        set pdoubles($nick) 0
    }

    # ── Move ──────────────────────────────────────────────────────────────────
    set oldpos $ppos($nick)
    set newpos [expr {($oldpos + $total) % 40}]

    # Passed GO (wrapped around the board)
    if {$newpos < $oldpos} {
        say "[bold $nick] passes GO — collect \$200!"
        collect_from_bank $nick 200
    }

    set ppos($nick) $newpos
    set space [lindex $board $newpos]
    say "[bold $nick] lands on [bold [dict get $space name]] (space $newpos)."
    land_on_space $nick $newpos $space
}

##############################################################################
# LANDING
##############################################################################
proc Mono::land_on_space {nick idx space} {
    variable cur_phase
    variable prop_owner
    variable prop_mort
    variable pmoney
    variable ppos
    variable pjail
    variable board
    variable state
    variable pis_cpu
    variable game_gen

    set type [dict get $space type]

    switch -- $type {
        go      { say "[bold $nick] is on GO."; finish_turn $nick }
        jail    { say "[bold $nick] is Just Visiting."; finish_turn $nick }
        parking { say "[bold $nick] enjoys Free Parking — no charge."; finish_turn $nick }

        gotojail {
            goto_jail $nick
            finish_turn $nick
        }

        tax {
            set amount [dict get $space tax]
            say "[bold $nick] pays [bold [dict get $space name]]: \$$amount"
            pay_bank $nick $amount
            finish_turn $nick
        }

        chance {
            draw_and_apply_chance $nick
            # finish_turn called inside apply_card
        }

        chest {
            draw_and_apply_chest $nick
        }

        railroad -
        utility  -
        prop {
            set owner $prop_owner($idx)
            if {$owner eq ""} {
                # Unowned — offer purchase
                set price [dict get $space price]
                if {[can_afford $nick $price]} {
                    say "[bold $nick] landed on unowned [bold [dict get $space name]] (price \$$price)."
                    say "Type [bold !mono buy] to purchase or [bold !mono auction] to pass."
                    set cur_phase "buy"
                    start_turn_timer
                    if {$pis_cpu($nick)} {
                        utimer 2 [list Mono::cpu_take_turn $nick $game_gen]
                    }
                } else {
                    say "[bold $nick] cannot afford [dict get $space name] (\$$price). Going to auction."
                    start_auction $nick $idx
                }
            } elseif {$owner eq $nick} {
                say "[bold $nick] owns [dict get $space name] — no charge."
                finish_turn $nick
            } elseif {$prop_mort($idx)} {
                say "[dict get $space name] is mortgaged — no rent due."
                finish_turn $nick
            } else {
                set rent [calc_rent $idx $owner]
                say "[bold $nick] owes [bold $owner] [bold \$$rent] rent on [bold [dict get $space name]]."
                transfer_money $nick $owner $rent
                # finish_turn called inside transfer_money or bankruptcy chain
                # but only if no bankruptcy occurred — guard with state check
                variable state
                if {$state eq "running"} { finish_turn $nick }
            }
        }

        default { finish_turn $nick }
    }
}

##############################################################################
# RENT
##############################################################################
proc Mono::calc_rent {idx owner} {
    variable board
    variable prop_owner
    variable prop_houses
    variable prop_mort
    variable rolled_sum
    variable advance_nearest_double

    set space  [lindex $board $idx]
    set type   [dict get $space type]
    set houses $prop_houses($idx)

    if {$type eq "railroad"} {
        set count 0
        foreach rr {5 15 25 35} {
            if {$prop_owner($rr) eq $owner && !$prop_mort($rr)} { incr count }
        }
        set base [lindex {0 25 50 100 200} $count]
        # Official rule: advance_nearest Chance card → double rent on railroads
        if {$advance_nearest_double eq "railroad"} { set base [expr {$base * 2}] }
        return $base
    }

    if {$type eq "utility"} {
        set count 0
        foreach u {12 28} {
            if {$prop_owner($u) eq $owner && !$prop_mort($u)} { incr count }
        }
        # The "nearest Utility" card always charges 10x the dice.
        if {$count == 2 || $advance_nearest_double eq "utility"} { return [expr {$rolled_sum * 10}] }
        return [expr {$rolled_sum * 4}]
    }

    # Street — check houses first
    set rent_list [dict get $space rent]
    if {$houses > 0} { return [lindex $rent_list $houses] }

    # No houses — check for color monopoly (doubles base rent)
    set group [dict get $space group]
    set grp   [group_spaces $group]
    set mono  1
    foreach s $grp {
        if {$prop_owner($s) ne $owner || $prop_mort($s)} { set mono 0; break }
    }
    return [expr {$mono ? [lindex $rent_list 0]*2 : [lindex $rent_list 0]}]
}

##############################################################################
# BUYING
##############################################################################
proc Mono::cmd_buy {nick} {
    variable state
    variable cur_phase
    variable ppos
    variable prop_owner
    variable pmoney
    variable board
    if {$state ne "running"}   { reject "No game running."; return }
    if {$nick ne [cur_player]} { reject "$nick: Not your turn."; return }
    if {$cur_phase ne "buy"}   { reject "$nick: Nothing to buy right now."; return }

    set idx   $ppos($nick)
    set space [lindex $board $idx]
    set price [dict get $space price]
    if {![can_afford $nick $price]} { reject "$nick: Cannot afford \$$price."; return }

    pay_bank $nick $price
    set prop_owner($idx) $nick
    say "[bold $nick] bought [bold [dict get $space name]] for \$$price. (Cash: \$$pmoney($nick))"
    set grp ""
    catch { set grp [dict get $space group] }
    if {$grp ne ""} { announce_monopoly $nick $grp }
    set cur_phase "done"
    finish_turn $nick
}

proc Mono::cmd_auction_pass {nick} {
    variable state
    variable cur_phase
    variable ppos
    variable turn_timer_id
    if {$state ne "running"}   { reject "No game running."; return }
    if {$nick ne [cur_player]} { reject "$nick: Not your turn."; return }
    if {$cur_phase ne "buy"}   { reject "$nick: Nothing to auction right now."; return }
    say "[bold $nick] declines to buy. Starting auction..."
    # Cancel the still-live "buy"-phase turn timer explicitly rather than
    # leaving it to expire on its own: start_auction only manages its own
    # auc_timer_id, so without this the old turn timer would keep ticking
    # (harmlessly — turn_timeout's "auction" case is a no-op — but needlessly)
    # for up to turn_secs seconds after the phase has already moved on.
    # Every other phase transition in this file cancels the timer it's
    # leaving explicitly; this one should too.
    cancel_timer turn_timer_id
    start_auction $nick $ppos($nick)
}

proc Mono::announce_monopoly {nick group} {
    variable prop_owner
    if {$group eq ""} return
    foreach s [group_spaces $group] {
        if {$prop_owner($s) ne $nick} return
    }
    say "[bold $nick] now owns the complete [bold $group] group — rent is doubled on unimproved lots!"
}

##############################################################################
# AUCTION
##############################################################################
proc Mono::start_auction {initiator idx} {
    variable auc_space
    variable auc_bids
    variable auc_timer_id
    variable cur_phase
    variable board
    variable game_gen
    cancel_timer auc_timer_id
    set auc_space $idx
    array unset auc_bids
    set cur_phase "auction"
    set name [dict get [lindex $board $idx] name]
    say "[bold AUCTION:] [bold $name] — Type [bold !mono bid <amount>] to bid. Closes in 30 seconds."
    cpu_auto_bid $idx
    set auc_timer_id [utimer 30 [list Mono::auction_close $game_gen]]
}

proc Mono::cmd_bid {nick amount} {
    variable state
    variable cur_phase
    variable auc_space
    variable auc_bids
    variable board
    variable pmoney
    variable pbankrupt
    variable players
    if {$state ne "running"}       { reject "No game running."; return }
    if {$cur_phase ne "auction"}   { reject "No auction in progress."; return }
    if {[lsearch -exact $players $nick] < 0} { reject "$nick: You are not in this game."; return }
    if {$pbankrupt($nick)}         { reject "$nick: You are bankrupt."; return }
    if {![string is integer -strict $amount] || $amount < 1} {
        reject "$nick: Bid must be a positive whole number."; return
    }
    if {$amount > $pmoney($nick)} {
        reject "$nick: You only have \$$pmoney($nick)."; return
    }
    set high [max_bid]
    if {$amount <= $high} {
        reject "$nick: Current high bid is \$$high — bid higher."; return
    }
    set auc_bids($nick) $amount
    say "[bold $nick] bids \$$amount on [bold [dict get [lindex $board $auc_space] name]]."
}

proc Mono::max_bid {} {
    variable auc_bids
    set high 0
    foreach {n b} [array get auc_bids] { if {$b > $high} { set high $b } }
    return $high
}

proc Mono::cpu_auto_bid {idx} {
    variable players
    variable pis_cpu
    variable pbankrupt
    variable pmoney
    variable auc_bids
    variable board
    set price [dict get [lindex $board $idx] price]
    foreach p $players {
        if {!$pis_cpu($p) || $pbankrupt($p)} continue
        set budget [expr {int($price * 0.75)}]
        if {$budget > $pmoney($p)} { set budget $pmoney($p) }
        if {$budget < 1} continue
        set high [max_bid]
        set bid [expr {$high + int(rand()*15) + 5}]
        if {$bid > $budget} { set bid $budget }
        if {$bid > $high} { set auc_bids($p) $bid }
    }
}

proc Mono::auction_close {gen} {
    variable auc_space
    variable auc_bids
    variable auc_timer_id
    variable cur_phase
    variable game_gen
    variable prop_owner
    variable pmoney
    variable board
    set auc_timer_id ""
    if {$gen != $game_gen}         return  ;# stale callback from old game
    if {$cur_phase ne "auction"}   return

    # Only bids the bidder can still pay: cash can drop during the auction
    # (building, unmortgaging), and quitters / the bankrupt are out.
    variable pbankrupt
    set winner ""; set high 0
    foreach {n b} [array get auc_bids] {
        if {![info exists pbankrupt($n)] || $pbankrupt($n) || $b > $pmoney($n)} continue
        if {$b > $high} { set high $b; set winner $n }
    }

    set name [dict get [lindex $board $auc_space] name]
    if {$winner eq ""} {
        say "No bids — [bold $name] stays with the bank."
    } else {
        pay_bank $winner $high
        set prop_owner($auc_space) $winner
        say "[bold $winner] wins the auction for [bold $name] at \$$high! (Cash: \$$pmoney($winner))"
        set grp ""
        catch { set grp [dict get [lindex $board $auc_space] group] }
        if {$grp ne ""} { announce_monopoly $winner $grp }
    }
    set cur_phase "done"
    finish_turn [cur_player]
}

##############################################################################
# BUILDING HOUSES / HOTELS
##############################################################################
proc Mono::cmd_build {nick prop_name} {
    variable state
    variable players
    variable board
    variable prop_owner
    variable prop_houses
    variable prop_mort
    variable pmoney
    variable houses_left
    variable hotels_left
    variable pbankrupt
    if {$state ne "running"}  { reject "No game running."; return }
    if {[lsearch -exact $players $nick] < 0} { reject "$nick: You are not in this game."; return }
    if {$pbankrupt($nick)}    { reject "$nick: You are bankrupt."; return }

    set idx [find_prop $prop_name $nick]
    if {$idx < 0} { reject "$nick: You don't own a property matching \"$prop_name\"."; return }

    set space [lindex $board $idx]
    set group ""
    catch { set group [dict get $space group] }
    if {$group eq "" || [dict get $space type] in {railroad utility}} {
        reject "$nick: Cannot build on that type."; return
    }

    # Must own complete group, all unmortgaged
    set grp [group_spaces $group]
    foreach s $grp {
        if {$prop_owner($s) ne $nick} {
            reject "$nick: Must own the complete [bold $group] color group to build."; return
        }
        if {$prop_mort($s)} {
            reject "$nick: Unmortgage all properties in the group first."; return
        }
    }

    # Even-building rule: can't build here if any other in group has fewer houses
    set this_h $prop_houses($idx)
    foreach s $grp {
        if {$prop_houses($s) < $this_h} {
            reject "$nick: Build evenly — [bold [dict get [lindex $board $s] name]] has fewer houses."; return
        }
    }

    set hcost [dict get $space hcost]
    if {![can_afford $nick $hcost]} {
        reject "$nick: Cannot afford \$$hcost for a house/hotel."; return
    }

    if {$this_h == 5} {
        reject "$nick: [bold [dict get $space name]] already has a hotel."; return
    } elseif {$this_h == 4} {
        if {$hotels_left == 0} { reject "No hotels left in the bank."; return }
        pay_bank $nick $hcost
        set prop_houses($idx) 5
        incr houses_left 4
        incr hotels_left -1
        say "[bold $nick] built a [bold HOTEL] on [bold [dict get $space name]]! (\$$hcost) \U0001F3E8"
    } else {
        if {$houses_left == 0} { reject "No houses left in the bank."; return }
        pay_bank $nick $hcost
        incr prop_houses($idx)
        incr houses_left -1
        set nh $prop_houses($idx)
        say "[bold $nick] built house #$nh on [bold [dict get $space name]]! (\$$hcost)"
    }
}

##############################################################################
# SELLING BUILDINGS
##############################################################################
proc Mono::cmd_sell_building {nick prop_name} {
    variable state
    variable players
    variable board
    variable prop_owner
    variable prop_houses
    variable pmoney
    variable houses_left
    variable hotels_left
    variable pbankrupt
    if {$state ne "running"} { reject "No game running."; return }
    if {[lsearch -exact $players $nick] < 0} { reject "$nick: You are not in this game."; return }
    if {$pbankrupt($nick)}   { reject "$nick: You are bankrupt."; return }

    set idx [find_prop $prop_name $nick]
    if {$idx < 0} { reject "$nick: Property not found in your holdings."; return }

    set space [lindex $board $idx]
    set h     $prop_houses($idx)
    if {$h == 0} { reject "$nick: No buildings on [dict get $space name]."; return }

    # Even-building rule applies to selling too
    set group ""
    catch { set group [dict get $space group] }
    set grp [if {$group ne ""} { group_spaces $group } else { list }]
    foreach s $grp {
        if {$prop_houses($s) > $h} {
            reject "$nick: Sell evenly — [bold [dict get [lindex $board $s] name]] has more buildings."; return
        }
    }

    set refund [expr {[dict get $space hcost]/2}]
    if {$h == 5} {
        # Hotel → back to 4 houses; if the bank can't supply them, the whole
        # lot (hotel + 4 houses) is sold.
        if {$houses_left >= 4} {
            set prop_houses($idx) 4
            incr houses_left -4
        } else {
            set prop_houses($idx) 0
            set refund [expr {$refund * 5}]
        }
        incr hotels_left
        say "[bold $nick] sold hotel on [bold [dict get $space name]] for \$$refund."
    } else {
        incr prop_houses($idx) -1
        incr houses_left
        say "[bold $nick] sold a house on [bold [dict get $space name]] for \$$refund."
    }
    collect_from_bank $nick $refund
}

##############################################################################
# MORTGAGES
##############################################################################
proc Mono::cmd_mortgage {nick prop_name} {
    variable state
    variable players
    variable board
    variable prop_owner
    variable prop_houses
    variable prop_mort
    variable pbankrupt
    if {$state ne "running"} { reject "No game running."; return }
    if {[lsearch -exact $players $nick] < 0} { reject "$nick: You are not in this game."; return }
    if {$pbankrupt($nick)}   { reject "$nick: You are bankrupt."; return }

    set idx [find_prop $prop_name $nick]
    if {$idx < 0} { reject "$nick: Property not found."; return }
    if {$prop_mort($idx)} { reject "$nick: Already mortgaged."; return }

    # Check no buildings on the group (only applies to color groups)
    set group ""
    catch { set group [dict get [lindex $board $idx] group] }
    foreach s [group_spaces $group] {
        if {$prop_houses($s) > 0} {
            reject "$nick: Sell all buildings on the [bold $group] group first."; return
        }
    }

    set val [dict get [lindex $board $idx] mort]
    set prop_mort($idx) 1
    collect_from_bank $nick $val
    say "[bold $nick] mortgaged [bold [dict get [lindex $board $idx] name]] for \$$val."
}

proc Mono::cmd_unmortgage {nick prop_name} {
    variable state
    variable players
    variable board
    variable prop_owner
    variable prop_mort
    variable pmoney
    variable pbankrupt
    if {$state ne "running"} { reject "No game running."; return }
    if {[lsearch -exact $players $nick] < 0} { reject "$nick: You are not in this game."; return }
    if {$pbankrupt($nick)}   { reject "$nick: You are bankrupt."; return }

    set idx [find_prop $prop_name $nick]
    if {$idx < 0} { reject "$nick: Property not found."; return }
    if {!$prop_mort($idx)} { reject "$nick: Not mortgaged."; return }

    set cost [expr {int([dict get [lindex $board $idx] mort] * 1.1)}]
    if {![can_afford $nick $cost]} {
        reject "$nick: Need \$$cost to unmortgage (value + 10% interest)."; return
    }
    pay_bank $nick $cost
    set prop_mort($idx) 0
    say "[bold $nick] unmortgaged [bold [dict get [lindex $board $idx] name]] for \$$cost."
}

##############################################################################
# TRADING
##############################################################################
proc Mono::cmd_trade {nick target give_name recv_name {cash 0}} {
    variable state
    variable players
    variable pbankrupt
    variable board
    variable prop_owner
    variable prop_houses
    variable trade_from
    variable trade_to
    variable trade_give
    variable trade_recv
    variable trade_cash
    variable pmoney

    if {$state ne "running"} { reject "No game running."; return }
    if {[lsearch -exact $players $nick] < 0} { reject "$nick: You are not in this game."; return }
    if {$nick eq $target}    { reject "Cannot trade with yourself."; return }
    if {[lsearch -exact $players $target] < 0} { reject "$nick: $target is not in the game."; return }
    if {$pbankrupt($nick) || $pbankrupt($target)} { reject "Cannot trade with a bankrupt player."; return }
    # BUG FIX: there is only one pending-trade slot (trade_from/trade_to/...),
    # not one per pair. Without this guard, a second "!mono trade" from anyone
    # silently overwrites an still-open offer -- the original proposer and
    # recipient are left waiting on an offer that quietly no longer exists,
    # with no cancellation message and no way to tell. Block a new proposal
    # while one is outstanding (except the original proposer re-proposing,
    # which effectively replaces/updates their own offer) so the offer is
    # only ever cleared by an explicit accept/decline or a fresh one from the
    # same proposer.
    variable trade_time
    if {$trade_from ne "" && ([unixtime] - $trade_time > 120 ||
            $pbankrupt($trade_from) || $pbankrupt($trade_to))} {
        set trade_from ""
    }
    if {$trade_from ne "" && $trade_from ne $nick} {
        reject "$nick: $trade_from has a pending trade offer to $trade_to -- wait for it to resolve first."
        return
    }

    set give_idx [find_prop $give_name $nick]
    set recv_idx [find_prop $recv_name $target]
    if {$give_idx < 0} { reject "$nick: You don't own \"$give_name\"."; return }
    if {$recv_idx < 0} { reject "$nick: $target doesn't own \"$recv_name\"."; return }
    if {$prop_houses($give_idx) > 0 || $prop_houses($recv_idx) > 0} {
        reject "Remove all buildings from traded properties before trading."; return
    }

    if {![string is integer -strict $cash]} { set cash 0 }
    set trade_time [unixtime]
    set trade_from $nick
    set trade_to   $target
    set trade_give $give_idx
    set trade_recv $recv_idx
    set trade_cash $cash

    set cash_str ""
    if {$cash > 0} { set cash_str " + \$$cash cash from [bold $nick]" }
    if {$cash < 0} { set cash_str " + \$[expr {abs($cash)}] cash from [bold $target]" }

    set gn [dict get [lindex $board $give_idx] name]
    set rn [dict get [lindex $board $recv_idx] name]
    say "[bold $nick] → [bold $target]: Trade [bold $gn] for [bold $rn]$cash_str"
    say "[bold $target]: Type [bold !mono accept] or [bold !mono decline]."
}

proc Mono::cmd_accept {nick} {
    variable trade_from
    variable trade_to
    variable trade_give
    variable trade_recv
    variable trade_cash
    variable state
    variable prop_owner
    variable prop_houses
    variable pmoney
    variable board
    if {$state ne "running"} return
    if {$nick ne $trade_to || $trade_from eq ""} { reject "$nick: No pending trade for you."; return }

    # Verify both properties still belong to original owners
    if {$prop_owner($trade_give) ne $trade_from} {
        say "Trade cancelled — [bold $trade_from] no longer owns [dict get [lindex $board $trade_give] name]."
        set trade_from ""; return
    }
    if {$prop_owner($trade_recv) ne $trade_to} {
        say "Trade cancelled — [bold $trade_to] no longer owns [dict get [lindex $board $trade_recv] name]."
        set trade_from ""; return
    }
    # Re-check for buildings, not just ownership: cmd_trade only checked this
    # at proposal time, and building isn't turn-restricted, so either owner
    # could build a house on their side of the trade in the window between
    # the proposal and this accept. Without re-checking here, a housed
    # property could change hands still carrying its houses — leaving a
    # non-monopoly owner holding buildings the rest of this file assumes
    # can't exist outside a complete, unmortgaged color group.
    if {$prop_houses($trade_give) > 0 || $prop_houses($trade_recv) > 0} {
        say "Trade cancelled — a house/hotel was built on one of the properties since the offer."
        set trade_from ""; return
    }
    if {$trade_cash > 0 && $pmoney($trade_from) < $trade_cash} {
        say "[bold $trade_from] no longer has \$$trade_cash. Trade cancelled."
        set trade_from ""; return
    }
    if {$trade_cash < 0 && $pmoney($trade_to) < [expr {abs($trade_cash)}]} {
        say "[bold $trade_to] no longer has \$[expr {abs($trade_cash)}]. Trade cancelled."
        set trade_from ""; return
    }

    set prop_owner($trade_give) $trade_to
    set prop_owner($trade_recv) $trade_from
    if {$trade_cash > 0} {
        incr pmoney($trade_from) -$trade_cash
        incr pmoney($trade_to)    $trade_cash
    } elseif {$trade_cash < 0} {
        set a [expr {abs($trade_cash)}]
        incr pmoney($trade_to)   -$a
        incr pmoney($trade_from)  $a
    }
    set gn [dict get [lindex $board $trade_give] name]
    set rn [dict get [lindex $board $trade_recv] name]
    say "[bold TRADE COMPLETE:] [bold $trade_from] ↔ [bold $trade_to]: [bold $gn] ↔ [bold $rn]"
    set trade_from ""
}

proc Mono::cmd_decline {nick} {
    variable trade_from
    variable trade_to
    if {$nick ne $trade_to || $trade_from eq ""} { reject "$nick: No pending trade for you."; return }
    say "[bold $nick] declined the trade from [bold $trade_from]."
    set trade_from ""
}

##############################################################################
# JAIL
##############################################################################
proc Mono::goto_jail {nick} {
    variable ppos
    variable pjail
    variable pdoubles
    say "[bold $nick] goes to JAIL! Do not pass GO, do not collect \$200."
    set ppos($nick)    10
    set pjail($nick)   3   ;# 3 rolls allowed before forced bail
    set pdoubles($nick) 0
}

proc Mono::cmd_paybail {nick} {
    variable state
    variable pjail
    variable pmoney
    variable cur_phase
    if {$state ne "running"} return
    if {$nick ne [cur_player]} { reject "$nick: Not your turn."; return }
    if {$pjail($nick) == 0}    { reject "$nick: You're not in jail."; return }
    if {![can_afford $nick 50]} { reject "$nick: Cannot afford \$50 bail."; return }
    pay_bank $nick 50
    set pjail($nick) 0
    set cur_phase "roll"
    say "[bold $nick] paid \$50 bail and is free! Now roll: [bold !mono roll]"
    start_turn_timer
    variable pis_cpu
    variable game_gen
    if {$pis_cpu($nick)} { utimer 2 [list Mono::cpu_take_turn $nick $game_gen] }
}

proc Mono::cmd_usecard {nick} {
    variable state
    variable pjail
    variable pjailcard
    variable cur_phase
    if {$state ne "running"} return
    if {$nick ne [cur_player]}   { reject "$nick: Not your turn."; return }
    if {$pjail($nick) == 0}      { reject "$nick: You're not in jail."; return }
    if {!$pjailcard($nick)}      { reject "$nick: You don't have a Get Out of Jail Free card."; return }
    set pjailcard($nick) 0
    set pjail($nick) 0
    set cur_phase "roll"
    say "[bold $nick] used their Get Out of Jail Free card! Now roll: [bold !mono roll]"
    start_turn_timer
    variable pis_cpu
    variable game_gen
    if {$pis_cpu($nick)} { utimer 2 [list Mono::cpu_take_turn $nick $game_gen] }
}

##############################################################################
# CHANCE & COMMUNITY CHEST
##############################################################################
proc Mono::draw_and_apply_chance {nick} {
    set card [draw_chance]
    say "[bold $nick] draws CHANCE: \"[lindex $card 0]\""
    apply_card $nick [lindex $card 1] [lindex $card 2]
}

proc Mono::draw_and_apply_chest {nick} {
    set card [draw_chest]
    say "[bold $nick] draws COMMUNITY CHEST: \"[lindex $card 0]\""
    apply_card $nick [lindex $card 1] [lindex $card 2]
}

proc Mono::apply_card {nick action arg} {
    variable ppos
    variable pjail
    variable pjailcard
    variable pmoney
    variable board
    variable players
    variable pbankrupt
    variable state

    switch -- $action {
        advance_to {
            set old $ppos($nick)
            set ppos($nick) $arg
            # Collect $200 if:
            #   - advancing to GO (arg=0): always collect
            #   - advancing to a lower-numbered space (arg < old): passed GO going forward
            # "Go Back 3 Spaces" uses go_back action, not advance_to, so no conflict.
            # All advance_to targets in the standard deck are forward moves or GO itself.
            if {$arg == 0 || $arg < $old} {
                say "[bold $nick] passes GO — collect \$200!"
                collect_from_bank $nick 200
            }
            say "[bold $nick] moves to [bold [dict get [lindex $board $arg] name]]."
            land_on_space $nick $arg [lindex $board $arg]
            return
        }
        advance_nearest {
            set cur $ppos($nick)
            set targets [if {$arg eq "railroad"} { list 5 15 25 35 } else { list 12 28 }]
            set nearest -1; set min_d 41
            foreach t $targets {
                set d [expr {($t - $cur + 40) % 40}]
                if {$d > 0 && $d < $min_d} { set min_d $d; set nearest $t }
            }
            if {$nearest < 0} { finish_turn $nick; return }
            if {$nearest < $cur} {
                say "[bold $nick] passes GO — collect \$200!"; collect_from_bank $nick 200
            }
            set ppos($nick) $nearest
            say "[bold $nick] moves to nearest [bold [dict get [lindex $board $nearest] name]]."
            # Official rule: advance_nearest railroad card → pay double rent if owned.
            variable advance_nearest_double
            set advance_nearest_double $arg
            set rc [catch {land_on_space $nick $nearest [lindex $board $nearest]} err opts]
            set advance_nearest_double ""
            if {$rc} { return -options $opts $err }
            return
        }
        go_back {
            set ppos($nick) [expr {($ppos($nick) - $arg + 40) % 40}]
            set idx $ppos($nick)
            say "[bold $nick] moves back $arg to [bold [dict get [lindex $board $idx] name]]."
            land_on_space $nick $idx [lindex $board $idx]
            return
        }
        collect      { collect_from_bank $nick $arg }
        pay          { pay_bank $nick $arg }
        goojf        {
            set pjailcard($nick) 1
            say "[bold $nick] keeps the Get Out of Jail Free card."
        }
        goto_jail    { goto_jail $nick; finish_turn $nick; return }
        repairs {
            variable prop_houses
            variable prop_owner
            set total 0
            for {set i 0} {$i < 40} {incr i} {
                if {$prop_owner($i) ne $nick} continue
                set h $prop_houses($i)
                if     {$h == 5}     { incr total 100 } \
                elseif {$h  > 0}     { incr total [expr {$h*25}] }
            }
            if {$total > 0} { say "[bold $nick] pays \$$total in repair costs."; pay_bank $nick $total } \
            else             { say "[bold $nick] has no buildings — no repairs due." }
        }
        repairs2 {
            variable prop_houses
            variable prop_owner
            set total 0
            for {set i 0} {$i < 40} {incr i} {
                if {$prop_owner($i) ne $nick} continue
                set h $prop_houses($i)
                if     {$h == 5}     { incr total 115 } \
                elseif {$h  > 0}     { incr total [expr {$h*40}] }
            }
            if {$total > 0} { say "[bold $nick] pays \$$total in street repairs."; pay_bank $nick $total } \
            else             { say "[bold $nick] has no buildings — no repairs due." }
        }
        pay_each {
            foreach p [active_players] {
                if {$p eq $nick} continue
                say "[bold $nick] pays [bold $p] \$$arg."
                transfer_money $nick $p $arg
                if {$state ne "running"} return
                if {$pbankrupt($nick)} break
            }
        }
        collect_each {
            foreach p [active_players] {
                if {$p eq $nick} continue
                say "[bold $p] pays [bold $nick] \$$arg."
                transfer_money $p $nick $arg
                if {$state ne "running"} return
            }
        }
    }
    if {$state eq "running"} { finish_turn $nick }
}

##############################################################################
# MONEY MECHANICS
##############################################################################
proc Mono::can_afford {nick amount} {
    variable pmoney
    return [expr {$pmoney($nick) >= $amount}]
}

proc Mono::pay_bank {nick amount} {
    variable pmoney
    variable state
    if {$pmoney($nick) >= $amount} {
        incr pmoney($nick) -$amount
    } else {
        force_liquidate $nick $amount ""
    }
}

proc Mono::collect_from_bank {nick amount} {
    variable pmoney
    incr pmoney($nick) $amount
}

proc Mono::transfer_money {from to amount} {
    variable pmoney
    variable state
    if {$pmoney($from) >= $amount} {
        incr pmoney($from) -$amount
        incr pmoney($to)    $amount
    } else {
        # Partial: give what they have first, then liquidate the rest
        set partial $pmoney($from)
        set remain  [expr {$amount - $partial}]
        incr pmoney($to) $partial
        set pmoney($from) 0
        force_liquidate $from $remain $to
    }
}

##############################################################################
# BANKRUPTCY / LIQUIDATION
##############################################################################
proc Mono::force_liquidate {nick owed creditor} {
    variable pmoney
    variable prop_owner
    variable prop_houses
    variable prop_mort
    variable board
    variable houses_left
    variable hotels_left
    variable state

    say "[bold $nick] owes \$$owed but only has \$$pmoney($nick) — must liquidate!"

    # 1. Sell all buildings at half price
    for {set i 0} {$i < 40} {incr i} {
        if {$prop_owner($i) ne $nick} continue
        set h $prop_houses($i)
        if {$h == 0} continue
        set refund [expr {[dict get [lindex $board $i] hcost]/2}]
        if {$h == 5} {
            incr hotels_left
            # A hotel is worth 5 buildings; the 4 houses it replaced were
            # already returned to the bank when it was built.
            incr pmoney($nick) [expr {$refund * 5}]
        } else {
            incr pmoney($nick) [expr {$refund * $h}]
            incr houses_left $h
        }
        set prop_houses($i) 0
    }
    if {$pmoney($nick) >= $owed} {
        incr pmoney($nick) -$owed
        if {$creditor ne ""} { incr pmoney($creditor) $owed }
        say "[bold $nick] sold buildings and settled the debt."
        return
    }

    # 2. Mortgage all unimproved properties
    for {set i 0} {$i < 40} {incr i} {
        if {$prop_owner($i) ne $nick || $prop_mort($i)} continue
        set mv [dict get [lindex $board $i] mort]
        set prop_mort($i) 1
        incr pmoney($nick) $mv
        if {$pmoney($nick) >= $owed} break
    }
    if {$pmoney($nick) >= $owed} {
        incr pmoney($nick) -$owed
        if {$creditor ne ""} { incr pmoney($creditor) $owed }
        say "[bold $nick] mortgaged properties and settled the debt."
        return
    }

    # 3. Still can't pay — bankrupt
    declare_bankrupt $nick $creditor
}

proc Mono::declare_bankrupt {nick creditor} {
    variable prop_owner
    variable prop_mort
    variable prop_houses
    variable houses_left
    variable hotels_left
    variable pmoney
    variable pbankrupt
    variable board
    variable state

    set pbankrupt($nick) 1
    say "[bold $nick] is [bold BANKRUPT] and eliminated from the game!"
    variable trade_from
    variable trade_to
    if {$nick eq $trade_from || $nick eq $trade_to} { set trade_from "" }

    if {$creditor ne ""} {
        for {set i 0} {$i < 40} {incr i} {
            if {$prop_owner($i) eq $nick} { set prop_owner($i) $creditor }
        }
        incr pmoney($creditor) $pmoney($nick)
        say "All [bold $nick]'s assets go to [bold $creditor]."
    } else {
        # Properties revert to the bank. Any houses/hotels still standing must
        # be returned to the bank's supply here too (BUG FIX): callers of this
        # proc other than force_liquidate — e.g. !mono quit via cmd_quit — skip
        # the building-sale step entirely, so without this the houses/hotels
        # stayed permanently "checked out" (houses_left/hotels_left never
        # incremented back) even though the property itself became unowned,
        # eventually starving the bank's supply for the rest of the game.
        for {set i 0} {$i < 40} {incr i} {
            if {$prop_owner($i) ne $nick} continue
            set h $prop_houses($i)
            if {$h == 5} {
                incr hotels_left
                incr houses_left 4
            } elseif {$h > 0} {
                incr houses_left $h
            }
            set prop_owner($i)  ""
            set prop_mort($i)   0
            set prop_houses($i) 0
        }
        say "[bold $nick]'s properties return to the bank."
    }
    set pmoney($nick) 0

    # Only check game over — do NOT call advance_turn here.
    # The turn flow (finish_turn → advance_turn) that called the code path leading here
    # will handle advancing to the next player naturally.
    # Calling advance_turn here would cause a double-advance.
    check_game_over
}

##############################################################################
# TURN FLOW
##############################################################################
proc Mono::finish_turn {nick} {
    variable cur_phase
    variable pdoubles
    variable pjail
    variable pbankrupt
    variable state
    variable pis_cpu
    variable game_gen
    if {$state ne "running"} return

    # Rolled doubles and not in jail → extra turn.
    # A player who went bankrupt on this roll (e.g. couldn't pay rent/tax after
    # rolling doubles) must NOT get an extra turn — fall through to advance_turn,
    # which skips bankrupt players.
    if {$pdoubles($nick) > 0 && $pjail($nick) == 0 && !$pbankrupt($nick)} {
        set cur_phase "roll"
        say "[bold $nick] rolled doubles — take another turn! Type [bold !mono roll]"
        start_turn_timer
        if {$pis_cpu($nick)} {
            utimer 3 [list Mono::cpu_take_turn $nick $game_gen]
        }
        return
    }
    set cur_phase "done"
    advance_turn
}

##############################################################################
# STATUS
##############################################################################
proc Mono::cmd_status {nick} {
    variable state
    variable players
    variable pmoney
    variable ppos
    variable pjail
    variable pbankrupt
    variable board
    variable prop_owner
    variable prop_houses
    variable prop_mort
    if {$state eq "idle"}  { to_player $nick "No game running. Type [bold !mono start]"; return }
    if {$state eq "lobby"} { to_player $nick "Lobby open — [llength $players] player(s): [join $players {, }]"; return }

    to_player $nick "[bold ── MONOPOLY STATUS ──]"
    foreach p $players {
        if {$pbankrupt($p)} { to_player $nick "  $p: [bold BANKRUPT]"; continue }
        set jstr [expr {[info exists pjail($p)] && $pjail($p) > 0 ? " \[JAIL, $pjail($p) roll(s) left\]" : ""}]
        set cur  [expr {$p eq [cur_player] ? " ← YOUR TURN" : ""}]
        to_player $nick "  [bold $p]: \$$pmoney($p) — [dict get [lindex $board $ppos($p)] name]$jstr$cur"
    }
    to_player $nick "[bold ── PROPERTIES ──]"
    set any 0
    for {set i 0} {$i < 40} {incr i} {
        if {$prop_owner($i) eq ""} continue
        set s [lindex $board $i]
        if {[dict get $s type] ni {prop railroad utility}} continue
        set any 1
        set hstr [expr {$prop_houses($i)==5 ? " \[HOTEL\]" : ($prop_houses($i)>0 ? " \[$prop_houses($i)H\]" : "")}]
        set mstr [expr {$prop_mort($i) ? " \[MORT\]" : ""}]
        to_player $nick "  [dict get $s name]$hstr$mstr — $prop_owner($i)"
    }
    if {!$any} { to_player $nick "  (no properties owned yet)" }
}

proc Mono::cmd_props {nick {target ""}} {
    variable state
    variable players
    variable pbankrupt
    variable prop_owner
    variable prop_houses
    variable prop_mort
    variable board
    variable pmoney
    variable pjail
    if {$state ne "running"} { to_player $nick "No game running."; return }
    if {$target eq ""}       { set target $nick }
    if {[lsearch -exact $players $target] < 0} { to_player $nick "$target is not in this game."; return }
    if {$pbankrupt($target)} { to_player $nick "$target is bankrupt."; return }

    set jstr [expr {[info exists pjail($target)] && $pjail($target) > 0 ? " \[IN JAIL\]" : ""}]
    to_player $nick "[bold $target]'s holdings — Cash: \$$pmoney($target)$jstr"
    set any 0
    for {set i 0} {$i < 40} {incr i} {
        if {$prop_owner($i) ne $target} continue
        set s [lindex $board $i]
        if {[dict get $s type] ni {prop railroad utility}} continue
        set any 1
        set hstr [expr {$prop_houses($i)==5 ? " \[HOTEL\]" : ($prop_houses($i)>0 ? " \[$prop_houses($i) house(s)\]" : "")}]
        set mstr [expr {$prop_mort($i) ? " \[MORTGAGED\]" : ""}]
        set grpstr ""
        catch { set grpstr [dict get $s group] }
        set grpdisp [expr {$grpstr ne "" ? "  group:$grpstr" : ""}]
        to_player $nick "  [bold [dict get $s name]] (\$[dict get $s price])$grpdisp$hstr$mstr"
    }
    if {!$any} { to_player $nick "  (no properties)" }
}

##############################################################################
# QUITTING / ENDING
##############################################################################
proc Mono::cmd_quit {nick} {
    variable state
    variable players
    variable pbankrupt
    variable pis_cpu
    if {$state eq "lobby"} {
        set i [lsearch -exact $players $nick]
        if {$i < 0} { reject "$nick: You're not in the lobby."; return }
        set players [lreplace $players $i $i]
        unset -nocomplain pis_cpu($nick)
        say "[bold $nick] left the lobby. ([llength $players] player(s))"
        if {![llength $players]} { say "Lobby empty. Game cancelled."; end_game }
        return
    }
    if {$state ne "running"} return
    if {[lsearch -exact $players $nick] < 0} { reject "$nick: Not in this game."; return }
    if {$pbankrupt($nick)} { reject "$nick: Already bankrupt."; return }

    # Remember whether the quitter is the current player BEFORE calling
    # declare_bankrupt, which sets pbankrupt and may call check_game_over.
    set was_current [expr {$nick eq [cur_player]}]

    say "[bold $nick] quits — declared bankrupt."
    declare_bankrupt $nick ""

    # declare_bankrupt deliberately does NOT call advance_turn because every
    # other caller (rent path via land_on_space) already has finish_turn in
    # the call chain.  cmd_quit does NOT go through that chain, so if the
    # quitter was the current player we must advance the turn ourselves or
    # the game stalls with no one's turn ever announced (BUG FIX).
    variable state
    if {$state ne "running"} return
    set humans 0
    foreach p [active_players] { if {!$pis_cpu($p)} { incr humans } }
    if {!$humans} {
        cpu_only_game_over
        return
    }
    if {$was_current} {
        advance_turn
    }
}

# Last human left: CPUs could otherwise play each other forever. The CPU with
# the highest net worth (cash + property and building value) wins.
proc Mono::cpu_only_game_over {} {
    variable pmoney
    variable prop_owner
    variable prop_houses
    variable prop_mort
    variable board
    set best ""; set bestv -1
    foreach p [active_players] {
        set worth $pmoney($p)
        for {set i 0} {$i < 40} {incr i} {
            if {$prop_owner($i) ne $p} continue
            set s [lindex $board $i]
            incr worth [expr {$prop_mort($i) ? 0 : [dict get $s mort]}]
            if {$prop_houses($i) > 0} { incr worth [expr {$prop_houses($i) * [dict get $s hcost] / 2}] }
        }
        if {$worth > $bestv} { set bestv $worth; set best $p }
    }
    say "[bold GAME OVER!] No human players are left. [bold $best] wins with a net worth of \$$bestv."
    end_game
}

proc Mono::cmd_end {nick hand} {
    variable channel
    if {![matchattr $hand mno|mno $channel] && ![isop $nick $channel]} { reject "$nick: Ops only."; return }
    # 1. Stop the game first: bump game_gen + init_state. This kills tracked
    #    timers and makes every in-flight cpu_take_turn utimer no-op on its gen
    #    check, so NO new game lines are generated after this point.
    end_game
    # 2. Flush Eggdrop's outgoing queues. The CPU turn chain queues putserv
    #    lines faster than the server queue drains (flood protection ~1 line/2s),
    #    so a backlog builds up. Without this flush those stale roll/buy/turn
    #    lines keep dribbling out for many seconds AFTER the game has already
    #    stopped — which is exactly why "!mono stop" looked like it didn't stop
    #    the game immediately. clearqueue drops that backlog.
    catch {clearqueue all}
    # 3. Announce via putquick so it jumps the queue and shows up right away.
    putquick "PRIVMSG $channel :[bold $nick] (op) force-ended the game."
    putquick "PRIVMSG $channel :Game ended. Type [bold !mono start] for a new game."
}

proc Mono::end_game {} {
    variable game_gen
    incr game_gen  ;# invalidate all in-flight utimer callbacks before init_state kills timers
    init_state
}

##############################################################################
# CPU AI
##############################################################################
proc Mono::cpu_take_turn {nick gen} {
    variable state
    variable cur_phase
    variable pis_cpu
    variable pbankrupt
    variable game_gen
    # Sanity: nick must be a plain word, not a dict or multi-token string
    # (plain_word, NOT [llength] — llength throws on legal brace-y nicks).
    if {![plain_word $nick]} {
        return
    }
    if {$state ne "running"}       return
    if {$gen != $game_gen}         return  ;# stale callback from old game
    if {$nick ne [cur_player]}     return
    if {!$pis_cpu($nick)}          return
    if {$pbankrupt($nick)}         return

    switch -- $cur_phase {
        roll {
            variable pjail
            variable pmoney
            variable pjailcard
            # Use Get Out of Jail Free card if available.
            # cmd_usecard / cmd_paybail each schedule a new cpu_take_turn utimer
            # for the roll phase, so return after calling them — falling through
            # to do_roll would cause a double-roll on the same turn (BUG FIX).
            if {$pjail($nick) > 0 && $pjailcard($nick)} {
                cmd_usecard $nick
                return
            } elseif {$pjail($nick) > 0 && $pmoney($nick) > 300} {
                # Pay bail if flush with cash
                cmd_paybail $nick
                return
            }
            # Building is allowed any time; do it before rolling. (The "done"
            # branch below is never reached for CPUs, so they never built.)
            cpu_build_phase $nick
            do_roll $nick
        }
        buy {
            variable ppos
            variable board
            variable pmoney
            set idx   $ppos($nick)
            set space [lindex $board $idx]
            set price [dict get $space price]
            # Buy if we'd still have more than $300 left
            if {$pmoney($nick) - $price > 300} {
                cmd_buy $nick
            } else {
                cmd_auction_pass $nick
            }
        }
        auction {
            # Already bid via cpu_auto_bid; nothing to do mid-auction
        }
        done {
            advance_turn
        }
    }
}

proc Mono::cpu_build_phase {nick} {
    variable board
    variable prop_owner
    variable prop_houses
    variable prop_mort
    variable pmoney
    variable houses_left
    variable hotels_left

    foreach group {orange red yellow pink lblue green dblue brown} {
        set grp [group_spaces $group]
        set own_all 1
        foreach s $grp {
            if {$prop_owner($s) ne $nick || $prop_mort($s)} { set own_all 0; break }
        }
        if {!$own_all} continue

        # Find min houses in group → build there
        set min_h 5
        foreach s $grp { if {$prop_houses($s) < $min_h} { set min_h $prop_houses($s) } }
        if {$min_h >= 5} continue

        foreach s $grp {
            if {$prop_houses($s) != $min_h} continue
            set hcost [dict get [lindex $board $s] hcost]
            # Only build if cash stays above $400
            if {$pmoney($nick) - $hcost < 400} continue
            if {$min_h == 4 && $hotels_left == 0} continue
            if {$min_h < 4 && $houses_left == 0} continue
            cmd_build $nick [dict get [lindex $board $s] name]
            return
        }
    }
}

##############################################################################
# UTILITY HELPERS
##############################################################################
proc Mono::find_prop {name owner} {
    variable board
    variable prop_owner
    set q [string tolower [string trim $name]]
    if {$q eq ""} { return -1 }
    # Escape glob metacharacters (backslash first) so user input is matched
    # as a literal substring — raw *, ?, [, ] in pattern position otherwise
    # act as wildcards/char classes. Same treatment as the poems bot.
    set q [string map {\\ \\\\ * \\* ? \\? [ \\[ ] \\]} $q]
    for {set i 0} {$i < 40} {incr i} {
        if {$prop_owner($i) ne $owner} continue
        set s [lindex $board $i]
        if {[dict get $s type] ni {prop railroad utility}} continue
        if {[string match "*${q}*" [string tolower [dict get $s name]]]} { return $i }
    }
    return -1
}

##############################################################################
# HELP
##############################################################################
proc Mono::cmd_help {nick {topic ""}} {
    switch -- [string tolower [string trim $topic]] {
        start -
        join -
        lobby {
            to_player $nick "[bold MONOPOLY - start/join:] [bold !mono start] opens a 30-second join lobby (up to 4 players). [bold !mono join] takes an open seat. CPU fills any empty seats when the lobby closes."
        }
        roll -
        buy -
        auction -
        bid {
            to_player $nick "[bold MONOPOLY - turn:] [bold !mono roll] rolls the dice on your turn. Landing on an unowned property offers [bold !mono buy]; passing triggers [bold !mono auction], where players use [bold !mono bid <amount>] to bid."
        }
        build -
        sell {
            to_player $nick "[bold MONOPOLY - building:] [bold !mono build <prop>] builds a house/hotel (partial name OK). [bold !mono sell <prop>] sells a house/hotel back at half price."
        }
        mortgage -
        unmortgage {
            to_player $nick "[bold MONOPOLY - mortgage:] [bold !mono mortgage <prop>] mortgages an unimproved property for cash. [bold !mono unmortgage <prop>] lifts a mortgage (value + 10% interest)."
        }
        trade -
        accept -
        decline {
            to_player $nick "[bold MONOPOLY - trade:] [bold !mono trade <nick> <give>|<receive>\[|cash\]] proposes a trade. The other player answers with [bold !mono accept] or [bold !mono decline]."
        }
        usecard -
        paybail -
        jail {
            to_player $nick "[bold MONOPOLY - jail:] [bold !mono usecard] uses a Get Out of Jail Free card. [bold !mono paybail] pays \$50 to leave jail."
        }
        status -
        props {
            to_player $nick "[bold MONOPOLY - info:] [bold !mono status] shows all players, cash, and board positions. [bold !mono props \[nick\]] lists properties (yours, or another player's if given)."
        }
        quit -
        stop {
            to_player $nick "[bold MONOPOLY - quit/stop:] [bold !mono quit] declares bankruptcy and leaves. [bold !mono stop] (ops only) force-ends the game."
        }
        output {
            to_player $nick "[bold MONOPOLY - output:] [bold !mono output] shows where replies meant for you (help, status, props, rejections) are sent. [bold !mono output <mode>] changes it: notice (default), msg, channel, or chnotice. Ops/bot owners only can change it."
        }
        default {
            to_player $nick "[bold MONOPOLY COMMANDS — use !mono <command>]"
            to_player $nick "  [bold start]              — open a 30-second join lobby"
            to_player $nick "  [bold join]               — join the open lobby"
            to_player $nick "  [bold roll]               — roll the dice on your turn"
            to_player $nick "  [bold buy]                — purchase the property you landed on"
            to_player $nick "  [bold auction]            — pass on buying; triggers auction"
            to_player $nick "  [bold bid <amount>]       — bid during an auction"
            to_player $nick "  [bold build <prop>]       — build a house/hotel (partial name OK)"
            to_player $nick "  [bold sell <prop>]        — sell a house/hotel back (half price)"
            to_player $nick "  [bold mortgage <prop>]    — mortgage an unimproved property"
            to_player $nick "  [bold unmortgage <prop>]  — lift mortgage (value + 10% interest)"
            to_player $nick "  [bold trade <nick> <give>|<receive>\[|cash\]] — propose a trade"
            to_player $nick "  [bold accept / decline]   — respond to a pending trade offer"
            to_player $nick "  [bold usecard]            — use Get Out of Jail Free card"
            to_player $nick "  [bold paybail]            — pay \$50 to leave jail"
            to_player $nick "  [bold status]             — show all players, cash, positions"
            to_player $nick "  [bold props \[nick\]]      — list properties (yours or another's)"
            to_player $nick "  [bold quit]               — declare bankruptcy and leave"
            to_player $nick "  [bold stop]               — (ops only) force-end the game"
            to_player $nick "  [bold output \[mode\]]        — where replies to you go (ops can change it)"
            to_player $nick "  [bold !monohelp <topic>]  — details on: start, roll, build, mortgage, trade, jail, status, quit"
        }
    }
}

##############################################################################
# COMMAND DISPATCHER
##############################################################################
# Wrapper: records who is invoking so rejection replies can reach them, and
# clears it afterwards so a later timer / CPU path never replies to a stale nick.
proc Mono::pub_mono {nick uhost hand chan text} {
    variable cur_nick
    set cur_nick $nick
    set rc [catch {Mono::pub_mono_run $nick $uhost $hand $chan $text} err opts]
    set cur_nick ""
    if {$rc} { return -options $opts $err }
}

proc Mono::pub_mono_run {nick uhost hand chan text} {
    variable channel
    variable state
    # Not one of the configured channels at all -- same silent ignore as
    # before, just against a list (or "every channel") instead of one name.
    if {![channel_allowed $chan]} return
    # A game (lobby or running) is already live in a DIFFERENT configured
    # channel -- this script has one shared set of game-state variables, not
    # one per channel, so a second concurrent game can't be tracked. Ignore
    # here rather than let it mutate or narrate a game this channel can't see.
    if {$state ne "idle" && [string tolower $chan] ne [string tolower $channel]} return
    # Either idle (any allowed channel may open the next game) or this IS the
    # live game's channel -- pin/confirm it before dispatching, so every
    # broadcast helper below (say/to_player/cmd_end/...) targets the right
    # channel even on the very first command of a fresh game.
    set channel $chan

    # Record the invoking user's host so Mono::reject can rate-limit rejection
    # replies per-host for this dispatch. Lowercased to match check_spam_ratelimit.
    variable cur_uhost
    set cur_uhost [string tolower $uhost]

    # Eggdrop pub binds pass $text WITHOUT the matched trigger word.
    # So for "!mono roll", $text is already "roll" (or "" for bare "!mono").
    # CPU seats are driven only by cpu_take_turn. A human who takes a CPU's
    # nick must not be able to play its turns.
    variable pis_cpu
    if {[info exists pis_cpu($nick)] && $pis_cpu($nick)} return
    variable idle_timeouts
    if {[info exists pis_cpu($nick)]} { set idle_timeouts 0 }

    set args [regexp -all -inline {\S+} $text]
    set cmd  [string tolower [lindex $args 0]]
    set rest [lrange $args 1 end]

    switch -- $cmd {
        start      { cmd_start $nick }
        join       { cmd_join  $nick }
        roll       { cmd_roll  $nick }
        buy        { cmd_buy   $nick }
        auction    { cmd_auction_pass $nick }
        bid        { cmd_bid $nick [lindex $rest 0] }
        build      { cmd_build $nick [strip_ctrl [join $rest " "]] }
        sell       { cmd_sell_building $nick [strip_ctrl [join $rest " "]] }
        mortgage   { cmd_mortgage   $nick [strip_ctrl [join $rest " "]] }
        unmortgage { cmd_unmortgage $nick [strip_ctrl [join $rest " "]] }
        trade {
            # !mono trade <nick> <give-prop>|<recv-prop>[|cash]
            set target [strip_ctrl [lindex $rest 0]]
            set parts  [split [join [lrange $rest 1 end] " "] "|"]
            set give   [strip_ctrl [string trim [lindex $parts 0]]]
            set recv   [strip_ctrl [string trim [lindex $parts 1]]]
            # Pass cash through as-is; cmd_trade validates with [string is integer]
            # and falls back to 0. Using expr here would error on a non-numeric token.
            if {[llength $parts] > 2} {
                set cash [string trim [lindex $parts 2]]
            } else {
                set cash 0
            }
            cmd_trade $nick $target $give $recv $cash
        }
        accept     { cmd_accept  $nick }
        decline    { cmd_decline $nick }
        usecard    { cmd_usecard $nick }
        paybail    { cmd_paybail $nick }
        status     { if {[check_spam_ratelimit [string tolower $uhost]]} { cmd_status $nick } }
        props      { if {[check_spam_ratelimit [string tolower $uhost]]} { cmd_props $nick [strip_ctrl [lindex $rest 0]] } }
        quit       { cmd_quit    $nick }
        stop       { cmd_end     $nick $hand }
        output    { cmd_output $nick $hand [string tolower [lindex $rest 0]] }
        help       { if {[check_spam_ratelimit [string tolower $uhost]]} { cmd_help $nick [lindex $rest 0] } }
        default    { if {[check_spam_ratelimit [string tolower $uhost]]} { to_player $nick "Unknown command. Type [bold !mono help] for a list." } }
    }
}

proc Mono::pub_monohelp {nick uhost hand chan text} {
    # Purely informational (cmd_help replies via to_player, never the
    # channel), so unlike pub_mono_run it doesn't need to match whichever
    # channel the live game is in -- any configured channel can ask for help.
    if {![channel_allowed $chan]} return
    if {[check_spam_ratelimit [string tolower $uhost]]} { cmd_help $nick [lindex [split [string trim $text]] 0] }
}

# A player who changes nick keeps their seat.
proc Mono::on_nick {nick uhost hand chan newnick} {
    variable state
    variable channel
    variable players
    variable pis_cpu
    variable prop_owner
    variable trade_from
    variable trade_to
    variable cpu_names
    if {$state eq "idle" || ![string equal -nocase $chan $channel]} return
    set i [lsearch -exact $players $nick]
    if {$i < 0 || $pis_cpu($nick) || $nick eq $newnick} return
    if {[lsearch -exact $players $newnick] >= 0} return
    if {[lsearch -exact -nocase $cpu_names $newnick] >= 0} return
    lset players $i $newnick
    foreach arr {pmoney ppos pjail pjailcard pdoubles pbankrupt pis_cpu auc_bids} {
        upvar #0 ::Mono::$arr a
        if {[info exists a($nick)]} { set a($newnick) $a($nick); unset a($nick) }
    }
    foreach {idx owner} [array get prop_owner] {
        if {$owner eq $nick} { set prop_owner($idx) $newnick }
    }
    if {$trade_from eq $nick} { set trade_from $newnick }
    if {$trade_to eq $nick}   { set trade_to $newnick }
}

##############################################################################
# BINDINGS
##############################################################################
# Eggdrop replaces an identical bind instead of adding a second copy, so these
# are safe to repeat on every rehash. The catch/unbind also drops the old
# loaded handler: it reset the game on startup, which would throw away a game
# restored after .restart.
catch { unbind evnt - loaded Mono::on_loaded }
catch { unbind evnt - rehash Mono::on_loaded }
foreach _mb {
    {evnt - rehash     Mono::on_rehash}
    {evnt - prerestart Mono::on_shutdown}
    {evnt - die        Mono::on_shutdown}
    {evnt - sigterm    Mono::on_shutdown}
    {evnt - sigquit    Mono::on_shutdown}
    {pub  - !mono      Mono::pub_mono}
    {pub  - !monopoly  Mono::pub_mono}
    {pub  - !monohelp  Mono::pub_monohelp}
    {nick - *          Mono::on_nick}
} {
    catch { unbind {*}$_mb }
    if {[catch { bind {*}$_mb } _mb_err]} {
        putlog "Monopoly: FAILED to bind [lindex $_mb 0] [lindex $_mb 2] — $_mb_err"
    }
}
unset -nocomplain _mb _mb_err

# Fresh interpreter after .restart/.die: pick up the saved game, if any.
if {$::Mono::state eq "idle"} { Mono::restore_saved_game }

set ::mono_chan_desc [expr {[llength $Mono::channels_cfg] ? [join $Mono::channels_cfg ", "] : "every channel"}]
putlog "Monopoly: loaded — allowed in: $::mono_chan_desc. Type !mono start to play, !monohelp for commands."
unset -nocomplain ::mono_chan_desc

##############################################################################
# END mono.tcl
##############################################################################
