# Copyright (C) 2026 Eggdrop Scripts Project
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

# battleship.tcl - Battleship for Eggdrop (UnrealIRCd/Anope-friendly)
# ----------------------------------------------------------------------------
# Two-player Battleship. Each player secretly deploys a fleet on a 10x10 grid
# (columns A-J, rows 1-10) by /msg to the bot, then players take turns firing
# at coordinates in the channel. The bot reports hit/miss, announces sinkings,
# and declares the winner when one fleet is wiped out.
#
# Fleet (modern Hasbro rules): Carrier 5, Battleship 4, Destroyer 3,
#                              Submarine 3, Patrol Boat 2.
#
# SETUP (do this in a PRIVATE MESSAGE to the bot so the enemy can't see):
#   /msg bot place <ship> <coord> <H|V>   e.g.  /msg bot place carrier A1 H
#   /msg bot auto                          randomly deploy your whole fleet
#   /msg bot clear                         wipe your board and start over
#   /msg bot grid                          view your board + tracking grid
#   /msg bot ships                         list fleet + placement status
#   A player is "ready" automatically once all 5 ships are placed.
#
# PLAY (in the channel):
#   !battleship [nick]   start a game / challenge a specific nick ("!bs" also works)
#   !join                accept an open challenge
#   !fire <coord>        fire a shot (e.g. !fire B7). In Salvo mode, give
#                        one coord per ship you still have afloat.
#   !grid                (use /msg) view your boards
#   !status              show game state / whose turn
#   !concede             surrender
#   !battleship stop     abort (either player)
#   !battleship help [topic]   full help, or details on one topic
#                               ("!bshiphelp [topic]" also works)
#   !battleship active [#channel|default]     show whether Battleship is
#                                              switched on/off for a channel
#   !battleship enable [#channel|default]     (channel op / bot master
#   !battleship disable [#channel|default]     only) turn Battleship on/off
#                                              for a channel (or the global
#                                              default). A disabled channel
#                                              goes silent for every other
#                                              command here, as if the
#                                              script weren't loaded there,
#                                              except enable/disable/active
#                                              themselves.
#
# Coordinates: letter A-J = column, number 1-10 = row.  Ships extend right
# from the anchor when Horizontal, downward when Vertical.
#
# Salvo variant (Wikipedia / Milton Bradley "experienced players"): set
# salvo to 1 below. Each turn you fire as many shots as you have ships
# still afloat.
# ----------------------------------------------------------------------------

# Re-source / .rehash hygiene.
#
# .rehash re-sources this file into the SAME interpreter, and a game in
# progress now simply carries on through it: every piece of live state below
# is declared with a bare `variable` plus an existence guard (`variable NAME
# value` would ASSIGN on every source), the board arrays are only created if
# missing, and the pending CPU utimers -- which live in the eggdrop core and
# survive a re-source -- keep their tracked ids, so reset/stop can still
# cancel them. (This used to wipe the boards and force every scalar back to
# idle on each load, so any .rehash -- even one for an unrelated script --
# silently ended the game in progress with no word in the channel.)
# A .restart builds a fresh interpreter, so it starts with no game.

# saved data lives in <eggdrop>/data, see datadir.tcl
source [file join [file dirname [file normalize [info script]]] datadir.tcl]
namespace eval ::bs {
    # ---- config -------------------------------------------------------------
    # These are the knobs meant to be hand-edited in this file and picked up
    # with a .rehash: "variable NAME; set NAME value", applied on every load.
    variable size;   set size   10        ;# grid is size x size
    variable salvo;  set salvo  0         ;# 1 = Salvo variant (shots = your ships afloat)

    # ---- channel & CPU opponent --------------------------------------------
    # game_chan: a hard, compile-time single-channel lock -- the ONLY
    #            channel the bot will run Battleship in at all.
    #            Set this to your channel. "" (empty) = allow any channel.
    #            This still wins over the runtime per-channel on/off switch
    #            below (enabled_default/enabled_bychan): it can restrict
    #            further, never loosen. Existing installs that rely on this
    #            to confine Battleship to one channel see no change.
    variable game_chan; set game_chan "#yourchannel"
    variable cpu_nick;  set cpu_nick  "Admiral" ;# display name the CPU opponent plays under
    variable cpu_wait;  set cpu_wait  30        ;# seconds to wait for a human before the CPU joins

    # Runtime per-channel (or global-default) on/off switch for Battleship,
    # set with "!battleship enable/disable/active [#channel|default]" (see
    # cmd_channel_toggle/cmd_channel_active and ok_chan below) rather than
    # by editing this file. 1 = on, 0 = off. enabled_default is the
    # fallback used by any channel with no entry in enabled_bychan.
    # Guarded (not a bare "variable X value") so a live admin change
    # survives a rehash on its own; save_chanstate/load_chanstate below
    # additionally persist it to disk so it survives a full restart too.
    # (Games themselves are not persisted across a restart.)
    variable enabled_default
    if {![info exists enabled_default]} { set enabled_default 1 }
    variable enabled_bychan
    if {![array exists enabled_bychan]} { array set enabled_bychan {} }
    variable script_dir [file normalize [file dirname [info script]]]
    variable chanstatefile [file join [::datadir::dir battleship scripts/battleship.state*] battleship.state]

    # How the bot's multi-line help text is delivered -- "!bshiphelp [topic]"
    # and "!battleship help [topic]", the one public command here that can
    # dump several lines into the channel at once (the default topic alone
    # is 5 lines). Everything else already goes to the right place on its
    # own: board/tracking views are always PM'd (see the "pm" proc, used by
    # show_board/show_track/msg_ships), and !status/game announcements are
    # single lines that are the shared game state itself. This setting:
    #   chan    - PRIVMSG to the channel (default, original behavior)
    #   notice  - NOTICE to the requesting nick, off-channel
    #   msg     - PRIVMSG to the requesting nick, off-channel
    variable outmode; set outmode "notice"
    if {[lsearch -exact {chan notice msg} $outmode] < 0} { set outmode "chan" }

    # ships: {key name length}
    variable ships
    set ships {
        {C Carrier 5}
        {B Battleship 4}
        {D Destroyer 3}
        {S Submarine 3}
        {P {Patrol Boat} 2}
    }

    # ---- game state ---------------------------------------------------------
    # Guarded so a .rehash keeps the game in progress (see the top of file).
    #   state          idle | waiting | setup | playing
    #   target         for a directed challenge ("" = open)
    #   cpu_timer      utimer id for the "no challenger" countdown
    #   cpu_turn_timer utimer id for the CPU's "taking aim..." delay
    #   cpu_active     1 while the CPU is one of the players
    #   cpu_queue      CPU AI: queued adjacent target cells "r,c"
    #   last_activity  unixtime of the last move by either player (see stale)
    foreach {__v __d} {state idle chan "" p1 "" p2 "" target "" turn ""
                       cpu_timer "" cpu_turn_timer "" cpu_active 0 cpu_queue {}
                       last_activity 0} {
        variable $__v
        if {![info exists $__v]} { set $__v $__d }
    }
    unset -nocomplain __v __d

    # A game nobody has touched for this long is treated as abandoned: the
    # next !battleship clears it instead of refusing. Without this, two
    # players who simply stopped playing (still in the channel, so no part/
    # quit to catch) locked the channel out of Battleship until one of them
    # came back and typed !battleship stop.
    variable stale_secs; set stale_secs 900

    # boards (one game at a time, so plain arrays keyed by "nick,r,c" etc.)
    variable board    ;# board(nick,r,c) -> ship key  (absence = water)
    variable shot     ;# shot(nick,r,c)  -> "h" | "m" (absence = unfired)
    variable hits     ;# hits(nick,key)  -> # of cells of that ship hit
    variable placed   ;# placed(nick,key)-> 1 if deployed
    variable cells    ;# cells(nick,key) -> list of "r,c"
    variable ready    ;# ready(nick)     -> 1
    foreach __a {board shot hits placed cells ready} {
        if {![array exists $__a]} { array set $__a {} }
    }
    unset -nocomplain __a
}

# ============================ binds =========================================
# Every mask below is unbound immediately before it's (re)bound. Eggdrop
# happily stacks an exact duplicate type+mask+proc entry in its bind table
# rather than replacing it, and nothing here was tracking/undoing the
# previous registration the way the timers and boards above now are -- so
# each .rehash quietly added a SECOND copy of every one of these binds
# (third on the next rehash, and so on). A single "!fire B7" would then run
# pub_fire once per accumulated duplicate: multiple replies, multiple
# apply_fire calls, multiple resets armed off one "!battleship", the exact
# class of bug the rehash-hygiene block at the top of this file exists to
# prevent for timers and board data. catch{unbind ...} is a no-op on the
# very first load (nothing registered yet) and removes exactly the one
# prior copy on every rehash after that, since every mask/proc pair here is
# a fixed literal -- there's no per-install trigger config to track like
# baseball.tcl's bound_trigger dance.
foreach {btype bflags bmask bproc} {
    pub  - !battleship ::bs::pub_start
    pub  - !bs         ::bs::pub_start
    pub  - !join       ::bs::pub_join
    pub  - !fire       ::bs::pub_fire
    pub  - !status     ::bs::pub_status
    pub  - !concede    ::bs::pub_concede
    pub  - !grid       ::bs::pub_grid_redirect
    pub  - !bshiphelp  ::bs::pub_bshiphelp
    msg  - place       ::bs::msg_place
    msg  - !place      ::bs::msg_place
    msg  - auto        ::bs::msg_auto
    msg  - !auto       ::bs::msg_auto
    msg  - clear       ::bs::msg_clear
    msg  - !clear      ::bs::msg_clear
    msg  - grid        ::bs::msg_grid
    msg  - !grid       ::bs::msg_grid
    msg  - ships       ::bs::msg_ships
    msg  - !ships      ::bs::msg_ships
    msg  - fire        ::bs::msg_fire_redirect
    msg  - !fire       ::bs::msg_fire_redirect
} {
    catch { unbind $btype $bflags $bmask $bproc }
    bind $btype $bflags $bmask $bproc
}

# presence tracking. A game's identity is tied to a bare IRC nick, which is
# mutable and reusable. Without these, a player who renames or quits leaves a
# "player slot" bound to a freed nick: anyone who grabs it becomes that player
# (reads their board via '/msg grid', fires/concedes as them), and a silent
# departure wedges the game in a non-idle state forever, blocking new games.
# Same duplicate-bind hazard as above, same fix.
foreach {etype eflags emask eproc} {
    nick - * ::bs::evt_nick
    sign - * ::bs::evt_sign
    part - * ::bs::evt_part
    kick - * ::bs::evt_kick
} {
    catch { unbind $etype $eflags $emask $eproc }
    bind $etype $eflags $emask $eproc
}

# ============================ helpers =======================================
proc ::bs::say {msg} { variable chan; if {$chan ne ""} { putserv "PRIVMSG $chan :$msg" } }
# Private board output (12 lines per board, two boards after every shot) goes
# on the low-priority puthelp queue so it can't hold up the channel's own
# hit/miss announcements on the shared putserv queue.
proc ::bs::pm  {nick msg} { if {[is_cpu $nick]} return; puthelp "NOTICE $nick :$msg" }
# Strip control/formatting bytes from user-typed text echoed back.
proc ::bs::clean {s {maxlen 64}} {
    regsub -all {[\x00-\x1f\x7f]} $s "" s
    return [string range $s 0 [expr {$maxlen - 1}]]
}
# Record a move by a player (see stale_secs).
proc ::bs::touch {} { variable last_activity; set last_activity [clock seconds] }
proc ::bs::b   {t} { return "\002$t\002" }

# Routes one line of help output according to $outmode -- see the config
# comment above outmode's declaration. Falls back to the channel whenever no
# requesting nick is available, so this is always safe to call with nick "".
proc ::bs::reply {nick chan_ text} {
    variable outmode
    if {$nick eq ""} { puthelp "PRIVMSG $chan_ :$text"; return }
    switch -- $outmode {
        notice { puthelp "NOTICE $nick :$text" }
        msg    { puthelp "PRIVMSG $nick :$text" }
        default { puthelp "PRIVMSG $chan_ :$text" }
    }
}

# bot's own nick, resilient across Tcl/Eggdrop builds (never throws)
proc ::bs::mynick {} {
    if {![catch {botnick} n] && $n ne ""} { return $n }
    if {[info exists ::botnick] && $::botnick ne ""} { return $::botnick }
    return "the bot"
}
# safe read of ready(nick) even if it was never initialised
proc ::bs::is_ready {nick} { variable ready; return [expr {[info exists ready($nick)] && $ready($nick)}] }
# run a timer callback so an error logs cleanly instead of wedging the game
proc ::bs::guard {cmd} {
    if {[catch {uplevel #0 $cmd} err]} { putlog "battleship: error in $cmd: $err" }
}

# Per-nick-per-command throttle for the public commands that emit channel
# output on demand without changing any game state. !status and !grid answer
# ANY nick, in or out of a game, whether or not one is running, so before
# this a single user could drive unlimited bot traffic into the channel just
# by repeating one of them -- the bot floods itself off, or gets throttled by
# the ircd, on someone else's say-so. Game-changing commands don't need this:
# they are already gated on being a player and on whose turn it is.
namespace eval ::bs { variable last_pub ; array set last_pub {} }
proc ::bs::pub_throttle_ok {nick cmd {seconds 3}} {
    variable last_pub
    set key "$cmd,[string tolower $nick]"
    set now [clock seconds]
    # Opportunistic sweep so this array can't grow for the life of the
    # process on a busy channel with nick churn. Anything older than a
    # minute is far past the few-second window, so dropping it can never
    # let a throttled command through early.
    if {[array size last_pub] > 256} {
        foreach k [array names last_pub] {
            if {$now - $last_pub($k) > 60} { unset -nocomplain last_pub($k) }
        }
    }
    if {[info exists last_pub($key)] && $now - $last_pub($key) < $seconds} { return 0 }
    set last_pub($key) $now
    return 1
}

# only run in the assigned channel ("" = any), AND the channel must be
# switched on per the runtime enable/disable scope (see channel_enabled).
proc ::bs::ok_chan {c} {
    variable game_chan
    if {$game_chan ne "" && ![string equal -nocase $c $game_chan]} { return 0 }
    return [channel_enabled $c]
}

# Resolves whether Battleship is switched on for a given channel: that
# channel's own on/off override if one has been set, otherwise the global
# default. There's no query/PM entry point into this ("!battleship" is a
# pub-only bind), so this is only ever called with a real channel name.
proc ::bs::channel_enabled {chan_} {
    variable enabled_default
    variable enabled_bychan
    if {$chan_ eq ""} { return 1 }
    set key [string tolower $chan_]
    if {[info exists enabled_bychan($key)]} { return $enabled_bychan($key) }
    return $enabled_default
}

# true if hand is a bot master (global 'n') or a channel op ('o') on chan_
# -- used to gate the channel enable/disable switch, same convention as
# baseball.tcl's isadmin.
proc ::bs::isadmin {hand chan_} {
    if {[matchattr $hand n]} { return 1 }
    if {$chan_ ne "" && [matchattr $hand o|o $chan_]} { return 1 }
    return 0
}

# "!battleship enable"/"!battleship disable" [#channel|default] -- gated by
# isadmin (channel op or bot master). With no target, applies to the
# channel it was typed in; "default"/"*" is the global fallback; a named
# #channel sets that channel specifically (still subject to game_chan's
# hard lock above, if one is set -- naming a channel game_chan excludes is
# harmless, it just never takes effect).
proc ::bs::cmd_channel_toggle {chan_ hand on target} {
    variable enabled_default
    variable enabled_bychan
    if {![isadmin $hand $chan_]} {
        putserv "PRIVMSG $chan_ :Only a channel op or bot master can turn Battleship on/off for a channel."
        return
    }
    set onoff [expr {$on ? "on" : "off"}]
    set target [clean $target]
    if {$target eq ""} { set target $chan_ }
    if {[string equal -nocase $target "default"] || $target eq "*"} {
        set enabled_default $on
        putlog "battleship.tcl: default active state changed to \"$onoff\""
        putserv "PRIVMSG $chan_ :Battleship default active state set to \"$onoff\" (used by any channel without its own override)."
    } else {
        set enabled_bychan([string tolower $target]) $on
        putlog "battleship.tcl: active state for $target changed to \"$onoff\""
        putserv "PRIVMSG $chan_ :Battleship active state for $target set to \"$onoff\"."
    }
    save_chanstate
}

# "!battleship active [#channel|default]" -- read-only status check, same
# target rules as cmd_channel_toggle above.
proc ::bs::cmd_channel_active {chan_ target {nick ""}} {
    variable enabled_default
    variable enabled_bychan
    # Anyone can ask, and the target is echoed back: throttle and clean it.
    if {$nick ne "" && ![pub_throttle_ok $nick active]} { return }
    set target [clean $target]
    if {$target eq ""} { set target $chan_ }
    if {[string equal -nocase $target "default"] || $target eq "*"} {
        putserv "PRIVMSG $chan_ :Battleship default active state is currently: [expr {$enabled_default ? {on} : {off}}] (channels with no override of their own follow this)"
    } else {
        set key [string tolower $target]
        if {[info exists enabled_bychan($key)]} {
            putserv "PRIVMSG $chan_ :Battleship active state for $target is currently: [expr {$enabled_bychan($key) ? {on} : {off}}] (channel-specific override; default is [expr {$enabled_default ? {on} : {off}}])"
        } else {
            putserv "PRIVMSG $chan_ :Battleship active state for $target is currently: [expr {$enabled_default ? {on} : {off}}] (no channel-specific override set, using the default)"
        }
    }
}

# Persistence for the above -- this file otherwise keeps no state across a
# restart by design (see the rehash-hygiene comment at the top), but the
# per-channel on/off switch is admin configuration, not game state, so it's
# written to its own small file rather than piggybacking on anything
# game-related. Atomic temp-file-then-rename, created 0600 from the very
# first byte (matches baseball.tcl's save_data reasoning) even though this
# file is only ever manually parsed line-by-line below, never sourced/
# evaluated as Tcl -- there's no code-execution risk from a tampered copy
# either way, but the permissions and atomicity are still worth having for
# the same crash-safety reasons.
proc ::bs::save_chanstate {} {
    variable chanstatefile
    variable enabled_default
    variable enabled_bychan
    set tmp ""
    if {[catch { set fh [::datadir::temp $chanstatefile tmp] } err]} {
        putlog "battleship.tcl: could not write channel-state file: $err"
        return 0
    }
    if {[catch {
        puts $fh "# battleship.tcl per-channel active-state -- auto-generated, do not hand-edit"
        puts $fh "default [expr {$enabled_default ? {on} : {off}}]"
        foreach chname [array names enabled_bychan] {
            puts $fh "channel $chname [expr {$enabled_bychan($chname) ? {on} : {off}}]"
        }
        close $fh
        ::datadir::commit $tmp $chanstatefile
        catch { file attributes $chanstatefile -permissions 0600 }
    } err]} {
        putlog "battleship.tcl: ERROR saving channel-state: $err"
        catch { close $fh }
        catch { file delete -- $tmp }
        return 0
    }
    return 1
}

proc ::bs::load_chanstate {} {
    variable chanstatefile
    variable enabled_default
    variable enabled_bychan
    if {![file exists $chanstatefile]} { return }
    if {[catch {::datadir::reader $chanstatefile} fh]} {
        putlog "battleship.tcl: could not open channel-state file: $fh"
        return
    }
    if {[catch {read $fh} data]} {
        putlog "battleship.tcl: could not read channel-state file: $data"
        catch { close $fh }
        return
    }
    catch { close $fh }
    array unset enabled_bychan
    foreach line [split $data "\n"] {
        set words [regexp -all -inline {\S+} $line]
        if {![llength $words]} { continue }
        set kw [string tolower [lindex $words 0]]
        if {$kw eq "default" && [llength $words] >= 2} {
            set val [string tolower [lindex $words 1]]
            if {$val in {on off}} { set enabled_default [expr {$val eq "on"}] }
        } elseif {$kw eq "channel" && [llength $words] >= 3} {
            set chname [lindex $words 1]
            set val    [string tolower [lindex $words 2]]
            if {$val in {on off}} {
                set enabled_bychan([string tolower $chname]) [expr {$val eq "on"}]
            }
        }
    }
}
# is this nick the CPU opponent currently in the game? (IRC nicks are case-insensitive)
proc ::bs::is_cpu {nick} { variable cpu_active; variable cpu_nick; return [expr {$cpu_active && [string equal -nocase $nick $cpu_nick]}] }
# cpu_nick is reserved: a human using it could impersonate/control the CPU side
proc ::bs::reserved {nick} { variable cpu_nick; return [string equal -nocase $nick $cpu_nick] }
# escape glob metacharacters so nicks containing [ ] \ * ? are safe in array names patterns
proc ::bs::globesc {s} { return [string map {\\ \\\\ * \\* ? \\? [ \\[ ] \\]} $s] }

proc ::bs::opp {nick} { variable p1; variable p2; return [if {$nick eq $p1} {set p2} {set p1}] }
proc ::bs::isplayer {nick} { variable p1; variable p2; return [expr {$nick eq $p1 || $nick eq $p2}] }

proc ::bs::ship_field {key idx} {
    variable ships
    foreach s $ships { if {[lindex $s 0] eq $key} { return [lindex $s $idx] } }
    return ""
}
proc ::bs::ship_name {key} { return [ship_field $key 1] }
proc ::bs::ship_len  {key} { return [ship_field $key 2] }
proc ::bs::ship_keys {} { variable ships; set k {}; foreach s $ships { lappend k [lindex $s 0] }; return $k }

proc ::bs::matchship {tok} {
    variable ships
    set tok [string trim $tok]
    if {$tok eq ""} { return "" }
    if {[string length $tok] == 1} {
        set u [string toupper $tok]
        if {[lsearch -exact [ship_keys] $u] >= 0} { return $u }
    }
    set lc [string tolower $tok]
    set hits {}
    foreach s $ships {
        set nm [string tolower [lindex $s 1]]
        if {[string match "$lc*" $nm]} { lappend hits [lindex $s 0] }
    }
    if {[llength $hits] == 1} { return [lindex $hits 0] }
    return ""
}

# "A1".."J10" -> {row col} (both 1..size) or "" on error
proc ::bs::parse_coord {txt} {
    variable size
    set txt [string trim $txt]
    if {![regexp -nocase {^([a-z])([0-9]+)$} $txt -> col row]} { return "" }
    set c [expr {[scan [string toupper $col] %c] - 64}]
    # The regexp above already guarantees $row is nothing but ASCII digits,
    # so the only hazards left are a leading zero and an absurd length.
    #
    # Parse with scan %d, which is unconditionally DECIMAL and never throws.
    # The old "expr {$row + 0}" fed the string to Tcl's numeric parser, where
    # a leading zero means OCTAL -- so "A08" and "A09" (a perfectly natural
    # way to type row 8 or 9) are invalid octal and raised an uncaught error
    # inside the bind, which Eggdrop logs and the player never sees: the shot
    # simply vanished with no reply. Rows 01-07 parsed as octal and happened
    # to come out right, which is what kept this hidden.
    #
    # The old "string is integer -strict" guard had to go with it: on builds
    # where that call rejects a leading zero, it returned "" before expr was
    # ever reached, so the two behaviours differed by Tcl version. scan makes
    # the result the same everywhere.
    if {[string length $row] > 3} { return "" }   ;# no bignum work on junk input
    if {[scan $row %d rownum] != 1} { return "" }
    set row $rownum             ;# normalize "01" -> 1 so cell keys can't be aliased
    if {$c < 1 || $c > $size || $row < 1 || $row > $size} { return "" }
    return [list $row $c]
}
proc ::bs::coord_name {r c} { return "[format %c [expr {$c + 64}]]$r" }

proc ::bs::reset {} {
    variable state; variable chan; variable p1; variable p2; variable target; variable turn
    variable board; variable shot; variable hits; variable placed; variable cells; variable ready
    variable cpu_timer; variable cpu_turn_timer; variable cpu_active; variable cpu_queue
    if {$cpu_timer ne ""} { catch {killutimer $cpu_timer} }
    if {$cpu_turn_timer ne ""} { catch {killutimer $cpu_turn_timer} }
    set cpu_timer ""; set cpu_turn_timer ""; set cpu_active 0; set cpu_queue {}
    set state "idle"; set chan ""; set p1 ""; set p2 ""; set target ""; set turn ""
    array unset board *; array unset shot *; array unset hits *
    array unset placed *; array unset cells *; array unset ready *
}

proc ::bs::clear_board {nick} {
    variable board; variable shot; variable hits; variable placed; variable cells; variable ready
    set g [globesc $nick]
    foreach k [array names board "$g,*"]  { unset board($k) }
    foreach k [array names shot  "$g,*"]  { unset shot($k) }
    foreach k [array names hits  "$g,*"]  { unset hits($k) }
    foreach k [array names placed "$g,*"] { unset placed($k) }
    foreach k [array names cells "$g,*"]  { unset cells($k) }
    set ready($nick) 0
}

# ============================ presence / identity ===========================
# Move every array entry keyed "old,*" to "new,*". globesc keeps a nick with
# glob metacharacters ([ ] \ * ?) from being treated as a pattern.
proc ::bs::rekey_prefix {arrname old new} {
    upvar #0 ::bs::$arrname a
    set g [globesc $old]
    set plen [expr {[string length $old] + 1}]   ;# strip leading "old,"
    foreach k [array names a "$g,*"] {
        set a($new,[string range $k $plen end]) $a($k)
        unset a($k)
    }
}

# Rename an active player in place so the game survives a nick change AND the
# old nick stops being a valid identity for that player.
proc ::bs::rename_player {old new} {
    variable p1; variable p2; variable turn; variable target; variable ready
    if {$old eq $new} { return }
    foreach arr {board shot hits placed cells} { rekey_prefix $arr $old $new }
    if {[info exists ready($old)]} { set ready($new) $ready($old); unset ready($old) }
    if {$p1 eq $old}   { set p1 $new }
    if {$p2 eq $old}   { set p2 $new }
    if {$turn eq $old} { set turn $new }
    if {[string equal -nocase $target $old]} { set target $new }
}

# A player left (quit/part): forfeit if a battle is underway, else abort.
proc ::bs::player_gone {nick why} {
    variable state
    if {$state eq "idle"} { return }
    if {[is_cpu $nick] || ![isplayer $nick]} { return }
    set foe [opp $nick]
    if {$state eq "playing" && $foe ne "" && ![is_cpu $foe]} {
        say "[b $nick] abandoned the battle ($why) - [b $foe] wins by forfeit!"
    } else {
        say "[b $nick] left ($why) - Battleship game aborted."
    }
    reset
}

proc ::bs::evt_nick {nick uhost hand chan_ newnick} {
    variable state
    if {$state eq "idle"} { return }
    if {[is_cpu $nick] || ![isplayer $nick]} { return }
    # renaming onto the CPU's reserved handle would confer is_cpu powers - refuse
    if {[reserved $newnick]} { player_gone $nick "assumed a reserved nick"; return }
    rename_player $nick $newnick
    say "[b $nick] is now known as [b $newnick] - the battle continues."
}
# Eggdrop suppresses 'sign' for netsplit users until wait-split expires, so a
# transient split won't forfeit; a real quit (or an unrecovered split) will.
proc ::bs::evt_sign {nick uhost hand chan_ args} { player_gone $nick "signoff" }
proc ::bs::evt_part {nick uhost hand chan_ args} {
    variable chan
    if {$chan ne "" && ![string equal -nocase $chan_ $chan]} { return }
    player_gone $nick "left the channel"
}
# A kick is a departure too; it used to be missed entirely, leaving the
# kicked player's slot live (and the game stuck) until they came back.
proc ::bs::evt_kick {nick uhost hand chan_ target reason} {
    variable chan
    if {$chan ne "" && ![string equal -nocase $chan_ $chan]} { return }
    player_gone $target "kicked"
}

# ============================ start / join ==================================
proc ::bs::pub_start {nick uhost hand chan_ text} {
    variable state; variable chan; variable p1; variable target
    variable cpu_timer; variable cpu_wait
    set arg [string trim $text]

    # --- Channel enable/disable/active-status. Dispatched BEFORE the
    #     ok_chan gate below on purpose: if a channel gets switched off,
    #     every other Battleship command goes silent there (ok_chan folds
    #     channel_enabled into every other entry point below), but these
    #     three always still work, so an admin can never lock themselves
    #     out of switching a channel back on. Gated by isadmin (channel op
    #     or bot master), not the bot owner specifically, since this only
    #     ever affects one channel's local game availability. ---
    set argwords [regexp -all -inline {\S+} $arg]
    set subcmd [string tolower [lindex $argwords 0]]
    if {$subcmd eq "enable" || $subcmd eq "disable"} {
        cmd_channel_toggle $chan_ $hand [expr {$subcmd eq "enable"}] [lindex $argwords 1]
        return
    }
    if {$subcmd eq "active"} {
        cmd_channel_active $chan_ [lindex $argwords 1] $nick
        return
    }

    if {![ok_chan $chan_]} { return }
    if {[string equal -nocase $arg "stop"]} {
        if {$state eq "idle"} { putserv "PRIVMSG $chan_ :No Battleship game running." ; return }
        # Channel ops / bot masters can stop it too: otherwise a game whose
        # players went quiet could only be cleared by one of those players.
        if {![isplayer $nick] && ![isadmin $hand $chan_]} { putserv "PRIVMSG $chan_ :Only a player (or a channel op) can stop the game." ; return }
        putserv "PRIVMSG $chan_ :[b "Battleship"] game aborted by $nick."
        reset; return
    }
    if {[string equal -nocase $arg "status"]} { pub_status $nick $uhost $hand $chan_ "" ; return }
    # "!battleship help" / "!battleship help <topic>" -- same content as the
    # standalone "!bshiphelp [topic]" trigger, just reachable without knowing
    # that trigger exists. Checked before the nick-format validation below,
    # since "help" and "help <topic>" would otherwise fail that regex (it
    # rejects spaces) and print a confusing "doesn't look like a nick" error.
    if {[string equal -nocase $arg "help"] || [string match -nocase "help *" $arg]} {
        set htopic ""
        if {[string length $arg] > 4} { set htopic [string trim [string range $arg 4 end]] }
        pub_bshiphelp $nick $uhost $hand $chan_ $htopic
        return
    }
    if {[reserved $nick]} { putserv "PRIVMSG $chan_ :$nick: that nick is reserved for the CPU opponent." ; return }
    if {$arg ne "" && ![regexp {^[A-Za-z\[\]\\`_^{|}][A-Za-z0-9\[\]\\`_^{|}-]{0,31}$} $arg]} {
        putserv "PRIVMSG $chan_ :That doesn't look like a nick. Usage: !battleship \[nick\]"
        return
    }
    variable last_activity; variable stale_secs
    if {$state ne "idle" && $state ne "waiting" && [clock seconds] - $last_activity >= $stale_secs} {
        putserv "PRIVMSG $chan_ :The previous Battleship game ($p1 vs $::bs::p2) sat untouched for over [expr {$stale_secs / 60}] minutes and has been cleared."
        reset
    }
    if {$state ne "idle"} {
        putserv "PRIVMSG $chan_ :A Battleship game is already in progress here. !join, !status, or !battleship stop."
        return
    }
    reset
    touch
    set state "waiting"; set chan $chan_; set p1 $nick
    set target ""
    if {$arg ne ""} { set target $arg }
    if {$target ne ""} {
        putserv "PRIVMSG $chan_ :[b "BATTLESHIP"] - [b $nick] challenges [b $target] to naval combat! $target, type [b "!join"] to accept."
    } else {
        putserv "PRIVMSG $chan_ :[b "BATTLESHIP"] - [b $nick] is looking for an opponent! Type [b "!join"] to accept the challenge."
    }
    putserv "PRIVMSG $chan_ :If nobody joins in $cpu_wait seconds, [b $::bs::cpu_nick] (CPU) will take up the challenge."
    if {$cpu_timer ne ""} { catch {killutimer $cpu_timer} }
    set cpu_timer [utimer $cpu_wait [list ::bs::guard ::bs::cpu_join]]
}

proc ::bs::pub_join {nick uhost hand chan_ text} {
    variable state; variable chan; variable p1; variable p2; variable target; variable ready
    if {$state ne "waiting" || ![string equal -nocase $chan_ $chan]} { return }
    # A channel switched off mid-game (admin ran "!battleship disable" here
    # after the game already started) goes silent for this too, matching
    # ok_chan's gating of the commands that can't yet rely on $chan being
    # set -- see the comment in pub_start.
    if {![channel_enabled $chan_]} { return }
    if {[reserved $nick]} { putserv "PRIVMSG $chan_ :$nick: that nick is reserved for the CPU opponent." ; return }
    if {$nick eq $p1} { putserv "PRIVMSG $chan_ :$nick, you started this one - waiting for a challenger." ; return }
    if {$target ne "" && ![string equal -nocase $nick $target]} {
        putserv "PRIVMSG $chan_ :This challenge is aimed at $target, sorry $nick."
        return
    }
    variable cpu_timer
    if {$cpu_timer ne ""} { catch {killutimer $cpu_timer}; set cpu_timer "" }
    set p2 $nick
    set state "setup"
    touch
    clear_board $p1; clear_board $p2
    putserv "PRIVMSG $chan_ :[b $p1] vs [b $p2] - battle stations! Deploy your fleets by [b "/msg [mynick] auto"] (random) or [b "/msg [mynick] place <ship> <coord> <H|V>"]. Do it in PM so your enemy can't peek."
    pm $p1 "Deploy your fleet: '/msg [mynick] auto' for random, or place each ship, e.g. 'place carrier A1 H'. Fleet: Carrier(5) Battleship(4) Destroyer(3) Submarine(3) Patrol(2)."
    pm $p2 "Deploy your fleet: '/msg [mynick] auto' for random, or place each ship, e.g. 'place carrier A1 H'. Fleet: Carrier(5) Battleship(4) Destroyer(3) Submarine(3) Patrol(2)."
}

# CPU steps in when no human joined in time
proc ::bs::cpu_join {} {
    variable state; variable chan; variable p1; variable p2
    variable cpu_nick; variable cpu_timer; variable cpu_active
    set cpu_timer ""
    if {$state ne "waiting"} { return }
    set p2 $cpu_nick
    set cpu_active 1
    set state "setup"
    clear_board $p1; clear_board $p2
    say "No challenger answered the call - [b $cpu_nick] (CPU) sails out to face [b $p1]!"
    pm $p1 "Deploy your fleet: '/msg [mynick] auto' for random, or place each ship, e.g. 'place carrier A1 H'. Fleet: Carrier(5) Battleship(4) Destroyer(3) Submarine(3) Patrol(2)."
    if {[auto_place $p2]} {
        check_ready $p2
    } else {
        say "CPU failed to deploy its fleet - aborting."
        reset
    }
}

# ============================ placement (PM only) ===========================
proc ::bs::in_setup {nick} {
    variable state
    # The refusals answer ANY nick that PMs the bot, so they are throttled.
    if {$state ne "setup"} { if {[pub_throttle_ok $nick nosetup 10]} { pm $nick "Nothing to set up right now." }; return 0 }
    if {![isplayer $nick] || [is_cpu $nick]} { if {[pub_throttle_ok $nick nosetup 10]} { pm $nick "You're not in this game." }; return 0 }
    return 1
}

proc ::bs::msg_place {nick uhost hand text} {
    variable board; variable placed; variable cells; variable hits; variable size
    if {![in_setup $nick]} { return }
    if {[is_ready $nick]} { pm $nick "Your fleet is already deployed. 'clear' to redo it." ; return }
    # \S+ tokens: [split] turned a doubled space into an empty token, so
    # "place carrier  A1 H" was rejected as a usage error.
    set toks [regexp -all -inline {\S+} $text]
    # allow two-word ship name ("patrol boat") by trying 2-token then 1-token
    set key ""; set rest {}
    if {[llength $toks] >= 4} {
        set try [matchship "[lindex $toks 0] [lindex $toks 1]"]
        if {$try ne ""} { set key $try; set rest [lrange $toks 2 end] }
    }
    if {$key eq "" && [llength $toks] >= 3} {
        set key [matchship [lindex $toks 0]]
        set rest [lrange $toks 1 end]
    }
    if {$key eq "" || [llength $rest] < 2} {
        pm $nick "Usage: place <ship> <coord> <H|V>   e.g. place battleship C4 V"
        return
    }
    set co [parse_coord [lindex $rest 0]]
    if {$co eq ""} { pm $nick "Bad coordinate. Use A1 .. [format %c [expr {$size+64}]]$size." ; return }
    set dir [string toupper [string index [lindex $rest 1] 0]]
    if {$dir ne "H" && $dir ne "V"} { pm $nick "Direction must be H (horizontal) or V (vertical)." ; return }
    set r [lindex $co 0]; set c [lindex $co 1]
    set len [ship_len $key]
    # build candidate cells
    set cand {}
    for {set i 0} {$i < $len} {incr i} {
        if {$dir eq "H"} { set rr $r; set cc [expr {$c + $i}] } else { set rr [expr {$r + $i}]; set cc $c }
        if {$rr < 1 || $rr > $size || $cc < 1 || $cc > $size} {
            pm $nick "[ship_name $key] (length $len) won't fit there - it runs off the grid."
            return
        }
        lappend cand "$rr,$cc"
    }
    # overlap check (ignore this ship's own current cells)
    foreach cell $cand {
        if {[info exists board($nick,$cell)] && $board($nick,$cell) ne $key} {
            pm $nick "That overlaps your [ship_name $board($nick,$cell)]. Pick another spot."
            return
        }
    }
    # commit: clear old cells of this ship, then set
    if {[info exists cells($nick,$key)]} {
        foreach cell $cells($nick,$key) { catch {unset board($nick,$cell)} }
    }
    foreach cell $cand { set board($nick,$cell) $key }
    set cells($nick,$key) $cand
    set placed($nick,$key) 1
    set hits($nick,$key) 0
    pm $nick "[ship_name $key] deployed: [join [coord_list $cand] {, }]."
    touch
    # The 12-line board view is throttled; the one-line confirmation above
    # always goes out.
    if {[pub_throttle_ok $nick board 5]} { show_board $nick }
    check_ready $nick
}

proc ::bs::coord_list {clist} {
    set out {}
    foreach cell $clist { lassign [split $cell ,] r c; lappend out [coord_name $r $c] }
    return $out
}

proc ::bs::msg_auto {nick uhost hand text} {
    if {![in_setup $nick]} { return }
    if {[is_ready $nick]} { pm $nick "Fleet already deployed. 'clear' first to randomize again." ; return }
    if {[auto_place $nick]} {
        pm $nick "Fleet randomly deployed!"
        touch
        show_board $nick
        check_ready $nick
    } else {
        pm $nick "Couldn't auto-place (try again)."
    }
}

proc ::bs::auto_place {nick} {
    variable board; variable cells; variable placed; variable hits; variable size
    clear_board $nick
    foreach key [ship_keys] {
        set len [ship_len $key]
        set ok 0
        for {set try 0} {$try < 2000 && !$ok} {incr try} {
            set dir [expr {int(rand()*2) ? "H" : "V"}]
            if {$dir eq "H"} {
                set r [expr {int(rand()*$size)+1}]
                set c [expr {int(rand()*($size-$len+1))+1}]
            } else {
                set r [expr {int(rand()*($size-$len+1))+1}]
                set c [expr {int(rand()*$size)+1}]
            }
            set cand {}
            set clash 0
            for {set i 0} {$i < $len} {incr i} {
                if {$dir eq "H"} { set rr $r; set cc [expr {$c+$i}] } else { set rr [expr {$r+$i}]; set cc $c }
                if {[info exists board($nick,$rr,$cc)]} { set clash 1; break }
                lappend cand "$rr,$cc"
            }
            if {$clash} { continue }
            foreach cell $cand { set board($nick,$cell) $key }
            set cells($nick,$key) $cand
            set placed($nick,$key) 1
            set hits($nick,$key) 0
            set ok 1
        }
        if {!$ok} { return 0 }
    }
    return 1
}

proc ::bs::msg_clear {nick uhost hand text} {
    if {![in_setup $nick]} { return }
    clear_board $nick
    pm $nick "Board cleared. Deploy again with 'auto' or 'place ...'."
}

proc ::bs::check_ready {nick} {
    variable placed; variable ready; variable state; variable p1; variable p2
    foreach key [ship_keys] {
        if {![info exists placed($nick,$key)] || !$placed($nick,$key)} { return }
    }
    if {[is_ready $nick]} { return }
    set ready($nick) 1
    say "[b $nick] has deployed their fleet."
    if {[is_ready $p1] && [is_ready $p2]} { begin_firing }
}

# ============================ firing ========================================
proc ::bs::afloat {nick} {
    variable hits
    set n 0
    foreach key [ship_keys] {
        set h [expr {[info exists hits($nick,$key)] ? $hits($nick,$key) : 0}]
        if {$h < [ship_len $key]} { incr n }
    }
    return $n
}
proc ::bs::all_sunk {nick} { return [expr {[afloat $nick] == 0}] }

proc ::bs::begin_firing {} {
    variable state; variable turn; variable p1; variable p2; variable salvo
    set state "playing"; set turn $p1
    say "All ships deployed! Battle begins. [b $p1] fires first. Use [b "!fire <coord>"] (e.g. !fire B7)[expr {$salvo ? { - SALVO mode: one shot per ship you have afloat} : {}}]."
    show_board $p1; show_track $p1
    show_board $p2; show_track $p2
}

proc ::bs::switch_turn {} {
    variable turn; variable salvo
    set turn [opp $turn]
    if {[is_cpu $turn]} {
        variable cpu_turn_timer
        say "[b $turn] is taking aim..."
        # Tracked, like cpu_timer, so reset/rehash can actually cancel it
        # rather than leaving a callback pointed at a game that no longer
        # exists. cpu_take_turn re-checks state on entry too, but that guard
        # only works because nothing else has reached "playing" in the
        # meantime -- an id we can kill does not rely on that being true.
        if {$cpu_turn_timer ne ""} { catch {killutimer $cpu_turn_timer} }
        set cpu_turn_timer [utimer 2 [list ::bs::guard ::bs::cpu_take_turn]]
    } else {
        say "[b $turn], your turn. [b "!fire <coord>"][expr {$salvo ? " ([afloat $turn] shots)" : ""}]"
    }
}

proc ::bs::pub_fire {nick uhost hand chan_ text} {
    variable state; variable chan; variable turn; variable salvo
    variable shot; variable size
    if {$state ne "playing" || ![string equal -nocase $chan_ $chan]} { return }
    if {![channel_enabled $chan_]} { return }
    if {![isplayer $nick] || [is_cpu $nick]} { return }
    if {$nick ne $turn} { putserv "PRIVMSG $chan_ :Hold fire $nick - it's [b $turn]'s turn." ; return }
    set foe [opp $nick]
    set need [expr {$salvo ? [afloat $nick] : 1}]
    set toks [regexp -all -inline {\S+} $text]
    set toks [lsearch -all -inline -not $toks ""]
    if {[llength $toks] != $need} {
        putserv "PRIVMSG $chan_ :You must fire exactly $need shot[expr {$need==1?{}:{s}}] this turn. e.g. !fire [expr {$need==1?{B7}:{B7 C3 ...}}]"
        return
    }
    # validate all coords first (atomic)
    set coords {}
    foreach t $toks {
        set co [parse_coord $t]
        if {$co eq ""} { putserv "PRIVMSG $chan_ :'[clean $t 8]' isn't a valid coordinate (A1 .. [format %c [expr {$size+64}]]$size)." ; return }
        lassign $co r c
        if {[info exists shot($foe,$r,$c)]} { putserv "PRIVMSG $chan_ :You already fired at [coord_name $r $c]. Pick fresh targets." ; return }
        if {[lsearch -exact $coords "$r,$c"] >= 0} { putserv "PRIVMSG $chan_ :Duplicate target [coord_name $r $c] in your salvo." ; return }
        lappend coords "$r,$c"
    }
    touch
    apply_fire $nick $coords
}

# resolve a list of validated "r,c" shots fired by $nick at their opponent
proc ::bs::apply_fire {nick coords} {
    variable board; variable shot; variable hits; variable salvo
    set foe [opp $nick]
    set need [llength $coords]
    set results {}
    set sunk {}
    foreach cell $coords {
        lassign [split $cell ,] r c
        if {[info exists board($foe,$cell)]} {
            set key $board($foe,$cell)
            set shot($foe,$cell) "h"
            incr hits($foe,$key)
            lappend results "[coord_name $r $c] HIT"
            if {$hits($foe,$key) >= [ship_len $key]} { lappend sunk $key }
        } else {
            set shot($foe,$cell) "m"
            lappend results "[coord_name $r $c] miss"
        }
    }
    if {$salvo && $need > 1} {
        set h 0; foreach res $results { if {[string match "*HIT" $res]} { incr h } }
        say "[b $nick] fires a salvo: [b "$h hit[expr {$h==1?{}:{s}}]"], [expr {$need-$h}] miss. ([join $results {; }])"
    } else {
        say "[b $nick] fires - [b [lindex $results 0]]!"
    }
    foreach key $sunk {
        say ">> [b $nick] has SUNK [b $foe]'s [b [ship_name $key]]! <<"
    }
    # update private views
    show_track $nick
    show_board $foe
    # let the CPU learn from its own shots
    if {[is_cpu $nick]} { cpu_learn $foe $coords $sunk }
    if {[all_sunk $foe]} {
        say "[b "DIRECT HIT!"] [b $foe]'s entire fleet is destroyed. [b $nick] wins the battle!"
        reset
        return
    }
    switch_turn
}

# ---- CPU opponent AI -------------------------------------------------------
# Pick one target: drains the adjacency queue (hunt-after-hit), else fires a
# parity-spread random shot. $exclude = cells already chosen this same turn.
proc ::bs::cpu_pick {exclude} {
    variable cpu_queue; variable shot; variable size; variable turn
    set foe [opp $turn]
    # target mode: take first viable queued cell, prune already-fired ones
    set newq {}
    set chosen ""
    foreach cell $cpu_queue {
        if {[info exists shot($foe,$cell)]} { continue }
        if {$chosen eq "" && [lsearch -exact $exclude $cell] < 0} {
            set chosen $cell
        } else {
            lappend newq $cell
        }
    }
    set cpu_queue $newq
    if {$chosen ne ""} { return $chosen }
    # hunt mode: random unfired cell, checkerboard parity preferred
    set evens {}; set odds {}
    for {set r 1} {$r <= $size} {incr r} {
        for {set c 1} {$c <= $size} {incr c} {
            set cell "$r,$c"
            if {[info exists shot($foe,$cell)]} { continue }
            if {[lsearch -exact $exclude $cell] >= 0} { continue }
            if {(($r+$c)%2)==0} { lappend evens $cell } else { lappend odds $cell }
        }
    }
    set pool [expr {[llength $evens] ? $evens : $odds}]
    if {[llength $pool]==0} { return "" }
    return [lindex $pool [expr {int(rand()*[llength $pool])}]]
}

# after the CPU fires, queue neighbors of fresh hits; clear queue on a sink
proc ::bs::cpu_learn {foe coords sunk} {
    variable cpu_queue; variable shot; variable size
    if {[llength $sunk] > 0} { set cpu_queue {} ; return }
    foreach cell $coords {
        if {![info exists shot($foe,$cell)] || $shot($foe,$cell) ne "h"} { continue }
        lassign [split $cell ,] r c
        foreach {dr dc} {-1 0 1 0 0 -1 0 1} {
            set rr [expr {$r+$dr}]; set cc [expr {$c+$dc}]
            if {$rr<1 || $rr>$size || $cc<1 || $cc>$size} { continue }
            set ncell "$rr,$cc"
            if {[info exists shot($foe,$ncell)]} { continue }
            if {[lsearch -exact $cpu_queue $ncell] >= 0} { continue }
            lappend cpu_queue $ncell
        }
    }
}

proc ::bs::cpu_take_turn {} {
    variable state; variable turn; variable salvo
    variable cpu_turn_timer
    set cpu_turn_timer ""   ;# this timer has fired; its id is spent
    if {$state ne "playing"} { return }
    if {![is_cpu $turn]} { return }
    set need [expr {$salvo ? [afloat $turn] : 1}]
    set picks {}
    for {set i 0} {$i < $need} {incr i} {
        set cell [cpu_pick $picks]
        if {$cell eq ""} { break }
        lappend picks $cell
    }
    if {[llength $picks] == 0} { return }
    apply_fire $turn $picks
}

# ============================ board rendering ===============================
proc ::bs::col_header {} {
    variable size
    set h "   "
    for {set c 1} {$c <= $size} {incr c} { append h "[format %c [expr {$c+64}]] " }
    return $h
}

# your own board: ships, your hits taken, misses against you
proc ::bs::show_board {nick} {
    variable board; variable shot; variable size
    pm $nick "Your fleet (X=hit  o=miss):"
    pm $nick [col_header]
    for {set r 1} {$r <= $size} {incr r} {
        set line [format "%2d " $r]
        for {set c 1} {$c <= $size} {incr c} {
            set cell "$r,$c"
            if {[info exists shot($nick,$cell)] && $shot($nick,$cell) eq "h"} {
                append line "X "
            } elseif {[info exists shot($nick,$cell)] && $shot($nick,$cell) eq "m"} {
                append line "o "
            } elseif {[info exists board($nick,$cell)]} {
                append line "$board($nick,$cell) "
            } else {
                append line "~ "
            }
        }
        pm $nick $line
    }
}

# your tracking board: shots you've fired at the enemy
proc ::bs::show_track {nick} {
    variable shot; variable size
    set foe [opp $nick]
    pm $nick "Your tracking grid (X=hit  o=miss  .=unknown):"
    pm $nick [col_header]
    for {set r 1} {$r <= $size} {incr r} {
        set line [format "%2d " $r]
        for {set c 1} {$c <= $size} {incr c} {
            set cell "$r,$c"
            if {[info exists shot($foe,$cell)] && $shot($foe,$cell) eq "h"} {
                append line "X "
            } elseif {[info exists shot($foe,$cell)] && $shot($foe,$cell) eq "m"} {
                append line "o "
            } else {
                append line ". "
            }
        }
        pm $nick $line
    }
}

# ============================ info / misc ===================================
proc ::bs::msg_grid {nick uhost hand text} {
    variable state
    # Up to 24 lines per request, on demand: throttled (it had no limit, so
    # a player could make the bot send 12 lines per /msg, endlessly).
    if {![pub_throttle_ok $nick board 5]} { return }
    if {![isplayer $nick] || [is_cpu $nick]} { pm $nick "You're not in a game." ; return }
    if {$state eq "setup"} { show_board $nick ; return }
    if {$state eq "playing"} { show_board $nick ; show_track $nick ; return }
    pm $nick "No active game."
}

proc ::bs::msg_ships {nick uhost hand text} {
    variable placed
    if {![pub_throttle_ok $nick ships 3]} { return }
    if {![isplayer $nick] || [is_cpu $nick]} { pm $nick "You're not in a game." ; return }
    set out {}
    foreach key [ship_keys] {
        set st [expr {([info exists placed($nick,$key)] && $placed($nick,$key)) ? "deployed" : "NOT placed"}]
        lappend out "[ship_name $key]([ship_len $key]): $st"
    }
    pm $nick "Fleet - [join $out { | }]"
}

proc ::bs::pub_status {nick uhost hand chan_ text} {
    variable state; variable chan; variable p1; variable p2; variable turn
    if {![ok_chan $chan_]} { return }
    if {$chan ne "" && ![string equal -nocase $chan_ $chan]} { return }
    if {![pub_throttle_ok $nick status]} { return }
    switch -- $state {
        idle    { putserv "PRIVMSG $chan_ :No Battleship game running. Start one with !battleship." }
        waiting { putserv "PRIVMSG $chan_ :Waiting for an opponent to !join [b $p1]'s game." }
        setup   {
            set s1 [expr {[is_ready $p1] ? "ready" : "deploying"}]
            set s2 [expr {[is_ready $p2] ? "ready" : "deploying"}]
            putserv "PRIVMSG $chan_ :Setup: $p1 ($s1) vs $p2 ($s2)."
        }
        playing {
            putserv "PRIVMSG $chan_ :In battle: $p1 ([afloat $p1] afloat) vs $p2 ([afloat $p2] afloat). Turn: [b $turn]."
        }
    }
}

proc ::bs::pub_concede {nick uhost hand chan_ text} {
    variable state; variable chan
    if {$state eq "idle" || ![string equal -nocase $chan_ $chan]} { return }
    if {![channel_enabled $chan_]} { return }
    if {![isplayer $nick] || [is_cpu $nick]} { return }
    set foe [opp $nick]
    say "[b $nick] strikes the colors and concedes. [b $foe] wins!"
    reset
}

proc ::bs::pub_grid_redirect {nick uhost hand chan_ text} {
    if {![ok_chan $chan_]} { return }
    if {![pub_throttle_ok $nick grid]} { return }
    putserv "PRIVMSG $chan_ :$nick: check your boards privately - /msg [mynick] grid"
}
proc ::bs::msg_fire_redirect {nick uhost hand text} {
    if {![pub_throttle_ok $nick firepm 10]} { return }
    pm $nick "Fire in the channel so your opponent sees it: !fire <coord>"
}

# ============================ help ==========================================
# Same shape as baseball.tcl's cmd_help/pub_baseballhelp: one topic-switch
# proc that both "!bshiphelp [topic]" and "!battleship help [topic]" forward
# into, so the two entry points can never say different things about the
# same command, and each topic's text is written exactly once. Bold topic
# labels use \002 the same way baseball.tcl's default-topic listing does.
proc ::bs::cmd_help {chan_ {topic ""} {nick ""}} {
    variable cpu_wait; variable cpu_nick; variable salvo
    set topic [string tolower [string trim $topic]]
    set lines {}
    switch -- $topic {
        concede {
            lappend lines "\002!concede\002 -- surrender the current game immediately; your opponent is declared the winner."
        }
        cpu {
            lappend lines "If no human !joins within $cpu_wait seconds of a challenge, \002$cpu_nick\002 (CPU) fills the empty slot automatically."
            lappend lines "The CPU deploys its fleet randomly, then fires checkerboard-parity random shots while hunting; once it lands a hit it queues and fires at the adjacent cells until that ship is sunk."
            lappend lines "\002$cpu_nick\002 is a reserved nick -- no human player can use it."
        }
        fire {
            lappend lines "\002!fire <coord>\002 -- fire a shot in the channel on your turn, e.g. !fire B7."
            lappend lines "Coordinates: letter A-J is the column, number 1-10 is the row."
            if {$salvo} {
                lappend lines "Salvo mode is ON -- give one coordinate per ship you still have afloat, e.g. !fire B7 C3 D9."
            } else {
                lappend lines "One shot per turn (Salvo mode is off)."
            }
        }
        grid {
            lappend lines "\002/msg <bot> grid\002 -- view your boards privately at any time during setup or battle:"
            lappend lines "your fleet (X=hit o=miss), and once battle starts, your tracking grid against the enemy (X=hit o=miss .=unknown)."
        }
        salvo {
            lappend lines "Salvo is a variant ruleset, set with \002salvo\002 in the script's config (currently [expr {$salvo ? {ON} : {OFF}}] on this bot)."
            lappend lines "In Salvo mode, each turn you fire as many shots as you have ships still afloat, instead of just one."
        }
        setup {
            lappend lines "Deploy your fleet in a \002PRIVATE MESSAGE\002 to the bot so your opponent can't see it:"
            lappend lines "\002/msg <bot> place <ship> <coord> <H|V>\002 -- e.g. 'place carrier A1 H' or 'place patrol boat C4 V'."
            lappend lines "\002/msg <bot> auto\002 -- randomly deploy your whole fleet in one go."
            lappend lines "\002/msg <bot> clear\002 -- wipe your board and start placement over."
            lappend lines "\002/msg <bot> ships\002 -- list your fleet and which ships are placed."
            lappend lines "Fleet: Carrier(5) Battleship(4) Destroyer(3) Submarine(3) Patrol Boat(2). You're ready automatically once all 5 are placed."
        }
        start {
            lappend lines "\002!battleship\002 \[nick\] (or \002!bs\002) -- start a game, optionally challenging a specific nick. Leave the nick off for an open challenge anyone can !join."
            lappend lines "\002!join\002 -- accept an open challenge, or a directed one aimed at you."
            lappend lines "If nobody !joins within $cpu_wait seconds, \002$cpu_nick\002 (CPU) takes up the challenge instead."
            lappend lines "\002!battleship stop\002 -- abort a game in progress (either player, or a channel op, can call it). A game left untouched for 15 minutes is cleared by the next !battleship."
        }
        status {
            lappend lines "\002!status\002 -- show the current game state: waiting for a challenger, setup progress for both players, or whose turn it is in battle."
        }
        channel {
            lappend lines "\002!battleship active\002 \[#channel|default\] -- show whether Battleship is switched on or off for the channel you're in; naming a #channel or \"default\" checks that scope from anywhere."
            lappend lines "\002!battleship enable\002 / \002!battleship disable\002 \[#channel|default\] -- (channel op / bot master only) turn Battleship on/off for a channel (or the global default used by any channel without its own override)."
            lappend lines "With no target, enable/disable applies to the channel you typed it in."
            lappend lines "A disabled channel goes completely silent for every other command -- as if the script weren't loaded there -- except enable/disable/active themselves, so it can always be turned back on."
        }
        default {
            lappend lines "\002Battle\002 -- !fire <coord>, !status, !concede, !grid (redirects to PM)"
            lappend lines "\002CPU opponent\002 -- $cpu_nick steps in after ${cpu_wait}s with nobody to !join. \002Salvo\002 -- fire once per ship afloat, when enabled."
            lappend lines "\002Setup\002 (PM the bot) -- place <ship> <coord> <H|V>, auto, clear, ships, grid"
            lappend lines "\002Battleship\002 -- !battleship \[nick\] (or !bs) to start/challenge, !join to accept, !battleship stop to abort."
            lappend lines "\002!battleship active\002 \[#channel|default\], !battleship enable/disable \[#channel|default\] -- per-channel (or global) on/off switch (op/master only to change it)"
            lappend lines "For details on any of these: !bshiphelp \[channel|concede|cpu|fire|grid|salvo|setup|start|status\] (or !battleship help <topic>)"
        }
    }
    foreach l $lines { reply $nick $chan_ $l }
}

# Standalone "!bshiphelp [topic]" entry point, same convention as
# baseball.tcl's "!baseballhelp" -- just forwards into cmd_help so the two
# ways of reaching help (this trigger, and "!battleship help") can never
# drift apart.
proc ::bs::pub_bshiphelp {nick uhost hand chan_ text} {
    if {![ok_chan $chan_]} { return }
    if {![pub_throttle_ok $nick help 5]} { return }
    cmd_help $chan_ [string trim $text] $nick
}

# Load the per-channel on/off switch from disk (see save_chanstate above),
# once per interpreter: on a .rehash the guarded live values are already the
# newest, and re-reading the file would roll back a change whose save had
# failed.
if {![info exists ::bs::chanstate_loaded]} {
    ::bs::load_chanstate
    set ::bs::chanstate_loaded 1
}

putlog "battleship.tcl loaded - Battleship for Eggdrop. Triggers: !battleship, !bs, !bshiphelp (active=[expr {$::bs::enabled_default ? {on} : {off}}], active-chan-overrides=[array size ::bs::enabled_bychan])"
