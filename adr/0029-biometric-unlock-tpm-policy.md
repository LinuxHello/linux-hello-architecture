---
type: adr
subject: How a fingerprint or face match is allowed to open a user's TPM root key, and what the TPM itself enforces about it
artifact: adr
status: accepted
owner: "@atterdag"
concepts: [tpm, root-key, policy-session, policy-signed, policy-nv, nv-index, clear-stclear, unlock, biometrics, lockout, invariant-1]
tags: [adr, security, tpm]
sources: ["../spikes/0136-biometric-match-ties-to-tpm.md", "../spikes/0011-tpm-root-key-change-auth.md", "../spikes/0142-revoke-old-root-key-blob.md", "0020-presence-and-verification.md", "0021-pin-transport.md", "https://github.com/LinuxHello/linux-hello/issues/136"]
date: 2026-12-04
---

# ADR-0029: A biometric match opens the root key only inside a window the TPM keeps

## Status

Accepted, 2026-12-06, on the maintainer's decision (proposed 2026-12-04), for [linux-hello#136](https://github.com/LinuxHello/linux-hello/issues/136). The maintainer chose option B on 2026-11-17, with option C as the fallback if B does not hold on a hardware TPM. [Spike 0136](../spikes/0136-biometric-match-ties-to-tpm.md) showed B on a software TPM. The maintainer accepted the decision before the run on a hardware TPM, which is still open: the code for B may be written now, and the run must pass before that code is released. If B fails there, the decision becomes C (see *If B fails on hardware*) and this record gets an amendment.

## Context

Linux Hello keeps a user's device-bound passkeys in the Trusted Platform Module (TPM), a chip that holds keys so that no program can copy them out ([glossary](../arc42/12-glossary.md#tpm-tpm-20)). They hang under one *root key* per user, and the TPM opens the root key only for the user's PIN, stretched first so that guessing is slow. Every signature with a passkey opens the root key again.

The user types the PIN once and then expects a fingerprint or a look at the camera to be enough. But the TPM cannot see a finger or a face. fprintd (the Linux service that reads fingerprint sensors) and Howdy (the face program Linux Hello uses) give the Agent, Linux Hello's system service, only "match" or "no match". Something in software turns that into "open the root key". The project's first rule says that this must not be a flag a program sets: "Biometrics only satisfy a TPM policy; they are never the root and never a flag in a daemon" (invariant 1 of `linux-hello`'s AGENTS.md). Read literally the rule cannot be met, because whatever the TPM checks, a program feeds it the match. Until now no document said what *is* enforced.

The decision is needed now because three parts build on it: the Agent's unlock state, the PAM module (the part of Linux's sign-in system, PAM, that asks Linux Hello at the login and lock screens) and the TPM provider (the part that signs with passkeys in the TPM). Without it, code would put a flag behind TPM words, and properties P-06, P-07 and P-15 of `linux-hello`'s `docs/security/properties.md` would test an assumption.

Three options were compared in the issue:

- **A.** The Agent keeps the PIN-derived value in memory for the session and uses it on a match. This is a secret in a daemon, and the TPM enforces nothing about when it is used.
- **B.** The root key gets a second way in, a TPM *policy* ([glossary](../arc42/12-glossary.md#tpm-policy-session)): a rule the TPM checks before it uses the key, which holds only between PIN entry and the next lock, logout or reboot.
- **C.** No biometric way to the keys: a match unlocks the screen only, and every passkey use needs the PIN.

## Decision

**A fingerprint or face match may open a user's root key only through a policy the TPM checks: the PIN was entered since the machine last started, the session has not been locked since, and the Agent's own TPM key approves this one use.** That is option B, in the form spike 0136 built.

1. **The root key keeps its password.** The root key R's password stays the stretched PIN, as today ([spike 0011](../spikes/0011-tpm-root-key-change-auth.md)), and wrong PINs keep counting toward the TPM's lockout. R gets a policy in addition, the *match branch*, which the TPM checks in two steps: the user's unlock index U holds 1 (the TPM command `PolicyNV`), and the Agent key A has signed this request (`PolicySigned`). Points 2 and 4 describe U and A.
2. **The unlock index U.** Each user gets one NV index, a 1-byte storage slot in the TPM's own memory ([glossary](../arc42/12-glossary.md#nv-index)), created with `TPMA_NV_CLEAR_STCLEAR`, so the TPM marks it unwritten at every start. 1 means "the PIN was entered", 0 means "locked". U can only be written through its own policy, one of two branches:
   - *PIN:* proof of the PIN with the PIN-proof key K (`PolicySecret(K)`). The Agent writes 1 when the user enters the PIN.
   - *Lock:* a signature by A, allowed only while U has been written since the last start (`PolicyNvWritten`). The Agent writes 0 when the session locks, when the user logs out, and before the machine suspends.
3. **The PIN-proof key K.** A small key under the same parent as R whose password is also the stretched PIN (the PIN after a slow calculation that makes guessing expensive). It exists because U's policy cannot name R (R's policy names U, and each object's name contains its policy). A PIN change changes K's password together with R's. K is a key and not an NV index, so the TPM's owner cannot replace it with one of their own ([spike 0142](../spikes/0142-revoke-old-root-key-blob.md)).
4. **The Agent key A.** One signing key of the Agent, created once, whose private half never leaves the TPM. Its password is a random secret in the Agent's own state, readable only by the Agent's user. A signs the TPM's nonce, a random number chosen for each request, so one approval opens one use and cannot be replayed. A is exempt from the lockout ("no DA"), so a fault in the Agent cannot lock the TPM.
5. **The lockout.** U and the credential keys are exempt from the TPM's lockout ("no DA"); R and K are not. The TPM keeps one lockout counter for every user (spike 0136, point 7), so without the exemption one user's wrong PINs would stop every other user's unlocked session too. U's password is empty and a credential key's password is a value the TPM computes, so the exemption gives a guesser nothing.
6. **The Agent locks on suspend.** A suspended TPM keeps U's value. The Agent writes 0 when logind, the Linux service that tracks sessions and sleep, announces that the machine is about to sleep, so a resume needs the PIN (or the lock screen's own rules) and not just a finger.

### What the TPM enforces, and what it does not

The TPM enforces:

- The PIN is needed after every start of the machine, a power loss included. Nothing written before the start counts, and even the Agent's key cannot write U until the PIN has.
- After a lock or logout a match opens nothing until the PIN is entered again, provided the Agent wrote the 0 (see below).
- Every use of the match branch carries a fresh signature by the Agent's key. A process that is not the Agent, even one with the user's rights and the key files, cannot use it.
- The TPM's owner gains nothing by replacing U.

The TPM does **not** enforce, and the threat model says so:

- **A compromised Agent** holds A's password and receives every match, so it can approve any use while the window is open. After a lock it can also reopen the window without the PIN, because the "lock" branch lets A write any value. That lasts until the next reboot.
- **A compromised fprintd or Howdy** can report a match that never happened. The Agent acts on it.
- **A missed lock:** if the Agent crashes or is stopped before it writes 0, the window stays open until the Agent writes 0 or the machine restarts.

So invariant 1 becomes what this enforces. The proposed wording, for the code pull request after this ADR is accepted:

> **The PIN is the root.** Keys hang off a TPM root key whose password is the PIN. A fingerprint or face match opens it only through a TPM policy that holds between PIN entry and the next lock, logout or reboot, and every use needs a fresh signature by the Agent's TPM key. The PIN is needed after every reboot. A compromised Agent, fprintd or Howdy can still approve uses while the window is open.

### Properties and tests

The follow-up code pull requests change these rows of `docs/security/properties.md`, with the tests:

| Property | Today | Becomes | Test |
| :-- | :-- | :-- | :-- |
| P-06 | A biometric match alone never releases a key | A match releases a key only while U holds 1 and with a fresh signature by A; before PIN entry, after lock or logout, and after a reboot it loads nothing | `biometric_match_outside_a_tpm_bounded_window_does_not_load_a_key` |
| P-07 | Unlock state is a satisfied TPM policy session, never a flag in the daemon | The PIN is needed after every reboot: the Agent holds no flag that a restart or a D-Bus call could set to open a key, and a window opened before a reboot is closed after it | `unlock_needs_the_pin_again_after_every_boot` |
| P-15 | An unlock ends after its configured duration and when the session locks | An unlock ends when the session locks, when the user logs out, before suspend and at reboot; lock, logout and suspend write 0 to U, and a reboot empties U | `unlock_ends_when_the_session_locks_or_the_user_logs_out` |

P-12 ("the PIN is never compared outside the TPM") is unchanged: the PIN still reaches only R and K. P-14 ("one user's failed PINs cannot lock out another user") keeps relying on the Agent's own per-user count, because the TPM cannot keep users apart; decision 5 keeps an unlocked session working during another user's lockout.

### If B fails on hardware

The hardware run must show, on one real TPM, that the match branch opens R after PIN entry and not after a lock, that `TPMA_NV_CLEAR_STCLEAR` empties U after a real reboot and keeps it over a real suspend, and how long one use takes. If any of these fails, the decision is C: a match unlocks the screen only, and a passkey needs the PIN or a fingerprint touch for each use. P-06 then says "biometrics unlock the screen only; a passkey request without the PIN is refused".

## Consequences

**Easier:**

- Invariant 1 can be stated as something tests check, instead of words that code could hide a flag behind.
- A stolen disk, a copied key file or a program running as the user cannot use the match branch: it needs the Agent's TPM key for each use, and after a reboot the PIN.
- A reboot is a hard reset of every biometric unlock, enforced by the chip.
- One user's wrong PINs no longer stop another user's unlocked session (decision 5).

**Harder:**

- Each user needs one NV index, and the TPM's storage for them is small. How many users one hardware TPM holds is not measured.
- The Agent needs a key of its own in the TPM, a PIN-proof key per user next to the root key, and a PIN change touches both.
- Every passkey use costs two more TPM commands and one signature by A. The time on hardware is not measured.
- The Agent must write 0 reliably on lock, logout and suspend; a missed write leaves the window open until the next reboot.
- The design trusts the Agent, fprintd and Howdy as before. It only removes the trust in everything else.
- The hardware run is still open. Until it passes, C stays possible, and the code for B must not be released.
