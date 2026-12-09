---
type: adr
subject: How a browser's request to the virtual security key reaches the Agent - the helper reads the CTAP2 message and calls one typed Agent1 method per command; the Agent decides, asks the user and calls the providers
artifact: adr
status: accepted
owner: "@atterdag"
concepts: [virtual-ctap, uhid-helper, ctap2, ctaphid, cbor, d-bus, bus-policy, keep-alive, presence, user-verification]
tags: [adr, security, d-bus, virtual-ctap]
sources: ["0005-provider-path.md", "0014-agent-bus.md", "0020-presence-and-verification.md", "0025-virtual-key-per-user-session.md", "0029-biometric-unlock-tpm-policy.md", "0030-uhid-helper-names-and-agent-link.md", "../spikes/0094-virtual-ctap-end-to-end.md", "../spikes/0121-uhid-helper-privilege.md", "../spikes/0177-prompt-identity-in-the-users-session.md", "../workspace.dsl", "https://fidoalliance.org/specs/fido-v2.2-ps-20250714/fido-client-to-authenticator-protocol-v2.2-ps-20250714.html", "https://github.com/LinuxHello/linux-hello/issues/553", "https://github.com/LinuxHello/linux-hello/issues/544"]
date: 2026-12-09
---

# ADR-0033: The uhid helper turns each CTAP2 request into one typed call on the Agent, and the Agent answers it

## Status

Accepted, 2026-12-09: option A, decided by the maintainer on [linux-hello#554](https://github.com/LinuxHello/linux-hello/issues/554). Proposed the same day for [linux-hello#553](https://github.com/LinuxHello/linux-hello/issues/553). It fills the gap that [ADR-0030](0030-uhid-helper-names-and-agent-link.md) left under "Not decided here", and it adds members to the Agent's interface of [ADR-0014](0014-agent-bus.md). The members of a D-Bus interface and a new security property are hard to change once clients ship, so accepting this is the maintainer's decision.

## Context

**What the parts are.** A browser signs a person in to a website with a *passkey*, a key pair whose private half never leaves the device that keeps it. Browsers already know how to use a USB *security key* for that, so Linux Hello pretends to be one ([ADR-0005](0005-provider-path.md)). A small program, the [uhid helper](../arc42/12-glossary.md#uhid-helper) (`linuxhello-ctap`, [ADR-0030](0030-uhid-helper-names-and-agent-link.md)), creates the security key in software through `/dev/uhid`, the Linux interface for making such devices. The browser then talks to it in two layers:

- [CTAPHID](../arc42/12-glossary.md#ctaphid), the USB framing: a message is cut into 64-byte pieces called reports, and while the key is busy it sends a *keep-alive* report at least every 100 milliseconds so the browser does not give up.
- [CTAP2](../arc42/12-glossary.md#ctap-ctap2), the requests inside those messages, written in [CBOR](../arc42/12-glossary.md#cbor), a compact binary format like JSON. The three that matter are `authenticatorGetInfo` (what can you do?), `authenticatorMakeCredential` (create a passkey) and `authenticatorGetAssertion` (sign in with one).

The [Agent](../arc42/12-glossary.md#agent) is the Linux Hello background service that makes every decision: it knows whether the user's session is unlocked, which provider holds the passkeys of each website (a key in the computer's security chip, the TPM, or a passkey kept in KeePassXC), and it runs the fingerprint, face and PIN checks.

**What is decided already.** The helper runs as its own account with its own AppArmor profile, may open `/dev/uhid` and has no access to the TPM or to the user's files ([spike 0121](../spikes/0121-uhid-helper-privilege.md)). The Agent decides when a user's virtual key exists, and tells the helper with `CreateKey(uid)` and `RemoveKey(uid)` ([ADR-0025](0025-virtual-key-per-user-session.md), ADR-0030). A website is told that the person was present or verified only after a gesture that no program of the same user can fake, such as a fingerprint match delivered to the Agent ([ADR-0020](0020-presence-and-verification.md)). The helper reaches the Agent as a client of `io.github.LinuxHello.Agent1` on the system bus (ADR-0014).

**What is open, and why now.** Nobody has said which calls on `Agent1` carry a browser's request, who may make them, which process reads the CBOR the browser sent, how the Agent learns which user the request is for, and how a request that waits for the user fits CTAPHID's keep-alive and cancel. The helper's request path ([linux-hello#544](https://github.com/LinuxHello/linux-hello/issues/544)) cannot be briefed until this is decided. The C4 model (`workspace.dsl`) still draws the older idea from spike 0094: the helper routes each request itself, opens the prompt and calls the providers. That idea predates ADR-0020, ADR-0025 and ADR-0029, which all put those decisions in the Agent.

**The question that decides the rest: which process reads the browser's bytes.** CBOR sent by a browser is input from outside, and a parser is where a crafted message most often breaks a program. The Agent is the most trusted process of Linux Hello: it holds the TPM, every user's unlock state and the PIN socket. The helper holds only `/dev/uhid`, inside a profile that spike 0121 tested.

## Decision

**The helper reads CTAPHID and CBOR, and turns each CTAP2 request into one typed call on `Agent1`; the Agent never sees the browser's bytes, decides everything, asks the user, calls the provider, and returns typed values that the helper writes back as CBOR (option A).**

1. **New members of `io.github.LinuxHello.Agent1`**, added under the additive rule of ADR-0014 (amendment of 2026-11-17, point 6) and named in `GetCapabilities`:

   | Member | What it does |
   | :-- | :-- |
   | `CtapGetInfo(u uid) -> (a{sv} info)` | The options the key offers this user now, for `authenticatorGetInfo`: `uv` only when the user has a verification method (ADR-0020, point 2), `rk` when the Credential Index can keep a passkey |
   | `CtapMakeCredential(u uid, u request, a{sv} params) -> (y status, a{sv} result)` | Create a passkey |
   | `CtapGetAssertion(u uid, u request, a{sv} params) -> (y status, a{sv} result)` | Sign in with a passkey |
   | `CtapCancel(u uid, u request)` | The browser cancelled: end the prompt and answer the pending call |
   | `CtapStatus(u request, y status)`, unicast signal to the caller | The request now waits for the user, so the helper's keep-alive should say so |

   `uid` is the owner of the key the request arrived on; `request` is a number the helper chooses so that `CtapCancel` and `CtapStatus` can name the call. `params` and `result` are dictionaries with the fields of the CTAP2 command, already decoded (for example `rp_id` as a string, `client_data_hash` as 32 bytes, `allow_list` as a list of credential ids), so that a field added later is an additive change. `status` is the CTAP2 status byte the browser receives (`0x00` for success, `0x2D` for a cancelled request, `0x2F` for a timeout, and so on): a refusal the browser should see travels there. A D-Bus error (`Denied`, `InvalidArgument`, `Unavailable`) means the call itself was refused, and the helper answers the browser `0x7F` (other error). The exact keys of `params` and `result` are fixed in the brief of linux-hello#544 and may change until a release ships.

2. **Who may call them: only the helper's account, checked twice.** The bus policy file allows these members only to the account `linuxhello-ctap`, and the Agent also refuses any caller whose uid is not that account's, with `Denied`. The bus policy keeps everyone else from reaching the code; the Agent's own check still holds if a policy file is missing or wrong, and it is the check the tests on a private bus can exercise.

3. **Which user: the key's owner, confirmed by the Agent.** The helper passes the uid of the key the request arrived on, which it knows from `CreateKey`. The Agent serves the request only if it asked for a key for that uid and has not removed it since, that is, only while that user's session is in front and unlocked (ADR-0025). Otherwise it answers `Denied`. It shows any prompt in that user's session (ADR-0025, point 6).

4. **Where the bytes are read: in the helper.** The helper reassembles CTAPHID messages (at most 7609 bytes, the largest a 64-byte report can carry), decodes the CBOR of the three commands above, and encodes the answer. It makes no decision: a command it does not translate, among them `authenticatorClientPIN`, `authenticatorReset` and credential management, gets `0x01` (invalid command) without a call, and adding one later is an additive change. The decoder is fuzzed like every parser of Linux Hello. The Agent checks every field it receives again (lengths, sizes, the closed sets) and answers `InvalidArgument` on a wrong one, so a compromised helper gets no further than a well-formed request.

5. **The Agent does all the rest.** It applies the routing policy, runs the presence and verification of ADR-0020 (one prompt and one signature per request, Firefox's silent probe answered without the key, the browsers' selection probes refused without a prompt), calls the TPM provider or the KeePassXC provider, and writes the audit log. The helper never calls a provider or the Prompt UI.

6. **Waiting, keep-alive and cancel.** While a call is pending, the helper sends a CTAPHID keep-alive every 100 milliseconds with the status "processing", and "user presence needed" after the Agent's `CtapStatus` says the request waits for the user. A browser's `CTAPHID_CANCEL` becomes `CtapCancel`; the Agent closes the prompt and the pending call returns `0x2D`. The Agent ends every request within 120 seconds with `0x2F`, and the helper waits for the call a little longer than that. When the Agent removes a key, for example because the session locked, it ends that key's pending requests with `0x2D` first. Each key has at most one request in flight; CTAPHID tells a browser that asks for a second one that the channel is busy, as a real key does.

7. **A new security property**, with the test names the code will use: "the Agent serves a CTAP2 request only from the helper's account, and only for a uid whose virtual key it asked for and has not removed." Tests: `ctap_calls_are_refused_from_any_account_but_the_helpers`, `a_ctap_request_for_a_uid_without_a_key_is_refused`, `a_cancelled_ctap_request_ends_its_prompt`, `a_malformed_ctap_field_is_refused`.

8. **The model changes when this is accepted.** In `workspace.dsl` the arrows from the helper to the providers and to the Prompt UI move to the Agent, the helper's description loses "routes each request to a provider by policy", and the helper gets a component for the CTAPHID and CBOR translation that calls `Agent1`.

*Example.* Alice is signed in and unlocked, so her virtual key exists. She clicks "Sign in with a passkey" on github.com in Firefox. Firefox sends `authenticatorGetAssertion` for `github.com` through `/dev/hidraw` in three CTAPHID reports. The helper joins them, decodes the CBOR, and calls `CtapGetAssertion(1000, 7, {rp_id: "github.com", client_data_hash: …, allow_list: […]})`. The Agent checks that the caller is `linuxhello-ctap` and that it asked for a key for uid 1000, finds the passkey with the TPM provider, emits `CtapStatus(7, 2)` and shows the prompt in Alice's session. Meanwhile the helper sends keep-alives saying "user presence needed". Alice touches the fingerprint reader; the Agent has the TPM provider sign and returns `(0x00, {credential, auth_data, signature, user})`. The helper encodes that as CBOR and sends it back to Firefox. If Bob's program on the same computer calls `CtapGetAssertion`, the bus refuses it; if the helper itself asks for uid 1001 while Bob's session is not in front, the Agent refuses it.

### Options

| Option | Pros | Cons |
| :-- | :-- | :-- |
| **A. The helper decodes CBOR and makes one typed call per command; the Agent decides and calls the providers** (chosen) | The browser's bytes are parsed only in the least trusted, most confined process; the Agent's interface is typed and checked by D-Bus; every decision stays in the Agent, where ADR-0020, ADR-0025 and ADR-0029 already put it | The helper carries a CBOR decoder and encoder and grows beyond framing; a new CTAP2 command needs a new member (additive) |
| B. One generic call, `CtapRequest(uid, ay cbor) -> ay cbor`; the Agent decodes | The helper stays smallest; a new command needs no new member | The Agent, which holds the TPM and every user's state, parses input crafted by any website; the interface says nothing about what it carries, so the bus cannot check it |
| C. The helper is the whole authenticator, as the model draws today: it decodes, asks the Agent for unlock and routing, opens the prompt and calls the providers | Matches the current model; the Agent learns nothing of CTAP2 | The helper holds policy and talks to the providers and the prompt, against spike 0121's "small helper"; the providers must trust the helper's requests; the prompt and the gesture would pass through the helper, which ADR-0020 rules out |

### Options for who may call

| Option | Pros | Cons |
| :-- | :-- | :-- |
| **Bus policy and the Agent's uid check** (chosen) | Two independent checks; the Agent's check is tested on a private bus | One more rule to keep in step with the account name |
| Bus policy only | One place | A missing or edited policy file opens signing to any local user |
| The Agent's uid check only | Tested in the code | Every local user can reach the code that runs the check |

## Consequences

**Easier:**

- linux-hello#544 can be briefed: the helper's request path has calls to make, a cancel and a keep-alive rule.
- The Agent never parses a browser's bytes; its fuzz surface stays the D-Bus types it already checks.
- Presence, verification, routing and the audit log stay in one process, so ADR-0020's "one prompt, one gesture, one signature" is enforced in one place.
- The providers have one caller, the Agent, which fits ADR-0029's signature by the Agent for each use of the root key.

**Harder:**

- The helper needs a CBOR decoder and encoder, with fuzzing, in the program that is meant to be smallest.
- Five more members on `Agent1` to confine, document and test, and a bus policy rule for the helper's account.
- Each new CTAP2 command Linux Hello supports later needs a new member.
- The C4 model, the Arc42 runtime view and the provider descriptions change when this is accepted (point 8).
- A compromised helper can still send well-formed requests for a user whose session is in front and unlocked. It cannot get a signature without that user's gesture (ADR-0020), which is the same limit a compromised helper has under every option.

**Not decided here:** the exact keys of `params` and `result` (the brief of linux-hello#544), discoverable-credential search across providers (the Credential Index issues), and `authenticatorClientPIN`, which Linux Hello does not offer because the PIN is typed into its own prompt.

## What exists today

Built and tested: the helper's `CreateKey` and `RemoveKey` and its confinement are in review ([linux-hello#551](https://github.com/LinuxHello/linux-hello/pull/551)). Decided in this ADR once accepted, not built: every member above, the helper's CTAPHID and CBOR translation, and the Agent's CTAP2 handling. Tested only as a prototype: the CTAPHID framing and the three commands, in spike 0094, with a Python program that did everything in one process.
