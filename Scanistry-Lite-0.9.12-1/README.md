# Scanistry Lite 0.9.12-1

Scanistry Lite is the lightweight companion of Scanistry 5: a network intrusion detection and prevention system (IDPS) for Debian, Ubuntu and Linux Mint. It runs on its own or next to Scanistry 5.0-27 without changing it.

It does a short, fixed list of things — and nothing else:

| It detects | From | Default rule | Blocked automatically |
|---|---|---|---|
| TCP port scans | Lite's own nftables log of new incoming SYNs | 8 different ports from one address in 600 s | yes |
| SSH brute force | sshd journal lines written by root/sshd only | 5 failures in 300 s | yes |
| Suricata alerts | Scanistry's `/var/log/suricata/eve.json`, or Lite's own inline IPS | severity 1–2, inbound to this computer | yes |
| UDP port scans | Lite's own nftables log of new incoming UDP | 8 different ports in 600 s | only if you allow it |
| Ping floods (ICMP/ICMPv6 echo) | Lite's own nftables log, plus a global echo cap | 50 per 10 s per address; 1000/s globally | only if you allow it (the global cap always drops floods) |

UDP and ping packets can carry any sender address, so an attacker could use them to make Lite block an innocent address. They are always detected and listed as incidents; tick *Also block UDP port scans and ping floods* in Detection Settings to block them too.

When **automatic blocking** (the master switch) is on, Lite puts the attacking public address — for IPv6, its whole /64 network — into its own nftables block list for the ban time (default 1 hour). It works unattended — overnight included — and restarts itself if it ever stops. With the switch off it only watches and records.

## What it will never do

- Block a trusted, private, local, loopback, link-local, multicast or reserved address, this computer's own addresses (for IPv6, its own /64), one of its DNS servers or gateways, or an address this computer contacted in the last hour (a probe "from" those is most likely forged).
- Cut off this computer's own connections: replies to connections it opened are always let through, even from a blocked address.
- Block permanently on its own (automatic blocks always expire; only you can block permanently).
- Touch any nftables table other than `inet scanistry_lite`, UFW, Docker or the system Suricata.
- Exceed its hourly limits (20 automatic blocks, 10 port-scan blocks, and an independent root-side ceiling of 100/hour and 5 per address per hour).
- Let the AI act: the optional local AI only adds a label to an incident after the rules have acted. It cannot block, unblock or hold back a block.
- Listen on the network: the window has no server at all.

## Alerts and what is not listed

The Alerts page lists serious events that were not blocked: a severity 1–2 Suricata alert that was not aimed at this computer, or an attack whose address was trusted, local, recently contacted or over a safety limit. Repeats from the same address within 10 minutes are one row with a count.

Not listed, only counted on the Services page:

- Suricata's own parser notes (the `SURICATA …` signatures, such as *Applayer Protocol detection skipped*, *STREAM FIN out of window*, *UDPv6 invalid checksum*). They mean Suricata could not parse a packet — encrypted traffic, a connection it picked up midway, a checksum the network card fills in later — not that someone attacked.
- Informational Suricata alerts (severity 3–4) that Lite would never block.

## Incidents and alerts

The Incidents page is laid out like Scanistry 5.0's **Incident timeline**: columns Time, Type, Source (which monitor saw it), Indicator (the address), Severity, State, Seen and Action, with **Delete all** and **Refresh** above the table.

| Button (per incident) | What it does |
|---|---|
| Explain | Opens a window: what happened, what Scanistry Lite did, what you should do, and technical details with the incident's action log. Can be printed or copied. State becomes *Looked at*. |
| Fix it | Shown only when Scanistry Lite can do it: blocks the address for 30 days (IPv6: its /64). State becomes *Fixed*. Never blocks local or trusted addresses. |
| Mark solved | Closes it (*Solved*). Blocks stay until they run out. |
| Delete | Removes the incident and its action log. Blocks are not changed. |

Repeated observations of the same kind from the same address are folded into the open incident; the Seen column counts them. A solved incident is never reopened: the next observation opens a new one.

The Alerts page has **Block 1 hour** and **Delete** on every row, plus **Delete all** and **Refresh**. Every change is logged with your user name (`journalctl -t scanistry-lite-admin`).

## Packages

| Package | Contents |
|---|---|
| `scanistry-lite` | the services and `scanistry-lite-admin`; all a server needs |
| `scanistry-lite-gui` | the desktop window and panel icon (Qt 6, PolicyKit) |

| Service | Runs as | Job |
|---|---|---|
| `scanistry-lite.service` | `scanistry-lite`, no capabilities, loopback only | detection |
| `scanistry-lite-enforcer.socket` → `@.service` | root, CAP_NET_ADMIN only | the only code that adds an automatic block; accepts only the detection account |
| `scanistry-lite-enforcer-setup.service` | root, CAP_NET_ADMIN only | builds `inet scanistry_lite` at boot |
| `scanistry-lite-suricata-inline.service` | root, CAP_NET_ADMIN only | optional Suricata NFQUEUE 42 inline IPS, fail-open |
| `scanistry-lite-rules.timer` | root | daily rule refresh/reload for inline IPS |
| `scanistry-lite-ai-install.service` | root, on demand | installs or updates the Ollama engine and the model |

## The window

`scanistry-lite` opens a native Qt 6 window in Scanistry's style (pages: Overview, Incidents, Alerts, Firewall & Blocks, Detection Settings, Local AI, Services, Help) and a panel icon that starts at login. It has **no network server**: it reads the detection status from `/run/scanistry-lite/status.json` (readable without a password; it holds counters, settings and attacking addresses, never keys) and makes every change through `pkexec scanistry-lite-admin`, so PolicyKit asks for an administrator password and remembers it for a few minutes. Every change is written to the journal with the user who made it (`journalctl -t scanistry-lite-admin`).

## Local AI

Installing the package starts a background job that installs the Ollama engine and the `qwen3.5:4b` model (about 1.5 GB + 3.4 GB). The engine is the release this package was tested with (Ollama 0.40.9), accepted only if its size and SHA-256 match the values built into the package — so a changed download on GitHub is refused — and every path in the archive must stay inside `bin/` and `lib/`. Upgrading Scanistry Lite updates an engine it installed to the version the new package was tested with. Ollama runs as its own `ollama` account on 127.0.0.1 only. Progress shows on the Local AI page; **Install or repair the AI engine** reruns it. `sudo scanistry-lite-admin ai-remove` (and purging the package) removes exactly what the installer added; an Ollama you installed yourself is never touched.

The AI is **Off** until you turn on *Label*. Lite talks to it on 127.0.0.1 only, refuses a port held by any other account, never follows redirects and caps reply sizes.

See INSTALLATION-MANUAL.md, OPERATIONS-GUIDE.md and ACCEPTANCE-TEST.md.

## Licence

Scanistry Lite is free software: GNU General Public License version 3 or later (see `/usr/share/doc/scanistry-lite/copyright`, and `LICENSE` in the source).
