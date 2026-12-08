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

This note is about how much TPM work one passkey sign-in takes, and how to arrange that work so it fits its time budget. After reading it you know which TPM commands a sign-in needs, what each cost on two software TPMs and on one computer's firmware TPM, which arrangement is fastest, two limits of the TPM that rule one arrangement out, where the time goes on a real TPM (the kernel's resource manager, not the TPM's cryptography), and that on the firmware TPM measured no arrangement meets the budget. A discrete TPM has not been measured.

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

**Five arrangements:**

| | What happens for each sign-in |
| :-- | :-- |
| A | Load R and H, compute the HMAC, flush H, load C, sign, flush C and R. One new session for each command that needs a password, as the provider does today. |
| B | R and H stay loaded while the session is unlocked; load C, sign, flush C. |
| C | R and H are saved once with `ContextSave` (the TPM hands out an encrypted copy of a loaded key, quicker to bring back than a fresh load); for each sign-in, bring them back with `ContextLoad`, then as A. |
| D | As C, with **one** session for the HMAC, the load of C and the signature, kept open between commands (`continueSession`). |
| E | As D, with the storage primary flushed as soon as R's context is saved. Nothing in a sign-in needs the primary once R comes back by `ContextLoad`, so no object stays loaded between sign-ins. |

It also tried two sign-ins at the same time over two connections, counted how many credential keys could be loaded side by side, and timed `GetRandom`, a command that uses no key, with 0, 1, 2 and 3 objects loaded on the connection. With nothing else changing, the difference between those four times is what each loaded object costs a command.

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
| D, as C with one session | 10 | 11.7 ms | 580 ms | 1761 ms |
| E, as D with the primary flushed | 10 | 11.4 ms | 344 ms | **1091 ms** |

The budget is 700 ms. On the firmware TPM even E, the fastest, takes about 1.6 times that, and Firefox, which asks the authenticator twice per sign-in, would wait about 2.2 s. The spread was small: the slowest of ten E sign-ins took 1106 ms. The firmware TPM's figures for A to D come from two runs that agree within 4 % (D: 1761 and 1701 ms); E and the `GetRandom` figures below come from the second run. The VM's figures for E are from a run of five sign-ins.

Per command in the VM, from the run of arrangement A: Load R 134 ms, Load H 68, HMAC 69, Load C 68, Sign 69, StartAuthSession 64, FlushContext 35 to 61 (closing a used session also 61). On the socket swtpm every command took 0.1 to 4 ms.

Per command on the firmware TPM (median ms):

| Command | A | D | E |
| :-- | --: | --: | --: |
| Load R (A) or ContextLoad R (D, E) | 329 | 121 | 60 |
| Load H (A) or ContextLoad H (D, E) | 176 | 181 | 120 |
| StartAuthSession, salted | 206 | 207 | 147 |
| HMAC | 201 | 201 | 140 |
| FlushContext H | 153 | 164 | 103 |
| Load C | 176 | 175 | 115 |
| Sign | 203 | 203 | 142 |
| FlushContext C | 153 | 153 | 93 |
| FlushContext R | 92 | 92 | 32 |
| Close a used session | 189 | 189 | 129 |

E differs from D in one thing only, the primary not being loaded, and every one of its commands is about 60 ms cheaper.

**Almost all of that time is the kernel's resource manager, not the TPM's own work.** `GetRandom`, which uses no key, took:

| Objects loaded on the connection | swtpm, socket | VM, `/dev/tpmrm0` | Firmware TPM, `/dev/tpmrm0` |
| --: | --: | --: | --: |
| 0 | 0.1 ms | 1.4 ms | 1.3 ms |
| 1 | 0.1 ms | 23.4 ms | 61.4 ms |
| 2 | | | 123.5 ms |
| 3 | | | 181.8 ms |

On the firmware TPM each loaded object adds 60 ms to every command, in a straight line; the command itself takes about 1 ms. The resource manager restores every object a connection has loaded before each command and saves it again after (see B below), and on this TPM restoring and saving one object takes about 60 ms. Over a socket, with no resource manager, the number of objects makes no difference. This settles what the first run could only infer. It also withdraws the earlier reading of the VM figures, that the emulated device caused most of their time: the VM shows the same effect, at 22 ms per object. An open *session* is saved and restored too, but costs less: in E, the HMAC runs with R, H and the session loaded and takes 140 ms, about 20 ms more than the two keys alone explain (an inference from the per-command figures, not measured apart). What carries over between TPMs is therefore the *number* of commands times the *number* of objects loaded while they run.

**Closing a session is a command of its own.** The provider ends every session after the one command it was made for. With the TSS library's defaults the TPM keeps the session open until then, so each such session costs two extra round trips: open it, close it. Over the socket that is invisible (0.1 ms); through the resource manager in the VM it was 61 ms each, four times per sign-in in arrangement A.

**Arrangement B does not fit, even through the resource manager.** With the primary, R and H loaded, loading C was refused with `TPM_RC_OBJECT_MEMORY` ("out of memory for object contexts"), on both TPMs. The software TPM has three slots for loaded objects, and the primary, R and H fill them. Through `/dev/tpmrm0` it was refused the same way: the resource manager restores every key a connection has loaded before each command, so one connection still has only the TPM's own slots. That reading of the kernel's resource manager is from its behaviour here; its source was not read. The same limit showed in the slot count: with the primary and R loaded, one credential key fitted and the second was refused. The TPM specification requires at least three such slots. The firmware TPM has three as well: B was refused there too (the device answered "out of memory", `ENOMEM`, and the connection was unusable afterwards), and with the primary and R loaded one credential key fitted and the second was refused.

**Two sign-ins at once** (two connections through `/dev/tpmrm0`, ten of arrangement A each): all twenty succeeded, none refused, in the VM and on the firmware TPM. Each took about twice as long as one alone (VM 2000 ms instead of 1030; firmware TPM 6020 ms instead of 2983): the resource manager ran their commands one after the other.

**Starting the provider costs seconds on the firmware TPM.** Making the RSA 2048 storage primary took 2649 ms (four runs, all within 26 ms of each other), and creating R at enrolment about 1 to 1.5 s. The provider makes the primary at each start, so the first sign-in after the provider starts pays it once.

## Answer

**Use arrangement E and rule out B. On the one firmware TPM measured, E takes 1091 ms, about 1.6 times the 700 ms budget L5, so L5 is not met there. Nearly all of the time is the kernel's resource manager saving and restoring loaded objects, about 60 ms per object per command; the TPM's own work is small. Do not change L5 or the design on this one TPM: measure a discrete TPM first, then decide.**

- **Use E**: after the PIN unlocks the session, save R's and H's contexts once and flush the primary; for each sign-in, bring R and H back with `ContextLoad`, compute the HMAC, flush H **before** loading C, sign, and flush C and R, all in one salted session kept open for the sign-in. That is 10 TPM commands instead of A's 16, with never more than two keys and one session loaded at once. On the firmware TPM it is 610 ms faster than D and 1.9 s faster than A.
- **Do not keep R and H loaded (B).** It needs four object slots, and a TPM may have only three. The resource manager does not lift that limit for one connection.
- **Flush H before loading C, in every arrangement.** With the primary, R and H loaded, a TPM with three slots cannot load or even create C. Enrolment must do the same.
- **Two requests at once are safe** through `/dev/tpmrm0`: both succeed, at about twice the time each.
- **Keep as few objects loaded as possible while a sign-in runs.** Through the resource manager every loaded object, a session included, costs every command its save and restore. This is the rule E follows; any later change to the sign-in should be judged by commands times loaded objects, not by commands alone.
- **E does not meet 700 ms on the firmware TPM measured** (1091 ms). The remaining time is mostly the resource manager's, and the provider cannot avoid it: `/dev/tpmrm0` is how a program shares the TPM with others, and the user-space resource manager (`tpm2-abrmd`) saves and restores objects in the same way (an assumption, not measured).
- **What could close the gap, for the maintainer to weigh (the recommendation above is the last of these):**
  - *Accept a different budget on firmware TPMs.* L5 was set before any measurement. 1.1 s per sign-in is noticeable but works.
  - *Fewer objects per command.* For example, C's password could come from somewhere other than an HMAC in the TPM, removing H and two commands. That changes the key design of [spike 0119](0119-rp-bound-credential-keys.md) and needs an ADR.
  - *Measure first.* A discrete TPM may save and restore objects faster or slower than this firmware TPM; the decision should rest on more than one TPM.

### Tests the TPM Key Service should get

From the failure cases above, for the provider when it signs passkeys:

- `an_assertion_never_holds_more_than_three_objects_loaded`: on swtpm, which has three slots, a sign-in succeeds with the primary loaded.
- `two_assertions_at_once_both_succeed`: two connections through a resource manager.
- `a_saved_context_that_no_longer_loads_falls_back_to_loading_the_key`: a saved context does not survive a TPM reset (a reboot), by the TPM specification; the provider must then load R and H from their blobs. Not tried here.

### Not covered

- **A discrete TPM** (a separate chip). Only one firmware TPM was measured; other firmware TPMs may differ.
- **The TPM without the resource manager** (`/dev/tpm0`). Not run: without a resource manager, nothing flushes what a failed run leaves loaded, which could fill a slot of the TPM until a reboot. The `GetRandom` measurement answers the same question without that risk.
- **Suspend and resume**, and whether saved contexts survive them (the specification says contexts survive a suspend that saves the TPM's state and not a reboot). Not tried.
- **The provider itself**: it does not sign passkeys yet. The tool follows the planned sequence with the provider's templates, not the provider's code.

### Reproduce

In the workstation repository (arrangement E and the `GetRandom` measurement come with [workstation#106](https://github.com/LinuxHello/linux-hello-workstation/pull/106)):

```sh
make tpm-cost                                         # a fresh software TPM, started and stopped by the script
make tpm-cost TCTI=device:/dev/tpmrm0 HARDWARE=yes    # this machine's TPM (needs the tss group, or sudo)
```

In one sentence: a passkey sign-in should load as few objects as possible, because through the kernel's resource manager every loaded object costs every command about 60 ms on the firmware TPM measured, and the best arrangement (E, 10 commands, the primary flushed) still takes 1091 ms against a 700 ms budget, so a discrete TPM should be measured before the budget or the design changes.
