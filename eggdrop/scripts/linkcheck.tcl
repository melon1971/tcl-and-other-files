# linkcheck.tcl 1.4 - checks links posted in a channel against malware blocklists
#
# Forked from a script by r1ck of DALnet.
#
# For Eggdrop 1.9 or newer with Tcl 8.6 and the Tcl "tls" package (Debian: tcl-tls).
#
# INSTALL
#   1. Copy this file to the bot's scripts/ folder.
#   2. Add this line to the bot's config, after the other scripts:
#          source scripts/linkcheck.tcl
#   3. In the partyline:   .rehash
#                          .chanset #yourchannel +linkcheck
#   Load it in ONE bot per channel, otherwise every bot answers.
#
# USE
#   Links are checked by themselves.
#   !linkcheck <link or domain>   checks one on request
#   !linkcheck                    shows which lists are in use
#   !linkhelp                     explains the commands
#
# TEST LINKS, harmless, each is on one list only
#   Quad9        http://isitblocked.org
#   Cloudflare   http://malware.testcategory.com
#   OpenPhish    https://example.com/test-openphish
#   URLhaus      https://example.com/test-urlhaus
#   ThreatFox    https://example.com/test-threatfox
#
# WHAT IT CHECKS
#   Quad9        is the domain blocked as malicious? (encrypted DNS question)
#   Cloudflare   the same, with their malware filter 1.1.1.2
#   OpenPhish    free list of phishing pages, downloaded every 12 hours
#   URLhaus      list of malware links            \ both are off until you add
#   ThreatFox    list of malware links and domains / one free key, see below
#   The link itself: fake names, "@" tricks, bare IP numbers, odd ports,
#   program downloads and short links
#
# WHAT IT DOES NOT DO
#   It never opens the site behind a link and never scans files. For a short link
#   it asks only the short-link service (bit.ly and so on) where the link leads. "Not on the blocklists" is not a promise that a link is safe:
#   new malware is on no list yet, and good file hosts can carry bad files.
#
# PRIVACY
#   Quad9 and Cloudflare see the domain of each link, not the full link and not
#   who posted it. The downloaded lists are compared on this computer. A short-link
#   service sees the bot's IP number and may count a click.

# saved data lives in <eggdrop>/data, see datadir.tcl
source [file join [file dirname [file normalize [info script]]] datadir.tcl]
if {[catch {package require Tcl 8.6} linkcheck_err] || [catch {package require tls 1.7} linkcheck_err]} {
	putlog "linkcheck: NOT loaded, $linkcheck_err (Debian: sudo apt install tcl-tls)"
	return
}

namespace eval ::linkcheck {
	variable cfg

	# ------------------------------------------------------------- settings --

	# Answer for links that look fine, too? 0 = only speak up about bad ones.
	set cfg(announce_clean) 0

	# Say nothing more about the same harmless domain for this many seconds.
	set cfg(quiet_time) 600

	# Ask short-link services where their links lead, and check that address?
	set cfg(follow_short) 1

	# Check names without http:// or www., too, such as badsite.com?
	set cfg(bare_names) 1

	# Links checked per line, and lines with links answered per channel/minute.
	set cfg(max_links) 3
	set cfg(max_per_minute) 8

	# Where !linkhelp answers: channel, msg or notice (the last two are private),
	# and how many seconds to wait before showing it again in the same channel.
	set cfg(help_output) notice
	set cfg(help_cooldown) 15

	# Write bad domains as evil[.]com, so that nobody can click on them? 1 = yes.
	set cfg(brackets) 0

	# Never react to these nicks, e.g. another link bot. Wildcards are fine.
	# Users with the bot flag (+b) are always skipped.
	set cfg(skip_nicks) {}

	# Never check these domains and what is below them.
	set cfg(skip_domains) {}

	# Which services to use, 1 = on, 0 = off.
	set cfg(quad9) 1
	set cfg(cloudflare) 1

	# Their free list. Using it means you accept https://openphish.com/terms.html
	set cfg(openphish) 1

	# URLhaus and ThreatFox share one free key from https://auth.abuse.ch/ . Put
	# only the key in this file (in the bot's folder) and run:
	#     chmod 600 linkcheck.key
	# Without that file both stay off and everything else still works.
	set cfg(abuse_keyfile) [file join [::datadir::dir linkcheck linkcheck.key] linkcheck.key]
	set cfg(urlhaus) 1
	set cfg(threatfox) 1

	# Seconds to wait for an answer.
	set cfg(timeout) 8

	# Folder with the certificates your system trusts.
	set cfg(cadir) "/etc/ssl/certs"

	# ---------------------------------------------------- end of settings ----

	variable version 1.4

	# Limits for the downloaded lists: download size, unpacked size, entries.
	variable max_download 30000000
	variable max_unpacked 80000000
	variable max_entries 250000

	# name -> {address certificate-name}
	variable servers
	array set servers {
		quad9      {Quad9      9.9.9.9 dns.quad9.net}
		cloudflare {Cloudflare 1.1.1.2 security.cloudflare-dns.com}
	}
	variable labels
	array set labels {quad9 Quad9 cloudflare Cloudflare}

	variable short_links {bit.ly tinyurl.com t.co goo.gl is.gd v.gd ow.ly buff.ly
		cutt.ly rb.gy shorturl.at tiny.cc rebrand.ly t.ly s.id choto.co bl.ink
		lnkd.in adf.ly soo.gd qr.ae clck.ru}

	# Names without http:// are only checked with one of these endings ...
	variable endings {com net org info biz ru su xyz top io co cc tv online site
		website shop store club live app dev pro vip win icu click link space fun
		tech cloud cyou sbs cfd bond lol buzz monster rest quest host press today
		world life support help email cn uk de nl fr eu ca au br pl es ua ir tk ml
		ga cf gq pw ws gg}
	# ... and with one of these only if a path follows, as in badsite.zip/login.
	# They are also file types or ordinary words.
	variable path_endings {zip mov md sh py pl rs ps in it is to me us at be no so
		am my do ly gl gd gs st im id cz ch se fi dk gr pt ro hu tr mx ar cl jp kr
		tw hk vn th sg nz za}

	# Many unrelated people share these, so one bad page says nothing about the rest.
	variable shared_hosts {github.com raw.githubusercontent.com gitlab.com
		bitbucket.org drive.google.com docs.google.com sites.google.com
		storage.googleapis.com forms.gle dropbox.com www.dropbox.com
		onedrive.live.com 1drv.ms cdn.discordapp.com media.discordapp.net
		discord.com files.catbox.moe catbox.moe litter.catbox.moe pastebin.com
		mega.nz mediafire.com www.mediafire.com archive.org imgur.com i.imgur.com
		t.me telegra.ph ipfs.io www.google.com google.com medium.com}

	variable programs {exe scr com bat cmd msi msix pif vbs vbe js jse wsf hta ps1
		lnk jar apk iso img dll reg cpl appimage deb rpm run sh dmg pkg}

	# name -> its real domains
	variable brands
	array set brands {
		paypal    {paypal.com paypal.me}
		google    {google.com}
		microsoft {microsoft.com}
		facebook  {facebook.com}
		instagram {instagram.com}
		whatsapp  {whatsapp.com}
		amazon    {amazon.com}
		netflix   {netflix.com}
		github    {github.com}
		discord   {discord.com discord.gg}
		steamcommunity {steamcommunity.com}
		steampowered   {steampowered.com}
		roblox    {roblox.com}
		twitter   {twitter.com}
		telegram  {telegram.org}
		coinbase  {coinbase.com}
		binance   {binance.com}
		metamask  {metamask.io}
		wellsfargo {wellsfargo.com}
		youtube   {youtube.com}
		linkedin  {linkedin.com}
		dropbox   {dropbox.com}
	}

	# These survive a rehash.
	foreach v {cache said rate lists jobs feed_time waiting help_time reading leads} {
		variable $v
		if {![array exists $v]} {array set $v {}}
	}
	variable feed_timer
	variable jobnum
	if {![info exists jobnum]} {set jobnum 0}
}

# ------------------------------------------------------------ reading links --

# Remove colours, bold and so on.
proc ::linkcheck::strip_codes {s} {
	regsub -all {\x03(\d{1,2}(,\d{1,2})?)?} $s {} s
	regsub -all {\x04([0-9A-Fa-f]{6}(,[0-9A-Fa-f]{6})?)?} $s {} s
	regsub -all {[\x01\x02\x0f\x11\x16\x1d\x1e\x1f]} $s {} s
	return $s
}

proc ::linkcheck::find_links {text} {
	set text [strip_codes $text]
	set out {}
	foreach l [regexp -all -inline -nocase {(?:\mhttps?:[/\\]{2,}|\mwww\.)[^\s<>"\x00-\x20]+} $text] {
		# punctuation after a link belongs to the sentence
		set l [string trimright $l {.,;:!?'*|}]
		if {[string first ( $l] < 0} {set l [string trimright $l )]}
		if {$l ni $out} {lappend out $l}
	}
	variable cfg
	if {$cfg(bare_names)} {
		regsub -all -nocase {(?:\mhttps?:[/\\]{2,}|\mwww\.)[^\s<>"\x00-\x20]+} $text { } text
		foreach l [bare_names $text] {
			if {"http://$l" ni $out && "https://$l" ni $out} {lappend out http://$l}
		}
	}
	return $out
}

# Names such as badsite.com or badsite.com/login in ordinary text
proc ::linkcheck::bare_names {text} {
	variable endings
	variable path_endings
	set out {}
	foreach w [regexp -all -inline {[^\s<>"]+} $text] {
		set w [string trimleft $w {([\{'*_~`}]
		set w [string trimright $w {.,;:!?'*|_~`\}]}]
		if {[string first ( $w] < 0} {set w [string trimright $w )]}
		# mail addresses and hostmasks have an @, which does not match here
		if {![regexp {^((?:[[:alnum:]](?:[[:alnum:]-]*[[:alnum:]])?\.)+([[:alpha:]]{2,}))(:\d+)?([/?#].*)?$} $w -> host end port path]} continue
		set end [string tolower $end]
		if {$end ni $endings && ($end ni $path_endings || [string length $path] < 2)} continue
		# irc.example.net:6667 is no web address, only the name is of interest
		if {$port ni {{} :80 :443 :8080 :8443} && $path eq ""} {set port ""}
		if {"$host$port$path" ni $out} {lappend out $host$port$path}
	}
	return $out
}

# RFC 3492. Both return "" if the input makes no sense.
proc ::linkcheck::puny_adapt {delta n first} {
	set delta [expr {$first ? $delta / 700 : $delta / 2}]
	incr delta [expr {$delta / $n}]
	set k 0
	while {$delta > 455} {set delta [expr {$delta / 35}]; incr k 36}
	return [expr {$k + 36 * $delta / ($delta + 38)}]
}

proc ::linkcheck::puny_encode {label} {
	set digits abcdefghijklmnopqrstuvwxyz0123456789
	set cps {}
	set out ""
	foreach c [split $label ""] {
		set cp [scan $c %c]
		lappend cps $cp
		if {$cp < 128} {append out $c}
	}
	set basic [string length $out]
	set done $basic
	if {$basic} {append out -}
	set n 128
	set delta 0
	set bias 72
	while {$done < [llength $cps]} {
		set m 0x7fffffff
		foreach cp $cps {if {$cp >= $n && $cp < $m} {set m $cp}}
		incr delta [expr {($m - $n) * ($done + 1)}]
		set n $m
		foreach cp $cps {
			if {$cp < $n} {incr delta}
			if {$cp != $n} continue
			set q $delta
			for {set k 36} {1} {incr k 36} {
				set t [expr {$k <= $bias ? 1 : ($k >= $bias + 26 ? 26 : $k - $bias)}]
				if {$q < $t} break
				append out [string index $digits [expr {$t + ($q - $t) % (36 - $t)}]]
				set q [expr {($q - $t) / (36 - $t)}]
			}
			append out [string index $digits $q]
			set bias [puny_adapt $delta [expr {$done + 1}] [expr {$done == $basic}]]
			set delta 0
			incr done
		}
		incr delta
		incr n
	}
	return $out
}

proc ::linkcheck::puny_decode {s} {
	set digits abcdefghijklmnopqrstuvwxyz0123456789
	set out {}
	set p [string last - $s]
	if {$p > 0} {
		set out [split [string range $s 0 $p-1] ""]
		set s [string range $s $p+1 end]
	}
	set n 128
	set i 0
	set bias 72
	set pos 0
	while {$pos < [string length $s]} {
		set old $i
		set w 1
		for {set k 36} {1} {incr k 36} {
			set d [string first [string index $s $pos] $digits]
			if {$pos >= [string length $s] || $d < 0} {return ""}
			incr pos
			incr i [expr {$d * $w}]
			set t [expr {$k <= $bias ? 1 : ($k >= $bias + 26 ? 26 : $k - $bias)}]
			if {$d < $t} break
			set w [expr {$w * (36 - $t)}]
		}
		set len [expr {[llength $out] + 1}]
		set bias [puny_adapt [expr {$i - $old}] $len [expr {$old == 0}]]
		incr n [expr {$i / $len}]
		set i [expr {$i % $len}]
		# Tcl 8.6 only knows characters up to FFFF
		if {$n > 0xffff || ($n >= 0xd800 && $n < 0xe000)} {return ""}
		set out [linsert $out $i [format %c $n]]
		incr i
	}
	return [join $out ""]
}

# Turn %41 into A. Anything that is not valid stays as it is.
proc ::linkcheck::percent_decode {s} {
	set bytes ""
	set s [encoding convertto utf-8 $s]
	for {set i 0} {$i < [string length $s]} {incr i} {
		set c [string index $s $i]
		if {$c eq "%" && [regexp {^[0-9A-Fa-f]{2}$} [string range $s $i+1 $i+2]]} {
			append bytes [binary format H2 [string range $s $i+1 $i+2]]
			incr i 2
		} else {
			append bytes $c
		}
	}
	return [encoding convertfrom utf-8 $bytes]
}

# The host the way a browser sees it, in plain ASCII. "" if it isn't valid.
proc ::linkcheck::clean_host {host} {
	set host [percent_decode $host]
	set out ""
	foreach c [split $host ""] {
		set cp [scan $c %c]
		if {$cp >= 0xff01 && $cp <= 0xff5e} {
			append out [format %c [expr {$cp - 0xfee0}]]	;# full-width letters
		} elseif {$cp == 0x3002 || $cp == 0xff61} {
			append out .
		} elseif {$cp == 0xad || ($cp >= 0x200b && $cp <= 0x200f) || $cp == 0x2060 || $cp == 0xfeff} {
			# invisible, browsers drop these
		} else {
			append out $c
		}
	}
	set labels {}
	foreach l [split [string trimright [string tolower $out] .] .] {
		if {[string length $l] > 63} {return ""}
		if {![string is ascii $l]} {set l xn--[puny_encode $l]}
		if {![regexp {^[a-z0-9_-]{1,63}$} $l]} {return ""}
		lappend labels $l
	}
	set host [join $labels .]
	if {[string length $host] > 253} {return ""}
	return $host
}

# Split a link. Returns a dict: kind (domain, ip, local, bad), host, port, path,
# login (there was an "@" in front of the host).
proc ::linkcheck::parse_link {link} {
	set r [dict create kind bad host "" port "" path "" login 0]
	regsub -nocase {^https?:[/\\]+} $link {} rest
	if {![regexp {^([^/\\?#]*)(.*)$} $rest -> auth path]} {return $r}
	dict set r path $path
	set at [string last @ $auth]
	if {$at >= 0} {
		dict set r login 1
		set auth [string range $auth $at+1 end]
	}
	if {[regexp {^\[([0-9A-Fa-f:.]+)\](?::(\d*))?$} $auth -> ip port]} {
		set ip [string tolower $ip]
		dict set r host $ip
		dict set r port $port
		dict set r kind [expr {[regexp {^(::1?$|f[cd]|fe[89ab])} $ip] ? "local" : "ip"}]
		return $r
	}
	if {[regexp {^(.*):(\d*)$} $auth -> auth port]} {dict set r port $port}
	set auth [string trimright $auth ",;:!'\")\]\}"]
	set host [clean_host $auth]
	dict set r host $host
	if {$host eq ""} {return $r}
	# browsers also read 2130706433, 0x7f.1 and 017700000001 as an IP number
	set last [lindex [split $host .] end]
	if {[regexp {^(\d+|0x[0-9a-f]*)$} $last]} {
		set ip [ipv4 $host]
		if {$ip eq ""} {
			dict set r kind bad
		} else {
			dict set r host $ip
			dict set r kind [expr {[regexp {^(0|10|127|192\.168|169\.254|172\.(1[6-9]|2\d|3[01])|100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])|22[4-9]|2[3-5]\d)\.} $ip] ? "local" : "ip"}]
		}
	} elseif {[string first . $host] < 0 || $last in {local localhost lan internal home arpa test example invalid onion}} {
		dict set r kind local
	} else {
		dict set r kind domain
	}
	return $r
}

# 1 to 4 parts, each decimal, 0x hex or 0 octal, the last one fills the rest.
# Returns a.b.c.d, or "" if a browser would not take it as an IP number.
proc ::linkcheck::ipv4 {host} {
	set parts [split $host .]
	if {[llength $parts] > 4} {return ""}
	set nums {}
	foreach x $parts {
		if {[regexp {^0x([0-9a-f]*)$} $x -> h]} {
			if {[string length [string trimleft $h 0]] > 8} {return ""}
			set n [expr {$h eq "" ? 0 : [scan $h %llx]}]
		} elseif {[regexp {^0[0-7]+$} $x]} {
			if {[string length [string trimleft $x 0]] > 11} {return ""}
			set n [scan $x %llo]
		} elseif {[regexp {^0\d} $x]} {
			# 08 and 09 are no valid octal number, browsers refuse them
			return ""
		} elseif {[regexp {^\d+$} $x]} {
			if {[string length [string trimleft $x 0]] > 10} {return ""}
			set n [scan $x %lld]
		} else {
			return ""
		}
		lappend nums $n
	}
	set last [lindex $nums end]
	set lead [lrange $nums 0 end-1]
	foreach n $lead {if {$n > 255} {return ""}}
	if {$last >= 1 << (8 * (5 - [llength $nums]))} {return ""}
	set v 0
	foreach n $lead {set v [expr {($v << 8) | $n}]}
	set v [expr {($v << (8 * (5 - [llength $nums]))) | $last}]
	return [join [list [expr {$v >> 24 & 255}] [expr {$v >> 16 & 255}] [expr {$v >> 8 & 255}] [expr {$v & 255}]] .]
}

proc ::linkcheck::in_domains {host domains} {
	foreach d $domains {
		set d [string tolower $d]
		if {$host eq $d || [string match *.$d $host]} {return 1}
	}
	return 0
}

# What a name looks like to a quick reader.
proc ::linkcheck::skeleton {s} {
	return [string map [list \
		\u0430 a \u0435 e \u043e o \u0440 p \u0441 c \u0443 y \u0445 x \u0456 i \u0458 j \u0455 s \
		\u0501 d \u04bb h \u051b q \u051d w \u043a k \u043c m \u0442 t \u0432 b \u043d h \u0433 r \
		\u03b1 a \u03bf o \u03c1 p \u03bd v \u03b9 i \u03ba k \u03c4 t \u03c5 u \u0261 g \u0131 i \
		\u00e0 a \u00e1 a \u00e2 a \u00e4 a \u00e5 a \u0101 a \u1ea1 a \u00e7 c \u00e8 e \u00e9 e \
		\u00ea e \u00eb e \u0117 e \u1eb9 e \u00ec i \u00ed i \u00ee i \u00ef i \u00f1 n \u00f2 o \
		\u00f3 o \u00f4 o \u00f6 o \u1ecd o \u00f9 u \u00fa u \u00fb u \u00fc u \u00fd y \u0142 l \
		rn m vv w 0 o 1 l 3 e 5 s] $s]
}

# Checks that need no network. Returns a list of reasons to be careful.
proc ::linkcheck::offline {p} {
	variable short_links
	variable programs
	variable brands
	set why {}
	set host [dict get $p host]
	set path [dict get $p path]
	if {[dict get $p login]} {
		lappend why "the text before the \"@\" is a trick, it really goes to [defang $host]"
	}
	if {[dict get $p kind] eq "ip"} {
		lappend why "it uses a bare IP number instead of a name"
	} else {
		set fake ""
		set mixed 0
		foreach label [split $host .] {
			set shown $label
			if {[string match xn--* $label]} {
				set shown [puny_decode [string range $label 4 end]]
				if {[regexp {[a-z]} $shown] && [regexp {[\u0370-\u03ff\u0400-\u052f]} $shown]} {set mixed 1}
			}
			foreach b [array names brands] {
				if {[in_domains $host $brands($b)]} continue
				# l, I and 1 look alike, so compare them as the same letter
				set k [string map {l i} [skeleton $shown]]
				set bk [string map {l i} $b]
				if {$shown ne $b && $k eq $bk} {
					set fake $b
				} elseif {[string match *$bk* $k] && $shown ne $b &&
						[regexp {log-?in|sign-?in|secur|verif|account|support|update|wallet|unlock|billing|gift|nitro} $shown]} {
					set fake $b
				}
			}
		}
		foreach b [array names brands] {
			foreach d $brands($b) {
				if {![in_domains $host $brands($b)] && [string match *.$d.* .$host]} {set fake $b}
			}
		}
		if {$fake ne ""} {
			lappend why "it looks like $fake, but it isn't [lindex $brands($fake) 0]"
		} elseif {$mixed} {
			lappend why "the name mixes alphabets to look like something else"
		}
	}
	set port [dict get $p port]
	if {$port ne ""} {
		set port [string trimleft $port 0]
		if {$port eq ""} {set port 0}
	}
	if {$port ni {{} 80 443 8080 8443}} {
		lappend why "it uses the unusual port [string range $port 0 6]"
	}
	regsub {[?#].*$} $path {} file
	set file [string trimright [string tolower [percent_decode $file]] { .}]
	if {[regexp {/[^/]*\.([a-z0-9]+)$} $file -> ext] && $ext in $programs} {
		lappend why "it downloads a program (.$ext)"
	}
	if {[in_domains $host $short_links] && [string length [string trim $path /]]} {
		lappend why "it's a short link, I can't see where it ends"
	}
	return $why
}

# evil.com -> evil[.]com if cfg(brackets) is on
proc ::linkcheck::defang {host} {
	variable cfg
	if {!$cfg(brackets)} {return $host}
	if {[string first : $host] >= 0} {return "\[$host\]"}
	set p [string last . $host]
	if {$p < 0} {return $host}
	return "[string range $host 0 $p-1]\[.\][string range $host $p+1 end]"
}

proc ::linkcheck::short_name {host} {
	if {[string length $host] <= 80} {return $host}
	return "...[string range $host end-76 end]"
}

# ------------------------------------------------------- downloaded lists --

# The same page can be written in several ways, make them equal.
# Returns {host port-and-path}, or "" for no public address.
proc ::linkcheck::list_key {link} {
	set p [parse_link $link]
	if {[dict get $p kind] ni {domain ip}} {return ""}
	regsub {#.*$} [dict get $p path] {} path
	if {$path eq ""} {set path /}
	set port [dict get $p port]
	if {$port in {{} 80 443}} {set port ""} else {set port :$port}
	return [list [dict get $p host] $port$path]
}

# lists($name,url) is a dict: host -> its listed pages, each followed by a
# newline. One entry per host instead of one per link and one per host halves
# the memory. lists($name,count) holds the number of links, and ThreatFox also
# has lists($name,domain), a dict used as a set.
# URLhaus has about 150000 lines and 35 MB. Reading them at once would stop the
# bot for seconds and cost a lot of memory (see MEMORY below), so this reads
# 64 KB at a time and calls list_loaded at the end.
# The old list is dropped first. Keeping it until the new one is complete would
# double the memory for good, for a gap of some seconds once an hour in which
# only this one list is not asked.
proc ::linkcheck::read_list {name data} {
	variable reading
	variable lists
	if {[info exists reading($name,timer)]} {after cancel $reading($name,timer)}
	array unset reading $name,*
	array unset lists $name,*
	set reading($name,data) $data
	set reading($name,url) [dict create]
	set reading($name,count) 0
	if {$name eq "ThreatFox"} {set reading($name,domain) [dict create]}
	read_slice $name 0
}

proc ::linkcheck::read_slice {name pos} {
	variable reading
	variable lists
	variable max_entries
	if {![info exists reading($name,data)]} return
	unset -nocomplain reading($name,timer)
	set size [string length $reading($name,data)]
	set piece [string range $reading($name,data) $pos [expr {$pos + 65535}]]
	set len [string length $piece]
	if {$pos + $len < $size} {
		# stop after the last whole line, or the last whole ThreatFox entry
		set cut [string last [expr {$name eq "ThreatFox" ? "\}" : "\n"}] $piece]
		if {$cut >= 0} {
			set len [expr {$cut + 1}]
			set piece [string range $piece 0 $cut]
		} else {
			# 64 KB without an end, that is no list of links
			set piece ""
		}
	}
	incr pos $len
	if {[catch {
		set text [encoding convertfrom utf-8 $piece]
		if {$name eq "ThreatFox"} {read_threatfox $text} else {read_lines $name $text}
	} err]} {putlog "linkcheck: $name list: [hide_key $err]"}
	set n [reading_size $name]
	if {$pos < $size && $n < $max_entries} {
		set reading($name,timer) [after 10 [list ::linkcheck::read_slice $name $pos]]
		return
	}
	if {$n} {
		array unset lists $name,*
		foreach k {url count domain} {
			if {[info exists reading($name,$k)]} {set lists($name,$k) $reading($name,$k)}
		}
	}
	array unset reading $name,*
	list_loaded $name $n
}

proc ::linkcheck::reading_size {name} {
	variable reading
	set n $reading($name,count)
	if {[info exists reading($name,domain)]} {incr n [dict size $reading($name,domain)]}
	return $n
}

# Add one link to the list being read
proc ::linkcheck::add_link {name link} {
	variable reading
	if {[catch {list_key $link} key] || $key eq ""} return
	lassign $key host page
	# the lists hold each link once, so no time is spent on looking for doubles
	dict append reading($name,url) $host $page\n
	incr reading($name,count)
}

proc ::linkcheck::read_lines {name text} {
	foreach line [split $text \n] {
		if {[string index $line 0] eq "#"} continue
		# a plain link, or the first quoted link of a CSV line
		if {![regexp {^\s*(https?://\S+)\s*$} $line -> link] &&
			![regexp {"(https?://[^"]+)"} $line -> link]} continue
		add_link $name $link
	}
}

# One harmless link per downloaded list, so that each can be tried by itself:
# https://example.com/test-openphish, /test-urlhaus and /test-threatfox
proc ::linkcheck::add_test_link {name} {
	variable lists
	set page /test-[string tolower $name]
	if {![dict exists $lists($name,url) example.com] ||
		[string first \n$page\n \n[dict get $lists($name,url) example.com]] < 0} {
		dict append lists($name,url) example.com $page\n
	}
}

proc ::linkcheck::list_loaded {name n} {
	variable feed_time
	if {$n} {
		add_test_link $name
		set feed_time($name) [clock seconds]
		putlog "linkcheck: $name list loaded, $n entries"
	} else {
		putlog "linkcheck: can't get the $name list: the list is empty"
	}
}

# ThreatFox answers in JSON. Only web addresses are of use here, it also has
# file hashes and so on. Gets whole entries {...}, see read_slice.
proc ::linkcheck::read_threatfox {text} {
	variable reading
	foreach {- ioc type} [regexp -all -inline {"ioc":\s*"((?:[^"\\]|\\.)*)"[^\}]*"ioc_type":\s*"([a-z0-9:_]+)"} $text] {
		set ioc [string map {\\/ /} $ioc]
		switch -- $type {
			url {add_link ThreatFox $ioc}
			domain {
				if {[catch {clean_host $ioc} h]} continue
				if {[string first . $h] > 0} {dict set reading(ThreatFox,domain) $h 1}
			}
			ip:port {
				if {[regexp {^(\d{1,3}(?:\.\d{1,3}){3}):\d+$} $ioc -> ip]} {dict set reading(ThreatFox,domain) $ip 1}
			}
		}
	}
}

proc ::linkcheck::list_size {name} {
	variable lists
	set n $lists($name,count)
	if {[info exists lists($name,domain)]} {incr n [dict size $lists($name,domain)]}
	return $n
}

# Returns "", page (this very link is listed) or site (another page there is)
proc ::linkcheck::in_list {name link host} {
	variable lists
	variable shared_hosts
	variable short_links
	if {![info exists lists($name,url)]} {return ""}
	set key [list_key $link]
	if {$key ne ""} {
		lassign $key h page
		if {[dict exists $lists($name,url) $h] &&
			[string first \n$page\n \n[dict get $lists($name,url) $h]] >= 0} {return page}
	}
	if {[info exists lists($name,domain)] && $host ni $shared_hosts} {
		# a listed domain covers everything below it
		set h $host
		while {1} {
			if {[dict exists $lists($name,domain) $h]} {return page}
			if {[regexp {^[\d.]+$} $h] || ![regexp {^[^.]+\.(.+\..+)$} $h -> h]} break
		}
	}
	if {$host ni $shared_hosts && ![in_domains $host $short_links] && [dict exists $lists($name,url) $host]} {return site}
	return ""
}

# Read a key from its own file, "" if there is none
proc ::linkcheck::read_key {file} {
	if {$file eq "" || ![file exists $file]} {return ""}
	if {![catch {file attributes $file -permissions} perm] && ([scan $perm %o] & 0o077)} {
		putlog "linkcheck: others can read $file, run: chmod 600 $file"
	}
	if {[catch {
		set f [open $file r]
		set key [string trim [read $f 300]]
		close $f
	}]} {
		putlog "linkcheck: can't read $file"
		return ""
	}
	if {![regexp {^[A-Za-z0-9_-]{16,128}$} $key]} {
		putlog "linkcheck: $file does not hold a valid key"
		return ""
	}
	return $key
}

# Open a checked TLS connection for the http package.
proc ::linkcheck::https_socket {args} {
	variable cfg
	set host [lindex $args end-1]
	return [::tls::socket -servername $host -require 1 -request 1 -cadir $cfg(cadir) \
		-ssl2 0 -ssl3 0 -tls1 0 -tls1.1 0 -command [list ::linkcheck::tls_event $host] {*}$args]
}

proc ::linkcheck::tls_event {host what chan args} {
	if {$what eq "verify"} {return [expr {[lindex $args 2] == 1}]}
	return 1
}

# Is this certificate made for that name?
proc ::linkcheck::cert_ok {sock name} {
	if {[catch {::tls::status $sock} st]} {return 0}
	set names {}
	if {[dict exists $st subjectAltName]} {
		foreach a [dict get $st subjectAltName] {
			if {[regexp -nocase {^DNS:(.+)$} $a -> a]} {lappend names $a}
		}
	} elseif {[dict exists $st subject] && [regexp -nocase {(?:^|[,/]\s*)CN\s*=\s*([^,/]+)} [dict get $st subject] -> cn]} {
		# older tls versions only give the subject
		lappend names [string trim $cn]
	}
	foreach a $names {
		set a [string tolower $a]
		if {$a eq $name} {return 1}
		if {[string match {\*.*} $a] && [string range $name [string first . $name] end] eq [string range $a 1 end]} {return 1}
	}
	return 0
}

proc ::linkcheck::feeds {} {
	variable cfg
	set l {}
	if {$cfg(openphish)} {
		lappend l OpenPhish raw.githubusercontent.com /openphish/public_feed/refs/heads/main/feed.txt {} {}
	}
	set key [read_key $cfg(abuse_keyfile)]
	if {$key ne "" && $cfg(urlhaus)} {
		lappend l URLhaus urlhaus-api.abuse.ch /v2/files/exports/$key/recent.csv {} {}
	}
	if {$key ne "" && $cfg(threatfox)} {
		# 7 days is the most they give out at once
		lappend l ThreatFox threatfox-api.abuse.ch /api/v1/ "Auth-Key: $key" {{"query": "get_iocs", "days": 7}}
	}
	return $l
}

proc ::linkcheck::refresh {} {
	variable feed_timer
	variable feed_time
	catch {after cancel $feed_timer}
	set feed_timer [after 1800000 ::linkcheck::refresh]
	# drop lists that were switched off
	variable lists
	set active {}
	foreach {name host path header body} [feeds] {
		lappend active $name
		set every [expr {$name eq "OpenPhish" ? 43200 : 3600}]
		if {[info exists feed_time($name)] && [clock seconds] - $feed_time($name) < $every - 60} continue
		# after an error, try again in half an hour
		set feed_time($name) [expr {[clock seconds] - $every + 1800}]
		if {[catch {fetch $name $host $path $header $body} err]} {
			putlog "linkcheck: can't get the $name list: [hide_key $err]"
		}
	}
	foreach k [array names lists] {
		if {[lindex [split $k ,] 0] ni $active} {unset lists($k)}
	}
}

proc ::linkcheck::hide_key {s} {
	regsub -all {exports/[^/\s]+} $s {exports/***} s
	return [string range [regsub -all {[\x00-\x1f]} $s { }] 0 200]
}

# The plain http package does not check the name in the certificate, so do the
# little HTTP we need here. The callback gets: error status-code body
# With headonly it stops after the headers and gives those instead of the body.
#
# MEMORY: a download is kept as raw bytes from start to end. Any string command
# on the whole of it (string first, regexp, split ...) makes Tcl 8.6 add a UTF-8
# and a 16-bit copy of it, three times the size, and Tcl never gives such
# memory back to the system. Only "string length" and "string range" are safe
# on the whole download; everything else works on pieces of at most 64 KB.
proc ::linkcheck::request {host path header body seconds callback {headonly 0}} {
	variable jobnum
	variable jobs
	set id f[incr jobnum]
	set s [https_socket -async $host 443]
	if {[catch {fconfigure $s -blocking 0 -translation binary -buffering none} err]} {
		catch {close $s}
		error $err
	}
	# The path can hold the key: it stays in here and never in an event script,
	# where an error message would show it.
	set jobs($id) [dict create sock $s data [binary format x0] callback $callback headonly $headonly \
		host $host path $path header $header body $body \
		timer [after [expr {$seconds * 1000}] [list ::linkcheck::request_done $id "no answer"]]]
	fileevent $s writable [list ::linkcheck::request_start $id]
}

# args: event scripts of an older version still running after a .rehash
proc ::linkcheck::request_start {id args} {
	variable jobs
	if {![info exists jobs($id)]} return
	set s [dict get $jobs($id) sock]
	set e [fconfigure $s -error]
	if {$e ne ""} {return [request_done $id $e]}
	if {[catch {::tls::handshake $s} done]} {
		if {[string match *unavailable* $done] || [lindex $::errorCode 1] eq "EAGAIN"} return
		return [request_done $id $done]
	}
	if {!$done} return
	set host [dict get $jobs($id) host]
	if {![cert_ok $s $host]} {return [request_done $id "wrong certificate"]}
	fileevent $s writable {}
	set path [dict get $jobs($id) path]
	set header [dict get $jobs($id) header]
	set body [dict get $jobs($id) body]
	# not needed any more, and the key should not stay in memory longer than needed
	dict set jobs($id) path ""
	dict set jobs($id) header ""
	dict set jobs($id) body ""
	if {[catch {
		set req "[expr {$body eq "" ? "GET" : "POST"}] $path HTTP/1.0\r\nHost: $host\r\nUser-Agent: eggdrop-linkcheck\r\nAccept-Encoding: gzip\r\nConnection: close\r\n"
		if {$header ne ""} {append req $header\r\n}
		if {$body ne ""} {append req "Content-Type: application/json\r\nContent-Length: [string length $body]\r\n"}
		puts -nonewline $s $req\r\n$body
		flush $s
	} e]} {return [request_done $id $e]}
	fileevent $s readable [list ::linkcheck::request_read $id]
}

# Where the headers end, -1 if not (yet) found. Looks at the first 64 KB only.
proc ::linkcheck::head_end {data} {
	return [string first \r\n\r\n [string range $data 0 65535]]
}

proc ::linkcheck::request_read {id} {
	variable jobs
	variable max_download
	if {![info exists jobs($id)]} return
	set s [dict get $jobs($id) sock]
	if {[catch {read $s 65536} d]} {return [request_done $id $d]}
	dict append jobs($id) data $d
	unset d
	set size [string length [dict get $jobs($id) data]]
	if {[dict get $jobs($id) headonly]} {
		if {[head_end [dict get $jobs($id) data]] >= 0} {return [request_done $id ""]}
		if {$size > 65536} {return [request_done $id "the answer is too big"]}
	}
	if {$size > $max_download} {return [request_done $id "the answer is too big"]}
	if {[eof $s]} {request_done $id ""}
}

proc ::linkcheck::request_done {id err} {
	variable jobs
	variable max_unpacked
	if {![info exists jobs($id)]} return
	set j $jobs($id)
	unset jobs($id)
	after cancel [dict get $j timer]
	catch {close [dict get $j sock]}
	set data [dict get $j data]
	dict unset j data
	set code 0
	set body ""
	if {$err eq ""} {
		set p [head_end $data]
		if {$p < 0} {
			set err "strange answer"
		} else {
			set head [string range $data 0 $p-1]
			set body [string range $data $p+4 end]
		}
		unset data
		if {$err ne ""} {
		} elseif {![regexp {^HTTP/1\.[01] (\d+)} $head -> code]} {
			set err "strange answer"
		} elseif {[dict get $j headonly]} {
			set body $head
		} elseif {[regexp -nocase {\ncontent-length:\s*(\d+)} $head -> len] && [string length $body] < $len} {
			set err "the answer was cut off"
		} elseif {[regexp -nocase {\ntransfer-encoding:\s*chunked} $head]} {
			set body [unchunk $body]
		}
		if {$err eq "" && ![dict get $j headonly] && [regexp -nocase {\ncontent-encoding:\s*(x-)?gzip} $head]} {
			# the last 4 bytes hold the unpacked size
			if {[binary scan [string range $body end-3 end] iu size] != 1 || $size > $max_unpacked} {
				set err "the answer is too big"
				set body ""
			} elseif {[catch {zlib gunzip $body} body]} {
				set err "can't unpack the answer"
				set body ""
			} elseif {[string length $body] > $max_unpacked} {
				set err "the answer is too big"
				set body ""
			}
		}
	} else {
		unset data
	}
	if {$err ne ""} {set body ""}
	if {[catch {{*}[dict get $j callback] $err $code $body} e]} {putlog "linkcheck: [hide_key $e]"}
}

proc ::linkcheck::fetch {name host path header body} {
	request $host $path $header $body 60 [list ::linkcheck::fetch_done $name]
}

proc ::linkcheck::fetch_done {name err code body} {
	variable cfg
	if {$err eq "" && $code == 200} {
		return [read_list $name $body]
	} elseif {$err eq ""} {
		set err "the server said $code"
		if {$code in {401 403} && $name ne "OpenPhish"} {append err ", check the key in $cfg(abuse_keyfile)"}
	}
	# the old list stays in use
	putlog "linkcheck: can't get the $name list: [hide_key $err]"
}

# Works on the raw bytes, see MEMORY above.
proc ::linkcheck::unchunk {b} {
	set out [binary format x0]
	set p 0
	set size [string length $b]
	while {$p < $size} {
		set line [string range $b $p [expr {$p + 80}]]
		set e [string first \r\n $line]
		if {$e < 0 || ![regexp {^([0-9A-Fa-f]{1,7})} $line -> n]} break
		scan $n %x n
		if {$n == 0} break
		set from [expr {$p + $e + 2}]
		append out [string range $b $from [expr {$from + $n - 1}]]
		set p [expr {$from + $n + 2}]
	}
	return $out
}

# -------------------------------------------------------------- short links --

# Can we ask the service where this link leads? Only services from the list, by
# their exact name, so nobody can make the bot contact another computer.
proc ::linkcheck::can_follow {p} {
	variable cfg
	variable short_links
	if {!$cfg(follow_short) || [dict get $p kind] ne "domain" || [dict get $p login]} {return 0}
	if {[regsub {^www\.} [dict get $p host] {}] ni $short_links} {return 0}
	if {[dict get $p port] ni {{} 80 443}} {return 0}
	return [expr {[string length [string trim [dict get $p path] /]] > 0}]
}

# The path the way it may stand in a request: no spaces, controls or UTF-8
proc ::linkcheck::request_path {path} {
	regsub {#.*$} $path {} path
	set path [string map {\\ /} $path]
	if {[string index $path 0] ne "/"} {set path /$path}
	set out ""
	foreach c [split [encoding convertto utf-8 $path] ""] {
		scan $c %c n
		if {$n < 33 || $n > 126} {append out [format %%%02X $n]} else {append out $c}
	}
	return $out
}

# Follow a short link for at most 3 steps. The callback gets the address it leads
# to ("" if the service didn't say) and the links passed on the way.
proc ::linkcheck::follow {link via callback} {
	variable leads
	variable jobs
	variable cfg
	set p [parse_link $link]
	if {![can_follow $p] || [llength $via] >= 3} {return [{*}$callback $link $via]}
	lappend via $link
	set path [request_path [dict get $p path]]
	set host [dict get $p host]
	if {[info exists leads($host$path)] && [clock seconds] < [lindex $leads($host$path) 0]} {
		return [follow [lindex $leads($host$path) 1] $via $callback]
	}
	if {[string length $path] > 1000 || [array size jobs] >= 30 ||
			[catch {request $host $path {} {} $cfg(timeout) [list ::linkcheck::followed $host$path $host $via $callback] 1} err]} {
		if {[info exists err]} {putlog "linkcheck: $host: [hide_key $err]"}
		{*}$callback "" $via
	}
}

proc ::linkcheck::followed {key host via callback err code head} {
	variable leads
	if {$err ne ""} {putlog "linkcheck: $host: [hide_key $err]"}
	if {$err ne "" || $code ni {301 302 303 307 308} ||
			![regexp -nocase {\nlocation:[ \t]*([^\r\n]+)} $head -> to]} {return [{*}$callback "" $via]}
	set to [string trim [encoding convertfrom utf-8 $to]]
	# an address on the service itself
	if {[regexp {^/[^/]} $to]} {set to https://$host$to}
	if {![regexp -nocase {^https?://[^\s\x00-\x20]+$} $to] || [string length $to] > 4000} {return [{*}$callback "" $via]}
	if {[array size leads] > 500} {array unset leads}
	set leads($key) [list [expr {[clock seconds] + 600}] $to]
	follow $to $via $callback
}

# ------------------------------------------------------------ DNS questions --

proc ::linkcheck::dns_question {id host} {
	set q [binary format SSSSSS $id 0x0100 1 0 0 0]
	foreach l [split $host .] {append q [binary format ca* [string length $l] $l]}
	append q [binary format cSS 0 1 1]
	return $q
}

# Skip a name, returns the position behind it or -1
proc ::linkcheck::dns_skip {m p} {
	while {[binary scan $m @${p}cu n] == 1} {
		if {$n == 0} {return [expr {$p + 1}]}
		if {$n >= 192} {return [expr {$p + 2}]}
		if {$n > 63} {return -1}
		incr p [expr {$n + 1}]
	}
	return -1
}

# Returns blocked, clean, missing (no such domain) or error
proc ::linkcheck::dns_verdict {server question m} {
	if {[binary scan $m SuSuSuSuSu id flags qd an ns] != 5} {return error}
	if {[string range $m 0 1] ne [string range $question 0 1]} {return error}
	if {!($flags & 0x8000) || $qd != 1} {return error}
	# it has to answer what we asked
	set qlen [string length $question]
	if {![string equal -nocase [string range $m 12 $qlen-1] [string range $question 12 end]]} {return error}
	set rcode [expr {$flags & 15}]
	if {$rcode == 3} {
		# Quad9: a blocked domain has no authority record, one that really
		# doesn't exist has one.
		if {$server eq "quad9" && $ns == 0} {return blocked}
		return missing
	}
	if {$rcode != 0} {return error}
	set p $qlen
	for {set i 0} {$i < $an} {incr i} {
		set p [dns_skip $m $p]
		if {$p < 0 || [binary scan $m @${p}SuSux4Su type class len] != 3} {return error}
		incr p 10
		# Cloudflare: blocked domains point to 0.0.0.0
		if {$type == 1 && $len == 4} {
			if {[binary scan $m @${p}Iu ip] != 1} {return error}
			if {$ip == 0 && $server eq "cloudflare"} {return blocked}
		}
		incr p $len
	}
	return clean
}

# Ask one server about a domain, callback gets the verdict appended.
proc ::linkcheck::ask {server host callback} {
	variable servers
	variable cfg
	variable jobs
	variable jobnum
	set id d[incr jobnum]
	lassign $servers($server) label ip name
	set q [dns_question [expr {int(rand() * 65536)}] $host]
	if {[catch {
		set s [::tls::socket -async -servername $name -require 1 -request 1 -cadir $cfg(cadir) \
			-ssl2 0 -ssl3 0 -tls1 0 -tls1.1 0 -command [list ::linkcheck::tls_event $name] $ip 853]
		fconfigure $s -blocking 0 -translation binary -buffering none
	} err]} {
		catch {close $s}
		putlog "linkcheck: $label: [hide_key $err]"
		after 0 [list {*}$callback error]
		return
	}
	set jobs($id) [dict create sock $s data "" server $server question $q callback $callback \
		timer [after [expr {$cfg(timeout) * 1000}] [list ::linkcheck::ask_done $id error "no answer"]]]
	fileevent $s writable [list ::linkcheck::ask_start $id $name]
}

proc ::linkcheck::ask_start {id name} {
	variable jobs
	if {![info exists jobs($id)]} return
	set s [dict get $jobs($id) sock]
	set e [fconfigure $s -error]
	if {$e ne ""} {return [ask_done $id error $e]}
	if {[catch {::tls::handshake $s} done]} {
		if {[string match *unavailable* $done] || [lindex $::errorCode 1] eq "EAGAIN"} return
		return [ask_done $id error $done]
	}
	if {!$done} return
	if {![cert_ok $s $name]} {return [ask_done $id error "wrong certificate"]}
	fileevent $s writable {}
	set q [dict get $jobs($id) question]
	if {[catch {
		puts -nonewline $s [binary format S [string length $q]]$q
		flush $s
	} e]} {return [ask_done $id error $e]}
	fileevent $s readable [list ::linkcheck::ask_read $id]
}

proc ::linkcheck::ask_read {id} {
	variable jobs
	if {![info exists jobs($id)]} return
	set s [dict get $jobs($id) sock]
	if {[catch {read $s 4096} d]} {return [ask_done $id error $d]}
	dict append jobs($id) data $d
	set d [dict get $jobs($id) data]
	# a DNS answer over TLS is at most 65537 bytes
	if {[string length $d] > 65537} {return [ask_done $id error "the answer is too big"]}
	if {[binary scan $d Su len] == 1 && [string length $d] >= $len + 2} {
		set m [string range $d 2 [expr {$len + 1}]]
		if {[catch {dns_verdict [dict get $jobs($id) server] [dict get $jobs($id) question] $m} v]} {set v error}
		return [ask_done $id $v [expr {$v eq "error" ? "no usable answer" : ""}]]
	}
	if {[eof $s]} {ask_done $id error "connection closed"}
}

proc ::linkcheck::ask_done {id verdict {err ""}} {
	variable jobs
	variable servers
	if {![info exists jobs($id)]} return
	set j $jobs($id)
	unset jobs($id)
	after cancel [dict get $j timer]
	catch {close [dict get $j sock]}
	if {$err ne ""} {
		putlog "linkcheck: [lindex $servers([dict get $j server]) 0]: [hide_key $err]"
	}
	if {[catch {{*}[dict get $j callback] $verdict} e]} {putlog "linkcheck: $e"}
}

# ------------------------------------------------------------ putting it together

# Look up a domain with all servers, then call back with a dict server->verdict.
# Equal questions at the same time are asked only once.
proc ::linkcheck::lookup {host callback} {
	variable cache
	variable cfg
	variable waiting
	set now [clock seconds]
	if {[info exists cache($host)]} {
		lassign $cache($host) until verdicts
		if {$now < $until} {return [{*}$callback $verdicts]}
		unset cache($host)
	}
	if {[info exists waiting($host)]} {
		dict lappend waiting($host) callbacks $callback
		return
	}
	set use {}
	foreach s {quad9 cloudflare} {if {$cfg($s)} {lappend use $s}}
	if {![llength $use]} {return [{*}$callback {}]}
	if {[array size waiting] >= 20} {
		putlog "linkcheck: too busy, skipped $host"
		set v {}
		foreach s $use {dict set v $s error}
		return [{*}$callback $v]
	}
	set waiting($host) [dict create callbacks [list $callback] left [llength $use] verdicts {}]
	foreach s $use {ask $s $host [list ::linkcheck::answered $host $s]}
}

proc ::linkcheck::answered {host server verdict} {
	variable waiting
	variable cache
	if {![info exists waiting($host)]} return
	dict set waiting($host) verdicts $server $verdict
	dict incr waiting($host) left -1
	if {[dict get $waiting($host) left] > 0} return
	set w $waiting($host)
	unset waiting($host)
	set verdicts [dict get $w verdicts]
	if {[array size cache] > 500} {array unset cache}
	if {"error" ni [dict values $verdicts]} {
		set cache($host) [list [expr {[clock seconds] + 600}] $verdicts]
	}
	foreach cb [dict get $w callbacks] {
		if {[catch {{*}$cb $verdicts} e]} {putlog "linkcheck: $e"}
	}
}

proc ::linkcheck::and_list {l} {
	if {[llength $l] < 2} {return [lindex $l 0]}
	return "[join [lrange $l 0 end-1] {, }] and [lindex $l end]"
}

# Returns {level text}, level is bad, careful, clean or unknown
# via holds the short links that led here
proc ::linkcheck::judge {link p verdicts {via {}}} {
	variable labels
	variable lists
	set host [dict get $p host]
	set show [short_name $host]
	set from ""
	if {[llength $via]} {
		set from " (the [dict get [parse_link [lindex $via 0]] host] link leads there)"
	}
	set blocked {}
	set ok {}
	set failed {}
	set missing 0
	# always the same order, whoever answered first
	foreach s {quad9 cloudflare} {
		if {![dict exists $verdicts $s]} continue
		set label $labels($s)
		switch -- [dict get $verdicts $s] {
			blocked {lappend blocked $label}
			error   {lappend failed $label}
			missing {incr missing; lappend ok $label}
			default {lappend ok $label}
		}
	}
	set why [offline $p]
	foreach name {OpenPhish URLhaus ThreatFox} {
		switch -- [in_list $name $link $host] {
			page {lappend blocked $name}
			site {lappend why "$name lists another page on this site"}
			default {if {[info exists lists($name,url)]} {lappend ok $name}}
		}
		# the short link itself can be listed, too
		foreach l $via {
			if {$name ni $blocked && [in_list $name $l [dict get [parse_link $l] host]] eq "page"} {lappend blocked $name}
		}
	}
	set ok [lmap l $ok {if {$l in $blocked} continue; set l}]
	set tail ""
	if {[llength $failed]} {set tail " ([and_list $failed] didn't answer.)"}
	if {[llength $blocked]} {
		return [list bad "WARNING: [defang $show]$from is blocked or listed as dangerous by [and_list $blocked]. Don't open it.$tail"]
	}
	if {[llength $why]} {
		set t "Careful with [defang $show]$from: [join $why {; }]."
		if {[llength $ok]} {append t " Not on the [and_list $ok] blocklist[expr {[llength $ok] > 1 ? "s" : ""}]."}
		return [list careful $t$tail]
	}
	# Only the DNS services can tell that
	set dns 0
	foreach s {quad9 cloudflare} {
		if {[dict exists $verdicts $s] && [dict get $verdicts $s] ne "error"} {incr dns}
	}
	if {$missing && $missing == $dns} {
		return [list clean "$show$from doesn't exist (no such domain).$tail"]
	}
	# the downloaded lists still count when the DNS services failed
	if {![llength $ok]} {
		if {![llength $failed]} {return [list unknown "Couldn't check $show$from, no blocklist is loaded yet."]}
		return [list unknown "Couldn't check $show$from, [and_list $failed] didn't answer."]
	}
	return [list clean "$show$from: not on the [and_list $ok] blocklist[expr {[llength $ok] > 1 ? "s" : ""}]. Only the link was checked, not the file or page.$tail"]
}

proc ::linkcheck::say {chan text} {
	set text [string range [regsub -all {[\x00-\x1f]} $text { }] 0 420]
	# Bold red warning prefix (colour 04), added last because the line above removes such codes. Not in a channel with mode +c:
	# some networks throw away the whole line when it has such codes, and then nobody would see the warning.
	if {![string match {*c*} [lindex [split [getchanmode $chan]] 0]]} {
		regsub -nocase {^(warning|careful|caution|danger|alert)\y:?} $text "\x02\x0304&\x0f" text
	}
	puthelp "PRIVMSG $chan :$text"
}

proc ::linkcheck::report {chan link p asked via verdicts} {
	variable cfg
	variable said
	if {![validchan $chan] || ![botonchan $chan]} return
	lassign [judge $link $p $verdicts $via] level text
	set host [dict get $p host]
	set now [clock seconds]
	set k [string tolower $chan],$host,$level
	if {$level eq "bad"} {
		putlog "linkcheck: $chan: $text"
	} elseif {!$asked} {
		if {$level ne "careful" && !$cfg(announce_clean)} return
		# the same harmless site again
		if {$level ne "careful" && [info exists said($k)] && $now - $said($k) < $cfg(quiet_time)} return
		if {[array size said] > 1000} {array unset said}
		set said($k) $now
	}
	say $chan $text
}

# At most so many lines per minute. Returns ok, full (first time) or quiet.
proc ::linkcheck::rate_ok {chan} {
	variable cfg
	variable rate
	set chan [string tolower $chan]
	set now [clock seconds]
	if {![info exists rate($chan)] || $now - [lindex $rate($chan) 0] >= 60} {set rate($chan) [list $now 0]}
	lassign $rate($chan) start n
	set rate($chan) [list $start [incr n]]
	if {$n <= $cfg(max_per_minute)} {return ok}
	return [expr {$n == $cfg(max_per_minute) + 1 ? "full" : "quiet"}]
}

proc ::linkcheck::check {chan links asked} {
	variable cfg
	set n 0
	set seen {}
	foreach link $links {
		set p [parse_link $link]
		set host [dict get $p host]
		if {[dict get $p kind] ni {domain ip}} {
			if {$asked} {say $chan "That isn't a public web address I can check."}
			continue
		}
		if {[in_domains $host $cfg(skip_domains)] && !$asked} continue
		if {$link in $seen} continue
		lappend seen $link
		if {[incr n] > $cfg(max_links)} {
			say $chan "Only the first $cfg(max_links) links were checked."
			break
		}
		if {[can_follow $p]} {
			follow $link {} [list ::linkcheck::check_end $chan $link $asked]
		} else {
			check_one $chan $link $p $asked {}
		}
	}
}

proc ::linkcheck::check_one {chan link p asked via} {
	set cb [list ::linkcheck::report $chan $link $p $asked $via]
	if {[dict get $p kind] eq "domain"} {
		lookup [dict get $p host] $cb
	} else {
		# only the downloaded lists know IP numbers
		{*}$cb {}
	}
}

# A short link was followed: check where it leads, or the link itself if unknown
proc ::linkcheck::check_end {chan link asked to via} {
	set p [parse_link $to]
	if {$to eq "" || [dict get $p kind] eq "bad"} {
		return [check_one $chan $link [parse_link $link] $asked {}]
	}
	if {[dict get $p kind] eq "local"} {
		if {[validchan $chan] && [botonchan $chan]} {
			say $chan "Careful with the [dict get [parse_link $link] host] link: it leads to a private address, not to a public website."
		}
		return
	}
	check_one $chan $to $p $asked $via
}

proc ::linkcheck::ignored {nick hand} {
	variable cfg
	if {[isbotnick $nick] || [matchattr $hand b]} {return 1}
	foreach m $cfg(skip_nicks) {
		if {[string match -nocase $m $nick]} {return 1}
	}
	return 0
}

proc ::linkcheck::on_text {nick uhost hand chan text} {
	variable cfg
	if {![validchan $chan] || ![channel get $chan linkcheck] || [ignored $nick $hand]} {return 0}
	# the command has its own handler
	if {[regexp -nocase {^\s*!linkcheck(\s|$)} $text]} {return 0}
	if {[catch {
		set links [find_links $text]
		if {[llength $links]} {
			switch -- [rate_ok $chan] {
				ok {check $chan $links 0}
				full {say $chan "Too many links at once, I'm not checking the next ones. Be careful."}
			}
		}
	} err]} {putlog "linkcheck: $err"}
	return 0
}

proc ::linkcheck::on_action {nick uhost hand dest keyword text} {
	if {[string index $dest 0] in {# & + !}} {on_text $nick $uhost $hand $dest $text}
	return 0
}

proc ::linkcheck::on_command {nick uhost hand chan text} {
	variable servers
	variable lists
	variable cfg
	if {![channel get $chan linkcheck] || [ignored $nick $hand]} {return 0}
	if {[rate_ok $chan] ne "ok"} {return 0}
	if {[catch {
		set arg [lindex [split [string trim [strip_codes $text]]] 0]
		if {$arg eq ""} {
			set on {}
			foreach s {quad9 cloudflare} {if {$cfg($s)} {lappend on [lindex $servers($s) 0]}}
			foreach s {OpenPhish URLhaus ThreatFox} {
				if {[info exists lists($s,url)]} {lappend on "$s ([list_size $s] entries)"}
			}
			say $chan "I check links against [and_list $on]. Try: !linkcheck <link>. A clean result doesn't prove that a link is safe."
		} else {
			if {![regexp -nocase {^https?:[/\\]} $arg]} {set arg http://$arg}
			check $chan [list $arg] 1
		}
	} err]} {putlog "linkcheck: $err"}
	return 1
}

# Same look as the menus in masterhelp.tcl and talkbot.tcl: the trigger and every
# !command in the text are bold. Not sent with "say", that strips the bold codes.
proc ::linkcheck::help_send {nick chan text} {
	variable cfg
	switch -- $cfg(help_output) {
		msg     {set to "PRIVMSG $nick"}
		notice  {set to "NOTICE $nick"}
		default {set to "PRIVMSG $chan"}
	}
	puthelp "$to :$text"
}

proc ::linkcheck::on_help {nick uhost hand chan text} {
	variable cfg
	variable help_time
	if {![channel get $chan linkcheck] || [ignored $nick $hand]} {return 0}
	set k [string tolower $chan]
	set now [clock seconds]
	if {[info exists help_time($k)] && $now - $help_time($k) < $cfg(help_cooldown)} {return 0}
	set help_time($k) $now
	help_send $nick $chan "!linkhelp topics -- links posted here are checked automatically, the bot only speaks up about bad ones:"
	foreach {trig desc} [list \
		"!linkcheck <link or domain>" "Checks one link and always answers, even if nothing was found." \
		"!linkcheck" "Shows which blocklists are in use." \
		"http://malware.testcategory.com" "Harmless test link, the bot should answer with a WARNING." \
		".chanset $chan +linkcheck" "Turns the checks on for a channel, -linkcheck turns them off (bot masters, on the partyline)." \
	] {
		regsub -all {![A-Za-z0-9]+} $desc "\x02&\x02" desc
		help_send $nick $chan "Type \x02$trig\x02 -- $desc"
	}
	help_send $nick $chan "Only the link is checked, not the page or file behind it. A clean result doesn't prove that a link is safe."
	return 1
}

setudef flag linkcheck
# A .rehash in the middle of reading a list: start over, the old way of reading
# is gone. The list in use is kept, and refresh fetches a new one later.
foreach linkcheck_k [array names ::linkcheck::reading *,timer] {
	after cancel $::linkcheck::reading($linkcheck_k)
}
array unset ::linkcheck::reading
# lists kept from before a rehash. Lists of version 1.3 have another form:
# drop them and fetch new ones now.
foreach linkcheck_k [array names ::linkcheck::lists *,url] {
	set linkcheck_n [lindex [split $linkcheck_k ,] 0]
	if {[info exists ::linkcheck::lists($linkcheck_n,count)]} {
		::linkcheck::add_test_link $linkcheck_n
	} else {
		array unset ::linkcheck::lists $linkcheck_n,*
		unset -nocomplain ::linkcheck::feed_time($linkcheck_n)
	}
}
unset -nocomplain linkcheck_n
unset -nocomplain linkcheck_k
bind pubm - * ::linkcheck::on_text
bind ctcp - ACTION ::linkcheck::on_action
bind pub - !linkcheck ::linkcheck::on_command
bind pub - !linkhelp ::linkcheck::on_help
::linkcheck::refresh
putlog "linkcheck.tcl $::linkcheck::version loaded. Turn it on with: .chanset #channel +linkcheck"
