---
type: adr
subject: The names of the uhid helper (crate, program, account, profile, unit, bus name, udev rules) and how the Agent tells it to create and remove the virtual security key
artifact: adr
status: accepted
owner: "@atterdag"
concepts: [virtual-ctap, uhid, uhid-helper, d-bus, bus-policy, udev, apparmor, naming]
tags: [adr, naming, security]
sources: ["0005-provider-path.md", "0012-dbus-names.md", "0014-agent-bus.md", "0025-virtual-key-per-user-session.md", "../spikes/0094-virtual-ctap-end-to-end.md", "../spikes/0121-uhid-helper-privilege.md", "../spikes/0138-virtual-ctap-session-binding.md", "../workspace.dsl", "https://github.com/LinuxHello/linux-hello/issues/531"]
date: 2026-12-08
---

# ADR-0030: The uhid helper is called `linuxhello-ctap`, and the Agent tells it over the system bus when to create the virtual key

## Status

Accepted, 2026-12-09: option A, decided by the maintainer on [linux-hello#540](https://github.com/LinuxHello/linux-hello/issues/540). The input rule's number corrected to 72 the same day ([linux-hello#541](https://github.com/LinuxHello/linux-hello/issues/541)). Proposed 2026-12-08 for [linux-hello#531](https://github.com/LinuxHello/linux-hello/issues/531).

## Context

Browsers already know how to use a USB [security key](../arc42/12-glossary.md#security-key), so Linux Hello pretends to be one ([ADR-0005](0005-provider-path.md)). A small program, the [uhid helper](../arc42/12-glossary.md#uhid-helper), creates that key in software through `/dev/uhid`, a Linux interface for making such devices. The browser then sends the key requests in CTAP2, the protocol browsers speak to security keys. The helper passes them on to the [Agent](../arc42/12-glossary.md#agent), the Linux Hello background service that makes every decision, and to the providers that hold the keys. In the C4 model (`workspace.dsl`) the helper is the container "Virtual CTAP Authenticator".

Much about the helper is already decided:

- It is a separate, small program with its own AppArmor profile; the Agent stays unprivileged and talks to it over D-Bus ([ADR-0005](0005-provider-path.md)).
- It runs as an account of its own, may open `/dev/uhid` through a udev rule that grants that account access, and has no access to the TPM or the user's files ([spike 0121](../spikes/0121-uhid-helper-privilege.md)). A second udev rule hides any input device made through `uhid` from the desktop, so a compromised helper cannot type into a session.
- It writes `linuxhello-uid-<uid>` into each key's `uniq` field, so that the rule `71-linuxhello-session-key.rules` gives the key's device file to that one user. The Agent decides when a user's key exists: only while that user's session is in front on its seat and unlocked ([ADR-0025](0025-virtual-key-per-user-session.md)).
- It reaches the Agent on the system bus, like every other client ([ADR-0014](0014-agent-bus.md)), and every bus name starts with `io.github.LinuxHello.` ([ADR-0012](0012-dbus-names.md)).

Two things are still open, and the helper cannot be built without them:

1. **Its names.** The crate, the program, the system account, the AppArmor profile, the systemd unit, a bus name if it has one, and the two udev rule files. Packages, bus policies and profiles all carry these names, so changing one later breaks installed systems.
2. **How the Agent tells the helper to create or remove a user's key.** ADR-0025 says the Agent decides this; it does not say how the message gets to the helper.

## Decision

**The helper is called `linuxhello-ctap` everywhere, and it serves a small interface on the system bus that only the Agent's account may call (option A for the link).**

1. **Names.**

   | What | Name |
   | :-- | :-- |
   | Crate and program | `linuxhello-ctap`, installed as `/usr/libexec/linuxhello/linuxhello-ctap` |
   | System account and group | `linuxhello-ctap` |
   | AppArmor profile | `linuxhello-ctap` |
   | systemd unit | `linuxhello-ctap.service` |
   | Bus name, interface and object path | `io.github.LinuxHello.Ctap1`, `/io/github/LinuxHello/Ctap1` |
   | udev rule that lets the helper open `/dev/uhid` | `70-linuxhello-uhid.rules` |
   | udev rule that hides input devices made through `uhid` | `72-linuxhello-uhid-input.rules`: it must run after systemd's `71-seat.rules`, which tags every input device for the seat, and before `73-seat-late.rules`, which acts on the tags (spike 0121, evidence 6; corrected on [linux-hello#541](https://github.com/LinuxHello/linux-hello/issues/541)) |

   `ctap` names what the program does, speak CTAP2 for Linux Hello, and matches the container's name. It follows the pattern of the names that exist: `linuxhello-agent`, `linuxhello-tpm-provider`, `linuxhello-face-helper`.

2. **The link from the Agent to the helper.** The helper owns `io.github.LinuxHello.Ctap1` on the system bus and offers two calls: `CreateKey(uid)` and `RemoveKey(uid)`. Its bus policy lets only the Agent's account (`linuxhello`) call them. The helper keeps at most one key per uid, and only the keys the Agent asked for. When the helper starts, it creates no key until the Agent asks. When the Agent starts, it removes or creates keys to match what logind says.

3. **The link from the helper to the Agent** stays as ADR-0014 decides: the helper is a client of `io.github.LinuxHello.Agent1` on the system bus.

*Example.* Alice unlocks her session. The Agent sees in logind that her session is in front and unlocked, and calls `CreateKey(1000)` on `io.github.LinuxHello.Ctap1`. The helper creates a key with `uniq` = `linuxhello-uid-1000`, and the rule gives its file to Alice. Alice locks the screen; the Agent calls `RemoveKey(1000)` and the key is gone. If any other program calls `CreateKey`, the bus refuses the call before it reaches the helper.

### Options for the names

| Option | Pros | Cons |
| :-- | :-- | :-- |
| **`linuxhello-ctap`** (chosen) | Short; names the protocol, which stays the same whatever the transport; matches the container "Virtual CTAP Authenticator" | "CTAP" means nothing to most users; it appears to them only in package and process lists |
| `linuxhello-uhid-helper` | Says exactly how it works today; the word the spikes use | Names the mechanism: if the key is ever offered through another kernel interface, the name is wrong |
| `linuxhello-security-key` | The words users see in the browser | Long; reads as if it were a key rather than the program that offers one |

### Options for the link from the Agent to the helper

| Option | Pros | Cons |
| :-- | :-- | :-- |
| **A. The helper serves `CreateKey` and `RemoveKey`, callable only by the Agent's account** (chosen) | The Agent gets an answer and knows whether the key exists; the bus policy, which [ADR-0014](0014-agent-bus.md) already relies on, keeps every other caller out; tested the same way as the Agent's own bus policy | The helper has a bus name and accepts incoming calls, a little more for an attacker to aim at |
| B. The helper owns no bus name and follows a signal or property of the Agent that names the user whose key should exist | No incoming calls to the helper | The helper must check that each signal really comes from the Agent's name; the Agent cannot tell whether the key was made; after either side restarts, the two have to agree again without a call to do it |
| C. The helper follows logind itself | No link needed | Contradicts ADR-0025, which gives the decision to the Agent; puts logic in the program that is meant to be smallest |

## Consequences

**Easier:**

- The helper ([linux-hello#531](https://github.com/LinuxHello/linux-hello/issues/531)) can be built: the brief can name its crate, files and interface.
- The bus policy for `Ctap1` is one rule (only `linuxhello` may call), tested like the Agent's.
- The Agent's logind work ([linux-hello#533](https://github.com/LinuxHello/linux-hello/issues/533)) has a call to make and an error to handle.

**Harder:**

- A second bus name and a second bus policy file to ship and keep in step with the code.
- The helper takes incoming calls. Its bus policy must be tested to refuse every account but the Agent's, and the helper must refuse a uid it cannot name a user for.
- Changing any of these names after the first release breaks installed systems.

**Not decided here:** how CTAP2 requests travel from the helper to the Agent and the providers (the calls on `Agent1`), and the helper's systemd sandbox settings beyond what spike 0121 tested. Those belong to the helper's brief.
