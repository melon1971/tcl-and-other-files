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
# life.tcl — The Game of LIFE for Eggdrop IRC  (Eggdrop 1.9+ / Tcl 8.5+)
#
# Based on Hasbro "The Game of Life" (E4304). Modeled on mono.tcl:
# namespace state, init_state baseline, rehash/reload safety, game_gen timer
# invalidation, CPU fill, turn timers, say/bold IRC helpers.
#
# 2-4 players. CPU fills empty slots. Linear path from START to RETIREMENT.
# Spin the spinner (1-10) and move forward. Collect salary on Pay Days, gather
# LIFE tiles, raise a family, buy houses, gamble at Spin to Win, take Long-Term
# Investments. Most money at retirement wins (cash + LIFE-tile values).
#
# Channel commands (all prefixed !life):
#   !life start            — open a 30-second join lobby
#   !life join             — join the open lobby
#   !life college          — (first turn) take the College path (debt, better jobs)
#   !life career           — (first turn) take the Career path (get paid sooner)
#   !life spin             — spin the spinner on your turn   (alias: !life roll)
#   !life invest           — buy a $10,000 Long-Term Investment at start of turn
#   !life yes / !life no   — answer a pending life choice
#   !life pick <1|2>       — choose a house deed when buying
#   !life skip             — decline an optional choice
#   !life status           — all players: cash, salary, position, kids, house
#   !life me [nick]        — detailed holdings for you (or another player)
#   !life quit             — retire early / forfeit and leave
#   !life end              — (ops only) force-end the game
#   !life help / !lifehelp — command reference [topic]
#
# Notes on simplifications vs the physical board (single linear path engine):
#   * Branching paths (College/Career start, Family/Risky/etc.) are modeled as
#     STOP decision spaces affecting money/odds, not literal alternate board
#     geometry. After a STOP you spin again, exactly as the rules require.
#   * Spin to Win and Lawsuit resolve for the active player (CPU/auto opponents
#     are not polled for bids/targets). College-career and graduation picks
#     auto-select. Share the Wealth cards are not implemented.
##############################################################################

# saved data lives in <eggdrop>/data, see datadir.tcl
source [file join [file dirname [file normalize [info script]]] datadir.tcl]
namespace eval Life {

    # ── Config (never changes at runtime) ──────────────────────────────────
    # Channels where LIFE accepts commands:
    #   "#yourchannel"          one channel
    #   "#yourchannel #games"   multiple channels (space-separated Tcl list)
    #   "*"                   every channel the bot can see
    variable channel         "#yourchannel"
    # The actual channel holding the current lobby/game.  A single game is
    # intentionally shared by the script, so commands cannot control it from
    # another allowed channel.  Runtime state: not reset on rehash.
    variable game_channel
    if {![info exists game_channel]} { set game_channel "" }

    # Where replies meant for ONE player go (help, status, me, and the
    # "not your turn"-style rejection replies): notice | msg | channel | chnotice
    #   notice    NOTICE to the player only (default)
    #   msg       private PRIVMSG to the player only
    #   channel   PRIVMSG in the channel (the original behaviour)
    #   chnotice  NOTICE to the whole channel
    # Game events everyone follows (turns, moves, results) always stay in the
    # channel. Ops can change it live with "!life output <mode>".
    variable output_mode "notice"
    set output_mode [string tolower [string trim $output_mode]]
    if {[lsearch -exact {notice msg channel chnotice} $output_mode] < 0} {
        putlog "Life: output_mode must be notice, msg, channel or chnotice; using notice."
        set output_mode notice
    }
    variable join_secs   30
    variable turn_secs   120
    variable max_players 4
    variable cpu_names   {Wilma Fred Barney Betty Jackson Shauneeqwa Dilfer Velma}

    # Path geometry
    variable START_COLLEGE 0
    variable START_CAREER  5
    variable RETIRE        53

    # Runtime variables.  Declarations here must not assign defaults on every
    # source/re-hash, or a live game's arrays/path/timers would be wiped before
    # the evnt rehash handler gets a chance to validate them.
    variable state
    variable players
    variable pmoney;    variable ppos;       variable psalary;  variable psalmax
    variable ptax;      variable pcareer;    variable pcollege
    variable pkids;     variable pmarried;   variable phouse
    variable ploans;    variable plti;       variable plife
    variable pstarted;  variable pretired;   variable psafe;    variable pis_cpu
    variable cur_idx;   variable cur_phase
    variable dec_kind;  variable dec_player; variable dec_data
    variable lobby_timer_id; variable turn_timer_id
    variable game_gen
    if {![info exists lobby_timer_id]} { set lobby_timer_id "" }
    if {![info exists turn_timer_id]}  { set turn_timer_id "" }
    if {![info exists game_gen]}       { set game_gen 0 }
    variable life_pile; variable estates; variable path

    # Static data decks. init_data populates these when a game starts.
    variable career_cards
    variable college_cards
    variable house_deeds

    # ── Anti-abuse state (NOT reset by init_state) ─────────────────────────
    # Per-host cooldown table for the flood throttle (see Life::reject /
    # Life::check_spam_ratelimit). Deliberately excluded from init_state so a
    # game restart can't clear a spammer's cooldown.
    variable spam_cooldown_secs 15
    variable last_spam_time
    if {![array exists last_spam_time]} { array set last_spam_time {} }
    # Host (user@host, lowercased) of the user whose command is being dispatched.
    # Set once per pub_life call; read by Life::reject.
    variable cur_uhost
    # Nick of that same user (set by the dispatcher wrapper, "" outside a human
    # command) so rejection replies can reach them instead of the channel.
    variable cur_nick
    variable cur_chan

    # A .restart or .die throws the interpreter (and every utimer) away. The
    # game is written here on the way down and picked up again on the next
    # load if it is younger than resume_max_age seconds.
    variable state_file [file join [::datadir::dir life scripts/life_state.dat*] life_state.dat]
    variable resume_max_age 900
}

##############################################################################
# INITIALISER — clean idle baseline. Called at load and by end_game.
##############################################################################
proc Life::init_state {} {
    foreach tv {lobby_timer_id turn_timer_id} {
        set ns_var "::Life::${tv}"
        if {[set $ns_var] ne ""} { catch {killutimer [set $ns_var]} ; set $ns_var "" }
    }
    variable state;      set state      "idle"
    variable players;    set players    {}
    variable cur_idx;    set cur_idx    0
    variable cur_phase;  set cur_phase  "spin"
    variable game_channel; set game_channel ""
    variable dec_kind;   set dec_kind   ""
    variable dec_player; set dec_player ""
    variable dec_data;   set dec_data   {}
    variable life_pile;  set life_pile  {}
    variable estates;    set estates    {}
    # game_gen is NOT reset — incremented elsewhere to invalidate stale timers.
    foreach arr {pmoney ppos psalary psalmax ptax pcareer pcollege pkids
                 pmarried phouse ploans plti plife pstarted pretired psafe pis_cpu} {
        variable $arr
        array unset $arr
        array set   $arr {}
    }
}

# On the very first source, initialize the namespace baseline.  Do not
# reset a live lobby/game here: `.rehash` re-sources this file before the
# evnt rehash callback runs, and doing so would destroy its active timers.
if {![info exists ::Life::state] || $::Life::state eq ""} { Life::init_state }

##############################################################################
# REHASH / RELOAD SAFETY
##############################################################################
# Rehash safety: never blanket-kill LIFE timers.  Eggdrop keeps utimers
# across a script re-source, and CPU timers carry game_gen so timers from an
# ended/corrupted game self-invalidate.  The rehash callback (evnt rehash,
# after the re-source) validates the retained state and resets it only when
# an invariant is actually broken.
proc Life::on_rehash {type} {
    if {![Life::validate_state]} {
        putlog "Life: rehash — state validation failed; invalidating timers and resetting."
        incr ::Life::game_gen
        Life::init_state
    }
    return 0
}

# .restart / .die / SIGTERM / SIGQUIT: save the game so the next load resumes it.
proc Life::on_shutdown {type} {
    variable state
    variable state_file
    if {$state eq "idle"} { catch {file delete $state_file}; return 0 }
    set data [dict create version 1 saved_at [unixtime]]
    foreach v {state players game_channel cur_idx cur_phase dec_kind dec_player
               dec_data life_pile estates} {
        dict set data v $v [set ::Life::$v]
    }
    foreach arr {pmoney ppos psalary psalmax ptax pcareer pcollege pkids
                 pmarried phouse ploans plti plife pstarted pretired psafe pis_cpu} {
        dict set data a $arr [array get ::Life::$arr]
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
        putlog "Life: could not save the game for $type: $err"
        return 0
    }
    putlog "Life: game saved for $type."
    # A signal doesn't always end the process. If the bot is still running a
    # little later, the live game is authoritative, so drop the file.
    return 0
}

# Called once at load time in a fresh interpreter.
proc Life::restore_saved_game {} {
    variable state_file
    variable resume_max_age
    variable game_gen
    variable lobby_timer_id
    if {![file exists $state_file]} return
    set rc [catch {
        set fd [::datadir::reader $state_file]
        fconfigure $fd -encoding utf-8
        set data [read $fd]
        close $fd
    } err]
    if {$rc} { catch {close $fd}; putlog "Life: could not read saved game: $err"; return }
    if {[catch {
        ::datadir::check_snapshot $data {state players game_channel cur_idx cur_phase dec_kind dec_player dec_data life_pile estates} {pmoney ppos psalary psalmax ptax pcareer pcollege pkids pmarried phouse ploans plti plife pstarted pretired psafe pis_cpu}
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
        dict for {v val} [dict get $data v] { set ::Life::$v $val }
        dict for {arr val} [dict get $data a] {
            array unset ::Life::$arr
            array set ::Life::$arr $val
        }
    } err]} {
        putlog "Life: saved game unreadable ($err); not restoring."
        init_state
        return
    }
    init_data
    init_path
    incr game_gen
    # Placeholder until resume_tick arms the real lobby timer.
    if {$::Life::state eq "lobby"} { set lobby_timer_id "resume" }
    if {![validate_state]} {
        putlog "Life: saved game failed validation; not restoring."
        incr game_gen
        init_state
        return
    }
    putlog "Life: restored the $::Life::state game in $::Life::game_channel."
    catch {file delete -- $state_file}
    utimer 5 [list Life::resume_tick $game_gen 0]
}

# Wait until the bot is back in the game channel before announcing anything.
proc Life::resume_tick {gen tries} {
    variable game_gen
    variable state
    variable game_channel
    variable join_secs
    variable lobby_timer_id
    if {$gen != $game_gen || $state eq "idle"} return
    if {[catch {botonchan $game_channel} on] || !$on} {
        if {$tries >= 120} {
            putlog "Life: not back in $game_channel after 10 minutes; dropping the restored game."
            end_game
            return
        }
        utimer 5 [list Life::resume_tick $gen [incr tries]]
        return
    }
    if {$state eq "lobby"} {
        say "LIFE lobby restored after a bot restart. Type [bold !life join] within ${join_secs}s."
        set lobby_timer_id [utimer $join_secs [list Life::lobby_timeout $game_gen]]
        return
    }
    say "LIFE game restored after a bot restart. Players: [join $::Life::players {, }]"
    resume_turn
}

# Re-prompt whoever is on turn for the phase they were in.
proc Life::resume_turn {} {
    variable cur_phase
    variable dec_kind
    variable dec_player
    switch -- $cur_phase {
        house    { show_house_offer $dec_player }
        decision { ask_decision $dec_player $dec_kind }
        done     { advance_turn }
        default  { set cur_phase "spin"; announce_turn [cur_player] }
    }
}

##############################################################################
# CONFIG / STATE VALIDATION
##############################################################################
proc Life::configured_channels {} {
    variable channel
    set raw [string trim [string map {"," " "} $channel]]
    if {$raw eq ""} { return {} }
    return [split $raw]
}

proc Life::channel_allowed {chan} {
    set chan [string tolower [string trim $chan]]
    if {$chan eq ""} { return 0 }
    foreach c [configured_channels] {
        set c [string tolower [string trim $c]]
        if {$c eq "*" || $c eq "all" || $c eq $chan} { return 1 }
    }
    return 0
}

proc Life::reply_channel {} {
    variable game_channel
    variable cur_chan
    variable channel
    if {$game_channel ne ""} { return $game_channel }
    if {$cur_chan ne ""} { return $cur_chan }
    set cfg [configured_channels]
    return [expr {[llength $cfg] ? [lindex $cfg 0] : ""}]
}

# One word, no whitespace. (Not [llength]: that throws on an IRC nick that
# starts with an unbalanced brace.)
proc Life::valid_nick {nick} {
    return [regexp {^[^\s]+$} $nick]
}

proc Life::find_player {nick} {
    variable players
    foreach p $players {
        if {[string equal -nocase $p $nick]} { return $p }
    }
    return ""
}

proc Life::validate_state {} {
    variable state
    variable players
    variable max_players
    variable game_channel
    variable lobby_timer_id
    variable cur_idx
    variable cur_phase
    variable path
    variable pmoney
    variable ppos
    variable psalary
    variable psalmax
    variable ptax
    variable pcareer
    variable pcollege
    variable pkids
    variable pmarried
    variable phouse
    variable ploans
    variable plti
    variable plife
    variable pstarted
    variable pretired
    variable psafe
    variable pis_cpu
    variable dec_player
    variable dec_kind
    variable RETIRE

    if {![info exists state] || ![info exists players]} { return 0 }
    if {$state ni {idle lobby running}} { return 0 }
    if {$state eq "idle"} {
        return [expr {[llength $players] == 0 && $game_channel eq ""}]
    }
    if {$game_channel eq "" || ![channel_allowed $game_channel]} { return 0 }
    if {$state eq "lobby" && $lobby_timer_id eq ""} { return 0 }
    set n [llength $players]
    if {$n < 1 || $n > $max_players} { return 0 }
    if {$state eq "running" && $n < 2} { return 0 }
    if {$state eq "running" && [llength $path] != [expr {$RETIRE + 1}]} { return 0 }
    if {$state eq "running" && ($cur_idx < 0 || $cur_idx >= $n)} { return 0 }
    if {$cur_phase ni {spin firstchoice house decision done}} { return 0 }

    set seen {}
    foreach p $players {
        if {![valid_nick $p] || [lsearch -exact $seen [string tolower $p]] >= 0} { return 0 }
        lappend seen [string tolower $p]
        if {![info exists ::Life::pis_cpu($p)]} { return 0 }
        if {$state eq "running"} {
            foreach arr {pmoney ppos psalary psalmax ptax pcareer pcollege pkids
                         pmarried phouse ploans plti plife pstarted pretired psafe} {
                if {![info exists ::Life::${arr}($p)]} { return 0 }
            }
            if {![string is integer -strict $ppos($p)] || $ppos($p) < 0 || $ppos($p) > $RETIRE} { return 0 }
            set vals [list $pmoney($p) $psalary($p) $psalmax($p) $ptax($p) $pcollege($p) $pkids($p) $pmarried($p) $phouse($p) $ploans($p) $plti($p) $pstarted($p) $pretired($p) $psafe($p) $pis_cpu($p)]
            foreach v $vals {
                if {![string is integer -strict $v]} { return 0 }
            }
            if {$phouse($p) < -1 || $phouse($p) >= [llength $::Life::house_deeds]} { return 0 }
            # Retirement settles loans even if that leaves cash negative.
            if {$ploans($p) < 0 || $pkids($p) < 0 || ($pmoney($p) < 0 && !$pretired($p))} { return 0 }
        }
    }
    if {$state eq "running" && $dec_player ne "" && [find_player $dec_player] eq ""} { return 0 }
    if {$state eq "running" && $dec_kind ne "" && $dec_kind ni {house family risky changecareer school}} { return 0 }
    return 1
}

##############################################################################
# STATIC DATA
##############################################################################
proc Life::init_data {} {
    variable career_cards
    variable college_cards
    variable house_deeds
    # {name salary maxsalary tax}
    set career_cards {
        {"Police Officer"  100000 130000 10000}
        {"Athlete"         120000 160000 30000}
        {"Chef"             80000 120000 10000}
        {"Hair Stylist"     70000 100000  8000}
        {"Mechanic"         60000  90000  6000}
        {"Sales Rep"        90000 130000 12000}
        {"Entertainer"     100000 140000 15000}
        {"Race Car Driver" 110000 150000 20000}
        {"Artist"           70000 110000  8000}
        {"Musician"         90000 130000 12000}
    }
    set college_cards {
        {"Doctor"          160000 200000 40000}
        {"Lawyer"          140000 180000 30000}
        {"Accountant"      120000 150000 20000}
        {"Software Dev"    130000 170000 22000}
        {"Scientist"       150000 190000 28000}
        {"Veterinarian"    130000 160000 18000}
        {"Engineer"        140000 175000 24000}
        {"Architect"       120000 155000 20000}
    }
    # {name price sellvalue}
    set house_deeds {
        {"Cozy Condo"        100000 110000}
        {"Log Cabin"         120000 140000}
        {"Beach Hut"         150000 170000}
        {"Farmhouse"         160000 180000}
        {"Tudor Style"       180000 200000}
        {"Modern Victorian"  200000 230000}
        {"Penthouse"         260000 300000}
        {"Mansion"           300000 360000}
    }
}

proc Life::sp {type name args} {
    set d [dict create type $type name $name stop 0]
    foreach {k v} $args { dict set d $k $v }
    return $d
}

# Build the linear path. lappend (not [list ...]) avoids the ;# pitfall.
proc Life::init_path {} {
    variable path
    set path {}
    lappend path [sp start_college  "START COLLEGE"]                  ;#  0
    lappend path [sp payday         "Pay Day"]                        ;#  1
    lappend path [sp life           "Volunteer at the shelter"]       ;#  2
    lappend path [sp graduation     "Graduation Day"      stop 1]     ;#  3
    lappend path [sp collegecareer  "Choose a College Career" stop 1] ;#  4
    lappend path [sp start_career   "START CAREER"]                   ;#  5
    lappend path [sp payday         "Pay Day"             raise 1]    ;#  6
    lappend path [sp collect        "Lottery scratcher"   amount 20000] ;# 7
    lappend path [sp life           "Adopt a pet"]                    ;#  8
    lappend path [sp baby_girl      "It's a girl!"]                   ;#  9
    lappend path [sp payday         "Pay Day"]                        ;# 10
    lappend path [sp house          "Buy a Starter Home"  stop 1]     ;# 11
    lappend path [sp tax            "Taxes Due"]                      ;# 12
    lappend path [sp married        "Get Married"         stop 1]     ;# 13
    lappend path [sp payday         "Pay Day"             raise 1]    ;# 14
    lappend path [sp spintowin      "Spin to Win!"]                   ;# 15
    lappend path [sp life           "Win the science fair"]          ;# 16
    lappend path [sp pay            "Furnish the house"   amount 25000] ;# 17
    lappend path [sp baby_boy       "It's a boy!"]                    ;# 18
    lappend path [sp family         "Family path?"        stop 1]     ;# 19
    lappend path [sp payday         "Pay Day"]                        ;# 20
    lappend path [sp taxrefund      "Tax Refund"]                     ;# 21
    lappend path [sp lawsuit        "Lawsuit!"]                       ;# 22
    lappend path [sp life           "Plant a community garden"]      ;# 23
    lappend path [sp payday         "Pay Day"             raise 1]    ;# 24
    lappend path [sp changecareer   "Change career?"      stop 1]     ;# 25
    lappend path [sp twins          "Twins!"]                         ;# 26
    lappend path [sp house          "Buy a Bigger House"  stop 1]     ;# 27
    lappend path [sp pay            "Home renovation"     amount 50000] ;# 28
    lappend path [sp spintowin      "Spin to Win!"]                   ;# 29
    lappend path [sp payday         "Pay Day"]                        ;# 30
    lappend path [sp life           "Run a marathon"]                ;# 31
    lappend path [sp losejob        "You lost your job!"]            ;# 32
    lappend path [sp collect        "Tax settlement"      amount 20000] ;# 33
    lappend path [sp payday         "Pay Day"             raise 1]    ;# 34
    lappend path [sp baby_girl      "It's a girl!"]                   ;# 35
    lappend path [sp risky          "Risky road?"         stop 1]     ;# 36
    lappend path [sp spintowin      "Spin to Win!"]                   ;# 37
    lappend path [sp life           "Write a novel"]                 ;# 38
    lappend path [sp payday         "Pay Day"]                        ;# 39
    lappend path [sp pay            "Around-the-world cruise" amount 75000] ;# 40
    lappend path [sp lawsuit        "Lawsuit!"]                       ;# 41
    lappend path [sp payday         "Pay Day"             raise 1]    ;# 42
    lappend path [sp collect        "Inheritance"         amount 100000] ;# 43
    lappend path [sp life           "Mentor a student"]              ;# 44
    lappend path [sp returntoschool "Night school?"       stop 1]     ;# 45
    lappend path [sp payday         "Pay Day"]                        ;# 46
    lappend path [sp life           "Donate to charity"]             ;# 47
    lappend path [sp baby_boy       "It's a boy!"]                    ;# 48
    lappend path [sp payday         "Pay Day"             raise 1]    ;# 49
    lappend path [sp collect        "Investment payout"   amount 50000] ;# 50
    lappend path [sp life           "Family reunion"]                ;# 51
    lappend path [sp payday         "Pay Day"]                        ;# 52
    lappend path [sp retire         "RETIREMENT"          stop 1]     ;# 53
}

proc Life::init_life_pile {} {
    variable life_pile
    variable estates
    set base {100000 100000 100000 150000 150000 200000 200000 200000 250000
              250000 300000 300000 350000 400000 400000 500000 600000
              100000 200000 250000 150000 350000}
    set life_pile [shuffle_list $base]
    set estates [shuffle_list {400000 500000 600000 700000}]
    set estates [lrange $estates 0 2]
}

proc Life::shuffle_list {lst} {
    set n [llength $lst]
    for {set i [expr {$n-1}]} {$i > 0} {incr i -1} {
        set j [expr {int(rand()*($i+1))}]
        set tmp [lindex $lst $i]
        lset lst $i [lindex $lst $j]
        lset lst $j $tmp
    }
    return $lst
}

##############################################################################
# IRC OUTPUT / FORMATTING
##############################################################################
proc Life::say {msg} {
    set ch [reply_channel]
    if {$ch eq ""} { return }
    regsub -all {[\r\n]} $msg "" msg
    putserv "PRIVMSG $ch :$msg"
}
# Reply meant for one player. channel/chnotice use the active game channel,
# or the invoking channel while idle/help is being used.
proc Life::to_player {nick msg} {
    variable output_mode
    regsub -all {[\r\n]} $msg "" msg
    if {$nick eq ""} { say $msg; return }
    switch -- $output_mode {
        msg      { puthelp "PRIVMSG $nick :$msg" }
        channel  { set ch [reply_channel]; if {$ch ne ""} { puthelp "PRIVMSG $ch :$msg" } }
        chnotice { set ch [reply_channel]; if {$ch ne ""} { puthelp "NOTICE $ch :$msg" } }
        default  { puthelp "NOTICE $nick :$msg" }
    }
}
# "!life output [mode]": anyone can look, ops / bot owners can change it.
proc Life::cmd_output {nick hand mode {chan ""}} {
    variable output_mode
    if {$mode eq ""} {
        to_player $nick "Output mode is [bold $output_mode]. Options: notice, msg, channel, chnotice."
        return
    }
    if {$chan eq "" || (![isop $nick $chan] && ![matchattr $hand m] && ![matchattr $hand n] && ![matchattr $hand o])} {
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
proc Life::bold {args}     { return "\002[join $args { }]\002" }

# Format an integer as a dollar amount with comma grouping, e.g. 100000 -> $100,000
proc Life::money {n} {
    set neg [expr {$n < 0}]
    set n   [expr {abs($n)}]
    set s ""
    while {$n >= 1000} {
        set s [format ",%03d%s" [expr {$n % 1000}] $s]
        set n [expr {$n / 1000}]
    }
    set s "$n$s"
    return [expr {$neg ? "-\$$s" : "\$$s"}]
}

# ── Per-host flood throttle (ported from mono.tcl) ──────────────────────
# Rejection replies ("not your turn", "no game running", "ops only", ...), the
# output-heavy commands (help / status / me) and unknown-command echoes are the
# flood-amplification surface: any user -- including a non-player, even with no
# game running -- can repeat such a command and make the bot echo lines to the
# channel each time, until it is flooded off the network. These cap each host to
# one such reply per spam_cooldown_secs. Legitimate game-progress output (spins,
# pay days, turn / retirement announcements) is NOT routed through here and is
# never throttled -- it is already self-limited by turn / phase / game state, and
# internal-error notices stay on plain [say] so a corrupt-state warning always
# reaches the channel. The table is bounded: past 256 entries, expired records
# are pruned so unique user@hosts can't accumulate forever.
proc Life::check_spam_ratelimit {key} {
    variable spam_cooldown_secs
    variable last_spam_time
    set now [unixtime]
    if {[array size last_spam_time] > 256} {
        foreach k [array names last_spam_time] {
            if {($now - $last_spam_time($k)) >= $spam_cooldown_secs} {
                unset last_spam_time($k)
            }
        }
        # HARDENING: the sweep above only removes ENTRIES OLDER THAN THE
        # COOLDOWN, so it does nothing against a burst of traffic from more
        # than 256 distinct user@hosts arriving inside a single
        # spam_cooldown_secs window (an open-proxy/bouncer farm, or a wave
        # of throwaway connections) -- every one of those entries is still
        # "fresh" by definition, so the table could grow without bound for
        # as long as the flood keeps producing new hosts faster than
        # spam_cooldown_secs. Backstop: if the table is still oversized
        # after the expiry sweep, drop the oldest entries down to the cap
        # regardless of age, same pattern homerunsmash.tcl/fishing.tcl use
        # for their own per-identity runtime tables.
        if {[array size last_spam_time] > 256} {
            set entries {}
            foreach k [array names last_spam_time] {
                lappend entries [list $last_spam_time($k) $k]
            }
            set entries [lsort -integer -index 0 $entries]
            set remove [expr {[llength $entries] - 256}]
            for {set i 0} {$i < $remove} {incr i} {
                unset -nocomplain last_spam_time([lindex [lindex $entries $i] 1])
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

# Throttled rejection reply. cur_uhost is set for every human command in
# pub_life; CPU/timer paths only enter the cmd_* procs when their guards pass,
# so cur_uhost is the right host here. The empty-string guard is
# belt-and-suspenders: emit rather than silently drop if no host is on record.
proc Life::reject {msg} {
    variable cur_uhost
    variable cur_nick
    if {$cur_uhost eq "" || [check_spam_ratelimit $cur_uhost]} { to_player $cur_nick $msg }
}

##############################################################################
# PLAYER / TURN HELPERS
##############################################################################
proc Life::cur_player {} {
    variable players
    variable cur_idx
    return [lindex $players $cur_idx]
}

proc Life::active_players {} {
    variable players
    variable pretired
    set out {}
    foreach p $players { if {!$pretired($p)} { lappend out $p } }
    return $out
}

# Everyone still playing (used for gifts/lawsuits — retired players are out).
proc Life::others_active {nick} {
    set out {}
    foreach p [active_players] { if {$p ne $nick} { lappend out $p } }
    return $out
}

proc Life::advance_turn {} {
    variable players
    variable cur_idx
    variable pretired
    variable cur_phase
    set n [llength $players]
    set tries 0
    while {$tries < $n} {
        set cur_idx [expr {($cur_idx+1) % $n}]
        set next [lindex $players $cur_idx]
        if {!$pretired($next)} {
            set cur_phase "spin"
            announce_turn $next
            return
        }
        incr tries
    }
    # No active player left — everyone retired.
    do_final_scoring
}

proc Life::announce_turn {nick} {
    variable pmoney
    variable psalary
    variable ppos
    variable path
    variable pstarted
    variable cur_phase
    variable game_gen
    variable pis_cpu

    if {![valid_nick $nick]} {
        putlog "Life ERROR: announce_turn got corrupted nick=|$nick| — forcing init_state"
        say "Internal error: game state corrupted. Resetting. Type [bold !life start] for a new game."
        Life::init_state
        return
    }

    if {!$pstarted($nick)} {
        set cur_phase "firstchoice"
        say "--- [bold $nick]'s first turn! Choose your path: [bold !life college] (debt now, better jobs) or [bold !life career] (get paid sooner)."
        start_turn_timer
        if {$pis_cpu($nick)} { utimer 2 [list Life::cpu_take_turn $nick $game_gen] }
        return
    }

    set sal [expr {$psalary($nick) > 0 ? "salary [money $psalary($nick)]" : "no job yet"}]
    set loc [dict get [lindex $path $ppos($nick)] name]
    say "--- [bold $nick]'s turn. Cash: [money $pmoney($nick)] | $sal | at: $loc — Type [bold !life spin]"
    start_turn_timer
    if {$pis_cpu($nick)} { utimer 2 [list Life::cpu_take_turn $nick $game_gen] }
}

##############################################################################
# TIMER MANAGEMENT
##############################################################################
proc Life::cancel_timer {varname} {
    set ns_var "::Life::${varname}"
    if {[set $ns_var] ne ""} {
        catch {killutimer [set $ns_var]}
        set $ns_var ""
    }
}

proc Life::start_turn_timer {} {
    variable turn_secs
    variable turn_timer_id
    variable game_gen
    cancel_timer turn_timer_id
    set turn_timer_id [utimer $turn_secs [list Life::turn_timeout $game_gen]]
}

proc Life::turn_timeout {gen} {
    variable turn_timer_id
    variable state
    variable game_gen
    variable cur_phase
    set turn_timer_id ""
    if {$gen != $game_gen}   return
    if {$state ne "running"} return
    set nick [cur_player]
    if {![valid_nick $nick]} return
    switch -- $cur_phase {
        firstchoice {
            say "[bold $nick] took too long — starting a Career by default."
            cmd_career $nick
        }
        spin {
            say "[bold $nick] took too long — auto-spinning!"
            do_spin $nick
        }
        house    { say "[bold $nick] took too long — skipping the house."; cmd_respond $nick skip }
        decision { say "[bold $nick] took too long — declining."; cmd_respond $nick no }
        done     { advance_turn }
        default  { }
    }
}

##############################################################################
# LOBBY / GAME START
##############################################################################
proc Life::cmd_start {nick {chan ""}} {
    variable state
    variable players
    variable join_secs
    variable lobby_timer_id
    variable game_gen
    variable game_channel
    if {$state ne "idle"} {
        reject "A game is already [expr {$state eq {lobby} ? {open} : {running}}]. Type [bold !life join] to join."
        return
    }
    if {$chan eq "" || ![channel_allowed $chan]} {
        reject "This channel is not configured for LIFE."
        return
    }
    variable cpu_names
    foreach c $cpu_names {
        if {[string equal -nocase $nick $c]} {
            reject "$nick: That name is reserved for a CPU player — please use a different nick."
            return
        }
    }
    incr game_gen
    set game_channel $chan
    set state "lobby"
    set players {}
    say "[bold $nick] opened a Game of LIFE! Type [bold !life join] within ${join_secs}s (2-4 players). CPU fills empty seats."
    cmd_join_internal $nick 0
    set lobby_timer_id [utimer $join_secs [list Life::lobby_timeout $game_gen]]
}

proc Life::cmd_join {nick} {
    variable state
    if {$state ne "lobby"} { reject "No open lobby. Type [bold !life start] to begin."; return }
    cmd_join_internal $nick 0
}

proc Life::cmd_join_internal {nick is_cpu} {
    variable players
    variable max_players
    variable pis_cpu
    variable cpu_names
    # Reserve the CPU seat names for CPUs. A human joining under one would get no
    # auto-turn (only CPU-flagged seats are driven by the timer), stalling the
    # game, and would collide with the lobby-fill dedupe.
    if {!$is_cpu} {
        foreach c $cpu_names {
            if {[string equal -nocase $nick $c]} {
                reject "$nick: That name is reserved for a CPU player — please use a different nick."
                return
            }
        }
    }
    if {[find_player $nick] ne ""} {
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
    say "${label}[bold $nick] joined! ([llength $players]/$max_players)"
}

proc Life::lobby_timeout {gen} {
    variable state
    variable players
    variable cpu_names
    variable game_gen
    variable lobby_timer_id
    set lobby_timer_id ""
    if {$gen != $game_gen} return
    if {[llength $players] == 0} {
        say "Nobody joined. Game cancelled."
        incr game_gen
        init_state
        return
    }
    # Ensure at least 2 players by adding CPUs.
    set pool {}
    foreach c $cpu_names { if {[lsearch -exact $players $c] < 0} { lappend pool $c } }
    while {[llength $players] < 2 && [llength $pool] > 0} {
        set cname [lindex $pool 0]
        set pool  [lrange $pool 1 end]
        cmd_join_internal $cname 1
    }
    start_game
}

proc Life::start_game {} {
    variable state
    variable players
    variable pmoney;   variable ppos;      variable psalary;  variable psalmax
    variable ptax;     variable pcareer;    variable pcollege
    variable pkids;    variable pmarried;   variable phouse
    variable ploans;   variable plti;       variable plife
    variable pstarted; variable pretired;   variable psafe
    variable cur_idx;  variable cur_phase

    set state "running"
    init_data
    init_path
    init_life_pile

    set players [shuffle_list $players]
    foreach p $players {
        if {![valid_nick $p]} {
            putlog "Life ERROR: start_game corrupted players entry: |$p|"
            say "Internal error: player list corrupted. Resetting. Type [bold !life start]."
            init_state
            return
        }
    }
    foreach p $players {
        set pmoney($p)   10000
        set ppos($p)     0
        set psalary($p)  0
        set psalmax($p)  0
        set ptax($p)     0
        set pcareer($p)  ""
        set pcollege($p) 0
        set pkids($p)    0
        set pmarried($p) 0
        set phouse($p)   -1
        set ploans($p)   0
        set plti($p)     0
        set plife($p)    {}
        set pstarted($p) 0
        set pretired($p) 0
        set psafe($p)    0
    }
    set cur_idx 0
    set cur_phase "spin"

    say "[bold ══════ THE GAME OF LIFE ══════]"
    say "Players (turn order): [join $players {, }]"
    say "Everyone starts with [money 10000]. Move from START to RETIREMENT; most money wins."
    say "Type [bold !life help] or [bold !lifehelp] for all commands."
    say "[bold ══════════════════════════════]"

    announce_turn [cur_player]
}

##############################################################################
# FIRST-TURN PATH CHOICE
##############################################################################
proc Life::cmd_college {nick} {
    variable state
    variable cur_phase
    variable pstarted
    variable pcollege
    variable ppos
    variable ploans
    variable START_COLLEGE
    if {$state ne "running"}      { reject "No game running."; return }
    if {$nick ne [cur_player]}    { reject "$nick: Not your turn."; return }
    if {$cur_phase ne "firstchoice"} { reject "$nick: You've already chosen your path."; return }
    set pcollege($nick) 1
    set pstarted($nick) 1
    set ppos($nick)     $START_COLLEGE
    # Tuition: $100,000 financed as 5 bank loans (repaid with interest at retirement).
    incr ploans($nick) 5
    say "[bold $nick] heads to COLLEGE — [money 100000] tuition financed. Graduate for a better-paying career!"
    respin $nick
}

proc Life::cmd_career {nick} {
    variable state
    variable cur_phase
    variable pstarted
    variable pcollege
    variable ppos
    variable START_CAREER
    if {$state ne "running"}      { reject "No game running."; return }
    if {$nick ne [cur_player]}    { reject "$nick: Not your turn."; return }
    if {$cur_phase ne "firstchoice"} { reject "$nick: You've already chosen your path."; return }
    set pcollege($nick) 0
    set pstarted($nick) 1
    set ppos($nick)     $START_CAREER
    assign_career $nick career
    say "[bold $nick] starts a CAREER right away."
    respin $nick
}

##############################################################################
# CAREER ASSIGNMENT
##############################################################################
# deck: "career" (non-college) or "college"
proc Life::assign_career {nick deck} {
    variable career_cards
    variable college_cards
    variable psalary
    variable psalmax
    variable ptax
    variable pcareer
    set cards [expr {$deck eq "college" ? $college_cards : $career_cards}]
    set card  [lindex $cards [expr {int(rand()*[llength $cards])}]]
    set pcareer($nick) [lindex $card 0]
    set psalary($nick) [lindex $card 1]
    set psalmax($nick) [lindex $card 2]
    set ptax($nick)    [lindex $card 3]
    say "[bold $nick] is now a [bold $pcareer($nick)] — salary [money $psalary($nick)] (max [money $psalmax($nick)]), taxes [money $ptax($nick)]."
}

# Pick the better-paying of two drawn college cards.
proc Life::assign_college_career {nick} {
    variable college_cards
    variable psalary
    variable psalmax
    variable ptax
    variable pcareer
    set n [llength $college_cards]
    set a [expr {int(rand()*$n)}]
    set b [expr {int(rand()*$n)}]
    while {$b == $a} { set b [expr {int(rand()*$n)}] }
    set ca [lindex $college_cards $a]
    set cb [lindex $college_cards $b]
    set card [expr {[lindex $ca 1] >= [lindex $cb 1] ? $ca : $cb}]
    set pcareer($nick) [lindex $card 0]
    set psalary($nick) [lindex $card 1]
    set psalmax($nick) [lindex $card 2]
    set ptax($nick)    [lindex $card 3]
    say "[bold $nick] graduates into a [bold $pcareer($nick)] career — salary [money $psalary($nick)] (max [money $psalmax($nick)])."
}

##############################################################################
# SPINNING & MOVEMENT
##############################################################################
proc Life::cmd_spin {nick} {
    variable state
    variable cur_phase
    if {$state ne "running"}   { reject "No game running. Type [bold !life start]"; return }
    if {$nick ne [cur_player]} { reject "$nick: It is not your turn."; return }
    if {$cur_phase ne "spin"}  { reject "$nick: You cannot spin right now (phase: $cur_phase)."; return }
    do_spin $nick
}

proc Life::do_spin {nick} {
    variable cur_phase
    variable turn_timer_id
    cancel_timer turn_timer_id
    if {$cur_phase ne "spin"} return
    if {![info exists ::Life::ppos($nick)]} {
        say "Internal error: player state missing for $nick. Try [bold !life end] and restart."
        return
    }
    set n [expr {int(rand()*10)+1}]
    say "[bold $nick] spins a [bold $n]!"

    # Long-Term Investment payouts: any player whose LTI number matches collects $5,000.
    lti_payout $n
    # Highway Patrol: a Police Officer collects $5,000 from anyone who spins a 10.
    highway_patrol $nick $n

    variable state
    if {$state ne "running"} return
    move_steps $nick $n
}

proc Life::lti_payout {n} {
    variable players
    variable plti
    variable pretired
    foreach p $players {
        if {$pretired($p)} continue
        if {$plti($p) == $n} {
            collect_from_bank $p 5000
            say "[bold $p]'s Long-Term Investment (#$n) pays out [money 5000]!"
        }
    }
}

proc Life::highway_patrol {spinner n} {
    if {$n != 10} return
    variable players
    variable pcareer
    variable pretired
    foreach cop $players {
        if {$pretired($cop)} continue
        if {$cop eq $spinner} continue
        if {$pcareer($cop) eq "Police Officer"} {
            say "[bold $cop] (Police Officer) catches [bold $spinner] speeding (spun 10) — [money 5000] fine!"
            transfer_money $spinner $cop 5000
            return
        }
    }
}

# Step forward one space at a time, applying pass-through Pay Days and halting
# at STOP spaces and at RETIREMENT (cannot overshoot).
proc Life::move_steps {nick steps} {
    variable ppos
    variable path
    variable RETIRE
    if {![string is integer -strict $steps] || $steps < 1 || $steps > 10} {
        putlog "Life ERROR: invalid movement steps for $nick: |$steps|"
        end_game
        return
    }
    if {![info exists ppos($nick)] || $ppos($nick) < 0 || $ppos($nick) > $RETIRE ||
        [llength $path] != [expr {$RETIRE + 1}]} {
        putlog "Life ERROR: invalid movement state for $nick; resetting game."
        end_game
        return
    }
    for {set i 1} {$i <= $steps} {incr i} {
        set np [expr {$ppos($nick)+1}]
        if {$np >= $RETIRE} { set ppos($nick) $RETIRE; break }
        set ppos($nick) $np
        set space [lindex $path $np]
        set t     [dict get $space type]
        if {$i == $steps} break
        # Pass-through Pay Day: collect salary (and any attached raise).
        if {$t eq "payday"} {
            collect_salary $nick 0
            if {[dict exists $space raise] && [dict get $space raise]} { grant_raise $nick }
        }
        if {[dict get $space stop]} { break }
    }
    resolve_landing $nick $ppos($nick)
}

##############################################################################
# LANDING RESOLUTION
##############################################################################
proc Life::resolve_landing {nick idx} {
    variable path
    if {$idx < 0 || $idx >= [llength $path]} {
        putlog "Life ERROR: invalid landing index for $nick: $idx"
        end_game
        return
    }
    set space [lindex $path $idx]
    if {[catch {dict get $space type} type]} {
        putlog "Life ERROR: malformed path space $idx; resetting game."
        end_game
        return
    }
    say "[bold $nick] lands on [bold [dict get $space name]]."

    switch -- $type {
        start_college -
        start_career  { finish_turn $nick }

        payday {
            collect_salary $nick 1
            if {[dict exists $space raise] && [dict get $space raise]} { grant_raise $nick }
            finish_turn $nick
        }
        life       { draw_life $nick; finish_turn $nick }
        collect    { set a [dict get $space amount]; say "[bold $nick] collects [money $a]."; collect_from_bank $nick $a; finish_turn $nick }
        pay        { set a [dict get $space amount]; say "[bold $nick] pays [money $a]."; pay_bank $nick $a; finish_turn $nick }
        tax {
            variable ptax
            set a $ptax($nick)
            say "[bold $nick] owes taxes of [money $a]."
            pay_bank $nick $a
            finish_turn $nick
        }
        taxrefund {
            variable ptax
            set a $ptax($nick)
            say "[bold $nick] gets a tax refund of [money $a]."
            collect_from_bank $nick $a
            finish_turn $nick
        }
        losejob {
            variable psalary
            say "[bold $nick] loses their job — drawing a new (non-college) career and losing all pay raises."
            assign_career $nick career
            finish_turn $nick
        }
        baby_girl  { do_baby $nick 1 "a baby girl"; finish_turn $nick }
        baby_boy   { do_baby $nick 1 "a baby boy";  finish_turn $nick }
        twins      { do_baby $nick 2 "twins";        finish_turn $nick }

        lawsuit    { do_lawsuit $nick; finish_turn $nick }
        spintowin  { do_spintowin $nick 50000; finish_turn $nick }

        married    { do_married $nick }           ;# STOP — respin handled inside
        graduation { do_graduation $nick }        ;# STOP
        collegecareer { assign_college_career $nick; respin $nick } ;# STOP

        house          { offer_house $nick }      ;# STOP — decision
        family         { ask_decision $nick family }
        risky          { ask_decision $nick risky }
        changecareer   { ask_decision $nick changecareer }
        returntoschool { ask_decision $nick school }

        retire     { do_retire $nick }
        default    { finish_turn $nick }
    }
}

##############################################################################
# SPACE EFFECTS
##############################################################################
proc Life::collect_salary {nick bonus} {
    variable psalary
    if {$psalary($nick) <= 0} return
    collect_from_bank $nick $psalary($nick)
    say "[bold $nick] collects salary [money $psalary($nick)]."
    if {$bonus} {
        collect_from_bank $nick 100000
        say "[bold $nick] landed on PAY DAY — [bold +[money 100000] bonus!]"
    }
}

proc Life::grant_raise {nick} {
    variable psalary
    variable psalmax
    if {$psalary($nick) <= 0} return
    if {$psalary($nick) >= $psalmax($nick)} {
        say "[bold $nick] is already at max salary ([money $psalmax($nick)])."
        return
    }
    incr psalary($nick) 10000
    if {$psalary($nick) > $psalmax($nick)} { set psalary($nick) $psalmax($nick) }
    say "[bold $nick] gets a PAY RAISE! New salary: [money $psalary($nick)]."
}

proc Life::draw_life {nick} {
    variable life_pile
    variable plife
    variable players
    variable psafe
    set val ""
    if {[llength $life_pile] > 0} {
        set val [lindex $life_pile 0]
        set life_pile [lrange $life_pile 1 end]
    } else {
        # Pile empty — steal a tile from a non-safe opponent who has one.
        foreach p $players {
            if {$p eq $nick || $psafe($p)} continue
            if {[llength $plife($p)] > 0} {
                set val [lindex $plife($p) end]
                set plife($p) [lrange $plife($p) 0 end-1]
                say "[bold $nick] takes a LIFE tile from [bold $p] (the pile is empty)!"
                break
            }
        }
        if {$val eq ""} { set val 100000 } ;# nothing to steal — a fresh tile
    }
    lappend plife($nick) $val
    say "[bold $nick] collects a LIFE tile. (Value revealed at the end!)"
}

proc Life::do_baby {nick count what} {
    variable pkids
    incr pkids($nick) $count
    say "[bold $nick] welcomes [bold $what]! ([money 5000] gift from each other player)"
    foreach p [others_active $nick] {
        transfer_money $p $nick 5000
    }
    draw_life $nick
}

proc Life::do_lawsuit {nick} {
    set targets [others_active $nick]
    if {[llength $targets] == 0} {
        say "[bold $nick] wins a lawsuit, but there's no one to collect from."
        return
    }
    # Auto-target the player with the most cash. Seeded from the first
    # target rather than a fixed -1 sentinel: every active player's cash is
    # currently kept >= 0 by pay_bank/transfer_money's auto-loan-on-shortfall,
    # so -1 always loses to a real balance today -- but that's an invariant
    # maintained elsewhere, not something this proc can rely on. If it ever
    # doesn't hold, a fixed sentinel would leave $best empty and crash
    # transfer_money on an empty nick instead of just picking someone.
    variable pmoney
    set best [lindex $targets 0]
    set bestv $pmoney($best)
    foreach p $targets { if {$pmoney($p) > $bestv} { set bestv $pmoney($p); set best $p } }
    say "[bold $nick] wins a LAWSUIT against [bold $best] — collects [money 100000]!"
    transfer_money $best $nick 100000
}

proc Life::do_spintowin {nick stake} {
    variable pmoney
    set bet $stake
    if {$pmoney($nick) < $bet} { set bet $pmoney($nick) }
    if {$bet < 1000} {
        say "[bold $nick] can't afford to play Spin to Win — skipping."
        return
    }
    set pick [expr {int(rand()*10)+1}]
    set roll [expr {int(rand()*10)+1}]
    say "[bold $nick] bets [money $bet] on number [bold $pick] — spins a [bold $roll]..."
    incr pmoney($nick) -$bet
    if {$roll == $pick} {
        set win [expr {$bet*10}]
        collect_from_bank $nick $win
        say "[bold $nick] WINS Spin to Win — [money $win]! \U0001F389"
    } else {
        say "[bold $nick] misses and loses the [money $bet] stake."
    }
}

proc Life::do_married {nick} {
    variable pmarried
    set pmarried($nick) 1
    say "[bold $nick] GETS MARRIED! Adds a peg and takes a LIFE tile. Now spinning for wedding gifts..."
    draw_life $nick
    set roll [expr {int(rand()*10)+1}]
    if {$roll >= 8} {
        say "[bold $nick] spun [bold $roll] — each other player gives [money 10000]!"
        foreach p [others_active $nick] { transfer_money $p $nick 10000 }
    } elseif {$roll >= 5} {
        say "[bold $nick] spun [bold $roll] — each other player gives [money 5000]!"
        foreach p [others_active $nick] { transfer_money $p $nick 5000 }
    } else {
        say "[bold $nick] spun [bold $roll] — no wedding gifts. Tough crowd."
    }
    respin $nick
}

proc Life::do_graduation {nick} {
    set roll [expr {int(rand()*10)+1}]
    if {$roll <= 2} {
        say "[bold $nick] spins [bold $roll] for graduation — squeaks by! Diploma earned."
    } else {
        say "[bold $nick] spins [bold $roll] for graduation — passes with flying colors!"
    }
    respin $nick
}

##############################################################################
# HOUSES & DECISIONS
##############################################################################
proc Life::offer_house {nick} {
    variable house_deeds
    variable cur_phase
    variable dec_kind
    variable dec_player
    variable dec_data
    set n [llength $house_deeds]
    set a [expr {int(rand()*$n)}]
    set b [expr {int(rand()*$n)}]
    while {$b == $a} { set b [expr {int(rand()*$n)}] }
    set dec_kind   "house"
    set dec_player $nick
    set dec_data   [list $a $b]
    set cur_phase  "house"
    show_house_offer $nick
}

proc Life::show_house_offer {nick} {
    variable house_deeds
    variable dec_data
    variable pmoney
    variable phouse
    variable game_gen
    variable pis_cpu
    lassign $dec_data a b
    set da [lindex $house_deeds $a]
    set db [lindex $house_deeds $b]
    set extra [expr {$phouse($nick) >= 0 ? " (selling your current home first)" : ""}]
    say "[bold $nick] may buy a house$extra. Cash: [money $pmoney($nick)]"
    say "  [bold !life pick 1] — [lindex $da 0] ([money [lindex $da 1]])"
    say "  [bold !life pick 2] — [lindex $db 0] ([money [lindex $db 1]])"
    say "  [bold !life skip] — buy nothing"
    start_turn_timer
    if {$pis_cpu($nick)} { utimer 2 [list Life::cpu_take_turn $nick $game_gen] }
}

proc Life::buy_house {nick deed_idx} {
    variable house_deeds
    variable phouse
    variable pmoney
    set deed [lindex $house_deeds $deed_idx]
    set price [lindex $deed 1]
    # Sell current home first if any.
    if {$phouse($nick) >= 0} {
        set old [lindex $house_deeds $phouse($nick)]
        collect_from_bank $nick [lindex $old 2]
        say "[bold $nick] sells [lindex $old 0] for [money [lindex $old 2]]."
    }
    pay_bank $nick $price
    set phouse($nick) $deed_idx
    say "[bold $nick] buys [bold [lindex $deed 0]] for [money $price]. (Cash: [money $pmoney($nick)])"
}

proc Life::ask_decision {nick kind} {
    variable cur_phase
    variable dec_kind
    variable dec_player
    variable game_gen
    variable pis_cpu
    set dec_kind   $kind
    set dec_player $nick
    set cur_phase  "decision"
    switch -- $kind {
        family       { say "[bold $nick]: Take the FAMILY path for an extra LIFE tile? [bold !life yes] / [bold !life no]" }
        risky        { say "[bold $nick]: Take the RISKY road (a Spin to Win gamble) or play it SAFE (a LIFE tile)? [bold !life yes] = risky / [bold !life no] = safe" }
        changecareer { say "[bold $nick]: CHANGE to a new college career, or take a [money 20000] salary boost? [bold !life yes] = new career / [bold !life no] = raise" }
        school       { say "[bold $nick]: Go to NIGHT SCHOOL for [money 50000] (a [money 20000] salary boost)? [bold !life yes] / [bold !life no]" }
    }
    start_turn_timer
    if {$pis_cpu($nick)} { utimer 2 [list Life::cpu_take_turn $nick $game_gen] }
}

# Unified responder for pending house/decision phases.
proc Life::cmd_respond {nick choice} {
    variable state
    variable cur_phase
    variable dec_kind
    variable dec_player
    variable dec_data
    if {$state ne "running"}     { reject "No game running."; return }
    if {$nick ne $dec_player}    { reject "$nick: There's no pending choice for you."; return }

    if {$cur_phase eq "house"} {
        switch -- $choice {
            1 - 2  { buy_house $nick [lindex $dec_data [expr {$choice-1}]] }
            skip - no { say "[bold $nick] decides not to buy a house." }
            default { reject "$nick: Pick [bold 1], [bold 2], or [bold skip]."; return }
        }
        clear_decision
        respin $nick
        return
    }

    if {$cur_phase ne "decision"} { reject "$nick: Nothing to answer right now."; return }
    set yes [expr {$choice eq "yes" || $choice eq "1"}]

    switch -- $dec_kind {
        family {
            if {$yes} { say "[bold $nick] takes the family path."; draw_life $nick } \
            else      { say "[bold $nick] stays on the main path." }
        }
        risky {
            if {$yes} { say "[bold $nick] takes the RISKY road."; do_spintowin $nick 50000 } \
            else      { say "[bold $nick] plays it safe."; draw_life $nick }
        }
        changecareer {
            if {$yes} { say "[bold $nick] changes careers."; assign_college_career $nick } \
            else      { say "[bold $nick] takes a salary boost."; grant_raise $nick; grant_raise $nick }
        }
        school {
            if {$yes} {
                say "[bold $nick] pays [money 50000] for night school."
                pay_bank $nick 50000
                grant_raise $nick; grant_raise $nick
            } else { say "[bold $nick] skips night school." }
        }
    }
    clear_decision
    respin $nick
}

proc Life::clear_decision {} {
    variable dec_kind;   set dec_kind   ""
    variable dec_player; set dec_player ""
    variable dec_data;   set dec_data   {}
}

##############################################################################
# LONG-TERM INVESTMENTS
##############################################################################
proc Life::cmd_invest {nick} {
    variable state
    variable cur_phase
    variable plti
    variable pmoney
    if {$state ne "running"}   { reject "No game running."; return }
    if {$nick ne [cur_player]} { reject "$nick: Not your turn."; return }
    if {$cur_phase ne "spin"}  { reject "$nick: You can only invest at the start of your turn (before spinning)."; return }
    if {$plti($nick) != 0}     { reject "$nick: You already hold a Long-Term Investment (#$plti($nick))."; return }
    if {$pmoney($nick) < 10000} { reject "$nick: You need [money 10000] to invest."; return }
    pay_bank $nick 10000
    set num [expr {int(rand()*9)+1}]   ;# numbers 1-9 like the real LTI cards
    set plti($nick) $num
    say "[bold $nick] buys a Long-Term Investment on number [bold $num] — collect [money 5000] whenever ANY player spins a $num!"
}

##############################################################################
# MONEY MECHANICS (with auto bank loans on shortfall)
##############################################################################
proc Life::collect_from_bank {nick amount} {
    variable pmoney
    if {![info exists pmoney($nick)] || ![string is integer -strict $amount] || $amount < 0} {
        putlog "Life ERROR: invalid bank collection: nick=|$nick| amount=|$amount|"
        return
    }
    incr pmoney($nick) $amount
}

proc Life::take_loan {nick} {
    variable pmoney
    variable ploans
    incr pmoney($nick) 20000
    incr ploans($nick)
    say "[bold $nick] takes a [money 20000] bank loan (repay [money 25000] at retirement)."
}

proc Life::pay_bank {nick amount} {
    variable pmoney
    if {![info exists pmoney($nick)] || ![string is integer -strict $amount] || $amount < 0} {
        putlog "Life ERROR: invalid bank payment: nick=|$nick| amount=|$amount|"
        return
    }
    while {$pmoney($nick) < $amount} { take_loan $nick }
    incr pmoney($nick) -$amount
}

proc Life::transfer_money {from to amount} {
    variable pmoney
    if {![info exists pmoney($from)] || ![info exists pmoney($to)] ||
        ![string is integer -strict $amount] || $amount < 0} {
        putlog "Life ERROR: invalid transfer: from=|$from| to=|$to| amount=|$amount|"
        return
    }
    while {$pmoney($from) < $amount} { take_loan $from }
    incr pmoney($from) -$amount
    incr pmoney($to)    $amount
}

##############################################################################
# RETIREMENT & SCORING
##############################################################################
proc Life::do_retire {nick} {
    variable pmoney
    variable ploans
    variable phouse
    variable pkids
    variable house_deeds
    variable estates
    variable plife
    variable psafe
    variable pretired

    say "[bold $nick] reaches [bold RETIREMENT]!"

    # Sell house back to the bank.
    if {$phouse($nick) >= 0} {
        set deed [lindex $house_deeds $phouse($nick)]
        collect_from_bank $nick [lindex $deed 2]
        say "[bold $nick] sells [lindex $deed 0] for [money [lindex $deed 2]]."
        set phouse($nick) -1
    }
    # Retirement gift from children: $10,000 each.
    if {$pkids($nick) > 0} {
        set gift [expr {$pkids($nick)*10000}]
        collect_from_bank $nick $gift
        say "[bold $nick] collects [money $gift] in retirement gifts from $pkids($nick) child(ren)."
    }
    # Repay outstanding loans with interest, after the house is sold. Any
    # shortfall stays as negative cash and counts against the final score
    # (borrowing more to cover it used to leave the player richer).
    if {$ploans($nick) > 0} {
        set owed [expr {$ploans($nick)*25000}]
        say "[bold $nick] repays $ploans($nick) loan(s): [money $owed]."
        incr pmoney($nick) -$owed
        set ploans($nick) 0
        if {$pmoney($nick) < 0} { say "[bold $nick] retires [money [expr {-$pmoney($nick)}]] in debt." }
    }

    # Choose Millionaire Estates (bonus tile, tiles NOT safe) vs Countryside
    # Acres (no bonus, tiles safe). Auto: go for the estates if there's a tile
    # left and you're comfortably in the black; otherwise play it safe.
    if {[llength $estates] > 0 && $pmoney($nick) >= 200000} {
        set tile [lindex $estates 0]
        set estates [lrange $estates 1 end]
        lappend plife($nick) $tile
        set psafe($nick) 0
        say "[bold $nick] retires at [bold Millionaire Estates] and grabs a premium LIFE tile!"
    } else {
        set psafe($nick) 1
        say "[bold $nick] retires at [bold Countryside Acres] — LIFE tiles are safe."
    }

    set pretired($nick) 1
    advance_turn
}

proc Life::do_final_scoring {} {
    variable players
    variable pmoney
    variable plife
    variable state
    say "[bold ══════ EVERYONE HAS RETIRED ══════]"
    set best ""; set bestv -1
    foreach p $players {
        set tiles 0
        foreach v $plife($p) { incr tiles $v }
        set total [expr {$pmoney($p)+$tiles}]
        set nt [llength $plife($p)]
        say "  [bold $p]: cash [money $pmoney($p)] + $nt LIFE tile(s) [money $tiles] = [bold [money $total]]"
        if {$total > $bestv} { set bestv $total; set best $p }
    }
    if {$best ne ""} {
        say "[bold WINNER:] [bold $best] wins The Game of LIFE with [money $bestv]! \U0001F3C6"
    } else {
        say "No winner could be determined."
    }
    end_game
}

##############################################################################
# TURN FLOW
##############################################################################
proc Life::respin {nick} {
    variable state
    variable cur_phase
    variable game_gen
    variable pis_cpu
    if {$state ne "running"} return
    set cur_phase "spin"
    say "[bold $nick] — spin again: [bold !life spin]"
    start_turn_timer
    if {$pis_cpu($nick)} { utimer 2 [list Life::cpu_take_turn $nick $game_gen] }
}

proc Life::finish_turn {nick} {
    variable state
    variable cur_phase
    if {$state ne "running"} return
    set cur_phase "done"
    advance_turn
}

##############################################################################
# STATUS / INFO
##############################################################################
proc Life::cmd_status {nick} {
    variable state
    variable players
    variable pmoney
    variable psalary
    variable pcareer
    variable ppos
    variable path
    variable pkids
    variable pmarried
    variable phouse
    variable house_deeds
    variable ploans
    variable pretired
    if {$state eq "idle"}  { to_player $nick "No game running. Type [bold !life start]"; return }
    if {$state eq "lobby"} { to_player $nick "Lobby open — [llength $players] player(s): [join $players {, }]"; return }
    to_player $nick "[bold ── LIFE STATUS ──]"
    foreach p $players {
        if {$pretired($p)} { to_player $nick "  [bold $p]: RETIRED — cash [money $pmoney($p)]"; continue }
        set job [expr {$pcareer($p) ne "" ? $pcareer($p) : "no job"}]
        set fam [expr {$pmarried($p) ? "married" : "single"}]
        set kids "$pkids($p) kid(s)"
        set ho  [expr {$phouse($p) >= 0 ? ", [lindex [lindex $house_deeds $phouse($p)] 0]" : ""}]
        set ln  [expr {$ploans($p) > 0 ? ", $ploans($p) loan(s)" : ""}]
        set cur [expr {$p eq [cur_player] ? " ← TURN" : ""}]
        to_player $nick "  [bold $p]: [money $pmoney($p)] | $job | [dict get [lindex $path $ppos($p)] name] | $fam, $kids$ho$ln$cur"
    }
}

proc Life::cmd_me {nick {target ""}} {
    variable state
    variable players
    variable pmoney;  variable psalary; variable psalmax; variable ptax
    variable pcareer; variable pkids;   variable pmarried; variable phouse
    variable house_deeds; variable ploans; variable plti; variable plife; variable ppos; variable path
    variable pcollege
    if {$state ne "running"} { to_player $nick "No game running."; return }
    if {$target eq ""} { set target $nick }
    set resolved [find_player $target]
    if {$resolved ne ""} { set target $resolved }
    # Strip IRC control/formatting bytes (^B, ^C, ^O, etc.) from the untrusted
    # target token so it can't be reflected into the bot's channel output as
    # colour/bold/reset codes. Valid IRC nicks never contain these characters,
    # so this never affects a legitimate player lookup.
    regsub -all {[\x00-\x1f\x7f]} $target "" target
    if {[lsearch -exact $players $target] < 0} { to_player $nick "$target is not in this game."; return }
    # pcollege was tracked (set once, at cmd_college/cmd_career) but never
    # actually shown anywhere -- !life me displayed everything else about a
    # player except which path they started on. Surfaced here rather than
    # dropped, since the data was already being kept correctly.
    set job [expr {$pcareer($target) ne "" ? $pcareer($target) : "unemployed"}]
    set path_taken [expr {$pcollege($target) ? "College" : "Career"}]
    set ho  [expr {$phouse($target) >= 0 ? [lindex [lindex $house_deeds $phouse($target)] 0] : "none"}]
    set lti [expr {$plti($target) != 0 ? "#$plti($target)" : "none"}]
    to_player $nick "[bold $target] — Cash: [money $pmoney($target)] | Career: $job (salary [money $psalary($target)], tax [money $ptax($target)]) | Started: $path_taken"
    to_player $nick "  Family: [expr {$pmarried($target) ? {married} : {single}}], $pkids($target) kid(s) | House: $ho | Loans: $ploans($target) | LTI: $lti | LIFE tiles: [llength $plife($target)]"
    to_player $nick "  Position: [dict get [lindex $path $ppos($target)] name]"
}

##############################################################################
# QUIT / END
##############################################################################
proc Life::cmd_quit {nick} {
    variable state
    variable players
    variable pretired
    variable pis_cpu
    variable game_gen
    if {$state eq "lobby"} {
        set i [lsearch -exact $players $nick]
        if {$i < 0} { reject "$nick: You're not in the lobby."; return }
        set players [lreplace $players $i $i]
        unset -nocomplain pis_cpu($nick)
        say "[bold $nick] left the lobby. ([llength $players] player(s))"
        if {[llength $players] == 0} {
            say "Lobby empty. Game cancelled."
            incr game_gen
            init_state
        }
        return
    }
    if {$state ne "running"} return
    if {[lsearch -exact $players $nick] < 0} { reject "$nick: Not in this game."; return }
    if {$pretired($nick)} { reject "$nick: You've already retired."; return }
    set was_current [expr {$nick eq [cur_player]}]
    say "[bold $nick] retires early and leaves the game."
    set pretired($nick) 1
    set humans 0
    foreach p [active_players] { if {!$pis_cpu($p)} { incr humans } }
    if {$humans == 0} {
        if {[llength [active_players]] > 0} { say "Only CPU players are left — ending the game." }
        do_final_scoring
        return
    }
    if {$was_current} { advance_turn }
}

proc Life::cmd_end {nick hand chan} {
    variable game_channel
    if {![matchattr $hand mno|mno $chan] && ![isop $nick $chan]} { reject "$nick: Ops only."; return }
    set ch $game_channel
    if {$ch eq ""} { reject "$nick: No active LIFE game."; return }
    end_game
    putserv "PRIVMSG $ch :[bold $nick] (op) force-ended the game."
    putserv "PRIVMSG $ch :Game ended. Type [bold !life start] for a new game."
}

proc Life::end_game {} {
    variable game_gen
    incr game_gen
    init_state
}

##############################################################################
# CPU AI
##############################################################################
proc Life::cpu_take_turn {nick gen} {
    variable state
    variable cur_phase
    variable pis_cpu
    variable pretired
    variable game_gen
    if {![valid_nick $nick]}   return
    if {$state ne "running"}   return
    if {$gen != $game_gen}     return
    if {$nick ne [cur_player]} return
    if {!$pis_cpu($nick)}      return
    if {$pretired($nick)}      return

    switch -- $cur_phase {
        firstchoice {
            if {rand() < 0.5} { cmd_college $nick } else { cmd_career $nick }
        }
        spin {
            variable plti
            variable pmoney
            if {$plti($nick) == 0 && $pmoney($nick) > 80000 && rand() < 0.25} {
                cmd_invest $nick
            }
            do_spin $nick
        }
        house {
            variable dec_data
            variable house_deeds
            variable pmoney
            # Buy the cheaper deed if it leaves a healthy cushion, else skip.
            set a [lindex $dec_data 0]; set b [lindex $dec_data 1]
            set pa [lindex [lindex $house_deeds $a] 1]
            set pb [lindex [lindex $house_deeds $b] 1]
            if {$pa <= $pb} { set cheap 1; set cprice $pa } else { set cheap 2; set cprice $pb }
            if {$pmoney($nick) - $cprice > 50000} {
                cmd_respond $nick $cheap
            } else {
                cmd_respond $nick skip
            }
        }
        decision {
            variable dec_kind
            switch -- $dec_kind {
                family       { cmd_respond $nick yes }
                risky        { cmd_respond $nick [expr {rand() < 0.3 ? "yes" : "no"}] }
                changecareer { cmd_respond $nick no }
                school       {
                    variable pmoney
                    cmd_respond $nick [expr {$pmoney($nick) > 120000 ? "yes" : "no"}]
                }
                default      { cmd_respond $nick no }
            }
        }
        done    { advance_turn }
        default { }
    }
}

##############################################################################
# HELP
##############################################################################
proc Life::cmd_help {nick {topic ""}} {
    switch -- [string tolower [string trim $topic]] {
        start -
        join -
        lobby {
            to_player $nick "[bold LIFE - start/join:] [bold !life start] opens a 30-second join lobby (2-4 players). [bold !life join] takes an open seat. CPU fills any empty seats when the lobby closes."
        }
        college -
        career {
            to_player $nick "[bold LIFE - college/career:] on your first turn, [bold !life college] takes on debt now for a better-paying career later; [bold !life career] gets you paid sooner with a starting job."
        }
        spin -
        roll {
            to_player $nick "[bold LIFE - spin:] [bold !life spin] (alias [bold !life roll]) spins the spinner (1-10) and moves you forward on your turn."
        }
        invest {
            to_player $nick "[bold LIFE - invest:] [bold !life invest] buys a [money 10000] Long-Term Investment at the start of your turn (before spinning) — pays [money 5000] whenever any player spins that number."
        }
        yes -
        no -
        pick -
        buy -
        skip -
        decision {
            to_player $nick "[bold LIFE - decisions:] [bold !life yes] / [bold !life no] answer a pending life choice. [bold !life pick <1|2>] (alias [bold buy]) chooses a house deed when offered. [bold !life skip] declines an optional choice."
        }
        status {
            to_player $nick "[bold LIFE - status:] [bold !life status] lists all players: cash, job, board position, and family."
        }
        me {
            to_player $nick "[bold LIFE - me:] [bold !life me \[nick\]] shows detailed holdings for you, or another player if given."
        }
        quit -
        end {
            to_player $nick "[bold LIFE - quit/end:] [bold !life quit] retires early or forfeits and leaves. [bold !life end] (ops only) force-ends the game."
        }
        default {
            to_player $nick "[bold THE GAME OF LIFE — use !life <command>]"
            to_player $nick "  [bold start] / [bold join]        — open / join a lobby (2-4 players)"
            to_player $nick "  [bold college] / [bold career]    — choose your path on your first turn"
            to_player $nick "  [bold spin]                — spin the spinner and move (alias: roll)"
            to_player $nick "  [bold invest]              — buy a [money 10000] Long-Term Investment (before spinning)"
            to_player $nick "  [bold yes] / [bold no]            — answer a pending life choice"
            to_player $nick "  [bold pick <1|2>]          — choose a house deed (alias: buy)"
            to_player $nick "  [bold skip]                — decline an optional choice"
            to_player $nick "  [bold status]              — all players: cash, job, position, family"
            to_player $nick "  [bold me \[nick\]]            — detailed holdings"
            to_player $nick "  [bold quit]                — retire early / leave"
            to_player $nick "  [bold end]                 — (ops only) force-end the game"
            to_player $nick "  [bold output \[mode\]]        — where replies to you go (ops can change it)"
            to_player $nick "  [bold !lifehelp <topic>]   — details on: start, college, spin, invest, decision, status, me, quit"
        }
    }
}

##############################################################################
# COMMAND DISPATCHER
##############################################################################
# BUG FIX: "buy" used to be its own switch case hardcoding
# `cmd_respond $nick 1` -- typing bare "!life buy" during a house decision
# silently bought deed #1 regardless of which deed the player actually
# wanted, and "!life buy 2" bought deed #1 too, since the "2" was simply
# discarded. "buy" is now a true alias of "pick" (falls through to the same
# body): "!life buy 2" buys deed #2, and a bare "!life buy" with no
# argument now prompts via cmd_respond's own unrecognized-choice handling
# ("Pick 1, 2, or skip") instead of silently guessing deed #1.
# Wrapper: records who is invoking so rejection replies can reach them, and
# clears it afterwards so a later timer / CPU path never replies to a stale nick.
proc Life::pub_life {nick uhost hand chan text} {
    variable cur_nick
    variable cur_uhost
    variable cur_chan
    set cur_nick $nick
    set cur_uhost ""
    set cur_chan $chan
    set rc [catch {Life::pub_life_run $nick $uhost $hand $chan $text} err opts]
    set cur_nick ""
    set cur_uhost ""
    set cur_chan ""
    if {$rc} { return -options $opts $err }
}

proc Life::pub_life_run {nick uhost hand chan text} {
    variable game_channel
    variable pis_cpu
    if {![channel_allowed $chan]} return
    if {[info exists ::Life::state] && $::Life::state ne "idle" &&
        [string tolower $chan] ne [string tolower $game_channel]} return
    # Record the invoking user's host so Life::reject can rate-limit rejection
    # replies per-host for this dispatch.
    variable cur_uhost
    set cur_uhost [string tolower $uhost]
    # A CPU seat is driven only by the internal cpu_take_turn timer. If a human
    # /nicks to (or joins under) a CPU seat's name, they'd otherwise pass the
    # per-command "is it your turn" checks and could spin/choose/answer on the
    # bot player's behalf. Reject any real user command coming from a nick that
    # is currently a CPU-flagged player (matched case-insensitively, like every
    # other player lookup). This proc is only ever reached by user input;
    # cpu_take_turn calls the cmd_* procs directly, so it's unaffected.
    set actual [find_player $nick]
    if {$actual ne ""} { set nick $actual }
    if {[info exists pis_cpu($nick)] && $pis_cpu($nick)} { return }
    set args [regexp -all -inline {\S+} $text]
    set cmd  [string tolower [lindex $args 0]]
    set rest [lrange $args 1 end]
    switch -- $cmd {
        start    { cmd_start $nick $chan }
        join     { cmd_join  $nick }
        college  { cmd_college $nick }
        career   { cmd_career  $nick }
        spin     -
        roll     { cmd_spin   $nick }
        invest   { cmd_invest $nick }
        yes      { cmd_respond $nick yes }
        no       { cmd_respond $nick no }
        skip     { cmd_respond $nick skip }
        pick     -
        buy      { cmd_respond $nick [string tolower [lindex $rest 0]] }
        status   { if {[check_spam_ratelimit [string tolower $uhost]]} { cmd_status $nick } }
        me       { if {[check_spam_ratelimit [string tolower $uhost]]} { cmd_me $nick [lindex $rest 0] } }
        quit     { cmd_quit $nick }
        end      { cmd_end  $nick $hand $chan }
        output  { if {[check_spam_ratelimit [string tolower $uhost]]} { cmd_output $nick $hand [string tolower [lindex $rest 0]] $chan } }
        help     { if {[check_spam_ratelimit [string tolower $uhost]]} { cmd_help $nick [lindex $rest 0] } }
        default  { if {[check_spam_ratelimit [string tolower $uhost]]} { to_player $nick "Unknown command. Type [bold !life help] for a list." } }
    }
}

proc Life::pub_lifehelp {nick uhost hand chan text} {
    if {![channel_allowed $chan]} return
    if {[info exists ::Life::state] && $::Life::state ne "idle" &&
        [string tolower $chan] ne [string tolower $::Life::game_channel]} return
    variable cur_nick
    variable cur_uhost
    variable cur_chan
    set cur_nick $nick
    set cur_uhost [string tolower $uhost]
    set cur_chan $chan
    set rc [catch {
        if {[check_spam_ratelimit [string tolower $uhost]]} {
            cmd_help $nick [lindex [split [string trim $text]] 0]
        }
    } err opts]
    set cur_nick ""
    set cur_uhost ""
    set cur_chan ""
    if {$rc} { return -options $opts $err }
}

# A player who changes nick keeps their seat.
proc Life::on_nick {nick uhost hand chan newnick} {
    variable state
    variable game_channel
    variable players
    variable pis_cpu
    variable dec_player
    variable cpu_names
    if {$state eq "idle" || ![string equal -nocase $chan $game_channel]} return
    set old [find_player $nick]
    if {$old eq "" || $pis_cpu($old) || $old eq $newnick} return
    set other [find_player $newnick]
    if {$other ne "" && $other ne $old} return
    if {[lsearch -exact -nocase $cpu_names $newnick] >= 0} return
    lset players [lsearch -exact $players $old] $newnick
    foreach arr {pmoney ppos psalary psalmax ptax pcareer pcollege pkids
                 pmarried phouse ploans plti plife pstarted pretired psafe pis_cpu} {
        upvar #0 ::Life::$arr a
        if {[info exists a($old)]} { set a($newnick) $a($old); unset a($old) }
    }
    if {$dec_player eq $old} { set dec_player $newnick }
}

##############################################################################
# BINDINGS
##############################################################################
catch { unbind pub - "!life" Life::pub_life }
catch { unbind pub - "!gol"  Life::pub_life }
catch { unbind pub - "!lifehelp" Life::pub_lifehelp }
bind pub - "!life" Life::pub_life
bind pub - "!gol"  Life::pub_life
bind pub - "!lifehelp" Life::pub_lifehelp
catch { unbind nick - * Life::on_nick }
bind nick - * Life::on_nick
foreach ev {rehash} { catch { unbind evnt - $ev Life::on_rehash }; bind evnt - $ev Life::on_rehash }
foreach ev {prerestart die sigterm sigquit} {
    catch { unbind evnt - $ev Life::on_shutdown }
    bind evnt - $ev Life::on_shutdown
}
unset ev

# Fresh interpreter after .restart/.die: pick up the saved game, if any.
if {$::Life::state eq "idle"} { Life::restore_saved_game }

putlog "Life: loaded on $Life::channel — type !life start to play, !lifehelp for commands."

##############################################################################
# END life.tcl
##############################################################################
