# Copyright (C) 2026 Eggdrop Scripts Project
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

# =====================================================================
#  dalnet.tcl
#  ChanServ / NickServ / MemoServ help script for the DALnet network
#  For Eggdrop 1.6.x / 1.8.x / 1.9.x  (TCL)
# ---------------------------------------------------------------------
#  Answers come from a LOCAL FILE (dalnet_help.db), not from the real
#  services. The bot does NOT /msg NickServ / ChanServ / MemoServ to get
#  help text -- it reads everything from the file on the bot's machine.
#
#  Public triggers (say them in-channel):
#     !dalhelp                -> top-level menu: the 3 services + how to use them
#     !cshelp                 -> ChanServ overview (no argument)
#     !nshelp                 -> NickServ overview (no argument)
#     !mshelp                 -> MemoServ overview (no argument)
#
#  With an argument, the bot looks the command up in the file:
#     !nshelp register        -> the stored REGISTER help
#     !cshelp set mlock       -> the stored SET MLOCK help (multi-word ok)
#     !mshelp send            -> the stored SEND help
#
#  Send help TO another user (always delivered to them as a private
#  NOTICE, whatever the OUTPUT mode below says):
#     !csend <nick> <command> -> send ChanServ help for <command> to <nick>
#     !nsend <nick> <command> -> send NickServ help for <command> to <nick>
#     !msend <nick> <command> -> send MemoServ help for <command> to <nick>
#     e.g.  !csend alice register   sends the ChanServ REGISTER help to alice.
#   The target must be in the channel by default (see sendrequireonchan) so
#   the bot can't be turned into a tool for notice-spamming arbitrary users.
#
#     !reloadhelp             -> re-read the help file after you edit it
#                                (or use .rehash to reload the whole bot)
#
#  CHANNELS:
#     The bot only answers in the channels listed in allowed_chans (see
#     CONFIG below) -- edit that list and reload/rehash to change it. This
#     is a hardcoded, owner-edited list; there is no public IRC command to
#     turn the bot on or off in a channel.
#
#  PERMISSIONS -- TWO tiers (see CONFIG):
#     $flags       gates the read-only help commands: !dalhelp, !cshelp,
#                  !nshelp, !mshelp.
#                    "-" -> anyone may ask for help   (default)
#                    "o" -> ops only
#     $adminflags  gates the commands that act rather than answer:
#                  !reloadhelp (reads a file off disk) and !csend/!nsend/
#                  !msend (aim output at a third party). Defaults to "o"
#                  and may not be set open.
#   These were one setting until now, so the documented-open flags "-"
#   also handed every channel visitor the reload command and the ability
#   to make the bot notice arbitrary users.
#   NOTE an Eggdrop bind flag only ever checks the USERFILE, so plain
#   "bind pub o" ignores an @ op with no .adduser entry. The admin tier is
#   therefore enforced inside the handlers (dalhelp::adminok), which
#   accepts either the userfile +o flag or -- when adminallowchanop is 1,
#   the default -- live @ status on the channel. Denial is silent.
#
#  On top of $flags: if  requireuserlist  is on (off in the shipped CONFIG), the bot only
#  answers callers it can match to a userlist entry (added with .adduser).
#  An unrecognised caller gets NO reply at all -- not even an error -- the
#  bot simply stays silent.
#
#  OUTPUT MODE (see CONFIG) -- ONE setting for EVERY reply the bot makes:
#     notice   -> NOTICE to the user      (keeps the channel clean)
#     msg      -> private /msg to the user
#     channel  -> dumped into the channel
#   This covers help text AND every confirmation, usage/error message, and
#   cooldown warning -- there's a single unified reply path, not separate
#   hardcoded notices/msgs per command.
#
#  SECURITY / HARDENING (see notes inline):
#   * Every outbound line is sanitised (all C0 control bytes removed --
#     not just NUL/CR/LF, also CTCP/colour/reset codes a topic argument
#     could carry) and length-capped, and every message target is
#     stripped of controls, spaces,
#     AND commas (the IRC target separator, so a "nick" argument can't
#     smuggle a second target/channel), so nothing a user types can inject
#     a second IRC command or an over-length line. Enforced at one choke
#     point (send1 / irctarget).
#   * Output volume is bounded: a max number of lines per response plus
#     a global in-flight cap, so the bot can't be made to stack unbounded
#     'after' timers even if the per-user cooldown is disabled.
#   * Rate limiting is configurable per USER, per COMMAND, or BOTH.
#     ratelimitmode may be "user", "command", "both", or "off". "user"
#     gives each caller one shared bucket across all commands; "command"
#     gives each trigger its own bucket shared by all callers; "both"
#     requires both buckets to be clear. ratelimitwaits can override the
#     wait for individual commands.
#   * An optional GLOBAL cooldown (allcmdwait) can still be layered on top
#     when you want a bot-wide floor between any two commands.
#   * !csend/!nsend/!msend use the same limiter as every other command.
#   * The help file is opened as a plain file only (pipe-style paths are
#     refused) and is size-capped on load.
#   * The optional live-service fallback is OFF by default; when on, it
#     only relays sanitised, length-capped replies, accepts them only when
#     addressed privately to the bot, and is pinned to the services' host
#     (svchost, default *.dal.net) so a spoofed service nick is ignored.
#
#  FORMATTING:
#     * Any ALL-CAPS word or run of ALL-CAPS words in a line -- e.g.
#       REGISTER, NICKSERV, SET OPTIONS, FULL DOCS -- is automatically
#       wrapped in IRC bold. This happens once, centrally, in
#       sanitize/boldcaps, so it applies to every reply the bot sends
#       (help text from the .db file AND generated messages), not just
#       specific commands. Write the wording you want bold in ALL CAPS
#       in dalnet_help.db and it will render bold on IRC automatically.
#
#  WEB LINKS (see CONFIG -> weburl / svcurl / svcurl2):
#     * !dalhelp prints the DALnet services page:
#           https://www.dal.net/services/
#     * Every ChanServ / NickServ / MemoServ reply ends with a link to
#       that service's full command reference:
#           https://www.dal.net/services/servdetail.php?type=chanserv
#           https://www.dal.net/services/servdetail.php?type=nickserv
#           https://www.dal.net/services/servdetail.php?type=memoserv
#     * ChanServ replies also print the channel-flags docs:
#           https://docs.dal.net/docs/chanflags.html
#     * Every command reply also prints the modes docs:
#           https://docs.dal.net/docs/modes.html
#     Set  showurl 0  to turn all of this off.
#
#  INSTALL:
#     1. Copy these files into your eggdrop scripts/ directory:
#           scripts/dalnet.tcl
#           scripts/dalnet_help.db
#     2. In eggdrop.conf:
#           source scripts/dalnet.tcl
#     3. .rehash   (or restart the bot)
#     If you keep the .db somewhere else, change "helpfile" below.
# =====================================================================

# saved data lives in <eggdrop>/data, see datadir.tcl
source [file join [file dirname [file normalize [info script]]] datadir.tcl]
namespace eval dalhelp {

    # -----------------------------------------------------------------
    # CONFIG
    # -----------------------------------------------------------------
    # NOTE on `set` vs `variable` below: every knob in this block is
    # meant to be changed by editing this file and running .rehash (no
    # runtime command touches most of them). Plain `set` applies the
    # current literal on the initial load and on every rehash. The live
    # state further down (pending, userlast, inflight, cleanup_timer, ...)
    # is the opposite: it must survive a rehash, so it is declared with a
    # bare `variable` plus an existence guard. The config arrays (svcurl,
    # svcurl2, ratelimitwaits) are cleared before being filled, so an
    # entry deleted here is really gone after a rehash. `flags` keeps a
    # bare `variable flags` before its `set`: see its own comment below.

    # Path to the help database, relative to the eggdrop's own directory
    # (or an absolute path). This is the file the bot reads answers from.
    # For safety it is opened as a plain file: a value beginning with "|"
    # (which Tcl's open would run as a command) is refused.
    set helpfile  [file join [::datadir::dir dalnet scripts/dalnet_help.db] dalnet_help.db]
    set maxfilesize 1048576  ;# refuse to load a help file larger than this (bytes)

    set output    "notice"  ;# where EVERY reply goes: notice | msg | channel
                                  ;# (help text, confirmations, errors, and
                                  ;# cooldown warnings all use this ONE setting
                                  ;# -- there is no separate per-command mode)
    set notifychan 0         ;# if replies are private, drop a 1-line note in-channel

    # --- WHO MAY USE THE BOT ------------------------------------------
    # There are TWO tiers.
    #
    # $flags gates the READ-ONLY help commands -- !dalhelp, !cshelp,
    # !nshelp, !mshelp. These only print text from the local help file, so
    # leaving them open is the normal setup for a help bot.
    #   flags "-" = anyone may ask for help   (default)
    #   flags "o" = ops only
    # Anything else is invalid and is forced back to "o" (safe default) at
    # load time -- see the check further down.
    #
    # `flags` needs an explicit bare `variable flags` declaration BEFORE
    # its `set`, unlike every other knob in this block: a global Tcl
    # variable literally named `flags` already exists in this bot's
    # interpreter (set by something loaded earlier -- eggdrop core or a
    # module, not a script). Without `variable flags` first, Tcl's
    # namespace-eval variable resolution finds that pre-existing GLOBAL
    # `::flags` before it will create a fresh `::dalhelp::flags`, so a
    # bare `set flags "-"` would silently overwrite the global instead of
    # ever creating `::dalhelp::flags` -- the same crash class fixed in
    # every one of the "!<os>help" sibling scripts (debhelp.tcl,
    # linuxhelp.tcl, etc.) this way. `variable flags` binds the name to
    # this namespace FIRST, so the `set` on the next line lands in
    # `::dalhelp::flags` as intended, and (unlike a combined `variable
    # flags "-"`) still picks up an edited value on every rehash.
    variable flags
    set flags "-"

    # $adminflags gates the commands that DO something rather than just
    # answer: !reloadhelp (re-reads a file off disk) and !csend/!nsend/
    # !msend (aim output at a third party). These were previously covered
    # by $flags alone, which meant a config running the documented-open
    # flags "-" handed every channel visitor the reload command and the
    # ability to have the bot notice arbitrary users on their behalf.
    #
    # IMPORTANT -- what "o" actually means here: Eggdrop bind flags are
    # matched against the USERFILE, not against live IRC modes. A caller
    # matches "o" only if they have the +o flag on their userlist entry
    # (global, or on this channel). Somebody holding @ in the channel with
    # no .adduser entry does NOT match, and the usual symptom is "I'm an
    # op and the bot ignores me". Set adminallowchanop below if you want
    # live @ status to count as well.
    set adminflags "o"

    # Accept live channel-operator status as an alternative to the
    # userfile flag above.
    #   1 = a caller who is @ on this channel counts as an admin (default;
    #       matches what most people mean by "op only")
    #   0 = the userfile flag is the only way in (stricter -- a hostile
    #       user who gets opped cannot reach these commands)
    set adminallowchanop 1

    # Require the caller to be a KNOWN userlist entry (added with .adduser /
    # matched by host) before the bot will respond at all, on top of $flags.
    # If the bot can't match the caller to a userlist entry it stays
    # completely silent -- no reply, no error.
    #   1 = only known/listed users get a response   (recommended)
    #   0 = any user allowed in by $flags gets a response
    set requireuserlist 0

    # Whether the TARGET of !csend/!nsend/!msend must be in the channel the
    # command was used in. This is about who the command may be aimed AT,
    # not who may run it (that's $flags), so it stays a separate setting.
    # These commands aim output at a THIRD party, so the default is strict --
    # left open it could be abused to notice-bomb arbitrary users.
    #   1 = target must be on the channel   (recommended)
    #   0 = may target any nick
    set sendrequireonchan 1

    # The only channels the bot will respond in (case-insensitive; see
    # dalhelp::chan_allowed). A query/PM/DCC call (chan eq "") always
    # passes -- this list only restricts CHANNELS. Edit this to your
    # actual channels before loading the script.
    set allowed_chans {#debian #yourchannel #mafia #yourchannel2}

    set linedelay 400        ;# ms between lines (avoids flooding off the server)
    set sendcmd   "putserv"  ;# "putserv" (queued) or "puthelp" (low prio)
    set showheader 0         ;# bold header line before each entry

    # --- DALnet web links (printed together with the help text) ------
    # showurl 1 = append the relevant dal.net link(s) to help output.
    #         0 = never print any link.
    set showurl 0
    # Shown by !dalhelp (the top-level services menu).
    set weburl ""
    # Appended to the END of every reply for the matching service, so a
    # user always finishes a help request with a link to the full docs.
    variable svcurl
    array unset svcurl
    array set svcurl {
        nickserv "https://www.dal.net/services/servdetail.php?type=nickserv"
        chanserv "https://www.dal.net/services/servdetail.php?type=chanserv"
        memoserv "https://www.dal.net/services/servdetail.php?type=memoserv"
    }
    # Extra reference link(s) for a specific service. ChanServ also
    # points at the channel-flags documentation.
    variable svcurl2
    array unset svcurl2
    array set svcurl2 {
        chanserv "https://docs.dal.net/docs/chanflags.html"
    }
    # A general reference link appended to EVERY command reply, for all
    # three services (channel/user mode documentation).
    set refurl "https://docs.dal.net/docs/modes.html"

    # --- output limits (anti-flood / anti-injection) -----------------
    set maxline   400        ;# hard cap on any single outbound line (bytes)
    set maxout    30         ;# max lines emitted per single response
    set maxinflight 150      ;# global cap on queued (scheduled) output lines
    variable inflight             ;# live counter of scheduled-but-unsent lines
    if {![info exists inflight]} { set inflight 0 }

    # --- optional live fallback (OFF by default) ---------------------
    # If a topic is NOT in the help file and you set this to 1, the bot
    # will (only then) ask the REAL service and relay its reply. Left at
    # 0, the bot never messages the services -- it just says it has no
    # stored help for that topic. Turn this on only if you want a
    # live-lookup safety net for commands you haven't added to the file.
    set fallback_service 0

    # relay settings (used ONLY when fallback_service is 1)
    set relaywindow 20       ;# seconds to keep relaying a service's reply
    set svcnicks {nickserv chanserv memoserv}
    # Require a relayed service reply to actually come from DALnet's services
    # host. This matters ONLY when fallback_service is 1: without it, any user
    # who grabs the nick "nickserv"/"chanserv"/"memoserv" during the ~20s relay
    # window could have arbitrary text relayed to the requester -- a phishing /
    # spam vector. Pinned to *.dal.net by default so a spoofed nick coming from
    # a normal user host is ignored (it fails safe: a wrong host just means no
    # relay). Set "" only if you truly want to trust the nick alone, or change
    # it if your services announce a different host.
    set svchost  "*.dal.net"
    set svcgap    2          ;# min seconds between two outbound service queries
    set maxrelay  40         ;# max lines relayed per fallback request
    variable pending
    if {![array exists pending]} { array set pending {} }
    variable lastask
    if {![info exists lastask]} { set lastask 0 }

    # --- abuse protection --------------------------------------------
    # Main limiter: off | user | command | both.
    # user = one bucket per caller; command = one bucket per trigger;
    # both = both buckets must be clear.
    set ratelimitmode "both"
    set ratelimitwait 15
    variable ratelimitwaits
    array unset ratelimitwaits
    array set ratelimitwaits {
        !csend 15
        !nsend 15
        !msend 15
    }
    variable userlast
    variable commandlast
    variable userwarnlast
    variable commandwarnlast
    if {![array exists userlast]}        { array set userlast {} }
    if {![array exists commandlast]}     { array set commandlast {} }
    if {![array exists userwarnlast]}    { array set userwarnlast {} }
    if {![array exists commandwarnlast]} { array set commandwarnlast {} }

    # Optional bot-wide floor between any two commands. 0 disables it.
    set allcmdwait 0
    variable alllast
    variable allwarnlast
    if {![info exists alllast]}     { set alllast 0 }
    if {![info exists allwarnlast]} { set allwarnlast 0 }

    # -----------------------------------------------------------------
    # HELP DATABASE (loaded from $helpfile)
    # -----------------------------------------------------------------
    variable help          ;# help(<key>) -> list of body lines
    array set help {}
    variable helpindex     ;# helpindex(<service>) -> ordered list of subcommands
    array set helpindex {}

    # -----------------------------------------------------------------
    # SANITISERS  (the single line of defence for all outbound IRC text)
    # -----------------------------------------------------------------

    # Auto-bold: wrap any run of ALL-CAPS word(s) -- e.g. REGISTER,
    # NICKSERV, SET OPTIONS, FULL DOCS -- in IRC bold (\002...\002) so
    # command names / labels stand out without hand-editing the help
    # file. A "run" is one or more whitespace-separated words, each made
    # only of A-Z/0-9/_ with at least 2 characters, so a lone capital
    # letter or an ordinary mixed-case word (NickServ, DALnet, Help)
    # is left alone. \y is a word boundary, so it also won't grab the
    # "DAL" out of "DALnet" or similar partial matches.
    proc boldcaps {s} {
        regsub -all {\y[A-Z][A-Z0-9_]+(?:[ \t]+[A-Z][A-Z0-9_]+)*\y} $s "\002&\002" s
        return $s
    }

    # Make an arbitrary string safe to place after ":" in an IRC line:
    # strip every C0 control byte (0x00-0x1F, not just NUL/CR/LF -- that
    # also covers \001 CTCP, \003 colour, \017 reset, and everything else
    # a hostile topic/nick argument could carry), bold any ALL-CAPS
    # word(s), then cap the length so the server never truncates or drops
    # it. This is the single choke point every outbound line passes
    # through (see send1), and it is the ONE place raw user-supplied text
    # (an unmatched !nshelp/!cshelp/!mshelp topic, echoed back verbatim in
    # the "No stored help for '...'" message) reaches an outbound line, so
    # stripping here -- before boldcaps adds its own \002 -- is what keeps
    # a caller from painting arbitrary colour/CTCP/reset formatting into
    # the bot's own reply. boldcaps runs AFTER this strip, so its own
    # added bold pairs are unaffected.
    proc sanitize {s} {
        variable maxline
        regsub -all {[\x00-\x1f]+} $s " " s
        set s [boldcaps $s]
        # maxline is a BYTE cap (what the server counts), so measure the
        # UTF-8 form: 400 multi-byte characters would be well over 512.
        if {[string length [encoding convertto utf-8 $s]] > $maxline} {
            set s [string range $s 0 [expr {$maxline-1}]]
            while {[string length [encoding convertto utf-8 $s]] > $maxline} {
                set s [string range $s 0 end-1]
            }
        }
        return $s
    }

    # Make a string safe to use as an IRC *target* (nick or channel):
    # no control chars, no spaces, and no COMMAS, plus a sane length bound.
    # The comma matters for security: IRC treats "a,b" as a target LIST, so
    # without stripping it a user-supplied "nick" like "alice,#chan" would
    # smuggle a second target (a whole channel, or many nicks) past both the
    # "this sends to a nick, not a channel" check and the on-channel
    # requirement in sendto. A real nick or channel never contains a space or
    # a comma, so removing them can never harm a legitimate target.
    proc irctarget {s} {
        regsub -all {[\x00-\x20,]} $s "" s
        return [string range $s 0 63]
    }

    # Send ONE reply line through the single configured $output pipeline
    # (notice | msg | channel). This is the ONLY way the bot ever replies to
    # a user for anything other than a stored multi-line help entry --
    # confirmations, usage/errors, cooldown warnings, and "busy" messages
    # all funnel through here, so there is one unified reply mode for the
    # whole script instead of separate hardcoded notices per command.
    # (Defined in terms of send1, further down in the OUTPUT section --
    # Tcl resolves the call at run time, so the definition order doesn't
    # matter.)
    proc noteto {nick chan text} {
        send1 $nick $chan $text
    }

    # Normalise a key/topic: lowercase, strip C0 control bytes, collapse
    # runs of whitespace to single spaces, trim, and cap the length. Used
    # for both the file's [headers] and the user's typed topic so they
    # line up.
    proc norm {s} {
        regsub -all {[\x00-\x1f]+} $s " " s
        regsub -all {\s+} $s " " s
        set s [string trim [string tolower $s]]
        if {[string length $s] > 100} { set s [string range $s 0 99] }
        return $s
    }

    # Wrap a list of short tokens into lines no wider than $width chars.
    proc wrapjoin {items width} {
        set lines {}
        set cur ""
        foreach it $items {
            if {$cur eq ""} {
                set cur $it
            } elseif {[string length "$cur $it"] <= $width} {
                append cur " " $it
            } else {
                lappend lines $cur
                set cur $it
            }
        }
        if {$cur ne ""} { lappend lines $cur }
        return $lines
    }

    # -----------------------------------------------------------------
    # LOAD / PARSE
    # -----------------------------------------------------------------

    # Read and parse $helpfile into help() and helpindex(). Safe to call
    # again at any time (an op can trigger it with !reloadhelp). The file
    # is parsed into local arrays and only swapped in once it has been
    # read completely, so a missing/oversized/unreadable file on a reload
    # or rehash keeps the entries already loaded instead of wiping them.
    proc loadhelp {} {
        variable helpfile
        variable maxfilesize
        variable help
        variable helpindex
        array set nhelp {}
        array set nindex {}

        # Refuse pipe-style paths outright: open "|cmd" would run a command.
        if {[string index $helpfile 0] eq "|"} {
            putlog "dalnet.tcl: refusing pipe-style helpfile path: $helpfile"
            return 0
        }
        if {![file exists $helpfile]} {
            putlog "dalnet.tcl: help file NOT FOUND: $helpfile"
            return 0
        }
        # Plain files only: opening a FIFO would block the whole bot.
        if {![file isfile $helpfile]} {
            putlog "dalnet.tcl: help file is not a regular file, refusing: $helpfile"
            return 0
        }
        if {[file size $helpfile] > $maxfilesize} {
            putlog "dalnet.tcl: help file too large (> $maxfilesize bytes), refusing: $helpfile"
            return 0
        }
        if {[catch {::datadir::reader $helpfile} fh]} {
            putlog "dalnet.tcl: cannot open $helpfile : $fh"
            return 0
        }
        catch {fconfigure $fh -encoding utf-8}
        if {[catch {read $fh} data]} {
            catch {close $fh}
            putlog "dalnet.tcl: error reading $helpfile : $data"
            return 0
        }
        catch {close $fh}

        set curkey ""
        set body {}
        set n 0
        foreach raw [split $data "\n"] {
            set line [string trimright $raw "\r"]
            set t    [string trim $line]
            # Comment lines (first non-space char is #) are skipped.
            if {[string index $t 0] eq "#"} { continue }
            # Blank lines before the first header are ignored.
            if {$t eq "" && $curkey eq ""} { continue }
            # A header line is exactly [ ... ].
            if {[regexp {^\[(.+)\]$} $t -> hdr]} {
                if {$curkey ne ""} { set nhelp($curkey) $body ; incr n }
                set curkey [norm $hdr]
                set body {}
                # Record the subcommand under its service for the index.
                set sp [string first " " $curkey]
                if {$sp >= 0} {
                    set svc [string range $curkey 0 [expr {$sp-1}]]
                    set sub [string range $curkey [expr {$sp+1}] end]
                    if {![info exists nindex($svc)]} { set nindex($svc) {} }
                    if {[lsearch -exact $nindex($svc) $sub] < 0} {
                        lappend nindex($svc) $sub
                    }
                }
                continue
            }
            lappend body $line
        }
        if {$curkey ne ""} { set nhelp($curkey) $body ; incr n }
        array unset help      ; array set help      [array get nhelp]
        array unset helpindex ; array set helpindex [array get nindex]
        putlog "dalnet.tcl: loaded $n help entries from $helpfile"
        return 1
    }

    # -----------------------------------------------------------------
    # OUTPUT  (all outbound text funnels through here)
    # -----------------------------------------------------------------

    # Send a single line to the right place based on $output. Everything
    # is sanitised here, so no caller can inject or overflow an IRC line.
    proc send1 {nick chan text} {
        variable output
        if {[string trim $text] eq ""} { return }
        set text [sanitize $text]
        set nick [irctarget $nick]
        set chan [irctarget $chan]
        switch -- $output {
            channel { set target $chan ; set type PRIVMSG }
            msg     { set target $nick ; set type PRIVMSG }
            notice  -
            default { set target $nick ; set type NOTICE }
        }
        if {$target eq ""} { return }
        wire $target $type $text
    }

    # The one place a finished line goes to the wire.
    proc wire {target type text} {
        variable sendcmd
        $sendcmd "$type $target :$text"
    }

    # Scheduled-line trampoline: decrement the in-flight counter, then send.
    proc emit {nick chan text} {
        variable inflight
        if {$inflight > 0} { incr inflight -1 }
        send1 $nick $chan $text
    }

    # Queue lines with a spacing delay so the bot doesn't flood off. The
    # per-response and global in-flight caps bound how many timers can be
    # scheduled at once, even if the cooldown is turned off.
    proc dump {nick chan lines} {
        variable linedelay
        variable output
        variable notifychan
        variable sendcmd
        variable maxout
        variable maxinflight
        variable inflight

        if {[llength $lines] > $maxout} {
            set lines [lrange $lines 0 [expr {$maxout-1}]]
            lappend lines "...(output truncated)"
        }

        if {($inflight + [llength $lines]) > $maxinflight} {
            noteto $nick $chan "Busy right now -- please try again in a few seconds."
            return
        }
        set d 0
        foreach ln $lines {
            incr inflight
            after $d [list dalhelp::emit $nick $chan $ln]
            incr d $linedelay
        }

        if {$notifychan && $output ne "channel"} {
            if {$output eq "msg"} { set how "a private message" } else { set how "a notice" }
            set c [irctarget $chan]
            if {$c ne ""} {
                $sendcmd "PRIVMSG $c :[sanitize "$nick: sent the help in $how -- check your $how window."]"
            }
        }
    }

    # Turn a stored entry into printable lines: optional bold header, then
    # the body with blank lines removed.
    proc render {svc topic lines} {
        variable showheader
        set out {}
        if {$showheader} {
            if {$topic eq ""} { set t "commands" } else { set t $topic }
            lappend out "\002--- DALnet $svc $t ---\002"
        }
        foreach l $lines {
            if {[string trim $l] eq ""} { continue }
            lappend out $l
        }
        return $out
    }

    # -----------------------------------------------------------------
    # WEB LINKS  (appended to the end of help output)
    # -----------------------------------------------------------------

    # Return the trailing web-link line(s) for a service ({} if disabled
    # or none configured). Every service help reply ends with these, so a
    # user always gets a URL to the full, live DALnet documentation.
    proc footerlines {svc} {
        variable showurl
        variable svcurl
        variable svcurl2
        variable refurl
        if {!$showurl} { return {} }
        set svc [string tolower $svc]
        set out {}
        if {[info exists svcurl($svc)]}  { lappend out "More info: $svcurl($svc)" }
        if {[info exists svcurl2($svc)]} { lappend out "Channel flags: $svcurl2($svc)" }
        if {$refurl ne ""}               { lappend out "Modes: $refurl" }
        return $out
    }

    # Dump service help and then its web-link footer in one shot, so the
    # link is printed at the END of every service help request.
    proc dumpsvc {svc nick chan lines} {
        foreach f [footerlines $svc] { lappend lines $f }
        dump $nick $chan $lines
    }

    # Send service help directly to a target nickname as IRC NOTICE.
    # Used by !csend / !nsend / !msend so it is not affected by the
    # global output setting.
    proc dumpnotice {nick lines} {
        variable linedelay
        variable maxout
        variable maxinflight
        variable inflight

        if {[llength $lines] > $maxout} {
            set lines [lrange $lines 0 [expr {$maxout-1}]]
            lappend lines "...(output truncated)"
        }

        if {($inflight + [llength $lines]) > $maxinflight} {
            return 0
        }

        set d 0
        foreach ln $lines {
            incr inflight
            after $d [list dalhelp::emitnotice $nick $ln]
            incr d $linedelay
        }
        return 1
    }

    proc emitnotice {nick text} {
        variable inflight
        if {$inflight > 0} { incr inflight -1 }
        set nick [irctarget $nick]
        if {$nick eq ""} { return }
        wire $nick NOTICE [sanitize $text]
    }

    # -----------------------------------------------------------------
    # ABUSE PROTECTION
    # -----------------------------------------------------------------

    # Is $chan on the hardcoded allow-list? A query/PM/DCC call (chan eq "")
    # always passes -- the list only restricts which CHANNELS the triggers
    # work in. Case-insensitive so #Foo in allowed_chans matches #foo.
    proc chan_allowed {chan} {
        variable allowed_chans
        if {$chan eq ""} { return 1 }
        foreach c $allowed_chans {
            if {[string equal -nocase $chan $c]} { return 1 }
        }
        return 0
    }

    # Gate EVERY command on the caller being a known userlist entry (see
    # requireuserlist in CONFIG). Eggdrop passes hand "*" for a caller it
    # can't match to the userfile. When this returns 0, callers must stay
    # silent -- no reply of any kind, per the "don't respond to unknown
    # users" policy.
    proc onuserlist {hand} {
        variable requireuserlist
        if {!$requireuserlist} { return 1 }
        if {$hand eq "" || $hand eq "*"} { return 0 }
        return 1
    }

    # The admin gate for !reloadhelp and !csend/!nsend/!msend. Returns 1 if
    # this caller may run them.
    #
    # Enforced HERE rather than by the bind's own flag field, because the
    # bind field can only check the userfile -- it never sees live channel
    # modes, so a "bind pub o" would lock out an @ op who simply has no
    # .adduser entry (see adminflags in CONFIG). Those binds are therefore
    # registered open and this proc is the real boundary; it fails closed
    # on anything it cannot positively verify, including a matchattr error
    # or an unknown hand.
    #
    # Denial is SILENT and returns 0, matching onuserlist's existing "no
    # reply, not even an error" policy. That is deliberate: an unprivileged
    # caller who got a "you are not an op" line back could repeat the
    # trigger to make the bot flood the channel on their behalf, which is
    # the same abuse the rate limiter exists to stop.
    proc adminok {nick hand chan} {
        variable adminflags
        variable adminallowchanop

        set f [string trim $adminflags]
        if {$f eq "" || $f eq "-"} { return 1 }

        if {$hand ne "" && $hand ne "*"} {
            # "o|o" = the flag globally, or on this channel.
            if {![catch {matchattr $hand "$f|$f" $chan} ok] && $ok} { return 1 }
        }

        if {$adminallowchanop && [string match -nocase "*o*" $f]} {
            if {![catch {isop $nick $chan} op] && $op} { return 1 }
        }

        return 0
    }

    # Extension point for the optional dalnet_sendnotice_ratelimit.tcl
    # add-on, which applies an EXTRA limiter to !csend/!nsend/!msend only.
    #
    # This permissive default is what makes that add-on work: it sources
    # after this file and simply redefines the proc, so no core code has to
    # be edited. Without a default defined here AND a call site in sendto
    # below, the add-on defines a proc nothing ever invokes -- it logs a
    # confident "loaded" line and silently enforces nothing, which is worse
    # than not installing it, because the log says you are protected.
    #
    # Contract: return 1 to block the send (having told the requester why),
    # 0 to allow it. Called once the target nick has been parsed and
    # validated, before any help lookup or delivery.
    proc sendratelimited {trig nick uhost chan target} {
        return 0
    }

    # Drop stale cooldown/warn stamps so these arrays can't grow unbounded.
    proc prune {} {
        variable ratelimitwait
        variable ratelimitwaits
        variable userlast
        variable commandlast
        variable userwarnlast
        variable commandwarnlast
        set base 0
        if {[string is integer -strict $ratelimitwait] && $ratelimitwait > 0} { set base $ratelimitwait }
        # Use the LONGEST configured wait (global default or any per-command
        # override), not just the global default -- otherwise a command
        # with a longer override cooldown could have its commandlast/
        # commandwarnlast entry pruned away before that longer cooldown
        # has actually elapsed, letting it bypass its own limit early.
        foreach k [array names ratelimitwaits] {
            if {[string is integer -strict $ratelimitwaits($k)] && $ratelimitwaits($k) > $base} {
                set base $ratelimitwaits($k)
            }
        }
        set keep [expr {$base + 60}]
        foreach k [array names userlast] {
            if {([clock seconds] - $userlast($k)) > $keep} { unset -nocomplain userlast($k) }
        }
        foreach k [array names commandlast] {
            if {([clock seconds] - $commandlast($k)) > $keep} { unset -nocomplain commandlast($k) }
        }
        foreach k [array names userwarnlast] {
            if {([clock seconds] - $userwarnlast($k)) > $keep} { unset -nocomplain userwarnlast($k) }
        }
        foreach k [array names commandwarnlast] {
            if {([clock seconds] - $commandwarnlast($k)) > $keep} { unset -nocomplain commandwarnlast($k) }
        }
    }

    proc waitfor {trig} {
        variable ratelimitwait
        variable ratelimitwaits
        set wait $ratelimitwait
        if {[info exists ratelimitwaits($trig)]} { set wait $ratelimitwaits($trig) }
        if {![string is integer -strict $wait] || $wait < 0} { set wait 0 }
        return $wait
    }

    proc onglobalcooldown {nick chan} {
        variable allcmdwait
        variable alllast
        variable allwarnlast
        if {![string is integer -strict $allcmdwait] || $allcmdwait <= 0} { return 0 }
        set now [clock seconds]
        if {$alllast > 0} {
            set wait [expr {$allcmdwait - ($now - $alllast)}]
            if {$wait > 0} {
                if {($now - $allwarnlast) >= $allcmdwait} {
                    set allwarnlast $now
                    noteto $nick $chan "Commands are on cooldown -- try again in $wait second(s)."
                }
                return 1
            }
        }
        set alllast $now
        return 0
    }

    proc ratelimited {trig nick uhost chan} {
        variable ratelimitmode
        variable userlast
        variable commandlast
        variable userwarnlast
        variable commandwarnlast

        set mode [string tolower [string trim $ratelimitmode]]
        if {$mode ni {off user command both}} { set mode both }
        set wait [waitfor $trig]
        if {$wait <= 0} { return [onglobalcooldown $nick $chan] }

        prune
        set now [clock seconds]
        set userkey [string tolower "$nick!$uhost"]
        set cmdkey [string tolower $trig]
        set userwait 0
        set cmdwait 0
        if {$mode eq "user" || $mode eq "both"} {
            if {[info exists userlast($userkey)]} {
                set userwait [expr {$wait - ($now - $userlast($userkey))}]
            }
        }
        if {$mode eq "command" || $mode eq "both"} {
            if {[info exists commandlast($cmdkey)]} {
                set cmdwait [expr {$wait - ($now - $commandlast($cmdkey))}]
            }
        }
        if {$userwait > 0 || $cmdwait > 0} {
            if {$mode eq "command" && $cmdwait > 0} {
                if {![info exists commandwarnlast($cmdkey)]} {
                    set commandwarnlast($cmdkey) $now
                    noteto $nick $chan "$trig is on cooldown -- try again in $cmdwait second(s)."
                }
            } elseif {$userwait > 0} {
                if {![info exists userwarnlast($userkey)]} {
                    set userwarnlast($userkey) $now
                    noteto $nick $chan "Commands are on cooldown -- try again in $userwait second(s)."
                }
            } elseif {$cmdwait > 0 && ![info exists commandwarnlast($cmdkey)]} {
                set commandwarnlast($cmdkey) $now
                noteto $nick $chan "$trig is on cooldown -- try again in $cmdwait second(s)."
            }
            return 1
        }

        if {[onglobalcooldown $nick $chan]} { return 1 }
        if {$mode eq "user" || $mode eq "both"} {
            set userlast($userkey) $now
            unset -nocomplain userwarnlast($userkey)
        }
        if {$mode eq "command" || $mode eq "both"} {
            set commandlast($cmdkey) $now
            unset -nocomplain commandwarnlast($cmdkey)
        }
        return 0
    }

    # -----------------------------------------------------------------
    # OPTIONAL LIVE FALLBACK  (only reached when fallback_service is 1)
    # -----------------------------------------------------------------

    proc askservice {service topic nick chan} {
        variable output
        variable notifychan
        variable pending
        variable relaywindow
        variable svcgap
        variable lastask

        regsub -all {[\x00-\x1f]+} $topic " " topic
        set topic [string trim $topic]
        if {[string length $topic] > 100} { set topic [string range $topic 0 99] }

        set svc [string tolower $service]
        set now [clock seconds]

        # [BUG-FIX] this used to silently repoint the still-open relay at
        # the new caller ("set pending($svc) [list $nick ...]") without
        # resending a HELP query for their (possibly different) topic. The
        # real service's reply carries no request id to match against, so
        # whatever text came back for the FIRST asker's topic would have
        # been delivered to the second asker mislabelled as their own
        # answer, while the first asker silently got nothing. One relay per
        # service can be in flight at a time by design (svcgap/relaywindow),
        # so a second ask inside that window has to wait, not hijack it.
        if {[info exists pending($svc)]} {
            foreach {preq pout pchan pexp pcnt} $pending($svc) break
            if {$now <= $pexp} {
                noteto $nick $chan "Already relaying a $service request -- try again in [expr {$pexp - $now}] second(s)."
                return
            }
        }
        if {($now - $lastask) < $svcgap} {
            noteto $nick $chan "Busy talking to services -- try again in a moment."
            return
        }
        set lastask $now
        set pending($svc) [list $nick $output $chan [expr {$now + $relaywindow}] 0]
        # $service is one of our fixed svcnicks; $topic is sanitised above.
        putserv "PRIVMSG $service :HELP $topic"
        if {$output ne "channel" && $notifychan} {
            if {$output eq "msg"} { set how "a private message" } else { set how "a notice" }
            set c [irctarget $chan]
            if {$c ne ""} {
                puthelp "PRIVMSG $c :[sanitize "$nick: asked $service for HELP $topic -- reply is on its way in $how."]"
            }
        }
    }

    proc onnotice {nick uhost hand text {dest ""}} {
        variable fallback_service
        variable pending
        variable svcnicks
        variable svchost
        variable maxrelay
        if {!$fallback_service} { return }

        set svc [string tolower $nick]
        if {[lsearch -exact $svcnicks $svc] < 0} { return }
        if {![info exists pending($svc)]} { return }
        # Only relay notices that were sent PRIVATELY to the bot. A channel
        # notice (dest = #chan), or a notice aimed at anything other than our
        # own current nick, is never relayed. (If $dest is unknown/empty on an
        # older eggdrop we fall through to the svchost + pending checks below,
        # which still gate the relay.)
        if {$dest ne "" && ![string equal -nocase $dest $::botnick]} { return }

        foreach {reqnick out chan expiry count} $pending($svc) break
        if {[clock seconds] > $expiry} { unset -nocomplain pending($svc); return }
        # Optional hardening: require the reply to come from the services host.
        # Eggdrop commonly supplies uhost as ident@host, so match the host
        # portion instead of accidentally rejecting legitimate service replies.
        if {$svchost ne ""} {
            set replyhost $uhost
            set at [string last "@" $replyhost]
            if {$at >= 0} { set replyhost [string range $replyhost [expr {$at + 1}] end] }
            if {![string match -nocase $svchost $replyhost]} { return }
        }
        if {$count >= $maxrelay} { unset -nocomplain pending($svc); return }
        set pending($svc) [list $reqnick $out $chan $expiry [expr {$count + 1}]]

        set line [sanitize [string trim $text]]
        if {[string trim $line] eq ""} { return }
        set r [irctarget $reqnick]
        set c [irctarget $chan]
        # Funnel through wire (like every other reply) so this respects the
        # configured $sendcmd (putserv/puthelp) instead of hardcoding one.
        switch -- $out {
            channel { if {$c ne ""} { wire $c PRIVMSG $line } }
            msg     { if {$r ne ""} { wire $r PRIVMSG $line } }
            default { if {$r ne ""} { wire $r NOTICE $line } }
        }
    }

    # -----------------------------------------------------------------
    # PUBLIC HANDLERS
    # -----------------------------------------------------------------
    # $trig is the exact trigger word (the cooldown key). $svc is the
    # logical service ("nickserv"/"chanserv"/"memoserv"), used both to
    # pick the file entries and (if enabled) to address the real service.
    proc serve {trig svc nick host hand chan text} {
        variable help
        variable helpindex
        variable fallback_service

        if {![chan_allowed $chan]} { return 0 }
        if {![onuserlist $hand]} { return 0 }
        if {[ratelimited $trig $nick $host $chan]} { return 1 }

        set svckey [string tolower $svc]
        set topic  [norm $text]
        if {$topic eq ""} { set key $svckey } else { set key "$svckey $topic" }

        # Found in the file -> serve it (with the service's web link).
        if {[info exists help($key)]} {
            dumpsvc $svc $nick $chan [render $svc $topic $help($key)]
            return 1
        }

        # Overview missing from the file: build one from the index, wrapped
        # so no single line can exceed the IRC line limit.
        if {$topic eq ""} {
            if {[info exists helpindex($svckey)] && [llength $helpindex($svckey)]} {
                set out [list "$svc commands:"]
                foreach l [wrapjoin $helpindex($svckey) 350] { lappend out "  $l" }
                lappend out "Type $trig <command> for details."
                dumpsvc $svc $nick $chan $out
            } else {
                dumpsvc $svc $nick $chan [list "No stored help for $svc yet. Add a \[$svckey\] entry to the help file."]
            }
            return 1
        }

        # A specific topic that isn't in the file.
        if {$fallback_service} {
            askservice $svc $text $nick $chan
            return 1
        }
        set hint ""
        if {[info exists helpindex($svckey)] && [llength $helpindex($svckey)]} {
            set hint " Known: [join [lrange $helpindex($svckey) 0 25] { }]"
        }
        dumpsvc $svc $nick $chan [list "No stored help for '$topic'. Type $trig with no argument for the list.$hint"]
        return 1
    }

    # One thin wrapper per trigger word so each carries its own cooldown key.
    proc cs_help {nick host hand chan text} { serve !cshelp chanserv $nick $host $hand $chan $text }
    proc ns_help {nick host hand chan text} { serve !nshelp nickserv $nick $host $hand $chan $text }
    proc ms_help {nick host hand chan text} { serve !mshelp memoserv $nick $host $hand $chan $text }

    # Top-level menu: lists the three services and how to reach each one.
    proc dal_help {nick host hand chan text} {
        variable help
        variable helpindex
        variable showurl
        variable weburl

        if {![chan_allowed $chan]} { return 0 }
        if {![onuserlist $hand]} { return 0 }
        if {[ratelimited !dalhelp $nick $host $chan]} { return 1 }
        # Prefer the editable [dalhelp] entry in the help file.
        if {[info exists help(dalhelp)]} {
            set lines [render "DALnet Services" "" $help(dalhelp)]
            if {$showurl && $weburl ne ""} { lappend lines "More info: $weburl" }
            dump $nick $chan $lines
            return 1
        }
        # Fallback if the file has no [dalhelp] entry: generate one.
        set out {}
        lappend out "DALnet Services help -- answers come from a local file, not the live services."
        foreach {svc label trig} {
            nickserv {NickServ (nicknames)} !nshelp
            chanserv {ChanServ (channels)}  !cshelp
            memoserv {MemoServ (memos)}     !mshelp
        } {
            set cnt 0
            if {[info exists helpindex($svc)]} { set cnt [llength $helpindex($svc)] }
            lappend out "$label: $trig ($cnt commands). Detail: $trig <command>"
        }
        if {$showurl && $weburl ne ""} { lappend out "More info: $weburl" }
        dump $nick $chan $out
        return 1
    }

    # -----------------------------------------------------------------
    # SEND-TO-ANOTHER-USER HANDLERS  (!csend / !nsend / !msend)
    # -----------------------------------------------------------------
    # "!csend alice register" looks up the ChanServ REGISTER help in the file
    # and delivers it to the nick "alice" as a private NOTICE (never into the
    # channel, whatever $output says). The requester gets a short
    # confirmation. Gated by adminok, and (by default) the target must be
    # in the channel.
    proc sendto {trig svc reqnick host hand chan text} {
        variable help
        variable helpindex
        variable sendrequireonchan

        if {![chan_allowed $chan]} { return 0 }
        if {![onuserlist $hand]} { return 0 }
        # Admin gate BEFORE the rate limiter: a caller who may not run this
        # at all should not be able to consume the shared per-command
        # cooldown bucket and lock out the ops who can.
        if {![adminok $reqnick $hand $chan]} { return 0 }
        if {[ratelimited $trig $reqnick $host $chan]} { return 1 }

        # First whitespace-separated token = target nick, remainder = topic.
        set text [string trim $text]
        set sp [string first " " $text]
        if {$sp < 0} {
            set target $text
            set rest ""
        } else {
            set target [string range $text 0 [expr {$sp-1}]]
            set rest   [string range $text [expr {$sp+1}] end]
        }
        set target [irctarget $target]
        set topic  [norm $rest]

        if {$target eq ""} {
            noteto $reqnick $chan "Usage: $trig <nick> <command>   e.g. $trig alice register"
            return 1
        }
        # Send commands accept a nickname only. Strict validation prevents
        # special IRC target syntax from being smuggled into the wire command.
        # (The empty-target case was already handled and returned above --
        # this only needs to check the nickname shape.)
        if {![regexp {^[A-Za-z\[\]\`_^{}|][A-Za-z0-9\-\[\]\`_^{}|]{0,30}$} $target]} {
            noteto $reqnick $chan "$trig requires a valid nickname target."
            return 1
        }
        # Anti-abuse: by default the target must be in this channel.
        if {$sendrequireonchan && ![onchan $target $chan]} {
            noteto $reqnick $chan "$target is not in $chan (an op can set sendrequireonchan 0 to allow any nick)."
            return 1
        }

        # Optional extra limiter for the send commands only (see
        # sendratelimited above). No-op unless
        # dalnet_sendnotice_ratelimit.tcl has been sourced after this file.
        # Placed after target validation so a typo'd nick doesn't burn the
        # caller's send quota, and before the lookup so a blocked request
        # costs nothing.
        if {[sendratelimited $trig $reqnick $host $chan $target]} { return 1 }

        # Resolve the help lines from the file.
        if {$topic eq ""} { set key $svc } else { set key "$svc $topic" }
        set lines ""
        if {[info exists help($key)]} {
            set lines [render $svc $topic $help($key)]
        } elseif {$topic eq "" && [info exists helpindex($svc)] && [llength $helpindex($svc)]} {
            set lines [list "$svc commands:"]
            foreach l [wrapjoin $helpindex($svc) 350] { lappend lines "  $l" }
            lappend lines "Ask an op to send a specific one, e.g. $trig <nick> <command>."
        }
        if {$lines eq ""} {
            set hint ""
            if {[info exists helpindex($svc)] && [llength $helpindex($svc)]} {
                set hint " Known: [join [lrange $helpindex($svc) 0 25] { }]"
            }
            noteto $reqnick $chan "No stored $svc help for '$topic'.$hint"
            return 1
        }

        # FORCE private IRC NOTICE delivery via dumpnotice, which applies
        # the same maxout truncation, linedelay pacing, and maxinflight cap
        # as every other reply path (dump/dumpsvc). Without this, a large
        # stored help entry could be blasted at the target/bot queue in one
        # uncapped burst -- the same flood protection this script documents
        # for every other command must also cover !csend/!nsend/!msend.
        # Do not use the global output setting here. !csend, !nsend,
        # and !msend must never write into the channel.
        if {![dumpnotice $target $lines]} {
            noteto $reqnick $chan "Busy right now -- please try again in a few seconds."
            return 1
        }
        if {$topic eq ""} { set what "overview" } else { set what $topic }
        noteto $reqnick $chan "Sent $svc $what help to $target as a notice."
        return 1
    }

    proc cs_send {nick host hand chan text} { sendto !csend chanserv $nick $host $hand $chan $text }
    proc ns_send {nick host hand chan text} { sendto !nsend nickserv $nick $host $hand $chan $text }
    proc ms_send {nick host hand chan text} { sendto !msend memoserv $nick $host $hand $chan $text }


    # -----------------------------------------------------------------
    # RUNTIME MEMORY CLEANUP
    # -----------------------------------------------------------------
    # Prevent long-running bots from retaining expired rate-limit entries
    # forever.  This is intentionally conservative: it only removes data
    # that has already expired and never touches loaded help entries.
    #
    # cleanup_timer holds the live 'after' event id and, like every other
    # live-state scalar in this file (inflight, lastask, alllast, ...),
    # must be declared WITHOUT a value and conditionally initialised --
    # NOT "variable cleanup_timer ''" -- so a rehash can't stomp the real
    # id. schedule_cleanup() cancels whatever this currently holds before
    # scheduling a new timer; if a rehash blanked it first, that cancel
    # becomes a no-op against the old, still-pending timer, and each
    # rehash leaks one more duplicate hourly cleanup running forever.
    variable cleanup_timer
    if {![info exists cleanup_timer]} { set cleanup_timer "" }
    set cleanup_interval 3600

    proc cleanup {} {
        variable userlast
        variable commandlast
        variable userwarnlast
        variable commandwarnlast
        variable pending

        # Re-arm first, so an error below can't end the hourly chain.
        schedule_cleanup
        set now [clock seconds]
        foreach arr {userlast commandlast userwarnlast commandwarnlast} {
            upvar 0 $arr a
            foreach k [array names a] {
                if {($now - $a($k)) > 86400} {
                    unset -nocomplain a($k)
                }
            }
        }

        foreach k [array names pending] {
            foreach {req out chan expiry count} $pending($k) break
            if {$now > $expiry} {
                unset -nocomplain pending($k)
            }
        }
    }

    proc schedule_cleanup {} {
        variable cleanup_timer
        variable cleanup_interval
        if {$cleanup_timer ne ""} {
            catch {after cancel $cleanup_timer}
        }
        set cleanup_timer [after [expr {$cleanup_interval * 1000}] dalhelp::cleanup]
    }

    # Reload the help file after editing it, without a full rehash. Gated
    # by $requireuserlist and adminok, like the send commands.
    proc reloadcmd {nick host hand chan text} {
        if {![chan_allowed $chan]} { return 0 }
        if {![onuserlist $hand]} { return 0 }
        if {![adminok $nick $hand $chan]} { return 0 }
        if {[ratelimited !reloadhelp $nick $host $chan]} { return 1 }
        variable help
        if {[loadhelp]} {
            noteto $nick $chan "Help file reloaded ([array size help] entries)."
        } else {
            noteto $nick $chan "Reload failed (see the bot log); still serving the [array size help] entries already loaded."
        }
        return 1
    }

    # -----------------------------------------------------------------
    # CONFIG VALIDATION / BINDS
    # -----------------------------------------------------------------
    set ratelimitmode [string tolower [string trim $ratelimitmode]]
    if {$ratelimitmode ni {off user command both}} {
        putlog "dalnet.tcl: invalid ratelimitmode; forcing both."
        set ratelimitmode "both"
    }
    if {![string is integer -strict $ratelimitwait] || $ratelimitwait < 0} {
        putlog "dalnet.tcl: invalid ratelimitwait; forcing 15."
        set ratelimitwait 15
    }
    if {![string is integer -strict $allcmdwait] || $allcmdwait < 0} {
        putlog "dalnet.tcl: invalid allcmdwait; forcing 0."
        set allcmdwait 0
    }
    foreach k [array names ratelimitwaits] {
        if {![string is integer -strict $ratelimitwaits($k)] || $ratelimitwaits($k) < 0} {
            putlog "dalnet.tcl: invalid rate-limit override for $k; removing it."
            unset ratelimitwaits($k)
        }
    }
    if {$sendcmd ne "putserv" && $sendcmd ne "puthelp"} {
        putlog "dalnet.tcl: invalid sendcmd; forcing putserv."
        set sendcmd "putserv"
    }

    # -----------------------------------------------------------------
    # BINDS
    # -----------------------------------------------------------------
    # $flags must be "-" (anyone) or "o" (ops only). Anything else in the
    # CONFIG block above is invalid, so fall back to the safe default.
    if {$flags ne "-" && $flags ne "o"} {
        putlog "dalnet.tcl: flags must be \"-\" or \"o\" (got \"$flags\"); forcing \"o\"."
        set flags "o"
    }
    # An empty/"-" adminflags would leave !reloadhelp and !csend/!nsend/
    # !msend open to everyone, which is the state this tier exists to fix.
    # Refuse to start that way: fail closed on "o".
    set adminflags [string trim $adminflags]
    if {$adminflags eq "" || $adminflags eq "-"} {
        putlog "dalnet.tcl: adminflags must not be open; forcing \"o\"."
        set adminflags "o"
    }
    set adminallowchanop [expr {$adminallowchanop ? 1 : 0}]

    # Read-only help: gated by $flags at the bind itself.
    #
    # IMPORTANT: unbind here against EVERY value $flags can ever hold ("-"
    # and "o" -- see the validation above, which forces anything else back
    # to "o"), not just the current value. If we only unbound using the
    # current $flags, then an admin who edits flags from "-" to "o" (or
    # back) and rehashes would leave the OLD binding (registered under the
    # old flag value) in place -- Eggdrop's pub binds are matched on
    # type+flags+mask+proc, so a changed flags value means the old entry
    # is never found and never removed. That silently causes the handler
    # to fire twice per message, and worse, lets the old (possibly more
    # permissive) access rule keep working forever even after the admin
    # thinks they've tightened it.
    foreach f {- o} {
        catch { unbind pub $f "!cshelp"     dalhelp::cs_help }
        catch { unbind pub $f "!nshelp"     dalhelp::ns_help }
        catch { unbind pub $f "!mshelp"     dalhelp::ms_help }
        catch { unbind pub $f "!dalhelp"    dalhelp::dal_help }
    }
    bind pub $flags "!cshelp"     dalhelp::cs_help
    bind pub $flags "!nshelp"     dalhelp::ns_help
    bind pub $flags "!mshelp"     dalhelp::ms_help
    bind pub $flags "!dalhelp"    dalhelp::dal_help

    # Admin commands: registered with "-" ON PURPOSE, and gated inside the
    # handler by adminok (see its comment). An Eggdrop bind flag can only
    # test the userfile, so "bind pub o" would ignore an @ op who has no
    # .adduser entry -- the exact case most people mean by "ops only". The
    # handler check covers both the userfile flag and live @ status, and
    # denies silently, so binding these open costs nothing.
    catch { unbind pub -      "!csend"      dalhelp::cs_send }
    bind pub -      "!csend"      dalhelp::cs_send
    catch { unbind pub -      "!nsend"      dalhelp::ns_send }
    bind pub -      "!nsend"      dalhelp::ns_send
    catch { unbind pub -      "!msend"      dalhelp::ms_send }
    bind pub -      "!msend"      dalhelp::ms_send
    catch { unbind pub -      "!reloadhelp" dalhelp::reloadcmd }
    bind pub -      "!reloadhelp" dalhelp::reloadcmd

    # --- private-message command surface: NONE ------------------------
    # Every command above is registered with "bind pub" only (in-channel
    # triggers). There is no "bind msg" handler anywhere in this script,
    # so nothing can be triggered by /msg-ing the bot directly.
    #
    # The one NOTICE bind below is NOT a command handler -- it only relays
    # a reply FROM the real DALnet services back to the original requester,
    # and only matters when fallback_service is on (default: off; see
    # CONFIG). Registering it only when that feature is enabled means the
    # bot isn't listening to every incoming NOTICE on the network for no
    # reason while the feature is off, and a .rehash that flips
    # fallback_service off actually stops listening -- not just
    # short-circuits inside the proc.
    if {$fallback_service} {
        catch { unbind notc -     "*"           dalhelp::onnotice }
        bind notc -     "*"           dalhelp::onnotice
    } else {
        catch { unbind notc -     "*"           dalhelp::onnotice }
    }

    # Live state (pending, userlast, inflight, ...) was created, guarded,
    # up in CONFIG and survives a rehash. (Re)arm the cleanup timer and
    # (re)load the help file on every load/rehash.
    schedule_cleanup
    loadhelp
}

putlog "dalnet.tcl loaded (output=$dalhelp::output, allowed_chans=[join $dalhelp::allowed_chans {, }], flags=$dalhelp::flags, adminflags=$dalhelp::adminflags, adminallowchanop=$dalhelp::adminallowchanop, requireuserlist=$dalhelp::requireuserlist, file=$dalhelp::helpfile, weblinks=$dalhelp::showurl, ratelimitmode=$dalhelp::ratelimitmode, ratelimitwait=$dalhelp::ratelimitwait, allcmdwait=$dalhelp::allcmdwait): help !dalhelp !cshelp !nshelp !mshelp | admin-only !csend !nsend !msend !reloadhelp"
