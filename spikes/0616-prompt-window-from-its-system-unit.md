---
type: spike
subject: Whether the prompt window reaches the user's display from its system unit, and ends with the session
artifact: spike
status: answered
owner: "@atterdag"
concepts: [prompt-ui, systemd, wayland, qt, plasma, session]
tags: [spike, m0, security]
sources: ["../adr/0034-prompt-ui-program.md", "0177-prompt-launch-by-the-system-manager.md", "https://github.com/LinuxHello/linux-hello/issues/616", "https://github.com/LinuxHello/linux-hello/issues/175"]
date: 2026-12-22
issue: https://github.com/LinuxHello/linux-hello/issues/616
---

# Spike: Can the prompt window reach the display from its system unit, and end with the session?

## Question

The prompt is the small window in which a person confirms that a passkey may be used. The Linux Hello background service (the Agent) starts it as a *system* unit, `linuxhello-prompt@<uid>.service`, that runs as that person ([ADR-0034](../adr/0034-prompt-ui-program.md)). A system unit does not inherit anything from the person's desktop session. ADR-0034 left three points open:

1. How does the window learn which display to draw on?
2. Can a real window still draw when the unit has no network (`PrivateNetwork=yes`)?
3. Does the unit end when the person's session ends?

## Time box

Half a day; done in one session.

## Method

`make vm-test-prompt-display` in the private workstation repository, in an Ubuntu 26.04 virtual machine with a KDE Plasma session on Wayland (the protocol by which a program asks the compositor, here KWin, to show a window). The window is a small Qt Quick program. The script runs it in a minimal unit and in the unit file that `linux-hello` ships (with the program swapped and the AppArmor profile taken out, because neither exists yet). Run of 2026-12-22: all checks passed, and screenshots show the window.

## Evidence

1. **No network is needed.** With `PrivateNetwork=yes` the unit had its own network namespace and the window was drawn on the session's screen. The compositor's socket is a file in `/run/user/<uid>`, which a network namespace does not hide.
2. **The display name.** logind, the service that keeps track of sessions, reported no display for the person's sessions. Plasma's name, `wayland-0`, is in the environment of the person's own service manager. With `WAYLAND_DISPLAY` unset, the Wayland library used `wayland-0` and the window appeared. With a wrong name, no window appeared.
3. **The shipped unit draws nothing as it is.** It sets no `XDG_RUNTIME_DIR` (the variable that names `/run/user/<uid>`), and Qt then tries X11 and ends. Adding `XDG_RUNTIME_DIR` alone does not help. With `Environment=XDG_RUNTIME_DIR=/run/user/%i` **and** `Environment=QT_QPA_PLATFORM=wayland`, the window appears, with the rest of the unit's restrictions unchanged.
4. **Ending with the session.** A unit with no dependency, running a program that does not use the display, was still running after the person's last session ended. With `Requisite=`, `PartOf=` and `After=user-runtime-dir@%i.service` it was stopped. With `Requisite=`, starting the unit for a user with no session failed and created nothing. With `BindsTo=` it created a runtime directory for that user, which is unwanted.
5. A window with no dependency ended by itself with an error when the session ended, because its compositor went away. That depends on the program not reconnecting; Plasma sets `QT_WAYLAND_RECONNECT=1` for its own programs.

## Answer

Yes. The unit needs `XDG_RUNTIME_DIR=/run/user/%i` and `QT_QPA_PLATFORM=wayland`, can leave `WAYLAND_DISPLAY` unset, can keep `PrivateNetwork=yes`, and ends with the session with `Requisite=` and `PartOf=` on `user-runtime-dir@%i.service`.

**Limits of the answer:**

- A session whose Wayland socket is not called `wayland-0` gets no window, so the passkey request is refused. The Agent cannot read the right name from logind.
- The socket is a file that belongs to the person, so another program of theirs could replace it and show the window through a compositor of its own. It could then change what the window shows, or read a PIN typed into it. ADR-0034 (point 4) already says that such a program can draw its own look-alike window; the window still decides nothing.

**Not tested:** Ubuntu 24.04; X11 sessions; the AppArmor profile (not written); the real program; two people logged in at once; fast user switching. The window logged graphics warnings from the virtual machine and could not write a shader cache, because the unit hides home directories.

## Consequences

The unit that ships today needs the two variables and the session dependency; this is a change in `linux-hello` with a test of the unit file. The brief for the `linuxhello-prompt` program can assume a Wayland window with no network. ADR-0034 does not change.
