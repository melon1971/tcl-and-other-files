# Scanistry PW Mgr 1.4: threat model and cryptography

Written 17 December 2026 for Scanistry 0.2-13 (roadmap item C, "write down the threat model and crypto"). It
describes PW Mgr 1.4.x as shipped in the scanistry package, from its source (`pw-mgr/scanistry_pwm/`). It is a
self-assessment, not an outside review: until a human expert has reviewed it (roadmap T1) and the parsers have been
fuzzed (T2), PW Mgr must not be called "tougher" than the established password managers.

## 1. What it protects, and from whom

**Assets:** the login entries (title, user name, address, password, notes, two-factor key), the master password and
key file, and the decision of which page gets which password.

| Attacker | Example | Protected? |
|---|---|---|
| A1 Someone with the vault file only | a stolen laptop disk, a cloud backup, a lost USB stick | **Yes.** The file is random bytes without the master password (and the key file, if one is used). Guessing costs one Argon2id run of 1 GiB and 4 passes each. |
| A2 Someone who changes the vault file | a forged file with weak Argon2id settings, a cut-short or edited file | **Yes.** Every byte is authenticated; weak settings are refused before any guess is checked. |
| A3 A web page | a phishing look-alike, a page with a hidden form, a page on plain http | **Yes, within limits.** Fills only on the exact site saved, never into a form that sends elsewhere or over http on the internet; look-alike addresses get a red warning. A page cannot read the vault or trigger a fill on its own. |
| A4 Another program of the same user, not root | malware started from Downloads, a script, an AI agent that can click | **Partly.** It cannot read PW Mgr's memory (not dumpable, no ptrace), cannot use the browser channel as a browser (caller check), and cannot approve a fill without typing the master password. It **can** read the clipboard while a password is on it (15 s), log keystrokes (the master password as typed, on X11), or change the browser itself. |
| A5 Root, or malware running as root | a rootkit, a compromised system package | **No.** Root can read any memory and replace any program. No password manager on a running system protects against this. |
| A6 Someone at the unlocked computer | a colleague while you are away | **Partly.** It locks after 5 idle minutes, on screen lock, before suspend and on Ctrl+L. While unlocked and in front of the window, they can see entries. |
| A7 The network | a breach-check eavesdropper | **Yes.** Only the breach check uses the network, only when clicked, and sends 5 of the 40 hex characters of a password's SHA-1 (k-anonymity, Have I Been Pwned). |

Out of scope: hardware attacks on RAM (cold boot), a compromised kernel, side channels on shared CPUs, and the
security of the sites themselves.

## 2. Cryptography

All primitives come from libsodium (Debian's libsodium23), called through ctypes; nothing is written by hand.

| Use | Primitive | Settings |
|---|---|---|
| Password to key | Argon2id 1.3 (`crypto_pwhash`, ARGON2ID13) | Presets: normal 512 MiB × 4 passes, **strong 1 GiB × 4 (default)**, paranoid 2 GiB × 6. A file asking for less than 64 MiB × 3 or more than 4 GiB × 20 is refused (forged-weak file, and memory exhaustion). Salt 16 random bytes. |
| Key file (optional) | BLAKE2b, person `SCPWM-keyfile` | 32 bytes to 1 MiB of key file. Without one, 32 zero bytes. |
| Master key | BLAKE2b(pw ‖ kf), person `SCPWM-master` | Both factors are needed. |
| Sub-keys | BLAKE2b keyed with the master key, person `SCPWM-subkey` | `file` key and `field` key: one key is never used for two jobs. |
| File encryption | XChaCha20-Poly1305 (IETF) | 24-byte random nonce per save; associated data = magic, header length and header, so the Argon2id settings cannot be changed. |
| Field encryption | XChaCha20-Poly1305 with the field key | Each password, note and two-factor key on its own; associated data = entry id + field name, so a value cannot be moved to another entry or field. |
| Breach check | SHA-1 prefix (k-anonymity) | Only the first 5 hex characters leave the computer. |

File layout: `SCPWMGR\x01`, 4-byte header length, JSON header (format, cipher, KDF settings and salt, key-file flag,
nonce; at most 4 KiB), ciphertext. Limits on reading: 64 MiB file, 64 KiB per field, 100,000 entries.

## 3. Keys and secrets in memory

* The master key and sub-keys live in bytearrays locked into RAM (`sodium_mlock`, so they are not written to swap
  where the kernel allows it) and are overwritten (`sodium_memzero`) on lock.
* Passwords, notes and two-factor keys stay encrypted in memory after the vault is opened. Each is decrypted only
  for one copy or one fill, then wiped. When a password must become a Python string (the clipboard, a window), that
  string is overwritten in place once it has been handed over. Python may still have made copies that cannot be
  reached: this is the weakest point of a Python password manager, and the reason for the next item.
* The process is not dumpable (`PR_SET_DUMPABLE 0`): other programs of the same user cannot ptrace it or read
  `/proc/PID/mem`, and no core file is written (`RLIMIT_CORE 0`). Freed memory is handed back to the system after a
  lock and after each fill (`malloc_trim`).

## 4. Clipboard

* A copied password is cleared after 15 seconds (5 to 300 in Settings).
* It is marked `x-kde-passwordManagerHint: secret`, so KDE's clipboard history (Klipper) keeps no copy.
* Weak point: any program of the same user can read the clipboard during those seconds (on X11 always, on Wayland
  when it has focus or a clipboard manager). Browser filling avoids the clipboard altogether and is the safer way.

## 5. Browser filling (Web Shield)

Path: Web Shield (add-on) → native messaging → `/usr/lib/scanistry-pw-mgr/bridge` → Unix socket in
`$XDG_RUNTIME_DIR/scanistry-pw-mgr/` (this user only, `SO_PEERCRED`) → the PW Mgr window.

* **Caller check** (on as installed): the window answers only the installed bridge started by
  `/usr/bin/python3 -IS bridge`, whose parent is an installed browser program (Firefox, Firefox ESR, Chromium,
  Chrome, Brave, Edge). It reads the caller through a pidfd (Linux 6.5+) so a reused process number cannot fool it.
  This raises the bar for other programs; it does not stop one that injects code into the browser itself (A4).
* **A fill needs the master password** typed into PW Mgr's own question window (on as installed). Scripts and AI
  agents that can click cannot approve fills.
* **Which site:** a login is offered only for the exact origin it was saved for. A login saved without http/https is
  filled on plain http only on this computer and the home network; on the internet only on https. Non-Latin
  look-alike addresses and sub-sites get a red warning.
* **Which form:** Web Shield checks the page before asking, and never fills a form that sends the password to
  another site or without https.
* **Saving logins:** a login typed into a page is offered for saving (the page's user name ≤ 300 characters,
  password ≤ 1024, no control or hidden characters, https or the home network only, never from a private window or
  a sandboxed frame). The answer never carries a password back to the page.
* **Frames:** at most 64 KiB, JSON, a fixed list of operations; anything else is refused.

## 6. Settings that could weaken it

The security switches (browser filling, password for each fill, caller check, lock on screen lock and suspend) are
kept inside the encrypted vault as well as in `settings.json`. The stricter of the two counts, so a program that
edits `settings.json` can only make PW Mgr stricter. Times (idle lock, longest unlocked time, clipboard) work the
same way: the shorter counts.

## 7. Saving and backups

Saving never overwrites the vault in place: the new file is written beside it, flushed, read back and checked, then
renamed over the old one; the three previous versions are kept as `.bak1` to `.bak3` (encrypted like the vault).
Changing the master password or key file re-encrypts those backups under the new key too (audit 19 Dec 2026, for
0.4-10): before, they kept opening with the old password until three more saves, so a leaked password still opened them.
A backup from before an earlier change is left as it is and named.
A kill or power cut leaves the old or the new vault, never a broken one. A second program saving at the same time
is detected (file lock) instead of losing changes.

## 8. Known weak points and open work

| Weak point | Why | What would help |
|---|---|---|
| Python strings | copies of a decrypted password may stay in freed memory until reused | the C/Rust core (only if the outside review asks for it) |
| Clipboard | readable by the user's other programs for up to 15 s | prefer browser filling; shorter clipboard time |
| Keyloggers (X11) | the master password can be recorded as it is typed | Wayland; a key file on a USB stick as the second factor |
| Same-user malware that changes the browser | the caller check trusts the browser program | out of reach for any user-space password manager |
| No passkeys, no YubiKey/FIDO2 unlock | larger work, not started | roadmap item C |
| No outside review, no fuzzing | self-assessment only | roadmap T1, T2 (T2: a first fuzz harness in 0.2-13) |

## 9. Web Shield message review (0.2-13)

Roadmap item B ("review the messages inside the add-on"). Every message the background worker accepts
(`background.js`, `chrome.runtime.onMessage`) was checked for who may send it and what it may cause.

* All messages must come from this add-on (`sender.id`). Messages from extension pages must also come from the
  right page: `UPDATE_LISTS_NOW` (popup, settings), `ALLOW_HTTP` (the http warning page, whose own address names the
  host; "always" only where that page offered it, and not while the settings are locked), `ALLOW_DOWNLOAD`, `LINK`,
  `CLEAR_DOWNLOAD_ALERTS`, the tab-log, picker and password messages (popup only, with a whole tab number).
* Messages a web page's content script can send: `SIGNIN_PAGE` (at most 6 strings of 120 characters are used; it can
  only send its own tab to the warning page), `PWM_SAVE_OFFER` (top frame only; bounded and filtered as in section 5;
  never in private windows or sandboxed frames; at most once a minute per site and user name), `PICKER_ADD` (only
  with the one-time token of a picker the user started, top frame, a checked CSS selector, one element per start),
  `PICKER_DONE` (only ends the picker of its own tab).
* Nothing a web page sends can change a setting, allow a site or a download, or reach PW Mgr's passwords.
* Accepted as is: a sign-in guard result from a frame sends the whole tab to the warning page. A site that embeds a
  look-alike sign-in frame loses its page; that is the safer side.
* Result: no change needed. The per-tab request logger (built before) now has a filter (all, blocked, other sites),
  marks requests to other sites and counts them (0.2-13).
