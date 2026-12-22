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
#  homerunsmash.tcl  --  HomerunSmash: a pitch-and-swing minigame for Eggdrop
#
#  NOT AFFILIATED WITH, ENDORSED BY, OR ASSOCIATED WITH MAJOR LEAGUE
#  BASEBALL, MLB ADVANCED MEDIA, ANY MLB CLUB, OR ANY TRADEMARKED
#  "HOME RUN DERBY" EVENT, BROADCAST, OR PRODUCT. This is original,
#  independently-written software using ordinary, generic baseball
#  vocabulary (pitch, swing, single, double, triple, homerun, batting
#  average) that describes the sport itself, not any specific commercial
#  property. No team names, player names, logos, or other third-party
#  trademarks appear anywhere in this script or its output. If you are
#  running this bot, you are welcome to rename the game, the trigger
#  words, or any in-channel text below to whatever you like.
#
#  An ongoing, all-day background game. From time to time the bot throws a
#  pitch into the channel; anyone can take a hack at it with !swing. One
#  swing decides the whole pitch -- hit or miss, that's it until the next
#  pitch. Miss it and it's a strikeout. Make contact and -- unless it gets
#  robbed -- you notch a single/double/triple/homerun, bank points toward
#  your career rank, AND bank the same points toward a separate spendable
#  balance, and homeruns pay cash. Cash and spendable points both buy
#  gear (bat/glove/cleats/clothes/glasses/hat/socks/helmet) and batting-average
#  training, both of which make your NEXT swing better. There is no ending --
#  just five gear rarities (Gray -> Green -> Blue -> Purple -> Orange) and a batting average that inches toward 1.000.
#
#  Modeled after Duck_Hunt.tcl's "something interesting periodically happens
#  in the channel, react fast" shape, but built from scratch for this game's
#  own mechanics (there's no shared code with Duck Hunt).
#
#  INSTALL:
#    1. Copy this file to your eggdrop's scripts/ directory.
#    2. Add to your eggdrop.conf:
#         source scripts/homerunsmash.tcl
#    3. .rehash or restart the bot.
#
#  All game data (every player's stats, money, spendable points, gear,
#  batting-average skill) is saved to scripts/homerunsmash.db and reloaded
#  automatically.
#
#  HOW A PITCH WORKS
#  ---------------------------------------------------------------------
#   - Roughly $pitches_per_day pitches are thrown per channel per day, spread
#     out at random (checked once a minute -- see check_for_pitch).
#   - ONE SWING DECIDES THE WHOLE PITCH. Whoever swings first has a
#     $base_miss_chance% (40%) chance to strike out and a 60% chance to
#     make contact -- either way, that single swing ends the pitch for
#     everybody. The bot won't throw another pitch until the next
#     scheduled (or forced) one. A miss is a real STRIKEOUT: it counts as
#     an at-bat with no hit, so it pulls that player's Career AVG down
#     exactly like a real strikeout would.
#   - On contact, the type of hit is picked from a weighted table: 60%
#     homerun, 15% single, 15% double, 10% triple. Then there's a flat
#     $catch_chance% (5%) chance ANY ball in play -- including a would-be
#     homerun -- gets robbed for an out instead. A robbed catch counts as
#     an at-bat with no hit too, same as a strikeout. An out costs
#     nothing -- no points lost, no gear lost, nothing removed.
#   - Points: single=1, double=2, triple=3, homerun=4, added to career
#     points (which drive the rank/tier system, and are never spent) AND
#     to a separate spendable points balance (which CAN be spent -- see
#     PROGRESSION below). Only homeruns pay cash ($money_per_homerun, $5
#     by default).
#
#  PROGRESSION (spend cash from homeruns, or spendable points from any hit)
#  ---------------------------------------------------------------------
#   - Gear: !homerun buy <bat|glove|cleats|clothes|glasses|hat|socks|helmet>
#     [money|points]. Each category has its own tier ladder (cost table:
#     $gear_tier_prices, in dollars) and nudges a different knob -- some
#     shave % off your miss chance, some shave % off getting robbed, some
#     add flat % to your homerun odds on contact. See "!homerunhelp shop".
#     There are exactly five fixed gear rarities. Effects use the exact
#     underlying rarity tier (1, 6, 12, 20, or 25). Orange T25 is the maximum.
#     Paying in points costs $points_per_dollar points per dollar of the listed price.
#   - Batting-average training: !homerun train [n] [money|points]. Raises
#     your personal BA SKILL (separate from your real, computed career AVG
#     -- see below) by n hundredths (default 1), at an escalating price per
#     hundredth so it's a genuine long-term grind. BA skill linearly pulls
#     your hit distribution toward "every ball in play is a homerun": at
#     0.000 it changes nothing, at 1.000 every single contact is a
#     homerun. Getting there is deliberately slow -- see ba_step_cost
#     below. Paying in points costs $points_per_dollar points per dollar.
#
#  CAREER TIER BA BONUS
#  ---------------------------------------------------------------------
#  Climbing the career-points tier ladder (Rookie -> Bench Player ->
#  Starter -> All-Star -> Superstar -> MVP -> Legend -> Hall of Famer ->
#  Greatest -> Angelic -> Legendary -- see !homerun rank/tier_name) grants
#  a small, ONE-TIME, permanent bump the first time a player reaches each
#  new tier: +0.01 BA Skill (same size as one manual training step), a
#  small permanent nudge to every swing stat (miss chance, catch/rob
#  chance, homerun odds), and a flat cash + spendable-points payout. It's
#  on top of (not instead of) manual "!homerun train" and gear, which
#  still work exactly as before. It's still a real grind: 11 tiers total
#  caps this path's own BA Skill contribution at +0.11, and the last tier
#  alone (Legendary) needs 12,000 career points.
#  See tier_ba_per_tier/tier_miss_per_tier/tier_catch_per_tier/
#  tier_hr_per_tier/tier_points_per_tier/tier_money_per_tier and
#  apply_tier_ba_bonus, and "Tier BA bonus" in !homerun stats for a
#  player's current progress.
#
#  CAREER AVG vs BA SKILL -- these are two different numbers, both shown in
#  !homerun stats, and it's worth being clear about which is which:
#   - "Career AVG" is the real, computed batting average (hits / at-bats)
#     from your actual swings -- an honest record, like a real stat line.
#   - "BA Skill" is the purchased 0.000-1.000 gauge described above. It's
#     a game mechanic (how good your swing is getting), not a record of
#     what already happened. A maxed-out BA Skill of 1.000 will, over time,
#     push your Career AVG toward 1.000 too (every contact becomes a hit),
#     but the two numbers move independently and are reported separately
#     so nobody mistakes one for the other.
#
#  COMMANDS  (default trigger: !homerun ; swinging is !swing ; forcing a
#  pitch is !pitch ; help is !homerunhelp -- those three are top-level
#  commands of their own, NOT "!homerun <word>" subcommands)
#  ---------------------------------------------------------------------
#   !swing                          - take a hack at a live pitch (also
#                                     works as "!homerun swing")
#   !homerunhelp [topic]            - command list, or details on one topic
#                                     (rules|swing|shop|train|stats|admin|
#                                     levels|tiers) -- always answered by
#                                     NOTICE/PRIVMSG to the asker, never
#                                     posted to the channel
#
#  EVERY command below except !swing/!homerun swing and the pitch
#  announcements themselves answers the same way -- privately, by NOTICE
#  (default) or a direct PRIVMSG, controlled per command group by
#  $info_output (stats/top/rank/gear/shop), $action_output (buy/train),
#  and $admin_output (pitch/give/merge/reset/save/load) in CONFIG -- each
#  can also be set to "channel" to post publicly like the old behavior.
#  See homerunsmash::reply.
#   !homerun stats [nick]           - a player's full stat card
#   !homerun top [hr|avg|ba|points] [n]
#                                    - leaderboard: career points (default),
#                                      homeruns, or career AVG (min at-bats
#                                      to qualify -- see avg_rank_min_ab)
#   !homerun rank [nick]            - rank tier + leaderboard position
#   !homerun shop                   - gear tiers + BA training, with your
#                                     current levels and next-tier costs
#   !homerun buy <gear> [money|points]
#                                    - buy the next tier of one gear category,
#                                      paying with cash (default) or points
#   !homerun train [n] [money|points]
#                                    - buy n hundredths of BA skill (default 1),
#                                      paying with cash (default) or points
#   !homerun gear [nick]            - a player's equipped gear tiers
#   !pitch                          - (op/master only) force a pitch right now
#                                     (its own command, not a !homerun subcommand)
#   !homerun give <nick> <amount> [money|points]
#                                    - (op/master only) adjust a player's cash
#                                      (default) or spendable points
#   !homerun merge <old> <new>      - (bot master only) manually fold <old>'s
#                                     progress into <new> -- the intentional,
#                                     human-verified replacement for the
#                                     automatic host-based merging this used
#                                     to do (see IDENTITY / HARDENING below)
#   !homerun reset CONFIRM          - (bot master only) wipe ALL data; the
#                                     literal word CONFIRM is required so a
#                                     stray "!homerun reset" can't nuke it
#   !homerun save / !homerun load   - manual data save/load (bot master)
#
#  Every command above is also rate-limited per player identity (see
#  RATE LIMITING below) -- separately from swinging's own cooldown, which
#  is deliberately short since rapid re-swinging after a miss is the point.
#
#  IDENTITY / HARDENING
#  ---------------------------------------------------------------------
#  Every player's money, stats, and gear are worth real progress, so a
#  record should survive nick changes and shouldn't be forgeable by
#  spoofing someone else's nick -- or handed to a stranger by accident.
#  Records are keyed as follows:
#   1. If the caller is IDENTIFIED to the bot (an Eggdrop "hand", i.e. they
#      matched a user record -- not just an unauthenticated "*"), their
#      record is keyed on that hand. This is the one identity an IRC nick
#      change or a spoofed nick can't touch, and it's the only automatic
#      merge this script performs: seeing an auth hand for a nick that
#      already has an unauthenticated record folds that record in, since
#      identifying is proof it's genuinely the same person.
#   2. Otherwise a record is keyed on the caller's lowercased nick. This is
#      the weakest anchor (nick changes lose it), but it's also the SAFE
#      one -- see the note below on why host is not used to bridge it.
#  WHY HOST IS NOT AUTO-TRUSTED: an earlier version of this script also
#  reused a record when the caller's host matched one on file, so a nick
#  change alone wouldn't lose progress. That's exploitable -- IRC hosts are
#  routinely shared (NAT, a household, a public wifi network, a VPN exit),
#  so anyone who happens to connect from the same host as an existing
#  player would silently be handed that player's money, stats, and gear
#  under a brand new nick, without ever proving they're the same person.
#  Host is still recorded (phosts below) for a human admin's
#  reference, but it no longer drives identity resolution on its own. If a
#  player genuinely changes nicks and wants their unauthenticated progress
#  carried over, a bot master can do it explicitly and deliberately with
#  !homerun merge <old nick> <new nick> -- a human decision, not an
#  automatic one. See get_idkey / migrate_to_hand / merge_records below.
#
#  RATE LIMITING
#  ---------------------------------------------------------------------
#  Every command is cooldown-gated per player identity, keyed per
#  individual COMMAND, with the window length shared by command group so
#  mashing one command doesn't eat the window for an unrelated one (same
#  rationale talkbot_cost.tcl documents for its own cooldowns): swinging
#  has its own short cooldown (purely anti-flood, since one swing resolves
#  the whole pitch); read-only lookups (stats/top/rank/shop/gear) each get
#  their own window of $info_cooldown_secs; spending commands (buy/train)
#  each get $action_cooldown_secs; and admin commands (pitch/give/merge/
#  reset/save/load) each get $admin_cooldown_secs.
#
#  Everything except the pitch announcement and the swing result also goes
#  out on Eggdrop's low-priority help queue (puthelp) rather than the main
#  one, so a burst of multi-line replies can't crowd out the bot's own
#  protocol traffic. See homerunsmash::say.
#
#  CAVEAT, worth knowing before you tune these: "identity" is the same
#  idkey the rest of the script uses, which for a player who has NOT
#  identified to the bot is just their lowercased nick. Those players can
#  therefore reset any of their own cooldowns with /nick. Only the
#  channel-visible no-live-pitch reply is keyed on the channel instead
#  (see cmd_swing), because that one can be turned into a flood; the rest
#  only rate-limit output aimed back at the caller, so the worst a
#  nick-cycler achieves is spamming themselves. Identified players get the
#  real per-identity guarantee.
#
#  !homerunhelp gets TWO cooldown checks stacked: one overall window that
#  gates !homerunhelp as a whole (so nobody dodges the limit by rotating
#  rules -> swing -> shop -> ...), plus a separate window PER TOPIC
#  (rules/swing/shop/train/stats/admin/levels/tiers/default each cool down
#  independently on top of that) so hammering one topic -- several lines
#  each -- is capped without blocking a switch to a different topic once
#  the overall window clears. See $swing_cooldown_secs /
#  $info_cooldown_secs / $action_cooldown_secs / $admin_cooldown_secs /
#  $help_cooldown_secs.
#
##############################################################################

# Rehash-safe initialization: configuration is re-read, but persistent/runtime
# arrays are initialized only once so a second source cannot erase game state.
# saved data lives in <eggdrop>/data, see datadir.tcl
source [file join [file dirname [file normalize [info script]]] datadir.tcl]
namespace eval homerunsmash {
    # Anchored to wherever this script actually lives, not to Eggdrop's
    # current working directory -- see baseball.tcl's identical rationale
    # if this bot also runs that script.
    variable script_dir [file normalize [file dirname [info script]]]

    # ---------------------------------------------------------------- config
    variable trigger      "homerun"
    variable cmdprefix    "!"
    variable swingword    "!swing"
    # Forcing a pitch is its own top-level command rather than a
    # "!homerun pitch" subcommand -- it's still op/master-only (see
    # cmd_pitch), it just isn't buried behind the trigger word.
    variable pitchword    "!pitch"
    # Derived, not hand-typed, so it can never drift out of sync with
    # $trigger: "!" + "homerun" + "help" = "!homerunhelp".
    variable helpword     "${cmdprefix}${trigger}help"
    ;# Empty = every channel the bot is on. Otherwise a list of channels.
    variable channels     {#yourchannel}
    variable datafile     [file join [::datadir::dir homerunsmash scripts/homerunsmash.db*] homerunsmash.db]
    # Refuse absurdly large/corrupt databases before allocating parser state.
    # This is a defensive backstop against a damaged or tampered local DB.
    variable max_datafile_bytes 5242880
    variable autosavesecs 300

    # Longest a single outgoing NOTICE/PRIVMSG line is allowed to be before
    # it's wrapped onto a second line. IRC's raw-line limit is 512 bytes
    # INCLUDING the ":nick!user@host COMMAND target :" the server prepends
    # (or, for something the bot sends, however Eggdrop frames it) -- go
    # over that and the server truncates or drops the overflow rather than
    # wrapping it, which is what was cutting the longer !homerunhelp lines
    # off mid-word. Kept well under 512 to leave room for that prefix (a
    # long hostmask alone can eat 80-100 bytes) on every network, not just
    # this one. See homerunsmash::wrap_text / homerunsmash::say.
    variable max_line_chars 400

    # Roughly how many pitches land per channel per day, spread at random
    # (checked once a minute -- number_of_pitches_per_day/1440 chance per
    # check when no pitch is currently live). Tune to taste.
    variable pitches_per_day    30
    # How long a live pitch waits for a swing before it's ruled a foul ball
    # that got away and the cycle resets. 5 minutes.
    variable pitch_timeout_secs 300

    # ---- Rate limiting (see the header's RATE LIMITING section) ----------
    # Minimum seconds between swings from the SAME identity, purely
    # anti-flood -- kept short since a swing resolves (and ends) the whole
    # pitch immediately, so there's no reason to make someone wait.
    variable swing_cooldown_secs  1
    # Read-only lookups: stats/top/rank/shop/gear.
    variable info_cooldown_secs   3
    # Spending commands: buy/train.
    variable action_cooldown_secs 2
    # Admin commands: pitch/give/merge/reset/save/load.
    variable admin_cooldown_secs  2
    # !homerunhelp.
    variable help_cooldown_secs   5
    # The "there's no pitch to swing at" reply. This is the only reply the
    # bot puts in the CHANNEL without a live pitch, so it's the only one
    # that can be turned into a flood -- hence its own, much longer window,
    # and note it's keyed on the channel rather than the caller (see
    # cmd_swing). Nobody needs a personal copy of this message.
    variable noswing_cooldown_secs 15

    # Where !homerunhelp answers go: "notice" (default) or "msg" (a direct
    # PRIVMSG to the asker). Either way it NEVER posts to the channel.
    variable help_output "notice"

    # Where every OTHER command's reply goes -- one setting per command
    # group, each "notice" (default), "msg" (direct PRIVMSG to the caller),
    # or "channel" (posted publicly, the old behavior). Swinging and pitch
    # announcements are NOT covered by these -- those always stay in the
    # channel since the whole point is that everyone sees the pitch land.
    # See homerunsmash::reply below.
    variable info_output   "notice"  ;# read-only lookups: stats/top/rank/gear/shop
    variable action_output "notice"  ;# spending commands: buy/train
    variable admin_output  "notice"  ;# pitch/give/merge/reset/save/load

    # One swing decides the whole pitch: $base_miss_chance% (40%) chance to
    # strike out, otherwise contact. Gear can shave the miss chance down
    # further (see gear_effect_type/gear_effect_per_tier), clamped at
    # $miss_floor. Floor is 0 -- enough bat/glasses/cleats tiers (combined
    # reduction >= $base_miss_chance) genuinely zero it out, which is what
    # trips progression_capped below into converting a player's game into
    # endgame character-level XP.
    variable base_miss_chance 40
    variable miss_floor 0

    # Flat chance that ANY ball in play -- of any type, including a
    # would-be homerun -- gets robbed for an out instead. That out counts
    # as an at-bat with no hit, same as a strikeout (see cmd_swing), but
    # costs nothing beyond that: no points lost, no gear lost, nothing
    # removed. Gear can shave this down,
    # clamped at $catch_floor (0 -- enough glove/hat tiers genuinely zero
    # it out too, same "capped" condition as miss chance above).
    variable catch_chance 5
    variable catch_floor  0

    # Base hit-type distribution on contact (must sum to 100): 60% of
    # contact is a homerun, 15% a single, 15% a double, 10% a triple.
    # Gear's flat "hr" bonus (see gear tables) shifts weight OUT OF
    # single+double+triple TOGETHER (proportionally, by each one's current
    # share) and INTO homerun -- clamped by $nonhr_floor, which is 0, so
    # enough helmet/clothes/socks tiers (combined bonus >= single+double+
    # triple, i.e. >= 40) can push homerun odds on contact all the way to
    # 100% by gear alone. BA Skill training (see pick_hit_type) then
    # linearly pulls this WHOLE distribution toward all-homerun on top of
    # whatever gear already did -- BA Skill is a separate, independent
    # path to the same 100%, not required for gear to get there on its own.
    variable hit_weights {single 15 double 15 triple 10 homerun 60}
    variable nonhr_floor 0

    # ---- Character level (endgame progression past fully-maxed gear) --
    # Once a player's gear ALONE has pushed miss chance to 0%, catch/rob
    # chance to 0%, AND homerun odds on contact to 100% (see
    # progression_capped), every further hit's point value stops being
    # credited to spendable points (ppoints) and is redirected into level
    # XP instead -- career points/rank are NEVER touched by this, they
    # keep accumulating exactly as always. Every $level_xp_per_level XP
    # is one character level. Leveling raises stats using the same kind
    # of flat per-unit rate as gear's gear_effect_per_tier table:
    #   - BA Skill:      +$level_ba_per_level per level (0.01, same
    #                     granularity as one manual "!homerun train" step)
    #   - Points/hit:    +$level_points_per_level per level, applied to
    #                     EVERY hit from then on (not just while capped) --
    #                     mirrors glove/cleats/clothes/socks's 0.50/tier
    #   - Homerun cash:  +$level_money_per_level per level, added to
    #                     $money_per_homerun on every homerun from then on
    #                     -- mirrors helmet's 1.00/tier, the richest rate
    # These bonuses are permanent character stats, not tied to staying
    # capped -- like BA Skill, once earned they never go away.
    variable level_xp_per_level     50
    variable level_ba_per_level     0.01
    variable level_points_per_level 0.5
    variable level_money_per_level  1

    # ---- Career tier BA bonus ------------------------------------------
    # Separate from the gear-capped character-level system just above.
    # Career TIER (Rookie ... Legendary, driven purely by career points --
    # see tier_name/tier_index/cmd_rank) is its own progression axis, and
    # reaching a NEW tier for the first time grants a one-time, permanent
    # BA Skill bump of $tier_ba_per_tier (0.01 -- same granularity as one
    # manual "!homerun train" step or one character level), PLUS small
    # permanent bumps to every swing stat (miss chance reduction, catch/
    # rob reduction, homerun odds -- $tier_miss_per_tier/$tier_catch_per_tier/
    # $tier_hr_per_tier, same shape as gear's per-tier effect but small),
    # and a flat $tier_points_per_tier spendable points + $tier_money_per_tier
    # cash payout. It stacks with (does not replace) manual training via
    # "!homerun train", which still works in cash or points exactly as
    # before, and with gear, which still works exactly as before too.
    #
    # It's still a grind, not a shortcut: there are 11 tiers total, so the
    # absolute most the BA Skill piece can ever add on its own is
    # 11 * 0.01 = 0.11 BA Skill -- and reaching the last one (Legendary)
    # takes 12,000 career points, same brutal climb as always. Getting
    # from there to a maxed 1.000 BA Skill still requires real training
    # spend (or capped gear + character levels) on top. The swing-stat
    # bumps are deliberately small (11 tiers * 0.3 = 3.3 max on each of
    # miss/catch/hr) -- gear and BA Skill training remain the real levers.
    #
    # tier_thresholds/tier_names must stay the same length and same order
    # (index 0 = Rookie ... index 10 = Legendary) -- tier_name/tier_index
    # both walk them in lockstep.
    variable tier_names {
        Rookie {Bench Player} Starter {All-Star} Superstar MVP Legend
        {Hall of Famer} Greatest Angelic Legendary
    }
    variable tier_thresholds {0 20 50 100 200 400 800 1500 3000 6000 12000}
    variable tier_ba_per_tier 0.01
    variable tier_miss_per_tier   0.3
    variable tier_catch_per_tier  0.3
    variable tier_hr_per_tier     0.3
    variable tier_points_per_tier 3
    variable tier_money_per_tier  3

    # Points toward career rank -- awarded for every hit type, not just
    # homeruns. The SAME amount is also credited to a player's spendable
    # points balance (ppoints -- see the DATA comment below), so points
    # are both a career/rank record AND a second currency, alongside cash,
    # that can be spent in the shop and on BA training.
    variable points_map  {single 1 double 2 triple 3 homerun 4}
    # Minimum at-bats to qualify for the "!homerun top avg" leaderboard --
    # without this, a 1-for-1 player with a single early hit would sit at
    # 1.000 above everyone with a real track record. Same idea as a
    # real batting-title qualifier.
    variable avg_rank_min_ab 20
    # Cash -- ONLY homeruns pay. This is the sole source of the money spent
    # on gear and BA training (alongside spendable points -- see below).
    variable money_per_homerun 5

    # Points<->dollar exchange rate for anything priced in $gear_tier_prices
    # or via ba_step_cost: a point price is always this many times the
    # dollar price. Set to 1 so points and dollars are exchanged 1:1 (e.g.
    # a $25 gear tier costs 25 points too). Spending points this way does
    # NOT touch career points/rank -- see ppoints below.
    variable points_per_dollar 1

    # ---- Gear ---------------------------------------------------------
    # Gear uses ONLY five player-facing rarity levels. The underlying tier
    # number is the exact tier whose stats and price are used:
    #
    #   Gray   = tier 1
    #   Green  = tier 6
    #   Blue   = tier 12
    #   Purple = tier 20
    #   Orange = tier 25
    #
    # There are NO purchasable tiers between those five levels. A purchase
    # jumps directly to the next rarity/tier, so gear effects are based on
    # the exact starting tier's stats.
    variable gear_categories {bat glove cleats clothes glasses hat socks helmet}
    variable gear_allowed_tiers {1 6 12 20 25}
    variable gear_rarity_names {Gray Green Blue Purple Orange}
    variable gear_tier_prices {
        1 25
        6 900
        12 4900
        20 10500
        25 14000
    }

    # What each category's tiers actually do, and by how much PER TIER
    # (cumulative -- tier 3 gives 3x the per-tier amount). Three knobs:
    #   miss  -- subtracted from your miss chance on your next swing
    #   catch -- subtracted from the chance your contact gets robbed
    #   hr    -- flat % shifted from single into homerun on contact
    # Split across categories so no single item dominates: three items
    # nudge miss chance (bat/glasses/cleats), two nudge catch chance
    # (glove/hat), three nudge homerun odds (helmet/clothes/socks).
    array set gear_effect_type {
        bat      miss
        glasses  miss
        cleats   miss
        glove    catch
        hat      catch
        helmet   hr
        clothes  hr
        socks    hr
    }
    array set gear_effect_per_tier {
        bat      0.75
        glasses  0.75
        cleats   0.50
        glove    0.50
        hat      0.25
        helmet   1.00
        clothes  0.50
        socks    0.50
    }

    # ---- Batting-average (BA) skill training ---------------------------
    # A per-player float, 0.000-1.000, bought in .01 increments via
    # "!homerun train". Cost of buying the (step)'th hundredth (step 0 = the
    # very first .00->.01) escalates so reaching 1.000 is a long-term
    # grind, not something one hot streak of homeruns pays for: hundredth 1
    # is $50, hundredth 50 (.50->.51) is $300, hundredth 99 (.99->1.00) is
    # $545 -- and maxing the whole ladder from scratch costs roughly
    # $29,750 total.
    variable ba_base_cost   50
    variable ba_cost_slope  10.0
    ;# Safety cap on how many hundredths one "!homerun train" call can buy in
    ;# one go, purely so a single command can't dump a wall of output --
    ;# call it again for more (subject to the buy/train action cooldown).
    variable train_max_per_call 25
}

# ============================================================================
#  DATA
# ============================================================================
#
#  Everything is keyed by "idkey" -- see the IDENTITY / HARDENING block in
#  the header comment, and get_idkey below.
#
#  pnick(idkey)   = the player's most-recently-seen display nick
#  phost(idkey)   = most-recently-seen user@host
#  phosts(idkey)  = short history of recent hosts -- ADMIN REFERENCE ONLY,
#                   see the header's "WHY HOST IS NOT AUTO-TRUSTED" note;
#                   this is never used to automatically resolve identity.
#  phand(idkey)   = the Eggdrop auth hand, if any, tied to this record
#  pmoney(idkey)  = integer dollars
#  ppoints(idkey) = integer SPENDABLE points balance -- separate from the
#                   career "points" field inside pstats below. Both are
#                   credited the same amount on every hit, but only
#                   ppoints goes down when spent on gear/training; the
#                   career points field (and the rank it drives) is never
#                   touched by spending. Priced at $points_per_dollar
#                   points per dollar of the equivalent cash cost.
#  pstats(idkey)  = {ab h single double triple homerun outs points} -- a
#                   miss is folded into "outs" like any other out, there's
#                   no separate misses/strikeouts field; "points" here is
#                   the career/rank total, never spent (see ppoints above)
#  pskill(idkey)  = BA Skill, float 0.000-1.000
#  pgear(idkey)   = 8 ints, tier per category, order = $gear_categories
#  plevel(idkey)  = character level, integer, 0 and up -- see the CONFIG
#                   comment on level_xp_per_level. Only advances once gear
#                   alone has capped miss/catch/homerun (progression_capped)
#  plevelxp(idkey)= XP banked toward the next character level -- points
#                   redirected here (instead of ppoints) once capped
#  ptierlvl(idkey)= highest CAREER TIER INDEX (0=Rookie ... 10=Legendary --
#                   see tier_thresholds/tier_names) already credited with
#                   its one-time BA Skill bump (tier_ba_per_tier). -1 means
#                   none credited yet. Entirely separate from plevel above:
#                   this is driven by career POINTS alone, not gear, and is
#                   the ONLY stat a tier-up ever touches. See
#                   apply_tier_ba_bonus.
#
namespace eval homerunsmash {
    # [variable] first, so each name is bound to THIS namespace. Without it,
    # "array exists active" inside namespace eval falls back to a GLOBAL of
    # the same name -- and generic names like "active" or "timer" are ones
    # other scripts use. A global scalar called active or timer made the
    # array set below throw and aborted loading the whole script.
    foreach _a {pnick phost phosts phand pmoney ppoints pstats pskill pgear plevel plevelxp ptierlvl active timer last_action_at} {
        variable $_a
        if {![array exists $_a]} { array set $_a {} }
    }
    unset _a

    # ---- Runtime-only pitch state (never persisted; a restart just means
    # any pitch in flight is gone, same as Duck Hunt losing in-flight ducks
    # on restart).
    #   active(chan)        1/0 -- is a pitch currently live on this chan
    #   timer(chan)          utimer ID for the current pitch's expiry
    # ---- Runtime-only per-identity command cooldowns (see RATE LIMITING
    # in the header comment). Reset on restart, same as pitch state above.
    # Every distinct key ever passed to cooldown_ok becomes a permanent
    # entry here -- for a real player x command-category key that's
    # bounded by the player base, but help's per-topic key folds in
    # attacker-controlled text (see pub_help's 16-char cap comment), so
    # this needs its own periodic prune the same way fishing.tcl prunes
    # last_fish/beer_until. See prune_cooldowns below.
    # Guarded like the arrays above rather than reset outright: this block
    # re-runs on every re-source, and blindly zeroing the prune clock just
    # forces a redundant sweep on the next command.
    variable last_cooldown_prune
    if {![info exists last_cooldown_prune]} { set last_cooldown_prune 0 }
    variable cooldown_prune_interval 300
    # Comfortably larger than the largest configured cooldown above
    # (help_cooldown_secs, 5s by default) -- retention just needs to
    # outlast the longest window cooldown_ok actually checks against.
    variable cooldown_retention_secs 900
    # Backstop cap, same role as fishing.tcl's max_state_entries: if
    # something pathological (e.g. topic-spam) inflates the array far
    # beyond the real active player base before the next timed prune,
    # drop it rather than let it grow unbounded.
    variable max_cooldown_entries 5000

    # ---- Save debouncing (see PERSISTENCE below) ------------------------
    # Set by mark_dirty whenever in-memory data changes; cleared by
    # save_data actually writing it out. Lets frequent events (every swing,
    # every buy/train) avoid triggering their own synchronous disk write --
    # they just flip this flag, and the existing $autosavesecs timer is what
    # actually flushes to disk, at most once per autosave interval no
    # matter how much game activity happens in between.
    #
    # Guarded, NOT reset, on a re-source. This block re-runs every time the
    # file is sourced, and "variable data_dirty 0" threw the flag away: any
    # unsaved change still pending at that moment was silently demoted to
    # "nothing to save", so the next autosave tick skipped it and the work
    # was lost at the next restart. The prerehash/prerestart/die flush binds
    # below cover the ordinary paths by writing first, but a bare re-source
    # ("source scripts/homerunsmash.tcl" from the partyline, a second source
    # line in the conf) fires no event at all -- so the flag has to survive
    # on its own rather than depend on something else having run first.
    variable data_dirty
    if {![info exists data_dirty]} { set data_dirty 0 }
}

# ============================================================================
#  SMALL HELPERS
# ============================================================================

proc homerunsmash::clamp {v lo hi} {
    if {$v < $lo} { return $lo }
    if {$v > $hi} { return $hi }
    return $v
}

# Tcl considers NaN/Inf valid doubles. They are not valid game state because
# comparisons against NaN are false and formatting/arithmetic can then poison
# later records. Keep this helper deliberately small and Tcl-8.6 compatible.
proc homerunsmash::finite_double {v} {
    if {![string is double -strict $v]} { return 0 }
    if {[catch {expr {double($v) == double($v) && abs(double($v)) <= 1.0e100}} ok]} { return 0 }
    return $ok
}

proc homerunsmash::rrange {lo hi} {
    return [expr {$lo + int(rand() * ($hi - $lo + 1))}]
}

# Breaks one long string into <= $maxlen-char pieces on word boundaries
# (never mid-word) so a caller can send each piece as its own line instead
# of one oversized line that an IRC server would silently truncate or drop
# the tail of. A single word longer than $maxlen on its own is hard-cut,
# since there's no boundary to break it on.
proc homerunsmash::wrap_text {text maxlen} {
    set chunks {}
    set cur ""
    foreach word [split $text " "] {
        if {$cur eq ""} {
            set cur $word
        } elseif {[string length $cur] + 1 + [string length $word] <= $maxlen} {
            append cur " " $word
        } else {
            lappend chunks $cur
            set cur $word
        }
        while {[string length $cur] > $maxlen} {
            lappend chunks [string range $cur 0 [expr {$maxlen - 1}]]
            set cur [string range $cur $maxlen end]
        }
    }
    if {$cur ne ""} { lappend chunks $cur }
    if {[llength $chunks] == 0} { lappend chunks "" }
    return $chunks
}

# Wraps every occurrence of the command words -- the configured swing word
# (!swing), trigger (!homerun) and help word (!homerunhelp) -- in IRC bold
# (\002). The longest word is tried first so "!homerunhelp" is bolded whole
# and never as "!homerun" + "help". Text that is ALREADY inside a bold pair is
# left alone, otherwise the extra \002 would toggle the bold OFF in the middle
# of it.
proc homerunsmash::bold_cmds {text} {
    variable cmdprefix
    variable trigger
    variable swingword
    variable helpword
    set words {}
    foreach w [list $helpword "${cmdprefix}${trigger}" $swingword] {
        if {$w ne "" && $w ni $words} { lappend words $w }
    }
    if {[llength $words] == 0} { return $text }
    set words [lsort -decreasing -command homerunsmash::bold_len_cmp $words]
    set alts {}
    foreach w $words { lappend alts [regsub -all {[][{}()\\.+*?^$|]} $w {\\&}] }
    set re "([join $alts |])(?!\[A-Za-z0-9_\])"
    set i 0
    set outparts {}
    # Splitting on \002 leaves the even-numbered pieces outside bold and the
    # odd-numbered ones inside it.
    foreach part [split $text "\002"] {
        if {$i % 2 == 0} { regsub -all $re $part "\002&\002" part }
        lappend outparts $part
        incr i
    }
    return [join $outparts "\002"]
}
proc homerunsmash::bold_len_cmp {a b} {
    return [expr {[string length $a] - [string length $b]}]
}

# Sends $text to $target (a nick for NOTICE/msg, a channel for PRIVMSG),
# wrapping it across multiple lines first if it's longer than
# $max_line_chars -- see the CONFIG comment on that variable for why.
#
# $queue selects which Eggdrop output queue to use:
#   "serv" -- putserv, the normal queue. For CHANNEL-VISIBLE GAME EVENTS
#             only (the pitch announcement, the swing result): those are
#             time-critical, everyone is watching for them, and there is at
#             most one per pitch.
#   "help" -- puthelp, the low-priority queue Eggdrop provides precisely for
#             bulk replies to a single user. Everything else goes here.
#             This matters: "!homerunhelp stats" is thirteen lines and
#             "!homerun shop" is eleven, all of which used to be shoved
#             through putserv ahead of the bot's own protocol traffic. A
#             handful of players each holding a 5s help cooldown was enough
#             to keep the main queue saturated and get the bot flood-kicked
#             or ping-timed out -- a self-inflicted flood from an entirely
#             unprivileged command.
proc homerunsmash::say {irccmd target text {queue "serv"}} {
    # Final output boundary: even if a future caller forgets to sanitize a
    # user-controlled value, it cannot inject a second IRC line.
    set target [homerunsmash::sanitize $target 64]
    # keepbold=1: \002 (bold) survives here. Without it the sanitize below
    # stripped EVERY control byte, so the script's own bold markers never
    # reached IRC. Everything else (CR/LF, \001 CTCP, colors) is still
    # stripped. Then the command words (!swing, !homerun, !homerunhelp) are
    # bolded -- see bold_cmds.
    set text [homerunsmash::sanitize $text 4000 1]
    set text [homerunsmash::bold_cmds $text]
    # Reserve room for the "... " continuation marker that gets prepended
    # below. Wrapping to the full max_line_chars and THEN adding four more
    # characters put continuation lines over the budget max_line_chars
    # exists to keep -- which on a network with long hostmasks is exactly
    # the 512-byte truncation the wrap is there to avoid.
    set width [expr {$homerunsmash::max_line_chars - 4}]
    if {$width < 40} { set width 40 }
    set first 1
    foreach line [homerunsmash::wrap_text $text $width] {
        if {$first} {
            set out "$irccmd $target :$line"
            set first 0
        } else {
            # A continuation line -- mark it so it doesn't read as a
            # separate, unrelated line when a long message wraps.
            set out "$irccmd $target :... $line"
        }
        if {$queue eq "help"} { puthelp $out } else { putserv $out }
    }
}

# Strips control bytes (line-injection / fake-formatting protection, same
# rationale as baseball.tcl's identical helper) and caps length before a
# user-supplied string (nick lookups, buy/train args) is echoed back or
# used to build a message.
proc homerunsmash::sanitize {text {maxlen 32} {keepbold 0}} {
    set text [string map {\r "" \n " " \t " "} $text]
    set out ""
    foreach ch [split $text ""] {
        scan $ch %c code
        if {$keepbold && $code == 2} { append out $ch ; continue }
        if {$code < 0x20 || $code == 0x7F} { continue }
        append out $ch
    }
    set out [string trim $out]
    if {[string length $out] > $maxlen} {
        set out [string range $out 0 [expr {$maxlen - 1}]]
    }
    return $out
}

# Sweeps last_action_at of anything older than cooldown_retention_secs,
# at most once per cooldown_prune_interval (cheap early-return the rest
# of the time), plus a hard-cap backstop. Mirrors fishing.tcl's
# prune_runtime_state / fishhelp::prune_last -- same problem (a
# per-identity/per-key runtime array with no natural expiry), same fix.
proc homerunsmash::prune_cooldowns {} {
    variable last_action_at
    variable last_cooldown_prune
    variable cooldown_prune_interval
    variable cooldown_retention_secs
    variable max_cooldown_entries
    set now [clock seconds]
    # The hard cap is checked on EVERY call, outside the interval gate; only
    # the timed sweep below is rate-limited. It used to sit inside the gate,
    # which meant the cap was enforced at most once per cooldown_prune_interval
    # (300s) -- and the thing the cap exists to contain is help's per-topic
    # key, which folds in caller-supplied text and can be minted far faster
    # than that. An unauthenticated flooder rotating /nick and topic could
    # add keys for five minutes straight with the backstop asleep. Checking
    # it every call costs one O(1) array size.
    if {[array size last_action_at] > $max_cooldown_entries} {
        homerunsmash::trim_cooldowns
    }
    if {$now - $last_cooldown_prune < $cooldown_prune_interval} { return }
    set last_cooldown_prune $now
    foreach k [array names last_action_at] {
        if {$now - $last_action_at($k) >= $cooldown_retention_secs} {
            unset last_action_at($k)
        }
    }
    homerunsmash::trim_cooldowns
}

# Drops the oldest entries until last_action_at is back within
# max_cooldown_entries. Split out of prune_cooldowns so the hard cap can be
# applied on its own, without the timed sweep.
proc homerunsmash::trim_cooldowns {} {
    variable last_action_at
    variable max_cooldown_entries
    if {[array size last_action_at] > $max_cooldown_entries} {
        set _entries {}
        foreach _k [array names last_action_at] {
            lappend _entries [list $last_action_at($_k) $_k]
        }
        set _entries [lsort -integer -index 0 $_entries]
        set _remove [expr {[llength $_entries] - $max_cooldown_entries}]
        for {set _i 0} {$_i < $_remove} {incr _i} {
            unset -nocomplain last_action_at([lindex [lindex $_entries $_i] 1])
        }
    }
}

# Per-key cooldown, in memory only (resets on restart). $key should already
# include which identity AND which command group it's gating -- see the
# RATE LIMITING section in the header comment for why commands are grouped
# rather than sharing one global cooldown or each getting its own.
proc homerunsmash::cooldown_ok {key seconds} {
    variable last_action_at
    homerunsmash::prune_cooldowns
    set now [clock seconds]
    if {[info exists last_action_at($key)] &&
        $now - $last_action_at($key) < $seconds} {
        return 0
    }
    set last_action_at($key) $now
    return 1
}

# Bot master (global 'n') or channel op ('o') -- used to gate the
# force-a-pitch / adjust-cash admin commands. merge/reset/save/load use a
# stricter master-only check (see ismaster below) since those affect data
# bot-wide, not just one channel's.
#
# An unidentified caller's hand arrives as "" or "*", neither of which is a
# real handle. matchattr returns 0 for those on a sane Eggdrop, but these
# two procs are the ONLY gate on forcing pitches, minting currency, merging
# records and wiping the database -- so the non-handle case is rejected
# explicitly here rather than left to depend on how a given build's
# matchattr happens to treat a bogus handle.
proc homerunsmash::valid_hand {hand} {
    return [expr {$hand ne "" && $hand ne "*"}]
}

proc homerunsmash::isadmin {hand chan} {
    if {![homerunsmash::valid_hand $hand]} { return 0 }
    if {[matchattr $hand n]} { return 1 }
    if {$chan ne "" && [matchattr $hand o|o $chan]} { return 1 }
    return 0
}

proc homerunsmash::ismaster {hand} {
    if {![homerunsmash::valid_hand $hand]} { return 0 }
    return [matchattr $hand n]
}

proc homerunsmash::channel_ok {chan} {
    variable channels
    # Empty, {*} and {all} all mean every channel. Treat malformed config as
    # disabled rather than throwing from every command/time tick.
    if {$channels eq "" || $channels eq "*" || [string equal -nocase $channels "all"]} {
        return 1
    }
    if {[catch {set configured [llength $channels]}]} { return 0 }
    if {$configured == 0} { return 1 }
    foreach c $channels {
        if {[string equal -nocase $c $chan]} { return 1 }
    }
    return 0
}

# Canonical key for the runtime pitch-state arrays (active/timer).
#
# These used to be keyed on the channel string exactly as it arrived, and it
# does NOT arrive the same way everywhere: check_for_pitch takes it from
# [channels] (the casing in eggdrop.conf) while every command handler takes
# it from its pub bind (the casing the server put on the line). On a network
# where those differ -- "#YourChannel" in the config, "#yourchannel" on the wire
# -- throw_pitch set active(#YourChannel) while cmd_swing read
# active(#yourchannel), so !swing reported "no pitch" at a live pitch, the
# expiry timer was the only thing that could ever clear it, and
# check_for_pitch happily threw a SECOND pitch on top of the first. IRC
# channel names are case-insensitive, so the key has to be too.
proc homerunsmash::chankey {chan} {
    return [string tolower $chan]
}

# ============================================================================
#  IDENTITY / HARDENING
# ============================================================================

proc homerunsmash::record_host {idkey host} {
    variable phosts
    if {$host eq ""} { return }
    set lhost [string tolower $host]
    if {![info exists phosts($idkey)]} { set phosts($idkey) {} }
    set cur $phosts($idkey)
    set cur [lsearch -all -inline -not -exact $cur $lhost]
    set cur [linsert $cur 0 $lhost]
    if {[llength $cur] > 5} { set cur [lrange $cur 0 4] }
    set phosts($idkey) $cur
}

proc homerunsmash::ensure_player {idkey {nick ""} {host ""} {hand ""}} {
    variable pstats
    variable pmoney
    variable ppoints
    variable pgear
    variable pskill
    variable plevel
    variable plevelxp
    variable ptierlvl
    variable pnick
    variable phost
    variable gear_categories
    # [catch {llength ...}]: a stats value that is not a well-formed list
    # makes llength THROW, and this proc sits under every single command a
    # player can type -- so one malformed record meant that player got a Tcl
    # error on every command, permanently, with no way to recover short of
    # hand-editing the db. Treating "not a list" as "wrong length" routes it
    # into the repair branch below, which rebuilds it.
    if {![info exists pstats($idkey)]} {
        set pstats($idkey) {0 0 0 0 0 0 0 0}
    } elseif {[catch {llength $pstats($idkey)} _plen] || $_plen != 8} {
        # Backward compat: older saves carried a separate "misses" field
        # (and, briefly, a "so" field too) in the layout
        # {ab h single double triple homerun outs misses points [so]}.
        # Those are gone now -- a miss is just an out -- so fold whatever
        # was in misses/so into outs and drop them, rather than letting
        # statget/statadd hit the wrong index.
        # Every index is defaulted, not just 6-9: a truncated or
        # hand-edited db entry shorter than six elements would otherwise
        # leave ab/h/single/... holding empty strings, and the very next
        # arithmetic on them ("can't use empty string as operand") would
        # throw on EVERY command that player types, permanently.
        # If it isn't parseable as a list at all, lindex throws here just as
        # llength did above, so fall back to an empty list and let the
        # per-field integer check below zero everything out.
        if {[catch {lrange $pstats($idkey) 0 end} old]} { set old {} }
        foreach {_i _name} {0 ab 1 h 2 single 3 double 4 triple 5 homerun
                            6 outs 7 misses 8 points 9 so} {
            set $_name [lindex $old $_i]
            if {![string is wideinteger -strict [set $_name]]} { set $_name 0 }
        }
        set outs [expr {$outs + $misses + $so}]
        set pstats($idkey) [list $ab $h $single $double $triple $homerun $outs $points]
    } else {
        # Right LENGTH is not the same as right CONTENT. A record can be a
        # well-formed 8-element list whose fields are blank or non-numeric
        # (a hand-edited db, a partially-written line). The branch above
        # never sees those -- it only runs when llength != 8 -- so scrub
        # them here instead. Without this, the first arithmetic downstream
        # ("expected floating-point number but got \"\"", from rate_str)
        # throws on every single command that player types, forever.
        set clean {}
        set dirty 0
        foreach _v $pstats($idkey) {
            if {[string is wideinteger -strict $_v]} {
                lappend clean $_v
            } else {
                lappend clean 0
                set dirty 1
            }
        }
        if {$dirty} { set pstats($idkey) $clean }
    }
    # These four are guarded independently of pstats, not initialized only
    # alongside it: a save predating any of them (the exact case the
    # migration branch above exists to serve) can have pstats for a key
    # with no pmoney/pgear/pskill/ppoints entry, and every later read of
    # those -- gear_tier, cmd_stats, merge_records -- would throw "no such
    # element in array".
    if {![info exists pmoney($idkey)]}  { set pmoney($idkey) 0 }
    if {![info exists ppoints($idkey)]} { set ppoints($idkey) 0 }
    if {![info exists pgear($idkey)]} {
        set pgear($idkey) {0 0 0 0 0 0 0 0}
    } elseif {[catch {llength $pgear($idkey)} _glen]
              || $_glen != [llength $gear_categories]} {
        # Repair malformed/legacy gear records before any gear read.
        set pgear($idkey) {0 0 0 0 0 0 0 0}
    } else {
        # Migrate legacy per-tier gear to the nearest supported rarity.
        set _gear_clean {}
        foreach _gear_tier $pgear($idkey) {
            lappend _gear_clean [homerunsmash::normalize_gear_tier $_gear_tier]
        }
        set pgear($idkey) $_gear_clean
    }
    if {![info exists pskill($idkey)]}  { set pskill($idkey) 0.0 }
    if {![info exists plevel($idkey)]}  { set plevel($idkey) 0 }
    if {![info exists plevelxp($idkey)]} { set plevelxp($idkey) 0 }
    # -1 = "no tier BA bonus credited yet". Left for apply_tier_ba_bonus to
    # catch up to whatever tier this player's EXISTING career points already
    # qualify for the next time it runs (next hit, or a merge) -- so a save
    # from before this feature existed still gets retroactively credited
    # for every tier it already passed, exactly once each, no double-count.
    if {![info exists ptierlvl($idkey)]} { set ptierlvl($idkey) -1 }

    # Sanitize scalar progression/currency fields too. A syntactically valid
    # 8-field pstats record is not enough to make the rest of a player record
    # safe: a damaged DB can contain NaN/strings/negative balances in the
    # auxiliary arrays and trigger errors or impossible economy states later.
    # wideinteger, not integer: on Tcl 8.5/8.6 "integer" stops at
    # 4,294,967,295, so a bigger balance (an admin "give", or a long career)
    # was "repaired" to 0 here and dropped on the next load.
    foreach _v {pmoney ppoints plevel plevelxp} {
        if {![string is wideinteger -strict [set ${_v}($idkey)]]} { set ${_v}($idkey) 0 }
    }
    # ptierlvl's "nothing credited yet" sentinel is -1, NOT 0 -- 0 means
    # "Rookie has already been paid out". Repairing a corrupt value to 0
    # along with the currency fields above therefore silently swallowed the
    # Rookie tier's one-time bonus for that player instead of letting
    # apply_tier_ba_bonus catch them up from scratch, which is the whole
    # point of the sentinel.
    if {![string is integer -strict $ptierlvl($idkey)]} { set ptierlvl($idkey) -1 }
    if {$pmoney($idkey) < 0} { set pmoney($idkey) 0 }
    if {$ppoints($idkey) < 0} { set ppoints($idkey) 0 }
    if {$plevel($idkey) < 0} { set plevel($idkey) 0 }
    if {$plevelxp($idkey) < 0} { set plevelxp($idkey) 0 }
    set _max_tier [expr {[llength $homerunsmash::tier_thresholds] - 1}]
    if {$ptierlvl($idkey) < -1} { set ptierlvl($idkey) -1 }
    if {$ptierlvl($idkey) > $_max_tier} { set ptierlvl($idkey) $_max_tier }
    if {![homerunsmash::finite_double $pskill($idkey)]} { set pskill($idkey) 0.0 }
    set pskill($idkey) [homerunsmash::clamp $pskill($idkey) 0.0 1.0]

    # Self-heal: every swing processed by cmd_swing increments ab by
    # exactly 1 alongside exactly one of h/outs, so ab should always equal
    # h+outs exactly -- it can never legitimately be LOWER. If it is, that
    # can only be inherited drift from an even older save layout (predating
    # the misses/so fold-in above) where a strikeout didn't count as an ab.
    # Silently correct it here so it can't stay wrong forever once found.
    # Safe to do bare arithmetic here: both branches above guarantee an
    # 8-element, all-integer list by this point.
    set _ab   [lindex $pstats($idkey) 0]
    set _h    [lindex $pstats($idkey) 1]
    set _outs [lindex $pstats($idkey) 6]
    if {$_ab < $_h + $_outs} {
        set pstats($idkey) [lreplace $pstats($idkey) 0 0 [expr {$_h + $_outs}]]
    }
    # Enforce the game invariants on every touched record. A locally edited or
    # partially migrated database must not be able to create negative hits,
    # negative outs, or a career total that disagrees with the hit breakdown.
    set _svals {}
    foreach _idx {1 2 3 4 5 6 7} {
        set _v [lindex $pstats($idkey) $_idx]
        if {$_v < 0} { set _v 0 }
        lappend _svals $_idx $_v
    }
    foreach {_idx _v} $_svals { set pstats($idkey) [lreplace $pstats($idkey) $_idx $_idx $_v] }
    set _hcalc [expr {[lindex $pstats($idkey) 2] + [lindex $pstats($idkey) 3] + [lindex $pstats($idkey) 4] + [lindex $pstats($idkey) 5]}]
    set pstats($idkey) [lreplace $pstats($idkey) 1 1 $_hcalc]
    set _abcalc [expr {$_hcalc + [lindex $pstats($idkey) 6]}]
    set pstats($idkey) [lreplace $pstats($idkey) 0 0 $_abcalc]
    if {$nick ne ""} { set pnick($idkey) $nick }
    if {$host ne ""} {
        set phost($idkey) $host
        homerunsmash::record_host $idkey $host
    }
    if {$hand ne "" && $hand ne "*"} { set homerunsmash::phand($idkey) $hand }
}

# Folds oldkey's progress into newkey, then discards oldkey. Stats/money
# are SUMMED (it's the same person's history); gear keeps the BETTER tier
# per category rather than summing, so this can never be used to stack two
# records' gear into more than the best either one had. BA Skill keeps the
# higher of the two. Used automatically when an auth hand proves the same
# person as an existing unauthenticated record (migrate_to_hand below), and
# manually via the master-only "!homerun merge" command.
proc homerunsmash::merge_records {oldkey newkey} {
    variable pstats
    variable pmoney
    variable ppoints
    variable pgear
    variable pskill
    variable plevel
    variable plevelxp
    variable ptierlvl
    variable phosts
    variable phand
    variable gear_categories
    if {$oldkey eq $newkey} { return }
    if {![info exists pstats($oldkey)]} { return }
    homerunsmash::ensure_player $newkey
    homerunsmash::ensure_player $oldkey

    foreach f {ab h single double triple homerun outs points} {
        homerunsmash::statadd $newkey $f [homerunsmash::statget $oldkey $f]
    }
    incr pmoney($newkey) $pmoney($oldkey)
    incr ppoints($newkey) $ppoints($oldkey)
    if {[info exists pskill($oldkey)] && $pskill($oldkey) > $pskill($newkey)} {
        set pskill($newkey) $pskill($oldkey)
    }
    # Character level: take the higher level outright (like BA Skill), and
    # pool the banked XP from both -- homerunsmash::apply_level_ups then
    # rolls any resulting overflow into further levels immediately, so a
    # merge can never leave a record sitting on more XP than one level needs.
    if {[info exists plevel($oldkey)] && $plevel($oldkey) > $plevel($newkey)} {
        set plevel($newkey) $plevel($oldkey)
    }
    if {[info exists plevelxp($oldkey)]} {
        incr plevelxp($newkey) $plevelxp($oldkey)
    }
    homerunsmash::apply_level_ups $newkey
    # Tier BA bonus: carry over whichever key is already further along (so
    # a merge can never LOSE credit already given), then let
    # apply_tier_ba_bonus catch newkey up to its now-combined career points
    # in case the merge itself crossed a new tier threshold.
    if {[info exists ptierlvl($oldkey)] && $ptierlvl($oldkey) > $ptierlvl($newkey)} {
        set ptierlvl($newkey) $ptierlvl($oldkey)
    }
    homerunsmash::apply_tier_ba_bonus $newkey
    for {set i 0} {$i < [llength $gear_categories]} {incr i} {
        set cat [lindex $gear_categories $i]
        set ot [homerunsmash::gear_tier $oldkey $cat]
        set nt [homerunsmash::gear_tier $newkey $cat]
        if {$ot > $nt} { homerunsmash::set_gear_tier $newkey $cat $ot }
    }
    # catch the iteration: phosts is a list, and foreach over a value that
    # is not a well-formed list throws -- which here would abort the merge
    # AFTER the stats had already been summed into newkey but BEFORE oldkey
    # was removed, leaving the duplicate record that re-merges and re-doubles
    # on every later command (the same failure mode the unset comment below
    # warns about).
    if {[info exists phosts($oldkey)]} {
        catch {
            foreach h $phosts($oldkey) { homerunsmash::record_host $newkey $h }
        }
    }
    # Carry over the auth hand on record too (admin-reference only, same
    # as phosts) rather than silently dropping it when oldkey is deleted.
    if {[info exists phand($oldkey)] && ![info exists phand($newkey)]} {
        set phand($newkey) $phand($oldkey)
    }
    putlog "\[homerunsmash\] merged $oldkey into $newkey"
    # "unset -nocomplain arr(key)", NOT "array unset arr key": array unset
    # treats its argument as a GLOB PATTERN, and idkeys are built from IRC
    # nicks, which may legally contain [ ] \ { } | ^ ` (RFC 2812). Merging
    # a nick like "[bob]" as a pattern would match the character class
    # {b,o} -- wiping unrelated players "b" and "o" while leaving [bob]'s
    # own record in place to be merged (and duplicated) again.
    # catch{unset}, not "unset -nocomplain": -nocomplain needs Tcl 8.4+,
    # and if it were ever parsed as a variable name instead the command
    # would abort HERE -- after the stats were summed into newkey but
    # before oldkey was removed -- leaving a duplicate that re-merges and
    # re-doubles on every later command.
    foreach _arr {pstats pmoney ppoints pgear pskill plevel plevelxp ptierlvl pnick phost phosts phand} {
        catch { unset homerunsmash::${_arr}($oldkey) }
    }
}

# The ONLY automatic merge this script performs: seeing a real auth hand
# for a nick that already has an unauthenticated ("n:...") record proves
# it's genuinely the same person (identifying is the proof), so that
# record is folded in. This does NOT use host at all -- see the header's
# "WHY HOST IS NOT AUTO-TRUSTED" note for why that used to be here and was
# removed.
proc homerunsmash::migrate_to_hand {handkey lnick} {
    # NOTE the array index is unquoted on purpose. In Tcl a double quote is
    # only special at the START of a word, so writing pstats("n:$lnick")
    # here would test for an element whose name literally INCLUDES the
    # quote characters -- which never exists, silently making this whole
    # proc a no-op (it was exactly that bug for a while, stranding every
    # identifying player's unauthenticated progress).
    set oldkey "n:$lnick"
    if {[info exists homerunsmash::pstats($oldkey)] && $oldkey ne $handkey} {
        homerunsmash::merge_records $oldkey $handkey
        homerunsmash::mark_dirty
    }
}

# Strongest-identity-first resolution -- see the IDENTITY / HARDENING
# block in the header comment for the full rationale. $host is still
# recorded (via ensure_player/record_host, called by every command handler)
# for admin reference, but is deliberately NOT used to resolve identity.
proc homerunsmash::get_idkey {nick host hand} {
    set lnick [string tolower $nick]
    if {$hand ne "" && $hand ne "*"} {
        set idkey "h:[string tolower $hand]"
        homerunsmash::migrate_to_hand $idkey $lnick
        return $idkey
    }
    return "n:$lnick"
}

# Case-insensitive lookup of an idkey by the nick most recently seen for
# it -- used by !homerun stats/rank/gear <nick>. Returns "" if no exact
# (case-insensitive) match.
proc homerunsmash::find_idkey_by_nick {query} {
    foreach k [array names homerunsmash::pnick] {
        if {[string equal -nocase $homerunsmash::pnick($k) $query]} { return $k }
    }
    return ""
}

# ============================================================================
#  STATS
# ============================================================================

proc homerunsmash::statget {idkey field} {
    homerunsmash::ensure_player $idkey
    set order {ab h single double triple homerun outs points}
    set idx [lsearch -exact $order $field]
    return [lindex $homerunsmash::pstats($idkey) $idx]
}

proc homerunsmash::statadd {idkey field amt} {
    homerunsmash::ensure_player $idkey
    set order {ab h single double triple homerun outs points}
    set idx [lsearch -exact $order $field]
    if {$idx < 0} { return }
    if {![string is integer -strict $amt]} { return }
    set cur [lindex $homerunsmash::pstats($idkey) $idx]
    set homerunsmash::pstats($idkey) [lreplace $homerunsmash::pstats($idkey) $idx $idx [expr {$cur + $amt}]]
}

# The REAL, computed career average -- hits/at-bats. Deliberately separate
# from BA Skill (pskill) -- see the header comment's "CAREER AVG vs BA
# SKILL" section.
# Formats $num/$den in the usual baseball three-decimal style: ".312" when
# it's under 1, "1.000" / "2.571" when it isn't. A plain [format ".%03d"]
# is WRONG here -- %03d pads to three digits but never truncates, so any
# ratio of 1.000 or more printed straight through as ".%03d" comes out as
# ".1000" or ".2571", which reads like a (much smaller) sub-1 average. That
# matters most for SLG, which clears 1.000 as a matter of course: at 60%
# of contact being a homerun, a typical slugging line sits well above 2.
proc homerunsmash::rate_str {num den} {
    if {$den == 0} { return ".000" }
    set v [expr {round((double($num)/double($den))*1000)}]
    if {$v < 1000} { return [format ".%03d" $v] }
    return [format "%d.%03d" [expr {$v / 1000}] [expr {$v % 1000}]]
}

proc homerunsmash::career_avg {idkey} {
    return [homerunsmash::rate_str [homerunsmash::statget $idkey h] \
                                   [homerunsmash::statget $idkey ab]]
}

proc homerunsmash::career_slg {idkey} {
    set tb [expr {[homerunsmash::statget $idkey single] + 2*[homerunsmash::statget $idkey double] \
                + 3*[homerunsmash::statget $idkey triple] + 4*[homerunsmash::statget $idkey homerun]}]
    return [homerunsmash::rate_str $tb [homerunsmash::statget $idkey ab]]
}

proc homerunsmash::ba_skill_str {idkey} {
    if {![info exists homerunsmash::pskill($idkey)]} { return "0.000" }
    return [format "%.3f" $homerunsmash::pskill($idkey)]
}

# ============================================================================
#  GEAR
# ============================================================================

proc homerunsmash::gear_index {cat} {
    return [lsearch -exact $homerunsmash::gear_categories $cat]
}

# Convert any legacy/invalid stored tier to the supported rarity tier.
# This is monotonic: existing progress is never reduced below its rarity.
proc homerunsmash::normalize_gear_tier {val} {
    if {![string is integer -strict $val] || $val <= 0} { return 0 }
    if {$val <= 5}  { return 1 }
    if {$val <= 11} { return 6 }
    if {$val <= 19} { return 12 }
    if {$val <= 24} { return 20 }
    return 25
}

proc homerunsmash::gear_rarity_for_tier {tier} {
    set tier [homerunsmash::normalize_gear_tier $tier]
    set idx [lsearch -exact $homerunsmash::gear_allowed_tiers $tier]
    if {$idx < 0} { return "None" }
    return [lindex $homerunsmash::gear_rarity_names $idx]
}

proc homerunsmash::gear_next_tier {tier} {
    set tier [homerunsmash::normalize_gear_tier $tier]
    foreach allowed $homerunsmash::gear_allowed_tiers {
        if {$allowed > $tier} { return $allowed }
    }
    return 0
}

proc homerunsmash::gear_tier {idkey cat} {
    homerunsmash::ensure_player $idkey
    set i [homerunsmash::gear_index $cat]
    if {$i < 0} { return 0 }
    return [lindex $homerunsmash::pgear($idkey) $i]
}

proc homerunsmash::set_gear_tier {idkey cat val} {
    homerunsmash::ensure_player $idkey
    set i [homerunsmash::gear_index $cat]
    if {$i < 0} { return }
    set homerunsmash::pgear($idkey) [lreplace $homerunsmash::pgear($idkey) $i $i         [homerunsmash::normalize_gear_tier $val]]
}

# Cost to go from the current rarity to the next supported rarity, or ""
# when the player already owns Orange (tier 25).
proc homerunsmash::gear_next_cost {idkey cat} {
    set tier [homerunsmash::gear_tier $idkey $cat]
    set next [homerunsmash::gear_next_tier $tier]
    if {$next == 0} { return "" }
    return [dict get $homerunsmash::gear_tier_prices $next]
}

# Same cost, converted to spendable points at $points_per_dollar points
# per dollar (e.g. a $25 tier is 25 points) -- see the CONFIG comment.
proc homerunsmash::to_points_cost {dollar_cost} {
    if {$dollar_cost eq ""} { return "" }
    return [expr {$dollar_cost * $homerunsmash::points_per_dollar}]
}

# Sums every owned gear tier's contribution into the three knobs it can
# affect. Returns {missreduction catchreduction hrbonus}, all as
# (possibly fractional) percentage points.
proc homerunsmash::gear_modifiers {idkey} {
    variable gear_categories
    variable gear_effect_type
    variable gear_effect_per_tier
    set missred 0.0
    set catchred 0.0
    set hrbonus 0.0
    foreach cat $gear_categories {
        set tier [homerunsmash::gear_tier $idkey $cat]
        if {$tier <= 0} { continue }
        set amt [expr {$tier * $gear_effect_per_tier($cat)}]
        switch -- $gear_effect_type($cat) {
            miss  { set missred  [expr {$missred + $amt}] }
            catch { set catchred [expr {$catchred + $amt}] }
            hr    { set hrbonus  [expr {$hrbonus + $amt}] }
        }
    }
    return [list $missred $catchred $hrbonus]
}

# ============================================================================
#  CHARACTER LEVEL (endgame progression once gear alone fully caps
#  miss/catch/homerun -- see the CONFIG comment above level_xp_per_level)
# ============================================================================

# True once GEAR ALONE (no BA Skill needed) has pushed miss chance to 0%,
# catch/rob chance to 0%, and homerun odds on contact to 100%. This is a
# pure function of gear_modifiers vs. the base rates/weights, so it's cheap
# to check on every swing.
proc homerunsmash::progression_capped {idkey} {
    variable base_miss_chance
    variable catch_chance
    variable hit_weights
    array set w $hit_weights
    lassign [homerunsmash::gear_modifiers $idkey] missred catchred hrbonus
    set nonhr_total [expr {$w(single) + $w(double) + $w(triple)}]
    return [expr {$missred >= $base_miss_chance
               && $catchred >= $catch_chance
               && $hrbonus  >= $nonhr_total}]
}

# Extra points added to EVERY hit's point value once a level has been
# reached -- permanent, not conditional on staying capped (same as BA
# Skill). Truncated to a whole point, same as any other points_map value.
proc homerunsmash::level_points_bonus {idkey} {
    variable level_points_per_level
    if {![info exists homerunsmash::plevel($idkey)]} { return 0 }
    return [expr {int($homerunsmash::plevel($idkey) * $level_points_per_level)}]
}

# Extra cash added to $money_per_homerun on every homerun once a level has
# been reached -- permanent, same reasoning as level_points_bonus above.
proc homerunsmash::level_money_bonus {idkey} {
    variable level_money_per_level
    if {![info exists homerunsmash::plevel($idkey)]} { return 0 }
    return [expr {int($homerunsmash::plevel($idkey) * $level_money_per_level)}]
}

# Rolls plevelxp into as many whole levels as it covers (never leaves an
# overflow sitting around -- a merge that pools two players' banked XP
# needs this to be a loop, not a single check). Each level bumps BA Skill
# by level_ba_per_level, clamped at 1.0. Returns 1 if at least one level
# was gained, 0 otherwise, so callers can announce a level-up.
proc homerunsmash::apply_level_ups {idkey} {
    variable level_xp_per_level
    variable level_ba_per_level
    homerunsmash::ensure_player $idkey
    set leveled 0
    while {$homerunsmash::plevelxp($idkey) >= $level_xp_per_level} {
        incr homerunsmash::plevelxp($idkey) -$level_xp_per_level
        incr homerunsmash::plevel($idkey)
        set homerunsmash::pskill($idkey) [homerunsmash::clamp \
            [expr {$homerunsmash::pskill($idkey) + $level_ba_per_level}] 0.0 1.0]
        # Level-up bonus: +N points and +$N cash, where N is the new level
        # just reached (level 6 pays +6 points and +6 money, etc).
        incr homerunsmash::ppoints($idkey) $homerunsmash::plevel($idkey)
        incr homerunsmash::pmoney($idkey) $homerunsmash::plevel($idkey)
        set leveled 1
    }
    return $leveled
}

# Banks XP (redirected hit points, once progression_capped) and immediately
# resolves any resulting level-ups. Returns 1 if this call caused a level-up.
proc homerunsmash::add_level_xp {idkey amt} {
    homerunsmash::ensure_player $idkey
    incr homerunsmash::plevelxp($idkey) $amt
    return [homerunsmash::apply_level_ups $idkey]
}

proc homerunsmash::cmd_buy {nick host hand chan cat {currency "money"}} {
    set cat [string tolower $cat]
    set currency [string tolower $currency]
    if {$currency ne "points"} { set currency "money" }
    if {[lsearch -exact $homerunsmash::gear_categories $cat] < 0} {
        homerunsmash::reply $nick $chan $homerunsmash::action_output "No such gear \"$cat\". Choices: [join $homerunsmash::gear_categories {, }]."
        return
    }
    set idkey [homerunsmash::get_idkey $nick $host $hand]
    homerunsmash::ensure_player $idkey $nick $host $hand
    set dcost [homerunsmash::gear_next_cost $idkey $cat]
    if {$dcost eq ""} {
        homerunsmash::reply $nick $chan $homerunsmash::action_output "$nick's $cat is already at Orange (tier 25), the maximum gear rarity."
        return
    }
    if {$currency eq "points"} {
        set cost [homerunsmash::to_points_cost $dcost]
        if {$homerunsmash::ppoints($idkey) < $cost} {
            homerunsmash::reply $nick $chan $homerunsmash::action_output "$nick needs $cost points for the next $cat tier but only has $homerunsmash::ppoints($idkey)."
            return
        }
        incr homerunsmash::ppoints($idkey) -$cost
        set nexttier [homerunsmash::gear_next_tier [homerunsmash::gear_tier $idkey $cat]]
        homerunsmash::set_gear_tier $idkey $cat $nexttier
        set rarity [homerunsmash::gear_rarity_for_tier $nexttier]
        homerunsmash::reply $nick $chan $homerunsmash::action_output "$nick buys $rarity $cat (tier $nexttier) for $cost points! ($homerunsmash::ppoints($idkey) points left)"
    } else {
        set cost $dcost
        if {$homerunsmash::pmoney($idkey) < $cost} {
            homerunsmash::reply $nick $chan $homerunsmash::action_output "$nick needs \$$cost for the next $cat tier but only has \$$homerunsmash::pmoney($idkey)."
            return
        }
        incr homerunsmash::pmoney($idkey) -$cost
        set nexttier [homerunsmash::gear_next_tier [homerunsmash::gear_tier $idkey $cat]]
        homerunsmash::set_gear_tier $idkey $cat $nexttier
        set rarity [homerunsmash::gear_rarity_for_tier $nexttier]
        homerunsmash::reply $nick $chan $homerunsmash::action_output "$nick buys $rarity $cat (tier $nexttier) for \$$cost! (\$$homerunsmash::pmoney($idkey) left)"
    }
    homerunsmash::mark_dirty
}

# ============================================================================
#  BATTING-AVERAGE (BA) SKILL TRAINING
# ============================================================================

# Cost of buying the (step)'th hundredth of BA Skill, step 0..99 (step 0 =
# the very first .00 -> .01 purchase). See the CONFIG comment above for
# the reasoning and the total-to-max figure.
proc homerunsmash::ba_step_cost {step} {
    variable ba_base_cost
    variable ba_cost_slope
    return [expr {int(round($ba_base_cost * (1.0 + $step / $ba_cost_slope)))}]
}

proc homerunsmash::cmd_train {nick host hand chan n {currency "money"}} {
    variable train_max_per_call
    if {[string length $n] > 6} {
        set n 1
    } elseif {![string is integer -strict $n] || $n < 1} {
        set n 1
    }
    if {$n > $train_max_per_call} { set n $train_max_per_call }
    set currency [string tolower $currency]
    if {$currency ne "points"} { set currency "money" }
    set idkey [homerunsmash::get_idkey $nick $host $hand]
    homerunsmash::ensure_player $idkey $nick $host $hand

    set bought 0
    set spent 0
    while {$bought < $n} {
        set step [expr {round($homerunsmash::pskill($idkey) * 100)}]
        if {$step >= 100} { break }
        set dcost [homerunsmash::ba_step_cost $step]
        if {$currency eq "points"} {
            set cost [homerunsmash::to_points_cost $dcost]
            if {$homerunsmash::ppoints($idkey) < $cost} { break }
            incr homerunsmash::ppoints($idkey) -$cost
        } else {
            set cost $dcost
            if {$homerunsmash::pmoney($idkey) < $cost} { break }
            incr homerunsmash::pmoney($idkey) -$cost
        }
        set homerunsmash::pskill($idkey) [expr {($step + 1) / 100.0}]
        incr spent $cost
        incr bought
    }

    if {$bought == 0} {
        if {$homerunsmash::pskill($idkey) >= 1.0} {
            homerunsmash::reply $nick $chan $homerunsmash::action_output "$nick's BA Skill is already maxed at 1.000 -- every ball in play is a homerun."
        } elseif {$currency eq "points"} {
            set need [homerunsmash::to_points_cost [homerunsmash::ba_step_cost [expr {round($homerunsmash::pskill($idkey)*100)}]]]
            homerunsmash::reply $nick $chan $homerunsmash::action_output "$nick can't afford the next hundredth of BA Skill ($need points needed, has $homerunsmash::ppoints($idkey))."
        } else {
            set need [homerunsmash::ba_step_cost [expr {round($homerunsmash::pskill($idkey)*100)}]]
            homerunsmash::reply $nick $chan $homerunsmash::action_output "$nick can't afford the next hundredth of BA Skill (\$$need needed, has \$$homerunsmash::pmoney($idkey))."
        }
        return
    }
    if {$currency eq "points"} {
        homerunsmash::reply $nick $chan $homerunsmash::action_output "$nick trains BA Skill up [format %.2f [expr {$bought/100.0}]] to [homerunsmash::ba_skill_str $idkey] for $spent points! ($homerunsmash::ppoints($idkey) points left)"
    } else {
        homerunsmash::reply $nick $chan $homerunsmash::action_output "$nick trains BA Skill up [format %.2f [expr {$bought/100.0}]] to [homerunsmash::ba_skill_str $idkey] for \$$spent! (\$$homerunsmash::pmoney($idkey) left)"
    }
    if {$homerunsmash::pskill($idkey) >= 1.0} {
        homerunsmash::reply $nick $chan $homerunsmash::action_output "\002$nick's BA Skill has hit 1.000 -- every ball $nick puts in play from now on is a HOME RUN.\002"
    }
    homerunsmash::mark_dirty
}

# ============================================================================
#  PITCH ENGINE
# ============================================================================

proc homerunsmash::throw_pitch {chan} {
    set ck [homerunsmash::chankey $chan]
    if {[info exists homerunsmash::active($ck)] && $homerunsmash::active($ck)} { return }
    # Don't announce into a channel the bot isn't actually sitting in --
    # check_for_pitch walks [channels], which lists configured channels
    # whether or not the bot is currently joined to them, so without this a
    # netsplit or a keyed/banned channel produced PRIVMSGs into the void
    # that still flipped active() on and blocked the real channel's cycle.
    if {![validchan $chan] || ![botonchan $chan]} { return }
    set homerunsmash::active($ck) 1
    set msg [lindex {
        "\002PITCH!\002 A fastball comes down the middle -- !swing for it!"
        "\002PITCH!\002 Here it comes, letter high -- !swing!"
        "\002PITCH!\002 Curveball on the way -- !swing if you dare!"
        "\002PITCH!\002 A juicy meatball floats in -- !swing!"
    } [homerunsmash::rrange 0 3]]
    homerunsmash::say "PRIVMSG" $chan $msg
    # The timer carries the channel in its ORIGINAL casing so the foul-ball
    # announcement goes out looking the way the channel is actually named;
    # pitch_expire re-derives the lowercase state key itself.
    if {[catch {set homerunsmash::timer($ck) [utimer $homerunsmash::pitch_timeout_secs [list homerunsmash::pitch_expire $chan]]} err]} {
        # A failed timer must not leave the channel permanently wedged.
        unset -nocomplain homerunsmash::active($ck)
        putlog "homerunsmash.tcl: ERROR scheduling pitch expiry on $chan: $err"
    }
}

proc homerunsmash::end_pitch {chan} {
    set ck [homerunsmash::chankey $chan]
    if {[info exists homerunsmash::timer($ck)]} {
        catch { killutimer $homerunsmash::timer($ck) }
        unset -nocomplain homerunsmash::timer($ck)
    }
    # Do not leave one permanent array element for every channel that ever
    # had a pitch. Absence means "not active" everywhere else in the script.
    unset -nocomplain homerunsmash::active($ck)
}

proc homerunsmash::pitch_expire {chan} {
    set ck [homerunsmash::chankey $chan]
    if {![info exists homerunsmash::active($ck)] || !$homerunsmash::active($ck)} { return }
    catch { unset homerunsmash::timer($ck) }
    unset -nocomplain homerunsmash::active($ck)
    if {![validchan $chan] || ![botonchan $chan]} { return }
    set msg [lindex {
        {Nobody swung -- that pitch fouled off out of the ballpark and it's gone.}
        {No takers. The ball drifts foul, clears the fence, and is lost in the parking lot.}
        {Not a single swing -- that one hooks foul and sails clean out of the park.}
        {The pitch goes unanswered and slices foul, out of play, deep into the stands.}
        {Nobody stepped up -- foul ball, way out of the ballpark. Gone.}
        {No swings on that one. It curves foul and disappears over the wall.}
        {That pitch sat there untouched, drifted foul, and left the yard entirely.}
    } [homerunsmash::rrange 0 6]]
    homerunsmash::say "PRIVMSG" $chan "\002FOUL BALL!\002 $msg"
}

# Once a minute: with no pitch currently live on a channel, there's a
# pitches_per_day/1440 chance this minute is the one. Same shape as Duck
# Hunt's per-minute "check the bushes" scheduling.
proc homerunsmash::check_for_pitch {args} {
    variable pitches_per_day
    foreach chan [channels] {
        if {![homerunsmash::channel_ok $chan]} { continue }
        set ck [homerunsmash::chankey $chan]
        if {[info exists homerunsmash::active($ck)] && $homerunsmash::active($ck)} { continue }
        if {[homerunsmash::rrange 1 1440] <= $pitches_per_day} {
            homerunsmash::throw_pitch $chan
        }
    }
}

# Reconcile the in-memory pitch state with the timers that actually exist,
# and drop state for channels this bot no longer has.
#
# active()/timer() are runtime-only and live in the namespace, which SURVIVES
# a re-source -- but utimers do not survive a .restart. That combination left
# a channel permanently wedged: active(#chan) stayed 1 with no expiry timer
# left to clear it, so throw_pitch early-returned, check_for_pitch skipped the
# channel, and nothing on any code path could ever reset it. That channel got
# no further pitches for the life of the process, and the only visible symptom
# was the game quietly stopping.
#
# Run at load: any channel still flagged live keeps its pitch if the expiry
# timer really is still pending (a plain .rehash, where nothing was lost), and
# is reset otherwise. Orphaned expiry timers for channels that are NOT flagged
# live are killed, so a stale timer can't fire a foul-ball line into a channel
# with no pitch in it.
proc homerunsmash::resync_pitch_state {} {
    variable active
    variable timer
    array set live {}
    foreach u [utimers] {
        set cmd [lindex $u 1]
        # [utimers] lists EVERY script's pending timers, and another script's
        # command text is not guaranteed to be a well-formed Tcl list -- so
        # catch the llength rather than let an unrelated timer's quoting
        # abort this sweep and leave the pitch state unreconciled.
        if {[catch {llength $cmd} _n] || $_n != 2} { continue }
        if {[lindex $cmd 0] eq "homerunsmash::pitch_expire"} {
            set live([homerunsmash::chankey [lindex $cmd 1]]) [lindex $u 2]
        }
    }
    set healed 0
    foreach ck [array names active] {
        if {!$active($ck)} {
            catch { unset timer($ck) }
            unset -nocomplain active($ck)
            continue
        }
        if {[info exists live($ck)]} {
            # Still a real pending expiry -- re-sync the id in case this is a
            # reload and the stored one is from before.
            set timer($ck) $live($ck)
        } else {
            set active($ck) 0
            catch { unset timer($ck) }
            unset -nocomplain active($ck)
            incr healed
        }
    }
    foreach ck [array names live] {
        if {![info exists active($ck)] || !$active($ck)} {
            catch { killutimer $live($ck) }
        }
    }
    if {$healed} {
        putlog "homerunsmash.tcl: cleared $healed stale live-pitch flag(s) whose expiry timer did not survive the reload"
    }
}

proc homerunsmash::hit_label {type} {
    switch -- $type {
        single  { return [lindex {"a clean single up the middle" "a sharp single into right" "a bloop single that just drops in"} [homerunsmash::rrange 0 2]] }
        double  { return [lindex {"a stand-up double into the gap" "a double that rattles off the wall" "a screaming double down the line"} [homerunsmash::rrange 0 2]] }
        triple  { return [lindex {"a legit triple into the corner" "a triple that barely stays fair" "a ripping triple to deep center"} [homerunsmash::rrange 0 2]] }
        homerun { return [lindex {"a moon-shot \002HOME RUN\002" "an absolute \002BOMB\002, gone" "a no-doubt \002HOME RUN\002 over everything"} [homerunsmash::rrange 0 2]] }
        default { return "a hit" }
    }
}

# Weighted hit-type pick. Applies, in order: gear's flat homerun bonus
# (shifted proportionally out of single+double+triple together, floored
# at $nonhr_floor -- see gear_modifiers), then BA Skill's linear pull of
# the WHOLE distribution toward all-homerun (see the CONFIG comment on
# ba_base_cost for what BA Skill is). A continuous (float) roll is used
# since weights can be fractional once either adjustment is applied.
proc homerunsmash::pick_hit_type {idkey} {
    variable hit_weights
    variable nonhr_floor
    array set w $hit_weights

    # Gear's flat hr bonus shifts weight OUT OF single+double+triple
    # TOGETHER, proportionally to each one's current share of that total,
    # and INTO homerun -- clamped so the combined non-homerun pool never
    # drops below $nonhr_floor. With the floor at 0, a big enough hrbonus
    # (>= single+double+triple, i.e. >= 40 from the base weights) zeroes
    # single/double/triple out entirely and makes every ball in play a
    # homerun by gear alone -- see progression_capped.
    # Only the homerun knob is read here; the miss/catch reductions belong
    # to miss_chance_for/catch_chance_for. This used to pull all six values
    # out and compute combined missred/catchred locals that nothing in this
    # proc ever looked at.
    set hrbonus [expr {[lindex [homerunsmash::gear_modifiers $idkey] 2]
                     + [lindex [homerunsmash::tier_modifiers $idkey] 2]}]
    set nonhr_total [expr {$w(single) + $w(double) + $w(triple)}]
    set maxshift [expr {$nonhr_total - $nonhr_floor}]
    if {$maxshift < 0} { set maxshift 0 }
    set shift $hrbonus
    if {$shift > $maxshift} { set shift $maxshift }
    if {$nonhr_total > 0 && $shift > 0} {
        foreach t {single double triple} {
            # double($w($t)), not $w($t)/$nonhr_total: with two plain
            # Tcl ints, "/" is integer division (15/40 truncates to 0),
            # which would silently shift nothing out of single/double/
            # triple until hrbonus got huge. Force floating point.
            set w($t) [expr {$w($t) - $shift * (double($w($t)) / $nonhr_total)}]
        }
    }
    set w(homerun) [expr {$w(homerun) + $shift}]

    if {![info exists homerunsmash::pskill($idkey)]} { set homerunsmash::pskill($idkey) 0.0 }
    set skill $homerunsmash::pskill($idkey)
    if {$skill > 0} {
        foreach t {single double triple} {
            set w($t) [expr {$w($t) * (1.0 - $skill)}]
        }
        set w(homerun) [expr {$w(homerun) * (1.0 - $skill) + $skill * 100.0}]
    }

    set roll [expr {rand() * 100.0}]
    set acc 0.0
    foreach type {single double triple homerun} {
        # Skip zero-weight outcomes and compare with < rather than <=:
        # at BA Skill 1.000 the single/double/triple weights are exactly
        # 0.0, so acc is still 0.0 when single is tested, and rand() CAN
        # return exactly 0.0 -- "0.0 <= 0.0" would hand a maxed-skill
        # player a single, contradicting the 1.000 = "every ball in play
        # is a HOME RUN" guarantee the bot announces when they hit it.
        if {$w($type) <= 0} { continue }
        set acc [expr {$acc + $w($type)}]
        if {$roll < $acc} { return $type }
    }
    return "homerun"
}

proc homerunsmash::miss_chance_for {idkey} {
    variable base_miss_chance
    variable miss_floor
    # Index 0 is the miss reduction; the other two are read by
    # catch_chance_for and pick_hit_type respectively. This used to lassign
    # all six and use two.
    set final [expr {$base_miss_chance
                   - [lindex [homerunsmash::gear_modifiers $idkey] 0]
                   - [lindex [homerunsmash::tier_modifiers $idkey] 0]}]
    return [homerunsmash::clamp $final $miss_floor 100]
}

proc homerunsmash::catch_chance_for {idkey} {
    variable catch_chance
    variable catch_floor
    set final [expr {$catch_chance
                   - [lindex [homerunsmash::gear_modifiers $idkey] 1]
                   - [lindex [homerunsmash::tier_modifiers $idkey] 1]}]
    return [homerunsmash::clamp $final $catch_floor 100]
}

proc homerunsmash::cmd_swing {nick host hand chan} {
    if {![homerunsmash::channel_ok $chan]} { return }
    set ck [homerunsmash::chankey $chan]
    if {![info exists homerunsmash::active($ck)] || !$homerunsmash::active($ck)} {
        # No live pitch -- let them know there's nothing to swing at, but
        # rate-limited so it can't be used to spam the channel.
        # Keyed on the CHANNEL only, deliberately not on the caller. This
        # is the one reply that goes to the channel without a live pitch,
        # so a per-nick key made it a flood amplifier: unidentified players
        # key on their nick, and /nick a1 !swing /nick a2 !swing ... resets
        # the cooldown every time, letting one attacker drive the bot into
        # a self-inflicted flood kick. Nobody needs a personal copy of
        # "there's no pitch" anyway.
        if {[homerunsmash::cooldown_ok "noswing:$ck" \
                                       $homerunsmash::noswing_cooldown_secs]} {
            set msg [lindex {
                {What are you swinging at? There's no pitch on the way.}
                {There's nothing there -- no pitch has been thrown yet.}
                {Swing at what? The mound's empty right now.}
                {Easy there -- no pitch is live. Wait for one.}
                {There's no ball in the air. Nothing to hit.}
                {You're early -- no pitch has been thrown.}
            } [homerunsmash::rrange 0 5]]
            homerunsmash::say "PRIVMSG" $chan "$nick: $msg"
        }
        return
    }
    set idkey [homerunsmash::get_idkey $nick $host $hand]
    homerunsmash::ensure_player $idkey $nick $host $hand
    if {![homerunsmash::cooldown_ok "swing:$idkey" $homerunsmash::swing_cooldown_secs]} { return }

    # One swing decides the whole pitch -- it ends here for everybody
    # regardless of what happens next.
    homerunsmash::end_pitch $chan
    homerunsmash::statadd $idkey ab 1

    # A CONTINUOUS roll, not [rrange 1 100] -- gear reductions are
    # fractional (hat is 0.25/tier, glove/cleats/clothes/socks 0.50,
    # bat/glasses 0.75), and an integer 1..100 roll compared with <= makes
    # the effective chance floor() of the real one. That silently threw
    # away every fractional part: with catch_chance 5 and hat at 0.25/tier,
    # hat tiers 1 THROUGH 4 all landed on the same 4% -- three paid tiers
    # ($525, or 525 points) buying literally no change. pick_hit_type
    # already rolls continuously for exactly this reason.
    set mchance [homerunsmash::miss_chance_for $idkey]
    set roll [expr {rand() * 100.0}]
    if {$roll < $mchance} {
        # A miss is just an out -- it counts toward AB (with no hit) and
        # toward outs, exactly like a robbed catch does, so it's what pulls
        # Career AVG (H/AB) down. It doesn't get its own separate stat.
        homerunsmash::statadd $idkey outs 1
        homerunsmash::say "PRIVMSG" $chan "$nick swings and \002MISSES\002 -- \002STRIKEOUT\002! That's the pitch -- wait for the next one."
        homerunsmash::mark_dirty
        return
    }

    set type [homerunsmash::pick_hit_type $idkey]
    set cchance [homerunsmash::catch_chance_for $idkey]
    set roll2 [expr {rand() * 100.0}]
    if {$roll2 < $cchance} {
        homerunsmash::statadd $idkey outs 1
        if {$type eq "homerun"} {
            homerunsmash::say "PRIVMSG" $chan "$nick crushes what looked like a sure homerun... but it's \002ROBBED\002 at the wall!"
        } else {
            homerunsmash::say "PRIVMSG" $chan "$nick makes contact but it's \002CAUGHT\002 for an out."
        }
        homerunsmash::mark_dirty
        return
    }

    array set pm $homerunsmash::points_map
    # level_points_bonus is a permanent per-hit bonus once a character
    # level's been earned (see the CONFIG comment on level_points_per_level)
    # -- it applies to every hit, not just while progression_capped.
    set pts [expr {$pm($type) + [homerunsmash::level_points_bonus $idkey]}]
    homerunsmash::statadd $idkey h 1
    homerunsmash::statadd $idkey $type 1
    # Career points are ALWAYS credited here, capped or not -- rank/career
    # total is never redirected, only the spendable side is.
    homerunsmash::statadd $idkey points $pts
    # Career-tier BA bonus check -- entirely independent of the
    # gear-capped character-level system below. Fires on every hit since
    # career points (which drive tier) just changed; harmless/no-op on
    # hits that don't cross a new tier threshold.
    set tiergain [homerunsmash::apply_tier_ba_bonus $idkey]
    set capped [homerunsmash::progression_capped $idkey]
    set leveled 0
    if {$capped} {
        # Gear alone has already zeroed miss/catch and maxed homerun odds
        # -- from here, a hit's point value becomes character-level XP
        # instead of spendable points (see progression_capped/add_level_xp).
        set leveled [homerunsmash::add_level_xp $idkey $pts]
    } else {
        incr homerunsmash::ppoints($idkey) $pts
    }
    set moneymsg ""
    if {$type eq "homerun"} {
        # level_money_bonus is a permanent per-homerun bonus once a
        # character level's been earned -- stacks on top of the base rate.
        set hrcash [expr {$homerunsmash::money_per_homerun + [homerunsmash::level_money_bonus $idkey]}]
        incr homerunsmash::pmoney($idkey) $hrcash
        set moneymsg " +\$$hrcash"
    }
    set label [homerunsmash::hit_label $type]
    set msg "$nick connects for $label! (+$pts pt[expr {$pts == 1 ? {} : {s}}]${moneymsg} -- career: [homerunsmash::statget $idkey points] pts, \$$homerunsmash::pmoney($idkey))"
    if {$capped} {
        append msg " \[LVL $homerunsmash::plevel($idkey), XP $homerunsmash::plevelxp($idkey)/$homerunsmash::level_xp_per_level\]"
    }
    if {$leveled} {
        append msg " \002LEVEL UP!\002 $nick is now level $homerunsmash::plevel($idkey) (BA Skill [homerunsmash::ba_skill_str $idkey])"
    }
    if {$tiergain > 0} {
        append msg " \002RANK UP!\002 $nick is now a [homerunsmash::tier_name [homerunsmash::statget $idkey points]] -- BA Skill +[format %.2f [expr {$tiergain * $homerunsmash::tier_ba_per_tier}]] (now [homerunsmash::ba_skill_str $idkey])"
    }
    homerunsmash::say "PRIVMSG" $chan $msg
    homerunsmash::mark_dirty
}

# ============================================================================
#  RANK / LEADERBOARD
# ============================================================================

# Highest tier index (0=Rookie ... 10=Legendary) $pts already qualifies
# for -- tier_thresholds is ascending, so this is just "how many
# thresholds does $pts clear". Shared by tier_name and the tier BA bonus
# below, so the two can never drift out of sync with each other.
proc homerunsmash::tier_index {pts} {
    variable tier_thresholds
    set idx 0
    for {set i 0} {$i < [llength $tier_thresholds]} {incr i} {
        if {$pts >= [lindex $tier_thresholds $i]} { set idx $i }
    }
    return $idx
}

proc homerunsmash::tier_name {pts} {
    variable tier_names
    return [lindex $tier_names [homerunsmash::tier_index $pts]]
}

# One-time, permanent BA Skill bump for reaching a new career tier -- see
# the CONFIG comment on tier_ba_per_tier for the full rationale. Purely a
# function of career points (never gear, never plevel), and idempotent:
# safe to call as often as you like, it only ever pays out the DIFFERENCE
# between the tier a player's career points now qualify for and the
# highest tier already credited (ptierlvl), so it can't double-pay even if
# called twice for the same points total. Returns how many NEW tiers were
# just credited (0 if none), so a caller can decide whether to announce a
# rank-up.
proc homerunsmash::apply_tier_ba_bonus {idkey} {
    variable tier_ba_per_tier
    variable tier_points_per_tier
    variable tier_money_per_tier
    homerunsmash::ensure_player $idkey
    set pts [homerunsmash::statget $idkey points]
    set target [homerunsmash::tier_index $pts]
    if {$target <= $homerunsmash::ptierlvl($idkey)} { return 0 }
    set gained [expr {$target - $homerunsmash::ptierlvl($idkey)}]
    set homerunsmash::ptierlvl($idkey) $target
    set homerunsmash::pskill($idkey) [homerunsmash::clamp \
        [expr {$homerunsmash::pskill($idkey) + $gained * $tier_ba_per_tier}] 0.0 1.0]
    # Small permanent swing-stat bumps (miss/catch/hr, see tier_modifiers)
    # ride along automatically since they're derived from ptierlvl -- no
    # separate array to update here. Just the flat points/cash payout.
    # (The second ensure_player call that used to sit here was dead: the one
    # at the top of this proc has already run and nothing since can have
    # removed the record.)
    incr homerunsmash::ppoints($idkey) [expr {$gained * $tier_points_per_tier}]
    incr homerunsmash::pmoney($idkey)  [expr {$gained * $tier_money_per_tier}]
    return $gained
}

# Small permanent swing-stat bonus derived purely from how many career
# tiers a player has been credited with (ptierlvl) -- same shape as
# gear_modifiers (missreduction/catchreduction/hrbonus) but scaled by
# tier_miss_per_tier/tier_catch_per_tier/tier_hr_per_tier, which are
# deliberately small (see the CONFIG comment on tier_ba_per_tier). Stacks
# additively with gear_modifiers wherever both are used.
proc homerunsmash::tier_modifiers {idkey} {
    variable tier_miss_per_tier
    variable tier_catch_per_tier
    variable tier_hr_per_tier
    set tidx [expr {[info exists homerunsmash::ptierlvl($idkey)] ? $homerunsmash::ptierlvl($idkey) : -1}]
    set ntiers [expr {$tidx + 1}]
    if {$ntiers < 0} { set ntiers 0 }
    return [list [expr {$ntiers * $tier_miss_per_tier}] \
                 [expr {$ntiers * $tier_catch_per_tier}] \
                 [expr {$ntiers * $tier_hr_per_tier}]]
}

# Sorted best-first: {idkey points} pairs.
proc homerunsmash::leaderboard {} {
    set rows {}
    foreach idkey [array names homerunsmash::pstats] {
        lappend rows [list $idkey [homerunsmash::statget $idkey points]]
    }
    return [lsort -integer -decreasing -index 1 $rows]
}

# Same shape as leaderboard {} above, sorted by career homerun count.
proc homerunsmash::leaderboard_hr {} {
    set rows {}
    foreach idkey [array names homerunsmash::pstats] {
        lappend rows [list $idkey [homerunsmash::statget $idkey homerun]]
    }
    return [lsort -integer -decreasing -index 1 $rows]
}

# Sorted by career AVG (H/AB) as a real number -- NOT by career_avg's
# ".xxx" string, which sorts wrong (".999" comes before ".2"
# alphabetically). Only players with at least $avg_rank_min_ab at-bats
# qualify, same idea as a real batting-title minimum.
proc homerunsmash::leaderboard_avg {} {
    variable avg_rank_min_ab
    set rows {}
    foreach idkey [array names homerunsmash::pstats] {
        set ab [homerunsmash::statget $idkey ab]
        if {$ab < $avg_rank_min_ab} { continue }
        set avg [expr {double([homerunsmash::statget $idkey h]) / $ab}]
        lappend rows [list $idkey $avg]
    }
    return [lsort -real -decreasing -index 1 $rows]
}

proc homerunsmash::cmd_top {chan nick mode n} {
    if {![string is integer -strict $n] || $n < 1} { set n 5 }
    if {$n > 15} { set n 15 }
    switch -- $mode {
        hr      { set rows [homerunsmash::leaderboard_hr];  set label "HR" }
        avg     { set rows [homerunsmash::leaderboard_avg]; set label "AVG" }
        default { set rows [homerunsmash::leaderboard];     set label "pts" }
    }
    if {[llength $rows] == 0} {
        set msg "Nobody's swung yet."
        if {$mode eq "avg"} { set msg "Nobody qualifies yet (need $homerunsmash::avg_rank_min_ab+ at-bats)." }
        homerunsmash::reply $nick $chan $homerunsmash::info_output $msg
        return
    }
    set out {}
    set i 0
    foreach r $rows {
        incr i
        if {$i > $n} { break }
        lassign $r idkey val
        set nm [if {[info exists homerunsmash::pnick($idkey)]} {set homerunsmash::pnick($idkey)} {set idkey}]
        switch -- $mode {
            hr      { lappend out "$i. $nm -- $val HR ([homerunsmash::statget $idkey points] pts, [homerunsmash::career_avg $idkey])" }
            avg     { lappend out "$i. $nm -- [homerunsmash::career_avg $idkey] ([homerunsmash::statget $idkey ab] AB, [homerunsmash::statget $idkey homerun] HR)" }
            default { lappend out "$i. $nm -- $val pts ([homerunsmash::career_avg $idkey]/[homerunsmash::career_slg $idkey], [homerunsmash::statget $idkey homerun] HR)" }
        }
    }
    homerunsmash::reply $nick $chan $homerunsmash::info_output "Top [llength $out] by $label: [join $out {  |  }]"
}

proc homerunsmash::cmd_rank {chan nick query} {
    set target [if {$query eq ""} {set nick} {set query}]
    set idkey [homerunsmash::find_idkey_by_nick $target]
    if {$idkey eq ""} { homerunsmash::reply $nick $chan $homerunsmash::info_output "No stats for \"$target\" yet."; return }
    set pts [homerunsmash::statget $idkey points]
    set rows [homerunsmash::leaderboard]
    set pos 0
    set i 0
    foreach r $rows {
        incr i
        if {[lindex $r 0] eq $idkey} { set pos $i; break }
    }
    homerunsmash::reply $nick $chan $homerunsmash::info_output "$target -- [homerunsmash::tier_name $pts] ($pts pts), rank #$pos of [llength $rows]."
}

# ============================================================================
#  STATS / GEAR / SHOP DISPLAY
# ============================================================================

proc homerunsmash::cmd_stats {chan nick query} {
    set target [if {$query eq ""} {set nick} {set query}]
    set idkey [homerunsmash::find_idkey_by_nick $target]
    if {$idkey eq ""} { homerunsmash::reply $nick $chan $homerunsmash::info_output "No stats for \"$target\" yet -- !swing at a pitch to get started."; return }
    set pts [homerunsmash::statget $idkey points]
    homerunsmash::reply $nick $chan $homerunsmash::info_output "--- $target ([homerunsmash::tier_name $pts]) ---"
    homerunsmash::reply $nick $chan $homerunsmash::info_output "AB:[homerunsmash::statget $idkey ab] H:[homerunsmash::statget $idkey h] 1B:[homerunsmash::statget $idkey single] 2B:[homerunsmash::statget $idkey double] 3B:[homerunsmash::statget $idkey triple] HR:[homerunsmash::statget $idkey homerun] Outs:[homerunsmash::statget $idkey outs]"
    homerunsmash::reply $nick $chan $homerunsmash::info_output "Career AVG:[homerunsmash::career_avg $idkey] SLG:[homerunsmash::career_slg $idkey] | BA Skill: [homerunsmash::ba_skill_str $idkey] | Points:$pts | Spendable Pts:$homerunsmash::ppoints($idkey) | Money:\$$homerunsmash::pmoney($idkey)"
    set tidx [expr {[info exists homerunsmash::ptierlvl($idkey)] ? $homerunsmash::ptierlvl($idkey) : -1}]
    set nexttiers [expr {[llength $homerunsmash::tier_thresholds] - 1 - $tidx}]
    if {$nexttiers > 0} {
        set nextname [homerunsmash::tier_name [lindex $homerunsmash::tier_thresholds [expr {$tidx + 1}]]]
        homerunsmash::reply $nick $chan $homerunsmash::info_output "Tier BA bonus: [expr {$tidx + 1}]/[llength $homerunsmash::tier_thresholds] tiers credited -- next at $nextname ([lindex $homerunsmash::tier_thresholds [expr {$tidx + 1}]] pts) for +[format %.2f $homerunsmash::tier_ba_per_tier] BA Skill"
    } else {
        homerunsmash::reply $nick $chan $homerunsmash::info_output "Tier BA bonus: maxed -- every career tier credited"
    }
    set lvl [expr {[info exists homerunsmash::plevel($idkey)] ? $homerunsmash::plevel($idkey) : 0}]
    if {$lvl > 0 || [homerunsmash::progression_capped $idkey]} {
        set xp [expr {[info exists homerunsmash::plevelxp($idkey)] ? $homerunsmash::plevelxp($idkey) : 0}]
        set capnote [expr {[homerunsmash::progression_capped $idkey] ? "gear fully maxed -- banking XP" : "not fully maxed yet -- points still go to spendable"}]
        homerunsmash::reply $nick $chan $homerunsmash::info_output "Level:$lvl XP:$xp/$homerunsmash::level_xp_per_level ($capnote)"
    }
}

proc homerunsmash::cmd_gear {chan nick query} {
    set target [if {$query eq ""} {set nick} {set query}]
    set idkey [homerunsmash::find_idkey_by_nick $target]
    if {$idkey eq ""} { homerunsmash::reply $nick $chan $homerunsmash::info_output "No stats for \"$target\" yet."; return }
    set out {}
    foreach cat $homerunsmash::gear_categories {
        set gt [homerunsmash::gear_tier $idkey $cat]
        lappend out "$cat:[homerunsmash::gear_rarity_for_tier $gt](T$gt)"
    }
    homerunsmash::reply $nick $chan $homerunsmash::info_output "$target's gear -- [join $out {  }]"
}

# Fixed: an earlier version resolved identity from nick alone here,
# ignoring the caller's real host/hand -- so an authenticated player's
# !homerun shop could show a DIFFERENT record than the one their buy/
# train/swing commands actually use. Now takes the same (nick host hand)
# triple every other command does and resolves identity the same way.
proc homerunsmash::cmd_shop {nick host hand chan} {
    set idkey [homerunsmash::get_idkey $nick $host $hand]
    homerunsmash::ensure_player $idkey $nick $host $hand
    homerunsmash::reply $nick $chan $homerunsmash::info_output "--- Gear shop (you have \$$homerunsmash::pmoney($idkey) and $homerunsmash::ppoints($idkey) points) ---"
    # Full price ladder for every gear category, PLUS what this player
    # currently owns in it and what the next rung costs them. The ladder
    # alone is what this used to print, which did not match what both help
    # topics promised ("your gear tiers, next-tier costs") and made the shop
    # useless for the one question players actually ask it: what do I own
    # and what does the next one cost.
    foreach cat $homerunsmash::gear_categories {
        set rungs {}
        foreach tier $homerunsmash::gear_allowed_tiers {
            set rarity [homerunsmash::gear_rarity_for_tier $tier]
            set cost [dict get $homerunsmash::gear_tier_prices $tier]
            lappend rungs "$rarity \$$cost or [homerunsmash::to_points_cost $cost]pts"
        }
        set owned [homerunsmash::gear_tier $idkey $cat]
        if {$owned > 0} {
            set have "have [homerunsmash::gear_rarity_for_tier $owned] (T$owned)"
        } else {
            set have "none owned"
        }
        set nextcost [homerunsmash::gear_next_cost $idkey $cat]
        if {$nextcost eq ""} {
            set nextbit "MAXED"
        } else {
            set nextrarity [homerunsmash::gear_rarity_for_tier \
                                [homerunsmash::gear_next_tier $owned]]
            set nextbit "next $nextrarity \$$nextcost or [homerunsmash::to_points_cost $nextcost]pts"
        }
        homerunsmash::reply $nick $chan $homerunsmash::info_output "$cat \[$have -- $nextbit\]: [join $rungs {, }]"
    }
    if {[info exists homerunsmash::pskill($idkey)] && $homerunsmash::pskill($idkey) >= 1.0} {
        homerunsmash::reply $nick $chan $homerunsmash::info_output "BA Skill: 1.000 (MAXED -- every ball in play is a homerun)"
    } else {
        set step [expr {[info exists homerunsmash::pskill($idkey)] ? round($homerunsmash::pskill($idkey)*100) : 0}]
        set bacost [homerunsmash::ba_step_cost $step]
        homerunsmash::reply $nick $chan $homerunsmash::info_output "BA Skill: [homerunsmash::ba_skill_str $idkey] -> next .01 for \$$bacost or [homerunsmash::to_points_cost $bacost]pts (!homerun train \[n\] \[money|points\])"
    }
    homerunsmash::reply $nick $chan $homerunsmash::info_output "Buy with: !homerun buy <gear> \[money|points\]. Points are interchangeable with cash at $homerunsmash::points_per_dollar per dollar. Spending your points balance never touches your career points or your rank."
}

# ============================================================================
#  ADMIN
# ============================================================================

proc homerunsmash::cmd_pitch {nick host hand chan} {
    if {![homerunsmash::isadmin $hand $chan]} {
        homerunsmash::reply $nick $chan $homerunsmash::admin_output "Only a channel op or bot master can force a pitch."
        return
    }
    # throw_pitch quietly does nothing when a pitch is already live, so say
    # so rather than leaving the caller unable to tell that from a failed
    # bind, an eaten cooldown, or a permissions problem -- every other
    # admin path answers on failure.
    set ck [homerunsmash::chankey $chan]
    if {[info exists homerunsmash::active($ck)] && $homerunsmash::active($ck)} {
        homerunsmash::reply $nick $chan $homerunsmash::admin_output "There's already a live pitch on $chan waiting for a swing."
        return
    }
    if {![validchan $chan] || ![botonchan $chan]} {
        homerunsmash::reply $nick $chan $homerunsmash::admin_output "I'm not on $chan right now, so there's nowhere to throw a pitch."
        return
    }
    homerunsmash::throw_pitch $chan
}

proc homerunsmash::cmd_give {nick host hand chan target amount {currency "money"}} {
    if {![homerunsmash::isadmin $hand $chan]} {
        homerunsmash::reply $nick $chan $homerunsmash::admin_output "Only a channel op or bot master can adjust cash or points."
        return
    }
    # Tcl integers are arbitrary precision. Do not let a hostile/accidental
    # multi-megabyte decimal amount force a huge bignum allocation even though
    # this command is admin-only; normal game values need nowhere near this.
    if {[string length $amount] > 18 || ![string is wideinteger -strict $amount]} {
        homerunsmash::reply $nick $chan $homerunsmash::admin_output "Amount must be an integer of at most 18 digits."
        return
    }
    set currency [string tolower $currency]
    if {$currency ne "points"} { set currency "money" }
    set idkey [homerunsmash::find_idkey_by_nick $target]
    if {$idkey eq ""} {
        homerunsmash::reply $nick $chan $homerunsmash::admin_output "No stats for \"$target\" yet."
        return
    }
    # cmd_give is the ONE find_idkey_by_nick consumer that touches the
    # money/points arrays directly instead of going through statget or
    # gear_tier (which call ensure_player themselves), so it has to do it
    # here -- otherwise a legacy record that has pnick but no pmoney/
    # ppoints entry throws "no such element in array" on the incr below.
    homerunsmash::ensure_player $idkey
    if {$currency eq "points"} {
        incr homerunsmash::ppoints($idkey) $amount
        if {$homerunsmash::ppoints($idkey) < 0} { set homerunsmash::ppoints($idkey) 0 }
        homerunsmash::reply $nick $chan $homerunsmash::admin_output "$target's spendable points adjusted by $amount -- now $homerunsmash::ppoints($idkey)."
    } else {
        incr homerunsmash::pmoney($idkey) $amount
        if {$homerunsmash::pmoney($idkey) < 0} { set homerunsmash::pmoney($idkey) 0 }
        homerunsmash::reply $nick $chan $homerunsmash::admin_output "$target's cash adjusted by \$$amount -- now \$$homerunsmash::pmoney($idkey)."
    }
    homerunsmash::save_data
}

# Deliberate, human-verified replacement for the automatic host-based
# merging this script used to do -- see the header's "WHY HOST IS NOT
# AUTO-TRUSTED" note. A bot master vouches that <old> and <new> are the
# same person; only then do their records combine.
proc homerunsmash::cmd_merge {chan nick hand oldnick newnick} {
    if {![homerunsmash::ismaster $hand]} {
        homerunsmash::reply $nick $chan $homerunsmash::admin_output "Only a bot master can merge player records."
        return
    }
    set oldkey [homerunsmash::find_idkey_by_nick $oldnick]
    set newkey [homerunsmash::find_idkey_by_nick $newnick]
    if {$oldkey eq ""} { homerunsmash::reply $nick $chan $homerunsmash::admin_output "No record for \"$oldnick\"."; return }
    if {$newkey eq ""} { homerunsmash::reply $nick $chan $homerunsmash::admin_output "No record for \"$newnick\"."; return }
    if {$oldkey eq $newkey} { homerunsmash::reply $nick $chan $homerunsmash::admin_output "\"$oldnick\" and \"$newnick\" are already the same record."; return }
    homerunsmash::merge_records $oldkey $newkey
    homerunsmash::reply $nick $chan $homerunsmash::admin_output "Merged $oldnick's progress into $newnick."
    homerunsmash::save_data
}

proc homerunsmash::cmd_reset {chan nick hand} {
    if {![homerunsmash::ismaster $hand]} {
        homerunsmash::reply $nick $chan $homerunsmash::admin_output "Only a bot master can wipe this game's data -- this affects every channel and every player."
        return
    }
    # ptierlvl used to be missing from the unset list while still appearing
    # in the "array set ... {}" list below -- and "array set a {}" is a MERGE,
    # so it cleared nothing. A wiped player therefore kept their highest
    # credited career tier, which meant (a) apply_tier_ba_bonus saw nothing
    # new to credit and never re-paid the tiers they were now re-earning from
    # zero, and (b) tier_modifiers, which derives the permanent miss/catch/hr
    # swing bonuses purely from ptierlvl, kept handing a "fresh" player the
    # full 11-tier bonus on a 0-point record. Driven by one array name being
    # absent from one list, so the whole set is built from a single list now
    # and the two can't drift apart again.
    foreach _arr {pnick phost phosts phand pmoney ppoints pstats
                  pskill pgear plevel plevelxp ptierlvl} {
        # 2026-12 fix: absolute names. "homerunsmash::x" is resolved relative to
        # this namespace first, and once array unset has removed the variable
        # the relative "array set" could no longer find it -- the arrays were
        # never re-created, so the next write to any of them threw "parent
        # namespace doesn't exist" for every player.
        array unset ::homerunsmash::$_arr
        array set ::homerunsmash::$_arr {}
    }
    homerunsmash::reply $nick $chan $homerunsmash::admin_output "All data wiped. Everyone starts fresh."
    homerunsmash::save_data
}

# ============================================================================
#  HELP  (always NOTICE or a direct PRIVMSG to the asker -- see help_output
#  in CONFIG -- never posted to the channel)
# ============================================================================

proc homerunsmash::send_help {nick chan text} {
    variable help_output
    switch -- $help_output {
        msg     { homerunsmash::say "PRIVMSG" $nick $text help }
        default { homerunsmash::say "NOTICE" $nick $text help }
    }
}

# Generic reply router for every command OTHER than swinging/pitch
# announcements (which always stay public in the channel). $output is one
# of "notice" (default), "msg", or "channel" -- see info_output /
# action_output / admin_output in CONFIG for which group controls which
# command.
#
# All three routes use the low-priority help queue: every command routed
# through here is a lookup or a confirmation, none of it is time-critical,
# and several of them (stats, shop, top) emit many lines per invocation.
# Only the pitch announcement and the swing result -- which call say
# directly -- stay on the main queue. See the queue note on say.
proc homerunsmash::reply {nick chan output text} {
    switch -- $output {
        channel { homerunsmash::say "PRIVMSG" $chan $text help }
        msg     { homerunsmash::say "PRIVMSG" $nick $text help }
        default { homerunsmash::say "NOTICE" $nick $text help }
    }
}

# Sends each string in $lines as its own line, numbered "N." with the
# number+period in bold -- used by cmd_help's per-topic breakdowns below
# so a long explanation reads as a numbered list instead of a wall of
# text (and each line is short enough it won't need to wrap on its own).
proc homerunsmash::send_help_numbered {nick chan lines} {
    set i 0
    foreach line $lines {
        incr i
        homerunsmash::send_help $nick $chan "\002$i.\002 $line"
    }
}

proc homerunsmash::cmd_help {nick chan {topic ""}} {
    set topic [string tolower $topic]
    switch -- $topic {
        rules -
        about -
        overview {
            homerunsmash::send_help $nick $chan "\002How this game works\002 -- a background game with no innings and no ending. From time to time the bot throws a pitch into the channel; whoever types !swing first tries to hit it."
            homerunsmash::send_help_numbered $nick $chan [list \
                "One swing decides the whole pitch: 40% chance to strike out, 60% chance to make contact -- either way, that's the pitch over, hit or miss." \
                "A strikeout counts as an out and an at-bat with no hit, pulling your Career AVG down. Nobody swung within 5 minutes? It's ruled a foul ball that got away, and the pitch is gone." \
                "On contact it lands as a homerun (60% of hits), single (15%), double (15%), or triple (10%) -- unless it's caught: a flat 5% chance ANY ball in play, including a would-be homerun, is robbed for an out instead." \
                "A caught ball counts as an out AND an at-bat with no hit, same as a strikeout, pulling your Career AVG down -- but nothing else is lost: no points, no gear, nothing removed." \
                "Every hit -- not just homeruns -- earns career points (1B=1, 2B=2, 3B=3, HR=4) that drive your rank tier (!homerun rank, Rookie through Legendary), AND the same amount toward a separate spendable points balance. Reaching each new tier for the first time also permanently bumps your BA Skill a bit -- see $homerunsmash::helpword tiers." \
                "Only homeruns pay cash (\$$homerunsmash::money_per_homerun each)." \
                "Cash and spendable points are BOTH good for gear (!homerun shop / !homerun buy) and BA Skill training (!homerun train)." \
                "Points are priced at $homerunsmash::points_per_dollar points per dollar -- and both make your future swings better. Gear itself has exactly five rarities; after Orange, character-level progression continues." \
                "Once your gear ALONE has zeroed your miss chance, zeroed your catch/rob chance, and maxed your homerun odds to 100%, further hits stop feeding spendable points and start feeding character-level XP instead -- see $homerunsmash::helpword levels." \
                "Check leaderboards with !homerun top (career points), !homerun top hr (homeruns), or !homerun top avg (career AVG, minimum $homerunsmash::avg_rank_min_ab at-bats to qualify)." \
            ]
            homerunsmash::send_help $nick $chan "See $homerunsmash::helpword stats for what each stat means, $homerunsmash::helpword shop for gear, $homerunsmash::helpword train for BA Skill, $homerunsmash::helpword tiers for the BA Skill bump you get from climbing Rookie->Legendary, $homerunsmash::helpword levels for what happens once your gear is fully maxed, and $homerunsmash::helpword swing for the swing math in detail."
        }
        swing {
            homerunsmash::send_help_numbered $nick $chan [list \
                "!swing (or !homerun swing) -- take a hack at a live pitch." \
                "One swing decides it: 40% chance to strike out, 60% chance to make contact -- either way, that's the pitch over." \
                "A miss is a strikeout -- it counts as an out and an at-bat with no hit, pulling your Career AVG down." \
                "Contact lands as a homerun (60%), single (15%), double (15%), or triple (10%) -- unless it's one of the flat 5% chances of getting robbed for an out instead." \
                "A caught ball counts as an out AND an at-bat with no hit, same as a strikeout -- it pulls your Career AVG down, but no points or gear are lost." \
                "Gear can push your miss chance to 0%, your catch/rob chance to 0%, and (helmet/clothes/socks, pulling from single+double+triple together) your homerun odds all the way to 100% -- see $homerunsmash::helpword levels for what happens once you're fully there." \
            ]
        }
        shop {
            homerunsmash::send_help_numbered $nick $chan [list \
                "!homerun shop -- your gear tiers, next-tier costs, and BA Skill status." \
                "!homerun buy <bat|glove|cleats|clothes|glasses|hat|socks|helmet> \[money|points\]." \
                "Buy the next rarity of one item, paying with cash (default) or spendable points. Gear jumps directly Gray -> Green -> Blue -> Purple -> Orange." \
                "Bat/glasses/cleats shave your miss chance (floor 0%). glove/hat shave your chance of getting robbed (floor 0%). helmet/clothes/socks add flat homerun odds on contact, pulled proportionally out of single+double+triple together (floor 0%, so enough tiers make every contact a homerun)." \
                "Gear has exactly five rarities: Gray T1 (\$25), Green T6 (\$900), Blue T12 (\$4900), Purple T20 (\$10500), and Orange T25 (\$14000). There are no purchasable gear tiers between them. Points cost $homerunsmash::points_per_dollar times the dollar price." \
                "Once ALL THREE (miss/catch/homerun) are fully maxed by gear alone, see $homerunsmash::helpword levels -- that's where the game keeps going from there." \
            ]
        }
        train {
            homerunsmash::send_help_numbered $nick $chan [list \
                "!homerun train \[n\] \[money|points\] -- spend cash (default) or spendable points to raise your BA Skill by n hundredths (default 1, max 25 per call)." \
                "Cost per hundredth rises as you go -- it's a genuine long-term grind. Points cost $homerunsmash::points_per_dollar times the dollar price." \
                "BA Skill (0.000-1.000) pulls your hit odds toward all-homerun: at 1.000, every ball you put in play is a HOME RUN." \
                "This is separate from your real Career AVG (hits/at-bats) -- see !homerun stats." \
                "Training stacks with (doesn't replace) the automatic bump from climbing career tiers -- see $homerunsmash::helpword tiers." \
            ]
        }
        tiers -
        tier {
            homerunsmash::send_help_numbered $nick $chan [list \
                "Career tiers (Rookie -> Bench Player -> Starter -> All-Star -> Superstar -> MVP -> Legend -> Hall of Famer -> Greatest -> Angelic -> Legendary) are driven purely by career points -- see !homerun rank." \
                "The first time you reach a NEW tier, you get a one-time, permanent +$homerunsmash::tier_ba_per_tier BA Skill bump, a small permanent nudge to miss chance, catch/rob chance, and homerun odds, plus +\$$homerunsmash::tier_money_per_tier cash and +$homerunsmash::tier_points_per_tier spendable points." \
                "This stacks with (doesn't replace) manual training via $homerunsmash::helpword train and your gear, which still work exactly as before." \
                "Still a real grind: 11 tiers total caps this path's own contribution at +0.11 BA Skill, and the last one (Legendary) alone takes 12,000 career points." \
                "!homerun stats shows your progress as \"Tier BA bonus: X/11 tiers credited\"." \
            ]
        }
        levels -
        level {
            homerunsmash::send_help_numbered $nick $chan [list \
                "Character levels are endgame progression for players whose GEAR ALONE has pushed miss chance to 0%, catch/rob chance to 0%, and homerun odds on contact to 100%." \
                "Once you're there, every hit's point value stops going to your spendable points and becomes level XP instead -- your career points/rank keep accumulating exactly as always, untouched." \
                "Every $homerunsmash::level_xp_per_level XP banked is one level. Each level permanently raises: BA Skill by $homerunsmash::level_ba_per_level, the points every future hit earns by $homerunsmash::level_points_per_level, and the cash every future homerun pays by \$$homerunsmash::level_money_per_level." \
                "These bonuses stick for good, on top of gear -- there's no cap on levels, just deeper XP to grind." \
                "Not to be confused with career TIERS (Rookie->Legendary), which are driven by points, not gear, and only ever bump BA Skill -- see $homerunsmash::helpword tiers." \
            ]
        }
        stats {
            homerunsmash::send_help_numbered $nick $chan [list \
                "!homerun stats \[nick\] -- full stat card. What each field means:" \
                "AB = at-bats -- every swing counts, whether it's a whiff or contact. H = hits (1B+2B+3B+HR). 1B/2B/3B/HR = singles/doubles/triples/homeruns." \
                "Outs = every out, whether it's a swing-and-miss strikeout or contact that got robbed -- these are what pull your Career AVG down." \
                "Career AVG = H/AB, the real computed batting average from actual swings." \
                "SLG = total bases/AB (1B=1, 2B=2, 3B=3, HR=4 per hit)." \
                "BA Skill = your PURCHASED 0.000-1.000 gauge from !homerun train -- separate from Career AVG, see $homerunsmash::helpword train for the difference." \
                "Points = career points from every hit (drives your rank tier -- this total is never spent)." \
                "Spendable Pts = a second balance credited the same amount on every hit, but this one CAN be spent on gear/training, at $homerunsmash::points_per_dollar points per dollar of the cash price." \
                "Money = cash from homeruns only, also spent on gear and BA Skill training." \
                "Tier BA bonus = how many of the 11 career tiers (Rookie->Legendary) have already paid out their one-time BA Skill bump -- see $homerunsmash::helpword tiers." \
                "!homerun top \[n\] -- leaderboard by career points (\"points\"/\"pts\" also work). !homerun top hr \[n\] -- by homeruns. !homerun top avg \[n\] (or \"ba\") -- by career AVG (min $homerunsmash::avg_rank_min_ab AB to qualify). n is capped at 15." \
                "!homerun rank \[nick\] -- rank tier (Rookie through Legendary)." \
                "!homerun gear \[nick\] -- equipped gear tiers." \
            ]
        }
        admin {
            homerunsmash::send_help_numbered $nick $chan [list \
                "!pitch -- (op/master) force a pitch right now." \
                "!homerun give <nick> <amount> \[money|points\] -- (op/master) adjust someone's cash (default) or spendable points (negative to subtract)." \
                "!homerun merge <old nick> <new nick> -- (bot master only) manually fold an old unauthenticated record into another." \
                "See $homerunsmash::helpword rules or the script header for why this replaced automatic host-based merging." \
                "!homerun reset CONFIRM -- (bot master only) wipes ALL data, every channel -- the literal word CONFIRM is required." \
                "!homerun save / !homerun load -- (bot master) manual data save/load." \
            ]
        }
        default {
            homerunsmash::send_help_numbered $nick $chan [list \
                "This game is an ongoing background game. The bot throws pitches into the channel." \
                "!swing (or !homerun swing) -- hit a live pitch." \
                "Use !homerun stats \[nick\], !homerun top \[hr|avg|points\] \[n\], !homerun rank \[nick\], !homerun gear \[nick\] for information." \
                "!homerun shop -- your gear tiers, next-tier costs, and BA Skill status." \
                "!homerun buy <bat|glove|cleats|clothes|glasses|hat|socks|helmet> \[money|points\] -- buys the next rarity of one item, paying with cash (default) or spendable points. Gear jumps directly Gray -> Green -> Blue -> Purple -> Orange." \
                "Bat/glasses/cleats shave your miss chance. Glove/hat shave your chance of getting robbed. Helmet/clothes/socks add flat homerun odds on contact." \
                "Points cost $homerunsmash::points_per_dollar times the dollar price (e.g. a \$25 tier is [homerunsmash::to_points_cost 25] points)." \
                "Climbing career tiers (Rookie->Legendary) also bumps BA Skill a bit automatically -- see $homerunsmash::helpword tiers. Fully maxed your gear? See $homerunsmash::helpword levels for what happens next." \
            ]
            homerunsmash::send_help $nick $chan "For details: $homerunsmash::helpword \[rules|swing|shop|train|stats|admin|levels|tiers\]"
        }
    }
}

# ============================================================================
#  PERSISTENCE
# ============================================================================


# Flags in-memory data as changed without writing anything to disk. Used
# by every frequent, per-event code path (a swing outcome, a buy, a train)
# instead of calling save_data directly -- see the CONFIG comment on
# data_dirty for why: save_data does a full synchronous rewrite of every
# player's record, and calling that on EVERY single swing (misses and
# robbed catches included, not just hits) is what was making Eggdrop's
# single-threaded event loop stall long enough, often enough, to miss the
# server's PING and get timed out -- worse the more players/history piled
# up over time. Rare, deliberately-immediate actions (give/merge/reset/the
# manual "!homerun save") still call save_data directly, since those are
# infrequent enough that an immediate write is fine and arguably wanted.
proc homerunsmash::mark_dirty {} {
    variable data_dirty
    set data_dirty 1
}

proc homerunsmash::save_data {} {
    variable datafile
    # Same atomic, 0600-from-creation temp-file-then-rename pattern as
    # baseball.tcl/talkbot_cost.tcl, and for the identical reasons: this
    # file contains only serialized player data; it is parsed as data on load.
    # Keep 0600 from
    # the very first byte, never a default-permissions window -- and a
    # crash/full-disk mid-write must not be able to destroy the live data.
    set tmp ""
    if {[catch {
        set fh [::datadir::temp $datafile tmp]
    } err]} {
        putlog "homerunsmash.tcl: ERROR saving data: $err"
        return 0
    }
    if {[catch {
        puts $fh "# homerunsmash.tcl data file -- auto-generated, do not hand-edit"
        foreach n [array names homerunsmash::pnick]  { puts $fh [list set homerunsmash::pnick($n)  $homerunsmash::pnick($n)] }
        foreach n [array names homerunsmash::phost]  { puts $fh [list set homerunsmash::phost($n)  $homerunsmash::phost($n)] }
        foreach n [array names homerunsmash::phosts] { puts $fh [list set homerunsmash::phosts($n) $homerunsmash::phosts($n)] }
        foreach n [array names homerunsmash::phand]  { puts $fh [list set homerunsmash::phand($n)  $homerunsmash::phand($n)] }
        foreach n [array names homerunsmash::pmoney] { puts $fh [list set homerunsmash::pmoney($n) $homerunsmash::pmoney($n)] }
        foreach n [array names homerunsmash::ppoints] { puts $fh [list set homerunsmash::ppoints($n) $homerunsmash::ppoints($n)] }
        foreach n [array names homerunsmash::pstats] { puts $fh [list set homerunsmash::pstats($n) $homerunsmash::pstats($n)] }
        foreach n [array names homerunsmash::pskill] { puts $fh [list set homerunsmash::pskill($n) $homerunsmash::pskill($n)] }
        foreach n [array names homerunsmash::pgear]  { puts $fh [list set homerunsmash::pgear($n)  $homerunsmash::pgear($n)] }
        foreach n [array names homerunsmash::plevel] { puts $fh [list set homerunsmash::plevel($n) $homerunsmash::plevel($n)] }
        foreach n [array names homerunsmash::plevelxp] { puts $fh [list set homerunsmash::plevelxp($n) $homerunsmash::plevelxp($n)] }
        foreach n [array names homerunsmash::ptierlvl] { puts $fh [list set homerunsmash::ptierlvl($n) $homerunsmash::ptierlvl($n)] }
        close $fh
        ::datadir::commit $tmp $datafile
        catch { file attributes $datafile -permissions 0600 }
    } err]} {
        putlog "homerunsmash.tcl: ERROR saving data: $err"
        catch { close $fh }
        catch { file delete -- $tmp }
        return 0
    }
    set homerunsmash::data_dirty 0
    return 1
}

proc homerunsmash::migrate_gear_data {} {
    # Convert every loaded legacy gear value to one of the five supported
    # rarity tiers and persist the migration so the data file no longer
    # contains obsolete intermediate tiers.
    variable pgear
    variable gear_categories
    set changed 0
    foreach idkey [array names pgear] {
        set old $pgear($idkey)
        # catch the llength itself, not just compare it: a value that is not
        # a well-formed list makes llength throw, and this proc runs
        # unguarded straight off the back of load_data. load_data now drops
        # such records before they get here, but a gear record can also be
        # set at runtime, so fail this one record closed rather than letting
        # it take the whole migration (and the caller) down with it.
        if {[catch {llength $old} _n] || $_n != [llength $gear_categories]} {
            set pgear($idkey) {0 0 0 0 0 0 0 0}
            set changed 1
            continue
        }
        set clean {}
        foreach tier $old {
            set nt [homerunsmash::normalize_gear_tier $tier]
            lappend clean $nt
            if {$nt ne $tier} { set changed 1 }
        }
        set pgear($idkey) $clean
    }
    return $changed
}

proc homerunsmash::load_data {} {
    variable datafile
    if {![file exists $datafile]} { return 0 }
    if {![file readable $datafile]} {
        putlog "homerunsmash.tcl: ERROR loading data: data file is not readable"
        return 0
    }
    if {[catch {set _dbsize [file size $datafile]}] || $_dbsize > $homerunsmash::max_datafile_bytes} {
        putlog "homerunsmash.tcl: ERROR loading data: database exceeds the configured size limit"
        return 0
    }
    # Never source the database. Even though save_data quotes its values, a
    # writable/compromised DB would otherwise become arbitrary Tcl code. Parse
    # only the exact three-word `set array(key) value` records this script writes.
    if {[catch {set fh [::datadir::reader $datafile]} err]} {
        putlog "homerunsmash.tcl: ERROR loading data: $err"
        return 0
    }
    array set new_pnick {}
    array set new_phost {}
    array set new_phosts {}
    array set new_phand {}
    array set new_pmoney {}
    array set new_ppoints {}
    array set new_pstats {}
    array set new_pskill {}
    array set new_pgear {}
    array set new_plevel {}
    array set new_plevelxp {}
    array set new_ptierlvl {}
    set allowed {pnick phost phosts phand pmoney ppoints pstats pskill pgear plevel plevelxp ptierlvl}
    set ok 1
    set lineno 0
    while {[gets $fh line] >= 0} {
        incr lineno
        if {[string trim $line] eq "" || [string match "#*" [string trimleft $line]]} { continue }
        if {[catch {set nwords [llength $line]}]} { set ok 0; break }
        if {$nwords != 3 || [lindex $line 0] ne "set"} { set ok 0; break }
        set target [lindex $line 1]
        set value  [lindex $line 2]
        if {![regexp {^homerunsmash::(pnick|phost|phosts|phand|pmoney|ppoints|pstats|pskill|pgear|plevel|plevelxp|ptierlvl)\((.*)\)$} $target -> arr key]} { set ok 0; break }
        if {[lsearch -exact $allowed $arr] < 0} { set ok 0; break }
        # The generated file may contain arbitrary IRC nick characters as the
        # array key; they are data here, not Tcl syntax. Values are likewise
        # assigned as a single argument and never evaluated.
        #
        # The VALUE still has to be shape-checked before it is committed,
        # which it previously was not. Nothing downstream re-checks: the
        # moment load_data returned, migrate_gear_data ran [llength] over
        # every pgear value, and llength THROWS on a value that is not a
        # well-formed list (an unbalanced brace from a truncated write, a
        # hand edit). That error escaped load_data, and at source time
        # load_data is called bare at the bottom of this file -- so the
        # throw aborted the remaining top-level commands, which is where the
        # autosave utimer is armed. Result: one malformed byte in the db and
        # the bot ran with autosave silently never scheduled, losing every
        # subsequent swing, buy and train on the next restart. ensure_player
        # had the same exposure via pstats/pgear, and merge_records via
        # phosts. A bad record is dropped here, loudly, instead.
        if {[lsearch -exact {phosts pstats pgear} $arr] >= 0
                && [catch {llength $value}]} {
            putlog "homerunsmash.tcl: dropping malformed $arr record for \"$key\" at line $lineno (not a valid list)"
            continue
        }
        if {[lsearch -exact {pmoney ppoints plevel plevelxp ptierlvl} $arr] >= 0
                && ![string is wideinteger -strict $value]} {
            putlog "homerunsmash.tcl: dropping non-numeric $arr record for \"$key\" at line $lineno"
            continue
        }
        if {$arr eq "pskill" && ![homerunsmash::finite_double $value]} {
            putlog "homerunsmash.tcl: dropping non-finite pskill record for \"$key\" at line $lineno"
            continue
        }
        switch -- $arr {
            pnick    { set new_pnick($key) [homerunsmash::sanitize $value 64] }
            phost    { set new_phost($key) [homerunsmash::sanitize $value 128] }
            phosts   { set new_phosts($key) $value }
            phand    { set new_phand($key) [homerunsmash::sanitize $value 64] }
            pmoney   { set new_pmoney($key) $value }
            ppoints  { set new_ppoints($key) $value }
            pstats   { set new_pstats($key) $value }
            pskill   { set new_pskill($key) $value }
            pgear    { set new_pgear($key) $value }
            plevel   { set new_plevel($key) $value }
            plevelxp { set new_plevelxp($key) $value }
            ptierlvl { set new_ptierlvl($key) $value }
        }
    }
    catch {close $fh}
    if {!$ok} {
        putlog "homerunsmash.tcl: ERROR loading data: invalid database record at line $lineno; existing in-memory data retained"
        # At startup "existing in-memory data" is nothing, and the first
        # swing marks it dirty -- so the next autosave would replace the
        # damaged-but-mostly-good file with an empty one. Keep a copy first.
        set bak "$datafile.bad-[clock seconds]"
        if {[catch {file copy -force -- $datafile $bak} cerr]} {
            putlog "homerunsmash.tcl: could not back up the unreadable database: $cerr"
        } else {
            catch { file attributes $bak -permissions 0600 }
            putlog "homerunsmash.tcl: unreadable database preserved as $bak -- fix it, copy it back, then !homerun load"
        }
        return 0
    }
    # Atomically replace the in-memory database only after the entire file has
    # parsed successfully. This also fixes manual !homerun load leaving deleted
    # players stranded in memory from the previous database.
    foreach {arr tmp} {
        pnick new_pnick phost new_phost phosts new_phosts phand new_phand
        pmoney new_pmoney ppoints new_ppoints pstats new_pstats pskill new_pskill
        pgear new_pgear plevel new_plevel plevelxp new_plevelxp ptierlvl new_ptierlvl
    } {
        array unset ::homerunsmash::$arr
        # 2026-12 fix: re-create the array even when the loaded file had no
        # entries for it. Before, an empty table (e.g. no player ever had an
        # Eggdrop handle, so phand was empty) left the variable deleted, and
        # every later "set homerunsmash::phand(...)" crashed the command with
        # "parent namespace doesn't exist".
        array set ::homerunsmash::$arr {}
        foreach k [array names $tmp] { set ::homerunsmash::${arr}($k) [set ${tmp}($k)] }
    }
    # In-memory now matches what is on disk, so any pending dirty flag from
    # before the load refers to data this load just replaced. Clearing it
    # stops the next autosave tick from writing the freshly-loaded state
    # straight back out for no reason.
    set homerunsmash::data_dirty 0
    set migrated 0
    if {[catch {homerunsmash::migrate_gear_data} migrated]} {
        putlog "homerunsmash.tcl: gear migration failed ($migrated); gear records left as loaded"
        set migrated 0
    }
    if {$migrated} {
        set homerunsmash::data_dirty 1
        homerunsmash::save_data
        putlog "homerunsmash.tcl: legacy gear tiers migrated to Gray/Green/Blue/Purple/Orange"
    }
    putlog "homerunsmash.tcl: data loaded from $datafile"
    return 1
}

proc homerunsmash::autosave {} {
    variable autosavesecs
    variable data_dirty
    # Only actually write if something changed since the last flush -- see
    # the CONFIG comment on data_dirty. This is what makes it safe for
    # cmd_swing/cmd_buy/cmd_train to call mark_dirty on every event instead
    # of save_data directly: no matter how much game activity happens
    # between ticks, the disk write itself still only happens once per
    # $autosavesecs (or never, if nothing changed).
    #
    # The re-arm is in a finally-style position and the save is caught: this
    # proc is the ONLY thing that keeps the autosave chain alive (it re-arms
    # itself on every tick), so anything that threw before the utimer line
    # ended the chain permanently and silently -- no autosave for the rest
    # of the process, every swing/buy/train after that lost on the next
    # restart. save_data catches its own I/O, but a caught proc is cheaper
    # than being sure it always will.
    if {[catch {
        if {$data_dirty} { homerunsmash::save_data }
    } err]} {
        putlog "homerunsmash.tcl: autosave failed: $err"
    }
    utimer $autosavesecs homerunsmash::autosave
}

# ============================================================================
#  COMMAND DISPATCH
# ============================================================================

proc homerunsmash::pub_swing {nick uhost hand chan text} {
    homerunsmash::cmd_swing $nick $uhost $hand $chan
}

proc homerunsmash::pub_pitch {nick uhost hand chan text} {
    if {![homerunsmash::channel_ok $chan]} { return }
    set idkey [homerunsmash::get_idkey $nick $uhost $hand]
    if {![homerunsmash::cooldown_ok "admin:pitch:$idkey" $homerunsmash::admin_cooldown_secs]} { return }
    homerunsmash::cmd_pitch $nick $uhost $hand $chan
}

proc homerunsmash::pub_help {nick uhost hand chan text} {
    if {![homerunsmash::channel_ok $chan]} { return }
    set idkey [homerunsmash::get_idkey $nick $uhost $hand]
    # Same whitespace-run split as pub_trigger: plain [split] would return
    # an empty first element for "!homerunhelp  rules" (two spaces) and
    # silently fall through to the generic help instead of the topic.
    set topic [string tolower [lindex [regexp -all -inline {\S+} $text] 0]]
    if {$topic eq ""} { set topic "default" }
    # The topic is used as part of a cooldown key below, so cap its length
    # -- cooldown_ok's own prune_cooldowns sweep now bounds how long a
    # garbage-topic entry survives, but capping the string here still
    # limits how big the array can get BETWEEN prunes (see
    # cooldown_prune_interval), so keep both.
    set topic [homerunsmash::sanitize $topic 16]
    # Two cooldown checks, both must pass: an OVERALL "help:$idkey" bucket
    # that gates !homerunhelp as a whole (so nobody dodges the limit by
    # rotating rules -> swing -> shop -> train -> stats -> admin), plus a
    # per-topic "help:$topic:$idkey" bucket so hammering the SAME topic
    # (each reply can be several lines) is capped independently too.
    if {![homerunsmash::cooldown_ok "help:$idkey" $homerunsmash::help_cooldown_secs]} { return }
    if {![homerunsmash::cooldown_ok "help:$topic:$idkey" $homerunsmash::help_cooldown_secs]} { return }
    homerunsmash::cmd_help $nick $chan $topic
}

proc homerunsmash::pub_trigger {nick uhost hand chan text} {
    if {![homerunsmash::channel_ok $chan]} { return }
    set text [string trim $text]
    # Split on RUNS of whitespace, not on every single space: [split]
    # emits an empty element for each repeated space, so "buy  bat" would
    # put "" in the gear slot and "bat" in the currency slot. Every
    # positional argument below (buy/train/give/merge) depends on this.
    set args [regexp -all -inline {\S+} $text]
    set cmd [string tolower [lindex $args 0]]
    set idkey [homerunsmash::get_idkey $nick $uhost $hand]

    switch -- $cmd {
        swing {
            homerunsmash::cmd_swing $nick $uhost $hand $chan
        }
        stats {
            if {![homerunsmash::cooldown_ok "info:stats:$idkey" $homerunsmash::info_cooldown_secs]} { return }
            homerunsmash::cmd_stats $chan $nick [homerunsmash::sanitize [join [lrange $args 1 end]]]
        }
        top {
            if {![homerunsmash::cooldown_ok "info:top:$idkey" $homerunsmash::info_cooldown_secs]} { return }
            # "!homerun top [n]" (career points, default) or
            # "!homerun top <hr|avg|ba|points|pts> [n]" for the other boards.
            set t1 [string tolower [lindex $args 1]]
            if {$t1 in {hr avg ba points pts}} {
                set mode [expr {$t1 eq "ba" ? "avg" : ($t1 eq "pts" ? "points" : $t1)}]
                homerunsmash::cmd_top $chan $nick $mode [lindex $args 2]
            } else {
                homerunsmash::cmd_top $chan $nick "points" [lindex $args 1]
            }
        }
        rank {
            if {![homerunsmash::cooldown_ok "info:rank:$idkey" $homerunsmash::info_cooldown_secs]} { return }
            homerunsmash::cmd_rank $chan $nick [homerunsmash::sanitize [join [lrange $args 1 end]]]
        }
        shop {
            if {![homerunsmash::cooldown_ok "info:shop:$idkey" $homerunsmash::info_cooldown_secs]} { return }
            homerunsmash::cmd_shop $nick $uhost $hand $chan
        }
        gear {
            if {![homerunsmash::cooldown_ok "info:gear:$idkey" $homerunsmash::info_cooldown_secs]} { return }
            homerunsmash::cmd_gear $chan $nick [homerunsmash::sanitize [join [lrange $args 1 end]]]
        }
        buy {
            if {![homerunsmash::cooldown_ok "action:buy:$idkey" $homerunsmash::action_cooldown_secs]} { return }
            if {[llength $args] < 2} { homerunsmash::reply $nick $chan $homerunsmash::action_output "Usage: !homerun buy <bat|glove|cleats|clothes|glasses|hat|socks|helmet> \[money|points\]"; return }
            set bcur [if {[llength $args] >= 3} {string cat [homerunsmash::sanitize [lindex $args 2] 8]} else {string cat "money"}]  ;# 2026-12 fix: if, not an expr ternary -- expr turned user input "nan" into a crash and "0x10"/"007" into other numbers
            homerunsmash::cmd_buy $nick $uhost $hand $chan [homerunsmash::sanitize [lindex $args 1] 16] $bcur
        }
        train {
            if {![homerunsmash::cooldown_ok "action:train:$idkey" $homerunsmash::action_cooldown_secs]} { return }
            # BOTH args are optional and n comes first, so "train points"
            # has to be read as (n omitted, currency given) -- otherwise
            # "points" lands in the n slot, gets rejected as a non-integer,
            # silently defaults to 1, and charges CASH while the player
            # thinks they asked to spend points.
            set targ [homerunsmash::sanitize [lindex $args 1] 8]
            if {[lsearch -exact {money points} [string tolower $targ]] >= 0} {
                set tn 1
                set tcur [string tolower $targ]
            } else {
                set tn $targ
                set tcur [if {[llength $args] >= 3} {string cat [homerunsmash::sanitize [lindex $args 2] 8]} else {string cat "money"}]  ;# 2026-12 fix: if, not an expr ternary -- expr turned user input "nan" into a crash and "0x10"/"007" into other numbers
            }
            homerunsmash::cmd_train $nick $uhost $hand $chan $tn $tcur
        }
        give {
            if {![homerunsmash::cooldown_ok "admin:give:$idkey" $homerunsmash::admin_cooldown_secs]} { return }
            if {[llength $args] < 3} { homerunsmash::reply $nick $chan $homerunsmash::admin_output "Usage: !homerun give <nick> <amount> \[money|points\]"; return }
            set gcur [if {[llength $args] >= 4} {string cat [homerunsmash::sanitize [lindex $args 3] 8]} else {string cat "money"}]  ;# 2026-12 fix: if, not an expr ternary -- expr turned user input "nan" into a crash and "0x10"/"007" into other numbers
            homerunsmash::cmd_give $nick $uhost $hand $chan [homerunsmash::sanitize [lindex $args 1]] [lindex $args 2] $gcur
        }
        merge {
            if {![homerunsmash::cooldown_ok "admin:merge:$idkey" $homerunsmash::admin_cooldown_secs]} { return }
            if {[llength $args] < 3} { homerunsmash::reply $nick $chan $homerunsmash::admin_output "Usage: !homerun merge <old nick> <new nick>"; return }
            homerunsmash::cmd_merge $chan $nick $hand [homerunsmash::sanitize [lindex $args 1]] [homerunsmash::sanitize [lindex $args 2]]
        }
        reset {
            if {![homerunsmash::cooldown_ok "admin:reset:$idkey" $homerunsmash::admin_cooldown_secs]} { return }
            if {[lindex $args 1] ne "CONFIRM"} {
                homerunsmash::reply $nick $chan $homerunsmash::admin_output "This wipes ALL data, every channel, forever. If you're sure, run: !homerun reset CONFIRM"
                return
            }
            homerunsmash::cmd_reset $chan $nick $hand
        }
        save {
            if {![homerunsmash::cooldown_ok "admin:save:$idkey" $homerunsmash::admin_cooldown_secs]} { return }
            if {[homerunsmash::ismaster $hand]} { homerunsmash::save_data; homerunsmash::reply $nick $chan $homerunsmash::admin_output "Data saved." } else { homerunsmash::reply $nick $chan $homerunsmash::admin_output "Master only." }
        }
        load {
            if {![homerunsmash::cooldown_ok "admin:load:$idkey" $homerunsmash::admin_cooldown_secs]} { return }
            if {[homerunsmash::ismaster $hand]} {
                if {[homerunsmash::load_data]} {
                    homerunsmash::reply $nick $chan $homerunsmash::admin_output "Data loaded."
                } else {
                    homerunsmash::reply $nick $chan $homerunsmash::admin_output "Data load failed; existing in-memory data was retained."
                }
            } else { homerunsmash::reply $nick $chan $homerunsmash::admin_output "Master only." }
        }
        default {
            # Includes blank "!homerun" and the retired "!homerun help" --
            # help now lives at its own command (see helpword) and never
            # posts to the channel, so this is just a quiet pointer.
            # The only reply in this switch that had no cooldown.
            if {![homerunsmash::cooldown_ok "info:default:$idkey" $homerunsmash::info_cooldown_secs]} { return }
            homerunsmash::send_help $nick $chan "Try $homerunsmash::helpword for the full command list and how this game works."
        }
    }
}

# ============================================================================
#  INIT
# ============================================================================

# Guard against duplicate binds if this file is ever sourced more than once
# (a second .rehash of it, two source lines, etc.) -- without this, every
# swing/pitch/trigger/help command and every check_for_pitch minute tick
# fires once per past (re)load, stacked forever for the life of the process.
catch { unbind pub - "${homerunsmash::swingword}" homerunsmash::pub_swing }
catch { unbind pub - "${homerunsmash::pitchword}" homerunsmash::pub_pitch }
catch { unbind pub - "${homerunsmash::cmdprefix}${homerunsmash::trigger}" homerunsmash::pub_trigger }
catch { unbind pub - "${homerunsmash::helpword}" homerunsmash::pub_help }
catch { unbind time - "* * * * *" homerunsmash::check_for_pitch }

bind pub - "${homerunsmash::swingword}" homerunsmash::pub_swing
bind pub - "${homerunsmash::pitchword}" homerunsmash::pub_pitch
bind pub - "${homerunsmash::cmdprefix}${homerunsmash::trigger}" homerunsmash::pub_trigger
bind pub - "${homerunsmash::helpword}" homerunsmash::pub_help
bind time - "* * * * *" homerunsmash::check_for_pitch

# Debounced saves (mark_dirty, flushed by autosave every $autosavesecs --
# see PERSISTENCE) mean a clean stop/rehash could otherwise lose up to
# $autosavesecs of progress. Flush immediately on the events that mean the
# bot's about to go away or reload, so that window only ever applies to an
# actual crash, not a normal restart/.rehash/.die.
# Always returns 0: for the signal events a 1 tells Eggdrop to skip its
# own handling. (This used to return save_data's result.)
proc homerunsmash::flush_on_event {type} {
    if {$homerunsmash::data_dirty} {
        if {[catch {homerunsmash::save_data} err]} { putlog "homerunsmash.tcl: save on $type failed: $err" }
    }
    return 0
}
# prerestart: ".restart" fires it, not prerehash. sigterm/sigquit/sighup were
# missing too, so a kill (or a service manager stopping the bot) lost up to
# $autosavesecs of progress.
foreach __hrs_ev {prerehash prerestart save die sigterm sigquit sighup} {
    catch { unbind evnt - $__hrs_ev homerunsmash::flush_on_event }
    bind evnt - $__hrs_ev homerunsmash::flush_on_event
}
unset -nocomplain __hrs_ev

# Refuse dangerous timing/progression configuration before timers or level loops
# can use it. These values are script config, not user input, but a bad edit
# should fail closed instead of creating an infinite loop or timer storm.
if {![string is integer -strict $homerunsmash::autosavesecs] || $homerunsmash::autosavesecs < 1} {
    set homerunsmash::autosavesecs 300
}
if {![string is integer -strict $homerunsmash::pitch_timeout_secs] || $homerunsmash::pitch_timeout_secs < 1} {
    set homerunsmash::pitch_timeout_secs 300
}
if {![string is integer -strict $homerunsmash::level_xp_per_level] || $homerunsmash::level_xp_per_level < 1} {
    set homerunsmash::level_xp_per_level 50
}
if {![string is integer -strict $homerunsmash::max_cooldown_entries] || $homerunsmash::max_cooldown_entries < 100} {
    set homerunsmash::max_cooldown_entries 5000
}
if {![string is integer -strict $homerunsmash::max_datafile_bytes] || $homerunsmash::max_datafile_bytes < 65536} {
    set homerunsmash::max_datafile_bytes 5242880
}
if {![string is double -strict $homerunsmash::ba_cost_slope] || $homerunsmash::ba_cost_slope <= 0} {
    set homerunsmash::ba_cost_slope 10.0
}
if {![string is integer -strict $homerunsmash::train_max_per_call] || $homerunsmash::train_max_per_call < 1} {
    set homerunsmash::train_max_per_call 25
}
# Validate all probability/economy/progression knobs that feed expr/incr. A
# malformed local config should fall back to a safe value, not make a player
# command throw or create an infinite level-up loop.
# (Only the three knobs not re-checked more strictly below.)
foreach {__hrs_v __hrs_d} {
    tier_miss_per_tier 0.3 tier_catch_per_tier 0.3 tier_hr_per_tier 0.3
} {
    if {![string is double -strict [set homerunsmash::$__hrs_v]]} {
        set homerunsmash::$__hrs_v $__hrs_d
    }
}
unset -nocomplain __hrs_v __hrs_d
foreach {__hrs_v __hrs_d} {
    tier_points_per_tier 3 tier_money_per_tier 3
} {
    if {![string is integer -strict [set homerunsmash::$__hrs_v]] || [set homerunsmash::$__hrs_v] < 0} {
        set homerunsmash::$__hrs_v $__hrs_d
    }
}
unset -nocomplain __hrs_v __hrs_d
if {![string is double -strict $homerunsmash::base_miss_chance] || $homerunsmash::base_miss_chance < 0 || $homerunsmash::base_miss_chance > 100} { set homerunsmash::base_miss_chance 40 }
if {![string is double -strict $homerunsmash::miss_floor] || $homerunsmash::miss_floor < 0 || $homerunsmash::miss_floor > 100} { set homerunsmash::miss_floor 0 }
if {![string is double -strict $homerunsmash::catch_chance] || $homerunsmash::catch_chance < 0 || $homerunsmash::catch_chance > 100} { set homerunsmash::catch_chance 5 }
if {![string is double -strict $homerunsmash::catch_floor] || $homerunsmash::catch_floor < 0 || $homerunsmash::catch_floor > 100} { set homerunsmash::catch_floor 0 }
if {![string is double -strict $homerunsmash::nonhr_floor] || $homerunsmash::nonhr_floor < 0 || $homerunsmash::nonhr_floor > 100} { set homerunsmash::nonhr_floor 0 }
if {![string is integer -strict $homerunsmash::money_per_homerun] || $homerunsmash::money_per_homerun < 0} { set homerunsmash::money_per_homerun 5 }
if {![homerunsmash::finite_double $homerunsmash::tier_ba_per_tier] || $homerunsmash::tier_ba_per_tier < 0} { set homerunsmash::tier_ba_per_tier 0.01 }
if {![homerunsmash::finite_double $homerunsmash::level_ba_per_level] || $homerunsmash::level_ba_per_level < 0} { set homerunsmash::level_ba_per_level 0.01 }
if {![homerunsmash::finite_double $homerunsmash::level_points_per_level] || $homerunsmash::level_points_per_level < 0} { set homerunsmash::level_points_per_level 0.5 }
if {![homerunsmash::finite_double $homerunsmash::level_money_per_level] || $homerunsmash::level_money_per_level < 0} { set homerunsmash::level_money_per_level 1 }

# points_per_dollar multiplies every listed price and the result is fed
# straight to [incr], which requires an integer -- a fractional value here
# made every points purchase throw instead of failing cleanly.
if {![string is integer -strict $homerunsmash::points_per_dollar] || $homerunsmash::points_per_dollar < 1} {
    set homerunsmash::points_per_dollar 1
}
# Cooldown windows are compared inside an expr; a non-integer makes every
# cooldown_ok call throw, which takes every command in the script with it.
foreach {__hrs_v __hrs_d} {
    swing_cooldown_secs 1  info_cooldown_secs 3  action_cooldown_secs 2
    admin_cooldown_secs 2  help_cooldown_secs 5  noswing_cooldown_secs 15
    cooldown_prune_interval 300  cooldown_retention_secs 900
} {
    if {![string is integer -strict [set homerunsmash::$__hrs_v]]
            || [set homerunsmash::$__hrs_v] < 0} {
        set homerunsmash::$__hrs_v $__hrs_d
    }
}
unset -nocomplain __hrs_v __hrs_d
# check_for_pitch compares this against a 1..1440 roll; out of range it
# means either "never pitch" or "pitch every single minute".
if {![string is integer -strict $homerunsmash::pitches_per_day]
        || $homerunsmash::pitches_per_day < 0 || $homerunsmash::pitches_per_day > 1440} {
    set homerunsmash::pitches_per_day 30
}
# Under ~64 there is no room left for the "... " continuation marker plus
# the server's own prefix; over 450 the wrap stops protecting anything.
if {![string is integer -strict $homerunsmash::max_line_chars]
        || $homerunsmash::max_line_chars < 64 || $homerunsmash::max_line_chars > 450} {
    set homerunsmash::max_line_chars 400
}
if {![string is integer -strict $homerunsmash::avg_rank_min_ab] || $homerunsmash::avg_rank_min_ab < 1} {
    set homerunsmash::avg_rank_min_ab 20
}
# Validate the channel selector once at load. An invalid Tcl list is safer as
# "no channels" than as a config error that aborts the rest of initialization.
if {$homerunsmash::channels ne "" && $homerunsmash::channels ne "*" && ![string equal -nocase $homerunsmash::channels "all"]} {
    if {[catch {llength $homerunsmash::channels}]} { set homerunsmash::channels {} }
}
# tier_index walks tier_thresholds and tier_name indexes tier_names with the
# result, so a mismatched pair yields an empty tier name on every rank/stats
# line for the tiers past the shorter list's end.
if {[llength $homerunsmash::tier_names] != [llength $homerunsmash::tier_thresholds]} {
    putlog "homerunsmash.tcl: WARNING -- tier_names ([llength $homerunsmash::tier_names]) and tier_thresholds ([llength $homerunsmash::tier_thresholds]) differ in length; rank names will be wrong until they match"
}

# Never let a bad database take the rest of this file down with it. load_data
# is the last thing before the autosave timer is armed, so an uncaught error
# in here used to mean the bot ran with autosave never scheduled -- silently
# discarding every swing, buy and train at the next restart.
# A rehash flushes first (prerehash), but a bare re-source ("source
# scripts/homerunsmash.tcl", a second source line) fires no event -- and
# load_data replaces memory with the file and clears data_dirty, silently
# discarding everything since the last autosave. Write it out first.
if {$homerunsmash::data_dirty} {
    catch { homerunsmash::save_data }
}
if {[catch {homerunsmash::load_data} __hrs_err]} {
    putlog "homerunsmash.tcl: ERROR loading data: $__hrs_err -- continuing with empty in-memory data"
}
unset -nocomplain __hrs_err

# Reconcile live-pitch flags with the utimers that actually survived this
# load -- see resync_pitch_state for the channel-wedged-forever bug.
catch { homerunsmash::resync_pitch_state }
# Same rehash-stacking hazard as the binds above, but utimers have no
# "unbind" -- [utimers] has to be walked and matched by command text
# instead (same technique as fight.tcl's post_poem cleanup and
# melons_poems.tcl's stale-utimer sweep). Without this, every .rehash
# that re-sources this file adds ANOTHER independent, self-perpetuating
# autosave chain (autosave re-arms itself every call) on top of
# whichever one(s) are already running -- they never stop, so the
# pending-utimer count only ever grows for the life of the process.
foreach __hrs_u [utimers] {
    if {[lindex $__hrs_u 1] eq "homerunsmash::autosave"} {
        catch { killutimer [lindex $__hrs_u 2] }
    }
}
utimer $homerunsmash::autosavesecs homerunsmash::autosave

putlog "homerunsmash.tcl loaded. Swing: $homerunsmash::swingword | Pitch: $homerunsmash::pitchword | Commands: ${homerunsmash::cmdprefix}${homerunsmash::trigger} | Help: $homerunsmash::helpword | ~$homerunsmash::pitches_per_day pitches/day/channel"
