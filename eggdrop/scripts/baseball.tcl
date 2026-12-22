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
#
#  baseball.tcl  --  Hall-of-Fame Baseball for Eggdrop
#
#  A full 9-inning baseball simulation for Eggdrop/IRC channels.
#  Users build teams by drafting from a shared player pool that spans
#  four tiers: Hall of Famers, Old-Time All-Stars, (modern) All-Stars,
#  and Regulars. Play one-off exhibition games or run a full round-robin
#  Season with standings, a schedule, and accumulating stats/leaders.
#
#  INSTALL:
#    1. Copy this file to your eggdrop's scripts/ directory.
#    2. Add to your eggdrop.conf:
#         source scripts/baseball.tcl
#    3. .rehash or restart the bot.
#
#  All game data (teams, rosters, schedule, stats, standings) is saved
#  to scripts/baseball_data.db and reloaded automatically on startup.
#
#  COMMANDS  (default trigger: !bb ; change $baseball::trigger below)
#  ---------------------------------------------------------------------
#   !bb help [topic]                - command list, or details on one topic
#                                      (team|draft|lineup|play|cpu|season|
#                                       postseason|stats|players|autodraft|
#                                       channel)
#   !bb players [hof|old|star|reg]  - list undrafted free agents
#   !bb player <name>               - show a player's full card
#   !bb team new <name>             - start a new team (you are the owner,
#                                      max 5 teams per person)
#   !bb team list                   - list all teams
#   !bb team roster <name>          - show a team's roster
#   !bb draft <team> <player>       - add a free agent to your team
#   !bb release <team> <player>     - drop a player back to free agency
#   !bb autodraft <team> [tier]     - (team owner only) auto-fill every empty
#                                      roster slot (one per position, incl.
#                                      SP/RP) with the best available free
#                                      agent; tier: hof|old|star|reg|all
#                                      restricts picks to one player tier
#   !bb lineup <team>               - auto-fill/show the starting lineup
#                                      (team owner only)
#   !bb play <teamA> <teamB>        - simulate a 9-inning exhibition game
#   !bb cpu new <name> [level] [tier] - build a computer-controlled team
#                                      (level: elite|normal|weak|random;
#                                       tier: hof|old|star|reg|all -- limits
#                                       picks to one player tier, e.g.
#                                       "!bb cpu new CPU-Legends elite hof"
#                                       for an all-time Hall-of-Fame team)
#   !bb playcpu <yourteam> [level] [tier] - quick game vs a shared CPU opponent
#   !bb season start                - (channel op / bot master only) build
#                                      a round-robin season schedule
#   !bb season sched [n]            - show the next n scheduled games
#   !bb season next                 - simulate the next scheduled game
#   !bb season standings            - show the standings table
#   !bb season reset                - (channel op / bot master only) wipe
#                                      the season (schedule/standings/stats)
#   !bb postseason start              - (channel op / bot master only) once the
#                                      regular season is fully played, seed
#                                      the top 4 teams into a bracket:
#                                      two best-of-5 semifinals feeding a
#                                      best-of-7 Championship Series
#   !bb postseason next                - play the next postseason game
#   !bb postseason bracket             - show current postseason matchups/scores
#   !bb postseason reset                - (channel op / bot master only) wipe
#                                      the postseason bracket
#   !bb stats <player>              - career/season stat line for a player
#   !bb leaders [avg|hr|rbi|era|so] - statistical leaders
#   !bb save / !bb load              - manual data save/load (bot master)
#   !bb active [#channel|default]    - show whether baseball is switched on
#                                      or off for the channel you're in (or
#                                      the default, in a query); naming a
#                                      #channel or "default" checks that
#                                      scope from anywhere.
#   !bb enable [#channel|default]     - (channel op / bot master only) turn
#   !bb disable [#channel|default]      baseball on/off for a channel (or
#                                      the global default). With no target,
#                                      applies to the channel it was typed
#                                      in (or the default, outside a
#                                      channel). A disabled channel goes
#                                      completely silent for every other
#                                      command -- as if the script weren't
#                                      loaded there -- except "enable",
#                                      "disable", and "active" themselves,
#                                      so an admin can never lock a channel
#                                      out of being turned back on.
#
#  NOTE ON THE BIND MASK: eggdrop's pub bind convention differs between
#  installs -- some strip the "!" trigger before matching, some don't.
#  This script assumes it does NOT (mask is "!bb", matching how other
#  scripts are commonly bound). If commands don't respond after loading
#  cleanly, try changing the bind line near the bottom of this file to
#  bind on "${baseball::trigger}" instead of "${baseball::cmdprefix}${baseball::trigger}".
#
##############################################################################

# Re-source / .rehash hygiene.
#
# Eggdrop's .rehash re-sources this file into the SAME interpreter. The
# autosave chain at the bottom is self-rescheduling, so without this every
# rehash left the previous chain running and started another one beside it:
# after N rehashes the bot was doing N+1 full save_data disk writes every
# autosavesecs, forever, with no way to stop them short of a restart.
#
# Deliberately NOT a "namespace delete ::baseball" like some scripts do --
# the live pool, rosters, lineups and drafts live in this namespace and
# re-sourcing is meant to preserve them (init_pool's own array-size guard
# depends on that). Only the two things that genuinely duplicate are torn
# down here: the timer, and the command bind.
# saved data lives in <eggdrop>/data, see datadir.tcl
source [file join [file dirname [file normalize [info script]]] datadir.tcl]
if {[namespace exists ::baseball]} {
    if {[info exists ::baseball::autosave_timer_id] && $::baseball::autosave_timer_id ne ""} {
        catch { killutimer $::baseball::autosave_timer_id }
        set ::baseball::autosave_timer_id ""
    }
    # Unbind the trigger we actually registered last time, which is not
    # necessarily the one configured now -- editing `trigger` or `cmdprefix`
    # and rehashing otherwise left the OLD command bound alongside the new.
    if {[info exists ::baseball::bound_trigger] && $::baseball::bound_trigger ne ""} {
        catch { unbind pub - $::baseball::bound_trigger baseball::pub_trigger }
    }
    # Same leak, same fix, for the standalone "!baseballhelp" alias trigger
    # added alongside "!bb"/"!bb help" below.
    if {[info exists ::baseball::bound_helptrigger] && $::baseball::bound_helptrigger ne ""} {
        catch { unbind pub - $::baseball::bound_helptrigger baseball::pub_baseballhelp }
    }
    foreach _ev {prerestart die} { catch { unbind evnt - $_ev baseball::on_shutdown } }
    unset -nocomplain _ev
}

namespace eval baseball {

    # Anchored to wherever this script actually lives, not to Eggdrop's
    # current working directory (which varies by how/where the process was
    # started -- a bare relative path like the old "scripts/baseball_data.db"
    # would resolve differently under cron, a systemd unit with a different
    # WorkingDirectory, or a manual restart from another shell, silently
    # reading/writing the wrong file or landing in a directory with looser
    # permissions than intended).
    variable script_dir [file normalize [file dirname [info script]]]

    # ---------------------------------------------------------------- config
    # Config knobs: a bare `variable NAME` (declare) plus `set` (assign), so
    # the current value is applied on every load and every .rehash. Note
    # that `variable NAME value` ALSO assigns on every evaluation -- which is
    # exactly why live game state further down must not use that form.
    variable trigger;     set trigger    "bb"
    variable cmdprefix;   set cmdprefix   "!"
    variable helptrigger; set helptrigger  "!baseballhelp"  ;# standalone alias for "!bb help" -- see pub_baseballhelp
    variable datafile;    set datafile    [file join [::datadir::dir baseball scripts/baseball_data.db*] baseball_data.db]
    variable maxroster;   set maxroster    25
    variable maxteamsperowner; set maxteamsperowner 5
    # Hard cap on the total number of teams (human + CPU). Teams are keyed to
    # a NICK and there is no delete command, so without this anyone could
    # cycle nicks and create teams without end -- each one making every
    # save_data write bigger, forever.
    variable maxteams;    set maxteams     200
    variable autosavesecs; set autosavesecs 300

    # How the bulkier, single-user-facing responses are delivered --
    # !bb players, !bb player, !bb stats, !bb team roster, and !bb help/
    # !baseballhelp. These are the commands most likely to flood a channel
    # (players/roster/help can run to several trickled lines via
    # send_ratelimited), so they route through baseball::reply below, which
    # this setting controls:
    #   chan    - PRIVMSG to the channel (default, original behavior)
    #   notice  - NOTICE to the requesting nick, off-channel
    #   msg     - PRIVMSG to the requesting nick, off-channel
    # Anything NOT in that list -- team new/list, draft/release, lineup,
    # autodraft, play/playcpu, season/postseason, leaders, standings --
    # deliberately still always goes to the channel: those either confirm
    # an action that changes shared game state or are themselves the
    # shared competitive info (results, standings, leaderboards) other
    # people in the channel are meant to see.
    variable outmode; set outmode "notice"
    if {[lsearch -exact {chan notice msg} $outmode] < 0} { set outmode "chan" }

    # Tracked so the rehash guard above can cancel them. Set with an
    # [info exists] guard rather than a plain "variable NAME value": a bare
    # assignment runs again on every re-source and would blank a live timer
    # id, which is exactly what makes the old chain unkillable.
    variable autosave_timer_id
    if {![info exists autosave_timer_id]} { set autosave_timer_id "" }
    variable bound_trigger
    if {![info exists bound_trigger]} { set bound_trigger "" }
    variable bound_helptrigger
    if {![info exists bound_helptrigger]} { set bound_helptrigger "" }

    # Per-channel (or global-default) on/off switch for the whole !bb
    # command, so it can be silenced in specific channels (or everywhere)
    # without unloading the script. 1 = on, 0 = off. $enabled_default is
    # the fallback used by any channel with no entry in enabled_bychan.
    # See baseball::channel_enabled / "!bb enable" / "!bb disable" /
    # "!bb active". Guarded like autosave_timer_id/bound_trigger above (not
    # game data reloaded from baseball_data.db on every source) so a live
    # in-session change survives a rehash even before the next save/load
    # cycle; save_data/load_data below also persist it across a full
    # restart.
    variable enabled_default
    if {![info exists enabled_default]} { set enabled_default 1 }
    variable enabled_bychan
    if {![array exists enabled_bychan]} { array set enabled_bychan {} }

    # Whether this interpreter has already loaded baseball_data.db. On a
    # .rehash the live state in memory is the newest copy, so it is NOT
    # reloaded from disk -- that used to overwrite it with the last save,
    # silently rolling the game back if a save had failed (disk full, etc).
    # A fresh start or .restart (new interpreter) loads it; "!bb load"
    # still reloads it on demand.
    variable data_loaded
    if {![info exists data_loaded]} { set data_loaded 0 }

    # ------------------------------------------------------------- game data
    # pool(name)      = {pos tier bat pow spd fld pit}
    # owner(name)     = team owning this player, or "" if free agent
    # teams(name)     = {owner wins losses runsfor runsagainst}
    # roster(team)    = list of player names on that team
    # lineup(team)    = list of 9 {pos player} pairs, batting order
    # starter(team)   = name of the pitcher currently set as starter
    # stats(name)     = {ab h 2b 3b hr rbi bb so_bat ip er k_pit w l sv}
    # schedule         = list of {home away played homescore awayscore}
    # poround          = "" | "semis" | "final" | "done" -- current postseason stage
    # poseries         = list of series records, one per active/completed matchup:
    #                    {label teamA teamB winsA winsB bestof done winner}
    #                    teamA always holds home-field advantage in that series.

    variable pool
    variable owner
    variable teams
    variable roster
    variable lineup
    variable starter
    variable stats
    # Guarded: `variable NAME value` assigns on every source, so a .rehash
    # used to wipe the live schedule and postseason bracket back to empty
    # (only a restore from the last save brought them back, losing anything
    # since). The arrays below are fine as they are -- `array set x {}` on an
    # existing array merges nothing and keeps its contents.
    variable schedule
    variable poround
    variable poseries
    if {![info exists schedule]} { set schedule {} }
    if {![info exists poround]}  { set poround "" }
    if {![info exists poseries]} { set poseries {} }

    array set pool   {}
    array set owner  {}
    array set teams  {}
    array set roster {}
    array set lineup {}
    array set starter {}
    array set stats  {}
}

# ============================================================================
#  PLAYER POOL
# ============================================================================

proc baseball::clamp {v lo hi} {
    if {$v < $lo} { return $lo }
    if {$v > $hi} { return $hi }
    return $v
}

proc baseball::rrange {lo hi} {
    return [expr {$lo + int(rand() * ($hi - $lo + 1))}]
}

# add one player to the master pool.
#   pos  : C 1B 2B 3B SS LF CF RF DH SP RP
#   tier : hof old star reg
proc baseball::addplayer {name pos tier bat pow spd fld pit} {
    variable pool
    variable owner
    # Skip a player already in the pool rather than re-rolling them. This is
    # what actually makes init_pool safe to run on every load (including a
    # rehash, not just the process's first load) without disturbing anyone's
    # existing ratings, ownership, or stats -- see init_pool below.
    if {[info exists pool($name)]} { return }
    set pool($name) [list $pos $tier $bat $pow $spd $fld $pit]
    set owner($name) ""
}

# fields inside a pool entry, by index
proc baseball::p_pos  {name} { lindex $baseball::pool($name) 0 }
proc baseball::p_tier {name} { lindex $baseball::pool($name) 1 }
proc baseball::p_bat  {name} { lindex $baseball::pool($name) 2 }
proc baseball::p_pow  {name} { lindex $baseball::pool($name) 3 }
proc baseball::p_spd  {name} { lindex $baseball::pool($name) 4 }
proc baseball::p_fld  {name} { lindex $baseball::pool($name) 5 }
proc baseball::p_pit  {name} { lindex $baseball::pool($name) 6 }

proc baseball::tiername {t} {
    switch -- $t {
        hof  { return "Hall of Famer" }
        old  { return "Old-Time All-Star" }
        star { return "All-Star" }
        reg  { return "Regular" }
        default { return $t }
    }
}

proc baseball::ispitcher {name} {
    set p [baseball::p_pos $name]
    return [expr {$p eq "SP" || $p eq "RP"}]
}

# builds the full player pool. Only ever called once (guarded by array size)
# so that re-sourcing the script mid-session doesn't clobber live drafts --
# drafted-to ownership lives in a separate file that's loaded afterward.
proc baseball::init_pool {} {
    variable pool
    # Previously returned immediately whenever the pool array was already
    # non-empty, which was meant to stop re-sourcing from re-rolling live
    # players (see the comment above this proc) -- but it also meant this
    # whole function only ever ran to completion ONCE per process. A player
    # added to the tier lists below in a future edit of this script had no
    # existing pool($name) entry, so it needed the array to be genuinely
    # empty to get picked up -- i.e. a full bot restart, not the ".rehash"
    # this file's own INSTALL section and comments elsewhere treat as
    # equivalent. addplayer above now does the actual per-player guard
    # (skip if already in the pool), so this can safely run every time the
    # script loads, including every rehash, and any newly-added player
    # reaches the pool without needing a restart.
    set poolwaslive [expr {[array size pool] > 0}]

    # position rotation used while stamping out each tier so every tier
    # ends up with a reasonable spread across the diamond.
    set poslist {C 1B 2B 3B SS LF CF RF DH SP SP RP}

    # ---- Hall of Famers ---------------------------------------------------
    # each player is paired with their actual primary career position,
    # rather than being stamped from a generic rotation.
    set hof {
        {{Cal Ashworth} RF}  {{Lonnie Grimsby} 1B}  {{Ellery Wexford} CF}
        {{Barnaby Yarrow} RF}  {{Milt Stanhope} CF}  {{Lonnie Brennigan} LF}
        {{Merle Kingsley} CF}  {{Homer Jorgensen} CF}  {{Chester Kingsley} LF}
        {{Corwin Jorgensen} 2B}  {{Ellis Vanterpool} SS}  {{Otis Dunmore} 2B}
        {{Walt Carrigan} RF}  {{Duke Nesbitt} C}  {{Grover Wexford} C}
        {{Grover Ashbrook} SS}  {{Grover Brennigan} RF}  {{Alton Carrigan} 3B}
        {{Silas Thistlewood} 3B}  {{Fenwick Stanhope} RF}  {{Jasper Farnsworth} RF}
        {{Amos Holloway} RF}  {{Homer Coltrane} 3B}  {{Homer Thistlewood} SS}
        {{Ignatius Kettering} 1B}  {{Alton Dunmore} CF}  {{Amos Grimsby} SP}
        {{Herschel Underhill} SP}  {{Grover Rutherford} SP}  {{Emmett Jorgensen} SP}
        {{Ignatius Grimsby} SP}  {{Dutch Vanterpool} SP}  {{Gus Farnsworth} SP}
        {{Jasper Ashbrook} SP}  {{Homer Holloway} SP}  {{Ellis Yarrow} LF}
    }
    foreach entry $hof {
        set n   [lindex $entry 0]
        set pos [lindex $entry 1]
        if {$pos eq "SP" || $pos eq "RP"} {
            baseball::addplayer $n $pos hof \
                [baseball::rrange 30 45] [baseball::rrange 20 35] \
                [baseball::rrange 40 70] [baseball::rrange 70 90] \
                [baseball::rrange 90 99]
        } else {
            baseball::addplayer $n $pos hof \
                [baseball::rrange 88 99] [baseball::rrange 85 99] \
                [baseball::rrange 60 95] [baseball::rrange 80 97] 0
        }
    }

    # ---- Additional Hall of Famers (2 more per position, explicit slots) --
    set hof_extra {
        {{Otis Vanterpool} C}  {{Barnaby Ivester} C}  {{Walt Halloran} 1B}
        {{Fenwick Pemberton} 1B}  {{Ellery Quincey} 2B}  {{Alton Vanterpool} 2B}
        {{Roy Ashworth} 3B}  {{Barnaby Underhill} 3B}  {{Roy Delacroix} SS}
        {{Cyrus Kingsley} SS}  {{Barnaby Stanhope} LF}  {{Lonnie Underhill} LF}
        {{Fenwick Farnsworth} CF}  {{Roy Lattimore} CF}  {{Ellery Lattimore} RF}
        {{Ignatius Holloway} RF}  {{Duke Blackwood} DH}  {{Lonnie Ashworth} DH}
        {{Roy Farnsworth} SP}  {{Duke Farnsworth} SP}  {{Grover Grimsby} RP}
        {{Wendell Pemberton} RP}
    }
    foreach entry $hof_extra {
        set n   [lindex $entry 0]
        set pos [lindex $entry 1]
        if {$pos eq "SP" || $pos eq "RP"} {
            baseball::addplayer $n $pos hof \
                [baseball::rrange 30 45] [baseball::rrange 20 35] \
                [baseball::rrange 40 70] [baseball::rrange 70 90] \
                [baseball::rrange 90 99]
        } else {
            baseball::addplayer $n $pos hof \
                [baseball::rrange 88 99] [baseball::rrange 85 99] \
                [baseball::rrange 60 95] [baseball::rrange 80 97] 0
        }
    }

    # ---- Old-Time All-Stars (pre-1960) -------------------------------------
    # paired with actual primary career position, as with the HOF list above.
    set old {
        {{Zeke Quillen} C}  {{Dutch Jankowski} SP}  {{Chick Merriwether} CF}
        {{Slim Grissom} CF}  {{Sunny Pruitt} 1B}  {{Pug Merriwether} 1B}
        {{Kid Pruitt} SP}  {{Doc Hargrove} SP}  {{Moose Larrabee} SP}
        {{Slim Whitfield} CF}  {{Big Duquette} 2B}  {{Pug Applewhite} 2B}
        {{Slim Standish} RF}  {{Speed Kowalczyk} SP}  {{Zeke Bramwell} SP}
        {{Slim Ostrander} 1B}  {{Dutch Stromberg} 1B}  {{Fritz Renfrow} 2B}
        {{Doc Muldoon} SS}  {{Doc Duquette} SS}  {{Tex Isbell} LF}
        {{Whitey Obermeyer} LF}  {{Cletus Stromberg} RF}  {{Cap Renfrow} CF}
        {{Slim Quillen} RF}  {{Slim Prentiss} 1B}  {{Blackie Quaid} C}
        {{Rip Isbell} 2B}  {{Moose Bramwell} 3B}  {{Lefty Nashborough} SS}
    }
    foreach entry $old {
        set n   [lindex $entry 0]
        set pos [lindex $entry 1]
        if {$pos eq "SP" || $pos eq "RP"} {
            baseball::addplayer $n $pos old \
                [baseball::rrange 28 42] [baseball::rrange 18 32] \
                [baseball::rrange 40 65] [baseball::rrange 65 88] \
                [baseball::rrange 86 97]
        } else {
            baseball::addplayer $n $pos old \
                [baseball::rrange 84 96] [baseball::rrange 80 96] \
                [baseball::rrange 55 92] [baseball::rrange 78 95] 0
        }
    }

    # ---- Additional Old-Time All-Stars (2 more per position) --------------
    set old_extra {
        {{Cletus Tuckerman} C}  {{Wally Tuckerman} C}  {{Doc Stromberg} 1B}
        {{Cletus Ostrander} 1B}  {{Big Whitfield} 2B}  {{Pug Stromberg} 2B}
        {{Wally Castellano} 3B}  {{Zeke Ostrander} 3B}  {{Wally Standish} SS}
        {{Kid Quaid} SS}  {{Kid Muldoon} LF}  {{Casey Tuckerman} LF}
        {{Red Hargrove} CF}  {{Rube Bramwell} RF}  {{Wally Grissom} RF}
        {{Doc Yancey} RF}  {{Casey Kettleman} DH}  {{Rube Merriwether} DH}
        {{Lefty Pruitt} SP}  {{Gabby Quillen} SP}  {{Bull Grissom} RP}
        {{Moose Tuckerman} RP}
    }
    foreach entry $old_extra {
        set n   [lindex $entry 0]
        set pos [lindex $entry 1]
        if {$pos eq "SP" || $pos eq "RP"} {
            baseball::addplayer $n $pos old \
                [baseball::rrange 28 42] [baseball::rrange 18 32] \
                [baseball::rrange 40 65] [baseball::rrange 65 88] \
                [baseball::rrange 86 97]
        } else {
            baseball::addplayer $n $pos old \
                [baseball::rrange 84 96] [baseball::rrange 80 96] \
                [baseball::rrange 55 92] [baseball::rrange 78 95] 0
        }
    }

    # ---- Modern All-Stars ---------------------------------------------------
    # paired with actual primary position, as with the HOF/Old-Time lists.
    set star {
        {{Cruz Blackmon} CF}  {{Trey Delgado} RF}  {{Jalen Osei} DH}
        {{Tomas Harkness} RF}  {{Ren Chavarria} 1B}  {{Tanner Estevez} SP}
        {{Trey Quiroga} SP}  {{Deshawn Baptiste} SP}  {{Milo Kowalski} SP}
        {{Zane Osei} 3B}  {{Nico Prescott} 3B}  {{Trey Fontaine} SS}
        {{Marco Sotelo} 2B}  {{Jalen Delgado} 1B}  {{Diego Fontaine} RF}
        {{Tomas Tibbetts} RF}  {{Cruz Ibarra} 1B}  {{Kaimana Nakashima} RF}
        {{Diego Kowalski} SP}  {{Trey Sandoval} SP}  {{Deshawn Donahue} 1B}
        {{Diego Guzman} DH}  {{Jaylen Quiroga} 3B}  {{Deshawn Moreau} SS}
        {{Nico Okafor} 3B}  {{Ren Nakashima} 1B}  {{Kobe Chavarria} C}
        {{Tanner Kaczmarek} 1B}  {{Bryce Nakashima} RF}  {{Kai Marchand} SS}
    }
    foreach entry $star {
        set n   [lindex $entry 0]
        set pos [lindex $entry 1]
        if {$pos eq "SP" || $pos eq "RP"} {
            baseball::addplayer $n $pos star \
                [baseball::rrange 25 40] [baseball::rrange 15 30] \
                [baseball::rrange 35 60] [baseball::rrange 60 82] \
                [baseball::rrange 82 94]
        } else {
            baseball::addplayer $n $pos star \
                [baseball::rrange 80 93] [baseball::rrange 78 93] \
                [baseball::rrange 60 95] [baseball::rrange 75 92] 0
        }
    }

    # ---- Additional Modern All-Stars (3 more per position) ----------------
    set star_extra {
        {{Cruz Sandoval} C}  {{Zane Kowalski} C}  {{Tanner Jansen} C}
        {{Tomas Blackmon} 1B}  {{Marco Estevez} 1B}  {{Kaden Castellanos} 1B}
        {{Cruz Jansen} 2B}  {{Jaylen Reyes} 2B}  {{Trey Prescott} 2B}
        {{Dre Nakamura} 3B}  {{Jalen Harkness} 3B}  {{Rio Harkness} 3B}
        {{Enzo Okafor} SS}  {{Tomas Kowalski} SS}  {{Wyatt Ibarra} SS}
        {{Dario Chavarria} RF}  {{Deshawn Chavarria} LF}  {{Dax Estevez} LF}
        {{Kai Ibarra} CF}  {{Malik Lindgren} CF}  {{Tanner Delgado} CF}
        {{Diego Lindgren} RF}  {{Tomas Reyes} RF}  {{Kaden Whitlock} RF}
        {{Jaylen Prescott} DH}  {{Ren Ruiz} DH}  {{Malik Whitlock} DH}
        {{Milo Lindgren} SP}  {{Malik Baptiste} SP}  {{Dez Nakamura} SP}
        {{Kai Ferreira} RP}  {{Kaden Estevez} RP}  {{Dax Jansen} RP}
    }
    foreach entry $star_extra {
        set n   [lindex $entry 0]
        set pos [lindex $entry 1]
        if {$pos eq "SP" || $pos eq "RP"} {
            baseball::addplayer $n $pos star \
                [baseball::rrange 25 40] [baseball::rrange 15 30] \
                [baseball::rrange 35 60] [baseball::rrange 60 82] \
                [baseball::rrange 82 94]
        } else {
            baseball::addplayer $n $pos star \
                [baseball::rrange 80 93] [baseball::rrange 78 93] \
                [baseball::rrange 60 95] [baseball::rrange 75 92] 0
        }
    }

    # ---- Regulars (generated pool of everyday role players/journeymen) ----
    set firsts {Jim Bob Mike Dave Tom Steve Rich Greg Kevin Brian Scott \
                Mark Paul Chris Danny Eric Frank Gary Jerry Larry Sam \
                Tony Wade Hank Jack Curt Randy Alan Roy Dean Neal Vic \
                Walt Fred Lou Rex Cole Cody Drew Zack}
    set lasts  {Anderson Baker Carter Dixon Ellis Foster Grant Hayes \
                Irwin Jones Keller Lang Morgan Nash Owens Perry Quinn \
                Reed Sanders Turner Underwood Vance Walsh Young Zimmer \
                Barrett Cole Dunn Ford Hunt Lane Marsh Nolan Price \
                Ross Stone Tate Vaughn West Cross}
    set n 0
    foreach fn $firsts {
        foreach ln $lasts {
            incr n
            # only take every 6th combo so the pool is large but not huge
            if {$n % 6 != 0} { continue }
            set name "$fn $ln"
            set pos [lindex $poslist [expr {$n % [llength $poslist]}]]
            if {$pos eq "SP" || $pos eq "RP"} {
                baseball::addplayer $name $pos reg \
                    [baseball::rrange 15 30] [baseball::rrange 10 25] \
                    [baseball::rrange 35 65] [baseball::rrange 45 65] \
                    [baseball::rrange 55 78]
            } else {
                baseball::addplayer $name $pos reg \
                    [baseball::rrange 55 78] [baseball::rrange 50 78] \
                    [baseball::rrange 45 85] [baseball::rrange 55 82] 0
            }
        }
    }
    if {$poolwaslive} {
        putlog "baseball.tcl: player pool re-checked on load ([array size baseball::pool] players; any newly-added ones were just added, existing ratings untouched)."
    } else {
        putlog "baseball.tcl: player pool initialized ([array size baseball::pool] players)."
    }
}

# ============================================================================
#  PERSISTENCE
# ============================================================================

proc baseball::save_data {} {
    variable datafile
    variable pool
    variable owner
    variable teams
    variable roster
    variable lineup
    variable starter
    variable stats
    variable schedule
    variable poround
    variable poseries
    variable enabled_default
    variable enabled_bychan

    # Never overwrite a save that failed to load. A successful manual
    # load after repair re-enables automatic saves.
    variable blocked_save
    if {[info exists blocked_save] && $blocked_save eq $datafile} {return 0}
    set tmp ""
    if {[catch {
        set fh [::datadir::temp $datafile tmp]
    } err]} {
        putlog "baseball.tcl: ERROR saving data: $err"
        return 0
    }
    if {[catch {
        puts $fh "# baseball.tcl data file -- auto-generated, do not hand-edit"
        # The player pool itself has to be persisted, not just who owns whom.
        # init_pool builds every rating with rrange (random), and the pool was
        # never saved -- so the "array size pool" guard only held WITHIN one
        # process. Across an eggdrop restart every player was re-rolled: teams,
        # rosters and career stats came back intact, but the players on those
        # rosters silently became different players. Drafting a 99-power Hall
        # of Famer means nothing if he comes back an 86 next Tuesday, and the
        # accumulated stats then belong to ratings that no longer exist.
        # Absolute ::baseball:: names, so the file loads no matter which
        # namespace sources it or whether an array currently exists.
        foreach n [array names pool] {
            puts $fh [list set ::baseball::pool($n) $pool($n)]
        }
        foreach n [array names owner] {
            if {$owner($n) ne ""} {
                puts $fh [list set ::baseball::owner($n) $owner($n)]
            }
        }
        foreach n [array names teams]   { puts $fh [list set ::baseball::teams($n)   $teams($n)] }
        foreach n [array names roster]  { puts $fh [list set ::baseball::roster($n)  $roster($n)] }
        foreach n [array names lineup]  { puts $fh [list set ::baseball::lineup($n)  $lineup($n)] }
        foreach n [array names starter] { puts $fh [list set ::baseball::starter($n) $starter($n)] }
        foreach n [array names stats]   { puts $fh [list set ::baseball::stats($n)   $stats($n)] }
        puts $fh [list set ::baseball::schedule   $schedule]
        puts $fh [list set ::baseball::poround    $poround]
        puts $fh [list set ::baseball::poseries   $poseries]
        # Per-channel/global !bb on-off scope (see the config-block comment
        # above enabled_default) -- persisted the same way as everything
        # else here so a channel switched off stays off across a restart,
        # not just a rehash.
        puts $fh [list set ::baseball::enabled_default $enabled_default]
        foreach n [array names enabled_bychan] {
            puts $fh [list set ::baseball::enabled_bychan($n) $enabled_bychan($n)]
        }
        close $fh
        ::datadir::commit $tmp $datafile
        catch { file attributes $datafile -permissions 0600 }
    } err]} {
        putlog "baseball.tcl: ERROR saving data: $err"
        catch { close $fh }
        catch { file delete -- $tmp }
        return 0
    }
    return 1
}

# Older saves are Tcl lists of literal set records. Parse them as data
# without evaluating the file. Validate the whole file before applying it.
proc baseball::load_data {} {
    variable datafile
    variable blocked_save
    if {![file exists $datafile]} {return 0}
    set blocked_save $datafile
    if {[catch {
        set fh [::datadir::reader $datafile]
        set rows {}
        set line ""
        try {
            while {[gets $fh part] >= 0} {
                if {$line eq "" && ([string trim $part] eq "" || [string match "#*" [string trimleft $part]])} continue
                if {$line ne ""} {append line "\n"}
                append line $part
                if {[string length $line] > 2097152} {error "record too large"}
                if {![info complete $line]} continue
                if {[llength $line] != 3 || [lindex $line 0] ne "set"} {error "invalid record"}
                lassign $line op key value
                if {![regexp {^::baseball::(?:(?:pool|owner|teams|roster|lineup|starter|stats|enabled_bychan)\([^\r\n\x00]+\)|schedule|poround|poseries|enabled_default)$} $key]} {
                    error "invalid record name"
                }
                if {[string match {::baseball::enabled*} $key] && ![string is boolean -strict $value]} {
                    error "invalid channel state"
                }
                dict set rows $key $value
                set line ""
            }
        } finally {close $fh}
        if {$line ne "" || ![dict exists $rows ::baseball::schedule] ||
            ![dict exists $rows ::baseball::poround] || ![dict exists $rows ::baseball::poseries]} {
            error "incomplete save"
        }
    }]} {
        putlog "baseball.tcl: invalid save retained. Repair the file and load again before saving."
        return 0
    }
    dict for {key value} $rows {set $key $value}
    unset -nocomplain blocked_save
    return 1
}

proc baseball::autosave {} {
    variable autosavesecs
    variable autosave_timer_id
    baseball::save_data
    set autosave_timer_id [utimer $autosavesecs baseball::autosave]
}

# ============================================================================
#  HELPERS
# ============================================================================

# Strips anything that could smuggle a second IRC line or fake formatting
# out of user-supplied text (team names, player search queries) before it
# is echoed back into the channel or stored in a team/roster name. CR/LF
# are the important ones -- this text is interpolated straight into a
# "PRIVMSG $chan :..." handed to putserv, so a bare CR/LF would let the
# remainder be parsed by the server as a second, attacker-chosen line; the
# other C0 control bytes (bold/color/reset/underline, the 0x01 CTCP
# delimiter) let a crafted team name paint fake formatting or masquerade as
# something other than plain text. Also caps length so one absurdly long
# name can't bloat baseball_data.db or blow past IRC's line limit on every
# message that mentions it. This bot had no equivalent of this anywhere;
# every user-controlled string was echoed back verbatim.
proc baseball::sanitize {text {maxlen 64}} {
    set text [string map {\r "" \n " " \t " "} $text]
    set out ""
    foreach ch [split $text ""] {
        scan $ch %c code
        if {$code < 0x20 || $code == 0x7F} { continue }
        append out $ch
    }
    set out [string trim $out]
    if {[string length $out] > $maxlen} {
        set out [string range $out 0 [expr {$maxlen - 1}]]
    }
    return $out
}

# Generic per-nick-per-action cooldown, in memory only (resets on
# restart). Used to floor how often the "expensive" actions below --
# creating a team, playing a game, advancing a season/postseason game --
# can be fired: each one triggers a full save_data disk write, and play/
# playcpu/season next/postseason next additionally flood the channel with
# a whole game's worth of PRIVMSG lines. None of that had any rate limit
# at all before, so any single channel member could spam !bb play (or cpu
# new, over and over, to squat team-name slots -- see cmd_cpu_new) as fast
# as they could send lines.
namespace eval baseball { variable last_action_at ; array set last_action_at {} }
proc baseball::cooldown_ok {key seconds} {
    variable last_action_at
    set now [clock seconds]
    # This array gains an entry per (action, nick) and nothing ever removed
    # one, so across a long uptime on a busy channel -- especially with nick
    # churn -- it grew for the life of the process. The longest cooldown here
    # is 5 seconds, so an entry an hour old cannot possibly still be
    # throttling anything and dropping it can never let a blocked action
    # through early. Only swept once the array is big enough to be worth
    # walking, so the normal path stays a single array lookup.
    if {[array size last_action_at] > 256} {
        foreach k [array names last_action_at] {
            if {$now - $last_action_at($k) > 3600} {
                unset -nocomplain last_action_at($k)
            }
        }
    }
    if {[info exists last_action_at($key)] &&
        $now - $last_action_at($key) < $seconds} {
        return 0
    }
    set last_action_at($key) $now
    return 1
}

proc baseball::freeagent {name} {
    variable owner
    if {![info exists owner($name)]} { return 0 }
    return [expr {$owner($name) eq ""}]
}

proc baseball::findplayer {query} {
    variable pool
    # exact match first (case-insensitive)
    foreach n [array names pool] {
        if {[string equal -nocase $n $query]} { return $n }
    }
    # then substring match -- escape glob metacharacters in the user's
    # query so punctuation in what they typed can't be (ab)used as a
    # wildcard pattern.
    set bs "\\"
    set safe [string map [list $bs "$bs$bs" "*" "$bs*" "?" "$bs?" "\[" "$bs\[" "\]" "$bs\]"] $query]
    set hits {}
    foreach n [array names pool] {
        if {[string match -nocase "*${safe}*" $n]} { lappend hits $n }
    }
    if {[llength $hits] == 1} { return [lindex $hits 0] }
    return ""
}

proc baseball::teamexists {name} {
    variable teams
    return [info exists teams($name)]
}

# Does $nick own $team? CPU teams are stored with the owner "CPU" -- which is
# also a perfectly valid IRC nick, so a plain nick comparison let anyone who
# took the nick "CPU" draft, release, autodraft and set lineups for EVERY
# computer team. Nobody owns a CPU team.
proc baseball::isowner {team nick} {
    variable teams
    set o [lindex $teams($team) 0]
    if {$o eq "CPU"} { return 0 }
    return [string equal -nocase $o $nick]
}

# True while a regular season still has games to play or its postseason is
# under way -- the window in which team W-L records ARE the standings and
# the postseason seeding, so exhibition games must not touch them.
proc baseball::season_in_progress {} {
    variable schedule
    variable poround
    if {$poround in {semis final}} { return 1 }
    foreach g $schedule { if {[lindex $g 2] == 0} { return 1 } }
    return 0
}

# Team names are single words: every command that takes a team (draft,
# play, autodraft, ...) reads exactly one word for it, so a team created
# with a space in its name could never be referred to again. Surrounding
# quotes are dropped first (the help's own example used them).
proc baseball::teamname_ok {name} {
    return [expr {$name ne "" && ![regexp {\s} $name]}]
}

# true if hand is a bot master (global 'n') or a channel op ('o') on chan --
# used to gate commands that affect everyone's shared season/standings.
proc baseball::isadmin {hand chan} {
    if {[matchattr $hand n]} { return 1 }
    if {$chan ne "" && [matchattr $hand o|o $chan]} { return 1 }
    return 0
}

# Resolves whether !bb is switched on for a given channel: that channel's
# own on/off override if one has been set, otherwise the global default. A
# query/PM context ($chan eq "") is always treated as enabled -- the
# enable/disable scoping only ever restricts channel use, never private
# messages, since there's no "channel" there to switch off.
proc baseball::channel_enabled {chan} {
    variable enabled_default
    variable enabled_bychan
    if {$chan eq ""} { return 1 }
    set key [string tolower $chan]
    if {[info exists enabled_bychan($key)]} { return $enabled_bychan($key) }
    return $enabled_default
}

# "!bb enable"/"!bb disable" [#channel|default] -- gated the same way
# season start/reset already are (isadmin: channel op or bot master),
# since this only ever affects one channel's local game availability, not
# global bot config. With no target, applies to the channel it was typed
# in (or the default, if used outside a channel); "default"/"*" is the
# global fallback; a named #channel sets that channel specifically, usable
# from anywhere (e.g. by PM).
proc baseball::cmd_channel_toggle {chan hand on target} {
    variable enabled_default
    variable enabled_bychan
    if {![baseball::isadmin $hand $chan]} {
        putserv "PRIVMSG $chan :Only a channel op or bot master can turn baseball on/off for a channel."
        return
    }
    set onoff [expr {$on ? "on" : "off"}]
    set target [baseball::sanitize $target 64]
    if {$target eq ""} {
        set target [expr {$chan ne "" ? $chan : "default"}]
    }
    if {[string equal -nocase $target "default"] || $target eq "*"} {
        set enabled_default $on
        putlog "baseball.tcl: default active state changed to \"$onoff\""
        putserv "PRIVMSG $chan :Baseball default active state set to \"$onoff\" (used by any channel without its own override)."
    } else {
        set enabled_bychan([string tolower $target]) $on
        putlog "baseball.tcl: active state for $target changed to \"$onoff\""
        putserv "PRIVMSG $chan :Baseball active state for $target set to \"$onoff\"."
    }
    baseball::save_data
}

# "!bb active [#channel|default]" -- read-only status check, same target
# rules as cmd_channel_toggle above.
proc baseball::cmd_channel_active {chan target {nick ""}} {
    variable enabled_default
    variable enabled_bychan
    # Anyone can ask, and the answer echoes the target back into the
    # channel: throttle it, and strip control/formatting bytes from it.
    if {$nick ne "" && ![baseball::cooldown_ok "read:[string tolower $nick]" 3]} { return }
    set target [baseball::sanitize $target 64]
    if {$target eq ""} { set target $chan }
    if {$target eq "" || [string equal -nocase $target "default"] || $target eq "*"} {
        putserv "PRIVMSG $chan :Baseball default active state is currently: [expr {$enabled_default ? {on} : {off}}] (channels with no override of their own follow this)"
    } else {
        set key [string tolower $target]
        if {[info exists enabled_bychan($key)]} {
            putserv "PRIVMSG $chan :Baseball active state for $target is currently: [expr {$enabled_bychan($key) ? {on} : {off}}] (channel-specific override; default is [expr {$enabled_default ? {on} : {off}}])"
        } else {
            putserv "PRIVMSG $chan :Baseball active state for $target is currently: [expr {$enabled_default ? {on} : {off}}] (no channel-specific override set, using the default)"
        }
    }
}

proc baseball::countteamsowned {nick} {
    variable teams
    set c 0
    # Case-insensitive: IRC nicks are case-insensitive on the server side,
    # so comparing with plain "eq" could undercount (and, worse, let
    # someone dodge maxteamsperowner) if they've reconnected or been
    # tab-completed with different letter casing than when a team was
    # created.
    foreach t [array names teams] {
        if {[string equal -nocase [lindex $teams($t) 0] $nick]} { incr c }
    }
    return $c
}

proc baseball::ensurestats {name} {
    variable stats
    if {![info exists stats($name)]} {
        # ab h 2b 3b hr rbi bb so_bat ip er k_pit w l sv
        set stats($name) {0 0 0 0 0 0 0 0 0 0 0 0 0 0}
    }
}

proc baseball::statget {name field} {
    variable stats
    baseball::ensurestats $name
    set order {ab h 2b 3b hr rbi bb so_bat ip er k_pit w l sv}
    set idx [lsearch -exact $order $field]
    return [lindex $stats($name) $idx]
}

proc baseball::statadd {name field amt} {
    variable stats
    baseball::ensurestats $name
    set order {ab h 2b 3b hr rbi bb so_bat ip er k_pit w l sv}
    set idx [lsearch -exact $order $field]
    set cur [lindex $stats($name) $idx]
    set stats($name) [lreplace $stats($name) $idx $idx [expr {$cur + $amt}]]
}

proc baseball::avg {name} {
    set ab [baseball::statget $name ab]
    set h  [baseball::statget $name h]
    if {$ab == 0} { return ".000" }
    set a [expr {double($h)/double($ab)}]
    return [format ".%03d" [expr {round($a*1000)}]]
}

proc baseball::era {name} {
    set ip [baseball::statget $name ip]
    set er [baseball::statget $name er]
    if {$ip == 0} { return "0.00" }
    return [format "%.2f" [expr {(double($er)*9.0)/double($ip)}]]
}

# ============================================================================
#  TEAM / ROSTER MANAGEMENT
# ============================================================================

proc baseball::cmd_teamnew {nick chan name} {
    variable teams
    variable maxteamsperowner
    variable maxteams
    set name [string trim [baseball::sanitize $name 32] {"'}]
    if {$name eq ""} { putserv "PRIVMSG $chan :Usage: !bb team new <teamname>"; return }
    if {![baseball::teamname_ok $name]} { putserv "PRIVMSG $chan :Team names must be one word (e.g. \"Blue-Sox\") -- every other command reads a single word for the team."; return }
    if {[array size teams] >= $maxteams} { putserv "PRIVMSG $chan :The league is full ($maxteams teams)."; return }
    if {[string match -nocase "CPU*" $name]} { putserv "PRIVMSG $chan :Team names starting with \"CPU\" are reserved for computer-controlled teams."; return }
    if {[baseball::teamexists $name]} { putserv "PRIVMSG $chan :A team called \"$name\" already exists."; return }
    if {[baseball::countteamsowned $nick] >= $maxteamsperowner} {
        putserv "PRIVMSG $chan :You already own $maxteamsperowner teams -- that's the limit. Try !bb team list to see them."
        return
    }
    # Teams are permanent -- there is no delete-team command -- so unlike
    # draft/release this can't be undone by the same person; the cooldown
    # here exists purely to stop rapid-fire creation from flooding the
    # channel and hammering save_data, not to limit legitimate use (nobody
    # creates teams faster than this in normal play).
    if {![baseball::cooldown_ok "teamnew:[string tolower $nick]" 5]} { return }
    set teams($name)  [list $nick 0 0 0 0]
    set baseball::roster($name) {}
    putserv "PRIVMSG $chan :Team \"$name\" created and owned by $nick. Use !bb draft $name <player> to build your roster."
    baseball::save_data
}

proc baseball::cmd_teamlist {chan} {
    variable teams
    if {[array size teams] == 0} { putserv "PRIVMSG $chan :No teams have been created yet. Try !bb team new <name>."; return }
    set out {}
    foreach n [lsort [array names teams]] {
        set t $teams($n)
        set owner_ [lindex $t 0]
        set w [lindex $t 1]
        set l [lindex $t 2]
        lappend out "$n ($owner_, ${w}-${l})"
    }
    putserv "PRIVMSG $chan :Teams: [join $out {, }]"
}

proc baseball::cmd_roster {chan name {nick ""}} {
    variable roster
    if {![baseball::teamexists $name]} { baseball::reply $nick $chan "No such team \"$name\"."; return }
    set r $roster($name)
    if {[llength $r] == 0} { baseball::reply $nick $chan "$name has no players yet."; return }
    set lines [list "--- $name roster ([llength $r]/$baseball::maxroster) ---"]
    set line ""
    foreach p [lsort $r] {
        set entry "$p (\[[baseball::p_pos $p]\] [baseball::tiername [baseball::p_tier $p]])"
        if {[string length "$line $entry"] > 380} {
            lappend lines $line
            set line $entry
        } else {
            if {$line eq ""} { set line $entry } else { append line ", $entry" }
        }
    }
    if {$line ne ""} { lappend lines $line }
    baseball::send_ratelimited $nick $chan $lines
}

proc baseball::cmd_draft {nick chan team player} {
    variable roster
    variable owner
    variable teams
    if {![baseball::teamexists $team]} { putserv "PRIVMSG $chan :No such team \"$team\"."; return }
    if {![baseball::isowner $team $nick]} { putserv "PRIVMSG $chan :Only $team's owner ([lindex $teams($team) 0]) can draft for it."; return }
    if {[llength $roster($team)] >= $baseball::maxroster} { putserv "PRIVMSG $chan :$team's roster is full ($baseball::maxroster players)."; return }
    set real [baseball::findplayer $player]
    if {$real eq ""} { putserv "PRIVMSG $chan :No free agent matches \"$player\". Try !bb players."; return }
    if {![baseball::freeagent $real]} { putserv "PRIVMSG $chan :$real is already on $owner($real)."; return }
    # Every other action that mutates roster state and triggers a save_data
    # disk write (team new, autodraft, play/playcpu, season/postseason
    # next) already has a per-nick cooldown; draft/release were missed, so
    # a channel member could otherwise draft/release in a tight loop and
    # force a full disk write on every single call.
    if {![baseball::cooldown_ok "roster:[string tolower $nick]" 5]} { return }
    lappend roster($team) $real
    set owner($real) $team
    putserv "PRIVMSG $chan :$team drafts $real ([baseball::p_pos $real], [baseball::tiername [baseball::p_tier $real]])!"
    baseball::save_data
}

proc baseball::cmd_release {nick chan team player} {
    variable roster
    variable owner
    variable teams
    variable lineup
    variable starter
    if {![baseball::teamexists $team]} { putserv "PRIVMSG $chan :No such team \"$team\"."; return }
    if {![baseball::isowner $team $nick]} { putserv "PRIVMSG $chan :Only $team's owner can release players."; return }
    set real [baseball::findplayer $player]
    if {$real eq "" || [lsearch -exact $roster($team) $real] < 0} {
        putserv "PRIVMSG $chan :$player is not on $team's roster."; return
    }
    # Same reasoning as cmd_draft's cooldown just above it.
    if {![baseball::cooldown_ok "roster:[string tolower $nick]" 5]} { return }
    set roster($team) [lsearch -all -inline -not -exact $roster($team) $real]
    set owner($real) ""
    if {[info exists lineup($team)]} {
        set newlu {}
        foreach pair $lineup($team) {
            if {[lindex $pair 1] ne $real} { lappend newlu $pair }
        }
        set lineup($team) $newlu
    }
    # If the released player was this team's starting pitcher, drop the
    # reference too. Without this, starter($team) kept pointing at a player
    # no longer on the roster (and free to be drafted onto another team),
    # so teamready still reported the team ready and play_game/half_inning
    # would happily use that departed (possibly now-someone-else's) player
    # as the active pitcher in every subsequent game.
    if {[info exists starter($team)] && $starter($team) eq $real} {
        set starter($team) ""
    }
    putserv "PRIVMSG $chan :$real released from $team, back to free agency."
    baseball::save_data
}

# auto-draft: fills every empty roster slot on a team (one per fielding
# position C/1B/2B/3B/SS/LF/CF/RF/DH, plus SP and RP) with the best
# available free agent, optionally restricted to one player tier. Unlike
# cpu_new (which "borrows" players without marking them owned), this is a
# real draft -- picks are removed from the free-agent pool exactly like
# !bb draft, since the roster belongs to a human owner. Existing players at
# a position are left alone; this only fills gaps, so re-running it after a
# release just backfills whatever's missing. Respects maxroster same as a
# manual draft.
proc baseball::cmd_autodraft {nick chan team {tier all}} {
    variable roster
    variable owner
    variable teams
    variable maxroster
    if {![baseball::teamexists $team]} { putserv "PRIVMSG $chan :No such team \"$team\"."; return }
    if {![baseball::isowner $team $nick]} { putserv "PRIVMSG $chan :Only $team's owner ([lindex $teams($team) 0]) can auto-draft for it."; return }
    set tier [string tolower $tier]
    if {[lsearch -exact {hof old star reg all} $tier] < 0} { set tier all }
    if {![baseball::cooldown_ok "autodraft:[string tolower $nick]" 5]} { return }

    set have {}
    foreach p $roster($team) { lappend have [baseball::p_pos $p] }

    set added {}
    foreach pos {C 1B 2B 3B SS LF CF RF DH SP RP} {
        if {[llength $roster($team)] >= $maxroster} { break }
        if {[lsearch -exact $have $pos] >= 0} { continue }
        set statkind [expr {($pos eq "SP" || $pos eq "RP") ? "pit" : "bat"}]
        set pick [baseball::cpu_pick [baseball::freeagents_at $pos $tier] elite $statkind]
        if {$pick eq ""} { continue }
        lappend roster($team) $pick
        set owner($pick) $team
        lappend added $pick
        lappend have $pos
    }

    set tierlabel [expr {$tier eq "all" ? "" : " ([baseball::tiername $tier]s only)"}]
    if {[llength $added] == 0} {
        putserv "PRIVMSG $chan :$team has no empty positions to fill, or no free agents are left$tierlabel."
        return
    }
    baseball::cmd_lineup $chan $team 1 "" 0
    putserv "PRIVMSG $chan :$team auto-drafted$tierlabel: [join $added {, }]"
    if {[baseball::teamready $team]} {
        putserv "PRIVMSG $chan :$team's lineup is set and ready to play."
    } else {
        putserv "PRIVMSG $chan :Roster still incomplete -- run !bb autodraft $team again or draft manually to fill remaining gaps."
    }
    baseball::save_data
}

# auto-build a lineup: best available player at each of the 9 field
# positions (by bat+pow), plus the highest-rated SP as the starter.
# nick is only checked for ownership when non-empty (internal auto-calls,
# e.g. from teamready, pass "" to skip the check). dosave lets an internal
# caller that's about to call save_data itself right afterward (autodraft,
# cpu_new) skip the redundant disk write this would otherwise also do --
# see teamready below for why this exists at all.
proc baseball::cmd_lineup {chan team {quiet 0} {nick ""} {dosave 1}} {
    variable roster
    variable lineup
    variable starter
    variable teams
    if {![baseball::teamexists $team]} {
        if {!$quiet} { putserv "PRIVMSG $chan :No such team \"$team\"." }
        return
    }
    if {$nick ne "" && ![baseball::isowner $team $nick]} {
        if {!$quiet} { putserv "PRIVMSG $chan :Only $team's owner can set its lineup." }
        return
    }
    # Direct human calls ("!bb lineup <team>") trigger a save_data disk
    # write and, when not quiet, a couple of channel lines -- same
    # cooldown reasoning as draft/release/teamnew above. Internal callers
    # (autodraft, cpu_new, teamready) pass nick "" and are never throttled.
    if {$nick ne "" && ![baseball::cooldown_ok "lineup:[string tolower $nick]" 5]} { return }

    set positions {C 1B 2B 3B SS LF CF RF DH}
    set used {}
    set lu {}
    foreach pos $positions {
        set best ""
        set bestscore -1
        foreach p $roster($team) {
            if {[baseball::p_pos $p] ne $pos} { continue }
            if {[lsearch -exact $used $p] >= 0} { continue }
            set score [expr {[baseball::p_bat $p] + [baseball::p_pow $p]}]
            if {$score > $bestscore} { set bestscore $score; set best $p }
        }
        if {$best ne ""} {
            lappend lu [list $pos $best]
            lappend used $best
        }
    }
    set lineup($team) $lu

    set beststart ""
    set bestscore -1
    foreach p $roster($team) {
        if {[baseball::p_pos $p] ne "SP"} { continue }
        if {[baseball::p_pit $p] > $bestscore} { set bestscore [baseball::p_pit $p]; set beststart $p }
    }
    set starter($team) $beststart

    if {!$quiet} {
        if {[llength $lu] < 9 || $beststart eq ""} {
            putserv "PRIVMSG $chan :$team's lineup is INCOMPLETE ([llength $lu]/9 fielders, starter: [expr {$beststart eq {} ? {none} : $beststart}]). Draft more players to fill it out."
        } else {
            putserv "PRIVMSG $chan :$team lineup set. Starter: $beststart."
        }
        set out {}
        foreach pair $lu { lappend out "[lindex $pair 0]:[lindex $pair 1]" }
        putserv "PRIVMSG $chan :[join $out {  }]"
    }
    if {$dosave} { baseball::save_data }
}

# Just a readiness CHECK -- callers (season start's per-team loop, chiefly)
# expect this to be side-effect-free other than filling in a missing
# lineup/starter in memory. It used to also force an immediate save_data
# disk write via cmd_lineup every time it auto-filled a team that had no
# lineup entry yet -- harmless correctness-wise, but a query function
# quietly writing to disk (repeatedly, once per not-yet-ready team, on
# every "!bb season start") was a surprising side effect and unnecessary
# I/O; the in-memory lineup/starter it fills in is what every other caller
# in this file actually reads, and it'll reach disk via the next real
# mutation or the autosave timer regardless.
proc baseball::teamready {team} {
    variable lineup
    variable starter
    if {![info exists lineup($team)]} { baseball::cmd_lineup "" $team 1 "" 0 }
    # 2026-12 fix: "!bb play <name> <name>" with a team that does not exist
    # left lineup($team) unset and the next line crashed the command.
    if {![info exists lineup($team)]} { return 0 }
    if {[llength $lineup($team)] < 9} { return 0 }
    if {![info exists starter($team)] || $starter($team) eq ""} { return 0 }
    return 1
}

# ============================================================================
#  GAME SIMULATION ENGINE
# ============================================================================

# result of one at-bat: K, BB, OUT, 1B, 2B, 3B, HR
proc baseball::at_bat {batter pitcher} {
    set contact [baseball::p_bat $batter]
    set power   [baseball::p_pow $batter]
    set pit     [baseball::p_pit $pitcher]

    set kchance [baseball::clamp [expr {18 + ($pit - $contact)/4}] 3 45]
    set roll [baseball::rrange 1 100]
    if {$roll <= $kchance} { return "K" }

    set bbchance [baseball::clamp [expr {7 + ($contact - $pit)/10}] 1 20]
    set roll2 [baseball::rrange 1 100]
    if {$roll2 <= $bbchance} { return "BB" }

    set hitchance [baseball::clamp [expr {28 + ($contact - $pit)/3}] 10 65]
    set roll3 [baseball::rrange 1 100]
    if {$roll3 > $hitchance} { return "OUT" }

    set hrc [baseball::clamp [expr {2 + $power/12}]  1 35]
    set tbc [baseball::clamp [expr {3 + $power/20}]  1 25]
    set dbc [baseball::clamp [expr {12 + $power/8}] 5 40]
    set roll4 [baseball::rrange 1 100]
    if {$roll4 <= $hrc} { return "HR" }
    if {$roll4 <= $hrc+$tbc} { return "3B" }
    if {$roll4 <= $hrc+$tbc+$dbc} { return "2B" }
    return "1B"
}

# advance baserunners for a hit/walk. bases is a list {b1 b2 b3} (name or {}).
# returns {newbases runsscored}. Extra-base advancement on a single/double
# is decided by the ADVANCING RUNNER's own speed rating, not the batter's.
proc baseball::advance {bases hittype batter} {
    set b1 [lindex $bases 0]
    set b2 [lindex $bases 1]
    set b3 [lindex $bases 2]
    set runs 0

    switch -- $hittype {
        BB {
            if {$b1 eq ""} {
                set b1 $batter
            } elseif {$b2 eq ""} {
                set b2 $b1; set b1 $batter
            } elseif {$b3 eq ""} {
                set b3 $b2; set b2 $b1; set b1 $batter
            } else {
                incr runs; set b3 $b2; set b2 $b1; set b1 $batter
            }
        }
        1B {
            if {$b3 ne ""} { incr runs }
            set newb3 $b2
            if {$b2 ne ""} {
                # runner from 2nd tries to score on a single; better speed = better odds
                set spd [baseball::p_spd $b2]
                if {[baseball::rrange 1 100] <= $spd} { incr runs; set newb3 "" }
            }
            set b3 $newb3
            set b2 $b1
            set b1 $batter
        }
        2B {
            if {$b3 ne ""} { incr runs }
            if {$b2 ne ""} { incr runs }
            set newb3 $b1
            if {$b1 ne ""} {
                # runner from 1st tries for home on a double -- tougher than 2nd->home
                set spd [expr {[baseball::p_spd $b1] - 20}]
                if {[baseball::rrange 1 100] <= $spd} { incr runs; set newb3 "" }
            }
            set b3 $newb3
            set b2 $batter
            set b1 ""
        }
        3B {
            if {$b1 ne ""} { incr runs }
            if {$b2 ne ""} { incr runs }
            if {$b3 ne ""} { incr runs }
            set b1 ""; set b2 ""
            set b3 $batter
        }
        HR {
            if {$b1 ne ""} { incr runs }
            if {$b2 ne ""} { incr runs }
            if {$b3 ne ""} { incr runs }
            incr runs
            set b1 ""; set b2 ""; set b3 ""
        }
    }
    return [list [list $b1 $b2 $b3] $runs]
}

# simulate a half-inning. returns {runs hits box(list of {batter event})}
proc baseball::half_inning {battingteam pitchingteam boxVar} {
    upvar $boxVar box
    variable lineup
    variable starter

    set order $lineup($battingteam)
    set pitcher $starter($pitchingteam)
    set outs 0
    set runs 0
    set hits 0
    set bases {{} {} {}}
    set idx [expr {[baseball::next_idx $battingteam]}]
    set n [llength $order]

    while {$outs < 3} {
        set pair [lindex $order [expr {$idx % $n}]]
        set batter [lindex $pair 1]
        incr idx

        set result [baseball::at_bat $batter $pitcher]
        switch -- $result {
            K {
                incr outs
                baseball::statadd $batter so_bat 1
                baseball::statadd $batter ab 1
                baseball::statadd $pitcher k_pit 1
                baseball::statadd $pitcher ip [expr {1.0/3.0}]
            }
            OUT {
                incr outs
                baseball::statadd $batter ab 1
                baseball::statadd $pitcher ip [expr {1.0/3.0}]
            }
            BB {
                set r [baseball::advance $bases BB $batter]
                set bases [lindex $r 0]
                set scored [lindex $r 1]
                incr runs $scored
                baseball::statadd $batter bb 1
                if {$scored > 0} {
                    lappend box "$batter draws a bases-loaded walk, $scored in!"
                }
            }
            default {
                # hit: 1B 2B 3B HR -- only scoring plays are logged to box,
                # so play_game can surface the highlights without flooding
                # the channel with every single at-bat.
                set r [baseball::advance $bases $result $batter]
                set bases [lindex $r 0]
                set scored [lindex $r 1]
                incr runs $scored
                incr hits
                baseball::statadd $batter ab 1
                baseball::statadd $batter h 1
                if {$result eq "2B"} { baseball::statadd $batter 2b 1 }
                if {$result eq "3B"} { baseball::statadd $batter 3b 1 }
                # No "incr scored" for a home run: advance's HR branch already
                # counts the batter crossing the plate (it scores each occupied
                # base AND the batter), and that same value is what feeds the
                # real inning total on the incr runs above. Adding one more
                # here credited every home run with one phantom RBI -- a solo
                # shot logged 2 RBI -- and made the box score announce
                # "(2 runs score)" for a run that scored once.
                if {$result eq "HR"} { baseball::statadd $batter hr 1 }
                baseball::statadd $batter rbi $scored
                if {$result eq "HR"} {
                    set rtxt [expr {$scored == 1 ? "run" : "runs"}]
                    lappend box "$batter homers! ($scored $rtxt score)"
                } elseif {$scored > 0} {
                    lappend box "$batter hits [baseball::hitverb $result], $scored scores."
                }
            }
        }
    }
    baseball::set_next_idx $battingteam [expr {$idx % $n}]
    baseball::statadd $pitcher er $runs
    return [list $runs $hits]
}

proc baseball::hitverb {result} {
    switch -- $result {
        1B { return "a single" }
        2B { return "a double" }
        3B { return "a triple" }
        default { return "a hit" }
    }
}

# lineup batting-order cursor per team, kept in a plain global array
array set baseball::cursor {}
proc baseball::next_idx {team} {
    if {![info exists baseball::cursor($team)]} { set baseball::cursor($team) 0 }
    return $baseball::cursor($team)
}
proc baseball::set_next_idx {team v} {
    set baseball::cursor($team) $v
}

# plays a full 9-inning (or extra-inning) game. Returns {homeruns awayruns}
# kind: "exhibition" (default -- !bb play / playcpu), "season" or "post".
# Only regular-season games, and exhibitions played while no season is in
# progress, change team W-L/RF/RA: those records ARE the standings and the
# postseason seeding, and exhibitions used to count toward them, so anyone
# could rig the standings mid-season with !bb play. Postseason games leave
# them alone too, so the Championship Series' home field is decided by the
# regular season, as the postseason header promises.
proc baseball::play_game {chan home away {quiet 0} {nick ""} {kind exhibition}} {
    variable teams
    variable starter

    # Same team on both sides shares one batting-order cursor and one set
    # of stats, and the W-L update below wrote the team twice (it came out
    # with a loss).
    if {[string equal -nocase $home $away]} { putserv "PRIVMSG $chan :A team can't play itself."; return "" }

    # A full game floods the channel with a putserv line per scoring play
    # plus a line per half-inning (more in extra innings, up to 30), and
    # ends with a save_data disk write. Every caller funnels through here
    # (!bb play, !bb playcpu, season/postseason "next"), so this is the one
    # place to floor how often any single person can fire one off; nothing
    # did before. $nick is "" for callers that don't have an individual
    # requester to key on (there are none left, but keeping it optional
    # means this never hard-fails a future internal/quiet caller).
    if {$nick ne "" && ![baseball::cooldown_ok "playgame:[string tolower $nick]" 5]} { return "" }

    if {![baseball::teamready $home]} { putserv "PRIVMSG $chan :$home isn't ready to play (incomplete lineup)."; return "" }
    if {![baseball::teamready $away]} { putserv "PRIVMSG $chan :$away isn't ready to play (incomplete lineup)."; return "" }

    set baseball::cursor($home) 0
    set baseball::cursor($away) 0

    set homescore 0
    set awayscore 0
    set inning 1
    set linescoreH {}
    set linescoreA {}

    if {!$quiet} { putserv "PRIVMSG $chan :\002PLAY BALL!\002 $away @ $home -- 9 innings." }

    while {1} {
        set boxA {}
        set r [baseball::half_inning $away $home boxA]
        set runsA [lindex $r 0]
        incr awayscore $runsA
        lappend linescoreA $runsA
        if {!$quiet} {
            foreach line $boxA { putserv "PRIVMSG $chan :  > $line" }
            putserv "PRIVMSG $chan :Top $inning: $away score $runsA (total $awayscore)."
        }

        if {$inning >= 9 && $homescore > $awayscore} { break }

        set boxH {}
        set r [baseball::half_inning $home $away boxH]
        set runsH [lindex $r 0]
        incr homescore $runsH
        lappend linescoreH $runsH
        if {!$quiet} {
            foreach line $boxH { putserv "PRIVMSG $chan :  > $line" }
            putserv "PRIVMSG $chan :Bot $inning: $home score $runsH (total $homescore)."
        }

        if {$inning >= 9 && $homescore != $awayscore} { break }
        incr inning
        if {$inning > 30} { break }
    }

    if {!$quiet} {
        putserv "PRIVMSG $chan :Line -- $away: [join $linescoreA { }]  |  $home: [join $linescoreH { }]"
        if {$homescore > $awayscore} {
            putserv "PRIVMSG $chan :\002FINAL:\002 $home $homescore, $away $awayscore -- $home wins!"
        } elseif {$awayscore > $homescore} {
            putserv "PRIVMSG $chan :\002FINAL:\002 $away $awayscore, $home $homescore -- $away wins!"
        } else {
            putserv "PRIVMSG $chan :\002FINAL:\002 $home $homescore, $away $awayscore -- tie game."
        }
    }

    # credit the win/loss to each team's starting pitcher
    if {$homescore > $awayscore} {
        baseball::statadd $starter($home) w 1
        baseball::statadd $starter($away) l 1
    } elseif {$awayscore > $homescore} {
        baseball::statadd $starter($away) w 1
        baseball::statadd $starter($home) l 1
    }

    # update W/L if these are real registered teams (see $kind above)
    set record [expr {$kind eq "season" || ($kind eq "exhibition" && ![baseball::season_in_progress])}]
    if {$record && [info exists teams($home)] && [info exists teams($away)]} {
        set th $teams($home)
        set ta $teams($away)
        set hw [lindex $th 1]; set hl [lindex $th 2]
        set hrf [lindex $th 3]; set hra [lindex $th 4]
        set aw [lindex $ta 1]; set al [lindex $ta 2]
        set arf [lindex $ta 3]; set ara [lindex $ta 4]
        incr hrf $homescore; incr hra $awayscore
        incr arf $awayscore; incr ara $homescore
        if {$homescore > $awayscore} { incr hw; incr al } elseif {$awayscore > $homescore} { incr aw; incr hl }
        set teams($home) [list [lindex $th 0] $hw $hl $hrf $hra]
        set teams($away) [list [lindex $ta 0] $aw $al $arf $ara]
    }
    baseball::save_data
    return [list $homescore $awayscore]
}

# ============================================================================
#  SEASON MANAGEMENT
# ============================================================================

# builds a round-robin schedule (circle method), each pair of teams
# plays each other twice (home & away). Gated to bot masters / channel ops
# since it wipes everyone's standings and stats.
proc baseball::cmd_season_start {chan hand} {
    variable teams
    variable schedule
    variable poround
    variable poseries

    if {![baseball::isadmin $hand $chan]} {
        putserv "PRIVMSG $chan :Only a channel op or bot master can start a new season (it resets everyone's stats)."
        return
    }

    set ready {}
    foreach t [array names teams] {
        if {[baseball::teamready $t]} { lappend ready $t }
    }
    if {[llength $ready] < 2} {
        putserv "PRIVMSG $chan :Need at least 2 teams with complete lineups to start a season (have [llength $ready])."
        return
    }
    set ready [lsort $ready]
    set sched {}
    set n [llength $ready]
    for {set i 0} {$i < $n} {incr i} {
        for {set j 0} {$j < $n} {incr j} {
            if {$i == $j} { continue }
            lappend sched [list [lindex $ready $i] [lindex $ready $j] 0 0 0]
        }
    }
    # shuffle for variety
    set shuffled {}
    set pool $sched
    while {[llength $pool] > 0} {
        set k [baseball::rrange 0 [expr {[llength $pool]-1}]]
        lappend shuffled [lindex $pool $k]
        set pool [lreplace $pool $k $k]
    }
    set schedule $shuffled
    set poround ""
    set poseries {}

    # reset standings & stats for a clean season
    foreach t [array names teams] {
        set o [lindex $teams($t) 0]
        set teams($t) [list $o 0 0 0 0]
    }
    # 2026-12 fix: absolute name. After "array unset" deletes the variable,
    # the relative "baseball::stats" can no longer be resolved, so
    # "array set" threw "parent namespace doesn't exist": the season
    # start/reset stopped half-way (teams reset, nothing announced or
    # saved) and every later stats write crashed until a restart.
    array unset ::baseball::stats
    array set ::baseball::stats {}

    putserv "PRIVMSG $chan :Season started with [llength $ready] teams: [join $ready {, }]. Total games scheduled: [llength $schedule]. Use !bb season next to play."
    baseball::save_data
}

proc baseball::cmd_season_sched {chan {count 5}} {
    variable schedule
    # Bug fix: the documented "!bb season sched [n]" argument was never
    # actually wired up in dispatch, so this always showed the default of
    # 5 regardless of what was typed -- now it is, which means user input
    # reaches $count directly and needs validating: a non-numeric value
    # would otherwise throw inside the loop below (uncaught Tcl error), and
    # an unclamped huge value would flood the channel with the entire
    # remaining schedule (hundreds of games on a large season) in one shot.
    if {![string is integer -strict $count] || $count < 1} { set count 5 }
    if {$count > 25} { set count 25 }
    if {[llength $schedule] == 0} { putserv "PRIVMSG $chan :No season is scheduled. Use !bb season start."; return }
    set shown 0
    set out {}
    foreach g $schedule {
        if {[lindex $g 2] == 1} { continue }
        lappend out "[lindex $g 1] @ [lindex $g 0]"
        incr shown
        if {$shown >= $count} { break }
    }
    if {[llength $out] == 0} {
        putserv "PRIVMSG $chan :The full season schedule has been completed!"
    } else {
        putserv "PRIVMSG $chan :Next up: [join $out {  |  }]"
    }
}

proc baseball::cmd_season_next {chan {nick ""}} {
    variable schedule
    if {[llength $schedule] == 0} { putserv "PRIVMSG $chan :No season is scheduled. Use !bb season start."; return }
    set idx -1
    set i 0
    foreach g $schedule {
        if {[lindex $g 2] == 0} { set idx $i; break }
        incr i
    }
    if {$idx < 0} { putserv "PRIVMSG $chan :The season is complete! Check !bb season standings."; return }
    set g [lindex $schedule $idx]
    set home [lindex $g 0]
    set away [lindex $g 1]
    set res [baseball::play_game $chan $home $away 0 $nick season]
    if {$res eq ""} { return }
    set schedule [lreplace $schedule $idx $idx [list $home $away 1 [lindex $res 0] [lindex $res 1]]]
    baseball::save_data
}

# returns a list of {team wins losses pct rf ra diff} rows, ranked best-first
# (win pct, then run differential as the tiebreaker) -- shared by the
# standings display and by postseason seeding.
proc baseball::standings_rows {} {
    variable teams
    set rows {}
    foreach t [array names teams] {
        set w [lindex $teams($t) 1]
        set l [lindex $teams($t) 2]
        set rf [lindex $teams($t) 3]
        set ra [lindex $teams($t) 4]
        set tot [expr {$w + $l}]
        set pct [expr {$tot > 0 ? double($w)/double($tot) : 0.0}]
        lappend rows [list $t $w $l $pct $rf $ra [expr {$rf - $ra}]]
    }
    set rows [lsort -integer -decreasing -index 6 $rows]
    set rows [lsort -real -decreasing -index 3 $rows]
    return $rows
}

proc baseball::cmd_season_standings {chan} {
    variable teams
    if {[array size teams] == 0} { putserv "PRIVMSG $chan :No teams yet."; return }
    set rows [baseball::standings_rows]
    putserv "PRIVMSG $chan :--- Standings ---"
    foreach r $rows {
        putserv "PRIVMSG $chan :[format {%-16s %2d-%-2d  pct=%.3f  RF=%d RA=%d} [lindex $r 0] [lindex $r 1] [lindex $r 2] [lindex $r 3] [lindex $r 4] [lindex $r 5]]"
    }
}

proc baseball::cmd_season_reset {chan hand} {
    variable schedule
    variable teams
    variable poround
    variable poseries
    if {![baseball::isadmin $hand $chan]} {
        putserv "PRIVMSG $chan :Only a channel op or bot master can reset the season."
        return
    }
    set schedule {}
    set poround ""
    set poseries {}
    foreach t [array names teams] {
        set o [lindex $teams($t) 0]
        set teams($t) [list $o 0 0 0 0]
    }
    # 2026-12 fix: absolute name. After "array unset" deletes the variable,
    # the relative "baseball::stats" can no longer be resolved, so
    # "array set" threw "parent namespace doesn't exist": the season
    # start/reset stopped half-way (teams reset, nothing announced or
    # saved) and every later stats write crashed until a restart.
    array unset ::baseball::stats
    array set ::baseball::stats {}
    putserv "PRIVMSG $chan :Season and postseason reset. Standings and stats cleared."
    baseball::save_data
}

# ============================================================================
#  POSTSEASON / CHAMPIONSHIP SERIES
# ============================================================================
#
#  Once the regular-season schedule is fully played, the top 4 teams by
#  record (ties broken by run differential) make the postseason:
#
#    Semifinal 1: #1 seed vs #4 seed  (best-of-5)
#    Semifinal 2: #2 seed vs #3 seed  (best-of-5)
#    Championship Series: semifinal winners  (best-of-7)
#
#  Higher seed always gets home-field advantage. Game-by-game home/away
#  follows a standard best-of-series travel pattern: 2-2-1 for a best-of-5,
#  2-3-2 for a best-of-7 (so the traveling team never has to fly twice
#  in a row for no reason).

# home/away pattern for each game of a series, from the perspective of
# "seriesA" (the home-field-advantage team). H = seriesA hosts, A = seriesB hosts.
proc baseball::po_pattern {bestof} {
    if {$bestof == 5} { return {H H A A H} }
    return {H H A A A H H}
}

proc baseball::po_needed {bestof} {
    return [expr {($bestof / 2) + 1}]
}

# builds one series record: {label teamA teamB winsA winsB bestof done winner}
proc baseball::po_mkseries {label teamA teamB bestof} {
    return [list $label $teamA $teamB 0 0 $bestof 0 ""]
}

proc baseball::po_label {s}   { lindex $s 0 }
proc baseball::po_teamA {s}   { lindex $s 1 }
proc baseball::po_teamB {s}   { lindex $s 2 }
proc baseball::po_winsA {s}   { lindex $s 3 }
proc baseball::po_winsB {s}   { lindex $s 4 }
proc baseball::po_bestof {s}  { lindex $s 5 }
proc baseball::po_done {s}    { lindex $s 6 }
proc baseball::po_winner {s}  { lindex $s 7 }

proc baseball::po_gamesplayed {s} {
    return [expr {[baseball::po_winsA $s] + [baseball::po_winsB $s]}]
}

proc baseball::po_describe {s} {
    set a [baseball::po_teamA $s]
    set b [baseball::po_teamB $s]
    set wa [baseball::po_winsA $s]
    set wb [baseball::po_winsB $s]
    set bo [baseball::po_bestof $s]
    set txt "[baseball::po_label $s]: $a ($wa) vs $b ($wb) -- best-of-$bo"
    if {[baseball::po_done $s]} {
        append txt "  -- [baseball::po_winner $s] WIN THE SERIES!"
    }
    return $txt
}

proc baseball::cmd_postseason_start {chan hand} {
    variable schedule
    variable poround
    variable poseries

    if {![baseball::isadmin $hand $chan]} {
        putserv "PRIVMSG $chan :Only a channel op or bot master can start the postseason."
        return
    }
    if {[llength $schedule] == 0} {
        putserv "PRIVMSG $chan :No season has been played yet. Run !bb season start first."
        return
    }
    foreach g $schedule {
        if {[lindex $g 2] == 0} {
            putserv "PRIVMSG $chan :The regular season isn't finished yet -- keep running !bb season next."
            return
        }
    }
    if {$poround ne "" && $poround ne "done"} {
        putserv "PRIVMSG $chan :The postseason is already in progress. Use !bb postseason bracket to see it, or !bb postseason reset to scrap it."
        return
    }

    set rows [baseball::standings_rows]
    if {[llength $rows] < 4} {
        putserv "PRIVMSG $chan :Need at least 4 teams with a completed season to make the postseason (have [llength $rows])."
        return
    }
    set seeds {}
    for {set i 0} {$i < 4} {incr i} { lappend seeds [lindex [lindex $rows $i] 0] }

    set s1 [baseball::po_mkseries "Semifinal 1" [lindex $seeds 0] [lindex $seeds 3] 5]
    set s2 [baseball::po_mkseries "Semifinal 2" [lindex $seeds 1] [lindex $seeds 2] 5]
    set poseries [list $s1 $s2]
    set poround "semis"

    putserv "PRIVMSG $chan :\002THE POSTSEASON IS SET!\002 Seeds: 1)[lindex $seeds 0] 2)[lindex $seeds 1] 3)[lindex $seeds 2] 4)[lindex $seeds 3]"
    putserv "PRIVMSG $chan :[baseball::po_describe $s1]"
    putserv "PRIVMSG $chan :[baseball::po_describe $s2]"
    putserv "PRIVMSG $chan :Use !bb postseason next to play the next game."
    baseball::save_data
}

# plays the next unplayed game across all active (not-yet-decided) series
# in the current round. Advances semis -> Championship Series -> done automatically.
proc baseball::cmd_postseason_next {chan {nick ""}} {
    variable poround
    variable poseries

    if {$poround eq "" } { putserv "PRIVMSG $chan :No postseason in progress. Use !bb postseason start once the regular season is complete."; return }
    if {$poround eq "done"} { putserv "PRIVMSG $chan :The postseason is over! Check !bb postseason bracket for the champion."; return }
    # Checked here, before anything is printed, rather than leaving it to
    # play_game's own gate: this proc prints a "Game N:" header line before
    # calling play_game, and a throttled call returning "" partway through
    # would otherwise leave that header dangling with no game to follow it.
    if {$nick ne "" && ![baseball::cooldown_ok "playgame:[string tolower $nick]" 5]} { return }

    set idx -1
    set i 0
    foreach s $poseries {
        if {![baseball::po_done $s]} { set idx $i; break }
        incr i
    }
    if {$idx < 0} {
        putserv "PRIVMSG $chan :Every series this round is decided -- use !bb postseason next again to advance."
    } else {
        set s [lindex $poseries $idx]
        set teamA [baseball::po_teamA $s]
        set teamB [baseball::po_teamB $s]
        set bestof [baseball::po_bestof $s]
        set pattern [baseball::po_pattern $bestof]
        set gamenum [expr {[baseball::po_gamesplayed $s] + 1}]
        set slot [lindex $pattern [expr {$gamenum - 1}]]
        if {$slot eq "H"} { set home $teamA; set away $teamB } else { set home $teamB; set away $teamA }

        putserv "PRIVMSG $chan :\002[baseball::po_label $s], Game $gamenum:\002 $away @ $home"
        set res [baseball::play_game $chan $home $away 0 "" post]
        if {$res eq ""} { return }
        set hs [lindex $res 0]
        set as [lindex $res 1]
        if {$hs == $as} {
            putserv "PRIVMSG $chan :Postseason games can't end in a tie -- re-run !bb postseason next to replay this game."
            return
        }
        set winner [expr {$hs > $as ? $home : $away}]

        set winsA [baseball::po_winsA $s]
        set winsB [baseball::po_winsB $s]
        if {$winner eq $teamA} { incr winsA } else { incr winsB }

        set needed [baseball::po_needed $bestof]
        set done 0
        set svwinner ""
        if {$winsA >= $needed} { set done 1; set svwinner $teamA }
        if {$winsB >= $needed} { set done 1; set svwinner $teamB }

        set s [list [baseball::po_label $s] $teamA $teamB $winsA $winsB $bestof $done $svwinner]
        set poseries [lreplace $poseries $idx $idx $s]

        putserv "PRIVMSG $chan :[baseball::po_describe $s]"
    }

    # advance rounds once every series in the current round is done
    set alldone 1
    foreach s $poseries { if {![baseball::po_done $s]} { set alldone 0 } }

    if {$alldone && $poround eq "semis"} {
        set s1 [lindex $poseries 0]
        set s2 [lindex $poseries 1]
        set w1 [baseball::po_winner $s1]
        set w2 [baseball::po_winner $s2]
        set rows [baseball::standings_rows]
        set order {}
        foreach r $rows { lappend order [lindex $r 0] }
        set i1 [lsearch -exact $order $w1]
        set i2 [lsearch -exact $order $w2]
        if {$i1 < 0} { set i1 999 }
        if {$i2 < 0} { set i2 999 }
        if {$i1 <= $i2} {
            set finals [baseball::po_mkseries "Championship Series" $w1 $w2 7]
        } else {
            set finals [baseball::po_mkseries "Championship Series" $w2 $w1 7]
        }
        set poseries [list $finals]
        set poround "final"
        putserv "PRIVMSG $chan :\002THE CHAMPIONSHIP SERIES IS SET!\002 [baseball::po_teamA $finals] vs [baseball::po_teamB $finals] -- best-of-7. Use !bb postseason next to play ball."
    } elseif {$alldone && $poround eq "final"} {
        set finals [lindex $poseries 0]
        set champ [baseball::po_winner $finals]
        set poround "done"
        putserv "PRIVMSG $chan :\002$champ ARE YOUR CHAMPIONS!\002 ([baseball::po_winsA $finals]-[baseball::po_winsB $finals] over [expr {$champ eq [baseball::po_teamA $finals] ? [baseball::po_teamB $finals] : [baseball::po_teamA $finals]}])"
    }
    baseball::save_data
}

proc baseball::cmd_postseason_bracket {chan} {
    variable poround
    variable poseries
    if {$poround eq ""} { putserv "PRIVMSG $chan :No postseason yet. Finish the regular season, then !bb postseason start."; return }
    set names {semis "Semifinals" final "Championship Series" done "Postseason Complete"}
    putserv "PRIVMSG $chan :--- [dict get $names $poround] ---"
    foreach s $poseries {
        putserv "PRIVMSG $chan :[baseball::po_describe $s]"
    }
}

proc baseball::cmd_postseason_reset {chan hand} {
    variable poround
    variable poseries
    if {![baseball::isadmin $hand $chan]} {
        putserv "PRIVMSG $chan :Only a channel op or bot master can reset the postseason."
        return
    }
    set poround ""
    set poseries {}
    putserv "PRIVMSG $chan :Postseason cleared."
    baseball::save_data
}

# ============================================================================
#  STATS / INFO
# ============================================================================

# Routes one line of output according to $outmode -- see the config comment
# above outmode's declaration for which commands use this and why. Falls
# back to the channel whenever no requesting nick is available (internal/
# quiet callers), so this is always safe to call with nick "".
# Uses the low-priority puthelp queue: these are listings/help, and a few
# people pulling the free-agent list at once must not delay game output.
proc baseball::reply {nick chan text} {
    variable outmode
    if {$nick eq ""} { puthelp "PRIVMSG $chan :$text"; return }
    switch -- $outmode {
        notice { puthelp "NOTICE $nick :$text" }
        msg    { puthelp "PRIVMSG $nick :$text" }
        default { puthelp "PRIVMSG $chan :$text" }
    }
}

# sends a list of already-formatted lines to $nick/$chan (per baseball::reply
# and $outmode), one line per second, so a long listing doesn't get
# flood-throttled or dropped by the ircd/eggdrop.
proc baseball::send_ratelimited {nick chan lines {delay 1}} {
    if {[llength $lines] == 0} { return }
    baseball::reply $nick $chan [lindex $lines 0]
    set rest [lrange $lines 1 end]
    if {[llength $rest] > 0} {
        utimer $delay [list baseball::send_ratelimited $nick $chan $rest $delay]
    }
}

proc baseball::cmd_players {chan {filter all} {nick ""}} {
    variable pool
    variable owner
    # This is the single biggest output in the whole script -- the full
    # free-agent pool runs into the hundreds of entries, chunked and
    # trickled out over many seconds via send_ratelimited -- yet unlike
    # every other "expensive" command here (team new, autodraft, cpu new,
    # play/playcpu, season/postseason next), it never got a cooldown_ok
    # check, so repeated calls could stack several of those multi-line
    # trickles on top of each other. $nick is "" for callers with no
    # individual requester to key on, same convention as play_game/
    # cmd_autodraft/etc., so this never hard-fails a future internal caller.
    if {$nick ne "" && ![baseball::cooldown_ok "players:[string tolower $nick]" 5]} { return }
    set out {}
    foreach n [lsort [array names pool]] {
        if {![baseball::freeagent $n]} { continue }
        set tier [baseball::p_tier $n]
        if {$filter ne "all" && $filter ne $tier} { continue }
        lappend out "$n\[[baseball::p_pos $n]\]"
    }
    if {[llength $out] == 0} { baseball::reply $nick $chan "No free agents match that filter."; return }

    # chunk into IRC-line-sized batches, then trickle them out rate-limited
    # rather than firing them all at once.
    set lines {}
    set line ""
    foreach entry $out {
        if {[string length "$line, $entry"] > 380} {
            lappend lines $line
            set line $entry
        } else {
            if {$line eq ""} { set line $entry } else { append line ", $entry" }
        }
    }
    if {$line ne ""} { lappend lines $line }

    set header "Free agents ($filter, [llength $out] total):"
    baseball::send_ratelimited $nick $chan [linsert $lines 0 $header]
}

proc baseball::cmd_playerinfo {chan query {nick ""}} {
    set real [baseball::findplayer $query]
    if {$real eq ""} { baseball::reply $nick $chan "No player matches \"$query\"."; return }
    set own $baseball::owner($real)
    if {$own eq ""} { set own "Free Agent" }
    if {[baseball::ispitcher $real]} {
        baseball::reply $nick $chan "$real -- [baseball::p_pos $real], [baseball::tiername [baseball::p_tier $real]], PIT:[baseball::p_pit $real] | Team: $own"
    } else {
        baseball::reply $nick $chan "$real -- [baseball::p_pos $real], [baseball::tiername [baseball::p_tier $real]], BAT:[baseball::p_bat $real] POW:[baseball::p_pow $real] SPD:[baseball::p_spd $real] FLD:[baseball::p_fld $real] | Team: $own"
    }
}

proc baseball::cmd_stats {chan query {nick ""}} {
    set real [baseball::findplayer $query]
    if {$real eq ""} { baseball::reply $nick $chan "No player matches \"$query\"."; return }
    baseball::ensurestats $real
    if {[baseball::ispitcher $real]} {
        set ip [baseball::statget $real ip]
        set w [baseball::statget $real w]
        set l [baseball::statget $real l]
        set k [baseball::statget $real k_pit]
        baseball::reply $nick $chan "$real -- IP:[format %.1f $ip] ERA:[baseball::era $real] W-L:$w-$l K:$k"
    } else {
        set ab [baseball::statget $real ab]
        set h [baseball::statget $real h]
        set hr [baseball::statget $real hr]
        set rbi [baseball::statget $real rbi]
        set bb [baseball::statget $real bb]
        set so [baseball::statget $real so_bat]
        baseball::reply $nick $chan "$real -- AB:$ab H:$h AVG:[baseball::avg $real] HR:$hr RBI:$rbi BB:$bb SO:$so"
    }
}

proc baseball::cmd_leaders {chan {cat avg}} {
    variable stats
    set rows {}
    foreach n [array names stats] {
        switch -- $cat {
            hr  { lappend rows [list $n [baseball::statget $n hr]] }
            rbi { lappend rows [list $n [baseball::statget $n rbi]] }
            so  { lappend rows [list $n [baseball::statget $n k_pit]] }
            era {
                if {[baseball::statget $n ip] > 0} {
                    lappend rows [list $n [expr {-1 * double([baseball::statget $n er])*9.0/double([baseball::statget $n ip])}]]
                }
            }
            default {
                if {[baseball::statget $n ab] >= 3} {
                    lappend rows [list $n [expr {double([baseball::statget $n h])/double([baseball::statget $n ab])}]]
                }
            }
        }
    }
    if {[llength $rows] == 0} { putserv "PRIVMSG $chan :No stats recorded yet -- play some games!"; return }
    set rows [lsort -real -decreasing -index 1 $rows]
    set out {}
    set c 0
    foreach r $rows {
        set v [lindex $r 1]
        if {$cat eq "era"} { set v [expr {-1*$v}] }
        if {$cat eq "avg"} {
            lappend out "[lindex $r 0] ([format {.%03d} [expr {round($v*1000)}]])"
        } else {
            lappend out "[lindex $r 0] ($v)"
        }
        incr c
        if {$c >= 10} { break }
    }
    putserv "PRIVMSG $chan :Leaders ($cat): [join $out {, }]"
}

# ============================================================================
#  CPU (COMPUTER-CONTROLLED) TEAMS
# ============================================================================

# levels: elite (best available free agents), weak (worst available),
# random (any), normal (a mix -- default, drafts a solid-but-not-stacked squad)
proc baseball::cpu_pick {cands level statkind} {
    if {[llength $cands] == 0} { return "" }
    if {$level eq "random"} {
        return [lindex $cands [baseball::rrange 0 [expr {[llength $cands]-1}]]]
    }
    set scored {}
    foreach p $cands {
        if {$statkind eq "pit"} {
            set score [baseball::p_pit $p]
        } else {
            set score [expr {[baseball::p_bat $p] + [baseball::p_pow $p]}]
        }
        lappend scored [list $p $score]
    }
    set scored [lsort -integer -decreasing -index 1 $scored]
    switch -- $level {
        elite { return [lindex [lindex $scored 0] 0] }
        weak  { return [lindex [lindex $scored end] 0] }
        default {
            # "normal" -- pick from roughly the middle third of the pool
            # so the CPU is competitive but beatable.
            set n [llength $scored]
            set lo [expr {$n / 3}]
            set hi [expr {(2 * $n) / 3}]
            if {$hi < $lo} { set hi $lo }
            set idx [baseball::rrange $lo $hi]
            return [lindex [lindex $scored $idx] 0]
        }
    }
}

# builds (or rebuilds) a fully-staffed, ready-to-play CPU team by drafting
# from the current free-agent pool. name must be a single word (no spaces).
# tier optionally restricts candidates to one player tier (hof|old|star|reg);
# "all" (the default) considers every tier, same as before this existed.
proc baseball::freeagents_at {pos {tier all}} {
    set cands {}
    foreach p [array names baseball::pool] {
        if {[baseball::p_pos $p] ne $pos} { continue }
        if {![baseball::freeagent $p]} { continue }
        if {$tier ne "all" && [baseball::p_tier $p] ne $tier} { continue }
        lappend cands $p
    }
    return $cands
}

proc baseball::cmd_cpu_new {chan name {level normal} {tier all} {nick ""}} {
    variable teams
    variable roster

    set level [string tolower $level]
    if {[lsearch -exact {elite weak random normal} $level] < 0} { set level normal }
    set tier [string tolower $tier]
    if {[lsearch -exact {hof old star reg all} $tier] < 0} { set tier all }
    set name [string trim $name {"'}]
    if {$name eq ""} { putserv "PRIVMSG $chan :Usage: !bb cpu new <name> \[elite|normal|weak|random\] \[hof|old|star|reg|all\]"; return }
    if {![baseball::teamname_ok $name]} { putserv "PRIVMSG $chan :Team names must be one word (e.g. \"CPU-Legends\") -- every other command reads a single word for the team."; return }
    if {[array size teams] >= $baseball::maxteams} { putserv "PRIVMSG $chan :The league is full ($baseball::maxteams teams)."; return }
    # Enforce the same "CPU"-prefix reservation cmd_teamnew already assumes
    # (it refuses to let a HUMAN create a team named "CPU..."). Without this
    # check here, anyone could call `!bb cpu new <any name>` directly and
    # permanently squat an ordinary-looking team name as a CPU team --
    # there is no delete-team command, so that squat can never be undone,
    # and with no rate limit either (see the cooldown below, also new) a
    # single user could have claimed the entire desirable name space in a
    # tight loop.
    if {![string match -nocase "CPU*" $name]} {
        putserv "PRIVMSG $chan :CPU team names must start with \"CPU\" (e.g. \"CPU-Sharks\") -- that's what reserves the name from human teams."
        return
    }
    if {[baseball::teamexists $name]} { putserv "PRIVMSG $chan :A team called \"$name\" already exists."; return }
    if {$nick ne "" && ![baseball::cooldown_ok "cpunew:[string tolower $nick]" 5]} { return }

    set teams($name)  [list CPU 0 0 0 0]
    set roster($name) {}

    # NOTE: CPU picks are deliberately NOT marked owned (owner() is left
    # untouched) -- CPU rosters "borrow" from the shared free-agent pool
    # instead of permanently removing players from it, so people spinning
    # up practice opponents can't grief the human draft pool.
    foreach pos {C 1B 2B 3B SS LF CF RF DH} {
        set pick [baseball::cpu_pick [baseball::freeagents_at $pos $tier] $level bat]
        if {$pick ne ""} { lappend roster($name) $pick }
    }
    # starting pitcher, plus one bullpen arm along for the ride
    foreach pos {SP RP} {
        set pick [baseball::cpu_pick [baseball::freeagents_at $pos $tier] $level pit]
        if {$pick ne ""} { lappend roster($name) $pick }
    }

    baseball::cmd_lineup $chan $name 1 "" 0
    set tierlabel [expr {$tier eq "all" ? "" : ", [baseball::tiername $tier]s only"}]
    if {[baseball::teamready $name]} {
        putserv "PRIVMSG $chan :CPU team \"$name\" ($level$tierlabel) assembled and ready. Try: !bb play <yourteam> $name"
    } else {
        putserv "PRIVMSG $chan :CPU team \"$name\" assembled, but the free-agent pool is too thin to fully staff it right now$tierlabel."
    }
    baseball::save_data
}

# shortcut: !bb playcpu <yourteam> [level] [tier] -- auto-creates (once) and
# reuses a shared CPU opponent for that difficulty/tier combo, then plays it.
proc baseball::cmd_playcpu {chan myteam level {tier all} {nick ""}} {
    if {![baseball::teamexists $myteam]} { putserv "PRIVMSG $chan :No such team \"$myteam\"."; return }
    set level [string tolower $level]
    if {[lsearch -exact {elite weak random normal} $level] < 0} { set level normal }
    set tier [string tolower $tier]
    if {[lsearch -exact {hof old star reg all} $tier] < 0} { set tier all }
    set cpuname "CPU-[string totitle $level]"
    if {$tier ne "all"} { append cpuname "-[string totitle $tier]" }
    if {![baseball::teamexists $cpuname]} {
        baseball::cmd_cpu_new $chan $cpuname $level $tier
    }
    if {![baseball::teamready $cpuname]} {
        putserv "PRIVMSG $chan :$cpuname isn't fully staffed (not enough free agents left). Try !bb cpu new <name> $level [expr {$tier ne {all} ? $tier : {}}] to attempt a fresh build, or free up players first."
        return
    }
    baseball::play_game $chan $myteam $cpuname 0 $nick
}

# ============================================================================
#  HELP
# ============================================================================

proc baseball::cmd_help {chan {topic ""} {nick ""}} {
    variable maxteamsperowner
    set topic [string tolower $topic]
    set lines {}
    switch -- $topic {
        autodraft {
            lappend lines "!bb autodraft <team> \[hof|old|star|reg|all\] -- (team owner only) auto-fills every empty roster slot (one per position: C 1B 2B 3B SS LF CF RF DH SP RP) with the best available free agent."
            lappend lines "Existing players at a position are left alone -- it only backfills gaps, so it's safe to re-run after a release or a thin free-agent pool. The tier filter restricts picks to one player tier, same as !bb cpu new."
            lappend lines "Picked players are removed from the free-agent pool like a normal !bb draft. Automatically (re)sets the lineup once done. Respects the 25-player roster limit."
        }
        cpu {
            lappend lines "!bb cpu new <name> \[elite|normal|weak|random\] \[hof|old|star|reg|all\] -- build a computer-controlled team from current free agents."
            lappend lines "!bb playcpu <yourteam> \[elite|normal|weak|random\] \[hof|old|star|reg|all\] -- quick game vs a shared CPU opponent (auto-created the first time it's used)."
            lappend lines "The tier filter restricts the CPU's picks to one player tier -- e.g. \"!bb cpu new CPU-Legends elite hof\" builds an all-time Hall-of-Fame dream team. Default (\"all\") considers every tier, same as before."
            lappend lines "CPU rosters borrow free agents without removing them from the pool -- humans can still draft the same players."
        }
        draft {
            lappend lines "!bb draft <team> <player> -- add a free agent to a team you own (25-player max)."
            lappend lines "!bb release <team> <player> -- drop a player back to free agency."
            lappend lines "Player names match exact or partial text, e.g. !bb draft Yankees ruth"
        }
        lineup {
            lappend lines "!bb lineup <team> -- auto-fills the 9 field positions with your best players by bat+power, and picks your top-rated SP as starter."
            lappend lines "Only the team's owner can (re)set its lineup. Positions used: C 1B 2B 3B SS LF CF RF DH."
        }
        play {
            lappend lines "!bb play <teamA> <teamB> -- simulate a full 9-inning game (extra innings if tied). Both teams need a complete lineup + starter -- run !bb lineup first."
            lappend lines "Exhibition results don't count toward team W-L while a season or postseason is in progress (the W-L records are the standings then)."
        }
        players {
            lappend lines "!bb players \[hof|old|star|reg\] -- list undrafted free agents, optionally filtered by tier."
            lappend lines "!bb player <name> -- full ratings card for one player."
            lappend lines "Tiers: hof=Hall of Famer, old=Old-Time All-Star, star=modern All-Star, reg=Regular."
        }
        postseason {
            lappend lines "!bb postseason start -- (channel op / bot master only) once the regular season schedule is fully played, seeds the top 4 teams by record into a postseason bracket."
            lappend lines "Semifinal 1: #1 seed vs #4 seed, Semifinal 2: #2 seed vs #3 seed -- both best-of-5. The two winners meet in a best-of-7 Championship Series."
            lappend lines "!bb postseason next -- play the next game in the current round (auto-advances semis -> Championship Series -> champion)."
            lappend lines "!bb postseason bracket -- show the current matchups/series scores. !bb postseason reset -- (op/master only) scrap the postseason."
            lappend lines "Home-field advantage always goes to the higher seed, using standard postseason scheduling: 2-2-1 games for a best-of-5, 2-3-2 for a best-of-7."
        }
        season {
            lappend lines "!bb season start -- (channel op / bot master only) builds a round-robin schedule from all ready teams and resets stats/standings."
            lappend lines "!bb season sched \[n\] -- show upcoming games. !bb season next -- simulate the next scheduled game."
            lappend lines "!bb season standings -- win/loss table. !bb season reset -- (op/master only) wipe the season."
        }
        stats {
            lappend lines "!bb stats <player> -- career line (AVG/HR/RBI/BB/SO for batters, IP/ERA/W-L/K for pitchers)."
            lappend lines "!bb leaders \[avg|hr|rbi|era|so\] -- top 10 in a stat category (default avg)."
        }
        team {
            lappend lines "!bb team new <name> -- create a team you own (max $maxteamsperowner per person; one word, e.g. Blue-Sox). Names starting with \"CPU\" are reserved."
            lappend lines "!bb team list -- list all teams and their W-L record."
            lappend lines "!bb team roster <name> -- show a team's full roster."
        }
        channel {
            lappend lines "!bb active \[#channel|default\] -- show whether baseball is switched on or off for the channel you're in (or the default, in a query); naming a #channel or \"default\" checks that scope from anywhere."
            lappend lines "!bb enable \[#channel|default\] / !bb disable \[#channel|default\] -- (channel op / bot master only) turn baseball on/off for a channel (or the global default used by any channel without its own override)."
            lappend lines "With no target, enable/disable applies to the channel you typed it in (or the default, outside a channel)."
            lappend lines "A disabled channel goes completely silent for every other command -- as if the script weren't loaded there -- except enable/disable/active themselves, so it can always be turned back on."
        }
        default {
            lappend lines "\002!bb autodraft\002 <team> \[hof|old|star|reg|all\] -- auto-fill every empty roster slot with the best available free agent (owner only)"
            lappend lines "\002!bb cpu new\002 <name> \[level\] \[hof|old|star|reg|all\], !bb playcpu <yourteam> \[level\] \[tier\] -- play the computer (tier picks an all-time-best CPU squad from one player tier, e.g. \"cpu new CPU-Legends elite hof\")"
            lappend lines "\002!bb players\002 \[hof|old|star|reg\], !bb player <name>, !bb draft <team> <player>, !bb release <team> <player>"
            lappend lines "\002!bb lineup\002 <team>, !bb play <teamA> <teamB>"
            lappend lines "\002!bb postseason\002 start|next|bracket|reset -- top-4 bracket + best-of-7 Championship Series once the season's done"
            lappend lines "\002!bb season\002 start|sched|next|standings|reset"
            lappend lines "\002!bb stats\002 <player>, !bb leaders \[avg|hr|rbi|era|so\]"
            lappend lines "\002Baseball\002 -- !bb team new <name>, !bb team list, !bb team roster <name>"
            lappend lines "\002!bb active\002 \[#channel|default\], !bb enable/disable \[#channel|default\] -- per-channel (or global) on/off switch (op/master only to change it)"
            lappend lines "For details on any of these: !bb help \[autodraft|channel|cpu|draft|lineup|play|players|postseason|season|stats|team\]"
        }
    }
    baseball::send_ratelimited $nick $chan $lines
}

# Standalone "!baseballhelp [topic]" entry point, bound separately from
# "!bb" below so people can print the help without knowing the "!bb"
# prefix first. Just forwards into cmd_help -- deliberately NOT a second
# copy of its topic text, so the two commands can never say different
# things about the same feature. "!baseballhelp" alone == "!bb help";
# "!baseballhelp <topic>" == "!bb help <topic>".
proc baseball::pub_baseballhelp {nick uhost hand chan text} {
    # Respects the same per-channel on/off gate as the main trigger (see
    # pub_trigger below) -- a disabled channel goes silent here too.
    if {$chan ne "" && ![baseball::channel_enabled $chan]} { return }
    baseball::cmd_help $chan [string trim $text] $nick
}

# ============================================================================
#  COMMAND DISPATCH
# ============================================================================

proc baseball::pub_trigger {nick uhost hand chan text} {
    set text [string trim $text]
    set args [regexp -all -inline {\S+} $text]
    set cmd [string tolower [lindex $args 0]]

    # --- Channel enable/disable/active-status. Dispatched BEFORE the
    #     channel-active gate below (and before the bare-help shortcut) on
    #     purpose: if a channel gets switched off, every other command
    #     goes silent there, but these three always still work -- from
    #     that same channel, from another, or by PM -- so an admin can
    #     never lock themselves out of switching it back on. Gated the
    #     same way season start/reset are (isadmin: channel op or bot
    #     master), not just the bot owner, since this only ever affects
    #     one channel's local game availability. Same target rules as
    #     everywhere else here: no target = the channel typed in (or the
    #     default, outside a channel); "default"/"*" = the global
    #     fallback; a named #channel = that channel specifically, usable
    #     from anywhere. ---
    if {$cmd eq "enable" || $cmd eq "disable"} {
        baseball::cmd_channel_toggle $chan $hand [expr {$cmd eq "enable"}] [lindex $args 1]
        return
    }
    if {$cmd eq "active"} {
        baseball::cmd_channel_active $chan [lindex $args 1] $nick
        return
    }

    # --- Channel gate: if baseball has been switched off for the channel
    #     this was typed in, stay completely silent for every other
    #     command below -- as if the script weren't loaded there at all.
    #     A query/PM (chan eq "") is never gated. ---
    if {$chan ne "" && ![baseball::channel_enabled $chan]} { return }

    if {$text eq ""} { baseball::cmd_help $chan "" $nick; return }

    # Read-only commands that print straight into the channel (team list,
    # standings, schedule, leaders, bracket) had no throttle at all -- any
    # user could repeat them as fast as they could type. One short shared
    # per-nick floor for all of them.
    if {$cmd in {leaders championship} || ($cmd eq "team" && [string tolower [lindex $args 1]] eq "list")
        || ($cmd eq "season" && [string tolower [lindex $args 1]] in {sched standings})
        || ($cmd eq "postseason" && [string tolower [lindex $args 1]] eq "bracket")} {
        if {![baseball::cooldown_ok "read:[string tolower $nick]" 3]} { return }
    }

    switch -- $cmd {
        help {
            baseball::cmd_help $chan [lindex $args 1] $nick
        }
        players {
            set f [string tolower [lindex $args 1]]
            if {$f eq ""} { set f "all" }
            baseball::cmd_players $chan $f $nick
        }
        player {
            baseball::cmd_playerinfo $chan [baseball::sanitize [join [lrange $args 1 end]]] $nick
        }
        team {
            set sub [string tolower [lindex $args 1]]
            switch -- $sub {
                new  { baseball::cmd_teamnew $nick $chan [baseball::sanitize [join [lrange $args 2 end]]] }
                list { baseball::cmd_teamlist $chan }
                roster { baseball::cmd_roster $chan [baseball::sanitize [join [lrange $args 2 end]]] $nick }
                default { putserv "PRIVMSG $chan :Usage: !bb team new|list|roster <name>" }
            }
        }
        draft {
            if {[llength $args] < 3} { putserv "PRIVMSG $chan :Usage: !bb draft <team> <player>"; return }
            baseball::cmd_draft $nick $chan [baseball::sanitize [lindex $args 1]] [baseball::sanitize [join [lrange $args 2 end]]]
        }
        release {
            if {[llength $args] < 3} { putserv "PRIVMSG $chan :Usage: !bb release <team> <player>"; return }
            baseball::cmd_release $nick $chan [baseball::sanitize [lindex $args 1]] [baseball::sanitize [join [lrange $args 2 end]]]
        }
        autodraft {
            if {[llength $args] < 2} { putserv "PRIVMSG $chan :Usage: !bb autodraft <team> \[hof|old|star|reg|all\]"; return }
            set tr [string tolower [lindex $args 2]]
            if {$tr eq ""} { set tr "all" }
            baseball::cmd_autodraft $nick $chan [baseball::sanitize [lindex $args 1]] $tr
        }
        lineup {
            baseball::cmd_lineup $chan [baseball::sanitize [join [lrange $args 1 end]]] 0 $nick
        }
        play {
            if {[llength $args] < 3} { putserv "PRIVMSG $chan :Usage: !bb play <teamA> <teamB>"; return }
            baseball::play_game $chan [baseball::sanitize [lindex $args 1]] [baseball::sanitize [lindex $args 2]] 0 $nick
        }
        cpu {
            set sub [string tolower [lindex $args 1]]
            switch -- $sub {
                new {
                    if {[llength $args] < 3} { putserv "PRIVMSG $chan :Usage: !bb cpu new <name> \[elite|normal|weak|random\] \[hof|old|star|reg|all\]"; return }
                    # pull the level and/or tier off the tail of the args, in
                    # either order (e.g. "elite hof" or "hof elite"), so the
                    # remainder -- whatever's left -- is the team name.
                    set rest [lrange $args 2 end]
                    set lvl normal
                    set tier all
                    for {set k 0} {$k < 2} {incr k} {
                        if {[llength $rest] == 0} { break }
                        set last [string tolower [lindex $rest end]]
                        if {[lsearch -exact {elite weak random normal} $last] >= 0} {
                            set lvl $last
                            set rest [lrange $rest 0 end-1]
                        } elseif {[lsearch -exact {hof old star reg all} $last] >= 0} {
                            set tier $last
                            set rest [lrange $rest 0 end-1]
                        } else {
                            break
                        }
                    }
                    set nm [join $rest]
                    baseball::cmd_cpu_new $chan [baseball::sanitize $nm 32] $lvl $tier $nick
                }
                default { putserv "PRIVMSG $chan :Usage: !bb cpu new <name> \[elite|normal|weak|random\] \[hof|old|star|reg|all\]" }
            }
        }
        playcpu {
            if {[llength $args] < 2} { putserv "PRIVMSG $chan :Usage: !bb playcpu <yourteam> \[elite|normal|weak|random\] \[hof|old|star|reg|all\]"; return }
            set rest [lrange $args 1 end]
            set lvl normal
            set tier all
            for {set k 0} {$k < 2} {incr k} {
                if {[llength $rest] <= 1} { break }
                set last [string tolower [lindex $rest end]]
                if {[lsearch -exact {elite weak random normal} $last] >= 0} {
                    set lvl $last
                    set rest [lrange $rest 0 end-1]
                } elseif {[lsearch -exact {hof old star reg all} $last] >= 0} {
                    set tier $last
                    set rest [lrange $rest 0 end-1]
                } else {
                    break
                }
            }
            set tm [join $rest]
            baseball::cmd_playcpu $chan [baseball::sanitize $tm] $lvl $tier $nick
        }
        season {
            set sub [string tolower [lindex $args 1]]
            switch -- $sub {
                start     { baseball::cmd_season_start $chan $hand }
                sched     { baseball::cmd_season_sched $chan [lindex $args 2] }
                next      { baseball::cmd_season_next $chan $nick }
                standings { baseball::cmd_season_standings $chan }
                reset     { baseball::cmd_season_reset $chan $hand }
                default   { putserv "PRIVMSG $chan :Usage: !bb season start|sched|next|standings|reset" }
            }
        }
        postseason {
            set sub [string tolower [lindex $args 1]]
            switch -- $sub {
                start   { baseball::cmd_postseason_start $chan $hand }
                next    { baseball::cmd_postseason_next $chan $nick }
                bracket { baseball::cmd_postseason_bracket $chan }
                reset   { baseball::cmd_postseason_reset $chan $hand }
                default { putserv "PRIVMSG $chan :Usage: !bb postseason start|next|bracket|reset" }
            }
        }
        championship {
            baseball::cmd_postseason_bracket $chan
        }
        stats {
            baseball::cmd_stats $chan [baseball::sanitize [join [lrange $args 1 end]]] $nick
        }
        leaders {
            set c [string tolower [lindex $args 1]]
            if {$c eq ""} { set c "avg" }
            # Constrain to the known categories the way every other option
            # argument in this dispatcher already is. cmd_leaders echoes the
            # category back in its "Leaders (<cat>):" header, and this was the
            # one user-supplied string reaching a putserv without going
            # through sanitize -- an unrecognized value fell through to the
            # avg branch and got printed verbatim, so IRC formatting and
            # colour bytes in it were emitted by the bot as-is.
            if {[lsearch -exact {avg hr rbi era so} $c] < 0} { set c "avg" }
            baseball::cmd_leaders $chan $c
        }
        save {
            if {[matchattr $hand n]} { if {[baseball::save_data]} {putserv "PRIVMSG $chan :Data saved."} else {putserv "PRIVMSG $chan :Data save failed."} } else { putserv "PRIVMSG $chan :Owner only." }
        }
        load {
            if {[matchattr $hand n]} { if {[baseball::load_data]} {putserv "PRIVMSG $chan :Data loaded."} else {putserv "PRIVMSG $chan :Data load failed."} } else { putserv "PRIVMSG $chan :Owner only." }
        }
        default {
            baseball::cmd_help $chan "" $nick
        }
    }
}

# ============================================================================
#  INIT
# ============================================================================

# NOTE: this bot's pub dispatch expects the trigger character INCLUDED in
# the bind mask (matches how the other scripts on this bot are bound, e.g.
# "!poems"), so we bind "!bb" rather than bare "bb".
#
# Bug fix: the comment on the helptrigger bind just below this has claimed
# for a while that it's "wrapped in catch same as the main bind above" --
# but the main bind was never actually wrapped in catch, so a malformed
# trigger/cmdprefix (edited to produce an empty or otherwise invalid mask)
# would throw uncaught here and abort the rest of the file mid-source,
# taking the helptrigger bind, init_pool, load_data, and the autosave timer
# down with it. Brought in line with the helptrigger bind's actual
# hardening: empty-mask guard, caught bind, and bound_trigger only set to
# what was actually bound (so the rehash-unbind block at the top of this
# file, which unbinds whatever bound_trigger says, never tries to unbind a
# mask that was never successfully bound in the first place).
set baseball::trigmask "${baseball::cmdprefix}${baseball::trigger}"
if {[string trim $baseball::trigmask] eq ""} {
    putlog "baseball.tcl: empty trigger; forcing !bb."
    set baseball::trigmask "!bb"
}
if {[catch {bind pub - $baseball::trigmask baseball::pub_trigger} err]} {
    putlog "baseball.tcl: failed to bind $baseball::trigmask: $err"
} else {
    set baseball::bound_trigger $baseball::trigmask
}
unset -nocomplain baseball::trigmask

# "!baseballhelp" alias, wrapped in catch same as the main bind above so a
# malformed $helptrigger can't abort the rest of this file mid-source (and
# skip init_pool/load_data/autosave below it).
if {[string trim $baseball::helptrigger] eq ""} {
    putlog "baseball.tcl: empty helptrigger; forcing !baseballhelp."
    set baseball::helptrigger "!baseballhelp"
}
if {[catch {bind pub - $baseball::helptrigger baseball::pub_baseballhelp} err]} {
    putlog "baseball.tcl: failed to bind $baseball::helptrigger: $err"
} else {
    set baseball::bound_helptrigger $baseball::helptrigger
}

# Save on .restart and .die: game results and drafts are saved as they
# happen, but some in-memory changes (a lineup auto-filled by a readiness
# check, the per-channel on/off switches between saves) only reach disk on
# the next autosave -- up to autosavesecs later -- and were lost on a
# restart or die in between.
proc baseball::on_shutdown {type} {
    catch { baseball::save_data }
    return 0
}
foreach _ev {prerestart die} { bind evnt - $_ev baseball::on_shutdown }
unset -nocomplain _ev

# init_pool MUST run before load_data: it stamps out every player with fresh
# random ratings, and load_data then overwrites those with the saved ones.
# A player added to the lists in a future version of this script has no saved
# entry, so it keeps the roll init_pool just gave it and is persisted from the
# next save onward.
baseball::init_pool
if {!$baseball::data_loaded} {
    baseball::load_data
    set baseball::data_loaded 1
}
set baseball::autosave_timer_id [utimer $baseball::autosavesecs baseball::autosave]

putlog "baseball.tcl loaded. Trigger: $baseball::bound_trigger (active=[expr {$baseball::enabled_default ? {on} : {off}}], active-chan-overrides=[array size baseball::enabled_bychan])"
