# Scanistry: user guide

For 0.5-15, 24 December 2026: how to install it and use it every day, and answers to questions.

- Every command: `Scanistry-Commands.docx`, and the manual pages, such as `man scanistry-admin`.
- When something goes wrong, and what every setting does: `Scanistry-Troubleshooting-Guide.docx`.

## 1. Install or upgrade

```bash
cd scanistry
```

```bash
sha256sum -c SHA256SUMS
```

```bash
sudo apt install ./debs/*.deb
```

Install all three files in one command. Then:

1. **Restart Firefox**, so that it takes the new ScanistryShield.
2. **Log out and in again**, only after the very first install.
3. **Look whether it works:**

```bash
sudo scanistry-admin selftest
```

```bash
sudo scanistry-av-admin selftest
```

**Chrome, Brave or Edge:** open `chrome://extensions`, switch on **Developer mode**, click **Load unpacked** and choose
`/usr/share/scanistry-web-shield/chrome`. Do it again after each upgrade.

**Remove:** `sudo apt remove scanistry scanistry-web-shield` keeps the settings and the quarantine; `purge` deletes them.
Your password vault is in your home folder, and no removal touches it.

## 2. The window

Open **Scanistry** from the menu or click its icon in the panel.

| Page | What is there |
|---|---|
| Overview | The state of every part, and what needs you, worst first |
| Network | Incidents and alerts (**Explain**, **Fix**, **Resolve**), blocks, firewall, web sites, live traffic |
| Security, Exploits | Advice for this computer with the commands; known holes in installed programs |
| Antivirus | Scans, detections, quarantine, protection settings, training, e-mail alerts |
| Updates | Debian's updates, and how often to look for them |
| System | Services, open ports, changed files, rootkit check |
| Browser | ScanistryShield and the passwords |
| Reports, Logs | Reports now or on a schedule; what happened, in plain words |
| Settings, Help | Settings of every part; the guide inside the program |

- Red is critical, amber needs a look, green is healthy, blue is information.
- **The icon in the panel** is blue while everything is fine, orange when something needs a look, and red when something is
  critical or a virus was found. Hold the mouse over it to read why. It looks every 30 seconds. A virus in quarantine turns
  the icon orange after **Explain** and blue after **Mark solved** (Antivirus > Detections).
- The window locks after 5 minutes without use. Looking never needs a password; changes do. After the password for a
  change that weakens protection, such changes do not ask again for 5 minutes. Stopping protection always asks.
- **Double-click a row** for an explanation: what it is, whether it needs you, and what you can do. It changes nothing.
- **F5** reads the page again.
- **Clear** in Logs only hides older lines. The system's own log is never deleted.

## 3. Passwords and the browser

1. **Make a vault:** open PW Mgr, click **Create a new vault…** and keep the suggested place. Take a long master password,
   seven or more random words: nobody can recover a forgotten one.
2. **Unlock** it when the browser starts, or with the padlock in the panel.
3. **Fill a login:** on a sign-in page, click ScanistryShield's icon, then **Fill**. PW Mgr asks for the master password
   each time, so that no script or AI agent with your mouse can do it.
4. **Save a login:** sign in as usual; PW Mgr offers to save it. Click the button; Enter never approves.
5. **It locks by itself** after 5 minutes without use, when the screen locks and before the computer sleeps.

**From Firefox to PW Mgr:** in PW Mgr, **Import from Firefox or a file**. Check a few logins, then delete them in Firefox
and switch off "Ask to save passwords" there.

**Back up the vault:** PW Mgr keeps three encrypted copies, but in the same folder. Now and then copy
`~/.local/share/scanistry-pw-mgr/vault.scpw` to a USB stick, and a key file, if you use one, to another.

**ScanistryShield:** its icon shows what was blocked on this page and has a switch for this site. The gear opens its
settings.

## 4. Train the models (Antivirus > Training)

Scanistry has one model for Linux programs and scripts and one for Windows programs. This page makes newer ones.

1. Tick Linux, Windows or both, and press **Update training**. It goes on in the background until you log out.
2. When a new model does better, **Use the new models** appears.
3. **Back to the models that came with Scanistry** undoes it.

| | Linux | Windows |
|---|---|---|
| Learns from | New malware from abuse.ch, and this computer's programs as the clean side | EMBER2024: measurements of 2.9 million programs |
| Needs | Your free abuse.ch key, `qemu-system-x86`, `qemu-utils`, `genisoimage`, `bubblewrap` | `python3-numpy`, `gcc`, about 32 GB of disk |
| Takes | Some hours the first time | 10 to 15 minutes, and 23 GB of download the first time |

Malware is never run. It is measured in a throwaway virtual machine that reaches only Debian and abuse.ch.

**Before you reinstall the system:** press **Back up training…** and save the file on a USB stick. Afterwards press
**Restore training…**, then save your abuse.ch key again: it is never in the file. Your vault, settings and documents need
a backup of their own.

## 5. Questions and answers

**A program I just made or downloaded says "Operation not permitted".** It is refused once while it is checked. Start it
again a second later. Programs on a USB stick are checked again each time it is plugged in.

**Which settings mark the kernel as tainted?** Three under Antivirus > Protection Settings: "Do that check in the kernel"
when you switch it off, "Keep an unknown program waiting" and "Only programs I allow" when you switch them on. The mark is
harmless and stays until you restart. `cat /proc/sys/kernel/tainted`: 0 is not tainted, 65536 is this mark alone.

**How much memory does it use?** About 2.1 GB here with everything on. More than half are ClamAV's signatures; Suricata
takes about 0.6 GB while it blocks network attacks (inline).

**Do updates install themselves?** Only security updates, and only if you switch that on under Updates.

**Is port 22 open?** No. Scanistry never opens an SSH port. If you need it: `sudo scanistry-admin ufw-ssh allow 22`.

**I use Quad9 in the router. Is that enough?** Yes, for everything that asks the router. Firefox can go past it: in its
settings under Privacy & Security, DNS over HTTPS, choose Off, or Max Protection with
`https://dns.quad9.net/dns-query`.

**Can I put the browser in a box?** Firefox has its own sandbox. For risky sites, add a second Firefox from Flatpak and
keep Debian's for every day: in the Flatpak one, ScanistryShield's link to PW Mgr does not work.

**Do I need uBlock Origin, Lynis, USBGuard or Wazuh?** No. ScanistryShield reads EasyList, EasyPrivacy, Peter Lowe's list
and URLhaus, and two blockers overlap. USBGuard is worth it only if strangers can reach the computer.

**Which keys are worth having?** abuse.ch (free): it adds the hourly list of known malware, the biggest single gain.
VirusTotal and SecuriteInfo are optional. Everything works without keys.

**Why does ClamAV's update say "Waiting for Debian"?** The corrected 1.4.7 needs a newer library than Debian 13 has.
Scanistry keeps the risky readers off and installs a corrected version by itself. Do not install 1.4.7 by hand.

**Is it as good as a paid suite?** Not proven. It caught 80 of 100 new samples with its own checks and 93 with abuse.ch's
list, with no false alarm in 2,000 clean files. Paid suites are tested on far more samples.

**Is it safe against quantum computers and AI?** The vault uses 256-bit keys and no public-key methods, which is as ready as
today's knowledge allows; the weak point is the master password. There is no AI in Scanistry that could be tricked, and
an AI agent with your mouse cannot fill a password or switch protection off without your password.

**Does Scanistry encrypt my disk?** No. Without disk encryption, someone who takes the computer can read it. The vault stays encrypted.
