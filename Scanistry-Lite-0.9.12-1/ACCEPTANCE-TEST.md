# Scanistry Lite 0.9.12-1 — Acceptance Test on the Target Machine

The automated tests cover the code and the firewall rules in a private network namespace. These steps cover what only the real machine can show: the Qt window, real traffic through the inline IPS, the AI download, reboots and other tools touching nftables. Run them on Debian 13 with Scanistry 5.0-27 installed alongside, before relying on Lite unattended. Keep a local console open while doing so.

Record the result of every step (PASS/FAIL and a note) in a copy of this file.

## 1. Baseline (before installing)

```sh
cat /etc/os-release; uname -r; nft --version; suricata -V
ip -br address; ip route show default; cat /etc/resolv.conf
sudo nft list ruleset > ~/nft-before.txt
systemctl is-active scanistry suricata 2>/dev/null
```

## 2. Install with automatic blocking off

```sh
sudo apt install ./scanistry-lite_0.9.12-1_all.deb ./scanistry-lite-gui_0.9.12-1_all.deb
sudo scanistry-lite-admin selftest
```

- [ ] `selftest` prints no FAIL lines (WARN for the EVE file or AI is fine while they are still being set up).
- [ ] `sudo nft list ruleset | diff ~/nft-before.txt -` shows only the new `table inet scanistry_lite`; Scanistry's tables are unchanged.
- [ ] `systemctl show scanistry-lite -p User -p CapabilityBoundingSet` shows `scanistry-lite` and an empty set.
- [ ] Scanistry 5.0-27 still opens and works.

## 3. Window and panel icon

- [ ] Log out and in: one panel icon, blue.
- [ ] The window opens without a password; Version on the Services page reads 0.9.12-1.
- [ ] Every change (a setting, a block, Fix it, Delete) asks for the administrator password; saving does not freeze the window.
- [ ] `sudo systemctl stop scanistry-lite`: the icon turns orange and a notice appears; start it again: blue.
- [ ] `journalctl -t scanistry-lite-admin` shows your user name and the change.

## 4. Alerts stay quiet in normal use

Browse, stream video and update packages for an hour with Scanistry's Suricata running.

- [ ] The Alerts page gets no `SURICATA …` rows; Services shows "Suricata parser notes (not listed)" rising instead.
- [ ] Informational (severity 3) alerts appear only as a count on the Services page.

## 5. Detection (from a second machine on a public address or a lab network, blocking still off)

Your LAN is private and never blocked, so a real test needs a source that is not in your trusted list — a VPS you control, or a lab VM with a public-range test address that you have *not* trusted.

```sh
nmap -sS -Pn -p 1-30 TARGET          # TCP scan
nmap -sU -Pn -p 1-30 TARGET          # UDP scan
ping -f -c 200 TARGET                # ping flood (root)
for i in 1 2 3 4 5 6; do ssh -o PreferredAuthentications=password -o PubkeyAuthentication=no nobody@TARGET; done
```

- [ ] Each shows up as an incident with *automatic blocking is off*.
- [ ] Services → "Probes logged / seen" grows; the two numbers stay close.

## 6. Automatic blocking

Detection Settings → tick *Block attackers automatically* → Save (choose *Trust them and turn on*).

- [ ] TCP scan: the source is blocked for the ban time; `sudo nft list set inet scanistry_lite blocked4` shows it with a timeout.
- [ ] SSH brute force: blocked.
- [ ] UDP scan and ping flood: incident says "can be forged … not blocked"; with *Also block UDP port scans and ping floods* ticked, they are blocked.
- [ ] From the blocked machine, new connections to TARGET time out; from TARGET, `curl`/`ssh` *to* the blocked machine still works (replies are let through).
- [ ] An IPv6 source (if you have IPv6) is blocked as its /64 (`blocked6` shows `…::/64`).
- [ ] Unblock from the window removes it; it does not come back after `sudo systemctl restart scanistry-lite`.
- [ ] Your DNS server: `sudo scanistry-lite-admin status | grep -A3 alerts` — a scan forged "from" it (lab only: `nmap -S DNS_IP -e IFACE -Pn -p 1-30 TARGET`) is never blocked.

## 7. Inline IPS

```sh
sudo suricata-update
```

Detection Settings → tick *Inline IPS* → Save.

- [ ] It starts within a minute; `selftest` shows the queue chains and "Suricata holds NFQUEUE 42".
- [ ] Web browsing, `apt update`, a 1 GB download and a video call work normally; no "i/o timeout".
- [ ] `sudo systemctl restart nftables`; within 60 s `selftest` again shows both queue chains (the journal says "queue rules … were put back").
- [ ] `sudo systemctl stop scanistry-lite-suricata-inline`: traffic keeps flowing (fail-open).

## 8. Local AI

- [ ] After installation the Local AI page shows the download and then *ready*; `ollama --version` reports 0.40.9.
- [ ] Unplug the network during the model download: it retries and reports a clear error; *Install or repair* finishes once the network is back.
- [ ] Turn on *Label*: new incidents show *pending* in the AI column, then a label; blocking happens before the label arrives.
- [ ] `sudo systemctl stop ollama`: incidents are still blocked; the AI column shows *error*.
- [ ] `sudo scanistry-lite-admin ai-remove` removes `/usr/local/bin/ollama` and the service; *Install or repair* brings them back.

## 8b. Incidents and alerts (compare with Scanistry's Incidents page side by side)

- [ ] Columns read Time, Type, Source, Indicator, Severity, State, Seen, Action; Delete all and Refresh sit above the table.
- [ ] Explain opens a window with What happened / What Scanistry Lite did / What you should do; Technical details shows the action log; Print and Copy as text work. State becomes Looked at.
- [ ] Fix it appears only for a public, untrusted, unblocked address; it blocks it for 30 days (IPv6: its /64), and State becomes Fixed.
- [ ] Mark solved sets State to Solved and hides the button; a new scan from the same address opens a new row.
- [ ] A repeat of an open incident raises its Seen count instead of adding a row.
- [ ] Delete and Delete all on Incidents and Alerts remove the rows within two seconds; after `sudo systemctl restart scanistry-lite` they stay gone; `journalctl -t scanistry-lite-admin` shows who did it.
- [ ] `ls -l /var/lib/scanistry-lite/` shows every `state.sqlite3*` file still owned by `scanistry-lite`.

## 9. Reboot and soak

- [ ] Reboot: everything starts, `selftest` passes, unexpired automatic blocks are back.
- [ ] Leave it running unattended for 24–72 hours with blocking on. Afterwards: no crash loops (`systemctl status scanistry-lite` shows one long uptime or only clean restarts), `/var/lib/scanistry-lite` under 50 MB, `journalctl -u scanistry-lite -p warning` shows nothing unexplained, no trusted or local address was ever blocked.

## 10. Upgrade and removal

- [ ] On a machine with 0.9.11-1 installed: upgrading to 0.9.12-1 asks no dpkg question and keeps settings, incidents and existing blocks. (Install 0.9.11-1 first on anything older: 0.9.12 no longer carries the upgrade steps for earlier releases.)
- [ ] `sudo apt remove scanistry-lite-gui scanistry-lite`: `table inet scanistry_lite` is gone, other tables unchanged, settings kept.
- [ ] `sudo apt purge scanistry-lite`: settings, state and the AI it installed are gone; an Ollama you installed yourself is untouched.
