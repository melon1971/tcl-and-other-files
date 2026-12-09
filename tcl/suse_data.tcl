# Copyright (C) 2026 seantmelon1971@gmail.com
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

# suse_data.tcl
#
# Reference data for !susehelp, covering openSUSE, sourced from:
#   openSUSE Documentation Portal      - https://en.opensuse.org/Portal:Documentation
#   openSUSE for Beginners              - https://en.opensuse.org/openSUSE:OpenSUSE_for_beginners
#   openSUSE Leap Reference Guide       - https://doc.opensuse.org/documentation/leap/reference/
#   SDB: Zypper usage                   - https://en.opensuse.org/SDB:Zypper_usage
#   openSUSE Leap Startup/YaST Guide    - https://doc.opensuse.org/documentation/leap/startup/
#
# This file contains ONLY data. Edit/add topics here without touching the
# bot logic in susehelp.tcl.
#
#   set ::suse_help(<topic>) {
#       {command - description}
#       {command - description}
#       ...
#   }
#
# Also set ::suse_topic_desc(<topic>) to a one-line description shown
# when listing topics, and ::suse_topic_chapter(<topic>) to note which
# manual/chapter it corresponds to.
#
# Optionally set ::suse_help_detail(<topic>) to a list PARALLEL to
# ::suse_help(<topic>) -- same length, same order -- where each element
# is the in-depth write-up for the entry at that same index, or {} if no
# write-up has been added for that entry yet. This powers
# "!susehelp <topic> <command>" (e.g. "!susehelp users sudo"), which
# shows just that one command's write-up instead of the whole topic's
# one-line summaries. A write-up can contain embedded newlines (\n) to be
# sent as multiple lines. If you add a new entry to ::suse_help(<topic>),
# either add a matching detail element at the same position (even {} as a
# placeholder) or leave the detail list short -- show_command falls back
# to the plain one-liner for any index past the end of the detail list.

array set ::suse_help {}
array set ::suse_topic_desc {}
array set ::suse_topic_chapter {}
array set ::suse_help_detail {}

# ---------------------------------------------------------------------
# openSUSE for Beginners - About openSUSE / Getting openSUSE
# ---------------------------------------------------------------------
set ::suse_topic_desc(about)   "What openSUSE is, releases (Leap/Tumbleweed), and where to get it"
set ::suse_topic_chapter(about) "openSUSE for Beginners - About openSUSE / Getting openSUSE"
set ::suse_help(about) {
    {cat /etc/os-release - Show OS identification details}
    {get.opensuse.org - Official download page for Leap and Tumbleweed installer media}
    {lsb_release -a - Show distribution/release info, if lsb-release is installed}
    {Releases - Leap is a fixed, point-release distribution built from SUSE Linux Enterprise sources; Tumbleweed is the rolling-release version with continuously updated packages}
    {uname -a - Show kernel and architecture info}
}
set ::suse_help_detail(about) {
    {A standardized (freedesktop.org) file most modern Linux distros ship, with fields like NAME, VERSION_ID, VERSION_CODENAME (or VERSION for Leap point releases), and PRETTY_NAME. The most reliable way to script-detect "is this Leap or Tumbleweed, and which version".}
    {The official entry point for downloading both Leap and Tumbleweed installer ISOs (network/DVD images) as well as pre-built cloud/container images, with install instructions and system requirements for each.}
    {Shows Distributor ID, Description, Release number, and Codename together in one command, if the (optional, not always preinstalled) lsb-release package is present -- "zypper install lsb-release" first if the command isn't found.}
    {Leap tracks SUSE Linux Enterprise's codebase closely and gets a new point release roughly once a year, prioritizing stability -- a good default for servers and production desktops. Tumbleweed ships continuously updated, newer packages via openQA-tested rolling snapshots, trading some stability for staying current -- popular for developers and desktop users who want the latest software.}
    {Prints kernel name, hostname, kernel release/version string, and CPU architecture all in one line. On Tumbleweed the kernel version tends to move quickly since it's a rolling release; on Leap it changes only with periodic kernel updates from SUSE.}
}

# ---------------------------------------------------------------------
# Building/installing from source and RPM packaging
# ---------------------------------------------------------------------
set ::suse_topic_desc(build)   "Building RPM packages from source (rpmbuild/OBS)"
set ::suse_topic_chapter(build) "openSUSE Leap Reference Guide - RPM Build Tools / Build Service"
set ::suse_help(build) {
    {build.opensuse.org - Web frontend for the openSUSE Build Service}
    {osc - Command-line client for the openSUSE Build Service (OBS)}
    {rpmbuild -ba <file.spec> - Build binary and source RPMs from a spec file}
    {rpmlint <file.rpm> - Check a package for policy/packaging issues}
    {spec-cleaner <file.spec> - Normalize a spec file to openSUSE packaging conventions}
    {zypper source-install <pkg> - Install a package's source RPM and build dependencies}
}
set ::suse_help_detail(build) {
    {The web frontend for the openSUSE Build Service -- browse existing packages/projects, view build logs and results across distributions and architectures, and submit or review package changes without needing the osc command-line client for everything.}
    {The command-line client for the openSUSE Build Service (OBS), the same infrastructure that builds openSUSE itself -- lets you check out, edit, and submit packages, and trigger builds across many distributions/architectures without maintaining your own build machines.}
    {Builds both binary and source RPMs from a .spec file: "-ba" means "build all" (binary + source). The finished RPMs land under ~/rpmbuild/RPMS and ~/rpmbuild/SRPMS by default, not in the current directory.}
    {Checks a built .rpm (or a spec file) against packaging best practices and common errors, flagging warnings and errors with explanatory tags -- standard practice before submitting a package to OBS or distributing it.}
    {Reformats a spec file to match openSUSE's packaging style conventions (section ordering, macro usage, whitespace) automatically -- commonly run before submitting a package, since OBS reviewers expect spec files in the conventional style.}
    {Downloads a package's source RPM (SRPM) and installs the build dependencies its spec file declares, in one step -- saves hunting down build requirements by hand before compiling.}
}

# ---------------------------------------------------------------------
# X11 / Desktop
# ---------------------------------------------------------------------
set ::suse_topic_desc(desktop)   "Desktop environments (KDE Plasma/GNOME) and patterns"
set ::suse_topic_chapter(desktop) "openSUSE for Beginners - Desktop Environments"
set ::suse_help(desktop) {
    {systemctl status display-manager - Check the active display manager's status}
    {update-alternatives --config default-displaymanager - Choose the default display manager, if applicable}
    {zypper install -t pattern gnome_basic - Install the GNOME desktop pattern}
    {zypper install -t pattern kde_plasma - Install the KDE Plasma desktop pattern (openSUSE's flagship desktop)}
    {zypper search -t pattern - List all available installation patterns}
}
set ::suse_help_detail(desktop) {
    {Checks whether the currently active display manager service is running -- useful when a machine boots to a text console instead of a graphical login screen. "display-manager" is a generic alias systemd resolves to whichever specific unit (sddm, gdm, lightdm) is actually enabled.}
    {Chooses which display manager (login screen) starts at boot when more than one is installed, via Debian-style update-alternatives -- not present/needed on every openSUSE setup, since a single desktop pattern typically installs and enables just its own display manager (e.g. sddm for Plasma, gdm for GNOME) without conflict.}
    {Installs a base GNOME pattern (there's also a fuller "gnome" pattern with more bundled apps) -- GNOME is the other major desktop offered directly in the openSUSE installer alongside Plasma.}
    {Installs the KDE Plasma pattern -- openSUSE's flagship, most prominently featured desktop in the official installer and release media. A "pattern" is zypper's term for a curated bundle of packages covering a whole role, not a single package.}
    {Lists every installation pattern zypper knows about, not just desktop ones -- patterns exist for server roles too (e.g. web/database server bundles), so this is also how to discover non-desktop patterns.}
}

# ---------------------------------------------------------------------
# Data management: disks, filesystems, Btrfs snapshots
# ---------------------------------------------------------------------
set ::suse_topic_desc(disks)   "Disks, partitions, filesystems, and Btrfs snapshots"
set ::suse_topic_chapter(disks) "openSUSE Leap Reference Guide - Managing Snapshots / Advanced Disk Setup"
set ::suse_help(disks) {
    {/etc/fstab - Persistent filesystem mount configuration}
    {btrfs filesystem show - Show Btrfs filesystem/device layout}
    {btrfs subvolume list / - List Btrfs subvolumes on the root filesystem}
    {df -h - Show disk space usage}
    {du -sh <dir> - Show total size of a directory}
    {fdisk -l - List disk partitions}
    {lsblk - List block devices and mount points}
    {mkfs.btrfs <device> - Create a Btrfs filesystem (openSUSE's default root filesystem)}
    {mkfs.xfs <device> - Create an XFS filesystem (openSUSE's default for /home on some setups)}
    {mount <device> <mountpoint> - Mount a filesystem}
    {snapper create --description "<text>" - Create a manual snapshot}
    {snapper list - List Btrfs snapshots taken by snapper}
    {snapper rollback <number> - Roll the system back to a given snapshot}
    {umount <mountpoint> - Unmount a filesystem}
    {yast2 bootloader - Rebuild GRUB2 boot entries after a snapper rollback}
}
set ::suse_help_detail(disks) {
    {Defines filesystems to mount automatically at boot: device (often referenced by UUID rather than /dev/sdX, since device letters can shift), mountpoint, filesystem type, and options. Test an edit with "mount -a" before rebooting -- a bad fstab line can stop the system from booting cleanly.}
    {Shows a Btrfs filesystem's overall layout: total/used size and which underlying block devices make it up. Useful on multi-device Btrfs setups, or just to sanity-check a single-disk root filesystem's usage.}
    {Lists every subvolume on the root Btrfs filesystem -- openSUSE's default install layout splits root into several subvolumes (@, /home, /var, /opt, etc) specifically so snapper can snapshot the system parts (like /) without also snapshotting frequently-changing data like /home or /var.}
    {Shows disk space used/available per mounted filesystem in human-readable units. The "-h" flag is what turns raw byte counts into readable G/M sizes. Btrfs space reporting can look confusing here due to subvolumes and snapshots sharing extents -- "btrfs filesystem show" and "btrfs filesystem df" give a truer Btrfs-specific picture.}
    {Shows the total disk usage of a directory and everything under it, summarized to one human-readable number. Drop the "-s" to get a full per-subdirectory breakdown instead of just the total.}
    {Lists partition tables in detail for all disks, or one if you name a device -- including partition type and sector boundaries. For GPT disks, "gdisk -l" or "parted <device> print" surfaces some details fdisk doesn't.}
    {Shows a tree of block devices (disks and their partitions) with size, type, and current mount point. The quickest way to answer "what disks/partitions does this machine actually have".}
    {Formats a partition or whole disk with Btrfs -- openSUSE's default root filesystem on both Leap and Tumbleweed, chosen specifically because it enables the snapper-based snapshot/rollback workflow this topic's snapper entries rely on. Erases anything already on the device.}
    {Formats a partition with XFS -- a common openSUSE choice for /home or other non-root, non-snapshotted data partitions, since XFS handles large files and high-throughput workloads well but isn't typically paired with snapper the way root's Btrfs is.}
    {Attaches a filesystem to a directory so its contents become accessible there; the mountpoint directory must already exist. This mount does NOT survive a reboot unless it's also added to /etc/fstab.}
    {Manually creates a snapshot of the current system state with a description you choose, independent of the automatic pre/post snapshots zypper triggers -- useful right before a risky manual config change you might want to undo.}
    {Lists snapshots snapper has taken, each with a number, date, type (single/pre/post), and description -- YaST and zypper itself automatically trigger "pre" and "post" snapshots around package operations, in addition to any manual ones you create.}
    {Restores the system to the state captured in the given snapshot number. On openSUSE's default Btrfs layout this is a genuinely safe, low-risk operation -- it typically requires a reboot to complete and usually needs "yast2 bootloader" run afterward to make sure GRUB2's boot entries match the restored state.}
    {Detaches a mounted filesystem. Fails with "target is busy" if a process still has open files on it -- check with "lsof +D <mountpoint>" or "fuser -m <mountpoint>" to find and stop the culprit.}
    {After a snapper rollback, GRUB2's existing boot menu entries can point at snapshot state that's now stale; running YaST's bootloader module regenerates them to match the current (rolled-back) system so the machine boots cleanly afterward.}
}

# ---------------------------------------------------------------------
# Firewall
# ---------------------------------------------------------------------
set ::suse_topic_desc(firewall)   "Firewall management with firewalld"
set ::suse_topic_chapter(firewall) "openSUSE Leap Reference Guide - Masquerading and Firewalls"
set ::suse_help(firewall) {
    {firewall-cmd --get-zones - List available zones}
    {firewall-cmd --list-all - Show the active zone's full configuration}
    {firewall-cmd --reload - Apply permanent changes without restarting}
    {firewall-cmd --state - Show whether firewalld is running}
    {firewall-cmd --zone=<zone> --add-service=<svc> --permanent - Permanently allow a service in a zone}
    {SuSEfirewall2 - Legacy firewall tool, replaced by firewalld on current releases}
    {yast2 firewall - Configure the firewall via YaST}
}
set ::suse_help_detail(firewall) {
    {Lists every zone firewalld knows about (public, home, internal, trusted, etc), each representing a different trust level you can assign to an interface or source. openSUSE's default active zone is typically "public".}
    {Shows every setting in effect for the currently active zone(s): allowed services, ports, interfaces, and any custom rich rules -- the single command that answers "what is actually being allowed through right now".}
    {Applies changes made with --permanent to the live, running firewall without restarting the service or dropping existing connections -- always run this after a --permanent change, or the new rule won't actually be enforced yet.}
    {Reports whether the firewalld daemon is currently running (active) -- the first check before troubleshooting any "can I reach this service" question, since a fully correct rule set does nothing if the daemon itself is stopped.}
    {Adds a named service (a predefined port/protocol bundle, e.g. "ssh" or "http") to a zone. "--permanent" writes it to the saved configuration rather than just the in-memory runtime state, so it survives a firewalld restart or reboot -- but it does NOT take effect immediately without a reload.}
    {The predecessor to firewalld used on older SUSE/openSUSE releases, with a different configuration model (/etc/sysconfig/SuSEfirewall2) -- fully replaced by firewalld on current Leap and Tumbleweed; mentioned here only because it still surfaces in older documentation and forum threads.}
    {Opens YaST's firewall module -- manage zones and allowed services/ports through a guided interface instead of remembering firewall-cmd's flag syntax.}
}

# ---------------------------------------------------------------------
# Kernel and hardware
# ---------------------------------------------------------------------
set ::suse_topic_desc(kernel)   "Kernel, modules, and hardware info"
set ::suse_topic_chapter(kernel) "openSUSE Leap Reference Guide - The Kernel"
set ::suse_help(kernel) {
    {dmesg - Show kernel ring buffer messages}
    {hwinfo - Detailed openSUSE-specific hardware probe utility}
    {lsmod - List loaded kernel modules}
    {lspci - List PCI hardware}
    {lsusb - List USB hardware}
    {modprobe -r <module> - Unload a kernel module}
    {modprobe <module> - Load a kernel module}
    {uname -r - Show the running kernel version}
    {zypper install kernel-default - Install/update the default kernel package}
}
set ::suse_help_detail(kernel) {
    {Shows the kernel ring buffer: boot messages, hardware detection, and driver/hardware errors. Add "-T" for human-readable timestamps, or pipe through "| tail" to see just the most recent entries -- often the first place to look after a hardware or driver problem.}
    {openSUSE's own comprehensive hardware probing tool, going well beyond lspci/lsusb -- covers CPU, memory, storage, network, sound, and more in one structured report; "hwinfo --short" gives a compact summary, and it's what YaST itself uses internally for hardware detection during install.}
    {Lists kernel modules (drivers) currently loaded, with their size and what else depends on them. Cross-reference with "modinfo <module>" for details about a specific one.}
    {Lists PCI/PCIe devices (GPUs, network cards, controllers, etc) with vendor/device IDs. Add "-k" to also show which kernel driver is currently handling each device.}
    {Lists currently connected USB devices with vendor/product IDs. Add "-v" for very detailed, verbose per-device descriptor info.}
    {Unloads a module, but only if nothing currently depends on it -- check the "Used by" column in lsmod first. Fails safely rather than yanking a module that's still in use.}
    {Loads a kernel module and anything it depends on, referenced by module name (not the .ko filename). This only persists until reboot unless you also add the module name to a file under /etc/modules-load.d/.}
    {Prints just the running kernel's version/release string, e.g. 6.12.0-<build>-default on current Leap 16.x (Leap 15.6's 6.4.0-150600-default is now end-of-life). The way to confirm a kernel upgrade actually took effect after rebooting.}
    {Installs (or upgrades) the default kernel package. On Tumbleweed this tracks a fairly recent upstream kernel continuously; on Leap it moves more conservatively, in step with the underlying SUSE Linux Enterprise kernel base plus backported hardware support.}
}

# ---------------------------------------------------------------------
# Network setup
# ---------------------------------------------------------------------
set ::suse_topic_desc(network)   "Network configuration (wicked/NetworkManager)"
set ::suse_topic_chapter(network) "openSUSE Leap Reference Guide - Basic Networking"
set ::suse_help(network) {
    {ip addr show - Show network interfaces and addresses}
    {ip route show - Show the routing table}
    {nmcli device status - Show NetworkManager device status, if using NetworkManager instead of wicked}
    {ping <host> - Test network connectivity}
    {resolvectl status - Show current DNS resolver configuration (systemd-resolved)}
    {ss -tulpn - Show listening sockets and owning processes}
    {wicked ifup <iface> / wicked ifdown <iface> - Bring an interface up/down under wicked}
    {wicked show all - Show status of all interfaces under wicked (openSUSE's default network service)}
    {yast2 lan - Configure networking via YaST}
}
set ::suse_help_detail(network) {
    {Shows every network interface with its IP addresses, state (UP/DOWN), and MAC address. "ip addr show <iface>" narrows it to one interface.}
    {Shows the kernel routing table: which interface and gateway traffic to a given destination goes through, and the default route. Look here first when a host is up but "unreachable" from elsewhere.}
    {NetworkManager is commonly used instead of wicked on Desktop installs (GNOME/KDE default to it); this shows each device's connection state -- the equivalent status command when NetworkManager, not wicked, is in charge.}
    {Sends ICMP echo requests to test basic reachability and round-trip latency to a host. Ctrl-C to stop; a normal starting point for "is the network even up" before digging into routes or DNS.}
    {Shows the DNS servers, search domains, and per-link resolver settings currently in effect via systemd-resolved. Compare against wicked/NetworkManager's own DNS settings if lookups seem to be using the wrong server.}
    {Lists listening TCP/UDP sockets with the process (and PID) that owns each one. -t = TCP, -u = UDP, -l = listening only, -p = show the owning process (needs root/sudo for other users' processes) -- the modern replacement for netstat.}
    {Brings a wicked-managed interface up or down by name. Configuration for what "up" means for that interface (static IP, DHCP, bonding, etc) lives under /etc/sysconfig/network/ifcfg-<iface>.}
    {Wicked is openSUSE's traditional/default network management service (used more on Server-oriented installs); this shows the configured and actual state of every interface it manages -- addresses, link state, and any errors.}
    {Opens YaST's networking module -- configure interfaces, hostname/DNS, and routing through a guided interface, and switch between the wicked and NetworkManager backends if needed.}
}

# ---------------------------------------------------------------------
# Zypper - package repositories
# ---------------------------------------------------------------------
set ::suse_topic_desc(repos)   "Zypper repositories, priorities, and vendor/software search"
set ::suse_topic_chapter(repos) "SDB:Zypper usage - Repository Management"
set ::suse_help(repos) {
    {/etc/zypp/repos.d/*.repo - Per-repository configuration files}
    {/etc/zypp/zypp.conf - Global libzypp configuration}
    {software.opensuse.org - Web-based package/repo search across openSUSE Build Service repos}
    {zypper ar <url> <alias> - Add a repository}
    {zypper lr -d - List configured repositories with full detail}
    {zypper mr -e/-d <alias> - Enable/disable a repository}
    {zypper mr -p <priority> <alias> - Set a repository's priority (lower number wins)}
    {zypper ref -f - Force a full metadata refresh for all repositories}
    {zypper rr <alias> - Remove a repository}
}
set ::suse_help_detail(repos) {
    {Each enabled repository has its own .repo file here (alias, URL, enabled/autorefresh/priority/gpgcheck settings in INI format) -- zypper ar/rr/mr ultimately just create, delete, or edit files in this directory.}
    {The global libzypp configuration file governing behavior not tied to any one repository: default download settings, locale handling, solver behavior, and more. Most day-to-day tuning happens via zypper flags or per-repo settings instead of editing this directly.}
    {A web-based search across both the official openSUSE repositories and community/personal Build Service projects -- useful for finding a package (or a newer version of one) that isn't in the default repos, along with a one-click "Add repository" link for it.}
    {Adds a new repository, giving it both a URL and a short alias you'll reference in later zypper commands (mr/rr). openSUSE Build Service project repos are a common source added this way, alongside official/community repos.}
    {Lists every configured repository -- alias, name, enabled/refresh state, priority, and URL -- with "-d" adding full detail like the service and GPG check settings. The starting point for diagnosing "why isn't this package/update showing up".}
    {"-e"/"-d" enable or disable a repository without removing its configuration entirely -- useful for temporarily excluding a slower or problematic repo from a "zypper update" without losing the setup.}
    {When two enabled repositories offer the same package at different versions, priority (lower number = higher priority, 1-99, default 99) decides which one zypper prefers -- handy for making one repo (e.g. a specific OBS project) take precedence over the main distribution repos for a given package.}
    {Like "zypper refresh" but forces re-downloading metadata even if zypper thinks its local cache is already current -- useful when a repository's content changed but zypper isn't picking it up, or after cache corruption.}
    {Removes a repository by its alias (as shown in "zypper lr"), stopping zypper from using it for searches/installs/updates going forward. Doesn't touch packages already installed from that repo.}
}

# ---------------------------------------------------------------------
# Network applications (SSH)
# ---------------------------------------------------------------------
set ::suse_topic_desc(ssh)   "OpenSSH client and server basics"
set ::suse_topic_chapter(ssh) "openSUSE Leap Reference Guide - Remote Access with SSH"
set ::suse_help(ssh) {
    {/etc/ssh/sshd_config - SSH server configuration file}
    {scp file user@host:/path - Copy a file over SSH}
    {ssh user@host - Connect to a remote host}
    {ssh-copy-id user@host - Copy your public key to a remote host}
    {ssh-keygen -t ed25519 - Generate an SSH key pair}
    {systemctl enable --now sshd - Enable and start the SSH service}
    {yast2 firewall - Open the SSH port through firewalld via YaST if locked out}
    {zypper install openssh - Install the OpenSSH client and server}
}
set ::suse_help_detail(ssh) {
    {The server-side SSH daemon config: Port, PermitRootLogin, PasswordAuthentication, AllowUsers, and so on. Always run "sshd -t" to check syntax, and keep an existing session open, before restarting sshd after an edit -- a bad config can lock you out.}
    {Copies a file to (or, with the arguments reversed, from) a remote host over SSH. For syncing whole directories or resuming interrupted transfers, rsync over ssh ("rsync -e ssh") is usually a better tool.}
    {Opens an interactive shell on a remote host over SSH. Add "-p <port>" for a non-default port, or "-i keyfile" to authenticate with a specific private key instead of the default one.}
    {Appends your public key to a remote account's ~/.ssh/authorized_keys over SSH -- the easiest way to set up key-based login without manually editing files. It prompts for that account's password once; after that, key auth works.}
    {Generates a new SSH key pair; ed25519 is the currently recommended algorithm -- smaller and faster than RSA at an equivalent security level. Keys land in ~/.ssh/id_ed25519 (private, keep this secret) and id_ed25519.pub (public, safe to share) by default.}
    {Enables sshd to start automatically at boot AND starts it right now, in one command. Note the unit is named "sshd" on openSUSE, matching upstream OpenSSH's naming (unlike Debian/Ubuntu, which rename it to "ssh").}
    {openSUSE ships firewalld enabled by default, which can silently block SSH on a fresh install even after sshd is running -- opening the firewall's SSH service through YaST's guided module is often faster than remembering the exact firewall-cmd invocation when you're troubleshooting a lockout.}
    {Installs the OpenSSH client and server together in one package on openSUSE -- unlike some distros that split them, "openssh" here covers both ssh/scp (client) and sshd (server) in a single install.}
}

# ---------------------------------------------------------------------
# System initialization (boot/systemd)
# ---------------------------------------------------------------------
set ::suse_topic_desc(systemd)   "Service and boot management with systemd"
set ::suse_topic_chapter(systemd) "openSUSE Leap Reference Guide - The Boot Process"
set ::suse_help(systemd) {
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
set ::suse_help_detail(systemd) {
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
# Common troubleshooting / support
# ---------------------------------------------------------------------
set ::suse_topic_desc(troubleshoot)   "Common troubleshooting and support resources"
set ::suse_topic_chapter(troubleshoot) "openSUSE for Beginners - Getting Help / Reporting Bugs"
set ::suse_help(troubleshoot) {
    {apropos <keyword> - Search man page descriptions by keyword}
    {bugzilla.opensuse.org - File a bug report against openSUSE}
    {forums.opensuse.org - Community support forums}
    {journalctl -b - Show logs from the current boot, useful after a failed boot}
    {man <command> - Read a command's manual page}
    {rpm -Va - Verify all installed packages against their recorded checksums}
    {snapper rollback <number> - Roll back to a snapshot from before a broken update}
    {zypper --fix - Attempt to fix broken dependencies during an operation}
    {zypper verify - Check installed packages for dependency/consistency problems}
}
set ::suse_help_detail(troubleshoot) {
    {Searches man page names and short descriptions for a keyword -- useful when you know roughly what you want to do but not the exact command name. Equivalent to "man -k <keyword>".}
    {The official issue tracker for filing bugs against openSUSE itself (as opposed to upstream projects) -- search first to check whether an issue is already reported before filing a new one.}
    {Community-run support forums covering installation, hardware, desktop, and general usage questions -- often faster for common problems than filing a formal bug report, and a good place to search before asking elsewhere.}
    {Shows the systemd journal filtered to just the current boot -- the standard first place to look after a failed or unusually slow boot, since it excludes noise from every previous boot session.}
    {Opens the full manual page for a command, covering every option and behavior in detail; press "q" to quit, "/word" to search within the page. The definitive reference to go to beyond any one-line summary here.}
    {Verifies every installed package's files against their recorded checksums, sizes, and permissions, flagging anything modified, missing, or corrupted -- more exhaustive (and slower) than zypper verify since it checks file contents, not just the dependency graph.}
    {Because openSUSE's default root filesystem is Btrfs with automatic pre/post snapshots around package operations, a broken zypper update or patch can usually be undone entirely by rolling back to the snapshot taken just before it -- often faster and more reliable than trying to manually fix a partially-applied update.}
    {Tells zypper to attempt automatic dependency resolution/repair as part of whatever operation it's run alongside, rather than just erroring out on a conflict -- useful when an update or install is blocked by a dependency problem zypper could resolve itself but is asking for confirmation on.}
    {Checks that all installed packages' dependencies are still satisfiable given the current repository/package state, without installing or removing anything -- a quick sanity check when zypper is behaving oddly or after manually forcing an rpm install.}
}

# ---------------------------------------------------------------------
# User and permission management
# ---------------------------------------------------------------------
set ::suse_topic_desc(users)   "User, group, and permission management"
set ::suse_topic_chapter(users) "openSUSE Leap Reference Guide - Managing Users with YaST / Command Line"
set ::suse_help(users) {
    {groupadd <name> - Add a group}
    {passwd <name> - Change a user's password}
    {su -l <name> - Switch to another user with a login shell (shorthand: su - <name>)}
    {sudo <command> - Run a command as another user (commonly root)}
    {useradd -m <name> - Add a user with a home directory}
    {userdel -r <name> - Delete a user and their home directory}
    {usermod -aG <group> <name> - Add a user to a supplementary group}
    {visudo - Safely edit /etc/sudoers}
    {yast2 users - Manage users and groups via YaST}
}
set ::suse_help_detail(users) {
    {The lower-level, non-interactive tool for creating a new group; there's no separate openSUSE-specific wrapper the way adduser is on some distros, though YaST's users module (below) covers the interactive case.}
    {Sets or changes a user's password interactively. Run as root to change another user's password, or with no argument to change your own. "passwd -l <name>" locks an account (disables password login) instead of deleting it.}
    {Switches to another user's account with a full login shell, loading their environment/profile as if they'd logged in directly. It's the "-l" (or bare "-", as in "su - <name>") that makes it a login shell rather than just changing UID while keeping your current environment. Requires that user's password, unless run as root.}
    {Runs a single command with another user's privileges (root by default), governed by rules in /etc/sudoers. On openSUSE, whether a user has sudo access out of the box depends on how the account was created (YaST's user module has an explicit "capabilities"/admin checkbox) -- don't assume every account can sudo by default the way some distros configure it.}
    {The lower-level, non-interactive tool for creating an account. The "-m" is required to actually create a home directory -- without it, none is made. No password is set by default, so run "passwd <name>" afterward or the account can't log in with a password.}
    {Deletes a user account; "-r" also removes their home directory and mail spool. Without "-r" the account disappears but its home directory is left sitting on disk.}
    {Adds a user to an additional (supplementary) group without touching their existing group memberships. The "-a" ("append") is easy to forget -- leaving it off replaces ALL of the user's groups with just the one given, a common footgun. The user usually needs to log out and back in for the new group to take effect.}
    {Edits /etc/sudoers (and files under /etc/sudoers.d/) through a wrapper that syntax-checks the file before saving, so a typo can't lock everyone out of sudo/root. Always use this instead of opening sudoers in a plain text editor.}
    {Opens YaST's user and group management module -- create, edit, and delete accounts and groups through a guided interface, an alternative to useradd/usermod/groupadd on the command line, and the usual way non-technical admins manage users on openSUSE.}
}

# ---------------------------------------------------------------------
# YaST - system administration
# ---------------------------------------------------------------------
set ::suse_topic_desc(yast)   "YaST -- openSUSE's system administration frontend"
set ::suse_topic_chapter(yast) "openSUSE Leap Startup Guide - YaST"
set ::suse_help(yast) {
    {SuSEconfig - Legacy post-install configuration step, obsolete on current releases}
    {yast - Launch YaST's ncurses (text) control center}
    {yast2 - Launch YaST's graphical control center}
    {yast2 --list - List all available YaST modules}
    {yast2 bootloader - Configure GRUB2 via YaST}
    {yast2 firewall - Configure firewalld via YaST}
    {yast2 lan - Configure networking via YaST}
    {yast2 sw_single - Install/remove software via YaST's package manager module}
    {yast2 users - Manage users and groups via YaST}
}
set ::suse_help_detail(yast) {
    {A build-time/post-install configuration step from very old SUSE releases that propagated .rpmnew-style config changes system-wide; long obsolete and superseded by systemd/udev/current packaging practices -- mentioned here only because it still turns up in old guides and forum posts.}
    {Launches YaST's text-mode (ncurses) control center -- the same modules as the graphical version, navigable over SSH or on a system with no X/Wayland running. Arrow keys and Tab to navigate, Enter to select.}
    {Launches YaST's graphical control center (Qt-based), openSUSE's signature unified system administration tool covering software, network, users, boot, partitioning, firewall, and dozens of other modules from one place.}
    {Prints every YaST module available on the system by its command-line name (e.g. "lan", "users", "firewall") -- useful for discovering less commonly used modules ("yast2 <modulename>" launches any of them directly) beyond the handful covered here.}
    {Opens YaST's boot loader module directly -- configure GRUB2 options, default boot entry, and timeout, or regenerate boot entries (e.g. after a snapper rollback) without hand-editing GRUB config files.}
    {Opens YaST's firewalld module directly -- manage zones and allowed services/ports through a guided interface instead of firewall-cmd, including the common "I got locked out of SSH" fix of adding the SSH service to the active zone.}
    {Opens YaST's networking module directly rather than going through the full control center menu -- configure interfaces, hostname/DNS, and routing, and it can also toggle between wicked and NetworkManager as the backend.}
    {Opens YaST's package management module directly -- browse, search, install, and remove software and patterns through a GUI, roughly YaST's equivalent of a zypper front-end.}
    {Opens YaST's user and group management module directly -- add/edit/delete accounts and groups with a guided interface, an alternative to useradd/usermod/groupadd on the command line.}
}

# ---------------------------------------------------------------------
# Zypper - package management
# ---------------------------------------------------------------------
set ::suse_topic_desc(zypper)   "Package management with Zypper (zypper/rpm)"
set ::suse_topic_chapter(zypper) "openSUSE Leap Reference Guide - Software Management / SDB:Zypper usage"
set ::suse_help(zypper) {
    {rpm --rebuilddb - Rebuild a corrupted RPM database}
    {rpm -ivh <file.rpm> - Install a local .rpm package file}
    {rpm -qa - List all installed RPM packages (low-level)}
    {rpm -qf <file> - Find which package owns a file}
    {rpm -ql <pkg> - List files installed by a package}
    {zypper addlock <pkg> / zypper removelock <pkg> - Prevent/allow a package from being upgraded}
    {zypper dup - Distribution upgrade -- sync packages to match repo state (used on Tumbleweed)}
    {zypper info <pkg> - Show details about a package}
    {zypper install <pkg> - Install a package}
    {zypper list-updates - List available package updates}
    {zypper packages --orphaned - List orphaned packages with no matching repo}
    {zypper patch - Apply all needed patches}
    {zypper patches - List available patches}
    {zypper refresh - Refresh configured repositories}
    {zypper remove <pkg> - Remove a package}
    {zypper search <term> - Search package names/descriptions}
    {zypper update - Update installed packages (patch-level, Leap-style)}
}
set ::suse_help_detail(zypper) {
    {Rebuilds the RPM database from its Berkeley DB (or, on newer systems, sqlite) backing files after corruption -- symptoms include rpm/zypper operations failing with database-related errors. A last-resort repair step, not routine maintenance.}
    {Installs an .rpm file you downloaded or built manually, rather than one fetched through zypper: -i installs, -v is verbose, -h shows a progress hash. It will NOT resolve missing dependencies the way "zypper install ./file.rpm" would -- prefer zypper for local files unless you have a specific reason to use rpm directly.}
    {Lists every package the RPM database knows about, lower-level and repository-agnostic compared to "zypper search --installed-only". Works even if zypper itself is having repository/cache trouble.}
    {The reverse of rpm -ql: given a file path, tells you which installed package owns it. Very useful when you find a stray file or config and want to know what put it there.}
    {Lists every file path a specific installed package placed on the filesystem. Handy for finding where a package's binaries, configs, or docs actually ended up.}
    {"zypper addlock <pkg>" prevents that package from being touched by future update/dup/patch operations -- handy for pinning a known-good version, e.g. a specific kernel. "zypper removelock <pkg>" reverses it, and "zypper locks" lists everything currently locked.}
    {"Distribution upgrade": syncs your installed packages to exactly match what the enabled repositories currently offer, including allowing removals and replacements, not just version bumps. This is how Tumbleweed users pull in each new rolling snapshot; also the command used when migrating between Leap versions.}
    {Prints a package's metadata -- version, repository, dependencies, description, install size -- without installing anything. Good for confirming you've got the right package before running zypper install.}
    {Installs a package and pulls in any missing dependencies automatically. Add "-t pattern <name>" instead of a plain package name to install an entire desktop/role pattern (a curated group of packages) in one go.}
    {Lists packages with a newer version available in the repositories than what's currently installed, without installing anything -- a preview of what "zypper update" would change.}
    {Lists packages that are installed but no longer available from any currently enabled repository -- often left behind after removing a repo or migrating releases. Candidates for manual review/removal since zypper can't offer updates for them anymore.}
    {Applies every patch currently available, which is generally the recommended way to keep a Leap system's security fixes current rather than a blanket "zypper update" (patches carry extra safety/categorization metadata that plain updates don't).}
    {Patches are openSUSE/SUSE's unit of tracked, often security-relevant fixes (which may bundle several package updates together with metadata like severity and CVE references) -- this lists ones available but not yet applied. More granular and audit-friendly than a raw package-version diff.}
    {Downloads the latest metadata from every enabled repository -- it does not install or upgrade anything by itself. Run this before install/update/search so zypper knows about current versions; safe to run any time.}
    {Uninstalls a package (and, by default, prompts about now-orphaned dependencies). Unlike apt, zypper doesn't split "remove config kept" vs "purge" the same way -- config files under /etc are typically renamed .rpmsave rather than deleted outright.}
    {Searches package names and descriptions across enabled repositories for a keyword, case-insensitively. Add "-t pattern" to search installation patterns instead of individual packages.}
    {Installs newer versions of packages you already have while respecting vendor/architecture changes and package splits conservatively -- the Leap-style incremental upgrade command, roughly analogous to "apt upgrade" on Debian-family distros.}
}

