---
type: spike
subject: What does one passkey sign-in cost on the TPM, command by command, and which way of loading the keys keeps it within budget L5?
artifact: spike
status: open
owner: "@atterdag"
concepts: [tpm, passkey, latency, resource-manager, tss-esapi]
tags: [spike, tpm, performance]
sources: ["0119-rp-bound-credential-keys.md", "0094-virtual-ctap-end-to-end.md", "0120-resident-keys-presence-and-uv.md", "../arc42/10-quality-requirements.md", "https://github.com/LinuxHello/linux-hello/issues/154", "https://github.com/LinuxHello/linux-hello/issues/210", "https://trustedcomputinggroup.org/resource/tpm-library-specification/"]
date: 2026-12-08
issue: https://github.com/LinuxHello/linux-hello/issues/154
---

# Spike 0154: the TPM cost of one passkey sign-in

This note is about how much TPM work one passkey sign-in takes, and how to arrange that work so it fits its time budget. After reading it you know which TPM commands a sign-in needs, what each cost on two software TPMs and on one computer's firmware TPM, which arrangement uses the fewest, two limits of the TPM that rule one arrangement out, and that on the firmware TPM measured no arrangement meets the budget. A discrete TPM has not been measured.

## Question

Linux Hello keeps each device-bound passkey as a key in the [TPM](../arc42/12-glossary.md#tpm-tpm-20), the security chip of the computer. The [TPM provider](../arc42/12-glossary.md#tpm-provider) signs with it when a website asks the browser to sign someone in (a `getAssertion` request). [Spike 0119](0119-rp-bound-credential-keys.md) settled the keys involved:

- the user's [root key](../arc42/12-glossary.md#root-key) **R**, an RSA 2048 key whose password is the PIN, under the TPM's storage primary key;
- the user's HMAC key **H** under R, which turns a website's name into the password of that website's key: `HMAC(H, SHA-256(rpId))`;
- the credential key **C** of that website, an elliptic-curve key (ECC P-256) under R, which signs.

The TPM cannot keep many keys at once. A key is stored outside it, as two encrypted blobs, and has to be *loaded* before use and *flushed* after. Each load, and each command, takes time. On a real TPM a command can take tens of milliseconds or more; the software TPM of earlier spikes is much faster. The budget is L5 in [Arc42 section 10.4](../arc42/10-quality-requirements.md): 700 ms from the browser's request to the signature, on a hardware TPM.

The question: **how long does each TPM command of a sign-in take, and which way of loading R, H and C meets the budget?** The issue also asks about two requests at once, about running out of room for keys, and about recovering after suspend.

## Time box

The issue asked for runs on a firmware TPM and a discrete TPM. The lead never runs anything on a hardware TPM, so the lead built the measuring tool and checked it on two software TPMs, and the maintainer ran it on one computer's firmware TPM. No discrete TPM was available. It took half a working day.

## Method

**The tool.** `make tpm-cost` in the maintainer's workstation repository builds `tpm-cost`, a small Rust program that uses the same TPM library as Linux Hello's provider (`tss-esapi`, at the revision linux-hello pins) and the provider's own key templates. It makes R, H and C once, as enrolment and registering a passkey would, then times every TPM command of a sign-in, ten sign-ins per arrangement. Every TPM command runs in a *salted session* with encrypted parameters, as the provider's do: a session is a TPM object that proves passwords without sending them in the clear and encrypts what crosses the wire.

**Four arrangements:**

| | What happens for each sign-in |
| :-- | :-- |
| A | Load R and H, compute the HMAC, flush H, load C, sign, flush C and R. One new session for each command that needs a password, as the provider does today. |
| B | R and H stay loaded while the session is unlocked; load C, sign, flush C. |
| C | R and H are saved once with `ContextSave` (the TPM hands out an encrypted copy of a loaded key, quicker to bring back than a fresh load); for each sign-in, bring them back with `ContextLoad`, then as A. |
| D | As C, with **one** session for the HMAC, the load of C and the signature, kept open between commands (`continueSession`). |

It also tried two sign-ins at the same time over two connections, and counted how many credential keys could be loaded side by side.

**Safety on a real TPM.** The tool makes only transient objects and flushes all of them; it makes nothing permanent (no `EvictControl`, no [NV index](../arc42/12-glossary.md#nv-index)), and it never sends a wrong password, so the TPM's lockout counter does not move. It refuses a real TPM unless told so explicitly (`HARDWARE=yes`).

**Where it ran**, 2026-12-08:

1. **swtpm over a socket**, on a development computer: a software TPM the program talks to directly, with no resource manager in between.
2. **The Ubuntu 26.04 test VM**, through `/dev/tpmrm0`: the kernel's *resource manager*, the path the provider uses on a real computer. The resource manager lets several programs share the TPM by saving and restoring their keys around each command. The VM's TPM is a software TPM too, reached through an emulated TPM device.
3. **A firmware TPM** (a TPM built into the processor's firmware, not a separate chip), on the maintainer's Ubuntu 26.04 computer, through `/dev/tpmrm0`. Run by the maintainer. The note names the kind of TPM only, not its maker or firmware version.

## Evidence

**Once, not per sign-in** (median ms):

| Command | swtpm, socket | VM, `/dev/tpmrm0` | Firmware TPM, `/dev/tpmrm0` |
| :-- | --: | --: | --: |
| CreatePrimary, the RSA 2048 storage primary (at each provider start) | 39 | 87 | 2649 |
| Create R, RSA 2048 (enrolment) | 19 | 117 | 949 and 1510 (two runs) |
| Create H (enrolment) | 3 | 58 | 148 |
| Create C, ECC P-256 (registering a passkey) | 4 | 60 | 157 |

**Per sign-in** (median of ten; "calls" counts the timed TPM commands, including closing each used session):

| Arrangement | Calls | swtpm, socket | VM, `/dev/tpmrm0` | Firmware TPM, `/dev/tpmrm0` |
| :-- | --: | --: | --: | --: |
| A, load everything, one session per command | 16 | 26.5 ms | 1030 ms | 2983 ms |
| B, R and H kept loaded | refused | refused | refused | refused |
| C, ContextLoad R and H | 14 | 17.1 ms | 810 ms | 2490 ms |
| D, as C with one session | 10 | 11.7 ms | 580 ms | **1761 ms** |

The budget is 700 ms. On the firmware TPM even D takes 2.5 times that, and Firefox, which asks the authenticator twice per sign-in, would wait about 3.5 s. The spread was small: the slowest of ten D sign-ins took 1797 ms.

Per command in the VM, from the run of arrangement A: Load R 134 ms, Load H 68, HMAC 69, Load C 68, Sign 69, StartAuthSession 64, FlushContext 35 to 61 (closing a used session also 61). On the socket swtpm every command took 0.1 to 4 ms.

Per command on the firmware TPM (median ms):

| Command | A | D |
| :-- | --: | --: |
| Load R (A) or ContextLoad R (D) | 329 | 121 |
| Load H (A) or ContextLoad H (D) | 176 | 181 |
| StartAuthSession, salted | 206 | 207 |
| HMAC | 201 | 201 |
| FlushContext H | 153 | 164 |
| Load C | 176 | 175 |
| Sign | 203 | 203 |
| FlushContext C | 153 | 153 |
| FlushContext R | 92 | 92 |
| Close a used session | 189 | 189 |

**Every command costs about 100 to 200 ms through the resource manager, even one without cryptography** (an inference from the figures; the TPM's own time and the resource manager's were not measured apart). `FlushContext` only discards a loaded object, yet it took 92 ms when two objects were loaded on the connection (the primary and R), 153 ms with three, and 189 ms for a session with three objects loaded. The resource manager restores each loaded object before every command and saves it again after (see B below), so every object a connection keeps loaded adds about 60 ms to every command on this TPM. The VM shows the same pattern at a smaller scale (35 ms with two objects, 61 with three). The earlier reading of the VM figures, that the emulated device caused most of the time, is withdrawn: the resource manager's work explains it better. What carries over between TPMs is the *number* of commands *and* the number of objects kept loaded while they run.

**Closing a session is a command of its own.** The provider ends every session after the one command it was made for. With the TSS library's defaults the TPM keeps the session open until then, so each such session costs two extra round trips: open it, close it. Over the socket that is invisible (0.1 ms); through the resource manager in the VM it was 61 ms each, four times per sign-in in arrangement A.

**Arrangement B does not fit, even through the resource manager.** With the primary, R and H loaded, loading C was refused with `TPM_RC_OBJECT_MEMORY` ("out of memory for object contexts"), on both TPMs. The software TPM has three slots for loaded objects, and the primary, R and H fill them. Through `/dev/tpmrm0` it was refused the same way: the resource manager restores every key a connection has loaded before each command, so one connection still has only the TPM's own slots. That reading of the kernel's resource manager is from its behaviour here; its source was not read. The same limit showed in the slot count: with the primary and R loaded, one credential key fitted and the second was refused. The TPM specification requires at least three such slots. The firmware TPM has three as well: B was refused there too (the device answered "out of memory", `ENOMEM`, and the connection was unusable afterwards), and with the primary and R loaded one credential key fitted and the second was refused.

**Two sign-ins at once** (two connections through `/dev/tpmrm0`, ten of arrangement A each): all twenty succeeded, none refused, in the VM and on the firmware TPM. Each took about twice as long as one alone (VM 2000 ms instead of 1030; firmware TPM 6020 ms instead of 2983): the resource manager ran their commands one after the other.

**Starting the provider costs seconds on the firmware TPM.** Making the RSA 2048 storage primary took 2649 ms (four runs, all within 26 ms of each other), and creating R at enrolment about 1 to 1.5 s. The provider makes the primary at each start, so the first sign-in after the provider starts pays it once.

## Answer

**Use arrangement D and rule out B, on every TPM measured. On the one firmware TPM measured, D still takes 1761 ms, 2.5 times the 700 ms budget L5. As things stand, L5 is not met on that TPM.**

- **Use D**: after the PIN unlocks the session, save R's and H's contexts once; for each sign-in, bring them back with `ContextLoad`, compute the HMAC, flush H **before** loading C, sign, and flush C and R, all in one salted session kept open for the sign-in. That is 10 TPM commands instead of A's 16, and it never needs more than three loaded objects, the primary included.
- **Do not keep R and H loaded (B).** It needs four object slots, and a TPM may have only three. The resource manager does not lift that limit for one connection.
- **Flush H before loading C, in every arrangement.** With the primary, R and H loaded, a TPM with three slots cannot load or even create C. Enrolment must do the same.
- **Two requests at once are safe** through `/dev/tpmrm0`: both succeed, at about twice the time each.
- **D does not meet 700 ms on the firmware TPM measured** (1761 ms). Fewer commands alone cannot close the gap: even D's 10 commands cost about 175 ms each.
- **Keep as few objects loaded as possible while a sign-in runs**, since each one adds to every command through the resource manager. D does not need the primary once R's context is saved, yet the tool kept it loaded throughout. How much flushing it saves has not been measured; on the figures above it could be about 60 ms per command, roughly 600 ms per sign-in (an estimate).
- **Before changing L5 or the design, measure two things** (a follow-up, not done here): D with the primary flushed, and the same commands on `/dev/tpm0`, the TPM without the resource manager (needs root), to split the TPM's own time from the resource manager's. Then decide whether L5 is achievable on firmware TPMs or should be revised.

### Tests the TPM Key Service should get

From the failure cases above, for the provider when it signs passkeys:

- `an_assertion_never_holds_more_than_three_objects_loaded`: on swtpm, which has three slots, a sign-in succeeds with the primary loaded.
- `two_assertions_at_once_both_succeed`: two connections through a resource manager.
- `a_saved_context_that_no_longer_loads_falls_back_to_loading_the_key`: a saved context does not survive a TPM reset (a reboot), by the TPM specification; the provider must then load R and H from their blobs. Not tried here.

### Not covered

- **A discrete TPM** (a separate chip). Only one firmware TPM was measured; other firmware TPMs may differ.
- **The TPM without the resource manager** (`/dev/tpm0`), and **D with the primary flushed**: see the Answer.
- **Suspend and resume**, and whether saved contexts survive them (the specification says contexts survive a suspend that saves the TPM's state and not a reboot). Not tried.
- **The provider itself**: it does not sign passkeys yet. The tool follows the planned sequence with the provider's templates, not the provider's code.

### Reproduce

In the workstation repository:

```sh
make tpm-cost                                         # a fresh software TPM, started and stopped by the script
make tpm-cost TCTI=device:/dev/tpmrm0 HARDWARE=yes    # this machine's TPM (needs the tss group, or sudo)
```

In one sentence: a passkey sign-in can be done in 10 TPM commands with no more than three keys loaded at a time, which is the arrangement to use, but on the firmware TPM measured even that takes 1761 ms against a 700 ms budget, so the next step is to measure where that time goes before deciding whether to change the design or the budget.
