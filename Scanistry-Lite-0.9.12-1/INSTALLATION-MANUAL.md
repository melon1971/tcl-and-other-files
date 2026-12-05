# Scanistry Lite 0.9.12-1 — Installation Manual

## 1. Requirements

Debian 12/13, Ubuntu 22.04/24.04 or Linux Mint 21/22 with systemd. Everything else is pulled in by APT: Python 3, nftables, iproute2, Suricata, logrotate and zstd; for the desktop window also PyQt6 and PolicyKit. `suricata-update` is recommended. The local AI needs an internet connection during installation and about 5 GB of disk space.

GNOME on Debian needs `gnome-shell-extension-appindicator` to show panel icons.

## 2. Install or upgrade

Desktop (window and panel icon):

```sh
sudo apt install ./scanistry-lite_0.9.12-1_all.deb ./scanistry-lite-gui_0.9.12-1_all.deb
```

Server without a desktop:

```sh
sudo apt install ./scanistry-lite_0.9.12-1_all.deb
```

Or from your signed APT repository (see `tools/make-apt-repo.sh` in the source): `sudo apt install scanistry-lite scanistry-lite-gui`, after which `apt upgrade` and unattended-upgrades keep it current.

The package creates the `scanistry-lite` account, enables and starts every service, starts the daily rule timer, and starts the background AI installer (follow it on the Local AI page, or with `journalctl -u scanistry-lite-ai-install -f`).

Upgrading from 0.9.7 or earlier:

- Your `/etc/scanistry-lite/config.json` is kept. It is no longer a conffile, so upgrades never stop to ask about it again. A setting of AI mode *Automatic* now means *Label*.
- The block list is converted in place so IPv6 blocks can cover a /64; existing blocks are kept.
- An Ollama engine installed by 0.9.7 is updated to the tested version; one you installed yourself is left alone.
- Installing only `scanistry-lite` (for example `apt install --no-install-recommends`) leaves out the window; install `scanistry-lite-gui` to keep it.

Check everything at once:

```sh
sudo scanistry-lite-admin selftest
```

## 3. First start

1. Open **Scanistry Lite** from the menu (the blue shield with an **I**). The window opens without a password; it asks for one each time you change something (since 0.9.12 the password is not remembered between changes, so nothing else running on the desktop can make changes in the meantime).
2. **Firewall & Blocks → Trusted networks**: press *Find and trust my networks*, then add your VPN and every public address you SSH in from.
3. Watch **Overview** for a while with automatic blocking off.
4. **Detection Settings**: tick *Block attackers automatically* and **Save**. From then on Lite protects the computer unattended.

The panel icon starts at login; it is blue while detection runs and orange if it stops.

## 4. Suricata

With Scanistry 5 installed, its Suricata writes `/var/log/suricata/eve.json` and Lite reads those alerts automatically. For Lite's own inline IPS, run `sudo suricata-update` once, then tick *Inline IPS* and save. Loading the rules takes up to a minute; if it cannot start, the window shows Suricata's own reason and your other settings are still saved. This computer's own public addresses are added to HOME_NET automatically.

## 5. Command line

```sh
sudo scanistry-lite-admin status
sudo scanistry-lite-admin selftest                    # checks every part; exit code 0 = all passed
sudo scanistry-lite-admin block 203.0.113.9 3600      # 0 = permanent
sudo scanistry-lite-admin block 2001:db8:1:2::/64 3600
sudo scanistry-lite-admin unblock 203.0.113.9          # an IPv6 address also lifts its /64 block
sudo scanistry-lite-admin trust 192.168.1.0/24
sudo scanistry-lite-admin untrust 192.168.1.0/24
sudo scanistry-lite-admin config enabled true
sudo scanistry-lite-admin config block_forgeable true  # also block UDP scans and ping floods
sudo scanistry-lite-admin config-batch '{"threshold_ports":10,"window_seconds":300}'
sudo scanistry-lite-admin restart
sudo scanistry-lite-admin ai-install        # install, update or repair the local AI
sudo scanistry-lite-admin ai-remove         # remove what the AI installer added
sudo scanistry-lite-admin delete-incident 12 15     # numbers: see status (field "id")
sudo scanistry-lite-admin incident-action 12 explain   # or fix, or resolve
sudo scanistry-lite-admin delete-alert 40
sudo scanistry-lite-admin clear-incidents             # or clear-alerts
journalctl -t scanistry-lite-admin          # who changed what
```

## 6. Files

| Path | What |
|---|---|
| `/etc/scanistry-lite/config.json` | settings (root:scanistry-lite 0640), created from `/usr/share/scanistry-lite/config.json.default` |
| `/run/scanistry-lite/status.json` | live status (0644, read by the window) |
| `/run/scanistry-lite-ai/progress.json` | AI installation progress (public) |
| `/var/lib/scanistry-lite-ai/manifest.json` | what the AI installer added (root 0600) |
| `/usr/local/bin/ollama`, `/usr/local/lib/ollama`, `/usr/share/ollama` | Ollama engine and models (account `ollama`) |
| `/var/lib/scanistry-lite/state.sqlite3` | events, incidents, automatic bans |
| `/var/lib/scanistry-lite-enforcer/rate.sqlite3` | manual blocks and root-side rate ceilings (root 0600) |
| `/var/log/scanistry-lite/` | event log, inline Suricata logs |

## 7. Build from source

The release contains a Debian source package: `scanistry-lite_0.9.12-1.dsc` with `scanistry-lite_0.9.12.orig.tar.xz` and `scanistry-lite_0.9.12-1.debian.tar.xz`.

```sh
sudo apt install dpkg-dev python3
dpkg-source -x scanistry-lite_0.9.12-1.dsc
cd scanistry-lite-0.9.12
dpkg-buildpackage -us -uc -b          # runs the tests; DEB_BUILD_OPTIONS=nocheck skips them
sudo python3 -m unittest discover -s tests   # optional: also runs the firewall tests (needs root)
```

The build is reproducible: the same source gives byte-identical `.deb` files.

## 8. Remove

```sh
sudo apt remove scanistry-lite-gui scanistry-lite   # removes table inet scanistry_lite, keeps settings and the AI
sudo apt purge scanistry-lite-gui scanistry-lite    # also deletes settings, logs and state, and the AI it installed
```

Purge removes the Ollama engine files, its service, and — only if Scanistry Lite created them — the `ollama` account and its downloaded models. To remove the AI but keep Scanistry Lite: `sudo scanistry-lite-admin ai-remove`.

## 9. Troubleshooting

```sh
sudo scanistry-lite-admin selftest
journalctl -u scanistry-lite -u scanistry-lite-ai-install -u ollama -n 100 --no-pager
journalctl -u scanistry-lite-suricata-inline -n 50 --no-pager
journalctl -u 'scanistry-lite-enforcer@*' -u scanistry-lite-enforcer-setup -n 50 --no-pager
```

- *Window says the detection service is not running*: `sudo systemctl restart scanistry-lite`.
- *"Not authorised" when saving*: no PolicyKit agent is running in your session; install one for your desktop (see Suggests).
- *A trusted machine got blocked*: from the console, `sudo scanistry-lite-admin unblock ADDRESS` and `sudo scanistry-lite-admin trust NETWORK`.
- If another tool flushes the whole nftables ruleset (for example `systemctl restart nftables`), Lite rebuilds its table, re-applies its blocks and puts the inline IPS queue rules back within a minute.
