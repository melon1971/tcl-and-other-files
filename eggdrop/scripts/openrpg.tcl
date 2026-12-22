# Copyright (C) 2026 Eggdrop Scripts Project
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

#############################################################################
# openrpg.tcl - Open World RPG for Eggdrop (WoW/Angband-flavored)
#
# Install:
#   1. Put this file in your eggdrop's scripts/ directory.
#   2. Add to your eggdrop.conf:  source scripts/openrpg.tcl
#   3. Set orpg::channels_cfg below to the channel(s) you want the game
#      active in (a list; an empty list means every channel the bot is on).
#   4. .rehash or restart the bot.
#
# ── Commands ────────────────────────────────────────────────────────────
# Every game command is now a subcommand of !openrpg, e.g. !openrpg attack,
# !openrpg move n, !openrpg create human warrior. The one exception is
# !openrpghelp itself (see below), which keeps its own standalone form.
#
# Character:
##   !openrpg create <race> <class>   races: human orc elf dwarf halfling gnome tiefling dragonborn drow aasimar
#                             classes: warrior mage rogue priest ranger paladin barbarian druid warlock necromancer
#   !openrpg stats [nickname] / !openrpg whoami / !openrpg inv
#                             (10 tiers, one every 5 levels, up to level 50)
#
# World:
#   !openrpg look / !openrpg move <n|s|e|w|ne|nw>
#   !openrpg adventure                forest events
#   !openrpg dungeons list|enter|status|leave  (list also gives the tier-by-tier guide)
#   !openrpg boss attack|cast|status  persistent multiplayer dungeon bosses
#   !openrpg hunt                    pick a fight with the local trash --
#                             the only way to fight a dungeon's own monsters
#   !openrpg games                   dungeon fights running now, and ones
#                             saved after going idle (alias: !openrpg saved)
#
# Combat:
#   !openrpg attack                  melee the monster in your zone
#   !openrpg cast <spell> [target]   cast a class dmg/heal spell. Every class
#                             has 20 abilities, two per tier; the type=buff
#                             ones are PASSIVE (always on once their tier
#                             unlocks) and are not cast at all.
#   !openrpg assist <nick>           help fight another player's monster
#   !openrpg flee                    retreat from combat
#   !openrpg revive                  get back up after dying. Free after an
#                             ordinary death out in the world; a death inside
#                             a dungeon or to a dungeon/raid boss costs half
#                             your gold on the spot plus a flat 50 to revive.
#                             While dead you can only use read-only commands.
#
# Items / Shop (town only for buy/sell/rest):
#   !openrpg equip <item>  !openrpg upgrade <item>  !openrpg gear
#   !openrpg set [name]              dungeon gear-set progress and bonuses
#   !openrpg use <item>  !openrpg shop  !openrpg buy <item>  !openrpg sell <item>  !openrpg rest
#   Heal/mana kits (healkit, greater_healkit, mana_kit, greater_mana_kit) work
#   just like potions and can be bought, carried, and !openrpg use'd any time,
#   including mid-fight.
#
# Quests (accept/turn in at town):
#   !openrpg quest [page]  !openrpg quest tiers [tier]  !openrpg questaccept <id>
#                             !openrpg questturnin -- the quest board is
#                             paged (or tier-grouped) and sent by NOTICE
#
# Party:
#   !openrpg party invite <nick> | accept | leave | list
#
# Hirelings:
#   !openrpg hireling shop | hire <cpu|npc> <tier> [decent|superb] | status | dismiss
#                             CPU/NPC allies, tiered 1-10; count toward boss party-size checks
#
# PvP:
#   !openrpg duel <nick>  !openrpg acceptduel  (gear/stats apply)
#
# Admin toggles (bot master/owner only -- everyone can view with !openrpg toggles):
#   !openrpg toggle <encounters|pvp|dungeons> <on|off>
#     encounters - random ambush monsters from !openrpg move / !openrpg adventure,
#                  and the periodic "WORLD EVENT:" channel announcements
#                  (merged into one switch -- both are the same kind of
#                  unprompted monster/flavor interruption)
#     pvp        - !openrpg duel / !openrpg acceptduel
#     dungeons   - entering dungeons and fighting raid bosses
#
# Admin settings (bot master/owner only -- everyone can view with !openrpg toggles):
#   !openrpg setting <name> <value>
#     encounter_rate - chance (0-100% or 0-1) that !openrpg move into a
#                      non-safe zone with monsters triggers an ambush.
#                      Default 55 (55%). This only tunes the rate; use
#                      !openrpg toggle encounters off to disable ambushes
#                      entirely instead of setting this to 0.
#
# Idle sessions:
#   Nothing here keeps running unattended. A dungeon raid that nobody has
#   hit for 5 minutes (orpg::idle_timeout) is saved and taken off the board:
#   the boss keeps the damage it had taken, the party is sent back to town,
#   and re-entering that dungeon resumes the same fight rather than
#   respawning a full-HP boss. !openrpg games lists what is running and what
#   is saved. A solo monster fight left idle the same length of time is
#   simply ended, so nobody comes back to find themselves still pinned in
#   combat and unable to move.
#
# Gear sets:
#   Each of the 31 dungeons (3-4 per tier, see !openrpg dungeons list) drops
#   its own four-piece set (weapon, armor,
#   trinket, hat) from BOTH its trash (!openrpg hunt inside the dungeon) and
#   its boss. Two equipped pieces of a set grant its 2-piece bonus; all four
#   grant the larger 4-piece bonus instead. Rates are farmable rather than
#   rare -- pieces come early, the last one is the grind. !openrpg set.
#
# Admin (bot master/owner only):
#   !openrpg admin delete <nickname>  permanently delete a character (and
#                             drop them from any party); saves immediately
#   !openrpg toggle <encounters|pvp|dungeons> <on|off>  (see above)
#   !openrpg setting encounter_rate <0-100|0-1>  tune ambush frequency (see above)
#
# Automation:
#   !openrpg autoheal <on|off>       auto-cast/use your best heal below 40% HP
#   !openrpg autofight                repeatedly attack your current monster
#                             until it dies, you die, or a 30-round cap is hit
#   !openrpg autodungeon <name> [passes]  enter, clear trash, then the boss,
#                             repeated for [passes] cycles (default 3, max 10)
#   !openrpg autoquest [count]       auto-accept/hunt/turn-in board quests
#                             matching your current zone (default 1, max 5)
#
# Misc:
#   !openrpg save   - reports the save policy; add "options" for the full
#                     policy breakdown. Anyone with a created character can
#                     force an immediate save with "save now". Otherwise the
#                     database is written every 15 minutes and immediately
#                     before a rehash, restart, or die.
#
# Help:
#   !openrpghelp     - full topic-by-topic guide, sent as a NOTICE directly
#                      to the player (not the channel) so it never floods
#                      the room. This is the ONLY help command -- there is
#                      no "!openrpg help"; that subcommand doesn't exist,
#                      same as any other unrecognized word after !openrpg.
#############################################################################

# saved data lives in <eggdrop>/data, see datadir.tcl
source [file join [file dirname [file normalize [info script]]] datadir.tcl]
namespace eval orpg {
    # Which channel(s) "!openrpg"/"!openrpghelp" work in. A Tcl list of one
    # or more channel names, e.g. {#yourchannel} or {#yourchannel #adventure}; an
    # EMPTY list means every channel the bot is on. Unlike a turn-based game
    # (e.g. this bot's Monopoly script), openrpg has no single shared "live
    # game" pinned to one channel -- every player's state is independent --
    # so this is purely a listen/broadcast filter, checked fresh on every
    # command via orpg::channel_allowed, with no runtime state to track.
    #
    # Config knobs (channels_cfg, datafile, invite_ttl, duel_ttl,
    # idle_timeout, idle_sweep_interval, shopstock) use `variable NAME
    # value`, which assigns on every load and every .rehash, so an edit here
    # takes effect on rehash. (A bare `set` is NOT safe inside namespace
    # eval: when the namespace variable doesn't exist yet but a GLOBAL of the
    # same name does -- "datafile" is a common one in other scripts -- `set`
    # writes that global, and every proc's `variable datafile` then reads an
    # unset variable, so every save fails.)
    variable channels_cfg {"#yourchannel"}
    if {[lsearch -not -regexp $channels_cfg {^[#&]\S+$}] >= 0} {
        putlog "orpg: channels_cfg must be a list of #channel/&channel names (or an empty list for every channel); using #yourchannel."
        set channels_cfg {"#yourchannel"}
    }
    variable datafile [file join [::datadir::dir openrpg scripts/orpg_players.db*] orpg_players.db]

    variable players;    array set players {}
    variable zones;      array set zones {}
    variable mtemplates; array set mtemplates {}
    variable items;      array set items {}
    variable spells;     array set spells {}
    variable quests;     array set quests {}
    # Dungeon gear sets (see init_world). Static data, rebuilt on every
    # source like the rest of the world definition.
    variable gearsets;   array set gearsets {}
    # item name -> set id, built once from gearsets by orpg::build_set_index.
    variable set_of_item; array set set_of_item {}

    variable party;      array set party {}
    variable invites;    array set invites {}
    variable duelreq;    array set duelreq {}
    variable raids;      array set raids {}
    # Dungeon raids that were suspended for inactivity (see orpg::idle_sweep).
    # Same dict shape as a live raid, plus saved_at/reason, keyed by dungeon
    # zone exactly like raids() is. Persisted with everything else, and
    # restored in place of a fresh full-HP boss when somebody re-enters that
    # dungeon -- otherwise "saving" the game would just mean discarding it.
    variable savedgames; array set savedgames {}
    variable pub_binds {}
    variable cmd_bucket; array set cmd_bucket {}

    # How long a pending party invite / duel challenge stays valid, in
    # seconds, before it's treated as expired (checked on accept) and swept
    # away outright by orpg::sweep_expired (called from world_tick) so
    # never-accepted invites/challenges don't sit in these arrays forever.
    variable invite_ttl 300
    variable duel_ttl   120

    # !openrpg save now lets anyone with a created character force an
    # immediate save (see orpg::cmd_save). Otherwise, the game data saves
    # on its own every 15 minutes (orpg::autosave) and immediately before
    # rehash, restart, and die (see the lifecycle handlers below).

    # Nothing in this game is supposed to keep running unattended. A dungeon
    # raid is a live, persistent, shared boss fight: once created it sat in
    # raids() at whatever HP it had been beaten down to, holding its whole
    # party's roster, indefinitely -- through every save file and every
    # restart -- even if the last person walked away hours ago. Same for a
    # solo monster encounter parked on a player who stopped typing.
    #
    # After this many seconds with no action, orpg::idle_sweep suspends the
    # session: a raid is written to savedgames() (see there) and removed
    # from the live board, its party is sent back to town, and a stalled
    # solo fight is simply ended. The game state is preserved, not thrown
    # away -- re-entering that dungeon resumes the boss exactly where it was
    # left, and !openrpg games lists everything currently parked.
    variable idle_timeout 300

    # How often the idle sweep runs, in minutes (Eggdrop's timer resolution).
    # The effective delay before a session is suspended is therefore
    # idle_timeout plus up to this much.
    variable idle_sweep_interval 1

    # Admin-flippable world switches. 1 = on, 0 = off. Persisted across
    # rehash/restart via orpg::save/orpg::load like everything else.
    # Kept across a .rehash (the save file is only read once per bot
    # process -- see the bottom of this file); normalize_toggles fills in
    # any missing switch.
    variable toggles
    if {![array exists toggles]} {
        array set toggles {
            encounters   1
            pvp          1
            dungeons     1
        }
    }

    # Admin-tunable numeric settings (as opposed to the on/off toggles
    # above). encounter_rate is the chance (0.0-1.0) that walking into a
    # non-safe zone with monsters via !openrpg move triggers an ambush.
    # Persisted the same way as toggles.
    variable settings
    if {![array exists settings]} {
        array set settings {
            encounter_rate 0.55
        }
    }

    # command word (no leading !) -> handler proc, used by the single
    # "!openrpg <command> ..." dispatcher near the bottom of this file.
    variable cmd_table

    # Town shop stock. NOTE: this is a braced Tcl list, so every word in it
    # is a literal element -- a "#" line inside these braces would be parsed
    # as the item named "#", not as a comment, and cmd_shop would then fail
    # looking it up in the items array. Keep commentary outside the braces.
    #
    # The trailing tier blocks are the per-tier magic kits added alongside
    # the gear sets (apprentice through transcendent, four slots each), so
    # magic is purchasable at every level rather than only from late drops.
    # Dungeon set pieces are deliberately NOT stocked -- those only drop.
    variable shopstock {
        battle_axe chainmail celestial_raiment dawnbringer demon_reaper dragon_lance
        dragon_scale_armor dragonlord_plate enchanted_staff iron_sword leather_armor
        mithril_armor mythril_blade moonsteel_sword phoenix_mail runeblade runic_plate
        shadowfang shadowweave short_sword stormcaller_staff steel_armor void_scythe
        wooden_shield anglers_spear quarrymans_pick obsidian_blade riverscale_armor
        obsidian_plate lucky_charm warlords_signet arcane_amulet pointed_hat
        plate_helm dragonscale_hood worldender voidsoul_plate astral_relic
        crown_of_the_void godslayer_blade aegis_of_the_fallen wraithbound_cloak eternity_shard
        potion greater_potion mana_potion greater_mana_potion
        healkit greater_healkit mana_kit greater_mana_kit
        party_healkit greater_party_healkit supreme_party_healkit
        apprentice_wand apprentice_robe apprentice_charm apprentice_cowl
        adept_wand adept_robe adept_charm adept_cowl
        journeyman_wand journeyman_robe journeyman_charm journeyman_cowl
        scholar_wand scholar_robe scholar_charm scholar_cowl
        magister_wand magister_robe magister_charm magister_cowl
        archon_wand archon_robe archon_charm archon_cowl
        sorcerer_wand sorcerer_robe sorcerer_charm sorcerer_cowl
        warden_wand warden_robe warden_charm warden_cowl
        celestial_wand celestial_robe celestial_charm celestial_cowl
        transcendent_wand transcendent_robe transcendent_charm transcendent_cowl
    }
}

# True if $chan is one of the configured channels (or channels_cfg is empty,
# meaning every channel is allowed). Case-insensitive.
proc orpg::channel_allowed {chan} {
    variable channels_cfg
    if {![llength $channels_cfg]} { return 1 }
    set c [string tolower $chan]
    foreach allowed $channels_cfg {
        if {[string tolower $allowed] eq $c} { return 1 }
    }
    return 0
}

# Sends $msg to every configured channel (or every channel the bot is
# currently on, if channels_cfg is empty). For unprompted events that have no
# single invoking $chan to reply into -- idle-sweep raid suspensions and the
# periodic world-tick announcement -- unlike a player command, which always
# has the channel it was typed in and is gated with channel_allowed instead.
proc orpg::broadcast {msg} {
    variable channels_cfg
    if {[llength $channels_cfg]} {
        foreach c $channels_cfg { putserv "PRIVMSG $c :$msg" }
    } else {
        foreach c [channels] { putserv "PRIVMSG $c :$msg" }
    }
}

#############################################################################
# WORLD DEFINITION
#############################################################################

proc orpg::init_world {} {
    variable zones
    variable mtemplates
    variable items
    variable spells
    variable quests
    variable gearsets

    # BUG FIX: these six arrays are static world data, fully rebuilt by this
    # proc every time the script (re)loads -- but "array set" only adds/
    # overwrites keys, it never removes ones that are no longer in the
    # literal data below. Eggdrop re-sources this file in place on every
    # .rehash without restarting, so a zone, monster, item, spell, quest or
    # gear set that gets renamed or deleted in a future edit would silently
    # keep living in memory under its old name after a rehash -- reachable by
    # stale player state (e.g. a zone field still pointing at it) and
    # invisible until a full bot restart. Clearing each array first makes a
    # rehash produce exactly the world defined below, no leftovers.
    array unset zones *
    array unset mtemplates *
    array unset items *
    array unset spells *
    array unset quests *
    array unset gearsets *

    array set zones {
        town           {desc "A bustling town square. Blacksmith, mage tower, guild hall and quest board line the road. Roads lead into forests, ruins and mountains." exits {n north_road s south_road e east_road w west_road ne dungeon_gate nw whispering_woods se riverside sw stonevale_quarry} monsters {} safe 1}

        north_road     {desc "A worn dirt road heading into the woods." exits {s town n darkwood} monsters {wolf} safe 0}
        darkwood       {desc "A dense, shadowy forest. Something rustles in the underbrush." exits {s north_road n darkwood_deep e cave_entrance} monsters {wolf goblin shadow_stalker} safe 0}
        darkwood_deep  {desc "The forest grows darker and colder here. Twisted trees block the light." exits {s darkwood n haunted_grove} monsters {shadow_stalker ghoul} safe 0}
        haunted_grove  {desc "Pale mist clings to gnarled, groaning trees. This place feels wrong." exits {s darkwood_deep n shadow_temple} monsters {ghoul banshee treant} safe 0}
        shadow_temple  {desc "A crumbling black temple radiates cold dread. The Lich King awaits within." exits {s haunted_grove} monsters {lich_king} safe 0}

        cave_entrance  {desc "A damp cave mouth yawns in the hillside." exits {w darkwood n deep_cave} monsters {cave_bat kobold} safe 0}
        deep_cave      {desc "The cave narrows into twisting tunnels. Strange lights glimmer ahead." exits {s cave_entrance n crystal_caverns} monsters {kobold crystal_golem} safe 0}
        crystal_caverns {desc "Enormous glowing crystals jut from every surface." exits {s deep_cave} monsters {crystal_golem gem_spider} safe 0}

        south_road     {desc "The road south turns muddy and overgrown." exits {n town s fen} monsters {marsh_rat} safe 0}
        fen            {desc "A murky fen. Will-o-wisps flicker over black water." exits {n south_road s black_marsh} monsters {marsh_rat will_o_wisp} safe 0}
        black_marsh    {desc "The swamp deepens; twisted trees rise from the muck." exits {n fen s sunken_ruins} monsters {will_o_wisp bog_troll swamp_witch} safe 0}
        sunken_ruins   {desc "Half-submerged ruins. A many-headed shape stirs in the water." exits {n black_marsh} monsters {hydra} safe 0}

        east_road      {desc "The eastern road opens onto rolling grassland." exits {w town e golden_plains} monsters {bandit} safe 0}
        golden_plains  {desc "Open grassy plains stretch to the horizon." exits {w east_road e bandit_camp} monsters {bandit golden_hawk} safe 0}
        bandit_camp    {desc "A rough camp of tents and campfires. Bandits eye you warily." exits {w golden_plains e old_fort} monsters {mercenary bandit_captain} safe 0}
        old_fort       {desc "A ruined fort flying a black banner. The Bandit King rules here." exits {w bandit_camp} monsters {bandit_king} safe 0}

        west_road      {desc "The western road climbs toward rocky hills." exits {e town w rocky_foothills} monsters {rockling} safe 0}
        rocky_foothills {desc "Loose scree and jagged rock make footing treacherous." exits {e west_road w mountain_pass} monsters {rockling mountain_goat} safe 0}
        mountain_pass  {desc "A narrow, windswept pass cuts between towering peaks." exits {e rocky_foothills w frost_peak} monsters {ice_wolf mountain_goat} safe 0}
        frost_peak     {desc "Snow and ice blanket everything. The air burns your lungs." exits {e mountain_pass w dragon_lair} monsters {ice_wolf frost_giant} safe 0}
        dragon_lair    {desc "A vast cavern of bones and gold. An ancient wyrm sleeps atop its hoard - for now." exits {e frost_peak n sundered_wastes} monsters {ancient_wyrm} safe 0}
        sundered_wastes {desc "Beyond the dragon's hoard, the mountain splits into a cracked, ashen wasteland under a bruised sky." exits {s dragon_lair n worldscar} monsters {cinder_wyrm ashfall_revenant} safe 0}
        worldscar      {desc "A raw wound torn into the earth itself, radiating power older than the gods. The strongest wanderers of the realm are drawn here." exits {s sundered_wastes} monsters {sundered_colossus storm_herald} safe 0}

        riverside      {desc "Reed-lined riverbanks where fisherfolk cast their nets, wary of what surfaces in the current." exits {nw town e mill_bridge} monsters {river_serpent silt_crab} safe 0}
        mill_bridge    {desc "A rickety wooden bridge creaks over the rushing water." exits {w riverside e old_mill} monsters {river_serpent giant_toad} safe 0}
        old_mill       {desc "An abandoned watermill, its wheel still groaning in the current. Something restless haunts the grain loft." exits {w mill_bridge} monsters {mill_wraith giant_toad} safe 0}

        stonevale_quarry {desc "A disused dwarven quarry cut into the hillside, half-collapsed and echoing." exits {ne town s quarry_depths} monsters {quarry_golem stone_bat} safe 0}
        quarry_depths  {desc "The quarry drops into a maze of dwarven tunnels, glowing faintly with veins of magma." exits {n stonevale_quarry s obsidian_forge} monsters {stone_bat magma_worm} safe 0}
        obsidian_forge {desc "An ancient dwarven forge, its furnace still burning after centuries. Something forged of living obsidian guards the anvil." exits {n quarry_depths} monsters {forge_wraith obsidian_colossus} safe 0}
    }

    array set mtemplates {
        wolf           {level 1  hp 18  atk 4  def 1  xp 15  gold 5}
        goblin         {level 1  hp 20  atk 5  def 1  xp 18  gold 8}
        shadow_stalker {level 2  hp 24  atk 6  def 2  xp 22  gold 10}
        cave_bat       {level 2  hp 16  atk 6  def 0  xp 16  gold 4}
        kobold         {level 2  hp 26  atk 6  def 2  xp 22  gold 10}
        marsh_rat      {level 1  hp 16  atk 4  def 1  xp 14  gold 5}
        bandit         {level 2  hp 28  atk 7  def 2  xp 24  gold 20}
        rockling       {level 1  hp 20  atk 5  def 2  xp 17  gold 8}

        ghoul          {level 4  hp 38  atk 10 def 3  xp 40  gold 18}
        will_o_wisp    {level 3  hp 28  atk 8  def 1  xp 30  gold 12}
        bog_troll      {level 5  hp 50  atk 11 def 4  xp 55  gold 25}
        golden_hawk    {level 3  hp 26  atk 9  def 1  xp 28  gold 14}
        mercenary      {level 4  hp 40  atk 11 def 3  xp 42  gold 28}
        mountain_goat  {level 3  hp 30  atk 7  def 2  xp 26  gold 12}
        ice_wolf       {level 4  hp 36  atk 10 def 3  xp 38  gold 18}
        crystal_golem  {level 5  hp 55  atk 12 def 6  xp 58  gold 30}

        banshee        {level 7  hp 60  atk 15 def 4  xp 90  gold 40}
        treant         {level 8  hp 75  atk 14 def 7  xp 100 gold 45}
        swamp_witch    {level 7  hp 58  atk 16 def 3  xp 92  gold 42}
        bandit_captain {level 7  hp 62  atk 15 def 5  xp 95  gold 50}
        gem_spider     {level 8  hp 70  atk 17 def 5  xp 105 gold 48}
        frost_giant    {level 10 hp 100 atk 20 def 8  xp 150 gold 70}

        lich_king      {level 18 hp 220 atk 32 def 12 xp 450 gold 220}
        hydra          {level 17 hp 200 atk 30 def 10 xp 420 gold 200}
        bandit_king    {level 15 hp 180 atk 28 def 9  xp 380 gold 180}
        ancient_wyrm   {level 20 hp 260 atk 36 def 14 xp 500 gold 250}

        river_serpent  {level 2  hp 24  atk 6  def 2  xp 20  gold 9}
        silt_crab      {level 1  hp 22  atk 5  def 3  xp 17  gold 7}
        giant_toad     {level 3  hp 30  atk 7  def 2  xp 27  gold 12}
        mill_wraith    {level 6  hp 65  atk 14 def 4  xp 85  gold 38}

        quarry_golem   {level 9  hp 95  atk 19 def 7  xp 140 gold 65}
        stone_bat      {level 9  hp 60  atk 17 def 4  xp 100 gold 45}
        magma_worm     {level 13 hp 140 atk 26 def 9  xp 230 gold 100}
        forge_wraith   {level 17 hp 190 atk 33 def 10 xp 380 gold 170}
        obsidian_colossus {level 22 hp 300 atk 42 def 16 xp 600 gold 300}
    }

    array set items {
        fists               {type weapon slot weapon bonus 0  price 0}
        rusty_dagger        {type weapon slot weapon bonus 3  price 15}
        short_sword         {type weapon slot weapon bonus 4  price 25}
        iron_sword          {type weapon slot weapon bonus 9  price 75}
        battle_axe          {type weapon slot weapon bonus 12 price 150}
        enchanted_staff     {type weapon slot weapon bonus 15 price 300}
        mythril_blade       {type weapon slot weapon bonus 20 price 500}
        anglers_spear       {type weapon slot weapon bonus 6  price 55}
        quarrymans_pick     {type weapon slot weapon bonus 13 price 350}
        obsidian_blade      {type weapon slot weapon bonus 55 magic 5 price 6500}

        lucky_charm         {type trinket slot trinket bonus 8  price 400}
        warlords_signet     {type trinket slot trinket bonus 15 price 1500}
        arcane_amulet       {type trinket slot trinket bonus 5  magic 4 price 2000}

        pointed_hat         {type hat slot hat bonus 5  magic 2 price 150}
        plate_helm          {type hat slot hat bonus 10 price 300}
        dragonscale_hood    {type hat slot hat bonus 20 magic 3 price 3500}

        rags                {type armor  slot armor  bonus 0  price 0}
        leather_armor       {type armor  slot armor  bonus 4  price 40}
        steel_armor         {type armor  slot armor  bonus 9  price 120}
        wooden_shield       {type armor  slot armor  bonus 3  price 20}
        dragon_scale_armor  {type armor  slot armor  bonus 18 price 550}
        riverscale_armor    {type armor  slot armor  bonus 5  price 60}
        obsidian_plate      {type armor  slot armor  bonus 65 magic 4 price 6800}

        potion              {type potion effect heal amount 30 price 15}
        greater_potion      {type potion effect heal amount 70 price 35}
        mana_potion         {type potion effect mana amount 20 price 15}
        greater_mana_potion {type potion effect mana amount 50 price 35}

        healkit             {type kit effect heal amount 50  price 25}
        greater_healkit     {type kit effect heal amount 120 price 60}
        mana_kit            {type kit effect mana amount 35  price 25}
        greater_mana_kit    {type kit effect mana amount 90  price 60}
    }

    # Tier-gated class abilities: 10 classes x 10 tiers (one unlock per
    # character tier, tiers advance every 5 levels -- see orpg::tier).
    # type dmg = damages your current monster/boss target using the class's
    # resource stat (see orpg::caststat); type heal = restores HP to self or
    # a targeted party member; type buff = a passive perk that's simply
    # always on once your tier reaches it -- no cast, no mana (see
    # orpg::passive_bonus). Higher tier = higher cost + higher power for
    # dmg/heal, roughly linear; "cost"/"power" on a buff entry are unused
    # (kept only so the tier-gating logic is uniform across all three types).
    array set spells {

        firebolt               {class mage        tier 1  cost 8   type dmg  power 1.55  name "Firebolt"}
        frostbolt              {class mage        tier 2  cost 11  type dmg  power 1.9   name "Frostbolt"}
        arcane_missile         {class mage        tier 3  cost 14  type dmg  power 2.25  name "Arcane Missile"}
        lightning_lance        {class mage        tier 4  cost 17  type dmg  power 2.6   name "Lightning Lance"}
        arcane_blast           {class mage        tier 5  cost 20  type dmg  power 2.95  name "Arcane Blast"}
        blizzard               {class mage        tier 6  cost 23  type dmg  power 3.3   name "Blizzard"}
        chain_lightning        {class mage        tier 7  cost 26  type dmg  power 3.65  name "Chain Lightning"}
        meteor                 {class mage        tier 8  cost 29  type dmg  power 4.0   name "Meteor"}
        arcane_devastation     {class mage        tier 9  cost 32  type dmg  power 4.35  name "Arcane Devastation"}
        arcane_cataclysm       {class mage        tier 10 cost 35  type dmg  power 4.7   name "Arcane Cataclysm"}

        smite                  {class priest      tier 1  cost 8   type dmg  power 1.55  name "Smite"}
        heal                   {class priest      tier 2  cost 11  type heal power 48    name "Heal"}
        bless                  {class priest      tier 3  cost 14  type buff power 17    name "Bless"}
        greater_heal           {class priest      tier 4  cost 17  type heal power 76    name "Greater Heal"}
        holy_nova              {class priest      tier 5  cost 20  type dmg  power 2.95  name "Holy Nova"}
        sanctuary              {class priest      tier 6  cost 23  type buff power 26    name "Sanctuary"}
        divine_wrath           {class priest      tier 7  cost 26  type dmg  power 3.65  name "Divine Wrath"}
        mass_heal              {class priest      tier 8  cost 29  type heal power 132   name "Mass Heal"}
        divine_judgment        {class priest      tier 9  cost 32  type dmg  power 4.35  name "Divine Judgment"}
        light_of_rebirth       {class priest      tier 10 cost 35  type heal power 160   name "Light of Rebirth"}

        sneak_stab             {class rogue       tier 1  cost 8   type dmg  power 1.55  name "Sneak Stab"}
        poison_blade           {class rogue       tier 2  cost 11  type dmg  power 1.9   name "Poison Blade"}
        evasion                {class rogue       tier 3  cost 14  type buff power 17    name "Evasion"}
        backstab               {class rogue       tier 4  cost 17  type dmg  power 2.6   name "Backstab"}
        shadowstep             {class rogue       tier 5  cost 20  type buff power 23    name "Shadowstep"}
        garrote                {class rogue       tier 6  cost 23  type dmg  power 3.3   name "Garrote"}
        death_mark             {class rogue       tier 7  cost 26  type buff power 29    name "Death Mark"}
        blade_flurry           {class rogue       tier 8  cost 29  type dmg  power 4.0   name "Blade Flurry"}
        assassinate            {class rogue       tier 9  cost 32  type dmg  power 4.35  name "Assassinate"}
        shadow_reaper          {class rogue       tier 10 cost 35  type dmg  power 4.7   name "Shadow Reaper"}

        power_strike           {class warrior     tier 1  cost 8   type dmg  power 1.55  name "Power Strike"}
        shield_bash            {class warrior     tier 2  cost 11  type dmg  power 1.9   name "Shield Bash"}
        rally                  {class warrior     tier 3  cost 14  type buff power 17    name "Rally"}
        cleave                 {class warrior     tier 4  cost 17  type dmg  power 2.6   name "Cleave"}
        second_wind            {class warrior     tier 5  cost 20  type heal power 90    name "Second Wind"}
        whirlwind              {class warrior     tier 6  cost 23  type dmg  power 3.3   name "Whirlwind"}
        battle_shout           {class warrior     tier 7  cost 26  type buff power 29    name "Battle Shout"}
        execute                {class warrior     tier 8  cost 29  type dmg  power 4.0   name "Execute"}
        unstoppable_force      {class warrior     tier 9  cost 32  type buff power 35    name "Unstoppable Force"}
        warlords_wrath         {class warrior     tier 10 cost 35  type dmg  power 4.7   name "Warlord's Wrath"}

        aimed_shot             {class ranger      tier 1  cost 8   type dmg  power 1.55  name "Aimed Shot"}
        hunters_mark           {class ranger      tier 2  cost 11  type buff power 14    name "Hunter's Mark"}
        multishot              {class ranger      tier 3  cost 14  type dmg  power 2.25  name "Multishot"}
        camouflage             {class ranger      tier 4  cost 17  type buff power 20    name "Camouflage"}
        piercing_arrow         {class ranger      tier 5  cost 20  type dmg  power 2.95  name "Piercing Arrow"}
        volley                 {class ranger      tier 6  cost 23  type dmg  power 3.3   name "Volley"}
        beast_call             {class ranger      tier 7  cost 26  type buff power 29    name "Beast Call"}
        explosive_shot         {class ranger      tier 8  cost 29  type dmg  power 4.0   name "Explosive Shot"}
        deadeye                {class ranger      tier 9  cost 32  type buff power 35    name "Deadeye"}
        storm_of_arrows        {class ranger      tier 10 cost 35  type dmg  power 4.7   name "Storm of Arrows"}

        holy_strike            {class paladin     tier 1  cost 8   type dmg  power 1.55  name "Holy Strike"}
        lay_on_hands           {class paladin     tier 2  cost 11  type heal power 48    name "Lay on Hands"}
        blessing_of_might      {class paladin     tier 3  cost 14  type buff power 17    name "Blessing of Might"}
        consecration           {class paladin     tier 4  cost 17  type dmg  power 2.6   name "Consecration"}
        divine_shield          {class paladin     tier 5  cost 20  type heal power 90    name "Divine Shield"}
        holy_light             {class paladin     tier 6  cost 23  type heal power 104   name "Holy Light"}
        avengers_shield        {class paladin     tier 7  cost 26  type dmg  power 3.65  name "Avenger's Shield"}
        righteous_fury         {class paladin     tier 8  cost 29  type buff power 32    name "Righteous Fury"}
        divine_storm           {class paladin     tier 9  cost 32  type dmg  power 4.35  name "Divine Storm"}
        ashbringers_wrath      {class paladin     tier 10 cost 35  type dmg  power 4.7   name "Ashbringer's Wrath"}

        reckless_swing         {class barbarian   tier 1  cost 8   type dmg  power 1.55  name "Reckless Swing"}
        battle_cry             {class barbarian   tier 2  cost 11  type buff power 14    name "Battle Cry"}
        enrage                 {class barbarian   tier 3  cost 14  type buff power 17    name "Enrage"}
        seismic_slam           {class barbarian   tier 4  cost 17  type dmg  power 2.6   name "Seismic Slam"}
        bloodlust              {class barbarian   tier 5  cost 20  type buff power 23    name "Bloodlust"}
        thunderclap            {class barbarian   tier 6  cost 23  type dmg  power 3.3   name "Thunderclap"}
        rampage                {class barbarian   tier 7  cost 26  type dmg  power 3.65  name "Rampage"}
        unbreakable            {class barbarian   tier 8  cost 29  type heal power 132   name "Unbreakable"}
        titan_grip             {class barbarian   tier 9  cost 32  type dmg  power 4.35  name "Titan Grip"}
        world_ender_smash      {class barbarian   tier 10 cost 35  type dmg  power 4.7   name "World Ender Smash"}

        thorn_whip             {class druid       tier 1  cost 8   type dmg  power 1.55  name "Thorn Whip"}
        rejuvenation           {class druid       tier 2  cost 11  type heal power 48    name "Rejuvenation"}
        entangle               {class druid       tier 3  cost 14  type dmg  power 2.25  name "Entangle"}
        wild_growth            {class druid       tier 4  cost 17  type heal power 76    name "Wild Growth"}
        moonfire               {class druid       tier 5  cost 20  type dmg  power 2.95  name "Moonfire"}
        natures_wrath          {class druid       tier 6  cost 23  type dmg  power 3.3   name "Nature's Wrath"}
        tranquility            {class druid       tier 7  cost 26  type heal power 118   name "Tranquility"}
        hurricane              {class druid       tier 8  cost 29  type dmg  power 4.0   name "Hurricane"}
        force_of_nature        {class druid       tier 9  cost 32  type buff power 35    name "Force of Nature"}
        avatar_of_the_wild     {class druid       tier 10 cost 35  type dmg  power 4.7   name "Avatar of the Wild"}

        shadow_bolt            {class warlock     tier 1  cost 8   type dmg  power 1.55  name "Shadow Bolt"}
        curse_of_weakness      {class warlock     tier 2  cost 11  type buff power 14    name "Curse of Weakness"}
        corruption             {class warlock     tier 3  cost 14  type dmg  power 2.25  name "Corruption"}
        life_drain             {class warlock     tier 4  cost 17  type heal power 76    name "Life Drain"}
        unstable_affliction    {class warlock     tier 5  cost 20  type dmg  power 2.95  name "Unstable Affliction"}
        chaos_bolt             {class warlock     tier 6  cost 23  type dmg  power 3.3   name "Chaos Bolt"}
        summon_imp             {class warlock     tier 7  cost 26  type buff power 29    name "Summon Imp"}
        soul_fire              {class warlock     tier 8  cost 29  type dmg  power 4.0   name "Soul Fire"}
        rain_of_fire           {class warlock     tier 9  cost 32  type dmg  power 4.35  name "Rain of Fire"}
        demonic_annihilation   {class warlock     tier 10 cost 35  type dmg  power 4.7   name "Demonic Annihilation"}

        bone_spear             {class necromancer tier 1  cost 8   type dmg  power 1.55  name "Bone Spear"}
        weaken                 {class necromancer tier 2  cost 11  type buff power 14    name "Weaken"}
        death_coil             {class necromancer tier 3  cost 14  type dmg  power 2.25  name "Death Coil"}
        raise_dead             {class necromancer tier 4  cost 17  type buff power 20    name "Raise Dead"}
        drain_soul             {class necromancer tier 5  cost 20  type heal power 90    name "Drain Soul"}
        curse_of_doom          {class necromancer tier 6  cost 23  type dmg  power 3.3   name "Curse of Doom"}
        army_of_the_dead       {class necromancer tier 7  cost 26  type buff power 29    name "Army of the Dead"}
        plague_bolt            {class necromancer tier 8  cost 29  type dmg  power 4.0   name "Plague Bolt"}
        soul_harvest           {class necromancer tier 9  cost 32  type dmg  power 4.35  name "Soul Harvest"}
        apocalypse             {class necromancer tier 10 cost 35  type dmg  power 4.7   name "Apocalypse"}
    }

    array set quests {
        1 {desc "Cull the wolf population" monster wolf count 2 xp 100 gold 50}
        2 {desc "Clear bandits from the plains" monster bandit count 2 xp 150 gold 75}
        3 {desc "Purge the ghouls of the deep wood" monster ghoul count 2 xp 220 gold 100}
        4 {desc "Slay the frost giant" monster frost_giant count 1 xp 500 gold 250}
    }

    # Expanded live-world regions, dungeon entrances and high-level threats.
    array set zones {
        whispering_woods {desc "An enchanted forest where the trees whisper names of adventurers. Hidden paths appear at moonrise." exits {s darkwood e fairy_glade} monsters {dire_wolf dryad thorn_beast} safe 0}
        fairy_glade {desc "A moonlit clearing guarded by mischievous fae and ancient spirits." exits {w whispering_woods n faerie_ring} monsters {pixie faerie_drake dryad} safe 0}
        faerie_ring {desc "A ring of luminous stones. The veil between worlds is thin here." exits {s fairy_glade} monsters {fae_knight} safe 0}

        dungeon_gate {desc "A black iron gate descending beneath the earth. Party members can enter the dungeon together." exits {w town} monsters {} safe 1}
        crypt {desc "The Forgotten Crypt: burial halls packed with undead." exits {s dungeon_gate} monsters {skeleton crypt_guardian wraith} safe 0}
        spider_den {desc "A cavern webbed from floor to ceiling. Something enormous moves in the dark." exits {s dungeon_gate} monsters {giant_spider venom_spider broodmother} safe 0}
        infernal_keep {desc "A fortress built inside a volcano, ruled by demons." exits {s dungeon_gate} monsters {imp hellhound flame_demon} safe 0}
        emerald_sanctum {desc "A sacred dragon temple glittering with emerald crystal." exits {s dungeon_gate} monsters {dragonkin crystal_dragon} safe 0}
        abyssal_rift {desc "A tear in reality where demons and eldritch things spill into the world." exits {s dungeon_gate} monsters {abyss_horror voidwalker} safe 0}
        voidspire {desc "A spire of black crystal jutting from nowhere, older than the world itself. Stars die slowly in its shadow." exits {s dungeon_gate} monsters {void_reaver star_wraith} safe 0}
        godslayer_bastion {desc "The final vault beneath the dungeon gate, sealed since the last age. Whatever the gods locked away in here is waking up." exits {s dungeon_gate} monsters {godslayer_wraith fallen_champion} safe 0}

        goblin_warren {desc "A cramped den of tunnels reeking of smoke and rot. Goblin war-drums echo from somewhere below." exits {s dungeon_gate} monsters {goblin_shaman goblin_brute} safe 0}
        sunless_hollow {desc "A lightless cavern where the air itself feels hungry. Things that fear no light lurk here." exits {s dungeon_gate} monsters {cave_troll blind_stalker} safe 0}
        ashen_ruins {desc "The scorched remains of a fallen citadel, its bones half-buried in drifting ash." exits {s dungeon_gate} monsters {ash_wraith bone_golem} safe 0}
        thundering_falls {desc "A roaring waterfall hides a cavern behind its curtain, alive with storm-charged beasts." exits {s dungeon_gate} monsters {storm_serpent rapids_fiend} safe 0}
        blightmoor_asylum {desc "A quarantined asylum swallowed by blighted moorland. Its wards failed long ago." exits {s dungeon_gate} monsters {plague_horror asylum_warden} safe 0}
        frostfire_labyrinth {desc "A shifting maze of ice and flame." exits {s dungeon_gate} monsters {frostfire_elemental ember_lich} safe 0}
        titanfall_altar {desc "An ancient altar guarded by titans." exits {s dungeon_gate} monsters {titan_sentinel worldbreaker} safe 0}
        rustwater_sewers {desc "Flooded sewer tunnels beneath the town, thick with rot and rats the size of dogs." exits {s dungeon_gate} monsters {sewer_rat bilge_ghoul} safe 0}
        briar_hollow {desc "A thicket of black brambles that move against the wind, guarding something old." exits {s dungeon_gate} monsters {bramble_stalker hollow_wisp} safe 0}
        mossreach_grotto {desc "A sunken grotto slick with moss, echoing with things that swim in the dark water." exits {s dungeon_gate} monsters {grotto_eel moss_crawler} safe 0}
        drowned_cistern {desc "A collapsed cistern flooded centuries ago; drowned things still patrol its halls." exits {s dungeon_gate} monsters {cistern_wraith silt_horror} safe 0}
        cinderfall_gorge {desc "A gorge choked with volcanic ash where the ground itself still smolders." exits {s dungeon_gate} monsters {ash_hound gorge_wyrmling} safe 0}
        blackspire_ruins {desc "The black basalt ruins of a tower that fell from the sky, still humming with old magic." exits {s dungeon_gate} monsters {spire_wisp ruin_stalker} safe 0}
        stormwatch_keep {desc "A ruined watchtower lashed by endless lightning, manned by things that welcome the storm." exits {s dungeon_gate} monsters {storm_sentry thunder_hawk} safe 0}
        gale_temple {desc "A floating temple held aloft by captured wind spirits, its priests long since twisted." exits {s dungeon_gate} monsters {wind_acolyte gale_wraith} safe 0}
        bonewrack_catacombs {desc "Catacombs stacked floor to ceiling with the restless dead of a forgotten war." exits {s dungeon_gate} monsters {catacomb_shade rattling_horror} safe 0}
        ashen_mausoleum {desc "A mausoleum of grey ash-stone where funeral fires have burned, unattended, for a hundred years." exits {s dungeon_gate} monsters {mourning_wisp ash_revenant_lesser} safe 0}
        obsidian_warcamp {desc "A war camp of black glass tents pitched around a dying volcano, its raiders always drilling." exits {s dungeon_gate} monsters {warcamp_raider glass_hound} safe 0}
        shrieking_fen {desc "A fog-choked fen where something unseen shrieks between the reeds at every splash." exits {s dungeon_gate} monsters {fen_lurker reed_banshee} safe 0}
        sunken_dragonhold {desc "A drowned dragon stronghold beneath the sea, its halls still guarded by loyal wyrmkin." exits {s dungeon_gate} monsters {wyrmkin_guard sunken_drake} safe 0}
        jade_bastion {desc "A jade fortress carved from a single living crystal, sealed by the last of the dragon-priests." exits {s dungeon_gate} monsters {jade_construct bastion_priest} safe 0}
        chaos_maw {desc "A writhing wound in the world where chaos itself pours through in living shapes." exits {s dungeon_gate} monsters {chaos_spawn maw_horror} safe 0}
        world_ender_scar {desc "A scar across reality left by something that nearly ended the world once already." exits {s dungeon_gate} monsters {scar_wraith ending_horror} safe 0}
        eternity_throne {desc "A throne suspended outside of time, where a would-be god still waits to be crowned." exits {s dungeon_gate} monsters {throne_wraith eternal_guard} safe 0}
    }

    array set mtemplates {
        dire_wolf {level 6 hp 70 atk 16 def 5 xp 95 gold 35}
        dryad {level 8 hp 72 atk 18 def 5 xp 115 gold 45}
        thorn_beast {level 10 hp 105 atk 22 def 8 xp 160 gold 60}
        pixie {level 7 hp 45 atk 20 def 3 xp 105 gold 50}
        faerie_drake {level 12 hp 130 atk 26 def 9 xp 210 gold 90}
        fae_knight {level 18 hp 260 atk 34 def 13 xp 500 gold 250}
        skeleton {level 8 hp 70 atk 17 def 5 xp 110 gold 35}
        crypt_guardian {level 14 hp 170 atk 28 def 11 xp 280 gold 120}
        wraith {level 16 hp 150 atk 32 def 8 xp 330 gold 150}
        giant_spider {level 10 hp 100 atk 23 def 7 xp 170 gold 65}
        venom_spider {level 13 hp 125 atk 28 def 8 xp 240 gold 90}
        broodmother {level 19 hp 300 atk 38 def 12 xp 650 gold 300}
        imp {level 12 hp 90 atk 27 def 6 xp 190 gold 75}
        hellhound {level 16 hp 175 atk 35 def 10 xp 350 gold 150}
        flame_demon {level 21 hp 340 atk 45 def 14 xp 800 gold 400}
        dragonkin {level 18 hp 240 atk 38 def 13 xp 550 gold 250}
        crystal_dragon {level 25 hp 480 atk 52 def 18 xp 1200 gold 700}
        abyss_horror {level 24 hp 420 atk 55 def 16 xp 1100 gold 650}
        voidwalker {level 28 hp 520 atk 60 def 20 xp 1500 gold 900}
        star_wraith {level 32 hp 620 atk 68 def 24 xp 2000 gold 1200}
        void_reaver {level 34 hp 700 atk 74 def 26 xp 2400 gold 1400}

        cinder_wyrm       {level 36 hp 680  atk 70 def 24 xp 2200 gold 1000}
        ashfall_revenant  {level 40 hp 780  atk 78 def 27 xp 2600 gold 1200}
        sundered_colossus {level 44 hp 900  atk 86 def 30 xp 3200 gold 1500}
        storm_herald      {level 48 hp 1050 atk 95 def 33 xp 4000 gold 2000}
        godslayer_wraith  {level 40 hp 780  atk 80 def 28 xp 2800 gold 1300}
        fallen_champion   {level 45 hp 950  atk 90 def 32 xp 3600 gold 1700}

        goblin_shaman  {level 3  hp 26  atk 7  def 2  xp 24   gold 12}
        goblin_brute   {level 4  hp 34  atk 9  def 3  xp 30   gold 15}
        cave_troll     {level 7  hp 58  atk 14 def 5  xp 70   gold 32}
        blind_stalker  {level 8  hp 62  atk 16 def 4  xp 78   gold 35}
        ash_wraith     {level 12 hp 115 atk 24 def 7  xp 190  gold 85}
        bone_golem     {level 13 hp 135 atk 22 def 10 xp 210  gold 95}
        storm_serpent  {level 17 hp 190 atk 31 def 11 xp 340  gold 150}
        rapids_fiend   {level 18 hp 205 atk 33 def 12 xp 370  gold 165}
        plague_horror  {level 31 hp 560 atk 58 def 19 xp 1400 gold 650}
        asylum_warden  {level 33 hp 610 atk 62 def 21 xp 1550 gold 720}
        frostfire_elemental {level 25 hp 470 atk 54 def 17 xp 1250 gold 600}
        ember_lich {level 29 hp 560 atk 63 def 20 xp 1650 gold 800}
        titan_sentinel {level 42 hp 900 atk 88 def 30 xp 3300 gold 1550}
        worldbreaker {level 50 hp 1250 atk 108 def 36 xp 5200 gold 2500}

        sewer_rat            {level 4  hp 27  atk 8   def 2  xp 26   gold 13  }
        bilge_ghoul           {level 5  hp 31  atk 9   def 2  xp 31   gold 15  }
        bramble_stalker      {level 6  hp 36  atk 10  def 3  xp 35   gold 18  }
        hollow_wisp           {level 7  hp 40  atk 11  def 3  xp 42   gold 21  }
        grotto_eel           {level 9  hp 45  atk 12  def 4  xp 52   gold 23  }
        moss_crawler           {level 10 hp 52  atk 13  def 4  xp 62   gold 27  }
        cistern_wraith       {level 11 hp 54  atk 13  def 5  xp 63   gold 28  }
        silt_horror           {level 12 hp 62  atk 14  def 6  xp 76   gold 34  }
        ash_hound            {level 14 hp 68  atk 15  def 6  xp 81   gold 37  }
        gorge_wyrmling           {level 15 hp 78  atk 16  def 7  xp 98   gold 45  }
        spire_wisp       {level 16 hp 82  atk 16  def 7  xp 98   gold 45  }
        ruin_stalker           {level 17 hp 94  atk 17  def 8  xp 118   gold 54  }
        storm_sentry      {level 18 hp 87  atk 15  def 6  xp 100   gold 47  }
        thunder_hawk           {level 19 hp 100  atk 17  def 7  xp 120   gold 56  }
        wind_acolyte         {level 20 hp 103  atk 16  def 6  xp 118   gold 56  }
        gale_wraith           {level 21 hp 119  atk 17  def 7  xp 142   gold 67  }
        catacomb_shade    {level 22 hp 111  atk 16  def 7  xp 125   gold 58  }
        rattling_horror           {level 23 hp 127  atk 18  def 8  xp 150   gold 70  }
        mourning_wisp     {level 24 hp 130  atk 17  def 7  xp 145   gold 68  }
        ash_revenant_lesser           {level 25 hp 150  atk 18  def 9  xp 175   gold 82  }
        warcamp_raider    {level 25 hp 153  atk 19  def 7  xp 170   gold 81  }
        glass_hound           {level 26 hp 176  atk 21  def 9  xp 205   gold 97  }
        fen_lurker          {level 29 hp 270  atk 21  def 8  xp 341   gold 162  }
        reed_banshee           {level 30 hp 311  atk 24  def 9  xp 410   gold 195  }
        wyrmkin_guard     {level 35 hp 298  atk 25  def 10 xp 383   gold 191  }
        sunken_drake           {level 36 hp 343  atk 28  def 11 xp 460   gold 230  }
        jade_construct    {level 37 hp 346  atk 27  def 11 xp 450   gold 225  }
        bastion_priest           {level 38 hp 400  atk 30  def 13 xp 540   gold 270  }
        chaos_spawn       {level 44 hp 467  atk 30  def 12 xp 687   gold 343  }
        maw_horror           {level 45 hp 537  atk 34  def 14 xp 825   gold 412  }
        scar_wraith       {level 46 hp 540  atk 32  def 13 xp 791   gold 396  }
        ending_horror           {level 47 hp 621  atk 36  def 15 xp 950   gold 475  }
        throne_wraith     {level 54 hp 846  atk 37  def 16 xp 1166   gold 583  }
        eternal_guard           {level 55 hp 973  atk 41  def 17 xp 1400   gold 700  }
    }

    array set items {
        moonsteel_sword {type weapon slot weapon bonus 28 price 900}
        runeblade {type weapon slot weapon bonus 35 price 1800}
        shadowfang {type weapon slot weapon bonus 42 price 3000}
        stormcaller_staff {type weapon slot weapon bonus 45 magic 8 price 3200}
        dawnbringer {type weapon slot weapon bonus 52 magic 6 price 5000}
        demon_reaper {type weapon slot weapon bonus 60 magic 7 price 7500}
        dragon_lance {type weapon slot weapon bonus 70 price 10000}
        void_scythe {type weapon slot weapon bonus 82 magic 10 price 15000}
        worldender {type weapon slot weapon bonus 100 magic 14 price 25000}

        chainmail {type armor slot armor bonus 14 price 500}
        mithril_armor {type armor slot armor bonus 24 price 1400}
        runic_plate {type armor slot armor bonus 32 price 2800}
        shadowweave {type armor slot armor bonus 38 price 3600}
        phoenix_mail {type armor slot armor bonus 48 price 5500}
        dragonlord_plate {type armor slot armor bonus 60 price 9000}
        celestial_raiment {type armor slot armor bonus 72 magic 9 price 14000}
        abyssal_plate {type armor slot armor bonus 85 magic 8 price 20000}
        voidsoul_plate {type armor slot armor bonus 100 magic 12 price 28000}

        astral_relic {type trinket slot trinket bonus 30 magic 8 price 12000}
        crown_of_the_void {type hat slot hat bonus 35 magic 6 price 13000}

        godslayer_blade {type weapon slot weapon bonus 110 magic 15 price 32000}
        aegis_of_the_fallen {type armor slot armor bonus 105 magic 13 price 30000}
        wraithbound_cloak {type trinket slot trinket bonus 38 magic 10 price 18000}
        eternity_shard {type hat slot hat bonus 40 magic 9 price 17000}
    }



    array set quests {
        5 {desc "Investigate the Whispering Woods" monster dire_wolf count 4 xp 300 gold 120}
        6 {desc "Break the faerie curse" monster dryad count 3 xp 450 gold 200}
        7 {desc "Cleanse the Forgotten Crypt" monster skeleton count 8 xp 700 gold 300}
        8 {desc "End the spider brood" monster giant_spider count 6 xp 850 gold 350}
        9 {desc "Hunt the Hellhounds" monster hellhound count 4 xp 1200 gold 500}
        10 {desc "Slay the Crystal Dragon" monster crystal_dragon count 1 xp 2500 gold 1200}
        11 {desc "Survive the Abyss" monster voidwalker count 1 xp 3500 gold 1800}
    }

    # More starter-zone quests, targeting the low-level monsters in town's
    # immediate surroundings that weren't covered by quests 1-4, so new
    # characters have a fuller spread of early quest-board choices.
    array set quests {
        12 {desc "Goblin Troubles" monster goblin count 5 xp 120 gold 60}
        13 {desc "Marsh Rat Cull" monster marsh_rat count 6 xp 110 gold 55}
        14 {desc "Rockslide Pests" monster rockling count 5 xp 100 gold 50}
        15 {desc "Stalkers in Darkwood" monster shadow_stalker count 4 xp 140 gold 65}
        16 {desc "Bat Cave Cleanup" monster cave_bat count 6 xp 120 gold 55}
        17 {desc "Kobold Raiders" monster kobold count 5 xp 150 gold 70}
        18 {desc "Wisps of the Fen" monster will_o_wisp count 4 xp 180 gold 80}
        19 {desc "Goat Trouble" monster mountain_goat count 5 xp 160 gold 75}
        20 {desc "Ice Wolves of the Pass" monster ice_wolf count 4 xp 200 gold 90}
        21 {desc "Hawks Over the Plains" monster golden_hawk count 4 xp 170 gold 80}
    }

    # Quests for the new riverside (low) and stonevale/quarry (mid-high)
    # zone chains.
    array set quests {
        22 {desc "Crab Cull" monster silt_crab count 5 xp 90 gold 45}
        23 {desc "Serpents in the Shallows" monster river_serpent count 4 xp 100 gold 50}
        24 {desc "Toad Infestation" monster giant_toad count 5 xp 120 gold 55}
        25 {desc "The Miller's Ghost" monster mill_wraith count 1 xp 300 gold 140}
        26 {desc "Quarry Cleanup" monster quarry_golem count 4 xp 480 gold 220}
        27 {desc "Bat Swarm" monster stone_bat count 6 xp 450 gold 200}
        28 {desc "Magma Worms" monster magma_worm count 4 xp 650 gold 300}
        29 {desc "The Forge Wraith" monster forge_wraith count 1 xp 900 gold 420}
        30 {desc "The Obsidian Colossus" monster obsidian_colossus count 1 xp 1800 gold 850}
    }

    # Endgame + coverage quests: fills in reward quests for every remaining
    # dungeon/world monster (abyss_horror through wraith) plus the new
    # Sundered Wastes / Worldscar / Godslayer Bastion tier-9/10 content.
    array set quests {
        31 {desc "Banish the Abyss Horror" monster abyss_horror count 3 xp 4120 gold 2430}
        32 {desc "Slay the Ancient Wyrm" monster ancient_wyrm count 4 xp 2500 gold 1250}
        33 {desc "Cut Down the Bandit Captains" monster bandit_captain count 5 xp 590 gold 310}
        34 {desc "Dethrone the Bandit King" monster bandit_king count 4 xp 1900 gold 900}
        35 {desc "Silence the Banshees" monster banshee count 5 xp 560 gold 250}
        36 {desc "Clear the Bog Trolls" monster bog_troll count 5 xp 340 gold 150}
        37 {desc "Kill the Broodmother" monster broodmother count 4 xp 3250 gold 1500}
        38 {desc "Break the Crypt Guardians" monster crypt_guardian count 4 xp 1400 gold 600}
        39 {desc "Shatter the Crystal Golems" monster crystal_golem count 5 xp 360 gold 180}
        40 {desc "Thin the Dragonkin" monster dragonkin count 4 xp 2750 gold 1250}
        41 {desc "Duel the Fae Knight" monster fae_knight count 4 xp 2500 gold 1250}
        42 {desc "Hunt the Faerie Drakes" monster faerie_drake count 4 xp 1050 gold 450}
        43 {desc "Banish the Flame Demon" monster flame_demon count 3 xp 3000 gold 1500}
        44 {desc "Clear the Gem Spiders" monster gem_spider count 5 xp 650 gold 300}
        45 {desc "Slay the Hydra of the Sunken Ruins" monster hydra count 4 xp 2100 gold 1000}
        46 {desc "Purge the Imps" monster imp count 4 xp 950 gold 370}
        47 {desc "Destroy the Lich King" monster lich_king count 4 xp 2250 gold 1100}
        48 {desc "Rout the Mercenaries" monster mercenary count 5 xp 260 gold 170}
        49 {desc "Calm the Mischievous Pixies" monster pixie count 5 xp 650 gold 310}
        50 {desc "Banish the Star Wraiths" monster star_wraith count 2 xp 5000 gold 3000}
        51 {desc "Hunt the Swamp Witches" monster swamp_witch count 5 xp 570 gold 260}
        52 {desc "Cull the Thorn Beasts" monster thorn_beast count 5 xp 1000 gold 370}
        53 {desc "Fell the Corrupted Treants" monster treant count 5 xp 620 gold 280}
        54 {desc "Clear the Venom Spiders" monster venom_spider count 4 xp 1200 gold 450}
        55 {desc "Defeat the Void Reaver" monster void_reaver count 2 xp 6000 gold 3500}
        56 {desc "Banish the Wraiths" monster wraith count 4 xp 1650 gold 750}
        57 {desc "Slay the Cinder Wyrms of the Wastes" monster cinder_wyrm count 2 xp 5500 gold 2500}
        58 {desc "Put Down the Ashfall Revenants" monster ashfall_revenant count 2 xp 6500 gold 3000}
        59 {desc "Topple the Sundered Colossus" monster sundered_colossus count 1 xp 4000 gold 1870}
        60 {desc "Silence the Storm Heralds of the Worldscar" monster storm_herald count 1 xp 5000 gold 2500}
        61 {desc "Cleanse the Godslayer Wraiths" monster godslayer_wraith count 2 xp 7000 gold 3250}
        62 {desc "Defeat the Fallen Champions" monster fallen_champion count 1 xp 4500 gold 2120}

        63 {desc "Silence the Goblin Shamans" monster goblin_shaman count 5 xp 130 gold 65}
        64 {desc "Break the Goblin Brutes" monster goblin_brute count 4 xp 170 gold 85}
        65 {desc "Clear the Cave Trolls" monster cave_troll count 4 xp 380 gold 170}
        66 {desc "Hunt the Blind Stalkers" monster blind_stalker count 4 xp 420 gold 190}
        67 {desc "Banish the Ash Wraiths" monster ash_wraith count 4 xp 900 gold 400}
        68 {desc "Topple the Bone Golems" monster bone_golem count 4 xp 980 gold 440}
        69 {desc "Weather the Storm Serpents" monster storm_serpent count 4 xp 1500 gold 650}
        70 {desc "Survive the Rapids Fiends" monster rapids_fiend count 4 xp 1650 gold 720}
        71 {desc "Cleanse the Plague Horrors" monster plague_horror count 3 xp 4800 gold 2200}
        72 {desc "Subdue the Asylum Wardens" monster asylum_warden count 3 xp 5200 gold 2400}
        73 {desc "Renewed Bounty: Goblin Shamans" monster goblin_shaman count 6 xp 220 gold 110}
        74 {desc "Renewed Bounty: Goblin Brutes" monster goblin_brute count 5 xp 260 gold 130}
        75 {desc "Renewed Bounty: Cave Trolls" monster cave_troll count 5 xp 500 gold 230}
        76 {desc "Renewed Bounty: Blind Stalkers" monster blind_stalker count 5 xp 550 gold 250}
        77 {desc "Renewed Bounty: Ash Wraiths" monster ash_wraith count 5 xp 1150 gold 520}
        78 {desc "Renewed Bounty: Bone Golems" monster bone_golem count 5 xp 1250 gold 560}
        79 {desc "Renewed Bounty: Storm Serpents" monster storm_serpent count 5 xp 1850 gold 800}
        80 {desc "Renewed Bounty: Rapids Fiends" monster rapids_fiend count 5 xp 2050 gold 900}
        81 {desc "Douse the Frostfire Elementals" monster frostfire_elemental count 4 xp 5000 gold 2400}
        82 {desc "Silence the Ember Liches" monster ember_lich count 3 xp 6200 gold 3000}
        83 {desc "Renewed Bounty: Plague Horrors" monster plague_horror count 4 xp 5600 gold 2550}
        84 {desc "Renewed Bounty: Asylum Wardens" monster asylum_warden count 4 xp 6100 gold 2800}
        85 {desc "Renewed Bounty: Godslayer Wraiths" monster godslayer_wraith count 3 xp 8500 gold 3900}
        86 {desc "Renewed Bounty: Fallen Champions" monster fallen_champion count 2 xp 7000 gold 3300}
        87 {desc "Renewed Bounty: Void Reavers" monster void_reaver count 3 xp 7200 gold 4200}
        88 {desc "Renewed Bounty: Star Wraiths" monster star_wraith count 3 xp 8000 gold 4600}
        89 {desc "Bring Down the Titan Sentinels" monster titan_sentinel count 3 xp 10000 gold 4800}
        90 {desc "Slay the Worldbreaker" monster worldbreaker count 2 xp 12500 gold 6000}
        91 {desc "Second Bounty: Ember Liches" monster ember_lich count 4 xp 7600 gold 3600}
        92 {desc "Second Bounty: Frostfire Elementals" monster frostfire_elemental count 6 xp 7200 gold 3400}
    }

    # ---- Second ability per class per tier -------------------------
    # Every class had exactly one ability per tier, so a tier-up was a
    # single new button and two classes of the same tier played almost
    # identically. This is a second unlock at every tier for every
    # class (10 classes x 10 tiers = 100 more), deliberately weighted
    # toward the role the class was thin on: sustain for the melee
    # classes, a defensive/utility buff for the pure casters. Same
    # tier gate as the first ability -- both unlock at level tier*5 --
    # and costs run 2 mp above the first so the cheaper one stays the
    # spammable option.
    #
    # Cantrips (tier 0): two per class, usable from level 1 with no tier
    # requirement at all (orpg::tier never returns below 1, so a tier-0
    # minimum always passes). Magic Missile was moved out of mage's tier-1
    # slot in this table into the tier-0 cantrip band below, paired with a
    # new Hold cantrip -- both keep scaling with the caster's level exactly
    # the way every other tiered spell does, through orpg::tier(nick)
    # (bolt count on Magic Missile, hold duration on Hold). "type hold" is
    # a new mechanic: instead of damage it stuns the caster's current
    # monster for [power] rounds -- see the "monsterheld" handling in
    # orpg::resolve_round, which makes the monster skip its retaliation
    # swing while held. spark_bolt backfills the tier-1 slot Magic Missile
    # vacated so every class still has exactly one entry per tier in this
    # table (paired with the older firebolt-family table for that class),
    # which is what makes 20 tiered spells + 2 cantrips = 22 per class.
    #
    # Every class's primary damage cantrip carries scales_bolts 1, the same
    # flag Magic Missile pioneered: at tier N it fires N bolts (Strike for
    # warrior, Quick Stab for rogue, Sting Shot for ranger, Smite for
    # paladin, Rage Swing for barbarian, Thorn Prick for druid, Shadow Bolt
    # for warlock, Bone Spike for necromancer), each bolt rolled and applied
    # separately at full tier-scaled power -- see orpg::cmd_cast's dmg
    # branch and orpg::cmd_boss's cast branch, both of which read
    # scales_bolts off the spell dict and loop $have_tier times when it is
    # set. Priest's Heal cantrip also carries scales_bolts 1, but for a
    # heal-type spell the flag means "multiply the heal amount by tier"
    # instead of "fire N bolts" -- see the heal branch of orpg::cmd_cast.
    # So every class's main cantrip levels up right alongside its caster,
    # the way Magic Missile always did; it was never mage-exclusive by
    # design, just the first one built.
    #
    # IMPORTANT for anyone editing the literal below: every line inside
    # this {...} is parsed as part of one big Tcl list (array set does not
    # treat "#" as a comment marker inside a braced argument -- it's only
    # a comment when it starts a top-level command, which a line inside
    # {...} never is). A stray explanatory comment placed *inside* the
    # braces silently adds extra list words and can throw off the required
    # even element count ("list must have an even number of elements" at
    # load) without any visible syntax error. Keep notes like this one
    # outside the braces, never inside.
    array set spells {

        magic_missile          {class mage        tier 0  cost 8   type dmg  power 0.95  name "Magic Missile" scales_bolts 1}
        spark_bolt              {class mage        tier 1  cost 8   type dmg  power 0.95  name "Spark Bolt"}
        mana_shield            {class mage        tier 2  cost 13  type buff power 16    name "Mana Shield"}
        frost_nova             {class mage        tier 3  cost 16  type dmg  power 2.25  name "Frost Nova"}
        arcane_focus           {class mage        tier 4  cost 19  type buff power 21    name "Arcane Focus"}
        flame_wave             {class mage        tier 5  cost 22  type dmg  power 2.95  name "Flame Wave"}
        ice_lance              {class mage        tier 6  cost 25  type dmg  power 3.30  name "Ice Lance"}
        arcane_renewal         {class mage        tier 7  cost 28  type heal power 146   name "Arcane Renewal"}
        starfall               {class mage        tier 8  cost 31  type dmg  power 4.00  name "Starfall"}
        singularity            {class mage        tier 9  cost 34  type dmg  power 4.35  name "Singularity"}
        eternal_flame          {class mage        tier 10 cost 37  type dmg  power 4.70  name "Eternal Flame"}

        prayer                 {class priest      tier 1  cost 10  type buff power 14    name "Prayer"}
        shield_of_faith        {class priest      tier 2  cost 13  type buff power 16    name "Shield of Faith"}
        searing_light          {class priest      tier 3  cost 16  type dmg  power 2.25  name "Searing Light"}
        renew                  {class priest      tier 4  cost 19  type heal power 98    name "Renew"}
        purge                  {class priest      tier 5  cost 22  type dmg  power 2.95  name "Purge"}
        guardian_spirit        {class priest      tier 6  cost 25  type heal power 130   name "Guardian Spirit"}
        word_of_pain           {class priest      tier 7  cost 28  type dmg  power 3.65  name "Word of Pain"}
        benediction            {class priest      tier 8  cost 31  type buff power 31    name "Benediction"}
        hammer_of_faith        {class priest      tier 9  cost 34  type dmg  power 4.35  name "Hammer of Faith"}
        resurrection_light     {class priest      tier 10 cost 37  type heal power 194   name "Resurrection Light"}

        quick_slash            {class rogue       tier 1  cost 10  type dmg  power 1.55  name "Quick Slash"}
        smoke_bomb             {class rogue       tier 2  cost 13  type buff power 16    name "Smoke Bomb"}
        throat_cut             {class rogue       tier 3  cost 16  type dmg  power 2.25  name "Throat Cut"}
        vanish                 {class rogue       tier 4  cost 19  type buff power 21    name "Vanish"}
        crippling_strike       {class rogue       tier 5  cost 22  type dmg  power 2.95  name "Crippling Strike"}
        fan_of_knives          {class rogue       tier 6  cost 25  type dmg  power 3.30  name "Fan of Knives"}
        adrenaline_rush        {class rogue       tier 7  cost 28  type buff power 28    name "Adrenaline Rush"}
        ambush                 {class rogue       tier 8  cost 31  type dmg  power 4.00  name "Ambush"}
        night_stalker          {class rogue       tier 9  cost 34  type buff power 33    name "Night Stalker"}
        thousand_cuts          {class rogue       tier 10 cost 37  type dmg  power 4.70  name "Thousand Cuts"}

        bash                   {class warrior     tier 1  cost 10  type dmg  power 1.55  name "Bash"}
        guard_stance           {class warrior     tier 2  cost 13  type buff power 16    name "Guard Stance"}
        sunder_armor           {class warrior     tier 3  cost 16  type dmg  power 2.25  name "Sunder Armor"}
        war_banner             {class warrior     tier 4  cost 19  type buff power 21    name "War Banner"}
        heroic_leap            {class warrior     tier 5  cost 22  type dmg  power 2.95  name "Heroic Leap"}
        shield_wall            {class warrior     tier 6  cost 25  type buff power 26    name "Shield Wall"}
        mortal_strike          {class warrior     tier 7  cost 28  type dmg  power 3.65  name "Mortal Strike"}
        bloodthirst            {class warrior     tier 8  cost 31  type heal power 162   name "Bloodthirst"}
        last_stand             {class warrior     tier 9  cost 34  type heal power 178   name "Last Stand"}
        bladestorm             {class warrior     tier 10 cost 37  type dmg  power 4.70  name "Bladestorm"}

        quick_shot             {class ranger      tier 1  cost 10  type dmg  power 1.55  name "Quick Shot"}
        track_prey             {class ranger      tier 2  cost 13  type buff power 16    name "Track Prey"}
        serpent_sting          {class ranger      tier 3  cost 16  type dmg  power 2.25  name "Serpent Sting"}
        falcon_strike          {class ranger      tier 4  cost 19  type dmg  power 2.60  name "Falcon Strike"}
        trap_snare             {class ranger      tier 5  cost 22  type buff power 24    name "Trap Snare"}
        barbed_arrow           {class ranger      tier 6  cost 25  type dmg  power 3.30  name "Barbed Arrow"}
        wind_walk              {class ranger      tier 7  cost 28  type buff power 28    name "Wind Walk"}
        rain_of_arrows         {class ranger      tier 8  cost 31  type dmg  power 4.00  name "Rain of Arrows"}
        killshot               {class ranger      tier 9  cost 34  type dmg  power 4.35  name "Killshot"}
        hunters_fury           {class ranger      tier 10 cost 37  type buff power 36    name "Hunter's Fury"}

        seal_of_light          {class paladin     tier 1  cost 10  type buff power 14    name "Seal of Light"}
        hammer_of_justice      {class paladin     tier 2  cost 13  type dmg  power 1.90  name "Hammer of Justice"}
        devotion_aura          {class paladin     tier 3  cost 16  type buff power 19    name "Devotion Aura"}
        cleanse                {class paladin     tier 4  cost 19  type heal power 98    name "Cleanse"}
        crusader_strike        {class paladin     tier 5  cost 22  type dmg  power 2.95  name "Crusader Strike"}
        guardian_of_faith      {class paladin     tier 6  cost 25  type buff power 26    name "Guardian of Faith"}
        sacred_flame           {class paladin     tier 7  cost 28  type dmg  power 3.65  name "Sacred Flame"}
        beacon_of_light        {class paladin     tier 8  cost 31  type heal power 162   name "Beacon of Light"}
        judgment_of_kings      {class paladin     tier 9  cost 34  type dmg  power 4.35  name "Judgment of Kings"}
        avatar_of_light        {class paladin     tier 10 cost 37  type buff power 36    name "Avatar of Light"}

        wild_swing             {class barbarian   tier 1  cost 10  type dmg  power 1.55  name "Wild Swing"}
        roar                   {class barbarian   tier 2  cost 13  type buff power 16    name "Roar"}
        hamstring              {class barbarian   tier 3  cost 16  type dmg  power 2.25  name "Hamstring"}
        frenzy                 {class barbarian   tier 4  cost 19  type buff power 21    name "Frenzy"}
        skull_crack            {class barbarian   tier 5  cost 22  type dmg  power 2.95  name "Skull Crack"}
        blood_rage             {class barbarian   tier 6  cost 25  type heal power 130   name "Blood Rage"}
        earthshaker            {class barbarian   tier 7  cost 28  type dmg  power 3.65  name "Earthshaker"}
        berserk                {class barbarian   tier 8  cost 31  type buff power 31    name "Berserk"}
        mountain_breaker       {class barbarian   tier 9  cost 34  type dmg  power 4.35  name "Mountain Breaker"}
        ragnarok               {class barbarian   tier 10 cost 37  type dmg  power 4.70  name "Ragnarok"}

        bramble_lash           {class druid       tier 1  cost 10  type dmg  power 1.55  name "Bramble Lash"}
        barkskin               {class druid       tier 2  cost 13  type buff power 16    name "Barkskin"}
        sunfire                {class druid       tier 3  cost 16  type dmg  power 2.25  name "Sunfire"}
        regrowth               {class druid       tier 4  cost 19  type heal power 98    name "Regrowth"}
        starsurge              {class druid       tier 5  cost 22  type dmg  power 2.95  name "Starsurge"}
        ironbark               {class druid       tier 6  cost 25  type buff power 26    name "Ironbark"}
        wild_charge            {class druid       tier 7  cost 28  type dmg  power 3.65  name "Wild Charge"}
        natures_grace          {class druid       tier 8  cost 31  type heal power 162   name "Nature's Grace"}
        typhoon                {class druid       tier 9  cost 34  type dmg  power 4.35  name "Typhoon"}
        wrath_of_the_grove     {class druid       tier 10 cost 37  type dmg  power 4.70  name "Wrath of the Grove"}

        dark_touch             {class warlock     tier 1  cost 10  type dmg  power 1.55  name "Dark Touch"}
        drain_life             {class warlock     tier 2  cost 13  type heal power 66    name "Drain Life"}
        shadow_ward            {class warlock     tier 3  cost 16  type buff power 19    name "Shadow Ward"}
        hellfire               {class warlock     tier 4  cost 19  type dmg  power 2.60  name "Hellfire"}
        fear                   {class warlock     tier 5  cost 22  type buff power 24    name "Fear"}
        demon_skin             {class warlock     tier 6  cost 25  type buff power 26    name "Demon Skin"}
        shadowburn             {class warlock     tier 7  cost 28  type dmg  power 3.65  name "Shadowburn"}
        soul_leech             {class warlock     tier 8  cost 31  type heal power 162   name "Soul Leech"}
        doom_bolt              {class warlock     tier 9  cost 34  type dmg  power 4.35  name "Doom Bolt"}
        infernal_rift          {class warlock     tier 10 cost 37  type dmg  power 4.70  name "Infernal Rift"}

        grave_chill            {class necromancer tier 1  cost 10  type dmg  power 1.55  name "Grave Chill"}
        bone_armor             {class necromancer tier 2  cost 13  type buff power 16    name "Bone Armor"}
        corpse_burst           {class necromancer tier 3  cost 16  type dmg  power 2.25  name "Corpse Burst"}
        siphon_life            {class necromancer tier 4  cost 19  type heal power 98    name "Siphon Life"}
        rotting_touch          {class necromancer tier 5  cost 22  type dmg  power 2.95  name "Rotting Touch"}
        skeletal_guard         {class necromancer tier 6  cost 25  type buff power 26    name "Skeletal Guard"}
        blight_wave            {class necromancer tier 7  cost 28  type dmg  power 3.65  name "Blight Wave"}
        death_pact             {class necromancer tier 8  cost 31  type heal power 162   name "Death Pact"}
        grave_tide             {class necromancer tier 9  cost 34  type dmg  power 4.35  name "Grave Tide"}
        final_rest             {class necromancer tier 10 cost 37  type dmg  power 4.70  name "Final Rest"}

        hold                    {class mage        tier 0  cost 8   type hold power 2     name "Hold"}
        minor_heal              {class priest      tier 0  cost 6   type heal power 28    name "Heal" scales_bolts 1}
        minor_bless             {class priest      tier 0  cost 0   type buff power 8     name "Bless"}
        quick_stab              {class rogue       tier 0  cost 5   type dmg  power 0.65  name "Quick Stab" scales_bolts 1}
        shadow_step             {class rogue       tier 0  cost 0   type buff power 8     name "Shadow Step"}
        strike                  {class warrior     tier 0  cost 5   type dmg  power 0.65  name "Strike" scales_bolts 1}
        brace                   {class warrior     tier 0  cost 0   type buff power 8     name "Brace"}
        sting_shot              {class ranger      tier 0  cost 5   type dmg  power 0.65  name "Sting Shot" scales_bolts 1}
        keen_eye                {class ranger      tier 0  cost 0   type buff power 8     name "Keen Eye"}
        radiant_strike          {class paladin     tier 0  cost 5   type dmg  power 0.60  name "Smite" scales_bolts 1}
        aegis                   {class paladin     tier 0  cost 0   type buff power 8     name "Aegis"}
        rage_swing              {class barbarian   tier 0  cost 5   type dmg  power 0.65  name "Rage Swing" scales_bolts 1}
        toughen                 {class barbarian   tier 0  cost 0   type buff power 8     name "Toughen"}
        thorn_prick             {class druid       tier 0  cost 5   type dmg  power 0.65  name "Thorn Prick" scales_bolts 1}
        bark_ward               {class druid       tier 0  cost 0   type buff power 8     name "Bark Ward"}
        dark_spark              {class warlock     tier 0  cost 5   type dmg  power 0.65  name "Shadow Bolt" scales_bolts 1}
        imp_ward                {class warlock     tier 0  cost 0   type buff power 8     name "Imp Ward"}
        bone_spike              {class necromancer tier 0  cost 5   type dmg  power 0.65  name "Bone Spike" scales_bolts 1}
        grave_ward              {class necromancer tier 0  cost 0   type buff power 8     name "Grave Ward"}

    }

    # ---- Additional monsters, spread across every tier band --------
    # The world had thin patches: several tiers had only two or three
    # distinct monsters, so a whole level band was the same two fights
    # over and over. These fill each band out; they are layered onto
    # existing zones by the zone-monster merge further down rather than
    # by restating whole zone definitions.
    array set mtemplates {
        rabid_boar           {level 2  hp 29   atk 7   def 1  xp 35   gold 15  }
        mud_crawler          {level 1  hp 21   atk 5   def 0  xp 21   gold 8   }
        road_thief           {level 3  hp 38   atk 9   def 1  xp 53   gold 23  }
        scree_lizard         {level 2  hp 29   atk 7   def 1  xp 35   gold 15  }
        reed_lurker          {level 2  hp 29   atk 7   def 1  xp 35   gold 15  }
        tunnel_grub          {level 3  hp 38   atk 9   def 1  xp 53   gold 23  }
        bramble_horror       {level 7  hp 83   atk 17  def 4  xp 161  gold 73  }
        grave_moth           {level 6  hp 71   atk 15  def 3  xp 128  gold 58  }
        peat_stalker         {level 8  hp 96   atk 19  def 4  xp 197  gold 90  }
        plains_raider        {level 7  hp 83   atk 17  def 4  xp 161  gold 73  }
        frost_hare           {level 6  hp 71   atk 15  def 3  xp 128  gold 58  }
        mill_rat             {level 6  hp 71   atk 15  def 3  xp 128  gold 58  }
        cairn_wight          {level 12 hp 158  atk 27  def 7  xp 381  gold 174 }
        gulch_serpent        {level 13 hp 175  atk 29  def 8  xp 437  gold 199 }
        camp_enforcer        {level 14 hp 194  atk 31  def 8  xp 496  gold 226 }
        glacier_maw          {level 15 hp 213  atk 33  def 9  xp 559  gold 255 }
        shardling            {level 11 hp 141  atk 25  def 6  xp 329  gold 150 }
        slag_hound           {level 13 hp 175  atk 29  def 8  xp 437  gold 199 }
        barrow_knight        {level 17 hp 254  atk 37  def 10 xp 697  gold 317 }
        drowned_herald       {level 18 hp 276  atk 39  def 11 xp 771  gold 351 }
        iron_marauder        {level 19 hp 298  atk 41  def 11 xp 849  gold 386 }
        rime_wyrmling        {level 20 hp 322  atk 44  def 12 xp 932  gold 424 }
        forge_thrall         {level 18 hp 276  atk 39  def 11 xp 771  gold 351 }
        web_tender           {level 16 hp 233  atk 35  def 9  xp 626  gold 285 }
        ash_revenant         {level 23 hp 397  atk 50  def 14 xp 1201 gold 545 }
        cinder_stalker       {level 26 hp 479  atk 56  def 16 xp 1504 gold 682 }
        deep_howler          {level 22 hp 371  atk 48  def 13 xp 1107 gold 503 }
        torrent_wraith       {level 24 hp 423  atk 52  def 14 xp 1298 gold 589 }
        rot_chanter          {level 33 hp 702  atk 70  def 20 xp 2345 gold 1061}
        emerald_warden       {level 37 hp 847  atk 78  def 22 xp 2909 gold 1315}
        rift_spawn           {level 39 hp 925  atk 82  def 24 xp 3213 gold 1452}
        null_shade           {level 44 hp 1135 atk 93  def 27 xp 4042 gold 1825}
        titan_husk           {level 47 hp 1270 atk 99  def 29 xp 4585 gold 2069}
        bastion_sentinel     {level 49 hp 1365 atk 103 def 30 xp 4965 gold 2240}
    }

    # Layer the new monsters onto the zones they belong in. Done as a
    # merge instead of rewriting each zone's dict: a zone entry holds
    # desc/exits/safe as well as monsters, and restating all of it just
    # to append one monster is how those lists drift out of sync.
    foreach {__z __extra} {
        abyssal_rift         {rift_spawn}
        ashen_ruins          {ash_revenant}
        bandit_camp          {plains_raider camp_enforcer}
        black_marsh          {peat_stalker gulch_serpent}
        blightmoor_asylum    {rot_chanter}
        cave_entrance        {tunnel_grub}
        crypt                {cairn_wight barrow_knight}
        crystal_caverns      {shardling}
        darkwood             {rabid_boar}
        darkwood_deep        {bramble_horror}
        deep_cave            {tunnel_grub shardling}
        dragon_lair          {rime_wyrmling}
        east_road            {road_thief}
        emerald_sanctum      {emerald_warden}
        fen                  {mud_crawler}
        frost_peak           {glacier_maw rime_wyrmling}
        frostfire_labyrinth  {cinder_stalker}
        godslayer_bastion    {bastion_sentinel}
        golden_plains        {road_thief plains_raider}
        haunted_grove        {grave_moth cairn_wight}
        infernal_keep        {cinder_stalker}
        mill_bridge          {mill_rat}
        mountain_pass        {frost_hare}
        north_road           {rabid_boar}
        obsidian_forge       {forge_thrall}
        old_fort             {camp_enforcer iron_marauder}
        old_mill             {mill_rat}
        quarry_depths        {slag_hound}
        riverside            {reed_lurker}
        rocky_foothills      {scree_lizard}
        shadow_temple        {barrow_knight}
        south_road           {mud_crawler}
        spider_den           {web_tender}
        stonevale_quarry     {slag_hound}
        sundered_wastes      {ash_revenant}
        sunken_ruins         {gulch_serpent drowned_herald}
        sunless_hollow       {deep_howler}
        thundering_falls     {torrent_wraith}
        titanfall_altar      {titan_husk}
        voidspire            {null_shade}
        west_road            {scree_lizard}
        whispering_woods     {bramble_horror}
    } {
        if {![info exists zones($__z)]} { continue }
        set __zd $zones($__z)
        set __ml [dict get $__zd monsters]
        foreach __m $__extra {
            if {[lsearch -exact $__ml $__m] < 0} { lappend __ml $__m }
        }
        dict set __zd monsters $__ml
        set zones($__z) $__zd
    }
    unset -nocomplain __z __extra __zd __ml __m

    # ---- Levels 1-50 fill: 3-4 monsters per level ------------------
    # Requested coverage so every level from 1 to 50 has its own set of
    # foes rather than relying on the sparser zone-level bands above.
    # Same merge pattern as the block just above: new mtemplates entries,
    # then layered onto existing zones without restating their dicts.
    array set mtemplates {
        rust_husk            {level 1  hp 19   atk 5   def 2  xp 16   gold 8    }
        cinder_husk          {level 1  hp 18   atk 4   def 1  xp 15   gold 7    }
        bramble_grub         {level 1  hp 20   atk 5   def 2  xp 17   gold 8    }
        murk_howler          {level 2  hp 27   atk 7   def 2  xp 23   gold 11   }
        void_fiend           {level 2  hp 29   atk 7   def 3  xp 24   gold 11   }
        nettle_howler        {level 2  hp 27   atk 7   def 2  xp 23   gold 11   }
        gale_shade           {level 3  hp 34   atk 8   def 3  xp 32   gold 15   }
        marrow_fiend         {level 3  hp 39   atk 10  def 4  xp 38   gold 18   }
        hollow_spawn         {level 3  hp 33   atk 8   def 3  xp 32   gold 15   }
        sear_crawler         {level 4  hp 47   atk 12  def 4  xp 51   gold 24   }
        storm_hound          {level 4  hp 49   atk 12  def 4  xp 54   gold 25   }
        bramble_specter      {level 4  hp 40   atk 10  def 4  xp 44   gold 21   }
        rime_grub            {level 4  hp 39   atk 10  def 3  xp 43   gold 20   }
        thorn_knight         {level 5  hp 49   atk 12  def 4  xp 61   gold 29   }
        thorn_bat            {level 5  hp 46   atk 11  def 4  xp 57   gold 27   }
        bramble_wisp         {level 5  hp 58   atk 14  def 5  xp 72   gold 34   }
        moss_fiend           {level 6  hp 66   atk 15  def 5  xp 91   gold 43   }
        sear_wisp            {level 6  hp 57   atk 13  def 5  xp 78   gold 37   }
        gale_stomper         {level 6  hp 61   atk 14  def 5  xp 84   gold 39   }
        thorn_raider         {level 6  hp 60   atk 14  def 5  xp 82   gold 39   }
        grim_priestess       {level 7  hp 70   atk 15  def 6  xp 107  gold 50   }
        ash_fiend            {level 7  hp 84   atk 18  def 7  xp 127  gold 60   }
        crag_fiend           {level 7  hp 78   atk 17  def 6  xp 118  gold 55   }
        marrow_crawler       {level 8  hp 78   atk 16  def 6  xp 128  gold 60   }
        storm_crawler        {level 8  hp 93   atk 20  def 7  xp 154  gold 72   }
        rot_claw             {level 8  hp 83   atk 17  def 6  xp 137  gold 64   }
        grave_weaver         {level 8  hp 76   atk 16  def 6  xp 125  gold 59   }
        marrow_wisp          {level 9  hp 90   atk 18  def 7  xp 159  gold 75   }
        sear_spawn           {level 9  hp 97   atk 19  def 7  xp 171  gold 80   }
        bramble_drifter      {level 9  hp 93   atk 19  def 7  xp 164  gold 77   }
        fen_raider           {level 10 hp 128  atk 25  def 9  xp 240  gold 113  }
        silt_hound           {level 10 hp 108  atk 21  def 8  xp 202  gold 95   }
        bramble_fang2      {level 10 hp 131  atk 25  def 9  xp 244  gold 115  }
        grave_witch          {level 11 hp 115  atk 21  def 8  xp 227  gold 107  }
        grave_imp            {level 11 hp 119  atk 22  def 8  xp 234  gold 110  }
        gale_specter         {level 11 hp 148  atk 27  def 10 xp 292  gold 137  }
        sear_lurker          {level 12 hp 146  atk 26  def 9  xp 302  gold 142  }
        rime_golem           {level 12 hp 168  atk 30  def 11 xp 347  gold 163  }
        coal_reaver          {level 12 hp 136  atk 24  def 9  xp 279  gold 131  }
        bramble_husk         {level 13 hp 164  atk 28  def 10 xp 352  gold 165  }
        storm_knight         {level 13 hp 146  atk 25  def 9  xp 313  gold 147  }
        void_warden          {level 13 hp 153  atk 26  def 9  xp 328  gold 154  }
        murk_witch           {level 14 hp 185  atk 30  def 11 xp 412  gold 194  }
        fang_claw            {level 14 hp 210  atk 34  def 12 xp 467  gold 219  }
        husk_golem           {level 14 hp 184  atk 30  def 11 xp 409  gold 192  }
        coal_howler          {level 14 hp 159  atk 26  def 9  xp 354  gold 166  }
        rot_howler           {level 15 hp 173  atk 27  def 10 xp 396  gold 186  }
        thorn_spawn          {level 15 hp 227  atk 35  def 13 xp 522  gold 245  }
        ash_drifter          {level 15 hp 187  atk 29  def 11 xp 428  gold 201  }
        storm_brute          {level 16 hp 238  atk 36  def 13 xp 562  gold 264  }
        blight_weaver        {level 16 hp 206  atk 31  def 11 xp 486  gold 228  }
        nettle_fiend         {level 16 hp 196  atk 29  def 11 xp 463  gold 218  }
        shard_maw            {level 17 hp 242  atk 35  def 13 xp 587  gold 276  }
        hollow_reaver        {level 17 hp 237  atk 34  def 13 xp 576  gold 271  }
        hollow_howler        {level 17 hp 222  atk 32  def 12 xp 538  gold 253  }
        husk_brute           {level 17 hp 239  atk 34  def 13 xp 579  gold 272  }
        coal_bat             {level 18 hp 301  atk 42  def 15 xp 747  gold 351  }
        void_hound           {level 18 hp 231  atk 32  def 12 xp 574  gold 270  }
        sable_spawn          {level 18 hp 301  atk 42  def 15 xp 748  gold 352  }
        gale_maw             {level 18 hp 266  atk 37  def 14 xp 660  gold 310  }
        pale_warden          {level 19 hp 280  atk 38  def 14 xp 710  gold 334  }
        bog_witch            {level 19 hp 315  atk 42  def 16 xp 800  gold 376  }
        gloom_maw            {level 19 hp 308  atk 41  def 15 xp 780  gold 367  }
        wraith_brute         {level 19 hp 263  atk 35  def 13 xp 668  gold 314  }
        rot_husk             {level 20 hp 319  atk 42  def 15 xp 825  gold 388  }
        pale_reaver          {level 20 hp 323  atk 42  def 15 xp 836  gold 393  }
        bone_warden          {level 20 hp 273  atk 36  def 13 xp 707  gold 332  }
        frost_spawn          {level 21 hp 350  atk 44  def 16 xp 923  gold 434  }
        char_hound           {level 21 hp 386  atk 49  def 18 xp 1016 gold 478  }
        coal_grub            {level 21 hp 350  atk 44  def 16 xp 922  gold 433  }
        nettle_raider        {level 22 hp 376  atk 46  def 17 xp 1008 gold 474  }
        crag_witch           {level 22 hp 341  atk 42  def 15 xp 912  gold 429  }
        coal_crawler         {level 22 hp 356  atk 43  def 16 xp 952  gold 447  }
        ash_stalker          {level 23 hp 390  atk 46  def 17 xp 1060 gold 498  }
        storm_fiend          {level 23 hp 395  atk 47  def 17 xp 1075 gold 505  }
        moss_golem           {level 23 hp 343  atk 41  def 15 xp 934  gold 439  }
        rime_stinger         {level 23 hp 354  atk 42  def 15 xp 963  gold 453  }
        gnarl_priestess      {level 24 hp 443  atk 51  def 19 xp 1221 gold 574  }
        void_stinger         {level 24 hp 478  atk 55  def 20 xp 1318 gold 619  }
        cinder_crawler       {level 24 hp 374  atk 43  def 16 xp 1032 gold 485  }
        void_brute           {level 24 hp 394  atk 45  def 17 xp 1087 gold 511  }
        silt_fiend           {level 25 hp 478  atk 53  def 20 xp 1336 gold 628  }
        bog_golem            {level 25 hp 508  atk 57  def 21 xp 1420 gold 667  }
        shard_serpent        {level 25 hp 422  atk 47  def 17 xp 1180 gold 555  }
        cinder_wisp          {level 26 hp 553  atk 60  def 22 xp 1564 gold 735  }
        husk_specter         {level 26 hp 513  atk 56  def 20 xp 1451 gold 682  }
        sable_hound          {level 26 hp 421  atk 46  def 17 xp 1193 gold 561  }
        storm_reaver         {level 26 hp 531  atk 58  def 21 xp 1504 gold 707  }
        shard_brute          {level 27 hp 444  atk 47  def 17 xp 1271 gold 597  }
        grim_golem           {level 27 hp 493  atk 52  def 19 xp 1410 gold 663  }
        hollow_fang          {level 27 hp 558  atk 59  def 22 xp 1597 gold 751  }
        gale_priestess       {level 28 hp 598  atk 61  def 23 xp 1731 gold 814  }
        rust_warden          {level 28 hp 586  atk 60  def 22 xp 1695 gold 797  }
        nettle_priestess     {level 28 hp 575  atk 59  def 22 xp 1664 gold 782  }
        hollow_claw          {level 29 hp 645  atk 65  def 24 xp 1886 gold 886  }
        thorn_fiend          {level 29 hp 636  atk 64  def 23 xp 1858 gold 873  }
        moss_stinger         {level 29 hp 636  atk 64  def 23 xp 1860 gold 874  }
        thorn_stalker        {level 29 hp 608  atk 61  def 22 xp 1778 gold 836  }
        wither_bat           {level 30 hp 536  atk 52  def 19 xp 1581 gold 743  }
        moss_wisp            {level 30 hp 617  atk 60  def 22 xp 1820 gold 855  }
        silt_stalker         {level 30 hp 544  atk 53  def 19 xp 1606 gold 755  }
        frost_grub           {level 30 hp 700  atk 68  def 25 xp 2067 gold 971  }
        hollow_imp           {level 31 hp 638  atk 61  def 22 xp 1899 gold 893  }
        shard_imp            {level 31 hp 745  atk 71  def 26 xp 2218 gold 1042 }
        vex_golem            {level 31 hp 665  atk 63  def 23 xp 1982 gold 932  }
        shard_stalker        {level 32 hp 691  atk 64  def 24 xp 2075 gold 975  }
        ember_fang           {level 32 hp 673  atk 62  def 23 xp 2020 gold 949  }
        gnarl_lurker         {level 32 hp 721  atk 67  def 25 xp 2164 gold 1017 }
        grave_stinger        {level 33 hp 761  atk 69  def 25 xp 2303 gold 1082 }
        char_shade           {level 33 hp 680  atk 62  def 23 xp 2059 gold 968  }
        ember_maw            {level 33 hp 760  atk 69  def 25 xp 2302 gold 1082 }
        frost_imp            {level 33 hp 740  atk 67  def 25 xp 2238 gold 1052 }
        fang_stinger         {level 34 hp 697  atk 62  def 23 xp 2125 gold 999  }
        crag_stomper         {level 34 hp 750  atk 66  def 24 xp 2286 gold 1074 }
        gale_raider          {level 34 hp 668  atk 59  def 22 xp 2037 gold 957  }
        bramble_serpent      {level 35 hp 911  atk 79  def 29 xp 2799 gold 1316 }
        fang_howler          {level 35 hp 876  atk 76  def 28 xp 2692 gold 1265 }
        rust_reaver          {level 35 hp 741  atk 64  def 24 xp 2276 gold 1070 }
        gnarl_bat            {level 35 hp 867  atk 75  def 28 xp 2664 gold 1252 }
        blight_fiend         {level 36 hp 898  atk 76  def 28 xp 2778 gold 1306 }
        wraith_claw          {level 36 hp 778  atk 66  def 24 xp 2407 gold 1131 }
        hollow_knight        {level 36 hp 824  atk 70  def 26 xp 2548 gold 1198 }
        bone_stomper         {level 36 hp 729  atk 62  def 23 xp 2255 gold 1060 }
        bramble_brute        {level 37 hp 964  atk 80  def 29 xp 3002 gold 1411 }
        void_imp             {level 37 hp 836  atk 69  def 25 xp 2602 gold 1223 }
        gnarl_serpent        {level 37 hp 943  atk 78  def 29 xp 2934 gold 1379 }
        void_stomper         {level 38 hp 1037 atk 84  def 31 xp 3249 gold 1527 }
        husk_crawler         {level 38 hp 997  atk 81  def 30 xp 3122 gold 1467 }
        bone_weaver          {level 38 hp 962  atk 78  def 29 xp 3013 gold 1416 }
        husk_spawn           {level 38 hp 986  atk 80  def 29 xp 3089 gold 1452 }
        silt_lurker          {level 39 hp 1085 atk 86  def 32 xp 3417 gold 1606 }
        cinder_brute         {level 39 hp 892  atk 71  def 26 xp 2811 gold 1321 }
        murk_spawn           {level 39 hp 946  atk 75  def 28 xp 2979 gold 1400 }
        storm_stomper        {level 39 hp 946  atk 75  def 28 xp 2980 gold 1401 }
        rot_shade            {level 40 hp 869  atk 68  def 25 xp 2752 gold 1293 }
        vex_weaver           {level 40 hp 865  atk 67  def 25 xp 2738 gold 1287 }
        fang_knight          {level 40 hp 982  atk 76  def 28 xp 3109 gold 1461 }
        storm_husk           {level 40 hp 1086 atk 85  def 31 xp 3441 gold 1617 }
        wraith_howler        {level 41 hp 988  atk 75  def 28 xp 3147 gold 1479 }
        rust_claw            {level 41 hp 1008 atk 77  def 28 xp 3211 gold 1509 }
        gale_serpent         {level 41 hp 1050 atk 80  def 29 xp 3344 gold 1572 }
        char_grub            {level 42 hp 1128 atk 84  def 31 xp 3611 gold 1697 }
        bramble_warden       {level 42 hp 958  atk 72  def 26 xp 3065 gold 1441 }
        bramble_lurker       {level 42 hp 1053 atk 79  def 29 xp 3370 gold 1584 }
        nettle_crawler       {level 43 hp 1270 atk 93  def 34 xp 4086 gold 1920 }
        moss_howler          {level 43 hp 1207 atk 89  def 33 xp 3880 gold 1824 }
        rust_howler          {level 43 hp 1050 atk 77  def 28 xp 3378 gold 1588 }
        gnarl_brute          {level 43 hp 1064 atk 78  def 29 xp 3422 gold 1608 }
        bramble_shade        {level 44 hp 1115 atk 80  def 29 xp 3603 gold 1693 }
        gale_imp             {level 44 hp 1242 atk 89  def 33 xp 4012 gold 1886 }
        gale_stinger         {level 44 hp 1062 atk 76  def 28 xp 3430 gold 1612 }
        blight_raider        {level 45 hp 1406 atk 99  def 36 xp 4563 gold 2145 }
        ember_spawn          {level 45 hp 1287 atk 91  def 33 xp 4177 gold 1963 }
        hollow_shade         {level 45 hp 1355 atk 96  def 35 xp 4397 gold 2067 }
        fen_priestess        {level 45 hp 1434 atk 101 def 37 xp 4655 gold 2188 }
        storm_maw            {level 46 hp 1366 atk 95  def 35 xp 4453 gold 2093 }
        grave_wisp           {level 46 hp 1241 atk 86  def 32 xp 4045 gold 1901 }
        wraith_hound         {level 46 hp 1277 atk 89  def 33 xp 4162 gold 1956 }
        marrow_maw           {level 46 hp 1176 atk 82  def 30 xp 3834 gold 1802 }
        dusk_stomper         {level 47 hp 1328 atk 91  def 33 xp 4347 gold 2043 }
        wither_lurker        {level 47 hp 1497 atk 102 def 37 xp 4901 gold 2303 }
        wither_golem         {level 47 hp 1335 atk 91  def 33 xp 4368 gold 2053 }
        blight_imp           {level 47 hp 1423 atk 97  def 36 xp 4657 gold 2189 }
        wraith_bat           {level 48 hp 1333 atk 89  def 33 xp 4380 gold 2059 }
        murk_fang            {level 48 hp 1533 atk 103 def 38 xp 5036 gold 2367 }
        sear_shade           {level 48 hp 1567 atk 105 def 39 xp 5150 gold 2420 }
        bone_fiend           {level 49 hp 1279 atk 84  def 31 xp 4218 gold 1982 }
        wraith_specter       {level 49 hp 1574 atk 104 def 38 xp 5190 gold 2439 }
        wraith_stomper       {level 49 hp 1589 atk 105 def 38 xp 5240 gold 2463 }
        thorn_claw           {level 50 hp 1602 atk 104 def 38 xp 5304 gold 2493 }
        rot_fang             {level 50 hp 1503 atk 97  def 36 xp 4975 gold 2338 }
        moss_maw             {level 50 hp 1741 atk 113 def 41 xp 5762 gold 2708 }
        silt_fang            {level 50 hp 1607 atk 104 def 38 xp 5320 gold 2500 }
    }

    foreach {__z2 __extra2} {
        south_road           {rust_husk bramble_wisp}
        cave_entrance        {cinder_husk void_fiend bramble_specter}
        north_road           {bramble_grub murk_howler rime_grub thorn_knight}
        east_road            {nettle_howler gale_shade marrow_fiend hollow_spawn thorn_bat}
        west_road            {sear_crawler storm_hound}
        darkwood             {moss_fiend thorn_raider grave_weaver}
        fen                  {sear_wisp rot_claw silt_hound}
        stonevale_quarry     {gale_stomper ash_fiend marrow_crawler sear_spawn bramble_drifter}
        golden_plains        {grim_priestess fen_raider bramble_fang2}
        rocky_foothills      {crag_fiend storm_crawler marrow_wisp}
        bandit_camp          {grave_witch grave_imp rime_golem fang_claw thorn_spawn}
        quarry_depths        {gale_specter coal_reaver void_warden}
        darkwood_deep        {sear_lurker bramble_husk husk_golem coal_howler rot_howler}
        mountain_pass        {storm_knight ash_drifter}
        black_marsh          {murk_witch}
        crypt                {storm_brute hollow_howler void_hound gloom_maw pale_reaver bone_warden}
        spider_den           {blight_weaver nettle_fiend coal_bat pale_warden bog_witch}
        haunted_grove        {shard_maw}
        frost_peak           {hollow_reaver husk_brute rot_husk}
        old_fort             {sable_spawn gale_maw wraith_brute}
        sunken_ruins         {frost_spawn storm_fiend moss_golem}
        emerald_sanctum      {char_hound coal_grub nettle_raider ash_stalker rime_stinger void_brute}
        dragon_lair          {crag_witch coal_crawler silt_fiend}
        shadow_temple        {gnarl_priestess void_stinger cinder_crawler bog_golem shard_serpent}
        fairy_glade          {cinder_wisp sable_hound grim_golem nettle_priestess moss_stinger}
        sunless_hollow       {husk_specter storm_reaver moss_wisp}
        faerie_ring          {shard_brute rust_warden wither_bat silt_stalker frost_grub}
        goblin_warren        {hollow_fang gale_priestess hollow_claw thorn_fiend thorn_stalker}
        blightmoor_asylum    {hollow_imp vex_golem ember_fang grave_stinger}
        ashen_ruins          {shard_imp gnarl_lurker}
        abyssal_rift         {shard_stalker fang_stinger gale_raider marrow_maw dusk_stomper sear_shade rot_fang moss_maw}
        thundering_falls     {char_shade crag_stomper bramble_serpent fang_howler}
        frostfire_labyrinth  {ember_maw frost_imp rust_reaver gnarl_bat}
        titanfall_altar      {blight_fiend void_imp void_stomper fang_knight grave_wisp wither_golem wraith_bat bone_fiend wraith_specter}
        voidspire            {wraith_claw silt_lurker}
        godslayer_bastion    {hollow_knight bone_stomper husk_spawn cinder_brute storm_stomper wraith_hound blight_imp murk_fang thorn_claw silt_fang}
        sundered_wastes      {bramble_brute gnarl_serpent rot_shade storm_husk}
        obsidian_forge       {husk_crawler bone_weaver murk_spawn vex_weaver}
        mill_bridge          {wraith_howler rust_claw bramble_warden bramble_lurker nettle_crawler gnarl_brute blight_raider}
        crystal_caverns      {gale_serpent ember_spawn}
        worldscar            {char_grub moss_howler rust_howler gale_imp gale_stinger fen_priestess storm_maw wither_lurker wraith_stomper}
        old_mill             {bramble_shade}
        riverside            {hollow_shade}
    } {
        if {![info exists zones($__z2)]} { continue }
        set __zd2 $zones($__z2)
        set __ml2 [dict get $__zd2 monsters]
        foreach __m2 $__extra2 {
            if {[lsearch -exact $__ml2 $__m2] < 0} { lappend __ml2 $__m2 }
        }
        dict set __zd2 monsters $__ml2
        set zones($__z2) $__zd2
    }
    unset -nocomplain __z2 __extra2 __zd2 __ml2 __m2
    # ---- Magic gear for every level band ---------------------------
    # Magic (the stat that scales every caster ability and the boss
    # spell path) came from exactly seven items in the whole game, all
    # of them mid-to-late gear, so a caster below roughly level 25 had
    # no way to raise it at all. This is a full four-slot magic kit at
    # every one of the ten tiers -- i.e. a magic option available at
    # every level from 1 to 50, buyable in town (they are added to
    # shopstock) rather than gated behind a dungeon.
    array set items {

        apprentice_wand          {type weapon  slot weapon  bonus 15  magic 2  price 1705  }
        apprentice_robe          {type armor   slot armor   bonus 13  magic 1  price 1375  }
        apprentice_charm         {type trinket slot trinket bonus 8   magic 2  price 1040  }
        apprentice_cowl          {type hat     slot hat     bonus 8   magic 1  price 900   }

        adept_wand               {type weapon  slot weapon  bonus 25  magic 3  price 2795  }
        adept_robe               {type armor   slot armor   bonus 22  magic 2  price 2370  }
        adept_charm              {type trinket slot trinket bonus 13  magic 3  price 1655  }
        adept_cowl               {type hat     slot hat     bonus 13  magic 2  price 1515  }

        journeyman_wand          {type weapon  slot weapon  bonus 35  magic 4  price 3885  }
        journeyman_robe          {type armor   slot armor   bonus 31  magic 3  price 3365  }
        journeyman_charm         {type trinket slot trinket bonus 18  magic 4  price 2270  }
        journeyman_cowl          {type hat     slot hat     bonus 18  magic 3  price 2130  }

        scholar_wand             {type weapon  slot weapon  bonus 45  magic 5  price 4975  }
        scholar_robe             {type armor   slot armor   bonus 40  magic 4  price 4360  }
        scholar_charm            {type trinket slot trinket bonus 23  magic 5  price 2885  }
        scholar_cowl             {type hat     slot hat     bonus 23  magic 4  price 2745  }

        magister_wand            {type weapon  slot weapon  bonus 55  magic 6  price 6065  }
        magister_robe            {type armor   slot armor   bonus 49  magic 5  price 5355  }
        magister_charm           {type trinket slot trinket bonus 28  magic 6  price 3500  }
        magister_cowl            {type hat     slot hat     bonus 28  magic 5  price 3360  }

        archon_wand              {type weapon  slot weapon  bonus 65  magic 7  price 7155  }
        archon_robe              {type armor   slot armor   bonus 58  magic 6  price 6350  }
        archon_charm             {type trinket slot trinket bonus 33  magic 7  price 4115  }
        archon_cowl              {type hat     slot hat     bonus 33  magic 6  price 3975  }

        sorcerer_wand            {type weapon  slot weapon  bonus 75  magic 8  price 8245  }
        sorcerer_robe            {type armor   slot armor   bonus 67  magic 7  price 7345  }
        sorcerer_charm           {type trinket slot trinket bonus 38  magic 8  price 4730  }
        sorcerer_cowl            {type hat     slot hat     bonus 38  magic 7  price 4590  }

        warden_wand              {type weapon  slot weapon  bonus 85  magic 9  price 9335  }
        warden_robe              {type armor   slot armor   bonus 76  magic 8  price 8340  }
        warden_charm             {type trinket slot trinket bonus 43  magic 9  price 5345  }
        warden_cowl              {type hat     slot hat     bonus 43  magic 8  price 5205  }

        celestial_wand           {type weapon  slot weapon  bonus 95  magic 10 price 10425 }
        celestial_robe           {type armor   slot armor   bonus 85  magic 9  price 9335  }
        celestial_charm          {type trinket slot trinket bonus 48  magic 10 price 5960  }
        celestial_cowl           {type hat     slot hat     bonus 48  magic 9  price 5820  }

        transcendent_wand        {type weapon  slot weapon  bonus 105 magic 11 price 11515 }
        transcendent_robe        {type armor   slot armor   bonus 94  magic 10 price 10330 }
        transcendent_charm       {type trinket slot trinket bonus 53  magic 11 price 6575  }
        transcendent_cowl        {type hat     slot hat     bonus 53  magic 10 price 6435  }
    }

    # ---- Dungeon gear sets: four matched pieces per dungeon --------
    # One complete set per dungeon (14 sets, 4 pieces each: weapon,
    # armor, trinket, hat). Pieces drop from that dungeon's TRASH as
    # well as its boss (see orpg::set_drop_roll), at rates meant to
    # be farmable rather than lucky: a few clears gets you pieces, a
    # full four-piece set takes real farming of that one dungeon.
    # Wearing 2 or 4 pieces of the same set adds the bonuses defined
    # in gearsets below, on top of the items' own stats.
    # NOTE: no comments INSIDE the braces below. A braced array-set body is a
    # plain word list, so a "#" line in it is data: two comment blocks here
    # (one about Godsbane, one about the party heal kits) were read as item
    # names and values. The first had an odd number of words, which shifted
    # every pair after it by one -- all 72 pieces of 18 dungeon gear sets
    # (godsbane_* through eternity_*) existed only as garbage keys, so a
    # dropped piece could never be equipped.
    #   Godsbane (the Godslayer Bastion set) is the true endgame set, tuned a
    #   notch above Eternity's Claim on every stat.
    #   Party heal kits: one use heals every party member in the same zone;
    #   amounts follow the priest heal-spell tiers (renew/guardian_spirit/
    #   resurrection_light).
    array set items {

        warren_blade           {type weapon  slot weapon  bonus 15  price 1350  }
        warren_mail            {type armor   slot armor   bonus 14  price 1260  }
        warren_sigil           {type trinket slot trinket bonus 8   price 720   }
        warren_crown           {type hat     slot hat     bonus 7   price 630   }

        hollow_blade           {type weapon  slot weapon  bonus 25  magic 1  price 2250  }
        hollow_mail            {type armor   slot armor   bonus 23  magic 1  price 2070  }
        hollow_sigil           {type trinket slot trinket bonus 12  magic 1  price 1080  }
        hollow_crown           {type hat     slot hat     bonus 11  magic 1  price 990   }

        ashen_blade            {type weapon  slot weapon  bonus 34  magic 1  price 3060  }
        ashen_mail             {type armor   slot armor   bonus 32  magic 1  price 2880  }
        ashen_sigil            {type trinket slot trinket bonus 16  magic 1  price 1440  }
        ashen_crown            {type hat     slot hat     bonus 15  magic 1  price 1350  }

        tempest_blade          {type weapon  slot weapon  bonus 44  magic 2  price 3960  }
        tempest_mail           {type armor   slot armor   bonus 41  magic 2  price 3690  }
        tempest_sigil          {type trinket slot trinket bonus 20  magic 2  price 1800  }
        tempest_crown          {type hat     slot hat     bonus 19  magic 2  price 1710  }

        gravebound_blade       {type weapon  slot weapon  bonus 51  magic 3  price 4590  }
        gravebound_mail        {type armor   slot armor   bonus 48  magic 2  price 4320  }
        gravebound_sigil       {type trinket slot trinket bonus 23  magic 2  price 2070  }
        gravebound_crown       {type hat     slot hat     bonus 22  magic 2  price 1980  }

        broodweave_blade       {type weapon  slot weapon  bonus 55  magic 3  price 4950  }
        broodweave_mail        {type armor   slot armor   bonus 51  magic 2  price 4590  }
        broodweave_sigil       {type trinket slot trinket bonus 24  magic 2  price 2160  }
        broodweave_crown       {type hat     slot hat     bonus 23  magic 2  price 2070  }

        infernal_blade         {type weapon  slot weapon  bonus 63  magic 3  price 5670  }
        infernal_mail          {type armor   slot armor   bonus 59  magic 3  price 5310  }
        infernal_sigil         {type trinket slot trinket bonus 28  magic 3  price 2520  }
        infernal_crown         {type hat     slot hat     bonus 27  magic 3  price 2430  }

        frostfire_blade        {type weapon  slot weapon  bonus 64  magic 3  price 5760  }
        frostfire_mail         {type armor   slot armor   bonus 60  magic 3  price 5400  }
        frostfire_sigil        {type trinket slot trinket bonus 28  magic 3  price 2520  }
        frostfire_crown        {type hat     slot hat     bonus 27  magic 3  price 2430  }

        blightward_blade       {type weapon  slot weapon  bonus 68  magic 4  price 6120  }
        blightward_mail        {type armor   slot armor   bonus 64  magic 3  price 5760  }
        blightward_sigil       {type trinket slot trinket bonus 30  magic 3  price 2700  }
        blightward_crown       {type hat     slot hat     bonus 29  magic 3  price 2610  }

        emerald_blade          {type weapon  slot weapon  bonus 74  magic 4  price 6660  }
        emerald_mail           {type armor   slot armor   bonus 69  magic 3  price 6210  }
        emerald_sigil          {type trinket slot trinket bonus 32  magic 4  price 2880  }
        emerald_crown          {type hat     slot hat     bonus 31  magic 3  price 2790  }

        abyssborn_blade        {type weapon  slot weapon  bonus 91  magic 5  price 8190  }
        abyssborn_mail         {type armor   slot armor   bonus 86  magic 4  price 7740  }
        abyssborn_sigil        {type trinket slot trinket bonus 40  magic 5  price 3600  }
        abyssborn_crown        {type hat     slot hat     bonus 39  magic 4  price 3510  }

        titanfall_blade        {type weapon  slot weapon  bonus 104 magic 6  price 9360  }
        titanfall_mail         {type armor   slot armor   bonus 98  magic 5  price 8820  }
        titanfall_sigil        {type trinket slot trinket bonus 45  magic 5  price 4050  }
        titanfall_crown        {type hat     slot hat     bonus 44  magic 5  price 3960  }

        voidspire_blade        {type weapon  slot weapon  bonus 110 magic 6  price 9900  }
        voidspire_mail         {type armor   slot armor   bonus 104 magic 5  price 9360  }
        voidspire_sigil        {type trinket slot trinket bonus 48  magic 6  price 4320  }
        voidspire_crown        {type hat     slot hat     bonus 47  magic 5  price 4230  }

        godsbane_blade         {type weapon  slot weapon  bonus 130 magic 9  price 12500 }
        godsbane_mail          {type armor   slot armor   bonus 122 magic 9  price 11800 }
        godsbane_sigil         {type trinket slot trinket bonus 57  magic 9  price 5600  }
        godsbane_crown         {type hat     slot hat     bonus 54  magic 9  price 5400  }

        rustwater_blade           {type weapon  slot weapon  bonus 14  magic 1  price 1260  }
        rustwater_mail            {type armor   slot armor   bonus 13  magic 1  price 1170  }
        rustwater_sigil           {type trinket slot trinket bonus 6   magic 1  price 600  }
        rustwater_crown           {type hat     slot hat     bonus 5   magic 1  price 500  }

        briar_blade           {type weapon  slot weapon  bonus 18  magic 1  price 1620  }
        briar_mail            {type armor   slot armor   bonus 16  magic 1  price 1440  }
        briar_sigil           {type trinket slot trinket bonus 7   magic 1  price 700  }
        briar_crown           {type hat     slot hat     bonus 7   magic 1  price 700  }

        mossreach_blade           {type weapon  slot weapon  bonus 24  magic 1  price 2160  }
        mossreach_mail            {type armor   slot armor   bonus 22  magic 1  price 1980  }
        mossreach_sigil           {type trinket slot trinket bonus 10  magic 1  price 1000  }
        mossreach_crown           {type hat     slot hat     bonus 10  magic 1  price 1000  }

        drowned_blade           {type weapon  slot weapon  bonus 28  magic 2  price 2520  }
        drowned_mail            {type armor   slot armor   bonus 26  magic 2  price 2340  }
        drowned_sigil           {type trinket slot trinket bonus 12  magic 2  price 1200  }
        drowned_crown           {type hat     slot hat     bonus 11  magic 2  price 1100  }

        cinderfall_blade           {type weapon  slot weapon  bonus 34  magic 2  price 3060  }
        cinderfall_mail            {type armor   slot armor   bonus 31  magic 2  price 2790  }
        cinderfall_sigil           {type trinket slot trinket bonus 14  magic 2  price 1400  }
        cinderfall_crown           {type hat     slot hat     bonus 14  magic 2  price 1400  }

        blackspire_blade           {type weapon  slot weapon  bonus 38  magic 2  price 3420  }
        blackspire_mail            {type armor   slot armor   bonus 35  magic 2  price 3150  }
        blackspire_sigil           {type trinket slot trinket bonus 16  magic 2  price 1600  }
        blackspire_crown           {type hat     slot hat     bonus 15  magic 2  price 1500  }

        stormwatch_blade           {type weapon  slot weapon  bonus 42  magic 3  price 3780  }
        stormwatch_mail            {type armor   slot armor   bonus 39  magic 3  price 3510  }
        stormwatch_sigil           {type trinket slot trinket bonus 18  magic 3  price 1800  }
        stormwatch_crown           {type hat     slot hat     bonus 17  magic 3  price 1700  }

        gale_blade           {type weapon  slot weapon  bonus 46  magic 3  price 4140  }
        gale_mail            {type armor   slot armor   bonus 43  magic 3  price 3870  }
        gale_sigil           {type trinket slot trinket bonus 20  magic 3  price 2000  }
        gale_crown           {type hat     slot hat     bonus 19  magic 3  price 1900  }

        bonewrack_blade           {type weapon  slot weapon  bonus 50  magic 3  price 4500  }
        bonewrack_mail            {type armor   slot armor   bonus 47  magic 3  price 4230  }
        bonewrack_sigil           {type trinket slot trinket bonus 22  magic 3  price 2200  }
        bonewrack_crown           {type hat     slot hat     bonus 21  magic 3  price 2100  }

        ashen_mausoleum_blade           {type weapon  slot weapon  bonus 54  magic 3  price 4860  }
        ashen_mausoleum_mail            {type armor   slot armor   bonus 50  magic 3  price 4500  }
        ashen_mausoleum_sigil           {type trinket slot trinket bonus 23  magic 3  price 2300  }
        ashen_mausoleum_crown           {type hat     slot hat     bonus 22  magic 3  price 2200  }

        warcamp_blade           {type weapon  slot weapon  bonus 56  magic 4  price 5040  }
        warcamp_mail            {type armor   slot armor   bonus 52  magic 4  price 4680  }
        warcamp_sigil           {type trinket slot trinket bonus 24  magic 4  price 2400  }
        warcamp_crown           {type hat     slot hat     bonus 23  magic 4  price 2300  }

        shrieking_blade           {type weapon  slot weapon  bonus 64  magic 4  price 5760  }
        shrieking_mail            {type armor   slot armor   bonus 60  magic 4  price 5400  }
        shrieking_sigil           {type trinket slot trinket bonus 28  magic 4  price 2800  }
        shrieking_crown           {type hat     slot hat     bonus 26  magic 4  price 2600  }

        dragonhold_blade           {type weapon  slot weapon  bonus 76  magic 5  price 6840  }
        dragonhold_mail            {type armor   slot armor   bonus 71  magic 5  price 6390  }
        dragonhold_sigil           {type trinket slot trinket bonus 33  magic 5  price 3300  }
        dragonhold_crown           {type hat     slot hat     bonus 31  magic 5  price 3100  }

        jade_blade           {type weapon  slot weapon  bonus 80  magic 5  price 7200  }
        jade_mail            {type armor   slot armor   bonus 75  magic 5  price 6750  }
        jade_sigil           {type trinket slot trinket bonus 35  magic 5  price 3500  }
        jade_crown           {type hat     slot hat     bonus 33  magic 5  price 3300  }

        chaosmaw_blade           {type weapon  slot weapon  bonus 94  magic 6  price 8460  }
        chaosmaw_mail            {type armor   slot armor   bonus 88  magic 6  price 7920  }
        chaosmaw_sigil           {type trinket slot trinket bonus 41  magic 6  price 4100  }
        chaosmaw_crown           {type hat     slot hat     bonus 39  magic 6  price 3900  }

        worldender_scar_blade           {type weapon  slot weapon  bonus 98  magic 7  price 8820  }
        worldender_scar_mail            {type armor   slot armor   bonus 92  magic 7  price 8280  }
        worldender_scar_sigil           {type trinket slot trinket bonus 43  magic 7  price 4300  }
        worldender_scar_crown           {type hat     slot hat     bonus 41  magic 7  price 4100  }

        eternity_blade           {type weapon  slot weapon  bonus 114 magic 8  price 10260  }
        eternity_mail            {type armor   slot armor   bonus 107 magic 8  price 9630  }
        eternity_sigil           {type trinket slot trinket bonus 50  magic 8  price 5000  }
        eternity_crown           {type hat     slot hat     bonus 47  magic 8  price 4700  }

        party_healkit           {type kit effect healparty amount 60  price 90   }
        greater_party_healkit   {type kit effect healparty amount 130 price 220  }
        supreme_party_healkit   {type kit effect healparty amount 195 price 420  }
    }

    # Set definitions: which pieces belong together and what wearing
    # 2 or 4 of them is worth. Keyed by set id; dungeon is the zone
    # whose trash and boss drop it.
    array set gearsets {
        warren       {dungeon goblin_warren        name "Warren Raider" pieces {warren_blade warren_mail warren_sigil warren_crown}
                     bonus2 {atk 4 def 2} bonus4 {atk 9 def 6 hp 35 mp 20 magic 1 crit 1}}
        hollow       {dungeon sunless_hollow       name "Hollow Stalker" pieces {hollow_blade hollow_mail hollow_sigil hollow_crown}
                     bonus2 {atk 5 def 3} bonus4 {atk 11 def 7 hp 50 mp 30 magic 1 crit 1}}
        ashen        {dungeon ashen_ruins          name "Ashen Legion" pieces {ashen_blade ashen_mail ashen_sigil ashen_crown}
                     bonus2 {atk 6 def 4} bonus4 {atk 13 def 8 hp 65 mp 40 magic 2 crit 1}}
        tempest      {dungeon thundering_falls     name "Tempest Driver" pieces {tempest_blade tempest_mail tempest_sigil tempest_crown}
                     bonus2 {atk 7 def 4} bonus4 {atk 14 def 10 hp 80 mp 50 magic 2 crit 2}}
        gravebound   {dungeon crypt                name "Gravebound" pieces {gravebound_blade gravebound_mail gravebound_sigil gravebound_crown}
                     bonus2 {atk 7 def 5} bonus4 {atk 16 def 11 hp 92 mp 58 magic 3 crit 2}}
        broodweave   {dungeon spider_den           name "Broodweave" pieces {broodweave_blade broodweave_mail broodweave_sigil broodweave_crown}
                     bonus2 {atk 8 def 5} bonus4 {atk 16 def 11 hp 98 mp 62 magic 3 crit 2}}
        infernal     {dungeon infernal_keep        name "Infernal Pact" pieces {infernal_blade infernal_mail infernal_sigil infernal_crown}
                     bonus2 {atk 9 def 6} bonus4 {atk 18 def 12 hp 110 mp 70 magic 3 crit 2}}
        frostfire    {dungeon frostfire_labyrinth  name "Frostfire" pieces {frostfire_blade frostfire_mail frostfire_sigil frostfire_crown}
                     bonus2 {atk 9 def 6} bonus4 {atk 18 def 12 hp 113 mp 72 magic 3 crit 2}}
        blightward   {dungeon blightmoor_asylum    name "Blightward" pieces {blightward_blade blightward_mail blightward_sigil blightward_crown}
                     bonus2 {atk 9 def 6} bonus4 {atk 19 def 13 hp 119 mp 76 magic 3 crit 2}}
        emerald      {dungeon emerald_sanctum      name "Emerald Drake" pieces {emerald_blade emerald_mail emerald_sigil emerald_crown}
                     bonus2 {atk 10 def 7} bonus4 {atk 20 def 14 hp 128 mp 82 magic 4 crit 2}}
        abyssborn    {dungeon abyssal_rift         name "Abyssborn" pieces {abyssborn_blade abyssborn_mail abyssborn_sigil abyssborn_crown}
                     bonus2 {atk 12 def 8} bonus4 {atk 23 def 16 hp 155 mp 100 magic 4 crit 3}}
        titanfall    {dungeon titanfall_altar      name "Titanfall" pieces {titanfall_blade titanfall_mail titanfall_sigil titanfall_crown}
                     bonus2 {atk 13 def 9} bonus4 {atk 25 def 18 hp 176 mp 114 magic 5 crit 3}}
        voidspire    {dungeon voidspire            name "Voidspire" pieces {voidspire_blade voidspire_mail voidspire_sigil voidspire_crown}
                     bonus2 {atk 14 def 9} bonus4 {atk 26 def 18 hp 185 mp 120 magic 5 crit 3}}
        godsbane     {dungeon godslayer_bastion    name "Godsbane" pieces {godsbane_blade godsbane_mail godsbane_sigil godsbane_crown}
                     bonus2 {atk 20 def 14} bonus4 {atk 40 def 28 hp 430 mp 270 magic 9 crit 5}}
        rustwater    {dungeon rustwater_sewers      name "Rustwater Gutter" pieces {rustwater_blade rustwater_mail rustwater_sigil rustwater_crown}
                     bonus2 {atk 3 def 2} bonus4 {atk 6 def 4 hp 49 mp 30 magic 1 crit 1}}
        briar        {dungeon briar_hollow          name "Briarbound" pieces {briar_blade briar_mail briar_sigil briar_crown}
                     bonus2 {atk 3 def 2} bonus4 {atk 6 def 4 hp 63 mp 39 magic 1 crit 1}}
        mossreach    {dungeon mossreach_grotto      name "Mossreach Diver" pieces {mossreach_blade mossreach_mail mossreach_sigil mossreach_crown}
                     bonus2 {atk 3 def 2} bonus4 {atk 6 def 4 hp 84 mp 52 magic 1 crit 1}}
        drowned      {dungeon drowned_cistern       name "Drowned Court" pieces {drowned_blade drowned_mail drowned_sigil drowned_crown}
                     bonus2 {atk 4 def 3} bonus4 {atk 8 def 6 hp 98 mp 61 magic 2 crit 1}}
        cinderfall   {dungeon cinderfall_gorge      name "Cinderfall Marauder" pieces {cinderfall_blade cinderfall_mail cinderfall_sigil cinderfall_crown}
                     bonus2 {atk 5 def 3} bonus4 {atk 10 def 6 hp 119 mp 74 magic 2 crit 1}}
        blackspire   {dungeon blackspire_ruins      name "Blackspire Vanguard" pieces {blackspire_blade blackspire_mail blackspire_sigil blackspire_crown}
                     bonus2 {atk 6 def 4} bonus4 {atk 12 def 8 hp 133 mp 83 magic 2 crit 1}}
        stormwatch   {dungeon stormwatch_keep       name "Stormwatch Legion" pieces {stormwatch_blade stormwatch_mail stormwatch_sigil stormwatch_crown}
                     bonus2 {atk 6 def 4} bonus4 {atk 12 def 8 hp 147 mp 92 magic 3 crit 1}}
        gale         {dungeon gale_temple           name "Gale Prophet's Regalia" pieces {gale_blade gale_mail gale_sigil gale_crown}
                     bonus2 {atk 7 def 5} bonus4 {atk 14 def 10 hp 161 mp 101 magic 3 crit 1}}
        bonewrack    {dungeon bonewrack_catacombs   name "Bonewrack Legion" pieces {bonewrack_blade bonewrack_mail bonewrack_sigil bonewrack_crown}
                     bonus2 {atk 8 def 5} bonus4 {atk 16 def 10 hp 175 mp 110 magic 3 crit 2}}
        ashen_mausoleum {dungeon ashen_mausoleum       name "Ashen Mourning" pieces {ashen_mausoleum_blade ashen_mausoleum_mail ashen_mausoleum_sigil ashen_mausoleum_crown}
                     bonus2 {atk 8 def 5} bonus4 {atk 16 def 10 hp 189 mp 118 magic 3 crit 2}}
        warcamp      {dungeon obsidian_warcamp      name "Obsidian Warband" pieces {warcamp_blade warcamp_mail warcamp_sigil warcamp_crown}
                     bonus2 {atk 8 def 6} bonus4 {atk 16 def 12 hp 196 mp 123 magic 4 crit 2}}
        shrieking    {dungeon shrieking_fen         name "Shrieking Coven" pieces {shrieking_blade shrieking_mail shrieking_sigil shrieking_crown}
                     bonus2 {atk 10 def 7} bonus4 {atk 20 def 14 hp 224 mp 140 magic 4 crit 2}}
        dragonhold   {dungeon sunken_dragonhold     name "Dragonhold Wyrmguard" pieces {dragonhold_blade dragonhold_mail dragonhold_sigil dragonhold_crown}
                     bonus2 {atk 12 def 8} bonus4 {atk 24 def 16 hp 266 mp 167 magic 5 crit 3}}
        jade         {dungeon jade_bastion          name "Jade Emperor's Vestments" pieces {jade_blade jade_mail jade_sigil jade_crown}
                     bonus2 {atk 12 def 8} bonus4 {atk 24 def 16 hp 280 mp 176 magic 5 crit 3}}
        chaosmaw     {dungeon chaos_maw             name "Maw-Touched" pieces {chaosmaw_blade chaosmaw_mail chaosmaw_sigil chaosmaw_crown}
                     bonus2 {atk 15 def 10} bonus4 {atk 30 def 21 hp 329 mp 206 magic 6 crit 3}}
        worldender_scar {dungeon world_ender_scar      name "Scar-Walker" pieces {worldender_scar_blade worldender_scar_mail worldender_scar_sigil worldender_scar_crown}
                     bonus2 {atk 15 def 10} bonus4 {atk 30 def 21 hp 343 mp 215 magic 7 crit 4}}
        eternity     {dungeon eternity_throne       name "Eternity's Claim" pieces {eternity_blade eternity_mail eternity_sigil eternity_crown}
                     bonus2 {atk 18 def 12} bonus4 {atk 36 def 25 hp 399 mp 250 magic 8 crit 4}}
    }
}

#############################################################################
# PERSISTENCE
#############################################################################

proc orpg::save {} {
    variable players
    variable party
    variable raids
    variable savedgames
    variable toggles
    variable settings
    variable datafile

    # Write to a temporary file first so a crash during save cannot destroy the
    # last good player database.  The serialized values are produced with [list]
    # and are therefore safe Tcl data when sourced again.
    set tmp ""
    # fresh, private file every time: never write through something planted
    if {[catch {set f [::datadir::temp $datafile tmp]} err]} {
        putlog "orpg: could not open temporary save $tmp: $err"
        return 0
    }
    fconfigure $f -translation lf -encoding utf-8
    set ok 1
    if {[catch {
        # Admin world toggles (encounters/pvp/dungeons) and numeric settings
        # (e.g. encounter_rate) are written FIRST, deliberately, not last.
        # `orpg::load` restores state by [source]-ing this whole file, and
        # Tcl `source` runs top to bottom: if any later line throws (a
        # malformed raid dict, a corrupt saved-game entry, anything in the
        # far larger and more complex players/raids/savedgames data), the
        # source call aborts right there and every line after it -- which
        # used to include these -- never runs. Unlike players (whose array
        # is never reset on re-source, so it just rides out a bad reload in
        # memory), toggles ARE unconditionally reset to their defaults by
        # the "array set toggles {...}" at the top of this file on every
        # single rehash/restart, so a toggle is entirely dependent on a
        # clean, complete reload to come back. Writing these first means an
        # admin's "!openrpg toggle encounters off" survives a rehash even
        # if some unrelated player/raid entry later in the file fails to
        # source.
        foreach name [array names toggles] {
            puts $f [list set ::orpg::toggles($name) $toggles($name)]
        }
        foreach name [array names settings] {
            puts $f [list set ::orpg::settings($name) $settings($name)]
        }
        foreach nick [array names players] {
            puts $f [list set ::orpg::players($nick) $players($nick)]
        }
        foreach nick [array names party] {
            puts $f [list set ::orpg::party($nick) $party($nick)]
        }
        # Active dungeon raids are persistent world state too.  Save the exact
        # boss HP, participants, rewards and combat stats so a rehash/restart
        # resumes the fight instead of silently resetting it.
        foreach dungeon [array names raids] {
            puts $f [list set ::orpg::raids($dungeon) $raids($dungeon)]
        }
        # Suspended (idle-timed-out) raids -- the whole point of suspending
        # rather than deleting is that the fight can be picked up later, so
        # they have to outlive a restart exactly like a live one does.
        foreach dungeon [array names savedgames] {
            puts $f [list set ::orpg::savedgames($dungeon) $savedgames($dungeon)]
        }
        flush $f
    } err]} {
        set ok 0
        putlog "orpg: error writing save: $err"
    }
    catch {close $f}
    if {!$ok} {
        catch {file delete -- $tmp}
        return 0
    }
    if {[catch {::datadir::commit $tmp $datafile} err]} {
        putlog "orpg: could not replace $datafile with new save: $err"
        catch {file delete -- $tmp}
        return 0
    }
    putlog "orpg: player data saved ([array size players] characters)."
    return 1
}

# Save immediately before Eggdrop lifecycle events so current game state survives.
# evnt handlers must return 0 (they used to return putlog's result).
proc orpg::on_prerehash {type} {
    catch {orpg::save}
    putlog "orpg: pre-rehash save requested."
    return 0
}

proc orpg::on_prerestart {type} {
    catch {orpg::save}
    putlog "orpg: pre-restart save requested."
    return 0
}

proc orpg::on_die {type} {
    catch {orpg::save}
    putlog "orpg: die save requested."
    return 0
}

proc orpg::normalize_players {} {
    variable players
    variable zones
    variable mtemplates
    variable quests

    # One-time migration: save files written before nick keys were
    # case-normalized (see orpg::key) can contain two array entries for the
    # same real player -- e.g. "Alice" and "alice" -- because every command
    # before this fix stored under whatever exact case was typed. Collapse
    # any such collisions into a single entry under the normalized key
    # before anything else runs, keeping the higher-level character (the
    # more "real" one) and logging what was dropped so an admin can check it
    # by hand if needed. A save written after this fix can never collide
    # here since every write already goes through the normalized key.
    foreach nick [array names players] {
        set nkey [orpg::key $nick]
        if {$nkey eq $nick} { continue }
        if {![info exists players($nkey)]} {
            set players($nkey) $players($nick)
            unset players($nick)
            continue
        }
        set lvlA 0
        catch {set lvlA [dict get $players($nkey) level]}
        set lvlB 0
        catch {set lvlB [dict get $players($nick) level]}
        if {$lvlB > $lvlA} {
            putlog "orpg: merging duplicate case-variant characters '$nick' and '$nkey' -- keeping '$nick' (level $lvlB), dropping '$nkey' (level $lvlA)."
            set players($nkey) $players($nick)
        } else {
            putlog "orpg: merging duplicate case-variant characters '$nick' and '$nkey' -- keeping '$nkey' (level $lvlA), dropping '$nick' (level $lvlB)."
        }
        unset players($nick)
    }

    foreach nick [array names players] {
        # Characters from before dispname existed have no record of their
        # original typed casing -- fall back to the stored key as-is.
        if {![dict exists $players($nick) dispname]} {
            dict set players($nick) dispname $nick
        }
        foreach {key value} {
            upgrades {}
            quests_done 0
            dungeon ""
            dungeonboss ""
            pvpwins 0
            pvplosses 0
            deaths 0
            monster {}
            monsterhp 0
            quest {}
            zone town
            prevzone town
            dead 0
            deadhard 0
            autoheal 0
            monsterheld 0
        } {
            if {![dict exists $players($nick) $key]} { dict set players($nick) $key $value }
        }
        # Retired field: "buff" held a one-shot attack bonus back when the
        # type=buff class abilities were active casts. They are passive perks
        # now (see orpg::passive_bonus), so nothing reads or writes it -- drop
        # it from records saved under the old scheme instead of letting a dead
        # key round-trip through the save file forever. dict unset on a key
        # that isn't there is a no-op, so this is safe for every record.
        dict unset players($nick) buff
        if {![dict exists $players($nick) questprogress]} { dict set players($nick) questprogress 0 }
        if {![dict exists $players($nick) inventory]} { dict set players($nick) inventory {} }
        if {![dict exists $players($nick) upgrades] || [catch {dict size [dict get $players($nick) upgrades]}]} {
            dict set players($nick) upgrades [dict create]
        }
        # Upgrade values are persistent player data, so clamp anything corrupt
        # or manually edited to the supported +0..+cap range (see
        # orpg::gearcap -- raising the cap widens this automatically, so a
        # save written under a lower cap keeps working untouched).
        set ups [dict get $players($nick) upgrades]
        foreach gear [dict keys $ups] {
            set u [dict get $ups $gear]
            if {![string is integer -strict $u]} {
                dict set ups $gear 0
            } elseif {$u < 0} {
                dict set ups $gear 0
            } elseif {$u > [orpg::gearcap]} {
                dict set ups $gear [orpg::gearcap]
            }
        }
        dict set players($nick) upgrades $ups
        if {![dict exists $players($nick) weapon]} { dict set players($nick) weapon fists }
        if {![dict exists $players($nick) armor]} { dict set players($nick) armor rags }
        if {![dict exists $players($nick) trinket]} { dict set players($nick) trinket "" }
        if {![dict exists $players($nick) hat]} { dict set players($nick) hat "" }
        if {![dict exists $players($nick) hireling]} { dict set players($nick) hireling "" }
        # Clamp corrupted numeric progression instead of allowing negative/huge values.
        foreach key {level xp gold hp mp quests_done pvpwins pvplosses deaths} {
            if {![dict exists $players($nick) $key] || ![string is integer -strict [dict get $players($nick) $key]]} {
                dict set players($nick) $key 0
            }
            if {[dict get $players($nick) $key] < 0} { dict set players($nick) $key 0 }
        }
        if {[orpg::get $nick level] < 1} { dict set players($nick) level 1 }
        if {[orpg::get $nick level] > 1000} { dict set players($nick) level 1000 }
        # Saved state can outlive the world definition it was written against:
        # a zone, monster or quest that this version of the script no longer
        # defines would otherwise make every look/attack/quest command that
        # player types die on an "no such element in array" error, with no way
        # for them to recover in-game. Fall back to a safe value instead.
        # (init_world runs before orpg::load, so these arrays are populated.)
        if {![dict exists $players($nick) zone] || ![info exists zones([dict get $players($nick) zone])]} {
            dict set players($nick) zone town
            dict set players($nick) dungeon ""
        }
        if {![dict exists $players($nick) prevzone] || ![info exists zones([dict get $players($nick) prevzone])]} {
            dict set players($nick) prevzone town
        }
        set m [dict get $players($nick) monster]
        if {$m ne "" && ![info exists mtemplates($m)]} {
            dict set players($nick) monster {}
            dict set players($nick) monsterhp 0
        }
        set q [dict get $players($nick) quest]
        if {$q ne "" && ![info exists quests($q)]} {
            dict set players($nick) quest {}
            dict set players($nick) questprogress 0
        }
        # A hireling is a {name atk def} dict; anything malformed would crash
        # the boss-fight hireling swing, so drop it rather than carry it.
        set h [dict get $players($nick) hireling]
        if {$h ne ""} {
            set hok 1
            if {[catch {dict size $h}]} {
                set hok 0
            } else {
                foreach key {name atk def} {
                    if {![dict exists $h $key]} { set hok 0; break }
                }
            }
            if {$hok && (![string is integer -strict [dict get $h atk]] || ![string is integer -strict [dict get $h def]])} {
                set hok 0
            }
            if {!$hok} { dict set players($nick) hireling "" }
        }
    }
}

proc orpg::normalize_raids {} {
    variable raids
    variable players
    foreach dungeon [array names raids] {
        set ok 1
        if {[catch {set r $raids($dungeon)}]} { set ok 0 }
        foreach key {name hp maxhp level atk def xp gold players} {
            if {$ok && ![dict exists $r $key]} { set ok 0; break }
        }
        if {!$ok} {
            catch {unset raids($dungeon)}
            continue
        }
        foreach key {hp maxhp level atk def xp gold} {
            set v [dict get $r $key]
            if {![string is integer -strict $v] || $v < 0} {
                set ok 0
                break
            }
        }
        if {!$ok || [dict get $r maxhp] < 1 || [dict get $r hp] > [dict get $r maxhp]} {
            catch {unset raids($dungeon)}
            continue
        }
        # Remove players who no longer exist and deduplicate the participant
        # list. Also normalizes each entry to its nick key (orpg::key) so a
        # save file written before nick keys were case-normalized can't leave
        # a raid roster with a mix of casings that then fails to match itself
        # in raid_leave/cmd_boss.
        set plist {}
        foreach p [dict get $r players] {
            set pk [orpg::key $p]
            if {[info exists players($pk)] && [lsearch -exact $plist $pk] < 0} {
                lappend plist $pk
            }
        }
        if {[llength $plist] == 0} {
            catch {unset raids($dungeon)}
            continue
        }
        dict set r players $plist
        # A raid loaded from a save file written before idle suspension
        # existed has no lastactive stamp. Treat "loaded now" as the last
        # activity rather than 0, so the very first idle sweep after an
        # upgrade doesn't instantly suspend every raid in the file.
        if {![dict exists $r lastactive]
            || ![string is integer -strict [dict get $r lastactive]]
            || [dict get $r lastactive] <= 0} {
            dict set r lastactive [clock seconds]
        }
        set raids($dungeon) $r
    }
}

# Same shape of validation as normalize_raids, for the suspended-raid store.
# A suspended raid is not required to still have a valid participant list --
# that is the whole point of it being parked, and the roster is only kept so
# "!openrpg games" can say who was in it -- so unlike normalize_raids this
# does NOT drop an entry whose players have all gone. It only discards rows
# that are structurally unusable, since a broken one would otherwise be
# restored into raids() on the next dungeon entry and break the boss fight
# there instead of here.
proc orpg::normalize_savedgames {} {
    variable savedgames
    foreach dungeon [array names savedgames] {
        set ok 1
        if {[catch {set r $savedgames($dungeon)}]} { set ok 0 }
        foreach key {name hp maxhp level atk def xp gold players} {
            if {$ok && ![dict exists $r $key]} { set ok 0; break }
        }
        if {$ok} {
            foreach key {hp maxhp level atk def xp gold} {
                set v [dict get $r $key]
                if {![string is integer -strict $v] || $v < 0} { set ok 0; break }
            }
        }
        if {$ok && ([dict get $r maxhp] < 1 || [dict get $r hp] > [dict get $r maxhp]
                    || [dict get $r hp] < 1)} {
            # hp < 1 means the boss was already dead; there is nothing to
            # resume, so the row is garbage rather than a saved game.
            set ok 0
        }
        if {!$ok} {
            catch {unset savedgames($dungeon)}
            continue
        }
        if {![dict exists $r saved_at]
            || ![string is integer -strict [dict get $r saved_at]]
            || [dict get $r saved_at] <= 0} {
            dict set r saved_at [clock seconds]
        }
        if {![dict exists $r reason]} { dict set r reason "idle" }
        set plist {}
        foreach p [dict get $r players] {
            set pk [orpg::key $p]
            if {[lsearch -exact $plist $pk] < 0} { lappend plist $pk }
        }
        dict set r players $plist
        set savedgames($dungeon) $r
    }
}

# Clamp anything loaded from disk to a clean 0/1, and make sure every
# known toggle name exists even if the save file predates it (e.g. an
# old savefile with no toggles at all, or one missing a newer toggle).
# Bug fix: neither !openrpg dungeons leave nor a death-teleport-to-town ever
# removed the player from that zone's active raids() roster, so a nick who
# fled or died stayed listed as a raid participant forever -- still counted
# toward the boss's minparty gate, still owed a cut of the kill reward, and
# (worse) if every participant left this way without the boss ever dying,
# the raid entry itself had no path to cleanup: it isn't tied to any
# player's own state, it's a standalone array entry, and normalize_raids
# only prunes entries whose players no longer have a character at all -- not
# ones who simply left the zone. That let abandoned bosses accumulate in
# raids() (and therefore in every save file) indefinitely. Call this
# whenever a player leaves a dungeon zone by any means, so an empty raid is
# freed immediately instead of waiting on a rehash that would never catch it.
proc orpg::raid_leave {nick} {
    variable raids
    set z [orpg::get $nick zone]
    if {![info exists raids($z)]} { return }
    set r $raids($z)
    set plist [dict get $r players]
    # Raid rosters are stored keyed on orpg::key (see cmd_dungeon/cmd_boss),
    # so the lookup here must normalize too or a differently-cased $nick
    # would silently fail to find its own roster entry.
    set idx [lsearch -exact $plist [orpg::key $nick]]
    if {$idx < 0} { return }
    set plist [lreplace $plist $idx $idx]
    if {[llength $plist] == 0} {
        unset raids($z)
        putlog "orpg: raid at $z abandoned (no players remaining) -- cleared."
    } else {
        dict set r players $plist
        set raids($z) $r
    }
}

proc orpg::normalize_toggles {} {
    variable toggles
    foreach {name default_} {encounters 1 pvp 1 dungeons 1} {
        if {![info exists toggles($name)] || $toggles($name) ni {0 1}} {
            set toggles($name) $default_
        }
    }
    variable settings
    foreach {name default_} {encounter_rate 0.55} {
        if {![info exists settings($name)] || ![string is double -strict $settings($name)]
                || $settings($name) < 0 || $settings($name) > 1} {
            set settings($name) $default_
        }
    }
}

#############################################################################
# IDLE SESSION SUSPENSION
#
# Nothing here is meant to keep running with nobody playing it. Two kinds of
# session can be left hanging:
#
#   a raid  -- a shared dungeon boss lives in raids() at whatever HP it was
#              beaten down to, holding its party's roster, until it is killed
#              or every member leaves by a path that calls raid_leave. A group
#              that simply stops typing leaves it there forever, through every
#              save and restart, and it keeps blocking that dungeon for
#              everyone else (re-entering joins the half-dead boss).
#   a fight -- a solo monster encounter parked on a player's own record, which
#              pins them in combat: !openrpg move and !openrpg dungeons enter
#              both refuse while it exists, so a player who wandered off
#              mid-fight comes back stuck.
#
# Both are suspended after idle_timeout seconds of no activity. A raid is
# moved to savedgames() (preserved exactly, resumable -- see cmd_dungeon's
# enter branch) and its party sent back to town; a stalled solo fight is just
# ended. The database is written once at the end if anything changed, so a
# suspended session survives even an unclean shutdown.
#############################################################################

# Records that this player did something. Called once from the dispatcher,
# so every command counts as activity without each handler having to
# remember to say so.
proc orpg::player_touch {nick} {
    if {![orpg::haschar $nick]} { return }
    orpg::set_ $nick lastaction [clock seconds]
}

# Moves one live raid into the suspended store and clears the board.
# $reason is recorded for the !openrpg games listing.
proc orpg::raid_suspend {zone reason} {
    variable raids
    variable savedgames
    if {![info exists raids($zone)]} { return 0 }
    set r $raids($zone)
    dict set r saved_at [clock seconds]
    dict set r reason $reason
    set savedgames($zone) $r
    unset raids($zone)

    # Everyone still standing in that dungeon goes back to town. Leaving
    # them in the zone would strand them somewhere with no boss and no exit
    # that makes sense, and their "dungeon" field would still claim they
    # were inside one.
    set sent {}
    foreach p [dict get $r players] {
        if {![orpg::haschar $p]} { continue }
        if {[orpg::get $p zone] eq $zone} {
            orpg::set_ $p zone town
            orpg::set_ $p prevzone town
            orpg::set_ $p monster {}
            orpg::set_ $p monsterhp 0
            lappend sent [orpg::dispname $p]
        }
        if {[orpg::get $p dungeon] eq $zone} { orpg::set_ $p dungeon "" }
    }
    set who [expr {[llength $sent] ? " Party returned to town: [join $sent {, }]." : ""}]
    orpg::broadcast "\002[dict get $r name]\002 in the [string map {_ " "} $zone] has been saved and set aside after [expr {$::orpg::idle_timeout / 60}] minutes of inactivity (boss left at [dict get $r hp]/[dict get $r maxhp] HP).$who Re-enter the dungeon to pick the fight back up, or !openrpg games to see everything saved."
    putlog "orpg: suspended idle raid at $zone ($reason) -- boss at [dict get $r hp]/[dict get $r maxhp]."
    return 1
}

proc orpg::idle_sweep {} {
    variable raids
    variable players
    variable idle_timeout
    variable idle_sweep_interval
    # Reschedule first, work second: if the body ever throws, the trailing
    # timer call would never be reached and the sweep would be dead for the
    # rest of the bot's uptime. Same pattern the rest of this file uses.
    if {![string is integer -strict $idle_sweep_interval] || $idle_sweep_interval < 1} {
        set idle_sweep_interval 1
    }
    timer $idle_sweep_interval orpg::idle_sweep
    if {[catch {
        if {![string is integer -strict $idle_timeout] || $idle_timeout < 30} {
            set idle_timeout 300
        }
        set now [clock seconds]
        set changed 0

        foreach zone [array names raids] {
            set r $raids($zone)
            if {[dict exists $r lastactive]
                && [string is integer -strict [dict get $r lastactive]]} {
                set last [dict get $r lastactive]
            } else {
                set last 0
            }
            if {$last <= 0} {
                # No stamp at all (very old save): stamp it now and give it
                # a full window rather than suspending it sight unseen.
                dict set r lastactive $now
                set raids($zone) $r
                continue
            }
            if {$now - $last >= $idle_timeout} {
                if {[orpg::raid_suspend $zone idle]} { set changed 1 }
            }
        }

        # A solo fight left parked on a player who stopped playing. Ending
        # it costs them nothing (no XP was owed, the monster simply wanders
        # off) and unpins them from the move/enter checks that refuse while
        # a monster is in front of them.
        foreach pkey [array names players] {
            if {[catch {orpg::get $pkey monster} m] || $m eq ""} { continue }
            if {[catch {orpg::get $pkey lastaction} last]} { set last 0 }
            if {![string is integer -strict $last] || $last <= 0} {
                orpg::set_ $pkey lastaction $now
                continue
            }
            if {$now - $last >= $idle_timeout} {
                orpg::set_ $pkey monster {}
                orpg::set_ $pkey monsterhp 0
                set changed 1
                putlog "orpg: ended idle solo encounter for [orpg::dispname $pkey]."
            }
        }

        # One write for the whole sweep, not one per session -- orpg::save
        # rewrites the entire database each call.
        if {$changed} { orpg::save }
    } err]} {
        putlog "orpg: idle_sweep error: $err"
    }
}

# Read the save file as DATA. It used to be [source]d: run as Tcl in the
# bot's own interpreter, so anything able to write that file (a stray
# upload, a symlink, another script's bug) could run any command with the
# bot's full privileges -- exec, file, socket. save writes nothing but
#   set ::orpg::<array>(<key>) <value>
# lines built with [list], so parse exactly that shape and apply it with
# plain variable writes; nothing in the file is ever evaluated. One bad
# entry is skipped and counted instead of aborting the rest of the load
# (with source, every line after a bad one was silently dropped).
proc orpg::load_datafile {path} {
    set f [::datadir::reader $path]
    fconfigure $f -translation auto -encoding utf-8
    set data [read $f]
    close $f
    set bad 0
    set buf ""
    foreach line [split $data \n] {
        append buf $line \n
        if {![info complete $buf]} { continue }
        set cmd [string trim $buf]
        set buf ""
        if {$cmd eq "" || [string index $cmd 0] eq "#"} { continue }
        if {[catch {llength $cmd} n] || $n != 3 || [lindex $cmd 0] ne "set"
                || ![regexp {^::orpg::(players|party|raids|savedgames|toggles|settings)\((.+)\)$} [lindex $cmd 1] -> arr key]} {
            incr bad
            continue
        }
        set ::orpg::${arr}($key) [lindex $cmd 2]
    }
    if {[string trim $buf] ne ""} { incr bad }
    if {$bad} { putlog "orpg: skipped $bad unreadable line(s) in $path." }
    return $bad
}

proc orpg::load {} {
    variable datafile
    variable toggles
    if {[file exists $datafile]} {
        if {[catch {orpg::load_datafile $datafile} err]} {
            # toggles/settings are now written first in the save file (see
            # orpg::save), so even on a partial failure here they likely
            # already applied -- but say so explicitly rather than leaving
            # an admin to wonder whether their last "!openrpg toggle" holds.
            putlog "orpg: error loading $datafile: $err"
            putlog "orpg: (toggles/settings are written first in the save file, so they may still have applied before the error -- current: [array get toggles])"
        } else {
            orpg::normalize_players
            orpg::normalize_raids
            orpg::normalize_savedgames
            putlog "orpg: player data, active dungeon state and [array size ::orpg::savedgames] saved game(s) loaded and normalized."
        }
    }
    orpg::normalize_toggles
}

# Every self-rescheduling timer below reschedules FIRST and does its work
# inside a catch. If the body ever threw (a corrupt entry, a disk error), the
# trailing "timer ..." call would never be reached and that chain would be
# dead for the rest of the bot's uptime -- silently, and with no way back
# short of a rehash. Rescheduling up front makes a bad tick cost one tick.
proc orpg::autosave {} {
    timer 15 orpg::autosave
    if {[catch {orpg::save} err]} {
        putlog "orpg: autosave failed: $err"
    }
}

# Purges party invites and duel challenges nobody ever acted on, so they
# can't sit in invites()/duelreq() indefinitely. The accept-time checks in
# cmd_party/cmd_acceptduel already reject an expired one and remove it, but
# that only fires if the target ever tries to accept -- this sweep is what
# actually bounds the arrays' size for invites/challenges that are simply
# ignored. Runs every 2 minutes; self-reschedules like autosave/world_tick.
proc orpg::sweep_expired {} {
    variable invites
    variable duelreq
    variable party
    variable invite_ttl
    variable duel_ttl
    timer 2 orpg::sweep_expired
    if {[catch {
        set now [clock seconds]
        # A malformed entry (no "at" stamp) must be dropped rather than left
        # to throw here forever -- an un-timestamped invite can never expire
        # on its own, so it would pin the array open indefinitely.
        foreach n [array names invites] {
            if {![dict exists $invites($n) at] || $now - [dict get $invites($n) at] > $invite_ttl} {
                unset invites($n)
            }
        }
        foreach n [array names duelreq] {
            if {![dict exists $duelreq($n) at] || $now - [dict get $duelreq($n) at] > $duel_ttl} {
                unset duelreq($n)
            }
        }
        # "!openrpg party invite" registers the inviter as their own leader
        # (party($nick) == $nick) up front. If the invite is never accepted
        # that solo entry has no removal path -- party leave reports "you're
        # not in a party" and returns -- so it persists in the array and into
        # every save file forever. A leader with no followers is not a party,
        # and orpg::partyleader already falls back to the nick itself when
        # there is no entry, so dropping it changes nothing except the leak.
        foreach n [array names party] {
            if {$party($n) ne $n} { continue }
            set followers 0
            foreach m [array names party] {
                if {$m ne $n && $party($m) eq $n} { incr followers; break }
            }
            if {!$followers} { unset party($n) }
        }
    } err]} {
        putlog "orpg: sweep_expired error: $err"
    }
}

#############################################################################
# HELPERS
#############################################################################

# BUG FIX: every player-facing array (players, party, invites, duelreq) was
# keyed by the nick exactly as typed, case-sensitive. IRC nicks are
# case-insensitive on every network, so "Alice" and "alice" were treated as
# two entirely different characters depending on which case happened to be
# typed in a given command -- !openrpg stats alice would report "no
# character found" for a character actually registered as "Alice", a party
# invite to "alice" would silently create a second empty party slot instead
# of reaching Alice, etc. orpg::key is the single normalization point: every
# array that indexes by nick now stores under [orpg::key $nick], and lookups
# normalize the same way, so any casing reaches the same character. The
# player's original typed casing is preserved separately as "dispname" (set
# at creation, see cmd_create) so messages still show them correctly.
proc orpg::key {nick} {
    return [string tolower [string trim $nick]]
}

# The name to print for a nick the caller does not already have in its
# original case (e.g. a target typed as an argument, or a nick pulled out of
# a party/raid roster). Falls back to the raw string for a nick with no
# character (so error messages about an unknown/mistyped nick still echo
# what was actually typed).
proc orpg::dispname {nick} {
    if {[orpg::haschar $nick]} { return [orpg::get $nick dispname] }
    return $nick
}

proc orpg::haschar {nick} {
    variable players
    return [info exists players([orpg::key $nick])]
}

# An IRC line is capped at 512 bytes including the "PRIVMSG #chan :" prefix,
# the server-added ":nick!user@host " source and the trailing CRLF, so a
# single message can only carry roughly 400 characters of payload before the
# server truncates it. Several listings here (the quest board, the shop, the
# hireling shop, a duel log, a large inventory) had grown well past that and
# were being silently cut off mid-entry. Split a list of items into as many
# lines as it takes instead of losing the tail.
proc orpg::chunk_lines {prefix items sep {maxlen 380}} {
    set lines {}
    set cur ""
    foreach item $items {
        # Built with plain string ops, not expr: the items are arbitrary game
        # text and a stray quote or bracket inside an expr operand would be
        # substituted before expr ever parsed it.
        if {$cur eq ""} {
            set candidate $item
        } else {
            set candidate "$cur$sep$item"
        }
        if {$cur ne "" && [string length $prefix] + [string length $candidate] > $maxlen} {
            lappend lines "$prefix$cur"
            set cur $item
        } else {
            set cur $candidate
        }
    }
    if {$cur ne ""} { lappend lines "$prefix$cur" }
    return $lines
}

# Quoting raw user input back into the channel turns the bot into a megaphone:
# control bytes let anyone push bold/colour/CTCP through it, and an
# arbitrarily long argument gets echoed at full length. Anything user-supplied
# that we repeat goes through here first.
proc orpg::sanitize {s {maxlen 32}} {
    regsub -all {[\u0000-\u001f\u007f]} $s "" out
    set out [string trim $out]
    if {[string length $out] > $maxlen} {
        set out "[string range $out 0 [expr {$maxlen - 1}]]..."
    }
    return $out
}

# ── Admin toggles ──────────────────────────────────────────────────────
proc orpg::toggle_on {name} {
    variable toggles
    if {![info exists toggles($name)]} { return 1 }
    return $toggles($name)
}

proc orpg::setting {name} {
    variable settings
    if {![info exists settings($name)]} { return "" }
    return $settings($name)
}

proc orpg::isadmin {hand} {
    # Bot master (m) or owner (n) global flag only. Adjust here if you'd
    # rather gate this on channel ops instead, e.g. [matchattr $hand o $chan].
    return [expr {[matchattr $hand m] || [matchattr $hand n]}]
}

proc orpg::get {nick key} {
    variable players
    return [dict get $players([orpg::key $nick]) $key]
}

proc orpg::set_ {nick key val} {
    variable players
    dict set players([orpg::key $nick]) $key $val
}

# orpg::get throws for a field the character's record doesn't carry, which is
# correct for the long-standing fields (normalize_players guarantees them) but
# dangerous for newer ones read on hot paths: orpg::load skips
# normalize_players entirely when [source $datafile] errors, so a truncated or
# hand-edited save can leave records in memory that pre-date a field. A throw
# in orpg::dispatch's dead-state gate would take down EVERY command for
# everyone, not just the one player. Read those through here instead, so a
# missing field degrades to its default rather than bricking the game.
proc orpg::getdef {nick key default} {
    variable players
    set k [orpg::key $nick]
    if {![info exists players($k)]} { return $default }
    if {![dict exists $players($k) $key]} { return $default }
    return [dict get $players($k) $key]
}

proc orpg::xpneeded {level} {
    return [expr {$level * $level * 50 + 50}]
}

# Tier system: 10 tiers, one every 5 character levels, capped at level 50
# (tier 10). Tiers are a separate track from level -- level drives raw
# stats/HP/MP, tier is what unlocks class flavor (skills, titles, and the
# loot-odds bump below) at 5/10/15/20/25/30/35/40/45/50.
proc orpg::tier {nick} {
    set lvl [orpg::get $nick level]
    set t [expr {($lvl + 4) / 5}]
    if {$t < 1} { set t 1 }
    if {$t > 10} { set t 10 }
    return $t
}

proc orpg::statline {race class stat} {
    array set base {str 8 dex 8 con 8 int 8 wis 8}
    switch -- $race {
        human { incr base(str) 1; incr base(dex) 1; incr base(con) 1; incr base(int) 1; incr base(wis) 1 }
        orc { incr base(str) 4; incr base(con) 2; incr base(int) -2 }
        elf { incr base(dex) 3; incr base(int) 2; incr base(str) -2 }
        dwarf { incr base(con) 4; incr base(str) 1; incr base(dex) -2 }
        halfling { incr base(dex) 4; incr base(wis) 1; incr base(str) -2 }
        gnome { incr base(int) 4; incr base(dex) 2; incr base(str) -2 }
        tiefling { incr base(int) 2; incr base(dex) 1; incr base(str) -1; incr base(wis) 1 }
        dragonborn { incr base(str) 3; incr base(con) 2; incr base(dex) -1 }
        drow { incr base(dex) 3; incr base(int) 2; incr base(con) -2 }
        aasimar { incr base(wis) 3; incr base(con) 1; incr base(dex) -1 }
    }
    switch -- $class {
        warrior { incr base(str) 3; incr base(con) 2 }
        mage { incr base(int) 4; incr base(con) -1 }
        rogue { incr base(dex) 4 }
        priest { incr base(wis) 4 }
        ranger { incr base(dex) 2; incr base(wis) 2 }
        paladin { incr base(str) 2; incr base(con) 2; incr base(wis) 2 }
        barbarian { incr base(str) 4; incr base(con) 2; incr base(int) -1 }
        druid { incr base(wis) 4; incr base(con) 1 }
        warlock { incr base(int) 3; incr base(wis) 1; incr base(con) -1 }
        necromancer { incr base(int) 4; incr base(con) -1 }
    }
    return $base($stat)
}

proc orpg::racepassive {nick key} {
    set race [orpg::get $nick race]
    switch -- $key {
        hp {
            switch -- $race { dwarf {return 10} dragonborn {return 8} aasimar {return 5} orc {return 5} default {return 0} }
        }
        mp {
            switch -- $race { gnome {return 10} elf {return 5} drow {return 5} tiefling {return 5} aasimar {return 5} default {return 0} }
        }
        atk {
            switch -- $race { orc {return 2} dragonborn {return 2} drow {return 1} default {return 0} }
        }
        def {
            switch -- $race { dwarf {return 2} dragonborn {return 1} default {return 0} }
        }
        crit {
            switch -- $race { halfling {return 8} drow {return 4} elf {return 3} default {return 0} }
        }
        magic {
            switch -- $race { gnome {return 2} tiefling {return 3} aasimar {return 3} default {return 0} }
        }
        default { return 0 }
    }
}
#############################################################################
# DUNGEON GEAR SETS
#
# Each dungeon drops one four-piece set (weapon/armor/trinket/hat) from both
# its trash and its boss. Wearing 2 pieces of the same set grants that set's
# bonus2; wearing all 4 grants bonus4 INSTEAD of (not on top of) bonus2, so
# the four-piece numbers below are the full value of completing it, not an
# increment. Only EQUIPPED pieces count -- carrying them in your bag does
# nothing.
#############################################################################

# item name -> set id. Built once from the gearsets table rather than
# scanning every set on every stat lookup (playeratk/playerdef/maxhp/maxmp
# run several times per combat round).
proc orpg::build_set_index {} {
    variable gearsets
    variable set_of_item
    array unset set_of_item
    foreach sid [array names gearsets] {
        foreach piece [dict get $gearsets($sid) pieces] {
            set set_of_item($piece) $sid
        }
    }
}

# How many pieces of each set this player currently has EQUIPPED, as a dict
# of {setid count}. Bag contents are ignored on purpose.
proc orpg::set_worn_counts {nick} {
    variable set_of_item
    set counts [dict create]
    foreach slot {weapon armor trinket hat} {
        if {[catch {orpg::get $nick $slot} item]} { continue }
        if {$item eq "" || ![info exists set_of_item($item)]} { continue }
        set sid $set_of_item($item)
        dict incr counts $sid 1
    }
    return $counts
}

# Total value of $stat (atk/def/hp/mp/magic/crit) from every set bonus this
# player currently qualifies for. Returns 0 for a stat no active set grants.
proc orpg::setbonus {nick stat} {
    variable gearsets
    set total 0
    dict for {sid n} [orpg::set_worn_counts $nick] {
        if {![info exists gearsets($sid)]} { continue }
        set def $gearsets($sid)
        if {$n >= 4 && [dict exists $def bonus4]} {
            set b [dict get $def bonus4]
        } elseif {$n >= 2 && [dict exists $def bonus2]} {
            set b [dict get $def bonus2]
        } else {
            continue
        }
        if {[dict exists $b $stat]} { incr total [dict get $b $stat] }
    }
    return $total
}

proc orpg::maxhp {nick} {
    set con [orpg::get $nick con]
    set lvl [orpg::get $nick level]
    return [expr {20 + $con * 4 + $lvl * 8 + [orpg::racepassive $nick hp] \
                  + [orpg::setbonus $nick hp]}]
}

# Which attribute powers a class's abilities (used for both MP pool size
# and ability damage/heal scaling): str for the melee-heavy classes, dex
# for the finesse classes, int for the arcane casters, wis for the
# faith/nature casters.
proc orpg::caststat {class} {
    switch -- $class {
        warrior - barbarian - paladin { return str }
        rogue - ranger { return dex }
        mage - warlock - necromancer { return int }
        priest - druid { return wis }
        default { return int }
    }
}

# D&D/WoW-style role split: pure casters (mage/warlock/necromancer arcane,
# priest/druid divine-nature) lean on their spells for damage and hit
# harder with them than with a weapon; martial classes (warrior/barbarian/
# paladin tanks, rogue/ranger finesse) lean on weapon damage + their
# physical stat and hit harder with a swing than with a technique. Used by
# both orpg::playeratk (physical) and the cast-damage sites (spells) so the
# two scale in opposite directions instead of identically.
proc orpg::role {class} {
    switch -- $class {
        mage - warlock - necromancer - priest - druid { return caster }
        default { return martial }
    }
}

proc orpg::atkmult {class} {
    return [expr {[orpg::role $class] eq "caster" ? 0.8 : 1.2}]
}

proc orpg::spellmult {class} {
    return [expr {[orpg::role $class] eq "caster" ? 1.2 : 0.8}]
}

proc orpg::maxmp {nick} {
    set class [orpg::get $nick class]
    set stat [orpg::get $nick [orpg::caststat $class]]
    set lvl [orpg::get $nick level]
    return [expr {10 + $stat * 3 + $lvl * 3 + [orpg::racepassive $nick mp] \
                  + [orpg::setbonus $nick mp]}]
}

# Forge multiplier for a piece of gear at upgrade level $up. The curve is a
# lookup table, not a formula: the steps are deliberately uneven (+7/+12/+19
# /+24/+30 percent), so each level is worth a different amount and +3 and +5
# are the ones worth saving for. Anything outside 0..gearcap clamps, so a
# corrupt or hand-edited save can never scale gear off the end of the table.
proc orpg::gearcap {} { return 5 }

proc orpg::gearmult {up} {
    set table {1.00 1.07 1.12 1.19 1.24 1.30}
    if {![string is integer -strict $up] || $up < 0} { set up 0 }
    if {$up > [orpg::gearcap]} { set up [orpg::gearcap] }
    return [lindex $table $up]
}

# Percentage a given upgrade level is worth, for the player-facing messages,
# so the numbers quoted in the channel can never drift from the table above.
proc orpg::gearpct {up} {
    return [expr {int(round(([orpg::gearmult $up] - 1.0) * 100))}]
}

proc orpg::weaponbonus {nick} {
    variable items
    set w [orpg::get $nick weapon]
    if {$w eq "" || ![info exists items($w)]} { return 0 }
    set bonus [dict get $items($w) bonus]
    set up [orpg::gearlevel $nick $w]
    return [expr {int(round($bonus * [orpg::gearmult $up])) + [orpg::racepassive $nick atk]}]
}

proc orpg::trinketbonus {nick} {
    variable items
    set t [orpg::get $nick trinket]
    if {$t eq "" || ![info exists items($t)]} { return 0 }
    set bonus [dict get $items($t) bonus]
    set up [orpg::gearlevel $nick $t]
    return [expr {int(round($bonus * [orpg::gearmult $up]))}]
}

proc orpg::magicbonus {nick} {
    variable items
    set total 0
    foreach slot {weapon armor trinket hat} {
        set item [orpg::get $nick $slot]
        if {$item ne "" && [info exists items($item)] && [dict exists $items($item) magic]} {
            set total [expr {$total + [dict get $items($item) magic]}]
        }
    }
    return [expr {$total + [orpg::setbonus $nick magic]}]
}

proc orpg::armorbonus {nick} {
    variable items
    set a [orpg::get $nick armor]
    if {$a eq "" || ![info exists items($a)]} { return 0 }
    set bonus [dict get $items($a) bonus]
    set up [orpg::gearlevel $nick $a]
    return [expr {int(round($bonus * [orpg::gearmult $up])) + [orpg::racepassive $nick def]}]
}

proc orpg::hatbonus {nick} {
    variable items
    set h [orpg::get $nick hat]
    if {$h eq "" || ![info exists items($h)]} { return 0 }
    set bonus [dict get $items($h) bonus]
    set up [orpg::gearlevel $nick $h]
    return [expr {int(round($bonus * [orpg::gearmult $up]))}]
}

# Passive tier bonus: type "buff" class abilities (Rally, Evasion, Bless,
# Barkskin, ...) used to be one-shot casts that pre-loaded a single future
# attack via the "buff" player field -- easy to forget to use, and just
# another mana tax on top of the dmg/heal spells that are the classes'
# actual identity. They're now permanent perks: once your tier reaches an
# ability's tier it's simply always on, no cast, no mana, nothing to
# remember. Kept deliberately small per ability (+1 atk each) since it
# stacks for every buff-type ability the class has unlocked -- by level 50
# (tier 10) that is a flat, modest +3..+6 depending on the class, on top of
# gear/stat growth, not a second damage curve competing with real spells.
proc orpg::passive_bonus {nick} {
    variable spells
    set class [orpg::get $nick class]
    set have_tier [orpg::tier $nick]
    set total 0
    foreach key [array names spells] {
        set sp $spells($key)
        if {[dict get $sp class] ne $class || [dict get $sp type] ne "buff"} { continue }
        set stier [expr {[dict exists $sp tier] ? [dict get $sp tier] : 1}]
        if {$stier <= $have_tier} { incr total 1 }
    }
    return $total
}

proc orpg::playeratk {nick} {
    set class [orpg::get $nick class]
    set stat [expr {$class in {mage warlock necromancer} ? [orpg::get $nick int] : \
                    ($class in {rogue ranger} ? [orpg::get $nick dex] : \
                    ($class in {priest paladin druid} ? [orpg::get $nick wis] : [orpg::get $nick str]))}]
    # Martial classes hit harder with a weapon in hand; pure casters are
    # weaker in melee and are meant to rely on spells instead (see
    # orpg::atkmult / orpg::spellmult).
    set stat [expr {int(round($stat * [orpg::atkmult $class]))}]
    return [expr {$stat + [orpg::weaponbonus $nick] + [orpg::trinketbonus $nick] \
                  + [orpg::get $nick level] * 2 + [orpg::setbonus $nick atk] \
                  + [orpg::passive_bonus $nick]}]
}

proc orpg::playerdef {nick} {
    set con [orpg::get $nick con]
    return [expr {$con / 2 + [orpg::armorbonus $nick] + [orpg::hatbonus $nick] \
                  + [orpg::setbonus $nick def]}]
}

proc orpg::mname {m} { return [string map {_ " "} $m] }

# party is keyed and valued by normalized (orpg::key) nicks throughout --
# see cmd_party, which is the only writer. These two just need to normalize
# whatever case they're handed so a lookup for "Alice" and "alice" hit the
# same party regardless of which one is actually registered as the leader.
proc orpg::partyleader {nick} {
    variable party
    set k [orpg::key $nick]
    if {[info exists party($k)]} { return $party($k) }
    return $k
}

proc orpg::partymembers {nick} {
    variable party
    set leader [orpg::partyleader $nick]
    set members {}
    foreach n [array names party] {
        if {$party($n) eq $leader} { lappend members $n }
    }
    if {[lsearch -exact $members $leader] < 0} { lappend members $leader }
    return $members
}

#############################################################################
# CHARACTER CREATION
#############################################################################

proc orpg::cmd_create {nick uhost hand chan text} {
    variable players
    if {![orpg::channel_allowed $chan]} { return }
    if {[orpg::haschar $nick]} {
        putserv "PRIVMSG $chan :$nick: you already have a character. Use !openrpg stats to view it."
        return
    }
    set args [regexp -all -inline {\S+} $text]
    if {[llength $args] != 2} {
        putserv "PRIVMSG $chan :Usage: !openrpg create <race> <class>  (races: human orc elf dwarf halfling gnome tiefling dragonborn drow aasimar | classes: warrior mage rogue priest ranger paladin barbarian druid warlock necromancer)"
        return
    }
    lassign $args race class
    set race [string tolower $race]
    set class [string tolower $class]
    if {$race ni {human orc elf dwarf halfling gnome tiefling dragonborn drow aasimar}} {
        putserv "PRIVMSG $chan :$nick: invalid race. Choose: human orc elf dwarf halfling gnome tiefling dragonborn drow aasimar"
        return
    }
    if {$class ni {warrior mage rogue priest ranger paladin barbarian druid warlock necromancer}} {
        putserv "PRIVMSG $chan :$nick: invalid class. Choose: warrior mage rogue priest ranger paladin barbarian druid warlock necromancer"
        return
    }

    set d [dict create]
    # Preserve the nick's original typed casing for display; the array key
    # itself (set below) is normalized so "Alice" and "alice" always resolve
    # to this same character regardless of how anyone types it later.
    dict set d dispname [string trim $nick]
    dict set d race $race
    dict set d class $class
    dict set d level 1
    dict set d xp 0
    dict set d gold 500
    dict set d zone town
    dict set d prevzone town
    dict set d weapon fists
    dict set d armor rags
    dict set d trinket ""
    dict set d hat ""
    dict set d inventory [list potion]
    dict set d monster {}
    dict set d monsterhp 0
    dict set d upgrades [dict create]
    dict set d quests_done 0
    dict set d dungeon ""
    dict set d dungeonboss ""
    dict set d pvpwins 0
    dict set d pvplosses 0
    dict set d deaths 0
    dict set d dead 0
    dict set d deadhard 0
    dict set d quest {}
    dict set d questprogress 0
    dict set d hireling ""
    foreach s {str dex con int wis} {
        dict set d $s [orpg::statline $race $class $s]
    }
    set players([orpg::key $nick]) $d
    orpg::set_ $nick hp [orpg::maxhp $nick]
    orpg::set_ $nick mp [orpg::maxmp $nick]

    putserv "PRIVMSG $chan :Welcome, $nick the $race $class! You awaken in the town square with [orpg::get $nick hp] HP, [orpg::get $nick mp] MP and 500 gold. Type !openrpg look to get your bearings, and !openrpg quest to see the quest board."
}

#############################################################################
# LOOK / MOVE
#############################################################################

proc orpg::cmd_look {nick uhost hand chan text} {
    variable zones
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first. !openrpg create <race> <class>"; return }
    set zone [orpg::get $nick zone]
    set zd $zones($zone)
    set exits [dict get $zd exits]
    set exitlist {}
    foreach {dir dest} $exits { lappend exitlist "$dir->$dest" }
    set mon [orpg::get $nick monster]
    set monstr ""
    if {$mon ne ""} {
        set monstr " A [orpg::mname $mon] blocks your path! (\002!openrpg attack\002, \002!openrpg cast\002, or \002!openrpg flee\002)"
    }
    putserv "PRIVMSG $chan :\[[string totitle $zone]\] [dict get $zd desc] Exits: [join $exitlist {, }].$monstr"
}

proc orpg::cmd_move {nick uhost hand chan text} {
    variable zones
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first."; return }
    if {[orpg::get $nick monster] ne ""} {
        putserv "PRIVMSG $chan :$nick: you're in combat! !openrpg attack, !openrpg cast, or !openrpg flee first."
        return
    }
    set dir [string tolower [string trim $text]]
    if {$dir eq ""} { putserv "PRIVMSG $chan :Usage: !openrpg move <n|s|e|w>"; return }
    set zone [orpg::get $nick zone]
    set exits [dict get $zones($zone) exits]
    if {![dict exists $exits $dir]} {
        putserv "PRIVMSG $chan :$nick: you can't go that way from here."
        return
    }
    set dest [dict get $exits $dir]
    # Walking out of a dungeon (every dungeon has an exit back to the gate)
    # has to leave that dungeon's raid roster too. Without this, a player who
    # left on foot stayed listed as a fighter forever: still counted toward
    # the boss's minparty gate, still owed a share of the kill, and -- if
    # everyone left this way -- the raid entry itself became unreachable
    # garbage that persisted into every save file. raid_leave resolves the
    # raid from the player's *current* zone, so it must run before the move.
    orpg::raid_leave $nick
    if {[orpg::get $nick dungeon] ne ""} { orpg::set_ $nick dungeon "" }
    orpg::set_ $nick prevzone $zone
    orpg::set_ $nick zone $dest

    set mlist [dict get $zones($dest) monsters]
    if {[orpg::toggle_on encounters] && [llength $mlist] > 0 && !([dict get $zones($dest) safe])} {
        if {rand() < [orpg::setting encounter_rate]} {
            set m [lindex $mlist [expr {int(rand()*[llength $mlist])}]]
            orpg::set_ $nick monster $m
            variable mtemplates
            orpg::set_ $nick monsterhp [dict get $mtemplates($m) hp]
        } else {
            orpg::set_ $nick monster {}
        }
    } else {
        orpg::set_ $nick monster {}
    }

    putserv "PRIVMSG $chan :$nick heads $dir into the [string totitle $dest]."
    orpg::cmd_look $nick $uhost $hand $chan ""
}

#############################################################################
# COMBAT CORE  (shared by melee, spells, and assists)
#############################################################################

# owner    = whose fight/monster this is (rewards go here, monster retaliates here)
# attacker = whoever is dealing this hit (same as owner for normal attacks/spells)
proc orpg::resolve_round {owner chan pdmg attacker} {
    variable mtemplates
    variable quests
    set m [orpg::get $owner monster]
    if {$m eq ""} { return }
    set mt $mtemplates($m)
    set mhp [expr {[orpg::get $owner monsterhp] - $pdmg}]

    if {$attacker eq $owner} {
        putserv "PRIVMSG $chan :$attacker hits the [orpg::mname $m] for $pdmg."
    } else {
        putserv "PRIVMSG $chan :$attacker assists, hitting the [orpg::mname $m] for $pdmg."
    }

    if {$mhp <= 0} {
        set xp [dict get $mt xp]
        set gold [dict get $mt gold]
        putserv "PRIVMSG $chan :The [orpg::mname $m] is slain!"
        orpg::set_ $owner xp [expr {[orpg::get $owner xp] + $xp}]
        orpg::set_ $owner gold [expr {[orpg::get $owner gold] + $gold}]
        orpg::set_ $owner monster {}
        orpg::set_ $owner monsterhp 0
        putserv "PRIVMSG $chan :$owner gains $xp XP and $gold gold."
        orpg::questcredit $owner $chan $m
        orpg::set_drop_roll $owner $chan trash
        orpg::checklevel $owner $chan
        if {$attacker ne $owner} {
            set bxp [expr {int($xp/2)}]
            set bgold [expr {int($gold/2)}]
            orpg::set_ $attacker xp [expr {[orpg::get $attacker xp] + $bxp}]
            orpg::set_ $attacker gold [expr {[orpg::get $attacker gold] + $bgold}]
            putserv "PRIVMSG $chan :$attacker gains $bxp XP and $bgold gold for assisting."
            orpg::questcredit $attacker $chan $m
            # An assister standing in the same dungeon gets their own roll
            # on that dungeon's set -- helping clear trash is farming it too.
            orpg::set_drop_roll $attacker $chan trash
            orpg::checklevel $attacker $chan
        }
            return
    }

    orpg::set_ $owner monsterhp $mhp

    # Held monsters (see the "hold" spell type in orpg::cmd_cast) skip their
    # retaliation swing entirely while the hold duration counts down.
    set held [orpg::getdef $owner monsterheld 0]
    if {$held > 0} {
        orpg::set_ $owner monsterheld [expr {$held - 1}]
        putserv "PRIVMSG $chan :The [orpg::mname $m] strains against the hold and cannot strike back! ([expr {$held - 1}] round(s) left) \[[orpg::mname $m] HP: $mhp\]"
        return
    }

    set matk [dict get $mt atk]
    set mdmg [expr {max(1, $matk - [orpg::playerdef $owner] + int(rand()*5) - 2)}]
    set php [expr {[orpg::get $owner hp] - $mdmg}]
    orpg::set_ $owner hp $php
    putserv "PRIVMSG $chan :The [orpg::mname $m] hits $owner for $mdmg. \[[orpg::mname $m] HP: $mhp | $owner HP: [expr {max($php,0)}]/[orpg::maxhp $owner]\]"

    if {$php <= 0} {
        orpg::handle_death $owner $chan
    } else {
        orpg::maybe_autoheal $owner $chan
    }
}

# Rolls this dungeon's gear set for one player. $source is "trash" (an
# ordinary monster killed inside a dungeon zone) or "boss" (a raid kill).
#
# Set pieces come off TRASH as well as the boss, per design: the boss is a
# party-gated, cooldown-bound event, so if it were the only source a set
# would take weeks rather than farming. Trash is the grind, the boss is the
# payout. Rates are deliberately "common-to-hard" rather than rare -- you
# see pieces early and often, but the LAST piece of a four-piece set is
# where the farming actually lives, since each roll picks a random slot and
# duplicates are common by the time you are three-quarters done.
#
# Nothing drops outside a dungeon zone: the world monsters have their own
# reward curve and no set attached.
proc orpg::set_drop_roll {nick chan source} {
    variable gearsets
    if {![orpg::haschar $nick]} { return }
    set zone [orpg::get $nick zone]
    set sid ""
    foreach s [array names gearsets] {
        if {[dict get $gearsets($s) dungeon] eq $zone} { set sid $s; break }
    }
    if {$sid eq ""} { return }
    set chance [expr {$source eq "boss" ? 0.45 : 0.16}]
    if {rand() >= $chance} { return }
    set pieces [dict get $gearsets($sid) pieces]
    if {[llength $pieces] == 0} { return }
    set drop [lindex $pieces [expr {int(rand() * [llength $pieces])}]]
    set inv [orpg::get $nick inventory]
    lappend inv $drop
    orpg::set_ $nick inventory $inv
    set have [orpg::set_owned_count $nick $sid]
    putserv "PRIVMSG $chan :\002[orpg::dispname $nick] finds a set piece:\002 $drop -- [dict get $gearsets($sid) name] ($have/[llength $pieces] owned). !openrpg equip $drop"
}

# How many DISTINCT pieces of $sid the player owns, counting both equipped
# and carried -- this is the collection progress number, as opposed to
# set_worn_counts, which only counts what is actually equipped and is what
# the bonuses key off.
proc orpg::set_owned_count {nick sid} {
    variable gearsets
    if {![info exists gearsets($sid)]} { return 0 }
    set inv [orpg::get $nick inventory]
    set worn {}
    foreach slot {weapon armor trinket hat} { lappend worn [orpg::get $nick $slot] }
    set n 0
    foreach piece [dict get $gearsets($sid) pieces] {
        if {[lsearch -exact $inv $piece] >= 0 || [lsearch -exact $worn $piece] >= 0} { incr n }
    }
    return $n
}

proc orpg::questcredit {nick chan monster} {
    set qid [orpg::get $nick quest]
    if {$qid eq ""} { return }
    variable quests
    if {![info exists quests($qid)]} { return }
    if {[dict get $quests($qid) monster] ne $monster} { return }
    set prog [expr {[orpg::get $nick questprogress] + 1}]
    orpg::set_ $nick questprogress $prog
    set need [dict get $quests($qid) count]
    if {$prog >= $need} {
        putserv "PRIVMSG $chan :$nick: quest objective complete! Return to town and !openrpg questturnin."
    } else {
        putserv "PRIVMSG $chan :$nick: quest progress $prog/$need."
    }
}

# Auto-heal: if the player has !openrpg autoheal turned on (see cmd_autoheal
# and the "autoheal" field normalize_players defaults to 0), this fires
# right after they take damage (world/dungeon trash in resolve_round, and
# boss retaliation in cmd_boss) and tries, in order, to patch them back up
# for free out of their own resources: a class heal cantrip/spell on
# themselves first (cheapest mana route), then whatever heal-type
# potion/kit they're carrying (biggest amount first). Never fails loudly --
# if nothing is available it just does nothing and lets the next round play
# out normally.
proc orpg::maybe_autoheal {nick chan} {
    variable spells
    variable items
    if {![orpg::haschar $nick]} { return }
    if {[orpg::getdef $nick autoheal 0] != 1} { return }
    if {[orpg::getdef $nick dead 0]} { return }
    set hp [orpg::get $nick hp]
    set mhp [orpg::maxhp $nick]
    if {$mhp <= 0 || $hp <= 0} { return }
    if {double($hp) / double($mhp) > 0.4} { return }

    # 1) A heal-type spell the player's class already knows (cantrip Heal
    # counts, since its tier is 0 and every priest has it from level 1).
    set class [orpg::get $nick class]
    set have_tier [orpg::tier $nick]
    set best ""
    set bestpower 0
    foreach key [array names spells] {
        set sp $spells($key)
        if {[dict get $sp class] ne $class || [dict get $sp type] ne "heal"} { continue }
        set stier [expr {[dict exists $sp tier] ? [dict get $sp tier] : 1}]
        if {$stier > $have_tier} { continue }
        set cost [dict get $sp cost]
        if {[orpg::get $nick mp] < $cost} { continue }
        # Compare candidates by their actual tier-scaled heal amount, not
        # raw power -- otherwise a scales_bolts cantrip (e.g. the priest's
        # Heal, which scales with tier same as a dmg cantrip's bolt count)
        # would lose out to a bigger-looking but unscaled higher-tier spell
        # it could actually out-heal once tier-multiplied.
        set p [dict get $sp power]
        if {[dict exists $sp scales_bolts] && [dict get $sp scales_bolts]} {
            set p [expr {$p * $have_tier}]
        }
        if {$p > $bestpower} { set bestpower $p; set best $key }
    }
    if {$best ne ""} {
        set sp $spells($best)
        orpg::set_ $nick mp [expr {[orpg::get $nick mp] - [dict get $sp cost]}]
        set newhp [expr {min($mhp, $hp + int($bestpower))}]
        orpg::set_ $nick hp $newhp
        putserv "PRIVMSG $chan :\002\[autoheal\]\002 $nick reflexively casts [dict get $sp name], healing to $newhp HP."
        return
    }

    # 2) Fall back to the biggest heal-type potion/kit in inventory.
    set inv [orpg::get $nick inventory]
    set bestitem ""
    set bestamt 0
    foreach it $inv {
        if {![info exists items($it)]} { continue }
        set idict $items($it)
        if {[dict get $idict type] ni {potion kit}} { continue }
        if {[dict get $idict effect] ne "heal"} { continue }
        set amt [dict get $idict amount]
        if {$amt > $bestamt} { set bestamt $amt; set bestitem $it }
    }
    if {$bestitem ne ""} {
        set newhp [expr {min($mhp, $hp + $bestamt)}]
        orpg::set_ $nick hp $newhp
        set idx [lsearch -exact $inv $bestitem]
        orpg::set_ $nick inventory [lreplace $inv $idx $idx]
        set label [string map {_ " "} $bestitem]
        putserv "PRIVMSG $chan :\002\[autoheal\]\002 $nick automatically uses a $label, healing to $newhp HP."
    }
}

proc orpg::cmd_attack {nick uhost hand chan text} {
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first."; return }
    set m [orpg::get $nick monster]
    if {$m eq ""} {
        putserv "PRIVMSG $chan :$nick: there's nothing here to fight. Try !openrpg move to explore."
        return
    }
    variable mtemplates
    set mdef [dict get $mtemplates($m) def]
    set pdmg [expr {max(1, [orpg::playeratk $nick] - $mdef + int(rand()*5) - 2)}]
    set crit [expr {5 + [orpg::racepassive $nick crit] + [orpg::setbonus $nick crit]}]
    if {int(rand()*100) < $crit} { set pdmg [expr {$pdmg * 2}]; putserv "PRIVMSG $chan :CRITICAL HIT! $nick strikes with devastating force!" }
    orpg::resolve_round $nick $chan $pdmg $nick
}

proc orpg::cmd_assist {nick uhost hand chan text} {
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first."; return }
    set target [string trim $text]
    if {$target eq "" || ![orpg::haschar $target]} {
        putserv "PRIVMSG $chan :Usage: !openrpg assist <nick>"
        return
    }
    # Canonicalize to the target's own registered casing so every message
    # from here on (including inside orpg::resolve_round) displays them
    # correctly regardless of how the assisting player typed the name.
    set target [orpg::dispname $target]
    if {[orpg::get $nick zone] ne [orpg::get $target zone]} {
        putserv "PRIVMSG $chan :$nick: you must be in the same zone as $target to assist."
        return
    }
    set m [orpg::get $target monster]
    if {$m eq ""} {
        putserv "PRIVMSG $chan :$nick: $target isn't fighting anything."
        return
    }
    variable mtemplates
    set mdef [dict get $mtemplates($m) def]
    set pdmg [expr {max(1, [orpg::playeratk $nick] - $mdef + int(rand()*5) - 2)}]
    orpg::resolve_round $target $chan $pdmg $nick
}

proc orpg::cmd_flee {nick uhost hand chan text} {
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first. !openrpg create <race> <class>"; return }
    if {[orpg::get $nick monster] eq ""} {
        putserv "PRIVMSG $chan :$nick: nothing to flee from."
        return
    }
    set prev [orpg::get $nick prevzone]
    # Same rule as !openrpg move: fleeing changes zone, so drop any raid
    # roster entry for the zone being left before overwriting it.
    orpg::raid_leave $nick
    if {[orpg::get $nick dungeon] ne ""} { orpg::set_ $nick dungeon "" }
    orpg::set_ $nick zone $prev
    orpg::set_ $nick monster {}
    orpg::set_ $nick monsterhp 0
    putserv "PRIVMSG $chan :$nick flees back to the [string totitle $prev]!"
}

proc orpg::handle_death {nick chan} {
    variable raids
    # Callers sometimes hand this a roster nick key (e.g. cmd_boss's
    # retaliation target) rather than the player's own typed nick -- always
    # display their registered casing, not whatever case arrived here.
    set nick [orpg::dispname $nick]
    # Dying only costs gold when it happens somewhere that actually matters:
    # inside a dungeon, or in the middle of a dungeon/raid boss fight. A
    # death to a regular wandering monster out in the world is free -- no
    # gold lost up front, and !openrpg revive costs nothing either (see
    # orpg::revivecost). Checked and stashed on the player *before* the
    # zone/dungeon fields below get reset back to town, since that's the
    # only place this information still exists after this proc returns.
    set z [orpg::get $nick zone]
    set hard [expr {[orpg::get $nick dungeon] ne "" || [info exists raids($z)]}]
    orpg::set_ $nick deadhard $hard
    if {$hard} {
        set lostgold [expr {[orpg::get $nick gold] / 2}]
        orpg::set_ $nick gold [expr {[orpg::get $nick gold] - $lostgold}]
    } else {
        set lostgold 0
    }
    # No more free full-heal on death: the player is left at 0 HP and
    # "dead" until they pay to come back with !openrpg revive (see
    # orpg::cmd_revive and the dead-state gate in orpg::dispatch).
    orpg::set_ $nick hp 0
    orpg::set_ $nick dead 1
    orpg::set_ $nick deaths [expr {[orpg::get $nick deaths] + 1}]
    # Must run before the zone is overwritten below -- raid_leave looks up
    # the player's *current* zone to find which raid (if any) to remove
    # them from.
    orpg::raid_leave $nick
    orpg::set_ $nick zone town
    orpg::set_ $nick prevzone town
    # Bug fix: dungeon was never cleared here, so a player who died inside a
    # dungeon kept a stale "dungeon" field pointing at it even though their
    # zone was already reset to town -- !openrpg dungeons leave would then
    # claim to escape a dungeon they were no longer actually in.
    orpg::set_ $nick dungeon ""
    orpg::set_ $nick monster {}
    orpg::set_ $nick monsterhp 0
    set cost [orpg::revivecost $nick]
    if {$hard} {
        putserv "PRIVMSG $chan :$nick dies and is dragged back to town, losing $lostgold gold. Use \002!openrpg revive\002 ($cost gold) to get back up."
    } else {
        putserv "PRIVMSG $chan :$nick dies and is dragged back to town. No gold lost outside a dungeon/raid -- use \002!openrpg revive\002 (free) to get back up."
    }
}

# Gold fee to come back from being dead: a flat 50, every time. Free for an
# ordinary solo death out in the world; only a death inside a dungeon or a
# dungeon/raid boss fight (orpg::handle_death stashes this as the "deadhard"
# field at the moment of death) costs anything.
proc orpg::revivecost {nick} {
    if {![orpg::getdef $nick deadhard 0]} { return 0 }
    return 50
}

proc orpg::cmd_revive {nick uhost hand chan text} {
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first."; return }
    if {![orpg::getdef $nick dead 0]} {
        putserv "PRIVMSG $chan :$nick: you're not dead."
        return
    }
    set cost [orpg::revivecost $nick]
    if {[orpg::get $nick gold] < $cost} {
        putserv "PRIVMSG $chan :$nick: reviving costs $cost gold and you only have [orpg::get $nick gold]. Sell an item with !openrpg sell, or wait until a quest/kill pays out."
        return
    }
    orpg::set_ $nick gold [expr {[orpg::get $nick gold] - $cost}]
    orpg::set_ $nick hp [orpg::maxhp $nick]
    orpg::set_ $nick mp [orpg::maxmp $nick]
    orpg::set_ $nick dead 0
    orpg::set_ $nick deadhard 0
    if {$cost > 0} {
        putserv "PRIVMSG $chan :$nick pays $cost gold and staggers back to their feet, fully healed!"
    } else {
        putserv "PRIVMSG $chan :$nick gets back up, fully healed! (that death was free -- outside a dungeon/raid)"
    }
}

proc orpg::checklevel {nick chan} {
    # Same reasoning as handle_death: some callers (cmd_boss's reward loop)
    # pass a roster nick key, not the player's own typed casing.
    set nick [orpg::dispname $nick]
    set lvl [orpg::get $nick level]
    set xp [orpg::get $nick xp]
    set need [orpg::xpneeded $lvl]
    while {$xp >= $need} {
        set xp [expr {$xp - $need}]
        incr lvl
        orpg::set_ $nick level $lvl
        orpg::set_ $nick xp $xp
        orpg::set_ $nick hp [orpg::maxhp $nick]
        orpg::set_ $nick mp [orpg::maxmp $nick]
        putserv "PRIVMSG $chan :\002$nick reaches level $lvl!\002 HP/MP restored."
        set need [orpg::xpneeded $lvl]
    }
}

#############################################################################
# SPELLS
#############################################################################

proc orpg::cmd_cast {nick uhost hand chan text} {
    variable spells
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first."; return }
    set args [regexp -all -inline {\S+} $text]
    if {[llength $args] < 1} {
        putserv "PRIVMSG $chan :Usage: !openrpg cast <spell> \[target\]  (use !openrpg spells to see your available spells)"
        return
    }
    set sname [string tolower [lindex $args 0]]
    set target [lindex $args 1]
    if {![info exists spells($sname)]} {
        putserv "PRIVMSG $chan :$nick: no such spell."
        return
    }
    set sp $spells($sname)
    set class [orpg::get $nick class]
    if {[dict get $sp class] ne $class} {
        putserv "PRIVMSG $chan :$nick: your class can't cast that."
        return
    }
    set need_tier [expr {[dict exists $sp tier] ? [dict get $sp tier] : 1}]
    set have_tier [orpg::tier $nick]
    if {$have_tier < $need_tier} {
        putserv "PRIVMSG $chan :$nick: [dict get $sp name] unlocks at Tier $need_tier (you're Tier $have_tier). Reach level [expr {$need_tier * 5}] to learn it."
        return
    }
    set type [dict get $sp type]
    set sname_disp [dict get $sp name]
    # Buff-type abilities are passive now (see orpg::passive_bonus) -- once
    # unlocked they're just always on, no mana, nothing to cast.
    if {$type eq "buff"} {
        putserv "PRIVMSG $chan :$nick: $sname_disp is a passive perk -- it's already active, always, now that you're Tier $have_tier. No need to cast it."
        return
    }
    set cost [dict get $sp cost]
    if {[orpg::get $nick mp] < $cost} {
        putserv "PRIVMSG $chan :$nick: not enough mana ([orpg::get $nick mp]/$cost)."
        return
    }
    set power [dict get $sp power]

    if {$type eq "dmg"} {
        set m [orpg::get $nick monster]
        if {$m eq ""} {
            putserv "PRIVMSG $chan :$nick: there's nothing to cast that at."
            return
        }
        variable mtemplates
        set mdef [dict get $mtemplates($m) def]
        set stat [orpg::get $nick [orpg::caststat $class]]
        # Bolt-scaling spells (every class's primary tier-0 cantrip, e.g.
        # Magic Missile, Strike, Quick Stab, Sting Shot...): one extra bolt
        # per tier, each bolt rolled and applied separately -- tier 1 fires
        # a single bolt, tier 10 fires ten.
        set bolts 1
        if {[dict exists $sp scales_bolts] && [dict get $sp scales_bolts]} { set bolts $have_tier }
        orpg::set_ $nick mp [expr {[orpg::get $nick mp] - $cost}]
        if {$bolts > 1} {
            putserv "PRIVMSG $chan :$nick casts $sname_disp -- $bolts bolts streak out!"
        } else {
            putserv "PRIVMSG $chan :$nick casts $sname_disp!"
        }
        set mult [orpg::spellmult $class]
        for {set __b 0} {$__b < $bolts} {incr __b} {
            set pdmg [expr {max(1, int($stat * $power * $mult) + [orpg::racepassive $nick magic] + [orpg::magicbonus $nick] - $mdef + int(rand()*4))}]
            orpg::resolve_round $nick $chan $pdmg $nick
        }
    } elseif {$type eq "heal"} {
        set tgt [if {$target eq "" || ![orpg::haschar $target]} {set nick} {set target}]
        if {[orpg::get $tgt zone] ne [orpg::get $nick zone]} {
            putserv "PRIVMSG $chan :$nick: $tgt must be in your zone to heal them."
            return
        }
        orpg::set_ $nick mp [expr {[orpg::get $nick mp] - $cost}]
        # A heal-type spell carrying scales_bolts (e.g. the priest's Heal
        # cantrip) scales its healing with tier the same way a dmg-type
        # cantrip scales its bolt count -- tier 1 heals for base power,
        # tier 10 heals for 10x base power.
        set healpower $power
        if {[dict exists $sp scales_bolts] && [dict get $sp scales_bolts]} {
            set healpower [expr {$power * $have_tier}]
        }
        set newhp [expr {min([orpg::maxhp $tgt], [orpg::get $tgt hp] + int($healpower))}]
        orpg::set_ $tgt hp $newhp
        putserv "PRIVMSG $chan :$nick casts $sname_disp on $tgt, restoring them to $newhp HP."
    } elseif {$type eq "hold"} {
        set m [orpg::get $nick monster]
        if {$m eq ""} {
            putserv "PRIVMSG $chan :$nick: there's nothing here to hold."
            return
        }
        orpg::set_ $nick mp [expr {[orpg::get $nick mp] - $cost}]
        set rounds [expr {int($power)}]
        orpg::set_ $nick monsterheld $rounds
        putserv "PRIVMSG $chan :$nick casts $sname_disp -- the [orpg::mname $m] is held fast and will not strike back for $rounds round(s)!"
    } elseif {$type eq "partyheal"} {
        orpg::set_ $nick mp [expr {[orpg::get $nick mp] - $cost}]
        set zone [orpg::get $nick zone]
        set healed {}
        foreach p [orpg::partymembers $nick] {
            if {![orpg::haschar $p]} { continue }
            if {[orpg::get $p zone] ne $zone} { continue }
            if {[orpg::getdef $p dead 0]} { continue }
            set amt [expr {int($power * (1.0 + 0.4 * ([orpg::tier $nick] - 1)))}]
            set newhp [expr {min([orpg::maxhp $p], [orpg::get $p hp] + $amt)}]
            orpg::set_ $p hp $newhp
            lappend healed "[orpg::dispname $p]:$newhp"
        }
        putserv "PRIVMSG $chan :$nick casts $sname_disp, washing the party in healing light! [join $healed {, }]"
    }
}

#############################################################################
# QUESTS
#############################################################################

# Quests carry no tier field of their own -- only desc/monster/count/xp/gold.
# This buckets every quest by its target monster's level, using the exact
# same "one tier per 5 levels, capped at 10" formula orpg::tier applies to
# characters, so quest tier lines up with the tier a character of that
# level would be. A monster missing from mtemplates (shouldn't happen, but
# quests and mtemplates are hand-maintained in separate arrays) sorts into
# tier 0 and is called out rather than silently mis-tiered.
proc orpg::quest_tier {qid} {
    variable quests
    variable mtemplates
    if {![info exists quests($qid)]} { return 0 }
    set mon [dict get $quests($qid) monster]
    if {![info exists mtemplates($mon)]} { return 0 }
    set lvl [dict get $mtemplates($mon) level]
    set t [expr {($lvl + 4) / 5}]
    if {$t < 1} { set t 1 }
    if {$t > 10} { set t 10 }
    return $t
}

# With no tier given: a one-line, one-page menu of every tier and how many
# quests it holds -- "!openrpg quest tiers" alone used to dump all 92
# quests across ~20 NOTICE lines in one shot, which is exactly the kind of
# wall of text the paged board (and this menu) exist to avoid.
# With a tier given: just that tier's quests, still by NOTICE since a full
# tier can still run past the server's line-length limit on its own.
proc orpg::quest_print_tiers {nick chan {tier ""}} {
    variable quests
    set ids [lsort -integer [array names quests]]
    if {[llength $ids] == 0} {
        putserv "PRIVMSG $chan :$nick: the quest board is empty."
        return
    }
    array set byTier {}
    foreach id $ids {
        lappend byTier([orpg::quest_tier $id]) $id
    }
    if {$tier eq ""} {
        set parts {}
        for {set t 1} {$t <= 10} {incr t} {
            set cnt [expr {[info exists byTier($t)] ? [llength $byTier($t)] : 0}]
            lappend parts "Tier $t ($cnt)"
        }
        if {[info exists byTier(0)]} {
            lappend parts "Untiered ([llength $byTier(0)])"
        }
        putserv "NOTICE $nick :[join $parts {  |  }]. !openrpg quest tiers <N> to see that tier's quests."
        return
    }
    if {![string is integer -strict $tier] || $tier < 0 || $tier > 10} {
        putserv "PRIVMSG $chan :$nick: tier must be 1-10. Usage: !openrpg quest tiers \[<tier>\]"
        return
    }
    if {![info exists byTier($tier)]} {
        putserv "PRIVMSG $chan :$nick: no quests in tier $tier."
        return
    }
    set parts {}
    foreach id $byTier($tier) {
        set q $quests($id)
        lappend parts "\002#$id\002 [dict get $q desc] (kill [dict get $q count] [orpg::mname [dict get $q monster]], [dict get $q xp]xp/[dict get $q gold]g)"
    }
    set label [expr {$tier == 0 ? "Untiered (unknown monster)" : "Tier $tier"}]
    putserv "NOTICE $nick :$label quests ([llength $parts] total):"
    foreach line [orpg::chunk_lines "" $parts "  |  "] {
        putserv "NOTICE $nick :$line"
    }
}

proc orpg::cmd_quest {nick uhost hand chan text} {
    variable quests
    if {![orpg::channel_allowed $chan]} { return }
    set targs [regexp -all -inline {\S+} $text]
    if {[string tolower [lindex $targs 0]] eq "tiers"} {
        orpg::quest_print_tiers $nick $chan [lindex $targs 1]
        return
    }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first. !openrpg create <race> <class>"; return }
    set active [orpg::get $nick quest]
    if {$active ne ""} {
        set q $quests($active)
        putserv "PRIVMSG $chan :$nick: active quest #$active - [dict get $q desc] ([orpg::get $nick questprogress]/[dict get $q count] [orpg::mname [dict get $q monster]] slain). Reward: [dict get $q xp] XP, [dict get $q gold] gold."
        return
    }
    # The board is 90+ quests. Joined into one PRIVMSG it ran to several
    # thousand characters, so the server truncated it after roughly the first
    # four entries and the rest of the board was simply unreachable -- you
    # could not see, let alone accept, most of the quests in the game. It is
    # now paged, and sent by NOTICE so a full page never floods the channel.
    set ids [lsort -integer [array names quests]]
    set total [llength $ids]
    if {$total == 0} {
        putserv "PRIVMSG $chan :$nick: the quest board is empty."
        return
    }
    set per 20
    set pages [expr {($total + $per - 1) / $per}]
    set page [string trim $text]
    if {![string is integer -strict $page]} { set page 1 }
    if {$page < 1} { set page 1 }
    if {$page > $pages} { set page $pages }
    set start [expr {($page - 1) * $per}]
    set list {}
    foreach id [lrange $ids $start [expr {$start + $per - 1}]] {
        set q $quests($id)
        lappend list "#$id: [dict get $q desc] (kill [dict get $q count] [orpg::mname [dict get $q monster]], reward [dict get $q xp]xp/[dict get $q gold]g)"
    }
    putserv "NOTICE $nick :Quest board -- page $page of $pages ($total quests). !openrpg questaccept <id> to take one."
    foreach line [orpg::chunk_lines "" $list "  |  "] {
        putserv "NOTICE $nick :$line"
    }
    if {$pages > 1} {
        putserv "NOTICE $nick :Next page: !openrpg quest [expr {$page < $pages ? $page + 1 : 1}]"
    }
    putserv "PRIVMSG $chan :$nick: quest board page $page/$pages sent to you by notice."
}

proc orpg::cmd_questaccept {nick uhost hand chan text} {
    variable quests
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first. !openrpg create <race> <class>"; return }
    if {[orpg::get $nick quest] ne ""} {
        putserv "PRIVMSG $chan :$nick: you already have an active quest."
        return
    }
    set id [string trim $text]
    if {![info exists quests($id)]} {
        putserv "PRIVMSG $chan :$nick: no such quest."
        return
    }
    orpg::set_ $nick quest $id
    orpg::set_ $nick questprogress 0
    putserv "PRIVMSG $chan :$nick accepts quest #$id: [dict get $quests($id) desc]"
}

proc orpg::cmd_questturnin {nick uhost hand chan text} {
    variable quests
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first. !openrpg create <race> <class>"; return }
    if {[orpg::get $nick zone] ne "town"} {
        putserv "PRIVMSG $chan :$nick: you must be in town to turn in a quest."
        return
    }
    set id [orpg::get $nick quest]
    if {$id eq ""} {
        putserv "PRIVMSG $chan :$nick: you don't have an active quest."
        return
    }
    set q $quests($id)
    if {[orpg::get $nick questprogress] < [dict get $q count]} {
        putserv "PRIVMSG $chan :$nick: quest not yet complete."
        return
    }
    orpg::set_ $nick xp [expr {[orpg::get $nick xp] + [dict get $q xp]}]
    orpg::set_ $nick gold [expr {[orpg::get $nick gold] + [dict get $q gold]}]
    orpg::set_ $nick quest {}
    orpg::set_ $nick questprogress 0
    orpg::set_ $nick quests_done [expr {[orpg::get $nick quests_done] + 1}]
    putserv "PRIVMSG $chan :$nick turns in the quest and receives [dict get $q xp] XP and [dict get $q gold] gold!"
    orpg::checklevel $nick $chan
}

#############################################################################
# PARTY
#############################################################################

#############################################################################
# HIRELINGS (CPU allies for boss fights)
#############################################################################

# Hirelings are CPU-controlled allies you recruit in town for gold. They
# never carry or keep gear -- their combat stats are fixed by tier/quality
# alone, nothing they "loot" ever sticks to them -- and they automatically
# add an extra swing every time their owner attacks or casts, in both
# regular dungeon trash fights and persistent boss fights.
#
# Two categories, priced and statted by tier (1-10, matching the character
# tier system -- one tier every 5 levels):
#   cpu - a single flat-quality mercenary per tier. Cheaper, solid but
#         unremarkable -- roughly what a same-tier player's hireling-less
#         ally would look like.
#   npc - hand-picked, pre-saved specialists per tier, levelled ~2-3 above
#         the tier's level band. Two quality bands: "decent" (better than
#         the tier's cpu, priced accordingly) and "superb" (far better than
#         the best cpu at that tier -- the top hireling money can buy).
proc orpg::hirelingtiers {} {
    set out [dict create]
    for {set t 1} {$t <= 10} {incr t} {
        set lvl [expr {$t * 5}]
        dict set out cpu:$t [list "Tier $t Mercenary (lvl [expr {$lvl+2}])" [expr {150 + $t*180}] [expr {8 + $t*7}]  [expr {3 + $t*3}]]
        dict set out npc_decent:$t [list "Tier $t Sellsword (lvl [expr {$lvl+2}])" [expr {400 + $t*400}] [expr {10 + $t*9}] [expr {4 + $t*4}]]
        dict set out npc_superb:$t [list "Tier $t Champion (lvl [expr {$lvl+3}])" [expr {1200 + $t*900}] [expr {14 + $t*13}] [expr {6 + $t*6}]]
    }
    return $out
}

proc orpg::cmd_hireling {nick uhost hand chan text} {
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first. !openrpg create <race> <class>"; return }
    set args [regexp -all -inline {\S+} $text]
    set sub [string tolower [lindex $args 0]]
    set tiers [orpg::hirelingtiers]
    switch -- $sub {
        status {
            set h [orpg::get $nick hireling]
            if {$h eq ""} {
                putserv "PRIVMSG $chan :$nick: no hireling. !openrpg hireling shop to browse, or hire <cpu|npc> <tier 1-10> \[decent|superb\] in town."
            } else {
                putserv "PRIVMSG $chan :$nick's hireling: [dict get $h name] (atk [dict get $h atk] / def [dict get $h def]) -- counts as an extra party member for boss party-size checks."
            }
        }
        dismiss {
            orpg::set_ $nick hireling ""
            putserv "PRIVMSG $chan :$nick dismisses their hireling."
                }
        shop {
            set have_tier [orpg::tier $nick]
            set rows {}
            for {set t 1} {$t <= $have_tier} {incr t} {
                lassign [dict get $tiers cpu:$t] cname cprice catk cdef
                lassign [dict get $tiers npc_decent:$t] dname dprice datk ddef
                lassign [dict get $tiers npc_superb:$t] sname sprice satk sdef
                lappend rows "T$t: cpu $cname atk$catk/def$cdef ${cprice}g | npc decent $dname atk$datk/def$ddef ${dprice}g | npc superb $sname atk$satk/def$sdef ${sprice}g"
            }
            # One row is ~145 chars, so a tier-10 player's shop was ~1450 --
            # roughly three quarters of it never reached the channel.
            putserv "PRIVMSG $chan :$nick: hireling shop (up to your Tier $have_tier):"
            foreach line [orpg::chunk_lines "" $rows "  ||  "] {
                putserv "PRIVMSG $chan :$line"
            }
        }
        hire {
            if {[orpg::get $nick zone] ne "town"} {
                putserv "PRIVMSG $chan :$nick: you must be in town to hire someone."
                return
            }
            set cat [string tolower [lindex $args 1]]
            set tier [lindex $args 2]
            set quality [string tolower [lindex $args 3]]
            if {$cat ni {cpu npc} || ![string is integer -strict $tier] || $tier < 1 || $tier > 10} {
                putserv "PRIVMSG $chan :Usage: !openrpg hireling hire <cpu|npc> <tier 1-10> \[decent|superb\]  -- see !openrpg hireling shop"
                return
            }
            if {$tier > [orpg::tier $nick]} {
                putserv "PRIVMSG $chan :$nick: you're only Tier [orpg::tier $nick] -- you can't hire a Tier $tier ally yet."
                return
            }
            if {$cat eq "cpu"} {
                set key cpu:$tier
            } else {
                if {$quality eq ""} { set quality decent }
                if {$quality ni {decent superb}} {
                    putserv "PRIVMSG $chan :Usage: !openrpg hireling hire npc <tier 1-10> <decent|superb>"
                    return
                }
                set key npc_${quality}:$tier
            }
            if {![dict exists $tiers $key]} {
                putserv "PRIVMSG $chan :$nick: no such hireling. See !openrpg hireling shop."
                return
            }
            lassign [dict get $tiers $key] name price atk def
            if {[orpg::get $nick gold] < $price} {
                putserv "PRIVMSG $chan :$nick: hiring $name costs $price gold (you have [orpg::get $nick gold])."
                return
            }
            orpg::set_ $nick gold [expr {[orpg::get $nick gold] - $price}]
            orpg::set_ $nick hireling [dict create name $name atk $atk def $def]
            putserv "PRIVMSG $chan :$nick hires $name for $price gold! They fight alongside you in dungeons and count toward a boss's party-size requirement."
                }
        default {
            putserv "PRIVMSG $chan :Usage: !openrpg hireling shop | hire <cpu|npc> <tier 1-10> \[decent|superb\] | status | dismiss"
        }
    }
}

proc orpg::cmd_party {nick uhost hand chan text} {
    variable party
    variable invites
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first."; return }
    set args [regexp -all -inline {\S+} $text]
    set sub [string tolower [lindex $args 0]]
    # nkey is this player's normalized array key. party/invites are keyed
    # and valued entirely in normalized form (see orpg::key) so that
    # "Alice" and "alice" always resolve to the same membership regardless
    # of which case is typed in any given command.
    set nkey [orpg::key $nick]
    switch -- $sub {
        invite {
            set target [lindex $args 1]
            if {$target eq "" || ![orpg::haschar $target]} {
                putserv "PRIVMSG $chan :Usage: !openrpg party invite <nick>"
                return
            }
            set tkey [orpg::key $target]
            if {$tkey eq $nkey} {
                putserv "PRIVMSG $chan :$nick: you can't invite yourself."
                return
            }
            set invites($tkey) [dict create from $nkey at [clock seconds]]
            if {![info exists party($nkey)]} { set party($nkey) $nkey }
            putserv "PRIVMSG $chan :$nick invites [orpg::dispname $target] to join their party! [orpg::dispname $target]: type !openrpg party accept to join. (expires in [expr {$::orpg::invite_ttl / 60}] min)"
        }
        accept {
            if {![info exists invites($nkey)]} {
                putserv "PRIVMSG $chan :$nick: you have no pending party invite."
                return
            }
            set inv $invites($nkey)
            unset invites($nkey)
            if {[clock seconds] - [dict get $inv at] > $::orpg::invite_ttl} {
                putserv "PRIVMSG $chan :$nick: that party invite expired. Ask for a new one."
                return
            }
            set leader [orpg::partyleader [dict get $inv from]]
            set party($nkey) $leader
            putserv "PRIVMSG $chan :$nick joins [orpg::dispname $leader]'s party!"
                }
        leave {
            # Bug fix: leaving as the leader used to just unset the leader's
            # own entry, leaving every follower still pointing at a leader
            # who was no longer in the party (an orphaned party). Leaving as
            # the leader now disbands the whole party; leaving as a regular
            # follower just removes that one member as before.
            if {[orpg::partyleader $nkey] eq $nkey} {
                set disbanded 0
                foreach n [array names party] {
                    if {$party($n) eq $nkey} { unset party($n); incr disbanded }
                }
                if {$disbanded} {
                    putserv "PRIVMSG $chan :$nick disbands the party."
                } else {
                    putserv "PRIVMSG $chan :$nick: you're not in a party."
                }
            } else {
                if {[info exists party($nkey)]} { unset party($nkey) }
                putserv "PRIVMSG $chan :$nick leaves the party."
            }
                }
        list {
            set members [orpg::partymembers $nkey]
            if {[llength $members] <= 1} {
                putserv "PRIVMSG $chan :$nick: you're not in a party."
            } else {
                set dispmembers {}
                foreach m $members { lappend dispmembers [orpg::dispname $m] }
                putserv "PRIVMSG $chan :Party (leader: [orpg::dispname [orpg::partyleader $nkey]]): [join $dispmembers {, }]"
            }
        }
        default {
            putserv "PRIVMSG $chan :Usage: !openrpg party <invite <nick>|accept|leave|list>"
        }
    }
}

#############################################################################
# PVP DUELS
#############################################################################

proc orpg::cmd_duel {nick uhost hand chan text} {
    variable duelreq
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::toggle_on pvp]} { putserv "PRIVMSG $chan :$nick: PvP is currently disabled by the game admins."; return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first."; return }
    set target [string trim $text]
    if {$target eq "" || [orpg::key $target] eq [orpg::key $nick] || ![orpg::haschar $target]} {
        putserv "PRIVMSG $chan :Usage: !openrpg duel <nick>"
        return
    }
    if {[orpg::get $nick zone] ne [orpg::get $target zone]} {
        putserv "PRIVMSG $chan :$nick: [orpg::dispname $target] must be in your zone to duel."
        return
    }
    # duelreq is keyed by the normalized target nick, same reasoning as
    # party/invites -- see orpg::key -- so it doesn't matter which casing of
    # the target's nick the challenger happened to type.
    set duelreq([orpg::key $target]) [dict create from $nick at [clock seconds]]
    putserv "PRIVMSG $chan :$nick challenges [orpg::dispname $target] to a duel! [orpg::dispname $target]: type !openrpg acceptduel to fight. (expires in [expr {$::orpg::duel_ttl / 60}] min)"
}

proc orpg::cmd_acceptduel {nick uhost hand chan text} {
    variable duelreq
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::toggle_on pvp]} { putserv "PRIVMSG $chan :$nick: PvP is currently disabled by the game admins."; return }
    set nkey [orpg::key $nick]
    if {![info exists duelreq($nkey)]} {
        putserv "PRIVMSG $chan :$nick: you have no pending duel challenge."
        return
    }
    set req $duelreq($nkey)
    unset duelreq($nkey)
    if {[clock seconds] - [dict get $req at] > $::orpg::duel_ttl} {
        putserv "PRIVMSG $chan :$nick: that duel challenge expired. Ask for a new one."
        return
    }
    set opp [dict get $req from]
    if {![orpg::haschar $opp]} { return }

    set p1 $nick
    set p2 $opp
    set hp1 [orpg::maxhp $p1]
    set hp2 [orpg::maxhp $p2]
    set log {}
    set round 0
    while {$round < 20} {
        incr round
        set dmg1 [expr {max(1, [orpg::playeratk $p1] - [orpg::playerdef $p2] + int(rand()*5) - 2)}]
        set hp2 [expr {$hp2 - $dmg1}]
        lappend log "$p1 hits $p2 for $dmg1."
        if {$hp2 <= 0} { break }
        set dmg2 [expr {max(1, [orpg::playeratk $p2] - [orpg::playerdef $p1] + int(rand()*5) - 2)}]
        set hp1 [expr {$hp1 - $dmg2}]
        lappend log "$p2 hits $p1 for $dmg2."
        if {$hp1 <= 0} { break }
    }
    # Up to 40 blow-by-blow entries; as one message the server truncated most
    # of the duel, including the decisive rounds at the end.
    foreach line [orpg::chunk_lines "" $log " "] {
        putserv "PRIVMSG $chan :$line"
    }

    if {$hp1 <= 0 && $hp2 <= 0} {
        putserv "PRIVMSG $chan :Both combatants collapse! The duel is a draw."
    } elseif {$hp2 <= 0} {
        set take [expr {int([orpg::get $p2 gold] * 0.1)}]
        orpg::set_ $p2 gold [expr {[orpg::get $p2 gold] - $take}]
        orpg::set_ $p1 gold [expr {[orpg::get $p1 gold] + $take}]
        orpg::set_ $p1 xp [expr {[orpg::get $p1 xp] + 20}]
        orpg::set_ $p2 xp [expr {[orpg::get $p2 xp] + 5}]
        orpg::set_ $p1 pvpwins [expr {[orpg::get $p1 pvpwins] + 1}]
        orpg::set_ $p2 pvplosses [expr {[orpg::get $p2 pvplosses] + 1}]
        putserv "PRIVMSG $chan :\002$p1 wins the duel!\002 $p1 takes $take gold from $p2 and gains 20 XP. $p2 gains 5 XP for the effort."
        orpg::checklevel $p1 $chan
        orpg::checklevel $p2 $chan
    } else {
        set take [expr {int([orpg::get $p1 gold] * 0.1)}]
        orpg::set_ $p1 gold [expr {[orpg::get $p1 gold] - $take}]
        orpg::set_ $p2 gold [expr {[orpg::get $p2 gold] + $take}]
        orpg::set_ $p2 xp [expr {[orpg::get $p2 xp] + 20}]
        orpg::set_ $p1 xp [expr {[orpg::get $p1 xp] + 5}]
        orpg::set_ $p2 pvpwins [expr {[orpg::get $p2 pvpwins] + 1}]
        orpg::set_ $p1 pvplosses [expr {[orpg::get $p1 pvplosses] + 1}]
        putserv "PRIVMSG $chan :\002$p2 wins the duel!\002 $p2 takes $take gold from $p1 and gains 20 XP. $p1 gains 5 XP for the effort."
        orpg::checklevel $p1 $chan
        orpg::checklevel $p2 $chan
    }
    orpg::set_ $p1 hp [orpg::maxhp $p1]
    orpg::set_ $p2 hp [orpg::maxhp $p2]
}

#############################################################################
# DUNGEONS / RAIDS / GEAR FORGING
#############################################################################

proc orpg::gearlevel {nick item} {
    if {![orpg::haschar $nick]} { return 0 }
    set ups [orpg::get $nick upgrades]
    if {[dict exists $ups $item]} { return [dict get $ups $item] }
    return 0
}

proc orpg::cmd_upgrade {nick uhost hand chan text} {
    variable items
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first. !openrpg create <race> <class>"; return }
    set item [string tolower [string trim $text]]
    if {$item eq "" || ![info exists items($item)] || [dict get $items($item) type] ni {weapon armor trinket hat}} {
        putserv "PRIVMSG $chan :Usage: !openrpg upgrade <weapon|armor|trinket|hat>  (maximum +[orpg::gearcap]: +1 is +[orpg::gearpct 1]%, +2 +[orpg::gearpct 2]%, +3 +[orpg::gearpct 3]%, +4 +[orpg::gearpct 4]%, +5 +[orpg::gearpct 5]%)"
        return
    }
    set inv [orpg::get $nick inventory]
    if {$item ne [orpg::get $nick weapon] && $item ne [orpg::get $nick armor] \
            && $item ne [orpg::get $nick trinket] && $item ne [orpg::get $nick hat] \
            && [lsearch -exact $inv $item] < 0} {
        putserv "PRIVMSG $chan :$nick: you must own or equip that gear."
        return
    }
    set up [orpg::gearlevel $nick $item]
    if {$up >= [orpg::gearcap]} {
        putserv "PRIVMSG $chan :$nick: $item is already +[orpg::gearcap] (maxed, +[orpg::gearpct [orpg::gearcap]]%)."
        return
    }
    # Cosmetic/default gear cannot be forged.  Upgrades are deliberately a
    # major gold sink: each level costs more than the previous one and the
    # price scales with the original value of the gear.
    if {$item in {fists rags}} {
        putserv "PRIVMSG $chan :$nick: basic fists/rags cannot be upgraded."
        return
    }
    set baseprice [dict get $items($item) price]
    set cost [expr {max(100, int($baseprice * (1.50 + ($up * 0.75))))}]
    set next [expr {$up + 1}]
    if {[orpg::get $nick gold] < $cost} {
        putserv "PRIVMSG $chan :$nick: forging $item to +[expr {$up+1}] costs $cost gold."
        return
    }
    orpg::set_ $nick gold [expr {[orpg::get $nick gold] - $cost}]
    set ups [orpg::get $nick upgrades]
    dict set ups $item [expr {$up + 1}]
    orpg::set_ $nick upgrades $ups
    if {$next >= [orpg::gearcap]} {
        set tail "That is the cap -- $item is fully forged."
    } else {
        set tail "Next upgrade will cost more."
    }
    putserv "PRIVMSG $chan :$nick's $item is reforged to +$next! (+[orpg::gearpct $next]% stat increase over base) Cost: $cost gold. $tail"
}

proc orpg::cmd_gear {nick uhost hand chan text} {
    variable items
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first. !openrpg create <race> <class>"; return }
    set w [orpg::get $nick weapon]
    set a [orpg::get $nick armor]
    set t [orpg::get $nick trinket]
    set h [orpg::get $nick hat]
    set tstr [expr {$t eq "" ? "none" : "$t +[orpg::gearlevel $nick $t] (power [orpg::trinketbonus $nick])"}]
    set hstr [expr {$h eq "" ? "none" : "$h +[orpg::gearlevel $nick $h] (armor [orpg::hatbonus $nick])"}]
    putserv "PRIVMSG $chan :$nick gear -- Weapon: $w +[orpg::gearlevel $nick $w] (power [orpg::weaponbonus $nick]) | Armor: $a +[orpg::gearlevel $nick $a] (armor [orpg::armorbonus $nick]) | Trinket: $tstr | Hat: $hstr | Upgrade cap +[orpg::gearcap] (+[orpg::gearpct 1]/+[orpg::gearpct 2]/+[orpg::gearpct 3]/+[orpg::gearpct 4]/+[orpg::gearpct 5]%)."
}

# Single source of truth for which dungeons exist and what waits in them:
# {name hp level atk def xp gold minparty}, in ascending difficulty order.
# minparty is how many real players must be engaged with the boss before
# !openrpg boss attack/cast will land a hit -- the toughest bosses require a
# real party instead of being soloable, per design request.
#
# This used to be a local inside cmd_dungeon with the dungeon names ALSO
# hardcoded into a validation list, the "dungeon list" reply and the usage
# string -- four copies that had already drifted apart once (frostfire_labyrinth
# and titanfall_altar existed as zones with monsters and quests but were absent
# from the other three, so entering either was rejected as an unknown dungeon).
# Everything now derives from this one dict so they cannot disagree again.
proc orpg::bossmap {} {
    return [dict create \
        goblin_warren   [list {Goblin Warchief}   250   5  18  6  600   280   1] \
        sunless_hollow  [list {Hollow Devourer}   450   10 24  9  1000  450   1] \
        ashen_ruins     [list {The Ashen Lord}    700   15 30  12 1600  750   1] \
        thundering_falls [list {Thunderfall Behemoth} 950 20 34 14 2100 1000  2] \
        crypt           [list {Forgotten Lich}    1200 24 38 16 2600  1200 1] \
        spider_den      [list Broodmother         1600 26 46 18 3200  1500 1] \
        infernal_keep   [list {Infernal Overlord} 2200 30 55 20 5000  2400 2] \
        frostfire_labyrinth [list {Ember Warlord} 2900 31 57 21 6500  3000 2] \
        blightmoor_asylum [list {The Blightmoor Warden} 3800 33 58 22 10000 5000 3] \
        emerald_sanctum [list {Emerald Dragon}    3200 36 65 24 8000  4000 2] \
        abyssal_rift    [list {Abyssal Titan}     5000 45 80 30 14000 7000 3] \
        titanfall_altar [list {The Worldbreaker King} 9500 52 100 39 26000 13000 4] \
        voidspire       [list {Devourer of Stars} 8000 55 95 38 22000 11000 4] \
        godslayer_bastion [list {The Godslayer} 12000 60 110 42 30000 15000 4] \
        rustwater_sewers   [list {Sewer Warlord}   340   7  21  7  820  380   1] \
        briar_hollow   [list {The Thornbound}   430   9  24  8  1050  480   1] \
        mossreach_grotto   [list {The Mossmaw}   560   12  27  10  1250  560   1] \
        drowned_cistern   [list {The Drowned King}   680   14  30  11  1520  680   2] \
        cinderfall_gorge   [list {Cinderfall Reaver}   850   17  33  13  1950  900   1] \
        blackspire_ruins   [list {The Blackspire Warden}   1020   19  36  14  2350  1080   2] \
        stormwatch_keep   [list {Stormwatch Sentinel}   1080   21  37  15  2400  1150   2] \
        gale_temple   [list {The Gale Prophet}   1280   23  40  16  2850  1350   2] \
        bonewrack_catacombs   [list {The Bonewrack Sovereign}   1380   25  41  17  3000  1400   1] \
        ashen_mausoleum   [list {The Ash Mourner}   1620   27  44  18  3500  1650   2] \
        obsidian_warcamp   [list {The Obsidian Warlord}   1900   28  50  19  4100  1950   2] \
        shrieking_fen   [list {The Fen Shrieker}   3350   32  58  21  8200  3900   2] \
        sunken_dragonhold   [list {Dragonhold Sentinel}   3700   38  70  26  9200  4600   2] \
        jade_bastion   [list {The Jade Emperor}   4300   40  75  28  10800  5400   3] \
        chaos_maw   [list {The Chaos Maw}   5800   47  85  32  16500  8200   3] \
        world_ender_scar   [list {The World-Ender's Shade}   6700   49  90  34  19000  9500   3] \
        eternity_throne   [list {The Eternity Claimant}   10500   57  105  40  28000  14000   4] \
    ]
}

# !openrpg dungeons -- the single command for everything dungeon-related:
# list (the tier-by-tier guide, 3-4 dungeons per tier, weakest to strongest,
# the last one in each tier being the "final" dungeon for that tier band --
# hardest fight, best gear), enter, status, and leave. Deliberately separate
# from !openrpghelp dungeons, which only covers the commands and never
# floods the channel with the tier list. Bare "!openrpg dungeons" (no
# subcommand) does NOT print the tier list -- only "!openrpg dungeons list"
# does, so a stray "!openrpg dungeons" doesn't dump 10 lines into the
# channel by accident.
#
# This used to be split across cmd_dungeon (enter/status/leave) and
# cmd_dungeons (list), which just meant two commands players had to
# remember for one feature -- merged here so "dungeons" is the only word
# to learn, with "dungeon" (singular) no longer bound to anything.
proc orpg::cmd_dungeons {nick uhost hand chan text} {
    variable raids
    variable savedgames
    if {![orpg::channel_allowed $chan]} { return }
    set args [regexp -all -inline {\S+} $text]
    set sub [string tolower [lindex $args 0]]

    # "list" is a static reference table -- it touches no character data,
    # so (like !openrpg spells <class>) it works with no character at all.
    # Every other subcommand (enter/status/leave) acts on your own
    # character and still needs one.
    if {$sub eq "list"} {
        foreach {tier entries} [::orpghelp::dungeon_tier_data] {
            set parts {}
            foreach e $entries {
                lassign $e name desc
                lappend parts "[string map {_ " "} $name] -- $desc"
            }
            putserv "PRIVMSG $chan :\002Tier ${tier} dungeons:\002 [join $parts { | }]"
        }
        putserv "PRIVMSG $chan :Use !openrpg dungeons enter <name> to enter one. The last dungeon listed in each tier is that tier's final dungeon -- the hardest fight and the best gear. Each dungeon has a level floor (roughly its boss's level minus 5) -- !openrpg dungeons enter refuses if you (or anyone you're bringing) are under it."
        return
    }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first. !openrpg create <race> <class>"; return }
    set bossmap [orpg::bossmap]

    if {$sub eq "status"} {
        set z [orpg::get $nick zone]
        if {[info exists raids($z)]} {
            set r $raids($z)
            set dispfighters {}
            foreach p [dict get $r players] { lappend dispfighters [orpg::dispname $p] }
            putserv "PRIVMSG $chan :Raid boss [dict get $r name] -- HP [dict get $r hp]/[dict get $r maxhp] | fighters: [join $dispfighters {, }]"
        } else {
            putserv "PRIVMSG $chan :$nick: no active dungeon boss here."
        }
        return
    }
    if {$sub eq "leave"} {
        if {[orpg::get $nick dungeon] eq ""} {
            putserv "PRIVMSG $chan :$nick: you're not in a dungeon."
            return
        }
        orpg::raid_leave $nick
        orpg::set_ $nick zone town
        # prevzone and monsterhp were left pointing at the dungeon and at the
        # abandoned monster's HP -- every other exit path (flee, death,
        # raid_suspend) clears both, and leaving them stale is how a "back
        # to town" ends up with town's prevzone still being a dungeon.
        orpg::set_ $nick prevzone town
        orpg::set_ $nick dungeon ""
        orpg::set_ $nick monster {}
        orpg::set_ $nick monsterhp 0
        putserv "PRIVMSG $chan :$nick escapes the dungeon and returns to town."
        return
    }
    if {$sub ne "enter"} {
        putserv "PRIVMSG $chan :Usage: !openrpg dungeons list | enter <name> | status | leave -- !openrpg dungeons list shows the tier-by-tier guide with every dungeon and its party requirement."
        return
    }
    if {![orpg::toggle_on dungeons]} {
        putserv "PRIVMSG $chan :$nick: dungeons are currently disabled by the game admins."
        return
    }
    # Bug fix: !openrpg move already blocks moving while mid-combat; !openrpg dungeons enter
    # was missing the same check, letting players sidestep an unfavorable
    # fight by ducking straight into a dungeon instead of using !openrpg flee.
    if {[orpg::get $nick monster] ne ""} {
        putserv "PRIVMSG $chan :$nick: you're in combat! !openrpg attack, !openrpg cast, or !openrpg flee first."
        return
    }
    set d [string tolower [lindex $args 1]]
    if {![dict exists $bossmap $d]} {
        putserv "PRIVMSG $chan :$nick: unknown dungeon. Try !openrpg dungeons list."
        return
    }
    set z $d
    # Hard level gate: a dungeon's boss is tuned around the level in
    # bossmap ($blvl below), so a party more than 5 levels under that is
    # not "risky", it's a guaranteed wipe with nothing to show for it
    # (weak trash still costs a real death, and 40 rounds against a boss
    # with a huge atk/def gap won't dent its HP at all). Below that floor,
    # !openrpg dungeons enter refuses outright instead of letting people
    # walk in and get ground down for nothing -- come back once you (and
    # anyone you're dragging in with you) are actually strong enough.
    lassign [dict get $bossmap $d] blvl_bname blvl_hp blvl_lvl blvl_atk blvl_def blvl_xp blvl_gold blvl_minparty
    set reqlvl [expr {max(1, $blvl_lvl - 5)}]
    if {[orpg::get $nick level] < $reqlvl} {
        putserv "PRIVMSG $chan :$nick: [string map {_ " "} $d] is built around level $blvl_lvl fighters -- you need to be at least level $reqlvl to enter (you're level [orpg::get $nick level]). Grind a lower dungeon or the open world first."
        return
    }
    # Party members enter together; non-party players can enter solo.
    set members [orpg::partymembers $nick]
    # A dead party member stays in town: dragging a 0 HP corpse into a
    # dungeon would strand them there (they can't act until they revive, and
    # reviving would then stand them up inside the dungeon, off the roster).
    set dropped {}
    set underleveled {}
    set entering {}
    foreach p $members {
        if {![orpg::haschar $p]} { continue }
        if {[orpg::getdef $p dead 0]} { lappend dropped [orpg::dispname $p]; continue }
        if {$p ne [orpg::key $nick] && [orpg::get $p level] < $reqlvl} {
            lappend underleveled "[orpg::dispname $p] (lvl [orpg::get $p level])"
            continue
        }
        lappend entering $p
    }
    set members $entering
    if {[llength $dropped] > 0} {
        putserv "PRIVMSG $chan :Left behind in town (dead -- !openrpg revive): [join $dropped {, }]"
    }
    if {[llength $underleveled] > 0} {
        putserv "PRIVMSG $chan :Left behind in town (too low level for [string map {_ " "} $d], need level $reqlvl): [join $underleveled {, }]"
    }
    foreach p $members {
        # Dragging a party member in from somewhere else has to drop them
        # from whatever raid they were standing in, or that roster keeps
        # them forever. Only for members actually coming from another zone:
        # re-entering the dungeon you are already in must not pull you off
        # this raid's roster (which, for a solo fighter, would free the raid
        # and respawn the boss at full HP on the very next line).
        if {[orpg::get $p zone] ne $z} { orpg::raid_leave $p }
        orpg::set_ $p zone $z
        orpg::set_ $p prevzone town
        orpg::set_ $p dungeon $z
        orpg::set_ $p monster {}
    }
    set resumed ""
    if {![info exists raids($z)]} {
        if {[info exists savedgames($z)]} {
            # This dungeon has a suspended fight parked in it -- pick the
            # boss back up exactly where idle_sweep left it rather than
            # spawning a fresh full-HP one. Suspending a raid is only worth
            # doing if it can be resumed; this is that half.
            set sg $savedgames($z)
            unset savedgames($z)
            dict set sg players {}
            dict set sg lastactive [clock seconds]
            set raids($z) $sg
            set resumed " \002Resuming the saved fight\002 -- [dict get $sg name] is still at [dict get $sg hp]/[dict get $sg maxhp] HP from the last attempt."
        } else {
            lassign [dict get $bossmap $d] bname hp lvl atk def xp gold minparty
            set raids($z) [dict create name $bname hp $hp maxhp $hp level $lvl atk $atk def $def xp $xp gold $gold players {} minparty $minparty lastactive [clock seconds]]
        }
    }
    set r $raids($z)
    set plist [dict get $r players]
    foreach p $members { if {[lsearch -exact $plist $p] < 0} { lappend plist $p } }
    dict set r players $plist
    dict set r lastactive [clock seconds]
    set raids($z) $r
    set minparty [expr {[dict exists $r minparty] ? [dict get $r minparty] : 1}]
    set warn ""
    if {$minparty > 1} {
        set warn " This boss requires a party of at least $minparty (real players + hirelings count) to fight."
    }
    set dispplist {}
    foreach p $plist { lappend dispplist [orpg::dispname $p] }
    putserv "PRIVMSG $chan :$nick enters the [string map {_ " "} $d]! [dict get $r name] awaits. Party: [join $dispplist {, }]. Use !openrpg boss attack or !openrpg boss cast <spell>.$warn$resumed"
}

proc orpg::cmd_boss {nick uhost hand chan text} {
    variable raids
    variable spells
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first. !openrpg create <race> <class>"; return }
    set z [orpg::get $nick zone]
    if {![info exists raids($z)]} {
        putserv "PRIVMSG $chan :$nick: there is no raid boss here."
        return
    }
    set r $raids($z)
    # Defense in depth alongside orpg::raid_leave: drop anyone whose own
    # zone field no longer matches this raid (stale roster entry from some
    # other exit path) before counting fighters or splitting rewards.
    # Persisted immediately, for every action including status/unknown --
    # a departed player is dropped from the real roster the moment anyone
    # checks it, not just the next time someone attacks.
    set players {}
    foreach p [dict get $r players] {
        if {[orpg::haschar $p] && [orpg::get $p zone] eq $z} { lappend players $p }
    }
    dict set r players $players
    set raids($z) $r
    set args [regexp -all -inline {\S+} $text]
    set action [string tolower [lindex $args 0]]
    if {$action eq "status"} {
        # Checking status does not join the fight -- the roster shown here
        # is the real (now-pruned) one, but the caller is not added to it
        # just for looking.
        set dispfighters {}
        foreach p $players { lappend dispfighters [orpg::dispname $p] }
        putserv "PRIVMSG $chan :[dict get $r name] -- HP [dict get $r hp]/[dict get $r maxhp] | fighters: [join $dispfighters {, }]"
        return
    }
    if {$action ni {attack cast}} {
        putserv "PRIVMSG $chan :Usage: !openrpg boss attack | !openrpg boss cast <spell>"
        return
    }
    # Roster entries are normalized keys (orpg::key), so the membership
    # check and the append both have to use the caller's normalized key too
    # -- otherwise a nick already on the roster under its normalized form
    # would fail this lsearch on differing case and get appended a second
    # time, double-counting them for minparty and for the reward split.
    # Only a real attack/cast attempt joins the roster -- a status check
    # above never reaches here.
    set nkey [orpg::key $nick]
    if {[lsearch -exact $players $nkey] < 0} {
        lappend players $nkey
        dict set r players $players
        set raids($z) $r
    }
    if {![orpg::toggle_on dungeons]} {
        putserv "PRIVMSG $chan :$nick: dungeons are currently disabled by the game admins."
        return
    }
    # Party gate: some bosses (set via minparty at creation) cannot be
    # damaged by too small a group. Hirelings (cpu/npc) now count as an
    # extra party slot each, same as a real player, per design -- a duo who
    # both brought hirelings counts as a party of 4 for this check. Their
    # gear is never a factor either way since hirelings can't carry gear.
    set minparty [expr {[dict exists $r minparty] ? [dict get $r minparty] : 1}]
    set effective 0
    foreach p $players {
        incr effective
        if {[orpg::haschar $p] && [orpg::get $p hireling] ne ""} { incr effective }
    }
    if {$effective < $minparty} {
        putserv "PRIVMSG $chan :$nick: [dict get $r name] is too powerful to fight alone -- rally a party of $minparty (real players + hirelings count) first (currently $effective/$minparty here). Use !openrpg party invite or !openrpg hireling hire."
        set raids($z) $r
        return
    }
    # From here on this is a real swing at the boss, so the raid counts as
    # active -- stamped on the local $r, which every branch below writes
    # back to raids($z). This is what keeps a fight that is actually being
    # fought out of orpg::idle_sweep's hands.
    dict set r lastactive [clock seconds]
    if {$action eq "attack"} {
        set dmg [expr {max(1, [orpg::playeratk $nick] - [dict get $r def] + int(rand()*7) - 2)}]
    } else {
        set sname [string tolower [lindex $args 1]]
        if {$sname eq "" || ![info exists spells($sname)]} {
            putserv "PRIVMSG $chan :$nick: unknown spell."
            return
        }
        set sp $spells($sname)
        set class [orpg::get $nick class]
        if {[dict get $sp class] ne $class} { putserv "PRIVMSG $chan :$nick: your class cannot cast that."; return }
        set need_tier [expr {[dict exists $sp tier] ? [dict get $sp tier] : 1}]
        if {[orpg::tier $nick] < $need_tier} {
            putserv "PRIVMSG $chan :$nick: [dict get $sp name] unlocks at Tier $need_tier (level [expr {$need_tier * 5}])."
            return
        }
        if {[dict get $sp type] ne "dmg"} {
            putserv "PRIVMSG $chan :$nick: only damage abilities can be used against a boss -- use !openrpg cast for heals/buffs outside the fight."
            return
        }
        set cost [dict get $sp cost]
        if {[orpg::get $nick mp] < $cost} { putserv "PRIVMSG $chan :$nick: not enough mana."; return }
        orpg::set_ $nick mp [expr {[orpg::get $nick mp] - $cost}]
        set stat [orpg::get $nick [orpg::caststat $class]]
        set mult [orpg::spellmult $class]
        # Bolt-scaling spells (every class's primary tier-0 cantrip) fire
        # one bolt per tier against a boss too, each rolled and summed into
        # the single strike below.
        set bolts 1
        if {[dict exists $sp scales_bolts] && [dict get $sp scales_bolts]} { set bolts [orpg::tier $nick] }
        set dmg 0
        for {set __b 0} {$__b < $bolts} {incr __b} {
            incr dmg [expr {max(1, int($stat * [dict get $sp power] * $mult) + [orpg::racepassive $nick magic] + [orpg::magicbonus $nick] - [dict get $r def] + int(rand()*7))}]
        }
        if {$bolts > 1} {
            putserv "PRIVMSG $chan :$nick unleashes [dict get $sp name] -- $bolts bolts!"
        }
    }
    dict set r hp [expr {[dict get $r hp] - $dmg}]
    putserv "PRIVMSG $chan :$nick strikes [dict get $r name] for $dmg damage! \[[dict get $r name] HP: [expr {max(0,[dict get $r hp])}]/[dict get $r maxhp]\]"
    # Hireling auto-swing: a recruited CPU ally piles on extra damage every
    # time its owner attacks/casts. Purely additive -- never counts toward
    # the minparty real-player gate above.
    set hire [orpg::get $nick hireling]
    if {$hire ne ""} {
        set hdmg [expr {max(1, [dict get $hire atk] - [dict get $r def] + int(rand()*5) - 1)}]
        dict set r hp [expr {[dict get $r hp] - $hdmg}]
        putserv "PRIVMSG $chan :[dict get $hire name] (${nick}'s hireling) strikes [dict get $r name] for $hdmg damage! \[[dict get $r name] HP: [expr {max(0,[dict get $r hp])}]/[dict get $r maxhp]\]"
    }
    if {[dict get $r hp] <= 0} {
        set xp [dict get $r xp]
        set gold [dict get $r gold]
        putserv "PRIVMSG $chan :\002[dict get $r name] has been defeated!\002 The party shares $xp XP and $gold gold."
        foreach p $players {
            if {![orpg::haschar $p]} { continue }
            # $p is the roster's normalized nick key -- use the player's own
            # registered casing for every message printed about them below.
            set pd [orpg::dispname $p]
            set share [expr {max(1, int($xp / max(1,[llength $players])))}]
            set gshare [expr {max(1, int($gold / max(1,[llength $players])))}]
            orpg::set_ $p xp [expr {[orpg::get $p xp] + $share}]
            orpg::set_ $p gold [expr {[orpg::get $p gold] + $gshare}]
            orpg::checklevel $p $chan
            putserv "PRIVMSG $chan :$pd receives $share XP and $gshare gold from the raid."
            # Chance for boss loot, tiered by dungeon so the entry-level
            # crypt/spider_den can't roll the same top-end gear as the
            # abyssal_rift/voidspire finale. Dungeon gear is the best
            # farmable gear in the game; abyssal_rift/voidspire raid-boss
            # gear is best-in-slot. Odds are intentionally generous -- a
            # handful of clears should get most people a piece, not weeks
            # of grinding -- with the two raid bosses also carrying a small
            # separate chance at a best-in-slot relic on top of the normal roll.
            set lootmap [dict create \
                goblin_warren   {rusty_dagger short_sword leather_armor wooden_shield} \
                sunless_hollow  {iron_sword anglers_spear steel_armor riverscale_armor} \
                ashen_ruins     {battle_axe quarrymans_pick chainmail} \
                thundering_falls {enchanted_staff mythril_blade chainmail mithril_armor} \
                crypt           {moonsteel_sword runeblade chainmail mithril_armor} \
                spider_den      {runeblade shadowfang mithril_armor runic_plate} \
                infernal_keep   {shadowfang stormcaller_staff runic_plate shadowweave} \
                frostfire_labyrinth {shadowfang stormcaller_staff runic_plate shadowweave} \
                blightmoor_asylum {dragon_lance void_scythe dragonlord_plate celestial_raiment} \
                emerald_sanctum {dawnbringer demon_reaper shadowweave phoenix_mail} \
                abyssal_rift    {dragon_lance void_scythe dragonlord_plate celestial_raiment abyssal_plate} \
                titanfall_altar {worldender voidsoul_plate astral_relic crown_of_the_void} \
                voidspire       {worldender voidsoul_plate astral_relic crown_of_the_void} \
                godslayer_bastion {godslayer_blade aegis_of_the_fallen wraithbound_cloak eternity_shard} \
            ]
            set bislootmap [dict create \
                blightmoor_asylum {celestial_raiment} \
                abyssal_rift    {abyssal_plate} \
                voidspire       {crown_of_the_void worldender} \
                godslayer_bastion {godslayer_blade aegis_of_the_fallen} \
            ]
            # Base drop chance 0.55, +0.05 per required party size (bosses
            # gated behind bigger minparty reward the extra coordination
            # with slightly better odds). Farmable in a few runs, not rare.
            set dropchance [expr {0.55 + (0.05 * $minparty)}]
            if {rand() < $dropchance} {
                set drops [expr {[dict exists $lootmap $z] ? [dict get $lootmap $z] : {moonsteel_sword chainmail}}]
                set drop [lindex $drops [expr {int(rand()*[llength $drops])}]]
                set inv [orpg::get $p inventory]; lappend inv $drop; orpg::set_ $p inventory $inv
                putserv "PRIVMSG $chan :$pd finds boss loot: $drop!"
            }
            if {[dict exists $bislootmap $z] && rand() < 0.12} {
                set bidrops [dict get $bislootmap $z]
                set bidrop [lindex $bidrops [expr {int(rand()*[llength $bidrops])}]]
                set inv [orpg::get $p inventory]; lappend inv $bidrop; orpg::set_ $p inventory $inv
                putserv "PRIVMSG $chan :\002$pd finds a legendary relic: $bidrop!\002"
            }
            # The dungeon's own gear set, rolled per participant. Done
            # before they are teleported out, since set_drop_roll resolves
            # which set to roll from the player's current zone.
            orpg::set_drop_roll $p $chan boss
            orpg::set_ $p dungeon ""
            orpg::set_ $p zone town
        }
        unset raids($z)
    } else {
        # BUG FIX (severe, state corruption): this round's damage and pruned
        # roster must be committed to raids($z) BEFORE any death handling.
        # handle_death calls raid_leave, which edits raids($z) in place and
        # unsets it entirely when the last fighter drops. Writing our stale
        # local $r back afterwards silently undid that -- it put the dead
        # player back on the roster, and if they were the last one it
        # resurrected the whole raid entry that raid_leave had just freed,
        # recreating exactly the orphaned-raid leak raid_leave exists to
        # prevent. Commit first, then let the death path own the array.
        set raids($z) $r
        set live {}
        foreach p $players {
            if {[orpg::haschar $p] && [orpg::get $p hp] > 0} { lappend live $p }
        }
        if {[llength $live] > 0} {
            set target [lindex $live [expr {int(rand()*[llength $live])}]]
            set tdef [orpg::playerdef $target]
            set thire [orpg::get $target hireling]
            if {$thire ne ""} { set tdef [expr {$tdef + [dict get $thire def]}] }
            set bdmg [expr {max(1, [dict get $r atk] - $tdef + int(rand()*7) - 2)}]
            set nhp [expr {[orpg::get $target hp] - $bdmg}]
            orpg::set_ $target hp $nhp
            set targetd [orpg::dispname $target]
            putserv "PRIVMSG $chan :[dict get $r name] retaliates against $targetd for $bdmg damage! ($targetd [expr {max(0,$nhp)}]/[orpg::maxhp $target] HP)"
            if {$nhp <= 0} {
                orpg::handle_death $target $chan
            } else {
                orpg::maybe_autoheal $target $chan
            }
        }
    }
}

#############################################################################
# FOREST ADVENTURES / LIVE EVENTS
#############################################################################

proc orpg::cmd_adventure {nick uhost hand chan text} {
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first. !openrpg create <race> <class>"; return }
    set z [orpg::get $nick zone]
    if {[lsearch -exact {darkwood darkwood_deep haunted_grove whispering_woods fairy_glade faerie_ring} $z] < 0} {
        putserv "PRIVMSG $chan :$nick: adventure events only happen in enchanted forests."
        return
    }
    if {[orpg::get $nick monster] ne ""} { putserv "PRIVMSG $chan :$nick: finish your current fight first."; return }
    set roll [expr {int(rand()*6)}]
    if {$roll == 3 && ![orpg::toggle_on encounters]} {
        # Encounters are toggled off world-wide -- reroll to a non-combat event.
        set roll [lindex {0 1 2 4 5} [expr {int(rand()*5)}]]
    }
    switch -- $roll {
        0 { set gain [expr {20 + int(rand()*80)}]; orpg::set_ $nick gold [expr {[orpg::get $nick gold] + $gain}]; putserv "PRIVMSG $chan :The trees part, revealing an old treasure chest. $nick finds $gain gold!" }
        1 { set xp [expr {40 + int(rand()*100)}]; orpg::set_ $nick xp [expr {[orpg::get $nick xp] + $xp}]; putserv "PRIVMSG $chan :A wandering spirit teaches $nick a forgotten lesson. +$xp XP."; orpg::checklevel $nick $chan }
        2 { putserv "PRIVMSG $chan :A dryad offers $nick a riddle. The forest seems to remember your name." }
        3 { set m [lindex {dire_wolf dryad thorn_beast pixie faerie_drake} [expr {int(rand()*5)}]]; orpg::set_ $nick monster $m; variable mtemplates; orpg::set_ $nick monsterhp [dict get $mtemplates($m) hp]; putserv "PRIVMSG $chan :An ambush! A [orpg::mname $m] leaps from the foliage. Fight with !openrpg attack!" }
        4 { set heal [expr {10 + int(rand()*30)}]; orpg::set_ $nick hp [expr {min([orpg::maxhp $nick],[orpg::get $nick hp] + $heal)}]; putserv "PRIVMSG $chan :A moonlit spring restores $nick for $heal HP." }
        5 { putserv "PRIVMSG $chan :You discover a hidden trail deeper into the wilds. Something powerful is watching from the trees." }
    }
}

#############################################################################
# AUTOMATION: autoheal toggle, autofight, autodungeon
#############################################################################

proc orpg::cmd_autoheal {nick uhost hand chan text} {
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first."; return }
    set state [string tolower [string trim $text]]
    if {$state ni {on off}} {
        set now [expr {[orpg::getdef $nick autoheal 0] ? {on} : {off}}]
        putserv "PRIVMSG $chan :$nick: autoheal is currently $now. Usage: !openrpg autoheal <on|off> -- when on, dropping below 40% HP mid-fight automatically casts your best available heal spell or uses your best heal potion/kit before the monster's next swing."
        return
    }
    orpg::set_ $nick autoheal [expr {$state eq "on" ? 1 : 0}]
    putserv "PRIVMSG $chan :$nick sets autoheal to $state."
}

# Repeatedly swings at the player's current monster (same math as
# !openrpg attack, autoheal check included) until it dies, the player dies,
# or a round cap is hit -- the cap exists purely so a runaway loop can never
# spam the channel forever if something about a fight goes sideways.
proc orpg::autofight_loop {nick chan {cap 30}} {
    variable mtemplates
    for {set i 0} {$i < $cap} {incr i} {
        if {![orpg::haschar $nick]} { return }
        if {[orpg::getdef $nick dead 0]} { return }
        set m [orpg::get $nick monster]
        if {$m eq ""} { return }
        set mdef [dict get $mtemplates($m) def]
        set pdmg [expr {max(1, [orpg::playeratk $nick] - $mdef + int(rand()*5) - 2)}]
        set crit [expr {5 + [orpg::racepassive $nick crit] + [orpg::setbonus $nick crit]}]
        if {int(rand()*100) < $crit} { set pdmg [expr {$pdmg * 2}]; putserv "PRIVMSG $chan :CRITICAL HIT! $nick strikes with devastating force!" }
        orpg::resolve_round $nick $chan $pdmg $nick
    }
}

proc orpg::cmd_autofight {nick uhost hand chan text} {
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first."; return }
    if {[orpg::get $nick monster] eq ""} {
        putserv "PRIVMSG $chan :$nick: there's nothing here to fight. Try !openrpg move or !openrpg hunt first."
        return
    }
    putserv "PRIVMSG $chan :$nick engages autofight!"
    orpg::autofight_loop $nick $chan
    if {[orpg::haschar $nick] && ![orpg::getdef $nick dead 0] && [orpg::get $nick monster] ne ""} {
        putserv "PRIVMSG $chan :$nick: autofight stopped (round cap hit) -- the [orpg::mname [orpg::get $nick monster]] is still standing. !openrpg autofight again to keep going."
    }
}

# Automates a full dungeon run for the caller (and whoever else is in their
# party, since orpg::cmd_dungeons already drags the whole party in
# together): enter, clear a batch of trash fights with autofight, then take
# a swing at the raid boss if one is up and the party meets its minparty
# gate. This drives only the caller's own actions each round (the same as
# if they'd typed every command by hand) -- other real players in the party
# still need their own !openrpg autofight/autodungeon or manual boss
# attacks to pull their own weight.
# Clears every trash encounter this dungeon has to throw at $nick (there
# are no separate "rooms" to walk between -- a dungeon zone is one room
# with a monster list and an encounter roll, same as any wild zone -- so
# "clear the room" means "keep hunting and autofighting until the roll
# stops handing you a fight or you die"). Trash always rolls this
# dungeon's own gear set at 16% a kill (orpg::set_drop_roll ... trash),
# so a long clear is exactly how that set gets farmed.
proc orpg::autodungeon_clear_trash {nick uhost hand chan {cap 40}} {
    for {set encounter 0} {$encounter < $cap} {incr encounter} {
        if {[orpg::getdef $nick dead 0]} { return }
        if {[orpg::get $nick monster] eq ""} {
            orpg::cmd_hunt $nick $uhost $hand $chan ""
            # No monster after a hunt attempt means either the encounter
            # roll whiffed (retry -- there's more room to clear) or the
            # zone genuinely has nothing left to hunt/encounters are off
            # (bail, nothing more this pass can do).
            if {[orpg::get $nick monster] eq ""} {
                if {![orpg::toggle_on encounters]} { break }
                continue
            }
        }
        orpg::autofight_loop $nick $chan
    }
}

# Fights the raid boss in $nick's current zone (if one is up) until it
# dies, $nick dies, the party doesn't meet the minparty gate, or a safety
# cap is hit. The boss always carries the dungeon's elite/legendary loot
# tables (lootmap/bislootmap in the boss-kill branch of orpg::cmd_boss,
# plus its own 45%-per-kill roll on the dungeon's normal gear set) --
# nothing extra to wire up here, just repeated !openrpg boss attack calls.
proc orpg::autodungeon_clear_boss {nick uhost hand chan z} {
    variable raids
    if {![info exists raids($z)]} { return }
    putserv "PRIVMSG $chan :$nick turns to face the raid boss."
    for {set i 0} {$i < 40} {incr i} {
        if {![info exists raids($z)]} { break }
        if {[orpg::getdef $nick dead 0]} { return }
        orpg::cmd_boss $nick $uhost $hand $chan "attack"
        if {![info exists raids($z)]} { break }
        # If the party isn't big enough yet, orpg::cmd_boss already printed
        # why and did no damage -- no point burning the rest of the cap
        # against a gate that isn't going anywhere this pass.
        if {[dict exists $raids($z) minparty]} {
            set eff 0
            foreach p [dict get $raids($z) players] {
                incr eff
                if {[orpg::haschar $p] && [orpg::get $p hireling] ne ""} { incr eff }
            }
            if {$eff < [dict get $raids($z) minparty]} { break }
        }
    }
}

proc orpg::cmd_autodungeon {nick uhost hand chan text} {
    variable raids
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first."; return }
    set args [regexp -all -inline {\S+} $text]
    set d [string tolower [lindex $args 0]]
    if {$d eq ""} {
        putserv "PRIVMSG $chan :Usage: !openrpg autodungeon <name> \[passes\] -- clears every trash encounter in the dungeon (farming its gear set), then the boss if the party is big enough (farming its elite/legendary loot). \[passes\] repeats the whole clear-then-boss cycle back to back for a real farming session; default 3, max 10. See !openrpg dungeons list."
        return
    }
    set passes [lindex $args 1]
    if {![string is integer -strict $passes] || $passes < 1} { set passes 3 }
    if {$passes > 10} { set passes 10 }

    for {set pass 1} {$pass <= $passes} {incr pass} {
        if {[orpg::getdef $nick dead 0]} {
            putserv "PRIVMSG $chan :$nick: autodungeon stopped -- you died. !openrpg revive to get back up."
            return
        }
        if {[orpg::get $nick dungeon] eq "" || [orpg::get $nick zone] ne $d} {
            if {[orpg::get $nick monster] ne ""} {
                putserv "PRIVMSG $chan :$nick: finish your current fight (!openrpg autofight) before entering a dungeon."
                return
            }
            orpg::cmd_dungeons $nick $uhost $hand $chan "enter $d"
            if {[orpg::get $nick zone] ne $d} { return }
        }
        set z [orpg::get $nick zone]
        putserv "PRIVMSG $chan :$nick starts autodungeon pass $pass/$passes -- clearing every trash encounter, then the boss if the party is ready."
        orpg::autodungeon_clear_trash $nick $uhost $hand $chan
        if {[orpg::getdef $nick dead 0]} {
            putserv "PRIVMSG $chan :$nick: autodungeon stopped -- you died. !openrpg revive to get back up."
            return
        }
        orpg::autodungeon_clear_boss $nick $uhost $hand $chan $z
        if {[orpg::getdef $nick dead 0]} {
            putserv "PRIVMSG $chan :$nick: autodungeon stopped -- you died. !openrpg revive to get back up."
            return
        }
    }
    putserv "PRIVMSG $chan :$nick: autodungeon finished $passes pass(es) of $d. !openrpg autodungeon $d <passes> to keep farming it, or !openrpg dungeons leave to head back to town."
}

# Simple BFS over zone exits -- same graph orpg::cmd_move already walks one
# step at a time. Returns a list of directions from $start to $dest, or {}
# if $start eq $dest (nothing to do) or no path exists.
proc orpg::path_to {start dest} {
    variable zones
    if {$start eq $dest} { return {} }
    if {![info exists zones($start)] || ![info exists zones($dest)]} { return {} }
    set visited [dict create $start 1]
    set queue [list [list $start {}]]
    while {[llength $queue] > 0} {
        set queue [lassign $queue cur]
        lassign $cur zone path
        if {![info exists zones($zone)]} { continue }
        foreach {dir nz} [dict get $zones($zone) exits] {
            if {[dict exists $visited $nz]} { continue }
            set npath [concat $path [list $dir]]
            if {$nz eq $dest} { return $npath }
            dict set visited $nz 1
            lappend queue [list $nz $npath]
        }
    }
    return {}
}

# Walks $nick toward $dest one step at a time via orpg::cmd_move, so any
# ambush encounter along the way fires exactly as it would if the player
# typed the moves themselves -- and is autofought before continuing, same
# as every other automation proc in this file. Returns 1 on arrival, 0 if
# it dies, gets stuck (no path), or hits the round cap first.
proc orpg::travel_to {nick uhost hand chan dest {cap 30}} {
    for {set i 0} {$i < $cap} {incr i} {
        if {![orpg::haschar $nick]} { return 0 }
        if {[orpg::getdef $nick dead 0]} { return 0 }
        set cur [orpg::get $nick zone]
        if {$cur eq $dest} { return 1 }
        if {[orpg::get $nick monster] ne ""} {
            orpg::autofight_loop $nick $chan
            if {[orpg::getdef $nick dead 0]} { return 0 }
            continue
        }
        set path [orpg::path_to $cur $dest]
        if {[llength $path] == 0} { return [expr {$cur eq $dest}] }
        orpg::cmd_move $nick $uhost $hand $chan [lindex $path 0]
    }
    return [expr {[orpg::haschar $nick] && [orpg::get $nick zone] eq $dest}]
}

# Picks the lowest-id quest whose target monster appears in $zone's
# monster list. Deterministic (same board every time), and never proposes
# a quest you'd have to travel to accept in the first place.
proc orpg::autoquest_pick {zone} {
    variable quests
    variable zones
    if {![info exists zones($zone)]} { return "" }
    set mlist [dict get $zones($zone) monsters]
    foreach id [lsort -integer [array names quests]] {
        if {[lsearch -exact $mlist [dict get $quests($id) monster]] >= 0} {
            return $id
        }
    }
    return ""
}

# !openrpg autoquest [count] -- hands-off questing. If you have no active
# quest, auto-accepts the lowest-id board quest whose monster lives in
# your current zone (same board !openrpg quest reads from -- nothing new
# is invented), hunts/autofights that monster to completion, paths itself
# back to town (reusing orpg::cmd_move so encounters along the way still
# trigger and get autofought normally), and turns the quest in. Stops and
# says what to do next if nothing here matches a quest or the monster
# runs out before the quest is done, rather than looping forever or
# wandering off hunting something you never asked for.
proc orpg::cmd_autoquest {nick uhost hand chan text} {
    variable quests
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first."; return }

    set count [string trim $text]
    if {![string is integer -strict $count] || $count < 1} { set count 1 }
    if {$count > 5} { set count 5 }

    for {set n 1} {$n <= $count} {incr n} {
        if {[orpg::getdef $nick dead 0]} {
            putserv "PRIVMSG $chan :$nick: autoquest stopped -- you died. !openrpg revive to get back up."
            return
        }
        # Finish off whatever's currently in front of you before touching
        # quest state -- same courtesy autodungeon extends.
        if {[orpg::get $nick monster] ne ""} {
            orpg::autofight_loop $nick $chan
            if {[orpg::getdef $nick dead 0]} {
                putserv "PRIVMSG $chan :$nick: autoquest stopped -- you died. !openrpg revive to get back up."
                return
            }
        }

        set qid [orpg::get $nick quest]
        if {$qid eq ""} {
            set qid [orpg::autoquest_pick [orpg::get $nick zone]]
            if {$qid eq ""} {
                putserv "PRIVMSG $chan :$nick: no quest on the board matches anything in this zone. !openrpg move somewhere else and try again, or !openrpg quest to browse and accept one by hand."
                return
            }
            orpg::set_ $nick quest $qid
            orpg::set_ $nick questprogress 0
            putserv "PRIVMSG $chan :$nick auto-accepts quest #$qid: [dict get $quests($qid) desc]"
        }
        set q $quests($qid)
        set mon [dict get $q monster]
        set need [dict get $q count]

        # "Clear the room" for this quest's monster, same pattern as
        # autodungeon_clear_trash: hunt, autofight, repeat, capped so an
        # empty or toggled-off zone can't spin forever.
        for {set i 0} {$i < 60} {incr i} {
            if {[orpg::getdef $nick dead 0]} { break }
            if {[orpg::get $nick questprogress] >= $need} { break }
            if {[orpg::get $nick monster] eq ""} {
                orpg::cmd_hunt $nick $uhost $hand $chan ""
                if {[orpg::get $nick monster] eq ""} { break }
            }
            orpg::autofight_loop $nick $chan
        }

        if {[orpg::getdef $nick dead 0]} {
            putserv "PRIVMSG $chan :$nick: autoquest stopped -- you died. !openrpg revive to get back up."
            return
        }
        if {[orpg::get $nick questprogress] < $need} {
            putserv "PRIVMSG $chan :$nick: autoquest paused on #$qid ([orpg::get $nick questprogress]/$need [orpg::mname $mon]) -- ran out of them here. !openrpg move to hunt elsewhere, then !openrpg autoquest again."
            return
        }

        if {[orpg::get $nick zone] ne "town"} {
            if {![orpg::travel_to $nick $uhost $hand $chan town]} {
                putserv "PRIVMSG $chan :$nick: quest #$qid is complete but I couldn't path back to town on my own -- !openrpg move there and !openrpg questturnin."
                return
            }
        }
        orpg::cmd_questturnin $nick $uhost $hand $chan ""
    }
    putserv "PRIVMSG $chan :$nick: autoquest finished $count quest(s). !openrpg autoquest <count> to keep going."
}

#############################################################################
# INVENTORY / SHOP
#############################################################################

proc orpg::cmd_stats {nick uhost hand chan text} {
    if {![orpg::channel_allowed $chan]} { return }
    # !openrpg stats [nickname] -- with no argument, shows your own stats;
    # given a nickname, shows that player's stats instead (public info,
    # same as !openrpg whoami on someone else).
    set who [string trim $text]
    if {$who eq ""} { set who $nick }
    if {![orpg::haschar $who]} {
        if {$who eq $nick} {
            putserv "PRIVMSG $chan :$nick: you need a character first."
        } else {
            putserv "PRIVMSG $chan :$nick: no character found for '[orpg::sanitize $who]'."
        }
        return
    }
    # Canonicalize to the looked-up player's own registered casing so the
    # output line below reads correctly regardless of how it was typed.
    set who [orpg::dispname $who]
    set race [orpg::get $who race]
    set class [orpg::get $who class]
    set lvl [orpg::get $who level]
    set tier [orpg::tier $who]
    set xp [orpg::get $who xp]
    set need [orpg::xpneeded $lvl]
    set hp [orpg::get $who hp]
    set mhp [orpg::maxhp $who]
    set mp [orpg::get $who mp]
    set mmp [orpg::maxmp $who]
    set gold [orpg::get $who gold]
    set deadtag [expr {[orpg::getdef $who dead 0] ? " | \002DEAD\002 (!openrpg revive, [orpg::revivecost $who]g)" : ""}]
    putserv "PRIVMSG $chan :$who the $race $class | Lvl $lvl/50 (Tier $tier/10, XP $xp/$need) | HP $hp/$mhp | MP $mp/$mmp | Gold $gold | PvP [orpg::get $who pvpwins]W/[orpg::get $who pvplosses]L | Deaths [orpg::get $who deaths] | STR [orpg::get $who str] DEX [orpg::get $who dex] CON [orpg::get $who con] INT [orpg::get $who int] WIS [orpg::get $who wis] | Weapon: [orpg::get $who weapon] +[orpg::gearlevel $who [orpg::get $who weapon]] | Armor: [orpg::get $who armor] +[orpg::gearlevel $who [orpg::get $who armor]]$deadtag"
}

proc orpg::cmd_inv {nick uhost hand chan text} {
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first. !openrpg create <race> <class>"; return }
    set inv [orpg::get $nick inventory]
    if {[llength $inv] == 0} {
        putserv "PRIVMSG $chan :$nick: your inventory is empty."
    } else {
        # Inventories grow without limit (boss loot, shop buys), so this has
        # to be able to run past one message.
        foreach line [orpg::chunk_lines "$nick's inventory: " $inv ", "] {
            putserv "PRIVMSG $chan :$line"
        }
    }
}

proc orpg::cmd_equip {nick uhost hand chan text} {
    variable items
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first. !openrpg create <race> <class>"; return }
    set item [string tolower [string trim $text]]
    set inv [orpg::get $nick inventory]
    if {$item eq "" || ![info exists items($item)] || [lsearch -exact $inv $item] < 0} {
        putserv "PRIVMSG $chan :$nick: you don't have that item."
        return
    }
    set type [dict get $items($item) type]
    if {$type ni {weapon armor trinket hat}} {
        putserv "PRIVMSG $chan :$nick: that isn't equippable."
        return
    }
    set slot [dict get $items($item) slot]
    set old [orpg::get $nick $slot]
    set inv [lreplace $inv [lsearch -exact $inv $item] [lsearch -exact $inv $item]]
    if {$old ne "" && $old ni {fists rags}} { lappend inv $old }
    orpg::set_ $nick $slot $item
    orpg::set_ $nick inventory $inv
    putserv "PRIVMSG $chan :$nick equips $item."
}

proc orpg::cmd_use {nick uhost hand chan text} {
    variable items
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first. !openrpg create <race> <class>"; return }
    set item [string tolower [string trim $text]]
    set inv [orpg::get $nick inventory]
    if {$item eq "" || ![info exists items($item)] || [lsearch -exact $inv $item] < 0} {
        putserv "PRIVMSG $chan :$nick: you don't have that item."
        return
    }
    set itype [dict get $items($item) type]
    if {$itype ni {potion kit}} {
        putserv "PRIVMSG $chan :$nick: that item can't be used directly."
        return
    }
    set effect [dict get $items($item) effect]
    set amount [dict get $items($item) amount]
    set verb [expr {$itype eq "kit" ? "uses" : "drinks"}]
    set label [string map {_ " "} $item]
    if {$effect eq "heal"} {
        set hp [expr {min([orpg::maxhp $nick], [orpg::get $nick hp] + $amount)}]
        orpg::set_ $nick hp $hp
        putserv "PRIVMSG $chan :$nick $verb a $label, healing to $hp HP."
    } elseif {$effect eq "healparty"} {
        # Party-wide "Heal All" kits: every party member in the same zone,
        # dead or fled players excluded, restored by $amount HP each.
        set zone [orpg::get $nick zone]
        set healed {}
        foreach p [orpg::partymembers $nick] {
            if {![orpg::haschar $p]} { continue }
            if {[orpg::get $p zone] ne $zone} { continue }
            if {[orpg::getdef $p dead 0]} { continue }
            set php [expr {min([orpg::maxhp $p], [orpg::get $p hp] + $amount)}]
            orpg::set_ $p hp $php
            lappend healed "[orpg::dispname $p]:$php"
        }
        putserv "PRIVMSG $chan :$nick $verb a $label, healing the whole party! [join $healed {, }]"
    } else {
        set mp [expr {min([orpg::maxmp $nick], [orpg::get $nick mp] + $amount)}]
        orpg::set_ $nick mp $mp
        putserv "PRIVMSG $chan :$nick $verb a $label, restoring to $mp MP."
    }
    set idx [lsearch -exact $inv $item]
    orpg::set_ $nick inventory [lreplace $inv $idx $idx]
}

proc orpg::cmd_shop {nick uhost hand chan text} {
    variable items
    variable shopstock
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first. !openrpg create <race> <class>"; return }
    if {[orpg::get $nick zone] ne "town"} { putserv "PRIVMSG $chan :$nick: there's no shop here. Go to town."; return }
    set list {}
    foreach i $shopstock { lappend list "$i:[dict get $items($i) price]g" }
    # ~50 items ran well past the single-message limit and the tail was being
    # cut off by the server, so most of the stock list was invisible.
    foreach line [orpg::chunk_lines "Shop stock -- " $list ", "] {
        putserv "PRIVMSG $chan :$line"
    }
    putserv "PRIVMSG $chan :(!openrpg buy <item> / !openrpg sell <item>)"
}

proc orpg::cmd_buy {nick uhost hand chan text} {
    variable items
    variable shopstock
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first. !openrpg create <race> <class>"; return }
    if {[orpg::get $nick zone] ne "town"} { putserv "PRIVMSG $chan :$nick: you must be in town to buy."; return }
    set item [string tolower [string trim $text]]
    if {$item eq "" || $item ni $shopstock} {
        putserv "PRIVMSG $chan :$nick: that's not for sale here."
        return
    }
    set price [dict get $items($item) price]
    if {[orpg::get $nick gold] < $price} {
        putserv "PRIVMSG $chan :$nick: you can't afford that (need $price gold)."
        return
    }
    orpg::set_ $nick gold [expr {[orpg::get $nick gold] - $price}]
    set inv [orpg::get $nick inventory]
    lappend inv $item
    orpg::set_ $nick inventory $inv
    putserv "PRIVMSG $chan :$nick buys $item for $price gold."
}

proc orpg::cmd_sell {nick uhost hand chan text} {
    variable items
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first. !openrpg create <race> <class>"; return }
    if {[orpg::get $nick zone] ne "town"} { putserv "PRIVMSG $chan :$nick: you must be in town to sell."; return }
    set item [string tolower [string trim $text]]
    set inv [orpg::get $nick inventory]
    set idx [lsearch -exact $inv $item]
    if {$idx < 0 || ![info exists items($item)]} {
        putserv "PRIVMSG $chan :$nick: you don't have that item."
        return
    }
    set price [expr {[dict get $items($item) price] / 2}]
    set inv [lreplace $inv $idx $idx]
    orpg::set_ $nick inventory $inv
    orpg::set_ $nick gold [expr {[orpg::get $nick gold] + $price}]
    # Upgrade levels are keyed by item name, not by a specific copy, and were
    # left behind when the item was sold: buy the same item back at base price
    # and it was still +3, for free, forever. Selling the last copy you own
    # now drops the forge level with it (and stops the upgrades dict growing
    # without bound as gear is churned through the shop).
    set ups [orpg::get $nick upgrades]
    if {[dict exists $ups $item] && [lsearch -exact $inv $item] < 0} {
        set stillworn 0
        foreach slot {weapon armor trinket hat} {
            if {[orpg::get $nick $slot] eq $item} { set stillworn 1; break }
        }
        if {!$stillworn} {
            dict unset ups $item
            orpg::set_ $nick upgrades $ups
        }
    }
    putserv "PRIVMSG $chan :$nick sells $item for $price gold."
}

proc orpg::cmd_rest {nick uhost hand chan text} {
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first. !openrpg create <race> <class>"; return }
    if {[orpg::get $nick zone] ne "town"} { putserv "PRIVMSG $chan :$nick: you can only rest safely in town."; return }
    orpg::set_ $nick hp [orpg::maxhp $nick]
    orpg::set_ $nick mp [orpg::maxmp $nick]
    putserv "PRIVMSG $chan :$nick rests and recovers to full HP/MP."
}

proc orpg::cmd_whoami {nick uhost hand chan text} {
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: no character yet."; return }
    putserv "PRIVMSG $chan :$nick is a level [orpg::get $nick level] [orpg::get $nick race] [orpg::get $nick class]."
}

proc orpg::cmd_save {nick uhost hand chan text} {
    if {![orpg::channel_allowed $chan]} { return }
    set arg [string tolower [lindex [split [string trim $text]] 0]]
    switch -- $arg {
        options -
        opts {
            putserv "PRIVMSG $chan :$nick: save options -- \002auto\002 (every 15 min, always on), \002lifecycle\002 (before rehash/restart/die, always on), \002now\002 (anyone with a character can force an immediate save)."
            putserv "PRIVMSG $chan :$nick: there is no per-player save -- creating/updating a character is only durable in memory until the next auto/lifecycle/now save runs."
        }
        now {
            if {![orpg::haschar $nick]} {
                putserv "PRIVMSG $chan :$nick: you need a character first -- try !openrpg create <race> <class>."
                return
            }
            # Each save rewrites the whole database, and any player can ask:
            # at most one forced save a minute, bot-wide.
            variable last_forced_save
            if {![info exists last_forced_save]} { set last_forced_save 0 }
            set wait [expr {60 - ([clock seconds] - $last_forced_save)}]
            if {$wait > 0 && $wait <= 60} {
                putserv "PRIVMSG $chan :$nick: a save was just forced -- try again in $wait second(s)."
                return
            }
            set last_forced_save [clock seconds]
            if {[orpg::save]} {
                putserv "PRIVMSG $chan :$nick forced an immediate save."
            } else {
                putserv "PRIVMSG $chan :$nick: save failed -- check the bot log."
            }
        }
        default {
            putserv "PRIVMSG $chan :$nick: game data saves automatically every 15 minutes and immediately before rehash, restart, or die. Try !openrpg save options for the full policy, or !openrpg save now to force it right this second."
        }
    }
}

# !openrpg games -- what is currently parked. Shows both halves of the
# picture on purpose: the raids that are live right now (and how long since
# anyone hit them, so you can see one about to time out), and the ones
# already suspended and waiting to be resumed. A saved game is resumed
# simply by entering that dungeon again; there is no separate load command,
# because a dungeon can only ever hold one fight at a time anyway.
# !openrpg hunt -- pick a fight with this zone's trash.
#
# Dungeon zones each define a monster list (crypt has skeletons, crypt
# guardians and wraiths, and so on) that nothing could ever spawn: entering
# a dungeon clears your monster, no exit leads INTO a dungeon so the
# move-encounter roll never fires there, and the boss is a separate system.
# Every one of those monsters was unreachable, and with gear sets dropping
# from trash there has to be trash to kill. hunt spawns one from whatever
# zone you are standing in -- dungeon or open world, anywhere unsafe with a
# monster list -- so a dungeon can actually be farmed.
proc orpg::cmd_hunt {nick uhost hand chan text} {
    variable zones
    variable mtemplates
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first."; return }
    if {![orpg::toggle_on encounters]} {
        putserv "PRIVMSG $chan :$nick: encounters are currently disabled by the game admins."
        return
    }
    if {[orpg::get $nick monster] ne ""} {
        putserv "PRIVMSG $chan :$nick: you're already fighting a [orpg::mname [orpg::get $nick monster]]."
        return
    }
    set zone [orpg::get $nick zone]
    if {![info exists zones($zone)]} { return }
    set zd $zones($zone)
    if {[dict get $zd safe]} {
        putserv "PRIVMSG $chan :$nick: nothing to hunt here -- this place is safe. Try !openrpg move somewhere wilder, or !openrpg dungeons enter <name>."
        return
    }
    set mlist [dict get $zd monsters]
    if {[llength $mlist] == 0} {
        putserv "PRIVMSG $chan :$nick: nothing lives here to hunt."
        return
    }
    set m [lindex $mlist [expr {int(rand() * [llength $mlist])}]]
    if {![info exists mtemplates($m)]} { return }
    orpg::set_ $nick monster $m
    orpg::set_ $nick monsterhp [dict get $mtemplates($m) hp]
    putserv "PRIVMSG $chan :$nick goes hunting and flushes out a [orpg::mname $m]! (\002!openrpg attack\002, \002!openrpg cast\002, or \002!openrpg flee\002)"
}

# !openrpg set -- gear-set collection progress and what is currently active.
proc orpg::cmd_set {nick uhost hand chan text} {
    variable gearsets
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::haschar $nick]} { putserv "PRIVMSG $chan :$nick: you need a character first."; return }

    set worn [orpg::set_worn_counts $nick]
    set arg [string tolower [string trim $text]]

    # With no argument: everything you have any progress on, plus whatever
    # is active right now.
    if {$arg eq ""} {
        set rows {}
        foreach sid [lsort [array names gearsets]] {
            set owned [orpg::set_owned_count $nick $sid]
            if {$owned == 0} { continue }
            set total [llength [dict get $gearsets($sid) pieces]]
            set eq [expr {[dict exists $worn $sid] ? [dict get $worn $sid] : 0}]
            set tag ""
            if {$eq >= 4} {
                set tag " \002\[4pc ACTIVE\]\002"
            } elseif {$eq >= 2} {
                set tag " \002\[2pc active\]\002"
            } elseif {$eq > 0} {
                set tag " ($eq equipped)"
            }
            lappend rows "[dict get $gearsets($sid) name]: $owned/$total owned$tag"
        }
        if {[llength $rows] == 0} {
            putserv "PRIVMSG $chan :$nick: no set pieces yet. Every dungeon drops its own four-piece set from both its trash (!openrpg hunt inside the dungeon) and its boss. !openrpg set <name> for one set's details."
            return
        }
        foreach line [orpg::chunk_lines "$nick's gear sets -- " $rows "  |  "] {
            putserv "PRIVMSG $chan :$line"
        }
        foreach stat {atk def hp mp magic crit} {
            set v [orpg::setbonus $nick $stat]
            if {$v != 0} { lappend active "$stat +$v" }
        }
        if {[info exists active]} {
            putserv "PRIVMSG $chan :Active set bonuses: [join $active {, }]."
        } else {
            putserv "PRIVMSG $chan :No set bonus active -- equip 2 pieces of the same set for its 2-piece bonus, or all 4 for the full one."
        }
        return
    }

    # With an argument: that one set in full, so you can see what is missing.
    set sid ""
    foreach s [array names gearsets] {
        if {[string equal -nocase $s $arg]
            || [string equal -nocase [dict get $gearsets($s) name] $arg]
            || [string equal -nocase [dict get $gearsets($s) dungeon] $arg]} { set sid $s; break }
    }
    if {$sid eq ""} {
        putserv "PRIVMSG $chan :$nick: no such set. Try a set name, its id, or the dungeon it drops in -- !openrpg set to see what you're collecting."
        return
    }
    set def $gearsets($sid)
    set inv [orpg::get $nick inventory]
    set wornlist {}
    foreach slot {weapon armor trinket hat} { lappend wornlist [orpg::get $nick $slot] }
    set parts {}
    foreach piece [dict get $def pieces] {
        if {[lsearch -exact $wornlist $piece] >= 0} {
            lappend parts "$piece (equipped)"
        } elseif {[lsearch -exact $inv $piece] >= 0} {
            lappend parts "$piece (in bag)"
        } else {
            lappend parts "$piece (missing)"
        }
    }
    set b2 {}
    dict for {k v} [dict get $def bonus2] { lappend b2 "$k +$v" }
    set b4 {}
    dict for {k v} [dict get $def bonus4] { lappend b4 "$k +$v" }
    putserv "PRIVMSG $chan :\002[dict get $def name]\002 -- drops in the [string map {_ " "} [dict get $def dungeon]] (trash and boss): [join $parts {, }]"
    putserv "PRIVMSG $chan :2 pieces: [join $b2 {, }] | all 4: [join $b4 {, }] (the 4-piece bonus replaces the 2-piece one, it is not added to it)."
}

proc orpg::cmd_games {nick uhost hand chan text} {
    variable raids
    variable savedgames
    variable idle_timeout
    if {![orpg::channel_allowed $chan]} { return }
    set now [clock seconds]

    set live {}
    foreach z [lsort [array names raids]] {
        set r $raids($z)
        set last [expr {[dict exists $r lastactive] ? [dict get $r lastactive] : 0}]
        set idle [expr {$last > 0 ? ($now - $last) : -1}]
        set idlestr [expr {$idle < 0 ? "unknown" : "[orpg::duration $idle] idle"}]
        set n [llength [dict get $r players]]
        lappend live "[string map {_ " "} $z]: [dict get $r name] [dict get $r hp]/[dict get $r maxhp] HP, $n fighter(s), $idlestr"
    }

    set saved {}
    foreach z [lsort [array names savedgames]] {
        set r $savedgames($z)
        set ago [expr {[dict exists $r saved_at] ? ($now - [dict get $r saved_at]) : -1}]
        set agostr [expr {$ago < 0 ? "unknown" : "[orpg::duration $ago] ago"}]
        set who {}
        foreach p [dict get $r players] { lappend who [orpg::dispname $p] }
        set wholist [expr {[llength $who] ? [join $who {, }] : "nobody recorded"}]
        lappend saved "[string map {_ " "} $z]: [dict get $r name] [dict get $r hp]/[dict get $r maxhp] HP, saved $agostr ($wholist)"
    }

    if {[llength $live] == 0 && [llength $saved] == 0} {
        putserv "PRIVMSG $chan :$nick: no dungeon fights are running and none are saved. Sessions are saved and set aside automatically after [expr {$idle_timeout / 60}] minutes of inactivity."
        return
    }
    if {[llength $live] > 0} {
        foreach line [orpg::chunk_lines "\002Running now:\002 " $live "  |  "] {
            putserv "PRIVMSG $chan :$line"
        }
    }
    if {[llength $saved] > 0} {
        foreach line [orpg::chunk_lines "\002Saved games:\002 " $saved "  |  "] {
            putserv "PRIVMSG $chan :$line"
        }
        putserv "PRIVMSG $chan :Enter a dungeon with a saved game and the fight picks up where it stopped -- the boss keeps the damage it had already taken."
    } else {
        putserv "PRIVMSG $chan :No saved games. A fight is saved and set aside after [expr {$idle_timeout / 60}] minutes with nobody hitting the boss."
    }
}

# Human-readable elapsed time for the listing above.
proc orpg::duration {secs} {
    if {![string is integer -strict $secs] || $secs < 0} { return "unknown" }
    if {$secs < 60} { return "${secs}s" }
    set mins [expr {$secs / 60}]
    if {$mins < 60} { return "${mins}m" }
    set hours [expr {$mins / 60}]
    set mins [expr {$mins % 60}]
    if {$hours < 24} { return "${hours}h${mins}m" }
    set days [expr {$hours / 24}]
    set hours [expr {$hours % 24}]
    return "${days}d${hours}h"
}

proc orpg::cmd_toggles {nick uhost hand chan text} {
    variable toggles
    variable settings
    if {![orpg::channel_allowed $chan]} { return }
    set list {}
    foreach name [lsort [array names toggles]] {
        lappend list "$name:[expr {$toggles($name) ? {on} : {off}}]"
    }
    putserv "PRIVMSG $chan :World toggles -- [join $list {, }]"
    set slist {}
    foreach name [lsort [array names settings]] {
        lappend slist "$name:$settings($name)"
    }
    putserv "PRIVMSG $chan :World settings -- [join $slist {, }] (change with !openrpg setting <name> <value>)"
}

proc orpg::cmd_toggle {nick uhost hand chan text} {
    variable toggles
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::isadmin $hand]} {
        putserv "PRIVMSG $chan :$nick: only a bot master can change world toggles. Try !openrpg toggles to view them."
        return
    }
    set args [regexp -all -inline {\S+} $text]
    set name [string tolower [lindex $args 0]]
    set state [string tolower [lindex $args 1]]
    if {$name eq "" || ![info exists toggles($name)]} {
        putserv "PRIVMSG $chan :Usage: !openrpg toggle <[join [lsort [array names toggles]] {|}]> <on|off>"
        return
    }
    if {$state ni {on off}} {
        putserv "PRIVMSG $chan :Usage: !openrpg toggle $name <on|off>"
        return
    }
    set toggles($name) [expr {$state eq "on" ? 1 : 0}]
    putserv "PRIVMSG $chan :$nick sets world toggle '$name' to $state."
}

proc orpg::cmd_setting {nick uhost hand chan text} {
    variable settings
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::isadmin $hand]} {
        putserv "PRIVMSG $chan :$nick: only a bot master can change world settings. Try !openrpg toggles to view them."
        return
    }
    set args [regexp -all -inline {\S+} $text]
    set name [string tolower [lindex $args 0]]
    set value [lindex $args 1]
    if {$name eq "" || ![info exists settings($name)]} {
        putserv "PRIVMSG $chan :Usage: !openrpg setting <[join [lsort [array names settings]] {|}]> <value>"
        return
    }
    if {$value eq "" || ![string is double -strict $value] || $value != $value} { ;# 2026-12 fix: Tcl's "string is double" accepts nan, and nan passes every < / > range check
        putserv "PRIVMSG $chan :Usage: !openrpg setting $name <value>  (e.g. !openrpg setting encounter_rate 35 for 35%, or 0.35)"
        return
    }
    # Accept either a 0-1 fraction or a 0-100 percentage for convenience.
    if {$value > 1} { set value [expr {$value / 100.0}] }
    if {$value < 0} { set value 0 }
    if {$value > 1} { set value 1 }
    set settings($name) $value
    orpg::save
    putserv "PRIVMSG $chan :$nick sets world setting '$name' to $value ([expr {round($value*100)}]%). Saved."
}

proc orpg::cmd_admin {nick uhost hand chan text} {
    variable players
    variable party
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::isadmin $hand]} {
        putserv "PRIVMSG $chan :$nick: admin commands are bot master/owner only."
        return
    }
    set args [regexp -all -inline {\S+} $text]
    set sub [string tolower [lindex $args 0]]
    switch -- $sub {
        delete -
        del -
        remove {
            set target [lindex $args 1]
            if {$target eq ""} {
                putserv "PRIVMSG $chan :Usage: !openrpg admin delete <nickname>"
                return
            }
            # Sanitize before echoing: $target is raw user input, and quoting
            # it back unfiltered is exactly the megaphone orpg::sanitize
            # exists to prevent (control bytes -> colour/CTCP, unbounded
            # length). Admin-only, but admin-only is not a filter.
            set safetarget [orpg::sanitize $target]
            set k [orpg::key $target]
            if {![info exists players($k)]} {
                putserv "PRIVMSG $chan :$nick: no character found for '$safetarget'."
                return
            }
            # Leak fix: a deleted character was left on every array that
            # indexes players by key. orpg::raid_leave has to run BEFORE the
            # record goes away, since it resolves the raid from the player's
            # own zone field -- and it is what frees a raid whose last
            # fighter just vanished. Without it the roster entry (and, if
            # they were the only member, the whole raid) sat in raids() and
            # in every save file until the next restart happened to run
            # normalize_raids over it.
            catch {orpg::raid_leave $target}
            unset players($k)
            # Pending invites/challenges to or from a deleted character are
            # dead weight too: the accept paths bail on the missing record,
            # so the entries would just sit out their TTL. Drop them now.
            variable invites
            variable duelreq
            catch {unset invites($k)}
            catch {unset duelreq($k)}
            foreach ik [array names invites] {
                if {[dict exists $invites($ik) from] && [dict get $invites($ik) from] eq $k} {
                    unset invites($ik)
                }
            }
            foreach dk [array names duelreq] {
                if {[dict exists $duelreq($dk) from]
                        && [orpg::key [dict get $duelreq($dk) from]] eq $k} {
                    unset duelreq($dk)
                }
            }
            # Also drop them out of the party table so a delete doesn't
            # leave a ghost entry other players' commands can stumble
            # over -- party($member) stores the member's leader key, so
            # remove $k as a member, and if $k WAS a leader, release
            # everyone who pointed to them back to themselves.
            if {[info exists party($k)]} { unset party($k) }
            foreach pk [array names party] {
                if {$party($pk) eq $k} { set party($pk) $pk }
            }
            orpg::save
            putserv "PRIVMSG $chan :$nick deleted the character for '$safetarget'. Saved immediately."
        }
        setgold {
            set target [lindex $args 1]
            set amount [lindex $args 2]
            if {$target eq "" || $amount eq ""} {
                putserv "PRIVMSG $chan :Usage: !openrpg admin setgold <nickname> <amount>"
                return
            }
            set safetarget [orpg::sanitize $target]
            set k [orpg::key $target]
            if {![info exists players($k)]} {
                putserv "PRIVMSG $chan :$nick: no character found for '$safetarget'."
                return
            }
            if {![string is integer -strict $amount] || $amount < 0} {
                putserv "PRIVMSG $chan :$nick: amount must be a non-negative integer."
                return
            }
            orpg::set_ $target gold $amount
            putserv "PRIVMSG $chan :$nick set $safetarget's gold to $amount."
        }
        default {
            putserv "PRIVMSG $chan :Usage: !openrpg admin delete <nickname> | !openrpg admin setgold <nickname> <amount>  (bot master/owner only)"
        }
    }
}

#############################################################################
# CHARACTER REFERENCE / LIVE WORLD EVENTS
#############################################################################

proc orpg::cmd_races {nick uhost hand chan text} {
    if {![orpg::channel_allowed $chan]} { return }
    putserv "PRIVMSG $chan :Races -- human: +1 all stats | orc: +STR/+CON, +damage | elf: +DEX/+INT, crit | dwarf: +CON, HP/def | halfling: +DEX, lucky crit | gnome: +INT/+DEX, mana/magic | tiefling: +INT/+WIS, magic | dragonborn: +STR/+CON, HP/damage | drow: +DEX/+INT, crit/magic | aasimar: +WIS/+CON, HP/mana/magic."
}
proc orpg::cmd_classes {nick uhost hand chan text} {
    if {![orpg::channel_allowed $chan]} { return }
    putserv "PRIVMSG $chan :Classes -- warrior: STR/CON | mage: INT/spells | rogue: DEX/crit | priest: WIS/healing | ranger: DEX/WIS | paladin: STR/CON/WIS | barbarian: heavy STR/CON | druid: WIS/nature magic | warlock: INT/WIS/dark magic | necromancer: INT/death magic."
}
# Every class's abilities, one line per tier.
#
# Takes an optional class name: "!openrpg spells druid" shows the druid list
# whether or not you are one, and works with no character at all, so you can
# read a class's kit before committing to it at creation. With no argument
# it shows your own class and marks what you have not unlocked yet.
proc orpg::cmd_spells {nick uhost hand chan text} {
    variable spells
    if {![orpg::channel_allowed $chan]} { return }

    set arg [string tolower [string trim $text]]
    set classes {warrior mage rogue priest ranger paladin barbarian druid warlock necromancer}
    if {$arg ne ""} {
        if {$arg ni $classes} {
            putserv "PRIVMSG $chan :$nick: no such class. Choose: [join $classes {, }] -- or just !openrpg spells for your own."
            return
        }
        set class $arg
        # Viewing another class: nothing is "locked" relative to you, so
        # show the whole kit with its unlock levels instead.
        set have_tier 0
        set own 0
    } elseif {![orpg::haschar $nick]} {
        # No character and no class named: rather than blocking, show a
        # generic overview of what's available so anyone -- character or
        # not -- can browse before committing. Naming a class (above)
        # already works with no character; this covers the bare command.
        putserv "PRIVMSG $chan :$nick: classes: [join $classes {, }]. Use !openrpg spells <class> to see a class's full kit (e.g. !openrpg spells druid), or !openrpg create <race> <class> to start your own."
        return
    } else {
        set class [orpg::get $nick class]
        set have_tier [orpg::tier $nick]
        set own 1
    }

    if {$own} {
        putserv "PRIVMSG $chan :$nick's \002$class\002 abilities -- Tier $have_tier/10 unlocked (two per tier, one tier every 5 levels, plus 2 cantrips from level 1 -- 22 spells total):"
    } else {
        putserv "PRIVMSG $chan :\002$class\002 abilities -- two per tier, one tier every 5 levels, plus 2 cantrips from level 1 -- 22 spells total:"
    }
    set shown 0
    set cnames {}
    foreach key [lsort [array names spells]] {
        set sp $spells($key)
        if {[dict get $sp class] ne $class} { continue }
        set stier [expr {[dict exists $sp tier] ? [dict get $sp tier] : 1}]
        if {$stier != 0} { continue }
        set label [dict get $sp name]
        set type [dict get $sp type]
        set costtag [expr {$type eq "buff" ? "passive" : "[dict get $sp cost]mp"}]
        set scaletag [expr {([dict exists $sp scales_bolts] && [dict get $sp scales_bolts]) ? ($own ? " -- scales with tier (Tier $have_tier)" : " -- scales with tier") : ""}]
        if {$type eq "buff"} {
            lappend cnames "$label \[$type\] ($key, $costtag) -- always on"
        } else {
            lappend cnames "$label \[$type\] ($key, $costtag)$scaletag"
        }
    }
    if {[llength $cnames] > 0} {
        incr shown
        foreach line [orpg::chunk_lines "\002Cantrips (always available):\002 " $cnames " | "] {
            putserv "PRIVMSG $chan :$line"
        }
    }
    for {set t 1} {$t <= 10} {incr t} {
        set names {}
        foreach key [lsort [array names spells]] {
            set sp $spells($key)
            if {[dict get $sp class] ne $class} { continue }
            set stier [expr {[dict exists $sp tier] ? [dict get $sp tier] : 1}]
            if {$stier != $t} { continue }
            set label [dict get $sp name]
            set type [dict get $sp type]
            set costtag [expr {$type eq "buff" ? "passive" : "[dict get $sp cost]mp"}]
            if {$own && $have_tier < $stier} {
                lappend names "$label \[$type\] ($key, $costtag) -- locked, lvl [expr {$stier * 5}]"
            } elseif {$type eq "buff"} {
                lappend names "$label \[$type\] ($key, $costtag) -- always on"
            } else {
                lappend names "$label \[$type\] ($key, $costtag)"
            }
        }
        if {[llength $names] == 0} { continue }
        incr shown
        set prefix "\002Tier $t"
        if {!$own} { append prefix " (lvl [expr {$t * 5}])" }
        append prefix " spells:\002 "
        # Two abilities per tier with types and costs runs past a single
        # IRC line at the wider tiers, so this goes through the same
        # chunker as every other listing rather than being truncated.
        foreach line [orpg::chunk_lines $prefix $names " | "] {
            putserv "PRIVMSG $chan :$line"
        }
    }
    if {!$shown} {
        putserv "PRIVMSG $chan :$nick: no abilities are defined for $class."
    }
}
proc orpg::world_tick {} {
    if {[orpg::toggle_on encounters] && (![info exists ::server_online] || $::server_online)} {
        set events {
            "A caravan of wandering merchants arrives at the town gates."
            "A red moon rises over the eastern hills. Monsters grow restless."
            "A mysterious portal flickers near the dungeon gate."
            "Forest spirits whisper that rare treasure has been uncovered in the Whispering Woods."
            "A distant dragon roar shakes the mountains."
            "Adventurers report that the Abyssal Rift is unusually active."
            "The Zone Boss stirs -- scouts report it is gathering strength in its lair."
        }
        set text [lindex $events [expr {int(rand()*[llength $events])}]]
        orpg::broadcast "\002WORLD EVENT:\002 $text"
    }
    # Bug fix: this proc previously never rescheduled itself, so world events
    # fired exactly once (30 min after load/rehash) and then stopped forever.
    # 360 minutes = 6 hours -- 4 world events per day.
    timer 360 orpg::world_tick
}

namespace eval ::orpghelp {
    # Sends privately to the player rather than the channel, so a full
    # topic index or command list never floods the room.
    proc game_msg {nick text} {
        putserv "NOTICE $nick :$text"
    }

    proc help_data {} {
        return [list \
            Account [list \
                aliases {account character create} \
                blurb "create your adventurer and learn the starting rules" \
                cmds [list \
                    [list create "create a character. Usage: !openrpg create <race> <class>"] \
                    [list races "list every playable race and its racial bonuses. Usage: !openrpg races"] \
                    [list classes "list every playable class and its role/stat focus. Usage: !openrpg classes"] \
                    [list whoami "show your current level, race, and class. Usage: !openrpg whoami"] \
                ] \
            ] \
            Combat [list \
                aliases {fight fighting battle} \
                blurb "fight monsters, assist allies, use spells, and escape" \
                cmds [list \
                    [list attack "melee the monster currently fighting you. Usage: !openrpg attack"] \
                    [list assist "help another player fight their monster from the same zone. Usage: !openrpg assist <nick>"] \
                    [list cast "cast a class-appropriate spell. Usage: !openrpg cast <spell> \[target\]"] \
                    [list flee "escape your current monster fight and return to the previous zone. Usage: !openrpg flee"] \
                    [list revive "get back up after being killed. Dying drops you to 0 HP in town and locks you out of everything except read-only commands until you revive. Free after an ordinary death out in the world; a death inside a dungeon or against a dungeon/raid boss also costs half your gold on the spot and a flat 50 gold to revive. Usage: !openrpg revive"] \
                    [list autoheal "toggle automatic healing on yourself: once on, dropping below 40% HP mid-fight (world, dungeon trash, or a boss retaliation) automatically casts your best available heal spell (a heal cantrip counts, so every class has something from level 1) or, failing that, uses your biggest heal-type potion/kit, before continuing the fight. Usage: !openrpg autoheal <on|off>"] \
                ] \
            ] \
            Dungeons [list \
                aliases {dungeon raid raids bosses boss hireling hirelings} \
                blurb "enter shared dungeons, farm their trash and gear sets, and battle persistent multiplayer bosses (the early ones are soloable; the harder ones need a party of 2 to 4 before your hits land). A fight nobody touches for 5 minutes is saved and set aside -- re-enter to resume it" \
                cmds [list \
                    [list dungeons "list the tier-by-tier dungeon guide, enter a dungeon, check the current raid's status, or leave. Usage: !openrpg dungeons list | enter <name> | status | leave. LIST: !openrpg dungeons list prints every dungeon grouped by tier (weakest to strongest; the last one per tier is that tier's final dungeon with the best gear) -- bare !openrpg dungeons with no subcommand does NOT print this, you must type 'list'. ENTER: !openrpg dungeons enter <name> pulls your whole party in with you; each dungeon has a level floor (roughly its boss's level minus 5) -- you're refused outright if you're under it, and any party member under it is simply left behind in town instead of blocking the rest of the party. Early dungeons are soloable, but tougher bosses require a minimum party size (shown as a warning when you enter, and again if you try !openrpg boss attack/cast without enough people) -- if nobody else joins, recruit a CPU/NPC hireling with !openrpg hireling hire (they count as an extra party member) or wait for real players via !openrpg party invite. Once inside, !openrpg look shows the zone, its exits, and any monster blocking you same as anywhere else in the world; !openrpg hunt is the ONLY way to fight the dungeon's own trash monsters, which is how its 4-piece gear set drops (the boss itself is fought with !openrpg boss attack/cast). HEALING: works exactly like the rest of the world -- !openrpg use a potion/healkit/mana_kit, or a priest/druid can !openrpg cast a heal spell on themselves or a party member in the same zone; !openrpg rest only works safely in town, not inside a dungeon. STATUS: !openrpg dungeons status shows the active raid boss's HP and current fighters in your zone. LEAVE/EXIT: !openrpg dungeons leave sends you straight back to town (or just !openrpg move out through the dungeon's exit back to the dungeon_gate). A boss nobody attacks for 5 minutes is automatically saved and set aside at its current HP -- re-enter that dungeon later (!openrpg dungeons enter <name>) to resume the fight exactly where it was left, or check !openrpg games to see what's been saved."] \
                    [list boss "attack or cast against the active dungeon boss. Usage: !openrpg boss attack | !openrpg boss cast <spell> | !openrpg boss status"] \
                    [list hunt "pick a fight with the local trash -- works in any unsafe zone, and is the ONLY way to fight a dungeon's own monsters, which is how you farm that dungeon's gear set. Usage: !openrpg hunt"] \
                    [list games "list dungeon fights that are running right now and ones that have been saved and set aside for inactivity, with the boss HP each was left at. Usage: !openrpg games (alias: !openrpg saved)"] \
                    [list hireling "recruit a CPU or NPC ally in town to auto-attack alongside you in dungeons and boss fights -- now counts as an extra party member for the party-size requirement above. Tiered 1-10 (your own tier caps what you can hire); cpu is a single flat quality per tier, npc comes in decent and superb (superb is far stronger than the best cpu at that tier). They never keep gear. Usage: !openrpg hireling shop | hire <cpu|npc> <tier 1-10> \[decent|superb\] | status | dismiss"] \
                    [list autofight "repeatedly attack your current monster for you (same math as !openrpg attack each round, autoheal included) until it dies, you die, or a safety cap of 30 rounds is hit. Usage: !openrpg autofight"] \
                    [list autodungeon "hands-off dungeon farming: enters the named dungeon if you're not already in it, hunts and autofights every trash encounter it has (farming that dungeon's normal 4-piece gear set, same 16%-per-kill roll as fighting it by hand), then automatically swings at the raid boss if one is up and your party meets its minparty gate (bosses carry the dungeon's elite/legendary loot on top of their own set-piece roll). \[passes\] repeats the whole clear-then-boss cycle back to back in one command for a real farming session -- default 3, max 10. Usage: !openrpg autodungeon <name> \[passes\]"] \
                ] \
            ] \
            Exploration [list \
                aliases {explore world travel movement move} \
                blurb "explore the open world, inspect zones, and trigger forest events" \
                cmds [list \
                    [list look "inspect your current zone, exits, and any monster blocking you. Usage: !openrpg look"] \
                    [list move "travel through connected zones. Usage: !openrpg move <n|s|e|w|ne|nw>"] \
                    [list adventure "trigger a random enchanted-forest adventure when you are in an eligible forest zone. Usage: !openrpg adventure"] \
                ] \
            ] \
            Gear [list \
                aliases {equipment equip upgrade forging weapon armor trinket hat} \
                blurb "equip weapons, armor, trinkets and hats, and permanently forge them up to +5" \
                cmds [list \
                    [list gear "show your equipped weapon, armor, trinket, hat, upgrade levels, and combat power. Usage: !openrpg gear"] \
                    [list equip "equip an owned weapon, armor, trinket, or hat. Usage: !openrpg equip <item>"] \
                    [list upgrade "pay gold to permanently forge owned/equipped gear one level at a time, up to +5. The steps are uneven and cumulative over the item's base stats: +1 is +7%, +2 +12%, +3 +19%, +4 +24%, +5 +30%. Each level costs more than the last, scaled to the gear's own value. Usage: !openrpg upgrade <item>"] \
                    [list set "show your dungeon gear-set collection and which set bonus is active, or one set in detail. Every dungeon drops its own 4-piece set from both its trash and its boss; 2 equipped pieces give that set's 2-piece bonus, all 4 give the full one. Usage: !openrpg set \[set|dungeon\] (alias: !openrpg sets)"] \
                ] \
            ] \
            Info [list \
                aliases {information stats status} \
                blurb "view character progression, statistics, and game reference information" \
                cmds [list \
                    [list stats "show level, tier (10 tiers, one every 5 levels up to level 50), XP, HP/MP, gold, PvP record, attributes, and equipped gear -- for yourself, or any other player by nickname. Usage: !openrpg stats \[nickname\]"] \
                    [list races "show all ten playable races and their racial passives. Usage: !openrpg races"] \
                    [list classes "show all ten playable classes. Usage: !openrpg classes"] \
                    [list spells "list your class's 20 tier-gated abilities (TWO unlock every 5 levels/1 tier), showing which are learned and which are still locked. Also takes a class name to read someone else's kit. Usage: !openrpg spells \[class\] (alias: !openrpg skills)"] \
                ] \
            ] \
            Inventory [list \
                aliases {inv items item bag} \
                blurb "manage items, potions, heal/mana kits, weapons, and armor you own" \
                cmds [list \
                    [list inv "list everything currently in your inventory. Usage: !openrpg inv"] \
                    [list equip "equip a weapon or armor from your inventory. Usage: !openrpg equip <item>"] \
                    [list use "consume a potion, healkit, or mana_kit from your inventory -- works mid-fight too. Usage: !openrpg use <item>"] \
                    [list sell "sell an item in town for half its listed shop value. Usage: !openrpg sell <item>"] \
                ] \
            ] \
            Party [list \
                aliases {group team groups} \
                blurb "form a party and enter multiplayer content together" \
                cmds [list \
                    [list party "manage your party. Usage: !openrpg party invite <nick> | accept | leave | list"] \
                    [list assist "help a party member or other player fight their monster when you share a zone. Usage: !openrpg assist <nick>"] \
                ] \
            ] \
            PvP [list \
                aliases {pvp duel duels player} \
                blurb "challenge another adventurer to a turn-simulated duel for XP and gold" \
                cmds [list \
                    [list duel "challenge another player in your current zone. Usage: !openrpg duel <nick>"] \
                    [list acceptduel "accept a pending duel challenge and fight immediately. Usage: !openrpg acceptduel"] \
                ] \
            ] \
            Quests [list \
                aliases {quest quests mission missions} \
                blurb "take monster-slaying quests, track progress, and collect rewards" \
                cmds [list \
                    [list quest "show your active quest and progress, or -- when you have none -- a page of the quest board, sent to you as a NOTICE. Usage: !openrpg quest \[page\]"] \
                    [list "quest tiers" "with no tier: a one-line menu of tiers 1-10 and how many quests are in each. With a tier: that tier's full quest list, sent as a NOTICE. Usage: !openrpg quest tiers \[tier\]"] \
                    [list questaccept "accept a quest by ID. Usage: !openrpg questaccept <id>"] \
                    [list questturnin "turn in a completed quest while in town. Usage: !openrpg questturnin"] \
                    [list autoquest "hands-off questing: auto-accepts the lowest-id board quest whose monster lives in your current zone (if you have none active), hunts and autofights it to completion, then paths itself back to town and turns it in. Stops and tells you what to do if nothing here matches a quest or the monster runs out. Usage: !openrpg autoquest \[count\] (default 1, max 5)"] \
                ] \
            ] \
            Shop [list \
                aliases {shopping buy sell store town} \
                blurb "buy, sell, and use equipment, potions, and heal/mana kits in town" \
                cmds [list \
                    [list shop "show the current shop stock and prices. Usage: !openrpg shop"] \
                    [list buy "buy a shop item while in town, including healkit/greater_healkit/mana_kit/greater_mana_kit. Usage: !openrpg buy <item>"] \
                    [list sell "sell an owned item while in town for half price. Usage: !openrpg sell <item>"] \
                    [list use "consume a potion or kit you own. Usage: !openrpg use <item>"] \
                    [list rest "fully restore HP and MP while safely resting in town. Usage: !openrpg rest"] \
                ] \
            ] \
            Spells [list \
                aliases {spell magic mage priest druid warlock necromancer} \
                blurb "use class-specific magic during normal fights and raid boss battles" \
                cmds [list \
                    [list cast "cast an available spell; damage spells target your current monster and healing spells can target a player in your zone. Buff-type abilities are NOT cast -- they are passive perks, always active once their tier unlocks. Usage: !openrpg cast <spell> \[target\]"] \
                    [list boss "use a class-appropriate spell against an active dungeon boss. Usage: !openrpg boss cast <spell>"] \
                    [list classes "check your class and its spell/stat focus. Usage: !openrpg classes"] \
                    [list spells "list a class's 20 abilities grouped by tier -- your own, or any class by name. Usage: !openrpg spells \[class\] (alias: !openrpg skills). Full per-class listing in this help system: !openrpghelp spells <class>"] \
                ] \
            ] \
            System [list \
                aliases {save help rpg} \
                blurb "save your game and navigate the help system" \
                cmds [list \
                    [list openrpghelp "show this numbered topic index, sent to you as a NOTICE. Usage: !openrpghelp (this is the one command NOT under !openrpg)"] \
                    [list openrpghelp\ topic "show detailed help for one topic, sent to you as a NOTICE. Usage: !openrpghelp <topic>"] \
                    [list save "report the save policy, or (anyone with a character, at most once a minute bot-wide) force an immediate save. The database is written automatically every 15 minutes and immediately before a rehash, restart, or die. Usage: !openrpg save | !openrpg save options | !openrpg save now"] \
                    [list revive "come back from the dead, fully healed. Free after an ordinary solo death out in the world; only a death inside a dungeon or against a dungeon/raid boss costs gold (a flat 50). While dead you can still use the read-only commands (stats, inv, gear, spells, games, ...) but nothing that would move, fight, heal, buy or earn. Usage: !openrpg revive"] \
                ] \
            ] \
            Admin [list \
                aliases {toggle toggles admin settings switches delete encounter_rate} \
                blurb "view or flip world-wide game switches/settings, and bot-master/owner-only account management (changing anything here requires a bot master/owner)" \
                cmds [list \
                    [list toggles "show on/off switches AND numeric settings (like encounter_rate). Usage: !openrpg toggles"] \
                    [list toggle "bot master/owner only: turn a world switch on or off. Usage: !openrpg toggle <encounters|pvp|dungeons> <on|off>"] \
                    [list setting "bot master/owner only: change a numeric world setting, e.g. how often random ambushes trigger on !openrpg move. Usage: !openrpg setting encounter_rate <0-100 (percent) or 0-1>. Default is 55 (55%). Set encounters off entirely with !openrpg toggle encounters off instead."] \
                    [list admin "bot master/owner only: permanently delete a player's character (also removes them from any party) and forces an immediate save. Usage: !openrpg admin delete <nickname>"] \
                    [list save\ now "bot master/owner only: force an immediate save instead of waiting for the 6-hour auto-save. Usage: !openrpg save now"] \
                ] \
            ] \
        ]
    }

    proc topic_order {} {
        return {Account Admin Combat Dungeons Exploration Gear Info Inventory Party PvP Quests Shop Spells System}
    }

    # Master categories group the 14 topics above into 4 umbrella menus, so
    # bare !openrpghelp prints 4 entries instead of 14. A topic's own
    # commands, aliases and blurb (help_data) are untouched by this -- it is
    # purely a navigation layer on top of topic_order/help_data, the same
    # way !openrpghelp <topic> always worked; !openrpghelp <topic> keeps
    # working exactly as before, this just adds !openrpghelp <master> too.
    proc master_order {} {
        return {accinfo fighting gearinfo exploring}
    }

    proc master_data {} {
        return [dict create \
            accinfo [list \
                label "accinfo:" \
                blurb "create/check your character, and (bot master/owner) admin and system commands" \
                topics {Account Admin Info System} \
            ] \
            fighting [list \
                label "fighting:" \
                blurb "combat, PvP duels, and spellcasting" \
                topics {Combat PvP Spells} \
            ] \
            gearinfo [list \
                label "gearinfo:" \
                blurb "equip/forge gear, manage your inventory, and buy/sell in town" \
                topics {Gear Inventory Shop} \
            ] \
            exploring [list \
                label "exploring:" \
                blurb "dungeons, the open world, quests, and party play" \
                topics {Dungeons Exploration Quests Party} \
            ] \
        ]
    }

    # Matches a master-category name exactly (accinfo/fighting/gearinfo/
    # exploring) -- unlike resolve_topic, no alias/substring matching, since
    # these are just 4 short, unambiguous menu keys.
    proc resolve_master {word} {
        set norm [string tolower [string trim $word]]
        if {$norm eq ""} { return "" }
        foreach m [master_order] {
            if {$m eq $norm} { return $m }
        }
        return ""
    }

    proc master_index_entries {} {
        set mdata [master_data]
        set data [help_data]
        set result {}
        foreach master [master_order] {
            set info [dict get $mdata $master]
            set names {}
            foreach topic [dict get $info topics] {
                lappend names [string tolower $topic]
            }
            lappend result $master [dict get $info label] [dict get $info blurb] [join $names {, }]
        }
        return $result
    }

    # Submenu for one master category: lists the topics grouped under it,
    # each with its existing help_data blurb, so the reader can drill down
    # with !openrpghelp <topic> exactly as before.
    proc send_master {nick master} {
        set mdata [master_data]
        if {![dict exists $mdata $master]} { return }
        set info [dict get $mdata $master]
        set data [help_data]

        game_msg $nick "\002[dict get $info label]\002 [dict get $info blurb]:"

        set n 0
        foreach topic [dict get $info topics] {
            if {![dict exists $data $topic]} { continue }
            incr n
            game_msg $nick "\002${n}. ${topic}:\002 [dict get [dict get $data $topic] blurb]"
        }

        game_msg $nick "Type \002!openrpghelp <topic>\002 for its full command list, e.g. \002!openrpghelp [string tolower [lindex [dict get $info topics] 0]]\002."
    }

    proc resolve_topic {word} {
        set norm [string tolower [string trim $word]]
        if {$norm eq ""} { return "" }

        foreach topic [topic_order] {
            if {[string tolower $topic] eq $norm} {
                return $topic
            }
        }

        set data [help_data]
        foreach topic [topic_order] {
            set aliases [dict get [dict get $data $topic] aliases]
            if {[lsearch -exact $aliases $norm] >= 0} {
                return $topic
            }
        }

        set hits {}
        foreach topic [topic_order] {
            set aliases [dict get [dict get $data $topic] aliases]
            set hay [string tolower $topic]
            foreach alias $aliases {
                append hay " " $alias
            }
            if {[string first $norm $hay] >= 0 && [lsearch -exact $hits $topic] < 0} {
                lappend hits $topic
            }
        }

        if {[llength $hits] == 1} {
            return [lindex $hits 0]
        }
        return ""
    }

    # Dungeons grouped by the character tier (level/5, 10 tiers total) their
    # boss roughly matches -- see orpg::cmd_dungeon's bossmap for the levels
    # this is derived from. Brief descs are trimmed versions of each zone's
    # "look" text so this stays a quick reference, not the full flavor text.
    proc dungeon_tier_data {} {
        # Each tier lists its dungeons weakest to strongest. The last entry
        # in every tier is that tier's "final" dungeon -- toughest fight,
        # best gear -- marked (final) below.
        return [list \
            1  [list [list goblin_warren      "Cramped tunnels reeking of smoke and rot, ruled by a goblin warchief."] \
                      [list rustwater_sewers  "Flooded sewer tunnels thick with rot and dog-sized rats."] \
                      [list briar_hollow      "A thicket of black brambles that move against the wind. (final)"]] \
            2  [list [list sunless_hollow     "A lightless cavern where things that fear no light lurk."] \
                      [list mossreach_grotto  "A sunken grotto slick with moss, echoing with things that swim."] \
                      [list drowned_cistern   "A collapsed, flooded cistern still patrolled by the drowned. (final)"]] \
            3  [list [list ashen_ruins        "The scorched remains of a fallen citadel, buried in drifting ash."] \
                      [list cinderfall_gorge  "A gorge choked with volcanic ash where the ground still smolders."] \
                      [list blackspire_ruins  "Black basalt ruins of a tower that fell from the sky. (final)"]] \
            4  [list [list thundering_falls   "A roaring waterfall hiding a cavern alive with storm-charged beasts."] \
                      [list stormwatch_keep   "A ruined watchtower lashed by endless lightning."] \
                      [list gale_temple       "A floating temple held aloft by captured, twisted wind spirits. (final)"]] \
            5  [list [list crypt              "Burial halls packed with undead, the Forgotten Crypt."] \
                      [list bonewrack_catacombs "Catacombs stacked floor to ceiling with the restless dead."] \
                      [list ashen_mausoleum   "A mausoleum where funeral fires have burned, unattended, for a century. (final)"]] \
            6  [list [list spider_den          "A cavern webbed floor to ceiling; something enormous moves in the dark."] \
                      [list obsidian_warcamp  "A war camp of black glass tents around a dying volcano."] \
                      [list infernal_keep      "A volcanic fortress ruled by demons. (final)"]] \
            7  [list [list frostfire_labyrinth "A shifting maze of ice and flame."] \
                      [list shrieking_fen     "A fog-choked fen where something unseen shrieks between the reeds."] \
                      [list blightmoor_asylum  "A quarantined asylum swallowed by blighted moorland, its wards long failed. (final)"]] \
            8  [list [list emerald_sanctum     "A sacred dragon temple glittering with emerald crystal."] \
                      [list sunken_dragonhold "A drowned dragon stronghold beneath the sea."] \
                      [list jade_bastion      "A jade fortress carved from a single living crystal. (final)"]] \
            9  [list [list abyssal_rift        "A tear in reality where demons and eldritch things spill through."] \
                      [list chaos_maw         "A writhing wound in the world where chaos pours through."] \
                      [list world_ender_scar  "A scar left by something that nearly ended the world already. (final)"]] \
            10 [list [list voidspire           "A spire of black crystal older than the world; stars die slowly in its shadow."] \
                      [list titanfall_altar    "An ancient altar guarded by titans."] \
                      [list eternity_throne   "A throne suspended outside of time, where a would-be god still waits."] \
                      [list godslayer_bastion  "The final vault beneath the dungeon gate -- whatever the gods locked away is waking up. (final)"]] \
        ]
    }

    # Word-wraps one command's description into as many bare lines as it
    # takes to stay under the IRC line limit. Returns just the wrapped text
    # -- send_topic numbers and labels each line itself, sequentially, so a
    # long entry becomes its own run of numbers (1, 2, 3...) instead of
    # repeating one entry's number with a "cont" marker.
    proc send_topic_wrap {label text {maxlen 380}} {
        # Reserve room for "N. !label: " even though the real N is filled
        # in later -- "NN." covers it up to a 2-digit line count, which is
        # far more lines than any single entry actually wraps into.
        set budget [expr {$maxlen - [string length "\002NN.\002 \002${label}\002: "]}]
        if {$budget < 40} { set budget 40 }
        set lines {}
        set cur ""
        foreach word [split $text] {
            set candidate [expr {$cur eq "" ? $word : "$cur $word"}]
            if {$cur ne "" && [string length $candidate] > $budget} {
                lappend lines $cur
                set cur $word
            } else {
                set cur $candidate
            }
        }
        if {$cur ne ""} { lappend lines $cur }
        return $lines
    }

    proc send_topic {chan topic} {
        set data [help_data]
        if {![dict exists $data $topic]} {
            return
        }

        set info [dict get $data $topic]
        set cmds [lsort -index 0 [dict get $info cmds]]

        game_msg $chan "\002$topic\002 -- [dict get $info blurb]:"

        set n 0
        foreach entry $cmds {
            lassign $entry command description
            # Every real command lives under !openrpg except !openrpghelp
            # itself (and its "-topic" pseudo-entry used only for this list).
            if {[string match "openrpghelp*" $command]} {
                set label "!${command}"
            } else {
                set label "!openrpg ${command}"
            }
            # Some of these descriptions (autodungeon, dungeons, etc.) run
            # well past a single IRC line and were getting silently cut off
            # by the server -- word-wrap into as many lines as it takes,
            # numbering every line in sequence (1, 2, 3...) rather than
            # repeating one entry's number across its wrapped lines. Only
            # the first line of a wrapped entry gets the bare label; every
            # line after it says "cont" so it's still obviously the same
            # command continuing, not a new one starting.
            set first 1
            foreach line [send_topic_wrap $label $description] {
                incr n
                if {$first} {
                    game_msg $chan "\002${n}.\002 \002${label}\002: $line"
                    set first 0
                } else {
                    game_msg $chan "\002${n}.\002 \002${label} cont\002: $line"
                }
            }
        }

        # Note: !openrpghelp dungeons deliberately does NOT print the tier-by-tier
        # tier-by-tier list -- that would flood the command reference with 30+ lines.
        # Use !openrpg dungeons list in-channel for the full tier breakdown.

        if {$topic eq "Spells"} {
            game_msg $chan "Every class has \002two abilities at each of the 10 tiers\002 (20 in all); one tier unlocks every 5 levels, so both of a tier's abilities become available together at level tier*5."
            game_msg $chan "Types: \002dmg\002 hits your current monster or the dungeon boss | \002heal\002 restores HP to you or a player in your zone | \002buff\002 a passive perk, always active once its tier unlocks -- no cast needed."
            game_msg $chan "Per-class listing: \002!openrpghelp spells <class>\002 (e.g. !openrpghelp spells druid). In-channel: \002!openrpg spells\002 for your own, or !openrpg spells <class> for any other."
            game_msg $chan "Classes: [join [orpg_class_list] {, }]."
        }
    }

    # The ten playable classes, in the order the character-creation text
    # lists them. Kept here so the help system doesn't hardcode its own
    # copy that can drift from cmd_create's.
    proc orpg_class_list {} {
        return {warrior mage rogue priest ranger paladin barbarian druid warlock necromancer}
    }

    # Full tier-by-tier ability list for one class, sent as a NOTICE like
    # the rest of the help system. This is the help-side twin of
    # orpg::cmd_spells: same data, same tier grouping, but it never depends
    # on the reader having a character, and it always shows the unlock level
    # rather than what the reader personally has open.
    proc send_class_spells {nick class} {
        if {[lsearch -exact [orpg_class_list] $class] < 0} {
            # Raw user input -- sanitize before quoting it back.
            game_msg $nick "No such class '[::orpg::sanitize $class]'. Classes: [join [orpg_class_list] {, }]."
            return
        }
        game_msg $nick "\002[string totitle $class] abilities\002 -- two per tier, one tier unlocked every 5 levels:"
        set n 0
        for {set t 1} {$t <= 10} {incr t} {
            set names {}
            foreach key [lsort [array names ::orpg::spells]] {
                set sp $::orpg::spells($key)
                if {[dict get $sp class] ne $class} { continue }
                set stier [expr {[dict exists $sp tier] ? [dict get $sp tier] : 1}]
                if {$stier != $t} { continue }
                if {[dict get $sp type] eq "buff"} {
                    lappend names "[dict get $sp name] \[buff, passive\] ($key)"
                } else {
                    lappend names "[dict get $sp name] \[[dict get $sp type]\] ($key, [dict get $sp cost]mp)"
                }
            }
            if {[llength $names] == 0} { continue }
            incr n
            foreach line [::orpg::chunk_lines "\002${n}. Tier $t (level [expr {$t * 5}]):\002 " $names " | "] {
                game_msg $nick $line
            }
        }
        game_msg $nick "dmg/heal are cast with \002!openrpg cast <key> \[target\]\002 (the key is the short name in brackets), or \002!openrpg boss cast <key>\002 against a dungeon boss -- only dmg abilities work on a boss. buff abilities need no cast -- they're just always on once unlocked."
    }

    proc cmd_help {nick uhost hand chan text} {
        if {![::orpg::channel_allowed $chan]} {
            return
        }

        set args [regexp -all -inline {\S+} $text]

        if {[llength $args] > 0 && [lindex $args 0] ne ""} {
            # Master category (accinfo/fighting/gearinfo/exploring) takes
            # priority -- it's an exact, unambiguous 4-word menu -- before
            # falling through to the regular 14-topic lookup below.
            set master [resolve_master [lindex $args 0]]
            if {$master ne ""} {
                send_master $nick $master
                return
            }

            set topic [resolve_topic [lindex $args 0]]

            if {$topic eq ""} {
                # Raw user input -- same sanitize rule as the channel side.
                game_msg $nick "No topic matches '[::orpg::sanitize [lindex $args 0]]'. Type !openrpghelp for the topic list."
                return
            }

            # "!openrpghelp spells <class>" prints that class's full tier
            # list here in the help system, instead of only naming the
            # commands that cast them. Everything else ignores a second
            # argument as before.
            if {$topic eq "Spells" && [llength $args] > 1} {
                send_class_spells $nick [string tolower [lindex $args 1]]
                return
            }

            send_topic $nick $topic
            return
        }

        game_msg $nick "\002OpenRPG\002 -- an open-world fantasy RPG. New here? !openrpg create <race> <class>, then !openrpg look and !openrpg quest."

        set n 0
        foreach {master label blurb subs} [master_index_entries] {
            incr n
            game_msg $nick "\002${n}. ${label}\002 $subs: $blurb"
        }

        game_msg $nick "Type \002!openrpghelp <category>\002 for its topics, or \002!openrpghelp <topic>\002 straight for its command list, e.g. \002!openrpghelp combat\002."
    }
}


#############################################################################
# COMMAND DISPATCH
#############################################################################

# Every game command lives under a single "!openrpg <command> ..." bind,
# except !openrpghelp (kept standalone, see the ::orpghelp namespace above).
# cmd_table maps the bare subcommand word (no "!") to its handler proc.
array set ::orpg::cmd_table {
    races        orpg::cmd_races
    classes      orpg::cmd_classes
    spells       orpg::cmd_spells
    skills       orpg::cmd_spells
    gear         orpg::cmd_gear
    upgrade      orpg::cmd_upgrade
    dungeons     orpg::cmd_dungeons
    boss         orpg::cmd_boss
    adventure    orpg::cmd_adventure
    create       orpg::cmd_create
    look         orpg::cmd_look
    move         orpg::cmd_move
    attack       orpg::cmd_attack
    cast         orpg::cmd_cast
    assist       orpg::cmd_assist
    flee         orpg::cmd_flee
    stats        orpg::cmd_stats
    inv          orpg::cmd_inv
    equip        orpg::cmd_equip
    use          orpg::cmd_use
    shop         orpg::cmd_shop
    buy          orpg::cmd_buy
    sell         orpg::cmd_sell
    rest         orpg::cmd_rest
    whoami       orpg::cmd_whoami
    save         orpg::cmd_save
    revive       orpg::cmd_revive
    quest        orpg::cmd_quest
    questaccept  orpg::cmd_questaccept
    questturnin  orpg::cmd_questturnin
    party        orpg::cmd_party
    duel         orpg::cmd_duel
    acceptduel   orpg::cmd_acceptduel
    hireling     orpg::cmd_hireling
    toggle       orpg::cmd_toggle
    toggles      orpg::cmd_toggles
    games        orpg::cmd_games
    saved        orpg::cmd_games
    hunt         orpg::cmd_hunt
    set          orpg::cmd_set
    sets         orpg::cmd_set
    admin        orpg::cmd_admin
    setting      orpg::cmd_setting
    settings     orpg::cmd_setting
    autoheal     orpg::cmd_autoheal
    autofight    orpg::cmd_autofight
    autodungeon  orpg::cmd_autodungeon
    autoquest    orpg::cmd_autoquest
}

# The single "!openrpg <command> [args...]" entry point. Splits off the
# first word as the subcommand and hands the rest of the line to the
# matching cmd_ proc exactly as it would have received it under its old
# standalone "!<command>" bind (i.e. $rest is the same as the old $text).
# Per-nick command throttle for !openrpg / !openrpghelp: a burst of 5, then
# one command every 2 seconds; over the limit is dropped silently. Every
# reply here is a PRIVMSG on the main server queue, and nothing limited how
# often one nick could make the bot talk.
proc orpg::cmd_throttle_ok {nick} {
    variable cmd_bucket
    set burst 5 ; set refill 2.0
    set k [string tolower $nick]
    set now [clock seconds]
    if {[info exists cmd_bucket($k)]} {
        lassign $cmd_bucket($k) tokens last
        if {$now < $last} { set last $now }
        set tokens [expr {min($burst, $tokens + ($now - $last) / $refill)}]
    } else {
        set tokens $burst
    }
    if {$tokens < 1} { set cmd_bucket($k) [list $tokens $now] ; return 0 }
    set cmd_bucket($k) [list [expr {$tokens - 1}] $now]
    if {[array size cmd_bucket] > 500} {
        foreach n [array names cmd_bucket] {
            if {$now - [lindex $cmd_bucket($n) 1] > 120} { unset cmd_bucket($n) }
        }
    }
    return 1
}

proc orpg::dispatch {nick uhost hand chan text} {
    variable cmd_table
    if {![orpg::channel_allowed $chan]} { return }
    if {![orpg::cmd_throttle_ok $nick]} { return }
    set text [string trim $text]
    if {$text eq ""} {
        putserv "PRIVMSG $chan :$nick: try \002!openrpghelp\002 for the full guide."
        return
    }
    if {![regexp {^(\S+)\s*(.*)$} $text -> sub rest]} {
        putserv "PRIVMSG $chan :$nick: try \002!openrpghelp\002."
        return
    }
    set sub [string tolower $sub]
    # A dead player (see orpg::handle_death) is locked out of anything that
    # would advance their character -- moving, fighting, healing, buying,
    # earning -- until they come back with !openrpg revive. Read-only
    # reference commands and the admin/save commands stay open: none of them
    # touch the dead character's position or progression, and gating the
    # admin commands behind the ADMIN's own character state would lock a bot
    # master out of !openrpg admin delete just because they happened to die.
    if {[orpg::haschar $nick] && [orpg::getdef $nick dead 0]
            && $sub ni {revive whoami stats save races classes
                        spells skills gear inv set sets games saved toggles
                        toggle setting settings admin}} {
        putserv "PRIVMSG $chan :$nick: you're dead. Use \002!openrpg revive\002 to get back up ([orpg::revivecost $nick] gold), or !openrpg stats/inv/gear in the meantime."
        return
    }
    if {![info exists cmd_table($sub)]} {
        putserv "PRIVMSG $chan :$nick: unknown command '[orpg::sanitize $sub 20]'. Try \002!openrpghelp\002."
        return
    }
    # Any recognized command counts as activity for the idle sweep, stamped
    # in one place here rather than in each of the ~35 handlers. Done before
    # the handler runs so a command that suspends/ends something still
    # leaves the player marked active.
    orpg::player_touch $nick
    $cmd_table($sub) $nick $uhost $hand $chan $rest
}

#############################################################################
# BIND + INIT
#############################################################################

# BUG FIX (severe): Eggdrop re-sources this whole file into the same
# interpreter on every .rehash. A bare "bind pub ..." block has no way to
# know it already ran on a previous load, so every rehash was stacking a
# brand-new duplicate binding on top of the old ones -- meaning every
# command would fire and print once per accumulated rehash. Fixed by keeping
# one table of {command proc} pairs and unbinding + rebinding from it, so
# binds and unbinds can never drift apart. Now that every game command is
# routed through orpg::dispatch, this table only ever needs these two entries.
set ::orpg::pub_binds {
    !openrpg     orpg::dispatch
    !openrpghelp ::orpghelp::cmd_help
}

foreach {cmd proc_} $::orpg::pub_binds {
    catch {unbind pub -|- $cmd $proc_}
}
foreach {cmd proc_} $::orpg::pub_binds {
    bind pub -|- $cmd $proc_
}

# Remove/re-add our lifecycle hooks on re-source so rehashes do not stack
# duplicate pre-rehash/pre-restart/die callbacks.
catch {unbind evnt -|- prerehash orpg::on_prerehash}
catch {unbind evnt -|- prerestart orpg::on_prerestart}
catch {unbind evnt -|- die orpg::on_die}
bind evnt -|- prerehash orpg::on_prerehash
bind evnt -|- prerestart orpg::on_prerestart
bind evnt -|- die orpg::on_die

orpg::init_world
orpg::build_set_index
# The save file is read once per bot process. On a .rehash the in-memory
# game is already newer than the file (prerehash saves first), and if that
# save had failed, re-reading the file would roll every player back to the
# last good save. Re-run only the normalizers, so code changes still apply.
if {![info exists ::orpg::data_loaded]} {
    orpg::load
    set ::orpg::data_loaded 1
} else {
    foreach __n {normalize_players normalize_raids normalize_savedgames normalize_toggles} {
        if {[catch {orpg::$__n} __e]} { putlog "orpg: $__n on rehash: $__e" }
    }
    unset -nocomplain __n __e
}

# BUG FIX (severe): the previous "timers_started" guard was declared as a
# namespace variable, so it was reset to 0 by the "namespace eval orpg {...}"
# block at the top of this same file every time Eggdrop re-sourced it on a
# rehash -- silently defeating the guard. Since autosave/world_tick each
# reschedule themselves, that meant every rehash doubled the number of live
# timer chains (1 -> 2 -> 4 -> 8 ...), causing runaway saves and duplicated
# world-event spam over time. Fixed by killing any existing timers pointing
# at these two procs (by name, not by a resettable flag) before scheduling
# fresh ones, every time this file loads.
foreach t [timers] {
    lassign $t mins cmd id
    if {$cmd eq "orpg::autosave" || $cmd eq "orpg::world_tick" || $cmd eq "orpg::sweep_expired"
        || $cmd eq "orpg::idle_sweep"} {
        catch {killtimer $id}
    }
}
# Database save cycle: every 15 minutes. It used to be every 6 hours, so a
# crash or kill -9 (no prerestart/die event fires) lost up to 6 hours of
# everyone's progress. A save is one rewrite of the file.
timer 15 orpg::autosave
timer 360 orpg::world_tick
timer 2 orpg::sweep_expired
# Idle-session sweep: suspends a dungeon raid (and ends a stalled solo
# fight) after idle_timeout seconds with no activity. See orpg::idle_sweep.
timer $::orpg::idle_sweep_interval orpg::idle_sweep

set ::orpg_chan_desc [expr {[llength $::orpg::channels_cfg] ? [join $::orpg::channels_cfg ", "] : "every channel"}]
putlog "openrpg.tcl loaded — allowed in: $::orpg_chan_desc. Set orpg::channels_cfg if not already correct."
unset -nocomplain ::orpg_chan_desc
