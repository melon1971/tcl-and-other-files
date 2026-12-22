#
###
#Bass's Seen script.  v1.4.2c  2/2000
#*!bass@*.psu.edu on Undernet.  Email: bass@tclslave.net or bass@mars.age.psu.edu
#This script maintains a database of *all* nicks seen online,
#not just those ppl who are in the userlist.  Simple flood
#protection is built-in.  Wildcard searches are supported.
#
#Input is accepted from:
#       pub:  !bseen <query> [#chan]
#   and dcc:  .seen <query> [#chan]
#
#Queries can be in the following formats (public examples given):
#    'regular' !bseen lamer; !bseen lamest 			| SmartSearch-enabled query
#    'limited' !bseennick lamer				| SmartSearch-bypassed query
#    'masked'  !bseen *l?mer*; !bseen *.lame.com; !bseen *.edu #mychan
#
#Bonus feature:  !blastspoke <nick>
#    You can use wildcard matching for <nick>.  The results for the
#    first match are returned.
#
#Help:  !bseenhelp [topic]   (topics: bseen, bseennick, blastspoke, bseenstats, bchanstats, enable)
#    Replies by notice to the caller.

#Per-channel on/off control:  !bseen enable|disable|active [#channel|default|*]
#    "enable"/"disable" require being a channel op (or bot master) and turn the script's public
#    commands (seen/seennick/seenstats/chanstats/lastspoke) on or off for a single channel, for
#    every channel the bot is currently on (*), or change the global default new channels start
#    with (default).  With no argument, the current channel is affected.  "active" (no admin
#    flag needed) reports the current on/off state the same way.  Settings persist across
#    rehash/restart.

###Parameters:

#bs(limit) is the database record limit.
# saved data lives in <eggdrop>/data, see datadir.tcl
source [file join [file dirname [file normalize [info script]]] datadir.tcl]
set bs(limit) 75000

#bs(nicksize) is the maximum nickname length (9 on Undernet)
set bs(nicksize) 32

#bs(masksize) is the maximum length of a *user-supplied* wildcard search mask.
#  This is deliberately separate from bs(nicksize): a mask legitimately covers
#  nick!user@host, so it is much longer than a nick.  Internally-generated
#  masks (SmartSearch host lookups) are never subject to this limit.
set bs(masksize) 128

#bs(maskwilds) is the maximum number of wildcard characters (* and ?) allowed
#  in a user-supplied search mask.  [string match] can take exponential time on
#  patterns that alternate wildcards with literals, and every mask query scans
#  the whole database, so this is what keeps a masked query from hanging the bot.
set bs(maskwilds) 8

#bs(no_pub) is a list of channels you *don't* want the bot to post public
#  replies to (public queries ignored).  Enter in lower case, eg: #lamer
set bs(no_pub) "#chat #allnitecafe #dating #lobby"

#bs(quiet_chan) is a list of channels you want replies to requests sent
#  to the person who made the query via notice. (The bot replies to
#  public queries via notice.)  Enter in lower case.
set bs(quiet_chan) ""

#bs(no_log) is a list of channels you *don't* want the bot to log
#  data on.  Enter chans in lower case.
set bs(no_log) ""

#bs(log_only) is a list of channels you *only* want the bot to log
#  data on.  This is the opposite of bs(no_log).  Set it to "" if you
#  want to log new channels the bot joins.  Enter chans in lower case.
set bs(log_only) ""

#bs(cmdchar) is what command character should be used for making public
#  queries.  The default is "!".  Setting it to "" is a valid option.
set bs(cmdchar) "!"

#bs(flood) is used for flood protection, in the form x:y.  Any queries
#  beyond x in y seconds is considered a flood and ignored.
#  Flood counting is PER HOST, not bot-wide -- see bs_flood below.
#  Note: a value of 1:y means "every single query is a flood"; the lowest
#  useful setting is 2:y.  Setting x to 0 disables flood protection entirely.
set bs(flood) 4:15
#bs(ignore) is used as a switch for ignoring flooders (1=on)
set bs(ignore) 1
#bs(ignore_time) is used to define the amount of time a flooder is
#  ignored (minutes).  This is meaningless if bs(ignore) is 0.
set bs(ignore_time) 2

#bs(smartsearch) is a master enable/disable for SmartSearch.  SmartSearch ensures that
#  the most accurate and current results are returned for nick queries. (1=on)
set bs(smartsearch) 1

#bs(logqueries) is used to log DCC/MSG/PUB queries
set bs(logqueries) 1

#bs(path) is used to indicate what path to save the database and backup to.
#  Setting to "" will cause the script to be saved in the same path as the eggdrop executable
#  If you set it, use the full path, and make sure you terminate w/ a "/".
#  eg:  set bs(path) "/usr/home/mydir/blah/"
set bs(path) "[::datadir::dir bseen bs_data.* bs_spoke.* bseen_channels.state*]/"

###### Don't edit below here, even if you do know Tcl ######


#audit-fix: dedupe binds. If this file gets re-sourced without the old binds being removed first (rehash/reload of
#  the script, manual .reload, etc), every "bind type flags mask proc" call below would stack a 2nd/3rd/Nth copy of
#  the same binding.  That means every join/part/quit/kick/nick/pub-query/etc fires the handler multiple times --
#  duplicate seen-database writes, duplicate public replies, and duplicate flood-counter increments (which then
#  makes real flooders get ignored faster than configured, or innocent users get flagged sooner).  Route every
#  "bind" call in this script through bs_safebind (a dedupe wrapper) so re-sourcing is idempotent.
#audit2-fix: this proc has to be defined before the *first* bind in the file, not after it -- the "help" repair
#  below used to run ahead of it and so could not use it.  Also prefer [binds], which is the documented read-only
#  introspection command, and fall back to the 3-arg [bind] query form (undocumented, and not present on every
#  eggdrop) only if [binds] is unavailable.  Everything is wrapped in catch so a single unsupported bind type can
#  never abort the rest of the script load.
proc bs_safebind {type flags mask procname} {
  set existing ""
  if {![catch {binds $type} blist]} {
    foreach b $blist {
      if {[string equal -nocase [lindex $b 2] $mask]} {lappend existing [lindex $b 4]}
    }
  } elseif {[catch {bind $type $flags $mask} existing]} {
    set existing ""
  }
  if {[lsearch -exact $existing $procname] == -1} {
    if {[catch {bind $type $flags $mask $procname} err]} {
      putlog "bseen: could not bind $type \"$mask\" -> $procname: $err"
    }
  }
}
proc bs_safeunbind {type flags mask procname} {
  catch {unbind $type $flags $mask $procname}
}
#audit4-fix: bs(cmdchar) is a plain user-editable config value (see the ###Parameters block above), and
#  the "pub" binds further down build their mask from it, e.g. "[string trim $bs(cmdchar)]seen".  Editing
#  bs(cmdchar) and rehashing changes $bs(cmdchar) (a bare "set" always re-applies -- this array has no
#  freeze-on-rehash problem) and so binds the NEW prefix, but bs_safebind only dedupes an exact
#  type+mask+proc triple: it has no way to know the OLD prefix's bind is now orphaned, so that bind is
#  never removed.  Left alone, the bot keeps answering to every command character it has ever been
#  configured with, forever -- exactly the kind of rehash leak this script's own bs_safebind was written
#  to prevent for re-sourcing, just triggered by a config edit instead.  Track the cmdchar last used to
#  set these binds up and strip the old-prefix versions before the new ones are bound below.
if {[info exists bs(cmdchar_bound)] && $bs(cmdchar_bound) != $bs(cmdchar)} {
  set bs_oldchar [string trim $bs(cmdchar_bound)]
  bs_safeunbind pub -|- ${bs_oldchar}bseen bs_pubreq1
  foreach {bs_m bs_p} {seennick bs_pubreq2 bseennick bs_pubreq2 seenstats bs_pubstats bseenstats bs_pubstats chanstats bs_pubchanstats bchanstats bs_pubchanstats lastspoke bs_lastspoke blastspoke bs_lastspoke} {bs_safeunbind pub -|- ${bs_oldchar}$bs_m $bs_p}
  catch {unset bs_m bs_p}
  bs_safeunbind pub -|- ${bs_oldchar}bseenhelp bs_pubhelp
  unset bs_oldchar
}
set bs(cmdchar_bound) $bs(cmdchar)
#remove the pre-rename "!seen" pub bind if an older copy of this script left it bound (rehash/reload)
bs_safeunbind pub -|- [string trim $bs(cmdchar)]seen bs_pubreq1
#2026-12: every public command now starts with "b" (!bseennick !bseenstats !bchanstats !blastspoke); drop the old names
foreach {bs_m bs_p} {seennick bs_pubreq2 seenstats bs_pubstats chanstats bs_pubchanstats lastspoke bs_lastspoke} {bs_safeunbind pub -|- [string trim $bs(cmdchar)]$bs_m $bs_p}
catch {unset bs_m bs_p}
#remove the /msg commands (removed from this script) if an older copy left them bound (rehash/reload)
foreach {bs_t bs_m bs_p} {
  msg seen bs_msgreq1  msg seennick bs_msgreq2  msg seenstats bs_msgstats  msg chanstats bs_msgchanstats
  msgm "help seen" bs_help_msg_seen  msgm "help seennick" bs_help_msg_seennick  msgm "help chanstats" bs_help_msg_chanstats
  msgm "help seenstats" bs_help_msg_seenstats  msgm "help lastspoke" bs_help_msg_lastspoke
} {bs_safeunbind $bs_t -|- $bs_m $bs_p}
catch {unset bs_t bs_m bs_p}
#this is to fix a bind I didn't intend to use in a prev version (which screwed up msg'd help).  Sorry!
bs_safebind msg -|- help *msg:help
proc bs_filt {data} {
  regsub -all -- {[\x00-\x1f]} $data "" data ;#audit-fix: strip control chars (CTCP/color injection via echoed queries)
  regsub -all -- \\\\ $data \\\\\\\\ data ; regsub -all -- \\\[ $data \\\\\[ data ; regsub -all -- \\\] $data \\\\\] data
  regsub -all -- \\\} $data \\\\\} data ; regsub -all -- \\\{ $data \\\\\{ data ; regsub -all -- \\\" $data \\\\\" data ; return $data
}
#audit2-fix: strip control characters only, without the list-escaping bs_filt does.  Used on values that are
#  about to be written straight into an IRC line (targets, relayed text) where brace escaping would be visible
#  garbage to the reader but CR/LF would be a raw-command injection.
proc bs_strip {data} {
  regsub -all -- {[\x00-\x1f]} $data "" data ; return $data
}
proc bs_flood_init {} {
  global bs bs_flood_hosts
  if {![info exists bs_flood_hosts]} {array set bs_flood_hosts {}}
  #audit-fix: previously, a malformed bs(flood) left bs(flood_num)/bs(flood_time) unset entirely; every
  #  subsequent call to bs_flood would then throw an uncaught "no such element in array" error, which
  #  (depending on eggdrop version) can silently disable flood protection on every query while spamming
  #  the log/partyline with tracebacks. Fall back to a safe default instead.
  if {![string match *:* $bs(flood)] || ![string is integer -strict [lindex [split $bs(flood) :] 0]] || ![string is integer -strict [lindex [split $bs(flood) :] 1]]} {
    putlog "bseen: var bs(flood) not set correctly, using default 4:15." ; set bs(flood) "4:15"
  }
  set bs(flood_num) [lindex [split $bs(flood) :] 0] ; set bs(flood_time) [lindex [split $bs(flood) :] 1]
  if {$bs(flood_num) < 0} {set bs(flood_num) 0}
  if {$bs(flood_time) < 1} {set bs(flood_time) 1}
  #audit2-fix: bs(ignore_time) is handed to newignore as a lifetime in minutes; a junk value there would throw
  #  out of the flood handler, which is exactly the code path a flooder controls.
  if {![string is integer -strict $bs(ignore_time)] || $bs(ignore_time) < 1} {set bs(ignore_time) 2}
} ; bs_flood_init
#audit2-fix: flood counting used to be BOT-WIDE: one shared ring buffer of the last N query times, regardless of
#  who sent them.  Two things were wrong with that.  (1) On any busy channel several people using !seen normally
#  would trip it between them, and (2) -- the real problem -- whoever happened to send the Nth query is the one
#  who got ignored.  So an attacker could send N-1 queries, wait for an innocent user to type !seen, and have the
#  BOT ignore that innocent user's whole host for bs(ignore_time) minutes.  Repeat to silence anyone you like.
#  Track query times per host instead, so a flooder can only ever get themselves ignored.  The table is bounded
#  (at most bs(flood_num) stamps per host) and stale hosts are swept hourly by bs_trim.
proc bs_flood_host {uhost} {
  set h [lindex [split $uhost @] 1]
  if {$h == ""} {set h $uhost}
  return [string tolower [bs_strip $h]]
}
proc bs_flood {nick uhost} {
  global bs bs_flood_hosts
  if {$bs(flood_num) <= 0} {return 0}
  set host [bs_flood_host $uhost]
  if {$host == ""} {return 0}
  set now [unixtime] ; set stamps {}
  if {[info exists bs_flood_hosts($host)]} {
    foreach t $bs_flood_hosts($host) {
      if {[string is integer -strict $t] && [expr {$now - $t}] <= $bs(flood_time)} {lappend stamps $t}
    }
  }
  lappend stamps $now
  if {[llength $stamps] > $bs(flood_num)} {set stamps [lrange $stamps end-[expr {$bs(flood_num) - 1}] end]}
  set bs_flood_hosts($host) $stamps
  if {[llength $stamps] >= $bs(flood_num)} {
    putlog "$bs(version): Flood detected from $nick ($host)."
    if {$bs(ignore)} {
      #audit2-fix: newignore is <hostmask> <creator> <comment> ?lifetime?.  bs(ignore_time) was being passed as
      #  the COMMENT, so no lifetime was ever given and every flood ignore fell back to the bot's global
      #  ignore-time setting -- i.e. the documented bs(ignore_time) option did nothing at all.
      if {[catch {newignore "*!*@$host" $bs(version) "bseen flood" $bs(ignore_time)} err]} {
        putlog "bseen: could not set ignore for *!*@$host: $err"
      }
    }
    catch {unset bs_flood_hosts($host)}
    return 1
  }
  return 0
}
#audit3-fix: per-channel/global-default enable-disable for this script's public commands (!bseen,
#  !seennick, !seenstats, !chanstats, !lastspoke).  bs(enabled_default) is the global fallback and
#  bs_enabled_bychan(chan) is a per-channel override; both are guarded like bs_list itself so a plain
#  rehash/reload of this script never resets an admin's choice back to some coded default -- the on-disk
#  state file (bs_channels_load/bs_channels_save, below) is what's authoritative from the second run on.
if {![info exists bs(enabled_default)] || ![string is boolean -strict $bs(enabled_default)]} {set bs(enabled_default) 1}
if {![array exists bs_enabled_bychan]} {array set bs_enabled_bychan {}}
proc bs_channel_enabled {chan} {
  global bs bs_enabled_bychan
  set c [string tolower $chan]
  if {[info exists bs_enabled_bychan($c)]} {return $bs_enabled_bychan($c)}
  return $bs(enabled_default)
}
#  Admin gate for enable/disable: bot master (global 'n'), or a channel op ('o' flag on that channel).
proc bs_isadmin {hand chan} {
  if {[matchattr $hand n]} {return 1}
  if {$chan != "" && [validchan $chan] && [matchattr $hand o|o $chan]} {return 1}
  return 0
}
proc bs_channels_statefile {} {global bs ; return "$bs(path)bseen_channels.state"}
proc bs_channels_load {} {
  global bs bs_enabled_bychan
  set f [bs_channels_statefile]
  if {![file exists $f]} {return}
  if {[catch {::datadir::reader $f} fd]} {putlog "bseen: failed to open $f: $fd" ; return}
  if {[catch {
    while {![eof $fd]} {
      set inp [gets $fd]
      if {[eof $fd] && [string trim $inp] == ""} {break}
      if {[catch {llength $inp}]} {continue} ;#audit3-fix: one damaged line must not abort the whole load / leak the fd
      set inp [bs_strip [string trim $inp]]
      if {$inp == ""} {continue}
      set key [lindex $inp 0] ; set val [lindex $inp 1]
      if {![string is boolean -strict $val]} {continue}
      if {$key == "default"} {set bs(enabled_default) [expr {$val ? 1 : 0}]} {set bs_enabled_bychan([string tolower $key]) [expr {$val ? 1 : 0}]}
    }
    close $fd
  } err]} {
    putlog "bseen: error reading $f: $err" ; catch {close $fd}
  }
}
proc bs_channels_save {} {
  #audit3-fix: same atomic temp+rename pattern as bs_save -- the state file is only ever replaced by a
  #  complete write, never truncated-then-filled, so a crash or full disk mid-write can't corrupt it.
  global bs bs_enabled_bychan
  set f [bs_channels_statefile] ; set tmp ""
  #audit4-fix: match the atomic-write hardening used for the main seen database (bs_save, below): delete
  #  any stale leftover temp file first, then create with EXCL so a pre-existing $tmp (e.g. a symlink
  #  planted by another user in a shared/world-writable path) is never opened-and-truncated, and force
  #  0600 explicitly rather than relying on umask -- this state file only ever needs to be read/written by
  #  the bot itself.
  if {[catch {::datadir::temp $f tmp} fd]} {putlog "bseen: failed to save $f: $fd" ; return}
  if {[catch {
    puts $fd [list default $bs(enabled_default)]
    foreach c [array names bs_enabled_bychan] {puts $fd [list $c $bs_enabled_bychan($c)]}
    close $fd
    catch {file attributes $tmp -permissions 0600}
    ::datadir::commit $tmp $f
  } err]} {
    putlog "bseen: error while writing $f: $err" ; catch {close $fd} ; catch {file delete -- $tmp}
  }
}
bs_channels_load
#  Handles "enable"/"disable"/"active [#channel|default|*]" -- the sub-command intercepted by bs_pubreq
#  before any flood/no_pub/log_only gating, so a disabled or flood-limited channel can never lock out its
#  own re-enable.  $target is user-supplied and only ever used as an array key after being validated
#  against "default", "*", the invoking channel, or the bot's own current channel list -- never stored
#  unvalidated, so this can't be used to grow bs_enabled_bychan without bound.
proc bs_chan_toggle {nick uhost hand chan sub rest} {
  global bs bs_enabled_bychan
  set target [string tolower [bs_strip [string range [string trim [join $rest]] 0 63]]]
  set lchan [string tolower $chan]
  if {$sub == "active"} {
    if {$target == "" || $target == $lchan} {
      puthelp "notice $nick :bseen is currently [expr {[bs_channel_enabled $chan] ? {enabled} : {disabled}}] on $chan."
    } elseif {$target == "default"} {
      puthelp "notice $nick :bseen's global default is currently [expr {$bs(enabled_default) ? {enabled} : {disabled}}]."
    } elseif {$target == "*"} {
      foreach c [channels] {puthelp "notice $nick :[string tolower $c]: [expr {[bs_channel_enabled $c] ? {enabled} : {disabled}}]"}
    } elseif {[lsearch -exact [string tolower [channels]] $target] >= 0} {
      puthelp "notice $nick :bseen is currently [expr {[bs_channel_enabled $target] ? {enabled} : {disabled}}] on $target."
    } else {
      puthelp "notice $nick :I'm not on $target."
    }
    return 0
  }
  if {![bs_isadmin $hand $chan]} {puthelp "notice $nick :$nick, you must be a channel op (or bot master) to $sub bseen." ; return 0}
  set val [expr {$sub == "enable" ? 1 : 0}]
  if {$target == "" || $target == $lchan} {
    set bs_enabled_bychan($lchan) $val ; bs_channels_save ; puthelp "notice $nick :bseen ${sub}d on $chan."
  } elseif {$target == "default"} {
    set bs(enabled_default) $val ; bs_channels_save ; puthelp "notice $nick :bseen's global default is now ${sub}d."
  } elseif {$target == "*"} {
    foreach c [channels] {set bs_enabled_bychan([string tolower $c]) $val} ; bs_channels_save
    puthelp "notice $nick :bseen ${sub}d on every channel I'm currently on."
  } elseif {[lsearch -exact [string tolower [channels]] $target] >= 0} {
    set bs_enabled_bychan($target) $val ; bs_channels_save ; puthelp "notice $nick :bseen ${sub}d on $target."
  } else {
    puthelp "notice $nick :I'm not on $target."
  }
  return 0
}
proc bs_read {} {
  global bs_list userfile bs
  if {![array exists bs_list]} {array set bs_list {}} ;# so the final record count below cannot throw on an empty file
  if {![string match */* $userfile]} {
    set name [lindex [split $userfile .] 0]
  } else {
    set temp [split $userfile /] ; set temp [lindex $temp [expr {[llength $temp] - 1}]] ; set name [lindex [split $temp .] 0]
  }
  if {![file exists $bs(path)bs_data.$name]} {
    if {![file exists $bs(path)bs_data.$name.bak]} {
      putlog "     Old seen data not found!" ; putlog "     If this is the first time you've run the script, don't worry." ; putlog "     If there *should* be a data file from past runs of this script... worry." ; return
    } else {
      catch {file copy -force $bs(path)bs_data.$name.bak $bs(path)bs_data.$name} ; putlog "     Old seen data not found! Using backup data." ;#audit-fix: native copy, was uncaught exec cp
    }
  }
  #audit-fix: the backup-copy above is wrapped in catch and can fail (permissions, disk full, missing dir);
  #  without this check the open below would throw uncaught and abort the whole script load / rehash.
  if {![file exists $bs(path)bs_data.$name]} {
    putlog "bseen: could not read or restore $bs(path)bs_data.$name; starting with an empty database." ; return
  }
  if {[catch {::datadir::reader $bs(path)bs_data.$name} fd]} {
    putlog "bseen: failed to open $bs(path)bs_data.$name: $fd" ; return
  }
  set bad 0
  while {![eof $fd]} {
    set inp [gets $fd]
    #audit2-fix: was "if {[eof $fd]} {break}", which throws away the final line of any file that does not end
    #  in a newline -- i.e. the newest record of a hand-edited or truncated database.
    if {[eof $fd] && [string trim $inp] == ""} {break}
    #audit2-fix: bs_add strips control characters from live events, but records loaded straight off disk
    #  bypassed that entirely.  A database carrying CR/LF (a hand edit, a CRLF-mangled file transfer, or a
    #  record written by an older version of this script) is replayed verbatim into puthelp by !seen, which
    #  makes it a raw IRC command injection.  Strip on the way in as well as on the way out.
    set inp [bs_strip $inp]
    if {[string trim $inp " "] == ""} {continue}
    if {[string index $inp 0] == "#"} {continue} ;# header/comment line (database format marker)
    if {[catch {llength $inp}]} {incr bad ; continue} ;#audit-fix: one unbalanced-brace line would abort the whole load and leak the fd
    set nick [lindex $inp 0] ; if {$nick == ""} {incr bad ; continue}
    set bs_list([string tolower $nick]) $inp
  } ; close $fd
  if {$bad > 0} {putlog "bseen: skipped $bad malformed record(s) in the database."}
  putlog "     Done loading [array size bs_list] seen records."
}

set bs(dbver) 10402 ; set bs(version) bseen1.4.2c
putlog "$bs(version):  -- Bass's SEEN loaded --"
if {![info exists bs_list] || [array size bs_list] == 0} {putlog "     Loading seen database..." ; bs_read}
###

bs_safebind time -|- "12 * * * *" bs_timedsave
proc bs_timedsave {min b c d e} {bs_save}
#audit2-fix: the only thing that ever wrote the database to disk was the hourly timer (and .unseen).  A
#  .restart, a .rehash, or a SIGTERM therefore threw away up to an hour of seen data every time -- which for a
#  script whose entire job is remembering things is the worst possible failure.  Save on the way out too.
#audit5-fix: the list above missed sigill, and missed the "die" and "save" events (.die / .save from the partyline
#  and the hourly userfile save), so a .die threw away up to an hour of seen data.  Binding an event name this
#  eggdrop does not know is harmless (it just never fires), so bind the full set.  "save" fires at every userfile
#  save, so it is throttled (bs_evnt_save) to avoid rewriting a ~75000-record database back-to-back; the
#  rehash/restart/signal/die events are never throttled -- those are the last chance to save.
foreach bs_ev {prerehash prerestart sigterm sigquit sigill sighup die save} {bs_safebind evnt -|- $bs_ev bs_evnt_save}
catch {unset bs_ev}
proc bs_evnt_save {type} {
  global bs_lastsave
  if {$type == "save" && [info exists bs_lastsave] && [expr {[unixtime] - $bs_lastsave}] < 300} {return}
  catch {bs_save}
}
proc bs_save {} {
  global bs_list userfile bs
  #audit2-fix: this "empty means don't write" guard is load-bearing, not laziness: if bs_read ever fails to
  #  populate the array (missing file, bad permissions, a failed restore) the hourly timer would otherwise
  #  overwrite a perfectly good database with an empty one.  Keep it.
  if {![array exists bs_list] || [array size bs_list] == 0} {return}
  if {![string match */* $userfile]} {set name [lindex [split $userfile .] 0]} {
    set temp [split $userfile /] ; set temp [lindex $temp [expr {[llength $temp] - 1}]] ; set name [lindex [split $temp .] 0]
  }
  if {[file exists $bs(path)bs_data.$name]} {catch {file copy -force $bs(path)bs_data.$name $bs(path)bs_data.$name.bak}}
  #audit3-fix: this used to open the LIVE file directly with "w", which truncates it to zero bytes before a
  #  single record is written.  The .bak copy just above protects the PREVIOUS hour's data, but the write
  #  itself was not atomic: the bot dying, a full disk, or a permissions change mid-write left the CURRENT
  #  bs_data.$name empty or half-written, and bs_read only falls back to .bak when the primary file is
  #  entirely missing -- not when it exists-but-truncated -- so the very next load (or the very next
  #  bs_read/bs_save cycle) would silently start over from that half-written state instead of the good backup.
  #  Write a temp file and rename it into place instead, same pattern as this whole set's other persisted
  #  files: the real file is only ever replaced by a complete one.
  set tmp ""
  #audit4-fix: this database holds every seen user's hostmask (uhost) -- identifying data -- so the
  #  atomic-write pattern is hardened to match the standard applied elsewhere in this session: delete any
  #  stale leftover temp file first, open with EXCL so a pre-existing $tmp (e.g. a symlink planted by
  #  another user in a shared/world-writable path) is never opened-and-truncated, and force 0600
  #  explicitly rather than relying on umask.
  if {[catch {::datadir::temp $bs(path)bs_data.$name tmp} fd]} {
    putlog "bseen: failed to save database to $bs(path)bs_data.$name: $fd" ; return
  }
  set id [array startsearch bs_list] ; putlog "Backing up seen data..."
  if {[catch {
    puts $fd "#$bs(dbver)"
    while {[array anymore bs_list $id]} {set item [array nextelement bs_list $id] ; puts $fd "$bs_list($item)"}
    close $fd
    catch {file attributes $tmp -permissions 0600}
    ::datadir::commit $tmp $bs(path)bs_data.$name
    set ::bs_lastsave [unixtime]
  } err]} {
    putlog "bseen: error while writing database: $err"
    catch {close $fd}
    catch {file delete -- $tmp}
  }
  array donesearch bs_list $id
  catch {bs_spoke_save}
}
#bugfix -- support new PART in egg1.5.x+
if {[string trimleft [lindex $version 1] 0] >= 1050000} {
  bs_safeunbind part -|- * bs_part_oldver ;#audit2-fix: was only ever removed in one direction
  bs_safebind part -|- * bs_part
} {
  bs_safeunbind part -|- * bs_part
  bs_safebind part -|- * bs_part_oldver
}
proc bs_part_oldver {a b c d} {bs_part $a $b $c $d ""}
#bugfix - new bs_part proc
proc bs_part {nick uhost hand chan reason} {bs_add $nick "[list $uhost] [unixtime] part $chan [list $reason]"}
bs_safebind join -|- * bs_join
proc bs_join {nick uhost hand chan} {bs_add $nick "[list $uhost] [unixtime] join $chan"}
bs_safebind sign -|- * bs_sign
proc bs_sign {nick uhost hand chan reason} {bs_add $nick "[list $uhost] [unixtime] quit $chan [list $reason]"}
bs_safebind kick -|- * bs_kick
proc bs_kick {nick uhost hand chan knick reason} {bs_add $knick "[list [getchanhost $knick $chan]] [unixtime] kick $chan [list $nick] [list $reason]"} ;#audit-fix: wrap getchanhost in [list], matching every other event builder, so a host string can never shift the field alignment of the stored record
bs_safebind nick -|- * bs_nick
proc bs_nick {nick uhost hand chan newnick} {set time [unixtime] ; bs_add $nick "[list $uhost] [expr {$time - 1}] nick $chan [list $newnick]" ; bs_add $newnick "[list $uhost] $time rnck $chan [list $nick]"}
bs_safebind splt -|- * bs_splt
proc bs_splt {nick uhost hand chan} {bs_add $nick "[list $uhost] [unixtime] splt $chan"}
bs_safebind rejn -|- * bs_rejn
proc bs_rejn {nick uhost hand chan} {bs_add $nick "[list $uhost] [unixtime] rejn $chan"}
bs_safebind chon -|- * bs_chon
proc bs_chon {hand idx} {foreach item [dcclist] {if {[lindex $item 3] != "CHAT"} {continue} ; if {[lindex $item 0] == $idx} {bs_add $hand "[list [lindex $item 2]] [unixtime] chon" ; break}}} ;#audit2-fix: [list] the host like every other event builder
bs_safebind chjn -|- * bs_chjn
proc bs_chjn {bot hand channum flag sock from} {bs_add $hand "[list [string trimleft $from ~]] [unixtime] chjn $bot"}
bs_safebind chpt -|- * bs_chpt
proc bs_chpt {bot hand args} {set old [split [bs_search ? [string tolower $hand]]] ; if {$old != 0} {bs_add $hand "[list [join [string trim [lindex $old 1] ()]]] [unixtime] chpt $bot"}}

if {[string trimleft [lindex $version 1] 0] > 1030000} {bs_safebind away -|- * bs_away}
#audit2-fix: this proc was reading the wrong arguments entirely.  Eggdrop's AWAY bind calls the handler as
#  <botnetnick> <idx> <away-message> -- three args, and NOT nick/uhost/hand.  The old signature
#  {nick uhost hand {msg ""}} therefore bound $hand to the AWAY MESSAGE, then looked that message up as if it
#  were a nickname and filed a seen record keyed by it.  So going away with "back in 5" created a bogus
#  database entry called "back in 5", the real user's away state was never recorded, and $msg was always "".
#  Resolve the actual handle from the idx instead.
proc bs_away_hand {idx} {
  set hand ""
  if {[catch {set hand [idx2hand $idx]}]} {set hand ""}
  if {$hand == ""} {
    foreach item [dcclist] {if {[lindex $item 0] == $idx} {set hand [lindex $item 1] ; break}}
  }
  return $hand
}
proc bs_away {bot idx {msg ""}} {
  global botnick
  if {![string equal -nocase $bot $botnick]} {return}
  set hand [bs_away_hand $idx]
  if {$hand == ""} {return}
  set old [split [bs_search ? [string tolower $hand]]]
  if {$old != 0} {bs_add $hand "[list [join [string trim [lindex $old 1] ()]]] [unixtime] away [string tolower $hand] [bs_filt [join $msg]]"}
}
bs_safebind dcc n|- unseen bs_unseen
proc bs_unseen {hand idx args} {
  global bs_list
  set chan [string tolower [bs_strip [lindex [split [join $args]] 0]]]
  #audit2-fix: with no argument $chan was "", which matched every record whose channel field is empty -- i.e.
  #  every partyline chon/chjn record -- and silently deleted them all.  Require an argument.
  if {$chan == ""} {putdcc $idx "Usage: unseen <channel>" ; return 1}
  if {![array exists bs_list]} {putdcc $idx "There is no seen database loaded." ; return 1}
  set tot 0 ; set remlist {} ; set id [array startsearch bs_list]
  while {[array anymore bs_list $id]} {
    set item [array nextelement bs_list $id]
    if {$chan == [string tolower [lindex $bs_list($item) 4]]} {incr tot ; lappend remlist $item}
  }
  array donesearch bs_list $id ; if {$tot > 0} {foreach item $remlist {catch {unset bs_list($item)}} ; bs_save}
  putlog "$hand removed $chan from the bseen database.  $tot entries removed."
  putdcc $idx "$chan successfully removed.  $tot entries deleted from the bseen database."
  return 1
}
bs_safebind bot -|- bs_botsearch bs_botsearch
proc bs_botsearch {from cmd args} {
  global botnick bs_botlast ; set args [join $args]
  #audit5-fix: every request from a linked bot triggers a full scan of the seen database, and nothing limited how
  #  often.  A peer could pin the single-threaded bot's CPU with a stream of requests (the reply throttle in
  #  bs_botsearch_reply only limits what we SEND).  Allow one request per second per peer; a malformed list from
  #  a peer is dropped instead of throwing out of the handler.
  if {[catch {llength $args}]} {return}
  set bs_now [unixtime]
  if {[info exists bs_botlast($from)] && $bs_now - $bs_botlast($from) < 1} {return}
  set bs_botlast($from) $bs_now
  set command [lindex $args 0] ; set target [lindex $args 1] ; set nick [lindex $args 2] ; set search [bs_filt [join [lrange $args 3 end]]]
  #audit2-fix: $command and $target came off the botnet and were pasted into the putbot line unquoted, with
  #  $target wrapped in hand-written \{...\}.  A target containing a brace (or a command containing spaces)
  #  breaks the framing of the reply, so the receiving bot parses our fields out of alignment -- which is the
  #  same class of problem [list] exists to prevent.  Validate the command and let [list] do the quoting.
  if {![string is boolean -strict $command]} {return}
  set nick [bs_strip $nick] ; set target [bs_strip $target]
  if {[string match *\\\** $search]} {
    set output [bs_seenmask bot $nick $search]
    if {$output != "No matches were found." && ![string match "I'm not on *" $output] && ![string match "Your search mask *" $output]} {
      putbot $from "bs_botsearch_reply $command [list $target] [list "$nick, $botnick says:  [bs_filt $output]"]"
    }
  } {
    set output [bs_output bot $nick [bs_filt [lindex $search 0]] 0]
    if {$output != 0 && [lrange [split $output] 1 4] != "I don't remember seeing"} {
      putbot $from "bs_botsearch_reply $command [list $target] [list "$nick, $botnick says:  [bs_filt $output]"]"
    }
  }
}
if {[info exists bs(bot_delay)]} {unset bs(bot_delay)}
bs_safebind bot -|- bs_botsearch_reply bs_botsearch_reply
proc bs_botsearch_reply {from cmd args} {
  global bs ; set args [join $args]
  #audit5-fix: the peer-supplied fields below were read with [lindex] straight off an unvalidated string, so a
  #  malformed list threw out of the handler; and bs(bot_delay) used to be armed BEFORE the reply was validated,
  #  so a peer sending junk could hold the 10-second window shut and starve every legitimate reply.  Parse and
  #  validate first (inside a catch), arm the delay only for a reply we will actually deliver, and reject a
  #  destination containing whitespace (it would add extra IRC parameters to the puthelp line).
  if {[catch {
    set rcmd [lindex $args 0] ; set rdest [bs_strip [lindex $args 1]]
    set rraw [lindex $args 2] ; set rmsg [bs_strip [join $rraw]]
    set rnot [expr {[lindex $rraw 5] == "not" || [lindex $rraw 4] == "not"}]
  }]} {return}
  if {$rnot} {return}
  if {![string is boolean -strict $rcmd]} {return}
  set rmsg [string range $rmsg 0 399]
  if {![info exists bs(bot_delay)]} {
    if {!$rcmd} {
      if {![string is integer -strict $rdest]} {return}
      set bs(bot_delay) on ; utimer 10 {if {[info exists bs(bot_delay)]} {unset bs(bot_delay)}}
      catch {putdcc $rdest $rmsg}
    } else {
      if {[catch {set verb [string tolower [lindex $rdest 0]] ; set rtarget [lindex $rdest 1]}]} {return}
      if {($verb == "notice" || $verb == "privmsg") && $rtarget != "" && ![regexp {\s} $rtarget] && [string length $rtarget] <= 64} {
        set bs(bot_delay) on ; utimer 10 {if {[info exists bs(bot_delay)]} {unset bs(bot_delay)}}
        puthelp "$verb $rtarget :$rmsg"
      }
    }
  }
}
bs_safebind dcc -|- seen bs_dccreq1
bs_safebind dcc -|- seennick bs_dccreq2
proc bs_dccreq1 {hand idx args} {bs_dccreq $hand $idx $args 0}
proc bs_dccreq2 {hand idx args} {bs_dccreq $hand $idx $args 1}
proc bs_dccreq {hand idx args no} {
  set args [split [bs_filt [join $args]]] ; global bs ;# split: a lone brace typed on the partyline is not a valid list
  if {[string match *\\\** [lindex $args 0]]} {
    set output [bs_seenmask dcc $hand $args]
    if {$output == "No matches were found."} {putallbots "bs_botsearch 0 $idx [bs_filt $hand] $args"}
    if {[string match "I'm not on *" $output]} {putallbots "bs_botsearch 0 $idx [bs_filt $hand] $args"}
    putdcc $idx $output ; return $bs(logqueries)
  }
  set search [bs_filt [lindex $args 0]]
  set output [bs_output dcc $hand $search $no]
  #audit2-fix: bs_output returns 0 for "nothing to say" (empty or over-long query).  Telling the user nothing
  #  at all just looks like the bot is broken; say why.
  if {$output == 0} {putdcc $idx "Nothing to look up -- give me a nick (max $bs(nicksize) characters)." ; return 0}
  if {[lrange [split $output] 1 4] == "I don't remember seeing"} {putallbots "bs_botsearch 0 $idx [bs_filt $hand] $args"}
  putdcc $idx "$output" ; return $bs(logqueries)
}
bs_safebind pub -|- [string trim $bs(cmdchar)]bseen bs_pubreq1
bs_safebind pub -|- [string trim $bs(cmdchar)]bseennick bs_pubreq2
proc bs_pubreq1 {nick uhost hand chan args} {bs_pubreq $nick $uhost $hand $chan $args 0}
proc bs_pubreq2 {nick uhost hand chan args} {bs_pubreq $nick $uhost $hand $chan $args 1}
proc bs_pubreq {nick uhost hand chan args no} {
  #audit3-fix: enable/disable/active dispatched BEFORE the flood check and the no_pub/log_only/
  #  channel-enabled gates below, so a disabled channel (or one that just got flood-limited) can never
  #  lock out its own re-enable command.
  set rawargs [join $args]
  #2026-12 fix: split, because text with a lone brace or quote is not a list and stopped the command with an error
  set rawargs [split $rawargs]
  set sub [string tolower [lindex $rawargs 0]]
  if {$sub == "enable" || $sub == "disable" || $sub == "active"} {
    #audit5-fix: "active" needs no flag, and "active *" emits one notice per channel, so anyone could use it as an
    #  unthrottled notice generator.  enable/disable stay flood-exempt (admin-gated, and must never be lockable),
    #  but the unprivileged read-only query goes through the normal per-host flood check.
    if {$sub == "active" && [bs_flood $nick $uhost]} {return 0}
    return [bs_chan_toggle $nick $uhost $hand $chan $sub [lrange $rawargs 1 end]]
  }
  if {[bs_flood $nick $uhost]} {return 0}
  global botnick bs
  if {[lsearch -exact $bs(no_pub) [string tolower $chan]] >= 0} {return 0}
  if {$bs(log_only) != "" && [lsearch -exact $bs(log_only) [string tolower $chan]] == -1} {return 0}
  if {![bs_channel_enabled $chan]} {return 0} ;#audit3-fix: new per-channel/default toggle gate
  set args [bs_filt [join $args]]
  if {[lsearch -exact $bs(quiet_chan) [string tolower $chan]] >= 0} {set target "notice $nick"} {set target "privmsg $chan"}
  if {[string match *\\\** [lindex $args 0]]} {
    set output [bs_seenmask $chan $hand $args]
    if {$output == "No matches were found."} {putallbots "bs_botsearch 1 \{[bs_filt $target]\} [bs_filt $nick] $args"}
    if {[string match "I'm not on *" $output]} {putallbots "bs_botsearch 1 \{[bs_filt $target]\} [bs_filt $nick] $args"}
    puthelp "$target :$output" ; return $bs(logqueries)
  }
  set data [bs_filt [string trimright [lindex $args 0] ?!.,]]
  if {[string tolower $nick] == [string tolower $data] } {puthelp "$target :$nick, go look in a mirror." ; return $bs(logqueries)}
  if {[string tolower $data] == [string tolower $botnick] } {puthelp "$target :$nick, I'm right here.  Quit wasting my time!" ; return $bs(logqueries)}
  if {[onchan $data $chan]} {puthelp "$target :$nick, $data is right here!" ; return $bs(logqueries)}
  set output [bs_output $chan $nick $data $no]
  if {$output == 0} {puthelp "$target :$nick, give me a nick to look up (max $bs(nicksize) characters)." ; return 0}
  if {[lrange [split $output] 1 4] == "I don't remember seeing"} {putallbots "bs_botsearch 1 \{[bs_filt $target]\} [bs_filt $nick] $args"}
  puthelp "$target :$output" ; return $bs(logqueries)
}
proc bs_output {chan nick data no} {
  global botnick bs version bs_list
  set data [string tolower [string trimright [lindex $data 0] ?!.,]]
  if {$data == ""} {return 0}
  if {[string tolower $nick] == $data} {return [concat $nick, go look in a mirror.]}
  if {$data == [string tolower $botnick]} {return [concat $nick, I'm right here.  Quit wasting my time!]}
  if {[string length $data] > $bs(nicksize)} {return 0}
  if {$bs(smartsearch) != 1} {set no 1}
  if {$no == 0} {
    set matches "" ; set hand "" ; set addy ""
    #audit2-fix: was [lsearch -exact [array names bs_list] $data], which materialises a list of every key in
    #  the database -- up to bs(limit), default 75000 -- and then walks it linearly, on EVERY single query.
    #  An array lookup does the same job in constant time with no allocation.
    if {[info exists bs_list($data)]} {
      set addy [lindex $bs_list($data) 1] ; set hand [finduser $addy]
      #audit2-fix: a record with an empty host field (bs_kick stores one when getchanhost comes back empty)
      #  turned into [maskhost ""], which is a mask that matches essentially everything.
      if {$addy != ""} {
        foreach item [bs_seenmask_int [maskhost $addy]] {if {[lsearch -exact $matches $item] == -1} {lappend matches $item}}
      }
    }
    if {[validuser $data]} {set hand $data}
    if {$hand != "*" && $hand != ""} {
      if {[string trimleft [lindex $version 1] 0]>1030000} {set hosts [getuser $hand hosts]} {set hosts [gethosts $hand]}
      foreach addr $hosts {
        if {$addr == ""} {continue}
        foreach item [string tolower [bs_seenmask_int $addr]] {
          if {[lsearch -exact [string tolower $matches] [string tolower $item]] == -1} {lappend matches $item}
        }
      }
    }
    if {$matches != ""} {
      set len [llength $matches]
      if {$len == 1} {return [bs_search $chan [lindex $matches 0]]}
      if {$len > 99} {return [concat I found $len matches to your query\; please refine it to see any output.]}
      set matches [bs_sort $matches]
      set key [lindex $matches 0]
      if {[string tolower $key] == [string tolower $data]} {return [bs_search $chan $key]}
      if {$len <= 5} {
        set output [concat I found $len matches to your query (sorted): [join $matches].]
        set output [concat $output  [bs_search $chan $key]] ; return $output
      } {
        set output [concat I found $len matches to your query.  Here are the 5 most recent (sorted): [join [lrange $matches 0 4]].]
        set output [concat $output  [bs_search $chan $key]] ; return $output
      }
    }
  }
  set temp [bs_search $chan $data]
  if {$temp != 0} { return $temp } {
    #$data not found in $bs_list, so search userfile
    if {![validuser [bs_filt $data]] || [string trimleft [lindex $version 1] 0]<1030000} {
      return "$nick, I don't remember seeing $data."
    } {
      set seen [getuser $data laston]
      if {$seen == ""} {return "$nick, I don't remember seeing $data."} ;#audit2-fix: was a second identical getuser call
      if {($chan != [lindex $seen 1] || $chan == "bot" || $chan == "dcc") && [validchan [lindex $seen 1]] && [channel get [lindex $seen 1] secret]} {
        set chan "-secret-"
      } {
        set chan [lindex $seen 1]
      }
      return [concat $nick, $data was last seen on $chan [bs_when [lindex $seen 0]] ago.]
    }
  }
}
proc bs_search {chan n} {
  global bs_list ; if {![array exists bs_list]} {return 0}
  set n [string tolower $n]
  if {[info exists bs_list($n)]} { ;#audit2-fix: see bs_output -- was a linear scan of [array names] per call
#bugfix:  let's see if the split added below fixes the eggdrop1.4.2 truncation bug
    #audit5-fix: [split] on a list-formatted record cuts at every space INSIDE a braced field, so any multi-word
    #  part/quit/kick/away reason came back as "{two" "words}" and was printed with literal (backslash-)braces.
    #  Records are written with [list], so parse them as lists; fall back to split only for a record that is not
    #  a valid list.  Reasons are [join]ed below so a one-element list prints as plain text.
    if {[catch {llength $bs_list($n)}]} {set data [split $bs_list($n)]} {set data $bs_list($n)}
    set n [lindex $data 0] ; set addy [lindex $data 1] ; set time [lindex $data 2] ; set marker 0
    if {([string tolower $chan] != [string tolower [lindex $data 4]] || $chan == "dcc" || $chan == "bot") && [validchan [lindex $data 4]] && [channel get [lindex $data 4] secret]} {
      set chan "-secret-"
    } {
      set chan [lindex $data 4]
    }
    switch -- [lindex $data 3] {
	part {
        set reason [join [lrange $data 5 end]]
        if {$reason == ""} {set reason "."} {set reason " stating \"$reason\"."}
        set output [concat $n ($addy) was last seen parting $chan [bs_when $time] ago$reason]
      }
	quit { set output [concat $n ($addy) was last seen quitting from $chan [bs_when $time] ago stating ([join [lrange $data 5 end]]).] }
	kick { set output [concat $n ($addy) was last seen being kicked from $chan by [lindex $data 5] [bs_when $time] ago with the reason ([join [lrange $data 6 end]]).] }
	rnck {
	  set output [concat $n ($addy) was last seen changing nicks from [lindex $data 5] on [lindex $data 4] [bs_when $time] ago.]
	  if {[validchan [lindex $data 4]]} {
	    if {[onchan $n [lindex $data 4]]} {
	      set output [concat $output $n is still there.]
	    } {
	      set output [concat $output  I don't see $n now, though.]
	    }
	  }
	}
	nick {
	  set output [concat $n ($addy) was last seen changing nicks to [lindex $data 5] on [lindex $data 4] [bs_when $time] ago.]
	}
	splt { set output [concat $n ($addy) was last seen parting $chan due to a split [bs_when $time] ago.] }
	rejn {
	  set output [concat $n ($addy) was last seen rejoining $chan from a split [bs_when $time] ago.]
	  if {[validchan $chan]} {if {[onchan $n $chan]} {set output [concat $output  $n is still on $chan.]} {set output [concat $output  I don't see $n on $chan now, though.]}}
	}
	join {
	  set output [concat $n ($addy) was last seen joining $chan [bs_when $time] ago.]
	  if {[validchan $chan]} {if {[onchan $n $chan]} {set output [concat $output  $n is still on $chan.]} {set output [concat $output  I don't see $n on $chan now, though.]}}
	}
	away {
	  set reason [join [lrange $data 5 end]]
        if {$reason == ""} {
	    set output [concat $n ($addy) was last seen returning to the partyline on $chan [bs_when $time] ago.]
	  } {
	    set output [concat $n ($addy) was last seen being marked as away ($reason) on $chan [bs_when $time] ago.]
	  }
	}
	chon {
	  set output [concat $n ($addy) was last seen joining the partyline [bs_when $time] ago.] ; set lnick [string tolower $n]
	  foreach item [whom *] {if {$lnick == [string tolower [lindex $item 0]]} {set output [concat $output  $n is on the partyline right now.] ; set marker 1 ; break}}
	  if {$marker == 0} {set output [concat $output  I don't see $n on the partyline now, though.]}
	}
	chof {
	  set output [concat $n ($addy) was last seen leaving the partyline [bs_when $time] ago.] ; set lnick [string tolower $n]
	  foreach item [whom *] {if {$lnick == [string tolower [lindex $item 0]]} {set output [concat $output  $n is on the partyline in [lindex $item 1] still.] ; break}}
	}
	chjn {
	  set output [concat $n ($addy) was last seen joining the partyline on $chan [bs_when $time] ago.] ; set lnick [string tolower $n]
	  foreach item [whom *] {if {$lnick == [string tolower [lindex $item 0]]} {set output [concat $output  $n is on the partyline right now.] ; set marker 1 ; break}}
	  if {$marker == 0} {set output [concat $output  I don't see $n on the partyline now, though.]}
	}
	chpt {
	  set output [concat $n ($addy) was last seen leaving the partyline from $chan [bs_when $time] ago.] ; set lnick [string tolower $n]
	  foreach item [whom *] {if {$lnick == [string tolower [lindex $item 0]]} {set output [concat $output  $n is on the partyline in [lindex $item 1] still.] ; break}}
	}
	default {set output "error"}
    } ; if {$output != "error"} {set output [concat $output [bs_spoke_text $chan $n]]} ; return $output
  } {return 0}
}
#lastspoke tracking: remembers when and where each nick last said something in a channel (message or /me),
#  so !seen can add "X last spoke in #chan N ago." even after they have left.  Kept in its own array and its
#  own file (bs_spoke.<name>) so the seen database format is unchanged.  Same no_log/log_only rules as bs_add.
if {![array exists bs_spoke]} {array set bs_spoke {}}
proc bs_spoke_file {} {
  global userfile bs
  if {![string match */* $userfile]} {set name [lindex [split $userfile .] 0]} {
    set temp [split $userfile /] ; set temp [lindex $temp end] ; set name [lindex [split $temp .] 0]
  }
  return "$bs(path)bs_spoke.$name"
}
proc bs_spoke_add {nick chan} {
  global bs bs_spoke
  if {$nick == "" || ![string match {[#&!+]*} $chan]} {return}
  set lchan [string tolower $chan]
  if {[lsearch -exact $bs(no_log) $lchan] >= 0 || ($bs(log_only) != "" && [lsearch -exact $bs(log_only) $lchan] == -1)} {return}
  regsub -all -- {[\x00-\x20]} $chan "" chan
  set bs_spoke([string tolower $nick]) [list [unixtime] $chan]
}
bs_safebind pubm -|- * bs_spoke_pubm
proc bs_spoke_pubm {nick uhost hand chan text} {bs_spoke_add $nick $chan ; return 0}
bs_safebind ctcp -|- ACTION bs_spoke_act
proc bs_spoke_act {nick uhost hand dest key text} {bs_spoke_add $nick $dest ; return 0}
#Returns "" when nothing is known, else a sentence to append to a !seen reply.  Secret channels are hidden
#  unless the query is made from that same channel, matching how bs_search treats them.
proc bs_spoke_text {chan n} {
  global bs_spoke
  set ln [string tolower $n]
  if {![info exists bs_spoke($ln)]} {return ""}
  set time [lindex $bs_spoke($ln) 0] ; set schan [lindex $bs_spoke($ln) 1]
  if {![string is integer -strict $time]} {return ""}
  if {([string tolower $chan] != [string tolower $schan] || $chan == "dcc" || $chan == "bot") && [validchan $schan] && [channel get $schan secret]} {set schan "-secret-"}
  return "$n last spoke in $schan [bs_when $time] ago."
}
proc bs_spoke_save {} {
  global bs_spoke
  if {![array exists bs_spoke] || [array size bs_spoke] == 0} {return}
  set file [bs_spoke_file] ; set tmp ""
  if {[catch {::datadir::temp $file tmp} fd]} {putlog "bseen: failed to save last-spoke data to $file: $fd" ; return}
  if {[catch {
    foreach k [array names bs_spoke] {puts $fd [list $k [lindex $bs_spoke($k) 0] [lindex $bs_spoke($k) 1]]}
    close $fd
    ::datadir::commit $tmp $file
  } err]} {
    putlog "bseen: error while writing last-spoke data: $err" ; catch {close $fd} ; catch {file delete -- $tmp}
  }
}
proc bs_spoke_read {} {
  global bs_spoke
  set file [bs_spoke_file]
  if {![file exists $file] || [catch {::datadir::reader $file} fd]} {return}
  while {[gets $fd inp] >= 0} {
    set inp [bs_strip $inp]
    if {[catch {llength $inp} len] || $len != 3} {continue}
    lassign $inp k t c
    if {$k == "" || ![string is integer -strict $t]} {continue}
    set k [string tolower $k]
    #keep whichever is newer, so a rehash never rolls back what was recorded since the last save
    if {[info exists bs_spoke($k)] && [lindex $bs_spoke($k) 0] >= $t} {continue}
    set bs_spoke($k) [list $t $c]
  }
  close $fd
  putlog "     Done loading [array size bs_spoke] last-spoke records."
}
bs_spoke_read
proc bs_when {lasttime} {
  #This is equiv to mIRC's $duration() function
  if {![string is integer -strict $lasttime]} {return "an unknown time"} ;#audit-fix: a corrupt/hand-edited record field would otherwise throw in expr and abort the query handler
  set years 0 ; set days 0 ; set hours 0 ; set mins 0 ; set time [expr {[unixtime] - $lasttime}]
  if {$time <= 0} {return "just a moment"}
  if {$time < 60} {return "only $time seconds"}
  if {$time >= 31536000} {set years [expr {int($time/31536000)}] ; set time [expr {$time - 31536000*$years}]}
  if {$time >= 86400} {set days [expr {int($time/86400)}] ; set time [expr {$time - 86400*$days}]}
  if {$time >= 3600} {set hours [expr {int($time/3600)}] ; set time [expr {$time - 3600*$hours}]}
  if {$time >= 60} {set mins [expr {int($time/60)}]}
  if {$years == 0} {set output ""} elseif {$years == 1} {set output "1 year,"} else {set output "$years years,"}
  if {$days == 1} {lappend output "1 day,"} elseif {$days > 1} {lappend output "$days days,"}
  if {$hours == 1} {lappend output "1 hour,"} elseif {$hours > 1} {lappend output "$hours hours,"}
  if {$mins == 1} {lappend output "1 minute"} elseif {$mins > 1} {lappend output "$mins minutes"}
  return [string trimright [join $output] ", "]
}
proc bs_add {nick data} {
  global bs_list bs
  if {$nick == ""} {return}
  regsub -all -- {[\x00-\x1f]} $data "" data ;#audit-fix: reasons are stored verbatim and replayed by !seen; strip CTCP/control chars (brace/list quoting from [list] is unaffected)
  if {[lsearch -exact $bs(no_log) [string tolower [lindex $data 3]]] >= 0 || ($bs(log_only) != "" && [lsearch -exact $bs(log_only) [string tolower [lindex $data 3]]] == -1)} {return}
  set bs_list([string tolower $nick]) "[bs_filt $nick] $data"
}
bs_safebind time -|- "01 * * * *" bs_trim
#audit2-fix: a lookup for a key that isn't in the array throws "no such element", which escapes the lsort and
#  aborts whatever query triggered it.  That was reachable in practice -- see the bs_seenmask notes below --
#  so treat an unknown name as oldest rather than letting it kill the handler.
proc bs_lsortcmd {a b} {
  global bs_list
  set ta 0 ; set tb 0
  if {[info exists bs_list([string tolower $a])]} {set ta [lindex $bs_list([string tolower $a]) 2]}
  if {[info exists bs_list([string tolower $b])]} {set tb [lindex $bs_list([string tolower $b]) 2]}
  if {![string is integer -strict $ta]} {set ta 0}
  if {![string is integer -strict $tb]} {set tb 0}
  if {$ta > $tb} {return 1} elseif {$ta < $tb} {return -1} {return 0}
}
proc bs_trim {min h d m y} {
  global bs bs_list bs_flood_hosts bs_botidle bs_botlast
  #audit5-fix: prune the per-peer request-throttle table (see bs_botsearch) -- one stamp per bot name ever seen.
  if {[array exists bs_botlast]} {
    set now5 [unixtime]
    foreach b5 [array names bs_botlast] {if {$now5 - $bs_botlast($b5) > 3600} {catch {unset bs_botlast($b5)}}}
  }
  #audit2-fix: sweep the per-host flood table.  Entries are only ever added (on a query) and removed (on a
  #  flood trip), so without this a bot that has been up for months holds one list per host that has ever run
  #  a seen query.  Anything whose newest stamp is outside the flood window can no longer affect a decision.
  if {[array exists bs_flood_hosts]} {
    set now [unixtime]
    foreach h [array names bs_flood_hosts] {
      set keep 0
      foreach t $bs_flood_hosts($h) {
        if {[string is integer -strict $t] && [expr {$now - $t}] <= $bs(flood_time)} {set keep 1 ; break}
      }
      if {!$keep} {catch {unset bs_flood_hosts($h)}}
    }
  }
  #audit2-fix: bs_botidle gained an entry per channel at load and on every bot join, and never lost one.  A bot
  #  that is moved between channels over a long uptime keeps every channel it has ever been in.  Only prune if
  #  we could actually read the channel list, so a failure here can never wipe live entries.
  if {[array exists bs_botidle] && ![catch {string tolower [channels]} live]} {
    foreach c [array names bs_botidle] {
      if {[lsearch -exact $live $c] == -1} {catch {unset bs_botidle($c)}}
    }
  }
  if {![array exists bs_list]} {return}
  #audit2-fix: a hand-edited bs(limit) that isn't a number made the expr below throw out of an hourly timer.
  if {![string is integer -strict $bs(limit)] || $bs(limit) < 1} {putlog "bseen: bs(limit) is not a positive number; using 75000." ; set bs(limit) 75000}
  set list [array names bs_list] ; set range [expr {[llength $list] - $bs(limit) - 1}] ; if {$range < 0} {return}
  #audit-fix: was [lsort -command bs_lsortcmd], which re-does 2 array($item) lookups *per comparison* --
  #  O(n log n) array lookups against a possibly ~75000-entry array, blocking the bot's single-threaded
  #  event loop noticeably every hour. Build a {timestamp name} pair list once, sort numerically on the
  #  timestamp, then unset -- same result, one lookup per item instead of two per comparison.
  set pairs {}
  foreach item $list {
    set ts [lindex $bs_list($item) 2]
    if {![string is integer -strict $ts]} {set ts 0} ;#audit-fix: damaged/hand-edited records get trimmed first instead of crashing an -integer sort
    lappend pairs [list $ts $item]
  }
  set pairs [lsort -increasing -integer -index 0 $pairs]
  foreach pair [lrange $pairs 0 $range] {catch {unset bs_list([lindex $pair 1])}}
  #last-spoke records follow the seen database: drop any nick it no longer holds, so bs_spoke stays within bs(limit).
  global bs_spoke
  if {[array exists bs_spoke]} {foreach s [array names bs_spoke] {if {![info exists bs_list($s)]} {catch {unset bs_spoke($s)}}}}
}
#audit4-fix: bs_seenmask used to decide "am I being called internally by bs_output's SmartSearch host
#  lookup, or externally by a real query" purely from whether $nick equaled the literal string "?" --
#  and that decision skipped both the masksize length cap below AND the sentence-vs-list return
#  contract.  For a local dcc/pub query $nick is a real nick/hand, effectively never "?", but
#  bs_botsearch (below) passes $nick straight through from a REMOTE linked bot with no validation
#  beyond bs_strip.  A malicious or compromised peer bot (this file already treats "a linked peer is
#  trusted only while uncompromised" as a real threat model -- see bs_botsearch_reply) could set that
#  field to "?" and reach the masksize-exempt path with an attacker-supplied mask over the botnet link.
#  Give the genuinely-internal SmartSearch lookup its own entry point instead of overloading a
#  caller-supplied value to signal trust; the shared scanning logic moves to bs_seenmask_core.
proc bs_seenmask_core {data chan} {
  global bs_list ; set matches ""
  set id [array startsearch bs_list]
  while {[array anymore bs_list $id]} {
    set item [array nextelement bs_list $id] ; if {$item == ""} {continue}
    set match [lindex $bs_list($item) 0] ; set addy [lindex $bs_list($item) 1]
    if {[string match $data $item![string tolower $addy]]} {
      set match [bs_filt $match] ; if {$chan != ""} {
        #audit5-fix: $chan is a channel NAME validated by bs_seenmask, not a pattern; a real channel name can
        #  contain glob characters ([ ] * ? \), which made [string match] mis-filter.  Compare literally.
        if {[string equal $chan [string tolower [lindex $bs_list($item) 4]]]} {set matches [concat $matches $match]}
      } {set matches [concat $matches $match]}
    }
  }
  array donesearch bs_list $id
  #audit2-fix: was "return [bs_filt $matches]".  Each element of $matches has ALREADY been escaped by bs_filt
  #  in the loop above, so this escaped it a second time.  One round-trip through Tcl list parsing removes one
  #  level, so the caller got "\[Bass\]" where the database key is "[Bass]" -- meaning SmartSearch silently
  #  failed to resolve any nick containing [ ] { } " or \, which on IRC is an enormous share of them.
  return [string trim $matches " "]
}
#internal-only: used solely by bs_output's SmartSearch host-mask lookups below.  $mask is always built
#  internally from [maskhost $addy] -- never attacker-controlled -- so the masksize length cap is
#  skipped (a real host mask routinely exceeds it), but the maskwilds cap still applies since that is
#  the actual defense against [string match]'s exponential blowup, not the length.
proc bs_seenmask_int {mask} {
  global bs_list bs
  if {![array exists bs_list]} {return ""}
  set data [string tolower $mask]
  set maskfix 1
  while {$maskfix} {
    set mark 1
    if {[regsub -all -- \\?\\? $data ? data]} {set mark 0}
    if {[regsub -all -- \\*\\* $data * data]} {set mark 0}
    if {[regsub -all -- \\*\\? $data * data]} {set mark 0}
    if {[regsub -all -- \\?\\* $data * data]} {set mark 0}
    if {$mark} {break}
  }
  if {$data == ""} {return ""}
  set wc 0 ; foreach ch [split $data ""] {if {$ch == "*" || $ch == "?"} {incr wc}}
  if {$wc > $bs(maskwilds)} {return ""}
  return [bs_seenmask_core $data ""]
}
proc bs_seenmask {ch nick args} {
  global bs_list bs ; set args [join $args] ; set chan [lindex $args 1]
  if {$chan != "" && [string trimleft $chan #] != $chan} {
    if {![validchan $chan]} {return "I'm not on $chan."} {set chan [string tolower $chan]}
  } { set chan "" }
  if {![array exists bs_list]} {return "No matches were found."}
  set data [bs_filt [string tolower [lindex $args 0]]]

#bugfix: unnecessarily complex masks essentially freeze the bot
  set maskfix 1
  while {$maskfix} {
    set mark 1
    if {[regsub -all -- \\?\\? $data ? data]} {set mark 0}
    if {[regsub -all -- \\*\\* $data * data]} {set mark 0}
    if {[regsub -all -- \\*\\? $data * data]} {set mark 0}
    if {[regsub -all -- \\?\\* $data * data]} {set mark 0}
    if {$mark} {break}
  }
  #audit-fix: the collapsing above only merges *adjacent* wildcard chars. A pattern that alternates
  #  wildcards with single characters (e.g. "*a*a*a*a*a*a*a*a*a*a*") isn't touched by it, and Tcl's
  #  [string match] can take exponential time on such patterns. Since this whole array (up to
  #  bs(limit), default 75000) is scanned with [string match] against every entry below, an
  #  unauthenticated user issuing a masked !seen/!seennick/!lastspoke query is otherwise able to hang
  #  the single-threaded bot. Cap both the pattern length and the number of wildcard characters.
  if {$data == ""} {return "No matches were found."}
  if {[string length $data] > $bs(masksize)} {
    return "Your search mask is too long; please shorten it (max $bs(masksize) characters)."
  }
  #audit5-fix: this loop variable was "ch", the same name as this proc's first argument (the channel/context
  #  later handed to bs_output).  After the loop $ch held the LAST CHARACTER OF THE MASK, so every masked query
  #  was evaluated with a garbage channel context -- records from secret channels were always shown as
  #  "-secret-" even to a query made from inside that channel.  Use a separate name.
  set wc 0 ; foreach wch [split $data ""] {if {$wch == "*" || $wch == "?"} {incr wc}}
  if {$wc > $bs(maskwilds)} {
    return "Your search mask is too complex; please use fewer wildcards."
  }

  set matches [bs_seenmask_core $data $chan]
  set len [llength $matches]
  if {$len == 0} {return "No matches were found."}
  if {$len == 1} {return [bs_output $ch $nick $matches 1]}
  if {$len > 99} {return "I found $len matches to your query; please refine it to see any output."}
  set matches [bs_sort $matches]
  if {$len <= 5} {
    set output [concat I found $len matches to your query (sorted): [join $matches].]
  } {
    set output "I found $len matches to your query.  Here are the 5 most recent (sorted): [join [lrange $matches 0 4]]."
  }
  return [concat $output [bs_output $ch $nick [lindex [split $matches] 0] 1]]
}
#audit3-fix: was "bs_filt [join [lsort ...]]".  Every element arriving here has ALREADY been through bs_filt
#  once, in the caller's own per-item loop (see bs_seenmask's "set match [bs_filt $match]") -- exactly the
#  double-escaping bug audit2-fix already found and fixed for bs_seenmask's own return path (see the comment
#  there: "[Bass]" was becoming "\[Bass\]").  This proc had the identical bug independently: re-running bs_filt
#  over the [join ...] of an already-escaped list escapes every backslash/bracket/brace/quote a SECOND time.
#  The double-escaped nick that comes back as [lindex $matches 0] in bs_output/bs_seenmask's multi-match
#  branches then no longer matches its own (singly-escaped) key in bs_list, so bs_search silently returns 0
#  ("not found") for any nick containing list-special characters -- e.g. the "[Bass]" example this exact file
#  already calls out -- whenever SmartSearch resolves more than one nick for the same host. [lsort] already
#  returns a well-formed Tcl list; no re-escaping is needed or correct here.
proc bs_sort {data} {return [lsort -decreasing -command bs_lsortcmd $data]}
bs_safebind dcc -|- seenstats bs_dccstats
proc bs_dccstats {hand idx args} {putdcc $idx "[bs_stats]"; return 1}
bs_safebind pub -|- [string trim $bs(cmdchar)]bseenstats bs_pubstats
proc bs_pubstats {nick uhost hand chan args} {
  global bs ; if {[bs_flood $nick $uhost] || [lsearch -exact $bs(no_pub) [string tolower $chan]] >= 0 || ($bs(log_only) != "" && [lsearch -exact $bs(log_only) [string tolower $chan]] == -1) || ![bs_channel_enabled $chan]} {return 0} ;#audit3-fix: new per-channel/default toggle gate
  if {[lsearch -exact $bs(quiet_chan) [string tolower $chan]] >= 0} {set target "notice $nick"} {set target "privmsg $chan"} ; puthelp "$target :[bs_stats]" ; return $bs(logqueries)
}
proc bs_stats {} {
  global bs_list bs
  #audit2-fix: [array startsearch] on a variable that is not an array throws.  bs_list only exists once at
  #  least one record has been read or written, so on a fresh install -- exactly when someone is most likely
  #  to type !seenstats to check the script is working -- this died with an uncaught Tcl error.
  if {![array exists bs_list] || [array size bs_list] == 0} {return "No seen data available."}
  set id [array startsearch bs_list] ; set bs_record [unixtime] ; set totalm 0
  #audit2-fix: uniqueness was tracked with "lsearch -exact $temp $addy" against a list that grows to one entry
  #  per unique host.  That is O(n^2): at the default bs(limit) of 75000 records it is on the order of a
  #  billion string comparisons, during which the bot's single-threaded event loop is completely blocked -- it
  #  stops responding to the server and can ping-timeout off the network.  Any user could trigger it, from a
  #  channel, with !seenstats.  An array gives the same answer with hashed lookups.
  array set uhosts {}
  while {[array anymore bs_list $id]} {
    set item [array nextelement bs_list $id]
    set tok [lindex $bs_list($item) 2] ; if {$tok == ""} {putlog "Damaged seen record: $item" ; continue}
    if {$tok < $bs_record} {set bs_record $tok ; set name $item}
    set addy [string tolower [maskhost [lindex $bs_list($item) 1]]]
    if {![info exists uhosts($addy)]} {set uhosts($addy) 1 ; incr totalm}
  }
  array donesearch bs_list $id
  if {![info exists name]} {return "No seen data available."}
  return "Currently I am tracking [array size bs_list]/$bs(limit) nicks, which comprise $totalm unique uhosts.  The oldest record is [lindex $bs_list($name) 0]'s, which is from [bs_when $bs_record] ago."
}
bs_safebind dcc -|- chanstats bs_dccchanstats
proc bs_dccchanstats {hand idx args} {
  if {[lindex $args 0] == ""} {set args [console $idx]}
  if {[lindex $args 0] == "*" || [lindex $args 0] == ""} {putdcc $idx "$hand, chanstats requires a channel arg, or a valid console channel." ; return 1}
  set bs_cx "" ; if {![catch {matchattr $hand o|o [lindex $args 0]} bs_ok] && $bs_ok} {set bs_cx [lindex $args 0]}
  putdcc $idx "[bs_chanstats [lindex $args 0] $bs_cx]"
  return 1
}
bs_safebind pub -|- [string trim $bs(cmdchar)]bchanstats bs_pubchanstats
proc bs_pubchanstats {nick uhost hand chan args} {
  global bs ; set chan [string tolower $chan]
  if {[bs_flood $nick $uhost] || [lsearch -exact $bs(no_pub) $chan] >= 0 || ($bs(log_only) != "" && [lsearch -exact $bs(log_only) [string tolower $chan]] == -1) || ![bs_channel_enabled $chan]} {return 0} ;#audit3-fix: new per-channel/default toggle gate
  if {[lsearch -exact $bs(quiet_chan) $chan] >= 0} {set target "notice $nick"} {set target "privmsg $chan"}
  set ctxchan $chan ;#audit5-fix: remember the channel the command was typed in (secret-channel check in bs_chanstats)
  if {[lindex $args 0] != ""} {set chan [lindex $args 0]} ; puthelp "$target :[bs_chanstats $chan $ctxchan]" ; return $bs(logqueries)
}
proc bs_chanstats {chan {ctx ""}} {
  global bs_list ; set chan [string tolower $chan]
  set chan [bs_strip $chan] ; set chan [string range $chan 0 63] ;#audit-fix: arg is echoed to the channel below; strip controls, cap length
  if {![validchan $chan]} {return "I'm not on $chan."}
  #audit5-fix: every other output path in this script masks secret channels ("-secret-"), but chanstats printed the
  #  record count and unique-host count for ANY channel the bot is in, secret ones included, to anyone.  Only answer
  #  for a secret channel when asked from inside it (dcc: by a channel op of it).
  if {![catch {channel get $chan secret} sec] && $sec && ![string equal -nocase $ctx $chan]} {return "I'm not on $chan."}
  if {![array exists bs_list] || [array size bs_list] == 0} {return "No seen data available for $chan."} ;#audit2-fix: see bs_stats -- array startsearch throws on a non-array
  set id [array startsearch bs_list] ; set bs_record [unixtime] ; set totalc 0 ; set totalm 0
  array set uhosts {} ;#audit2-fix: see bs_stats -- this was the same O(n^2) lsearch scan
  while {[array anymore bs_list $id]} {
    set item [array nextelement bs_list $id] ; set time [lindex $bs_list($item) 2] ; if {$time == ""} {continue}
    if {$chan == [string tolower [lindex $bs_list($item) 4]]} {
      if {$time < $bs_record} {set bs_record $time} ; incr totalc
      set addy [string tolower [maskhost [lindex $bs_list($item) 1]]]
      if {![info exists uhosts($addy)]} {set uhosts($addy) 1 ; incr totalm}
    }
  }
  array donesearch bs_list $id ; set total [array size bs_list]
  #audit2-fix: with no records for this channel the old code still printed "is the source of 0% (0/n)" and
  #  "there were 0 unique uhosts seen in the last just a moment", which reads like a broken bot.
  if {$totalc == 0} {return "No seen data available for $chan."}
  return "$chan is the source of [expr {round(100.0*$totalc/$total)}]% ($totalc/$total) of the seen database entries.  In $chan, there were a total of $totalm unique uhosts seen in the last [bs_when $bs_record]."
}
#audit5-fix: this loop ran at global scope with the variable name "chan", clobbering any global $chan another
#  script keeps (and leaving it set for the life of the bot).  Use a private name and unset it.
foreach bs_c [string tolower [channels]] {if {![info exists bs_botidle($bs_c)]} {set bs_botidle($bs_c) [unixtime]}}
catch {unset bs_c}
bs_safebind join -|- * bs_join_botidle
proc bs_join_botidle {nick uhost hand chan} {
  global bs_botidle botnick
  #audit2-fix: was a case-sensitive ==, so a server or service that hands the nick back in different case
  #  (or a bot whose nick got case-mangled on a reconnect) never refreshed its own idle baseline, and
  #  !lastspoke then reported "hasn't uttered a word since I joined" against a stale join time forever.
  if {[string equal -nocase $nick $botnick]} {
   set bs_botidle([string tolower $chan]) [unixtime]
  }
}
#audit2-fix: this proc used to be called plain "lastspoke" -- an unprefixed name in the global namespace of a
#  bot that may well be running another script with its own lastspoke.  Whichever loaded last silently won.
bs_safebind pub -|- [string trim $bs(cmdchar)]blastspoke bs_lastspoke

#bugfix: fixed lastspoke to handle [blah] nicks better (c)
proc bs_lastspoke {nick uhost hand chan args} {
  global bs botnick bs_botidle
  set chan [string tolower $chan] ; if {[bs_flood $nick $uhost] || [lsearch -exact $bs(no_pub) $chan] >= 0 || ($bs(log_only) != "" && [lsearch -exact $bs(log_only) $chan] == -1) || ![bs_channel_enabled $chan]} {return 0} ;#audit3-fix: new per-channel/default toggle gate
  if {![info exists bs_botidle($chan)]} {set bs_botidle($chan) [unixtime]}  ;#audit-fix: guard unset botidle
  if {[lsearch -exact $bs(quiet_chan) $chan] >= 0} {set target "notice $nick"} {set target "privmsg $chan"}
  set data [lindex [bs_filt [join $args]] 0]
  set ldata [string tolower $data]
  if {$data == ""} {puthelp "$target :Usage: [string trim $bs(cmdchar)]blastspoke <nick>" ; return $bs(logqueries)} ;#audit2-fix: onchan "" below is meaningless
  #audit5-fix: $data is a user-supplied glob that is matched with [lsearch -glob] against every nick on the
  #  channel -- the same backtracking-glob exposure the masked !seen query is capped against.  Apply the same caps.
  if {[string length $data] > $bs(masksize)} {puthelp "$target :$nick, that nick/mask is too long." ; return $bs(logqueries)}
  set bs_wc 0 ; foreach bs_wch [split $data ""] {if {$bs_wch == "*" || $bs_wch == "?"} {incr bs_wc}}
  if {$bs_wc > $bs(maskwilds)} {puthelp "$target :$nick, please use fewer wildcards." ; return $bs(logqueries)}
  if {[string match *\** $data]} {
    set chanlist [string tolower [chanlist $chan]]
    if {[lsearch -glob $chanlist $ldata] > -1} {set data [lindex [chanlist $chan] [lsearch -glob $chanlist $ldata]] ; set ldata [string tolower $data]}
  }
  if {[onchan $data $chan]} {
    if {$ldata == [string tolower $botnick]} {puthelp "$target :$nick, must you waste my time?" ; return $bs(logqueries)}
    set time [getchanidle $data $chan] ; set bottime [expr {([unixtime] - $bs_botidle($chan))/60}]
    if {$time < $bottime} {
      if {$time > 0} {set diftime [bs_when [expr {[unixtime] - $time*60 - 15}]]} {set diftime "less than a minute"}
      puthelp "$target :$data last uttered a word on $chan $diftime ago."
    } {
      set diftime [bs_when $bs_botidle($chan)]
      puthelp "$target :$data hasn't uttered a word since I joined $chan $diftime ago."
    }
  } else {
    set spoke [bs_spoke_text $chan $data]
    if {$spoke != ""} {puthelp "$target :$nick, $data is not on $chan right now. $spoke"} {puthelp "$target :$nick, $data is not on $chan right now."}
  }
  return $bs(logqueries)
}
#bseenhelp: public help index/topic detail, answered by notice.  Gated like the other public commands (flood,
#  no_pub, log_only) but deliberately NOT by the per-channel enable/disable toggle, so users on a disabled
#  channel can still read how it works.  The topic is user-supplied and only ever matched against the fixed
#  list below / echoed after a length cut and bs_filt, never used as a key or in a command.
bs_safebind pub -|- [string trim $bs(cmdchar)]bseenhelp bs_pubhelp
proc bs_pubhelp {nick uhost hand chan args} {
  global bs
  set chan [string tolower $chan]
  if {[bs_flood $nick $uhost] || [lsearch -exact $bs(no_pub) $chan] >= 0 || ($bs(log_only) != "" && [lsearch -exact $bs(log_only) $chan] == -1)} {return 0}
  set c [string trim $bs(cmdchar)]
  set topic [string tolower [lindex [bs_filt [join $args]] 0]]
  switch -- $topic {
    "" {
      puthelp "notice $nick :###  bseen help          $bs(version)"
      puthelp "notice $nick :   Use \002${c}bseenhelp\002 <topic> for details.  Topics:"
      puthelp "notice $nick :     \002${c}bseen\002 <query> \[#chan\]   last-seen lookup: nicks, wildcard masks"
      puthelp "notice $nick :     \002${c}bseennick\002 <nick>        exact-nick lookup (skips SmartSearch)"
      puthelp "notice $nick :     \002${c}blastspoke\002 <nick>       how long a nick has been silent"
      puthelp "notice $nick :     \002${c}bseenstats\002              status of the seen database"
      puthelp "notice $nick :     \002${c}bchanstats\002 <chan>       usage statistics for a channel"
      puthelp "notice $nick :     \002${c}bseen\002 enable|disable|active   per-channel on/off (ops/bot masters)"
    }
    seen - bseen {
      puthelp "notice $nick :###  \002${c}bseen\002 <query> \[#chan\]          $bs(version)"
      puthelp "notice $nick :   Queries can be in the following formats:"
      puthelp "notice $nick :     'regular':  \002${c}bseen\002 lamer   (SmartSearch also reports other nicks used from the same host)"
      puthelp "notice $nick :     'masked':   \002${c}bseen\002 *l?mer*; \002${c}bseen\002 *.lame.com; \002${c}bseen\002 *.edu #mychan"
      puthelp "notice $nick :   A mask may be up to $bs(masksize) characters and use at most $bs(maskwilds) wildcards."
      puthelp "notice $nick :   See also: bseennick, blastspoke, bseenstats, bchanstats"
    }
    seennick - bseennick {
      puthelp "notice $nick :###  \002${c}bseennick\002 <nick>          $bs(version)"
      puthelp "notice $nick :   Same as seen, but looks up exactly the nick you give and skips SmartSearch"
      puthelp "notice $nick :   (which otherwise also reports other nicks used from the same host)."
    }
    lastspoke - blastspoke {
      puthelp "notice $nick :###  \002${c}blastspoke\002 <nick>          $bs(version)"
      puthelp "notice $nick :   Channel command only.  Reports how long a nick currently on the channel has"
      puthelp "notice $nick :   been silent.  <nick> may contain wildcards; the first match is used.  If the nick"
      puthelp "notice $nick :   has left, it says when and where they last spoke (also shown by \002${c}bseen\002)."
    }
    seenstats - bseenstats {
      puthelp "notice $nick :###  \002${c}bseenstats\002          $bs(version)"
      puthelp "notice $nick :   Returns the status of the bseen database."
    }
    chanstats - bchanstats {
      puthelp "notice $nick :###  \002${c}bchanstats\002 \[#chan\]          $bs(version)"
      puthelp "notice $nick :   Returns the usage statistics of the channel in the seen database."
    }
    enable - disable - active {
      puthelp "notice $nick :###  \002${c}bseen\002 enable|disable|active \[#channel|default|*\]          $bs(version)"
      puthelp "notice $nick :   enable/disable (channel ops or bot masters) turn bseen's public commands on or off."
      puthelp "notice $nick :   No argument = this channel; * = every channel the bot is on; default = what new channels start with."
      puthelp "notice $nick :   active (anyone) reports the current state.  Settings persist across rehash/restart."
    }
    default {
      puthelp "notice $nick :$nick, no bseen help topic \"[string range $topic 0 30]\" -- type \002${c}bseenhelp\002 for the list."
    }
  }
  return $bs(logqueries)
}
bs_safebind dcc -|- seenversion bs_version
proc bs_version {hand idx args} {global bs ; putdcc $idx "###  Bass's Seen script, $bs(version)." ; return 1}
bs_safebind dcc -|- help bs_help_dcc
proc bs_help_dcc {hand idx args} {
  global bs
  switch -- [join $args] {
    seen {
      putdcc $idx "###  seen <query> \[chan\]          $bs(version)" ; putdcc $idx "   Queries can be in the following formats:"
      putdcc $idx "     'regular':  seen lamer; seen lamest " ; putdcc $idx "     'masked':   seen *l?mer*; seen *.lame.com; seen *.edu #mychan"
      putdcc $idx "   A mask may be up to $bs(masksize) characters and use at most $bs(maskwilds) wildcards."
      putdcc $idx "   See also:  seennick, seenstats, chanstats, seenversion, unseen"
      #audit4-fix: this subcommand only runs through bs_pubreq, not dcc, so say so.
      putdcc $idx "   Channel ops/bot masters (public channel command only):  seen enable|disable|active \[#channel|default|*\]"
    }
    seennick {
      putdcc $idx "###  seennick <nick>          $bs(version)"
      putdcc $idx "   Same as seen, but looks up exactly the nick you give and skips SmartSearch"
      putdcc $idx "   (which otherwise also reports other nicks used from the same host)."
    }
    lastspoke {
      putdcc $idx "###  [string trim $bs(cmdchar)]blastspoke <nick>          $bs(version)"
      putdcc $idx "   Channel command only.  Reports how long a nick currently on the channel has been silent."
    }
    chanstats {putdcc $idx "###  chanstats <chan>" ; putdcc $idx "   Returns the usage statistics of #chan in the seen database."}
    seenstats {putdcc $idx "###  seenstats          $bs(version)" ; putdcc $idx "   Returns the status of the bseen database."}
    seenversion {putdcc $idx "###  seenversion          $bs(version)" ; putdcc $idx "   Reports which version of the seen script is loaded."}
    unseen {
      #audit2-fix: a non-owner asking for this help got an empty reply and "return 1" swallowed it, instead of
      #  falling through to the bot's own help like every other unknown topic.
      if {![matchattr $hand n]} {*dcc:help $hand $idx [join $args] ; return 0}
      putdcc $idx "###  unseen <chan>          $bs(version)" ; putdcc $idx "   Deletes all <chan> entries from the bseen database."
    }
    default {*dcc:help $hand $idx [join $args] ; return 0}
  } ; return 1
}
