# textcheck.tcl 1.2 - warns about scam, exploit and mass-highlight lines in a channel
#
# Forked from a script by r1ck of DALnet.
#
# For Eggdrop 1.9 or newer with Tcl 8.6. It uses no network and needs no key.
# It looks at the text only. For links use linkcheck.tcl, for floods antiflood.tcl;
# all three work side by side.
#
# INSTALL
#   1. Copy this file to the bot's scripts/ folder.
#   2. Add this line to the bot's config, after the other scripts:
#          source scripts/textcheck.tcl
#   3. In the partyline:   .rehash
#                          .chanset #yourchannel +textcheck
#   Load it in ONE bot per channel, otherwise every bot answers.
#
# WHAT IT FINDS
#   Scam      fake prizes, "double your crypto", requests for a wallet's recovery
#             words or a password, free Nitro and the like
#   Exploit   lines that crash old routers or IRC programs, or trick people into
#             pasting a harmful command
#   Highlight one line that calls many people in the channel
#   Hidden    characters that show the text in another order than it really is
#
# It only knows these patterns. New tricks get past it, and it can be wrong, so
# it only warns unless you switch kicking on.

if {[catch {package require Tcl 8.6} textcheck_err]} {
	putlog "textcheck: NOT loaded, $textcheck_err"
	return
}

namespace eval ::textcheck {
	variable cfg

	# ------------------------------------------------------------- settings --

	# Which checks to use, 1 = on, 0 = off.
	set cfg(scam) 1
	set cfg(exploit) 1
	set cfg(highlight) 1
	set cfg(hidden) 1

	# So many different people of the channel in one line is a mass highlight.
	set cfg(max_nicks) 6

	# Also kick for these kinds, for example {exploit highlight}. Empty = only warn.
	# The bot needs op. It never bans.
	set cfg(kick) {}

	# Don't check channel operators, half-operators and voiced people.
	set cfg(skip_ops) 1
	set cfg(skip_voices) 0

	# Never check these nicks (wildcards are fine). Users with +b, +o, +m or +n
	# in the bot are always skipped. A nick can be taken by anybody, a user with
	# +b can't, so prefer .adduser for other bots.
	set cfg(skip_nicks) {}

	# Warnings per channel and minute. The log gets every one.
	set cfg(max_per_minute) 4

	# ---------------------------------------------------- end of settings ----

	variable version 1.2

	# Compared with the line in small letters, with look-alike letters replaced.
	variable scam
	set scam {
		{\m(your|ur|the|ya) (wallet'?s? )?((12|24).?words? )?((seed|recovery|secret|backup) (phrase|words)|private key)}
			{\m(enter|send|share|give|dm|submit|import|paste|verify|validate|type|tell)\M}
			"asks for a wallet's recovery words or key. Nobody honest needs them"
		{(double|triple|multiply) (your|ur|my) (btc|bitcoins?|eth|ethereum|crypto|coins?|money|usdt|sol|investment)\M}
			{}
			"promises to multiply your money"
		{\m(btc|bitcoins?|eth|ethereum|crypto|usdt|sol|token|doge|xrp)\M.*\m(giveaway|airdrop)\M|\m(giveaway|airdrop)\M.*\m(btc|bitcoins?|eth|ethereum|crypto|usdt|sol|token|doge|xrp)\M}
			{\m(claim|connect|send|free|join|hurry|now|click)\M}
			"looks like a fake crypto giveaway"
		{\mfree (discord )?nitro\M|\mfree (robux|v-?bucks|steam gift ?cards?)\M}
			{https?:|www\.|\m(claim|click|get|dm|here|join)\M}
			"looks like a fake gift"
		{\m(you|u)( have|ve|'ve)? (just )?(won|been (selected|chosen))\M}
			{\m(claim|prize|gift|reward|iphone|\$ ?\d+|click)}
			"looks like a fake prize"
		{\m(guaranteed|risk.?free)\M.*\m(profits?|returns?|income)\M|\mearn\M.{0,20}(\$|usd|eur).{0,12}\m(a|per|every|each|/) ?(day|daily|hour|week)\M}
			{\m(dm|message|msg|pm|whatsapp|telegram|contact|join|invest|click|https?)\M}
			"promises easy money"
		{\m(dm|send|msg|pm|message|give|tell|need|verify|confirm|enter)\M.{0,25}\m(your|ur) (nickserv |account |irc |email )?(password|passwd|2fa code|login code|card number|cvv)\M}
			{}
			"asks for a password or code"
		{\m(whatsapp|telegram)\M.{0,30}\+?\d[\d ()-]{7,}}
			{\m(invest|trading|trader|profit|loan|crypto|bitcoin|forex|hack|recover(y|ed)?|hire)}
			"looks like an investment or recovery scam"
	}

	# A line that warns about a scam is no scam. Only real warnings count: before,
	# any "scam", "don't" or "never" let a line through, so "send me your seed
	# phrase, no scam" or "don't miss it: free nitro" got past.
	variable warning {\m(never|don'?t|do not|dont)\M.{0,20}\m(share|give|send|enter|type|paste|click|trust|tell|open|fall|run|reply)\M|\mbeware\M|\m(watch out|scam alert)\M|\m(nobody|no one|no-one)\M.{0,25}\m(will|should|needs?|asks?|legit)\M|\m(is|are|it'?s|that'?s|thats|looks like|probably|obviously|classic) (a |an |just )?(scam|scammer|fake|phishing)}

	# Compared with the line without colours, capitals ignored.
	variable exploit
	set exploit {
		{\m(start|stop)keylogger\M}
			"holds a word that makes old security programs cut the connection"
		{\x01?\mDCC\s+(SEND|RESUME|ACCEPT)\s+(?:\"[^\"]{100,}|\S{100,}|\"?\S*\"?\s+0\s+0\s+0\M)}
			"is a broken file offer that crashes old routers"
		{\$(decode|readini|findfile)\s*\(.*(\.?(run|write|exec|load|timer|dll)\M|\|)|(^|\s)//?\.?(write|run|exec|load|dll|remove|unload)\s+\S*\s*.*\$(decode|mircdir|nopath|chr)\M|^\s*(type|paste|try|do)?:?\s*//\.?(write|run|exec|load|dll|remove|timer)\M}
			"is a command that can take over your IRC program. Don't paste it"
		{\m(curl|wget|fetch)\M[^|;&]*\|\s*(sudo\s+)?(ba|z|k|da|c|fi)?sh\M|\m(ba|z)?sh\s+(-c\s+[\"']?\$|<)\(\s*(curl|wget)}
			"runs a program straight from the internet. Read it before you use it"
		{\mrm\s+(-{1,2}[a-z-]+\s+)+(--\s+)?[\"']?(/|~|\$HOME)/?\*?[\"']?(\s|;|&|$)|:\(\)\s*\{\s*:\s*\|\s*:\s*&\s*\}|\mdd\s.*\mof=/dev/(sd|nvme|vd|hd|mmcblk)|\mmkfs(\.\w+)?\s+(-\S+\s+)*/dev/|>\s*/dev/(sd|nvme|vd|hd)[a-z0-9]}
			"holds a command that destroys files or hangs the computer. Don't paste it"
		{\mpowershell(\.exe)?\M.*(-e(nc|ncodedcommand|c)?\s+[A-Za-z0-9+/=]{16,}|\m(iex|invoke-expression|downloadstring)\M)|\m(iex|invoke-expression)\M\s*\(?.*\m(iwr|irm|invoke-webrequest|downloadstring)\M|\m(irm|iwr)\M.*\|\s*iex\M|\mmshta(\.exe)?\s+(https?|javascript|vbscript):|\mcertutil\M.*-urlcache}
			"is a Windows command that downloads and runs something. Don't paste it"
	}

	variable rate
	if {![array exists rate]} {array set rate {}}
}

# Remove colours, bold and so on.
proc ::textcheck::strip_codes {s} {
	regsub -all {\x03(\d{1,2}(,\d{1,2})?)?} $s {} s
	regsub -all {\x04([0-9A-Fa-f]{6}(,[0-9A-Fa-f]{6})?)?} $s {} s
	regsub -all {[\x01\x02\x0f\x11\x16\x1d\x1e\x1f]} $s {} s
	return $s
}

# Small letters, no invisible characters, look-alike letters made plain. The
# letters are written as numbers: the file then works in every language setting.
proc ::textcheck::plain {s} {
	set out ""
	foreach c [split [string tolower $s] ""] {
		set n [scan $c %c]
		if {$n >= 0xff01 && $n <= 0xff5e} {
			append out [string tolower [format %c [expr {$n - 0xfee0}]]]
		} elseif {$n == 0xad || ($n >= 0x200b && $n <= 0x200f) || $n == 0x2060 || $n == 0xfeff} {
			# invisible
		} elseif {$n == 0xa0 || ($n >= 0x2000 && $n <= 0x200a) || $n == 0x3000} {
			append out " "
		} else {
			append out $c
		}
	}
	set s [string map [list \
		\u0430 a \u0435 e \u043e o \u0440 p \u0441 c \u0443 y \u0445 x \u0456 i \u0458 j \u0455 s \
		\u0501 d \u04bb h \u051b q \u051d w \u043a k \u043c m \u0442 t \u0432 b \u043d h \
		\u03b1 a \u03bf o \u03c1 p \u03bd v \u03b9 i \u03ba k \u03c4 t \u0131 i \u0261 g \
		\u2018 ' \u2019 ' \u0451 e \u00e0 a \u00e1 a \u00e4 a \u00e8 e \u00e9 e \u00eb e \
		\u00ec i \u00ed i \u00ef i \u00f2 o \u00f3 o \u00f6 o \u00f9 u \u00fa u \u00fc u] $out]
	regsub -all {\s+} $s { } s
	return $s
}

# Returns {kind reason}, or "" if the line looks fine.
proc ::textcheck::examine {text {nicks {}}} {
	variable cfg
	variable scam
	variable exploit
	variable warning
	set clean [strip_codes $text]
	if {$cfg(exploit)} {
		foreach {re why} $exploit {
			if {[regexp -nocase -- $re $clean]} {return [list exploit $why]}
		}
	}
	if {$cfg(hidden) && [regexp {[\u202a\u202b\u202d\u202e\u2066-\u2068]} $clean]} {
		# Arabic and Hebrew writers use these characters for good reasons. One such
		# letter is not enough: it would let anybody hide a line that way.
		if {[regexp -all {[\u0590-\u08ff]} $clean] < 3} {
			return [list hidden "hides characters that turn the text around, it isn't what it looks like"]
		}
	}
	set p [plain $clean]
	if {$cfg(scam) && ![regexp -- $warning $p]} {
		# fr33 -> free. The plain version is tried too: numbers are needed elsewhere.
		set leet [string map {0 o 1 i 3 e 4 a 5 s 7 t @ a} $p]
		foreach {re also why} $scam {
			foreach v [list $p $leet] {
				if {[regexp -- $re $v] && ($also eq "" || [regexp -- $also $v])} {return [list scam $why]}
			}
		}
	}
	# fewer words than max_nicks can't be a mass highlight
	if {$cfg(highlight) && [llength $nicks] && [llength [split $clean " ,;:!?"]] >= $cfg(max_nicks)} {
		set people [dict create]
		foreach n $nicks {dict set people [string tolower $n] 1}
		set hit [dict create]
		foreach w [split $clean " ,;:!?"] {
			set w [string tolower [string trimleft $w "@+%&~"]]
			if {$w ne "" && [dict exists $people $w]} {dict set hit $w 1}
		}
		if {[dict size $hit] >= $cfg(max_nicks)} {
			return [list highlight "calls [dict size $hit] people at once"]
		}
	}
	return ""
}

proc ::textcheck::skipped {nick hand chan} {
	variable cfg
	if {[isbotnick $nick] || [matchattr $hand b] || [matchattr $hand omn|omn $chan]} {return 1}
	if {$cfg(skip_ops) && ([isop $nick $chan] || [ishalfop $nick $chan])} {return 1}
	if {$cfg(skip_voices) && [isvoice $nick $chan]} {return 1}
	foreach m $cfg(skip_nicks) {
		if {[string match -nocase $m $nick]} {return 1}
	}
	return 0
}

# At most so many warnings per minute and channel.
proc ::textcheck::rate_ok {chan {max ""}} {
	variable cfg
	variable rate
	if {$max eq ""} {set max $cfg(max_per_minute)}
	set chan [string tolower $chan]
	set now [clock seconds]
	if {![info exists rate($chan)] || $now - [lindex $rate($chan) 0] >= 60} {set rate($chan) [list $now 0]}
	lassign $rate($chan) start n
	set rate($chan) [list $start [incr n]]
	return [expr {$n <= $max}]
}

proc ::textcheck::look {nick hand chan text} {
	variable cfg
	if {![validchan $chan] || ![channel get $chan textcheck] || [skipped $nick $hand $chan]} return
	set nicks {}
	if {$cfg(highlight) && [regexp -all {[^\s,;:!?]+} $text] >= $cfg(max_nicks)} {set nicks [chanlist $chan]}
	set found [examine $text $nicks]
	if {$found eq ""} return
	lassign $found kind why
	# the log gets the line, without control characters, at most 20 a minute per
	# channel, so that nobody can fill the disk with it
	if {[rate_ok log,$chan 20]} {
		putlog "textcheck: $chan $kind from $nick: [string range [regsub -all {[\x00-\x1f]} $text { }] 0 200]"
	}
	if {$kind in $cfg(kick) && [botisop $chan] && [onchan $nick $chan]} {
		putkick $chan $nick "That line $why."
	} elseif {[rate_ok $chan]} {
		puthelp "PRIVMSG $chan :Careful: the line from $nick $why."
	}
}

proc ::textcheck::on_text {nick uhost hand chan text} {
	if {[catch {look $nick $hand $chan $text} err]} {putlog "textcheck: $err"}
	return 0
}

# /me lines, and file offers sent to a whole channel
proc ::textcheck::on_ctcp {nick uhost hand dest keyword text} {
	if {[string index $dest 0] in {# & + !}} {
		if {$keyword ne "ACTION"} {set text "$keyword $text"}
		on_text $nick $uhost $hand $dest $text
	}
	return 0
}

proc ::textcheck::on_notice {nick uhost hand text dest} {
	# server notices have no nick
	if {$nick ne "" && [string index $dest 0] in {# & + !}} {on_text $nick $uhost $hand $dest $text}
	return 0
}

setudef flag textcheck
bind pubm - * ::textcheck::on_text
bind notc - * ::textcheck::on_notice
bind ctcp - ACTION ::textcheck::on_ctcp
bind ctcp - DCC ::textcheck::on_ctcp
putlog "textcheck.tcl $::textcheck::version loaded. Turn it on with: .chanset #channel +textcheck"
