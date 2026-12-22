# Copyright (C) 2026 Eggdrop Scripts Project
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

# clue.tcl - Clue / Cluedo for Eggdrop (UnrealIRCd/Anope-friendly)
# ----------------------------------------------------------------------------
# A full IRC adaptation of the classic deduction game.
#   6 suspects, 6 weapons, 9 rooms. One of each is sealed in the envelope
#   (the solution). The rest are dealt to players. On your turn you travel to
#   a room, make a SUGGESTION (suspect + weapon, room = the room you're in),
#   and players to your left try to DISPROVE it by privately showing you one
#   matching card. Deduce the envelope, then make your one ACCUSATION.
#
# NOTE: The three reference rule PDFs/pages could not be retrieved at build
#       time, so this implements the standard Clue ruleset with these IRC
#       adaptations (the board is text, not a grid):
#         - Movement uses 2d6. Each room has a step-distance to every other
#           room (approximated from the board layout). You may enter any room
#           whose distance <= your roll. Secret passages cost 0.
#           Study<->Kitchen and Lounge<->Conservatory are secret passages.
#         - Players begin "in the hallway" and may enter any room on turn one.
#         - You may stay in (camp) a room and re-suggest without moving.
#         - Disproving goes clockwise; the first player holding any suggested
#           card must show ONE (auto if only one match, else they pick via /msg).
#
# Commands (in channel unless noted):
#   !clue [start]          start a sign-up (any other word after !clue that is
#                          not a sub-command below just prints a usage hint)
#   !cluehelp [topic]      / !clue help [topic]   rules and command list, in
#                          full or by topic: setup|turn|suggest|accuse|cards|admin
#                          (also works by /msg)
#   !join                  join the sign-up (3-6 players)
#   !begin                 deal cards and start (any player)
#   !roll                  roll 2d6, see which rooms you can reach
#   !go <room>             move into a reachable room
#   !suggest <suspect> <weapon>      accuse-in-room (room = where you stand)
#   !accuse <suspect> <weapon> <room>   final accusation (ONE per game)
#   !pass                  end your turn
#   !cards  / !notes       (also /msg) privately resend your hand + seen cards
#   !board                 show where every suspect/token currently is
#   !whoseturn             show whose turn it is
#   !clue stop             abort the game (ops OF THE GAME CHANNEL / bot +m / +n)
#   !clue output [mode]    show / change where replies to ONE player go
#                          (ops / +m / owner to change; see "output modes")
#   !clue enable|disable [#channel|default|*]
#                          turn the game on/off. A single channel needs ops in
#                          THAT channel (or bot +m/+n); "default" and "*"
#                          (every channel the bot is on) need bot +m/+n.
#                          See "per-channel on/off" below.
#   !clue active [#channel|default]
#                          anyone: report the current on/off state. "*" (list
#                          every channel) is bot +m/+n only: it names channels.
#   /msg bot !show <card>  when prompted, choose which card to reveal (the
#                          leading ! is optional in a /msg)
#
# Per-channel on/off (`!clue enable|disable|active` live): only one game runs
# at a time, process-wide, but WHICH channels !clue can be started in is a
# runtime toggle. These toggles (allowed_default / allowed_bychan) are runtime
# state, NOT config: editing them in this file does nothing. The only config
# input is `gamechan`: whenever it changes (first load, or edited + .rehash) that
# channel is switched on; an older gamechan keeps whatever state it had. Choices
# survive a .rehash like the rest of this script's game state, but (like
# everything else here) reset to the seed on a full bot restart, since nothing
# in this file is written to disk.
#
# Output modes (config variable `outmode`, or `!clue output <mode>` live):
#   Replies aimed at a single player -- help text, usage hints, error
#   messages, !board, !whoseturn, and the list of reachable rooms after !roll
#   -- no longer have to be dumped into the channel. Pick where they go:
#     notice    NOTICE to the player only (default)
#     msg       private PRIVMSG to the player only
#     channel   PRIVMSG in the channel (the original behaviour)
#     chnotice  NOTICE to the whole channel
#   Events everyone needs to see (turn announcements, rolls, moves,
#   suggestions, results) always stay in the channel. Private info (your hand,
#   cards shown to you) is never sent to the channel: it goes by NOTICE, or by
#   PRIVMSG when outmode is "msg".
#
# Separators in !suggest / !accuse are flexible: spaces, commas, or "|".
# Card names match on prefix/substring (e.g. "scar lead study" works).
#
# Leaving the game: quitting, parting or being kicked marks you out and the
# turn moves on; changing your nick carries your seat with you. If wrong
# accusations and departures leave a single detective standing, that player
# wins by default. A .rehash mid-game no longer wipes the table -- the game
# state survives and any pending countdown is restarted. A departed player's
# cards stay in play (the bot shows them automatically), and the game ends if
# every human has left.
#
# Removing the script cleanly (kills all timers, unbinds every trigger, deletes
# the ::clue namespace and all game state):        .tcl ::clue::unload
# ----------------------------------------------------------------------------

namespace eval ::clue {
    # ---- config -------------------------------------------------------------
    # audit4: no longer a hard restriction -- see "per-channel on/off" up top.
    # This is now only the seed for allowed_bychan the very first time the
    # script is ever loaded (i.e. the channel that stays enabled unless/until
    # an admin uses !clue enable/disable to change it).
    variable gamechan     "#eggdrop"  ;# default channel enabled on first load
    variable minplayers   3
    variable maxplayers   6
    variable showtimeout  45   ;# secs a player has to pick a card to show
    variable turntimeout  0    ;# secs before an idle turn auto-passes (0=off)
    variable signupwait   30   ;# secs before idle sign-up is filled with CPUs
    variable cpuwait      3    ;# secs a CPU "thinks" before acting
    variable cpunames {Poirot Marple Holmes Columbo Watson}

    # Where replies addressed to a single player go (help, usage/errors,
    # !board, !whoseturn, reachable rooms after !roll). One of:
    #   notice | msg | channel | chnotice     (see "Output modes" up top)
    variable outmode      "notice"

    # Prefix typed before every public command. Your eggdrop passes the whole
    # word to pub binds (cmdchars empty), so the bind mask must include it:
    # "!cluehelp" works, bare "cluehelp" does not. Set "" to bind bare words.
    variable cmdprefix    "!"

    # audit5: the card lists and the distance table are game RULES, not tunables.
    # Re-assigning them on a .rehash while a game is running (someone edits the
    # file) would leave hands, the envelope and token positions pointing at cards
    # that no longer exist. Load them on first load and whenever idle; while a
    # game is live keep the copy the game was dealt from.
    if {![info exists state] || $state eq "idle"} {
    # ---- card definitions ---------------------------------------------------
    variable suspects {
        "Miss Scarlet" "Colonel Mustard" "Mrs. White"
        "Mr. Green" "Mrs. Peacock" "Professor Plum"
    }
    variable weapons {
        "Candlestick" "Knife" "Lead Pipe" "Revolver" "Rope" "Wrench"
    }
    variable rooms {
        "Study" "Hall" "Lounge" "Library" "Dining Room"
        "Billiard Room" "Conservatory" "Ballroom" "Kitchen"
    }

    # ---- room step-distances (symmetric; secret passages = 0) ---------------
    # Approximated from the classic board grid. Capped at 12 so any room is
    # reachable on a max 2d6 roll, preventing dead turns.
    variable distance [dict create \
        "Study|Hall" 4 "Study|Lounge" 8 "Study|Library" 3 \
        "Study|Dining Room" 11 "Study|Billiard Room" 5 \
        "Study|Conservatory" 8 "Study|Ballroom" 12 "Study|Kitchen" 0 \
        "Hall|Lounge" 4 "Hall|Library" 7 "Hall|Dining Room" 7 \
        "Hall|Billiard Room" 9 "Hall|Conservatory" 12 "Hall|Ballroom" 8 \
        "Hall|Kitchen" 12 \
        "Lounge|Library" 11 "Lounge|Dining Room" 3 "Lounge|Billiard Room" 12 \
        "Lounge|Conservatory" 0 "Lounge|Ballroom" 12 "Lounge|Kitchen" 8 \
        "Library|Dining Room" 8 "Library|Billiard Room" 2 \
        "Library|Conservatory" 5 "Library|Ballroom" 9 "Library|Kitchen" 12 \
        "Dining Room|Billiard Room" 10 "Dining Room|Conservatory" 12 \
        "Dining Room|Ballroom" 9 "Dining Room|Kitchen" 5 \
        "Billiard Room|Conservatory" 3 "Billiard Room|Ballroom" 7 \
        "Billiard Room|Kitchen" 11 \
        "Conservatory|Ballroom" 4 "Conservatory|Kitchen" 8 \
        "Ballroom|Kitchen" 4 \
    ]

    } else {
        putlog "clue.tcl: game in progress - card/board definitions left as dealt; edits apply after it ends and the next .rehash."
    }
    # ---- game state ---------------------------------------------------------
    # audit-fix: every scalar below was a plain `variable x <value>`. This
    # namespace eval block re-runs IN FULL on a .rehash -- that is exactly how
    # the config above picks up edits -- so those assignments silently
    # destroyed any game in progress: state went back to "idle", players back
    # to {}, and (the part that actually leaks) the three timer-id variables
    # back to "" while the utimers they named were still scheduled. Re-sourcing
    # a script does not cancel its utimers, and the stored id is the only
    # handle on one, so blanking the id meant the old timer could never be
    # killed. Players were left staring at a dead game with no message, while
    # the arrays further down -- which use `array set x {}`, a MERGE, not a
    # clear -- kept every hand and note from the abandoned game resident until
    # somebody happened to start a new one.
    #
    # Config is meant to be re-read on rehash. Runtime state is not: seed it
    # only on the very first load. rehash_recover (bottom of file) then
    # reconciles the timers that survived.
    foreach {__cv __cd} {
        state       idle
        chan        {}
        players     {}
        turn        0
        env_suspect {}
        env_weapon  {}
        env_room    {}
        t_rolled    0
        t_roll      0
        t_acted     0
        pend_active 0
        pend_sugg   {}
        pend_disp   {}
        pend_cards  {}
        pend_queue  {}
        pend_s      {}
        pend_w      {}
        pend_r      {}
        pend_timer  {}
        turntimer   {}
        signuptimer {}
    } {
        variable $__cv
        if {![info exists $__cv]} { set $__cv $__cd }
    }
    unset -nocomplain __cv __cd

    # per-player arrays (keyed by nick). `array set x {}` merges into an
    # existing array rather than clearing it, so unlike the scalars above these
    # already survive a rehash intact -- which is what we want now that the
    # scalars do too.
    variable hand        ;# list of cards
    variable loc         ;# current room ("" = hallway)
    variable suspect     ;# assigned token name
    variable out         ;# 1 if eliminated by a wrong accusation
    variable seen        ;# list of cards proven NOT in the envelope
    array set hand    {}
    array set loc     {}
    array set suspect {}
    array set out     {}
    array set seen    {}

    # token locations (keyed by suspect name)
    variable tokloc
    array set tokloc {}

    # which players are CPU (keyed by nick)
    variable cpu
    array set cpu {}

    # anti-spam: last-invocation timestamps for repeatable read-only commands
    variable lastcmd
    array set lastcmd {}

    # audit4: lastcmd was only ever pruned from `reset` (a game ending/
    # aborting) and rehash_recover (a rehash). msg_help's "help:$nick" key
    # has no membership gate at all -- unlike send_cards, anyone can /msg
    # !cluehelp whether a game is running or not -- so a bot that goes a
    # long stretch with no game ever finishing and no rehash lets this
    # array grow one permanent row per distinct nick that ever asked for
    # help, forever. Give it its own independent hourly sweep so pruning
    # doesn't depend on a game existing at all.
    variable lastcmd_prune_timer
    if {![info exists lastcmd_prune_timer]} { set lastcmd_prune_timer "" }

    # per-channel/global-default: which channels !clue can be STARTED in.
    # Independent of `chan` above, which tracks the single channel of
    # whatever game IS running (this script supports exactly one game at a
    # time, process-wide -- see the header). Guarded/merged the same way as
    # the rest of this section's state, so "!clue enable/disable" survives
    # a .rehash the same way an in-progress game does. Like everything else
    # in this file, a full bot RESTART resets to the seed below, since
    # nothing here is written to disk.
    variable allowed_default
    if {![info exists allowed_default]} { set allowed_default 0 }
    variable allowed_bychan
    if {![array exists allowed_bychan]} { array set allowed_bychan {} }
    # audit5: seeding moved to the config-sanity block below so it runs against a
    # VALIDATED gamechan, and re-runs when gamechan is edited (the old first-load-
    # only seed froze: change gamechan + .rehash and the new channel stayed off).
    variable allowed_seed
    if {![info exists allowed_seed]} { set allowed_seed "" }

    # every trigger this namespace has installed (type/mask/proc), so a rehash
    # with a changed cmdprefix can remove the OLD binds instead of orphaning them.
    variable bound
    if {![info exists bound]} { set bound {} }
}

# ==================== config sanity =========================================
# audit-fix: showtimeout / signupwait / cpuwait are handed straight to utimer.
# A 0 or negative value there is either rejected outright or fires immediately,
# and cpuwait in particular drives a timer that schedules the next CPU turn --
# a 0 would spin CPU turns as fast as the event loop allows. maxplayers above 6
# is worse and silent: start_game does `set suspect($p) [lindex $suspects $i]`,
# so the 7th player gets an EMPTY token name.
# audit5: values are now matched with a plain-digits regexp and converted with
# scan %d. The old `string is integer` test accepted "0x10", "010" and "+5": they
# passed the range check as 16 / 8 / 5, but the RAW string is what was handed to
# utimer, which may read "0x10" as 0 (fires at once). gamechan, cmdprefix and
# cpunames are validated too.
namespace eval ::clue {
    foreach {__k __min __max __def} {
        minplayers   2  6    3
        maxplayers   2  6    6
        showtimeout  5  600  45
        signupwait   5  600  30
        cpuwait      1  60   3
        turntimeout  0  3600 0
    } {
        variable $__k
        set __v [string trim [set $__k]]
        if {[regexp {^[0-9]{1,6}$} $__v] && [scan $__v %d __n] == 1
                && $__n >= $__min && $__n <= $__max} {
            set $__k $__n
        } else {
            putlog "clue.tcl: $__k out of range ($__min-$__max); using $__def."
            set $__k $__def
        }
    }
    variable minplayers ; variable maxplayers
    if {$minplayers > $maxplayers} {
        putlog "clue.tcl: minplayers > maxplayers; raising maxplayers to $minplayers."
        set maxplayers $minplayers
    }
    variable outmode
    set outmode [string tolower [string trim $outmode]]
    if {[lsearch -exact {notice msg channel chnotice} $outmode] < 0} {
        putlog "clue.tcl: outmode must be notice, msg, channel or chnotice; using notice."
        set outmode notice
    }
    variable gamechan
    if {![regexp {^[#&][^\s,\x07]{1,49}$} $gamechan]} {
        putlog "clue.tcl: gamechan is not a channel name; using #eggdrop."
        set gamechan "#eggdrop"
    }
    # cmdprefix becomes part of a bind MASK, so glob characters would turn every
    # command into a wildcard; keep it to 0-2 plain punctuation characters.
    variable cmdprefix
    if {![regexp {^[-!.@%&+~^,]{0,2}$} $cmdprefix]} {
        putlog "clue.tcl: cmdprefix must be 0-2 of - ! . @ % & + ~ ^ , ; using !"
        set cmdprefix "!"
    }
    # cpunames become seat names (and IRC-ish nicks): plain names only, no dups.
    variable cpunames
    set __cn {}
    foreach __c $cpunames {
        if {[regexp {^[A-Za-z_][A-Za-z0-9_-]{0,29}$} $__c] && [lsearch -exact -nocase $__cn $__c] < 0} {
            lappend __cn $__c
        }
    }
    if {[llength $__cn] != [llength $cpunames]} {
        putlog "clue.tcl: cpunames had invalid or duplicate entries; dropped them."
    }
    set cpunames $__cn
    # per-channel seed: enable gamechan whenever it is new (first load, or edited
    # and rehashed). Never touches an admin's later enable/disable choices for a
    # gamechan that has not changed.
    variable allowed_seed ; variable allowed_bychan
    set __g [string tolower $gamechan]
    if {$allowed_seed ne $__g} {
        if {$allowed_seed ne ""} {
            putlog "clue.tcl: gamechan changed ($allowed_seed -> $__g): enabling $__g; $allowed_seed keeps its current state (!clue disable $allowed_seed to close it)."
        }
        set allowed_bychan($__g) 1
        set allowed_seed $__g
    }
    unset -nocomplain __k __min __max __def __v __n __cn __c __g
}

# ============================ binds =========================================
# audit5: binds are now installed by a proc that records exactly what it bound
# (variable `bound`, preserved across .rehash). The old loop only ever unbound
# the CURRENT cmdprefix, so editing cmdprefix and rehashing left every old
# trigger live forever -- and there was no way to remove the script at all.
# remove_binds also sweeps Eggdrop's own bind table for anything still pointing
# into ::clue, which mops up binds an older version of this file left behind.
proc ::clue::remove_binds {} {
    variable bound
    foreach b $bound { catch { unbind [lindex $b 0] - [lindex $b 1] [lindex $b 2] } }
    set bound {}
    if {[llength [info commands ::binds]]} {
        foreach b [::binds] {
            if {[string match "::clue::*" [lindex $b 4]]} {
                catch { unbind [lindex $b 0] [lindex $b 1] [lindex $b 2] [lindex $b 4] }
            }
        }
    }
}
proc ::clue::install_binds {} {
    variable bound ; variable cmdprefix
    remove_binds
    # public commands: the mask is the whole first word, so it carries cmdprefix
    foreach {m p} {
        clue pub_clue  cluehelp pub_help  begin pub_begin
        roll pub_roll  suggest pub_suggest  accuse pub_accuse
        pass pub_pass  notes pub_cards  board pub_board
        whoseturn pub_whoseturn  show pub_show
    } {
        bind pub - "$cmdprefix$m" ::clue::$p
        lappend bound [list pub "$cmdprefix$m" ::clue::$p]
    }
    # join / go / cards are also commands of other games on this bot
    # (battleship and StairsAndSlides !join, cribbage !go and !cards, casino
    # !cards). Eggdrop keeps ONE pub bind per command, so whichever script
    # loaded last silently took the word from the others. These are
    # stackable pubm binds instead, and each handler stays quiet when there
    # is no Clue game for it to act on.
    foreach m {join go cards} {
        bind pubm - "% $cmdprefix$m*" ::clue::pubm_shared
        lappend bound [list pubm "% $cmdprefix$m*" ::clue::pubm_shared]
    }
    # /msg commands. Eggdrop matches the first word literally, and every prompt
    # in this script tells players to type "/msg bot !show <card>" -- so the
    # prefixed form MUST be bound, not just the bare word (audit5: it was not).
    foreach {m p} {show msg_show  cards msg_cards  notes msg_cards  cluehelp msg_help} {
        foreach mask [lsort -unique [list $m "$cmdprefix$m"]] {
            bind msg - $mask ::clue::$p
            lappend bound [list msg $mask ::clue::$p]
        }
    }
    # a player who quit, parted, was kicked, or changed nick used to leave the
    # game wedged (seat keyed by nickname, turntimeout default 0).
    foreach {t p} {sign on_sign  part on_part  kick on_kick  nick on_nick} {
        bind $t - * ::clue::$p
        lappend bound [list $t * ::clue::$p]
    }
    foreach ev {prerestart die} {
        bind evnt - $ev ::clue::on_shutdown
        lappend bound [list evnt $ev ::clue::on_shutdown]
    }
}

# Dispatcher for the shared words (see install_binds). Exact word only, so
# "!joined" or "!gopher" are not taken as commands. Always returns 0.
proc ::clue::pubm_shared {nick uhost uhand chan_ text} {
    variable cmdprefix
    set words [regexp -all -inline {\S+} $text]
    set w [string tolower [lindex $words 0]]
    set rest [join [lrange $words 1 end] " "]
    switch -- $w "${cmdprefix}join" {
        pub_join $nick $uhost $uhand $chan_ $rest
    } "${cmdprefix}go" {
        pub_go $nick $uhost $uhand $chan_ $rest
    } "${cmdprefix}cards" {
        pub_cards $nick $uhost $uhand $chan_ $rest
    }
    return 0
}

# .restart/.die: nothing here is saved, so a live game simply ends. Say so
# (putnow: the queue is not flushed before the bot goes) instead of
# leaving players waiting on a game that no longer exists. Returns 0.
proc ::clue::on_shutdown {type} {
    variable state ; variable chan
    if {$state ne "idle" && $chan ne ""} {
        catch { putnow "PRIVMSG $chan :Clue: the bot is going down ($type) - the game is over." }
    }
    return 0
}
::clue::install_binds

# ============================ helpers =======================================
# SECURITY: strip anything that could smuggle a second IRC command (CR/LF), a
# CTCP (\x01), or colour/format codes into our output via an echoed nick. We
# keep \x02 (bold), which is the only control byte we intentionally emit.
proc ::clue::sanitize {s} {
    regsub -all {[\x00-\x01\x03-\x1f\x7f-\x9f\u2028-\u202e\u2066-\u2069]} $s "" s
    if {[string bytelength $s] <= 420} {return $s}
    set maxlen 417
    set suffix "..."
    # Bound work and avoid splitting a UTF-16 surrogate pair on Tcl 8.6.
    set s [string range $s 0 $maxlen-1]
    while {[string bytelength $s] > $maxlen} {set s [string range $s 0 end-1]}
    regsub {[\ud800-\udbff]$} $s "" s
    return "$s$suffix"
}
# All channel/notice output goes through puthelp (Eggdrop's rate-limited queue)
# so a flood of commands can't make the bot excess-flood itself off the server.
proc ::clue::say {msg} {
    variable chan
    if {$chan ne ""} { puthelp "PRIVMSG $chan :[sanitize $msg]" }
}
# pm: PRIVATE info (hands, shown cards, disprove prompts). Never goes to the
# channel, whatever outmode is: it is a NOTICE, or a PRIVMSG in "msg" mode.
proc ::clue::pm {nick msg} {
    variable cpu ; variable outmode
    if {[info exists cpu($nick)] && $cpu($nick)} { return }
    set verb [expr {$outmode eq "msg" ? "PRIVMSG" : "NOTICE"}]
    puthelp "$verb $nick :[sanitize $msg]"
}
# to_player: a reply meant for ONE player, routed by outmode so it need not flood
# the channel. chan_ is only used by the two channel modes.
proc ::clue::to_player {nick chan_ msg} {
    variable cpu ; variable outmode
    if {[info exists cpu($nick)] && $cpu($nick)} { return }
    set m [sanitize $msg]
    switch -- $outmode {
        msg      { puthelp "PRIVMSG $nick :$m" }
        channel  { puthelp "PRIVMSG $chan_ :$m" }
        chnotice { puthelp "NOTICE $chan_ :$m" }
        default  { puthelp "NOTICE $nick :$m" }
    }
}
proc ::clue::reply {c msg} { puthelp "PRIVMSG $c :[sanitize $msg]" }

# lightweight anti-spam gate for repeatable read-only commands (returns 1 = drop)
proc ::clue::ratelimited {key {secs 3}} {
    variable lastcmd
    # audit5: hard ceiling. Per-nick keys are pruned by age (prune_lastcmd), but a
    # nick-cycling flooder can mint rows faster than a 300 s age-out clears them.
    if {[array size lastcmd] > 1000} {
        prune_lastcmd
        if {[array size lastcmd] > 1000} { array unset lastcmd ; array set lastcmd {} }
    }
    set now [clock seconds]
    if {[info exists lastcmd($key)] && ($now - $lastcmd($key)) < $secs} { return 1 }
    set lastcmd($key) $now
    return 0
}

proc ::clue::b {t} { return "\002$t\002" }

proc ::clue::shuffle {lst} {
    set n [llength $lst]
    for {set i [expr {$n - 1}]} {$i > 0} {incr i -1} {
        set j [expr {int(rand() * ($i + 1))}]
        set tmp [lindex $lst $i]
        lset lst $i [lindex $lst $j]
        lset lst $j $tmp
    }
    return $lst
}

proc ::clue::dist {a b} {
    variable distance
    if {$a eq $b} { return 0 }
    if {[dict exists $distance "$a|$b"]} { return [dict get $distance "$a|$b"] }
    if {[dict exists $distance "$b|$a"]} { return [dict get $distance "$b|$a"] }
    return 12
}

# lower-case, drop periods and collapse spaces so "mr green" == "Mr. Green"
proc ::clue::norm {s} {
    return [string tolower [join [regexp -all -inline {\S+} [string map {. {}} $s]] " "]]
}

# match a user token against a category list -> canonical name or ""
proc ::clue::matchcard {input lst} {
    set input [string trim $input]
    if {$input eq ""} { return "" }
    foreach c $lst { if {[string equal -nocase $c $input]} { return $c } }
    set lc [norm $input]
    if {$lc eq ""} { return "" }
    foreach c $lst { if {[norm $c] eq $lc} { return $c } }
    set hits {}
    # escape glob metachars: the user token is a literal prefix, not a pattern
    set pat $lc ; regsub -all {[][*?\\]} $pat {\\&} pat
    foreach c $lst { if {[string match "$pat*" [norm $c]]} { lappend hits $c } }
    if {[llength $hits] == 1} { return [lindex $hits 0] }
    set hits {}
    foreach c $lst { if {[string first $lc [norm $c]] >= 0} { lappend hits $c } }
    if {[llength $hits] == 1} { return [lindex $hits 0] }
    return ""
}

# audit5 helpers ----------------------------------------------------------------
# The bot's own nick, for the "/msg <bot> !show" prompts.
proc ::clue::botn {} {
    global botnick
    if {[info exists botnick] && $botnick ne ""} { return $botnick }
    return "the bot"
}
# Every timer goes through arm/guarded. An error thrown out of a bare utimer
# callback is only logged by Eggdrop, and every callback here fires exactly once,
# so a single error (a nick that vanished mid-turn, a bad index...) left the game
# with no timer and no pending reply -- a permanent stall only "!clue stop" could
# clear. guarded logs the error, then aborts the game cleanly.
proc ::clue::arm {secs cmd} {
    return [utimer $secs [list ::clue::guarded $cmd]]
}
proc ::clue::guarded {cmd} {
    variable state
    if {[catch {uplevel #0 $cmd} err]} {
        putlog "clue.tcl: error in timer $cmd: $err"
        if {$state ne "idle"} {
            say "Something went wrong inside the mansion - the game has been aborted."
            reset
        }
    }
}
# Permission check. scope "" = bot-wide (global +m/+n only); otherwise ops of that
# channel, or global/channel +m/+n. Unlike the old inline tests this never trusts
# the channel a command was merely TYPED in.
proc ::clue::is_admin {nick uhand scope} {
    if {[matchattr $uhand m] || [matchattr $uhand n]} { return 1 }
    if {$scope eq "" || ![validchan $scope]} { return 0 }
    if {![catch {isop $nick $scope} r] && $r} { return 1 }
    return [expr {[matchattr $uhand m|m $scope] || [matchattr $uhand n|n $scope]}]
}

proc ::clue::curnick {} {
    variable players ; variable turn
    return [lindex $players $turn]
}

proc ::clue::isplaying {nick} {
    variable players
    return [expr {[lsearch -exact $players $nick] >= 0}]
}

# split a "suspect weapon [room]" argument on |, commas, or spaces (greedy:
# tries to match canonical multi-word names)
proc ::clue::parse_cards {text wantroom} {
    variable suspects ; variable weapons ; variable rooms
    regsub -all {[|,]} $text " " text
    set text [string trim $text]
    set sus "" ; set wea "" ; set rm ""
    # tokenize and greedily assign by matching against progressively longer prefixes for each category.
    set toks [regexp -all -inline {\S+} $text]
    set n [llength $toks]
    # find suspect: try 1..3 leading tokens
    set idx 0
    for {set len 3} {$len >= 1} {incr len -1} {
        if {$idx + $len > $n} { continue }
        set cand [join [lrange $toks $idx [expr {$idx+$len-1}]]]
        set m [matchcard $cand $suspects]
        if {$m ne ""} { set sus $m ; set idx [expr {$idx+$len}] ; break }
    }
    # find weapon: try 1..2 tokens
    for {set len 2} {$len >= 1} {incr len -1} {
        if {$idx + $len > $n} { continue }
        set cand [join [lrange $toks $idx [expr {$idx+$len-1}]]]
        set m [matchcard $cand $weapons]
        if {$m ne ""} { set wea $m ; set idx [expr {$idx+$len}] ; break }
    }
    if {$wantroom} {
        for {set len 2} {$len >= 1} {incr len -1} {
            if {$idx + $len > $n} { continue }
            set cand [join [lrange $toks $idx [expr {$idx+$len-1}]]]
            set m [matchcard $cand $rooms]
            if {$m ne ""} { set rm $m ; set idx [expr {$idx+$len}] ; break }
        }
    }
    return [list $sus $wea $rm]
}

proc ::clue::reset {} {
    variable state ; variable chan ; variable players ; variable turn
    variable hand ; variable loc ; variable suspect ; variable out ; variable seen
    variable tokloc ; variable pend_active ; variable pend_timer ; variable turntimer
    variable signuptimer ; variable cpu
    # audit-fix: reset cleared four of the pending-disprove variables and left
    # the rest (pend_sugg/disp/cards/queue/s/w/r), the per-turn flags and the
    # envelope holding the previous game's contents. Nothing read them while
    # idle, so it was never a visible bug -- but it kept a finished game's
    # solution and a player's card list resident, and any future code path that
    # checked one of them without first checking pend_active would act on stale
    # data. Clear the lot, in one place.
    if {$pend_timer ne ""} { catch {killutimer $pend_timer} ; set pend_timer "" }
    if {$turntimer ne ""}  { catch {killutimer $turntimer}  ; set turntimer ""  }
    if {$signuptimer ne ""} { catch {killutimer $signuptimer} ; set signuptimer "" }
    # audit5: chan was never cleared, so a late say/timer after a game ended could
    # still talk into the old channel. Cleared with the rest.
    set state "idle" ; set chan "" ; set players {} ; set turn 0
    foreach {__rv __rd} {
        pend_active 0 pend_sugg {} pend_disp {} pend_cards {} pend_queue {}
        pend_s {} pend_w {} pend_r {}
        t_rolled 0 t_roll 0 t_acted 0
        env_suspect {} env_weapon {} env_room {}
    } {
        variable $__rv
        set $__rv $__rd
    }
    array unset hand ; array unset loc ; array unset suspect
    array unset out ; array unset seen ; array unset tokloc ; array unset cpu
    array set hand {} ; array set loc {} ; array set suspect {}
    array set out {} ; array set seen {} ; array set tokloc {} ; array set cpu {}
    # lastcmd is deliberately NOT wiped here (its whole job is to survive
    # between games so !board spam across a reset is still gated); it is
    # pruned by age instead -- see prune_lastcmd.
    prune_lastcmd
}

# audit-fix: lastcmd grew one PERMANENT entry per distinct nick, forever.
# send_cards keys it "cards:<nick>", and /msg !cards is reachable by anyone at
# all -- the rate-limit entry was created before the "are you even playing?"
# check ran, so any passer-by, and every nick a nick-cycling flooder cared to
# use, left a row behind. Nothing ever removed them and reset did not clear
# them. Entries older than any gate we apply can never affect a decision.
proc ::clue::prune_lastcmd {} {
    variable lastcmd
    set now [clock seconds]
    foreach k [array names lastcmd] {
        if {![string is integer -strict $lastcmd($k)] || ($now - $lastcmd($k)) > 300} {
            unset -nocomplain lastcmd($k)
        }
    }
}

# audit4: independent hourly sweep -- see the comment on lastcmd_prune_timer
# in the config block above for why prune_lastcmd alone (only reachable from
# reset/rehash_recover) isn't enough on its own.
proc ::clue::lastcmd_sweep {} {
    variable lastcmd_prune_timer
    # audit5: re-arm even if the prune threw, or one error silently ends the sweep.
    catch { prune_lastcmd }
    set lastcmd_prune_timer [utimer 3600 ::clue::lastcmd_sweep]
}

# ---- per-channel enable/disable --------------------------------------------
# Resolves whether !clue can be STARTED in a given channel: that channel's
# own override if one has been set, otherwise the global default.
proc ::clue::channel_allowed {chan_} {
    variable allowed_default ; variable allowed_bychan
    set key [string tolower $chan_]
    if {[info exists allowed_bychan($key)]} { return $allowed_bychan($key) }
    return $allowed_default
}

# Handles "!clue enable|disable|active [#channel|default|*]". "active" is
# read-only and open to everyone (except "*", which lists channel names); the
# other two are gated by is_admin against the TARGET, not the channel the
# command was typed in. Never gated by channel_allowed itself, so a disabled
# channel can never lock out its own re-enable.
# audit5: the old version (a) checked ops in the channel the command was TYPED
# in, so an op of any small channel could enable/disable Clue in every other
# channel; (b) let anyone run "active *" and read back the bot's whole channel
# list, secret channels included; and (c) stored arbitrary user text as an
# allowed_bychan key, so one op could grow that array without bound.
proc ::clue::chan_toggle {nick uhand chan_ sub target} {
    variable allowed_default ; variable allowed_bychan
    set target [lindex [regexp -all -inline {\S+} [sanitize $target]] 0]
    if {$target eq ""} { set target $chan_ }
    set ltarget [string tolower $target]

    if {$ltarget eq "default"} {
        set kind dflt
    } elseif {$target eq "*"} {
        set kind all
    } elseif {[regexp {^[#&][^\s,\x07]{1,49}$} $target]} {
        set kind chan
    } else {
        to_player $nick $chan_ "Usage: !clue $sub \[#channel|default|*\]"
        return
    }

    if {$sub eq "active"} {
        switch -- $kind {
            all {
                if {![is_admin $nick $uhand ""]} {
                    to_player $nick $chan_ "Listing every channel is limited to bot admins. Try: !clue active #channel"
                    return
                }
                foreach c [channels] {
                    to_player $nick $chan_ "[string tolower $c]: [expr {[channel_allowed $c] ? {enabled} : {disabled}}]"
                }
            }
            dflt {
                to_player $nick $chan_ "Clue's default state is currently [expr {$allowed_default ? {enabled} : {disabled}}] (used by any channel without its own override)."
            }
            chan {
                to_player $nick $chan_ "Clue is currently [expr {[channel_allowed $target] ? {enabled} : {disabled}}] in $target."
            }
        }
        return
    }

    if {$kind eq "chan"} {
        if {![validchan $target]} {
            to_player $nick $chan_ "I'm not on $target, so I can't change its setting."
            return
        }
        set ok [is_admin $nick $uhand $target]
        set who "channel ops of $target or bot admins"
    } else {
        set ok [is_admin $nick $uhand ""]
        set who "bot admins"
    }
    if {!$ok} {
        to_player $nick $chan_ "Only $who can $sub Clue there."
        return
    }
    set val        [expr {$sub eq "enable" ? 1 : 0}]
    set state_word [expr {$val ? {enabled} : {disabled}}]

    switch -- $kind {
        dflt {
            set allowed_default $val
            to_player $nick $chan_ "Clue's default state set to $state_word (used by any channel without its own override)."
        }
        all {
            foreach c [channels] { set allowed_bychan([string tolower $c]) $val }
            to_player $nick $chan_ "Clue $state_word on every channel I'm currently on."
        }
        chan {
            set allowed_bychan($ltarget) $val
            to_player $nick $chan_ "Clue $state_word on $target."
        }
    }
}

# ---- departures, kicks and nick changes ------------------------------------
# Move a seat (and everything keyed by it) from one nickname to another.
proc ::clue::rename_player {old new} {
    variable players ; variable pend_sugg ; variable pend_disp ; variable pend_queue
    set i [lsearch -exact $players $old]
    if {$i < 0} { return 0 }
    if {[lsearch -exact $players $new] >= 0} { return 0 }
    set players [lreplace $players $i $i $new]
    # IRC nicknames cannot contain parentheses, so building the element name by
    # substitution here is unambiguous.
    foreach a {hand loc suspect out seen cpu} {
        if {[info exists ::clue::${a}($old)]} {
            set ::clue::${a}($new) [set ::clue::${a}($old)]
            unset ::clue::${a}($old)
        }
    }
    if {$pend_sugg eq $old} { set pend_sugg $new }
    if {$pend_disp eq $old} { set pend_disp $new }
    set q {}
    foreach p $pend_queue { lappend q [if {$p eq $old} {set new} {set p}] }
    set pend_queue $q
    return 1
}

proc ::clue::on_nick {nick uhost uhand chan_ newnick} {
    variable state ; variable chan
    if {$state eq "idle" || $chan_ ne $chan} { return }
    if {![isplaying $nick]} { return }
    # audit5: CPU seats and departed players are keyed by a nick a real IRC user can
    # happen to own ("Poirot" changing nick renamed the CPU's seat).
    if {[is_cpu $nick]} { return }
    if {[rename_player $nick $newnick]} {
        say "[b $nick] is now known as [b $newnick] - the seat follows them."
        return
    }
    # audit3: rename_player only refuses here because $newnick collides with
    # an existing seat (isplaying($nick) is already guaranteed true above, so
    # rename_player's other failure branch -- the old nick not being a
    # player -- can't be why). Previously this fell through to nothing: the
    # old seat ($nick) was left fully intact and still active, but the real
    # IRC user is no longer reachable under that nickname, and myturn's own
    # guard against a human hijacking a same-named CPU/player's turn means
    # nobody can ever act for that seat again either. With the default
    # turntimeout of 0 (no auto-pass), that seat's next turn stalls the game
    # forever -- exactly the failure mode this whole departure-handling block
    # exists to prevent for quit/part/kick. Treat a collided rename as a
    # departure instead of a silent no-op.
    drop_player $nick "changes nick to a name already in the game and abandons their seat"
}

# A quit removes them from IRC entirely, so no channel test applies. A part or
# a kick must be checked against the game channel -- without that, parting some
# unrelated channel the bot also sits in would knock you out of the game.
proc ::clue::on_sign {nick uhost uhand chan_ reason} {
    ::clue::drop_player $nick "disappears into the night"
}
# If the BOT leaves (parts, or is kicked from) the game channel, nobody can
# see the game any more -- and it held the one process-wide game slot, so no
# other channel could start one until an admin found it and ran !clue stop.
proc ::clue::on_part {nick uhost uhand chan_ reason} {
    variable chan
    if {$chan eq "" || ![string equal -nocase $chan_ $chan]} { return }
    if {[isbotnick $nick]} { reset ; return }
    ::clue::drop_player $nick "leaves the mansion"
}
proc ::clue::on_kick {nick uhost uhand chan_ target reason} {
    variable chan
    if {$chan eq "" || ![string equal -nocase $chan_ $chan]} { return }
    if {[isbotnick $target]} { reset ; return }
    ::clue::drop_player $target "is thrown out of the mansion"
}

proc ::clue::drop_player {nick why} {
    variable state ; variable players ; variable out ; variable cpu
    variable pend_active ; variable pend_sugg ; variable pend_disp
    variable pend_cards ; variable pend_queue ; variable pend_timer
    if {$state eq "idle"} { return }
    if {![isplaying $nick]} { return }
    # audit5: CPU seats are named like real nicks. Without this, a real user called
    # "Watson" quitting or parting knocked the CPU Watson out of the game. A player
    # who already departed is flagged the same way (cpu = 2, see below), which also
    # makes repeat quit/part events for them no-ops.
    if {[is_cpu $nick]} { return }

    if {$state eq "signup"} {
        set i [lsearch -exact $players $nick]
        if {$i >= 0} { set players [lreplace $players $i $i] }
        say "[b $nick] $why and leaves the sign-up. ([llength $players] still in)"
        # audit5: only CPU seats left (the stalled "not enough players" case)?
        # Nobody is here to !begin, and the single process-wide game slot would
        # stay taken. Release it.
        set humans 0
        foreach p $players { if {![is_cpu $p]} { incr humans } }
        if {$humans == 0} { reset }
        return
    }

    # mid-game: the seat stays in the rotation but is marked out so announce_turn
    # skips it. audit5: the seat is ALSO flagged cpu=2 ("gone"). Their cards stay
    # in play and are shown automatically (no prompt, no PM), and pm/to_player
    # never write to that nick again -- otherwise whoever next took the nick got
    # the departed player's hand from !cards and a "pick a card" prompt, and could
    # answer it. The old early-return for an already-out player (wrong accusation)
    # also skipped this, so an eliminated player who then quit was never released.
    set wasout [expr {[info exists out($nick)] && $out($nick)}]
    set out($nick) 1
    set cpu($nick) 2
    if {$wasout} {
        say "[b $nick] $why."
    } else {
        say "[b $nick] $why - their investigation ends here."
    }

    set wasturn [expr {[curnick] eq $nick}]

    if {$pend_active} {
        if {$pend_sugg eq $nick} {
            # nobody left to show a card TO -- abandon the suggestion
            if {$pend_timer ne ""} { catch {killutimer $pend_timer} ; set pend_timer "" }
            set pend_active 0 ; set pend_disp "" ; set pend_cards {} ; set pend_queue {}
            say "The suggestion dies with them."
            end_turn
            return
        }
        if {$pend_disp eq $nick} {
            # we were waiting on THIS player's card: their hand is still in play,
            # so show for them (do_show also cancels the show-timeout).
            do_show $nick [lindex $pend_cards 0]
            return
        }
        return
    }

    if {$wasturn} { end_turn ; return }
    # not their turn: make sure the game hasn't just run out of live players
    check_last_standing
}

# If wrong accusations and departures have left a single active player, that
# player has won by default -- this is the standard rule, and without it a
# two-player game where one accuses wrongly simply sits there forever.
proc ::clue::check_last_standing {} {
    variable state ; variable players ; variable out ; variable cpu
    if {$state ne "playing"} { return 0 }
    # audit5: every human gone (cpu = 2 marks a departed player)? Nobody is left to
    # watch, and CPU-only turns would otherwise tick on in the channel until one
    # of them solved it -- so close the case.
    set humans 0
    foreach p $players { if {![info exists cpu($p)]} { incr humans } }
    if {$humans == 0} {
        say "Every human detective has left the mansion - the house detectives close the case."
        reveal_envelope ; reset
        return 1
    }
    set live {}
    foreach p $players { if {[info exists out($p)] && $out($p) == 0} { lappend live $p } }
    if {[llength $live] > 1} { return 0 }
    if {[llength $live] == 1} {
        say "[b [lindex $live 0]] is the last detective standing and wins by default."
    } else {
        say "Everyone has made a wrong accusation. The case goes cold..."
    }
    reveal_envelope ; reset
    return 1
}

# ============================ signup ========================================
proc ::clue::pub_clue {nick uhost uhand chan_ text} {
    variable state ; variable chan ; variable players ; variable minplayers ; variable maxplayers
    variable signuptimer ; variable signupwait ; variable outmode
    # Every branch below answers whoever typed it (usage, refusals, status),
    # so the whole command is rate-limited per nick.
    if {[ratelimited clue:$nick 2]} { return }
    set arg   [string tolower [string trim $text]]
    set words [regexp -all -inline {\S+} $arg]
    set sub   [lindex $words 0]
    set rest  [join [lrange $words 1 end] " "]

    # audit4: enable/disable/active dispatched before the channel_allowed gate
    # below, so a disabled channel can never lock out its own re-enable.
    if {$sub eq "enable" || $sub eq "disable" || $sub eq "active"} {
        chan_toggle $nick $uhand $chan_ $sub $rest
        return
    }
    if {![channel_allowed $chan_]} { return }
    if {$sub eq "output"} {
        if {$rest eq ""} {
            to_player $nick $chan_ "Output mode is [b $outmode]. Options: notice, msg, channel, chnotice."
            return
        }
        # audit5: outmode is one process-wide setting. Judge the requester against
        # the running game's channel if there is one (else the channel they typed
        # in), so an op of some bystander channel cannot re-route a live game.
        if {![is_admin $nick $uhand [expr {$state eq "idle" ? $chan_ : $chan}]]} {
            to_player $nick $chan_ "Only channel ops or bot admins can change the output mode." ; return
        }
        set m [lindex $words 1]
        if {[lsearch -exact {notice msg channel chnotice} $m] < 0} {
            to_player $nick $chan_ "Unknown mode. Options: notice, msg, channel, chnotice." ; return
        }
        set outmode $m
        to_player $nick $chan_ "Output mode is now [b $m] (until the next .rehash; edit outmode in clue.tcl to make it permanent)."
        return
    }
    if {$sub eq "help" || $sub eq "rules"} { pub_help $nick $uhost $uhand $chan_ $rest ; return }
    if {$sub eq "stop"} {
        if {$state eq "idle"} { to_player $nick $chan_ "No Clue game running." ; return }
        # audit5: was checked against the channel the command was TYPED in, so an
        # op of any other channel where Clue is enabled could abort this game.
        if {![is_admin $nick $uhand $chan]} {
            to_player $nick $chan_ "Only ops of $chan or bot admins can stop the game." ; return
        }
        say "[b "Clue"] game aborted by $nick."
        if {$chan_ ne $chan} { to_player $nick $chan_ "Clue game in $chan aborted." }
        reset ; return
    }
    # audit5: anything else after "!clue" used to START A GAME ("!clue stpo" did).
    if {$sub ne "" && $sub ne "start"} {
        to_player $nick $chan_ "Unknown option \"[sanitize $sub]\". Type !clue to start a game, or !cluehelp."
        return
    }
    if {$state ne "idle"} {
        to_player $nick $chan_ "A Clue game is already [expr {$state eq {signup} ? {signing up} : {in progress}}]. Type !join or wait for it to finish."
        return
    }
    reset
    set state "signup" ; set chan $chan_ ; set players [list $nick]
    reply $chan_ "[b "CLUE"] - A murder at the mansion! [b $nick] starts a game. Type [b "!join"] to play ($minplayers-$maxplayers players), then [b "!begin"] to deal the cards. House detectives join in $signupwait sec if no one else does."
    if {$signuptimer ne ""} { catch {killutimer $signuptimer} }
    set signuptimer [arm $signupwait ::clue::signup_timeout]
}

proc ::clue::signup_timeout {} {
    variable signuptimer ; variable state ; variable players ; variable minplayers
    variable cpu ; variable cpunames
    set signuptimer ""
    if {$state ne "signup"} { return }
    if {[llength $players] >= $minplayers} { return }
    set pool $cpunames
    foreach p $players { set pool [lsearch -all -inline -not -exact -nocase $pool $p] }
    while {[llength $players] < $minplayers && [llength $pool] > 0} {
        set name [lindex $pool 0] ; set pool [lrange $pool 1 end]
        lappend players $name
        set cpu($name) 1
        say "[b $name] (CPU) joins the investigation. ([llength $players] in)"
    }
    if {[llength $players] < $minplayers} {
        say "Not enough players to start, and no detectives left to call in."
        return
    }
    say "No more takers - the house detectives step in. Dealing cards..."
    start_game
}

proc ::clue::pub_join {nick uhost uhand chan_ text} {
    variable state ; variable chan ; variable players ; variable maxplayers
    if {$state ne "signup"} { return }
    if {$chan_ ne $chan} { return }
    # the refusals below answer anyone in the channel: rate-limited per nick
    if {[isplaying $nick]} {
        if {![ratelimited join:$nick]} { to_player $nick $chan_ "$nick, you're already in." }
        return
    }
    # audit5: a real nick that differs from a seated CPU's only by case ("poirot")
    # would otherwise get its own seat next to the CPU.
    foreach p $players {
        if {[is_cpu $p] && [string equal -nocase $p $nick]} {
            if {![ratelimited join:$nick]} { to_player $nick $chan_ "Sorry $nick, that name is taken by a house detective - change your nick to join." }
            return
        }
    }
    if {[llength $players] >= $maxplayers} {
        if {![ratelimited join:$nick]} { to_player $nick $chan_ "Sorry $nick, the mansion is full ($maxplayers players)." }
        return
    }
    lappend players $nick
    reply $chan_ "$nick joins the investigation. ([llength $players] in)"
}

proc ::clue::pub_begin {nick uhost uhand chan_ text} {
    variable state ; variable chan ; variable players ; variable minplayers ; variable signuptimer
    if {$state ne "signup" || $chan_ ne $chan} { return }
    if {![isplaying $nick]} { return }
    if {[llength $players] < $minplayers} {
        to_player $nick $chan_ "Need at least $minplayers players. Only [llength $players] so far."
        return
    }
    if {$signuptimer ne ""} { catch {killutimer $signuptimer} ; set signuptimer "" }
    start_game
}

proc ::clue::start_game {} {
    variable state ; variable players
    variable suspects ; variable weapons ; variable rooms
    variable env_suspect ; variable env_weapon ; variable env_room
    variable hand ; variable loc ; variable suspect ; variable out ; variable seen
    variable tokloc ; variable turn ; variable signuptimer
    if {$signuptimer ne ""} { catch {killutimer $signuptimer} ; set signuptimer "" }
    # audit5: dealing needs one distinct token per seat; refuse rather than hand a
    # 7th player an empty suspect name.
    if {[llength $players] < 1 || [llength $players] > [llength $suspects]} {
        say "Cannot deal: bad number of players."
        reset ; return
    }
    # seal the envelope
    set env_suspect [lindex [shuffle $suspects] 0]
    set env_weapon  [lindex [shuffle $weapons]  0]
    set env_room    [lindex [shuffle $rooms]    0]
    # deck = everything else
    set deck {}
    foreach c $suspects { if {$c ne $env_suspect} { lappend deck $c } }
    foreach c $weapons  { if {$c ne $env_weapon}  { lappend deck $c } }
    foreach c $rooms    { if {$c ne $env_room}    { lappend deck $c } }
    set deck [shuffle $deck]
    # assign tokens and deal
    set i 0
    foreach p $players {
        set suspect($p) [lindex $suspects $i]
        set hand($p) {}
        set loc($p) ""
        set out($p) 0
        set seen($p) {}
        incr i
    }
    set p 0
    foreach c $deck {
        set who [lindex $players $p]
        lappend hand($who) $c
        set p [expr {($p + 1) % [llength $players]}]
    }
    # init token locations to a neutral spot
    foreach s $suspects { set tokloc($s) "" }
    foreach p $players {
        lappend seen($p) {*}$hand($p)
        set seen($p) [lsort -unique $seen($p)]
    }
    set state "playing" ; set turn 0
    say "The body is found. The cards are dealt and one suspect, one weapon, and one room are sealed in the [b "confidential envelope"]."
    foreach p $players {
        pm $p "You are [b $suspect($p)]. Your hand: [join $hand($p) {, }]"
        pm $p "These cards are NOT in the envelope (you hold them). Use !cards anytime to review what you know."
    }
    announce_turn
}

# ============================ turn flow =====================================
proc ::clue::announce_turn {} {
    variable players ; variable turn ; variable out ; variable suspect
    variable t_rolled ; variable t_roll ; variable t_acted ; variable turntimer ; variable turntimeout
    variable cpuwait
    # audit-fix: guard the modulo. Every "% [llength $players]" in this file is
    # a divide-by-zero the moment the seat list is empty, and drop_player can
    # now empty it. Bail out instead of throwing out of a timer callback.
    if {[llength $players] == 0} { reset ; return }
    # audit-fix: one shared check for "is there still a game here", which also
    # implements the standard rule that the last active player wins -- a
    # two-player game where one accused wrongly used to sit forever.
    if {[check_last_standing]} { return }
    # skip eliminated players
    set tries 0
    while {$tries <= [llength $players] && [info exists out([curnick])] && $out([curnick]) == 1} {
        set turn [expr {($turn + 1) % [llength $players]}]
        incr tries
    }
    set t_rolled 0 ; set t_roll 0 ; set t_acted 0
    set who [curnick]
    if {[is_cpu $who]} {
        say "It's [b $who]'s turn ([b $suspect($who)]). The house detective ponders the clues..."
        if {$turntimer ne ""} { catch {killutimer $turntimer} }
        set turntimer [arm $cpuwait ::clue::cpu_turn]
        return
    }
    say "It's [b $who]'s turn ([b $suspect($who)]). [where_str $who] Type [b "!roll"] to move, [b "!suggest <suspect> <weapon>"] if you're in a room, [b "!accuse ..."], or [b "!pass"]."
    if {$turntimeout > 0} {
        if {$turntimer ne ""} { catch {killutimer $turntimer} }
        set turntimer [arm $turntimeout ::clue::turn_timeout]
    }
}

proc ::clue::where_str {nick} {
    variable loc
    if {$loc($nick) eq ""} { return "You are in the hallway." }
    return "You are in the [b $loc($nick)]."
}

proc ::clue::turn_timeout {} {
    variable turntimer ; variable pend_active ; variable state
    set turntimer ""
    if {$state ne "playing"} { return }
    # A pending disprove has its own show-timeout that will end the turn;
    # ending it here too would advance the turn twice and skip a player.
    if {$pend_active} { return }
    set who [curnick]
    if {$who eq ""} { return }
    say "[b $who] took too long and forfeits the turn."
    end_turn
}

proc ::clue::end_turn {} {
    variable turn ; variable players ; variable turntimer
    if {$turntimer ne ""} { catch {killutimer $turntimer} ; set turntimer "" }
    if {[llength $players] == 0} { reset ; return }   ;# audit-fix: % 0 guard
    set turn [expr {($turn + 1) % [llength $players]}]
    announce_turn
}

# guard: is it nick's turn during play, in the game channel, no pending disprove?
proc ::clue::myturn {nick chan_} {
    variable state ; variable chan ; variable pend_active
    if {$state ne "playing" || $chan_ ne $chan} { return 0 }
    if {$pend_active} { return 0 }
    if {[curnick] ne $nick} { return 0 }
    # CPU seats act only via cpu_turn; a human who /nicks to a seated CPU's
    # name would otherwise pass the curnick check and hijack its turn.
    if {[is_cpu $nick]} { return 0 }
    return 1
}

proc ::clue::pub_roll {nick uhost uhand chan_ text} {
    variable t_rolled ; variable t_roll ; variable outmode
    if {![myturn $nick $chan_]} { return }
    if {$t_rolled} { to_player $nick $chan_ "You already rolled ($t_roll). Use !go <room>, !suggest, or !pass." ; return }
    set d1 [expr {int(rand()*6)+1}] ; set d2 [expr {int(rand()*6)+1}]
    set t_roll [expr {$d1 + $d2}] ; set t_rolled 1
    set reach [reachable $nick $t_roll]
    if {[llength $reach] == 0} {
        reply $chan_ "$nick rolls $d1+$d2 = [b $t_roll], but can't reach any room. !pass to end your turn."
        return
    }
    if {$outmode eq "channel"} {
        reply $chan_ "$nick rolls $d1+$d2 = [b $t_roll]. You can enter: [join $reach {, }]. Use [b "!go <room>"]."
    } else {
        # everyone sees the roll; only the roller needs the (long) room list
        reply $chan_ "$nick rolls $d1+$d2 = [b $t_roll]."
        to_player $nick $chan_ "You can enter: [join $reach {, }]. Use [b "!go <room>"]."
    }
}

proc ::clue::reachable {nick roll} {
    variable loc ; variable rooms
    set here $loc($nick)
    set out {}
    foreach r $rooms {
        if {$r eq $here} { continue }
        if {$here eq ""} { lappend out $r ; continue }   ;# hallway: any room
        if {[dist $here $r] <= $roll} { lappend out $r }
    }
    return $out
}

proc ::clue::pub_go {nick uhost uhand chan_ text} {
    variable t_rolled ; variable t_roll ; variable t_acted ; variable loc ; variable rooms ; variable suspect ; variable tokloc
    if {![myturn $nick $chan_]} { return }
    if {$t_acted} { to_player $nick $chan_ "You already moved this turn. Make a !suggest or !pass." ; return }
    set dest [matchcard [string trim $text] $rooms]
    if {$dest eq ""} { to_player $nick $chan_ "Unknown room. Rooms: [join $rooms {, }]" ; return }
    # audit5: the help text has always promised secret passages are "free, no roll
    # needed", but !go demanded a roll first. Honour it: a passage (step-distance 0
    # to a DIFFERENT room) is allowed before rolling and uses up the move.
    set here $loc($nick)
    set passage [expr {$here ne "" && $dest ne $here && [dist $here $dest] == 0}]
    if {!$t_rolled && !$passage} { to_player $nick $chan_ "Roll first with !roll (or take a secret passage without rolling)." ; return }
    set reach [expr {$passage ? [list $dest] : [reachable $nick $t_roll]}]
    if {[lsearch -exact $reach $dest] < 0} {
        to_player $nick $chan_ "You can't reach the $dest on a roll of $t_roll. Reachable: [join $reach {, }]"
        return
    }
    if {!$t_rolled} { set t_rolled 1 ; set t_roll 0 }
    set loc($nick) $dest
    set tokloc($suspect($nick)) $dest
    set t_acted 1
    if {$here ne "" && [dist $here $dest] == 0} {
        reply $chan_ "[b $nick] takes the [b "secret passage"] into the [b $dest]! Make a [b "!suggest <suspect> <weapon>"] or !pass."
    } else {
        reply $chan_ "[b $nick] enters the [b $dest]. Make a [b "!suggest <suspect> <weapon>"] or !pass."
    }
}

proc ::clue::pub_suggest {nick uhost uhand chan_ text} {
    variable loc ; variable suspect ; variable tokloc ; variable players ; variable suspects ; variable weapons
    if {![myturn $nick $chan_]} { return }
    if {$loc($nick) eq ""} { to_player $nick $chan_ "You must be in a room to make a suggestion. Move there first." ; return }
    set parsed [parse_cards $text 0]
    set sus [lindex $parsed 0] ; set wea [lindex $parsed 1]
    if {$sus eq "" || $wea eq ""} {
        to_player $nick $chan_ "Usage: !suggest <suspect> <weapon>  (room = where you stand). Suspects: [join $suspects {, }]. Weapons: [join $weapons {, }]."
        return
    }
    set room $loc($nick)
    # pull the suggested suspect's token into this room (and the player if any)
    set tokloc($sus) $room
    foreach p $players {
        if {$suspect($p) eq $sus && $p ne $nick} { set loc($p) $room }
    }
    say "[b $nick] suggests it was [b $sus] in the [b $room] with the [b $wea]."
    begin_disprove $nick $sus $wea $room
}

proc ::clue::begin_disprove {sugg sus wea room} {
    variable players ; variable turn ; variable pend_active ; variable pend_sugg
    variable pend_queue ; variable pend_s ; variable pend_w ; variable pend_r
    # clockwise queue starting from player after the suggester
    set idx [lsearch -exact $players $sugg]
    set n [llength $players]
    set q {}
    for {set k 1} {$k < $n} {incr k} {
        lappend q [lindex $players [expr {($idx + $k) % $n}]]
    }
    set pend_active 1 ; set pend_sugg $sugg
    set pend_s $sus ; set pend_w $wea ; set pend_r $room
    set pend_queue $q
    disprove_next
}

proc ::clue::disprove_next {} {
    variable pend_queue ; variable pend_sugg ; variable pend_s ; variable pend_w ; variable pend_r
    variable pend_active ; variable pend_disp ; variable pend_cards ; variable pend_timer ; variable hand
    variable showtimeout
    if {[llength $pend_queue] == 0} {
        say "No one could disprove the suggestion! [b $pend_sugg] may want to take note..."
        # the suggester learns nothing was shown; turn ends
        set pend_active 0
        end_turn
        return
    }
    set who [lindex $pend_queue 0]
    set pend_queue [lrange $pend_queue 1 end]
    set matches {}
    foreach c [list $pend_s $pend_w $pend_r] {
        if {[lsearch -exact $hand($who) $c] >= 0} { lappend matches $c }
    }
    if {[llength $matches] == 0} {
        say "[b $who] cannot disprove it."
        disprove_next
        return
    }
    # SECURITY (game integrity): identical public wording whether the disprover
    # holds one or several of the three cards, so observers can't deduce how many
    # matching cards a player holds. Only the suggester learns the actual card.
    say "[b $who] can disprove it..."
    if {[llength $matches] == 1 || [is_cpu $who]} {
        do_show $who [lindex $matches 0]
        return
    }
    # human holding 2+ matches: let them choose privately (no extra public line)
    set pend_disp $who
    set pend_cards $matches
    pm $who "You can disprove [b $pend_sugg]'s suggestion. You hold: [join $matches {, }]. Reply PRIVATELY with [b "/msg [botn] !show <card>"] within $showtimeout sec. (Don't say it in the channel or everyone sees your card.)"
    if {$pend_timer ne ""} { catch {killutimer $pend_timer} }
    set pend_timer [arm $showtimeout ::clue::show_timeout]
}

proc ::clue::show_timeout {} {
    variable pend_timer ; variable pend_disp ; variable pend_cards
    variable state ; variable pend_active
    set pend_timer ""
    if {$state ne "playing" || !$pend_active} { return }
    if {$pend_disp eq "" || [llength $pend_cards] == 0} { return }
    # audit5: pick at random -- "always the first match" made the auto-shown card
    # predictable (suspect before weapon before room).
    do_show $pend_disp [lindex [shuffle $pend_cards] 0]
}

proc ::clue::do_show {who card} {
    variable pend_sugg ; variable pend_active ; variable pend_disp ; variable pend_cards
    variable pend_timer ; variable seen
    if {$pend_timer ne ""} { catch {killutimer $pend_timer} ; set pend_timer "" }
    set sugg $pend_sugg
    pm $sugg "[b $who] secretly shows you the [b $card]. (It is NOT in the envelope.)"
    pm $who "You showed the [b $card] to [b $sugg]."
    say "[b $who] shows a card privately to [b $sugg]. The suggestion is disproved."
    # record knowledge for the suggester
    if {[info exists seen($sugg)] && [lsearch -exact $seen($sugg) $card] < 0} { lappend seen($sugg) $card }
    set pend_active 0 ; set pend_disp "" ; set pend_cards {}
    end_turn
}

# A card reveal must stay secret. If the disprover uses !show in the channel,
# do NOT process it (processing would have the bot confirm/act on a leaked card).
# Privately nudge them to the documented /msg interface; the show-timeout still
# auto-resolves if they never do, so this can't deadlock the turn.
proc ::clue::pub_show {nick uhost uhand chan_ text} {
    variable pend_active ; variable pend_disp
    if {$pend_active && $nick eq $pend_disp} {
        pm $nick "Keep it secret! Send your card privately: [b "/msg [botn] !show <card>"]"
    }
}
proc ::clue::msg_show {nick uhost uhand text}        { ::clue::handle_show $nick $text }

proc ::clue::handle_show {nick text} {
    variable pend_active ; variable pend_disp ; variable pend_cards
    if {!$pend_active || $nick ne $pend_disp} { return }
    set card [matchcard [string trim $text] $pend_cards]
    if {$card eq ""} {
        pm $nick "You must show one of: [join $pend_cards {, }]"
        return
    }
    do_show $nick $card
}

# ============================ CPU players ===================================
proc ::clue::is_cpu {nick} {
    variable cpu
    return [expr {[info exists cpu($nick)] && $cpu($nick)}]
}

# cards in $lst that this nick has NOT ruled out (still possible for envelope)
proc ::clue::cpu_unseen {nick lst} {
    variable seen
    set out {}
    foreach c $lst { if {[lsearch -exact $seen($nick) $c] < 0} { lappend out $c } }
    return $out
}

proc ::clue::cpu_turn {} {
    variable state ; variable pend_active ; variable players ; variable turntimer
    variable loc ; variable tokloc ; variable suspect ; variable out
    variable suspects ; variable weapons ; variable rooms
    variable env_suspect ; variable env_weapon ; variable env_room
    set turntimer ""
    if {$state ne "playing" || $pend_active} { return }
    set me [curnick]
    if {$me eq "" || ![is_cpu $me]} { return }

    set sus_left [cpu_unseen $me $suspects]
    set wea_left [cpu_unseen $me $weapons]
    set rm_left  [cpu_unseen $me $rooms]

    # solved? exactly one candidate left in each category -> accuse
    if {[llength $sus_left] == 1 && [llength $wea_left] == 1 && [llength $rm_left] == 1} {
        set s [lindex $sus_left 0] ; set w [lindex $wea_left 0] ; set r [lindex $rm_left 0]
        say "[b $me] makes a FINAL ACCUSATION: [b $s] in the [b $r] with the [b $w]!"
        if {$s eq $env_suspect && $w eq $env_weapon && $r eq $env_room} {
            say "The envelope is opened... [b "CORRECT!"] [b $me] has solved the murder! \[ $env_suspect | $env_weapon | $env_room \]"
            reset ; return
        }
        say "Wrong! The envelope tells a different story. [b $me] is out of the running (but must still reveal cards to others)."
        set out($me) 1
        end_turn ; return
    }

    # roll and move
    set d1 [expr {int(rand()*6)+1}] ; set d2 [expr {int(rand()*6)+1}]
    set roll [expr {$d1 + $d2}]
    say "[b $me] rolls $d1+$d2 = [b $roll]."
    set reach [reachable $me $roll]
    if {[llength $reach] > 0} {
        # prefer a room still in the running, to gather info
        set want {}
        foreach r $reach { if {[lsearch -exact $rm_left $r] >= 0} { lappend want $r } }
        if {[llength $want] == 0} { set want $reach }
        set dest [lindex [shuffle $want] 0]
        set here $loc($me)
        set loc($me) $dest
        set tokloc($suspect($me)) $dest
        if {$here ne "" && [dist $here $dest] == 0} {
            say "[b $me] takes the [b "secret passage"] into the [b $dest]."
        } else {
            say "[b $me] enters the [b $dest]."
        }
    }
    if {$loc($me) eq ""} {
        say "[b $me] can't reach a room and waits it out."
        end_turn ; return
    }

    # make a suggestion drawn from still-possible cards
    set spool $sus_left ; if {[llength $spool] == 0} { set spool $suspects }
    set wpool $wea_left ; if {[llength $wpool] == 0} { set wpool $weapons }
    set s [lindex [shuffle $spool] 0]
    set w [lindex [shuffle $wpool] 0]
    set room $loc($me)
    set tokloc($s) $room
    foreach p $players {
        if {$suspect($p) eq $s && $p ne $me} { set loc($p) $room }
    }
    say "[b $me] suggests it was [b $s] in the [b $room] with the [b $w]."
    begin_disprove $me $s $w $room
}

# ============================ accusation ====================================
proc ::clue::pub_accuse {nick uhost uhand chan_ text} {
    variable suspects ; variable weapons ; variable rooms ; variable out
    variable env_suspect ; variable env_weapon ; variable env_room
    if {![myturn $nick $chan_]} { return }
    set parsed [parse_cards $text 1]
    set sus [lindex $parsed 0] ; set wea [lindex $parsed 1] ; set rm [lindex $parsed 2]
    if {$sus eq "" || $wea eq "" || $rm eq ""} {
        to_player $nick $chan_ "Usage: !accuse <suspect> <weapon> <room>  -- this is final and you get only one!"
        return
    }
    say "[b $nick] makes a FINAL ACCUSATION: [b $sus] in the [b $rm] with the [b $wea]!"
    if {$sus eq $env_suspect && $wea eq $env_weapon && $rm eq $env_room} {
        say "The envelope is opened... [b "CORRECT!"] [b $nick] has solved the murder! \[ $env_suspect | $env_weapon | $env_room \]"
        reset
        return
    }
    say "Wrong! The envelope tells a different story. [b $nick] is out of the running (but must still reveal cards to others)."
    set out($nick) 1
    end_turn
}

# ============================ misc commands =================================
proc ::clue::pub_pass {nick uhost uhand chan_ text} {
    if {![myturn $nick $chan_]} { return }
    reply $chan_ "$nick ends the turn."
    end_turn
}

proc ::clue::pub_cards {nick uhost uhand chan_ text} {
    variable state
    # !cards is shared with cribbage/casino: from the channel, only answer
    # someone actually seated in a running Clue game.
    if {$state ne "playing" || ![isplaying $nick] || [is_cpu $nick]} { return }
    ::clue::send_cards $nick
}
proc ::clue::msg_cards {nick uhost uhand text}        { ::clue::send_cards $nick }

proc ::clue::send_cards {nick} {
    variable state ; variable hand ; variable seen ; variable suspects ; variable weapons ; variable rooms ; variable suspect
    # audit-fix: the rate-limit ran BEFORE the "are you playing?" test, so every
    # passer-by who /msg'd the bot !cards got a permanent lastcmd row keyed by
    # their nick. Test membership first; only real players ever create a row.
    # audit5: this reply had no rate limit at all, so anyone could /msg !cards in a
    # loop and make the bot spend its queue answering. One shared key (not a per-
    # nick one -- that would recreate the permanent-row leak fixed above).
    if {$state ne "playing" || ![isplaying $nick] || [is_cpu $nick]} {
        if {![ratelimited notplaying 2]} { pm $nick "You're not in an active game." }
        return
    }
    if {[ratelimited cards:$nick]} { return }
    pm $nick "=== Your detective notebook ([b $suspect($nick)]) ==="
    pm $nick "Hand: [join $hand($nick) {, }]"
    foreach {label lst} [list SUSPECTS $suspects WEAPONS $weapons ROOMS $rooms] {
        set line {}
        foreach c $lst {
            if {[lsearch -exact $seen($nick) $c] >= 0} {
                lappend line "$c \[X]"
            } else {
                lappend line "$c \[?]"
            }
        }
        pm $nick "$label: [join $line { | }]"
    }
    pm $nick "\[X] = ruled out (seen / in your hand).  \[?] = still possible for the envelope."
}

proc ::clue::pub_board {nick uhost uhand chan_ text} {
    variable state ; variable chan ; variable suspects ; variable tokloc ; variable players ; variable suspect ; variable out
    if {$state ne "playing" || $chan_ ne $chan} { return }
    if {[ratelimited board:$nick]} { return }
    set lines {}
    foreach s $suspects {
        set where [expr {$tokloc($s) eq "" ? "hallway" : $tokloc($s)}]
        set tag ""
        foreach p $players { if {$suspect($p) eq $s} { set tag " ($p[expr {$out($p)?{ - OUT}:{}}])" } }
        lappend lines "$s: $where$tag"
    }
    to_player $nick $chan_ "[b "Mansion"] - [join $lines { | }]"
}

proc ::clue::pub_whoseturn {nick uhost uhand chan_ text} {
    variable state ; variable chan ; variable suspect
    if {$state ne "playing" || $chan_ ne $chan} { return }
    if {[ratelimited whoseturn:$nick]} { return }
    set who [curnick]
    if {$who eq ""} { return }
    to_player $nick $chan_ "It's [b $who]'s turn ([b $suspect($who)])."
}

proc ::clue::reveal_envelope {} {
    variable env_suspect ; variable env_weapon ; variable env_room
    if {$env_suspect eq "" || $env_weapon eq "" || $env_room eq ""} { return }
    say "The solution was: [b $env_suspect] in the [b $env_room] with the [b $env_weapon]."
}

# ============================ help ==========================================
# audit-fix: the command list existed only as a comment at the top of this
# file. In the channel there was no way to discover !go, !suggest, !accuse,
# !board or the private !show flow at all -- !clue just started a game, and
# during a game it only said "already in progress". Both a public and a /msg
# form, and "!clue help" now routes here too.
# audit-fix (follow-up): helplines used to be a single fixed dump with no
# way to ask about just one part of the game. Rebuilt as one proc/one
# switch on an optional topic, same shape as this bot's other game
# scripts' own "!<game>help [topic]" commands -- "!cluehelp" (or /msg
# "!cluehelp") with no argument still prints the same full overview as
# before, unabridged; a topic narrows it to just that part.
proc ::clue::helplines {{topic ""}} {
    variable minplayers ; variable maxplayers
    variable showtimeout ; variable turntimeout
    set topic [string tolower [string trim $topic]]
    set l {}
    switch -- $topic {
        setup - join - signup {
            lappend l "[b "Setup:"] [b !clue] starts a sign-up - [b !join] to get in - [b !begin] to deal. If nobody joins, house detectives (CPUs) fill the seats after $::clue::signupwait sec."
            lappend l "$minplayers-$maxplayers players. Check [b "!clue active"] to see whether this channel has the game turned on."
        }
        turn - roll - go - move {
            lappend l "[b "Your turn:"] [b !roll] (2d6, lists the rooms you can reach) - [b "!go <room>"] to move - [b "!suggest <suspect> <weapon>"] (the room is wherever you stand) - [b !pass] to end it."
            lappend l "Secret passages: Study<->Kitchen, Lounge<->Conservatory (free move, no roll needed)."
            if {$turntimeout > 0} {
                lappend l "Idle turns auto-pass after $turntimeout sec."
            } else {
                lappend l "Turns do not time out."
            }
            lappend l "If a player quits, parts or is kicked the game moves on without them; their cards stay in play and the bot shows them automatically. If every human leaves, the case is closed."
        }
        suggest - disprove - show {
            lappend l "[b "Suggesting"] pulls that suspect's token into your room. Players to your left, in order, must privately show you ONE matching card if they hold any."
            lappend l "[b "If you are asked to disprove"] and hold more than one match, pick with [b "/msg [botn] !show <card>"] - never in the channel. You get $showtimeout sec, then the bot picks for you."
        }
        accuse - accusation {
            lappend l "[b "Accusing:"] [b "!accuse <suspect> <weapon> <room>"] - ONE per game. Right, you win. Wrong, you are out but still show cards."
        }
        cards - notes - board {
            lappend l "[b "Anytime:"] [b !cards] / [b !notes] (your hand + what you have ruled out, sent privately) - [b !board] (where every token is) - [b !whoseturn] - [b !cluehelp]."
            lappend l "\[X] = ruled out (seen / in your hand). \[?] = still possible for the envelope."
        }
        admin - stop - enable - disable - active {
            lappend l "Ops of the game channel or bot admins can abort a game any time with [b "!clue stop"]."
            lappend l "[b "!clue output"] shows where replies to a single player go ($::clue::outmode now); ops can set it to notice, msg, channel or chnotice."
            lappend l "[b "!clue enable|disable \[#channel\]"] (ops of that channel, or bot admins) turns the game on or off there. [b "!clue enable|disable default|*"] (bot admins only) sets the global default / every channel the bot is on. [b "!clue active \[#channel|default\]"] (anyone) reports the current state."
            if {$turntimeout > 0} {
                lappend l "Idle turns also auto-pass after $turntimeout sec on their own."
            }
        }
        default {
            lappend l "[b "CLUE"] - deduce who did it, with what, and where. $minplayers-$maxplayers players, in whichever channels it's enabled for (see [b "!clue active"])."
            lappend l "[b "Setup:"] [b !clue] starts a sign-up - [b !join] to get in - [b !begin] to deal. If nobody joins, house detectives (CPUs) fill the seats."
            lappend l "[b "Your turn:"] [b !roll] (2d6, lists the rooms you can reach) - [b "!go <room>"] to move - [b "!suggest <suspect> <weapon>"] (the room is wherever you stand) - [b !pass] to end it."
            lappend l "[b "Suggesting"] pulls that suspect's token into your room. Players to your left, in order, must privately show you ONE matching card if they hold any."
            lappend l "[b "If you are asked to disprove"] and hold more than one match, pick with [b "/msg [botn] !show <card>"] - never in the channel. You get $showtimeout sec, then the bot picks for you."
            lappend l "[b "Accusing:"] [b "!accuse <suspect> <weapon> <room>"] - ONE per game. Right, you win. Wrong, you are out but still show cards."
            lappend l "[b "Anytime:"] [b !cards] / [b !notes] (your hand + what you have ruled out, sent privately) - [b !board] (where every token is) - [b !whoseturn] - [b !cluehelp]."
            lappend l "[b "Names are forgiving:"] \"scar lead\" matches Miss Scarlet + Lead Pipe; periods are optional (\"mr green\"). Separate with spaces, commas or |. Secret passages: Study<->Kitchen, Lounge<->Conservatory (free move)."
            if {$turntimeout > 0} {
                lappend l "Idle turns auto-pass after $turntimeout sec. Ops or bot admins can abort with [b "!clue stop"]."
            } else {
                lappend l "Turns do not time out. Ops or bot admins can abort a stuck game with [b "!clue stop"]."
            }
            lappend l "For details on any of these: [b "!cluehelp \[setup|turn|suggest|accuse|cards|admin\]"]"
        }
    }
    return $l
}
proc ::clue::pub_help {nick uhost uhand chan_ text} {
    # Help is intentionally available in any channel, enabled or not. The pub bind
    # mask is cmdprefix + "cluehelp" (see install_binds), so users type !cluehelp.
    # audit5: the limiter key was one global "help" row, so a single user spamming
    # !cluehelp silenced help for everyone; it is now per nick, and shares its key
    # (and pruning) with the /msg form.
    if {[ratelimited help:$nick 10]} { return }
    foreach line [helplines [string trim $text]] { to_player $nick $chan_ $line }
}
proc ::clue::msg_help {nick uhost uhand text} {
    if {[ratelimited help:$nick 5]} { return }
    foreach line [helplines [string trim $text]] { pm $nick $line }
}

# ============================ unload ========================================
# audit5: there was no way to remove this script. A hand-typed `namespace delete
# ::clue` leaves every armed utimer firing into procs that no longer exist
# ("invalid command name" out of the timer queue, forever) and every bind live.
# unload does it in the safe order -- stop timers, tell the channel, unbind,
# and only then delete the namespace (which takes all game state with it).
#   Eggdrop partyline:   .tcl ::clue::unload
proc ::clue::unload {} {
    variable state ; variable pend_timer ; variable turntimer ; variable signuptimer
    variable lastcmd_prune_timer
    foreach tv {pend_timer turntimer signuptimer lastcmd_prune_timer} {
        if {[set $tv] ne ""} { catch {killutimer [set $tv]} }
    }
    if {$state ne "idle"} { catch { say "Clue is being unloaded - the game is aborted." } }
    remove_binds
    namespace delete ::clue
    return "clue.tcl unloaded"
}

# ============================ rehash recovery ===============================
# Runs on every load. The game state above now survives a re-source, but the
# utimers this script had outstanding do NOT get cancelled by one -- they stay
# in eggdrop's timer table and fire into the freshly-sourced procs. Since the
# ids survive too (they are part of the preserved state), kill them here and
# re-arm whatever the current phase still needs, so a rehash costs at most a
# restarted countdown instead of a duplicated or vanished one.
proc ::clue::rehash_recover {} {
    variable state ; variable players ; variable pend_active ; variable pend_disp
    variable pend_cards ; variable showtimeout ; variable turntimeout
    variable signupwait ; variable cpuwait
    foreach tv {pend_timer turntimer signuptimer} {
        variable $tv
        if {[set $tv] ne ""} { catch {killutimer [set $tv]} ; set $tv "" }
    }
    # audit4: lastcmd_prune_timer runs independently of game phase, so it is
    # cancelled-and-rearmed unconditionally here rather than inside the
    # phase-dependent logic below.
    variable lastcmd_prune_timer
    if {$lastcmd_prune_timer ne ""} { catch {killutimer $lastcmd_prune_timer} }
    set lastcmd_prune_timer [utimer 3600 ::clue::lastcmd_sweep]
    prune_lastcmd
    if {$state eq "idle"} { return }
    if {$state eq "signup"} {
        variable signuptimer
        set signuptimer [arm $signupwait ::clue::signup_timeout]
        return
    }
    if {$state ne "playing"} { return }
    if {[llength $players] == 0} { reset ; return }
    if {$pend_active} {
        if {$pend_disp ne "" && [llength $pend_cards] > 0} {
            variable pend_timer
            set pend_timer [arm $showtimeout ::clue::show_timeout]
            pm $pend_disp "(The bot reloaded.) You still owe a card: [b "/msg [botn] !show <card>"] - one of: [join $pend_cards {, }]"
            return
        }
        # pend_active with nobody actually on the hook. disprove_next runs
        # start-to-finish without yielding, so this should be unreachable --
        # but if it ever happens the turn has no timer and no pending reply to
        # wake it, i.e. a permanent stall. Unwind it rather than return into a
        # dead game.
        set pend_active 0 ; set pend_disp "" ; set pend_cards {}
        end_turn
        return
    }
    set who [curnick]
    if {$who eq ""} { return }
    variable turntimer
    if {[is_cpu $who]} {
        set turntimer [arm $cpuwait ::clue::cpu_turn]
    } elseif {$turntimeout > 0} {
        set turntimer [arm $turntimeout ::clue::turn_timeout]
    }
    say "(The bot reloaded mid-game - the investigation continues. It is still [b $who]'s turn.)"
}
::clue::rehash_recover

putlog "clue.tcl loaded - Clue/Cluedo for Eggdrop. Triggers: !clue to start, !cluehelp \[topic\] for the rules."
