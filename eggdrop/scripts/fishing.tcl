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
# fishing.tcl - Eggdrop Fishing RPG
# ============================================================================
# Standalone Eggdrop Tcl script.
#
# Features:
#   * Freshwater and saltwater fishing
#   * Rivers, streams, big lakes, Great Lakes, mountain lakes, bays, ocean
#   * Levels 1-500 with progressively harder XP requirements
#   * Rookie -> Novice -> Veteran -> Pro -> Elite -> Legendary -> Ancient -> Relic
#   * Fish have levels, rarity, habitats, seasons, values and XP
#   * Normal, rare, super, elite, legendary, ancient and relic fish
#   * Rare Megalodon world-boss sighting event (Open Ocean only; its only loot
#     drop is the Megalodon Tooth)
#   * Random Orca and Great White Shark ocean encounters; optional challenges
#     with 2x jumping-fish base prizes and boosted Relic drop rates
#   * Ultra-rare level-500 Oceanic Titanosaur world boss, larger than Megalodon,
#     with the biggest loot drop and a guaranteed 100% Luck Gem
#   * Rods, reels, lines, tackle, bait, boats and sonar
#   * Gear drops and bait drops from fishing
#   * Bait shop, gear shop, boat shop and sonar shop
#   * In-game beer consumable for a temporary luck bonus
#   * Dynamite: catches fish quickly but intentionally reduces drops/prizes
#   * Monthly tournament with automatic month rollover
#   * Persistent SQLite database per Eggdrop bot
#   * Per-user cooldown/flood protection
#   * Admin commands
#
# Install:
#   1. Save as fishing.tcl in your Eggdrop scripts directory.
#   2. Source it from eggdrop.conf:
#        source scripts/fishing.tcl
#   3. Rehash/restart the bot.
#
# Optional configuration before sourcing:
#   set fishing_channels {#fishing #games}
#                                 ONE-TIME seed only, read exactly once on
#                                 this script's very first run ever (see
#                                 migrate_chan_allowlist) to build the real,
#                                 persistent, runtime-editable per-channel
#                                 scoping in the database. After that first
#                                 run this is never read again -- use
#                                 "!fishadmin chans" from then on.
#   set fishing_cooldown 8
#   set fishing_db_dir "/path/to/eggdrop/data/fishing"
#
# Random encounter tuning (edit the variables below, or use !fishadmin config).
# These are the ACTUAL shipped defaults -- all three master switches are OFF,
# so no random encounter of any kind fires until an admin enables them with
# "!fishadmin config events on" plus "swim on" and/or "jump on":
#   random_events_enabled 0        master switch for every random encounter
#   random_swim_enabled 0          channel-wide live swimming encounters
#   random_swim_events_per_day 30
#   random_swim_timeout 120        response window, seconds
#   random_jump_enabled 0          jumping fish (both on-cast and scheduled)
#   random_jump_events_per_day 40
#   random_jump_timeout 45         window for a scheduled jump
#   jump_chance 0.35               per-cast chance once jumps are enabled
#   jump_window 45                 window for an on-cast jump, seconds
#
# Main commands:
#   !fish cast                    normal manual cast at your current location
#   !fish <location>               travel to that water and immediately cast
#   !fish                          ignored (no longer performs a cast)
#   !fish river|stream|lake|biglake|greatlakes|mountain|bay|ocean
#                                 travel to that water and immediately cast
#   !fish tacklebox
#   !fish catches                 top 10 biggest fish you've ever caught
#   !fish stats [nick]
#   !fish gear
#   !fish gears
#   !fish tiers
#   !fish inventory
#   !fish shop
#   !fish bait
#   !fish boats
#   !fish sonar
#   !fish locations
#   !fish location               shows where you're currently fishing
#   !fish buy <item>
#   !fish sell <item|all>
#   !fish equip <item>            equip a dropped item from your inventory
#   !fish clothing                jacket/pants prices (raise bait capacity)
#   !fish jacket | !fish pants
#   !fish dynamite
#   !fish beer
#   !fish megalodon           take on a Megalodon sighting (Open Ocean only)
#   !fish orca                take on an Orca sighting (Open Ocean only)
#   !fish shark               take on a Great White Shark sighting (Open Ocean only)
#   !fish titanosaur          level-500 prehistoric ocean boss; biggest drop + guaranteed 100% Luck Gem
#   !fish net                 snag a jumping fish during its short window
#   !fish tournament               harder cast vs CPU pros/Bass Pro Shops
#   !fish standings
#   !fish leaderboard
#   !fishhelp                     full command/help menu
#
# Random event behavior:
#   Manual casting is ALWAYS available. Random jumping fish and live swimming
#   encounters are separate bonus systems and can be enabled/disabled/tuned.
#   !fishadmin config               show current random-event settings
#   !fishadmin config events on|off enable/disable all random events
#   !fishadmin config swim on|off   enable/disable live swimming encounters
#   !fishadmin config swimday N     target live swimming encounters/day/channel
#   !fishadmin config swimtimeout N live encounter response window (seconds)
#   !fishadmin config jump on|off   enable/disable random jumping-fish events
#   !fishadmin config jumpday N     target random jump events/day/channel
#   !fishadmin config jumptimeout N jump response window (seconds)
#   !fishadmin config jumpchance X  chance (0.0-1.0) during a manual cast
#   !fishadmin config outputmode channel|notice|msg
#                                 where personal responses (stats/gear/shop/
#                                 buy/etc) go:
#                                   channel - PRIVMSG the channel (default)
#                                   notice  - private NOTICE to the player
#                                   msg     - private PRIVMSG to the player
#                                 Note "notice" targets the PLAYER, not the
#                                 channel. Broadcast events (live swimming
#                                 encounters and their results) always post to
#                                 the channel regardless of this setting.
#
# Admin:
#   !fishadmin give <nick> <money|xp|bait> <amount>
#   !fishadmin reset <nick>
#   !fishadmin release <nick>     clear a profile's owner lock (master)
#   !fishadmin tournament
#   !fishadmin chans [list|active] | enable|disable <#channel|default|*>
#                                 which channel(s) fishing runs in. "active"/
#                                 no-argument reports status; enable/disable
#                                 needs op (or master) in the NAMED channel;
#                                 "default"/"*" (every channel at once) needs
#                                 a real bot master. Works even in a
#                                 currently-disabled channel, so it can never
#                                 lock itself out.
#
# Notes:
#   Progression is intentionally steady rather than a year-long grind.
#   XP and money scale upward with player level, while gear bonuses remain
#   fully intact and continue to affect fishing performance.
# ============================================================================

# Short-lived runtime state that must outlive a reload: cast/command
# cooldowns, pending boss/wildlife/jump sightings, live channel encounters
# and !fishhelp rate limits. Everything else in ::fishing is rebuilt from
# scratch (see the teardown below), which used to drop all of this: a rehash
# silently cancelled every sighting a player had been offered and reset
# every cooldown. This tiny namespace is never deleted, so it can carry a
# snapshot across a .rehash in memory; for .restart/.die the snapshot goes
# to the database instead (see ::fishing::on_evnt / the STARTUP section).
# saved data lives in <eggdrop>/data, see datadir.tcl
source [file join [file dirname [file normalize [info script]]] datadir.tcl]
namespace eval ::fishing_rt {
    variable arrays {
        last_fish last_cmd megalodon_pending orca_pending greatwhite_pending
        titanosaur_pending jump_pending ambient_pending fishhelp::last
    }

    proc snapshot {} {
        variable arrays
        set out {}
        foreach a $arrays {
            if {[array exists ::fishing::$a]} { dict set out $a [array get ::fishing::$a] }
        }
        return $out
    }

    # Restores only entries that are still live. Sighting/encounter values
    # are expiry timestamps; cooldown arrays hold last-use timestamps and
    # are left for prune_runtime_state to age out.
    proc restore {snap} {
        variable arrays
        if {[catch {dict size $snap}]} { return }
        set now [clock seconds]
        dict for {a data} $snap {
            if {$a ni $arrays || [catch {llength $data}] || [llength $data] % 2} { continue }
            foreach {k v} $data {
                switch -- $a {
                    ambient_pending { set exp [lindex $v 0] }
                    last_fish - last_cmd - fishhelp::last { set exp $now ; incr exp }
                    default { set exp $v }
                }
                if {![string is wideinteger -strict $exp] || $exp <= $now} { continue }
                set ::fishing::${a}($k) $v
                if {$a eq "ambient_pending"} {
                    set ::fishing::ambient_timer($k) \
                        [utimer [expr {$exp - $now}] [list ::fishing::ambient_expire_message $k]]
                }
            }
        }
    }
}

# Rehash-safe teardown: remove this script's prior binds, SQLite handle, and
# transient namespace state before recreating them. This prevents repeated
# .rehash operations from retaining stale DB commands or binds. Live runtime
# state is snapshotted first and restored after the reload (see above).
if {[namespace exists ::fishing]} {
    set ::fishing_rt::carry [::fishing_rt::snapshot]
    catch {unbind pub - "!fish" ::fishing::fish_cmd}
    catch {unbind pub - "!fishhelp" ::fishing::fishhelp::cmd}
    # Also unbind whatever trigger/flags the previous load actually used, in
    # case an admin customized ::fishing::fishhelp::trigger -- otherwise the
    # old mask would stay bound forever alongside the new one.
    if {[info exists ::fishing::fishhelp::trigger]} {
        catch {unbind pub $::fishing::fishhelp::flags $::fishing::fishhelp::trigger ::fishing::fishhelp::cmd}
    }
    catch {unbind pub - "!fishadmin" ::fishing::admin_cmd}
    catch {unbind time - "* * * * *" ::fishing::check_for_ambient}
    if {[array exists ::fishing::ambient_timer]} {
        foreach __fchan [array names ::fishing::ambient_timer] {
            catch {killutimer $::fishing::ambient_timer($__fchan)}
        }
    }
    if {[llength [info commands ::fishing::fishing_db]]} {
        catch {::fishing::fishing_db close}
    }
    catch {namespace delete ::fishing}
}

namespace eval fishing {
    package require Tcl 8.5
    catch {package require sqlite3}

    # ----------------------------- CONFIG ----------------------------------
    variable version "1.1.8-prehistoric"
    variable fishing_channels {#yourchannel #mafia}
    variable fishing_cooldown 8
    # Minimum seconds between ANY two !fish commands from one nick (see
    # `command`); casts additionally obey fishing_cooldown.
    variable command_cooldown 2
    # Profiles are keyed by nick, so anyone who picks up a vacated nick used
    # to get that player's whole profile. Now a profile is locked to its
    # owner's services account (Eggdrop 1.9+ getaccount, needs the server's
    # account-notify/extended-join) or, failing that, their Eggdrop handle,
    # the first time they play while identified -- see profile_access.
    # require_identity 1 additionally refuses to let anyone with NEITHER
    # play at all, so no profile can ever be left unlocked.
    variable require_identity 0
    variable db_dir ""
    variable db_file ""
    variable max_level 500

    # Database housekeeping. Catch rows are historical bookkeeping only and
    # are not used to calculate player stats, payouts, or tournament results.
    # Keep a useful recent history without allowing the SQLite file to grow
    # forever on a busy channel. Maintenance is throttled in-memory.
    variable catch_history_days 180
    variable catch_history_max_rows 250000
    variable maintenance_interval 3600

    # Output routing for personal command responses (stats/gear/shop/buy/etc).
    # Broadcast/world events (ambient encounters, jump spawns, megalodon
    # sightings) always go to the channel regardless of this setting, since
    # they're meant for everyone watching, not just the triggering player.
    #   channel - PRIVMSG the channel (default, current behavior)
    #   notice  - private NOTICE to the PLAYER (not to the channel -- see
    #             ::fishing::outdest, which returns the nick for both
    #             "notice" and "msg"; this comment used to claim it was a
    #             channel NOTICE, which is not what the code does)
    #   msg     - private PRIVMSG to the player instead of the channel
    variable output_mode "channel"

    # Catch modifiers.
    variable rare_chance 0.045
    variable super_chance 0.020
    variable elite_chance 0.008
    variable legendary_chance 0.0025
    variable ancient_chance 0.00065
    variable relic_chance 0.00012

    # Dynamic state.
    variable db ""
    variable db_ready 0
    variable last_fish
    variable last_cmd
    variable month_key ""
    variable tournament_name ""
    # Tracks the last month for which finalize_old_tournaments successfully
    # ran (or confirmed there was nothing to finalize). Only advanced on
    # success, so a transient failure gets retried on the very next command
    # instead of retrying on literally every command, or waiting for the
    # following month. See `command` for the gate that uses it.
    variable last_finalize_month ""
    variable last_state_prune 0
    variable last_db_maintenance 0
    variable db_in_txn 0

    # CPU "fisherman" flavor entries shown in the tournament standings.
    # These are NOT real players: nothing about them is ever written to the
    # database, they never win the prize, and their scores are recomputed
    # fresh from a deterministic formula (name + current month) every time
    # the tournament is displayed rather than stored anywhere. Bump the
    # month and their numbers naturally shift; nothing persists between
    # calls beyond this static roster.
    variable cpu_fishermen {
        {"Old Man Gregor" 0.30}
        {"Dockside Danny" 0.38}
        {"Salty Pete" 0.45}
        {"Grandma Fisher" 0.50}
        {"Two-Bait Tony" 0.58}
        {"Lucky Luna" 0.65}
        {"Riverbend Randy" 0.72}
        {"Captain Marlow" 0.78}
        {"Big Catch Barry" 0.85}
        {"Sonar Sam" 0.90}
        {"The Reel Deal" 0.95}
        {"Iron Rod Ingrid" 1.00}
        {"Deepwater Duane" 1.05}
        {"Trophy Case Tanaka" 1.10}
    }

    # Megalodon world-boss event state: nick -> expiry timestamp of an active
    # sighting. Ocean-only, extremely rare, and the toughest catch in the game.
    variable megalodon_pending
    variable megalodon_chance 0.0015
    variable megalodon_min_level 200
    variable megalodon_window 45
    variable megalodon_bait_cost 3

    # Optional ocean wildlife encounters. These are player-specific sightings,
    # just like Megalodon: they appear during an Open Ocean cast, cost nothing
    # to trigger, and the player may ignore them and keep fishing normally.
    # Their base money/XP rewards are exactly 2x the jumping-fish rewards.
    variable orca_pending
    variable orca_chance 0.0025
    variable orca_min_level 75
    variable orca_window 45
    variable orca_bait_cost 1
    variable orca_relic_gear_chance 0.075
    variable orca_relic_boat_chance 0.050

    variable greatwhite_pending
    variable greatwhite_chance 0.0035
    variable greatwhite_min_level 50
    variable greatwhite_window 45
    variable greatwhite_bait_cost 1
    variable greatwhite_relic_gear_chance 0.075
    variable greatwhite_relic_boat_chance 0.050
    # Boat-sink chances for wildlife/boss encounters, rolled only when the
    # player chooses to fight (!fish orca/shark/megalodon/titanosaur), never
    # on the sighting itself. Orca/Great White are low,
    # and cannot sink Ancient-tier or better boats at all. Megalodon has a
    # fixed 15% chance no matter the boat tier and no matter the player's
    # level -- there are no exceptions. Titanosaur has a fixed 20% chance
    # regardless of boat tier.
    variable orca_sink_chance 0.05
    variable greatwhite_sink_chance 0.05
    variable megalodon_sink_chance 0.15
    variable titanosaur_sink_chance 0.20
    # Each Titanosaur Heart gem reduces boat-sink chance (from any of the
    # above sources) by a flat 10%, stacking up to 2 times (20% max
    # reduction) no matter how many hearts are actually held.
    variable titan_heart_reduction_per_stack 0.10
    variable titan_heart_max_stacks 2

    # Level-500 prehistoric ocean world boss. This is rarer than Megalodon,
    # larger, and has the best single encounter loot in the game.
    variable titanosaur_pending
    variable titanosaur_chance 0.00025
    variable titanosaur_window 60
    variable titanosaur_bait_cost 5

    # Jumping fish event state: nick -> expiry timestamp of an active
    # jump. Any location, any level, common and frequent -- a light,
    # fun bonus catch that rewards fast typing rather than gear.
    variable jump_pending
    # Random jumping-fish encounters. These are player-specific and can trigger
    # while manually casting. Set jump_chance to 0 to disable them.
    variable jump_chance 0.35
    variable jump_window 45

    # Jumping fish have a small chance to award a true Relic gear or boat drop.
    # These are bonus drops only; the normal jump reward remains intact.
    variable jump_relic_gear_chance 0.015
    variable jump_relic_boat_chance 0.010

    # Channel-wide Homerun-style live fishing encounters. These represent fish
    # actively swimming/surfacing in the channel and can be chased by anyone.
    # Manual !fish always remains available; these events never replace normal
    # fishing unless somebody actually wins the live encounter.
    variable ambient_pending
    variable ambient_timer

    # Extra controls exposed through !fishadmin config.
    # Values are intentionally conservative so a bad setting cannot create a
    # tight-loop flood.
    variable random_events_enabled 0
    variable random_jump_enabled 0
    variable random_swim_enabled 0
    variable random_jump_events_per_day 40
    variable random_swim_events_per_day 30
    variable random_jump_timeout 45
    variable random_swim_timeout 120

    # Strict allowlists for identifiers interpolated into SQL. Values are still
    # quoted separately; SQL identifiers must never come from arbitrary input.
    variable player_columns {
        money xp level fish_caught fish_sold casts rare_caught super_caught
        elite_caught legendary_caught ancient_caught relic_caught
        megalodon_caught jumpfish_caught tournament_points
        tournament_biggest location rod
        reel line tackle boat sonar jacket pants bait bait_count
        bait_uses_left dynamite beer beer_until last_catch joined owner
    }
    variable numeric_player_columns {
        money xp level fish_caught fish_sold casts rare_caught super_caught
        elite_caught legendary_caught ancient_caught relic_caught
        megalodon_caught jumpfish_caught tournament_points tournament_biggest
        bait_count bait_uses_left dynamite beer beer_until joined
    }

    # ------------------------- CONFIG DEFAULTS -------------------------------
    if {![info exists ::fishing_channels]} {
        set ::fishing_channels $fishing_channels
    }
    if {![info exists ::fishing_cooldown]} {
        set ::fishing_cooldown 8
    }
    if {![info exists ::fishing_db_dir]} {
        set ::fishing_db_dir ""
    }

    set fishing_channels $::fishing_channels
    set fishing_cooldown $::fishing_cooldown
    set db_dir $::fishing_db_dir

    # --------------------------- UTILITIES ----------------------------------
    proc now {} { return [clock seconds] }

    # Money, XP and counters are 64-bit in SQLite. Every check below is
    # "wideinteger": on Tcl 8.5/8.6 plain "integer" only accepts 32-bit
    # values (up to 4,294,967,295), so past that money displayed as "$0" and
    # setp silently refused to store a player's XP -- which keeps growing
    # even at the level cap -- freezing it forever.
    proc money {n} {
        if {![string is wideinteger -strict $n]} { set n 0 }
        return [format "\$%d" $n]
    }

    proc clamp {n lo hi} {
        if {$n < $lo} { return $lo }
        if {$n > $hi} { return $hi }
        return $n
    }

    proc rand {n} {
        if {$n <= 1} { return 0 }
        return [expr {int(rand() * $n)}]
    }

    proc chance {p} {
        return [expr {rand() < $p}]
    }

    proc choose {lst} {
        if {[llength $lst] == 0} { return "" }
        return [lindex $lst [rand [llength $lst]]]
    }

    proc normalize_nick {nick} {
        set n [string tolower [string trim $nick]]
        # IRC nicks are short; cap defensively so a pathological argument to
        # !fishadmin give/reset or a player-name argument can't stuff an
        # arbitrarily large string into a DB text column/key.
        if {[string length $n] > 64} {
            set n [string range $n 0 63]
        }
        return $n
    }

    proc sqlq {s} {
        return [string map {' ''} $s]
    }

    # Splits an already-sanitized line into IRC-safe chunks on word
    # boundaries. A PRIVMSG/NOTICE line is capped at 512 bytes including the
    # prefix, command and target, so the payload has to stay well under that.
    proc wrap_lines {text {width 400}} {
        if {[string length $text] <= $width} { return [list $text] }
        set out {}
        set cur ""
        foreach word [split $text " "] {
            if {$cur eq ""} {
                set cur $word
            } elseif {[string length $cur] + 1 + [string length $word] <= $width} {
                append cur " " $word
            } else {
                lappend out $cur
                set cur $word
            }
            # A single word longer than the whole budget is hard-split rather
            # than allowed to blow the limit.
            while {[string length $cur] > $width} {
                lappend out [string range $cur 0 [expr {$width - 1}]]
                set cur [string range $cur $width end]
            }
        }
        if {$cur ne ""} { lappend out $cur }
        return $out
    }

    proc reply {target text} {
        variable output_mode
        # IRC protocol hardening: never permit CR/LF injection and keep output
        # comfortably below the 512-byte IRC line limit.
        set target [string map {"\r" "" "\n" "" "\000" "" "\001" ""} $target]
        set text [string map {"\r" " " "\n" " " "\000" "" "\001" ""} $text]
        if {$target eq ""} { return }
        # Long lines are WRAPPED across several messages instead of being
        # chopped to 400 characters and suffixed with "...". Several generated
        # lines routinely exceed that and were losing their tails outright:
        # the !fish stats stat-breakdown line, a full !fish leaderboard (10
        # entries), !fish inventory once a player accumulates drops,
        # !fish bait, and the longest !fishhelp topics. The 8000-character
        # outer bound below is only a sanity cap on pathological input.
        if {[string length $text] > 8000} {
            set text [string range $text 0 7999]
        }
        foreach line [wrap_lines $text 400] {
            if {$output_mode eq "notice"} {
                puthelp "NOTICE $target :$line"
            } else {
                puthelp "PRIVMSG $target :$line"
            }
        }
    }

    # Resolves where a PERSONAL command response should go: the channel it
    # was triggered from, or the player's nick if output_mode is "msg" or
    # "notice" (a private message/notice instead of posting in-channel).
    # Never use this for broadcast/world events -- those always target the
    # channel directly.
    proc outdest {chan nick} {
        variable output_mode
        if {$output_mode eq "msg" || $output_mode eq "notice"} { return $nick }
        return $chan
    }

    proc channel_allowed {chan} {
        return [chan_enabled $chan]
    }

    proc ensure_db_dir {} {
        variable db_dir
        if {$db_dir eq ""} {
            # NOTE: this must NOT be derived from $::botnick. botnick can be
            # blank at script-load time (before the bot has registered with
            # the server) and can change across reloads/nick changes, which
            # previously caused player data to split across multiple
            # directories (e.g. data/fishing/unknown/ vs data/fishing/<nick>/)
            # depending purely on load timing. Use a single fixed directory
            # name instead. Set ::fishing_db_dir before loading this script
            # if you want a different location.
            set db_dir [::datadir::dir fishing]
        }
        if {![file exists $db_dir]} {
            # An uncaught failure here (read-only parent, permissions, a file
            # in the way) propagated out of init_db, out of the "if {[init_db]}"
            # at the bottom, and aborted the entire enclosing namespace eval --
            # the script would fail to load with a raw Tcl error and none of
            # the binds would be registered. Report it and let init_db return
            # a clean 0 instead.
            if {[catch {file mkdir $db_dir} err]} {
                putlog "fishing.tcl: cannot create database directory $db_dir: $err"
                return 0
            }
        }
        return 1
    }

    # --------------------------- DATABASE -----------------------------------
    proc db_exec {sql} {
        variable db
        variable db_ready
        variable db_in_txn
        if {!$db_ready || $db eq ""} { return -code error "fishing database unavailable" }
        if {[catch {$db eval $sql} result opts]} {
            putlog "fishing.tcl: database error: $result"
            if {$db_in_txn} {
                catch {$db eval {ROLLBACK}}
                set db_in_txn 0
            }
            return -options $opts $result
        }
        return $result
    }

    proc db_begin {} {
        variable db
        variable db_ready
        variable db_in_txn
        if {!$db_ready || $db eq ""} { return -code error "fishing database unavailable" }
        if {$db_in_txn} { return -code error "nested fishing transaction" }
        if {[catch {$db eval {BEGIN IMMEDIATE}} err]} {
            return -code error $err
        }
        set db_in_txn 1
        return 1
    }

    proc db_abort {} {
        variable db
        variable db_in_txn
        if {$db_in_txn} { catch {$db eval {ROLLBACK}} }
        set db_in_txn 0
        return 1
    }

    proc db_commit {} {
        variable db
        variable db_in_txn
        if {!$db_in_txn} { return 1 }
        if {[catch {$db eval {COMMIT}} err]} {
            catch {$db eval {ROLLBACK}}
            set db_in_txn 0
            return -code error $err
        }
        set db_in_txn 0
        return 1
    }

    proc db_one {sql {default ""}} {
        variable db
        variable db_ready
        if {!$db_ready || $db eq ""} { return $default }
        set out $default
        if {[catch {
            $db eval $sql row {
                if {[info exists row(value)]} {
                    set out $row(value)
                }
            }
        } err]} {
            putlog "fishing.tcl: database query error: $err"
            return $default
        }
        return $out
    }

    # --------------------- SETTINGS / PER-CHANNEL SCOPING --------------------
    # Backed by the settings/channels tables created in init_db -- see the
    # comment on those CREATE TABLEs for why this must be the database and
    # not an in-memory (even guarded) namespace variable.
    proc setting_get {key default} {
        return [db_one "SELECT value FROM settings WHERE key='[sqlq $key]' LIMIT 1" $default]
    }

    proc setting_set {key value} {
        db_exec "INSERT OR IGNORE INTO settings(key,value) VALUES('[sqlq $key]','[sqlq $value]')"
        db_exec "UPDATE settings SET value='[sqlq $value]' WHERE key='[sqlq $key]'"
    }

    proc chan_enabled_default_get {} {
        return [expr {[setting_get chan_enabled_default 1] ? 1 : 0}]
    }

    proc chan_set_row {chan enabled} {
        set c [string tolower $chan]
        set v [expr {$enabled ? 1 : 0}]
        db_exec "INSERT OR IGNORE INTO channels(chan,enabled) VALUES('[sqlq $c]',$v)"
        db_exec "UPDATE channels SET enabled=$v WHERE chan='[sqlq $c]'"
    }

    # The real, live per-channel resolver -- everything that used to consult
    # channel_allowed still does (it's now a thin wrapper around this), so
    # every existing call site picks this up automatically.
    proc chan_enabled {chan} {
        variable db_ready
        # Fail OPEN if the database itself isn't up: every game command is
        # already a no-op without it (db_exec/db_one guard on db_ready), so
        # refusing here too would just silently swallow the more useful
        # "the fishing database is unavailable" errors those paths already
        # produce, and would make the per-channel switch itself unusable to
        # fix while the DB is down.
        if {!$db_ready} { return 1 }
        set row [db_one "SELECT enabled AS value FROM channels WHERE chan='[sqlq [string tolower $chan]]' LIMIT 1" ""]
        if {$row eq ""} { return [chan_enabled_default_get] }
        return $row
    }

    # Applies any persisted !fishadmin config settings over the compiled-in
    # defaults declared above. Must be called on every load (including every
    # rehash, not just the very first load) -- see the settings/channels
    # CREATE TABLE comment in init_db for why these variables can never be
    # trusted to just keep their in-memory value across a rehash here.
    proc load_persisted_config {} {
        variable random_events_enabled
        variable random_jump_enabled
        variable random_swim_enabled
        variable random_jump_events_per_day
        variable random_swim_events_per_day
        variable random_jump_timeout
        variable random_swim_timeout
        variable jump_chance
        variable jump_window
        variable output_mode

        set random_events_enabled      [setting_get random_events_enabled      $random_events_enabled]
        set random_jump_enabled        [setting_get random_jump_enabled        $random_jump_enabled]
        set random_swim_enabled        [setting_get random_swim_enabled        $random_swim_enabled]
        set random_jump_events_per_day [setting_get random_jump_events_per_day $random_jump_events_per_day]
        set random_swim_events_per_day [setting_get random_swim_events_per_day $random_swim_events_per_day]
        set random_jump_timeout        [setting_get random_jump_timeout        $random_jump_timeout]
        set random_swim_timeout        [setting_get random_swim_timeout        $random_swim_timeout]
        set jump_chance                [setting_get jump_chance                $jump_chance]
        set jump_window                [setting_get jump_window                $jump_window]
        set output_mode                [setting_get output_mode                $output_mode]
    }

    # One-time migration from the old, compile-time-only $fishing_channels
    # allowlist (set via "set fishing_channels {...}" before sourcing) to the
    # real, persistent, runtime-editable per-channel scoping in the
    # channels/settings tables. Guarded by the "chan_migrated" settings row
    # so it only ever runs once, ever -- even across a full bot restart, not
    # just a rehash. After this first run, $fishing_channels is never
    # consulted again; use "!fishadmin chans" instead.
    proc migrate_chan_allowlist {} {
        variable fishing_channels
        if {[setting_get chan_migrated ""] ne ""} { return }
        if {[llength $fishing_channels] == 0} {
            setting_set chan_enabled_default 1
        } else {
            setting_set chan_enabled_default 0
            foreach c $fishing_channels { chan_set_row $c 1 }
        }
        setting_set chan_migrated 1
    }

    proc init_db {} {
        variable db
        variable db_file
        variable db_dir
        variable db_ready

        if {[catch {package require sqlite3} err]} {
            putlog "fishing.tcl: sqlite3 package is required: $err"
            return 0
        }

        if {![ensure_db_dir]} { return 0 }
        set db_file [file join $db_dir fishing.sqlite3]

        # Defensive close in case a partial prior load left a handle behind.
        if {[llength [info commands ::fishing::fishing_db]]} {
            catch {::fishing::fishing_db close}
        }
        if {[catch {sqlite3 ::fishing::fishing_db $db_file} err]} {
            putlog "fishing.tcl: cannot open database $db_file: $err"
            return 0
        }
        set db ::fishing::fishing_db
        set db_ready 1
        catch {$db timeout 3000}

        if {[catch {db_exec {
            PRAGMA journal_mode=WAL;
            PRAGMA synchronous=NORMAL;
            CREATE TABLE IF NOT EXISTS players (
                nick TEXT PRIMARY KEY,
                money INTEGER NOT NULL DEFAULT 250,
                xp INTEGER NOT NULL DEFAULT 0,
                level INTEGER NOT NULL DEFAULT 1,
                fish_caught INTEGER NOT NULL DEFAULT 0,
                fish_sold INTEGER NOT NULL DEFAULT 0,
                casts INTEGER NOT NULL DEFAULT 0,
                rare_caught INTEGER NOT NULL DEFAULT 0,
                super_caught INTEGER NOT NULL DEFAULT 0,
                elite_caught INTEGER NOT NULL DEFAULT 0,
                legendary_caught INTEGER NOT NULL DEFAULT 0,
                ancient_caught INTEGER NOT NULL DEFAULT 0,
                relic_caught INTEGER NOT NULL DEFAULT 0,
                tournament_points INTEGER NOT NULL DEFAULT 0,
                tournament_biggest REAL NOT NULL DEFAULT 0,
                location TEXT NOT NULL DEFAULT 'river',
                rod TEXT NOT NULL DEFAULT 'Rookie Rod',
                reel TEXT NOT NULL DEFAULT 'Rookie Reel',
                line TEXT NOT NULL DEFAULT 'Rookie Line',
                tackle TEXT NOT NULL DEFAULT 'Rookie Tackle',
                boat TEXT NOT NULL DEFAULT 'Shore',
                sonar TEXT NOT NULL DEFAULT 'None',
                jacket TEXT NOT NULL DEFAULT 'None',
                pants TEXT NOT NULL DEFAULT 'None',
                bait TEXT NOT NULL DEFAULT 'Worm',
                bait_count INTEGER NOT NULL DEFAULT 10,
                bait_uses_left INTEGER NOT NULL DEFAULT 0,
                dynamite INTEGER NOT NULL DEFAULT 0,
                beer INTEGER NOT NULL DEFAULT 0,
                beer_until INTEGER NOT NULL DEFAULT 0,
                owner TEXT NOT NULL DEFAULT '',
                last_catch TEXT NOT NULL DEFAULT '',
                joined INTEGER NOT NULL DEFAULT 0
            );

            CREATE TABLE IF NOT EXISTS catches (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                nick TEXT NOT NULL,
                fish TEXT NOT NULL,
                rarity TEXT NOT NULL,
                location TEXT NOT NULL,
                weight REAL NOT NULL,
                value INTEGER NOT NULL,
                xp INTEGER NOT NULL,
                ts INTEGER NOT NULL,
                month TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS inventory (
                nick TEXT NOT NULL,
                item TEXT NOT NULL,
                qty INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY (nick,item)
            );

            CREATE TABLE IF NOT EXISTS tournament (
                month TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                points INTEGER NOT NULL DEFAULT 0,
                winner TEXT NOT NULL DEFAULT '',
                prize INTEGER NOT NULL DEFAULT 0
            );

            -- Persisted !fishadmin config settings (see load_persisted_config)
            -- and per-channel on/off scoping (see chan_enabled/admin_chans).
            -- Both need to survive a .rehash, which this script's own
            -- teardown block (top of this file) handles by destroying and
            -- rebuilding the ENTIRE ::fishing namespace -- so an in-memory
            -- variable, even a guarded one, cannot be the source of truth
            -- for anything an admin changes at runtime. The database
            -- connection is the one thing that survives that teardown.
            CREATE TABLE IF NOT EXISTS settings (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS channels (
                chan TEXT PRIMARY KEY,
                enabled INTEGER NOT NULL
            );
        }} err]} {
            putlog "fishing.tcl: database initialization failed: $err"
            set db_ready 0
            catch {$db close}
            set db ""
            return 0
        }

        # Migrate older fishing databases without destroying player progress.
        # These run as real Tcl statements (not inside a SQL string), each
        # individually caught: duplicate-column errors are expected on
        # rehash after the first successful migration.
        catch {$db eval {ALTER TABLE players ADD COLUMN jacket TEXT NOT NULL DEFAULT 'None'}}
        catch {$db eval {ALTER TABLE players ADD COLUMN pants TEXT NOT NULL DEFAULT 'None'}}
        catch {$db eval {ALTER TABLE players ADD COLUMN megalodon_caught INTEGER NOT NULL DEFAULT 0}}
        catch {$db eval {ALTER TABLE players ADD COLUMN bait_uses_left INTEGER NOT NULL DEFAULT 0}}
        catch {$db eval {ALTER TABLE players ADD COLUMN jumpfish_caught INTEGER NOT NULL DEFAULT 0}}
        # Beer buff expiry. Used to be an in-memory array, so the buff a
        # player paid for vanished on every .rehash (the teardown deletes
        # the whole namespace) and every restart.
        catch {$db eval {ALTER TABLE players ADD COLUMN beer_until INTEGER NOT NULL DEFAULT 0}}
        # Profile owner (see profile_access): "a:<services account>" or
        # "h:<eggdrop handle>", or '' for a profile nobody has claimed yet.
        catch {$db eval {ALTER TABLE players ADD COLUMN owner TEXT NOT NULL DEFAULT ''}}

        if {[catch {db_exec {
            CREATE INDEX IF NOT EXISTS catches_nick_idx ON catches(nick);
            CREATE INDEX IF NOT EXISTS catches_month_idx ON catches(month);
            CREATE INDEX IF NOT EXISTS catches_ts_idx ON catches(ts);
            CREATE INDEX IF NOT EXISTS inventory_nick_idx ON inventory(nick);
            CREATE INDEX IF NOT EXISTS players_rank_idx ON players(level DESC,xp DESC);
        }} err]} {
            putlog "fishing.tcl: database initialization failed: $err"
            set db_ready 0
            catch {$db close}
            set db ""
            return 0
        }

        migrate_chan_allowlist
        load_persisted_config

        set ::fishing::month_key [clock format [now] -format "%Y-%m"]
        if {[finalize_old_tournaments]} {
            set ::fishing::last_finalize_month $::fishing::month_key
        }
        ensure_tournament
        db_maintenance 1
        return 1
    }

    # Periodic bounded-history cleanup. This intentionally avoids VACUUM,
    # which can take a long exclusive lock; SQLite will reuse freed pages.
    proc db_maintenance {{force 0}} {
        variable db_ready
        variable db_in_txn
        variable last_db_maintenance
        variable maintenance_interval
        variable catch_history_days
        variable catch_history_max_rows
        if {!$db_ready || $db_in_txn} { return 0 }
        set t [now]
        if {!$force && ($t - $last_db_maintenance) < $maintenance_interval} { return 0 }
        set last_db_maintenance $t

        if {![string is integer -strict $catch_history_days] || $catch_history_days < 1} {
            set catch_history_days 180
        }
        if {![string is integer -strict $catch_history_max_rows] || $catch_history_max_rows < 1000} {
            set catch_history_max_rows 250000
        }
        set cutoff [expr {$t - ($catch_history_days * 86400)}]
        if {[catch {db_begin} err]} {
            putlog "fishing.tcl: maintenance could not start: $err"
            return 0
        }
        if {[catch {
            db_exec "DELETE FROM catches WHERE ts < $cutoff"
            set total [db_one "SELECT count(*) AS value FROM catches" 0]
            if {[string is integer -strict $total] && $total > $catch_history_max_rows} {
                set offset [expr {$catch_history_max_rows - 1}]
                set keep_from [db_one "SELECT id AS value FROM catches ORDER BY id DESC LIMIT 1 OFFSET $offset" 0]
                if {[string is integer -strict $keep_from] && $keep_from > 0} {
                    db_exec "DELETE FROM catches WHERE id < $keep_from"
                }
            }
            db_commit
        } err opts]} {
            catch {db_abort}
            putlog "fishing.tcl: maintenance failed: $err"
            return 0
        }
        return 1
    }

    proc ensure_player {nick} {
        set n [normalize_nick $nick]
        # Idempotent creation; avoids a read-then-write race if handlers ever
        # become re-entrant and is cheaper than an extra SELECT.
        db_exec "INSERT OR IGNORE INTO players(nick,joined) VALUES('[sqlq $n]',[now])"
    }

    proc valid_player_column {col} {
        variable player_columns
        return [expr {[lsearch -exact $player_columns $col] >= 0}]
    }

    proc numeric_player_column {col} {
        variable numeric_player_columns
        return [expr {[lsearch -exact $numeric_player_columns $col] >= 0}]
    }

    proc pval {nick col {default 0}} {
        if {![valid_player_column $col]} { return $default }
        set n [normalize_nick $nick]
        return [db_one "SELECT $col AS value FROM players WHERE nick='[sqlq $n]'" $default]
    }

    proc setp {nick col value} {
        if {![valid_player_column $col]} {
            putlog "fishing.tcl: rejected invalid player column: $col"
            return 0
        }
        set n [normalize_nick $nick]
        if {[numeric_player_column $col]} {
            # All numeric player fields except tournament_biggest are INTEGER
            # game counters. Never let Tcl's permissive double parser turn a
            # counter into a REAL/NaN/Inf value in SQLite.
            if {$col eq "tournament_biggest"} {
                if {![string is double -strict $value] || ![regexp {^[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?$} $value]} { return 0 }
            } elseif {![string is wideinteger -strict $value]} {
                return 0
            }
            db_exec "UPDATE players SET $col=$value WHERE nick='[sqlq $n]'"
        } else {
            db_exec "UPDATE players SET $col='[sqlq $value]' WHERE nick='[sqlq $n]'"
        }
        return 1
    }

    proc incp {nick col amount} {
        if {![numeric_player_column $col]} {
            putlog "fishing.tcl: rejected invalid numeric update for column: $col"
            return 0
        }
        if {$col eq "tournament_biggest"} {
            if {![string is double -strict $amount] || ![regexp {^[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?$} $amount]} {
                putlog "fishing.tcl: rejected invalid numeric update for column: $col"
                return 0
            }
        } elseif {![string is wideinteger -strict $amount]} {
            putlog "fishing.tcl: rejected non-integer update for column: $col"
            return 0
        }
        set n [normalize_nick $nick]
        # Keep counters inside SQLite's signed 64-bit integer range. The game
        # does not need values anywhere near this ceiling, but the guard keeps
        # malformed/admin input from provoking integer overflow errors.
        if {$col ne "tournament_biggest" && (abs($amount) > 9000000000000000000)} { return 0 }
        db_exec "UPDATE players SET $col=$col+($amount) WHERE nick='[sqlq $n]'"
        return 1
    }

    # --------------------------- LEVEL SYSTEM -------------------------------
    proc xp_needed {level} {
        variable max_level
        # Smoother than the old 1.62 curve: easier early/mid progression,
        # while still requiring progressively more XP at higher levels.
        if {$level >= $max_level} { return 0 }
        return [expr {max(100, round(50.0 * pow($level,1.35) + 40.0 * $level))}]
    }

    # Memoized: this is called on every XP award (every cast, every jump,
    # every encounter) and used to loop 1..level-1 recomputing pow() each
    # time -- 499 pow() calls per catch for a level-500 player, inside the
    # cast's write transaction. The curve is a pure function of the level, so
    # the running totals are cached the first time they are needed and reused
    # thereafter. Cleared automatically whenever the namespace is torn down
    # on rehash.
    variable total_xp_cache
    array set total_xp_cache {}

    proc total_xp_for_level {level} {
        variable total_xp_cache
        if {$level <= 1} { return 0 }
        if {[info exists total_xp_cache($level)]} { return $total_xp_cache($level) }
        # Extend the cache from the highest level already computed rather
        # than starting over from 1.
        set start 1
        set total 0
        for {set i [expr {$level - 1}]} {$i >= 1} {incr i -1} {
            if {[info exists total_xp_cache($i)]} {
                set start $i
                set total $total_xp_cache($i)
                break
            }
        }
        for {set i $start} {$i < $level} {incr i} {
            incr total [xp_needed $i]
            set total_xp_cache([expr {$i + 1}]) $total
        }
        return $total
    }

    # Money scales from 1.00x at level 1 to 2.50x at level 500.
    # This changes rewards, not gear prices or gear stat bonuses.
    proc level_reward_multiplier {nick} {
        variable max_level
        set lvl [pval $nick level 1]
        set progress [expr {double([clamp $lvl 1 $max_level] - 1) / double(max(1, $max_level - 1))}]
        return [expr {1.0 + 1.5 * $progress}]
    }

    # XP scales a little harder than money so the final levels don't become
    # a huge grind. Level 1 = 0% bonus, level 500 = +125% bonus.
    proc xp_level_bonus {nick} {
        variable max_level
        set lvl [pval $nick level 1]
        set progress [expr {double([clamp $lvl 1 $max_level] - 1) / double(max(1, $max_level - 1))}]
        return [expr {1.25 * $progress}]
    }

    proc tournament_reward_multiplier {nick} {
        # Tournament catches are worth 1.25x at level 1 and 2.00x at 500.
        variable max_level
        set lvl [pval $nick level 1]
        set progress [expr {double([clamp $lvl 1 $max_level] - 1) / double(max(1, $max_level - 1))}]
        return [expr {1.25 + 0.75 * $progress}]
    }

    proc tier_for_level {level} {
        if {$level >= 450} { return "Relic" }
        if {$level >= 350} { return "Ancient" }
        if {$level >= 250} { return "Legendary" }
        if {$level >= 150} { return "Elite" }
        if {$level >= 80}  { return "Pro" }
        if {$level >= 35}  { return "Veteran" }
        if {$level >= 10}  { return "Novice" }
        return "Rookie"
    }

    proc add_xp {nick amount} {
        variable max_level
        ensure_player $nick
        set old [pval $nick level 1]
        if {![string is wideinteger -strict $amount] || $amount <= 0} {
            return 0
        }
        set xp [expr {[pval $nick xp 0] + $amount}]
        set lvl $old
        set threshold [total_xp_for_level $lvl]

        while {$lvl < $max_level} {
            incr threshold [xp_needed $lvl]
            if {$xp < $threshold} { break }
            incr lvl
        }

        if {$lvl > $max_level} { set lvl $max_level }
        setp $nick xp $xp
        setp $nick level $lvl
        return [expr {$lvl - $old}]
    }

    # ----------------------------- ITEMS ------------------------------------
    # tier, price, stat
    variable gear
    set gear {
        {rod "Rookie Rod" Rookie 150 4}
        {rod "Novice Rod" Novice 900 9}
        {rod "Veteran Rod" Veteran 4500 16}
        {rod "Pro Rod" Pro 18000 25}
        {rod "Elite Rod" Elite 65000 36}
        {rod "Legendary Rod" Legendary 180000 49}
        {rod "Ancient Rod" Ancient 500000 64}
        {rod "Relic Rod" Relic 1500000 82}

        {reel "Rookie Reel" Rookie 125 3}
        {reel "Novice Reel" Novice 800 7}
        {reel "Veteran Reel" Veteran 4000 13}
        {reel "Pro Reel" Pro 16000 21}
        {reel "Elite Reel" Elite 58000 30}
        {reel "Legendary Reel" Legendary 165000 42}
        {reel "Ancient Reel" Ancient 475000 56}
        {reel "Relic Reel" Relic 1400000 73}

        {line "Rookie Line" Rookie 100 2}
        {line "Novice Line" Novice 700 6}
        {line "Veteran Line" Veteran 3500 12}
        {line "Pro Line" Pro 14000 20}
        {line "Elite Line" Elite 50000 29}
        {line "Legendary Line" Legendary 145000 41}
        {line "Ancient Line" Ancient 420000 55}
        {line "Relic Line" Relic 1250000 70}

        {tackle "Rookie Tackle" Rookie 100 2}
        {tackle "Novice Tackle" Novice 650 6}
        {tackle "Veteran Tackle" Veteran 3200 11}
        {tackle "Pro Tackle" Pro 13000 19}
        {tackle "Elite Tackle" Elite 48000 28}
        {tackle "Legendary Tackle" Legendary 135000 40}
        {tackle "Ancient Tackle" Ancient 390000 54}
        {tackle "Relic Tackle" Relic 1150000 69}
    }

    variable boats
    set boats {
        {boat "Shore" Rookie 0 0}
        {boat "Jon Boat" Novice 3500 5}
        {boat "Bass Boat" Veteran 18000 12}
        {boat "Deep Lake Cruiser" Pro 55000 22}
        {boat "Great Lakes Charter" Elite 160000 35}
        {boat "Offshore Sportfisher" Legendary 450000 52}
        {boat "Ocean Explorer" Ancient 1200000 72}
        {boat "Relic Deepwater" Relic 3500000 95}
    }

    variable sonars
    set sonars {
        {sonar "None" Rookie 0 0}
        {sonar "Basic Sonar" Novice 2500 5}
        {sonar "Lake Sonar" Veteran 12000 11}
        {sonar "Pro CHIRP Sonar" Pro 45000 20}
        {sonar "Elite Imaging Sonar" Elite 125000 31}
        {sonar "Legendary 3D Sonar" Legendary 350000 45}
        {sonar "Ancient Deep Scanner" Ancient 900000 63}
        {sonar "Relic Fish Finder" Relic 2800000 85}
    }

    variable baits
    set baits {
        {Worm 8 10}
        {Minnow 18 18}
        {Leech 25 22}
        {Shad 35 27}
        {Squid 45 30}
        {Shrimp 55 33}
        {{Cut Bait} 70 38}
        {{Premium Jig} 100 44}
        {{Deepwater Lure} 180 55}
        {{Relic Lure} 400 70}
    }

    # Fish format:
    # {name water habitat minlevel minweight maxweight basevalue basexp rarity}
    # Clothing increases the amount of bait a player can carry.
    # Format: {kind name tier price stat capacity_bonus}
    variable clothing
    set clothing {
        {jacket "Rookie Fishing Jacket" Rookie 300 0 5}
        {jacket "Novice Fishing Jacket" Novice 1800 0 10}
        {jacket "Veteran Fishing Jacket" Veteran 7000 0 20}
        {jacket "Pro Fishing Jacket" Pro 25000 0 35}
        {jacket "Elite Fishing Jacket" Elite 90000 0 55}
        {jacket "Legendary Fishing Jacket" Legendary 240000 0 80}
        {jacket "Ancient Fishing Jacket" Ancient 700000 0 110}
        {jacket "Relic Fishing Jacket" Relic 1800000 0 150}

        {pants "Rookie Fishing Pants" Rookie 250 0 5}
        {pants "Novice Fishing Pants" Novice 1500 0 10}
        {pants "Veteran Fishing Pants" Veteran 6000 0 20}
        {pants "Pro Fishing Pants" Pro 22000 0 35}
        {pants "Elite Fishing Pants" Elite 80000 0 55}
        {pants "Legendary Fishing Pants" Legendary 220000 0 80}
        {pants "Ancient Fishing Pants" Ancient 650000 0 110}
        {pants "Relic Fishing Pants" Relic 1700000 0 150}
    }

    variable fish
    set fish {
        {"Rock Bass" fresh river 1 0.3 3.0 28 40 common}
        {"Creek Chub" fresh river 1 0.1 1.0 14 20 common}
        {"Common Carp" fresh river 2 1.0 12.0 34 52 common}
        {"Channel Catfish" fresh river 3 1.0 18.0 48 75 common}
        {"Smallmouth Bass" fresh river 8 0.5 7.0 70 120 common}
        {"River Gar" fresh river 45 8.0 40.0 480 760 rare}
        {"Flathead Catfish" fresh river 40 15.0 60.0 550 850 rare}
        {"White Sturgeon" fresh river 60 20.0 100.0 900 1400 rare}
        {"Giant River Catfish" fresh river 75 40.0 95.0 3200 4800 super}
        {"River Serpent Eel" fresh river 150 60.0 140.0 12500 17000 elite}
        {"Ancient Sturgeon" fresh river 190 70.0 180.0 22000 28000 legendary}
        {"Riverking Behemoth" fresh river 310 130.0 280.0 92000 118000 ancient}
        {"Relic River Wyrm" fresh river 450 260.0 560.0 260000 330000 relic}

        {"Bluegill" fresh lake 1 0.2 1.5 18 28 common}
        {"Pumpkinseed Sunfish" fresh lake 1 0.1 1.0 15 22 common}
        {"Yellow Perch" fresh lake 1 0.3 2.5 24 35 common}
        {"Black Crappie" fresh lake 2 0.2 2.0 22 32 common}
        {"Chain Pickerel" fresh lake 12 1.0 6.0 95 155 rare}
        {"Bowfin" fresh lake 18 2.0 10.0 130 210 rare}
        {"Lake Monster Bass" fresh lake 55 15.0 35.0 2600 3900 super}
        {"Emerald Pike" fresh lake 130 30.0 65.0 10500 14500 elite}
        {"Glacier Muskellunge" fresh lake 240 70.0 150.0 42000 55000 legendary}
        {"Frostbound Leviathan" fresh lake 320 140.0 300.0 100000 130000 ancient}
        {"Relic Lake Wraith" fresh lake 460 300.0 650.0 280000 360000 relic}

        {"Spotted Bass" fresh biglake 6 0.5 8.0 65 100 common}
        {"Freshwater Drum" fresh biglake 9 1.0 12.0 60 95 common}
        {"Largemouth Bass" fresh biglake 10 0.8 14.0 95 150 common}
        {"Northern Pike" fresh biglake 18 2.0 25.0 150 260 common}
        {"Silver Redhorse" fresh biglake 32 4.0 20.0 340 540 rare}
        {"Longnose Gar" fresh biglake 28 5.0 30.0 380 600 rare}
        {"Trophy Pike" fresh biglake 65 25.0 55.0 4200 6200 super}
        {"Golden Muskie" fresh biglake 145 45.0 100.0 12500 17500 elite}
        {"Storm Pike" fresh biglake 230 60.0 120.0 30000 38000 legendary}
        {"Tempest Leviathan" fresh biglake 330 160.0 340.0 105000 135000 ancient}
        {"Relic Storm King" fresh biglake 465 320.0 700.0 300000 380000 relic}

        {"Whitefish" fresh greatlakes 12 0.5 6.0 80 130 common}
        {"Coho Salmon" fresh greatlakes 20 2.0 10.0 160 260 common}
        {"Walleye" fresh greatlakes 15 1.0 18.0 125 210 common}
        {"Lake Trout" fresh greatlakes 22 2.0 35.0 190 330 common}
        {"Muskellunge" fresh greatlakes 30 5.0 55.0 400 650 rare}
        {"Steelhead" fresh greatlakes 32 2.0 25.0 350 575 rare}
        {"Lake Sturgeon" fresh greatlakes 45 10.0 80.0 650 900 rare}
        {"Titan Muskie" fresh greatlakes 70 35.0 70.0 2500 3800 super}
        {"Great Lakes Leviathan" fresh greatlakes 110 60.0 130.0 6500 9000 super}
        {"Golden Walleye" fresh greatlakes 90 8.0 25.0 5000 8000 elite}
        {"Ghost Muskie" fresh greatlakes 140 40.0 90.0 11000 15000 elite}
        {"King Walleye" fresh greatlakes 260 60.0 150.0 45000 58000 legendary}
        {"Great Lakes Ancient King" fresh greatlakes 340 150.0 400.0 95000 120000 ancient}
        {"Relic of the Deep Lake" fresh greatlakes 450 300.0 700.0 250000 320000 relic}

        {"Cutthroat Trout" fresh mountain 4 0.3 5.0 55 90 common}
        {"Grayling" fresh mountain 6 0.2 3.0 50 80 common}
        {"Rainbow Trout" fresh mountain 5 0.5 14.0 65 105 common}
        {"Brook Trout" fresh mountain 8 0.3 8.0 72 125 common}
        {"Golden Trout" fresh mountain 20 1.0 12.0 1200 2000 rare}
        {"Alpine Char" fresh mountain 45 2.0 15.0 620 950 rare}
        {"Rainbow Monster" fresh mountain 35 10.0 40.0 1100 1800 super}
        {"Crystal Trout" fresh mountain 80 4.0 18.0 7000 10500 super}
        {"Aurora Trout" fresh mountain 180 15.0 45.0 28000 40000 elite}
        {"Sapphire Trout" fresh mountain 260 20.0 55.0 46000 60000 legendary}
        {"Mountain Lake Serpent" fresh mountain 260 90.0 220.0 50000 65000 ancient}
        {"Elder Mountain Trout" fresh mountain 300 30.0 80.0 85000 110000 ancient}
        {"Relic Rainbow" fresh mountain 470 80.0 180.0 350000 450000 relic}

        {"Sheepshead" salt bay 4 1.0 10.0 50 80 common}
        {"Flounder" salt bay 3 0.5 12.0 40 65 common}
        {"Redfish" salt bay 5 1.0 15.0 55 85 common}
        {"Striped Bass" salt bay 8 1.0 40.0 90 150 common}
        {"Black Drum" salt bay 10 3.0 30.0 110 180 common}
        {"Cobia" salt bay 35 10.0 60.0 620 950 rare}
        {"Tarpon" salt bay 30 10.0 200.0 450 800 rare}
        {"Bay Monster Ray" salt bay 60 40.0 90.0 3400 5000 super}
        {"Phantom Tarpon" salt bay 160 80.0 220.0 14000 19000 elite}
        {"King Cobia" salt bay 260 100.0 260.0 44000 57000 legendary}
        {"Ancient Bay Leviathan" salt bay 340 200.0 420.0 95000 122000 ancient}
        {"Relic Tide Serpent" salt bay 460 350.0 750.0 270000 340000 relic}

        {"Barracuda" salt ocean 12 1.0 15.0 95 160 common}
        {"Amberjack" salt ocean 18 3.0 25.0 120 200 common}
        {"Mackerel" salt ocean 1 0.5 8.0 35 50 common}
        {"Bluefish" salt ocean 10 2.0 20.0 100 170 common}
        {"Snapper" salt ocean 15 1.0 30.0 130 220 common}
        {"Wahoo" salt ocean 25 5.0 35.0 150 250 common}
        {"Grouper" salt ocean 22 3.0 55.0 180 320 common}
        {"Opah" salt ocean 55 20.0 90.0 850 1300 rare}
        {"Sailfish" salt ocean 45 25.0 120.0 700 1200 rare}
        {"Mahi-Mahi" salt ocean 50 5.0 50.0 500 950 rare}
        {"Yellowfin Tuna" salt ocean 65 30.0 250.0 1200 1900 rare}
        {"Blue Marlin" salt ocean 90 80.0 700.0 3000 4500 rare}
        {"Swordfish" salt ocean 100 40.0 500.0 3500 5200 rare}
        {"Super Tuna" salt ocean 70 200.0 500.0 9000 13000 super}
        {"Ocean Hammer" salt ocean 110 300.0 900.0 16000 23000 super}
        {"Leviathan Marlin" salt ocean 170 500.0 1500.0 35000 50000 super}
        {"Silver Sailfish" salt ocean 120 100.0 250.0 15000 21000 elite}
        {"Phantom Marlin" salt ocean 180 500.0 1200.0 30000 42000 elite}
        {"King Tuna" salt ocean 220 500.0 1600.0 50000 70000 legendary}
        {"Abyssal Swordfish" salt ocean 280 600.0 1800.0 80000 105000 ancient}
        {"Ancient Blue Marlin" salt ocean 350 1000.0 2500.0 130000 170000 ancient}
        {"Relic Sea King" salt ocean 450 1800.0 5000.0 400000 520000 relic}
    }

    # Bonus "jumping fish" pool: caught mid-air with !fish net during a
    # jumping-fish event. Location-agnostic (can happen at any water).
    # Format: {name minlevel minweight maxweight basevalue basexp rarity}
    variable bonus_fish
    set bonus_fish {
        {"Flying Mullet" 1 0.2 1.0 40 60 common}
        {"Leaping Trout" 5 0.3 2.0 60 90 common}
        {"Acrobatic Bass" 10 0.5 3.0 90 140 common}
        {"Skipping Shad" 15 0.3 2.0 110 170 common}
        {"Silver Skipper" 20 0.5 2.5 150 220 rare}
        {"Jumping Jackfish" 40 1.0 4.0 260 380 rare}
        {"Vaulting Snook" 60 1.0 5.0 420 620 rare}
        {"Rainbow Leaper" 70 1.0 5.0 500 720 super}
        {"Comet Flyingfish" 120 2.0 8.0 1400 1900 super}
        {"Starlit Skyfin" 200 3.0 12.0 4200 5600 elite}
        {"Meteor Marlinet" 240 4.0 15.0 8000 10500 elite}
        {"Prismatic Vaulter" 300 5.0 18.0 12000 16000 legendary}
        {"Aurora Skydiver" 360 6.0 22.0 22000 28000 ancient}
        {"Relic Skybreacher" 430 10.0 30.0 60000 78000 relic}
    }

    proc item_info {kind name} {
        variable gear
        variable boats
        variable sonars
        variable clothing
        if {$kind eq "gear"} { set data $gear } \
        elseif {$kind eq "boat"} { set data $boats } \
        elseif {$kind eq "sonar"} { set data $sonars } \
        elseif {$kind eq "clothing"} { set data $clothing } \
        else { return "" }

        foreach item $data {
            if {[string equal -nocase [lindex $item 1] $name]} {
                return $item
            }
        }
        return ""
    }

    proc tier_num {tier} {
        switch -nocase -- $tier {
            Rookie {return 1}
            Novice {return 2}
            Veteran {return 3}
            Pro {return 4}
            Elite {return 5}
            Legendary {return 6}
            Ancient {return 7}
            Relic {return 8}
        }
        return 1
    }

    proc boat_tier_num {nick} {
        set info [item_info boat [pval $nick boat "Shore"]]
        if {$info eq ""} { return 1 }
        return [tier_num [lindex $info 2]]
    }

    proc highest_gear_stat {nick} {
        set total 0
        foreach kind {rod reel line tackle} {
            set name [pval $nick $kind ""]
            set info [item_info gear $name]
            if {$info ne ""} { incr total [lindex $info 4] }
        }
        set boat [item_info boat [pval $nick boat "Shore"]]
        set sonar [item_info sonar [pval $nick sonar "None"]]
        if {$boat ne ""} { incr total [lindex $boat 4] }
        if {$sonar ne ""} { incr total [lindex $sonar 4] }
        return $total
    }

    proc max_gear_tier {nick} {
        set high 1
        foreach kind {rod reel line tackle} {
            set info [item_info gear [pval $nick $kind ""]]
            if {$info ne ""} {
                set n [tier_num [lindex $info 2]]
                if {$n > $high} { set high $n }
            }
        }
        foreach pair {boat sonar} {
            set info [item_info $pair [pval $nick $pair ""]]
            if {$info ne ""} {
                set n [tier_num [lindex $info 2]]
                if {$n > $high} { set high $n }
            }
        }
        return $high
    }

    proc required_tier_for_fish {fish_level} {
        if {$fish_level >= 450} {return 8}
        if {$fish_level >= 350} {return 7}
        if {$fish_level >= 250} {return 6}
        if {$fish_level >= 150} {return 5}
        if {$fish_level >= 80}  {return 4}
        if {$fish_level >= 35}  {return 3}
        if {$fish_level >= 10}  {return 2}
        return 1
    }

    proc bait_capacity {nick} {
        set cap 10
        foreach kind {jacket pants} {
            set info [item_info clothing [pval $nick $kind "None"]]
            if {$info ne ""} {
                incr cap [lindex $info 5]
            }
        }
        return $cap
    }

    # Adds bait while respecting the carrying capacity granted by clothing,
    # and reports how many units actually fit.
    #
    # BUG FIX: nothing in the game enforced bait_capacity. Every jacket and
    # pants entry has a stat of 0 and exists PURELY for its capacity bonus
    # (a Relic Fishing Jacket costs $1,800,000 for +150 capacity), yet every
    # path that granted bait -- shop purchases, the ~22% bait drop on a
    # successful cast, and "!fishadmin give <nick> bait" -- called
    # "incp bait_count" directly with no cap. bait_capacity was computed only
    # to be printed in "!fish gear" and the bait shop header. That made the
    # entire clothing tree an expensive no-op: buying any of it changed
    # nothing about how the game played.
    proc add_bait {nick amount} {
        if {![string is wideinteger -strict $amount] || $amount <= 0} { return 0 }
        set cap [bait_capacity $nick]
        set have [pval $nick bait_count 0]
        if {![string is wideinteger -strict $have]} { set have 0 }
        if {$have >= $cap} { return 0 }
        set room [expr {$cap - $have}]
        set add [expr {$amount < $room ? $amount : $room}]
        incp $nick bait_count $add
        return $add
    }

    # ----------------------------- BAIT REUSE --------------------------------
    # Each unit of bait_count is an unopened reserve; the currently "rigged"
    # unit is tracked separately in bait_uses_left and is good for up to
    # bait_uses_per_item casts before the next reserve unit is opened.
    proc bait_uses_per_item {} { return 20 }

    proc bait_available {nick} {
        return [expr {[pval $nick bait_uses_left 0] + [pval $nick bait_count 0] * [bait_uses_per_item]}]
    }

    proc consume_bait {nick cost} {
        set uses [pval $nick bait_uses_left 0]
        set count [pval $nick bait_count 0]
        set remaining $cost
        while {$remaining > 0} {
            if {$uses <= 0} {
                if {$count <= 0} { return 0 }
                incr count -1
                set uses [bait_uses_per_item]
            }
            set take [expr {min($uses,$remaining)}]
            incr uses [expr {-$take}]
            incr remaining [expr {-$take}]
        }
        setp $nick bait_uses_left $uses
        setp $nick bait_count $count
        return 1
    }

    # --------------------------- LOCATIONS ----------------------------------
    proc location_label {loc} {
        switch -nocase -- $loc {
            river {return "River"}
            stream {return "Mountain Stream"}
            lake {return "Freshwater Lake"}
            biglake {return "Big Lake"}
            greatlakes {return "Great Lakes"}
            mountain {return "Mountain Lake"}
            bay {return "Saltwater Bay"}
            ocean {return "Open Ocean"}
        }
        return "River"
    }

    # Returns a full preposition phrase ("at a freshwater lake", "down by the
    # river", "on the lake") for the given location, instead of always using
    # a flat "at [location_label]". Used anywhere the old code said
    # "[location_phrase $loc]".
    proc location_phrase {loc} {
        switch -nocase -- $loc {
            river       {return "down by the river"}
            stream      {return "at the mountain stream"}
            lake        {return "at a freshwater lake"}
            biglake     {return "on the lake"}
            greatlakes  {return "out on the Great Lakes"}
            mountain    {return "up at the mountain lake"}
            bay         {return "down in the saltwater bay"}
            ocean       {return "out on the open ocean"}
        }
        return "at [location_label $loc]"
    }

    proc location_list {} {
        return {
            {river "River" fresh 1}
            {stream "Mountain Stream" fresh 1}
            {lake "Freshwater Lake" fresh 1}
            {biglake "Big Lake" fresh 2}
            {greatlakes "Great Lakes" fresh 3}
            {mountain "Mountain Lake" fresh 2}
            {bay "Saltwater Bay" salt 2}
            {ocean "Open Ocean" salt 3}
        }
    }

    proc location_unlock {loc} {
        foreach x [location_list] {
            if {[lindex $x 0] eq $loc} { return [lindex $x 3] }
        }
        return 1
    }

    proc location_valid {loc} {
        foreach x [location_list] {
            if {[lindex $x 0] eq $loc} { return 1 }
        }
        return 0
    }

    # Players naturally type the display name ("open ocean", "great lakes",
    # "big lake") instead of the internal single-word keyword. Map the common
    # multi-word phrasings onto their canonical location keyword so !fish
    # open ocean works the same as !fish ocean.
    proc location_alias_lookup {text} {
        switch -- $text {
            "open ocean" - "the open ocean" - "ocean" {return ocean}
            "great lakes" - "the great lakes" - "greatlakes" {return greatlakes}
            "big lake" - "the big lake" - "biglake" {return biglake}
            "mountain lake" - "the mountain lake" {return mountain}
            "mountain stream" - "the mountain stream" - "stream" {return stream}
            "freshwater lake" - "the freshwater lake" - "lake" {return lake}
            "saltwater bay" - "the saltwater bay" - "bay" {return bay}
            "river" - "the river" {return river}
        }
        return ""
    }

    # --------------------------- TOURNAMENT ---------------------------------
    proc ensure_tournament {} {
        variable month_key
        variable tournament_name

        set month_key [clock format [now] -format "%Y-%m"]
        set month_name [clock format [now] -format "%B %Y"]
        set tournament_name "The $month_name Fishing Classic"

        db_exec "INSERT OR IGNORE INTO tournament(month,name,points,winner,prize) VALUES('[sqlq $month_key]','[sqlq $tournament_name]',0,'',250000)"
    }

    proc cpu_name_hash {s} {
        # Small deterministic string hash (djb2-style), used only to derive
        # CPU scores on the fly -- never stored, never read back from disk.
        set h 5381
        foreach c [split $s ""] {
            set h [expr {(($h << 5) + $h + [scan $c %c]) & 0xFFFFFFFF}]
        }
        return $h
    }

    proc cpu_tournament_entries {} {
        variable cpu_fishermen
        variable month_key
        set out {}
        foreach entry $cpu_fishermen {
            set name [lindex $entry 0]
            set skill [lindex $entry 1]
            set h [cpu_name_hash "$name|$month_key"]
            # Points/weight are pure functions of (name, skill, month) --
            # recomputed every call, never written anywhere. Same inputs
            # always give the same result within a month; a new month
            # naturally reshuffles them since month_key changes.
            set base [expr {($h % 400)}]
            set points [expr {int(80 + $base * $skill)}]
            set biggest [expr {round((5.0 + (($h / 400) % 350) / 10.0) * $skill * 10.0) / 10.0}]
            lappend out [list $name $points $biggest]
        }
        return $out
    }

    proc tournament_top {} {
        variable db
        variable db_ready
        set rows {}
        if {$db_ready} {
            $db eval {SELECT nick,tournament_points,tournament_biggest FROM players WHERE tournament_points>0 ORDER BY tournament_points DESC,tournament_biggest DESC LIMIT 5} r {
                lappend rows [list $r(nick) $r(tournament_points) $r(tournament_biggest)]
            }
        }
        foreach cpu [cpu_tournament_entries] {
            lappend rows [list "[lindex $cpu 0] (CPU)" [lindex $cpu 1] [lindex $cpu 2]]
        }
        set rows [lsort -command tournament_row_cmp $rows]
        return [lrange $rows 0 4]
    }

    proc tournament_row_cmp {a b} {
        set ap [lindex $a 1]
        set bp [lindex $b 1]
        if {$ap != $bp} { return [expr {$bp - $ap}] }
        set aw [lindex $a 2]
        set bw [lindex $b 2]
        if {$aw > $bw} { return -1 }
        if {$aw < $bw} { return 1 }
        return 0
    }

    # Returns 1 if finalization is in a settled state (either an old
    # tournament was successfully finalized, or there was nothing to do),
    # and 0 if it hit an error and should be retried. Callers use the
    # return value to decide whether to advance their "already handled"
    # tracker -- see the caller in `command` for why that matters.
    proc finalize_old_tournaments {} {
        variable month_key
        variable db
        variable db_ready
        if {!$db_ready} { return 0 }

        # Finalization must be atomic. Previously the prize could be credited
        # before the tournament row was marked finished; a crash/rehash in
        # between could award the same monthly prize again on next load.
        if {[catch {db_begin} err]} {
            putlog "fishing.tcl: tournament finalization could not start: $err"
            return 0
        }
        set ok 0
        if {[catch {
            set old_month [db_one "SELECT month AS value FROM tournament WHERE month<'[sqlq $month_key]' AND winner='' ORDER BY month DESC LIMIT 1" ""]
            if {$old_month eq ""} {
                db_commit
                set ok 1
            } else {
                set winner ""
                set points 0
                $db eval {SELECT nick,tournament_points FROM players WHERE tournament_points>0 ORDER BY tournament_points DESC,tournament_biggest DESC LIMIT 1} r {
                    set winner $r(nick)
                    set points $r(tournament_points)
                }
                if {$winner ne ""} {
                    set prize [db_one "SELECT prize AS value FROM tournament WHERE month='[sqlq $old_month]'" 250000]
                    if {![string is wideinteger -strict $prize] || $prize < 1} { set prize 250000 }
                    set prize [expr {round($prize * [level_reward_multiplier $winner])}]
                    incp $winner money $prize
                    db_exec "UPDATE tournament SET winner='[sqlq $winner]',points=$points WHERE month='[sqlq $old_month]' AND winner=''"
                    putlog "fishing.tcl: finalized $old_month tournament; winner=$winner prize=$prize"
                } else {
                    db_exec "UPDATE tournament SET winner='(no winner)',points=0 WHERE month='[sqlq $old_month]' AND winner=''"
                }
                # Any OLDER month still open (a missed rollover, an earlier
                # failed finalize) used to stay open and be "won" at a later
                # rollover by whoever led the then-current month -- paying a
                # second monthly prize. Points are reset below, so nobody's
                # standings can belong to those months any more.
                db_exec "UPDATE tournament SET winner='(no winner)',points=0 WHERE month<'[sqlq $old_month]' AND winner=''"
                db_exec {UPDATE players SET tournament_points=0,tournament_biggest=0}
                db_commit
                set ok 1
            }
        } err opts]} {
            catch {db_abort}
            putlog "fishing.tcl: tournament finalization failed: $err"
            if {[dict exists $opts -errorinfo]} {
                putlog "fishing.tcl: tournament finalization errorinfo: [dict get $opts -errorinfo]"
            }
            return 0
        }
        return $ok
    }

    # --------------------------- FISH SELECTION -----------------------------
    proc fish_matches_location {row loc} {
        set water [lindex $row 1]
        set habitat [lindex $row 2]
        if {$loc eq "stream"} { set loc "mountain" }

        switch -- $loc {
            river {
                return [expr {$habitat eq "river" || ($habitat eq "lake" && $water eq "fresh")}]
            }
            lake {
                return [expr {$habitat eq "lake" || $habitat eq "biglake"}]
            }
            biglake {
                return [expr {$habitat eq "biglake" || $habitat eq "lake"}]
            }
            greatlakes {
                return [expr {$habitat eq "greatlakes" || $habitat eq "biglake"}]
            }
            mountain {
                return [expr {$habitat eq "mountain"}]
            }
            bay {
                return [expr {$water eq "salt" && $habitat eq "bay"}]
            }
            ocean {
                return [expr {$water eq "salt" && ($habitat eq "ocean" || $habitat eq "bay")}]
            }
        }
        return 0
    }

    proc rarity_multiplier {rarity} {
        switch -nocase -- $rarity {
            common {return 1.0}
            rare {return 1.9}
            super {return 3.5}
            elite {return 7.0}
            legendary {return 14.0}
            ancient {return 30.0}
            relic {return 75.0}
        }
        return 1.0
    }

    proc choose_rarity {nick} {
        # Tackle Box (gear + level) raises the odds of a better fish; Luck
        # (level trickle + beer + Megalodon Tooth) stacks on top of it.
        # Gear intentionally does not feed Luck directly -- see stat_luck.
        set luck [expr {[stat_tacklebox $nick] + [stat_luck $nick]}]

        if {[chance [expr {$::fishing::relic_chance * (1.0 + $luck)}]]} {return relic}
        if {[chance [expr {$::fishing::ancient_chance * (1.0 + $luck)}]]} {return ancient}
        if {[chance [expr {$::fishing::legendary_chance * (1.0 + $luck)}]]} {return legendary}
        if {[chance [expr {$::fishing::elite_chance * (1.0 + $luck)}]]} {return elite}
        if {[chance [expr {$::fishing::super_chance * (1.0 + $luck)}]]} {return super}
        if {[chance [expr {$::fishing::rare_chance * (1.0 + $luck)}]]} {return rare}
        return common
    }

    proc choose_fish {nick loc rarity} {
        variable fish
        set lvl [pval $nick level 1]
        set pool {}

        foreach row $fish {
            set frarity [lindex $row 8]
            set minlvl [lindex $row 3]
            if {$frarity ne $rarity} {continue}
            if {$minlvl > $lvl + 55} {continue}
            if {![fish_matches_location $row $loc]} {continue}

            # Higher-level fish become increasingly available as the player grows.
            set weight 1.0
            if {$minlvl > $lvl} {
                set weight [expr {max(0.08, 1.0 - (($minlvl-$lvl) / 60.0))}]
            } elseif {$minlvl < $lvl} {
                set weight [expr {max(0.25, 1.0 - (($lvl-$minlvl) / 500.0))}]
            }
            lappend pool [list $row $weight]
        }

        if {[llength $pool] == 0} {
            foreach row $fish {
                if {[lindex $row 8] eq "common" && [fish_matches_location $row $loc]} {
                    lappend pool [list $row 1.0]
                }
            }
        }

        if {[llength $pool] == 0} {return ""}
        set total 0.0
        foreach p $pool {set total [expr {$total + [lindex $p 1]}]}
        set pick [expr {rand() * $total}]
        foreach p $pool {
            set pick [expr {$pick - [lindex $p 1]}]
            if {$pick <= 0} {return [lindex $p 0]}
        }
        return [lindex [lindex $pool end] 0]
    }

    # --------------------------- FISH ACTION --------------------------------
    proc prune_runtime_state {} {
        variable last_state_prune
        variable last_fish
        variable megalodon_pending
        variable titanosaur_pending
        variable jump_pending
        # LEAK FIX: orca_pending and greatwhite_pending were the only two
        # player-keyed sighting arrays this prune never touched. Every Open
        # Ocean cast that rolled an Orca or Great White sighting added one
        # entry keyed by nick, and nothing anywhere removed it unless that
        # exact player later ran !fish orca / !fish shark (orca_clear /
        # greatwhite_clear) or cast again while it was still live. A sighting
        # that simply expired -- the common case, since engaging is optional
        # and the window is only 45s -- left its entry behind permanently.
        # On a busy channel that grew by one entry per distinct nick per
        # ignored sighting for the life of the process, and neither the
        # time-based prune below nor the max_state_entries backstop could
        # ever reclaim them.
        variable orca_pending
        variable greatwhite_pending
        variable fishing_cooldown
        # Backstop cap: these arrays should stay roughly the size of the
        # active player base (one entry per distinct recent nick), but if
        # something pathological (e.g. a nick-flooding attack) inflates one
        # far beyond that, drop it rather than let it grow unbounded. The
        # time-based prune below is the normal path; this is just a floor.
        variable max_state_entries 5000
        set t [now]
        if {$t - $last_state_prune < 300} { return }
        set last_state_prune $t
        foreach n [array names last_fish] {
            if {$last_fish($n) + $fishing_cooldown <= $t} { unset last_fish($n) }
        }
        variable last_cmd
        variable command_cooldown
        foreach n [array names last_cmd] {
            if {$last_cmd($n) + $command_cooldown <= $t} { unset last_cmd($n) }
        }
        if {[array size last_cmd] > $max_state_entries} { array unset last_cmd }
        foreach n [array names megalodon_pending] {
            if {$megalodon_pending($n) <= $t} { unset megalodon_pending($n) }
        }
        # Titanosaur sightings are player-keyed too; prune expired entries so
        # abandoned/expired boss prompts cannot accumulate indefinitely.
        foreach n [array names titanosaur_pending] {
            if {$titanosaur_pending($n) <= $t} { unset titanosaur_pending($n) }
        }
        foreach n [array names jump_pending] {
            if {$jump_pending($n) <= $t} { unset jump_pending($n) }
        }
        foreach n [array names orca_pending] {
            if {$orca_pending($n) <= $t} { unset orca_pending($n) }
        }
        foreach n [array names greatwhite_pending] {
            if {$greatwhite_pending($n) <= $t} { unset greatwhite_pending($n) }
        }
        # Written out literally rather than looped over a substituted array
        # name: "array unset" on a name that arrives through a variable is
        # exactly the form that has historically misbehaved around namespace
        # variable-table cleanup, and there is nothing to gain by risking it
        # for six fixed names.
        if {[array size last_fish] > $max_state_entries} { array unset last_fish }
        if {[array size megalodon_pending] > $max_state_entries} { array unset megalodon_pending }
        if {[array size titanosaur_pending] > $max_state_entries} { array unset titanosaur_pending }
        if {[array size jump_pending] > $max_state_entries} { array unset jump_pending }
        if {[array size orca_pending] > $max_state_entries} { array unset orca_pending }
        if {[array size greatwhite_pending] > $max_state_entries} { array unset greatwhite_pending }
    }

    # --------------------- LIVE CHANNEL ENCOUNTERS ---------------------------
    # Homerun-style: one spontaneous event appears in the channel, anyone can
    # react, first player to land it wins, or it expires.
    proc ambient_active {chan} {
        variable ambient_pending
        if {![info exists ambient_pending($chan)]} { return 0 }
        if {[lindex $ambient_pending($chan) 0] <= [now]} {
            ambient_expire $chan
            return 0
        }
        return 1
    }

    proc ambient_expire {chan} {
        variable ambient_pending
        variable ambient_timer
        catch {unset ambient_pending($chan)}
        if {[info exists ambient_timer($chan)]} {
            catch {killutimer $ambient_timer($chan)}
            unset ambient_timer($chan)
        }
    }

    proc ambient_rarity {} {
        set roll [expr {rand() * 1000.0}]
        if {$roll < 2.0}   { return legendary }
        if {$roll < 12.0}  { return elite }
        if {$roll < 42.0}  { return super }
        if {$roll < 172.0} { return rare }
        return common
    }

    proc ambient_event_location {} {
        return [choose {river lake biglake greatlakes mountain bay ocean}]
    }

    proc ambient_spawn {chan} {
        variable ambient_pending
        variable ambient_timer
        variable random_swim_timeout
        if {[ambient_active $chan]} { return 0 }
        set loc [ambient_event_location]
        set rarity [ambient_rarity]
        set ambient_pending($chan) [list [expr {[now] + $random_swim_timeout}] $rarity $loc]

        # The advertised window is read from random_swim_timeout rather than
        # hardcoded. These lines all said "45s" while the actual timeout has
        # a default of 120s and is admin-tunable from 5-300 via
        # "!fishadmin config swimtimeout", so the countdown players were told
        # was simply wrong at every setting except exactly 45.
        set secs $random_swim_timeout
        switch -nocase -- $rarity {
            common {
                set msg "\002FISH ON!\002 Fish are jumping [location_phrase $loc]! Type !fish cast to make the catch -- first fisher gets it, ${secs}s!"
            }
            rare {
                set msg "\002RARE ENCOUNTER!\002 A rare fish is tearing up the water [location_phrase $loc]! Type !fish cast if you're going for it -- ${secs}s!"
            }
            super {
                set msg "\002BIG ENCOUNTER!\002 Something seriously heavy is moving [location_phrase $loc]! Type !fish cast to try for the catch -- ${secs}s!"
            }
            elite {
                set msg "\002ELITE FISH SIGHTED!\002 An elite fish just surfaced [location_phrase $loc]! Type !fish cast to take the shot -- ${secs}s!"
            }
            legendary {
                set msg "\002LEGENDARY SIGHTING!\002 A legendary fish has surfaced [location_phrase $loc]! Type !fish cast to chase it -- ${secs}s!"
            }
            default {
                # Unreachable via ambient_rarity, but a switch with no default
                # would leave $msg unset and throw on the reply below if that
                # table ever gains a rarity.
                set msg "\002FISH ON!\002 Something is moving [location_phrase $loc]! Type !fish cast to make the catch -- ${secs}s!"
            }
        }
        reply $chan $msg
        set ambient_timer($chan) [utimer $random_swim_timeout [list ::fishing::ambient_expire_message $chan]]
        return 1
    }

    proc ambient_expire_message {chan} {
        variable ambient_pending
        variable ambient_timer
        catch {unset ambient_timer($chan)}
        if {![info exists ambient_pending($chan)]} { return }
        if {[lindex $ambient_pending($chan) 0] > [now]} { return }
        set loc [lindex $ambient_pending($chan) 2]
        set rarity [lindex $ambient_pending($chan) 1]
        unset ambient_pending($chan)
        reply $chan "\002ENCOUNTER OVER.\002 The [string totitle $rarity] fish [location_phrase $loc] slipped back into the water. Nobody landed it."
    }

    # $chan MUST be the real channel the encounter spawned in -- ambient_pending
    # is keyed by channel. $target is where this player's reply goes, which is
    # the same thing only while output_mode is "channel"; under "notice"/"msg"
    # outdest returns the player's NICK. do_fish used to pass its $target here,
    # so with either of those modes configured the lookup was done against a
    # nick key that ambient_spawn never writes: live swimming encounters became
    # permanently unwinnable and always timed out. Both are now passed
    # separately.
    proc ambient_try_catch {nick chan target loc} {
        variable ambient_pending
        variable ambient_timer
        variable last_fish
        if {![ambient_active $chan]} { return 0 }

        set event $ambient_pending($chan)
        set rarity [lindex $event 1]
        set eventloc [lindex $event 2]
        if {$loc ne $eventloc} {
            # Player isn't where the live encounter is happening. Don't block
            # their cast or force them to travel -- just skip the ambient
            # encounter entirely and let do_fish fall through to a normal
            # cast wherever they currently are.
            return 0
        }

        # Consume the shared event before doing any database work. This makes
        # the encounter atomic from the channel's point of view: one winner.
        catch {unset ambient_pending($chan)}
        if {[info exists ambient_timer($chan)]} {
            catch {killutimer $ambient_timer($chan)}
            unset ambient_timer($chan)
        }

        ensure_player $nick
        set n [normalize_nick $nick]
        if {[catch {db_begin} err]} {
            reply $target "$nick: the encounter got away while the database was busy. Try a normal cast."
            putlog "fishing.tcl: ambient encounter transaction begin failed for $n: $err"
            return 1
        }
        # Defense-in-depth: fish_cmd already aborts any open transaction on
        # an uncaught error, but guard locally too so this function stays
        # safe even if ever called from a path that doesn't go through
        # fish_cmd's outer catch.
        set __code [catch {
        db_exec "UPDATE players SET casts=casts+1 WHERE nick='[sqlq $n]'"

        # Pick the actual fish for the winner's level/location. The event
        # rarity is fixed, so an elite encounter can never downgrade to common.
        set row [choose_fish $nick $loc $rarity]
        if {$row eq ""} {
            db_commit
            set last_fish($n) [now]
            reply $chan "$nick reaches the spot, but the fish is already gone!"
            return 1
        }

        set fishname [lindex $row 0]
        set minw [lindex $row 4]
        set maxw [lindex $row 5]
        set weight [roll_weight $nick $minw $maxw]
        set basevalue [lindex $row 6]
        set basexp [lindex $row 7]
        set fishlevel [lindex $row 3]
        set playerlevel [pval $nick level 1]
        set power [fishing_power $nick]
        set success [expr {0.72 + min(0.18, $power / 1300.0)}]
        if {$fishlevel > $playerlevel} {
            set penalty [expr {min(0.25, ($fishlevel-$playerlevel)/150.0)}]
            set penalty [expr {$penalty * (1.0 - [stat_strength $nick] * 0.6)}]
            set success [expr {$success - $penalty}]
        }
        set success [expr {$success + [stat_drag $nick] + [stat_speed $nick] * 0.4}]
        set success [clamp $success 0.45 0.97]

        if {![chance $success]} {
            set missxp [expr {max(2, round($basexp * 0.10 * [level_reward_multiplier $nick]))}]
            add_xp $nick $missxp
            db_commit
            set last_fish($n) [now]
            reply $chan "\002$nick\002 got to the $rarity encounter first... but the $fishname broke free and vanished! +$missxp XP."
            return 1
        }

        set value [expr {round($basevalue * (0.95 + rand()*0.55) * [rarity_multiplier $rarity] * 4 * [level_reward_multiplier $nick])}]
        set xp [expr {round($basexp * (1.0 + rand()*0.50) * (1.0 + [xp_level_bonus $nick]) * 2 * [level_reward_multiplier $nick])}]
        incp $nick money $value
        incp $nick fish_caught 1
        switch -nocase -- $rarity {
            rare {incp $nick rare_caught 1}
            super {incp $nick super_caught 1}
            elite {incp $nick elite_caught 1}
            legendary {incp $nick legendary_caught 1}
        }
        set levels [add_xp $nick $xp]
        set month [clock format [now] -format "%Y-%m"]
        db_exec "INSERT INTO catches(nick,fish,rarity,location,weight,value,xp,ts,month) VALUES('[sqlq $n]','[sqlq $fishname]','[sqlq $rarity]','[sqlq $loc]',$weight,$value,$xp,[now],'[sqlq $month]')"
        set tpoints [expr {int($weight * 2.0 + $xp / 100.0 * [rarity_multiplier $rarity])}]
        if {$rarity eq "legendary"} { incr tpoints 100 }
        incp $nick tournament_points $tpoints
        if {$weight > [pval $nick tournament_biggest 0]} { setp $nick tournament_biggest $weight }
        setp $nick last_catch "$fishname|$weight|$rarity|$loc"

        set lvl [pval $nick level 1]
        set tier [tier_for_level $lvl]
        set line "\002$nick WINS THE ENCOUNTER!\002 A [string totitle $rarity] $fishname [location_phrase $loc] -- +$xp XP, [money $value]."
        if {$rarity in {rare super elite legendary}} { append line " BIG CATCH!" }
        if {$levels > 0} { append line " LEVEL UP: $lvl ($tier)!" }
        db_commit
        set last_fish($n) [now]
        reply $chan $line
        return 1
        } result opts]
        if {$__code == 0 || $__code == 2} {
            return -options $opts $result
        }
        catch {db_abort}
        return -options $opts $result
    }

    # Timer entry point. An error here (DB busy, a bad config value) used to
    # escape into Eggdrop's time-bind dispatcher once a minute, every minute.
    proc check_for_ambient {args} {
        if {[catch {check_for_ambient_once} err]} {
            putlog "fishing.tcl: random event check failed: $err"
        }
        return 0
    }

    proc check_for_ambient_once {} {
        variable random_events_enabled
        variable random_jump_enabled
        variable random_swim_enabled
        variable random_jump_events_per_day
        variable random_swim_events_per_day
        variable random_jump_timeout
        if {!$random_events_enabled} { return }
        foreach chan [channels] {
            if {![botonchan $chan] || ![channel_allowed $chan]} { continue }
            if {[ambient_active $chan]} { continue }

            # This timer fires once a minute. A value of N means roughly N
            # opportunities per 24 hours, per channel. A live swimming event
            # gets priority; otherwise a random channel member may get a
            # jumping-fish encounter.
            if {$random_swim_enabled && $random_swim_events_per_day > 0 &&
                int(rand() * 1440) + 1 <= $random_swim_events_per_day} {
                ambient_spawn $chan
                continue
            }

            if {$random_jump_enabled && $random_jump_events_per_day > 0 &&
                int(rand() * 1440) + 1 <= $random_jump_events_per_day} {
                set members {}
                foreach m [chanlist $chan] {
                    if {![string equal -nocase $m $::botnick]} {
                        lappend members $m
                    }
                }
                if {[llength $members] > 0} {
                    set winner [choose $members]
                    # Pass the window explicitly instead of mutating the
                    # shared jump_window variable, which would otherwise leak
                    # into unrelated manual-cast jump events for everyone.
                    jump_try_spawn $winner $chan [pval $winner location river] $random_jump_timeout 1
                }
            }
        }
    }

    # ------------------------- MEGALODON EVENT -------------------------------
    # A rare world-boss encounter, ocean-only. Casting in the ocean has a
    # small chance to surface a sighting instead of resolving a normal catch;
    # the bait/cast is NOT spent on a sighting. The player then has a short
    # window to either commit with "!fish megalodon" (risking their boat for
    # the best payout in the game) or just keep fishing normally, which lets
    # it swim off with no penalty.
    proc megalodon_active {nick} {
        variable megalodon_pending
        set n [normalize_nick $nick]
        if {![info exists megalodon_pending($n)]} { return 0 }
        if {$megalodon_pending($n) <= [now]} {
            unset megalodon_pending($n)
            return 0
        }
        return 1
    }

    proc megalodon_clear {nick} {
        variable megalodon_pending
        set n [normalize_nick $nick]
        catch {unset megalodon_pending($n)}
    }

    proc megalodon_try_spawn {nick target loc} {
        variable megalodon_pending
        variable megalodon_chance
        variable megalodon_min_level
        variable megalodon_window
        if {$loc ne "ocean"} { return 0 }
        if {[megalodon_active $nick]} { return 0 }
        if {[pval $nick level 1] < $megalodon_min_level} { return 0 }
        if {![chance $megalodon_chance]} { return 0 }
        set n [normalize_nick $nick]
        set megalodon_pending($n) [expr {[now] + $megalodon_window}]
        reply $target "$nick: the water goes still and something ENORMOUS slides beneath the boat. A Megalodon is lurking out there... do you think you're ready? Type !fish megalodon within ${megalodon_window}s to take it on, or keep fishing normally to let it pass."
        return 1
    }

    proc do_megalodon {nick target} {
        variable last_fish
        variable megalodon_sink_chance
        ensure_player $nick
        set n [normalize_nick $nick]

        if {![megalodon_active $nick]} {
            reply $target "$nick: nothing huge is lurking right now. Keep casting in the Open Ocean and watch for the signs."
            return
        }

        set loc [pval $nick location river]
        if {$loc ne "ocean"} {
            megalodon_clear $nick
            reply $target "$nick: it was here for the Open Ocean, not this water — it's already gone."
            return
        }

        set wait [can_fish $nick]
        if {$wait > 0} {
            reply $target "$nick: your line is still wet. Wait ${wait}s before you can take it on."
            return
        }

        variable megalodon_bait_cost
        set bait_count [bait_available $nick]
        if {$bait_count < $megalodon_bait_cost} {
            reply $target "$nick: taking on a Megalodon burns through $megalodon_bait_cost bait and you don't have enough. It slips away while you scramble."
            megalodon_clear $nick
            set last_fish($n) [now]
            return
        }

        megalodon_clear $nick

        if {[catch {db_begin} err]} {
            reply $target "$nick: the fishing database is busy. Try again in a moment."
            putlog "fishing.tcl: megalodon transaction begin failed for $n: $err"
            return
        }
        # Defense-in-depth: fish_cmd already aborts any open transaction on
        # an uncaught error, but guard locally too so this function stays
        # safe even if ever called from a path that doesn't go through
        # fish_cmd's outer catch.
        set __code [catch {
        db_exec "UPDATE players SET casts=casts+1 WHERE nick='[sqlq $n]'"
        consume_bait $nick $megalodon_bait_cost

        # Deliberately the hardest catch in the game: even top gear only gets
        # you to a moderate chance, and the boat is at real risk either way.
        set power [fishing_power $nick]
        set difficulty 104
        set success [expr {0.30 + (($power - $difficulty) / 650.0)}]
        set success [expr {$success + [stat_drag $nick] + [stat_speed $nick] * 0.4}]
        set success [clamp $success 0.04 0.80]

        set had_boat [expr {[pval $nick boat "Shore"] ne "Shore"}]
        set boat_lost 0
        # Megalodon sinks boats at a fixed 15% chance no matter the boat
        # tier and no matter the player's level -- no exceptions. The only
        # thing that can reduce this is stacked Titanosaur Heart gems.
        set sink_chance [sink_chance_after_hearts $nick $megalodon_sink_chance]
        if {$had_boat && [chance $sink_chance]} {
            setp $nick boat "Shore"
            set boat_lost 1
        }

        if {![chance $success]} {
            set failxp [expr {round(10.0 + [level_reward_multiplier $nick] * 5.0)}]
            add_xp $nick $failxp
            db_commit
            set last_fish($n) [now]
            set line "$nick fights the Megalodon with everything they have... but it snaps the line and vanishes into the deep! +$failxp XP for the effort."
            if {$boat_lost} {
                append line " The fight was too much for the boat — it's sunk. You're back on shore; buy a new boat before returning offshore."
            }
            reply $target $line
            return
        }

        set weight [roll_weight $nick 3000.0 10000.0]
        set value [expr {round(600000 * (0.85 + rand()*0.55) * [level_reward_multiplier $nick]) * 4}]
        set xp [expr {round(700000 * (0.85 + rand()*0.45) * (1.0 + [xp_level_bonus $nick]) * [level_reward_multiplier $nick]) * 2}]

        incp $nick money $value
        incp $nick fish_caught 1
        incp $nick megalodon_caught 1

        set levels [add_xp $nick $xp]
        set month [clock format [now] -format "%Y-%m"]
        db_exec "INSERT INTO catches(nick,fish,rarity,location,weight,value,xp,ts,month) VALUES('[sqlq $n]','Megalodon','megalodon','ocean',$weight,$value,$xp,[now],'[sqlq $month]')"

        # Best tournament score in the game, better than a relic catch.
        set tpoints [expr {int($weight * 2.0 + $xp / 100.0 * 110.0) + 750}]
        incp $nick tournament_points $tpoints
        if {$weight > [pval $nick tournament_biggest 0]} {
            setp $nick tournament_biggest $weight
        }

        # Megalodon has exactly one unique drop: its tooth. No random gear
        # is awarded from this encounter. The tooth remains a permanent luck item.
        set drop "Megalodon Tooth"
        add_inventory_item $nick $drop 1

        setp $nick last_catch "Megalodon|$weight|megalodon|ocean"

        set lvl [pval $nick level 1]
        set tier [tier_for_level $lvl]
        set line "$nick LANDS THE MEGALODON! at Open Ocean — +$xp XP, [money $value]. LEGENDARY CATCH! Gear drop: $drop."
        if {$boat_lost} {
            append line " The boat didn't survive the fight — it's sunk. You're back on shore; buy a new boat before returning offshore."
        }
        if {$levels > 0} {
            append line " LEVEL UP: $lvl ($tier)!"
        }
        db_commit
        set last_fish($n) [now]
        reply $target $line
        } result opts]
        if {$__code == 0 || $__code == 2} {
            return -options $opts $result
        }
        catch {db_abort}
        return -options $opts $result
    }


    # ---------------------- ORCA / GREAT WHITE EVENTS ------------------------
    # Wildlife sightings are optional. The sighting itself does not consume
    # bait, a cast, or cooldown time. A normal !fish cast while the sighting is
    # active simply means the player chose not to engage and lets it pass.
    proc orca_active {nick} {
        variable orca_pending
        set n [normalize_nick $nick]
        if {![info exists orca_pending($n)]} { return 0 }
        if {$orca_pending($n) <= [now]} {
            unset orca_pending($n)
            return 0
        }
        return 1
    }

    proc orca_clear {nick} {
        variable orca_pending
        set n [normalize_nick $nick]
        catch {unset orca_pending($n)}
    }

    proc orca_try_spawn {nick target loc} {
        variable orca_pending
        variable orca_chance
        variable orca_window
        variable orca_min_level
        if {$loc ne "ocean"} { return 0 }
        if {[orca_active $nick]} { return 0 }
        if {[pval $nick level 1] < $orca_min_level} { return 0 }
        if {![chance $orca_chance]} { return 0 }
        set n [normalize_nick $nick]
        set orca_pending($n) [expr {[now] + $orca_window}]
        # No boat damage here. The sink roll used to happen on the sighting
        # itself, so a player who ignored it -- which the help promises is
        # always safe -- could still lose their boat. It now happens only if
        # they choose to fight (do_orca), the same as the Megalodon.
        reply $target "$nick: a pod of ORCAS surfaces around your boat! Type !fish orca within ${orca_window}s to fight them, or keep fishing normally and let them pass."
        return 1
    }

    proc do_orca {nick target} {
        variable last_fish
        variable orca_bait_cost
        variable orca_relic_gear_chance
        variable orca_relic_boat_chance
        variable orca_sink_chance
        ensure_player $nick
        set n [normalize_nick $nick]

        if {![orca_active $nick]} {
            reply $target "$nick: no Orcas are nearby right now. Keep casting in the Open Ocean and watch for a sighting."
            return
        }

        set loc [pval $nick location river]
        if {$loc ne "ocean"} {
            orca_clear $nick
            reply $target "$nick: the Orcas were only in the Open Ocean — they've moved on."
            return
        }

        set wait [can_fish $nick]
        if {$wait > 0} {
            reply $target "$nick: your line is still wet. Wait ${wait}s before you can fish for the Orcas."
            return
        }

        if {[bait_available $nick] < $orca_bait_cost} {
            reply $target "$nick: you need $orca_bait_cost bait to fish the Orca encounter. They swim away while you scramble."
            orca_clear $nick
            set last_fish($n) [now]
            return
        }

        orca_clear $nick
        if {[catch {db_begin} err]} {
            reply $target "$nick: the fishing database is busy. Try again in a moment."
            putlog "fishing.tcl: orca transaction begin failed for $n: $err"
            return
        }
        # Defense-in-depth: fish_cmd already aborts any open transaction on
        # an uncaught error, but guard locally too so this function stays
        # safe even if ever called from a path that doesn't go through
        # fish_cmd's outer catch.
        set __code [catch {
        db_exec "UPDATE players SET casts=casts+1 WHERE nick='[sqlq $n]'"
        consume_bait $nick $orca_bait_cost

        # Ancient-tier or better boats can't be sunk by an Orca.
        set sink_note ""
        if {[pval $nick boat "Shore"] ne "Shore" && [boat_tier_num $nick] < [tier_num Ancient] \
                && [chance [sink_chance_after_hearts $nick $orca_sink_chance]]} {
            setp $nick boat "Shore"
            set sink_note " One of the Orcas rams the hull during the fight -- your boat sinks! You're back on shore; buy a new boat before returning offshore."
        }

        set power [fishing_power $nick]
        set success [expr {0.72 + (($power - 70.0) / 700.0)}]
        set success [expr {$success + [stat_drag $nick] + [stat_speed $nick] * 0.35}]
        set success [clamp $success 0.45 0.92]

        if {![chance $success]} {
            set xp [expr {round(1000.0 * [level_reward_multiplier $nick])}]
            add_xp $nick $xp
            db_commit
            set last_fish($n) [now]
            reply $target "$nick hooks the Orca encounter, but it breaks free and disappears into the blue! +$xp XP.$sink_note"
            return
        }

        set weight [roll_weight $nick 700.0 2200.0]
        set value [expr {round(100000.0 * [level_reward_multiplier $nick])}]
        set xp [expr {round(20000.0 * (0.90 + [level_reward_multiplier $nick] * 0.10))}]
        incp $nick money $value
        incp $nick fish_caught 1

        # Wildlife encounters have a materially better Relic rate than jumping
        # fish: 7.5% Relic gear, then a 5% Relic boat roll.
        set drop ""
        if {[chance $orca_relic_gear_chance]} {
            set drop [choose {"Relic Rod" "Relic Reel" "Relic Line" "Relic Tackle" "Relic Fish Finder"}]
            add_inventory_item $nick $drop 1
        } elseif {[chance $orca_relic_boat_chance]} {
            set drop "Relic Deepwater"
            add_inventory_item $nick $drop 1
        }

        set levels [add_xp $nick $xp]
        set month [clock format [now] -format "%Y-%m"]
        db_exec "INSERT INTO catches(nick,fish,rarity,location,weight,value,xp,ts,month) VALUES('[sqlq $n]','Orca','legendary','ocean',$weight,$value,$xp,[now],'[sqlq $month]')"
        incp $nick legendary_caught 1
        set tpoints [expr {int($weight * 2.0 + $xp / 100.0 * 2.0) + 150}]
        incp $nick tournament_points $tpoints
        if {$weight > [pval $nick tournament_biggest 0]} { setp $nick tournament_biggest $weight }
        setp $nick last_catch "Orca|$weight|legendary|ocean"

        set lvl [pval $nick level 1]
        set tier [tier_for_level $lvl]
        set line "$nick lands the ORCA encounter in Open Ocean! — +$xp XP, [money $value]. 2x jump prize!"
        if {$drop ne ""} { append line " BOOSTED RELIC DROP: $drop!" }
        append line $sink_note
        if {$levels > 0} { append line " LEVEL UP: $lvl ($tier)!" }
        db_commit
        set last_fish($n) [now]
        reply $target $line
        } result opts]
        if {$__code == 0 || $__code == 2} {
            return -options $opts $result
        }
        catch {db_abort}
        return -options $opts $result
    }

    proc greatwhite_active {nick} {
        variable greatwhite_pending
        set n [normalize_nick $nick]
        if {![info exists greatwhite_pending($n)]} { return 0 }
        if {$greatwhite_pending($n) <= [now]} {
            unset greatwhite_pending($n)
            return 0
        }
        return 1
    }

    proc greatwhite_clear {nick} {
        variable greatwhite_pending
        set n [normalize_nick $nick]
        catch {unset greatwhite_pending($n)}
    }

    proc greatwhite_try_spawn {nick target loc} {
        variable greatwhite_pending
        variable greatwhite_chance
        variable greatwhite_window
        variable greatwhite_min_level
        if {$loc ne "ocean"} { return 0 }
        if {[greatwhite_active $nick]} { return 0 }
        if {[pval $nick level 1] < $greatwhite_min_level} { return 0 }
        if {![chance $greatwhite_chance]} { return 0 }
        set n [normalize_nick $nick]
        set greatwhite_pending($n) [expr {[now] + $greatwhite_window}]
        # No boat damage here. The sink roll used to happen on the sighting
        # itself, so a player who ignored it -- which the help promises is
        # always safe -- could still lose their boat. It now happens only if
        # they choose to fight (do_greatwhite), the same as the Megalodon.
        reply $target "$nick: a HUGE GREAT WHITE SHARK is circling your boat! Type !fish shark within ${greatwhite_window}s to fight it, or keep fishing normally and let it pass."
        return 1
    }

    proc do_greatwhite {nick target} {
        variable last_fish
        variable greatwhite_bait_cost
        variable greatwhite_relic_gear_chance
        variable greatwhite_relic_boat_chance
        variable greatwhite_sink_chance
        ensure_player $nick
        set n [normalize_nick $nick]

        if {![greatwhite_active $nick]} {
            reply $target "$nick: no Great White is nearby right now. Keep casting in the Open Ocean and watch for a sighting."
            return
        }

        set loc [pval $nick location river]
        if {$loc ne "ocean"} {
            greatwhite_clear $nick
            reply $target "$nick: the Great White was only in the Open Ocean — it has moved on."
            return
        }

        set wait [can_fish $nick]
        if {$wait > 0} {
            reply $target "$nick: your line is still wet. Wait ${wait}s before you can fish for the Great White."
            return
        }

        if {[bait_available $nick] < $greatwhite_bait_cost} {
            reply $target "$nick: you need $greatwhite_bait_cost bait to fish the Great White encounter. It disappears into the deep."
            greatwhite_clear $nick
            set last_fish($n) [now]
            return
        }

        greatwhite_clear $nick
        if {[catch {db_begin} err]} {
            reply $target "$nick: the fishing database is busy. Try again in a moment."
            putlog "fishing.tcl: greatwhite transaction begin failed for $n: $err"
            return
        }
        # Defense-in-depth: fish_cmd already aborts any open transaction on
        # an uncaught error, but guard locally too so this function stays
        # safe even if ever called from a path that doesn't go through
        # fish_cmd's outer catch.
        set __code [catch {
        db_exec "UPDATE players SET casts=casts+1 WHERE nick='[sqlq $n]'"
        consume_bait $nick $greatwhite_bait_cost

        # Ancient-tier or better boats can't be sunk by an Great White.
        set sink_note ""
        if {[pval $nick boat "Shore"] ne "Shore" && [boat_tier_num $nick] < [tier_num Ancient] \
                && [chance [sink_chance_after_hearts $nick $greatwhite_sink_chance]]} {
            setp $nick boat "Shore"
            set sink_note " The Great White slams into the hull during the fight -- your boat sinks! You're back on shore; buy a new boat before returning offshore."
        }

        set power [fishing_power $nick]
        set success [expr {0.70 + (($power - 55.0) / 700.0)}]
        set success [expr {$success + [stat_drag $nick] + [stat_speed $nick] * 0.35}]
        set success [clamp $success 0.45 0.92]

        if {![chance $success]} {
            set xp [expr {round(1000.0 * [level_reward_multiplier $nick])}]
            add_xp $nick $xp
            db_commit
            set last_fish($n) [now]
            reply $target "$nick fights the Great White... but it tears free and vanishes into the deep! +$xp XP.$sink_note"
            return
        }

        set weight [roll_weight $nick 500.0 1800.0]
        set value [expr {round(100000.0 * [level_reward_multiplier $nick])}]
        set xp [expr {round(20000.0 * (0.90 + [level_reward_multiplier $nick] * 0.10))}]
        incp $nick money $value
        incp $nick fish_caught 1

        set drop ""
        if {[chance $greatwhite_relic_gear_chance]} {
            set drop [choose {"Relic Rod" "Relic Reel" "Relic Line" "Relic Tackle" "Relic Fish Finder"}]
            add_inventory_item $nick $drop 1
        } elseif {[chance $greatwhite_relic_boat_chance]} {
            set drop "Relic Deepwater"
            add_inventory_item $nick $drop 1
        }

        set levels [add_xp $nick $xp]
        set month [clock format [now] -format "%Y-%m"]
        db_exec "INSERT INTO catches(nick,fish,rarity,location,weight,value,xp,ts,month) VALUES('[sqlq $n]','Great White Shark','legendary','ocean',$weight,$value,$xp,[now],'[sqlq $month]')"
        incp $nick legendary_caught 1
        set tpoints [expr {int($weight * 2.0 + $xp / 100.0 * 2.0) + 125}]
        incp $nick tournament_points $tpoints
        if {$weight > [pval $nick tournament_biggest 0]} { setp $nick tournament_biggest $weight }
        setp $nick last_catch "Great White Shark|$weight|legendary|ocean"

        set lvl [pval $nick level 1]
        set tier [tier_for_level $lvl]
        set line "$nick lands the GREAT WHITE SHARK encounter in Open Ocean! — +$xp XP, [money $value]. 2x jump prize!"
        if {$drop ne ""} { append line " BOOSTED RELIC DROP: $drop!" }
        append line $sink_note
        if {$levels > 0} { append line " LEVEL UP: $lvl ($tier)!" }
        db_commit
        set last_fish($n) [now]
        reply $target $line
        } result opts]
        if {$__code == 0 || $__code == 2} {
            return -options $opts $result
        }
        catch {db_abort}
        return -options $opts $result
    }

    # ---------------------- OCEANIC TITANOSAUR EVENT -------------------------
    # Fictional prehistoric marine dinosaur encounter. Only level 500 players
    # can trigger it. It is larger than the Megalodon and guarantees the unique
    # 100% Luck Gem plus the game's biggest loot item.
    proc titanosaur_active {nick} {
        variable titanosaur_pending
        set n [normalize_nick $nick]
        if {![info exists titanosaur_pending($n)]} { return 0 }
        if {$titanosaur_pending($n) <= [now]} {
            unset titanosaur_pending($n)
            return 0
        }
        return 1
    }

    proc titanosaur_clear {nick} {
        variable titanosaur_pending
        set n [normalize_nick $nick]
        catch {unset titanosaur_pending($n)}
    }

    proc titanosaur_try_spawn {nick target loc} {
        variable titanosaur_pending
        variable titanosaur_chance
        variable titanosaur_window
        if {$loc ne "ocean"} { return 0 }
        if {[pval $nick level 1] < 500} { return 0 }
        if {[titanosaur_active $nick]} { return 0 }
        if {![chance $titanosaur_chance]} { return 0 }
        set n [normalize_nick $nick]
        set titanosaur_pending($n) [expr {[now] + $titanosaur_window}]
        reply $target "$nick: the entire ocean surface erupts! An OCEANIC TITANOSAUR — a prehistoric ocean dinosaur larger than a Megalodon — has surfaced! Type !fish titanosaur within ${titanosaur_window}s to challenge it!"
        return 1
    }

    proc add_inventory_item {nick item {qty 1}} {
        set n [normalize_nick $nick]
        if {![string is integer -strict $qty] || $qty <= 0 || [string length $item] > 100} { return 0 }
        db_exec "INSERT OR IGNORE INTO inventory(nick,item,qty) VALUES('[sqlq $n]','[sqlq $item]',0)"
        db_exec "UPDATE inventory SET qty=qty+$qty WHERE nick='[sqlq $n]' AND item='[sqlq $item]'"
        return 1
    }

    proc has_luck_gem {nick} {
        set n [normalize_nick $nick]
        set qty [db_one "SELECT qty AS value FROM inventory WHERE nick='[sqlq $n]' AND item='Perfect Luck Gem' LIMIT 1" 0]
        return [expr {$qty > 0}]
    }

    # Titanosaur Hearts are never consumed. Each one held reduces boat-sink
    # chance by titan_heart_reduction_per_stack, stacking up to
    # titan_heart_max_stacks times (so at most a 20% reduction) regardless
    # of how many hearts the player actually has.
    proc titan_heart_reduction {nick} {
        variable titan_heart_reduction_per_stack
        variable titan_heart_max_stacks
        set n [normalize_nick $nick]
        set qty [db_one "SELECT qty AS value FROM inventory WHERE nick='[sqlq $n]' AND item='Titanosaur Heart' LIMIT 1" 0]
        if {$qty <= 0} { return 0.0 }
        set stacks [expr {$qty < $titan_heart_max_stacks ? $qty : $titan_heart_max_stacks}]
        return [expr {$stacks * $titan_heart_reduction_per_stack}]
    }

    # Applies the Titanosaur Heart reduction to a base sink chance and
    # clamps the result to a sane 0.0-1.0 range.
    proc sink_chance_after_hearts {nick base_chance} {
        set reduced [expr {$base_chance - [titan_heart_reduction $nick]}]
        if {$reduced < 0.0} { set reduced 0.0 }
        if {$reduced > 1.0} { set reduced 1.0 }
        return $reduced
    }

    proc do_titanosaur {nick target} {
        variable last_fish
        variable titanosaur_sink_chance
        ensure_player $nick
        set n [normalize_nick $nick]
        if {[pval $nick level 1] < 500} {
            reply $target "$nick: the Oceanic Titanosaur can only be challenged at level 500."
            return
        }
        if {![titanosaur_active $nick]} {
            reply $target "$nick: the prehistoric giant is not surfaced right now. Keep casting in the Open Ocean at level 500 and watch for the eruption."
            return
        }
        # Megalodon/Orca/Great White all check this; the Titanosaur didn't,
        # so it could be fought after travelling away from the Open Ocean.
        if {[pval $nick location river] ne "ocean"} {
            titanosaur_clear $nick
            reply $target "$nick: the Titanosaur surfaced in the Open Ocean, not this water -- it's already gone."
            return
        }
        set wait [can_fish $nick]
        if {$wait > 0} { reply $target "$nick: your line is still wet. Wait ${wait}s before challenging it."; return }
        variable titanosaur_bait_cost
        if {[bait_available $nick] < $titanosaur_bait_cost} {
            titanosaur_clear $nick
            set last_fish($n) [now]
            reply $target "$nick: the Oceanic Titanosaur needs $titanosaur_bait_cost bait to challenge. It vanishes into the deep."
            return
        }
        titanosaur_clear $nick
        if {[catch {db_begin} err]} {
            reply $target "$nick: the fishing database is busy. Try again in a moment."
            putlog "fishing.tcl: titanosaur transaction begin failed for $n: $err"
            return
        }
        # Defense-in-depth: fish_cmd already aborts any open transaction on
        # an uncaught error, but guard locally too so this function stays
        # safe even if ever called from a path that doesn't go through
        # fish_cmd's outer catch.
        set __code [catch {
        db_exec "UPDATE players SET casts=casts+1 WHERE nick='[sqlq $n]'"
        consume_bait $nick $titanosaur_bait_cost

        set boat_lost 0
        if {[pval $nick boat "Shore"] ne "Shore" \
                && [chance [sink_chance_after_hearts $nick $titanosaur_sink_chance]]} {
            setp $nick boat "Shore"
            set boat_lost 1
        }

        set power [fishing_power $nick]
        set success [expr {0.24 + (($power - 150.0) / 900.0)}]
        set success [expr {$success + [stat_drag $nick] + [stat_strength $nick] * 0.35 + [stat_speed $nick] * 0.25}]
        set success [clamp $success 0.12 0.88]
        if {![chance $success]} {
            set failxp [expr {round(5000.0 * [level_reward_multiplier $nick])}]
            add_xp $nick $failxp
            db_commit
            set last_fish($n) [now]
            set suffix [expr {$boat_lost ? " Your boat was sunk!" : ""}]
            reply $target "$nick battles the OCEANIC TITANOSAUR... but the prehistoric giant tears free and disappears into the abyss! +$failxp XP for surviving the fight.$suffix"
            return
        }

        set weight [roll_weight $nick 12000.0 30000.0]
        set value [expr {round(5000000.0 * (0.90 + rand()*0.50) * [level_reward_multiplier $nick])}]
        set xp [expr {round(7500000.0 * (0.90 + rand()*0.35) * (1.0 + [xp_level_bonus $nick]) * [level_reward_multiplier $nick])}]
        incp $nick money $value
        incp $nick fish_caught 1
        incp $nick relic_caught 1
        incp $nick tournament_points [expr {int($weight * 3.0 + $xp / 50.0) + 5000}]
        if {$weight > [pval $nick tournament_biggest 0]} { setp $nick tournament_biggest $weight }

        # Guaranteed, permanent 100% Luck Gem. It stacks with the existing
        # level/beer/tooth luck and is shown as a distinct inventory item.
        add_inventory_item $nick "Perfect Luck Gem" 1
        # Biggest unique loot drop in the game.
        add_inventory_item $nick "Titanosaur Heart" 1

        set levels [add_xp $nick $xp]
        set month [clock format [now] -format "%Y-%m"]
        db_exec "INSERT INTO catches(nick,fish,rarity,location,weight,value,xp,ts,month) VALUES('[sqlq $n]','Oceanic Titanosaur','relic','ocean',$weight,$value,$xp,[now],'[sqlq $month]')"
        setp $nick last_catch "Oceanic Titanosaur|$weight|relic|ocean"
        set lvl [pval $nick level 1]
        set tier [tier_for_level $lvl]
        set line "$nick LANDS THE OCEANIC TITANOSAUR! [format %.1f $weight] lb — +$xp XP, [money $value]. THE BIGGEST CATCH IN THE GAME! Guaranteed drops: Perfect Luck Gem (100% Luck) + Titanosaur Heart (BIGGEST LOOT DROP)."
        if {$boat_lost} { append line " WARNING: the Titanosaur sank your boat!" }
        if {$levels > 0} { append line " LEVEL UP: $lvl ($tier)!" }
        db_commit
        set last_fish($n) [now]
        reply $target $line
        } result opts]
        if {$__code == 0 || $__code == 2} {
            return -options $opts $result
        }
        catch {db_abort}
        return -options $opts $result
    }

    # ------------------------- JUMPING FISH EVENT ----------------------------
    # A frequent, light-hearted bonus: any cast, at any location and level,
    # has a small chance to instead surface a fish leaping clean out of the
    # water. No bait/cast is spent on the sighting itself; the player has a
    # short window to type "!fish net" and snag it, or it splashes away.
    proc jump_active {nick} {
        variable jump_pending
        set n [normalize_nick $nick]
        if {![info exists jump_pending($n)]} { return 0 }
        if {$jump_pending($n) <= [now]} {
            unset jump_pending($n)
            return 0
        }
        return 1
    }

    proc jump_clear {nick} {
        variable jump_pending
        set n [normalize_nick $nick]
        catch {unset jump_pending($n)}
    }

    proc jump_try_spawn {nick target loc {window ""} {forced 0}} {
        variable jump_pending
        variable jump_chance
        variable jump_window
        variable random_events_enabled
        variable random_jump_enabled
        if {$window eq ""} { set window $jump_window }
        # BUG FIX: the jump-on-cast path ignored both toggles entirely, so
        # "!fishadmin config jump off" (and the master "events off" switch)
        # silently did nothing -- jumping fish kept spawning on every cast at
        # jump_chance. The admin config screen reported "jump-on-cast: OFF"
        # while it was demonstrably still on. Only the scheduled channel-wide
        # spawner in check_for_ambient ever consulted these.
        # $forced is set by that scheduler, which has already checked both
        # flags itself, so it is not re-gated here.
        if {!$forced && (!$random_events_enabled || !$random_jump_enabled)} { return 0 }
        if {[jump_active $nick]} { return 0 }
        # The scheduler has already made its own per-day roll; applying the
        # per-cast jump_chance on top silently cut scheduled jumps to ~35%
        # of the configured jumpday rate.
        if {!$forced && ![chance $jump_chance]} { return 0 }
        set n [normalize_nick $nick]
        set jump_pending($n) [expr {[now] + $window}]
        # Names the player: only they can net it, and a scheduled spawn goes
        # to a random channel member who otherwise had no way to know the
        # unaddressed "a fish leaps..." line was meant for them.
        reply $target "$nick: a fish leaps clean out of the water nearby! Quick — type !fish net within ${window}s to grab it!"
        return 1
    }

    proc choose_bonus_fish {nick} {
        variable bonus_fish
        set lvl [pval $nick level 1]
        set pool {}

        foreach row $bonus_fish {
            set minlvl [lindex $row 1]
            if {$minlvl > $lvl + 60} { continue }

            set weight 1.0
            if {$minlvl > $lvl} {
                set weight [expr {max(0.05, 1.0 - (($minlvl-$lvl) / 70.0))}]
            } elseif {$minlvl < $lvl} {
                set weight [expr {max(0.15, 1.0 - (($lvl-$minlvl) / 400.0))}]
            }
            lappend pool [list $row $weight]
        }

        if {[llength $pool] == 0} {
            foreach row $bonus_fish {
                if {[lindex $row 1] <= 5} { lappend pool [list $row 1.0] }
            }
        }

        if {[llength $pool] == 0} { return "" }
        set total 0.0
        foreach p $pool { set total [expr {$total + [lindex $p 1]}] }
        set pick [expr {rand() * $total}]
        foreach p $pool {
            set pick [expr {$pick - [lindex $p 1]}]
            if {$pick <= 0} { return [lindex $p 0] }
        }
        return [lindex [lindex $pool end] 0]
    }

    proc do_jump {nick target} {
        variable last_fish
        variable jump_relic_gear_chance
        variable jump_relic_boat_chance
        ensure_player $nick
        set n [normalize_nick $nick]

        if {![jump_active $nick]} {
            reply $target "$nick: nothing's jumping right now. Keep casting and watch the water."
            return
        }

        set wait [can_fish $nick]
        if {$wait > 0} {
            reply $target "$nick: your line is still wet. Wait ${wait}s before you can snag it."
            return
        }

        jump_clear $nick

        if {[catch {db_begin} err]} {
            reply $target "$nick: the fishing database is busy. Try again in a moment."
            putlog "fishing.tcl: jump transaction begin failed for $n: $err"
            return
        }
        # Defense-in-depth: fish_cmd already aborts any open transaction on
        # an uncaught error, but guard locally too so this function stays
        # safe even if ever called from a path that doesn't go through
        # fish_cmd's outer catch.
        set __code [catch {
        db_exec "UPDATE players SET casts=casts+1 WHERE nick='[sqlq $n]'"

        set loc [pval $nick location river]
        set row [choose_bonus_fish $nick]
        if {$row eq ""} {
            db_commit
            set last_fish($n) [now]
            reply $target "$nick reaches out, but the jumper's already gone."
            return
        }

        # A quick-reflex catch: gear/bait matter less here than raw power,
        # so it stays approachable at any level while still rewarding gear.
        # Jumping fish are meant to be an easy, low-effort bonus catch, so
        # the success chance is kept very high regardless of gear/level.
        set power [fishing_power $nick]
        set success [expr {0.75 + ($power / 900.0)}]
        set success [expr {$success + [stat_drag $nick] + [stat_speed $nick] * 0.6}]
        set success [clamp $success 0.95 0.99]

        if {![chance $success]} {
            # add_xp, not a raw "incp xp": incp writes the XP column without
            # re-evaluating the level thresholds, so the level stays stale
            # until some other code path happens to call add_xp.
            add_xp $nick 5
            db_commit
            set last_fish($n) [now]
            reply $target "$nick lunges for the jumping fish... and just misses! It splashes back under. +5 XP for the reflexes."
            return
        }

        set fishname [lindex $row 0]
        set minw [lindex $row 2]
        set maxw [lindex $row 3]
        set weight [roll_weight $nick $minw $maxw]
        set basevalue [lindex $row 4]
        set basexp [lindex $row 5]
        set rarity [lindex $row 6]

        # Jumping fish can very rarely produce true Relic equipment. A separate
        # roll can produce a Relic boat; these are bonus drops and do not replace
        # the fish reward.
        set jump_drop ""
        if {[chance $jump_relic_gear_chance]} {
            set jump_drop [choose {"Relic Rod" "Relic Reel" "Relic Line" "Relic Tackle" "Relic Fish Finder"}]
            add_inventory_item $nick $jump_drop 1
        } elseif {[chance $jump_relic_boat_chance]} {
            set jump_drop "Relic Deepwater"
            add_inventory_item $nick $jump_drop 1
        }

        # Jumping fish always pay out a flat, generous bonus, regardless of
        # which fish in the pool was rolled or the player's level/gear.
        set value [expr {round(50000.0 * [level_reward_multiplier $nick])}]
        set xp [expr {round(10000.0 * (0.90 + [level_reward_multiplier $nick] * 0.10))}]

        incp $nick money $value
        incp $nick fish_caught 1
        incp $nick jumpfish_caught 1
        switch -nocase -- $rarity {
            rare {incp $nick rare_caught 1}
            super {incp $nick super_caught 1}
            elite {incp $nick elite_caught 1}
            legendary {incp $nick legendary_caught 1}
            ancient {incp $nick ancient_caught 1}
            relic {incp $nick relic_caught 1}
        }

        set levels [add_xp $nick $xp]
        set month [clock format [now] -format "%Y-%m"]
        db_exec "INSERT INTO catches(nick,fish,rarity,location,weight,value,xp,ts,month) VALUES('[sqlq $n]','[sqlq $fishname]','[sqlq $rarity]','jump',$weight,$value,$xp,[now],'[sqlq $month]')"

        set tpoints [expr {int($weight * 2.0 + $xp / 100.0 * [rarity_multiplier $rarity])}]
        incp $nick tournament_points $tpoints
        if {$weight > [pval $nick tournament_biggest 0]} {
            setp $nick tournament_biggest $weight
        }

        setp $nick last_catch "$fishname|$weight|$rarity|jump"

        set lvl [pval $nick level 1]
        set tier [tier_for_level $lvl]
        set line "$nick snags the jumping $fishname out of mid-air! — +$xp XP, [money $value]."
        if {$jump_drop ne ""} { append line " RARE RELIC DROP: $jump_drop!" }
        if {$levels > 0} {
            append line " LEVEL UP: $lvl ($tier)!"
        }
        db_commit
        set last_fish($n) [now]
        reply $target $line
        } result opts]
        if {$__code == 0 || $__code == 2} {
            return -options $opts $result
        }
        catch {db_abort}
        return -options $opts $result
    }

    proc can_fish {nick} {
        prune_runtime_state
        variable last_fish
        variable fishing_cooldown
        set n [normalize_nick $nick]
        set cd [expr {double($fishing_cooldown) * (1.0 - [stat_speed $nick] * 0.6)}]
        if {$cd < 3.0} { set cd 3.0 }
        if {[info exists last_fish($n)]} {
            set left [expr {$last_fish($n) + $cd - [now]}]
            if {$left > 0} { return [expr {int(ceil($left))}] }
        }
        return 0
    }

    proc fishing_power {nick} {
        set stat [highest_gear_stat $nick]
        set bait [pval $nick bait "Worm"]
        set bstat 0
        variable baits
        foreach b $baits {
            if {[lindex $b 0] eq $bait} {set bstat [lindex $b 2]; break}
        }
        return [expr {$stat + $bstat}]
    }

    # ------------------------- CORE PLAYER STATS ----------------------------
    # Four passive stats that auto-scale with level (no allocation, no
    # purchase), and are further boosted by equipped gear -- each stat has
    # its own gear source, on top of the level curve which caps at level 500.
    #
    #   Drag       - fights the fish better; reduces the chance a hooked
    #                fish snaps the line and gets away. Boosted by Line.
    #   Tackle Box - a sharper eye for what's biting; raises the odds of
    #                hooking a rarer/better fish. Boosted by Tackle and Sonar.
    #   Strength   - muscles the fight; biases landed fish toward the
    #                heavier end of their weight range, softens the penalty
    #                for tangling with fish above your level, and makes you
    #                less likely to lose your boat to a big fight. Boosted
    #                by Rod.
    #   Speed      - faster hookset and reel; shortens your cast cooldown
    #                (fish faster, including in tournaments), and adds a
    #                flat bump to landing chance across the board. Boosted
    #                by Reel and Boat.
    #
    # Luck is separate from the four core stats: it only affects which
    # rarity of fish you hook (on top of what Tackle Box already adds), and
    # gear does NOT feed it. It comes from a very small per-level trickle,
    # a beer buff, and a flat 50% bonus for owning a Megalodon Tooth.
    proc stat_frac {nick} {
        variable max_level
        set lvl [pval $nick level 1]
        return [expr {min(1.0, double($lvl) / double($max_level))}]
    }

    # Returns the numeric "stat" field of whichever item of $kind the
    # player currently has equipped (0 if nothing/unrecognized).
    proc gear_stat_value {nick kind} {
        if {$kind in {rod reel line tackle}} {
            set info [item_info gear [pval $nick $kind ""]]
        } elseif {$kind eq "boat"} {
            set info [item_info boat [pval $nick boat "Shore"]]
        } elseif {$kind eq "sonar"} {
            set info [item_info sonar [pval $nick sonar "None"]]
        } else {
            return 0
        }
        if {$info eq ""} { return 0 }
        return [lindex $info 4]
    }

    # ------------------------------------------------------------------------
    # FOUR CORE STATS
    #
    # Every player receives all four core stats from PLAYER LEVEL alone.
    # Equipment never replaces the level stat; it only adds a separate gear
    # bonus on top.  !fish tacklebox shows the level-only stats first and the
    # complete level + equipment totals below.  !fish gear shows equipment.
    # ------------------------------------------------------------------------

    proc stat_drag_level {nick} {
        # Level contribution: up to +75% at level 500 (combines with the
        # +25% gear cap below for a +100% total max).
        return [expr {[stat_frac $nick] * 0.75}]
    }

    proc stat_drag_gear {nick} {
        # Line contribution: up to +25%.
        return [expr {min(0.25, [gear_stat_value $nick line] / 470.0)}]
    }

    proc stat_drag {nick} {
        return [expr {[stat_drag_level $nick] + [stat_drag_gear $nick]}]
    }

    proc stat_tacklebox_level {nick} {
        # Level contribution: up to +25% at level 500 (combines with the
        # +15% Tackle and +10% Sonar gear caps below for a +50% total max).
        return [expr {[stat_frac $nick] * 0.25}]
    }

    proc stat_tacklebox_gear {nick} {
        # Tackle contribution: up to +15%; Sonar contribution: up to +10%.
        return [expr {min(0.15, [gear_stat_value $nick tackle] / 460.0) + min(0.10, [gear_stat_value $nick sonar] / 850.0)}]
    }

    proc stat_tacklebox {nick} {
        return [expr {[stat_tacklebox_level $nick] + [stat_tacklebox_gear $nick]}]
    }

    proc stat_strength_level {nick} {
        # Level contribution: up to +80% at level 500 (combines with the
        # +20% gear cap below for a +100% total max).
        return [expr {[stat_frac $nick] * 0.80}]
    }

    proc stat_strength_gear {nick} {
        # Rod contribution: up to +20%.
        return [expr {min(0.20, [gear_stat_value $nick rod] / 410.0)}]
    }

    proc stat_strength {nick} {
        return [expr {[stat_strength_level $nick] + [stat_strength_gear $nick]}]
    }

    proc stat_speed_level {nick} {
        # Level contribution: up to +75% at level 500 (combines with the
        # +15% Reel and +10% Boat gear caps below for a +100% total max).
        return [expr {[stat_frac $nick] * 0.75}]
    }

    proc stat_speed_gear {nick} {
        # Reel contribution: up to +15%; Boat contribution: up to +10%.
        return [expr {min(0.15, [gear_stat_value $nick reel] / 490.0) + min(0.10, [gear_stat_value $nick boat] / 950.0)}]
    }

    proc stat_speed {nick} {
        return [expr {[stat_speed_level $nick] + [stat_speed_gear $nick]}]
    }

    proc has_megalodon_tooth {nick} {
        set n [normalize_nick $nick]
        set qty [db_one "SELECT qty AS value FROM inventory WHERE nick='[sqlq $n]' AND item='Megalodon Tooth' LIMIT 1" 0]
        return [expr {$qty > 0}]
    }

    proc stat_luck {nick} {
        # Luck is intentionally not fed by gear. It's a slow, small trickle
        # from leveling, a 30-minute beer buff, and a flat Megalodon Tooth
        # bonus for anyone who's landed the world boss and kept the drop.
        set lvl [pval $nick level 1]
        set luck [expr {$lvl * 0.0004}]
        if {[pval $nick beer_until 0] > [now]} {
            set luck [expr {$luck + 0.06}]
        }
        if {[has_megalodon_tooth $nick]} {
            set luck [expr {$luck + 0.50}]
        }
        if {[has_luck_gem $nick]} {
            set luck [expr {$luck + 1.00}]
        }
        return $luck
    }

    # Rolls a weight within [minw,maxw], biased toward the heavy end as
    # strength increases (rand()^(1-strength) skews the roll upward).
    proc roll_weight {nick minw maxw} {
        set s [stat_strength $nick]
        set exponent [expr {max(0.15, 1.0 - $s)}]
        set roll [expr {pow(rand(), $exponent)}]
        return [expr {$minw + $roll * ($maxw - $minw)}]
    }

    proc boat_can_reach {nick loc} {
        set lvl [pval $nick level 1]
        set req [location_unlock $loc]
        if {$lvl < $req} {return 0}
        set boat [pval $nick boat "Shore"]
        set b [item_info boat $boat]
        if {$b eq ""} {return 0}
        # A boat's tier gates which locations it can reach: any boat can
        # fish any location at or below its own tier. Relic boats sit at
        # the top tier (8), higher than every location's requirement, so
        # they can reach anywhere.
        if {[tier_num [lindex $b 2]] < $req} {return 0}
        return 1
    }

    # $target is where this player's own cast result goes (may be their nick
    # under output_mode notice/msg); $chan is the real channel the command
    # came from, needed because live swimming encounters are keyed by channel.
    # It defaults to $target so any older/!external caller still works, but
    # every in-script caller passes the real channel.
    proc do_fish {nick target {chan ""}} {
        variable last_fish
        if {$chan eq ""} { set chan $target }
        ensure_player $nick
        set n [normalize_nick $nick]

        set wait [can_fish $nick]
        if {$wait > 0} {
            reply $target "$nick: your line is still wet. Wait ${wait}s before casting again."
            return
        }

        set loc [pval $nick location river]
        if {![boat_can_reach $nick $loc]} {
            set loc river
            setp $nick location river
        }

        # A live Homerun-style channel encounter takes priority over a normal cast.
        if {[ambient_try_catch $nick $chan $target $loc]} {
            return
        }

        if {[titanosaur_try_spawn $nick $target $loc]} {
            return
        }
        if {[megalodon_try_spawn $nick $target $loc]} {
            return
        }
        if {[orca_try_spawn $nick $target $loc]} {
            return
        }
        if {[greatwhite_try_spawn $nick $target $loc]} {
            return
        }
        set megalodon_ignored 0
        set orca_ignored 0
        set greatwhite_ignored 0
        if {[megalodon_active $nick]} {
            megalodon_clear $nick
            set megalodon_ignored 1
        }
        if {[orca_active $nick]} {
            orca_clear $nick
            set orca_ignored 1
        }
        if {[greatwhite_active $nick]} {
            greatwhite_clear $nick
            set greatwhite_ignored 1
        }

        if {[jump_try_spawn $nick $target $loc]} {
            return
        }
        set jump_ignored 0
        if {[jump_active $nick]} {
            jump_clear $nick
            set jump_ignored 1
        }

        set bait_count [bait_available $nick]
        if {$bait_count <= 0} {
            reply $target "$nick: you're out of bait. Use !fish bait to see the bait shop."
            return
        }

        # orca_ignored / greatwhite_ignored were computed above and then
        # never read, so a player who let an Orca or Great White sighting
        # lapse by casting again got no acknowledgement at all -- the
        # sighting just silently vanished, which reads like the bot dropped
        # it. Both now get the same passing note the Megalodon already had.
        set megalodon_prefix ""
        if {$megalodon_ignored} {
            set megalodon_prefix "The Megalodon slips back into the deep unbothered. "
        }
        if {$orca_ignored} {
            append megalodon_prefix "The pod of Orcas loses interest and moves on. "
        }
        if {$greatwhite_ignored} {
            append megalodon_prefix "The Great White circles once and disappears. "
        }
        if {$jump_ignored} {
            append megalodon_prefix "The jumping fish disappears back into the water. "
        }

        # One complete cast is one database transaction. SQLite's BEGIN
        # IMMEDIATE serializes writers while still allowing other players to
        # read their profiles, preventing partial rewards under load.
        if {[catch {db_begin} err]} {
            reply $target "$nick: the fishing database is busy. Try again in a moment."
            putlog "fishing.tcl: cast transaction begin failed for $n: $err"
            return
        }
        # Defense-in-depth: fish_cmd already aborts any open transaction on
        # an uncaught error, but guard locally too so this function stays
        # safe even if ever called from a path that doesn't go through
        # fish_cmd's outer catch.
        set __code [catch {
        db_exec "UPDATE players SET casts=casts+1 WHERE nick='[sqlq $n]'"
        consume_bait $nick 1

        set rarity [choose_rarity $nick]
        set row [choose_fish $nick $loc $rarity]
        if {$row eq ""} {
            db_commit
            set last_fish($n) [now]
            reply $target "${megalodon_prefix}$nick: nothing is biting [location_phrase $loc]. Try another location."
            return
        }

        set fishname [lindex $row 0]
        set minw [lindex $row 4]
        set maxw [lindex $row 5]
        set weight [roll_weight $nick $minw $maxw]
        set basevalue [lindex $row 6]
        set basexp [lindex $row 7]

        set power [fishing_power $nick]
        set req [required_tier_for_fish [lindex $row 3]]
        set gear_tier [max_gear_tier $nick]
        set player_level [pval $nick level 1]
        set fish_level [lindex $row 3]

        # Catching must feel rewarding at the starting tier. The previous
        # formula gave a brand-new player with Rookie gear only about a 62%
        # chance to land the common level-1 to level-3 river fish. That made
        # perfectly valid casts look like the system was broken.
        #
        # Start at a strong baseline, then apply modest penalties for fish
        # above the player's level and for gear that is below the fish's
        # recommended tier. Higher-tier fish are still meaningfully harder,
        # while ordinary fish remain catchable without perfect gear.
        set success 0.84
        set success [expr {$success + min(0.10, $power / 1000.0)}]
        if {$fish_level > $player_level} {
            set penalty [expr {min(0.28, ($fish_level - $player_level) / 140.0)}]
            set penalty [expr {$penalty * (1.0 - [stat_strength $nick] * 0.6)}]
            set success [expr {$success - $penalty}]
        }
        if {$gear_tier < $req} {
            set success [expr {$success - min(0.22, ($req - $gear_tier) * 0.055)}]
        } elseif {$gear_tier > $req} {
            set success [expr {$success + min(0.06, ($gear_tier - $req) * 0.02)}]
        }
        set success [expr {$success + [stat_drag $nick] + [stat_speed $nick] * 0.3}]
        set success [clamp $success 0.55 0.98]

        # Rare fish are possible even when undergeared, but are harder.
        if {![chance $success]} {
            if {[chance 0.08]} {
                set missxp [expr {round(2.0 + [level_reward_multiplier $nick] * 2.0)}]
                add_xp $nick $missxp
                db_commit
                set last_fish($n) [now]
                reply $target "${megalodon_prefix}$nick casts from [location_label $loc]... the line snaps tight, then goes slack. The fish got away! +$missxp XP."
            } else {
                set missxp [expr {round(1.0 + [level_reward_multiplier $nick] * 1.0)}]
                add_xp $nick $missxp
                db_commit
                set last_fish($n) [now]
                reply $target "${megalodon_prefix}$nick casts from [location_label $loc]... no bite. Keep grinding. +$missxp XP."
            }
            return
        }

        set value [expr {round($basevalue * (0.78 + rand()*0.58) * [rarity_multiplier $rarity] * 4 * [level_reward_multiplier $nick])}]
        set sonar_reading ""
        set equipped_sonar [pval $nick sonar "None"]
        if {$equipped_sonar ne "None"} {
            set sonar_reading " Sonar: [format %.1f $weight] lb target detected."
        }
        set xp [expr {int($basexp * (0.80 + rand()*0.45) * (1.0 + [xp_level_bonus $nick])) * 2}]

        set gear_drop 0
        set bait_drop 0

        # Dynamite is powerful but intentionally cuts rewards/drops.
        set dynamite [pval $nick dynamite 0]
        if {$dynamite > 0 && [chance 0.35]} {
            setp $nick dynamite [expr {$dynamite - 1}]
            set value [expr {int($value * 0.45)}]
            set xp [expr {int($xp * 0.55)}]
            set dynamite_used 1
        } else {
            set dynamite_used 0
            if {[chance [expr {0.025 + ([string equal -nocase $rarity "common"] ? 0.0 : 0.025)}]]} {
                set gear_drop 1
            } elseif {[chance 0.22]} {
                set bait_drop 1
            }
        }

        incp $nick money $value
        incp $nick fish_caught 1
        switch -nocase -- $rarity {
            rare {incp $nick rare_caught 1}
            super {incp $nick super_caught 1}
            elite {incp $nick elite_caught 1}
            legendary {incp $nick legendary_caught 1}
            ancient {incp $nick ancient_caught 1}
            relic {incp $nick relic_caught 1}
        }

        set levels [add_xp $nick $xp]
        set month [clock format [now] -format "%Y-%m"]
        db_exec "INSERT INTO catches(nick,fish,rarity,location,weight,value,xp,ts,month) VALUES('[sqlq $n]','[sqlq $fishname]','[sqlq $rarity]','[sqlq $loc]',$weight,$value,$xp,[now],'[sqlq $month]')"

        # Tournament scoring: weight + rarity multiplier.
        set tpoints [expr {int($weight * 2.0 + $xp / 100.0 * [rarity_multiplier $rarity])}]
        if {$rarity eq "relic"} {incr tpoints 500} elseif {$rarity eq "ancient"} {incr tpoints 250} elseif {$rarity eq "legendary"} {incr tpoints 100}
        incp $nick tournament_points $tpoints
        if {$weight > [pval $nick tournament_biggest 0]} {
            setp $nick tournament_biggest $weight
        }

        setp $nick last_catch "$fishname|$weight|$rarity|$loc"

        set extra ""
        if {$gear_drop} {
            set drops {
                "Rookie Hook"
                "Lucky Swivel"
                "Steel Leader"
                "Premium Hook"
                "Deepwater Rig"
                "Ancient Hook"
                "Relic Hook"
            }
            set drop [choose $drops]
            add_inventory_item $nick $drop 1
            append extra " Gear drop: $drop."
        } elseif {$bait_drop} {
            set amount [expr {2 + [rand 8]}]
            set got [add_bait $nick $amount]
            if {$got > 0} {
                append extra " You found $got extra bait."
            } else {
                append extra " You spot spare bait but your pockets are full (capacity [bait_capacity $nick]) -- better clothing carries more."
            }
        }

        if {$dynamite_used} {
            append extra " Dynamite used: rewards and drops reduced."
        }

        set label [string totitle $rarity]
        set lvl [pval $nick level 1]
        set tier [tier_for_level $lvl]
        set line "${megalodon_prefix}$nick landed a $label $fishname [location_phrase $loc] — +$xp XP, [money $value].$sonar_reading"
        if {$rarity in {super elite legendary ancient relic}} {
            append line " BIG CATCH!"
        }
        if {$levels > 0} {
            append line " LEVEL UP: $lvl ($tier)!"
        }
        append line $extra
        db_commit
        set last_fish($n) [now]
        reply $target $line
        } result opts]
        if {$__code == 0 || $__code == 2} {
            return -options $opts $result
        }
        catch {db_abort}
        return -options $opts $result
    }

    # --------------------------- TOURNAMENT CAST -----------------------------
    # !fish tournament is a separate, harder cast: you're fishing against the
    # field -- CPU pros plus a named "Bass Pro Shops" ringer -- instead of
    # just the water. Nothing about the rival roll is stored; it's rolled
    # fresh each time, same as the CPU tournament-board entries.
    proc tournament_rival {} {
        variable cpu_fishermen
        # ~1 in 4 rounds you draw the toughest possible rival instead of a
        # regular CPU pro, representing a sponsored Bass Pro Shops ringer.
        if {[chance 0.25]} {
            return [list "Bass Pro Shops" 1.15]
        }
        set entry [choose $cpu_fishermen]
        return [list [lindex $entry 0] [lindex $entry 1]]
    }

    proc do_tournament {nick target} {
        variable last_fish
        ensure_player $nick
        set n [normalize_nick $nick]

        set wait [can_fish $nick]
        if {$wait > 0} {
            reply $target "$nick: your line is still wet. Wait ${wait}s before your next tournament cast."
            return
        }

        set loc [pval $nick location river]
        if {![boat_can_reach $nick $loc]} {
            set loc river
            setp $nick location river
        }

        set bait_count [bait_available $nick]
        if {$bait_count <= 0} {
            reply $target "$nick: you're out of bait. Use !fish bait to see the bait shop."
            return
        }

        if {[catch {db_begin} err]} {
            reply $target "$nick: the fishing database is busy. Try again in a moment."
            putlog "fishing.tcl: tournament transaction begin failed for $n: $err"
            return
        }
        # Defense-in-depth: fish_cmd already aborts any open transaction on
        # an uncaught error, but guard locally too so this function stays
        # safe even if ever called from a path that doesn't go through
        # fish_cmd's outer catch.
        set __code [catch {
        db_exec "UPDATE players SET casts=casts+1 WHERE nick='[sqlq $n]'"
        consume_bait $nick 1

        set rarity [choose_rarity $nick]
        set row [choose_fish $nick $loc $rarity]
        if {$row eq ""} {
            db_commit
            set last_fish($n) [now]
            reply $target "$nick: nothing bites [location_phrase $loc] this round. The pros pull ahead."
            return
        }

        set fishname [lindex $row 0]
        set minw [lindex $row 4]
        set maxw [lindex $row 5]
        set weight [roll_weight $nick $minw $maxw]
        set basevalue [lindex $row 6]
        set basexp [lindex $row 7]

        set power [fishing_power $nick]
        set req [required_tier_for_fish [lindex $row 3]]
        set gear_tier [max_gear_tier $nick]
        set player_level [pval $nick level 1]
        set fish_level [lindex $row 3]

        # Tournament casts use the same base curve as a normal cast, but with
        # a flat penalty on top -- competing against pro-level fisherman is
        # meant to be a harder proposition than an ordinary cast. Speed
        # trims that penalty back, since a faster angler gets more shots
        # and better hooksets under tournament pressure.
        set success 0.84
        set success [expr {$success + min(0.10, $power / 1000.0)}]
        if {$fish_level > $player_level} {
            set penalty [expr {min(0.28, ($fish_level - $player_level) / 140.0)}]
            set penalty [expr {$penalty * (1.0 - [stat_strength $nick] * 0.6)}]
            set success [expr {$success - $penalty}]
        }
        if {$gear_tier < $req} {
            set success [expr {$success - min(0.22, ($req - $gear_tier) * 0.055)}]
        } elseif {$gear_tier > $req} {
            set success [expr {$success + min(0.06, ($gear_tier - $req) * 0.02)}]
        }
        set success [expr {$success + [stat_drag $nick]}]
        set tourney_penalty [expr {0.18 * (1.0 - [stat_speed $nick] * 0.7)}]
        set success [expr {$success - $tourney_penalty}]
        set success [clamp $success 0.30 0.90]

        if {![chance $success]} {
            add_xp $nick [expr {round(2.0 + [level_reward_multiplier $nick] * 2.0)}]
            db_commit
            set last_fish($n) [now]
            reply $target "$nick casts against the field [location_phrase $loc]... the line goes slack. Another angler's shout carries across the water -- you're out of this round."
            return
        }

        set value [expr {round($basevalue * (0.78 + rand()*0.58) * [rarity_multiplier $rarity] * 4 * [tournament_reward_multiplier $nick])}]
        set xp [expr {round($basexp * (0.80 + rand()*0.45) * (1.0 + [xp_level_bonus $nick]) * 2 * [tournament_reward_multiplier $nick])}]

        incp $nick money $value
        incp $nick fish_caught 1
        switch -nocase -- $rarity {
            rare {incp $nick rare_caught 1}
            super {incp $nick super_caught 1}
            elite {incp $nick elite_caught 1}
            legendary {incp $nick legendary_caught 1}
            ancient {incp $nick ancient_caught 1}
            relic {incp $nick relic_caught 1}
        }
        set levels [add_xp $nick $xp]
        set month [clock format [now] -format "%Y-%m"]
        db_exec "INSERT INTO catches(nick,fish,rarity,location,weight,value,xp,ts,month) VALUES('[sqlq $n]','[sqlq $fishname]','[sqlq $rarity]','[sqlq $loc]',$weight,$value,$xp,[now],'[sqlq $month]')"

        # Roll the rival's catch fresh for this round only -- nothing about
        # it is stored. Beating them awards a big tournament-points bonus on
        # top of the normal weight/rarity scoring; losing to them still
        # banks the catch, but only the base points.
        set rival [tournament_rival]
        set rival_name [lindex $rival 0]
        set rival_skill [lindex $rival 1]
        set rival_weight [expr {round((3.0 + rand() * 27.0) * $rival_skill * 10.0) / 10.0}]

        set tpoints [expr {int($weight * 2.0 + $xp / 100.0 * [rarity_multiplier $rarity])}]
        if {$rarity eq "relic"} {incr tpoints 500} elseif {$rarity eq "ancient"} {incr tpoints 250} elseif {$rarity eq "legendary"} {incr tpoints 100}

        set beat_rival [expr {$weight > $rival_weight}]
        if {$beat_rival} {
            set tpoints [expr {int($tpoints * 1.5) + 50}]
        }
        incp $nick tournament_points $tpoints
        if {$weight > [pval $nick tournament_biggest 0]} {
            setp $nick tournament_biggest $weight
        }
        setp $nick last_catch "$fishname|$weight|$rarity|$loc"

        set label [string totitle $rarity]
        set lvl [pval $nick level 1]
        set tier [tier_for_level $lvl]
        set line "$nick lands a $label $fishname [location_phrase $loc] — +$xp XP, [money $value]."
        if {$beat_rival} {
            append line " $rival_name weighed in at [format %.1f $rival_weight] lb -- \002YOU TAKE THE ROUND!\002 +$tpoints tournament pts."
        } else {
            append line " $rival_name edges you out with [format %.1f $rival_weight] lb this round. +$tpoints tournament pts."
        }
        if {$rarity in {super elite legendary ancient relic}} {
            append line " BIG CATCH!"
        }
        if {$levels > 0} {
            append line " LEVEL UP: $lvl ($tier)!"
        }
        db_commit
        set last_fish($n) [now]
        reply $target $line
        } result opts]
        if {$__code == 0 || $__code == 2} {
            return -options $opts $result
        }
        catch {db_abort}
        return -options $opts $result
    }


    proc levenshtein {a b} {
        set la [string length $a]
        set lb [string length $b]
        if {$la == 0} { return $lb }
        if {$lb == 0} { return $la }
        set prev {}
        for {set j 0} {$j <= $lb} {incr j} { lappend prev $j }
        for {set i 1} {$i <= $la} {incr i} {
            set cur [list $i]
            set ca [string index $a [expr {$i-1}]]
            for {set j 1} {$j <= $lb} {incr j} {
                set cb [string index $b [expr {$j-1}]]
                set cost [expr {$ca eq $cb ? 0 : 1}]
                set del [expr {[lindex $prev $j] + 1}]
                set ins [expr {[lindex $cur [expr {$j-1}]] + 1}]
                set sub [expr {[lindex $prev [expr {$j-1}]] + $cost}]
                lappend cur [expr {min(min($del,$ins),$sub)}]
            }
            set prev $cur
        }
        return [lindex $prev end]
    }

    proc suggest_item {item {nick ""}} {
        variable gear
        variable boats
        variable sonars
        variable clothing
        variable baits

        set needle [string tolower $item]
        set candidates {}
        foreach data [list $gear $boats $sonars $clothing] {
            foreach entry $data {
                set kind [lindex $entry 0]
                set name [lindex $entry 1]
                # Skip gear the player already has at this tier or better --
                # no point suggesting a downgrade or a sidegrade they own.
                if {$nick ne "" && $kind in {rod reel line tackle}} {
                    set tier [lindex $entry 2]
                    set current [pval $nick $kind ""]
                    set curinfo [item_info gear $current]
                    if {$curinfo ne "" && [tier_num [lindex $curinfo 2]] >= [tier_num $tier]} {
                        continue
                    }
                }
                lappend candidates $name
            }
        }
        foreach b $baits {
            lappend candidates [lindex $b 0]
        }
        lappend candidates "dynamite" "beer"

        # Exact substring match first (e.g. "rod" -> cheapest eligible "...Rod").
        foreach name $candidates {
            if {[string first $needle [string tolower $name]] >= 0} {
                return $name
            }
        }

        # Otherwise rank by edit-distance similarity between typed words and
        # each candidate's words (e.g. "noive" is close to "Novice").
        set needle_words [split $needle " "]
        set best ""
        set best_dist 999999
        foreach name $candidates {
            set name_words [split [string tolower $name] " "]
            set total 0
            foreach w $needle_words {
                if {$w eq ""} { continue }
                set mind 999999
                foreach nw $name_words {
                    set d [levenshtein $w $nw]
                    if {$d < $mind} { set mind $d }
                }
                incr total $mind
            }
            if {$total < $best_dist} {
                set best_dist $total
                set best $name
            }
        }
        # Only suggest if it's a reasonably close typo, not a wild guess.
        if {$best_dist > 4} { return "" }
        return $best
    }

    proc buy_impl {nick target item} {
        ensure_player $nick
        set money_have [pval $nick money 0]

        # Gear.
        foreach kind {gear boat sonar clothing} {
            set info [item_info $kind $item]
            if {$info ne ""} {
                set price [lindex $info 3]
                set type [lindex $info 0]
                set tier [lindex $info 2]
                if {$type eq "rod" || $type eq "reel" || $type eq "line" || $type eq "tackle"} {
                    set current [pval $nick $type ""]
                    set curinfo [item_info gear $current]
                    if {$curinfo ne "" && [tier_num [lindex $curinfo 2]] >= [tier_num $tier]} {
                        reply $target "$nick: you already have a $tier-or-better $type."
                        return
                    }
                } elseif {[string equal -nocase [pval $nick $type ""] [lindex $info 1]]} {
                    # Boats, sonar and clothing had no such check, so
                    # re-buying what you already had equipped just took the
                    # money (up to $3,500,000 for a Relic Deepwater).
                    reply $target "$nick: you already have the [lindex $info 1] equipped."
                    return
                }
                if {$money_have < $price} {
                    reply $target "$nick: $item costs [money $price]; you have [money $money_have]."
                    return
                }
                # Level gating removed: any item is purchasable at any level,
                # limited only by whether the player can afford it.
                incp $nick money [expr {-$price}]
                if {$kind eq "gear"} {
                    setp $nick $type $item
                } elseif {$kind eq "clothing"} {
                    setp $nick $type $item
                } else {
                    setp $nick $kind $item
                }
                reply $target "$nick bought $item for [money $price]."
                return
            }
        }

        # Bait.
        variable baits
        foreach b $baits {
            if {[string equal -nocase [lindex $b 0] $item]} {
                set price [lindex $b 1]
                set count 5
                set total [expr {$price * $count}]
                if {$money_have < $total} {
                    reply $target "$nick: 5x $item costs [money $total]."
                    return
                }
                incp $nick money [expr {-$total}]
                set current_bait [pval $nick bait ""]
                if {![string equal -nocase $current_bait [lindex $b 0]]} {
                    # Switching lures drops whatever charge was left on the old one.
                    setp $nick bait_uses_left 0
                }
                setp $nick bait [lindex $b 0]
                set got [add_bait $nick $count]
                set capnote ""
                if {$got < $count} {
                    set capnote " Only $got fit -- your bait capacity is [bait_capacity $nick]; buy a better jacket/pants to carry more."
                }
                reply $target "$nick bought 5x [lindex $b 0] for [money $total] (each lasts up to [bait_uses_per_item] casts).$capnote"
                return
            }
        }

        if {[string equal -nocase $item "dynamite"]} {
            set total 500
            if {$money_have < $total} {
                reply $target "$nick: dynamite costs [money $total] each."
                return
            }
            incp $nick money [expr {-$total}]
            incp $nick dynamite 1
            reply $target "$nick bought 1 stick of dynamite for [money $total]. It reduces fish rewards and drops."
            return
        }

        if {[string equal -nocase $item "beer"]} {
            set total 75
            if {$money_have < $total} {
                reply $target "$nick: beer costs [money $total]."
                return
            }
            incp $nick money [expr {-$total}]
            incp $nick beer 1
            reply $target "$nick bought 1 beer for [money $total]."
            return
        }

        set suggestion [suggest_item $item $nick]
        if {$suggestion ne ""} {
            reply $target "$nick: item not found. Did you mean '$suggestion'? Use !fish shop, !fish bait, !fish boats or !fish sonar."
        } else {
            reply $target "$nick: item not found. Use !fish shop, !fish bait, !fish boats or !fish sonar."
        }
    }

    proc buy {nick target item} {
        # Buying performs a read-then-write (balance check followed by debit).
        # Serialize the whole operation so concurrent/re-entrant handlers
        # cannot spend the same balance twice or partially apply a purchase.
        ensure_player $nick
        if {[catch {db_begin} err]} {
            reply $target "$nick: the fishing database is busy. Try again in a moment."
            return
        }
        set code [catch {buy_impl $nick $target $item} result opts]
        if {$code == 0 || $code == 2} {
            if {[catch {db_commit} cerr]} {
                catch {db_abort}
                putlog "fishing.tcl: buy commit failed for [normalize_nick $nick]: $cerr"
                reply $target "$nick: purchase could not be completed. No changes were saved."
                return
            }
            return -options $opts $result
        }
        catch {db_abort}
        return -options $opts $result
    }

    # The free kit every new player starts with (the players table's column
    # defaults), plus anything that isn't a real item at all.
    proc starter_item {slot name} {
        if {$name eq "" || [string equal -nocase $name "None"] || [string equal -nocase $name "Shore"]} { return 1 }
        if {$slot in {rod reel line tackle} &&
            [string equal -nocase $name "Rookie [string totitle $slot]"]} { return 1 }
        return 0
    }

    proc equip_impl {nick target item} {
        ensure_player $nick
        set n [normalize_nick $nick]

        # Only items the player actually holds in their inventory (i.e. drops)
        # can be equipped this way; the shop remains the way to buy gear
        # outright. This lets a dropped Relic item found via jumping fish or
        # a wildlife encounter actually be used without repaying for it.
        set have [db_one "SELECT qty AS value FROM inventory WHERE nick='[sqlq $n]' AND item='[sqlq $item]' COLLATE NOCASE" 0]
        if {$have <= 0} {
            reply $target "$nick: you don't have '$item' in your inventory. Check !fish inventory."
            return
        }

        # Resolve the canonical item name/kind/slot from the gear tables so
        # capitalization from the inventory row is used consistently.
        foreach kind {gear boat sonar clothing} {
            set info [item_info $kind $item]
            if {$info eq ""} { continue }
            set canon_item [lindex $info 1]
            # gear/clothing rows carry their slot (rod, reel, jacket...) in
            # field 0; boats and sonar use the kind itself as the column.
            set slot [expr {$kind in {gear clothing} ? [lindex $info 0] : $kind}]
            set old [pval $nick $slot ""]
            if {[string equal -nocase $old $canon_item]} {
                reply $target "$nick: you already have $canon_item equipped."
                return
            }
            setp $nick $slot $canon_item
            db_exec "UPDATE inventory SET qty=qty-1 WHERE nick='[sqlq $n]' AND item='[sqlq $canon_item]' COLLATE NOCASE"
            # The item being replaced goes back into the inventory -- it
            # used to just vanish, so equipping a drop over a bought
            # $1.5M rod destroyed the rod. Starter kit (Rookie gear,
            # Shore, None) isn't returned: everyone gets it free, and
            # returning it would hand out free sellable items.
            set note ""
            if {![starter_item $slot $old] && [add_inventory_item $nick $old 1]} {
                set note " Your $old went back into your inventory."
            }
            reply $target "$nick equipped $canon_item.$note"
            return
        }
        reply $target "$nick: '$item' isn't equippable gear. Use !fish inventory to see what you're holding."
    }

    proc equip {nick target item} {
        # Same read-then-write concern as buy: checking inventory qty then
        # decrementing it must be atomic against concurrent/re-entrant calls.
        ensure_player $nick
        if {[catch {db_begin} err]} {
            reply $target "$nick: the fishing database is busy. Try again in a moment."
            return
        }
        set code [catch {equip_impl $nick $target $item} result opts]
        if {$code == 0 || $code == 2} {
            if {[catch {db_commit} cerr]} {
                catch {db_abort}
                putlog "fishing.tcl: equip commit failed for [normalize_nick $nick]: $cerr"
                reply $target "$nick: equip could not be completed. No changes were saved."
                return
            }
            return -options $opts $result
        }
        catch {db_abort}
        return -options $opts $result
    }

    proc use_beer_impl {nick target} {
        ensure_player $nick
        set count [pval $nick beer 0]
        if {$count <= 0} {
            reply $target "$nick: you're out of beer. Buy one with !fish buy beer."
            return
        }
        incp $nick beer -1
        setp $nick beer_until [expr {[now] + 1800}]
        reply $target "$nick cracks a beer and settles in. Fishing luck is boosted for 30 minutes."
    }

    proc use_beer {nick target} {
        # The balance check and decrement must be one transaction so two
        # re-entrant commands cannot consume the same beer.
        ensure_player $nick
        if {[catch {db_begin} err]} {
            reply $target "$nick: the fishing database is busy. Try again in a moment."
            return
        }
        set code [catch {use_beer_impl $nick $target} result opts]
        if {$code == 0 || $code == 2} {
            if {[catch {db_commit} cerr]} {
                catch {db_abort}
                putlog "fishing.tcl: beer commit failed for [normalize_nick $nick]: $cerr"
                reply $target "$nick: beer use could not be completed. No changes were saved."
                return
            }
            return -options $opts $result
        }
        catch {db_abort}
        return -options $opts $result
    }

    # --------------------------- PROFILE/UI ---------------------------------
    proc player_exists {nick} {
        set n [normalize_nick $nick]
        return [expr {[db_one "SELECT count(*) AS value FROM players WHERE nick='[sqlq $n]'" 0] > 0}]
    }

    proc show_stats {nick target {who ""}} {
        variable max_level
        set self [expr {$who eq "" || [normalize_nick $who] eq [normalize_nick $nick]}]
        if {$who eq ""} {set who $nick}
        if {$self} {
            ensure_player $who
        } elseif {![player_exists $who]} {
            # Don't silently create a DB row for an arbitrary looked-up name --
            # that would let anyone spam-grow the players table by querying
            # made-up nicks.
            reply $target "$nick: no angler named \"$who\" found."
            return
        }
        set lvl [pval $who level 1]
        set xp [pval $who xp 0]
        set tier [tier_for_level $lvl]
        set money_have [pval $who money 0]
        set caught [pval $who fish_caught 0]
        set casts [pval $who casts 0]
        set rare [pval $who rare_caught 0]
        set super [pval $who super_caught 0]
        set elite [pval $who elite_caught 0]
        set leg [pval $who legendary_caught 0]
        set ancient [pval $who ancient_caught 0]
        set relic [pval $who relic_caught 0]
        set meg [pval $who megalodon_caught 0]
        set jumped [pval $who jumpfish_caught 0]
        set points [pval $who tournament_points 0]
        set biggest [pval $who tournament_biggest 0]

        # "to next" now reports XP REMAINING, not the flat cost of the level.
        # $xp is a cumulative lifetime total, so printing xp_needed here told
        # a player two XP short of levelling that they still had the entire
        # level's worth to go.
        if {$lvl < $max_level} {
            set remaining [expr {[total_xp_for_level [expr {$lvl + 1}]] - $xp}]
            if {$remaining < 0} { set remaining 0 }
        } else {
            set remaining 0
        }
        reply $target "$who — Lv.$lvl $tier | [money $money_have] | XP $xp ($remaining to next) | Fish $caught/$casts"
        reply $target "Rare $rare | Super $super | Elite $elite | Legendary $leg | Ancient $ancient | Relic $relic | Megalodon $meg | Jumpers $jumped | Tournament $points pts | Biggest [format %.1f $biggest] lb"
        set drag_pct [format %.1f [expr {[stat_drag $who] * 100}]]
        set tackle_pct [format %.1f [expr {[stat_tacklebox $who] * 100}]]
        set strength_pct [format %.1f [expr {[stat_strength $who] * 100}]]
        set speed_pct [format %.1f [expr {[stat_speed $who] * 100}]]
        set luck_pct [format %.1f [expr {[stat_luck $who] * 100}]]
        reply $target "Drag +${drag_pct}% (line-break resistance) | Tackle +${tackle_pct}% (rare-fish luck) | Strength +${strength_pct}% (bigger fish, safer boat) | Speed +${speed_pct}% (faster casts & tournaments) | Luck +${luck_pct}% (rarity bonus: level+beer+Megalodon Tooth+Luck Gem)"
    }

    proc show_player_gear {nick target} {
        ensure_player $nick

        set rod [pval $nick rod "Rookie Rod"]
        set reel [pval $nick reel "Rookie Reel"]
        set line [pval $nick line "Rookie Line"]
        set tackle [pval $nick tackle "Rookie Tackle"]
        set boat [pval $nick boat "Shore"]
        set sonar [pval $nick sonar "None"]

        # !fish gear is the player's equipped gear sheet.  Keep these
        # equipment bonuses separate from the four passive Tackle Box stats.
        reply $target "$nick Gear: Rod=$rod | Reel=$reel | Line=$line | Tackle=$tackle"
        reply $target "Boat=$boat | Sonar=$sonar"
        reply $target "Clothing: Jacket=[pval $nick jacket None] | Pants=[pval $nick pants None] | Bait capacity=[bait_capacity $nick]"
        reply $target "Bait=[pval $nick bait] ([bait_available $nick] casts left) | Dynamite=[pval $nick dynamite] | Beer=[pval $nick beer]"
    }

    proc show_tacklebox {nick target} {
        ensure_player $nick

        # PLAYER-ONLY: all four core stats increase with player level.
        set drag_level [format %.1f [expr {[stat_drag_level $nick] * 100}]]
        set tackle_level [format %.1f [expr {[stat_tacklebox_level $nick] * 100}]]
        set strength_level [format %.1f [expr {[stat_strength_level $nick] * 100}]]
        set speed_level [format %.1f [expr {[stat_speed_level $nick] * 100}]]

        # EQUIPMENT-ONLY: rounded independently, same as the level figures
        # above, so the displayed level + gear figures always sum to the
        # displayed complete total below (no rounding-artifact mismatch).
        set drag_gear [format %.1f [expr {[stat_drag_gear $nick] * 100}]]
        set tackle_gear [format %.1f [expr {[stat_tacklebox_gear $nick] * 100}]]
        set strength_gear [format %.1f [expr {[stat_strength_gear $nick] * 100}]]
        set speed_gear [format %.1f [expr {[stat_speed_gear $nick] * 100}]]

        # COMPLETE: derived from the rounded level + rounded gear figures
        # above (not from re-rounding the raw unrounded total), guaranteeing
        # the three displayed numbers always add up exactly.
        set drag_total [format %.1f [expr {$drag_level + $drag_gear}]]
        set tackle_total [format %.1f [expr {$tackle_level + $tackle_gear}]]
        set strength_total [format %.1f [expr {$strength_level + $strength_gear}]]
        set speed_total [format %.1f [expr {$speed_level + $speed_gear}]]
        set luck_pct [format %.1f [expr {[stat_luck $nick] * 100}]]

        reply $target "$nick TackleBox (player stats): Drag +${drag_level}% | Tackle +${tackle_level}% | Strength +${strength_level}% | Speed +${speed_level}%"
        reply $target "Equipment bonus: Drag +${drag_gear}% | Tackle +${tackle_gear}% | Strength +${strength_gear}% | Speed +${speed_gear}%"
        reply $target "Complete with equipment: Drag +${drag_total}% | Tackle +${tackle_total}% | Strength +${strength_total}% | Speed +${speed_total}% | Luck +${luck_pct}%"
    }

    proc show_gear {nick target} {

        variable gear
        array set bytype {}
        foreach g $gear {
            set type [lindex $g 0]
            set tier [lindex $g 2]
            set price [lindex $g 3]
            lappend bytype($type) "$tier=[money $price]"
        }
        reply $target "\002Rod:\002 [join $bytype(rod) " | "]"
        reply $target "\002Reel:\002 [join $bytype(reel) " | "]"
        reply $target "\002Line:\002 [join $bytype(line) " | "]"
        reply $target "\002Tackle:\002 [join $bytype(tackle) " | "]"
        reply $target "Buy with !fish buy <Tier> <Rod|Reel|Line|Tackle>, e.g. !fish buy Veteran Rod. See !fish stats for your currently equipped gear."
    }

    proc show_tiers {nick target} {
        variable gear
        array set bonus {}
        foreach g $gear {
            set type [lindex $g 0]
            set tier [lindex $g 2]
            set stat [lindex $g 4]
            set bonus($type,$tier) $stat
        }
        set tiers {Rookie Novice Veteran Pro Elite Legendary Ancient Relic}
        set levels {1-9 10-34 35-79 80-149 150-249 250-349 350-449 450-500}
        reply $target "\002TIERS:\002 stat bonus per equipped piece, by tier:"
        foreach t $tiers lvl $levels {
            reply $target "\002$t\002 (lvl $lvl): Rod+$bonus(rod,$t) | Reel+$bonus(reel,$t) | Line+$bonus(line,$t) | Tackle+$bonus(tackle,$t)"
        }
        reply $target "Use !fish gears for tier prices, or !fish buy <Tier> <Rod|Reel|Line|Tackle> to purchase."
    }

    proc show_shop {nick target} {
        reply $target "\002Gear:\002 !fish buy <Rookie/Novice/Veteran/Pro/Elite/Legendary/Ancient/Relic Rod|Reel|Line|Tackle>"
        reply $target "\002Boats:\002 !fish boats | \002Clothing:\002 !fish clothing | \002Bait:\002 !fish bait | \002Sonar:\002 !fish sonar"
        reply $target "\002Special:\002 !fish buy dynamite (fast but reduced drops/prizes) | !fish buy beer (30m luck)"
        reply $target "Use !fishhelp for full explanations of gear, boats, clothing, bait and sonar."
    }

    proc show_bait {nick target} {
        variable baits
        set out {}
        foreach b $baits {
            lappend out "[lindex $b 0]:[money [lindex $b 1]]/5"
        }
        reply $target "Bait shop — buying 5 also equips it, each lasts [bait_uses_per_item] casts (capacity [bait_capacity $nick]): [join $out " | "]"
    }

    proc show_boats {nick target} {
        variable boats
        set out {}
        foreach b $boats {
            lappend out "[lindex $b 1] ([lindex $b 2]) [money [lindex $b 3]]"
        }
        reply $target [join $out " | "]
    }

    proc show_sonar {nick target} {
        variable sonars
        set out {}
        foreach s $sonars {
            lappend out "[lindex $s 1] ([lindex $s 2]) [money [lindex $s 3]]"
        }
        reply $target [join $out " | "]
    }

    proc clothing_by_tier {kind tier} {
        variable clothing
        foreach c $clothing {
            if {[lindex $c 0] eq $kind && [string equal -nocase [lindex $c 2] $tier]} {
                return $c
            }
        }
        return ""
    }

    proc show_clothing {nick target} {
        set tiers {Rookie Novice Veteran Pro Elite Legendary Ancient Relic}
        foreach tier $tiers {
            set j [clothing_by_tier jacket $tier]
            set p [clothing_by_tier pants $tier]
            if {$j eq "" || $p eq ""} { continue }
            reply $target "$tier Jacket [money [lindex $j 3]] | $tier Pants [money [lindex $p 3]]"
        }
    }

    proc show_jackets {nick target} {
        variable clothing
        set out {}
        foreach c $clothing {
            if {[lindex $c 0] ne "jacket"} { continue }
            lappend out "[lindex $c 2] Jacket [money [lindex $c 3]]"
        }
        reply $target [join $out " | "]
    }

    proc show_pants {nick target} {
        variable clothing
        set out {}
        foreach c $clothing {
            if {[lindex $c 0] ne "pants"} { continue }
            lappend out "[lindex $c 2] Pants [money [lindex $c 3]]"
        }
        reply $target [join $out " | "]
    }

    proc show_current_location {nick target} {
        set cur [pval $nick location river]
        reply $target "$nick: you are currently fishing [location_phrase $cur]."
    }

    proc show_locations {nick target} {
        set out {}
        set lvl [pval $nick level 1]
        set cur [pval $nick location river]
        foreach x [location_list] {
            set loc [lindex $x 0]
            set req [lindex $x 3]
            set status [expr {$lvl >= $req ? "OPEN" : "Lv.$req"}]
            if {$loc eq $cur} {
                append status " (here)"
            }
            lappend out "[lindex $x 1]=$status"
        }
        reply $target [join $out " | "]
    }

    proc show_inventory {nick target} {
        ensure_player $nick
        set n [normalize_nick $nick]
        set out {}
        variable db
        variable db_ready
        if {!$db_ready} {
            reply $target "$nick: inventory is unavailable right now."
            return
        }
        $db eval "SELECT item,qty FROM inventory WHERE nick='[sqlq $n]' AND qty>0 ORDER BY item" r {
            lappend out "$r(item) x$r(qty)"
        }
        if {[llength $out] == 0} {
            reply $target "$nick: inventory is empty."
        } else {
            reply $target "$nick inventory: [join $out " | "]"
        }
    }

    proc show_tournament {nick target} {
        ensure_tournament
        variable month_key
        set name [db_one "SELECT name AS value FROM tournament WHERE month='[sqlq $month_key]'" "Fishing Classic"]
        set prize [db_one "SELECT prize AS value FROM tournament WHERE month='[sqlq $month_key]'" 250000]
        reply $target "$name — monthly prize: [money $prize]. Your score: [pval $nick tournament_points 0] pts, biggest: [format %.1f [pval $nick tournament_biggest 0]] lb"
        set top [tournament_top]
        set i 1
        foreach r $top {
            reply $target "#$i [lindex $r 0] — [lindex $r 1] pts — [format %.1f [lindex $r 2]] lb"
            incr i
        }
    }

    proc show_catches {nick target} {
        variable db
        variable db_ready
        if {!$db_ready} {
            reply $target "Fishing database is unavailable."
            return
        }
        set n [normalize_nick $nick]
        set rows {}
        $db eval {SELECT fish,weight FROM catches WHERE nick=$n ORDER BY weight DESC LIMIT 10} row {
            lappend rows [list $row(fish) $row(weight)]
        }
        catch {unset row}
        if {[llength $rows] == 0} {
            reply $target "$nick: no catches on record yet."
            return
        }
        set out {}
        set i 1
        foreach r $rows {
            lappend out "$i. [lindex $r 0] [format %.0f [lindex $r 1]] lbs"
            incr i
        }
        reply $target "$nick's biggest catches: [join $out " | "]"
    }

    proc leaderboard {nick target} {
        variable db
        variable db_ready
        if {!$db_ready} {
            reply $target "Fishing database is unavailable."
            return
        }
        set rows {}
        $db eval {SELECT nick,level,money,fish_caught FROM players ORDER BY level DESC,xp DESC LIMIT 10} row {
            lappend rows [list $row(nick) $row(level) $row(money) $row(fish_caught)]
        }
        catch {unset row}
        set i 1
        set out {}
        foreach r $rows {
            lappend out "#$i [lindex $r 0] Lv.[lindex $r 1] [money [lindex $r 2]] fish:[lindex $r 3]"
            incr i
        }
        if {[llength $out] == 0} {
            reply $target "Fishing leaderboard: no players yet."
        } else {
            reply $target "Fishing leaderboard: [join $out " | "]"
        }
    }

    # ----------------------------- HELP -------------------------------------
    # Dedicated !fishhelp is integrated into this single fishing script.
    # !fish help is intentionally not supported.
    namespace eval fishhelp {
        variable trigger "!fishhelp"
        variable flags "-"
        variable output "notice"
        variable ratelimit_secs 15
        variable last
        array set last {}
        # Hardening against unbounded growth: nick!host keys accumulate
        # forever if never pruned (new/changing hosts, spoofed nicks, or
        # just a long-running bot with many distinct callers). Prune
        # stale entries periodically, plus a hard cap as a backstop.
        variable last_prune 0
        variable prune_interval 600
        variable retention_secs 3600
        variable max_entries 2000

        proc safe {s} {
            regsub -all {[\x00-\x01\x03-\x1f\x7f-\x9f\u2028-\u202e\u2066-\u2069]} $s "" s
            return [string range $s 0 7999]
        }

        proc b {s} {
            return "\x02$s\x02"
        }

        proc send {nick chan text} {
            variable output
            set text [safe $text]
            switch -- $output {
                channel { set target $chan }
                msg { set target $nick }
                default { set target $nick }
            }
            if {$target eq ""} { return }
            # puthelp, not putserv. cmd below fires thirteen of these back to
            # back for a single !fishhelp; putserv pushes straight onto the
            # server queue with no rate limiting, which is a reliable way to
            # earn an "Excess Flood" disconnect on a strict ircd -- especially
            # since !fishhelp is public and only rate-limited per nick!host,
            # so a handful of users can trigger it at once. puthelp is the
            # queue meant for exactly this kind of bulk informational output,
            # and is what ::fishing::reply already uses.
            #
            # Lines are also wrapped rather than truncated -- the ENCOUNTERS
            # topic alone is well over 400 characters and its tail was being
            # cut off by the old safe{} clamp.
            foreach line [::fishing::wrap_lines $text 400] {
                switch -- $output {
                    channel - msg { puthelp "PRIVMSG $target :$line" }
                    default { puthelp "NOTICE $target :$line" }
                }
            }
        }

        proc prune_last {} {
            variable last
            variable last_prune
            variable prune_interval
            variable retention_secs
            variable max_entries
            set now [clock seconds]
            if {($now - $last_prune) < $prune_interval} { return }
            set last_prune $now
            foreach id [array names last] {
                if {($now - $last($id)) >= $retention_secs} { unset last($id) }
            }
            # Backstop: if something pathological keeps the array huge even
            # after a time-based prune, drop it entirely rather than let it
            # grow without bound. Worst case is a few users get an extra
            # !fishhelp reply sooner than the ratelimit intends.
            if {[array size last] > $max_entries} {
                array unset last
            }
        }

        proc ratelimited {nick host} {
            variable ratelimit_secs
            variable last
            prune_last
            if {$ratelimit_secs <= 0} { return 0 }
            set id [string tolower "$nick!$host"]
            set now [clock seconds]
            if {[info exists last($id)] && ($now - $last($id)) < $ratelimit_secs} {
                return 1
            }
            set last($id) $now
            return 0
        }

        proc cmd {nick host hand chan text} {
            # Public player help only. Administrative/configuration controls
            # are deliberately kept out of !fishhelp and documented by
            # !fishadmin help for authorized users.
            if {[string trim $text] ne ""} { return }
            if {[ratelimited $nick $host]} { return }

            # Public help topics are kept in alphabetical order for quick scanning.
            send $nick $chan "[b BAIT:] Cut Bait, Deepwater Lure, Leech, Minnow, Premium Jig, Relic Lure, Shad, Shrimp, Squid, Worm"
            send $nick $chan "[b BOSSES:] Megalodon requires level 200+ and Open Ocean. Titanosaur requires level 500 and Open Ocean. Orca sightings need level 75+, Great White level 50+; all four are Open Ocean only."
            send $nick $chan "[b BOOSTS:] !fish buy beer then !fish beer for a 30-minute luck boost. !fish buy dynamite then !fish dynamite for a fast catch attempt with reduced rewards and no drops. Luck also rises slowly with level, and permanently with a Megalodon Tooth (+50%) or a Perfect Luck Gem (+100%); neither can be sold."
            send $nick $chan "[b ENCOUNTERS:] Jumping fish, Orcas and Great Whites can appear randomly. Use !fish net, !fish orca or !fish shark to take them on; Megalodon and Titanosaur are rarer ocean bosses. Engaging is always optional -- ignore a sighting and cast again and it simply moves on."
            send $nick $chan "[b SINKING:] Only FIGHTING a sighting can sink your boat -- ignoring one is always safe. Orcas and Great Whites each have a 5% chance to sink your boat and cannot sink an Ancient-tier or better boat at all. Megalodon sinks at a flat 15% and Titanosaur at a flat 20% -- both regardless of boat tier and player level, with no exceptions. Each Titanosaur Heart you hold lowers every one of those chances by a flat 10%, stacking twice at most (20% off), and is never consumed."
            send $nick $chan "[b FISHING:] !fish cast | !fish <location>"
            send $nick $chan "[b GEARS:] Bait, Boats, Clothing, Line, Reel, Rod, Sonar, Tackle. Browse with !fish gears (tier prices), !fish tiers (stat per tier), !fish boats, !fish sonar, !fish bait, !fish clothing, !fish jacket, !fish pants."
            send $nick $chan "[b LOCATIONS:] bay, biglake, greatlakes, lake, mountain, ocean, river, stream"
            send $nick $chan "[b PLAYER:] !fish catches | clothing | equip <item> | gear | inventory | location | locations | stats \[nick\] | shop | tacklebox"
            send $nick $chan "[b PROGRESSION:] Earn XP and money from catches, encounters, tournaments and bosses. XP needed per level rises with level; rewards also increase, so level 500 is a long-term progression target, not a year-long grind."
            send $nick $chan "[b SHOP:] !fish buy <item> | !fish equip <item> (uses a dropped item from your inventory) | !fish sell <item|all> | !fish shop"
            send $nick $chan "[b SPECIAL:] !fish leaderboard | !fish standings | !fish tournament"
            send $nick $chan "[b TIERS:] Rookie 1-9 | Novice 10-34 | Veteran 35-79 | Pro 80-149 | Elite 150-249 | Legendary 250-349 | Ancient 350-449 | Relic 450-500"
            send $nick $chan "[b TIP:] Better gear, bait, boats and sonar improve fishing power, rare-fish odds, survivability and access to harder waters."
        }
        # (Bind lives in the BINDS section at the bottom of this file --
        # see the note there. $trigger/$flags remain the documented knobs.)
    }

    # ----------------------------- SELL -------------------------------------

    # Flavor/trophy drops that carry no gear stats of their own -- these only
    # ever sit in the inventory table, so give them a flat, tier-scaled sell
    # price rather than trying to look them up in item_info.
    proc trophy_sell_price {item} {
        switch -nocase -- $item {
            "Rookie Hook"   { return 25 }
            "Lucky Swivel"  { return 60 }
            "Steel Leader"  { return 150 }
            "Premium Hook"  { return 400 }
            "Deepwater Rig" { return 900 }
            "Ancient Hook"  { return 2500 }
            "Relic Hook"    { return 8000 }
        }
        return -1
    }

    # Items that grant a passive, non-consumed bonus for as long as they're
    # held (see fishing_power/luck/boat-sink code). Selling these would
    # silently strip an active buff, so they're not sellable.
    proc protected_inventory_item {item} {
        foreach p {"Perfect Luck Gem" "Titanosaur Heart" "Megalodon Tooth"} {
            if {[string equal -nocase $p $item]} { return 1 }
        }
        return 0
    }

    # Resale value of an inventory item: half the shop price for real
    # equippable gear/boat/sonar/clothing, the flat trophy price for pure
    # flavor drops, or -1 if it isn't sellable at all.
    proc inventory_sell_price {item} {
        foreach kind {gear boat sonar clothing} {
            set info [item_info $kind $item]
            if {$info ne ""} {
                set price [lindex $info 3]
                return [expr {int($price / 2)}]
            }
        }
        return [trophy_sell_price $item]
    }

    proc sell_one_impl {nick target item} {
        set n [normalize_nick $nick]
        set canon $item
        foreach kind {gear boat sonar clothing} {
            set info [item_info $kind $item]
            if {$info ne ""} { set canon [lindex $info 1] ; break }
        }
        # For flavor/trophy items not covered by item_info, resolve the
        # exact stored inventory row so the confirmation message below
        # always echoes the item's real casing, not whatever the player typed.
        set stored [db_one "SELECT item AS value FROM inventory WHERE nick='[sqlq $n]' AND item='[sqlq $canon]' COLLATE NOCASE" ""]
        if {$stored ne ""} { set canon $stored }
        set have [db_one "SELECT qty AS value FROM inventory WHERE nick='[sqlq $n]' AND item='[sqlq $canon]' COLLATE NOCASE" 0]
        if {$have <= 0} {
            reply $target "$nick: you don't have '$item' in your inventory. Check !fish inventory."
            return
        }
        if {[protected_inventory_item $canon]} {
            reply $target "$nick: $canon is an active bonus item and can't be sold."
            return
        }
        set price [inventory_sell_price $canon]
        if {$price < 0} {
            reply $target "$nick: $canon can't be sold."
            return
        }
        set total [expr {$price * $have}]
        db_exec "UPDATE inventory SET qty=0 WHERE nick='[sqlq $n]' AND item='[sqlq $canon]' COLLATE NOCASE"
        incp $nick money $total
        reply $target "$nick sold ${canon} x$have for [money $total]."
    }

    proc sell_all_impl {nick target} {
        set n [normalize_nick $nick]
        variable db
        variable db_ready
        if {!$db_ready} {
            reply $target "$nick: inventory is unavailable right now."
            return
        }
        set rows {}
        $db eval "SELECT item,qty FROM inventory WHERE nick='[sqlq $n]' AND qty>0" r {
            lappend rows [list $r(item) $r(qty)]
        }
        if {[llength $rows] == 0} {
            reply $target "$nick: your inventory is empty. Nothing to sell."
            return
        }
        set total 0
        set sold {}
        set skipped {}
        foreach row $rows {
            set item [lindex $row 0]
            set qty [lindex $row 1]
            if {[protected_inventory_item $item]} {
                lappend skipped $item
                continue
            }
            set price [inventory_sell_price $item]
            if {$price < 0} {
                lappend skipped $item
                continue
            }
            incr total [expr {$price * $qty}]
            db_exec "UPDATE inventory SET qty=0 WHERE nick='[sqlq $n]' AND item='[sqlq $item]' COLLATE NOCASE"
            lappend sold "${item} x$qty"
        }
        if {[llength $sold] == 0} {
            reply $target "$nick: nothing in your inventory can be sold right now."
            return
        }
        incp $nick money $total
        set msg "$nick sold [join $sold ", "] for [money $total]."
        if {[llength $skipped] > 0} {
            append msg " Kept (active bonus items): [join $skipped ", "]."
        }
        reply $target $msg
    }

    proc sell_impl {nick target arg} {
        ensure_player $nick
        if {[string equal -nocase $arg "all"]} {
            sell_all_impl $nick $target
            return
        }
        sell_one_impl $nick $target $arg
    }

    proc sell {nick target arg} {
        # Read-then-write against inventory qty and money, same as buy/equip.
        ensure_player $nick
        if {[catch {db_begin} err]} {
            reply $target "$nick: the fishing database is busy. Try again in a moment."
            return
        }
        set code [catch {sell_impl $nick $target $arg} result opts]
        if {$code == 0 || $code == 2} {
            if {[catch {db_commit} cerr]} {
                catch {db_abort}
                putlog "fishing.tcl: sell commit failed for [normalize_nick $nick]: $cerr"
                reply $target "$nick: sale could not be completed. No changes were saved."
                return
            }
            return -options $opts $result
        }
        catch {db_abort}
        return -options $opts $result
    }

    # -------------------------- PROFILE OWNERSHIP ---------------------------
    # Every identity the caller provably has right now, strongest first.
    proc caller_identities {nick hand chan} {
        set ids {}
        if {[llength [info commands ::getaccount]]} {
            if {![catch {::getaccount $nick $chan} acct] && $acct ne "" && $acct ne "*"} {
                lappend ids "a:[string tolower $acct]"
            }
        }
        if {$hand ne "" && $hand ne "*"} { lappend ids "h:[string tolower $hand]" }
        return $ids
    }

    # Commands that only read shared/public information. Everything else
    # acts on the caller's own profile and goes through profile_access.
    proc readonly_command {sub nwords} {
        if {$sub in {shop bait boats boat sonar gears tiers clothing clothes jacket
                     jackets pants leaderboard top standings stats catches gear
                     inventory inv tacklebox tackle_box tackleboxstats}} { return 1 }
        if {$sub in {locations location} && $nwords < 2} { return 1 }
        return 0
    }

    # Returns 1 if $nick may act on the profile named $nick: an unclaimed
    # profile accepts anyone (unless require_identity is set), a claimed one
    # only its owner.
    proc profile_access {nick hand chan target} {
        variable require_identity
        set ids [caller_identities $nick $hand $chan]
        set owner [expr {[player_exists $nick] ? [pval $nick owner ""] : ""}]
        if {$owner eq ""} {
            if {$require_identity && [llength $ids] == 0} {
                reply $target "$nick: you need to be identified (registered with services, or known to the bot) to fish here."
                return 0
            }
            return 1
        }
        if {$owner in $ids} { return 1 }
        reply $target "$nick: this fishing profile belongs to someone else. If it's yours, identify to services (or the bot) first."
        return 0
    }

    # Locks an existing, unclaimed profile to the caller's strongest
    # identity. Run after every command (see fish_cmd) rather than inside
    # profile_access, so a brand-new player's profile -- created partway
    # through their first command -- is claimed by that same command.
    proc claim_profile {nick hand chan} {
        set ids [caller_identities $nick $hand $chan]
        if {[llength $ids] == 0 || ![player_exists $nick]} { return }
        if {[pval $nick owner ""] ne ""} { return }
        set id [lindex $ids 0]
        setp $nick owner $id
        putlog "fishing.tcl: profile [normalize_nick $nick] locked to $id"
        reply [outdest $chan $nick] "$nick: your fishing profile is now locked to your [expr {[string match a:* $id] ? {services account} : {bot handle}}] -- nobody else using this nick can play on it."
    }

    # -------------------------- COMMAND PARSER ------------------------------
    proc command {nick uhost hand chan text} {
        variable last_cmd
        variable command_cooldown
        if {![channel_allowed $chan]} { return }
        set args [regexp -all -inline {\S+} $text]
        # Bare !fish is intentionally disabled. Manual fishing requires an
        # explicit subcommand such as !fish cast or !fish lake.
        if {[llength $args] == 0} { return }
        # Per-nick flood gate for every !fish command. Only casts had a
        # cooldown, so !fish shop (four lines), stats (three), an unknown
        # word, etc. could be repeated as fast as someone could type, each
        # time queueing more output. Casts still have their own, longer
        # cooldown on top of this.
        set lnick [normalize_nick $nick]
        set t [now]
        if {[info exists last_cmd($lnick)] && ($t - $last_cmd($lnick)) < $command_cooldown} { return }
        set last_cmd($lnick) $t
        # Self-throttled to once per 5 minutes. It used to run only from
        # can_fish, so the runtime arrays were never pruned on a channel
        # where people used commands but nobody happened to cast.
        prune_runtime_state
        catch {db_maintenance}
        set sub [string tolower [lindex $args 0]]
        set target [outdest $chan $nick]

        # Support natural multi-word location names ("!fish open ocean",
        # "!fish great lakes") by matching the whole remaining text against
        # known aliases before falling back to single-word dispatch. Only
        # kicks in when the first word alone isn't already a recognized
        # command or location, so existing single-word usage is untouched.
        if {![location_valid $sub]} {
            set alias_loc [location_alias_lookup [string tolower [join $args " "]]]
            if {$alias_loc ne ""} {
                set sub $alias_loc
                set args [list $alias_loc]
            }
        }

        if {![readonly_command $sub [llength $args]] &&
            ![profile_access $nick $hand $chan $target]} { return }

        # No ensure_player here any more: it created a permanent players row
        # for anyone who typed any !fish word at all, typos included. Every
        # path that changes player state already calls it itself.
        set ::fishing::month_key [clock format [now] -format "%Y-%m"]
        # finalize_old_tournaments takes a real write transaction
        # (BEGIN IMMEDIATE). Running it unconditionally on every single
        # command -- as this used to do -- means every !fish cast, !fish
        # stats, etc. pays for a transaction that has nothing to do on all
        # but (at most) the first command of a new month, and needlessly
        # takes a write lock on the hot path. Gate it on the month having
        # actually changed since we last confirmed it was handled; on
        # failure last_finalize_month is left alone so the very next
        # command retries instead of waiting for the following month.
        if {$::fishing::last_finalize_month ne $::fishing::month_key} {
            if {[finalize_old_tournaments]} {
                set ::fishing::last_finalize_month $::fishing::month_key
            }
        }
        ensure_tournament

        switch -nocase -- $sub {
            bait {show_bait $nick $target}
            beer {use_beer $nick $target}
            boats - boat {show_boats $nick $target}
            buy {
                if {[llength $args] < 2} {
                    show_shop $nick $target
                    return
                }
                set item [join [lrange $args 1 end] " "]
                buy $nick $target $item
            }
            cast {do_fish $nick $target $chan}
            catches {show_catches $nick $target}
            clothing - clothes {show_clothing $nick $target}
            jacket - jackets {show_jackets $nick $target}
            pants {show_pants $nick $target}
            danger - fishing - jumping - player - random - special - progression - tip - tips - encounters - bosses - boss - boosts - boost {
                # These are !fishhelp topics, not real subcommands. Silently
                # ignore rather than printing an "unknown command" error.
            }
            equip {
                if {[llength $args] < 2} {
                    reply $target "$nick: use !fish equip <item>, e.g. !fish equip Relic Fish Finder. See !fish inventory for what you're holding."
                    return
                }
                set item [join [lrange $args 1 end] " "]
                equip $nick $target $item
            }
            dynamite {
                if {[pval $nick dynamite 0] <= 0} {
                    buy $nick $target dynamite
                } else {
                    do_fish $nick $target $chan
                }
            }
            gear {show_player_gear $nick $target}
            gears {show_gear $nick $target}
            inventory - inv {show_inventory $nick $target}
            leaderboard - top {leaderboard $nick $target}
            locations - location {
                if {[llength $args] > 1} {
                    set loc [string tolower [lindex $args 1]]
                    if {![location_valid $loc]} {
                        show_locations $nick $target
                        return
                    }
                    if {![boat_can_reach $nick $loc]} {
                        reply $target "$nick: you cannot reach [location_label $loc] yet. Level up and buy the proper boat."
                        return
                    }
                    ensure_player $nick
                    setp $nick location $loc
                    reply $target "$nick travels to [location_label $loc]."
                    do_fish $nick $target $chan
                } elseif {$sub eq "location"} {
                    show_current_location $nick $target
                } else {
                    show_locations $nick $target
                }
            }
            megalodon - meg {do_megalodon $nick $target}
            orca - orcas {do_orca $nick $target}
            shark {do_greatwhite $nick $target}
            titanosaur - prehistoric - leviathan {do_titanosaur $nick $target}
            net {do_jump $nick $target}
            stats {
                set who [if {[llength $args] > 1} {string cat [lindex $args 1]} else {string cat $nick}]  ;# 2026-12 fix: if, not an expr ternary -- expr turned user input "nan" into a crash and "0x10"/"007" into other numbers
                show_stats $nick $target $who
            }
            sell {
                sell $nick $target [if {[llength $args] > 1} {string cat [join [lrange $args 1 end] " "]} else {string cat "all"}]  ;# 2026-12 fix: if, not an expr ternary -- expr turned user input "nan" into a crash and "0x10"/"007" into other numbers
            }
            shop {show_shop $nick $target}
            sonar {show_sonar $nick $target}
            standings {show_tournament $nick $target}
            tacklebox - tackle_box - tackleboxstats {show_tacklebox $nick $target}
            tiers {show_tiers $nick $target}
            tournament {do_tournament $nick $target}
            default {
                if {[location_valid $sub]} {
                    if {![boat_can_reach $nick $sub]} {
                        reply $target "$nick: that location is locked. Level up and upgrade your boat."
                        return
                    }
                    ensure_player $nick
                    setp $nick location $sub
                    do_fish $nick $target $chan
                } else {
                    reply $target "$nick: unknown command or location \"$sub\". Try !fishhelp."
                }
            }
        }
    }

    proc fish_cmd {nick uhost hand chan text} {
        # Never let one failed cast kill the public handler.  Always abort any
        # open transaction and send a useful response to the caller.
        if {[catch {command $nick $uhost $hand $chan $text} err opts]} {
            catch {db_abort}
            putlog "fishing.tcl: command error for $nick: $err"
            if {[dict exists $opts -errorinfo]} {
                putlog "fishing.tcl: $nick errorinfo: [dict get $opts -errorinfo]"
            }
            catch {reply [outdest $chan $nick] "$nick: fishing hit an internal error; your cast was not completed. Try again."}
        }
        if {[channel_allowed $chan]} {
            if {[catch {claim_profile $nick $hand $chan} err]} {
                putlog "fishing.tcl: profile claim failed for $nick: $err"
            }
        }
        return -code ok
    }

    # --------------------------- ADMIN --------------------------------------
    # SECURITY: being a channel op is a much weaker/looser bar than being a
    # recognized bot master (the "n" user flag) -- many channels hand out
    # ops liberally (services auto-op, other bots, etc.), and none of that
    # implies the bot's owner trusts that person with the game's economy.
    # Channel ops are allowed to view/tune non-destructive settings (config,
    # tournament, help), but granting money/XP/bait or wiping a player's
    # entire profile requires real bot-master (+n) access -- no op fallback.
    proc require_master {nick hand chan} {
        if {[matchattr $hand "n|n"]} { return 1 }
        reply [outdest $chan $nick] "$nick: this command requires bot-master (+n) access, not just channel op. (bot sees your hand as \"$hand\" on $chan)"
        return 0
    }

    proc admin_command {nick uhost hand chan text} {
        set args [regexp -all -inline {\S+} $text]
        set sub [if {[llength $args]} {string cat [string tolower [lindex $args 0]]} else {string cat ""}]  ;# 2026-12 fix: if, not an expr ternary -- expr turned user input "nan" into a crash and "0x10"/"007" into other numbers

        # "chans" manages the very channel_allowed gate below and must be
        # dispatched BEFORE it -- otherwise disabling a channel would
        # permanently lock out the one command that can turn it back on.
        # See admin_chans.
        if {$sub eq "chans"} {
            admin_chans $nick $hand $chan [lindex $args 1] [lindex $args 2]
            return
        }

        if {![channel_allowed $chan]} { return }
        if {![matchattr $hand "n|n"] && ![isop $nick $chan]} {
            # Debug hint: "hand" of "*" means the bot doesn't recognize this
            # nick!user@host as any known user (their hostmask isn't added
            # to a user record with the n flag), which is the most common
            # reason a real owner gets denied here.
            reply [outdest $chan $nick] "$nick: admin access required. (bot sees your hand as \"$hand\" on $chan; make sure your hostmask is added to that user record with the +n flag)"
            return
        }
        if {[llength $args] < 1} {
            reply [outdest $chan $nick] "!fishadmin help | give <nick> <money|xp|bait> <amount> | reset <nick> | release <nick> | tournament | config | chans"
            return
        }
        switch -- $sub {
            help {
                reply [outdest $chan $nick] "!fishadmin: give <nick> <money|xp|bait> <amount> | reset <nick> | release <nick> (clear a profile's owner lock) | tournament"
                reply [outdest $chan $nick] "CONFIG: !fishadmin config | events on|off | swim on|off | swimday N | swimtimeout N | jump on|off | jumpday N | jumptimeout N | jumpchance X | outputmode channel|notice|msg"
                reply [outdest $chan $nick] "CHANS: !fishadmin chans \[list|active\] | enable|disable <#channel|default|*> -- which channel(s) fishing runs in. Works even in a disabled channel."
                return
            }
            give {
                if {![require_master $nick $hand $chan]} { return }
                if {[llength $args] < 4} {
                    reply [outdest $chan $nick] "Usage: !fishadmin give <nick> <money|xp|bait> <amount>"
                    return
                }
                set who [lindex $args 1]
                set what [string tolower [lindex $args 2]]
                set amount [lindex $args 3]
                if {![string is integer -strict $amount] || $amount < 0 || $amount > 1000000000} {
                    reply [outdest $chan $nick] "Amount must be a non-negative integer no larger than 1,000,000,000."
                    return
                }
                ensure_player $who
                switch -- $what {
                    money {
                        incp $who money $amount
                        reply [outdest $chan $nick] "$nick gave $amount money to $who."
                    }
                    xp {
                        set gained [add_xp $who $amount]
                        reply [outdest $chan $nick] "$nick gave $amount XP to $who[expr {$gained > 0 ? "; +$gained level(s)" : ""}]."
                    }
                    bait - bait_count {
                        set got [add_bait $who $amount]
                        if {$got < $amount} {
                            reply [outdest $chan $nick] "$nick gave $got bait to $who (capped at their bait capacity of [bait_capacity $who])."
                        } else {
                            reply [outdest $chan $nick] "$nick gave $got bait to $who."
                        }
                    }
                    default {reply [outdest $chan $nick] "Valid: money, xp, bait"}
                }
            }
            reset {
                if {![require_master $nick $hand $chan]} { return }
                if {[llength $args] < 2} {
                    reply [outdest $chan $nick] "Usage: !fishadmin reset <nick>"
                    return
                }
                set who [normalize_nick [lindex $args 1]]
                db_begin
                db_exec "DELETE FROM players WHERE nick='[sqlq $who]'"
                db_exec "DELETE FROM inventory WHERE nick='[sqlq $who]'"
                db_exec "DELETE FROM catches WHERE nick='[sqlq $who]'"
                db_commit
                catch {unset ::fishing::last_fish($who)}
                catch {unset ::fishing::megalodon_pending($who)}
                catch {unset ::fishing::titanosaur_pending($who)}
                catch {unset ::fishing::jump_pending($who)}
                # Were missing: a reset player kept any live Orca/Great White
                # sighting, letting them immediately claim an encounter
                # rewarded against their brand-new empty profile.
                catch {unset ::fishing::orca_pending($who)}
                catch {unset ::fishing::greatwhite_pending($who)}
                reply [outdest $chan $nick] "$nick reset fishing profile for $who."
            }
            release {
                # Clears a profile's owner lock (see profile_access) -- e.g.
                # the owner renamed their services account. The next
                # identified person to play on that nick claims it again.
                if {![require_master $nick $hand $chan]} { return }
                if {[llength $args] < 2} {
                    reply [outdest $chan $nick] "Usage: !fishadmin release <nick>"
                    return
                }
                set who [lindex $args 1]
                if {![player_exists $who]} {
                    reply [outdest $chan $nick] "No fishing profile for $who."
                    return
                }
                setp $who owner ""
                reply [outdest $chan $nick] "$nick released the owner lock on $who's fishing profile."
            }
            tournament {
                show_tournament $nick [outdest $chan $nick]
            }
            config {
                # !fishadmin config shows or changes random encounter settings.
                # Examples:
                #   !fishadmin config
                #   !fishadmin config events on|off
                #   !fishadmin config swim on|off
                #   !fishadmin config swimday 40
                #   !fishadmin config swimtimeout 60
                #   !fishadmin config jump on|off
                #   !fishadmin config jumpchance 0.05
                #   !fishadmin config jumpday 20
                #   !fishadmin config jumptimeout 20
                #   !fishadmin config outputmode channel|notice|msg
                variable random_events_enabled
                variable random_jump_enabled
                variable random_swim_enabled
                variable random_jump_events_per_day
                variable random_swim_events_per_day
                variable random_jump_timeout
                variable random_swim_timeout
                variable jump_chance
                variable jump_window
                variable output_mode
                if {[llength $args] == 1} {
                    reply [outdest $chan $nick] "Random events: [expr {$random_events_enabled ? {ON} : {OFF}}] | swim: [expr {$random_swim_enabled ? {ON} : {OFF}}], ~$random_swim_events_per_day/day, ${random_swim_timeout}s | jump-on-cast: [expr {$random_jump_enabled ? {ON} : {OFF}}], chance=$jump_chance, window=${jump_window}s | live jump target: ~$random_jump_events_per_day/day, ${random_jump_timeout}s | output: $output_mode"
                    return
                }
                set key [string tolower [lindex $args 1]]
                set val [if {[llength $args] > 2} {string cat [lindex $args 2]} else {string cat ""}]  ;# 2026-12 fix: if, not an expr ternary -- expr turned user input "nan" into a crash and "0x10"/"007" into other numbers
                switch -- $key {
                    events {
                        if {[string equal -nocase $val on]} { set random_events_enabled 1 } elseif {[string equal -nocase $val off]} { set random_events_enabled 0 } else { reply [outdest $chan $nick] "Usage: !fishadmin config events on|off"; return }
                    }
                    swim {
                        if {[string equal -nocase $val on]} { set random_swim_enabled 1 } elseif {[string equal -nocase $val off]} { set random_swim_enabled 0 } else { reply [outdest $chan $nick] "Usage: !fishadmin config swim on|off"; return }
                    }
                    jump {
                        if {[string equal -nocase $val on]} { set random_jump_enabled 1 } elseif {[string equal -nocase $val off]} { set random_jump_enabled 0 } else { reply [outdest $chan $nick] "Usage: !fishadmin config jump on|off"; return }
                    }
                    swimday {
                        if {![string is integer -strict $val] || $val < 0 || $val > 1440} { reply [outdest $chan $nick] "swimday must be 0-1440."; return }
                        set random_swim_events_per_day $val
                    }
                    jumpday {
                        if {![string is integer -strict $val] || $val < 0 || $val > 1440} { reply [outdest $chan $nick] "jumpday must be 0-1440."; return }
                        set random_jump_events_per_day $val
                    }
                    swimtimeout {
                        if {![string is integer -strict $val] || $val < 5 || $val > 300} { reply [outdest $chan $nick] "swimtimeout must be 5-300 seconds."; return }
                        set random_swim_timeout $val
                    }
                    jumptimeout {
                        if {![string is integer -strict $val] || $val < 5 || $val > 300} { reply [outdest $chan $nick] "jumptimeout must be 5-300 seconds."; return }
                        set random_jump_timeout $val
                    }
                    jumpchance {
                        if {![string is double -strict $val] || $val != $val || $val < 0.0 || $val > 1.0} { reply [outdest $chan $nick] "jumpchance must be 0.0-1.0."; return } ;# 2026-12 fix: Tcl's "string is double" accepts nan, and nan passes every < / > range check
                        set jump_chance $val
                    }
                    outputmode {
                        if {$val in {channel notice msg}} {
                            set output_mode $val
                        } else {
                            reply [outdest $chan $nick] "Usage: !fishadmin config outputmode channel|notice|msg"
                            return
                        }
                    }
                    default {
                        reply [outdest $chan $nick] "Config: events on|off | swim on|off | swimday <0-1440> | swimtimeout <5-300> | jump on|off | jumpday <0-1440> | jumptimeout <5-300> | jumpchance <0.0-1.0> | outputmode <channel|notice|msg>"
                        return
                    }
                }
                # Persist immediately -- this whole namespace (and every
                # plain in-memory variable in it) is destroyed and rebuilt
                # from scratch on every .rehash (see the teardown block at
                # the top of this file), so without this, the change just
                # made above would silently vanish the next time anyone
                # rehashes the bot. See load_persisted_config.
                setting_set random_events_enabled      $random_events_enabled
                setting_set random_jump_enabled         $random_jump_enabled
                setting_set random_swim_enabled         $random_swim_enabled
                setting_set random_jump_events_per_day  $random_jump_events_per_day
                setting_set random_swim_events_per_day  $random_swim_events_per_day
                setting_set random_jump_timeout         $random_jump_timeout
                setting_set random_swim_timeout         $random_swim_timeout
                setting_set jump_chance                 $jump_chance
                setting_set output_mode                 $output_mode
                reply [outdest $chan $nick] "$nick: fishing random-event setting updated. !fishadmin config to view current settings."
            }
            default {
                reply [outdest $chan $nick] "!fishadmin give <nick> <money|xp|bait> <amount> | reset <nick> | release <nick> | tournament | config | chans"
            }
        }
    }

    # "!fishadmin chans [list|active] | enable|disable <#channel|default|*>"
    # -- dispatched from admin_command BEFORE the channel_allowed gate (see
    # the top of that proc), so a disabled channel can never lock out the
    # one command that can re-enable it. Same baseline admin access as
    # every other !fishadmin subcommand (channel op or bot master); "default"
    # or "*" (every channel at once) additionally requires real bot-master
    # (+n), same distinction require_master draws for give/reset -- a channel
    # op shouldn't be able to flip the whole game on/off bot-wide. Toggling
    # one *named* channel checks THAT channel's own op standing (or global
    # master), not the standing of the channel the command happened to be
    # typed in -- otherwise an op in unrelated channel A could reach in and
    # flip scoping for channel B.
    proc admin_chans {nick hand chan sub target} {
        if {![matchattr $hand "n|n"] && ![isop $nick $chan]} {
            reply [outdest $chan $nick] "$nick: admin access required."
            return
        }
        set sub [string tolower [string trim $sub]]
        set tgt [string trim $target]
        set out [outdest $chan $nick]

        if {$sub eq "" || $sub eq "list" || $sub eq "active"} {
            if {$tgt eq "" || $tgt eq "*"} {
                set on {}
                set off {}
                foreach c [channels] {
                    if {[chan_enabled $c]} { lappend on $c } else { lappend off $c }
                }
                set on_str  [expr {[llength $on]  ? [join $on { }]  : "(none)"}]
                set off_str [expr {[llength $off] ? [join $off { }] : "(none)"}]
                reply $out "fishing on: $on_str | off: $off_str | default: [expr {[chan_enabled_default_get] ? {on} : {off}}]"
            } elseif {[string tolower $tgt] eq "default"} {
                reply $out "fishing default (channels with no explicit setting): [expr {[chan_enabled_default_get] ? {on} : {off}}]"
            } else {
                if {![validchan $tgt]} { reply $out "Not a known channel: $tgt"; return }
                reply $out "fishing is [expr {[chan_enabled $tgt] ? {on} : {off}}] in $tgt."
            }
            return
        }

        if {$sub ne "enable" && $sub ne "disable"} {
            reply $out "Usage: !fishadmin chans \[list | enable <#channel|default|*> | disable <#channel|*>\]"
            return
        }
        if {$tgt eq ""} { set tgt $chan }
        set val [expr {$sub eq "enable" ? 1 : 0}]

        if {[string tolower $tgt] eq "default"} {
            if {![require_master $nick $hand $chan]} { return }
            setting_set chan_enabled_default $val
            reply $out "fishing default is now [expr {$val ? {on} : {off}}] for channels with no explicit setting."
            return
        }
        if {$tgt eq "*"} {
            if {![require_master $nick $hand $chan]} { return }
            foreach c [channels] { chan_set_row $c $val }
            reply $out "fishing [expr {$val ? {enabled} : {disabled}}] on all channels."
            return
        }
        if {![validchan $tgt]} { reply $out "Not a known channel: $tgt"; return }
        if {![matchattr $hand "n|n"] && ![isop $nick $tgt]} {
            reply $out "$nick: you need to be an op in $tgt (or bot master) to $sub fishing there."
            return
        }
        chan_set_row $tgt $val
        reply $out "fishing [expr {$val ? {enabled} : {disabled}}] in $tgt."
    }

    # Public admin callback wrapper: mirror fish_cmd's transaction cleanup so
    # a SQLite error or malformed edge case cannot leak an open transaction or
    # unwind through Eggdrop's bind dispatcher.
    proc admin_cmd {nick uhost hand chan text} {
        if {[catch {admin_command $nick $uhost $hand $chan $text} err opts]} {
            catch {db_abort}
            putlog "fishing.tcl: admin command error for $nick: $err"
            catch {reply [outdest $chan $nick] "$nick: fishing admin command failed; no partial transaction was kept."}
        }
        return -code ok
    }

    # ---------------------------- BINDS -------------------------------------
    # Every bind is preceded by a defensive unbind. The teardown block at the
    # top of this file normally clears these already, but it only runs when
    # ::fishing still exists -- if a previous load failed partway through
    # (a bad DB path, a syntax error during development) the binds can
    # outlive the namespace, and re-sourcing would then stack a duplicate
    # handler that fires the command twice per message.
    catch {unbind pub - "!fish" ::fishing::fish_cmd}
    bind pub - "!fish" ::fishing::fish_cmd
    # NOTE: !fishhelp is bound once, here. The fishhelp namespace body above
    # used to bind it a second time as well; Eggdrop collapses an identical
    # type/flags/mask/proc bind so it was harmless, but having one command
    # bound from two places is a trap the moment either copy's flags change.
    # Uses the fishhelp namespace's own configurable trigger/flags rather
    # than a second hardcoded copy, so those knobs keep working.
    catch {unbind pub $::fishing::fishhelp::flags $::fishing::fishhelp::trigger ::fishing::fishhelp::cmd}
    bind pub $::fishing::fishhelp::flags $::fishing::fishhelp::trigger ::fishing::fishhelp::cmd
    catch {unbind time - "* * * * *" ::fishing::check_for_ambient}
    bind time - "* * * * *" ::fishing::check_for_ambient
    catch {unbind pub - "!fishadmin" ::fishing::admin_cmd}
    bind pub - "!fishadmin" ::fishing::admin_cmd

    # Eggdrop's isop() is not universal, provide a safe fallback.
    if {[llength [info commands isop]] == 0} {
        proc isop {nick chan} { return 0 }
    }

    # Save on the way out. prerestart/die: the interpreter is about to go, so
    # snapshot the runtime state into the database (restored on the next
    # load), checkpoint the WAL into the main file and close the handle
    # cleanly -- there used to be no shutdown handling at all. The signal
    # events only snapshot and checkpoint: with die-on-sigterm/sighup set to
    # 0 the bot keeps running, so the handle must stay open. Always returns
    # 0 -- a 1 tells Eggdrop to skip its own handling of the signal.
    proc on_evnt {type} {
        variable db
        variable db_ready
        if {!$db_ready} { return 0 }
        if {[catch {setting_set runtime_state [list [now] [::fishing_rt::snapshot]]} err]} {
            putlog "fishing.tcl: couldn't save runtime state on $type: $err"
        }
        catch {$db eval {PRAGMA wal_checkpoint(TRUNCATE)}}
        if {$type in {prerestart die}} {
            catch {$db close}
            set db_ready 0
            set db ""
        }
        return 0
    }
    foreach __ev {prerestart die sigterm sigquit sighup} {
        catch {unbind evnt - $__ev ::fishing::on_evnt}
        bind evnt - $__ev ::fishing::on_evnt
    }
    unset __ev

    # --------------------------- STARTUP ------------------------------------
    if {[init_db]} {
        putlog "fishing.tcl v$version loaded. Database: $db_file | chans-default: [expr {[chan_enabled_default_get] ? {on} : {off}}] | output: $output_mode | events: [expr {$random_events_enabled ? {on} : {off}}]"
    } else {
        putlog "fishing.tcl v$version failed to initialize."
    }

    # Bring back the runtime state from before the reload: the in-memory
    # copy after a .rehash, else whatever on_evnt saved before a .restart
    # or .die if it's recent enough to still matter (15 minutes). The saved
    # copy is removed either way, so a stale one can't be replayed later.
    if {[info exists ::fishing_rt::carry]} {
        ::fishing_rt::restore $::fishing_rt::carry
        unset ::fishing_rt::carry
    } elseif {$db_ready} {
        set __saved [setting_get runtime_state ""]
        if {![catch {llength $__saved} __n] && $__n == 2 &&
            [string is wideinteger -strict [lindex $__saved 0]] &&
            [now] - [lindex $__saved 0] <= 900} {
            ::fishing_rt::restore [lindex $__saved 1]
        }
        unset -nocomplain __saved __n
    }
    if {$db_ready} { catch {db_exec "DELETE FROM settings WHERE key='runtime_state'"} }
}
