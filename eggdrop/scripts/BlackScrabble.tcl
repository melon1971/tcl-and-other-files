####################################################################
#
#	Black Scrabble 1.2.1 TCL - en version
#
#A game in which you are given letters and you have to make words with them
#
#Commands :
#
#!scrabble <on> / <off> [*] - enable / disable Scrabble for this channel, or every channel (*)
#!scrabble active [#channel|*] - check whether Scrabble is on (no flags required)
#!scrabble - start game
#!scrabble stop - stop jocul
#!scrabble reset - reset top
#!top <general> / <round> - vizualizezi topurile.
#!won <user> - view user statistics.
#!game - show the current letters from which you will form words.
#!scrabblehelp [play|top|admin] - built-in help.
#
#INSTALL :
#
#Put Scrabble.db and the BlackScrabble.tcl file in scripts
#Add in config 	source scripts/BlackScrabble.tcl
#
#								have Fun
#
#					BLackShaDoW ProductionS
#	Translate by Nik		   WwW.TclScripts.Net
####################################################################

#Set here which flags can enable / disable / reset Scrabble

# saved data lives in <eggdrop>/data, see datadir.tcl
source [file join [file dirname [file normalize [info script]]] datadir.tcl]
set scrabble(flags) "mn|mM"

#Here you set after how many rounds in which there is no activity 
#to stop the automatic game?

set scrabble(end_rounds) "5"

#After how many correct answers the eggdrop to show again the letters ?
set scrabble(correct_answers_show) "3"

#Random round for double points 
#(will choose a random round from the maximum set below)

set scrabble(double_points_round) "5"

###
#Select mask to use for users
#1 - *!*@$host
#2 - *!$ident@$host
#3 - $user!$ident@$host
#4 - $user!*@*
#5 - *!$ident@*
set scrabble(userhost) "1"

#Trigger for the built-in help command (!scrabblehelp [topic])
set scrabble(helptrigger) "!scrabblehelp"

# How the bot's multi-line help text is delivered -- "!scrabblehelp [topic]",
# the one command here that dumps several lines into the channel at once (up
# to 4 for one topic). Everything else this script says on request (!top,
# !won, !game) is already a single line, and the round announcements are the
# shared game state itself, so they always stay on the channel regardless of
# this setting.
#   chan    - PRIVMSG to the channel (default, original behavior)
#   notice  - NOTICE to the requesting nick, off-channel
#   msg     - PRIVMSG to the requesting nick, off-channel
set scrabble(outmode) "notice"

# Validate the numeric config above at load time (same defensive pattern the
# other game scripts in this set use). double_points_round in particular
# feeds straight into [rand $scrabble(double_points_round)] every time a
# round starts -- a blank, non-numeric, or zero/negative value there isn't
# just a bad setting, it throws inside afiseaza:scrabble (some Eggdrop Tcl
# builds raise on "rand 0" or a non-integer) and kills the round-start path
# outright, rather than surfacing as a clear message at load time.
if {![string is integer -strict $scrabble(double_points_round)] || $scrabble(double_points_round) < 1} {
	putlog "BlackScrabble: invalid double_points_round \"$scrabble(double_points_round)\"; forcing 5."
	set scrabble(double_points_round) 5
}
if {![string is integer -strict $scrabble(end_rounds)] || $scrabble(end_rounds) < 1} {
	putlog "BlackScrabble: invalid end_rounds \"$scrabble(end_rounds)\"; forcing 5."
	set scrabble(end_rounds) 5
}
if {![string is integer -strict $scrabble(correct_answers_show)] || $scrabble(correct_answers_show) < 1} {
	putlog "BlackScrabble: invalid correct_answers_show \"$scrabble(correct_answers_show)\"; forcing 3."
	set scrabble(correct_answers_show) 3
}
if {[lsearch -exact {chan notice msg} $scrabble(outmode)] < 0} {
	putlog "BlackScrabble: invalid outmode \"$scrabble(outmode)\"; forcing chan."
	set scrabble(outmode) "chan"
}

#####################################################################
#
#							The End is Near :)
#
#####################################################################

# Unbind what was ACTUALLY registered last time, then bind. Unbinding by the
# current values only works until someone edits a value: change
# helptrigger from "!scrabblehelp" to "!shelp" and rehash, and the unbind
# names a registration that doesn't exist, so the old "!scrabblehelp" bind
# stays live alongside the new one. ::scrabble_bound records what was bound
# (it is a separate global because the reload sweep at the bottom clears
# most of the scrabble array).
if {![info exists ::scrabble_bound]} { set ::scrabble_bound {} }
foreach {btype bflags bmask bproc} $::scrabble_bound {
    catch { unbind $btype $bflags $bmask $bproc }
}
set ::scrabble_bound {}
foreach {btype bflags bmask bproc} [list \
    pub  -                       !scrabble               start:scrabble \
    pubm -                       *                       preia:cuvant \
    pub  -                       !top                    top:scrabble \
    pub  -                       !won                    won:scrabble \
    pub  -                       !game                   arata:litere \
    join -                       *                        top:3:join \
    pub  -                       $scrabble(helptrigger)   scrabble:help \
] {
    catch { unbind $btype $bflags $bmask $bproc }
    bind $btype $bflags $bmask $bproc
    lappend ::scrabble_bound $btype $bflags $bmask $bproc
}
unset -nocomplain btype bflags bmask bproc

set scrabble(file) [file join [::datadir::dir scrabble scripts/Scrabble.db* Scrabble_stats.db*] Scrabble.db]
set scrabble(userfile) [file join [::datadir::dir scrabble] Scrabble_stats.db]
setudef flag scrabble

if {![file exists $scrabble(userfile)]} {
		set file [open $scrabble(userfile) {WRONLY CREAT EXCL} 0600]
		close $file
}

if {![file exists $scrabble(file)]} {
		set file [open $scrabble(file) {WRONLY CREAT EXCL} 0600]
		close $file
}

###
proc arata:litere {nick host hand chan arg} {
	global scrabble
	# Before any output, including the "not activated" notice -- that reply is
	# just as spammable as the letters themselves.
	if {![scrabble:allow:cmd game $nick $chan]} { return 0 }

if {![channel get $chan scrabble]} {
	puthelp "NOTICE $nick :\00312Scrabble\003 is not activated."
	return 0
}		
if {[info exists scrabble(word:$chan)]} {
	puthelp "PRIVMSG $chan :\00301The current letters :\003 \00300,12$scrabble(word:$chan)\003"
	}	
}

###
# Routes one line of help output according to scrabble(outmode) -- see the
# config comment above outmode's declaration. Falls back to the channel
# whenever no requesting nick is available, so this is always safe to call
# with nick "".
proc scrabble:reply {nick chan text} {
	global scrabble
	if {$nick eq ""} { puthelp "PRIVMSG $chan :$text"; return }
	switch -exact -- $scrabble(outmode) {
	notice { puthelp "NOTICE $nick :$text" }
	msg    { puthelp "PRIVMSG $nick :$text" }
	default { puthelp "PRIVMSG $chan :$text" }
	}
}

###
# "!scrabblehelp [topic]" -- built directly into this script, same shape as
# the other games' help commands (baseball.tcl's "!bb help", blackjack.tcl's
# "!bjhelp"): one proc, one switch, so there's nothing separate to drift out
# of sync with the real commands. Throttled with the same scrabble:allow:cmd
# helper !top/!won/!game already use, since this is exactly that case:
# read-only channel output any nick can trigger any time.
proc scrabble:help {nick host hand chan arg} {
	global scrabble
	if {![scrabble:allow:cmd help $nick $chan]} { return 0 }
	set topic [string tolower [lindex [split $arg] 0]]
	set lines {}
	switch -exact -- $topic {
	play - game {
		lappend lines "\00312!scrabble\003 -- start a round (an op/master must \00312!scrabble on\003 first). \00312!game\003 -- reprint the current scrambled letters."
		lappend lines "Just say the word in the channel to guess it -- no command needed. A real word using at least 3 of the given letters (order doesn't matter) scores partial points; the full word, using every letter exactly once, ends the round immediately."
		lappend lines "Every $scrabble(correct_answers_show) partial-credit answers in a row, the bot reprints the letters as a reminder. A random round is worth double points."
	}
	top {
		lappend lines "\00312!top general\003 -- all-time point leaders for this channel. \00312!top round\003 -- leaders by rounds won."
		lappend lines "\00312!won <nick>\003 -- one player's total points and rounds won (defaults to you if no nick given)."
		lappend lines "The top 3 scorers get auto-voiced on join and right after each round is scored."
	}
	admin - on - off - active - stop - reset {
		lappend lines "\00312!scrabble on\003 / \00312!scrabble off\003 -- enable/disable the game for this channel (requires flags \"$scrabble(flags)\"). Add \00312*\003 (\00312!scrabble on *\003) to set every channel the bot is on at once."
		lappend lines "\00312!scrabble active\003 \[#channel|*\] -- check whether Scrabble is on, for this channel, a named one, or all of them (\00312*\003). No flags required."
		lappend lines "\00312!scrabble stop\003 -- end the current run of rounds (same access required)."
		lappend lines "\00312!scrabble reset\003 -- wipe this channel's saved scores (same access required)."
		lappend lines "The game also stops itself automatically after $scrabble(end_rounds) rounds in a row with no correct answers."
	}
	default {
		lappend lines "\00312Black Scrabble\003 -- \00312!scrabble\003 to start a round, \00312!game\003 to see the letters again, just type a guess in the channel."
		lappend lines "\00312!top\003 general|round, \00312!won\003 \[nick\] -- scores. \00312!scrabble\003 on|off|active|stop|reset -- admin (needs flags \"$scrabble(flags)\")."
		lappend lines "For details on any of these: \00312!scrabblehelp\003 \[play|top|admin\]"
	}
	}
	foreach l $lines { scrabble:reply $nick $chan $l }
}

###
proc won:scrabble {nick host hand chan arg} {
	global scrabble
	# Throttle first: this reads and parses the entire stats file on every
	# invocation, so it is I/O amplification as well as channel flood.
	if {![scrabble:allow:cmd won $nick $chan]} { return 0 }
	set user [lindex [split $arg] 0]

if {![channel get $chan scrabble]} {
	puthelp "NOTICE $nick :\00312Scrabble\003 is not activated."
	return 0
}

if {$user eq ""} { set user $nick }
	# Strip control/formatting bytes before this can ever be echoed back --
	# see the sanitize note at the bottom of this proc.
	set user [scrabble:sanitize $user]

	set words [scrabble:read:file $scrabble(userfile)]

foreach line $words {
	set channel [lindex [split $line] 1]
	set get_nick [lindex [split $line] 0]

if {[string equal -nocase $chan $channel] && [string equal -nocase $get_nick $user]} {	
	set found_nrg 1
	set points [lindex [split $line] 3]
	set rounds [lindex [split $line] 4]
				}	
			}
if {[info exists found_nrg]} {
	# The write paths only ever store integers here; coerce on read too so a
	# corrupt or hand-edited record can't inject formatting/control codes into
	# the channel line or otherwise render as garbage.
	if {![string is integer -strict $points]} { set points 0 }
	if {![string is integer -strict $rounds]} { set rounds 0 }
	puthelp "PRIVMSG $chan :\00312$user\003 \00301has\003 \00304$points\003 \00301points and\003 \00304$rounds\003 \00301rounds won.\003"
	unset found_nrg
		} else {
	puthelp "NOTICE $nick :\00301I did not find any information...\003"
	}
}	

###
proc top:scrabble {nick host hand chan arg} {
	global scrabble
	# Throttle first: the general/round listing reads and sorts the whole stats
	# file and then emits up to ten ranked entries in one line.
	if {![scrabble:allow:cmd top $nick $chan]} { return 0 }

	set option [lindex [split $arg] 0]

if {![channel get $chan scrabble]} {
	puthelp "NOTICE $nick :\00312Scrabble\003 is not activated."
	return 0
}
	
if {$option eq ""} {

	puthelp "NOTICE $nick :\00301Use\003 \00312!top <general> / <round>\003"
	return 0
}

switch -exact -- $option {
general {
	puthelp "PRIVMSG $chan :Top \00312Scrabble\003 General is :"
	afiseaza:topscrabble $chan "general"
}
round {
	puthelp "PRIVMSG $chan :Top \00312Scrabble\003 Round is :"
	afiseaza:topscrabble $chan "round"
	}
default {
	puthelp "NOTICE $nick :\00301Use\003 \00312!top <general> / <round>\003"
	}
	
	}	
}

###
proc afiseaza:topscrabble {chan type} {
	global scrabble
	set counter 0
	set the_line ""
	array set topscr [list]
	set words [scrabble:read:file $scrabble(userfile)]
foreach line $words {
	set channel [lindex [split $line] 1]
	set nick [lindex [split $line] 0]
if {$type eq "general"} { set top_point [lindex [split $line] 3] } else { set top_point [lindex [split $line] 4] }

if {[string equal -nocase $channel $chan]} {
if {$top_point ne "0" && $top_point ne "" && [string is integer $top_point]} {	
	lappend topscr($top_point) $nick
		}
	}
}
foreach t_scr [lsort -integer -decreasing [array names topscr]] {
	set counter [expr {$counter + 1}]
if {$counter < 11} {	
	# Nicks come straight out of the stats file; scrub control/formatting
	# bytes before they are spliced into a channel line.
	set clean {}
	foreach _n $topscr($t_scr) { lappend clean [scrabble:sanitize $_n] }
	lappend the_line \00304- $counter -\003 : [join $clean ,] \00312\[$t_scr\]\003
}
}
if {[llength $the_line] > 0} {
	puthelp "PRIVMSG $chan :[join $the_line]"
} else {
	puthelp "PRIVMSG $chan :None" 

	}
}

###
proc start:scrabble {nick host hand chan arg} {
	global scrabble
	set option [lindex [split $arg] 0]
	set target [lindex [split $arg] 1]
	# Throttle non-privileged callers only, so an op's on/off/stop/reset always
	# lands immediately. The spammable paths here are the "not activated" and
	# "already running" notices and the channel-wide "version" line -- none of
	# which starts a game, and starting one is self-limiting anyway.
if {!($hand ne "" && [matchattr $hand $scrabble(flags) $chan]) &&
    ![scrabble:allow:cmd scrabble $nick $chan]} { return 0 }

# "active" is read-only and checked before the "not activated" gate below, so
# it works whether the current channel is on or off -- same reason enable/
# disable/reset are dispatched up here rather than after the gate: a channel
# that's off must never lose its own way of checking or turning itself back
# on.
if {[string equal -nocase "active" $option]} {
	if {[string equal -nocase "*" $target]} {
		set on_list {}
		set off_list {}
		foreach c [channels] {
			if {[channel get $c scrabble]} { lappend on_list $c } else { lappend off_list $c }
		}
		set on_str  [expr {[llength $on_list]  > 0 ? [join $on_list ", "]  : "(none)"}]
		set off_str [expr {[llength $off_list] > 0 ? [join $off_list ", "] : "(none)"}]
		puthelp "PRIVMSG $chan :\00312Scrabble\003 ON: $on_str -- OFF: $off_str"
	} else {
		set qchan [if {$target eq ""} {set chan} {set target}]
		# [channel get] on a channel the bot has no record of throws, which
		# used to surface as a Tcl error for "!scrabble active #typo".
		if {![validchan $qchan]} {
			puthelp "NOTICE $nick :I'm not set up for [scrabble:sanitize $qchan 50]."
			return 0
		}
		set state [expr {[channel get $qchan scrabble] ? "ON" : "OFF"}]
		puthelp "PRIVMSG $chan :\00312Scrabble\003 is \00312$state\003 in $qchan."
	}
	return 0
}

if {$hand ne "" && [matchattr $hand $scrabble(flags) $chan]} {
if {[string equal -nocase "reset" $option]} {
	resetare:top $chan
	puthelp "NOTICE $nick :\00301Reset top..\003"
	return 0
}
if {[string equal -nocase "on" $option]} {
	if {[string equal -nocase "*" $target]} {
		set n 0
		foreach c [channels] { channel set $c +scrabble; incr n }
		puthelp "PRIVMSG $chan :\00312Scrabble\003 is activated on all $n channel(s)."
		return 0
	}
	channel set $chan +scrabble
	puthelp "PRIVMSG $chan :\00312Scrabble\003 is activated. To play type \00304!scrabble\003"
	return 0
}

if {[string equal -nocase "off" $option]} {
	if {[string equal -nocase "*" $target]} {
		set n 0
		foreach c [channels] { channel set $c -scrabble; scrabble:stop $c; incr n }
		puthelp "PRIVMSG $chan :\00312Scrabble\003 is deactivated on all $n channel(s)."
		return 0
	}
	channel set $chan -scrabble
	scrabble:stop $chan
	puthelp "PRIVMSG $chan :\00312Scrabble\003 is not activated."
	return 0
	}
}

if {![channel get $chan scrabble]} {
	puthelp "NOTICE $nick :\00312Scrabble\003 is not activated."
	return 0
}
	
if {[string equal -nocase "version" $option]} {
	puthelp "PRIVMSG $chan :Version \00312Scrabble 1.2\003 by \0034BLaCkShaDoW\003. For other informations -> \00312WwW.TclScripts.Net\003 - Translate By Nik - #Scramble @ Undernet"
	return 0
}

if {[string equal -nocase "stop" $option]} {
	if {$hand eq "" || ![matchattr $hand $scrabble(flags) $chan]} {
		puthelp "NOTICE $nick :\00301You don't have access to stop \00312Scrabble\003\00301.\003"
		return 0
	}
	puthelp "PRIVMSG $chan :\00312Scrabble\003 stopped."
	scrabble:stop $chan
	return 0
}
if {[info exists scrabble($chan:run)]} {
			puthelp "NOTICE $nick :\00301Scrabble is already running.\003"
			return 0
}

	puthelp "PRIVMSG $chan :Start the game \00312Scrabble\003..."
	set scrabble($chan:run) 1
	afiseaza:scrabble $chan
}

###
proc afiseaza:scrabble {chan} {
	global scrabble
	
if {[info exists scrabble(stop:it:$chan)]} {
	unset scrabble(stop:it:$chan)
	return 0
}
if {[info exists scrabble(double_round_now:$chan)]} {
	unset scrabble(double_round_now:$chan)
}
if {[info exists scrabble($chan:nr_correct_word)]} {
	unset scrabble($chan:nr_correct_word)
}
if {![info exists scrabble(double_round:$chan)]} {
	set scrabble(double_round:$chan) [expr {[rand $scrabble(double_points_round)] + 1}]
}
if {![info exists scrabble(rand_game_counter:$chan)]} {
	set scrabble(rand_game_counter:$chan) 1
} elseif {$scrabble(rand_game_counter:$chan) <  $scrabble(double_round:$chan)} {
	incr scrabble(rand_game_counter:$chan)
}
if {$scrabble(rand_game_counter:$chan) == $scrabble(double_round:$chan)} {
	set scrabble(double_round_now:$chan) 1
	unset scrabble(rand_game_counter:$chan)
	unset scrabble(double_round:$chan)
}
	set valid_words [scrabble:dict:words]

if {[llength $valid_words] == 0} {
		puthelp "PRIVMSG $chan :There are no words in the database. \00312Scrabble\003 stopped."

		scrabble:stop $chan

		return 0		
}

	set scrabble(current_word:$chan) [lindex $valid_words [rand [llength $valid_words]]]
	set scrabble(word:$chan) [scrabble:process $scrabble(current_word:$chan)]
	set length_word [string length $scrabble(current_word:$chan)]
	
	switch -exact -- $length_word {
	3 {
	set timer_seconds 50
	}
	4 {
	set timer_seconds 60
	}	
	5 {
	set timer_seconds 65
	}
	6 {
	set timer_seconds 75
	}
	7 {
	set timer_seconds 85
	}
	8 {
	set timer_seconds 95
	}
	9 {
	set timer_seconds 100
	}
	default {
	set timer_seconds 120
	}
}
	
	set scrabble($chan:timer_seconds) $timer_seconds
if {[info exists scrabble(double_round_now:$chan)]} {
	puthelp "PRIVMSG $chan :\[\002DOUBLE GAME\002\] Guess at least 3 letters : \00300,12$scrabble(word:$chan)\003 - \00304$timer_seconds\003 seconds available."
} else {
	puthelp "PRIVMSG $chan :Guess at least 3 letters : \00300,12$scrabble(word:$chan)\003 - \00304$timer_seconds\003 seconds available."
}
	utimer $timer_seconds [list again:scrabble $chan]
	set scrabble($chan:the_time) $timer_seconds
}

###
proc again:scrabble {chan} {
	global scrabble
	# Guard: if game state is gone (e.g. after reload), abort silently.
	if {![info exists scrabble($chan:run)]} {
		return 0
	}
	alege:castigator $chan
	verifica:top:3 $chan
	reset:for:new $chan
	afiseaza:scrabble $chan
}

###
proc verifica:top:3 {chan} {
	global scrabble
if {![botisop $chan]} {return}
	set valid_users {}
	set now_voice {}
	# Shared, cached computation -- see scrabble:top3:hosts. This runs once per
	# round, right after scoring wrote the file, so the cache is cold here and
	# it recomputes exactly as it always did.
	set top_3 [scrabble:top3:hosts $chan]

if {[llength $top_3] > 0} {
foreach read_host $top_3 {
foreach user [chanlist $chan] {
	set get_host [scrabble:host_return $scrabble(userhost) $user [getchanhost $user]]
# Both masks are built by the same deterministic construction, so compare for
# equality. [string match] here misfires on escaped metachars, and the old
# [join $user] parsed the raw nick as a Tcl list — a legal nick containing an
# unbalanced open brace threw an error, wedging the round loop permanently.
if {[string equal -nocase $read_host $get_host]} {
lappend valid_users $user
		}
	}
}

if {[llength $valid_users] > 0} {
foreach user $valid_users {
if {(![isop $user $chan]) && (![isvoice $user $chan])} { 
	pushmode $chan +v $user
	lappend now_voice $user
		}
	}
}
if {[llength $now_voice] > 0} {
if {[llength $now_voice] > 1} {
	puthelp "PRIVMSG $chan :\00312[join $now_voice ", "]\003 receive \00304VOICE (+)\003 because it is at the \00312Top 3 Scrabble\003 ."
} else {
	puthelp "PRIVMSG $chan :\00312$now_voice\003 receives \00304VOICE (+)\003 because it is at the \00312Top 3 Scrabble\003 ."
			}
		}
	}
}

###
proc top:3:join {nick host hand chan} {
	global scrabble
if {![channel get $chan scrabble]} {
	return 0
}
if {![botisop $chan]} {return}
	set get_host [scrabble:host_return $scrabble(userhost) $nick $host]
	set found_reg 0
	# Cached: this fires once per JOIN, and the answer only changes when
	# somebody's score does. See scrabble:top3:hosts.
	set top_3 [scrabble:top3:hosts $chan]

if {[llength $top_3] > 0} {
foreach read_host $top_3 {
# Same deterministic mask format on both sides: exact compare. As a pattern,
# the joiner's escaped mask fails to match stored escaped masks anyway.
if {[string equal -nocase $get_host $read_host]} {
	set found_reg 1
	utimer 3 [list pushmode $chan +v $nick]
	}	
}
if {$found_reg} {
	utimer 3 [list puthelp "PRIVMSG $chan :\00312$nick\003 receives \00304VOICE (+)\003 because it is at the \00312Top 3 Scrabble\003 ."]
		}
	}	
}

###
proc alege:castigator {chan} {
	global scrabble
	array set winner [list]
	set nicks ""
if {[info exists scrabble($chan:round_players)]} {
foreach m $scrabble($chan:round_players) {
	set host [lindex $m 1]
	set nick [lindex $m 0]
# Per-round scores are keyed "$chan:$mask:current_points". They used to be keyed
# on the mask ALONE, with no channel in it, so one user's round score was shared
# across every channel running the game: scoring in #a inflated their standing in
# #b, and #a's round ending unset the key out from under #b's still-running round
# -- dropping that player out of #b's winner list entirely.
if {[info exists scrabble($chan:$host:current_points)]} {
	lappend winner($scrabble($chan:$host:current_points)) [list $nick $host]
	}
}

foreach eq [lsort -integer -decreasing [array names winner]] {
	set max "$eq"
	break
}
if {[info exists max]} {
foreach item $winner($max) {
	set nick [lindex $item 0]
	lappend nicks $nick
		}
	puthelp "PRIVMSG $chan :The winners of the round are : \00304[join $nicks ", "]\003 with \00312$max\003 points"
	runda:castigata $chan $winner($max)
		}
		set scrabble(is:played:$chan) 1
	}
	if {[info exists scrabble(current_word:$chan)]} {
	puthelp "PRIVMSG $chan :The alternative answer was: \00312$scrabble(current_word:$chan)\003"
	}
}

###
proc runda:castigata {chan arg} {
	global scrabble
	set words [scrabble:read:file $scrabble(userfile)]
foreach item $arg {
	set host [lindex $item 1]
	set nick [lindex $item 0]
foreach line $words {
	set channel [lindex [split $line] 1]
	set get_host [lindex [split $line] 2]
if {[string equal -nocase $chan $channel] && [string equal -nocase $get_host $host]} {
	lappend current_hosts [list $nick $get_host]
			}
		}
	}
if {[info exists current_hosts]} {
	runda:noua $chan $current_hosts
}
}
###
proc runda:noua {chan items} {
	global scrabble
foreach item $items {
if {$item ne ""} {
	set host [lindex $item 1]
	set the_nick [lindex $item 0]
	set words [scrabble:read:file $scrabble(userfile)]
	set i -1
		for {set _j 0} {$_j < [llength $words]} {incr _j} {
			set _f [split [lindex $words $_j]]
			if {[string equal -nocase [lindex $_f 1] $chan] && [string equal -nocase [lindex $_f 2] $host]} {
				set i $_j
				break
			}
		}
if {$i > -1} {
	set line [lindex $words $i]
	set total_general [lindex [split $line] 3]
	set runda_curenta [lindex [split $line] 4]
	if {![string is integer -strict $total_general]} { set total_general 0 }
	if {![string is integer -strict $runda_curenta]} { set runda_curenta 0 }
	# Single atomic replace -- see scrabble:write:file.
	set delete [scrabble:clean:lines [lreplace $words $i $i]]
	lappend delete "$the_nick $chan $host $total_general [expr {$runda_curenta + 1}]"
	scrabble:write:file $scrabble(userfile) $delete
			}
		}	
	}
}

###
proc reset:for:new {chan} {
	global scrabble
if {[info exists scrabble($chan:round_players)]} {
foreach m $scrabble($chan:round_players) {
	set m [lindex $m 1]
if {[info exists scrabble($chan:$m:current_points)]} {
	unset scrabble($chan:$m:current_points)
		}
	}
}

if {[info exists scrabble(current_word:$chan)]} {
		unset scrabble(current_word:$chan)
}

if {[info exists scrabble(word:$chan)]} {
		unset scrabble(word:$chan)		
}

if {[info exists scrabble($chan:the_time)]} {
		unset scrabble($chan:the_time)		
}

if {[info exists scrabble($chan:round_words)]} {
		unset scrabble($chan:round_words)		
}

if {[info exists scrabble($chan:round_players)]} {
		unset scrabble($chan:round_players)
}
if {[info exists scrabble($chan:timer_seconds)]} {
	unset scrabble($chan:timer_seconds)
}
if {![info exists scrabble(is:played:$chan)]} {

if {![info exists scrabble(no:playing:$chan)]} {
	set scrabble(no:playing:$chan) 0
}
	set scrabble(no:playing:$chan) [expr {$scrabble(no:playing:$chan) + 1}]
} else {

if {[info exists scrabble(no:playing:$chan)]} {

	unset scrabble(no:playing:$chan)
		}
	}
	
if {[info exists scrabble(no:playing:$chan)]} {
	if {$scrabble(no:playing:$chan) >= $scrabble(end_rounds)} {
	puthelp "PRIVMSG $chan :\00312Scrabble\003 stopped automatically. To play again type \00304!scrabble\003 . Tnx"
	unset scrabble(no:playing:$chan)
if {[info exists scrabble(is:played:$chan)]} {
	unset scrabble(is:played:$chan)
}
	set scrabble(stop:it:$chan) 1
	scrabble:stop $chan
		}	
	}
	if {[info exists scrabble(is:played:$chan)]} {
	unset scrabble(is:played:$chan)	
	}	
}	

###
proc scrabble:process {word} {
	set split_word [split $word ""]
	set rand_chars ""
	
while {[llength $split_word] > 0} {
	set char_position [rand [llength $split_word]]
	set char [lindex $split_word $char_position]
	# $char is already a single character; the old [join $char] re-parsed it as
	# a list and threw on an unbalanced brace/bracket, aborting the scramble
	# (and the round) for any dictionary entry containing { } [ ] etc.
	lappend rand_chars $char
	set split_word [lreplace $split_word $char_position $char_position]
}
	return [join $rand_chars ""]
}

###
proc preia:cuvant {nick host hand chan arg} {
	global scrabble
if {![channel get $chan scrabble]} {
	return 0
}	
	set cuvant_dat [lindex [split $arg] 0]
	# Strip control/formatting bytes from the guess before it goes anywhere
	# else in this proc: it is stored verbatim in round_words, and on a
	# scoring hit it is spliced straight into a channel-wide announcement by
	# anunta:punctaj (and into a NOTICE on the "already guessed" path just
	# below). Without this, a guess like "cat\003 04evil text" -- real
	# letters plus embedded IRC colour/reset bytes, still >2 real letters so
	# it still scores -- gets broadcast to the whole channel with the bot's
	# own announcement recoloured/reformatted from that point on. Can't
	# affect matching against the real dictionary word: a genuine word never
	# contains these bytes, so this only ever removes noise, never a letter.
	set cuvant_dat [scrabble:sanitize $cuvant_dat]
	set correct_word 0
	set show_letters 0
	set mask [scrabble:host_return $scrabble(userhost) $nick $host]
if {![info exists scrabble($chan:run)] || ![info exists scrabble(word:$chan)]} {
	return 0
}

if {[string length $cuvant_dat]	> 2} {
if {[info exists scrabble($chan:round_words)]} {
if {[lsearch -exact [string tolower $scrabble($chan:round_words)] [string tolower $cuvant_dat]] > -1} {
	puthelp "NOTICE $nick :\00301The word\003 \00312$cuvant_dat\003 \00301it has been said once before..\003"
	return 0
	}
}
	set split_word [split [string toupper $cuvant_dat] ""]
	set split_word_one $split_word
	set split_current [split [string toupper $scrabble(current_word:$chan)] ""]
foreach char $split_current {
	if {[lsearch -nocase -exact $split_word $char] > -1} {
	set position [lsearch -nocase -exact $split_word $char] 
	set correct_word [expr {$correct_word + 1}]
	set split_word [lreplace $split_word $position $position]
	}
}

	# This loop's only externally-visible effect is consuming matched
	# letters out of split_current (checked below at "all letters used" --
	# the exact-anagram/full-solve test). It used to also count matches
	# into $the_word, but that counter was never read anywhere after being
	# set -- dead bookkeeping, removed; the letter-consuming side effect it
	# rode along with stays exactly as it was.
	foreach char $split_word_one {
	if {[lsearch -nocase -exact $split_current $char] > -1} {
	set position [lsearch -nocase -exact $split_current $char]
	set split_current [lreplace $split_current $position $position]
	}
}
if {$correct_word > 2} {
	set correct [scrabble:dict:has $cuvant_dat]
if {($correct == 1) && ([string length $cuvant_dat] == $correct_word)} {
if {![info exists scrabble($chan:nr_correct_word)]} {
	set scrabble($chan:nr_correct_word) 1
} else {
if {$scrabble($chan:nr_correct_word) == $scrabble(correct_answers_show)} {
	set show_letters 1
	unset scrabble($chan:nr_correct_word)
		} else {
	incr scrabble($chan:nr_correct_word) 	
	}
}
	lappend scrabble($chan:round_words) $cuvant_dat
if {[info exists scrabble($chan:round_players)]} {
	set player_found 0
foreach player_entry $scrabble($chan:round_players) {
	if {[string equal -nocase [lindex $player_entry 1] $mask]} {
		set player_found 1
		break
	}
}
if {!$player_found} {
	lappend scrabble($chan:round_players) [list $nick $mask]
	}
} else {
	lappend scrabble($chan:round_players) [list $nick $mask]	
}
if {([llength $split_current] == 0) && ([string length $cuvant_dat] == [string length $scrabble(current_word:$chan)])} {
	set punctaj 500
if {[info exists scrabble(double_round_now:$chan)]} {
	set punctaj [expr {$punctaj * 2}]
}
	scrabble:punctaj $nick $chan $mask $punctaj
	anunta:punctaj $nick $chan $mask $cuvant_dat $punctaj
	# Kill the running escape timer so it doesn't fire a second round.
	# Exact match on this channel's timer only: a trailing-wildcard match
	# would also kill e.g. "#test2"'s timer when solving in "#test".
	foreach tmr [utimers] {
		if {[string equal [if {[catch {join [lindex $tmr 1]} _tc]} {lindex $tmr 1} else {set _tc}] "again:scrabble $chan"]} {
			killutimer [lindex $tmr 2]
		}
	}
	# Advance to the next round immediately.
	alege:castigator $chan
	verifica:top:3 $chan
	reset:for:new $chan
	afiseaza:scrabble $chan
	return 0
} 

# Points for a partial answer by number of letters used (10+ letters: 120).
# This was nine copies of the same five-line block, one per length.
set points_by_len {3 15 4 30 5 35 6 40 7 50 8 60 9 90}
if {[dict exists $points_by_len $correct_word]} {
	set punctaj [dict get $points_by_len $correct_word]
} else {
	set punctaj 120
}
if {[info exists scrabble(double_round_now:$chan)]} {
	set punctaj [expr {$punctaj * 2}]
}
scrabble:punctaj $nick $chan $mask $punctaj
anunta:punctaj $nick $chan $mask $cuvant_dat $punctaj
if {$show_letters == 1} {
if {[info exists scrabble(double_round_now:$chan)]} {
	puthelp "PRIVMSG $chan :\[\002DOUBLE GAME\002\] Guess at least 3 letters : \00300,12$scrabble(word:$chan)\003 - \00304$scrabble($chan:timer_seconds)\003 seconds available."
} else {
	puthelp "PRIVMSG $chan :Guess at least 3 letters : \00300,12$scrabble(word:$chan)\003 - \00304$scrabble($chan:timer_seconds)\003 seconds available."
						}
					}					
				}
			}
		}
	}

###
proc scrabble:punctaj {nick chan mask punctaj} {
	global scrabble
	set read_points 0
	set read_round 0

	set words [scrabble:read:file $scrabble(userfile)]
	set i -1
	for {set _j 0} {$_j < [llength $words]} {incr _j} {
		set _f [split [lindex $words $_j]]
		if {[string equal -nocase [lindex $_f 1] $chan] && [string equal -nocase [lindex $_f 2] $mask]} {
			set i $_j
			break
		}
	}
if {$i > -1} {
	set line [lindex $words $i]
	set read_points [lindex [split $line] 3]
	set read_round  [lindex [split $line] 4]
	# One corrupt/short record would otherwise throw inside expr below and
	# kill the scoring path mid-round.
	if {![string is integer -strict $read_points]} { set read_points 0 }
	if {![string is integer -strict $read_round]}  { set read_round 0 }
	set words [lreplace $words $i $i]
}
	# One atomic write instead of truncate-then-reopen-and-append: the updated
	# record is built into the list and the whole file is replaced in a single
	# rename, so there is no moment where this player's row exists nowhere.
	set words [scrabble:clean:lines $words]
	lappend words "$nick $chan $mask [expr {$read_points + $punctaj}] $read_round"
	scrabble:write:file $scrabble(userfile) $words


	# Channel-scoped: see the note in alege:castigator.
	if {[info exists scrabble($chan:$mask:current_points)]} {
	set scrabble($chan:$mask:current_points) [expr {$scrabble($chan:$mask:current_points) + $punctaj}]
} else {
	set scrabble($chan:$mask:current_points) $punctaj
}
	
}

###
proc anunta:punctaj {nick chan mask cuvant_dat punctaj} {
	global scrabble

	set words [scrabble:read:file $scrabble(userfile)]
	set punctaj_citit 0
	set round 0
	set exists_user 0

foreach line $words {
	set channel [lindex [split $line] 1]
	set usermask [lindex [split $line] 2]
if {[string equal -nocase $mask $usermask] && [string equal -nocase $channel $chan]} {	
	set punctaj_citit [lindex [split $line] 3]
	set round [lindex [split $line] 4]
	set exists_user 1
	break
	}
}

if {$exists_user && [info exists scrabble($chan:the_time)]} {

	puthelp "PRIVMSG $chan :\00312$nick\003 with \00300,12$cuvant_dat\003 scored \00304$punctaj\003 points in \00304[expr {$scrabble($chan:the_time) - [get:scrabble:time $chan]}]\003 seconds . Total points : \00312$punctaj_citit\003 - This round : \00312$scrabble($chan:$mask:current_points)\003 - Rounds Won : \00312$round\003 . There are \00304[get:scrabble:time $chan]\003 seconds left"

	}
}

###
proc scrabble:stop {chan} {
	global scrabble
# Unset run flag first so re-entrant calls don't block future !scrabble starts.
if {[info exists scrabble($chan:run)]} {
		unset scrabble($chan:run)		
}
if {[info exists scrabble($chan:round_players)]} {
foreach m $scrabble($chan:round_players) {
	set m [lindex $m 1]
if {[info exists scrabble($chan:$m:current_points)]} {
	unset scrabble($chan:$m:current_points)
		}
	}
}

if {[info exists scrabble($chan:round_players)]} {
		unset scrabble($chan:round_players)
}

if {[info exists scrabble($chan:nr_correct_word)]} {
	unset scrabble($chan:nr_correct_word)
}
if {[info exists scrabble($chan:the_time)]} {
		unset scrabble($chan:the_time)		
}

if {[info exists scrabble($chan:timer_seconds)]} {
		unset scrabble($chan:timer_seconds)
}

if {[info exists scrabble(current_word:$chan)]} {
		unset scrabble(current_word:$chan)		
}

if {[info exists scrabble(word:$chan)]} {
		unset scrabble(word:$chan)		
}

if {[info exists scrabble($chan:round_words)]} {
		unset scrabble($chan:round_words)		
}
if {[info exists scrabble(rand_game_counter:$chan)]} {
	unset scrabble(rand_game_counter:$chan)
}
if {[info exists scrabble(double_round:$chan)]} {
	unset scrabble(double_round:$chan)
}
if {[info exists scrabble(double_round_now:$chan)]} {
	unset scrabble(double_round_now:$chan)
}
	if {[info exists scrabble(no:playing:$chan)]} {
		unset scrabble(no:playing:$chan)
	}
	if {[info exists scrabble(is:played:$chan)]} {
		unset scrabble(is:played:$chan)
	}
	# Only kill THIS channel's round timer. The timer command is created as
	# [list again:scrabble $chan], so its joined form is exactly
	# "again:scrabble $chan" — compare for equality. A bare "*again:scrabble*"
	# match (or a trailing-wildcard "$chan*") would also match the pending
	# timers of every OTHER channel running the game, so stopping/auto-stopping
	# one channel would freeze the round in all the others.
	foreach tmr [utimers] {
	if {[string equal [if {[catch {join [lindex $tmr 1]} _tc]} {lindex $tmr 1} else {set _tc}] "again:scrabble $chan"]} {
	killutimer [lindex $tmr 2]
		}
	}						
}

###
proc get:scrabble:time {chan} {
	global scrabble
set time_left 0
# Exact match: "*...$chan*" would read the wrong channel's remaining time
# whenever one channel name is a prefix of another (e.g. #test / #test2).
foreach tmr [utimers] {
if {[string equal [if {[catch {join [lindex $tmr 1]} _tc]} {lindex $tmr 1} else {set _tc}] "again:scrabble $chan"]} {
set time_left [lindex $tmr 0]
	}
}
	return $time_left
}
	
###
# Drop every stats record for $chan. (This used to loop over its argument
# as a list "of channels"; its one caller passes a single channel name.)
proc resetare:top {chan} {
	global scrabble
	if {$chan eq ""} { return }
	set new_words {}
	foreach ln [scrabble:read:file $scrabble(userfile)] {
		if {![string equal -nocase [lindex [split $ln] 1] $chan]} {
			lappend new_words $ln
		}
	}
	scrabble:write:file $scrabble(userfile) [scrabble:clean:lines $new_words]
}

###
# Escape glob metacharacters so a user-controlled component matches literally
# when the resulting mask is later used as a [string match] pattern. IRC nicks
# and idents may legally contain * ? [ ] (RFC1459); without this, a user joining
# as e.g. "*" produces (under userhost 3/4) a mask like *!*@* that matches every
# stored top-3 record and self-voices that joiner on join.
proc scrabble:globesc {s} {
	return [string map [list \\ \\\\ * \\* ? \\? \[ \\\[ \] \\\]] $s]
}

###
# Catch-wrapped whole-file read, used everywhere this script reads
# userfile/word-file. Every read site below used to call [open] directly and
# uncaught -- an unreadable file (bad permissions, deleted out from under the
# bot, a directory in its place) threw straight out of whichever command
# handler called it, aborting that command (and, in scrabble:punctaj/
# anunta:punctaj, doing so mid-scoring). scrabble:write:file already caught
# its own I/O; this gives the read side the same treatment in one place
# instead of repeating the catch/log/return at every call site.
proc scrabble:read:file {path} {
	if {[catch {::datadir::reader $path} fh]} {
		putlog "BlackScrabble: ERROR reading $path: $fh"
		return {}
	}
	set data [read -nonewline $fh]
	close $fh
	return [split $data "\n"]
}

###
# Atomic replace for the stats file.
#
# Every writer here opened the LIVE file with "w", which truncates it to zero
# bytes before a single byte is written. scrabble:punctaj does that on every
# scoring event -- many times per round -- so a full disk, a permissions
# change, or the bot dying in that window left the file empty or half-written
# and every player's points and rounds gone. scrabble:punctaj was worse still:
# it truncated once to drop the old record, then reopened to append the new
# one, so there were two windows per score and a crash between them lost that
# player's record outright.
#
# Writing a temp file and renaming it into place makes the replacement atomic:
# the real file is only ever swapped for a complete one, and on failure the
# previous good copy is left untouched. Errors are logged rather than thrown,
# because these run mid-round and an uncaught error would abort scoring
# partway through.
proc scrabble:write:file {path lines} {
	set tmp ""
	if {[catch {
		# EXCL + 0600: the temp name is predictable, so a plain "w" would
		# follow a symlink planted there by another local account.
		set fh [::datadir::temp $path tmp]
		if {[llength $lines] > 0} { puts $fh [join $lines "\n"] }
		close $fh
		::datadir::commit $tmp $path
	} err]} {
		catch {close $fh}
		catch {file delete -- $tmp}
		putlog "BlackScrabble: ERROR writing $path: $err"
		return 0
	}
	# The stats file just changed, so every cached top-3 list is now suspect.
	scrabble:top3:flush
	return 1
}

###
# Drop blank lines so repeated rewrites can't accumulate empties. The old code
# papered over this with a separate "is the file all whitespace? truncate it"
# pass after each write.
proc scrabble:clean:lines {lines} {
	set out {}
	foreach ln $lines { if {[string trim $ln] ne ""} { lappend out $ln } }
	return $out
}

###
# The word list (Scrabble.db), cached.
#
# preia:cuvant runs on EVERY channel message during a game, and every message
# sharing three letters with the current word used to re-read and scan the
# whole dictionary file to see whether it was a real word -- ordinary channel
# chatter during a round was a full file read per line, and anyone could drive
# that I/O just by talking. The file is now read once into memory (the list
# for picking a round's word, plus a lowercase lookup dict) and only re-read
# when its size or mtime changes, so editing Scrabble.db still takes effect.
proc scrabble:dict:load {} {
	global scrabble
	if {[catch {list [file size $scrabble(file)] [file mtime $scrabble(file)]} sig]} { set sig "" }
	if {[info exists scrabble(dict:sig)] && $scrabble(dict:sig) eq $sig} { return }
	set words {}
	set lookup [dict create]
	foreach line [scrabble:read:file $scrabble(file)] {
		set line [string trim $line]
		if {[string length $line] > 2} {
			lappend words $line
			dict set lookup [string tolower $line] 1
		}
	}
	set scrabble(dict:words) $words
	set scrabble(dict:lookup) $lookup
	set scrabble(dict:sig) $sig
}
proc scrabble:dict:words {} {
	global scrabble
	scrabble:dict:load
	return $scrabble(dict:words)
}
proc scrabble:dict:has {word} {
	global scrabble
	scrabble:dict:load
	return [dict exists $scrabble(dict:lookup) [string tolower $word]]
}

###
# Top-3 host list for a channel, cached.
#
# top:3:join fires on EVERY join, and used to read and parse the entire stats
# file each time to work out whether the joiner was in the top 3. On a busy or
# join-flooded channel that is one full file read, parse and sort per joiner,
# which is by far the heaviest thing this script does per event -- and the
# answer is identical for every joiner until somebody's score actually changes.
#
# Throttling was not an option here: the handler has to run for each joiner to
# do its job (voice the ones who are genuinely top 3), so the fix is to stop
# recomputing, not to skip joiners.
#
# verifica:top:3 computed exactly the same list by exactly the same rules, so
# both now share this. Group semantics are preserved verbatim: distinct SCORES
# are counted, not players, so ties inside the top three scores all qualify.
proc scrabble:top3:hosts {chan} {
	global scrabble
	set ckey "top3:[string tolower $chan]"
	if {[info exists scrabble($ckey)]} { return $scrabble($ckey) }

	array set topscr [list]
	set counter 0
	set top_3 {}
	foreach line [scrabble:read:file $scrabble(userfile)] {
		set channel [lindex [split $line] 1]
		set file_host [lindex [split $line] 2]
		set top_point [lindex [split $line] 3]
		if {[string equal -nocase $channel $chan]} {
			if {$top_point ne "" && [string is integer $top_point]} {
				lappend topscr($top_point) $file_host
			}
		}
	}
	foreach t_scr [lsort -integer -decreasing [array names topscr]] {
		set counter [expr {$counter + 1}]
		if {$counter <= 3} {
			foreach _h $topscr($t_scr) { lappend top_3 $_h }
		}
	}
	set scrabble($ckey) $top_3
	return $top_3
}

# Drop every cached top-3 list. Called from scrabble:write:file, which is the
# single point every mutation of the stats file now funnels through -- so the
# cache cannot go stale behind a score change, a round increment or a !scrabble
# reset without someone having to remember to invalidate it at each site.
proc scrabble:top3:flush {} {
	global scrabble
	foreach k [array names scrabble "top3:*"] { unset -nocomplain scrabble($k) }
}

###
# Command throttling.
#
# !top, !won and !game all answer any user, in any channel, whether or not a
# game is running, and each one emits channel output -- !top and !won also read
# and parse the whole stats file first. None of them was rate limited, so a
# single user could drive unlimited bot traffic into the channel (and unlimited
# file I/O) just by repeating one, until the bot flood-throttled itself off or
# the ircd killed it.
#
# Two floors per command, because they stop different things. The per-user one
# stops one person hammering; the per-channel one stops a handful of different
# people between them producing exactly the same flood, which a per-user limit
# alone does nothing about.
#
# Takes {key seconds ...} pairs and only stamps the clock once EVERY key has
# passed, so a call blocked by the channel floor doesn't silently burn the
# caller's personal allowance as well.
proc scrabble:allow {pairs} {
	global scrabble
	set now [clock seconds]
	# Bounded sweep: this would otherwise gain a key per (command, channel,
	# nick) and never drop one, growing for the life of the process on a busy
	# channel with nick churn. The longest floor here is a few seconds, so an
	# entry five minutes old cannot still be throttling anything.
	if {[array size scrabble] > 512} {
		foreach k [array names scrabble "throttle:*"] {
			if {$now - $scrabble($k) > 300} { unset -nocomplain scrabble($k) }
		}
	}
	foreach {key seconds} $pairs {
		if {[info exists scrabble(throttle:$key)] &&
		    $now - $scrabble(throttle:$key) < $seconds} { return 0 }
	}
	foreach {key seconds} $pairs {
		set scrabble(throttle:$key) $now
	}
	return 1
}

# 5s per user per channel, 2s for the channel as a whole.
proc scrabble:allow:cmd {cmd nick chan} {
	set c [string tolower $chan]
	set n [string tolower $nick]
	return [scrabble:allow [list "$cmd:$c:$n" 5 "$cmd:$c" 2]]
}

###
# Neutralize control/formatting bytes in anything read back out of the stats
# file before it is spliced into a channel line. The bot only ever writes IRC
# nicks there, and those cannot contain these bytes -- but a hand-edited or
# corrupted record would otherwise inject CTCP (\001), colour (\003) or reset
# (\017) codes straight into !top output.
proc scrabble:sanitize {s {maxlen 32}} {
	regsub -all {[\x00-\x1f]} $s "" s
	return [string range $s 0 [expr {$maxlen - 1}]]
}

###
proc scrabble:host_return {type user host} {
	global scrabble
	set ident [lindex [split $host "@"] 0]
	set uhost [lindex [split $host @] 1]
	# Neutralize glob metacharacters in the user-controlled pieces before they are
	# embedded below; the structural * wildcards in the returned masks stay active.
	set user  [scrabble:globesc $user]
	set ident [scrabble:globesc $ident]
	set uhost [scrabble:globesc $uhost]
	switch $type {
1 {
	return "*!*@$uhost"
}
2 {
	return "*!$ident@$uhost"
}
3 {
	return "$user!$ident@$uhost"
}
4 {
	return "$user!*@*"
}
5 {
	return "*!$ident@*"
	}
	default {
	return "*!*@$uhost"
	}
	}
}

# Reload reconciliation. A game in progress survives a .rehash: its state
# lives in the global scrabble array and its round timer in the eggdrop core,
# and both outlive a re-source. (This used to kill every round timer and wipe
# all game state on every load, so any .rehash -- even one for an unrelated
# script -- silently ended every running game with no message in the channel.)
#
# What still needs tidying: a channel marked running with no round timer
# behind it (its timer was killed some other way) is stopped, since nothing
# would ever advance it; a second timer for the same channel is killed so a
# channel can never run two round chains at once; and the cached top-3 lists
# are dropped in case the stats file was edited by hand.
array set _live {}
foreach _tmr [utimers] {
	if {[catch {lindex [lindex $_tmr 1] 0} _cmd] || $_cmd ne "again:scrabble"} { continue }
	set _c [string tolower [lindex [lindex $_tmr 1] 1]]
	if {[info exists _live($_c)]} {
		catch {killutimer [lindex $_tmr 2]}
	} else {
		set _live($_c) 1
	}
}
foreach _k [array names scrabble "*:run"] {
	set _c [string range $_k 0 end-4]
	if {![info exists _live([string tolower $_c])]} { scrabble:stop $_c }
}
scrabble:top3:flush
unset -nocomplain _tmr _cmd _c _k _live

putlog "Black Scrabble 1.2.2 By BLaCkShaDoW Loaded (+ $scrabble(helptrigger))"
