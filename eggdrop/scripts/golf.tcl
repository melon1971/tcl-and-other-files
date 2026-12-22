# Copyright (C) 2026 Eggdrop Scripts Project
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

############################################################################
# golf.tcl - Eggdrop Golf Game
#
# Play 9 or 18 hole rounds of golf on random courses, deal with changing
# weather, buy gear/clothing for bonuses, and compete in a scheduled
# Hole-In-One tournament for a jackpot.
#
# The trigger word is configurable via golf::pub_trigger below (default
# "!golf") -- set it to whatever prefix character your bot uses (".golf",
# "*golf", etc). All in-channel help text is generated from that variable,
# so changing it and doing a .rehash is all that's needed; nothing below
# hardcodes "!golf" or ".golf".
#
# Commands (public, in channel -- shown here with the default !golf trigger):
#   !golf                 - show help
#   !golf 9               - start/continue a 9 hole round
#   !golf 18              - start/continue an 18 hole round
#   !golf shop             - list gear you can buy
#   !golf buy <item>       - buy a piece of gear/clothing
#   !golf bag              - show your owned gear and what's equipped
#   !golf equip <item>     - equip owned gear
#   !golf stats [nick]      - show career stats
#   !golf top               - top 10 players by best round (relative to par)
#   !golf tourney           - show hole-in-one tournament status / join
#   !golf quit              - abandon your current round
#
# Admin commands:
#   !golf +start-tourney    - force start a hole-in-one tournament now
#
# A built-in "!golfhelp" command (configurable via golf::help_trigger below,
# default "!golfhelp") prints a masterhelp.tcl-*bhelp-style summary of the
# above, with its own adjustable trigger/flags/output, per-user rate
# limiting with a cleanup sweep, and rehash-safe bind/unbind, same as the
# main !golf trigger. It always reads the live $pub_trigger value at print
# time, so the two never disagree about what the current trigger is.
#
# Output modes (variable output_mode below, or "!golf output <mode>" live):
#   Replies meant for ONE player -- the command summary, shop, bag, stats,
#   the leaderboard, buy/equip replies, tournament status, usage hints and
#   errors, and !golfhelp -- no longer have to be dumped into the channel:
#     notice    NOTICE to the player only (default)
#     msg       private PRIVMSG to the player only
#     channel   PRIVMSG in the channel (the original behaviour)
#     chnotice  NOTICE to the whole channel
#   The game itself (tee-offs, holes, shots, finished rounds, the tournament
#   announcements and results) always stays in the channel. Ops (+m, +n or +o)
#   can change the mode live with "!golf output <mode>" (until a rehash).
#   !golfhelp follows output_mode unless help_output is set explicitly.
#
# Install:
#   1. Put this file in your eggdrop scripts/ dir
#   2. source scripts/golf.tcl   (add to your eggdrop.conf)
#   3. .rehash or restart the bot
############################################################################

# saved data lives in <eggdrop>/data, see datadir.tcl
source [file join [file dirname [file normalize [info script]]] datadir.tcl]
namespace eval golf {

    ##########################################################################
    # CONFIG
    ##########################################################################
    variable datafile        [file join [::datadir::dir golf scripts/golf.data*] golf.data]
    # Channel control: "*" = every channel. Otherwise use a Tcl list of channels.
    # Example: {#golf #games #test}. Matching is case-insensitive.
    variable channels_allowed "*"
    # Maximum size of one public argument and maximum number of simultaneous
    # in-memory rounds. These limits prevent deliberately oversized input and
    # unbounded round-state growth from becoming a memory/CPU problem.
    variable max_arg_length 128
    variable max_active_rounds 5000
    variable round_max_age 21600       ;# 6 hours; abandoned rounds are pruned

    # Where replies meant for ONE player go (summary, shop, bag, stats, top,
    # buy/equip, tournament status, usage/errors, and !golfhelp unless
    # help_output overrides it):  notice | msg | channel | chnotice
    variable output_mode     "notice"

    # Public trigger word, e.g. "!golf", ".golf", "*golf" -- whatever prefix
    # character your bot's other scripts use. Every user-facing help/usage
    # string in this file is built from this variable (never hardcoded), so
    # changing it and doing a .rehash is all that's needed.
    variable pub_trigger     "!golf"
    variable pub_flags       "-|-"       ;# who may use the main trigger; matches masterhelp.tcl's convention

    # !golfhelp - built-in help summary, same shape as masterhelp.tcl's own
    # !bhelp (adjustable trigger/flags/output, rate limited, rehash-safe).
    variable help_trigger    "!golfhelp"
    variable help_flags      "-|-"       ;# who may use !golfhelp
    # "" = follow output_mode; or force one of notice | msg | channel | chnotice
    variable help_output     ""

    set output_mode [string tolower [string trim $output_mode]]
    if {[lsearch -exact {notice msg channel chnotice} $output_mode] < 0} {
        putlog "golf.tcl: output_mode must be notice, msg, channel or chnotice; using notice."
        set output_mode notice
    }
    set help_output [string tolower [string trim $help_output]]
    if {$help_output ne "" && [lsearch -exact {notice msg channel chnotice} $help_output] < 0} {
        putlog "golf.tcl: help_output must be empty, notice, msg, channel or chnotice; following output_mode."
        set help_output ""
    }

    variable info_cooldown_secs       3     ;# seconds between informational !golf commands per nick
    variable info_last_use                  ;# array: lowercased nick -> unixtime
    if {![array exists info_last_use]} { array set info_last_use {} }
    variable help_ratelimit_secs      15    ;# seconds a user must wait between !golfhelp uses
    variable help_last_use                  ;# array: id -> unixtime of last !golfhelp use
    if {![array exists help_last_use]} { array set help_last_use {} }

    # Hard cap on how many distinct cooldown entries help_last_use may hold
    # at once -- a sweep that only ages out stale entries can't stop a
    # burst of distinct callers from growing the table between sweeps.
    variable help_ratelimit_maxentries 5000

    # How often the stale-entry sweep runs, in SECONDS (utimer takes
    # seconds, not minutes).
    variable help_ratelimit_cleanup_secs 3600

    variable currency_name   "GolfBucks"
    variable tourney_interval 180        ;# minutes between auto hole-in-one tournaments
    variable tourney_window   5          ;# minutes players have to join/shoot once announced
    variable tourney_jackpot_base 250
    variable tourney_jackpot_incr 50     ;# jackpot grows if unclaimed
    variable max_db_bytes 2097152       ;# 2 MiB maximum player DB file
    variable max_db_players 10000      ;# maximum distinct players loaded

    ##########################################################################
    # COURSES - each hole: {name par yards hazard_desc hazard_penalty_chance}
    ##########################################################################
    variable courses {
        {
            "Pebble Brook National"
            {
                {"The Opener"        4 385 "a fairway bunker" 18}
                {"Widow's Walk"      5 512 "thick rough down the left" 15}
                {"Skull Creek"       3 165 "a pond guarding the green" 25}
                {"Long Shot Alley"   4 410 "out-of-bounds stakes right" 15}
                {"The Punchbowl"     4 395 "a false front on the green" 12}
                {"Dead Man's Dogleg" 5 545 "trees pinching the fairway" 18}
                {"Sandtrap Sam"      3 178 "three deep greenside bunkers" 22}
                {"The Gauntlet"      4 402 "water down the entire right side" 20}
                {"Amen Corner Jr."   4 388 "swirling wind off the cliffs" 16}
            }
        }
        {
            "Sunset Dunes Links"
            {
                {"Windmill"          4 372 "a blind tee shot over dunes" 17}
                {"The Rattler"       3 155 "snake-shaped bunkers" 20}
                {"Whale's Tail"      5 528 "gorse bushes everywhere" 19}
                {"Old Tom"           4 398 "a stacked-sod pot bunker" 21}
                {"Sea Mist"          4 415 "heavy coastal wind" 15}
                {"The Postage Stamp" 3 126 "a tiny green surrounded by chaos" 30}
                {"Lonely Dune"       5 560 "waste bunkers left and right" 14}
                {"Cape Fear"         4 405 "carry over a rocky cape" 24}
                {"Final Fairway"     4 380 "an out of bounds farmhouse" 12}
            }
        }
        {
            "Ironwood Championship"
            {
                {"Tiger's Trap"      4 440 "a narrow tree-lined fairway" 20}
                {"The Sawmill"       5 575 "a creek crossing the fairway twice" 22}
                {"Vertigo"           3 195 "an elevated green" 18}
                {"Grinder's Bane"    4 428 "deep rough all around" 16}
                {"Eagle's Nest"      4 401 "a cliffside drop-off" 25}
                {"The Cauldron"      3 172 "a horseshoe bunker" 21}
                {"Bear Claw"         5 590 "a split fairway around a lake" 19}
                {"No Man's Land"     4 415 "thick fescue rough" 17}
                {"Home Stretch"      4 390 "grandstand out of bounds" 10}
            }
        }
    }

    ##########################################################################
    # WEATHER
    ##########################################################################
    # name : {shot_penalty_pct  putt_penalty_pct  flavor}
    variable weather_types {
        {calm    0  0  "Conditions are calm and clear."}
        {breezy  5  0  "A light breeze drifts across the course."}
        {windy   12 3  "Gusting wind is making club selection tricky."}
        {gale    20 6  "A howling gale is wreaking havoc out there!"}
        {rain    10 10 "Steady rain is soaking the fairways."}
        {storm   25 15 "A thunderstorm is lashing the course!"}
        {sunny   -3 -2 "Bright sun and perfect stillness - scoring conditions."}
        {fog     8  5  "Thick fog is limiting visibility off the tee."}
    }

    ##########################################################################
    # GEAR / CLOTHING SHOP
    # slot: driver, irons, putter, ball, glove, shoes, hat, jacket
    # {id slot name price desc bonus_type bonus_val}
    # bonus_type: drive (helps avoid hazard on tee shots)
    #             approach (helps avoid hazard on approach)
    #             putt (helps putting/reduces strokes)
    #             weather (reduces weather penalty pct)
    #             luck (flat % better chance of good outcome, incl albatross/hio)
    ##########################################################################
    variable shop_items {
        {drv1  driver "Rusty 3-Wood"        0    "Comes standard. Better than nothing."          drive 0}
        {drv2  driver "TourFlex Driver"     150  "Forgiving off the tee."                        drive 8}
        {drv3  driver "Titanium Bomber X"   400  "Bombs it dead straight."                       drive 15}
        {irn1  irons  "Hand-Me-Down Irons"  0    "They're a bit rusty."                          approach 0}
        {irn2  irons  "ForgeTech Irons"     150  "Crisp, consistent approach shots."             approach 8}
        {irn3  irons  "Precision CB Irons"  400  "Laser accurate into the green."                approach 15}
        {put1  putter "Bent Wire Putter"    0    "Wobbles a little."                              putt 0}
        {put2  putter "SmoothRoll Putter"   120  "Silky smooth on the greens."                    putt 10}
        {put3  putter "Golden Flatstick"    350  "Legends say it never misses."                   putt 20}
        {bll1  ball   "Range Ball"          0    "Scuffed and a bit dead."                        luck 0}
        {bll2  ball   "Pro Tour Ball"       100  "Extra spin and distance."                       luck 5}
        {bll3  ball   "Lucky Dimple Ball"   300  "Rumored to bring good fortune."                 luck 12}
        {glv1  glove  "Bare Hands"          0    "Old school."                                    approach 0}
        {glv2  glove  "Grip-Tec Glove"      80   "Better control on approach shots."               approach 5}
        {shoe1 shoes  "Sneakers"            0    "Not ideal for golf."                            weather 0}
        {shoe2 shoes  "Spiked Golf Shoes"   90   "Keeps your footing in rough weather."           weather 6}
        {shoe3 shoes  "WaterGrip Pro"       220  "Practically weatherproof footing."              weather 12}
        {hat1  hat    "No Hat"              0    "Squinting into the sun."                        weather 0}
        {hat2  hat    "Sun Visor"           50   "Keeps the glare out of your eyes."               weather 4}
        {jkt1  jacket "T-Shirt"             0    "You'll feel every drop of rain."                weather 0}
        {jkt2  jacket "Rain Jacket"         100  "Shrugs off wind and rain."                       weather 8}
        {jkt3  jacket "Pro Tour Windbreaker" 260 "Elite protection from the elements."            weather 14}
    }

    ##########################################################################
    # STATE (runtime, in-memory)
    ##########################################################################
    variable rounds        ;# array: rounds($chan,$nick) -> round data list
    variable round_last_activity       ;# array: key -> unix time
    variable tourney       ;# array: tourney state
    if {![array exists rounds]} { array set rounds {} }
    if {![array exists round_last_activity]} { array set round_last_activity {} }
    # NOT "array set tourney {active 0}" -- that's a literal merge, so it
    # unconditionally overwrote tourney(active) back to 0 on every single
    # rehash, silently cancelling any hole-in-one tournament that happened
    # to be running at the time (with no rollover computed, unlike the
    # normal tourney_check_end timeout path -- the jackpot and entries just
    # evaporated). Only set the default the first time it doesn't exist, so
    # an active tournament survives a rehash the same way $rounds does.
    if {![info exists tourney(active)]} { set tourney(active) 0 }

    ##########################################################################
    # PLAYER DB (persisted) - array pdb(nick,field)
    ##########################################################################
    variable pdb
    array set pdb {}

    ##########################################################################
    # TRIGGER VALIDATION (mirrors masterhelp.tcl's approach)
    ##########################################################################
    if {[string trim $pub_trigger] eq ""} {
        putlog "golf.tcl: empty pub_trigger; forcing !golf."
        set pub_trigger "!golf"
    }
    if {[string trim $pub_flags] eq ""} {
        putlog "golf.tcl: empty pub_flags; forcing -|-."
        set pub_flags "-|-"
    }
    if {[string trim $help_trigger] eq ""} {
        putlog "golf.tcl: empty help_trigger; forcing !golfhelp."
        set help_trigger "!golfhelp"
    }
    if {[string trim $help_flags] eq ""} {
        putlog "golf.tcl: empty help_flags; forcing -|-."
        set help_flags "-|-"
    }
    if {![string is integer -strict $help_ratelimit_secs] || $help_ratelimit_secs < 0} {
        putlog "golf.tcl: invalid help_ratelimit_secs; forcing 15."
        set help_ratelimit_secs 15
    }
    if {![string is integer -strict $help_ratelimit_cleanup_secs] || $help_ratelimit_cleanup_secs < 60} {
        putlog "golf.tcl: invalid help_ratelimit_cleanup_secs; forcing 3600."
        set help_ratelimit_cleanup_secs 3600
    }
    if {![string is integer -strict $help_ratelimit_maxentries] || $help_ratelimit_maxentries < 100} {
        putlog "golf.tcl: invalid help_ratelimit_maxentries; forcing 5000."
        set help_ratelimit_maxentries 5000
    }

    if {![string is integer -strict $max_arg_length] || $max_arg_length < 32 || $max_arg_length > 512} {
        putlog "golf.tcl: invalid max_arg_length; forcing 128."
        set max_arg_length 128
    }
    if {![string is integer -strict $max_active_rounds] || $max_active_rounds < 10 || $max_active_rounds > 50000} {
        putlog "golf.tcl: invalid max_active_rounds; forcing 5000."
        set max_active_rounds 5000
    }
    if {![string is integer -strict $round_max_age] || $round_max_age < 300} {
        putlog "golf.tcl: invalid round_max_age; forcing 21600."
        set round_max_age 21600
    }
    if {![string is integer -strict $tourney_interval] || $tourney_interval < 0 || $tourney_interval > 10080} {
        putlog "golf.tcl: invalid tourney_interval; forcing 180 minutes."
        set tourney_interval 180
    }
    if {![string is integer -strict $tourney_window] || $tourney_window < 1 || $tourney_window > 60} {
        putlog "golf.tcl: invalid tourney_window; forcing 5 minutes."
        set tourney_window 5
    }
    if {![string is integer -strict $tourney_jackpot_base] || $tourney_jackpot_base < 0 || $tourney_jackpot_base > 1000000000} {
        putlog "golf.tcl: invalid tourney_jackpot_base; forcing 250."
        set tourney_jackpot_base 250
    }
    if {![string is integer -strict $tourney_jackpot_incr] || $tourney_jackpot_incr < 0 || $tourney_jackpot_incr > 1000000000} {
        putlog "golf.tcl: invalid tourney_jackpot_incr; forcing 50."
        set tourney_jackpot_incr 50
    }
    if {![string is integer -strict $max_db_bytes] || $max_db_bytes < 65536 || $max_db_bytes > 16777216} {
        putlog "golf.tcl: invalid max_db_bytes; forcing 2097152."
        set max_db_bytes 2097152
    }
    if {![string is integer -strict $max_db_players] || $max_db_players < 100 || $max_db_players > 100000} {
        putlog "golf.tcl: invalid max_db_players; forcing 10000."
        set max_db_players 10000
    }
    if {$channels_allowed ne "*" && ![string equal -nocase [string trim $channels_allowed] "all"]} {
        if {[catch {llength $channels_allowed} _chan_len] || $_chan_len == 0} {
            putlog "golf.tcl: invalid channels_allowed; forcing all channels."
            set channels_allowed "*"
        } else {
            foreach _c $channels_allowed {
                if {![regexp {^#[^\s,]{1,49}$} $_c]} {
                    putlog "golf.tcl: invalid channel entry in channels_allowed (\"$_c\"); forcing all channels."
                    set channels_allowed "*"
                    break
                }
            }
        }
        catch {unset _chan_len}
    }

    # Track what was actually bound so a rehash that changes pub_trigger or
    # pub_flags can unbind the OLD registration by its real former values
    # instead of the new ones -- unbinding by the new values is a no-op the
    # moment either knob is edited, which would leave the old bind active
    # forever alongside the new one (same failure mode masterhelp.tcl guards
    # against for !bhelp).
    variable bound_trigger
    variable bound_flags
    if {![info exists bound_trigger]} { set bound_trigger "" }
    if {![info exists bound_flags]}   { set bound_flags   "" }

    # Same tracking, for the separate !golfhelp bind.
    variable bound_help_trigger
    variable bound_help_flags
    if {![info exists bound_help_trigger]} { set bound_help_trigger "" }
    if {![info exists bound_help_flags]}   { set bound_help_flags   "" }

    # This time bind is fixed, never reconfigured. It is intentionally run
    # every minute so tourney_window expiry is checked promptly and a custom
    # tourney_interval that is not a multiple of 60 still works. The unbind
    # also cleans up the older hourly binding used by earlier revisions.
    catch { unbind time - "* *" golf::time_check }
    bind time - "* *" golf::time_check

    ##########################################################################
    # UTILITY
    ##########################################################################

    proc save_data {} {
        variable pdb
        variable datafile
        set dir [file dirname $datafile]
        if {[catch {file mkdir $dir} err]} {
            putlog "golf.tcl: could not create data directory: $err"
            return 0
        }
        set tmp ""
        if {[catch {::datadir::temp $datafile tmp} f]} {
            putlog "golf.tcl: could not create temporary save file: $f"
            return 0
        }
        set ok 1
        if {[catch {
            foreach idx [array names pdb] {
                puts $f [list $idx $pdb($idx)]
            }
            flush $f
            close $f
        } err]} {
            set ok 0
            catch {close $f}
            putlog "golf.tcl: could not write data: $err"
        }
        if {!$ok} {
            catch {file delete -- $tmp}
            return 0
        }
        if {[catch {::datadir::commit $tmp $datafile} err]} {
            catch {file delete -- $tmp}
            putlog "golf.tcl: could not replace data file: $err"
            return 0
        }
        return 1
    }

    proc load_data {} {
        variable pdb
        variable datafile
        variable max_db_bytes
        variable max_db_players
        if {![file exists $datafile]} { return }
        if {[catch {file size $datafile} fsize] || $fsize < 0} {
            putlog "golf.tcl: refusing to load unreadable data file."
            return
        }
        if {$fsize > $max_db_bytes} {
            putlog "golf.tcl: refusing to load data file larger than $max_db_bytes bytes ($fsize bytes)."
            return
        }
        if {[catch {::datadir::reader $datafile} f]} {
            putlog "golf.tcl: could not load data: $f"
            return
        }
        set allowed {credits owned equip rounds_played best_rel best_course strokes_total holes_total hio_count tourney_wins}
        set count 0
        array set seen_nicks {}
        while {[gets $f line] >= 0} {
            # A line that isn't a valid list (stray brace from a hand edit or a
            # torn write) used to throw out of here, abort the rest of this
            # file's loading and leave the game with no binds at all.
            if {[catch {llength $line} n] || $n != 2} continue
            set idx [lindex $line 0]
            set parts [split $idx ,]
            if {[llength $parts] != 2} continue
            set dbnick [lindex $parts 0]
            set field [lindex $parts 1]
            set dbnick [string tolower $dbnick]
            if {$dbnick eq "" || [string length $dbnick] > 64 ||
                ![regexp {^[A-Za-z0-9\[\]\\`_^{}|~.-]+$} $dbnick]} continue
            if {[lsearch -exact $allowed $field] < 0} continue
            set idx "$dbnick,$field"
            set val [lindex $line 1]
            # Validate persisted numeric values before they can reach expr/lsort.
            if {$field in {credits rounds_played best_rel strokes_total holes_total hio_count tourney_wins}} {
                if {![string is integer -strict $val]} continue
                if {$field eq "credits" && ($val < 0 || $val > 1000000000)} continue
                if {$field ne "credits" && ($val < -1000000000 || $val > 1000000000)} continue
            } elseif {$field eq "owned"} {
                if {[catch {llength $val} n] || $n > 100} continue
                # Drop only ids that no longer exist. One unknown id (an item
                # removed from shop_items) used to wipe the player's whole
                # collection.
                set items {}
                foreach id $val {
                    if {[find_shop_item $id] ne ""} { lappend items $id }
                }
                set val $items
            } elseif {$field eq "equip"} {
                if {[catch {llength $val} n] || $n > 8} continue
                set good 1
                set seen_slots {}
                foreach pair $val {
                    if {[catch {llength $pair} n] || $n != 2} { set good 0; break }
                    set slot [lindex $pair 0]
                    set id [lindex $pair 1]
                    set it [find_shop_item $id]
                    if {[lsearch -exact {driver irons putter ball glove shoes hat jacket} $slot] < 0 ||
                        $it eq "" || [lindex $it 1] ne $slot || [lsearch -exact $seen_slots $slot] >= 0} {
                        set good 0
                        break
                    }
                    lappend seen_slots $slot
                }
                if {!$good} continue
            } elseif {$field eq "best_course"} {
                if {[string length $val] > 128} continue
            }
            if {![info exists seen_nicks($dbnick)]} {
                if {[array size seen_nicks] >= $max_db_players} { continue }
                set seen_nicks($dbnick) 1
            }
            set pdb($idx) $val
            incr count
        }
        close $f
        unset seen_nicks
        putlog "golf.tcl: loaded $count player data entries."
    }

    proc valid_nick {nick} {
        return [expr {[string length $nick] > 0 && [string length $nick] <= 64 &&
            [regexp {^[A-Za-z0-9\[\]\\`_^{}|~.-]+$} $nick]}]
    }

    proc get_pdb {nick field def} {
        variable pdb
        if {![valid_nick $nick]} { return $def }
        set key "[string tolower $nick],$field"
        if {[info exists pdb($key)]} { return $pdb($key) }
        return $def
    }

    proc valid_field {field} {
        return [expr {[lsearch -exact {credits owned equip rounds_played best_rel best_course strokes_total holes_total hio_count tourney_wins} $field] >= 0}]
    }

    proc set_pdb {nick field val} {
        variable pdb
        if {![valid_nick $nick] || ![valid_field $field]} { return 0 }
        set key "[string tolower $nick],$field"
        set pdb($key) $val
        return 1
    }

    proc incr_pdb {nick field {amt 1}} {
        set cur [get_pdb $nick $field 0]
        if {![string is integer -strict $cur] || ![string is integer -strict $amt]} { return 0 }
        set next [expr {$cur + $amt}]
        if {$field eq "credits"} {
            if {$next < 0} { set next 0 }
            if {$next > 1000000000} { set next 1000000000 }
        } elseif {$next < -1000000000 || $next > 1000000000} {
            return 0
        }
        set_pdb $nick $field $next
        return 1
    }

    proc credits {nick} {
        set v [get_pdb $nick credits 100]
        if {![string is integer -strict $v] || $v < 0} { return 100 }
        if {$v > 1000000000} { return 1000000000 }
        return $v
    }

    proc addcredits {nick amt} {
        if {![string is integer -strict $amt]} { return 0 }
        set cur [credits $nick]
        set next [expr {$cur + $amt}]
        if {$next < 0} { set next 0 }
        if {$next > 1000000000} { set next 1000000000 }
        set_pdb $nick credits $next
        return $next
    }

    proc owned_items {nick} { return [get_pdb $nick owned "drv1 irn1 put1 bll1 glv1 shoe1 hat1 jkt1"] }

    proc owns_item {nick id} {
        return [expr {[lsearch -exact [owned_items $nick] $id] >= 0}]
    }

    proc equipped {nick slot} {
        set eq [get_pdb $nick equip ""]
        foreach pair $eq {
            if {[lindex $pair 0] eq $slot} { return [lindex $pair 1] }
        }
        # default is the free item for that slot
        switch -- $slot {
            driver { return drv1 }
            irons  { return irn1 }
            putter { return put1 }
            ball   { return bll1 }
            glove  { return glv1 }
            shoes  { return shoe1 }
            hat    { return hat1 }
            jacket { return jkt1 }
        }
        return ""
    }

    proc set_equipped {nick slot id} {
        set eq [get_pdb $nick equip ""]
        set newlist {}
        set found 0
        foreach pair $eq {
            if {[lindex $pair 0] eq $slot} {
                lappend newlist [list $slot $id]
                set found 1
            } else {
                lappend newlist $pair
            }
        }
        if {!$found} { lappend newlist [list $slot $id] }
        set_pdb $nick equip $newlist
    }

    proc find_shop_item {id} {
        variable shop_items
        foreach it $shop_items {
            if {[lindex $it 0] eq $id} { return $it }
        }
        return ""
    }

    proc find_shop_item_by_name {q} {
        variable shop_items
        set q [string tolower $q]
        foreach it $shop_items {
            if {[string tolower [lindex $it 2]] eq $q} { return $it }
            if {[lindex $it 0] eq $q} { return $it }
        }
        # partial match fallback -- escape glob metachars in the user's
        # search text first. $q goes straight into a "*...*" match pattern;
        # unescaped, a search containing *, ?, [, or \ let a typo like
        # "putter *" or "iron?" silently match and buy/equip an unrelated
        # item (whatever shop_items entry happens to come first) instead of
        # either matching the intended item or cleanly reporting "no such
        # item". Escaping makes those characters literal, same as a real
        # item name never containing them would behave anyway.
        set q_escaped [string map {\\ \\\\ * \\* ? \\? \[ \\[} $q]
        foreach it $shop_items {
            if {[string match -nocase "*$q_escaped*" [lindex $it 2]]} { return $it }
        }
        return ""
    }

    # total bonus of a given type across all equipped gear for a nick
    proc total_bonus {nick type} {
        set total 0
        foreach slot {driver irons putter ball glove shoes hat jacket} {
            set id [equipped $nick $slot]
            set it [find_shop_item $id]
            if {$it eq ""} continue
            if {[lindex $it 5] eq $type} {
                incr total [lindex $it 6]
            }
        }
        return $total
    }

    proc pick_random {lst} {
        return [lindex $lst [rand [llength $lst]]]
    }

    proc pick_weather {} {
        variable weather_types
        return [pick_random $weather_types]
    }

    proc pick_course {} {
        variable courses
        return [pick_random $courses]
    }

    proc ordinal {n} {
        switch -- [expr {$n % 10}] {
            1 { if {$n != 11} { return "${n}st" } }
            2 { if {$n != 12} { return "${n}nd" } }
            3 { if {$n != 13} { return "${n}rd" } }
        }
        return "${n}th"
    }

    # play_shot always clamps strokes to >= 1 and par never exceeds 5, so
    # rel (= strokes - par) is mathematically bounded to [-4, 3] -- fully
    # covered between the switch below and the final fallback. The old
    # trailing "return Hole in One!!!" past that fallback was therefore
    # dead code (score_word's one caller in play_shot can never produce a
    # rel outside this range), and backwards besides: a large POSITIVE rel
    # is a bad score, the opposite of an ace. A true hole-in-one gets its
    # own message directly in play_shot's HIO branch, never through here.
    proc score_word {rel} {
        switch -- $rel {
            -4 { return "an ALBATROSS PLUS!!" }
            -3 { return "an ALBATROSS!" }
            -2 { return "an EAGLE!" }
            -1 { return "a Birdie" }
            0  { return "Par" }
            1  { return "a Bogey" }
            2  { return "a Double Bogey" }
        }
        return "a Triple Bogey or worse"
    }

    ##########################################################################
    # ROUND LOGIC
    ##########################################################################
    # round data stored as dict-ish list:
    # course_name holes_list weather hole_index total_strokes scores_list

    proc round_key {chan nick} { return "$chan,[string tolower $nick]" }

    proc channel_allowed {chan} {
        variable channels_allowed
        set mode [string trim $channels_allowed]
        if {$mode eq "" || $mode eq "*" || [string equal -nocase $mode "all"]} {
            return 1
        }
        foreach c $mode {
            if {[string equal -nocase $c $chan]} { return 1 }
        }
        return 0
    }

    proc prune_rounds {} {
        variable rounds
        variable round_last_activity
        variable round_max_age
        set now [clock seconds]
        variable info_last_use
        variable info_cooldown_secs
        foreach id [array names info_last_use] {
            if {$now - $info_last_use($id) >= $info_cooldown_secs} { unset info_last_use($id) }
        }
        foreach key [array names rounds] {
            if {![info exists round_last_activity($key)] || ($now - $round_last_activity($key)) > $round_max_age} {
                catch {unset rounds($key)}
                catch {unset round_last_activity($key)}
            }
        }
    }

    proc start_round {chan nick holes} {
        variable rounds
        # round_last_activity must be declared in every proc that writes it.
        # It wasn't (here, play_shot, finish_round, quit_round), so those
        # writes went to a throwaway local array, the real one never had an
        # entry, and prune_rounds -- run every minute -- deleted every round
        # in progress within a minute of it starting.
        variable round_last_activity
        set course [pick_course]
        set cname [lindex $course 0]
        set allholes [lindex $course 1]
        if {$holes == 9} {
            set holelist [lrange $allholes 0 8]
        } else {
            # 18 holes: play the 9 twice with slight variation flavor
            set holelist [concat $allholes $allholes]
        }
        set weather [pick_weather]
        prune_rounds
        set key [round_key $chan $nick]
        if {[array size rounds] >= $golf::max_active_rounds} {
            to_player $nick $chan "$nick: the golf server is at its active-round limit. Please try again after an abandoned round expires or another player finishes."
            return
        }
        set rounds($key) [dict create \
            course $cname \
            holes $holelist \
            weather $weather \
            idx 0 \
            total 0 \
            scores {} \
            holecount $holes]
        set round_last_activity($key) [clock seconds]
        putserv "PRIVMSG $chan :\002⛳ $nick\002 tees off at \002$cname\002 for \002$holes holes\002! Weather: [lindex $weather 3]"
        show_hole $chan $nick
    }

    proc show_hole {chan nick} {
        variable rounds
        variable pub_trigger
        set key [round_key $chan $nick]
        if {![info exists rounds($key)]} return
        set d $rounds($key)
        set idx [dict get $d idx]
        set holes [dict get $d holes]
        set hole [lindex $holes $idx]
        set hnum [expr {$idx + 1}]
        set total [dict get $d holecount]
        set hname [lindex $hole 0]
        set par [lindex $hole 1]
        set yards [lindex $hole 2]
        set haz [lindex $hole 3]
        putserv "PRIVMSG $chan :\002Hole $hnum/$total\002 - \"$hname\" | Par \002$par\002, $yards yds | Watch out for $haz. Type \002$pub_trigger shot\002 to play it."
    }

    proc play_shot {chan nick} {
        variable rounds
        variable round_last_activity
        variable pub_trigger
        set key [round_key $chan $nick]
        if {![info exists rounds($key)]} {
            to_player $nick $chan "$nick: you don't have a round in progress. Start one with $pub_trigger 9 or $pub_trigger 18"
            return
        }
        set d $rounds($key)
        set idx [dict get $d idx]
        set holes [dict get $d holes]
        set hole [lindex $holes $idx]
        set par [lindex $hole 1]
        set hazdesc [lindex $hole 3]
        set hazchance [lindex $hole 4]
        set weather [dict get $d weather]

        # compute effective hazard chance after weather + gear
        set wpenalty [lindex $weather 1]
        set weargear [total_bonus $nick weather]
        set drivebonus [total_bonus $nick drive]
        set approachbonus [total_bonus $nick approach]
        set puttbonus [total_bonus $nick putt]
        set luckbonus [total_bonus $nick luck]

        set effhazard [expr {$hazchance + $wpenalty - $weargear - (($drivebonus+$approachbonus)/2) }]
        if {$effhazard < 2} { set effhazard 2 }
        if {$effhazard > 60} { set effhazard 60 }

        # roll for hazard trouble
        set roll [expr {int(rand()*100)}]
        set strokes $par
        set msgs {}

        # base random spread around par, better with gear/luck
        set skill [expr {$drivebonus+$approachbonus+$puttbonus+$luckbonus}]
        set skillshift [expr {int($skill/6)}]

        # chance of great shot (birdie/eagle/hio) - higher with gear+luck, lower with bad weather
        set greatchance [expr {8 + $luckbonus + $skillshift - ($wpenalty/2)}]
        if {$greatchance < 1} { set greatchance 1 }

        set hio_chance [expr {1 + ($luckbonus/3)}]
        if {$par != 3} { set hio_chance 0 }

        set r2 [expr {int(rand()*100)}]

        if {$par == 3 && $r2 < $hio_chance} {
            set strokes 1
            lappend msgs "\002★★★ HOLE IN ONE! ★★★\002 $nick aces the hole!"
            golf::hio_credit $chan $nick
        } elseif {$roll < $effhazard} {
            # trouble!
            set trouble [expr {int(rand()*3)}]
            switch -- $trouble {
                0 { incr strokes 2; lappend msgs "$nick finds $hazdesc... rough recovery, +2 strokes." }
                1 { incr strokes 1; lappend msgs "$nick lands in trouble near $hazdesc, +1 stroke." }
                2 { incr strokes 3; lappend msgs "$nick is having a NIGHTMARE in $hazdesc, +3 strokes!" }
            }
        } elseif {$r2 < $greatchance} {
            set drop [expr {1 + int(rand()*2)}]
            set strokes [expr {$par - $drop}]
            if {$strokes < 1} { set strokes 1 }
            lappend msgs "$nick strikes a beautiful shot!"
        } else {
            # Gear makes one stroke under par more LIKELY ($skill % of the
            # time); it no longer subtracts $skillshift strokes outright. Full
            # gear put skillshift at 11, so every ordinary hole came out at 1
            # stroke -- an "albatross plus" on every par 5 -- and a full-gear
            # 18-hole round paid out about 1,600 every single time.
            set variance [expr {int(rand()*3) - 1}]
            if {rand()*100 < $skill} { incr variance -1 }
            set strokes [expr {$par + $variance}]
            if {$strokes < 1} { set strokes 1 }
        }

        set rel [expr {$strokes - $par}]
        set sw [score_word $rel]

        set idx [dict get $d idx]
        set holes [dict get $d holes]
        set hole [lindex $holes $idx]
        set hname [lindex $hole 0]

        set line "$nick on \"$hname\": \002$strokes\002 strokes - $sw"
        putserv "PRIVMSG $chan :$line"
        foreach m $msgs { putserv "PRIVMSG $chan :$m" }

        dict set d total [expr {[dict get $d total] + $strokes}]
        dict lappend d scores $strokes
        dict set d idx [expr {$idx + 1}]
        set rounds($key) $d
        set round_last_activity($key) [clock seconds]

        set holecount [dict get $d holecount]
        if {[dict get $d idx] >= $holecount} {
            finish_round $chan $nick
        } else {
            show_hole $chan $nick
        }
    }

    proc finish_round {chan nick} {
        variable rounds
        variable round_last_activity
        set key [round_key $chan $nick]
        set d $rounds($key)
        set total [dict get $d total]
        set holes [dict get $d holes]
        set course [dict get $d course]
        set holecount [dict get $d holecount]

        set totalpar 0
        foreach h $holes { incr totalpar [lindex $h 1] }

        set rel [expr {$total - $totalpar}]
        if {$rel > 0} {
            set relstr "+$rel"
        } elseif {$rel == 0} {
            set relstr "E"
        } else {
            set relstr "$rel"
        }

        putserv "PRIVMSG $chan :\002🏁 $nick finishes $course ($holecount holes)!\002 Total: \002$total\002 (Par [expr {$totalpar}], \002$relstr\002)"

        # payout: base + bonus for being under par
        set payout [expr {50 + $holecount*5}]
        if {$rel < 0} { incr payout [expr {abs($rel) * 25}] }
        if {$rel <= -5} { incr payout 100 }
        addcredits $nick $payout
        putserv "PRIVMSG $chan :$nick earns \002$payout $golf::currency_name\002! (Balance: [credits $nick])"

        # stats
        incr_pdb $nick rounds_played 1
        set best [get_pdb $nick best_rel 999]
        if {$rel < $best} {
            set_pdb $nick best_rel $rel
            set_pdb $nick best_course $course
            putserv "PRIVMSG $chan :\002New personal best for $nick!\002"
        }
        incr_pdb $nick strokes_total $total
        incr_pdb $nick holes_total $holecount

        unset rounds($key)
        catch {unset round_last_activity($key)}
        save_data
    }

    proc quit_round {chan nick} {
        variable rounds
        variable round_last_activity
        set key [round_key $chan $nick]
        if {[info exists rounds($key)]} {
            unset rounds($key)
            catch {unset round_last_activity($key)}
            putserv "PRIVMSG $chan :$nick has abandoned their round. Shameful."
        } else {
            to_player $nick $chan "$nick: you have no round in progress."
        }
    }

    ##########################################################################
    # SHOP / GEAR
    ##########################################################################
    proc show_shop {chan nick} {
        variable shop_items
        variable pub_trigger
        to_player $nick $chan "\002== Pro Shop ==\002 (your balance: [credits $nick] $golf::currency_name)"
        foreach slot {driver irons putter ball glove shoes hat jacket} {
            set line "\002[string totitle $slot]\002: "
            set first 1
            foreach it $shop_items {
                if {[lindex $it 1] ne $slot} continue
                set id [lindex $it 0]
                set nm [lindex $it 2]
                set price [lindex $it 3]
                set owns [owns_item $nick $id]
                set tag ""
                if {$owns} { set tag "(owned)" } else { set tag "(${price}c)" }
                if {!$first} { append line ", " }
                append line "$nm $tag"
                set first 0
            }
            to_player $nick $chan "$line"
        }
        to_player $nick $chan "Use \002$pub_trigger buy <item name>\002 to purchase, \002$pub_trigger equip <item name>\002 to equip."
    }

    proc buy_item {chan nick itemq} {
        variable pub_trigger
        set it [find_shop_item_by_name $itemq]
        if {$it eq ""} {
            to_player $nick $chan "$nick: no such item '$itemq'. Check $pub_trigger shop"
            return
        }
        set id [lindex $it 0]
        set name [lindex $it 2]
        set price [lindex $it 3]
        if {[owns_item $nick $id]} {
            to_player $nick $chan "$nick: you already own the $name."
            return
        }
        if {[credits $nick] < $price} {
            to_player $nick $chan "$nick: you can't afford the $name ($price credits, you have [credits $nick])."
            return
        }
        addcredits $nick [expr {-$price}]
        set owned [owned_items $nick]
        lappend owned $id
        set_pdb $nick owned $owned
        set_equipped $nick [lindex $it 1] $id
        to_player $nick $chan "$nick bought and equipped the \002$name\002 for $price $golf::currency_name! (Balance: [credits $nick])"
        save_data
    }

    proc equip_item {chan nick itemq} {
        set it [find_shop_item_by_name $itemq]
        if {$it eq ""} {
            to_player $nick $chan "$nick: no such item '$itemq'."
            return
        }
        set id [lindex $it 0]
        set name [lindex $it 2]
        set slot [lindex $it 1]
        if {![owns_item $nick $id]} {
            to_player $nick $chan "$nick: you don't own the $name yet. Buy it first."
            return
        }
        set_equipped $nick $slot $id
        to_player $nick $chan "$nick equipped the \002$name\002."
        save_data
    }

    proc show_bag {chan nick} {
        to_player $nick $chan "\002$nick's bag:\002"
        foreach slot {driver irons putter ball glove shoes hat jacket} {
            set id [equipped $nick $slot]
            set it [find_shop_item $id]
            set name [lindex $it 2]
            to_player $nick $chan "  [string totitle $slot]: $name"
        }
    }

    ##########################################################################
    # STATS
    ##########################################################################
    proc show_stats {chan nick {req ""}} {
        if {$req eq ""} { set req $nick }
        set played [get_pdb $nick rounds_played 0]
        if {$played == 0} {
            to_player $req $chan "$nick hasn't finished a round yet. Get out there!"
            return
        }
        set best [get_pdb $nick best_rel 999]
        set bcourse [get_pdb $nick best_course "-"]
        set strokes [get_pdb $nick strokes_total 0]
        set holes [get_pdb $nick holes_total 0]
        set avg "n/a"
        if {$holes > 0} { set avg [format "%.2f" [expr {double($strokes)/$holes}]] }
        set hio [get_pdb $nick hio_count 0]
        set bs $best
        if {$best > 0 && $best != 999} { set bs "+$best" }
        if {$best == 0} { set bs "E" }
        if {$best == 999} { set bs "n/a" }
        to_player $req $chan "\002$nick's Career Stats\002 - Rounds: $played | Best: $bs on $bcourse | Avg strokes/hole: $avg | Holes-in-one: $hio | Credits: [credits $nick]"
    }

    proc show_top {chan {nick ""}} {
        set req $nick
        variable pdb
        set entries {}
        foreach idx [array names pdb "*,best_rel"] {
            set nick [lindex [split $idx ,] 0]
            set val $pdb($idx)
            if {![string is integer -strict $val]} continue
            if {$val == 999} continue
            lappend entries [list $nick $val]
        }
        if {[llength $entries] == 0} {
            to_player $req $chan "No completed rounds yet."
            return
        }
        set entries [lsort -integer -index 1 $entries]
        to_player $req $chan "\002== Top Golfers (best round vs par) ==\002"
        set n 0
        foreach e $entries {
            incr n
            if {$n > 10} break
            set nk [lindex $e 0]
            set v [lindex $e 1]
            set vs $v
            if {$v > 0} { set vs "+$v" }
            if {$v == 0} { set vs "E" }
            to_player $req $chan "  [ordinal $n]. $nk ($vs)"
        }
    }

    ##########################################################################
    # HOLE IN ONE TOURNAMENT
    ##########################################################################
    proc hio_credit {chan nick} {
        incr_pdb $nick hio_count 1
        variable tourney
        if {[info exists tourney(active)] && $tourney(active) && [info exists tourney(chan)] && [string equal -nocase $tourney(chan) $chan]} {
            # A regular-round ace during the active tournament window earns the
            # bonus too. Save only after the bonus is applied so the persisted
            # balance and HIO count are committed as one logical update.
            addcredits $nick 50
            putserv "PRIVMSG $chan :(Bonus: $nick nets 50 extra $golf::currency_name for the ace during tournament hours!)"
        }
        save_data
    }

    proc start_tourney {chan} {
        variable tourney
        variable tourney_jackpot_base
        variable tourney_jackpot_incr

        if {[info exists tourney(active)] && $tourney(active)} {
            putserv "PRIVMSG $chan :A tournament is already in progress!"
            return
        }
        set jackpot $tourney_jackpot_base
        if {[info exists tourney(rollover)]} {
            incr jackpot $tourney(rollover)
        }
        set course [pick_course]
        set holes [lindex $course 1]
        # find a par-3 hole for the tourney
        set par3s {}
        foreach h $holes { if {[lindex $h 1] == 3} { lappend par3s $h } }
        if {[llength $par3s] == 0} { set hole [lindex $holes 0] } else { set hole [pick_random $par3s] }

        set tourney(active) 1
        set tourney(chan) $chan
        set tourney(hole) $hole
        set tourney(course) [lindex $course 0]
        set tourney(jackpot) $jackpot
        set tourney(entries) {}
        set tourney(end) [expr {[clock seconds] + ($golf::tourney_window * 60)}]
        save_state 0

        set hname [lindex $hole 0]
        set yards [lindex $hole 2]
        variable pub_trigger
        putserv "PRIVMSG $chan :\002🏆 HOLE-IN-ONE TOURNAMENT! 🏆\002 One shot each at \"$hname\" ($yards yds) on [lindex $course 0]. Jackpot: \002$jackpot $golf::currency_name\002! Type \002$pub_trigger tourney\002 within $golf::tourney_window minutes to take your shot!"
    }

    proc tourney_shot {chan nick} {
        variable tourney
        if {![info exists tourney(active)] || !$tourney(active) || ![string equal -nocase $tourney(chan) $chan]} {
            to_player $nick $chan "$nick: there's no hole-in-one tournament running right now."
            return
        }
        if {[lsearch -exact $tourney(entries) [string tolower $nick]] >= 0} {
            to_player $nick $chan "$nick: you've already taken your shot in this tournament!"
            return
        }
        lappend tourney(entries) [string tolower $nick]
        # Saved straight away so a crash right after can't hand out a
        # second shot.
        save_state 0

        set hole $tourney(hole)
        set luckbonus [total_bonus $nick luck]
        set drivebonus [total_bonus $nick drive]
        set approachbonus [total_bonus $nick approach]
        set chance [expr {3 + ($luckbonus/2) + (($drivebonus+$approachbonus)/8)}]
        if {$chance < 1} { set chance 1 }
        if {$chance > 20} { set chance 20 }

        set roll [expr {int(rand()*100)}]
        if {$roll < $chance} {
            set jackpot $tourney(jackpot)
            addcredits $nick $jackpot
            incr_pdb $nick hio_count 1
            incr_pdb $nick tourney_wins 1
            putserv "PRIVMSG $chan :\002★★★★★ $nick ACES IT! HOLE IN ONE! ★★★★★\002 $nick takes the entire \002$jackpot $golf::currency_name\002 jackpot!"
            set tourney(active) 0
            set tourney(rollover) 0
            save_data
            save_state 0
        } else {
            set outcomes {
                "sails just over the green"
                "lands short in the bunker"
                "hits the pin and spins off - agonizingly close!"
                "finds the water, unlucky!"
                "drifts wide right into the rough"
            }
            set o [pick_random $outcomes]
            putserv "PRIVMSG $chan :$nick's shot $o. No ace this time."
        }
    }

    proc tourney_check_end {} {
        variable tourney
        variable tourney_jackpot_incr
        if {![info exists tourney(active)] || !$tourney(active)} return
        if {[clock seconds] >= $tourney(end)} {
            set chan $tourney(chan)
            if {[llength $tourney(entries)] == 0} {
                putserv "PRIVMSG $chan :The hole-in-one tournament window closed with no entries. Jackpot rolls over!"
            } else {
                putserv "PRIVMSG $chan :The hole-in-one tournament window has closed. No aces this time - jackpot rolls over!"
            }
            set tourney(rollover) [expr {$tourney(jackpot) - $golf::tourney_jackpot_base + $tourney_jackpot_incr}]
            if {$tourney(rollover) < 0} { set tourney(rollover) $tourney_jackpot_incr }
            set tourney(active) 0
            save_state 0
        }
    }

    proc show_tourney_status {chan nick} {
        variable tourney
        variable pub_trigger
        if {[info exists tourney(active)] && $tourney(active) && [string equal -nocase $tourney(chan) $chan]} {
            set hole $tourney(hole)
            set remaining [expr {$tourney(end) - [clock seconds]}]
            if {$remaining < 0} { set remaining 0 }
            set mins [expr {$remaining / 60}]
            set secs [expr {$remaining % 60}]
            to_player $nick $chan "\002Tournament active!\002 Hole: \"[lindex $hole 0]\" on $tourney(course) | Jackpot: $tourney(jackpot) | Entries: [llength $tourney(entries)] | Time left: ${mins}m ${secs}s | Type \002$pub_trigger tourney\002 to take your shot."
        } else {
            to_player $nick $chan "No tournament running right now. They occur automatically every $golf::tourney_interval minutes, or an admin can start one with $pub_trigger +start-tourney"
        }
    }

    proc time_check {min hr day mon yr} {
        variable tourney_interval
        tourney_check_end
        prune_rounds
        # At each minute boundary, expire an active tournament and, when the
        # configured interval lands on this minute, start the next one on the
        # most recently used allowed channel.
        # Eggdrop passes zero-padded "08"/"09", which expr reads as invalid
        # octal: this threw every minute from 08:00-09:59 and at :08/:09 of
        # every hour, so no tournament could ever start at those times.
        scan "$hr $min" "%d %d" hr min
        set totalmin [expr {$hr*60 + $min}]
        if {$tourney_interval > 0 && ($totalmin % $tourney_interval) == 0} {
            variable tourney
            if {![info exists tourney(active)] || !$tourney(active)} {
                variable last_chan
                # Only where the game is still allowed and the bot still is --
                # last_chan can be a channel since parted or disallowed.
                if {[info exists last_chan] && $last_chan ne "" &&
                    [validchan $last_chan] && [botonchan $last_chan] && [channel_allowed $last_chan]} {
                    start_tourney $last_chan
                }
            }
        }
    }

    ##########################################################################
    # !golfhelp - built-in help summary (masterhelp.tcl !bhelp-style)
    ##########################################################################

    proc help_id {nick host} {
        set nick [string range $nick 0 64]
        set host [string range $host 0 128]
        return [string tolower "$nick!$host"]
    }

    # Returns 1 (and does NOT record a hit) if the user is still on
    # cooldown. Returns 0 and records this hit if they're clear to proceed.
    proc help_ratelimited {nick host} {
        variable help_ratelimit_secs
        variable help_ratelimit_maxentries
        variable help_last_use

        set now [clock seconds]
        set id  [help_id $nick $host]

        if {[info exists help_last_use($id)] && ($now - $help_last_use($id)) < $help_ratelimit_secs} {
            return 1
        }
        if {[array size help_last_use] >= $help_ratelimit_maxentries} {
            help_evict_oldest
        }
        set help_last_use($id) $now
        return 0
    }

    proc help_evict_oldest {} {
        variable help_last_use
        set oldest_key ""
        set oldest_val 0
        foreach k [array names help_last_use] {
            if {$oldest_key eq "" || $help_last_use($k) < $oldest_val} {
                set oldest_key $k
                set oldest_val $help_last_use($k)
            }
        }
        if {$oldest_key ne ""} { unset help_last_use($oldest_key) }
    }

    proc help_safe {s} {
        regsub -all {[\r\n\001]} $s "" s
        return [string range $s 0 400]
    }

    # route_out: send one line to a player/channel according to a mode.
    proc route_out {mode nick chan text} {
        regsub -all {[\r\n\001]} $text "" text
        if {$text eq ""} { return }
        switch -- $mode {
            channel  { set target $chan; set verb PRIVMSG }
            chnotice { set target $chan; set verb NOTICE  }
            msg      { set target $nick; set verb PRIVMSG }
            default  { set target $nick; set verb NOTICE  }
        }
        if {$target eq ""} { set target $chan; set verb PRIVMSG }
        # puthelp, not putserv: these are informational replies (the shop is
        # ten lines) and putserv shares the queue the game itself uses.
        puthelp "$verb $target :$text"
    }

    # to_player: a reply meant for ONE player, routed by output_mode so it
    # doesn't flood the channel.
    proc to_player {nick chan text} {
        variable output_mode
        route_out $output_mode $nick $chan $text
    }

    proc help_send {nick chan text} {
        variable help_output
        variable output_mode
        set text [help_safe $text]
        set mode [expr {$help_output eq "" ? $output_mode : $help_output}]
        route_out $mode $nick $chan $text
    }

    # "!golf output [mode]": anyone can look, ops / bot owners can change it.
    proc cmd_output {nick chan hand mode} {
        variable output_mode
        if {$mode eq ""} {
            to_player $nick $chan "Output mode is \002$output_mode\002. Options: notice, msg, channel, chnotice."
            return
        }
        if {![matchattr $hand m|m $chan] && ![matchattr $hand n|n $chan] && ![matchattr $hand o|o $chan]} {
            to_player $nick $chan "$nick: only ops or bot owners can change the output mode."
            return
        }
        if {[lsearch -exact {notice msg channel chnotice} $mode] < 0} {
            to_player $nick $chan "$nick: unknown mode. Options: notice, msg, channel, chnotice."
            return
        }
        set output_mode $mode
        to_player $nick $chan "Output mode is now \002$mode\002 (until the next .rehash; edit output_mode in golf.tcl to make it permanent)."
    }

    proc schedule_help_cleanup {} {
        variable help_ratelimit_cleanup_secs
        catch {
            foreach t [utimers] {
                if {[lindex $t 1] eq "golf::help_cleanup"} { killutimer [lindex $t 2] }
            }
        }
        catch { utimer $help_ratelimit_cleanup_secs golf::help_cleanup }
    }

    proc help_cleanup {} {
        variable help_last_use
        variable help_ratelimit_secs

        set keep 7200
        if {($help_ratelimit_secs * 2) > $keep} { set keep [expr {$help_ratelimit_secs * 2}] }
        set cutoff [expr {[clock seconds] - $keep}]

        foreach key [array names help_last_use] {
            if {$help_last_use($key) < $cutoff} { unset help_last_use($key) }
        }

        schedule_help_cleanup
    }

    proc cmd_golfhelp {nick uhost hand chan text} {
        ;# text is unused on purpose -- !golfhelp always prints the full menu.
        if {![channel_allowed $chan]} { return }
        variable pub_trigger
        if {[help_ratelimited $nick $uhost]} { return }
        set t $pub_trigger
        help_send $nick $chan "\002Golf!\002 -- 9/18 hole rounds, gear shop, career stats, and a scheduled hole-in-one tournament."
        help_send $nick $chan "Type \002$t\002 -- show the in-game command summary."
        help_send $nick $chan "Type \002$t 9\002 or \002$t 18\002 -- start/continue a round."
        help_send $nick $chan "Type \002$t shot\002 -- play your next shot (aliases: shot/hit/swing)."
        help_send $nick $chan "Type \002$t shop\002, \002$t buy <item>\002, \002$t equip <item>\002, \002$t bag\002 -- gear and clothing."
        help_send $nick $chan "Type \002$t stats \[nick\]\002 or \002$t top\002 -- career stats and the leaderboard."
        help_send $nick $chan "Type \002$t tourney\002 -- check or join the hole-in-one tournament."
        help_send $nick $chan "Type \002$t quit\002 -- abandon your current round."
        help_send $nick $chan "Type \002$t output \[mode\]\002 -- where replies to you go (notice, msg, channel, chnotice); ops can change it."
        help_send $nick $chan "Channel access is controlled by golf::channels_allowed in the script (* = all channels, or a list like {#golf #games})."
    }

    ##########################################################################
    # COMMAND DISPATCH
    ##########################################################################
    # Bare declare + conditional init, not "variable last_chan \"\"" -- that
    # unconditionally blanked it on every rehash, so time_check's automatic
    # every-$tourney_interval-minutes tournament silently stopped firing
    # (it only knows which channel to start in via $last_chan) until some
    # player happened to type a !golf command again after the rehash.
    variable last_chan
    if {![info exists last_chan]} { set last_chan "" }

    proc cmd_golf {nick uhost hand chan text} {
        variable last_chan
        variable pub_trigger
        if {![channel_allowed $chan]} { return }
        set last_chan $chan
        set text [string trim $text]
        if {[string length $text] > $golf::max_arg_length} {
            to_player $nick $chan "$nick: command is too long."
            return
        }
        # regexp, not [split]: split makes an empty word for every extra
        # space, so "buy  Pro Tour Ball" looked up " Pro Tour Ball" and
        # matched nothing.
        set args [regexp -all -inline {\S+} $text]
        set sub [string tolower [lindex $args 0]]

        # Per-nick cooldown for the informational commands. Only !golfhelp had
        # one; "!golf shop" (ten lines), stats, top, etc. could be repeated as
        # fast as anyone could type. Playing (shot/9/18/tourney) is ungated.
        if {$sub ni {9 18 shot hit swing tourney buy equip quit}} {
            variable info_cooldown_secs
            variable info_last_use
            set id [string tolower $nick]
            set now [clock seconds]
            if {[info exists info_last_use($id)] && ($now - $info_last_use($id)) < $info_cooldown_secs} { return }
            set info_last_use($id) $now
        }

        switch -- $sub {
            "" {
                to_player $nick $chan "\002Golf!\002 Commands: $pub_trigger 9 | $pub_trigger 18 | $pub_trigger shot | $pub_trigger shop | $pub_trigger buy <item> | $pub_trigger equip <item> | $pub_trigger bag | $pub_trigger stats | $pub_trigger top | $pub_trigger tourney | $pub_trigger quit"
            }
            "9" { golf::begin_or_error $chan $nick 9 }
            "18" { golf::begin_or_error $chan $nick 18 }
            "shot" { golf::play_shot $chan $nick }
            "hit" { golf::play_shot $chan $nick }
            "swing" { golf::play_shot $chan $nick }
            "shop" { golf::show_shop $chan $nick }
            "buy" {
                set item [join [lrange $args 1 end]]
                if {$item eq ""} {
                    to_player $nick $chan "Usage: $pub_trigger buy <item name>"
                } else {
                    golf::buy_item $chan $nick $item
                }
            }
            "equip" {
                set item [join [lrange $args 1 end]]
                if {$item eq ""} {
                    to_player $nick $chan "Usage: $pub_trigger equip <item name>"
                } else {
                    golf::equip_item $chan $nick $item
                }
            }
            "bag" { golf::show_bag $chan $nick }
            "stats" {
                set who [lindex $args 1]
                if {$who eq ""} { set who $nick }
                golf::show_stats $chan $who $nick
            }
            "top" { golf::show_top $chan $nick }
            "tourney" {
                variable tourney
                if {[info exists tourney(active)] && $tourney(active) && [string equal -nocase $tourney(chan) $chan]} {
                    golf::tourney_shot $chan $nick
                } else {
                    golf::show_tourney_status $chan $nick
                }
            }
            "quit" { golf::quit_round $chan $nick }
            "output" { golf::cmd_output $nick $chan $hand [string tolower [lindex $args 1]] }
            "+start-tourney" {
                if {[matchattr $hand "m|m" $chan]} {
                    golf::start_tourney $chan
                } else {
                    to_player $nick $chan "$nick: you don't have access to that."
                }
            }
            default {
                to_player $nick $chan "Unknown golf command. Try: $pub_trigger 9 | $pub_trigger 18 | $pub_trigger shot | $pub_trigger shop | $pub_trigger stats"
            }
        }
    }

    proc begin_or_error {chan nick holes} {
        variable rounds
        variable pub_trigger
        set key [round_key $chan $nick]
        if {[info exists rounds($key)]} {
            to_player $nick $chan "$nick: you already have a round in progress! Use $pub_trigger shot to continue, or $pub_trigger quit to abandon it."
            return
        }
        start_round $chan $nick $holes
    }

    # Load once per process, not on every rehash. $pdb is already rehash-safe
    # on its own (bare "variable pdb" above + the no-op "array set pdb {}"
    # merge), so an unconditional load_data here did nothing useful on a
    # rehash except actively overwrite that correct in-memory state with
    # whatever was last written to disk -- discarding any change that hadn't
    # reached a save_data call yet.
    ##########################################################################
    # RUNTIME STATE ACROSS RESTARTS
    ##########################################################################
    # Rounds in progress, the tournament (including the jackpot rollover)
    # and last_chan only lived in memory. A .rehash keeps them, but a
    # .restart, .die or kill dropped them all: every unfinished round was
    # lost and the jackpot's accumulated rollover reset to the base amount.
    #
    # The tournament part is written whenever the tournament changes, so the
    # jackpot survives even a crash. Rounds are written only on an orderly
    # shutdown and removed from the file as soon as they're loaded again --
    # otherwise a round finished after that point could be brought back
    # (and paid out a second time) by a later crash and restart.
    proc state_file {} {
        variable datafile
        return "${datafile}.state"
    }

    proc save_state {{with_rounds 0}} {
        variable tourney
        variable rounds
        variable round_last_activity
        variable last_chan
        set state [dict create version 1 saved [clock seconds] \
            tourney [array get tourney] last_chan $last_chan]
        if {$with_rounds} {
            dict set state rounds [array get rounds]
            dict set state activity [array get round_last_activity]
        }
        set file [state_file]
        set tmp ""
        set f ""
        if {[catch {
            set f [::datadir::temp $file tmp]
            puts $f $state
            close $f
            set f ""
            ::datadir::commit $tmp $file
        } err]} {
            if {$f ne ""} { catch {close $f} }
            catch {file delete -- $tmp}
            putlog "golf.tcl: could not save game state: $err"
            return 0
        }
        return 1
    }

    proc load_state {} {
        variable tourney
        variable rounds
        variable round_last_activity
        variable last_chan
        variable round_max_age
        variable tourney_jackpot_base
        variable tourney_jackpot_incr
        set file [state_file]
        if {![file exists $file]} { return }
        if {[catch {
            set f [::datadir::reader $file]
            set state [read $f]
            close $f
            dict size $state
        } err]} {
            catch {close $f}
            putlog "golf.tcl: ignoring unreadable state file $file: $err"
            return
        }
        set now [clock seconds]
        if {[dict exists $state tourney] && ![catch {array set t [dict get $state tourney]}]} {
            if {[info exists t(rollover)] && [string is integer -strict $t(rollover)] && $t(rollover) >= 0} {
                set tourney(rollover) $t(rollover)
            }
            if {[info exists t(active)] && $t(active) == 1 &&
                [info exists t(end)] && [string is integer -strict $t(end)] &&
                [info exists t(jackpot)] && [string is integer -strict $t(jackpot)] &&
                [info exists t(chan)] && [info exists t(hole)] && [info exists t(course)] && [info exists t(entries)]} {
                if {$now < $t(end)} {
                    array set tourney [array get t]
                } else {
                    # Its window closed while the bot was down: roll the
                    # jackpot over quietly, as tourney_check_end would have.
                    set tourney(rollover) [expr {max($tourney_jackpot_incr, $t(jackpot) - $tourney_jackpot_base + $tourney_jackpot_incr)}]
                    set tourney(active) 0
                }
            }
        }
        if {[dict exists $state last_chan] && $last_chan eq ""} {
            set last_chan [dict get $state last_chan]
        }
        set restored 0
        if {[dict exists $state rounds] && ![catch {
            array set saved_rounds [dict get $state rounds]
            array set saved_activity [dict get $state activity]
        }]} {
            foreach key [array names saved_rounds] {
                set d $saved_rounds($key)
                if {![info exists saved_activity($key)] || ($now - $saved_activity($key)) > $round_max_age} continue
                if {[catch {dict get $d course; dict get $d holes; dict get $d weather
                            dict get $d idx; dict get $d total; dict get $d scores; dict get $d holecount}]} continue
                set rounds($key) $d
                set round_last_activity($key) $saved_activity($key)
                incr restored
            }
        }
        if {$restored} { putlog "golf.tcl: restored $restored round(s) in progress." }
        # Drop the rounds from the file now that they're back in memory.
        save_state 0
    }

    variable pdb_loaded
    if {![info exists pdb_loaded]} {
        load_data
        load_state
        set pdb_loaded 1
    }

    # EVNT callbacks receive the event name as their first argument. Always
    # returns 0: for the signal events a 1 tells Eggdrop to skip its own
    # handling (this used to return save_data's 1).
    proc lifecycle_save {type {arg ""}} {
        save_data
        # Everything but a rehash ends this interpreter (or may: sighup and
        # sigterm can be configured not to), so take the rounds along too.
        if {$type ne "prerehash"} { save_state 1 }
        # If the bot is still running 30s after a signal it didn't stop on,
        # drop the rounds from the file again -- left there, a later crash
        # would bring back rounds that have since been finished and paid.
        if {$type in {sigterm sigquit sighup}} {
            catch { utimer 30 [list golf::save_state 0] }
        }
        return 0
    }

    # Save before a rehash, restart, .die or kill. Replaced on every load so
    # repeated rehashes cannot stack them.
    foreach ev {prerehash prerestart die sigterm sigquit sighup} {
        catch { unbind evnt - $ev golf::save_data }
        catch { unbind evnt - $ev golf::lifecycle_save }
        catch { bind evnt - $ev golf::lifecycle_save }
    }
    unset ev

    ##########################################################################
    # BIND (rehash-safe -- see bound_trigger/bound_flags note above)
    ##########################################################################
    if {$bound_trigger ne ""} {
        catch { unbind pub $bound_flags $bound_trigger golf::cmd_golf }
        set bound_trigger ""
        set bound_flags   ""
    }
    if {[catch {bind pub $pub_flags $pub_trigger golf::cmd_golf} err]} {
        putlog "golf.tcl: failed to bind $pub_trigger (flags \"$pub_flags\"): $err"
    } else {
        set bound_trigger $pub_trigger
        set bound_flags   $pub_flags
    }

    if {$bound_help_trigger ne ""} {
        catch { unbind pub $bound_help_flags $bound_help_trigger golf::cmd_golfhelp }
        set bound_help_trigger ""
        set bound_help_flags   ""
    }
    if {[catch {bind pub $help_flags $help_trigger golf::cmd_golfhelp} err]} {
        putlog "golf.tcl: failed to bind $help_trigger (flags \"$help_flags\"): $err"
    } else {
        set bound_help_trigger $help_trigger
        set bound_help_flags   $help_flags
    }

    schedule_help_cleanup
}

putlog "golf.tcl loaded (trigger=$golf::pub_trigger, flags=$golf::pub_flags, help_trigger=$golf::help_trigger) - type $golf::pub_trigger in channel to play!"
