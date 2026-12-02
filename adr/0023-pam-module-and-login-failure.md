---
type: adr
subject: pam_linuxhello is a thin synchronous client, and login falls through to the account password when Linux Hello fails
artifact: adr
status: accepted
owner: "@atterdag"
concepts: [pam, pam-linuxhello, method-orchestrator, fail-closed, availability, account-password]
tags: [adr, pam, security]
sources: ["0014-agent-bus.md", "0016-prompt-hosts.md", "../spikes/0007-pam-dbus-method-state.md", "https://github.com/LinuxHello/linux-hello/issues/147"]
date: 2026-11-15
---

# ADR-0023: A thin PAM module, and what login does when Linux Hello fails

## Status

Accepted, 2026-11-15, on the maintainer's decision the same day (proposed 2026-11-15). Amends the `Method Orchestrator` component in [workspace.dsl](../workspace.dsl), which sits inside `pam_linuxhello`. Answers [issue 147](https://github.com/LinuxHello/linux-hello/issues/147); builds on [ADR-0014](0014-agent-bus.md) and [spike 0007](../spikes/0007-pam-dbus-method-state.md). Amendment accepted 2026-11-19, on the maintainer's decision the same day (proposed 2026-11-19): the method that hands the conversation to the Agent is `Authenticate(prompt_id, context)` (see *Amendment 2026-11-19*). The second part of the same amendment accepted 2026-11-19: how the fingerprint, face and PIN methods run and what more than one factor does (see *Amendment 2026-11-19, second part*). Amendment accepted 2026-11-21, on the maintainer's standing approval of the lead's recommendations (proposed 2026-11-21): how the module talks to the bus and asks for the PIN (see *Amendment 2026-11-21*).

## Context

The model has `pam_linuxhello` run face, fingerprint and PIN in parallel itself, with an async runtime, inside `sudo` (setuid), the greeter helper (root) and the lock screen (a worker thread of the user's process). Threads, an executor, D-Bus connections and child processes inside someone else's process are where crashes, `fork` and signal hazards, leaked descriptors and environment problems come from, and the module is the one place allowed to use `unsafe`. Spike 0007 left the async runtime, connection time and `sudo`'s environment untested.

"Fail closed" is defined for policy and confinement, not for login. If the Agent is down, the profile is in complain mode, the TPM is locked or a context is unsatisfiable, nothing says whether the user still gets a password prompt. A security component that locks people out of their machine gets removed.

| Question | Option | Pros | Cons |
| :-- | :-- | :-- | :-- |
| Where do the methods run | **A. The Agent; the module is a thin synchronous client** | No threads, executor or children in a host process; the Agent already holds the prompt state | The Agent becomes a dependency of every login, so availability matters (issue 145) |
| | B. A per-request helper process | Isolates the work | One more process to start, supervise and confine |
| | C. Inside the module, async, as drawn today | Fewest parts | The hazards above, in the process of someone else |
| What login does on failure | **A. `PAM_AUTHINFO_UNAVAIL`, and the shipped PAM snippets keep `pam_unix` after it** | The user can still log in, unlock and `sudo`; the password never opens TPM keys | With Linux Hello down, a context that policy sets to two factors is satisfied by the password alone |
| | B. Linux Hello required, no fall-through | Policy is held strictly | A down Agent, a locked TPM or an unsatisfiable context locks everyone out |

## Decision

**Option A for both questions.**

1. **`pam_linuxhello` is a small synchronous client.** It opens the prompt, hands the conversation to the orchestrator in the Agent over the system bus, waits with a hard deadline and maps the answer to a PAM code. It starts no thread, no async executor and no subprocess in the host process. The `Method Orchestrator` moves from the PAM module to the Agent in `workspace.dsl`; fingerprint and Howdy are run by the Agent, not by the module.
2. **Failure contract.** When Linux Hello is unavailable (the Agent is unreachable or hangs, its profile is not enforcing, the TPM is locked, a context is unsatisfiable) the module returns `PAM_AUTHINFO_UNAVAIL`. It never returns `PAM_SUCCESS` for that case (P-20). The shipped PAM snippets keep `pam_unix` after `pam_linuxhello`, so the account password still works for login, unlock and `sudo`. The account password never unlocks TPM keys (P-17): a login by password leaves passkeys and keys locked.
3. **Deadlines.** The connection to the Agent has a limit of 250 ms. The whole conversation is bounded by policy. When either is reached the module returns `PAM_AUTHINFO_UNAVAIL`, not an error that stops the stack.
4. **Names the tests will use** (properties in `docs/security/properties.md`, written in the code issues after this ADR): `pam_returns_within_its_deadline_when_the_agent_hangs`, `login_falls_through_to_the_account_password_when_linux_hello_is_unavailable`. P-20 keeps its test, `pam_never_succeeds_when_agent_is_unreachable`.

### Amendment 2026-11-19 (accepted): the method that starts an authentication is `Authenticate(prompt_id, context)`

Decision 1 says the module "hands the conversation to the orchestrator in the Agent over the system bus" and does not name the call. A method name and signature shipped to clients cannot be taken back (AGENTS.md, invariant 7), so this amendment names it.

In plain words: the PAM module first opens a prompt, as it does today. When it is ready it calls `Authenticate` once. From then on the Agent runs the methods (face, fingerprint, PIN) side by side, and the module learns what happens the way every client does: from the `ActiveMethods`, `State` and `Result` signals and from `GetState`. The call itself returns at once; it does not wait for the user.

1. **The method.** `Authenticate(s prompt_id, s context)` on `io.github.LinuxHello.Agent1`. It returns nothing. Success means the Agent has started the authentication for the prompt; the outcome arrives as the `Result` signal and in `GetState` (ADR-0014, amendment 2026-11-17, point 4).
2. **Who may call it.** Only the process that opened the prompt, the same rule as `ReportState`, `ClosePrompt` and `ExpectPin` ([ADR-0021](0021-pin-transport.md)). The user being authenticated is the prompt's subject; the caller names no user.
3. **The context.** One of `login`, `unlock`, `sudo` and `session`, the four contexts of the policy schema. The Agent asks the policy of the prompt's subject which methods that context allows and how many must succeed. Any other text is `InvalidArgument`.
4. **One at a time.** A second call for a prompt whose authentication is still running is refused with `LimitReached`. After `Result` the prompt can be authenticated again.
5. **Errors**, from the closed set of ADR-0014: `Denied` for a prompt that is not the caller's, one that does not exist and one with no subject (one fixed text for all, so nothing is told about other users' prompts); `InvalidArgument` for a malformed id or an unknown context; `LimitReached` as above; `Unavailable` when the Agent has no orchestrator running.
6. **Version.** `Authenticate` is a new optional member, an additive change under the rule of the ADR-0014 amendment of 2026-11-17: it is listed by `GetCapabilities`.
7. **The deadline.** The module's wait is bounded by policy as in decision 3; when it gives up it calls `ClosePrompt`, which cancels the methods that are still running.
8. **Tests the code will name:** `authenticate_starts_the_methods_of_the_context`, `authenticate_for_another_users_prompt_is_denied`, `a_second_authenticate_is_refused_while_one_runs`, `authenticate_is_listed_in_capabilities`.

Not decided here: how Howdy is run, how a PIN is checked, and what `factors` above 1 does; they are open on [linux-hello#195](https://github.com/LinuxHello/linux-hello/issues/195).

### Amendment 2026-11-19, second part (accepted): how the methods run

[linux-hello#195](https://github.com/LinuxHello/linux-hello/issues/195) left four questions open about what the Agent's orchestrator runs. The maintainer accepted the recommended answers on 2026-11-19.

In plain words: the orchestrator runs three kinds of method. Each is a small program part with two jobs, "try to recognise this user" and "stop now". This section says how each of the three does that job and what happens when a policy asks for more than one.

1. **Fingerprint** (decision D5). The Agent is a client of `fprintd`, the fingerprint service every Linux desktop already has (bus name `net.reactivated.Fprint`). It takes the default device, claims it for the user being authenticated, starts a verification, and reads the service's `VerifyStatus` signal. A match is success; `verify-no-match` is a failure with the reason `not-recognised`; the retry results (`verify-retry-scan`, `verify-swipe-too-short`, `verify-finger-not-centered`, `verify-remove-and-retry`) keep the scan going; `verify-disconnected` and `verify-unknown-error` mean the method is unavailable. To cancel, the Agent stops the verification and releases the device. The service must let the Agent's own user claim a device for someone else: a polkit rule for the `linuxhello` user ships with the Agent and allows exactly that and nothing wider.
2. **Face** (decision D2). Howdy has no bus interface, so the Agent starts it as a **child process** with a fixed command line (the compare script that Howdy's own PAM module runs, for the user being authenticated) and reads its exit code: 0 is success, 10 means the user has no face model (the method is unavailable), 11 means no match before its own timeout (a failure, `not-recognised`), 12 means it was aborted, anything else is unavailable. The child was meant to run under its **own AppArmor profile**, a child of the Agent's, that allows the camera device and Howdy's own files and nothing else. **Found while building it (2026-11-19):** the Agent's unit sets `NoNewPrivileges`, and then the kernel refuses to enter a profile of its own ("no new privs"), so the first implementation lets the child **inherit the Agent's profile**, which lists Howdy's files and the camera and denies the network, home directories, tracing and capabilities. That is weaker than intended (Howdy can reach what the Agent can reach, including the bus socket and the TPM device); a helper unit with its own profile is the way back, and is open on [linux-hello#195](https://github.com/LinuxHello/linux-hello/issues/195). To cancel, the Agent ends the child. Howdy's exit codes are those of the wrapper at the time of writing; the first implementation checks them against the installed version and the tests pin them.
3. **PIN** (decision D4). The Agent never compares a PIN itself. It asks the PIN lock whether the user may try ([#180](https://github.com/LinuxHello/linux-hello/issues/180)), then hands the PIN, which arrived on the PIN socket ([ADR-0021](0021-pin-transport.md)), to the verifier that stretches it and checks it against the TPM. Until the verifier exists the PIN method reports itself unavailable.
4. **More than one factor** (decision D3). When a policy asks for two factors, the orchestrator runs the methods one after the other, each of a different kind, and all of them must succeed; the first success of the first kind does not end the attempt. With one factor (the default of every context) methods still run side by side and the first success wins.

Not decided here: the exact polkit rule text and the AppArmor profile of the child; both are written in the code issues and tested on a real machine.

### Amendment 2026-11-21 (accepted): how the module talks to the bus and asks for the PIN

Decision 1 says the module is a small synchronous client with no thread, executor or child process. It did not say how a program can use D-Bus under those rules, nor how the module asks for a PIN while the Agent also waits for a finger or a face. Both shape what a person sees at every `sudo` and login, so this amendment fixes them.

In plain words: the module opens the system bus socket itself and speaks the D-Bus protocol on it one message at a time, so nothing runs in the background inside `sudo`. It starts the authentication, asks for the PIN at once, and tells the person that a finger or a face works too. Someone who uses the sensor or the camera presses Enter on an empty PIN, and the module then waits for that method's answer.

1. **The bus client.** The module connects to the system bus socket at its fixed path, `/run/dbus/system_bus_socket`, and never at an address from the environment: `sudo` runs the module with the invoking user's environment, so a user could otherwise point it at a bus of their own that answers "success". It authenticates with `EXTERNAL` (the bus reads the caller's uid from the socket), sends `Hello`, asks the bus which connection owns the Agent's name (`GetNameOwner`) and accepts signals only from that connection, and then writes method calls and reads messages in the calling thread, with a read timeout on the socket. It encodes and decodes the few message shapes it needs (strings, a 64-bit integer, a string array, a 32-bit integer) with a small codec of its own, in safe code with its own tests and a fuzz target. It does not use `zbus`: a `zbus` connection starts an executor thread, and its decoder of raw bytes is `unsafe`. The Agent's signals are unicast to the subscribed connection (ADR-0014), so the module adds no match rule. The PIN socket is also used only at its fixed path.
2. **The flow.** `OpenPrompt(id, uid)` with an id derived from the PAM service, the terminal or display and the process id; `Subscribe(id)`; `Authenticate(id, context)`. The module then reads `ActiveMethods` and, when it lists `pin`, asks for the PIN through the PAM conversation (no echo). A non-empty answer is announced with `ExpectPin(id)` and sent on the PIN socket ([ADR-0021](0021-pin-transport.md)). It then waits for `Result`, and always ends with `ClosePrompt(id)`.
3. **The question asked.** "PIN:" when only the PIN can be used. "PIN (or touch the fingerprint sensor and press Enter):" when the fingerprint method runs too, with "look at the camera" for a face. An empty answer sends no PIN and waits for the other methods. *Why:* a PAM conversation is one blocking question and the module may not start a thread, so it cannot listen for a finger while the person types. Asking for the PIN at once keeps PIN users fast; the extra Enter is the price for sensor users in this version. A greeter or lock screen that runs its own fingerprint service ([spike 0007](../spikes/0007-pam-dbus-method-state.md)) does not need it.
4. **The context.** A module argument names it: `context=login`, `context=unlock`, `context=sudo` or `context=session`, written in the shipped snippets. Without the argument, or with any other value, the module returns `PAM_AUTHINFO_UNAVAIL`. *Why:* guessing the context from the service name would make a new service silently take another context's rules.
5. **The answers.** `Result` `success` is `PAM_SUCCESS`. `failure` and `locked-out` are `PAM_AUTH_ERR`, with the reason shown as a conversation message (for `locked-out`, the minutes left). `cancelled` and a missing answer within the deadline are `PAM_AUTHINFO_UNAVAIL`. Every bus or socket error is `PAM_AUTHINFO_UNAVAIL` (decision 2). An unknown user is `PAM_USER_UNKNOWN`.
6. **Deadlines.** 250 ms to connect and finish `Hello` (decision 3). Each method call 2 seconds. The wait for `Result` after the PIN was sent, or after an empty answer, 30 seconds; the whole module never takes longer than 120 seconds, whatever the person does. A policy key for these limits is not added now.
7. **Unsafe code.** The PAM entry points and the conversation call are the crate's one audited `unsafe` module, listed in `scripts/ci/unsafe-allowlist.txt`. The bus client and the flow are safe code, tested without PAM.
8. **Tests the code will name:** `pam_returns_within_its_deadline_when_the_agent_hangs`, `pam_never_succeeds_when_agent_is_unreachable` (P-20), `an_empty_answer_sends_no_pin_and_waits_for_the_result`, `a_missing_or_unknown_context_is_unavailable`, `every_result_maps_to_its_pam_code`, `the_prompt_is_always_closed`.

Not decided here: a grace window that waits for a finger before asking for the PIN, and policy keys for the deadlines; both can be added after the prototype has been tried.

### Amendment 2026-11-23 (accepted): the Agent checks the caller's logind session before it starts a sensor

Today only the PAM module decides whether a `sudo` or a session unlock happens at this machine. It reads two facts, `PAM_RHOST` (the name of the remote host, which sshd sets) and the session file of [logind](../arc42/12-glossary.md#logind) (the systemd service that keeps one record per login session, with its seat and whether it is remote), and when the answer is "not here" it never asks the Agent. That check runs inside the program that asks, so it protects only against programs that choose to run it. This amendment answers finding R-04 of the [security review of 22 November 2026](https://linuxhello.github.io/security-review.html) and asks the Agent to make the same check for itself.

In plain words: someone who holds the user's stolen SSH key can get a shell as that user and talk to the Agent over the system bus like any local program. If the Agent starts the camera or the fingerprint reader for such a caller, the person sitting at the machine is matched without doing anything, and the caller is told "success". For the `sudo` context that is what the module already refuses; for the `session` context ("reverify before a passkey is used") the caller is not `sudo` at all but any program that wants to use the unlocked session, so the module's check does not stand in its way. The Agent therefore asks logind, with a question the caller cannot answer for itself, whether the caller sits in a [seat](../arc42/12-glossary.md#seat) at this machine, and starts a sensor only when it does. The PIN is never refused for this reason: someone who knows the PIN may type it from anywhere, and the PIN is what the TPM checks.

1. **What is checked.** When `Authenticate` starts a prompt of the context `sudo` or `session`, the Agent takes the process id of the connection that opened the prompt from the bus (`GetConnectionCredentials`, which a program cannot forge) and asks logind for that process's session. The caller is local only if the session has a seat, is not marked remote, and is active (in front). The other contexts are not checked here (see "Not decided").
2. **What happens when the answer is no.** The Agent offers the PIN and nothing else: `MethodsAvailable` and `ActiveMethods` list `pin` only, whatever the policy allows, and the face and fingerprint methods never start. The refusal is one audit record with a fixed word for the reason (`remote`, `no-seat`, `inactive` or `unknown`), rate limited like the other records of [ADR-0014](0014-agent-bus.md).
3. **Fail closed.** If logind is not there, does not answer within 500 milliseconds, or answers with something the Agent does not understand, the answer is "no" with the reason `unknown`: the person can still use the PIN, and a missing logind never turns a sensor on ([fail closed](../arc42/12-glossary.md#fail-closed)).
4. **How the Agent asks.** Over the system bus, with the three read-only questions `GetSessionByPID` and the properties `Remote`, `Seat` and `Active` of the session it names. It does not read `/proc` or logind's files: the Agent's unit hides other users' processes (`ProtectProc=invisible`) and its profile does not allow those files. The bus policy and the AppArmor profile of the Agent gain permission to call exactly these methods of `org.freedesktop.login1`, and nothing else of it. The question is asked on the job's own thread, never inside a bus handler, so a slow logind cannot hold up other callers (finding R-20), and it is asked once per prompt.
5. **No interface change.** The module still sends `PAM_RHOST` rules as before and passes nothing new. `OpenPrompt`, `Authenticate` and the signals keep their form, so this is not a one-way door.
6. **Tests the code will name:** `a_remote_session_gets_no_sensor_for_sudo`, `a_session_without_a_seat_gets_no_sensor`, `an_inactive_session_gets_no_sensor`, `a_logind_that_does_not_answer_gets_the_pin_only`, `a_local_active_session_gets_every_method_its_policy_allows`, `the_question_is_asked_about_the_process_the_bus_names`, `the_refusal_is_audited_with_a_fixed_word`. They run against a fake logind on a private bus.

Not decided here: whether `unlock` (the lock screen, which runs inside the user's own session) is checked the same way, and `login` (the login screen runs before any session of the person exists, so there is no session to ask about). Both can be added after the `sudo` and `session` rule has been tried.

### Amendment 2026-12-01 (accepted): Howdy runs in a face helper of its own

The second part of the amendment of 2026-11-19 has the Agent start [Howdy](../arc42/12-glossary.md#howdy), the face-recognition program, as its own child, and says that the child inherits the Agent's [AppArmor](../arc42/12-glossary.md#apparmor) profile because the kernel would not let it enter a narrower one. That made Howdy as powerful as the Agent. The [security review of 22 November 2026](https://linuxhello.github.io/security-review.html) rated this finding R-08 and said what follows from it. This amendment moves Howdy out of the Agent.

In plain words: Howdy looks at pictures from a camera before anyone has signed in, and it is a large Python program with image libraries under it. Suppose a crafted picture could make it run code. As a child of the Agent, that code would run with the Agent's account, so it could:
- rewrite the file that counts a user's wrong PINs;
- put its own PIN record in place of a user's, and then sign in as that user with a PIN it chose;
- talk to the TPM provider and to the system bus as the Agent.

Now Howdy runs in a service of its own that has the camera and nothing else.

1. **A [face helper](../arc42/12-glossary.md#face-helper), started by systemd for each check.** A socket, `/run/linuxhello-face/face.sock` (`linuxhello-face.socket`), is owned by root and the Agent's group, mode 0660, so no other program can ask for a face check and make the camera look. For each connection, [systemd](../arc42/12-glossary.md#systemd-systemd-service), the service manager, starts one instance of `linuxhello-face@.service`. The connection becomes the instance's input and output. At most four checks run at once.
2. **The exchange.** The Agent sends the account name of the person signing in and a newline. The helper, `linuxhello-face-helper` (a new Rust crate, container `faceHelper`), checks that it is an account name: up to 32 bytes, a lower-case letter or `_` first, nothing that could be an option or a path. It then runs Howdy's compare script as `/usr/bin/python3 -E -s /lib/security/howdy/compare.py <name>`, with an empty environment, and answers with one byte, Howdy's exit code. Python's `-E` keeps it from reading `PYTHON*` environment variables, and `-s` from loading packages from a user's home directory. Python is not started isolated (`-I`): that would also remove the script's own directory from the import path, and Howdy's compare script imports its sibling modules `snapshot` and `recorders.video_capture` from there ([spike 0008](../spikes/0008-howdy-interface.md)). That directory belongs to root. The meanings of the codes are unchanged. The answer 255 means Howdy could not run, ran past 60 seconds, or was ended by a signal; the Agent, as for any code it does not know, takes it as "face unavailable".
3. **Cancel by hanging up.** When the sign-in ends another way, the Agent closes the connection. The helper sees that within 50 milliseconds and ends Howdy, so the camera is not held for nobody. The unit also stops any check after 90 seconds.
4. **What the helper's service has.**
   - **What it may use:** the camera (`DeviceAllow=char-video4linux rw`), Howdy's files and Python.
   - **What it cannot reach:** no capability, no network, no system bus, no other device. The Agent's state directory, the Agent's sockets, the TPM provider's socket and the admin policy are made inaccessible in the unit, and denied again in the helper's profile, `linuxhello-face-helper`. The helper refuses to run unless that profile enforces it, and so does the unit.
   - **Why the profile can be entered now:** systemd starts the helper directly, so the "no new privileges" boundary that stopped Howdy from entering a profile of its own under the Agent is not in the way.
5. **It runs as root, with no capability.** Howdy keeps its face models readable by root only, and the owner of a file needs no capability to read it. The empty capability set, the profile, which also denies `/etc/shadow` and home directories, and `ProtectSystem=strict` take away everything else root could do. A dedicated user would need the models to be readable by a group, which is a packaging change of Howdy's.
6. **The Agent loses what Howdy needed.** The Agent's profile no longer allows Python, Howdy's files or the camera. The Agent starts no program at all. The three memory-placement system calls that Howdy's libraries need move from the Agent's unit to the helper's.
7. **What is tested.**
   - **Done:** the helper's own tests against stand-ins for Howdy; the Agent's tests against a stand-in helper; and the `confinement` CI job on a real systemd with a stand-in for Howdy. That job checks where Howdy runs and that it cannot reach the Agent's state, its sockets, the bus, the network or `/etc/shadow`.
   - **Not yet done:** a run with a real camera and Howdy (linux-hello#273).
8. **Tests the code names:**
   - `only_an_account_name_is_accepted`, `a_name_that_is_not_one_runs_nothing_and_gets_no_answer`, `when_the_agent_hangs_up_howdy_is_ended_at_once`, `howdy_is_asked_about_the_name_sent_and_nothing_else`;
   - `the_agent_starts_no_program_and_reaches_howdy_only_through_the_face_helper`, `cancelling_hangs_up_on_the_helper_at_once`;
   - in the `confinement` job: `howdy_runs_in_the_face_unit_under_the_helpers_profile` and `howdy_cannot_reach_the_agents_state_its_sockets_the_bus_or_the_network`.

The fingerprint path does not change: fprintd is a service of its own already, reached over the bus.

### Amendment 2026-12-02 (accepted): the face helper records and deletes face models in a second service

The settings page lets a person record their face, test it and delete it, without running `howdy add` themselves ([ADR-0027](0027-settings-page-calls.md), point 3, which decides the four Agent calls `HasFace`, `EnrolFace`, `TestFace` and `DeleteFace`). Recording and deleting write Howdy's face models, the files in `/lib/security/howdy/models/` that say what each user's face looks like. Only root may write them, so the Agent needs the [face helper](../arc42/12-glossary.md#face-helper) for this as well. This amendment, decided on the maintainer's standing approval of the lead's recommendations, says how. It answers [linux-hello#315](https://github.com/LinuxHello/linux-hello/issues/315) for the helper; the Agent's calls follow in a second change.

In plain words: the service that checks a face at sign-in looks at camera pictures that nobody has vetted. If it could also write face models, code reached through a crafted picture could add the attacker's face to another user's model and later sign in as them. So the helper gets a second service, used only for recording and deleting, and only that service may write the models. The Agent asks it only after the person typed their PIN (ADR-0027).

1. **Two roles, chosen by the unit.** The helper runs in one of two roles. Its unit passes the role as the only argument, and the Agent's request cannot change it.
   - **check**, as before: socket `/run/linuxhello-face/face.sock`, unit `linuxhello-face@.service`, profile `linuxhello-face-helper`, at most four at once. It answers `check <name>` (one face check, Howdy's exit code) and `has <name>` (0 when the user has a face model, 1 when not). Its unit and profile may read the models and write nothing; the profile denies writing them explicitly.
   - **enrol**, new: socket `/run/linuxhello-face/enrol.sock` (`linuxhello-face-enrol.socket`), unit `linuxhello-face-enrol@.service`, profile `linuxhello-face-enrol`, one at a time because the camera has one owner. It answers `add <name>` (record a model) and `clear <name>` (delete all of the user's models). The unit and the profile are the check role's, with one difference each: `ReadWritePaths=` and a profile rule for the model folder. A unit test compares the two profiles rule by rule, so a rule added to one and not the other fails.
   Both sockets are owned by root and the Agent's group, mode 0660.
2. **The exchange changes from a name to a line.** The Agent sends a verb, one space, the account name and a newline, at most 38 bytes. The name rule is unchanged. A verb of the other role, an unknown verb, or anything else is refused without an answer, and nothing is run. Hanging up still ends Howdy at once.
3. **Recording runs Howdy's own command.** `add` runs `/usr/bin/python3 -E -s /lib/security/howdy/cli.py add -y -U <name>`: Howdy's `howdy add`, without a question (`-y`), for the named account, with `SUDO_USER` set to that name because Howdy's program refuses to run without it. Howdy ends `howdy add` with exit status 1 for every failure and says why only in text, so the helper reads the end of what it printed, as Howdy 2.6.1 words it ([spike 0008](../spikes/0008-howdy-interface.md)):

   | Answer | Meaning | Howdy's text |
   | :-- | :-- | :-- |
   | 0 | a model was recorded | exit status 0 |
   | 20 | no face, or more than one | "No face detected", "Multiple faces detected" |
   | 21 | the camera saw only dark or black pictures | "too dark", "black frames" |
   | 2 | Howdy recorded nothing for another reason | any other failure |
   | 255 | Howdy is not installed, could not run, ran past 60 seconds, or was ended by a signal | — |

   This text is a contract with Howdy's version: a test pins the wording, and a new Howdy must be checked against it.
4. **Deleting and asking need no Howdy program.** `clear` removes the user's model file, `<name>.dat`, as `howdy clear` does; a user without one is done too. `has` is true when that file exists and is not empty; Howdy deletes the file when its last model is removed. Both answer 255 when Howdy is not installed.
5. **The model folder.** Howdy makes `models/` on its first recording, which `ProtectSystem=strict` would stop. The recording unit therefore makes the folder outside its sandbox before the helper starts, without `-p`, so that it is made only where Howdy is installed.
6. **What is tested.** The helper's unit tests run stand-ins for Howdy for every answer above and every refusal; the profile and unit tests check both roles. The `confinement` CI job, on a real systemd, checks that the check role cannot write a model, that a recording runs in the recording unit under its profile and writes only the named user's model, that `has` and `clear` work through the sockets, and that each socket refuses the other's verbs. Not yet tested: a real camera and Howdy (linux-hello#273).

The test names: `a_verb_of_the_other_role_is_refused`, `the_check_profile_writes_no_face_model`, `the_recording_profile_is_the_check_profile_plus_writing_the_models`, `only_the_recording_unit_may_write_the_face_models`, `a_recording_without_a_face_says_so`, `a_recording_in_the_dark_says_so`, `clearing_deletes_only_that_users_models`, `has_says_whether_the_user_has_a_model_file`; in the `confinement` job `the_face_check_cannot_write_a_face_model` and `a_recording_runs_in_the_recording_unit_and_writes_the_users_model`.

## Consequences

**Easier:** the code in the host process is small enough to review as a whole; a login never depends on an async runtime inside `sudo`.

**Harder:**

- Every login depends on the Agent being there, so its availability is a security and stability property in its own right (issue 145: activation, ordering, restart).
- With Linux Hello down, the account password alone satisfies a context that policy sets to two factors. This is the price of never locking the user out; the audit log records the fall-through ([issue 132](https://github.com/LinuxHello/linux-hello/issues/132)).
- The lock screen runs fingerprint and smartcard as separate PAM services in parallel with the password on Plasma ([spike 0007](../spikes/0007-pam-dbus-method-state.md)); how `pam_linuxhello` sits beside them is left to the prompt-host decision of [ADR-0016](0016-prompt-hosts.md).
- `workspace.dsl` and arc42 sections 5 and 8 change: the orchestrator is an Agent component, and the PAM module has no parallel methods of its own.
- The Agent depends on logind for face and fingerprint in the `sudo` and `session` contexts (amendment of 2026-11-23): without it, or on a machine that is not run by systemd, those two contexts offer the PIN only. Its bus policy and profile gain one narrow rule for `org.freedesktop.login1`.

**Follow-up:** briefs for the thin client with its deadlines, the Agent-side orchestrator, the shipped PAM snippets with `pam_unix` after the module, VM runs in the four contexts (login, unlock, `sudo`, console), and the model and arc42 changes.
