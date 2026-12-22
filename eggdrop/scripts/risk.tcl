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
# risk.tcl — Classic RISK (World Domination) for Eggdrop IRC
#            (Eggdrop 1.9+ / Tcl 8.5+)
#
# 2 to 6 players. CPU fills empty slots. Faithful to the classic 42-territory,
# 6-continent World Domination rules (Parker Brothers 1993 / Hasbro 2015):
#   reinforce (territories/3 + continent bonuses + card sets) → attack → fortify,
#   territory cards, escalating set values, continent control, elimination.
#
# Deliberate IRC adaptations (documented so they're not mistaken for bugs):
#   * Initial placement is automated: territories are dealt out evenly and the
#     remaining starting troops are scattered randomly across each player's
#     territories. A 42-territory hand-placement phase is unplayable over IRC.
#   * The defender always rolls the maximum dice allowed (best defensive odds),
#     so battles resolve in a single command with no defender prompt.
#   * A forced card trade-in triggered mid-attack by eliminating a player has
#     its bonus troops auto-deployed onto the trader's largest stack.
#   * The 2-player "neutral army" variant is not implemented; two humans simply
#     play head to head (CPUs can also be added).
#
# Channel scope: set channels_cfg (below) to a list of channels !risk and
# !riskhelp will respond in, or leave it empty to allow every channel the bot
# is on. Game state itself is global (one lobby/game at a time, not
# per-channel), so this only controls WHERE a lobby may be opened from --
# !risk start claims the invoking channel for that game until it ends.
#
# Channel commands (use !risk <command>):
#   start                 — open a join lobby (duration from join_secs)
#   join                  — join the open lobby
#   place <terr> <n>      — deploy n new troops onto a territory you own
#   trade <a> <b> <c>     — trade a card set in (uses your !risk cards numbers)
#   attack <from> <to> [dice] — attack an adjacent enemy territory
#   advance <n>           — move n troops into a territory you just captured
#   fortify <from> <to> <n>   — end-of-turn move along a chain you control
#   done                  — finish the current phase (deploy → attack → fortify → end)
#   map [continent]       — show the board / a continent
#   status                — players, troop totals, territory counts, cards
#   terr [nick]           — list a player's territories
#   adj <terr>            — show a territory's neighbours
#   cards                 — show your hand (with numbers for trading)
#   quit                  — resign from the game
#   end                   — (ops only) force-end the game
#   help                  — command reference [topic] (also: !riskhelp)
##############################################################################

# saved data lives in <eggdrop>/data, see datadir.tcl
source [file join [file dirname [file normalize [info script]]] datadir.tcl]
namespace eval Risk {

    # ── Config (never changes at runtime) ──────────────────────────────────
    # Which channel(s) !risk/!riskhelp respond in. Empty list = every channel
    # the bot is on. Non-empty = only those channels (case-insensitive exact
    # names, not glob patterns). Since game state below is global (one game at
    # a time, not per-channel), this only widens or narrows WHERE a lobby may
    # be opened from -- it does not let two games run at once in two channels.
    variable channels_cfg {}

    # Validate channels_cfg once at load time so a malformed edit can't turn
    # every !risk/!riskhelp call into a Tcl error. Entries are exact channel
    # names, trimmed and length/shape-checked; bad ones are dropped and logged
    # rather than trusted.
    if {[catch { llength $channels_cfg } _cc_n]} {
        putlog "Risk: channels_cfg is not a valid list; forcing an empty list (every channel)."
        set channels_cfg {}
    } else {
        set _cc_clean {}
        set _cc_bad 0
        foreach _cc $channels_cfg {
            set _cc [string trim $_cc]
            if {[string length $_cc] < 2 || [string length $_cc] > 64 ||
                ![string match {[#&+!]*} $_cc] ||
                [regexp {[[:cntrl:][:space:],]} $_cc]} {
                incr _cc_bad
                continue
            }
            lappend _cc_clean $_cc
        }
        if {$_cc_bad > 0} {
            putlog "Risk: dropped $_cc_bad invalid channel entr(y/ies) from channels_cfg."
        }
        if {[llength $_cc_clean] > 64} {
            putlog "Risk: channels_cfg has more than 64 entries; keeping the first 64."
            set _cc_clean [lrange $_cc_clean 0 63]
        }
        set channels_cfg $_cc_clean
        unset -nocomplain _cc _cc_clean _cc_bad
    }
    unset -nocomplain _cc_n

    # channel is now RUNTIME STATE, not config: it's the channel the
    # current/most-recent game (lobby or running) occupies. It starts empty
    # (no game yet) and is set by cmd_start from the invoking channel. Kept as
    # a namespace variable (not re-declared with a value) so a re-source never
    # clobbers a live game's channel out from under it.
    variable channel
    if {![info exists channel]} { set channel "" }

    # Where replies meant for ONE player go (help, map/status/terr/adj, cards,
    # and the "not your turn"-style error replies): notice | msg | channel | chnotice
    #   notice    NOTICE to the player only (default)
    #   msg       private PRIVMSG to the player only
    #   channel   PRIVMSG in the channel (the original behaviour)
    #   chnotice  NOTICE to the whole channel
    # Game events everyone follows (turns, deploys, battles, captures, results)
    # always stay in the channel. Your hand (!risk cards) is never sent to the
    # channel: it goes by NOTICE, or by PRIVMSG when output_mode is "msg".
    # Ops can change the mode live with "!risk output <mode>".
    variable output_mode "notice"
    set output_mode [string tolower [string trim $output_mode]]
    if {[lsearch -exact {notice msg channel chnotice} $output_mode] < 0} {
        putlog "Risk: output_mode must be notice, msg, channel or chnotice; using notice."
        set output_mode notice
    }
    variable join_secs   30         ;# lobby window (seconds)
    variable turn_secs   120        ;# idle seconds before a turn is auto-resolved
    variable max_players 6
    variable cpu_names   {Napoleon Caesar Hannibal Zhukov Patton Sun-Tzu Khan}

    # Per-host flood throttle for output-heavy read-only commands (see spam_ok /
    # pub_risk). last_spam_time is NOT reset by init_state (so a game restart
    # can't clear a spammer's cooldown) and is guarded so a re-source preserves
    # it. spam_cooldown_secs is the per-host window in seconds.
    variable spam_cooldown_secs 15
    variable last_spam_time
    if {![info exists last_spam_time]} { array set last_spam_time {} }
    # Commands EXEMPT from the throttle: state-changing / turn-gated gameplay,
    # which are naturally rate-limited by turn and phase. Everything else
    # (map/status/terr/adj/cards/help + the empty/unknown echoes) is throttled.
    variable nothrottle {
        start join place deploy trade attack advance fortify move
        done skip end-phase quit end output
    }

    # Declare all runtime variables (values set by init_state below).
    variable state;          variable players
    variable pis_cpu;        variable pelim
    variable pcards
    variable towner;         variable tarmies
    variable cur_idx;        variable cur_phase
    variable to_place;       variable trades_done
    variable must_trade;     variable captured_turn
    variable pending_advance
    variable fortified
    variable deck;           variable discard
    # Timer ids must survive a rehash: Eggdrop keeps the utimers themselves,
    # and a `variable name ""` line would orphan them on every re-source.
    variable lobby_timer_id
    if {![info exists lobby_timer_id]} { set lobby_timer_id "" }
    variable turn_timer_id
    if {![info exists turn_timer_id]} { set turn_timer_id "" }
    # Human turns in a row that timed out with nobody typing; the game is
    # abandoned after max_idle_timeouts.
    variable idle_timeouts
    if {![info exists idle_timeouts]} { set idle_timeouts 0 }
    variable max_idle_timeouts 8
    # game_gen MUST survive a re-source/rehash. It is the generation token that
    # in-flight utimer callbacks check against; resetting it to 0 here would make
    # the live game's own pending callbacks look "stale" and silently no-op.
    # `variable game_gen 0` re-assigns on every re-eval, so guard it.
    variable game_gen
    if {![info exists game_gen]} { set game_gen 0 }

    # Static board data (built once at load by init_board).
    variable adj                  ;# array: terr -> list of neighbour terrs
    variable cdesign              ;# array: terr -> infantry|cavalry|artillery
    variable terrlist     {}      ;# ordered list of the 42 territory keys
    variable tdisp                ;# array: terr -> display name
    variable cont_members         ;# array: continent -> list of terrs
    variable cont_bonus           ;# array: continent -> troop bonus
    variable cont_disp            ;# array: continent -> display name
    variable cont_order   {na sa eu af as au}

    # A .restart or .die throws the interpreter (and every utimer) away. The
    # game is written here on the way down and picked up again on the next
    # load if it is younger than resume_max_age seconds.
    variable state_file [file join [::datadir::dir risk scripts/risk_state.dat*] risk_state.dat]
    variable resume_max_age 900
}

##############################################################################
# STATE RESET
##############################################################################
# Always-run initialiser — called at load time AND by end_game. Resets every
# piece of mutable game state to a clean idle baseline. Static board data is
# NOT touched here (init_board owns it).
proc Risk::init_state {} {
    foreach tv {lobby_timer_id turn_timer_id} {
        set ns_var "::Risk::${tv}"
        if {[set $ns_var] ne ""} { catch {killutimer [set $ns_var]} ; set $ns_var "" }
    }
    variable state;           set state           "idle"
    variable players;         set players         {}
    variable cur_idx;         set cur_idx         0
    variable cur_phase;       set cur_phase       "idle"
    variable to_place;        set to_place        0
    variable trades_done;     set trades_done     0
    variable must_trade;      set must_trade      0
    variable captured_turn;   set captured_turn   0
    variable pending_advance; set pending_advance {}
    variable fortified;       set fortified       0
    variable deck;            set deck            {}
    variable discard;         set discard         {}
    variable idle_timeouts;   set idle_timeouts   0
    # game_gen is NOT reset — it is incremented by end_game to invalidate stale
    # in-flight utimer callbacks from a previous game.
    foreach arr {pis_cpu pelim pcards towner tarmies} {
        variable $arr
        array unset $arr
        array set   $arr {}
    }
}

# Decide whether it is safe to wipe state on a (re)source. Mirrors the monopoly
# logic: always safe on first load or when idle/lobby; only preserve a genuinely
# running game whose player arrays are intact.
proc Risk::_state_integrity_ok {} {
    # This is intentionally strict: preserving a half-corrupt running game
    # across a re-source is worse than cleanly ending it.
    variable state; variable players; variable cur_idx; variable cur_phase
    variable pelim; variable pcards; variable pis_cpu
    variable towner; variable tarmies; variable terrlist
    variable deck; variable discard
    variable pending_advance; variable to_place; variable must_trade
    variable fortified; variable captured_turn; variable trades_done
    if {$state ne "running"} { return 1 }
    if {[llength $players] < 2 || [llength $players] > 6} { return 0 }
    if {[llength [lsort -unique $players]] != [llength $players]} { return 0 }
    if {$cur_idx < 0 || $cur_idx >= [llength $players]} { return 0 }
    if {[lsearch -exact {reinforce attack fortify done} $cur_phase] < 0} { return 0 }
    foreach p $players {
        if {![plain_word $p]} { return 0 }
        if {![info exists pelim($p)] || ![string is boolean -strict $pelim($p)]} { return 0 }
        if {![info exists pis_cpu($p)] || ![string is boolean -strict $pis_cpu($p)]} { return 0 }
        if {![info exists pcards($p)]} { return 0 }
    }
    if {[array size towner] != [llength $terrlist] ||
        [array size tarmies] != [llength $terrlist]} { return 0 }
    foreach t $terrlist {
        if {![info exists towner($t)] || ![info exists tarmies($t)]} { return 0 }
        if {$towner($t) ne "?" && [lsearch -exact $players $towner($t)] < 0} { return 0 }
        # A just-captured territory holds 0 until the advance is resolved.
        set floor [expr {[llength $pending_advance] == 4 && [lindex $pending_advance 1] eq $t ? 0 : 1}]
        if {![string is integer -strict $tarmies($t)] || $tarmies($t) < $floor} { return 0 }
    }
    if {![info exists deck] || ![info exists discard]} { return 0 }
    set allcards {}
    foreach p $players {
        foreach id $pcards($p) {
            if {![string is integer -strict $id] || $id < 0 || $id > 43} { return 0 }
            lappend allcards $id
        }
    }
    foreach pile [list $deck $discard] {
        foreach id $pile {
            if {![string is integer -strict $id] || $id < 0 || $id > 43} { return 0 }
            lappend allcards $id
        }
    }
    if {[llength $allcards] != 44 || [llength [lsort -unique $allcards]] != 44} { return 0 }
    if {![string is integer -strict $to_place] || $to_place < 0} { return 0 }
    if {![string is integer -strict $must_trade] || $must_trade ni {0 1}} { return 0 }
    if {![string is integer -strict $fortified] || $fortified ni {0 1}} { return 0 }
    if {![string is integer -strict $captured_turn] || $captured_turn ni {0 1}} { return 0 }
    if {![string is integer -strict $trades_done] || $trades_done < 0} { return 0 }
    if {[llength $pending_advance] != 0 && [llength $pending_advance] != 4} { return 0 }
    return 1
}
# First source only. A rehash re-sources this file with the game (and its
# utimers, which Eggdrop keeps) still live; on_rehash audits it afterwards.
if {![info exists ::Risk::state] || $::Risk::state eq ""} { Risk::init_state }

# One word, no whitespace. (Not [llength]: that throws on an IRC nick that
# starts with an unbalanced brace, like "{Bob".)
proc Risk::plain_word {s} {
    return [expr {$s ne "" && ![regexp {\s} $s]}]
}

# evnt rehash: keep a healthy game, end a broken one.
proc Risk::on_rehash {type} {
    if {![Risk::_state_integrity_ok]} {
        putlog "Risk: rehash — game state failed integrity checks. Ending safely."
        Risk::end_game
    }
    return 0
}

# .restart / .die / SIGTERM / SIGQUIT: save the game so the next load resumes it.
proc Risk::on_shutdown {type} {
    variable state
    variable state_file
    if {$state eq "idle"} { catch {file delete $state_file}; return 0 }
    set data [dict create version 1 saved_at [unixtime]]
    foreach v {state players channel cur_idx cur_phase to_place trades_done must_trade
               captured_turn pending_advance fortified deck discard idle_timeouts} {
        dict set data v $v [set ::Risk::$v]
    }
    foreach arr {pis_cpu pelim pcards towner tarmies} {
        dict set data a $arr [array get ::Risk::$arr]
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
        putlog "Risk: could not save the game for $type: $err"
        return 0
    }
    putlog "Risk: game saved for $type."
    # A signal doesn't always end the process. If the bot is still running a
    # little later, the live game is authoritative, so drop the file.
    return 0
}

# Called once at load time in a fresh interpreter.
proc Risk::restore_saved_game {} {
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
    if {$rc} { catch {close $fd}; putlog "Risk: could not read saved game: $err"; return }
    if {[catch {
        ::datadir::check_snapshot $data {state players channel cur_idx cur_phase to_place trades_done must_trade captured_turn pending_advance fortified deck discard idle_timeouts} {pis_cpu pelim pcards towner tarmies}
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
        dict for {v val} [dict get $data v] { set ::Risk::$v $val }
        dict for {arr val} [dict get $data a] {
            array unset ::Risk::$arr
            array set ::Risk::$arr $val
        }
    } err]} {
        putlog "Risk: saved game unreadable ($err); not restoring."
        end_game
        return
    }
    if {$::Risk::state eq "idle"} return
    if {![channel_allowed $::Risk::channel] || ![_state_integrity_ok] ||
        ($::Risk::state eq "lobby" && ![llength $::Risk::players])} {
        putlog "Risk: saved game failed validation; not restoring."
        end_game
        return
    }
    incr game_gen
    putlog "Risk: restored the $::Risk::state game in $::Risk::channel."
    catch {file delete -- $state_file}
    utimer 5 [list Risk::resume_tick $game_gen 0]
}

# Wait until the bot is back in the game channel before announcing anything.
proc Risk::resume_tick {gen tries} {
    variable game_gen
    variable state
    variable channel
    variable join_secs
    variable lobby_timer_id
    if {$gen != $game_gen || $state eq "idle"} return
    if {[catch {botonchan $channel} on] || !$on} {
        if {$tries >= 120} {
            putlog "Risk: not back in $channel after 10 minutes; dropping the restored game."
            end_game
            return
        }
        utimer 5 [list Risk::resume_tick $gen [incr tries]]
        return
    }
    if {$state eq "lobby"} {
        say "RISK lobby restored after a bot restart. Type [bold !risk join] within ${join_secs}s."
        set lobby_timer_id [utimer $join_secs [list Risk::lobby_timeout $game_gen]]
        return
    }
    say "RISK game restored after a bot restart. Generals: [join [active_players] {, }]"
    resume_turn
}

# Re-prompt whoever is on turn for the phase they were in.
proc Risk::resume_turn {} {
    variable cur_phase
    variable to_place
    variable pis_cpu
    variable game_gen
    set nick [cur_player]
    switch -- $cur_phase {
        reinforce { say "[bold $nick]'s turn — [bold REINFORCE]: $to_place troop(s) left to deploy. [bold !risk place <territory> <n>]" }
        attack    { say "[bold $nick]'s turn — [bold ATTACK PHASE]: [bold !risk attack <from> <to> \[dice\]] or [bold !risk done]." }
        fortify   { say "[bold $nick]'s turn — [bold FORTIFY PHASE]: [bold !risk fortify <from> <to> <n>] or [bold !risk done]." }
        default   { advance_turn; return }
    }
    start_turn_timer
    if {$pis_cpu($nick)} { utimer 2 [list Risk::cpu_take_turn $nick $game_gen] }
}

##############################################################################
# BOARD — 42 territories, 6 continents, classic adjacency graph
##############################################################################
proc Risk::init_board {} {
    variable adj
    variable cdesign
    variable terrlist
    variable tdisp
    variable cont_members
    variable cont_bonus
    variable cont_disp

    array unset adj;     array set adj {}
    array unset cdesign; array set cdesign {}
    array unset tdisp;   array set tdisp {}

    # Display names ---------------------------------------------------------
    array set tdisp {
        alaska "Alaska"            nw_territory "Northwest Territory"
        greenland "Greenland"      alberta "Alberta"
        ontario "Ontario"          quebec "Quebec"
        w_us "Western US"          e_us "Eastern US"
        c_america "Central America"
        venezuela "Venezuela"      peru "Peru"
        brazil "Brazil"            argentina "Argentina"
        iceland "Iceland"          scandinavia "Scandinavia"
        britain "Great Britain"    n_europe "Northern Europe"
        w_europe "Western Europe"  s_europe "Southern Europe"
        ukraine "Ukraine"
        n_africa "North Africa"    egypt "Egypt"
        e_africa "East Africa"     congo "Congo"
        s_africa "South Africa"    madagascar "Madagascar"
        ural "Ural"                siberia "Siberia"
        yakutsk "Yakutsk"          kamchatka "Kamchatka"
        irkutsk "Irkutsk"          mongolia "Mongolia"
        japan "Japan"              afghanistan "Afghanistan"
        china "China"              mid_east "Middle East"
        india "India"              siam "Siam"
        indonesia "Indonesia"      new_guinea "New Guinea"
        w_australia "Western Australia" e_australia "Eastern Australia"
    }

    # Continents ------------------------------------------------------------
    array unset cont_members; array set cont_members {}
    array unset cont_bonus;   array set cont_bonus {}
    array unset cont_disp;    array set cont_disp {}
    set cont_members(na) {alaska nw_territory greenland alberta ontario quebec w_us e_us c_america}
    set cont_members(sa) {venezuela peru brazil argentina}
    set cont_members(eu) {iceland scandinavia britain n_europe w_europe s_europe ukraine}
    set cont_members(af) {n_africa egypt e_africa congo s_africa madagascar}
    set cont_members(as) {ural siberia yakutsk kamchatka irkutsk mongolia japan afghanistan china mid_east india siam}
    set cont_members(au) {indonesia new_guinea w_australia e_australia}
    array set cont_bonus  {na 5 sa 2 eu 5 af 3 as 7 au 2}
    array set cont_disp   {na "North America" sa "South America" eu "Europe" af "Africa" as "Asia" au "Australia"}

    # Ordered territory list (also defines card ids 0..41) ------------------
    set terrlist {}
    foreach c {na sa eu af as au} {
        foreach t $cont_members($c) { lappend terrlist $t }
    }

    # Card designs: cycle inf/cav/art across the 42 territories (14 each) ----
    set designs {infantry cavalry artillery}
    set i 0
    foreach t $terrlist {
        set cdesign($t) [lindex $designs [expr {$i % 3}]]
        incr i
    }

    # Undirected edges. add_edge symmetrises automatically. -----------------
    foreach t $terrlist { set adj($t) {} }
    foreach {a b} {
        alaska nw_territory   alaska alberta        alaska kamchatka
        nw_territory alberta  nw_territory ontario  nw_territory greenland
        greenland ontario     greenland quebec      greenland iceland
        alberta ontario       alberta w_us
        ontario quebec        ontario w_us          ontario e_us
        quebec e_us
        w_us e_us             w_us c_america
        e_us c_america
        c_america venezuela
        venezuela peru        venezuela brazil
        peru brazil           peru argentina
        brazil argentina      brazil n_africa
        iceland britain       iceland scandinavia
        scandinavia britain   scandinavia n_europe  scandinavia ukraine
        britain n_europe      britain w_europe
        n_europe ukraine      n_europe s_europe     n_europe w_europe
        w_europe s_europe     w_europe n_africa
        s_europe ukraine      s_europe mid_east     s_europe egypt    s_europe n_africa
        ukraine ural          ukraine afghanistan   ukraine mid_east
        n_africa egypt        n_africa e_africa     n_africa congo
        egypt e_africa        egypt mid_east
        e_africa congo        e_africa s_africa     e_africa madagascar  e_africa mid_east
        congo s_africa
        s_africa madagascar
        ural siberia          ural china            ural afghanistan
        siberia yakutsk       siberia irkutsk       siberia mongolia     siberia china
        yakutsk irkutsk       yakutsk kamchatka
        kamchatka irkutsk     kamchatka mongolia    kamchatka japan
        irkutsk mongolia
        mongolia japan        mongolia china
        afghanistan china     afghanistan india     afghanistan mid_east
        china india           china siam
        mid_east india
        india siam
        siam indonesia
        indonesia new_guinea  indonesia w_australia
        new_guinea w_australia new_guinea e_australia
        w_australia e_australia
    } {
        if {[lsearch -exact $adj($a) $b] < 0} { lappend adj($a) $b }
        if {[lsearch -exact $adj($b) $a] < 0} { lappend adj($b) $a }
    }
}
Risk::init_board   ;# build static board once at load

##############################################################################
# IRC OUTPUT
##############################################################################
proc Risk::say  {msg}      { variable channel; putserv "PRIVMSG $channel :$msg" }
# tell: PRIVATE info (your hand). Never goes to the channel, whatever
# output_mode is: it is a NOTICE, or a PRIVMSG when output_mode is "msg".
proc Risk::tell {nick msg} {
    variable output_mode
    set verb [expr {$output_mode eq "msg" ? "PRIVMSG" : "NOTICE"}]
    puthelp "$verb $nick :$msg"
}
# to_player: a reply meant for ONE player, routed by output_mode so it
# doesn't flood the channel. CPU seats have no one to hear it -> the channel,
# as before.
proc Risk::to_player {nick msg} {
    variable channel
    variable output_mode
    variable pis_cpu
    regsub -all {[\r\n]} $msg "" msg
    if {$nick eq "" || ([info exists pis_cpu($nick)] && $pis_cpu($nick))} { say $msg; return }
    switch -- $output_mode {
        msg      { puthelp "PRIVMSG $nick :$msg" }
        channel  { puthelp "PRIVMSG $channel :$msg" }
        chnotice { puthelp "NOTICE $channel :$msg" }
        default  { puthelp "NOTICE $nick :$msg" }
    }
}
# "!risk output [mode]": anyone can look, ops / bot owners can change it.
proc Risk::cmd_output {nick hand mode} {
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
    to_player $nick "Output mode is now [bold $mode] (until the next rehash; edit output_mode in risk.tcl to make it permanent)."
}
proc Risk::bold {args}     { return "\002[join $args { }]\002" }

# Strip control bytes (CTCP \001, bold \002, colour \003, ...) from raw command
# text at the dispatcher door, so echoed rejection messages ("No territory
# matches ...", "Unknown continent ...", "<x> is not in this game") can't be
# used to smuggle formatting/CTCP into the bot's channel output.
proc Risk::strip_ctrl {s} { regsub -all {[[:cntrl:]]} $s "" s; return $s }

# Channel-scope check. channels_cfg is the static, user-edited allow-list;
# empty means every channel the bot is on. Case-insensitive exact match.
# Mirrors channel_allowed in the other game scripts on this bot (mono.tcl,
# openrpg.tcl, poker.tcl, restrict.tcl).
proc Risk::channel_allowed {chan} {
    variable channels_cfg
    if {[llength $channels_cfg] == 0} { return 1 }
    set c [string tolower $chan]
    foreach w $channels_cfg {
        if {[string tolower $w] eq $c} { return 1 }
    }
    return 0
}

# Per-host throttle for output-heavy read-only commands (map/status/terr/adj/
# cards/help and the empty/unknown echoes). Without it one spammer can use the
# bot as a flood amplifier and get it flooded off the network. Returns 1 if the
# host may proceed (and stamps it), 0 during the cooldown. The table is bounded:
# past 256 entries, expired records are pruned.
proc Risk::spam_ok {key} {
    variable spam_cooldown_secs
    variable last_spam_time
    set now [unixtime]
    # Prune expired entries first, then enforce a hard cap. This prevents a
    # flood of unique hosts from turning the throttle array into an unbounded
    # memory sink when all entries are still inside the cooldown window.
    foreach k [array names last_spam_time] {
        if {($now - $last_spam_time($k)) >= $spam_cooldown_secs} {
            unset last_spam_time($k)
        }
    }
    if {[array size last_spam_time] >= 256 && ![info exists last_spam_time($key)]} {
        set oldest_key ""
        set oldest_time $now
        foreach k [array names last_spam_time] {
            if {$oldest_key eq "" || $last_spam_time($k) < $oldest_time} {
                set oldest_key $k
                set oldest_time $last_spam_time($k)
            }
        }
        if {$oldest_key ne ""} { unset last_spam_time($oldest_key) }
    }
    if {[info exists last_spam_time($key)] &&
        ($now - $last_spam_time($key)) < $spam_cooldown_secs} {
        return 0
    }
    set last_spam_time($key) $now
    return 1
}

##############################################################################
# SMALL HELPERS
##############################################################################
proc Risk::shuffle_list {lst} {
    set n [llength $lst]
    for {set i [expr {$n-1}]} {$i > 0} {incr i -1} {
        set j [expr {int(rand()*($i+1))}]
        set tmp [lindex $lst $i]
        lset lst $i [lindex $lst $j]
        lset lst $j $tmp
    }
    return $lst
}

proc Risk::start_troops {n} {
    switch -- $n {
        2 { return 40 }
        3 { return 35 }
        4 { return 30 }
        5 { return 25 }
        default { return 20 }
    }
}

proc Risk::disp {t} { variable tdisp; return $tdisp($t) }

# Resolve user territory input → canonical key.
# Returns a 2-element list: {ok key} | {none {}} | {ambig {k1 k2 ...}}
proc Risk::resolve_terr {input} {
    variable terrlist
    variable tdisp
    set q [string tolower [string trim $input]]
    regsub -all {[ _]} $q "" q
    if {$q eq ""} { return {none {}} }
    set matches {}
    foreach t $terrlist {
        set key  [string map {_ ""} $t]
        set name [string map {{ } ""} [string tolower $tdisp($t)]]
        if {$key eq $q || $name eq $q} { return [list ok $t] }
        # Literal substring test ([string first]) rather than [string match
        # "*$q*"], so glob metacharacters in the user's input (* ? [ ] \) are
        # treated as plain text instead of pattern syntax.
        if {[string first $q $key] >= 0 || [string first $q $name] >= 0} {
            lappend matches $t
        }
    }
    if {[llength $matches] == 1} { return [list ok [lindex $matches 0]] }
    if {[llength $matches] == 0} { return {none {}} }
    return [list ambig $matches]
}

# Wrapper that resolves and prints an error to channel; returns key or "".
proc Risk::rt {nick input} {
    set r [resolve_terr $input]
    switch -- [lindex $r 0] {
        ok    { return [lindex $r 1] }
        none  { to_player $nick "$nick: No territory matches \"$input\"."; return "" }
        ambig {
            set names {}
            foreach t [lindex $r 1] { lappend names [disp $t] }
            to_player $nick "$nick: \"$input\" is ambiguous: [join $names {, }]."
            return ""
        }
    }
}

proc Risk::owned_by {p} {
    variable terrlist
    variable towner
    set out {}
    foreach t $terrlist { if {$towner($t) eq $p} { lappend out $t } }
    return $out
}

proc Risk::controls_continent {p cont} {
    variable cont_members
    variable towner
    foreach t $cont_members($cont) { if {$towner($t) ne $p} { return 0 } }
    return 1
}

##############################################################################
# CARDS
##############################################################################
# A card is an integer id. ids 0..41 map to terrlist; ids 42,43 are wilds.
proc Risk::cid_design {id} {
    variable terrlist
    variable cdesign
    if {$id >= 42} { return "wild" }
    return $cdesign([lindex $terrlist $id])
}
proc Risk::cid_terr {id} {
    variable terrlist
    if {$id >= 42} { return "" }
    return [lindex $terrlist $id]
}
proc Risk::cid_label {id} {
    set d [cid_design $id]
    if {$id >= 42} { return "WILD" }
    return "[disp [cid_terr $id]] ([string totitle $d])"
}

proc Risk::build_deck {} {
    variable deck
    variable discard
    set all {}
    for {set i 0} {$i < 44} {incr i} { lappend all $i }
    set deck    [shuffle_list $all]
    set discard {}
}

proc Risk::draw_card {} {
    variable deck
    variable discard
    if {[llength $deck] == 0} {
        if {[llength $discard] == 0} { return -1 }
        set deck    [shuffle_list $discard]
        set discard {}
    }
    set id   [lindex $deck 0]
    set deck [lrange $deck 1 end]
    return $id
}

# Are three card ids a valid set?
#   0 wilds: valid iff all-same design or all-three-distinct designs.
#   >=1 wild: always valid.
proc Risk::valid_set {a b c} {
    set ds {}
    set wilds 0
    foreach id [list $a $b $c] {
        set d [cid_design $id]
        if {$d eq "wild"} { incr wilds } else { lappend ds $d }
    }
    if {$wilds >= 1} { return 1 }
    lassign $ds x y z
    if {$x eq $y && $y eq $z} { return 1 }
    if {$x ne $y && $y ne $z && $x ne $z} { return 1 }
    return 0
}

# Value of the next set traded in, based on how many have been traded so far.
proc Risk::set_value {} {
    variable trades_done
    set table {4 6 8 10 12 15}
    if {$trades_done < 6} { return [lindex $table $trades_done] }
    return [expr {15 + 5 * ($trades_done - 5)}]
}

##############################################################################
# REINFORCEMENTS
##############################################################################
proc Risk::reinforce_count {p} {
    variable cont_order
    variable cont_bonus
    set terrs [llength [owned_by $p]]
    set base  [expr {$terrs / 3}]
    if {$base < 3} { set base 3 }
    set bonus 0
    foreach c $cont_order {
        if {[controls_continent $p $c]} { incr bonus $cont_bonus($c) }
    }
    return [expr {$base + $bonus}]
}

proc Risk::controlled_continents_str {p} {
    variable cont_order
    variable cont_disp
    variable cont_bonus
    set out {}
    foreach c $cont_order {
        if {[controls_continent $p $c]} { lappend out "$cont_disp($c) (+$cont_bonus($c))" }
    }
    if {[llength $out] == 0} { return "none" }
    return [join $out {, }]
}

##############################################################################
# PLAYER / TURN HELPERS
##############################################################################
proc Risk::cur_player {} {
    variable players
    variable cur_idx
    return [lindex $players $cur_idx]
}

proc Risk::active_players {} {
    variable players
    variable pelim
    set out {}
    foreach p $players { if {!$pelim($p)} { lappend out $p } }
    return $out
}

proc Risk::check_game_over {} {
    set alive [active_players]
    if {[llength $alive] <= 1} {
        if {[llength $alive] == 1} {
            say "[bold GAME OVER!] [bold [lindex $alive 0]] has conquered the world! \U0001F30D\U0001F451"
        } else {
            say "[bold GAME OVER!] No players remain. It's a draw."
        }
        end_game
        return 1
    }
    return 0
}

proc Risk::advance_turn {} {
    variable players
    variable cur_idx
    variable pelim
    if {[check_game_over]} return
    set n [llength $players]
    set tries 0
    while {$tries < $n} {
        set cur_idx [expr {($cur_idx + 1) % $n}]
        set next [lindex $players $cur_idx]
        if {!$pelim($next)} { begin_turn $next; return }
        incr tries
    }
    check_game_over
}

# Start a player's turn at the reinforce phase.
proc Risk::begin_turn {nick} {
    variable cur_phase
    variable to_place
    variable must_trade
    variable captured_turn
    variable fortified
    variable pending_advance
    variable pcards
    variable pis_cpu
    variable game_gen

    if {![plain_word $nick]} {
        say "Internal error: corrupted turn order. Resetting. Type [bold !risk start] for a new game."
        end_game
        return
    }

    set captured_turn   0
    set fortified       0
    set pending_advance {}
    set cur_phase       "reinforce"

    set ncards [llength $pcards($nick)]
    set must_trade [expr {$ncards >= 5}]
    set to_place [reinforce_count $nick]

    say "──────────────────────────────────────"
    say "[bold $nick]'s turn. Territories: [llength [owned_by $nick]] | Continents: [controlled_continents_str $nick] | Cards: $ncards"
    say "Reinforcements: [bold $to_place] troops to deploy. Use [bold !risk place <territory> <n>]."
    if {$must_trade} {
        say "[bold You hold $ncards cards — you MUST trade in a set first.] See [bold !risk cards] then [bold !risk trade <a> <b> <c>]."
    } elseif {$ncards >= 3} {
        say "(You may trade a card set for more troops — [bold !risk cards], then [bold !risk trade <a> <b> <c>].)"
    }
    start_turn_timer
    if {$pis_cpu($nick)} { utimer 2 [list Risk::cpu_take_turn $nick $game_gen] }
}

##############################################################################
# TIMER MANAGEMENT
##############################################################################
proc Risk::cancel_timer {varname} {
    set ns_var "::Risk::${varname}"
    if {[set $ns_var] ne ""} {
        catch {killutimer [set $ns_var]}
        set $ns_var ""
    }
}

proc Risk::start_turn_timer {} {
    variable turn_secs
    variable turn_timer_id
    variable game_gen
    cancel_timer turn_timer_id
    set turn_timer_id [utimer $turn_secs [list Risk::turn_timeout $game_gen]]
}

proc Risk::turn_timeout {gen} {
    variable game_gen
    if {$gen != $game_gen} return   ;# stale callback from an ended game — leave live state alone
    variable turn_timer_id
    variable state
    variable cur_phase
    variable idle_timeouts
    variable max_idle_timeouts
    set turn_timer_id ""
    if {$state ne "running"} return
    set nick [cur_player]
    if {![plain_word $nick]} return
    if {[incr idle_timeouts] >= $max_idle_timeouts} {
        say "Nobody has played for $idle_timeouts turns — ending the game."
        end_game
        return
    }
    say "[bold $nick] took too long — auto-finishing their turn."
    switch -- $cur_phase {
        reinforce {
            auto_deploy_remaining $nick
            advance_turn
        }
        attack -
        fortify {
            end_turn_cleanup $nick
            advance_turn
        }
        default { advance_turn }
    }
}

proc Risk::auto_deploy_remaining {nick} {
    variable to_place
    variable tarmies
    set terrs [owned_by $nick]
    if {[llength $terrs] == 0} { set to_place 0; return }
    while {$to_place > 0} {
        set t [lindex $terrs [expr {int(rand()*[llength $terrs])}]]
        incr tarmies($t)
        incr to_place -1
    }
}

##############################################################################
# LOBBY / GAME START
##############################################################################
proc Risk::cmd_start {nick chan} {
    variable state
    variable players
    variable join_secs
    variable lobby_timer_id
    variable game_gen
    variable channel
    if {$state ne "idle"} {
        to_player $nick "A game is already [expr {$state eq {lobby} ? {open} : {running}}]. Type [bold !risk join] to join."
        return
    }
    # Record which channel this game belongs to BEFORE anything below uses
    # $channel (say/to_player route there). Game state is global, so only one
    # channel can host a game at a time -- see channels_cfg above.
    set channel $chan
    set state "lobby"
    set players {}
    say "[bold $nick] has opened a game of RISK! Type [bold !risk join] within ${join_secs}s (2-6 players). CPU generals fill empty seats."
    cmd_join_internal $nick 0
    if {![llength $players]} { end_game; return }
    set lobby_timer_id [utimer $join_secs [list Risk::lobby_timeout $game_gen]]
}

proc Risk::cmd_join {nick} {
    variable state
    if {$state ne "lobby"} { to_player $nick "No open lobby. Type [bold !risk start] to begin."; return }
    cmd_join_internal $nick 0
}

proc Risk::cmd_join_internal {nick is_cpu} {
    variable players
    variable max_players
    variable pis_cpu
    variable cpu_names
    if {!$is_cpu && [lsearch -exact -nocase $cpu_names $nick] >= 0} {
        to_player $nick "$nick: That name is reserved for a CPU general — please use a different nick."
        return
    }
    if {[lsearch -exact $players $nick] >= 0} {
        if {!$is_cpu} { to_player $nick "$nick: You're already in the lobby." }
        return
    }
    if {[llength $players] >= $max_players} {
        if {!$is_cpu} { to_player $nick "$nick: The game is full ($max_players players max)." }
        return
    }
    lappend players $nick
    set pis_cpu($nick) $is_cpu
    set label [expr {$is_cpu ? "(CPU) " : ""}]
    say "${label}[bold $nick] joined! ([llength $players]/$max_players)"
}

proc Risk::lobby_timeout {gen} {
    variable game_gen
    if {$gen != $game_gen} return   ;# stale callback from an ended game — leave live state alone
    variable state
    variable players
    variable cpu_names
    variable lobby_timer_id
    set lobby_timer_id ""
    if {[llength $players] == 0} {
        say "Nobody joined. Game cancelled."
        end_game
        return
    }
    # A lone human gets two CPU opponents so there's a real game.
    if {[llength $players] == 1} {
        set pool {}
        foreach c $cpu_names {
            if {[lsearch -exact $players $c] < 0} { lappend pool $c }
        }
        while {[llength $players] < 3 && [llength $pool] > 0} {
            set cname [lindex $pool 0]
            set pool  [lrange $pool 1 end]
            cmd_join_internal $cname 1
        }
    }
    start_game
}

proc Risk::start_game {} {
    variable state
    variable players
    variable pelim
    variable pcards
    variable towner
    variable tarmies
    variable terrlist
    variable cur_idx
    variable cur_phase
    variable trades_done
    variable max_players

    if {[llength $players] < 2 || [llength $players] > $max_players} {
        putlog "Risk: refusing start with invalid player count [llength $players]."
        init_state
        return
    }
    set state "running"
    set players [shuffle_list $players]
    foreach p $players {
        if {![plain_word $p]} {
            say "Internal error: corrupted player list. Resetting. Type [bold !risk start]."
            end_game
            return
        }
    }

    set np [llength $players]
    foreach p $players {
        set pelim($p)  0
        set pcards($p) {}
    }

    # ── Automated initial placement ──────────────────────────────────────
    # Deal the 42 territories round-robin, 1 troop each.
    set shuffled [shuffle_list $terrlist]
    set i 0
    foreach t $shuffled {
        set owner [lindex $players [expr {$i % $np}]]
        set towner($t)  $owner
        set tarmies($t) 1
        incr i
    }
    # Scatter each player's remaining starting troops over their territories.
    set start [start_troops $np]
    foreach p $players {
        set mine [owned_by $p]
        set remaining [expr {$start - [llength $mine]}]
        if {$remaining < 0} { set remaining 0 }
        while {$remaining > 0} {
            set t [lindex $mine [expr {int(rand()*[llength $mine])}]]
            incr tarmies($t)
            incr remaining -1
        }
    }

    build_deck
    set trades_done 0
    set cur_idx 0
    set cur_phase "reinforce"

    say "[bold ══════ RISK — WORLD DOMINATION ══════]"
    say "Generals (turn order): [join $players {, }]"
    say "Each general started with [bold $start] troops, scattered across their dealt territories."
    say "Goal: conquer all 42 territories. Type [bold !risk map] to see the board, [bold !risk help] or [bold !riskhelp] for commands."
    say "[bold ═══════════════════════════════════════]"

    begin_turn [cur_player]
}

##############################################################################
# PHASE 1 — DEPLOY / TRADE
##############################################################################
proc Risk::cmd_place {nick terr n} {
    variable state
    variable cur_phase
    variable to_place
    variable must_trade
    variable towner
    variable tarmies
    if {$state ne "running"}     { to_player $nick "No game running. Type [bold !risk start]"; return }
    if {$nick ne [cur_player]}   { to_player $nick "$nick: It is not your turn."; return }
    if {$cur_phase ne "reinforce"} { to_player $nick "$nick: You can only deploy during the reinforce phase."; return }
    if {$must_trade}             { to_player $nick "$nick: You must trade in a card set first (you hold 5+ cards)."; return }
    if {![string is integer -strict $n] || $n < 1} { to_player $nick "$nick: Place a positive whole number of troops."; return }
    if {$n > $to_place}          { to_player $nick "$nick: You only have $to_place troops left to deploy."; return }
    set t [rt $nick $terr]
    if {$t eq ""} return
    if {$towner($t) ne $nick}    { to_player $nick "$nick: You don't own [disp $t]."; return }

    incr tarmies($t) $n
    incr to_place -$n
    say "[bold $nick] deploys $n troop(s) to [bold [disp $t]] (now $tarmies($t)). Remaining to place: $to_place."
    if {$to_place == 0} { enter_attack_phase $nick }
}

proc Risk::cmd_trade {nick a b c} {
    variable state
    variable cur_phase
    variable pcards
    variable to_place
    variable must_trade
    variable trades_done
    variable towner
    variable tarmies
    if {$state ne "running"}       { to_player $nick "No game running."; return }
    if {$nick ne [cur_player]}     { to_player $nick "$nick: It is not your turn."; return }
    if {$cur_phase ne "reinforce"} { to_player $nick "$nick: You can only trade cards during the reinforce phase."; return }

    set hand $pcards($nick)
    foreach v [list $a $b $c] {
        if {![string is integer -strict $v]} { to_player $nick "$nick: Use card numbers from [bold !risk cards], e.g. [bold !risk trade 1 2 3]."; return }
    }
    if {$a == $b || $b == $c || $a == $c} { to_player $nick "$nick: Pick three different cards."; return }
    foreach v [list $a $b $c] {
        if {$v < 1 || $v > [llength $hand]} { to_player $nick "$nick: Card $v is out of range (you have [llength $hand])."; return }
    }
    set ida [lindex $hand [expr {$a-1}]]
    set idb [lindex $hand [expr {$b-1}]]
    set idc [lindex $hand [expr {$c-1}]]
    if {![valid_set $ida $idb $idc]} {
        to_player $nick "$nick: That's not a valid set. Need 3 of a kind, one of each design, or any 2 + a wild."
        return
    }

    set val [set_value]
    incr trades_done
    incr to_place $val

    # Remove the three cards from the hand; send them to the discard pile.
    variable discard
    set newhand {}
    set idx 1
    foreach id $hand {
        if {$idx == $a || $idx == $b || $idx == $c} { lappend discard $id } else { lappend newhand $id }
        incr idx
    }
    set pcards($nick) $newhand
    set must_trade [expr {[llength $newhand] >= 5}]

    say "[bold $nick] trades in a set for [bold $val] troops! (Set #$trades_done overall.) Troops to deploy: $to_place."

    # Occupied-territory bonus: +2 troops auto-placed on each matching owned
    # territory shown on a traded card, capped at +2 total for the turn.
    set bonus_given 0
    foreach id [list $ida $idb $idc] {
        if {$bonus_given >= 2} break
        set t [cid_terr $id]
        if {$t ne "" && $towner($t) eq $nick} {
            incr tarmies($t) 2
            set bonus_given 2
            say "[bold Occupied-territory bonus:] +2 troops placed on [bold [disp $t]] (now $tarmies($t))."
        }
    }
    if {$must_trade} { to_player $nick "$nick: You still hold [llength $newhand] cards — trade another set." }
}

proc Risk::enter_attack_phase {nick} {
    variable cur_phase
    variable pis_cpu
    variable game_gen
    set cur_phase "attack"
    say "[bold $nick]: all troops deployed. [bold ATTACK PHASE] — [bold !risk attack <from> <to> \[dice\]], or [bold !risk done] to skip to fortify."
    start_turn_timer
    if {$pis_cpu($nick)} { utimer 2 [list Risk::cpu_take_turn $nick $game_gen] }
}

##############################################################################
# PHASE 2 — ATTACK
##############################################################################
proc Risk::roll_n {n} {
    set out {}
    for {set i 0} {$i < $n} {incr i} { lappend out [expr {int(rand()*6)+1}] }
    return [lsort -integer -decreasing $out]
}

proc Risk::cmd_attack {nick from to {dice ""}} {
    variable state
    variable cur_phase
    variable towner
    variable tarmies
    variable adj
    variable pending_advance
    if {$state ne "running"}    { to_player $nick "No game running."; return }
    if {$nick ne [cur_player]}  { to_player $nick "$nick: It is not your turn."; return }
    if {$cur_phase ne "attack"} { to_player $nick "$nick: You're not in the attack phase."; return }

    # Resolve any outstanding advance (auto-move the minimum) before a new attack.
    if {[llength $pending_advance] > 0} { resolve_advance $nick "" }

    set f [rt $nick $from]; if {$f eq ""} return
    set t [rt $nick $to];   if {$t eq ""} return
    if {$towner($f) ne $nick} { to_player $nick "$nick: You don't own [disp $f]."; return }
    if {$towner($t) eq $nick} { to_player $nick "$nick: You already own [disp $t]."; return }
    if {[lsearch -exact $adj($f) $t] < 0} { to_player $nick "$nick: [disp $f] is not adjacent to [disp $t]."; return }
    if {$tarmies($f) < 2} { to_player $nick "$nick: You need at least 2 troops in [disp $f] to attack."; return }

    set max_att [expr {min(3, $tarmies($f) - 1)}]
    if {$dice eq ""} { set dice $max_att }
    if {![string is integer -strict $dice] || $dice < 1 || $dice > $max_att} {
        to_player $nick "$nick: You can attack from [disp $f] with 1-$max_att dice."
        return
    }
    do_battle $nick $f $t $dice
}

proc Risk::do_battle {nick f t att_dice} {
    variable tarmies
    variable towner
    variable captured_turn
    variable pending_advance

    set def_dice [expr {min(2, $tarmies($t))}]
    set ar [roll_n $att_dice]
    set dr [roll_n $def_dice]

    set cmp [expr {min($att_dice, $def_dice)}]
    set att_loss 0
    set def_loss 0
    for {set i 0} {$i < $cmp} {incr i} {
        if {[lindex $ar $i] > [lindex $dr $i]} { incr def_loss } else { incr att_loss }
    }
    incr tarmies($f) -$att_loss
    incr tarmies($t) -$def_loss

    say "[bold $nick] attacks [bold [disp $t]] from [disp $f] — attacker \[[join $ar {, }]\] vs defender \[[join $dr {, }]\]. Defender loses $def_loss, attacker loses $att_loss."

    if {$tarmies($t) <= 0} {
        # Territory captured.
        set victim $towner($t)
        set towner($t) $nick
        set captured_turn 1
        # Move-in: at least the dice rolled, at most all but one from 'from'.
        set min_move $att_dice
        set max_move [expr {$tarmies($f) - 1}]
        if {$min_move > $max_move} { set min_move $max_move }
        set tarmies($t) 0
        set pending_advance [list $f $t $min_move $max_move]
        say "[bold $nick] CAPTURES [bold [disp $t]]! Move in [bold $min_move]-$max_move troops: [bold !risk advance <n>] (default $min_move)."
        # Auto-advance immediately if there's no choice.
        if {$min_move == $max_move} { resolve_advance $nick "" }
        check_elimination $nick $victim $t
    } else {
        say "[disp $t] holds with $tarmies($t) troop(s). [bold !risk attack] again or [bold !risk done]."
    }
}

# Move troops into a freshly captured territory. n="" → use the minimum.
proc Risk::resolve_advance {nick n} {
    variable pending_advance
    variable tarmies
    if {[llength $pending_advance] == 0} {
        if {$n ne ""} { to_player $nick "$nick: Nothing to advance into right now." }
        return
    }
    lassign $pending_advance f t mn mx
    if {$n eq ""} {
        set move $mn
    } else {
        if {![string is integer -strict $n]} { to_player $nick "$nick: advance needs a whole number."; return }
        set move $n
        if {$move < $mn} { set move $mn }
        if {$move > $mx} { set move $mx }
    }
    incr tarmies($f) -$move
    incr tarmies($t) $move
    set pending_advance {}
    say "[bold $nick] advances $move troop(s) into [bold [disp $t]] (now $tarmies($t); [disp $f] left with $tarmies($f))."
}

proc Risk::cmd_advance {nick n} {
    variable state
    variable cur_phase
    if {$state ne "running"}   { to_player $nick "No game running."; return }
    if {$nick ne [cur_player]} { to_player $nick "$nick: It is not your turn."; return }
    if {$cur_phase ne "attack"} { to_player $nick "$nick: You can only advance during the attack phase."; return }
    resolve_advance $nick $n
}

# Handle a possible elimination after capturing territory $t from $victim.
proc Risk::check_elimination {nick victim t} {
    variable pcards
    variable players
    if {$victim eq ""} return
    # Territories left behind by a resigned player are owned by "?", not a
    # real player — capturing those must never trigger an elimination.
    if {[lsearch -exact $players $victim] < 0} return
    if {[llength [owned_by $victim]] > 0} return
    variable pelim
    set pelim($victim) 1
    say "[bold $victim] has been ELIMINATED by [bold $nick]!"
    # Winner takes the eliminated player's cards.
    set won $pcards($victim)
    set pcards($victim) {}
    if {[llength $won] > 0} {
        set pcards($nick) [concat $pcards($nick) $won]
        say "[bold $nick] seizes [llength $won] card(s) from $victim (now [llength $pcards($nick)] cards)."
        # If this pushes the hand to 6+, force trade-downs to 4 or fewer.
        force_trade_down $nick
    }
    check_game_over
}

# Auto-trade complete sets until the hand has 4 or fewer cards. Bonus troops
# are auto-deployed onto the player's largest stack (IRC adaptation).
proc Risk::force_trade_down {nick} {
    variable pcards
    variable trades_done
    variable discard
    variable tarmies
    # Forced trade-in is triggered only when the hand reaches 6+ cards; once
    # triggered, keep trading complete sets until the hand is down to 4 or
    # fewer (matching the classic rule).
    if {[llength $pcards($nick)] < 6} return
    while {[llength $pcards($nick)] >= 5} {
        set combo [find_set $pcards($nick)]
        if {$combo eq ""} break
        lassign $combo i0 i1 i2
        set hand $pcards($nick)
        set val [set_value]
        incr trades_done
        set newhand {}
        set idx 0
        foreach id $hand {
            if {$idx == $i0 || $idx == $i1 || $idx == $i2} { lappend discard $id } else { lappend newhand $id }
            incr idx
        }
        set pcards($nick) $newhand
        # Deploy the troops on the player's strongest territory.
        set best ""
        foreach tt [owned_by $nick] {
            if {$best eq "" || $tarmies($tt) > $tarmies($best)} { set best $tt }
        }
        if {$best ne ""} {
            incr tarmies($best) $val
            say "[bold $nick] is forced to trade a set (+$val troops) — deployed on [disp $best]. Hand now [llength $newhand]."
        } else {
            say "[bold $nick] is forced to trade a set (+$val troops). Hand now [llength $newhand]."
        }
    }
}

# Return indices {i j k} of the first valid set in a hand, or "".
proc Risk::find_set {hand} {
    set n [llength $hand]
    for {set i 0} {$i < $n} {incr i} {
        for {set j [expr {$i+1}]} {$j < $n} {incr j} {
            for {set k [expr {$j+1}]} {$k < $n} {incr k} {
                if {[valid_set [lindex $hand $i] [lindex $hand $j] [lindex $hand $k]]} {
                    return [list $i $j $k]
                }
            }
        }
    }
    return ""
}

##############################################################################
# PHASE 3 — FORTIFY
##############################################################################
proc Risk::enter_fortify_phase {nick} {
    variable cur_phase
    variable captured_turn
    variable pcards
    variable pis_cpu
    variable game_gen
    set cur_phase "fortify"
    # Award one territory card if at least one territory was captured this turn.
    if {$captured_turn} {
        set id [draw_card]
        if {$id >= 0} {
            lappend pcards($nick) $id
            say "[bold $nick] captured territory this turn and draws a card: [bold [cid_label $id]] (hand: [llength $pcards($nick)])."
        }
    }
    say "[bold $nick]: [bold FORTIFY PHASE] — one move: [bold !risk fortify <from> <to> <n>], or [bold !risk done] to end your turn."
    start_turn_timer
    if {$pis_cpu($nick)} { utimer 2 [list Risk::cpu_take_turn $nick $game_gen] }
}

# Is 'to' reachable from 'from' through a chain of territories owned by p?
proc Risk::connected_own {p from to} {
    variable adj
    variable towner
    if {$from eq $to} { return 0 }
    array set seen {}
    set seen($from) 1
    set queue [list $from]
    while {[llength $queue] > 0} {
        set cur   [lindex $queue 0]
        set queue [lrange $queue 1 end]
        foreach nb $adj($cur) {
            if {[info exists seen($nb)]} continue
            if {$towner($nb) ne $p} continue
            if {$nb eq $to} { return 1 }
            set seen($nb) 1
            lappend queue $nb
        }
    }
    return 0
}

proc Risk::cmd_fortify {nick from to n} {
    variable state
    variable cur_phase
    variable fortified
    variable towner
    variable tarmies
    if {$state ne "running"}    { to_player $nick "No game running."; return }
    if {$nick ne [cur_player]}  { to_player $nick "$nick: It is not your turn."; return }
    if {$cur_phase ne "fortify"} { to_player $nick "$nick: You can only fortify at the end of your turn."; return }
    if {$fortified}             { to_player $nick "$nick: You've already made your one fortify move."; return }

    set f [rt $nick $from]; if {$f eq ""} return
    set t [rt $nick $to];   if {$t eq ""} return
    if {$towner($f) ne $nick} { to_player $nick "$nick: You don't own [disp $f]."; return }
    if {$towner($t) ne $nick} { to_player $nick "$nick: You don't own [disp $t]."; return }
    if {![string is integer -strict $n] || $n < 1} { to_player $nick "$nick: Move a positive whole number of troops."; return }
    if {$n > $tarmies($f) - 1} { to_player $nick "$nick: You must leave at least 1 troop in [disp $f] (you can move up to [expr {$tarmies($f)-1}])."; return }
    if {![connected_own $nick $f $t]} { to_player $nick "$nick: [disp $f] and [disp $t] aren't connected through territory you control."; return }

    incr tarmies($f) -$n
    incr tarmies($t) $n
    set fortified 1
    say "[bold $nick] fortifies: $n troop(s) [disp $f] → [bold [disp $t]] (now $tarmies($t)). Turn over."
    end_turn_cleanup $nick
    advance_turn
}

##############################################################################
# PHASE TRANSITIONS / DONE
##############################################################################
proc Risk::cmd_done {nick} {
    variable state
    variable cur_phase
    variable to_place
    variable pending_advance
    if {$state ne "running"}   { to_player $nick "No game running."; return }
    if {$nick ne [cur_player]} { to_player $nick "$nick: It is not your turn."; return }
    switch -- $cur_phase {
        reinforce {
            if {$to_place > 0} { to_player $nick "$nick: You still have $to_place troop(s) to deploy first."; return }
            enter_attack_phase $nick
        }
        attack {
            if {[llength $pending_advance] > 0} { resolve_advance $nick "" }
            enter_fortify_phase $nick
        }
        fortify {
            end_turn_cleanup $nick
            advance_turn
        }
        default { to_player $nick "$nick: Nothing to finish right now." }
    }
}

proc Risk::end_turn_cleanup {nick} {
    variable cur_phase
    variable pending_advance
    # If the turn is ending (e.g. via timeout) with a capture still awaiting an
    # advance decision, move the minimum so the captured territory is never left
    # sitting at 0 troops.
    if {[llength $pending_advance] > 0} { resolve_advance $nick "" }
    set cur_phase "done"
}

##############################################################################
# DISPLAY COMMANDS
##############################################################################
proc Risk::cmd_map {nick {cont ""}} {
    variable state
    variable cont_order
    variable cont_members
    variable cont_disp
    variable cont_bonus
    variable towner
    variable tarmies
    if {$state ne "running"} { to_player $nick "No game running. Type [bold !risk start]"; return }

    set conts $cont_order
    if {$cont ne ""} {
        set ck ""
        foreach c $cont_order {
            set norm [string map {{ } ""} [string tolower $cont_disp($c)]]
            set q [string tolower $cont]
            if {$c eq $q || [string first $q $norm] >= 0} { set ck $c; break }
        }
        if {$ck eq ""} { to_player $nick "$nick: Unknown continent \"$cont\". Try: [join $cont_order {, }]."; return }
        set conts [list $ck]
    }

    foreach c $conts {
        to_player $nick "[bold $cont_disp($c)] (+$cont_bonus($c)):"
        set parts {}
        foreach t $cont_members($c) {
            lappend parts "[disp $t] $tarmies($t)\[$towner($t)\]"
        }
        # Three territories per line to keep it readable.
        set line {}
        set i 0
        foreach p $parts {
            lappend line $p
            incr i
            if {$i % 3 == 0} { to_player $nick "  [join $line {  |  }]"; set line {} }
        }
        if {[llength $line] > 0} { to_player $nick "  [join $line {  |  }]" }
    }
}

proc Risk::cmd_status {nick} {
    variable state
    variable players
    variable pelim
    variable pcards
    variable towner
    variable tarmies
    variable terrlist
    if {$state eq "idle"}  { to_player $nick "No game running. Type [bold !risk start]"; return }
    if {$state eq "lobby"} { to_player $nick "Lobby open — [llength $players] player(s): [join $players {, }]"; return }

    to_player $nick "[bold ── RISK STATUS ──]"
    foreach p $players {
        if {$pelim($p)} { to_player $nick "  $p: [bold ELIMINATED]"; continue }
        set tc 0; set ac 0
        foreach t $terrlist {
            if {$towner($t) eq $p} { incr tc; incr ac $tarmies($t) }
        }
        set cur [expr {$p eq [cur_player] ? " ← turn" : ""}]
        to_player $nick "  [bold $p]: $tc territories, $ac troops, [llength $pcards($p)] cards$cur"
    }
    variable cur_phase
    variable trades_done
    to_player $nick "Phase: [bold $cur_phase] | Sets traded so far: $trades_done | Next set worth: [set_value]"
}

proc Risk::cmd_terr {nick {target ""}} {
    variable state
    variable players
    variable pelim
    variable towner
    variable tarmies
    variable terrlist
    if {$state ne "running"} { to_player $nick "No game running."; return }
    if {$target eq ""} { set target $nick }
    if {[lsearch -exact $players $target] < 0} { to_player $nick "$target is not in this game."; return }
    if {$pelim($target)} { to_player $nick "$target has been eliminated."; return }
    set parts {}
    foreach t $terrlist {
        if {$towner($t) eq $target} { lappend parts "[disp $t]($tarmies($t))" }
    }
    if {[llength $parts] == 0} { to_player $nick "$target holds no territories."; return }
    to_player $nick "[bold $target] holds [llength $parts]: [join $parts {, }]"
}

proc Risk::cmd_adj {nick terr} {
    variable state
    variable adj
    variable towner
    if {$state ne "running"} { to_player $nick "No game running."; return }
    set t [rt $nick $terr]; if {$t eq ""} return
    set parts {}
    foreach nb $adj($t) { lappend parts "[disp $nb]\[$towner($nb)\]" }
    to_player $nick "[bold [disp $t]] borders: [join $parts {, }]"
}

proc Risk::cmd_cards {nick} {
    variable state
    variable pcards
    if {$state ne "running"} { to_player $nick "No game running."; return }
    if {![info exists pcards($nick)]} { tell $nick "You're not in this game. Join the next lobby with !risk join."; return }
    set hand $pcards($nick)
    if {[llength $hand] == 0} { tell $nick "You hold no cards yet. Capture a territory to earn one."; return }
    set parts {}
    set i 1
    foreach id $hand { lappend parts "$i) [cid_label $id]"; incr i }
    tell $nick "Your cards: [join $parts {  }]"
    tell $nick "Trade a set with: !risk trade <a> <b> <c>  (3 same design, one of each, or any 2 + a WILD)"
}

##############################################################################
# QUIT / END
##############################################################################
proc Risk::cmd_quit {nick} {
    variable state
    variable players
    variable pelim
    variable towner
    variable tarmies
    variable pcards
    variable terrlist
    variable pending_advance
    variable pis_cpu
    if {$state eq "lobby"} {
        set i [lsearch -exact $players $nick]
        if {$i < 0} { to_player $nick "$nick: You're not in the lobby."; return }
        set players [lreplace $players $i $i]
        unset -nocomplain pis_cpu($nick)
        say "[bold $nick] left the lobby. ([llength $players] player(s))"
        if {![llength $players]} { say "Lobby empty. Game cancelled."; end_game }
        return
    }
    if {$state ne "running"} return
    if {[lsearch -exact $players $nick] < 0} { to_player $nick "$nick: You're not in this game."; return }
    if {$pelim($nick)} { to_player $nick "$nick: You're already out."; return }

    set was_current [expr {$nick eq [cur_player]}]
    # Bug fix: a captured-but-not-yet-advanced-into territory sits at 0 troops
    # (do_battle zeroes it immediately; the move-in only happens in
    # resolve_advance) until the player runs !risk advance. If the current
    # player quits in that window, this used to skip straight to reassigning
    # their territories to "?" -- so the just-captured territory became an
    # unowned, permanently 0-troop territory: a free capture for the first
    # attacker, and a violation of _state_integrity_ok's "every territory has
    # >=1 troops" invariant that would make the next .rehash wrongly treat the
    # whole running game as corrupted and reset it out from under everyone.
    # Resolving the advance first (minimum move, same as a normal phase
    # transition) guarantees every territory being handed to "?" below already
    # has its troops in place.
    if {$was_current && [llength $pending_advance] > 0} { resolve_advance $nick "" }
    say "[bold $nick] resigns and abandons the field."
    # Their territories become neutral-ish: keep ownership records consistent by
    # marking eliminated and leaving the troops in place (they can be conquered).
    # Simplest consistent rule: their territories stay as-is but unowned isn't a
    # valid state, so we leave the troops and reassign ownership to "?" so no one
    # collects continent bonuses for them and they must be conquered normally.
    foreach t $terrlist {
        if {$towner($t) eq $nick} { set towner($t) "?" }
    }
    # Their cards go to the discard pile (they used to vanish from the game,
    # which also made the next rehash's card audit reset the whole game).
    variable discard
    set discard [concat $discard $pcards($nick)]
    set pcards($nick) {}
    set pelim($nick) 1

    if {[check_game_over]} return
    set humans 0
    foreach p [active_players] { if {!$pis_cpu($p)} { incr humans } }
    if {!$humans} {
        # CPU generals would otherwise fight on alone. Most territories wins.
        set best ""; set bestn -1
        foreach p [active_players] {
            set n [llength [owned_by $p]]
            if {$n > $bestn} { set bestn $n; set best $p }
        }
        say "[bold GAME OVER!] No human generals are left. [bold $best] holds the most territory ($bestn) and wins."
        end_game
        return
    }
    if {$was_current} {
        # Clear any half-finished phase state and move on.
        variable cur_phase; set cur_phase "done"
        advance_turn
    }
}

proc Risk::cmd_end {nick hand chan} {
    if {![matchattr $hand mno|mno $chan] && ![isop $nick $chan]} { to_player $nick "$nick: Ops only."; return }
    end_game
    # Use the invoking channel directly rather than the stored game channel:
    # if no game has ever started, $channel is still "" and would produce a
    # malformed "PRIVMSG  :..." target. This also makes "!risk end" correct
    # when called from whichever configured channel actually asked for it.
    # Do not clear Eggdrop's global output queue: that can discard unrelated
    # traffic from other scripts/bindings. Risk only needs to end its own state.
    putquick "PRIVMSG $chan :[bold $nick] (op) force-ended the game."
    putquick "PRIVMSG $chan :Game ended. Type [bold !risk start] for a new game."
}

proc Risk::end_game {} {
    variable game_gen
    incr game_gen   ;# invalidate in-flight utimer callbacks before init_state kills timers
    init_state
}

##############################################################################
# CPU AI
##############################################################################
proc Risk::cpu_take_turn {nick gen} {
    variable state
    variable game_gen
    variable cur_phase
    variable pis_cpu
    variable pelim
    if {![plain_word $nick]}    return
    if {$state ne "running"}    return
    if {$gen != $game_gen}      return
    if {$nick ne [cur_player]}  return
    if {![info exists pis_cpu($nick)] || !$pis_cpu($nick)} return
    if {$pelim($nick)}          return

    switch -- $cur_phase {
        reinforce { cpu_reinforce $nick }
        attack    { cpu_attack    $nick }
        fortify   { cpu_fortify   $nick }
        default   { advance_turn }
    }
}

proc Risk::cpu_reinforce {nick} {
    variable pcards
    variable to_place
    variable must_trade
    variable game_gen
    variable tarmies
    variable towner
    variable adj

    # Trade in sets while required, or whenever holding 3+ and it's cheap value.
    set guard 0
    while {[llength $pcards($nick)] >= 3 && $guard < 10} {
        incr guard
        set combo [find_set $pcards($nick)]
        if {$combo eq ""} break
        lassign $combo i0 i1 i2
        cmd_trade $nick [expr {$i0+1}] [expr {$i1+1}] [expr {$i2+1}]
        if {!$must_trade} break   ;# trade one optional set, then stop
    }

    # Deploy all troops onto a border territory (own land touching an enemy).
    set targets {}
    foreach t [owned_by $nick] {
        foreach nb $adj($t) { if {$towner($nb) ne $nick} { lappend targets $t; break } }
    }
    if {[llength $targets] == 0} { set targets [owned_by $nick] }
    if {[llength $targets] > 0} {
        # Pick the border territory with the most troops to build a spearhead.
        set best ""
        foreach t $targets {
            if {$best eq "" || $tarmies($t) > $tarmies($best)} { set best $t }
        }
        if {$to_place > 0} { cmd_place $nick $best $to_place }
    } else {
        set to_place 0
        enter_attack_phase $nick
    }
    # cmd_place → enter_attack_phase already schedules the next cpu step.
}

proc Risk::cpu_attack {nick} {
    variable tarmies
    variable towner
    variable adj
    variable game_gen
    variable pending_advance

    if {[llength $pending_advance] > 0} { resolve_advance $nick "" }

    # Find the best favourable attack: our stack clearly beats the defender.
    set best_from ""; set best_to ""; set best_margin 0
    foreach f [owned_by $nick] {
        if {$tarmies($f) < 3} continue   ;# only attack from a position of strength
        foreach t $adj($f) {
            if {$towner($t) eq $nick} continue
            set margin [expr {$tarmies($f) - $tarmies($t)}]
            if {$margin > $best_margin} {
                set best_margin $margin
                set best_from $f
                set best_to   $t
            }
        }
    }

    if {$best_from ne "" && $best_margin >= 2} {
        set dice [expr {min(3, $tarmies($best_from) - 1)}]
        do_battle $nick $best_from $best_to $dice
        if {[llength $pending_advance] > 0} { resolve_advance $nick "" }
        # Continue attacking after a short pause (bounded by the margin test).
        if {[info exists ::Risk::state] && $::Risk::state eq "running" && $nick eq [cur_player]} {
            utimer 2 [list Risk::cpu_take_turn $nick $game_gen]
        }
        return
    }

    # No good attack left — move to fortify.
    enter_fortify_phase $nick
}

proc Risk::cpu_fortify {nick} {
    variable tarmies
    variable towner
    variable adj

    # Move troops from a safe interior stack to a front-line border territory.
    set from ""; set to ""
    foreach f [owned_by $nick] {
        if {$tarmies($f) < 2} continue
        set is_interior 1
        foreach nb $adj($f) { if {$towner($nb) ne $nick} { set is_interior 0; break } }
        if {!$is_interior} continue
        # find a connected border territory to reinforce
        foreach t [owned_by $nick] {
            if {$t eq $f} continue
            set border 0
            foreach nb $adj($t) { if {$towner($nb) ne $nick} { set border 1; break } }
            if {$border && [connected_own $nick $f $t]} { set from $f; set to $t; break }
        }
        if {$from ne ""} break
    }

    if {$from ne "" && $to ne ""} {
        set move [expr {$tarmies($from) - 1}]
        if {$move > 0} {
            cmd_fortify $nick $from $to $move
            return
        }
    }
    end_turn_cleanup $nick
    advance_turn
}

##############################################################################
# HELP
##############################################################################
proc Risk::cmd_help {nick {topic ""}} {
    switch -- [string tolower [string trim $topic]] {
        start -
        join -
        lobby {
            variable join_secs
            to_player $nick "[bold RISK - start/join:] [bold !risk start] opens a ${join_secs}-second join lobby (2-6 players). [bold !risk join] takes an open seat. CPU generals fill empty seats."
        }
        place -
        deploy -
        reinforce {
            to_player $nick "[bold RISK - reinforce:] [bold !risk place <terr> <n>] deploys n new troops onto a territory you own. Reinforcements come from territories/3 (min 3) plus continent-control bonuses."
        }
        trade -
        cards {
            to_player $nick "[bold RISK - cards:] [bold !risk cards] shows your hand by NOTICE, with numbers for trading. [bold !risk trade <a> <b> <c>] trades in a set (3 of a kind, one of each design, or any 2 + a wild)."
        }
        attack -
        advance {
            to_player $nick "[bold RISK - attack:] [bold !risk attack <from> <to> \[dice\]] attacks an adjacent enemy territory. Capturing it prompts [bold !risk advance <n>] to move troops in."
        }
        fortify -
        move {
            to_player $nick "[bold RISK - fortify:] [bold !risk fortify <from> <to> <n>] makes your one end-of-turn move along a chain of territory you control (alias: move)."
        }
        done -
        skip {
            to_player $nick "[bold RISK - done:] [bold !risk done] finishes the current phase: deploy → attack → fortify → end turn."
        }
        map -
        board {
            to_player $nick "[bold RISK - map:] [bold !risk map \[continent\]] shows the board, or just one continent's territories and troop counts."
        }
        status -
        terr -
        adj {
            to_player $nick "[bold RISK - info:] [bold !risk status] shows players/troops/territories/cards. [bold !risk terr \[nick\]] lists a player's territories. [bold !risk adj <terr>] shows a territory's neighbours."
        }
        quit -
        end {
            to_player $nick "[bold RISK - quit/end:] [bold !risk quit] resigns from the game. [bold !risk end] (ops only) force-ends it."
        }
        default {
            to_player $nick "[bold RISK COMMANDS — use !risk <command>]"
            to_player $nick "  [bold start] / [bold join]               — open or join a lobby (2-6 players)"
            to_player $nick "  [bold place <terr> <n>]          — deploy new troops (reinforce phase)"
            to_player $nick "  [bold trade <a> <b> <c>]         — trade a card set (numbers from !risk cards)"
            to_player $nick "  [bold attack <from> <to> \[dice\]] — attack an adjacent enemy territory"
            to_player $nick "  [bold advance <n>]               — move troops into a just-captured territory"
            to_player $nick "  [bold fortify <from> <to> <n>]   — one end-of-turn move along your chain"
            to_player $nick "  [bold done]                      — finish phase: deploy → attack → fortify → end"
            to_player $nick "  [bold map \[continent\]]           — show the board"
            to_player $nick "  [bold status]                    — players, troops, territories, cards"
            to_player $nick "  [bold terr \[nick\]]               — list a player's territories"
            to_player $nick "  [bold adj <terr>]                — show a territory's neighbours"
            to_player $nick "  [bold cards]                     — show your hand (private message)"
            to_player $nick "  [bold quit]                      — resign | [bold end] — (ops) force-end"
            to_player $nick "  [bold output \[mode\]]           — where replies to you go (ops can change it)"
            to_player $nick "  [bold !riskhelp <topic>]         — details on: start, join, place, trade/cards, attack/advance, fortify, done, map, status, terr/adj, quit/end"
        }
    }
}

##############################################################################
# COMMAND DISPATCHER
##############################################################################
proc Risk::pub_risk {nick uhost hand chan text} {
    variable channel
    variable state
    if {![channel_allowed $chan]} return
    # Game state is global, not per-channel: while a game (lobby or running)
    # is live, only ITS channel gets a response, exactly like the old
    # hardcoded single-channel behaviour. When idle, any configured channel
    # may respond (e.g. to open a new lobby there).
    if {$state ne "idle" && [string tolower $chan] ne [string tolower $channel]} return

    # Strip control bytes from the raw command text once, at the door, so echoed
    # rejection messages can't smuggle CTCP/colour/formatting into channel output.
    set text [strip_ctrl $text]
    if {[string length $text] > 400} {
        to_player $nick "$nick: Command is too long."
        return
    }

    set args [regexp -all -inline {\S+} $text]
    set cmd  [string tolower [lindex $args 0]]
    set rest [lrange $args 1 end]

    # Rate-limit output-heavy read-only commands per host (flood amplification).
    # Gameplay commands (see nothrottle) are turn/phase gated and exempt.
    # CPU seats are driven only by cpu_take_turn: a human who takes a CPU's
    # nick must not be able to play its turns.
    variable pis_cpu
    if {[info exists pis_cpu($nick)] && $pis_cpu($nick)} return
    variable nothrottle
    variable players
    set seated [expr {[lsearch -exact $players $nick] >= 0}]
    if {$seated} { variable idle_timeouts; set idle_timeouts 0 }
    # Gameplay commands are exempt for seated players (turn/phase gated), but
    # not for everyone else, whose every attempt would draw a rejection.
    set exempt [expr {[lsearch -exact $nothrottle $cmd] >= 0 &&
                      ($seated || ($cmd eq "start" && $state eq "idle") ||
                       ($cmd eq "join" && $state eq "lobby") || $cmd in {end output})}]
    if {!$exempt && ![spam_ok [string tolower $uhost]]} return

    switch -- $cmd {
        start   { cmd_start $nick $chan }
        join    { cmd_join  $nick }
        place   { cmd_place $nick [lindex $rest 0] [lindex $rest 1] }
        deploy  { cmd_place $nick [lindex $rest 0] [lindex $rest 1] }
        trade   { cmd_trade $nick [lindex $rest 0] [lindex $rest 1] [lindex $rest 2] }
        attack  { cmd_attack $nick [lindex $rest 0] [lindex $rest 1] [lindex $rest 2] }
        advance { cmd_advance $nick [lindex $rest 0] }
        fortify { cmd_fortify $nick [lindex $rest 0] [lindex $rest 1] [lindex $rest 2] }
        move    { cmd_fortify $nick [lindex $rest 0] [lindex $rest 1] [lindex $rest 2] }
        done    { cmd_done $nick }
        skip    { cmd_done $nick }
        end-phase { cmd_done $nick }
        map     { cmd_map $nick [lindex $rest 0] }
        board   { cmd_map $nick [lindex $rest 0] }
        status  { cmd_status $nick }
        terr    { cmd_terr $nick [lindex $rest 0] }
        territories { cmd_terr $nick [lindex $rest 0] }
        mine    { cmd_terr $nick $nick }
        adj     { cmd_adj $nick [lindex $rest 0] }
        cards   { cmd_cards $nick }
        quit    { cmd_quit $nick }
        end     { cmd_end $nick $hand $chan }
        help    { cmd_help $nick [lindex $rest 0] }
        output  { cmd_output $nick $hand [string tolower [lindex $rest 0]] }
        ""      { to_player $nick "RISK — type [bold !risk help] for commands, [bold !risk start] to play." }
        default { to_player $nick "Unknown command. Type [bold !risk help] for a list." }
    }
}

proc Risk::pub_riskhelp {nick uhost hand chan text} {
    # Help is read-only and touches no game state, so (unlike pub_risk) it's
    # available from any configured channel even while a game is live
    # elsewhere -- matching the other game scripts on this bot.
    if {![channel_allowed $chan]} return
    if {![spam_ok [string tolower $uhost]]} return
    set text [strip_ctrl [string trim $text]]
    if {[string length $text] > 100} return
    cmd_help $nick [lindex [split $text] 0]
}

# A player who changes nick keeps their seat, territories and cards.
proc Risk::on_nick {nick uhost hand chan newnick} {
    variable state
    variable channel
    variable players
    variable pis_cpu
    variable towner
    variable cpu_names
    variable pending_advance
    if {$state eq "idle" || ![string equal -nocase $chan $channel]} return
    set i [lsearch -exact $players $nick]
    if {$i < 0 || $pis_cpu($nick) || $nick eq $newnick} return
    if {[lsearch -exact $players $newnick] >= 0} return
    if {[lsearch -exact -nocase $cpu_names $newnick] >= 0 || $newnick eq "?"} return
    lset players $i $newnick
    foreach arr {pis_cpu pelim pcards} {
        upvar #0 ::Risk::$arr a
        if {[info exists a($nick)]} { set a($newnick) $a($nick); unset a($nick) }
    }
    foreach {t owner} [array get towner] {
        if {$owner eq $nick} { set towner($t) $newnick }
    }
}

##############################################################################
# BINDINGS
##############################################################################
catch { unbind pub - "!risk"     Risk::pub_risk }
catch { unbind pub - "!riskhelp" Risk::pub_riskhelp }
bind pub - "!risk"     Risk::pub_risk
bind pub - "!riskhelp" Risk::pub_riskhelp
catch { unbind nick - * Risk::on_nick }
bind nick - * Risk::on_nick
# The old "loaded" handler reset the game at startup, which would throw away
# a game restored after .restart.
catch { unbind evnt - loaded Risk::on_loaded }
catch { unbind evnt - rehash Risk::on_loaded }
foreach _ev {rehash} { catch { unbind evnt - $_ev Risk::on_rehash }; bind evnt - $_ev Risk::on_rehash }
foreach _ev {prerestart die sigterm sigquit} {
    catch { unbind evnt - $_ev Risk::on_shutdown }
    bind evnt - $_ev Risk::on_shutdown
}
unset -nocomplain _ev

# Fresh interpreter after .restart/.die: pick up the saved game, if any.
if {$::Risk::state eq "idle"} { Risk::restore_saved_game }

# Banner derived from the configured scope rather than a hardcoded channel
# name, which no longer exists now that channel is runtime state.
if {[llength $Risk::channels_cfg] == 0} {
    set _rk_scope "every channel the bot is on"
} else {
    set _rk_scope [join $Risk::channels_cfg {, }]
}
putlog "Risk: loaded ($_rk_scope) — type !risk start to play, !riskhelp for commands."
unset -nocomplain _rk_scope

##############################################################################
# END risk.tcl
##############################################################################
