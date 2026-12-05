# Scanistry Lite 0.9.12-1 — Operations Guide

## Unattended operation

- All services start at boot. Detection restarts after any exit (`Restart=always`, at most 8 restarts in 5 minutes).
- Automatic blocks are timed (60 s to 24 h), persisted, and re-applied after a reboot or after another tool flushes the ruleset. A block you remove with Unblock stays removed.
- Every minute the table is checked; if it was flushed it is rebuilt, and if only the inline IPS queue rules are missing (Suricata still running) they are put back.
- Recent incidents and alerts survive restarts.
- The inline IPS restarts on failure and is reloaded by the daily timer when new Suricata rules are present. Without Scanistry 5 installed, the timer also runs `suricata-update`.
- Every queue, list and buffer is bounded (tracked sources, ports per source, journal and EVE buffers, AI queue, nftables helper sets), and the services have memory and task limits, so a flood cannot exhaust memory.
- Package upgrades update an Ollama engine Scanistry Lite installed to the version the new package was tested with.

## Decision path for one event

1. A kernel line from Lite's own nftables rule (or a root/sshd SSH line, or a Suricata alert) arrives. Lines written by ordinary users with `logger` are ignored.
2. Trusted addresses are dropped at once. Suricata parser notes and informational (severity 3–4) alerts are counted, not listed.
3. Per-address counters reach the threshold → an incident.
4. Master switch off → recorded only. UDP scan or ping flood with *Also block* off → recorded only (the sender can be forged).
5. Safety checks: public address; not a DNS server or gateway; no established TCP connection (except for SSH); hourly limits.
6. The root enforcer re-checks: trust (for IPv6 the whole /64 must not overlap a trusted network), address class, this computer's own addresses and IPv6 /64, contacted by this computer in the last hour, duration, its own ceilings. Then it adds a timed element to `blocked4`, or the /64 to `blocked6`.
7. If Local AI labelling is on, the incident is then sent to the AI, and its label (incident / alert / allow, with confidence) is added to the row when it answers. The label never changes what was done.

## Incidents and alerts

Every incident and alert has a number (its database row). Explain, Fix it and Mark solved run `scanistry-lite-admin incident-action ID explain|fix|resolve`, which records the step in the incident's action log; Delete and Delete all run `delete-incident`, `delete-alert`, `clear-incidents` or `clear-alerts`. These change the database as the `scanistry-lite` account (so the service can keep using it) and tell the service, which reloads its lists within a second. The AI labels of deleted rows are removed too. Blocks and trusted networks are never touched; the text log `/var/log/scanistry-lite/events.log` keeps its lines; and the journal records who deleted what.

## Firewall layout (`table inet scanistry_lite`)

| Chain | Hook | What it does |
|---|---|---|
| `input` | input, priority −10 | accept loopback and trusted; accept replies to connections this computer opened; drop `blocked4`/`blocked6`; count and log new TCP/UDP probes (per-source budget 600/min, total 6000/min); log and cap echo requests |
| `output` | output, priority −10 | remember (1 hour) every address this computer opens a connection to (`peers4`/`peers6`) |
| `inline_input`, `inline_output` | priority −5 | only with inline IPS on: queue non-loopback traffic to Suricata (NFQUEUE 42, fail-open) |

Named counters `probes` and `logged` show how many probes arrived and how many were logged; the Services page shows both. If many go unlogged, a flood is hitting the log budget.

## Hardening summary

- Detection: no capabilities, loopback-only networking, system-call filter, read-only system, private /tmp and /dev.
- Enforcer: socket-activated per request, peer account checked, fixed operations, no shell, no nft text from callers.
- Forged sources: reply traffic is never dropped, so a forgery-induced block cannot cut off this computer's own connections; DNS servers, gateways, own addresses and recently contacted addresses are never blocked automatically; UDP and ICMP are block-only-if-allowed.
- Outside input: anchored SSH parsing (a crafted user name cannot redirect a block), IPv4-mapped IPv6 folded to IPv4 before every check, control characters stripped, EVE read only from regular files without blocking, JSON size caps.
- Window: no network server. It reads the status file (no secrets in it) and changes settings only through `pkexec scanistry-lite-admin`, which validates every value and logs every change to the journal.
- AI engine install: a fixed, tested Ollama release, accepted only with the SHA-256 and size built into the package; only paths under `bin/` and `lib/` are extracted; it runs as its own account on 127.0.0.1; everything it adds is recorded and removable.
- AI: loopback only, listener must belong to root or `ollama`, no redirects, capped replies, prompt treats event fields as data, label only.

## Daily checks

Open the window: Overview should say *Protecting*. **Services** lists every unit and the health of the journal stream, enforcer, ruleset and EVE file. Or:

```sh
sudo scanistry-lite-admin selftest
journalctl -u scanistry-lite --since today
journalctl -t scanistry-lite-admin --since today
```

## Limits worth knowing

- Lite sees inbound traffic to this computer only; it does not inspect forwarded traffic.
- A forged TCP SYN scan can still get an address you have not contacted in the last hour blocked from connecting *in* to you for the ban time; your own outgoing connections to it keep working.
- Kernel logging is rate-limited per source and in total, so a huge flood can be under-counted; the counters show it, and the global ping cap still applies.
- Inline IPS is fail-open: if Suricata stops, traffic flows without signature inspection. Lite's inline IPS labels traffic; ET Open rules alert rather than drop.
- An `accept` in Lite's chain does not override a `drop` in another firewall's chain (UFW or Scanistry's fallback).
