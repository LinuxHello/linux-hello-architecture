---
type: spike
subject: Where the passkey database lives, which account the KeePassXC bridge runs as, and how the PIN opens the database
artifact: spike
status: answered
owner: "@atterdag"
concepts: [keepassxc, keepassxc-provider, kdbx, portable-passkeys, tpm, sealing, apparmor, systemd]
tags: [spike, keepassxc, passkeys, tpm, security]
sources: ["../adr/0035-portable-passkeys-in-a-separate-database.md", "../adr/0029-biometric-unlock-tpm-policy.md", "../adr/0021-pin-transport.md", "../adr/0034-prompt-ui-program.md", "0598-separate-passkey-database.md", "https://github.com/LinuxHello/linux-hello/issues/658", "https://github.com/keepassxreboot/keepassxc/blob/2.8.0/src/core/Database.cpp"]
date: 2026-12-22
issue: https://github.com/LinuxHello/linux-hello/issues/658
---

# Spike 0658: where the passkey file lives, and how the PIN opens it

Linux Hello will keep *portable* passkeys, the ones a person can copy to another computer, in a file of the password manager KeePassXC that holds only passkeys ([ADR-0035](../adr/0035-portable-passkeys-in-a-separate-database.md)). A small program of Linux Hello, the *KeePassXC bridge*, opens that file and signs. The decision left three things open, without which the bridge cannot run. This note says what was tried for each, what works, and what was decided from it.

## Question

1. Where does the file live, and as which user account does the bridge run? The file belongs to the person, and KeePassXC must be able to open and save it. The Agent, Linux Hello's central service, runs as an account of its own and cannot read anyone's home directory.
2. How does Linux Hello keep the file's password, so that only the PIN, or a fingerprint while the *unlock window* is open, gives it back? The unlock window is the time between typing the PIN and the next lock, logout or restart; only then may a fingerprint stand in for the PIN.
3. How does the person type that password when the file is set up, without a program seeing it that must not see the PIN either?

## Method

- **The password in the TPM.** The Trusted Platform Module (TPM) is a chip that keeps keys so that no program can copy them out. A throwaway change to Linux Hello's TPM provider, the program that talks to the chip, *sealed* a password: the TPM encrypts it under the person's *root key*, the key in the chip that their PIN opens, and gives it back only when that key is opened. Run against swtpm, a TPM in software.
- **The bridge's account.** In a disposable Ubuntu 26.04 virtual machine a stand-in for the bridge, a Python program, ran as the person but in a system service with its own AppArmor profile. AppArmor is the part of Linux that limits which files a program may touch. A second program of the same person then tried to get at it.
- **The alternative, an account of its own.** Access rights for a second account were set on scratch files with `setfacl`, and the file was replaced in the ways a program can save it. How KeePassXC saves was read in its source, version 2.8.0, not tried: KeePassXC was not installed in the virtual machine.

## Evidence

**The password sealed under the root key** (software TPM):

| Check | Result |
| :-- | :-- |
| The right PIN gives it back | Yes, also after a reboot |
| A wrong PIN | Nothing, and it counts toward the TPM's lockout, after which it refuses every PIN for a while |
| A fingerprint match while the unlock window is open | Gives it back |
| A match after a lock, or after a reboot | Nothing |
| After a PIN change | The new PIN opens the same sealed copy; the old one does not |
| Under another person's root key | Refused |
| Longest password | 128 bytes; the TPM refuses 129 |

**The bridge as the person, in a system service with its own profile** (virtual machine):

| Check | Result |
| :-- | :-- |
| It reads the file and replaces it with a new one | Yes |
| It opens another file in the home directory (`.bashrc`) | Refused by its profile |
| Another program of the same person reads its memory or attaches a debugger | Refused |
| That program starts such a service itself | Refused |
| That program stops the bridge, or copies the encrypted file | Possible |

The last row is no loss against today: the file is the person's own, so every program of that person can copy or delete it whatever account the bridge has. What they get is an encrypted file.

**An account of its own for the bridge.** It needs an extra access right on the person's home directory and on every directory down to the file, because Ubuntu's home directories are closed to other accounts. The right also depends on how a program saves. When the file was replaced by a private temporary file, the right was still listed but no longer had any effect, and the bridge would have been locked out. It kept working only when the old file's mode was copied to the new one. KeePassXC's usual way of saving should do that, but a file synchroniser need not.

## Answer

1. **The bridge should run as the person, in a system service with its own AppArmor profile,** as Linux Hello's prompt window does ([ADR-0034](../adr/0034-prompt-ui-program.md)). The file lives in one fixed directory in the home directory, `~/.local/share/linuxhello/`, so that the profile can name it.
2. **The password can be sealed under the person's root key.** The rules are then those of every other key: the PIN opens it, and a match only inside the unlock window of [ADR-0029](../adr/0029-biometric-unlock-tpm-policy.md).
3. **The password can travel the way the PIN does:** typed into a program that may take the PIN, and sent over the Agent's PIN socket instead of the message bus ([ADR-0021](../adr/0021-pin-transport.md)). This was reasoned from the existing design and not tried.

All three are in the amendment of [ADR-0035](../adr/0035-portable-passkeys-in-a-separate-database.md), which the maintainer accepted on 2026-12-22 ([linux-hello#661](https://github.com/LinuxHello/linux-hello/issues/661)). They were the maintainer's to accept because they decide who can reach the passkeys.

## Not checked

- A hardware TPM, KeePassXC itself saving into the directory, and a file synchroniser.
- The real bridge in the service; only a stand-in ran there.
- Home directories that are encrypted or on a network drive.
