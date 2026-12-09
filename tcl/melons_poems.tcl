# Copyright (C) 2026 seantmelon1971@gmail.com
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

##############################################################################
# melons_poems.tcl — Melon's Poetry Bot for Eggdrop
# Eggdrop 1.9+ / Tcl 8.5+
#
# Poems live in:  /home/smullen/poems  as .docx files
# Channel:        #poets
# Auto-posting:   off by default; toggle with !autopoem; state persists (sticky)
#
# Commands (channel):
#   !poem               — post a random poem
#   !poem <title>       — post a poem by title or filename (fuzzy match)
#   !poems              — list all 218 indexed poems (private NOTICE to the
#                         requester, split across lines — nothing hits the chan)
#   !poems <letter>     — list poems starting with that letter  e.g. !poems T
#                         (also a private NOTICE)
#   !poemshelp          — command list, as a private NOTICE (shares !poems'
#                         short per-host throttle; no separate cooldown)
#   !autopoem on [min]  — Turns on autopoem; optional interval in minutes.
#   !autopoem off       — Turns off the autopoem feature.

#   !poem is rate-limited: a channel-wide cooldown (default 2 minutes) that
#   starts when a poem is actually posted. Failed lookups (typos) don't burn it.
#   !poems (listing) does NOT consume the !poem cooldown, but has its own
#   bot-wide flood timer (default 60 s) so the multi-line list can't be dumped
#   over and over — plus the existing short per-host throttle. The list is a
#   NOTICE now, but it still costs the bot ~34 queued lines, so the timer stays.
#   Every !poems reply — the listing, "no poems found starting with X", and the
#   "please wait" line — goes to the requester by NOTICE, never to the channel.
#   The DCC
#   .poem command honours the same channel cooldown as !poem; a partyline user
#   holding the +o flag can override a single post with ".poem -force" (logged).
#
# Commands (DCC/partyline):
#   .poem               — same as !poem (random); obeys the channel cooldown
#   .poem <title>       — post specific poem to #poets
#   .poem -force        — post now, ignoring the cooldown (+o only, logged)
#
#   The override keyword is "-force" rather than a bare word so it cannot shadow
#   a real title: ".poem force" used to prefix-match "Forced Rage" and ".poem
#   now" could never reach the poem "Now".
#
# Reloading:
#   .rehash and .restart both pick up edits to this file now — it re-executes
#   cleanly instead of returning early on a load guard, and it unbinds its own
#   previous registrations before re-binding. Cooldown clocks, the per-host
#   throttle table and the "a poem is posting" marker survive a .rehash, so a
#   poem that is mid-post simply finishes and no second poem can start on top
#   of it; a running autopoem countdown is kept rather than restarted.
#   .restart (prerestart) sweeps any queued poem lines and the autopoem timer.
##############################################################################

# NOTE ON RELOADING.
#
# This file used to open with a hard load guard:
#
#     if {[info exists ::MelonPoems::loaded]} { return }
#
# which returned before a single line of the file ran on every reload after the
# first. Procs and namespace variables survive a .rehash in the same interpreter,
# so that guard did stop double-binding -- but it also meant an admin who EDITED
# this file and ran .rehash silently kept running the old code, with no warning
# and no way to tell. The only way to pick up a change was .restart.
#
# The guard is gone. The file is now idempotent instead: every bind is unbound
# before it is re-bound (by the values actually registered last time, tracked in
# `bound`, not by the current config -- otherwise editing a trigger or flag
# leaves the old bind live alongside the new one), the stale-timer sweep runs at
# the bottom on every load, and the state that must NOT be reset by a reload
# (cooldown clocks and the per-host throttle table) is declared behind
# [info exists] guards so re-sourcing cannot hand anyone a free cooldown reset.
namespace eval MelonPoems {

    # ── Config ────────────────────────────────────────────────────────────────
    # Every knob in this section is a plain `set`, so the current literal is
    # applied on the initial load and on every rehash. last_cmd_time/
    # posting_until/last_list_time/poems_last_list_time/bound further down are
    # the opposite: they must survive a rehash, so they are declared with a
    # bare `variable` plus an existence guard. autopost_enabled/
    # autopost_interval are (re)set to their defaults on every load and then
    # overwritten by load_state from the persisted state file -- that is what
    # makes the autopoem settings "sticky".
    set poem_dir   "/home/smullen/poems"
    set channel    "#poets"
    set line_delay 3           ;# seconds between IRC lines (utimer)

    # Hard cap on the DECOMPRESSED size of word/document.xml that read_docx will
    # pull into memory. The .docx container size (checked separately) does NOT
    # bound this — a small deflate stream can expand enormously — so this is the
    # figure that actually protects the bot from a decompression bomb. A real
    # poem's document.xml is tens of KB; 4 MB is generous headroom.
    set max_xml_bytes 4194304  ;# 4 MB

    # Hard ceiling on the number of IRC lines a single poem may SCHEDULE, counted
    # AFTER wrapping. The 150-paragraph cap and the 1000-character per-paragraph
    # truncation below both measure the input, not the output, and neither bounds
    # it: 1000 characters of 3-byte UTF-8 is 3000 bytes, which irc_safe_lines
    # splits into 8 lines at the 400-byte budget. 150 x 8 = 1200 utimers, i.e.
    # one hour of continuous posting at line_delay 3 with posting_until pinned
    # that far ahead, blocking every other path. This is the figure that actually
    # bounds channel output. 200 lines = 10 minutes; no real poem approaches it.
    set max_post_lines 200

    # Input-side cap on how many PARAGRAPHS of a .docx are considered at all.
    # Bounds the wrapping work; max_post_lines above bounds the actual output.
    set max_paragraphs 150

    # Divider posted after every poem (manual !poem, .poem, and autopoem alike).
    # Built from U+2500 box-drawing chars via [format] so it never depends on
    # this source file's encoding.
    set poem_separator [string repeat [format %c 0x2500] 20]

    # ── Poem Index  (filename-stem => display title) ──────────────────────────
    # 218 poems — titles pulled from DOCX content
    #
    # Cleared before it is repopulated: `array set poem_index {}` (what this used
    # to do) is a no-op on an existing array, so on a reload any entry DELETED
    # from the list below stayed in the live array forever -- !poems kept listing
    # a poem that no longer exists and !poem kept trying to open its file.
    variable poem_index
    if {[array exists poem_index]} { array unset poem_index * }
    array set poem_index {}

    set poem_index(3)                       "3"
    set poem_index(Abandoned)               "Abandoned"
    set poem_index(Again)                   "Again"
    set poem_index(AllThatINeed)            "All That I Need"
    set poem_index(Alone)                   "Alone"
    set poem_index(ATouchFromAbove)         "A Touch From Above"
    set poem_index(ATreesPointofView)       "A Trees Point of View"
    set poem_index(BeginningAgain)          "Beginning Again"
    set poem_index(Believe)                 "Believe"
    set poem_index(Billed)                  "Billed"
    set poem_index(BlackBeauty)             "Black Beauty"
    set poem_index(Blackened)               "Blackened"
    set poem_index(BlackWidow)              "Black Widow"
    set poem_index(Blink)                   "Blink"
    set poem_index(Bread)                   "Bread"
    set poem_index(Breathe)                 "Breathe"
    set poem_index(Breathless)              "Breathless"
    set poem_index(BrightLights)            "Bright Lights"
    set poem_index(BrightLightsPart2)       "Bright Lights Part 2"
    set poem_index(Broken)                  "Broken"
    set poem_index(BrokenWings)             "Broken Wings"
    set poem_index(Burn)                    "Burn"
    set poem_index(BurnitDown)              "Burn it Down"
    set poem_index(CellDamage)              "Cell Damage"
    set poem_index(Chained)                 "Chained"
    set poem_index(Clouds)                  "Clouds"
    set poem_index(Colors)                  "Colors"
    set poem_index(Condemned)               "Condemned"
    set poem_index(Cornered)                "Cornered"
    set poem_index(Darkness)                "Darkness"
    set poem_index(Dawn)                    "Dawn"
    set poem_index(DearJesus)               "Dear Jesus"
    set poem_index(DearLord)                "Dear Lord"
    set poem_index(DearLordPart2)           "Dear Lord Part 2"
    set poem_index(Deathbed)                "Death Bed"
    set poem_index(Destroyed)               "Destroyed"
    set poem_index(Distraught)              "Distraught"
    set poem_index(DoI)                     "Do I"
    set poem_index(Done)                    "Done"
    set poem_index(DontlookBehind)          "Don't Look Behind"
    set poem_index(Doomed)                  "Doomed"
    set poem_index(Dust)                    "Dust"
    set poem_index(Eggshells)               "Eggshells"
    set poem_index(Failure)                 "Failure"
    set poem_index(Faith)                   "Faith"
    set poem_index(Fate)                    "Fate"
    set poem_index(Father)                  "Father"
    set poem_index(FellDown)                "Fell Down"
    set poem_index(Filth)                   "Filth"
    set poem_index(Flip)                    "Flip"
    set poem_index(Floored)                 "Floored"
    set poem_index(FlyAway)                 "Fly Away"
    set poem_index(FlyingMonkeys)           "Flying Monkeys"
    set poem_index(ForcedRage)              "Forced Rage"
    set poem_index(Forged)                  "Forged"
    set poem_index(ForYou)                  "For You"
    set poem_index(Found)                   "Found"
    set poem_index(FranklySaid)             "Frankly Said"
    set poem_index(FromtheBottom)           "From the Bottom"
    set poem_index(FullMoon)                "Full Moon"
    set poem_index(Fusion)                  "Fusion"
    set poem_index(GasLit)                  "Gas Lit"
    set poem_index(GetOffYourAss)           "Get Off Your Ass"
    set poem_index(Ghost)                   "Ghost"
    set poem_index(GivingUp)                "Giving Up"
    set poem_index(GoodByeCruelWorld)       "Good Bye Cruel World"
    set poem_index(GraveDigger)             "Grave Digger"
    set poem_index(GreenHammed)             "Green Hammed"
    set poem_index(Hazed)                   "Hazed"
    set poem_index(HeavenSent)              "Heaven Sent"
    set poem_index(HeListens)               "He Listens"
    set poem_index(Hello)                   "Hello"
    set poem_index(HereComestheRain)        "Here Comes the Rain"
    set poem_index(IfitMattered)            "If It Mattered"
    set poem_index(IfYouSaySo)              "If You Say So"
    set poem_index(ItsGodsTurn)             "It's God's Turn"
    set poem_index(ItsTime)                 "Its Time"
    set poem_index(Jan)                     "Jan"
    set poem_index(JustRemember)            "Just Remember"
    set poem_index(Kacey)                   "Kacey"
    set poem_index(Karens)                  "Karens"
    set poem_index(Karma)                   "Karma"
    set poem_index(Layers)                  "Layers"
    set poem_index(Leave)                   "Leave"
    set poem_index(LetThemGo)               "Let Them Go"
    set poem_index(Life)                    "Life"
    set poem_index(Lindsay)                 "Lindsay"
    set poem_index(Lost)                    "Lost"
    set poem_index(Love)                    "Love"
    set poem_index(MagicMan)                "Magic Man"
    set poem_index(ManicDepression)         "Manic Depression"
    set poem_index(MentalHealth)            "Mental Health"
    set poem_index(Mine)                    "Mine"
    set poem_index(MonkeySeeMonkeyDo)       "Monkey See-Monkey Do"
    set poem_index(Mother)                  "Mother"
    set poem_index(Movement)                "Movement"
    set poem_index(Mud)                     "Mud"
    set poem_index(MyDream)                 "My Dream"
    set poem_index(MyHeart)                 "My Heart"
    set poem_index(MyLevel)                 "My Level"
    set poem_index(MySavior)                "My Savior"
    set poem_index(Naive)                   "Naive"
    set poem_index(NoExcuse)                "No Excuse"
    set poem_index(NoLonger)                "No Longer"
    set poem_index(NoNeedtoComeBack)        "No Need To Come Back"
    set poem_index(Nonsense)                "Nonsense"
    set poem_index(NotMyFault)              "Not My Fault"
    set poem_index(Now)                     "Now"
    set poem_index(Overdose)                "Overdose"
    set poem_index(Pain)                    "Pain"
    set poem_index(Paint)                   "Paint"
    set poem_index(Pebbles)                 "Pebbles"
    set poem_index(Persistence)             "Persistence"
    set poem_index(PitterPat)               "Pitter Pat"
    set poem_index(PleaseNo)                "Please No"
    set poem_index(Pray)                    "Pray"
    set poem_index(RadicallyViolated)       "Radically Violated"
    set poem_index(Ragecry)                 "Rage Cry"
    set poem_index(Rat!!)                   "Rat!!"
    set poem_index(Reborn)                  "Reborn"
    set poem_index(Relax)                   "Relax"
    set poem_index(Repentance)              "Repentance"
    set poem_index(Rite)                    "Rite"
    set poem_index(Saved)                   "Saved?"
    set poem_index(SaveMeFromMyself)        "Save Me From Myself"
    set poem_index(SaveMySoul)              "Save My Soul"
    set poem_index(Scared)                  "Scared"
    set poem_index(Scattered)               "Scattered"
    set poem_index(Scorned)                 "Scorned"
    set poem_index(Seal)                    "Seal"
    set poem_index(Seeds)                   "Seeds"
    set poem_index(Shackled)                "Shackled"
    set poem_index(ShadowDreams)            "Shadow Dreams"
    set poem_index(Shadows)                 "Shadows"
    set poem_index(SheWas)                  "She Was"
    set poem_index(ShotsFired)              "Shots Fired"
    set poem_index(Shrug)                   "Shrug"
    set poem_index(Sick)                    "Sick"
    set poem_index(Sin)                     "Sin"
    set poem_index(SitBack)                 "Sit Back"
    set poem_index(Somedays)                "Some days"
    set poem_index(SomeoneSpecial)          "Someone Special"
    set poem_index(SpacedOut)               "Spaced Out"
    set poem_index(Spun)                    "Spun"
    set poem_index(Standard)                "Standard"
    set poem_index(Starshine)               "Starshine"
    set poem_index(StayAway)                "Stay Away"
    set poem_index(Stolen)                  "Stolen"
    set poem_index(Stop)                    "Stop"
    set poem_index(Strike)                  "Strike"
    set poem_index(Sup)                     "Sup"
    set poem_index(Surrender)               "Surrender"
    set poem_index(SurrenderPart2)          "Surrender Part 2"
    set poem_index(ThanksforGiving)         "Thanks For Giving"
    set poem_index(TheAngelofWhite)         "The Angel of White"
    set poem_index(TheBeast)                "The Beast"
    set poem_index(TheBinding)              "The Binding"
    set poem_index(TheBringerofDeath)       "The Bringer of Death"
    set poem_index(TheCommand)              "The Command"
    set poem_index(TheCost)                 "The Cost"
    set poem_index(TheDemonQueen)           "The Demon Queen"
    set poem_index(TheEdge)                 "The Edge"
    set poem_index(TheEdgeofaDream)         "The Edge of a Dream"
    set poem_index(TheEdgeofaNightmare)     "The Edge of a Nightmare"
    set poem_index(TheFragilePartofLife)    "The Fragile Part of Life"
    set poem_index(TheGame)                 "The Game"
    set poem_index(TheGatesofHell)          "The Gates of Hell"
    set poem_index(TheKillingFields)        "The Killing Fields"
    set poem_index(TheLakeRaccoon)          "The Lake Raccoon"
    set poem_index(TheLight)                "The Light"
    set poem_index(TheMark)                 "The Mark"
    set poem_index(TheMedicineMan)          "The Medicine Man"
    set poem_index(TheMomentofTruth)        "The Moment of Truth"
    set poem_index(ThePowerofChrist)        "The Power of Christ"
    set poem_index(ThePowerofThree)         "The Power of 3"
    set poem_index(TheReturn)               "The Return"
    set poem_index(TheRiverStream)          "The River Stream"
    set poem_index(TheRiverStreamPart2)     "The River Stream Part 2"
    set poem_index(TheSkySneezes)           "The Sky Sneezes"
    set poem_index(TheSnake)                "The Snake"
    set poem_index(TheSpell)                "The Spell"
    set poem_index(TheSun)                  "The Sun"
    set poem_index(TheTouch)                "The Touch"
    set poem_index(TheVoid)                 "The Void"
    set poem_index(TheWindsWhisperWin)      "The Winds Whisper Win"
    set poem_index(ThisMakesnoSense)        "This Makes No Sense"
    set poem_index(ThoughtPattern)          "Thought Pattern"
    set poem_index(ThreeStrangeDays)        "Three Strange Days"
    set poem_index(TimeFastForward)         "Time Fast Forward"
    set poem_index(TooLittleTooLate)        "Too Little Too Late"
    set poem_index(Tools)                   "Tools"
    set poem_index(Tortured)                "Tortured"
    set poem_index(Trauma)                  "Trauma"
    set poem_index(Tricks)                  "Tricks"
    set poem_index(Unfriendzoned)           "Unfriend Zoned"
    set poem_index(Voodoo)                  "Voodoo"
    set poem_index(Warts)                   "Warts"
    set poem_index(WatchedBehindcurtains)   "Watched Behind Curtains"
    set poem_index(WatchingTheWatcher)      "Watching the Watcher"
    set poem_index(WeareaBricklayer)        "We Are A Bricklayer!"
    set poem_index(Welcome)                 "Welcome"
    set poem_index(Wetbrain)                "Wet-Brain"
    set poem_index(WeWontMeetAgain)         "We Won't Meet Again"
    set poem_index(When)                    "When"
    set poem_index(WhoCares)                "Who Cares"
    set poem_index(WhoCaresPart2)           "Who Cares Part 2"
    set poem_index(WinningSoMuch)           "Winning So Much"
    set poem_index(WinterDreams)            "Winter Dreams"
    set poem_index(Witch)                   "Witch"
    set poem_index(WithYourHelp)            "With Your Help"
    set poem_index(Wonder)                  "Wonder"
    set poem_index(Words)                   "Words"
    set poem_index(WriterBlocked)           "Writer Blocked"
    set poem_index(WritingShit)             "Writin Shit"
    set poem_index(Yo)                      "Yo!"
    set poem_index(YourSoul)                "Your Soul"
    set poem_index(YourSpitenotMine)        "Your Spite Not Mine"
    set poem_index(Zombie)                  "Zombie"

    # ── Internal state ────────────────────────────────────────────────────────
    set cooldown_secs 120  ;# !poem channel-wide cooldown (1 per 2 minutes)

    # unixtime of last poem actually posted via !poem.
    #
    # Guarded, not reset: now that the file re-executes on .rehash, an
    # unconditional `variable last_cmd_time 0` would zero the channel cooldown on
    # every reload -- and .rehash is reachable from the partyline. Same reasoning
    # as last_list_time below, and as posting_until, which is not zeroed here
    # either: post_cancel at the bottom of the file is what clears it, and only
    # after it has actually killed the queued lines it stands for.
    variable last_cmd_time
    if {![info exists last_cmd_time]} { set last_cmd_time 0 }

    # Unixtime at which the poem currently streaming to the channel posts its
    # final line. While [unixtime] is below this, a poem is "in flight" and no
    # new poem from ANY path (manual !poem, .poem, or autopost) may start — its
    # lines would interleave with the one already posting. 0 = nothing posting.
    variable posting_until
    if {![info exists posting_until]} { set posting_until 0 }

    # Per-host throttle for the "cheap" noisy paths: !poems listings and failed
    # !poem lookups (typos).  These are exempt from the channel-wide poem cooldown
    # by design, so this is a separate, short, per-host budget to curb spam.
    # Preserved across a reload for the same reason as last_cmd_time: rebuilding
    # this table on every .rehash would clear every live per-host throttle.
    set list_cooldown_secs 15
    variable last_list_time
    if {![array exists last_list_time]} { array set last_list_time {} }

    # Bot-wide flood timer for the !poems LISTING specifically. The listing goes
    # out as a NOTICE to the requester, so it no longer buries the channel — but
    # it still costs the bot the same ~34 lines through the same shared puthelp
    # queue, and that queue is what this timer protects. The per-host throttle
    # above stops one host hammering !poems; several different hosts each firing
    # !poems in the same few seconds would still back the queue up and delay
    # every other message the bot sends, poem lines included. So this stays a
    # single bot-wide cooldown on the listing output — the same shape as the
    # !poem cooldown, just shorter — and one dump per window is all the bot will
    # emit no matter how many people ask. It is independent of the !poem
    # cooldown: posting a poem never blocks the list and vice-versa.
    # 60 s, not 20 s: a full listing is ~34 lines and the puthelp queue drains at
    # roughly one line per second under default flood settings. At a 20 s window
    # the bot could be asked for ~1.7 lines/s against a ~1 line/s drain, so the
    # queue grew without bound and delayed every other message the bot sent —
    # including the "please wait" notices, which made it self-reinforcing. The
    # window must exceed the time it takes to drain one dump.
    set poems_cooldown_secs 60  ;# !poems listing: 1 full dump per 60 s (channel-wide)
    variable poems_last_list_time    ;# unixtime the listing was last emitted
    if {![info exists poems_last_list_time]} { set poems_last_list_time 0 }

    # ── Auto-post scheduler ───────────────────────────────────────────────────
    variable autopost_enabled  0          ;# 1 = on, 0 = off
    variable autopost_interval 7200       ;# seconds between auto-posts (default 2 hours)

    # Persisted state lives here. A bare filename resolves against the bot's
    # working directory (where eggdrop was started) — reliably writable.
    #
    # Keyed by the bot's nick so multiple bots sharing a working directory (and
    # the same poems folder) don't stomp on each other's autopoem settings.
    #
    # BUG FIXED: this used $::botnick, which is the nick the bot currently holds
    # ON IRC and is EMPTY until it connects. Scripts load before the connection,
    # so at startup the name came out "melons_poems.state" -- but a later .rehash
    # (by then connected) recomputed it as "melons_poems.<nick>.state". Saves and
    # loads then used two different files depending on when they happened, so an
    # autopoem setting made after a rehash vanished at the next restart. $::nick
    # is the CONFIGURED nick, set from the config file before any script runs and
    # never empty, so the name is stable. The old unkeyed name is still read as a
    # fallback (see load_state) so existing state carries over once.
    variable state_file
    set _mp_nick ""
    if {[info exists ::nick] && [string trim $::nick] ne ""} {
        set _mp_nick [string trim $::nick]
    } elseif {[info exists ::botnick] && [string trim $::botnick] ne ""} {
        set _mp_nick [string trim $::botnick]
    }
    # Keep the name to characters that are safe in a filename regardless of what
    # the config contains; a nick with a slash or a dot-dot must not steer the
    # path out of the working directory.
    regsub -all {[^A-Za-z0-9_.-]} $_mp_nick "_" _mp_nick
    set _mp_nick [string map {.. _} $_mp_nick]
    set state_file "melons_poems.[expr {$_mp_nick eq "" ? "" : "${_mp_nick}."}]state"
    variable state_file_legacy "melons_poems.state"
    unset _mp_nick

    # ── Config validation ─────────────────────────────────────────────────────
    # None of these knobs were checked. A typo in any of them degraded silently:
    # line_delay 0 schedules every line of a poem in the same second (an instant
    # self-flood into an excess-flood kill), a negative one is worse, and an
    # empty channel builds "PRIVMSG  :text" raw lines.
    if {![string is integer -strict $line_delay] || $line_delay < 1 || $line_delay > 60} {
        putlog "melons_poems.tcl: invalid line_delay \"$line_delay\"; forcing 3."
        set line_delay 3
    }
    if {![string is integer -strict $cooldown_secs] || $cooldown_secs < 0} {
        putlog "melons_poems.tcl: invalid cooldown_secs; forcing 120."
        set cooldown_secs 120
    }
    if {![string is integer -strict $list_cooldown_secs] || $list_cooldown_secs < 0} {
        putlog "melons_poems.tcl: invalid list_cooldown_secs; forcing 15."
        set list_cooldown_secs 15
    }
    if {![string is integer -strict $poems_cooldown_secs] || $poems_cooldown_secs < 0} {
        putlog "melons_poems.tcl: invalid poems_cooldown_secs; forcing 60."
        set poems_cooldown_secs 60
    }
    if {![string is integer -strict $max_post_lines] || $max_post_lines < 1} {
        putlog "melons_poems.tcl: invalid max_post_lines; forcing 200."
        set max_post_lines 200
    }
    if {![string is integer -strict $max_paragraphs] || $max_paragraphs < 1} {
        putlog "melons_poems.tcl: invalid max_paragraphs; forcing 150."
        set max_paragraphs 150
    }
    if {![string is integer -strict $max_xml_bytes] || $max_xml_bytes < 4096} {
        putlog "melons_poems.tcl: invalid max_xml_bytes; forcing 4194304."
        set max_xml_bytes 4194304
    }
    if {![string is integer -strict $autopost_interval] ||
        $autopost_interval < 60 || $autopost_interval > 604800} {
        putlog "melons_poems.tcl: invalid autopost_interval \"$autopost_interval\"; forcing 7200."
        set autopost_interval 7200
    }
    if {[string trim $channel] eq "" || ![string match {[#&]*} $channel]} {
        putlog "melons_poems.tcl: invalid channel \"$channel\"; forcing #poets."
        set channel "#poets"
    }
    if {[string trim $poem_dir] eq ""} {
        putlog "melons_poems.tcl: empty poem_dir; forcing /home/smullen/poems."
        set poem_dir "/home/smullen/poems"
    }

    # Triggers/flags actually registered with `bind` last time this file ran,
    # preserved across reloads. The unbind block at the bottom uses THESE, not
    # the current values: unbinding by the current config is a guaranteed no-op
    # the moment a trigger or flag is edited, which would leave the old bind
    # permanently live alongside the new one -- a doubled !poem for the life of
    # the process.
    variable bound
    if {![info exists bound]} { set bound {} }
}

# Bindings now live at the BOTTOM of this file, after every proc exists.
# They used to be registered here, ahead of the proc definitions, with a comment
# claiming the opposite. `bind` resolves its handler lazily so that worked in the
# normal case -- but if any later line of this file raised an error mid-source,
# the binds were already live and pointed at procs that had never been defined,
# so every !poem in the channel raised "invalid command name" instead of the
# command simply being absent. See the bind block at the end.

##############################################################################
# Internal helpers
##############################################################################

proc MelonPoems::all_stems {} {
    variable poem_index
    return [lsort -dictionary [array names poem_index]]
}

proc MelonPoems::path_for {stem} {
    variable poem_dir
    return [file join $poem_dir "${stem}.docx"]
}

# Seconds left on the channel-wide cooldown, or 0 if it has expired. Pure — no
# side effects — so any path (channel or DCC) can consult it without emitting a
# channel message. check_ratelimit wraps this with the public "Please wait"
# notice; dcc_poem reports privately over the partyline instead. Neither checker
# stamps — call stamp_ratelimit only once a poem has actually posted, so a failed
# lookup (typo) or unreadable file costs the requester nothing.
proc MelonPoems::cooldown_remaining {} {
    variable cooldown_secs
    variable last_cmd_time
    set remaining [expr {$cooldown_secs - ([unixtime] - $last_cmd_time)}]
    if {$remaining < 0} { set remaining 0 }
    return $remaining
}

# Public !poem wrapper: returns 1 if a poem may post now, or 0 and posts a
# per-host-throttled "please wait" notice to the channel if the cooldown is active.
proc MelonPoems::check_ratelimit {chan uhost} {
    set remaining [MelonPoems::cooldown_remaining]
    if {$remaining > 0} {
        # Throttle this rejection notice per-host (same budget as !poems / failed
        # lookups). Without this, spamming !poem during an active cooldown makes
        # the bot emit one "Please wait" line per request — a self-inflicted flood.
        if {[MelonPoems::check_list_ratelimit [string tolower $uhost]]} {
            puthelp "PRIVMSG $chan :Please wait ${remaining}s before requesting another poem."
        }
        return 0
    }
    return 1
}

# Start the cooldown clock.  Called only after a poem has actually begun posting.
# The poem streams one line every line_delay seconds, so $extra is the number of
# seconds until the final line lands; stamping last_cmd_time at that finish moment
# makes the cooldown begin when the poem ENDS (not when it starts), which also
# prevents a second !poem from interleaving lines into a long poem still posting.
proc MelonPoems::stamp_ratelimit {{extra 0}} {
    variable last_cmd_time
    set last_cmd_time [expr {[unixtime] + $extra}]
}

# True while a poem is still streaming its lines to the channel. post_poem stamps
# posting_until to the moment the final line lands, so every posting path can ask
# "is a poem already going?" and refuse to start a second one on top of it.
proc MelonPoems::is_posting {} {
    variable posting_until
    return [expr {[unixtime] < $posting_until}]
}

# Strip control characters (IRC formatting/color codes, CTCP \001, etc.) from a
# string before it is echoed back to a channel, so a requester can't use the
# bot to render spoofed formatting.  Legitimate poem titles never contain these.
proc MelonPoems::sanitize {s} {
    regsub -all {[[:cntrl:]]} $s "" s
    return $s
}

# Per-host throttle for !poems and failed !poem lookups.  Returns 1 if the host
# may proceed (and stamps it), 0 if it is still within the cooldown window.
# Keyed on the lowercased user@host so one user's spam doesn't penalize others.
proc MelonPoems::check_list_ratelimit {key} {
    variable list_cooldown_secs
    variable last_list_time
    set now [unixtime]
    # Bound the throttle table: unique user@hosts otherwise accumulate for the
    # life of the bot (slow memory exhaustion on busy networks). Once it grows
    # past 256 entries, drop every record already outside the cooldown window —
    # an expired entry carries no state, so this never changes throttle behavior.
    if {[array size last_list_time] > 256} {
        foreach k [array names last_list_time] {
            if {($now - $last_list_time($k)) >= $list_cooldown_secs} {
                unset last_list_time($k)
            }
        }
        # Still over budget means every entry is live, so the sweep above freed
        # nothing — and it would run again, O(n), on every subsequent command.
        # Drop the table wholesale. Losing throttle state for a single 15 s
        # window is cheaper than unbounded growth plus a full scan per request.
        # Pattern form: clears every element but leaves the array variable in
        # place, so the namespace link established by [variable] stays valid.
        if {[array size last_list_time] > 256} {
            array unset last_list_time *
        }
    }
    if {[info exists last_list_time($key)] &&
        ([expr {$now - $last_list_time($key)}] < $list_cooldown_secs)} {
        return 0
    }
    set last_list_time($key) $now
    return 1
}

# Seconds left on the channel-wide !poems listing flood timer, or 0 if expired.
# Pure — no side effects — mirroring cooldown_remaining for !poem.
proc MelonPoems::poems_cooldown_remaining {} {
    variable poems_cooldown_secs
    variable poems_last_list_time
    set remaining [expr {$poems_cooldown_secs - ([unixtime] - $poems_last_list_time)}]
    if {$remaining < 0} { set remaining 0 }
    return $remaining
}

# Bot-wide flood gate for the !poems listing. Returns 1 if the list may be
# emitted now, or 0 (and sends a per-host-throttled "please wait" NOTICE to the
# requesting nick) if the flood timer is still active. The rejection notice
# reuses the short per-host list budget so that spamming !poems during the
# window can't turn the "please wait" line itself into a flood — same trick
# check_ratelimit uses for !poem.
proc MelonPoems::check_poems_ratelimit {nick uhost} {
    set remaining [MelonPoems::poems_cooldown_remaining]
    if {$remaining > 0} {
        if {[MelonPoems::check_list_ratelimit [string tolower $uhost]]} {
            puthelp "NOTICE $nick :The poem list was just sent — please wait ${remaining}s."
        }
        return 0
    }
    return 1
}

# Start the !poems listing flood timer. Called only after a listing has actually
# been emitted, so a filtered request that matched nothing costs nothing.
proc MelonPoems::stamp_poems_ratelimit {} {
    variable poems_last_list_time
    set poems_last_list_time [unixtime]
}

proc MelonPoems::decode_entities {text} {
    # string map is used here intentionally — regsub replacement strings treat
    # \& as "whole match", so &amp; -> \& would re-insert the match, not a
    # literal ampersand.  string map has no such special characters.
    # &amp; is last so we don't double-decode &amp;lt; etc.
    # Smart quotes and common typographic entities are decoded defensively:
    # Word usually stores them as literal UTF-8 in word/document.xml, but some
    # editors emit numeric character references instead, so we handle both.
    #
    # IMPORTANT: \u escapes are NOT processed inside brace-quoted strings in
    # Tcl, so the Unicode replacements are produced with [format %c ...] and
    # assembled into the map as a plain list rather than a braced literal.
    set map [list \
        {&lt;}    {<}    \
        {&gt;}    {>}    \
        {&apos;}  {'}    \
        {&quot;}  "\"" \
        {&#160;}  { }    \
        {&#xA0;}  { }    \
        {&#39;}   {'}    \
        {&#x27;}  {'}    \
        {&#x22;}  "\"" \
        {&#x26;}  {&}    \
        {&#8203;} {}     \
        {&#x200B;} {}    \
        {&#8216;} [format %c 0x2018] \
        {&#8217;} [format %c 0x2019] \
        {&#8220;} [format %c 0x201C] \
        {&#8221;} [format %c 0x201D] \
        {&#8211;} [format %c 0x2013] \
        {&#8212;} [format %c 0x2014] \
        {&#8230;} [format %c 0x2026] \
        {&#x2018;} [format %c 0x2018] \
        {&#x2019;} [format %c 0x2019] \
        {&#x201C;} [format %c 0x201C] \
        {&#x201D;} [format %c 0x201D] \
        {&#x2013;} [format %c 0x2013] \
        {&#x2014;} [format %c 0x2014] \
        {&#x2026;} [format %c 0x2026] \
        {&amp;}   {&}    \
    ]
    return [string map $map $text]
}

# Read a DOCX and return a list of line strings.
#
# DOCX text lives in word/document.xml as a sequence of <w:p>...</w:p>
# paragraphs.  Each line of the poem is its own paragraph; a blank stanza line
# is a paragraph with no <w:t> run (its inner text is empty).  In-paragraph soft
# breaks (<w:br/>, from Shift+Enter) and <w:cr/> are treated as line breaks and
# <w:tab/> becomes a space.
#
# NOTE: a plain search for "<w:p" also matches <w:pPr>, <w:pStyle>, etc., so a
# match is only accepted when the character after "<w:p" is a tag delimiter
# (">", "/", or whitespace).  In practice the real <w:p> open tag always precedes
# its nested children, so once we jump past each </w:p> those nested tags are
# already consumed — the delimiter check is belt-and-suspenders.
#
# Every paragraph is returned, including the first (the poem title), so the poem
# posts exactly as it reads in the DOCX — no paragraphs are dropped or rewritten.
proc MelonPoems::read_docx {path} {
    variable max_xml_bytes

    # First gate: reject an implausibly large *container* up front. This is a
    # cheap pre-filter only — it does NOT bound how much data unzip can produce,
    # because a small compressed stream can expand by orders of magnitude.
    if {[catch {file size $path} sz] || $sz > 2097152} {
        putlog "MelonPoems: refusing [file tail $path] — unreadable size or > 2 MB."
        return {}
    }

    # Second (real) gate: read the DECOMPRESSED word/document.xml through a pipe
    # and stop after at most max_xml_bytes. [exec] would slurp the entire output
    # into memory first, so a decompression bomb could OOM the bot before any
    # later cap applies; a capped [read] bounds resident memory to the limit no
    # matter how large the entry decompresses to. stderr is discarded so unzip's
    # own warnings never land in the content; the child's non-zero exit surfaces
    # at [close] and is deliberately ignored (a "warning" exit still yields valid
    # XML on stdout — we validate the payload below instead of trusting the code).
    if {[catch {open [list |unzip -p $path word/document.xml 2>/dev/null] r} chan]} {
        putlog "MelonPoems: cannot read [file tail $path]: $chan"
        return {}
    }
    fconfigure $chan -translation binary
    # Read one byte past the cap so we can tell "exactly at the limit" from
    # "over the limit"; memory stays bounded to max_xml_bytes + 1.
    set raw [read $chan [expr {$max_xml_bytes + 1}]]
    catch {close $chan}
    if {[string length $raw] > $max_xml_bytes} {
        putlog "MelonPoems: refusing [file tail $path] — word/document.xml decompresses past ${max_xml_bytes} bytes (possible zip bomb)."
        return {}
    }
    set xml [encoding convertfrom utf-8 $raw]

    # If unzip failed (bad/renamed file, missing entry) stdout is empty or junk
    # and won't contain the WordprocessingML root — treat that as "no poem".
    if {![string match {*<w:document*} $xml]} {
        return {}
    }

    regsub -all {\r\n|\r} $xml "\n" xml

    set lines {}
    set pos 0
    set xmllen [string length $xml]

    while {$pos < $xmllen} {
        set tagstart [string first "<w:p" $xml $pos]
        if {$tagstart < 0} break

        # Reject <w:pPr>, <w:pStyle>, etc. — require a delimiter after "<w:p".
        set after [string index $xml [expr {$tagstart + 4}]]
        if {$after ne ">" && $after ne "/" && $after ne " " && $after ne "\t" && $after ne "\n"} {
            set pos [expr {$tagstart + 4}]
            continue
        }

        set tagend [string first ">" $xml $tagstart]
        if {$tagend < 0} break

        set fulltag [string range $xml $tagstart $tagend]

        if {[string index $fulltag end] eq ">" && [string index $fulltag [expr {[string length $fulltag] - 2}]] eq "/"} {
            # Self-closing <w:p/> — blank stanza line
            lappend lines ""
            set pos [expr {$tagend + 1}]
        } else {
            # Paired <w:p ...>content</w:p>
            set closestart [string first "</w:p>" $xml [expr {$tagend + 1}]]
            if {$closestart < 0} break

            set inner [string range $xml [expr {$tagend + 1}] [expr {$closestart - 1}]]
            # In-paragraph line breaks become a newline sentinel BEFORE stripping
            # other inline tags, so adjacent text nodes are not silently joined.
            regsub -all {<w:br[^>]*/?>}  $inner "\n" inner
            regsub -all {<w:cr[^>]*/?>}  $inner "\n" inner
            regsub -all {<w:tab[^>]*/?>} $inner " "  inner
            # Strip remaining inline tags (w:r, w:rPr, w:t, w:pPr, ...)
            regsub -all {<[^>]+>} $inner "" text
            set text [MelonPoems::decode_entities $text]

            # A single <w:p> may hold multiple logical lines if the author
            # used a soft break (<w:br/>) instead of a new paragraph.
            foreach subline [split $text "\n"] {
                lappend lines [string trim $subline]
            }
            set pos [expr {$closestart + 6}]   ;# length of "</w:p>"
        }
    }

    # Strip trailing blank lines; keep internal blanks for stanza spacing
    while {[llength $lines] > 0 && [lindex $lines end] eq ""} {
        set lines [lrange $lines 0 end-1]
    }
    return $lines
}

proc MelonPoems::find_stem {query} {
    variable poem_index
    set q [string tolower [string trim $query]]

    foreach stem [array names poem_index] {
        if {[string tolower $stem] eq $q} { return $stem }
    }
    foreach stem [array names poem_index] {
        if {[string tolower $poem_index($stem)] eq $q} { return $stem }
    }
    set q_safe [string map {\\ \\\\ * \\* ? \\? [ \\[ ] \\]} $q]
    foreach stem [lsort [array names poem_index]] {
        if {[string match "${q_safe}*" [string tolower $poem_index($stem)]]} { return $stem }
    }
    foreach stem [lsort [array names poem_index]] {
        if {[string first $q [string tolower $poem_index($stem)]] >= 0} { return $stem }
    }
    return ""
}

# Removed: MelonPoems::shuffle (Fisher-Yates). It was the last surviving piece of
# the no-repeat "deck" selector, which was taken out by request -- random_stem
# below picks uniformly with [rand] and never shuffled anything. Nothing called
# it; it was dead code.

# Pick a random poem, uniformly, each time. No history is kept — the same poem
# can come up twice in a row. (The old no-repeat "deck" was removed by request.)
# Returns "" only when there are no poems at all.
proc MelonPoems::random_stem {} {
    set stems [MelonPoems::all_stems]
    set n [llength $stems]
    if {$n == 0} { return "" }
    return [lindex $stems [expr {int(rand() * $n)}]]
}

# Post a poem to the channel.
# utimer takes SECONDS (integer). We schedule each line line_delay seconds
# apart so the whole poem flows in cleanly without flooding.
#
# IRC limits messages to 512 BYTES total; ~400 bytes is the safe PRIVMSG body
# limit once the PRIVMSG prefix is accounted for.  The limit is bytes on the
# wire, not characters: UTF-8 poem text (em dashes, smart quotes, box-drawing)
# is 2–3 bytes per character, so measuring characters lets a "short" line blow
# past 512 and get silently truncated by the server.  Splits are still made at
# CHARACTER boundaries (never mid-codepoint) and prefer word boundaries.
proc MelonPoems::byte_len {s} {
    return [string length [encoding convertto utf-8 $s]]
}

# Split a single space-free token that is itself larger than $max bytes into
# byte-budgeted pieces, cutting only on whole-character boundaries so a multi-
# byte codepoint is never severed. Index-based single forward pass: each
# character is measured exactly once across the whole call, so this is O(n).
proc MelonPoems::hard_split {s max} {
    set out {}
    set n [string length $s]
    set i 0
    while {$i < $n} {
        set b 0
        set j $i
        while {$j < $n} {
            set cb [string length [encoding convertto utf-8 [string index $s $j]]]
            if {$b + $cb > $max} break
            incr b $cb
            incr j
        }
        if {$j == $i} { incr j }   ;# forward progress (a single char wider than $max)
        lappend out [string range $s $i [expr {$j - 1}]]
        set i $j
    }
    return $out
}

proc MelonPoems::irc_safe_lines {line {max 400}} {
    # Fast path: the whole line already fits in the byte budget.
    if {[MelonPoems::byte_len $line] <= $max} { return [list $line] }

    # SECURITY (CWE-407 — algorithmic-complexity DoS): wrap in ONE linear pass.
    # The previous version re-measured a growing prefix and re-copied the
    # shrinking tail for every output line — O(n^2), and every [byte_len]
    # re-encoded the entire remaining line to UTF-8. A poem whose
    # word/document.xml is a single multi-megabyte paragraph passes every size
    # gate (container < 2 MB, decompressed < 4 MB) yet drove this proc to
    # convert tens of gigabytes of string, hanging the bot's single-threaded
    # event loop — and, because autopost picks poems at random, it re-fires
    # with no user action at all. Greedily packing space-split words is O(n);
    # a token longer than the budget is hard-split (also O(n)).
    set result {}
    set cur ""
    set curbytes 0
    foreach word [split $line " "] {
        if {$word eq ""} { continue }   ;# collapse runs of spaces
        set wbytes [MelonPoems::byte_len $word]
        if {$wbytes > $max} {
            if {$cur ne ""} { lappend result $cur; set cur ""; set curbytes 0 }
            foreach piece [MelonPoems::hard_split $word $max] { lappend result $piece }
            continue
        }
        if {$cur eq ""} {
            set cur $word
            set curbytes $wbytes
        } elseif {$curbytes + 1 + $wbytes <= $max} {
            append cur " " $word
            incr curbytes [expr {1 + $wbytes}]
        } else {
            lappend result $cur
            set cur $word
            set curbytes $wbytes
        }
    }
    if {$cur ne ""} { lappend result $cur }
    return $result
}

# Pack a list of titles into comma-separated lines, each no longer than $max
# BYTES.  Used by !poems so the listing fills each IRC line up to a fixed width
# instead of a fixed count of titles.  A single title longer than $max is
# emitted on its own line rather than truncated.
#
# Bytes, not characters: IRC's limit is bytes on the wire, and this proc used to
# measure characters. Every title in the current index is ASCII so the two agreed,
# but one non-ASCII title (a smart apostrophe in "Don't Look Behind", an em dash)
# would let a "90-character" line exceed the real budget and be truncated by the
# server. Matching irc_safe_lines' unit removes that latent trap.
proc MelonPoems::pack_titles {titles {max 90}} {
    set lines {}
    set cur ""
    set curbytes 0
    foreach t $titles {
        set tbytes [MelonPoems::byte_len $t]
        if {$cur eq ""} {
            set cur $t
            set curbytes $tbytes
        } elseif {$curbytes + 2 + $tbytes <= $max} {
            append cur ", " $t
            incr curbytes [expr {2 + $tbytes}]
        } else {
            lappend lines $cur
            set cur $t
            set curbytes $tbytes
        }
    }
    if {$cur ne ""} { lappend lines $cur }
    return $lines
}

# Emit one scheduled poem line to the channel.
#
# Every poem line is scheduled as [list MelonPoems::emit_line $text] rather than
# [list putserv "PRIVMSG $channel :$text"] purely so post_cancel has an
# unambiguous marker to sweep on. Matching the old raw PRIVMSG text meant
# post_cancel would also kill utimers belonging to ANY other script posting to
# the same channel, and it interpolated $channel into a [string match] pattern —
# harmless for "#poets", but silently broken the day the channel name contains a
# glob character. Matching a proc name we own has neither problem.
proc MelonPoems::emit_line {text} {
    variable channel
    putserv "PRIVMSG $channel :$text"
}

# Returns the number of seconds until the poem finishes posting (a positive
# integer) on success, or 0 on any failure (unreadable file, empty content,
# missing index entry). Callers use a nonzero result to decide whether to start
# the public cooldown, and use the value itself to start it at the finish moment.
proc MelonPoems::post_poem {stem} {
    variable channel
    variable line_delay
    variable poem_index
    variable poem_separator
    variable posting_until
    variable max_post_lines
    variable max_paragraphs

    # Hardening: refuse any stem that isn't in the index BEFORE touching the
    # filesystem. Every current caller already passes only index stems; this
    # makes that a hard guarantee for any future caller as well.
    if {![info exists poem_index($stem)]} {
        puthelp "PRIVMSG $channel :Error: no index entry for stem \"[MelonPoems::sanitize $stem]\""
        return 0
    }

    set path [MelonPoems::path_for $stem]
    if {![file readable $path]} {
        puthelp "PRIVMSG $channel :Error: cannot read [file tail $path]"
        return 0
    }

    set lines [MelonPoems::read_docx $path]
    # Drop every blank line so spacing is uniform across all poems — some DOCX
    # files carry blank stanza paragraphs and some don't, which made the random
    # posts look inconsistent. Stanza breaks can't be invented for poems that
    # lack them, so the consistent choice is no internal gaps anywhere.
    set lines [lsearch -all -inline -not -exact $lines ""]
    if {[llength $lines] == 0} {
        puthelp "PRIVMSG $channel :Error: no content found in ${stem}.docx"
        return 0
    }

    # Input-side cap on PARAGRAPHS. This bounds the wrapping work, not the
    # channel output -- one paragraph can wrap into several IRC lines, so the
    # figure that actually bounds what reaches the channel is max_post_lines,
    # enforced on the wrapped result below. The literal 150 was duplicated in
    # two comments and the code; it is one variable now.
    if {[llength $lines] > $max_paragraphs} {
        putlog "MelonPoems: ${stem}.docx has [llength $lines] paragraphs — truncating to $max_paragraphs."
        set lines [lrange $lines 0 [expr {$max_paragraphs - 1}]]
    }

    # Schedule each line line_delay seconds after the previous.  The title (first
    # paragraph) leads, followed immediately by a divider rule, lines post
    # flush-left exactly as written, and a divider rule is appended as the final
    # line so each poem is closed off in the channel.
    # Lines longer than ~400 bytes (UTF-8) are split at word boundaries first.
    set i 1
    set title_posted 0
    set truncated 0
    foreach line $lines {
        # Defense-in-depth: strip control characters (CTCP \001, IRC color/
        # format codes, stray CR/LF) from poem content before it reaches the
        # raw IRC line, so a corrupted or tampered DOCX can't inject protocol
        # data. Legitimate poem text never contains these. A line that was
        # nothing but control bytes is skipped rather than posted empty.
        set line [MelonPoems::sanitize $line]
        if {$line eq ""} { continue }
        # Per-paragraph character cap. This alone does NOT bound the poem's
        # output — see max_post_lines — because 1000 characters can wrap into
        # eight 400-byte IRC lines. It just keeps any single paragraph sane
        # before wrapping; the real ceiling is enforced on the wrapped result.
        if {[string length $line] > 1000} {
            set line [string range $line 0 999]
        }
        foreach safe_line [MelonPoems::irc_safe_lines $line] {
            # Count the WRAPPED lines, which is what actually reaches the channel.
            if {$i > $max_post_lines} { set truncated 1; break }
            utimer [expr {$i * $line_delay}] [list MelonPoems::emit_line $safe_line]
            incr i
        }
        if {$truncated} { break }
        # Divider right after the title (the first paragraph that survived
        # sanitizing), one slot before the poem body begins.
        if {!$title_posted} {
            utimer [expr {$i * $line_delay}] [list MelonPoems::emit_line $poem_separator]
            incr i
            set title_posted 1
        }
    }
    if {$truncated} {
        putlog "MelonPoems: ${stem}.docx wrapped past ${max_post_lines} IRC lines — output truncated."
    }
    # Closing divider is only scheduled if the hard output ceiling allows it.
    # This keeps the maximum scheduled IRC lines bounded, including separators.
    if {$i <= $max_post_lines} {
        utimer [expr {$i * $line_delay}] [list MelonPoems::emit_line $poem_separator]
        incr i
    }
    # The divider is the final scheduled message, so (i-1) * line_delay is the
    # number of seconds until the poem (divider included) finishes posting.
    set duration [expr {($i - 1) * $line_delay}]
    # Mark the channel busy until that finish moment so no other path (manual
    # !poem, .poem, or autopost) starts a second poem while this one streams.
    set posting_until [expr {[unixtime] + $duration}]
    # Return the duration so the caller can start the cooldown at that finish moment.
    return $duration
}

##############################################################################
# !poem  [title]
##############################################################################
proc MelonPoems::pub_poem {nick uhost hand chan text} {
    variable channel
    if {[string tolower $chan] ne [string tolower $channel]} { return }

    # Never start a poem while one is already streaming to the channel — even if
    # it was started by autopost or a DCC .poem. The lines would interleave. The
    # notice is throttled per host so spamming !poem can't flood the channel.
    if {[MelonPoems::is_posting]} {
        if {[MelonPoems::check_list_ratelimit [string tolower $uhost]]} {
            puthelp "PRIVMSG $chan :A poem is already posting — please wait for it to finish."
        }
        return
    }

    if {![MelonPoems::check_ratelimit $chan $uhost]} { return }

    # Announce the request on the partyline (console level "o"). Nick, host and
    # channel are logged; the query is sanitized and length-capped first so no
    # control chars or overlong junk can reach the partyline.
    #
    # This deliberately runs AFTER the throttles. It used to fire for every
    # !poem seen, ahead of every check — which meant unauthenticated channel
    # input drove unbounded writes to the logfile (default eggdrop logfiles
    # include level "o") and unbounded partyline noise, at whatever rate the
    # server let a client send. Requests that pass the throttles are already
    # rate-limited, so logging here is bounded by construction.
    # Defense-in-depth: nick/uhost are relayed by the IRC server, which should
    # never pass control characters — but every other string this script logs
    # is sanitized, so these get the same treatment before touching the log.
    set who "[MelonPoems::sanitize $nick] ([MelonPoems::sanitize $uhost])"
    set req [string range [MelonPoems::sanitize [string trim $text]] 0 79]
    if {$req eq ""} {
        putloglev o * "MelonPoems: !poem (random) from $who in $chan"
    } else {
        putloglev o * "MelonPoems: !poem \"$req\" from $who in $chan"
    }

    # Hardening: cap the query length. The longest real title is well under
    # 40 characters; this bounds how much junk the bot will echo back in the
    # "No poem found" notice and keeps the fuzzy-match loops cheap.
    set query [string range [MelonPoems::sanitize [string trim $text]] 0 79]

    if {$query eq ""} {
        set stem [MelonPoems::random_stem]
        if {$stem eq ""} {
            puthelp "PRIVMSG $chan :No poems are available right now."
            putlog "MelonPoems: !poem found no poems in $::MelonPoems::poem_dir"
            return
        }
    } else {
        set stem [MelonPoems::find_stem $query]
        if {$stem eq ""} {
            if {[MelonPoems::check_list_ratelimit [string tolower $uhost]]} {
                puthelp "PRIVMSG $chan :No poem found matching \"$query\" — try !poems for the full list."
            }
            return
        }
    }

    # Stamp the cooldown only when a poem actually posts — a typo or unreadable
    # file returns 0 and costs the requester nothing.  The cooldown begins when
    # the poem FINISHES (post_poem returns its duration in seconds), so a long
    # poem can't be overlapped by the next request.
    set post_secs [MelonPoems::post_poem $stem]
    if {$post_secs} {
        MelonPoems::stamp_ratelimit $post_secs
    }
}

##############################################################################
# !poems  [letter]
##############################################################################
proc MelonPoems::pub_poemshelp {nick uhost hand chan text} {
    variable channel
    if {[string tolower $chan] ne [string tolower $channel]} { return }

    # Cheap, low-value command -- reuse the same short per-host throttle as
    # the !poems listing rather than adding another timer/state pair.
    if {![MelonPoems::check_list_ratelimit [string tolower $uhost]]} { return }

    # Help text corrections: !autopoem is bound with the "o" flag, so it is OPS
    # only, not "owner only" as this used to say -- an op reading that would not
    # have tried the command they actually have. !poemshelp itself, the status
    # and interval subcommands, the partyline .poem, and the two cooldowns were
    # all undocumented here.
    variable poem_index
    variable cooldown_secs
    puthelp "NOTICE $nick :\002Melon's Poems -- commands:\002"
    puthelp "NOTICE $nick :  \002!poem\002              -- post a random poem"
    puthelp "NOTICE $nick :  \002!poem <title>\002      -- post a poem by title or filename (fuzzy match)"
    puthelp "NOTICE $nick :  \002!poems\002             -- list all [array size poem_index] indexed poems (sent to you by notice)"
    puthelp "NOTICE $nick :  \002!poems <letter>\002    -- list poems starting with that letter"
    puthelp "NOTICE $nick :  \002!poemshelp\002         -- this list"
    puthelp "NOTICE $nick :  \002!autopoem on \[min\]\002 / \002off\002 / \002status\002 / \002interval <min>\002 -- auto-posting (ops only)"
    puthelp "NOTICE $nick :  Partyline: \002.poem \[title\]\002, and \002.autopoem\002 with the same subcommands."
    puthelp "NOTICE $nick :  !poem is limited to one poem per ${cooldown_secs}s channel-wide, counted from the moment a poem finishes posting; a typo costs nothing."
}

proc MelonPoems::pub_poems {nick uhost hand chan text} {
    variable channel
    variable poem_index
    if {[string tolower $chan] ne [string tolower $channel]} { return }

    # Bot-wide flood timer for the listing (checked first, like !poem's
    # cooldown): stops the ~34-line dump being triggered again and again by
    # different users in the same window. Posts one per-host-throttled notice
    # while active, then falls through to the short per-host throttle below.
    if {![MelonPoems::check_poems_ratelimit $nick $uhost]} { return }

    if {![MelonPoems::check_list_ratelimit [string tolower $uhost]]} { return }

    # Announce the listing request on the partyline (console level "o"). As in
    # pub_poem, this runs after the throttles rather than before them, so it
    # cannot be used to flood the logfile or the partyline.
    # Same defense-in-depth as pub_poem: sanitize server-relayed identifiers.
    set who "[MelonPoems::sanitize $nick] ([MelonPoems::sanitize $uhost])"
    set flt [string range [MelonPoems::sanitize [string trim $text]] 0 79]
    if {$flt eq ""} {
        putloglev o * "MelonPoems: !poems (full list) from $who in $chan"
    } else {
        putloglev o * "MelonPoems: !poems \"$flt\" from $who in $chan"
    }

    set filter [MelonPoems::sanitize [string trim $text]]

    set titles {}
    foreach stem [MelonPoems::all_stems] {
        lappend titles $poem_index($stem)
    }
    set titles [lsort -dictionary $titles]

    if {$filter ne ""} {
        set fl [string toupper [string index $filter 0]]
        set filtered {}
        foreach t $titles {
            if {[string toupper [string index $t 0]] eq $fl} {
                lappend filtered $t
            }
        }
        if {[llength $filtered] == 0} {
            puthelp "NOTICE $nick :No poems found starting with \"$fl\"."
            return
        }
        puthelp "NOTICE $nick :\002Poems starting with $fl ([llength $filtered]):\002"
        # Up to 90 characters of titles per line
        foreach safe [MelonPoems::pack_titles $filtered 90] {
            puthelp "NOTICE $nick :$safe"
        }
        # A real multi-line listing went out — start the channel-wide flood timer.
        MelonPoems::stamp_poems_ratelimit
        return
    }

    set count [llength $titles]
    puthelp "NOTICE $nick :\002Melon's Poems — $count total\002 (use (!poem) to post a random poem or (!poem title of poem) for the one you request):"

    # Up to 90 characters of titles per line
    foreach safe [MelonPoems::pack_titles $titles 90] {
        puthelp "NOTICE $nick :$safe"
    }
    # Full list went out — start the channel-wide flood timer.
    MelonPoems::stamp_poems_ratelimit
}

##############################################################################
# DCC partyline:  .poem [title]
##############################################################################
proc MelonPoems::dcc_poem {hand idx text} {
    variable channel
    variable poem_index

    if {[catch {botonchan $channel} on] || !$on} {
        putdcc $idx "I'm not on $channel right now, so there is nowhere to post."
        return
    }

    # Don't start a poem on top of one already streaming to the channel.
    if {[MelonPoems::is_posting]} {
        putdcc $idx "A poem is already posting to $::MelonPoems::channel — wait for it to finish."
        return
    }

    # Honour the same channel-wide cooldown the public !poem uses, so .poem can't
    # be used to bypass it and flood the channel.
    #
    # The override IS a privilege check. This bind is `bind dcc - "poem"`, so any
    # partyline account reaches it, and the override was previously ungated: once
    # a poem finished, a flagless user could issue it again immediately, forever,
    # giving unlimited channel posting to the lowest-privilege account on the bot.
    # It now requires the +o flag, matching !autopoem / .autopoem.
    #
    # The keyword is "-force", not a bare word, so it cannot shadow a title:
    # ".poem force" prefix-matched "Forced Rage" and ".poem now" could never
    # reach the poem "Now". A leading dash collides with nothing in the index.
    set force 0
    set trimmed [string trim $text]
    if {[string tolower $trimmed] eq "-force"} {
        if {![matchattr $hand o]} {
            putdcc $idx "The channel cooldown override needs the +o flag."
            return
        }
        set force 1
        set trimmed ""
    }
    if {!$force} {
        set remaining [MelonPoems::cooldown_remaining]
        if {$remaining > 0} {
            if {[matchattr $hand o]} {
                putdcc $idx "Channel cooldown active — ${remaining}s left. Use \".poem -force\" to override."
            } else {
                putdcc $idx "Channel cooldown active — ${remaining}s left."
            }
            return
        }
    } else {
        putlog "MelonPoems: .poem cooldown override by $hand"
    }

    # Same 80-character cap as pub_poem: partyline users are semi-trusted, but
    # the query is echoed back and walked through the fuzzy-match loops, and
    # there is no reason this path should accept unbounded input when the
    # public one doesn't. The longest real title is well under 40 characters.
    set query [string range [MelonPoems::sanitize $trimmed] 0 79]

    if {$query eq ""} {
        set stem [MelonPoems::random_stem]
        if {$stem eq ""} {
            putdcc $idx "No poems found."
            return
        }
    } else {
        set stem [MelonPoems::find_stem $query]
        if {$stem eq ""} {
            putdcc $idx "No poem found matching: $query"
            return
        }
    }

    putdcc $idx "Posting \"$poem_index($stem)\" to $::MelonPoems::channel..."
    # Stamp the cooldown at the poem's finish moment (post_poem returns its
    # duration in seconds), matching pub_poem, so the next request from any path
    # is held off until this poem ends plus the cooldown window.
    set post_secs [MelonPoems::post_poem $stem]
    if {$post_secs} {
        MelonPoems::stamp_ratelimit $post_secs
    }
}

##############################################################################
# Auto-post scheduler
##############################################################################

# Cancel any pending auto-post timer (safe to call when no timer is active).
# Sweeps the core's timer table for our command rather than trusting a stored
# handle, so a timer armed by an earlier load is never left orphaned.
proc MelonPoems::autopost_cancel {} {
    foreach t [timers] {
        if {[lindex $t 1] eq "MelonPoems::autopost_tick"} {
            catch {killtimer [lindex $t 2]}
        }
    }
}

# Number of autopost timers currently armed in the core.
proc MelonPoems::autopost_armed {} {
    set n 0
    foreach t [timers] {
        if {[lindex $t 1] eq "MelonPoems::autopost_tick"} { incr n }
    }
    return $n
}

# Cancel every queued poem line and clear the "posting" marker.
#
# post_poem schedules every poem line (and the closing divider) with [utimer],
# which lives in the eggdrop CORE, so this sweeps the core's timer table for
# our own `MelonPoems::emit_line <text>` marker. Used on .restart only: on a
# .rehash the queued lines AND posting_until both survive, so the poem just
# finishes and is_posting() keeps any other poem from starting on top of it.
# [utimers] returns {seconds command id} entries, same shape as [timers].
# [string match] is used rather than [lindex $cmd 0] because another script's
# queued command is not guaranteed to be a well-formed Tcl list.
proc MelonPoems::post_cancel {} {
    foreach u [utimers] {
        if {[string match "MelonPoems::emit_line *" [lindex $u 1]]} {
            catch {killutimer [lindex $u 2]}
        }
    }
    variable posting_until
    set posting_until 0
}

# Persist enabled flag + interval so the setting survives .rehash and restart.
# Written atomically (temp file + rename) so a crash mid-write can't truncate
# the live file. Failures are logged, never fatal (e.g. read-only filesystem).
proc MelonPoems::save_state {} {
    variable state_file
    variable autopost_enabled
    variable autopost_interval
    if {[catch {
        set tmp "${state_file}.tmp"
        # O_EXCL + mode 0600 instead of a plain "w". The temp name is predictable
        # and lives in the bot's working directory, so on a shared host another
        # local account could pre-plant a symlink there and have the bot write
        # through it. EXCL refuses to open an existing path — including a
        # symlink — so the worst case is a logged failure, not a clobbered file.
        catch {file delete -- $tmp}
        set fh [open $tmp {WRONLY CREAT TRUNC EXCL} 0600]
        puts $fh "enabled $autopost_enabled"
        puts $fh "interval $autopost_interval"
        close $fh
        file rename -force -- $tmp $state_file
    } err]} {
        putlog "MelonPoems: could not save autopoem state to $state_file: $err"
    }
}

# Restore persisted state if the file exists. Every value is validated; an
# absent file, unreadable file, or any bad line falls back to the defaults
# already set above rather than erroring out at load time.
#
# SECURITY: this is the read-side mirror of the symlink defense in save_state,
# and it was previously unhardened. [open $state_file r] FOLLOWS a symlink, and
# the old unbounded [read] slurped whatever it pointed at — so on the same
# shared host save_state already defends against, a local attacker could plant
# melons_poems.state -> /dev/zero (endless read: the bot OOMs at every load and
# rehash) or -> a writerless FIFO (the open itself blocks forever, wedging the
# single-threaded event loop before the script finishes loading). Three layers:
#   1. [file type] uses lstat, so a symlink reports "link" and is refused
#      outright — the state file is only ever a plain file the bot wrote.
#   2. NONBLOCK on the open so a FIFO raced into place between the check and
#      the open (the check alone is TOCTOU) cannot block; a regular file is
#      unaffected by the flag. The channel is set back to blocking reads after
#      the open — for a plain file they never block, and if the path is a FIFO
#      NONBLOCK has already made the open itself return instead of hanging.
#   3. The read is capped. The legitimate file is two short lines; 4 KB is
#      generous, and anything the cap truncates fails key validation below.
proc MelonPoems::load_state {} {
    variable state_file
    variable state_file_legacy
    variable autopost_enabled
    variable autopost_interval
    # One-time carry-over: state written before the nick-keyed name was fixed
    # (see the state_file comment) lives under the old unkeyed name. Read from it
    # when the current name doesn't exist yet. state_file itself is NOT
    # reassigned -- the next save_state must write the new name, or the bot would
    # keep using the shared legacy file it was just moved off.
    set src $state_file
    if {![file exists $src] && [file exists $state_file_legacy]} {
        set src $state_file_legacy
    }
    if {![file exists $src]} { return }
    # [catch] with a variable name always sets it: on success ftype holds the
    # type, on failure it holds the error message — either reads fine in a log.
    if {[catch {file type $src} ftype] || $ftype ne "file"} {
        putlog "MelonPoems: refusing autopoem state at $src — not a regular file ($ftype)."
        return
    }
    if {[catch {
        set fh [open $src {RDONLY NONBLOCK}]
        fconfigure $fh -blocking 1
        set data [read $fh 4096]
        close $fh
    } err]} {
        putlog "MelonPoems: could not read autopoem state from $src: $err"
        return
    }
    foreach line [split $data "\n"] {
        set line [string trim $line]
        if {$line eq ""} { continue }
        # Split on the first space only — avoids Tcl list parsing on the value.
        set sp [string first " " $line]
        if {$sp < 0} { continue }
        set key [string range $line 0 [expr {$sp - 1}]]
        set val [string trim [string range $line [expr {$sp + 1}] end]]
        switch -- $key {
            "enabled" {
                if {$val eq "0" || $val eq "1"} { set autopost_enabled $val }
            }
            "interval" {
                if {[string is integer -strict $val] && $val >= 60 && $val <= 604800} {
                    set autopost_interval $val
                }
            }
        }
    }
}

# autopost_interval is stored in SECONDS but eggdrop's [timer] takes MINUTES.
# Every conversion site used bare integer division, which truncates: an interval
# of 90 s armed [timer 1] (60 s) and, worse, anything under 60 s armed [timer 0].
# Validation keeps the interval at 60 s or more now, so timer 0 is unreachable --
# this rounds to the nearest minute and still floors at 1 so no future edit can
# reintroduce it.
proc MelonPoems::interval_mins {} {
    variable autopost_interval
    set m [expr {($autopost_interval + 30) / 60}]
    if {$m < 1} { set m 1 }
    return $m
}

# Called by the timer every autopost_interval seconds.
proc MelonPoems::autopost_tick {} {
    variable autopost_enabled
    variable channel

    if {!$autopost_enabled} { return }

    # Not on the channel (disconnected, kicked, mid-netsplit): lines sent now
    # are lost or queued against a channel the bot isn't in. Defer the same
    # way as below and post once the bot is back.
    if {[catch {botonchan $channel} on] || !$on} {
        MelonPoems::autopost_cancel
        timer 1 MelonPoems::autopost_tick
        return
    }

    # If a poem is still streaming to the channel (a long manual !poem, a .poem,
    # or a previous autopost that ran long relative to a short interval), don't
    # post on top of it. Re-check in a minute and post once the channel is free.
    # This defers — never skips — the auto-post until the current poem finishes.
    if {[MelonPoems::is_posting]} {
        putlog "MelonPoems autopost: a poem is still posting — deferring until it finishes."
        # Sweep before arming, here and below. The tick that is running has
        # already fired so it leaves nothing behind, but an out-of-band
        # autopost_start (an op running !autopoem interval, a rehash restoring
        # state) can have armed one in the meantime -- without the sweep both
        # survive and the bot auto-posts twice per interval, compounding on
        # every repeat. autopost_cancel matches on the command, so it is exact.
        MelonPoems::autopost_cancel
        timer 1 MelonPoems::autopost_tick
        return
    }

    set stem [MelonPoems::random_stem]
    if {$stem eq ""} {
        putlog "MelonPoems autopost: no poems found in $::MelonPoems::poem_dir — skipping."
    } else {
        putlog "MelonPoems autopost: posting \"$::MelonPoems::poem_index($stem)\""
        MelonPoems::post_poem $stem
    }

    # Re-arm for the next cycle
    MelonPoems::autopost_cancel
    timer [MelonPoems::interval_mins] MelonPoems::autopost_tick
}

# Arm (or re-arm) the auto-post timer.
proc MelonPoems::autopost_start {} {
    MelonPoems::autopost_cancel
    timer [MelonPoems::interval_mins] MelonPoems::autopost_tick
    putlog "MelonPoems autopost: started — interval [MelonPoems::interval_mins] minutes."
}

# ── !autopoem  (channel — ops only: global or #poets "o" flag) ───────────────
# Usage:
#   !autopoem on              — enable and start the timer
#   !autopoem on <min>        — enable, set the interval (minutes), and start
#   !autopoem off             — disable and cancel the timer
#   !autopoem status          — report current state and interval
#   !autopoem interval <min>  — change the interval (minutes)
proc MelonPoems::pub_autopoem {nick uhost hand chan text} {
    variable channel
    variable autopost_enabled
    variable autopost_interval

    if {[string tolower $chan] ne [string tolower $channel]} { return }

    # \S+ tokenizing, not [split [string trim $text]]: split's default delimiter
    # set is applied per-CHARACTER, so a run of more than one space/tab (e.g.
    # "on  5") produces an empty-string element in the middle of the list,
    # silently breaking [lindex $args 1] -- "on  5" would leave the interval
    # unset with no error rather than setting it to 5 minutes. Same fix already
    # applied in masterhelp.tcl's cmd for the identical bug.
    set args [regexp -all -inline {\S+} $text]
    set cmd  [string tolower [lindex $args 0]]

    switch -- $cmd {
        "on" {
            set mins [lindex $args 1]
            if {$mins ne ""} {
                if {![string is integer -strict $mins] || $mins < 1 || $mins > 10080} {
                    puthelp "PRIVMSG $chan :Usage: !autopoem on \[minutes\] (1–10080)"
                    return
                }
                set autopost_interval [expr {$mins * 60}]
            }
            set autopost_enabled 1
            MelonPoems::autopost_start
            puthelp "PRIVMSG $chan :Auto-poem: \002ON\002 — posting every [MelonPoems::interval_mins] minutes."
            MelonPoems::save_state
        }
        "off" {
            set autopost_enabled 0
            MelonPoems::autopost_cancel
            puthelp "PRIVMSG $chan :Auto-poem: \002OFF\002 — timer stopped."
            MelonPoems::save_state
        }
        "status" {
            set state [expr {$autopost_enabled ? "ON" : "OFF"}]
            puthelp "PRIVMSG $chan :Auto-poem is \002$state\002 — interval [MelonPoems::interval_mins] min."
        }
        "interval" {
            set mins [lindex $args 1]
            if {![string is integer -strict $mins] || $mins < 1 || $mins > 10080} {
                puthelp "PRIVMSG $chan :Usage: !autopoem interval <minutes> (1–10080)"
                return
            }
            set autopost_interval [expr {$mins * 60}]
            puthelp "PRIVMSG $chan :Auto-poem interval set to $mins minutes."
            if {$autopost_enabled} { MelonPoems::autopost_start }
            MelonPoems::save_state
        }
        default {
            puthelp "PRIVMSG $chan :Usage: !autopoem on \[minutes\]|off|status|interval <minutes>"
        }
    }
}

# ── .autopoem  (DCC partyline) ────────────────────────────────────────────────
proc MelonPoems::dcc_autopoem {hand idx text} {
    variable autopost_enabled
    variable autopost_interval

    # \S+ tokenizing, not [split [string trim $text]] -- same multi-space bug
    # and same fix as pub_autopoem above (and as masterhelp.tcl's cmd).
    set args [regexp -all -inline {\S+} $text]
    set cmd  [string tolower [lindex $args 0]]

    switch -- $cmd {
        "on" {
            set mins [lindex $args 1]
            if {$mins ne ""} {
                if {![string is integer -strict $mins] || $mins < 1 || $mins > 10080} {
                    putdcc $idx "Usage: .autopoem on \[minutes\] (1-10080)"
                    return
                }
                set autopost_interval [expr {$mins * 60}]
            }
            set autopost_enabled 1
            MelonPoems::autopost_start
            putdcc $idx "Auto-poem: ON — posting every [MelonPoems::interval_mins] minutes."
            MelonPoems::save_state
        }
        "off" {
            set autopost_enabled 0
            MelonPoems::autopost_cancel
            putdcc $idx "Auto-poem: OFF — timer stopped."
            MelonPoems::save_state
        }
        "status" {
            set state [expr {$autopost_enabled ? "ON" : "OFF"}]
            putdcc $idx "Auto-poem is $state — interval [MelonPoems::interval_mins] min."
        }
        "interval" {
            set mins [lindex $args 1]
            if {![string is integer -strict $mins] || $mins < 1 || $mins > 10080} {
                putdcc $idx "Usage: .autopoem interval <minutes> (1-10080)"
                return
            }
            set autopost_interval [expr {$mins * 60}]
            putdcc $idx "Auto-poem interval set to $mins minutes."
            if {$autopost_enabled} { MelonPoems::autopost_start }
            MelonPoems::save_state
        }
        default {
            putdcc $idx "Usage: .autopoem on \[minutes\]|off|status|interval <minutes>"
        }
    }
}

# Restore persisted state and make sure exactly one autopost timer is armed
# when autopoem is on (none when it is off).
#
# A poem that is mid-post is left alone: its queued lines and posting_until
# both survive a .rehash, so it finishes and nothing can start on top of it.
# (This used to call post_cancel here, cutting the poem off half-way through on
# every .rehash -- including one triggered by editing some other script.)
#
# An autopost countdown that is already running is KEPT. Re-arming it here
# restarted the full interval on every load, so a bot rehashed more often than
# its autopoem interval (hourly rehash, 2-hour interval) never auto-posted.
#
# It stays wired to eggdrop's `rehash` event rather than relying only on this
# file re-executing, so it also runs if a future edit reintroduces an early
# return at the top of the file. Running twice per rehash is harmless.
proc MelonPoems::on_rehash {type} {
    MelonPoems::load_state
    if {!$MelonPoems::autopost_enabled} {
        MelonPoems::autopost_cancel
    } elseif {[MelonPoems::autopost_armed] != 1} {
        MelonPoems::autopost_start
    }
}

# .restart is the other reload path and it does NOT fire the `rehash` event, so
# the sweep above never ran for it: a .restart issued while a poem was streaming
# left every queued emit_line utimer alive in the core, and the freshly-sourced
# script -- seeing posting_until reset -- would happily start another poem on top
# of them. That is the same interleaved double-post that gets the bot excess-
# flooded, just triggered by .restart instead of .rehash. `prerestart` fires
# before the scripts are re-sourced, which is exactly when the old timers must
# go; the tail of this file then re-arms from persisted state.
proc MelonPoems::on_prerestart {type} {
    MelonPoems::post_cancel
    MelonPoems::autopost_cancel
}

catch { unbind evnt - rehash MelonPoems::on_rehash }
catch { unbind evnt - prerestart MelonPoems::on_prerestart }
bind evnt - rehash MelonPoems::on_rehash
bind evnt - prerestart MelonPoems::on_prerestart

##############################################################################
# Bindings — registered last, so every handler above is already defined.
#
# Each bind is recorded in MelonPoems::bound as {type flags trigger proc} and
# that record is what gets unbound on the next load. Unbinding by the literal
# values written here (what this file used to do) silently fails the moment a
# trigger or flag is edited -- the old registration was made under the OLD
# values and stays live, so the bot answers !poem twice for the rest of the
# process's life. Tracking the real registration makes an edit-and-rehash a
# clean replacement.
##############################################################################
foreach _mp_b $MelonPoems::bound {
    catch { unbind [lindex $_mp_b 0] [lindex $_mp_b 1] [lindex $_mp_b 2] [lindex $_mp_b 3] }
}
catch { unset _mp_b }
set MelonPoems::bound {}

foreach _mp_b {
    {pub o|o "!autopoem" MelonPoems::pub_autopoem}
    {pub - "!poem"      MelonPoems::pub_poem}
    {pub - "!poems"     MelonPoems::pub_poems}
    {pub - "!poemshelp" MelonPoems::pub_poemshelp}
    {dcc - "poem"       MelonPoems::dcc_poem}
    {dcc o "autopoem"   MelonPoems::dcc_autopoem}
} {
    lassign $_mp_b _mp_t _mp_f _mp_trig _mp_proc
    if {[catch {bind $_mp_t $_mp_f $_mp_trig $_mp_proc} _mp_err]} {
        putlog "MelonPoems: failed to bind $_mp_t $_mp_trig: $_mp_err"
    } else {
        lappend MelonPoems::bound [list $_mp_t $_mp_f $_mp_trig $_mp_proc]
    }
}
catch { unset _mp_b }
catch { unset _mp_t }
catch { unset _mp_f }
catch { unset _mp_trig }
catch { unset _mp_proc }
catch { unset _mp_err }

# Restore state and (re)arm autopost once on every load.
MelonPoems::on_rehash load

putlog "MelonPoems: loaded — [array size MelonPoems::poem_index] poems indexed. Channel: $MelonPoems::channel, state: $MelonPoems::state_file"

##############################################################################
# END melons_poems.tcl
##############################################################################
