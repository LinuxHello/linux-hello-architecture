---
type: spike
subject: How long does a face check with Howdy as a new process take, where does the time go, and how fast does a cancelled check let go of the camera?
artifact: spike
status: answered
owner: "@atterdag"
concepts: [face-helper, howdy, latency, cancellation, camera]
tags: [spike, face, performance]
sources: ["../adr/0015-face-capture-and-enrolment.md", "../adr/0023-pam-module-and-login-failure.md", "../arc42/10-quality-requirements.md", "0008-howdy-interface.md", "0510-howdy-as-its-own-user.md", "https://github.com/LinuxHello/linux-hello/issues/153", "https://github.com/LinuxHello/linux-hello/issues/209", "https://github.com/boltgolt/howdy/tree/v3.0.2"]
date: 2026-12-08
issue: https://github.com/LinuxHello/linux-hello/issues/153
---

# Spike 0153: face-check time and cancellation with Howdy as a new process

This note is about how long a face check takes when someone signs in with their face, and what happens when the check is stopped early. After reading it you know how long each part of one check takes in a test machine, how much processor time and memory it uses, how quickly a stopped check gives the camera back, and what the project should do about it. It also says which questions still need a laptop with an infrared camera.

## Question

Linux Hello uses [Howdy](../arc42/12-glossary.md#howdy), an existing Linux program, to recognise a face. For every face check, Linux Hello's [face helper](../arc42/12-glossary.md#face-helper) starts a new copy of Howdy's script `compare.py`. That script is a Python program. Each time, it starts Python, loads two large image libraries (OpenCV for the camera, dlib for the face), reads three dlib model files, opens the camera and compares what it sees with the user's face model. It stops at a match, or at Howdy's own timeout, 4 seconds by default, when no face matches. It cannot be told to stop; it can only be killed ([ADR-0015](../adr/0015-face-capture-and-enrolment.md), [spike 0008](0008-howdy-interface.md)).

Face and fingerprint can run at the same time, and the first to match wins. Two worries follow:

1. **Start-up time.** If starting Python and loading the libraries and models takes most of the time budget, every unlock will feel slow. The budget is L4 in [Arc42 section 10.4](../arc42/10-quality-requirements.md): 2 seconds from opening the laptop lid to the open session.
2. **Holding the camera.** If the fingerprint wins, the face check is no longer needed, but it may keep the camera open, or leave the infrared light on.

The question: **is starting a new Howdy process for every check fast enough, and does a stopped check let go of the camera at once?** The decision it feeds: keep a new process per check, or keep a matcher running between checks that is told "check user X now".

## Time box

The issue asked for hardware with an infrared camera. This run used the test VM, which has none, and took half a working day. What needs the hardware is listed under *Not covered*.

## Method

**Where it ran.** The Ubuntu 26.04 test VM of the maintainer's workstation repository (4 processors, 3.9 GiB of memory, kernel 7.0.0), with Howdy 3.0.2 from the Howdy project's release page. The VM has no camera. The kernel module `v4l2loopback` plays one: it shows a still picture in greyscale, the kind of picture an infrared camera delivers. `make vm-test-face` installed Howdy, the Agent (Linux Hello's system service), the face helper and their [systemd services](../arc42/12-glossary.md#systemd-systemd-service) and [AppArmor](../arc42/12-glossary.md#apparmor) profiles, and ran the eight checks of linux-hello's `scripts/ci/face-real.sh`. All eight passed. Then a script recorded a face model from one picture of a face through the helper's recording socket, made the measurements below, and deleted the model and the picture at the end. Howdy ran with its installed settings: timeout 4 s, certainty 3.5.

**What was measured.**

1. **Through the helper.** The time from sending `check lh ir` on the helper's socket, `/run/linuxhello-face/face.sock`, to its one-byte answer: once with an empty page cache, then three times more. The page cache is the copy of recently read files that Linux keeps in memory. Emptying it (`/proc/sys/vm/drop_caches`) makes every file come from disk again, as after a boot. "Cold" below means an empty page cache, "warm" a filled one. systemd's own count of processor time and peak memory for each check's service came from the journal.
2. **Inside one Howdy run.** `compare.py` ran under `strace`, a tool that records a program's calls to the kernel with their times. The times of four events gave the phases: the camera opened (`/dev/video9`), the first and the last dlib model file opened, the camera started streaming (`VIDIOC_STREAMON`) and delivered its first frame (`VIDIOC_DQBUF`), and the process ended. Then `compare.py` ran twice without `strace`, to see what the tracing itself costs.
3. **No face in view.** A plain grey picture, bright enough for Howdy to look, without a face: two checks through the helper.
4. **A cancelled check.** A script connected to the helper's socket, sent `check lh ir` with the grey picture showing (so Howdy would run its whole 4 s), waited 200, 700, 1500 or 3000 ms, and then closed its end, as the Agent does when it stops a method. Every 5 ms it then looked through `/proc` for a running `compare.py` and for any process with the camera open. The loopback camera's own picture source keeps the camera open all the time and was not counted.
5. **After the kills.** The face picture again, and one more check, to see that the camera still worked.

The Agent's own part, from the screen's request to the Agent's answer, was measured in the same run by `face-real.sh` (linux-hello#209).

## Evidence

**1. A face check through the helper** (answer 0 is a match; seconds from request to answer):

| Page cache | Answer | Seconds | Processor time (systemd) | Peak memory (systemd) |
| :-- | :-- | :-- | :-- | :-- |
| cold | 0 | 1.08 | 1.03 s | 601 MB |
| warm | 0 | 0.71 | 0.89 s | 86 MB |
| warm | 0 | 0.72 | 0.89 s | 86 MB |
| warm | 0 | 0.76 | 0.90 s | 86 MB |

A first run of the same script gave 1.02 s cold and 0.71 s three times warm. Through the whole chain, from the screen's request to the Agent's success, `face-real.sh` measured 1.06, 0.86 and 0.76 s in this run (the first one cold); linux-hello#209 measured 1.11, 0.81 and 0.86 s.

The processor time is higher than the wall-clock time because dlib uses more than one processor. The cold run's peak memory is most likely the files read from disk, which Linux counts against the service that read them; the warm runs, 86 MB, are closer to what the process itself holds. That reading is an assumption: the spike did not separate the two.

**2. Where the time goes in one Howdy run** (seconds from the start of `compare.py`, under `strace`):

| Page cache | Imports done, camera opened | dlib model files read | Streaming, first frame | Match, process ends |
| :-- | :-- | :-- | :-- | :-- |
| cold | 0.54 | 0.74 to 0.79 | 0.79 | 1.01 |
| warm | 0.25 | 0.45 to 0.50 | 0.50 | 0.74 |
| warm | 0.25 | 0.45 to 0.50 | 0.50 | 0.74 |

Without `strace`, the same warm run took 0.68 and 0.69 s, so the tracing adds about 0.05 s. Read together with table 1 (0.71 s through the helper), starting the helper's service adds about 0.03 s, and the Agent and the screen's request add about 0.05 to 0.15 s more.

In words, for a warm run: Python and its libraries take a quarter of a second. Howdy then opens the camera. In the next 0.20 s the trace shows only camera settings; it does not show what else happens there, but OpenCV's camera set-up is part of it. Howdy then reads the three dlib model files, 31 MB together, and the camera starts. The first frame arrives at once, because the loopback camera has its picture ready. Finding and comparing the face takes the last quarter of a second. So about two thirds of a warm check, 0.50 s, passes before the first frame; with an empty page cache it is 0.79 s.

**3. No face in view.** Both checks answered 11, no match, after 4.67 s: Howdy's 4 s timeout plus the start-up above. Each used 2.8 s of processor time and 84 MB of memory.

**4. A cancelled check** (from closing the Agent's end of the socket):

| Closed after | At that moment | Howdy gone | Camera free |
| :-- | :-- | :-- | :-- |
| 200 ms | Howdy running, camera not open yet | 0.010 s | at once |
| 700 ms | Howdy running, camera open | 0.011 s | at once |
| 1500 ms | Howdy running, camera open | 0.010 s | 0.010 s |
| 3000 ms | Howdy running, camera open | 0.010 s | 0.010 s |

No face helper service was left running. Times under 5 ms show as "at once", because the script looked every 5 ms.

The rest of the way, from a fingerprint match to the face socket being closed, is **by code reading**, at linux-hello `main` of 2026-12-08:
- When any method wins, or the prompt is cancelled or times out, the orchestrator sets the attempt's cancel flag (`crates/linuxhello-agent/src/orchestrator.rs`).
- The face method looks at that flag every 50 ms, and then closes its end of the socket (`methods/face.rs`, `POLL`).
- The helper looks every 50 ms whether the Agent is still there, and kills Howdy with `SIGKILL` when it is not (`linuxhello-face-helper/src/lib.rs`, `watch` and `stop`).

So the camera is free at most about 110 ms after another method wins: up to 50 ms in the Agent, up to 50 ms in the helper, about 10 ms for the kill.

**5. After the kills.** With the face picture back, the next check answered 0 after 0.76 s. The kernel logged no AppArmor denial for the face profiles during the whole run. Recording the face model took 2.87 s.

## Answer

**Keep a new Howdy process for every check.** In the test VM a face check takes 0.7 s with a warm page cache and 1.0 to 1.1 s with a cold one, through the whole chain. That is within the 2 s budget L4 and leaves 0.9 s or more for the parts the VM cannot measure: opening the lid, waking the computer and the camera, and the session after the Agent's answer.

Most of that time is start-up: 0.50 s warm and 0.79 s cold pass before the first frame. A matcher that stays running between checks could save at most that much. It would cost about 86 MB of memory at all times for each seat, a screen and keyboard where someone can sign in. It would also give up what a new process per check gives: a fresh, short-lived process for every check ([ADR-0023](../adr/0023-pam-module-and-login-failure.md), amendment of 2026-12-01). If code got into a long-running matcher through a crafted picture, it would stay there for later checks. The saving is not worth that while the budget holds. Revisit it if the run on real hardware (linux-hello#136) measures L4 above 2 s. No amendment to ADR-0015 is needed.

**A stopped face check lets go of the camera within about 110 ms.** Howdy was gone and the camera free about 10 ms after the Agent hung up, at every point tried: before the camera opened, while it streamed, and late in the run. The camera worked for the next check. The worry that the face check holds the camera after the fingerprint has won does not hold for the camera device itself.

**A face that does not match costs 4.7 s and 2.8 s of processor time.** When face and fingerprint run together and the fingerprint wins, the face check is killed and stops costing at once. When the face is the only method and no face matches, the user waits Howdy's whole timeout before the failure shows. That is Howdy's setting, not start-up time, and this spike does not change it.

What this changes: nothing in the code or the decisions. Arc42 section 10.4, budget L4, can name this note for where the time goes.

### Not covered

These need a laptop with an infrared camera, and stay with linux-hello#136:

- **The infrared light.** Whether a killed Howdy leaves the camera's infrared emitter on. On many laptops a separate tool switches it on, and the loopback camera has none.
- **A real camera's start.** How long a real camera takes to open and deliver its first frame, after a boot and after a resume. The loopback camera has its picture ready, so here the first frame came at once.
- **Login and lock screen apart.** Both reach the face helper the same way through the Agent (by code reading); they were not timed apart.
- **A laptop's processor.** The figures are from a VM with 4 virtual processors; a laptop on battery may be slower.
- **Face and fingerprint at once.** fprintd was not running. The cancel was driven by closing the socket, which is what the Agent does; the orchestrator's part is by code reading.

In one sentence: starting Howdy anew for each face check costs about half a second in the test VM and keeps the whole check within its 2 s budget, and a stopped check frees the camera within about a tenth of a second, so the project keeps one Howdy process per check.
