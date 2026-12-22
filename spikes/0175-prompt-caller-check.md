---
type: spike
subject: Whether the confined Agent can check which unit a calling process is in, and on which Ubuntu releases the check can be pinned to one process
artifact: spike
status: answered
owner: "@atterdag"
concepts: [prompt-ui, agent, sandbox, procfs, systemd, d-bus, pidfd, peer-credentials]
tags: [spike, security]
sources: ["0177-prompt-launch-by-the-system-manager.md", "../adr/0034-prompt-ui-program.md", "https://github.com/LinuxHello/linux-hello/issues/175", "https://github.com/LinuxHello/linux-hello/issues/613"]
date: 2026-12-22
issue: https://github.com/LinuxHello/linux-hello/issues/175
---

# Spike: Can the confined Agent check where its prompt window runs?

## Question

When a website asks a passkey to sign, Linux Hello shows a small window, the [Prompt UI](../arc42/12-glossary.md#prompt-ui). The [Agent](../arc42/12-glossary.md#agent), the Linux Hello background service that makes every decision, must be able to tell its own window from another program of the same user that pretends to be it. [ADR-0034](../adr/0034-prompt-ui-program.md) decides how: the window runs as a systemd *system* unit, and the Agent checks that the calling process is in that unit's *control group*, the group the kernel keeps a unit's processes in.

The ADR assumes the Agent reads the group from `/proc/<process number>/cgroup`, a file the kernel offers for every process. The experiment behind it ([follow-up of spike 0177](0177-prompt-launch-by-the-system-manager.md)) used a stand-in for the Agent that ran as root. The real Agent is not root, and its systemd unit hides other users' processes from it (`ProtectProc=invisible`). So this note asks:

1. Can the Agent, with its sandbox, read that file for another user's process?
2. If not, can it ask systemd which unit a process is in?
3. Can it be sure that the process it asks about is the one that called? A process number is reused after a process ends. A *pidfd* is a handle that keeps pointing at one process; D-Bus, the message bus the window calls the Agent over, can hand it out as `ProcessFD`.

## Method

Both test VMs, Ubuntu 24.04 and 26.04, on 2026-12-22. A process of an ordinary user `lhb` sleeps. A system user `lhagent` stands in for the Agent and is started with `systemd-run`, once without and once with `ProtectProc=invisible`, `ProcSubset=pid` and `NoNewPrivileges=yes`. The commands, where `$P` is the sleeping process and `H` holds `--wait --pipe -p User=lhagent`:

```bash
systemd-run $H cat /proc/$P/cgroup
systemd-run $H -p ProtectProc=invisible -p ProcSubset=pid -p NoNewPrivileges=yes cat /proc/$P/cgroup
systemd-run $H -p ProtectProc=invisible -p ProcSubset=pid -p NoNewPrivileges=yes busctl call org.freedesktop.systemd1 /org/freedesktop/systemd1 org.freedesktop.systemd1.Manager GetUnitByPID u $P
busctl introspect org.freedesktop.systemd1 /org/freedesktop/systemd1 org.freedesktop.systemd1.Manager
dbus-send --system --print-reply --dest=org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus.GetConnectionCredentials string:org.freedesktop.systemd1
```

## Evidence

| Check | Ubuntu 24.04 | Ubuntu 26.04 |
| :-- | :-- | :-- |
| D-Bus and systemd versions | 1.14.10, 255.4 | 1.16.2, 259.9 |
| Read `/proc/<pid>/cgroup` without the sandbox | works | works |
| Read it with the sandbox | `No such file or directory` | `No such file or directory` |
| `GetUnitByPID` with the sandbox | answers with the unit | answers with the unit |
| systemd offers `GetUnitByPIDFD` (introspection) | yes | yes |
| The bus gives `ProcessFD` | **no** | yes |

## Answer

In one sentence: the confined Agent cannot read another user's control group, it can ask systemd for the unit instead, and only on Ubuntu 26.04 does the bus give it the handle that pins that question to the caller.

- **Ask systemd, do not relax the sandbox.** The unit that systemd reports carries the same fact as the control group that ADR-0034 names, and the Agent keeps `ProtectProc=invisible`.
- **On 26.04** the Agent passes the bus's `ProcessFD` to `GetUnitByPIDFD`, so no process number is involved.
- **On 24.04** only the process number is available. What the Agent may then accept from the window is a security choice for the maintainer ([linux-hello#613](https://github.com/LinuxHello/linux-hello/issues/613)).

**Not tested:**

- A call of `GetUnitByPIDFD` with a real pidfd; only its presence was seen, because `busctl` cannot send one.
- The same calls under the Agent's AppArmor profile, which needs a new rule for them.
- A process inside `linuxhello-prompt@<uid>.service` itself; the sleeping process was in a login session.

## Consequences

- ADR-0034, point 3, needs an amendment that names systemd as the source of the unit. It is written with the answer to linux-hello#613, so that the maintainer accepts one change.
- The part of the prompt that reads a caller ([linux-hello#175](https://github.com/LinuxHello/linux-hello/issues/175)) is not briefed until then. Starting and stopping the unit does not depend on it.
- The decision function built for the first version takes the control group as text. It changes to take the unit that systemd reports.
