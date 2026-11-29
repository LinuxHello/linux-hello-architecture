---
type: spike
subject: Can a Plasma shell package of Linux Hello's own, holding only a lock screen, show Linux Hello's live method tiles on KDE's lock screen and unlock with the PIN, without changing KDE's code?
artifact: spike
status: answered
owner: "@atterdag"
concepts: [kscreenlocker, lock-screen, plasma-shell-package, auth-prompt, agent-link, pam-linuxhello, plasma]
tags: [spike, plasma, ux]
sources: ["../notes/ui-proposals-2026-11.md", "../adr/0016-prompt-hosts.md", "../adr/0023-pam-module-and-login-failure.md", "../adr/0028-plasma-agent-backend.md", "0311-greetd-greeter.md", "https://github.com/LinuxHello/linux-hello/issues/343", "https://invent.kde.org/plasma/kscreenlocker/-/tree/Plasma/6.6", "https://invent.kde.org/plasma/plasma-workspace/-/tree/Plasma/6.6"]
date: 2026-11-29
issue: https://github.com/LinuxHello/linux-hello/issues/343
---

# Spike 0343: Linux Hello's lock screen as a Plasma shell package

This note answers whether Linux Hello can put its own picture of the sign-in methods on KDE Plasma's lock screen today, without asking KDE to change anything and without copying KDE's lock screen. It says what was built and run in a test machine, what worked, and what stands in the way of shipping it. After reading it you know why the answer is "partly", and what a slot that KDE adds to its lock screen would have to offer.

## Question

Linux Hello lets a person unlock their computer with a fingerprint, their face or a PIN. When the screen is locked, the person should see which of these are running: a tile per method that says "Reading finger…", "Not recognised" or "Waiting" for the PIN. The tiles are drawn by the *Auth Prompt*, a shared screen part written in QML (the language Plasma's screens are made of, see the [glossary](../arc42/12-glossary.md#qml)), and fed by the *Agent Link*, a small plugin that listens to the Linux Hello Agent, the system service that runs the methods ([ADR-0028](../adr/0028-plasma-agent-backend.md)).

KDE's lock screen, kscreenlocker, has no place for such tiles. The maintainer chose on 2026-11-21 to ask KDE for one (lock proposal C in [the UI proposals](../notes/ui-proposals-2026-11.md)), and until KDE adds it, to let the lock screen show only the text of Linux Hello's PAM module (lock proposal A). PAM, Pluggable Authentication Modules, is the Linux system through which the lock screen asks a module whether the person may unlock; `pam_linuxhello` is Linux Hello's module.

Writing a lock screen of our own is ruled out: on Wayland only the locker that the compositor (the program that draws every window; KWin on Plasma) trusts may lock the screen. Forking KDE's lock screen is ruled out too, because Linux Hello builds on its upstream projects rather than changing them (invariant 6 of the project). Reading kscreenlocker 6.6 suggested a third way. The lock screen's QML is not part of kscreenlocker: it comes from the *Plasma shell package*, the folder of QML files that gives Plasma its look ([glossary](../arc42/12-glossary.md#plasma-shell-package)). A shell package may hold only a lock screen and take everything else from Plasma's own package.

The question, to be answered yes or no: **can a Linux Hello shell package that holds only a lock screen show the live method tiles on Plasma 6.6 and unlock with the PIN, without changing KDE's code, and what does choosing that package do to the person's desktop?**

The answer decides whether Linux Hello can ship its tiles on the lock screen before KDE has a slot, and what the request to KDE for a slot ([linux-hello#320](https://github.com/LinuxHello/linux-hello/issues/320)) must contain.

## Time box

One working day, in the desktop test VM. It took one day.

## Method

**What was read.** kscreenlocker and plasma-workspace on KDE's `Plasma/6.6` branches (see *sources*): how the lock screen program `kscreenlocker_greet` picks its shell package (`greeter/greeterapp.cpp`, `settings/shell_integration.cpp`), and how `plasmashell`, the program that draws the desktop and panels, picks its own (`shell/shellcorona.cpp`).

**What was built** (spike code in the maintainer's workstation repository, never shipped):

- A shell package `io.github.LinuxHello.lockscreen` (`scripts/spike-0343/`). Its `metadata.json` names Plasma's own package as the one to take every missing file from (`X-Plasma-FallbackPackage: org.kde.plasma.desktop`) and declares `X-Plasma-APIVersion: 2`, without which kscreenlocker ignores it. It holds one file, `contents/lockscreen/LockScreen.qml`.
- That `LockScreen.qml` loads KDE's own lock screen whole, by its path in Plasma's package (`/usr/share/plasma/shells/org.kde.plasma.desktop/contents/lockscreen/LockScreenUi.qml`), so the field, the clock, the user switch, the keyboard layout and the on-screen keyboard all stay KDE's. It lays the Auth Prompt over the top of the screen, fed by the Agent Link, and it starts KDE's password service as soon as the screen appears. No KDE file is changed or copied.
- A test, `make vm-test-lock-screen-shell` (`scripts/vm-test-lock-screen-shell.sh`), which installs all of this in the VM, locks the screen, types on the VM's keyboard through QEMU's monitor (the control console of QEMU, the emulator that runs the VM) as a person would, saves screenshots and checks the lock screen's log.

**Where it ran.** The desktop test VM: Ubuntu 26.04 with Plasma 6.6.7 on Wayland (`plasma-workspace` and `kwin-wayland` 6.6.7-0ubuntu0.1), Qt 6.10.2, an emulated TPM (the Trusted Platform Module, the chip that guards the key the PIN opens), and Linux Hello from `main` of 2026-11-29 installed with `install.sh --lock-screen`. That puts `pam_linuxhello` into KDE's `kde` PAM service and keeps KDE's own fingerprint service off the sensor ([linux-hello#327](https://github.com/LinuxHello/linux-hello/issues/327)). The VM has no fingerprint reader and no camera; the Agent reports the face as "not recognised" and the fingerprint as "reading" until the attempt ends.

## Evidence

### How kscreenlocker and plasmashell choose a shell package (read in the source)

Both programs use the same rule. They read `[Shell] ShellPackage` from `~/.config/plasmashellrc`; when that entry is missing they use the environment variable `PLASMA_DEFAULT_SHELL`, and when that is missing too, `org.kde.plasma.desktop`. kscreenlocker then checks the package's `X-Plasma-APIVersion` and falls back to Plasma's package if it is lower than 2. If the package's lock screen fails to load, it shows a plain built-in lock screen, so a broken package cannot leave the screen unlocked. The `--shell` option of `kscreenlocker_greet` works only with `--testing`.

`plasmashell` keeps the layout of the desktop (the panels, the widgets, the wallpaper settings) in a file named after the package: `plasma-org.kde.plasma.desktop-appletsrc`. A different package name means a different, new file.

kscreenlocker is started by KWin, Plasma's compositor, and gets KWin's environment. `plasmashell` is a service of its own and does not.

### What the run showed

The run of 2026-11-29 (`make vm-test-lock-screen-shell`, third run) passed all eight checks. The first two runs failed only on mistakes in the test itself: greetd, the login service the VM uses to start Plasma, sometimes ends a session that starts right after the old one, and a process check matched its own command line. Both are fixed in the script.

| What was tried | What happened | Check |
| :-- | :-- | :-- |
| Choose the package in `plasmashellrc` and restart `plasmashell` | The desktop switched to the package too and started from a new, empty layout file (`plasma-io.github.LinuxHello.lockscreen-appletsrc`): the panel and its widgets were gone | PASS (`choosing_it_in_plasmashellrc_gives_plasmashell_a_new_empty_layout`) |
| Set `PLASMA_DEFAULT_SHELL=io.github.LinuxHello.lockscreen` only in KWin's service (a drop-in, a small file that adds to a systemd service's settings, for `plasma-kwin_wayland.service`) and start a new Plasma session | KWin had the variable and `plasmashell` did not | PASS (`kwin_has_the_variable_and_plasmashell_has_not`) |
| The same | The desktop kept its own layout and panel | PASS (`the_desktop_keeps_its_own_layout`) |
| Lock the screen | The lock screen came from Linux Hello's package: KDE's own lock screen with the three tiles over its top | PASS (`the_lock_screen_comes_from_linux_hellos_package`) |
| Look before any key is pressed | The tiles were live at once: PIN "Waiting", fingerprint "Reading finger…", face "Not recognised" with its card | PASS (`the_tiles_are_live_before_any_input`) |
| Type the right PIN in KDE's field | The screen unlocked | PASS (`the_right_pin_unlocks`) |
| Type a wrong PIN | The PIN tile said "Locked, 15 min" and its card "Too many wrong PINs"; the screen stayed locked and the account password was not asked | PASS (`a_wrong_pin_shows_on_the_pin_tile_and_does_not_unlock`) |
| Clear the lockout, restart the Agent, type the right PIN | The attempt in progress ended, the lock screen started a new one, and the PIN unlocked | PASS (`the_right_pin_unlocks_after_a_wrong_one`) |

The same steps were first tried by hand on the same day, which showed four more things.

1. **A PAM module from before [linux-hello#442](https://github.com/LinuxHello/linux-hello/pull/442) cannot unlock this way.** With the module the VM had at first, the Agent matched the PIN and reported success, but the module had already asked for the PIN a second time, and the lock stayed. This is bug [#441](https://github.com/LinuxHello/linux-hello/issues/441), fixed in `main`; with `main`'s module the PIN unlocked every time.
2. **The tiles cover KDE's clock.** KDE's lock screen lays out its own clock, picture, field and buttons, and has no room for anything else. A part laid over it cannot move KDE's parts aside, so the tiles sat on top of the clock and were hard to read on a bright wallpaper. Only KDE's own layout can make room: a slot, or a copy of KDE's `LockScreenUi.qml`, which is the fork this spike set out to avoid.
3. **KDE's line under the picture shows only the module's latest line.** After the wrong PIN it said "Touch the fingerprint sensor.", the line the module wrote while the fingerprint still ran; "Wrong PIN." reached the lock screen only when the attempt ended. The tiles and the card said what had happened. KDE's field keeps its "Password" placeholder, which a package cannot change without copying KDE's file.
4. **A stopped Agent comes back at once.** Stopping the Agent while the screen was locked ended the attempt; the tiles said "not reachable" at once, and the lock screen's next attempt started the Agent again within a second: the Agent is D-Bus activated, which means the message bus starts it as soon as a program calls it. So this run cannot show the lock screen without an Agent.

Two more things this needed, which a shipped version would need too. KDE's lock screen finds QML modules only in Qt's own folder (`/usr/lib/x86_64-linux-gnu/qt6/qml`), because nothing sets `QML_IMPORT_PATH` for it, so the Agent Link and the Auth Prompt had to be installed there, not in `/usr/lib/linuxhello/qml` where the greeter finds them. And KDE starts its password service only on the first key press or mouse move; the package calls `authenticator.startAuthenticating()` when the screen appears, so the face and fingerprint start the moment the screen locks, not when the person comes back.

## Answer

**Partly.** On Plasma 6.6 a Linux Hello shell package that holds only a lock screen works without changing KDE's code: KDE's lock screen shows Linux Hello's live method tiles from the moment it appears, the PIN unlocks, and a wrong PIN is refused. It is not fit to ship, for three reasons:

- **Choosing it.** The documented setting (`plasmashellrc`) also changes the desktop and loses the person's panels. The variable in KWin's environment leaves the desktop alone, but it is not a documented setting, it needs a new Plasma session, and a `ShellPackage` entry that a person or a global theme writes into `plasmashellrc` wins over it.
- **Placement.** The tiles cannot make room in KDE's layout; they cover the clock.
- **KDE's insides.** The package loads KDE's `LockScreenUi.qml` by its path and copies the names KDE's file expects of its parent (`root.notification`, `clearPassword`, `viewVisible`). None of this is an interface KDE promises; any Plasma release may change it.

So lock proposal C stays as decided: the tiles go into a slot that KDE adds to its lock screen ([linux-hello#320](https://github.com/LinuxHello/linux-hello/issues/320), then [#321](https://github.com/LinuxHello/linux-hello/issues/321)), and until then the lock screen shows the module's text (lock proposal A, ADR-0016 amendment of 2026-11-21). The spike gives the request to KDE three concrete needs: a place in the layout above the field, a way to start the password service when the screen appears, and the field's placeholder taken from the module's question. The package can serve as a demonstration for the prototype, chosen by hand in a test machine, but nothing installs it.

In one sentence: a shell package can put Linux Hello's live tiles on KDE's lock screen today and unlock with the PIN, but only by leaning on KDE's internal files and an undocumented variable, with tiles laid over KDE's clock, so Linux Hello still waits for KDE's slot.
