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
# bowling.tcl -- Ten-pin bowling game for Eggdrop / IRC
#
# Implements standard USBC ten-pin bowling scoring rules:
#   https://bowl.com/rules/usbc-playing-rules
#
#   - A game is 10 frames. Each frame gives you up to two balls to knock
#     down all 10 pins.
#   - STRIKE  (all 10 pins on the first ball): frame score = 10 + the pins
#     knocked down on your next TWO balls. Frame ends immediately.
#   - SPARE   (all 10 pins over two balls): frame score = 10 + the pins
#     knocked down on your next ONE ball.
#   - OPEN FRAME (pins left standing after two balls): frame score = the
#     simple total of the two balls.
#   - 10th FRAME: if you strike or spare, you get bonus ball(s) (a 3rd
#     ball) so the strike/spare bonus can always be resolved within the
#     frame. Pins are reset to a fresh rack for each bonus ball.
#   - PERFECT GAME: 12 strikes in a row (all ten frames) = 300, the
#     maximum possible score.
#
# This script simulates each "ball" for the player with weighted random
# pin knockdowns, tracks the roll-by-roll history, and scores it using
# the standard cumulative bowling algorithm.
#
# Install: drop this file in your eggdrop scripts/ dir and add
#              source scripts/bowling.tcl
#          to your eggdrop config, then .rehash or restart.
#
# Per-channel control (channel op or bot master): the game only responds
# in enabled channels.
#   !bowl enable|disable [#channel|default|*]  -- turn bowling on/off
#   !bowl active [#channel|default|*]          -- check current state (no
#                                                  flags required)
# enable/disable/active are always checked first, even in a disabled
# channel, so a channel can never lock out its own re-enable command.
# The "channels" list near the top of the ::bowling namespace below is
# consulted only once, the first time this script ever runs (no state
# file yet), to seed the initial enabled channels -- after that, use the
# commands above instead of editing it and rehashing.
#
# Also before loading: decide how (if at all) a player should be told
# they've hit a cooldown, via the "floodnotice_method" variable below --
# stay silent, notice the channel, NOTICE the player, or PRIVMSG the
# player. Default is "off" (silent), unchanged from before this option
# existed.
#
# Hardening notes (things this script deliberately guards against):
#   - Command text from IRC is never passed through a Tcl list command
#     (lindex/etc.) without first going through [split], because a raw
#     user string with unbalanced braces/quotes can throw and abort the
#     handler.
#   - The high-score file is written with [list] so nicks/channels can
#     never corrupt the file format, and read back inside a [catch] so
#     one bad/edited line can't take the whole script down on load.
#   - Rolls are rate-limited per nick+channel to blunt flood/spam clients.
#   - The "score" and "best" commands (always available, no game-state
#     change, and "score" alone sends 3 lines) have their own separate
#     per nick+channel cooldown for the same reason.
#   - Simulated pin counts are clamped to a sane 0..pins-standing range
#     before being recorded, so the scoring state machine can never see
#     an out-of-range value.
#   - Whether (and how) a throttled player is told about it is one
#     GLOBAL setting -- floodnotice_method -- applied uniformly to every
#     cooldown in this script, with its own separate rate limit
#     (floodnotice_cooldown_ms) so the notice itself can never turn into
#     a second flood vector. See floodnotice_method and notify_throttled
#     below.
#
# Commands (public, in-channel). The prefix shown here ("!") comes from
# the "cmdprefix" variable below, which drives both the actual bind and
# the live help text the script sends in-channel -- change it there if
# you ever need to match a different bot's trigger convention:
#   !bowl start           - start a new game for you in this channel
#   !bowl                  - bowl your next ball (bare command, no args)
#   !bowl score            - show your current scorecard
#   !bowl quit              - abandon your current game
#   !bowl best               - show the channel's best game on record
#   !bowl help                - show a one-line command reminder
#   !bowlhelp [topic]          - fuller, topic-based help (start|roll|score|best|channel)
#   !bowl enable|disable [#channel|default|*] - channel op/master: turn bowling on/off
#   !bowl active [#channel|default|*]         - check whether bowling is on
#############################################################################

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
# saved data lives in <eggdrop>/data, see datadir.tcl
source [file join [file dirname [file normalize [info script]]] datadir.tcl]
namespace eval ::bowling {
    ;# This bot's pub dispatch expects the trigger character INCLUDED in the
    ;# bind mask (same convention as this pack's other scripts, e.g.
    ;# baseball.tcl's "!bb") -- the bind below therefore uses pubcmd/
    ;# helptrigger literally, "!" and all, not a bare "bowl"/"bowlhelp".
    ;#
    ;# Every knob in this config block is meant to be hand-edited and picked
    ;# up with a rehash: "variable NAME; set NAME value" applies it on every
    ;# load. Live state further down is declared bare and only initialised
    ;# when missing, so a rehash keeps it.
    variable cmdprefix; set cmdprefix "!"

    ;# The only public command word this script binds. There is
    ;# deliberately no separate "roll" command -- bare "!bowl" (no
    ;# argument) doubles as "bowl your next ball" while a game is active,
    ;# so one command word covers start/roll/score/quit/best.
    ;#
    ;# Actually derived from cmdprefix (not a second independent literal):
    ;# the file header promises that editing cmdprefix "drives both the
    ;# actual bind and the live help text", but pubcmd/helptrigger used to
    ;# be their own hardcoded "!bowl"/"!bowlhelp" strings -- editing
    ;# cmdprefix alone changed only the interpolated ${cmdprefix}bowl help
    ;# text (e.g. to ".bowl start") while the real bind stayed on the old
    ;# "!bowl", so the bot's own help would tell people to type a command
    ;# that no longer worked. Building both from the live cmdprefix value
    ;# is what actually makes that promise true.
    variable pubcmd; set pubcmd "${cmdprefix}bowl"

    ;# Standalone "!bowlhelp [topic]" trigger, built from cmdprefix the same
    ;# way pubcmd is, so it moves with it if cmdprefix is ever changed --
    ;# see pubcmd above. Separate from the existing "!bowl help" one-liner
    ;# below (which stays, unchanged, as a quick reminder) -- this is the
    ;# fuller, topic-based help other games in this pack expose their own
    ;# way.
    variable helptrigger; set helptrigger "${cmdprefix}bowlhelp"

    ;# CHANNEL RESTRICTION: the game only responds in enabled channels --
    ;# see enabled_default/enabled_bychan below for the runtime, persisted
    ;# version of this. "channels" here is now consulted only ONCE, the
    ;# very first time this script runs with no bowling_channels.txt state
    ;# file yet: every channel listed here is seeded as explicitly enabled,
    ;# so an existing install keeps working exactly as configured after
    ;# upgrading, with nothing further to do. After that first run, use
    ;# "!bowl enable/disable [#channel|default|*]" instead of editing this
    ;# and rehashing -- see load_chanstate.
    variable channels; set channels {#yourchannel}

    ;# Per-channel on/off scoping, same shape as the other games in this
    ;# pack: enabled_default is the global fallback for a channel with no
    ;# explicit override, enabled_bychan holds those overrides (keyed by
    ;# lowercased channel). Both persist to chanstatefile below, and are
    ;# guarded so a rehash (which re-sources this file) doesn't wipe a
    ;# runtime toggle back to a config default.
    variable enabled_default
    if {![info exists enabled_default]} { set enabled_default 0 }
    variable enabled_bychan
    if {![array exists enabled_bychan]} { array set enabled_bychan {} }
    variable chanstatefile; set chanstatefile [file join [::datadir::dir bowling bowling_channels.txt* bowling_scores.txt*] bowling_channels.txt]

    ;# file used to persist the channel high-score table across restarts.
    ;# Deliberately a fixed constant, never built from user/channel input,
    ;# so there is no path-traversal surface here.
    variable scoresfile; set scoresfile [file join [::datadir::dir bowling] bowling_scores.txt]

    ;# minimum milliseconds between rolls, per nick+channel, to stop a
    ;# script/flood-client from hammering the bot and the channel with
    ;# rapid-fire bare "!bowl" triggers.
    variable rollcooldown_ms; set rollcooldown_ms 1200

    ;# GLOBAL output delivery mode for normal bowling replies.
    ;# channel = public, notice = private NOTICE, private = private MSG.
    variable reply_mode; set reply_mode "notice"

    ;# GLOBAL setting for how (and whether) a throttled player is told
    ;# they're being rate-limited. Applies uniformly to every cooldown in
    ;# this script -- the roll cooldown (throttle_ok, below) and the
    ;# score/best cooldown (cmd_throttle_ok, below) -- so there is exactly
    ;# one knob to change delivery behavior instead of one per command.
    ;# See notify_throttled for where this is actually consumed.
    ;#
    ;#   "off"     - stay completely silent (original behavior). Default,
    ;#               since silence is what this script always did before
    ;#               this option existed.
    ;#   "channel" - PRIVMSG the channel, addressed to the nick. Simplest,
    ;#               but this is the one option that itself adds channel
    ;#               traffic -- picking this while flooding is exactly the
    ;#               scenario floodnotice_cooldown_ms below exists to
    ;#               contain.
    ;#   "notice"  - IRC NOTICE sent directly to the nick. Never touches
    ;#               the channel at all; the conventional "tell the user,
    ;#               don't spam the room" choice.
    ;#   "private" - PRIVMSG sent directly to the nick (a private query --
    ;#               same target as "notice", just a regular message
    ;#               instead of a NOTICE, for bots/clients where NOTICE is
    ;#               handled oddly).
    variable floodnotice_method; set floodnotice_method "off"

    ;# Minimum gap, in ms, between repeated flood notices to the SAME
    ;# nick+channel, regardless of how many throttled attempts land in
    ;# between. Without this, a client hammering a throttled command would
    ;# get -- and, on "channel", the channel would see -- one notice per
    ;# rejected attempt, which turns the notice itself into the flood this
    ;# whole feature exists to prevent.
    variable floodnotice_cooldown_ms; set floodnotice_cooldown_ms 5000

    ;# last-notified timestamps for the floodnotice_cooldown_ms throttle
    ;# above, keyed by "channel,nick"
    variable floodnotified
    array set floodnotified {}

    ;# Set to 1 to turn on command tracing in the partyline log: one line per
    ;# bind invocation (with the raw argument), plus a line whenever a command
    ;# is ignored for being off the configured channel list.
    ;#
    ;# That tracing used to be unconditional. It earns its keep exactly once --
    ;# while you are proving eggdrop actually reaches this bind at all -- and
    ;# is pure log noise on every single command forever after, on a bot that
    ;# may well be logging to disk. Off by default; flip it to 1 when
    ;# something is not firing and you need to see whether the bind is even
    ;# reached.
    ;#
    ;# The ERROR line in pub_bowl is deliberately NOT gated by this: eggdrop's
    ;# bind dispatcher wraps handlers in its own catch and swallows Tcl errors
    ;# silently, so that log line is the only thing that would ever tell you a
    ;# handler blew up. It must stay on regardless.
    variable debug; set debug 0

    # per-game state, keyed by "channel,nick"
    variable game
    array set game {}

    # last-roll timestamps for flood control, keyed by "channel,nick"
    variable lastroll
    array set lastroll {}

    # channel high scores, keyed by LOWERCASED channel; value is {nick score date}
    variable highscore
    array set highscore {}

    ;# How long a finished/abandoned game's state is kept before it is swept.
    ;# Not zero, so "!bowl score" still works for a while after the last ball.
    variable gc_idle_secs; set gc_idle_secs 3600
    ;# Throttles the sweep itself so it walks the arrays at most once a minute.
    variable lastsweep 0

    ;# last-use timestamps for the read-only, always-available commands
    ;# (score/best), keyed by "channel,nick" -- separate from lastroll/
    ;# rollcooldown_ms above so checking your scorecard doesn't eat the
    ;# cooldown window for your next actual roll.
    variable cmdlastuse
    array set cmdlastuse {}
    variable cmdcooldown_ms; set cmdcooldown_ms 1500
}

;# Validate the config above at load time (same defensive pattern the other
;# game scripts in this set use). A bogus reply_mode used to fall into
;# send_reply's infinite-recursion bug (see send_reply below); a bogus
;# cooldown value feeds straight into a numeric "<" comparison in
;# throttle_ok/cmd_throttle_ok/should_notify_flood and would throw there
;# ("expected integer") on every single roll/score/best call instead of
;# surfacing as a clear message at load time.
if {[lsearch -exact {channel notice private} $::bowling::reply_mode] < 0} {
    putlog "bowling.tcl: invalid reply_mode \"$::bowling::reply_mode\"; forcing notice."
    set ::bowling::reply_mode "notice"
}
if {![string is integer -strict $::bowling::rollcooldown_ms] || $::bowling::rollcooldown_ms < 0} {
    putlog "bowling.tcl: invalid rollcooldown_ms \"$::bowling::rollcooldown_ms\"; forcing 1200."
    set ::bowling::rollcooldown_ms 1200
}
if {![string is integer -strict $::bowling::floodnotice_cooldown_ms] || $::bowling::floodnotice_cooldown_ms < 0} {
    putlog "bowling.tcl: invalid floodnotice_cooldown_ms \"$::bowling::floodnotice_cooldown_ms\"; forcing 5000."
    set ::bowling::floodnotice_cooldown_ms 5000
}
if {![string is integer -strict $::bowling::cmdcooldown_ms] || $::bowling::cmdcooldown_ms < 0} {
    putlog "bowling.tcl: invalid cmdcooldown_ms \"$::bowling::cmdcooldown_ms\"; forcing 1500."
    set ::bowling::cmdcooldown_ms 1500
}
if {![string is integer -strict $::bowling::gc_idle_secs] || $::bowling::gc_idle_secs < 0} {
    putlog "bowling.tcl: invalid gc_idle_secs \"$::bowling::gc_idle_secs\"; forcing 3600."
    set ::bowling::gc_idle_secs 3600
}

;# Trace logging, off unless the "debug" config variable above is set.
proc ::bowling::debuglog {msg} {
    variable debug
    if {$debug} { putlog "bowling.tcl: $msg" }
}

;# Strip the C0 control bytes (CTCP \001, bold \002, colour \003, reset \017
;# and the rest of 0x00-0x1f) and cap the length, for any user-supplied string
;# that gets echoed back into the channel.
proc ::bowling::sanitize {s {maxlen 32}} {
    regsub -all {[\x00-\x1f]} $s "" s
    return [string range $s 0 [expr {$maxlen - 1}]]
}

# ---------------------------------------------------------------------------
# Per-channel enable/disable persistence
# ---------------------------------------------------------------------------
proc ::bowling::channel_enabled {chan} {
    variable enabled_default
    variable enabled_bychan
    set lchan [string tolower $chan]
    if {[info exists enabled_bychan($lchan)]} { return $enabled_bychan($lchan) }
    return $enabled_default
}

proc ::bowling::save_chanstate {} {
    variable enabled_default
    variable enabled_bychan
    variable chanstatefile
    ;# Same atomic temp-file + rename pattern as save_scores, and for the
    ;# same reason: a crash or full disk mid-write must never leave a
    ;# half-written state file that then mis-reports every channel's state
    ;# on the next load.
    set tmp ""
    if {[catch {
        set fh [::datadir::temp $chanstatefile tmp]
        puts $fh [list default [expr {$enabled_default ? "on" : "off"}]]
        foreach c [array names enabled_bychan] {
            puts $fh [list channel $c [expr {$enabled_bychan($c) ? "on" : "off"}]]
        }
        close $fh
        ::datadir::commit $tmp $chanstatefile
    } err]} {
        catch {close $fh}
        catch {file delete -- $tmp}
        putlog "bowling.tcl: ERROR saving $chanstatefile: $err"
        return 0
    }
    return 1
}

proc ::bowling::load_chanstate {} {
    variable enabled_default
    variable enabled_bychan
    variable chanstatefile
    variable channels
    if {[file exists $chanstatefile]} {
        if {[catch {::datadir::reader $chanstatefile} fh]} {
            putlog "bowling.tcl: ERROR reading $chanstatefile: $fh"
            return
        }
        while {[gets $fh line] >= 0} {
            set line [string trim $line]
            if {$line eq ""} { continue }
            if {[catch {llength $line} n] || $n < 2} { continue }
            set kind [lindex $line 0]
            if {$kind eq "default"} {
                set enabled_default [expr {[lindex $line 1] eq "on"}]
            } elseif {$kind eq "channel" && $n >= 3} {
                set enabled_bychan([string tolower [lindex $line 1]]) [expr {[lindex $line 2] eq "on"}]
            }
        }
        close $fh
        return
    }
    ;# First run, no state file yet: seed overrides from the old hardcoded
    ;# "channels" list so an existing install isn't silently disabled
    ;# everywhere after upgrading -- see the comment above "channels".
    foreach c $channels {
        set enabled_bychan([string tolower $c]) 1
    }
    save_chanstate
}

;# Admin-gated: turn a channel (or the global default) on/off. Target syntax
# matches the other scripts in this pack: "#channel", "default", or "*"
# (every channel with an existing override, plus the default).
proc ::bowling::cmd_channel_toggle {chan nick host hand on target} {
    variable enabled_default
    variable enabled_bychan
    set target [sanitize [string trim $target] 64]
    if {$target eq ""} { set target $chan }
    ;# "default"/"*" change every channel: bot masters only. A named channel
    ;# must be one the bot knows, and an op may only change a channel they
    ;# are opped in. (Any op of ANY channel used to be able to switch bowling
    ;# off bot-wide, or add an override for any made-up name -- each one a
    ;# new array entry and state-file line.)
    set master [expr {$hand ne "" && $hand ne "*" && [matchattr $hand n]}]
    if {$target eq "*" || $target eq "default"} {
        set ok $master
    } elseif {![validchan $target]} {
        if {[cmd_throttle_ok $chan $nick]} {
            putserv "PRIVMSG $chan :$nick: Not a channel I'm on: $target"
        }
        return
    } else {
        set ok [expr {$master || [isop $nick $target]}]
    }
    if {!$ok} {
        if {[cmd_throttle_ok $chan $nick]} {
            putserv "PRIVMSG $chan :$nick: You need ops in that channel (or bot master for default/*) to do that."
        }
        return
    }
    set word [expr {$on ? "enabled" : "disabled"}]
    if {$target eq "*"} {
        set enabled_default $on
        foreach c [array names enabled_bychan] { set enabled_bychan($c) $on }
        putserv "PRIVMSG $chan :$nick: Bowling $word for the default and every channel with an override."
    } elseif {$target eq "default"} {
        set enabled_default $on
        putserv "PRIVMSG $chan :$nick: Bowling $word by default for channels with no override."
    } else {
        set enabled_bychan([string tolower $target]) $on
        putserv "PRIVMSG $chan :$nick: Bowling $word for $target."
    }
    save_chanstate
}

proc ::bowling::cmd_channel_active {chan nick target} {
    variable enabled_default
    variable enabled_bychan
    ;# Anyone can ask and the target is echoed: throttled and cleaned.
    if {![cmd_throttle_ok $chan $nick]} { return }
    set target [sanitize [string trim $target] 64]
    if {$target eq ""} { set target $chan }
    if {$target eq "*"} {
        putserv "PRIVMSG $chan :Default: [expr {$enabled_default ? {on} : {off}}], [array size enabled_bychan] channel override(s)"
        return
    }
    if {$target eq "default"} {
        putserv "PRIVMSG $chan :Default: [expr {$enabled_default ? {on} : {off}}]"
        return
    }
    set lchan [string tolower $target]
    if {[info exists enabled_bychan($lchan)]} {
        putserv "PRIVMSG $chan :$target: [expr {$enabled_bychan($lchan) ? {on} : {off}}] (explicit override; default is [expr {$enabled_default ? {on} : {off}}])"
    } else {
        putserv "PRIVMSG $chan :$target: [expr {$enabled_default ? {on} : {off}}] (using default; no channel override set)"
    }
}

# ---------------------------------------------------------------------------
# Flood-notice delivery (see floodnotice_method / floodnotice_cooldown_ms)
# ---------------------------------------------------------------------------
;# Rate limiter for the notice itself, independent of rollcooldown_ms/
;# cmdcooldown_ms above. Those gate the ACTION (rolling, checking score);
;# this gates the NOTIFICATION about being throttled, so a flood/spam
;# client hammering a throttled command can't also hammer out one notice
;# per attempt -- especially important for floodnotice_method "channel",
;# where every notice is itself a line in the channel.
proc ::bowling::should_notify_flood {chan nick} {
    variable floodnotified
    variable floodnotice_cooldown_ms
    set k [key $chan $nick]
    set now [clock milliseconds]
    if {[info exists floodnotified($k)]} {
        if {[expr {$now - $floodnotified($k)}] < $floodnotice_cooldown_ms} {
            return 0
        }
    }
    set floodnotified($k) $now
    return 1
}

;# Every normal reply goes through here, routed by reply_mode. puthelp:
;# the slow queue, so game chatter can't crowd out the bot's other output.
proc ::bowling::send_reply {chan nick msg} {
    variable reply_mode
    switch -- $reply_mode {
        "notice" { puthelp "NOTICE $nick :$msg" }
        "private" { puthelp "PRIVMSG $nick :$msg" }
        default { puthelp "PRIVMSG $chan :$msg" }
    }
}

;# Single choke point for telling a player they've been rate-limited, per
;# floodnotice_method ("off", the default, stays silent).
proc ::bowling::notify_throttled {chan nick} {
    variable floodnotice_method
    if {$floodnotice_method eq "off"} { return }
    if {![should_notify_flood $chan $nick]} { return }
    switch -- $floodnotice_method {
        "channel" {
            putserv "PRIVMSG $chan :$nick: slow down -- you're doing that too fast."
        }
        "notice" {
            putserv "NOTICE $nick :Slow down -- you're doing that too fast in $chan."
        }
        "private" {
            putserv "PRIVMSG $nick :Slow down -- you're doing that too fast in $chan."
        }
        default {
            ;# Unrecognized value: fail safe to silent rather than guess.
            debuglog "unknown floodnotice_method \"$floodnotice_method\" -- staying silent"
        }
    }
}

# ---------------------------------------------------------------------------
# Persistence for high scores
# ---------------------------------------------------------------------------
proc ::bowling::load_scores {} {
    variable scoresfile
    variable highscore
    if {![file exists $scoresfile]} { return }
    ;# Caught: an existing-but-unreadable file (bad permissions, a directory in
    ;# its place) threw straight out of the script load.
    if {[catch {::datadir::reader $scoresfile} fh]} {
        putlog "bowling.tcl: ERROR reading $scoresfile: $fh"
        return
    }
    while {[gets $fh line] >= 0} {
        if {[string trim $line] eq ""} { continue }
        ;# Each line is a proper Tcl list: {chan nick score date}. Reading
        ;# it with a bare lindex/lrange on possibly-hand-edited or corrupted
        ;# data can throw ("unmatched open brace" etc.), which would abort
        ;# the whole load (and thus the whole script load) on one bad line.
        ;# catch it and just skip that line instead of taking the script
        ;# down.
        if {[catch {
            set rec   $line
            set chan  [lindex $rec 0]
            set nick  [lindex $rec 1]
            set score [lindex $rec 2]
            set date  [lindex $rec 3]
            if {$chan eq "" || $nick eq "" || ![string is integer -strict $score]} {
                error "malformed record"
            }
            ;# Lowercase the key. IRC channel names are case-insensitive, and
            ;# everything else here already treats them that way (channel_allowed
            ;# compares case-insensitively, key lowercases for game/lastroll) --
            ;# but highscore was indexed by the channel exactly as written. A
            ;# record saved under "#Bowling" was then invisible to a lookup for
            ;# "#bowling", so "!bowl best" reported no games on record and the
            ;# next completed game overwrote the old high score. Lowercasing on
            ;# load also migrates any mixed-case records already in the file.
            set highscore([string tolower $chan]) [list $nick $score $date]
        } err]} {
            putlog "bowling.tcl: skipping corrupt high-score line: $err"
        }
    }
    close $fh
}

proc ::bowling::save_scores {} {
    variable scoresfile
    variable highscore
    ;# use [list] to build each line so nicks/channels/dates round-trip
    ;# safely no matter what characters they contain -- never hand-splice
    ;# untrusted strings (nick, channel) directly into the file.
    ;# Atomic replace. Opening the live file with "w" truncates it to zero
    ;# before a byte is written, so a full disk or the bot dying at that moment
    ;# left the high-score table empty or half-written. Write a temp file and
    ;# rename it into place, so the real file is only ever swapped for a
    ;# complete one and a failure leaves the previous good copy intact.
    set tmp ""
    if {[catch {
        set fh [::datadir::temp $scoresfile tmp]
        foreach chan [array names highscore] {
            set nk [lindex $highscore($chan) 0]
            set sc [lindex $highscore($chan) 1]
            set dt [lindex $highscore($chan) 2]
            puts $fh [list $chan $nk $sc $dt]
        }
        close $fh
        ::datadir::commit $tmp $scoresfile
    } err]} {
        catch {close $fh}
        catch {file delete -- $tmp}
        putlog "bowling.tcl: ERROR saving $scoresfile: $err"
        return 0
    }
    return 1
}

proc ::bowling::maybe_record_high {chan nick score} {
    variable highscore
    set chan [string tolower $chan]      ;# see load_scores
    set best 0
    if {[info exists highscore($chan)]} {
        set best [lindex $highscore($chan) 1]
    }
    if {![string is integer -strict $score]} { return 0 }
    if {$score > $best} {
        set highscore($chan) [list $nick $score [clock format [clock seconds] -format "%Y-%m-%d"]]
        save_scores
        return 1
    }
    return 0
}

# ---------------------------------------------------------------------------
# Pin-knockdown simulation
# ---------------------------------------------------------------------------
# Returns a number of pins knocked down, 0..pinsleft, weighted to feel like
# a real bowler rather than pure uniform noise.
proc ::bowling::sim_roll {pinsleft firstball} {
    set r [expr {int(rand()*100)}]
    if {$firstball} {
        # first ball of a rack: pinsleft is always 10 here.
        # NOTE: each "\} elseif \{" / "\} else \{" MUST stay glued onto the
        # same line as the preceding closing brace. A newline (even one
        # that only has a trailing ";# comment" before it) ends the "if"
        # command right there in Tcl -- the next line's bare "elseif"
        # would then be parsed as its own command and fail with
        # "invalid command name elseif". This bit the very first version
        # of this script.
        #
        # FOLLOW-UP BUG (found the hard way): the literal { and } characters
        # in this very comment, illustrating that gotcha, were themselves
        # UNESCAPED -- and Tcl's brace matching for a {...} word counts every
        # brace character it sees, comments included; it has no idea it's
        # "inside a comment" because that concept only exists for text that
        # starts a new command, not for text inside an already-open {} word.
        # Those illustrative braces prematurely closed this if's true-branch
        # body right here, and the leftover comment text ("elseif", the tiny
        # quoted "/", "else") got fed back into the if command as bogus
        # extra clauses -- producing "extra words after "else" clause in "if"
        # command" the first time this proc ever ran. Backslash-escaping a
        # brace (\{ \}) keeps it displaying normally but stops it counting
        # toward nesting -- the fix applied above and here.
        if {$r < 32} {
            return 10                                    ;# strike ~32%
        } elseif {$r < 55} {
            return [expr {7 + int(rand()*3)}]             ;# 7-9
        } elseif {$r < 82} {
            return [expr {4 + int(rand()*3)}]             ;# 4-6
        } else {
            return [expr {int(rand()*4)}]                 ;# 0-3
        }
    } else {
        # second ball: decent chance of clearing whatever is left (spare)
        if {$pinsleft <= 0} { return 0 }
        if {$r < 45} {
            return $pinsleft
        } else {
            return [expr {int(rand()*($pinsleft+1))}]
        }
    }
}

# ---------------------------------------------------------------------------
# Scoring helpers (standard USBC cumulative scoring)
# ---------------------------------------------------------------------------
# Given the flat roll-by-roll list, return the list of per-frame cumulative
# scores. A frame that cannot yet be fully resolved (bonus balls not yet
# thrown) shows "-".
proc ::bowling::frame_scores {rolls} {
    set out {}
    set idx 0
    set total 0
    for {set f 0} {$f < 10} {incr f} {
        set r1 [lindex $rolls $idx]
        if {$r1 eq ""} { lappend out "-" ; continue }
        if {$r1 == 10} {
            set r2 [lindex $rolls [expr {$idx+1}]]
            set r3 [lindex $rolls [expr {$idx+2}]]
            if {$r2 eq "" || $r3 eq ""} { lappend out "-" ; continue }
            incr total [expr {10 + $r2 + $r3}]
            lappend out $total
            incr idx 1
        } else {
            set r2 [lindex $rolls [expr {$idx+1}]]
            if {$r2 eq ""} { lappend out "-" ; continue }
            if {[expr {$r1 + $r2}] == 10} {
                set r3 [lindex $rolls [expr {$idx+2}]]
                if {$r3 eq ""} { lappend out "-" ; continue }
                incr total [expr {10 + $r3}]
                lappend out $total
            } else {
                incr total [expr {$r1 + $r2}]
                lappend out $total
            }
            incr idx 2
        }
    }
    return $out
}

proc ::bowling::total_score {rolls} {
    set scores [frame_scores $rolls]
    set last [lindex $scores end]
    if {$last eq "-"} {
        # find the last numeric entry
        for {set i [expr {[llength $scores]-1}]} {$i >= 0} {incr i -1} {
            if {[lindex $scores $i] ne "-"} { return [lindex $scores $i] }
        }
        return 0
    }
    return $last
}

# Render one frame's rolls as bowling shorthand (X, /, digits, - for gutter)
proc ::bowling::frame_symbol {frolls frameno} {
    set n [llength $frolls]
    if {$n == 0} { return "   " }
    if {$frameno < 10} {
        if {[lindex $frolls 0] == 10} { return " X " }
        set b1 [lindex $frolls 0]
        set s1 [expr {$b1 == 0 ? "-" : $b1}]
        if {$n < 2} { return "${s1}  " }
        set b2 [lindex $frolls 1]
        if {[expr {$b1+$b2}] == 10} {
            return "${s1}/ "
        } else {
            set s2 [expr {$b2 == 0 ? "-" : $b2}]
            return "${s1}${s2} "
        }
    } else {
        # 10th frame: up to 3 balls.
        #
        # Track whether each ball faces a truly fresh, full rack the same
        # way advance/do_roll do (pinsleft/firstball), rather than inferring
        # it from the PREVIOUS ball's raw value. The old check tested only
        # "$b == 10" -- unconditionally, before ever looking at $prev -- so
        # any ball that happened to clear exactly 10 pins rendered as a
        # strike "X". That is right when the ball is genuinely thrown at a
        # fresh rack (the first ball of the frame, or right after an actual
        # strike or a completed spare), but WRONG for the specific case of a
        # gutter ball (0) followed by a second ball that clears the still-
        # full rack: that is a SPARE by the rules ("-/"), not a second
        # strike, and the old code rendered it "X" -- disagreeing with the
        # in-channel announcement for the exact same roll (do_bowl_roll
        # already gets this right via its own fresh-rack tracking).
        set syms {}
        set pinsleft 10
        set fresh 1
        foreach b $frolls {
            if {$fresh && $b == 10} {
                lappend syms "X"
                set pinsleft 10
                set fresh 1
            } elseif {!$fresh && $pinsleft == $b} {
                lappend syms "/"
                set pinsleft 10
                set fresh 1
            } else {
                lappend syms [expr {$b == 0 ? "-" : $b}]
                if {$fresh} {
                    set pinsleft [expr {$pinsleft - $b}]
                    set fresh 0
                } else {
                    set pinsleft 10
                    set fresh 1
                }
            }
        }
        return [join $syms ""]
    }
}

# ---------------------------------------------------------------------------
# Game state machine
# ---------------------------------------------------------------------------
proc ::bowling::key {chan nick} { return "[string tolower $chan],[string tolower $nick]" }

proc ::bowling::new_game {chan nick} {
    variable game
    set k [key $chan $nick]
    set game($k,active)    1
    set game($k,frame)     1
    set game($k,ball)      1
    set game($k,pinsleft)  10
    set game($k,rolls)     {}
    set game($k,touched)   [clock seconds]
    unset -nocomplain game($k,ended)
    for {set f 1} {$f <= 10} {incr f} {
        set game($k,frolls,$f) {}
    }
}

;# Mark a game finished. The timestamp is what lets sweep_games know when the
;# state is safe to drop.
proc ::bowling::end_game {chan nick} {
    variable game
    set k [key $chan $nick]
    set game($k,active) 0
    set game($k,ended)  [clock seconds]
}

;# Garbage-collect finished games.
;#
;# Nothing in this script ever removed an array entry: new_game creates 15
;# entries per player (active/frame/ball/pinsleft/rolls plus ten frolls lists),
;# and finishing or quitting a game only set active to 0. Every DISTINCT
;# channel+nick that ever bowled therefore kept its state resident for the life
;# of the process -- and because nick changes produce a new key, a busy channel
;# accumulates these indefinitely. lastroll had the same problem, one entry per
;# player, never dropped.
;#
;# Re-bowling reuses the same key, so this is not a per-game leak; it is a
;# per-identity one, which is exactly the kind that goes unnoticed for months
;# and then matters.
proc ::bowling::sweep_games {} {
    variable game
    variable lastroll
    variable cmdlastuse
    variable floodnotified
    variable lastsweep
    variable gc_idle_secs
    set now [clock seconds]
    if {$now - $lastsweep < 60} { return }
    set lastsweep $now

    set dead {}
    ;# "*,active" is safe as a pattern: the metacharacter is ours, and glob
    ;# specials inside the KEY (nicks and channels may contain [ ] * ?) are
    ;# only ever matched literally against it.
    foreach k [array names game "*,active"] {
        set base [string range $k 0 end-7]      ;# strip the ",active" suffix
        if {$game($k)} {
            ;# An unfinished game whose player left, changed nick or just
            ;# stopped was never swept (only finished ones were), so it stayed
            ;# resident forever. Drop it after the same idle period.
            set touched 0
            if {[info exists game($base,touched)]} { set touched $game($base,touched) }
            if {$now - $touched > $gc_idle_secs} { lappend dead $base }
            continue
        }
        set ended 0
        if {[info exists game($base,ended)]} { set ended $game($base,ended) }
        if {$now - $ended > $gc_idle_secs} { lappend dead $base }
    }

    foreach base $dead {
        ;# Literal prefix match, never a glob built from the key: a nick or
        ;# channel containing [ ] * ? would otherwise be compiled into a
        ;# pattern and silently fail to match its own entries. Neither IRC
        ;# nicks nor channel names may contain a comma, so "chan,nick," can
        ;# never be a prefix of a different player's key.
        set prefix "$base,"
        set plen [string length $prefix]
        foreach k [array names game] {
            if {[string equal -length $plen $prefix $k]} { unset -nocomplain game($k) }
        }
        unset -nocomplain lastroll($base)
        unset -nocomplain cmdlastuse($base)
        unset -nocomplain floodnotified($base)
    }

    ;# Throttle stamps for players with no game record at all (they typed the
    ;# command but never started, or their game was already swept).
    foreach k [array names lastroll] {
        if {![info exists game($k,active)] &&
            $now - [expr {$lastroll($k) / 1000}] > $gc_idle_secs} {
            unset -nocomplain lastroll($k)
        }
    }
    ;# Same idle-age cleanup for the score/best command-cooldown stamps --
    ;# without this, cmdlastuse would grow by one entry per distinct
    ;# channel+nick forever, exactly the leak sweep_games exists to prevent.
    foreach k [array names cmdlastuse] {
        if {![info exists game($k,active)] &&
            $now - [expr {$cmdlastuse($k) / 1000}] > $gc_idle_secs} {
            unset -nocomplain cmdlastuse($k)
        }
    }
    ;# Same idle-age cleanup for the flood-notice cooldown stamps -- one
    ;# more per-identity array that would otherwise grow forever.
    foreach k [array names floodnotified] {
        if {![info exists game($k,active)] &&
            $now - [expr {$floodnotified($k) / 1000}] > $gc_idle_secs} {
            unset -nocomplain floodnotified($k)
        }
    }
}

proc ::bowling::active {chan nick} {
    variable game
    set k [key $chan $nick]
    return [expr {[info exists game($k,active)] && $game($k,active)}]
}

# Advance the frame/ball pointers after a roll has been recorded.
# Returns 1 if the game just ended (10th frame fully resolved).
proc ::bowling::advance {chan nick knocked} {
    variable game
    set k [key $chan $nick]
    set frame $game($k,frame)
    set ball  $game($k,ball)

    if {$frame < 10} {
        if {$ball == 1} {
            if {$knocked == 10} {
                # strike -- frame over, move to next frame
                incr game($k,frame)
                set game($k,ball) 1
                set game($k,pinsleft) 10
            } else {
                incr game($k,ball)
                set game($k,pinsleft) [expr {$game($k,pinsleft) - $knocked}]
            }
        } else {
            # second ball always ends a frame 1-9
            incr game($k,frame)
            set game($k,ball) 1
            set game($k,pinsleft) 10
        }
        return 0
    }

    # ---- 10th frame ----
    set frolls $game($k,frolls,10)
    set n [llength $frolls]

    if {$n == 1} {
        set b1 [lindex $frolls 0]
        if {$b1 == 10} {
            # strike on ball 1: fresh rack for ball 2
            incr game($k,ball)
            set game($k,pinsleft) 10
            return 0
        } else {
            incr game($k,ball)
            set game($k,pinsleft) [expr {10 - $b1}]
            return 0
        }
    } elseif {$n == 2} {
        set b1 [lindex $frolls 0]
        set b2 [lindex $frolls 1]
        if {$b1 == 10} {
            # first was a strike; ball 2 already thrown against a fresh rack
            if {$b2 == 10} {
                incr game($k,ball)
                set game($k,pinsleft) 10
                return 0
            } else {
                incr game($k,ball)
                set game($k,pinsleft) [expr {10 - $b2}]
                return 0
            }
        } else {
            if {[expr {$b1 + $b2}] == 10} {
                # spare -- bonus ball with a fresh rack
                incr game($k,ball)
                set game($k,pinsleft) 10
                return 0
            } else {
                # open frame -- game over, no 3rd ball
                end_game $chan $nick
                return 1
            }
        }
    } else {
        # 3rd ball just thrown -- game over regardless of outcome
        end_game $chan $nick
        return 1
    }
}

proc ::bowling::do_roll {chan nick} {
    variable game
    set k [key $chan $nick]
    set frame $game($k,frame)
    set pinsleft $game($k,pinsleft)
    ;# a full, untouched rack (pinsleft == 10) always gets "first ball"
    ;# odds -- this correctly covers frame-1-9 ball 1, and every 10th-frame
    ;# bonus ball that follows a strike or a spare (fresh rack each time).
    set firstball [expr {$pinsleft == 10}]

    set knocked [sim_roll $pinsleft $firstball]
    ;# defensive clamp: whatever sim_roll computed, it can never be
    ;# negative or exceed the pins actually standing. Guards the scoring
    ;# state machine against ever recording an out-of-range roll.
    if {$knocked < 0} { set knocked 0 }
    if {$knocked > $pinsleft} { set knocked $pinsleft }

    lappend game($k,rolls) $knocked
    lappend game($k,frolls,$frame) $knocked
    set game($k,touched) [clock seconds]

    set over [advance $chan $nick $knocked]
    return [list $knocked $over]
}

proc ::bowling::scorecard {chan nick} {
    variable game
    set k [key $chan $nick]
    set rolls $game($k,rolls)
    set fscores [frame_scores $rolls]

    set frameline "Frame: "
    set symline   "$nick : "
    set scoreline "Score: "
    for {set f 1} {$f <= 10} {incr f} {
        set frameline [format "%s%3s|" $frameline $f]
        set symline   [format "%s%3s|" $symline [frame_symbol $game($k,frolls,$f) $f]]
        set fs [lindex $fscores [expr {$f-1}]]
        set scoreline [format "%s%3s|" $scoreline $fs]
    }
    return [list $frameline $symline $scoreline]
}

# ---------------------------------------------------------------------------
# Help
# ---------------------------------------------------------------------------
;# "!bowlhelp [topic]" -- one proc, one switch, built directly into this
;# script the same way "!bowl help" already is, rather than a second file
;# that could drift out of sync with the real commands. cmdprefix is
;# interpolated into every line so the text always matches whatever this
;# bot's actual trigger is, exactly like the rest of this script's replies.
proc ::bowling::cmd_help {chan nick {topic ""}} {
    variable cmdprefix
    set topic [string tolower [string trim $topic]]
    switch -- $topic {
        start {
            send_reply $chan $nick "${cmdprefix}bowl start -- start a new game for you in this channel. One game per nick per channel at a time."
            send_reply $chan $nick "${cmdprefix}bowl quit (or abandon) -- give up your current game early; it's discarded, no score is recorded."
        }
        roll - bowl {
            send_reply $chan $nick "${cmdprefix}bowl (bare, no argument) -- bowl your next ball. Standard USBC ten-pin rules: 10 frames, 2 balls a frame (3 in the 10th after a strike/spare)."
            send_reply $chan $nick "STRIKE = all 10 pins, first ball. SPARE = all 10 pins over two balls. Either one earns bonus pins added from your next ball(s)."
        }
        score - scorecard {
            send_reply $chan $nick "${cmdprefix}bowl score (or scorecard/sheet) -- print your current frame-by-frame scorecard: X = strike, / = spare, - = gutter (0 pins), digits = pins on that ball."
        }
        best - highscore {
            send_reply $chan $nick "${cmdprefix}bowl best (or highscore/highscores) -- show this channel's best completed game on record, with nick and date."
        }
        channel - enable - disable - active {
            send_reply $chan $nick "${cmdprefix}bowl enable|disable \[#channel|default|*\] -- channel op or bot master: turn bowling on/off. No target defaults to the current channel; \"default\" sets the fallback for channels with no override; \"*\" sets everything at once."
            send_reply $chan $nick "${cmdprefix}bowl active \[#channel|default|*\] -- check whether bowling is on, and whether that's from an explicit override or the default. No flags required."
        }
        default {
            send_reply $chan $nick "\002Bowling\002 (USBC ten-pin rules) -- ${cmdprefix}bowl start to begin, ${cmdprefix}bowl (bare) to bowl each ball."
            send_reply $chan $nick "${cmdprefix}bowl score, ${cmdprefix}bowl quit, ${cmdprefix}bowl best."
            send_reply $chan $nick "For details on any of these: ${cmdprefix}bowlhelp \[start|roll|score|best|channel\]"
        }
    }
}

proc ::bowling::pub_bowlhelp {nick host hand chan arg} {
    if {![channel_enabled $chan]} { return }
    if {![cmd_throttle_ok $chan $nick]} { notify_throttled $chan $nick; return }
    ::bowling::cmd_help $chan $nick [string trim $arg]
}

# ---------------------------------------------------------------------------
# Public command handler
# ---------------------------------------------------------------------------
;# Thin wrapper: eggdrop's bind dispatcher wraps bound procs in its own
;# catch, so a Tcl error thrown inside the real handler fails completely
;# silently in-channel and may only be logged at a level you're not
;# watching. This wrapper (a) traces that the bind fired at all -- proving
;# whether eggdrop is even reaching this code -- when the "debug" config
;# variable is set, and (b) ALWAYS putlogs the full error text from the real
;# handler, so a hidden bug can no longer hide. Only the trace is optional;
;# the error line is the whole reason this wrapper exists.
proc ::bowling::pub_bowl {nick host hand chan arg} {
    ;# Raw command text goes through sanitize even on its way to the log --
    ;# control bytes in a log line mangle terminals and log viewers just as
    ;# happily as they do a channel. A longer cap than the channel echo uses,
    ;# since the point of tracing is to see what was actually typed.
    debuglog "pub_bowl invoked -- nick=$nick chan=$chan arg=\[[sanitize $arg 200]\]"
    if {[catch {::bowling::pub_bowl_impl $nick $host $hand $chan $arg} err]} {
        putlog "bowling.tcl: ERROR in pub_bowl: $err"
    }
}

proc ::bowling::pub_bowl_impl {nick host hand chan arg} {
    variable game
    variable cmdprefix

    ;# Get the first word of $arg WITHOUT treating the raw, user-supplied
    ;# text as a Tcl list. lindex on freeform text can throw an
    ;# "unmatched open brace in list" error if a user types an open-brace
    ;# character with no matching close, which would abort this proc.
    ;# regexp never throws on malformed brace/quote input and, unlike
    ;# split, does not turn a double space into an empty word.
    set arg [string trim $arg]
    set words [regexp -all -inline {\S+} $arg]
    set sub [lindex $words 0]
    set target [lindex $words 1]

    ;# enable/disable/active are dispatched before the channel-enabled gate
    ;# below, exactly like the other games in this pack: otherwise a channel
    ;# op could disable bowling in their own channel and have no command
    ;# left to turn it back on.
    if {[string equal -nocase "enable" $sub] || [string equal -nocase "disable" $sub]} {
        cmd_channel_toggle $chan $nick $host $hand [expr {[string equal -nocase "enable" $sub]}] $target
        return
    }
    if {[string equal -nocase "active" $sub]} {
        cmd_channel_active $chan $nick $target
        return
    }

    if {![channel_enabled $chan]} {
        debuglog "ignored bowl command from $nick in $chan (bowling disabled here)"
        return
    }

    ;# Opportunistic garbage collection of finished games -- see sweep_games.
    ;# Self-throttled, so this is a timestamp compare on all but one call a
    ;# minute.
    sweep_games

    switch -- [string tolower $sub] {
        "start" {
            if {![cmd_throttle_ok $chan $nick]} { notify_throttled $chan $nick; return }
            if {[active $chan $nick]} {
                send_reply $chan $nick "$nick: you already have a game in progress. Use \"${cmdprefix}bowl score\" to check it, or \"${cmdprefix}bowl quit\" to abandon it."
                return
            }
            new_game $chan $nick
            send_reply $chan $nick "$nick steps up to the lane. Frame 1 of 10 -- type ${cmdprefix}bowl to bowl your first ball. Good luck!"
        }
        "quit" - "abandon" {
            if {![cmd_throttle_ok $chan $nick]} { notify_throttled $chan $nick; return }
            if {![active $chan $nick]} {
                send_reply $chan $nick "$nick: you don't have a game running."
                return
            }
            end_game $chan $nick
            send_reply $chan $nick "$nick picks up their ball and walks away. Game abandoned."
        }
        "score" - "scorecard" - "sheet" {
            if {![cmd_throttle_ok $chan $nick]} { notify_throttled $chan $nick; return }
            if {![info exists game([key $chan $nick],rolls)] || [llength $game([key $chan $nick],rolls)] == 0} {
                send_reply $chan $nick "$nick: no game data yet -- type \"${cmdprefix}bowl start\" to begin."
                return
            }
            foreach line [scorecard $chan $nick] {
                send_reply $chan $nick "$line"
            }
        }
        "best" - "highscore" - "highscores" {
            if {![cmd_throttle_ok $chan $nick]} { notify_throttled $chan $nick; return }
            variable highscore
            set hk [string tolower $chan]      ;# see load_scores
            if {[info exists highscore($hk)]} {
                set nk [lindex $highscore($hk) 0]
                set sc [lindex $highscore($hk) 1]
                set dt [lindex $highscore($hk) 2]
                send_reply $chan $nick "Channel high game: $nk with $sc on $dt"
            } else {
                send_reply $chan $nick "No games have been completed in $chan yet."
            }
        }
        "help" - "" {
            if {$sub eq ""} {
                # bare "bowl" (no argument) acts as a roll if a game is active
                if {[active $chan $nick]} {
                    do_bowl_roll $chan $nick
                    return
                }
            }
            if {![cmd_throttle_ok $chan $nick]} { notify_throttled $chan $nick; return }
            send_reply $chan $nick "Bowling (USBC ten-pin rules) -- ${cmdprefix}bowl start | ${cmdprefix}bowl to bowl | ${cmdprefix}bowl score | ${cmdprefix}bowl quit | ${cmdprefix}bowl best"
        }
        default {
            ;# $sub is raw user input and this is the one place it is echoed
            ;# back to the channel. IRC can't carry CR/LF in a message body,
            ;# but it happily carries the formatting bytes -- \002 bold,
            ;# \003 colour, \017 reset, \001 CTCP -- so an unsanitized echo
            ;# lets anyone paint arbitrary formatting into the bot's own
            ;# output, and a ~400-character word gets repeated back in full.
            if {![cmd_throttle_ok $chan $nick]} { notify_throttled $chan $nick; return }
            send_reply $chan $nick "Unknown option \"[sanitize $sub]\". Try: ${cmdprefix}bowl start | ${cmdprefix}bowl | ${cmdprefix}bowl score | ${cmdprefix}bowl quit | ${cmdprefix}bowl best"
        }
    }
}

;# Flood control for the read-only "score" and "best" commands: both are
;# always available (no game state required to try "best", and "score" needs
;# no roll to have just happened), take no game-state-changing action, and
;# "score" alone sends 3 PRIVMSG lines per call -- exactly the kind of
;# cheap, repeatable, output-amplifying command a flood/spam client would
;# hammer if left unthrottled. Deliberately a separate cooldown/array from
;# throttle_ok/lastroll below (which gates actual rolls): sharing one clock
;# would mean checking your scorecard could block your very next roll.
proc ::bowling::cmd_throttle_ok {chan nick} {
    variable cmdlastuse
    variable cmdcooldown_ms
    set k [key $chan $nick]
    set now [clock milliseconds]
    if {[info exists cmdlastuse($k)]} {
        if {[expr {$now - $cmdlastuse($k)}] < $cmdcooldown_ms} {
            return 0
        }
    }
    set cmdlastuse($k) $now
    return 1
}

# Simple per-nick+channel flood control: refuse a roll if the previous one
# for this same player came in faster than rollcooldown_ms ago. Without
# this, a scripted client could spam bare "!bowl" as fast as the IRC
# server lets it, hammering putserv output and the high-score file writer.
proc ::bowling::throttle_ok {chan nick} {
    variable lastroll
    variable rollcooldown_ms
    set k [key $chan $nick]
    set now [clock milliseconds]
    if {[info exists lastroll($k)]} {
        if {[expr {$now - $lastroll($k)}] < $rollcooldown_ms} {
            return 0
        }
    }
    set lastroll($k) $now
    return 1
}

proc ::bowling::do_bowl_roll {chan nick} {
    variable game
    set k [key $chan $nick]

    if {![throttle_ok $chan $nick]} {
        ;# Whether (and how) this is reported back is the global
        ;# floodnotice_method setting -- "off" (the default) reproduces the
        ;# original silent-throttle behavior exactly; notify_throttled's own
        ;# cooldown keeps a hammered "channel"/"notice"/"private" setting
        ;# from becoming a second flood source in its own right.
        notify_throttled $chan $nick
        return
    }

    ;# capture the frame we're about to bowl in BEFORE do_roll advances
    ;# the state machine (advancing can bump the frame pointer, e.g. right
    ;# after a strike or the second ball of a frame).
    set msgframe $game($k,frame)
    if {$msgframe > 10} { set msgframe 10 }

    ;# Whether this ball is thrown at a FRESH rack decides whether ten pins is
    ;# a strike or a spare, and it has to be worked out BEFORE do_roll records
    ;# the ball. Ten pins on the first ball at a rack is a strike; ten pins on
    ;# a later ball at that same rack is a spare.
    ;#
    ;# The bug: a gutter ball leaves pinsleft at 10 (10 - 0), so ball 2 of that
    ;# frame faces a full rack. Clearing it is a SPARE -- frame_symbol renders
    ;# it "-/" and frame_scores awards spare bonus, both correctly -- but the
    ;# announcement below tested only "knocked == 10" and called it a STRIKE.
    ;# So the channel was told "STRIKE!" while the scorecard printed "-/".
    ;# Walked ball by ball, exactly like frame_symbol: only the 10th frame
    ;# re-racks mid-frame (after a strike or a completed spare). The old
    ;# shortcut "two balls summing to 10 = spare" misread X then a gutter
    ;# ball ({10 0}) as a spare, so clearing the rack on ball 3 was announced
    ;# as a STRIKE while the scorecard showed it as a spare ("X-/").
    set prior $game($k,frolls,$msgframe)
    set freshrack 1
    foreach b $prior {
        if {$freshrack && $b == 10} {
            set freshrack 1
        } elseif {$freshrack} {
            set freshrack 0
        } else {
            set freshrack 1
        }
    }

    lassign [do_roll $chan $nick] knocked over

    if {$knocked == 10 && $freshrack} {
        send_reply $chan $nick "$nick rolls a STRIKE! \[frame $msgframe\] All ten pins down!"
    } elseif {$knocked == 10} {
        send_reply $chan $nick "$nick clears the rack -- SPARE! \[frame $msgframe\]"
    } elseif {$knocked == 0} {
        send_reply $chan $nick "$nick rolls a gutter ball. 0 pins. \[frame $msgframe\]"
    } else {
        send_reply $chan $nick "$nick knocks down $knocked pin(s). \[frame $msgframe\]"
    }

    if {$over} {
        set final [total_score $game($k,rolls)]
        foreach line [scorecard $chan $nick] {
            send_reply $chan $nick "$line"
        }
        if {$final == 300} {
            send_reply $chan $nick "\002PERFECT GAME!\002 $nick bowls a flawless 300! 12 strikes in a row!"
        } else {
            send_reply $chan $nick "$nick's final score: \002$final\002"
        }
        if {[maybe_record_high $chan $nick $final]} {
            send_reply $chan $nick "\002New channel high game!\002 $nick sets the bar at $final."
        }
    }
}

# ---------------------------------------------------------------------------
# Bindings / load
# ---------------------------------------------------------------------------
# Guard against duplicate binds if this file is ever sourced more than once
# (a second .rehash of it, two source lines, etc.) -- without this, every
# roll gets processed and announced once per past (re)load.
# Unbind what was actually bound last time (remembered below), so editing
# cmdprefix and rehashing doesn't leave the old trigger live too.
foreach {::bowling::_v ::bowling::_p} {bound_pubcmd ::bowling::pub_bowl bound_helptrigger ::bowling::pub_bowlhelp} {
    if {[info exists ::bowling::$::bowling::_v]} {
        catch { unbind pub - [set ::bowling::$::bowling::_v] $::bowling::_p }
    }
}
unset -nocomplain ::bowling::_v ::bowling::_p
catch { unbind pub - $::bowling::pubcmd ::bowling::pub_bowl }
bind pub - $::bowling::pubcmd ::bowling::pub_bowl
set ::bowling::bound_pubcmd $::bowling::pubcmd
catch { unbind pub - $::bowling::helptrigger ::bowling::pub_bowlhelp }
bind pub - $::bowling::helptrigger ::bowling::pub_bowlhelp
set ::bowling::bound_helptrigger $::bowling::helptrigger

# Loaded once per interpreter: on a .rehash the in-memory tables are already
# the newest copy, and re-reading the files would roll back any change whose
# save had failed.
if {![info exists ::bowling::files_loaded]} {
    ::bowling::load_scores
    ::bowling::load_chanstate
    set ::bowling::files_loaded 1
}

putlog "bowling.tcl loaded -- USBC ten-pin bowling game ready (${::bowling::cmdprefix}bowl start, ${::bowling::cmdprefix}bowl, ${::bowling::cmdprefix}bowl score, ${::bowling::cmdprefix}bowl quit, ${::bowling::cmdprefix}bowl best, ${::bowling::helptrigger}) -- default=[expr {$::bowling::enabled_default ? {on} : {off}}], chan-overrides=[array size ::bowling::enabled_bychan]"
