# Scanistry

Network, antivirus, browser, password and system protection for Debian 13: one program with one window.

- **Network:** detects and, when switched on, blocks port scans, ping floods, SSH brute force and serious Suricata alerts.
- **Files:** a front end for ClamAV with real-time checks, quarantine and scheduled scans.
- **Browser:** ScanistryShield, an extension for Firefox and Chromium-based browsers.
- **Passwords:** PW Mgr, an encrypted local vault.
- **System and Logs:** updates, debsecan, Lynis, rkhunter, AIDE and open ports.

Version 0.5-2. The packages are unsigned.

## Install

    sha256sum -c SHA256SUMS
    sudo apt install ./debs/*.deb

Then follow the [user guide](docs/USER-GUIDE.md).

## What is here

| Folder | Contents |
|---|---|
| `debs/` | The three packages to install |
| `source/` | The full source, with the Debian packaging and tests |
| `docs/` | User guide, troubleshooting guide, commands and settings, release notes, password manager threat model |

## Build from source

    cd source
    dpkg-buildpackage -us -uc -b

The packages appear in the folder above `source/`. Switch real-time protection off while the tests run.

## Licence

GPL-3.0-or-later, see [LICENSE](LICENSE).
