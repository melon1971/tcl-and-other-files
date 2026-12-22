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
#  fight.tcl  --  a blind-commit fighting game for Eggdrop
#
#  NOT AFFILIATED WITH, ENDORSED BY, OR ASSOCIATED WITH any real fighting
#  promotion, sanctioning body, game, or franchise. This is original,
#  independently-written software using ordinary, generic combat-sports
#  vocabulary (jab, punch, kick, uppercut, block, parry, slip, clinch) that
#  describes the activity itself, not any specific commercial property. No
#  real fighter names, promotion names, logos, or other third-party
#  trademarks appear anywhere in this script or its output. Rename anything
#  below to taste.
#
#  THE CORE IDEA -- it's a mind-game, not a typing race. Every round, BOTH
#  fighters privately /msg the bot one attack AND one guard. Neither can see
#  the other's choice. The bot resolves both exchanges at once and announces
#  the result in channel. Guess your opponent's attack and you eat nothing
#  and counter them hard; guess wrong and you wear it.
#
#  THE MATCHUP TABLE (each guard stops exactly one attack)
#  ---------------------------------------------------------------------
#        slip    stops   jab
#        block   stops   punch
#        check   stops   kick
#        clinch  stops   uppercut
#
#  Damage runs heavy on purpose -- a fight is meant to be over in a
#  handful of exchanges, not a war of attrition (2-3 rounds is typical, 10
#  is the hard cap for cpu/PvP before the bell calls it a draw -- see
#  max_rounds; boss and botboss run to their own separate caps, see
#  boss_max_rounds/botboss_max_rounds).
#  Bigger attacks hit harder but are punished harder when read:
#        jab      14-22 dmg   countered for  6
#        punch    24-34 dmg   countered for 16
#        kick     34-48 dmg   countered for 26
#        uppercut 46-66 dmg   countered for 40
#  So an uppercut into a clinch is a disaster, and a jab is the safe poke.
#  That spread is the whole game -- tune it in the ATTACKS table below.
#
#  A guard that's wrong isn't all equally wrong, either. Missing the exact
#  counter still leaves texture: a kick shrugs off a slip (head movement
#  doesn't stop a leg -- 1.2x) but gets smothered by a clinch (no room to
#  kick at all -- 0.6x); an uppercut punishes a check hard (you're leaning
#  down to meet a kick that never came -- 1.2x) but a block still eats a
#  good chunk of it (0.8x). See the COMBO_MULT table below for the full
#  spread -- it never changes which guard is the real counter, it just means
#  a "close" wrong guess isn't identical to a totally wrong one.
#
#  SUPER HITS -- every landed attack also rolls for a rarer, bigger cousin
#  of a crit: a crit multiplies damage x1.5, a super hit x2.2. Only one can
#  land per swing (super is checked first). Gear (wraps) raises the odds of
#  both. Levelling up and buying gear both add flat power on top of all of
#  this -- see the LEVELS/XP and GEAR tables below.
#
#  INSTALL:
#    1. Copy this file to your eggdrop's scripts/ directory.
#    2. Add to your eggdrop.conf:
#         source scripts/fight.tcl
#    3. .rehash or restart the bot.
#
#  All fighter data (level, XP, money, gear, win/loss record) is saved to
#  scripts/fight.db and reloaded automatically. Fights in progress are
#  runtime-only: a restart mid-fight just drops that fight.
#
#  COMMANDS  (default trigger: !fight ; help is its own command, !fighthelp)
#  ---------------------------------------------------------------------
#   !fight                 - open the floor: anyone (including you) can
#                            "!fight join" within the window; you're auto-
#                            entered as the first joiner. If nobody else
#                            joins in time, the CPU steps in instead of the
#                            call just closing -- see AMBIENT AUTO-FIGHTS.
#                            This is the ONLY way into a PvP fight -- there
#                            is no more targeted "!fight <nick>" challenge.
#   !fight join            - answer an open call (yours or the bot's own)
#   !fight cpu             - spar a computer opponent, no second human needed:
#                            picks a weaker existing player profile and runs
#                            it as the built-in CPU opponent.
#   !fight boss            - fight a boss scaled to your level, any time.
#                            Boss pays the most XP -- it's the level grinder.
#   !fight botboss         - the special fight against $::botnick itself,
#                            gated on character level AND gear -- see THE
#                            BOT BOSS FIGHT further down for the full gate.
#   !fight forfeit         - quit the fight you're in (counts as a loss)
#   !fight status          - HP and round of the fight running here
#   !fight stats [nick]    - a fighter's full record
#   !fight top [n]         - leaderboard by level, then XP
#   !fight top cash [n]    - leaderboard by cash on hand
#   !fight shop            - gear tiers, potions, and next-tier costs
#   !fight buy <gear>      - buy the next tier of one gear slot
#   !fight buy potion      - buy a health potion (full heal, see AUTOFIGHT /
#                            HEALTH below)
#   !fight gear [nick]     - a fighter's equipped gear and whether they own
#                            the Artifact (immunity picks are private -- see
#                            below)
#   !fight immunity [atk]  - Artifact owners only: pick (or view/change) one
#                            attack you're permanently immune to
#   !fight autofight cpu     - start a cpu spar already on autopilot
#   !fight autofight boss    - start a boss fight already on autopilot
#   !fight autofight botboss - start a botboss fight already on autopilot
#                            (still gated the same as a manual !fight
#                            botboss -- level + gear)
#
#   AUTOFIGHT / HEALTH -- mid-fight, sent privately (/msg <botnick>):
#     "auto"    - toggle autopilot for the REST of the current fight; the
#                 bot picks your moves every round (same brain as the CPU/
#                 boss) until you send "auto" again or the fight ends.
#                 "!fight autofight cpu|boss|botboss" starts a fight already
#                 in this state. If NOBODY submits a move (and isn't on
#                 autopilot) for a round, the bot throws a random move for
#                 them anyway once the round timer lapses -- randomized
#                 30-60s per round now, not a flat 30 (see round_secs /
#                 round_secs_max).
#     "potion"  - consume one health potion (bought with "!fight buy
#                 potion") to fully heal for the current fight.
#   !fighthelp [topic]     - help, always by NOTICE/PRIVMSG, never in channel
#                            (topics: rules|moves|combos|gear|boss|cpu|botboss|
#                            commands|admin -- "commands" is this whole list)
#
#   NICKSERV GATE (OFF BY DEFAULT -- require_nickserv is 0 in CONFIG below;
#   set it to 1 to switch everything in this paragraph on). The header used
#   to state this as though it were always active, which it is not.
#   When enabled: !fighthelp works for anyone, no exceptions,
#   but every command that actually plays the game (!fight, join, cpu, spar,
#   boss, botboss, buy) requires the caller's nick to be REGISTERED and
#   IDENTIFIED with NickServ. The bot verifies this live with a WHOIS lookup
#   (looking for the "is logged in as" numeric, RPL_WHOISACCOUNT/330) before
#   letting the command through, caches the result briefly per CONFIG
#   (nsauth_ttl/nsauth_no_ttl) to avoid spamming WHOIS, and replies telling
#   the caller to register/identify if it can't confirm they're auth'd.
#   Leave require_nickserv 0 (the default) to disable this check entirely. Since
#   WHOIS numerics/behavior vary a bit by IRCd and services package, test
#   this on your network before relying on it.
#
#   PM / NOTICE: every command above ALSO works sent straight to the bot,
#   as either a /msg or a /NOTICE, with or without the leading "!" (e.g.
#   "/msg <botnick> fight cpu" or "/notice <botnick> !fight stats"). Since
#   a fight lives in a channel, a bare "!fight cpu" sent privately still
#   needs to know which one -- give it explicitly ("fight #chan cpu") or
#   let the bot infer it (the channel you're already fighting in, or the
#   only channel it's active in, if there's just one). If it can't tell,
#   it asks instead of guessing. Set allow_pm_commands 0 in CONFIG to go
#   back to channel-only. See PM / NOTICE COMMAND SUPPORT further down for
#   the mechanics.
#
#   THE BOT BOSS FIGHT -- "!fight botboss" puts you up against $::botnick
#   itself, gated on BOTH character level AND gear (see overall_gear_tier
#   and the botboss_* CONFIG block). This is a hard, binary gate now -- no
#   partial-credit coin flip:
#     below botboss_min_char_level (25 by default)
#                                -- refused outright regardless of gear --
#                                  gear is money-only, so this is what
#                                  actually keeps a rich low-level fighter
#                                  out.
#     anything less than full Legendary (every slot)
#                                -- refused outright, no fight happens, no
#                                  matter how close (full Elite included,
#                                  and owning the Artifact no longer
#                                  substitutes)
#     character level >= botboss_min_char_level (25+) AND full Legendary
#     (every slot)
#                                -- the fight happens: a genuine, real fight
#                                  through the normal engine, meant to take
#                                  real skill to win at 25 -- NOT a
#                                  guaranteed win. Full Legendary gets two
#                                  matched bonuses in THIS fight only (see
#                                  botboss_legendary_dmg_reduction/the atk
#                                  bump in resolve_attack): +25% attack
#                                  power swinging at botboss, and 25% off
#                                  every hit botboss lands back (both climb
#                                  with level, capped well short of a
#                                  guarantee). Owning the Artifact on top of
#                                  that still adds its own flat, universal
#                                  cut off every hit taken from ANY
#                                  opponent (see artifact_dmg_reduction) --
#                                  30% by default, stacking with the
#                                  Legendary reduction above -- but the
#                                  Artifact by itself no longer opens the
#                                  door to this fight. Nothing makes
#                                  botboss harmless.
#   Your gear GRADE is your worst-equipped slot, not your best -- maxing
#   one slot and ignoring the rest doesn't count, and owning the Artifact
#   doesn't substitute for it either, for botboss's ENTRY gate or the
#   regular boss.
#
#   THE REGULAR BOSS ("!fight boss") is a real, geared-scaled fight, not a
#   gear gate -- any fighter can damage it, no matter what they're wearing.
#   Its level is rolled a couple above yours (occasionally further -- see
#   boss_level_offset_* in CONFIG), and it has real innate defense
#   (boss_def_per_level) that your own gear has to punch through. Better
#   gear makes the boss noticeably easier over time, but it stays a genuine
#   fight even fully geared up -- it isn't meant to go down easy. See
#   resolve_attack and boss_level_for. One wrinkle: ANY single Legendary-
#   tier slot (full set or not) makes the boss itself 30% stronger for that
#   fighter specifically (see boss_legendary_stat_mult) -- picking up one
#   Legendary piece earns a tougher boss, not a free win.
#
#   NO GEAR GRANTS IMMUNITY TO ANYTHING -- not full Legendary, not the
#   Artifact, against boss, cpu, botboss, or a real player. Every fight
#   stays genuinely losable, and any side can always land a hit. Top-tier
#   gear only ever REDUCES incoming damage: full Legendary's own per-tier
#   bonus and its botboss-only botboss_legendary_dmg_reduction, and the
#   Artifact's own artifact_dmg_reduction (a flat percentage, 30% by
#   default, off every hit its owner takes, against EVERY opponent
#   including PvP). A fight that reaches the round cap is always a genuine
#   draw, for the same reason.
#
#   AMBIENT AUTO-FIGHTS: bare !fight opens the floor for anyone to join.
#   The bot ALSO keeps the game moving on its own -- roughly
#   autofight_per_day times a day, per channel, it posts its own open,
#   opt-in call ("!fight join" within autofight_join_secs, 2 minutes by
#   default). Two joiners get matched against each other; one joiner gets
#   the CPU sparring partner instead of fighting nobody; if NOBODY answers
#   within the window, the call just closes -- nobody wanted it, so nothing
#   fights, and nothing is recorded. Real players ALWAYS have their
#   stats/XP/money recorded, same as any other fight. See CONFIG below to
#   tune the pace, or set autofight_per_day to 0 to turn the ambient calls
#   off entirely (bare !fight keeps working either way).
#
#   SUBMITTING A MOVE (this is the actual gameplay):
#       /msg <botnick> <attack> <guard>
#   e.g.  /msg <botnick> kick block
#   "move" is an optional leading word, so "/msg <botnick> move kick block"
#   works too. You have $round_secs seconds; miss it and the bot throws a
#   random move for you and says so.
#
#   ADMIN:
#   !fight give <nick> <amount>   - (op/master) adjust a fighter's cash
#   !fight abort                  - (op/master) kill the fight in this channel
#   !fight mode [channel|notice|pm|pmnotice] - (op/master) where game output goes;
#                                    no argument reports the current mode.
#                                    See msg_mode in CONFIG.
#   !fight merge <old> <new>      - (master) fold one record into another
#   !fight resetplayer <nick> CONFIRM - (master) wipe just ONE fighter's data
#   !fight sweepidle [days]       - (master) preview fighter records untouched
#                                    for [days] (default 90); rerun with
#                                    CONFIRM as the next word to actually wipe
#                                    them. Never runs on its own; nothing is
#                                    deleted unless you ask twice.
#   !fight reset CONFIRM          - (master) wipe ALL data
#   !fight save / !fight load     - (master) manual data save/load
#
#  MONEY / LEVELS
#  ---------------------------------------------------------------------
#   - Every completed battle pays cash to each human who saw it through --
#     win or lose. Fighting is the job; winning is the bonus (see
#     money_win_bonus, 0 by default). The rate depends on the fight: !fight
#     cpu $money_cpu (25), !fight boss $money_boss (500), a PvP open-call
#     match $money_pvp (50), and !fight botboss a flat $money_botboss
#     (100000) -- the one huge payday in the game, gated behind the
#     Elite/Legendary gear grind (see money_for_type / gear_tier_costs).
#     Normal payouts gain $25 per character level above L1 (boss scales off
#     the BOSS's level at $50/level instead); every normal win also gets a
#     $25-$250 sponsor bonus, with a 0.25% chance of the $5,000 scout bonus
#     instead. A boss win doubles whichever sponsor bonus it rolls. Botboss
#     is excluded from both the level scaling and the sponsor bonus.
#     A win pays the full amount, a draw half of it, a loss a quarter.
#   - XP is where winning matters, and the boss pays the most. Level is
#     capped at 50 (player_level_cap) -- a real grind to reach, since the
#     XP needed for the next level keeps climbing (see xp_needed), and XP
#     stops banking entirely once you're there (see add_xp). Each level
#     adds max HP and real attack power (strength -- see power_per_level).
#     Gear stacks on top of level, not instead of it -- and gear is the
#     only progression left after 30.
#   - Gear is bought with cash and never expires. Five named per-slot ranks,
#     weakest to strongest -- Rookie, Beginner, Veteran, Elite, Legendary.
#     All five are straight-up purchasable at any
#     character level, no level gate on buying, just a climbing price tag
#     (see gear_tier_costs in CONFIG) -- Rookie/Beginner/Veteran is a
#     normal early climb, Elite and Legendary are the deliberate grind.
#     The Artifact sits above all of that -- not a seventh per-slot tier,
#     just a legendary item a player either owns or doesn't. It is NOT a
#     single item shared across the whole game -- every player rolls their
#     own independent drop chance on every eligible win, so any number of
#     fighters can each end up owning one -- never for sale at any price,
#     see the Artifact block in CONFIG. The purchasable
#     ladder is OPEN-ENDED -- lappend one more price to $gear_tier_costs
#     AND one more name to $gear_tier_names to give every slot another
#     tier; nothing else needs changing. Reaching !fight botboss ALSO needs
#     character level >= botboss_min_char_level (25 by default) -- gear
#     alone no longer unlocks it.
#
#  BOTS / AUTOPLAY  (see the BOTS section of !fighthelp)
#  ---------------------------------------------------------------------
#  Two independent things, and you can run either or both:
#
#   1. A CPU opponent, built in, no second bot needed: "!fight cpu" picks a
#      weaker existing player profile and runs it through the same
#      move-picking brain the boss uses (ai_pick_move), including a read on
#      your habits -- it tracks which attack you throw most this fight and
#      starts guarding against it.
#
#   2. Bot-to-bot autoplay is not used. This script only runs player-vs-CPU,
#      player-vs-player, boss, and the explicit !fight botboss challenge.

#  IDENTITY / HARDENING
#  ---------------------------------------------------------------------
#  Levels, cash and gear are real progress, so records key on the strongest
#  identity available:
#   1. If the caller is IDENTIFIED to the bot (an Eggdrop "hand"), the record
#      keys on that hand -- a nick change or a spoofed nick can't touch it.
#      Seeing a hand for a nick that already has an unauthenticated record
#      folds that record in; identifying is proof it's the same person, and
#      it is the ONLY automatic merge here.
#   2. Otherwise the record keys on the lowercased nick. Weakest anchor, but
#      the safe one.
#  HOST IS DELIBERATELY NOT TRUSTED for identity. IRC hosts are routinely
#  shared (NAT, a household, public wifi, a VPN exit), so resolving identity
#  by host would silently hand a stranger someone else's level and cash. Host
#  is recorded for a human admin's reference only. A genuine nick change is
#  carried over by a master with "!fight merge <old> <new>" -- a human
#  decision, not an automatic one.
#
#  RATE LIMITING
#  ---------------------------------------------------------------------
#  Every command is cooldown-gated per IDENTITY (not per nick, so cycling
#  nicks can't reset it) and per command GROUP, so mashing one group doesn't
#  eat an unrelated one's window: challenges, read-only lookups, spending,
#  admin commands and !fighthelp each have their own. Move submission is
#  deliberately ungated -- it's private, it's the actual game, and the round
#  timer already bounds it.
#
##############################################################################

# saved data lives in <eggdrop>/data, see datadir.tcl
source [file join [file dirname [file normalize [info script]]] datadir.tcl]
namespace eval fight {

    # Anchored to wherever this script actually lives, not to Eggdrop's
    # current working directory.
    variable script_dir [file normalize [file dirname [info script]]]

    # ---------------------------------------------------------------- config
    variable trigger      "fight"
    variable cmdprefix    "!"
    # Derived so it can never drift out of sync with $trigger.
    variable helpword     "${cmdprefix}${trigger}help"
    # Bare (no cmdprefix) form -- used to match the command word in a /msg
    # or NOTICE sent directly to the bot, where no prefix is required. See
    # PM / NOTICE COMMAND SUPPORT below.
    variable helpword_bare "${trigger}help"
    ;# One-time migration seed only, consulted exactly once (see the INIT
    ;# block at the bottom of this file) to build the real, persistent,
    ;# runtime-editable per-channel scoping below (chan_enabled_default /
    ;# chan_bychan, saved to $chanfile). After that first load this list is
    ;# never read again -- use "!fight chans" to change scoping from then
    ;# on. Empty = every channel the bot is on (the pre-upgrade default);
    ;# non-empty = only those channels, same meaning it always had.
    variable channels     {#mafia #yourchannel}
    variable chanfile     [file join [::datadir::dir fight scripts/fight_chans.db* scripts/fight.db*] fight_chans.db]
    # chan_enabled_default covers any channel with no explicit entry;
    # chan_bychan(chan) (lowercased key) is an explicit per-channel
    # override. Both persisted to $chanfile and editable live with
    # "!fight chans enable|disable|active [#channel|default|*]" -- see
    # ::fight::cmd_chans. Guarded (not `variable name value`) for the same
    # rehash-survival reason as autosave_timer below: a bare `variable`
    # re-assignment re-runs on every .rehash and would silently stomp any
    # runtime change made since the last load.
    variable chan_enabled_default
    if {![info exists chan_enabled_default]} { set chan_enabled_default 1 }
    variable chan_bychan
    if {![array exists chan_bychan]} { array set chan_bychan {} }
    variable chans_loaded
    variable datafile     [file join [::datadir::dir fight] fight.db]
    variable autosavesecs 300
    # Track the repeating autosave timer so .rehash cannot stack duplicate
    # timers. IMPORTANT: declared as `variable autosave_timer` (no value)
    # plus a guarded `set`, NOT `variable autosave_timer ""`. The latter
    # looks harmless but is a classic Eggdrop-rehash trap: `variable name
    # value` re-assigns that value EVERY time this namespace eval block
    # runs, which is every single `.rehash` (it re-sources the whole
    # file). If this were `variable autosave_timer ""`, it would reset the
    # tracking variable back to "" right here, before the INIT block at
    # the bottom of the file ever gets to check it -- so the "kill the
    # previous timer" guard down there would always see an empty value and
    # never actually fire, silently defeating itself and stacking one more
    # permanent autosave loop on every rehash. Guarding with [info exists]
    # is what lets the value genuinely survive from before the rehash.
    variable autosave_timer
    if {![info exists autosave_timer]} { set autosave_timer "" }

    # Runtime-only caches (last_action_at, nsauth) are never written to
    # fight.db and are only ever pruned reactively -- last_action_at has no
    # prune at all, and nsauth is only cleared when the bot actually
    # witnesses a nick change or quit for that nick. Neither of those is
    # guaranteed to happen (a user can just /part every shared channel, or
    # the bot can miss a quit across a netsplit), so left alone both arrays
    # grow by one entry per distinct identity/nick ever seen, for the life
    # of the process. This periodic sweep is the backstop: every
    # runtime_sweep_secs it drops any entry that is provably expired
    # (older than every cooldown/TTL that could still be using it), which
    # bounds both arrays to "identities active within the last sweep
    # window" instead of "every identity since the last full restart".
    variable runtime_sweep_secs 1800
    # Same guarded-declaration fix as autosave_timer above, and for the
    # identical reason -- this must survive a rehash, not reset to "" right
    # before the cancel-before-create check at the bottom of the file runs.
    variable runtime_sweep_timer
    if {![info exists runtime_sweep_timer]} { set runtime_sweep_timer "" }

    # Remembers the actual mask each config-driven bind was last registered
    # under (see ::fight::rebind and the INIT section at the bottom of this
    # file). $trigger/$cmdprefix/$helpword/$helpword_bare are meant to be
    # admin-edited (the file header literally says "rename anything below
    # to taste"), and changing one of them and then running .rehash must
    # not leave the OLD mask's binding running forever alongside the new
    # one -- these four track exactly what to unbind to prevent that.
    # Guarded the same way as autosave_timer/runtime_sweep_timer above, for
    # the same reason: they must survive the rehash that re-runs this block.
    foreach v {bound_pub_trigger_mask bound_pub_help_mask
               bound_msg_trigger_mask1 bound_msg_trigger_mask2
               bound_msg_help_mask1 bound_msg_help_mask2} {
        variable $v
        if {![info exists $v]} { set $v "" }
    }

    # Where !fighthelp answers go: "notice" (default) or "msg". Either way
    # it NEVER posts to the channel.
    variable help_output "notice"

    # Where the GAME's own output goes -- fight announcements, round
    # results, challenges, shop/stats replies, admin replies, all of it
    # (everything routed through ::fight::say; see COMMAND DISPATCH). Three
    # settings:
    #   channel -- (default) ordinary PRIVMSG to the channel. What every
    #              client shows as normal chat.
    #   notice  -- the exact same lines, but as a channel NOTICE instead of
    #              PRIVMSG. Still visible to everyone in the channel, just
    #              quieter -- most clients don't highlight on it or log it
    #              in with regular chat, and it can't trigger another bot's
    #              trigger-on-PRIVMSG.
    #   pm      -- takes the fight OFF the channel entirely: every line for
    #              a running fight is sent as a private PRIVMSG to just the
    #              two human participants instead of posted publicly.
    #              Anything with no fixed pair of participants (open calls,
    #              shop, stats, admin replies, a challenge that hasn't been
    #              accepted yet) has nowhere private to go and falls back to
    #              a channel NOTICE instead -- quiet/everyone-sees-it
    #              bookkeeping, while the fight itself stays PM -- see
    #              ::fight::say.
    #   pmnotice -- same targeting as pm (only the two human
    #              participants of a running fight see anything), but sent
    #              as a private NOTICE to each of them instead of a PRIVMSG.
    #              Nobody else in the channel -- and nobody outside the
    #              fight -- sees these lines at all. Same no-fixed-pair
    #              fallback as pm (channel NOTICE) for stuff like open
    #              calls/shop/stats/admin replies that aren't part of a
    #              live one-on-one fight.
    # Changeable live with "!fight mode <channel|notice|pm|pmnotice>"
    # (op/master), or just edit this default and rehash. Runtime changes
    # are NOT saved across a restart, same as the other fight settings.
    variable msg_mode "pm"

    # Fixed prefix tag on MOVE prompts and open-call announcements, so a
    # bot-fighter (or any script watching channel output) can reliably
    # pick these lines out. Referenced by prompt_round and open_call.
    variable bot_marker {[FIGHT]}

    # Every !fight/!fighthelp command that works typed in-channel ALSO
    # works sent straight to the bot, as either a /msg or a /NOTICE -- same
    # command word, with or without the leading "!". Set 0 to go back to
    # channel-only. See PM / NOTICE COMMAND SUPPORT below.
    variable allow_pm_commands 1

    # ---- NickServ registration requirement ------------------------------
    # !fighthelp works for anyone, always, no exceptions -- but PLAYING
    # (opening/joining a fight, sparring the cpu/boss, buying gear)
    # requires the nick be registered AND currently identified/logged in
    # to services. This is a real progress game (levels, cash, gear) tied
    # to a nick -- letting an unregistered, unauthenticated nick play would
    # let anyone walk off with someone else's identity the moment that
    # nick changed hands. Read-only lookups (stats/top/shop/gear/status)
    # and admin commands (already gated on Eggdrop op/master) are NOT
    # affected either way.
    #
    # Checked via WHOIS: this bot sends "WHOIS <nick>" and looks for the
    # "is logged in as" account line (numeric 330), which is what modern
    # services (Atheme, Anope, etc. via IRCv3 account-notify/whox-style
    # extensions) send back for an identified user. This is the same
    # numeric Libera/OFTC-style networks use; a network running something
    # unusual may reply with a different numeric, in which case this
    # check would need adjusting (see ::fight::raw_whois_account) -- set
    # require_nickserv 0 below if your network doesn't support this.
    variable require_nickserv 0
    # How long a confirmed "yes" is trusted before re-checking (seconds) --
    # avoids a WHOIS round-trip on every single command from an active
    # player. A confirmed "no" is never cached this long (see
    # nsauth_no_ttl) so someone who registers mid-session isn't stuck
    # waiting out the full TTL.
    variable nsauth_ttl     600
    variable nsauth_no_ttl  20
    # How long to wait for the server's WHOIS reply before giving up and
    # telling the player to try again.
    variable nsauth_wait_secs 15
    # Bound commands queued behind one in-flight WHOIS so a client cannot
    # build an unbounded pending list during a slow services response.
    variable nspending_max 5

    # ---- Round timing --------------------------------------------------
    # Seconds each fighter has to /msg their move before the bot throws a
    # random one for them. Randomized per round between round_secs (floor)
    # and round_secs_max (ceiling) via ::fight::rrange -- see prompt_round --
    # so the clock isn't a metronome a script can time against, and so a
    # slow round doesn't always feel identical to a fast one. round_secs
    # alone still means "the fastest the timer can be" everywhere else that
    # reads it (e.g. cooldown-adjacent math), since that was its role before.
    variable round_secs   30
    variable round_secs_max 60
    # Pause before resolving a round nobody has to type a move for
    # (autopilot vs cpu/boss/botboss) -- see prompt_round.
    variable auto_round_secs 3
    # Fights are meant to be quick, bruising exchanges -- damage is tuned so
    # most fights end well before this. This is the hard backstop for cpu
    # and PvP fights: if nobody's dropped by round 10, the bell rings and
    # it's a draw. boss keeps its own separate cap (boss_max_rounds) and
    # botboss keeps its own (botboss_max_rounds) -- neither is touched by
    # this one.
    variable max_rounds   10
    # boss's own round cap -- raised to match max_rounds above. See
    # start_fight/f_maxrounds for how each fight type picks its cap.
    variable boss_max_rounds 10

    # ---- Ambient auto-fights --------------------------------------------
    # Player-vs-player works through the open floor: bare !fight opens a
    # join window (see cmd_open), anyone (including the starter) answers
    # with "!fight join". This is the OTHER thing -- the bot keeping the
    # game alive on its own throughout the day when nobody's actively
    # starting a fight.
    #
    # Roughly $autofight_per_day times a day, per channel (checked once a
    # minute -- see check_for_autofight, same shape as homerunsmash.tcl's
    # pitch scheduling), the bot posts its own OPEN CALL: anyone can answer
    # with "!fight join" within $autofight_join_secs (2 minutes by
    # default). Nobody is auto-drafted into anything -- it's pure opt-in.
    # When the window closes:
    #   two joiners  -- matched against each other, real PvP
    #   one joiner   -- matched against the CPU sparring partner rather
    #                   than fighting nobody
    #   zero joiners -- the call just closes. Nobody wanted it, so nothing
    #                   fights and nothing is recorded -- see
    #                   open_call_resolve.
    # Every kind of fight this can produce -- pvp, or cpu (a real human vs
    # the sparring partner) -- always has at least one real human on one
    # side, and that human's stats are always recorded, same as a
    # manually-started fight.
    variable autofight_per_day   0
    variable autofight_join_secs 120

    # ---- Rate limiting -------------------------------------------------
    variable info_cooldown_secs      3
    variable action_cooldown_secs    2
    variable challenge_cooldown_secs 10
    variable admin_cooldown_secs     2
    variable help_cooldown_secs      5
    # Minimum gap between "you're not in a fight" replies to a stray private
    # move/auto/potion line. Those replies used to be unthrottled, so anyone
    # could make the bot NOTICE them once per line they sent and back up the
    # bot's server queue (delaying real fight output for everyone).
    variable nofight_notice_secs     10
    # Between boss fights, per fighter. The boss is meant to be available
    # "any time" -- this is only a flood guard, not a daily limit. Set 0 to
    # remove it entirely.
    variable boss_cooldown_secs      60

    # ---- Combat tables -------------------------------------------------
    # THE MATCHUP TABLE. Each guard stops exactly one attack. Change these
    # names and every message, help topic and validity check follows along.
    variable attacks  {jab punch kick uppercut}
    variable defenses {slip block check clinch}
    # guard -> the one attack it stops.
    # Every config array below is declared with `variable` (so it can never
    # resolve to a same-named global another script owns) and emptied before
    # it is refilled, so a key removed or renamed here doesn't survive a
    # .rehash as a stale entry.
    variable counters
    array unset counters *
    array set counters {
        slip   jab
        block  punch
        check  kick
        clinch uppercut
    }

    # attack -> {mindmg maxdmg counterdmg}
    # counterdmg is what YOU take when the guard reads you correctly. Note
    # it scales with the attack's payoff -- that tradeoff is the game.
    # Damage runs heavy on purpose: fights are meant to be over in a
    # handful of rounds, not a war of attrition.
    variable attack_stats
    array unset attack_stats *
    array set attack_stats {
        jab      {14 22 6}
        punch    {24 34 16}
        kick     {34 48 26}
        uppercut {46 66 40}
    }

    # WRONG-GUARD MULTIPLIER. Reading the attack outright (the exact
    # counter above) always wins -- that's untouched. But guessing wrong
    # isn't all the same kind of wrong: guarding SOMEWHAT in the right
    # family still takes a bit off; guarding somewhere that leaves you
    # worse off costs extra. "$attack,$guard" -> damage multiplier, applied
    # after mindmg/maxdmg/crit, for every wrong-guard hit. Any combo not
    # listed defaults to 1.0 (see combo_mult_for). The four exact-counter
    # combos (slip/jab, block/punch, check/kick, clinch/uppercut) are never
    # looked up here -- they're already fully handled as "blocked".
    #
    # WARNING -- do NOT put ";# comment" text inside the braces below. A
    # braced word is parsed as a LIST, not as commands, so ";#" is just
    # another list element: every comment word silently became a key or a
    # value, which shifted the real pairs out of alignment (kick,block lost
    # its 0.85 entirely and fell back to 1.0, and ~50 junk keys like
    # "extend," -> "the" were created). Keep the annotations out here where
    # they are genuine comments.
    #
    #   jab,block      block still eats a lot of a jab's sting
    #   jab,check      checking a kick that never came leaves you square
    #   jab,clinch     already in close, the poke has nowhere to land
    #   punch,slip     built for a jab's snap, not a punch's weight
    #   punch,clinch   no room to extend, the punch loses its leverage
    #   kick,slip      head movement doesn't stop a leg
    #   kick,block     arms still catch some of it
    #   kick,clinch    too close to land a real kick at all
    #   uppercut,slip  ducking under still takes some heat off
    #   uppercut,block guard eats a good chunk of the upward shot
    #   uppercut,check leaning down to check a kick, chin wide open
    #
    variable combo_mult
    array unset combo_mult *
    array set combo_mult {
        jab,block      0.80
        jab,check      1.15
        jab,clinch     0.85

        punch,slip     1.15
        punch,check    1.00
        punch,clinch   0.75

        kick,slip      1.20
        kick,block     0.85
        kick,clinch    0.60

        uppercut,slip  0.85
        uppercut,block 0.80
        uppercut,check 1.20
    }

    # Flat % chance any attack simply misses, before guards are considered.
    # Gear (trunks -- the speed track, see gear_effect_type/gear_modifiers)
    # and character level both shave this, floored at $miss_floor.
    variable base_miss_chance 8
    variable miss_floor       2
    # SPEED -- trunks' track. Barely moves on its own: a small flat rate at
    # Rookie, a small flat add per tier after that (not the shared
    # gear_pct_per_tier ladder every other track uses -- speed is
    # deliberately its own, much shallower, scale). Feeds miss_chance_for as
    # a straight subtraction, same units as base_miss_chance.
    variable gear_speed_base     1.0   ;# % at Rookie (tier 1)
    variable gear_speed_per_tier 0.5   ;# % added per tier above Rookie
    # Character level also nudges speed up, same tiny scale as the gear
    # side -- "does not go up much" by design.
    variable speed_per_level     0.050
    # Flat % chance of a critical hit (damage x $crit_mult). Gear adds to it.
    variable base_crit_chance 5
    variable crit_mult        1.5
    # SUPER HITS -- a rarer, bigger cousin of a crit. Checked first, so a
    # super and a regular crit never both land on the same swing. Gear
    # feeds this too (see supercrit_chance_for) -- wraps aren't just a crit
    # slot, they're your shot at the big one.
    variable base_supercrit_chance 6
    variable supercrit_mult         2.2

    # ---- Levels / XP ---------------------------------------------------
    # Character level is capped at 50 (raised from 30) -- was uncapped
    # before that. Past this, add_xp stops handing out further levels (and
    # stops banking XP entirely -- see add_xp); gear is the only
    # progression left at that point. This is also why botboss (a fixed
    # level 100 -- see botboss_level below) is a genuine fight even for a
    # maxed-out character: no amount of levelling ever closes that
    # 50-level gap on its own (at the level 50 cap; 75 levels at the
    # botboss_min_char_level floor of 25) -- gear (Legendary's atk/dmg-
    # reduction edge, or the Artifact's flat damage reduction) is what has
    # to make up the difference. Neither grants outright immunity any more.
    variable player_level_cap 50
    variable base_hp        100
    variable hp_per_level   15
    # Flat damage added per level above 1 -- this is a fighter's raw
    # strength. It stacks with gear's atk bonus, so levelling up and gearing
    # up both push the same number.
    variable power_per_level 4
    # FEATURE 5 -- levelling used to only touch HP/attack power, leaving
    # crit/super-hit odds and defense as purely gear tracks. Small,
    # deliberately modest per-level bumps to those two now too, so every
    # level feels like real, all-round progress rather than just two of
    # the four stat tracks -- see crit_chance_for/supercrit_chance_for
    # (crit_per_level) and resolve_attack (def_per_level).
    variable crit_per_level  0.15  ;# % added to crit AND super-hit chance per level
    variable def_per_level   0.3   ;# flat damage soaked per level, real players only
    # XP for the next level = xp_base + (level-1) * xp_slope
    variable xp_base   100
    variable xp_slope  75
    # XP payouts.
    variable xp_win_base     40   ;# + 5 per opponent level -- also what a cpu win pays (falls into the "default" case in end_fight)
    variable xp_loss         10   ;# showing up still teaches you something
    variable xp_boss_base    2500  ;# flat XP for a boss win, no per-level scaling

    # ---- Money ---------------------------------------------------------
    # Payout per completed battle -- FEATURE 13: every outcome pays now. A
    # win gets the full base payout + money_win_bonus; a draw gets half of
    # that win amount; a loss gets half of the draw amount (a quarter of
    # the win amount) -- see end_fight. Normal payouts scale by +$25 for
    # every character level above L1. Regular boss starts at $500. Botboss
    # is deliberately excluded from the level scaling and sponsor bonus
    # system, but still follows the same win/draw/loss split off its own
    # flat base. Forfeiting is its own separate mechanic, not a plain
    # loss -- it still pays $0 by default; see money_on_forfeit to turn
    # that back on.
    variable money_cpu        25      ;# !fight cpu -- base payout at L1
    variable money_boss       500     ;# !fight boss -- base payout at L1
    variable money_pvp        50      ;# player vs player -- base payout at L1
    variable money_botboss    100000  ;# !fight botboss -- unchanged; sponsor bonus excluded
    variable money_per_level  25      ;# every level above L1 adds $25 to normal payouts
    # Boss payout scales off the BOSS's own level (not the player's), at a
    # steeper $50/level -- see money_for_type/end_fight.
    variable money_boss_per_level 50
    # Flat cash added on top of the base payout for an outright WIN only
    # (draw/loss still split off the base payout alone -- see end_fight).
    # 0 by default -- this was documented above but never actually declared
    # here, which meant every single end_fight call threw "no such
    # variable" the moment it tried to read $money_win_bonus, aborting
    # BEFORE the win/loss/draw payout message ever printed and BEFORE
    # clear_fight/save_data ran. That's what left a finished fight
    # permanently "stuck active" -- no payout shown, channel/PM still
    # locked, "!fight status" frozen on the last HP snapshot, and a later
    # rehash refusing to reload fight.db because it looked like a fight was
    # still running. Declaring it here is the actual fix for all of that.
    variable money_win_bonus 0
    # A full, matching 6-slot Elite-or-better gear set doubles every cash
    # prize that fighter earns from a completed fight -- base payout
    # (win/draw/loss alike) AND any sponsor/scout bonus. See
    # has_full_elite_gear/end_fight. Botboss's flat payout is included too;
    # only its sponsor bonus stays excluded (unchanged, separate rule).
    variable gear_elite_cash_mult 2.0
    # ANY single Legendary-tier slot triples the same cash prize instead --
    # full matching set or not, and this takes priority over (does not
    # stack with) gear_elite_cash_mult above. See has_any_legendary_gear/
    # end_fight.
    variable gear_legendary_cash_mult 3.0
    variable sponsor_bonus_min 25     ;# guaranteed sponsor bonus on every normal win
    variable sponsor_bonus_max 250
    variable sponsor_scout_chance 0.25 ;# percent chance (1 in 400) of the $5,000 scout bonus
    variable sponsor_scout_bonus 5000
    variable money_on_forfeit 0
    # FEATURE 7 -- a real, purchasable item: one full heal (HP set to max)
    # for the fighter's current fight. Priced between a boss payout and an
    # Elite gear tier -- meaningful, not a rounding error. See cmd_buy's
    # "potion" branch, ppotions(idkey), and cmd_potion.
    variable potion_cost 50
    # Minimum seconds between potion uses per fighter (FEATURE 7 cooldown).
    variable potion_cooldown_secs 60

    # Which money_* variable pays out for a given fight type -- keeps
    # end_fight/cmd_forfeit/the coinflip result all reading one place.
    proc money_for_type {type {level 1}} {
        variable money_cpu
        variable money_boss
        variable money_pvp
        variable money_botboss
        variable money_per_level
        variable money_boss_per_level
        switch -- $type {
            cpu     { set base $money_cpu }
            boss    { set base $money_boss }
            botboss { set base $money_botboss }
            default { set base $money_pvp }
        }
        # Botboss is intentionally excluded from level-scaled normal payouts.
        if {$type eq "botboss"} { return $base }
        if {$level < 1} { set level 1 }
        set per [expr {$type eq "boss" ? $money_boss_per_level : $money_per_level}]
        return [expr {$base + (($level - 1) * $per)}]
    }

    # Every normal win gets a sponsor bonus. A very rare scout roll upgrades
    # that bonus to $5,000. Botboss wins never receive either sponsor bonus.
    # Boss wins get double the sponsor bonus (both the normal range and the
    # scout jackpot) -- a boss win is meant to feel like a bigger payday
    # than a routine cpu/PvP win, on top of its own higher base payout.
    # Returns {bonus kind}, where kind is normal/scouted.
    proc sponsor_bonus {type} {
        variable sponsor_bonus_min
        variable sponsor_bonus_max
        variable sponsor_scout_chance
        variable sponsor_scout_bonus
        if {$type eq "botboss"} { return {0 none} }
        set mult [expr {$type eq "boss" ? 2 : 1}]
        if {[::fight::rrange 1 10000] <= int($sponsor_scout_chance * 100)} {
            return [list [expr {$sponsor_scout_bonus * $mult}] scouted]
        }
        return [list [expr {[::fight::rrange $sponsor_bonus_min $sponsor_bonus_max] * $mult}] normal]
    }

    # ---- CPU sparring partner -------------------------------------------
    # The CPU is meant to be an easy, reliable way to grind cash for gear --
    # not a real test. It fights BELOW your level, swings mostly light
    # attacks, and barely reads you at all.
    # FEATURE 6 -- was a flat 2 levels below; now pick_weaker_cpu rolls
    # cpu_level_delta..cpu_level_delta+1 fresh each sparring match, so the
    # gap between you and the CPU varies a little fight to fight instead of
    # being perfectly predictable. cpu_level_delta itself stays as the
    # floor of that range and as pick_weaker_cpu's own fallback delta.
    variable cpu_level_delta   2     ;# levels below you (floored at cpu_min_level)
    variable cpu_min_level     1
    # HP never regenerates mid-fight -- it only goes down from damage or
    # back to full via a health potion (see use_potion). Every fight starts
    # both sides at full max_hp (see start_fight).
    variable cpu_aggr          0.20  ;# low = mostly jabs/punches, rarely a bomb
    variable cpu_read_pct      15    ;# rarely guards what you're actually throwing
    # Innate defense (no gear, doesn't scale with anything but its own
    # level) -- the CPU barely mitigates anything. See boss_def_per_level
    # for the contrast.
    variable cpu_def_per_level 0.4
    # All-around CPU nerf: every stat that matters in a !fight cpu bout --
    # HP, its own attack damage, its innate defense, and its crit/supercrit
    # chance -- is scaled by this (20% weaker at the 0.80 default). Stacks
    # with cpu_lowbie_stat_mult below for a level 1-2 challenger's already-
    # weakened matchup. Scoped to cpu only: boss and botboss untouched.
    variable cpu_stat_mult     0.80
    # FEATURE 11 -- a brand-new character (level 1-2) fighting !fight cpu
    # is still up against a full-stat CPU built off pick_weaker_cpu's
    # normal delta, which can be a rough start. When the HUMAN challenger
    # is at or below cpu_lowbie_max_level, every CPU stat that matters in
    # combat -- its HP, its own attack damage, and its innate defense --
    # is cut by cpu_lowbie_stat_mult (30% weaker at the 0.70 default).
    # Scoped to cmd_cpu/resolve_attack only: boss and botboss are
    # untouched, and it never touches the human side's own stats.
    variable cpu_lowbie_max_level  2
    variable cpu_lowbie_stat_mult  0.70
    # Flavor names for !fight cpu opponents -- always mixed into the pool
    # alongside any real registered players sitting at the matched level
    # (see pick_weaker_cpu), so you don't keep drawing the same one or two
    # low-level regulars every time. Falls back to this pool alone when no
    # real player matches.
    variable cpu_names {
        "Sparring Rookie" "Jab Happy Jerry" "Glass Jaw Gary" "Wobbly Wade"
        "Novice Nico" "Punchbag Pete" "Rusty Randy" "Green Gil"
        "Tumbling Tommy" "Sucker Punch Sal" "Clumsy Clyde" "Rookie Rhonda"
        "Windmill Wendy" "Shaky Shane" "Fresh Meat Freddy" "Lil' Lefty"
    }

    # ---- Boss ----------------------------------------------------------
    # Boss level = your level + a rolled offset (minimum boss_min_level), so
    # it's always a step up and always worth fighting, and not a perfectly
    # predictable one. Most fights it's a couple levels above you
    # (boss_level_offset_min..boss_level_offset_typical_max); occasionally
    # (boss_level_offset_high_pct% of the time) it rolls up as far as
    # boss_level_offset_max instead, for a fight noticeably tougher than
    # usual -- see boss_level_for. Meant to be a real fight -- hard, not
    # unfair. Its innate defense is real (see boss_def_per_level) but
    # nowhere near what mouthguard+headgear can eventually outscale, so
    # gearing up visibly makes the boss easier over time rather than the
    # fight just staying a coin flip forever -- any fighter can damage it,
    # gear just decides how much of a fight it puts up back.
    variable boss_level_offset_min          2
    variable boss_level_offset_typical_max  3
    variable boss_level_offset_max          5
    variable boss_level_offset_high_pct     15  ;# % chance of the 4-5 roll
    variable boss_min_level     3
    variable boss_hp_base       120
    variable boss_hp_per_level  18
    variable boss_aggr          0.55
    variable boss_read_pct      40
    # Innate defense per boss level -- damage taken off every hit you land,
    # before your own atk gear (gloves/boots) is added into the swing. No
    # gear of its own, no scaling beyond level -- purely there to make raw
    # strength matter and to give a geared-up player something concrete to
    # feel themselves overcome.
    variable boss_def_per_level 2.0
    # All-around boss nerf: HP, its own attack damage, its innate defense,
    # and its crit/supercrit chance were scaled by this (20% weaker at the
    # old 0.80 default). Now set to 1.0 -- no reduction -- so the boss
    # fights at full, unnerfed stats. Scoped to boss only: cpu
    # (cpu_stat_mult) and botboss are untouched.
    variable boss_stat_mult     1.0
    # Counter-scaling for the OTHER direction: if the human fighting the
    # boss has ANY single Legendary-tier gear slot equipped (full matching
    # set or not -- see has_any_legendary_gear, which a full 6-slot
    # Legendary set trivially satisfies too), the boss's own HP, attack
    # damage, innate defense, and crit/supercrit chance are all boosted by
    # this on top of boss_stat_mult (30% stronger at the 1.3 default) --
    # so a player who's picked up Legendary gear, full set or not, still
    # finds the boss a real fight rather than a walkover. No gear grants
    # boss immunity any more (see the FEATURE 9 removal above), so this
    # applies and matters for every Legendary-geared fighter, not just a
    # partial loadout. Owning the Artifact by itself (no Legendary slots)
    # doesn't trigger this -- it gets its own flat damage reduction
    # (artifact_dmg_reduction) instead, applied afterward regardless.
    variable boss_legendary_stat_mult 1.3
    variable boss_names {
        "Iron Mikey" "The Warehouse" "Concrete Carl" "Big Sleep"
        "The Undertoad" "Granite Gus" "Mad Dog Malloy" "The Silo"
    }

    # ---- The bot (the ultimate fight -- "!fight botboss") --
    # Not a generated boss -- this IS $::botnick, the bot running the
    # script, playing itself. One fixed, always-available fight, gated on
    # BOTH character level AND gear -- hard and binary, no partial-credit
    # coin flip:
    #   below botboss_min_char_level (character level)
    #                                  -- refused outright regardless of
    #                                     gear -- see cmd_botboss.
    #   below full Legendary (every slot)
    #                                  -- refused outright, no fight happens,
    #                                     no matter how close (full Elite
    #                                     included, and owning the Artifact
    #                                     does NOT substitute -- see
    #                                     cmd_botboss, which tests
    #                                     overall_gear_tier alone).
    #   character level >= botboss_min_char_level AND
    #   full Legendary (every slot)
    #                                  -- the fight happens: a genuine fight
    #                                     through the normal combat engine.
    #                                     Meant to be tough but winnable --
    #                                     NOT a guaranteed win, real skill
    #                                     (move/counter choices) required.
    #                                     Full Legendary specifically gets
    #                                     two matched bonuses ONLY in this
    #                                     fight: +25% attack power thrown at
    #                                     botboss, and 25% off every hit it
    #                                     lands back (see
    #                                     botboss_legendary_dmg_reduction
    #                                     and the atk bump in
    #                                     resolve_attack) -- this is what
    #                                     makes full Legendary actually
    #                                     beatable against a fixed
    #                                     level-100 botboss starting from
    #                                     level $botboss_min_char_level.
    #   owning the Artifact
    #                                  -- does NOT unlock the fight (it is
    #                                     not a substitute for the gear
    #                                     gate) and grants NO damage
    #                                     immunity here or anywhere
    #                                     else. What it does: cuts a flat
    #                                     percentage (artifact_dmg_reduction,
    #                                     30% by default) off every hit
    #                                     botboss lands, stacking with the
    #                                     Legendary reduction above if the
    #                                     fighter has both. Not a guaranteed
    #                                     win.
    # See ::fight::overall_gear_tier -- the gate is your WORST-equipped slot,
    # not your best, so it can't be cheesed by maxing one slot. Owning the
    # Artifact does NOT substitute for full Legendary at this gate any more.
    # These numbers are tuned assuming the fighter facing them is in FULL
    # Legendary gear (the minimum to even reach this fight) -- and Legendary
    # carries its own extra gear_legendary_bonus_mult on top of the normal
    # tier scaling. The target feel is a real fight: a fully-Legendary
    # fighter should win more often than not, but losing has to stay a
    # genuine possibility -- not easy, not a wall.
    # Character-level floor for even ATTEMPTING !fight botboss, on top of
    # the gear gate above -- gear alone used to be enough, but full
    # Legendary gear is money-gated only (buyable the moment you
    # can afford it, at any level), and the Artifact is a drop that can land
    # for anyone regardless of level, so this stops a low-level fighter from
    # walking in on money alone. 25 -- NOT the same as player_level_cap
    # (50) -- is deliberately still short of the cap: botboss opens up
    # partway through the grind, not only once it's finished, but it's
    # still a real fight at 25 thanks to the fixed level-100 opponent (see
    # botboss_level below).
    variable botboss_min_char_level 25
    # botboss's own combat level is FIXED at 100, not derived from the
    # challenger's level -- even a fighter right at the botboss_min_char_level
    # floor (25) is fighting 75 levels up, and even a maxed-out level-50
    # character is still 50 levels short. That permanent gap is deliberate:
    # it's what makes the fight genuinely hard at every eligible level, and
    # it's the whole reason full Legendary's matched +25% atk / -25%
    # incoming-damage edge (see resolve_attack /
    # botboss_legendary_dmg_reduction) exists -- without it, a fixed
    # level-100 opponent would be out of reach for anyone who doesn't own
    # the Artifact.
    variable botboss_level          100
    # HP pulled back down (was 180/18, then pushed to 260/26 -- ~2860 at
    # level 100 -- but that dragged real fights out to the 20-round bell
    # for a draw instead of a real finish). Now BELOW the original: 130/13
    # (~1430 at level 100), so the offense buffs below (aggr/read_pct/def/
    # crit/supercrit) can actually decide the fight within a normal number
    # of rounds instead of both sides just grinding for 20 rounds. Toughness
    # now comes entirely from hitting harder and blocking better, not from
    # a bigger health bar to chew through.
    variable botboss_hp_base       130
    variable botboss_hp_per_level  13
    # Bumped up a SECOND time -- 0.50/30 -> 0.65/45 wasn't enough (real
    # fights were still landing comfortable wins), so pushed further still.
    # botboss now throws its bigger, harder-hitting attacks most of the
    # time (aggr) AND reads/blocks the challenger's attack correctly more
    # than half the time (read_pct), landing far more counters.
    variable botboss_aggr          0.80
    variable botboss_read_pct      60
    # Innate defense per level -- also raised a second time (1.8 -> 2.5).
    # Legendary strength (gloves + boots, with its extra magical bonus)
    # has to work harder to get through this now; it's real resistance,
    # not a speed bump.
    variable botboss_def_per_level 2.5
    # Flat speed FOR BOTBOSS'S OWN SWINGS specifically -- fed straight into
    # miss_chance_for the same way a player's trunks speed would be, so
    # botboss's attacks whiff far less often than a plain cpu/boss's
    # (which get 0 speed, no gear record). Not a gear value and not
    # affected by anything a player buys -- purely botboss's own stat.
    variable botboss_speed_pct     75.0
    # Flat crit/super-hit chance FOR BOTBOSS'S OWN SWINGS specifically --
    # not the generic crit_chance_for/supercrit_chance_for a cpu/boss uses
    # (which floor out near 0 with no gear or level bonus of their own).
    # Without this, a full-Legendary player's own crit/super-hit odds (from
    # wraps' gear bonus, capped near the game's 75%/40% ceilings) land on
    # the large majority of swings while botboss barely ever crits back --
    # simulation showed that asymmetry alone pushed full-Legendary win rates
    # to 80-90%, well past "hard but beatable." These were originally tuned
    # by simulation to land a full-Legendary L25 challenger around 60-65%
    # and a level-30 challenger around 75%, but were bumped up further
    # (here and via botboss_aggr/read_pct above) after real fights kept
    # landing lopsided wins even against a full-Legendary+Artifact
    # challenger -- so treat those percentages as stale, on the low side of
    # what actually plays out now; the fight is meant to be noticeably
    # tougher than that baseline. Owning the Artifact doesn't ignore any of
    # this -- it just adds its own flat percentage reduction
    # (artifact_dmg_reduction) on top of whatever crit/miss/damage math
    # plays out here.
    # Raised a SECOND time (30/20 -> 42/30 -> this) -- still not tough
    # enough, real fights kept ending in a comfortable KO for the
    # challenger even with the round-1 buffs live. Pushed further alongside
    # the HP/aggr/read_pct/def bumps above.
    variable botboss_crit_chance      55
    variable botboss_supercrit_chance 50
    # SUPERBLOW -- a flat, separate roll checked on every swing botboss
    # itself throws (see resolve_attack): a chance for it to be an instant
    # kill, full stop. This is deliberately NOT folded into
    # botboss_supercrit_chance above -- crit/super-hit are damage
    # multipliers that still go through the guard/counter read, gear
    # defense, and every damage-reduction knob in the game (full Legendary,
    # the Artifact); superblow skips all of that mitigation machinery
    # (guard/counter read, gear defense, full Legendary's damage cut, the
    # Artifact's flat damage cut, it cannot miss). It's checked before the
    # counter-immunity pick, before the miss roll, before anything -- an
    # Artifact owner's permanent immunity pick doesn't stop it either. The
    # ONE thing that DOES move the underlying percentage itself is the
    # Artifact's own separate odds table just below
    # (botboss_superblow_bands_artifact) -- that's a cut to the odds before
    # the roll, not mitigation of a landed hit, so it doesn't contradict "no
    # matter what" once it lands. See the comment on the check itself in
    # resolve_attack, and the matching short-circuit in resolve_round that
    # skips apply_dmg_reduction for whichever side this rolls against.
    #
    # The odds are banded by the CHALLENGER's character level (not
    # botboss's own fixed level 100) -- every 5-level band from
    # botboss_min_char_level (25) up to player_level_cap (50) gets its own
    # flat percentage, looked up by botboss_superblow_chance_for below.
    # {minlvl maxlvl pct} rows, checked in order; must fully cover
    # 25-50 with no gaps since that's the only range a challenger can ever
    # be in when botboss is even swinging at them.
    variable botboss_superblow_bands {
        {25 30 40}
        {31 35 30}
        {36 40 20}
        {41 45 10}
        {46 50 2.5}
    }
    # Owning the Artifact swaps in THIS table instead of the one above --
    # same {minlvl maxlvl} bands, lower flat percentages, looked up the same
    # way by botboss_superblow_chance_for. Not a formula/discount off the
    # base table -- a separate, explicitly-tuned number per band, so each
    # row can be set independently of the others. 46-50 is a flat 0: an
    # Artifact owner at the level cap is fully safe from superblow.
    variable botboss_superblow_bands_artifact {
        {25 30 30}
        {31 35 20}
        {36 40 10}
        {41 45 5}
        {46 50 0}
    }
    # FEATURE 10 -- the full-Legendary botboss edge (+atk / dmg reduction)
    # used to be a flat 25%/25% for anyone from botboss_min_char_level (25)
    # all the way to the (then) level cap of 30, so a level-25 challenger
    # and a level-30 challenger fought botboss on identical terms despite
    # the 5-level gap between them. These per-level knobs let that edge
    # climb for every level earned past 25 -- but the _base/_per_level/_max
    # numbers below were tuned around that original 5-level window (25-30)
    # and hit their _max caps exactly at level 30. Player_level_cap is now
    # 50, but this specific edge does NOT keep growing past level 30 --
    # levels 31-50 give no further atk/dmg-reduction bonus here (though
    # they still add flat power/HP everywhere else via power_per_level).
    # If the extra 20 levels should keep paying off at the botboss table
    # too, these _per_level/_max numbers need re-tuning to spread the climb
    # across the full 25-50 range instead of just 25-30. Only botboss is
    # touched -- cpu/boss/PvP odds are untouched by this whole block.
    variable botboss_legendary_atk_bonus_base       0.25
    variable botboss_legendary_atk_bonus_per_level  0.04
    variable botboss_legendary_atk_bonus_max        0.45
    variable botboss_legendary_dmg_reduction_base      0.25
    variable botboss_legendary_dmg_reduction_per_level 0.03
    variable botboss_legendary_dmg_reduction_max       0.40
    # This fight is meant to be a real slugfest, not a quick draw -- give
    # it far more rounds than a normal cpu/PvP fight's 10-round cap before
    # the bell calls it (see f_maxrounds / resolve_round).
    variable botboss_max_rounds    20
    # Minimum gap between attempts, per fighter -- this is the flagship
    # fight, not something to spam.
    variable botboss_cooldown_secs 300
    variable xp_botboss_base       5000  ;# flat -- beating $::botnick is its own reward

    # ---- Gear ----------------------------------------------------------
    # Six slots, one shared price ladder, FIVE purchasable NAMED tiers --
    # Rookie, Beginner, Veteran, Elite, Legendary (see gear_tier_names) --
    # per slot. The Artifact sits above that ladder, not a sixth per-slot
    # tier -- a player either owns their own copy or doesn't (never
    # purchasable, see the Artifact block below; every player has an
    # independent shot at their own, not a single shared item). Every slot
    # is straight-up buyable the moment
    # you have the cash, at any character level -- there's no separate
    # level requirement to buy any of it, just the climbing price. Elite
    # and Legendary are the deliberate grind (see the cost jump below);
    # Legendary is what the botboss fight actually requires (gear-wise; it
    # also has its own character-level floor, see botboss_min_char_level
    # above). THE LADDER IS OPEN-ENDED: lappend one more price (and one
    # more name) to add a tier -- gear_tier/gear_next_cost/the shop listing
    # all read [llength $gear_tier_costs], so nothing else needs to change.
    variable gear_slots      {gloves boots wraps mouthguard headgear trunks}
    variable gear_tier_names {Rookie Beginner Veteran Elite Legendary}
    variable gear_tier_costs {100 400 1200 5000 20000}

    # What each slot does, per tier (cumulative -- tier 3 is +15%, before
    # the doubling noted below). Five tracks now, and every slot belongs to
    # exactly one of atk/crit/def/hp (trunks ALSO separately drives speed,
    # see gear_speed_base/gear_speed_per_tier and gear_modifiers -- speed
    # isn't in this map, it's computed straight off trunks' own tier):
    #   atk   ("strength") -- % MORE damage on your attacks
    #   crit  ("power")    -- % added to your crit AND super-hit chance
    #   def   ("defense")  -- % LESS damage taken from hits (capped, see
    #                         resolve_attack)
    #   hp    ("hp")       -- % MORE max HP
    #   speed ("speed")    -- % LESS chance your own attacks miss (see
    #                         miss_chance_for) -- trunks only, its own
    #                         shallow scale, not part of this per-tier map
    # atk and def each get contributions from TWO slots (gloves+boots,
    # mouthguard+headgear) which is what makes them read as double a single
    # slot's tier%. crit and hp only ever have ONE slot on their track
    # (wraps, trunks) so gear_modifiers doubles their per-slot pct
    # (gear_solo_track_mult) to land at the same headline number -- e.g. all
    # six slots at Veteran reads +30% strength, +30% power, -30% defense,
    # +30% hp, matching across the board. Split so no one slot -- or one
    # track -- is the only thing worth buying. See gear_effect_label for the
    # display names used in !fight shop / !fight gear.
    variable gear_effect_type
    array unset gear_effect_type *
    array set gear_effect_type {
        gloves     atk
        boots      atk
        wraps      crit
        mouthguard def
        headgear   def
        trunks     hp
    }
    # crit and hp are single-slot tracks (wraps, trunks) -- doubled so they
    # land at the same +30%-at-Veteran headline as the two-slot atk/def
    # tracks instead of half of it.
    variable gear_solo_track_mult 2.0
    # Player-facing name for each track -- "strength"/"power"/"defense"/"hp"
    # read better in the shop than the internal atk/crit/def/hp keys.
    variable gear_effect_label
    array unset gear_effect_label *
    array set gear_effect_label {
        atk   strength
        crit  power
        def   defense
        hp    hp
        speed speed
    }
    # SET-BONUS ONLY: a single piece of gear does nothing by itself. The
    # bonus only pays out once ALL SIX slots share the same tier -- a full,
    # matching set (see gear_modifiers's set_tier check). A complete set is
    # worth a flat 5% per tier -- Rookie +5%, Beginner +10%, Veteran +15%,
    # Elite +20%, Legendary +25% -- applied to whichever combat quantity
    # each slot's track governs (see gear_effect_type/gear_modifiers):
    # strength (gloves/boots) multiplies damage dealt, power (wraps) adds
    # straight percentage points to crit/super-hit chance, defense
    # (mouthguard/headgear) multiplies down incoming damage, hp (trunks)
    # multiplies max HP. Two slots on the same track (gloves+boots,
    # mouthguard+headgear) still add their percentages together once the
    # set is complete -- see gear_modifiers. Any mismatch across the 6
    # slots (different tiers, or an empty slot) zeroes ALL four tracks
    # until they're brought back in line. BEFORE the Legendary magic
    # multiplier (gear_legendary_bonus_mult, applied in gear_modifiers), a
    # maxed set-slot is +25%; after it, +30% (1.5x Elite's +20%).
    variable gear_pct_per_tier 5.0
    # Legendary (the TOP tier -- last entry in gear_tier_names) still gets
    # an extra multiplier on top of its normal tier*per_tier amount, on
    # EVERY track (extra damage, extra power/crit, extra defense, extra
    # HP) -- see gear_modifiers -- but deliberately reined in to keep the
    # gap over Elite fair rather than lopsided: 1.2 lands a full Legendary
    # set at exactly 1.5x what a full Elite set gives (30% vs 20% per
    # track), not the wide multi-x gap earlier tuning had. The
    # counter-immunity perk (pimmune/cmd_immunity) now belongs to the
    # Artifact instead of Legendary gear -- see that CONFIG block below --
    # so Legendary's own payoff is purely this stat bump.
    variable gear_legendary_bonus_mult 1.2

    # ---- Artifact gear (FEATURE 8) --------------------------------------
    # The best gear in the game, not a per-slot tier and not purchasable at
    # any price. It is NOT a single item shared by the whole game -- EVERY
    # player independently rolls artifact_drop_pct% on every eligible win
    # (cpu/boss/pvp/botboss), so any number of fighters can each end up
    # owning their own copy; one player finding theirs has no effect on
    # anyone else's odds -- see ::fight::maybe_drop_artifact, called from
    # end_fight. Owning it ADDS a flat bonus ON TOP of a player's real,
    # actually-equipped gear stats (see gear_modifiers) rather than
    # replacing them, and isn't gated on what gear they actually have
    # equipped -- owning an Artifact is the sole requirement. The bonus is
    # a flat +artifact_stat_bonus_pct percentage points on EVERY track
    # (strength, power/crit, defense, hp, speed) -- NOT a multiple of a
    # full-Legendary loadout, just a straight +50 added on top of whatever
    # real gear already produces. partifact(idkey) (0/1) tracks ownership
    # -- one flag per player, not per slot; see ::fight::has_artifact.
    variable artifact_drop_pct  0.5   ;# % chance per eligible win, per player -- deliberately tiny
    variable artifact_min_level 20    ;# no Artifact drops before this character level, never before
    variable artifact_stat_bonus_pct 50.0   ;# flat +50 percentage points on every stat track
    # The Artifact does NOT make its owner immune to anything -- it cuts a
    # flat percentage off every hit that lands on them instead, win or
    # lose, against ANY opponent (cpu/boss/botboss/PvP alike). See
    # ::fight::artifact_dmg_reduction/apply_dmg_reduction. This stacks with
    # (is applied after) the separate, smaller botboss_legendary_dmg_reduction
    # that full Legendary gear gets against botboss specifically.
    variable artifact_dmg_reduction_pct 0.30

    # Flag needed for op-or-master admin commands (give/abort). merge, reset,
    # save and load are gated stricter -- bot master only.
}

# ============================================================================
#  DATA
# ============================================================================
#
#  Everything persistent is keyed by "idkey" -- see the IDENTITY / HARDENING
#  block in the header, and get_idkey below. A cpu/boss fighter has NO
#  idkey (it's always "") and is never given one, so it never touches any
#  of these arrays and never ends up in fight.db -- it exists only for the
#  duration of one fight, with its stats (level, HP, defense) computed on
#  the fly from the human it's fighting. Only real players persist.
#
#  pnick(idkey)  = most-recently-seen display nick
#  phost(idkey)  = most-recently-seen user@host  (ADMIN REFERENCE ONLY)
#  phosts(idkey) = short recent-host history     (ADMIN REFERENCE ONLY)
#  phand(idkey)  = the Eggdrop auth hand, if any
#  pmoney(idkey) = integer dollars
#  plevel(idkey) = integer, starts at 1, capped at player_level_cap (50)
#  pxp(idkey)    = XP toward the next level
#  pgear(idkey)  = one int per slot, order = $gear_slots
#  pstats(idkey) = {wins losses draws kos koed dmgdealt dmgtaken bosswins
#                   fights forfeits botbosswins}
#  ppotions(idkey)      = integer health potions on hand (FEATURE 7)
#  pbonus(idkey)        = lifetime sponsor/scout bonus cash awarded
#  pimmune(idkey)       = one attack name the fighter is permanently immune
#                         to, or "" if unset -- Artifact owners only (FEATURE 3)
#  partifact(idkey)     = 1 if this player owns their Artifact, else 0/unset
#                         (FEATURE 8)
#

# Declares $name as a ::fight namespace array, creating it empty only if it
# doesn't exist yet. A bare `array set name {}` inside namespace eval would
# write into a same-named GLOBAL array if another script happens to have one.
proc ::fight::declare_array {name} {
    upvar #0 ::fight::$name a
    if {![array exists a]} { array set a {} }
}

namespace eval fight {
    ::fight::declare_array pnick
    ::fight::declare_array phost
    ::fight::declare_array phosts
    ::fight::declare_array phand
    ::fight::declare_array pmoney
    ::fight::declare_array plevel
    ::fight::declare_array pxp
    ::fight::declare_array pgear
    ::fight::declare_array pstats
    ::fight::declare_array ppotions
    ;# Runtime-only (not saved to fight.db): last [clock seconds] a potion
    ;# was used, keyed by idkey -- enforces potion_cooldown_secs between uses.
    ::fight::declare_array potion_last_use
    ::fight::declare_array pbonus
    # idkey -> [clock seconds] of the last time ensure_fighter touched this
    # record (new fighter, WHOIS refresh, playing a command -- anything).
    # Not persisted to fight.db by design: on a fresh load every existing
    # record looks "just seen" rather than falsely idle, which just delays
    # the very first sweep by one idle-window instead of mass-wiping
    # everyone on a restart.
    ::fight::declare_array plastseen
    ::fight::declare_array pimmune
    ::fight::declare_array partifact
    # ---- Runtime-only fight state (never persisted; a restart drops any
    # fight in progress, which is the honest behaviour -- half a fight
    # can't be meaningfully resumed).
    #
    #   fightof(chan)   id of the fight running in this channel, if any
    #   f_chan(id)      channel
    #   f_type(id)      pvp | cpu | boss | botboss
    #   f_round(id)     round number, from 1
    #   f_maxrounds(id) round cap for THIS fight -- $max_rounds for cpu/pvp,
    #                   $boss_max_rounds for boss, $botboss_max_rounds for
    #                   botboss (the latter two meant to be a real
    #                   slugfest, not a quick draw)
    #   f_side(id,A|B)  idkey for a human/bot fighter, or "" for cpu/boss/botboss
    #   f_nick(id,A|B)  display name (a real nick, or the CPU/boss/botboss name)
    #   f_kind(id,A|B)  human | cpu | boss | botboss
    #   f_hp(id,A|B)    current HP
    #   f_max(id,A|B)   max HP
    #   f_move(id,A|B)  submitted {attack guard}, or "" if not in yet
    #   f_hist(id,A|B)  running count of attacks thrown, for the AI's read
    #   f_lvl(id,A|B)   level (a boss has its own)
    #   f_timer(id)     utimer ID for the round clock
    #   f_autopilot(id,A|B) 1 if this side is on autopilot (FEATURE 1) --
    #                   the AI submits for it every round until it's
    #                   toggled off or the fight ends; cleared in
    #                   clear_fight like every other per-side runtime key.
    #   infight(idkey)  id of the fight this identity is in (one at a time)
    # Guarded so a .rehash can't rewind it and hand a new fight an id an
    # older fight (or a still-pending timer for one) already used.
    variable fight_seq
    if {![info exists fight_seq]} { set fight_seq 0 }
    ::fight::declare_array fightof
    ::fight::declare_array f_chan
    ::fight::declare_array f_type
    ::fight::declare_array f_round
    ::fight::declare_array f_maxrounds
    ::fight::declare_array f_cpu_lowbie
    ::fight::declare_array f_side
    ::fight::declare_array f_nick
    ::fight::declare_array f_kind
    ::fight::declare_array f_hp
    ::fight::declare_array f_max
    ::fight::declare_array f_move
    ::fight::declare_array f_hist
    ::fight::declare_array f_lvl
    ::fight::declare_array f_timer
    ::fight::declare_array f_autopilot
    ::fight::declare_array infight
    #   opencall(chan)      list of {idkey nick} pairs, in the order they
    #                       typed "!fight join" -- see check_for_autofight.
    #   opencalltimer(chan) utimer ID for the join window
    ::fight::declare_array opencall
    ::fight::declare_array opencalltimer
    # Per-identity command cooldowns. Reset on restart.
    ::fight::declare_array last_action_at
    # ---- NickServ registration cache (runtime only, reset on restart) --
    #   nsauth(lnick)      {yes|no checked_at} -- last WHOIS result
    #   nspending(lnick)   list of {nick uhost hand chan text} run_trigger
    #                      calls queued while a WHOIS for lnick is in
    #                      flight -- replayed (or refused) once it answers
    #   nspendingtimer(lnick) utimer ID for the WHOIS-reply timeout
    #   nswhois_seen(lnick)   1 once THIS round's 330 account line has
    #                      been seen, checked when the matching 318
    #                      (end of WHOIS) arrives -- see raw_whois_*
    ::fight::declare_array nsauth
    ::fight::declare_array nspending
    ::fight::declare_array nspendingtimer
    ::fight::declare_array nswhois_seen
}

# ============================================================================
#  SMALL HELPERS
# ============================================================================

proc ::fight::clamp {v lo hi} {
    if {$v < $lo} { return $lo }
    if {$v > $hi} { return $hi }
    return $v
}

proc ::fight::rrange {lo hi} {
    # Guard an inverted range. With hi < lo the original expression produced
    # a NEGATIVE span and could return a value below $lo -- e.g. an admin
    # setting sponsor_bonus_max under sponsor_bonus_min, or any future
    # caller whose two bounds cross, would silently start handing out
    # negative cash/damage/indices instead of failing. [lindex $list -1]
    # returns empty, so a bad index here would surface much later as an
    # empty attack or guard name.
    if {$hi <= $lo} { return $lo }
    return [expr {$lo + int(rand() * ($hi - $lo + 1))}]
}

# Looks up $combo_mult, defaulting to 1.0 for any attack/guard pair not
# listed there (kept as a proc rather than inlined so a missing/typo'd key
# can never throw mid-fight -- it just does nothing instead).
proc ::fight::combo_mult_for {attack guard} {
    variable combo_mult
    set key "$attack,$guard"
    if {[info exists combo_mult($key)]} { return $combo_mult($key) }
    return 1.0
}

# Strips control bytes (line-injection / fake-formatting protection) and
# caps length before any user-supplied string is echoed back.
#
# The only bytes that can actually inject a second IRC command are CR and
# LF, plus NUL. Everything else below 0x20 is cosmetic. The original version
# dropped EVERY byte under 0x20, which also silently deleted this script's
# own \002 bold markers -- so every "\002FIGHT!\002", every bolded name,
# every emphasised admin reply came out as plain text with the markers gone.
# $keepfmt (default 1, and what ::fight::say/send_help use) preserves the
# standard IRC formatting bytes and nothing else; pass 0 for a context where
# even formatting should be flattened.
proc ::fight::sanitize {text {maxlen 32} {keepfmt 1}} {
    # \x02 bold, \x03 colour, \x0f reset, \x16 reverse, \x1d italic,
    # \x1e strikethrough, \x1f underline.
    set allow [expr {$keepfmt ? "\x02\x03\x0f\x16\x1d\x1e\x1f" : ""}]
    set text [string map [list \r "" \n " " \t " " \x00 ""] $text]
    set out ""
    foreach ch [split $text ""] {
        scan $ch %c code
        if {($code < 0x20 || $code == 0x7F) && [string first $ch $allow] < 0} {
            continue
        }
        append out $ch
    }
    set out [string trim $out]
    if {[string length $out] > $maxlen} {
        set out [string range $out 0 [expr {$maxlen - 1}]]
    }
    return $out
}

# Splits an already-sanitized line into IRC-safe chunks on word boundaries.
# A raw PRIVMSG/NOTICE line is capped at 512 bytes INCLUDING the prefix,
# command and target, so the payload has to stay well under that. Several
# help topics and the whole !fight shop listing were single strings of
# 600-950 characters: the server silently truncated them mid-sentence (and
# ::fight::say's own 400-char cap chopped the rest), so players never saw
# the end of those lines. Everything long now goes out as multiple lines
# instead of one truncated one.
proc ::fight::wrap_lines {text {width 400}} {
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
        # A single word longer than the whole budget (shouldn't happen, but
        # a pasted URL or a hostile nick could do it) is hard-split rather
        # than allowed to blow the limit.
        while {[string length $cur] > $width} {
            lappend out [string range $cur 0 [expr {$width - 1}]]
            set cur [string range $cur $width end]
        }
    }
    if {$cur ne ""} { lappend out $cur }
    return $out
}

# Per-key cooldown, in memory only. $key must already name both the identity
# and the command group -- see RATE LIMITING in the header.
proc ::fight::cooldown_ok {key seconds} {
    variable last_action_at
    if {$seconds <= 0} { return 1 }
    set now [clock seconds]
    if {[info exists last_action_at($key)] &&
        $now - $last_action_at($key) < $seconds} {
        return 0
    }
    set last_action_at($key) $now
    return 1
}

# How long until $key's cooldown is up, 0 if it's ready now. Used to tell
# someone how long the boss is going to keep the door shut.
proc ::fight::cooldown_left {key seconds} {
    variable last_action_at
    if {$seconds <= 0} { return 0 }
    if {![info exists last_action_at($key)]} { return 0 }
    set left [expr {$seconds - ([clock seconds] - $last_action_at($key))}]
    if {$left < 0} { return 0 }
    return $left
}

proc ::fight::isadmin {hand chan} {
    if {[matchattr $hand n]} { return 1 }
    if {$chan ne "" && [matchattr $hand o|o $chan]} { return 1 }
    return 0
}

proc ::fight::ismaster {hand} {
    return [matchattr $hand n]
}

proc ::fight::channel_ok {chan} {
    return [::fight::chan_enabled $chan]
}

# ---------------------------------------------------------------------
# Per-channel on/off: resolver, disk persistence, and the "!fight chans"
# admin command. See CONFIG (chan_enabled_default/chan_bychan/chanfile)
# for the storage this reads and writes.
# ---------------------------------------------------------------------
proc ::fight::chan_enabled {chan} {
    variable chan_enabled_default
    variable chan_bychan
    set key [string tolower $chan]
    if {[info exists chan_bychan($key)]} { return $chan_bychan($key) }
    return $chan_enabled_default
}

proc ::fight::load_chans {} {
    variable chanfile
    variable chan_enabled_default
    variable chan_bychan
    if {![file exists $chanfile]} { return }
    if {[catch {::datadir::reader $chanfile} fd]} {
        putlog "fight.tcl: couldn't read $chanfile: $fd"
        return
    }
    while {[gets $fd line] >= 0} {
        if {[catch {llength $line} ll] || $ll != 2} { continue }
        lassign $line k v
        if {![string is boolean -strict $v]} { continue }
        set v [expr {$v ? 1 : 0}]
        if {$k eq "default"} {
            set chan_enabled_default $v
        } else {
            set chan_bychan([string tolower $k]) $v
        }
    }
    catch {close $fd}
}

proc ::fight::save_chans {} {
    variable chanfile
    variable chan_enabled_default
    variable chan_bychan
    # Atomic write, same temp-then-rename pattern as save_data below -- a
    # crash mid-save must never leave a half-written scoping file behind.
    set tmp ""
    if {[catch {::datadir::temp $chanfile tmp} fd]} {
        putlog "fight.tcl: couldn't write $tmp: $fd"
        return
    }
    # A failed write (disk full, etc.) must not be renamed over the good
    # file -- that would replace it with a truncated one.
    if {[catch {
        puts $fd [list default $chan_enabled_default]
        foreach k [array names chan_bychan] { puts $fd [list $k $chan_bychan($k)] }
        close $fd
    } err]} {
        catch {close $fd}
        catch {file delete -- $tmp}
        putlog "fight.tcl: couldn't write $tmp: $err"
        return
    }
    if {[catch {::datadir::commit $tmp $chanfile} err]} {
        catch {file delete -- $tmp}
        putlog "fight.tcl: couldn't replace $chanfile: $err"
    }
}

# "!fight chans [list|active] | enable|disable <#channel|default|*>" --
# dispatched from run_trigger BEFORE the channel_ok gate (see the top of
# that proc), so a disabled channel can never lock out the one command
# that can re-enable it. "active"/no-argument is read-only and open to
# anyone, same as dalnet.tcl's precedent. enable/disable on a single named
# channel needs only that channel's own op/master standing (::fight::isadmin,
# same gate !fight mode/!fight give use); "default" or "*" (every channel at
# once) needs a global bot master (::fight::ismaster), same distinction
# Duck_Hunt.tcl's bulk admin commands draw between a single-channel action
# and a bot-wide one.
proc ::fight::cmd_chans {nick uhost hand chan sub target} {
    variable chan_enabled_default
    variable chan_bychan
    set sub [string tolower [string trim $sub]]
    set tgt [string trim $target]

    if {$sub eq "" || $sub eq "list" || $sub eq "active"} {
        if {$tgt eq "*" || $tgt eq ""} {
            set on {}
            set off {}
            foreach c [channels] {
                if {[::fight::chan_enabled $c]} { lappend on $c } else { lappend off $c }
            }
            set on_str  [expr {[llength $on]  ? [join $on { }]  : "(none)"}]
            set off_str [expr {[llength $off] ? [join $off { }] : "(none)"}]
            ::fight::notice_private $nick "fight on: $on_str | off: $off_str | default: [expr {$chan_enabled_default ? {on} : {off}}]"
        } elseif {[string tolower $tgt] eq "default"} {
            ::fight::notice_private $nick "fight default (channels with no explicit setting): [expr {$chan_enabled_default ? {on} : {off}}]"
        } else {
            if {![validchan $tgt]} { ::fight::notice_private $nick "Not a known channel: $tgt"; return }
            ::fight::notice_private $nick "fight is [expr {[::fight::chan_enabled $tgt] ? {on} : {off}}] in $tgt."
        }
        return
    }

    if {$sub ne "enable" && $sub ne "disable"} {
        ::fight::notice_private $nick "Usage: !fight chans \[list | enable <#channel|default|*> | disable <#channel|*>\]"
        return
    }
    if {$tgt eq ""} { set tgt $chan }
    set val [expr {$sub eq "enable" ? 1 : 0}]

    if {[string tolower $tgt] eq "default"} {
        if {![::fight::ismaster $hand]} {
            ::fight::notice_private $nick "Only a bot master can change the default."
            return
        }
        set chan_enabled_default $val
        ::fight::save_chans
        ::fight::notice_private $nick "fight default is now [expr {$val ? {on} : {off}}] for channels with no explicit setting."
        return
    }
    if {$tgt eq "*"} {
        if {![::fight::ismaster $hand]} {
            ::fight::notice_private $nick "Only a bot master can $sub fight on every channel at once."
            return
        }
        foreach c [channels] { set chan_bychan([string tolower $c]) $val }
        ::fight::save_chans
        ::fight::notice_private $nick "fight [expr {$val ? {enabled} : {disabled}}] on all channels."
        return
    }
    if {![validchan $tgt]} { ::fight::notice_private $nick "Not a known channel: $tgt"; return }
    if {![::fight::isadmin $hand $tgt]} {
        ::fight::notice_private $nick "You're not authorized to $sub fight on $tgt."
        return
    }
    set chan_bychan([string tolower $tgt]) $val
    ::fight::save_chans
    ::fight::notice_private $nick "fight [expr {$val ? {enabled} : {disabled}}] in $tgt."
}

# The human participants of the fight currently running in $chan, by
# display nick -- what "pm" mode privately targets. Empty if there's no
# fight running, or the fight has no addressable side (shouldn't happen --
# a fight always has at least one real participant -- but say() falls back
# safely either way).
proc ::fight::pm_recipients_for {chan} {
    set out {}
    if {![::fight::fight_active $chan]} { return $out }
    set id $::fight::fightof($chan)
    foreach side {A B} {
        if {![info exists ::fight::f_kind($id,$side)]} { continue }
        set kind $::fight::f_kind($id,$side)
        if {$kind eq "human"} {
            lappend out $::fight::f_nick($id,$side)
        }
    }
    return $out
}

# The one place ALL game output (fight announcements, round results,
# challenges, shop/stats/admin replies) goes out through -- see msg_mode in
# CONFIG for what "channel"/"notice"/"pm" each do. !fighthelp text does NOT
# go through this -- it has its own help_output setting (see send_help)
# and never posts to the channel at all, regardless of msg_mode.
# The optional trailing $nick is the person who triggered this particular
# line (a command-issuer), when there is one. It's ONLY consulted as a
# fallback target for pm/pmnotice mode when there's no fixed fight pair to
# target (see pm_recipients_for) -- i.e. usage errors, shop/buy/gear/stats
# replies, admin replies, "you're not in a fight" type messages, etc. When
# given, those go privately to $nick instead of broadcasting to the whole
# channel, so someone just watching the channel (not playing, not the one
# who typed the command) never sees them. Leave it blank for genuinely
# public/global lines (leaderboards, data wipes, and the like) that should
# stay a channel NOTICE fallback even outside a live fight.
proc ::fight::say {chan text {nick ""}} {
    # Never let user-derived text inject IRC control/newline bytes, and keep
    # generated replies comfortably below the IRC line-size limit. Long lines
    # are WRAPPED across several messages rather than truncated -- see
    # ::fight::wrap_lines. The 8000-char outer cap is only a sanity bound on
    # pathological input; nothing this script generates comes close.
    foreach l [::fight::wrap_lines [::fight::sanitize $text 8000] 400] {
        ::fight::say_line $chan $l $nick
    }
}

# A reply meant only for the person who asked (e.g. "!fight status"). In
# channel mode it's public like everything else; in every private mode it
# goes straight to $nick. Plain ::fight::say would hand it to the two
# fighters instead whenever a fight is running, so a spectator's
# "!fight status" used to be PMed to both fighters rather than to them.
proc ::fight::reply {chan nick text} {
    variable msg_mode
    if {$msg_mode eq "channel" || $nick eq ""} {
        ::fight::say $chan $text
        return
    }
    set cmd [expr {$msg_mode eq "pm" ? "PRIVMSG" : "NOTICE"}]
    foreach l [::fight::wrap_lines [::fight::sanitize $text 8000] 400] {
        putserv "$cmd $nick :$l"
    }
}

# One already-sanitized, already-length-bounded line out through the
# configured msg_mode. Split out of ::fight::say so wrapping happens once,
# above the routing, instead of being duplicated in each mode branch.
proc ::fight::say_line {chan text {nick ""}} {
    variable msg_mode
    switch -- $msg_mode {
        notice {
            # Private to the fighter(s), same targeting as pm/pmnotice --
            # NOT a channel-wide NOTICE. Falls back to the triggering nick
            # when there's no live fight pair on this channel, and only
            # falls back to the channel itself if we have no nick either
            # (genuinely public/global lines).
            set who [::fight::pm_recipients_for $chan]
            if {[llength $who] == 0} {
                if {$nick ne ""} {
                    putserv "NOTICE $nick :$text"
                } else {
                    putserv "NOTICE $chan :$text"
                }
            } else {
                foreach n $who { putserv "NOTICE $n :$text" }
            }
        }
        pm {
            set who [::fight::pm_recipients_for $chan]
            if {[llength $who] == 0} {
                # No fixed pair to privately target -- no fight running on
                # this channel right now, so this line isn't part of a live
                # fight (open calls, shop/buy/gear/stats, challenges not yet
                # accepted, admin replies, etc.). If we know who triggered
                # it, reply to them privately instead of broadcasting;
                # otherwise fall back to a channel NOTICE as before.
                if {$nick ne ""} {
                    putserv "PRIVMSG $nick :$text"
                } else {
                    putserv "NOTICE $chan :$text"
                }
            } else {
                foreach n $who { putserv "PRIVMSG $n :$text" }
            }
        }
        pmnotice {
            # Same participant-only targeting as pm, but as a NOTICE to
            # each of them instead of a PRIVMSG -- so only the two
            # human fighters ever see it, never the channel and never
            # anyone just spectating/using commands. Same nick-fallback
            # logic as pm above, just via NOTICE instead of PRIVMSG.
            set who [::fight::pm_recipients_for $chan]
            if {[llength $who] == 0} {
                if {$nick ne ""} {
                    putserv "NOTICE $nick :$text"
                } else {
                    putserv "NOTICE $chan :$text"
                }
            } else {
                foreach n $who { putserv "NOTICE $n :$text" }
            }
        }
        default {
            putserv "PRIVMSG $chan :$text"
        }
    }
}

proc ::fight::send_help {nick chan text} {
    variable help_output
    # Wrapped, not truncated -- several help topics (notably the botboss
    # superblow rundown and the gear/shop lines) are 600-950 characters and
    # were being cut off mid-sentence by the old flat 400-char clamp.
    set text [::fight::sanitize $text 8000]
    foreach l [::fight::wrap_lines $text 400] {
        switch -- $help_output {
            msg     { puthelp "PRIVMSG $nick :$l" }
            default { puthelp "NOTICE $nick :$l" }
        }
    }
}

# Private NOTICE straight to one nick, bypassing msg_mode entirely -- used
# by the replies that must never reach the channel no matter what mode the
# channel is in (!fight shop, !fight immunity). Previously these called
# puthelp directly with unbounded, unsanitized strings; the shop listing in
# particular emitted four single lines of 600-950 characters that the server
# silently truncated.
proc ::fight::notice_private {nick text} {
    foreach l [::fight::wrap_lines [::fight::sanitize $text 8000] 400] {
        puthelp "NOTICE $nick :$l"
    }
}

# ============================================================================
#  IDENTITY / HARDENING
# ============================================================================

proc ::fight::record_host {idkey host} {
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

proc ::fight::ensure_fighter {idkey {nick ""} {host ""} {hand ""}} {
    variable pstats
    variable pmoney
    variable pbonus
    variable pgear
    variable plevel
    variable pxp
    variable pnick
    variable phost
    variable phand
    variable ppotions
    variable pimmune
    variable partifact
    variable plastseen
    variable gear_slots
    # Every touch of a player record (new or existing) flows through this
    # proc, so it's the one place to stamp "still active" for the idle
    # sweep in cmd_sweepidle below. This does NOT change what data exists
    # for a fighter -- it only records when it was last touched, so idle
    # records can eventually be identified without guessing at cutoffs.
    # Only stamp "still active" for a genuine touch by that person -- a call
    # carrying a nick (they ran a command / were looked up live) or the
    # creation of a brand new record. Internal bookkeeping calls with no
    # nick (statget, gear_tier, level -- which ::fight::leaderboard runs
    # across EVERY stored fighter on any "!fight top") must not refresh
    # everyone's timestamp, or cmd_sweepidle can never find an idle record
    # again and the documented cleanup silently becomes a no-op.
    set isnew [expr {![info exists pstats($idkey)]}]
    if {$isnew || $nick ne "" || $host ne "" || ($hand ne "" && $hand ne "*")} {
        set plastseen($idkey) [clock seconds]
    }
    # Each persistent field is defaulted INDEPENDENTLY. These used to be one
    # all-or-nothing block keyed on pstats: a fight.db that had a pstats line
    # for a key but (through hand-editing, a truncated write, or a field
    # added between versions) no matching pmoney/plevel/pxp/pgear line left
    # those variables missing forever, and the next read of $pmoney($idkey)
    # or $pxp($idkey) -- cmd_stats, cmd_buy, leaderboard -- threw "no such
    # element in array" mid-command.
    if {$isnew} { set pstats($idkey) {0 0 0 0 0 0 0 0 0 0 0} }
    if {![info exists pmoney($idkey)]} { set pmoney($idkey) 0 }
    if {![info exists plevel($idkey)]} { set plevel($idkey) 1 }
    if {![info exists pxp($idkey)]}    { set pxp($idkey)    0 }
    # Pad/trim (rather than reset) a gear row whose length no longer matches
    # $gear_slots, so adding a slot to the config and rehashing doesn't
    # silently wipe every fighter's purchased gear back to nothing.
    if {![info exists pgear($idkey)]} { set pgear($idkey) {} }
    set nslots [llength $gear_slots]
    if {[llength $pgear($idkey)] != $nslots} {
        set g [lrange $pgear($idkey) 0 [expr {$nslots - 1}]]
        while {[llength $g] < $nslots} { lappend g 0 }
        set pgear($idkey) $g
    }
    if {[llength $pstats($idkey)] != [llength [::fight::stat_order]]} {
        # Same idea for a short/long stats row (e.g. a db written before a
        # stat was added): pad or trim rather than letting lindex/lreplace
        # silently read an empty string as a number later.
        set want [llength [::fight::stat_order]]
        set row $pstats($idkey)
        while {[llength $row] < $want} { lappend row 0 }
        set pstats($idkey) [lrange $row 0 [expr {$want - 1}]]
    }
    # Backward-compat defaults for fields added after fight.db already had
    # records on disk -- checked independently of the block above (NOT
    # elseif) so an OLD record loaded from an older fight.db without these
    # fields gets them filled in too, instead of only ever getting them on
    # a brand new fighter.
    if {![info exists ppotions($idkey)]} { set ppotions($idkey) 0 }
    if {![info exists pbonus($idkey)]}   { set pbonus($idkey) 0 }
    if {![info exists pimmune($idkey)]}  { set pimmune($idkey)  "" }
    if {![info exists partifact($idkey)]} { set partifact($idkey) 0 }
    if {$nick ne ""} { set pnick($idkey) $nick }
    if {$host ne ""} {
        set phost($idkey) $host
        ::fight::record_host $idkey $host
    }
    if {$hand ne "" && $hand ne "*"} { set phand($idkey) $hand }
}

# Folds oldkey's record into newkey, then discards oldkey. Stats and money
# SUM (same person's history); level and XP keep the HIGHER of the two
# rather than adding, so merging can never manufacture a level nobody
# earned; gear keeps the better tier per slot for the same reason.
proc ::fight::merge_records {oldkey newkey} {
    variable pstats
    variable pmoney
    variable pbonus
    variable pgear
    variable plevel
    variable pxp
    variable phosts
    variable phand
    variable gear_slots
    if {$oldkey eq $newkey} { return }
    if {![info exists pstats($oldkey)]} { return }
    # BOTH sides get defaulted first. Only $newkey used to be, so folding in
    # a record written by an older version -- one with no ppotions/pbonus/
    # pimmune/partifact entry -- threw "no such element in array" partway
    # through, after stats and money had already been added to $newkey but
    # before $oldkey was removed. That double-counted the merged history on
    # the very next attempt.
    ::fight::ensure_fighter $oldkey
    ::fight::ensure_fighter $newkey

    foreach f {wins losses draws kos koed dmgdealt dmgtaken bosswins fights forfeits botbosswins} {
        ::fight::statadd $newkey $f [::fight::statget $oldkey $f]
    }
    incr pmoney($newkey) $pmoney($oldkey)
    incr pbonus($newkey) $pbonus($oldkey)
    if {$plevel($oldkey) > $plevel($newkey)} {
        set plevel($newkey) $plevel($oldkey)
        set pxp($newkey)    $pxp($oldkey)
    } elseif {$plevel($oldkey) == $plevel($newkey) && $pxp($oldkey) > $pxp($newkey)} {
        set pxp($newkey) $pxp($oldkey)
    }
    foreach slot $gear_slots {
        set ot [::fight::gear_tier $oldkey $slot]
        set nt [::fight::gear_tier $newkey $slot]
        if {$ot > $nt} { ::fight::set_gear_tier $newkey $slot $ot }
    }
    # Artifact ownership carries over the same way as gear tier -- it's
    # progress, never manufactured by the merge. One flag per player now,
    # not per slot.
    if {[info exists ::fight::partifact($oldkey)] && $::fight::partifact($oldkey)} {
        set ::fight::partifact($newkey) 1
    }
    # Potions (a consumable, so SUM like cash) and the immunity pick (keep
    # whichever record actually has one set).
    incr ::fight::ppotions($newkey) $::fight::ppotions($oldkey)
    if {$::fight::pimmune($newkey) eq "" && $::fight::pimmune($oldkey) ne ""} {
        set ::fight::pimmune($newkey) $::fight::pimmune($oldkey)
    }
    if {[info exists phosts($oldkey)]} {
        foreach h $phosts($oldkey) { ::fight::record_host $newkey $h }
    }
    if {[info exists phand($oldkey)] && ![info exists phand($newkey)]} {
        set phand($newkey) $phand($oldkey)
    }
    # If oldkey is sitting in a live fight, move that association across
    # rather than leaving a dangling entry pointing at a deleted record.
    if {[info exists ::fight::infight($oldkey)]} {
        set id $::fight::infight($oldkey)
        foreach side {A B} {
            if {[info exists ::fight::f_side($id,$side)] &&
                $::fight::f_side($id,$side) eq $oldkey} {
                set ::fight::f_side($id,$side) $newkey
            }
        }
        set ::fight::infight($newkey) $id
        unset ::fight::infight($oldkey)
    }
    putlog "\[fight\] merged $oldkey into $newkey"
    # Every per-idkey array, in one place. pbonus and plastseen were missing
    # from this list: a merged-away key kept its pbonus entry forever (and
    # save_data wrote it straight back to fight.db on the next save, so the
    # orphan survived restarts and accumulated one per merge), while its
    # plastseen entry meant cmd_sweepidle could never reap it either.
    # potion_last_use is runtime-only but leaked the same way.
    foreach a {pstats pmoney pgear plevel pxp pnick phost phosts phand
               ppotions pbonus pimmune partifact plastseen potion_last_use} {
        array unset ::fight::$a $oldkey
    }
}

# The ONLY automatic merge: a real auth hand appearing for a nick that
# already has an unauthenticated record proves it's the same person.
proc ::fight::migrate_to_hand {handkey lnick} {
    # BUG FIX: this used to read ::fight::pstats("n:$lnick"). In Tcl a double
    # quote is only special at the START of a word, so the index there was
    # the literal 7+ character string >"n:nick"< -- quotes included -- which
    # can never exist. [info exists] was therefore ALWAYS false and the one
    # documented automatic merge (an identified hand absorbing that nick's
    # earlier unauthenticated record) never happened even once. Players who
    # identified after playing silently started over at L1 with no cash.
    set nickkey "n:$lnick"
    if {$nickkey ne $handkey && [info exists ::fight::pstats($nickkey)]} {
        ::fight::merge_records $nickkey $handkey
    }
}

# Strongest-identity-first. Host is recorded elsewhere for admin reference
# but is deliberately NOT used to resolve identity -- see the header.
proc ::fight::get_idkey {nick host hand} {
    set lnick [string tolower $nick]
    if {$hand ne "" && $hand ne "*"} {
        set idkey "h:[string tolower $hand]"
        ::fight::migrate_to_hand $idkey $lnick
        return $idkey
    }
    return "n:$lnick"
}

proc ::fight::find_idkey_by_nick {query} {
    if {$query eq ""} { return "" }
    foreach k [array names ::fight::pnick] {
        if {[string equal -nocase $::fight::pnick($k) $query]} { return $k }
    }
    # Fall back to the raw nick key, so someone who has a record but hasn't
    # been seen under that display nick recently is still findable.
    set k "n:[string tolower $query]"
    if {[info exists ::fight::pstats($k)]} { return $k }
    return ""
}

# ============================================================================
#  NICKSERV REGISTRATION GATE
# ============================================================================
#
#  !fighthelp needs none of this -- it works for anyone, unauthenticated,
#  always (see ::fight::pub_help/msg_help, which never call any of this).
#  PLAYING does: see require_nickserv in CONFIG for why, and GATED_CMDS
#  below for exactly which commands this applies to.
#
#  This is a WHOIS round-trip, so it's asynchronous: run_trigger calls
#  ::fight::nickserv_ok, which either returns 1 immediately (a fresh cached
#  "yes") or fires off a WHOIS, queues the ENTIRE original command to
#  replay verbatim once the answer comes back, and returns 0 so the
#  caller stops right there without doing anything yet.

# Command words that require a confirmed-identified nick. Everything else
# (read-only lookups, !fighthelp, admin commands already gated on
# Eggdrop op/master) is unaffected.
proc ::fight::gated_cmds {} {
    return {"" join cpu spar boss botboss buy autofight immunity}
}

proc ::fight::nsauth_fresh {lnick} {
    variable nsauth
    variable nsauth_ttl
    variable nsauth_no_ttl
    if {![info exists nsauth($lnick)]} { return "" }
    lassign $nsauth($lnick) status ts
    set ttl [expr {$status eq "yes" ? $nsauth_ttl : $nsauth_no_ttl}]
    if {[clock seconds] - $ts > $ttl} { return "" }
    return $status
}

# Returns 1 if $nick is confirmed identified right now (proceed
# immediately). Otherwise kicks off (or joins an in-flight) WHOIS check,
# queues this exact call to replay when it resolves, and returns 0 --
# callers MUST stop processing this invocation the moment they get a 0.
proc ::fight::nickserv_ok {nick uhost hand chan text} {
    variable require_nickserv
    variable nsauth_wait_secs
    if {!$require_nickserv} { return 1 }
    set lnick [string tolower $nick]
    set cached [::fight::nsauth_fresh $lnick]
    if {$cached eq "yes"} { return 1 }
    if {$cached eq "no"} {
        ::fight::say $chan "$nick needs to be registered AND identified with NickServ to play. See $::fight::helpword." $nick
        return 0
    }

    # Unknown or stale -- go check, and hold this command until we know.
    set item [list $nick $uhost $hand $chan $text]
    if {[info exists ::fight::nspending($lnick)]} {
        variable nspending_max
        if {[llength $::fight::nspending($lnick)] >= $nspending_max} {
            ::fight::say $chan "$nick: too many commands are waiting on the NickServ check. Please wait for it to finish." $nick
            return 0
        }
        lappend ::fight::nspending($lnick) $item
        return 0
    }
    set ::fight::nspending($lnick) [list $item]
    set ::fight::nswhois_seen($lnick) 0
    putserv "WHOIS $nick"
    ::fight::say $chan "Checking $nick's NickServ registration -- one sec..." $nick
    set ::fight::nspendingtimer($lnick) \
        [utimer $nsauth_wait_secs [list ::fight::nickserv_timeout $lnick]]
    return 0
}

# Numeric 330 (RPL_WHOISACCOUNT) -- "<botnick> <nick> <account> :is logged
# in as". Sent by services (Atheme/Anope and most modern IRCds) for a
# nick that's actually identified, not merely registered-but-not-logged-
# in. If your network answers WHOIS differently, this is the one proc to
# change.
# Both raw procs always return 0: Eggdrop treats a raw bind result of 1 as
# "handled, stop processing this line", and these used to return whatever
# their last command happened to produce.
proc ::fight::raw_whois_account {from keyword text} {
    set words [regexp -all -inline {\S+} $text]
    if {[llength $words] < 2} { return 0 }
    set lnick [string tolower [lindex $words 1]]
    if {![info exists ::fight::nspending($lnick)]} { return 0 }
    set ::fight::nswhois_seen($lnick) 1
    set ::fight::nsauth($lnick) [list yes [clock seconds]]
    return 0
}

# Numeric 318 (RPL_ENDOFWHOIS) -- the round is over either way; if no 330
# showed up for this nick during it, they're not identified.
proc ::fight::raw_whois_end {from keyword text} {
    set words [regexp -all -inline {\S+} $text]
    if {[llength $words] < 2} { return 0 }
    set lnick [string tolower [lindex $words 1]]
    if {![info exists ::fight::nspending($lnick)]} { return 0 }
    if {![info exists ::fight::nswhois_seen($lnick)] || !$::fight::nswhois_seen($lnick)} {
        set ::fight::nsauth($lnick) [list no [clock seconds]]
    }
    catch { unset ::fight::nswhois_seen($lnick) }
    ::fight::nickserv_resolve $lnick
    return 0
}

# Replays (or refuses) every command that queued up waiting on $lnick's
# WHOIS. Replaying re-enters run_trigger, which re-checks nickserv_ok --
# now a fresh cache hit, so it proceeds straight through with no loop.
proc ::fight::nickserv_resolve {lnick} {
    if {[info exists ::fight::nspendingtimer($lnick)]} {
        catch { killutimer $::fight::nspendingtimer($lnick) }
        unset ::fight::nspendingtimer($lnick)
    }
    if {![info exists ::fight::nspending($lnick)]} { return }
    set queued $::fight::nspending($lnick)
    unset ::fight::nspending($lnick)
    set status [::fight::nsauth_fresh $lnick]
    foreach item $queued {
        lassign $item nick uhost hand chan text
        if {$status eq "yes"} {
            ::fight::run_trigger $nick $uhost $hand $chan $text
        } else {
            ::fight::say $chan "$nick needs to be registered AND identified with NickServ to play. See $::fight::helpword." $nick
        }
    }
}

# The server never answered (or took too long) -- don't leave the player
# hanging forever.
proc ::fight::nickserv_timeout {lnick} {
    catch { unset ::fight::nspendingtimer($lnick) }
    catch { unset ::fight::nswhois_seen($lnick) }
    if {![info exists ::fight::nspending($lnick)]} { return }
    set queued $::fight::nspending($lnick)
    unset ::fight::nspending($lnick)
    foreach item $queued {
        lassign $item nick uhost hand chan text
        ::fight::say $chan "$nick: couldn't confirm NickServ registration in time -- try the command again in a moment." $nick
    }
}

# Drops any cached WHOIS result for $nick -- called the moment that nick is
# vacated (nick change away from it, or disconnect) so a cached "yes" can
# never be inherited by whoever takes the nick next. A fresh WHOIS is cheap;
# a stale identity is not.
proc ::fight::nsauth_forget {nick} {
    set lnick [string tolower $nick]
    catch { unset ::fight::nsauth($lnick) }
}

# bind nick: fires as "<oldnick> changes to <newnick>" -- $text is the new
# nick, $nick (the bind's own first arg) is the OLD one going stale.
proc ::fight::raw_nick_change {nick uhost hand chan newnick} {
    ::fight::nsauth_forget $nick
}

# bind sign: fires on disconnect/quit -- that nick is now free for anyone.
proc ::fight::raw_signoff {nick uhost hand chan reason} {
    ::fight::nsauth_forget $nick
}

# ============================================================================
#  STATS / LEVELS
# ============================================================================

proc ::fight::stat_order {} {
    return {wins losses draws kos koed dmgdealt dmgtaken bosswins fights forfeits botbosswins}
}

proc ::fight::statget {idkey field} {
    ::fight::ensure_fighter $idkey
    set idx [lsearch -exact [::fight::stat_order] $field]
    if {$idx < 0} { return 0 }
    return [lindex $::fight::pstats($idkey) $idx]
}

proc ::fight::statadd {idkey field amt} {
    ::fight::ensure_fighter $idkey
    set idx [lsearch -exact [::fight::stat_order] $field]
    if {$idx < 0} { return }
    set cur [lindex $::fight::pstats($idkey) $idx]
    set ::fight::pstats($idkey) [lreplace $::fight::pstats($idkey) $idx $idx [expr {$cur + $amt}]]
}

proc ::fight::level {idkey} {
    ::fight::ensure_fighter $idkey
    return $::fight::plevel($idkey)
}

# XP required to go from $level to $level+1.
proc ::fight::xp_needed {level} {
    variable xp_base
    variable xp_slope
    return [expr {$xp_base + ($level - 1) * $xp_slope}]
}

# Adds XP and levels up as many times as it warrants (a boss win can
# reasonably carry a low-level fighter more than one level). Returns the
# number of levels gained.
proc ::fight::add_xp {idkey amt} {
    variable plevel
    variable pxp
    variable player_level_cap
    ::fight::ensure_fighter $idkey
    if {$amt <= 0} { return 0 }
    # Capped at player_level_cap (50) -- once there, XP just stops banking
    # entirely rather than piling up uselessly behind a wall it can never
    # spend. Getting there in the first place is still a real grind (see
    # xp_needed's climbing cost); the cap only stops progress AFTER 30.
    if {$plevel($idkey) >= $player_level_cap} { return 0 }
    incr pxp($idkey) $amt
    set gained 0
    while {$plevel($idkey) < $player_level_cap &&
           $pxp($idkey) >= [::fight::xp_needed $plevel($idkey)]} {
        incr pxp($idkey) -[::fight::xp_needed $plevel($idkey)]
        incr plevel($idkey)
        incr gained
    }
    if {$plevel($idkey) >= $player_level_cap} { set pxp($idkey) 0 }
    return $gained
}

proc ::fight::max_hp {idkey} {
    variable base_hp
    variable hp_per_level
    set lvl [::fight::level $idkey]
    lassign [::fight::gear_modifiers $idkey] atk crit def hppct speed
    set base [expr {$base_hp + ($lvl - 1) * $hp_per_level}]
    set m [expr {int($base * (1.0 + $hppct / 100.0))}]
    if {$m < 1} { set m 1 }
    return $m
}

# ============================================================================
#  GEAR
# ============================================================================

proc ::fight::gear_index {slot} {
    return [lsearch -exact $::fight::gear_slots $slot]
}

proc ::fight::gear_tier {idkey slot} {
    ::fight::ensure_fighter $idkey
    set i [::fight::gear_index $slot]
    if {$i < 0} { return 0 }
    return [lindex $::fight::pgear($idkey) $i]
}

proc ::fight::set_gear_tier {idkey slot val} {
    ::fight::ensure_fighter $idkey
    set i [::fight::gear_index $slot]
    if {$i < 0} { return }
    set ::fight::pgear($idkey) [lreplace $::fight::pgear($idkey) $i $i $val]
}

# Cost of the next tier, or "" if already at the top of the ladder (which
# can always be extended -- see the CONFIG comment).
proc ::fight::gear_next_cost {idkey slot} {
    set tier [::fight::gear_tier $idkey $slot]
    if {$tier >= [llength $::fight::gear_tier_costs]} { return "" }
    return [lindex $::fight::gear_tier_costs $tier]
}

# Cash-in-hand nudge -- called right after a payout (end_fight, forfeit) so
# a fighter finds out the moment a fight's winnings put them over some
# slot's next-tier price, rather than only learning it from "!fight shop".
# Picks the single CHEAPEST slot they can now afford (not every affordable
# slot -- with six slots that could get noisy fast) and returns a ready-
# to-append note, or "" if nothing's affordable. idkey must already be a
# real fighter's record -- callers only ever reach this for a real player,
# never a cpu/boss/botboss's empty "" key.
proc ::fight::affordable_gear_note {idkey} {
    variable gear_slots
    if {![info exists ::fight::pmoney($idkey)]} { return "" }
    set money $::fight::pmoney($idkey)
    set best_slot ""
    set best_cost ""
    foreach slot $gear_slots {
        set cost [::fight::gear_next_cost $idkey $slot]
        if {$cost eq "" || $cost > $money} { continue }
        if {$best_cost eq "" || $cost < $best_cost} {
            set best_cost $cost
            set best_slot $slot
        }
    }
    if {$best_slot eq ""} { return "" }
    set nexttier [::fight::gear_tier_name [expr {[::fight::gear_tier $idkey $best_slot] + 1}]]
    return " \002You can afford $nexttier $best_slot for \$$best_cost!\002 (\"!fight buy $best_slot\")"
}

# Player-facing name for a tier number -- "Unequipped" for 0, else
# Good/Better/Best/Elite/Legendary (or whatever gear_tier_names says).
# Clamped so a tier beyond the named list (someone lappended more tiers
# without naming them) still returns something instead of erroring.
proc ::fight::gear_tier_name {tier} {
    variable gear_tier_names
    if {$tier <= 0} { return "Unequipped" }
    set i [expr {$tier - 1}]
    if {$i >= [llength $gear_tier_names]} { set i [expr {[llength $gear_tier_names] - 1}] }
    return [lindex $gear_tier_names $i]
}

# Your WORST-equipped slot's tier -- the "overall gear rank" used to gate
# !fight botboss. Deliberately the minimum, not the average or the max: a
# player who maxed gloves and ignored everything else hasn't earned the
# full set the botboss fight is meant to require.
proc ::fight::overall_gear_tier {idkey} {
    variable gear_slots
    set worst -1
    foreach slot $gear_slots {
        set t [::fight::gear_tier $idkey $slot]
        if {$worst < 0 || $t < $worst} { set worst $t }
    }
    if {$worst < 0} { set worst 0 }
    return $worst
}

# Does this fighter own THE Artifact -- FEATURE 8. A single global flag,
# not a per-slot count: partifact(idkey) is 0/1.
proc ::fight::has_artifact {idkey} {
    if {$idkey eq ""} { return 0 }
    if {[info exists ::fight::partifact($idkey)] && $::fight::partifact($idkey)} { return 1 }
    return 0
}

# A genuine, matching 6-slot set at Elite tier or better (Elite or
# Legendary; the per-slot pgear tiers alone, unaffected by whether the
# player also owns the single global Artifact -- same matching-set rule
# gear_modifiers itself uses, not just "worst slot is at least Elite").
# Feeds the doubled cash-prize perk below.
proc ::fight::has_full_elite_gear {idkey} {
    variable gear_slots
    variable gear_tier_names
    if {$idkey eq ""} { return 0 }
    set elite_idx [lsearch -exact $gear_tier_names "Elite"]
    if {$elite_idx < 0} { return 0 }
    set elite_tier [expr {$elite_idx + 1}]
    set set_tier 0
    foreach slot $gear_slots {
        set t [::fight::gear_tier $idkey $slot]
        if {$t <= 0} { return 0 }
        if {$set_tier == 0} {
            set set_tier $t
        } elseif {$t != $set_tier} {
            return 0
        }
    }
    return [expr {$set_tier >= $elite_tier}]
}

# Cash-prize multiplier for $idkey's gear -- see gear_elite_cash_mult/
# gear_legendary_cash_mult in CONFIG. ANY single Legendary-tier slot
# (has_any_legendary_gear) takes priority and triples the prize, full set
# or not. Failing that, a full matching Elite-or-better set
# (has_full_elite_gear) doubles it. Otherwise no bonus (1.0). The two
# perks never stack -- this always returns exactly one multiplier.
proc ::fight::gear_cash_mult {idkey} {
    variable gear_elite_cash_mult
    variable gear_legendary_cash_mult
    if {[::fight::has_any_legendary_gear $idkey]} { return $gear_legendary_cash_mult }
    if {[::fight::has_full_elite_gear $idkey]} { return $gear_elite_cash_mult }
    return 1.0
}

# Does $idkey have ANY single slot at Legendary tier -- unlike
# has_full_elite_gear, this does NOT require a full matching 6-slot set.
# One Legendary piece, mixed in with anything else (or nothing else), is
# enough. Feeds gear_cash_mult above.
proc ::fight::has_any_legendary_gear {idkey} {
    variable gear_slots
    variable gear_tier_names
    if {$idkey eq ""} { return 0 }
    set legendary_idx [lsearch -exact $gear_tier_names "Legendary"]
    if {$legendary_idx < 0} { return 0 }
    set legendary_tier [expr {$legendary_idx + 1}]
    foreach slot $gear_slots {
        if {[::fight::gear_tier $idkey $slot] >= $legendary_tier} { return 1 }
    }
    return 0
}

# botboss_legendary_dmg_reduction -- full Legendary in EVERY slot shaves
# this fraction off every hit botboss lands on you. Checked against
# overall_gear_tier directly (every slot actually at the top tier), so
# owning the Artifact alone doesn't trigger it on its own -- the Artifact
# has its own, separate reduction (see artifact_dmg_reduction below); the
# two stack (are both applied) for a fighter who happens to have both.
proc ::fight::botboss_legendary_dmg_reduction {idkey opp_kind {lvl 1}} {
    variable gear_tier_names
    variable botboss_min_char_level
    variable botboss_legendary_dmg_reduction_base
    variable botboss_legendary_dmg_reduction_per_level
    variable botboss_legendary_dmg_reduction_max
    if {$idkey eq "" || $opp_kind ne "botboss"} { return 0.0 }
    if {[::fight::overall_gear_tier $idkey] < [llength $gear_tier_names]} { return 0.0 }
    # FEATURE 10 -- grows past the base 25% by botboss_legendary_dmg_reduction_per_level
    # for every character level past botboss_min_char_level (25), capped at
    # botboss_legendary_dmg_reduction_max so it never approaches a full damage
    # immunity on its own.
    set over [expr {$lvl - $botboss_min_char_level}]
    if {$over < 0} { set over 0 }
    set r [expr {$botboss_legendary_dmg_reduction_base + $over * $botboss_legendary_dmg_reduction_per_level}]
    if {$r > $botboss_legendary_dmg_reduction_max} { set r $botboss_legendary_dmg_reduction_max }
    return $r
}

# The Artifact's own damage reduction -- a flat percentage (see
# artifact_dmg_reduction_pct in CONFIG, 30% by default), applied against
# EVERY opponent kind (cpu/boss/botboss/PvP alike), unlike
# botboss_legendary_dmg_reduction which is botboss-only. Never scales, never
# approaches immunity -- the Artifact does not make its owner unbeatable by
# anything any more.
proc ::fight::artifact_dmg_reduction {idkey opp_kind} {
    variable artifact_dmg_reduction_pct
    if {$idkey eq "" || ![::fight::has_artifact $idkey]} { return 0.0 }
    # PvP exclusion: the Artifact's flat cut only applies against non-player
    # opponents (cpu/boss/botboss). A human opponent means this is a
    # player-vs-player fight, so no reduction here.
    if {$opp_kind eq "human"} { return 0.0 }
    return $artifact_dmg_reduction_pct
}

# Applies BOTH botboss_legendary_dmg_reduction (botboss-only, full Legendary
# gear) and artifact_dmg_reduction (every opponent, Artifact ownership) to a
# damage amount already headed at $idkey, in that order -- they stack for a
# fighter who has both. Floors at 0, not 1, since this is mitigation, not a
# miss. Call this for every hit, not just botboss ones; it's a no-op (returns
# $dmg unchanged) for a fighter with neither perk.
proc ::fight::apply_dmg_reduction {idkey opp_kind dmg {lvl 1}} {
    set out $dmg
    set r1 [::fight::botboss_legendary_dmg_reduction $idkey $opp_kind $lvl]
    if {$r1 > 0} { set out [expr {$out * (1.0 - $r1)}] }
    set r2 [::fight::artifact_dmg_reduction $idkey $opp_kind]
    if {$r2 > 0} { set out [expr {$out * (1.0 - $r2)}] }
    set out [expr {int(round($out))}]
    if {$out < 0} { set out 0 }
    return $out
}

# Sums every owned tier into the five knobs. Returns {atk crit def hp speed}.
# Called for cpu/boss idkeys too ("" -- no record). Short-circuits straight
# to zero for those WITHOUT touching ensure_fighter/pstats/pgear -- a
# cpu/boss fighter has no owned gear and, just as importantly, must never
# create or persist a stray "" record on disk. A cpu/boss's own mitigation
# comes from innate_defense, not from this.
# Returns {atkpct critpct defpct hppct speedpct} -- PERCENTAGES (5.0 means
# 5%), one summed total per track, from every slot the fighter owns.
# atkpct/defpct/hppct get applied as a multiplier by their respective
# callers (resolve_attack, max_hp); critpct is added directly as
# crit/super-hit percentage points (see crit_chance_for/
# supercrit_chance_for); speedpct is subtracted straight off miss chance
# (see miss_chance_for), same units. crit and hp are each fed by exactly one
# slot (wraps, trunks) rather than two like atk/def, so their per-slot pct
# is doubled (gear_solo_track_mult) to land at the same headline number.
# speedpct is trunks-only too but uses its own shallow scale
# (gear_speed_base/gear_speed_per_tier), not this per-tier ladder at all.
proc ::fight::gear_modifiers {idkey} {
    variable gear_slots
    variable gear_effect_type
    variable gear_pct_per_tier
    variable gear_solo_track_mult
    variable gear_tier_names
    variable gear_legendary_bonus_mult
    variable artifact_stat_bonus_pct
    variable gear_speed_base
    variable gear_speed_per_tier
    if {$idkey eq ""} { return {0.0 0.0 0.0 0.0 0.0} }
    set maxtier [llength $gear_tier_names]

    # FULL-SET REQUIREMENT: a single piece of gear grants nothing on its
    # own -- only a complete, matching 6-slot set does. Every slot's raw
    # tier must be identical (and at least Rookie/1) for ANY bonus to
    # apply; a mismatched loadout (5 Rookie + 1 Beginner, 3 Rookie + 3
    # Veteran, an empty slot, etc.) pays out 0% across all four tracks
    # until every slot matches. This is the player's REAL equipped gear,
    # computed unconditionally -- owning the Artifact no longer replaces
    # or bypasses this, see below.
    set set_tier 0
    foreach slot $gear_slots {
        set t [::fight::gear_tier $idkey $slot]
        if {$t <= 0} { set set_tier 0; break }
        if {$set_tier == 0} {
            set set_tier $t
        } elseif {$t != $set_tier} {
            set set_tier 0
            break
        }
    }

    set atkpct 0.0 ; set critpct 0.0 ; set defpct 0.0 ; set hppct 0.0 ; set speedpct 0.0
    if {$set_tier > 0} {
        foreach slot $gear_slots {
            set tier [::fight::gear_tier $idkey $slot]
            set pct [expr {$tier * $gear_pct_per_tier}]
            # Legendary (the top tier) is magical -- an extra multiplier on
            # top of the normal linear scaling, on every track.
            if {$tier >= $maxtier} { set pct [expr {$pct * $gear_legendary_bonus_mult}] }
            switch -- $gear_effect_type($slot) {
                atk  { set atkpct  [expr {$atkpct  + $pct}] }
                crit { set critpct [expr {$critpct + $pct * $gear_solo_track_mult}] }
                def  { set defpct  [expr {$defpct  + $pct}] }
                hp   { set hppct   [expr {$hppct   + $pct * $gear_solo_track_mult}] }
            }
            # Speed rides trunks specifically, on its own shallow scale --
            # not part of the atk/crit/def/hp per-tier ladder at all.
            if {$slot eq "trunks"} {
                set spct [expr {$gear_speed_base + ($tier - 1) * $gear_speed_per_tier}]
                if {$tier >= $maxtier} { set spct [expr {$spct * $gear_legendary_bonus_mult}] }
                set speedpct [expr {$speedpct + $spct}]
            }
        }
    }

    # FEATURE 8 -- owning the single global Artifact ADDS a flat
    # +artifact_stat_bonus_pct (50 by default) percentage points onto EVERY
    # track -- strength, power/crit, defense, hp, speed alike -- on top of
    # whatever real gear produced above (it does NOT replace real gear, and
    # isn't gated on the player's actual gear being any particular tier --
    # the Artifact itself is the sole requirement). Simple and flat: not a
    # multiple of a full-Legendary loadout any more, just +30 added once
    # per track, same amount whether the player's real gear is Rookie or
    # full Legendary.
    if {[::fight::has_artifact $idkey]} {
        set atkpct   [expr {$atkpct   + $artifact_stat_bonus_pct}]
        set critpct  [expr {$critpct  + $artifact_stat_bonus_pct}]
        set defpct   [expr {$defpct   + $artifact_stat_bonus_pct}]
        set hppct    [expr {$hppct    + $artifact_stat_bonus_pct}]
        set speedpct [expr {$speedpct + $artifact_stat_bonus_pct}]
    }

    return [list $atkpct $critpct $defpct $hppct $speedpct]
}

proc ::fight::cmd_buy {nick host hand chan slot} {
    variable gear_slots
    variable potion_cost
    set slot [string tolower $slot]

    # FEATURE 7 -- "!fight buy potion" is not a gear slot at all: a
    # consumable, purchasable any time (even mid-fight, since buying just
    # updates the persistent record -- though note only the private /msg
    # "potion" word actually USES one during a live battle; see msg_any).
    if {$slot eq "potion" || $slot eq "potions"} {
        set idkey [::fight::get_idkey $nick $host $hand]
        ::fight::ensure_fighter $idkey $nick $host $hand
        if {$::fight::pmoney($idkey) < $potion_cost} {
            ::fight::say $chan "$nick needs \$$potion_cost for a health potion but only has \$$::fight::pmoney($idkey)." $nick
            return
        }
        incr ::fight::pmoney($idkey) -$potion_cost
        if {![info exists ::fight::ppotions($idkey)]} { set ::fight::ppotions($idkey) 0 }
        incr ::fight::ppotions($idkey)
        ::fight::say $chan "$nick buys a health potion for \$$potion_cost -- now has $::fight::ppotions($idkey). Use it mid-fight with /msg $::botnick potion." $nick
        ::fight::save_data
        return
    }

    if {[lsearch -exact $gear_slots $slot] < 0} {
        ::fight::say $chan "No such gear \"$slot\". Slots: [join $gear_slots {, }], or \"potion\"." $nick
        return
    }
    set idkey [::fight::get_idkey $nick $host $hand]
    ::fight::ensure_fighter $idkey $nick $host $hand
    set cost [::fight::gear_next_cost $idkey $slot]
    if {$cost eq ""} {
        ::fight::say $chan "$nick's $slot is already at the top of the ladder ([::fight::gear_tier_name [::fight::gear_tier $idkey $slot]])." $nick
        return
    }
    if {$::fight::pmoney($idkey) < $cost} {
        ::fight::say $chan "$nick needs \$$cost for the next $slot tier but only has \$$::fight::pmoney($idkey)." $nick
        return
    }
    incr ::fight::pmoney($idkey) -$cost
    ::fight::set_gear_tier $idkey $slot [expr {[::fight::gear_tier $idkey $slot] + 1}]
    ::fight::say $chan "$nick buys $slot up to \002[::fight::gear_tier_name [::fight::gear_tier $idkey $slot]]\002 for \$$cost! (\$$::fight::pmoney($idkey) left)" $nick
    ::fight::save_data
}

proc ::fight::cmd_shop {nick host hand chan} {
    variable gear_slots
    variable gear_effect_type
    variable gear_effect_label
    set idkey [::fight::get_idkey $nick $host $hand]
    ::fight::ensure_fighter $idkey $nick $host $hand
    # Always a NOTICE straight to the asker -- regardless of the channel's
    # current !fight mode (channel/notice/pm) -- so the shop listing never
    # spams the channel for everyone else. See ::fight::pm_reply for the
    # same pattern used by PM/notice commands.
    ::fight::notice_private $nick "--- Gear shop (you have \$$::fight::pmoney($idkey)) ---"
    set i 0
    foreach slot $gear_slots {
        set tier [::fight::gear_tier $idkey $slot]
        set lbl $gear_effect_label($gear_effect_type($slot))
        if {$slot eq "trunks"} { set lbl "$lbl+speed" }
        set tname [::fight::gear_tier_name $tier]
        incr i
        if {$tier >= [llength $::fight::gear_tier_costs]} {
            ::fight::notice_private $nick "\002$i.\002 $slot\($lbl\): $tname MAXED"
        } else {
            set steps {}
            for {set t $tier} {$t < [llength $::fight::gear_tier_costs]} {incr t} {
                set to [::fight::gear_tier_name [expr {$t+1}]]
                set price [lindex $::fight::gear_tier_costs $t]
                lappend steps "$to \$$price"
            }
            ::fight::notice_private $nick "\002$i.\002 $slot\($lbl\): $tname -- [join $steps {, }]"
        }
    }
    set pcost $::fight::potion_cost
    set pn [expr {[info exists ::fight::ppotions($idkey)] ? $::fight::ppotions($idkey) : 0}]
    ::fight::notice_private $nick "\002[incr i].\002 Health potion: \$$pcost -- full heal, use mid-fight with /msg $::botnick potion. You have $pn."
    ::fight::notice_private $nick "\002[incr i].\002 A single piece gives NOTHING on its own -- you need a full matching 6-slot SET (all Rookie, all Beginner, etc.) before any bonus kicks in. A complete set is +5% per tier on each slot (Rookie +5%, Beginner +10%, Veteran +15%, Elite +20%, Legendary +25%), but strength/defense come from TWO slots each and crit/hp are doubled to match -- e.g. at Veteran: strength=+30% more damage, power=+30% crit%/super-hit%, defense=-30% less damage taken, hp=+30% more max HP. Trunks ALSO grants speed on its own shallow scale (Rookie +1%, then +0.5% per tier) = % less chance your own attacks miss. Buy with: !fight buy <slot|potion>"
    ::fight::notice_private $nick "\002[incr i].\002 Every slot is buyable straight up the moment you can afford it, no level requirement -- Rookie -> Beginner -> Veteran -> Elite -> Legendary. A full matching Elite (or better) set DOUBLES every cash prize you earn -- base payout and sponsor bonus alike. ANY single Legendary piece TRIPLES it instead, even mixed with lower-tier slots or on its own -- no full set needed, and it takes priority over the Elite double rather than stacking with it. Full Legendary in every slot is what unlocks !fight botboss (L$::fight::botboss_min_char_level+ character level also required). The regular boss needs no gear at all -- anyone can fight it -- though any single Legendary piece makes it 30% stronger against you. The permanent counter-immunity pick (!fight immunity) comes from the Artifact, NOT from Legendary gear."
    ::fight::notice_private $nick "\002[incr i].\002 The Artifact can't be bought at any price -- it's an extremely rare drop from any win at character level $::fight::artifact_min_level+ (never before), and it's NOT a single item shared by everyone: every player has their own independent chance to find their own copy, so any number of fighters can own one. Owning it ADDS a flat +50% bonus on top of your real equipped gear, on every track (strength, power/crit, defense, hp, speed alike), no matter what you're actually wearing. It does NOT make you immune to anything -- instead it cuts a flat 30% off every hit you take against cpu/boss/botboss opponents (no effect in PvP). It's also the only way to unlock a permanent counter-immunity pick (1 total, full Legendary gear alone no longer grants one)."
}

proc ::fight::cmd_gear {chan nick query} {
    variable gear_slots
    set target [if {$query eq ""} {set nick} {set query}]
    set idkey [::fight::find_idkey_by_nick $target]
    if {$idkey eq ""} { ::fight::say $chan "No record for \"$target\" yet."; return }
    set out {}
    foreach slot $gear_slots {
        lappend out "$slot:[::fight::gear_tier_name [::fight::gear_tier $idkey $slot]]"
    }
    lassign [::fight::gear_modifiers $idkey] atkpct crit defpct hppct speedpct
    ::fight::say $chan "$target's gear -- [join $out {  }]"
    set arttxt [expr {[::fight::has_artifact $idkey] ? "yes" : "no"}]
    # Deliberately NOT showing whether/what counter-immunity this fighter
    # has picked here -- "!fight gear <nick>" is queryable against ANY
    # player, so publishing it would let an opponent simply avoid throwing
    # the one attack that does nothing against them, which defeats the
    # whole point of a permanent immunity pick being a real advantage in a
    # blind-commit game. A fighter can still check their OWN pick privately
    # with "!fight immunity" (no argument).
    ::fight::say $chan "Totals: +[format %.1f $atkpct]% strength (dmg) | +[format %.1f $crit]% power (crit/super-hit) | -[format %.1f [::fight::clamp $defpct 0 90]]% defense (dmg reduction) | +[format %.1f $hppct]% hp (max HP) | +[format %.1f $speedpct]% speed (less miss chance) -- overall rank: \002[::fight::gear_tier_name [::fight::overall_gear_tier $idkey]]\002 | Artifact: $arttxt"
}

# FEATURE 3 -- "!fight immunity [attack]" with no argument reports the
# caller's current pick; with an argument, sets (or swaps) it. ONE pick
# total, and it requires owning the Artifact -- checked live. Full
# Legendary gear alone doesn't grant a pick.
#
# This whole command replies by NOTICE straight to the caller, NEVER to
# $chan -- regardless of the channel's !fight mode setting -- same pattern
# as cmd_shop. Which attack a fighter is immune to is exactly the kind of
# thing an opponent could exploit in a blind-commit game (just never throw
# that attack at them), so it stays private to the fighter who set it.
proc ::fight::cmd_immunity {nick host hand chan attack} {
    set idkey [::fight::get_idkey $nick $host $hand]
    ::fight::ensure_fighter $idkey $nick $host $hand
    set cur $::fight::pimmune($idkey)
    if {$attack eq ""} {
        if {$cur eq ""} {
            ::fight::notice_private $nick "You have no counter-immunity picked yet."
        } else {
            ::fight::notice_private $nick "You are permanently immune to: \002$cur\002."
        }
        return
    }
    if {![::fight::has_artifact $idkey]} {
        ::fight::notice_private $nick "You need to own \002the Artifact\002 before picking a counter-immunity. Check \"!fight gear $nick\"."
        return
    }
    set attack [string tolower $attack]
    if {![::fight::is_attack $attack]} {
        ::fight::notice_private $nick "Pick one of: [join $::fight::attacks {, }]."
        return
    }
    if {$cur eq $attack} {
        ::fight::notice_private $nick "You're already immune to $attack."
        return
    }
    set ::fight::pimmune($idkey) $attack
    if {$cur eq ""} {
        ::fight::notice_private $nick "\002You are now permanently immune to $attack.\002"
    } else {
        ::fight::notice_private $nick "\002You swapped immunity: $cur -> $attack.\002"
    }
    ::fight::save_data
}

# ============================================================================
#  COMBAT MATH
# ============================================================================

proc ::fight::is_attack {w} {
    return [expr {[lsearch -exact $::fight::attacks $w] >= 0}]
}

proc ::fight::is_defense {w} {
    return [expr {[lsearch -exact $::fight::defenses $w] >= 0}]
}

# The guard that stops $attack, or "" if none does.
proc ::fight::guard_for {attack} {
    variable counters
    foreach g [array names counters] {
        if {$counters($g) eq $attack} { return $g }
    }
    return ""
}

proc ::fight::miss_chance_for {idkey {lvl 1} {kind ""}} {
    variable base_miss_chance
    variable miss_floor
    variable speed_per_level
    variable botboss_speed_pct
    # SPEED (trunks' gear track) and character level both shave this --
    # more speed, fewer whiffed swings. cpu/boss (idkey "", kind ne
    # "botboss") get no speed at all here. botboss (idkey "", kind eq
    # "botboss") is the one exception -- it has no gear record either, but
    # carries its own flat botboss_speed_pct instead. The level term still
    # no-ops for any idkey-"" case, same as before.
    if {$idkey eq "" && $kind eq "botboss"} {
        set speed $botboss_speed_pct
    } else {
        lassign [::fight::gear_modifiers $idkey] atk crit def hp speed
    }
    set lvlbonus [expr {$idkey ne "" ? ($lvl - 1) * $speed_per_level : 0.0}]
    return [::fight::clamp [expr {$base_miss_chance - $speed - $lvlbonus}] $miss_floor 100]
}

proc ::fight::crit_chance_for {idkey {lvl 1}} {
    variable base_crit_chance
    variable crit_per_level
    lassign [::fight::gear_modifiers $idkey] atk crit def hp speed
    # FEATURE 5 -- level adds a small amount of crit/super-hit chance on top
    # of gear (wraps), same as it already added atk/hp. Only for real
    # players (idkey ne "") -- a cpu/boss's level maps to innate_defense
    # instead, never to crit.
    set lvlbonus [expr {$idkey ne "" ? ($lvl - 1) * $crit_per_level : 0.0}]
    return [::fight::clamp [expr {$base_crit_chance + $crit + $lvlbonus}] 0 75]
}

# Rarer, bigger cousin of a crit -- the "super attack" roll. Wraps (the crit
# gear slot) feeds this too, at less than full rate, so it's never the ONLY
# reason to buy wraps but always a reason.
proc ::fight::supercrit_chance_for {idkey {lvl 1}} {
    variable base_supercrit_chance
    variable crit_per_level
    lassign [::fight::gear_modifiers $idkey] atk crit def hp speed
    set lvlbonus [expr {$idkey ne "" ? ($lvl - 1) * $crit_per_level * 0.4 : 0.0}]
    return [::fight::clamp [expr {$base_supercrit_chance + $crit * 0.4 + $lvlbonus}] 0 40]
}

# Looks up botboss's flat instant-kill chance for THIS swing, banded by the
# CHALLENGER's character level (see botboss_superblow_bands in CONFIG) --
# never by botboss's own fixed level 100, and never touched by gear or
# anything else a player can do. The ONE exception is the Artifact (FEATURE
# 8): if $idkey owns it, botboss_superblow_bands_artifact is used instead of
# the base table -- same bands, separate flat percentages, not a formula
# off the base numbers. $idkey is optional and defaults to "" (no Artifact,
# base table) so existing/other callers keep working unchanged. Falls back
# to the nearest band's percentage if $lvl somehow lands outside 25-50
# (shouldn't happen -- the botboss_min_char_level gate and player_level_cap
# both bound it there) rather than silently returning 0 and disabling the
# mechanic.
proc ::fight::botboss_superblow_chance_for {lvl {idkey ""}} {
    variable botboss_superblow_bands
    variable botboss_superblow_bands_artifact
    set bands $botboss_superblow_bands
    if {$idkey ne "" && [::fight::has_artifact $idkey]} {
        set bands $botboss_superblow_bands_artifact
    }
    set fallback_lo [lindex [lindex $bands 0] 2]
    set fallback_hi [lindex [lindex $bands end] 2]
    if {$lvl < [lindex [lindex $bands 0] 0]} { return $fallback_lo }
    foreach band $bands {
        lassign $band lo hi pct
        if {$lvl >= $lo && $lvl <= $hi} { return $pct }
    }
    return $fallback_hi
}

# Flat damage mitigation for a fighter with no gear of their own
# (cpu/boss/botboss -- idkey ""). Scales with level only, never with
# anything a player can buy or grind: the cpu's is nearly nothing, the
# boss's is real, botboss's is steep (only stacked legendary strength gear
# gets through it), and a real player's defense comes ENTIRELY from gear
# (mouthguard + headgear), never from this.
proc ::fight::innate_defense {kind lvl} {
    variable cpu_def_per_level
    variable boss_def_per_level
    variable botboss_def_per_level
    switch -- $kind {
        boss    { return [expr {$boss_def_per_level    * $lvl}] }
        botboss { return [expr {$botboss_def_per_level * $lvl}] }
        cpu     { return [expr {$cpu_def_per_level      * $lvl}] }
        default { return 0.0 }
    }
}

# Resolves ONE fighter's attack against the other's guard.
# Returns {outcome dmg_to_defender dmg_to_attacker}, outcome being one of
# miss | blocked | hit | crit | supercrit.
#
# $alvl/$dlvl are passed in rather than looked up so a boss (which has a
# level but no stored record) goes through exactly the same maths as a
# human -- there is no separate "boss damage" code path to drift out of
# sync with this one. $dkind is the defender's fighter kind (human |
# cpu | boss | botboss) -- used to look up innate_defense when $dkey is "".
# $akind is the ATTACKER's fighter kind, same set of values -- needed
# separately from $akey (which is "" for every built-in AI opponent alike)
# so botboss's own swings can use its dedicated botboss_crit_chance/
# botboss_supercrit_chance instead of the near-zero generic rate a cpu/boss
# gets from having no gear or level bonus of its own.
proc ::fight::resolve_attack {akey alvl attack akind dkey dlvl guard dkind {id ""}} {
    variable attack_stats
    variable counters
    variable power_per_level
    variable def_per_level
    variable crit_mult
    variable supercrit_mult
    variable gear_tier_names
    variable botboss_crit_chance
    variable botboss_supercrit_chance
    variable cpu_lowbie_stat_mult
    variable cpu_stat_mult
    variable boss_stat_mult
    variable boss_legendary_stat_mult

    # Effective boss stat multiplier for THIS matchup -- boss_stat_mult,
    # further boosted by boss_legendary_stat_mult if the human on the other
    # side of this swing has any single Legendary-tier gear slot equipped
    # (see has_any_legendary_gear). Only ever applies where boss_stat_mult
    # itself would (dkind/akind eq "boss" below) -- botboss and cpu are
    # untouched. Checked against whichever key is the HUMAN here: when the
    # boss is defending ($dkind eq boss) that's $akey (the attacker); when
    # the boss is attacking ($akind eq boss) that's $dkey (the defender).
    set eff_boss_mult $boss_stat_mult
    if {(($dkind eq "boss" && $akey ne "" && [::fight::has_any_legendary_gear $akey]) ||
         ($akind eq "boss" && $dkey ne "" && [::fight::has_any_legendary_gear $dkey]))} {
        set eff_boss_mult [expr {$eff_boss_mult * $boss_legendary_stat_mult}]
    }

    # FEATURE 11 -- when this fight was flagged in cmd_cpu as a low-level
    # challenger's CPU matchup (see f_cpu_lowbie), the CPU side of every
    # roll below -- its counter damage, its own attack damage, its crit
    # odds, and its innate defense -- is scaled down by
    # cpu_lowbie_stat_mult. Never touches the human side's own stats, and
    # $id is "" (so this is always a no-op) for any caller other than the
    # two in resolve_round.
    set lowbie [expr {$id ne "" && [info exists ::fight::f_cpu_lowbie($id)]}]

    lassign $attack_stats($attack) mn mx counter

    # SUPERBLOW -- checked FIRST, before anything else in this proc, and
    # ONLY for a swing thrown by botboss itself. Botboss_superblow_bands
    # gives a chance, banded by the DEFENDER's level (the human challenger
    # -- botboss's own level is fixed at 100 and never used for this), for
    # this attack to kill its target outright: no guard/counter can read
    # it, the Artifact's permanent counter-immunity pick (checked right
    # below this) does not apply to it, it cannot miss, and it isn't
    # reduced by gear defense, full Legendary's
    # botboss_legendary_dmg_reduction, or the Artifact's own
    # artifact_dmg_reduction. The ONE thing that does move the number is the
    # Artifact's own separate odds table -- see
    # botboss_superblow_bands_artifact in CONFIG and
    # botboss_superblow_chance_for, which is why $dkey (not just $dlvl) gets
    # passed in below. The sentinel damage figure returned here is never
    # actually applied as-is -- resolve_round recognizes the "superblow"
    # outcome and drops the target straight to 0 HP, bypassing
    # apply_dmg_reduction for that side only, so there is no reduction path
    # left anywhere else that could soften it.
    if {$akind eq "botboss" &&
        [::fight::rrange 1 100] <= [::fight::botboss_superblow_chance_for $dlvl $dkey]} {
        return [list superblow 999999999 0]
    }

    # FEATURE 3 -- a fighter who owns the Artifact can lock in exactly 1
    # permanent counter-immunity pick (see cmd_immunity/pimmune; full
    # Legendary gear alone no longer grants one). If
    # this incoming attack is one of the defender's picked attacks, it does
    # nothing at all -- no damage, no counter roll, regardless of what
    # guard they threw. Only real players have a pimmune entry; cpu/boss/
    # botboss never do.
    if {$dkey ne "" && [info exists ::fight::pimmune($dkey)] &&
        [lsearch -exact $::fight::pimmune($dkey) $attack] >= 0} {
        return [list immune 0 0]
    }

    # The regular boss takes damage from anyone -- no gear gate. Its innate
    # defense (boss_def_per_level, applied below via d_def) is real, and its
    # level is rolled a couple above yours (occasionally further -- see
    # boss_level_for), so it's a genuine fight even geared up; better gear
    # just makes it noticeably easier rather than impossible. botboss is a
    # separate fight with its own gear gate (see cmd_botboss) before it can
    # even start.

    # Read correctly? The attack is smothered and the attacker wears the
    # counter. Checked BEFORE the miss roll on purpose: a guard that reads
    # the attack should beat it outright, not sometimes get a free pass
    # because the attack would have missed anyway.
    if {[info exists counters($guard)] && $counters($guard) eq $attack} {
        set cd [expr {$counter + int(($dlvl - 1) * $power_per_level / 2)}]
        if {$dkind eq "cpu"} { set cd [expr {int($cd * $cpu_stat_mult)}] }
        if {$dkind eq "boss"} { set cd [expr {int($cd * $eff_boss_mult)}] }
        if {$lowbie && $dkind eq "cpu"} { set cd [expr {int($cd * $cpu_lowbie_stat_mult)}] }
        if {$cd < 1} { set cd 1 }
        return [list blocked 0 $cd]
    }

    if {[::fight::rrange 1 100] <= [::fight::miss_chance_for $akey $alvl $akind]} {
        return [list miss 0 0]
    }

    # a_atk/d_defpct etc. are now PERCENTAGES (5.0 == 5%), one summed total
    # per track from every slot owned -- see gear_modifiers.
    lassign [::fight::gear_modifiers $akey] a_atk a_crit a_defpct a_hp a_speed
    lassign [::fight::gear_modifiers $dkey] d_atk d_crit d_defpct d_hp d_speed

    # Full Legendary (every slot) swinging AT botboss specifically hits
    # harder on top of its normal gear atk bonus -- pairs with
    # botboss_legendary_dmg_reduction's incoming-damage cut so full
    # Legendary is a real, felt edge in this one fight without touching
    # any other matchup (cpu/boss/pvp untouched). FEATURE 10 -- this bonus
    # climbs with character level past botboss_min_char_level (25) up to
    # level 30, where it hits its _max cap and stops growing (see the
    # botboss_legendary_atk_bonus_* CONFIG comment for why that's still 30
    # even though player_level_cap is 50) -- so a level-30+ challenger's
    # edge is meaningfully bigger than a level-25 challenger's, rather than
    # identical.
    if {$dkind eq "botboss" && $akey ne "" &&
        [::fight::overall_gear_tier $akey] >= [llength $gear_tier_names]} {
        variable botboss_min_char_level
        variable botboss_legendary_atk_bonus_base
        variable botboss_legendary_atk_bonus_per_level
        variable botboss_legendary_atk_bonus_max
        set over [expr {$alvl - $botboss_min_char_level}]
        if {$over < 0} { set over 0 }
        set bonus [expr {$botboss_legendary_atk_bonus_base + $over * $botboss_legendary_atk_bonus_per_level}]
        if {$bonus > $botboss_legendary_atk_bonus_max} { set bonus $botboss_legendary_atk_bonus_max }
        set a_atk [expr {$a_atk * (1.0 + $bonus)}]
    }

    # A cpu/boss has no gear record to draw def from (gear_modifiers
    # returned all zeros for it above, so d_defpct is already 0.0) -- its
    # mitigation is innate (flat) instead. A real player's def is gear-only
    # as a PERCENTAGE reduction (d_defpct, applied below), PLUS a small
    # FEATURE 5 per-level flat bump (def_per_level) so levelling still
    # touches every track -- that per-level piece stays flat, only the
    # gear piece became a percentage.
    if {$dkey eq ""} {
        set d_def [::fight::innate_defense $dkind $dlvl]
        if {$dkind eq "cpu"} { set d_def [expr {$d_def * $cpu_stat_mult}] }
        if {$dkind eq "boss"} { set d_def [expr {$d_def * $eff_boss_mult}] }
        if {$lowbie && $dkind eq "cpu"} { set d_def [expr {$d_def * $cpu_lowbie_stat_mult}] }
    } else {
        set d_def [expr {($dlvl - 1) * $def_per_level}]
    }

    # Strength (gloves/boots) is now a straight percentage bonus to raw
    # attack damage rather than a flat add-on.
    set dmg [expr {[::fight::rrange $mn $mx] + ($alvl - 1) * $power_per_level}]
    set dmg [expr {int($dmg * (1.0 + $a_atk / 100.0))}]
    if {$akind eq "cpu"} { set dmg [expr {int($dmg * $cpu_stat_mult)}] }
    if {$akind eq "boss"} { set dmg [expr {int($dmg * $eff_boss_mult)}] }
    if {$lowbie && $akind eq "cpu"} { set dmg [expr {int($dmg * $cpu_lowbie_stat_mult)}] }
    set outcome hit
    # botboss swings with its own dedicated, flat crit/super-hit chance
    # (see botboss_crit_chance/botboss_supercrit_chance in CONFIG) instead
    # of the generic crit_chance_for/supercrit_chance_for, which floor out
    # near zero for a cpu/boss/botboss idkey ("") with no gear or level
    # bonus of its own -- without this, botboss essentially never crits
    # back at a full-Legendary player who's stacking a large crit chance
    # from wraps, which made the fight far too easy. Every other attacker
    # (human/cpu/boss) is untouched.
    if {$akind eq "botboss"} {
        set sc $botboss_supercrit_chance
        set cc $botboss_crit_chance
    } else {
        set sc [::fight::supercrit_chance_for $akey $alvl]
        set cc [::fight::crit_chance_for $akey $alvl]
        if {$akind eq "cpu"} {
            set sc [expr {$sc * $cpu_stat_mult}]
            set cc [expr {$cc * $cpu_stat_mult}]
        }
        if {$akind eq "boss"} {
            set sc [expr {$sc * $eff_boss_mult}]
            set cc [expr {$cc * $eff_boss_mult}]
        }
        if {$lowbie && $akind eq "cpu"} {
            set sc [expr {$sc * $cpu_lowbie_stat_mult}]
            set cc [expr {$cc * $cpu_lowbie_stat_mult}]
        }
    }
    # Super hit checked first -- it's the rarer, bigger payoff, so it never
    # gets stepped on by also rolling a regular crit on the same swing.
    if {[::fight::rrange 1 100] <= $sc} {
        set dmg [expr {int($dmg * $supercrit_mult)}]
        set outcome supercrit
    } elseif {[::fight::rrange 1 100] <= $cc} {
        set dmg [expr {int($dmg * $crit_mult)}]
        set outcome crit
    }
    # Wrong guard, but not all wrong guards are equally wrong -- see the
    # combo_mult table in CONFIG. Applied after crit so a lucky crit still
    # gets shrunk by a decent-but-not-exact guard, and before defense soak
    # so gear's (or the cpu/boss's innate) mitigation always takes its cut
    # last.
    set dmg [expr {int(round($dmg * [::fight::combo_mult_for $attack $guard]))}]
    if {$dmg < 1} { set dmg 1 }
    # Defense (mouthguard/headgear) is a percentage cut off incoming
    # damage, capped well short of 100% so no gear combination can reduce
    # a hit to nothing outright -- no gear milestone zeroes damage any more
    # full Legendary and the Artifact
    # included; the floor-at-1 guard below is what actually keeps every
    # hit real. The Artifact's own perk (artifact_dmg_reduction) is a flat,
    # uncapped-by-this reduction applied separately afterward (see
    # apply_dmg_reduction), not a defpct boost here. Applied before the
    # flat per-level/innate soak, which still comes off last.
    if {$d_defpct > 0} {
        set dmg [expr {int($dmg * (1.0 - [::fight::clamp $d_defpct 0 90] / 100.0))}]
    }
    if {$dmg < 1} { set dmg 1 }
    set dmg [expr {$dmg - int($d_def)}]
    if {$dmg < 1} { set dmg 1 }
    return [list $outcome $dmg 0]
}

# ============================================================================
#  THE AI  (drives the CPU sparring partner, the boss, and this bot when it
#  is itself a fighter via autoplay -- one brain, three users, so tuning it
#  tunes all three)
# ============================================================================

# Picks {attack guard}. $hist is the opponent's running tally of attacks
# thrown this fight: the AI guards against their favourite $read_pct of the
# time and is otherwise unpredictable. $aggr (0.0-1.0) skews attack choice
# toward the heavy, high-risk options -- the boss runs hot.
proc ::fight::ai_pick_move {hist {aggr 0.5} {read_pct 40}} {
    variable attacks
    variable defenses

    # --- guard: read their habit, or stay random.
    set guard ""
    if {[llength $hist] > 0 && [::fight::rrange 1 100] <= $read_pct} {
        set best "" ; set bestn 0
        foreach {a n} $hist {
            if {$n > $bestn} { set best $a ; set bestn $n }
        }
        if {$best ne ""} { set guard [::fight::guard_for $best] }
    }
    if {$guard eq ""} {
        set guard [lindex $defenses [::fight::rrange 0 [expr {[llength $defenses] - 1}]]]
    }

    # --- attack: weight toward the heavy end as $aggr climbs. Weights run
    # jab..uppercut in $attacks order, from "mostly jabs" to "mostly bombs".
    set w {}
    set n [llength $attacks]
    for {set i 0} {$i < $n} {incr i} {
        # i/(n-1) is 0.0 for the lightest attack, 1.0 for the heaviest.
        set pos [expr {$n > 1 ? double($i) / ($n - 1) : 0.0}]
        # At aggr 0 this is 1.0 for light and ~0.1 for heavy; at aggr 1 it
        # flips. Never zero, so every attack stays possible.
        lappend w [expr {0.1 + abs(1.0 - abs($pos - $aggr))}]
    }
    set total 0.0
    foreach x $w { set total [expr {$total + $x}] }
    set roll [expr {rand() * $total}]
    set acc 0.0
    set attack [lindex $attacks end]
    for {set i 0} {$i < $n} {incr i} {
        set acc [expr {$acc + [lindex $w $i]}]
        if {$roll <= $acc} { set attack [lindex $attacks $i] ; break }
    }
    return [list $attack $guard]
}

proc ::fight::boss_level_for {idkey} {
    variable boss_level_offset_min
    variable boss_level_offset_typical_max
    variable boss_level_offset_max
    variable boss_level_offset_high_pct
    variable boss_min_level
    # Usually a couple levels up; occasionally a much rougher night --
    # see boss_level_offset_high_pct in CONFIG.
    if {[::fight::rrange 1 100] <= $boss_level_offset_high_pct} {
        set off [::fight::rrange [expr {$boss_level_offset_typical_max + 1}] $boss_level_offset_max]
    } else {
        set off [::fight::rrange $boss_level_offset_min $boss_level_offset_typical_max]
    }
    set l [expr {[::fight::level $idkey] + $off}]
    if {$l < $boss_min_level} { set l $boss_min_level }
    return $l
}

proc ::fight::boss_name {} {
    variable boss_names
    return [lindex $boss_names [::fight::rrange 0 [expr {[llength $boss_names] - 1}]]]
}

# ============================================================================
#  FIGHT LIFECYCLE
# ============================================================================

proc ::fight::fight_active {chan} {
    if {![info exists ::fight::fightof($chan)] || $::fight::fightof($chan) eq ""} {
        return 0
    }
    set id $::fight::fightof($chan)
    return [expr {[info exists ::fight::f_chan($id)] &&
                  [string equal $::fight::f_chan($id) $chan]}]
}

# True when any configured fight channel currently has a live battle.
# This is used by private command doors: once a battle is running, command
# traffic is intentionally ignored until that battle clears. Move submission
# is separate and continues to work through msgm/notc so fighters can finish.
proc ::fight::any_fight_active {} {
    variable fightof
    foreach chan [array names fightof] {
        if {[::fight::fight_active $chan]} { return 1 }
    }
    return 0
}

proc ::fight::open_call_active {chan} {
    return [info exists ::fight::opencall($chan)]
}

# Tears down every trace of a fight: timers, the channel slot, and both
# fighters' "you're busy" markers. Called from every ending path (KO, draw,
# forfeit, abort) so no path can leave a fighter permanently stuck in a
# fight that no longer exists.
proc ::fight::clear_fight {id} {
    if {[info exists ::fight::f_timer($id)]} {
        catch { killutimer $::fight::f_timer($id) }
        unset ::fight::f_timer($id)
    }
    foreach side {A B} {
        if {[info exists ::fight::f_side($id,$side)]} {
            set k $::fight::f_side($id,$side)
            if {$k ne "" && [info exists ::fight::infight($k)] &&
                $::fight::infight($k) == $id} {
                unset ::fight::infight($k)
            }
        }
        foreach a {f_side f_nick f_kind f_hp f_max f_move f_hist f_lvl f_autopilot} {
            catch { unset ::fight::${a}($id,$side) }
        }
    }
    if {[info exists ::fight::f_chan($id)]} {
        set c $::fight::f_chan($id)
        if {[info exists ::fight::fightof($c)] && $::fight::fightof($c) == $id} {
            unset ::fight::fightof($c)
        }
    }
    foreach a {f_chan f_type f_round f_maxrounds f_cpu_lowbie} {
        catch { unset ::fight::${a}($id) }
    }
}

# Called once at script-source time -- BOTH a fresh start and a .rehash hit
# this, since .rehash re-sources the file without resetting the Tcl
# interpreter. A fresh start has nothing to clean up (the arrays don't
# exist yet), but a .rehash can walk in on a live fight or open call still
# sitting in these runtime arrays from before the reload -- or one that
# was already stuck/wedged (e.g. from an earlier crash) and never reached
# clear_fight/open_call_resolve's own cleanup. Left alone, that leftover
# state is exactly what made a rehash (a) refuse to reload fight.db
# (load_data's own fight/open-call-active guard), (b) go silent on
# !fighthelp (pub_help/msg_help used to bail out while any fight looked
# active), and (c) leave "!fight status" showing a frozen, possibly
# already-negative HP snapshot of a fight that was never going to
# resolve on its own.
#
# So: a rehash always drops whatever fight/open-call state it finds,
# unconditionally, before anything else runs. This is a deliberate DROP,
# not a save -- ::fight::save_data is NEVER called from here. A fight
# still in progress at rehash time gets no result recorded (no win/loss/
# XP/cash/stats change for either side) rather than being scored off a
# stale snapshot; that matches the documented behaviour for a full
# restart ("a restart mid-fight just drops that fight") and now applies
# to a rehash too, instead of rehash being the one path that could leave
# a fight wedged forever.
proc ::fight::drop_stale_runtime_state {} {
    set chans [array names ::fight::fightof]
    if {[llength $chans] > 0} {
        foreach chan $chans {
            set id $::fight::fightof($chan)
            catch { ::fight::clear_fight $id }
            # Belt and suspenders -- clear_fight already removes this, but
            # a fight object missing f_chan (shouldn't happen, but this is
            # exactly the kind of leftover state we're guarding against)
            # would leave clear_fight unable to find/unset it on its own.
            catch { unset ::fight::fightof($chan) }
        }
        putlog "fight.tcl: rehash dropped [llength $chans] in-progress fight(s) -- not scored, not saved."
    }

    set opencalls [array names ::fight::opencall]
    if {[llength $opencalls] > 0} {
        foreach chan $opencalls {
            if {[info exists ::fight::opencalltimer($chan)]} {
                catch { killutimer $::fight::opencalltimer($chan) }
                catch { unset ::fight::opencalltimer($chan) }
            }
            catch { unset ::fight::opencall($chan) }
        }
        putlog "fight.tcl: rehash dropped [llength $opencalls] open call(s)."
    }

    # Nothing should still claim to be "in a fight" once the above has run.
    catch { unset ::fight::infight }
    array set ::fight::infight {}

    # Hard reset of every remaining runtime array.
    #
    # The loops above only reach fight objects still reachable through
    # fightof(chan). A fight object whose fightof entry was already gone --
    # exactly the wedged state this proc exists to clean up, and also what a
    # crash between clear_fight's two unset groups leaves behind -- kept its
    # f_side/f_nick/f_kind/f_hp/f_max/f_move/f_hist/f_lvl/f_autopilot entries
    # forever. Those are never keyed by channel, so nothing else ever found
    # them again: they simply accumulated, one orphaned set per wedged
    # fight, for the life of the process and across every subsequent rehash.
    # Runtime fight state is never meant to survive a reload anyway, so wipe
    # the lot rather than trying to work out which entries are still live.
    # Round timers of orphaned fights are killed first: they're keyed by
    # fight id, not channel, so the fightof loop above never reached them,
    # and f_timer itself was missing from this wipe.
    foreach id [array names ::fight::f_timer] {
        catch { killutimer $::fight::f_timer($id) }
    }
    foreach a {f_chan f_type f_round f_maxrounds f_cpu_lowbie f_side f_nick
               f_kind f_hp f_max f_move f_hist f_lvl f_autopilot f_timer} {
        catch { unset ::fight::$a }
        array set ::fight::$a {}
    }
    foreach a {opencall opencalltimer} {
        catch { unset ::fight::$a }
        array set ::fight::$a {}
    }

    # In-flight NickServ WHOIS checks can't survive the reload either: their
    # queued commands reference a fight/channel state that has just been
    # dropped, and their timeout utimers are cancelled here so a rehash
    # during a slow services response can't fire nickserv_timeout against a
    # pending list that no longer exists.
    foreach lnick [array names ::fight::nspendingtimer] {
        catch { killutimer $::fight::nspendingtimer($lnick) }
    }
    foreach a {nspending nspendingtimer nswhois_seen} {
        catch { unset ::fight::$a }
        array set ::fight::$a {}
    }
}

# Starts a fight. $akind/$bkind are human|cpu|boss|botboss. For
# cpu/boss/botboss the corresponding idkey is "" and the level is passed
# explicitly.
# $amaxhp/$bmaxhp are only consulted for a side whose idkey is empty (a
# CPU/boss/exhibition fighter with no real record) -- a real player's HP is
# always computed from their own level/gear via max_hp, so the override for
# a human side is ignored and callers pass 0 for it. Two separate
# parameters (rather than one shared one) exist so a CPU-vs-CPU exhibition
# match can give its two fighters different HP instead of only ever having
# exactly one non-keyed side.
proc ::fight::start_fight {chan type akey anick akind alvl bkey bnick bkind blvl amaxhp bmaxhp} {
    variable fight_seq
    variable max_rounds
    variable boss_max_rounds
    variable botboss_max_rounds
    incr fight_seq
    set id $fight_seq

    set ::fight::fightof($chan) $id
    set ::fight::f_chan($id)    $chan
    set ::fight::f_type($id)    $type
    set ::fight::f_round($id)   1
    # The bot fight is a real slugfest against a very tanky opponent --
    # give it far more rounds than the normal quick-fight cap before the
    # bell calls it. boss keeps its own separate, unraised cap
    # (boss_max_rounds). Every other fight type (cpu/pvp) uses max_rounds.
    set ::fight::f_maxrounds($id) [expr {
        $type eq "botboss" ? $botboss_max_rounds :
        $type eq "boss"    ? $boss_max_rounds :
        $max_rounds
    }]

    set ::fight::f_side($id,A) $akey
    set ::fight::f_nick($id,A) $anick
    set ::fight::f_kind($id,A) $akind
    set ::fight::f_lvl($id,A)  $alvl
    set ::fight::f_max($id,A)  [expr {$akey ne "" ? [::fight::max_hp $akey] : $amaxhp}]
    set ::fight::f_hp($id,A)   $::fight::f_max($id,A)
    set ::fight::f_move($id,A) ""
    set ::fight::f_hist($id,A) {}

    set ::fight::f_side($id,B) $bkey
    set ::fight::f_nick($id,B) $bnick
    set ::fight::f_kind($id,B) $bkind
    set ::fight::f_lvl($id,B)  $blvl
    set ::fight::f_max($id,B)  [expr {$bkey ne "" ? [::fight::max_hp $bkey] : $bmaxhp}]
    set ::fight::f_hp($id,B)   $::fight::f_max($id,B)
    set ::fight::f_move($id,B) ""
    set ::fight::f_hist($id,B) {}

    if {$akey ne ""} { set ::fight::infight($akey) $id }
    if {$bkey ne ""} { set ::fight::infight($bkey) $id }

    ::fight::say $chan "\002FIGHT!\002 $anick (L$alvl, $::fight::f_hp($id,A) HP) vs $bnick (L$blvl, $::fight::f_hp($id,B) HP)"

    ::fight::prompt_round $id
}

proc ::fight::prompt_round {id} {
    variable round_secs
    variable round_secs_max
    variable auto_round_secs
    variable bot_marker
    variable cpu_aggr
    variable cpu_read_pct
    variable boss_aggr
    variable boss_read_pct
    variable botboss_aggr
    variable botboss_read_pct
    if {![info exists ::fight::f_chan($id)]} { return }
    set chan $::fight::f_chan($id)
    set rnd  $::fight::f_round($id)

    ::fight::say $chan "\002Round $rnd\002 -- $::fight::f_nick($id,A) [format %3d $::fight::f_hp($id,A)]HP  vs  $::fight::f_nick($id,B) [format %3d $::fight::f_hp($id,B)]HP"

    # FEATURE 4 -- each round's silent-player timeout is randomized between
    # round_secs (floor, 30) and round_secs_max (ceiling, 60) rather than a
    # fixed 30, so the exact moment the bot throws for you isn't perfectly
    # predictable.
    set this_round_secs [::fight::rrange $round_secs $round_secs_max]

    # One prompt line per fighter that has to actually choose. The marker
    # token is what a sparring bot matches on -- see the BOTS section.
    # FEATURE 1 -- a side on autopilot (see f_autopilot / "!fight auto") is
    # NOT prompted to move manually; it's submitted for immediately below,
    # same as a cpu/boss side, just tagged as autopilot rather than AI.
    foreach side {A B} {
        if {$::fight::f_kind($id,$side) ne "human"} { continue }
        if {[info exists ::fight::f_autopilot($id,$side)] && $::fight::f_autopilot($id,$side)} {
            ::fight::ai_submit $id $side 0.45 30
        } else {
            ::fight::say $chan "$bot_marker MOVE $::fight::f_nick($id,$side) -- /msg $::botnick <attack> <guard>  \[${this_round_secs}s\]"
        }
    }
    ::fight::say $chan "Attacks: [join $::fight::attacks {, }] | Guards: [join $::fight::defenses {, }]"

    # Anything that isn't a waiting human moves right now.
    foreach side {A B} {
        switch -- $::fight::f_kind($id,$side) {
            cpu     { ::fight::ai_submit $id $side $cpu_aggr $cpu_read_pct }
            boss    { ::fight::ai_submit $id $side $boss_aggr $boss_read_pct }
            botboss { ::fight::ai_submit $id $side $botboss_aggr $botboss_read_pct }
        }
    }

    if {[info exists ::fight::f_timer($id)]} {
        catch { killutimer $::fight::f_timer($id) }
    }
    # If nobody has to type this round (autopilot vs cpu/boss, or both PvP
    # sides on autopilot), resolve on a short timer instead of immediately.
    # Resolving inline here used to recurse prompt_round -> resolve_round ->
    # prompt_round for every remaining round, playing the whole fight out in
    # a single call and dumping every round's output at once.
    if {$::fight::f_move($id,A) ne "" && $::fight::f_move($id,B) ne ""} {
        set ::fight::f_timer($id) [utimer $auto_round_secs [list ::fight::round_timeout $id]]
    } else {
        set ::fight::f_timer($id) [utimer $this_round_secs [list ::fight::round_timeout $id]]
    }
}

# The AI (or this bot playing itself) submits for one side, reading the
# OTHER side's attack history.
proc ::fight::ai_submit {id side aggr read_pct} {
    if {![info exists ::fight::f_chan($id)]} { return }
    if {$::fight::f_move($id,$side) ne ""} { return }
    set other [expr {$side eq "A" ? "B" : "A"}]
    set ::fight::f_move($id,$side) [::fight::ai_pick_move $::fight::f_hist($id,$other) $aggr $read_pct]
}

# Resolves the live fight $idkey is actually in, as {id side}, or "" if
# there isn't one -- and SELF-HEALS a stale infight entry on the way.
#
# Every caller used to do this by hand: look up infight($idkey), then
# side_of, then "if {$side eq \"\"} { return }". That silent return left the
# bogus infight($idkey) entry in place, so a player whose fight object had
# already been torn down (abort mid-round, resetplayer, a rehash that
# dropped the fight, any clear_fight that raced a queued timer) was told
# "you're already in a fight" forever, with no way out: forfeit bailed on
# the same stale entry, and join/cpu/boss/botboss all refused them. The
# only recovery was a bot restart. Clearing the dangling entry here fixes
# every one of those paths at once.
proc ::fight::live_fight_of {idkey} {
    if {$idkey eq "" || ![info exists ::fight::infight($idkey)]} { return "" }
    set id $::fight::infight($idkey)
    if {[info exists ::fight::f_chan($id)]} {
        set side [::fight::side_of $id $idkey]
        if {$side ne ""} { return [list $id $side] }
    }
    catch { unset ::fight::infight($idkey) }
    return ""
}

# Cheap "is this identity busy?" test that does the same self-healing, for
# the call sites that only need a yes/no.
proc ::fight::is_busy {idkey} {
    return [expr {[::fight::live_fight_of $idkey] ne ""}]
}

# Which side is this idkey on in this fight? "" if neither.
proc ::fight::side_of {id idkey} {
    foreach side {A B} {
        if {[info exists ::fight::f_side($id,$side)] &&
            $::fight::f_side($id,$side) ne "" &&
            $::fight::f_side($id,$side) eq $idkey} { return $side }
    }
    return ""
}

proc ::fight::check_round_ready {id} {
    if {![info exists ::fight::f_chan($id)]} { return }
    if {$::fight::f_move($id,A) ne "" && $::fight::f_move($id,B) ne ""} {
        ::fight::resolve_round $id
    }
}

proc ::fight::round_timeout {id} {
    if {![info exists ::fight::f_chan($id)]} { return }
    catch { unset ::fight::f_timer($id) }
    set chan $::fight::f_chan($id)
    # This runs from a utimer, which is the only thing that keeps a fight
    # moving. An error anywhere below used to kill that timer chain and
    # leave the fight (and both fighters' infight markers) wedged forever.
    # Drop the fight cleanly instead.
    if {[catch {
        foreach side {A B} {
            if {$::fight::f_move($id,$side) eq ""} {
                set ::fight::f_move($id,$side) [::fight::ai_pick_move {} 0.5 0]
                ::fight::say $chan "$::fight::f_nick($id,$side) gassed out and swung wild -- the bot picked for them."
            }
        }
        ::fight::resolve_round $id
    } err]} {
        putlog "fight.tcl: error in fight $id ($chan), fight dropped: $err"
        catch { ::fight::clear_fight $id }
        catch { ::fight::say $chan "Something went wrong -- that fight was called off." }
    }
}

proc ::fight::resolve_round {id} {
    if {![info exists ::fight::f_chan($id)]} { return }
    if {[info exists ::fight::f_timer($id)]} {
        catch { killutimer $::fight::f_timer($id) }
        unset ::fight::f_timer($id)
    }
    set chan $::fight::f_chan($id)

    lassign $::fight::f_move($id,A) a_atk a_guard
    lassign $::fight::f_move($id,B) b_atk b_guard

    # Remember what each side throws, so the AI's read has something to
    # work with (and so a human fighting the CPU gets read too).
    foreach {side atk} [list A $a_atk B $b_atk] {
        array set h $::fight::f_hist($id,$side)
        if {![info exists h($atk)]} { set h($atk) 0 }
        incr h($atk)
        set ::fight::f_hist($id,$side) [array get h]
        array unset h
    }

    # Both exchanges resolve against the SNAPSHOT above -- neither fighter
    # gets to react to the other's choice, which is the whole point of the
    # blind commit.
    lassign [::fight::resolve_attack $::fight::f_side($id,A) $::fight::f_lvl($id,A) $a_atk \
                                   $::fight::f_kind($id,A) \
                                   $::fight::f_side($id,B) $::fight::f_lvl($id,B) $b_guard \
                                   $::fight::f_kind($id,B) $id] \
            a_out a_dmg a_self
    lassign [::fight::resolve_attack $::fight::f_side($id,B) $::fight::f_lvl($id,B) $b_atk \
                                   $::fight::f_kind($id,B) \
                                   $::fight::f_side($id,A) $::fight::f_lvl($id,A) $a_guard \
                                   $::fight::f_kind($id,A) $id] \
            b_out b_dmg b_self

    # A's attack damages B (or counters back onto A), and vice versa.
    set to_b [expr {$a_dmg + $b_self}]
    set to_a [expr {$b_dmg + $a_self}]

    # FEATURE 9 -- REMOVED. No gear milestone zeroes damage outright any
    # more, against any opponent -- full Legendary's per-tier bonus,
    # botboss_legendary_dmg_reduction, and the Artifact's own
    # artifact_dmg_reduction are all mitigation, never a full block. Every
    # fight can always land a hit.
    #
    # SUPERBLOW -- the one exception to the paragraph above. resolve_attack
    # already rolled it and that roll is final (see its own comment), so
    # apply_dmg_reduction is skipped entirely for whichever side just ate
    # one -- no gear, Legendary bonus, or Artifact stacking gets a say.
    # $to_b/$to_a is set to that side's OWN current HP (captured here,
    # before it's zeroed below) purely so dmgdealt/dmgtaken tally something
    # real instead of resolve_attack's placeholder sentinel figure.
    if {$a_out eq "superblow"} {
        set to_b $::fight::f_hp($id,B)
    } else {
        set to_b [::fight::apply_dmg_reduction $::fight::f_side($id,B) $::fight::f_kind($id,A) $to_b $::fight::f_lvl($id,B)]
    }
    if {$b_out eq "superblow"} {
        set to_a $::fight::f_hp($id,A)
    } else {
        set to_a [::fight::apply_dmg_reduction $::fight::f_side($id,A) $::fight::f_kind($id,B) $to_a $::fight::f_lvl($id,A)]
    }

    set ::fight::f_hp($id,B) [expr {$::fight::f_hp($id,B) - $to_b}]
    set ::fight::f_hp($id,A) [expr {$::fight::f_hp($id,A) - $to_a}]

    ::fight::tally_damage $id A $a_dmg $to_a
    ::fight::tally_damage $id B $b_dmg $to_b

    ::fight::say $chan "[::fight::describe $::fight::f_nick($id,A) $a_atk $::fight::f_nick($id,B) $b_guard $a_out $a_dmg $a_self]"
    ::fight::say $chan "[::fight::describe $::fight::f_nick($id,B) $b_atk $::fight::f_nick($id,A) $a_guard $b_out $b_dmg $b_self]"

    set adown [expr {$::fight::f_hp($id,A) <= 0}]
    set bdown [expr {$::fight::f_hp($id,B) <= 0}]
    if {$adown || $bdown} {
        if {$adown && $bdown} {
            ::fight::end_fight $id "" "double KO -- they drop each other at the same instant"
        } elseif {$bdown} {
            ::fight::end_fight $id A "KO"
        } else {
            ::fight::end_fight $id B "KO"
        }
        return
    }

    incr ::fight::f_round($id)
    set cap $::fight::f_maxrounds($id)
    if {$::fight::f_round($id) > $cap} {
        # FEATURE 9 -- REMOVED. No side is ever unbeatable any more, so a
        # fight that reaches the bell is always a genuine draw.
        ::fight::end_fight $id "" "the bell -- $cap rounds and still standing"
        return
    }
    set ::fight::f_move($id,A) ""
    set ::fight::f_move($id,B) ""
    ::fight::prompt_round $id
}

# Only real records accumulate damage stats -- a cpu/boss side has no key.
proc ::fight::tally_damage {id side dealt taken} {
    set k $::fight::f_side($id,$side)
    if {$k eq ""} { return }
    if {$dealt > 0} { ::fight::statadd $k dmgdealt $dealt }
    if {$taken > 0} { ::fight::statadd $k dmgtaken $taken }
}

proc ::fight::describe {anick attack dnick guard outcome dmg selfdmg} {
    switch -- $outcome {
        blocked {
            set verbs [list \
                "$dnick reads the $attack and $guard\s it clean -- $anick eats $selfdmg on the counter" \
                "$anick throws the $attack straight into a $guard -- countered for $selfdmg" \
                "$dnick saw the $attack coming, $guard, and made $anick pay $selfdmg for it"]
            return [lindex $verbs [::fight::rrange 0 2]]
        }
        miss {
            set verbs [list \
                "$anick's $attack sails past $dnick -- nothing but air" \
                "$anick misses wildly with the $attack" \
                "$dnick isn't there -- the $attack finds nothing"]
            return [lindex $verbs [::fight::rrange 0 2]]
        }
        crit {
            return "\002$anick lands a MASSIVE $attack on $dnick for $dmg!\002"
        }
        supercrit {
            return "\002SUPER HIT!\002 $anick unloads a $attack on $dnick for $dmg!!"
        }
        superblow {
            return "\002SUPERBLOW!!\002 $anick's $attack catches $dnick clean -- no guard, no gear, no immunity was ever stopping that one. $dnick drops instantly."
        }
        immune {
            # Deliberately worded to look like an ordinary great read/block,
            # NOT labeled as a permanent immunity -- that fact is private
            # (see cmd_immunity/cmd_gear), so announcing it in-channel every
            # time it triggers would broadcast a fighter's permanent pick to
            # every opponent, forever, the first time it ever fires.
            return "$anick throws a $attack -- $dnick reads it perfectly and it goes nowhere."
        }
        default {
            set verbs [list \
                "$anick's $attack gets through $dnick's $guard for $dmg" \
                "$anick lands the $attack for $dmg -- the $guard was too slow" \
                "$anick connects, $attack, $dmg damage"]
            return [lindex $verbs [::fight::rrange 0 2]]
        }
    }
}

# $winner is "A", "B", or "" for a draw. $why is shown in the announcement.
proc ::fight::end_fight {id winner why} {
    variable money_win_bonus
    variable xp_win_base
    variable xp_loss
    variable xp_boss_base
    variable xp_botboss_base
    variable pbonus
    if {![info exists ::fight::f_chan($id)]} { return }
    set chan $::fight::f_chan($id)
    set type $::fight::f_type($id)

    if {$winner eq ""} {
        ::fight::say $chan "\002DRAW\002 -- $why."
    } else {
        set loser [expr {$winner eq "A" ? "B" : "A"}]
        ::fight::say $chan "\002$::fight::f_nick($id,$winner) WINS by $why!\002 ($::fight::f_nick($id,$loser) is down)"
    }

    foreach side {A B} {
        set k $::fight::f_side($id,$side)
        if {$k eq ""} { continue }
        set other [expr {$side eq "A" ? "B" : "A"}]
        ::fight::statadd $k fights 1

        # FEATURE 13 -- every outcome pays something now: a win gets the
        # full base payout plus money_win_bonus; a draw gets half of that
        # win amount; a loss gets half of the draw amount (a quarter of
        # the win amount). Sponsor/scout money (below) stays win-only and
        # is never included in this scaling -- it's a separate bonus on
        # top, not part of the base being halved.
        set mlvl [expr {$type eq "boss" ? $::fight::f_lvl($id,$other) : $::fight::f_lvl($id,$side)}]
        set win_pay [expr {[::fight::money_for_type $type $mlvl] + $money_win_bonus}]
        if {$winner eq $side} {
            set pay $win_pay
        } elseif {$winner eq ""} {
            set pay [expr {int(round($win_pay * 0.5))}]
        } else {
            set pay [expr {int(round($win_pay * 0.25))}]
        }

        # Sponsor/scout money is a WIN-ONLY bonus and never applies to botboss.
        set sponsor 0
        set sponsor_kind none
        if {$winner eq $side && $type ne "botboss"} {
            lassign [::fight::sponsor_bonus $type] sponsor sponsor_kind
            incr pay $sponsor
            incr pbonus($k) $sponsor
        }
        # A full, matching Elite-or-better gear set doubles this fighter's
        # entire cash prize for the fight -- base payout AND sponsor bonus
        # alike. ANY single Legendary-tier piece triples it instead, full
        # set or not -- takes priority over the Elite-set double, doesn't
        # stack with it. See gear_cash_mult.
        set pay [expr {int(round($pay * [::fight::gear_cash_mult $k]))}]
        incr ::fight::pmoney($k) $pay

        if {$winner eq ""} {
            ::fight::statadd $k draws 1
            set xp [expr {$xp_loss * 2}]
        } elseif {$winner eq $side} {
            ::fight::statadd $k wins 1
            ::fight::statadd $k kos 1
            switch -- $type {
                boss {
                    ::fight::statadd $k bosswins 1
                    set xp $xp_boss_base
                }
                botboss {
                    ::fight::statadd $k botbosswins 1
                    set xp $xp_botboss_base
                    ::fight::say $chan "\002$::fight::f_nick($id,$side) just beat the bot itself. That's the game.\002"
                }
                default { set xp [expr {$xp_win_base + 5 * $::fight::f_lvl($id,$other)}] }
            }
        } else {
            ::fight::statadd $k losses 1
            ::fight::statadd $k koed 1
            set xp $xp_loss
        }
        # NOTE: boss fights used to pay double XP across every outcome
        # (win/draw/loss) here. Removed -- a boss win now pays a flat
        # xp_boss_base (2500), not doubled.

        set gained [::fight::add_xp $k $xp]
        set msg "$::fight::f_nick($id,$side): +\$$pay (now \$$::fight::pmoney($k)), +$xp XP"
        if {$sponsor_kind eq "scouted"} {
            append msg " -- SPONSOR SCOUT! You've been scouted -- here is your \$$sponsor bonus."
        } elseif {$sponsor > 0} {
            append msg " -- sponsor bonus +\$$sponsor"
        }
        if {$gained > 0} {
            append msg " -- \002LEVEL UP to L[::fight::level $k]!\002 (max HP now [::fight::max_hp $k])"
        }
        append msg [::fight::affordable_gear_note $k]
        ::fight::say $chan "$msg"

        # FEATURE 8 -- every real human who WINS any fight gets a (very)
        # small roll for an Artifact drop, win only, not a loss/draw.
        if {$winner eq $side} { ::fight::maybe_drop_artifact $chan $::fight::f_nick($id,$side) $k }
    }

    ::fight::clear_fight $id
    ::fight::save_data
}

# FEATURE 8 -- rolls artifact_drop_pct% for THIS fighter specifically, on
# every eligible win, independently of whether anyone else has ever found
# one. Not exclusive -- every player has the same shot at their own
# Artifact, and there is no cap on how many fighters can own one at once.
# Silently does nothing if this fighter already has theirs (no double-
# drops for the same player), or if they're below level artifact_min_level
# (the Artifact only starts dropping at 20+, never before). Called only for
# a WIN, from end_fight.
proc ::fight::maybe_drop_artifact {chan nick idkey} {
    variable artifact_drop_pct
    variable artifact_min_level
    if {$idkey eq ""} { return }
    if {[::fight::has_artifact $idkey]} { return }
    if {[::fight::level $idkey] < $artifact_min_level} { return }
    if {[::fight::rrange 1 10000] > int($artifact_drop_pct * 100)} { return }
    set ::fight::partifact($idkey) 1
    ::fight::say $chan "\002\/\/ ARTIFACT DROP \/\/\002 $nick has found \002the Artifact\002 -- ten tiers past Legendary. Their combined gear stats just got a flat +50% across the board. (\"!fight gear $nick\" to see it.) Anyone can find their own -- this doesn't take it off the table for anyone else."
    ::fight::save_data
}

# ============================================================================
#  STARTING FIGHTS
# ============================================================================

# Shared by open_call_resolve (two open-call joiners matched against each
# other) -- the one place that starts a real PvP fight.
proc ::fight::begin_pvp_match {chan akey ashownick bkey bnick} {
    # A display nick may have changed since it was captured; prefer
    # whatever we last saw so the fight header isn't stale.
    set ashow [if {[info exists ::fight::pnick($akey)]} {set ::fight::pnick($akey)} {set ashownick}]
    ::fight::start_fight $chan pvp \
        $akey $ashow human [::fight::level $akey] \
        $bkey $bnick human [::fight::level $bkey] 0 0
}

# Starts a cpu sparring match for $idkey. Shared by cmd_cpu and
# open_call_resolve (one open-call joiner -> CPU rather than a fight
# against nobody). The open-call path used to have its own copy that skipped
# cpu_stat_mult and the FEATURE 11 low-level nerf, so a lone joiner got a
# stronger CPU than "!fight cpu" would have given them.
proc ::fight::begin_cpu_match {chan idkey nick} {
    lassign [::fight::pick_weaker_cpu $idkey] cpu_name cpu_level
    set cpu_hp [expr {$::fight::base_hp + ($cpu_level - 1) * $::fight::hp_per_level}]
    set cpu_hp [expr {int($cpu_hp * $::fight::cpu_stat_mult)}]
    if {$cpu_hp < 1} { set cpu_hp 1 }

    # FEATURE 11 -- a level 1-2 challenger gets a further-weakened CPU: HP
    # here, damage/defense once the fight state exists below (see
    # f_cpu_lowbie / resolve_attack).
    set plvl [::fight::level $idkey]
    set lowbie [expr {$plvl <= $::fight::cpu_lowbie_max_level}]
    if {$lowbie} {
        set cpu_hp [expr {int($cpu_hp * $::fight::cpu_lowbie_stat_mult)}]
        if {$cpu_hp < 1} { set cpu_hp 1 }
    }
    ::fight::say $chan "\002$nick gets a weaker CPU matchup: $cpu_name (L$cpu_level, $cpu_hp HP).\002" $nick

    ::fight::start_fight $chan cpu \
        $idkey $nick "human" $plvl \
        "" "CPU: $cpu_name" "cpu" $cpu_level 0 $cpu_hp

    if {$lowbie && [info exists ::fight::fightof($chan)]} {
        set ::fight::f_cpu_lowbie($::fight::fightof($chan)) 1
    }
}

# !fight cpu -- fight a weaker player profile controlled by the built-in CPU.
# FEATURE 12 -- the target's LEVEL is always exactly 2-3 below the
# challenger's own level, never just "some weaker player" -- picking from the
# whole below-you pool let the gap swing wildly (a max-level fighter could
# draw a fresh level-1 name). A real player at that target level supplies
# the flavor name when one exists; otherwise it's the generic "Sparring
# Rookie" at that same level. Either way, no real player's record, cash,
# gear, or fight state is modified -- only their name/level get borrowed.
proc ::fight::pick_weaker_cpu {idkey} {
    variable cpu_min_level
    variable cpu_level_delta
    variable cpu_names
    set plvl [::fight::level $idkey]
    # Randomized cpu_level_delta..cpu_level_delta+1 levels below (FEATURE 6).
    set delta [::fight::rrange $cpu_level_delta [expr {$cpu_level_delta + 1}]]
    set lvl [expr {$plvl - $delta}]
    if {$lvl < $cpu_min_level} { set lvl $cpu_min_level }

    # Always seed the pool with the flavor names, then add any real
    # registered players sitting at the matched level -- keeps the draw
    # varied instead of always landing on whichever one or two players
    # happen to be parked at that level.
    set pool $cpu_names
    foreach row [::fight::leaderboard] {
        lassign $row targetkey targetlvl targetxp
        if {$targetkey eq $idkey} { continue }
        if {$targetlvl != $lvl} { continue }
        set targetnick [if {[info exists ::fight::pnick($targetkey)]} {set ::fight::pnick($targetkey)} {set targetkey}]
        lappend pool $targetnick
    }

    return [list [lindex $pool [::fight::rrange 0 [expr {[llength $pool] - 1}]]] $lvl]
}

proc ::fight::cmd_cpu {nick host hand chan} {
    if {[::fight::fight_active $chan]} {
        ::fight::say $chan "There's already a fight going in here." $nick
        return
    }
    if {[::fight::open_call_active $chan]} {
        ::fight::say $chan "There's an open call running in here -- \"!fight join\" instead, or wait for it to close." $nick
        return
    }

    set idkey [::fight::get_idkey $nick $host $hand]
    ::fight::ensure_fighter $idkey $nick $host $hand
    if {[::fight::is_busy $idkey]} {
        ::fight::say $chan "$nick is already in a fight." $nick
        return
    }
    ::fight::begin_cpu_match $chan $idkey $nick
}

# FEATURE 1 -- "!fight autofight cpu|boss|botboss" starts that fight type
# exactly like cmd_cpu/cmd_boss/cmd_botboss (botboss still fully gated on
# level + gear -- autofight is not a way around that), then immediately
# flips the caller's side to autopilot so the whole thing plays out via the
# AI without anyone needing to /msg a move. Channel output reads
# identically to a normal fight (same round pacing, same announcements) --
# just nobody's typing.
proc ::fight::cmd_autofight {nick host hand chan which} {
    set which [string tolower [string trim $which]]
    if {$which ni {cpu boss botboss}} {
        ::fight::say $chan "Usage: !fight autofight <cpu|boss|botboss>" $nick
        return
    }
    # Checked up front: the cmd_* call below refuses a busy fighter, but the
    # lookup after it would then find their EXISTING fight (e.g. in another
    # channel, via "/msg bot fight #other autofight cpu") and silently flip
    # that one to autopilot instead.
    set idkey [::fight::get_idkey $nick $host $hand]
    if {[::fight::is_busy $idkey]} {
        ::fight::say $chan "$nick is already in a fight." $nick
        return
    }
    switch -- $which {
        boss    { ::fight::cmd_boss    $nick $host $hand $chan }
        cpu     { ::fight::cmd_cpu     $nick $host $hand $chan }
        botboss { ::fight::cmd_botboss $nick $host $hand $chan }
    }
    set live [::fight::live_fight_of $idkey]
    if {$live eq ""} { return }
    lassign $live id side
    set ::fight::f_autopilot($id,$side) 1
    ::fight::say $chan "$nick is on \002autopilot\002 for this fight -- the bot fights it out for them. Send \"auto\" by /msg any time to take back over." $nick
    if {$::fight::f_move($id,$side) eq ""} {
        ::fight::ai_submit $id $side 0.45 30
        ::fight::check_round_ready $id
    }
}

proc ::fight::cmd_boss {nick host hand chan} {
    variable boss_cooldown_secs
    variable boss_hp_base
    variable boss_hp_per_level
    if {[::fight::fight_active $chan]} {
        ::fight::say $chan "There's already a fight going in here." $nick
        return
    }
    if {[::fight::open_call_active $chan]} {
        ::fight::say $chan "There's an open call running in here -- \"!fight join\" instead, or wait for it to close." $nick
        return
    }
    set idkey [::fight::get_idkey $nick $host $hand]
    ::fight::ensure_fighter $idkey $nick $host $hand
    if {[::fight::is_busy $idkey]} {
        ::fight::say $chan "$nick is already in a fight." $nick
        return
    }
    set left [::fight::cooldown_left "boss:$idkey" $boss_cooldown_secs]
    if {$left > 0} {
        ::fight::say $chan "$nick is still catching their breath -- ${left}s before the next boss." $nick
        return
    }
    ::fight::cooldown_ok "boss:$idkey" $boss_cooldown_secs

    set blvl [::fight::boss_level_for $idkey]
    set bhp  [expr {$boss_hp_base + $blvl * $boss_hp_per_level}]
    set bhp_mult $::fight::boss_stat_mult
    if {[::fight::has_any_legendary_gear $idkey]} {
        set bhp_mult [expr {$bhp_mult * $::fight::boss_legendary_stat_mult}]
    }
    set bhp  [expr {int($bhp * $bhp_mult)}]
    if {$bhp < 1} { set bhp 1 }
    set bname [::fight::boss_name]
    ::fight::say $chan "\002$nick steps up to face $bname (L$blvl, $bhp HP)!\002 Bosses hit hard and read you fast -- but they pay the best XP." $nick
    ::fight::start_fight $chan boss \
        $idkey $nick "human" [::fight::level $idkey] \
        ""     $bname "boss" $blvl 0 $bhp
}

# "!fight botboss" -- the flagship boss fight, against $::botnick itself.
# Gated on character level (25+) AND gear (see overall_gear_tier), and the
# gear half is a hard pass/fail: below full Legendary (every slot), it's
# refused outright -- no coin flip, no partial credit for full Elite, and
# owning the Artifact no longer substitutes for it. At or above that gear
# (and that level), it's the genuine fight, through the normal engine.
proc ::fight::cmd_botboss {nick host hand chan} {
    variable gear_tier_names
    variable botboss_cooldown_secs
    variable botboss_min_char_level
    variable botboss_level
    variable botboss_hp_base
    variable botboss_hp_per_level
    if {[::fight::fight_active $chan]} {
        ::fight::say $chan "There's already a fight going in here." $nick
        return
    }
    if {[::fight::open_call_active $chan]} {
        ::fight::say $chan "There's an open call running in here -- \"!fight join\" instead, or wait for it to close." $nick
        return
    }
    set idkey [::fight::get_idkey $nick $host $hand]
    ::fight::ensure_fighter $idkey $nick $host $hand
    if {[::fight::is_busy $idkey]} {
        ::fight::say $chan "$nick is already in a fight." $nick
        return
    }
    set left [::fight::cooldown_left "botboss:$idkey" $botboss_cooldown_secs]
    if {$left > 0} {
        ::fight::say $chan "$nick just tried $::botnick -- ${left}s before another shot." $nick
        return
    }

    # Character-level floor -- on top of the gear gate below. Gear is
    # money-only (buyable at any level), so this is what actually keeps a
    # low-level fighter with a fat wallet out of this fight.
    set clvl [::fight::level $idkey]
    if {$clvl < $botboss_min_char_level} {
        ::fight::say $chan "$nick isn't ready for this. $::botnick won't take the fight below character level \002$botboss_min_char_level\002 (currently L$clvl) -- gear alone isn't enough. Go earn some XP." $nick
        return
    }

    # The gate is the player's REAL equipped gear only -- overall_gear_tier
    # (the honest worst-slot rank). Owning the Artifact no longer counts
    # as, or substitutes for, full Legendary here. maxtier is computed
    # here, not stored as a separate constant, so
    # it always tracks gear_tier_names automatically if that ladder is
    # ever extended (see the CONFIG comment on gear_tier_costs).
    set maxtier [llength $gear_tier_names]
    set tier [::fight::overall_gear_tier $idkey]
    set need [::fight::gear_tier_name $maxtier]
    if {$tier < $maxtier} {
        ::fight::say $chan "$nick isn't geared for this. $::botnick won't take the fight below full \002$need\002 in EVERY slot -- no exceptions, full Elite included, owning the Artifact doesn't substitute. Check \"!fight gear $nick\" and \"!fight shop\"." $nick
        return
    }
    ::fight::cooldown_ok "botboss:$idkey" $botboss_cooldown_secs

    # Full Legendary in every slot -- the real fight. botboss is always
    # level 100, fixed -- never scaled to the challenger's own level (see
    # botboss_level in CONFIG). Even a fighter right at the level-25 floor
    # is fighting 75 levels up; that gap is what makes it a real fight at
    # every eligible level, not just a formality.
    set bhp [expr {$botboss_hp_base + $botboss_level * $botboss_hp_per_level}]
    ::fight::say $chan "\002$nick steps up to $::botnick -- full Legendary gear. This is the real thing.\002" $nick
    ::fight::start_fight $chan botboss \
        $idkey $nick "human" [::fight::level $idkey] \
        ""     $::botnick "botboss" $botboss_level 0 $bhp
}

proc ::fight::cmd_forfeit {nick host hand chan} {
    variable money_on_forfeit
    set idkey [::fight::get_idkey $nick $host $hand]
    set live [::fight::live_fight_of $idkey]
    if {$live eq ""} {
        ::fight::say $chan "$nick isn't in a fight." $nick
        return
    }
    lassign $live id side
    set fchan $::fight::f_chan($id)
    set other [expr {$side eq "A" ? "B" : "A"}]
    set type $::fight::f_type($id)
    set pay [::fight::money_for_type $type $::fight::f_lvl($id,$other)]

    ::fight::say $fchan "\002$::fight::f_nick($id,$side) throws in the towel.\002 $::fight::f_nick($id,$other) takes it."

    ::fight::statadd $idkey fights 1
    ::fight::statadd $idkey losses 1
    ::fight::statadd $idkey forfeits 1
    if {$money_on_forfeit} {
        set fpay $pay
        set fpay [expr {int(round($fpay * [::fight::gear_cash_mult $idkey]))}]
        incr ::fight::pmoney($idkey) $fpay
        ::fight::say $fchan "$::fight::f_nick($id,$side): +\$$fpay (now \$$::fight::pmoney($idkey), you still showed up)[::fight::affordable_gear_note $idkey]"
    }
    # The other side, if it's a real fighter, gets the normal win.
    set okey $::fight::f_side($id,$other)
    if {$okey ne ""} {
        ::fight::statadd $okey fights 1
        ::fight::statadd $okey wins 1
        set pay [expr {int(round($pay * [::fight::gear_cash_mult $okey]))}]
        incr ::fight::pmoney($okey) $pay
        set xp [expr {$::fight::xp_win_base + 5 * $::fight::f_lvl($id,$side)}]
        set gained [::fight::add_xp $okey $xp]
        set msg "$::fight::f_nick($id,$other): +\$$pay (now \$$::fight::pmoney($okey)), +$xp XP"
        if {$gained > 0} { append msg " -- \002LEVEL UP to L[::fight::level $okey]!\002" }
        append msg [::fight::affordable_gear_note $okey]
        ::fight::say $fchan "$msg"
    }
    ::fight::clear_fight $id
    ::fight::save_data
}

proc ::fight::cmd_status {chan {nick ""}} {
    if {![::fight::fight_active $chan]} {
        if {[::fight::open_call_active $chan]} {
            ::fight::reply $chan $nick "No fight yet, but there's an open call -- \"!fight join\" to step in."
            return
        }
        ::fight::reply $chan $nick "No fight running in here. Start one: bare !fight, !fight cpu, !fight boss, or wait for the next open call."
        return
    }
    set id $::fight::fightof($chan)
    set waiting {}
    foreach side {A B} {
        if {$::fight::f_move($id,$side) eq "" && $::fight::f_kind($id,$side) eq "human"} {
            lappend waiting $::fight::f_nick($id,$side)
        }
    }
    ::fight::reply $chan $nick "Round $::fight::f_round($id) -- $::fight::f_nick($id,A) $::fight::f_hp($id,A)/$::fight::f_max($id,A) HP vs $::fight::f_nick($id,B) $::fight::f_hp($id,B)/$::fight::f_max($id,B) HP"
    if {[llength $waiting] > 0} {
        ::fight::reply $chan $nick "Still waiting on: [join $waiting {, }]"
    }
}

# ============================================================================
#  OPEN CALL  (ambient auto-fights -- see the CONFIG comment on
#  autofight_per_day for the full picture: the bot posts an open, opt-in
#  call on its own throughout the day so the game stays alive even when
#  nobody's actively starting one with bare !fight)
# ============================================================================

proc ::fight::clear_open_call {chan} {
    if {[info exists ::fight::opencalltimer($chan)]} {
        catch { killutimer $::fight::opencalltimer($chan) }
        unset ::fight::opencalltimer($chan)
    }
    catch { unset ::fight::opencall($chan) }
}

proc ::fight::open_call {chan {starter ""}} {
    variable autofight_join_secs
    variable bot_marker
    set ::fight::opencall($chan) {}
    set ::fight::opencalltimer($chan) [utimer $autofight_join_secs [list ::fight::open_call_resolve $chan]]
    if {$starter ne ""} {
        set text "\002$starter wants a fight!\002 \"!fight join\" within ${autofight_join_secs}s to get matched."
    } else {
        set msg [lindex {
            "\002OPEN CALL!\002 The ring's empty -- who wants it? \"!fight join\" within %ds."
            "\002Anyone up for it?\002 Open call in the ring -- \"!fight join\", %ds to answer."
            "\002The floor is open.\002 Step up with \"!fight join\" -- %ds before it closes."
            "\002Nobody's fighting.\002 First to \"!fight join\" gets a match -- %ds window."
        } [::fight::rrange 0 3]]
        set text [format $msg $autofight_join_secs]
    }
    # Led with $bot_marker for the same reason MOVE prompts are -- so a
    # sparring bot (bot-to-bot autoplay 1) can reliably find this line and answer
    # it on its own, same as it answers move prompts and challenges. See
    # on_pubm.
    ::fight::say $chan "$bot_marker $text"
}

# Lets a player start a fight with the bare "!fight" command -- no target,
# no cpu/boss pick required. It opens the same join window as the bot's own
# ambient open call, but names the player who started it, and the starter
# is immediately entered as the first joiner (they typed the command
# wanting a fight, after all). From there it resolves exactly like any
# other open call: a second joiner within the window means real PvP,
# nobody else answering means a CPU sparring partner -- see
# open_call_resolve.
proc ::fight::cmd_open {nick host hand chan} {
    if {[::fight::fight_active $chan]} {
        ::fight::say $chan "There's already a fight going in here. Wait for it, or an op can !fight abort."
        return
    }
    if {[::fight::open_call_active $chan]} {
        ::fight::say $chan "There's already an open call running in here -- \"!fight join\" to step in."
        return
    }
    set idkey [::fight::get_idkey $nick $host $hand]
    ::fight::ensure_fighter $idkey $nick $host $hand
    if {[::fight::is_busy $idkey]} {
        ::fight::say $chan "$nick is already in a fight." $nick
        return
    }
    ::fight::open_call $chan $nick
    ::fight::cmd_join $nick $host $hand $chan
}

proc ::fight::cmd_join {nick host hand chan} {
    if {![::fight::open_call_active $chan]} {
        ::fight::say $chan "No open call running in here right now." $nick
        return
    }
    set idkey [::fight::get_idkey $nick $host $hand]
    ::fight::ensure_fighter $idkey $nick $host $hand
    if {[::fight::is_busy $idkey]} {
        ::fight::say $chan "$nick is already in a fight." $nick
        return
    }
    foreach entry $::fight::opencall($chan) {
        lassign $entry k n
        if {$k eq $idkey} {
            ::fight::say $chan "$nick is already in for this one." $nick
            return
        }
    }
    if {[llength $::fight::opencall($chan)] >= 2} {
        ::fight::say $chan "$nick, the floor's full for this call -- you're in line for the next one." $nick
        return
    }
    lappend ::fight::opencall($chan) [list $idkey $nick]
    set n [llength $::fight::opencall($chan)]
    if {$n == 1} {
        ::fight::say $chan "$nick steps up! Waiting to see if anyone else answers..."
    } else {
        ::fight::say $chan "$nick steps up too -- that's a match. Closing early!"
        if {[info exists ::fight::opencalltimer($chan)]} {
            catch { killutimer $::fight::opencalltimer($chan) }
            unset ::fight::opencalltimer($chan)
        }
        ::fight::open_call_resolve $chan
    }
}

# Closes the join window (early, if two already answered, or on the
# timer) and starts whatever it resolved to.
proc ::fight::open_call_resolve {chan} {
    if {![::fight::open_call_active $chan]} { return }
    set joiners $::fight::opencall($chan)
    ::fight::clear_open_call $chan

    # Belt-and-braces: cmd_open/cmd_cpu/cmd_boss/cmd_botboss all refuse to
    # start anything while an open call is active, so this shouldn't be
    # reachable -- but start_fight has no guard of its own (it just
    # overwrites fightof(chan)), so if some other path ever managed to
    # start a fight in this channel in the same tick, silently starting a
    # SECOND one here would orphan it rather than fail loudly. Bail
    # instead.
    if {[::fight::fight_active $chan]} {
        ::fight::say $chan "(open call cancelled -- a fight already started in here)"
        return
    }

    # A joiner may have become busy in the seconds since they typed "join"
    # (e.g. they were pulled into a manual challenge) -- drop anyone no
    # longer eligible rather than starting a fight for someone already in
    # one.
    set ready {}
    foreach entry $joiners {
        lassign $entry k n
        if {![::fight::is_busy $k]} { lappend ready $entry }
    }

    set extra [expr {[llength $joiners] - [llength $ready]}]
    switch -- [llength $ready] {
        0 {
            if {[llength $joiners] > 0} {
                # Real people wanted in and got yanked away -- that's a
                # different situation from nobody answering at all.
                ::fight::say $chan "Everyone who stepped up got pulled away -- no fight this time."
            } else {
                # True zero-joiners: nobody wanted it, so nothing fights.
                # (Previously this fell back to a CPU-vs-CPU exhibition
                # match; that's been dropped -- an empty room just stays
                # empty until someone actually steps up.)
                ::fight::say $chan "Nobody stepped up -- maybe next time."
            }
        }
        1 {
            lassign [lindex $ready 0] idkey nick
            ::fight::say $chan "Just $nick answered -- sparring partner it is."
            ::fight::begin_cpu_match $chan $idkey $nick
        }
        default {
            lassign [lindex $ready 0] akey anick
            lassign [lindex $ready 1] bkey bnick
            ::fight::begin_pvp_match $chan $akey $anick $bkey $bnick
        }
    }
    if {$extra > 0} {
        ::fight::say $chan "($extra dropped out before the bell -- catch the next call.)"
    }
}

# Once a minute: with no fight and no open call already running in a
# channel, there's an autofight_per_day/1440 chance this minute is the one.
# Same shape as homerunsmash.tcl's pitch scheduling and Duck Hunt's
# original "check the bushes" timer.
proc ::fight::check_for_autofight {args} {
    variable autofight_per_day
    foreach chan [channels] {
        if {![::fight::channel_ok $chan]} { continue }
        if {![botonchan $chan]} { continue }
        if {[::fight::fight_active $chan]} { continue }
        if {[::fight::open_call_active $chan]} { continue }
        if {[::fight::rrange 1 1440] <= $autofight_per_day} {
            ::fight::open_call $chan
        }
    }
}

# ============================================================================
#  MOVE SUBMISSION  (private -- this is the blind commit)
# ============================================================================

# FEATURE 1 -- toggles autopilot for the caller's CURRENT fight. Turning it
# on immediately submits an AI-chosen move for the current round (if one
# isn't in yet) and keeps auto-submitting every round after, until turned
# back off or the fight ends (f_autopilot is runtime-only -- see
# clear_fight -- so it never leaks into the next fight).
proc ::fight::toggle_autopilot {nick host hand} {
    set idkey [::fight::get_idkey $nick $host $hand]
    set live [::fight::live_fight_of $idkey]
    if {$live eq ""} {
        if {![::fight::cooldown_ok "nofight:$idkey" $::fight::nofight_notice_secs]} { return }
        putserv "NOTICE $nick :You're not in a fight right now. Start one, or use \"!fight autofight cpu\" / \"!fight autofight boss\" / \"!fight autofight botboss\" to begin already on autopilot."
        return
    }
    lassign $live id side
    set on [expr {[info exists ::fight::f_autopilot($id,$side)] && $::fight::f_autopilot($id,$side)}]
    if {$on} {
        set ::fight::f_autopilot($id,$side) 0
        putserv "NOTICE $nick :Autopilot OFF -- you're back to picking your own moves."
        return
    }
    set ::fight::f_autopilot($id,$side) 1
    putserv "NOTICE $nick :Autopilot ON -- the bot will fight the rest of this bout for you. Send \"auto\" again any time to take back over."
    if {$::fight::f_move($id,$side) eq ""} {
        ::fight::ai_submit $id $side 0.45 30
        ::fight::check_round_ready $id
    }
}

# FEATURE 7 -- consumes one health potion (if the caller has one) and sets
# their CURRENT fight HP to max. Does nothing outside an active fight --
# ppotions is a persistent stock, but the heal itself only makes sense
# against a live f_hp/f_max.
proc ::fight::use_potion {nick host hand} {
    variable potion_cooldown_secs
    set idkey [::fight::get_idkey $nick $host $hand]
    ::fight::ensure_fighter $idkey $nick $host $hand
    set live [::fight::live_fight_of $idkey]
    if {$live eq ""} {
        if {![::fight::cooldown_ok "nofight:$idkey" $::fight::nofight_notice_secs]} { return }
        putserv "NOTICE $nick :You're not in a fight right now -- nothing to heal."
        return
    }
    lassign $live id side
    if {![info exists ::fight::ppotions($idkey)] || $::fight::ppotions($idkey) < 1} {
        putserv "NOTICE $nick :No health potions on hand -- \"!fight buy potion\" in channel."
        return
    }
    set now [clock seconds]
    if {[info exists ::fight::potion_last_use($idkey)]} {
        set wait [expr {$potion_cooldown_secs - ($now - $::fight::potion_last_use($idkey))}]
        if {$wait > 0} {
            putserv "NOTICE $nick :Potion's still cooling down -- wait ${wait}s before chugging another."
            return
        }
    }
    incr ::fight::ppotions($idkey) -1
    set ::fight::potion_last_use($idkey) $now
    set ::fight::f_hp($id,$side) $::fight::f_max($id,$side)
    set chan $::fight::f_chan($id)
    ::fight::say $chan "\002$::fight::f_nick($id,$side) chugs a health potion -- back to full HP!\002 ($::fight::ppotions($idkey) left)"
    ::fight::save_data
}

proc ::fight::submit_move {nick host hand attack guard} {
    set idkey [::fight::get_idkey $nick $host $hand]
    set live [::fight::live_fight_of $idkey]
    if {$live eq ""} {
        if {![::fight::cooldown_ok "nofight:$idkey" $::fight::nofight_notice_secs]} { return }
        putserv "NOTICE $nick :You're not in a fight right now."
        return
    }
    lassign $live id side
    if {$::fight::f_move($id,$side) ne ""} {
        putserv "NOTICE $nick :You've already committed this round -- no takebacks."
        return
    }
    set attack [string tolower $attack]
    set guard  [string tolower $guard]
    if {![::fight::is_attack $attack] || ![::fight::is_defense $guard]} {
        putserv "NOTICE $nick :Need one attack and one guard. Attacks: [join $::fight::attacks {, }]. Guards: [join $::fight::defenses {, }]."
        return
    }
    set ::fight::f_move($id,$side) [list $attack $guard]
    putserv "NOTICE $nick :Locked in: $attack / $guard. Waiting on the other corner."
    ::fight::check_round_ready $id
}

# Tries to read $words as a move ("kick block", "move kick block", or the
# swapped "block kick"); submits it if so. Shared by every directed-message
# path -- plain /msg, /NOTICE, and the fallback inside the PM/notice
# command dispatcher below -- so "not a command" always lands here the same
# way. Silently does nothing if $words doesn't look like a move at all, so
# the bot doesn't editorialize on every private line it gets.
proc ::fight::try_submit_move {nick uhost hand words} {
    if {[llength $words] == 0} { return }
    if {[string equal -nocase [lindex $words 0] "move"]} {
        set words [lrange $words 1 end]
    }
    if {[llength $words] == 0} { return }

    # FEATURE 1/7 -- "auto" (toggle autopilot for the rest of THIS fight)
    # and "potion" (full-heal from stock) are handled here rather than
    # through run_trigger, on purpose: run_trigger hard-locks out every
    # !fight command word the instant a battle is live (see its HARD LOCK
    # comment), but a fighter needs BOTH of these mid-fight. This private
    # /msg path is the one door that stays open during combat.
    set w0 [string tolower [lindex $words 0]]
    if {$w0 eq "auto" && [llength $words] == 1} {
        ::fight::toggle_autopilot $nick $uhost $hand
        return
    }
    if {$w0 eq "potion" && [llength $words] == 1} {
        ::fight::use_potion $nick $uhost $hand
        return
    }

    if {[llength $words] < 2} { return }
    set a [string tolower [lindex $words 0]]
    set g [string tolower [lindex $words 1]]
    if {![::fight::is_attack $a] && ![::fight::is_defense $a]} { return }
    # Tolerate "block kick" as well as "kick block".
    if {[::fight::is_defense $a] && [::fight::is_attack $g]} {
        set tmp $a ; set a $g ; set g $tmp
    }
    ::fight::submit_move $nick $uhost $hand $a $g
}

# /msg catch-all. Eggdrop only calls this for a message whose first word
# didn't match a specific "msg" bind (see ::fight::msg_trigger / msg_help
# below), so by the time this fires it's already known not to be
# "fight"/"!fight"/"fighthelp"/"!fighthelp" -- safe to try it as a move.
proc ::fight::msg_any {nick uhost hand text} {
    set words [regexp -all -inline {\S+} $text]
    ::fight::try_submit_move $nick $uhost $hand $words
}

# ============================================================================
#  DISPLAY
# ============================================================================

proc ::fight::rank_title {level} {
    if {$level >= 40} { return "Legend" }
    if {$level >= 30} { return "Champion" }
    if {$level >= 22} { return "Contender" }
    if {$level >= 15} { return "Ranked" }
    if {$level >= 10} { return "Pro" }
    if {$level >= 5}  { return "Journeyman" }
    if {$level >= 2}  { return "Amateur" }
    return "Rookie"
}

proc ::fight::leaderboard {} {
    set rows {}
    foreach idkey [array names ::fight::pstats] {
        lappend rows [list $idkey [::fight::level $idkey] $::fight::pxp($idkey)]
    }
    # Level first, XP as the tiebreak.
    return [lsort -integer -decreasing -index 1 \
            [lsort -integer -decreasing -index 2 $rows]]
}

# Same fighter pool, ranked by cash on hand instead of level/XP -- a
# separate ladder so grinding cpu/boss/PvP fights for cash is its own kind
# of bragging right, distinct from levelling up.
proc ::fight::leaderboard_cash {} {
    set rows {}
    foreach idkey [array names ::fight::pstats] {
        set m [expr {[info exists ::fight::pmoney($idkey)] ? $::fight::pmoney($idkey) : 0}]
        lappend rows [list $idkey $m]
    }
    return [lsort -integer -decreasing -index 1 $rows]
}

proc ::fight::cmd_top {chan n} {
    if {![string is integer -strict $n] || $n < 1} { set n 5 }
    if {$n > 15} { set n 15 }
    set rows [::fight::leaderboard]
    if {[llength $rows] == 0} { ::fight::say $chan "Nobody's fought yet."; return }
    set out {}
    set i 0
    foreach r $rows {
        incr i
        if {$i > $n} { break }
        lassign $r idkey lvl xp
        set nm [if {[info exists ::fight::pnick($idkey)]} {set ::fight::pnick($idkey)} {set idkey}]
        lappend out "\002$i.\002 $nm L$lvl ([::fight::statget $idkey wins]-[::fight::statget $idkey losses])"
    }
    ::fight::say $chan "Top [llength $out] by level: [join $out {  |  }]"
}

proc ::fight::cmd_top_cash {chan n} {
    if {![string is integer -strict $n] || $n < 1} { set n 5 }
    if {$n > 15} { set n 15 }
    set rows [::fight::leaderboard_cash]
    if {[llength $rows] == 0} { ::fight::say $chan "Nobody's fought yet."; return }
    set out {}
    set i 0
    foreach r $rows {
        incr i
        if {$i > $n} { break }
        lassign $r idkey cash
        set nm [if {[info exists ::fight::pnick($idkey)]} {set ::fight::pnick($idkey)} {set idkey}]
        lappend out "\002$i.\002 $nm \$$cash"
    }
    ::fight::say $chan "Top [llength $out] by cash: [join $out {  |  }]"
}

proc ::fight::cmd_stats {chan nick query} {
    set target [if {$query eq ""} {set nick} {set query}]
    set idkey [::fight::find_idkey_by_nick $target]
    if {$idkey eq ""} {
        ::fight::say $chan "No record for \"$target\" yet -- !fight cpu to get started." $nick
        return
    }
    set lvl [::fight::level $idkey]
    set w [::fight::statget $idkey wins]
    set l [::fight::statget $idkey losses]
    set d [::fight::statget $idkey draws]
    set tot [expr {$w + $l + $d}]
    set pct [expr {$tot > 0 ? int(100.0 * $w / $tot) : 0}]
    ::fight::say $chan "--- $target -- L$lvl [::fight::rank_title $lvl] ---"
    ::fight::say $chan "\0021.\002 Record: ${w}W-${l}L-${d}D (${pct}%) | KOs:[::fight::statget $idkey kos] KO'd:[::fight::statget $idkey koed] | Bosses beaten:[::fight::statget $idkey bosswins] | \002Bot beaten:[::fight::statget $idkey botbosswins]\002 | Forfeits:[::fight::statget $idkey forfeits]"
    ::fight::say $chan "\0022.\002 Damage dealt:[::fight::statget $idkey dmgdealt] taken:[::fight::statget $idkey dmgtaken] | Max HP:[::fight::max_hp $idkey] | XP:$::fight::pxp($idkey)/[::fight::xp_needed $lvl] | Money:\$$::fight::pmoney($idkey) | Sponsor bonuses earned:\$$::fight::pbonus($idkey)"
}

# ============================================================================
#  ADMIN
# ============================================================================

proc ::fight::cmd_give {nick host hand chan target amount} {
    if {![::fight::isadmin $hand $chan]} {
        ::fight::say $chan "Only a channel op or bot master can adjust cash." $nick
        return
    }
    if {![string is integer -strict $amount]} {
        ::fight::say $chan "Usage: !fight give <nick> <amount>" $nick
        return
    }
    set idkey [::fight::find_idkey_by_nick $target]
    if {$idkey eq ""} { ::fight::say $chan "No record for \"$target\" yet." $nick; return }
    incr ::fight::pmoney($idkey) $amount
    if {$::fight::pmoney($idkey) < 0} { set ::fight::pmoney($idkey) 0 }
    ::fight::say $chan "$target's cash adjusted by \$$amount -- now \$$::fight::pmoney($idkey)."
    ::fight::save_data
}

proc ::fight::cmd_abort {hand chan} {
    if {![::fight::isadmin $hand $chan]} {
        ::fight::say $chan "Only a channel op or bot master can abort a fight."
        return
    }
    if {[::fight::open_call_active $chan]} {
        ::fight::clear_open_call $chan
        ::fight::say $chan "Open call cancelled."
        return
    }
    if {![::fight::fight_active $chan]} {
        ::fight::say $chan "Nothing running in here."
        return
    }
    set id $::fight::fightof($chan)
    ::fight::clear_fight $id
    ::fight::say $chan "Fight aborted. No records changed."
}

proc ::fight::cmd_mode {nick host hand chan newmode} {
    variable msg_mode
    if {![::fight::isadmin $hand $chan]} {
        ::fight::say $chan "Only a channel op or bot master can change the message mode." $nick
        return
    }
    set newmode [string tolower $newmode]
    if {$newmode eq ""} {
        putserv "PRIVMSG $chan :Current message mode: \002$msg_mode\002. Usage: !fight mode <channel|notice|pm|pmnotice>"
        return
    }
    if {[lsearch -exact {channel notice pm pmnotice} $newmode] < 0} {
        putserv "PRIVMSG $chan :Usage: !fight mode <channel|notice|pm|pmnotice> (currently \002$msg_mode\002)"
        return
    }
    set msg_mode $newmode
    # Always a raw, unconditional PRIVMSG -- if we just switched INTO pm or
    # notice mode, the confirmation still needs to actually reach the
    # channel that asked for it, not vanish into the new mode immediately.
    putserv "PRIVMSG $chan :Message mode set to \002$msg_mode\002 by $nick."
}

proc ::fight::cmd_merge {chan hand oldnick newnick} {
    if {![::fight::ismaster $hand]} {
        ::fight::say $chan "Only a bot master can merge fighter records."
        return
    }
    set oldkey [::fight::find_idkey_by_nick $oldnick]
    set newkey [::fight::find_idkey_by_nick $newnick]
    if {$oldkey eq ""} { ::fight::say $chan "No record for \"$oldnick\"."; return }
    if {$newkey eq ""} { ::fight::say $chan "No record for \"$newnick\"."; return }
    if {$oldkey eq $newkey} { ::fight::say $chan "Already the same record."; return }
    # merge_records moves oldkey's fight onto newkey; if newkey is in a
    # fight of its own that would overwrite (and orphan) newkey's entry.
    if {[::fight::is_busy $oldkey] || [::fight::is_busy $newkey]} {
        ::fight::say $chan "One of those fighters is in a fight right now -- merge after it ends."
        return
    }
    ::fight::merge_records $oldkey $newkey
    ::fight::say $chan "Merged $oldnick's record into $newnick."
    ::fight::save_data
}

proc ::fight::cmd_reset {chan hand} {
    if {![::fight::ismaster $hand]} {
        ::fight::say $chan "Only a bot master can wipe this game's data -- it affects every channel and every fighter."
        return
    }
    # NOTE: deliberately "unset" + "array set ... {}" here, NOT
    # "array unset ::fight::$a". A full "array unset" on a namespaced array
    # reached through a substituted name (as $a is here, from the foreach)
    # hits a real Tcl core quirk around namespace variable-table cleanup --
    # it can throw "can't set ...: parent namespace doesn't exist" on the
    # very next command that touches that same array, which is exactly
    # what "array set ::fight::$a {}" right after it is. Plain "unset"
    # doesn't share that bug. See ::fight::cmd_reset's Tcl error history.
    # Any fight still running references records that are about to vanish;
    # left alone, end_fight would recreate half-wiped records through
    # statadd/ensure_fighter and hand out payouts against them, and every
    # participant would keep a dangling infight entry. Drop live fights
    # first -- unscored, exactly as a rehash/restart does.
    foreach c [array names ::fight::fightof] {
        catch { ::fight::clear_fight $::fight::fightof($c) }
        catch { unset ::fight::fightof($c) }
    }
    foreach c [array names ::fight::opencall] { ::fight::clear_open_call $c }

    # plastseen and potion_last_use were missing from this list, so a full
    # reset left one stale entry per wiped fighter behind -- enough for the
    # very next cmd_sweepidle to consider brand-new records "already seen"
    # at an old timestamp.
    foreach a {pnick phost phosts phand pmoney plevel pxp pgear pstats
               ppotions pbonus pimmune partifact plastseen potion_last_use
               last_action_at} {
        catch { unset ::fight::$a }
        array set ::fight::$a {}
    }
    ::fight::say $chan "All fighter data wiped. Everyone starts at L1."
    ::fight::save_data
}

# Wipes ONE fighter's record -- level, XP, cash, gear, potions, immunity
# pick, Artifact, and W/L stats -- back to nonexistent (they'll be
# recreated fresh at L1 the next time they play). Unlike cmd_reset this
# only touches the named idkey, so plain "array unset ::fight::pstats
# $idkey" (fixed array name, indexed) is used throughout -- NOT the
# substituted-array-name form ("array unset ::fight::$a") that cmd_reset's
# comment warns is bugged; here the array name is never substituted, so
# that quirk doesn't apply. Same list of arrays as cmd_reset.
proc ::fight::cmd_resetplayer {nick host hand chan target} {
    if {![::fight::ismaster $hand]} {
        ::fight::say $chan "Only a bot master can reset one fighter's data." $nick
        return
    }
    set idkey [::fight::find_idkey_by_nick $target]
    if {$idkey eq ""} { ::fight::say $chan "No record for \"$target\" yet." $nick; return }

    # If they're sitting in a live fight, drop it first rather than leaving
    # that fight pointing at a record that's about to vanish -- same
    # unscored drop as a restart/rehash (no win/loss/XP/cash change for
    # either side). See clear_fight / drop_stale_runtime_state.
    set droppedchan ""
    if {[info exists ::fight::infight($idkey)]} {
        set id $::fight::infight($idkey)
        if {[info exists ::fight::f_chan($id)]} { set droppedchan $::fight::f_chan($id) }
        ::fight::clear_fight $id
    }

    array unset ::fight::pstats    $idkey
    array unset ::fight::pmoney    $idkey
    array unset ::fight::pgear     $idkey
    array unset ::fight::plevel    $idkey
    array unset ::fight::pxp       $idkey
    array unset ::fight::pnick     $idkey
    array unset ::fight::phost     $idkey
    array unset ::fight::phosts    $idkey
    array unset ::fight::phand     $idkey
    array unset ::fight::ppotions  $idkey
    array unset ::fight::pbonus    $idkey
    array unset ::fight::pimmune   $idkey
    array unset ::fight::partifact $idkey
    # plastseen/potion_last_use were missed here (cmd_sweepidle does clear
    # them), leaving a "wiped" fighter with a stale last-seen timestamp and
    # a live potion cooldown carried into their fresh L1 record.
    array unset ::fight::plastseen      $idkey
    array unset ::fight::potion_last_use $idkey

    putlog "\[fight\] $nick reset fighter record $idkey ($target)"
    if {$droppedchan ne ""} {
        ::fight::say $chan "$target's fighter data wiped -- back to a fresh L1. (Their in-progress fight in $droppedchan was dropped, unscored.)"
    } else {
        ::fight::say $chan "$target's fighter data wiped -- back to a fresh L1."
    }
    ::fight::save_data
}

# Opt-in cleanup for the unbounded growth in pnick/pmoney/pxp/etc: every
# distinct idkey that ever plays gets a permanent record and nothing here
# ever removes one automatically. That's correct for real players (it's
# their progression), but a burst of one-off/throwaway/spam nicks against
# !fight commands creates the same kind of record forever, with no cap.
#
# This does NOT run on a timer and does NOT delete anything by default --
# call it with "!fight sweepidle <days>" to preview (lists what WOULD be
# wiped), and "!fight sweepidle <days> CONFIRM" to actually wipe. Same
# per-idkey array list as cmd_resetplayer, so a swept record is
# indistinguishable from a manually reset one.
#
# Idle is judged from plastseen(idkey), stamped by ensure_fighter on every
# touch. A record with no plastseen entry (only possible right after a
# fresh load, before that fighter has played again this run) is treated
# as "just seen" and skipped -- so restarting the bot can never itself
# cause a mass wipe; a fighter has to go genuinely untouched across a
# real gap in wall-clock time.
proc ::fight::cmd_sweepidle {nick chan days confirmed} {
    variable plastseen
    variable pnick
    set cutoff [expr {[clock seconds] - ($days * 86400)}]
    set candidates {}
    foreach idkey [array names pnick] {
        if {[::fight::is_busy $idkey]} { continue }
        if {![info exists plastseen($idkey)]} { continue }
        if {$plastseen($idkey) < $cutoff} { lappend candidates $idkey }
    }
    if {![llength $candidates]} {
        ::fight::say $chan "No fighter records idle more than $days day(s)." $nick
        return
    }
    if {!$confirmed} {
        set names {}
        foreach idkey $candidates {
            lappend names [if {[info exists pnick($idkey)]} {set pnick($idkey)} {set idkey}]
        }
        set shown [join [lrange $names 0 19] ", "]
        if {[llength $names] > 20} { append shown ", ... ([expr {[llength $names]-20}] more)" }
        ::fight::say $chan "[llength $candidates] record(s) idle >$days day(s): $shown -- rerun with CONFIRM to wipe them." $nick
        return
    }
    foreach idkey $candidates {
        if {[::fight::is_busy $idkey]} { continue }
        array unset ::fight::pstats     $idkey
        array unset ::fight::pmoney     $idkey
        array unset ::fight::pgear      $idkey
        array unset ::fight::plevel     $idkey
        array unset ::fight::pxp        $idkey
        array unset ::fight::pnick      $idkey
        array unset ::fight::phost      $idkey
        array unset ::fight::phosts     $idkey
        array unset ::fight::phand      $idkey
        array unset ::fight::ppotions   $idkey
        array unset ::fight::pbonus     $idkey
        array unset ::fight::pimmune    $idkey
        array unset ::fight::partifact  $idkey
        array unset ::fight::plastseen  $idkey
        catch { array unset ::fight::potion_last_use $idkey }
        # This is also the natural place to drop this idkey's
        # last_action_at cooldown keys (help:$idkey, act:join:$idkey, ...)
        # -- otherwise a swept player's cooldown entries would outlive the
        # player record they belonged to, forever, since nothing else ever
        # removes them for a specific idkey (only the periodic
        # runtime_sweep age-based pass touches that array otherwise).
        # NOTE: match by exact string suffix, not [array names ... glob],
        # because idkey can be "n:<nick>" and IRC nicks may legally
        # contain "[" or "]" -- both glob-special in Tcl -- which would
        # otherwise silently break (or mismatch) the pattern.
        set suffix ":$idkey"
        set suflen [string length $suffix]
        foreach k [array names ::fight::last_action_at] {
            if {[string equal [string range $k end-[expr {$suflen-1}] end] $suffix]} {
                unset ::fight::last_action_at($k)
            }
        }
    }
    putlog "\[fight\] $nick swept [llength $candidates] idle fighter record(s) (>$days days): $candidates"
    ::fight::say $chan "Swept [llength $candidates] fighter record(s) idle more than $days day(s)." $nick
    ::fight::save_data
}

# ============================================================================
#  HELP  (always NOTICE or PRIVMSG to the asker, never the channel)
# ============================================================================

proc ::fight::cmd_help {nick chan {topic ""}} {
    variable helpword
    variable attacks
    variable defenses
    variable counters
    variable round_secs
    variable money_cpu
    variable money_boss
    variable money_pvp
    variable money_botboss
    variable money_per_level
    variable sponsor_bonus_min
    variable sponsor_bonus_max
    variable sponsor_scout_bonus
    variable botboss_min_char_level
    variable artifact_min_level
    set topic [string tolower $topic]
    switch -- $topic {
        rules -
        about -
        overview {
            set i 0
            ::fight::send_help $nick $chan "\002[incr i].\002 How this works -- every round BOTH fighters privately /msg the bot one attack AND one guard (your defense/block for the round). Neither of you can see the other's pick. The bot resolves both at once in channel."
            ::fight::send_help $nick $chan "\002[incr i].\002 Guess their attack and your guard blocks it clean -- you take nothing and they eat a counter. Guess wrong and it lands. That's the whole game: it's a read, not a reflex test."
            ::fight::send_help $nick $chan "\002[incr i].\002 Damage is heavy, so fights are quick -- most cpu/PvP fights are decided well before the 10-round bell rings it a draw (boss and botboss run to their own, longer caps). Leveling up raises your max HP AND your raw power (flat damage on every attack), and gear stacks on top of that -- see $helpword gear."
            ::fight::send_help $nick $chan "\002[incr i].\002 To submit your move, send this as a PRIVATE message, not in the channel: /msg $::botnick <attack> <guard> -- e.g. \"/msg $::botnick kick block\". Attacks: [join $attacks {, }]. Guards: [join $defenses {, }]. You get ${round_secs}s; miss it and the bot swings wild for you."
            ::fight::send_help $nick $chan "\002[incr i].\002 Start one: bare !fight opens the floor -- \"!fight join\" within the window to get matched (two joiners fight each other; if nobody else joins in time, the CPU steps in instead). That's the only way into PvP now -- no more targeted \"!fight <nick>\" challenge."
            ::fight::send_help $nick $chan "\002[incr i].\002 No partner needed: !fight cpu (easy, base \$$money_cpu at L1), !fight boss (hard, base \$$money_boss at L1), or !fight botboss (special, flat \$$money_botboss; sponsor bonus excluded). A PvP open-call match starts at \$$money_pvp. Normal payouts rise by \$$money_per_level per character level, and every normal win gets a random \$$sponsor_bonus_min-\$$sponsor_bonus_max sponsor bonus. There is a very rare \$$sponsor_scout_bonus scout bonus (a boss win doubles whichever sponsor bonus it rolls)."
            ::fight::send_help $nick $chan "\002[incr i].\002 The bot also posts its own open call from time to time so the game keeps moving when nobody's around; if truly nobody answers a call, it just closes. Pure opt-in, nobody's drafted into it."
            ::fight::send_help $nick $chan "\002[incr i].\002 Don't want to call every round yourself? \"!fight autofight cpu\", \"!fight autofight boss\", or \"!fight autofight botboss\" starts that fight already on autopilot -- the bot picks your moves for you. Mid-fight (any fight type, including PvP), send \"/msg $::botnick auto\" privately to toggle autopilot on or off for the rest of that fight. See $helpword cpu for why autofight does best against the CPU specifically."
            if {$::fight::require_nickserv} {
                ::fight::send_help $nick $chan "\002[incr i].\002 $helpword itself is open to anyone, but PLAYING requires a nick that's registered and identified with NickServ -- the bot verifies this with a WHOIS before any fight command goes through, and will tell you to register/identify if it can't confirm it."
            }
            ::fight::send_help $nick $chan "\002[incr i].\002 More: $helpword moves | $helpword combos | $helpword gear | $helpword boss | $helpword botboss | $helpword cpu | $helpword admin"
        }
        moves -
        combat {
            set i 0
            ::fight::send_help $nick $chan "\002[incr i].\002 Attacks: [join $attacks {, }].  Guards: [join $defenses {, }]."
            set rows {}
            foreach g $defenses { lappend rows "$g stops $counters($g)" }
            ::fight::send_help $nick $chan "\002[incr i].\002 The matchup table -- each guard stops exactly one attack: [join $rows {  |  }]"
            ::fight::send_help $nick $chan "\002[incr i].\002 Damage runs heavy -- fights are short. Bigger attacks hit harder but are punished harder when read: jab 14-22 (countered for 6), punch 24-34 (16), kick 34-48 (26), uppercut 46-66 (40). An uppercut into a clinch is a disaster -- that tradeoff IS the game."
            ::fight::send_help $nick $chan "\002[incr i].\002 A guard that's wrong isn't all equally wrong: kick shrugs off a slip (1.2x dmg, head movement doesn't stop a leg) but gets smothered by a clinch (0.6x, no room to kick); uppercut punishes a check hard (1.2x) but a block still eats a chunk of it (0.8x). Full combo list: $helpword combos."
            ::fight::send_help $nick $chan "\002[incr i].\002 Every attack has a small miss chance, a crit chance (1.5x damage), and a rarer SUPER HIT chance (2.2x damage) on top of that. Gear moves all of it, plus your flat damage, the damage you soak, and your max HP."
        }
        combos {
            variable combo_mult
            set i 0
            ::fight::send_help $nick $chan "\002[incr i].\002 Wrong-guard multipliers -- the exact counter (slip/jab, block/punch, check/kick, clinch/uppercut) is untouched, full block. Every OTHER attack/guard pair below is a hit, scaled by this:"
            foreach a $attacks {
                set row {}
                foreach g $defenses {
                    if {[info exists counters($g)] && $counters($g) eq $a} { continue }
                    lappend row "vs $g: [format %.2f [::fight::combo_mult_for $a $g]]x"
                }
                ::fight::send_help $nick $chan "\002[incr i].\002 $a -- [join $row {  |  }]"
            }
            ::fight::send_help $nick $chan "\002[incr i].\002 Below 1.0 = that guard still takes a bite out of it even though it didn't read you right. Above 1.0 = flat-out the wrong way to be standing."
        }
        gear -
        shop -
        money {
            set i 0
            ::fight::send_help $nick $chan "\002[incr i].\002 !fight shop lists every slot, your tier, and the next tier's price. !fight buy <slot> buys it. !fight gear \[nick\] shows what someone's wearing and their totals."
            ::fight::send_help $nick $chan "\002[incr i].\002 Gear only pays off as a full, matching 6-slot SET -- a single piece does nothing by itself. All 6 slots at the same tier is a flat +5% per tier (Rookie +5%, Beginner +10%, Veteran +15%, Elite +20%, Legendary +25%): gloves/boots = % more damage, wraps = more crit AND more SUPER HIT chance, mouthguard/headgear = % less damage taken, trunks = % more max HP. Mixed tiers across slots pay 0% until you match them up. Tiers get pricier as you climb and the ladder has no fixed end."
            ::fight::send_help $nick $chan "\002[incr i].\002 Gear stacks with your level: every level adds flat power (damage), max HP, a little crit and a little flat damage soak on its own, and gear piles more on top. Character level IS capped (L$::fight::player_level_cap) and XP stops banking once you're there -- gear is the only progression left after that. The gear ladder itself has no fixed end."
            ::fight::send_help $nick $chan "\002[incr i].\002 A full matching Elite (or better) 6-slot set DOUBLES every cash prize you earn, base payout and sponsor bonus alike. ANY single Legendary-tier slot TRIPLES it instead, no full set needed for that one -- it takes priority over the Elite double rather than stacking with it."
            ::fight::send_help $nick $chan "\002[incr i].\002 The Artifact (ten tiers past Legendary) can't be bought at any price -- it's an extremely rare drop from any win at character level $::fight::artifact_min_level+ (never before), and it's NOT one item shared by the whole game: every player has their own independent chance at their own copy, so any number of fighters can own one. Owning it adds a flat +50% bonus on top of your real equipped gear, on every track, no matter what you're actually wearing -- it does NOT grant immunity to anything, it just cuts 30% off every hit you take instead (PvE only, no effect in PvP). It is also the ONLY source of the permanent counter-immunity pick (\"!fight immunity\") -- Legendary gear alone does not grant one. \"!fight gear \[nick\]\" shows whether someone owns it, but never their immunity pick, which stays private."
            ::fight::send_help $nick $chan "\002[incr i].\002 Every completed fight pays: a \002win\002 gets the full payout, a \002draw\002 gets half of that, a \002loss\002 gets half of the draw (a quarter of the win). Normal payouts start at \$$money_cpu (CPU), \$$money_boss (boss), and \$$money_pvp (PvP) at L1, then rise by \$$money_per_level per level. Every normal win also gets a \$$sponsor_bonus_min-\$$sponsor_bonus_max sponsor bonus, win-only; the botboss is excluded from level-scaling and the sponsor bonus, but still pays out on a draw/loss the same way, off its own flat base. XP is paid on every outcome too, win or not."
        }
        boss {
            set i 0
            ::fight::send_help $nick $chan "\002[incr i].\002 !fight boss -- available any time, no partner needed. The boss is scaled to YOUR level -- usually a couple above you, occasionally rolled up to 5 above for a tougher-than-usual night -- with a big HP pool AND real innate defense, so it's meant to be a real fight."
            ::fight::send_help $nick $chan "\002[incr i].\002 Any fighter can damage it -- there's no gear requirement to land a hit. It pays the most XP in the game by a wide margin, and it reads your habits fast -- if you keep throwing the same attack, it WILL start guarding it. Mix it up."
            ::fight::send_help $nick $chan "\002[incr i].\002 Gear is what turns \"hard\" into \"a little easier\": strength (gloves/boots) punches through its defense, power (wraps) gets you more crits/supers, defense/hp keep you standing long enough to land them, speed (trunks) makes your own swings whiff less. A geared-up fighter finds the same boss noticeably easier -- but it's a genuine fight right up until you hit the top of the ladder."
            ::fight::send_help $nick $chan "\002[incr i].\002 One catch: ANY single Legendary-tier slot you're wearing, full matching set or not, makes THIS boss fight back 30% harder -- its HP, attack damage, innate defense, and crit/super-hit odds all get boosted. Picking up Legendary gear, even a full set, isn't a free win against the boss; it earns you a tougher one."
            ::fight::send_help $nick $chan "\002[incr i].\002 No gear grants immunity to THIS boss, or anything else -- not full Legendary, not the Artifact. Every boss fight is always genuinely losable and a round-cap bell is always a real draw, whatever you're wearing. Legendary gear (see above) and the Artifact's flat 30% damage cut (artifact_dmg_reduction, against every opponent) only ever REDUCE what gets through, never zero it."
            ::fight::send_help $nick $chan "\002[incr i].\002 There's a short breather between boss fights, purely so nobody floods the channel with them. For the toughest fight in the game -- which DOES gate on gear -- see $helpword botboss."
        }
        botboss {
            variable money_botboss
            variable gear_legendary_bonus_mult
            variable botboss_min_char_level
            set i 0
            ::fight::send_help $nick $chan "\002[incr i].\002 \"!fight botboss\" puts you up against $::botnick itself -- the special boss fight. \"!fight cpu\" is a separate normal CPU fight that selects a weaker player profile."
            ::fight::send_help $nick $chan "\002[incr i].\002 Two gates, both required: character level \002$botboss_min_char_level+\002, AND gear. Your gear grade is your WORST-equipped slot, not your best -- \"!fight gear\" shows it as your overall rank. Below level $botboss_min_char_level, or below full \002Legendary\002 in EVERY slot, $::botnick refuses the fight outright -- no exceptions, full Elite included, owning \002the Artifact\002 doesn't substitute, no coin flip either. Gear is buyable at any level for cash, so the level gate is what actually keeps a rich low-level fighter out."
            ::fight::send_help $nick $chan "\002[incr i].\002 $::botnick fights at a FIXED level 100, always -- it never scales down to you. A fighter right at the level-$botboss_min_char_level floor is fighting 75 levels up; even at the level cap (50) you're still fighting 50 levels up. This is meant to be a real, skill-testing slugfest (move/counter choices matter) at any eligible level -- not easy, not a guaranteed win."
            ::fight::send_help $nick $chan "\002[incr i].\002 Full \002Legendary\002 in every slot is the ONLY way in -- owning \002the Artifact\002 no longer unlocks the fight by itself. Once you're in, full Legendary is what makes it winnable: on top of its normal per-tier bonus and its \002${gear_legendary_bonus_mult}x\002 magic multiplier, it gets two bonuses that ONLY apply in this fight -- extra attack power thrown at botboss, and a cut off every hit it lands back. Both start at 25% at level $botboss_min_char_level and keep climbing with every level past that up to level 30, where they cap out (levels 31-50 don't add any further edge HERE specifically, though they still add flat power/HP everywhere else) -- so the edge you've earned by grinding to 30 actually shows up here. If you ALSO own the Artifact on top of full Legendary, it adds its own flat, always-30% damage cut (artifact_dmg_reduction), stacking with the Legendary bonuses above -- but the Artifact alone, without full Legendary gear, can't get you into this fight at all."
            ::fight::send_help $nick $chan "\002[incr i].\002 $::botnick also swings back with real crit/super-hit odds of its own in this fight specifically -- it's not the pushover a cpu/boss is on that front. Wraps' crit bonus is your best answer to that, same as anywhere else."
            ::fight::send_help $nick $chan "\002[incr i].\002 Owning \002the Artifact\002 does NOT make $::botnick unable to damage you -- it never grants immunity to anything. What it gives is a flat 30% cut off every hit botboss lands, stacking with full Legendary's own 25%+ reduction if you have both. Real risk remains either way, at any level."
            ::fight::send_help $nick $chan "\002[incr i].\002 $::botnick also has a chance on every swing to land a SUPERBLOW -- an instant kill that skips the guard read, gear, full Legendary's damage cut, the Artifact's damage cut, and even a picked counter-immunity attack entirely once it lands. The odds are set by YOUR character level, not $::botnick's: without the Artifact it's 40% at levels 25-30, 30% at 31-35, 20% at 36-40, 10% at 41-45, and 2.5% at 46-50. Owning the Artifact is the one thing that trims the ODDS THEMSELVES before the roll, down to a flat 30% / 20% / 10% / 5% / 0% across those same five bands -- so it's still a real threat early on, but a fully-leveled Artifact owner at 46-50 is safe from it entirely. Nothing else you can wear or pick reduces or blocks it -- only the Artifact and leveling up move the number."
            ::fight::send_help $nick $chan "\002[incr i].\002 The special \002!fight botboss\002 pays a flat \002\$$money_botboss\002 on a qualifying win, plus a big XP payout. It does NOT receive the level-scaled payout or sponsor/scout bonuses."
        }
        cpu -
        autoplay -
        autofight {
            set i 0
            ::fight::send_help $nick $chan "\002[incr i].\002 !fight cpu picks a weaker existing player profile and runs it as a built-in CPU opponent -- no second bot is required."
            ::fight::send_help $nick $chan "\002[incr i].\002 The selected profile is strictly below your level when one exists. Your opponent is simulated; the real player's stats, cash, gear, and fight record are never changed. If you're the lowest-level fighter, it falls back to a weaker sparring rookie."
            ::fight::send_help $nick $chan "\002[incr i].\002 CPU fights are simulated by this bot's built-in AI and do not create a second bot, second Eggdrop, or bot-to-bot fight. !fight botboss is the special boss fight against $::botnick."
            ::fight::send_help $nick $chan "\002[incr i].\002 Automatic open calls only become a real fight when players join them. If nobody joins, the call expires without starting a fight."
            ::fight::send_help $nick $chan "\002[incr i].\002 \"!fight autofight cpu\" runs the whole match hands-off. It's the easiest autofight matchup on purpose: the CPU is spawned a couple levels below you, throws mostly light attacks, and rarely guards the right thing -- so letting the bot play for you against the CPU wins more often than autofighting the boss, botboss, or a real player, where the opponent is a genuine, evenly-matched (or in botboss's case, genuinely tough) fight. Autofighting botboss in particular hands your move-picking over to the bot's generic AI for what's meant to be the hardest, most skill-testing fight in the game -- expect a worse result than playing it yourself."
        }
        commands -
        cmds -
        list {
            set i 0
            ::fight::send_help $nick $chan "\002[incr i].\002 \002!fight\002 -- open the floor: anyone (including you) can \"!fight join\" within the window; you're auto-entered as the first joiner. If nobody else joins in time, the CPU steps in instead of the call just closing. This is the ONLY way into a PvP fight -- there's no more targeted \"!fight <nick>\" challenge."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002!fight join\002 -- answer an open call (yours or the bot's own)."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002!fight cpu\002 -- spar a computer opponent, no second human needed: picks a weaker existing player profile and runs it as the built-in CPU opponent."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002!fight boss\002 -- fight a boss scaled to your level, any time. Boss pays the most XP -- it's the level grinder."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002!fight botboss\002 -- the special fight against $::botnick itself, gated on character level AND gear. See $helpword botboss for the full gate and payout."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002!fight forfeit\002 -- quit the fight you're in (counts as a loss)."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002!fight status\002 -- HP and round of the fight running here."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002!fight stats \[nick\]\002 -- a fighter's full record."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002!fight top \[n\]\002 -- leaderboard by level, then XP. !fight top cash \[n\] -- leaderboard by cash on hand."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002!fight shop\002 -- gear tiers, potions, and next-tier costs."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002!fight buy <gear>\002 -- buy the next tier of one gear slot. \002!fight buy potion\002 -- buy a health potion (full heal -- see the AUTOFIGHT/HEALTH line below)."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002!fight gear \[nick\]\002 -- a fighter's equipped gear and whether they own the Artifact. Immunity picks are private -- \"!fight immunity\" (no argument) shows only your OWN, by NOTICE."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002!fight immunity \[atk\]\002 -- Artifact owners only: pick (or view/change) the one attack you're permanently immune to."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002!fight autofight cpu\002 -- start a cpu spar already on autopilot. !fight autofight boss -- start a boss fight already on autopilot. !fight autofight botboss -- start a botboss fight already on autopilot (still gated the same as a manual !fight botboss)."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002AUTOFIGHT/HEALTH\002, sent privately mid-fight (/msg $::botnick): \"auto\" toggles autopilot for the rest of the current fight (the bot picks your moves every round until you send \"auto\" again or the fight ends -- miss the round timer without it and the bot throws a random move for you anyway); \"potion\" consumes one health potion (bought with \"!fight buy potion\") to fully heal for the current fight."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002!fighthelp \[topic\]\002 -- help, always by NOTICE/PRIVMSG, never in channel (topics: rules|moves|combos|gear|boss|cpu|botboss|commands|admin)."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002Admin-only commands\002: $helpword admin."
        }
        admin {
            set i 0
            ::fight::send_help $nick $chan "\002[incr i].\002 \002!fight give <nick> <amount>\002 -- (op/master) adjust cash. \002!fight abort\002 -- (op/master) kill the fight running in this channel, no records touched."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002!fight mode \[channel|notice|pm|pmnotice\]\002 -- (op/master) where the game's own output goes: normal channel chat, quiet channel NOTICE, fully private PRIVMSG to just the two fighters, or fully private NOTICE to just the two fighters. No argument reports the current mode. Bare !fight mode with nothing else just reports it."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002!fight merge <old> <new>\002 -- (master) fold an old unauthenticated record into another; the deliberate replacement for automatic host-based merging (see the script header for why that's not automatic)."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002!fight resetplayer <nick> CONFIRM\002 -- (master) wipes just that one fighter's level, XP, cash, gear, potions, and record back to nonexistent; the literal word CONFIRM is required."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002!fight sweepidle \[days\]\002 -- (master) preview fighter records untouched for \[days\] (default 90, no CONFIRM needed to just look); rerun with CONFIRM as the next word to wipe them. For cleaning up throwaway/spam nicks that never come back."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002!fight reset CONFIRM\002 -- (master) wipes ALL fighter data; the literal word CONFIRM is required. !fight save / !fight load -- (master) manual data save/load."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002!fight chans \[list|active\] | enable|disable <#channel|default|*>\002 -- which channel(s) fight runs in. \"active\"/no-argument is read-only, open to anyone. enable/disable on a named channel needs op/master in THAT channel; \"default\" or \"*\" (every channel at once) needs a bot master. Works even in a currently-disabled channel, and by /msg."
        }
        default {
            set i 0
            ::fight::send_help $nick $chan "\002[incr i].\002 \002HOW TO FIGHT\002 (this is the command you actually need):  /msg $::botnick <attack> <guard>   -- e.g. \"/msg $::botnick kick block\""
            ::fight::send_help $nick $chan "\002[incr i].\002 \002Attacks\002 (what you throw): [join $attacks {, }].  \002Guards\002 (your defense -- pick ONE, it blocks exactly one attack): [join $defenses {, }]."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002Send\002 that as a PRIVATE /msg to $::botnick, NOT in the channel and NOT starting with !fight -- both fighters do this secretly every round, and whoever guessed the right guard blocks it."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002Fight\002 -- a blind-commit fighting game: guess their attack and your guard blocks it clean, guess wrong and you wear it. Full rundown: $helpword rules. Which guard blocks which attack: $helpword moves."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002Start a fight\002: !fight (opens the floor, then \"!fight join\") | !fight cpu | !fight boss | !fight botboss | !fight forfeit | !fight status"
            ::fight::send_help $nick $chan "\002[incr i].\002 \002Autofight\002: !fight autofight cpu | !fight autofight boss | !fight autofight botboss -- starts that fight on autopilot. Mid-fight, /msg $::botnick auto toggles it. Best odds are against the CPU -- see $helpword cpu."
            ::fight::send_help $nick $chan "\002[incr i].\002 \002Progress\002: !fight stats \[nick\] | !fight top \[n\] (by level) | !fight top cash \[n\] (by cash) | !fight shop | !fight buy <slot> | !fight gear \[nick\]"
            ::fight::send_help $nick $chan "\002[incr i].\002 \002Full command list\002: $helpword commands"
            ::fight::send_help $nick $chan "\002[incr i].\002 \002Details\002: \002$helpword \[rules|moves|combos|gear|boss|botboss|cpu|commands|admin\]\002  (autofight is covered under $helpword cpu)"
            if {$::fight::require_nickserv} {
                ::fight::send_help $nick $chan "\002[incr i].\002 \002$helpword\002 works for anyone, but to actually PLAY your nick needs to be registered and identified with NickServ -- the bot checks with a WHOIS before letting you start or join a fight. Register with NickServ first if you haven't."
            }
        }
    }
}

# ============================================================================
#  PERSISTENCE
# ============================================================================

proc ::fight::save_data {} {
    variable datafile
    # Atomic, 0600-from-creation temp-file-then-rename. The database is parsed
    # as data only (never sourced/eval'd), but keeping it 0600 still prevents
    # unauthorized tampering with persistent game state.
    # 0600 from the very first byte avoids a permissions window.
    # never a default-permissions window -- and a crash mid-write must not
    # be able to destroy the live data.
    set tmp ""
    if {[catch { set fh [::datadir::temp $datafile tmp] } err]} {
        putlog "fight.tcl: ERROR saving data: $err"
        return 0
    }
    if {[catch {
        puts $fh "# fight.tcl data file -- auto-generated, do not hand-edit"
        foreach a {pnick phost phosts phand pmoney plevel pxp pgear pstats ppotions pbonus pimmune partifact} {
            foreach n [array names ::fight::$a] {
                puts $fh [list set ::fight::${a}($n) [set ::fight::${a}($n)]]
            }
        }
        close $fh
        ::datadir::commit $tmp $datafile
        catch { file attributes $datafile -permissions 0600 }
    } err]} {
        putlog "fight.tcl: ERROR saving data: $err"
        catch { close $fh }
        catch { file delete -- $tmp }
        return 0
    }
    return 1
}

# Copies a fight.db that failed to load aside before anything can save over
# it. On a fresh start a failed load leaves every array empty, and the next
# save (autosave, or the first fight to end) would write that empty state
# over the only copy of everyone's progress.
proc ::fight::backup_bad_datafile {} {
    variable datafile
    if {![file exists $datafile]} { return }
    set bak "$datafile.bad-[clock seconds]"
    if {[catch {file copy -force -- $datafile $bak} err]} {
        putlog "fight.tcl: could not back up unloadable $datafile: $err"
        return
    }
    catch { file attributes $bak -permissions 0600 }
    putlog "fight.tcl: unloadable data file preserved as $bak -- fix it, copy it back over $datafile, then \"!fight load\""
}

proc ::fight::load_data {{startup 0}} {
    variable datafile
    variable gear_slots
    variable gear_tier_names
    variable attacks

    # Never source/eval the persistence file. Parse only the exact records
    # emitted by save_data, validate them completely, then replace the live
    # persistent state in one step. This prevents a malformed file from
    # partially corrupting the current database.
    if {![file exists $datafile]} { return 0 }

    # Every early "return 0" below also backs the file up (see
    # backup_bad_datafile). The old 2 MiB cap was only ~3,000 fighters' worth
    # of records -- a busy network could outgrow it, fail to load, and then
    # have its real data overwritten by the next save.
    if {[catch {file size $datafile} fsize] || $fsize > 67108864} {
        putlog "fight.tcl: ERROR loading data: file unreadable or over 64 MiB"
        ::fight::backup_bad_datafile
        return 0
    }

    # Refuse a database that is writable by group/other. A readable file is
    # harmless; a writable one can be used to tamper with persistent state.
    if {[catch {file attributes $datafile -permissions} perms] == 0 &&
        [string is integer -strict $perms] && ($perms & 0077)} {
        # Older installations may have a legacy 0644 database. Tighten it
        # in place when possible rather than making an otherwise valid game
        # database unusable after the hardening pass.
        if {[catch {file attributes $datafile -permissions 0600}]} {
            putlog "fight.tcl: ERROR loading data: $datafile is group/world accessible and could not be secured"
            ::fight::backup_bad_datafile
            return 0
        }
    }

    set allowed {
        pnick phost phosts phand pmoney plevel pxp pgear pstats
        ppotions pbonus pimmune partifact
    }

    set fh ""
    if {[catch {set fh [::datadir::reader $datafile]} err]} {
        putlog "fight.tcl: ERROR loading data: $err"
        return 0
    }

    set pending {}
    set seen {}
    set loaded 0
    set lineno 0
    set ok 1

    if {[catch {
        while {[gets $fh line] >= 0} {
            incr lineno
            if {[string length $line] > 65536} {
                error "line $lineno is too long"
            }

            set trimmed [string trim $line]
            if {$trimmed eq "" || [string match "#*" [string trimleft $line]]} {
                continue
            }

            if {[catch {set rec [lrange $line 0 end]}]} {
                error "line $lineno is not valid record syntax"
            }
            if {[llength $rec] != 3 || [lindex $rec 0] ne "set"} {
                error "line $lineno is not an allowed set record"
            }

            set var [lindex $rec 1]
            set value [lindex $rec 2]

            if {![regexp {^::fight::(pnick|phost|phosts|phand|pmoney|plevel|pxp|pgear|pstats|ppotions|pbonus|pimmune|partifact)\(([^()]*)\)$} $var -> arr key]} {
                error "line $lineno contains a disallowed variable"
            }
            if {[lsearch -exact $allowed $arr] < 0} {
                error "line $lineno contains a disallowed array"
            }
            if {[string length $key] > 256} {
                error "line $lineno contains an oversized key"
            }
            if {[dict exists $seen $var]} {
                error "line $lineno duplicates variable $var"
            }
            dict set seen $var 1

            if {$arr in {pnick phost phand pimmune} &&
                [regexp {[\x00-\x1f\x7f]} $value]} {
                error "line $lineno contains control characters"
            }

            switch -- $arr {
                pmoney -
                plevel -
                pxp -
                ppotions -
                pbonus {
                    # wideinteger, not integer: on Tcl 8.5/8.6 "integer"
                    # only accepts 32-bit values (up to 4,294,967,295), so
                    # one fighter passing ~$4.29 billion (or that much
                    # lifetime damage) made the WHOLE file fail to load.
                    if {![string is wideinteger -strict $value] || $value < 0} {
                        error "line $lineno has an invalid $arr value"
                    }
                }
                pstats -
                pgear {
                    # Length is NOT required to match the current config:
                    # adding a stat or a gear slot (the header invites it)
                    # used to make every record "invalid" and the whole
                    # load fail. ensure_fighter pads/trims rows on first
                    # touch. A tier above the current top (a tier removed
                    # from the config) is clamped rather than rejected.
                    if {[llength $value] < 1 || [llength $value] > 64} {
                        error "line $lineno has an invalid $arr record"
                    }
                    set norm {}
                    foreach n $value {
                        if {![string is wideinteger -strict $n] || $n < 0} {
                            error "line $lineno has an invalid $arr value"
                        }
                        if {$arr eq "pgear" && $n > [llength $gear_tier_names]} {
                            set n [llength $gear_tier_names]
                        }
                        lappend norm $n
                    }
                    set value $norm
                }
                phosts {
                    if {[llength $value] > 5} {
                        error "line $lineno has too many host history entries"
                    }
                    foreach h $value {
                        if {[string length $h] > 256 ||
                            [regexp {[\x00-\x1f\x7f]} $h]} {
                            error "line $lineno has an invalid host history entry"
                        }
                    }
                }
                pimmune {
                    # An attack renamed/removed in the config just clears
                    # that one pick instead of failing the whole load.
                    if {$value ne "" && [lsearch -exact $attacks $value] < 0} {
                        putlog "fight.tcl: line $lineno: dropping unknown immunity pick \"$value\""
                        set value ""
                    }
                }
                partifact {
                    # A single global flag per idkey now (not per-slot), so
                    # the key is just the idkey itself -- no ",slot" suffix
                    # to validate any more.
                    if {![string is integer -strict $value] || ($value != 0 && $value != 1)} {
                        error "line $lineno has an invalid Artifact flag"
                    }
                }
                default {
                    if {[string length $value] > 4096} {
                        error "line $lineno contains an oversized value"
                    }
                }
            }

            dict set pending $var $value
            incr loaded
            if {$loaded > 2000000} {
                error "too many records"
            }
        }
    } err]} {
        set ok 0
        putlog "fight.tcl: ERROR loading data at line $lineno: $err"
    }
    catch {close $fh}

    if {!$ok} {
        # The next save (autosave, or any fight ending) overwrites
        # $datafile. On a fresh start that means writing out the EMPTY state
        # the failed load left behind -- silently destroying every record.
        # Keep a copy of the file that failed so it can be fixed and
        # restored with "!fight load".
        ::fight::backup_bad_datafile
        return 0
    }

    # Do not let a manual "!fight load" orphan a live fight or open call.
    # This only applies to that live admin path -- at script-source time
    # (fresh start OR .rehash) there is no in-progress command to protect,
    # and on a .rehash the namespace/runtime arrays survive from before the
    # reload, so leftover (or even stuck/wedged) fight/open-call state must
    # not block picking up fight.db. See the unconditional call at the
    # bottom of this file, which passes startup=1.
    if {!$startup &&
        ([::fight::any_fight_active] || [llength [array names ::fight::opencall]] > 0)} {
        putlog "fight.tcl: ERROR loading data: a fight or open call is active"
        return 0
    }

    # Replace, rather than merge into, the current persistent state. Otherwise
    # records removed from fight.db would survive a manual !fight load.
    foreach a $allowed {
        catch {unset ::fight::$a}
        array set ::fight::$a {}
    }
    foreach var [dict keys $pending] {
        set $var [dict get $pending $var]
    }

    putlog "fight.tcl: data loaded from $datafile ($loaded records)"
    return 1
}

proc ::fight::autosave {} {
    variable autosavesecs
    variable autosave_timer
    # The timer that fired is no longer a live repeating handle. Clear our
    # copy first, then schedule exactly one replacement. On .rehash, the
    # init block kills any previous handle before starting a fresh one.
    set autosave_timer ""
    if {[catch { ::fight::save_data } err]} { putlog "fight.tcl: autosave error: $err" }
    if {$autosavesecs > 0} {
        set autosave_timer [utimer $autosavesecs ::fight::autosave]
    }
}

# Drops last_action_at/nsauth entries that are provably stale, i.e. no
# longer able to affect any decision the code makes. Runs on its own
# repeating timer (see runtime_sweep_secs) so both caches stay bounded to
# recently-active identities instead of growing for the life of the
# process. See the comment on runtime_sweep_secs in CONFIG for why this
# exists -- neither array has any other path that reliably prunes it.
proc ::fight::runtime_sweep_once {} {
    variable last_action_at
    variable nsauth
    variable nsauth_ttl
    variable nsauth_no_ttl
    variable info_cooldown_secs
    variable action_cooldown_secs
    variable challenge_cooldown_secs
    variable admin_cooldown_secs
    variable help_cooldown_secs
    variable boss_cooldown_secs
    variable botboss_cooldown_secs

    set now [clock seconds]

    # An entry can only still matter while a caller might consult it inside
    # its own cooldown window, so keep a margin above the LONGEST cooldown
    # currently configured (an admin can raise any of these live). Using
    # one shared cutoff, rather than trying to infer which cooldown group
    # produced a given key, means this can never under-prune an entry that
    # some group still needs.
    set maxcd 0
    foreach v {info_cooldown_secs action_cooldown_secs challenge_cooldown_secs
               admin_cooldown_secs help_cooldown_secs boss_cooldown_secs
               botboss_cooldown_secs} {
        set val [set $v]
        if {[string is integer -strict $val] && $val > $maxcd} { set maxcd $val }
    }
    set keep_action [expr {$maxcd + 300}]
    set dropped 0
    foreach k [array names last_action_at] {
        if {($now - $last_action_at($k)) > $keep_action} {
            unset last_action_at($k)
            incr dropped
        }
    }

    # Same idea for nsauth: once an entry is older than the longer of the
    # two TTLs, nsauth_fresh already refuses to trust it -- it's dead
    # weight from that point on, so there's nothing lost in removing it.
    set nsmax [expr {max($nsauth_ttl, $nsauth_no_ttl)}]
    set keep_ns [expr {$nsmax + 300}]
    set nsdropped 0
    foreach k [array names nsauth] {
        lassign $nsauth($k) status ts
        if {($now - $ts) > $keep_ns} {
            unset nsauth($k)
            incr nsdropped
        }
    }

    # potion_last_use is the third unbounded runtime cache and was missed
    # entirely: it gains one permanent entry per fighter who ever drinks a
    # potion and is only ever removed by an explicit cmd_sweepidle/
    # resetplayer wipe. Once an entry is older than potion_cooldown_secs it
    # can no longer gate anything, so it is pure dead weight.
    variable potion_last_use
    variable potion_cooldown_secs
    set keep_potion [expr {$potion_cooldown_secs + 300}]
    set pdropped 0
    foreach k [array names potion_last_use] {
        if {($now - $potion_last_use($k)) > $keep_potion} {
            unset potion_last_use($k)
            incr pdropped
        }
    }

    # nswhois_seen is only ever unset by raw_whois_end/nickserv_timeout. A
    # WHOIS that is answered by neither (a netsplit swallowing both the 318
    # and the timer, a rehash between them) strands its flag permanently.
    # Anything with no matching pending entry is provably finished with.
    variable nswhois_seen
    variable nspending
    set wdropped 0
    foreach k [array names nswhois_seen] {
        if {![info exists nspending($k)]} {
            unset nswhois_seen($k)
            incr wdropped
        }
    }

    if {$dropped > 0 || $nsdropped > 0 || $pdropped > 0 || $wdropped > 0} {
        putlog "fight.tcl: runtime sweep dropped $dropped stale cooldown, $nsdropped nsauth, $pdropped potion-cooldown, $wdropped whois-flag entrie(s)."
    }
}

# Timer wrapper: the sweep itself is caught so one bad entry can't throw
# out of the utimer and end the repeating sweep for the life of the process.
proc ::fight::runtime_sweep {} {
    variable runtime_sweep_secs
    variable runtime_sweep_timer
    set runtime_sweep_timer ""
    if {[catch { ::fight::runtime_sweep_once } err]} {
        putlog "fight.tcl: runtime sweep error: $err"
    }
    if {$runtime_sweep_secs > 0} {
        set runtime_sweep_timer [utimer $runtime_sweep_secs ::fight::runtime_sweep]
    }
}

# ============================================================================
#  COMMAND DISPATCH
# ============================================================================

# The actual command switch -- $chan is always a real, already-validated
# channel by the time this runs. Shared by the in-channel trigger
# (::fight::pub_trigger) and the PM/notice dispatcher (::fight::pm_dispatch)
# further down, so a command behaves identically no matter which door it
# came through: same replies, same public announcements, same everyone's
# fight.
proc ::fight::run_trigger {nick uhost hand chan text} {
    # Bound command parsing before split/list processing.  IRC commands are
    # small; oversized input is treated as malformed rather than expensive.
    set text [string trim $text]
    if {[string length $text] > 512} { return }
    # [split $text] (split on every whitespace char) produces an EMPTY list
    # element for each run of consecutive spaces, so "!fight give bob  50"
    # parsed as {give bob {} 50}: [lindex $args 2] was "" and the amount
    # silently failed [string is integer], turning a legitimate admin
    # command into a usage error. Same class of problem for "!fight buy
    # <slot>", "!fight top  5", "!fight merge a  b". Collapsing runs of
    # whitespace the way every other parser in this file already does
    # (regexp -all -inline) fixes all of them at once.
    set args [regexp -all -inline {\S+} $text]
    set cmd [string tolower [lindex $args 0]]

    # "chans" manages the very channel_ok gate below and must be dispatched
    # BEFORE it -- otherwise disabling a channel would permanently lock out
    # the one command that can turn it back on. See ::fight::cmd_chans.
    if {$cmd eq "chans"} {
        ::fight::cmd_chans $nick $uhost $hand $chan [lindex $args 1] [lindex $args 2]
        return
    }
    if {![::fight::channel_ok $chan]} { return }

    # HARD LOCK: while a battle is running, ordinary !fight commands are
    # frozen so a second fight cannot be started or state changed underneath
    # the live engine. The three safe live controls remain available:
    #   status -- read-only
    #   forfeit -- lets a fighter end their own bout
    #   abort -- lets an authorized op/master recover a stuck bout
    # Move submission, auto and potion use are handled by the private-message
    # path and are deliberately not routed through this dispatcher.

    if {[::fight::fight_active $chan] &&
        [lsearch -exact {status forfeit quit abort help} $cmd] < 0} {
        return
    }

    # Playing (as opposed to looking things up) requires a confirmed
    # NickServ login -- see CONFIG's require_nickserv and the NICKSERV
    # REGISTRATION GATE section. A 0 here means the check is still in
    # flight (or just failed) and has already replied for itself -- stop.
    if {[lsearch -exact [::fight::gated_cmds] $cmd] >= 0} {
        if {![::fight::nickserv_ok $nick $uhost $hand $chan $text]} { return }
    }

    set idkey [::fight::get_idkey $nick $uhost $hand]

    switch -- $cmd {
        help {
            # "!fight help" is a convenience alias for !fighthelp -- same
            # command, always answers by NOTICE/PM, never posts here. Not
            # gated on a cooldown key shared with pub_help's, but that's
            # harmless -- both just answer the caller privately.
            if {![::fight::cooldown_ok "help:$idkey" $::fight::help_cooldown_secs]} { return }
            ::fight::cmd_help $nick $chan [::fight::sanitize [lindex $args 1] 16]
        }
        join {
            if {![::fight::cooldown_ok "act:join:$idkey" $::fight::action_cooldown_secs]} { return }
            ::fight::cmd_join $nick $uhost $hand $chan
        }
        cpu -
        spar {
            if {![::fight::cooldown_ok "chal:cpu:$idkey" $::fight::challenge_cooldown_secs]} { return }
            ::fight::cmd_cpu $nick $uhost $hand $chan
        }
        boss {
            if {![::fight::cooldown_ok "chal:boss:$idkey" $::fight::action_cooldown_secs]} { return }
            ::fight::cmd_boss $nick $uhost $hand $chan
        }
        autofight {
            if {![::fight::cooldown_ok "chal:auto:$idkey" $::fight::challenge_cooldown_secs]} { return }
            ::fight::cmd_autofight $nick $uhost $hand $chan [lindex $args 1]
        }
        auto {
            # Mid-fight autopilot toggling is handled over /msg (see
            # try_submit_move) since run_trigger is hard-locked out the
            # instant a battle is live. This channel-typed form only ever
            # fires with NO fight running, so just point at the real doors.
            ::fight::say $chan "Not in a fight yet -- \"!fight autofight cpu\", \"!fight autofight boss\", or \"!fight autofight botboss\" starts one on autopilot. Mid-fight, /msg $::botnick auto toggles it." $nick
        }
        immunity {
            if {![::fight::cooldown_ok "act:immunity:$idkey" $::fight::action_cooldown_secs]} { return }
            ::fight::cmd_immunity $nick $uhost $hand $chan [::fight::sanitize [lindex $args 1] 16]
        }
        botboss {
            # Anti-spam only -- the real per-fighter cooldown is enforced
            # inside cmd_botboss itself.
            if {![::fight::cooldown_ok "chal:botboss:$idkey" $::fight::action_cooldown_secs]} { return }
            ::fight::cmd_botboss $nick $uhost $hand $chan
        }
        forfeit -
        quit {
            if {![::fight::cooldown_ok "act:forfeit:$idkey" $::fight::action_cooldown_secs]} { return }
            ::fight::cmd_forfeit $nick $uhost $hand $chan
        }
        status {
            if {![::fight::cooldown_ok "info:status:$idkey" $::fight::info_cooldown_secs]} { return }
            ::fight::cmd_status $chan $nick
        }
        stats {
            if {![::fight::cooldown_ok "info:stats:$idkey" $::fight::info_cooldown_secs]} { return }
            ::fight::cmd_stats $chan $nick [::fight::sanitize [join [lrange $args 1 end]]]
        }
        top {
            if {![::fight::cooldown_ok "info:top:$idkey" $::fight::info_cooldown_secs]} { return }
            set a1 [lindex $args 1]
            if {[string equal -nocase $a1 "cash"] || [string equal -nocase $a1 "money"]} {
                ::fight::cmd_top_cash $chan [lindex $args 2]
            } else {
                ::fight::cmd_top $chan $a1
            }
        }
        shop {
            if {![::fight::cooldown_ok "info:shop:$idkey" $::fight::info_cooldown_secs]} { return }
            ::fight::cmd_shop $nick $uhost $hand $chan
        }
        gear {
            if {![::fight::cooldown_ok "info:gear:$idkey" $::fight::info_cooldown_secs]} { return }
            ::fight::cmd_gear $chan $nick [::fight::sanitize [join [lrange $args 1 end]]]
        }
        buy {
            if {![::fight::cooldown_ok "act:buy:$idkey" $::fight::action_cooldown_secs]} { return }
            if {[llength $args] < 2} {
                ::fight::say $chan "Usage: !fight buy <[join $::fight::gear_slots |]>" $nick
                return
            }
            ::fight::cmd_buy $nick $uhost $hand $chan [::fight::sanitize [lindex $args 1] 16]
        }
        give {
            if {![::fight::cooldown_ok "admin:give:$idkey" $::fight::admin_cooldown_secs]} { return }
            if {[llength $args] < 3} { ::fight::say $chan "Usage: !fight give <nick> <amount>" $nick; return }
            ::fight::cmd_give $nick $uhost $hand $chan [::fight::sanitize [lindex $args 1]] [lindex $args 2]
        }
        abort {
            if {![::fight::cooldown_ok "admin:abort:$idkey" $::fight::admin_cooldown_secs]} { return }
            ::fight::cmd_abort $hand $chan
        }
        mode {
            if {![::fight::cooldown_ok "admin:mode:$idkey" $::fight::admin_cooldown_secs]} { return }
            ::fight::cmd_mode $nick $uhost $hand $chan [lindex $args 1]
        }
        merge {
            if {![::fight::cooldown_ok "admin:merge:$idkey" $::fight::admin_cooldown_secs]} { return }
            if {[llength $args] < 3} { ::fight::say $chan "Usage: !fight merge <old nick> <new nick>"; return }
            ::fight::cmd_merge $chan $hand [::fight::sanitize [lindex $args 1]] [::fight::sanitize [lindex $args 2]]
        }
        reset {
            if {![::fight::cooldown_ok "admin:reset:$idkey" $::fight::admin_cooldown_secs]} { return }
            if {[string toupper [lindex $args 1]] ne "CONFIRM"} {
                ::fight::say $chan "This wipes ALL fighter data, every channel, forever. If you're sure: !fight reset CONFIRM"
                return
            }
            ::fight::cmd_reset $chan $hand
        }
        resetplayer {
            if {![::fight::cooldown_ok "admin:resetplayer:$idkey" $::fight::admin_cooldown_secs]} { return }
            if {[llength $args] < 3 || [string toupper [lindex $args 2]] ne "CONFIRM"} {
                ::fight::say $chan "This permanently wipes one fighter's level, XP, cash, gear, and record. Usage: !fight resetplayer <nick> CONFIRM"
                return
            }
            ::fight::cmd_resetplayer $nick $uhost $hand $chan [::fight::sanitize [lindex $args 1]]
        }
        sweepidle {
            if {![::fight::cooldown_ok "admin:sweepidle:$idkey" $::fight::admin_cooldown_secs]} { return }
            if {![::fight::ismaster $hand]} { ::fight::say $chan "Master only." $nick; return }
            set days [lindex $args 1]
            if {$days eq "" || ![string is integer -strict $days] || $days < 1} { set days 90 }
            set confirmed [expr {[string toupper [lindex $args 2]] eq "CONFIRM"}]
            ::fight::cmd_sweepidle $nick $chan $days $confirmed
        }
        save {
            if {![::fight::cooldown_ok "admin:save:$idkey" $::fight::admin_cooldown_secs]} { return }
            if {![::fight::ismaster $hand]} { ::fight::say $chan "Master only."; return }
            if {[::fight::save_data]} {
                ::fight::say $chan "Data saved."
            } else {
                ::fight::say $chan "Save failed -- see the bot's log." $nick
            }
        }
        load {
            if {![::fight::cooldown_ok "admin:load:$idkey" $::fight::admin_cooldown_secs]} { return }
            if {![::fight::ismaster $hand]} { ::fight::say $chan "Master only."; return }
            # load_data refuses (and logs why) on a bad file or while a fight
            # or open call is running; this used to report success anyway.
            if {[::fight::load_data]} {
                ::fight::say $chan "Data loaded."
            } else {
                ::fight::say $chan "Load failed -- see the bot's log." $nick
            }
        }
        "" {
            if {![::fight::cooldown_ok "chal:open:$idkey" $::fight::challenge_cooldown_secs]} { return }
            ::fight::cmd_open $nick $uhost $hand $chan
        }
        default {
            # No more targeted "!fight <nick>" challenges -- the only way
            # into a PvP fight is the open floor (bare !fight, then
            # "!fight join"). Anything unrecognized just points there.
            if {![::fight::cooldown_ok "info:unknown:$idkey" $::fight::info_cooldown_secs]} { return }
            ::fight::say $chan "Not a command. Start a fight with bare !fight (then \"!fight join\"), !fight cpu, or !fight boss. See $::fight::helpword."
        }
    }
}

# Channel-trigger entry point -- unchanged behaviour, just delegates to the
# shared switch above.
proc ::fight::pub_trigger {nick uhost hand chan text} {
    ::fight::run_trigger $nick $uhost $hand $chan $text
}

proc ::fight::pub_help {nick uhost hand chan text} {
    if {![::fight::channel_ok $chan]} { return }
    # Help always answers, live battle or not -- it's read-only, routed by
    # NOTICE/PM (never to the channel), and the header explicitly promises
    # "!fighthelp works for anyone, no exceptions." Silencing it during a
    # fight (as this used to do) meant a stuck/orphaned fight state could
    # permanently blackhole help with zero feedback -- exactly what happened
    # here.
    set idkey [::fight::get_idkey $nick $uhost $hand]
    if {![::fight::cooldown_ok "help:$idkey" $::fight::help_cooldown_secs]} { return }
    set topic [lindex [split [string trim $text]] 0]
    ::fight::cmd_help $nick $chan [::fight::sanitize $topic 16]
}

# ============================================================================
#  PM / NOTICE COMMAND SUPPORT
# ============================================================================
#
#  Everything above works exactly the same sent straight to the bot, by
#  /msg or by /NOTICE, with or without the leading "!" -- set
#  $allow_pm_commands 0 (in CONFIG) to turn this back off.
#
#  !fighthelp needs no channel: it already only ever answers by
#  NOTICE/PRIVMSG back to the asker (::fight::send_help ignores its $chan
#  argument entirely), so it works identically here -- $nick is passed as
#  a harmless stand-in for $chan.
#
#  !fight <something>, though, almost always acts on a fight that lives IN
#  a channel (challenges, cpu/boss matches, forfeit, status, abort...), so
#  a bare "!fight cpu" sent privately still needs to know which one. See
#  ::fight::pm_resolve_channel for exactly how that's worked out; once it
#  is, the command runs through the exact same ::fight::run_trigger as a
#  channel-typed command -- same replies, same public announcements. This
#  is a private DOOR into public state, not a private copy of the game.
#
proc ::fight::pm_reply {nick text} {
    # $text can carry the sender's own words back (see pm_dispatch), so it
    # goes through the same sanitize/wrap as every other reply.
    ::fight::notice_private $nick $text
}

# Strips a leading $cmdprefix off a command word for matching purposes --
# PM/notice commands work with or without it ("fight cpu" and "!fight cpu"
# both match).
proc ::fight::pm_stem {word} {
    variable cmdprefix
    set w [string tolower $word]
    set plen [string length $cmdprefix]
    if {$plen > 0 && [string equal -length $plen $w $cmdprefix]} {
        set w [string range $w $plen end]
    }
    return $w
}

# Channels this bot is actually on right now AND willing to run fight
# commands in (see channel_ok) -- the pool ::fight::pm_resolve_channel picks
# from when nothing more specific narrows it down.
proc ::fight::pm_candidate_chans {} {
    set out {}
    foreach c [channels] {
        if {[::fight::channel_ok $c]} { lappend out $c }
    }
    return $out
}

# Works out which channel a privately-sent "!fight ..." should act on.
# $restVar is the caller's local variable holding the command's argument
# words (everything after "fight"/"!fight") -- a leading "#channel" is
# consumed out of it in place when present. Returns "" if nothing settles
# it, so the caller can ask instead of guessing. Resolution order:
#   1. An explicit channel given as the first argument.
#   2. The channel of the fight $idkey is already in.
#   3. The only channel this bot currently answers fight commands in, if
#      there's exactly one -- the common single-channel setup.
proc ::fight::pm_resolve_channel {idkey nick restVar} {
    upvar 1 $restVar rest

    if {[llength $rest] > 0} {
        set maybe [lindex $rest 0]
        if {[string index $maybe 0] eq "#"} {
            foreach c [channels] {
                if {[string equal -nocase $c $maybe] && [::fight::channel_ok $c]} {
                    set rest [lrange $rest 1 end]
                    return $c
                }
            }
        }
    }

    set live [::fight::live_fight_of $idkey]
    if {$live ne ""} {
        lassign $live id side
        return $::fight::f_chan($id)
    }

    set cands [::fight::pm_candidate_chans]
    if {[llength $cands] == 1} { return [lindex $cands 0] }
    return ""
}

# Resolves a channel for $text (already stripped of the "fight"/"!fight"
# command word) and runs it through ::fight::run_trigger, or tells the
# sender it needs a channel if one can't be worked out.
proc ::fight::pm_dispatch {nick uhost hand text} {
    variable allow_pm_commands
    if {!$allow_pm_commands} { return }

    set rest [regexp -all -inline {\S+} [string trim $text]]
    # "chans" names its own target channel (or "default"/"*") as an
    # argument, so it must not be forced through pm_resolve_channel first --
    # that resolver can only ever pick a channel that's ALREADY enabled (or
    # has a live fight), which would make it impossible to re-enable a
    # disabled/new channel by PM at all. Dispatched straight to
    # ::fight::run_trigger with no channel context; cmd_chans itself never
    # needs one since every one of its actions names its target explicitly.
    if {[string equal -nocase [lindex $rest 0] "chans"]} {
        ::fight::run_trigger $nick $uhost $hand "" [join $rest]
        return
    }

    set idkey [::fight::get_idkey $nick $uhost $hand]
    set chan [::fight::pm_resolve_channel $idkey $nick rest]
    if {$chan eq ""} {
        if {![::fight::cooldown_ok "info:whichchan:$idkey" $::fight::info_cooldown_secs]} { return }
        set example [if {[llength $rest] > 0} {string cat [::fight::sanitize [join $rest] 64]} else {string cat "cpu"}]  ;# 2026-12 fix: if, not an expr ternary -- expr turned user input "nan" into a crash and "0x10"/"007" into other numbers
        ::fight::pm_reply $nick "Which channel? I answer fight commands in more than one place -- try \"fight #channel $example\" (with the channel name), or just type it in the channel instead."
        return
    }
    # A live battle in THAT channel freezes the command interface -- but
    # run_trigger already enforces exactly that lock, scoped to the one
    # channel it's given (see its HARD LOCK comment), so just hand off.
    # A fight running in some OTHER channel this bot answers to no longer
    # blocks a PM command aimed here.
    ::fight::run_trigger $nick $uhost $hand $chan [join $rest]
}

# ---- msg binds: Eggdrop matches these on the exact first word of a
# private message, so "fight"/"!fight" and "fighthelp"/"!fighthelp" each
# need their own bind for the with- and without-prefix spellings. Anything
# that doesn't match one of these four falls through to ::fight::msg_any
# (the msgm catch-all, unchanged) for move submission.
proc ::fight::msg_trigger {nick uhost hand text} {
    ::fight::pm_dispatch $nick $uhost $hand $text
}

proc ::fight::msg_help {nick uhost hand text} {
    variable allow_pm_commands
    if {!$allow_pm_commands} { return }
    # Help always answers, live battle or not -- see pub_help for why. Move
    # messages use msgm and are handled separately by msg_any regardless.
    # Same per-identity cooldown as pub_help: this door had none, so one
    # /msg per line could queue a dozen help lines each time.
    set idkey [::fight::get_idkey $nick $uhost $hand]
    if {![::fight::cooldown_ok "help:$idkey" $::fight::help_cooldown_secs]} { return }
    set topic [lindex [split [string trim $text]] 0]
    ::fight::cmd_help $nick $nick [::fight::sanitize $topic 16]
}

# ---- notc: Eggdrop has no command-word bind for NOTICEs the way it does
# for msg, so this one catch-all does its own parsing -- same tolerance as
# msg_any, plus the fight/fighthelp command check msg_trigger/msg_help
# handle for msg.
proc ::fight::notc_any {nick uhost hand text {dest ""}} {
    variable allow_pm_commands
    variable trigger
    variable helpword_bare

    # NOTICE-loop guard. This script answers NOTICEs, and several of its own
    # replies (::fight::say in notice/pmnotice mode, pm_reply, send_help,
    # notice_private) are themselves NOTICEs. Two bots running this script --
    # or this bot seeing its own echoed output, or a services/relay bot
    # whose reply happens to parse as a move -- could bounce NOTICEs off
    # each other indefinitely. Never react to a NOTICE from ourselves, and
    # never to one from a server (no "!" in the source mask means it came
    # from a server, not a user).
    if {[string equal -nocase $nick $::botnick]} { return }
    if {$uhost eq "" || [string first "@" $uhost] < 0} { return }

    set words [regexp -all -inline {\S+} $text]
    if {[llength $words] == 0} { return }
    set first [::fight::pm_stem [lindex $words 0]]
    set rest  [lrange $words 1 end]

    if {$allow_pm_commands} {
        if {$first eq $helpword_bare} {
            # Help always answers, live battle or not, and is cooldown-gated
            # the same as pub_help -- see pub_help.
            set idkey [::fight::get_idkey $nick $uhost $hand]
            if {![::fight::cooldown_ok "help:$idkey" $::fight::help_cooldown_secs]} { return }
            ::fight::cmd_help $nick $nick [::fight::sanitize [lindex $rest 0] 16]
            return
        }
        if {$first eq $trigger} {
            # pm_dispatch resolves a channel and hands off to run_trigger,
            # which enforces the live-battle freeze scoped to that one
            # channel -- no blanket check needed here.
            ::fight::pm_dispatch $nick $uhost $hand [join $rest]
            return
        }
    }

    ::fight::try_submit_move $nick $uhost $hand $words
}

# ============================================================================
#  INIT
# ============================================================================

# Rebinds $type/$mask/$proc for a slot whose mask comes from a CONFIG
# variable ($trigger, $cmdprefix, $helpword, $helpword_bare -- all
# documented as admin-editable, "rename anything below to taste"). Always
# unbinds using the mask that was ACTUALLY bound last time (tracked in the
# namespace variable named $trackvar), never the just-reloaded current
# value of that config variable.
#
# Why this matters: .rehash re-sources this whole file in the same
# interpreter, so if an admin renames $trigger from "fight" to "brawl" and
# rehashes, a naive "unbind using the current mask" would look for a
# binding on "brawl" -- which was never registered -- and never find the
# real old binding on "fight". That binding would then be stuck forever:
# both the old and new command words would keep working, silently, and
# every future rename would add one more permanently-live stale mask. This
# is the same failure mode as binding on a config-driven FLAGS value that
# can change across a rehash -- here it's the MASK instead, but the fix is
# the same idea: remember what was actually registered, and unbind that.
proc ::fight::rebind {type flags mask procname trackvar} {
    upvar #0 ::fight::$trackvar prev
    if {$prev ne "" && $prev ne $mask} {
        catch { unbind $type $flags $prev $procname }
    }
    catch { unbind $type $flags $mask $procname }
    bind $type $flags $mask $procname
    set prev $mask
}

::fight::rebind pub  - "${::fight::cmdprefix}${::fight::trigger}" ::fight::pub_trigger bound_pub_trigger_mask
::fight::rebind pub  - "${::fight::helpword}"                     ::fight::pub_help    bound_pub_help_mask
::fight::rebind msg  - "${::fight::trigger}"                      ::fight::msg_trigger bound_msg_trigger_mask1
::fight::rebind msg  - "${::fight::cmdprefix}${::fight::trigger}" ::fight::msg_trigger bound_msg_trigger_mask2
::fight::rebind msg  - "${::fight::helpword_bare}"                ::fight::msg_help    bound_msg_help_mask1
::fight::rebind msg  - "${::fight::helpword}"                     ::fight::msg_help    bound_msg_help_mask2
catch { unbind msgm - "*"                                     ::fight::msg_any }
bind msgm - "*"                                     ::fight::msg_any
catch { unbind notc - "*"                                     ::fight::notc_any }
bind notc - "*"                                     ::fight::notc_any
catch { unbind time - "* * * * *"                             ::fight::check_for_autofight }
bind time - "* * * * *"                             ::fight::check_for_autofight
# NickServ registration gate (see require_nickserv in CONFIG) -- WHOIS
# numerics, not command binds, so they fire regardless of trigger/prefix.
catch { unbind raw  - "330"                                   ::fight::raw_whois_account }
bind raw  - "330"                                   ::fight::raw_whois_account
catch { unbind raw  - "318"                                   ::fight::raw_whois_end }
bind raw  - "318"                                   ::fight::raw_whois_end
# Invalidate the cached NickServ status for a nick the moment it's vacated
# (nick change away from it, or quit/disconnect) -- see ::fight::nsauth_forget.
catch { unbind nick - "*"                                     ::fight::raw_nick_change }
bind nick - "*"                                     ::fight::raw_nick_change
catch { unbind sign - "*"                                     ::fight::raw_signoff }
bind sign - "*"                                     ::fight::raw_signoff

# Save before a rehash/restart/shutdown. Without this, anything changed
# since the last save was lost on .restart/.die/kill -- and on .rehash too,
# because the reload below replaces the in-memory records with whatever was
# last written to fight.db (an auto-merge from migrate_to_hand, a nick or
# host update, ...). Must return 0: for the signal events a 1 tells Eggdrop
# to skip its own default handling.
proc ::fight::on_evnt {type} {
    if {[catch { ::fight::save_data } err]} { putlog "fight.tcl: save on $type failed: $err" }
    return 0
}
foreach ::fight::ev {prerehash prerestart sigterm sigquit sighup die} {
    catch { unbind evnt - $::fight::ev ::fight::on_evnt }
    bind evnt - $::fight::ev ::fight::on_evnt
}
unset ::fight::ev

;# A .rehash re-sources this file without resetting the interpreter, so
;# any fight or open call left running (or stuck) from before the rehash
;# is still sitting in the runtime arrays right here. Drop it first,
;# unconditionally and without saving -- see drop_stale_runtime_state --
;# so it can never block reloading fight.db below, and never leaves
;# !fighthelp or !fight status stuck staring at a fight that will never
;# finish. startup=1 on load_data is kept as a second, independent layer
;# of the same protection.
::fight::drop_stale_runtime_state
::fight::load_data 1
# One-time migration from the old static $channels whitelist to the real,
# persistent, runtime-editable per-channel scoping (chan_enabled_default /
# chan_bychan) -- guarded so it only ever runs once per process, exactly
# like $chans_loaded's counterparts elsewhere in this file. If $chanfile
# already exists (a previous run already migrated, or an admin has since
# used "!fight chans"), that's the source of truth and $channels is never
# consulted again.
if {![info exists ::fight::chans_loaded]} {
    if {[file exists $::fight::chanfile]} {
        ::fight::load_chans
    } elseif {[llength $::fight::channels]} {
        set ::fight::chan_enabled_default 0
        foreach c $::fight::channels { set ::fight::chan_bychan([string tolower $c]) 1 }
        ::fight::save_chans
    }
    set ::fight::chans_loaded 1
}
# .rehash re-sources this file in the same interpreter. Cancel the previous
# repeating autosave before creating the new one, otherwise every rehash adds
# another permanent autosave loop.
if {[info exists ::fight::autosave_timer] && $::fight::autosave_timer ne ""} {
    catch { killutimer $::fight::autosave_timer }
    set ::fight::autosave_timer ""
}
if {$::fight::autosavesecs > 0} {
    set ::fight::autosave_timer [utimer $::fight::autosavesecs ::fight::autosave]
}
# Same cancel-before-create pattern as autosave_timer above, for the same
# reason: .rehash re-sources this file in the same interpreter, so without
# this a repeating sweep loop would be added on top of the existing one
# every single rehash.
if {[info exists ::fight::runtime_sweep_timer] && $::fight::runtime_sweep_timer ne ""} {
    catch { killutimer $::fight::runtime_sweep_timer }
    set ::fight::runtime_sweep_timer ""
}
if {$::fight::runtime_sweep_secs > 0} {
    set ::fight::runtime_sweep_timer [utimer $::fight::runtime_sweep_secs ::fight::runtime_sweep]
}

putlog "fight.tcl loaded. Commands: ${::fight::cmdprefix}${::fight::trigger} | Help: $::fight::helpword | moves: /msg <bot> <attack> <guard> | PM/notice commands: $::fight::allow_pm_commands | autofight_per_day: $::fight::autofight_per_day | require_nickserv: $::fight::require_nickserv | chans-default: [expr {$::fight::chan_enabled_default ? {on} : {off}}] | chans-overrides: [array size ::fight::chan_bychan]"
