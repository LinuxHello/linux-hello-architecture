---
type: architecture
subject: "Arc42 section 7: deployment view of Linux Hello (which services are installed, how they start and are confined, and what was tested)"
artifact: arc42-07-deployment-view
status: active
owner: "@atterdag"
concepts: [deployment, systemd, apparmor, arc42]
tags: [architecture, arc42]
sources: ["README.md", "12-glossary.md", "../workspace.dsl", "../adr/0014-agent-bus.md", "../adr/0018-user-policy-layer.md", "../adr/0021-pin-transport.md", "../adr/0030-uhid-helper-names-and-agent-link.md", "../adr/0034-prompt-ui-program.md", "../adr/0035-portable-passkeys-in-a-separate-database.md", "https://github.com/LinuxHello/linux-hello/blob/main/docs/architecture/agent-restart.md", "https://docs.arc42.org/section-7/"]
date: 2026-12-23
---

# 7. Deployment view

Part of the [Arc42 architecture documentation](README.md).

This section answers the question: where on a computer does Linux Hello run, and what keeps it safe there? [Section 5](05-building-block-view.md) lists the parts of Linux Hello; this section shows which of them run as services, which user each runs as, what each may open, and where the files are installed. Most of it is about the [Agent](12-glossary.md#agent), the central service that every other part asks. No package exists yet: a script in the code repository installs everything described here ([how to try the prototype](https://github.com/LinuxHello/linux-hello/blob/main/docs/prototype.md)). Terms that may be new to you are in the [glossary](12-glossary.md).

## 7.1 What is installed, and where

Linux Hello is several small services and not one large one, so that a fault in one of them does not reach what the others hold. [systemd](12-glossary.md#systemd-systemd-service), the program that starts and supervises Linux services, starts them. The Agent starts before the login screen appears. It runs as its own user `linuxhello`, not as root, and is reached over the [D-Bus](12-glossary.md#d-bus) system bus, the message channel that programs of every user share ([ADR-0014](../adr/0014-agent-bus.md)).

The diagram shows the services on an Ubuntu computer, with the system pieces around them: systemd, which starts them; AppArmor, which confines them; the system bus; the two device files; and the two directories the Agent uses. It is generated from [workspace.dsl](../workspace.dsl) ([how](../diagrams/README.md)).

![C4 deployment view of Linux Hello on an Ubuntu workstation: systemd starts and sandboxes the Agent, the TPM provider, the virtual security key helper, the face helper and the KeePassXC bridge, and AppArmor confines each; only the TPM provider opens the TPM, only the helper opens /dev/uhid, and only the Agent uses the state directory and reads the admin policy](../diagrams/AgentDeployment.svg)

Notice that the Agent opens no device. The TPM (Trusted Platform Module, the chip that keeps the keys) is open to the TPM provider alone, so a program that took over the Agent could not send the chip a command of its own.

This table lists the services. Each has a systemd unit in `security/systemd/` and an AppArmor profile in `security/apparmor/` of the [linux-hello](https://github.com/LinuxHello/linux-hello) repository.

| Service | What it does | Runs as | When it runs | Device it may open |
| :-- | :-- | :-- | :-- | :-- |
| `linuxhello-agent` | Decides every request | `linuxhello` | From boot | None |
| `linuxhello-tpm-provider` | Does the TPM's work for the Agent | `linuxhello-tpm`, in the group `tss` | From boot | `/dev/tpmrm0`, the TPM |
| `linuxhello-ctap` | Shows browsers a virtual security key | `linuxhello-ctap` | From boot | `/dev/uhid`, with which the kernel makes the virtual key |
| `linuxhello-face@` | Checks a face with Howdy | `linuxhello-face` | For one request | The camera |
| `linuxhello-face-enrol@` | Records or deletes a face model | root, because only root may write Howdy's models | For one request | The camera |
| `linuxhello-kpxc-bridge@` | Uses the file of passkeys that can be copied | The person whose file it is | For one request | None |
| `linuxhello-prompt@` | The window that asks a person to confirm a passkey | The person it asks | For one request | None |

The names that end in `@` are templates: systemd starts a fresh copy of the service each time one is needed. The window is a Plasma program and not in the diagram.

Four more parts are not services. The PAM module `pam_linuxhello.so` is loaded by the program that signs a person in, such as `sudo`. `linuxhello-ctl` is a command a person types. The settings page runs inside KDE's System Settings. The login screen, `linuxhello-greeter`, is started by the login service greetd. `linuxhello-ctl` and the login screen have no AppArmor profile yet.

The next table lists the files that installing the Agent puts on the computer. The paths are the ones each file names in its header. The other services follow the same pattern.

| File | What it is for | Source in `linux-hello` | Installed at |
| :-- | :-- | :-- | :-- |
| The Agent program | The service itself | `crates/linuxhello-agent` | `/usr/libexec/linuxhello/linuxhello-agent` |
| systemd unit | Tells systemd how to start, restrict and restart the Agent | `security/systemd/linuxhello-agent.service` | `/usr/lib/systemd/system/linuxhello-agent.service` |
| Users and groups | Creates the users of all services. Only `linuxhello-tpm` is in the group `tss`, which may use the TPM | `security/systemd/linuxhello.sysusers` | `/usr/lib/sysusers.d/linuxhello.conf` |
| Bus policy | Tells the bus daemon who may own the Agent's name and who may call it | `security/dbus/io.github.LinuxHello.Agent1.conf` | `/usr/share/dbus-1/system.d/io.github.LinuxHello.Agent1.conf` |
| Bus activation file | Lets a call to a stopped Agent start it, by naming its systemd unit | `security/dbus/io.github.LinuxHello.Agent1.service` | `/usr/share/dbus-1/system-services/io.github.LinuxHello.Agent1.service` |
| AppArmor profile `linuxhello-agent` | Lists the files, devices and sockets the Agent may use; the kernel refuses the rest | `security/apparmor/linuxhello-agent` | `/etc/apparmor.d/linuxhello-agent` |
| polkit rules | Let the Agent use the fingerprint sensor for another user and start the passkey window and the bridge | `security/polkit/` | `/etc/polkit-1/rules.d/` |
| State directory | Holds the users' wrapped root keys, their policy layers and their lists of passkeys | created by systemd from the unit | `/var/lib/linuxhello`, readable only by `linuxhello` (mode 0700) |
| Admin policy | The administrator's rules | written by the administrator | `/etc/linuxhello/policy.d/`, read-only for the Agent |

## 7.2 How the Agent starts, and what stops it

**It refuses to run unconfined.** [AppArmor](12-glossary.md#apparmor) is the kernel feature that limits a program to what its profile lists. Before the Agent starts, the unit checks that the profile `linuxhello-agent` is loaded in enforce mode, in which AppArmor blocks what the profile does not allow. If the profile is missing, or only logs violations instead of blocking them, the Agent does not start. The units of the other services do the same check. This is Linux Hello's rule to [fail closed](12-glossary.md#fail-closed): it is better for the Agent to be absent, in which case the account password still works, than to run without its limits.

**It runs in a tight sandbox.** The unit gives the Agent no special privilege of root (no *capability*), no network except the local socket of the system bus, no access to home directories, a read-only view of the system, and no device: the Agent does not open the TPM, it asks the TPM provider (below). It never writes a core dump, because a dump of a process that holds a PIN would write the PIN to disk. systemd rates this sandbox at 0.5 on its exposure scale from 0 (fully closed) to 10, which it calls "SAFE". [Section 8](08-crosscutting-concepts.md#security-hardening) lists the threats this answers.

**Two independent layers decide who may talk to it.** The bus policy says that only the user `linuxhello` may own the Agent's name and send its signals, that any user may call its methods, and that nobody may read its properties. AppArmor separately limits what the Agent itself may do. A mistake in one layer is caught by the other.

**It starts on demand and comes back after a failure.** The Agent starts at boot, before the login screen. If it is stopped anyway, the first call to it starts it again, through the bus activation file. If it crashes, systemd restarts it after one second. If it hangs, a [watchdog](12-glossary.md#watchdog) notices: the Agent tells systemd that it is alive only after it has answered a call to itself over the bus, and if 30 seconds pass without that message, systemd restarts it. A restart loses every open sign-in attempt and every subscription, so every client follows one rule for what to do when that happens ([what a client does when the Agent restarts](https://github.com/LinuxHello/linux-hello/blob/main/docs/architecture/agent-restart.md)).

### The PIN socket and the TPM provider

[ADR-0021](../adr/0021-pin-transport.md) gives the Agent a second way in: a local socket that carries the PIN and nothing else, so that the PIN never passes through the bus daemon. The Agent creates it as `/run/linuxhello/pin.sock`, in a directory that only the user `linuxhello` can change, and the AppArmor profile has a rule for it. A program announces the PIN over the bus with `ExpectPin` and then sends it on the socket; the Agent asks the kernel who is at the other end and accepts one PIN from exactly that program. The bus and this socket are the Agent's only two ways in.

The Agent has no TPM library of its own. A second, small program, the **TPM provider**, talks to the chip and nothing else. It runs as its own user (`linuxhello-tpm`) under its own AppArmor profile, which allows the TPM device and one socket, `/run/linuxhello-tpm/tpm.sock`, and denies the bus, the network and the Agent's files. Only the Agent's user may connect to that socket. The Agent sends it a stretched PIN, never the PIN, and the provider speaks to the TPM in an encrypted session.

Both programs were installed in a virtual machine the way a package would and tested together: a user set a PIN with `linuxhello-ctl pin set`, changed it, and the TPM accepted only the new one. That test used a software TPM. The provider links system libraries, so it is built for each Ubuntu release.

## 7.3 What has been tested

A script installed the files above in a virtual machine and exercised the Agent on a real system bus with real users, on **Ubuntu 24.04** (kernel 6.8) and **Ubuntu 26.04** (kernel 7.0, AppArmor 5, systemd 259). On 2026-12-23 it made 74 checks, and all passed on both versions. They show, among other things, that:

- the unit starts only with the profile enforcing, and refuses otherwise;
- the Agent owns its name and runs confined;
- any user reaches its methods, and nobody reads its properties;
- another user is refused on a sign-in attempt it did not open, and cannot take the Agent's name;
- a subscriber hears the Agent's signal, while a bystander and two forgers achieve nothing;
- the profile blocks what it does not allow, and blocks nothing the Agent needs.

Other checks show that a call to a stopped Agent starts it, that a killed Agent is back within two seconds, and that Howdy runs in a unit and a profile of its own, away from the Agent's files. The script, `scripts/ci/confinement.sh`, is in the code repository and also runs in continuous integration, on Ubuntu 24.04, for every change to these files. It is not yet one of the checks a pull request must pass; [linux-hello#149](https://github.com/LinuxHello/linux-hello/issues/149) keeps that question open.

The TPM provider, the virtual security key, the passkey window and the KeePassXC bridge were tested together, on both versions. On 2026-12-23 the installer set them up in a virtual machine with a Plasma desktop. A program that sends what a browser sends then made passkeys and signed with them, in the TPM and in a file that can be copied, and no AppArmor profile blocked anything that was needed ([linux-hello#725](https://github.com/LinuxHello/linux-hello/pull/725)).

The first runs found two defects that no unit test could have found. First, systemd runs the Agent in its own view of the file system, in which AppArmor sees the path of the bus socket without its leading slash and blocked the connection; the profile needs the flag `attach_disconnected` for that. Second, the bus activation file named its section `[D-Bus Service]`, which the bus daemon silently ignores; it must be `[D-BUS Service]` ([linux-hello#194](https://github.com/LinuxHello/linux-hello/issues/194)).

## 7.4 Not yet covered

- **A hardware TPM.** Only a software TPM was tried.
- **A real website.** Firefox and Chromium were tested in virtual machines, with a small website made for the test ([section 5](05-building-block-view.md#virtual-ctap-authenticator)).
- **Other distributions.** Only Ubuntu was tested. Which distributions Linux Hello supports is not decided yet, and with it whether a confinement system other than AppArmor is needed: Fedora, for example, uses SELinux.
- **Packages and updates.** `make debs` builds Debian packages for the Ubuntu release it runs on, for the services, the PAM module, the passkeys, the login screen, the setup wizard and, on Ubuntu 26.04, the System Settings page ([guide](https://github.com/LinuxHello/linux-hello/blob/main/docs/packages.md), [linux-hello#740](https://github.com/LinuxHello/linux-hello/issues/740), [linux-hello#743](https://github.com/LinuxHello/linux-hello/issues/743)). They install, upgrade and remove cleanly in test machines. Nothing is signed or published. How releases are built and proven to come from the reviewed code is decided in [ADR-0006](../adr/0006-attested-quality-gates-and-releases.md).
