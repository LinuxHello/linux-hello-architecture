---
type: spike
subject: Can Linux Hello and KeePassXC share one KDBX file that holds only passkeys, each signing with passkeys the other made, without losing any?
artifact: spike
status: answered
owner: "@atterdag"
concepts: [keepassxc, keepassxc-provider, kdbx, portable-passkeys, client-data]
tags: [spike, keepassxc, passkeys]
sources: ["0580-keepassxc-behind-the-virtual-key.md", "../adr/0035-portable-passkeys-in-a-separate-database.md", "https://github.com/LinuxHello/linux-hello/issues/598", "https://crates.io/crates/keepass/0.18.9", "https://github.com/keepassxreboot/keepassxc/tree/2.7.10/src"]
date: 2026-12-22
issue: https://github.com/LinuxHello/linux-hello/issues/598
---

# Spike 0598: one passkey file, used by both Linux Hello and KeePassXC

[ADR-0035](../adr/0035-portable-passkeys-in-a-separate-database.md) keeps portable passkeys, the ones a person can copy to another computer, in a separate database of the password manager KeePassXC. Linux Hello signs with them itself. That only works if both programs understand each other's files and do not destroy each other's changes. This note tells you what was tried, what works, and which rules the provider must follow.

## Question

Can a small Rust program and a real KeePassXC use the same KDBX file (KeePassXC's file format), each signing with passkeys the other made, and is anything lost when both write?

## Method

A throwaway program with the Rust library `keepass` 0.18.9 (MIT licence, its `save_kdbx4` option on) and KeePassXC 2.7.10, the version in Ubuntu 26.04, in a disposable Ubuntu 26.04 virtual machine. A script spoke KeePassXC's browser protocol as its browser extension does, and pressed the confirm buttons in its dialogs. Each signature was checked against the passkey's public key. No browser, website or TPM took part.

## Evidence

| Check | Result |
| :-- | :-- |
| KeePassXC opens a file the library wrote and shows the passkey | Yes, in its window and in `keepassxc-cli` |
| KeePassXC signs with a passkey the library made | Yes, the signature verifies |
| The library reads a passkey KeePassXC made | Yes |
| It signs over a bare client-data hash with that passkey, as a security key must | Yes, the signature verifies |
| KeePassXC notices a passkey added while it has the file open | Yes, it reloads by itself and signs with it |
| Nothing is lost when KeePassXC saves after that | Yes, all passkeys are there |
| Nothing is lost when the library writes **while KeePassXC's "register a passkey" dialog is open** | **No.** In 6 of 6 tries KeePassXC reported success to the caller, and its new passkey was not in the file |

**The loss.** A website would have accepted a passkey that then exists nowhere. The likely cause, read in the source and not proven: KeePassXC reloads the file while the dialog is open and then stores the new passkey in the copy it has already replaced. Any program that changes the file at that moment, such as a file synchroniser, would trigger it too. In four other tries, with the write shortly after the confirmation, nothing was lost.

**Also in KeePassXC 2.8.0.** The loss was tried again on 2.8.0, the latest release, with KeePassXC's own command-line tool making the outside change: 3 of 3 passkeys were lost, and 2 of 2 were saved when nothing changed the file. It was reported to KeePassXC as [keepassxc#14319](https://github.com/keepassxreboot/keepassxc/issues/14319).

**Fixed in KeePassXC, not yet released.** KeePassXC closed the report as a duplicate: the fix ([keepassxc#14011](https://github.com/keepassxreboot/keepassxc/pull/14011)) was merged into its development code on 2026-11-12, after 2.8.0. It closes the dialog when the database is reloaded, replaced or locked, so the registration fails visibly instead of losing the passkey. It is planned for 2.8.1, which has no date. The fix was read in the source, not tried.

**File versions.** The library writes only KDBX 4. `keepassxc-cli db-create` made a KDBX 3.1 file, which the library refuses to write. KeePassXC saves as KDBX 4.0, and the library refuses that too until its `upgrade` call raises the file to 4.1. KeePassXC reads the result.

**A trap in the trial.** This KeePassXC build crashed when started with `--pw-stdin`, also with a database of its own. The trial typed the password into the window instead.

## Answer

**Yes, with rules.** The two programs can share the file. The provider must:

1. **Write only when a passkey is created or deleted.** Signing never writes. This keeps the moment in which KeePassXC can lose a passkey rare.
2. **Write a new file, read it back, check that the old one has not changed since it was read, and only then replace it.** If it has changed, start again from the new content.
3. **Create the database itself, as KDBX 4,** and refuse an older format with a clear message.

What remains: if Linux Hello stores a new passkey at the same moment as the person registers another one in KeePassXC, KeePassXC loses its own. The documentation must say so. This was seen on KeePassXC 2.7.10 and 2.8.0; the fix is planned for 2.8.1 (keepassxc#14319).

## Not checked

KeePassXC's fix for the lost passkey; the other checks of the table on KeePassXC 2.8.0; a real browser or website; two computers synchronising the file; a file with several hundred passkeys; how long opening takes with stronger password settings.
