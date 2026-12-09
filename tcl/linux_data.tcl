# Copyright (C) 2026 seantmelon1971@gmail.com
# SPDX-License-Identifier: GPL-3.0-or-later
#
# This program is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the Free
# Software Foundation, either version 3 of the License, or (at your option)
# any later version. It is distributed WITHOUT ANY WARRANTY; without even
# the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
# PURPOSE. See <https://www.gnu.org/licenses/gpl-3.0.html>.

# ============================================================
#  linux_data.tcl - topic/command DATA for linuxhelp.tcl
#
#  Sourced from:
#    ss64.com/bash/                              - https://ss64.com/bash/
#    The Linux Command Line (linuxcommand.org)   - https://linuxcommand.org/
#    Linux man-pages, Section 1 (user commands)  - https://man7.org/linux/man-pages/dir_section_1.html
#
#  This is data ONLY -- no bot logic lives here. See linuxhelp.tcl for
#  the !linuxhelp command itself (list/lookup/rate-limit/output-mode).
#
#  Format, same convention as deb_data.tcl / bsd_data.tcl:
#    set ::linux_topic_desc(topic)    "one-line summary"
#    set ::linux_topic_chapter(topic) "Category label"
#    set ::linux_help(topic) {
#        {command/keyword - description}
#        {command/keyword - description}
#    }
#
#  bold_entry() in linuxhelp.tcl bolds everything before the FIRST
#  " - " in an entry, so keep exactly one " - " separator per entry
#  and don't embed a second, unrelated " - " inside the command text.
#
#  Hardening pass (initial audit):
#   - the perms topic's "su - user - ..." entry embedded a second,
#     unrelated " - " inside its own command text (same bug class
#     deb_data.tcl's "su - <name> - ..." entry was fixed for), which
#     would have made bold_entry() bold only "su" and leave "- user"
#     dangling in plain text. Reworded to "su -l user" (the -l long
#     option is equivalent and has no embedded " - "), noting the
#     "su - user" spelling parenthetically in the description instead.
#   - every topic/entry was cross-checked for: brace balance (each
#     entry is independently self-balanced, including the {} in the
#     find -exec and grep -E entries), exactly one array index per
#     topic across linux_help/linux_topic_desc/linux_topic_chapter (no
#     orphans or dupes), and no other entry with more than one " - "
#     where the first occurrence isn't the intended command/description
#     boundary. Note ::linux_topics itself is NOT set in this file --
#     it's a flat list, not a per-topic array, and linuxhelp.tcl builds
#     it authoritatively (alphabetically, from [array names
#     ::linux_help]) right after this file finishes sourcing; a
#     `set ::linux_topics {...}` here would just be dead weight,
#     immediately overwritten.
#
#  This is the general/distro-agnostic sibling of debhelp.tcl
#  (Debian-only) and bsdhelp.tcl (BSD-only): core POSIX/GNU userland
#  and shell material that's the same everywhere, not any one
#  distro's packaging or init system. Where a topic genuinely forks
#  by distro (package management, service management) both sides are
#  listed side by side in the same topic rather than split out.
# ============================================================

array set ::linux_help {}
array set ::linux_topic_desc {}
array set ::linux_topic_chapter {}
array set ::linux_help_detail {}

# -----------------------------------------------------------------------
# Archiving & compression
# -----------------------------------------------------------------------
set ::linux_topic_desc(archive)    "Archiving & compression"
set ::linux_topic_chapter(archive) "Files"
set ::linux_help(archive) {
    {7z a out.7z dir/ - Create a 7z archive (p7zip package)}
    {bzip2 file - Compress a file to file.bz2, generally tighter than gzip but slower}
    {gzip file - Compress a file to file.gz (gunzip / gzip -d to decompress)}
    {tar -cvf out.tar dir/ - Create a tar archive from a directory}
    {tar -czvf out.tar.gz dir/ - Create a gzip-compressed tar archive}
    {tar -tvf archive.tar - List an archive's contents without extracting}
    {tar -xvf archive.tar - Extract a tar archive}
    {tar -xzvf archive.tar.gz - Extract a gzip-compressed tar archive}
    {unzip archive.zip - Extract a zip archive}
    {xz file - Compress a file to file.xz, generally the tightest of the three}
    {zip -r out.zip dir/ - Create a zip archive from a directory}
}

# -----------------------------------------------------------------------
# Shell basics, builtins & scripting
# -----------------------------------------------------------------------
set ::linux_topic_desc(bash)    "Shell basics, builtins & scripting"
set ::linux_topic_chapter(bash) "Shell"
set ::linux_help(bash) {
    {alias name=cmd - Create a shorthand for a command; alias alone lists all aliases}
    {bash script.sh / ./script.sh - Run a shell script (the latter needs the shebang and +x)}
    {cd <dir> - Change the current directory (cd - goes to the previous dir, cd alone goes home)}
    {chmod +x script.sh - Make a script executable so it can be run directly}
    {echo <text> - Print text to stdout (-n omits the trailing newline, -e enables backslash escapes)}
    {exec cmd - Replace the current shell process with cmd instead of forking}
    {export VAR=value - Set an environment variable and mark it for child processes}
    {function name { ... } - Define a shell function}
    {pwd - Print the current working directory}
    {read var - Read a line of input from stdin into var}
    {set -e - Exit the script immediately if any command returns non-zero}
    {set -x - Print each command to stderr before running it (debug tracing)}
    {shift - Shift positional parameters left by one ($2 becomes $1, etc.)}
    {source file / . file - Read and run commands from file in the current shell}
    {test / [ ] - Evaluate a conditional expression, used in if/while}
    {trap cmd SIGNAL - Run cmd when the shell receives SIGNAL (e.g. trap cleanup EXIT)}
}

# -----------------------------------------------------------------------
# Disk usage & filesystems
# -----------------------------------------------------------------------
set ::linux_topic_desc(disk)    "Disk usage & filesystems"
set ::linux_topic_chapter(disk) "System"
set ::linux_help(disk) {
    {/etc/fstab - The file listing filesystems to mount automatically at boot}
    {blkid - Show filesystem type and UUID for each block device}
    {df -h - Show disk space usage per mounted filesystem, human-readable}
    {du -sh * - Show the size of each item in the current directory}
    {du -sh dir - Show a directory's total size, human-readable}
    {fdisk -l - List disk partition tables (or edit one interactively with a device arg)}
    {fsck /dev/sdX1 - Check and repair a filesystem (unmount it first)}
    {lsblk - List block devices (disks and their partitions) as a tree}
    {mkfs.ext4 /dev/sdX1 - Create an ext4 filesystem on a partition}
    {mount /dev/sdX /mnt - Mount a filesystem at a mount point}
    {swapon --show - List active swap devices/files}
    {umount /mnt - Unmount a mounted filesystem}
}

# -----------------------------------------------------------------------
# vi/vim & nano basics
# -----------------------------------------------------------------------
set ::linux_topic_desc(editors)    "vi/vim & nano basics"
set ::linux_topic_chapter(editors) "Editors"
set ::linux_help(editors) {
    {/pattern - Vim: search forward for pattern (n for next match, N for previous)}
    {:%s/old/new/g - Vim: substitute old with new on every line}
    {:q - Vim: quit (:q! to discard changes, :wq or ZZ to save and quit)}
    {:w - Vim: save the file}
    {Ctrl+K / Ctrl+U - Nano: cut the current line / paste it back}
    {Ctrl+O - Nano: write (save) the file}
    {Ctrl+X - Nano: exit}
    {dd - Vim: delete (cut) the current line}
    {Esc - Vim: return to normal (command) mode}
    {i - Vim: enter insert mode at the cursor}
    {nano file - Open a file in Nano, a simpler modeless editor}
    {p - Vim: paste after the cursor}
    {u - Vim: undo the last change}
    {vim file - Open a file in Vim}
    {yy - Vim: yank (copy) the current line}
}

# -----------------------------------------------------------------------
# File & directory management
# -----------------------------------------------------------------------
set ::linux_topic_desc(files)    "File & directory management"
set ::linux_topic_chapter(files) "Files"
set ::linux_help(files) {
    {basename /path/to/file - Print just the filename portion of a path}
    {cat file - Print a file's entire contents to stdout}
    {cp src dst - Copy a file (cp -r for directories, cp -p to preserve attributes)}
    {dirname /path/to/file - Print just the directory portion of a path}
    {file file - Detect and report a file's type}
    {ls -la - List directory contents, including hidden files, in long format}
    {mkdir -p dir/subdir - Create a directory, including any missing parent directories}
    {mktemp - Create and print the name of a unique temporary file}
    {mv src dst - Move or rename a file or directory}
    {realpath file - Resolve and print a file's absolute, symlink-free path}
    {rm file - Delete a file (rm -r for directories, rm -f to force, no prompt)}
    {rmdir dir - Remove an empty directory}
    {rsync -av src/ dst/ - Sync files/directories efficiently, copying only what changed}
    {stat file - Show detailed file metadata: size, permissions, timestamps, inode}
    {touch file - Create an empty file, or update an existing file's timestamp}
}

# -----------------------------------------------------------------------
# Shell history & keyboard shortcuts
# -----------------------------------------------------------------------
set ::linux_topic_desc(history)    "Shell history & keyboard shortcuts"
set ::linux_topic_chapter(history) "Shell"
set ::linux_help(history) {
    {!! - Re-run the previous command}
    {!n - Re-run history entry number n}
    {!string - Re-run the most recent command starting with string}
    {Ctrl+A / Ctrl+E - Jump to the start / end of the current line}
    {Ctrl+C - Send SIGINT to interrupt the running command}
    {Ctrl+L - Clear the terminal screen}
    {Ctrl+R - Reverse-search command history interactively}
    {Ctrl+U / Ctrl+K - Delete from the cursor to the start / end of the line}
    {Ctrl+W - Delete the word before the cursor}
    {Ctrl+Z - Suspend the running command (send SIGTSTP), resume later with fg/bg}
    {history - List recent commands from shell history}
    {Tab - Autocomplete a command, filename, or path}
}

# -----------------------------------------------------------------------
# Job control & backgrounding
# -----------------------------------------------------------------------
set ::linux_topic_desc(jobs)    "Job control & backgrounding"
set ::linux_topic_chapter(jobs) "Processes"
set ::linux_help(jobs) {
    {bg %1 - Resume a suspended job in the background}
    {cmd & - Start cmd directly in the background}
    {disown %1 - Remove a job from the shell's job table so it survives the shell exiting}
    {fg %1 - Bring a background/suspended job to the foreground}
    {jobs - List jobs running in the current shell session}
    {screen - Start a detachable terminal session (Ctrl+A D to detach, screen -r to reattach)}
    {tmux - Start a detachable, multi-pane terminal multiplexer session}
    {tmux attach -t name - Reattach to a named tmux session}
    {tmux new -s name - Start a named tmux session}
    {wait - Wait for background jobs to finish before continuing a script}
}

# -----------------------------------------------------------------------
# Links, paths & globbing
# -----------------------------------------------------------------------
set ::linux_topic_desc(links)    "Links, paths & globbing"
set ::linux_topic_chapter(links) "Files"
set ::linux_help(links) {
    {**/*.txt - Globstar (shopt -s globstar): matches recursively through subdirectories}
    {*.txt - Glob: matches any filename ending in .txt in the current dir}
    {. / .. - The current directory / the parent directory}
    {/ - The filesystem root; also used as the path separator}
    {file? - Glob: ? matches exactly one character}
    {file[0-9] - Glob: matches one character from the given range or set}
    {ln -s target linkname - Create a symbolic link (a pointer, can cross filesystems)}
    {ln target linkname - Create a hard link (same inode, same filesystem only)}
    {readlink -f link - Resolve a symlink to its final target path}
    {~ - Shorthand for the current user's home directory}
}

# -----------------------------------------------------------------------
# Logs & journald
# -----------------------------------------------------------------------
set ::linux_topic_desc(logs)    "Logs & journald"
set ::linux_topic_chapter(logs) "System"
set ::linux_help(logs) {
    {/var/log/auth.log - Authentication and sudo log on Debian/Ubuntu}
    {/var/log/syslog - Traditional system log location on Debian/Ubuntu}
    {dmesg - Show the kernel ring buffer (boot and hardware messages)}
    {dmesg -w - Follow the kernel ring buffer live}
    {journalctl - Show the full systemd journal, oldest first}
    {journalctl --since "1 hour ago" - Filter journal entries by relative or absolute time}
    {journalctl -b - Show journal entries only from the current boot}
    {journalctl -f - Follow the journal live, like tail -f}
    {journalctl -u name - Show journal entries for one systemd unit}
    {journalctl -xe - Jump to the end of the journal with extra explanatory detail}
    {logger "message" - Write a message into the system log from the command line or a script}
}

# -----------------------------------------------------------------------
# Networking
# -----------------------------------------------------------------------
set ::linux_topic_desc(net)    "Networking"
set ::linux_topic_chapter(net) "Network"
set ::linux_help(net) {
    {curl url - Transfer data from or to a URL; -O saves it, -I fetches headers only}
    {dig domain - Query DNS records for a domain}
    {host domain - Minimal DNS lookup, quick forward/reverse resolution}
    {hostname - Print (or, as root, set) the system's hostname}
    {ip a - Show all network interfaces and their addresses (modern replacement for ifconfig)}
    {ip route - Show the kernel routing table}
    {iptables -L - List current netfilter/iptables firewall rules}
    {nc -lvp port - Netcat: listen on a port (useful for quick testing/transfers)}
    {netstat -tulpn - Older equivalent of ss, if installed}
    {nslookup domain - Simpler DNS lookup tool}
    {ping host - Send ICMP echo requests to test reachability}
    {ss -tulpn - Show listening TCP/UDP sockets and the process using each}
    {traceroute host - Show the network path (hop by hop) to a host}
    {ufw status - Show status of the Uncomplicated Firewall (Debian/Ubuntu front-end for iptables)}
    {wget url - Download a file from a URL to disk}
}

# -----------------------------------------------------------------------
# Permissions & ownership
# -----------------------------------------------------------------------
set ::linux_topic_desc(perms)    "Permissions & ownership"
set ::linux_topic_chapter(perms) "Files"
set ::linux_help(perms) {
    {chattr +i file - Make a file immutable at the filesystem level (root only, ext-family filesystems)}
    {chgrp group file - Change a file's owning group only}
    {chmod -R - Apply a permission change recursively to a directory tree}
    {chmod 755 file - Set permissions using octal notation (owner rwx, group/other rx)}
    {chmod u+x file - Add execute permission for the owner (u/g/o/a with +/-/=)}
    {chown user:group file - Change a file's owning user and group}
    {getfacl file - Show a file's access control list}
    {ls -l - Show permissions, owner, group, size and mtime for each entry}
    {setfacl -m u:user:rwx file - Grant a specific user extra ACL permissions beyond owner/group/other}
    {su -l user - Switch to another user's login shell, loading their environment (-l is equivalent to "su - user")}
    {sudo cmd - Run a single command as another user (root by default), per /etc/sudoers}
    {umask - Show or set the default permission mask for newly created files}
}

# -----------------------------------------------------------------------
# Package management (Debian/RHEL/Arch)
# -----------------------------------------------------------------------
set ::linux_topic_desc(pkg)    "Package management (Debian/RHEL/Arch)"
set ::linux_topic_chapter(pkg) "System"
set ::linux_help(pkg) {
    {apt install pkg - Debian/Ubuntu: install a package}
    {apt purge pkg - Debian/Ubuntu: remove a package AND its config files}
    {apt remove pkg - Debian/Ubuntu: remove a package, keeping its config files}
    {apt update - Debian/Ubuntu: refresh the local package index}
    {apt upgrade - Debian/Ubuntu: upgrade all installed packages to their latest version}
    {dnf install pkg - Fedora/RHEL/CentOS: install a package (yum on older releases)}
    {dnf update - Fedora/RHEL/CentOS: update all installed packages}
    {dpkg -l - Debian/Ubuntu: list all packages currently installed via dpkg}
    {flatpak install pkg - Install a distro-agnostic Flatpak package}
    {pacman -R pkg - Arch: remove a package}
    {pacman -S pkg - Arch: install a package}
    {pacman -Syu - Arch: sync repos and upgrade the whole system}
    {rpm -qa - Fedora/RHEL/CentOS: list all packages installed via rpm}
    {snap install pkg - Install a distro-agnostic Snap package}
    {zypper install pkg - openSUSE: install a package}
}

# -----------------------------------------------------------------------
# Process management
# -----------------------------------------------------------------------
set ::linux_topic_desc(proc)    "Process management"
set ::linux_topic_chapter(proc) "Processes"
set ::linux_help(proc) {
    {htop - Friendlier top alternative with color and mouse support, if installed}
    {kill -9 PID - Send SIGKILL, forcing immediate termination}
    {kill PID - Send SIGTERM to a process, asking it to exit gracefully}
    {killall name - Kill all processes matching a name}
    {lsof - List open files and the processes holding them (lsof -i for network sockets)}
    {nice -n 10 cmd - Start cmd with a lower scheduling priority (higher niceness = lower priority)}
    {nohup cmd & - Run cmd immune to hangup, so it survives the terminal closing}
    {pgrep pattern - List PIDs of processes matching a name/pattern}
    {pkill pattern - Kill processes matching a name/pattern without looking up the PID}
    {ps -ef - List all running processes in full-format, showing parent PID}
    {ps aux - List all running processes with user, PID, CPU and memory usage}
    {pstree - Show running processes as a tree of parent/child relationships}
    {renice 10 -p PID - Change the priority of an already-running process}
    {top - Interactive real-time view of running processes (q to quit)}
}

# -----------------------------------------------------------------------
# Redirection, pipes & operators
# -----------------------------------------------------------------------
set ::linux_topic_desc(redirect)    "Redirection, pipes & operators"
set ::linux_topic_chapter(redirect) "Shell"
set ::linux_help(redirect) {
    {<<< "text" - Here-string: feed a literal string to a command's stdin}
    {cmd & - Run cmd in the background and return to the prompt immediately}
    {cmd &> file - Bash shorthand for redirecting both stdout and stderr to file}
    {cmd 2> file - Redirect stderr to file}
    {cmd < file - Feed file to cmd's stdin}
    {cmd <<EOF ... EOF - Here-doc: feed a multi-line block of text to a command's stdin}
    {cmd > file - Redirect stdout to file, overwriting it}
    {cmd > file 2>&1 - Redirect both stdout and stderr to the same file}
    {cmd >> file - Redirect stdout to file, appending to it}
    {cmd1 && cmd2 - Run cmd2 only if cmd1 succeeded (exit status 0)}
    {cmd1 ; cmd2 - Run cmd1, then cmd2, regardless of cmd1's result}
    {cmd1 | cmd2 - Pipe: feed cmd1's stdout into cmd2's stdin}
    {cmd1 || cmd2 - Run cmd2 only if cmd1 failed (non-zero exit status)}
    {tee file - Copy stdin to both file and stdout (use with a pipe to capture and view at once)}
}

# -----------------------------------------------------------------------
# Scheduling: cron & at
# -----------------------------------------------------------------------
set ::linux_topic_desc(sched)    "Scheduling: cron & at"
set ::linux_topic_chapter(sched) "Processes"
set ::linux_help(sched) {
    {* * * * * cmd - Run cmd every minute (each * matches "every")}
    {/etc/cron.d/ - Directory for system-wide cron jobs, one file per job set}
    {0 0 * * 0 cmd - Run cmd weekly, midnight on Sunday}
    {0 3 * * * cmd - Run cmd daily at 03:00}
    {at 15:00 - Schedule a one-off command to run at a specific time (reads commands from stdin)}
    {atq - List pending one-off at jobs}
    {atrm job - Remove a pending at job by its job number}
    {crontab -e - Edit the current user's cron table of scheduled jobs}
    {crontab -l - List the current user's scheduled cron jobs}
    {crontab -r - Remove all of the current user's cron jobs}
    {m h dom mon dow cmd - Cron line syntax: minute hour day-of-month month day-of-week command}
    {systemd-run --on-calendar - Schedule a one-off or recurring job via systemd timers}
}

# -----------------------------------------------------------------------
# Finding files & content
# -----------------------------------------------------------------------
set ::linux_topic_desc(search)    "Finding files & content"
set ::linux_topic_chapter(search) "Search"
set ::linux_help(search) {
    {find <path> -exec cmd {} \; - Run cmd on each file find matches}
    {find <path> -mtime -1 - Find files modified within the last 1 day}
    {find <path> -name "*.log" - Search a directory tree for files matching a name pattern}
    {find <path> -type f -size +100M - Find regular files over 100MB}
    {grep -E "a|b" file - Extended regex: alternation, +, ?, {} quantifiers without escaping}
    {grep -i pattern file - Case-insensitive search}
    {grep -n pattern file - Show line numbers with matches}
    {grep -r pattern dir - Search recursively through a directory}
    {grep -v pattern file - Print lines that do NOT match pattern}
    {grep pattern file - Search file for lines matching pattern}
    {locate name - Fast filename search using a prebuilt index (updatedb refreshes it)}
    {type cmd - Show whether cmd is a builtin, alias, function or external binary}
    {whereis cmd - Show a command's binary, source and man page locations}
    {which cmd - Show the full path of the executable that would run for cmd}
}

# -----------------------------------------------------------------------
# SSH & remote transfer
# -----------------------------------------------------------------------
set ::linux_topic_desc(ssh)    "SSH & remote transfer"
set ::linux_topic_chapter(ssh) "Network"
set ::linux_help(ssh) {
    {rsync -av -e ssh src/ user@host:/path/ - Sync files to a remote host over SSH}
    {scp -r dir user@host:/path - Copy a directory recursively over SSH}
    {scp file user@host:/path - Copy a file to a remote host over SSH}
    {sftp user@host - Open an interactive SFTP file-transfer session}
    {ssh -i keyfile user@host - Connect using a specific private key}
    {ssh -p 2222 user@host - Connect on a non-default SSH port}
    {ssh user@host - Open a secure shell session on a remote host}
    {ssh user@host cmd - Run a single command on a remote host and return}
    {ssh-copy-id user@host - Copy your public key to a remote host's authorized_keys}
    {ssh-keygen -t ed25519 - Generate a new SSH keypair}
    {~/.ssh/authorized_keys - Public keys allowed to log in as this user, one per line}
    {~/.ssh/config - Per-host SSH client defaults (aliases, ports, keys, users)}
}

# -----------------------------------------------------------------------
# System & hardware info
# -----------------------------------------------------------------------
set ::linux_topic_desc(sysinfo)    "System & hardware info"
set ::linux_topic_chapter(sysinfo) "System"
set ::linux_help(sysinfo) {
    {cat /etc/os-release - Print the distro name, version and identifiers}
    {date - Print (or, as root, set) the current date and time}
    {free -h - Show RAM and swap usage, human-readable}
    {hostnamectl - Show and manage the system hostname and OS/kernel info (systemd)}
    {iostat - Report CPU and device I/O statistics (sysstat package)}
    {lscpu - Show detailed CPU architecture information}
    {lspci - List PCI devices connected to the system}
    {lsusb - List USB devices connected to the system}
    {timedatectl - Show and manage the system clock, timezone and NTP sync (systemd)}
    {uname -a - Print kernel name, version, and machine architecture}
    {uptime - Show how long the system has been running plus load averages}
    {vmstat - Report virtual memory, process, CPU and I/O activity}
}

# -----------------------------------------------------------------------
# systemd services & units
# -----------------------------------------------------------------------
set ::linux_topic_desc(systemd)    "systemd services & units"
set ::linux_topic_chapter(systemd) "System"
set ::linux_help(systemd) {
    {systemctl daemon-reload - Reload systemd's unit files after editing one}
    {systemctl disable name - Prevent a service from starting automatically at boot}
    {systemctl edit name - Open an override snippet for a unit without touching the original file}
    {systemctl enable --now name - Enable a service at boot AND start it immediately}
    {systemctl enable name - Enable a service to start automatically at boot}
    {systemctl is-active name - Print whether a unit is currently running}
    {systemctl is-enabled name - Print whether a unit is enabled at boot}
    {systemctl list-units --type=service - List all currently loaded service units}
    {systemctl reload name - Ask a service to reload its config without restarting}
    {systemctl restart name - Stop and start a service}
    {systemctl start name - Start a service now, without enabling it at boot}
    {systemctl status name - Show a unit's current status and recent log lines}
    {systemctl stop name - Stop a running service}
}

# -----------------------------------------------------------------------
# Text processing & filters
# -----------------------------------------------------------------------
set ::linux_topic_desc(text)    "Text processing & filters"
set ::linux_topic_chapter(text) "Text"
set ::linux_help(text) {
    {awk '{print $1}' file - Print the first whitespace-separated field of each line}
    {awk -F: '{print $1}' file - Same, using : as the field separator (e.g. /etc/passwd)}
    {cut -d, -f1 file - Extract a field from each line by delimiter and field number}
    {diff -u file1 file2 - Unified diff format, the kind used in patches}
    {diff file1 file2 - Show line-by-line differences between two files}
    {join file1 file2 - Join lines of two files on a common field}
    {paste file1 file2 - Merge corresponding lines of files side by side}
    {patch < file.patch - Apply a diff/patch file to update a file}
    {sed 's/old/new/g' file - Stream editor: substitute old with new, all occurrences per line}
    {sed -i 's/old/new/g' file - Same, editing the file in place}
    {sort file - Sort lines alphabetically (-n numeric, -r reverse, -u unique, -k for a field)}
    {tr 'a-z' 'A-Z' - Translate/transliterate characters (here, lowercase to uppercase)}
    {uniq -c file - Count occurrences of each adjacent duplicate line}
    {uniq file - Collapse adjacent duplicate lines (pair with sort first for whole-file dedup)}
    {wc file - Count lines, words and bytes (-l lines only, -w words only, -c bytes only)}
    {xargs cmd - Build and run cmd using items read from stdin as arguments}
}

# -----------------------------------------------------------------------
# Users, groups & login
# -----------------------------------------------------------------------
set ::linux_topic_desc(users)    "Users, groups & login"
set ::linux_topic_chapter(users) "System"
set ::linux_help(users) {
    {/etc/group - The file listing local groups and their members}
    {/etc/passwd - The file listing local user accounts (name, UID, GID, home, shell)}
    {/etc/shadow - The file holding hashed passwords and password aging policy, root-readable only}
    {groupadd name - Create a new group}
    {groups name - Show the groups a user belongs to}
    {id - Show the current user's UID, GID and group memberships}
    {last - Show the login history from /var/log/wtmp}
    {passwd name - Set or change a user's password}
    {useradd -m name - Create a new user, with -m creating their home directory}
    {userdel -r name - Delete a user and, with -r, their home directory}
    {usermod -aG group name - Add a user to an additional group without removing existing ones}
    {w - Like who, plus what each logged-in user is running}
    {who - List who is currently logged in}
    {whoami - Print the current effective username}
}

# -----------------------------------------------------------------------
# Variables, environment & quoting
# -----------------------------------------------------------------------
set ::linux_topic_desc(vars)    "Variables, environment & quoting"
set ::linux_topic_chapter(vars) "Shell"
set ::linux_help(vars) {
    {$# - Number of positional parameters passed to the script}
    {$$ - Process ID of the current shell}
    {$(cmd) - Command substitution: run cmd and inline its stdout}
    {$0 $1 $2 ... - Positional parameters: script name, then each argument}
    {$? - Exit status of the last command run}
    {$@ / $* - All positional parameters ("$@" preserves separate words, "$*" joins as one)}
    {$VAR / ${VAR} - Expand a shell variable (braces needed when concatenating, e.g. ${VAR}_suffix)}
    {${VAR:-default} - Use default if VAR is unset or empty, without changing VAR}
    {${VAR:=default} - Use default if VAR is unset or empty, AND assign it to VAR}
    {env - Print all current environment variables}
    {PATH=$PATH:/new/dir - Append a directory to the command search path}
    {printenv VAR - Print the value of one environment variable}
    {unset VAR - Remove a variable from the environment}
    {VAR='text' / VAR="text" - Single quotes: no expansion at all; double quotes: $VAR and $(cmd) still expand}
}

# -----------------------------------------------------------------------
# Viewing & paging files
# -----------------------------------------------------------------------
set ::linux_topic_desc(view)    "Viewing & paging files"
set ::linux_topic_chapter(view) "Text"
set ::linux_help(view) {
    {column -t file - Format whitespace/delimited columns into an aligned table}
    {head file - Show the first 10 lines of a file (-n N for a specific count)}
    {less file - Page through a file's contents (q to quit, / to search, arrows to scroll)}
    {more file - Simpler pager, forward-only paging}
    {nl file - Number the lines of a file}
    {od -c file - Dump a file's raw bytes in octal/character form}
    {tail -f file - Follow a file, printing new lines as they're appended (e.g. a log)}
    {tail file - Show the last 10 lines of a file (-n N for a specific count)}
    {watch -n 2 cmd - Re-run cmd every 2 seconds and show its output full-screen}
    {xxd file - Dump a file's raw bytes in hex}
}

