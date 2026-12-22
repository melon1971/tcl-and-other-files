# Copyright (C) 2026 Eggdrop Scripts Project
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

# uptime.tcl - replies with the bot's uptime on !online
# Notes:
#  - Eggdrop clears all binds on .rehash/.restart, so no duplicate triggers.
#  - Includes a per-channel cooldown to prevent flood abuse.

namespace eval uptime {
  variable cooldown 10   ;# seconds between replies per channel
  variable last
  array set last {}
}

catch {unbind pub - !online uptime::pub}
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
  if {![info exists uptime] || ![string is wideinteger -strict $uptime]} {
    putserv "PRIVMSG $chan :Uptime unavailable."
    return 1
  }

  set secs [expr {$now - $uptime}]
  if {$secs < 0} { set secs 0 }
  putserv "PRIVMSG $chan :Uptime: [duration $secs]"
  return 1
}

putlog "uptime.tcl loaded"
