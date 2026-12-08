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

This note is about how much TPM work one passkey sign-in takes, and how to arrange that work so it fits its time budget. After reading it you know which TPM commands a sign-in needs, what each cost on a software TPM, which arrangement uses the fewest, two limits of the TPM that rule one arrangement out, and what still has to be measured on a real TPM. It does not yet answer how long a sign-in takes on real hardware: that run is the maintainer's, and the tool for it is ready.

## Question

Linux Hello keeps each device-bound passkey as a key in the [TPM](../arc42/12-glossary.md#tpm-tpm-20), the security chip of the computer. The [TPM provider](../arc42/12-glossary.md#tpm-provider) signs with it when a website asks the browser to sign someone in (a `getAssertion` request). [Spike 0119](0119-rp-bound-credential-keys.md) settled the keys involved:

- the user's [root key](../arc42/12-glossary.md#root-key) **R**, an RSA 2048 key whose password is the PIN, under the TPM's storage primary key;
- the user's HMAC key **H** under R, which turns a website's name into the password of that website's key: `HMAC(H, SHA-256(rpId))`;
- the credential key **C** of that website, an elliptic-curve key (ECC P-256) under R, which signs.

The TPM cannot keep many keys at once. A key is stored outside it, as two encrypted blobs, and has to be *loaded* before use and *flushed* after. Each load, and each command, takes time. On a real TPM a command can take tens of milliseconds or more; the software TPM of earlier spikes is much faster. The budget is L5 in [Arc42 section 10.4](../arc42/10-quality-requirements.md): 700 ms from the browser's request to the signature, on a hardware TPM.

The question: **how long does each TPM command of a sign-in take, and which way of loading R, H and C meets the budget?** The issue also asks about two requests at once, about running out of room for keys, and about recovering after suspend.

## Time box

The issue asked for runs on a firmware TPM and a discrete TPM. The lead never runs anything on a hardware TPM, so this pass built the measuring tool, checked it on two software TPMs, and leaves the hardware run to the maintainer. It took half a working day.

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

## Evidence

**Once, not per sign-in** (median ms):

| Command | swtpm, socket | VM, `/dev/tpmrm0` |
| :-- | --: | --: |
| CreatePrimary, the RSA 2048 storage primary (at each provider start) | 39 | 87 |
| Create R, RSA 2048 (enrolment) | 19 | 117 |
| Create H (enrolment) | 3 | 58 |
| Create C, ECC P-256 (registering a passkey) | 4 | 60 |

**Per sign-in** (median of ten; "calls" counts the timed TPM commands, including closing each used session):

| Arrangement | Calls | swtpm, socket | VM, `/dev/tpmrm0` |
| :-- | --: | --: | --: |
| A, load everything, one session per command | 16 | 26.5 ms | 1030 ms |
| B, R and H kept loaded | refused | refused | refused |
| C, ContextLoad R and H | 14 | 17.1 ms | 810 ms |
| D, as C with one session | 10 | 11.7 ms | 580 ms |

Per command in the VM, from the run of arrangement A: Load R 134 ms, Load H 68, HMAC 69, Load C 68, Sign 69, StartAuthSession 64, FlushContext 35 to 61 (closing a used session also 61). On the socket swtpm every command took 0.1 to 4 ms.

**Most of the VM's time is the emulated TPM device, not the TPM's work** (an inference, not measured apart): `FlushContext`, which does no cryptography, took 35 to 61 ms in the VM and 0.1 ms over the socket. The VM's absolute figures therefore say nothing about a real TPM. What carries over is the *number* of commands: wherever each command costs the same overhead, D costs about 10/16 of A.

**Closing a session is a command of its own.** The provider ends every session after the one command it was made for. With the TSS library's defaults the TPM keeps the session open until then, so each such session costs two extra round trips: open it, close it. Over the socket that is invisible (0.1 ms); through the resource manager in the VM it was 61 ms each, four times per sign-in in arrangement A.

**Arrangement B does not fit, even through the resource manager.** With the primary, R and H loaded, loading C was refused with `TPM_RC_OBJECT_MEMORY` ("out of memory for object contexts"), on both TPMs. The software TPM has three slots for loaded objects, and the primary, R and H fill them. Through `/dev/tpmrm0` it was refused the same way: the resource manager restores every key a connection has loaded before each command, so one connection still has only the TPM's own slots. That reading of the kernel's resource manager is from its behaviour here; its source was not read. The same limit showed in the slot count: with the primary and R loaded, one credential key fitted and the second was refused. The TPM specification requires at least three such slots; how many a given hardware TPM has is what the maintainer's run will show.

**Two sign-ins at once** (VM, two connections through `/dev/tpmrm0`, ten of arrangement A each): all twenty succeeded, none refused. Each took about 2000 ms instead of 1030: the resource manager ran their commands one after the other.

## Answer

**Open on hardware; on a software TPM the answer is arrangement D, and B is ruled out.**

- **Use D**: after the PIN unlocks the session, save R's and H's contexts once; for each sign-in, bring them back with `ContextLoad`, compute the HMAC, flush H **before** loading C, sign, and flush C and R, all in one salted session kept open for the sign-in. That is 10 TPM commands instead of A's 16, and it never needs more than three loaded objects, the primary included.
- **Do not keep R and H loaded (B).** It needs four object slots, and a TPM may have only three. The resource manager does not lift that limit for one connection.
- **Flush H before loading C, in every arrangement.** With the primary, R and H loaded, a TPM with three slots cannot load or even create C. Enrolment must do the same.
- **Two requests at once are safe** through `/dev/tpmrm0`: both succeed, at about twice the time each.
- **Whether D meets 700 ms on a real TPM is not known.** In the VM, where each command carries 35 to 65 ms of emulated-device overhead, D took 580 ms. A hardware TPM may be faster or slower per command; the maintainer's run decides.

### Tests the TPM Key Service should get

From the failure cases above, for the provider when it signs passkeys:

- `an_assertion_never_holds_more_than_three_objects_loaded`: on swtpm, which has three slots, a sign-in succeeds with the primary loaded.
- `two_assertions_at_once_both_succeed`: two connections through a resource manager.
- `a_saved_context_that_no_longer_loads_falls_back_to_loading_the_key`: a saved context does not survive a TPM reset (a reboot), by the TPM specification; the provider must then load R and H from their blobs. Not tried here.

### Not covered

- **A hardware TPM**, firmware or discrete: the per-command times, CreatePrimary and Create R with a real RSA key search (which can take seconds), the number of object slots, and two sign-ins at once. The maintainer runs `make tpm-cost TCTI=device:/dev/tpmrm0 HARDWARE=yes` on a machine with each kind.
- **Suspend and resume**, and whether saved contexts survive them (the specification says contexts survive a suspend that saves the TPM's state and not a reboot). Not tried.
- **The provider itself**: it does not sign passkeys yet. The tool follows the planned sequence with the provider's templates, not the provider's code.

### Reproduce

In the workstation repository:

```sh
make tpm-cost                                         # a fresh software TPM, started and stopped by the script
make tpm-cost TCTI=device:/dev/tpmrm0 HARDWARE=yes    # this machine's TPM (needs the tss group, or sudo)
```

In one sentence: a passkey sign-in can be done in 10 TPM commands with no more than three keys loaded at a time, which a software TPM showed is the arrangement to use, while whether it fits 700 ms on a real TPM waits for the maintainer's run.
