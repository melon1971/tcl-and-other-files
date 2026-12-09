[README.md](https://github.com/user-attachments/files/35248228/README.md)
# Tcl and Other Files

A curated collection of **Eggdrop IRC bot scripts**, **Linux security hardening tools**, and **supporting packages and documentation**. The projects target Debian and Ubuntu-based systems (the Eggdrop scripts also run on openSUSE and FreeBSD/GhostBSD) and cover four areas:

- **IRC automation:** channel protection, services helpers, an AI chat bot, OS reference lookups, and more than 20 multiplayer channel games for Eggdrop.
- **Host security:** the Scanistry security daemon and dashboard, kernel hardening profiles, and validation tooling.
- **Browser security:** Scanistry Web Shield, a Manifest V3 browser extension for Chrome, Brave, Edge, and Firefox that blocks malware, phishing, trackers, and risky downloads, and can link to Security Center.
- **Desktop gaming:** LiveWorld RPG, an offline isometric fantasy RPG distributed as a Debian package.

---

## Table of Contents

1. [Repository Layout](#repository-layout)
2. [Eggdrop Scripts](#eggdrop-scripts)
   - [Channel Protection and Moderation](#channel-protection-and-moderation)
   - [IRC Services and User Lookup](#irc-services-and-user-lookup)
   - [Bot Administration and Utilities](#bot-administration-and-utilities)
   - [AI Chat](#ai-chat)
   - [Operating System Reference Help](#operating-system-reference-help)
   - [Games](#games)
   - [Stock Eggdrop Scripts](#stock-eggdrop-scripts)
   - [Data, State, and Supporting Files](#data-state-and-supporting-files)
3. [Eggdrop Requirements](#eggdrop-requirements)
4. [Installing Eggdrop on Debian 13 (Trixie)](#installing-eggdrop-on-debian-13-trixie)
5. [Scanistry Security Suite](#scanistry-security-suite)
6. [Scanistry Web Shield](#scanistry-web-shield)
7. [LiveWorld RPG](#liveworld-rpg)
8. [KVIrc Hardened Build](#kvirc-hardened-build)
9. [Quick Start](#quick-start)
10. [Operational Notes](#operational-notes)
11. [Licenses](#licenses)

---

## Repository Layout

| Area | Contents | Purpose |
| --- | --- | --- |
| `tcl/` | Eggdrop Tcl scripts, data files, cron helpers, talkbot manual | IRC bot automation, protection, utilities, and games |
| `tcl/duck_hunt/` | Duck Hunt config, databases, language packs, HTML tables | Supporting assets for `Duck_Hunt.tcl` |
| `scanistry/` | Scanistry 5.0 daemon package, source, patch, sysctl profiles and guides, plus the Security Center (Lite) and Web Shield (browser extension) releases | Host and browser security |
| `LiveWorld-1.0.39/` | Debian package, source tarball, player guide, checksums | Offline isometric fantasy RPG |
| `KVIrc-5.2.6-2+hardened4/` | Hardened KVIrc 5.2.6 Debian packages, upstream source, Debian packaging | Modified IRC client build with security fixes |

---

## Eggdrop Scripts

All scripts are written for Eggdrop and are loaded with `source scripts/<name>.tcl` in the bot's configuration file. They are not standalone command-line programs. Unless noted, each script answers a help command in the channel that lists its full command set.

### Channel Protection and Moderation

| File | Description | Entry Point |
| --- | --- | --- |
| `guard.tcl` | Join monitor. Waits a configurable delay after a user joins, skips trusted handles and anyone holding +o/+v/+h, then sends a rate-limited WHOIS and bans and kicks users found in configured blacklisted channels. State is kept in `guard.state`. | `!guardhelp`, `.guard` |
| `restrict.tcl` | Auto-restrict. Sets channel mode +R on managed channels after a kick from a trusted source (native kick or a trusted "has been kicked" report) and respects +R set deliberately by operators. | `.autorestrict` |
| `sentinel.tcl` | Flood protection system by slennox (v2.70) with BitchX CTCP simulation. Defends against floodnets and proxy floods. | `.sentinel`, `.lock`, `.unlock` |
| `spychan.tcl` | Botnet relay (v1.4.1, home-relay build). Watches channels across multiple networks through linked Eggdrop bots and prints relayed events in a home channel. | `!spyhelp` |
| `klined.tcl` | Removes servers from the bot's server list after a K-line to avoid repeated reconnects. | DCC commands |
| `antiflood.tcl` | Kicks and bans channel flooders: too many lines in a short window, repeated lines, overlong lines, and the same word repeated in one line. Skips the bot, users in its user file, and channel ops, halfops and voiced users. The bot must be opped. Enabled per channel. | `.chanset #channel +antiflood` |

### IRC Services and User Lookup

| File | Description | Entry Point |
| --- | --- | --- |
| `whocom.tcl` | Lookup command pack: WHOIS, WHOWAS, CTCP PING and VERSION, domain WHOIS (raw port 43 with RDAP and HackerTarget fallbacks), and IP geolocation/ASN. Hardened with access controls and input validation. | `!whohelp` |
| `dalnet.tcl` | ChanServ, NickServ, and MemoServ help for DALnet. Answers from the local `dalnet_help.db` file and never queries the live services. | `!dalhelp`, `!cshelp`, `!nshelp`, `!mshelp` |
| `sendnotice.tcl` | Optional add-on for `dalnet.tcl`. Adds a separate rate limiter for the send-to-user commands (`!csend`, `!nsend`, `!msend`). | `.sendlimit` |
| `nsf.tcl`, `nst.tcl` | DALnet NickServ auto-identify. Identifies on connect and on request, offers GHOST recovery, and re-identifies after netsplits. Includes a ping-out fix that makes recovery single-flight. The two files are identical except for the configured bot nick. | Automatic |
| `bseen.tcl` | Bass's Seen script (v1.4.2c). Records every nick seen online, with wildcard search and flood protection. | `!seen`, `.seen` |

### Bot Administration and Utilities

| File | Description | Entry Point |
| --- | --- | --- |
| `masterhelp.tcl` | Top-level help menu that points users to each script's own help command without overriding them. | `!bhelp` |
| `com.tcl` | Hardened bot control for admins: restart, rehash, and die (this bot only), with live per-channel enable and disable. | `!comhelp`, `!brestart`, `!brehash`, `!bdie`, `!bchans` |
| `mem.tcl` | One-shot memory and state diagnostic. Walks namespaces and reports array element counts and approximate size so the heaviest arrays stand out. | `.memdiag` |
| `sysinfo.tcl` | System information: distro, kernel, CPU/GPU, cores, memory, disk, and aggregate network RX/TX. Never shows IPs, MACs, interface names, or hostnames. Rate-limited, and requires +o by default. | `!sysinfo`, `.sysinfo` |
| `convert.tcl` | Unit converter (v4) for temperature, currency, mass, distance, and volume. Hardened build, enabled per channel with `+convert`. | Configurable trigger |
| `melons_poems.tcl` | Poetry bot. Indexes `.docx` poems from a configured directory and posts random or requested poems, with optional sticky auto-posting. | `!poem`, `!poems`, `!autopoem` |
| `autoscripts.tcl` | Eggdrop's script manager for installing, loading, and listing packaged scripts from the partyline. | `.script` |
| `uptime.tcl` | Replies with the bot's uptime, with a per-channel cooldown to prevent flooding. | `!online` |

### AI Chat

| File | Description | Entry Point |
| --- | --- | --- |
| `talkbot.tcl` | AI talking bot backed by the OpenAI API. Replies only when its nick is mentioned in allowed channels and only to users holding the configured access flags (+f, +o, +m, or +n by default). Inert outside its configured channels. Also provides independent random posts and a channel command bridge. | `!talkbothelp`, `!dcchelp` |
| `talkbot_cost.tcl` | API spend tracker for `talkbot.tcl`. Records token usage and web-search calls per day and per model, prices them from a user-defined table, and reports spend on demand. Must be loaded together with `talkbot.tcl`. | `!cost`, `!costhelp` |

### Operating System Reference Help

Each help system is a pair of files: a **logic** script that you source, and a **data** file that holds the topics and commands. To add or change content, edit the `_data.tcl` file only. All helpers share the same rate limiting, output-mode switch, and bind hardening.

| Logic Script | Data File | Coverage | Trigger |
| --- | --- | --- | --- |
| `archhelp.tcl` | `arch_data.tcl` | Arch Linux (Arch Wiki installation guide) | `!archhelp` |
| `bsdhelp.tcl` | `bsd_data.tcl` | FreeBSD, OpenBSD, NetBSD (official handbooks) | `!bsdhelp` |
| `buntuhelp.tcl` | `buntu_data.tcl` | Ubuntu (Server and Desktop guides, Snap, Netplan) | `!buntuhelp` |
| `debhelp.tcl` | `deb_data.tcl` | Debian (FAQ, Reference, official docs) | `!debhelp` |
| `linuxhelp.tcl` | `linux_data.tcl` | General Linux commands (ss64, linuxcommand.org, man7) | `!linuxhelp` |
| `susehelp.tcl` | `suse_data.tcl` | openSUSE Leap and Tumbleweed, Zypper, YaST | `!susehelp` |
| `winhelp.tcl` | `win_data.tcl` | Windows 10/11 commands, winget, keyboard shortcuts | `!winhelp` |

### Games

| File | Game | Highlights | Help |
| --- | --- | --- | --- |
| `mafia.tcl` | Mafia crime RPG | Crimes, drug dealing, weapons, robberies, cops, and rank progression. Settings live in `Mafia.cfg`; data is stored in `mafia.sqlite3`. | `!mafiahelp` |
| `Duck_Hunt.tcl` | Duck Hunt (v2.11, Menz Agitat) | IRC "FPS": shoot ducks as they take flight. Shop, stats, progression, English and French language packs. | `!duckhunthelp` |
| `openrpg.tcl` | Open World RPG | WoW/Angband-style character creation, exploration, and combat. | `!openrpghelp` |
| `fishing.tcl` | Fishing RPG | Freshwater and saltwater locations, levels 1–500, rarity tiers, and a Megalodon world-boss event. | `!fishhelp` |
| `fight.tcl` | Blind-commit fighting | Both fighters privately choose an attack and a guard each round; the bot resolves them simultaneously. | `!fighthelp` |
| `baseball.tcl` | Hall-of-Fame Baseball | Full 9-inning simulation with team drafting, exhibition games, and round-robin seasons. Uses `baseball_data.db`. | In-channel help |
| `homerunsmash.tcl` | HomerunSmash | All-day background pitch-and-swing minigame. | In-channel help |
| `golf.tcl` | Golf | 9 or 18 holes on random courses, weather, gear, and a Hole-in-One jackpot tournament. | `!golf` |
| `bowling.tcl` | Ten-pin bowling | Standard USBC scoring rules. | In-channel help |
| `mono.tcl` | Monopoly | Up to 4 players with CPU fill, full official rules, auctions, and trading. | `!mono` |
| `life.tcl` | The Game of LIFE | 2–4 players with CPU fill: careers, Pay Days, LIFE tiles, and retirement. | `!lifehelp` |
| `risk.tcl` | RISK | 2–6 players, classic 42-territory World Domination rules. | `!riskhelp` |
| `clue.tcl` | Clue / Cluedo | Full deduction game with private card disproofs. | In-channel help |
| `battleship.tcl` | Battleship | Two players, 10x10 grid, fleets placed privately by `/msg`. | In-channel help |
| `StairsAndSlides.tcl` | Stairs and Slides | Board race game (TCLScripts.NET). | `!stairshelp` |
| `BlackScrabble.tcl` | Black Scrabble (v1.2.1) | Form words from a given set of letters. Uses `Scrabble.db`. | `!scrabblehelp` |
| `poker.tcl` | Texas Hold'em | Blinds, side pots, real showdown evaluation, and persistent chips. | `!pokerhelp` |
| `blackjack.tcl` | Blackjack | Multiplayer with continuous rounds and per-channel enable/disable. | `!bjhelp` |
| `cribbage.tcl` | Cribbage | Two players or solo against the bot, with faithful scoring rules. | `!crib` |
| `casino.tcl` | Casino | Slots and hi-card gambling with a persistent points economy and top 10. | `!casinohelp` |
| `uno.tcl` | Uno (Mark A. Day and James Lu) | Card game with bot players, points and a top 10. Settings live in `uno.cfg`. | `!unocmds` |

### Stock Eggdrop Scripts

These ship with Eggdrop itself (see `scripts/CONTENTS`) and are included for completeness.

| File | Description |
| --- | --- |
| `action.fix.tcl` | Converts DCC `/me` actions into proper `.me` output. |
| `alltools.tcl` | Library of helper procedures used by other scripts. |
| `cmd_resolve.tcl` | Adds non-blocking `.resolve` and `.dns` partyline commands. |
| `compat.tcl` | Maps legacy Tcl commands to their current equivalents. |
| `dccwhois.tcl` | Lets all users run `.whois` on their own handle. |
| `getops.tcl` | Lets linked botnet bots request and grant ops from each other. |
| `notes2.tcl` | Checks notes across every shared bot on the hub. |
| `ques5.tcl` | Generates web pages listing who is in each channel (requires `alltools.tcl`). |
| `quotepong.tcl` | Answers EFnet `/quote pong` cookies when ident is unavailable. |
| `userinfo.tcl` | Extended user-info fields (URL, email, and similar). |

### Data, State, and Supporting Files

The game and bot scripts create their own state files (`.db`, `.dat`, `.state`) the first time they run, so those are not shipped here.

| File | Used By | Description |
| --- | --- | --- |
| `Mafia.cfg` | `mafia.tcl` | Tunable game settings. Required: the script will not load without it. |
| `mafia.sqlite3` | `mafia.tcl` | SQLite database holding Mafia game state; autosaved every few minutes. |
| `dalnet_help.db` | `dalnet.tcl` | Local DALnet services help text. |
| `uno.cfg` | `uno.tcl` | Uno game settings. |
| `talkbot-manual.docx` | `talkbot.tcl`, `talkbot_cost.tcl` | Manual for the AI chat bot: configuration reference, commands, image generation, cost tracking, and troubleshooting. |
| `duck_hunt/` | `Duck_Hunt.tcl` | `Duck_Hunt.cfg`, player and transfer databases, `en.msg`/`fr.msg` language files, shop and progression tables (HTML), background image, changelog, and documentation. |
| `netbots4.11.zip` | — | NetBots 4.11 script pack archive. |
| `netbots-4.10-to-4.11.diff` | — | Patch between NetBots 4.10 and 4.11. |

---

## Eggdrop Requirements

### Baseline

- **Eggdrop 1.8 or newer**; 1.9+ is recommended and assumed by `melons_poems.tcl`, `life.tcl`, `mono.tcl`, and `risk.tcl`.
- **Tcl 8.6.** Most scripts would run on 8.5, but `talkbot.tcl`'s image feature uses `binary decode base64`, which requires 8.6.

### Per-Script Requirements

| Script | Tcl Packages | External Programs / Files |
| --- | --- | --- |
| `mafia.tcl` | `sqlite3` (required) — `libsqlite3-tcl`; `sqlite-tcl` on RHEL | `Mafia.cfg` in the same directory |
| `fishing.tcl` | `sqlite3` (required) — `libsqlite3-tcl` | — |
| `masterhelp.tcl` | None | None |
| `melons_poems.tcl` | None | `unzip` (reads the `.docx` poems); configured poem directory |
| `mem.tcl` | None | Linux `/proc` for the RSS readout (optional) |
| `talkbot.tcl` | `http` (ships with Tcl); `tls` (required) — `tcl-tls`; `json` (optional, recommended) — `tcllib` | `ca-certificates`; OpenAI API key; outbound HTTPS |
| `talkbot_cost.tcl` | `json` (optional) — `tcllib` | `talkbot.tcl` loaded |
| `sysinfo.tcl` | None | `coreutils` (`uname`, `df`, `nproc`); `pciutils` (`lspci`, GPU detection); `nvidia-smi` optional; Linux `/proc` |
| `whocom.tcl` | `http`; `tls` (for `!ip` and the RDAP fallback in `!dom`) | Outbound TCP port 43 for raw WHOIS |
| `convert.tcl` | `tls` 1.7.16 or newer | Outbound HTTPS for currency rates |

All other scripts (the `*help` family, `dalnet`, `casino`, `baseball`, `fight`, `openrpg`, `spychan`, `restrict`, `guard`, `com`, and the remaining games) need no extra Tcl packages. The `*_data.tcl` files are sourced by their parent scripts.

### Package Summary (Debian/Ubuntu)

| Package | Needed By | Notes |
| --- | --- | --- |
| `eggdrop` | All scripts | IRC bot runtime |
| `tcl8.6` | All scripts | Core Tcl runtime |
| `tcl-tls` | `talkbot`, `whocom`, `convert` | HTTPS support (e.g. `api.openai.com`). `convert.tcl` needs tls 1.7.16+; Trixie ships a newer version. |
| `tcllib` | `talkbot`, `talkbot_cost` | Provides `json`. Without it, both fall back to a regex parse of the API response. |
| `libsqlite3-tcl` | `mafia`, `fishing` | Provides `package sqlite3` for their databases. |
| `ca-certificates` | `talkbot` | Supplies `/etc/ssl/certs/ca-certificates.crt` for TLS verification. |
| `coreutils` | `sysinfo` | Provides `df`, `uname`, and `nproc`. |
| `pciutils` | `sysinfo` | Provides `lspci` for GPU detection. |
| `unzip` | `melons_poems` | Extracts text from `.docx` poems. |

### Built-In Components

These need no separate package:

| Component | Used By | Notes |
| --- | --- | --- |
| `http` | `talkbot`, `whocom`, `convert` | Ships with core Tcl. |
| `msgcat` | `Duck_Hunt` | Ships with core Tcl; loads the `en.msg`/`fr.msg` language packs. |
| `md5` | Several scripts | Built into the Eggdrop binary. |

### Package Names by Platform

| Need | Debian / Ubuntu | openSUSE Leap | FreeBSD / GhostBSD |
| --- | --- | --- | --- |
| Core Tcl (includes `http`, `msgcat`) | `tcl8.6` | `tcl` | `tcl86` (`lang/tcl86`) |
| `sqlite3` Tcl binding | `libsqlite3-tcl` | `sqlite3-tcl` (or `tcl-sqlite3`, varies by release) | `tcl-sqlite3` (`databases/tcl-sqlite3`) |
| `tls` (HTTPS) | `tcl-tls` | No Leap package; build from source | `tcltls` (`security/tcltls`) |
| `json` (optional) | `tcllib` | `tcllib` | `tcllib` (`devel/tcllib`) |
| `md5` | Built into Eggdrop | Built into Eggdrop | Built into Eggdrop |

**Debian / Ubuntu**

```bash
sudo apt install tcl8.6 tcl-tls libsqlite3-tcl tcllib
```

**openSUSE Leap**

```bash
sudo zypper install tcl sqlite3-tcl tcllib
```

TclTLS has no official package for Leap 15.5, 15.6, or 16.0; it is built only for Tumbleweed. Either install the Tumbleweed `tls` RPM manually (check glibc and OpenSSL ABI compatibility first), or build it from source against the system OpenSSL:

```bash
sudo zypper install tcl-devel openssl-devel
git clone https://core.tcl-lang.org/tcltls
cd tcltls && ./configure && make && sudo make install
```

Without `tls`, `talkbot.tcl`'s OpenAI calls and `whocom.tcl`'s HTTPS lookups fail; plain `http://` calls still work.

**FreeBSD / GhostBSD**

GhostBSD uses the FreeBSD package and ports tree, so the same names apply to both.

```bash
sudo pkg install tcl86 tcl-sqlite3 tcltls tcllib
```

Install `tcl-sqlite3`, not plain `sqlite3`: the latter is only the CLI and library, not the Tcl binding. If no current `tcltls` binary is available for your GhostBSD release, build it from ports:

```bash
cd /usr/ports/security/tcltls && sudo make install clean
```

### Fallback Behavior

- If `tls` is missing, `talkbot.tcl` will not reply at all. `whocom.tcl` keeps working but loses `!ip` and RDAP; raw WHOIS on port 43 still works.
- If `json` (tcllib) is missing, `talkbot.tcl` falls back to a regex parser, which is slightly less robust.
- `talkbot.tcl` lists `!costhelp`, but that command comes from `talkbot_cost.tcl`, which must also be loaded.
- `sysinfo.tcl` and `mem.tcl` read Linux `/proc`; on BSD or other systems some fields show `N/A`.

---

## Installing Eggdrop on Debian 13 (Trixie)

### 1. Install Packages

```bash
sudo apt update
sudo apt install eggdrop tcl8.6 tcl-tls tcllib libsqlite3-tcl \
                 ca-certificates coreutils unzip pciutils
```

To build Eggdrop from source instead of using the `eggdrop` package, also install:

```bash
sudo apt install build-essential tcl8.6-dev libssl-dev zlib1g-dev
```

Confirm the `eggdrop` package is available in your release with `apt-cache policy eggdrop`.

### 2. Create a Dedicated User

Never run the bot as root.

```bash
sudo adduser eggdrop
sudo -iu eggdrop
```

### 3. Verify the Tcl Packages Load

```bash
echo 'puts [package require tls]; puts [package require sqlite3]; puts [package require json]' | tclsh8.6
```

Each line should print a version number. An error names the missing package.

### 4. Load Order

- Source the **main** script (for example `bsdhelp.tcl`), never its `_data.tcl` file.
- Load `talkbot_cost.tcl` together with `talkbot.tcl`.
- Keep `Mafia.cfg` in the same directory as `mafia.tcl`.
- Load `sendnotice.tcl` only alongside `dalnet.tcl`.

### 5. Network

`whocom.tcl`'s `!dom` uses raw TCP WHOIS on port 43, so allow outbound port 43. It falls back to RDAP and HackerTarget over HTTPS.

---

## Scanistry Security Suite

**Scanistry 5.0-28** is a 24/7 local security daemon and Qt6 dashboard for Debian 12 (bookworm) and 13 (trixie), Ubuntu 24.04 LTS, 26.04 LTS and 26.10, Linux Mint 22, and LMDE 6 and 7.

It coordinates UFW, ClamAV, AIDE, Lynis, rkhunter, debsecan, tcpdump, tshark, Suricata, and APT security updates; monitors authentication activity; maintains threat-intelligence feeds; automatically blocks hostile addresses; and runs heavy scans during low system load. The dashboard listens on `127.0.0.1` only, over HTTPS with a machine-specific certificate. A panel shield icon shows service status and opens the dashboard. Scanistry contains no AI components.

The `scanistry/` folder also holds two companion releases: **Security Center** (the `scanistry-lite` dashboard with its antivirus, in `Scanistry-Security-Center-1.0.9/`) and **Scanistry Web Shield** (the browser extension, in `Scanistry-Web-Shield-3.2.1-2/`; see [Scanistry Web Shield](#scanistry-web-shield)).

### Files

| File | Type | Description |
| --- | --- | --- |
| `scanistry_5.0-28_amd64.deb` | Debian package | Installable amd64 build. |
| `scanistry-5.0-28-source.tar.gz` | Source archive | Full package source tree. |
| `scanistry-5.0-27-to-5.0-28.patch` | Patch | Changes from 5.0-27 to 5.0-28. |
| `60-scanistry-hardening.conf` | sysctl profile | Kernel and network hardening installed to `/etc/sysctl.d/` as a conffile (derived from Lynis KRNL-6000). Edits survive upgrades. |
| `99-hardening_1.conf` | sysctl profile | Optional extra hardening for Debian 12/13, installed as `/etc/sysctl.d/99-hardening.conf`. Loads after Scanistry and deliberately sets none of its keys. Apply with `sudo sysctl --system`. |
| `Scanistry-Installation-Guide-5_0-28.docx` and topic guides | Documentation | Full setup guide plus notes (ClamAV upgrade, domain count fix, ignores and blocks, tracking-pixel alert, Suricata alert review). |
| `Scanistry-Security-Center-1.0.9/` | Release folder | Security Center (the `scanistry-lite` dashboard) package, source, release notes, and checksums. |
| `Scanistry-Web-Shield-3.2.1-2/` | Release folder | Browser-extension builds, source, and checksums. |
| `SHA256SUMS-5.0-28.txt` | Checksums | SHA-256 hashes for the package and source archive. |

### Dependencies

Installed automatically by APT from the package's `Depends` field:

| Category | Packages |
| --- | --- |
| Runtime | `python3` (>= 3.10), `python3-pyqt6`, `python3-pyqt6.qtwebengine` |
| Firewall and network | `ufw`, `nftables`, `iproute2`, `net-tools`, `tcpdump`, `tshark`, `suricata` |
| Malware and integrity | `clamav`, `clamav-daemon`, `clamav-freshclam`, `aide`, `rkhunter` |
| Auditing and updates | `lynis`, `debsecan`, `apt`, `unattended-upgrades` |
| System | `passwd`, `procps`, `lsof`, `rsyslog`, `openssl`, `ca-certificates`, `sudo`, `apparmor-utils`, `libcap2-bin` |
| Desktop integration | `pkexec`, `polkitd`, `xdg-utils`, `libnotify-bin` |

**Recommended:** `suricata-update`. **Suggested:** a polkit authentication agent for your desktop, `gnome-shell-extension-appindicator` (required for the panel icon on vanilla GNOME), and a notification daemon.

### Installation

```bash
sha256sum -c SHA256SUMS-5.0-28.txt
sudo apt install ./scanistry_5.0-28_amd64.deb
```

See `Scanistry-Installation-Guide-5_0-28.docx` for full setup instructions.

---

## Scanistry Web Shield

**Scanistry Web Shield 3.2.1-2** is a Manifest V3 browser extension for Chrome, Brave, and Edge 121+ and Firefox 140+ (Firefox for Android 142+). It is the successor to CipherPane (formerly AegisGate) and ships in the `scanistry/` folder as `Scanistry-Web-Shield-3.2.1-2/`. It filters requests in the browser using declarativeNetRequest rules and downloaded block lists. Hostnames are evaluated locally and are not uploaded or kept as browsing history. On Linux it can link to Security Center over native messaging to share the home-network shield.

### Features

- **Malware and phishing guard:** built-in rules plus the auto-updating URLhaus and phishing lists, matched by domain and address (including subdomain and trailing-dot tricks). A wrongly listed site can be fixed by switching that list off.
- **Deceptive-URL heuristic:** blocks HTTP(S) URLs with credentials embedded in the authority (the `real-bank@attacker` trick) and warns on brand typos and selected IDN homoglyph lookalikes before navigation continues.
- **Fake sign-in and fake-CAPTCHA guards:** stops a password box on a page impersonating a known brand, and neutralises "ClickFix" CAPTCHAs that copy a hidden command to the clipboard.
- **Ad and tracker blocker:** built-in domains plus the auto-updating HaGeZi Light list (StevenBlack optional).
- **Force HTTPS:** upgrades requests to HTTPS and shows a fallback warning page when a site offers no HTTPS.
- **Download Guard:** Off, Balanced, or Strict, based on the file name and MIME type the browser reports; disguised downloads (for example `invoice.pdf.exe`) and files served from a bare IP are stopped.
- **Home-network shield:** blocks web pages that probe the router or the computer itself.
- **Third-party script blocker and strict outbound firewall:** login, payment, and CAPTCHA providers are exempt.
- **Bulk importer and logger:** large imported domain lists, custom blocks, and a live per-tab request log.

### Files

| File | Type | Description |
| --- | --- | --- |
| `scanistry-web-shield_3.2.1-2_all.deb` | Debian package | Installs the extension builds and the native-messaging host for Security Center. |
| `scanistry-web-shield-3.2.1-chrome.zip` | Extension build | Chrome, Brave, and Edge build (service worker manifest). |
| `scanistry-web-shield-3.2.1-firefox.xpi` | Extension build | Firefox build (add-on ID `scanistry-secure-browser@local.extension`). |
| `FIREFOX-UPLOAD.txt` | Documentation | Notes for submitting the Firefox build to addons.mozilla.org. |
| `source/` | Source archive | Full source and build tooling. |
| `LICENSE` | Licence | Release licence. |
| `SHA256SUMS-3.2.1-2.txt` | Checksums | SHA-256 hashes for the release files. |
| `verify-release.sh` | Script | Verifies the release checksums. |

### Installation

**Chrome / Brave / Edge:** unzip `scanistry-web-shield-3.2.1-chrome.zip`, open `chrome://extensions`, enable Developer mode, choose Load unpacked, and select the unzipped folder.

**Firefox (temporary):** open `about:debugging#/runtime/this-firefox`, choose Load Temporary Add-on, and select `scanistry-web-shield-3.2.1-firefox.xpi`. Then grant "Access your data for all websites" under `about:addons`.

Verify the release before installing:

```bash
sha256sum -c SHA256SUMS-3.2.1-2.txt
```

### Known Limits

- It cannot inspect file contents; only the reported file name and MIME type are checked, and archives are not opened.
- Block lists only know threats that were already reported. The lookalike heuristic can miss novel attacks and can produce false positives.
- It filters only the browser it is installed in, not other applications' traffic.
- It is a browser-layer filter, not a replacement for an OS firewall or sandboxing, and cannot contain a browser or OS exploit.

---

## LiveWorld RPG

**LiveWorld RPG 1.0.39** (in the `LiveWorld-1.0.39/` folder) is an offline living-world fantasy RPG with isometric 2.5D graphics. Features include 12 classes with Tank, Healer, and DPS specs; walkable instanced dungeons and raids with boss mechanics; an elite level 91–100 Heroic raid; Mythic quest chains; herbalism and alchemy; a town trading market; city raids; and walkable PvP arenas (Duel, Team Deathmatch, Capture the Flag, Domination).

| File | Type | Description |
| --- | --- | --- |
| `liveworld-rpg_1.0.39_all.deb` | Debian package | Architecture-independent installable build. |
| `liveworld-rpg-1.0.39-source.tar.gz` | Source archive | Full game source. |
| `LiveWorld-RPG-Guide.docx` | Documentation | Player guide. |
| `SHA256SUMS-1.0.39.txt` | Checksums | SHA-256 hashes for the package and source archive. |

**Dependencies:** `python3` (>= 3.8), `python3-pygame` (>= 2.0), `python3-numpy`. **Recommended:** `x11-utils`.

```bash
sha256sum -c SHA256SUMS-1.0.39.txt
sudo apt install ./liveworld-rpg_1.0.39_all.deb
```

The full version history is installed to `/usr/share/doc/liveworld-rpg/changelog`.

---

## KVIrc Hardened Build

**KVIrc 5.2.6-2+hardened4** is an unofficial, modified Debian build of the KVIrc IRC client for Debian 13 (trixie). It is not endorsed by the KVIrc developers. It adds security and stability patches: the update checker no longer runs fetched text as a script command (HTTPS only, plain version number only); control characters are stripped from `irc://` URLs; SIGPIPE is blocked around TLS calls; a server can no longer fill memory with a line that never ends or crash the client with text used as a format string; failed connections are noticed again under Qt 6; and the client stops cleanly on SIGTERM and saves its settings. The full list is in the Debian changelog.

| File | Type | Description |
| --- | --- | --- |
| `kvirc_5.2.6-2+hardened4_amd64.deb` | Debian package | The KVIrc program. |
| `kvirc-data_5.2.6-2+hardened4_all.deb` | Debian package | Architecture-independent data (icons, scripts, help, language files). |
| `source/kvirc_5.2.6.orig.tar.gz` | Source archive | Unmodified upstream source. |
| `source/kvirc_5.2.6-2+hardened4.debian.tar.xz` | Source archive | Debian packaging and the patch series. |
| `source/kvirc_5.2.6-2+hardened4.dsc` | Source control | Debian source package description. |
| `SHA256SUMS-hardened4.txt` | Checksums | SHA-256 hashes for the release files. |
| `verify-release.sh` | Script | Verifies the release checksums. |

```bash
sha256sum -c SHA256SUMS-hardened4.txt
sudo apt install ./kvirc-data_5.2.6-2+hardened4_all.deb ./kvirc_5.2.6-2+hardened4_amd64.deb
```

KVIrc is licensed under the GNU GPL version 2 or later with an OpenSSL exception. The complete corresponding source is in the `source/` subfolder of `KVIrc-5.2.6-2+hardened4/`. It has not yet been tested on real IRC networks.

---

## Quick Start

1. Install the Eggdrop packages listed in [Installing Eggdrop on Debian 13](#installing-eggdrop-on-debian-13-trixie) and verify the Tcl packages load.
2. Copy the contents of `scripts/` (including `duck_hunt/`) into your Eggdrop `scripts/` directory.
3. Review each script's configuration block (channels, access flags, triggers, API keys) before loading it.
4. Add one `source scripts/<name>.tcl` line per script to your Eggdrop configuration file.
5. Run `.rehash` from the partyline, or restart the bot.
6. For Scanistry or LiveWorld RPG, verify the checksums and install the `.deb` with `apt`.
7. For Scanistry Web Shield, verify `SHA256SUMS-3.2.1-2.txt`, then load the Chrome or Firefox build as described in [Scanistry Web Shield](#scanistry-web-shield).
8. For the hardened KVIrc build, verify `SHA256SUMS-hardened4.txt` and install both `.deb` files as shown in [KVIrc Hardened Build](#kvirc-hardened-build).

---

## Operational Notes

| Topic | Details |
| --- | --- |
| Browser extension | Scanistry Web Shield needs Chrome, Brave, or Edge 121+, or Firefox 140+. Firefox installs through Load Temporary Add-on are removed when the browser closes. |
| Target environment | Debian/Ubuntu Linux with Eggdrop 1.8+ (1.9+ recommended) and Tcl 8.6. openSUSE Leap and FreeBSD/GhostBSD are supported with the platform package names above. |
| Privileges | Run Eggdrop as an unprivileged user, never as root. |
| Secrets | `talkbot.tcl` requires an OpenAI API key, and `nsf.tcl`/`nst.tcl` hold NickServ credentials. Keep these files readable only by the bot user and never commit real credentials. |
| Rehash safety | Most scripts are written to survive `.rehash` cleanly, re-applying settings and removing stale binds and timers. |
| Data files | Back up the `.db`, `.dat`, `.state`, and `mafia.sqlite3` files to preserve game progress and bot state. |
| Portability | `sysinfo.tcl` and `mem.tcl` rely on Linux `/proc`; other platforms show partial data. |

---

## Licenses

The original work here is released under the GNU General Public License version 3 or later (see `LICENSE`). Files from other authors keep their own headers and terms, listed in `THIRD-PARTY-NOTICES.md`.

| Component | License |
| --- | --- |
| Scanistry 5.0, Security Center (`scanistry-lite`, including its antivirus), Scanistry Web Shield | GNU GPL version 3 or later |
| KVIrc 5.2.6-2+hardened4 | GNU GPL version 2 or later, with the KVIrc OpenSSL exception. Debian packaging: GPL-2 |
| LiveWorld RPG | GNU GPL version 3 or later |
| Original Eggdrop scripts in `tcl/` (talkbot, guard, whocom, the `*help` scripts, the games, and others) | GNU GPL version 3 or later (each file carries a header) |
| Eggdrop stock scripts, `netbots`, `uno.tcl` | GNU GPL version 2 or later (original authors) |
| `StairsAndSlides.tcl` | GNU GPL version 3 (TCLScripts.NET) |
| `Duck_Hunt.tcl` and `duck_hunt/` | Creative Commons Attribution-NonCommercial-ShareAlike 3.0 (Menz Agitat). Non-commercial use only |
| `sentinel.tcl`, `nsf.tcl`, `nst.tcl`, `klined.tcl`, `bseen.tcl`, `spychan.tcl`, `BlackScrabble.tcl` | Other authors; see `THIRD-PARTY-NOTICES.md` |

Programs are provided without warranty. Scanistry and Web Shield download third-party block lists (URLhaus, HaGeZi, and optionally StevenBlack) at run time; these are not part of this repository and keep their own licenses. Game and product names such as Monopoly, Clue, RISK, The Game of LIFE, Battleship, Scrabble and Uno belong to their respective owners; the scripts here are unofficial and not affiliated with them.

Contact: seantmelon1971@gmail.com
