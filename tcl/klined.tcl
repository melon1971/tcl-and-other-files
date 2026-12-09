#
# KLined.TCL - Version 1.0
# By Ian Kaney - ikaney@uk.defiant.org
#
# Even at the best of times, your bot will get k-lined by one operator or
# another on a server you're running your bot on. This script will 'hopefully'
# handle this by removing it from your bot's server list when it detects
# you've been k-lined there. Thus, stopping IRC server admins getting
# rather peeved at the constant connects from your host.
#
# USAGE:
#      The actual handling of removing the server from your server list
#      and writing it to the 'klines' file is handled automatically when
#      your bot receives the k-line signal, but there are some DCC commands
#      that have been added, these are:
#
#      .klines - Lists the 'klines' file showing servers that your bot
#                has registered as being k-lined on.
#     .unkline <server> - Removes the k-line from the server *joke* ;)
#                         Actually, this removes the server from the list
#                         of servers to remove.
#

# Bindings
# ---
bind load - server remove_kservers
bind raw - 465 woah_klined
bind dcc n klines list_kservers
bind dcc n unkline unkline_server

# Variables
# ---
# Change this to suite your tastes - if you can't be bothered, or
# don't know how, leave it.
set kfile "klines"

proc list_kservers {handle idx args} {
global kfile

putcmdlog "#$handle# klines"
set kservers [kl_read]
if {[llength $kservers] == 0} {
  putdcc $idx "No k-lined servers."
  return 0
  }
putdcc $idx "My k-lined server list:\n"
foreach tmp $kservers {
  putdcc $idx $tmp
  }
}

proc unkline_server {handle idx args} {
global kfile

set rem [string trim [lindex $args 0]]

putcmdlog "#$handle# unkline $rem"

set kservers [kl_read]

set fd [open $kfile w]
set flag "0"

foreach tmp $kservers {
  if {$tmp == $rem} {
  set flag "1"
  }
  if {$tmp != $rem} {
     puts $fd $tmp
     }
  }
close $fd
if {$flag == "0"} {
  putdcc $idx "Could not find $rem in the k-lined server list."
  }
if {$flag == "1"} {
  putdcc $idx "Removed server $rem from k-lined server list."
  }
}

# 2026-12 fix: Eggdrop 1.9 and newer have no "servers" list any more, so the
# script could not remove anything.  It now uses the "server" command there and
# keeps the old way for older bots.
proc kl_drop {from} {
  global servers
  set from [string tolower [string trim $from]]
  # an empty line in the file must never match every server
  if {$from eq ""} {return 0}
  set n 0
  if {[info commands server] ne ""} {
    if {[catch {server list} all]} {return 0}
    foreach s $all {
      set host [lindex $s 0]
      if {[string tolower $host] ne $from} {continue}
      if {![catch {server remove $host [lindex $s 1]}]} {incr n}
    }
  } elseif {[info exists servers]} {
    set keep {}
    foreach s $servers {
      if {[string tolower [lindex [split $s :] 0]] eq $from} {incr n} else {lappend keep $s}
    }
    set servers $keep
  }
  if {$n} {putlog "Removed server: $from"}
  return $n
}

proc kl_read {} {
  global kfile
  set l {}
  if {![catch {open $kfile r} fd]} {
    foreach s [split [read $fd] \n] {if {[set s [string trim $s]] ne ""} {lappend l $s}}
    close $fd
  }
  return $l
}

proc remove_kservers {module} {
  foreach s [kl_read] {kl_drop $s}
  return 1
}

proc woah_klined {from keyword arg} {
  global kfile
  if {[lsearch -exact [kl_read] $from] < 0 && ![catch {open $kfile a} fd]} {
    puts $fd $from
    close $fd
  }
  kl_drop $from
  return 0
}

putlog "TCL loaded: k-lined"
remove_kservers server
