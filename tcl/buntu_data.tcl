# Copyright (C) 2026 seantmelon1971@gmail.com
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

# buntu_data.tcl
#
# Reference data for !buntuhelp, covering Ubuntu, sourced from:
#   Ubuntu Server Guide     - https://ubuntu.com/server/docs
#   Ubuntu Desktop Guide    - https://help.ubuntu.com/stable/ubuntu-help/
#   Ubuntu Documentation    - https://documentation.ubuntu.com/
#   Ubuntu manpages         - https://manpages.ubuntu.com/
#   Snapcraft docs          - https://snapcraft.io/docs
#   Netplan docs            - https://netplan.readthedocs.io/
#
# This file contains ONLY data. Edit/add topics here without touching the
# bot logic in buntuhelp.tcl. Same {command - description} shape and same
# ::ubuntu_topic_desc/::ubuntu_topic_chapter side arrays as deb_data.tcl
# uses for !debhelp -- buntuhelp.tcl is built as that script's sibling.
#
#   set ::ubuntu_help(<topic>) {
#       {command - description}
#       {command - description}
#       ...
#   }
#
# Also set ::ubuntu_topic_desc(<topic>) to a one-line description shown
# when listing topics, and ::ubuntu_topic_chapter(<topic>) to note which
# guide/section it corresponds to.
#
# Optionally set ::ubuntu_help_detail(<topic>) to a list PARALLEL to
# ::ubuntu_help(<topic>) -- same length, same order -- where each element
# is the in-depth write-up for the entry at that same index, or {} if no
# write-up has been added for that entry yet. This powers
# "!buntuhelp <topic> <command>" (e.g. "!buntuhelp users sudo"), which
# shows just that one command's write-up instead of the whole topic's
# one-line summaries. A write-up can contain embedded newlines (\n) to be
# sent as multiple lines. If you add a new entry to ::ubuntu_help(<topic>),
# either add a matching detail element at the same position (even {} as a
# placeholder) or leave the detail list short -- show_command falls back
# to the plain one-liner for any index past the end of the detail list.

array set ::ubuntu_help {}
array set ::ubuntu_topic_desc {}
array set ::ubuntu_topic_chapter {}
array set ::ubuntu_help_detail {}

# ---------------------------------------------------------------------
# Ubuntu Documentation - About Ubuntu / releases
# ---------------------------------------------------------------------
set ::ubuntu_topic_desc(about)   "What Ubuntu is, releases, and where to get it"
set ::ubuntu_topic_chapter(about) "Ubuntu Documentation - Releases"
set ::ubuntu_help(about) {
    {cat /etc/lsb-release - Show legacy Ubuntu release info}
    {cat /etc/os-release - Show OS identification details}
    {do-release-upgrade - Upgrade to the next supported Ubuntu release}
    {lsb_release -a - Show Ubuntu release/codename info}
    {Release naming - Ubuntu releases pair a version number (YY.MM) with an alliterative adjective+animal codename; LTS (Long Term Support) releases land every two years in April of even years and get 5 years of standard support}
    {uname -a - Show kernel and architecture info}
}
set ::ubuntu_help_detail(about) {
    {The older, Ubuntu/Debian-specific release file that lsb_release itself actually reads (DISTRIB_ID, DISTRIB_RELEASE, DISTRIB_CODENAME, DISTRIB_DESCRIPTION). Kept for backward compatibility; prefer /etc/os-release in new scripts.}
    {A standardized (freedesktop.org) file most modern Linux distros ship, with fields like NAME, VERSION_ID, VERSION_CODENAME, and PRETTY_NAME. Scripts should prefer this over the legacy lsb-release file, since the field format stays consistent across distros, not just Ubuntu.}
    {Walks through upgrading to the next release in-place: checks prerequisites, backs up sources, downloads and installs new packages, and handles a few interactive prompts along the way. Run "do-release-upgrade -d" to jump to a devel release, or plain "do-release-upgrade" on an LTS to move to the next LTS once it's released with point-release support.}
    {Shows Distributor ID, Description, Release number, and Codename together in one command. Needs the lsb-release package (usually preinstalled). Use "lsb_release -c" if you just want the codename, e.g. noble, or "-r" for just the release number.}
    {Non-LTS ("interim") releases land every April and October and get 9 months of support; LTS releases are the recommended choice for servers and anything needing long-term stability, and can also opt into Ubuntu Pro for extended (10-year) security coverage.}
    {Prints kernel name, hostname, kernel release/version string, and CPU architecture all in one line. It reports the running kernel, not the Ubuntu release itself -- a 22.04 system and a 24.04 system can show similar uname output if they share a kernel via HWE.}
}

# ---------------------------------------------------------------------
# Ubuntu Server Guide - Package management (APT + Snap)
# ---------------------------------------------------------------------
set ::ubuntu_topic_desc(apt)   "Package management with APT (apt/apt-get/apt-cache)"
set ::ubuntu_topic_chapter(apt) "Ubuntu Server Guide - Package management"
set ::ubuntu_help(apt) {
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
    {dpkg -i <file.deb> - Install a local .deb package file}
    {dpkg -l - List all installed packages (low-level)}
    {dpkg -L <pkg> - List files installed by a package}
    {dpkg -S <file> - Find which package owns a file}
    {unattended-upgrades - Package providing automatic installation of security updates}
}
set ::ubuntu_help_detail(apt) {
    {Removes packages that were only ever pulled in as a dependency and are no longer needed by anything currently installed. Safe to run after upgrades or removals; add --purge to also delete their leftover config files.}
    {Like "apt upgrade" but will also remove packages when that's necessary to bring in the newer versions (the modern name for the old apt-get dist-upgrade). This is what do-release-upgrade uses under the hood, and the recommended command for security updates.}
    {Installs a package and pulls in any missing dependencies automatically. Pin an exact version with "apt install pkg=1.2.3-1", or install several packages in one go with "apt install pkg1 pkg2 pkg3".}
    {Lists every package currently installed with its version and architecture. Pipe through grep to check for one in particular, e.g. "apt list --installed | grep nginx".}
    {Removes both the package and its configuration/state files for a fully clean uninstall. Follow up with "apt autoremove" to also drop any dependency packages that are now unused.}
    {Uninstalls a package's files but leaves its configuration under /etc in place, so reinstalling later restores your old settings. Add --purge (or use "apt purge") if you want the configs gone too.}
    {Searches package names and descriptions in your local apt cache (built by "apt update") for a keyword, case-insensitively. Useful for finding the actual package name when you only know roughly what you're after, e.g. "apt search pdf viewer".}
    {Prints a package's metadata -- version, maintainer, dependencies, description, and download size -- without installing anything. Good for double-checking you've got the right package before running apt install.}
    {Downloads the latest package indices from every repository listed in your sources -- it does not install or upgrade anything by itself. Run this before install/upgrade/search so apt knows about current versions; it's always safe to run.}
    {Installs newer versions of packages you already have, but only if doing so needs no other package removed. If a needed change would require removing an installed package, apt upgrade skips that package and tells you to run full-upgrade instead.}
    {Shows every version of a package apt currently knows about across ALL configured sources (including PPAs), which one (if any) is installed, and the pin priority apt would choose. The main tool for debugging "why won't this upgrade" or repository conflicts.}
    {"apt-mark hold <pkg>" tells apt/dpkg to never upgrade or remove that package automatically, even during a full-upgrade -- handy for pinning a known-good version, e.g. a specific kernel. "apt-mark unhold <pkg>" reverses it, and "apt-mark showhold" lists everything currently held.}
    {Installs a .deb file you downloaded or built manually, rather than one fetched through apt. It will NOT resolve missing dependencies on its own -- if it complains about unmet deps, follow up with "apt --fix-broken install".}
    {Lists every package dpkg knows about, with a two-letter status column (ii = installed, rc = removed but config remains, un = never installed, etc). Lower-level than "apt list" and works even with no apt cache built yet.}
    {Lists every file path a specific installed package placed on the filesystem. Handy for finding where a package's binaries, configs, or docs actually ended up.}
    {The reverse of dpkg -L: given a file path, tells you which installed package owns it. Very useful when you find a stray file or config and want to know what put it there.}
    {Installed by default on Ubuntu Server images (and available for Desktop): automatically downloads and installs security updates on a schedule without manual intervention. Configuration lives in /etc/apt/apt.conf.d/50unattended-upgrades and /etc/apt/apt.conf.d/20auto-upgrades; "unattended-upgrade --dry-run --debug" shows what it would do.}
}

# ---------------------------------------------------------------------
# Ubuntu Server Guide / Packaging Guide - Building from source
# ---------------------------------------------------------------------
set ::ubuntu_topic_desc(build)   "Building Debian/Ubuntu packages from source"
set ::ubuntu_topic_chapter(build) "Ubuntu Packaging Guide"
set ::ubuntu_help(build) {
    {apt build-dep <pkg> - Install build dependencies for a source package}
    {apt source <pkg> - Download a package's source}
    {debuild -us -uc - Build a .deb using debuild (wraps dpkg-buildpackage)}
    {dh_make - Bootstrap Debian/Ubuntu packaging files for a new source tree}
    {dpkg-buildpackage -us -uc - Build a .deb from a source package tree}
    {lintian <file.deb> - Check a package for policy/packaging issues}
    {snapcraft - Build a snap package from a snapcraft.yaml recipe}
}
set ::ubuntu_help_detail(build) {
    {Installs every package needed to compile a given source package, as declared in its control file, saving you from hunting down build dependencies by hand. Requires deb-src lines to be present (and "apt update" run) in your sources.}
    {Downloads a package's source (.orig.tar, .debian.tar, .dsc) and unpacks it into the current directory; also requires deb-src entries. The usual starting point for reading, patching, or rebuilding an Ubuntu package's source.}
    {A convenience wrapper around dpkg-buildpackage that also runs lintian on the result automatically and handles some environment setup for you; "-us -uc" has the same meaning as above (skip signing).}
    {Bootstraps the debian/ directory (control, rules, changelog, etc) for a new source tree using debhelper templates -- the usual starting point when packaging upstream software for Ubuntu/Debian for the first time.}
    {Builds a .deb from an unpacked source tree. "-us -uc" skips GPG-signing the resulting .dsc/.changes files, which you don't need for a purely local build. The finished .deb(s) land in the parent directory, not inside the source tree itself.}
    {Checks a built .deb (or a source package) against Debian/Ubuntu packaging policy and best practices, flagging errors and warnings with explanatory tags. Standard practice before uploading or distributing a package you've built, including to a PPA.}
    {Builds a snap package from a snapcraft.yaml recipe in the current directory, typically inside an isolated build environment (LXD or Multipass) it sets up automatically. The Ubuntu-native alternative to .deb packaging for distributing via the Snap Store.}
}

# ---------------------------------------------------------------------
# Ubuntu Desktop Guide - Desktop environment
# ---------------------------------------------------------------------
set ::ubuntu_topic_desc(desktop)   "GNOME desktop and display basics"
set ::ubuntu_topic_chapter(desktop) "Ubuntu Desktop Guide"
set ::ubuntu_help(desktop) {
    {apt install kubuntu-desktop / xubuntu-desktop / lubuntu-desktop - Install the KDE/Xfce/LXQt Ubuntu flavors}
    {apt install ubuntu-desktop - Install the full default GNOME-based Ubuntu Desktop}
    {gnome-control-center - Open GNOME Settings}
    {gnome-shell --version - Show the installed GNOME Shell version}
    {snap install <app> - Most desktop apps are distributed as snaps on modern Ubuntu}
    {systemctl status gdm3 - Check the GDM display manager's status}
}
set ::ubuntu_help_detail(desktop) {
    {Each is the equivalent full-desktop metapackage for an official Ubuntu flavor: kubuntu-desktop installs KDE Plasma, xubuntu-desktop installs the lighter Xfce, and lubuntu-desktop installs the even lighter LXQt -- useful for adding another desktop environment to an existing install, or choosing a lighter one on older hardware.}
    {Installs the full default flavor of Ubuntu Desktop: GNOME plus the standard set of accompanying applications and utilities. This is the metapackage the graphical installer pulls in on a standard (non-server) install.}
    {Opens GNOME's graphical Settings app -- displays, network, sound, users, updates, and so on -- the same window the Activities/top-bar "Settings" shortcut launches.}
    {Prints the installed GNOME Shell version, useful when checking extension compatibility or confirming which GNOME release shipped with your Ubuntu version.}
    {Modern Ubuntu Desktop distributes most non-base applications (browsers, editors, chat clients) as snaps rather than .deb packages, so "snap install <app>" is often the right first move for desktop software rather than apt.}
    {Checks whether the GNOME Display Manager service is running -- useful when a machine boots to a text console instead of a graphical login screen. Ubuntu's login screen is provided by gdm3 by default; swap in the relevant unit name (sddm, lightdm) if a different desktop flavor changed it.}
}

# ---------------------------------------------------------------------
# Ubuntu Server Guide - Storage
# ---------------------------------------------------------------------
set ::ubuntu_topic_desc(disks)   "Disks, partitions, and filesystems"
set ::ubuntu_topic_chapter(disks) "Ubuntu Server Guide - Storage"
set ::ubuntu_help(disks) {
    {/etc/fstab - Persistent filesystem mount configuration}
    {df -h - Show disk space usage}
    {du -sh <dir> - Show total size of a directory}
    {fdisk -l - List disk partitions}
    {fsck <device> - Check and repair a filesystem}
    {lsblk - List block devices and mount points}
    {lvs / vgs / pvs - List LVM logical volumes/volume groups/physical volumes}
    {mkfs.ext4 <device> - Create an ext4 filesystem on a partition}
    {mount <device> <mountpoint> - Mount a filesystem}
    {umount <mountpoint> - Unmount a filesystem}
}
set ::ubuntu_help_detail(disks) {
    {Defines filesystems to mount automatically at boot: device (often referenced by UUID rather than /dev/sdX, since device letters can shift), mountpoint, filesystem type, and options. Test an edit with "mount -a" before rebooting -- a bad fstab line can stop the system from booting cleanly.}
    {Shows disk space used/available per mounted filesystem in human-readable units. The "-h" flag is what turns raw byte counts into readable G/M sizes.}
    {Shows the total disk usage of a directory and everything under it, summarized to one human-readable number. Drop the "-s" to get a full per-subdirectory breakdown instead of just the total.}
    {Lists partition tables in detail for all disks, or one if you name a device -- including partition type and sector boundaries. For GPT disks, "gdisk -l" or "parted <device> print" surfaces some details fdisk doesn't.}
    {Checks a filesystem for errors and can repair them. Should only be run on an unmounted filesystem (or read-only root at boot) -- running it on a live, mounted filesystem risks corrupting data. Ubuntu Server's LVM-on-disk default install layout makes this less commonly needed day-to-day than on a plain-partition setup.}
    {Shows a tree of block devices (disks and their partitions) with size, type, and current mount point. The quickest way to answer "what disks/partitions does this machine actually have".}
    {The default Ubuntu Server installer lays storage out on LVM, so these three list each layer of that stack: lvs shows logical volumes (the actual mountable "partitions"), vgs shows volume groups (pools of storage LVs are carved from), and pvs shows physical volumes (the underlying disks/partitions LVM is built on). Handy for growing a volume later, e.g. after adding a disk.}
    {Formats a partition or whole disk with the ext4 filesystem, erasing anything already on it. Double-check the device name (e.g. /dev/sdb1, not /dev/sdb) with lsblk first -- this step is not reversible.}
    {Attaches a filesystem to a directory so its contents become accessible there; the mountpoint directory must already exist. This mount does NOT survive a reboot unless it's also added to /etc/fstab.}
    {Detaches a mounted filesystem. Fails with "target is busy" if a process still has open files on it -- check with "lsof +D <mountpoint>" or "fuser -m <mountpoint>" to find and stop the culprit.}
}

# ---------------------------------------------------------------------
# Ubuntu Documentation - Kernel and hardware
# ---------------------------------------------------------------------
set ::ubuntu_topic_desc(kernel)   "Kernel, modules, and hardware info"
set ::ubuntu_topic_chapter(kernel) "Ubuntu Server Guide - Kernel"
set ::ubuntu_help(kernel) {
    {apt install linux-generic - Install the current stable generic kernel meta-package}
    {apt install linux-generic-hwe-<release> - Install the Hardware Enablement (HWE) kernel stack for an LTS release}
    {dmesg - Show kernel ring buffer messages}
    {lsmod - List loaded kernel modules}
    {lspci - List PCI hardware}
    {lsusb - List USB hardware}
    {modprobe -r <module> - Unload a kernel module}
    {modprobe <module> - Load a kernel module}
    {uname -r - Show the running kernel version}
}
set ::ubuntu_help_detail(kernel) {
    {Installs (or upgrades) the default "generic" kernel meta-package, which always depends on the latest actual linux-image-<version>-generic package for your Ubuntu release, so a normal "apt upgrade" brings in new kernel point releases automatically once this is installed.}
    {The HWE stack backports a newer kernel (and matching graphics stack) from a later Ubuntu release onto an older LTS, for newer hardware support. Desktop installs enable this by default; Server installs need it requested explicitly, e.g. linux-generic-hwe-26.04 on the current LTS.}
    {Shows the kernel ring buffer: boot messages, hardware detection, and driver/hardware errors. Add "-T" for human-readable timestamps, or pipe through "| tail" to see just the most recent entries -- often the first place to look after a hardware or driver problem.}
    {Lists kernel modules (drivers) currently loaded, with their size and what else depends on them. Cross-reference with "modinfo <module>" for details about a specific one.}
    {Lists PCI/PCIe devices (GPUs, network cards, controllers, etc) with vendor/device IDs. Add "-k" to also show which kernel driver is currently handling each device.}
    {Lists currently connected USB devices with vendor/product IDs. Add "-v" for very detailed, verbose per-device descriptor info.}
    {Unloads a module, but only if nothing currently depends on it -- check the "Used by" column in lsmod first. Fails safely rather than yanking a module that's still in use.}
    {Loads a kernel module and anything it depends on, referenced by module name (not the .ko filename). This only persists until reboot unless you also add the module name to /etc/modules or a file under /etc/modules-load.d/.}
    {Prints just the running kernel's version/release string, e.g. 6.8.0-generic. The way to confirm a kernel upgrade actually took effect after rebooting.}
}

# ---------------------------------------------------------------------
# Netplan docs - Network configuration
# ---------------------------------------------------------------------
set ::ubuntu_topic_desc(network)   "Network configuration with Netplan"
set ::ubuntu_topic_chapter(network) "Ubuntu Server Guide - Networking / Netplan"
set ::ubuntu_help(network) {
    {/etc/netplan/*.yaml - Netplan network configuration files}
    {ip addr show - Show network interfaces and addresses}
    {ip route show - Show the routing table}
    {netplan apply - Apply netplan configuration changes}
    {netplan generate - Validate and render netplan config to the backend}
    {netplan try - Apply configuration with automatic rollback if it fails}
    {nmcli device status - Show NetworkManager device status (Desktop default)}
    {ping <host> - Test network connectivity}
    {resolvectl status - Show current DNS resolver configuration (systemd-resolved)}
    {ss -tulpn - Show listening sockets and owning processes}
}
set ::ubuntu_help_detail(network) {
    {YAML files describing desired network state (interfaces, addresses, routes, DNS) declaratively; Netplan is the default config layer on Ubuntu, rendering to either systemd-networkd (Server default) or NetworkManager (Desktop default) as the actual backend. Files are read in lexical order, so numbering (00-, 50-, 99-) controls precedence.}
    {Shows every network interface with its IP addresses, state (UP/DOWN), and MAC address. "ip addr show <iface>" narrows it to one interface.}
    {Shows the kernel routing table: which interface and gateway traffic to a given destination goes through, and the default route. Look here first when a host is up but "unreachable" from elsewhere.}
    {Renders and activates netplan config immediately. A bad config here can drop your connection (especially over SSH), so on a remote box prefer "netplan try" instead.}
    {Parses every file under /etc/netplan/, checks syntax, and renders the backend configuration without actually applying it -- a safe way to catch a YAML error before it can break networking.}
    {Applies the configuration but automatically reverts within 120 seconds unless you confirm it worked (press Enter) -- the safe way to test network changes on a remote machine without risking a lockout.}
    {Shows NetworkManager's view of each network device and its connection state -- the equivalent status command when the Desktop's NetworkManager backend is in charge instead of systemd-networkd.}
    {Sends ICMP echo requests to test basic reachability and round-trip latency to a host. Ctrl-C to stop; a normal starting point for "is the network even up" before digging into routes or DNS.}
    {Shows the DNS servers, search domains, and per-link resolver settings currently in effect via systemd-resolved (Ubuntu's default resolver since 18.04+). Compare against /etc/netplan/*.yaml nameservers settings if lookups seem to be using the wrong DNS.}
    {Lists listening TCP/UDP sockets with the process (and PID) that owns each one. -t = TCP, -u = UDP, -l = listening only, -p = show the owning process (needs root/sudo for other users' processes) -- the modern replacement for netstat.}
}

# ---------------------------------------------------------------------
# Snapcraft docs - Snap packages
# ---------------------------------------------------------------------
set ::ubuntu_topic_desc(snap)   "Snap packages (Ubuntu's sandboxed app format)"
set ::ubuntu_topic_chapter(snap) "Snapcraft Documentation - snap command"
set ::ubuntu_help(snap) {
    {snap find <term> - Search the Snap Store for a package}
    {snap info <pkg> - Show details, channels, and confinement for a snap}
    {snap install <pkg> - Install a snap}
    {snap install <pkg> --classic - Install a snap needing full system access (classic confinement)}
    {snap list - List installed snaps}
    {snap refresh - Update all installed snaps}
    {snap refresh <pkg> - Update one snap}
    {snap remove <pkg> - Remove a snap}
    {snap revert <pkg> - Roll a snap back to its previous revision}
    {snap services - List running snap-managed services}
}
set ::ubuntu_help_detail(snap) {
    {Searches the Snap Store by name or keyword and lists matching snaps with a short summary. Doesn't install anything by itself.}
    {Shows a snap's summary, description, available channels/versions, confinement level, and publisher -- useful for checking what channel a package is tracking before you install or switch it.}
    {Installs a snap from the Snap Store, defaulting to the "stable" channel. Pin a different channel with "--channel=latest/edge" (or beta/candidate) to track pre-release builds instead.}
    {Some snaps (usually dev tools like IDEs) need broader access than strict confinement allows and are published as "classic", which drops most of the sandboxing -- the snap install command tells you if --classic is required, and refuses to install without it.}
    {Lists every installed snap with its version, revision, tracking channel, and publisher. Add "--all" to also see old revisions kept around for rollback.}
    {Checks every installed snap for updates and installs them; this runs automatically in the background on a schedule (normally a few times a day) whether you run it manually or not.}
    {Updates just one named snap instead of every installed snap. Useful when you want to pick up a fix immediately without waiting for the next automatic refresh.}
    {Removes a snap. Its data is kept for a short retention window afterward (visible via "snap saved") so you can recover it if the removal was accidental; add "--purge" to skip that and delete immediately.}
    {Rolls a snap back to the revision that was installed before its most recent update -- the fastest fix when an automatic refresh breaks something. The old revision is kept on disk specifically to make this possible.}
    {Lists the background services that snap-packaged applications register (via a snapcraft.yaml "daemon" stanza), along with their enabled/active state -- these run under systemd but are managed through the snap command rather than systemctl directly.}
}

# ---------------------------------------------------------------------
# Ubuntu Server Guide - Package repositories / PPAs
# ---------------------------------------------------------------------
set ::ubuntu_topic_desc(sources)   "APT sources, repositories, and PPAs"
set ::ubuntu_topic_chapter(sources) "Ubuntu Server Guide - Package repositories"
set ::ubuntu_help(sources) {
    {/etc/apt/preferences.d/ - APT pinning configuration to prefer/avoid certain sources}
    {/etc/apt/sources.list - Main APT repository configuration file}
    {/etc/apt/sources.list.d/*.list - Additional per-repository source files (PPAs land here)}
    {add-apt-repository --remove ppa:<user>/<ppa> - Remove a PPA}
    {add-apt-repository ppa:<user>/<ppa> - Add a Personal Package Archive}
    {apt update - Reload sources after editing sources.list or adding a PPA}
    {software-properties-gtk - GUI tool for managing sources and PPAs}
}
set ::ubuntu_help_detail(sources) {
    {Holds APT pinning rules that raise or lower a repository or specific package's priority -- e.g. preferring a PPA's version of one application while staying on the archive version for everything else. Priority 1001+ forces even a downgrade; a negative priority blocks that version entirely.}
    {The traditional file listing your APT repositories, one "deb" line per source: URL, suite/codename, and components like main/universe/restricted/multiverse. Newer Ubuntu installs increasingly move entries out of here and into sources.list.d instead.}
    {Each file here adds its own repository (in either the classic one-line or newer deb822 .sources format), keeping PPAs and other third-party sources cleanly separated from the base install's list. add-apt-repository writes new files here rather than editing sources.list directly.}
    {Removes a previously added PPA's source file and (on recent Ubuntu versions) offers to also remove packages that came from it. Doesn't downgrade or remove packages that came from it automatically on older versions -- check with apt-cache policy afterward.}
    {Adds a Personal Package Archive -- a user- or team-run repository hosted on Launchpad -- and fetches its signing key automatically. Requires the software-properties-common package (preinstalled on Desktop, may need installing on minimal Server images).}
    {Re-reads sources.list(.d) and re-downloads the package indices. Needed any time you've added, removed, or edited a repository file or PPA, or apt will keep working from the old, now-stale index.}
    {The graphical front-end for "Software & Updates": managing the main archive mirror, enabling universe/multiverse/restricted components, adding/removing PPAs, and configuring automatic updates, all without touching files by hand.}
}

# ---------------------------------------------------------------------
# Ubuntu Server Guide - OpenSSH
# ---------------------------------------------------------------------
set ::ubuntu_topic_desc(ssh)   "OpenSSH client and server basics"
set ::ubuntu_topic_chapter(ssh) "Ubuntu Server Guide - OpenSSH"
set ::ubuntu_help(ssh) {
    {/etc/ssh/sshd_config - SSH server configuration file}
    {apt install openssh-server - Install the SSH server}
    {scp file user@host:/path - Copy a file over SSH}
    {ssh user@host - Connect to a remote host}
    {ssh-copy-id user@host - Copy your public key to a remote host}
    {ssh-keygen -t ed25519 - Generate an SSH key pair}
    {systemctl enable --now ssh - Enable and start the SSH service}
    {ufw allow OpenSSH - Allow SSH through the firewall (ufw app profile)}
}
set ::ubuntu_help_detail(ssh) {
    {The server-side SSH daemon config: Port, PermitRootLogin, PasswordAuthentication, AllowUsers, and so on. Always run "sshd -t" to check syntax, and keep an existing session open, before restarting ssh after an edit -- a bad config can lock you out.}
    {Installs the OpenSSH server; the Ubuntu Server installer offers to install it during setup, but it's not present by default on Desktop or a minimal install. Installing it does not automatically enable or start the service.}
    {Copies a file to (or, with the arguments reversed, from) a remote host over SSH. For syncing whole directories or resuming interrupted transfers, rsync over ssh ("rsync -e ssh") is usually a better tool.}
    {Opens an interactive shell on a remote host over SSH. Add "-p <port>" for a non-default port, or "-i keyfile" to authenticate with a specific private key instead of the default one.}
    {Appends your public key to a remote account's ~/.ssh/authorized_keys over SSH -- the easiest way to set up key-based login without manually editing files. It prompts for that account's password once; after that, key auth works.}
    {Generates a new SSH key pair; ed25519 is the currently recommended algorithm -- smaller and faster than RSA at an equivalent security level. Keys land in ~/.ssh/id_ed25519 (private, keep this secret) and id_ed25519.pub (public, safe to share) by default.}
    {Enables sshd to start automatically at boot AND starts it right now, in one command. Note the unit is named "ssh" on Ubuntu, not "sshd" as on some other distros.}
    {Opens the port SSH listens on using ufw's built-in "OpenSSH" application profile, rather than remembering the port number. Do this BEFORE enabling ufw on a remote box, or "ufw enable" will lock you out over SSH immediately.}
}

# ---------------------------------------------------------------------
# Ubuntu Server Guide - Introduction to systemd
# ---------------------------------------------------------------------
set ::ubuntu_topic_desc(systemd)   "Service and boot management with systemd"
set ::ubuntu_topic_chapter(systemd) "Ubuntu Server Guide - Introduction to systemd"
set ::ubuntu_help(systemd) {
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
set ::ubuntu_help_detail(systemd) {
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
# Ubuntu Documentation - Troubleshooting and support
# ---------------------------------------------------------------------
set ::ubuntu_topic_desc(troubleshoot)   "Common troubleshooting and support resources"
set ::ubuntu_topic_chapter(troubleshoot) "Ubuntu Documentation - Support"
set ::ubuntu_help(troubleshoot) {
    {apropos <keyword> - Search man page descriptions by keyword}
    {apt --fix-broken install - Attempt to fix broken package dependencies}
    {apt-get check - Verify the package database for consistency}
    {dpkg --audit - Search for broken/partially-installed packages}
    {dpkg --configure -a - Resume interrupted package configuration}
    {man <command> - Read a command's manual page}
    {ubuntu-bug <pkg> - File an Ubuntu bug report with automatically attached diagnostics (Apport)}
    {ubuntu-support-status - Show support status/end-of-life dates for installed packages}
}
set ::ubuntu_help_detail(troubleshoot) {
    {Searches man page names and short descriptions for a keyword -- useful when you know roughly what you want to do but not the exact command name. Equivalent to "man -k <keyword>".}
    {Attempts to resolve broken dependencies (e.g. left over from a manual "dpkg -i" or an interrupted install), removing or installing packages as needed; the modern equivalent of the old "apt-get -f install". Run it with no other package name arguments.}
    {Verifies that the package database is internally consistent (no broken dependency graph) without downloading or installing anything -- a quick sanity check when apt is behaving oddly.}
    {Scans for packages left in a broken/partially-installed state and reports what it finds, without necessarily fixing anything by itself. Often the first diagnostic step before running dpkg --configure -a or apt --fix-broken install.}
    {Finishes configuring every package left half-installed, typically after an interrupted apt/dpkg operation. Usually the very first thing to try when apt refuses to proceed and mentions a previous interrupted run.}
    {Opens the full manual page for a command, covering every option and behavior in detail; press "q" to quit, "/word" to search within the page. The definitive reference to go to beyond any one-line summary here.}
    {Files a bug report against an installed package straight to Launchpad, using Apport to automatically gather relevant diagnostics (package versions, logs, a stack trace for a crash) and attach them. The standard, preferred way to report Ubuntu bugs rather than emailing a maintainer directly.}
    {Reports how much longer each installed package (grouped by source/archive) will receive security updates, and flags anything already past end-of-life or requiring Ubuntu Pro/ESM for continued coverage. Useful right after do-release-upgrade, or before deciding whether to upgrade at all.}
}

# ---------------------------------------------------------------------
# Ubuntu Server Guide - User management
# ---------------------------------------------------------------------
set ::ubuntu_topic_desc(users)   "User, group, and permission management"
set ::ubuntu_topic_chapter(users) "Ubuntu Server Guide - User management"
set ::ubuntu_help(users) {
    {addgroup <name> - Add a group}
    {adduser <name> - Interactively add a new user}
    {passwd <name> - Change a user's password}
    {su -l <name> - Switch to another user with a login shell}
    {sudo <command> - Run a command as another user; Ubuntu ships with the root account locked and expects admin work through sudo}
    {useradd -m <name> - Add a user with a home directory (low-level)}
    {userdel -r <name> - Delete a user and their home directory}
    {usermod -aG <group> <name> - Add a user to a supplementary group}
    {usermod -aG sudo <name> - Grant a user admin (sudo) rights}
    {visudo - Safely edit /etc/sudoers}
}
set ::ubuntu_help_detail(users) {
    {The interactive wrapper for creating a new group, the group equivalent of adduser. The lower-level, non-interactive tool is "groupadd <name>".}
    {The interactive way to add a user: creates the home directory, sets up a default shell, and prompts for a password and GECOS info (full name, etc) all in one go. It's a friendly wrapper around useradd/passwd/mkdir so you don't have to run each separately.}
    {Sets or changes a user's password interactively. Run as root/sudo to change another user's password, or with no argument to change your own. "passwd -l <name>" locks an account (disables password login) instead of deleting it.}
    {Switches to another user's account with a full login shell, loading their environment/profile as if they'd logged in directly. Requires that user's password, unless run via sudo -- and since Ubuntu's root account has no password set by default, "su" to root doesn't work unless you set one first; use "sudo -i" instead for a root shell.}
    {Runs a single command with another user's privileges (root by default), governed by rules in /etc/sudoers, rather than opening a persistent root shell. Ubuntu ships the root account locked (no usable password) by design, and grants the first user account sudo rights during install specifically so all admin work goes through sudo instead.}
    {The lower-level, non-interactive tool for creating an account. The "-m" is required to actually create a home directory -- without it, none is made. No password is set by default, so run "passwd <name>" afterward or the account can't log in with a password.}
    {Deletes a user account; "-r" also removes their home directory and mail spool. Without "-r" the account disappears but its home directory is left sitting on disk.}
    {Adds a user to an additional (supplementary) group without touching their existing group memberships. The "-a" ("append") is easy to forget -- leaving it off replaces ALL of the user's groups with just the one given, a common footgun. The user usually needs to log out and back in for the new group to take effect.}
    {Adds a user to the "sudo" group, which /etc/sudoers grants full admin rights to by default on Ubuntu -- this is how every account other than the initial installer account gets sudo access. The target user needs to log out and back in for the new group membership to take effect.}
    {Edits /etc/sudoers (and files under /etc/sudoers.d/) through a wrapper that syntax-checks the file before saving, so a typo can't lock everyone out of sudo/root. Always use this instead of opening sudoers in a plain text editor.}
}

