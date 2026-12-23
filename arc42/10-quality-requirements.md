---
type: architecture
subject: "Arc42 section 10: quality requirements of Linux Hello (how secure, available, fast and clear it must be, and how each is checked)"
artifact: arc42-10-quality-requirements
status: active
owner: "@atterdag"
concepts: [quality, security-properties, performance-budgets, arc42]
tags: [architecture, arc42]
sources: ["README.md", "12-glossary.md", "01-introduction-and-goals.md", "../adr/0020-presence-and-verification.md", "../adr/0023-pam-module-and-login-failure.md", "../spikes/0094-virtual-ctap-end-to-end.md", "https://github.com/LinuxHello/linux-hello/blob/main/docs/security/README.md", "https://docs.arc42.org/section-10/"]
date: 2026-12-23
---

# 10. Quality requirements

Part of the [Arc42 architecture documentation](README.md).

This section answers the question: how good must Linux Hello be, and how will anyone know? [Section 1.3](01-introduction-and-goals.md#13-quality-goals) names four quality goals in order of importance: security, availability at login, speed and usability. This section turns each goal into checks that can pass or fail: a statement with a test, a failure with its expected outcome, or a time with a limit. Terms that may be new to you are in the [glossary](12-glossary.md).

## 10.1 The four goals and how each is checked

When two goals conflict, the higher one wins. The table shows where the checks for each goal are.

| Rank | Goal | Checked by |
| :-- | :-- | :-- |
| 1 | **Security**: the PIN is the root of trust, nothing quietly weakens how the user is checked, and another program of the same user cannot fake the user's presence | The [security properties](12-glossary.md#property-security-property): plain statements, each with a test named after it ([10.2](#102-security-the-security-properties)) |
| 2 | **Availability at login**: a failure of Linux Hello never locks the user out of their own computer | Three failure scenarios, A1 to A3 ([10.3](#103-availability-what-happens-when-something-fails)) |
| 3 | **Speed**: signing in is quick enough that nobody turns Linux Hello off | Five time budgets, L1 to L5 ([10.4](#104-speed-time-budgets)) |
| 4 | **Usability**: the user always sees which method is running and what to do next | The requirements UX1 to UX8 in [section 8, User experience](08-crosscutting-concepts.md#user-experience) |

An example of the order at work: security ranks above availability, yet the account password still works when Linux Hello fails. The two fit because the password only logs the user in; it never unlocks the keys in the TPM, so a login by password leaves every passkey locked.

## 10.2 Security: the security properties

Security is checked through *security properties*. A property is one sentence a reader can understand without code, such as "a request for one website is never answered with another website's passkey", together with the name of the test that proves it. Writing the test's name first means a property cannot be claimed without a way to check it.

The properties live with the code, in [`docs/security/` of linux-hello](https://github.com/LinuxHello/linux-hello/blob/main/docs/security/README.md):

- **Numbered properties:** 85 statements, P-01 onwards, each with the name of its test and the part that owns it. The table says for each what is tested and what is still open. Since 2026-12-23 none has only a placeholder, that is, a test that is named but not written ([linux-hello#686](https://github.com/LinuxHello/linux-hello/issues/686)). The tests use a software TPM, not a hardware one.
- **Further properties:** the index lists more that have a passing test or a CI job, for example that `unsafe` Rust code exists only in the allowed modules of the TPM provider and the PAM module.

The threat model in the same folder says which attacks the properties answer. [Section 8](08-crosscutting-concepts.md#security-hardening) summarises it.

## 10.3 Availability: what happens when something fails

These three scenarios describe a failure and what the user must see. They follow from the rule that a broken Linux Hello must never lock anyone out ([ADR-0023](../adr/0023-pam-module-and-login-failure.md)).

| Id | When this happens | The user sees | Checked by | State |
| :-- | :-- | :-- | :-- | :-- |
| A1 | The PAM module cannot reach the Agent | Within 250 milliseconds the PAM module gives up and the password prompt appears. An Agent that takes the connection and then says nothing is given up after the longer limits of [ADR-0023](../adr/0023-pam-module-and-login-failure.md) | The tests of the PAM module's bus connection, and `pam_returns_within_its_deadline_when_the_agent_hangs` ([linux-hello#196](https://github.com/LinuxHello/linux-hello/issues/196)) | Built and tested with a stand-in for the Agent. The second test uses shorter limits than the real ones, to be quick |
| A2 | fprintd or Howdy is missing | That method is not offered, and the PIN prompt appears with no delay | The check `without_fprintd_and_the_face_helper_neither_is_offered_and_nothing_waits` in `scripts/ci/fingerprint-real.sh` ([linux-hello#211](https://github.com/LinuxHello/linux-hello/issues/211)) | Built and tested in the test virtual machine: with both missing neither method is offered, and the check fails if the Agent's answer takes longer than 0.2 s. It runs only with `make vm-test-fingerprint` in the workstation repository, not on every pull request |
| A3 | Linux Hello is unavailable at login, at the lock screen or for `sudo` | The PAM module answers "cannot decide" (`PAM_AUTHINFO_UNAVAIL`), and the account password still works | The test `login_falls_through_to_the_account_password_when_linux_hello_is_unavailable` and runs in a virtual machine ([linux-hello#198](https://github.com/LinuxHello/linux-hello/issues/198)) | Built and tested: the test checks the order and the control words of the PAM configuration on every pull request, and the virtual machine runs the console login, the lock screen's service and `sudo` with `make vm-test-pam-contexts` in the workstation repository |

## 10.4 Speed: time budgets

A time budget is the longest a step may take. The budgets below are **targets**: all five are measured at least in part, and none is yet checked on every change. A budget becomes a requirement once a check measures it and passes; from then on the check fails whenever a change makes the step slower than its budget.

A passkey sign-in (L5) is the one budget that is missed. Most of its time goes into talking to the TPM, the chip that holds the keys: each command takes a while, and a sign-in with the PIN needs thirteen of them. On 2026-12-23 [linux-hello#688](https://github.com/LinuxHello/linux-hello/issues/688) and [linux-hello#690](https://github.com/LinuxHello/linux-hello/issues/690) brought that part down from 1.6 s to 0.6 s in the test virtual machines. The rest passes before the window that asks for the PIN shows. [linux-hello#693](https://github.com/LinuxHello/linux-hello/issues/693) about halved it, to between 0.2 and 0.3 s: the window no longer loads OpenGL, a drawing library for graphics cards, which this window has no access to.

| Id | Step | Budget | Checked by | State |
| :-- | :-- | :-- | :-- | :-- |
| L1 | A call to the Agent, such as asking for the state of a sign-in attempt (`GetState`, `ReportState`); 99 of 100 calls must finish within the budget | 5 ms | The benchmark `make bench` ([benches/latency](https://github.com/LinuxHello/linux-hello/tree/main/crates/linuxhello-agent/benches/latency)) | Measured, not yet enforced. The benchmark times both calls with 1 and with 50 callers at once, with and without the user's policy being changed on disk meanwhile. On a developer computer (2026-12-06) 99 of 100 calls finished within 1.5 ms in every case. The Agent runs there on a private test copy of D-Bus, the message bus that Linux programs use to call each other, without the access rules and AppArmor profile it has when installed, so real times are somewhat longer. The benchmark does not yet run on every pull request; `LH_ENFORCE_BUDGET=1 make bench` makes it fail above 5 ms |
| L2 | From the moment PAM starts to the moment the prompt shows which method is running | 200 ms | The test `<service>_a_screen_can_show_the_prompt_within_200_ms_of_pam_starting` in `scripts/ci/pam-contexts.sh` ([linux-hello#207](https://github.com/LinuxHello/linux-hello/issues/207)) | Measured in the test virtual machine (VM), Ubuntu 26.04: 12 to 14 ms from PAM's start until a program watching the attempt knows which methods run, for the text console's login, the Plasma lock screen and `sudo`. PAM is the part of Linux that asks how a user signs in. The test fails above 200 ms, but it runs only when someone starts it with `make vm-test-pam-contexts` in the workstation repository, not on every pull request |
| L3 | Fingerprint unlock, from the touch to the open session | 1 s | The test `a_matching_finger_is_answered_within_one_second_of_the_touch` in `scripts/ci/fingerprint-real.sh` ([linux-hello#208](https://github.com/LinuxHello/linux-hello/issues/208)) | Partly measured. In the test VM, with fprintd (the Linux service that reads fingerprint sensors) and its simulated sensor, 0.02 s passed from the simulated touch until the Agent answered success. That ends at the Agent's answer, not at the open session, and no real sensor has been timed yet. The test fails above 1 s and runs only with `make vm-test-fingerprint` in the workstation repository |
| L4 | Face unlock, from opening the laptop lid to the open session | 2 s | The test `a_matching_face_is_answered_within_two_seconds_of_the_request` in `scripts/ci/face-real.sh` ([linux-hello#209](https://github.com/LinuxHello/linux-hello/issues/209)) | Partly measured. In the test VM (Ubuntu 26.04, 4 processors), with the real Howdy 3.0.2, the face-recognition program Linux Hello runs, and a simulated camera that already shows a face, 1.11 s passed from the moment a screen asked the Agent to authenticate until it saw the Agent's success, then 0.81 and 0.86 s for the next two attempts. The first attempt starts with nothing in memory, as after a boot; every attempt starts a new face service, Python and Howdy's face model, and that start is most of the time. The figure leaves out opening the lid, waking the computer and the camera, and what happens after the Agent's answer, and no real camera has been timed yet. Where the time goes is in [spike 0153](../spikes/0153-face-match-latency-and-cancel.md): about two thirds of a check, 0.5 s with the files already in memory and 0.8 s without, passes before the camera's first frame, starting Python, its libraries and Howdy's model files. The test fails above 2 s and runs only with `make vm-test-face` in the workstation repository |
| L5 | A passkey sign-in on a hardware TPM, from the browser's request to the signature, not counting the time the user takes to touch the sensor | 700 ms | The check `ten_sign_ins_are_signed_and_stay_within_the_software_tpm_limit` in `scripts/vm-test-passkey-window.sh` of the workstation repository, for a software TPM; on a hardware TPM a run by hand ([linux-hello#210](https://github.com/LinuxHello/linux-hello/issues/210)) | **Not met.** *The real path, on a software TPM* (test virtual machines, 2026-12-23): 0.75 s on Ubuntu 26.04 and 0.90 s on 24.04, median of ten sign-ins, without the person's time. Of that, 0.2 to 0.3 s pass until the prompt window shows, and 0.6 s from the Enter key to the signature, most of it in 13 TPM commands. The check fails above 1.9 s. *The TPM commands alone, on the one firmware TPM measured*: 1091 ms at best, in 10 commands ([spike 0154](../spikes/0154-tpm-cost-per-passkey-assertion.md), 2026-12-08). Most of it is the kernel's resource manager, about 60 ms per loaded object per command. A discrete TPM is not measured; whether L5 or the design should change is open. |

## 10.5 Not covered yet

Two qualities have no scenario: **maintainability**, how easy the code is to change, and **resource use**, how much memory and processor time the Agent takes while it waits. Both are gaps; nothing is invented to fill them.
