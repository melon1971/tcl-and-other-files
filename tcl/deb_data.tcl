# Copyright (C) 2026 seantmelon1971@gmail.com
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

# deb_data.tcl
#
# Reference data for !debhelp, covering Debian, sourced from:
#   Debian FAQ       - https://www.debian.org/doc/manuals/debian-faq/index.en.html
#   Debian Reference - https://www.debian.org/doc/manuals/debian-reference/index.en.html
#   Debian Docs      - https://www.debian.org/doc/
#
# This file contains ONLY data. Edit/add topics here without touching the
# bot logic in debhelp.tcl.
#
#   set ::debian_help(<topic>) {
#       {command - description}
#       {command - description}
#       ...
#   }
#
# Also set ::debian_topic_desc(<topic>) to a one-line description shown
# when listing topics, and ::debian_topic_chapter(<topic>) to note which
# manual/chapter it corresponds to.
#
# Optionally set ::debian_help_detail(<topic>) to a list PARALLEL to
# ::debian_help(<topic>) -- same length, same order -- where each element
# is the in-depth write-up for the entry at that same index, or {} if no
# write-up has been added for that entry yet. This powers
# "!debhelp <topic> <command>" (e.g. "!debhelp users sudo"), which shows
# just that one command's write-up instead of the whole topic's one-line
# summaries. A write-up can contain embedded newlines (\n) to be sent as
# multiple lines. If you add a new entry to ::debian_help(<topic>), either
# add a matching detail element at the same position (even {} as a
# placeholder) or leave the detail list short -- show_command falls back
# to the plain one-liner for any index past the end of the detail list.

array set ::debian_help {}
array set ::debian_topic_desc {}
array set ::debian_topic_chapter {}
array set ::debian_help_detail {}

# ---------------------------------------------------------------------
# Debian FAQ - About Debian / Getting Debian
# ---------------------------------------------------------------------
set ::debian_topic_desc(about)   "What Debian is, releases, and where to get it"
set ::debian_topic_chapter(about) "Debian FAQ Ch. 1-2 - About Debian / Getting Debian"
set ::debian_help(about) {
    {cat /etc/debian_version - Show the installed Debian version}
    {cat /etc/os-release - Show OS identification details}
    {lsb_release -a - Show Debian release/codename info}
    {Release codenames - Debian releases use Toy Story codenames; current stable is Trixie (13), testing is Forky (14), and unstable/sid is rolling development}
    {uname -a - Show kernel and architecture info}
}
set ::debian_help_detail(about) {
    {The single canonical version file for the base Debian release. On stable it shows a full point release like 13.1; on testing/unstable it may just show the codename or "trixie/sid" since those don't have a fixed point-release number.}
    {A standardized (freedesktop.org) file most modern Linux distros ship, with fields like NAME, VERSION_ID, VERSION_CODENAME, and PRETTY_NAME. Scripts should prefer this over /etc/debian_version, since the field format stays consistent across distros, not just Debian.}
    {Shows Distributor ID, Description, Release number, and Codename together in one command. Needs the lsb-release package (usually preinstalled). Use "lsb_release -c" if you just want the codename, e.g. trixie, or "-r" for just the release number.}
    {Debian names its releases after characters from the Pixar Toy Story films. As of the Trixie (13) stable release, testing is Forky (14) and unstable is permanently called "sid" (it never becomes a stable release itself, packages just flow through it). oldstable and oldoldstable point at the previous couple of releases as they age out of support.}
    {Prints kernel name, hostname, kernel release/version string, and CPU architecture all in one line. It reports the running kernel, not the Debian release itself -- a Trixie system and a Bookworm system can show very similar uname output if they share a kernel.}
}

# ---------------------------------------------------------------------
# Debian Reference Ch. 2 - Debian package management
# ---------------------------------------------------------------------
set ::debian_topic_desc(apt)   "Package management with APT (apt/apt-get/apt-cache)"
set ::debian_topic_chapter(apt) "Debian Reference Ch. 2 - Debian package management"
set ::debian_help(apt) {
    {apt autoremove - Remove no-longer-needed dependency packages}
    {apt full-upgrade - Upgrade, allowing package removals if needed}
    {apt install <pkg> - Install a package}
    {apt list --installed - List installed packages}
    {apt purge <pkg> - Remove a package and its config files}
    {apt remove <pkg> - Remove a package, keeping config files}
    {apt search <term> - Search package names/descriptions}
    {apt show <pkg> - Show details about a package}
    {apt update - Refresh the local package index}
    {apt upgrade - Upgrade all installed packages}
    {apt-cache policy <pkg> - Show available/installed versions and pin priority}
    {apt-mark hold <pkg> / apt-mark unhold <pkg> - Prevent/allow a package from being upgraded}
    {dpkg --configure -a - Resume/fix interrupted package configuration}
    {dpkg -i <file.deb> - Install a local .deb package file}
    {dpkg -l - List all installed packages (low-level)}
    {dpkg -L <pkg> - List files installed by a package}
    {dpkg -S <file> - Find which package owns a file}
}
set ::debian_help_detail(apt) {
    {Removes packages that were only ever pulled in as a dependency and are no longer needed by anything currently installed. Safe to run after upgrades or removals; add --purge to also delete their leftover config files.}
    {Like "apt upgrade" but will also remove packages when that's necessary to bring in the newer versions (the modern name for the old apt-get dist-upgrade). This is the recommended command for security updates and moving between point releases.}
    {Installs a package and pulls in any missing dependencies automatically. Pin an exact version with "apt install pkg=1.2.3-1", or install several packages in one go with "apt install pkg1 pkg2 pkg3".}
    {Lists every package currently installed with its version and architecture. Pipe through grep to check for one in particular, e.g. "apt list --installed | grep nginx".}
    {Removes both the package and its configuration/state files for a fully clean uninstall. Follow up with "apt autoremove" to also drop any dependency packages that are now unused.}
    {Uninstalls a package's files but leaves its configuration under /etc in place, so reinstalling later restores your old settings. Add --purge (or use "apt purge") if you want the configs gone too.}
    {Searches package names and descriptions in your local apt cache (built by "apt update") for a keyword, case-insensitively. Useful for finding the actual package name when you only know roughly what you're after, e.g. "apt search pdf viewer".}
    {Prints a package's metadata -- version, maintainer, dependencies, description, and download size -- without installing anything. Good for double-checking you've got the right package before running apt install.}
    {Downloads the latest package indices from every repository listed in your sources -- it does not install or upgrade anything by itself. Run this before install/upgrade/search so apt knows about current versions; it's always safe to run.}
    {Installs newer versions of packages you already have, but only if doing so needs no other package removed. If a needed change would require removing an installed package, apt upgrade skips that package and tells you to run full-upgrade instead.}
    {Shows every version of a package apt currently knows about across ALL configured sources, which one (if any) is installed, and the pin priority apt would choose. The main tool for debugging "why won't this upgrade" or repository/pinning conflicts.}
    {"apt-mark hold <pkg>" tells apt/dpkg to never upgrade or remove that package automatically, even during a full-upgrade -- handy for pinning a known-good version. "apt-mark unhold <pkg>" reverses it, and "apt-mark showhold" lists everything currently held.}
    {Finishes configuring any packages left half-installed, most often after an interrupted apt/dpkg run (power loss, Ctrl-C, a full disk). This is usually the very first thing to try when apt refuses to run and mentions a previous interrupted operation.}
    {Installs a .deb file you downloaded or built manually, rather than one fetched through apt. It will NOT resolve missing dependencies on its own -- if it complains about unmet deps, follow up with "apt --fix-broken install".}
    {Lists every package dpkg knows about, with a two-letter status column (ii = installed, rc = removed but config remains, un = never installed, etc). Lower-level than "apt list" and works even with no apt cache built yet.}
    {Lists every file path a specific installed package placed on the filesystem. Handy for finding where a package's binaries, configs, or docs actually ended up.}
    {The reverse of dpkg -L: given a file path, tells you which installed package owns it. Very useful when you find a stray file or config and want to know what put it there.}
}

# ---------------------------------------------------------------------
# Debian Reference - Building/installing from source and dpkg-dev
# ---------------------------------------------------------------------
set ::debian_topic_desc(build)   "Building Debian packages from source"
set ::debian_topic_chapter(build) "Debian Reference Ch. 2.6 / Debian New Maintainers' Guide"
set ::debian_help(build) {
    {apt build-dep <pkg> - Install build dependencies for a source package}
    {apt source <pkg> - Download a package's source}
    {debuild -us -uc - Build a .deb using debuild (wraps dpkg-buildpackage)}
    {dh_make - Bootstrap Debian packaging files for a new source tree}
    {dpkg-buildpackage -us -uc - Build a .deb from a source package tree}
    {lintian <file.deb> - Check a package for policy/packaging issues}
}
set ::debian_help_detail(build) {
    {Installs every package needed to compile a given source package, as declared in its control file, saving you from hunting down build dependencies by hand. Requires deb-src lines to be present (and "apt update" run) in your sources.}
    {Downloads a package's source (.orig.tar, .debian.tar, .dsc) and unpacks it into the current directory; also requires deb-src entries. The usual starting point for reading, patching, or rebuilding a Debian package's source.}
    {A convenience wrapper around dpkg-buildpackage that also runs lintian on the result automatically and handles some environment setup for you; "-us -uc" has the same meaning as above (skip signing).}
    {Bootstraps the debian/ directory (control, rules, changelog, etc) for a new source tree using debhelper templates -- the usual starting point when packaging upstream software for Debian for the first time.}
    {Builds a .deb from an unpacked source tree. "-us -uc" skips GPG-signing the resulting .dsc/.changes files, which you don't need for a purely local build. The finished .deb(s) land in the parent directory, not inside the source tree itself.}
    {Checks a built .deb (or a source package) against Debian Policy and packaging best practices, flagging errors and warnings with explanatory tags. Standard practice before uploading or distributing a package you've built.}
}

# ---------------------------------------------------------------------
# Debian Reference - X11 / Desktop
# ---------------------------------------------------------------------
set ::debian_topic_desc(desktop)   "X11 and desktop environments"
set ::debian_topic_chapter(desktop) "Debian Reference Ch. 7-8 - X window system / desktop"
set ::debian_help(desktop) {
    {apt install task-gnome-desktop - Install the GNOME desktop task metapackage}
    {apt install task-kde-desktop - Install the KDE Plasma desktop task metapackage}
    {apt install task-xfce-desktop - Install the Xfce desktop task metapackage}
    {startx - Start X using ~/.xinitrc (rarely needed with a display manager)}
    {systemctl status gdm3 - Check the GDM display manager's status}
    {update-alternatives --config x-session-manager - Choose the default desktop session}
}
set ::debian_help_detail(desktop) {
    {Installs GNOME along with a standard set of accompanying applications, via Debian's "task" metapackage system. GNOME is the default desktop offered by Debian's graphical installer.}
    {Installs the KDE Plasma desktop environment and its standard application set as a Debian task metapackage.}
    {Installs the lighter-weight Xfce desktop environment, a common choice for older hardware or minimal graphical installs.}
    {Manually starts an X session using ~/.xinitrc (or the system default) from a text console, without going through a display manager. Rarely needed on a normal desktop install since a display manager (GDM/SDDM/LightDM) usually starts X automatically at boot.}
    {Checks whether the GNOME Display Manager service is running -- useful when a machine boots to a text console instead of a graphical login screen. Swap in the relevant unit name (sddm, lightdm) if the system uses KDE's or another display manager instead.}
    {Lets you choose which installed session/window manager is used by default when more than one is installed, via Debian's alternatives system. The same "update-alternatives --config <name>" pattern works for other swappable defaults too, like editor or java.}
}

# ---------------------------------------------------------------------
# Debian Reference Ch. 9 - Data management (disks/filesystems)
# ---------------------------------------------------------------------
set ::debian_topic_desc(disks)   "Disks, partitions, and filesystems"
set ::debian_topic_chapter(disks) "Debian Reference Ch. 9 - Data management"
set ::debian_help(disks) {
    {/etc/fstab - Persistent filesystem mount configuration}
    {df -h - Show disk space usage}
    {du -sh <dir> - Show total size of a directory}
    {fdisk -l - List disk partitions}
    {fsck <device> - Check and repair a filesystem}
    {lsblk - List block devices and mount points}
    {mkfs.ext4 <device> - Create an ext4 filesystem on a partition}
    {mount <device> <mountpoint> - Mount a filesystem}
    {umount <mountpoint> - Unmount a filesystem}
}
set ::debian_help_detail(disks) {
    {Defines filesystems to mount automatically at boot: device (often referenced by UUID rather than /dev/sdX, since device letters can shift), mountpoint, filesystem type, and options. Test an edit with "mount -a" before rebooting -- a bad fstab line can stop the system from booting cleanly.}
    {Shows disk space used/available per mounted filesystem in human-readable units. The "-h" flag is what turns raw byte counts into readable G/M sizes.}
    {Shows the total disk usage of a directory and everything under it, summarized to one human-readable number. Drop the "-s" to get a full per-subdirectory breakdown instead of just the total.}
    {Lists partition tables in detail for all disks, or one if you name a device -- including partition type and sector boundaries. For GPT disks, "gdisk -l" or "parted <device> print" surfaces some details fdisk doesn't.}
    {Checks a filesystem for errors and can repair them. Should only be run on an unmounted filesystem (or read-only root at boot) -- running it on a live, mounted filesystem risks corrupting data. Debian normally schedules a check automatically at boot after a set number of mounts or elapsed time via tune2fs settings.}
    {Shows a tree of block devices (disks and their partitions) with size, type, and current mount point. The quickest way to answer "what disks/partitions does this machine actually have".}
    {Formats a partition or whole disk with the ext4 filesystem, erasing anything already on it. Double-check the device name (e.g. /dev/sdb1, not /dev/sdb) with lsblk first -- this step is not reversible.}
    {Attaches a filesystem to a directory so its contents become accessible there; the mountpoint directory must already exist. This mount does NOT survive a reboot unless it's also added to /etc/fstab.}
    {Detaches a mounted filesystem. Fails with "target is busy" if a process still has open files on it -- check with "lsof +D <mountpoint>" or "fuser -m <mountpoint>" to find and stop the culprit.}
}

# ---------------------------------------------------------------------
# Debian Reference Ch. 10 - Kernel and hardware
# ---------------------------------------------------------------------
set ::debian_topic_desc(kernel)   "Kernel, modules, and hardware info"
set ::debian_topic_chapter(kernel) "Debian Reference Ch. 10 - Kernel"
set ::debian_help(kernel) {
    {apt install linux-image-amd64 - Install the current stable kernel meta-package}
    {dmesg - Show kernel ring buffer messages}
    {lsmod - List loaded kernel modules}
    {lspci - List PCI hardware}
    {lsusb - List USB hardware}
    {modprobe -r <module> - Unload a kernel module}
    {modprobe <module> - Load a kernel module}
    {uname -r - Show the running kernel version}
}
set ::debian_help_detail(kernel) {
    {Installs (or upgrades) the default kernel meta-package for 64-bit PCs. It depends on the latest actual linux-image-<version>-amd64 package for your Debian release, so a normal "apt upgrade" brings in new kernel point releases automatically once this is installed.}
    {Shows the kernel ring buffer: boot messages, hardware detection, and driver/hardware errors. Add "-T" for human-readable timestamps, or pipe through "| tail" to see just the most recent entries -- often the first place to look after a hardware or driver problem.}
    {Lists kernel modules (drivers) currently loaded, with their size and what else depends on them. Cross-reference with "modinfo <module>" for details about a specific one.}
    {Lists PCI/PCIe devices (GPUs, network cards, controllers, etc) with vendor/device IDs. Add "-k" to also show which kernel driver is currently handling each device.}
    {Lists currently connected USB devices with vendor/product IDs. Add "-v" for very detailed, verbose per-device descriptor info.}
    {Unloads a module, but only if nothing currently depends on it -- check the "Used by" column in lsmod first. Fails safely rather than yanking a module that's still in use.}
    {Loads a kernel module and anything it depends on, referenced by module name (not the .ko filename). This only persists until reboot unless you also add the module name to /etc/modules or a file under /etc/modules-load.d/.}
    {Prints just the running kernel's version/release string, e.g. 6.12.0-amd64. The way to confirm a kernel upgrade actually took effect after rebooting.}
}

# ---------------------------------------------------------------------
# Debian Reference Ch. 5 - Network setup
# ---------------------------------------------------------------------
set ::debian_topic_desc(network)   "Network configuration"
set ::debian_topic_chapter(network) "Debian Reference Ch. 5 - Network setup"
set ::debian_help(network) {
    {/etc/network/interfaces - Legacy static network config (ifupdown)}
    {ip addr show - Show network interfaces and addresses}
    {ip route show - Show the routing table}
    {nmcli connection up <name> - Bring up a NetworkManager connection}
    {nmcli device status - Show NetworkManager device status}
    {ping <host> - Test network connectivity}
    {resolvectl status - Show current DNS resolver configuration (systemd-resolved)}
    {ss -tulpn - Show listening sockets and owning processes}
}
set ::debian_help_detail(network) {
    {The legacy ifupdown static network-config file, still used on servers and minimal installs that don't run NetworkManager. Desktop installs with NetworkManager typically leave this file alone and manage connections through nmcli/the GUI instead.}
    {Lists every network interface with its IPv4/IPv6 addresses and UP/DOWN state -- the modern replacement for the old "ifconfig". "ip a" is a common shorthand for the same command.}
    {Displays the kernel's routing table, including the default gateway. The usual next step when you have an IP address but no working internet -- check whether a default route even exists.}
    {Activates a saved NetworkManager connection profile by name (as listed by "nmcli connection show"). Use "nmcli connection down <name>" with the same name to deactivate it again.}
    {Shows every device NetworkManager manages, its type, and connection state -- the CLI equivalent of the GUI network icon, and a good starting point before using the more specific "nmcli connection" commands.}
    {Sends ICMP echo requests to test basic reachability and latency; on Debian it runs until you Ctrl-C it (unlike some other OSes' ping, which stops after a handful by default). Add "-c 4" to send exactly 4 and stop automatically.}
    {Shows the DNS servers and search domains currently in effect per interface, as managed by systemd-resolved. Replaces manually inspecting /etc/resolv.conf, which on modern Debian is often just a stub/symlink rather than the real config.}
    {Lists listening TCP/UDP sockets along with the owning process name and PID -- the modern replacement for "netstat -tulpn". Handy for answering "what's bound to port 8080 on this box".}
}

# ---------------------------------------------------------------------
# Debian Reference Ch. 2 - Package repositories / sources.list
# ---------------------------------------------------------------------
set ::debian_topic_desc(sources)   "APT sources, repositories, and pinning"
set ::debian_topic_chapter(sources) "Debian Reference Ch. 2.2 - Package repositories"
set ::debian_help(sources) {
    {/etc/apt/preferences.d/ - APT pinning configuration to prefer/avoid certain sources}
    {/etc/apt/sources.list - Main APT repository configuration file}
    {/etc/apt/sources.list.d/*.list - Additional per-repository source files}
    {apt update - Reload sources after editing sources.list}
    {apt-add-repository <repo> - Add a repository (from software-properties-common)}
    {apt-key / /etc/apt/trusted.gpg.d/ - Legacy vs current APT signing-key storage}
}
set ::debian_help_detail(sources) {
    {Holds APT pinning rules that raise or lower a repository or specific package's priority -- e.g. preferring testing packages for one application while staying on stable for everything else. Priority 1001+ forces even a downgrade; a negative priority blocks that version entirely.}
    {The traditional file listing your APT repositories, one "deb" line per source: URL, suite/codename, and components like main/contrib/non-free/non-free-firmware. Newer Debian installs increasingly move entries out of here and into sources.list.d instead.}
    {Each file here adds its own repository (in either the classic one-line or newer deb822 .sources format), keeping third-party or extra sources cleanly separated from the base install's list. Tools like apt-add-repository typically write new files here rather than editing sources.list directly.}
    {Re-reads sources.list(.d) and re-downloads the package indices. Needed any time you've added, removed, or edited a repository file, or apt will keep working from the old, now-stale index.}
    {A convenience wrapper (from the software-properties-common package, not installed by default on a minimal system) that appends a repository line and can fetch its signing key for you, saving a manual edit.}
    {apt-key is deprecated. The current approach is to drop a repository's GPG key as its own file under /etc/apt/trusted.gpg.d/, or reference a keyring explicitly with "signed-by=" in the source line -- either way avoids one repository's key implicitly being trusted for every other repository too.}
}

# ---------------------------------------------------------------------
# Debian Reference Ch. 6 - Network applications (SSH, mail, etc.)
# ---------------------------------------------------------------------
set ::debian_topic_desc(ssh)   "OpenSSH client and server basics"
set ::debian_topic_chapter(ssh) "Debian Reference Ch. 6 - Network applications"
set ::debian_help(ssh) {
    {/etc/ssh/sshd_config - SSH server configuration file}
    {apt install openssh-server - Install the SSH server}
    {scp file user@host:/path - Copy a file over SSH}
    {ssh user@host - Connect to a remote host}
    {ssh-copy-id user@host - Copy your public key to a remote host}
    {ssh-keygen -t ed25519 - Generate an SSH key pair}
    {systemctl enable --now ssh - Enable and start the SSH service}
}
set ::debian_help_detail(ssh) {
    {The server-side SSH daemon config: Port, PermitRootLogin, PasswordAuthentication, AllowUsers, and so on. Always run "sshd -t" to check syntax, and keep an existing session open, before restarting ssh after an edit -- a bad config can lock you out.}
    {Installs the SSH daemon (sshd) so this machine can accept incoming SSH connections. openssh-client (for making outgoing "ssh" connections) is already installed by default on most Debian systems.}
    {Copies a file to (or, with the arguments reversed, from) a remote host over SSH. For syncing whole directories or resuming interrupted transfers, rsync over ssh ("rsync -e ssh") is usually a better tool.}
    {Opens an interactive shell on a remote host over SSH. Add "-p <port>" for a non-default port, or "-i keyfile" to authenticate with a specific private key instead of the default one.}
    {Appends your public key to a remote account's ~/.ssh/authorized_keys over SSH -- the easiest way to set up key-based login without manually editing files. It prompts for that account's password once; after that, key auth works.}
    {Generates a new SSH key pair; ed25519 is the currently recommended algorithm -- smaller and faster than RSA at an equivalent security level. Keys land in ~/.ssh/id_ed25519 (private, keep this secret) and id_ed25519.pub (public, safe to share) by default.}
    {Enables sshd to start automatically at boot AND starts it right now, in one command. Note the unit is named "ssh" on Debian, not "sshd" as on some other distros.}
}

# ---------------------------------------------------------------------
# Debian Reference Ch. 3 - System initialization (boot/systemd)
# ---------------------------------------------------------------------
set ::debian_topic_desc(systemd)   "Service and boot management with systemd"
set ::debian_topic_chapter(systemd) "Debian Reference Ch. 3 - The Debian system, from the bottom up"
set ::debian_help(systemd) {
    {journalctl -u <unit> - Show logs for a specific unit}
    {journalctl -xe - Show recent logs with extra context, for troubleshooting}
    {systemctl daemon-reload - Reload systemd unit files after editing}
    {systemctl disable <unit> - Disable a service at boot}
    {systemctl enable <unit> - Enable a service at boot}
    {systemctl list-units --type=service - List active services}
    {systemctl restart <unit> - Restart a service}
    {systemctl start <unit> - Start a service now}
    {systemctl status <unit> - Show a service's current status}
    {systemctl stop <unit> - Stop a service now}
}
set ::debian_help_detail(systemd) {
    {Shows the systemd journal filtered to just one unit, oldest entries first. Add -f to follow it live as new lines arrive, or --since "today" (or another time expression) to limit the range shown.}
    {-e jumps straight to the end of the journal (most recent entries); -x adds extra explanatory context/catalog text for certain error codes. The standard first command to run right after something has just failed to start.}
    {Tells systemd to re-read unit files from disk after you've hand-edited or added one -- without this, systemd keeps using its old in-memory copy of that unit's configuration. It does not restart any services by itself; follow with "systemctl restart <unit>" if needed.}
    {Removes the boot-time symlinks so the service stops auto-starting, but doesn't stop it if it's currently running. Pair with "stop", or use "systemctl disable --now <unit>".}
    {Creates the symlinks so the service starts automatically at boot, but does NOT start it right now. Use "systemctl enable --now <unit>" to do both in one command.}
    {Lists every currently loaded service unit and its state (running, exited, failed, etc). Add --all to also see inactive/dead units that are still loaded but not running.}
    {Stops then starts a service in one step -- the standard way to apply a changed configuration file. If the unit supports it, "systemctl reload <unit>" applies config changes without dropping active connections.}
    {Starts a service right now, for this boot only -- it does not change whether the service starts automatically after a reboot. Pair with "enable" (or use "enable --now") if you also want it to persist across reboots.}
    {Shows whether a unit is active/inactive/failed, its recent log lines, main PID, and cgroup CPU/memory info. The first thing to check whenever a service "isn't working".}
    {Stops a running service immediately. Like start, this only affects the current session; it doesn't change whether the unit is enabled at boot.}
}

# ---------------------------------------------------------------------
# Debian FAQ - Common troubleshooting / support
# ---------------------------------------------------------------------
set ::debian_topic_desc(troubleshoot)   "Common troubleshooting and support resources"
set ::debian_topic_chapter(troubleshoot) "Debian FAQ Ch. 7-9 - Basics of the Debian package management system / Contacting"
set ::debian_help(troubleshoot) {
    {apropos <keyword> - Search man page descriptions by keyword}
    {apt --fix-broken install - Attempt to fix broken package dependencies}
    {apt-get check - Verify the package database for consistency}
    {dpkg --audit - Search for broken/partially-installed packages}
    {dpkg --configure -a - Resume interrupted package configuration}
    {man <command> - Read a command's manual page}
    {reportbug <pkg> - File a bug report against a Debian package}
}
set ::debian_help_detail(troubleshoot) {
    {Searches man page names and short descriptions for a keyword -- useful when you know roughly what you want to do but not the exact command name. Equivalent to "man -k <keyword>".}
    {Attempts to resolve broken dependencies (e.g. left over from a manual "dpkg -i" or an interrupted install), removing or installing packages as needed; the modern equivalent of the old "apt-get -f install". Run it with no other package name arguments.}
    {Verifies that the package database is internally consistent (no broken dependency graph) without downloading or installing anything -- a quick sanity check when apt is behaving oddly.}
    {Scans for packages left in a broken/partially-installed state and reports what it finds, without necessarily fixing anything by itself. Often the first diagnostic step before running dpkg --configure -a or apt --fix-broken install.}
    {Finishes configuring every package left half-installed, typically after an interrupted apt/dpkg operation. Usually the very first thing to try when apt refuses to proceed and mentions a previous interrupted run.}
    {Opens the full manual page for a command, covering every option and behavior in detail; press "q" to quit, "/word" to search within the page. The definitive reference to go to beyond any one-line summary here.}
    {Interactively walks you through filing a bug report against a Debian package straight to the official Bug Tracking System (BTS), gathering relevant system info automatically along the way. The standard, preferred way to report Debian package bugs rather than emailing maintainers directly.}
}

# ---------------------------------------------------------------------
# Debian Reference - User and permission management
# ---------------------------------------------------------------------
set ::debian_topic_desc(users)   "User, group, and permission management"
set ::debian_topic_chapter(users) "Debian Reference Ch. 4 - Authentication"
set ::debian_help(users) {
    {addgroup <name> - Add a group}
    {adduser <name> - Interactively add a new user (Debian-friendly wrapper)}
    {passwd <name> - Change a user's password}
    {su -l <name> - Switch to another user with a login shell (shorthand: su - <name>)}
    {sudo <command> - Run a command as another user (commonly root)}
    {useradd -m <name> - Add a user with a home directory (low-level)}
    {userdel -r <name> - Delete a user and their home directory}
    {usermod -aG <group> <name> - Add a user to a supplementary group}
    {visudo - Safely edit /etc/sudoers}
}
set ::debian_help_detail(users) {
    {Debian's interactive wrapper for creating a new group, the group equivalent of adduser. The lower-level, non-interactive tool is "groupadd <name>".}
    {The Debian-recommended, interactive way to add a user: creates the home directory, sets up a default shell, and prompts for a password and GECOS info (full name, etc) all in one go. It's a friendly wrapper around useradd/passwd/mkdir so you don't have to run each separately.}
    {Sets or changes a user's password interactively. Run as root to change another user's password, or with no argument to change your own. "passwd -l <name>" locks an account (disables password login) instead of deleting it.}
    {Switches to another user's account with a full login shell, loading their environment/profile as if they'd logged in directly. It's the "-l" (or bare "-", as in "su - <name>") that makes it a login shell rather than just changing UID while keeping your current environment. Requires that user's password, unless run as root.}
    {Runs a single command with another user's privileges (root by default), governed by rules in /etc/sudoers, rather than opening a persistent root shell. Unlike some Debian-derivative distros, plain Debian doesn't automatically grant the first user sudo access -- you may need to add them to the sudo group ("usermod -aG sudo <name>") or edit sudoers with visudo first.}
    {The lower-level, non-interactive tool for creating an account. The "-m" is required to actually create a home directory -- without it, none is made. No password is set by default, so run "passwd <name>" afterward or the account can't log in with a password.}
    {Deletes a user account; "-r" also removes their home directory and mail spool. Without "-r" the account disappears but its home directory is left sitting on disk.}
    {Adds a user to an additional (supplementary) group without touching their existing group memberships. The "-a" ("append") is easy to forget -- leaving it off replaces ALL of the user's groups with just the one given, a common footgun. The user usually needs to log out and back in for the new group to take effect.}
    {Edits /etc/sudoers (and files under /etc/sudoers.d/) through a wrapper that syntax-checks the file before saving, so a typo can't lock everyone out of sudo/root. Always use this instead of opening sudoers in a plain text editor.}
}

