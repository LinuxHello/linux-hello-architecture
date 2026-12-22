---
type: note
subject: What Linux Hello asks KeePassXC for, passkey requests that sign over a client-data hash the caller gives, and the text of that request
artifact: note
status: draft
owner: "@atterdag"
concepts: [keepassxc, keepassxc-provider, ctap2, client-data, upstream]
tags: [keepassxc, passkeys, upstream, proposal]
sources: ["../adr/0035-portable-passkeys-in-a-separate-database.md", "../spikes/0580-keepassxc-behind-the-virtual-key.md", "../adr/0005-provider-path.md", "../adr/0033-ctap2-requests-reach-the-agent.md", "https://github.com/LinuxHello/linux-hello/issues/580", "https://github.com/LinuxHello/linux-hello/issues/598", "https://github.com/keepassxreboot/keepassxc/tree/2.8.0/src/browser"]
date: 2026-12-11
issue: https://github.com/LinuxHello/linux-hello/issues/598
---

# Passkeys over a client-data hash: the request to KeePassXC

Linux Hello wants to offer passkeys kept in the password manager KeePassXC through its virtual security key, so that a person can choose, per website, whether a passkey lives in the computer's TPM chip or in their KeePassXC database. [Spike 0580](../spikes/0580-keepassxc-behind-the-virtual-key.md) found that KeePassXC's browser protocol cannot do this today: it signs client data that it writes itself, while a security key only ever receives the hash of the browser's client data. This note says what Linux Hello asked KeePassXC to add, gives the text of the request, and records the answer: KeePassXC turned it down as it was put. After reading it you know what was asked, what was not, and what Linux Hello does instead.

## Where this stands

- **Sent** on 2026-12-22 under the maintainer's name: [keepassxc#14318](https://github.com/keepassxreboot/keepassxc/issues/14318).
- **Answered and closed** the same day, as a duplicate of KeePassXC's work on desktop app integration. See [Outcome](#outcome).
- **Not waited for:** Linux Hello fills the gap itself with a separate KeePassXC database that holds only passkeys ([ADR-0035](../adr/0035-portable-passkeys-in-a-separate-database.md), accepted).
- **Built and tested:** the Agent refuses every website that the routing policy sends to KeePassXC, without a prompt (property P-63 in linux-hello's `docs/security/properties.md`).
- **Open,** and not part of this request: where the KeePassXC provider runs, since KeePassXC's socket is in the user's session and the Agent is a system service.

## What Linux Hello needs

A passkey signature covers two things: the *authenticator data* (the relying-party id's hash, flags and a counter) and the SHA-256 hash of the *client data*, a short JSON text the browser writes with the website's challenge and the page's origin. A USB security key, and Linux Hello's virtual one, receives the hash and the relying-party id, never the text ([CTAP2](../arc42/12-glossary.md#ctap-ctap2), parameter `clientDataHash`). The browser has already checked that the page's origin may use that relying-party id.

So Linux Hello needs two requests from KeePassXC that take what a security key receives:

- **Create:** relying-party id, user (id, name, display name), accepted algorithms, the client-data hash, and whether the person must be verified. KeePassXC makes the key pair, stores the entry as it does today, and returns the credential id, the public key and the authenticator data.
- **Sign:** relying-party id, the client-data hash, the allowed credential ids (may be empty), and whether the person must be verified. KeePassXC finds the entry, signs the authenticator data followed by the given hash, and returns the credential id, the authenticator data, the signature and the user handle.

KeePassXC keeps the private key, its own confirmation prompt, and its rules for which entries match a relying party. Linux Hello turns the answers into CTAP2 replies itself.

## What it is not

- Not a way to read a private key out of KeePassXC.
- Not a change to what KeePassXC-Browser does; the existing requests stay as they are.
- Not a request to trust any local program: the new requests could be limited to clients the user associated as authenticators, if KeePassXC prefers that.

## The request

> **Passkeys: requests that sign over a client-data hash, for authenticator front ends**
>
> KeePassXC's `passkeys-register` and `passkeys-get` take the WebAuthn `publicKey` options and the page's origin, check the origin, build the client data JSON (`PasskeyUtils::buildClientDataJson`) and sign over its hash. That fits KeePassXC-Browser, which replaces `navigator.credentials` in the page.
>
> It does not fit a program that sits behind the browser as a security key. A CTAP2 authenticator receives only `clientDataHash` and the relying-party id; the browser writes the client data itself and has already checked the origin against the relying-party id. A signature over KeePassXC's own client data does not verify at the website, because the browser sends the website its own text.
>
> Linux Hello (LGPL-3.0-or-later, https://github.com/LinuxHello) is a virtual CTAP authenticator for the Linux desktop. It would like to offer passkeys stored in KeePassXC through it, keeping the private keys in KeePassXC.
>
> Would you accept a pull request that adds a variant of the two requests taking `rpId` and `clientDataHash` (32 bytes, base64url) in place of `origin` and `challenge`? KeePassXC would skip the origin check and the client data, keep its confirmation dialog and entry storage unchanged, and sign the authenticator data followed by the given hash. The reply would carry the authenticator data, signature, credential id and user handle (and, for registration, the public key), and no `clientDataJSON`.
>
> Open points we would like your view on before writing it: whether the variant should be new actions or a field on the existing ones; whether it should be allowed only for clients that the user marked as an authenticator when associating; and how KeePassXC would want the user-verification flag set.

## Outcome

**Turned down as it was put, on 2026-12-22.** Two KeePassXC maintainers answered:

- The reply without `clientDataJSON` is not acceptable if it breaks compatibility with normal passkey use.
- KeePassXC would not integrate with one particular third-party program, but would with a protocol: if Linux desktops adopt a standard here, they are open to it. They also noted that Linux Hello is at an early stage (pre-alpha).

Linux Hello does not dispute the closure. Portable passkeys stay in the separate database of [ADR-0035](../adr/0035-portable-passkeys-in-a-separate-database.md). The way back to this request would be a standard shared by several desktops. Linux Hello knows of none today.

Related: in [keepassxc#12667](https://github.com/keepassxreboot/keepassxc/issues/12667) KeePassXC declined to emulate a security key itself. This request does not ask for that: Linux Hello is the security key, and KeePassXC would only sign.
