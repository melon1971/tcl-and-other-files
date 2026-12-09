# Copyright (C) 2026 seantmelon1971@gmail.com
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

# win_data.tcl
#
# Reference data for !winhelp, covering Windows (11/10), sourced from:
#   Windows Commands (Microsoft Learn) - https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/windows-commands
#   Windows Package Manager / winget   - https://learn.microsoft.com/en-us/windows/package-manager/
#   Keyboard shortcuts in Windows       - https://support.microsoft.com/en-us/windows/keyboard-shortcuts-in-windows-dcc61a57-8ff0-cffe-9796-cb9706c75eec
#   Teclast "User Guide - Laptop (Windows)" - the manufacturer quick-start
#     booklet covering first boot, Wi-Fi setup, activation, and after-sales
#     support for this class of Windows 11 laptop
#
# This file contains ONLY data. Edit/add topics here without touching the
# bot logic in winhelp.tcl.
#
#   set ::windows_help(<topic>) {
#       {command - description}
#       {command - description}
#       ...
#   }
#
# Also set ::windows_topic_desc(<topic>) to a one-line description shown
# when listing topics, and ::windows_topic_chapter(<topic>) to note which
# source section it corresponds to.
#
# Optionally set ::windows_help_detail(<topic>) to a list PARALLEL to
# ::windows_help(<topic>) -- same length, same order -- where each element
# is the in-depth write-up for the entry at that same index, or {} if no
# write-up has been added for that entry yet. This powers
# "!winhelp <topic> <command>" (e.g. "!winhelp winget upgrade"), which
# shows just that one command's write-up instead of the whole topic's
# one-line summaries. A write-up can contain embedded newlines (\n) to be
# sent as multiple lines. If you add a new entry to ::windows_help(<topic>),
# either add a matching detail element at the same position (even {} as a
# placeholder) or leave the detail list short -- show_command falls back
# to the plain one-liner for any index past the end of the detail list.

array set ::windows_help {}
array set ::windows_topic_desc {}
array set ::windows_topic_chapter {}
array set ::windows_help_detail {}

# ---------------------------------------------------------------------
# About Windows - version/edition/build identification
# ---------------------------------------------------------------------
set ::windows_topic_desc(about)   "What Windows is running, version, edition, and build"
set ::windows_topic_chapter(about) "Microsoft Support - About your PC / winver"
set ::windows_help(about) {
    {Editions - Home, Pro, Enterprise, Education; Pro adds BitLocker, Group Policy, RDP hosting, Hyper-V}
    {Settings > System > About - GUI equivalent of winver, plus device specs and Copy device ID}
    {systeminfo - Full system report: OS, BIOS, memory, install date}
    {Windows 10 end of support - October 14, 2025; unsupported systems should upgrade or enroll in Extended Security Updates}
    {Windows key + Pause/Break - Legacy shortcut straight to the System properties page}
    {winver - Open the About Windows box: version, edition, and build number}
}
set ::windows_help_detail(about) {
    {Home covers everyday consumer use. Pro adds BitLocker device encryption, the Group Policy Editor, the ability to host incoming Remote Desktop connections, and Hyper-V virtualization. Enterprise and Education layer further management and volume-licensing features on top of Pro.}
    {The Settings-app equivalent of winver, but adds full device specs (processor, installed RAM, device ID, product ID) and a one-click Copy button for pasting the device ID into a support request.}
    {Prints a long, scriptable text report: OS name and version, BIOS version, boot device, installed hotfixes, and total/available physical memory, among much more. Slower than winver but far more detailed; pipe through findstr to pull one field, e.g. systeminfo | findstr /B /C:"OS Version".}
    {Windows 10 stopped receiving free security updates on this date. Devices that can't move to Windows 11 should enroll in the paid Extended Security Updates (ESU) program or plan a migration to new hardware or a supported OS.}
    {On keyboards with a Pause/Break key, this jumps straight to the classic System properties page (device name, edition, activation) without opening Settings first -- a holdover from older Windows versions that still works today.}
    {Opens a small dialog with the OS edition, version (e.g. 25H2), build number, and whether the copy is activated. The fastest way to confirm exactly what a machine is running before troubleshooting or comparing it against a known-good system.}
}

# ---------------------------------------------------------------------
# Devices, drivers & Bluetooth
# ---------------------------------------------------------------------
set ::windows_topic_desc(devices)   "Device Manager, drivers, and Bluetooth pairing"
set ::windows_topic_chapter(devices) "Windows Commands - Device Manager / pnputil"
set ::windows_help(devices) {
    {Bluetooth pairing - Settings > Bluetooth & devices > Add device > Bluetooth, select the device, confirm the passkey}
    {devmgmt.msc - Open Device Manager: view/update/disable hardware devices}
    {driverquery - List installed device drivers}
    {pnputil /add-driver <inf> /install - Install a driver package}
    {pnputil /enum-devices - List Plug and Play devices from the command line}
    {Settings > Bluetooth & devices - Add a Bluetooth or other device, manage pairings}
    {Settings > Bluetooth & devices > Printers & scanners - Add/remove printers}
}
set ::windows_help_detail(devices) {
    {Bluetooth devices must be in their own pairing/discoverable mode (check the accessory's manual) before Windows will find them in this list; confirming the passkey on both sides completes the pairing handshake.}
    {The graphical hardware tree: every detected device grouped by category, with a yellow warning icon flagging driver problems. Right-click a device for Update driver, Disable, or Properties (including its Events tab, useful for tracing intermittent hardware faults).}
    {Prints every installed driver with its module name, display name, and driver date/version in a plain table; add /v for a more detailed (verbose) listing including the driver's file path.}
    {Adds a driver package (.inf) to the driver store and, with /install, installs it immediately onto matching hardware -- the command-line path for deploying a driver Windows Update doesn't offer automatically.}
    {Lists Plug and Play devices and their instance IDs from a command line or script, without opening the Device Manager GUI -- useful for automation or remote troubleshooting where there's no interactive desktop.}
    {The central hub for pairing any wireless accessory -- Bluetooth devices, wireless displays, and some USB devices Windows can auto-detect -- as well as reviewing and removing devices already paired.}
    {Manages printer and scanner connections specifically -- add a new one, remove one no longer in use, and set which installed printer is the default for new print jobs.}
}

# ---------------------------------------------------------------------
# Disks & storage
# ---------------------------------------------------------------------
set ::windows_topic_desc(disks)   "Disks, partitions, and filesystems"
set ::windows_topic_chapter(disks) "Windows Commands - diskpart / chkdsk"
set ::windows_help(disks) {
    {chkdsk <drive:> - Check a volume for filesystem errors}
    {chkdsk <drive:> /f /r - Fix errors and locate bad sectors}
    {defrag <drive:> - Defragment/optimize a volume (SSD-aware since Windows 8)}
    {diskmgmt.msc - Open Disk Management: partition, format, resize volumes}
    {diskpart - Command-line disk partitioning utility (list disk, select disk, create partition)}
    {format <drive:> /fs:NTFS - Format a volume with the NTFS filesystem}
    {fsutil - Advanced filesystem utility (quotas, hardlinks, volume info)}
    {mountvol - List or manage volume mount points}
    {vssadmin list shadows - List Volume Shadow Copy snapshots}
}
set ::windows_help_detail(disks) {
    {Scans a volume for filesystem inconsistencies and bad sectors and reports what it finds, without fixing anything by default when run against a mounted drive without /f -- a read-only diagnostic pass.}
    {Actually repairs any errors found (/f) and locates and marks bad sectors (/r), recovering readable data from them where possible. Often requires a reboot to run against the system drive since it can't lock a volume that's in active use.}
    {Reorganizes fragmented file data on spinning disks for faster access; on SSDs, modern Windows instead runs a lighter "optimize" (TRIM) pass rather than traditional defragmentation, since physical fragmentation doesn't slow down flash storage the same way.}
    {The graphical disk tool: shrink/extend/format/delete partitions and volumes with a visual map of every physical disk. The safest starting point for most everyday partitioning tasks, since it warns before destructive operations.}
    {A powerful but unforgiving interactive (or scriptable) partitioning shell; "list disk" shows physical disks, "select disk N" targets one, and subsequent commands (create partition, format, assign) operate on whatever is currently selected -- double-check the selected disk before any destructive command, since diskpart does not ask "are you sure" the way Disk Management does.}
    {Wipes the volume and lays down a fresh NTFS filesystem -- NTFS is the standard choice for internal Windows drives, supporting large file sizes, permissions, and journaling. This is destructive to all data currently on that volume.}
    {A grab-bag command-line utility for advanced filesystem tasks: querying free space, managing disk quotas, creating hard links or symbolic links, and querying low-level volume information not exposed elsewhere.}
    {Lists the mount points and drive letters currently assigned to volumes, and can create or remove a mount point -- useful for mounting a volume into an empty NTFS folder instead of (or in addition to) a drive letter.}
    {Lists Volume Shadow Copy snapshots (the mechanism behind File History and System Restore point data) currently stored for a volume -- useful for confirming whether restore points/previous versions actually exist before relying on them.}
}

# ---------------------------------------------------------------------
# Network setup - Teclast Wi-Fi walkthrough + command reference
# ---------------------------------------------------------------------
set ::windows_topic_desc(network)   "Network configuration and Wi-Fi connection"
set ::windows_topic_chapter(network) "Teclast User Guide - Windows Settings / Windows Commands - ipconfig, netsh"
set ::windows_help(network) {
    {Confirm connected - The SSID shows "Connected, secured" once joined}
    {Connect to Wi-Fi - Click the network icon in the taskbar (bottom right), click the arrow next to the Wi-Fi tile}
    {Enter security key - Type the Wi-Fi password, click Next (open networks skip this)}
    {ipconfig /all - Show all adapter IP configuration}
    {ipconfig /flushdns - Clear the local DNS resolver cache}
    {ipconfig /release & ipconfig /renew - Release and renew a DHCP lease}
    {netsh wlan show profile <name> key=clear - Show a saved Wi-Fi password}
    {netsh wlan show profiles - List saved Wi-Fi profiles}
    {netstat -ano - Show active connections and owning process IDs}
    {nslookup <host> - Query DNS for a hostname}
    {Pick a network - Scroll the list, select the SSID, click Connect}
    {ping <host> - Test network connectivity}
}
set ::windows_help_detail(network) {
    {Once connected, the tile's status text changes to reflect the connection and, for secured networks, that the encrypted handshake succeeded -- the visual confirmation that setup worked.}
    {Opens the Quick Settings flyout to the network section; the arrow specifically expands the tile from a simple Wi-Fi on/off toggle into the full list of visible nearby networks.}
    {WPA2/WPA3-secured networks prompt for the passphrase before joining; open (unsecured) networks skip straight to connecting, which is also why they offer no encryption for your traffic.}
    {Dumps full configuration for every network adapter: IPv4/IPv6 addresses, subnet mask, default gateway, DNS servers, DHCP lease times, and MAC address. The first command to run when diagnosing "why can't this machine reach the network."}
    {Clears cached DNS lookups so the next request for a hostname goes back to the DNS server instead of reusing a stale or incorrect cached answer -- commonly needed right after a DNS record change.}
    {Releases the adapter's current DHCP-assigned IP address, then immediately requests a new one from the DHCP server. Useful when an address seems stuck, wrong, or duplicated, without a full adapter restart.}
    {Shows a saved profile's full configuration including, with key=clear, the actual Wi-Fi password in plain text under "Key Content" -- handy for recovering a forgotten password for a network this PC has already joined.}
    {Lists every Wi-Fi network profile Windows has ever saved credentials for on this device, by name, regardless of which one is currently connected.}
    {Lists every active TCP/UDP connection along with the numeric PID of the process that owns it; cross-reference the PID against tasklist to see which application is holding a given connection or port open.}
    {Performs a manual DNS lookup for a hostname and shows which DNS server answered and what it returned -- useful for confirming whether a name resolution problem is on the DNS side rather than routing or the application itself.}
    {The expanded flyout lists every SSID currently in range with its signal strength; clicking one and then Connect begins the join process for that network specifically.}
    {Sends ICMP echo requests to a host and reports round-trip time and packet loss -- the standard first check for "is there a path to this host at all," separate from any higher-level application problem.}
}

# ---------------------------------------------------------------------
# Personalization & power - Teclast guide + general Settings reference
# ---------------------------------------------------------------------
set ::windows_topic_desc(personalize)   "Personalization, desktop icons, language, and power management"
set ::windows_topic_chapter(personalize) "Teclast User Guide - Windows Settings / Settings app"
set ::windows_help(personalize) {
    {powercfg /a - Show available sleep states on this device}
    {powercfg /batteryreport - Generate an HTML battery health report}
    {powercfg /list - List available power plans}
    {powercfg /setactive <GUID> - Switch the active power plan}
    {Settings > Personalization - Background, colors, lock screen, themes, Start, taskbar}
    {Settings > Personalization > Themes > Desktop icon settings - Show/hide This PC, Recycle Bin, etc.}
    {Settings > System > Power & battery - Screen/sleep timeouts, battery saver, battery usage by app}
    {Settings > Time & language > Language & region - Add a display language or input method}
}
set ::windows_help_detail(personalize) {
    {Reports which sleep/hibernate states (S1-S4, Modern Standby, etc.) the current hardware and firmware actually support, which explains why some power-saving options are grayed out on certain devices.}
    {Generates an HTML report analyzing battery capacity history versus its original design capacity, plus recent usage patterns -- the standard way to check whether a laptop battery has meaningfully degraded over time.}
    {Lists every power plan currently defined on the system (Balanced, Power saver, High performance, and any custom ones) along with each one's GUID, which the other powercfg commands reference.}
    {Switches which power plan is currently active, identified by the GUID from "powercfg /list" -- there's no friendlier "by name" form built into the base command, so you need that GUID first.}
    {The umbrella page for visual customization: desktop background/slideshow, accent colors and dark/light mode, lock screen content, saved themes, and layout options for Start and the taskbar.}
    {By default a fresh Windows desktop shows only the Recycle Bin. This page toggles classic icons like This PC, Network, User's Files, and Control Panel back onto the desktop for people who prefer navigating from there.}
    {Controls when the screen turns off and when the device sleeps on battery vs plugged in, toggles Battery Saver and its auto-enable threshold, and breaks down which apps have used the most battery recently.}
    {Adds an additional display language (changing menus/dialogs system-wide once fully installed) or an input method/keyboard layout for typing in another language, independent of the display language.}
}

# ---------------------------------------------------------------------
# Recovery & troubleshooting
# ---------------------------------------------------------------------
set ::windows_topic_desc(recovery)   "Reset, restore, and startup repair"
set ::windows_topic_chapter(recovery) "Windows Commands - Recovery / Settings > System > Recovery"
set ::windows_help(recovery) {
    {bootrec /fixboot - Repair the boot sector; applies to UEFI/GPT systems, which is most Windows 11 machines (run from Windows Recovery Environment)}
    {bootrec /fixmbr - Repair the master boot record (legacy BIOS/MBR systems only; a no-op on UEFI/GPT)}
    {bootrec /rebuildbcd - Rebuild the boot configuration data}
    {DISM /Online /Cleanup-Image /RestoreHealth - Repair the Windows component store, used before sfc if that fails}
    {rstrui - Launch System Restore from a command line}
    {Settings > System > Recovery > Advanced startup - Boot to Safe Mode, System Image Recovery, Startup Repair}
    {Settings > System > Recovery > Reset this PC - Reinstall Windows, keep or remove files}
    {sfc /scannow - Scan and repair protected system files}
    {shutdown /r /o - Restart directly into the Advanced startup options menu}
}
set ::windows_help_detail(recovery) {
    {Rewrites the boot sector so it correctly points at the Windows Boot Manager, needed when a UEFI/GPT system (which nearly all Windows 11 PCs are) won't boot due to boot-sector corruption. Must be run from the Windows Recovery Environment's command prompt, not from a normal desktop session.}
    {Rebuilds the classic master boot record used by legacy BIOS/MBR disks. On a modern UEFI/GPT install this command completes without doing anything meaningful, since there's no MBR to repair -- use /fixboot instead on those systems.}
    {Scans for Windows installations on the disk and rebuilds the Boot Configuration Data store that lists them, fixing "Windows failed to start" errors caused by a missing or corrupted BCD.}
    {Repairs the underlying Windows image (component store) that sfc itself relies on to do its repairs. Run this first if sfc /scannow reports it found corrupt files it couldn't fix, then rerun sfc afterward.}
    {Opens the System Restore wizard from a command line or Run box, letting you roll system files and settings back to an earlier restore point without affecting personal files -- only works if System Protection has been creating restore points on that drive.}
    {The launch point into the Windows Recovery Environment (WinRE): boot into Safe Mode for a minimal driver set, restore from a full system image backup, or run Startup Repair to automatically diagnose why the OS won't boot normally.}
    {Reinstalls Windows from scratch, with the choice to keep personal files (removing apps and settings) or remove everything for a completely clean slate -- the heavyweight option for when troubleshooting hasn't worked.}
    {Scans every protected system file against a known-good cached copy and repairs any that are corrupted or missing. The standard first step for OS-level weirdness that isn't obviously a specific app's fault; a reboot is often needed afterward.}
    {Restarts the machine straight into the Advanced startup options menu (the same one reachable via Settings > Recovery) instead of a normal boot -- useful when you need Safe Mode or another recovery tool but can't get far enough into Windows to request it from Settings.}
}

# ---------------------------------------------------------------------
# Remote access - RDP and OpenSSH
# ---------------------------------------------------------------------
set ::windows_topic_desc(remote)   "Remote Desktop (RDP) and OpenSSH on Windows"
set ::windows_topic_chapter(remote) "Windows Commands - Remote Desktop Services / OpenSSH"
set ::windows_help(remote) {
    {Add-WindowsCapability -Online -Name OpenSSH.Server - Install the OpenSSH server feature (PowerShell)}
    {logoff <session id> - Log off a specific RDP session}
    {mstsc - Launch the Remote Desktop Connection client}
    {mstsc /v:<host> - Connect directly to a given host}
    {query user - List sessions on a Remote Desktop host}
    {qwinsta - Query Terminal Services session information}
    {Settings > System > Remote Desktop - Enable RDP hosting (Windows 11/10 Pro and up only)}
    {ssh user@host - Connect out to a remote host from Windows' built-in OpenSSH client}
    {ssh-keygen -t ed25519 - Generate an SSH key pair}
    {Start-Service sshd - Start the OpenSSH server service (PowerShell)}
}
set ::windows_help_detail(remote) {
    {Installs the optional OpenSSH Server Windows capability via PowerShell, which most modern Windows builds ship but don't enable by default -- required before this machine can accept incoming SSH connections.}
    {Forcibly logs off a specific session by its ID (from query user/qwinsta) rather than every session -- useful for clearing a stuck disconnected session without disturbing other users' active ones.}
    {Opens the graphical Remote Desktop Connection client, where you can type a hostname/IP and credentials interactively, plus configure display, local resource redirection, and performance options before connecting.}
    {Skips the interactive client window and connects immediately to the given hostname or IP -- convenient for a shortcut or script when you always connect to the same known host.}
    {Lists every session (active and disconnected) on a Remote Desktop host, including the session ID needed for the logoff command below -- useful when you need to know who's connected, or reclaim a stuck disconnected session.}
    {A very similar session listing to "query user", inherited from older Terminal Services tooling; either command works for finding a session ID on a Remote Desktop host.}
    {Turns this machine into an RDP host that other devices can connect into. Only available on Pro, Enterprise, and Education editions -- Home edition can connect out to other RDP hosts but cannot accept incoming RDP connections itself.}
    {Windows 10/11 ship a built-in OpenSSH client usable straight from PowerShell or cmd, letting you connect out to any SSH server the same way you would from Linux or macOS, with no extra software needed.}
    {Generates a modern Ed25519 key pair (private + .pub) for key-based SSH authentication -- a smaller, faster, and currently recommended alternative to older RSA keys for new setups.}
    {Starts the sshd service after installation so the machine begins listening for SSH connections; combine with "Set-Service -Name sshd -StartupType Automatic" if you want it to start automatically on every boot.}
}

# ---------------------------------------------------------------------
# Services, processes & startup
# ---------------------------------------------------------------------
set ::windows_topic_desc(services)   "Services, processes, and startup management"
set ::windows_topic_chapter(services) "Windows Commands - services.msc / sc / tasklist"
set ::windows_help(services) {
    {Ctrl+Shift+Esc - Open Task Manager directly}
    {eventvwr.msc - Event Viewer, Windows' system/application log viewer}
    {msconfig - System Configuration: startup items, boot options, services}
    {sc config <name> start= auto|demand|disabled - Set a service's startup type}
    {sc query <name> - Show a service's current status}
    {sc start <name> - Start a service}
    {sc stop <name> - Stop a service}
    {services.msc - Open the Services GUI: start, stop, enable/disable at boot}
    {Task Manager > Startup apps - Enable/disable apps that launch at sign-in}
    {taskkill /IM <name>.exe /F - Force-end a process by image name}
    {taskkill /PID <id> /F - Force-end a process by PID}
    {tasklist - List running processes}
}
set ::windows_help_detail(services) {
    {The fastest way to open Task Manager from anywhere, bypassing the Start menu or right-click taskbar menu entirely -- works even when Explorer is unresponsive.}
    {Browses the Windows event logs (Application, System, Security, and more), each entry timestamped and categorized as Information/Warning/Error -- the first place to look for what actually happened around the time of a crash or failure.}
    {A legacy but still-present tool for toggling which services and startup items load, and for selecting boot options like Safe Mode without needing to interrupt the boot process itself. Startup app management has largely moved to Task Manager's Startup apps tab on modern Windows.}
    {Sets whether a service starts automatically at boot (auto), only when something requests it (demand), or never (disabled). Note the required space after each "start=" -- sc.exe's parser treats "start= auto" and "start=auto" differently and the latter silently fails.}
    {Prints the service's current state (running, stopped, paused), its type, and the exit code from its last stop -- the command-line equivalent of checking a service's status in services.msc.}
    {Starts a stopped service immediately. Note the mandatory space after "start=" in sc's config-style flags is a quirk of the sc.exe syntax elsewhere in this topic, not of this particular command.}
    {Stops a running service. Some services refuse to stop cleanly if other services depend on them; sc query will show dependents, and those usually need stopping first.}
    {The graphical Services console: lists every installed Windows service with its current state (running/stopped) and startup type, and lets you start, stop, restart, or change the startup type of any of them via right-click Properties.}
    {Lists every app configured to launch at sign-in along with an estimated "Startup impact" rating, and lets you disable ones you don't want auto-launching -- the modern replacement for msconfig's Startup tab.}
    {Immediately terminates every process matching that executable name; /F forces the kill even if the process would otherwise ignore a close request. Use with care -- unsaved data in that process is lost.}
    {Same forced termination as /IM, but targets one specific process by its numeric PID (from tasklist) instead of by name -- useful when several processes share the same image name and you need to kill just one of them.}
    {Lists every running process with its image name, PID, session, and memory usage in a plain table -- the command-line equivalent of Task Manager's Details tab, and easy to pipe into findstr for a quick filter.}
}

# ---------------------------------------------------------------------
# First boot & setup (OOBE) - Teclast Windows 11 User Guide walkthrough
# ---------------------------------------------------------------------
set ::windows_topic_desc(setup)   "First boot / Out-Of-Box Experience (OOBE) walkthrough"
set ::windows_topic_chapter(setup) "Teclast User Guide - System Boot Up & Initialization"
set ::windows_help(setup) {
    {Country/region - Confirm the correct country or region, click Yes}
    {Device name - Enter the account name at "Who's going to use this device?", click Next}
    {Finish - System completes initialization; keep the device powered until the Start menu appears}
    {First boot - Connect the power adapter first, then the system auto-boots into initialization}
    {Get Started app - Open it from the Start menu on first login for a guided tour of Windows 11}
    {Keyboard layout - Pick the layout, or Skip if no second layout is needed}
    {Language selection - Pick a language on the Hello screen, click Yes}
    {License agreement - Read the Microsoft Software License Terms, click Accept}
    {Password - Optional; leave blank and click Next to skip}
    {Power button - Press once to boot; hold 10+ seconds to force a shutdown (loses unsaved data)}
    {Privacy settings - Location, Find My Device, diagnostic data, inking & typing; scroll and click Yes}
}
set ::windows_help_detail(setup) {
    {Sets region-specific defaults (date/number formats, default apps store region, some update timing). Pick the region you actually live in even if the language differs, since this -- not the language -- drives regional content and offers.}
    {This name becomes the local account/profile name shown at sign-in and in File Explorer's user folder path, so pick something you're fine seeing in file paths -- renaming later is possible via Settings but doesn't rename the underlying folder.}
    {The device applies your selections and finishes preparing the desktop; this step can take several minutes. Cutting power here (battery dying, forced shutdown) mid-initialization is one of the few ways to actually damage a fresh Windows install, so keep it plugged in.}
    {The Teclast guide specifically calls out plugging in the power adapter before the very first power-on, since the first boot runs the full out-of-box setup and can take longer than a normal boot; running on battery alone risks it shutting down mid-setup.}
    {A short interactive tour highlighting Start menu, Widgets, virtual desktops, and Snap layouts. Purely optional and safe to close; it can be reopened later by searching "Get Started" or "Tips" from the Start menu.}
    {Choosing the correct physical keyboard layout here avoids mismatched punctuation and symbol keys later; Skip is fine for a standard single-layout keyboard and a second layout can always be added afterward in Settings.}
    {Sets the display and input language for the rest of setup and the eventual desktop. This can be changed later from Settings > Time & language, but choosing correctly here saves a re-run of language packs afterward.}
    {Standard Microsoft EULA covering the OS license terms. You cannot continue setup without accepting it; there is no way to install Windows without agreeing to these terms.}
    {Leaving this blank skips setting a sign-in password for the account being created. You can add one anytime afterward from Settings > Accounts > Sign-in options, and it's strongly recommended if the device is a laptop that leaves the house.}
    {A single press starts a normal boot. Holding the button for 10 seconds or more forces an immediate power-off, which can lose unsaved work or (rarely) corrupt an in-progress disk write -- only use it if the device is fully frozen.}
    {A block of toggles for location services, Find My Device, sending diagnostic data to Microsoft, and inking & typing personalization. Each can be revisited individually later under Settings > Privacy & security if you want to change a choice after setup.}
}

# ---------------------------------------------------------------------
# Input - keyboard shortcuts, touchpad, function keys
# ---------------------------------------------------------------------
set ::windows_topic_desc(shortcuts)   "Keyboard shortcuts, touchpad gestures, and function-key toggle"
set ::windows_topic_chapter(shortcuts) "Microsoft Support - Keyboard shortcuts in Windows / Teclast User Guide"
set ::windows_help(shortcuts) {
    {Alt+Tab - Switch between open windows}
    {Ctrl+Shift+Esc - Open Task Manager}
    {Fn key - On laptops, toggle between media/brightness functions and F1-F12; the Teclast guide notes Fn + Esc locks the function-key mode}
    {Touchpad gestures - Two-finger scroll, two-finger tap for right-click, three-finger swipe up for Task view (Settings > Bluetooth & devices > Touchpad to customize)}
    {Windows key + Ctrl + D - Add a new virtual desktop}
    {Windows key + Ctrl + F4 - Close the current virtual desktop}
    {Windows key + D - Show/hide the desktop}
    {Windows key + E - Open File Explorer}
    {Windows key + I - Open Settings}
    {Windows key + L - Lock the PC}
    {Windows key + Shift + S - Open Snipping Tool region capture}
    {Windows key + Tab - Open Task view / virtual desktops}
}
set ::windows_help_detail(shortcuts) {
    {Cycles through currently open windows; holding Alt and tapping Tab repeatedly (or holding it to see the switcher) moves through them in most-recently-used order.}
    {Opens Task Manager directly from anywhere, including when Explorer itself is unresponsive -- often the first thing to try when the system feels frozen or a specific app needs force-closing.}
    {Many laptop keyboards default the F1-F12 row to media/brightness/volume controls rather than traditional function-key behavior; holding Fn temporarily swaps to the other behavior, and on this device's keyboard, Fn + Esc toggles which behavior is the default so you don't need to hold Fn every time.}
    {The touchpad's most common gestures: two fingers moving together scroll, tapping with two fingers at once opens the right-click context menu, and swiping up with three fingers opens Task view -- all remappable from the Touchpad settings page if the defaults don't suit you.}
    {Creates a brand-new empty virtual desktop and switches focus to it immediately, without needing to open Task view first.}
    {Closes whichever virtual desktop currently has focus; any windows open on it are moved to the previous desktop rather than closed themselves.}
    {Minimizes every open window to reveal the desktop; pressing it again restores everything back to where it was. Useful for a quick glance at desktop icons or widgets without closing anything.}
    {Opens File Explorer directly to the Quick access view (or This PC, depending on settings), skipping the Start menu or taskbar icon entirely.}
    {Jumps straight to the Settings app's home page, from any context including full-screen apps or games, without needing to find it in the Start menu.}
    {Immediately locks the session, requiring the sign-in credentials again -- the fastest way to secure the PC when stepping away, faster than navigating the Start menu's lock option.}
    {Opens the Snipping Tool overlay for capturing a specific rectangular region of the screen to the clipboard (and, depending on settings, saving it) -- the fast path to a screenshot without opening the full Snipping Tool app first.}
    {Opens Task view, showing all open windows as thumbnails plus a strip for creating and switching between virtual desktops -- a visual alternative to Alt+Tab when many windows or desktops are in use.}
}

# ---------------------------------------------------------------------
# Appendix - OEM/manufacturer support (Teclast guide, After-sales)
# ---------------------------------------------------------------------
set ::windows_topic_desc(support)   "OEM firmware downloads and after-sales support steps"
set ::windows_topic_chapter(support) "Teclast User Guide - After-Sales Service"
set ::windows_help(support) {
    {Before contacting support - Note the exact model number, Windows build (winver), and a clear description of the symptom}
    {Device model & specs - Settings > System > About, or the manufacturer sticker on the underside of the device}
    {Firmware/driver downloads - Check the manufacturer's official support site for the exact model before reinstalling drivers}
    {Warranty/support contact - Keep the purchase order/invoice; manufacturer support pages list region-specific contact channels}
}
set ::windows_help_detail(support) {
    {Having the exact model number, the Windows build from winver, and a precise, reproducible description of the symptom ready before contacting support meaningfully speeds up diagnosis -- vague descriptions like "it's slow" are far harder to act on than "it freezes for ~10 seconds after waking from sleep."}
    {The About page and the physical sticker are the two most reliable sources for the exact model number and hardware specs -- match the sticker's model number precisely, since manufacturers often sell several near-identical variants of the same product line.}
    {Manufacturer support sites index drivers and firmware by exact model number (and sometimes sub-revision), not by "Windows version" alone -- installing a driver meant for a similar but different model can cause more problems than it fixes.}
    {The purchase order or invoice typically has the serial number and purchase date needed to verify warranty status; manufacturer support pages generally list separate contact channels (chat, email, phone) that vary by region.}
}

# ---------------------------------------------------------------------
# Common troubleshooting / support resources
# ---------------------------------------------------------------------
set ::windows_topic_desc(troubleshoot)   "Common troubleshooting and support resources"
set ::windows_topic_chapter(troubleshoot) "Windows Commands / Microsoft Support"
set ::windows_help(troubleshoot) {
    {DISM /Online /Cleanup-Image /CheckHealth - Quick check of the component store for corruption}
    {eventvwr.msc - Check Application/System logs for error events around the time of a problem}
    {help - List built-in cmd.exe commands and brief usage}
    {msinfo32 - System Information summary, useful to attach when asking for help}
    {Reliability Monitor (perfmon /rel) - Timeline of crashes, hangs, and installs}
    {Settings > System > Troubleshoot > Other troubleshooters - Built-in automated fixers per subsystem}
    {sfc /scannow - Verify and repair protected system files}
}
set ::windows_help_detail(troubleshoot) {
    {A fast check that only reports whether the component store appears corrupted, without attempting any repair -- use /ScanHealth for a deeper (slower) scan, or /RestoreHealth to actually fix what's found.}
    {The full Event Viewer console for browsing Application, System, Security, and other logs directly, sorting/filtering by Error or Warning level and by the approximate time a problem occurred -- more thorough than Reliability Monitor's summary view.}
    {Lists every built-in cmd.exe command with a one-line description; "help <command>" or "<command> /?" then gives that specific command's full usage and switches.}
    {Generates a detailed hardware/software/driver inventory in one window, exportable to a file -- commonly requested by support technicians since it captures far more than winver or Settings alone.}
    {Opens a visual timeline chart of the system's stability, plotting crashes, hangs, and software installs/updates by day -- often makes it obvious that a problem started right after a specific update or install.}
    {A collection of automated diagnostic-and-fix wizards for specific subsystems (audio, printing, network, Bluetooth, and more) -- worth trying before manual troubleshooting, since they cover a lot of common misconfigurations automatically.}
    {Scans every protected system file against a known-good copy and repairs mismatches; the general-purpose first step for OS-level oddities not obviously tied to one specific application.}
}

# ---------------------------------------------------------------------
# Windows Update & activation
# ---------------------------------------------------------------------
set ::windows_topic_desc(update)   "Windows Update and activation status"
set ::windows_topic_chapter(update) "Microsoft Learn - Windows Update / Teclast User Guide - System Activation"
set ::windows_help(update) {
    {Checking activation - Start menu > Settings > System > Activation; "Windows is activated with a digital license" means it's done, no product key needed on most preinstalled systems}
    {Settings > System > Activation - Shows activation state; digitally-licensed devices activate automatically once online}
    {Settings > Windows Update - Check for, download, and install updates; view update history}
    {slmgr /ato - Force an online activation attempt}
    {slmgr /xpr - Query activation expiration (mainly for volume/KMS licenses)}
    {Start-Process ms-settings:windowsupdate - Jump straight to the Windows Update page from a command line or Run box}
    {UsoClient StartScan - Legacy/undocumented manual update-scan trigger; not officially supported on current builds, prefer the Settings page above}
}
set ::windows_help_detail(update) {
    {The definitive place to confirm activation state. On most preinstalled/OEM systems the digital license is tied to the motherboard, so reinstalling the same edition of Windows on the same hardware reactivates automatically without ever entering a product key.}
    {Shows whether the device is activated and with what license type (digital license vs product key). Devices bought with Windows preinstalled almost always carry a digital license tied to the hardware and reactivate automatically after a reinstall once online.}
    {The primary place to check for, download, and install cumulative updates, feature updates, and driver updates; also shows update history and lets you pause updates for a limited number of days.}
    {Manually re-triggers activation against Microsoft's servers -- useful after a hardware change or reinstall if Windows didn't activate automatically on its own. Requires an active internet connection to succeed.}
    {Reports the license type and, for volume/KMS activations only, when the current activation grace period expires. On a normal retail or digital-license device this just confirms permanent activation with no expiration to track.}
    {A ms-settings: URI that any Run box, shortcut, or script can call to open the Windows Update page directly, skipping the Settings home page and System submenu.}
    {UsoClient is an internal Update Session Orchestrator client that was never meant for interactive use, and Microsoft has since removed or restricted it on newer builds. Use the Settings page or "Check for updates" instead; don't build scripts around it.}
}

# ---------------------------------------------------------------------
# Users, groups & permissions
# ---------------------------------------------------------------------
set ::windows_topic_desc(users)   "User account, group, and permission management"
set ::windows_topic_chapter(users) "Windows Commands - net user / net localgroup"
set ::windows_help(users) {
    {icacls <path> - View or change file/folder ACLs}
    {net localgroup administrators <name> /add - Add a user to the local Administrators group}
    {net localgroup administrators <name> /delete - Remove a user from Administrators}
    {net user - List local user accounts}
    {net user <name> * - Interactively reset a local user's password}
    {net user <name> /delete - Delete a local user}
    {net user <name> <password> /add - Add a local user}
    {runas /user:<name> <cmd> - Run a command as another user}
    {Settings > Accounts > Other users - GUI to add, remove, and manage account types}
    {whoami /groups - Show the current user's group memberships}
}
set ::windows_help_detail(users) {
    {Displays (with no extra flags) or modifies (with /grant, /deny, /remove, etc.) the NTFS access control list on a file or folder -- the command-line tool for permissions troubleshooting when the Security tab in Properties isn't enough, e.g. for scripting bulk permission changes.}
    {Grants an account full administrative rights on this machine. Administrators can install software, change system settings, and access other users' files -- grant sparingly, and prefer a standard account for daily use even on a personal PC.}
    {Demotes an account back to a standard (non-admin) user. The account itself isn't deleted, just its elevated group membership.}
    {Lists every local user account defined on this machine (not domain/Microsoft accounts synced from elsewhere), including built-in ones like Administrator and Guest that are disabled by default.}
    {Prompts for the new password interactively (typed input hidden) rather than passing it as a plaintext command-line argument -- the safer way to reset a password when you don't want it visible in shell history or logs.}
    {Removes the account and its local profile entry. This does not always remove the user's files under C:\Users\<name> automatically -- check File Explorer afterward if you need the disk space back.}
    {Creates a new local account with the given password immediately, without any interactive prompts -- useful for scripting account creation, but the password appears in cleartext in your shell history unless you use the interactive "*" form instead.}
    {Launches a program under a different local or domain account's credentials, prompting for that account's password -- useful for testing something as a standard user while logged in as an administrator, or vice versa.}
    {The GUI equivalent of the net user commands above: add a new person to the device, remove one, or change an existing account between Standard and Administrator, all without opening a command prompt.}
    {Shows every security group the currently logged-in account belongs to, along with each group's SID and attributes -- useful for confirming whether a permissions problem is really a group-membership problem.}
}

# ---------------------------------------------------------------------
# Package management - winget (Windows Package Manager)
# ---------------------------------------------------------------------
set ::windows_topic_desc(winget)   "Package management with winget (Windows Package Manager)"
set ::windows_topic_chapter(winget) "Microsoft Learn - Windows Package Manager"
set ::windows_help(winget) {
    {winget configure - Apply a YAML configuration file (packages + settings) in one command}
    {winget export / winget import - Save and restore a full package list across machines}
    {winget install --id <id> --version <ver> - Install a specific version}
    {winget install <id> - Install a package (--id for an exact match, --source msstore to force the Store)}
    {winget list - List installed applications (winget-managed and otherwise)}
    {winget list --upgrade-available - List only packages with a pending update}
    {winget search <name> - Search available packages by name}
    {winget show <id> - Show details about a package}
    {winget source list - List configured package sources (winget, msstore, etc.)}
    {winget uninstall <id> - Remove a package}
    {winget upgrade - List installed packages with an available update}
    {winget upgrade --all - Upgrade every upgradable package}
}
set ::windows_help_detail(winget) {
    {Applies a Desired State Configuration-style YAML file that can declare packages to install and Windows settings to apply, doing in one command what would otherwise be a checklist of manual installs and setting changes.}
    {"winget export" writes the current set of installed winget-managed packages (and versions) to a JSON file; "winget import" reads that file back on another machine and installs the same set -- a simple way to replicate a package list across devices.}
    {Installs a specific historical version instead of the latest, when the source still hosts that version's manifest -- useful for pinning a known-good build of a tool while you wait out a regression in the newest release.}
    {Downloads and silently installs the named package. Bare names can match multiple packages across sources, so pin the exact one with --id, and add --source msstore if you specifically want the Microsoft Store's copy rather than a third-party winget source.}
    {Lists every application winget can see installed on the system, including ones not originally installed through winget, and flags which ones winget can manage upgrades/removal for.}
    {A filtered view of "winget list" showing only packages winget has detected a newer version for -- a quick way to see what's outdated without also reading through everything that's already current.}
    {Searches package names, IDs, and monikers across all configured sources and prints matches with their exact package ID -- the ID from this list is what you feed into install/show/uninstall to avoid ambiguity.}
    {Prints a package's full metadata: publisher, version, license, install size where known, and available installer types. Useful to confirm you have the right package before installing it system-wide.}
    {Shows which package repositories winget is configured to query (the default winget community source, the Microsoft Store source, and any custom/enterprise sources added with "winget source add").}
    {Uninstalls a package by its ID. As with install, an ambiguous bare name may match more than one package, so use the exact ID from "winget list" or "winget search" to be sure you remove the right one.}
    {Lists every winget-managed package that has a newer version available, without installing anything. Run this before "upgrade --all" if you want to review what's about to change first.}
    {Upgrades every package winget can update in one pass. Some packages (especially Store apps or ones with custom installers) may still require a manual step; rerun "winget upgrade" afterward to confirm nothing was skipped.}
}

