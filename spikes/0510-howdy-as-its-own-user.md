---
type: spike
subject: Can Howdy's face matcher run as a user of its own instead of root, without changing what Howdy reads and writes?
artifact: spike
status: answered
owner: "@atterdag"
concepts: [face-helper, howdy, systemd, file-permissions, confinement]
tags: [spike, face, security]
sources: ["../adr/0023-pam-module-and-login-failure.md", "0008-howdy-interface.md", "https://github.com/LinuxHello/linux-hello/issues/510", "https://github.com/LinuxHello/linux-hello/issues/273", "https://github.com/boltgolt/howdy/tree/v3.0.2", "https://www.freedesktop.org/software/systemd/man/latest/systemd.exec.html"]
date: 2026-12-07
issue: https://github.com/LinuxHello/linux-hello/issues/510
---

# Spike 0510: Howdy's face matcher as a user of its own

This note is about the account that face recognition runs under when someone signs in with their face. Today that account is root, the all-powerful administrator account of Linux, with every special power taken away. The note tests whether it can run as an ordinary account of its own instead, and how. After reading it you know which of the ways proposed on the issue works and which do not, what was measured in a test machine, and what the project should change.

## Question

Linux Hello uses [Howdy](../arc42/12-glossary.md#howdy), an existing Linux program, to recognise a face. For every face check, a small program of Linux Hello's, the [face helper](../arc42/12-glossary.md#face-helper), starts Howdy's script `compare.py`. That script is a Python program built on two large image libraries, dlib and OpenCV. It reads pictures from the camera before anyone has signed in. A flaw in those libraries, reached through a crafted picture, could let an attacker run code inside the face check (threat T23 in linux-hello's `docs/security/threat-model.md`).

The face check runs in a [systemd service](../arc42/12-glossary.md#systemd-systemd-service) of its own, `linuxhello-face@.service`, under an [AppArmor](../arc42/12-glossary.md#apparmor) profile of its own ([ADR-0023](../adr/0023-pam-module-and-login-failure.md), amendment of 2026-12-01). AppArmor is a part of the Linux kernel that limits which files a program may open. The service runs as root with no capabilities, the special powers that let root override file permissions or change the system. It runs as root for one reason: each user's face model, the file that says what their face looks like, is readable by root only, and the owner of a file needs no special power to read it.

Root still owns most files on the system. If the AppArmor profile forgot a root-only file, code running in the face check could read it, and could write any file root owns that the profile and the service's read-only view of the system both missed. An ordinary account would add the normal Linux file permissions as a second wall behind the profile.

The question: **can Howdy's `compare.py` run as an account other than root and still match a face, without changing Howdy's code?** The issue proposed three ways:

1. **systemd credentials.** A [systemd credential](../arc42/12-glossary.md#systemd-credential) is a file that systemd, running as root, copies into a private folder of one service when the service starts, readable by that service's account only. The face check would get the user's face model this way.
2. **A group of Howdy's own.** Ask the Howdy project to make its model folder readable by a group, and add the face check's account to it.
3. **Keep root with no capabilities**, and write down why.

The spike found a fourth way that needs no change to Howdy, and tested it too.

## Time box

One working day, in the test VM. It took half of one.

## Method

**Where it ran.** The Ubuntu 26.04 test VM of the maintainer's workstation repository (4 processors, kernel 7.0.0, systemd 259), with Howdy 3.0.2 from the Howdy project's release page, and the loopback camera that linux-hello#273 set up: the kernel module `v4l2loopback` plays a camera that shows one still picture of a face, in greyscale like an infrared camera. `make vm-test-face` installed Howdy, the Agent (Linux Hello's system service), the face helper, their services and profiles, and ran the eight checks of `scripts/ci/face-real.sh`. All eight passed before the spike changed anything. The picture was copied into the VM for each run and deleted there afterwards, together with the face model recorded from it.

**What was read.** Howdy 3.0.2's `paths.py`, `paths_factory.py` and `compare.py`, to see where Howdy looks for its files.

**What was run.** A script (in the maintainer's workstation scratch area, not committed; tested) that records a face model through the face helper's recording socket and then runs `compare.py` for that user in several ways:

- Runs A to D start `compare.py` directly, as a temporary systemd service (`systemd-run`) with the face service's main restrictions: no capabilities, a read-only system, no network, only the camera device. Each run is traced with `strace -f -e trace=openat`, which lists every file the program opens and whether the kernel refused it.
- Runs E to G and the final run go through the whole chain: a sign-in request to the Agent (`Authenticate` on its bus interface), the face socket, the face helper under its real AppArmor profile, and Howdy. Each changes the installed face service with a systemd drop-in file, a small file that overrides some settings of a service without editing it.

After the runs the drop-ins, the account and the group were removed, the model folder's permissions were set back, and the VM was stopped.

## Evidence

**Howdy 3 reads its files from fixed paths.** `paths.py` sets the folders as constants: settings in `/etc/howdy/config.ini`, face models in `/etc/howdy/models/<account>.dat`, dlib's data in `/etc/howdy/dlib-data`. Nothing (no setting, environment variable or argument) points Howdy elsewhere. As installed, the folders and `config.ini` are readable by everyone, dlib's data too, and the camera device belongs to the group `video`. Only the face model is closed. Howdy itself sets no permissions on it: `howdy add` makes the model folder when it first records, and writes the model with the *umask* of whoever runs it (the setting that takes permissions away from every new file). Linux Hello's recording service has a umask of 0077, so its models are root-only (0600). The package does not ship the model folder (`dpkg-deb -c` lists `/etc/howdy/` but no `models/`), so a package upgrade does not reset it.

**The runs of 2026-12-07.**

| Run | How `compare.py` ran | Result |
| :-- | :-- | :-- |
| A | Root with no capabilities, as today | Match (exit code 0). It opened the camera, `config.ini`, the user's model and two of dlib's data files, and nothing else of Howdy's |
| B | A *dynamic user* (`DynamicUser=yes`: an account systemd makes up while the service runs and deletes afterwards), in the group `video` | Refused: opening `/etc/howdy/models/lh.dat` failed with "permission denied", and Howdy stopped with a Python error |
| C | Option 1: the same dynamic user, the model loaded as a systemd credential and mounted read-only over Howdy's model path (`LoadCredential=`, `TemporaryFileSystem=`, `BindReadOnlyPaths=`) | Match. The same files opened as in A |
| D | Option 4: the model folder and the model given to a new group, readable by it (folder 0750, model 0640), and the dynamic user in that group | Match. The same files opened as in A |
| E | The whole chain, the face service as a dynamic user in that group | Match, 0.81 s from the sign-in request to the answer. One earlier attempt answered "no face model" from the same starting state; it did not happen again, and its cause was not found |
| F | A new recording through the recording service as it is, with its umask of 0077 | The model was written 0600 even in the group's folder, and the next face check failed |
| G | The same with the recording service's umask set to 0027 | Model written 0640 with the group; three face checks matched in 0.81, 0.86 and 0.86 s |

**Option 1 does not fit the face service.** Run C shows Howdy can read a model that systemd copied, but two things stand in the way of using it:

- systemd reads credentials when the service starts. The face service is started for each connection from the Agent, before the helper has read which account to check, so the service cannot know which user's model to load.
- systemd can load a whole folder instead (`LoadCredential=models:/etc/howdy/models`), but it then renames every file with the credential's name in front: `lh.dat` became `models_lh.dat`. Howdy only looks for `/etc/howdy/models/lh.dat`. Making the names fit would need a writable folder in the service and links made by the helper, which is more code and gives the service the same set of models as a group would.

**A dynamic user is worse than a fixed one here.** In run E, the AppArmor profile of the face helper denied reading `/run/systemd/userdb/` 10 times. That is where the C library looks up an account that systemd made up. It did not stop the match, but the check `the_real_howdy_runs_without_an_apparmor_denial` would fail on it. The made-up account also takes the service's name, `linuxhello-face`, so no group may have that name. The cause of the one unexplained "no face model" was not found either.

**The final run: a fixed account and a group of Linux Hello's, with every check.** A system account `linuxhello-face`, with a group of the same name, was created in the VM. A drop-in for the face service set:

```ini
[Service]
User=linuxhello-face
Group=linuxhello-face
SupplementaryGroups=video
ExecStartPre=+/bin/sh -c 'mkdir -p -m 0750 /etc/howdy/models && chgrp linuxhello-face /etc/howdy/models && chmod 0750 /etc/howdy/models && find /etc/howdy/models -maxdepth 1 -type f -name "*.dat" -exec chgrp linuxhello-face {} + -exec chmod 0640 {} +'
```

The `+` in front of `ExecStartPre` makes systemd run that one command as root and outside the service's restrictions, before the helper starts. It gives the model folder and every model in it to the group, readable and not writable, so a model written by the recording service, or by `howdy add` run by hand, works from the next check on. The recording service was not changed.

`make vm-test-face` with this drop-in in place:

```text
howdy 3.0.2, kernel 7.0.0-44-generic
PASS the_loopback_camera_offers_only_greyscale
PASS howdy_itself_sees_the_face
PASS a_face_model_is_recorded_through_the_enrol_socket
     the model is in: /etc/howdy/models; the helper's has: 0
PASS a_recorded_face_is_a_success_with_the_real_howdy
PASS a_matching_face_is_answered_within_two_seconds_of_the_request
     Authenticate to success 1.11 / 0.81 / 0.86 s (budget 2 s)
PASS a_picture_without_a_face_is_a_failure_with_a_reason
PASS a_colour_only_camera_is_refused_with_the_real_howdy
PASS the_real_howdy_runs_without_an_apparmor_denial

All checks passed.
```

The journal confirms the account: every answer of the face helper in that run was logged by user id 999, `linuxhello-face` (five matches, one "not recognised", one "not infrared"). The model folder was left as `drwxr-x--- root:linuxhello-face`. No AppArmor denial of a Linux Hello profile was logged during the run. The times are the same as with root (1.07, 0.76 and 0.86 s in the run before the spike), so the step that fixes the permissions costs nothing measurable.

**What was not tested.** A real camera; Howdy 2.6, which keeps its models in `/lib/security/howdy/models`; the `confinement` CI job, which runs the face service on a real systemd with a stand-in for Howdy.

## Answer

**Yes, with option 4, not with option 1.** Howdy 3.0.2's face check matches a face as an ordinary account, `linuxhello-face`, through the whole chain and with every check of the real-Howdy test passing, when Linux Hello gives Howdy's model folder and models to a group of its own. Howdy's code is not changed. Option 1, systemd credentials, cannot work with the face service, because the service starts before it knows whose model to load and systemd renames the files of a loaded folder. Option 2, a change in Howdy, is not needed. Option 3, root with no capabilities, is what stays if the maintainer declines the change.

What option 4 gives: if code got into the face check, normal file permissions would stop it from reading root-only files such as `/etc/shadow` and from writing any file root owns, even where the AppArmor profile has a gap. What it does not change: the face check can still read every user's face model, as it can today, because it learns whose face to check only after it starts.

What this changes:

- An amendment to [ADR-0023](../adr/0023-pam-module-and-login-failure.md) is proposed, in the same pull request as this note: the face check runs as the system account `linuxhello-face`. Accepting it is the maintainer's decision, because an account name is a name of the project.
- An implementation issue in linux-hello: the account in `linuxhello.sysusers`, the face service's settings above, unit tests of the service file, a check in the `confinement` CI job that the face check cannot read a root-only file, a check in `face-real.sh` that Howdy runs as that account, and the threat model's T23 row.

In one sentence: Howdy's face check can run as an account of Linux Hello's own today, if Linux Hello makes Howdy's model folder readable by that account's group before each check, which needs no change to Howdy.
