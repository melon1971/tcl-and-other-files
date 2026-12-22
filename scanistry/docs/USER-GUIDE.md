# Scanistry: the guide (install, use, commands, questions)

The one guide for Scanistry. Each release folder's README.md says only what is new in that version, how to install it
and how it was tested; the steps and commands are here. Every change is in
RELEASE-NOTES.txt. When something goes wrong, and for every setting, backups, packages, keys and virtual machines, see
Scanistry-Troubleshooting-Guide.docx in this folder. (The installed package also carries its own manuals in /usr/share/doc/scanistry; they come and go
with the package.)

## 1. Install

Check the files first, then install all three packages together:

```bash
cd ~/scanistry   # the folder with this download
```

```bash
sha256sum -c SHA256SUMS
```

```bash
sudo apt install ./debs/*.deb
```

Then:

1. **Restart Firefox.** Debian's Firefox picks up the new ScanistryShield when it starts.
2. **Log out and back in, once.** This is only needed if this is the first install for your account: it
   gives you the `scanistry-lite-view` and `scanistry-av-view` groups, which let the window read the status.
   Until then the window starts itself through `sg`, so it works anyway.
3. **Check it is running:**

```bash
systemctl status scanistry-lite scanistry-av --no-pager
```

```bash
sudo scanistry-admin selftest
```

**Chrome, Brave or Edge.** Open `chrome://extensions`, switch on **Developer mode**, click **Load
unpacked** and choose `/usr/share/scanistry-web-shield/chrome`. Load it again after each upgrade.

### Remove

```bash
sudo apt remove scanistry-web-shield
```

```bash
sudo apt remove scanistry
```

`remove` keeps the settings, quarantine and vault. Your password vault is in your home folder
(`~/.local/share/scanistry-pw-mgr/vault.scpw`); no package removal touches it.

---

## 2. How to use it

### The window

Open **Scanistry** from the applications menu, or click its panel icon. The tabs are
Overview, Network, Security, Exploits, Antivirus, Updates, System, Browser, Reports, Logs, Settings and Help.

- **Overview:** the state of every part at a glance, and what needs your attention.
- **Network:**
  - Incidents and Alerts, each with **Explain**, **Fix** and **Resolve**.
  - Blocks, and trusted networks.
  - The switch between detect-only and blocking.
- **Antivirus:**
  - Scan a folder, a quick scan, or a full scan.
  - Detections, and Quarantine (restore or delete). If the folder a file was in is gone, Restore offers another place.
  - Real-time protection.
  - Training: newer machine-learning models, see "Train the models" below.
- **Browser:**
  - ScanistryShield's state.
  - PW Mgr: unlock the vault, add or edit logins, copy a password (cleared from the clipboard after 15
    seconds by default).
- **Updates / System / Logs:**
  - Debian updates, debsecan, Lynis, rkhunter and AIDE.
  - Open ports, and what happened on the computer in plain words.
- **Reports:** a full or short report, now or on a schedule.

Changes that weaken protection ask for your password again, then not for the next 5 minutes; stopping protection always
asks. Read-only views never do.

### Train the models (Antivirus > Training)

Scanistry comes with two machine-learning models, one for Linux programs and scripts and one for Windows programs. This
page makes newer ones on your own computer.

1. Tick Linux, Windows, both, or neither (then nothing is trained).
2. Press **Update training**. It goes on in the background at the lowest priority, also with the window closed, until you
   log out. The page shows how far it is; **Stop** keeps what was collected.
3. When a new model does better than the one in use, **Use the new models** appears. It asks for your password. The
   scanner uses the new model within an hour.

| | Linux programs and scripts | Windows programs |
|---|---|---|
| Learns from | New malware from abuse.ch, and this computer's own programs as the clean side | EMBER2024: measurements of 2.9 million programs |
| Needs | Your own free abuse.ch key (saved on this page), `qemu-system-x86`, `qemu-utils`, `genisoimage`, `bubblewrap` | `python3-numpy`, `gcc`, about 32 GB of disk |
| Takes | Some hours the first time | 10 to 15 minutes, plus 23 GB of download the first time |

- Linux malware is never run. It is downloaded and measured inside a throwaway virtual machine without any log-in, which
  reaches only Debian's and abuse.ch's servers; only numbers come back.
- What was learnt is kept in `~/.local/share/scanistry/training`, whatever version of Scanistry is installed. Without
  "Download new training data" it trains from what is kept.
- "Nothing new to learn" means the model in use already knows all of the data. EMBER2024 changes only when its makers
  publish more.
- **Back to the models that came with Scanistry** undoes it. An update of Scanistry keeps your model unless it brings a
  newer one.
- Building the package on the same computer takes the newest better models by itself.

**Before you reinstall the system** (0.5): a reinstall that formats the disk erases all of this. Press **Back up
training…** on the page and save the file on a USB stick or another drive; it is a few MB. After the reinstall, install
Scanistry, press **Restore training…**, choose the file, and press **Use the new models** if that button appears. Then
save your abuse.ch key again: it is never in the backup. The 22 GB of EMBER2024 are not in it either; Scanistry downloads
them again when you train the Windows model, or copy their folder yourself and choose it with **Folder with the EMBER2024
files…**. Restoring only adds to what is there. Your vault, settings and documents need a backup of their own.

### PW Mgr and the browser

1. **Unlock** the vault in the window (Browser tab, or the padlock icon in the panel).
2. **Fill a login.** On a sign-in page, click ScanistryShield's icon, then **Fill**. PW Mgr asks before
   each fill. If "type the master password for each fill" is on, the question needs the master password.
3. **Save a login.** When you sign in with a new password, PW Mgr offers to save it. Pressing Enter never
   approves: click the button.
4. **Lock it.** The vault locks by itself when you are idle, when the screen locks and before sleep, or
   use **Lock** in the panel menu.

### ScanistryShield

Click its toolbar icon for the popup: what was blocked on this page, and a switch per site. The gear opens
the settings, where you choose lists, update them now, and set the firewall and download rules.

---

## 3. Commands

The everyday ones. **Every** command and setting, with its values and defaults, is in
`Scanistry-Commands-and-Settings.docx` in this folder.

### Open the window

| Command | What it does |
|---|---|
| `scanistry` | Open the window (and panel icon) |
| `scanistry --av` / `--web` / `--network` / `--logs` … | Open on that tab (`overview network security exploits antivirus updates system browser reports logs settings`) |
| `scanistry --scan FILE…` | Open the window and scan these files |
| `scanistry --tray` | Panel icon only |
| `scanistry-pw-mgr` | Open PW Mgr on its own (`--hidden` to start in the panel) |

### Scan files (no sudo needed)

| Command | What it does |
|---|---|
| `scanistry-av ~/Downloads` | Scan a file or folder |
| `scanistry-av --quick` | Downloads, Desktop, Documents, autostart and /tmp |
| `scanistry-av --extensions` | Check your browser extensions |
| `scanistry-av --all PATH` | List clean files too |
| `scanistry-av --exclude DIR PATH` | Skip a folder (repeatable) |
| `scanistry-av --json PATH` | Results as JSON |

### Network: `sudo scanistry-admin …`

| Command | What it does |
|---|---|
| `status` / `selftest` | State of the service; check that everything works |
| `start` / `stop` / `restart` / `reload` | Control the service |
| `block IP [SECONDS]` / `unblock IP` | Block or unblock an address |
| `trust CIDR` / `untrust CIDR` | Never block a network (e.g. `192.168.0.0/24`) |
| `check ADDRESS\|NAME\|URL` | Is this address, name or web address blocked or on a threat list? |
| `ports` / `connections` | Open ports; current connections |
| `update-rules` / `update-feeds` | Update Suricata rules / block lists now |
| `ufw status\|on\|off` | Debian's firewall (ufw) |
| `ufw-port allow\|limit\|remove PORT[/tcp\|/udp]` | Open or close a port in ufw |
| `ufw-ssh status\|allow\|limit\|remove [PORT]` | SSH in ufw |
| `network-cutoff status\|on\|off` | Cut all network traffic in an emergency |
| `website list` / `website block\|unblock NAME` | Block a web site for the whole computer |
| `audit debsecan\|lynis\|rkhunter\|aide\|all` | Run a security audit |
| `audit aide-baseline` | Record a new AIDE baseline after a known change |
| `audit install-tools` | Install the missing audit programs |
| `updates check\|security\|all` | Check for or install Debian updates |
| `updates auto-on\|auto-off` | Automatic security updates |
| `updates schedule 12h\|daily\|weekly\|off` | How often to check |
| `fixes check\|on\|off` | Security fixes for programs |
| `kernel-hardening status\|on\|off` | Kernel hardening settings |
| `capture start CONNECTION\|any SECONDS headers\|full` | Record traffic for a while |
| `capture list\|stop` / `capture export\|delete NAME` | Manage recordings |
| `logs NAME` | Show a log in plain words |
| `incident-action ID explain\|fix\|resolve` | Act on an incident |
| `delete-incident ID…` / `delete-alert ID…` | Delete incidents or alerts |
| `clear-incidents` / `clear-alerts` | Delete all incidents or alerts |
| `service UNIT start\|stop\|restart\|enable\|disable` | Control one Scanistry service |
| `suricata-check` / `suricata-repair` | Check or repair Suricata |

### Antivirus: `sudo scanistry-av-admin …`

| Command | What it does |
|---|---|
| `status` / `selftest` / `checkup` | State; self-check; full health check |
| `update` | Update ClamAV signatures now |
| `scan-start quick\|full\|PATH…` / `scan-stop` | Start or stop a system scan |
| `quarantine PATH…` | Move files into quarantine |
| `restore QID [PATH]` | Restore a quarantined file (asks for your password) |
| `delete-quarantine QID…` / `clear-quarantine` | Delete from quarantine (cannot be undone) |
| `rescan-quarantine QID` | Scan a quarantined file again |
| `detection-action ID explain\|looked\|solve` | Act on a detection |
| `delete-detection ID…` / `clear-detections` | Remove detections from the list |
| `allow SHA256 [NOTE]` / `unallow SHA256` | Mark a file as safe, or take that back |
| `block-hash SHA256 [NAME]` / `block-file PATH [NAME]` | Always treat a file as malware |
| `ignore-sig NAME` / `unignore-sig NAME` | Ignore a signature that gives false alarms |
| `watch-add PATH` / `exclude-add PATH` (and `-remove`) | Folders watched in real time / never scanned |
| `block-extension ID [NAME]` / `unblock-extension ID` | Block a browser extension |
| `reputation-lookup SHA256` / `vt-lookup ID\|QID\|SHA256` | Look a file up online (VirusTotal needs a key) |
| `vt-set-key` / `vt-clear-key` | Set the VirusTotal key (it is read from standard input) |
| `rollback-status` / `rollback-restore ID` | Files kept from ransomware-like changes |
| `process-continue ID` / `process-end ID` | Let a held process go on, or end it |
| `apparmor status\|enforce\|complain` | AppArmor profiles of the AV services |
| `security-updates check\|install` | Debian security updates |
| `email-status` / `email-test` | Alert e-mail |
| `model-status` / `model-use < FILE` | The machine-learning models in use; put a trained one in place |
| `model-shipped linux\|windows\|both` | Back to the models that came with Scanistry |

### Training: `scanistry-av-train …` (no sudo)

| Command | What it does |
|---|---|
| `status` | Models in use, new ones waiting, what is kept, the last training |
| `start --linux --windows` | Train one or both in the background (`run`: in this terminal) |
| `start … --no-download` | Train from what is kept; `--again`: also when there is nothing new |
| `stop` | Stop; what was collected is kept |
| `folder FOLDER` | Where the EMBER2024 ZIP files are |
| `backup FILE` | Save the measurements and the models in one file, for a reinstall (`--replace`: over an older one) |
| `restore FILE` | Add what is in such a file to what is here |

### Passwords: `scanistry-pw-mgr-cli …` (no sudo)

`VAULT` is usually `~/.local/share/scanistry-pw-mgr/vault.scpw`.

| Command | What it does |
|---|---|
| `generate [-L 24] [-w 6] [--no-symbols]` | Print a random password, or a passphrase with `-w` |
| `ls VAULT` | List entries |
| `show VAULT ENTRY [--reveal]` | Show one entry (`--reveal` shows the password) |
| `add VAULT TITLE -u USER --url URL [-g]` | Add an entry (`-g` generates the password) |
| `rm VAULT ENTRY` | Delete an entry |
| `totp VAULT ENTRY` | Current two-factor code |
| `import VAULT --firefox` / `--csv FILE` | Import from Firefox or a CSV file |
| `breach-check VAULT` | Check the passwords against known breaches (sends 5 hash characters each) |
| `passwd VAULT` | Change the master password or key file |
| `check VAULT` / `info VAULT` | Check the vault and backups open; show format and backups |
| `copy VAULT DEST` | Encrypted copy for a backup drive |
| `lock` | Lock the running PW Mgr window |

### Services and logs

```bash
systemctl list-units 'scanistry*' --no-pager
```

```bash
journalctl -u scanistry-lite -u scanistry-av --since today --no-pager
```

## 4. Questions and answers

Merged from Scanistry-Questions-and-Answers.docx (10 December 2026), updated for 1.0.16, 0.2-14 and 0.4-17 (20 December 2026). Web Shield is called ScanistryShield since 0.4-15.

### The window (0.2-14, updated for 0.4-17)

**What opens first?** The Security Overview: six cards and a list of what needs you, worst first. Click a card or an
Open button to go to its page. Red is critical, amber outstanding, green healthy, blue information.

**How often does it refresh?** Every 2 seconds, only while the window is open; Settings > Dashboard offers 1, 2, 5 or
10 seconds. It reads status files and never needs your password to look; changes ask for it.

**Can I refresh a page myself?** Yes (0.4-17): press **Refresh this page** at the bottom of the sidebar, or F5 or
Ctrl+R. It reads the page in front again at once, whichever page it is.

**How long does the window stay unlocked?** 5 minutes without use, then it locks. After the password for a change
that weakens protection, such changes do not ask again for 5 minutes; stopping protection always asks.

**Can I clear the logs?** Yes (0.4-17): in Logs, every log has **Clear** (hides what was there up to now, so only new
lines show), **Clear all logs**, and **Show everything again**. Scanistry remembers it between starts. It does not
delete the system's own log: the records of logins and blocks stay, as evidence if something ever happens.

**How do I make a report?** Reports > Generate: choose the kind and the time (day, week, month or your own dates),
then Preview, Print or Export (PDF, HTML, CSV, TXT, JSON). Reports > Schedule makes one daily, weekly or monthly.
"Hide addresses and names" is on by default. Old reports are under Reports > Schedule > Earlier reports, in your own account only: open or delete the selected
ones, or **Delete all** (0.4-17; it asks first, and copies you exported elsewhere stay).

**How often are updates looked for?** Updates > Update checks: every 12 hours (as Scanistry 5), once a day (the
default), once a week, or only when you press Look now; and whether Debian's backports are included. Press Apply.
Looking never installs: updates are installed only by your button, or by automatic security updates if you switch
them on.

**Which settings mark the kernel as tainted?** Three on Antivirus > Protection Settings, while real-time protection and
"Check a program with ClamAV before it starts" are on: **Do that check in the kernel (BPF-LSM)** when you switch it off,
and **Keep an unknown program waiting…** or **Only programs I allow** when you switch one on. The mark (X) is harmless and
stays until you restart. `cat /proc/sys/kernel/tainted` shows it: 0 is not tainted, 65536 is this mark alone. Help >
Antivirus says the same (0.4-39).

**Where is the help?** The Help tab: getting started, each section, ScanistryShield, passwords, reports, every command and
what is new.

**Where are the e-mail alerts set?** Antivirus > E-mail Alerts (0.4-13): address, server, password, Send a test.

### Browser and passwords

#### Can PW Mgr open when Firefox opens, and take the master password for all saved passwords?

Yes, from version 1.0.15. When Firefox or Chrome starts, PW Mgr opens and asks for its master password. (With a brand-new Firefox profile, this starts with the second launch.) Type it once, and the logins in PW Mgr are ready for the browser. You can switch this off in PW Mgr and in ScanistryShield.

No add-on can type into Firefox's own Primary Password box; Firefox does not allow it. So the logins have to move into PW Mgr first.

#### Is there a way to move Firefox's passwords into PW Mgr?

Open PW Mgr and unlock it.

Press Import from Firefox or a file and pick your Firefox profile.

Check a few logins in PW Mgr.

In Firefox, delete the saved passwords and turn off "Ask to save passwords".

Importing from the current Firefox did not work before 1.0.15. It does now. Nothing is deleted from Firefox for you.

#### Will it still ask for the password after that?

Yes, in two cases. It locks after 5 minutes without use, and it asks for the master password before each fill. Asking at each fill stops a script or an AI agent that controls your mouse. If you want only one password per session, turn off "Type the master password to allow each fill" in PW Mgr's settings and raise the idle time. That is easier but less safe.

#### How do I sandbox the browser?

Firefox already runs web pages in its own sandbox, so keep using Debian's Firefox for everyday browsing. An outer sandbox adds a second wall, but it has a price: a Firefox from Flatpak cannot start programs outside its box without extra set-up, so ScanistryShield's link and PW Mgr would stop working in it.

The best of both: keep your normal Firefox, and add a second, boxed Firefox for risky sites.

sudo apt install flatpak

flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo

flatpak install flathub org.mozilla.firefox

flatpak run org.mozilla.firefox

Firejail is the other choice (sudo apt install firejail, then firejail --private firefox for a throwaway session). It needs a helper that runs as root, so Flatpak is the safer pick.

#### How do I set up a vault, and keep it safe?

(From the old "Scanistry Notes and Fixes", 10 December 2026, checked against PW Mgr 1.4.3.) "Vault does not exist" means
none has been made yet, not that one was lost. Open PW Mgr, click **Create a new vault…** and keep the suggested place,
`~/.local/share/scanistry-pw-mgr/vault.scpw`, which PW Mgr opens every time. Pick a long master password (seven or more
random words); nothing can recover a forgotten one. A key file is optional: with one, you need both the password and
the file, so keep a copy of the file on a USB stick.

PW Mgr keeps three encrypted backups by itself (`vault.scpw.bak1` to `.bak3`), but in the same folder, so now and then
copy `vault.scpw` (and the key file, kept apart) to a USB stick. Lock the vault when you are not using it: a program
running as you could read it while it is unlocked.

### Quantum computers and AI

#### Is it quantum-proof?

The vault is as ready as today's knowledge allows. It uses 256-bit keys (XChaCha20-Poly1305) and Argon2id, with none of the public-key methods that quantum computers are expected to break. The weak point is the master password: use six or more random words. Downloads use your system's OpenSSL 3.5, which can already use quantum-safe key exchange when the other side supports it.

#### Is it AI-proof?

Nothing is. What is in place: since 1.0.16-11 Scanistry has no AI of its own, so there is none to trick. An AI agent controlling your mouse cannot fill a password or turn off protection without typing your password.

### ClamAV 1.4.7

#### Why does the ClamAV update say "Waiting for Debian"?

I told you to install 1.4.7, and that was wrong: it needs a newer system library than Debian 13 has. Nothing on your PC was changed. Debian lists 1.4.6 as affected and plans to fix it through its normal updates.

1.4.7 fixes ten ClamAV holes that Debian 13's 1.4.6 still has. What Scanistry does about them:

- Six of them are in readers that Scanistry switches off until a fixed ClamAV is installed: Windows help files (.chm: CVE-2026-76421, -76414), InstallShield installers (-76416), macOS XAR archives (-76516), programs packed with Yoda's Crypter (-76415) and the phishing-link check in e-mail (-76411). Those files are still checked as a whole.
- Three stay on, because they are needed: the Office file reader (-76417, -76515) and the UPX unpacker (-76430). Scanistry limits what they can do: the scanner runs in a locked-down sandbox (no network, no extra rights, read-only view of your files), and a file that crashes it twice is reported as suspicious and not scanned again.
- The last one (-76422) needs debug logging, which Scanistry never turns on.

Scanistry checks every day and installs a fixed ClamAV by itself as soon as Debian 13 can take one. You do not have to do anything, and do not install 1.4.7 by hand.

### Sources

ClamAV releases: blog.clamav.net/2026

ClamAV holes in Debian: CVE-2026-76421 and CVE-2026-76414

Flatpak Firefox and password managers: Mozilla bug 1621763

Quantum and 256-bit keys: NIST presentation, 2024

Attacks on password add-ons: CERT/CC VU#516608

