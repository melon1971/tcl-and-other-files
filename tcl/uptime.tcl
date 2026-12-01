# uptime.tcl - replies with the bot's uptime on !online
# Notes:
#  - Eggdrop clears all binds on .rehash/.restart, so no duplicate triggers.
#  - Includes a per-channel cooldown to prevent flood abuse.

namespace eval uptime {
  variable cooldown 10   ;# seconds between replies per channel
  variable last
  array set last {}
}

bind pub - !online uptime::pub

proc uptime::pub {nick uhost hand chan text} {
  global uptime
  variable cooldown
  variable last

  set now [clock seconds]
  set key [string tolower $chan]

  # flood protection
  if {[info exists last($key)] && ($now - $last($key)) < $cooldown} {
    return 1
  }
  set last($key) $now

  # make sure the bot's start-time variable exists and is numeric
  if {![info exists uptime] || ![string is integer -strict $uptime]} {
    putserv "PRIVMSG $chan :Uptime unavailable."
    return 1
  }

  set secs [expr {$now - $uptime}]
  if {$secs < 0} { set secs 0 }
  putserv "PRIVMSG $chan :Uptime: [duration $secs]"
  return 1
}

putlog "uptime.tcl loaded"
