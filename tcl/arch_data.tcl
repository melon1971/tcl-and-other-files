# Copyright (C) 2026 seantmelon1971@gmail.com
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

# arch_data.tcl
#
# Reference data for !archhelp, covering Arch Linux, sourced from:
#   Arch Wiki - Installation guide - https://wiki.archlinux.org/title/Installation_guide
#   freeCodeCamp - How to Install Arch Linux -
#     https://www.freecodecamp.org/news/how-to-install-arch-linux/
#
# This file contains ONLY data. Edit/add topics here without touching the
# bot logic in archhelp.tcl. Same {command - description} shape and same
# ::arch_topic_desc/::arch_topic_chapter side arrays as deb_data.tcl /
# ubuntu_data.tcl use -- archhelp.tcl is built as their sibling.
#
#   set ::arch_help(<topic>) {
#       {command - description}
#       {command - description}
#       ...
#   }
#
# Also set ::arch_topic_desc(<topic>) to a one-line description shown
# when listing topics, and ::arch_topic_chapter(<topic>) to note which
# guide/section it corresponds to.
#
# Optionally set ::arch_help_detail(<topic>) to a list PARALLEL to
# ::arch_help(<topic>) -- same length, same order -- where each element
# is the in-depth write-up for the entry at that same index, or {} if no
# write-up has been added for that entry yet. This powers
# "!archhelp <topic> <command>" (e.g. "!archhelp pacman -Syu"), which
# shows just that one command's write-up instead of the whole topic's
# one-line summaries. A write-up can contain embedded newlines (\n) to be
# sent as multiple lines. If you add a new entry to ::arch_help(<topic>),
# either add a matching detail element at the same position (even {} as a
# placeholder) or leave the detail list short -- show_command falls back
# to the plain one-liner for any index past the end of the detail list.

array set ::arch_help {}
array set ::arch_topic_desc {}
array set ::arch_topic_chapter {}
array set ::arch_help_detail {}

# ---------------------------------------------------------------------
# Arch Wiki - About Arch
# ---------------------------------------------------------------------
set ::arch_topic_desc(about)   "What Arch is, releases, and where to get it"
set ::arch_topic_chapter(about) "Arch Wiki - About Arch / Installation guide"
set ::arch_help(about) {
    {archlinux-keyring - Package holding pacman's signing keys; keep it updated to avoid signature errors}
    {cat /etc/os-release - Show OS identification details}
    {pacman -Q - List all installed packages}
    {pacman -Qe - List only explicitly installed packages (not pulled in as a dependency)}
    {Rolling release - Arch has no version numbers or release cycle; a fully updated system is always "the latest Arch"}
    {uname -a - Show kernel and architecture info}
}
set ::arch_help_detail(about) {
    {Holds the PGP keys pacman uses to verify package signatures; a stale keyring is one of the most common reasons a long-neglected system suddenly fails to upgrade with signature errors. Update it explicitly ("pacman -Sy archlinux-keyring") before a full upgrade if the system hasn't been updated in a long time.}
    {A standardized (freedesktop.org) file most modern Linux distros ship, with fields like NAME, PRETTY_NAME, and ID=arch. Scripts should prefer this file over parsing pacman output when they just need to detect the distribution.}
    {Lists every installed package with its version, one per line -- both explicitly installed packages and everything pulled in as a dependency. Pipe through "wc -l" for a quick total package count.}
    {Narrows the listing to just packages you (or the installer) chose explicitly, excluding anything installed only because something else depends on it -- a clearer picture of what you've actually asked for versus what pacman pulled in to satisfy it.}
    {Arch has no numbered releases, editions, or fixed support windows the way Debian/Ubuntu do -- there's just one continuously updated Arch, and "pacman -Syu" today gets the same packages as anyone else's fully-updated Arch. The ISO you install from is only a snapshot of installer tooling; the resulting system is identical either way once fully updated.}
    {Prints kernel name, hostname, kernel release/version string, and CPU architecture in one line. Handy for confirming which kernel is running, but it says nothing about Arch itself -- Arch doesn't version the distribution the way this reports the kernel.}
}

# ---------------------------------------------------------------------
# Arch Wiki - AUR and helpers
# ---------------------------------------------------------------------
set ::arch_topic_desc(aur)   "The Arch User Repository and AUR helpers"
set ::arch_topic_chapter(aur) "Arch Wiki - Arch User Repository"
set ::arch_help(aur) {
    {AUR - A community-driven repository of PKGBUILDs, not officially supported; review before building}
    {git clone https://aur.archlinux.org/<pkg>.git - Clone an AUR package's build files}
    {makepkg -si - Build and install a package from a PKGBUILD in the current directory}
    {paru -S <pkg> - Install from the AUR using the paru helper}
    {yay -S <pkg> - Install from the AUR using the yay helper (itself installed via makepkg)}
}
set ::arch_help_detail(aur) {
    {Anyone can submit a PKGBUILD (a build recipe) to the AUR, and nothing there is checked or signed by Arch itself -- always read a PKGBUILD (and any referenced install scripts) before building it, since it can run arbitrary commands on your machine with your privileges.}
    {Downloads just a package's build files (the PKGBUILD and any supporting scripts/patches), not the software itself -- source code for the actual program is fetched separately during the build step, per the PKGBUILD's own instructions.}
    {Builds the package from a PKGBUILD in the current directory and installs it: "-s" resolves and installs missing build/run dependencies first (via pacman, prompting if needed), "-i" installs the resulting package once the build succeeds. Never run makepkg as root -- it refuses to by default for good reason.}
    {A Rust-based AUR helper similar in spirit to yay, often preferred for being faster and for showing PKGBUILD diffs before building so you can review changes on updates, not just on first install.}
    {yay wraps pacman and adds AUR support: searching, building, and installing AUR packages alongside regular repo packages through one familiar -S-style interface. It has no official Arch package, so it's typically bootstrapped once via a manual git clone + makepkg -si of yay itself.}
}

# ---------------------------------------------------------------------
# Arch Wiki Installation guide - Boot loader
# ---------------------------------------------------------------------
set ::arch_topic_desc(bootloader)   "Installing and configuring GRUB (or systemd-boot)"
set ::arch_topic_chapter(bootloader) "Arch Wiki Installation guide - Boot loader"
set ::arch_help(bootloader) {
    {bootctl install - Install systemd-boot instead of GRUB, on UEFI systems}
    {grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=GRUB - Install GRUB for UEFI systems}
    {grub-mkconfig -o /boot/grub/grub.cfg - Generate the GRUB configuration file}
    {pacman -S grub efibootmgr - Install GRUB and the EFI boot manager helper}
    {pacman -S intel-ucode - Install Intel CPU microcode updates (use amd-ucode on AMD systems)}
}
set ::arch_help_detail(bootloader) {
    {A lighter, UEFI-only alternative to GRUB with a far simpler config format -- reasonable if you're not dual-booting and don't need GRUB's more elaborate menu/theme features. Not usable on legacy BIOS systems; use GRUB there instead.}
    {Installs GRUB's UEFI boot files and registers a "GRUB" boot entry with firmware. --efi-directory must point at wherever you mounted the ESP earlier (commonly /boot or /boot/efi) -- getting this path wrong is one of the most common reasons a fresh Arch install won't boot.}
    {Scans the system (kernels, other OSes, microcode) and writes the actual GRUB menu config. Re-run this any time you add a kernel, change boot parameters, or set up dual-boot detection (os-prober) -- grub-install alone does NOT regenerate the menu.}
    {GRUB is the traditional, widely-documented boot loader choice supporting both UEFI and legacy BIOS; efibootmgr is the helper GRUB's installer uses on UEFI systems to actually register the boot entry with firmware, so both are needed together on UEFI.}
    {Microcode updates patch certain CPU-level bugs (including security issues) before the kernel and other software even start, and are loaded very early in boot -- install whichever package matches your actual CPU vendor, not both, and re-run grub-mkconfig (or the systemd-boot equivalent) afterward so it's picked up.}
}

# ---------------------------------------------------------------------
# Arch Wiki Installation guide - Chroot / Configure the system
# ---------------------------------------------------------------------
set ::arch_topic_desc(chroot)   "Entering and configuring the new installation"
set ::arch_topic_chapter(chroot) "Arch Wiki Installation guide - Chroot"
set ::arch_help(chroot) {
    {arch-chroot /mnt - Change root into the new installation to configure it}
    {echo LANG=en_US.UTF-8 > /etc/locale.conf - Set the system language}
    {echo myhostname > /etc/hostname - Set the machine's hostname}
    {hwclock --systohc - Set the hardware clock from the system clock (generates /etc/adjtime)}
    {ln -sf /usr/share/zoneinfo/<Region>/<City> /etc/localtime - Set the time zone}
    {locale-gen - Generate the locales uncommented in /etc/locale.gen}
    {nano /etc/locale.gen - Uncomment the locale(s) to generate, e.g. en_US.UTF-8 UTF-8}
}
set ::arch_help_detail(chroot) {
    {Changes root into /mnt so every command afterward runs as if you'd already booted into the new install (correct paths, correct package database) instead of the live environment -- everything else in this topic and the users/bootloader topics assumes you're inside this chroot already. Exit with "exit" or Ctrl-D when done configuring.}
    {Sets the system-wide default locale (language, formatting) via /etc/locale.conf. Whatever value you set here must be one of the locales you uncommented and generated in the previous two steps, or programs may fall back to the "C" locale unexpectedly.}
    {Sets the machine's hostname for this install; replace myhostname with an actual name. Also add matching entries to /etc/hosts (127.0.0.1 localhost, ::1 localhost, 127.0.1.1 myhostname) so local hostname lookups resolve correctly without needing DNS.}
    {The hardware (RTC) clock and the system clock can drift apart; this writes the current system time to the hardware clock and creates /etc/adjtime, which records whether the hardware clock is set to UTC or local time -- getting this wrong can cause dual-boot clock skew against Windows, which defaults to local time.}
    {/etc/localtime needs to be a symlink pointing at the matching zoneinfo file so the system knows its time zone; "-s" makes it a symlink (not a copy) and "-f" overwrites any existing link. Browse available zones under /usr/share/zoneinfo/ if you're unsure of the exact Region/City name.}
    {Reads /etc/locale.gen and actually generates the locale data for every line you uncommented. Must be run after editing locale.gen and before setting LANG in locale.conf, or LANG will point at a locale that doesn't exist yet.}
    {/etc/locale.gen lists every locale glibc CAN generate, all commented out by default; uncomment (remove the leading #) each one you actually want available on the system, e.g. "en_US.UTF-8 UTF-8". At minimum you need whichever locale you plan to set as LANG next.}
}

# ---------------------------------------------------------------------
# Arch Wiki - Xorg / desktop environments
# ---------------------------------------------------------------------
set ::arch_topic_desc(desktop)   "Xorg, display drivers, and desktop environments"
set ::arch_topic_chapter(desktop) "Arch Wiki - Xorg / Desktop environment"
set ::arch_help(desktop) {
    {pacman -S gnome - Install the GNOME desktop; enable with: systemctl enable gdm}
    {pacman -S nvidia nvidia-utils - Install proprietary NVIDIA drivers (or xf86-video-amdgpu/mesa for AMD, mesa for Intel)}
    {pacman -S plasma - Install KDE Plasma; enable with: systemctl enable sddm}
    {pacman -S plasma-meta konsole dolphin - A leaner Plasma install plus a terminal and file manager}
    {pacman -S xorg-server - Install the X display server}
}
set ::arch_help_detail(desktop) {
    {Installs the full GNOME desktop group. GNOME's session/login manager is GDM, which is a separate package/service you still need to enable ("systemctl enable gdm") -- installing the desktop packages alone won't give you a graphical login screen.}
    {Arch does not auto-detect and install a GPU driver for you the way some distros do -- pick the package matching your actual hardware: nvidia (+nvidia-utils) for proprietary NVIDIA, xf86-video-amdgpu (or the open mesa stack) for AMD, and mesa alone generally covers Intel integrated graphics.}
    {Installs the full KDE Plasma desktop group. Its typical login manager is SDDM, which similarly needs to be enabled separately ("systemctl enable sddm") to actually get a graphical login prompt on boot.}
    {plasma-meta installs a leaner Plasma core without the full application bundle "plasma" pulls in -- add konsole (terminal) and dolphin (file manager) explicitly since a minimal Plasma install doesn't assume you want any particular terminal or file manager.}
    {Installs the X.Org display server, needed by most traditional desktop environments and X11 apps (Wayland compositors like GNOME's or KDE's default session don't strictly need it, but plenty of software still assumes X is available, e.g. via XWayland).}
}

# ---------------------------------------------------------------------
# Arch Wiki Installation guide - Format the partitions
# ---------------------------------------------------------------------
set ::arch_topic_desc(format)   "Creating filesystems and swap on new partitions"
set ::arch_topic_chapter(format) "Arch Wiki Installation guide - Format the partitions"
set ::arch_help(format) {
    {mkfs.btrfs /dev/<root> - Format the root partition as Btrfs (alternative to ext4)}
    {mkfs.ext4 /dev/<root> - Format the root partition as ext4}
    {mkfs.fat -F32 /dev/<esp> - Format the EFI system partition as FAT32}
    {mkswap /dev/<swap> - Initialize a swap partition}
}
set ::arch_help_detail(format) {
    {Btrfs offers built-in snapshotting, checksumming, and compression, at the cost of a bit more complexity (subvolume layout is worth planning before install if you want easy snapshot-based rollback later). A common alternative to ext4 for users who want those features.}
    {ext4 is the traditional, well-tested default root filesystem choice for Arch -- solid, simple, and not requiring extra setup. Double-check the partition device (e.g. /dev/sda2, not /dev/sda) with lsblk first; this step is not reversible.}
    {FAT32 is the filesystem UEFI firmware itself understands, so the EFI System Partition MUST be formatted this way regardless of what filesystem you choose for root -- get the device name right here, since this erases anything already on that partition.}
    {Writes swap-space metadata to a partition so the kernel can use it; formatting alone doesn't activate it yet -- that's what "swapon" does next. Skip this entirely if you're using a swap file instead of a dedicated partition, or no swap at all.}
}

# ---------------------------------------------------------------------
# Arch Wiki - Kernel
# ---------------------------------------------------------------------
set ::arch_topic_desc(kernel)   "Kernel, modules, and hardware info"
set ::arch_topic_chapter(kernel) "Arch Wiki - Kernel"
set ::arch_help(kernel) {
    {dmesg - Show kernel ring buffer messages}
    {lsmod - List loaded kernel modules}
    {lspci - List PCI hardware}
    {lsusb - List USB hardware}
    {mkinitcpio -P - Regenerate initramfs images for every installed kernel}
    {modprobe -r <module> - Unload a kernel module}
    {modprobe <module> - Load a kernel module}
    {pacman -S linux linux-headers - Install (or reinstall) the stock kernel and matching headers}
    {pacman -S linux-lts - Install the Long Term Support kernel as a fallback alongside the stock one}
    {uname -r - Show the running kernel version}
}
set ::arch_help_detail(kernel) {
    {Shows the kernel ring buffer: boot messages, hardware detection, and driver/hardware errors. Add "-T" for human-readable timestamps, or pipe through "| tail" to see just the most recent entries -- often the first place to look after a hardware or driver problem.}
    {Lists kernel modules (drivers) currently loaded, with their size and what else depends on them. Cross-reference with "modinfo <module>" for details about a specific one.}
    {Lists PCI/PCIe devices (GPUs, network cards, controllers, etc) with vendor/device IDs. Add "-k" to also show which kernel driver is currently handling each device.}
    {Lists currently connected USB devices with vendor/product IDs. Add "-v" for very detailed, verbose per-device descriptor info.}
    {Rebuilds the initramfs (initial ramdisk) for every installed kernel using each one's preset file. Needed any time you hand-edit mkinitcpio.conf (hooks, modules); pacman normally regenerates it automatically via a hook whenever a kernel package is installed or updated, so you rarely need this except after a config change.}
    {Unloads a module, but only if nothing currently depends on it -- check the "Used by" column in lsmod first. Fails safely rather than yanking a module that's still in use.}
    {Loads a kernel module and anything it depends on, referenced by module name (not the .ko filename). This only persists until reboot unless you also add the module name to a file under /etc/modules-load.d/.}
    {linux is Arch's stock kernel package; linux-headers matches it and is required for building most out-of-tree kernel modules (e.g. some DKMS drivers) or AUR packages that ship them. Reinstalling both also regenerates the initramfs automatically via a pacman hook.}
    {Installs the Long Term Support kernel alongside (not instead of) linux -- both get their own boot entry. A common fallback to boot into if an update to the main linux kernel or its modules breaks something, since GRUB/systemd-boot will offer both.}
    {Prints just the running kernel's version/release string, e.g. 6.12.1-arch1-1. The way to confirm a kernel upgrade actually took effect after rebooting.}
}

# ---------------------------------------------------------------------
# Arch Wiki Installation guide - Mount the file systems
# ---------------------------------------------------------------------
set ::arch_topic_desc(mount)   "Mounting new filesystems before pacstrap"
set ::arch_topic_chapter(mount) "Arch Wiki Installation guide - Mount the file systems"
set ::arch_help(mount) {
    {mount --mkdir /dev/<esp> /mnt/boot - Mount the EFI system partition at /mnt/boot (or /mnt/boot/efi)}
    {mount /dev/<root> /mnt - Mount the root partition at /mnt}
    {swapon /dev/<swap> - Activate the swap partition}
}
set ::arch_help_detail(mount) {
    {"--mkdir" creates /mnt/boot automatically if it doesn't exist yet, avoiding a separate "mkdir -p" step. Some guides mount the ESP at /mnt/boot, others at /mnt/boot/efi -- either works, but must match whatever path you later tell the boot loader installer to use.}
    {Mounting root FIRST at /mnt is what makes pacstrap (and everything after it) target the new install instead of the live environment's own root -- every subsequent step in the guide assumes /mnt is where the new system lives.}
    {Activates the swap partition so it's usable immediately (useful if the install process itself needs swap, e.g. on low-RAM systems) and adds it to what genfstab will later pick up automatically for the new install's /etc/fstab.}
}

# ---------------------------------------------------------------------
# Arch Wiki Installation guide - Connect to the internet
# ---------------------------------------------------------------------
set ::arch_topic_desc(network)   "Getting online during and after install"
set ::arch_topic_chapter(network) "Arch Wiki Installation guide - Connect to the internet"
set ::arch_help(network) {
    {ip link - List network interfaces}
    {iwctl - Enter the interactive prompt; then: device list, station <dev> scan, station <dev> get-networks, station <dev> connect <SSID>}
    {ping archlinux.org - Verify connectivity}
    {systemctl enable NetworkManager - Enable NetworkManager to manage networking after install (also: systemd-networkd + iwd for a lighter setup)}
}
set ::arch_help_detail(network) {
    {Lists network interfaces the kernel sees (Ethernet, wireless, loopback) along with their up/down state -- useful for confirming an interface's actual device name (e.g. enp3s0, wlan0) before trying to bring it up. Wired connections with DHCP usually come up automatically in the live environment with no extra steps.}
    {The interactive wireless prompt for connecting to Wi-Fi: "device list" shows your wireless interface name, "station <dev> scan" starts a scan, "station <dev> get-networks" lists what it found, and "station <dev> connect <SSID>" joins a network (prompting for a password if it's secured). Exit the prompt with "exit" or Ctrl-D once connected.}
    {Confirms outbound connectivity and DNS resolution both work, by pinging a real hostname rather than just an IP. Ctrl-C to stop; if this fails but "ping 1.1.1.1" works, the problem is DNS specifically, not the connection itself.}
    {The live ISO handles networking automatically, but the installed system starts with nothing managing it -- you must pick and enable a network manager before rebooting or the new install may have no networking at all. NetworkManager is the friendliest all-purpose choice (Desktop-oriented, has nmcli/nmtui); systemd-networkd (declarative .network files) plus iwd for Wi-Fi is a lighter, more server-oriented alternative.}
}

# ---------------------------------------------------------------------
# Arch Wiki - pacman
# ---------------------------------------------------------------------
set ::arch_topic_desc(pacman)   "Package management with pacman"
set ::arch_topic_chapter(pacman) "Arch Wiki - pacman"
set ::arch_help(pacman) {
    {pacman -Qdt - List orphaned packages (installed as a dependency, no longer needed)}
    {pacman -Qi <pkg> - Show detailed info about an installed package}
    {pacman -Qtdq | xargs -r pacman -Rns - Remove all orphaned packages}
    {pacman -Rns <pkg> - Remove a package, its dependencies, and its config files}
    {pacman -Rs <pkg> - Remove a package and its unneeded dependencies}
    {pacman -S <pkg> - Install a package}
    {pacman -Sc - Clean the package cache of uninstalled/old versions}
    {pacman -Si <pkg> - Show detailed info about a repo package}
    {pacman -Ss <term> - Search the repositories for a package}
    {pacman -Syu - Sync repos and upgrade the whole system (always full-upgrade, never partial)}
}
set ::arch_help_detail(pacman) {
    {Lists packages that were installed only as a dependency of something else and are no longer required by anything currently installed -- these are candidates for removal, but pacman -Qdt itself only lists them, it doesn't remove anything.}
    {Shows the same kind of metadata as -Si but for a package that's already installed, plus install-specific fields like install date and install reason (explicit vs as-a-dependency).}
    {Pipes the list of orphaned package names into pacman -Rns to remove them in one go; "-q" on -Qtdq suppresses version info so xargs gets bare package names, and "-r" on xargs makes it a no-op (rather than erroring) when there are no orphans to remove.}
    {Removes a package, its now-unneeded dependencies, AND its configuration/backup files (.pacsave) for a fully clean uninstall -- use this instead of -Rs when you want no trace of the package's config left behind.}
    {Removes a package along with any dependencies that were only pulled in for it and aren't needed by anything else, but leaves its configuration files (under /etc) in place, so a later reinstall picks your old settings back up.}
    {Installs a package (and its dependencies) from the sync (repository) databases. Install several at once with "pacman -S pkg1 pkg2 pkg3" rather than running the command repeatedly.}
    {Removes cached .pkg.tar.zst files for packages no longer installed, or old versions of packages that are, freeing disk space in /var/cache/pacman/pkg/. Run "pacman -Scc" instead (more aggressively, asks for confirmation) to clear the cache entirely, including currently-installed versions -- useful to know before downgrading a package with a cached older copy.}
    {Shows a repository package's full metadata -- version, dependencies, size, description, licenses -- without installing it. Useful for double-checking you've got the right package name before running pacman -S.}
    {Searches package names and descriptions across all enabled repositories for a keyword, case-insensitively. Good for finding the exact package name when you only know roughly what you're after.}
    {Refreshes package databases AND upgrades every installed package in one atomic operation. Arch's rolling-release model means you should never do just a partial upgrade (installing one new package without syncing/upgrading everything else) -- that's a well-known way to break dependency resolution.}
}

# ---------------------------------------------------------------------
# Arch Wiki Installation guide - Select the mirrors / Install base packages
# ---------------------------------------------------------------------
set ::arch_topic_desc(pacstrap)   "Configuring mirrors and installing the base system"
set ::arch_topic_chapter(pacstrap) "Arch Wiki Installation guide - Select mirrors / Install essential packages"
set ::arch_help(pacstrap) {
    {genfstab -U /mnt >> /mnt/etc/fstab - Generate the new system's fstab using UUIDs}
    {pacstrap -K /mnt base linux linux-firmware - Install the base system and kernel into /mnt}
    {pacstrap -K /mnt base-devel sudo nano networkmanager - Common additions: build tools, sudo, an editor, and networking}
    {reflector --country <Country> --age 12 --protocol https --sort rate --save /etc/pacman.d/mirrorlist - Generate a fast, sorted mirrorlist}
}
set ::arch_help_detail(pacstrap) {
    {Writes mount entries for the new system's partitions into /mnt/etc/fstab, referencing them by UUID rather than device name (device letters like /dev/sda can shift between boots). "-U" is preferred over "-L" (label-based) unless you've deliberately set predictable partition labels. Always use ">>" (append), never ">" -- overwriting a freshly-created fstab with ">" on a second run wipes it.}
    {Installs the minimal base package group, the Linux kernel, and firmware blobs for detected hardware, directly into /mnt using the mirrorlist and keyring from the live environment. "-K" (recommended since 2022) initializes a fresh, independent pacman keyring inside the new install rather than reusing the live ISO's.}
    {None of these are installed by pacstrap's minimal "base" group -- base-devel is needed for building AUR packages later, sudo for admin access as a non-root user, an editor (nano here) for config files, and networkmanager so the new system can get online after reboot. Add or swap in whatever else you know you'll need before your first reboot, since the new system has nothing to bring the network up until you install and enable a network manager.}
    {The default mirrorlist ships unsorted, so downloads can be slow; reflector regenerates it filtered to a country, capped at a max mirror age (in hours), HTTPS only, sorted by download rate, and writes the result straight to the mirrorlist pacman reads. Run this before pacstrap for a noticeably faster base install.}
}

# ---------------------------------------------------------------------
# Arch Wiki Installation guide - Partition the disks
# ---------------------------------------------------------------------
set ::arch_topic_desc(partition)   "Partitioning disks before install"
set ::arch_topic_chapter(partition) "Arch Wiki Installation guide - Partition the disks"
set ::arch_help(partition) {
    {cfdisk /dev/<disk> - Interactive, menu-driven partitioning tool (recommended for beginners)}
    {fdisk /dev/<disk> - Interactive command-driven partitioning tool}
    {Layout (UEFI) - EFI system partition (~300-500MB+, type EFI System), swap partition, and root partition}
    {lsblk - List block devices to identify the target disk}
    {parted /dev/<disk> - Scriptable partitioning tool, GPT/MBR aware}
}
set ::arch_help_detail(partition) {
    {A full-screen, arrow-key-driven partitioning tool that shows the partition table as you build it and is generally considered the easiest for newcomers to use correctly. Nothing is written to disk until you explicitly choose "Write".}
    {A classic command-driven partitioning tool (type single letters like n/p/w at its own prompt) -- more terse than cfdisk but very standard and scriptable. "m" at its prompt lists all available commands.}
    {The Arch Wiki's recommended minimum layout for a UEFI install: an EFI System Partition formatted FAT32 (needed by the UEFI firmware itself to find a boot loader), a swap partition (size depends on RAM and whether you want hibernation), and a root partition taking the rest of the disk for everything else -- a separate /home partition is optional, not required.}
    {Shows a tree of block devices (disks and their existing partitions) with size and current mount point -- the first step, so you identify the correct target disk (e.g. /dev/sda vs /dev/nvme0n1) before running any partitioning tool against it and risking the wrong drive.}
    {A scripting-friendly partitioning tool that understands both GPT and MBR tables and can be driven non-interactively, e.g. "parted /dev/sda mkpart primary fat32 1MiB 513MiB" -- useful when partitioning needs to be reproducible or scripted rather than done by hand each time.}
}

# ---------------------------------------------------------------------
# Arch Wiki Installation guide - Pre-installation
# ---------------------------------------------------------------------
set ::arch_topic_desc(preinstall)   "Booting the ISO, console/keyboard, and boot mode"
set ::arch_topic_chapter(preinstall) "Arch Wiki Installation guide - Pre-installation"
set ::arch_help(preinstall) {
    {iwctl - Interactive wireless daemon prompt for connecting to Wi-Fi}
    {loadkeys <layout> - Set the console keyboard layout, e.g. loadkeys us}
    {ls /sys/firmware/efi/efivars - Confirm the system booted in UEFI mode (present = UEFI)}
    {setfont <font> - Change the console font (useful on HiDPI screens)}
    {timedatectl set-ntp true - Enable NTP time sync before installing}
}
set ::arch_help_detail(preinstall) {
    {Drops you into an iwd interactive shell for connecting to Wi-Fi from the live environment: "device list" to see your wireless interface name, "station <dev> scan" then "station <dev> get-networks" to find networks, and "station <dev> connect <SSID>" to join one (prompts for a password if needed). Type "exit" or Ctrl-D to leave the prompt once connected.}
    {The live ISO boots with a US keyboard layout by default; this swaps the console (TTY) layout to match your actual keyboard, e.g. "loadkeys de" for German. Layout names come from "localectl list-keymaps"; this only affects the text console, not any later graphical desktop layout.}
    {If this directory exists and lists files, the ISO booted via UEFI; if it doesn't exist, the system booted in legacy BIOS/CSM mode instead. This matters a lot later -- it decides whether you create a GPT partition table with an EFI System Partition, or an MBR table with a BIOS boot partition, and which boot loader install command you'll use.}
    {Some default console fonts render too small on a high-resolution screen. Fonts live under /usr/share/kbd/consolefonts/; try one like "setfont ter-132n" for a large, clearly-legible console font during install.}
    {Makes sure the system clock is accurate before installing, since a wrong clock can cause HTTPS mirror/certificate validation failures during pacstrap. "timedatectl status" shows current sync state.}
}

# ---------------------------------------------------------------------
# Arch Wiki - OpenSSH
# ---------------------------------------------------------------------
set ::arch_topic_desc(ssh)   "OpenSSH client and server basics"
set ::arch_topic_chapter(ssh) "Arch Wiki - OpenSSH"
set ::arch_help(ssh) {
    {/etc/ssh/sshd_config - SSH server configuration file}
    {pacman -S openssh - Install the SSH client and server}
    {scp file user@host:/path - Copy a file over SSH}
    {ssh user@host - Connect to a remote host}
    {ssh-copy-id user@host - Copy your public key to a remote host}
    {ssh-keygen -t ed25519 - Generate an SSH key pair}
    {systemctl enable --now sshd - Enable and start the SSH server}
}
set ::arch_help_detail(ssh) {
    {The server-side SSH daemon config: Port, PermitRootLogin, PasswordAuthentication, AllowUsers, and so on. Always run "sshd -t" to check syntax, and keep an existing session open, before restarting sshd after an edit -- a bad config can lock you out.}
    {Installs both the SSH client and server in one package -- unlike Debian/Ubuntu's split openssh-client/openssh-server packages, Arch ships them together, so this single install gets you outgoing "ssh" as well as the ability to run sshd.}
    {Copies a file to (or, with the arguments reversed, from) a remote host over SSH. For syncing whole directories or resuming interrupted transfers, rsync over ssh ("rsync -e ssh") is usually a better tool.}
    {Opens an interactive shell on a remote host over SSH. Add "-p <port>" for a non-default port, or "-i keyfile" to authenticate with a specific private key instead of the default one.}
    {Appends your public key to a remote account's ~/.ssh/authorized_keys over SSH -- the easiest way to set up key-based login without manually editing files. It prompts for that account's password once; after that, key auth works.}
    {Generates a new SSH key pair; ed25519 is the currently recommended algorithm -- smaller and faster than RSA at an equivalent security level. Keys land in ~/.ssh/id_ed25519 (private, keep this secret) and id_ed25519.pub (public, safe to share) by default.}
    {Enables sshd to start automatically at boot AND starts it right now, in one command. Arch's unit is named sshd (not ssh, as on Debian/Ubuntu) -- using the wrong unit name here is a common trip-up when following non-Arch guides.}
}

# ---------------------------------------------------------------------
# Arch Wiki - systemd
# ---------------------------------------------------------------------
set ::arch_topic_desc(systemd)   "Service and boot management with systemd"
set ::arch_topic_chapter(systemd) "Arch Wiki - systemd"
set ::arch_help(systemd) {
    {journalctl -u <unit> - Show logs for a specific unit}
    {journalctl -xb - Show logs for the current boot, with extra context}
    {systemctl enable --now <unit> - Enable and start a service in one step}
    {systemctl enable <unit> - Enable a service at boot}
    {systemctl list-units --type=service - List active services}
    {systemctl start <unit> - Start a service now}
    {systemctl status <unit> - Show a service's current status}
}
set ::arch_help_detail(systemd) {
    {Shows the systemd journal filtered to just one unit, oldest entries first. Add -f to follow it live as new lines arrive, or --since "today" to limit the range shown.}
    {-b limits the journal to the current boot; -x adds extra explanatory catalog text for certain error/warning codes. A standard first command to run after a service failed during boot or the system behaved oddly since starting up.}
    {Enables the service for future boots AND starts it immediately, in one command -- the usual choice right after installing something like NetworkManager or a display manager during setup.}
    {Creates the symlinks so the service starts automatically at future boots, but does NOT start it right now -- a common surprise on a fresh Arch install, where nothing is enabled by default unless the install guide or a package explicitly told you to.}
    {Lists every currently loaded service unit and its state (running, exited, failed, etc). Add --all to also see inactive/dead units that are still loaded but not running.}
    {Starts a service right now, for this boot only -- it does not change whether the service starts automatically after a reboot. Pair with "enable", or use "enable --now" to do both at once.}
    {Shows whether a unit is active/inactive/failed, its recent log lines, main PID, and cgroup CPU/memory info. The first thing to check whenever a service "isn't working" or a fresh install seems to be missing something.}
}

# ---------------------------------------------------------------------
# Arch Wiki - Troubleshooting / general reference
# ---------------------------------------------------------------------
set ::arch_topic_desc(troubleshoot)   "Common troubleshooting and general reference"
set ::arch_topic_chapter(troubleshoot) "Arch Wiki - General recommendations / System maintenance"
set ::arch_help(troubleshoot) {
    {arch-chroot /mnt - Chroot into an existing install from a live ISO to repair it}
    {dmesg - Show kernel ring buffer messages}
    {journalctl -p 3 -xb - Show only error-priority messages from the current boot}
    {man <command> - Read a command's manual page}
    {pacman -Qkk - Check installed files against the package database for corruption}
    {The Arch Wiki - The most authoritative reference for any Arch topic; search it before asking elsewhere}
}
set ::arch_help_detail(troubleshoot) {
    {Boots a live ISO and chroots into an already-installed system on disk (mounted at /mnt first, same as during install) to repair it from the outside -- the standard recovery path when the installed system itself won't boot far enough to fix from within.}
    {Shows the kernel ring buffer: boot messages, hardware detection, and driver/hardware errors. Add "-T" for human-readable timestamps, or pipe through "| tail" to see just the most recent entries.}
    {Filters the journal down to just error-priority (and worse) messages, restricted to the current boot -- a fast way to see what actually went wrong without wading through routine informational log noise.}
    {Opens the full manual page for a command; "q" to quit, "/word" to search within the page. The definitive reference for any single command's options and behavior.}
    {Verifies every file pacman thinks it installed still matches what's actually on disk (checksums, permissions, existence) -- flags corruption or accidental modification/deletion. Read-only; doesn't fix anything by itself, just reports.}
    {Arch deliberately keeps its packages close to upstream and expects users to consult documentation rather than distro-specific hand-holding; the Wiki covers installation, configuration, and troubleshooting for both Arch-specific and general Linux topics in far more depth than any one-line summary here can.}
}

# ---------------------------------------------------------------------
# Arch Wiki Installation guide - Root password / users
# ---------------------------------------------------------------------
set ::arch_topic_desc(users)   "Root password and creating a normal user"
set ::arch_topic_chapter(users) "Arch Wiki Installation guide - Root password"
set ::arch_help(users) {
    {EDITOR=nano visudo - Edit sudoers safely; uncomment "%wheel ALL=(ALL:ALL) ALL" to grant wheel sudo rights}
    {passwd - Set the root password (run inside arch-chroot)}
    {passwd <name> - Set that user's password}
    {useradd -m -G wheel <name> - Create a normal user with a home directory, in the wheel group}
}
set ::arch_help_detail(users) {
    {visudo opens /etc/sudoers in $EDITOR with syntax-checking before it lets you save, so a typo can't lock everyone out of sudo/root -- always use it instead of editing sudoers directly. Uncommenting the "%wheel" line is what actually grants sudo rights to everyone in the wheel group, which is otherwise just an empty, meaningless group membership.}
    {Sets the root account's password from inside the chroot -- Arch's installer does NOT set one for you like some distros' installers do, so skipping this leaves root with no usable password (not the same as "locked"; worth setting deliberately either way).}
    {Sets the password for the user account just created; without this the account exists but has no usable password and can't log in interactively.}
    {Creates a regular (non-root) user account: "-m" creates a home directory, "-G wheel" adds the account to the wheel group used for sudo access in the next step. Using a normal user for daily work instead of root is the recommended practice covered throughout the install guide.}
}

