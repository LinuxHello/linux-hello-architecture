---
type: adr
subject: Linux Hello serves portable passkeys from a separate KeePassXC database that holds only passkeys, instead of waiting for KeePassXC to sign for it
artifact: adr
status: accepted
owner: "@atterdag"
concepts: [keepassxc, keepassxc-provider, portable-passkeys, kdbx, tpm, key-custody, upstream]
tags: [adr, security, keepassxc, passkeys]
sources: ["0005-provider-path.md", "0018-user-policy-layer.md", "0029-biometric-unlock-tpm-policy.md", "0033-ctap2-requests-reach-the-agent.md", "../spikes/0580-keepassxc-behind-the-virtual-key.md", "../spikes/0598-separate-passkey-database.md", "../spikes/0658-where-the-passkey-file-lives.md", "../notes/keepassxc-client-data-hash-proposal.md", "../arc42/02-constraints.md", "https://github.com/LinuxHello/linux-hello/issues/580", "https://github.com/LinuxHello/linux-hello/issues/598", "https://github.com/keepassxreboot/keepassxc/tree/2.8.0/src", "https://crates.io/crates/keepass/0.18.9"]
date: 2026-12-23
---

# ADR-0035: Portable passkeys live in a separate KeePassXC database that Linux Hello can open

## Status

Accepted, 2026-12-22: option H, decided by the maintainer on [linux-hello#598](https://github.com/LinuxHello/linux-hello/issues/598). It changes a published security promise (invariant 2 of linux-hello's `AGENTS.md`). [Spike 0598](../spikes/0598-separate-passkey-database.md) tried it with a real KeePassXC; decision 7 comes from it. The provider is not built. KeePassXC turned down the request of decision 6 on the same day (see *KeePassXC's answers*); the decision stands. Amended 2026-12-22 (accepted, option A of [linux-hello#661](https://github.com/LinuxHello/linux-hello/issues/661)): where the file lives, which account the bridge runs as, and how its password is kept and typed; see *Amendment 2026-12-22*. Amended 2026-12-23 (accepted, option A of [linux-hello#678](https://github.com/LinuxHello/linux-hello/issues/678)): the Agent keeps a list of the portable passkeys; and the same day (option A of [linux-hello#708](https://github.com/LinuxHello/linux-hello/issues/708)): the list also holds the account names. See *Amendment 2026-12-23* for both.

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
- **KeePassXC can lose a passkey of its own.** If the file changes while its "register a passkey" dialog is open, it reports success but does not store the passkey (6 of 6 tries in spike 0598, and 3 of 3 on KeePassXC 2.8.0; reported as [keepassxc#14319](https://github.com/keepassxreboot/keepassxc/issues/14319)). KeePassXC has since fixed this in its development code, but no release has the fix yet (see *KeePassXC's answers*). Decision 7 makes the loss rare, not impossible, and the documentation must say so for the releases without the fix.
- A new dependency with its own cryptography must pass `cargo-deny`, and its writing needs fuzzing and tests against a real KeePassXC.

## KeePassXC's answers, 2026-12-22

KeePassXC's maintainers answered both messages on the day they were sent, and closed both as duplicates. Neither answer changes the decision.

**The request to sign for Linux Hello (decision 6) was turned down as it was put** ([keepassxc#14318](https://github.com/keepassxreboot/keepassxc/issues/14318)). One maintainer wrote that it is not acceptable if it breaks normal passkey use. Another counted it as part of their wish to work with desktop apps, and said that KeePassXC would support a protocol, for example a standard that Linux desktops adopt, but not one particular program. They also noted that Linux Hello is at an early stage (pre-alpha).

So the separate database is not a stopgap with an end in sight. Decision 6's switch to KeePassXC's own signing stays possible, but it would need such a standard first, and Linux Hello knows of none today.

**The lost passkey was already fixed** ([keepassxc#14319](https://github.com/keepassxreboot/keepassxc/issues/14319)). The change ([keepassxc#14011](https://github.com/keepassxreboot/keepassxc/pull/14011), merged on 2026-11-12) closes the "register a passkey" dialog when the database is reloaded, replaced or locked. The person then has to register again, instead of being told that a passkey was saved when it was not. This was read in the source, not tried. The fix is planned for KeePassXC 2.8.1, which has no date; version 2.8.0 does not have it. Decision 7 stays, because people will keep using releases without the fix.

## Not decided or not checked

- The trial used KeePassXC 2.7.10 and a script in place of a browser. On version 2.8.0 only the lost passkey was tried. A real website and a synchronised file were not tried.
- Where the file lives, which account the bridge runs as and how the person types the database password were open here. The amendment below decides them.

## Amendment 2026-12-22 (accepted): where the file lives and how it is opened

Decided by the maintainer on [linux-hello#661](https://github.com/LinuxHello/linux-hello/issues/661) (option A). Built and tested: the bridge with its unit and profile, and the set-up of the file with its password kept in the TPM ([linux-hello#675](https://github.com/LinuxHello/linux-hello/issues/675)). So is a sign-in with the passkeys in the file, by the PIN or by a fingerprint in the unlock window ([linux-hello#580](https://github.com/LinuxHello/linux-hello/issues/580)). Not built yet: making a passkey in the file ([linux-hello#711](https://github.com/LinuxHello/linux-hello/issues/711)).

The decision above had left open where the passkey file lives, which account the bridge runs as, and how the person gives Linux Hello the file's password. The bridge cannot be built without them. [Spike 0658](../spikes/0658-where-the-passkey-file-lives.md) tried the first two; the third is reasoned from the way the PIN travels today.

In plain words: the file stays in the person's home directory, the bridge runs as that person but walled off from their other programs, and the password is locked in the TPM chip under the same rules as the person's other keys.

| Option | Pros | Cons |
| :-- | :-- | :-- |
| **A. The bridge runs as the person, in a system service with its own AppArmor profile** (chosen) | KeePassXC and file synchronisers work with the file as with any other; no change to the home directory's rights; the same pattern as the prompt window | A program of the same person can stop the bridge |
| B. The bridge has an account of its own and gets access to the file in the home directory | A program of the person cannot stop it | Needs extra rights on the home directory; a program that saves the file in another way can lock the bridge out |
| C. The file lives in a system directory shared by the person and the bridge | No change to the home directory | The person has to look for their passkeys outside their home, where backup and synchronisation do not reach |

**Option A,** in these parts:

1. **The place.** `~/.local/share/linuxhello/passkeys.kdbx`, created by Linux Hello with access for the person only. The directory is fixed, so that the bridge's profile can name it and nothing else in the home directory.
2. **The account.** One service per person, `linuxhello-kpxc-bridge@<uid>.service`, started by the Agent when a request needs it. It has no network, leaves no core dump, and refuses to start unless its profile is enforced.
3. **The password** is sealed under the person's root key: the PIN gives it back, and a fingerprint or face match does so only in the unlock window of [ADR-0029](0029-biometric-unlock-tpm-policy.md). It has at most 128 bytes, the most the TPM seals. A PIN change keeps it. A reset ([ADR-0003](0003-destructive-reset.md)) loses the sealed copy but not the file, so the person types the password again.
4. **Its way to the bridge.** The TPM provider gives the password to the Agent for one request, and the Agent sends it to the bridge over a socket, never over the message bus. Both wipe it afterwards.
5. **Typing it.** The person types it, after the PIN, into a program that may take the PIN, and it travels over the Agent's PIN socket ([ADR-0021](0021-pin-transport.md)). The method that announces it gets its name in an amendment to ADR-0021.

**What gets weaker, to be written into the threat model.** An attacker who has taken over the Agent can read the password during an open unlock window. Together with a copy of the file that gives them every portable passkey for good. With a passkey in the TPM the same attacker can only use it while they are there.

Tests the code will name: `the_passkey_database_password_opens_only_with_the_pin_or_in_the_window`, `the_bridge_opens_no_other_file_of_the_person`, `a_program_of_the_same_person_cannot_read_the_bridges_memory`.

## Amendment 2026-12-23 (accepted): the Agent keeps a list of the portable passkeys

Decided by the maintainer on [linux-hello#678](https://github.com/LinuxHello/linux-hello/issues/678) (option A). Built and tested ([linux-hello#710](https://github.com/LinuxHello/linux-hello/issues/710)); that the list is renewed when a portable passkey is made waits until one can be made ([linux-hello#711](https://github.com/LinuxHello/linux-hello/issues/711)).

Before a browser asks the person anything, it asks the security key which passkeys it has. The person sees nothing of that question, so nobody has proved who they are at that moment. Portable passkeys are in an encrypted file that only the PIN, or a fingerprint in the unlock window, opens. Without an answer the browser moves on and never offers the passkey.

So the [Agent](../arc42/12-glossary.md#agent) keeps a list of what is in the file. It renews the list whenever the file is open anyway, because the person has just proved who they are.

| Option | Pros | Cons |
| :-- | :-- | :-- |
| **A. A list, renewed at PIN entry and at each use** (chosen) | The file never opens unless the person just proved who they are | A passkey made on another computer works here only after the next PIN entry |
| B. Open the file in the unlock window without asking | Always up to date | Any website visit can open the file while nobody is at the computer |
| C. Always ask first, then look | No list and no silent opening | Prompts for websites without a passkey, and Firefox skips portable passkeys |

**Option A,** in these parts:

1. **What the list holds.** For each portable passkey the SHA-256 hash of the website's name and the passkey's credential ID, the number by which the website knows it. Also the account name and the date the passkey was made, so that the person can pick the account ([linux-hello#708](https://github.com/LinuxHello/linux-hello/issues/708), below). No key and no website name.
2. **Where.** One file per person in the Agent's own state directory, next to the [Credential Index](../arc42/12-glossary.md#credential-index), readable by the Agent only.
3. **When it is renewed.** At each PIN entry that opens the person's keys, and at each creation or use of a portable passkey. Each renewal replaces the whole list.
4. **What it decides.** Whether a website is told that a passkey exists, and whether the window opens. It never decides that a signature is made: after the gesture the bridge looks in the file itself, and a passkey that is no longer there gives "no credentials".
5. **When it is damaged or missing,** no portable passkey is offered until the next PIN entry. It never falls back to opening the file.
6. **A reset deletes it,** together with the sealed password. Both come back when the person sets up the file again.

**What this tells others.** The hash of a website's name can be guessed by trying known names, and the account names can simply be read. Someone who can read the Agent's state directory, which takes root's rights, can therefore learn which websites a person has portable passkeys for, and under which account, without the password of the file. The Credential Index already tells the same for passkeys in the TPM.

**Why the account names are in the list.** With several passkeys for one website the person picks the account before a touch or the PIN counts ([ADR-0020](0020-presence-and-verification.md), amendment of 2026-12-23). At that moment the file is still closed, so the window can only show what the list holds. The first version of this amendment kept the names out and left the question open. The maintainer decided it on [linux-hello#708](https://github.com/LinuxHello/linux-hello/issues/708) the same day. The names are decided but not built; until they are, a website that fits several portable passkeys is refused.

| Option | Pros | Cons |
| :-- | :-- | :-- |
| **A. Keep the names in the list** (chosen) | The person chooses in the same way for both kinds of passkey, before anything counts | Someone with root's rights can read the account names without the file's password |
| B. Ask after the PIN: open the file, then show the accounts | No names are stored outside the file | The gesture is given before the account is known, which ADR-0020 rules out |
| C. Refuse websites with several portable passkeys | Nothing to build, nothing stored | A person with two accounts at a website cannot use either, unless the website names a passkey |

KeePassXC stores one name for a passkey and no separate display name. The window therefore shows that name and the date; the display name stays empty for a portable passkey.

Tests the code will name: `the_passkey_file_is_never_opened_for_a_silent_probe`, `the_list_of_portable_passkeys_is_renewed_at_a_pin_entry_and_at_each_use`, `a_damaged_list_offers_no_portable_passkey`, `the_list_holds_no_key_and_no_website_name`, `a_portable_passkey_is_chosen_by_its_account_name`.
