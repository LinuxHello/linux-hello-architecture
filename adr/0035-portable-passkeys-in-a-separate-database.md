---
type: adr
subject: Linux Hello serves portable passkeys from a separate KeePassXC database that holds only passkeys, instead of waiting for KeePassXC to sign for it
artifact: adr
status: accepted
owner: "@atterdag"
concepts: [keepassxc, keepassxc-provider, portable-passkeys, kdbx, tpm, key-custody, upstream]
tags: [adr, security, keepassxc, passkeys]
sources: ["0005-provider-path.md", "0018-user-policy-layer.md", "0029-biometric-unlock-tpm-policy.md", "0033-ctap2-requests-reach-the-agent.md", "../spikes/0580-keepassxc-behind-the-virtual-key.md", "../spikes/0598-separate-passkey-database.md", "../notes/keepassxc-client-data-hash-proposal.md", "../arc42/02-constraints.md", "https://github.com/LinuxHello/linux-hello/issues/580", "https://github.com/LinuxHello/linux-hello/issues/598", "https://github.com/keepassxreboot/keepassxc/tree/2.8.0/src", "https://crates.io/crates/keepass/0.18.9"]
date: 2026-12-22
---

# ADR-0035: Portable passkeys live in a separate KeePassXC database that Linux Hello can open

## Status

Accepted, 2026-12-22: option H, decided by the maintainer on [linux-hello#598](https://github.com/LinuxHello/linux-hello/issues/598). It changes a published security promise (invariant 2 of linux-hello's `AGENTS.md`). [Spike 0598](../spikes/0598-separate-passkey-database.md) tried it with a real KeePassXC; decision 7 comes from it. The provider is not built.

## Context

A *portable* passkey is one the person can copy to another computer. Linux Hello plans to keep these in the password manager [KeePassXC](../arc42/12-glossary.md#keepassxc) and to offer them to browsers through its virtual security key, next to the passkeys that are bound to this computer's TPM chip.

[Spike 0580](../spikes/0580-keepassxc-behind-the-virtual-key.md) found that KeePassXC 2.8.0 cannot sign for a security key, and that no interface of it gives out the private key of an ordinary entry. So the person's normal database is closed to Linux Hello, unless Linux Hello holds the secret that opens all of it, passwords included.

Linux Hello can ask KeePassXC for the missing request. The maintainer's rule of 2026-12-22 is that Linux Hello may ask upstream but does not wait: it fills the gap itself at the same time ([constraint C4](../arc42/02-constraints.md#c4-changes-to-upstream-go-upstream)).

What makes a gap-filler possible, read in the source of KeePassXC 2.8.0. The first and third point were also tried with KeePassXC 2.7.10 (spike 0598):

- A passkey is an ordinary entry with documented field names (`KPEX_PASSKEY_PRIVATE_KEY_PEM`, `KPEX_PASSKEY_RELYING_PARTY` and others, in `EntryAttributes.cpp`).
- KeePassXC can have several databases open. An entry in a group named `AutoOpen` opens a second database along with the first (`DatabaseWidget::processAutoOpen`), and its browser part searches all open databases when that setting is on (`searchInAllDatabases` in `BrowserService.cpp`).
- The Rust library `keepass` (0.18.9, MIT licence, so constraint C2 allows linking it) reads and writes the same file format, KDBX 4. Its README calls writing experimental.

## Options

| Option | Pros | Cons |
| :-- | :-- | :-- |
| **H. A separate database for passkeys only** | Linux Hello never holds the secret to the person's passwords; works with KeePassXC as released; the passkeys stay in KeePassXC's own format | A portable passkey's private key is in Linux Hello's memory while it signs; passkeys already in the main database must be moved once |
| E. Linux Hello opens the person's whole database | Passkeys stay where they are | One fault in Linux Hello exposes every password |
| F. The person adds a field to each passkey entry by hand | No second database | Browser extensions that may read the entry get the key; every new passkey needs the manual step |
| I. Ship a patched KeePassXC until upstream has the change | The key stays in KeePassXC | Linux Hello must publish every security fix of a password manager; breaks invariant 6 and C4 (no forks) |
| G. No portable passkeys behind the virtual key | Nothing to build | Portable passkeys work only through the KeePassXC-Browser extension |

## Decision

**Option H.**

1. **A separate file.** Portable passkeys that Linux Hello serves live in a KDBX 4 database that holds only passkeys, stored with KeePassXC's own field names. The person can open, copy and synchronise it with KeePassXC like any other database.
2. **Opened under the PIN.** The person sets the database's password. Linux Hello keeps a copy that only the TPM can open, under the same rules as every other key: the PIN is the root, and a fingerprint or face works only in the unlock window of [ADR-0029](0029-biometric-unlock-tpm-policy.md).
3. **Never the main database.** Linux Hello does not ask for, store or accept the secret of a database that holds anything besides passkeys. If it finds another kind of entry in the file, it refuses to serve from it.
4. **One confined process.** Only the KeePassXC Provider Bridge reads the file and signs. It clears the key from memory after each signature. The Agent never receives the key.
5. **Invariant 2 is reworded** when this is accepted, in the same change as `SECURITY.md` and property P-10: "The private key of a device-bound passkey never leaves the TPM. The private key of a portable passkey is stored only in the person's KeePassXC passkey database and is used only inside the KeePassXC Provider Bridge."
6. **KeePassXC is asked at the same time** ([keepassxc#14318](https://github.com/keepassxreboot/keepassxc/issues/14318), [its text](../notes/keepassxc-client-data-hash-proposal.md)). When a KeePassXC release can sign over a client-data hash, the bridge uses that instead, decision 2's copy of the password is deleted, and invariant 2 gets its present wording back. The passkeys do not move, because the file is already KeePassXC's.
7. **Linux Hello writes the file only when a passkey is created or deleted,** never when it signs. It writes a new file, reads it back, checks that the old one has not changed meanwhile, and only then replaces it. It creates the database itself as KDBX 4 and refuses older formats.

## Consequences

**Easier:**

- Portable passkeys behind the virtual key no longer depend on another project's review and release.
- Moving to KeePassXC's own signing later changes the bridge, not the person's passkeys.

**Harder:**

- **The promise is weaker.** For portable passkeys, someone who takes over the bridge while it signs can copy the key. For TPM passkeys nothing changes.
- Linux Hello writes a file that holds irreplaceable keys, with a library whose writing is experimental.
- **KeePassXC can lose a passkey of its own.** If the file changes while its "register a passkey" dialog is open, it reports success but does not store the passkey (6 of 6 tries in spike 0598). Decision 7 makes that rare, not impossible, and the documentation must say so.
- A new dependency with its own cryptography must pass `cargo-deny`, and its writing needs fuzzing and tests against a real KeePassXC.

## Not decided or not checked

- The trial used KeePassXC 2.7.10 and a script in place of a browser. Version 2.8.0, a real website and a synchronised file were not tried.
- Where the file lives and which account the bridge runs as. The bridge must read a file that belongs to the person, while the Agent is a system service.
- How the person types the database password: it must not go through a program that [ADR-0021](0021-pin-transport.md) would not trust with the PIN.
