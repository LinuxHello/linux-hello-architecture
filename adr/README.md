---
type: index
subject: Index of architecture decision records
artifact: adr-index
status: active
owner: "@atterdag"
concepts: [governance]
tags: [adr, index]
sources: ["../arc42/09-architecture-decisions.md"]
date: 2026-11-17
---

# Architecture decision records

An architecture decision record (ADR) is a short note that records one decision about Linux Hello: the problem, the options weighed, the choice, and what follows from it. This index lists every ADR in number order, with one sentence on what it decides. [Section 9 of the architecture documentation](../arc42/09-architecture-decisions.md) explains how to read an ADR and groups the same decisions by topic. An ADR marked *proposed* is not yet decided; one marked *rejected* was considered and not adopted; one marked *superseded* was replaced by a later one.

- [ADR-0001: Monorepo with split guardrails](0001-monorepo-with-split-guardrails.md): all code lives in one repository, one crate per part, with rules that keep a later split easy.
- [ADR-0002: Licence LGPL-3.0-or-later](0002-licence-lgpl-3-or-later.md): all code is under the LGPL, version 3 or later, with contributions certified under the DCO.
- [ADR-0003: Destructive reset, no recovery key](0003-destructive-reset.md): a forgotten PIN is reset by deleting the user's keys; there is no recovery key.
- [ADR-0004: Roles of the coding agents](0004-agent-roles.md): which AI agent writes, reviews and documents, and that the maintainer decides and merges.
- [ADR-0005: How providers attach: a virtual CTAP authenticator, no credentialsd](0005-provider-path.md): Linux Hello appears to browsers as a USB security key created in software, with the key stores behind it; the amendment of 2026-12-08 (accepted) keeps that for the first release and has the user documentation say so.
- [ADR-0006: Attested quality gates and releases](0006-attested-quality-gates-and-releases.md) (accepted): which CI checks every commit must pass, and how releases are signed; the amendment of 2026-11-28 (proposed) states that releases reach SLSA Build level 3 and the repository Source level 1.
- [ADR-0007: Unattended agent loops](0007-unattended-agent-loops.md) (proposed): the AI agents may run in loops, sharing state only through GitHub issues.
- [ADR-0008: Code documentation mapped to the C4 model](0008-code-documentation-mapped-to-c4.md) (accepted): every piece of code is documented and names the C4 part it implements.
- [ADR-0009: A self-hosted runner on the maintainer's workstation](0009-self-hosted-runner.md) (proposed): some CI jobs run on the maintainer's workstation, none of them required.
- [ADR-0010: Architecture documentation structured by Arc42](0010-arc42-architecture-documentation.md) (accepted): the architecture documentation follows the twelve Arc42 sections.
- [ADR-0011: An architecture repository](0011-architecture-repository.md): the architecture documentation and the ADRs live in this repository, separate from the code.
- [ADR-0012: D-Bus names](0012-dbus-names.md): every D-Bus name starts with `io.github.LinuxHello.`, and the Agent is `io.github.LinuxHello.Agent1`.
- [ADR-0013: Browser path for 1.0](0013-browser-fallback.md) (superseded by ADR-0017): an earlier plan for a browser extension of Linux Hello's own.
- [ADR-0014: The Agent's bus](0014-agent-bus.md): the Agent is one system service on the D-Bus system bus and tells each caller only about its own sign-in attempts.
- [ADR-0015: Face capture, enrolment and preview](0015-face-capture-and-enrolment.md): Howdy is run as it is, and there is no live camera picture in 1.0.
- [ADR-0016: Where the authentication prompt is shown](0016-prompt-hosts.md): one shared prompt; since the amendment of 2026-11-21, the login screen is Linux Hello's own greeter for greetd (if spike 0311 confirms it), and the lock screen gets Linux Hello's prompt in a slot that KDE is asked to add, with `pam_linuxhello` in KDE's password service until then.
- [ADR-0017: Browser path for 1.0, after ADR-0005 option B](0017-browser-path.md): browsers reach Linux Hello only as a security key in 1.0; no extension.
- [ADR-0018: Where the user layer of the routing policy lives](0018-user-policy-layer.md): each user's rules are kept by the Agent and changed over D-Bus, not read from the home directory (amendment of 2026-11-10 accepted: a user's rules can never lower an administrator's; amendment of 2026-12-06 accepted: every change needs the user's PIN; amendment of 2026-12-23 accepted: `require_second_credential` is a reminder and enforces nothing, and the window learns of it with `GetPasskeyNotices`).
- [ADR-0019: A shared memory for the coding agents](0019-shared-agent-memory.md) (rejected): a memory service for the AI agents that returns evidence with its source, never a verdict. Not adopted, because nothing uses it.
- [ADR-0020: Presence and verification that a process of the same user cannot forge](0020-presence-and-verification.md) (amends ADR-0017): when a website is told that the user was present and verified; the amendment of 2026-12-23 (accepted) lets the person pick the account when several passkeys fit.
- [ADR-0021: How the PIN reaches the Agent and the TPM](0021-pin-transport.md) (amends ADR-0014): the PIN travels over a socket of its own, never as a D-Bus message; the control call that announces it is `ExpectPin(prompt_id)`; the amendment of 2026-12-23 (accepted) adds `SetPasskeyFile`, which sets up the file of portable passkeys.
- [ADR-0022: Crate and package names, and what is published](0022-crate-and-package-names.md): the names stay, and nothing is published to crates.io in 1.0.
- [ADR-0023: A thin PAM module, and what login does when Linux Hello fails](0023-pam-module-and-login-failure.md) (amends the model): the PAM module only asks the Agent, and a failure falls through to the account password; the call that starts an authentication is `Authenticate(prompt_id, context)`.
- [ADR-0024: The Agent's status interface](0024-agent-status-interface.md): the Agent says in words what is wrong for the caller, and shows file names to root only.
- [ADR-0025: One virtual security key per user and active session](0025-virtual-key-per-user-session.md) (accepted; amends ADR-0017): the virtual security key belongs to one user and exists only while that user's session is in front and unlocked.
- [ADR-0026: Clients reach the Agent directly, never through a command](0026-clients-reach-the-agent-directly.md) (accepted): every Linux Hello client, from `linuxhello-ctl` to the lock screen and the System Settings page, talks to the Agent over its own bus connection and the PIN socket, and starts no program and no shell.
- [ADR-0027: The Agent calls of the settings page](0027-settings-page-calls.md) (accepted): the calls that let System Settings show the PIN, add and remove fingers and the face (only after the PIN), and reset after a forgotten PIN (only after the account password, through polkit); the amendment of 2026-12-22 (accepted) adds the list of websites whose passkeys a reset destroys.
- [ADR-0028: How the Plasma screens reach the Agent](0028-plasma-agent-backend.md) (accepted): QML cannot speak D-Bus, so each screen gets a compiled part in Rust with cxx-qt, a QML plugin with one module allowed `unsafe` code for the bridge.
- [ADR-0029: A biometric match opens the root key only inside a window the TPM keeps](0029-biometric-unlock-tpm-policy.md) (accepted; option C if a run on a hardware TPM fails): a fingerprint or face match opens a user's TPM root key only through a TPM policy that holds between PIN entry and the next lock, logout or reboot, with a fresh signature by the Agent's TPM key for each use; the PIN is needed after every reboot.
- [ADR-0030: The uhid helper is called `linuxhello-ctap`, and the Agent tells it over the system bus when to create the virtual key](0030-uhid-helper-names-and-agent-link.md) (accepted): the program that creates the virtual security key, its account, profile, unit, bus name and udev rules are all called `linuxhello-ctap` or `linuxhello-uhid`, and it creates or removes a user's key only when the Agent's account calls it.
- [ADR-0031: The Lead works the backlog under standing rules](0031-lead-works-under-standing-rules.md) (accepted; amends ADR-0004): the maintainer certifies each pull request once, when he merges it; pull requests are merged by risk class; every decision reaches him as one slide with a recommendation; the Lead acts on its own recommendation for reversible work and does not wait.
- [ADR-0032: The Lead merges; the maintainer certifies after his review](0032-lead-merges-maintainer-certifies-after-review.md) (accepted; amends ADR-0004 and ADR-0031): the Lead squash-merges green pull requests into `main`; the maintainer certifies everything merged since his last certification with one signed tag after his review; nothing is released before that.
- [ADR-0033: The uhid helper turns each CTAP2 request into one typed call on the Agent](0033-ctap2-requests-reach-the-agent.md) (accepted; amends ADR-0014 and ADR-0030): the helper reads the browser's bytes and makes one call per command on the Agent, which only the helper's account may make and only for a user whose virtual key exists; the Agent decides, asks the user and calls the providers.
- [ADR-0034: The Prompt UI is the program `linuxhello-prompt`, started by the Agent as a system unit for one user](0034-prompt-ui-program.md) (accepted): the confirmation window for passkeys is called `linuxhello-prompt` in its crate, program, profile, unit and polkit rule; only the Agent starts it, and the Agent accepts it only when its AppArmor label and the unit systemd names for it match a unit it started; the amendment of 2026-12-22 (accepted) lets its click count only where the bus can pin the calling process.
- [ADR-0035: Portable passkeys live in a separate KeePassXC database that Linux Hello can open](0035-portable-passkeys-in-a-separate-database.md) (accepted): Linux Hello serves portable passkeys from a KeePassXC database that holds only passkeys, opened under the PIN, and never holds the secret to the person's passwords; it asked KeePassXC to sign for it at the same time, which KeePassXC turned down as it was put. Changes invariant 2: a portable passkey's key is used inside the KeePassXC Provider Bridge. The amendment of 2026-12-23 (accepted) has the Agent keep a list of the portable passkeys with their account names, and without keys or website names.

New ADRs start from [the template](../templates/adr.md).
