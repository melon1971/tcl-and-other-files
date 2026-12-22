 ###############################################################################
#
# Duck Hunt
# v2.11 (11/04/2016)  (c)2015-2016 Menz Agitat
#
# IRC: irc.epiknet.org  #boulets / #eggdrop
#
# My scripts can be downloaded from http://www.eggdrop.fr
# You can also find all the news about my releases at
# http://www.boulets.oqp.me/tcl/scripts/index.html
#
# Thanks to Mon who gave me the idea for this script, to Destiny for the
# intensive beta-testing and quite a few ideas, and to Frédéric for also quite
# a few ideas and for making the included background (duck_background.png).
#
 ###############################################################################

#
# Description
#
# Duck Hunt is an FPS for IRC.
# From time to time, a duck takes flight and players must shoot it down as
# quickly as possible.
#
# Please check that the settings in the configuration section below suit
#	you, as well as the settings contained in the file
# Duck_Hunt.cfg.
#
# !duckhunthelp [topic] gives command help (topics: shoot, reload, stats, shop,
# unarm, lastduck, admin, output).
#
# The output_mode setting below decides where the replies meant for one player
# go, so they don't flood the channel: the !duckhunthelp text, the !stat
# output and the !shop replies.
#   notice    NOTICE to the player only (default)
#   msg       private message to the player only
#   channel   PRIVMSG in the channel
#   chnotice  NOTICE to the whole channel
# The rest of the gameplay (flights, shots, reload, unarm/rearm, ...) is
# untouched and works exactly as before. Ops (+m, +n or +o) can change the
# mode live with "!duckhunthelp output <mode>" (until the next rehash).
#
 ###############################################################################

#
# License
#
#		This work is licensed under the Creative Commons
#		Attribution-NonCommercial-ShareAlike 3.0 Unported License available online at
#		http://creativecommons.org/licenses/by-nc-sa/3.0/ or by mail to
#		Creative Commons, 171 Second Street, Suite 300, San Francisco, California
#		94105, USA.
#		You can also view the French version here:
#		http://creativecommons.org/licenses/by-nc-sa/3.0/deed.fr
#
 ###############################################################################

# saved data lives in <eggdrop>/data, see datadir.tcl
source [file join [file dirname [file normalize [info script]]] datadir.tcl]
if {[::tcl::info::commands ::DuckHunt::uninstall] eq "::DuckHunt::uninstall"} { ::DuckHunt::uninstall }
if { [catch { package require Tcl 8.5 }] } { putloglev o * "\00304\[Duck Hunt - error\]\003 Duck Hunt requires Tcl 8.5 (or later) to be installed in order to work. Your current Tcl version is\00304 ${::tcl_version}\003." ; return }
if { [catch { package require msgcat }] } { putloglev o * "\00304\[Duck Hunt - error\]\003 Duck Hunt requires the msgcat package in order to work. Loading of the script has been aborted." ; return }
namespace eval ::DuckHunt {



 ###############################################################################
### Configuration
 ###############################################################################

	# Location and name of the configuration file.
	variable config_file [file join [::datadir::dir duckhunt scripts/duck_hunt/Duck_Hunt.cfg] Duck_Hunt.cfg]
	
	#####  ####  LANGUAGE  ##############################################################

	# Language of the script's messages ( fr = français / en = english )
	# Note: This is a global setting of your Eggdrop; this parameter is
	#	placed here for your convenience but you must make sure it is
	# set the same way everywhere.
	# In practice, you cannot set one script's language to "fr" and
	# another's to "en".
	::msgcat::mclocale "en"

	# Location of the language files.
	variable language_files_directory "scripts/duck_hunt/language"
	

	# You will find the rest of the configuration settings in the file
	# designated by the config_file parameter (see above).

	#####  ####  HELP  ##################################################################

	# Trigger and auth flags for the built-in help command. These have safe
	# defaults below, but you may also set ::DuckHunt::help_cmd / help_auth
	# in Duck_Hunt.cfg to override them.
	variable help_cmd "!duckhunthelp"
	variable help_auth "-|-"

	# Where replies meant for ONE player go: the !duckhunthelp text, !stat and
	# !shop (the rest of the gameplay is not affected):
	#   notice | msg | channel | chnotice
	# Can also be set in Duck_Hunt.cfg, which is read after this file.
	variable output_mode "notice"

	#####  ####  PER-CHANNEL ADMIN  #####################################################

	# Trigger and auth flags for a thin convenience command over the
	# script's own EXISTING per-channel scoping mechanism: the "DuckHunt"
	# channel flag (.chanset #channel +/-DuckHunt), which every gameplay
	# check already consults ([channel get $chan DuckHunt]) and which
	# method 2's chanset_call trace already reacts to live (scheduling or
	# tearing down that channel's flights the moment the flag changes).
	# This command does not add a second, parallel toggle system -- it
	# just calls the same "channel set" the real .chanset command does, so
	# it lists/flips the SAME flag, in bulk across every channel the bot
	# is on if wanted. Same safe-default pattern as help_cmd/help_auth
	# above; may also be set in Duck_Hunt.cfg.
	variable chans_cmd  "!duckchans"
	variable chans_auth "mno|mnol"

	# Ducks in flight saved at shutdown (see save_flights_on_shutdown) are
	# only restored if the bot is back within this many seconds.
	variable flights_file_max_age 3600

	# Flood limit for the help command ("requests:seconds", same format as
	# the flood_* settings in Duck_Hunt.cfg, which may override it).
	variable flood_help "3:60"




 ###############################################################################
### End of configuration
 ###############################################################################



	 #############################################################################
	### Initialization
	 #############################################################################
	variable scriptname "Duck Hunt"
	variable version "2.11.20160411"
	setudef flag DuckHunt
	setudef str DuckHunt-LastDuck
	setudef str DuckHunt-PiecesOfBread
	# Loading the language files.
	::msgcat::mcload [file join $::DuckHunt::language_files_directory]
	# Reading the configuration.
	if { [file exists $::DuckHunt::config_file] } {
		eval [list source $::DuckHunt::config_file]
	} else {
		# Message: "\00304\[%s - error\]\003 The configuration file was not found at the specified location ( %s ). Loading of the script has been aborted."
		putloglev o * [::msgcat::mc m180 $::DuckHunt::scriptname $::DuckHunt::config_file]
		namespace delete ::DuckHunt
		return
	}
	# Validate the help output mode (it may have been overridden in the cfg).
	variable output_mode
	set output_mode [::tcl::string::tolower [::tcl::string::trim $output_mode]]
	if { $output_mode ni {notice msg channel chnotice} } {
		putloglev o * "\00304\[Duck Hunt - error\]\003 output_mode must be notice, msg, channel or chnotice; using notice."
		set output_mode "notice"
	}
	# Uninstall procedure: the script fully uninstalls itself before
	# every rehash or whenever it is re-read by means of the "source" command
	# or otherwise.
	proc uninstall {args} {
		# Message: "Deallocating resources of %s..."
		putlog [::msgcat::mc m0 $::DuckHunt::scriptname]
		foreach binding [lsearch -inline -all -regexp [binds *[set ns [::tcl::string::range [namespace current] 2 end]]*] " \{?(::)?$ns"] {
			unbind [lindex $binding 0] [lindex $binding 1] [lindex $binding 2] [lindex $binding 4]
		}
		# Before the timers below are killed, remember the ones a reload must
		# not lose: ducks already in flight and pending launches from a duck
		# call or mechanical duck, both paid for in xp. Every rehash used to
		# cancel them silently. They are restored once the script has loaded
		# again (see the end of this file); .restart/.die go through a file
		# instead (see save_flights_on_shutdown).
		set ::DuckHunt_rehash_carry [::DuckHunt::snapshot_flights]
		foreach running_utimer [utimers] {
			if { [::tcl::string::match "*[namespace current]::*" [lindex $running_utimer 1]] } { killutimer [lindex $running_utimer 2] }
		}
		foreach running_timer [timers] {
			if { [::tcl::string::match "*[namespace current]::*" [lindex $running_timer 1]] } { killtimer [lindex $running_timer 2] }
		}
		# msgcat keeps its catalog as locale -> namespace on Tcl 8.5 but as
		# namespace -> locale on 8.6 (msgcat 1.6+); only the 8.5 layout was
		# handled, so on 8.6 the messages were never released.
		if { [::tcl::info::commands ::msgcat::mcforgetpackage] ne "" } {
			namespace eval [namespace current] { ::msgcat::mcforgetpackage }
		} elseif { [::tcl::dict::exists $::msgcat::Msgs [::msgcat::mclocale] [namespace current]] } {
			::tcl::dict::unset ::msgcat::Msgs [::msgcat::mclocale] [namespace current]
		}
		if { [::tcl::info::exists ::DuckHunt::method] && $::DuckHunt::method == 2 } {
			uplevel #0 [list trace remove execution *dcc:chanset leave ::DuckHunt::chanset_call]
			uplevel #0 [list trace remove execution channel leave ::DuckHunt::chanset_call]
		}
		namespace delete ::DuckHunt
	}
	set ::DuckHunt::duck_sessions {}
	set ::DuckHunt::db_sessions 0
	set ::DuckHunt::db_unreadable 0
	set ::DuckHunt::write_fd ""
	if { $::DuckHunt::max_line_length <= 9 } {
		set ::DuckHunt::max_line_length 10
	}
	array set ::DuckHunt::pending_transfers {}
	set ::DuckHunt::post_init_done 0
}

 ###############################################################################
### Hook of the DCC and Tcl commands related to enabling and
### disabling a flag on a channel, in order to readjust the flight
### scheduling if method = 2.
 ###############################################################################
if { $::DuckHunt::method == 2 } {
	uplevel #0 [list trace add execution *dcc:chanset leave ::DuckHunt::chanset_call]
	uplevel #0 [list trace add execution channel leave ::DuckHunt::chanset_call]
	proc ::DuckHunt::chanset_call {command errorcode result operation} {
		if { !$errorcode } {
			set lower_command [::tcl::string::tolower $command]
			if { [lindex $lower_command 0] eq "*dcc:chanset" } {
				lassign [lindex $command 3] chan flag
				::DuckHunt::apply_planification_change $chan $flag
			} elseif { [lindex $lower_command 1] eq "set" } {
				lassign $command {} {} chan flag
				::DuckHunt::apply_planification_change $chan $flag
			}
		}
	}
	proc ::DuckHunt::apply_planification_change {chan flag} {
		if { [::tcl::string::equal -nocase $flag "+DuckHunt"] } {
			::DuckHunt::plan_out_flights $chan
		} elseif { [::tcl::string::equal -nocase $flag "-DuckHunt"] } {
			if { [::tcl::dict::exists $::DuckHunt::binds_tables $chan] } {
				foreach current_bind [::tcl::dict::get $::DuckHunt::binds_tables $chan] {
					unbind {*}$current_bind
				}
				::tcl::dict::unset ::DuckHunt::binds_tables $chan
			}
			# Kill any active duck sessions on this chan so in-flight ducks
			# don't continue posting to channel after the flag is cleared.
			if { [::tcl::dict::exists $::DuckHunt::duck_sessions $chan] } {
				foreach session [::tcl::dict::get $::DuckHunt::duck_sessions $chan] {
					catch { killutimer [lindex $session 0] }
				}
				::tcl::dict::unset ::DuckHunt::duck_sessions $chan
			}
		}
	}
}

 ###############################################################################
### Removes duck-session and channel-bind bookkeeping for channels the bot
### is no longer on, so parting a channel doesn't leak dict entries and
### orphaned timer IDs for the life of the process.
 ###############################################################################
proc ::DuckHunt::prune_stale_channel_state {current_chans} {
	if { [::tcl::info::exists ::DuckHunt::duck_sessions] } {
		foreach chan [::tcl::dict::keys $::DuckHunt::duck_sessions] {
			if { $chan ni $current_chans } {
				foreach session [::tcl::dict::get $::DuckHunt::duck_sessions $chan] {
					catch { killutimer [lindex $session 0] }
				}
				::tcl::dict::unset ::DuckHunt::duck_sessions $chan
			}
		}
	}
	if { [::tcl::info::exists ::DuckHunt::binds_tables] } {
		foreach chan [::tcl::dict::keys $::DuckHunt::binds_tables] {
			if { $chan ni $current_chans } {
				foreach current_bind [::tcl::dict::get $::DuckHunt::binds_tables $chan] {
					catch { unbind {*}$current_bind }
				}
				::tcl::dict::unset ::DuckHunt::binds_tables $chan
			}
		}
	}
}

 ###############################################################################
### Every minute, we search the bushes to see whether a duck is hiding
### there. (if method = 1)
 ###############################################################################
proc ::DuckHunt::check_bushes_for_duck {args} {
	::DuckHunt::prune_stale_channel_state [channels]
	foreach chan [channels] {
		if { [set num_pieces_of_bread [llength [channel get $chan DuckHunt-PiecesOfBread]]] != 0 } {
			set extra_ducks $num_pieces_of_bread
		} else {
			set extra_ducks 0
		}
		if {
			([channel get $chan DuckHunt])
			&& ([strftime "%H" [unixtime]] ni $::DuckHunt::duck_sleep_hours)
			&& ([expr {int(rand() * (1440 - ([llength $::DuckHunt::duck_sleep_hours] * 60))) + 1}] <= [expr {$::DuckHunt::number_of_ducks_per_day + $extra_ducks}])
		} then {
			::DuckHunt::duck_soaring $chan - 0 - - - - - -
		}
	}
}

 ###############################################################################
### Reset / scheduling of the flight times (if method = 2).
 ###############################################################################
proc ::DuckHunt::plan_out_flights {args} {
	# args is empty when called directly, 1 element (chan/flag) from internal
	# calls, or 6 elements (min hour mday month year handle) from a time bind.
	# Original code checked for 5 args but eggdrop time binds pass 6.
	if { [llength $args] in {0 5 6} } {
		set chans_to_process [channels]
		::DuckHunt::prune_stale_channel_state $chans_to_process
	} else {
		set chans_to_process [lindex $args 0]
	}
	foreach chan $chans_to_process {
		# We remove any schedules related to the previous day.
		# We do this even on channels where the DuckHunt flag is not enabled,
		# because it may have been disabled since the last scheduling.
		if { [::tcl::dict::exists $::DuckHunt::binds_tables $chan] } {
			foreach current_bind [::tcl::dict::get $::DuckHunt::binds_tables $chan] {
				unbind {*}$current_bind
			}
			::tcl::dict::unset ::DuckHunt::binds_tables $chan
		}
		::tcl::dict::set ::DuckHunt::binds_tables $chan {}
		# We schedule the ducks' flight times.
		if { [channel get $chan DuckHunt] } {
			set hours_reference_list {00 01 02 03 04 05 06 07 08 09 10 11 12 13 14 15 16 17 18 19 20 21 22 23}
			# We exclude the ducks' sleeping hours.
			foreach sleep_hour $::DuckHunt::duck_sleep_hours {
				set hours_reference_list [lsearch -all -inline -not -exact $hours_reference_list $sleep_hour]
			}
			set hours_list $hours_reference_list
			if { [set num_pieces_of_bread [llength [channel get $chan DuckHunt-PiecesOfBread]]] != 0 } {
				set ducks_per_day [expr {$::DuckHunt::number_of_ducks_per_day + $num_pieces_of_bread}]
			} else {
				set ducks_per_day $::DuckHunt::number_of_ducks_per_day
			}
			# When bread is added, we keep the nearest time from the current
			# schedule in the new schedule, in order to avoid frequent
			# rescheduling having the effect of making ducks
			# scarcer.
			set time_to_keep ""
			# BUG FIX: "&&" binds tighter than "||" in Tcl's expr, so the
			# original grouping here was ($added) || (($expired && $num>0) &&
			# $post_init_done) -- i.e. the post_init_done guard applied ONLY to
			# the bread_expired branch. A piece of bread bought before the first
			# planning pass has run therefore fell straight through to the
			# dict get on planned_soarings below, which at that point does not
			# exist yet (it is only created further down this proc), aborting
			# the purchase with "can't read planned_soarings: no such variable"
			# after the player's xp had already been deducted. The guard now
			# covers both branches, as the surrounding code plainly intends.
			if {
				(([lindex $args 1] eq "bread_added")
				|| (([lindex $args 1] eq "bread_expired")
				&& ($num_pieces_of_bread > 0)))
				&& ($::DuckHunt::post_init_done)
				&& ([::tcl::dict::exists $::DuckHunt::planned_soarings $chan])
			} then {
				set current_time [strftime "%H,%M" [unixtime]]
				foreach scanned_time [lsort [::tcl::dict::get $::DuckHunt::planned_soarings $chan]] {
					regsub {:} $scanned_time {,} comparable_time
					if { $comparable_time > $current_time } {
						set time_to_keep $scanned_time
						break
					}
				}
			}
			::tcl::dict::set ::DuckHunt::planned_soarings $chan {}
			for { set duck_number 1 } { $duck_number <= $ducks_per_day } { incr duck_number } {
				if {
					($time_to_keep ne "")
					&& ($duck_number == 1)
				} then {
					lassign [split $time_to_keep ":"] chosen_hour chosen_minutes
				} else {
					set chosen_hour [lindex $hours_list [set hour_index [rand [llength $hours_list]]]]
					set hours_list [lreplace $hours_list $hour_index $hour_index]
					if { ![llength $hours_list] } {
						set hours_list $hours_reference_list
					}
					set chosen_minutes [lindex {00 01 02 03 04 05 06 07 08 09 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59} [rand 60]]
					# If by bad luck the selected time is 00:00, the bind won't be able
					# to trigger, so we shift it by one minute in that case.
					if {
						($chosen_hour == 0)
						&& ($chosen_minutes == 0)
					} then {
						set chosen_minutes 01
					}
				}
				set current_bind [list time "-|-" "$chosen_minutes $chosen_hour * * *" [list ::DuckHunt::duck_soaring $chan - 0 -]]
				# If a bind already exists at this time, we change the minutes.
				while { $current_bind in [::tcl::dict::get $::DuckHunt::binds_tables $chan] } {
					set current_bind [list time "-|-" "[set chosen_minutes [lindex {00 01 02 03 04 05 06 07 08 09 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59} [rand 60]]] $chosen_hour * * *" [list ::DuckHunt::duck_soaring $chan - 0 -]]
				}
				bind {*}$current_bind
				::tcl::dict::lappend ::DuckHunt::binds_tables $chan $current_bind
				::tcl::dict::lappend ::DuckHunt::planned_soarings $chan "${chosen_hour}:$chosen_minutes"
			}
		}
	}
}

 ###############################################################################
### A duck takes flight.
### $args receives 4 arguments for a manual launch: {chan is_golden_duck is_fake_duck fake_duck_author}
### or 9 for an automatic launch: {chan is_golden_duck is_fake_duck fake_duck_author min hour day month year}
### Is_golden_duck can be 0, 1 or -
### If is_golden_duck is - then we decide randomly.
### Is_fake_duck can be 0 or 1
### Fake_duck_author contains the name of the player who bought the fake duck.
 ###############################################################################
proc ::DuckHunt::duck_soaring {args} {
	lassign $args chan is_golden_duck is_fake_duck fake_duck_author
	# If the DuckHunt flag was cleared before this timer fired, abort.
	if { ![channel get $chan DuckHunt] } { return }
	# Protection against multiple launches in case of Eggdrop timer
	# drift.
	if {
		([set current_time [unixtime]] eq [channel get $chan DuckHunt-LastDuck])
		&& ([llength $args] == 9)
	} then {
		return
	} else {
		# We decide whether or not this is a golden duck.
		if { $is_golden_duck eq "-" } {
			if { [expr {int(rand() * $::DuckHunt::number_of_ducks_per_day) + 1}] <= $::DuckHunt::approx_number_of_golden_ducks_per_day } {
				set is_golden_duck 1
			} else {
				set is_golden_duck 0
			}
		}
		if { $is_golden_duck } {
			set HP [expr {int(rand() * ($::DuckHunt::golden_duck_max_HP - $::DuckHunt::golden_duck_min_HP + 1) + $::DuckHunt::golden_duck_min_HP)}]
		} else {
			set HP 1
		}
		# We warn the players who own a duck detector.
		::DuckHunt::read_database
		if { [::tcl::dict::exists $::DuckHunt::player_data $chan] } {
			set some_players_have_been_warned 0
			foreach lower_nick [::tcl::dict::keys [::tcl::dict::get $::DuckHunt::player_data $chan]] {
				if { [set item_index [lindex [::DuckHunt::get_item_info $lower_nick $chan "22"] 0]] != -1 } {
					::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace [::DuckHunt::get_data $lower_nick $chan "items"] $item_index $item_index]
					# We check whether the player has a pending stats transfer.
					foreach pending_transfer_hash [array names ::DuckHunt::pending_transfers] {
						lassign $::DuckHunt::pending_transfers($pending_transfer_hash) oldnick newnick
						if {
							([::tcl::string::tolower $oldnick] eq $lower_nick)
							&& ([onchan $newnick $chan])
						} then {
							::DuckHunt::check_for_pending_rename $chan $newnick [set lower_nick [::tcl::string::tolower $newnick]] $pending_transfer_hash
						}
					}
					set some_players_have_been_warned 1
					# Message: "%s > DUCK on %s"
					::DuckHunt::display_output quick NOTICE $lower_nick [::msgcat::mc m351 [::DuckHunt::get_data $lower_nick $chan "nick"] $chan]
				}
			}
			if { $some_players_have_been_warned } {
				::DuckHunt::write_database
			}
		}
		::DuckHunt::purge_db_from_memory
		if { $::DuckHunt::hl_prevention } {
			# Building a unique duck to defeat automation attempts
			# (highlights, scripts, ...)
			# Text: "-.,¸¸.-·°'`'°·-.,¸¸.-·°'`'°·"
			set trail [::msgcat::mc m136]
			set trail_length [::tcl::string::length $trail]
			set quarter_trail_length [expr {int($trail_length / 4)}]
			lappend trail_indexes [set index [rand $trail_length]]
			lappend trail_indexes [set index [expr {($index + $quarter_trail_length) % $trail_length}]]
			lappend trail_indexes [set index [expr {($index + $quarter_trail_length) % $trail_length}]]
			lappend trail_indexes [set index [expr {($index + $quarter_trail_length) % $trail_length}]]
			set trail_indexes [lsort -integer -decreasing $trail_indexes]
			for { set counter 0 } { $counter <= 3 } { incr counter } {
				set trail [::tcl::string::replace $trail [lindex $trail_indexes $counter] [lindex $trail_indexes $counter]]
			}
			# Text: {"\\_O<" "\\_o<" "\\_Õ<" "\\_õ<" "\\_Ô<" "\\_ô<" "\\_Ö<" "\\_ö<" "\\_Ø<" "\\_ø<" "\\_Ò<" "\\_ò<" "\\_Ó<" "\\_ó<" "\\_0<" "\\_©<" "\\_@<" "\\_º<" "\\_°<" "\\_^<" (...)}
			set duck [lindex [::msgcat::mc m137] [rand [llength [::msgcat::mc m137]]]]
			# Text: {"QUACK" "QUACK" "QUACK" "QUACK" "QUACK" "KWAK" "KWAK" "KWAAK" "KWAAK" "KWAAAK" "KWAAAK" (...)}
			set cry [lindex [::msgcat::mc m138] [rand [llength [::msgcat::mc m138]]]]
			set output_string "\00314$trail\017 \002$duck\002   \00314$cry\017"
		} else {
			# Message: "\00314-.,¸¸.-·°'`'°·-.,¸¸.-·°'`'°·\017 \002\\_O<\002   \00314QUACK\017"
			set output_string [::msgcat::mc m135]
		}
		::DuckHunt::display_output now PRIVMSG $chan $output_string
		if { [set num_pieces_of_bread [llength [channel get $chan DuckHunt-PiecesOfBread]]] != 0 } {
			set utimer_ID [utimer [expr {$::DuckHunt::escape_time + ($num_pieces_of_bread * 20)}] [list ::DuckHunt::terminate_duck_session $chan 0]]
		} else {
			set utimer_ID [utimer $::DuckHunt::escape_time [list ::DuckHunt::terminate_duck_session $chan 0]]
		}
		# Format of duck_sessions: {utimer_ID flight_time_unixtime_in_ms number_of_missed_shots golden_duck remaining_HP total_HP already_signaled fake_duck fake_duck_author}
		::tcl::dict::lappend ::DuckHunt::duck_sessions $chan [list $utimer_ID [::tcl::clock::milliseconds] 0 $is_golden_duck $HP $HP 0 $is_fake_duck $fake_duck_author]
		channel set $chan DuckHunt-LastDuck $current_time
		if {
			($::DuckHunt::hunting_logs)
			&& ([llength $args] == 9)
		} then {
			if { $is_golden_duck } {
				::DuckHunt::add_to_log $chan $current_time - - - - "golden_duck_soaring" 0 -
			} elseif { $is_fake_duck } {
				::DuckHunt::add_to_log $chan $current_time - - - - "fake_duck_soaring" 0 -
			} else {
				::DuckHunt::add_to_log $chan $current_time - - - - "soaring" 0 -
			}
		}
	}
}

 ###############################################################################
### A duck has been shot down or has escaped.
 ###############################################################################
proc ::DuckHunt::terminate_duck_session {chan has_been_shot} {
	if { [::tcl::dict::exists $::DuckHunt::duck_sessions $chan] } {
		# If the DuckHunt flag was removed mid-flight, silently discard all
		# remaining sessions without posting escape messages to the channel.
		if { ![channel get $chan DuckHunt] } {
			foreach session [::tcl::dict::get $::DuckHunt::duck_sessions $chan] {
				catch { killutimer [lindex $session 0] }
			}
			::tcl::dict::unset ::DuckHunt::duck_sessions $chan
			return
		}
		if { !$has_been_shot } {
			lassign [lindex [::tcl::dict::get $::DuckHunt::duck_sessions $chan] 0] {} {} {} is_golden_duck {} {} {} is_fake_duck {}
			if { [llength [::tcl::dict::get $::DuckHunt::duck_sessions $chan]] > 1 } {
				if { $is_golden_duck } {
					# Message: "A golden duck escapes.     \00314·°'`'°-.,¸¸.·°'`\003"
					::DuckHunt::display_output now PRIVMSG $chan [::msgcat::mc m247]
				} elseif { $is_fake_duck } {
					# Message: "A mechanical duck escapes.     \00314·°'`'°-.,¸¸.·°'`\003"
					::DuckHunt::display_output now PRIVMSG $chan [::msgcat::mc m353]
				} else {
					# Message: "A duck escapes.     \00314·°'`'°-.,¸¸.·°'`\003"
					::DuckHunt::display_output now PRIVMSG $chan [::msgcat::mc m3]
				}
			} else {
				if { $is_golden_duck } {
					# Message: "The golden duck escapes.     \00314·°'`'°-.,¸¸.·°'`\003"
					::DuckHunt::display_output now PRIVMSG $chan [::msgcat::mc m248]
				} elseif { $is_fake_duck } {
					# Message: "The mechanical duck escapes.     \00314·°'`'°-.,¸¸.·°'`\003"
					::DuckHunt::display_output now PRIVMSG $chan [::msgcat::mc m354]
				} else {
					# Message: "The duck escapes.     \00314·°'`'°-.,¸¸.·°'`\003"
					::DuckHunt::display_output now PRIVMSG $chan [::msgcat::mc m4]
				}
				if { $::DuckHunt::gun_hand_back_mode == 2 } {
					::DuckHunt::hand_back_weapons $chan
				}
			}
			if { $::DuckHunt::hunting_logs } {
				if { $is_golden_duck } {
					::DuckHunt::add_to_log $chan [unixtime] - - - - "golden_duck_escaped" 0 -
				} elseif { $is_fake_duck } {
					::DuckHunt::add_to_log $chan [unixtime] - - - - "fake_duck_escaped" 0 -
				} else {
					::DuckHunt::add_to_log $chan [unixtime] - - - - "escaped" 0 -
				}
			}
		} else {
			killutimer [lindex [::tcl::dict::get $::DuckHunt::duck_sessions $chan] 0 0]
		}
		::tcl::dict::set ::DuckHunt::duck_sessions $chan [lreplace [::tcl::dict::get $::DuckHunt::duck_sessions $chan] 0 0]
		if { [::tcl::dict::get $::DuckHunt::duck_sessions $chan] eq {} } {
			::tcl::dict::unset ::DuckHunt::duck_sessions $chan
		}
	}
}

 ###############################################################################
### !bang : A player shoots.
 ###############################################################################
proc ::DuckHunt::shoot {nick host hand chan arg} {
	global botnick
	if {
		(![channel get $chan DuckHunt])
		|| ($hand in $::DuckHunt::blacklisted_handles)
		|| (($::DuckHunt::antiflood == 1)
		&& (([::DuckHunt::antiflood $nick $chan "nick" $::DuckHunt::shooting_cmd $::DuckHunt::flood_shoot])
		|| ([::DuckHunt::antiflood $nick $chan "chan" "*" $::DuckHunt::flood_global])))
	} then {
		return
	} else {
		set lower_nick [::tcl::string::tolower $nick]
		if { $::DuckHunt::preferred_display_mode == 1 } {
			set output_method "PRIVMSG"
			set output_target $chan
		} else {
			set output_method "NOTICE"
			set output_target $nick
		}
		::DuckHunt::read_database
		::DuckHunt::check_for_pending_rename $chan $nick $lower_nick [md5 "$chan,$lower_nick"]
		::DuckHunt::initialize_player $nick $lower_nick $chan
		if { [::tcl::dict::exists $::DuckHunt::duck_sessions $chan] } {
			# We record the player's cumulative reaction time.
			::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "cumul_reflex_time" [expr {[::DuckHunt::get_data $lower_nick $chan "cumul_reflex_time"] + [expr {[::tcl::clock::milliseconds] - [lindex [::tcl::dict::get $::DuckHunt::duck_sessions $chan] 0 1]}]}]
			set num_ducks_in_flight [llength [::tcl::dict::get $::DuckHunt::duck_sessions $chan]]
		} else {
			set num_ducks_in_flight 0
		}
		set current_time [unixtime]
		::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "last_activity" $current_time
		# The player has no weapon (weapon confiscated).
		if { [::DuckHunt::get_data $lower_nick $chan "gun"] <= 0 } {
			# Message: "%s > you are not armed."
			::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m5 $nick]
		# The player has been hit with a water bucket.
		} elseif { [lindex [::DuckHunt::get_item_info $lower_nick $chan "16"] 0] != -1 } {
			# Message: "%s > Because of %s, your clothes are soaked and you can't hunt like this. You still have to wait for %s."
			::DuckHunt::display_output quick $output_method $output_target [::msgcat::mc m332 $nick [lindex [::DuckHunt::get_item_info $lower_nick $chan "16"] 2] [::DuckHunt::adapt_time_resolution [expr {([lindex [::DuckHunt::get_item_info $lower_nick $chan "16"] 1] - $current_time) * 1000}] 0]]
			::DuckHunt::purge_db_from_memory
			return
		# The player has a weapon.
		} else {
			set sand_effect_msg ""
			set sabotage_effect_msg ""
			set dazzle_effect_msg ""
			lassign [::DuckHunt::get_level_and_grantings [::DuckHunt::get_data $lower_nick $chan "xp"]] level required_xp accuracy deflection defense jamming ammos_per_clip ammo_clips xp_miss xp_wild_fire xp_accident
			# The player has sand in their weapon.
			lassign [::DuckHunt::get_item_info $lower_nick $chan "15"] item_index {} author
			if { $item_index != -1 } {
				set jamming [expr {$jamming * 2}]
				::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace [::DuckHunt::get_data $lower_nick $chan "items"] $item_index $item_index]
				# Text: " \00304\[sanded by %s\]\003"
				set sand_effect_msg [::msgcat::mc m333 $author]
			}
			# The player has greased their weapon.
			if { [lindex [::DuckHunt::get_item_info $lower_nick $chan "6"] 0] != -1 } {
				set jamming [expr {int($jamming / 2)}]
			}
			# The player's weapon has been sabotaged.
			lassign [::DuckHunt::get_item_info $lower_nick $chan "17"] item_index {} sabotage_author
			if { $item_index != -1 } {
				set has_been_sabotaged 1
				::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace [::DuckHunt::get_data $lower_nick $chan "items"] $item_index $item_index]
				# Text: "   \00304\[sabotage by %s\]\003"
				set sabotage_effect_msg [::msgcat::mc m337 $sabotage_author]
			} else {
				set has_been_sabotaged 0
			}
			# The player has liability insurance.
			if { [set item_index [lindex [::DuckHunt::get_item_info $lower_nick $chan "19"] 0]] != -1 } {
				set xp_accident [expr {int($xp_accident / 3)}]
				# Message: " \00303\[liability insurance\]\003"
				set liability_insurance_msg [::msgcat::mc m343]
			} else {
				set liability_insurance_msg ""
			}
			# The weapon is jammed.
			if { [::DuckHunt::get_data $lower_nick $chan "jammed"] } {
				# Message: "%s > \00314*CLACK*\003     \00304WEAPON JAMMED\003"
				::DuckHunt::display_output quick $output_method $output_target [::msgcat::mc m7 $nick]
				::DuckHunt::purge_db_from_memory
				return
				# The weapon jams.
			} elseif {
				($has_been_sabotaged)
				|| ([expr {int(rand()*100)+1}] <= $jamming)
			} then {
				::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "jammed" 1
				::DuckHunt::incr_data $lower_nick $chan "jammed_weapons" +1
				# Message: "%s > \00314*CLACK*\003     Your weapon has jammed, you must reload to unjam it... \00314|\003 Ammo: \002%s\002 \00314|\003 Clips: \002%s\002"
				::DuckHunt::display_output quick $output_method $output_target "[::msgcat::mc m8 $nick [::DuckHunt::display_ammo $lower_nick $chan $ammos_per_clip] [::DuckHunt::display_clips $lower_nick $chan $ammo_clips]]${sabotage_effect_msg}$sand_effect_msg"
				if { $::DuckHunt::hunting_logs } {
					::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "jam" 0 -
				}
				# The player's weapon has been sabotaged and explodes.
				if {
					($has_been_sabotaged)
					&& ($::DuckHunt::kick_when_sabotaged)
				} then {
					if { $::DuckHunt::kick_method } {
						# Message: "\002*BOOM*\002     Your weapon just exploded because of %s's sabotage."
						putserv "CS kick $chan $nick [::msgcat::mc m338 $sabotage_author]"
					} elseif { ![isop $botnick $chan] } {
						# Message: "\00314\[%s\]\003 \00304:::\003 Error: %s could not be kicked on %s because I am neither halfopped nor opped there."
						::DuckHunt::display_output loglev - - [::msgcat::mc m140 $::DuckHunt::scriptname $nick $chan]
					} else {
						# Message: "\002*BOOM*\002     Your weapon just exploded because of %s's sabotage."
						putkick $chan $nick [::msgcat::mc m338 $sabotage_author]
					}
				}
			# The weapon does not jam.
			} else {
				# The weapon is not loaded and ammunition is not unlimited.
				if {
					([::DuckHunt::get_data $lower_nick $chan "current_ammo_clip"] == 0)
					&& !($::DuckHunt::unlimited_ammo_per_clip)
				} then {
					::DuckHunt::incr_data $lower_nick $chan "empty_shots" +1
					# Message: "%s > \00314*CLICK*\003     \00304EMPTY CLIP\003 \00314|\003 Ammo: \002%s\002 \00314|\003 Clips: \002%s\002"
					::DuckHunt::display_output quick $output_method $output_target [::msgcat::mc m6 $nick [::DuckHunt::display_ammo $lower_nick $chan $ammos_per_clip] [::DuckHunt::display_clips $lower_nick $chan $ammo_clips]]
					if { $::DuckHunt::hunting_logs } {
						::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "empty_shot" 0 -
					}
				# The weapon is loaded.
				} else {
					# The player owns an infrared detector and there is no duck.
					lassign [::DuckHunt::get_item_info $lower_nick $chan "8"] item_index expiration_date item_uses
					if {
						!([set duck_present [::tcl::dict::exists $::DuckHunt::duck_sessions $chan]])
						&& ($item_index != -1)
					} then {
						# Message: "%s > \00314*CLICK*\003     Trigger locked."
						::DuckHunt::display_output quick $output_method $output_target [::msgcat::mc m290 $nick]
						::DuckHunt::decrement_item_uses $lower_nick $chan "8" $item_index $expiration_date $item_uses
						::DuckHunt::write_database
						::DuckHunt::purge_db_from_memory
						return
					}
					if { !$::DuckHunt::unlimited_ammo_per_clip } {
						::DuckHunt::incr_data $lower_nick $chan "current_ammo_clip" -1
					}
					set base_accuracy $accuracy
					# The player is dazzled.
					lassign [::DuckHunt::get_item_info $lower_nick $chan "14"] item_index {} author
					if { $item_index != -1 } {
						set accuracy [expr {int($accuracy / 2)}]
						::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace [::DuckHunt::get_data $lower_nick $chan "items"] $item_index $item_index]
						# Text: " \00304\[dazzled by %s\]\003"
						set dazzle_effect_msg [::msgcat::mc m334 $author]
					}
					# The player has installed a gun sight on their weapon.
					if { [set item_index [lindex [::DuckHunt::get_item_info $lower_nick $chan "7"] 0]] != -1 } {
						set accuracy [expr {$accuracy + int((100 - $base_accuracy) / 3)}]
						::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace [::DuckHunt::get_data $lower_nick $chan "items"] $item_index $item_index]
					}
					set duck_fleed 0
					# The player misses their shot or there is no duck in flight.
					if {
						!($duck_present)
						|| ([expr {int(rand()*100)+1}] > $accuracy)
					} then {
						::DuckHunt::incr_data $lower_nick $chan "missed_shots" +1
						if { ![::tcl::info::exists previous_xp] } {
							set previous_xp [::DuckHunt::get_data $lower_nick $chan "xp"]
						}
						::DuckHunt::incr_data $lower_nick $chan "xp" $xp_miss
						if { $::DuckHunt::devoice_on_miss } {
							pushmode $chan -v $nick
						}
						# If ducks are in flight, we increment the counter of missed shots
						# fired in their presence and we check whether some of them have
						# reached their limit.
						if { $duck_present } {
							incr duck_fleed [::DuckHunt::ducks_scaring $chan $lower_nick]
							set xp_wild_fire_msg ""
						} else {
							# Text: "\[wild shot: %s xp\] "
							set xp_wild_fire_msg [::msgcat::mc m9 $xp_wild_fire]
						}
						set chances_to_hit_someone_else [::DuckHunt::determine_chances_to_hit_someone_else $chan $duck_present]
						set someone_has_been_hit 0
						set confiscation_msg_sent 0
						set xp_penalty_msg_sent 0
						set ricochet_counter 0
						set source_nick $nick
						# The stray bullet hits another player.
						while {
							([expr {int(rand()*100)+1}] <= $chances_to_hit_someone_else)
							&& ($ricochet_counter < $::DuckHunt::max_ricochets)
							&& ([set victim [::DuckHunt::random_user $chan $source_nick]] ne "@nobody@")
						} {
							set someone_has_been_hit 1
							set source_nick $victim
							set lower_victim [::tcl::string::tolower $victim]
							::DuckHunt::check_for_pending_rename $chan $victim $lower_victim [md5 "$chan,$lower_victim"]
							::DuckHunt::incr_data $lower_nick $chan "humans_shot" +1
							if { $::DuckHunt::devoice_on_accident } {
								pushmode $chan -v $nick
							}
							if { ![::tcl::info::exists previous_xp] } {
								set previous_xp [::DuckHunt::get_data $lower_nick $chan "xp"]
							}
							::DuckHunt::incr_data $lower_nick $chan "xp" $xp_accident
							::DuckHunt::initialize_player $victim $lower_victim $chan
							::DuckHunt::incr_data $lower_victim $chan "bullets_received" +1
							# Possible confiscation of the weapon.
							if {
								($::DuckHunt::gun_confiscation_when_shooting_someone)
								&& !($confiscation_msg_sent)
							} then {
								::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "gun" 0
								::DuckHunt::incr_data $lower_nick $chan "confiscated_weapons" +1
								# Text: " \00304\[WEAPON CONFISCATED: hunting accident\]\003"
								set gun_confiscation1 [::msgcat::mc m10]
								# Text: " as well as their weapon"
								set gun_confiscation2 [::msgcat::mc m11]
							} else {
								set gun_confiscation1 ""
								set gun_confiscation2 ""
							}
							# We only display the xp lost for a missed/wild shot once.
							if { !$xp_penalty_msg_sent } {
								if { !$duck_present } {
									# Text: "\[missed: %s xp\] "
									set xp_penalty_msg "[::msgcat::mc m12 $xp_miss]$xp_wild_fire_msg"
									set lost_xp [expr {abs($xp_miss) + abs($xp_wild_fire) + abs($xp_accident)}]
								} else {
									# Text: "\[missed: %s xp\] "
									set xp_penalty_msg "[::msgcat::mc m12 $xp_miss]"
									set lost_xp [expr {abs($xp_miss) + abs($xp_accident)}]
								}
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "accident" 1 -
								}
							} else {
								set xp_penalty_msg ""
								set lost_xp [expr {abs($xp_accident)}]
							}
							# The victim has life insurance.
							if { [set item_index [lindex [::DuckHunt::get_item_info $lower_victim $chan "18"] 0]] != -1 } {
								::tcl::dict::set ::DuckHunt::player_data $chan $lower_victim "items" [lreplace [::DuckHunt::get_data $lower_victim $chan "items"] $item_index $item_index]
								::DuckHunt::incr_data $lower_victim $chan "xp" [set life_insurance_xp [expr {[lindex [::DuckHunt::get_level_and_grantings [::DuckHunt::get_data $lower_victim $chan "xp"]] 0] * 2}]]
								# Message: " \00303\[life insurance: +%s xp for %s\]\003"
								set life_insurance_msg [::msgcat::mc m340 $life_insurance_xp $victim]
								# Message: " \00303\[life insurance: +%s xp\]\003"
								set life_insurance_msg2 [::msgcat::mc m341 $life_insurance_xp]
							} else {
								set life_insurance_msg ""
								set life_insurance_msg2 ""
							}
							lassign [::DuckHunt::get_level_and_grantings [::DuckHunt::get_data $lower_victim $chan "xp"]] {} {} {} victim_deflection victim_defense {} {} {} {} {} {}
							# The bullet ricochets.
							if { [expr {int(rand()*100)+1}] <= $victim_deflection } {
								::DuckHunt::incr_data $lower_victim $chan "deflected_bullets" +1
								incr ricochet_counter
								set confiscation_msg_sent 1
								set xp_penalty_msg_sent 1
								# Message: "\00314*PIEWWW*\003     %s's bullet ricochets off %s thanks to their deflection modifier of %s%%.   \00304%s\[accident: %s xp\]\003"
								::DuckHunt::display_output quick PRIVMSG $chan "[::msgcat::mc m13 $nick $victim $victim_deflection $xp_penalty_msg $xp_accident]${gun_confiscation1}${dazzle_effect_msg}${liability_insurance_msg}$life_insurance_msg"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick $lower_victim - "deflect" 1 -
								}
								#	A duck is hit by ricochet.
								if {
									($duck_present)
									&& ([expr {int(rand()*100)+1}] <= $::DuckHunt::chances_to_ricochet_towards_duck)
								} then {
									::DuckHunt::hit_a_duck $nick $lower_nick $chan 1 $output_method $output_target
									break
								}
							# The other player withstands the hit.
							} elseif { [expr {int(rand()*100)+1}] <= $victim_defense } {
								set confiscation_msg_sent 1
								set xp_penalty_msg_sent 1
								# Message: "\00314*CHTOK*\003     %s takes %s's bullet but shrugs it off thanks to their armor modifier of %s%%.   \00304%s\[accident: %s xp\]\003"
								::DuckHunt::display_output quick PRIVMSG $chan "[::msgcat::mc m14 $victim $nick $victim_defense $xp_penalty_msg $xp_accident]${gun_confiscation1}${dazzle_effect_msg}${liability_insurance_msg}$life_insurance_msg"
								if { $::DuckHunt::hunting_logs } {
									if { $::DuckHunt::gun_confiscation_when_shooting_someone } {
										::DuckHunt::add_to_log $chan $current_time $nick $lower_nick $lower_victim - "hit" 1 -
										::DuckHunt::add_to_log $chan $current_time $nick $lower_nick $lower_victim - "confiscated" 0 -
									} else {
										::DuckHunt::add_to_log $chan $current_time $nick $lower_nick $lower_victim - "hit" 0 -
									}
								}
								break
							# The other player is shot down.
							} else {
								::DuckHunt::incr_data $lower_victim $chan "deaths" +1
								set confiscation_msg_sent 1
								set xp_penalty_msg_sent 1
								if { $::DuckHunt::kick_when_shot } {
									if { $::DuckHunt::kick_method } {
										# Message: "\002*BANG*\002     You have just been the victim of a hunting accident. %s apologizes... and loses %s xp pts."
										putserv "CS kick $chan $victim [::msgcat::mc m15 $nick $lost_xp]${gun_confiscation2}$life_insurance_msg2"
									} elseif { ![isop $botnick $chan] } {
										# Message: "\00314\[%s\]\003 \00304:::\003 Error: %s could not be kicked on %s because I am neither halfopped nor opped there."
										::DuckHunt::display_output loglev - - [::msgcat::mc m140 $::DuckHunt::scriptname $victim $chan]
									} else {
										# Message: "\002*BANG*\002     You have just been the victim of a hunting accident. %s apologizes... and loses %s xp pts."
										putkick $chan $victim "[::msgcat::mc m15 $nick $lost_xp]${gun_confiscation2}$life_insurance_msg2"
									}
								}
								# Message: "\00314*BANG*\003 \002\037xO\037'\002     %s just got shot down by %s by accident.   \00304%s\[accident: %s xp\]\003"
								::DuckHunt::display_output quick PRIVMSG $chan "[::msgcat::mc m16 $victim $nick $xp_penalty_msg $xp_accident]${gun_confiscation1}${dazzle_effect_msg}${liability_insurance_msg}$life_insurance_msg"
								if { $::DuckHunt::hunting_logs } {
									if { $::DuckHunt::gun_confiscation_when_shooting_someone } {
										::DuckHunt::add_to_log $chan $current_time $nick $lower_nick $lower_victim - "die" 1 -
										::DuckHunt::add_to_log $chan $current_time $nick $lower_nick $lower_victim - "confiscated" 0 -
									} else {
										::DuckHunt::add_to_log $chan $current_time $nick $lower_nick $lower_victim - "die" 0 -
									}
								}
								break
							}
						}
						# There is currently no duck in flight on the channel.
						if { !$duck_present } {
							::DuckHunt::incr_data $lower_nick $chan "wild_shots" +1
							if { ![::tcl::info::exists previous_xp] } {
								set previous_xp [::DuckHunt::get_data $lower_nick $chan "xp"]
							}
							::DuckHunt::incr_data $lower_nick $chan "xp" $xp_wild_fire
							if { $::DuckHunt::devoice_on_wild_fire } {
								pushmode $chan -v $nick
							}
							# Possible confiscation of the weapon.
							if {
								($::DuckHunt::gun_confiscation_on_wild_fire)
								&& ([::DuckHunt::get_data $lower_nick $chan "gun"] == 1)
							} then {
								::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "gun" 0
								::DuckHunt::incr_data $lower_nick $chan "confiscated_weapons" +1
								# Text: "   \00304\[WEAPON CONFISCATED: wild shot\]\003"
								set gun_confiscation [::msgcat::mc m17]
								if { $::DuckHunt::hunting_logs } { 
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "wild_fire" 1 -
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "confiscated" 0 -
								}
							} else {
								set gun_confiscation ""
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "wild_fire" 0 -
								}
							}
							# If nobody was hit, it's just a wild shot.
							if { !$someone_has_been_hit } {
								# Message: "%s > Luckily you missed, but who exactly were you aiming at? There is no duck around...   \00304\[missed: %s xp\] \[wild shot: %s xp\]\003"
								::DuckHunt::display_output quick $output_method $output_target "[::msgcat::mc m18 $nick $xp_miss $xp_wild_fire]${gun_confiscation}"
							}
						# There is at least one duck in flight on the channel.
						} else {
							# If nobody was hit, it's just a missed shot.
							if { !$someone_has_been_hit } {
								# Message: "%s > Missed.   \00304\[missed: %s xp\]\003"
								::DuckHunt::display_output quick $output_method $output_target "[::msgcat::mc m19 $nick $xp_miss]$dazzle_effect_msg"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "miss" 0 -
								}
							}
						}
						# Kick for unauthorized shooting in the absence of a duck.
						if {
							(!$duck_present)
							&& ($::DuckHunt::kick_on_wild_fire)
						} then {
							if { $::DuckHunt::kick_method } {
								# Message: "Who are you aiming at? I don't see any duck around. \[%s xp\] \[%s xp\]"
								putserv "CS kick $chan $nick [::msgcat::mc m20 $xp_miss $xp_wild_fire]"
							} elseif { ![isop $botnick $chan] } {
								# Message: "\00314\[%s\]\003 \00304:::\003 Error: %s could not be kicked on %s because I am neither halfopped nor opped there."
								::DuckHunt::display_output loglev - - [::msgcat::mc m140 $::DuckHunt::scriptname $nick $chan]
							} else {
								# Message: "Who are you aiming at? I don't see any duck around. \[%s xp\] \[%s xp\]   "
								putkick $chan $nick [::msgcat::mc m20 $xp_miss $xp_wild_fire]
							}
						}
						if {
							([::tcl::info::exists previous_xp])
							&& ([lindex [::DuckHunt::get_level_and_grantings $previous_xp] 0] > [lindex [::DuckHunt::get_level_and_grantings [::DuckHunt::get_data $lower_nick $chan "xp"]] 0])
						} then {
							# Message: "%s is demoted to the rank of level %s hunter (%s)."
							::DuckHunt::display_output quick PRIVMSG $chan [::msgcat::mc m2 $nick [set level [lindex [::DuckHunt::get_level_and_grantings [::DuckHunt::get_data $lower_nick $chan "xp"]] 0]] [::DuckHunt::lvl2rank $level]]
						}
					# The player succeeds with their shot.
					} else {
						::DuckHunt::hit_a_duck $nick $lower_nick $chan 0 $output_method $output_target
						incr num_ducks_in_flight -1
						if { $::DuckHunt::successful_shots_also_scares_ducks } {
							incr duck_fleed [::DuckHunt::ducks_scaring $chan $lower_nick]
						}
					}
					# The missed shot scared one or more ducks, which manage to
					# escape.
					if { $duck_fleed > 1 } {
						if { $duck_fleed == $num_ducks_in_flight } {
							# Message: "Scared by all this noise, all the ducks escape.     \00314·°'`'°-.,¸¸.·°'`\003"
							::DuckHunt::display_output now PRIVMSG $chan [::msgcat::mc m21]
						} else {
							# Message: "Scared by all this noise, %s ducks escape.     \00314·°'`'°-.,¸¸.·°'`\003"
							::DuckHunt::display_output now PRIVMSG $chan [::msgcat::mc m22 $duck_fleed]
						}
						for { set counter 1 } { $counter <= $duck_fleed } { incr counter } {
							if { $::DuckHunt::hunting_logs } {
								::DuckHunt::add_to_log $chan $current_time - - - - "frightened" 0 -
							}
						}
					} elseif { $duck_fleed == 1 } {
						if { $num_ducks_in_flight == 1 } {
							# Message: "Scared by all this noise, the duck escapes.     \00314·°'`'°-.,¸¸.·°'`\003"
							::DuckHunt::display_output now PRIVMSG $chan [::msgcat::mc m23]
						} else {
							# Message: "Scared by all this noise, a duck escapes.     \00314·°'`'°-.,¸¸.·°'`\003"
							::DuckHunt::display_output now PRIVMSG $chan [::msgcat::mc m24]
						}
						if { $::DuckHunt::hunting_logs } {
							::DuckHunt::add_to_log $chan $current_time - - - - "frightened" 0 -
						}
					}
				}
			}
			::DuckHunt::recalculate_ammo_on_lvl_change $lower_nick $chan
			::DuckHunt::write_database
		}
		::DuckHunt::purge_db_from_memory
	}
	return
}

 ###############################################################################
### A player has shot, we increment the ducks' fear level.
 ###############################################################################
proc ::DuckHunt::ducks_scaring {chan lower_nick} {
	set duck_fleed 0
	# If the player has not installed a silencer on their weapon...
	if {
		([::tcl::dict::exists $::DuckHunt::duck_sessions $chan])
		&& ([lindex [::DuckHunt::get_item_info $lower_nick $chan "9"] 0] == -1)
	} then {
		for { set counter 0 } { $counter <= [llength [::tcl::dict::get $::DuckHunt::duck_sessions $chan]] -1 } { incr counter } {
			set shots_in_presence [expr {[lindex [::tcl::dict::get $::DuckHunt::duck_sessions $chan] $counter 2] + 1}]
			if {
				($shots_in_presence == $::DuckHunt::shots_before_duck_flee)
				&& !([lindex [::tcl::dict::get $::DuckHunt::duck_sessions $chan] $counter 3])
				&& !([lindex [::tcl::dict::get $::DuckHunt::duck_sessions $chan] $counter 7])
			} then {
				killutimer [lindex [::tcl::dict::get $::DuckHunt::duck_sessions $chan] $counter 0]
				::tcl::dict::set ::DuckHunt::duck_sessions $chan [lreplace [::tcl::dict::get $::DuckHunt::duck_sessions $chan] $counter $counter]
				incr duck_fleed
				incr counter -1
			} else {
				::tcl::dict::set ::DuckHunt::duck_sessions $chan [lreplace [::tcl::dict::get $::DuckHunt::duck_sessions $chan] $counter $counter [list [lindex [::tcl::dict::get $::DuckHunt::duck_sessions $chan] $counter 0] [lindex [::tcl::dict::get $::DuckHunt::duck_sessions $chan] $counter 1] $shots_in_presence [lindex [::tcl::dict::get $::DuckHunt::duck_sessions $chan] $counter 3] [lindex [::tcl::dict::get $::DuckHunt::duck_sessions $chan] $counter 4] [lindex [::tcl::dict::get $::DuckHunt::duck_sessions $chan] $counter 5] [lindex [::tcl::dict::get $::DuckHunt::duck_sessions $chan] $counter 6] [lindex [::tcl::dict::get $::DuckHunt::duck_sessions $chan] $counter 7] [lindex [::tcl::dict::get $::DuckHunt::duck_sessions $chan] $counter 8]]]
			}
		}
		if { [::tcl::dict::get $::DuckHunt::duck_sessions $chan] eq {} } {
			::tcl::dict::unset ::DuckHunt::duck_sessions $chan
		}
	}
	return $duck_fleed
}

 ###############################################################################
### A duck has been hit.
 ###############################################################################
proc ::DuckHunt::hit_a_duck {nick lower_nick chan lucky_shot output_method output_target} {
	lassign [lindex [::tcl::dict::get $::DuckHunt::duck_sessions $chan] 0] utimer_ID soaring_time shots_in_presence is_golden_duck remaining_HP total_HP already_signaled is_fake_duck fake_duck_author
	# Damage varies depending on the type of ammunition used.
	if { [lindex [::DuckHunt::get_item_info $lower_nick $chan 3] 0] != -1 } {
		set damage 2
		# Text: "*BANG*"
		set fire_sound [::msgcat::mc m427]
		# Text: " \00303\[AP ammo\]\003"
		set ammo_effect_msg [::msgcat::mc m428]
	} elseif { [lindex [::DuckHunt::get_item_info $lower_nick $chan 4] 0] != -1 } {
		set damage 3
		# Text: "*BOOM*"
		set fire_sound [::msgcat::mc m430]
		# Text: " \00303\[expl. ammo\]\003"
		set ammo_effect_msg [::msgcat::mc m429]
	} else {
		set damage 1
		# Text: "*BANG*"
		set fire_sound [::msgcat::mc m426]
		set ammo_effect_msg ""
	}
	set current_time [unixtime]
	# This is a golden duck.
	if { $is_golden_duck } {
		if { $remaining_HP == $total_HP } {
			set first_shot_on_golden_duck 1
		} else {
			set first_shot_on_golden_duck 0
		}
		incr remaining_HP -$damage
		# The golden duck has been hit but is not dead.
		if { $remaining_HP > 0 } {
			::tcl::dict::set ::DuckHunt::duck_sessions $chan [lreplace [::tcl::dict::get $::DuckHunt::duck_sessions $chan] 0 0 [list $utimer_ID $soaring_time $shots_in_presence $is_golden_duck $remaining_HP $total_HP $already_signaled $is_fake_duck $fake_duck_author]]
			if {
				($::DuckHunt::preferred_display_mode == 2)
				&& !($already_signaled)
			} then {
				# Message: "\00307\002* GOLDEN DUCK DETECTED *\002\003"
				::DuckHunt::display_output now PRIVMSG $chan [::msgcat::mc m259]
				::tcl::dict::set ::DuckHunt::duck_sessions $chan [lreplace [::tcl::dict::get $::DuckHunt::duck_sessions $chan] 0 0 [list $utimer_ID $soaring_time $shots_in_presence $is_golden_duck $remaining_HP $total_HP 1 $is_fake_duck $fake_duck_author]]
			}
			if {
				($first_shot_on_golden_duck)
				&& ($::DuckHunt::preferred_display_mode != 2)
			} then {
				# Message: "%s > %s     The duck survived! Try again.   \002\\_O<\002 \00304\[life -%s\]\003  \00307\002* GOLDEN DUCK DETECTED *\002\003"
				::DuckHunt::display_output now $output_method $output_target [::msgcat::mc m249 $nick $fire_sound $damage]
			} else {
				# Message: "%s > %s     The golden duck survived! Try again.   \002\\_O<\002 \00304\[life -%s\]\003"
				::DuckHunt::display_output now $output_method $output_target [::msgcat::mc m271 $nick $fire_sound $damage]
			}
			if { $::DuckHunt::hunting_logs } {
				::DuckHunt::add_to_log $chan $current_time $nick - - - "hit_golden_duck" 0 -
			}
			return
		}
		set xp_won [expr {$::DuckHunt::base_xp_golden_duck * $total_HP}]
		if { $lucky_shot } {
			incr xp_won $::DuckHunt::xp_lucky_shot
		}
	} elseif { $is_fake_duck } {
		set xp_won 0
	} else {
		set xp_won $::DuckHunt::xp_duck
		if { $lucky_shot } {
			incr xp_won $::DuckHunt::xp_lucky_shot
		}
	}
	# The player owns a four-leaf clover.
	lassign [::DuckHunt::get_item_info $lower_nick $chan "10"] item_index expiration_date bonus_xp
	if { $item_index != -1 } {
		incr xp_won $bonus_xp
		# Text: " \00304\[four-leaf clover\]\003"
		set clover_effect_msg [::msgcat::mc m369]
	} else {
		set clover_effect_msg ""
	}
	set shooting_time [expr {[::tcl::clock::milliseconds] - $soaring_time}]
	::DuckHunt::terminate_duck_session $chan 1
	if { $is_golden_duck } {
		::DuckHunt::incr_data $lower_nick $chan "golden_ducks_shot" +1
	}
	::DuckHunt::incr_data $lower_nick $chan "ducks_shot" +1
	if { [::DuckHunt::get_data $lower_nick $chan "xp"] + $xp_won >= [lindex [::DuckHunt::get_level_and_grantings [::DuckHunt::get_data $lower_nick $chan "xp"]] 1] } {
		set level_gain 1
	} else {
		set level_gain 0
	}
	::DuckHunt::incr_data $lower_nick $chan "xp" $xp_won
	if {
		([expr {$shooting_time / 1000.0}] < [::DuckHunt::get_data $lower_nick $chan "best_time"])
		|| ([::DuckHunt::get_data $lower_nick $chan "best_time"] == -1)
	} then {
		::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "best_time" [format %.3f [expr {$shooting_time / 1000.0}]]
	}
	if { $level_gain } {
		# Message: " You become a level %s hunter (%s)."
		set lvlup [::msgcat::mc m25 [set level [lindex [::DuckHunt::get_level_and_grantings [::DuckHunt::get_data $lower_nick $chan "xp"]] 0]] [::DuckHunt::lvl2rank $level]]
	} else {
		set lvlup ""
	}
	set human_readable_shooting_time [::DuckHunt::adapt_time_resolution $shooting_time 1]
	# Did the duck drop something?
	set has_dropped_something 0
	set drop_msg ""
	if { $::DuckHunt::drops_enabled } {
		foreach {drop} {junk_item ammo clip AP_ammo explosive_ammo grease sight infrared_detector silencer sunglasses ducks_detector four_leaf_clover 10_xp 20_xp 30_xp 40_xp 50_xp 100_xp} {
			if { [expr {int(rand()*1000) +1}] <= [set ::DuckHunt::chances_to_drop_[set drop]] } {
				set has_dropped_something 1
				# We stop here because we only want a single drop.
				break
			}
		}
		if { $has_dropped_something } {
			lassign [::DuckHunt::get_level_and_grantings [::DuckHunt::get_data $lower_nick $chan "xp"]] {} {} {} {} {} {} default_ammos_in_clip default_ammo_clips_per_day {} {} {}
			switch -- $drop {
				"junk_item" {
					# Message: "%s > While searching the bushes around the duck, you find... "
					# Texts: 	"a stuffed duck." "a pile of feathers." "a plastic bath duck." "a chewed-up piece of gum." (...)
					set drop_msg "[::msgcat::mc m393 $nick][set loot [lindex [::msgcat::mc m394] [rand [llength [::msgcat::mc m394]]]]]"
				}
				"ammo" {
					if { [::DuckHunt::get_data $lower_nick $chan "current_ammo_clip"] < $default_ammos_in_clip } {
						::DuckHunt::incr_data $lower_nick $chan "current_ammo_clip" +1
					}
					# Message: "%s > While searching the bushes around the duck, you find an extra bullet!"
					set drop_msg [::msgcat::mc m395 $nick]
					# Text: "extra bullet"
					set loot [::msgcat::mc m407]
				}
				"clip" {
					if { [::DuckHunt::get_data $lower_nick $chan "remaining_ammo_clips"] < $default_ammo_clips_per_day } {
						::DuckHunt::incr_data $lower_nick $chan "remaining_ammo_clips" +1
					}
					# Message: "%s > While searching the bushes around the duck, you find an extra clip!"
					set drop_msg [::msgcat::mc m396 $nick]
					# Text: "extra clip"
					set loot [::msgcat::mc m408]
				}
				"AP_ammo" {
					if { [set item_index [lindex [::DuckHunt::get_item_info $lower_nick $chan "3"] 0]] != -1 } {
						::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace [::DuckHunt::get_data $lower_nick $chan "items"] $item_index $item_index]
					}
					# If the player already has explosive ammunition, we replace it.
					if { [set item_index [lsearch -index 1 [::DuckHunt::get_data $lower_nick $chan "items"] "4"]] != -1 } {
						::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace [::DuckHunt::get_data $lower_nick $chan "items"] $item_index $item_index]
					}
					::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [concat [::DuckHunt::get_data $lower_nick $chan "items"] [list [list [expr {$current_time + 86400}] "3" "-"]]]
					# Message: "%s > While searching the bushes around the duck, you find AP ammunition! Your weapon's damage is doubled for 24h."
					set drop_msg [::msgcat::mc m397 $nick]
					# Text: "AP ammunition"
					set loot [::msgcat::mc m409]
				}
				"explosive_ammo" {
					if { [set item_index [lindex [::DuckHunt::get_item_info $lower_nick $chan "4"] 0]] != -1 } {
						::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace [::DuckHunt::get_data $lower_nick $chan "items"] $item_index $item_index]
					}
					# If the player already has explosive ammunition, we replace it.
					if { [set item_index [lsearch -index 1 [::DuckHunt::get_data $lower_nick $chan "items"] "3"]] != -1 } {
						::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace [::DuckHunt::get_data $lower_nick $chan "items"] $item_index $item_index]
					}
					::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [concat [::DuckHunt::get_data $lower_nick $chan "items"] [list [list [expr {$current_time + 86400}] "4" "-"]]]
					# Message: "%s > While searching the bushes around the duck, you find explosive ammunition! Your weapon's damage is tripled for 24h."
					set drop_msg [::msgcat::mc m398 $nick]
					# Text: "explosive ammunition"
					set loot [::msgcat::mc m410]
				}
				"grease" {
					if { [set item_index [lindex [::DuckHunt::get_item_info $lower_nick $chan "6"] 0]] != -1 } {
						::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace [::DuckHunt::get_data $lower_nick $chan "items"] $item_index $item_index]
					}
					::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [concat [::DuckHunt::get_data $lower_nick $chan "items"] [list [list [expr {$current_time + 86400}] "6" "-"]]]
					# Message: "%s > While searching the bushes around the duck, you find grease for your weapon! Your weapon's jamming risk is halved for 24h."
					set drop_msg [::msgcat::mc m399 $nick]
					# Text: "grease"
					set loot [::msgcat::mc m411]
				}
				"sight" {
					if { [set item_index [lindex [::DuckHunt::get_item_info $lower_nick $chan "7"] 0]] != -1 } {
						::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace [::DuckHunt::get_data $lower_nick $chan "items"] $item_index $item_index]
					}
					::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [concat [::DuckHunt::get_data $lower_nick $chan "items"] [list [list "-" "7" "1"]]]
					# Message: "%s > While searching the bushes around the duck, you find a gun sight for your weapon! The accuracy of your next shot increases by (100 - current accuracy) / 3."
					set drop_msg [::msgcat::mc m400 $nick]
					# Text: "gun sight"
					set loot [::msgcat::mc m412]
				}
				"infrared_detector" {
					if { [set item_index [lindex [::DuckHunt::get_item_info $lower_nick $chan "8"] 0]] != -1 } {
						::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace [::DuckHunt::get_data $lower_nick $chan "items"] $item_index $item_index]
					}
					::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [concat [::DuckHunt::get_data $lower_nick $chan "items"] [list [list [expr {$current_time + 86400}] "8" "6"]]]
					# Message: "%s > While searching the bushes around the duck, you find an infrared detector! Your weapon's trigger will be locked when there is no duck around, to prevent wasting bullets. Lasts 24h for 6 uses."
					set drop_msg [::msgcat::mc m401 $nick]
					# Text: "infrared detector"
					set loot [::msgcat::mc m413]
				}
				"silencer" {
					if { [set item_index [lindex [::DuckHunt::get_item_info $lower_nick $chan "9"] 0]] != -1 } {
						::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace [::DuckHunt::get_data $lower_nick $chan "items"] $item_index $item_index]
					}
					::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [concat [::DuckHunt::get_data $lower_nick $chan "items"] [list [list [expr {$current_time + 86400}] "9" "-"]]]
					# Message: "%s > While searching the bushes around the duck, you find a silencer! Your shots can no longer scare the ducks for 24h."
					set drop_msg [::msgcat::mc m402 $nick]
					# Text: "silencer"
					set loot [::msgcat::mc m414]
				}
				"sunglasses" {
					if { [set item_index [lindex [::DuckHunt::get_item_info $lower_nick $chan "11"] 0]] != -1 } {
						::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace [::DuckHunt::get_data $lower_nick $chan "items"] $item_index $item_index]
					}
					::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [concat [::DuckHunt::get_data $lower_nick $chan "items"] [list [list [expr {$current_time + 86400}] "11" "-"]]]
					# Message: "%s > While searching the bushes around the duck, you find sunglasses! You are protected against dazzling for 24h and on top of that, you look cool."
					set drop_msg [::msgcat::mc m403 $nick]
					# Text: "sunglasses"
					set loot [::msgcat::mc m415]
				}
				"ducks_detector" {
					if { [set item_index [lindex [::DuckHunt::get_item_info $lower_nick $chan "22"] 0]] != -1 } {
						::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace [::DuckHunt::get_data $lower_nick $chan "items"] $item_index $item_index]
					}
					::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [concat [::DuckHunt::get_data $lower_nick $chan "items"] [list [list "-" "22" "1"]]]
					# Message: "%s > While searching the bushes around the duck, you find a duck detector! You will be warned by a notice when the next duck takes flight."
					set drop_msg [::msgcat::mc m404 $nick]
					# Text: "duck detector"
					set loot [::msgcat::mc m416]
				}
				"four_leaf_clover" {
					if { [set item_index [lindex [::DuckHunt::get_item_info $lower_nick $chan "10"] 0]] != -1 } {
						::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace [::DuckHunt::get_data $lower_nick $chan "items"] $item_index $item_index]
					}
					set bonus_xp [expr {int(rand()*10) +1}]
					::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [concat [::DuckHunt::get_data $lower_nick $chan "items"] [list [list [expr {$current_time + 86400}] "10" $bonus_xp]]]
					# Message: "%s > While searching the bushes around the duck, you find a four-leaf clover +%s! Every duck killed will earn you %s %s for 24h."
					# Texts: "extra" "extra"
					set drop_msg [::msgcat::mc m405 $nick $bonus_xp $bonus_xp [::DuckHunt::plural $bonus_xp "[::msgcat::mc m285] [::msgcat::mc m424]" "[::msgcat::mc m286] [::msgcat::mc m425]"]]
					# Text: "four-leaf clover +%s"
					set loot [::msgcat::mc m417 $bonus_xp]
				}
				"10_xp" {
					::DuckHunt::incr_data $lower_nick $chan "xp" 10
					# Message: "%s > While searching the bushes around the duck, you find a hunting magazine. Reading it earns you %s %s!   \00303\[%s xp\]\003"
					set drop_msg [::msgcat::mc m406 $nick "10" [::msgcat::mc m286] "10"]
					# Text: "hunting magazine +%sxp"
					set loot [::msgcat::mc m418 10]
				}
				"20_xp" {
					::DuckHunt::incr_data $lower_nick $chan "xp" 20
					# Message: "%s > While searching the bushes around the duck, you find a hunting magazine. Reading it earns you %s %s!   \00303\[%s xp\]\003"
					set drop_msg [::msgcat::mc m406 $nick "20" [::msgcat::mc m286] "20"]
					# Text: "hunting magazine +%sxp"
					set loot [::msgcat::mc m418 20]
				}
				"30_xp" {
					::DuckHunt::incr_data $lower_nick $chan "xp" 30
					# Message: "%s > While searching the bushes around the duck, you find a hunting magazine. Reading it earns you %s %s!   \00303\[%s xp\]\003"
					set drop_msg [::msgcat::mc m406 $nick "30" [::msgcat::mc m286] "30"]
					# Text: "hunting magazine +%sxp"
					set loot [::msgcat::mc m418 30]
				}
				"40_xp" {
					::DuckHunt::incr_data $lower_nick $chan "xp" 40
					# Message: "%s > While searching the bushes around the duck, you find a hunting magazine. Reading it earns you %s %s!   \00303\[%s xp\]\003"
					set drop_msg [::msgcat::mc m406 $nick "40" [::msgcat::mc m286] "40"]
					# Text: "hunting magazine +%sxp"
					set loot [::msgcat::mc m418 40]
				}
				"50_xp" {
					::DuckHunt::incr_data $lower_nick $chan "xp" 50
					# Message: "%s > While searching the bushes around the duck, you find a hunting magazine. Reading it earns you %s %s!   \00303\[%s xp\]\003"
					set drop_msg [::msgcat::mc m406 $nick "50" [::msgcat::mc m286] "50"]
					# Text: "hunting magazine +%sxp"
					set loot [::msgcat::mc m418 50]
				}
				"100_xp" {
					::DuckHunt::incr_data $lower_nick $chan "xp" 100
					# Message: "%s > While searching the bushes around the duck, you find a hunting magazine. Reading it earns you %s %s!   \00303\[%s xp\]\003"
					set drop_msg [::msgcat::mc m406 $nick "100" [::msgcat::mc m286] "100"]
					# Text: "hunting magazine +%sxp"
					set loot [::msgcat::mc m418 100]
				}
			}
		}
	}
	if { !$lucky_shot } {
		if { ![::tcl::dict::exists $::DuckHunt::duck_sessions $chan] } {
			if { $is_golden_duck } {
				# Message: "%s > %s     You got the golden duck in %s, which brings you to a total of %s %s (including %s %s) on %s.%s     \002\\_X<\002   \00314*QUAACK*\003   \00303\[%s xp\]\003"
				# Texts: "duck" "ducks"
				::DuckHunt::display_output quick PRIVMSG $chan "[::msgcat::mc m250 $nick $fire_sound $human_readable_shooting_time [::DuckHunt::get_data $lower_nick $chan "ducks_shot"] [::DuckHunt::plural [::DuckHunt::get_data $lower_nick $chan "ducks_shot"] [::msgcat::mc m27] [::msgcat::mc m28]] [::DuckHunt::get_data $lower_nick $chan "golden_ducks_shot"] [::DuckHunt::plural [::DuckHunt::get_data $lower_nick $chan "golden_ducks_shot"] [::msgcat::mc m274] [::msgcat::mc m275]] $chan $lvlup $xp_won]${clover_effect_msg}$ammo_effect_msg"
			} elseif { $is_fake_duck } {
				# Message: "%s > %s     You got the mechanical duck in %s. This fake duck was offered to you by %s.     \002\\_X<\002   \00314*BZZzZzt*\003"
				::DuckHunt::display_output quick PRIVMSG $chan [::msgcat::mc m356 $nick $fire_sound $human_readable_shooting_time $fake_duck_author]
			} else {
				# Message: "%s > %s     You got it in %s, which brings you to a total of %s %s on %s.%s     \002\\_X<\002   \00314*QUAACK*\003   \00303\[%s xp\]\003"
				::DuckHunt::display_output quick PRIVMSG $chan "[::msgcat::mc m26 $nick $fire_sound $human_readable_shooting_time [::DuckHunt::get_data $lower_nick $chan "ducks_shot"] [::DuckHunt::plural [::DuckHunt::get_data $lower_nick $chan "ducks_shot"] [::msgcat::mc m27] [::msgcat::mc m28]] $chan $lvlup $xp_won]$clover_effect_msg"
			}
			if { $::DuckHunt::gun_hand_back_mode == 2 } {
				::DuckHunt::hand_back_weapons $chan
			}
		} else {
			if { $is_golden_duck } {
				# Message: "%s > %s     You got a golden duck in %s, which brings you to a total of %s %s (including %s %s) on %s.%s     \002\\_X<\002   \00314*QUAACK*\003   \00303\[%s xp\]\003"
				::DuckHunt::display_output quick PRIVMSG $chan "[::msgcat::mc m251 $nick $fire_sound $human_readable_shooting_time [::DuckHunt::get_data $lower_nick $chan "ducks_shot"] [::DuckHunt::plural [::DuckHunt::get_data $lower_nick $chan "ducks_shot"] [::msgcat::mc m27] [::msgcat::mc m28]] [::DuckHunt::get_data $lower_nick $chan "golden_ducks_shot"] [::DuckHunt::plural [::DuckHunt::get_data $lower_nick $chan "golden_ducks_shot"] [::msgcat::mc m274] [::msgcat::mc m275]] $chan $lvlup $xp_won]${clover_effect_msg}$ammo_effect_msg"
			} elseif { $is_fake_duck } {
				# Message: "%s > %s     You got a mechanical duck in %s. This fake duck was offered to you by %s.     \002\\_X<\002   \00314*BZZzZzt*\003"
				::DuckHunt::display_output quick PRIVMSG $chan [::msgcat::mc m357 $nick $fire_sound $human_readable_shooting_time $fake_duck_author]
			} else {
				# Message: "%s > %s     You got one of the ducks in %s, which brings you to a total of %s %s on %s.%s     \002\\_X<\002   \00314*QUAACK*\003   \00303\[%s xp\]\003"
				::DuckHunt::display_output quick PRIVMSG $chan "[::msgcat::mc m155 $nick $fire_sound $human_readable_shooting_time [::DuckHunt::get_data $lower_nick $chan "ducks_shot"] [::DuckHunt::plural [::DuckHunt::get_data $lower_nick $chan "ducks_shot"] [::msgcat::mc m27] [::msgcat::mc m28]] $chan $lvlup $xp_won]$clover_effect_msg"
			}
		}
		if { $::DuckHunt::hunting_logs } {
			if { $is_golden_duck } {
				::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - $human_readable_shooting_time "shoot_golden_duck" 0 -
			} elseif { $is_fake_duck } {
				::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - $human_readable_shooting_time "dead_fake_duck" 0 -
			} else {
				::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - $human_readable_shooting_time "shoot" 0 -
			}
		}
	} else {
		if { ![::tcl::dict::exists $::DuckHunt::duck_sessions $chan] } {
			if { $is_golden_duck } {
				# Message: "%s > %s     You got the golden duck by ricochet in %s, which brings you to a total of %s %s (including %s %s) on %s.%s     \002\\_X<\002   \00314*QUAACK*\003   \00303\[%s xp\] \[lucky shot\]\003"
				::DuckHunt::display_output quick PRIVMSG $chan "[::msgcat::mc m252 $nick $fire_sound $human_readable_shooting_time [::DuckHunt::get_data $lower_nick $chan "ducks_shot"] [::DuckHunt::plural [::DuckHunt::get_data $lower_nick $chan "ducks_shot"] [::msgcat::mc m27] [::msgcat::mc m28]] [::DuckHunt::get_data $lower_nick $chan "golden_ducks_shot"] [::DuckHunt::plural [::DuckHunt::get_data $lower_nick $chan "golden_ducks_shot"] [::msgcat::mc m274] [::msgcat::mc m275]] $chan $lvlup $xp_won]${clover_effect_msg}$ammo_effect_msg"
			} elseif { $is_fake_duck } {
				# Message: "%s > %s     You got the mechanical duck by ricochet in %s. This fake duck was offered to you by %s.     \002\\_X<\002   \00314*BZZzZzt*\003"
				::DuckHunt::display_output quick PRIVMSG $chan [::msgcat::mc m358 $nick $fire_sound $human_readable_shooting_time $fake_duck_author]
			} else {
				# Message: "%s > %s     You got it by ricochet in %s, which brings you to a total of %s %s on %s.%s     \002\\_X<\002   \00314*QUAACK*\003   \00303\[%s xp\] \[lucky shot\]\003"
				::DuckHunt::display_output quick PRIVMSG $chan "[::msgcat::mc m29 $nick $fire_sound $human_readable_shooting_time [::DuckHunt::get_data $lower_nick $chan "ducks_shot"] [::DuckHunt::plural [::DuckHunt::get_data $lower_nick $chan "ducks_shot"] [::msgcat::mc m27] [::msgcat::mc m28]] $chan $lvlup $xp_won]$clover_effect_msg"
			}
			if { $::DuckHunt::gun_hand_back_mode == 2 } {
				::DuckHunt::hand_back_weapons $chan
			}
		} else {
			if { $is_golden_duck } {
				# Message: "%s > %s     You got a golden duck by ricochet in %s, which brings you to a total of %s %s (including %s %s) on %s.%s     \002\\_X<\002   \00314*QUAACK*\003   \00303\[%s xp\] \[lucky shot\]\003"
				::DuckHunt::display_output quick PRIVMSG $chan "[::msgcat::mc m253 $nick $fire_sound $human_readable_shooting_time [::DuckHunt::get_data $lower_nick $chan "ducks_shot"] [::DuckHunt::plural [::DuckHunt::get_data $lower_nick $chan "ducks_shot"] [::msgcat::mc m27] [::msgcat::mc m28]] [::DuckHunt::get_data $lower_nick $chan "golden_ducks_shot"] [::DuckHunt::plural [::DuckHunt::get_data $lower_nick $chan "golden_ducks_shot"] [::msgcat::mc m274] [::msgcat::mc m275]] $chan $lvlup $xp_won]${clover_effect_msg}$ammo_effect_msg"
			} elseif { $is_fake_duck } {
				# Message: "%s > %s     You got a mechanical duck by ricochet in %s. This fake duck was offered to you by %s.     \002\\_X<\002   \00314*BZZzZzt*\003"
				::DuckHunt::display_output quick PRIVMSG $chan [::msgcat::mc m359 $nick $fire_sound $human_readable_shooting_time $fake_duck_author]
			} else {
				# Message: "%s > %s     You got one of the ducks by ricochet in %s, which brings you to a total of %s %s on %s.%s     \002\\_X<\002   \00314*QUAACK*\003   \00303\[%s xp\] \[lucky shot\]\003"
				::DuckHunt::display_output quick PRIVMSG $chan "[::msgcat::mc m156 $nick $fire_sound $human_readable_shooting_time [::DuckHunt::get_data $lower_nick $chan "ducks_shot"] [::DuckHunt::plural [::DuckHunt::get_data $lower_nick $chan "ducks_shot"] [::msgcat::mc m27] [::msgcat::mc m28]] $chan $lvlup $xp_won]$clover_effect_msg"
			}
		}
		if { $::DuckHunt::hunting_logs } {
			if { $is_golden_duck } {
				::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - $human_readable_shooting_time "dead_golden_duck" 0 -
			} elseif { $is_fake_duck } {
				::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - $human_readable_shooting_time "dead_fake_duck" 0 -
			} else {
				::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - $human_readable_shooting_time "dead_duck" 0 -
			}
		}
	}
	if { $has_dropped_something } {
		::DuckHunt::display_output help PRIVMSG $chan $drop_msg
		if { $::DuckHunt::hunting_logs } {
			::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "drop" 0 $loot
		}
	}
	if { $::DuckHunt::voice_when_duck_shot } {
		pushmode $chan +v $nick
	}
}

 ###############################################################################
### !reload : Reloads or unjams one's weapon.
 ###############################################################################
proc ::DuckHunt::reload_gun {nick host hand chan arg} {
	if {
		(![channel get $chan DuckHunt])
		|| ($hand in $::DuckHunt::blacklisted_handles)
		|| (($::DuckHunt::antiflood == 1)
		&& (([::DuckHunt::antiflood $nick $chan "nick" $::DuckHunt::reload_cmd $::DuckHunt::flood_reload])
		|| ([::DuckHunt::antiflood $nick $chan "chan" "*" $::DuckHunt::flood_global])))
	} then {
		return
	} else {
		set lower_nick [::tcl::string::tolower $nick]
		if { $::DuckHunt::preferred_display_mode == 1 } {
			set output_method "PRIVMSG"
			set output_target $chan
		} else {
			set output_method "NOTICE"
			set output_target $nick
		}
		::DuckHunt::read_database
		::DuckHunt::check_for_pending_rename $chan $nick $lower_nick [md5 "$chan,$lower_nick"]
		# The player has no stats in the db.
		if {
			!([::tcl::dict::exists $::DuckHunt::player_data $chan])
			|| !([::tcl::dict::exists $::DuckHunt::player_data $chan $lower_nick])
		} then {
			lassign [::DuckHunt::get_level_and_grantings 0] {} {} {} {} {} {} ammos_per_clip ammo_clips {} {} {}
			# Message: "%s > Your weapon doesn't need to be reloaded. \00314|\003 Ammunition in the weapon: \002%s/%s\002 \00314|\003 Remaining clips: \002%s/%s\002"
			::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m204 $nick $ammos_per_clip $ammos_per_clip $ammo_clips $ammo_clips]
		# The player has stats in the db.
		} else {
			set current_time [unixtime]
			::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "last_activity" $current_time
			# The player has no weapon (weapon confiscated).
			if { [::DuckHunt::get_data $lower_nick $chan "gun"] <= 0 } {
				# Message: "%s > You are not armed."
				::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m5 $nick]
			# The player has a weapon.
			} else {
				if { [::tcl::dict::exists $::DuckHunt::duck_sessions $chan] } {
					# We record the player's cumulative reaction time.
					::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "cumul_reflex_time" [expr {[::DuckHunt::get_data $lower_nick $chan "cumul_reflex_time"] + [expr {[::tcl::clock::milliseconds] - [lindex [::tcl::dict::get $::DuckHunt::duck_sessions $chan] 0 1]}]}]
				}
				lassign [::DuckHunt::get_level_and_grantings [::DuckHunt::get_data $lower_nick $chan "xp"]] {} {} {} {} {} {} ammos_per_clip ammo_clips {} {} {}
				# The weapon is jammed.
				if { [::DuckHunt::get_data $lower_nick $chan "jammed"] } {
					# The weapon is not loaded and ammunition per clip is not
					# unlimited.
					if {
						!([::DuckHunt::get_data $lower_nick $chan "current_ammo_clip"])
						&& !($::DuckHunt::unlimited_ammo_per_clip)
					} then {
						::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "jammed" 0
						# The player has no more clips in reserve and the number of clips
						# is not unlimited.
						if {
							(![::DuckHunt::get_data $lower_nick $chan "remaining_ammo_clips"])
							&& !($::DuckHunt::unlimited_ammo_clips)
						} then {
							# Message: "%s > \00314*Crr..CLICK*\003     You unjam your weapon but you are out of ammunition. \00314|\003 Ammo: \002%s\002 \00314|\003 Clips: \002%s\002"
							::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m31 $nick [::DuckHunt::display_ammo $lower_nick $chan $ammos_per_clip] [::DuckHunt::display_clips $lower_nick $chan $ammo_clips]]
							if { $::DuckHunt::hunting_logs } {
								::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "unjam" 0 -
							}
						# The player still has clips in reserve.
						} else {
							::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "current_ammo_clip" $ammos_per_clip
							if { !$::DuckHunt::unlimited_ammo_clips } {
								::DuckHunt::incr_data $lower_nick $chan "remaining_ammo_clips" -1
							}
							# Message: "%s > \00314*Crr..CLICK*\003     You unjam and reload your weapon. \00314|\003 Ammo: \002%s\002 \00314|\003 Clips: \002%s\002"
							::DuckHunt::display_output quick $output_method $output_target [::msgcat::mc m32 $nick [::DuckHunt::display_ammo $lower_nick $chan $ammos_per_clip] [::DuckHunt::display_clips $lower_nick $chan $ammo_clips]]
							if { $::DuckHunt::hunting_logs } {
								::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "unjam_reload" 0 -
							}
						}
					# The weapon is already loaded.
					} else {
						::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "jammed" 0
						# Message: "%s > \00314*Crr..CLICK*\003     You unjam your weapon. \00314|\003 Ammo: \002%s\002 \00314|\003 Clips: \002%s\002"
						::DuckHunt::display_output quick $output_method $output_target [::msgcat::mc m33 $nick [::DuckHunt::display_ammo $lower_nick $chan $ammos_per_clip] [::DuckHunt::display_clips $lower_nick $chan $ammo_clips]]
						if { $::DuckHunt::hunting_logs } {
							::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "unjam" 0 -
						}
					}
				# The weapon is not loaded and ammunition per clip is not
				# unlimited.
				} elseif {
					!([::DuckHunt::get_data $lower_nick $chan "current_ammo_clip"])
					&& !($::DuckHunt::unlimited_ammo_per_clip)
				} then {
					# The player has no more clips in reserve and the number of clips
					# is not unlimited.
					if {
						!([::DuckHunt::get_data $lower_nick $chan "remaining_ammo_clips"])
						&& !($::DuckHunt::unlimited_ammo_clips)
					} then {
						# Message: "%s > You are out of ammunition. \00314|\003 Ammo: \002%s\002 \00314|\003 Clips: \002%s\002"
						::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m34 $nick [::DuckHunt::display_ammo $lower_nick $chan $ammos_per_clip] [::DuckHunt::display_clips $lower_nick $chan $ammo_clips]]
					# The player still has clips in reserve.
					} else {
						::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "current_ammo_clip" $ammos_per_clip
						if { !$::DuckHunt::unlimited_ammo_clips } {
							::DuckHunt::incr_data $lower_nick $chan "remaining_ammo_clips" -1
						}
						# Message: "%s > \00314*CLACK CLACK*\003     You reload. \00314|\003 Ammo: \002%s\002 \00314|\003 Clips: \002%s\002"
						::DuckHunt::display_output quick $output_method $output_target [::msgcat::mc m35 $nick [::DuckHunt::display_ammo $lower_nick $chan $ammos_per_clip] [::DuckHunt::display_clips $lower_nick $chan $ammo_clips]]
						if { $::DuckHunt::hunting_logs } {
							::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "reload" 0 -
						}
					}
				# The weapon doesn't need to be reloaded or unjammed.
				} else {
					# Message: "%s > Your weapon doesn't need to be reloaded. \00314|\003 Ammunition in the weapon: \002%s\002 \00314|\003 Remaining clips: \002%s\002"
					::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m36 $nick [::DuckHunt::display_ammo $lower_nick $chan $ammos_per_clip] [::DuckHunt::display_clips $lower_nick $chan $ammo_clips]]
				}
				::DuckHunt::write_database
			}
		}
		::DuckHunt::purge_db_from_memory
	}
	return
}

 ###############################################################################
### !lastduck : Displays the time of the last duck flight.
 ###############################################################################
proc ::DuckHunt::pub_show_last_duck {nick host hand chan arg} {
	if {
		(![channel get $chan DuckHunt])
		|| ($hand in $::DuckHunt::blacklisted_handles)
		|| (($::DuckHunt::antiflood == 1)
		&& (([::DuckHunt::antiflood $nick $chan "nick" $::DuckHunt::lastduck_pub_cmd $::DuckHunt::flood_lastduck])
		|| ([::DuckHunt::antiflood $nick $chan "chan" "*" $::DuckHunt::flood_global])))
	} then {
		return
	} else {
		if { $::DuckHunt::preferred_display_mode == 1 } {
			set output_method "PRIVMSG"
			set output_target $chan
		} else {
			set output_method "NOTICE"
			set output_target $nick
		}
		if { [channel get $chan DuckHunt-LastDuck] eq "" } {
			# Message: "No duck flight has been recorded on %s."
			::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m146 $chan]
		} else {
			# Message: "The last duck was seen %s ago."
			::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m144 [::DuckHunt::adapt_time_resolution [expr {([unixtime] - [channel get $chan DuckHunt-LastDuck]) * 1000}] 0]]
		}
	}
}
proc ::DuckHunt::msg_show_last_duck {nick host hand arg} {
	if {
		([matchattr $hand $::DuckHunt::lastduck_msg_auth [::DuckHunt::fix_chan_case [set chan [lindex [split $arg] 0]]]])
		&& !($hand in $::DuckHunt::blacklisted_handles)
	} then {
		if {
			([set arg [::tcl::string::trim $arg]] eq "")
			|| ([llength [set arg [split $arg]]] != 1)
		} then {
			# Message: "\037Syntax\037 : \002%s\002 \00314<\003chan\00314>\003 \00307|\003 Displays the time elapsed since the last duck flight on the specified channel."
			::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m145 $::DuckHunt::lastduck_msg_cmd]
		} else {
			if { ![validchan $chan] } {
				# Message: "\00304:::\003 Error: %s is not a valid channel."
				::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m75 $chan]
			} elseif { ![channel get $chan DuckHunt] } {
				# Message: "\00304:::\003 Error: %s is not enabled on %s."
				::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m76 $::DuckHunt::scriptname $chan]
			} elseif { [channel get $chan DuckHunt-LastDuck] eq "" } {
				# Message: "No duck flight has been recorded on %s."
				::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m146 $chan]
			} else {
				# Message: "The last duck on %s was seen %s ago."
				::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m147 $chan [::DuckHunt::adapt_time_resolution [expr {([unixtime] - [channel get $chan DuckHunt-LastDuck]) * 1000}] 0]]
			}
		}
	}
}

 ###############################################################################
### !duckstats [nick] : Displays one's own stats or another player's.
 ###############################################################################
proc ::DuckHunt::display_stats {nick host hand chan arg} {
	if {
		(![channel get $chan DuckHunt])
		|| ($hand in $::DuckHunt::blacklisted_handles)
		|| (($::DuckHunt::antiflood == 1)
		&& (([::DuckHunt::antiflood $nick $chan "nick" $::DuckHunt::stat_cmd $::DuckHunt::flood_stats])
		|| ([::DuckHunt::antiflood $nick $chan "chan" "*" $::DuckHunt::flood_global])))
	} then {
		return
	} else {
		if { [set arg [::tcl::string::trim $arg]] ne "" } {
			set target $arg
			set lower_target [::tcl::string::tolower $arg]
		} else {
			set target $nick
			set lower_target [::tcl::string::tolower $nick]
		}
		::DuckHunt::read_database
		::DuckHunt::check_for_pending_rename $chan $target $lower_target [md5 "$chan,$lower_target"]
		foreach varname {gun jammed current_ammo_clip remaining_ammo_clips xp ducks_shot golden_ducks_shot missed_shots empty_shots humans_shot wild_shots bullets_received deflected_bullets deaths confiscated_weapons jammed_weapons best_time cumul_reflex_time items} {
			set $varname [::DuckHunt::get_data $lower_target $chan $varname]
		}
		# No entry exists under this name in the database, we take the
		# default values.
		if {
			!([::tcl::dict::exists $::DuckHunt::player_data $chan])
			|| !([::tcl::dict::exists $::DuckHunt::player_data $chan $lower_target])
		} then {
			lassign [::DuckHunt::get_level_and_grantings 0] level required_xp accuracy deflection defense jamming ammos_per_clip ammo_clips {} {} {}
		# An entry exists for this player in the database.
		} else {
			lassign [::DuckHunt::get_level_and_grantings [::DuckHunt::get_data $lower_target $chan "xp"]] level required_xp accuracy deflection defense jamming ammos_per_clip ammo_clips {} {} {}
		}
		set rank [::DuckHunt::lvl2rank $level]
		set neutralized_bullets [expr {$bullets_received - $deaths - $deflected_bullets}]
		set reliability [expr {100 - $jamming}]
		set reliability_modifier ""
		set accuracy_modifier ""
		# The player has greased their weapon.
		if { [lindex [::DuckHunt::get_item_info $lower_target $chan "6"] 0] != -1 } {
			append reliability_modifier "\00303+[expr {int((100 - $reliability) / 2)}]%\003"
		}
		# The player has sand in their weapon.
		if { [lindex [::DuckHunt::get_item_info $lower_target $chan "15"] 0] != -1 } {
			append reliability_modifier "\00304-[expr {int($reliability / 2)}]%\003"
		}
		if { $best_time == -1 } {
			set best_time "-"
		} else {
			set best_time [::DuckHunt::adapt_time_resolution [::tcl::string::map {"." ""} $best_time] 1]
		}
		if { $ducks_shot != 0 } {
			set average_reflex_time [::DuckHunt::adapt_time_resolution [::tcl::string::map {"." ""} [format "%.3f" [expr {($cumul_reflex_time / 1000.0) / $ducks_shot}]]] 1]
		} else {
			set average_reflex_time "-"
		}
		if { $jammed == 1 } {
			# Text: "\00304yes\003"
			set jammed [::msgcat::mc m37]
		} else {
			# Text: "no"
			set jammed [::msgcat::mc m38]
		}
		if { $gun <= 0 } {
			# Text: "\00304yes\003"
			set confiscated [::msgcat::mc m37]
		} else {
			# Text: "no"
			set confiscated [::msgcat::mc m38]
		}
		set xp_to_lvlup [expr {$required_xp - $xp}]
		set total_fired_ammo [expr {$ducks_shot + $missed_shots}]
		if { $total_fired_ammo != 0 } {
			set effective_accuracy "[expr {(100 * $ducks_shot) / $total_fired_ammo}]%"
		} else {
			set effective_accuracy "-"
		}
		# The player is dazzled.
		if { [lindex [::DuckHunt::get_item_info $lower_target $chan "14"] 0] != -1 } {
			append accuracy_modifier "\00304-[expr {int($accuracy / 2)}]%\003"
		}
		# The player has installed a gun sight on their weapon.
		if { [lindex [::DuckHunt::get_item_info $lower_target $chan "7"] 0] != -1 } {
			append accuracy_modifier "\00303+[expr {int((100 - $accuracy) / 3)}]%\003"
		}
		set items_list ""
		set effects_list ""
		# Texts: "AP ammo" "Expl. ammo" "Grease" "Gun sight" "Infrared detect." "Silencer" "Four-leaf clover" "Sunglasses" "Life insur." "Liability insur." "Duck detect." "Dazzled" "Sand" "Soaked" "Sabotaged"
		set item_names [list 3 [::msgcat::mc m370] 4 [::msgcat::mc m371] 6 [::msgcat::mc m372] 7 [::msgcat::mc m373] 8 [::msgcat::mc m374] 9 [::msgcat::mc m375] 10 [::msgcat::mc m376] 11 [::msgcat::mc m377] 14 [::msgcat::mc m381] 15 [::msgcat::mc m382] 16 [::msgcat::mc m383] 17 [::msgcat::mc m384] 18 [::msgcat::mc m378] 19 [::msgcat::mc m379] 22 [::msgcat::mc m380]]
		foreach item $items {
			if { [set item_id [lindex $item 1]] in {3 4 6 7 8 9 10 11 18 19 22} } {
				lappend items_list [::tcl::dict::get $item_names $item_id]
			} elseif { $item_id in {14 15 16 17} } {
				lappend effects_list [::tcl::dict::get $item_names $item_id]
			}
		}
		if { $items_list ne "" } {
			# Text: "\00307\002  \[\037Inventory\037\]\002\003  %s"
			set items_list [::msgcat::mc m385 [join $items_list " \00314/\003 "]]
		}
		if { $effects_list ne "" } {
			# Text: "\00307\002  \[\037Effects\037\]\002\003  %s"
			set effects_list [::msgcat::mc m386 [join $effects_list " \00314/\003 "]]
		}
		set karma [::DuckHunt::calculate_karma $wild_shots $humans_shot $ducks_shot 0]
		# Message: "\00307\002\[\037Weapon\037\]\002\003  ammo: %s \00307|\003 clips: %s \00307|\003 jammed: %s (%s times) \00307|\003 confisc.: %s (%s times)\00307\002  \[\037Profile\037\]\002\003  %s XP \00307|\003 lvl %s (%s) / %s %s of XP left before next lvl \00307|\003 karma: %s  \00307\002\[\037Stats\037\]\002\003  theor. accuracy: %s%%%s \00307|\003 shot effic.: %s \00307|\003 weapon reliability: %s%%%s \00307|\003 armor: %s%% \00307|\003 deflection: %s%%\n\00307\002\[\037Hunting record\037\]\002\003  best time: %s \00307|\003 avg. reaction time: %s \00307|\003 %s %s (including %s %s) \00307|\003 %s %s \00307|\003 %s %s \00307|\003 %s %s \00307|\003 %s %s \00307|\003 %s %s  \00307\002\[\037Accidents\037\]\002\003  received %s %s of which %s %s, %s %s and %s %s. "
		# Texts: "pt" "pts" "duck" "ducks" "missed shot" "missed shots" "accident" "accidents" "empty shot" "empty shots" "wild shot" "wild shots" "ammo used" "ammo used" "stray bullet" "stray bullets" "lethal" "lethal" "ricocheted" "ricocheted" "was absorbed" "were absorbed"
		::DuckHunt::player_out $nick $chan "[::msgcat::mc m42 [::DuckHunt::display_ammo $lower_target $chan $ammos_per_clip] [::DuckHunt::display_clips $lower_target $chan $ammo_clips] $jammed $jammed_weapons $confiscated $confiscated_weapons [::DuckHunt::colorize_value $xp] $level $rank $xp_to_lvlup [::DuckHunt::plural [expr {$required_xp - $xp}] [::msgcat::mc m43] [::msgcat::mc m44]] $karma $accuracy $accuracy_modifier $effective_accuracy $reliability $reliability_modifier $defense $deflection $best_time $average_reflex_time $ducks_shot [::DuckHunt::plural $ducks_shot [::msgcat::mc m45] [::msgcat::mc m46]] $golden_ducks_shot [::DuckHunt::plural $golden_ducks_shot [::msgcat::mc m274] [::msgcat::mc m275]] $missed_shots [::DuckHunt::plural $missed_shots [::msgcat::mc m47] [::msgcat::mc m48]] $humans_shot [::DuckHunt::plural $humans_shot [::msgcat::mc m49] [::msgcat::mc m50]] $empty_shots [::DuckHunt::plural $empty_shots [::msgcat::mc m51] [::msgcat::mc m52]] $wild_shots [::DuckHunt::plural $wild_shots [::msgcat::mc m53] [::msgcat::mc m54]] $total_fired_ammo [::DuckHunt::plural $total_fired_ammo [::msgcat::mc m55] [::msgcat::mc m56]] $bullets_received [::DuckHunt::plural $bullets_received [::msgcat::mc m57] [::msgcat::mc m58]] $deaths [::DuckHunt::plural $deaths [::msgcat::mc m59] [::msgcat::mc m60]] $deflected_bullets [::DuckHunt::plural $deflected_bullets [::msgcat::mc m61] [::msgcat::mc m62]] $neutralized_bullets [::DuckHunt::plural $neutralized_bullets [::msgcat::mc m63] [::msgcat::mc m64]]]${items_list}$effects_list "
		::DuckHunt::purge_db_from_memory
	}
	return
}

 ###############################################################################
### Display of the number of rounds in the clip.
 ###############################################################################
proc ::DuckHunt::display_ammo {lower_nick chan ammos_per_clip} {
	if { $::DuckHunt::unlimited_ammo_per_clip } {
		# Text: "\00303Inf.\003"
		set displayed_ammo [::msgcat::mc m65]
	} else {
		set displayed_ammo "[::DuckHunt::colorize_value [::DuckHunt::get_data $lower_nick $chan "current_ammo_clip"]]/$ammos_per_clip"
	}
	return $displayed_ammo
}

 ###############################################################################
### Display of the number of clips.
 ###############################################################################
proc ::DuckHunt::display_clips {lower_nick chan ammo_clips} {
	if { $::DuckHunt::unlimited_ammo_clips } {
		# Text: "\00303Inf.\003"
		set displayed_clips [::msgcat::mc m65]
	} else {
		set displayed_clips "[::DuckHunt::colorize_value [::DuckHunt::get_data $lower_nick $chan "remaining_ammo_clips"]]/$ammo_clips"
	}
	return $displayed_clips
}

 ###############################################################################
### Returns a hunter's karma.
 ###############################################################################
proc ::DuckHunt::calculate_karma {wild_shots humans_shot ducks_shot short} {
	if { [expr {$wild_shots + $humans_shot + $ducks_shot}] != 0 } {
		set karma [::DuckHunt::format_floating_point_value [expr {100.0 * (-(($wild_shots * 1) + ($humans_shot * 3)) + ($ducks_shot * 2)) / (($wild_shots * 1)+($humans_shot * 3)+($ducks_shot * 2))}] 2]
		if { !$short } {
			if { $karma < 0 } {
				# Text: "\00304bad hunter at %s%%\003"
				set karma [::msgcat::mc m39 [expr {abs($karma)}]]
			} else {
				# Text: "\00303good hunter at %s%%\003"
				set karma [::msgcat::mc m40 $karma]
			}
		}
	} else {
		if { $short } {
			set karma 0
		} else {
			# Text: "neutral"
			set karma [::msgcat::mc m41]
		}
	}
	return $karma
}

 ###############################################################################
### !shop [[id] target] : Displays a list of items that can be
### bought, or makes a purchase if id is specified.
 ###############################################################################
proc ::DuckHunt::shop {nick host hand chan arg} {
	if {
		(![channel get $chan DuckHunt])
		|| ($hand in $::DuckHunt::blacklisted_handles)
		|| (($::DuckHunt::antiflood == 1)
		&& (([::DuckHunt::antiflood $nick $chan "nick" $::DuckHunt::shop_cmd $::DuckHunt::flood_shop])
		|| ([::DuckHunt::antiflood $nick $chan "chan" "*" $::DuckHunt::flood_global])))
	} then {
		return
	} else {
		set lower_nick [::tcl::string::tolower $nick]
		::DuckHunt::read_database
		::DuckHunt::check_for_pending_rename $chan $nick $lower_nick [md5 "$chan,$lower_nick"]
		::DuckHunt::initialize_player $nick $lower_nick $chan
		set current_time [unixtime]
		# Players can only use the shop if their weapon has not been
		# permanently confiscated.
		if { [::DuckHunt::get_data $lower_nick $chan "gun"] != -1 } {
			if { [::tcl::dict::exists $::DuckHunt::duck_sessions $chan] } {
				# We record the player's cumulative reaction time.
				::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "cumul_reflex_time" [expr {[::DuckHunt::get_data $lower_nick $chan "cumul_reflex_time"] + [expr {[::tcl::clock::milliseconds] - [lindex [::tcl::dict::get $::DuckHunt::duck_sessions $chan] 0 1]}]}]
			}
			# Shop replies follow the global output_mode setting.
			lassign [::DuckHunt::player_route $nick $chan] output_method output_target
			lassign [set args [split [::tcl::string::trim $arg]]] item_id target_nick
			set lower_target_nick [::tcl::string::tolower $target_nick]
			if {
				(($item_id in {1 2 3 4 5 6 7 8 9 10 11 12 13 18 19 20 21 22 23}) && ([llength $args] != 1))
				|| (($item_id in {14 15 16 17}) && ([llength $args] != 2))
				|| ($item_id ni {{} 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23})
			} then {
				# Message: "\037Syntax\037 : \002%s\002 \00314\[\003id \00314\[\003target\00314\]\]\003 \00307|\003 Displays a list of items that can be bought, or makes a purchase if \"id\" is specified. Some items require a target to be specified as well."
				::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m264 $::DuckHunt::shop_cmd]
			} elseif { $item_id eq "" } {
				if { $::DuckHunt::shop_preferred_display_mode } {
					# Message: "\00314\[%s\]\003 Items available for purchase: %s \00307|\003 \037Syntax\037 : \002%s\002 \00314\[\003id \00314\[\003target\00314\]\]\003"
					::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m263 $::DuckHunt::scriptname $::DuckHunt::shop_url $::DuckHunt::shop_cmd]
				} else {
					# Message: "\00314\[%s\]\003 \037Items available for purchase\037 : 1- Extra bullet (%s xp) \00314|\003 2- Extra clip (%s xp) \00314|\003 3- AP ammunition (%s xp) \00314|\003 4- Explosive ammunition (%s xp) \00314|\003 5- Buy back confisc. weapon (%s xp) \00314|\003 6- Grease (%s xp) \00314|\003 7- Gun sight (%s xp) \00314|\003 8- Infrared detector (%s xp) \00314|\003 9- Silencer (%s xp) \00314|\003 10- Four-leaf clover (%s xp) \00314|\003 11- Sunglasses (%s xp) \00314|\003 12- Spare clothes (%s xp) \00314|\003 13- Cleaning brush (%s xp)\00314|\003 14- Mirror (%s xp) \00314|\003 15- Handful of sand (%s xp) \00314|\003 16- Water bucket (%s xp) \00314|\003 17- Sabotage (%s xp) \00314|\003 18- Life insurance (%s xp) \00314|\003 19- Liability insurance (%s xp) \00314|\003 20- Duck call (%s xp) \00314|\003 21- Pieces of bread (%s xp) \00314|\003 22- Duck detector (%s xp) \00314|\003 23- Mechanical duck (%s xp) \00307|\003 \037Syntax\037 : \002%s\002 \00314\[\003id \00314\[\003target\00314\]\]\003"
					::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m265 $::DuckHunt::scriptname $::DuckHunt::extra_ammo_cost $::DuckHunt::extra_clip_cost $::DuckHunt::AP_ammo_cost $::DuckHunt::explosive_ammo_cost $::DuckHunt::hand_back_confiscated_weapon_cost $::DuckHunt::grease_cost $::DuckHunt::sight_cost $::DuckHunt::infrared_detector_cost $::DuckHunt::silencer_cost $::DuckHunt::four_leaf_clover_cost $::DuckHunt::sunglasses_cost $::DuckHunt::spare_clothes_cost $::DuckHunt::brush_for_weapon_cost $::DuckHunt::mirror_cost $::DuckHunt::sand_cost $::DuckHunt::water_bucket_cost $::DuckHunt::sabotage_cost $::DuckHunt::life_insurance_cost $::DuckHunt::liability_insurance_cost $::DuckHunt::decoy_cost $::DuckHunt::piece_of_bread_cost $::DuckHunt::duck_detector_cost $::DuckHunt::fake_duck_cost $::DuckHunt::shop_cmd]
				}
			} else {
				::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "last_activity" $current_time
				set prices [list 1 $::DuckHunt::extra_ammo_cost 2 $::DuckHunt::extra_clip_cost 3 $::DuckHunt::AP_ammo_cost 4 $::DuckHunt::explosive_ammo_cost 5 $::DuckHunt::hand_back_confiscated_weapon_cost 6 $::DuckHunt::grease_cost 7 $::DuckHunt::sight_cost 8 $::DuckHunt::infrared_detector_cost 9 $::DuckHunt::silencer_cost 10 $::DuckHunt::four_leaf_clover_cost 11 $::DuckHunt::sunglasses_cost 12 $::DuckHunt::spare_clothes_cost 13 $::DuckHunt::brush_for_weapon_cost 14 $::DuckHunt::mirror_cost 15 $::DuckHunt::sand_cost 16 $::DuckHunt::water_bucket_cost 17 $::DuckHunt::sabotage_cost 18 $::DuckHunt::life_insurance_cost 19 $::DuckHunt::liability_insurance_cost 20 $::DuckHunt::decoy_cost 21 $::DuckHunt::piece_of_bread_cost 22 $::DuckHunt::duck_detector_cost 23 $::DuckHunt::fake_duck_cost]
				if { [::DuckHunt::get_data $lower_nick $chan "xp"] - [::tcl::dict::get $prices $item_id] < $::DuckHunt::min_xp_for_shopping } {
					# Message: "%s > You are not rich enough to make this purchase."
					::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m266 $nick]
				} else {
					if { $target_nick ne "" } {
						::DuckHunt::check_for_pending_rename $chan $target_nick $lower_target_nick [md5 "$chan,$lower_target_nick"]
					}
					set must_write_db 0
					lassign [::DuckHunt::get_level_and_grantings [::DuckHunt::get_data $lower_nick $chan "xp"]] previous_player_lvl {} {} {} {} {} default_ammos_in_clip default_ammo_clips_per_day {} {} {}
					switch -- $item_id {
						1 {
							# Extra bullet
							if { ![::DuckHunt::get_data $lower_nick $chan "gun"] } {
								# Message: "%s > you are not armed."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m5 $nick]
							} elseif { [::DuckHunt::get_data $lower_nick $chan "current_ammo_clip"] >= $default_ammos_in_clip } {
								# Message: "%s > Your weapon's clip is already full."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m267 $nick]
							} else {
								::DuckHunt::incr_data $lower_nick $chan "current_ammo_clip" +1
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::extra_ammo_cost"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "item_1" 0 -
								}
								# Message: "%s > You just added a bullet to your weapon in exchange for %s %s."
								# Texts: "xp point" "xp points"
								set output [::msgcat::mc m268 $nick $::DuckHunt::extra_ammo_cost [::DuckHunt::plural $::DuckHunt::extra_ammo_cost [::msgcat::mc m285] [::msgcat::mc m286]]]
								set must_write_db 1
							}
						}
						2 {
							# Extra clip
							if { ![::DuckHunt::get_data $lower_nick $chan "gun"] } {
								# Message: "%s > you are not armed."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m5 $nick]
							} elseif { [::DuckHunt::get_data $lower_nick $chan "remaining_ammo_clips"] >= $default_ammo_clips_per_day } {
								# Message: "%s > Your clip reserve is already full."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m269 $nick]
							} else {
								::DuckHunt::incr_data $lower_nick $chan "remaining_ammo_clips" +1
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::extra_clip_cost"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "item_2" 0 -
								}
								# Message: "%s > You just added a clip to your reserve in exchange for %s %s."
								set output [::msgcat::mc m270 $nick $::DuckHunt::extra_clip_cost [::DuckHunt::plural $::DuckHunt::extra_clip_cost [::msgcat::mc m285] [::msgcat::mc m286]]]
								set must_write_db 1
							}
						}
						3 {
							# AP ammunition
							lassign [::DuckHunt::get_item_info $lower_nick $chan "3"] item_index expiration_date {}
							if { $item_index != -1 } {
								# Message: "%s > You already have this type of ammunition. The bonus will expire in %s."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m277 $nick [::DuckHunt::adapt_time_resolution [expr {($expiration_date - $current_time) * 1000}] 0]]
							} else {
								# If the player already has explosive ammunition, we replace it.
								if { [set item_index [lsearch -index 1 [::DuckHunt::get_data $lower_nick $chan "items"] "4"]] != -1 } {
									::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace [::DuckHunt::get_data $lower_nick $chan "items"] $item_index $item_index]
								}
								::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [concat [::DuckHunt::get_data $lower_nick $chan "items"] [list [list [expr {$current_time + 86400}] "3" "-"]]]
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::AP_ammo_cost"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "item_3" 0 -
								}
								# Message: "%s > You just changed your ammunition type to AP ammunition (damage x2 for 24h) in exchange for %s %s."
								set output [::msgcat::mc m278 $nick $::DuckHunt::AP_ammo_cost [::DuckHunt::plural $::DuckHunt::AP_ammo_cost [::msgcat::mc m285] [::msgcat::mc m286]]]
								set must_write_db 1
							}
						}
						4 {
							# Explosive ammunition
							lassign [::DuckHunt::get_item_info $lower_nick $chan "4"] item_index expiration_date {}
							if { $item_index != -1 } {
								# Message: "%s > You already have this type of ammunition. The bonus will expire in %s."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m277 $nick [::DuckHunt::adapt_time_resolution [expr {($expiration_date - $current_time) * 1000}] 0]]
							} else {
								# If the player already has AP ammunition, we replace it.
								if { [set item_index [lsearch -index 1 [::DuckHunt::get_data $lower_nick $chan "items"] "3"]] != -1 } {
									::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace [::DuckHunt::get_data $lower_nick $chan "items"] $item_index $item_index]
								}
								::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [concat [::DuckHunt::get_data $lower_nick $chan "items"] [list [list [expr {$current_time + 86400}] "4" "-"]]]
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::explosive_ammo_cost"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "item_4" 0 -
								}
								# Message: "%s > You just changed your ammunition type to explosive ammunition (damage x3 for 24h) in exchange for %s %s."
								set output [::msgcat::mc m279 $nick $::DuckHunt::explosive_ammo_cost [::DuckHunt::plural $::DuckHunt::explosive_ammo_cost [::msgcat::mc m285] [::msgcat::mc m286]]]
								set must_write_db 1
							}
						}
						5 {
							# Buying back a confiscated weapon
							if { [::DuckHunt::get_data $lower_nick $chan "gun"] } {
								# Message: "%s > Your weapon is not confiscated."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m281 $nick]
							} else {
								::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "gun" 1
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::hand_back_confiscated_weapon_cost"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "item_5" 0 -
								}
								# Message: "%s > You just bought back the weapon that had been confiscated from you in exchange for %s %s."
								set output [::msgcat::mc m282 $nick $::DuckHunt::hand_back_confiscated_weapon_cost [::DuckHunt::plural $::DuckHunt::hand_back_confiscated_weapon_cost [::msgcat::mc m285] [::msgcat::mc m286]]]
								set must_write_db 1
							}
						}
						6 {
							# Grease
							lassign [::DuckHunt::get_item_info $lower_nick $chan "6"] item_index expiration_date {}
							if { $item_index != -1 } {
								# Message: "%s > You already have this item. It will expire in %s."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m283 $nick [::DuckHunt::adapt_time_resolution [expr {($expiration_date - $current_time) * 1000}] 0]]
							} else {
								::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [concat [::DuckHunt::get_data $lower_nick $chan "items"] [list [list [expr {$current_time + 86400}] "6" "-"]]]
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::grease_cost"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "item_6" 0 -
								}
								# Message: "%s > You just greased your weapon in exchange for %s %s. The jamming risk is halved and the grease protects once against a sand throw for 24h."
								set output [::msgcat::mc m284 $nick $::DuckHunt::grease_cost [::DuckHunt::plural $::DuckHunt::grease_cost [::msgcat::mc m285] [::msgcat::mc m286]]]
								set must_write_db 1
							}
						}
						7 {
							# Gun sight
							lassign [::DuckHunt::get_item_info $lower_nick $chan "7"] item_index expiration_date item_uses
							if { $item_index != -1 } {
								# Message: "%s > You already have this item. %s %s remaining."
								# Text: "use" "uses"
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m288 $nick $item_uses [::DuckHunt::plural $item_uses [::msgcat::mc m292] [::msgcat::mc m293]]]
							} else {
								::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [concat [::DuckHunt::get_data $lower_nick $chan "items"] [list [list "-" "7" "1"]]]
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::sight_cost"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "item_7" 0 -
								}
								# Message: "%s > You add a high-performance gun sight to your weapon in exchange for %s %s. The accuracy of your next shot will be increased by (100 - current accuracy) / 3."
								set output [::msgcat::mc m287 $nick $::DuckHunt::sight_cost [::DuckHunt::plural $::DuckHunt::sight_cost [::msgcat::mc m285] [::msgcat::mc m286]]]
								set must_write_db 1
							}
						}
						8 {
							# Infrared detector
							lassign [::DuckHunt::get_item_info $lower_nick $chan "8"] item_index expiration_date item_uses
							if { $item_index != -1 } {
								# Message: "%s > You already have this item. It will expire in %s, %s %s remaining."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m295 $nick [::DuckHunt::adapt_time_resolution [expr {($expiration_date - $current_time) * 1000}] 0] $item_uses [::DuckHunt::plural $item_uses [::msgcat::mc m292] [::msgcat::mc m293]]]
							} else {
								::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [concat [::DuckHunt::get_data $lower_nick $chan "items"] [list [list [expr {$current_time + 86400}] "8" "6"]]]
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::infrared_detector_cost"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "item_8" 0 -
								}
								# Message: "%s > You just equipped your weapon with an infrared detector in exchange for %s %s. This device lasts 24h and locks the trigger when there is no duck around."
								set output [::msgcat::mc m289 $nick $::DuckHunt::infrared_detector_cost [::DuckHunt::plural $::DuckHunt::infrared_detector_cost [::msgcat::mc m285] [::msgcat::mc m286]]]
								set must_write_db 1
							}
						}
						9 {
							# Silencer
							lassign [::DuckHunt::get_item_info $lower_nick $chan "9"] item_index expiration_date {}
							if { $item_index != -1 } {
								# Message: "%s > You already have this item. It will expire in %s."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m283 $nick [::DuckHunt::adapt_time_resolution [expr {($expiration_date - $current_time) * 1000}] 0]]
							} else {
								::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [concat [::DuckHunt::get_data $lower_nick $chan "items"] [list [list [expr {$current_time + 86400}] "9" "-"]]]
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::silencer_cost"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "item_9" 0 -
								}
								# Message: "%s > You just equipped your weapon with a silencer in exchange for %s %s. Thanks to this equipment, you no longer scare the ducks when you shoot, for 24h."
								set output [::msgcat::mc m291 $nick $::DuckHunt::silencer_cost [::DuckHunt::plural $::DuckHunt::silencer_cost [::msgcat::mc m285] [::msgcat::mc m286]]]
								set must_write_db 1
							}
						}
						10 {
							# Four-leaf clover
							lassign [::DuckHunt::get_item_info $lower_nick $chan "10"] item_index expiration_date {}
							if { $item_index != -1 } {
								# Message: "%s > You already have this item. It will expire in %s."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m283 $nick [::DuckHunt::adapt_time_resolution [expr {($expiration_date - $current_time) * 1000}] 0]]
							} else {
								set bonus_xp [expr {int(rand()*10) +1}]
								::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [concat [::DuckHunt::get_data $lower_nick $chan "items"] [list [list [expr {$current_time + 86400}] "10" $bonus_xp]]]
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::four_leaf_clover_cost"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "item_10" 0 $bonus_xp
								}
								# Message: "%s > You buy a four-leaf clover in exchange for %s %s. This lucky charm will earn you %s %s for every duck killed for 24h."
								set output [::msgcat::mc m294 $nick $::DuckHunt::four_leaf_clover_cost [::DuckHunt::plural $::DuckHunt::four_leaf_clover_cost [::msgcat::mc m285] [::msgcat::mc m286]] $bonus_xp [::DuckHunt::plural $bonus_xp "[::msgcat::mc m285] [::msgcat::mc m424]" "[::msgcat::mc m286] [::msgcat::mc m425]"]]
								set must_write_db 1
							}
						}
						11 {
							# Sunglasses
							lassign [::DuckHunt::get_item_info $lower_nick $chan "11"] item_index expiration_date {}
							if { $item_index != -1 } {
								# Message: "%s > You already have this item. It will expire in %s."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m283 $nick [::DuckHunt::adapt_time_resolution [expr {($expiration_date - $current_time) * 1000}] 0]]
							} else {
								::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [concat [::DuckHunt::get_data $lower_nick $chan "items"] [list [list [expr {$current_time + 86400}] "11" "-"]]]
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::sunglasses_cost"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "item_11" 0 -
								}
								# Message: "%s > You buy a pair of sunglasses in exchange for %s %s. These glasses will protect you against the dazzling effect of the mirror for 24h."
								set output [::msgcat::mc m296 $nick $::DuckHunt::sunglasses_cost [::DuckHunt::plural $::DuckHunt::sunglasses_cost [::msgcat::mc m285] [::msgcat::mc m286]]]
								set must_write_db 1
							}
						}
						12 {
							# Spare clothes
							set item_index [lindex [::DuckHunt::get_item_info $lower_nick $chan "16"] 0]
							if { $item_index == -1 } {
								# Message: "%s > You don't need to change clothes."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m297 $nick]
							} else {
								::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace [::DuckHunt::get_data $lower_nick $chan "items"] $item_index $item_index]
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::spare_clothes_cost"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "item_12" 0 -
								}
								# Message: "%s > You buy dry clothes in exchange for %s %s."
								set output [::msgcat::mc m298 $nick $::DuckHunt::spare_clothes_cost [::DuckHunt::plural $::DuckHunt::spare_clothes_cost [::msgcat::mc m285] [::msgcat::mc m286]]]
								set must_write_db 1
							}
						}
						13 {
							# Cleaning brush
							set sand_item_index [lindex [::DuckHunt::get_item_info $lower_nick $chan "15"] 0]
							if {
								($sand_item_index == -1)
								&& ([lindex [::DuckHunt::get_item_info $lower_nick $chan "17"] 0] == -1)
							} then {
								# Message: "%s > You don't need to use a cleaning brush."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m299 $nick]
							} else {
								if { $sand_item_index != -1 } {
									::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace [::DuckHunt::get_data $lower_nick $chan "items"] $sand_item_index $sand_item_index]
								}
								set sabotage_item_index [lindex [::DuckHunt::get_item_info $lower_nick $chan "17"] 0]
								if { $sabotage_item_index != -1 } {
									::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace [::DuckHunt::get_data $lower_nick $chan "items"] $sabotage_item_index $sabotage_item_index]
								}
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::brush_for_weapon_cost"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "item_13" 0 -
								}
								# Message: "%s > You buy a cleaning brush and restore your weapon to working order in exchange for %s %s."
								set output [::msgcat::mc m300 $nick $::DuckHunt::brush_for_weapon_cost [::DuckHunt::plural $::DuckHunt::brush_for_weapon_cost [::msgcat::mc m285] [::msgcat::mc m286]]]
								set must_write_db 1
							}
						}
						14 {
							# Mirror
							if { ![::tcl::dict::exists $::DuckHunt::player_data $chan $lower_target_nick] } {
								# Message: "%s > I don't know any hunter by that name."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m362 $nick]
							} elseif { ![onchan $target_nick $chan] } {
								# Message: "%s > You can't dazzle %s since they are not here."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m363 $nick $target_nick]
							} elseif { [lindex [::DuckHunt::get_item_info $lower_target_nick $chan "14"] 0] != -1 } {
								# Message: "%s > %s is already dazzled."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m324 $nick $target_nick]
							# The target's sunglasses block the mirror. This used to check the
							# BUYER's sunglasses, so a buyer wearing them always failed (and
							# paid) while a target wearing them was dazzled anyway.
							} elseif { [lindex [::DuckHunt::get_item_info $lower_target_nick $chan "11"] 0] != -1 } {
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::mirror_cost"
								# Message: "%s > Your attempt to dazzle %s fails because they are wearing sunglasses. Your failure still costs you %s %s."
								set output [::msgcat::mc m325 $nick $target_nick $::DuckHunt::mirror_cost [::DuckHunt::plural $::DuckHunt::mirror_cost [::msgcat::mc m285] [::msgcat::mc m286]]]
								set must_write_db 1
							} else {
								::tcl::dict::set ::DuckHunt::player_data $chan $lower_target_nick "items" [concat [::DuckHunt::get_data $lower_target_nick $chan "items"] [list [list "-" "14" $nick]]]
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::mirror_cost"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick $target_nick - "item_14" 0 -
								}
								# Message: "%s > You buy a mirror in exchange for %s %s, then use it to dazzle %s with a ray of sunlight, thereby reducing the accuracy of their next shot by 50%%."
								set output [::msgcat::mc m326 $nick $::DuckHunt::mirror_cost [::DuckHunt::plural $::DuckHunt::mirror_cost [::msgcat::mc m285] [::msgcat::mc m286]] $target_nick]
								set must_write_db 1
							}
						}
						15 {
							# Handful of sand
							if { ![::tcl::dict::exists $::DuckHunt::player_data $chan $lower_target_nick] } {
								# Message: "%s > I don't know any hunter by that name."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m362 $nick]
							} elseif { ![onchan $target_nick $chan] } {
								# Message: "%s > You can't throw sand into %s's weapon since they are not here."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m364 $nick $target_nick]
							} elseif { [::DuckHunt::get_data $lower_target_nick $chan "gun"] < 1 } {
								# Message: "%s > You can't throw sand into %s's weapon since they don't have one."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m367 $nick $target_nick]
							} elseif { [lindex [::DuckHunt::get_item_info $lower_target_nick $chan "15"] 0] != -1 } {
								# Message: "%s > %s already has sand in their weapon."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m327 $nick $target_nick]
							} elseif { [set item_index [lindex [::DuckHunt::get_item_info $lower_target_nick $chan "6"] 0]] != -1 } {
								::tcl::dict::set ::DuckHunt::player_data $chan $lower_target_nick "items" [lreplace [::DuckHunt::get_data $lower_target_nick $chan "items"] $item_index $item_index]
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::sand_cost"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick $target_nick - "item_15" 0 -
								}
								# Message: "%s > You throw a handful of sand into %s's weapon in exchange for %s %s, but their weapon was greased and the sand had no effect."
								set output [::msgcat::mc m328 $nick $target_nick $::DuckHunt::sand_cost [::DuckHunt::plural $::DuckHunt::sand_cost [::msgcat::mc m285] [::msgcat::mc m286]]]
								set must_write_db 1
							} else {
								::tcl::dict::set ::DuckHunt::player_data $chan $lower_target_nick "items" [concat [::DuckHunt::get_data $lower_target_nick $chan "items"] [list [list "-" "15" $nick]]]
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::sand_cost"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick $target_nick - "item_15" 0 -
								}
								# Message: "%s > You throw a handful of sand into %s's weapon in exchange for %s %s, thereby reducing their weapon's reliability by 50%% for their next shot."
								set output [::msgcat::mc m329 $nick $target_nick $::DuckHunt::sand_cost [::DuckHunt::plural $::DuckHunt::sand_cost [::msgcat::mc m285] [::msgcat::mc m286]]]
								set must_write_db 1
							}
						}
						16 {
							# Water bucket
							if { ![::tcl::dict::exists $::DuckHunt::player_data $chan $lower_target_nick] } {
								# Message: "%s > I don't know any hunter by that name."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m362 $nick]
							} elseif { ![onchan $target_nick $chan] } {
								# Message: "%s > You can't throw a water bucket at %s since they are not here."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m365 $nick $target_nick]
							} elseif { [lindex [::DuckHunt::get_item_info $lower_target_nick $chan "16"] 0] != -1 } {
								# Message: "%s > %s is already soaked."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m330 $nick $target_nick]
							} else {
								::tcl::dict::set ::DuckHunt::player_data $chan $lower_target_nick "items" [concat [::DuckHunt::get_data $lower_target_nick $chan "items"] [list [list [expr {$current_time + 3600}] "16" $nick]]]
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::water_bucket_cost"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick $target_nick - "item_16" 0 -
								}
								# Message: "%s > You throw a bucket of water over %s in exchange for %s %s, forcing them to wait 1h for their clothes to dry before being able to hunt again."
								set output [::msgcat::mc m331 $nick $target_nick $::DuckHunt::water_bucket_cost [::DuckHunt::plural $::DuckHunt::water_bucket_cost [::msgcat::mc m285] [::msgcat::mc m286]]]
								set must_write_db 1
							}
						}
						17 {
							# Sabotage
							if { ![::tcl::dict::exists $::DuckHunt::player_data $chan $lower_target_nick] } {
								# Message: "%s > I don't know any hunter by that name."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m362 $nick]
							} elseif { ![onchan $target_nick $chan] } {
								# Message: "%s > You can't sabotage %s's weapon since they are not here."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m366 $nick $target_nick]
							} elseif { [::DuckHunt::get_data $lower_target_nick $chan "gun"] < 1 } {
								# Message: "%s > You can't sabotage %s's weapon since they don't have one."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m368 $nick $target_nick]
							} elseif { [lindex [::DuckHunt::get_item_info $lower_target_nick $chan "17"] 0] != -1 } {
								# Message: "%s > %s's weapon has already been sabotaged."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m335 $nick $target_nick]
							} else {
								::tcl::dict::set ::DuckHunt::player_data $chan $lower_target_nick "items" [concat [::DuckHunt::get_data $lower_target_nick $chan "items"] [list [list "-" "17" $nick]]]
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::sabotage_cost"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick $target_nick - "item_17" 0 -
								}
								# Message: "%s > You shove odds and ends into the barrel of %s's weapon in exchange for %s %s."
								set output [::msgcat::mc m336 $nick $target_nick $::DuckHunt::sabotage_cost [::DuckHunt::plural $::DuckHunt::sabotage_cost [::msgcat::mc m285] [::msgcat::mc m286]]]
								set must_write_db 1
							}
						}
						18 {
							# Life insurance
							lassign [::DuckHunt::get_item_info $lower_nick $chan "18"] item_index expiration_date item_uses
							if { $item_index != -1 } {
								# Message: "%s > You already have this item. It will expire in %s, %s %s remaining."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m295 $nick [::DuckHunt::adapt_time_resolution [expr {($expiration_date - $current_time) * 1000}] 0] $item_uses [::DuckHunt::plural $item_uses [::msgcat::mc m292] [::msgcat::mc m293]]]
							} else {
								::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [concat [::DuckHunt::get_data $lower_nick $chan "items"] [list [list [expr {$current_time + 604800}] "18" "1"]]]
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::life_insurance_cost"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "item_18" 0 -
								}
								# Message: "%s > You buy life insurance in exchange for %s %s. For 1 week, if you are the victim of a hunting accident, you earn the equivalent of 2x the shooter's level in xp points. This insurance is single-use."
								set output [::msgcat::mc m339 $nick $::DuckHunt::life_insurance_cost [::DuckHunt::plural $::DuckHunt::life_insurance_cost [::msgcat::mc m285] [::msgcat::mc m286]]]
								set must_write_db 1
							}
						}
						19 {
							# Liability insurance
							lassign [::DuckHunt::get_item_info $lower_nick $chan "19"] item_index expiration_date {}
							if { $item_index != -1 } {
								# Message: "%s > You already have this item. It will expire in %s."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m283 $nick [::DuckHunt::adapt_time_resolution [expr {($expiration_date - $current_time) * 1000}] 0]]
							} else {
								::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [concat [::DuckHunt::get_data $lower_nick $chan "items"] [list [list [expr {$current_time + 172800}] "19" "-"]]]
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::liability_insurance_cost"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "item_19" 0 -
								}
								# Message: "%s > You buy liability insurance in exchange for %s %s. For 2 days, the xp penalty will be divided by 3 if you cause a hunting accident."
								set output [::msgcat::mc m342 $nick $::DuckHunt::liability_insurance_cost [::DuckHunt::plural $::DuckHunt::liability_insurance_cost [::msgcat::mc m285] [::msgcat::mc m286]]]
								set must_write_db 1
							}
						}
						20 {
							# Duck call
							if {
								([strftime "%H" $current_time] in $::DuckHunt::duck_sleep_hours)
								&& ($::DuckHunt::cant_attract_ducks_when_sleeping)
							} then {
								# Message: "%s > At this hour, the ducks are sleeping."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m388 $nick]
							} else {
								if { $::DuckHunt::decoys_can_attract_golden_ducks } {
									utimer [expr {int(rand()*600) +1}] [list ::DuckHunt::duck_soaring $chan - 0 - - - - - -]
								} else {
									utimer [expr {int(rand()*600) +1}] [list ::DuckHunt::duck_soaring $chan 0 0 - - - - - -]
								}
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::decoy_cost"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "item_20" 0 -
								}
								# Message: "%s > You buy and use a duck call in exchange for %s %s, which should attract a duck within the next 10 minutes."
								set output [::msgcat::mc m344 $nick $::DuckHunt::decoy_cost [::DuckHunt::plural $::DuckHunt::decoy_cost [::msgcat::mc m285] [::msgcat::mc m286]]]
								set must_write_db 1
							}
						}
						21 {
							# Piece of bread
							if {
								([strftime "%H" $current_time] in $::DuckHunt::duck_sleep_hours)
								&& ($::DuckHunt::cant_attract_ducks_when_sleeping)
							} then {
								# Message: "%s > At this hour, the ducks are sleeping."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m388 $nick]
							} elseif { [llength [channel get $chan DuckHunt-PiecesOfBread]] == $::DuckHunt::max_bread_on_chan } {
								# Message: "%s > There are already %s pieces of bread on %s, that should be enough for now."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m387 $nick $::DuckHunt::max_bread_on_chan $chan]
							} else {
								channel set $chan DuckHunt-PiecesOfBread [concat [channel get $chan DuckHunt-PiecesOfBread] [expr {$current_time + 3600}]]
								if { $::DuckHunt::method == 2 } {
									::DuckHunt::replan_flights - - - $chan $nick
								}
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::piece_of_bread_cost"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "item_21" 0 -
								}
								# Message: "%s > You buy a piece of bread in exchange for %s %s, thereby increasing the chances of attracting ducks for 1h and delaying their departure. There are currently %s %s on %s."
								# Texts: "piece of bread" "pieces of bread"
								set output [::msgcat::mc m347 $nick $::DuckHunt::piece_of_bread_cost [::DuckHunt::plural $::DuckHunt::piece_of_bread_cost [::msgcat::mc m285] [::msgcat::mc m286]] [set num_pieces_of_bread [llength [channel get $chan DuckHunt-PiecesOfBread]]] [::DuckHunt::plural $num_pieces_of_bread [::msgcat::mc m348] [::msgcat::mc m349]] $chan]
								set must_write_db 1
							}
						}
						22 {
							# Duck detector
							lassign [::DuckHunt::get_item_info $lower_nick $chan "22"] item_index expiration_date item_uses
							if { $item_index != -1 } {
								# Message: "%s > You already have this item. %s %s remaining."
								::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m288 $nick $item_uses [::DuckHunt::plural $item_uses [::msgcat::mc m292] [::msgcat::mc m293]]]
							} else {
								::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [concat [::DuckHunt::get_data $lower_nick $chan "items"] [list [list "-" "22" "1"]]]
								::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::duck_detector_cost"
								if { $::DuckHunt::hunting_logs } {
									::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "item_22" 0 -
								}
								# Message: "%s > You buy a duck detector in exchange for %s %s. You will be warned by a notice when the next duck takes flight."
								set output [::msgcat::mc m350 $nick $::DuckHunt::duck_detector_cost [::DuckHunt::plural $::DuckHunt::duck_detector_cost [::msgcat::mc m285] [::msgcat::mc m286]]]
								set must_write_db 1
							}
						}
						23 {
							# Mechanical duck
							utimer 600 [list ::DuckHunt::duck_soaring $chan 0 1 $nick - - - - -]
							::DuckHunt::incr_data $lower_nick $chan "xp" "-$::DuckHunt::fake_duck_cost"
							if { $::DuckHunt::hunting_logs } {
								::DuckHunt::add_to_log $chan $current_time $nick $lower_nick - - "item_23" 0 -
							}
							# Message: "%s > You buy a mechanical duck in exchange for %s %s, then program it to take off in exactly 10 minutes."
							set output [::msgcat::mc m361 $nick $::DuckHunt::fake_duck_cost [::DuckHunt::plural $::DuckHunt::fake_duck_cost [::msgcat::mc m285] [::msgcat::mc m286]]]
							set must_write_db 1
						}
					}
					if { $must_write_db } {
						::DuckHunt::recalculate_ammo_on_lvl_change $lower_nick $chan
						::DuckHunt::write_database
					}
					if { $previous_player_lvl > [set current_player_lvl [lindex [::DuckHunt::get_level_and_grantings [::DuckHunt::get_data $lower_nick $chan "xp"]] 0]] } {
						# Message: "%s > Your purchase has brought you back down to level %s (%s)."
						append output [::msgcat::mc m280 $current_player_lvl [::DuckHunt::lvl2rank $current_player_lvl]]
					}
					if { [::tcl::info::exists output] } {
						::DuckHunt::display_output help $output_method $output_target $output
					}
				}
			}
		}
		::DuckHunt::purge_db_from_memory
	}
	return
}

 ###############################################################################
### !unarm [-static] <nick> : Disarms a hunter.
### A player disarmed this way will never be rearmed automatically.
### The !rearm command must be used to rearm them manually.
 ###############################################################################
proc ::DuckHunt::unarm {nick host hand chan arg} {
	# Defense-in-depth: like duckrename/duckdelete/duckfusion, re-check the
	# command's auth flag inside the handler. Without this, the bind flag is the
	# ONLY gate, so a permissive/misconfigured unarm_auth would let any channel
	# user permanently confiscate other players' weapons (!unarm -static victim).
	if { ![matchattr $hand $::DuckHunt::unarm_auth $chan] } { return }
	if { [channel get $chan DuckHunt] } {
		if { [set arg [split [::tcl::string::trim $arg]]] eq {} } {
			# Message: "\037Syntax\037 : \002%s\002 \00314\[\003-static\00314\] <\003nick\00314>\003 \00307|\003 Disarms a player. The -static parameter ensures they will not be rearmed automatically; only the \"%s\" command will allow it. Without this parameter, the weapon will automatically be returned to the player at the next automatic un-confiscation."
			::DuckHunt::display_output help PRIVMSG $chan [::msgcat::mc m66 $::DuckHunt::unarm_cmd]
		} else {
			if { [::tcl::string::tolower [set target [lindex $arg 0]]] eq "-static" } {
				set is_static 1
				set target [lindex $arg 1]
			} else {
				set is_static 0
			}
			set lower_target [::tcl::string::tolower $target]
			::DuckHunt::read_database
			::DuckHunt::check_for_pending_rename $chan $target $lower_target [md5 "$chan,$lower_target"]
			if {
				!([::tcl::dict::exists $::DuckHunt::player_data $chan])
				|| !([::tcl::dict::exists $::DuckHunt::player_data $chan $lower_target])
			} then {
				# Message: "%s > %s was not found in the list of duck hunters on %s."
				::DuckHunt::display_output help PRIVMSG $chan [::msgcat::mc m67 $nick $target $chan]
			} else {
				# Permanent disarming.
				if { $is_static } {
					# If $target is already permanently disarmed.
					if { [::DuckHunt::get_data $lower_target $chan "gun"] == -1 } {
						# Message: "%s searches %s and finds no weapon on them. They now recall that % has already been permanently disarmed."
						::DuckHunt::display_output help PRIVMSG $chan [::msgcat::mc m68 $nick $target $target]
					# If $target was previously armed.
					} elseif { [::DuckHunt::get_data $lower_target $chan "gun"] == 1 } {
						::DuckHunt::incr_data $lower_target $chan "confiscated_weapons" +1
						::tcl::dict::set ::DuckHunt::player_data $chan $lower_target "gun" -1
						# Message: "%s searches %s and disarms them."
						::DuckHunt::display_output help PRIVMSG $chan [::msgcat::mc m69 $nick $target]
						::DuckHunt::write_database
						if { $::DuckHunt::hunting_logs } {
							::DuckHunt::add_to_log $chan [unixtime] $nick - $target - "perm_unarm" 0 -
						}
					# If $target was already temporarily disarmed.
					} else { 
						::tcl::dict::set ::DuckHunt::player_data $chan $lower_target "gun" -1
						# Message: "%s searches %s and finds no weapon on them; they nevertheless make sure their weapon will not be given back at the next automatic hand-back."
						::DuckHunt::display_output help PRIVMSG $chan [::msgcat::mc m70 $nick $target]
						::DuckHunt::write_database
						if { $::DuckHunt::hunting_logs } {
							::DuckHunt::add_to_log $chan [unixtime] $nick - $target - "perm_unarm" 0 -
						}

					}
				# Temporary disarming.
				} else {
					# If $target was previously permanently disarmed.
					if { [::DuckHunt::get_data $lower_target $chan "gun"] == -1 } {
						::tcl::dict::set ::DuckHunt::player_data $chan $lower_target "gun" 0
						# Message: "%s does not immediately give %s their weapon back, but makes sure it will be returned at the next automatic weapon hand-back."
						::DuckHunt::display_output help PRIVMSG $chan [::msgcat::mc m128 $nick $target]
						::DuckHunt::write_database
						if { $::DuckHunt::hunting_logs } {
							::DuckHunt::add_to_log $chan [unixtime] $nick - $target - "temp_unarm" 0 -
						}

					# If $target was previously armed.
					} elseif { [::DuckHunt::get_data $lower_target $chan "gun"] == 1 } {
						::DuckHunt::incr_data $lower_target $chan "confiscated_weapons" +1
						::tcl::dict::set ::DuckHunt::player_data $chan $lower_target "gun" 0
						# Message: "%s searches %s and confiscates their weapon. It will be returned at the next automatic weapon hand-back."
						::DuckHunt::display_output help PRIVMSG $chan [::msgcat::mc m129 $nick $target]
						::DuckHunt::write_database
						if { $::DuckHunt::hunting_logs } {
							::DuckHunt::add_to_log $chan [unixtime] $nick - $target - "temp_unarm" 0 -
						}
					# If $target is already temporarily disarmed.
					} else { 
						# Message: "%s searches %s and finds no weapon on them."
						::DuckHunt::display_output help PRIVMSG $chan [::msgcat::mc m130 $nick $target]
					}
				}
			}
			::DuckHunt::purge_db_from_memory
		}
	}
}

 ###############################################################################
### !rearm <nick> : Gives a hunter their weapon back.
 ###############################################################################
proc ::DuckHunt::rearm {nick host hand chan target} {
	# Defense-in-depth: re-check the auth flag inside the handler (see unarm).
	if { ![matchattr $hand $::DuckHunt::rearm_auth $chan] } { return }
	if { [channel get $chan DuckHunt] } {
		if { [set target [::tcl::string::trim $target]] eq "" } {
			# Message: "\037Syntax\037 : \002%s\002 \00314<\003nick\00314>\003 \00307|\003 Gives their weapon back to a player who was disarmed automatically or manually by means of the \"%s\" command."
			::DuckHunt::display_output help PRIVMSG $chan [::msgcat::mc m71 $::DuckHunt::rearm_cmd]
		} else {
			set lower_target [::tcl::string::tolower $target]
			::DuckHunt::read_database
			::DuckHunt::check_for_pending_rename $chan $target $lower_target [md5 "$chan,$lower_target"]
			if {
				!([::tcl::dict::exists $::DuckHunt::player_data $chan])
				|| !([::tcl::dict::exists $::DuckHunt::player_data $chan $lower_target])
			} then {
				# Message: "%s > %s was not found in the list of duck hunters on %s."
				::DuckHunt::display_output help PRIVMSG $chan [::msgcat::mc m67 $nick $target $chan]
			} else {
				if { [::DuckHunt::get_data $lower_target $chan "gun"] == 1 } {
					# Message: "%s already has a weapon and looks at %s in confusion."
					::DuckHunt::display_output help PRIVMSG $chan [::msgcat::mc m72 $target $nick]
				} else {
					::tcl::dict::set ::DuckHunt::player_data $chan $lower_target "gun" 1
					# Message: "%s gives %s their weapon back."
					::DuckHunt::display_output help PRIVMSG $chan [::msgcat::mc m73 $nick $target]
					::DuckHunt::write_database
					if { $::DuckHunt::hunting_logs } {
						::DuckHunt::add_to_log $chan [unixtime] $nick - $target - "rearm" 0 -
					}
				}
			}
			::DuckHunt::purge_db_from_memory
		}
	}
}

 ###############################################################################
### ducklist <chan> [search argument] : Displays the list of user profiles
### on the specified channel or performs a search within it.
 ###############################################################################
proc ::DuckHunt::findplayer {nick host hand arg} {
	if { [matchattr $hand $::DuckHunt::findplayer_auth [lindex [split $arg] 0]] } {
		if {
			([set arg [::tcl::string::trim $arg]] eq "")
			|| ([llength [set arg [split $arg]]] < 1)
		} then {
			# Message: "\037Syntax\037 : \002%s\002 \00314<\003chan\00314> \[\003search argument\00314\]\003 \00307|\003 Displays the list of user profiles on the specified channel or performs a search within it."
			::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m122 $::DuckHunt::findplayer_cmd]
		} else {
			lassign $arg chan search_argument
			set chan [::DuckHunt::fix_chan_case $chan]
			::DuckHunt::read_database
			if { ![validchan $chan] } {
				# Message: "\00304:::\003 Error: %s is not a valid channel."
				::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m75 $chan]
			} elseif { ![::tcl::dict::exists $::DuckHunt::player_data $chan] } {
				# Message: "\00304:::\003 Error: No hunter has been seen on %s."
				::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m123 $chan]
			} else {
				if { $search_argument eq "" } {
					set hunters_list [lsort [::tcl::dict::keys [::tcl::dict::get $::DuckHunt::player_data $chan]]]
				} else {
					# Escape glob metacharacters ( ] [ * ? \ ) so the search term is
				# matched as a literal substring. Without this, a term like "[a-c]"
				# or "*" would be interpreted as a glob pattern and over-match (or
				# match every player), rather than searching for those characters.
				regsub -all {[][*?\\]} $search_argument {\\&} escaped_search
				set hunters_list [lsort [lsearch -all -glob -nocase -inline [::tcl::dict::keys [::tcl::dict::get $::DuckHunt::player_data $chan]] "*${escaped_search}*"]]
				}
				if { $hunters_list ne "" } {
					set num_hunters [llength $hunters_list]
					# Message: "\0371 result\037 : %s"
					# Message: "\037%s results\037 : %s"
					::DuckHunt::display_output help NOTICE $nick [::DuckHunt::plural $num_hunters [::msgcat::mc m124 [join $hunters_list]] [::msgcat::mc m125 $num_hunters [join $hunters_list]]]
				} else {
					# Message: "The search for \"%s\" returned no results."
					::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m126 $search_argument]
				}
			}
			::DuckHunt::purge_db_from_memory
		}
	}
}

 ###############################################################################
### duckfusion <chan> <dest_nick> <src_nick1> [[src_nick2] [...]] : Merges the
### statistics of several user profiles.
 ###############################################################################
proc ::DuckHunt::fusion {nick host hand arg} {
	if { [matchattr $hand $::DuckHunt::fusion_auth [lindex [split $arg] 0]] } {
		if {
			([set arg [::tcl::string::trim $arg]] eq "")
			|| ([llength [set arg [split $arg]]] < 3)
		} then {
			# Message: "\037Syntax\037 : \002%s\002 \00314<\003chan\00314> <\003destination nick\00314> <\003source nick 1\00314> \[\003source nick 2\00314\] \[\003...\00314\]\003 \00307|\003 Merges the statistics of several user profiles. The statistics of all source nicks will be merged into the destination nick."
			::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m74 $::DuckHunt::fusion_cmd]
		} else {
			lassign $arg chan dst_nick
			set chan [::DuckHunt::fix_chan_case $chan]
			set lower_dst_nick [::tcl::string::tolower $dst_nick]
			set src_nicks [lrange $arg 2 end]
			set must_write_db 0
			::DuckHunt::read_database
			if { ![validchan $chan] } {
				# Message: "\00304:::\003 Error: %s is not a valid channel."
				::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m75 $chan]
			} elseif { ![channel get $chan DuckHunt] } {
				# Message: "\00304:::\003 Error: %s is not enabled on %s."
				::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m76 $::DuckHunt::scriptname $chan]
			} elseif {
				!([::tcl::dict::exists $::DuckHunt::player_data $chan])
				|| !([::tcl::dict::exists $::DuckHunt::player_data $chan $lower_dst_nick])
			} then {
				# Message: "\00304:::\003 Error: %s was not found in the list of duck hunters on %s."
				::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m77 $dst_nick $chan]
			} else {
				foreach src_nick $src_nicks {
					set lower_src_nick [::tcl::string::tolower $src_nick]
					if { ![::tcl::dict::exists $::DuckHunt::player_data $chan $lower_src_nick] } {
						# Message: "\00304:::\003 Error: %s was not found in the list of duck hunters on %s."
						::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m77 $src_nick $chan]
					} else {
						set src_stats ""
						set dst_stats ""
						foreach varname {gun jammed current_ammo_clip remaining_ammo_clips xp ducks_shot missed_shots empty_shots humans_shot wild_shots bullets_received deflected_bullets deaths confiscated_weapons jammed_weapons best_time cumul_reflex_time nick items golden_ducks_shot last_activity} {
							lappend src_stats [::DuckHunt::get_data $lower_src_nick $chan $varname]
							lappend dst_stats [::DuckHunt::get_data $lower_dst_nick $chan $varname]
						}
						::DuckHunt::merge_stats $chan $src_nick $lower_src_nick $dst_nick $lower_dst_nick $src_stats $dst_stats 1
						set must_write_db 1
						# Message: "The hunting statistics of %s and %s have been merged into %s on channel %s."
						::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m78 $dst_nick $src_nick $dst_nick $chan]
					}
				}
				if { $must_write_db } {
					::DuckHunt::recalculate_ammo_on_lvl_change $lower_dst_nick $chan
					::DuckHunt::write_database
				}
			}
			::DuckHunt::purge_db_from_memory
		}
	}
}

 ###############################################################################
### duckrename <chan> <source_nick> <destination_nick> : Renames a user's
### statistics profile.
 ###############################################################################
proc ::DuckHunt::rename_player {nick host hand arg} {
	if { [matchattr $hand $::DuckHunt::rename_auth [lindex [split $arg] 0]] } {
		if {
			([set arg [::tcl::string::trim $arg]] eq "")
			|| ([llength [set arg [split $arg]]] != 3)
		} then {
			# Message: "\037Syntax\037 : \002%s\002 \00314<\003chan\00314> <\003old nick\00314> <\003new nick\00314>\003 \00307|\003 Renames a user's statistics profile."
			::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m131 $::DuckHunt::rename_cmd]
		} else {
			lassign $arg chan old_nick new_nick
			set chan [::DuckHunt::fix_chan_case $chan]
			set lower_old_nick [::tcl::string::tolower $old_nick]
			set lower_new_nick [::tcl::string::tolower $new_nick]
			::DuckHunt::read_database
			if { ![validchan $chan] } {
				# Message: "\00304:::\003 Error: %s is not a valid channel."
				::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m75 $chan]
			} elseif { ![channel get $chan DuckHunt] } {
				# Message: "\00304:::\003 Error: %s is not enabled on %s."
				::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m76 $::DuckHunt::scriptname $chan]
			} elseif {
				!([::tcl::dict::exists $::DuckHunt::player_data $chan])
				|| !([::tcl::dict::exists $::DuckHunt::player_data $chan $lower_old_nick])
			} then {
				# Message: "\00304:::\003 Error: %s was not found in the list of duck hunters on %s."
				::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m77 $old_nick $chan]
			} elseif { [::tcl::dict::exists $::DuckHunt::player_data $chan $lower_new_nick] } {
				# Message: "\00304:::\003 Error: A statistics profile named %s already exists on %s. If you want to merge the two, use the \"%s\" command instead."
				::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m132 $new_nick $chan $::DuckHunt::fusion_cmd]
			} else {
				::tcl::dict::set ::DuckHunt::player_data $chan $lower_new_nick [::tcl::dict::get $::DuckHunt::player_data $chan $lower_old_nick]
				::tcl::dict::set ::DuckHunt::player_data $chan $lower_new_nick "nick" $new_nick
				::tcl::dict::unset ::DuckHunt::player_data $chan $lower_old_nick
				# Message: "The statistics profile of %s has been renamed to %s on %s."
				::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m133 $old_nick $new_nick $chan]
				::DuckHunt::write_database
			}
			::DuckHunt::purge_db_from_memory
		}
	}
}

 ###############################################################################
### duckdelete <chan> <nick> : Deletes a user's statistics
### profile.
 ###############################################################################
proc ::DuckHunt::delete_player {nick host hand arg} {
	if { [matchattr $hand $::DuckHunt::delete_auth [lindex [split $arg] 0]] } {
		if {
			([set arg [::tcl::string::trim $arg]] eq "")
			|| ([llength [set arg [split $arg]]] != 2)
		} then {
			# Message: "\037Syntax\037 : \002%s\002 \00314<\003chan\00314> <\003nick\00314>\003 \00307|\003 Deletes a user's statistics profile."
			::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m141 $::DuckHunt::delete_cmd]
		} else {
			lassign $arg chan target
			set chan [::DuckHunt::fix_chan_case $chan]
			set lower_target [::tcl::string::tolower $target]
			::DuckHunt::read_database
			if { ![validchan $chan] } {
				# Message: "\00304:::\003 Error: %s is not a valid channel."
				::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m75 $chan]
			} elseif {
				!([::tcl::dict::exists $::DuckHunt::player_data $chan])
				|| !([::tcl::dict::exists $::DuckHunt::player_data $chan $lower_target])
			} then {
				# Message: "\00304:::\003 Error: no profile named %s exists on %s."
				::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m142 $target $chan]
			} else {
				::tcl::dict::unset ::DuckHunt::player_data $chan $lower_target
				# Message: "The statistics profile of %s has been deleted on %s."
				::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m143 $target $chan]
				::DuckHunt::write_database
			}
			::DuckHunt::purge_db_from_memory
		}
	}
}

 ###############################################################################
### duckplanning <chan> : Displays the duck flight schedule for the
### current day on the specified channel (only if method = 2).
 ###############################################################################
proc ::DuckHunt::show_planning {nick host hand chan} {
	if { [matchattr $hand $::DuckHunt::planning_auth [set chan [::DuckHunt::fix_chan_case [::tcl::string::trim $chan]]]] } {
		if {
			($chan eq "")
			|| ([llength [split $chan]] > 1)
		} then {
			# Message: "\037Syntax\037 : \002%s\002 \00314<\003chan\00314>\003 \00307|\003 Displays the duck flight schedule for the current day on the specified channel."
			::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m79 $::DuckHunt::planning_cmd]
		} elseif { ![validchan $chan] } {
			# Message: "\00304:::\003 Error: %s is not a valid channel."
			::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m75 $chan]
		} elseif { ![channel get $chan DuckHunt] } {
			# Message: "\00304:::\003 Error: %s is not enabled on %s."
			::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m76 $::DuckHunt::scriptname $chan]
		} elseif { !$::DuckHunt::post_init_done } {
			# Message: "\00304:::\003 Error: %s is initializing, the flight schedule has not been calculated yet. Please try again in a few moments."
			::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m243 $::DuckHunt::scriptname]
		} else {
			if { [::tcl::dict::exists $::DuckHunt::planned_soarings $chan] } {
				# Message: "Duck flight schedule on %s for the current day: %s"
				::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m81 $chan [join [lsort [::tcl::dict::get $::DuckHunt::planned_soarings $chan]] ", "]]
			} else {
				# Message: "No duck flight is scheduled for the current day on %s."
				::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m154 $chan]
			}
		}
	}
}

 ###############################################################################
### duckreplanning <chan> : Recalculates a different schedule for the
### duck flights for the current day on the specified channel
### (only if method = 2).
 ###############################################################################
proc ::DuckHunt::replan_flights {nick host hand chan args} {
	if {
		($args ne "")
		|| ([matchattr $hand $::DuckHunt::planning_auth [set chan [::DuckHunt::fix_chan_case [::tcl::string::trim $chan]]]])
	} then {
		if {
			($chan eq "")
			|| ([llength [split $chan]] > 1)
		} then {
			# Message: "\037Syntax\037 : \002%s\002 \00314<\003chan\00314>\003 \00307|\003 Recalculates a different schedule for the current day on the specified channel."
			::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m148 $::DuckHunt::replanning_cmd]
		} elseif { ![validchan $chan] } {
			# Message: "\00304:::\003 Error: %s is not a valid channel."
			::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m75 $chan]
		} elseif { ![channel get $chan DuckHunt] } {
			# Message: "\00304:::\003 Error: %s is not enabled on %s."
			::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m76 $::DuckHunt::scriptname $chan]
		} elseif { !$::DuckHunt::post_init_done } {
			if { $args eq "" } {
				# Message: "\00304:::\003 Error: %s is initializing, the flight schedule has not been calculated yet. Please try again in a few moments."
				::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m243 $::DuckHunt::scriptname]
			}
		} else {
			if { $args eq "" } {
				::DuckHunt::plan_out_flights $chan
				# Message: "A new flight schedule has been calculated for channel %s: %s"
				::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m149 $chan [join [lsort [::tcl::dict::get $::DuckHunt::planned_soarings $chan]] ", "]]
			} elseif { $args eq "@" } {
				::DuckHunt::plan_out_flights $chan "bread_expired"
				if { $::DuckHunt::show_bread_replanning } {
					# Message: "\00314\[%s\]\017  Piece of bread expired. A new flight schedule has been calculated for channel %s: %s"
					::DuckHunt::display_output loglev - -  [::msgcat::mc m346 $::DuckHunt::scriptname $chan [join [lsort [::tcl::dict::get $::DuckHunt::planned_soarings $chan]] ", "]]
				}
			} else {
				::DuckHunt::plan_out_flights $chan "bread_added"
				if { $::DuckHunt::show_bread_replanning } {
					# Message: "\00314\[%s\]\017  Piece of bread bought by %s. A new flight schedule has been calculated for channel %s: %s"
					::DuckHunt::display_output loglev - -  [::msgcat::mc m345 $::DuckHunt::scriptname [join $args] $chan [join [lsort [::tcl::dict::get $::DuckHunt::planned_soarings $chan]] ", "]]
				}
			}
		}
	}
}

 ###############################################################################
### ducklaunch <chan> [golden_duck] : Makes a duck take flight.
### golden_duck can be 0 or 1 and will be 0 if not specified.
 ###############################################################################
proc ::DuckHunt::launch {nick host hand arg} {
	lassign [set args [split [::tcl::string::trim $arg]]] chan is_golden_duck
	if { [matchattr $hand $::DuckHunt::launch_auth $chan] } {
		if {
			($chan eq "")
			|| ([llength $args] > 2)
			|| ($is_golden_duck ni {{} 0 1})
		} then {
			# Message: "\037Syntax\037 : \002%s\002 \00314<\003chan\00314> \[\003golden_duck\00314\]\003 \00307|\003 Triggers the flight of a duck on the specified channel. golden_duck determines whether it is a golden duck or a normal duck and can be 0 (normal) or 1 (golden duck). If golden_duck is omitted, it defaults to 0."
			::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m82 $::DuckHunt::launch_cmd]
		} elseif { ![validchan $chan] } {
			# Message: "\00304:::\003 Error: %s is not a valid channel."
			::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m75 $chan]
		} elseif { ![channel get $chan DuckHunt] } {
			# Message: "\00304:::\003 Error: %s is not enabled on %s."
			::DuckHunt::display_output help NOTICE $nick [::msgcat::mc m76 $::DuckHunt::scriptname $chan]
		} else {
			set chan [::DuckHunt::fix_chan_case $chan]
			if { $is_golden_duck eq "" } {
				set is_golden_duck 0
			}
			if { $::DuckHunt::hunting_logs } {
				if { $is_golden_duck } {
					::DuckHunt::add_to_log $chan [unixtime] $nick - - - "golden_duck_launch" 0 -
				} else {
					::DuckHunt::add_to_log $chan [unixtime] $nick - - - "launch" 0 -
				}
			}
			::DuckHunt::duck_soaring $chan $is_golden_duck 0 -
		}
	}
}

 ###############################################################################
### duckexport <chan> [sort criterion] : Exports the players' data as a
### table in a text file.
### The sort criterion can be nick xp level xp_lvl_up gun ammo max_ammo
### ammo_clips max_clips accuracy effective_accuracy deflection armor jamming
### jammed jammed_nbr confisc ducks golden_ducks missed empty accidents wild_shots total_ammo
### shot_at neutralized deflected deaths best_time average_reflex_time karma
### rank or items.
### If no sort criterion is specified, the table will be sorted by nick.
 ###############################################################################
proc ::DuckHunt::export_players_table {src_nick host hand arg} {
	# Accepts "[#chan] [criterion]"; the channel is only used for the
	# permission check (the report always covers every channel). The whole
	# argument string used to be validated as if it were the criterion, so
	# "#chan" and "#chan xp" were both rejected and "xp" alone was taken as a
	# channel name, i.e. sorting never worked.
	set words [regexp -all -inline {\S+} $arg]
	set chan ""
	if { [::tcl::string::index [lindex $words 0] 0] eq "#" } {
		set chan [lindex $words 0]
		set words [lrange $words 1 end]
	}
	set sort_by [::tcl::string::tolower [lindex $words 0]]
	# The syntax help advertises "defense"; the column is called "armor".
	if { $sort_by eq "defense" } { set sort_by "armor" }
	if { ![matchattr $hand $::DuckHunt::export_auth {*}[expr {$chan eq "" ? {} : [list $chan]}]] } {
		return
	} elseif { [llength $words] > 1 } {
		# Message: "\037Syntax\037 : \002%s\002 \00314\[\003sort criterion\00314\]\003 \00307|\003 Exports a table containing the players' data to a text file. If you don't specify a sort criterion, the table will be sorted by nick. The sort criterion can be nick last_activity xp level xp_lvl_up gun ammo max_ammo ammo_clips max_clips accuracy effective_accuracy deflection defense jamming jammed jammed_nbr confisc ducks golden_ducks missed empty accidents wild_shots total_ammo shot_at neutralized deflected deaths best_time average_reflex_time karma rank or items."
		::DuckHunt::display_output help NOTICE $src_nick [::msgcat::mc m205 $::DuckHunt::export_cmd]
	} elseif { $sort_by ni [set valid_arguments {{} nick last_activity xp level xp_lvl_up gun ammo max_ammo ammo_clips max_clips accuracy effective_accuracy deflection armor jamming jammed jammed_nbr confisc ducks golden_ducks missed empty accidents wild_shots total_ammo shot_at neutralized deflected deaths best_time average_reflex_time karma rank items}] } {
		# Message: "\00304:::\003 Error: \"%s\" is not a valid sort criterion. The sort criterion must be %s"
		::DuckHunt::display_output help NOTICE $src_nick [::msgcat::mc m206 $sort_by [lreplace [linsert $valid_arguments end-1 [::msgcat::mc m80]] 0 0]]
	} else {
		::DuckHunt::read_database
		if { $sort_by eq "" } {
			set sort_by "nick"
		}
		set indexes {"nick" 0 "last_activity" 1 "xp" 2 "level" 3 "xp_lvl_up" 4 "ammo" 5 "max_ammo" 6 "ammo_clips" 7 "max_clips" 8 "accuracy" 9 "effective_accuracy" 10 "deflection" 11 "armor" 12 "jamming" 13 "jammed" 14 "jammed_nbr" 15 "gun" 16 "confisc" 17 "ducks" 18 "golden_ducks" 19 "missed" 20 "empty" 21 "accidents" 22 "wild_shots" 23 "total_ammo" 24 "shot_at" 25 "neutralized" 26 "deflected" 27 "deaths" 28 "best_time" 29 "average_reflex_time" 30 "karma" 31 "rank" 32 "items" 33}
		set format_string {%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s%-*s}
		# Message: "%s v%s ((c)2015-2016 Menz Agitat) - %s - Report generated on %s/%s/%s at %s - sorted by %s"
		set current_time [unixtime]
		set title [::msgcat::mc m207 $::DuckHunt::scriptname $::DuckHunt::version $::network [strftime "%d" $current_time] [strftime "%m" $current_time] [strftime "%Y" $current_time] [strftime "%H:%M:%S" $current_time] $sort_by]
		set players_table_file_ID [open $::DuckHunt::players_table_file w]
		puts $players_table_file_ID " [::tcl::string::repeat "-" [expr {[::tcl::string::length $title] + 4}]] "
		puts $players_table_file_ID "|  $title  |"
		puts $players_table_file_ID " [::tcl::string::repeat "-" [expr {[::tcl::string::length $title] + 4}]] "
		puts $players_table_file_ID ""
		# Text: "Available sort criteria:"
		puts $players_table_file_ID "[::msgcat::mc m244] nick last_activity xp level xp_lvl_up gun ammo max_ammo ammo_clips max_clips accuracy effective_accuracy deflection defense jamming jammed jammed_nbr confisc ducks golden_ducks missed empty accidents wild_shots total_ammo shot_at neutralized deflected deaths best_time average_reflex_time karma rank items"
		puts $players_table_file_ID ""
		puts $players_table_file_ID ""
		# The database is empty.
		if { ![llength [set chans_to_process [::tcl::dict::keys $::DuckHunt::player_data]]] } {
			# Message: "No data"
			puts $players_table_file_ID [::msgcat::mc m208]
		# The database is not empty.
		} else {
			# We calculate the column widths.
			set rank_name_max_length 0
			foreach rank_name [::msgcat::mc m134] {
				if { [set length [::tcl::string::length $rank_name]] > $rank_name_max_length } {
					set rank_name_max_length $length
				}
			}
			set nick_max_length 0
			set items_max_length 0
			foreach chan [::tcl::dict::keys $::DuckHunt::player_data] {
				foreach lower_nick [::tcl::dict::keys [::tcl::dict::get $::DuckHunt::player_data $chan]] {
					if { [set nick_length [::tcl::string::length [::DuckHunt::get_data $lower_nick $chan "nick"]]] > $nick_max_length } {
						set nick_max_length $nick_length
					}
					if { [set items_length [::tcl::string::length [::DuckHunt::get_data $lower_nick $chan "items"]]] > $items_max_length } {
						set items_max_length $items_length
					}
				}
			}
			set counter 0
			set msgcat_index 209 ;  # index of the 1st column name in the language pack.
			set default_column_width [list $nick_max_length 19 5 3 4 3 3 3 3 4 7 4 4 4 1 4 2 4 5 3 5 5 4 5 6 4 4 4 4 16 16 7 $rank_name_max_length $items_max_length] ; # Minimum column widths, calculated from the estimated maximum length of their content.
			foreach column {nick last_activity xp level xp_lvl_up ammo max_ammo ammo_clips max_clips accuracy effective_accuracy deflection armor jamming jammed jammed_nbr gun confisc ducks golden_ducks missed empty accidents wild_shots total_ammo shot_at neutralized deflected deaths best_time average_reflex_time karma rank items} {
				lappend ul_width [set max [expr {max([lindex $default_column_width $counter],[::tcl::string::length [::msgcat::mc m$msgcat_index]])}]]
				lappend col_width [expr {$max + 3}]
				incr counter
				incr msgcat_index
			}
			foreach chan [::tcl::dict::keys $::DuckHunt::player_data] {
				# A channel key can survive with an EMPTY player list: duckdelete
				# removes a player without removing the channel entry when it was
				# the last one. Such a channel produced no data_table rows at all,
				# so the lsort below then died on "no such variable data_table" --
				# and because that error escaped before the "close" at the end of
				# this proc, it also leaked the open write handle, once per
				# duckexport. Skip those channels instead of emitting an empty
				# section for them.
				if { ![llength [::tcl::dict::keys [::tcl::dict::get $::DuckHunt::player_data $chan]]] } {
					continue
				}
				puts $players_table_file_ID $chan
				puts $players_table_file_ID [::tcl::string::repeat "-" [::tcl::string::length $chan]]
				 # Texts: "name" "last activity" "xp" "lvl" "xp next lvl" "ammo" "max ammo" "clips" "max clips" "theor. accuracy" "effective accuracy" "deflect." "armor" "jamming" "jammed" "nbr of jams" "armed" "nbr confisc." "ducks" "golden ducks" "missed" "empty shots" "accidents" "wild shots" "ammo used" "shots received" "shots absorbed" "shots deflected" "deaths" "best time" "avg. reaction time" "karma" "rank" "special items"
				puts $players_table_file_ID [format $format_string [lindex $col_width 0] [::msgcat::mc m209] [lindex $col_width 1] [::msgcat::mc m210] [lindex $col_width 2] [::msgcat::mc m211] [lindex $col_width 3] [::msgcat::mc m212] [lindex $col_width 4] [::msgcat::mc m213] [lindex $col_width 5] [::msgcat::mc m214] [lindex $col_width 6] [::msgcat::mc m215] [lindex $col_width 7] [::msgcat::mc m216] [lindex $col_width 8] [::msgcat::mc m217] [lindex $col_width 9] [::msgcat::mc m218] [lindex $col_width 10] [::msgcat::mc m219] [lindex $col_width 11] [::msgcat::mc m220] [lindex $col_width 12] [::msgcat::mc m221] [lindex $col_width 13] [::msgcat::mc m222] [lindex $col_width 14] [::msgcat::mc m223] [lindex $col_width 15] [::msgcat::mc m224] [lindex $col_width 16] [::msgcat::mc m225] [lindex $col_width 17] [::msgcat::mc m226] [lindex $col_width 18] [::msgcat::mc m227] [lindex $col_width 19] [::msgcat::mc m228] [lindex $col_width 20] [::msgcat::mc m229] [lindex $col_width 21] [::msgcat::mc m230] [lindex $col_width 22] [::msgcat::mc m231] [lindex $col_width 23] [::msgcat::mc m232] [lindex $col_width 24] [::msgcat::mc m233] [lindex $col_width 25] [::msgcat::mc m234] [lindex $col_width 26] [::msgcat::mc m235] [lindex $col_width 27] [::msgcat::mc m236] [lindex $col_width 28] [::msgcat::mc m237] [lindex $col_width 29] [::msgcat::mc m238] [lindex $col_width 30] [::msgcat::mc m239] [lindex $col_width 31] [::msgcat::mc m240] [lindex $col_width 32] [::msgcat::mc m241] [lindex $col_width 33] [::msgcat::mc m242]]
				puts $players_table_file_ID [format $format_string [lindex $col_width 0] [::tcl::string::repeat "-" [lindex $ul_width 0]] [lindex $col_width 1] [::tcl::string::repeat "-" [lindex $ul_width 1]] [lindex $col_width 2] [::tcl::string::repeat "-" [lindex $ul_width 2]] [lindex $col_width 3] [::tcl::string::repeat "-" [lindex $ul_width 3]] [lindex $col_width 4] [::tcl::string::repeat "-" [lindex $ul_width 4]] [lindex $col_width 5] [::tcl::string::repeat "-" [lindex $ul_width 5]] [lindex $col_width 6] [::tcl::string::repeat "-" [lindex $ul_width 6]] [lindex $col_width 7] [::tcl::string::repeat "-" [lindex $ul_width 7]] [lindex $col_width 8] [::tcl::string::repeat "-" [lindex $ul_width 8]] [lindex $col_width 9] [::tcl::string::repeat "-" [lindex $ul_width 9]] [lindex $col_width 10] [::tcl::string::repeat "-" [lindex $ul_width 10]] [lindex $col_width 11] [::tcl::string::repeat "-" [lindex $ul_width 11]] [lindex $col_width 12] [::tcl::string::repeat "-" [lindex $ul_width 12]] [lindex $col_width 13] [::tcl::string::repeat "-" [lindex $ul_width 13]] [lindex $col_width 14] [::tcl::string::repeat "-" [lindex $ul_width 14]] [lindex $col_width 15] [::tcl::string::repeat "-" [lindex $ul_width 15]] [lindex $col_width 16] [::tcl::string::repeat "-" [lindex $ul_width 16]] [lindex $col_width 17] [::tcl::string::repeat "-" [lindex $ul_width 17]] [lindex $col_width 18] [::tcl::string::repeat "-" [lindex $ul_width 18]] [lindex $col_width 19] [::tcl::string::repeat "-" [lindex $ul_width 19]] [lindex $col_width 20] [::tcl::string::repeat "-" [lindex $ul_width 20]] [lindex $col_width 21] [::tcl::string::repeat "-" [lindex $ul_width 21]] [lindex $col_width 22] [::tcl::string::repeat "-" [lindex $ul_width 22]] [lindex $col_width 23] [::tcl::string::repeat "-" [lindex $ul_width 23]] [lindex $col_width 24] [::tcl::string::repeat "-" [lindex $ul_width 24]] [lindex $col_width 25] [::tcl::string::repeat "-" [lindex $ul_width 25]] [lindex $col_width 26] [::tcl::string::repeat "-" [lindex $ul_width 26]] [lindex $col_width 27] [::tcl::string::repeat "-" [lindex $ul_width 27]] [lindex $col_width 28] [::tcl::string::repeat "-" [lindex $ul_width 28]] [lindex $col_width 29] [::tcl::string::repeat "-" [lindex $ul_width 29]] [lindex $col_width 30] [::tcl::string::repeat "-" [lindex $ul_width 30]]  [lindex $col_width 31] [::tcl::string::repeat "-" [lindex $ul_width 31]] [lindex $col_width 32] [::tcl::string::repeat "-" [lindex $ul_width 32]] [lindex $col_width 33] [::tcl::string::repeat "-" [lindex $ul_width 33]]]
				# Retrieving the data and building the table.
				foreach lower_nick [::tcl::dict::keys [::tcl::dict::get $::DuckHunt::player_data $chan]] {
					lassign [::DuckHunt::get_level_and_grantings [::DuckHunt::get_data $lower_nick $chan "xp"]] level required_xp accuracy deflection defense jamming ammos_per_clip ammo_clips {} {} {}
					set rank [::DuckHunt::lvl2rank $level]
					foreach varname {gun jammed current_ammo_clip remaining_ammo_clips xp ducks_shot golden_ducks_shot missed_shots empty_shots humans_shot wild_shots bullets_received deflected_bullets deaths confiscated_weapons jammed_weapons best_time cumul_reflex_time nick items last_activity} {
						set $varname [::DuckHunt::get_data $lower_nick $chan $varname]
					}
					set karma [::DuckHunt::calculate_karma $wild_shots $humans_shot $ducks_shot 1]
					set total_ammo [expr {$ducks_shot + $missed_shots}]
					set xp_to_lvlup [expr {$required_xp - $xp}]
					if { $total_ammo != 0 } {
						set effective_accuracy [::DuckHunt::format_floating_point_value [expr {(100.0 * $ducks_shot) / $total_ammo}] 2]
					} else {
						set effective_accuracy -1
					}
					set neutralized_bullets [expr {$bullets_received - $deaths - $deflected_bullets}]
					if { $best_time == -1 } {
						set best_time 9999999999
					}
					if { $ducks_shot != 0 } {
						set average_reflex_time [format "%.3f" [expr {($cumul_reflex_time / 1000.0) / $ducks_shot}]]
					} else {
						set average_reflex_time "9999999999"
					}
					lappend data_table [list $nick $last_activity $xp $level $xp_to_lvlup $current_ammo_clip $ammos_per_clip $remaining_ammo_clips $ammo_clips $accuracy $effective_accuracy $deflection $defense $jamming $jammed $jammed_weapons $gun $confiscated_weapons $ducks_shot $golden_ducks_shot $missed_shots $empty_shots $humans_shot $wild_shots $total_ammo $bullets_received $neutralized_bullets $deflected_bullets $deaths $best_time $average_reflex_time $karma $rank $items]
				}
				# Sorting the table.
				switch -- $sort_by {
					"nick" - "rank" {
						# In alphabetical order.
						set data_table [lsort -dictionary -index [::tcl::dict::get $indexes $sort_by] [lsort -dictionary -index 0 $data_table]]
					}
					"best_time" - "average_reflex_time" {
						# In ascending numerical order.
						set data_table [lsort -real -index [::tcl::dict::get $indexes $sort_by] [lsort -dictionary -index 0 $data_table]]
					}
					"items" {
						# In alphabetical order then by decreasing string length
						set data_table [lsort -decreasing -command {apply {{string_a string_b} {expr {[string length $string_a] - [string length $string_b]}}}} -index [::tcl::dict::get $indexes $sort_by] [lsort -dictionary -index [::tcl::dict::get $indexes $sort_by] [lsort -dictionary -index 0 $data_table]]]
					}
					default {
						# In descending numerical order.
						set data_table [lsort -decreasing -real -index [::tcl::dict::get $indexes $sort_by] [lsort -dictionary -index 0 $data_table]]
					}
				}
				# Writing the table to the file.
				foreach entry $data_table {
					lassign $entry nick last_activity xp level xp_to_lvlup current_ammo_clip ammos_per_clip remaining_ammo_clips ammo_clips accuracy effective_accuracy deflection defense jamming jammed jammed_weapons gun confiscated_weapons ducks_shot golden_ducks_shot missed_shots empty_shots humans_shot wild_shots total_ammo bullets_received neutralized_bullets deflected_bullets deaths best_time average_reflex_time karma rank items
					# Post-processing of the table values.
					if { $effective_accuracy == -1 } {
						set effective_accuracy "-"
					} else {
						set effective_accuracy "${effective_accuracy}%"
					}
					if { $best_time == 9999999999 } {
						set best_time "-"
					} else {
						set best_time [::DuckHunt::adapt_time_resolution [::tcl::string::map {"." ""} $best_time] 1]
					}
					if { $average_reflex_time == 9999999999 } {
						set average_reflex_time "-"
					} else {
						set average_reflex_time [::DuckHunt::adapt_time_resolution [::tcl::string::map {"." ""} $average_reflex_time] 1]
					}
					if { $last_activity == -1 } {
						set last_activity "-"
					} else {
						set last_activity [strftime [::msgcat::mc m422] $last_activity]
					}
					puts $players_table_file_ID [format $format_string [lindex $col_width 0] $nick [lindex $col_width 1] $last_activity [lindex $col_width 2] $xp [lindex $col_width 3] $level [lindex $col_width 4] $xp_to_lvlup [lindex $col_width 5] $current_ammo_clip [lindex $col_width 6] $ammos_per_clip [lindex $col_width 7] $remaining_ammo_clips [lindex $col_width 8] $ammo_clips [lindex $col_width 9] "${accuracy}%" [lindex $col_width 10] $effective_accuracy [lindex $col_width 11] "${deflection}%" [lindex $col_width 12] "${defense}%" [lindex $col_width 13] "${jamming}%" [lindex $col_width 14] $jammed [lindex $col_width 15] $jammed_weapons [lindex $col_width 16] $gun [lindex $col_width 17] $confiscated_weapons [lindex $col_width 18] $ducks_shot [lindex $col_width 19] $golden_ducks_shot [lindex $col_width 20] $missed_shots [lindex $col_width 21] $empty_shots [lindex $col_width 22] $humans_shot [lindex $col_width 23] $wild_shots [lindex $col_width 24] $total_ammo [lindex $col_width 25] $bullets_received [lindex $col_width 26] $neutralized_bullets [lindex $col_width 27] $deflected_bullets [lindex $col_width 28] $deaths [lindex $col_width 29] $best_time [lindex $col_width 30] $average_reflex_time [lindex $col_width 31] $karma [lindex $col_width 32] $rank [lindex $col_width 33] $items]
				}
				# We skip 2 lines between each channel.
				puts $players_table_file_ID ""
				puts $players_table_file_ID ""
				unset data_table
			}
		}
		close $players_table_file_ID
		::DuckHunt::purge_db_from_memory
		# Message: "A report has been generated at location %s"
		::DuckHunt::display_output help NOTICE $src_nick [::msgcat::mc m262 $::DuckHunt::players_table_file]
	}
}
 ###############################################################################
### Gives clips back to everyone every day at midnight.
 ###############################################################################
proc ::DuckHunt::refill_ammo {args} {
	::DuckHunt::read_database
	foreach chan [::tcl::dict::keys $::DuckHunt::player_data] {
		foreach lower_nick [::tcl::dict::keys [::tcl::dict::get $::DuckHunt::player_data $chan]] {
			::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "remaining_ammo_clips" [lindex [::DuckHunt::get_level_and_grantings [::DuckHunt::get_data $lower_nick $chan "xp"]] 7]
		}
		if { $::DuckHunt::hunting_logs } {
			::DuckHunt::add_to_log $chan [unixtime] - - - - "refill_ammo" 0 -
		}
	}
	::DuckHunt::write_database
	::DuckHunt::purge_db_from_memory
}

 ###############################################################################
### Hands back confiscated weapons.
 ###############################################################################
proc ::DuckHunt::hand_back_weapons {args} {
	if { ![::tcl::info::exists ::DuckHunt::player_data] } {
		set must_unload_database 1
		::DuckHunt::read_database
	} else {
		set must_unload_database 0
	}
	# On a single channel only.
	if { [llength $args] == 1 } {
		set chans_to_process [join $args]
	# On all channels.
	} else {
		set chans_to_process [::tcl::dict::keys $::DuckHunt::player_data]
	}
	foreach chan $chans_to_process {
		foreach lower_nick [::tcl::dict::keys [::tcl::dict::get $::DuckHunt::player_data $chan]] {
			if { [::DuckHunt::get_data $lower_nick $chan "gun"] == 0 } {
				::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "gun" 1
			}
		}
		if { $::DuckHunt::hunting_logs } {
			::DuckHunt::add_to_log $chan [unixtime] - - - - "hand_back_weapons" 0 -
		}
	}
	# Note: we don't unload the db from memory if the procedure was
	# called after a duck flight due to gun_hand_back_mode = 2.
	if { $must_unload_database } {
		::DuckHunt::write_database
		::DuckHunt::purge_db_from_memory
	}
}

 ###############################################################################
### We check whether a player is already registered in the database and
### we initialize them if necessary.
 ###############################################################################
proc ::DuckHunt::initialize_player {nick lower_nick chan} {
	if {
		!([::tcl::dict::exists $::DuckHunt::player_data $chan])
		|| !([::tcl::dict::exists $::DuckHunt::player_data $chan $lower_nick])
	} then {
		lassign [::DuckHunt::get_level_and_grantings 0] {} {} {} {} {} {} default_ammos_in_clip default_ammo_clips_per_day {} {} {}
		::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick [::tcl::dict::create "gun" 1 "jammed" 0 "current_ammo_clip" $default_ammos_in_clip "remaining_ammo_clips" $default_ammo_clips_per_day "xp" 0 "ducks_shot" 0 "missed_shots" 0 "empty_shots" 0 "humans_shot" 0 "wild_shots" 0 "bullets_received" 0 "deflected_bullets" 0 "deaths" 0 "confiscated_weapons" 0 "jammed_weapons" 0 "best_time" -1 "cumul_reflex_time" 0 "nick" $nick "items" {} "golden_ducks_shot" 0 "last_activity" [unixtime]]
	}
}

 ###############################################################################
### Returns the value of a user data field.
 ###############################################################################
proc ::DuckHunt::get_data {lower_nick chan field_name} {
	# We remove any expired items from the player's inventory before
	# returning the information.
	if {
		([::tcl::dict::exists $::DuckHunt::player_data $chan])
		&& ([::tcl::dict::exists $::DuckHunt::player_data $chan $lower_nick])
		&& ($field_name eq "items")
	} then {
		set expired_items_found 0
		set item_index 0
		foreach item [set items [::tcl::dict::get $::DuckHunt::player_data $chan $lower_nick "items"]] {
			if {
				([set expiration_date [lindex $item 0]] ne "-")
				&& ($expiration_date < [unixtime])
			} then {
				# Re-read the current (already-modified) items list so successive
				# removals use the correct indices.
				set items [::tcl::dict::get $::DuckHunt::player_data $chan $lower_nick "items"]
				::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace $items $item_index $item_index]
				set expired_items_found 1
				# Do NOT increment item_index — the list just shrank, so the
				# same index now addresses the next element.
			} else {
				incr item_index
			}
		}
		if { $expired_items_found } {
			::DuckHunt::write_database
		}
	}
	# Retrieving the requested information.
	if {
		([::tcl::dict::exists $::DuckHunt::player_data $chan])
		&& ([::tcl::dict::exists $::DuckHunt::player_data $chan $lower_nick])
	} then {
		return [::tcl::dict::get $::DuckHunt::player_data $chan $lower_nick $field_name]
	} else {
		lassign [::DuckHunt::get_level_and_grantings 0] {} {} {} {} {} {} default_ammos_in_clip default_ammo_clips_per_day {} {} {}
		switch -- $field_name {
			"gun" { return 1 }
			"jammed" - "xp" - "ducks_shot" - "golden_ducks_shot" - "missed_shots" - "empty_shots" - "humans_shot" - "wild_shots" - "bullets_received" - "deflected_bullets" - "deaths" - "confiscated_weapons" - "jammed_weapons" - "cumul_reflex_time" { return 0 }
			"current_ammo_clip" { return $default_ammos_in_clip }
			"remaining_ammo_clips" { return $default_ammo_clips_per_day }
			"best_time" { return -1 }
			"rank" { return [::DuckHunt::lvl2rank 1] }
			"nick" {
				# Fixing the nick's case
				if { [onchan $lower_nick $chan] } {
					set nick [lindex [set nick_list [chanlist $chan]] [lsearch -nocase -exact $nick_list $lower_nick]]
				} else {
					set nick $lower_nick
				}
				return $nick
			}
			"items" { return "" }
			"last_activity" { return "-1" }
		}
	}
}

 ###############################################################################
### Increments or decrements the value of a user data field.
 ###############################################################################
proc ::DuckHunt::incr_data {lower_nick chan field_name increment} {
	::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick $field_name [expr {[::DuckHunt::get_data $lower_nick $chan $field_name] + $increment}]
}

 ###############################################################################
### Retrieves information about an item owned by a player.
### Returns $item_index $expiration_date $data 
 ###############################################################################
proc ::DuckHunt::get_item_info {lower_nick chan item_id} {
	if { [set item_index [lsearch -index 1 [::DuckHunt::get_data $lower_nick $chan "items"] "$item_id"]] != -1 } {
		lassign [lindex [::DuckHunt::get_data $lower_nick $chan "items"] $item_index] expiration_date {} data
		return [list $item_index $expiration_date $data]
	} else {
		return {-1 0 "-"}
	}
}

 ###############################################################################
### Decrements an item's use counter.
 ###############################################################################
proc ::DuckHunt::decrement_item_uses {lower_nick chan item_id item_index expiration_date item_uses} {
	incr item_uses -1
	if { $item_uses > 0 } {
		::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace [::DuckHunt::get_data $lower_nick $chan "items"] $item_index $item_index [list $expiration_date $item_id $item_uses]]
	} else {
		::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" [lreplace [::DuckHunt::get_data $lower_nick $chan "items"] $item_index $item_index]
	}
}

 ###############################################################################
### Returns a list containing various pieces of information based on a
### number of xp points:
### {level required_xp accuracy deflection defense jamming ammos_per_clip ammo_clips xp_miss xp_wild_fire xp_accident}
 ###############################################################################
proc ::DuckHunt::get_level_and_grantings {xp} {
	set prev_level ""
	set prev_required_xp "" ; set prev_accuracy "" ; set prev_deflection "" ; set prev_defense ""
	set prev_jamming "" ; set prev_ammo_clip_size "" ; set prev_ammo_clips ""
	set prev_xp_miss "" ; set prev_xp_wild_fire "" ; set prev_xp_accident ""
	foreach level [lsort -integer [array names ::DuckHunt::level_grantings]] {
		lassign [split $::DuckHunt::level_grantings($level) ","] required_xp accuracy deflection defense jamming ammo_clip_size ammo_clips xp_miss xp_wild_fire xp_accident
		if { $xp >= $required_xp } {
			# Player has reached this level — save it and keep looking higher.
			set prev_level $level
			set prev_required_xp $required_xp ; set prev_accuracy $accuracy ; set prev_deflection $deflection
			set prev_defense $defense ; set prev_jamming $jamming ; set prev_ammo_clip_size $ammo_clip_size
			set prev_ammo_clips $ammo_clips ; set prev_xp_miss $xp_miss
			set prev_xp_wild_fire $xp_wild_fire ; set prev_xp_accident $xp_accident
			continue
		} else {
			# Player has not yet reached this level.
			# Return the PREVIOUS level's stats with THIS level's required_xp as the next threshold.
			if { $prev_level ne "" } {
				return [list $prev_level $required_xp [expr {$prev_accuracy}] [expr {$prev_deflection}] [expr {$prev_defense}] [expr {$prev_jamming}] [expr {$prev_ammo_clip_size}] [expr {$prev_ammo_clips}] $prev_xp_miss $prev_xp_wild_fire $prev_xp_accident]
			} else {
				return [list $level $required_xp [expr {$accuracy}] [expr {$deflection}] [expr {$defense}] [expr {$jamming}] [expr {$ammo_clip_size}] [expr {$ammo_clips}] $xp_miss $xp_wild_fire $xp_accident]
			}
		}
	}
	# xp has reached or exceeded the maximum level threshold; return the final level's data.
	# Use prev_required_xp + 1 as the "next threshold" sentinel so xp_to_lvlup is never <= 0.
	return [list $prev_level [expr {$prev_required_xp + 1}] [expr {$prev_accuracy}] [expr {$prev_deflection}] [expr {$prev_defense}] [expr {$prev_jamming}] [expr {$prev_ammo_clip_size}] [expr {$prev_ammo_clips}] $prev_xp_miss $prev_xp_wild_fire $prev_xp_accident]
}

 ###############################################################################
### Recalculates the number of rounds in the weapon and remaining clips
### when a player's level changes, so that the values do not exceed
### the weapon's capacities.
 ###############################################################################
proc ::DuckHunt::recalculate_ammo_on_lvl_change {lower_nick chan} {
	lassign [::DuckHunt::get_level_and_grantings [::DuckHunt::get_data $lower_nick $chan "xp"]] {} {} {} {} {} {} default_ammos_in_clip default_ammo_clips_per_day {} {} {}
	if { [::DuckHunt::get_data $lower_nick $chan "current_ammo_clip"] > $default_ammos_in_clip } {
		::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "current_ammo_clip" $default_ammos_in_clip
	}
	if { [::DuckHunt::get_data $lower_nick $chan "remaining_ammo_clips"] > $default_ammo_clips_per_day } {
		::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "remaining_ammo_clips" $default_ammo_clips_per_day
	}
}

 ###############################################################################
### Finds and removes expired pieces of bread
 ###############################################################################
proc ::DuckHunt::check_for_expired_pieces_of_bread {args} {
	foreach chan [channels] {
		if { [llength [set pieces_of_bread [channel get $chan DuckHunt-PiecesOfBread]]] != 0 } {
			set item_index 0
			foreach expiration_date $pieces_of_bread {
				if { $expiration_date < [unixtime] } {
					channel set $chan DuckHunt-PiecesOfBread [lreplace [channel get $chan DuckHunt-PiecesOfBread] $item_index $item_index]
					if { $::DuckHunt::method == 2 } {
						::DuckHunt::replan_flights - - - $chan "@"
					}
					# Do NOT increment item_index — the list just shrank by one,
					# so the same index now points to the next element.
				} else {
					incr item_index
				}
			}
		}
	}
}

 ###############################################################################
### Converts a level into a rank
 ###############################################################################
proc ::DuckHunt::lvl2rank {level} {
	# m134 is a flat list of rank names, one per level: index 0 = level 0's
	# rank, index 1 = level 1's rank, etc. The rank for a level is therefore
	# at that level's own index.
	return [lindex [::msgcat::mc m134] $level]
}

 ###############################################################################
### Returns the percentage chance that a missed shot hits someone,
### based on the number of users on the channel.
 ###############################################################################
proc ::DuckHunt::determine_chances_to_hit_someone_else {chan duck_present} {
	# We determine the chances that a missed shot hits someone by accident
	# based on the number of users on the channel.
	set num_users [llength [chanlist $chan]]
	# If a duck is in flight.
	if { $duck_present } {
		if { $num_users <= 10 } {
			return $::DuckHunt::chances_to_hit_someone_else_1_10
		} elseif { $num_users <=20 } {
			return $::DuckHunt::chances_to_hit_someone_else_11_20
		} elseif { $num_users <=30 } {
			return $::DuckHunt::chances_to_hit_someone_else_21_30
		} else {
			return $::DuckHunt::chances_to_hit_someone_else_31_
		}
	# If no duck is in flight.
	} else {
		if { $num_users <= 10 } {
			return $::DuckHunt::chances_wild_fire_hit_someone_1_10
		} elseif { $num_users <=20 } {
			return $::DuckHunt::chances_wild_fire_hit_someone_11_20
		} elseif { $num_users <=30 } {
			return $::DuckHunt::chances_wild_fire_hit_someone_21_30
		} else {
			return $::DuckHunt::chances_wild_fire_hit_someone_31_
		}
	}
}

 ###############################################################################
### Returns the nick of a randomly chosen user on $chan, which can be
### neither the Eggdrop's nick nor the nick of the user the bullet
### came from.
 ###############################################################################
proc ::DuckHunt::random_user {chan source_nick} {
	global botnick
	if { $::DuckHunt::exempted_flags eq "" } {
		set user_list [lsearch -all -exact -not -inline [lsearch -all -exact -not -inline [chanlist $chan] $botnick] $source_nick]
	} else {
		set user_list [lsearch -all -exact -not -inline [lsearch -all -exact -not -inline [chanlist $chan "-${::DuckHunt::exempted_flags}&-${::DuckHunt::exempted_flags}"] $botnick] $source_nick]
	}
	if { $user_list eq "" } {
		return "@nobody@"
	} else {
		if { $::DuckHunt::only_hunters_can_be_shot } {
			set hunters_list [::tcl::dict::keys [::tcl::dict::get $::DuckHunt::player_data $chan]]
			foreach hunter $hunters_list {
				if {
					([set index [lsearch -nocase -exact $user_list [set lower_hunter_nick [::tcl::string::tolower $hunter]]]] != -1)
					&& ([expr {[::DuckHunt::get_data $lower_hunter_nick $chan "ducks_shot"] + [::DuckHunt::get_data $lower_hunter_nick $chan "missed_shots"]}] > 0)
				} then {
					lappend tmp_user_list [lindex $user_list $index]
				}
			}
			if { [::tcl::info::exists tmp_user_list] } {
				set user_list $tmp_user_list
			} else {
				return "@nobody@"
			}
		}
		return [lindex $user_list [rand [llength $user_list]]]
	}
}

 ###############################################################################
### Adds information to the daily administration report.
### action can be: soaring shoot reload miss jam die hit deflect wild_fire
 ###############################################################################
proc ::DuckHunt::add_to_log {chan timestamp hunter_nick lower_hunter_nick target_nick shooting_time action noLF extra_data} {
	if { $action in {hit_golden_duck shoot shoot_golden_duck miss empty_shot reload jam unjam unjam_reload accident wild_fire} } {
		lassign [::DuckHunt::get_level_and_grantings [::DuckHunt::get_data $lower_hunter_nick $chan "xp"]] {} {} {} {} {} {} ammos_per_clip ammo_clips
		set ammo [regsub -all "\017" [stripcodes abcgru [::DuckHunt::display_ammo $lower_hunter_nick $chan $ammos_per_clip]] ""]
		set clips [regsub -all "\017" [stripcodes abcgru [::DuckHunt::display_clips $lower_hunter_nick $chan $ammo_clips]] ""]
	}
	# Neutralize the channel component before it becomes a filename. IRC permits
	# "/" in channel names (and networks differ on "\"), so a bot sitting on a
	# channel named e.g. "#../../etc/x" would otherwise make add_to_log write
	# outside log_directory. Collapse any path separators and strip leading dots
	# so the name can neither climb out of nor traverse the log directory.
	# Legitimate channel names contain none of these, so their logs are unchanged.
	set safe_chan [regsub -all {[/\\]} $chan _]
	set safe_chan [string trimleft $safe_chan .]
	if { $safe_chan eq "" } { set safe_chan _ }
	set logfile_ID [open "${::DuckHunt::log_directory}${safe_chan}_[strftime "%Y%m%d" [unixtime]].log" a+]
	switch -- $action {
		"soaring" {
			# Message: "\[%s\]   \\_O<  *QUACK*"
			puts -nonewline $logfile_ID [::msgcat::mc m157 [strftime "%H:%M:%S" $timestamp]]
		}
		"golden_duck_soaring" {
			# Message: "\[%s\]   \\_O<  *QUACK*  \[GOLDEN DUCK\]"
			puts -nonewline $logfile_ID [::msgcat::mc m254 [strftime "%H:%M:%S" $timestamp]]
		}
		"fake_duck_soaring" {
			# Message: "\[%s\]   \\_O<  *QUACK*  \[mechanical duck\]"
			puts -nonewline $logfile_ID [::msgcat::mc m352 [strftime "%H:%M:%S" $timestamp]]
		}
		"launch" {
			# Message: "\[%s\]   \\_O<  *QUACK*   (manual launch by %s)"
			puts -nonewline $logfile_ID [::msgcat::mc m158 [strftime "%H:%M:%S" $timestamp] $hunter_nick]
		}
		"golden_duck_launch" {
			# Message: "\[%s\]   \\_O<  *QUACK*  \[GOLDEN DUCK\]  (manual launch by %s)"
			puts -nonewline $logfile_ID [::msgcat::mc m255 [strftime "%H:%M:%S" $timestamp] $hunter_nick]
		}
		"frightened" {
			# Message: "\[%s\]   ·°'`'°-.,¸¸.·°'` duck scared away"
			puts -nonewline $logfile_ID [::msgcat::mc m159 [strftime "%H:%M:%S" $timestamp]]
		}
		"escaped" {
			# Message: "\[%s\]   ·°'`'°-.,¸¸.·°'` duck gone"
			puts -nonewline $logfile_ID [::msgcat::mc m160 [strftime "%H:%M:%S" $timestamp]]
		}
		"golden_duck_escaped" {
			# Message: "\[%s\]   ·°'`'°-.,¸¸.·°'` golden duck gone"
			puts -nonewline $logfile_ID [::msgcat::mc m276 [strftime "%H:%M:%S" $timestamp]]
		}
		"fake_duck_escaped" {
			# Message: "\[%s\]   ·°'`'°-.,¸¸.·°'` mechanical duck gone"
			puts -nonewline $logfile_ID [::msgcat::mc m355 [strftime "%H:%M:%S" $timestamp]]
		}
		"hit_golden_duck" {
			# Message: " |-- \[%s\] %s (%s|%s)   *BANG* \\_O<  *CHTOK*  \[GOLDEN DUCK\]"
			puts -nonewline $logfile_ID [::msgcat::mc m256 [strftime "%H:%M:%S" $timestamp] $hunter_nick $ammo $clips]
		}		
		"shoot" {
			# Message: " |-- \[%s\] %s (%s|%s)   *BANG* \\_X<  *QUAACK* (%s %s / %s)"
			puts -nonewline $logfile_ID [::msgcat::mc m161 [strftime "%H:%M:%S" $timestamp] $hunter_nick $ammo $clips [::DuckHunt::get_data $lower_hunter_nick $chan "ducks_shot"] [::DuckHunt::plural [::DuckHunt::get_data $lower_hunter_nick $chan "ducks_shot"] [::msgcat::mc m27] [::msgcat::mc m28]] $shooting_time]
		}
		"shoot_golden_duck" {
			# Message: " |-- \[%s\] %s (%s|%s)   *BANG* \\_X<  *QUAACK*  \[GOLDEN DUCK\] (%s %s / %s)"
			puts -nonewline $logfile_ID [::msgcat::mc m257 [strftime "%H:%M:%S" $timestamp] $hunter_nick $ammo $clips [::DuckHunt::get_data $lower_hunter_nick $chan "ducks_shot"] [::DuckHunt::plural [::DuckHunt::get_data $lower_hunter_nick $chan "ducks_shot"] [::msgcat::mc m27] [::msgcat::mc m28]] $shooting_time]
		}
		"miss" {
			# Message: " |-- \[%s\] %s (%s|%s)   *BANG*"
			puts -nonewline $logfile_ID [::msgcat::mc m162 [strftime "%H:%M:%S" $timestamp] $hunter_nick $ammo $clips]
		}
		"empty_shot" {
			# Message: " |-- \[%s\] %s (%s|%s)   *CLICK*"
			puts -nonewline $logfile_ID [::msgcat::mc m163 [strftime "%H:%M:%S" $timestamp] $hunter_nick $ammo $clips]
		}
		"reload" {
			# Message: " |-- \[%s\] %s (%s|%s)   *CLACK CLACK*"
			puts -nonewline $logfile_ID [::msgcat::mc m164 [strftime "%H:%M:%S" $timestamp] $hunter_nick $ammo $clips]
		}
		"jam" {
			# Message: " |-- \[%s\] %s (%s|%s)   *CLACK*"
			puts -nonewline $logfile_ID [::msgcat::mc m165 [strftime "%H:%M:%S" $timestamp] $hunter_nick $ammo $clips]
		}
		"unjam" {
			# Message: " |-- \[%s\] %s (%s|%s)   *Crr..CLICK*"
			puts -nonewline $logfile_ID [::msgcat::mc m166 [strftime "%H:%M:%S" $timestamp] $hunter_nick $ammo $clips]
		}
		"unjam_reload" {
			# Message: " |-- \[%s\] %s (%s|%s)   *Crr..CLICK* *CLACK CLACK*"
			puts -nonewline $logfile_ID [::msgcat::mc m167 [strftime "%H:%M:%S" $timestamp] $hunter_nick $ammo $clips]
		}
		"accident" {
			# Message: " |-- \[%s\] %s (%s|%s)   *BANG*  accident:"
			puts -nonewline $logfile_ID [::msgcat::mc m168 [strftime "%H:%M:%S" $timestamp] $hunter_nick $ammo $clips]
		}
		"die" {
			# Message: " %s *ARG*"
			puts -nonewline $logfile_ID [::msgcat::mc m169 $target_nick]
		}
		"hit" {
			# Message: " %s *CHTOK*"
			puts -nonewline $logfile_ID [::msgcat::mc m170 $target_nick]
		}
		"deflect" {
			# Message: " %s *PIEWWW*"
			puts -nonewline $logfile_ID [::msgcat::mc m171 $target_nick]
		}
		"wild_fire" {
			# Message: " |-- \[%s\] %s (%s|%s)   *BANG* wild"
			puts -nonewline $logfile_ID [::msgcat::mc m172 [strftime "%H:%M:%S" $timestamp] $hunter_nick $ammo $clips]
		}
		"confiscated" {
			# Message: "   ---> weapon confiscated"
			puts -nonewline $logfile_ID [::msgcat::mc m173]
		}
		"dead_duck" {
			# Message: " \\_X<  *QUAACK*"
			puts -nonewline $logfile_ID [::msgcat::mc m174]
		}
		"dead_golden_duck" {
			# Message: " \\_X<  *QUAACK*  \[GOLDEN DUCK\]"
			puts -nonewline $logfile_ID [::msgcat::mc m258]
		}
		"dead_fake_duck" {
			# Message: " \\_X<  *BZZzZzt*  \[mechanical duck\]"
			puts -nonewline $logfile_ID [::msgcat::mc m360]
		}
		"refill_ammo" {
			# Message: "\[%s\]   ammunition resupply"
			puts -nonewline $logfile_ID [::msgcat::mc m175 [strftime "%H:%M:%S" $timestamp]]
		}
		"hand_back_weapons" {
			# Message: "\[%s\]   hand-back of confiscated weapons"
			puts -nonewline $logfile_ID [::msgcat::mc m176 [strftime "%H:%M:%S" $timestamp]]
		}
		"perm_unarm" {
			# Message: "\[%s\]   permanent disarming of %s by %s"
			puts -nonewline $logfile_ID [::msgcat::mc m177 [strftime "%H:%M:%S" $timestamp] $target_nick $hunter_nick]
		}
		"temp_unarm" {
			# Message: "\[%s\]   temporary disarming of %s by %s"
			puts -nonewline $logfile_ID [::msgcat::mc m178 [strftime "%H:%M:%S" $timestamp] $target_nick $hunter_nick]
		}
		"rearm" {
			# Message: "\[%s\]   rearming of %s by %s"
			puts -nonewline $logfile_ID [::msgcat::mc m179 [strftime "%H:%M:%S" $timestamp] $target_nick $hunter_nick]
		}
		"item_1" {
			# Message: "\[%s\]   \[\$\$\$\]   %s buys a bullet (%s xp)"
			puts -nonewline $logfile_ID [::msgcat::mc m301 [strftime "%H:%M:%S" $timestamp] $hunter_nick $::DuckHunt::extra_ammo_cost]
		}
		"item_2" {
			# Message: "\[%s\]   \[\$\$\$\]   %s buys a clip (%s xp)"
			puts -nonewline $logfile_ID [::msgcat::mc m302 [strftime "%H:%M:%S" $timestamp] $hunter_nick $::DuckHunt::extra_clip_cost]
		}
		"item_3" {
			# Message: "\[%s\]   \[\$\$\$\]   %s buys AP ammunition (%s xp)"
			puts -nonewline $logfile_ID [::msgcat::mc m303 [strftime "%H:%M:%S" $timestamp] $hunter_nick $::DuckHunt::AP_ammo_cost]
		}
		"item_4" {
			# Message: "\[%s\]   \[\$\$\$\]   %s buys explosive ammunition (%s xp)"
			puts -nonewline $logfile_ID [::msgcat::mc m304 [strftime "%H:%M:%S" $timestamp] $hunter_nick $::DuckHunt::explosive_ammo_cost]
		}
		"item_5" {
			# Message: "\[%s\]   \[\$\$\$\]   %s buys back their confiscated weapon (%s xp)"
			puts -nonewline $logfile_ID [::msgcat::mc m305 [strftime "%H:%M:%S" $timestamp] $hunter_nick $::DuckHunt::hand_back_confiscated_weapon_cost]
		}
		"item_6" {
			# Message: "\[%s\]   \[\$\$\$\]   %s buys grease (%s xp)"
			puts -nonewline $logfile_ID [::msgcat::mc m306 [strftime "%H:%M:%S" $timestamp] $hunter_nick $::DuckHunt::grease_cost]
		}
		"item_7" {
			# Message: "\[%s\]   \[\$\$\$\]   %s buys a gun sight (%s xp)"
			puts -nonewline $logfile_ID [::msgcat::mc m307 [strftime "%H:%M:%S" $timestamp] $hunter_nick $::DuckHunt::sight_cost]
		}
		"item_8" {
			# Message: "\[%s\]   \[\$\$\$\]   %s buys an infrared detector (%s xp)"
			puts -nonewline $logfile_ID [::msgcat::mc m308 [strftime "%H:%M:%S" $timestamp] $hunter_nick $::DuckHunt::infrared_detector_cost]
		}
		"item_9" {
			# Message: "\[%s\]   \[\$\$\$\]   %s buys a silencer (%s xp)"
			puts -nonewline $logfile_ID [::msgcat::mc m309 [strftime "%H:%M:%S" $timestamp] $hunter_nick $::DuckHunt::silencer_cost]
		}
		"item_10" {
			# Message: "\[%s\]   \[\$\$\$\]   %s buys a four-leaf clover +%s (%s xp)"
			puts -nonewline $logfile_ID [::msgcat::mc m310 [strftime "%H:%M:%S" $timestamp] $hunter_nick $extra_data $::DuckHunt::four_leaf_clover_cost]
		}
		"item_11" {
			# Message: "\[%s\]   \[\$\$\$\]   %s buys sunglasses (%s xp)"
			puts -nonewline $logfile_ID [::msgcat::mc m311 [strftime "%H:%M:%S" $timestamp] $hunter_nick $::DuckHunt::sunglasses_cost]
		}
		"item_12" {
			# Message: "\[%s\]   \[\$\$\$\]   %s buys spare clothes (%s xp)"
			puts -nonewline $logfile_ID [::msgcat::mc m312 [strftime "%H:%M:%S" $timestamp] $hunter_nick $::DuckHunt::spare_clothes_cost]
		}
		"item_13" {
			# Message: "\[%s\]   \[\$\$\$\]   %s buys a cleaning brush (%s xp)"
			puts -nonewline $logfile_ID [::msgcat::mc m313 [strftime "%H:%M:%S" $timestamp] $hunter_nick $::DuckHunt::brush_for_weapon_cost]
		}
		"item_14" {
			# Message: "\[%s\]   \[\$\$\$\]   %s buys a mirror for %s (%s xp)"
			puts -nonewline $logfile_ID [::msgcat::mc m314 [strftime "%H:%M:%S" $timestamp] $hunter_nick $target_nick $::DuckHunt::mirror_cost]
		}
		"item_15" {
			# Message: "\[%s\]   \[\$\$\$\]   %s buys a handful of sand for %s (%s xp)"
			puts -nonewline $logfile_ID [::msgcat::mc m315 [strftime "%H:%M:%S" $timestamp] $hunter_nick $target_nick $::DuckHunt::sand_cost]
		}
		"item_16" {
			# Message: "\[%s\]   \[\$\$\$\]   %s buys a water bucket for %s (%s xp)"
			puts -nonewline $logfile_ID [::msgcat::mc m316 [strftime "%H:%M:%S" $timestamp] $hunter_nick $target_nick $::DuckHunt::water_bucket_cost]
		}
		"item_17" {
			# Message: "\[%s\]   \[\$\$\$\]   %s buys a sabotage for %s (%s xp)"
			puts -nonewline $logfile_ID [::msgcat::mc m317 [strftime "%H:%M:%S" $timestamp] $hunter_nick $target_nick $::DuckHunt::sabotage_cost]
		}
		"item_18" {
			# Message: "\[%s\]   \[\$\$\$\]   %s buys life insurance (%s xp)"
			puts -nonewline $logfile_ID [::msgcat::mc m318 [strftime "%H:%M:%S" $timestamp] $hunter_nick $::DuckHunt::life_insurance_cost]
		}
		"item_19" {
			# Message: "\[%s\]   \[\$\$\$\]   %s buys liability insurance (%s xp)"
			puts -nonewline $logfile_ID [::msgcat::mc m319 [strftime "%H:%M:%S" $timestamp] $hunter_nick $::DuckHunt::liability_insurance_cost]
		}
		"item_20" {
			# Message: "\[%s\]   \[\$\$\$\]   %s buys a duck call (%s xp)"
			puts -nonewline $logfile_ID [::msgcat::mc m320 [strftime "%H:%M:%S" $timestamp] $hunter_nick $::DuckHunt::decoy_cost]
		}
		"item_21" {
			# Message: "\[%s\]   \[\$\$\$\]   %s buys a piece of bread (%s xp)"
			puts -nonewline $logfile_ID [::msgcat::mc m321 [strftime "%H:%M:%S" $timestamp] $hunter_nick $::DuckHunt::piece_of_bread_cost]
		}
		"item_22" {
			# Message: "\[%s\]   \[\$\$\$\]   %s buys a duck detector (%s xp)"
			puts -nonewline $logfile_ID [::msgcat::mc m322 [strftime "%H:%M:%S" $timestamp] $hunter_nick $::DuckHunt::duck_detector_cost]
		}
		"item_23" {
			# Message: "\[%s\]   \[\$\$\$\]   %s buys a mechanical duck (%s xp)"
			puts -nonewline $logfile_ID [::msgcat::mc m323 [strftime "%H:%M:%S" $timestamp] $hunter_nick $::DuckHunt::fake_duck_cost]
		}
		"merge_stats_1" {
			lassign $extra_data src_stats dst_stats resulting_stats
			# Message: "\[%s\]   \[Stats transfer\]   rename hunter to disarmed hunter: %s \{%s\} + %s \{%s\} = %s \{%s\}"
			puts -nonewline $logfile_ID [::msgcat::mc m389 [strftime "%H:%M:%S" $timestamp] $hunter_nick $src_stats $target_nick $dst_stats $target_nick $resulting_stats]
		}
		"merge_stats_2" {
			lassign $extra_data src_stats dst_stats resulting_stats
			# Message: "\[%s\]   \[Stats transfer\]   rename disarmed hunter to disarmed hunter: %s \{%s\} + %s \{%s\} = %s \{%s\}"
			puts -nonewline $logfile_ID [::msgcat::mc m390 [strftime "%H:%M:%S" $timestamp] $hunter_nick $src_stats $target_nick $dst_stats $target_nick $resulting_stats]
		}
		"merge_stats_3" {
			lassign $extra_data src_stats dst_stats resulting_stats
			# Message: "\[%s\]   \[Stats transfer\]   rename non-hunter to hunter: %s \{%s\} + %s \{%s\} = %s \{%s\}"
			puts -nonewline $logfile_ID [::msgcat::mc m391 [strftime "%H:%M:%S" $timestamp] $hunter_nick $src_stats $target_nick $dst_stats $target_nick $resulting_stats]
		}
		"merge_stats_4" {
			lassign $extra_data src_stats dst_stats resulting_stats
			# Message: "\[%s\]   \[Stats transfer\]   rename hunter to hunter: %s \{%s\} + %s \{%s\} = %s \{%s\}"
			puts -nonewline $logfile_ID [::msgcat::mc m392 [strftime "%H:%M:%S" $timestamp] $hunter_nick $src_stats $target_nick $dst_stats $target_nick $resulting_stats]
		}
		"merge_stats_5" {
			lassign $extra_data src_stats dst_stats resulting_stats
			# Message: "\[%s\]   \[Stats transfer\]   manual merge: %s \{%s\} + %s \{%s\} = %s \{%s\}"
			puts -nonewline $logfile_ID [::msgcat::mc m420 [strftime "%H:%M:%S" $timestamp] $hunter_nick $src_stats $target_nick $dst_stats $target_nick $resulting_stats]
		}
		"drop" {
			# Message: " |-- \[%s\] %s \[drop: %s\]"
			puts -nonewline $logfile_ID [::msgcat::mc m419 [strftime "%H:%M:%S" $timestamp] $hunter_nick $extra_data]
		}
	}
	if { !$noLF } {
		puts -nonewline $logfile_ID "\n"
	}
	close $logfile_ID
}

 ###############################################################################
### Reading the database.
 ###############################################################################
proc ::DuckHunt::read_database {} {
	incr ::DuckHunt::db_sessions
	if { [file exists $::DuckHunt::db_file] } {
		# If the file can't be opened or doesn't parse (hand-edited, truncated
		# by a full disk...), every command used to throw from here -- and any
		# path that then reached write_database would replace the damaged
		# file with whatever was in memory, i.e. nothing. Play now continues
		# on an empty in-memory table, and write_database refuses to touch
		# the file (see db_unreadable) until it reads cleanly again.
		if { [catch {::DuckHunt::read_database_file} err] } {
			if { !$::DuckHunt::db_unreadable } {
				putloglev o * "\00304\[Duck Hunt - error\]\003 can't read $::DuckHunt::db_file ($err). Nothing will be saved until it is fixed."
			}
			set ::DuckHunt::db_unreadable 1
			set ::DuckHunt::player_data ""
		} else {
			set ::DuckHunt::db_unreadable 0
		}
	} else {
		set ::DuckHunt::db_unreadable 0
		set ::DuckHunt::player_data ""
	}
}

proc ::DuckHunt::read_database_file {} {
	set dbfile_ID [::datadir::reader $::DuckHunt::db_file]
	try {
		set bad_header 0
		gets $dbfile_ID first_line
		# If the header does not exist, we make a note to rewrite the database to
		# remedy this.
		if { ![::tcl::string::match "--- *" $first_line] } {
			set bad_header 1
			seek $dbfile_ID 0
		} else {
			# If the header does not match the current version, we make a note to
			# rewrite the database to remedy this.
			if { [lindex [regexp -inline {v([^\s]+)} $first_line] 1] ne $::DuckHunt::version } {
				set bad_header 1
			}
			# Skip remaining header lines until the closing "---" sentinel.
			while { [gets $dbfile_ID _skip_line] >= 0 && $_skip_line ne "---" } {
				continue
			}
			if {$_skip_line ne "---"} {error "incomplete database header"}
		}
		set ::DuckHunt::player_data [read -nonewline $dbfile_ID]
	} finally {
		close $dbfile_ID
	}
	# Validate the structure before anything uses it: chan -> nick -> fields.
	::tcl::dict::for {chan players} $::DuckHunt::player_data {
		::tcl::dict::for {lower_nick fields} $players { ::tcl::dict::size $fields }
	}
	# We check whether the database is in a format older than v2 and
	# needs to be converted.
	foreach chan [::tcl::dict::keys $::DuckHunt::player_data] {
		set converted_db_from_v1 0
		foreach lower_nick [::tcl::dict::keys [::tcl::dict::get $::DuckHunt::player_data $chan]] {
			# If the number of fields in an entry = 21 then the conversion is
			# not necessary.
			if { [llength [::tcl::dict::keys [::tcl::dict::get $::DuckHunt::player_data $chan $lower_nick]]] == 21 } {
				set converted_db_from_v1 0
				break
			} else {
				if { !$converted_db_from_v1 } {
					# Message: "\00314\[%s\]\017  A database in an old format has been detected. Converting..."
					::DuckHunt::display_output loglev - - [::msgcat::mc m260 $::DuckHunt::scriptname]
					set bad_header 1
				}
				set converted_db_from_v1 1
				::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "items" {}
				::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "golden_ducks_shot" 0
				::tcl::dict::set ::DuckHunt::player_data $chan $lower_nick "last_activity" -1
			}
		}
		if { !$converted_db_from_v1 } {
			break
		}
	}
	# (The read handle is already closed, right after the read above, so
	# a failure in the rewrite below can't leak it.)
	if { $bad_header } {
		::DuckHunt::write_database
		# Message: "\00314\[%s\]\017  The database has been successfully updated to version %s."
		::DuckHunt::display_output loglev - - [::msgcat::mc m83 $::DuckHunt::scriptname $::DuckHunt::version]
	}
}

 ###############################################################################
### Writing the database.
 ###############################################################################
proc ::DuckHunt::write_database {} {
	if { $::DuckHunt::db_unreadable || ![info exists ::DuckHunt::player_data] } { return }
	# A write error (disk full, permissions) used to throw out of here with
	# the temp file's handle still open -- one leaked descriptor per command
	# -- and abort whatever game command called it. Now it's logged, the
	# handle closed and the partial temp file removed; the live file is
	# untouched.
	if { [catch {::DuckHunt::write_database_file} err] } {
		catch { close $::DuckHunt::write_fd }
		catch { file delete -- $::DuckHunt::write_tmp }
		putloglev o * "\00304\[Duck Hunt - error\]\003 couldn't save $::DuckHunt::db_file: $err"
	}
	set ::DuckHunt::write_fd ""
	unset -nocomplain ::DuckHunt::write_tmp
}

proc ::DuckHunt::write_database_file {} {
	# Write to a temp file and rename it over the real db_file instead of
	# truncating db_file directly. write_database runs on nearly every game
	# command (per read_database's comment above), so a disk-full error or a
	# bot crash/kill partway through the old direct-write left the ONLY copy
	# of every player's stats truncated or corrupted, with backup_db's daily
	# .bak the sole recovery. The rename is atomic, so a failure while
	# writing the .tmp leaves the live db_file completely untouched.
	set dbfile_tmp ""
	set dbfile_ID [set ::DuckHunt::write_fd [::datadir::temp $::DuckHunt::db_file dbfile_tmp]]
	set ::DuckHunt::write_tmp $dbfile_tmp
	# Text: "--- %s v%s - Database containing the participants' data and statistics ---"
	puts $dbfile_ID [::msgcat::mc m84 $::DuckHunt::scriptname $::DuckHunt::version]
	# Text: "--- structure : #chan1 {player1 {gun jammed current_ammo_clip remaining_ammo_clips xp ducks_shot missed_shots empty_shots humans_shot wild_shots bullets_received deflected_bullets deaths confiscated_weapons jammed_weapons best_time cumul_reflex_time nick items golden_ducks last_activity} player2 {...}} #chan2 {...}"
	puts $dbfile_ID [::msgcat::mc m85]
	# Text: ---			gun : 1 = armed, 0 = temporary disarming, -1 = permanent disarming.
	puts $dbfile_ID [::msgcat::mc m86]
	# Text: "---			jammed : Can be 1 or 0 depending on whether the weapon is jammed or not."
	puts $dbfile_ID [::msgcat::mc m87]
	# Text: "---			current_ammo_clip : Number of rounds remaining in the weapon (-1 = unlimited)."
	puts $dbfile_ID [::msgcat::mc m88]
	# Text: "---			remaining_ammo_clips : Number of clips remaining (-1 = unlimited)."
	puts $dbfile_ID [::msgcat::mc m89]
	# Text: "---			xp : Number of experience points acquired."
	puts $dbfile_ID [::msgcat::mc m90]
	# Text: "---			ducks_shot : Number of ducks shot down."
	puts $dbfile_ID [::msgcat::mc m91]
	# Text: "---			missed_shots : Number of missed shots (includes hunting accidents)."
	puts $dbfile_ID [::msgcat::mc m92]
	# Text: "---			empty_shots : Number of shot attempts with no bullet in the clip."
	puts $dbfile_ID [::msgcat::mc m93]
	# Text: "---			humans_shot : Number of users hit by accident."
	puts $dbfile_ID [::msgcat::mc m94]
	# Text: "---			wild_shots : Number of shots fired with no duck in flight."
	puts $dbfile_ID [::msgcat::mc m95]
	# Text: "---			bullets_received : Number of times targeted in a hunting accident."
	puts $dbfile_ID [::msgcat::mc m96]
	# Text: "---			deflected_bullets : Number of accidental shots deflected towards another user."
	puts $dbfile_ID [::msgcat::mc m97]
	# Text: "---			deaths : Number of times killed by a bullet."
	puts $dbfile_ID [::msgcat::mc m98]
	# Text: "---			confiscated_weapons : Number of weapons confiscated."
	puts $dbfile_ID [::msgcat::mc m99]
	# Text: "---			jammed_weapons : Number of weapons jammed."
	puts $dbfile_ID [::msgcat::mc m100]
	# Text: "---			best_time : Best time for shooting down a duck. (-1 = not yet initialized)"
	puts $dbfile_ID [::msgcat::mc m101]
	# Text: "---			cumul_reflex_time : Cumulative reflex time."
	puts $dbfile_ID [::msgcat::mc m202]
	# Text: "---			nick : Player's name with the original character case."
	puts $dbfile_ID [::msgcat::mc m203]
	# Text: "---			items : Special items owned by the player."
	puts $dbfile_ID "---\t\t\titems : Special items owned by the player."
	# Text: "---			golden_ducks : Number of golden ducks shot down."
	puts $dbfile_ID [::msgcat::mc m272]
	# Text: "---			last_activity : Date at which the player was last active."
	puts $dbfile_ID [::msgcat::mc m423]
	puts $dbfile_ID "---"
	if { $::DuckHunt::player_data ne "" } {
		puts $dbfile_ID $::DuckHunt::player_data
	} else {
		puts $dbfile_ID {}
	}
	close $dbfile_ID
	::datadir::commit $dbfile_tmp $::DuckHunt::db_file
	return
}

 ###############################################################################
### Unloading the database from memory after checking that it is
### no longer in use.
 ###############################################################################
###############################################################################
### Ducks in flight and pending launches across a reload, restart or kill.
###############################################################################
# Where save_flights_on_shutdown keeps them: next to the database.
proc ::DuckHunt::flights_file {} {
	return [file join [file dirname $::DuckHunt::db_file] "flights_in_progress.db"]
}

# A snapshot of everything in progress, as plain data:
#   ducks    chan -> list of {seconds_left ms_since_takeoff rest_of_session}
#   launches list of {seconds_left duck_soaring_command}
# Times are relative, so the clock effectively stops while the bot is down:
# a duck with 40s left before a restart still has 40s once it's back.
proc ::DuckHunt::snapshot_flights {} {
	set now_ms [::tcl::clock::milliseconds]
	set escapes {}
	set launches {}
	set ducks {}
	foreach running_utimer [utimers] {
		lassign $running_utimer secs command timer_id
		switch -- [lindex $command 0] {
			::DuckHunt::duck_soaring { lappend launches [list $secs $command] }
			::DuckHunt::terminate_duck_session { ::tcl::dict::set escapes $timer_id $secs }
			::DuckHunt::restore_flights {
				# Still waiting for the bot to rejoin from an earlier restore.
				set pending [lindex $command 1]
				lappend launches {*}[::tcl::dict::get $pending launches]
				::tcl::dict::for {chan chan_ducks} [::tcl::dict::get $pending ducks] {
					::tcl::dict::lappend ducks $chan {*}$chan_ducks
				}
			}
		}
	}
	::tcl::dict::for {chan sessions} $::DuckHunt::duck_sessions {
		foreach session $sessions {
			set timer_id [lindex $session 0]
			if { [::tcl::dict::exists $escapes $timer_id] } {
				set secs [::tcl::dict::get $escapes $timer_id]
			} else {
				set secs $::DuckHunt::escape_time
			}
			::tcl::dict::lappend ducks $chan [list $secs [expr {$now_ms - [lindex $session 1]}] [lrange $session 2 end]]
		}
	}
	return [::tcl::dict::create ducks $ducks launches $launches]
}

# Re-creates a snapshot. After a restart the script loads before the bot has
# rejoined its channels, so anything for a channel it isn't on yet is held
# back and retried every 5 seconds (for up to 10 minutes): a duck taking off
# or escaping in a channel the bot isn't in would just be lost.
proc ::DuckHunt::restore_flights {snapshot {attempt 0}} {
	set now_ms [::tcl::clock::milliseconds]
	set waiting_ducks {}
	set waiting_launches {}
	::tcl::dict::for {chan chan_ducks} [::tcl::dict::get $snapshot ducks] {
		if { ![validchan $chan] || ![channel get $chan DuckHunt] } { continue }
		if { ![botonchan $chan] } {
			::tcl::dict::set waiting_ducks $chan $chan_ducks
			continue
		}
		foreach duck $chan_ducks {
			lassign $duck secs elapsed_ms rest
			set timer_id [utimer [expr {max(1, $secs)}] [list ::DuckHunt::terminate_duck_session $chan 0]]
			::tcl::dict::lappend ::DuckHunt::duck_sessions $chan [list $timer_id [expr {$now_ms - $elapsed_ms}] {*}$rest]
		}
	}
	foreach launch [::tcl::dict::get $snapshot launches] {
		lassign $launch secs command
		set chan [lindex $command 1]
		if { ![validchan $chan] } { continue }
		if { ![botonchan $chan] } {
			lappend waiting_launches $launch
			continue
		}
		utimer [expr {max(1, $secs)}] $command
	}
	if { [::tcl::dict::size $waiting_ducks] || [llength $waiting_launches] } {
		if { $attempt < 120 } {
			utimer 5 [list ::DuckHunt::restore_flights [::tcl::dict::create ducks $waiting_ducks launches $waiting_launches] [incr attempt]]
		} else {
			putlog "\00304\[Duck Hunt - error\]\003 gave up restoring ducks for channels the bot never rejoined: [lsort -unique [concat [::tcl::dict::keys $waiting_ducks] [lmap l $waiting_launches {lindex $l 1 1}]]]"
		}
	}
}

# evnt bind: prerestart / die / sigterm / sigquit / sighup. Writes the
# snapshot to disk (atomically) so the next start can restore it. With
# die-on-sigterm/sighup set to 0 the bot doesn't actually stop on those
# signals, and a file left behind would replay these ducks after some later
# crash -- so for signals it's removed again after 30 seconds if the bot is
# still running. Must return 0: a 1 tells Eggdrop to skip its own handling.
proc ::DuckHunt::save_flights_on_shutdown {type} {
	set file [::DuckHunt::flights_file]
	set snapshot [::DuckHunt::snapshot_flights]
	if { ![::tcl::dict::size [::tcl::dict::get $snapshot ducks]] && ![llength [::tcl::dict::get $snapshot launches]] } {
		catch { file delete -- $file }
		return 0
	}
	set fd ""
	if { [catch {
		set fd [::datadir::temp $file flight_tmp]
		puts $fd [list [unixtime] $snapshot]
		close $fd
		set fd ""
		::datadir::commit $flight_tmp $file
	} err] } {
		if { $fd ne "" } { catch { close $fd } }
		catch { file delete -- $flight_tmp }
		putloglev o * "\00304\[Duck Hunt - error\]\003 couldn't save ducks in flight: $err"
		return 0
	}
	if { $type ni {prerestart die} } {
		utimer 30 [list ::DuckHunt::discard_flights_file]
	}
	return 0
}

proc ::DuckHunt::discard_flights_file {} {
	catch { file delete -- [::DuckHunt::flights_file] }
}

proc ::DuckHunt::db_watchdog {args} {
	# read_database/purge_db_from_memory are a counted pair. Any error between
	# them (a bad value in the db, a failed kick...) left the count above
	# zero forever, so player_data was never unloaded again -- and
	# hand_back_weapons, which only reloads when player_data is absent, then
	# worked on that stale copy and its changes were never saved. Time binds
	# never run in the middle of another handler, so a nonzero count here is
	# always a leftover.
	if { $::DuckHunt::db_sessions != 0 } {
		set ::DuckHunt::db_sessions 0
		unset -nocomplain ::DuckHunt::player_data
	}
}

proc ::DuckHunt::purge_db_from_memory {} {
 	incr ::DuckHunt::db_sessions -1
	if {
		(!$::DuckHunt::db_sessions)
		&& ([::tcl::info::exists ::DuckHunt::player_data])
	} then {
		unset ::DuckHunt::player_data
	}
}

 ###############################################################################
### Tracking of nick changes made in the Eggdrop's presence in order to
### keep the players' names up to date in the database.
 ###############################################################################
proc ::DuckHunt::nickchange_tracking {oldnick host hand chan newnick} {
	if {
		([channel get $chan DuckHunt])
		&& ([set lower_oldnick [::tcl::string::tolower $oldnick]] ne [set lower_newnick [::tcl::string::tolower $newnick]])
	} then {
		set regexpable_prefix [regsub -all {\W} $::DuckHunt::anonym_prefix {\\&}]
		if {
			($::DuckHunt::anonym_prefix ne "")
			&& (![regexp -nocase "^$regexpable_prefix\[0-9\]+$" $oldnick])
			&& ([regexp -nocase "^$regexpable_prefix\[0-9\]+$" $newnick])
		} then {
			return
		} else {
			set old_hash [md5 "$chan,$lower_oldnick"]
			set new_hash [md5 "$chan,$lower_newnick"]
			set transfers_before [lsort [array get ::DuckHunt::pending_transfers]]
			::DuckHunt::read_database
			if { [::tcl::dict::exists $::DuckHunt::player_data $chan] } {
				# If $newnick has stats, we record the nick change but we don't
				# perform the transfer or merge now.
				if { [::tcl::dict::exists $::DuckHunt::player_data $chan $lower_newnick] } {
					# We create an array of the form pending_transfers($new_hash)={$oldnick $newnick}
					# The rename or merge will only be performed when the player
					# participates in the game, in order to reduce the risk of score
					# theft.
					# If a reverse entry already exists in the array, we delete it and
					# don't create a new one.
					if {
						([::tcl::info::exists ::DuckHunt::pending_transfers($old_hash)])
						&& ([lindex [::tcl::string::tolower $::DuckHunt::pending_transfers($old_hash)] 0] eq $lower_newnick)
					} then {
						unset ::DuckHunt::pending_transfers($old_hash)
					# Otherwise, if two entries can be factored together, we do it.
					} elseif { $old_hash in [array names ::DuckHunt::pending_transfers] } {
						set ::DuckHunt::pending_transfers($new_hash) $::DuckHunt::pending_transfers($old_hash)
						unset ::DuckHunt::pending_transfers($old_hash)
						if { $::DuckHunt::warn_on_rename } {
							# Message: "\00314\[%s - monitoring\]\017 \002%s\002 (%s) renamed themselves to \002%s\002. \037Note\037 : statistics already exist under this name on %s."
							::DuckHunt::display_output loglev - -  [::msgcat::mc m139 $::DuckHunt::scriptname $oldnick [getchanhost $newnick] $newnick $chan]
						}
					# Otherwise we simply add an entry.
					} else {
						# Third element ([unixtime]) is this entry's creation time,
						# used by prune_pending_transfers to age out entries whose
						# renamed-to nick never comes back to claim the merge. Every
						# reader below uses a 2-arg lassign/lindex, so the extra
						# element is silently ignored where it isn't needed.
						set ::DuckHunt::pending_transfers($new_hash) [list $oldnick $newnick [unixtime]]
						if { $::DuckHunt::warn_on_rename } {
							# Message: "\00314\[%s - monitoring\]\017 \002%s\002 (%s) renamed themselves to \002%s\002. \037Note\037 : statistics already exist under this name on %s."
							::DuckHunt::display_output loglev - -  [::msgcat::mc m139 $::DuckHunt::scriptname $oldnick [getchanhost $newnick] $newnick $chan]
						}
					}
				# If $newnick has no stats, $oldnick had some, and no entry
				# exists under this name in pending_transfers, we add an entry.
				} elseif {
					([::tcl::dict::exists $::DuckHunt::player_data $chan $lower_oldnick])
					&& !([::tcl::info::exists ::DuckHunt::pending_transfers($old_hash)])
				} then {
					# See the sibling assignment above for why the third element
					# ([unixtime]) is here.
					set ::DuckHunt::pending_transfers($new_hash) [list $oldnick $newnick [unixtime]]
				# Deletion of a possible reverse entry in pending_transfers.
				} elseif {
					([::tcl::info::exists ::DuckHunt::pending_transfers($old_hash)])
					&& ([lindex [::tcl::string::tolower $::DuckHunt::pending_transfers($old_hash)] 0] eq $lower_newnick)
				} then {
					unset ::DuckHunt::pending_transfers($old_hash)
				}
			}
			::DuckHunt::purge_db_from_memory
			if { [lsort [array get ::DuckHunt::pending_transfers]] ne $transfers_before } {
				::DuckHunt::update_nickchange_tracking_db
			}
		}
	}
}

 ###############################################################################
### Update of $::DuckHunt::pending_transfers if the user leaves the
### channel.
 ###############################################################################
proc ::DuckHunt::update_nickchange_tracking {nick host hand chan msg} {
	# Fires for every part and every quit on every channel the bot is on --
	# a netsplit is hundreds at once. The file used to be rewritten on each
	# one even though there was almost never anything to remove.
	set hash [md5 "$chan,[::tcl::string::tolower $nick]"]
	if { [::tcl::info::exists ::DuckHunt::pending_transfers($hash)] } {
		unset ::DuckHunt::pending_transfers($hash)
		::DuckHunt::update_nickchange_tracking_db
	}
}

 ###############################################################################
### Update of the db containing the nick-change tracking.
 ###############################################################################
proc ::DuckHunt::update_nickchange_tracking_db {} {
	# Same atomic-write fix as write_database: write to a temp file and
	# rename it into place instead of truncating pending_transfers_file
	# directly, so a failure partway through can't corrupt the on-disk
	# record of in-flight nick-change transfers.
	set pending_transfers_tmp "${::DuckHunt::pending_transfers_file}.tmp"
	set fd ""
	if { [catch {
		set fd [::datadir::temp $::DuckHunt::pending_transfers_file pending_transfers_tmp]
		puts $fd [array get ::DuckHunt::pending_transfers]
		close $fd
		set fd ""
		::datadir::commit $pending_transfers_tmp $::DuckHunt::pending_transfers_file
	} err] } {
		if { $fd ne "" } { catch { close $fd } }
		catch { file delete -- $pending_transfers_tmp }
		putloglev o * "\00304\[Duck Hunt - error\]\003 couldn't save $::DuckHunt::pending_transfers_file: $err"
	}
}

 ###############################################################################
### Ages out abandoned pending_transfers entries: bookkeeping created when
### someone renames to a nick that already has stats, waiting for that
### renamed-to nick to actually play so the merge can complete (see
### nickchange_tracking's "in order to reduce the risk of score theft"). If
### it never plays again, nothing else ever removes that entry -- the only
### existing safeguard is discarding the WHOLE pending_transfers_file at
### load time if its mtime is older than pending_transfers_file_max_age,
### but that check is defeated in practice: update_nickchange_tracking_db
### rewrites the file (refreshing its mtime) on every unrelated rename
### anywhere on the network, so as long as renames keep happening at all,
### the file never looks stale even though individual entries in it are.
### Sweeping per-entry, keyed by each entry's own creation timestamp (added
### above in nickchange_tracking), actually bounds the array's growth.
 ###############################################################################
proc ::DuckHunt::prune_pending_transfers {args} {
	set cutoff [expr { [unixtime] - $::DuckHunt::pending_transfers_file_max_age }]
	set pruned 0
	foreach pending_transfer_hash [array names ::DuckHunt::pending_transfers] {
		# Entries written before this fix has only 2 elements; lindex 2 on
		# those is "", which is not a valid integer and can't be < $cutoff,
		# so they're left alone until they're next touched (created/merged)
		# and picked up a timestamp then -- they are not treated as already
		# expired just for predating this change.
		set created [lindex $::DuckHunt::pending_transfers($pending_transfer_hash) 2]
		if { [::tcl::string::is integer -strict $created] && ($created < $cutoff) } {
			unset ::DuckHunt::pending_transfers($pending_transfer_hash)
			incr pruned
		}
	}
	if { $pruned } {
		::DuckHunt::update_nickchange_tracking_db
	}
}

 ###############################################################################
### Check of pending profile renames / merges.
 ###############################################################################
proc ::DuckHunt::check_for_pending_rename {chan newnick lower_newnick nick_hash} {
	# If the participant has just changed nick, we transfer their statistics.
	if { [::tcl::info::exists ::DuckHunt::pending_transfers($nick_hash)] } {
		set lower_oldnick [::tcl::string::tolower [set oldnick [lindex $::DuckHunt::pending_transfers($nick_hash) 0]]]
		# If $oldnick had stats, we perform a merge with those of
		# $newnick.
		if { [::tcl::dict::exists $::DuckHunt::player_data $chan $lower_oldnick] } {
			foreach varname {gun jammed current_ammo_clip remaining_ammo_clips xp ducks_shot missed_shots empty_shots humans_shot wild_shots bullets_received deflected_bullets deaths confiscated_weapons jammed_weapons best_time cumul_reflex_time nick items golden_ducks_shot last_activity} {
				lappend src_stats [::DuckHunt::get_data $lower_oldnick $chan $varname]
				lappend dst_stats [::DuckHunt::get_data $lower_newnick $chan $varname]
			}
			# If newnick's weapon is confiscated but not oldnick's, then
			# oldnick's stats will not be kept.
			if {
				($::DuckHunt::confiscation_enforcement_on_fusion)
				&& ([::DuckHunt::get_data $lower_newnick $chan "gun"] < 1)
				&& ([::DuckHunt::get_data $lower_oldnick $chan "gun"] == 1)
			} then {
				if { $::DuckHunt::warn_on_takeover } {
					# Message: "\00314\[%s - monitoring\]\017 \002%s\002 (%s) renamed themselves to \002%s\002. Statistics exist for both names but since %s is disarmed, %s should be too. For this reason, the statistics of %s have not been kept: \{%s\}"
					::DuckHunt::display_output loglev - - [::msgcat::mc m245 $::DuckHunt::scriptname $oldnick [getchanhost $newnick] $newnick $newnick $oldnick $oldnick $src_stats]
					if { $::DuckHunt::hunting_logs } {
						::DuckHunt::add_to_log $chan [unixtime] $oldnick - $newnick - "merge_stats_1" 0 [list $src_stats $dst_stats $dst_stats]
					}
				}
				::tcl::dict::unset ::DuckHunt::player_data $chan $lower_oldnick
			# If neither player has a weapon, we only keep the stats of
			# the one with the most xp.
			} elseif {
				($::DuckHunt::confiscation_enforcement_on_fusion)
				&& ([::DuckHunt::get_data $lower_newnick $chan "gun"] < 1)
				&& ([::DuckHunt::get_data $lower_oldnick $chan "gun"] < 1)
			} then {
				if { [::DuckHunt::get_data $lower_newnick $chan "xp"] >= [::DuckHunt::get_data $lower_oldnick $chan "xp"] } {
					if { $::DuckHunt::warn_on_takeover } {
						# Message: "\00314\[%s - monitoring\]\017 \002%s\002 (%s) renamed themselves to \002%s\002. Statistics exist for both names but since both players are disarmed, only the statistics of the player with the most xp will be kept. For this reason, the statistics of %s have not been kept: \{%s\}"
						::DuckHunt::display_output loglev - - [::msgcat::mc m246 $::DuckHunt::scriptname $oldnick [getchanhost $newnick] $newnick $oldnick $src_stats]
						if { $::DuckHunt::hunting_logs } {
							::DuckHunt::add_to_log $chan [unixtime] $oldnick - $newnick - "merge_stats_2" 0 [list $src_stats $dst_stats $dst_stats]
						}
					}
					::tcl::dict::unset ::DuckHunt::player_data $chan $lower_oldnick
				} else {
					if { $::DuckHunt::warn_on_takeover } {
						# Message: "\00314\[%s - monitoring\]\017 \002%s\002 (%s) renamed themselves to \002%s\002. Statistics exist for both names but since both players are disarmed, only the statistics of the player with the most xp will be kept. For this reason, the statistics of %s have not been kept: \{%s\}"
						::DuckHunt::display_output loglev - - [::msgcat::mc m246 $::DuckHunt::scriptname $oldnick [getchanhost $newnick] $newnick $newnick $dst_stats]
						if { $::DuckHunt::hunting_logs } {
							::DuckHunt::add_to_log $chan [unixtime] $oldnick - $newnick - "merge_stats_2" 0 [list $src_stats $dst_stats $src_stats]
						}
					}
					::tcl::dict::set ::DuckHunt::player_data $chan $lower_newnick [::tcl::dict::get $::DuckHunt::player_data $chan $lower_oldnick]
					::tcl::dict::set ::DuckHunt::player_data $chan $lower_newnick "nick" $newnick
					::tcl::dict::unset ::DuckHunt::player_data $chan $lower_oldnick	
				}
			} else {
				if { $::DuckHunt::warn_on_takeover } {
					# Text: "\00314\[%s - monitoring\]\017 \002%s\002 (%s) renamed themselves to \002%s\002. Statistics exist for both names and have been merged. State before merging: %s \{%s\} / %s \{%s\}. This message is displayed to make you aware of the possibility of illegitimate appropriation of stats belonging to someone else."
					::DuckHunt::display_output loglev - - [::msgcat::mc m102 $::DuckHunt::scriptname $oldnick [getchanhost $newnick] $newnick $oldnick $src_stats $newnick $dst_stats]
				}
				::DuckHunt::merge_stats $chan $oldnick $lower_oldnick $newnick $lower_newnick $src_stats $dst_stats 0
			}
			::DuckHunt::recalculate_ammo_on_lvl_change $lower_newnick $chan
			::DuckHunt::write_database
		# If $oldnick had no stats, we report the reassignment on the partyline.
		} elseif { [::tcl::dict::exists $::DuckHunt::player_data $chan $lower_newnick] } {
			foreach varname {gun jammed current_ammo_clip remaining_ammo_clips xp ducks_shot missed_shots empty_shots humans_shot wild_shots bullets_received deflected_bullets deaths confiscated_weapons jammed_weapons best_time cumul_reflex_time nick items golden_ducks_shot last_activity} {
				lappend dst_stats [::DuckHunt::get_data $lower_newnick $chan $varname]
			}
			if { $::DuckHunt::warn_on_takeover } {
				# Text: "\00314\[%s - monitoring\]\017 \002%s\002 (%s) renamed themselves to \002%s\002. Statistics are recorded under the name %s, but not under the name %s; please make sure it is indeed the same person. Current state of the stats: %s \{%s\}. This message is displayed to make you aware of the possibility of illegitimate appropriation of stats belonging to someone else."
				::DuckHunt::display_output loglev - - [::msgcat::mc m127 $::DuckHunt::scriptname $oldnick [getchanhost $newnick] $newnick $newnick $oldnick $newnick $dst_stats]
				if { $::DuckHunt::hunting_logs } {
					::DuckHunt::add_to_log $chan [unixtime] $oldnick - $newnick - "merge_stats_3" 0 [list {} $dst_stats $dst_stats]
				}
			}
		}
		unset ::DuckHunt::pending_transfers($nick_hash)
		::DuckHunt::update_nickchange_tracking_db
	}
}

 ###############################################################################
### Merges one player's statistics with another's.
 ###############################################################################
proc ::DuckHunt::merge_stats {chan src_nick lower_src_nick dst_nick lower_dst_nick args} {
	foreach varname {xp ducks_shot golden_ducks_shot missed_shots empty_shots humans_shot wild_shots bullets_received deflected_bullets deaths confiscated_weapons jammed_weapons cumul_reflex_time} {
		set $varname [expr {[::DuckHunt::get_data $lower_src_nick $chan $varname] + [::DuckHunt::get_data $lower_dst_nick $chan $varname]}]
	}
	set gun [expr {min([::DuckHunt::get_data $lower_src_nick $chan "gun"],[::DuckHunt::get_data $lower_dst_nick $chan "gun"])}]
	set jammed [expr {max([::DuckHunt::get_data $lower_src_nick $chan "jammed"],[::DuckHunt::get_data $lower_dst_nick $chan "jammed"])}]
	# We determine the number of rounds used by each since the last
	# resupply, assuming the weapons were fully loaded at the start
	# (impossible to verify).
	# The total number of rounds used is then deducted from the maximum
	# ammunition count of the destination profile.
	lassign [::DuckHunt::get_level_and_grantings [::DuckHunt::get_data $lower_src_nick $chan "xp"]] {} {} {} {} {} {} src_ammos_per_clip src_ammo_clips
	lassign [::DuckHunt::get_level_and_grantings [::DuckHunt::get_data $lower_dst_nick $chan "xp"]] {} {} {} {} {} {} dst_ammos_per_clip dst_ammo_clips
	set merged_full_ammo [expr {($src_ammos_per_clip * $src_ammo_clips) + $src_ammos_per_clip + ($dst_ammos_per_clip * $dst_ammo_clips) + $dst_ammos_per_clip}]
	set src_ammo_in_clips [expr {([::DuckHunt::get_data $lower_src_nick $chan "remaining_ammo_clips"] * $src_ammos_per_clip)}]
	set src_ammo_in_gun [::DuckHunt::get_data $lower_src_nick $chan "current_ammo_clip"]
	set dst_ammo_in_clips [expr {([::DuckHunt::get_data $lower_dst_nick $chan "remaining_ammo_clips"] * $dst_ammos_per_clip)}]
	set dst_ammo_in_gun [::DuckHunt::get_data $lower_dst_nick $chan "current_ammo_clip"]
	set used_ammo [expr {$merged_full_ammo - $src_ammo_in_clips - $src_ammo_in_gun - $dst_ammo_in_clips - $dst_ammo_in_gun}]
	lassign [::DuckHunt::get_level_and_grantings $xp] {} {} {} {} {} {} resulting_ammos_per_clip resulting_ammo_clips
	if { $resulting_ammos_per_clip > 0 } {
		set current_ammo_clip [expr {$resulting_ammos_per_clip - ($used_ammo % $resulting_ammos_per_clip)}]
		set remaining_ammo_clips [expr {$resulting_ammo_clips - int($used_ammo / double($resulting_ammos_per_clip))}]
	} else {
		set current_ammo_clip 0
		set remaining_ammo_clips 0
	}
	if { $remaining_ammo_clips < 0 } {
		set remaining_ammo_clips 0
		set current_ammo_clip 0
	}
	if { [::DuckHunt::get_data $lower_src_nick $chan "best_time"] == -1 } {
		set best_time [::DuckHunt::get_data $lower_dst_nick $chan "best_time"]
	} elseif { [::DuckHunt::get_data $lower_dst_nick $chan "best_time"] == -1 } {
		set best_time [::DuckHunt::get_data $lower_src_nick $chan "best_time"]
	} else {
		set best_time [expr {min([::DuckHunt::get_data $lower_src_nick $chan "best_time"],[::DuckHunt::get_data $lower_dst_nick $chan "best_time"])}]
	}
	set nick [::DuckHunt::get_data $lower_dst_nick $chan "nick"]
	set items [lsort -unique -index 1 [lsort -dictionary -index 0 [concat [::DuckHunt::get_data $lower_src_nick $chan "items"] [::DuckHunt::get_data $lower_dst_nick $chan "items"]]]]
	set last_activity [expr {max([::DuckHunt::get_data $lower_src_nick $chan "last_activity"],[::DuckHunt::get_data $lower_dst_nick $chan "last_activity"])}]
	::tcl::dict::set ::DuckHunt::player_data $chan $lower_dst_nick [::tcl::dict::create "gun" $gun "jammed" $jammed "current_ammo_clip" $current_ammo_clip "remaining_ammo_clips" $remaining_ammo_clips "xp" $xp "ducks_shot" $ducks_shot "missed_shots" $missed_shots "empty_shots" $empty_shots "humans_shot" $humans_shot "wild_shots" $wild_shots "bullets_received" $bullets_received "deflected_bullets" $deflected_bullets "deaths" $deaths "confiscated_weapons" $confiscated_weapons "jammed_weapons" $jammed_weapons "best_time" $best_time "cumul_reflex_time" $cumul_reflex_time "nick" $nick "items" $items "golden_ducks_shot" $golden_ducks_shot "last_activity" $last_activity]
	::tcl::dict::unset ::DuckHunt::player_data $chan $lower_src_nick
	if { $::DuckHunt::hunting_logs } {
		lassign $args src_stats dst_stats is_manual
		if { $is_manual } {
			::DuckHunt::add_to_log $chan [unixtime] $src_nick - $dst_nick - "merge_stats_5" 0 [list $src_stats $dst_stats [list $gun $jammed $current_ammo_clip $remaining_ammo_clips $xp $ducks_shot $missed_shots $empty_shots $humans_shot $wild_shots $bullets_received $deflected_bullets $deaths $confiscated_weapons $jammed_weapons $best_time $cumul_reflex_time $items $golden_ducks_shot $last_activity]]
		} else {
			::DuckHunt::add_to_log $chan [unixtime] $src_nick - $dst_nick - "merge_stats_4" 0 [list $src_stats $dst_stats [list $gun $jammed $current_ammo_clip $remaining_ammo_clips $xp $ducks_shot $missed_shots $empty_shots $humans_shot $wild_shots $bullets_received $deflected_bullets $deaths $confiscated_weapons $jammed_weapons $best_time $cumul_reflex_time $items $golden_ducks_shot $last_activity]]
		}
	}
}

 ###############################################################################
### Display of a text, filtering of styles if necessary.
### * queue can be help, quick, now, serv, dcc, log or loglev
### * method can be PRIVMSG or NOTICE and will be ignored if queue is dcc or
###           loglev
### * target can be a nick, a chan or an idx, and will be ignored if queue is
###           loglev
 ###############################################################################
proc ::DuckHunt::display_output {queue method target text} {
	if {
		($::DuckHunt::monochrome)
		|| (!([::tcl::string::first "#" $target])
		&& ([validchan $target])
		&& ([::tcl::string::match *c* [lindex [split [getchanmode $target]] 0]]))
		|| (($queue eq "dcc")
		&& (![matchattr [idx2hand $target] h]))
	} then {
		# Note: the encoding round-trip works around an Eggdrop bug that
		# corrupts the charset under certain conditions when using
		# regsub on a character string.
		regsub -all "\017" [stripcodes abcgru [encoding convertto utf-8 [encoding convertfrom utf-8 $text]]] "" text
	}
	switch -- $queue {
		help - quick - now - serv {
			foreach line [::DuckHunt::split_line $text $::DuckHunt::max_line_length] {
				put$queue "$method $target :$line"
			}
		}
		dcc {
			foreach line [::DuckHunt::split_line $text $::DuckHunt::max_line_length] {
				putdcc $target $line
			}
		}
		loglev {
			foreach line [::DuckHunt::split_line $text $::DuckHunt::max_line_length] {
				putloglev o * $line
			}
		}
		log {
			foreach line [::DuckHunt::split_line $text $::DuckHunt::max_line_length] {
				putlog $line
			}
		}
	}
}

 ###############################################################################
### Splitting of a line that is too long into several lines, trying to cut
### on spaces as much as possible. If the nearest space is more than
### 50% from the end of the line, we allow ourselves to cut in the middle of a word.
### \n characters cause a forced line break, and styles (colors, bold,
### ...) are preserved from one line to the next.
### $limit must be >= 9
### Thanks to ealexp for the style-preservation function.
 ###############################################################################
proc ::DuckHunt::split_line {data limit} {
	incr limit -1
	if { [::tcl::string::length $data] <= $limit } {
		return [expr {$data eq "" ? [list ""] : [split $data "\n"]}]
	} else {
		# Note: if the nearest space is located more than 50% from the end of the
		# fragment, we don't hesitate to cut in the middle of a word.
		set middle_pos [expr {round($limit / 2.0)}]
		set output ""
		while {1} {
			if {
				([set cut_index [::tcl::string::first "\n" $data]] != -1)
				&& ($cut_index <= $limit)
			} then {
				# We do nothing more, we just defined $cut_index.
			} elseif {
				([set cut_index [::tcl::string::last " " $data [expr {$limit + 1}]]] == -1)
				|| ($cut_index < $middle_pos)
			} then {
				set new_cut_index -1
				# We check that we are not going to cut inside a color definition.
				for { set i 0 } { $i < 6 } { incr i } {
					if {
						([::tcl::string::index $data [set test_cut_index [expr {$limit - $i}]]] eq "\003")
						&& ([regexp {^\003([0-9]{1,2}(,[0-9]{1,2})?)} [::tcl::string::range $data $test_cut_index end]])
					} then {
						set new_cut_index [expr {$test_cut_index - 1}]
					}
				}
				set cut_index [expr {($new_cut_index == -1) ? ($limit) : ($new_cut_index)}]
			}
			set new_part [::tcl::string::range $data 0 $cut_index]
			set data [::tcl::string::range $data $cut_index+1 end]
			if { [::tcl::string::trim [::tcl::string::map [list \002 {} \037 {} \026 {} \017 {}] [regsub -all {\003([0-9]{0,2}(,[0-9]{0,2})?)?} $new_part {}]]] ne "" } {
				lappend output [::tcl::string::trimright $new_part]
			} 
			# If, once we remove the spaces and formatting codes, there is
			# nothing left, no point in continuing.
			if { [::tcl::string::trim [::tcl::string::map [list \002 {} \037 {} \026 {} \017 {}] [regsub -all {\003([0-9]{0,2}(,[0-9]{0,2})?)?} $data {}]]] eq "" } {
				break
			}
			set taglist [regexp -all -inline {\002|\003(?:[0-9]{0,2}(?:,[0-9]{0,2})?)?|\037|\026|\017} $new_part]
			# State of the tags "at rest"; the -1 values mean the color is the
			# default one.
			set bold 0 ; set underline 0 ; set italic 0 ; set foreground_color "-1" ; set background_color "-1" 
			foreach tag $taglist {
				if {$tag eq ""} {
					continue
				}
				switch -- $tag {
					"\002" {
						if { !$bold } {
							set bold 1
						} else {
							set bold 0
						}
					}
					"\037" {
						if { !$underline } {
							set underline 1
						} else {
							set underline 0
						}
					}
					"\026" {
						if { !$italic } {
							set italic 1
						} else {
							set italic 0
						}
					}
					"\017" {
						set bold 0
						set underline 0
						set italic 0
						set foreground_color -1
						set background_color -1
					}
					default {
						lassign [split [regsub {\003([0-9]{0,2}(,[0-9]{0,2})?)?} $tag {\1}] ","] foreground_color background_color
						if {$foreground_color eq ""} {
							set foreground_color -1 ; set background_color -1
						} elseif {
							($foreground_color < 10)
							&& ([::tcl::string::index $foreground_color 0] ne "0")
						} then {
							set foreground_color 0$foreground_color
						}
						if {$background_color eq ""} {
							set background_color -1
						} elseif {
							($background_color < 10)
							&& ([::tcl::string::index $background_color 0] ne "0")
						} then {
							set background_color 0$background_color
						}
					}
				}
			}
			set line_start ""
			if { $bold } {
				append line_start \002
			}
			if { $underline } {
				append line_start \037
			}
			if { $italic } {
				append line_start \026
			}
			if {
				($foreground_color != -1)
				&& ($background_color == -1)
			} then {
				append line_start \003$foreground_color
			}
			if {
				($foreground_color != -1)
				&& ($background_color != -1)
			} then {
				append line_start \003$foreground_color,$background_color
			}
			set data ${line_start}$data
		}
		return $output
	}
}

 ###############################################################################
### Flood control.
### - focus can be "chan" or "nick" and will differentiate a collective
###			flood control where commands are blocked for everyone, from an
###			individual control where commands are blocked for a single person.
### - command can be "*" or the name of a command and will differentiate a
###			per-command control from one covering all of the script's commands.
### - limit is expressed in the form "xx:yy", where xx = maximum number of
###			requests and yy = duration of an instance.
 ###############################################################################
proc ::DuckHunt::antiflood {nick chan focus command limit} {
	lassign [split $limit ":"] max_instances instance_length
	if { $focus eq "chan" } {
		set hash [md5 "$chan,$command"]
	} else {
		set hash [md5 "$nick,$chan,$command"]
	}
	# The antiflood is in a neutral state, we initialize it.
	if { ![::tcl::info::exists ::DuckHunt::instance($hash)] } {
		set ::DuckHunt::instance($hash) 0
		set ::DuckHunt::antiflood_msg($hash) 0
	}
	if { $::DuckHunt::instance($hash) >= $max_instances } {
		if { $::DuckHunt::preferred_display_mode == 1 } {
			set output_method "PRIVMSG"
			set output_target $chan
		} else {
			set output_method "NOTICE"
			set output_target $nick
		}
		if { !$::DuckHunt::antiflood_msg($hash) } {
			set ::DuckHunt::antiflood_msg($hash) 2
			if { $command eq "*" } {
				if { $focus eq "chan" } {
					# Message: "\00304:::\003 \00314Flood control enabled for all commands of the %s script: no more than %s %s every %s %s.\003"
					# Texts: "request" "requests" "second" "seconds"
					::DuckHunt::display_output help PRIVMSG $chan [::msgcat::mc m103 $::DuckHunt::scriptname $max_instances [::DuckHunt::plural $max_instances [::msgcat::mc m104] [::msgcat::mc m105]] $instance_length [::DuckHunt::plural $instance_length [::msgcat::mc m106] [::msgcat::mc m107]]]
				} else {
					# Message: "\00304:::\003 \00314Flood control enabled for %s on all commands of the %s script: no more than %s %s every %s %s.\003"
					# Texts: "request" "requests" "second" "seconds"
					::DuckHunt::display_output help PRIVMSG $chan [::msgcat::mc m421 $nick $::DuckHunt::scriptname $max_instances [::DuckHunt::plural $max_instances [::msgcat::mc m104] [::msgcat::mc m105]] $instance_length [::DuckHunt::plural $instance_length [::msgcat::mc m106] [::msgcat::mc m107]]]
				}
			} else {
				if { $focus eq "chan" } {
					# Message: "\00304:::\003 \00314Flood control enabled for the \"%s\" command: no more than %s %s every %s %s.\003"
					# Texts: "request" "requests" "second" "seconds"
					::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m108 $command $max_instances [::DuckHunt::plural $max_instances [::msgcat::mc m104] [::msgcat::mc m105]] $instance_length [::DuckHunt::plural $instance_length [::msgcat::mc m106] [::msgcat::mc m107]]]
				} else {
					# Message: "\00304:::\003 \00314Flood control enabled for %s on the \"%s\" command: no more than %s %s every %s %s.\003"
					# Texts: "request" "requests" "second" "seconds"
					::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m273 $nick $command $max_instances [::DuckHunt::plural $max_instances [::msgcat::mc m104] [::msgcat::mc m105]] $instance_length [::DuckHunt::plural $instance_length [::msgcat::mc m106] [::msgcat::mc m107]]]
				}
			}
			if { [set msgresettimer [::DuckHunt::utimerexists "::DuckHunt::antiflood_msg_reset $hash"]] ne ""} {
				killutimer $msgresettimer
			}
			utimer $::DuckHunt::antiflood_msg_interval [list ::DuckHunt::antiflood_msg_reset $hash]
		} elseif { $::DuckHunt::antiflood_msg($hash) == 1 } {
			set ::DuckHunt::antiflood_msg($hash) 2
			if { $command eq "*" } {
				# Message: "\00304:::\003 \00314Flood control is still active, please wait.\003"
				::DuckHunt::display_output help PRIVMSG $chan [::msgcat::mc m109]
			} else {
				# Message: "\00304:::\003 \00314Flood control is still active, please wait.\003"
				::DuckHunt::display_output help $output_method $output_target [::msgcat::mc m109]
			}
			if { [set msgresettimer [::DuckHunt::utimerexists "::DuckHunt::antiflood_msg_reset $hash"]] ne ""} {
				killutimer $msgresettimer
			}
			utimer $::DuckHunt::antiflood_msg_interval [list ::DuckHunt::antiflood_msg_reset $hash]
		}
		return "1"
	} else {
		incr ::DuckHunt::instance($hash) 1
		utimer $instance_length [list ::DuckHunt::antiflood_close_instance $hash]
		return "0"
	}
}
proc ::DuckHunt::antiflood_close_instance {hash} {
	incr ::DuckHunt::instance($hash) -1
	# if the number of instances falls back to 0, we clear the instance and
	# antiflood_msg variables so as not to clutter memory unnecessarily
	if { $::DuckHunt::instance($hash) == 0 } {
		unset ::DuckHunt::instance($hash)
		unset ::DuckHunt::antiflood_msg($hash)
		# LEAK FIX: the pending antiflood_msg_reset utimer for this hash was
		# left running here (only the "else" branch below killed it). When it
		# fired after this cleanup it recreated antiflood_msg($hash) as an
		# orphan: instance($hash) no longer exists, so nothing can ever clear
		# it again unless that exact nick+chan+command floods a second time.
		# For a nick that never comes back, the entry lived for the rest of the
		# bot's uptime, and the array grew without bound.
		if { [set msgresettimer [::DuckHunt::utimerexists "::DuckHunt::antiflood_msg_reset $hash"]] ne ""} {
			killutimer $msgresettimer
		}
	# the number of instances has fallen back below the critical threshold, we
	# reset antiflood_msg
	} else {
		set ::DuckHunt::antiflood_msg($hash) 0
		if { [set msgresettimer [::DuckHunt::utimerexists "::DuckHunt::antiflood_msg_reset $hash"]] ne ""} {
			killutimer $msgresettimer
		}
	}
	return
}
proc ::DuckHunt::antiflood_msg_reset {hash} {
	# Belt and braces alongside the kill in antiflood_close_instance: only
	# reset a counter that is still live. Resurrecting an entry that cleanup
	# has already removed is what created the orphan described there, and a
	# timer can always fire in the window before its killutimer lands.
	if { [::tcl::info::exists ::DuckHunt::antiflood_msg($hash)] } {
		set ::DuckHunt::antiflood_msg($hash) 1
	}
	return
}

 ###############################################################################
### Formatting of a decimal number.
### The precision determines the number of decimal places to keep.
### Trailing 0s will be removed.
 ###############################################################################
proc ::DuckHunt::format_floating_point_value {value precision} {
	return [::tcl::string::trimright [::tcl::string::trimright [format "%.${precision}f" $value] 0] "."]
}

 ###############################################################################
### Test of the existence of a utimer, returning its ID
 ###############################################################################
proc ::DuckHunt::utimerexists {command} {
	foreach utimer_ [utimers] {
		if { ![::tcl::string::compare $command [lindex $utimer_ 1]] } {
			return [lindex $utimer_ 2]
		}
	}
}

 ###############################################################################
### Converts a time in milliseconds into a readable time with dynamic
### resolution.
 ###############################################################################
proc ::DuckHunt::adapt_time_resolution {duration short} {
	set milliseconds [::tcl::string::range $duration end-2 end]
	set duration [::tcl::string::range $duration 0 end-3]
	if { $duration eq "" } {
		set duration 0
	}
	set days [expr {abs($duration / 86400)}]
	set hours [expr {abs(($duration % 86400) / 3600)}]
	set minutes [expr {abs(($duration % 3600) / 60)}]
	set seconds [expr {$duration % 60}]
	set valid_units 0
	set counter 1
	set output {}
	foreach unit [list $days $hours $minutes $seconds] {
		if {
			($unit > 0)
			|| ($counter == 4)
		} then {
			switch -- $counter {
				1 {
					if { !$short } {
						# Texts: "day" "days"
						lappend output "$unit [::DuckHunt::plural $unit [::msgcat::mc m110] [::msgcat::mc m111]]"
					} else {
						# Text: "d"
						lappend output "${unit}[::msgcat::mc m112]"
					}
				}
				2 {
					if { !$short } {
						# Texts: "hour" "hours"
						lappend output "$unit [::DuckHunt::plural $unit [::msgcat::mc m113] [::msgcat::mc m114]]"
					} else {
						# Text: "h"
						lappend output "${unit}[::msgcat::mc m115]"
					}
				}
				3 {
					if { !$short } {
						# Texts: "minute" "minutes"
						lappend output "$unit [::DuckHunt::plural $unit [::msgcat::mc m116] [::msgcat::mc m117]]"
					} else {
						# Text: "min"
						lappend output "${unit}[::msgcat::mc m118]"
					}
				}
				4 {
					if { [set milliseconds [::tcl::string::trimright $milliseconds 0]] eq "" } {
						set show_ms 0
					} else {
						set show_ms 1
					}
					if { $show_ms } {
						if { !$short } {
							# Texts: "second" "seconds"
							lappend output "${unit}.$milliseconds [::DuckHunt::plural "${unit}$milliseconds" [::msgcat::mc m106] [::msgcat::mc m107]]"
						} else {
							# Text: "s"
							lappend output "${unit}.${milliseconds}[::msgcat::mc m119]"
						}
					} else {
							if { !$short } {
								# Texts: "second" "seconds"
							lappend output "$unit [::DuckHunt::plural $unit [::msgcat::mc m106] [::msgcat::mc m107]]"
						} else {
							# Text: "s"
							lappend output "$unit[::msgcat::mc m119]"
						}
					}
				}
			}
			incr valid_units
		}
		incr counter
	}
	if { !$short } {
		if { $valid_units > 1 } {
			# Text "and"
			set output [linsert $output end-1 [::msgcat::mc m120]]
		}
		return [join $output]
	} else {
		return [join $output ""]
	}
}

 ###############################################################################
### Fixing the character case of a channel name.
 ###############################################################################
proc ::DuckHunt::fix_chan_case {chan} {
	if { [validchan $chan] } {
		return [lindex [set chanlist [channels]] [lsearch -nocase -exact $chanlist $chan]]
	} else {
		return $chan
	}
}

 ###############################################################################
### Returns a value in red if it is <= 0
 ###############################################################################
proc ::DuckHunt::colorize_value {value} {
	if { $value <= 0 } {
		return "\00304$value\003"
	} else {
		return $value
	}
}

 ###############################################################################
### Applies singular or plural agreement.
 ###############################################################################
proc ::DuckHunt::plural {value singular plural} {
	if {
		($value >= 2)
		|| ($value <= -2)
	} then {
		return $plural
	} else {
		return $singular
	}
}

 ###############################################################################
### Daily backup of the database.
 ###############################################################################
proc ::DuckHunt::backup_db {min hour day month year} {
	# Message: "\00314\[%s\]\003 Backing up the database..."
	::DuckHunt::display_output loglev - - [::msgcat::mc m121 $::DuckHunt::scriptname]
	# Never back up a file that currently fails to parse over the last good
	# backup.
	if { [file exists $::DuckHunt::db_file] && !$::DuckHunt::db_unreadable } {
		if { [catch {file copy -force -- $::DuckHunt::db_file "${::DuckHunt::db_file}.bak"} err] } {
			putloglev o * "\00304\[Duck Hunt - error\]\003 database backup failed: $err"
		}
	}
}

 ###############################################################################
### !duckhunthelp : in-channel command help.
 ###############################################################################
proc ::DuckHunt::cmd_help {nick chan {topic ""}} {
	switch -- [::tcl::string::tolower [::tcl::string::trim $topic]] {
		shoot -
		bang {
			::DuckHunt::player_out $nick $chan "\002Shooting:\002 $::DuckHunt::shooting_cmd fires at a duck currently in flight. $::DuckHunt::reload_cmd reloads your weapon when it's out of ammo or jammed."
		}
		reload {
			::DuckHunt::player_out $nick $chan "\002Reload:\002 $::DuckHunt::reload_cmd reloads a clip into your weapon (needed after an empty clip or a jam)."
		}
		stats -
		stat {
			::DuckHunt::player_out $nick $chan "\002Stats:\002 $::DuckHunt::stat_cmd \[nick\] shows a player's level, xp, ammo and hunting record (yours if no nick given)."
		}
		shop {
			if { $::DuckHunt::shop_enabled } {
				::DuckHunt::player_out $nick $chan "\002Shop:\002 $::DuckHunt::shop_cmd opens the item shop, where xp buys upgrades and gear."
			} else {
				::DuckHunt::player_out $nick $chan "\002Shop:\002 the shop is disabled on this bot."
			}
		}
		unarm -
		rearm {
			::DuckHunt::player_out $nick $chan "\002Weapon:\002 $::DuckHunt::unarm_cmd puts your weapon away, $::DuckHunt::rearm_cmd takes it back out."
		}
		lastduck {
			::DuckHunt::player_out $nick $chan "\002Last duck:\002 $::DuckHunt::lastduck_pub_cmd shows how long ago the last duck was seen on this channel (also by /msg as $::DuckHunt::lastduck_msg_cmd)."
		}
		admin {
			::DuckHunt::player_out $nick $chan "\002Admin (by /msg to me):\002 $::DuckHunt::findplayer_cmd, $::DuckHunt::fusion_cmd, $::DuckHunt::rename_cmd, $::DuckHunt::delete_cmd, $::DuckHunt::launch_cmd, $::DuckHunt::export_cmd, $::DuckHunt::chans_cmd."
			if { $::DuckHunt::method == 2 } {
				::DuckHunt::player_out $nick $chan "Also: $::DuckHunt::planning_cmd and $::DuckHunt::replanning_cmd (flight scheduling, /msg only)."
			}
		}
		output {
			::DuckHunt::player_out $nick $chan "\002Output:\002 player replies (help, stats, shop) are currently sent as $::DuckHunt::output_mode (notice, msg, channel or chnotice). Ops can change it with $::DuckHunt::help_cmd output <mode>."
		}
		default {
			set shop_note ""
			if { $::DuckHunt::shop_enabled } { set shop_note " | $::DuckHunt::shop_cmd" }
			::DuckHunt::player_out $nick $chan "\002Duck Hunt:\002 $::DuckHunt::shooting_cmd | $::DuckHunt::reload_cmd | $::DuckHunt::stat_cmd \[nick\]${shop_note} | $::DuckHunt::unarm_cmd | $::DuckHunt::rearm_cmd | $::DuckHunt::lastduck_pub_cmd"
			::DuckHunt::player_out $nick $chan "Shoot a duck when it lands on the channel with $::DuckHunt::shooting_cmd. $::DuckHunt::help_cmd <topic> for details: shoot, reload, stats, shop, unarm, lastduck, admin, output."
		}
	}
}

### Method and target for a reply meant for ONE player, per output_mode.
proc ::DuckHunt::player_route {nick chan} {
	switch -- $::DuckHunt::output_mode {
		msg      { return [list PRIVMSG $nick] }
		channel  { return [list PRIVMSG $chan] }
		chnotice { return [list NOTICE $chan] }
		default  { return [list NOTICE $nick] }
	}
}

proc ::DuckHunt::player_out {nick chan text} {
	lassign [::DuckHunt::player_route $nick $chan] method target
	::DuckHunt::display_output help $method $target $text
}

### !duckhunthelp output [mode] : show or change where help is sent.
proc ::DuckHunt::set_help_output {nick hand chan arg} {
	set mode [::tcl::string::tolower [::tcl::string::trim $arg]]
	if { $mode eq "" } {
		::DuckHunt::player_out $nick $chan "Output mode is \002$::DuckHunt::output_mode\002. Options: notice, msg, channel, chnotice."
		return
	}
	if { ![matchattr $hand m|m $chan] && ![matchattr $hand n|n $chan] && ![matchattr $hand o|o $chan] } {
		::DuckHunt::player_out $nick $chan "Only bot/channel owners, masters or ops can change the output mode."
		return
	}
	if { $mode ni {notice msg channel chnotice} } {
		::DuckHunt::player_out $nick $chan "Unknown mode. Options: notice, msg, channel, chnotice."
		return
	}
	set ::DuckHunt::output_mode $mode
	::DuckHunt::player_out $nick $chan "Output mode is now \002$mode\002 (until the next rehash; edit output_mode in the script or cfg to make it permanent)."
}

proc ::DuckHunt::pub_help {nick host hand chan arg} {
	# Same flood control as the other public commands; help had none, so it
	# could be repeated without limit, each time queueing two lines.
	if {
		($::DuckHunt::antiflood == 1)
		&& (([::DuckHunt::antiflood $nick $chan "nick" $::DuckHunt::help_cmd $::DuckHunt::flood_help])
		|| ([::DuckHunt::antiflood $nick $chan "chan" "*" $::DuckHunt::flood_global]))
	} then {
		return
	}
	set arg [::tcl::string::trim $arg]
	set lc [::tcl::string::tolower $arg]
	if { ($lc eq "output") || ([::tcl::string::match "output *" $lc]) } {
		::DuckHunt::set_help_output $nick $hand $chan [::tcl::string::range $lc 6 end]
		return
	}
	::DuckHunt::cmd_help $nick $chan $arg
}

### $::DuckHunt::chans_cmd (by /msg): list, or bulk enable/disable, the
### game's per-channel "DuckHunt" flag. Purely a convenience wrapper around
### "channel set <chan> +/-DuckHunt" -- the same call .chanset itself makes
### -- so it uses no state of its own and the existing chanset_call trace
### (method 2) still schedules/tears down flights exactly as if a human had
### typed .chanset. The bind below gates the whole command like every other
### admin msg command in this file (findplayer/fusion/launch/export); within
### that, "list"/no argument just reports status, and enable/disable on a
### single #channel are ALSO checked against that specific channel's local
### flags (so a channel op can toggle their own channel without needing
### global standing), while "*" (every channel at once) requires a global
### match, same distinction the bind-level flag alone can't express.
proc ::DuckHunt::chans_admin {nick host hand text} {
	# regexp, not [lindex] on the raw text: an unbalanced brace or quote in
	# the /msg used to throw a list-parsing error out of the bind.
	set words [regexp -all -inline {\S+} $text]
	set sub [::tcl::string::tolower [lindex $words 0]]
	set rest [join [lrange $words 1 end]]

	if { $sub eq "" || $sub eq "list" } {
		set on {}
		set off {}
		foreach c [channels] {
			if { [channel get $c DuckHunt] } { lappend on $c } else { lappend off $c }
		}
		set on_str  [expr { [llength $on]  ? [join $on { }]  : "(none)" }]
		set off_str [expr { [llength $off] ? [join $off { }] : "(none)" }]
		::DuckHunt::display_output help NOTICE $nick "Duck Hunt on: $on_str | off: $off_str"
		return
	}

	if { $sub ne "enable" && $sub ne "disable" } {
		::DuckHunt::display_output help NOTICE $nick "Usage: $::DuckHunt::chans_cmd \[list | enable <#channel|*> | disable <#channel|*>\]"
		return
	}

	set target $rest
	if { $target eq "" } {
		::DuckHunt::display_output help NOTICE $nick "Usage: $::DuckHunt::chans_cmd $sub <#channel|*>"
		return
	}
	set flagop [expr { $sub eq "enable" ? "+DuckHunt" : "-DuckHunt" }]

	if { $target eq "*" } {
		# GLOBAL master/owner only. This used to re-check chans_auth
		# ("mno|mnol") without a channel, which Eggdrop matches against the
		# user's flags on ANY channel -- so an op or halfop of one channel
		# could switch the game on or off everywhere.
		if { ![matchattr $hand mn] } {
			::DuckHunt::display_output help NOTICE $nick "Only bot masters/owners can $sub Duck Hunt on every channel at once."
			return
		}
		set n 0
		foreach c [channels] {
			catch { channel set $c $flagop }
			incr n
		}
		::DuckHunt::display_output help NOTICE $nick "Duck Hunt ${sub}d on $n channel(s)."
		return
	}

	if { ![validchan $target] } {
		::DuckHunt::display_output help NOTICE $nick "Not a known channel: $target"
		return
	}
	if { ![matchattr $hand $::DuckHunt::chans_auth $target] } {
		::DuckHunt::display_output help NOTICE $nick "You're not authorized to $sub Duck Hunt on $target."
		return
	}
	catch { channel set $target $flagop }
	::DuckHunt::display_output help NOTICE $nick "Duck Hunt ${sub}d on $target."
}

 ###############################################################################
### Post-initialization.
 ###############################################################################
# Re-reading of the nick-change tracking database.
if {
	([file exists $::DuckHunt::pending_transfers_file])
	&& ([file mtime $::DuckHunt::pending_transfers_file] + $::DuckHunt::pending_transfers_file_max_age > [unixtime])
} then {
	# Caught: a malformed file (odd element count, stray brace) used to abort
	# the rest of this file's loading, leaving the script with no binds at all.
	if { [catch {
		set fd [::datadir::reader $::DuckHunt::pending_transfers_file]
		set content [gets $fd]
		close $fd
		array set ::DuckHunt::pending_transfers $content
	} err] } {
		catch { close $fd }
		putloglev o * "\00304\[Duck Hunt - error\]\003 ignoring unreadable $::DuckHunt::pending_transfers_file: $err"
	}
	unset -nocomplain fd content err
}
if { $::DuckHunt::method == 2 } {
	set ::DuckHunt::binds_tables {}
	# Initialized alongside binds_tables: every other reader of this dict
	# ([dict exists] in show_planning, [dict get] in plan_out_flights and
	# replan_flights) assumed the variable itself already existed, which was
	# only true once a planning pass had actually run.
	set ::DuckHunt::planned_soarings {}
	utimer $::DuckHunt::post_init_delay ::DuckHunt::post_init
} elseif { $::DuckHunt::shop_enabled } {
	bind time - "* * * * *" ::DuckHunt::check_for_expired_pieces_of_bread
}
proc ::DuckHunt::post_init {} {
	::DuckHunt::plan_out_flights
	if { $::DuckHunt::shop_enabled } {
		bind time - "* * * * *" ::DuckHunt::check_for_expired_pieces_of_bread
	}
	set ::DuckHunt::post_init_done 1	
}

 ###############################################################################
### Binds
 ###############################################################################
bind evnt - prerehash ::DuckHunt::uninstall
foreach ::DuckHunt::shutdown_event {prerestart die sigterm sigquit sighup} {
	bind evnt - $::DuckHunt::shutdown_event ::DuckHunt::save_flights_on_shutdown
}
unset ::DuckHunt::shutdown_event
bind time - "* * * * *" ::DuckHunt::db_watchdog
if { $::DuckHunt::method == 1 } {
	bind time - "* * * * *" ::DuckHunt::check_bushes_for_duck
} else {
	bind time - "00 00 * * *" ::DuckHunt::plan_out_flights
	bind msg $::DuckHunt::planning_auth $::DuckHunt::planning_cmd ::DuckHunt::show_planning
	bind msg $::DuckHunt::replanning_auth $::DuckHunt::replanning_cmd ::DuckHunt::replan_flights
}
if {
	($::DuckHunt::gun_hand_back_mode == 1)
	&& (($::DuckHunt::gun_confiscation_when_shooting_someone)
	|| ($::DuckHunt::gun_confiscation_on_wild_fire))
} then {
	bind time - "[lindex [split $::DuckHunt::auto_gun_hand_back_time ":"] 1] [lindex [split $::DuckHunt::auto_gun_hand_back_time ":"] 0] * * *" ::DuckHunt::hand_back_weapons
}
bind time - "[lindex [split $::DuckHunt::auto_refill_ammo_time ":"] 1] [lindex [split $::DuckHunt::auto_refill_ammo_time ":"] 0] * * *" ::DuckHunt::refill_ammo
bind time - "[lindex [split $::DuckHunt::backup_time ":"] 1] [lindex [split $::DuckHunt::backup_time ":"] 0] * * *" ::DuckHunt::backup_db
# Hourly is plenty for pruning abandoned pending_transfers entries -- see
# prune_pending_transfers above for why this is needed at all. Like every
# other bind in this section, this doesn't need its own unbind/catch: the
# uninstall proc (called both at the top of this file on a re-source and via
# the prerehash bind just above) already sweeps out every bind pointing into
# this namespace before any of these run again.
bind time - "00 * * * *" ::DuckHunt::prune_pending_transfers
bind pub $::DuckHunt::shooting_auth $::DuckHunt::shooting_cmd ::DuckHunt::shoot
bind pub $::DuckHunt::reload_auth $::DuckHunt::reload_cmd ::DuckHunt::reload_gun
bind pub $::DuckHunt::lastduck_pub_auth $::DuckHunt::lastduck_pub_cmd ::DuckHunt::pub_show_last_duck
bind msg $::DuckHunt::lastduck_msg_auth $::DuckHunt::lastduck_msg_cmd ::DuckHunt::msg_show_last_duck
bind pub $::DuckHunt::stat_auth $::DuckHunt::stat_cmd ::DuckHunt::display_stats
if { $::DuckHunt::shop_enabled } {
	bind pub $::DuckHunt::shop_auth $::DuckHunt::shop_cmd ::DuckHunt::shop
}
bind pub $::DuckHunt::unarm_auth $::DuckHunt::unarm_cmd ::DuckHunt::unarm
bind pub $::DuckHunt::rearm_auth $::DuckHunt::rearm_cmd ::DuckHunt::rearm
bind pub $::DuckHunt::help_auth $::DuckHunt::help_cmd ::DuckHunt::pub_help
bind msg $::DuckHunt::findplayer_auth $::DuckHunt::findplayer_cmd ::DuckHunt::findplayer
bind msg $::DuckHunt::fusion_auth $::DuckHunt::fusion_cmd ::DuckHunt::fusion
bind msg $::DuckHunt::rename_auth $::DuckHunt::rename_cmd ::DuckHunt::rename_player
bind msg $::DuckHunt::delete_auth $::DuckHunt::delete_cmd ::DuckHunt::delete_player
bind msg $::DuckHunt::launch_auth $::DuckHunt::launch_cmd ::DuckHunt::launch
bind msg $::DuckHunt::export_auth $::DuckHunt::export_cmd ::DuckHunt::export_players_table
bind msg $::DuckHunt::chans_auth $::DuckHunt::chans_cmd ::DuckHunt::chans_admin
bind nick -|- * ::DuckHunt::nickchange_tracking
bind part -|- * ::DuckHunt::update_nickchange_tracking
bind sign -|- * ::DuckHunt::update_nickchange_tracking


# Brings back ducks in flight and pending launches from before the reload:
# the in-memory copy uninstall left after a .rehash, or else the file
# save_flights_on_shutdown wrote before a .restart/.die/kill -- if it's
# recent enough to still make sense. The file is removed either way, so it
# can never be replayed a second time.
if { [::tcl::info::exists ::DuckHunt_rehash_carry] } {
	if { [catch {::DuckHunt::restore_flights $::DuckHunt_rehash_carry} err] } {
		putlog "\00304\[Duck Hunt - error\]\003 couldn't restore ducks in flight after the reload: $err"
	}
	unset ::DuckHunt_rehash_carry
} elseif { [file exists [::DuckHunt::flights_file]] } {
	if { [catch {
		set fd [::datadir::reader [::DuckHunt::flights_file]]
		set saved [read $fd]
		close $fd
		lassign $saved saved_at snapshot
		if { [::tcl::string::is wideinteger -strict $saved_at] && ([unixtime] - $saved_at) <= $::DuckHunt::flights_file_max_age } {
			::DuckHunt::restore_flights $snapshot
		}
	} err] } {
		catch { close $fd }
		putlog "\00304\[Duck Hunt - error\]\003 ignoring unreadable [::DuckHunt::flights_file]: $err"
	}
	catch { file delete -- [::DuckHunt::flights_file] }
	unset -nocomplain fd saved saved_at snapshot err
}

#	Message: "%s v%s ((c)2015-2016 Menz Agitat) has been loaded."
namespace eval ::DuckHunt {
	putlog [::msgcat::mc m1 $::DuckHunt::scriptname $::DuckHunt::version]
}
