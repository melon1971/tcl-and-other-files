# Copyright (C) 2026 Eggdrop Scripts Project
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

####################################################################
# convert.tcl v4 -- temperature, currency, mass, distance and volume
# for Eggdrop 1.8 / 1.9   (needs Tcl 8.5 or newer)
#
# Hardened build. Security-relevant behaviour is marked [SEC].
# v4.1: security audit pass. Fixes are marked [SEC-FIX]; see the notes at each
# site for what the previous behaviour was and why it mattered.
# v4.2: the msg-command path (cfg(msg-needs-chan), sharesenabled(), and the
# chan-eq-empty branch in enabled()) had no bind msg registered anywhere, so
# it was unreachable; wired it up. Added .convert chans/chanset as a thin
# bulk-management layer over the existing native +convert channel flag.
# v4.3: a "#" comment written *inside* the cfg array set's {...} literal was
# silently parsed as extra list words instead of a comment (Tcl comments
# don't exist inside brace-quoted text) -- harmless today only because the
# word count happened to stay even; the next edit to that line could have
# made the script fail to load. Moved it outside the braces. Also added a
# namespace-delete teardown (unbinds/kills timers/closes the curl fd cleanly
# if the namespace is ever deleted live) and a prerestart hook that closes
# any in-flight curl fetch before `.restart` execs a new process, so the
# child curl is not left orphaned.
#
# INSTALL
#   1. copy to your eggdrop scripts/ directory
#   2. eggdrop.conf:   source scripts/convert.tcl
#   3. .rehash
#   4. per channel:    .chanset #channel +convert
#
# LIVE EXCHANGE RATES (optional, refused unless it can be done safely)
#   Preferred: curl on the host (verifies certificates by default).
#   Alternative: tcltls 1.7.16+ WITH a CA bundle. If neither can verify
#   the peer the fetch is refused, the built-in table is used, and
#   every money reply is marked (approx).
#
# COMMANDS
#   !converthelp                    every command
#   !converthelp <topic>            units for temp money mass dist vol
#   !temp !c !f !k                  temperature
#   !cur !usd !money !rate          currency
#   !mass !weight !lb !kg           mass
#   !dist !len !length !mi !km      distance
#   !vol !liquid !gal !litre        liquid measure
#   /msg <botnick> <command> ...    same commands privately, no ! prefix
#                                   (e.g. /msg mybot temp 100 f) -- needs a
#                                   channel shared with the bot that has
#                                   +convert set, unless cfg(msg-needs-chan)
#                                   is turned off
#   .convert status | refresh       (DCC, master)
#   .convert chans                  list channels and their +convert state
#   .convert chanset <#chan|*> <on|off>
#                                   bulk-set +convert/-convert (same flag
#                                   .chanset edits, just fewer keystrokes)
####################################################################

namespace eval convert {

# ------------------------------------------------------------------ config
# [SEC-FIX] the reply-mode line below used to carry an inline "#" comment
# *inside* the array set {...} braces. Tcl's "#" is only a comment leader at
# the start of a command; inside a brace-quoted literal it is just another
# character, so that whole line was silently parsed as 14 extra list words --
# i.e. 7 bogus key/value pairs merged straight into cfg (cfg(#), cfg(=),
# cfg(notice), cfg(private), cfg(msg), etc, all set to garbage). It happened
# to be an EVEN word count, so array set didn't error and the real keys after
# it stayed correctly paired -- but that's luck, not safety: touch that
# comment to add or remove one word and every future load/rehash throws "list
# must have an even number of elements" and the script simply refuses to run.
# Comments cannot live inside an array set's literal body; keep them outside.
# reply destination: channel = public, notice = private NOTICE, msg = private PRIVMSG
variable cfg
array set cfg {
    flags            "-|-"
    flood-seconds    4
    burst            10
    refill-per-sec   1
    help-cost        3
    max-reply        400
    msg-needs-chan   1
    reply-mode       "notice"
    rates-url        "https://open.er-api.com/v6/latest/USD"
    max-bytes        524288
    max-currencies   400
    allow-curl       1
    allow-tcltls     1
    ca-file          "/etc/ssl/certs/ca-certificates.crt"
    ca-dir           "/etc/ssl/certs"
    auto-refresh     1
}

# ------------------------------------------------------------------ state
# [SEC] rehash-safe: re-sourcing the file does not wipe live state
variable rates   ; array set rates {}
variable flood   ; array set flood {}
# [SEC-FIX] these three were reset unconditionally, so a .rehash during an
# in-flight fetch cleared the lock and blanked the buffer while the fileevent
# was still live -- a second concurrent fetch, and an orphaned pipe. The
# 90s watchdog in fetchrates already recovers a genuinely stuck flag.
# Declared before the info-exists test: inside "namespace eval" an undeclared
# name falls back to the GLOBAL namespace, so a global "tokens" or "fetching"
# from any other script made the test true and the variable here was never
# created -- every command then died with "can't read tokens".
variable fetching ; if {![info exists fetching]}   { set fetching 0 }
variable fetchstart ; if {![info exists fetchstart]} { set fetchstart 0 }
variable curlbuf ; if {![info exists curlbuf]}    { set curlbuf "" }
# [SEC-FIX] the live curl descriptor, so a stale reader can be torn down rather
# than abandoned (see fetchcurl). Init-once for the same reason as the three
# above: a rehash mid-fetch must not forget the descriptor it still owns.
variable curlfd ; if {![info exists curlfd]}     { set curlfd "" }
variable live ; array set live {}   ;# codes carried by the last good feed
variable ratesource ; if {![info exists ratesource]} { set ratesource "built-in table" }
variable ratelive ; if {![info exists ratelive]}   { set ratelive 0 }
variable tokens ; if {![info exists tokens]}     { set tokens 10 }
variable lastfill ; if {![info exists lastfill]}   { set lastfill [clock seconds] }

# ================================================================== TEMPERATURE

proc toC {v u} {
    # [SEC] every expr here is brace-quoted, so operands are never re-parsed
    # as expression text. Never rewrite these as expr "..." -- that is RCE.
    switch -- $u {
        c  {return [expr {double($v)}]}
        f  {return [expr {($v - 32.0) * 5.0 / 9.0}]}
        k  {return [expr {$v - 273.15}]}
        r  {return [expr {($v - 491.67) * 5.0 / 9.0}]}
        re {return [expr {$v * 1.25}]}
    }
    return ""
}
proc fromC {c u} {
    switch -- $u {
        c  {return [expr {double($c)}]}
        f  {return [expr {$c * 9.0 / 5.0 + 32.0}]}
        k  {return [expr {$c + 273.15}]}
        r  {return [expr {($c + 273.15) * 9.0 / 5.0}]}
        re {return [expr {$c * 0.8}]}
    }
    return ""
}
variable torder [list c f k r re]
variable tname
set tname(c)  "\u00b0C"
set tname(f)  "\u00b0F"
set tname(k)  "K"
set tname(r)  "\u00b0R"
set tname(re) "\u00b0Re"

# ================================================================== LINEAR UNITS
# mass, distance and volume are all "multiply by a factor" conversions,
# so they share one table and one handler.

variable units      ; array set units {}   ;# units(cat,abbr) = factor
variable uname      ; array set uname {}   ;# uname(cat,abbr) = long name
variable ulist      ; array set ulist {}   ;# ulist(cat)      = sorted abbrs
variable uorder     ; array set uorder {}  ;# uorder(cat)     = display order

# [SEC] a bad factor here would divide by zero inside a bind handler on
# every command, so the table is validated at load and stale keys from a
# previous .rehash are purged rather than left shadowing the new ones.
proc defunits {cat base order pairs} {
    variable units
    variable uname
    variable ulist
    variable uorder
    array unset units $cat,*
    array unset uname $cat,*
    set all {}
    foreach {abbr factor name} $pairs {
        if {![regexp {^[a-z0-9]{1,8}$} $abbr]} {
            putlog "convert.tcl: bad unit name '$abbr' in $cat - skipped"
            continue
        }
        if {![string is double -strict $factor] || $factor <= 0 || $factor > 1e30} {
            putlog "convert.tcl: bad factor for $cat/$abbr - skipped"
            continue
        }
        set units($cat,$abbr) [expr {double($factor)}]
        set uname($cat,$abbr) $name
        lappend all $abbr
    }
    set ulist($cat) [lsort $all]
    set keep {}
    foreach u $order {
        if {[info exists units($cat,$u)]} { lappend keep $u }
    }
    set uorder($cat) $keep
    if {![llength $keep]} { putlog "convert.tcl: category $cat has no usable units" }
    # [SEC-FIX] the 'base' argument was accepted and then never read -- three
    # call sites passed kg/m/l purely as documentation. Every factor in a table
    # is defined as "how many base units is this", so the base unit's own factor
    # has to be exactly 1. Nothing checked that. Get an editing mistake there
    # (base factor 1000, say) and the table stays internally consistent, so no
    # conversion errors out -- every single answer in the category is just
    # uniformly wrong by that factor. Make the parameter earn its place.
    if {![info exists units($cat,$base)]} {
        putlog "convert.tcl: base unit '$base' missing from category $cat - conversions will be unanchored"
    } elseif {$units($cat,$base) != 1.0} {
        putlog "convert.tcl: base unit $cat/$base has factor $units($cat,$base), expected 1.0 - every $cat answer will be scaled wrong"
    }
}

# --- mass, in kilograms ---------------------------------------------
defunits mass kg [list kg g t lb oz st ton lt gr ozt jin tola] {
    kg    1.0                 "kilogram"
    g     0.001               "gram"
    mg    1e-6                "milligram"
    t     1000.0              "tonne"
    q     100.0               "quintal"
    ct    0.0002              "carat"
    lb    0.45359237          "pound"
    oz    0.028349523125      "ounce"
    dr    0.0017718451953125  "dram"
    st    6.35029318          "stone"
    cwt   45.359237           "US hundredweight"
    ton   907.18474           "US short ton"
    lt    1016.0469088        "imperial long ton"
    gr    6.479891e-5         "grain"
    ozt   0.0311034768        "troy ounce"
    jin   0.5                 "jin/catty"
    tola  0.0116638038        "tola"
    momme 0.00375             "momme"
    seer  0.9331              "seer"
    pood  16.3807             "pood"
}

# --- distance, in metres --------------------------------------------
defunits dist m [list km m cm mi yd ft in nmi] {
    km      1000.0        "kilometre"
    m       1.0           "metre"
    cm      0.01          "centimetre"
    mm      0.001         "millimetre"
    um      1e-6          "micrometre"
    mi      1609.344      "mile"
    yd      0.9144        "yard"
    ft      0.3048        "foot"
    in      0.0254        "inch"
    thou    2.54e-5       "thou"
    nmi     1852.0        "nautical mile"
    fur     201.168       "furlong"
    ch      20.1168       "chain"
    rod     5.0292        "rod"
    fathom  1.8288        "fathom"
    league  4828.032      "league"
    li      500.0         "li"
    verst   1066.8        "verst"
    au      149597870700.0 "astronomical unit"
    ly      9.4607304725808e15 "light year"
}

# --- liquid measure, in litres ---------------------------------------
# [SEC of a different kind] gal/qt/pt/cup/floz are US. The imperial
# versions are the uk* keys. Mixing them is the classic wrong answer.
defunits vol l [list l ml gal qt pt cup floz ukgal ukpt ukfloz] {
    l       1.0             "litre"
    ml      0.001           "millilitre"
    cl      0.01            "centilitre"
    dl      0.1             "decilitre"
    m3      1000.0          "cubic metre"
    gal     3.785411784     "US gallon"
    qt      0.946352946     "US quart"
    pt      0.473176473     "US pint"
    cup     0.2365882365    "US cup"
    floz    0.0295735295625 "US fluid ounce"
    tbsp    0.01478676478125 "US tablespoon"
    tsp     0.00492892159375 "US teaspoon"
    shot    0.0443602943    "US shot"
    bbl     158.987294928   "oil barrel"
    ukgal   4.54609         "imperial gallon"
    ukqt    1.1365225       "imperial quart"
    ukpt    0.56826125      "imperial pint"
    ukfloz  0.0284130625    "imperial fluid ounce"
    gill    0.1420653125    "imperial gill"
    ft3     28.316846592    "cubic foot"
}

# ================================================================== CURRENCY TABLE

variable fallback {
    USD 1       EUR 0.86    GBP 0.75    JPY 155     CNY 7.15    INR 86
    CAD 1.37    AUD 1.50    CHF 0.79    NZD 1.66    HKD 7.80    SGD 1.28
    KRW 1380    TWD 30.5    THB 32.5    IDR 16300   PHP 57      VND 26000
    MYR 4.2     PKR 280     BDT 122     LKR 300     NPR 138     MMK 2100
    KHR 4050    MNT 3500    KZT 520     UZS 12700   SEK 9.5     NOK 10.1
    DKK 6.42    ISK 125     PLN 3.6     CZK 21.0    HUF 340     RON 4.35
    BGN 1.69    RSD 101     UAH 42      RUB 80      TRY 42      ILS 3.4
    AED 3.6725  SAR 3.75    QAR 3.64    KWD 0.306   BHD 0.376   OMR 0.3845
    JOD 0.709   EGP 48      MAD 9.3     TND 2.9     ZAR 17.8    NGN 1500
    KES 129     GHS 11.5    ETB 140     TZS 2600    UGX 3600    XOF 565
    XAF 565     MXN 18.5    BRL 5.5     ARS 1300    CLP 940     COP 4000
    PEN 3.6     UYU 40      BOB 6.9     PYG 7500    CRC 505     GTQ 7.7
    DOP 62      JMD 158     TTD 6.8     FJD 2.25    PGK 4.0
}

# ================================================================== INPUT GUARDS

# [SEC] everything derived from user input that is echoed back, or used as
# an array key, goes through this. The allow-list has no comma in it, so a
# unit token can never cross into another category's "cat,abbr" key.
proc sanitize {s {max 12}} {
    regsub -all {[^A-Za-z0-9._-]} $s "" s
    if {[string length $s] > $max} { set s [string range $s 0 [expr {$max - 1}]] }
    if {$s eq ""} { return "?" }
    return $s
}

# [SEC-FIX] Tcl's expr still reads a bare leading-zero integer as OCTAL. That is
# documented, compatibility behaviour, and it lands squarely on a converter that
# takes numbers from strangers:
#
#     expr {double(010)}  ->  8.0      (not 10.0 -- silently wrong answer)
#     expr {double(09)}   ->  error    ("looks like invalid octal number")
#
# splitnum's regex accepts both happily. So "!c 010" answered as though the user
# had typed 8 -- and printed "10" next to it, because format's %f parses the same
# string as a decimal double, so the echoed input and the maths disagreed. "!c 09"
# threw straight out of the bind handler: no reply to the user at all, and a Tcl
# error in the partyline log for every attempt. Canonicalise the digits here,
# once, before any expr in this file can see them.
proc normnum {v} {
    set sign ""
    if {[string index $v 0] eq "-"} { set sign "-" ; set v [string range $v 1 end] }
    if {[string index $v 0] eq "+"} { set v [string range $v 1 end] }
    set dot [string first "." $v]
    if {$dot >= 0} {
        set int  [string range $v 0 [expr {$dot - 1}]]
        set frac [string range $v $dot end]
    } else {
        set int  $v
        set frac ""
    }
    set int [string trimleft $int "0"]
    if {$int eq ""} { set int "0" }
    return "$sign$int$frac"
}

# [SEC] anchored, no exponent form, digit count capped
proc splitnum {text} {
    set text [string trim $text]
    if {[string length $text] > 32} { return "" }
    if {[regexp -nocase {^([-+]?(?:[0-9]{1,20}\.?[0-9]{0,10}|\.[0-9]{1,10}))\s*([a-z0-9]{0,6})$} \
         $text -> v u]} {
        return [list [normnum $v] [string tolower $u]]
    }
    return ""
}

proc clean {word} {
    return [string tolower [string trimleft [sanitize $word 8] "\u00b0"]]
}

proc fmtnum {n {money 0}} {
    if {![string is double -strict $n]} { return "?" }
    if {[catch {expr {abs($n)}} a]} { return "?" }
    if {![string is double -strict $a] || $a != $a} { return "?" }
    if {$a > 1e15 || ($a != 0 && $a < 1e-9)} { return [format "%.4e" $n] }
    if {$money} {
        set d [expr {$a >= 1 ? 2 : 4}]
    } elseif {$a == 0} {
        set d 0
    } elseif {$a >= 1000} {
        set d 2
    } elseif {$a >= 1} {
        set d 4
    } elseif {$a >= 0.001} {
        set d 6
    } else {
        set d 8
    }
    set s [format "%.${d}f" $n]
    if {!$money && [string first "." $s] >= 0} {
        set s [string trimright $s "0"]
        set s [string trimright $s "."]
    }
    set sign ""
    if {[string index $s 0] eq "-"} {
        set sign "-"
        set s [string range $s 1 end]
    }
    set dot [string first "." $s]
    if {$dot >= 0} {
        set int  [string range $s 0 [expr {$dot - 1}]]
        set frac [string range $s $dot end]
    } else {
        set int $s
        set frac ""
    }
    while {[regsub {^([0-9]+)([0-9]{3})} $int {\1,\2} int]} {}
    return "$sign$int$frac"
}

# ================================================================== RATE LIMITING

# [SEC] per-nick cooldown plus a global bucket, so rotating nicknames
# cannot turn the bot into a flood source. Help costs more than a lookup.
proc allow {{cost 1}} {
    variable tokens
    variable lastfill
    variable cfg
    set now [clock seconds]
    if {$now > $lastfill} {
        set tokens [expr {min($cfg(burst), $tokens + ($now - $lastfill) * $cfg(refill-per-sec))}]
        set lastfill $now
    }
    if {$tokens < $cost} { return 0 }
    set tokens [expr {$tokens - $cost}]
    return 1
}

proc flooded {nick} {
    variable flood
    variable cfg
    set now [clock seconds]
    set key [string tolower $nick]
    if {[info exists flood($key)] && ($now - $flood($key)) < $cfg(flood-seconds)} {
        return 1
    }
    set flood($key) $now
    if {[array size flood] > 200} {
        foreach k [array names flood] {
            if {($now - $flood($k)) > 300} { unset flood($k) }
        }
        # [SEC-FIX] pruning by age alone is not a bound. An attacker cycling
        # nicknames adds entries as fast as the global bucket allows, and none
        # of them are 300s old yet, so the sweep frees nothing and the array
        # grows for as long as the bot runs. Cap it and evict oldest-first.
        if {[array size flood] > 500} {
            set byage {}
            foreach k [array names flood] { lappend byage [list $flood($k) $k] }
            set byage [lsort -integer -index 0 $byage]
            foreach pair [lrange $byage 0 [expr {[array size flood] / 2}]] {
                unset -nocomplain flood([lindex $pair 1])
            }
        }
    }
    return 0
}

# IRC counts bytes, not characters, and a degree sign is two bytes in
# UTF-8 - measuring with string length lets a reply full of them blow past
# the 512 byte line limit and get truncated by the server.
proc bytelen {s} {
    return [string length [encoding convertto utf-8 $s]]
}

# [SEC] anything reaching the log is remote- or user-influenced, so strip
# CR/LF (no forged log lines) and cap it.
proc logsafe {s {max 200}} {
    set s [string map [list "\r" " " "\n" " " "\0" ""] $s]
    regsub -all {[\u0000-\u001f]} $s " " s
    if {[string length $s] > $max} { set s "[string range $s 0 $max]..." }
    return $s
}

# [SEC] CR/LF stripped (no IRC command injection through a reply), byte
# length capped, and puthelp so replies use the slow queue and cannot
# flood the bot off the server
proc say {nick chan text} {
    variable cfg
    # [SEC-FIX] \001 was not in this map. Nothing reaches say() with one today
    # (every user-derived field goes through sanitize or splitnum first), but
    # "no IRC command injection through a reply" is only true if the byte that
    # opens a CTCP is handled too. One line, removes the whole class.
    set text [string map [list "\r" " " "\n" " " "\0" "" "\001" ""] $text]
    if {[bytelen $text] > $cfg(max-reply)} {
        while {[string length $text] > 4 && [bytelen $text] > [expr {$cfg(max-reply) - 3}]} {
            set text [string range $text 0 end-1]
        }
        append text "..."
    }
    if {$text eq ""} { return }
    # Prevent long converter output from flooding channels. Configurable:
    # channel = reply in channel, notice = private NOTICE, msg = private PRIVMSG.
    switch -- [string tolower $cfg(reply-mode)] {
        notice {
            puthelp "NOTICE $nick :$text"
        }
        msg - privmsg {
            puthelp "PRIVMSG $nick :$text"
        }
        default {
            if {$chan eq ""} {
                puthelp "NOTICE $nick :$text"
            } else {
                puthelp "PRIVMSG $chan :$text"
            }
        }
    }
}

# Build "head field | field | field" without ever cutting a field in half.
# A truncated number is worse than a missing one: "1,234" where the real
# answer was "1,234,567" is a wrong answer that looks right.
proc joinfit {head items {tail ""}} {
    variable cfg
    set budget [expr {$cfg(max-reply) - [bytelen $head] - [bytelen $tail] - 16}]
    set out {}
    set used 0
    set dropped 0
    foreach it $items {
        set cost [expr {[bytelen $it] + 3}]
        if {($used + $cost) > $budget} {
            incr dropped
            continue
        }
        lappend out $it
        incr used $cost
    }
    set s "$head[join $out { | }]$tail"
    if {$dropped} { append s " (+$dropped more, see !converthelp)" }
    return $s
}

# [SEC-FIX] .chanset #chan -convert has to actually mean something. The msg
# path tested [onchan $nick] -- true if the user shares *any* channel with the
# bot -- so anyone sitting in a channel where convert was switched off could
# still drive every command through /msg. The channel flag was enforced on the
# pub binds only, which made it look like an access control while not being one.
proc sharesenabled {nick} {
    foreach c [channels] {
        if {[onchan $nick $c] && [channel get $c convert]} { return 1 }
    }
    return 0
}

proc enabled {nick host chan {cost 1}} {
    variable cfg
    if {$nick eq $::botnick} { return 0 }
    if {[catch {isignore "$nick!$host"} ign] == 0 && $ign} { return 0 }
    if {$chan ne ""} {
        if {![validchan $chan]} { return 0 }
        if {![channel get $chan convert]} { return 0 }
    } elseif {$cfg(msg-needs-chan) && ![sharesenabled $nick]} {
        return 0
    }
    # Per-nick cooldown FIRST: checked the other way round, every repeat from
    # one nick that the cooldown was about to refuse still spent a token from
    # the shared bucket, so a single user could keep it empty for everyone.
    if {[flooded $nick]} { return 0 }
    if {![allow $cost]} { return 0 }
    return 1
}

# [SEC-FIX] ratelive was a single global flag, but loadfallback runs *after* a
# successful fetch and quietly fills in every currency the feed did not carry
# from the hardcoded table. Those got the live label. A rate the script has not
# checked since it was written is exactly the kind of confidently wrong answer
# the unit handler refuses to give ("Never guess the source unit"), so track
# liveness per code and mark the reply when any code in it came from the table.
proc approx {args} {
    variable ratelive
    variable live
    if {!$ratelive} { return " (approx)" }
    foreach code $args {
        if {![info exists live($code)]} { return " (approx)" }
    }
    return ""
}

# ================================================================== RATES

proc loadfallback {} {
    variable rates
    variable fallback
    foreach {code val} $fallback {
        if {![info exists rates($code)]} { set rates($code) $val }
    }
}

# [SEC] URL allow-list: blocks file://, http://, shell metacharacters and
# whitespace before the value ever reaches open|
proc validurl {u} {
    return [regexp {^https://[A-Za-z0-9][A-Za-z0-9.-]{0,60}\.[A-Za-z]{2,12}/[A-Za-z0-9._~/?=&%+-]{0,200}$} $u]
}

proc rate_progress {max tok total current} {
    if {$current > $max || ([string is wideinteger -strict $total] && $total > $max)} {
        catch {::http::reset $tok "oversized"}
    }
}

proc fetchrates {} {
    variable cfg
    variable fetching
    variable fetchstart
    # [SEC] availability: a curl stopped with SIGSTOP, or a callback that
    # never fires, would otherwise pin `fetching` at 1 and kill every
    # future refresh silently. Self-heal after 90s.
    if {$fetching} {
        if {([clock seconds] - $fetchstart) < 90} { return }
        putlog "convert.tcl: watchdog cleared a stuck rate fetch"
        set fetching 0
    }
    if {![validurl $cfg(rates-url)]} {
        putlog "convert.tcl: rates-url rejected by the URL allow-list, not fetching"
        return
    }
    if {$cfg(allow-tcltls) && [tlsready]} {
        set fetching 1
        set fetchstart [clock seconds]
        set wire "converthttps://[string range $cfg(rates-url) 8 end]"
        if {![catch {::http::geturl $wire -timeout 12000 -binary 1 -headers {Accept-Encoding identity} \
                     -progress [list [namespace current]::rate_progress $cfg(max-bytes)] \
                     -command [namespace current]::gotrates} err]} {
            return
        }
        set fetching 0
        putlog "convert.tcl: https request failed ([logsafe $err])"
    }
    if {$cfg(allow-curl)} { fetchcurl }
}

# [SEC] refuses TLS it cannot verify: -require 1 without a CA bundle
# silently accepts anything, and without SNI the hostname is never checked
proc tlsready {} {
    variable cfg
    if {[catch {package require http}]} { return 0 }
    # [SEC-FIX] was an unversioned [package require tls]. -autoservername is the
    # option that supplies SNI and gets the hostname checked; older tcltls does
    # not implement it, and an unknown option there means the connection is
    # chain-verified but not hostname-verified -- any valid certificate for any
    # host passes. That is the precise failure the comment above warns about, so
    # require the version that actually has it rather than assuming.
    if {[catch {package require tls 1.7.16}]} {
        putlog "convert.tcl: tcltls 1.7.16+ not available (needed for verified TLS) - will try curl"
        return 0
    }
    set ca {}
    if {[file readable $cfg(ca-file)]}   { lappend ca -cafile $cfg(ca-file) }
    if {[file isdirectory $cfg(ca-dir)]} { lappend ca -cadir  $cfg(ca-dir) }
    if {![llength $ca]} {
        putlog "convert.tcl: no CA bundle found - refusing unverified TLS, will try curl"
        return 0
    }
    set opts [concat [list ::tls::socket -require 1 -autoservername true \
                           -ssl2 0 -ssl3 0 -tls1 0 -tls1.1 0] $ca]
    # Registered under a PRIVATE scheme: ::http::register is process-wide, and
    # registering "https" itself replaced whatever transport another script
    # had set up (talkbot.tcl's CA-checked one) on every rate fetch.
    if {[catch {::http::register converthttps 443 $opts}]} {
        putlog "convert.tcl: could not register a verifying TLS handler, will try curl"
        return 0
    }
    return 1
}

# Note: neither transport follows redirects (http::geturl does not by
# default, and curl is called without -L). A 3xx therefore fails the
# ncode check and the existing table is kept, which is what we want -
# a redirect is an unauthenticated instruction to fetch from elsewhere.
proc gotrates {tok} {
    variable cfg
    variable fetching
    set fetching 0
    set ok 0
    set body ""
    catch {
        if {[::http::status $tok] eq "ok" && [::http::ncode $tok] == 200} {
            set body [::http::data $tok]
        }
    }
    catch {::http::cleanup $tok}
    if {[string length $body] > $cfg(max-bytes)} {
        putlog "convert.tcl: rate response oversized, discarded"
    } elseif {$body ne ""} {
        set ok [parserates $body "open.er-api.com"]
    }
    if {!$ok && $cfg(allow-curl)} { fetchcurl }
}

# [SEC] async pipe, not blocking exec: a hung endpoint stalls nothing.
# --proto =https pins the scheme, -- ends option parsing, and curl verifies
# the certificate by default (never add -k).
proc fetchcurl {} {
    variable cfg
    variable curlbuf
    variable fetching
    variable fetchstart
    variable curlfd
    if {$fetching && ([clock seconds] - $fetchstart) < 90} { return }
    if {![validurl $cfg(rates-url)]} { return }
    # [SEC-FIX] past the 90s watchdog this proc proceeds regardless of the old
    # fetch, but nothing ever closed that fetch's pipe or cancelled its
    # fileevent. The stale reader stays armed on a descriptor nobody tracks,
    # and -- because curlbuf is a single shared buffer -- if it does wake up it
    # appends into the new fetch's data and then zeroes the new fetch's
    # `fetching` flag. Narrow (curl's --max-time 12 normally ends things long
    # before 90s), but it is a descriptor leak with a data-corruption tail.
    # Track the descriptor and tear the old one down before opening another.
    if {$curlfd ne ""} {
        catch { fileevent $curlfd readable {} }
        catch { close $curlfd }
        set curlfd ""
    }
    # --fail: without it an HTTP error/redirect page was handed to the parser
    # as if it were the feed (the comment above gotrates assumed otherwise).
    set cmd [list | curl --disable -sS --fail --proto =https --max-time 12 \
                  --max-filesize $cfg(max-bytes) --retry 0 -- $cfg(rates-url) 2> /dev/null]
    if {[catch {set fd [open $cmd r]}]} {
        putlog "convert.tcl: no live rates (curl unavailable) - using built-in table"
        return
    }
    set curlfd $fd
    set fetching 1
    set fetchstart [clock seconds]
    set curlbuf ""
    fconfigure $fd -blocking 0 -translation binary
    fileevent $fd readable [list [namespace current]::curlread $fd]
}

proc curlread {fd} {
    variable curlbuf
    variable cfg
    variable fetching
    variable curlfd
    if {$fd ne $curlfd} {return}
    if {[catch {append curlbuf [read $fd 65536]}]} {
        catch {close $fd}
        set curlfd ""
        set fetching 0
        return
    }
    if {[string length $curlbuf] > $cfg(max-bytes)} {
        catch {close $fd}
        set curlfd ""
        set curlbuf ""
        set fetching 0
        putlog "convert.tcl: rate response oversized, aborted"
        return
    }
    if {[eof $fd]} {
        # Close in blocking mode so curl's exit status is reported: a transfer
        # cut off by --max-time or a dropped connection exits non-zero, and its
        # partial body could end mid-number ("JPY":15 for 155.3) yet still pass
        # the sanity checks and go live. A non-blocking close hid that.
        catch {fconfigure $fd -blocking 1}
        set failed [catch {close $fd}]
        set curlfd ""
        set body $curlbuf
        set curlbuf ""
        set fetching 0
        if {$failed} {
            putlog "convert.tcl: curl fetch failed or was cut off - table unchanged"
            return
        }
        parserates $body "open.er-api.com (curl)"
    }
}

# [SEC] the response is hostile until proven otherwise: scratch array,
# every value range-checked, count capped, sanity anchors required, USD
# pinned to 1. A spoofed feed cannot inject a zero, an Inf, or 400k keys.
proc parserates {body source} {
    variable rates
    variable ratesource
    variable ratelive
    variable cfg
    array set tmp {}
    set n 0
    foreach {whole code val} [regexp -all -inline \
            {"([A-Z]{3})":\s*([0-9]+(?:\.[0-9]+)?)} $body] {
        if {$n >= $cfg(max-currencies)} break
        if {![string is double -strict $val]} continue
        # [SEC-FIX] same octal trap as splitnum, but reachable from the FEED
        # rather than from a user: the capture group allows "010", string is
        # double accepts it, and every later expr then reads it as 8. A feed
        # (or anything able to answer for it) could hand over a rate that is
        # quietly off by a factor its own JSON does not show. Normalise before
        # the range check, so the bounds are applied to the real value too.
        set val [normnum $val]
        if {$val <= 1e-9 || $val >= 1e12} continue
        set tmp($code) $val
        incr n
    }
    if {$n < 30 || ![info exists tmp(USD)] || ![info exists tmp(EUR)] \
        || ![info exists tmp(GBP)]} {
        putlog "convert.tcl: rate feed failed sanity checks ($n usable entries), table unchanged"
        return 0
    }
    set tmp(USD) 1.0
    variable live
    array unset live *
    foreach code [array names tmp] {
        set rates($code) $tmp($code)
        set live($code) 1
    }
    loadfallback
    set ratesource $source
    set ratelive 1
    putlog "convert.tcl: loaded $n exchange rates from [logsafe $source 40]"
    return 1
}

proc cron {minute hour day month year} {
    variable cfg
    if {$cfg(auto-refresh)} { fetchrates }
}

# ================================================================== TEMPERATURE CMD

proc do_temp {nick host chan text defunit} {
    variable tname
    variable torder
    if {![enabled $nick $host $chan]} { return 0 }

    set args [regexp -all -inline {\S+} $text]
    set parsed [splitnum [lindex $args 0]]
    if {$parsed eq ""} {
        say $nick $chan "Usage: !temp <value>\[scale\] \[to-scale\] - scales: c f k r re"
        return 0
    }
    lassign $parsed value unit
    set rest [lrange $args 1 end]

    if {$unit eq ""} {
        set cand [clean [lindex $rest 0]]
        if {$defunit eq "" && $cand ne "" && [fromC 0 $cand] ne ""} {
            set unit $cand
            set rest [lrange $rest 1 end]
        } else {
            set unit $defunit
        }
    }
    if {$unit eq ""} { set unit c }
    set unit [clean $unit]
    if {[fromC 0 $unit] eq ""} {
        say $nick $chan "Unknown scale '[sanitize $unit 6]'. Use c, f, k, r or re."
        return 0
    }
    set c [toC $value $unit]

    set target [clean [lindex $rest 0]]
    if {$target ne "" && [fromC 0 $target] ne ""} {
        say $nick $chan "[fmtnum $value]$tname($unit) = \002[fmtnum [fromC $c $target]]$tname($target)\002"
        return 1
    }

    set out {}
    foreach u $torder {
        if {$u eq $unit} continue
        lappend out "[fmtnum [fromC $c $u]]$tname($u)"
    }
    if {$c < -273.15} {
        set note " - below absolute zero"
    } elseif {$c <= 0} {
        set note " - water freezes"
    } elseif {$c >= 100} {
        set note " - water boils"
    } else {
        set note ""
    }
    say $nick $chan [joinfit "\002[fmtnum $value]$tname($unit)\002 = " $out $note]
    return 1
}

# ================================================================== CURRENCY CMD

proc do_cur {nick host chan text} {
    variable rates
    if {![enabled $nick $host $chan]} { return 0 }

    set args [regexp -all -inline {\S+} $text]
    set parsed [splitnum [lindex $args 0]]
    if {$parsed eq ""} {
        say $nick $chan "Usage: !cur <amount> <from> \[to\] - e.g. !cur 100 eur jpy"
        return 0
    }
    lassign $parsed amount glued
    set rest [lrange $args 1 end]

    if {$glued ne ""} {
        set from [string toupper [sanitize $glued 3]]
    } else {
        set from [string toupper [sanitize [lindex $rest 0] 3]]
        set rest [lrange $rest 1 end]
    }
    if {$from eq "?"} {
        say $nick $chan "Which currency? e.g. !usd 100 eur"
        return 0
    }
    set to [string toupper [sanitize [lindex $rest 0] 3]]
    if {$to eq "?" || $to eq $from} { set to "USD" }

    foreach code [list $from $to] {
        if {![info exists rates($code)] || $rates($code) <= 0} {
            say $nick $chan "No rate on file for $code."
            return 0
        }
    }
    set usd [expr {double($amount) / $rates($from)}]
    set out [expr {$usd * $rates($to)}]
    set extra ""
    if {$to eq "USD"} {
        set extra " | 1 $from = \$[fmtnum [expr {1.0 / $rates($from)}] 1]"
    }
    say $nick $chan "[fmtnum $amount 1] $from = \002[fmtnum $out 1] $to\002$extra[approx $from $to]"
    return 1
}

proc do_rate {nick host chan text} {
    variable rates
    variable ratesource
    if {![enabled $nick $host $chan]} { return 0 }
    set code [string toupper [sanitize [lindex [split [string trim $text]] 0] 3]]
    if {$code eq "?"} {
        say $nick $chan "Rates from: $ratesource ([array size rates] currencies)[approx]. Usage: !rate <code>"
        return 0
    }
    if {![info exists rates($code)] || $rates($code) <= 0} {
        say $nick $chan "No rate on file for $code."
        return 0
    }
    say $nick $chan "1 USD = \002[fmtnum $rates($code)] $code\002 | 1 $code = \002\$[fmtnum [expr {1.0 / $rates($code)}] 1]\002 | $ratesource[approx $code]"
    return 1
}

# ================================================================== LINEAR CMD
# one handler for mass, distance and volume

proc do_unit {nick host chan text cat defunit} {
    variable units
    variable uname
    variable uorder
    if {![enabled $nick $host $chan]} { return 0 }

    set args [regexp -all -inline {\S+} $text]
    set parsed [splitnum [lindex $args 0]]
    if {$parsed eq ""} {
        say $nick $chan "Usage: !$cat <value><unit> \[to-unit\] - see !converthelp $cat for the unit list"
        return 0
    }
    lassign $parsed value unit
    set rest [lrange $args 1 end]

    if {$unit eq ""} {
        set cand [clean [lindex $rest 0]]
        if {$defunit eq "" && $cand ne "" && [info exists units($cat,$cand)]} {
            set unit $cand
            set rest [lrange $rest 1 end]
        } else {
            set unit $defunit
        }
    }
    # Never guess the source unit. "!vol 500" answering in litres when the
    # user meant millilitres is a wrong answer delivered confidently, which
    # for a converter is the actual harm.
    if {$unit eq ""} {
        say $nick $chan "Which unit? e.g. !$cat $value [lindex $uorder($cat) 0] - see !converthelp $cat"
        return 0
    }
    set unit [clean $unit]
    if {![info exists units($cat,$unit)]} {
        say $nick $chan "Unknown unit '[sanitize $unit 8]' - see !converthelp $cat"
        return 0
    }
    set base [expr {double($value) * $units($cat,$unit)}]

    set target [clean [lindex $rest 0]]
    if {$target ne "" && [info exists units($cat,$target)]} {
        say $nick $chan "[fmtnum $value] $unit = \002[fmtnum [expr {$base / $units($cat,$target)}]] $target\002 ($uname($cat,$target))"
        return 1
    }

    set out {}
    foreach u $uorder($cat) {
        if {$u eq $unit} continue
        lappend out "[fmtnum [expr {$base / $units($cat,$u)}]] $u"
    }
    set note ""
    if {$cat eq "vol"} { set note " \[us\]" }
    say $nick $chan [joinfit "\002[fmtnum $value] $unit\002 ($uname($cat,$unit)) = " $out $note]
    return 1
}

# ================================================================== HELP

proc do_help {nick host chan text} {
    variable cfg
    variable ulist
    variable rates
    variable ratesource
    if {![enabled $nick $host $chan $cfg(help-cost)]} { return 0 }
    set topic [string tolower [sanitize [lindex [split [string trim $text]] 0] 8]]
    switch -- $topic {
        temp - temperature {
            say $nick $chan "\002temp\002 !temp !c !f !k - scales: c f k r re - e.g. !f 98.6 | !c 21 f | !temp 300k c"
        }
        money - cur - currency {
            # The old text hardcoded "about 160 currencies" and said nothing
            # about (approx) -- which is the one thing a user needs to know
            # before acting on a number. Report what is actually loaded.
            say $nick $chan "\002money\002 !cur !usd !money !rate - e.g. !usd 100 eur | !cur 100 eur jpy | !rate zar - [array size rates] currencies on file"
            say $nick $chan "\002money source\002 $ratesource. A reply marked \002(approx)\002 used the built-in table for at least one of its codes, not a live rate - check it before you spend anything. !rate with no code shows the source."
        }
        mass - weight {
            say $nick $chan "\002mass\002 !mass !weight !lb !kg - e.g. !lb 12 | !mass 12 lb kg | !mass 1 st"
            say $nick $chan "\002mass units\002 [join $ulist(mass) { }]"
        }
        dist - distance - len - length {
            say $nick $chan "\002distance\002 !dist !len !mi !km - e.g. !mi 5 | !km 10 | !dist 100 ft m | !dist 26.2 mi km"
            say $nick $chan "\002distance units\002 [join $ulist(dist) { }]"
        }
        vol - volume - liquid {
            say $nick $chan "\002liquid\002 !vol !liquid !gal !litre - e.g. !gal 1 | !litre 2 | !vol 500 ml floz"
            say $nick $chan "\002liquid units\002 [join $ulist(vol) { }] - gal qt pt cup floz are US, uk* are imperial"
        }
        default {
            say $nick $chan "\002convert\002 !temp !c !f !k | !cur !usd !money !rate | !mass !weight !lb !kg | !dist !len !mi !km | !vol !liquid !gal !litre | !converthelp"
            say $nick $chan "e.g. !f 98.6 | !usd 100 eur | !mass 12 lb kg | !mi 5 | !vol 1 gal l - units per topic: !converthelp <temp|money|mass|dist|vol>"
            say $nick $chan "Same commands work by /msg too, without the ! - e.g. /msg $::botnick temp 100 f"
            say $nick $chan "Replies: cfg reply-mode channel (public), notice (private notice), or msg (private message) to reduce channel flooding."
            # Volume defaults to US measure, which is the classic silently
            # wrong answer in this whole script -- worth calling out here.
            say $nick $chan "Volume is \002US\002 by default: gal qt pt cup floz tbsp tsp. Imperial measures are the uk* units - !vol 1 ukgal l. Money replies marked (approx) are from the built-in table, not a live rate."
        }
    }
    return 1
}

# ================================================================== BIND WRAPPERS

proc pub_temp {n u h c t} { do_temp $n $u $c $t ""  }
proc pub_c    {n u h c t} { do_temp $n $u $c $t c   }
proc pub_f    {n u h c t} { do_temp $n $u $c $t f   }
proc pub_k    {n u h c t} { do_temp $n $u $c $t k   }
proc pub_cur  {n u h c t} { do_cur  $n $u $c $t     }
proc pub_rate {n u h c t} { do_rate $n $u $c $t     }
proc pub_mass {n u h c t} { do_unit $n $u $c $t mass ""   }
proc pub_lb   {n u h c t} { do_unit $n $u $c $t mass lb   }
proc pub_kg   {n u h c t} { do_unit $n $u $c $t mass kg   }
proc pub_dist {n u h c t} { do_unit $n $u $c $t dist ""   }
proc pub_mi   {n u h c t} { do_unit $n $u $c $t dist mi   }
proc pub_km   {n u h c t} { do_unit $n $u $c $t dist km   }
proc pub_vol  {n u h c t} { do_unit $n $u $c $t vol  ""   }
proc pub_gal  {n u h c t} { do_unit $n $u $c $t vol  gal  }
proc pub_ltr  {n u h c t} { do_unit $n $u $c $t vol  l    }
proc pub_help {n u h c t} { do_help $n $u $c $t     }

# [SEC-FIX] msg wrappers were entirely missing even though enabled(),
# sharesenabled(), cfg(msg-needs-chan) and the bind-sweep loop below (which
# already sweeps "msg" alongside "pub") all exist specifically to gate a
# private-message command path. With no `bind msg` ever registered, that
# whole access-control path was unreachable dead code: cfg(msg-needs-chan)
# did nothing, and the documented "convert only works where +convert is set,
# even by /msg" guarantee was never actually enforced because there was
# nothing to enforce it against. These wrappers and the bind loop after them
# complete the feature the rest of the file was already built to protect.
# Eggdrop's msg bind proc signature is {nick host handle text} -- no
# channel -- so each wrapper calls the same do_* used by the pub path with
# chan set to "", which is exactly the code path enabled()/sharesenabled()
# were written for.
proc msg_temp {n u h t} { do_temp $n $u "" $t ""  }
proc msg_c    {n u h t} { do_temp $n $u "" $t c   }
proc msg_f    {n u h t} { do_temp $n $u "" $t f   }
proc msg_k    {n u h t} { do_temp $n $u "" $t k   }
proc msg_cur  {n u h t} { do_cur  $n $u "" $t     }
proc msg_rate {n u h t} { do_rate $n $u "" $t     }
proc msg_mass {n u h t} { do_unit $n $u "" $t mass ""   }
proc msg_lb   {n u h t} { do_unit $n $u "" $t mass lb   }
proc msg_kg   {n u h t} { do_unit $n $u "" $t mass kg   }
proc msg_dist {n u h t} { do_unit $n $u "" $t dist ""   }
proc msg_mi   {n u h t} { do_unit $n $u "" $t dist mi   }
proc msg_km   {n u h t} { do_unit $n $u "" $t dist km   }
proc msg_vol  {n u h t} { do_unit $n $u "" $t vol  ""   }
proc msg_gal  {n u h t} { do_unit $n $u "" $t vol  gal  }
proc msg_ltr  {n u h t} { do_unit $n $u "" $t vol  l    }
proc msg_help {n u h t} { do_help $n $u "" $t     }

proc dcc_convert {handle idx text} {
    variable ratesource
    variable ratelive
    variable rates
    variable tokens
    set args [regexp -all -inline {\S+} $text]
    switch -- [string tolower [lindex $args 0]] {
        refresh {
            # [SEC-FIX] no cooldown: .convert refresh in a loop walked straight
            # past the fetching flag every time a fetch completed and hammered
            # the upstream API from the bot's address. Masters are trusted, but
            # trusted is not the same as rate-limited.
            variable lastrefresh
            if {![info exists lastrefresh]} { set lastrefresh 0 }
            set wait [expr {60 - ([clock seconds] - $lastrefresh)}]
            if {$wait > 0} {
                putdcc $idx "convert: refresh on cooldown, $wait second(s) left"
            } else {
                set lastrefresh [clock seconds]
                fetchrates
                putdcc $idx "convert: refresh requested"
            }
        }
        chans {
            # Convenience listing on top of eggdrop's own per-channel flag --
            # .chanset remains the actual mechanism, this just saves a lookup
            # per channel.
            set out {}
            foreach c [channels] {
                lappend out "$c:[expr {[channel get $c convert] ? {on} : {off}}]"
            }
            if {![llength $out]} {
                putdcc $idx "convert: bot is not on any channels"
            } else {
                putdcc $idx "convert channels: [join $out { }]"
            }
        }
        chanset {
            # Bulk on/off across every channel (or one), built on the same
            # native +convert flag .chanset already edits -- not a parallel
            # toggle system. [SEC] target "*" is expanded from the bot's own
            # live `channels` list, never taken from the caller as a pattern.
            set target [lindex $args 1]
            set state  [string tolower [lindex $args 2]]
            if {$target eq "" || $state eq ""} {
                putdcc $idx "convert: usage .convert chanset <#channel|*> <on|off>"
                return 0
            }
            if {$state ne "on" && $state ne "off"} {
                putdcc $idx "convert: state must be 'on' or 'off'"
                return 0
            }
            set flagop [expr {$state eq "on" ? "+convert" : "-convert"}]
            if {$target eq "*"} {
                set n 0
                foreach c [channels] {
                    catch { channel set $c $flagop }
                    incr n
                }
                putdcc $idx "convert: set $flagop on $n channel(s)"
            } else {
                if {![validchan $target]} {
                    putdcc $idx "convert: not a known channel: $target"
                    return 0
                }
                catch { channel set $target $flagop }
                putdcc $idx "convert: set $flagop on $target"
            }
        }
        default {
            putdcc $idx "convert: source=$ratesource live=$ratelive currencies=[array size rates] tokens=$tokens - subcommands: refresh, chans, chanset <#channel|*> <on|off>"
        }
    }
    return 0
}

# ================================================================== BINDS

setudef flag convert

# [SEC-FIX] the utimer sweep further down exists because "every .rehash stacks
# another one". Binds had no equivalent, and they need the same treatment for
# the same reason. Eggdrop does replace a bind whose type, flags, mask AND proc
# all match, so re-sourcing an unchanged file is harmless -- but change
# cfg(flags) from "-|-" to anything else and rehash, and the old binds stay
# registered beside the new ones, so every trigger fires its handler TWICE (two
# replies, two rate-limit charges, two flood-table writes). Dropping a trigger
# from the lists below leaves it live forever, too. Sweep anything pointing into
# this namespace first, exactly like the timers.
proc unbind_stale {} {
    foreach bt {pub msg time dcc evnt} {
        if {[catch {binds $bt} bl]} { continue }
        foreach b $bl {
            lassign $b t f m h p
            if {[string match "*::convert::*" $p]} {
                catch { unbind $t $f $m $p }
            }
        }
    }
}
unbind_stale

# [SEC-FIX] namespace-delete status: nothing in this file ever ran when the
# namespace itself went away. `namespace delete ::convert` is a normal live-
# unload idiom (as is a script simply being dropped from eggdrop.conf and the
# bot later `.restart`ing into a build that never sources it again), and
# without a hook, deleting the namespace leaves every pub/msg/time/dcc bind
# still registered but now pointing at a nonexistent proc -- every trigger
# after that throws "invalid command name" straight into the bot's error
# handling instead of a normal reply. It also abandons the curl fileevent and
# fd (see fetchcurl) with nothing left alive to close them: a genuine fd/
# subprocess leak, not just a stale bind.
#
# Tcl has no direct "namespace about to be deleted" trace, but deleting a
# namespace deletes every command in it, and command deletion IS traceable.
# A trivial sentinel proc that does nothing, with a delete-trace pointing at
# teardown, turns "namespace delete ::convert" into a clean unbind + fd close
# for free -- it fires exactly once, at exactly the right moment, with no
# extra bind/timer of its own to leak.
#
# [SEC] teardown deliberately does NOT call unbind_stale (or any other proc
# in this namespace). `namespace delete` deletes every command it owns,
# including this one, in unspecified order -- if unbind_stale happened to be
# torn down before the sentinel's delete-trace fires, calling it here would
# error and abort the rest of cleanup. Every operation below uses only
# global/built-in commands (binds, unbind, utimers, killutimer, fileevent,
# close), so teardown keeps working right up to the moment it is itself
# deleted, regardless of deletion order.
proc teardown {args} {
    foreach bt {pub msg time dcc evnt} {
        if {[catch {binds $bt} bl]} { continue }
        foreach b $bl {
            lassign $b t f m h p
            if {[string match "*::convert::*" $p]} { catch { unbind $t $f $m $p } }
        }
    }
    foreach t [utimers] {
        if {[string match "*::convert::*" [lindex $t 1]]} { catch { killutimer [lindex $t 2] } }
    }
    variable curlfd
    if {[info exists curlfd] && $curlfd ne ""} {
        catch { fileevent $curlfd readable {} }
        catch { close $curlfd }
        set curlfd ""
    }
    return 0
}
# [SEC-FIX] a command-delete trace also fires when the traced command is
# *redefined*, not only when it's explicitly deleted -- per-Tcl docs, a
# command being replaced by a new one at the same name counts as deleting the
# old one first. _delete_sentinel's proc body never changes, but re-sourcing
# this file on every rehash still re-runs the `proc` line and would redefine
# it, which would fire the trace and run teardown() in the middle of a
# rehash -- unbinding everything, killing the pending 20s startup utimer, and
# closing curlfd out from under an in-flight fetch. That is precisely the
# rehash-safety the state-init guards above this file exist to prevent.
# Create the sentinel and attach the trace exactly once, ever; on every
# subsequent rehash this whole block is skipped and the original trace (still
# attached to the still-live command) simply carries forward untouched.
if {[info commands [namespace current]::_delete_sentinel] eq ""} {
    proc _delete_sentinel {} {}
    trace add command [namespace current]::_delete_sentinel delete [namespace current]::teardown
}

# `.restart` throws this Tcl interpreter away and builds a new one (same
# process). Close an in-flight curl fetch explicitly on prerestart so the pipe
# is torn down cleanly and curl exits, rather than leaving it to interpreter
# teardown. Deliberately NOT bound to prerehash: an in-flight fetch is
# designed to survive a rehash (see the state-init comments above).
bind evnt - prerestart [namespace current]::teardown

# [SEC-FIX] cfg(flags) is interpolated straight into every bind below. cfgnum
# validates the numeric settings but runs AFTER this point and never looked at
# this one, so a typo here threw at load time -- after some binds had already
# been registered, leaving the script half-bound with no clear error.
if {![regexp {^[-A-Za-z&|]{1,32}$} $cfg(flags)]} {
    putlog "convert.tcl: cfg(flags) '[logsafe $cfg(flags) 32]' is not a valid flag string - using -|-"
    set cfg(flags) "-|-"
}
if {[lsearch -exact {channel notice msg privmsg} [string tolower $cfg(reply-mode)]] < 0} {
    # fall back to the private default, not to public channel replies
    putlog "convert.tcl: invalid reply-mode '[logsafe $cfg(reply-mode) 32]' - using notice"
    set cfg(reply-mode) "notice"
}

foreach {trigger handler} {
    !temp     pub_temp    !c        pub_c       !f        pub_f
    !k        pub_k       !cur      pub_cur     !usd      pub_cur
    !money    pub_cur     !rate     pub_rate    !mass     pub_mass
    !weight   pub_mass    !lb       pub_lb      !kg       pub_kg
    !dist     pub_dist    !len      pub_dist    !length   pub_dist
    !mi       pub_mi      !miles    pub_mi      !km       pub_km
    !vol      pub_vol     !liquid   pub_vol     !gal      pub_gal
    !gallon   pub_gal     !litre    pub_ltr     !liter    pub_ltr
    !converthelp pub_help
} {
    bind pub $cfg(flags) $trigger [namespace current]::$handler
}

# [SEC-FIX] see the msg_* wrappers above: this loop was missing entirely, so
# every /msg command described by cfg(msg-needs-chan) and enforced by
# sharesenabled() had no trigger to invoke it through. Bare command words
# (no ! prefix), matching how a msg command is normally addressed to the
# bot rather than typed in a channel.
foreach {trigger handler} {
    temp      msg_temp    c         msg_c       f         msg_f
    k         msg_k       cur       msg_cur     usd       msg_cur
    money     msg_cur     rate      msg_rate    mass      msg_mass
    weight    msg_mass    lb        msg_lb      kg        msg_kg
    dist      msg_dist    len       msg_dist    length    msg_dist
    mi        msg_mi      miles     msg_mi      km        msg_km
    vol       msg_vol     liquid    msg_vol     gal       msg_gal
    gallon    msg_gal     litre     msg_ltr     liter     msg_ltr
    converthelp msg_help
} {
    bind msg $cfg(flags) $trigger [namespace current]::$handler
}


bind time -   "30 * * * *" [namespace current]::cron
bind dcc  m|- convert      [namespace current]::dcc_convert

# ================================================================== INIT

# [SEC] a non-numeric or absurd config value would otherwise throw inside
# a bind handler (expr on a string) or disable the rate limiter entirely.
proc cfgnum {key def lo hi {int 1}} {
    variable cfg
    set v $cfg($key)
    if {$int} {
        if {![string is integer -strict $v]} { set v $def }
    } else {
        if {![string is double -strict $v]} { set v $def }
    }
    if {$v < $lo} { set v $lo }
    if {$v > $hi} { set v $hi }
    set cfg($key) $v
}
cfgnum flood-seconds  4      0 3600
cfgnum burst          10     1 100
cfgnum refill-per-sec 1      1 10
cfgnum help-cost      3      1 50
cfgnum max-reply      400   80 450
cfgnum max-bytes      524288 1024 8388608
cfgnum max-currencies 400    10 2000
cfgnum msg-needs-chan 1      0 1
cfgnum allow-curl     1      0 1
cfgnum allow-tcltls   1      0 1
cfgnum auto-refresh   1      0 1

# [SEC] drop our own timers first, or every .rehash stacks another one
foreach t [utimers] {
    if {[string match "*::convert::*" [lindex $t 1]]} {
        catch {killutimer [lindex $t 2]}
    }
}

loadfallback
# First load, or no live feed yet: fetch shortly. A .rehash with live rates
# already in memory doesn't need to hit the API again (the :30 cron refreshes).
if {!$ratelive} { utimer 20 [namespace current]::fetchrates }

putlog "convert.tcl v4.3 loaded - temp/money/mass/dist/vol - !converthelp (.chanset #chan +convert) - also by /msg, no ! prefix"

}
# end namespace convert
