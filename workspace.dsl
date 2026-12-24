/*
 * Linux Hello — C4 workspace (System Context, Container, Component)
 * Source notes: docs/architecture/ (Arc42 sections, README.md)
 * Status: draft, UNTESTED — validate with the Structurizr CLI before use.
 * Date: 2026-12-23 (compared with the code: who opens the TPM, and the services that are deployed; LinuxHello/linux-hello#727)
 */
workspace "Linux Hello" "Biometric- and PIN-gated passkeys and secrets for the Linux desktop" {

    model {
        user = person "Desktop user" "Signs in to the session, websites and apps; enrols methods"
        admin = person "Administrator" "Authorises a trust-chain reset"

        linuxHello = softwareSystem "Linux Hello" "PIN-rooted, biometric-unlocked credential layer integrating upstream Linux components" {

            agent = container "Linux Hello Agent" "Unlock state, auth state, routing policy, PIN, enrolment and reset orchestration" "Rust daemon, systemd system service, D-Bus on the system bus (ADR-0014)" {
                dbusApi = component "D-Bus API" "io.github.LinuxHello.Agent1 on the system bus; verifies peer credentials of every caller, keeps state per uid and sends it by method reply or unicast signal, never a broadcast that names a user or a method (ADR-0014)" "zbus"
                unlockState = component "Unlock State Manager" "Session unlock, expiry and re-prompt rules; state proven by TPM policy sessions, not flags" "Rust"
                authState = component "Auth State Publisher" "Signals MethodsAvailable, ActiveMethod, State, Result per prompt (UX1-UX4) and Closed when a prompt closes" "zbus signals"
                policyEngine = component "Routing Policy Engine" "Merges default, user and admin layers; answers allowed methods per context, provider and prompt level per relying party, PIN rules; fails closed on unparseable policy" "Rust"
                pinManager = component "PIN Manager" "Change PIN in place, PIN rules, lockout status (UX7b)" "Rust"
                enrolment = component "Enrolment Orchestrator" "First-run PIN, root key creation, second-credential prompts (UX8)" "Rust"
                methodOrch = component "Method Orchestrator" "Runs face, fingerprint and PIN in parallel for a prompt the PAM module opened; first success wins; cancels the rest (UX3); runs fingerprint and Howdy itself (ADR-0023)" "Rust, async"
                pinSocket = component "PIN Socket" "Dedicated unix stream socket of the Agent in a directory only the Agent's user can change; reads the caller's uid and pid with SO_PEERCRED and accepts the PIN only for the subject user the control call on the bus named; carries the PIN and nothing else, never as a D-Bus message body (ADR-0021)" "Rust, unix socket"
                pinVerifier = component "PIN Verifier" "Stretches the PIN (per-user salt, slow key derivation) and offers the result to the TPM through the TPM Credential Provider, never the PIN itself; sets and changes PINs the same way; the Agent's per-user counter throttles before the TPM's anti-hammering applies; every PIN buffer is zeroized (ADR-0021)" "Rust"
                faceClient = component "Face Client" "Requests a face match from Howdy" "Rust"
                fingerClient = component "Fingerprint Client" "Requests a verify from fprintd" "zbus"
                resetCoord = component "Reset Coordinator" "Destructive reset per ADR-0003 (LH-1)" "Rust"
                credStore = component "Credential Index" "Resident (discoverable) credentials, one credentials.toml per user next to the PIN record, owned by the Agent, mode 0600: handle (the credential ID of a resident key) to relying party, user entity, provider and TPM-wrapped key blobs; answers a get with no allow list; no private key material (spike 0120)" "Rust"
                auditLog = component "Audit Logger" "Structured journald events for every unlock, sign, PIN change and reset" "Rust"
            }

            pamModule = container "pam_linuxhello" "Thin synchronous PAM client of the Agent: opens the prompt, waits with a hard deadline and maps the answer to a PAM code (ADR-0023)" "Rust cdylib, Linux-PAM" {
                pamEntry = component "PAM Entry Points" "pam_sm_authenticate and pam_sm_open_session" "Rust FFI"
                agentClient = component "Agent Client" "Opens the prompt and hands the conversation to the Agent's orchestrator over the system bus; connects within 250 ms and waits within the policy deadline; sends the PIN to the Agent's PIN socket, never as a D-Bus message; returns PAM_AUTHINFO_UNAVAIL when Linux Hello is unavailable and never PAM_SUCCESS for that case (P-20); starts no thread, executor or subprocess in the host process (ADR-0023)" "Rust, synchronous; its own D-Bus codec, no zbus (ADR-0023, amendment 2026-11-21)"
            }

            faceHelper = container "Face Helper" "Runs Howdy for the Agent, one request per connection, and answers with one byte: from one socket a face check or whether a model exists, writing nothing; from a second socket the recording or deletion of face models, the only unit that may write them; started by systemd from sockets only the Agent's group may use, in units and AppArmor profiles of its own with the camera and nothing of the Agent's (ADR-0023, amendments 2026-12-01, 2026-12-02 and 2026-12-04)" "Rust, socket-activated systemd unit" {
                faceCamera = component "Camera Format Query" "Asks the camera Howdy uses for its picture formats with one ioctl, so that face_requires_ir can refuse a camera with no greyscale format; the one module of this container allowed unsafe code (invariant 4)" "Rust, V4L2"
            }
            tpmProvider = container "TPM Credential Provider" "Device-bound passkeys under the per-user TPM root key" "Rust daemon" {
                tpmProviderApi = component "Provider Interface" "Credential operations the Agent calls for a request it allowed; knows nothing about uhid, so another front end can replace the Virtual CTAP Authenticator (ADR-0005, ADR-0033)" "Rust, Unix socket"
                tpmKeys = component "TPM Key Service" "The only part that opens the TPM, in encrypted sessions. Root key as a non-primary child of a storage primary, PIN change in place (new blob, old blob deleted), child keys, policy sessions, signing (spike 0011)" "Rust, tss-esapi"
            }

            kpxcBridge = container "KeePassXC Provider Bridge" "Portable passkeys from KeePassXC" "Rust daemon" {
                kpxcProviderApi = component "Provider Interface" "Answers one request of the Agent on a connection systemd hands it: set up the file, list, create, sign, delete (ADR-0033, ADR-0035)" "Rust, Unix socket"
                kpxcDatabase = component "Passkey Database" "Reads and writes the KDBX 4 file that holds only passkeys, shared with KeePassXC, and signs with them; writes only when the file is made and when a passkey is created or deleted (ADR-0035)" "Rust, keepass"
            }

            ctapHelper = container "Virtual CTAP Authenticator" "Presents Linux Hello as a FIDO security key to browsers and apps; reads each request and passes it to the Agent as one typed call, and decides nothing itself (ADR-0005 option B, ADR-0033)" "Rust daemon, uhid (privileged helper)" {
                ctapKeyInterface = component "Key Interface" "io.github.LinuxHello.Ctap1 on the system bus: CreateKey(uid) and RemoveKey(uid), which create and remove a user's virtual security key; only the Agent's account may call them, and a uid that names no user is refused (ADR-0030)" "zbus"
                ctapTranslator = component "Request Translator" "Joins the 64-byte CTAPHID reports of a request, decodes the CBOR of authenticatorGetInfo, authenticatorMakeCredential and authenticatorGetAssertion, calls the matching Ctap member of Agent1 for the key's owner and encodes the answer; sends keep-alives while a call is pending and turns a browser's cancel into CtapCancel; answers every other command 0x01 without a call; decides nothing (ADR-0033)" "Rust"
            }

            plasma = container "Plasma Integration" "Prompts, greeter and lock-screen integration, enrolment and settings" "Rust/cxx-qt, QML, KCM" {
                authPrompt = component "Auth Prompt QML Component" "Shared method indicator and switcher; renders Agent auth state (UX1-UX5). One QML module in the system QML directory, imported by every host below (spike 0009)" "QML"
                agentLink = component "Agent Link" "The QML plugin io.github.LinuxHello.AgentLink: follows a prompt over the Agent's D-Bus interface (Ping, WatchPrompts, Subscribe, GetState and the state signals) and hands the Auth Prompt its state; Rust with cxx-qt, one bridge module allowed unsafe code (ADR-0028)" "Rust, cxx-qt"
                lockPrompt = component "Lock Screen Prompt" "Linux Hello's shared prompt in a slot of KDE's lock screen, showing the live state of every method. Needs KDE to add the slot; until then the lock screen shows only the PAM module's text. Talks only to the Agent through the shared prompt; runs no command (ADR-0016, amendment of 2026-11-21). Not built" "QML"
                promptUi = component "Prompt UI" "In-session presence, verification and credential/provider-choice dialogs, outside the calling app. Shows the relying-party id from the request and labels from the Credential Index, never client text; program linuxhello-prompt, a confined process (own AppArmor profile, not dumpable) that only the Agent starts, as linuxhello-prompt@<uid>.service (ADR-0034); a click is never a verification (spike 0120, ADR-0020)" "Rust, QML"
                greeter = component "Linux Hello Greeter" "Linux Hello's own login screen: the program linuxhello-greeter, run by greetd under cage. It shows every PAM question and line with its kind, lists the installed desktops from the session files and starts the chosen one through greetd. Talks to greetd's socket through the Greetd object of the Agent Link plugin, and to the Agent only to ask whether it runs; runs no command (ADR-0016, amendment of 2026-11-21; ADR-0028, amendment of 2026-11-22)" "QML, Rust"
                kcm = component "Linux Hello Settings Module" "Own settings page next to Users in System Settings (kcm_users has no extension point, spike 0010): methods, policy (UX7a)" "KCM, QML"
                faceEnrol = component "Face Enrolment Module" "Capture, recognition test and delete through Howdy; status text and the test result, no live preview in 1.0 (ADR-0015; UX6a deferred)" "QML, Rust"
                pinSettings = component "PIN Settings" "Change PIN, rules, lockout status, forgot-PIN link (UX7b)" "QML"
                wizard = component "Enrolment Wizard" "First run: PIN, then optional fingerprint and face (UX8); program linuxhello-setup, opened once at the first login of a person without a PIN (ADR-0028)" "Rust, QML"
                usersKcmPatch = component "Users Page Entries" "Optional, not planned: Face and PIN entries beside fingerprint need an upstream change to kcm_users in plasma-workspace (spike 0010)" "QML patch"
            }

            cli = container "linuxhello-ctl" "Enrol, change PIN, reset, inspect" "Rust CLI" {
                cliCommands = component "Command Parser" "enrol, pin change, reset, policy show" "clap"
                cliAgentClient = component "Agent Client" "Calls the Agent D-Bus API" "zbus"
            }

            policyStore = container "User Policy" "User layer, kept by the Agent" "TOML" "Data"
            adminPolicyStore = container "Admin Policy" "Admin layer: /etc/linuxhello/policy.d/*.toml, root-owned; locked keys win" "TOML" "Data"

            secProfiles = container "Security Profiles" "Confinement and detection shipped with Linux Hello" "AppArmor, Tetragon, alert rules" {
                aaProfiles = component "AppArmor Profiles" "One enforce profile per daemon and CLI; units refuse to start unconfined" "AppArmor"
                tetraPolicies = component "Tetragon TracingPolicies" "Optional: TPM access, policy and PAM writes, ptrace, network Sigkill" "Tetragon YAML"
                alertRules = component "Alert Rules" "Alerts on Tetragon events and audit log entries" "LogQL"
            }
        }

        uhid = softwareSystem "Linux uhid and hidraw" "Kernel virtual HID device: /dev/uhid creates the FIDO device, browsers and apps reach it through hidraw" "External"
        keepassxc = softwareSystem "KeePassXC" "Password manager holding portable passkeys (GPL)" "External"
        fprintd = softwareSystem "fprintd" "Fingerprint daemon (GPL)" "External"
        howdy = softwareSystem "Howdy" "IR face recognition (MIT). Match as a subprocess (exit status); enrol and test as a root CLI; no library, D-Bus API, preview or detection results (spike 0008)" "External"
        linuxPam = softwareSystem "Linux-PAM" "Pluggable authentication framework" "External"
        polkit = softwareSystem "polkit" "Decides whether a program may do a privileged action, and has the person type their password when the action asks for it" "External"
        tpm = softwareSystem "TPM 2.0" "Kernel resource manager /dev/tpmrm0" "External"
        camera = softwareSystem "Camera" "UVC camera with RGB and IR as separate V4L2 nodes; Howdy holds the IR stream while it captures; the BRIO streams RGB and IR together only in some start orders (spike 0012)" "External"
        secretService = softwareSystem "Secret Service (KWallet)" "Token and secret storage" "External"
        greetd = softwareSystem "greetd" "Small login service: runs PAM for the person signing in and starts the chosen desktop; the screen is a separate greeter program it talks to over a socket. SDDM and the Plasma Login Manager still work with pam_linuxhello, through PAM text only (ADR-0016, amendment of 2026-11-21)" "External"
        lockScreen = softwareSystem "kscreenlocker" "Plasma lock screen; a part of the Plasma shell package from 6.8" "External"
        systemSettings = softwareSystem "KDE System Settings" "Hosts KCMs; Users page with a fixed fingerprint entry" "External"
        browsers = softwareSystem "Browsers" "Firefox, Chromium" "External"
        nativeApps = softwareSystem "Native and Electron apps" "e.g. Claude Desktop" "External"
        relyingParties = softwareSystem "Relying parties" "Websites and identity providers" "External"
        apparmor = softwareSystem "AppArmor" "Kernel LSM, mandatory access control" "External"
        tetragon = softwareSystem "Tetragon" "eBPF runtime security (optional)" "External"
        udev = softwareSystem "udev" "Creates device files and sets who may open them. Linux Hello ships two rules: /dev/uhid for the uhid helper only (spike 0121), and each virtual key's hidraw file for the one user named in its uniq field, without the uaccess tag (71-linuxhello-session-key.rules, ADR-0025)" "External"
        logind = softwareSystem "systemd-logind" "Tracks sessions and seats: which session is in front on a seat, and whether it is locked (LockedHint)" "External"
        journald = softwareSystem "systemd-journald" "System log" "External"
        logStack = softwareSystem "Log stack" "e.g. Alloy, Loki, Grafana" "External"
        mgmt = softwareSystem "Device management" "Future: delivers admin policy, as Intune does" "External"

        # People
        user -> greeter "Signs in, chooses a desktop"
        user -> lockScreen "Unlocks"
        user -> browsers "Signs in to websites"
        user -> nativeApps "Uses"
        user -> systemSettings "Manages sign-in methods"
        user -> promptUi "Confirms, switches method"
        user -> wizard "Enrols on first run"
        admin -> cliCommands "Authorises reset"

        # External to external (context only)
        browsers -> uhid "WebAuthn requests as CTAP2 to a USB security key" "hidraw"
        nativeApps -> uhid "WebAuthn requests as CTAP2 to a USB security key" "hidraw"
        nativeApps -> secretService "Stores tokens" "Secret Service API"
        browsers -> relyingParties "WebAuthn ceremonies" "HTTPS"
        uhid -> ctapHelper "Delivers CTAP2 reports" "/dev/uhid"
        greetd -> linuxPam "Authenticates via" "PAM"
        lockScreen -> linuxPam "Authenticates via the kde service, where pam_linuxhello runs every method; shows the module's text until KDE ships the slot, on Plasma 6.6 and 6.8 (ADR-0016, amendment of 2026-11-21, point 7)" "PAM"

        # KDE integration
        greetd -> greeter "Starts the greeter; passes each PAM question and line with its kind" "greetd IPC, unix socket"
        greeter -> greetd "Answers PAM questions, starts the chosen desktop" "greetd IPC, unix socket"
        greeter -> authPrompt "Embeds"
        lockScreen -> lockPrompt "Shows in a slot of its lock screen; needs a change in KDE" "QML"
        lockPrompt -> authPrompt "Embeds"
        promptUi -> authPrompt "Embeds"
        authPrompt -> agentLink "Reads the state of the prompt it shows"
        agentLink -> dbusApi "Watches for and subscribes to prompts, reads their state, over the system bus (ADR-0014, ADR-0028)" "D-Bus"
        systemSettings -> kcm "Hosts" "KCM"
        systemSettings -> usersKcmPatch "Shows entries on Users page"
        usersKcmPatch -> faceEnrol "Opens"
        usersKcmPatch -> pinSettings "Opens"
        kcm -> faceEnrol "Opens"
        kcm -> pinSettings "Opens"
        kcm -> dbusApi "Reads and writes settings" "D-Bus"
        kcm -> policyStore "Writes user policy" "TOML"
        wizard -> dbusApi "Reads whether there is a PIN and what can be recorded here, sets the first PIN, starts the recording of a finger or the face, through the Agent Link (ADR-0027, ADR-0028)" "D-Bus"
        wizard -> pinSocket "Sends the PIN the person typed, nothing else (ADR-0021)" "Unix socket, SO_PEERCRED"
        faceEnrol -> howdy "Enrol, test, delete through the Agent's face calls, which the face helper serves with howdy add and compare.py; no preview or detection results (ADR-0015; ADR-0023, amendment 2026-12-02)" "subprocess"
        howdy -> camera "Reads the IR stream while it captures" "V4L2"
        pinSettings -> dbusApi "Change PIN, lockout status" "D-Bus"
        promptUi -> dbusApi "Asks which passkey request to show, which accounts fit, which notices to show and which methods can answer it now, tells which account the person picked or that they refused, and announces the PIN it is about to send; the Agent answers only the window it started (ADR-0034)" "D-Bus: GetPasskeyRequest, GetPasskeyAccounts, ChoosePasskeyAccount, GetPasskeyNotices, GetPasskeyMethods, RefusePasskeyRequest, ExpectPasskeyPin"
        promptUi -> pinSocket "Sends the PIN the person typed for the passkey request it shows, nothing else (ADR-0021, ADR-0034)" "Unix socket, SO_PEERCRED"

        # PAM module
        linuxPam -> pamEntry "Loads module" "PAM stack"
        pamEntry -> agentClient "Authenticate"
        agentClient -> pinSocket "Sends the PIN to the Agent, nothing else (ADR-0021)" "Unix socket, SO_PEERCRED"
        pinSocket -> methodOrch "PIN for the prompt or the passkey request"
        agentClient -> dbusApi "Opens the prompt and hands over the conversation; connect limit 250 ms, PAM_AUTHINFO_UNAVAIL on any failure (ADR-0023)" "D-Bus"
        dbusApi -> methodOrch "Runs the conversation for the prompt"
        methodOrch -> pinVerifier "PIN path"
        methodOrch -> faceClient "Face path"
        methodOrch -> fingerClient "Fingerprint path"
        methodOrch -> authState "Method state and result"
        agent -> tpmProvider "Checks and changes PINs, makes and uses passkeys; sends the wrapped keys with each request" "Unix socket"
        pinVerifier -> pinManager "Stretches the PIN, reads and writes the PIN record"
        pinVerifier -> tpmProviderApi "Sets, checks and changes the PIN, opens and closes the unlock window" "Unix socket"
        faceClient -> faceHelper "Match request for one account; the answer is Howdy's exit status, one byte" "unix socket"
        faceCamera -> camera "Asks for its picture formats before Howdy starts, when only an infrared camera may count (ADR-0023, amendment 2026-12-04)" "V4L2 ioctl VIDIOC_ENUM_FMT"
        faceHelper -> howdy "Runs the compare script for the account and reads its exit status; runs howdy add to record a model and reads why it failed" "subprocess"
        fingerClient -> fprintd "Verify" "D-Bus"

        # Agent
        dbusApi -> unlockState "Unlock queries"
        dbusApi -> authState "State updates"
        dbusApi -> policyEngine "Routing queries"
        dbusApi -> pinManager "PIN requests"
        dbusApi -> enrolment "Enrol requests"
        dbusApi -> resetCoord "Reset requests"
        policyEngine -> policyStore "Reads" "TOML"
        enrolment -> tpmProviderApi "Creates the root key" "Unix socket"
        resetCoord -> pinManager "Deletes the PIN record with the wrapped root key"
        resetCoord -> credStore "Deletes the passkeys kept in the TPM"
        resetCoord -> polkit "Asks whether the caller may reset their PIN; polkit has the person type the account password, which the Agent never sees. Not asked for root (ADR-0027)" "D-Bus: CheckAuthorization"
        unlockState -> auditLog "Events"
        pinManager -> auditLog "Events"
        resetCoord -> auditLog "Events"

        # Providers
        ctapTranslator -> dbusApi "One typed call per CTAP2 command, for the key's owner; the Agent decides and answers with typed values (ADR-0033)" "D-Bus: CtapGetInfo, CtapMakeCredential, CtapGetAssertion, CtapCancel; callable only by the helper's account"
        dbusApi -> promptUi "Starts and stops the presence, verification and choice prompt through systemd, one per request (ADR-0020, ADR-0034)" "D-Bus to systemd: StartUnit, StopUnit"
        dbusApi -> tpmProviderApi "Credential operations for a request it allowed, with the wrapped keys they need (ADR-0033)" "Unix socket"
        dbusApi -> credStore "Finds a site's passkeys for a request with no allow list, and resolves the handles in an allow list (spike 0120)"
        unlockState -> logind "Follows which session is in front and whether it is locked (ADR-0025)" "D-Bus"
        unlockState -> ctapKeyInterface "Asks it to create the virtual key for the user whose session is in front and unlocked, and to remove it on lock, switch or logout (ADR-0025)" "D-Bus: CreateKey and RemoveKey, callable only by the Agent's account (ADR-0030)"
        udev -> ctapHelper "Applies Linux Hello's rules to the devices the helper creates: /dev/uhid for the helper only, each virtual key's hidraw file for its one owner (ADR-0025)" "udev rules"
        tpmProviderApi -> tpmKeys "Does the one operation a request asks for"
        tpmKeys -> tpm "Commands" "/dev/tpmrm0"
        dbusApi -> kpxcProviderApi "Credential operations for a request it allowed, with the password of the passkey file (ADR-0033, ADR-0035)" "Unix socket owned by systemd"
        kpxcProviderApi -> kpxcDatabase "Get or create passkey"
        kpxcDatabase -> keepassxc "Shares the passkey database (ADR-0035)" "KDBX 4 file"

        # Policy
        policyEngine -> adminPolicyStore "Reads; locked keys win" "TOML"
        pinManager -> policyEngine "PIN rules"
        methodOrch -> policyEngine "Allowed methods for context"
        admin -> adminPolicyStore "Writes admin policy"
        mgmt -> adminPolicyStore "Delivers admin policy (future)"

        # Confinement and monitoring
        aaProfiles -> apparmor "Loaded into (enforce)"
        apparmor -> agent "Confines"
        apparmor -> tpmProvider "Confines"
        apparmor -> faceHelper "Confines"
        apparmor -> kpxcBridge "Confines"
        apparmor -> ctapHelper "Confines"
        apparmor -> cli "Confines"
        tetraPolicies -> tetragon "Loaded into"
        tetragon -> logStack "Security events"
        auditLog -> journald "Audit events"
        journald -> logStack "Shipped by Alloy"
        alertRules -> logStack "Loaded into"

        # CLI
        cliCommands -> cliAgentClient "Invokes"
        cliAgentClient -> dbusApi "Calls" "D-Bus"

        # Deployment: the system services. The PAM module, the command line and the Plasma programs run
        # inside or beside other programs and are in section 7 of the notes, not in this view.
        workstation = deploymentEnvironment "Workstation" {
            deploymentNode "Ubuntu workstation" "Ubuntu 24.04 or 26.04 LTS with a TPM 2.0 (tested in a VM with a software TPM)" "Linux" {
                systemd = infrastructureNode "systemd" "Starts each service in a strict sandbox; refuses to start one whose AppArmor profile is not loaded in enforce mode" "systemd units"
                apparmorLsm = infrastructureNode "AppArmor" "One profile per service, in enforce mode: only the files, devices and sockets that service needs" "Kernel LSM"
                systemBus = infrastructureNode "System bus" "dbus-daemon; its policy files: any user calls the Agent's interface; only the Agent's user owns the name and sends its signals; only the Agent calls the uhid helper" "D-Bus system bus"
                tpmDevice = infrastructureNode "TPM resource manager" "/dev/tpmrm0, open to the TPM provider's unit only" "Kernel"
                uhidDevice = infrastructureNode "uhid device" "/dev/uhid, open to the uhid helper only" "Kernel"
                stateDir = infrastructureNode "State directory" "/var/lib/linuxhello, mode 0700" "Filesystem"
                adminPolicyDir = infrastructureNode "Admin policy" "/etc/linuxhello/policy.d, read-only for the Agent" "Filesystem"
                agentInstance = containerInstance agent
                tpmProviderInstance = containerInstance tpmProvider
                ctapInstance = containerInstance ctapHelper
                faceInstance = containerInstance faceHelper
                kpxcInstance = containerInstance kpxcBridge
            }
        }
        systemd -> agentInstance "Starts and sandboxes" "linuxhello-agent.service"
        systemd -> tpmProviderInstance "Starts and sandboxes" "linuxhello-tpm-provider.service"
        systemd -> ctapInstance "Starts and sandboxes" "linuxhello-ctap.service"
        systemd -> faceInstance "Starts for each request" "linuxhello-face.socket, linuxhello-face-enrol.socket"
        systemd -> kpxcInstance "Starts for a request, as the person whose file it is" "linuxhello-kpxc-bridge@<uid>.socket"
        apparmorLsm -> agentInstance "Confines (enforce)"
        apparmorLsm -> tpmProviderInstance "Confines (enforce)"
        apparmorLsm -> ctapInstance "Confines (enforce)"
        apparmorLsm -> faceInstance "Confines (enforce)"
        apparmorLsm -> kpxcInstance "Confines (enforce)"
        agentInstance -> systemBus "Owns the Agent's bus name and serves the state API" "D-Bus, unix socket"
        ctapInstance -> systemBus "Calls the Agent; owns the helper's name" "D-Bus, unix socket"
        tpmProviderInstance -> tpmDevice "Opens; no other service does" "/dev/tpmrm0"
        ctapInstance -> uhidDevice "Creates each user's virtual key" "/dev/uhid"
        agentInstance -> stateDir "Reads and writes" "Filesystem"
        agentInstance -> adminPolicyDir "Reads" "Filesystem"
    }

    views {
        systemContext linuxHello "Context" {
            include *
            autoLayout lr
        }
        deployment linuxHello "Workstation" "AgentDeployment" {
            include *
            autoLayout lr
        }
        container linuxHello "Containers" {
            include *
            autoLayout lr
        }
        component agent "Agent" {
            include *
            autoLayout lr
        }
        component faceHelper "FaceHelper" {
            include *
            autoLayout lr
        }
        component pamModule "PAM" {
            include *
            autoLayout lr
        }
        component tpmProvider "TPMProvider" {
            include *
            autoLayout lr
        }
        component kpxcBridge "KeePassXCBridge" {
            include *
            autoLayout lr
        }
        component ctapHelper "VirtualCTAP" {
            include *
            autoLayout lr
        }
        component plasma "Plasma" {
            include *
            autoLayout lr
        }
        component cli "CLI" {
            include *
            autoLayout lr
        }
        component secProfiles "SecurityProfiles" {
            include *
            autoLayout lr
        }
        // Settings for the architecture website (structurizr-site-generatr, scripts/build-site.sh).
        // Structurizr ignores them; they change no diagram.
        properties {
            // Tables as the default; AnchorLink gives every heading an id, so #anchors have a target.
            "generatr.markdown.flexmark.extensions" "Tables,AnchorLink"
            // Linux Hello branding (linux-hello-branding, applications.md): a Hello Blue header band
            // with white text and the white horizontal logo; the brand tile as favicon, in PNG
            // because the generator takes no SVG favicon. The files are in site/.
            "generatr.style.colors.primary" "#248de0"
            "generatr.style.colors.secondary" "#ffffff"
            "generatr.style.logoPath" "linuxhello-horizontal-white.svg"
            "generatr.style.faviconPath" "linuxhello-tile-32.png"
            "generatr.style.customStylesheet" "site.css"
        }
        styles {
            element "Person" {
                shape person
            }
            element "External" {
                background #999999
                color #ffffff
            }
            element "Data" {
                shape cylinder
            }
        }
    }
}
