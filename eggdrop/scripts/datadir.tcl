# Copyright (C) 2026 Eggdrop Scripts Project
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

# datadir.tcl - one folder for every script's saved data and settings
#
# Each script that keeps a file asks for its own folder:
#     set file [file join [::datadir::dir golf scripts/golf.data*] golf.data]
# That returns <eggdrop>/data/golf, made if missing (only the bot's user can
# read it). The other arguments are old places of the script's files, relative
# to the eggdrop folder (glob patterns allowed). A file found there is moved
# into the folder, unless the folder already has a file of that name: then the
# old one is left alone and logged. Symlinks and other non-plain files are
# never moved.
#
# The scripts load this file by themselves; no "source" line is needed.

namespace eval ::datadir {
	variable serial
	if {![info exists serial]} {set serial 0}
	variable home [file dirname [file dirname [file normalize [info script]]]]
	variable base [file join $home data]
}

proc ::datadir::dir {sub args} {
	variable home
	variable base
	if {![regexp {^[a-zA-Z0-9_-]+$} $sub]} {error "invalid data directory"}
	set d [file join $base $sub]
	ensure_dir $base
	ensure_dir $d
	foreach pat $args {
		if {![regexp {^[a-zA-Z0-9_.*/-]+$} $pat] || [file pathtype $pat] ne "relative" ||
		    ".." in [file split $pat]} {error "invalid migration path"}
		set parent $home
		foreach part [lrange [file split $pat] 0 end-1] {
			set parent [file join $parent $part]
			if {[catch {file type $parent} kind] || $kind ne "directory"} {set parent "";break}
		}
		if {$parent eq ""} continue
		foreach old [glob -nocomplain -directory $parent -- [file tail $pat]] {
			if {[catch {file lstat $old st}] || $st(type) ne "file"} {continue}
			set new [file join $d [file tail $old]]
			if {![catch {file type $new}]} {
				putlog "datadir: $new is already there, left the old $old alone"
				continue
			}
			if {[catch {file rename -- $old $new} err]} {
				putlog "datadir: cannot move $old to $d: $err"
			} else {
				putlog "datadir: moved $old to $d"
			}
		}
	}
	return $d
}

proc ::datadir::ensure_dir {path} {
    if {[catch {file type $path} kind]} {
        file mkdir $path
        set kind [file type $path]
        if {$kind eq "directory"} {file attributes $path -permissions 0700}
    }
    if {$kind ne "directory"} {error "expected a data directory"}
}

proc ::datadir::reader {path {limit 33554432}} {
    if {[file type $path] ne "file" || [file size $path] > $limit} {
        error "state file is oversized or not a regular file"
    }
    set fd [open [file normalize $path] {RDONLY NONBLOCK}]
    try {
        fconfigure $fd -blocking 1
        return $fd
    } on error {msg options} {
        catch {close $fd}
        return -options $options $msg
    }
}

# Return an exclusively created, private sibling for atomic replacement.
# Set the caller's path only after open succeeds, so failure cleanup cannot
# unlink an unrelated file.
proc ::datadir::temp {dest var} {
    variable serial
    upvar 1 $var path
    set path ""
    if {![catch {file type $dest} kind] && $kind ne "file"} {error "invalid state destination"}
    set candidate [file join [file dirname $dest] ".[file tail $dest].[pid].[clock clicks].[incr serial].new"]
    set fd [open $candidate {WRONLY CREAT EXCL} 0600]
    set path $candidate
    return $fd
}

proc ::datadir::commit {path dest} {
    if {![catch {file type $dest} kind] && $kind ne "file"} {error "invalid state destination"}
    file rename -force -- $path $dest
}

# Check the full set of fields before restoring any game variables.
proc ::datadir::check_snapshot {data values arrays} {
    if {[dict get $data version] ne "1" || ![string is wideinteger -strict [dict get $data saved_at]]} {
        error "invalid game version or timestamp"
    }
    foreach section {v a} expected [list $values $arrays] {
        set fields [dict get $data $section]
        if {[lsort [dict keys $fields]] ne [lsort $expected]} {error "unexpected game fields"}
    }
    dict for {key items} [dict get $data a] {
        if {[llength $items] % 2 || [llength $items] > 20000} {error "invalid game array"}
    }
}
