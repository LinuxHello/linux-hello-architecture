---
type: spike
subject: Does the virtual CTAP authenticator register and use a passkey on real websites, in the browsers people install?
artifact: spike
status: answered
owner: "@atterdag"
concepts: [virtual-ctap-authenticator, browsers, relying-party, platform-authenticator, snap, flatpak]
tags: [spike, passkeys, browsers]
sources: ["../adr/0005-provider-path.md", "0094-virtual-ctap-end-to-end.md", "0120-resident-keys-presence-and-uv.md", "https://github.com/LinuxHello/linux-hello/issues/118", "https://webauthn.io/", "https://www.webauthn.me/", "https://demo.yubico.com/webauthn-technical/registration", "https://www.w3.org/TR/webauthn-3/"]
date: 2026-12-08
issue: https://github.com/LinuxHello/linux-hello/issues/118
---

# Spike 0118: the virtual authenticator on real websites, in installed browsers

This note is about whether Linux Hello's passkeys work on real websites, in the web browsers people install on Ubuntu. Earlier tests used a page of the project's own and special test builds of the browsers. After reading it you know which browser and website pairs worked in a test machine, which did not and why, what websites learn about Linux Hello's device, and what that means for the decision in ADR-0005. It also lists what still needs the maintainer's computer with a hardware TPM.

## Question

A [passkey](../arc42/12-glossary.md#passkey) is a key pair that signs a person in to a website (the [relying party](../arc42/12-glossary.md#relying-party)) instead of a password. The browser asks a device, an authenticator, to create the key and later to sign with it, using the [WebAuthn](../arc42/12-glossary.md#webauthn) interface on the page side and [CTAP](../arc42/12-glossary.md#ctap-ctap2) on the device side.

Linux Hello offers its keys through a [virtual CTAP authenticator](../arc42/12-glossary.md#virtual-ctap-authenticator): a program that looks to the browser like a USB security key, made with the kernel's [uhid](../arc42/12-glossary.md#uhid) interface, and that keeps its keys in the TPM ([ADR-0005](../adr/0005-provider-path.md), option B). Browsers therefore see it as a roaming security key, not as a [platform authenticator](../arc42/12-glossary.md#platform-authenticator), the kind built into the computer, such as Windows Hello. ADR-0005 accepted that for the first test and left open whether it is enough for a real release.

[Spike 0094](0094-virtual-ctap-end-to-end.md) and [spike 0120](0120-resident-keys-presence-and-uv.md) showed that the virtual authenticator works with Chromium and Firefox on a local page. Spike 0120 also ran Chrome stable and the Snap packages of Chromium and Firefox, again on the local page. Still untested were real websites, a browser from Flatpak, and what websites do when the computer has no platform authenticator.

The question: **does the virtual authenticator register and use a passkey on real websites, in Chrome stable and in Chromium and Firefox as Ubuntu users install them, and what happens on a website that wants a platform authenticator?**

## Time box

Two working days proposed. The test-machine part took half of one. The hardware TPM part is the maintainer's (see *Not covered*).

## Method

**Where it ran.** The Ubuntu 24.04 test VM of the maintainer's workstation repository (4 processors, kernel 6.8, a software TPM), with `make vm-test-realsites`. It reuses spike 0120's prototype unchanged: the virtual authenticator `lhctap2.py` with its keys in the software TPM, in *sensor* mode (a sensor touch gives presence and verification), the stub prompt window that shows the website's name, and a simulated person who touches the sensor when the prompt opens. The browsers ran in a virtual X display (Xvfb).

**The browsers**, as installed on 2026-12-08:

| Browser | Package and source | Version |
| :-- | :-- | :-- |
| Chrome stable | `.deb` from Google, updated from Google's apt source | 158.0.8127.107 |
| Chromium | Snap, from the Snap Store (`u2f-devices` connected by the store) | 158.0.8127.88, revision 3610 |
| Chromium | Flatpak `org.chromium.Chromium`, from Flathub (`devices=all`) | 158.0.8127.107 |
| Firefox | Snap, from the Snap Store, as Ubuntu ships it (`u2f-devices` connected) | 161.0.1, revision 9303 |

A Snap is a package that runs in a sandbox and reaches devices through *interfaces*; `u2f-devices` is the one for security keys. A Flatpak is a package of the same kind from Flathub, whose Chromium is allowed every device.

**The websites.** Three public test sites for WebAuthn, approved by the maintainer on 2026-12-08: [webauthn.io](https://webauthn.io/) (by Duo), [webauthn.me](https://www.webauthn.me/) (by Auth0) and the [Yubico WebAuthn demo](https://demo.yubico.com/webauthn-technical/registration). Each kept a demo account under the throwaway user name `lh-spike-118`; no email address, password or personal detail was given.

**How the browsers were driven.** A script (`scripts/spike-0118/sites118.py` in the workstation repository) starts each browser with a new profile and clicks through the website's own page as a person would. Chrome and both Chromiums are driven through their DevTools port with Playwright's `connect_over_cdp`; Firefox through Selenium and the `geckodriver` the Firefox snap ships. For every pair it:

1. asks the page, before anything else, `PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable()`: whether the browser offers a platform authenticator that verifies the user;
2. registers a passkey with the website's default settings, then signs in with it;
3. counts, in the authenticator's own event log, the requests it received, the prompts it opened and the signatures it made.

One more run per browser set webauthn.io's *Attachment* setting to *Platform*: the website then asks for a platform authenticator only. A screenshot of the virtual display was taken whenever a step failed or timed out.

## Evidence

**Registration and sign-in with the websites' default settings** (OK means the website itself said so):

| Browser | webauthn.io | Yubico demo | webauthn.me |
| :-- | :-- | :-- | :-- |
| Chrome stable 158 | Registered, signed in | Registered, signed in | Website broken (below) |
| Chromium Snap 158 | Registered, signed in | Registered, signed in | Website broken |
| Chromium Flatpak 158 | Registered, signed in | Registered, signed in | Website broken |
| Firefox Snap 161 | Registered, signed in | Registered, signed in | Website broken |

On webauthn.io and the Yubico demo every run opened exactly two prompts and made exactly two signatures, one to register and one to sign in. The authenticator received more requests than that (3 to 9), all answered without a prompt or a signature: the browsers ask a key first, silently, whether it already holds a credential, as spike 0120 found for Firefox. Each step took 2.0 to 3.3 s from the click to the website's answer, including the simulated person's touch; that is not a measure of real use. The Yubico demo showed the new key as "Device not verified, Unknown device": it reads the key's attestation, the statement of what device made it, and the virtual authenticator's says nothing it knows.

**webauthn.me is broken by its own settings.** Its Register button gets its action only after an animation, embedded with an `<object>` element, has loaded. The website sends `X-Frame-Options: DENY` and `Content-Security-Policy: frame-ancestors 'none'`, which forbid embedding its pages anywhere, its own pages included, so the browsers never load the animation. The button then does nothing; the authenticator received no request. The same happened in a separate Chromium-based browser outside the test VM, with no authenticator attached. This is a fault of the website (a reading of its script `tutorial.js` and its headers, 2026-12-08), not a finding about Linux Hello.

**What the browsers say about a platform authenticator.** All four answered `isUserVerifyingPlatformAuthenticatorAvailable()` with `false`, and `isConditionalMediationAvailable()` with `true` (the browser can offer saved passkeys in a sign-in field's suggestions). With the virtual authenticator attached, Linux Hello is not a platform authenticator to any of them.

**A website that asks for a platform authenticator** (webauthn.io, *Attachment: Platform*):

| Browser | What happened |
| :-- | :-- |
| Chrome stable, Chromium Snap, Chromium Flatpak | The browser showed "Your device can't be used with this site. webauthn.io may require a newer or different kind of device" and waited for the person to close it. The authenticator received no request. |
| Firefox Snap | The page got `NotAllowedError` after 0.5 s ("The request is not allowed by the user agent or the platform in the current context"). The authenticator received no request. |

## Answer

**Partly.** On websites that accept any kind of authenticator, which is the default of both working test sites, Linux Hello's virtual authenticator registers and uses passkeys in all four browsers as Ubuntu users install them: Chrome stable, Chromium as a Snap and as a Flatpak, and Firefox as a Snap. Each registration and each sign-in cost one prompt and one signature. On a website that asks for a platform authenticator, it cannot be used in any of them: the browsers do not even ask it.

What this means for [ADR-0005](../adr/0005-provider-path.md), option B:

- **What works.** No browser package needed a change, a setting or a permission to reach the virtual authenticator; the Snaps and the Flatpak reach it through what their stores already connect.
- **What does not.** Websites can see that no platform authenticator is there. A website that asks for one gets nothing from Linux Hello. A website that checks `isUserVerifyingPlatformAuthenticatorAvailable()` before it offers to create a passkey would not offer it at all. This spike did not test such a website: the test sites let the user choose. How many real websites do either is not known (an open question, not a finding).
- **Recommendation.** Keep option B for the first release, and say in the user documentation that Linux Hello works as a security key, so websites that want a built-in authenticator, as Windows Hello or Touch ID offer, will not use it. A platform-authenticator path is not needed to start, but it is the one gap here that only a different design closes. Whether that gap is acceptable for a release is the maintainer's decision on ADR-0005. If it is not, a new ADR chooses the path, as ADR-0005 already foresees.

Websites that need something the virtual authenticator does not offer:

- a website that asks for a platform authenticator (`authenticatorAttachment: "platform"`), in every browser tested;
- a website that offers passkeys only when `isUserVerifyingPlatformAuthenticatorAvailable()` is `true` (by the specification and the answers above; not tested on a real website);
- a website that accepts only keys of known makes by their attestation: the Yubico demo labels the key "Unknown device" but accepts it. No website that refuses it was tried.

No browser build needed something the virtual authenticator does not offer.

### Not covered

- **The hardware TPM.** Create and sign times on a hardware TPM, which the issue asks for, run only on the maintainer's computer: the lead never runs anything on a hardware TPM. The commands are in *Reproduce* below.
- **Ubuntu 26.04**, Firefox as a `.deb` (Mozilla's own), Chrome from Flathub, other distributions, a Wayland session.
- **Real websites with real accounts** (a bank, an email provider): the test sites are made for testing and accept more than many real ones.
- **The real Prompt UI and Agent**: spike 0120's prototype and stub prompt stood in for them, as in spike 0120.

### Reproduce

In the workstation repository, with the 24.04 test VM up (`make vm-up`):

```sh
make vm-test-realsites                                      # install or update the browsers, then every browser on every site
bash scripts/vm-test-realsites.sh run firefox-snap webauthn.io platform   # one browser, one site, with platform attachment
```

On a machine with a hardware TPM, the same prototype and browsers measure the create and sign times; that run stays with the maintainer.

In one sentence: Linux Hello's virtual authenticator works on real test websites in Chrome, in Chromium as a Snap and a Flatpak and in Firefox as a Snap, with one prompt and one signature each time, but no browser treats it as built into the computer, so a website that asks for that gets nothing from it.
