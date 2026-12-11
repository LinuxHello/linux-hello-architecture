---
type: spike
subject: Can the KeePassXC provider answer a passkey request that reaches Linux Hello through the virtual security key, using KeePassXC's browser protocol as it is?
artifact: spike
status: answered
owner: "@atterdag"
concepts: [keepassxc, keepassxc-provider, ctap2, webauthn, client-data, upstream]
tags: [spike, keepassxc, passkeys, upstream]
sources: ["../adr/0005-provider-path.md", "../adr/0033-ctap2-requests-reach-the-agent.md", "../arc42/05-building-block-view.md", "0094-virtual-ctap-end-to-end.md", "https://github.com/LinuxHello/linux-hello/issues/580", "https://github.com/keepassxreboot/keepassxc/tree/2.8.0/src/browser", "https://fidoalliance.org/specs/fido-v2.1-ps-20210615/fido-client-to-authenticator-protocol-v2.1-ps-20210615.html", "https://www.w3.org/TR/webauthn-3/"]
date: 2026-12-11
issue: https://github.com/LinuxHello/linux-hello/issues/580
---

# Spike 0580: KeePassXC behind the virtual security key

This note is about portable passkeys: passkeys kept in the password manager KeePassXC, which a person can copy to another computer. Linux Hello plans to offer them through its [KeePassXC provider](../arc42/12-glossary.md#keepassxc-provider), behind the same virtual security key that serves passkeys from the TPM. The note checks whether KeePassXC, as released today, can do that job. After reading it you know why it cannot, what would have to change, and which choices that leaves.

## Question

A browser talks to Linux Hello's [Virtual CTAP Authenticator](../arc42/12-glossary.md#virtual-ctap-authenticator) as it would to a USB security key, in the [CTAP2](../arc42/12-glossary.md#ctap-ctap2) protocol. The Agent receives each request and, for a website that the routing policy sends to KeePassXC, must ask KeePassXC to create a passkey or to sign with one ([ADR-0033](../adr/0033-ctap2-requests-reach-the-agent.md), decision 5). Today the Agent refuses those websites (property P-63 in linux-hello's `docs/security/properties.md`), because the KeePassXC provider is not built.

The building-block view says the provider talks to KeePassXC "over KeePassXC's own browser protocol", the protocol the KeePassXC-Browser extension uses ([section 5](../arc42/05-building-block-view.md#keepassxc-provider-bridge)). The question: **can the provider turn a CTAP2 request into a request of that protocol, and KeePassXC's answer back into a CTAP2 answer, so that the website accepts the result?**

## Time box

Half a day, reading only. No KeePassXC was installed or run.

## Method

Read the passkey code of KeePassXC 2.8.0, the latest release on 2026-12-11, in `src/browser/`: `BrowserAction.cpp` (the protocol's requests), `BrowserService.cpp` (the prompts and where passkeys are stored), `BrowserPasskeysClient.cpp`, `BrowserPasskeys.cpp` and `PasskeyUtils.cpp` (how a passkey is made and how a signature is built). Compared that with what a CTAP2 request carries (CTAP 2.1, `authenticatorMakeCredential` and `authenticatorGetAssertion`) and with what a website checks (WebAuthn level 3, "Verifying an Authentication Assertion").

## Evidence

**What a website checks.** When a person signs in with a passkey, the browser writes a short JSON text, the *client data*: the website's one-time challenge, the page's origin (such as `https://example.com`) and the kind of request. The authenticator signs the authenticator data followed by the SHA-256 hash of that text. The browser sends the website the text, the authenticator data and the signature. The website hashes the text it received and checks the signature against it. A signature over any other client data fails.

**What CTAP2 gives the authenticator.** A CTAP2 request carries the *hash* of the browser's client data (`clientDataHash`, parameter 1 of both requests) and the relying-party id. It does not carry the challenge or the origin. The browser keeps the text itself; a USB key never sees it.

**What KeePassXC's browser protocol asks for.** The two passkey requests, `passkeys-register` and `passkeys-get` (`BrowserAction.cpp`), take the website's `publicKey` options, which include the challenge, and the page's `origin`. KeePassXC refuses an origin that is not a valid web address (`isOriginAllowedWithLocalhost`, `getEffectiveDomain`). It then builds the client data itself:

- `PasskeyUtils::buildClientDataJson` writes `{"type":…,"challenge":…,"origin":…,"crossOrigin":false}` from those two inputs;
- `BrowserPasskeys::buildGetPublicKeyCredential` signs the authenticator data followed by the SHA-256 of *that* text, and returns the text with the signature.

No request of the protocol takes a client-data hash, and none takes raw authenticator data to sign.

**Why the two do not meet.** Behind the virtual key, the provider has the browser's hash but not the challenge or the origin, so it cannot fill in `passkeys-get` at all. Even with them, KeePassXC would sign its own client data, not the browser's. Browsers write more fields than KeePassXC does (Chromium, for example, adds a note about extra keys, and both browsers may add `topOrigin`), so the two texts and their hashes differ, and the website rejects the signature. *Assumption, not checked:* the exact client data each browser writes; the argument holds as long as the browser's text is not byte for byte KeePassXC's.

**Where the private key is.** KeePassXC keeps each passkey in a database entry, its private key as a protected attribute holding a PEM text (`KPEX_PASSKEY_PRIVATE_KEY_PEM`, set in `BrowserService.cpp`). KeePassXC signs inside its own process. The browser protocol never returns the key. *Not checked:* whether any other KeePassXC interface, such as its Secret Service, hands out protected attributes.

## Answer

**No.** KeePassXC 2.8.0's browser protocol cannot back the virtual security key. It needs the challenge and origin that a CTAP2 request does not carry, and it signs client data of its own making, which the website does not accept. This holds for creating a passkey as well as signing in.

What would make it work, in order of preference:

1. **A change in KeePassXC** (upstream first, [section 2](../arc42/02-constraints.md#c4-changes-to-upstream-go-upstream)): a variant of `passkeys-register` and `passkeys-get` that takes the relying-party id and a client-data hash instead of the challenge and origin, and signs over the hash it was given. KeePassXC would keep the private key and its own confirmation prompt. The trust it gives up, checking the origin itself, is the trust every USB security key gives up: the browser checks that the origin belongs to the relying party before it asks the key.
2. **The provider signs itself**, after reading the private key out of the KeePassXC entry. This moves the key out of KeePassXC into Linux Hello's memory, and no checked interface hands it out.
3. **No KeePassXC route behind the virtual key.** Portable passkeys stay with the KeePassXC-Browser extension, and the routing policy's `keepassxc` value keeps meaning "refuse here".

Which one to take is a decision for the maintainer, put as one slide on linux-hello's issue tracker; issue #580 links it.

## What this changes

- The KeePassXC part of [#580](https://github.com/LinuxHello/linux-hello/issues/580) cannot be briefed until that decision is made. P-63 stays as it is: the Agent refuses a website routed to KeePassXC, without a prompt.
- Section 5's sentence that the provider talks to KeePassXC over its browser protocol is true only with option 1. It is left unchanged until the decision.
- Nothing about the TPM provider changes.
