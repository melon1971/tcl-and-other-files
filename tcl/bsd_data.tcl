# Copyright (C) 2026 seantmelon1971@gmail.com
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

# bsd_data.tcl
#
# Reference data for !bsdhelp, covering three BSDs:
#   freebsd  - https://docs.freebsd.org/en/books/handbook/
#   openbsd  - https://www.openbsdhandbook.com/
#   netbsd   - https://www.netbsd.org/docs/guide/en/
#
# This file contains ONLY data. Edit/add topics here without touching the
# bot logic in bsdhelp.tcl. Each OS gets its own set of arrays, named
# <os>_help / <os>_topic_desc / <os>_topic_chapter / <os>_help_detail, so
# existing FreeBSD data below is untouched by the OpenBSD/NetBSD additions.
# The bot logic looks these up dynamically by OS name (bsdhelp.tcl's procs
# build the array name as "::${os}_help" etc. at runtime, e.g. in
# bsdhelp::show_topic/show_command/find_command -- there's no single
# bsdhelp::arr helper, each proc builds the name itself), so adding a
# fourth OS later means adding another <os>_* set here, one line in
# ::bsdhelp_oses/::bsdhelp_osname/::bsdhelp_osref below, and a shortcut
# trigger + bind (and print_index line) for it in bsdhelp.tcl.
#
#   set ::<os>_help(<topic>) {
#       {command - description}
#       {command - description}
#       ...
#   }
#
# Also set ::<os>_topic_desc(<topic>) to a one-line description shown when
# listing topics, and ::<os>_topic_chapter(<topic>) to note which handbook/
# guide chapter it corresponds to.

# ---- Supported OSes: internal name -> display name / reference URL ----
set ::bsdhelp_oses {freebsd openbsd netbsd}
array set ::bsdhelp_osname {
    freebsd "FreeBSD"
    openbsd "OpenBSD"
    netbsd  "NetBSD"
}
array set ::bsdhelp_osref {
    freebsd "https://docs.freebsd.org/en/books/handbook/"
    openbsd "https://www.openbsdhandbook.com/"
    netbsd  "https://www.netbsd.org/docs/guide/en/"
}


# Optional in-depth command explanations. Entries are parallel to *_help arrays.
# Use !fbsdhelp <topic> <command> (and OpenBSD/NetBSD equivalents) to display.
array set ::freebsd_help_detail {}
array set ::openbsd_help_detail {}
array set ::netbsd_help_detail {}

array set ::freebsd_help {}
array set ::freebsd_topic_desc {}
array set ::freebsd_topic_chapter {}


# ---------------------------------------------------------------------
# Ch. 17 - Security Event Auditing
# ---------------------------------------------------------------------
set ::freebsd_topic_desc(audit)   "Security event auditing (audit(4))"
set ::freebsd_topic_chapter(audit) "Handbook Ch. 17 - Security Event Auditing"
set ::freebsd_help(audit) {
    {audit -n - Force rotation of the current audit log}
    {praudit /dev/stdin - Pretty-print audit trail records}
    {service auditd start - Start the audit daemon}
    {sysrc auditd_enable=YES - Enable the audit daemon at boot}
}

# ---------------------------------------------------------------------
# Ch. 3 - UNIX Basics
# ---------------------------------------------------------------------
set ::freebsd_topic_desc(basics)   "General UNIX/FreeBSD basics: permissions, processes, directory layout"
set ::freebsd_topic_chapter(basics) "Handbook Ch. 3 - UNIX Basics"
set ::freebsd_help(basics) {
    {apropos <keyword> - Search man page descriptions by keyword}
    {chmod <mode> <file> - Change file permissions}
    {chown <user>:<group> <file> - Change file owner/group}
    {fg / bg - Resume a job in the foreground/background}
    {find <path> -name <pattern> - Search for files by name}
    {jobs - List background/suspended jobs}
    {kill <pid> - Send a signal (default TERM) to a process}
    {killall <name> - Kill processes by name}
    {locate <name> - Search a prebuilt filename database (updatedb first)}
    {ls -la - List all files including hidden, in long format}
    {man <command> - Read the manual page for a command}
    {ps aux - List all running processes}
    {top - Interactive real-time process viewer}
}

# ---------------------------------------------------------------------
# Ch. 21 - Virtualization
# ---------------------------------------------------------------------
set ::freebsd_topic_desc(bhyve)   "The bhyve hypervisor for virtual machines"
set ::freebsd_topic_chapter(bhyve) "Handbook Ch. 21 - Virtualization"
set ::freebsd_help(bhyve) {
    {bhyve -c 2 -m 1G ... <vmname> - Start a bhyve virtual machine}
    {bhyvectl --vm=<vmname> --destroy - Destroy a running bhyve VM}
    {kldload vmm - Load the bhyve kernel module}
    {sysrc vmm_load=YES - Load vmm.ko automatically at boot}
    {vm create <vmname> - Create a new VM with vm-bhyve}
    {vm init - Initialize vm-bhyve after installing sysutils/vm-bhyve}
    {vm list - List VMs managed by vm-bhyve}
    {vm start <vmname> - Start a VM with vm-bhyve}
}
set ::freebsd_help_detail(bhyve) {
    {}
    {}
    {bhyve - FreeBSD native hypervisor.
vmm provides hardware virtualization support.
bhyve starts virtual machines from configured devices.
bhyvectl provides VM control operations.
Use vm-bhyve for simplified lifecycle management.}
    {}
    {}
    {}
    {}
    {}
}

# ---------------------------------------------------------------------
# Ch. 7 - Desktop Environments / Applications
# ---------------------------------------------------------------------
set ::freebsd_topic_desc(desktop)   "Desktop environments and desktop applications"
set ::freebsd_topic_chapter(desktop) "Handbook Ch. 6-7 - X11 / Desktop Applications"
set ::freebsd_help(desktop) {
    {pkg install gnome - Install the GNOME desktop environment}
    {pkg install plasma6-desktop - Install the KDE Plasma desktop}
    {pkg install xfce - Install the Xfce desktop environment}
    {sysrc gdm_enable=YES - Enable the GDM display/login manager}
    {sysrc slim_enable=YES - Enable the SLiM display/login manager}
}

# ---------------------------------------------------------------------
# Ch. 25 - DTrace
# ---------------------------------------------------------------------
set ::freebsd_topic_desc(dtrace)   "Dynamic tracing with DTrace"
set ::freebsd_topic_chapter(dtrace) "Handbook Ch. 25 - DTrace"
set ::freebsd_help(dtrace) {
    {dtrace -l - List available DTrace probes}
    {dtrace -n 'syscall::open*:entry { printf("%s", execname); }' - Trace open syscalls by process name}
    {kldload dtraceall - Load all DTrace kernel providers}
}

# ---------------------------------------------------------------------
# Ch. 19 - GEOM: Modular Disk Transformation Framework
# ---------------------------------------------------------------------
set ::freebsd_topic_desc(geom)   "GEOM: RAID, encryption, and disk transforms"
set ::freebsd_topic_chapter(geom) "Handbook Ch. 19 - GEOM"
set ::freebsd_help(geom) {
    {geli attach <device> - Attach/unlock a GELI-encrypted device}
    {geli init <device> - Initialize GEOM-based disk encryption on a device}
    {gmirror label -v gm0 <device> - Create a GEOM mirror (RAID1)}
    {gpart show -l - Show partitions with their GPT labels}
    {graid3 label -v r3 <dev1> <dev2> <dev3> - Create a GEOM RAID3 set}
    {gstripe label -v st0 <dev1> <dev2> - Create a GEOM stripe (RAID0)}
}
set ::freebsd_help_detail(geom) {
    {}
    {}
    {GEOM - FreeBSD storage transformation framework.
gpart manages partition tables.
gmirror provides software RAID1.
geli provides block-level encryption.
Always verify device names before destructive storage commands.}
    {}
    {}
    {}
}

# ---------------------------------------------------------------------
# Ch. 2 - Installing FreeBSD
# ---------------------------------------------------------------------
set ::freebsd_topic_desc(install)   "Installing FreeBSD with bsdinstall"
set ::freebsd_topic_chapter(install) "Handbook Ch. 2 - Installing FreeBSD"
set ::freebsd_help(install) {
    {bsdconfig - Post-install configuration menu (users, network, etc.)}
    {bsdinstall - Launch the FreeBSD text-mode installer}
    {dd if=FreeBSD.img of=/dev/daX bs=1M conv=sync - Write install image to a USB drive}
    {sysrc hostname=<name> - Set the system hostname post-install}
}

# ---------------------------------------------------------------------
# Ch. 15 - Jails
# ---------------------------------------------------------------------
set ::freebsd_topic_desc(jails)   "FreeBSD Jails for OS-level virtualization"
set ::freebsd_topic_chapter(jails) "Handbook Ch. 15 - Jails"
set ::freebsd_help(jails) {
    {ezjail-admin create <name> <ip> - Create a jail with ezjail}
    {ezjail-admin list - List jails managed by ezjail}
    {iocage console <name> - Attach to an iocage jail's console}
    {iocage create -n <name> -r <release> - Create a new iocage jail}
    {iocage list - List jails managed by iocage}
    {jail -c path=/jails/j1 name=j1 host.hostname=j1 ip4.addr=<ip> command=/bin/sh - Create/start a jail manually}
    {jexec <jail> <command> - Execute a command inside a jail}
    {jls - List running jails}
    {sysrc jail_enable=YES - Enable jails at boot}
}
set ::freebsd_help_detail(jails) {
    {}
    {}
    {}
    {}
    {}
    {}
    {}
    {}
    {jails - FreeBSD OS-level virtualization.
jls lists active jails.
jexec enters a running jail environment.
jail.conf provides persistent jail definitions.
Use separate datasets and resource limits when running production services in jails.}
}

# ---------------------------------------------------------------------
# Ch. 9 - Configuring the FreeBSD Kernel
# ---------------------------------------------------------------------
set ::freebsd_topic_desc(kernel)   "Building and configuring a custom kernel"
set ::freebsd_topic_chapter(kernel) "Handbook Ch. 9 - Configuring the FreeBSD Kernel"
set ::freebsd_help(kernel) {
    {config KERNELNAME - Configure a custom kernel (in /usr/src/sys/<arch>/conf)}
    {kldload <module> - Load a kernel module}
    {kldstat - List loaded kernel modules}
    {kldunload <module> - Unload a kernel module}
    {make buildkernel KERNCONF=<name> - Build a custom kernel}
    {make installkernel KERNCONF=<name> - Install a custom kernel}
    {sysctl -a - List all kernel state variables}
    {sysctl <name>=<value> - Set a kernel state variable at runtime}
}
set ::freebsd_help_detail(kernel) {
    {kernel - FreeBSD kernel management.
kldstat lists loaded kernel modules.
kldload loads a module without rebooting.
sysctl displays and changes tunable kernel variables.
Custom kernels should be tested before replacing a working production kernel.}
    {}
    {}
    {}
    {}
    {}
    {}
    {}
}

# ---------------------------------------------------------------------
# Ch. 23 - Localization (L10N)
# ---------------------------------------------------------------------
set ::freebsd_topic_desc(l10n)   "Localization and internationalization"
set ::freebsd_topic_chapter(l10n) "Handbook Ch. 23 - Localization"
set ::freebsd_help(l10n) {
    {bsdconfig console_menu keymap - Interactively choose a console keymap (menu-driven alternative to editing rc.conf by hand)}
    {locale - Show current locale settings}
    {sysrc keymap=<name> - Set the console keymap}
    {tzsetup - Interactively set the system timezone}
}

# ---------------------------------------------------------------------
# Ch. 11 - Linux Binary Compatibility
# ---------------------------------------------------------------------
set ::freebsd_topic_desc(linuxemu)   "Running Linux binaries on FreeBSD"
set ::freebsd_topic_chapter(linuxemu) "Handbook Ch. 11 - Linux Binary Compatibility"
set ::freebsd_help(linuxemu) {
    {brandelf -t Linux <binary> - Mark a binary as ELF/Linux ABI}
    {pkg install linux_base-rl9 - Install a Linux userland base (Rocky Linux 9; linux_base-c7 is deprecated/EOL)}
    {service linux start - Start the Linux compatibility layer now}
    {sysrc linux_enable=YES - Enable the Linux compatibility layer at boot}
}

# ---------------------------------------------------------------------
# Ch. 16 - Mandatory Access Control (MAC)
# ---------------------------------------------------------------------
set ::freebsd_topic_desc(mac)   "Mandatory Access Control framework"
set ::freebsd_topic_chapter(mac) "Handbook Ch. 16 - Mandatory Access Control"
set ::freebsd_help(mac) {
    {getfmac <file> - Get the MAC label of a file}
    {kldload mac_bsdextended - Load the extended BSD MAC policy module}
    {setfmac <label> <file> - Set the MAC label of a file}
    {sysrc mac_bsdextended_enable=YES - Enable MAC BSD-extended at boot}
}

# ---------------------------------------------------------------------
# Ch. 33 - Electronic Mail
# ---------------------------------------------------------------------
set ::freebsd_topic_desc(mail)   "Configuring and using electronic mail"
set ::freebsd_topic_chapter(mail) "Handbook Ch. 33 - Electronic Mail"
set ::freebsd_help(mail) {
    {mailq - Show the mail queue}
    {newaliases - Rebuild the sendmail aliases database}
    {pkg install postfix - Install the Postfix MTA as an alternative}
    {sysrc sendmail_enable=NONE - Disable Sendmail (e.g. if using Postfix)}
    {sysrc sendmail_enable=YES - Enable Sendmail at boot}
}

# ---------------------------------------------------------------------
# Ch. 8 - Multimedia
# ---------------------------------------------------------------------
set ::freebsd_topic_desc(multimedia)   "Sound, video and multimedia setup"
set ::freebsd_topic_chapter(multimedia) "Handbook Ch. 8 - Multimedia"
set ::freebsd_help(multimedia) {
    {cat /dev/sndstat - Show detected sound devices}
    {kldload snd_hda - Load the HDA sound driver now}
    {mixer vol 80 - Set the volume mixer level}
    {pkg install mpv - Install the mpv media player}
    {sysrc kld_list+=snd_hda - Load the HDA sound driver at boot}
}

# ---------------------------------------------------------------------
# Ch. 32 - Advanced Networking
# ---------------------------------------------------------------------
set ::freebsd_topic_desc(network)   "Networking configuration and diagnostics"
set ::freebsd_topic_chapter(network) "Handbook Ch. 32 - Advanced Networking"
set ::freebsd_help(network) {
    {fetch <url> - Download a file with the base-system fetch(1), no package needed}
    {host <name> / drill <name> - Resolve a hostname}
    {ifconfig - Show/configure network interfaces}
    {ifconfig <if> inet <ip> netmask <mask> - Assign a static IPv4 address}
    {ifconfig <if> up|down - Bring an interface up or down}
    {ifconfig wlan0 create wlandev <dev> - Create a wireless interface}
    {netstat -an - Show active network connections}
    {netstat -rn - Show the routing table}
    {pfctl -e - Enable PF}
    {pfctl -f /etc/pf.conf - (Re)load the PF ruleset}
    {ping <host> - Test network connectivity}
    {pkg install wget - Install wget (fetch(1) is the base-system alternative)}
    {service netif restart - Restart networking}
    {service pf start - Start the PF firewall}
    {service routing restart - Restart routing}
    {sysrc defaultrouter=<ip> - Set the default gateway}
    {sysrc wlans_<dev>=wlan0 - Associate a wireless interface at boot}
    {tcpdump -i <if> - Capture packets on an interface}
    {wget <url> - Download a file over HTTP/HTTPS/FTP}
}
set ::freebsd_help_detail(network) {
    {}
    {}
    {Network troubleshooting on FreeBSD.
ifconfig displays and configures interfaces.
route -n get default shows the current default gateway.
sockstat lists listening sockets and network users.
netstat -rn displays routing information.
Use tcpdump for packet-level troubleshooting.}
    {}
    {}
    {}
    {}
    {}
    {}
    {}
    {}
    {}
    {}
    {}
    {}
    {}
    {}
    {}
    {}
}

# -----------------------------------------------------------------------
# Advanced networking troubleshooting
# -----------------------------------------------------------------------
set ::freebsd_topic_desc(networking)   "Advanced networking troubleshooting"
set ::freebsd_topic_chapter(networking) "Handbook - Network Servers and Configuration"
set ::freebsd_help(networking) {
    {ifconfig -a - Show interfaces and addresses}
    {netstat -rn - Show routing table}
    {sockstat -4 -6 - Show listening sockets}
    {tcpdump -ni <iface> - Capture network traffic}
    {traceroute <host> - Trace network path}
}

# -----------------------------------------------------------------------
# PF firewall administration
# -----------------------------------------------------------------------
set ::freebsd_topic_desc(pfadmin)   "PF firewall administration"
set ::freebsd_topic_chapter(pfadmin) "Handbook - Firewalls"
set ::freebsd_help(pfadmin) {
    {pfctl -f /etc/pf.conf - Reload firewall rules}
    {pfctl -nf /etc/pf.conf - Test firewall syntax}
    {pfctl -si - Show PF statistics}
    {pfctl -sr - Show active rules}
    {pfctl -ss - Show state table}
}
set ::freebsd_help_detail(pfadmin) {
    {pfctl - FreeBSD Packet Filter firewall management.
pfctl -nf /etc/pf.conf checks rules without loading them.
pfctl -f /etc/pf.conf loads firewall rules.
pfctl -sr displays active rules.
Always validate firewall changes before remote reloads.}
    {}
    {}
    {}
    {}
}

# ---------------------------------------------------------------------
# Ch. 5 - Installing Applications: Packages and Ports
# ---------------------------------------------------------------------
set ::freebsd_topic_desc(pkg)   "Binary package management with pkg(8)"
set ::freebsd_topic_chapter(pkg) "Handbook Ch. 5 - Installing Applications"
set ::freebsd_help(pkg) {
    {pkg audit -F - Check installed packages for known vulnerabilities}
    {pkg autoremove - Remove orphaned dependencies}
    {pkg clean - Clean the local package cache}
    {pkg delete <name> - Alias for pkg remove}
    {pkg info - List installed packages}
    {pkg info <name> - Show details about an installed package}
    {pkg install <name> - Install a binary package}
    {pkg lock <name> / pkg unlock <name> - Lock/unlock a package version}
    {pkg remove <name> - Remove an installed package}
    {pkg search <name> - Search for a package by name}
    {pkg update - Update the local package repository catalogue}
    {pkg upgrade - Upgrade all installed packages}
    {pkg version -v - Compare installed vs available package versions}
    {pkg which <file> - Show which package owns a file}
}
set ::freebsd_help_detail(pkg) {
    {}
    {}
    {}
    {}
    {}
    {}
    {pkg - FreeBSD package management overview.
pkg install <name> installs software from the configured repository.
pkg update refreshes repository metadata before upgrades.
pkg upgrade updates installed packages. Always review changes on servers before applying.}
    {}
    {}
    {}
    {}
    {}
    {}
    {}
}

# -----------------------------------------------------------------------
# Package management and Ports Collection administration
# -----------------------------------------------------------------------
set ::freebsd_topic_desc(pkgports)   "Package management and Ports Collection administration"
set ::freebsd_topic_chapter(pkgports) "Handbook - Installing Applications"
set ::freebsd_help(pkgports) {
    {make -C /usr/ports/<category>/<port> install clean - Build and install a port}
    {pkg info - List installed packages}
    {pkg install <name> - Install a binary package}
    {pkg search <term> - Search available packages}
    {pkg update - Refresh the package catalog}
    {pkg upgrade - Upgrade installed packages}
    {git clone --depth 1 https://git.FreeBSD.org/ports.git /usr/ports - Fetch the ports tree via Git (current method; portsnap below is legacy)}
    {portsnap fetch extract - Download and extract the Ports tree (legacy method; removed from the current Handbook in favor of Git)}
}

# -----------------------------------------------------------------------
# Building software from the Ports Collection
# -----------------------------------------------------------------------
set ::freebsd_topic_desc(ports)   "Building software from the Ports Collection"
set ::freebsd_topic_chapter(ports) "Handbook Ch. 5 - Installing Applications"
set ::freebsd_help(ports) {
    {cd /usr/ports/<category>/<port> && make install clean - Build and install a port}
    {git clone https://git.FreeBSD.org/ports.git /usr/ports - Fetch the ports tree via Git}
    {make config - Configure build options for a port}
    {make config-recursive - Configure options for a port and its dependencies}
    {make deinstall - Remove an installed port}
    {make search name=<name> - Search the ports tree for a name}
    {portmaster -a - Update all installed ports (portmaster)}
    {portsnap fetch extract - Fetch and extract the ports tree (legacy method)}
    {portsnap fetch update - Update an existing ports tree (legacy method)}
    {portupgrade -a - Update all installed ports (portupgrade)}
    {poudriere bulk -j <jail> -p <ports> -f <pkglist> - Bulk-build packages with Poudriere}
    {poudriere ports -c - Create a ports tree for Poudriere bulk building}
}

# ---------------------------------------------------------------------
# Ch. 10 - Printing
# ---------------------------------------------------------------------
set ::freebsd_topic_desc(printing)   "Printer setup and CUPS"
set ::freebsd_topic_chapter(printing) "Handbook Ch. 10 - Printing"
set ::freebsd_help(printing) {
    {lpr <file> - Print a file}
    {lpstat -p - List printers and their status}
    {pkg install cups cups-filters - Install CUPS printing system}
    {sysrc cupsd_enable=YES - Enable the CUPS daemon}
}

# -----------------------------------------------------------------------
# Boot recovery and troubleshooting
# -----------------------------------------------------------------------
set ::freebsd_topic_desc(recovery)   "Boot recovery and troubleshooting"
set ::freebsd_topic_chapter(recovery) "FreeBSD recovery"
set ::freebsd_help(recovery) {
    {boot -s - Single user recovery mode}
    {dmesg - Review kernel messages}
    {freebsd-update fetch - Check base updates}
    {freebsd-update install - Install fetched updates}
    {fsck - Check filesystems during maintenance}
}

# ---------------------------------------------------------------------
# Ch. 14 - Security
# ---------------------------------------------------------------------
set ::freebsd_topic_desc(security)   "General system security tools"
set ::freebsd_topic_chapter(security) "Handbook Ch. 14 - Security"
set ::freebsd_help(security) {
    {ipfw / pf / ipfilter - FreeBSD's three supported firewall packet filters}
    {openssl s_client -connect host:443 - Test a TLS connection}
    {pkg audit -F - Check installed packages for known vulnerabilities}
    {pkg install security/sudo - Install sudo}
    {pw lock <user> / pw unlock <user> - Lock/unlock a user account}
    {security/openssh-portable - Recommended up-to-date OpenSSH port/package}
    {service sshd restart - Restart the SSH daemon}
    {sysrc sshd_enable=YES - Enable the SSH daemon}
    {visudo - Safely edit /usr/local/etc/sudoers}
}

# -----------------------------------------------------------------------
# Service management and startup configuration
# -----------------------------------------------------------------------
set ::freebsd_topic_desc(services)   "Service management and startup configuration"
set ::freebsd_topic_chapter(services) "FreeBSD services"
set ::freebsd_help(services) {
    {periodic daily - Run periodic maintenance jobs}
    {service -e - List enabled services}
    {service <name> restart - Restart a service}
    {service <name> status - Check service state}
    {sysrc <name>=<value> - Manage rc.conf settings}
}
set ::freebsd_help_detail(services) {
    {}
    {}
    {}
    {}
    {FreeBSD rc.conf and service management.
sysrc safely edits rc.conf variables.
service <name> status checks service state.
service <name> restart reloads a daemon.
Avoid editing generated configuration blindly; prefer sysrc when available.}
}

# ---------------------------------------------------------------------
# Ch. 18 - Storage
# ---------------------------------------------------------------------
set ::freebsd_topic_desc(storage)   "Disks, partitions, and filesystems (UFS)"
set ::freebsd_topic_chapter(storage) "Handbook Ch. 18 - Storage"
set ::freebsd_help(storage) {
    {fsck -y <device> - Check and repair a UFS filesystem}
    {geom disk list - List detected disk devices}
    {gpart add -t freebsd-swap <device> - Add a swap partition}
    {gpart add -t freebsd-ufs <device> - Add a UFS partition}
    {gpart create -s gpt <device> - Create a GPT partition scheme}
    {gpart show - Show partition layout of disks}
    {growfs <device> - Grow a UFS filesystem to fill its partition}
    {mdconfig -a -t vnode -f <file> - Attach a memory disk backed by a file}
    {mount <device> <mountpoint> - Mount a filesystem}
    {newfs <device> - Create a UFS filesystem}
    {swapon -a - Enable all swap devices listed in /etc/fstab}
    {umount <mountpoint> - Unmount a filesystem}
}

# -----------------------------------------------------------------------
# General system administration: services, rc.conf, boot
# -----------------------------------------------------------------------
set ::freebsd_topic_desc(system)   "General system administration: services, rc.conf, boot"
set ::freebsd_topic_chapter(system) "Handbook Ch. 27 - System Administration"
set ::freebsd_help(system) {
    {cron / crontab -e - Schedule recurring tasks for the current user}
    {newsyslog - Rotate system log files}
    {periodic daily - Manually run the daily system maintenance scripts}
    {rcorder /etc/rc.d/* - Show the boot-time service startup order}
    {service -e - List all services enabled at boot}
    {service <name> start|stop|restart|status - Manage a system service}
    {shutdown -h now - Halt the system}
    {shutdown -p now - Power off the system}
    {shutdown -r now - Reboot the system}
    {sysrc -a - List all rc.conf settings currently in effect}
    {sysrc <name>=<value> - Safely edit /etc/rc.conf values}
    {uname -a - Show kernel/system information}
}

# ---------------------------------------------------------------------
# Ch. 24 - Updating and Upgrading FreeBSD
# ---------------------------------------------------------------------
set ::freebsd_topic_desc(updating)   "Keeping FreeBSD and its source tree up to date"
set ::freebsd_topic_chapter(updating) "Handbook Ch. 24 - Updating and Upgrading FreeBSD"
set ::freebsd_help(updating) {
    {etcupdate - Alternative tool for merging /etc changes after an upgrade}
    {freebsd-update fetch install - Fetch and install security/errata updates}
    {freebsd-update upgrade -r <version> - Upgrade to a new FreeBSD release}
    {freebsd-version - Show the running FreeBSD userland version}
    {freebsd-version -k - Show the running FreeBSD kernel version}
    {git -C /usr/src pull - Update the source tree via Git}
    {make buildworld - Rebuild the FreeBSD base system from source}
    {make installworld - Install the newly built base system}
    {mergemaster -Ui - Merge configuration file changes after an upgrade}
}
set ::freebsd_help_detail(updating) {
    {}
    {freebsd-update - Updates supported FreeBSD base systems.
freebsd-update fetch downloads available security and release patches.
freebsd-update install applies the staged updates and may require a reboot.}
    {}
    {}
    {}
    {}
    {}
    {}
    {}
}

# ---------------------------------------------------------------------
# Ch. 27 - System Administration Basics (users/groups/rc.conf/services)
# ---------------------------------------------------------------------
set ::freebsd_topic_desc(users)   "User and group account management"
set ::freebsd_topic_chapter(users) "Handbook Ch. 27 - System Administration"
set ::freebsd_help(users) {
    {adduser - Interactively add a new user}
    {chpass <name> - Edit a user's account information}
    {passwd <name> - Change a user's password}
    {pw groupadd <name> - Add a group}
    {pw groupmod <name> -m <user> - Add a user to a group}
    {pw useradd <name> - Add a user (non-interactive)}
    {pw userdel <name> - Delete a user}
    {rmuser <name> - Interactively remove a user and their files}
    {su - Switch user (root by default)}
}

# ---------------------------------------------------------------------
# Ch. 6 - The X Window System
# ---------------------------------------------------------------------
set ::freebsd_topic_desc(x11)   "Installing and configuring the X Window System"
set ::freebsd_topic_chapter(x11) "Handbook Ch. 6 - The X Window System"
set ::freebsd_help(x11) {
    {pkg install xorg - Install the full X.Org distribution}
    {pkg install xorg-minimal - Install a minimal X.Org distribution}
    {startx - Start X using ~/.xinitrc}
    {sysrc dbus_enable=YES - Enable D-Bus (required by many desktops)}
    {sysrc hald_enable=YES - Enable HAL (older hardware abstraction, if needed)}
    {Xorg -configure - Generate an initial xorg.conf}
}

# ---------------------------------------------------------------------
# Ch. 20 - The Z File System (ZFS)
# ---------------------------------------------------------------------
set ::freebsd_topic_desc(zfs)   "The Z File System: pools, datasets, snapshots"
set ::freebsd_topic_chapter(zfs) "Handbook Ch. 20 - The Z File System (ZFS)"
set ::freebsd_help(zfs) {
    {bectl activate <name> - Activate a boot environment for next boot}
    {bectl create <name> - Create a ZFS boot environment}
    {bectl list - List ZFS boot environments}
    {zfs create <pool>/<dataset> - Create a new ZFS dataset}
    {zfs list - List ZFS filesystems and volumes}
    {zfs rollback <pool>/<dataset>@<name> - Roll back to a snapshot}
    {zfs send <pool>/<dataset>@<snap> | zfs recv <dest> - Replicate a snapshot}
    {zfs set compression=lz4 <pool>/<dataset> - Enable compression on a dataset}
    {zfs snapshot <pool>/<dataset>@<name> - Create a snapshot}
    {zpool create <pool> <vdevs> - Create a new ZFS pool}
    {zpool list - List ZFS pools and their capacity}
    {zpool scrub <pool> - Scrub a pool for data integrity errors}
    {zpool status - Show ZFS pool status}
}
set ::freebsd_help_detail(zfs) {
    {}
    {}
    {}
    {}
    {}
    {}
    {}
    {}
    {}
    {}
    {}
    {}
    {zfs - FreeBSD ZFS storage administration.
zpool status checks pool health.
zpool scrub starts a data integrity scan.
zfs list displays datasets.
zfs snapshot creates point-in-time recovery points.
Use snapshots carefully because retained snapshots consume storage space.}
}

# -----------------------------------------------------------------------
# ZFS storage administration and maintenance
# -----------------------------------------------------------------------
set ::freebsd_topic_desc(zfsadmin)   "ZFS storage administration and maintenance"
set ::freebsd_topic_chapter(zfsadmin) "Handbook - ZFS"
set ::freebsd_help(zfsadmin) {
    {zfs get all <dataset> - Display dataset properties}
    {zfs list - Display datasets}
    {zfs rollback <pool>/<dataset>@<snap> - Roll back a dataset}
    {zfs snapshot <pool>/<dataset>@<snap> - Create a snapshot}
    {zpool list - Display storage pools}
    {zpool scrub <pool> - Verify pool data integrity}
    {zpool status - Check pool health}
}

set ::freebsd_topics [lsort [array names ::freebsd_help]]

array set ::openbsd_help {}
array set ::openbsd_topic_desc {}
array set ::openbsd_topic_chapter {}


# -----------------------------------------------------------------------
# Disk partitioning and filesystems (FFS)
# -----------------------------------------------------------------------
set ::openbsd_topic_desc(disks)   "Disk partitioning and filesystems (FFS)"
set ::openbsd_topic_chapter(disks) "OpenBSD Handbook - Disks"
set ::openbsd_help(disks) {
    {disklabel -E <device> - Interactively edit a disk label}
    {disklabel <device> - Show or edit a disk's BSD partition label}
    {fsck <device> - Check and repair an FFS filesystem}
    {mount <device> <mountpoint> - Mount a filesystem}
    {newfs <device> - Create an FFS filesystem on a partition}
    {swapctl -a <device> - Add a swap partition}
    {umount <mountpoint> - Unmount a filesystem}
}

# -----------------------------------------------------------------------
# OpenBSD security hardening workflow
# -----------------------------------------------------------------------
set ::openbsd_topic_desc(hardening)   "OpenBSD security hardening workflow"
set ::openbsd_topic_chapter(hardening) "OpenBSD security administration"
set ::openbsd_help(hardening) {
    {doas - Secure replacement for sudo}
    {rcctl check <service> - Check service status}
    {sysctl -a - Display kernel security settings}
    {syspatch - Install official binary patches}
    {sysupgrade - Upgrade between OpenBSD releases}
}

# -----------------------------------------------------------------------
# The base httpd(8) web server and relayd
# -----------------------------------------------------------------------
set ::openbsd_topic_desc(httpd)   "The base httpd(8) web server and relayd"
set ::openbsd_topic_chapter(httpd) "OpenBSD Handbook - httpd / relayd"
set ::openbsd_help(httpd) {
    {httpd -n - Syntax-check /etc/httpd.conf without starting}
    {rcctl enable httpd - Enable the base httpd web server at boot}
    {rcctl enable relayd - Enable relayd (relay/load balancer) at boot}
    {rcctl start httpd - Start the httpd web server}
    {relayctl show summary - Show relayd's current relay/host status}
}

# -----------------------------------------------------------------------
# Installing OpenBSD
# -----------------------------------------------------------------------
set ::openbsd_topic_desc(install)   "Installing OpenBSD"
set ::openbsd_topic_chapter(install) "OpenBSD Handbook - Installation"
set ::openbsd_help(install) {
    {bsd.rd - Boot the RAMDISK installer/upgrade kernel}
    {install69 (or install<version>) - Run the interactive installer once booted}
    {sysmerge - Merge /etc changes after an upgrade}
    {sysupgrade - Automated upgrade to the next OpenBSD release}
    {upgrade69 (or upgrade<version>) - Run the interactive in-place upgrader}
}
set ::openbsd_help_detail(install) {
    {OpenBSD installation and upgrades.
installXX.fs images are used for installation media.
sysupgrade automates supported release upgrades.
syspatch applies official security patches.
Read release notes before major version upgrades.}
    {}
    {}
    {}
    {}
}

# -----------------------------------------------------------------------
# System maintenance and upgrades
# -----------------------------------------------------------------------
set ::openbsd_topic_desc(maintenance)   "System maintenance and upgrades"
set ::openbsd_topic_chapter(maintenance) "OpenBSD administration"
set ::openbsd_help(maintenance) {
    {dmesg - Review kernel messages}
    {pkg_add -u - Update installed packages}
    {syspatch - Apply binary security patches}
    {sysupgrade - Upgrade to a newer release}
}

# -----------------------------------------------------------------------
# Network interfaces and configuration
# -----------------------------------------------------------------------
set ::openbsd_topic_desc(network)   "Network interfaces and configuration"
set ::openbsd_topic_chapter(network) "OpenBSD Handbook - Networking"
set ::openbsd_help(network) {
    {echo "<gateway>" > /etc/mygate - Set the default gateway persistently}
    {echo "dhcp" > /etc/hostname.<if> - Configure an interface for DHCP at boot}
    {ftp <url> - Download a file with the base-system ftp(1), no package needed}
    {ifconfig - Show/configure network interfaces}
    {ifconfig <if> <ip> netmask <mask> - Assign a static IPv4 address}
    {ping <host> - Test network connectivity}
    {pkg_add wget - Install wget}
    {route -n show - Show the routing table}
    {sh /etc/netstart - Apply /etc/hostname.* configuration now}
    {tcpdump -i <if> - Capture packets on an interface}
    {wget <url> - Download a file over HTTP/HTTPS/FTP}
}

# -----------------------------------------------------------------------
# OpenBSD network troubleshooting
# -----------------------------------------------------------------------
set ::openbsd_topic_desc(networking)   "OpenBSD network troubleshooting"
set ::openbsd_topic_chapter(networking) "OpenBSD networking"
set ::openbsd_help(networking) {
    {ifconfig -a - Display interfaces}
    {netstat -an - Show connections}
    {route -n show - Display routes}
    {tcpdump -ni <iface> - Capture packets}
}

# -----------------------------------------------------------------------
# The PF packet filter firewall
# -----------------------------------------------------------------------
set ::openbsd_topic_desc(pf)   "The PF packet filter firewall"
set ::openbsd_topic_chapter(pf) "OpenBSD Handbook - PF (Packet Filter)"
set ::openbsd_help(pf) {
    {pfctl -d - Disable PF}
    {pfctl -e - Enable PF}
    {pfctl -f /etc/pf.conf - (Re)load the PF ruleset}
    {pfctl -si - Show PF filter/state statistics}
    {pfctl -sr - Show the currently loaded ruleset}
    {pfctl -ss - Show the current state table}
    {rcctl enable pf - Enable PF at boot}
}
set ::openbsd_help_detail(pf) {
    {}
    {PF firewall administration.
pfctl -nf /etc/pf.conf checks syntax.
pfctl -f /etc/pf.conf loads a ruleset.
pfctl -sr displays loaded rules.
pfctl -ss shows active states.
Use anchors to organize large firewall configurations.}
    {}
    {}
    {}
    {}
    {}
}

# -----------------------------------------------------------------------
# Advanced PF firewall operations
# -----------------------------------------------------------------------
set ::openbsd_topic_desc(pfadvanced)   "Advanced PF firewall operations"
set ::openbsd_topic_chapter(pfadvanced) "OpenBSD PF administration"
set ::openbsd_help(pfadvanced) {
    {pfctl -f /etc/pf.conf - Reload PF rules}
    {pfctl -nf /etc/pf.conf - Validate PF rules}
    {pfctl -sr - Display loaded rules}
    {pfctl -ss - Display active states}
    {tcpdump -nettti pflog0 - Inspect blocked traffic}
}

# -----------------------------------------------------------------------
# Binary package management
# -----------------------------------------------------------------------
set ::openbsd_topic_desc(pkg)   "Binary package management"
set ::openbsd_topic_chapter(pkg) "OpenBSD Handbook - Packages"
set ::openbsd_help(pkg) {
    {pkg_add -u - Update all installed packages}
    {pkg_add <name> - Install a binary package}
    {pkg_delete <name> - Remove an installed package}
    {pkg_info - List installed packages}
    {pkg_info -L <name> - List files owned by an installed package}
    {pkg_info -Q <name> - Search for a package by name}
    {pkg_locate <file> - Find which package provides a file}
}

# -----------------------------------------------------------------------
# OpenBSD pledge security restrictions
# -----------------------------------------------------------------------
set ::openbsd_topic_desc(pledge)   "OpenBSD pledge security restrictions"
set ::openbsd_topic_chapter(pledge) "OpenBSD security"
set ::openbsd_help(pledge) {
    {doas <command> - Execute administrative commands}
    {man pledge - Read pledge documentation}
    {sysctl kern.securelevel - Check security level}
}
set ::openbsd_help_detail(pledge) {
    {}
    {pledge and unveil - OpenBSD application security features.
pledge restricts available system operations.
unveil restricts filesystem visibility.
Programs should request only the permissions they require.}
    {}
}

# -----------------------------------------------------------------------
# Building software from the Ports tree
# -----------------------------------------------------------------------
set ::openbsd_topic_desc(ports)   "Building software from the Ports tree"
set ::openbsd_topic_chapter(ports) "OpenBSD Handbook - Ports"
set ::openbsd_help(ports) {
    {cd /usr/ports/<category>/<port> && make install - Build and install a port}
    {cvs -d anoncvs@anoncvs.<mirror>.org:/cvs get -P ports - Fetch the ports tree via CVS}
    {make clean - Clean a port's work directory after building}
    {make package - Build a binary package from a port}
    {make search key=<name> - Search the ports tree by keyword}
}

# -----------------------------------------------------------------------
# Security tools: doas, syspatch, signify
# -----------------------------------------------------------------------
set ::openbsd_topic_desc(security)   "Security tools: doas, syspatch, signify"
set ::openbsd_topic_chapter(security) "OpenBSD Handbook - Security"
set ::openbsd_help(security) {
    {doas <command> - Run a command as another user (sudo replacement)}
    {signify -V -p <pubkey> -m <file> - Verify a file's cryptographic signature}
    {ssh-keygen -t ed25519 - Generate an SSH key pair}
    {syspatch - Apply binary security/errata patches}
    {syspatch -l - List installed syspatches}
    {vi /etc/doas.conf - Edit the doas configuration}
}
set ::openbsd_help_detail(security) {
    {OpenBSD security model.
The base system is designed with secure defaults.
Use doas instead of unrestricted root login.
Review sshd_config, pf.conf, and user permissions regularly.
Keep the base system patched with syspatch.}
    {}
    {}
    {}
    {}
    {doas - OpenBSD privilege escalation tool.
The doas.conf file controls which users may run commands as root.
Use minimal permissions instead of unrestricted administrative access.
Test configuration with doas -C before deployment.}
}

# -----------------------------------------------------------------------
# Service management with rcctl
# -----------------------------------------------------------------------
set ::openbsd_topic_desc(services)   "Service management with rcctl"
set ::openbsd_topic_chapter(services) "OpenBSD Handbook - Services / rc.d"
set ::openbsd_help(services) {
    {rcctl disable <service> - Disable a service at boot}
    {rcctl enable <service> - Enable a service at boot}
    {rcctl ls on - List all services enabled at boot}
    {rcctl order - Show the boot-time service startup order}
    {rcctl start <service> - Start a service now}
    {rcctl stop <service> - Stop a service now}
}
set ::openbsd_help_detail(services) {
    {}
    {rcctl - OpenBSD service management.
rcctl check <service> checks status.
rcctl enable <service> enables startup.
rcctl start and stop control running daemons.
Prefer rcctl over manually editing startup scripts.}
    {}
    {}
    {}
    {}
}

# -----------------------------------------------------------------------
# Disk and filesystem administration
# -----------------------------------------------------------------------
set ::openbsd_topic_desc(storage)   "Disk and filesystem administration"
set ::openbsd_topic_chapter(storage) "OpenBSD storage"
set ::openbsd_help(storage) {
    {df -h - Show filesystem usage}
    {disklabel - Display disk labels}
    {fsck - Check filesystems}
    {mount - Mount filesystems}
}

# -----------------------------------------------------------------------
# User and account management
# -----------------------------------------------------------------------
set ::openbsd_topic_desc(users)   "User and account management"
set ::openbsd_topic_chapter(users) "OpenBSD Handbook - Users"
set ::openbsd_help(users) {
    {adduser - Interactively add a new user}
    {groupadd <name> - Add a group}
    {passwd <name> - Change a user's password}
    {useradd -m <name> - Add a user with a home directory}
    {userdel -r <name> - Delete a user and their home directory}
    {usermod - Modify an existing user account}
}

set ::openbsd_topics [lsort [array names ::openbsd_help]]

array set ::netbsd_help {}
array set ::netbsd_topic_desc {}
array set ::netbsd_topic_chapter {}


# -----------------------------------------------------------------------
# Disk labels, partitions, and filesystems
# -----------------------------------------------------------------------
set ::netbsd_topic_desc(disks)   "Disk labels, partitions, and filesystems"
set ::netbsd_topic_chapter(disks) "NetBSD Guide - Preparing your hard disk"
set ::netbsd_help(disks) {
    {disklabel -e <device> - Interactively edit a disk label}
    {disklabel <device> - Show or edit a disk's BSD partition label}
    {fsck <device> - Check and repair an FFS filesystem}
    {mount <device> <mountpoint> - Mount a filesystem}
    {newfs <device> - Create an FFS filesystem on a partition}
    {raidctl -c <config> <raid-device> - Configure a RAIDframe software RAID set}
    {swapctl -a <device> - Add a swap partition}
    {umount <mountpoint> - Unmount a filesystem}
}

# -----------------------------------------------------------------------
# Installing NetBSD
# -----------------------------------------------------------------------
set ::netbsd_topic_desc(install)   "Installing NetBSD"
set ::netbsd_topic_chapter(install) "NetBSD Guide - Installation"
set ::netbsd_help(install) {
    {dd if=NetBSD.img of=/dev/rsdXc bs=1m - Write an install image to removable media}
    {postinstall check - Check for pending /etc config file updates}
    {postinstall fix - Apply pending /etc config file updates}
    {sysinst - Launch the NetBSD interactive installer}
}

# -----------------------------------------------------------------------
# Building and configuring a custom kernel
# -----------------------------------------------------------------------
set ::netbsd_topic_desc(kernel)   "Building and configuring a custom kernel"
set ::netbsd_topic_chapter(kernel) "NetBSD Guide - Building and installing a kernel"
set ::netbsd_help(kernel) {
    {build.sh -U kernel=<KERNCONF> - Build a kernel using the build.sh toolchain}
    {build.sh -U release - Build a full NetBSD release from source}
    {config <KERNCONF> - Configure a custom kernel from a config file}
    {modload <module> - Load a kernel module}
    {modstat - List loaded kernel modules}
    {modunload <module> - Unload a kernel module}
}

# -----------------------------------------------------------------------
# Network configuration and the NPF firewall
# -----------------------------------------------------------------------
set ::netbsd_topic_desc(network)   "Network configuration and the NPF firewall"
set ::netbsd_topic_chapter(network) "NetBSD Guide - Networking"
set ::netbsd_help(network) {
    {dhcpcd <if> - Obtain an address via DHCP on an interface}
    {ftp <url> - Download a file with the base-system ftp(1), no package needed}
    {ifconfig - Show/configure network interfaces}
    {ifconfig <if> inet <ip> netmask <mask> - Assign a static IPv4 address}
    {npfctl reload - Reload the NPF ruleset from /etc/npf.conf}
    {npfctl show - Show the currently loaded NPF ruleset}
    {npfctl start / npfctl stop - Start/stop the NPF firewall}
    {ping <host> - Test network connectivity}
    {pkgin install wget - Install wget}
    {route -n show - Show the routing table}
    {wget <url> - Download a file over HTTP/HTTPS/FTP}
}
set ::netbsd_help_detail(network) {
    {}
    {}
    {}
    {}
    {NPF firewall administration.
npfctl reload loads /etc/npf.conf.
npfctl show displays active rules.
Test firewall changes locally before applying remotely.}
    {}
    {}
    {}
    {}
    {}
    {}
}

# -----------------------------------------------------------------------
# Package management with pkgsrc
# -----------------------------------------------------------------------
set ::netbsd_topic_desc(pkgsrc)   "Package management with pkgsrc"
set ::netbsd_topic_chapter(pkgsrc) "NetBSD Guide - The pkgsrc packages collection"
set ::netbsd_help(pkgsrc) {
    {cd /usr/pkgsrc/<category>/<pkg> && make install - Build and install from pkgsrc source}
    {make package - Build a binary package from a pkgsrc entry}
    {pkg_add <name> - Install a precompiled package directly}
    {pkg_delete <name> - Remove an installed package directly}
    {pkg_info - List installed packages}
    {pkgin install <name> - Install a binary package via pkgin}
    {pkgin remove <name> - Remove an installed package}
    {pkgin search <name> - Search for a package by name}
    {pkgin update - Update the local pkgin package summary}
    {pkgin upgrade - Upgrade all installed packages}
}
set ::netbsd_help_detail(pkgsrc) {
    {}
    {}
    {}
    {}
    {}
    {pkgsrc software collection.
pkgsrc provides portable software building across many platforms.
pkgin manages binary packages.
The pkgsrc tree can also build software from source with make.
Keep pkgsrc packages synchronized with the supported branch.}
    {}
    {}
    {}
    {}
}

# -----------------------------------------------------------------------
# NetBSD rc.d service management
# -----------------------------------------------------------------------
set ::netbsd_topic_desc(rcadmin)   "NetBSD rc.d service management"
set ::netbsd_topic_chapter(rcadmin) "NetBSD system administration"
set ::netbsd_help(rcadmin) {
    {service <name> start - Start a service}
    {service <name> status - Check service status}
    {service <name> stop - Stop a service}
    {vi /etc/rc.conf - Edit rc.conf settings (sysrc is FreeBSD-only; NetBSD has none in base)}
}
set ::netbsd_help_detail(rcadmin) {
    {rc.d service management.
service <name> start starts a daemon.
service <name> stop stops a daemon.
rc.conf controls persistent service settings.
Use the rc.d framework rather than custom startup scripts when possible.}
    {}
    {}
    {}
}

# -----------------------------------------------------------------------
# The rc.d service framework
# -----------------------------------------------------------------------
set ::netbsd_topic_desc(services)   "The rc.d service framework"
set ::netbsd_topic_chapter(services) "NetBSD Guide - The rc.d system"
set ::netbsd_help(services) {
    {/etc/rc.d/<service> start|stop|restart|status - Manage a service directly}
    {echo '<service>=YES' >> /etc/rc.conf - Enable a service at boot}
    {rcorder /etc/rc.d/* - Show the boot-time service startup order}
    {sysctl -w <name>=<value> - Set a kernel state variable at runtime}
}

# -----------------------------------------------------------------------
# NetBSD disk and filesystem administration
# -----------------------------------------------------------------------
set ::netbsd_topic_desc(storage)   "NetBSD disk and filesystem administration"
set ::netbsd_topic_chapter(storage) "NetBSD storage administration"
set ::netbsd_help(storage) {
    {df -h - Display filesystem usage}
    {fsck <device> - Check filesystem integrity}
    {gpt show <disk> - Display GPT partitions}
    {mount - Display mounted filesystems}
}
set ::netbsd_help_detail(storage) {
    {}
    {}
    {Storage administration on NetBSD.
gpt tools manage partition layouts.
mount displays attached filesystems.
fsck checks filesystem consistency.
Verify disks carefully before running repair operations.}
    {}
}

# -----------------------------------------------------------------------
# User and account management
# -----------------------------------------------------------------------
set ::netbsd_topic_desc(users)   "User and account management"
set ::netbsd_topic_chapter(users) "NetBSD Guide - Managing users and groups"
set ::netbsd_help(users) {
    {groupadd <name> - Add a group}
    {passwd <name> - Change a user's password}
    {pwd_mkdb /etc/master.passwd - Rebuild the password database after manual edits}
    {useradd -m <name> - Add a user with a home directory}
    {userdel -r <name> - Delete a user and their home directory}
    {usermod - Modify an existing user account}
}

# -----------------------------------------------------------------------
# Virtualization with the Xen hypervisor
# -----------------------------------------------------------------------
set ::netbsd_topic_desc(xen)   "Virtualization with the Xen hypervisor"
set ::netbsd_topic_chapter(xen) "NetBSD Guide - NetBSD as a Xen host or guest"
set ::netbsd_help(xen) {
    {xl console <domain> - Attach to a domU's console}
    {xl create <config> - Start a Xen domU from a config file}
    {xl destroy <domain> - Forcibly stop a domU}
    {xl list - List running Xen domains (dom0/domUs)}
    {xl shutdown <domain> - Gracefully shut down a domU}
}
set ::netbsd_help_detail(xen) {
    {}
    {}
    {}
    {Xen virtualization on NetBSD.
xl list displays Xen domains.
xl create starts configured guests.
xl console connects to guest consoles.
Keep dom0 updated because it controls guest security and resources.}
    {}
}

set ::netbsd_topics [lsort [array names ::netbsd_help]]
