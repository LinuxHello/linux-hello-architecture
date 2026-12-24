---
type: adr
subject: The names of the Prompt UI program (crate, program, AppArmor profile, systemd unit, polkit rule) and how the Agent starts it and knows it is its own
artifact: adr
status: accepted
owner: "@atterdag"
concepts: [prompt-ui, apparmor, systemd, polkit, cgroup, peer-credentials, presence, naming]
tags: [adr, naming, security]
sources: ["0014-agent-bus.md", "0020-presence-and-verification.md", "0021-pin-transport.md", "0022-crate-and-package-names.md", "0026-clients-reach-the-agent-directly.md", "0028-plasma-agent-backend.md", "0030-uhid-helper-names-and-agent-link.md", "../spikes/0120-resident-keys-presence-and-uv.md", "../spikes/0177-prompt-identity-in-the-users-session.md", "../spikes/0177-prompt-launch-by-the-system-manager.md", "../workspace.dsl", "https://github.com/LinuxHello/linux-hello/issues/175"]
date: 2026-12-11
---

# ADR-0034: The Prompt UI is the program `linuxhello-prompt`, started by the Agent as a system unit for one user

## Status

Accepted, 2026-12-22: option A, decided by the maintainer on [linux-hello#593](https://github.com/LinuxHello/linux-hello/issues/593). Proposed 2026-12-11 for [linux-hello#175](https://github.com/LinuxHello/linux-hello/issues/175). Names of programs, profiles and units are one-way doors (invariant 7 of linux-hello's `AGENTS.md`), so accepting this is the maintainer's decision. Amended 2026-12-22 (accepted, option A of [linux-hello#613](https://github.com/LinuxHello/linux-hello/issues/613)): systemd names the caller's unit, and a click counts only from a process the bus can pin; see *Amendment 2026-12-22*. Amended again 2026-12-22 (accepted, option A of [linux-hello#666](https://github.com/LinuxHello/linux-hello/issues/666)): on Ubuntu 24.04, polkit recognises the Agent by its account alone; see *Second amendment 2026-12-22*. Amended 2026-12-24 (accepted, option A of [linux-hello#735](https://github.com/LinuxHello/linux-hello/issues/735)): the window opens again when another window takes the keyboard just after it opened; see *Amendment 2026-12-24*.

## Context

When a website asks a passkey to sign, Linux Hello shows a small window, the [Prompt UI](../arc42/12-glossary.md#prompt-ui). It names the website and asks the person to confirm: a touch on the fingerprint reader, the PIN, or, on a machine without a sensor, a click. The [Agent](../arc42/12-glossary.md#agent), the Linux Hello system service that makes every decision, asks for this window before any signature ([ADR-0020](0020-presence-and-verification.md)).

Much about the window is already decided:

- It decides nothing. The proof that the person is there comes from the fingerprint sensor or from the PIN, which the Agent checks itself; the window displays and passes a PIN on ([ADR-0020](0020-presence-and-verification.md), [ADR-0021](0021-pin-transport.md)).
- It is a confined process: its own AppArmor profile, not dumpable, no `ptrace` (ADR-0020, point 3).
- It is drawn in QML with the shared Auth Prompt module, and reaches the Agent through compiled Rust, as the other Plasma screens do ([ADR-0028](0028-plasma-agent-backend.md)).
- Two spikes answered how the Agent can tell its own window from a copy. A program of the same user can take the window's AppArmor label with `aa-exec`, and can move itself into the window's control group when the window runs in the user's own systemd ([spike 0177](../spikes/0177-prompt-identity-in-the-users-session.md)). Started as a *system* unit by the Agent, through a narrow polkit rule, the window's control group cannot be entered by the user, so label and control group together identify it ([follow-up spike](../spikes/0177-prompt-launch-by-the-system-manager.md)).

Not yet decided, and needed before the window can be built: the names that packages, profiles, units and polkit rules carry, and the rules for starting the window and accepting its connection. Changing a name later breaks installed systems.

## Decision

**The Prompt UI is a Rust and QML program called `linuxhello-prompt`. The Agent starts it as the system unit `linuxhello-prompt@<uid>.service` and accepts a connection from it only when label and control group both match a unit it started (option A).**

1. **Names.**

   | What | Name |
   | :-- | :-- |
   | Crate and program | `linuxhello-prompt`, in `plasma/linuxhello-prompt/` of the Plasma workspace, installed as `/usr/libexec/linuxhello/linuxhello-prompt` |
   | AppArmor profile | `linuxhello-prompt`, with `attach_disconnected` |
   | systemd unit | `linuxhello-prompt@.service`, one instance per user, named by the uid; systemd puts it in `system-linuxhello\x2dprompt.slice` |
   | polkit rule | `51-linuxhello-prompt.rules` |

   The names follow the pattern of those that exist: `linuxhello-agent`, `linuxhello-ctap`, `linuxhello-greeter`. The program needs no account of its own: it runs as the user it asks (`User=%i`).

2. **Starting the window.** Only the Agent starts it, through systemd's `StartUnit` on the system bus. The polkit rule allows the Agent's own service (user `linuxhello`, unit `linuxhello-agent.service`, `NoNewPrivileges`, as in `50-linuxhello-agent.rules`) to start and stop `linuxhello-prompt@<uid>.service` for a uid of 1000 or more, and nothing else. The unit runs as `%i`, with `NoNewPrivileges=yes` and the profile above; the program refuses to run unless that profile confines it (invariant 3).

3. **Accepting the window.** The window reaches the Agent on the system bus, like every client ([ADR-0014](0014-agent-bus.md), [ADR-0026](0026-clients-reach-the-agent-directly.md)). The Agent accepts a call that only the window may make when all of these hold:
   - the caller's AppArmor label is `linuxhello-prompt`;
   - the caller's control group is `/system.slice/system-linuxhello\x2dprompt.slice/linuxhello-prompt@<uid>.service`, where `<uid>` is the caller's uid;
   - the Agent started that unit for a request that is still waiting. A window that someone else started, or that answers after its request ended, is refused.

   Property: `a_prompt_connection_is_accepted_only_from_the_unit_the_agent_started`.

4. **What this does not stop,** and the documentation says so: a program of the same user can end the window, or draw its own window that looks like it. It cannot make the Agent sign, because the window decides nothing (point 1 of ADR-0020).

*Example.* Alice signs in to a website with a passkey. The Agent receives the request from the uhid helper and starts `linuxhello-prompt@1000.service`. The window shows the website's name from the request and asks Alice to touch the sensor. It calls the Agent to say it is showing; the Agent reads its label and control group, finds the unit it started for this request, and accepts. The fingerprint match reaches the Agent from fprintd, not from the window, and the Agent signs. If another program of Alice's had called the Agent first, pretending to be the window, its control group would not have matched, and the Agent would have refused it.

### Options

| Option | Pros | Cons |
| :-- | :-- | :-- |
| **A. System unit `linuxhello-prompt@<uid>.service`, started by the Agent; label and control group checked** (chosen) | Tested in the follow-up spike; the user cannot enter a system control group, so the check cannot be forged by a same-user program; the Agent knows when a window should exist | Needs a polkit rule and a template unit; how the unit gets the session's display variables is not yet tested (below) |
| B. A unit in the user's own systemd, checked by label and control group | No polkit rule; the session's environment is there already | Spike 0177: a program started from the desktop can move into the window's control group and run under its profile, so the check stops mistakes only |
| C. The Agent accepts any caller with the label `linuxhello-prompt` | Simplest | Spike 0177: `aa-exec` gives any program of the user that label |

For the names, `linuxhello-presence` and `linuxhello-confirm` were considered. `prompt` matches the C4 component "Prompt UI" and the word the documentation already uses.

## Consequences

**Easier:**

- [linux-hello#175](https://github.com/LinuxHello/linux-hello/issues/175) can be split and briefed: the crate, the unit, the profile, the polkit rule and the Agent's peer check each have a name and a rule.
- The threat model keeps one line for the window: *a program of the same user can end the window or imitate it*; the risk that remains is a wrong name on screen, not a wrong signature.

**Harder:**

- One more polkit rule to install and review, and it needs polkit 125 or later for `subject.system_unit`; with an older polkit the Agent cannot start the window, and passkeys that need a prompt are refused. The second amendment below changes this for Ubuntu 24.04.
- One more profile and one more template unit, each with a test.
- The Agent must read a caller's control group, through the pid the bus reports. A pid can be reused between the bus call and the read; the brief must close that gap, for example with the process file descriptor (`ProcessFD`) the bus reports where the bus daemon offers it.

**Not decided here, settled in the briefs or a short spike:**

- How the unit gets the display variables of the user's session when several people are logged in. Reading them from logind is the first idea; it is not tested.
- Whether the unit ends with the user's session (`BindsTo` the user's runtime directory is one idea).
- Whether `PrivateNetwork=yes` lets a real Qt program reach the compositor's socket.
- The members of `Agent1` the window calls. They are added under [ADR-0014](0014-agent-bus.md) in the brief.

## Amendment 2026-12-22 (accepted): systemd names the caller's unit, and a click needs a pinned process

Decided by the maintainer on [linux-hello#613](https://github.com/LinuxHello/linux-hello/issues/613) (option A), on the evidence of [spike 0175](../spikes/0175-prompt-caller-check.md). It replaces how point 3 of the decision learns the caller's control group, and closes the gap that *Harder* names: a process number can be reused.

The spike found two things. The Agent's sandbox hides other users' processes, so the Agent cannot read their control group; systemd answers the same question. And the bus gives a *pidfd* (`ProcessFD`, a handle that keeps pointing at one process) on Ubuntu 26.04, but not on 24.04, where only the process number is known.

1. **The Agent asks systemd which unit the caller is in** and keeps its sandbox. The caller is the window only when that unit is `linuxhello-prompt@<uid>.service` for the caller's own uid. The label and the waiting request are checked as before.
2. **With `ProcessFD`** the Agent asks with that handle (`GetUnitByPIDFD`). The answer is about the process that called, and the window may do everything this ADR gives it.
3. **Without `ProcessFD`** the Agent asks with the process number (`GetUnitByPID`). The window is shown and may pass a PIN on, but **its click never counts as presence**. Presence must come from the fingerprint sensor or from the PIN, which the Agent checks itself.
4. **Anything that fails is a refusal:** no answer from systemd, no process number, another unit, another label.

| Option | Pros | Cons |
| :-- | :-- | :-- |
| **A. No click without a pinned process** (chosen) | Passkeys work on 24.04 with a sensor or the PIN; a reused process number cannot forge a click | On 24.04 a person without a sensor types the PIN instead of clicking |
| B. Refuse the window without a pinned process | One simple rule | No passkey prompt on 24.04 |
| C. Trust the process number | The same behaviour on both releases | A program of the same user that wins the race for a reused number could click |

**Easier:** the Agent's sandbox stays as it is, and one rule covers both releases.

**Harder:** the Agent's AppArmor profile needs two more calls to systemd, and the window must say why a click is not offered on a release without `ProcessFD`.

## Second amendment 2026-12-22 (accepted): on Ubuntu 24.04, polkit recognises the Agent by its account alone

Decided by the maintainer on [linux-hello#666](https://github.com/LinuxHello/linux-hello/issues/666) (option A). It changes point 2 of the decision for one release of Ubuntu.

[polkit](../arc42/12-glossary.md#polkit) is the Linux service that decides whether a program may do a privileged action. The Agent needs its permission for two things: to start and stop the passkey window, and to use the fingerprint reader for another account through fprintd, the service that reads fingerprint sensors. Linux Hello's rules give it only to a process that runs under the Agent's account `linuxhello` *and* in the Agent's own system service.

On Ubuntu 24.04 polkit (version 124) does not tell a rule which service a process is in: the field is always empty. So the rules answer nobody there. This was measured in a virtual machine ([linux-hello#664](https://github.com/LinuxHello/linux-hello/issues/664)): the window is refused, and with it every passkey.

1. **On Ubuntu 24.04 the two rules ask for the account alone.** They allow the same actions as the strict rules and nothing more: start and stop of `linuxhello-prompt@<uid>.service` for a person's account, and the three fprintd actions of `50-linuxhello-agent.rules`.
2. **Every other release keeps the strict rules.** The rules for 24.04 are files of their own with the same installed names, so a machine has one set or the other, never both.
3. **The rules for 24.04 become strict by themselves on a newer polkit,** one that reports the service. The service must then be the Agent's. So a rule left behind after an upgrade to a newer Ubuntu allows no other service. Tried in a virtual machine with polkit 127 on Ubuntu 26.04: a process of the account outside the Agent's service was refused.
4. **Nothing but the Agent runs under the account `linuxhello`.** On 24.04 this is now part of the protection. A new helper gets an account of its own.

| Option | Pros | Cons |
| :-- | :-- | :-- |
| **A. The account alone, on 24.04 only** (chosen) | Passkeys and fingerprints work on both releases | On 24.04, any program that gets into the Agent's account has these two rights too |
| B. Leave 24.04 without them | One strict rule everywhere | No passkeys and no fingerprints on 24.04 |
| C. A small root helper opens the window on 24.04 | The service is still checked | One more program with full rights to write and review |

**Easier:** both supported releases can show the passkey window and use the fingerprint reader.

**Harder:** two sets of rules to keep equal in what they allow, with a test that compares them. On 24.04 a program that has taken over the Agent's account, but runs outside its service, can open the window and use the reader. It cannot sign with that: the window decides nothing, and the keys stay behind the TPM.

## Amendment 2026-12-24 (accepted): the window takes the keyboard back

Decided by the Lead on [linux-hello#735](https://github.com/LinuxHello/linux-hello/issues/735), under the maintainer's instruction of 2026-12-24 that the Lead's recommendations stand; the maintainer reviews it when certifying. It adds how the window behaves on the screen, which the decision left open.

**The problem.** The first test with real browsers found it. A website asks for a passkey and the window opens. Up to two seconds later Chromium opens a box of its own, "Use your security key", and the desktop gives that box the keyboard. The person sees no Linux Hello, and who types the PIN anyway types it into the browser. Firefox draws its box inside its own window, so there the window kept the keyboard.

On [Wayland](https://wayland.freedesktop.org/), the system through which Linux desktops show windows, a program cannot ask for the keyboard. The desktop decides, and KDE's gives it to a window that has just opened.

1. **The window opens again when it loses the keyboard.** If another window takes the keyboard within five seconds of the request, the window hides and shows itself anew, which gives it the keyboard back. A PIN that was half typed is kept.
2. **At most three times.** After that, and after the five seconds, the window leaves the keyboard to the other one, so that a person can go elsewhere and two windows never fight for it.

| Option | Pros | Cons |
| :-- | :-- | :-- |
| **A. The window opens again** (chosen) | Works on Ubuntu 24.04 and 26.04, needs no package, a few lines in the window | For about a fifth of a second the other window has the keyboard; digits typed in that moment go there |
| B. *Layer shell*, the Wayland protocol with which a panel or a lock dialog asks for a place above all windows | The window is never covered | Tried on Ubuntu 26.04 (Plasma 6.6): the window stayed on top, but a window that opened later still got the keyboard, although layer shell was asked to hold it. The person then sees the PIN field while another program receives the PIN. Ubuntu 24.04 has no layer shell for Qt 6 |
| C. A window rule for KDE's window manager | Nothing to change in the window | A person's own rules replace it, and it works in KDE only. Not tried |

**Easier:** passkeys work in Chromium, on both supported releases of Ubuntu.

**Harder:** a short gap remains in which a digit can go to the wrong window. Closing it needs a desktop that lets a window hold the keyboard.
