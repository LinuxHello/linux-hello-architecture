---
type: note
subject: What Linux Hello asks KDE for, a place in Plasma's lock screen for another program's sign-in part, and the text of that request
artifact: note
status: draft
owner: "@atterdag"
concepts: [kscreenlocker, lock-screen, upstream, pam-conversation, auth-prompt, plasma]
tags: [ux, plasma, upstream, proposal]
sources: ["../adr/0016-prompt-hosts.md", "../spikes/0343-lock-screen-shell-package.md", "ui-proposals-2026-11.md", "https://github.com/LinuxHello/linux-hello/issues/320", "https://invent.kde.org/plasma/kscreenlocker/-/tree/Plasma/6.8/greeter", "https://invent.kde.org/plasma/plasma-desktop/-/tree/Plasma/6.8/desktoppackage/contents/lockscreen"]
date: 2026-12-04
issue: https://github.com/LinuxHello/linux-hello/issues/320
---

# A slot in KDE's lock screen: the request to KDE

Linux Hello lets a person unlock their Linux desktop with a PIN, a fingerprint or their face. On KDE Plasma's lock screen it would like to show the person which of these is running right now: "Reading finger…", "Not recognised", "Waiting for your PIN". KDE's lock screen has no place where another program can show that. Linux Hello does not write a lock screen of its own, and it does not copy KDE's. Instead it asks KDE to add such a place, a *slot*. This note says what Linux Hello needs from the slot and why, what KDE's lock screen offers today, and gives the text of the request the maintainer sent to KDE. After reading it you know what is being asked, what is not, and what happens after the answer.

## Where this stands

- **Decided:** Linux Hello's prompt goes into a slot in KDE's lock screen, and the request is made now. The maintainer chose this on 2026-11-21 (lock proposal C of [the UI proposals](ui-proposals-2026-11.md)), and it is recorded in the amendment of that date to [ADR-0016](../adr/0016-prompt-hosts.md), the decision about which screens show Linux Hello's prompts.
- **Built and tested:** a stop-gap that needs no change from KDE. It puts Linux Hello's tiles over KDE's lock screen and unlocks with the PIN. It works in a test machine but is not fit to ship, because it covers KDE's clock and leans on KDE files that may change in any release ([spike 0343](../spikes/0343-lock-screen-shell-package.md), a one-day experiment of 2026-11-29).
- **Sent:** the request below, on 2026-12-22, as [KDE bug 530758](https://bugs.kde.org/show_bug.cgi?id=530758).
- **Open:** KDE's answer, recorded under *Outcome* once it comes.

## The parts involved

A lock screen asks whether a person may unlock through PAM, Pluggable Authentication Modules, the Linux system that lets a program check a person without knowing how. The program, here KDE's lock screen, runs a *PAM service*: a short list of modules in `/etc/pam.d/`. Each module talks to the person through the *PAM conversation* ([glossary](../arc42/12-glossary.md#pam-conversation)): questions to answer, such as "PIN:", and lines of text marked as information or error. `pam_linuxhello` is Linux Hello's module.

KDE's lock screen is two pieces. **kscreenlocker** ([glossary](../arc42/12-glossary.md#kscreenlocker)) is the program that holds the lock and runs PAM; KWin, KDE's compositor (the program that draws every window), starts it and trusts it. Its screen is drawn in QML, Qt's language for user interfaces ([glossary](../arc42/12-glossary.md#qml)). Those QML files live in the **Plasma shell package** ([glossary](../arc42/12-glossary.md#plasma-shell-package)), which belongs to KDE's `plasma-desktop` project.

On Linux Hello's side, the **Auth Prompt** is a shared QML part that draws one tile per method and its state. The **Agent Link** is a small plugin, written in Rust, through which the Auth Prompt follows the Linux Hello Agent (Linux Hello's system service, which runs the methods) over D-Bus, the Linux desktop's message bus ([ADR-0028](../adr/0028-plasma-agent-backend.md), [glossary](../arc42/12-glossary.md#auth-prompt)). The login screen that Linux Hello writes for greetd uses the same two parts, so a slot in the lock screen would give the person one look at login and at unlock.

## What KDE's lock screen offers today

Read on 2026-12-04 in KDE's source: kscreenlocker's `greeter/` on the branches `Plasma/6.6` and `Plasma/6.8`, and the lock screen's QML in `plasma-desktop`'s `desktoppackage/contents/lockscreen/` on `Plasma/6.8` and `master`.

**Plasma 6.6** runs the password service `kde` and, beside it, separate services for the fingerprint (`kde-fingerprint`) and a smartcard. It draws a password field and one line of text for the messages of all of them. Spike 0343 found that the line shows only the latest message, and that the field's placeholder is always "Password".

**Plasma 6.8** adds a list of *unlock methods* (KDE calls them authenticators, not to be confused with the passkey [authenticator](../arc42/12-glossary.md#authenticator)): Password, Smartcard, Fingerprint, Face and Universal 2nd Factor (a USB security key). Each has its own PAM service (`kde`, `kde-smartcard`, `kde-fingerprint`, `kde-face`, `kde-u2f`) and a button on the lock screen. The person picks one at a time. Every method except Password is off unless `kscreenlockerrc`, KDE's settings file for the lock screen, turns it on under `[Authenticators]`. A setting under `[UI]`, `ShowPromptInRegularAuthenticator`, makes the lock screen show the questions of the Password method's PAM modules, which are hidden by default. The list is built in kscreenlocker's code (`greeter/pamauthenticatormodel.cpp`); a program cannot add a method to it.

In both versions the lock screen starts PAM when its screen becomes visible, which is at the first key press or mouse move, and stops it when the screen fades out. Nothing in the layout can be filled by another program.

## What Linux Hello needs, and why

Each need comes from the stop-gap in spike 0343 or from the decision in ADR-0016.

1. **A place in the layout, above the password field.** The tiles say which methods are running. Laid over KDE's screen they cover the clock, because only KDE's own layout can make room.
2. **The part sees the PAM conversation of its method and can answer it.** `pam_linuxhello` runs the PIN, the fingerprint and the face at once, in one conversation. When the finger matches, the module waits for the question "PIN (or use the fingerprint sensor or the camera, then press Enter):" to be answered. The part answers it with an empty line so the person does not have to press Enter.
3. **The part can set the field's placeholder.** The field says "Password", but the person types a PIN. A wrong word in the one field a person must use is a real cost: people type their account password and are refused.
4. **PAM can start when the screen locks, not at the first key press.** A face or a fingerprint is quickest when it is already running as the person sits down. KDE's 6.8 code already has a timer that keeps PAM running while the screen is visible; the change would be when it starts. This is optional per method, because a camera that runs while nobody is there costs power and may surprise people.
5. **Choosing it is a system setting.** Linux Hello's installer, run as root, turns the slot on; nothing in a person's own settings does. A program running as the person can already replace the whole lock screen's look through `~/.config/plasmashellrc` (spike 0343), so this does not close that door; it only keeps the slot from becoming a second one.

Not asked for: any change to how kscreenlocker holds the lock, decides success or talks to KWin. The part cannot unlock by itself. It can only answer the PAM conversation, and the screen unlocks only when the PAM service succeeds, as today.

## The request

The text below is written for KDE's Plasma developers, who do not know Linux Hello. It builds on 6.8's list of unlock methods rather than on a new mechanism. The maintainer sends it; where is open (see *How it is sent*).

> **Lock screen: let an unlock method bring a QML part of its own**
>
> Plasma 6.8's lock screen has a list of unlock methods (Password, Smartcard, Fingerprint, Face, U2F), each a PAM service with an icon, a tooltip and a few flags in `PAMAuthenticatorDescriptor`. We would like to propose a small extension so that a method can bring its own QML part, and we offer to write the merge requests.
>
> **Who we are.** Linux Hello (LGPL-3.0-or-later, <https://github.com/LinuxHello/linux-hello>) is a PAM module and a system service that unlock a desktop with a PIN that the computer's TPM chip checks, a fingerprint (through fprintd) or the face (through Howdy). Its PAM module runs all three at once in one PAM conversation, so one service covers every method.
>
> **What we see today.** With `pam_linuxhello` in the `kde` service, the lock screen works, and with `ShowPromptInRegularAuthenticator=true` the module's questions are shown. But the person only sees text: one line at a time, with no way to tell that the fingerprint is still being read while the face has already failed. The field says "Password" while the person types a PIN, and PAM starts only at the first key press, so the face and the fingerprint start only then.
>
> **What we propose.**
>
> 1. Two optional fields in `PAMAuthenticatorDescriptor`: a QML component (a module URI and a type name, such as `io.github.LinuxHello.AuthPrompt` and `LockScreenPart`) and a placeholder text for the password field.
> 2. In `MainBlock.qml`, a `Loader` above the password field that loads the selected method's component, if it has one. It receives the `authenticator` object, so it can read `prompt`, `promptForSecret`, `infoMessage` and `errorMessage` and call `respond()`. Its height comes from the component, so the layout makes room for it.
> 3. An optional flag in the descriptor to start authenticating when the screen locks rather than when it first becomes visible.
> 4. A way for a system package to add a method to the list: for example a file in `/usr/share/kscreenlocker/authenticators/` or under `/etc/xdg/kscreenlockerrc`, naming the PAM service, the icon, the tooltip and the fields above. Only files outside the user's home are read, so a program running as the user cannot add code to the lock screen.
>
> If the component fails to load, the lock screen behaves as it does today: the `Loader` stays empty and the password field works. The component never decides the result; the PAM service does.
>
> **Questions for you.** Is the descriptor the right place, or would you rather keep the list fixed and let a package replace only the Password method's part? Is loading a QML module from the system QML directory acceptable in the greeter, and which module paths should it allow? Should the start-on-lock flag exist at all?
>
> We have a working stop-gap that lays our part over the 6.6 lock screen from a shell package. It shows the need but leans on files that are not an interface, so we would rather do it properly with you.

## How it was sent

Under the maintainer's own name, as a wishlist report on KDE's bug tracker, bugs.kde.org, in the product plasmashell, component *Screen locking*: [bug 530758](https://bugs.kde.org/show_bug.cgi?id=530758). KDE has closed the older kscreenlocker product to new reports. The report's title is the bold first line of the request above.

Two steps may follow:

1. A short message in the Plasma developers' Matrix room that links the report and asks whether the shape is acceptable before anyone writes code. Not sent.
2. If KDE agrees, merge requests on invent.kde.org: one for kscreenlocker (the descriptor, the start flag and the system list) and one for plasma-desktop (the `Loader` and the placeholder). Linux Hello writes them, following invariant 6 of the project: changes to other projects go to them as contributions, not into a fork.

## Outcome

Filled in when KDE answers: the link to the report or discussion, the date, what KDE said, and what Linux Hello does next. Until then the lock screen shows the module's text through the `kde` service (point 7 of ADR-0016's amendment of 2026-11-21), and the work of putting the Auth Prompt into the slot ([linux-hello#321](https://github.com/LinuxHello/linux-hello/issues/321)) waits for this.

| Date | Where | What KDE said | What follows |
| :-- | :-- | :-- | :-- |
| 2026-12-22 | [KDE bug 530758](https://bugs.kde.org/show_bug.cgi?id=530758) | No answer yet | The Lead watches the report |
