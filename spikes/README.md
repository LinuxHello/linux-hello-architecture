---
type: index
subject: Index of Milestone 0 spikes
artifact: spike-index
status: active
owner: "@atterdag"
concepts: [spikes]
tags: [spike, m0, index]
sources: []
date: 2026-11-07
---

# Spikes

| Spike | Answer | Issue |
| :-- | :-- | :-- |
| [0005: credentialsd provider API and portal on KDE Plasma](0005-credentialsd-provider-api.md) | No, not at v0.3.1; see [ADR-0005](../adr/0005-provider-path.md) | [#5](https://github.com/LinuxHello/linux-hello/issues/5) |
| [0006: Browser WebAuthn through the portal (Firefox, Chromium)](0006-browser-webauthn-portal.md) | Partly: no stock browser calls the portal; only add-ons and an experimental Firefox build | [#6](https://github.com/LinuxHello/linux-hello/issues/6) |
| [0007: PAM module publishes method state over the Agent's D-Bus API](0007-pam-dbus-method-state.md) | Partly: only the system bus is reachable in every PAM context; the Agent must serve the PAM module there (needs an ADR) | [#7](https://github.com/LinuxHello/linux-hello/issues/7) |
| [0013: Licences of libwebauthn, KeePassXC, fprintd and Howdy](0013-upstream-licences.md) | Yes: all fit C2 and C3 | [#13](https://github.com/LinuxHello/linux-hello/issues/13) |
| [0008: Howdy interface for live preview, enrolment and test](0008-howdy-interface.md) | Partly: match as a subprocess, enrolment as a root CLI, no preview or detection results | [#8](https://github.com/LinuxHello/linux-hello/issues/8) |
| [0009: Third-party prompt in the Plasma login manager and kscreenlocker](0009-plasma-prompt-component.md) | Partly: no slot in either; one shared QML module can serve all hosts (needs ADRs) | [#9](https://github.com/LinuxHello/linux-hello/issues/9) |
| [0010: Extension point in KDE's Users settings module](0010-kcm-users-extension-point.md) | No: own settings page next to Users | [#10](https://github.com/LinuxHello/linux-hello/issues/10) |
| [0011: Change the TPM root key's authorisation in place with tss-esapi](0011-tpm-root-key-change-auth.md) | Yes on swtpm, if the root key is a non-primary child; hardware TPM untested | [#11](https://github.com/LinuxHello/linux-hello/issues/11) |
| [0012: Camera streams RGB and IR at the same time](0012-camera-rgb-ir-concurrent.md) | Partly: unreliable together on the BRIO; one camera tested | [#12](https://github.com/LinuxHello/linux-hello/issues/12) |
| [0014: Trademark risk of the name Linux Hello](0014-name-trademark-risk.md) | Partly: moderate risk next to WINDOWS HELLO; not legal advice | [#14](https://github.com/LinuxHello/linux-hello/issues/14) |
| [0031: credentialsd with the patched portal and its GTK backend on Plasma](0031-credentialsd-portal-on-plasma.md) | Not planned: ADR-0005 does not use credentialsd | [#31](https://github.com/LinuxHello/linux-hello/issues/31) |
| [0094: End-to-end passkey through a virtual CTAP authenticator and the TPM](0094-virtual-ctap-end-to-end.md) | Yes for non-resident credentials without user verification: stock libfido2, Chromium 156 and Firefox 157 work; roaming-key presentation; discoverable credentials, UV and presence prompts still to build | [#94](https://github.com/LinuxHello/linux-hello/issues/94) |
| [0119: Binding each TPM credential key to its relying party inside the TPM](0119-rp-bound-credential-keys.md) | Yes on swtpm: the key's authorisation value is HMAC(H, rpIdHash) computed by the TPM, with `noDA` | [#119](https://github.com/LinuxHello/linux-hello/issues/119) |
| [0121: Privilege and attack surface of the uhid helper](0121-uhid-helper-privilege.md) | Partly: confinable to `/dev/uhid`, but the kernel does not restrict the descriptor; a udev rule hides uhid input devices | [#121](https://github.com/LinuxHello/linux-hello/issues/121) |
| [0138: Binding the virtual security key to one user and one active session](0138-virtual-ctap-session-binding.md) | Yes: one udev rule owns the node for one user, and ending the device on lock or switch took 0.05 s in the VM; not tested with the real helper or a graphical session | [#138](https://github.com/LinuxHello/linux-hello/issues/138) |
| [0177: What tells the Agent that a connection comes from the real presence prompt](0177-prompt-identity-in-the-users-session.md) | Partly: label and cgroup stop ordinary programs, but hostile code of the same user can forge both; the prompt must not decide alone | [#177](https://github.com/LinuxHello/linux-hello/issues/177) |
| [0177 follow-up: Starting the presence prompt from the Agent as a system unit](0177-prompt-launch-by-the-system-manager.md) | Yes in the VM: the Agent (not root) starts `linuxhello-prompt@<uid>` through a narrow polkit rule; its system cgroup could not be entered by same-user code; a real window and the real Agent are not tested | [#177](https://github.com/LinuxHello/linux-hello/issues/177) |
| [0120: Resident keys, user presence and user verification in the virtual CTAP authenticator](0120-resident-keys-presence-and-uv.md) | Yes for resident keys, UV and one signature per request in Chromium, Chrome and Firefox (also as Snaps); Partly for presence: a click is forgeable by a process of the same user, a sensor gesture is not; Partly for the provider choice | [#120](https://github.com/LinuxHello/linux-hello/issues/120) |
| [0033: Own browser extension in front of the broker: trusted origin, and native messaging from confined browsers](0033-own-extension-origin-and-confined-native-messaging.md) | Open (source read: Partly; origin solvable by design, confined Firefox needs the native-messaging proxy, untested on Plasma) | [#33](https://github.com/LinuxHello/linux-hello/issues/33) |
| [0311: Linux Hello's login screen as a QML greeter for greetd](0311-greetd-greeter.md) | Yes: a QML greeter under greetd signs in with pam_linuxhello, shows its question and lines with their kind, and starts Plasma on Wayland and Weston (VM run of 2026-11-22) | [#311](https://github.com/LinuxHello/linux-hello/issues/311) |
| [0317: How a screen part finds and follows the PAM module's prompt](0317-prompt-discovery.md) | Yes on paper, with three interface changes (a `WatchPrompts` call and `PromptStarted` signal, a greeter told only of login prompts, only the opener may change a prompt); the VM run with greetd is still to do | [#317](https://github.com/LinuxHello/linux-hello/issues/317) |
| [0343: Linux Hello's lock screen as a Plasma shell package](0343-lock-screen-shell-package.md) | Partly: on Plasma 6.6 a package holding only a lock screen shows the live method tiles over KDE's lock screen and unlocks with the PIN, without changing KDE's code; but it is chosen only through an undocumented variable in KWin's environment (the documented setting resets the desktop's panels), the tiles cover KDE's clock, and it depends on KDE's internal files, so the tiles still wait for KDE's slot (VM run of 2026-11-29) | [#343](https://github.com/LinuxHello/linux-hello/issues/343) |
| [0450: Linux Hello's settings page as a System Settings module (KCM)](0450-settings-page-kcm.md) | Yes: a page of 20 lines of C++ that only registers QML, built with g++, moc and rcc without CMake, opened in System Settings on Plasma 6.6 and used the Agent Link; a page without a plugin of its own does not exist in KCMUtils 6.24 (VM run of 2026-11-29) | [#450](https://github.com/LinuxHello/linux-hello/issues/450) |
| [0142: Revoke the old root-key file on a PIN change](0142-revoke-old-root-key-blob.md) | No, not on its own: with the PIN as the password of an NV index, a PIN change happens inside the TPM and a copied old file is useless with the old PIN, but on a TPM with an empty owner password anyone with TPM access can replace the index and open the root key with no PIN, which is worse than today; a counter instead would need every credential re-created (swtpm run of 2026-12-04) | [#142](https://github.com/LinuxHello/linux-hello/issues/142) |
| [0154: The TPM cost of one passkey sign-in](0154-tpm-cost-per-passkey-assertion.md) | Use 10 TPM commands per sign-in with as few objects loaded as possible (R and H brought back with ContextLoad, the primary flushed, one session); keeping R and H loaded is refused, because TPMs here have three object slots; two sign-ins at once both succeed. On one firmware TPM the best sign-in took 1091 ms against the 700 ms budget L5: the kernel's resource manager adds about 60 ms per loaded object to every command, while the TPM's own work is about 1 ms. A discrete TPM is not measured (runs of 2026-12-08) | [#154](https://github.com/LinuxHello/linux-hello/issues/154) |
| [0136: Tie a biometric match to the TPM](0136-biometric-match-ties-to-tpm.md) | Yes on a software TPM: a policy on the root key lets a match open it only while an unlock index written with the PIN holds 1 and with a fresh signature by the Agent's TPM key; lock, logout and reboot close it inside the TPM, suspend does not; the TPM keeps one lockout counter for all users. Not yet run on a hardware TPM (swtpm runs of 2026-12-04) | [#136](https://github.com/LinuxHello/linux-hello/issues/136) |
| [0118: The virtual authenticator on real websites, in installed browsers](0118-real-sites-and-installed-browsers.md) | Partly: webauthn.io and the Yubico demo register and sign in through the virtual authenticator in Chrome stable, Chromium as a Snap and a Flatpak, and Firefox as a Snap, one prompt and one signature each; every browser reports no platform authenticator, and a website that asks for one gets nothing from it; webauthn.me is broken by its own headers (VM run of 2026-12-08, software TPM) | [#118](https://github.com/LinuxHello/linux-hello/issues/118) |
| [0510: Howdy's face matcher as a user of its own](0510-howdy-as-its-own-user.md) | Yes, if Linux Hello gives Howdy's model folder to a group of its own: Howdy 3.0.2 matched a face as the system account `linuxhello-face` and all eight real-Howdy checks passed; systemd credentials do not fit, because the face service starts before it knows whose model to load (VM run of 2026-12-07) | [#510](https://github.com/LinuxHello/linux-hello/issues/510) |
| [0580: KeePassXC behind the virtual security key](0580-keepassxc-behind-the-virtual-key.md) | No: KeePassXC 2.8.0's browser protocol needs the challenge and origin, which a CTAP2 request does not carry, and signs client data of its own, which the website rejects; a KeePassXC change that signs over a given client-data hash would fix it (source reading of 2026-12-11). Follow-up of 2026-12-22: no interface gives out the private key of an ordinary entry either | [#580](https://github.com/LinuxHello/linux-hello/issues/580) |
| [0598: one passkey file, used by both Linux Hello and KeePassXC](0598-separate-passkey-database.md) | Yes, with rules, tried with KeePassXC 2.7.10 in a VM: each signs with passkeys the other made. A write while KeePassXC's register dialog is open makes KeePassXC lose its own new passkey (also in 2.8.0; fixed in its development code, not released), so Linux Hello writes only when a passkey is created or deleted (ADR-0035) | [#598](https://github.com/LinuxHello/linux-hello/issues/598) |
| [0658: where the passkey file lives, and how the PIN opens it](0658-where-the-passkey-file-lives.md) | The bridge to KeePassXC can run as the person in a system service that their other programs cannot look into, and the TPM can keep the file's password under the PIN. Tried with a software TPM and a stand-in for the bridge in a VM; the choice is accepted as an amendment to ADR-0035 | [#658](https://github.com/LinuxHello/linux-hello/issues/658) |
| [0153: Face-check time and cancellation with Howdy as a new process](0153-face-match-latency-and-cancel.md) | Yes, keep one Howdy process per check: through the whole chain a face check took 0.7 s with a warm page cache and 1.0 to 1.1 s with a cold one, within the 2 s budget L4, of which 0.5 to 0.8 s is start-up; a stopped check had Howdy gone and the camera free about 10 ms after the Agent hung up. The infrared light and a real camera's start need the hardware run (VM run of 2026-12-08) | [#153](https://github.com/LinuxHello/linux-hello/issues/153) |
| [0175: Can the confined Agent check where its prompt window runs?](0175-prompt-caller-check.md) | Not by reading `/proc`, which the Agent's sandbox hides; systemd answers which unit a process is in, and only Ubuntu 26.04's D-Bus pins the question to one process (VM runs of 2026-12-22) | [#175](https://github.com/LinuxHello/linux-hello/issues/175) |
| [0616: Can the prompt window reach the display from its system unit, and end with the session?](0616-prompt-window-from-its-system-unit.md) | Yes in a 26.04 VM with Plasma: no network needed; the shipped unit must set `XDG_RUNTIME_DIR` and `QT_QPA_PLATFORM=wayland`, and `Requisite=` with `PartOf=` ends it with the session (VM run of 2026-12-22) | [#616](https://github.com/LinuxHello/linux-hello/issues/616) |

New spikes start from [the template](../templates/spike.md). See [index](../README.md).

## What blocks what

An arrow means the spike's answer is needed before the target can be designed or built. Green spikes are answered, amber are open. Targets are containers or features from the [building block view](../arc42/05-building-block-view.md).

```mermaid
flowchart LR
    classDef done fill:#d4edda,stroke:#2d6a3e,color:#111
    classDef open fill:#fff3cd,stroke:#8a6d00,color:#111
    classDef target fill:#eef,stroke:#446,color:#111

    S5["0005 credentialsd provider API"]:::done
    S6["0006 browser WebAuthn portal"]:::done
    S7["0007 PAM and Agent D-Bus"]:::done
    S13["0013 upstream licences"]:::done
    S8["0008 Howdy interface"]:::done
    S9["0009 Plasma prompt component"]:::done
    S10["0010 Users settings extension"]:::done
    S11["0011 TPM root key change auth"]:::done
    S12["0012 RGB and IR camera"]:::done
    S14["0014 name trademark risk"]:::done
    S31["0031 portal on Plasma (not planned)"]:::open
    S33["0033 own extension and native messaging"]:::open

    T1["Provider path (ADR-0005)"]:::target
    T2["Browser fallback decision (#33)"]:::target
    T3["PAM method state, system bus ADR"]:::target
    T4["Face method in pam-linuxhello"]:::target
    T5["Face enrolment wizard"]:::target
    T6["Plasma prompt component and UX2"]:::target
    T7["Settings UI: Face and PIN entries"]:::target
    T8["PIN change in Agent and linuxhello-ctl"]:::target
    T9["Crate and package names ADR (#22)"]:::target
    T10["D-Bus names ADR (#17)"]:::target
    T11["First release"]:::target
    T12["KDE portal backend design"]:::target
    T13["End-to-end tests per provider"]:::target

    S5 --> T1
    S94["0094 virtual CTAP end to end"]:::done
    S94 --> T2
    S94 --> T1
    S5 --> S31
    S6 --> T2
    S33 --> T2
    S7 --> T3
    S7 --> S9
    S8 --> T4
    S8 --> T5
    S12 --> T5
    S9 --> T6
    S10 --> T7
    S11 --> T8
    S14 --> T9
    S14 --> T10
    S14 --> T11
    S31 --> T12
    S31 --> T13
```

Edges come from the *Blocks* and *Why it matters* sections of the issues, plus the follow-up links in [0009](0009-plasma-prompt-component.md), [0031](0031-credentialsd-portal-on-plasma.md) and [0033](0033-own-extension-origin-and-confined-native-messaging.md). Spike 0013 blocks nothing open: it settled the licence boundaries.
