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
# casino.tcl - Casino games for Eggdrop
# Slots + Blackjack-style Cards, with tiered payouts (win/bigwin/superwin/
# jackpot), a persistent points economy, cooldowns and top10.
#
# Install:
#   1. Drop this file in your eggdrop scripts/ dir.
#   2. Add to your eggdrop.conf:   source scripts/casino.tcl
#   3. .rehash or restart the bot.
#
# Commands (public, in any channel the bot is on):
#   !slots <bet>            - spin the slot machine
#   !cards <bet>             - play a simple hi-card gambling round
#   !points [nick]           - check balance
#   !give <nick> <amount>    - give points to another user on the channel
#                              (the starting grant itself can't be given away)
#   !top10                   - richest players
#   !casinohelp [topic]      - show commands (topics: slots|cards|give|points|top10|chatpay|casino)
#   !casino enable|disable|active [#channel|default|*]
#                            - turn the casino commands (slots/cards/points/
#                              give/top10 and chat-payout) on or off.
#                              A channel op can change ONLY the channel they
#                              type it in; another channel, "default" and "*"
#                              (every channel) need bot master (+n).
#                              "active" (anyone) reports the state of this
#                              channel; "active *" is master-only. Anyone can
#                              still use !casinohelp and !casino itself in a
#                              disabled channel -- see CHANGELOG.
#
# Points are awarded automatically to anyone who talks (see cfg below),
# so people always have something to gamble with.
#
# SECURITY NOTE - nick-based identity:
#   Balances are keyed purely by IRC nickname (case-insensitive), with no
#   binding to an authenticated eggdrop user (.hand), hostmask, or NickServ
#   account. On any network that doesn't strictly enforce registered-nick
#   ownership, whoever is holding a given nickname *is* that balance --
#   nick-squatting an inactive high-balance player's name after they
#   disconnect gives full spend/gamble access to their points. This is a
#   fundamental design limitation of nick-keyed economies, not something a
#   small patch can fully close. If real-value stakes are on the line,
#   consider keying balances off eggdrop's own userlist handle ($hand,
#   already passed into every pub_* proc below but currently unused) for
#   users who are authenticated, falling back to nick only for guests.
#
# CHANGELOG (fixes):
#   - Binds are now unbound before being (re)bound, so .rehash / re-source
#     no longer stacks duplicate bindings (which used to cause every command
#     and every chat-payout to fire once per rehash, multiplying payouts and
#     losses).
#   - load_db/save_db now use try/finally so a mid-read/write error can't
#     leak the open file handle.
#   - save_db now writes to a temp file and renames it into place, so a
#     crash mid-save can't truncate/corrupt the points database.
#   - load_db validates that the stored amount is actually numeric before
#     trusting it, so a corrupted/hand-edited datafile line can't poison a
#     balance and later crash arithmetic in validate_bet/add_balance.
#   - weighted_pick guards against a zero/negative total weight instead of
#     risking a hang or silently-wrong pick.
#   - !give no longer allows giving points to yourself, and rejects empty /
#     whitespace-only target names (basic protection against seeding
#     nonsense "phantom" leaderboard entries).
#   - last_play (cooldown tracker) is now periodically pruned so it doesn't
#     grow forever as new/transient nicks play (memory leak fix).
#   - Fixed a real rehash bug: `variable prune_timer_id ""` at the top of
#     this file unconditionally reset the timer-id guard to "" on every
#     re-source, which happened *before* the code at the bottom checked it
#     to cancel the previous hourly prune timer -- so that old timer was
#     never killed. Every single .rehash was silently leaking one more
#     permanent `utimer ... prune_last_play` that runs forever. balances/
#     last_play/chat_earn now use the same "only initialize once" guard so
#     a rehash doesn't stack timers or wipe live in-memory game state.
#   - get_balance no longer creates + save_db's a brand-new balances entry
#     just from a read-only lookup. !points has no cooldown/flood gate, so
#     "!points <any-made-up-name>" used to permanently grow the balances
#     array/datafile and force a full disk write+rename per distinct fake
#     name -- unbounded growth / disk-I/O amplification triggerable by any
#     channel user. Unknown nicks now just report the starting balance
#     in-memory; nothing is persisted until a balance is actually touched.
#   - !give parsed its <nick> <amount> with [lindex $text ...], which
#     throws an uncaught Tcl error on chat text containing an unbalanced
#     brace or quote (e.g. an opening curly-brace as the first character),
#     silently breaking the command and spamming the log. Switched to
#     [split], which never throws.
#   - !give now requires the target to currently be on the channel, closing
#     off (not eliminating -- see nick-based-identity note above) the
#     trick of stashing points under a made-up or currently-absent name for
#     later pickup by whoever claims that nickname.
#   - chatpay_cap was documented ("max points/min from chat") but never
#     actually read anywhere -- dead config that gave zero protection
#     against farming points by flooding chat when chatpay was enabled.
#     Implemented as a real per-nick, per-minute cap.
#
# CHANGELOG (second audit pass):
#   - load_db still parsed the datafile with [lindex $line 0/1] -- the exact
#     bug that was fixed in !give, but on a code path that runs at load time.
#     One datafile line containing an unbalanced brace or quote (a hand edit,
#     a truncated write from an older version, any corruption) made lindex
#     throw; the error escaped load_db and aborted the enclosing
#     `namespace eval`, so the *entire script* failed to load and not one
#     bind was registered. Parsing is now done with a regexp word split,
#     which cannot throw, and an unreadable datafile is logged rather than
#     fatal.
#   - The whole points database was rewritten to disk (open + write every
#     entry + rename) on *every single balance change*. With chatpay
#     enabled that is one full rewrite per line anyone says in any channel.
#     Writes are now batched: changes mark the DB dirty and a timer flushes
#     it, with an immediate flush on rehash/restart/shutdown and before any
#     re-source reloads the file.
#   - A failed save (unwritable dir, full disk, bad permissions) threw an
#     uncaught error out of the middle of a command handler -- so the player
#     saw no result and the log filled with tracebacks. Saving is now
#     fallible and logged.
#   - The `label` column of the payouts table, and the $label variable in
#     do_slots, were set in three places and never read: every win message
#     was hardcoded, so editing a payout's label in the config did nothing.
#     The configured labels are now what actually gets printed.
#   - color codes were emitted as a single digit ("\0039"). mIRC-style
#     colour parsing consumes up to two digits, so any coloured value that
#     began with a digit merged into the code -- "\0039" + "1234" reads as
#     colour 91, not colour 9. Since the only things printed in colour 9 are
#     win amounts, win lines were mis-coloured essentially always. Codes are
#     now zero-padded to two digits.
#   - Balances are forced to whole numbers on load and on every write. A
#     hand-edited datafile could previously hold a float, Inf or NaN (all of
#     which pass `string is double`), and !top10's `lsort -integer` then
#     threw on it, taking the command out for everybody.
#   - !points echoed its whole argument back to the channel unbounded and
#     unfiltered, and has no cooldown -- so it doubled as a flood amplifier
#     and a way to push control/CTCP bytes into the channel through the bot.
#     Echoed user input is now first-word-only, control-stripped and capped.
#   - Usage/error/cooldown replies went to the channel with no rate limit at
#     all, so repeating an invalid command made the bot talk on every line.
#     They are now notices to the user, and repeat cooldown warnings are
#     throttled to one per cooldown period.
#   - !give's argument split produced an empty first token when the command
#     was typed with two spaces ("!give  bob 10"), which reported the usage
#     message instead of paying. Split on runs of whitespace.
#   - Config values are range-checked at load: a zero/negative save interval
#     would have produced a self-rescheduling zero-delay timer (a busy loop
#     that hangs the bot), and min_bet > max_bet silently made every bet
#     invalid with no explanation.
#   - Card hands rendered "10" and "4" as "104". Cards are now separated.
#
# CHANGELOG (third pass):
#   - Added a GLOBAL floodnotice_method setting controlling how a player is
#     told they're on cooldown (see the config block and notify_flood
#     below): "notice" (default, unchanged behavior -- a NOTICE straight to
#     the player), "channel" (a PRIVMSG to the channel, addressed to the
#     nick -- the one option that itself adds channel traffic), "private"
#     (a regular PRIVMSG query to the player instead of a NOTICE), or "off"
#     (no cooldown message at all). warn_cooldown's own per-cooldown-period
#     throttle (last_warn, unchanged) still applies underneath every one of
#     these, so repeatedly triggering the cooldown can't spam the channel
#     (or the player) regardless of which method is configured. This only
#     affects the flood/cooldown notice specifically -- ordinary usage and
#     validation errors (bad bet amount, insufficient balance, etc.) keep
#     going out as a NOTICE via reply_err, since those are direct answers
#     to a command someone just typed, not a flood-control message.
#
# CHANGELOG (fourth pass):
#   - Added the requested per-channel/global-default on/off toggle:
#     "!casino enable|disable|active [#channel|default|*]". Gates
#     pub_slots/pub_cards/pub_points/pub_give/pub_top10/pub_chat_earn (a
#     disabled channel just gets silence, same as this bot's other scripts'
#     channel gates); !casinohelp and !casino itself are never gated, so a
#     channel can't be disabled in a way that locks out its own re-enable.
#     Settings persist in casino.db.channels (same atomic temp+rename
#     write as the points database) and survive rehash/restart via the
#     same "initialise once" guard used for balances/last_play/etc.
#   - Admin gate for enable/disable is channel op (matchattr o, or IRC op
#     status) or bot master (matchattr n) -- the same convention this
#     bot's other multiplayer game scripts use, so channel ops can manage
#     the games running in their own channel without needing owner access.
#
# CHANGELOG (fifth pass -- full audit):
#   ECONOMY
#   - Both games paid out more than was wagered. Computed exactly from the
#     tables: slots returned ~187.5% of every point bet (pairs at 2x hit about
#     half of all spins) and cards ~132% -- every player profited on average, so
#     the economy inflated without limit. Defaults are now pair 0.7x / cherry
#     0.5x (slots ~94%) and cards win 1.6x / aces 20x / high pair 5x (~95%). The
#     cards multipliers are now config knobs, and the real return-to-player of
#     whatever is configured is computed from the live tables and logged on
#     every load (with a WARNING at >= 100%).
#   - Sub-1x "wins" are reported as partial refunds instead of "wins", and the
#     cards win line shows the net gain (it used to show the gross payout as if
#     it were profit).
#   - Multi-nick funnel: any unseen nick is credited start_balance for free
#     with no identity check, and !give had no limit, so N throw-away nicks
#     could move N x start_balance into one account. The starting grant is now
#     non-transferable (give_keep_start).
#   - !give had no cooldown at all (a channel-line-per-call flood) and could be
#     aimed at the bot itself; both fixed (give_cooldown).
#   - Balances are capped at max_balance.
#   SECURITY
#   - !casino enable/disable checked op status only in the channel it was TYPED
#     in but then applied to any named channel, "default", or "*". An op in one
#     channel could switch the casino off (or on) in every other channel and
#     globally. Ops may now change only their own channel; the rest is
#     bot-master only. "active *" no longer lists every channel (incl. secret
#     ones) to anyone. Targets must be channels the bot is actually on (the
#     array could otherwise be grown with arbitrary strings and written to disk).
#   - Bets/amounts were validated with [string is integer], which accepts
#     0x10, +5 and octal-looking 09/010 (later misread or thrown by expr).
#     Amounts are now strict decimal digits, normalised before use.
#   - Card/reel draws came from Tcl's rand(), a small linear generator whose
#     state can be recovered from a few observed outputs (the cards are printed
#     in the channel). Draws now use /dev/urandom, falling back to rand().
#   - !points, !top10, !casinohelp and !casino had no rate limit and each
#     produced output; they now share info_cooldown. Errors/help go out at low
#     priority (puthelp) so they can't starve real output.
#   - The points file is written with 0600 permissions.
#   RELIABILITY / REHASH / RESTART
#   - The evnt handler returned the result of [catch], i.e. 1 on a failed
#     flush, and a non-zero evnt return can make eggdrop skip its own handling
#     of the event (ignoring a SIGTERM). It now always returns 0. It also
#     flushes on sigill and on eggdrop's own "save" event.
#   - If casino.db existed but could not be read at startup, the script carried
#     on with an EMPTY economy and the next flush overwrote the real database
#     with a handful of entries. Load is now parse-then-swap; if the first load
#     fails the casino pauses and saving is refused until it can be read. A
#     load that skipped corrupt lines keeps a copy as casino.db.corrupt.
#   - A re-source reloaded the file over memory even when the pre-reload flush
#     had failed, rolling everyone's balances back. It now keeps memory then.
#   - Same for channel on/off toggles: if the write failed, the next rehash
#     silently reverted the admin's change from the stale file. The unsaved
#     state is retried and kept, and the admin is told when a write fails.
#   - A clock stepping backwards (NTP) made cooldown checks negative and locked
#     players out for the size of the step, and left future-dated entries
#     un-prunable. Both handled.
#   - The prune and save timers now re-arm BEFORE doing work, so an error can
#     never end the chain. Flush failures log once per failure streak instead
#     of every interval.
#   - Config is validated at load: symbols, payouts (patterns, tiers,
#     multipliers), cards multipliers, cooldowns, max_balance. An invalid slots
#     or cards table switches that game off with a log line instead of
#     throwing mid-command after the cooldown was already spent.
#   - chatpay/chatpay_cap are forced to whole numbers (0.4 rounded to 0 forever;
#     Inf/NaN passed [string is double]); a WARNING is logged if chatpay is on
#     with no cap.
#   HELP / DEAD CODE
#   - "!casinohelp points" and the main help said new players start with
#     [the asker's own balance] points; they now show start_balance.
#   - The slots help pointed at "payout tiers below" that were never printed;
#     it now lists the live payout table. Cards/give/casino help reflect the
#     real multipliers and the master-only rules.
#   - Removed the unused $chan parameter of cmd_help and the hard-coded
#     pair/cherry label strings (now pair_label / cherry_label).
#   - Notes: balances are keyed by nick (see the SECURITY NOTE above); a player
#     whose balance falls below min_bet cannot recover unless chatpay is on.
#     `variable name value` re-assigns on every source, so config edits DO
#     apply on .rehash; only runtime state is init-once.
#############################################################################

# saved data lives in <eggdrop>/data, see datadir.tcl
source [file join [file dirname [file normalize [info script]]] datadir.tcl]
namespace eval casino {

    ##########################################################################
    # CONFIGURATION
    # Plain `variable name value` lines are re-applied on every .rehash /
    # re-source, so editing a value here and rehashing takes effect.
    ##########################################################################
    variable datafile      [file join [::datadir::dir casino scripts/casino.db*] casino.db]   ;# where balances are stored
    variable channelsfile  "${datafile}.channels" ;# where per-channel on/off state is stored
    variable start_balance 500                    ;# points a new user starts with
    variable min_bet       10
    variable max_bet       100000
    variable max_balance   1000000000000          ;# hard ceiling on any single balance
    variable cooldown      5                       ;# seconds between plays, per nick
    variable info_cooldown 3                       ;# seconds between !points/!top10/!casinohelp/!casino, per nick (0=off)
    variable give_cooldown 10                      ;# seconds between !give attempts, per nick (0=off)
    variable give_keep_start 1                     ;# 1 = the starting grant can't be given away (anti multi-nick funnel)
    variable chatpay       0                       ;# points earned per line said
    variable chatpay_cap   0                       ;# max points/min from chat (0=off; SET THIS if chatpay > 0)
    variable save_interval 60                      ;# seconds between deferred DB flushes

    ;# How (and whether) a player on cooldown is told about it:
    ;#   "notice"  - NOTICE straight to the player (default)
    ;#   "channel" - PRIVMSG the channel, addressed to the nick
    ;#   "private" - PRIVMSG sent directly to the player
    ;#   "off"     - no cooldown message at all
    ;# Repeat warnings are throttled to one per cooldown period regardless.
    variable floodnotice_method "notice"

    # Slot machine reel symbols and their relative weights (higher = more common).
    # Names must be 1-16 letters/digits (no spaces); weights whole numbers.
    variable symbols {
        {"7"       2}
        {"BAR"     6}
        {"BELL"    8}
        {"STAR"   10}
        {"CHERRY" 14}
        {"LEMON"  16}
    }

    # Payout multipliers by combo. Checked top to bottom, first match wins.
    #   {pattern label multiplier tier}     tier: jackpot | super | big | win
    # The multiplier is total returned per point bet (2 = stake back + 1x).
    variable payouts {
        {"7 7 7"          "JACKPOT!!!"      100  jackpot}
        {"BAR BAR BAR"    "SUPER WIN!"       40  super}
        {"BELL BELL BELL" "BIG WIN!"         20  big}
        {"STAR STAR STAR" "Nice win!"        12  win}
        {"CHERRY CHERRY CHERRY" "Win!"        8  win}
        {"LEMON LEMON LEMON"    "Win!"        6  win}
    }
    # Partial-match payouts (any two matching / any cherry showing).
    # NOTE: these are below 1x on purpose. At the old 2x / 1.5x the slots
    # returned ~188% of every point bet, i.e. the machine printed points.
    # The theoretical return-to-player of your settings is logged on load.
    variable pair_multiplier   0.7
    variable cherry_multiplier 0.5
    variable pair_label        "Pair - partial refund"
    variable cherry_label      "Cherry - partial refund"

    # Cards payouts (multiplier of the bet returned). The old 2x / 30x / 15x
    # returned ~132% of every point bet.
    variable cards_win_mult   1.6    ;# beat the dealer
    variable cards_aces_mult  20     ;# pocket aces
    variable cards_pair_mult  5      ;# pair of queens or better

    # Set to 0 at load if the slots / cards config is invalid (see log).
    variable slots_ok 1
    variable cards_ok 1

    # --- persistent/stateful namespace vars ------------------------------
    # Runtime state is initialised ONCE so a rehash never wipes live balances,
    # cooldowns or the timer ids that must be cancelled below.
    variable last_play
    if {![info exists last_play]} { array set last_play {} }

    variable last_warn
    if {![info exists last_warn]} { array set last_warn {} }

    variable last_cmd
    if {![info exists last_cmd]} { array set last_cmd {} }

    variable chat_earn
    if {![info exists chat_earn]} { array set chat_earn {} }

    variable balances
    if {![info exists balances]} { array set balances {} }

    variable prune_timer_id
    if {![info exists prune_timer_id]} { set prune_timer_id "" }

    variable save_timer_id
    if {![info exists save_timer_id]} { set save_timer_id "" }

    variable dirty
    if {![info exists dirty]} { set dirty 0 }

    # 1 = the datafile exists but could not be read/parsed at the last load.
    # Saving is refused while set, so a transient read error can never lead to
    # the real database being overwritten by a near-empty one.
    variable db_locked
    if {![info exists db_locked]} { set db_locked 0 }

    variable flush_warned
    if {![info exists flush_warned]} { set flush_warned 0 }

    variable enabled_default
    if {![info exists enabled_default]} { set enabled_default 1 }

    variable enabled_bychan
    if {![info exists enabled_bychan]} { array set enabled_bychan {} }

    # 1 = an on/off change could not be written to disk and is memory-only.
    variable chan_dirty
    if {![info exists chan_dirty]} { set chan_dirty 0 }

    # small buffer of OS randomness (see rnd)
    variable rbuf
    if {![info exists rbuf]} { set rbuf "" }

    ##########################################################################
    # UTIL: value normalisation / parsing
    ##########################################################################
    # Force any stored/computed balance to a whole number in 0..max_balance.
    proc norm_amt {amt} {
        variable max_balance
        if {[catch {set v [expr {entier(round($amt))}]}]} { return 0 }
        if {$v < 0} { set v 0 }
        if {$v > $max_balance} { set v $max_balance }
        return $v
    }

    # Whitespace-split that never throws on unbalanced braces/quotes and never
    # yields empty tokens.
    proc words {s} {
        return [regexp -all -inline -- {\S+} $s]
    }

    # Anything derived from user input that is echoed back goes through here:
    # strips control bytes (CTCP, colour, bold, DEL) and caps the length.
    proc clean_text {s {maxlen 32}} {
        regsub -all -- {[\x00-\x1f\x7f]} $s "" s
        if {[string length $s] > $maxlen} { set s [string range $s 0 [expr {$maxlen - 1}]] }
        return $s
    }

    # Strict decimal whole number -> plain integer, or -1 if invalid.
    # (Tcl's [string is integer] also accepts 0x.., +5, and 09-style octal
    # look-alikes that later make [expr] throw or read as octal.)
    proc parse_amount {s} {
        if {![regexp {^[0-9]{1,12}$} $s]} { return -1 }
        set s [string trimleft $s 0]
        if {$s eq ""} { return 0 }
        return $s
    }

    # payout for a bet at a multiplier, rounded to whole points
    proc calc_win {bet mult} {
        return [expr {int(round($bet * $mult))}]
    }

    proc signed {n} {
        return "[expr {$n >= 0 ? {+} : {}}][fmt $n]"
    }

    # Uniform integer in [0, n). Tcl's rand() is a small linear generator whose
    # state can be recovered from a handful of observed outputs (cards are shown
    # in the channel), so prefer the OS entropy pool and fall back to rand().
    proc rnd {n} {
        variable rbuf
        if {$n < 2} { return 0 }
        if {[string length $rbuf] < 4} {
            set rbuf ""
            catch {
                set fh [open /dev/urandom r]
                try {
                    fconfigure $fh -translation binary -encoding binary
                    set rbuf [read $fh 256]
                } finally {
                    close $fh
                }
            }
            if {[string length $rbuf] < 4} {
                set rbuf ""
                return [expr {int(rand() * $n)}]
            }
        }
        binary scan $rbuf i v
        set rbuf [string range $rbuf 4 end]
        return [expr {($v & 0xFFFFFFFF) % $n}]
    }

    ##########################################################################
    # UTIL: persistence
    ##########################################################################
    # Returns 1 on success (including "no file yet"), 0 if the file exists but
    # could not be read -- the in-memory economy is left untouched. If memory
    # is EMPTY at that point (first load) db_locked is set: the casino pauses
    # and saving is refused, so the unreadable real database can never be
    # replaced by a near-empty one built from wrong (start_balance) balances. Parsed into a temp array and swapped in only on
    # success, so a mid-file failure can't leave a half-loaded economy.
    proc load_db {} {
        variable datafile
        variable balances
        variable db_locked
        set db_locked 0
        if {![file exists $datafile]} {
            array unset balances
            array set balances {}
            return 1
        }
        if {[catch {::datadir::reader $datafile} fh]} {
            putlog "casino.tcl: cannot read $datafile ($fh) -- economy NOT loaded."
            set db_locked [expr {[array size balances] == 0}]
            return 0
        }
        array set newb {}
        set bad 0
        if {[catch {
            try {
                while {[gets $fh line] >= 0} {
                    set line [string trim $line]
                    if {$line eq ""} { continue }
                    set parts [words $line]
                    set nick  [lindex $parts 0]
                    set amt   [lindex $parts 1]
                    if {$nick eq "" || [string length $nick] > 64 \
                            || [regexp {[\x00-\x1f\x7f]} $nick] \
                            || ![string is double -strict $amt]} {
                        incr bad
                        continue
                    }
                    set newb([string tolower $nick]) [norm_amt $amt]
                }
            } finally {
                close $fh
            }
        } err]} {
            putlog "casino.tcl: error while reading $datafile ($err) -- economy NOT loaded."
            set db_locked [expr {[array size balances] == 0}]
            return 0
        }
        array unset balances
        array set balances [array get newb]
        if {$bad > 0} {
            putlog "casino.tcl: skipped $bad corrupt line(s) in $datafile (original kept as ${datafile}.corrupt)."
            catch {file copy -force -- $datafile "${datafile}.corrupt"}
        }
        return 1
    }

    proc save_db {} {
        variable datafile
        variable balances
        variable db_locked
        if {$db_locked} {
            error "datafile was unreadable at load; refusing to overwrite it (fix it and .rehash)"
        }
        set tmpfile ""
        # fresh file every time: never write through something planted there
        set fh [::datadir::temp $datafile tmpfile]
        if {[catch {
            try {
                foreach n [array names balances] {
                    puts $fh "$n $balances($n)"
                }
            } finally {
                close $fh
            }
            # atomic swap: readers never see a half-written file
            ::datadir::commit $tmpfile $datafile
        } err]} {
            catch {file delete -- $tmpfile}
            error $err
        }
    }

    # Per-channel/default on/off state. Kept in its own file so a malformed
    # line can never collide with balance parsing. Parsed into temp state and
    # swapped in only if the whole file read cleanly.
    proc load_channels {} {
        variable channelsfile
        variable enabled_default
        variable enabled_bychan
        if {![file exists $channelsfile]} { return 1 }
        if {[catch {::datadir::reader $channelsfile} fh]} {
            putlog "casino.tcl: cannot read $channelsfile ($fh) -- channel on/off settings not loaded."
            return 0
        }
        array set newc {}
        set newdef $enabled_default
        if {[catch {
            try {
                while {[gets $fh line] >= 0} {
                    set line [string trim $line]
                    if {$line eq ""} { continue }
                    set parts [words $line]
                    set kw [string tolower [lindex $parts 0]]
                    if {$kw eq "default" && [llength $parts] >= 2} {
                        set v [lindex $parts 1]
                        if {[string is boolean -strict $v]} { set newdef [expr {$v ? 1 : 0}] }
                    } elseif {$kw eq "channel" && [llength $parts] >= 3} {
                        set cname [lindex $parts 1]
                        set v     [lindex $parts 2]
                        if {[string is boolean -strict $v] && [string length $cname] <= 64} {
                            set newc([string tolower $cname]) [expr {$v ? 1 : 0}]
                        }
                    }
                }
            } finally {
                close $fh
            }
        } err]} {
            putlog "casino.tcl: error while reading $channelsfile ($err) -- channel on/off settings not loaded."
            return 0
        }
        set enabled_default $newdef
        array unset enabled_bychan
        array set enabled_bychan [array get newc]
        return 1
    }

    proc save_channels {} {
        variable channelsfile
        variable enabled_default
        variable enabled_bychan
        variable chan_dirty
        set tmpfile ""
        if {[catch {::datadir::temp $channelsfile tmpfile} fh]} {
            putlog "casino.tcl: could not write $channelsfile: $fh"
            set chan_dirty 1
            return 0
        }
        if {[catch {
            try {
                puts $fh "default $enabled_default"
                foreach c [array names enabled_bychan] {
                    puts $fh "channel $c $enabled_bychan($c)"
                }
            } finally {
                close $fh
            }
            ::datadir::commit $tmpfile $channelsfile
        } err]} {
            putlog "casino.tcl: error while writing $channelsfile: $err"
            catch { file delete -- $tmpfile }
            set chan_dirty 1
            return 0
        }
        set chan_dirty 0
        return 1
    }

    # Whether the casino is active in a channel: its own override if set,
    # else the global default. "" is always enabled.
    proc channel_enabled {chan} {
        variable enabled_default
        variable enabled_bychan
        if {$chan eq ""} { return 1 }
        set key [string tolower $chan]
        if {[info exists enabled_bychan($key)]} { return $enabled_bychan($key) }
        return $enabled_default
    }

    proc db_ready {nick} {
        variable db_locked
        if {$db_locked} {
            reply_err $nick "the points database couldn't be read, so the casino is paused (the bot owner needs to check the log)."
            return 0
        }
        return 1
    }

    proc ismaster {hand} {
        return [matchattr $hand n]
    }

    # Channel admin: bot master, or an op (+o flag / IRC op) IN THAT CHANNEL.
    proc isadmin {nick hand chan} {
        if {[ismaster $hand]} { return 1 }
        if {$chan ne "" && [validchan $chan]} {
            if {[matchattr $hand o|o $chan]} { return 1 }
            if {![catch {isop $nick $chan} r] && $r} { return 1 }
        }
        return 0
    }

    # Balance changes only mark the DB stale; the timer (and rehash / restart /
    # shutdown / userfile-save events) does the write.
    proc mark_dirty {} {
        variable dirty
        set dirty 1
    }

    proc flush_db {{force 0}} {
        variable dirty
        variable flush_warned
        if {!$force && !$dirty} { return 1 }
        # A failed save must never take a command down; the economy in memory
        # is still right, so log (once per failure streak) and stay dirty.
        if {[catch {save_db} err]} {
            if {!$flush_warned} {
                putlog "casino.tcl: could not write points database: $err (will keep retrying quietly)"
                set flush_warned 1
            }
            return 0
        }
        set flush_warned 0
        set dirty 0
        return 1
    }

    proc save_timer {} {
        variable save_timer_id
        variable save_interval
        # re-arm FIRST so nothing below can ever break the chain
        set save_timer_id [utimer $save_interval casino::save_timer]
        catch {flush_db}
    }

    # evnt binds: a non-zero return can make eggdrop skip its own handling of
    # the event (e.g. ignore a SIGTERM), so ALWAYS return 0.
    proc evnt_flush {type} {
        catch {flush_db}
        return 0
    }

    proc get_balance {nick} {
        variable balances
        variable start_balance
        set key [string tolower $nick]
        # read-only: never creates an entry (would let "!points <fake>" grow
        # the array/datafile without bound)
        if {[info exists balances($key)]} {
            return $balances($key)
        }
        return [norm_amt $start_balance]
    }

    proc set_balance {nick amt} {
        variable balances
        set key [string tolower $nick]
        set balances($key) [norm_amt $amt]
        mark_dirty
        return $balances($key)
    }

    proc add_balance {nick amt} {
        set cur [get_balance $nick]
        return [set_balance $nick [expr {$cur + $amt}]]
    }

    ##########################################################################
    # UTIL: cooldowns / rate limits
    ##########################################################################
    # Seconds left on the game cooldown, 0 if free. A clock that steps BACKWARD
    # (NTP) used to give a negative diff and lock players out for the size of
    # the step; treat that as expired.
    proc on_cooldown {nick} {
        variable last_play
        variable cooldown
        set key [string tolower $nick]
        set now [clock seconds]
        if {[info exists last_play($key)]} {
            set diff [expr {$now - $last_play($key)}]
            if {$diff >= 0 && $diff < $cooldown} {
                return [expr {$cooldown - $diff}]
            }
        }
        return 0
    }

    proc mark_played {nick} {
        variable last_play
        set last_play([string tolower $nick]) [clock seconds]
    }

    # Generic per-nick, per-kind limiter. Returns seconds remaining (>0 = too
    # soon, nothing recorded) or 0 (allowed, and the attempt is recorded).
    proc rate_limited {kind nick secs} {
        variable last_cmd
        if {$secs <= 0} { return 0 }
        set key "$kind:[string tolower $nick]"
        set now [clock seconds]
        if {[info exists last_cmd($key)]} {
            set diff [expr {$now - $last_cmd($key)}]
            if {$diff >= 0 && $diff < $secs} { return [expr {$secs - $diff}] }
        }
        set last_cmd($key) $now
        return 0
    }

    # Errors/usage go to the user as a low-priority NOTICE, never the channel,
    # at most one per nick every 2s: a bad !slots/!cards spends no cooldown, so
    # repeating one used to queue a NOTICE per line and clog the bot's help
    # queue (shared with every other script) for everyone.
    proc reply_err {nick msg} {
        if {[rate_limited err $nick 2] > 0} { return }
        puthelp "NOTICE $nick :$msg"
    }

    proc notify_flood {nick chan secs} {
        variable floodnotice_method
        switch -- $floodnotice_method {
            "off" {
                return
            }
            "channel" {
                puthelp "PRIVMSG $chan :$nick: wait ${secs}s and try again."
            }
            "private" {
                puthelp "PRIVMSG $nick :wait ${secs}s and try again."
            }
            "notice" -
            default {
                reply_err $nick "wait ${secs}s and try again."
            }
        }
    }

    # Repeat cooldown warnings throttled to one per cooldown period, whatever
    # floodnotice_method is.
    proc warn_cooldown {nick chan secs} {
        variable last_warn
        variable cooldown
        set key [string tolower $nick]
        set now [clock seconds]
        if {[info exists last_warn($key)]} {
            set d [expr {$now - $last_warn($key)}]
            if {$d >= 0 && $d < $cooldown} { return }
        }
        set last_warn($key) $now
        notify_flood $nick $chan $secs
    }

    # Drop long-stale entries so the trackers can't grow forever. Entries
    # stamped in the FUTURE (clock stepped back) are dropped too.
    proc prune_last_play {} {
        variable last_play
        variable last_warn
        variable last_cmd
        variable chat_earn
        variable cooldown
        variable prune_timer_id
        # re-arm first so an error below can't end the chain
        set prune_timer_id [utimer 3600 casino::prune_last_play]
        set now [clock seconds]
        set ttl [expr {max($cooldown * 20, 3600)}]
        foreach arr {last_play last_warn last_cmd} {
            foreach key [array names $arr] {
                set t [set ${arr}($key)]
                if {$now - $t > $ttl || $t > $now} {
                    unset ${arr}($key)
                }
            }
        }
        set curmin [expr {$now / 60}]
        foreach key [array names chat_earn] {
            if {abs($curmin - [lindex $chat_earn($key) 0]) > 5} {
                unset chat_earn($key)
            }
        }
    }

    proc weighted_pick {list} {
        set total 0
        foreach pair $list { incr total [lindex $pair 1] }
        if {$total <= 0} {
            return [lindex [lindex $list [rnd [llength $list]]] 0]
        }
        set r [rnd $total]
        set acc 0
        foreach pair $list {
            incr acc [lindex $pair 1]
            if {$r < $acc} { return [lindex $pair 0] }
        }
        return [lindex [lindex $list 0] 0]
    }

    proc fmt {n} {
        # insert thousands separators
        set n [expr {round($n)}]
        set neg [expr {$n < 0}]
        set n [expr {abs($n)}]
        set s [expr {entier($n)}]
        set out ""
        while {[string length $s] > 3} {
            set out ",[string range $s end-2 end]$out"
            set s [string range $s 0 end-3]
        }
        set out "$s$out"
        if {$neg} { set out "-$out" }
        return $out
    }

    proc bold {t} { return "\002$t\002" }
    # two-digit colour code so a colour followed by a digit doesn't merge
    proc color {code t} { return "\003[format %02d $code]$t\003" }
    ;# common mIRC colors: 4=red 3=green 8=yellow 9=lt green 12=lt blue 7=orange

    ##########################################################################
    # CONFIG VALIDATION + THEORETICAL RETURN-TO-PLAYER
    ##########################################################################
    # non-negative plain decimal, e.g. 2, 0.7, 1.6
    proc valid_mult {m} {
        return [regexp {^(0|[1-9][0-9]{0,5})(\.[0-9]{1,6})?$} $m]
    }

    # "" if the slots config is usable, else a description of what's wrong.
    proc check_slots_config {} {
        variable symbols
        variable payouts
        variable pair_multiplier
        variable cherry_multiplier
        if {[catch {llength $symbols} n] || $n < 1} { return "symbols must be a non-empty list" }
        set names {}
        set total 0
        foreach s $symbols {
            if {[catch {llength $s} n] || $n != 2} { return "each symbols entry must be {name weight}" }
            lassign $s nm w
            if {![regexp {^[A-Za-z0-9]{1,16}$} $nm]} { return "symbol name \"$nm\" must be 1-16 letters/digits" }
            if {![regexp {^(0|[1-9][0-9]{0,5})$} $w]} { return "weight for symbol $nm must be a whole number (no leading zeros)" }
            lappend names $nm
            incr total $w
        }
        if {$total <= 0} { return "symbol weights add up to zero" }
        if {[catch {llength $payouts} n]} { return "payouts is not a valid list" }
        foreach p $payouts {
            if {[catch {llength $p} n] || $n != 4} { return "each payouts entry must be {pattern label multiplier tier}" }
            lassign $p pat lbl mult tier
            set reels [words $pat]
            if {[llength $reels] != 3} { return "payout pattern \"$pat\" must name exactly 3 symbols" }
            foreach r $reels {
                if {$r ni $names} { return "payout pattern \"$pat\" uses unknown symbol \"$r\"" }
            }
            if {![valid_mult $mult]} { return "payout multiplier \"$mult\" for \"$pat\" must be a non-negative number" }
            if {$tier ni {jackpot super big win}} { return "payout tier \"$tier\" must be jackpot|super|big|win" }
        }
        if {![valid_mult $pair_multiplier]}   { return "pair_multiplier must be a non-negative number" }
        if {![valid_mult $cherry_multiplier]} { return "cherry_multiplier must be a non-negative number" }
        return ""
    }

    proc check_cards_config {} {
        variable cards_win_mult
        variable cards_aces_mult
        variable cards_pair_mult
        foreach v {cards_win_mult cards_aces_mult cards_pair_mult} {
            if {![valid_mult [set $v]]} { return "$v must be a non-negative number" }
        }
        return ""
    }

    # Expected return per point bet on the slots, computed from the live config
    # by enumerating every reel combination with the real weights.
    proc slots_rtp {} {
        variable symbols
        variable payouts
        variable pair_multiplier
        variable cherry_multiplier
        set total 0
        foreach s $symbols { incr total [lindex $s 1] }
        if {$total <= 0} { return 0.0 }
        set den [expr {double($total) * $total * $total}]
        set ev 0.0
        foreach a $symbols {
            foreach b $symbols {
                foreach c $symbols {
                    set p [expr {double([lindex $a 1]) * [lindex $b 1] * [lindex $c 1] / $den}]
                    set x [lindex $a 0]; set y [lindex $b 0]; set z [lindex $c 0]
                    set m 0
                    foreach pt $payouts {
                        if {"$x $y $z" eq [lindex $pt 0]} { set m [lindex $pt 2]; break }
                    }
                    if {$m == 0} {
                        if {$x eq $y || $y eq $z || $x eq $z} {
                            set m $pair_multiplier
                        } elseif {$x eq "CHERRY" || $y eq "CHERRY" || $z eq "CHERRY"} {
                            set m $cherry_multiplier
                        }
                    }
                    set ev [expr {$ev + $p * $m}]
                }
            }
        }
        return $ev
    }

    # Expected return per point bet on the cards game, enumerating every
    # unordered 2-card hand for both sides via the same cards_eval do_cards uses.
    proc cards_rtp {} {
        set ev 0.0
        for {set a 2} {$a <= 14} {incr a} {
            for {set b $a} {$b <= 14} {incr b} {
                set wp [expr {($a == $b ? 1.0 : 2.0) / 169.0}]
                for {set c 2} {$c <= 14} {incr c} {
                    for {set d $c} {$d <= 14} {incr d} {
                        set wd [expr {($c == $d ? 1.0 : 2.0) / 169.0}]
                        set m [lindex [cards_eval $a $b $c $d] 0]
                        set ev [expr {$ev + $wp * $wd * $m}]
                    }
                }
            }
        }
        return $ev
    }

    ##########################################################################
    # SLOTS
    ##########################################################################
    proc do_slots {nick chan bet} {
        variable symbols
        variable payouts
        variable pair_multiplier
        variable cherry_multiplier
        variable pair_label
        variable cherry_label

        set r1 [weighted_pick $symbols]
        set r2 [weighted_pick $symbols]
        set r3 [weighted_pick $symbols]

        set reels "\002\[ $r1 | $r2 | $r3 \]\002"

        set win 0
        set label ""
        set tier "lose"

        foreach p $payouts {
            lassign $p pat lbl mult t
            if {"$r1 $r2 $r3" eq $pat} {
                set win [calc_win $bet $mult]
                set label $lbl
                set tier $t
                break
            }
        }

        if {$win == 0} {
            if {$r1 eq $r2 || $r2 eq $r3 || $r1 eq $r3} {
                set win [calc_win $bet $pair_multiplier]
                set label $pair_label
                set tier win
            } elseif {$r1 eq "CHERRY" || $r2 eq "CHERRY" || $r3 eq "CHERRY"} {
                set win [calc_win $bet $cherry_multiplier]
                set label $cherry_label
                set tier win
            }
        }

        # a "win" that returns no more than the stake isn't a win
        if {$tier eq "win" && $win <= $bet} {
            set tier [expr {$win == $bet ? "even" : "partial"}]
        }

        set net [expr {$win - $bet}]
        set newbal [add_balance $nick $net]

        if {$win == 0} {
            putserv "PRIVMSG $chan :$reels \002$nick\002 rolls up a dud. Lost [color 4 [fmt $bet]] pts. Balance: [fmt $newbal]"
            return
        }

        switch -- $tier {
            jackpot {
                putserv "PRIVMSG $chan :$reels [color 8 [bold "*** $label ***"]] \002$nick\002 wins [color 9 [fmt $win]] pts!!! Balance: [fmt $newbal]"
            }
            super {
                putserv "PRIVMSG $chan :$reels [color 7 [bold $label]] \002$nick\002 wins [color 9 [fmt $win]] pts! Balance: [fmt $newbal]"
            }
            big {
                putserv "PRIVMSG $chan :$reels [color 12 [bold $label]] \002$nick\002 wins [color 9 [fmt $win]] pts! Balance: [fmt $newbal]"
            }
            even {
                putserv "PRIVMSG $chan :$reels $label \002$nick\002 breaks even. Balance: [fmt $newbal]"
            }
            partial {
                putserv "PRIVMSG $chan :$reels $label \002$nick\002 gets back [fmt $win] of [fmt $bet] pts. Balance: [fmt $newbal]"
            }
            default {
                putserv "PRIVMSG $chan :$reels [color 3 $label] \002$nick\002 wins [fmt $win] pts. Balance: [fmt $newbal]"
            }
        }
    }

    ##########################################################################
    # CARDS - simple "beat the dealer, high card + bonuses" game
    # Deck values 2-14 (14=Ace). Player draws 2 cards vs dealer 2 cards.
    # Best 2-card poker-ish hand wins: pair > high total.
    ##########################################################################
    proc card_name {v} {
        switch -- $v {
            11 { return "J" }
            12 { return "Q" }
            13 { return "K" }
            14 { return "A" }
            default { return $v }
        }
    }

    proc draw_card {} { return [expr {[rnd 13] + 2}] }

    proc hand_score {c1 c2} {
        # returns list {rank total}: rank 2=pair 1=high card; total = tiebreak
        if {$c1 == $c2} {
            return [list 2 [expr {$c1 * 2}]]
        }
        return [list 1 [expr {$c1 + $c2}]]
    }

    # Single source of truth for a round's result: {multiplier tier text}.
    # Used by do_cards AND by cards_rtp, so the logged RTP can't drift from play.
    proc cards_eval {p1 p2 d1 d2} {
        variable cards_win_mult
        variable cards_aces_mult
        variable cards_pair_mult
        lassign [hand_score $p1 $p2] prank ptot
        lassign [hand_score $d1 $d2] drank dtot
        if {$p1 == 14 && $p2 == 14} {
            return [list $cards_aces_mult super "Pocket Aces! SUPER WIN!"]
        }
        if {$p1 == $p2 && $ptot >= 24} {
            return [list $cards_pair_mult big "High pair! BIG WIN!"]
        }
        if {$prank > $drank || ($prank == $drank && $ptot > $dtot)} {
            return [list $cards_win_mult win "You beat the dealer!"]
        }
        if {$prank == $drank && $ptot == $dtot} {
            return [list 1 push "Push - bet returned."]
        }
        return [list 0 lose "Dealer wins."]
    }

    proc do_cards {nick chan bet} {
        set p1 [draw_card]; set p2 [draw_card]
        set d1 [draw_card]; set d2 [draw_card]

        set phand "[card_name $p1] [card_name $p2]"
        set dhand "[card_name $d1] [card_name $d2]"

        lassign [cards_eval $p1 $p2 $d1 $d2] mult tier resulttxt
        set win [calc_win $bet $mult]

        if {$tier eq "win" && $win <= $bet} {
            set tier [expr {$win == $bet ? "push" : "partial"}]
        }

        set net [expr {$win - $bet}]
        set newbal [add_balance $nick $net]

        set line "\002$nick\002: \[$phand\] vs Dealer \[$dhand\] -- $resulttxt"

        switch -- $tier {
            super   { putserv "PRIVMSG $chan :$line [color 8 [bold "SUPER WIN"]] [signed $net] pts. Balance: [fmt $newbal]" }
            big     { putserv "PRIVMSG $chan :$line [color 12 [bold "BIG WIN"]] [signed $net] pts. Balance: [fmt $newbal]" }
            win     { putserv "PRIVMSG $chan :$line [color 3 "Win"] [signed $net] pts. Balance: [fmt $newbal]" }
            push    { putserv "PRIVMSG $chan :$line Balance: [fmt $newbal]" }
            partial { putserv "PRIVMSG $chan :$line [signed $net] pts. Balance: [fmt $newbal]" }
            default { putserv "PRIVMSG $chan :$line [color 4 "Lost"] [fmt $bet] pts. Balance: [fmt $newbal]" }
        }
    }

    ##########################################################################
    # VALIDATION WRAPPER  ($bet must already be a parse_amount result)
    ##########################################################################
    proc validate_bet {nick bet} {
        variable min_bet
        variable max_bet
        if {$bet < 1} {
            return "Bet must be a positive whole number."
        }
        if {$bet < $min_bet} {
            return "Minimum bet is [fmt $min_bet] points."
        }
        if {$bet > $max_bet} {
            return "Maximum bet is [fmt $max_bet] points."
        }
        set bal [get_balance $nick]
        if {$bet > $bal} {
            return "You only have [fmt $bal] points."
        }
        return ""
    }

    ##########################################################################
    # PUBLIC COMMAND BINDS
    ##########################################################################
    proc pub_slots {nick uhost hand chan text} {
        variable slots_ok
        if {![channel_enabled $chan]} { return }
        if {![db_ready $nick]} { return }
        if {!$slots_ok} {
            reply_err $nick "slots are switched off: the slot config is invalid (see the bot's log)."
            return
        }
        set cd [on_cooldown $nick]
        if {$cd > 0} {
            warn_cooldown $nick $chan $cd
            return
        }
        set raw [lindex [words $text] 0]
        if {$raw eq ""} {
            reply_err $nick "Usage: !slots <bet>  (balance: [fmt [get_balance $nick]])"
            return
        }
        set bet [parse_amount $raw]
        set err [validate_bet $nick $bet]
        if {$err ne ""} {
            reply_err $nick $err
            return
        }
        mark_played $nick
        do_slots $nick $chan $bet
    }

    proc pub_cards {nick uhost hand chan text} {
        variable cards_ok
        if {![channel_enabled $chan]} { return }
        if {![db_ready $nick]} { return }
        if {!$cards_ok} {
            reply_err $nick "cards are switched off: the cards config is invalid (see the bot's log)."
            return
        }
        set cd [on_cooldown $nick]
        if {$cd > 0} {
            warn_cooldown $nick $chan $cd
            return
        }
        set raw [lindex [words $text] 0]
        if {$raw eq ""} {
            reply_err $nick "Usage: !cards <bet>  (balance: [fmt [get_balance $nick]])"
            return
        }
        set bet [parse_amount $raw]
        set err [validate_bet $nick $bet]
        if {$err ne ""} {
            reply_err $nick $err
            return
        }
        mark_played $nick
        do_cards $nick $chan $bet
    }

    # "!cards" is also cribbage.tcl's alias for !hand, and Eggdrop keeps only ONE
    # pub bind per command, so whichever script loaded last took it from the
    # other. Bound as a stackable pubm instead; a bare "!cards" from someone
    # seated in a cribbage game is theirs, not a casino usage error.
    proc pubm_cards {nick uhost hand chan text} {
        if {![regexp -nocase {^\s*!cards(?:\s+(.*))?$} $text -> arg]} { return 0 }
        if {[string trim $arg] eq "" && [llength [info commands ::cribbage::games_of]]
                && ![catch {::cribbage::games_of $nick} g] && [llength $g]} { return 0 }
        pub_cards $nick $uhost $hand $chan $arg
        return 0
    }

    proc pub_points {nick uhost hand chan text} {
        variable info_cooldown
        if {![channel_enabled $chan]} { return }
        if {[rate_limited points $nick $info_cooldown] > 0} { return }
        # first word only, control-stripped, capped: no flood/CTCP relay
        set who [lindex [words [string trim $text]] 0]
        if {$who eq ""} { set who $nick }
        set who [clean_text $who 32]
        if {$who eq ""} { set who $nick }
        putserv "PRIVMSG $chan :\002$who\002 has [fmt [get_balance $who]] points."
    }

    proc pub_give {nick uhost hand chan text} {
        variable give_cooldown
        variable give_keep_start
        variable start_balance
        if {![channel_enabled $chan]} { return }
        if {![db_ready $nick]} { return }
        set rem [rate_limited give $nick $give_cooldown]
        if {$rem > 0} {
            warn_cooldown $nick $chan $rem
            return
        }
        set parts  [words [string trim $text]]
        set target [lindex $parts 0]
        set raw    [lindex $parts 1]
        if {$target eq "" || $raw eq ""} {
            reply_err $nick "Usage: !give <nick> <amount>"
            return
        }
        # sanitise before the target appears in any reply
        set target [clean_text $target 32]
        if {$target eq ""} {
            reply_err $nick "Usage: !give <nick> <amount>"
            return
        }
        if {[string tolower $target] eq [string tolower $nick]} {
            reply_err $nick "you can't give points to yourself."
            return
        }
        if {[isbotnick $target]} {
            reply_err $nick "you can't give points to the bot."
            return
        }
        # recipient must actually be here (narrows -- does not eliminate --
        # stashing points under a name that someone else can claim later)
        if {![onchan $target $chan]} {
            reply_err $nick "$target isn't on $chan right now."
            return
        }
        set amt [parse_amount $raw]
        if {$amt < 1} {
            reply_err $nick "Amount must be a positive whole number."
            return
        }
        set bal [get_balance $nick]
        if {$amt > $bal} {
            reply_err $nick "you only have [fmt $bal] points."
            return
        }
        # A fresh nick is credited start_balance without any identity check, so
        # without this rule N throw-away nicks could funnel N x start_balance
        # into one account via !give. Only points won/earned above the starting
        # grant can be given away.
        if {$give_keep_start} {
            set start [norm_amt $start_balance]
            set spendable [expr {max($bal - $start, 0)}]
            if {$amt > $spendable} {
                reply_err $nick "the first [fmt $start] points are non-transferable -- you can give away at most [fmt $spendable] right now."
                return
            }
        }
        add_balance $nick [expr {-$amt}]
        add_balance $target $amt
        putserv "PRIVMSG $chan :\002$nick\002 gave [fmt $amt] points to \002$target\002."
    }

    proc pub_top10 {nick uhost hand chan text} {
        variable balances
        variable info_cooldown
        if {![channel_enabled $chan]} { return }
        if {[rate_limited top10 $nick $info_cooldown] > 0} { return }
        set lst {}
        foreach n [array names balances] {
            lappend lst [list $n $balances($n)]
        }
        set lst [lsort -integer -decreasing -index 1 $lst]
        set out "Top players: "
        set i 0
        foreach entry $lst {
            if {$i >= 10} { break }
            set frag "#[expr {$i + 1}] [clean_text [lindex $entry 0] 32] ([fmt [lindex $entry 1]])  "
            # stay well under the ~512-byte IRC line limit
            if {[string length $out] + [string length $frag] > 400} { break }
            incr i
            append out $frag
        }
        if {$i == 0} { set out "No players yet." }
        putserv "PRIVMSG $chan :$out"
    }

    # One proc / one switch so each topic's text lives in exactly one place.
    # All notices at low priority, and throttled per nick by pub_help.
    proc cmd_help {nick {topic ""}} {
        variable min_bet
        variable max_bet
        variable max_balance
        variable start_balance
        variable cooldown
        variable give_cooldown
        variable give_keep_start
        variable chatpay
        variable chatpay_cap
        variable payouts
        variable pair_multiplier
        variable cherry_multiplier
        variable cards_win_mult
        variable cards_aces_mult
        variable cards_pair_mult
        set topic [string tolower [clean_text [string trim $topic] 32]]
        set start [fmt [norm_amt $start_balance]]
        switch -- $topic {
            slots {
                set tiers {}
                foreach p $payouts { lappend tiers "[lindex $p 0] = [lindex $p 2]x" }
                puthelp "NOTICE $nick :!slots <bet> -- spin the machine. Three of a kind: [join $tiers {, }]."
                puthelp "NOTICE $nick :Any two matching pay ${pair_multiplier}x your bet and a lone cherry pays ${cherry_multiplier}x (below 1x means a partial refund, not a profit). Bets are [fmt $min_bet]-[fmt $max_bet] points, ${cooldown}s between plays."
            }
            cards {
                puthelp "NOTICE $nick :!cards <bet> -- you and the dealer each draw 2 cards. A pair beats a high card; the higher total breaks ties."
                puthelp "NOTICE $nick :Pocket Aces pays ${cards_aces_mult}x, a pair of Queens or better pays ${cards_pair_mult}x (whatever the dealer holds), any other win pays ${cards_win_mult}x, and a tie (push) returns your bet. Bets are [fmt $min_bet]-[fmt $max_bet] points, ${cooldown}s between plays."
            }
            give {
                set extra ""
                if {$give_keep_start} { set extra " The first $start points you start with can't be given away -- only points you've won or earned above that." }
                puthelp "NOTICE $nick :!give <nick> <amount> -- transfer points to another player. They must currently be on the channel; you can't give to yourself or the bot. ${give_cooldown}s between gives.$extra"
            }
            points - balance {
                puthelp "NOTICE $nick :!points \[nick\] -- check your balance, or someone else's. New players start with $start points; balances top out at [fmt $max_balance]."
            }
            top10 - top - leaderboard {
                puthelp "NOTICE $nick :!top10 -- the 10 richest players by points."
            }
            chatpay - chat {
                if {$chatpay > 0} {
                    if {$chatpay_cap > 0} {
                        puthelp "NOTICE $nick :You earn [fmt $chatpay] point(s) per line you say here, up to [fmt $chatpay_cap] per minute."
                    } else {
                        puthelp "NOTICE $nick :You earn [fmt $chatpay] point(s) per line you say here (no per-minute cap)."
                    }
                } else {
                    puthelp "NOTICE $nick :Passive points-for-chatting isn't turned on here."
                }
            }
            casino - enable - disable - active - admin {
                puthelp "NOTICE $nick :!casino enable|disable|active \[#channel|default|*\] -- a channel op can turn the casino on/off for the channel they're in; only a bot master can target another channel, the global default, or every channel (*). \"active\" (anyone) reports the state of this channel; with no target it applies to the channel you're in."
            }
            default {
                puthelp "NOTICE $nick :Casino commands: !slots <bet> | !cards <bet> | !points \[nick\] | !give <nick> <amount> | !top10 | !casino enable|disable|active | !casinohelp \[topic\]"
                puthelp "NOTICE $nick :Bets are [fmt $min_bet]-[fmt $max_bet] points, with ${cooldown}s between plays. New players start with $start points."
                puthelp "NOTICE $nick :For details on any of these: !casinohelp \[slots|cards|give|points|top10|chatpay|casino\]"
            }
        }
    }

    proc pub_help {nick uhost hand chan text} {
        variable info_cooldown
        if {[rate_limited help $nick $info_cooldown] > 0} { return }
        cmd_help $nick [string trim $text]
    }

    ##########################################################################
    # PER-CHANNEL ON/OFF CONTROL
    ##########################################################################
    # !casino enable|disable|active [#channel|default|*]
    #   active           - read-only; anyone; own channel, or another channel
    #                      the bot is on. "*" (list every channel) is master-only
    #                      so secret-channel names aren't disclosed.
    #   enable|disable   - a channel op may change ONLY the channel they issue
    #                      it in. Another channel, "default" and "*" are bot-
    #                      master only: an op in #a must not be able to switch
    #                      the casino off in #b or everywhere.
    # Never gated by channel_enabled, so a disabled channel can always re-enable.
    proc chan_toggle {nick uhost hand chan sub target} {
        variable enabled_default
        variable enabled_bychan
        variable channelsfile

        set target  [clean_text [string trim $target] 64]
        set ltarget [string tolower $target]
        set lchan   [string tolower $chan]
        set master  [ismaster $hand]

        if {$sub eq "active"} {
            if {$target eq "*"} {
                if {!$master} {
                    reply_err $nick "only a bot master can list every channel."
                    return
                }
                foreach c [channels] {
                    puthelp "NOTICE $nick :[string tolower $c]: [expr {[channel_enabled $c] ? {enabled} : {disabled}}]"
                }
            } elseif {$ltarget eq "default"} {
                puthelp "NOTICE $nick :casino's default state is currently [expr {$enabled_default ? {enabled} : {disabled}}] (used by any channel without its own override)."
            } elseif {$target eq "" || $ltarget eq $lchan} {
                puthelp "NOTICE $nick :casino is currently [expr {[channel_enabled $chan] ? {enabled} : {disabled}}] in $chan."
            } elseif {[validchan $target]} {
                puthelp "NOTICE $nick :casino is currently [expr {[channel_enabled $target] ? {enabled} : {disabled}}] in $target."
            } else {
                reply_err $nick "I'm not on $target."
            }
            return
        }

        set own [expr {$target eq "" || $ltarget eq $lchan}]
        if {$own} {
            if {![isadmin $nick $hand $chan]} {
                reply_err $nick "you must be a channel op (or bot master) to $sub casino."
                return
            }
            set target  $chan
            set ltarget $lchan
        } else {
            if {!$master} {
                reply_err $nick "only a bot master can $sub casino for another channel, the default, or every channel."
                return
            }
            if {$target ne "*" && $ltarget ne "default" && ![validchan $target]} {
                reply_err $nick "I'm not on $target."
                return
            }
        }

        set val   [expr {$sub eq "enable" ? 1 : 0}]
        set state [expr {$val ? {enabled} : {disabled}}]
        set who   "[clean_text $nick 32]![clean_text $uhost 128]"

        if {$ltarget eq "default"} {
            set enabled_default $val
            set saved [save_channels]
            putlog "casino.tcl: default state changed to \"$state\" by $who"
            set msg "casino default state set to $state (used by any channel without its own override)."
        } elseif {$target eq "*"} {
            foreach c [channels] { set enabled_bychan([string tolower $c]) $val }
            set saved [save_channels]
            putlog "casino.tcl: state for every channel changed to \"$state\" by $who"
            set msg "casino $state on every channel I'm currently on."
        } else {
            set enabled_bychan($ltarget) $val
            set saved [save_channels]
            putlog "casino.tcl: state for $target changed to \"$state\" by $who"
            set msg "casino $state on $target."
        }
        if {!$saved} {
            append msg " (warning: couldn't write $channelsfile -- the change is in memory only; see the bot's log)"
        }
        puthelp "NOTICE $nick :$msg"
    }

    proc pub_casino {nick uhost hand chan text} {
        variable info_cooldown
        if {[rate_limited casino $nick $info_cooldown] > 0} { return }
        set args [words [string trim $text]]
        set sub  [string tolower [lindex $args 0]]
        switch -- $sub {
            enable - disable - active {
                chan_toggle $nick $uhost $hand $chan $sub [lindex $args 1]
            }
            default {
                reply_err $nick "Usage: !casino enable|disable|active \[#channel|default|*\]"
            }
        }
    }

    ##########################################################################
    # OPTIONAL: passive points for chatting
    ##########################################################################
    proc pub_chat_earn {nick uhost hand chan text} {
        variable chatpay
        variable chatpay_cap
        variable chat_earn
        variable db_locked
        if {$chatpay <= 0 || $db_locked} { return }
        if {![channel_enabled $chan]} { return }
        if {$chatpay_cap <= 0} {
            # no cap configured -- unlimited (farmable by flooding; set a cap)
            add_balance $nick $chatpay
            return
        }
        # per-nick, per-minute bucket
        set key [string tolower $nick]
        set curmin [expr {[clock seconds] / 60}]
        if {![info exists chat_earn($key)] || [lindex $chat_earn($key) 0] != $curmin} {
            set chat_earn($key) [list $curmin 0]
        }
        set earned [lindex $chat_earn($key) 1]
        if {$earned >= $chatpay_cap} { return }
        set award $chatpay
        if {$earned + $award > $chatpay_cap} { set award [expr {$chatpay_cap - $earned}] }
        set chat_earn($key) [list $curmin [expr {$earned + $award}]]
        add_balance $nick $award
    }

    ##########################################################################
    # INIT
    ##########################################################################
    # Range-check every knob before anything uses it. A bad timer interval
    # would be a zero-delay self-rescheduling timer (a hung bot); bad game
    # tables would throw mid-command.
    if {![string is wideinteger -strict $max_balance] || $max_balance < 1000} {
        putlog "casino.tcl: max_balance must be a whole number >= 1000; using 1000000000000."
        set max_balance 1000000000000
    }
    if {![string is integer -strict $save_interval] || $save_interval < 5} {
        putlog "casino.tcl: save_interval must be an integer >= 5; using 60."
        set save_interval 60
    }
    if {![string is integer -strict $cooldown] || $cooldown < 0} {
        putlog "casino.tcl: cooldown must be a non-negative integer; using 5."
        set cooldown 5
    }
    if {![string is integer -strict $info_cooldown] || $info_cooldown < 0} {
        putlog "casino.tcl: info_cooldown must be a non-negative integer; using 3."
        set info_cooldown 3
    }
    if {![string is integer -strict $give_cooldown] || $give_cooldown < 0} {
        putlog "casino.tcl: give_cooldown must be a non-negative integer; using 10."
        set give_cooldown 10
    }
    if {![string is boolean -strict $give_keep_start]} { set give_keep_start 1 }
    set give_keep_start [expr {$give_keep_start ? 1 : 0}]

    set start_balance [norm_amt $start_balance]
    set min_bet [norm_amt $min_bet]
    set max_bet [norm_amt $max_bet]
    if {$min_bet < 1} { set min_bet 1 }
    if {$max_bet < $min_bet} {
        putlog "casino.tcl: max_bet ([fmt $max_bet]) is below min_bet ([fmt $min_bet]); raising max_bet to match."
        set max_bet $min_bet
    }
    set chatpay     [norm_amt $chatpay]
    set chatpay_cap [norm_amt $chatpay_cap]
    if {$chatpay > 0 && $chatpay_cap <= 0} {
        putlog "casino.tcl: WARNING chatpay is on with no chatpay_cap -- anyone can farm unlimited points by flooding. Set chatpay_cap."
    }
    if {$floodnotice_method ni {notice channel private off}} {
        putlog "casino.tcl: floodnotice_method \"$floodnotice_method\" not recognized (expected notice|channel|private|off); using \"notice\"."
        set floodnotice_method "notice"
    }
    set pair_label   [clean_text $pair_label 40]
    set cherry_label [clean_text $cherry_label 40]

    set msg [check_slots_config]
    if {$msg ne ""} {
        putlog "casino.tcl: slots DISABLED -- $msg."
        set slots_ok 0
    } else {
        set slots_ok 1
        # The check accepts any whitespace between the 3 symbols, but play
        # compares the pattern as an exact string: "7  7 7" passed the check
        # and then never paid. Normalise to single spaces.
        set payouts [lmap p $payouts { lreplace $p 0 0 [join [words [lindex $p 0]] " "] }]
    }
    set msg [check_cards_config]
    if {$msg ne ""} {
        putlog "casino.tcl: cards DISABLED -- $msg."
        set cards_ok 0
    } else {
        set cards_ok 1
    }
    # Report the house edge so a config that hands out free points is obvious.
    foreach {game ok proc_} {slots slots_ok slots_rtp cards cards_ok cards_rtp} {
        if {[set $ok]} {
            set rtp [$proc_]
            if {$rtp >= 1.0} {
                putlog [format "casino.tcl: WARNING %s returns %.1f%% of every point bet -- players profit on average, the economy will inflate." $game [expr {$rtp * 100}]]
            } else {
                putlog [format "casino.tcl: %s theoretical return-to-player %.1f%%." $game [expr {$rtp * 100}]]
            }
        }
    }
    unset -nocomplain game ok proc_ rtp msg

    # A re-source must not roll the economy back to the last flush: flush
    # pending changes first, and if that FAILS keep memory rather than
    # reloading stale data from disk over it.
    set flush_ok 1
    if {$dirty} { set flush_ok [flush_db 1] }
    if {$flush_ok} {
        load_db
    } else {
        putlog "casino.tcl: could not flush pending balances before re-source; keeping the in-memory economy."
    }
    unset flush_ok

    # Same for the channel toggles: an unsaved change beats the stale file.
    set chan_ok 1
    if {$chan_dirty} { set chan_ok [save_channels] }
    if {$chan_ok} {
        load_channels
    } else {
        putlog "casino.tcl: unsaved channel on/off changes could not be written; keeping them in memory."
    }
    unset chan_ok

    # --- rehash-safe bind helper -------------------------------------------
    proc safe_bind {type flags mask proc} {
        catch {unbind $type $flags $mask $proc}
        bind $type $flags $mask $proc
    }

    safe_bind pub - "!slots"      casino::pub_slots
    catch {unbind pub - "!cards" casino::pub_cards}
    safe_bind pubm - "% !cards*"  casino::pubm_cards
    safe_bind pub - "!points"     casino::pub_points
    safe_bind pub - "!give"       casino::pub_give
    safe_bind pub - "!top10"      casino::pub_top10
    safe_bind pub - "!casinohelp" casino::pub_help
    safe_bind pub - "!casino"     casino::pub_casino

    # Some command-prefix configurations strip the leading !; accept the bare
    # form of the help command too.
    safe_bind pub - "casinohelp" casino::pub_help

    # Balance writes are batched, so flush on the way out: before a rehash,
    # restart or .die (up to save_interval seconds of play used to be lost on
    # .die), on the fatal signals, and whenever eggdrop saves its userfile.
    foreach casino_ev {prerehash prerestart die sigterm sigquit sighup sigill save} {
        safe_bind evnt - $casino_ev casino::evnt_flush
    }
    unset casino_ev

    # chat-earn handler: always unbind first, re-add only if enabled, so
    # repeated rehashes can't stack duplicate (compounding) payouts.
    catch {unbind pubm - "*" casino::pub_chat_earn}
    if {$chatpay > 0} {
        bind pubm - "*" casino::pub_chat_earn
    }

    # Prune timer: keep a live one. Re-arming it on every load reset the hour,
    # so a bot rehashed more often than hourly never pruned at all and the
    # cooldown arrays grew without bound. Save timer: restarted so a changed
    # save_interval applies (the old one is killed first, so no copies stack).
    if {$prune_timer_id eq "" || [lsearch -exact -index 2 [utimers] $prune_timer_id] < 0} {
        set prune_timer_id [utimer 3600 casino::prune_last_play]
    }

    if {$save_timer_id ne ""} {
        catch {killutimer $save_timer_id}
    }
    set save_timer_id [utimer $save_interval casino::save_timer]

    putlog "casino.tcl loaded: slots + cards casino game ready."
}
