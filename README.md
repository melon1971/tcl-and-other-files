# Eggdrop Scripts, Scanistry and LiveWorld RPG

Three projects in one place:

- **[Eggdrop scripts](#eggdrop-scripts):** channel protection, lookups, help systems, an AI chat bot and 21 channel games for Eggdrop IRC bots. For Debian, with notes for FreeBSD.
- **[Scanistry 0.5-2](#scanistry):** network, antivirus, browser, password and system protection for Debian 13.
- **[LiveWorld RPG 1.0.43](#liveworld-rpg):** an offline, single-player fantasy RPG for Debian.

| Scanistry | LiveWorld RPG |
| --- | --- |
| ![Scanistry overview](pictures/scanistry-overview.png) | ![LiveWorld town](pictures/liveworld-town.png) |

## Manuals

| Manual | For |
| --- | --- |
| [Eggdrop script manuals](eggdrop/script%20manuals/README.md) | Commands and settings of every script |
| [Scanistry user guide](scanistry/docs/USER-GUIDE.md) | Scanistry, ScanistryShield and PW Mgr |
| [LiveWorld player's guide](LiveWorld-1.0.43/PLAYER-GUIDE.md) | How to play, classes, spells, gear, dungeons and raids |

## Folders

| Folder | Contents |
| --- | --- |
| `eggdrop/scripts/` | The Tcl scripts |
| `eggdrop/data/` | Settings and help files that some scripts need |
| `eggdrop/script manuals/` | One manual per script |
| `scanistry/` | Scanistry packages, source and guides |
| `LiveWorld-1.0.43/` | LiveWorld package, source and guides |
| `pictures/` | Screenshots, made with invented data |

---

## Eggdrop scripts

[Eggdrop](https://www.eggheads.org) is an IRC bot. These scripts add features to it and don't run by themselves.

### What you need

- **Eggdrop 1.9 or newer.** The steps below use 1.10.2.
- **Tcl 8.6.**
- For some scripts, one of these packages:

| What | Debian package | FreeBSD package | Needed by |
| --- | --- | --- | --- |
| Tcl TLS | `tcl-tls` | `tcltls` | `talkbot`, `linkcheck`, `whocom`, `convert` (live exchange rates) |
| Tcl SQLite | `libsqlite3-tcl` | `tcl-sqlite3` | `mafia`, `fishing` |
| Tcllib | `tcllib` | `tcllib` | `talkbot`, `talkbot_cost` (optional) |
| Certificates | `ca-certificates` | `ca_root_nss` | Scripts that use HTTPS |
| Unzip | `unzip` | `unzip` | `melons_poems` |
| PCI tools | `pciutils` | `pciutils` | `sysinfo` (optional, shows the graphics card) |

### 1. Install Eggdrop

Run the bot as an ordinary user, never as root. Only the package commands need root.

**Debian.** Debian 13's own `eggdrop` package is 1.8.4, which is too old for some of these scripts. Install the packages, then build Eggdrop:

```bash
sudo apt install build-essential tcl tcl-dev openssl libssl-dev wget
```

```bash
sudo apt install tcl-tls libsqlite3-tcl tcllib ca-certificates unzip pciutils
```

**FreeBSD.** Run this as root, then build Eggdrop as your ordinary user:

```bash
pkg install tcl86 tcltls tcl-sqlite3 tcllib ca_root_nss unzip pciutils wget
```

**Build it, on both systems:**

```bash
wget https://ftp.eggheads.org/pub/eggdrop/source/1.10/eggdrop-1.10.2.tar.gz
```

```bash
tar zxvf eggdrop-1.10.2.tar.gz
```

```bash
cd eggdrop-1.10.2
```

```bash
./configure
```

```bash
make config
```

```bash
make
```

```bash
make install
```

This installs the bot in `~/eggdrop`. For another folder, use `make install DEST=~/mybot`.

If `./configure` can't find Tcl on FreeBSD, run it like this:

```bash
./configure --with-tclinc=/usr/local/include/tcl8.6/tcl.h --with-tcllib=/usr/local/lib/libtcl86.so
```

FreeBSD also has a ready-made package, `pkg install eggdrop`. It puts scripts in `/usr/local/share/eggdrop/scripts`, where an ordinary user can't write. These scripts save their data next to that folder, so a build in your own folder works better.

### 2. Configure and start the bot

1. Go to the bot's folder and copy the sample settings:

   ```bash
   cd ~/eggdrop
   ```

   ```bash
   cp eggdrop-basic.conf mybot.conf
   ```

2. Open `mybot.conf` in a text editor and read it from top to bottom. Change at least these:

   | Setting | What to put there |
   | --- | --- |
   | `set nick`, `set altnick` | The bot's name, and a second choice |
   | `set admin` | How to reach you. People on IRC can see it. |
   | `set owner` | Your own IRC nick |
   | `server add` | Your network, such as `server add irc.example.net +6697`. The `+` means an encrypted connection. |
   | `set net-type` | Your network's type, from the list in the file |
   | `set userfile`, `set chanfile` | File names for this bot |

   Delete the `die` lines. They are there to stop people who haven't read the file.

3. Start the bot for the first time. `-m` creates its user file:

   ```bash
   ./eggdrop -m mybot.conf
   ```

4. In your IRC client, tell the bot that you are its owner, then choose a password. Use a new one that you don't use anywhere else.

   ```
   /msg MyBot hello
   /msg MyBot pass <new password>
   ```

5. Open the partyline, the bot's control room, with `/dcc chat MyBot`. Log in, then add your channel:

   ```
   .+chan #yourchannel
   .save
   ```

After the first time, start it without `-m`:

```bash
./eggdrop mybot.conf
```

| On the partyline | What it does |
| --- | --- |
| `.help` | Lists the commands |
| `.rehash` | Loads the settings and scripts again |
| `.restart` | Restarts the bot |
| `.die` | Stops the bot |

### 3. Start it again after a reboot

Run one of these in the bot's folder. The first uses `crontab` and works on Debian and FreeBSD. The second is for systems with systemd, such as Debian.

```bash
./scripts/autobotchk mybot.conf
```

```bash
./scripts/autobotchk mybot.conf -systemd
```

### 4. Add the scripts

1. In the folder with this README, copy the scripts and their data to the bot. **Keep `scripts` and `data` side by side.**

   ```bash
   cp -R eggdrop/scripts eggdrop/data ~/eggdrop/
   ```

   When you update later, copy only `scripts`, or you overwrite your settings in `data`. Changes you made inside a script are overwritten too, so note them first.

2. Read the script's [manual](eggdrop/script%20manuals/README.md) and change its settings. Replace example channels such as `#yourchannel` with your own.
3. Add a line for each script you want to the end of `mybot.conf`:

   ```tcl
   source scripts/masterhelp.tcl
   source scripts/blackjack.tcl
   ```

4. Type `.rehash` on the partyline.

**On FreeBSD:** `sysinfo.tcl` and part of `mem.tcl` read Linux's `/proc`, so they show less there. If a script reports a certificate error, change its certificate setting to `/usr/local/share/certs/ca-root-nss.crt`. The scripts were not tested on FreeBSD.

### What each script needs

"Nothing extra" means Eggdrop and Tcl are enough. Each name links to its manual.

#### Channel protection

| Script | What it does | Needs |
| --- | --- | --- |
| [antiflood](eggdrop/script%20manuals/antiflood.md) | Kicks and bans flooders | Bot must be op |
| [guard](eggdrop/script%20manuals/guard.md) | Bans people who are also in channels you list | Bot must be op |
| [restrict](eggdrop/script%20manuals/restrict.md) | Sets +R for a while after a kick | Bot must be op; a network with mode +R |
| [shitlist](eggdrop/script%20manuals/shitlist.md) | Bans listed hosts everywhere | Bot must be op |
| [textcheck](eggdrop/script%20manuals/textcheck.md) | Warns about scams and harmful commands | Nothing extra |
| [linkcheck](eggdrop/script%20manuals/linkcheck.md) | Checks links for malware and phishing | Tcl TLS, certificates; optional free abuse.ch key |
| [spychan](eggdrop/script%20manuals/spychan.md) | Shows events from other channels | Linked bots, if you use more than one |

#### Information and tools

| Script | What it does | Needs |
| --- | --- | --- |
| [talkbot, talkbot_cost](eggdrop/script%20manuals/talkbot.md) | AI chat, pictures and cost tracking | Tcl TLS, certificates, your own OpenAI API key (paid) |
| [whocom](eggdrop/script%20manuals/whocom.md) | Whois, domain and IP lookups | Tcl TLS, certificates |
| [convert](eggdrop/script%20manuals/convert.md) | Units and currencies | Tcl TLS 1.7.16 or newer, or `curl`, for live rates |
| [sysinfo](eggdrop/script%20manuals/sysinfo.md) | Shows the bot's computer | Linux; optional `pciutils` |
| [uptime](eggdrop/script%20manuals/uptime.md) | Shows the bot's uptime | Nothing extra |
| [bseen](eggdrop/script%20manuals/bseen.md) | When was someone last here? | Nothing extra |
| [melons_poems](eggdrop/script%20manuals/melons_poems.md) | Posts poems from Word files | `unzip` and your own `.docx` files |

#### Help and bot control

| Script | What it does | Needs |
| --- | --- | --- |
| [debhelp, buntuhelp, archhelp, susehelp, linuxhelp, bsdhelp, winhelp](eggdrop/script%20manuals/oshelp.md) | Help for operating systems | Its `_data.tcl` file (included) |
| [dalnet, sendnotice](eggdrop/script%20manuals/dalnet.md) | Help for DALnet's services | `data/dalnet/dalnet_help.db` (included) |
| [masterhelp](eggdrop/script%20manuals/masterhelp.md) | One help menu for everything | Nothing extra |
| [com](eggdrop/script%20manuals/com.md) | Restarts, reloads or stops the bot | Nothing extra |
| [nsf, nst](eggdrop/script%20manuals/nickserv.md) | Logs in to NickServ | The bot's own NickServ password |
| [mem](eggdrop/script%20manuals/mem.md) | Shows memory use | Linux for the full report |
| [datadir](eggdrop/script%20manuals/datadir.md) | Finds the `data` folder for the others | Loaded by the other scripts |
| [alltools](eggdrop/script%20manuals/alltools.md) | Helper commands from Eggdrop | Nothing extra |

#### Games

| Script | Game | Help command | Needs |
| --- | --- | --- | --- |
| [baseball](eggdrop/script%20manuals/baseball.md) | Baseball | `!baseballhelp` | Nothing extra |
| [battleship](eggdrop/script%20manuals/battleship.md) | Battleship | `!bshiphelp` | Nothing extra |
| [blackjack](eggdrop/script%20manuals/blackjack.md) | Blackjack | `!bjhelp` | Nothing extra |
| [BlackScrabble](eggdrop/script%20manuals/BlackScrabble.md) | Word game | `!scrabblehelp` | `data/scrabble/Scrabble.db`, a word list (included) |
| [bowling](eggdrop/script%20manuals/bowling.md) | Bowling | `!bowlhelp` | Nothing extra |
| [casino](eggdrop/script%20manuals/casino.md) | Slots and cards | `!casinohelp` | Nothing extra |
| [clue](eggdrop/script%20manuals/clue.md) | Clue / Cluedo | `!cluehelp` | Nothing extra |
| [cribbage](eggdrop/script%20manuals/cribbage.md) | Cribbage | `!cribhelp` | Nothing extra |
| [Duck_Hunt](eggdrop/script%20manuals/Duck_Hunt.md) | Duck hunting | `!duckhunthelp` | `scripts/duck_hunt/` and `Duck_Hunt.cfg` (included) |
| [fight](eggdrop/script%20manuals/fight.md) | Fighting | `!fighthelp` | Nothing extra |
| [fishing](eggdrop/script%20manuals/fishing.md) | Fishing | `!fishhelp` | Tcl SQLite |
| [golf](eggdrop/script%20manuals/golf.md) | Golf | `!golfhelp` | Nothing extra |
| [homerunsmash](eggdrop/script%20manuals/homerunsmash.md) | Home run contest | `!homerunhelp` | Nothing extra |
| [life](eggdrop/script%20manuals/life.md) | The Game of Life | `!lifehelp` | Nothing extra |
| [mafia](eggdrop/script%20manuals/mafia.md) | Crime game | `!mafiahelp` | Tcl SQLite and `Mafia.cfg` (included) |
| [mono](eggdrop/script%20manuals/mono.md) | Monopoly | `!monohelp` | Nothing extra |
| [openrpg](eggdrop/script%20manuals/openrpg.md) | Fantasy role-playing | `!openrpghelp` | Nothing extra |
| [poker](eggdrop/script%20manuals/poker.md) | Texas Hold'em | `!pokerhelp` | Nothing extra |
| [risk](eggdrop/script%20manuals/risk.md) | Risk | `!riskhelp` | Nothing extra |
| [StairsAndSlides](eggdrop/script%20manuals/StairsAndSlides.md) | Snakes and Ladders | `!stairshelp` | Nothing extra |
| [uno](eggdrop/script%20manuals/uno.md) | Uno | `!unocmds` | Nothing extra |

Load `linkcheck`, `textcheck` and `shitlist` in only one bot per channel, or every bot will answer.

**Never publish** your bot's `.conf`, `.user` or `.chan` files, `linkcheck.key`, or a script that has your password or API key in it.

---

## Scanistry

**Version 0.5-2, for Debian 13.** One program with one window. It protects the network, scans files, blocks bad websites, keeps passwords and checks the system.

| | |
| --- | --- |
| ![Network](pictures/scanistry-network.png) | ![Antivirus](pictures/scanistry-antivirus.png) |
| ![Security](pictures/scanistry-security.png) | ![System monitor](pictures/scanistry-system-monitor.png) |

More pictures: [firewall blocks](pictures/scanistry-firewall-blocks.png), [incidents](pictures/scanistry-network-incidents.png), [detection settings](pictures/scanistry-detection-settings.png), [detections](pictures/scanistry-antivirus-detections.png), [quarantine](pictures/scanistry-quarantine.png), [protection settings](pictures/scanistry-protection-settings.png), [exploits](pictures/scanistry-exploits.png), [updates](pictures/scanistry-updates.png), [reports](pictures/scanistry-reports.png), [settings](pictures/scanistry-settings.png) and [help](pictures/scanistry-help.png).

Debian 12, Ubuntu 24.04 or newer and Linux Mint 22 have the packages it needs, but it is not tested there. Ubuntu 22.04 and Linux Mint 21 are too old.

### What gets installed

These three packages are in `scanistry/debs/`:

| Package | Contents |
| --- | --- |
| `scanistry` | The window, the network and antivirus services, the command-line tools, and **PW Mgr 1.4.6**, the password manager |
| `scanistry-web-shield` | **ScanistryShield 3.8.7**, the browser extension |
| `scanistry-lite` | Empty. It replaces the older package of that name. |

`apt` adds what they need from Debian:

| Packages | Used for |
| --- | --- |
| `python3` (3.11 or newer), `python3-pyqt6` | The program and its window |
| `nftables`, `iproute2`, `suricata` | Firewall and network detection |
| `clamav`, `clamav-daemon`, `clamav-freshclam` (1.0 or newer), `python3-yara` | Virus scanning |
| `libsodium23` | Encryption in PW Mgr |
| `apparmor`, `polkitd`, `pkexec` | Protection of its services, and asking for your password |
| `systemd`, `procps`, `logrotate`, `passwd`, `adduser`, `apt`, `ca-certificates`, `debian-archive-keyring`, `xdg-utils` | Ordinary system tools, usually installed already |

`apt` normally adds these recommended ones too. Scanistry works without them, but the feature is missing:

| Packages | Used for |
| --- | --- |
| `suricata-update` | Newer detection rules for the network |
| `tshark`, `bubblewrap`, `tcpdump` | The Live Traffic page, and recording traffic |
| `lynis`, `rkhunter`, `aide`, `aide-common`, `debsecan` | System checks and known security holes |
| `clamdscan`, `upx-ucl` | ClamAV's scan command, and unpacking compressed programs |
| `libnss3` | Bringing passwords from Firefox into PW Mgr |
| `wamerican`, `publicsuffix` | Random-word passphrases, and matching logins to the right website |
| `ufw` | A simple firewall that Scanistry can work with |
| `needrestart`, `libpam-tmpdir` | Restarts updated services, and gives each user a private temporary folder |

Training your own detection models needs more packages, such as `python3-numpy`. The [user guide](scanistry/docs/USER-GUIDE.md) explains it.

### Install

The packages are not signed. Check them first, then install all three together:

```bash
cd scanistry
```

```bash
sha256sum -c SHA256SUMS
```

```bash
sudo apt install ./debs/*.deb
```

Log out and in again once. Then check that it works:

```bash
systemctl status scanistry-lite scanistry-av --no-pager
```

```bash
sudo scanistry-admin selftest
```

### Run Scanistry

Open **Scanistry** from the applications menu, or type `scanistry`. The protection runs in the background, also when the window is closed. A panel icon starts when you log in.

| Command | What it does |
| --- | --- |
| `scanistry` | Opens the window |
| `scanistry-av` | Scans files |
| `sudo scanistry-admin` | Network commands |
| `sudo scanistry-av-admin` | Antivirus commands |
| `scanistry-pw-mgr` | Opens PW Mgr |
| `scanistry-pw-mgr-cli` | Password commands |

### Run ScanistryShield

![ScanistryShield in the Browser tab](pictures/scanistry-browser-shield.png)

ScanistryShield blocks malware, phishing, trackers and risky downloads. It needs Firefox 140 or newer, or a Chromium-based browser 121 or newer.

- **Firefox from Debian:** restart Firefox. The extension loads by itself.
- **Chrome, Brave or Edge:**
  1. Open `chrome://extensions`.
  2. Switch on **Developer mode**.
  3. Click **Load unpacked** and choose `/usr/share/scanistry-web-shield/chrome`.
  4. Load it again after each upgrade.

Click its toolbar icon to see what it blocked, or to switch it off for one site. The gear opens the settings.

### Run PW Mgr

![PW Mgr](pictures/scanistry-password-manager.png)

PW Mgr keeps your passwords in an encrypted file on your own computer. It is part of the `scanistry` package.

1. In Scanistry, open **Browser > Passwords**, or type `scanistry-pw-mgr`.
2. The first time, choose **Create a new vault…** and a long master password. **Nobody can recover it if you forget it.**
3. To bring in saved passwords, choose **Import** and pick Firefox or a file.
4. To fill in a login, open the sign-in page, click ScanistryShield's icon, then **Fill**.
5. When you sign in with a new password, PW Mgr offers to save it.

The vault locks after 5 minutes without use. It is saved as `~/.local/share/scanistry-pw-mgr/vault.scpw`, with three encrypted backups beside it. Copy it to another disk now and then.

### Remove

```bash
sudo apt remove scanistry scanistry-web-shield scanistry-lite
```

Your settings, quarantine and password vault stay.

### Limits

No scanner catches everything. In the project's own test on 20 December 2026 (version 0.4-16), Scanistry's own checks caught 80 of 100 malware samples, or 93 of 100 with the abuse.ch list.

---

## LiveWorld RPG

**Version 1.0.43.** Twenty zones and forty towns, shared with more than 600 computer-controlled adventurers. You need no internet connection to play.

| | |
| --- | --- |
| ![Choosing a class](pictures/liveworld-choose-class.png) | ![Bag and gear](pictures/liveworld-bag.png) |
| ![Dungeon](pictures/liveworld-dungeon.png) | ![Raid](pictures/liveworld-raid.png) |

More pictures: [a fight](pictures/liveworld-fight.png), [battleground](pictures/liveworld-battleground.png), [map](pictures/liveworld-map.png), [spells](pictures/liveworld-spells.png), [stats](pictures/liveworld-stats.png) and [choosing a dungeon](pictures/liveworld-dungeon-choice.png).

- Levels 1 to 100, and 12 classes with tank, healer and damage roles
- Dungeons and raids with computer-controlled party members
- Battlegrounds: Duel, Team Deathmatch, Capture the Flag and Domination
- Gathering, crafting, fishing, jewelry, mounts, pets and a market

### What gets installed

The game is one package. `apt` adds what it needs: `python3` (3.8 or newer), `python3-pygame` (2.0 or newer) and `python3-numpy`. It also recommends `x11-utils`.

### Install and play

```bash
cd LiveWorld-1.0.43
```

```bash
sha256sum -c SHA256SUMS-1.0.43.txt
```

```bash
sudo apt install ./liveworld-rpg_1.0.43_all.deb
```

Open it from the applications menu, or type `liveworld-rpg`. Press F1 in the game for help.

The [player's guide](LiveWorld-1.0.43/PLAYER-GUIDE.md) explains everything: how to play, classes, spells, gear, dungeons, raids and crafting. `LiveWorld-RPG-Guide.docx` is an older manual, written for version 1.0.41.

To remove it:

```bash
sudo apt remove liveworld-rpg
```

---

## Licences

The original work here is under the GNU General Public License, version 3 or later. See [LICENSE](LICENSE). Files by other people are listed in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

| Component | Licence |
| --- | --- |
| Scanistry, ScanistryShield, PW Mgr | GPL-3.0-or-later |
| LiveWorld RPG | GPL-3.0-or-later |
| Eggdrop scripts with a GPL-3.0-or-later header | GPL-3.0-or-later |
| `uno.tcl` (Mark A. Day, James Lu), `alltools.tcl` (Eggheads Development Team) | GPL-2.0-or-later |
| `Duck_Hunt.tcl` and `duck_hunt/` (Menz Agitat) | CC BY-NC-SA 3.0, non-commercial use only |
| `StairsAndSlides.tcl` (TCLScripts.NET) | GPL-3.0 |
| `bseen.tcl` (Bass), `spychan.tcl` (MeTroiD), `BlackScrabble.tcl` (TCLScripts.NET), `linkcheck.tcl` and `textcheck.tcl` (forked from r1ck of DALnet) | No confirmed licence; see the notices |
| `Scrabble.db`, the word list (SCOWL, Kevin Atkinson and others) | Free to share with its [notice](eggdrop/data/scrabble/WORDLIST-LICENCE.txt) |

Everything here comes without warranty. The games are unofficial. Names such as Monopoly, Clue, Risk, The Game of Life, Battleship, Scrabble and Uno belong to their owners.
