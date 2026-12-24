---
type: architecture
subject: "Arc42 section 5: building block view of Linux Hello (the parts it is made of, what each does, and what is built)"
artifact: arc42-05-building-block-view
status: active
owner: "@atterdag"
concepts: [c4, containers, components, arc42]
tags: [architecture, arc42, c4]
sources: ["README.md", "12-glossary.md", "../workspace.dsl", "../adr/0003-destructive-reset.md", "../adr/0005-provider-path.md", "../adr/0008-code-documentation-mapped-to-c4.md", "../adr/0012-dbus-names.md", "../adr/0014-agent-bus.md", "../adr/0015-face-capture-and-enrolment.md", "../adr/0016-prompt-hosts.md", "../adr/0017-browser-path.md", "../adr/0018-user-policy-layer.md", "../adr/0020-presence-and-verification.md", "../adr/0021-pin-transport.md", "../adr/0023-pam-module-and-login-failure.md", "../spikes/0119-rp-bound-credential-keys.md", "../spikes/0120-resident-keys-presence-and-uv.md", "../spikes/0121-uhid-helper-privilege.md", "../spikes/0138-virtual-ctap-session-binding.md", "https://docs.arc42.org/section-5/"]
date: 2026-12-23
---

# 5. Building block view

Part of the [Arc42 architecture documentation](README.md).

This section answers the question: which parts is Linux Hello made of, what does each part do, and how do they talk to each other? [Section 3](03-context-and-scope.md) shows Linux Hello as one box among the programs around it, such as the browser, the login screen and the fingerprint service. This section opens that box. [Section 6](06-runtime-view.md) then follows the same parts at work, step by step. After reading this section you know every part by name, why it is a part of its own, and whether it exists today. Terms that may be new to you are in the [glossary](12-glossary.md).

## How this section is organised

The parts are described with the [C4 model](12-glossary.md#c4-model), a way to draw software at several levels of detail, like maps at different scales:

- A **container** is a part that runs or is stored on its own: a background service, a library that another program loads, a command-line tool, a set of files. It has nothing to do with Docker containers. [Section 5.1](#51-level-1-containers) describes the eleven containers of Linux Hello.
- A **component** is a piece inside one container, such as the part of the Agent that checks a PIN. [Section 5.2](#52-level-2-components) shows the components of each container.
- The **code** is the lowest level. It is not drawn; [section 5.3](#53-level-3-code) says why.

The diagrams are not drawn by hand. They are generated from one text file, [workspace.dsl](../workspace.dsl), written in the language of the Structurizr tool ([how they are rendered](../diagrams/README.md)). Keeping one source means the diagrams cannot disagree with each other. The code names the container or component it implements in a comment, and the continuous integration of `linux-hello` checks that every name exists in that file (the script `scripts/ci/c4-docs.sh`, decided in [ADR-0008](../adr/0008-code-documentation-mapped-to-c4.md)).

References such as "ADR-0014" point to an [architecture decision record](12-glossary.md#adr), which gives the reasons for a decision; references such as "spike 0121" point to a [spike](12-glossary.md#spike), a short experiment that answered one question. The text always says what was decided or found first, so you can read on without following the link.

In the diagrams, a white box is a part of Linux Hello, a grey box is a program Linux Hello uses but does not ship, a person shape is a person, and a cylinder holds data. Each arrow says in words what one part asks of the other, and in brackets how, for example "D-Bus" or "subprocess".

Most parts below exist, but not all, and none has been tried on a hardware TPM. Each part therefore carries a mark: **built** (code exists and is tested), **partly built** (the text says which piece is missing), or **not built** (decided, no code yet). A mark also names what the tests did not cover. The marks were compared with the code on 23 December 2026. [What works today](01-introduction-and-goals.md#what-works-today) in section 1 gives the overview.

## 5.1 Level 1: containers

Linux Hello lets a person sign in to the computer, and to websites with [passkeys](12-glossary.md#passkey) (sign-in keys that replace passwords), using their face, their fingerprint or a PIN. The keys are kept by the [Trusted Platform Module (TPM)](12-glossary.md#tpm-tpm-20), a security chip in the computer from which no program can copy a key.

Linux Hello has one central service, the Agent, and every other part either asks the Agent or serves it. The reason is that one place must hold the decisions that matter for security: who may sign in, with which method, and when the TPM may use a key. If each part decided on its own, a flaw in any one of them, for instance in the library that the login screen loads, could open the door.

The diagram below shows the eleven containers inside the large box "Linux Hello", and the outside programs and people they talk to. Start at the Agent and follow the arrows that end there.

![C4 container view of Linux Hello: the Agent in the middle; pam_linuxhello, the Virtual CTAP Authenticator, Plasma Integration and linuxhello-ctl asking it; the TPM and KeePassXC providers behind the Agent; the user and admin policy files; and the security profiles](../diagrams/Containers.svg)

Notice that almost every arrow from a Linux Hello part ends at the Agent, and that the arrows to the TPM come from the Agent and the TPM provider. In the code only the TPM provider opens the TPM, and the Agent asks it over a socket; the model does not show this yet. The diagram is wide because the layout is automatic; open the image on its own to zoom.

The table lists the containers so that you can look one up. The subsections after it explain each one.

| Container | What it is, in one sentence | State |
| :-- | :-- | :-- |
| [Linux Hello Agent](#linux-hello-agent) | The central background service that decides, keeps the state of every sign-in attempt, and alone checks the PIN against the TPM | Built; not run with a hardware TPM |
| [Face Helper](#face-helper) | A small program that runs Howdy, the face-recognition program, for the Agent, in a service of its own that has the camera and nothing of the Agent's | Built |
| [`pam_linuxhello`](#pam_linuxhello-the-pam-module) | The small library that the login screen, the lock screen and `sudo` load to ask the Agent whether a user may sign in | Built |
| [Virtual CTAP Authenticator](#virtual-ctap-authenticator) | The service that makes Linux Hello look like a USB security key to browsers and apps | Built; tested with Firefox and Chromium in a virtual machine, not with a real website |
| [TPM Credential Provider](#tpm-credential-provider) | Creates and uses passkeys whose private keys never leave the TPM | Built; tested on a software TPM only |
| [KeePassXC Provider Bridge](#keepassxc-provider-bridge) | Signs with passkeys that are kept in a file of the password manager KeePassXC | Built |
| [Plasma Integration](#plasma-integration) | Everything the user sees in KDE Plasma: the sign-in prompt, the passkey window, the login screen and the settings | Partly built |
| [`linuxhello-ctl`](#linuxhello-ctl) | A command-line tool for the user and the administrator | Partly built |
| [User Policy](#user-policy-and-admin-policy) | One file per user with the rules that user chose | Built |
| [Admin Policy](#user-policy-and-admin-policy) | Files with the rules the administrator set, which win over the user's | Built |
| [Security Profiles](#security-profiles) | The rules that confine each Linux Hello program and watch for attacks | Partly built |

### Linux Hello Agent

**What it is.** A background service that runs for the whole computer, not for one user: a *systemd system service* that starts when the computer starts, runs as its own user `linuxhello`, and is reached over the D-Bus *system bus*, the message channel that programs of every user and of the system share ([ADR-0014](../adr/0014-agent-bus.md)). Its name on the bus is `io.github.LinuxHello.Agent1` ([ADR-0012](../adr/0012-dbus-names.md)).

**What it does.** It keeps a record of every sign-in attempt (a [prompt](12-glossary.md#prompt)) and tells the login screen which method is running and whether it succeeded. It holds the [routing policy](12-glossary.md#policy-routing-policy), the rules that say which methods and which passkey store are allowed where. It runs fingerprint, face and PIN at the same time when a user signs in, and lets the first success win ([ADR-0023](../adr/0023-pam-module-and-login-failure.md)). It is the only program that may ask the TPM provider to check a PIN, and it receives the PIN on a socket of its own, never as a D-Bus message, so that the bus daemon never sees it ([ADR-0021](../adr/0021-pin-transport.md)). It also guides the first setup and the [destructive reset](12-glossary.md#destructive-reset) after a forgotten PIN ([ADR-0003](../adr/0003-destructive-reset.md)).

**Why a system service and not one per user.** The login screen runs before any user has signed in, so a per-user service would not exist yet when it is needed most ([ADR-0014](../adr/0014-agent-bus.md)).

**State: built.** It runs the methods, checks, sets and changes the PIN, resets it, answers passkey requests, and applies the policy. Its bus policy, its systemd unit with the watchdog and its [AppArmor](12-glossary.md#apparmor) profile (the list of files and devices the kernel lets the Agent touch) are tested on Ubuntu 24.04 and 26.04 ([section 7](07-deployment-view.md)). It has not run with a hardware TPM. One piece of the model, the Enrolment Orchestrator, has no code of its own ([5.2](#agent)).

### Face Helper

**What it is.** A small program, `linuxhello-face-helper`, that runs [Howdy](12-glossary.md#howdy), the Linux program that recognises a face with an infrared camera, on behalf of the Agent ([face helper](12-glossary.md#face-helper)). systemd starts one copy of it for each request, in a service of its own, when the Agent connects to one of its two sockets.

**What it does.** It answers one request and stops. The Agent sends one line, a word for what it wants and an account name, such as `check anna`, and the helper answers with one byte. The check service, behind `/run/linuxhello-face/face.sock`, checks a face for a sign-in and tells whether a user has a face model; it writes nothing. The recording service, behind `/run/linuxhello-face/enrol.sock`, records and deletes face models, and is the only part of Linux Hello that may write them. When the policy setting `face_requires_ir` asks for an infrared camera, which a printed photograph does not fool as easily, the helper first asks the camera for its picture formats and does not start Howdy unless one of them is greyscale ([ADR-0023](../adr/0023-pam-module-and-login-failure.md), amendment of 2026-12-04).

**Why it is separate from the Agent.** Howdy looks at camera pictures before anyone has signed in, and it is a large Python program that Linux Hello does not write. If the Agent ran it as a child, a flaw in Howdy would reach everything the Agent has: every user's PIN record, the TPM provider and the system bus. The helper's services have the camera and nothing of the Agent's, and only the Agent's group may connect to their sockets, so no other program can make the camera look for a face ([ADR-0023](../adr/0023-pam-module-and-login-failure.md), amendments of 2026-12-01 and 2026-12-02).

**State: built.** Both services, their [AppArmor](12-glossary.md#apparmor) profiles and the infrared check are built, and the helper's tests run against stand-ins for Howdy and the camera. In a virtual machine it also ran with the real Howdy and a virtual camera that shows a photograph. The check service runs as an account of its own, `linuxhello-face`, instead of root (amendment of 2026-12-07). Not yet run with a real infrared camera.

### pam_linuxhello, the PAM module

**What it is.** A shared library that Linux-PAM loads. *PAM* is the framework through which every Linux program that signs a user in, such as the login screen, the lock screen or `sudo`, asks "is this the right person?". Each of those programs reads a list of modules from `/etc/pam.d/` and asks them in turn. `pam_linuxhello` is Linux Hello's entry in that list. It is written in Rust and built as a library that C programs can load (a Rust `cdylib`).

**What it does.** Very little, on purpose. It asks the Agent to open a prompt for the user, hands the conversation over to the Agent, waits for the answer with a hard time limit and turns the answer into a PAM return code. If the user types a PIN, it sends the PIN to the Agent's PIN socket ([ADR-0021](../adr/0021-pin-transport.md)).

**Why so thin.** The module runs inside other programs, some of them running as root. A crash or a hang there would crash or freeze the login screen. So the module starts no thread and no subprocess, gives up if it cannot reach the Agent within 250 milliseconds, and then answers `PAM_AUTHINFO_UNAVAIL`, which means "I cannot decide". PAM then moves on to the next module, `pam_unix`, which asks for the account password. A broken Linux Hello therefore never locks a user out, and its failure never counts as a successful sign-in ([ADR-0023](../adr/0023-pam-module-and-login-failure.md); walkthrough [6.2](06-runtime-view.md#62-signing-in-when-linux-hello-is-not-working)).

**State: built.** The module and its configuration snippets for `login`, `sudo` and the lock screen, which place it before `pam_unix`, are tested in a virtual machine: the right PIN signs in, a wrong one does not fall through to the password, and a stopped or hanging Agent does ([linux-hello#198](https://github.com/LinuxHello/linux-hello/issues/198)).

### Virtual CTAP Authenticator

**What it is.** A service that creates a security key in software. Browsers already know how to sign in with a USB security key: they speak [CTAP](12-glossary.md#ctap-ctap2), the Client to Authenticator Protocol, to it over a [HID](12-glossary.md#hid) device, the kind of device a keyboard or a key is. Linux offers `/dev/uhid`, through which a program can create such a device without hardware. The Virtual CTAP Authenticator uses it, so that Firefox, Chromium and desktop apps see one more security key and need no change and no extension ([ADR-0005](../adr/0005-provider-path.md), [ADR-0017](../adr/0017-browser-path.md)).

**What it does.** It receives each request from the browser, such as "sign in to github.com", reads it, and passes it to the Agent as one typed call. The Agent decides whether the request may go ahead, asks the user in the Prompt UI and has one of the two *providers* below create or use the passkey; the helper writes the Agent's answer back to the browser. It holds no keys and makes no decision ([ADR-0033](../adr/0033-ctap2-requests-reach-the-agent.md), accepted).

**Why it is split.** Only a small helper program opens `/dev/uhid`, because a program that can create HID devices could also create a fake keyboard and type into the user's session. The helper runs as its own user, may open `/dev/uhid` through one rule for [udev](12-glossary.md#udev), the service that decides who may open a device file, instead of being root, has no access to the TPM or to the user's files, and is confined by AppArmor ([spike 0121](../spikes/0121-uhid-helper-privilege.md)). A second experiment showed how one virtual key can belong to exactly one user and exist only while that user's session is active and unlocked ([spike 0138](../spikes/0138-virtual-ctap-session-binding.md)), and that is the rule now ([ADR-0025](../adr/0025-virtual-key-per-user-session.md)).

**State: built, and tried with two browsers.** In test machines with a software TPM, on Ubuntu 24.04 and 26.04, stock Firefox and Chromium created passkeys through this key and signed in with them, including passkeys the site finds without a user name; a small website made for the test checked the signatures ([linux-hello#735](https://github.com/LinuxHello/linux-hello/issues/735)). No real website has been tried. When a browser is closed while its request waits, the helper cancels that request ([linux-hello#736](https://github.com/LinuxHello/linux-hello/issues/736)). Its component view shows the Key Interface, through which the Agent creates and removes a user's key, and the Request Translator, which reads the browser's requests and calls the Agent.

### TPM Credential Provider

**What it is.** A service that creates and uses *device-bound* passkeys: passkeys whose private key is made inside the TPM, the security chip of the computer, and can never be copied out of it.

**What it does.** For each website it creates a key under the user's [root key](12-glossary.md#root-key), the key that the user's PIN unlocks. To sign in, it asks the TPM to sign with that key. The TPM refuses a key of one website for a request of another, so even a bug in Linux Hello cannot sign for the wrong site ([spike 0119](../spikes/0119-rp-bound-credential-keys.md)).

**State: built, and tested on a software TPM only.** The Agent reaches it over a local socket and not over D-Bus, the message bus of the Linux desktop, because the requests carry secrets ([ADR-0021](../adr/0021-pin-transport.md)). A fingerprint or face match is tied to the TPM, which itself only knows the PIN, by a TPM policy ([ADR-0029](../adr/0029-biometric-unlock-tpm-policy.md)). A run on a hardware TPM must pass before that code is released ([linux-hello#136](https://github.com/LinuxHello/linux-hello/issues/136)).

### KeePassXC Provider Bridge

**What it is.** A service that serves *portable* passkeys: passkeys kept in the password manager KeePassXC, which the user can copy to another computer, unlike the device-bound ones above.

**What it does.** It opens a KeePassXC database that holds only passkeys, under the PIN, and signs with the passkeys in it or stores a new one. The person can open the same file in KeePassXC. It never opens the database with their passwords ([ADR-0035](../adr/0035-portable-passkeys-in-a-separate-database.md)).

**How the Agent reaches it.** Over a local socket that belongs to systemd, the program that starts and supervises Linux services. systemd starts the bridge for one connection, the bridge answers one request, and it ends. The bridge runs as the person whose file it opens, so if it made the socket itself, another program of that person could put a socket of its own in the same place and be sent the password of the passkey file.

**State: built.** The program that makes and reads the file, signs and answers a request is built and tested, with its systemd units and its AppArmor profile, the rules that limit which files it may touch. Without that profile the program refuses to start. The Agent uses it to set up the file: the person types the PIN and then a password for the file, the bridge makes the file or opens the one that is there, and the TPM keeps the password ([linux-hello#675](https://github.com/LinuxHello/linux-hello/issues/675)). For a website that the policy sends to KeePassXC, the Agent signs in with a passkey from the file, and makes new ones there, after the PIN or a fingerprint ([linux-hello#580](https://github.com/LinuxHello/linux-hello/issues/580), [linux-hello#711](https://github.com/LinuxHello/linux-hello/issues/711)). It answers a browser that only asks which passkeys exist from a list of its own, without opening the file ([linux-hello#710](https://github.com/LinuxHello/linux-hello/issues/710)). The whole path is tested in a virtual machine with Firefox and Chromium. Deleting a passkey from the file is left to KeePassXC.

### Plasma Integration

**What it is.** Everything of Linux Hello that the user sees, built for the KDE Plasma desktop with QML, Qt's language for user interfaces, and Rust.

**What it does.** It has a login screen of its own, the Linux Hello Greeter, which shows every question and message of the sign-in. It runs under greetd, a small login service, in place of SDDM, the login screen Plasma ships ([ADR-0016](../adr/0016-prompt-hosts.md), amendment of 2026-11-21). It shows the Prompt UI, the window that asks the user to confirm a passkey ([ADR-0020](../adr/0020-presence-and-verification.md)). It offers a page in System Settings for the PIN, the fingers, the face, the passkey file and where each method works; the face is recorded through [Howdy](12-glossary.md#howdy), the Linux face-recognition program, without a live camera picture ([ADR-0015](../adr/0015-face-capture-and-enrolment.md)). On the lock screen it shows nothing yet: KDE's own lock screen shows the text of `pam_linuxhello`, until KDE offers a place for Linux Hello's prompt ([linux-hello#320](https://github.com/LinuxHello/linux-hello/issues/320)).

**State: partly built.** The login screen, the passkey window and the settings page are built. They are tested in a virtual machine with Plasma, except the sections of the settings page for the fingers, the face, the reset and the passkey file, which are tested with a stand-in for the Agent. The setup wizard for the first run is built and its PIN step is tested in a virtual machine; a finger and the face are tested there with a stand-in. The prompt inside KDE's lock screen is not built.

### linuxhello-ctl

**What it is.** A command-line tool.

**What it does.** For the user, `pin set` and `pin change` set and change the PIN, `passkey-file` sets up the file for portable passkeys, and `status` and `doctor` say in words what is wrong. `notify`, which the desktop runs after sign-in, tells the user when the PIN is about to expire. For the administrator, `policy show` and `policy reset` read and remove one user's policy layer, and `purge` removes everything Linux Hello keeps for one user. These three work on the files directly and need no running Agent, so that root can repair a broken policy even when the Agent cannot start.

**State: partly built.** The commands above are built and tested. A command for the reset after a forgotten PIN is not built; the settings page does it.

### User Policy and Admin Policy

**What they are.** Two kinds of text file in [TOML](12-glossary.md#toml), a simple format for settings, that hold the rules of the routing policy.

The **user layer** holds what one user chose, for example a longer minimum length for their PIN (`min_length` under `[pin]`). It lives in `/var/lib/linuxhello/users/<uid>/policy.toml`, where only the Agent can write; the user changes it through the Agent's calls `GetUserPolicy` and `SetUserPolicy`. A user can only make the rules stricter than the defaults, never weaker ([ADR-0018](../adr/0018-user-policy-layer.md)).

The **admin layer** holds what the administrator set, in `/etc/linuxhello/policy.d/*.toml`, owned by root. A rule set there wins over the user's and is shown as "Managed by your organisation". Later a device-management system could deliver these files, as Microsoft's Intune does for Windows Hello.

If a file cannot be trusted, for example because it does not parse, the Agent falls back to the [PIN-only state](12-glossary.md#pin-only-state), in which only the PIN works. [Section 8](08-crosscutting-concepts.md#policy) explains the layers and their order in full.

**State: built.** Both layers are read, merged and tested, and the Agent follows the result at every sign-in and passkey request. Changing the user layer needs the user's PIN.

### Security Profiles

**What they are.** The rules shipped with Linux Hello that limit what each of its programs may do, and that watch for attacks.

**What they do.** An AppArmor profile per program lists the files, devices and sockets it may use, and the kernel refuses everything else; the Agent's unit refuses to start without its profile loaded. Optional policies for [Tetragon](12-glossary.md#tetragon), a monitor that watches the kernel, report suspicious actions such as another program opening the TPM, and alert rules turn those events and the audit log into alerts.

**State: partly built.** The Agent, the TPM provider, the uhid helper, the two services of the Face Helper, the KeePassXC bridge and the passkey window each have an AppArmor profile, tested in a virtual machine. `linuxhello-ctl` and the login screen have none. The Tetragon policies and the alert rules are not built.

### Where each container lives in the code

| Container | Path in [linux-hello](https://github.com/LinuxHello/linux-hello) |
| :-- | :-- |
| Linux Hello Agent | `crates/linuxhello-agent` |
| Face Helper | `crates/linuxhello-face-helper`; its systemd units and AppArmor profiles are in `security/` |
| `pam_linuxhello` | `crates/pam-linuxhello` (the PAM snippets are in its `pam.d/` folder) |
| Virtual CTAP Authenticator | `crates/linuxhello-ctap` |
| TPM Credential Provider | `crates/linuxhello-tpm-provider` |
| KeePassXC Provider Bridge | `crates/linuxhello-kpxc-bridge` |
| Plasma Integration | `plasma/` |
| `linuxhello-ctl` | `crates/linuxhello-ctl` |
| User Policy, Admin Policy | written by the Agent and the administrator; an example is `policy/policy.example.toml` |
| Security Profiles | `security/` |

One more crate, `crates/linuxhello-dbus`, is not a container: it holds the names and messages of the Agent's D-Bus interface and is linked into every program that calls the Agent, so that caller and Agent cannot disagree about them.

## 5.2 Level 2: components

This level opens each container and shows the pieces inside it. Each subsection has one diagram, generated from [workspace.dsl](../workspace.dsl), and a table that says what each piece does and whether it is built. The diagrams also show the outside programs and the other containers that each piece talks to. The User Policy and the Admin Policy have no components in the model.

### Agent

The diagram shows the pieces of the Agent, the Linux Hello parts that call it, the other Linux Hello services it calls, such as the TPM provider, and the outside programs it uses: fprintd, Howdy, Linux-PAM, logind and the system journal.

![C4 component view of the Linux Hello Agent: the D-Bus API and PIN Socket receive requests; the Method Orchestrator runs the PIN Verifier, Face Client and Fingerprint Client; the PIN Verifier and the Enrolment Orchestrator call the TPM provider; the PIN Manager keeps the PIN record, and the Reset Coordinator asks polkit and then deletes it; the Credential Index lists the passkeys websites can find; the Unlock State Manager follows logind and starts and stops the virtual key; the Audit Logger writes to the journal](../diagrams/Agent.svg)

Notice that only two pieces receive anything from outside the Agent: the D-Bus API and the PIN Socket. Every request passes one of them, and both check who the caller is before anything else.

| Component | What it does | State |
| :-- | :-- | :-- |
| D-Bus API | Receives every call on the bus, reads the caller's user number from the bus itself and refuses a caller it cannot identify, and keeps the state per user so that no answer names another user ([ADR-0014](../adr/0014-agent-bus.md)). | Built |
| Auth State Publisher | Tells the program that opened a prompt which methods are available, which ones are running, and the result with its reason and the seconds to wait, by the signals `MethodsAvailable`, `ActiveMethods`, `State`, `Result` and `Closed`. | Built |
| Routing Policy Engine | Merges the defaults, the user layer and the admin layer and answers which methods and which provider are allowed for a sign-in, a website or a `sudo` call. Falls back to the PIN-only state when a file cannot be trusted. | Built |
| Audit Logger | Writes one entry to the system journal for every refused request and every change of a user's policy. A PIN or a text the caller sent can never reach it. | Built |
| PIN Socket | A local socket of the Agent that accepts one thing, a PIN, and asks the kernel which user and process sent it (with [`SO_PEERCRED`](12-glossary.md#so_peercred)), so a sender cannot lie about who it is ([ADR-0021](../adr/0021-pin-transport.md)). A program first announces the PIN over the bus (`ExpectPin`, or `ExpectPasskeyPin` from the window that confirms a passkey) and then sends it here, once, within 30 seconds. | Built; installed and tested in a virtual machine |
| PIN Verifier | Stretches the PIN with a slow key derivation (Argon2id, 64 MiB, a random salt per user) and offers the result to the TPM, through the TPM provider, to unlock the root key. The offer travels in a TPM session that is encrypted, so the value cannot be read on its way to the chip. Counts wrong PINs per user before the TPM's own counter, which is shared by all users, would lock everyone out, and keeps its own limit below the TPM's. Also sets and changes PINs (`SetPin`, `ChangePin`) under the policy's length and character rules, and remembers fingerprints of replaced PINs so that a change cannot go back to a former one. | Built and tested against a software TPM, on a real bus in a virtual machine. Not run on a hardware TPM |
| Method Orchestrator | Runs fingerprint, face and PIN at the same time for one prompt; the first success wins and the others are cancelled ([ADR-0023](../adr/0023-pam-module-and-login-failure.md)). | Built and tested |
| Fingerprint Client | Asks fprintd, the Linux fingerprint service, to check a finger. | Built; tested with the real fprintd and libfprint's virtual reader, and once with a USB reader |
| Face Client | Asks the [Face Helper](#face-helper) to check a face and reads its one-byte answer; the helper runs Howdy, the Linux face-recognition program. | Built; tested with the real Howdy and a virtual camera. Not run in this form with a real infrared camera |
| Unlock State Manager | Keeps whether the user's keys are unlocked, and for how long, proven by the TPM rather than by a flag in memory. It also follows [logind](12-glossary.md#logind), the service that knows which user's session is in front and whether it is locked, and asks the Virtual CTAP Authenticator to create the virtual key only for that user while the session is unlocked ([ADR-0025](../adr/0025-virtual-key-per-user-session.md), accepted). | Built and tested; not run on a hardware TPM |
| Credential Index | The list of passkeys a website can find without a user name ([discoverable credentials](12-glossary.md#discoverable-credential)): for each, the website, the user account, the provider and the TPM-wrapped key. It holds no private key. Each user has one file, `credentials.toml`, next to the PIN record. It is owned by the Agent with mode 0600. The Agent reads the wrapped key from it and passes it to the TPM provider ([spike 0120](../spikes/0120-resident-keys-presence-and-uv.md); the spike's `index.json` became TOML in linux-hello#588). | Built and tested |
| PIN Manager | Keeps each user's PIN record, which holds the wrapped root key, applies the PIN rules, such as the minimum length, and counts wrong PINs. The PIN Verifier makes the change itself. | Built; an expired PIN is reported and still signs in |
| Enrolment Orchestrator | Leads the first setup: choose a PIN, create the root key, then offer face and fingerprint. | Not built as a piece of its own. Setting the first PIN creates the root key, and the settings page offers face and fingerprint |
| Reset Coordinator | Carries out the destructive reset after a forgotten PIN ([ADR-0003](../adr/0003-destructive-reset.md)). It first asks [polkit](12-glossary.md#polkit), the service that decides who may do a privileged action, which has the person type their account password ([ADR-0027](../adr/0027-settings-page-calls.md), point 5). Then it deletes the user's Credential Index and the PIN record with the wrapped root key, and clears the count of wrong PINs. | Built; tested against a stand-in for polkit, not against the real one |

The Agent also tells systemd at regular intervals that it is still answering (a [watchdog](12-glossary.md#watchdog)), so that systemd restarts it if it hangs. This is built; it belongs to how the Agent runs, not to a component.

### Face Helper

The diagram shows the one piece of the Face Helper that the model names on its own, and the camera it asks. The rest of the helper, which reads the Agent's request and runs Howdy, is not split into components in the model; its links to the Agent, to Howdy and to AppArmor are in the container diagram in 5.1.

![C4 component view of the Face Helper: the Camera Format Query, which asks the camera for its picture formats before Howdy starts](../diagrams/FaceHelper.svg)

Notice that the Camera Format Query is the only piece drawn: it is the one module of the helper allowed to use `unsafe` Rust, the kind of code the compiler cannot check, so the model names it to keep it in view (invariant 4 of [linux-hello's AGENTS.md](https://github.com/LinuxHello/linux-hello/blob/main/AGENTS.md)).

| Component | What it does | State |
| :-- | :-- | :-- |
| Camera Format Query | Asks the camera that Howdy is set up to use which picture formats it delivers, with one system call to the kernel's video interface (an `ioctl` on Video4Linux2). A camera that offers a greyscale format counts as infrared; one that offers only colour formats is refused when `face_requires_ir` is on, and Howdy is not started. When the camera cannot be asked, the face method is unavailable, never allowed. | Built; checked by hand against one infrared camera and two colour webcams |

### PAM

The diagram shows the two pieces of the PAM module, between Linux-PAM on one side and the Agent on the other.

![C4 component view of pam_linuxhello: the PAM Entry Points called by Linux-PAM, and the Agent Client that talks to the Agent's D-Bus API and PIN Socket](../diagrams/PAM.svg)

Notice that the Agent Client uses two channels: the bus for the prompt, the PIN socket for the PIN.

| Component | What it does | State |
| :-- | :-- | :-- |
| PAM Entry Points | The two functions PAM calls, `pam_sm_authenticate` and `pam_sm_open_session`. They need `unsafe` Rust, which the project allows only in one audited module each here, in the Agent Link and in the Face Helper (invariant 4 of [linux-hello's AGENTS.md](https://github.com/LinuxHello/linux-hello/blob/main/AGENTS.md)). | Built |
| Agent Client | Opens the prompt, hands over the conversation, waits with the time limits, sends the PIN to the PIN socket and turns the result into a PAM return code. Never returns success when it could not reach the Agent. | Built |

### TPM Provider

The diagram shows the two pieces of the TPM Credential Provider, from the interface the Agent calls on the left to the TPM on the right.

![C4 component view of the TPM Credential Provider: the Agent calls the Provider Interface over a Unix socket, which hands each request to the TPM Key Service, the only part that opens the TPM](../diagrams/TPMProvider.svg)

Notice that only the Agent calls the provider, and that the provider keeps no keys: each request brings the wrapped keys it needs, and the answer takes them back. The provider therefore never decides alone whether to sign.

| Component | What it does | State |
| :-- | :-- | :-- |
| Provider Interface | The calls the Agent makes for a request it allowed: create a passkey, sign in with one. It knows nothing about `uhid`, so another front end could replace the Virtual CTAP Authenticator ([ADR-0005](../adr/0005-provider-path.md), [ADR-0033](../adr/0033-ctap2-requests-reach-the-agent.md)). | Built |
| TPM Key Service | Talks to the TPM through the Rust library `tss-esapi`; the provider has no `unsafe` code of its own. Creates the root key and the keys for each website, changes the PIN without changing the keys, signs ([spike 0011](../spikes/0011-tpm-root-key-change-auth.md)), and keeps the password of the passkey file ([ADR-0035](../adr/0035-portable-passkeys-in-a-separate-database.md)). | Built |

### KeePassXC Bridge

The diagram shows the two pieces of the KeePassXC Provider Bridge.

![C4 component view of the KeePassXC Provider Bridge: the Provider Interface called by the Agent, and the Passkey Database that reads and writes the file shared with KeePassXC](../diagrams/KeePassXCBridge.svg)

Notice that the Agent calls only the Provider Interface, and that the file is the only thing the bridge shares with KeePassXC. The two programs never talk to each other.

| Component | What it does | State |
| :-- | :-- | :-- |
| Provider Interface | Answers one request of the Agent: set up the file, list its passkeys or those of one website, create one, sign with one, or delete one. The request carries the password of the file. | Built; the Agent does not ask it to delete a passkey |
| Passkey Database | Reads and writes the KDBX file that holds only passkeys, and signs with them. | Built |

### Virtual CTAP

The diagram shows the two pieces of the Virtual CTAP Authenticator: the interface through which the Agent asks it to create and remove a user's virtual security key, and the translator that carries the browser's requests to the Agent.

![C4 component view of the Virtual CTAP Authenticator: the Key Interface, which the Linux Hello Agent calls to create and remove a user's virtual key, and the Request Translator, which passes the browser's requests to the Agent](../diagrams/VirtualCTAP.svg)

| Component | What it does | State |
| :-- | :-- | :-- |
| Key Interface | `io.github.LinuxHello.Ctap1` on the system bus: `CreateKey(uid)` and `RemoveKey(uid)`. Only the Agent's account may call them, and a uid that names no user is refused ([ADR-0030](../adr/0030-uhid-helper-names-and-agent-link.md)). | Built |
| Request Translator | Joins the small reports a browser writes to the key into whole CTAP2 requests, calls the Agent once for each, and writes the answer back. It answers a command it does not know with an error, without asking the Agent ([ADR-0033](../adr/0033-ctap2-requests-reach-the-agent.md)). | Built; tested with Firefox and Chromium in a virtual machine, not with a real website |

### Plasma

The diagram shows the pieces of the Plasma Integration and the programs that host them: greetd, the small login service that runs Linux Hello's login screen; kscreenlocker, Plasma's lock screen; System Settings; and the user.

![C4 component view of Plasma Integration: the shared Auth Prompt QML Component embedded by the Linux Hello Greeter, the Lock Screen Prompt and the Prompt UI; greetd, which starts the greeter; the lock screen, which shows the Lock Screen Prompt in a slot; the Linux Hello Settings Module with PIN Settings and Face Enrolment; the Enrolment Wizard; and the optional Users Page Entries](../diagrams/Plasma.svg)

Notice that one shared component, the Auth Prompt, is embedded wherever a prompt appears, so the login screen, the lock screen and the passkey window look and behave alike. The greeter talks to greetd and, through the Auth Prompt, to the Agent; it starts no other program.

| Component | What it does | State |
| :-- | :-- | :-- |
| Auth Prompt QML Component | The method symbols and the switch between them, filled from the Agent's signals. One QML module that every host imports ([spike 0009](../spikes/0009-plasma-prompt-component.md)). | Built; the login screen uses its message cards |
| Agent Link | The part that reaches the Agent for the Auth Prompt, because QML cannot speak D-Bus itself: a QML plugin written in Rust with cxx-qt, a library that lets Rust define objects QML can use. It finds the prompt to show, follows its signals and hands the Auth Prompt its state ([ADR-0028](../adr/0028-plasma-agent-backend.md)). One module of it is allowed `unsafe` code, the glue cxx-qt generates. | Built |
| Linux Hello Greeter | Linux Hello's own login screen, a *greeter* (the screen program) for greetd, a small login service that runs PAM and starts the chosen desktop. greetd passes each PAM question and line to the greeter with its kind, which SDDM, the login screen Plasma ships, cannot do. The greeter uses the cards of the Auth Prompt and starts any installed desktop, not only Plasma. In SDDM and the Plasma Login Manager, `pam_linuxhello` still works through PAM text only ([ADR-0016](../adr/0016-prompt-hosts.md), amendment of 2026-11-21). | Built; tested in a virtual machine with Plasma and Weston |
| Lock Screen Prompt | The Auth Prompt inside KDE's lock screen, in a slot that Linux Hello asks KDE to add, so the lock screen shows the live state of every method like the login screen. Linux Hello writes no lock screen of its own: on Wayland only the locker the compositor trusts can lock safely. Until KDE ships the slot, `pam_linuxhello` runs every method inside KDE's `kde` password service and the lock screen shows the module's text, on Plasma 6.6 and 6.8 ([ADR-0016](../adr/0016-prompt-hosts.md), amendment of 2026-11-21, point 7). | Not built; needs a change in KDE |
| Prompt UI | The window that asks the user to confirm a passkey. It shows only the website's name as the request gives it and the labels Linux Hello stored, never text the app sent. It is the program `linuxhello-prompt`: only the Agent starts it, as a confined process that other programs cannot inspect ([ADR-0034](../adr/0034-prompt-ui-program.md), accepted). A click on it never counts as proof of who the user is ([ADR-0020](../adr/0020-presence-and-verification.md)). | Built; tested in a virtual machine on Ubuntu 24.04 and 26.04 |
| Linux Hello Settings Module | Linux Hello's own page in System Settings, next to the Users page, because the Users page has no place for other programs' entries ([spike 0010](../spikes/0010-kcm-users-extension-point.md)). | Built; the state, the PIN and the methods tested in a virtual machine, the other sections with a stand-in for the Agent |
| PIN Settings | Change the PIN, see the PIN rules and whether the PIN is locked, and the "forgot PIN" link. | Built; tested in a virtual machine, the reset with a stand-in for the Agent |
| Face Enrolment Module | Record a face, test it and delete it through Howdy; shows text and the test result, no live picture in version 1.0 ([ADR-0015](../adr/0015-face-capture-and-enrolment.md)). | Built; tested with a stand-in for the Agent, not with a camera |
| Enrolment Wizard | The first-run setup, the program `linuxhello-setup`: a PIN first, then a finger and the face if the user wants them ([ADR-0028](../adr/0028-plasma-agent-backend.md), amendment of 2026-12-24). It opens once by itself, at the first login of a person who has no PIN. | Built; the PIN tested in a virtual machine on Ubuntu 24.04 and 26.04, a finger and the face with a stand-in for the Agent |
| Users Page Entries | Face and PIN entries on KDE's Users page. Would need a change in KDE; optional and not planned. | Not planned |

### CLI

The diagram shows the two pieces of `linuxhello-ctl`.

![C4 component view of linuxhello-ctl: the Command Parser and the Agent Client that calls the Agent's D-Bus API](../diagrams/CLI.svg)

Notice that not every command needs the Agent Client: the administrator's commands work on the files on disk, so they work when the Agent does not.

| Component | What it does | State |
| :-- | :-- | :-- |
| Command Parser | Reads the command line. | Built, except a command for the reset |
| Agent Client | Calls the Agent over the bus, for the commands that need a running Agent. | Built |

### Security Profiles

The diagram shows the three kinds of rule that Linux Hello ships and the system programs that load them.

![C4 component view of Security Profiles: AppArmor Profiles loaded into AppArmor, Tetragon TracingPolicies loaded into Tetragon, and Alert Rules loaded into the log stack](../diagrams/SecurityProfiles.svg)

Notice that only the AppArmor profiles are needed to run Linux Hello; Tetragon and the log stack are optional.

| Component | What it does | State |
| :-- | :-- | :-- |
| AppArmor Profiles | One profile per program in enforce mode, so the kernel refuses whatever the profile does not list. | Built for the services and the passkey window; none for `linuxhello-ctl` or the login screen |
| Tetragon TracingPolicies | Optional rules for Tetragon, a kernel-level monitor, that report access to the TPM, writes to the policy and PAM files, and one program inspecting another. | Not built |
| Alert Rules | Turn Tetragon's events and the audit log into alerts in a log system such as Grafana Loki. | Not built |

[Section 8](08-crosscutting-concepts.md#additions-to-the-c4-model) lists the components that the user-experience design added to the model.

## 5.3 Level 3: code

The code level is not drawn. Diagrams of single types and functions go out of date with every change, so instead every module and type in the code carries a comment that names the container or component it belongs to, and continuous integration checks those names ([ADR-0008](../adr/0008-code-documentation-mapped-to-c4.md)). To go from a box in a diagram to its code, search the code for the box's identifier in `workspace.dsl`, for example `pinSocket` for the PIN Socket. If class diagrams are ever wanted, the first candidates are the Routing Policy Engine and the TPM Key Service, the two pieces with the most rules.

## How the model got here

The model changed as experiments (spikes) answered questions. The table lists those changes, so that a reader who knew an earlier version can see what moved and why.

| What was learned | What changed in the model |
| :-- | :-- |
| credentialsd, a proposed Linux service for passkeys, offers no way for Linux Hello to plug in its own key store ([spike 0005](../spikes/0005-credentialsd-provider-api.md), [ADR-0005](../adr/0005-provider-path.md)). | credentialsd and the desktop portal were removed; the Virtual CTAP Authenticator and the kernel's `uhid` were added, and the providers are called by the authenticator. |
| Howdy can only be run as a program that answers with its exit status, and enrolled through a command that needs root; it has no library and no live picture ([spike 0008](../spikes/0008-howdy-interface.md)). | The Face Client and the Face Enrolment Module run Howdy as a program, and there is no live picture in version 1.0 ([ADR-0015](../adr/0015-face-capture-and-enrolment.md)). |
| Neither the login screen nor the lock screen has a slot for another program's prompt, but one QML module can be shared ([spike 0009](../spikes/0009-plasma-prompt-component.md)). | A login screen of Linux Hello's own, the Greeter, uses the shared Auth Prompt. The Lock Screen Prompt waits for a slot in KDE's lock screen ([ADR-0016](../adr/0016-prompt-hosts.md), amendment of 2026-11-21). |
| KDE's Users page cannot take other programs' entries ([spike 0010](../spikes/0010-kcm-users-extension-point.md)). | Linux Hello has its own settings page; the Users Page Entries are optional and not planned. |
| The PIN of the root key can be changed in place if the root key is a child of another TPM key ([spike 0011](../spikes/0011-tpm-root-key-change-auth.md)). | The TPM Key Service is described that way. |
| The test camera does not reliably deliver the colour and the infrared picture at once ([spike 0012](../spikes/0012-camera-rgb-ir-concurrent.md)). | No camera component: Howdy alone holds the infrared camera while it checks a face. |
| Passkeys that a website finds without a user name, and the checks for presence and verification, work through a virtual key with stock browsers; one confirmation per request needs a special answer to the browser's first probe ([spike 0120](../spikes/0120-resident-keys-presence-and-uv.md)). | The Credential Index and the Prompt UI were added. The index was first drawn inside the TPM provider and moved into the Agent on 2026-11-18, because its file is in the Agent's state directory and it lists the passkeys of every provider. |
| A virtual key that the system gives to whoever is in front on the screen can be opened by a second logged-in user; a udev rule and the Agent following logind give it to one user and one unlocked session ([spike 0138](../spikes/0138-virtual-ctap-session-binding.md), [ADR-0025](../adr/0025-virtual-key-per-user-session.md), accepted). | udev and logind were added as outside systems, with the Agent's Unlock State Manager starting and stopping the virtual key. |

An earlier design, a browser extension of Linux Hello's own ([ADR-0013](../adr/0013-browser-fallback.md), replaced by [ADR-0017](../adr/0017-browser-path.md)), is not in the model: browsers use the virtual security key and there is no extension.
