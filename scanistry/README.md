# Scanistry 0.5-15

For Debian 13. One program with one window: it protects the network, scans files, blocks bad websites, keeps passwords and
checks the system. The packages are not signed; `SHA256SUMS` shows whether a file arrived whole.

| Here | What it is |
|---|---|
| `debs/` | The three packages to install |
| `docs/USER-GUIDE.md` | Install it and use it every day; questions and answers |
| `docs/Scanistry-Commands.docx` | Every command |
| `docs/Scanistry-Troubleshooting-Guide.docx` | When something goes wrong, and what every setting does |
| `source.zip` | The complete source, with its tests |

## Install

```bash
cd scanistry
```

```bash
sha256sum -c SHA256SUMS
```

```bash
sudo apt install ./debs/*.deb
```

Install all three in one command, and keep only one version in `debs/`. `apt` adds what they need from Debian. Then restart
Firefox, log out and in again after the very first installation, and check that it works; neither should end with a failure:

```bash
sudo scanistry-admin selftest
```

```bash
sudo scanistry-av-admin selftest
```

An upgrade keeps settings, keys, quarantine and passwords.

| Package | Contents |
|---|---|
| `scanistry` | The window, the network and antivirus services, the commands, and PW Mgr 1.4.9, the password manager |
| `scanistry-web-shield` | ScanistryShield 3.8.12, the browser extension |
| `scanistry-lite` | Empty. It replaces the older package of that name |

ScanistryShield loads by itself in Debian's Firefox. For Chrome, Brave or Edge, see the user guide.

## New in 0.5-15

- **A double-click explains a row** in every table: open ports, services, connections, security fixes, alerts and more. It
  changes nothing.
- **A USB stick that takes the place of another one is always checked.** One made for the purpose could have used the checks of the
  stick before it, and started a program unchecked.
- **Administrator commands** no longer take over file rights from the program that starts them, and leave no compiled files behind.
- Smaller faults: packed programs whose check took too long, damaged Firefox profiles, damaged btrfs modules, IPv6 addresses.

## New in 0.5-13 and 0.5-14

- Pages no longer jump in Firefox while they load, and pressing Reload several times no longer brings the ads back.
- "Real-time protection has stopped" no longer appears while ClamAV loads new signatures.
- The panel icon is blue while everything is fine, orange when something needs a look, and red when something is critical or a
  virus was found.

Every change: `zless /usr/share/doc/scanistry/changelog.Debian.gz`.

## Build it yourself

In the folder with `source.zip`; the programs a build needs come from Debian:

```bash
unzip source.zip
```

```bash
cd scanistry-0.5-15 && sudo apt build-dep . && dpkg-buildpackage -b -us -uc
```

The packages are then beside that folder.

## Good to know

- No scanner catches everything. In the project's own test of 20 December 2026 (version 0.4-16), Scanistry's own checks caught 80 of
  100 malware samples, and 93 with the list of abuse.ch. Version 0.5-15 has not been measured.
- It can take a harmless file, program or website for a threat. Look at a finding before you delete anything.
- It is made for Debian 13 with KDE and tested there only. No outside expert has reviewed the code.

## Licence

Scanistry, ScanistryShield and PW Mgr: GPL-3.0-or-later; the text is `LICENSE` in `source.zip`. They come without any warranty.

Used, but not included: Debian's packages (ClamAV, Suricata, PyQt6 and others), the block lists and threat data that are downloaded
while it runs (abuse.ch, HaGeZi, StevenBlack, EasyList, EasyPrivacy, Peter Lowe, OpenPhish, Sanesecurity), and EMBER2024, with
which the model for Windows programs was trained. They keep their own terms. Sanesecurity's public key is included, only to check
the signature of its lists.
