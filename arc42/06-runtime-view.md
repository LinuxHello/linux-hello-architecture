---
type: architecture
subject: "Arc42 section 6: runtime view of Linux Hello (what happens, step by step, when a user signs in)"
artifact: arc42-06-runtime-view
status: draft
owner: "@atterdag"
concepts: [user-journeys, runtime-view, arc42]
tags: [architecture, arc42]
sources: ["README.md", "12-glossary.md", "../adr/0003-destructive-reset.md", "../adr/0014-agent-bus.md", "../adr/0016-prompt-hosts.md", "../adr/0020-presence-and-verification.md", "../adr/0021-pin-transport.md", "../adr/0023-pam-module-and-login-failure.md", "../spikes/0094-virtual-ctap-end-to-end.md", "../spikes/0120-resident-keys-presence-and-uv.md", "https://github.com/LinuxHello/linux-hello/blob/main/docs/architecture/agent-restart.md", "https://docs.arc42.org/section-6/"]
date: 2026-12-23
---

# 6. Runtime view

Part of the [Arc42 architecture documentation](README.md).

[Section 5](05-building-block-view.md) lists the parts of Linux Hello. This section shows them at work: four things a user does, followed step by step through the parts that take part. Each walkthrough starts with what the user sees, then shows a sequence diagram, then explains the steps and what to notice. Terms that may be new to you are in the [glossary](12-glossary.md).

How to read the diagrams: each column is one program, named as in [section 5](05-building-block-view.md). Time runs from top to bottom. A solid arrow is a request, a dashed arrow is the answer. A note across columns explains a step in words.

Linux Hello is not finished, and it has been tried in test machines only (see [what works today](01-introduction-and-goals.md#what-works-today)). Every walkthrough therefore says which steps are built, what the tests did not cover, and what is decided but not built. The marks were compared with the code on 23 December 2026.

| Walkthrough | What the user does | Main decisions |
| :-- | :-- | :-- |
| [6.1](#61-signing-in-to-the-computer-with-a-fingerprint) | Signs in to the computer with a fingerprint | [ADR-0014](../adr/0014-agent-bus.md), [ADR-0016](../adr/0016-prompt-hosts.md), [ADR-0023](../adr/0023-pam-module-and-login-failure.md) |
| [6.2](#62-signing-in-when-linux-hello-is-not-working) | Signs in while Linux Hello is not working | [ADR-0023](../adr/0023-pam-module-and-login-failure.md) |
| [6.3](#63-signing-in-to-a-website-with-a-passkey) | Signs in to a website with a passkey | [ADR-0005](../adr/0005-provider-path.md), [ADR-0020](../adr/0020-presence-and-verification.md) |
| [6.4](#64-resetting-a-forgotten-pin) | Resets a forgotten PIN | [ADR-0003](../adr/0003-destructive-reset.md) |

## 6.1 Signing in to the computer with a fingerprint

**What the user sees.** The user turns on the computer. The login screen shows their name, a fingerprint symbol with "Touch the sensor", a face symbol with "Look at the camera", and a PIN field. They touch the sensor and the desktop opens. Had they looked at the camera instead, or typed the PIN, the result would be the same: whichever succeeds first wins (requirement UX3 in [section 8](08-crosscutting-concepts.md#requirements)).

**State.** Built: the Agent, the PAM module, the fingerprint and the face, and Linux Hello's own login screen, the greeter. They are tested in a virtual machine: the fingerprint with the real fprintd and a virtual reader, and once with a USB reader; the face with the real Howdy and a virtual camera. The live method symbols on the login screen are not there yet: the greeter shows the questions and messages that PAM passes on, and the fingerprint and the face run behind them.

The diagram follows one login as it is designed, with the live symbols. Five programs take part: Linux Hello's login screen, which the login service greetd runs, the PAM module `pam_linuxhello` that greetd loads, the Agent, and the two programs that check the user, fprintd for fingerprints and Howdy for faces.

```mermaid
sequenceDiagram
  actor U as User
  participant G as Login screen<br/>(Linux Hello Greeter under greetd)
  participant P as pam_linuxhello<br/>(inside the login screen's PAM stack)
  participant A as Agent<br/>(system service)
  participant F as fprintd
  participant H as Howdy
  G->>P: PAM: authenticate the user for "login"
  P->>A: OpenPrompt(prompt id, user, context "login")
  A->>A: Policy: "login" allows face, fingerprint, PIN
  G->>A: Subscribe(prompt id)
  A-->>G: MethodsAvailable: face, fingerprint, PIN
  G->>U: "Touch the sensor or look at the camera"
  par The Agent runs both at once
    A->>F: Verify this user's finger
  and
    A->>H: Compare this user's face
  end
  U->>F: Touches the sensor
  F-->>A: Match
  A->>H: Stop
  A-->>G: Result: success, then Closed
  A-->>P: Success
  P-->>G: PAM_SUCCESS
  G->>U: The desktop opens
```

Step by step:

1. The login screen asks PAM, the Linux framework every login program uses, to check the user. PAM runs the modules listed for the login screen; the first is `pam_linuxhello`.
2. The module opens a *prompt* at the Agent: a short-lived record of one sign-in attempt, named by an identifier that the module and the login screen can both work out on their own ([ADR-0014](../adr/0014-agent-bus.md)). The module has 250 milliseconds to reach the Agent.
3. The Agent asks its policy which methods the `login` context allows. By default that is the face, the fingerprint and the PIN.
4. The login screen subscribes to the prompt and hears which methods are available and which are running. It shows them; it does not take part in the decision.
5. The Agent's Method Orchestrator starts fprintd and Howdy at the same time, and the PIN field stays ready.
6. fprintd reports a match to the Agent. The Agent stops Howdy, tells the login screen the prompt succeeded and is closed, and answers the module.
7. The module returns `PAM_SUCCESS`, and the login screen starts the session.

**What to notice.**

- **The PAM module only asks.** It runs no method itself and starts no thread or program inside the login screen ([ADR-0023](../adr/0023-pam-module-and-login-failure.md)). Everything that can hang or crash runs in the Agent, which is confined and restarted by systemd if it fails.
- **The indicator is only for the user's eyes.** The login screen shows what the Agent tells it, but the decision is made by the Agent from what fprintd and Howdy report. A program of the same user that disturbs the indicator can make it show the wrong state; it cannot change the result ([ADR-0014](../adr/0014-agent-bus.md), amendment of 2026-11-16).
- **A PIN does not travel on the bus.** Had the user typed the PIN, the PAM module would have passed it to the Agent over the Agent's [PIN socket](12-glossary.md#pin-socket), never as a D-Bus message, and only the TPM would have checked it ([ADR-0021](../adr/0021-pin-transport.md)).
- **A match opens keys only after a PIN.** After the PIN, a fingerprint or face match may open the user's keys in the TPM only through a TPM policy that holds until the next lock, logout or reboot, with a fresh signature by the Agent's own TPM key for each use ([ADR-0029](../adr/0029-biometric-unlock-tpm-policy.md)). This is built and tested on a software TPM; a run on a hardware TPM is still to come.
- **Other places.** `sudo` and the text console work the same way. So does the lock screen, on Plasma 6.6 and 6.8, where it shows the module's text instead of Linux Hello's prompt ([ADR-0016](../adr/0016-prompt-hosts.md), amendment of 2026-11-21).

## 6.2 Signing in when Linux Hello is not working

**What the user sees.** Something is wrong: the Agent has crashed, its AppArmor profile is not loaded, or the TPM is locked. The login screen asks for the account password, the user types it, and the desktop opens. Passkeys that live in the TPM stay locked until Linux Hello works again.

**State.** The PAM configuration snippets that put the password module `pam_unix` after `pam_linuxhello` for login, unlock and `sudo` are built, and so is the module with its deadline. Runs in a virtual machine showed that a stopped Agent and an Agent that hangs both lead to the password ([linux-hello#198](https://github.com/LinuxHello/linux-hello/issues/198)).

The diagram shows the PAM stack of the login screen: first Linux Hello's module, then `pam_unix`, the standard module that checks the account password.

```mermaid
sequenceDiagram
  actor U as User
  participant G as Login screen
  participant P as pam_linuxhello
  participant A as Agent
  participant X as pam_unix<br/>(account password)
  G->>P: PAM: authenticate the user for "login"
  P-xA: OpenPrompt(...)
  Note over P,A: No answer within 250 ms,<br/>or the Agent says it cannot serve
  P-->>G: PAM_AUTHINFO_UNAVAIL ("cannot decide")
  G->>X: PAM moves on to the next module
  X->>U: "Password:"
  U->>X: Types the account password
  X-->>G: PAM_SUCCESS
  G->>U: The desktop opens, TPM keys still locked
```

Step by step:

1. The module tries to reach the Agent. Either nothing answers within 250 milliseconds, or the Agent answers that it cannot serve: its profile is not enforcing, the TPM is locked, or the policy leaves the `login` context unsatisfiable.
2. The module answers `PAM_AUTHINFO_UNAVAIL`, which means "I cannot decide". It never answers success in this case (property P-20 in the [security properties](https://github.com/LinuxHello/linux-hello/blob/main/docs/security/properties.md)).
3. PAM moves on to `pam_unix`, which asks for and checks the account password.
4. The session starts. The password never unlocks keys in the TPM, so passkeys stored there cannot be used until the user verifies with Linux Hello.

**What to notice.**

- **Why "cannot decide" and not "no".** If the module answered "no", a crashed Agent would lock every user out of their own computer. Availability at login is quality goal 2 in [section 1.3](01-introduction-and-goals.md#13-quality-goals).
- **The price.** While Linux Hello is down, the password alone logs the user in, even in a context whose policy asks for two factors. This is a recorded risk in [section 11](11-risks-and-technical-debt.md).
- **The same holds while the Agent restarts.** systemd restarts a failed Agent within a second, and the clients follow [one rule after a restart](https://github.com/LinuxHello/linux-hello/blob/main/docs/architecture/agent-restart.md); a login that falls into that gap falls through to the password.

## 6.3 Signing in to a website with a passkey

**What the user sees.** The user is logged in and opens `https://bank.example` in Firefox, which offers "Sign in with a passkey". A small Linux Hello window appears, outside the browser: "bank.example wants to sign you in. Touch the sensor." They touch it and are signed in. If they had two accounts at the bank, the window would first ask which one.

**State.** The path through a virtual security key worked end to end in experiments, with stock Firefox and Chromium and a software TPM ([spike 0094](../spikes/0094-virtual-ctap-end-to-end.md), [spike 0120](../spikes/0120-resident-keys-presence-and-uv.md)). The rules for presence and verification are decided ([ADR-0020](../adr/0020-presence-and-verification.md)). The Virtual CTAP Authenticator, the Agent's side, the TPM provider and the Prompt UI are built. In a test machine with a software TPM, a request sent as a browser sends it opened the Prompt UI, and the right PIN gave a passkey and a valid signature ([linux-hello#649](https://github.com/LinuxHello/linux-hello/issues/649)). They have not been tried together with a browser, a real fingerprint reader or a hardware TPM. Two questions that were open are decided: the virtual key belongs to one user and exists only while that user's session is in front and unlocked ([ADR-0025](../adr/0025-virtual-key-per-user-session.md)), and the Agent recognises its own window by the system service it started it as ([ADR-0034](../adr/0034-prompt-ui-program.md)).

The diagram follows one sign-in. The browser talks to Linux Hello as if it were a USB security key; behind that key, the Agent decides, the Prompt UI asks the user, and the TPM provider signs.

```mermaid
sequenceDiagram
  actor U as User
  participant B as Browser
  participant V as Virtual CTAP Authenticator<br/>(looks like a USB security key)
  participant A as Agent
  participant UI as Prompt UI<br/>(started by the Agent)
  participant F as fprintd
  participant T as TPM provider
  B->>B: Checks that the page may use passkeys of bank.example
  B->>V: getAssertion, up=false (silent probe: "do you have a key?")
  V-->>B: Yes, answered without using any key
  B->>V: getAssertion for bank.example, presence and verification wanted
  V->>A: CtapGetAssertion for this user's key, bank.example
  A->>A: Policy: bank.example uses the TPM, prompt "presence"
  A->>A: Credential Index: one passkey for bank.example
  A->>UI: Start: "bank.example wants to sign you in"
  UI->>U: "Touch the sensor"
  A->>F: Verify this user's finger
  U->>F: Touches the sensor
  F-->>A: Match
  A->>UI: Close
  A->>T: Sign the challenge with the key for bank.example
  T-->>A: Signature (made inside the TPM)
  A-->>V: Assertion with UP=1, UV=1, as typed values
  V-->>B: The assertion, written as CTAP2
  B-->>U: Signed in
```

Step by step:

1. The web page asks the browser for a passkey through [WebAuthn](12-glossary.md#webauthn). The browser checks that the page's [origin](12-glossary.md#origin) may use passkeys of `bank.example`; Linux Hello relies on the browser for that check.
2. Before the real request, browsers often send a silent probe ([`up=false`](12-glossary.md#user-presence-up)) to learn whether a passkey exists. Linux Hello answers it without touching any key and without asking the user, so the user sees one prompt and the key signs once.
3. The real request reaches the Virtual CTAP Authenticator in [CTAP2](12-glossary.md#ctap-ctap2), the language of security keys. It reads the request and passes it to the Agent as one typed call for the user whose key it arrived on; it decides nothing itself ([ADR-0033](../adr/0033-ctap2-requests-reach-the-agent.md)).
4. The Agent's policy says which [provider](12-glossary.md#provider) holds passkeys for this site and how strongly to ask. Its [Credential Index](12-glossary.md#credential-index) says which passkeys exist for the site.
5. The Agent starts the [Prompt UI](12-glossary.md#prompt-ui) as a confined system service, one for each user, so that no other program of the user can take its place ([ADR-0034](../adr/0034-prompt-ui-program.md)). The window asks the Agent which request it must show (the call `GetPasskeyRequest`) and shows the site's name from it; when the site names no passkey and the user has several there, the window lists the accounts from the Credential Index (`GetPasskeyAccounts`) and reports the one the user picks (`ChoosePasskeyAccount`); before that no touch and no PIN counts ([ADR-0020](../adr/0020-presence-and-verification.md), amendment of 2026-12-23). When a passkey is being made for a site whose rules ask for a second one, the window reminds the user to make it elsewhere; it learns that from the call `GetPasskeyNotices` ([ADR-0018](../adr/0018-user-policy-layer.md), amendment of 2026-12-23). It also asks which methods can answer the request at that moment (`GetPasskeyMethods`), so that it says "Touch the sensor" only while the fingerprint reader runs; otherwise it asks for the PIN. If the user refuses, the window says so with `RefusePasskeyRequest`. The Agent answers these calls, and the one in step 6, only to the window it started for that request, and stops the window when the request ends.
6. The user touches the sensor. fprintd, the Linux service that reads fingerprint sensors, reports the match to the Agent, not to the window: the window only shows; it decides nothing. A user who types the [PIN](12-glossary.md#pin) instead types it in the window. The window first announces it with the call `ExpectPasskeyPin`, which carries the number of the request and never the PIN, and then sends the PIN on the Agent's PIN socket, a local socket that no other program can listen on ([ADR-0021](../adr/0021-pin-transport.md)). The Agent has the TPM check it. One request takes one PIN: after a wrong one the website has to ask again.
7. The Agent has the TPM provider sign with this site's key, and returns the signature to the authenticator, which writes it back to the browser. The key's authorisation is bound to the site, so the TPM itself would refuse to sign for another site ([spike 0119](../spikes/0119-rp-bound-credential-keys.md)).
8. The browser receives the signature with the flags "user present" (UP) and "user verified" (UV) and passes it to the website.

**What to notice.**

- **Nothing is signed silently.** Every request needs a [presence gesture](12-glossary.md#presence-gesture) that another program of the same user cannot fake: a fingerprint match, or the PIN checked by the TPM. A click on the window is not enough when the machine has a sensor ([ADR-0020](../adr/0020-presence-and-verification.md)).
- **"Verified" means recently verified.** The website is told UV=1 only if the user was verified for this request or at most 60 seconds before it. Being logged in to the desktop does not count ([verification window](12-glossary.md#verification-window)).
- **The browser needs no change.** It sees a USB security key, which every browser supports. The price is that it shows "security key" and not "this device" ([ADR-0005](../adr/0005-provider-path.md)).
- **With KeePassXC.** If the policy puts the site's passkeys in KeePassXC instead, the KeePassXC provider signs in step 7 and everything else stays the same.

## 6.4 Resetting a forgotten PIN

**What the user sees.** The user has forgotten their PIN. In Linux Hello's settings page they choose "I forgot my PIN". A warning says that every passkey kept in the TPM will be deleted and must be registered again with each website. They confirm, type their account password, choose a new PIN, and can use fingerprint, face and PIN again. Then, site by site, they register new passkeys, using each website's account recovery or a second passkey they registered earlier.

**State.** Decided ([ADR-0003](../adr/0003-destructive-reset.md), and in detail [ADR-0027](../adr/0027-settings-page-calls.md), point 5). The Agent's part, the call `Reset`, and the button on the settings page are built. The Agent's part is tested with a stand-in for [polkit](12-glossary.md#polkit), the Linux service that decides whether a person may do a privileged action, not yet with the real one. The warning names the websites whose passkeys will be lost. The command `linuxhello-ctl reset` is not built.

The diagram shows the reset from the settings page. An administrator (root) may make the same call for any user, and polkit is then not asked.

```mermaid
sequenceDiagram
  actor U as User
  participant S as Settings page
  participant A as Agent<br/>(Reset Coordinator)
  participant P as polkit<br/>(account password)
  participant TPM as TPM
  participant W as Websites
  U->>S: "I forgot my PIN"
  S->>U: Warning: TPM passkeys will be deleted
  U->>S: Confirms
  S->>A: Reset the trust chain for this user
  A->>P: May this caller reset their own PIN?
  P->>U: "Password:"
  U->>P: Types it
  P-->>A: Yes
  A->>A: Delete the list of passkeys,<br/>then the PIN record with the wrapped root key
  Note over A,TPM: The TPM cannot rebuild the root key without it:<br/>every passkey key under it is unusable
  A->>A: Audit log: reset of this user
  S->>U: "Choose a new PIN"
  U->>S: Types the new PIN twice
  S->>A: New PIN, never as a D-Bus message
  A->>TPM: Create a new root key, the new PIN as its authorisation
  U->>W: Later: re-register a passkey with each site
```

Step by step:

1. The settings page warns before anything happens, because the reset cannot be undone.
2. The Agent's Reset Coordinator asks polkit, whose dialog checks the account password. The Agent never sees the password. It authorises the reset and nothing else: it never unlocks a key.
3. The Agent deletes the user's [Credential Index](12-glossary.md#credential-index), the list of their passkeys, and then the PIN record. That record holds the only copy of the user's [root key](12-glossary.md#root-key), encrypted so that only this TPM can open it. Every device-bound passkey was created under the root key, so all of them become unusable at once. If the list cannot be deleted, the reset fails and the PIN stays, and the user can try again. The audit log records the reset.
4. The user chooses a new PIN. The settings page or `linuxhello-ctl pin set` starts `SetPin` and sends the PIN like every PIN, outside D-Bus messages ([ADR-0021](../adr/0021-pin-transport.md)); the Agent checks it against the policy's PIN rules and the TPM creates a new root key with it as the authorisation. (`SetPin`, `ChangePin` and the command are built.)
5. Recovery happens at the websites, one by one: the user signs in there another way and registers a new passkey.

**What to notice.**

- **Why there is no recovery key.** A recovery key would need a second way into the root key, so the root key would have to be created outside the TPM or be copyable, which weakens it. Windows Hello's default reset works the same way ([ADR-0003](../adr/0003-destructive-reset.md)).
- **What survives.** Passkeys kept in KeePassXC are not in the TPM and are not touched. For each important account the user should therefore register a second passkey, in KeePassXC or on a hardware security key, before they ever need a reset.
- **Changing a known PIN is different.** Changing the PIN while the user still knows it changes the root key's authorisation in place, and every passkey survives ([spike 0011](../spikes/0011-tpm-root-key-change-auth.md)).

## Other journeys

These have no walkthrough yet; each will get one when its parts are decided in more detail.

- **Creating a passkey.** A website offers to create a passkey. The policy for that site, or the user, chooses whether it is kept in the TPM (device-bound) or in KeePassXC (portable). For high-value accounts Linux Hello suggests registering a second passkey as well, so that a reset (6.4) does not lock the user out of that account.
- **A desktop app signs in again.** When a desktop or Electron app's login expires, it opens the service's login page in a browser, and that page asks for a passkey as in 6.3: one touch of the sensor. The new login token is kept in the [Secret Service](12-glossary.md#secret-service). The aim is to remove even that touch, with [DBSC](12-glossary.md#dbsc) ([section 4](04-solution-strategy.md#44-signing-in-again-without-the-user)).
