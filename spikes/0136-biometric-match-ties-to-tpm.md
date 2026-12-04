---
type: spike
subject: Can the TPM itself bound when a fingerprint or face match may open a user's root key, so that the PIN is needed after every reboot and a lock closes the way in?
artifact: spike
status: open
owner: "@atterdag"
concepts: [tpm, root-key, policy-session, policy-signed, policy-nv, nv-index, clear-stclear, dictionary-attack, lockout, biometrics, unlock, swtpm]
tags: [spike, security, tpm]
sources: ["0011-tpm-root-key-change-auth.md", "0142-revoke-old-root-key-blob.md", "../adr/0029-biometric-unlock-tpm-policy.md", "https://github.com/LinuxHello/linux-hello/issues/136", "https://trustedcomputinggroup.org/resource/tpm-library-specification/"]
date: 2026-12-04
issue: https://github.com/LinuxHello/linux-hello/issues/136
---

# Spike 0136: Tie a biometric match to the TPM

## Question

Linux Hello keeps each user's passkeys in the Trusted Platform Module (TPM), a chip that holds keys so that no program can copy them out ([glossary](../arc42/12-glossary.md#tpm-tpm-20)). The keys hang under one *root key* per user, and the TPM opens the root key only when it is given the user's PIN. Every time Linux Hello signs with a passkey it has to open the root key again.

The user should not have to type the PIN for every signature. After they typed it once, a fingerprint or a look at the camera should be enough. But the TPM cannot see a finger or a face. fprintd (the Linux service that reads fingerprint sensors) and Howdy (the face program Linux Hello uses) answer only "match" or "no match", and that answer is computed by ordinary software. So something in software has to turn "match" into "open the root key", and the project's first rule ("the PIN is the root; biometrics only satisfy a TPM policy, never a flag in a daemon", invariant 1 of `linux-hello`'s AGENTS.md) says that this something must not be a simple flag that a program sets.

Issue [linux-hello#136](https://github.com/LinuxHello/linux-hello/issues/136) compared three answers:

- **A.** The Agent, Linux Hello's system service, keeps the PIN-derived value in memory for the whole session and uses it when a match comes in. This is the "flag in a daemon" the rule forbids, only with a secret instead of a boolean.
- **B.** The root key gets a second way in, a TPM *policy*: a rule that the TPM itself checks before it uses the key. The rule says "the PIN was entered since the last reboot, and the Agent vouches for this use". Lock, logout and reboot close the way in, inside the TPM.
- **C.** No biometric way to the keys at all: a match unlocks the screen, and every passkey use needs the PIN.

The maintainer chose B on 2026-11-17, with C as the fallback if B does not hold on a hardware TPM. This spike asks whether B can be built with the commands a TPM 2.0 offers, and what exactly it promises. Before choosing B for good the brief asks for four things on a software TPM and on one hardware TPM:

1. With the PIN entered, the second way in opens the root key without the PIN again.
2. Lock, logout and reboot each close it, inside the TPM.
3. The Agent's word ("this use is approved") cannot be replayed in another session.
4. How far the TPM's *dictionary-attack lockout* reaches: after a number of wrong PINs the TPM refuses every password for a while ([anti-hammering](../arc42/12-glossary.md#anti-hammering)). Is that per user or for the whole machine? This is open question 2 of the threat model.

## Time box

One day.

## Method

### The design that was tried

Four TPM objects per user carry the design. Issue #136 sketched it in one line; building it changed two parts (see *What changed from the issue's sketch* below).

- **R, the root key, stays as it is today.** Its password is the PIN (after stretching, which makes guessing slow), and wrong PINs count toward the TPM's lockout. New is a *policy* on R, the match branch. A TPM key can have both: a password for the usual way in, and a policy for a second one.
- **U, the unlock index.** An NV index is a small storage slot in the TPM's own memory ([glossary](../arc42/12-glossary.md#nv-index)). U holds one byte: 1 means "the PIN was entered", 0 means "locked". U is created with the attribute `TPMA_NV_CLEAR_STCLEAR`. With it, the TPM itself marks U as never written every time the machine starts, so after a reboot U says nothing at all until it is written again.
- **K, the PIN-proof key.** A second small key whose password is also the PIN. U may be written with 1 only by someone who proves the PIN with K.
- **A, the Agent's signing key.** A key whose private half never leaves the TPM. Its password is a random secret that only the Agent knows.

R's match branch says: *U holds 1, and A has signed this request.* In TPM terms that is `PolicyNV` (compare an NV index with a value) followed by `PolicySigned` (check a signature over a random number the TPM chose for this request, its *nonce*). The nonce is what makes A's signature good for one request only.

U may be written in two ways, again checked by the TPM:

- **"PIN":** whoever proves the PIN with K (`PolicySecret` on K) may write. The Agent writes 1 when the user typed the PIN.
- **"Lock":** whoever has A sign may write, but only while U has been written since the last start (`PolicyNvWritten`). The Agent writes 0 when the session locks or the user logs out.

So in plain words: after a reboot only the PIN can open the way; a match then works until the next lock, logout or reboot; and every use needs the Agent's key.

### What changed from the issue's sketch

- **A fixed Agent key, not a new key per boot.** The issue proposed a key created afresh at each boot. A policy names its key by the key's *name*, a hash of its public half, and that is fixed when R is created. A new key has a new name, which R's policy cannot know. The "per boot" part comes from U's `CLEAR_STCLEAR` attribute instead.
- **A separate PIN-proof key K.** U's "PIN" branch would ideally name R itself. But R's policy names U, and the name of each object includes its policy, so each name would have to contain the other: that cannot be computed. K breaks the circle. A PIN change changes K's password together with R's, with the TPM command that changes a key's password (`ObjectChangeAuth`), as [spike 0011](0011-tpm-root-key-change-auth.md) showed for R.
- **No index that holds the PIN.** [Spike 0142](0142-revoke-old-root-key-blob.md) put the PIN in an NV index and found that the TPM's owner, an empty password on most Linux machines, can replace such an index and open the key without the PIN. K is a key, not an index: its name is the hash of a random public key, which nobody can reproduce with a password of their own. The script checks that K's public half alone, loaded from its file, proves nothing.
- **Locking by the Agent's key, not by "anyone may write 0".** A policy can limit a write to exact bytes (`PolicyCpHash`, a hash of the command's parameters), but those parameters include U's own name, which includes U's policy: the same circle. So the Agent's key writes the 0.

### How it was run

A shell script drove a private software TPM (swtpm 0.10.1) with the standard command-line tools (tpm2-tools 5.7); it is in the appendix. It builds the objects above and then checks each property, printing `[ok]` or `[FAIL]` per line. It simulates the three ways a machine stops:

- **Suspend to RAM:** the TPM saves its state (`TPM2_Shutdown(STATE)`) and resumes it (`TPM2_Startup(STATE)`).
- **Reboot:** an orderly shutdown and a fresh start (`TPM2_Startup(CLEAR)`).
- **Power loss:** the simulator is stopped without any shutdown command.

The TPM's lockout limit was set to 5 wrong tries for the run. The script runs in two variants that differ only in whether U and the credential key are exempt from the lockout (the TPM attribute "no DA", short for no dictionary-attack protection); point 7 of the evidence says why that matters.

## Evidence

Runs of 2026-12-04 on swtpm 0.10.1 with tpm2-tools 5.7. Each variant was run twice in a row with the final script; every run printed 39 `[ok]` and no `[FAIL]`. The default variant, where U and the credential key count toward the lockout:

```text
[info] variant: default (U and C count toward lockout)
[ok]   create the Agent key A
[ok]   create the PIN-proof key K (password = PIN)
[ok]   digest of U's lock branch (PolicySigned in a trial session)
[ok]   define the unlock index U (written only by its policy, unwritten after a reboot)
[ok]   PIN entry writes U = 1 (proven with K)
[ok]   digest of R's match branch
[ok]   create R: password = PIN, policy = match branch
[ok]   create a credential key C under R with the PIN
--- (1) after PIN entry a match opens R without the PIN, and only the Agent's key can assert it
[ok]   with U = 1, an assertion signed by A loads C and C signs, no PIN
[ok]   an assertion signed by another key does not open R
[ok]   the PIN still opens R directly
[ok]   a signature made over another session's nonce is refused (no replay)
--- (2) only the PIN writes U = 1; lock, logout and reboot close the match branch
[ok]   another key cannot write U
[ok]   a wrong PIN cannot write U
[ok]   the wrong PIN counts toward the TPM's lockout (0x0 -> 0x1)
[ok]   K's public half alone, loaded from its file, does not prove the PIN
[ok]   lock: the Agent writes U = 0 with its key, no PIN
[ok]   after the lock, the match branch does not open R
[ok]   after the lock, the PIN still opens R
[ok]   the next PIN entry writes U = 1 again
[ok]   and the match branch opens R again
[ok]   after suspend and resume (Startup(STATE)) U keeps its value: the match branch opens R
[ok]   after a reboot U is unwritten (clear_stclear)
[ok]   after a reboot the match branch does not open R
[ok]   after a reboot the Agent's key cannot write U (PolicyNvWritten)
[ok]   after a reboot the PIN opens R
[ok]   after a reboot the PIN writes U = 1
[ok]   then the match branch opens R again
[ok]   after a power loss the match branch does not open R
[ok]   the owner can delete U
[ok]   and define it again with the same description
[ok]   a re-defined U is unwritten, so the match branch does not open R
[ok]   and the Agent's key cannot write it: only the PIN can
[ok]   the PIN writes the re-defined U
[ok]   and R's match branch accepts it (same name)
--- (3) lockout: one counter for the whole TPM
[ok]   a refused assertion does not count toward lockout (0x1 -> 0x1)
[ok]   a second user's wrong PIN raises the same counter (0x1 -> 0x2)
[info] counter after more wrong PINs of the second user: 0x5, in lockout: 1
[ok]   in lockout, the first user's correct PIN is refused too
[ok]   in lockout, the match branch is refused too (U and C count toward lockout)
--- 0 failed
```

The lockout-free variant (`LOCKOUT_FREE=1`) prints the same lines up to the last, which becomes:

```text
[info] variant: lockout-free (U and C are no-DA)
[info] counter after more wrong PINs of the second user: 0x5, in lockout: 1
[ok]   in lockout, the first user's correct PIN is refused too
[ok]   in lockout, the first user's unlocked session still works by match (U and C no-DA)
```

What the lines show:

1. **A match opens R without the PIN after PIN entry, and only with the Agent's key.** With U holding 1, a request signed by A loads the credential key and signs. A request signed by any other key does not. The PIN keeps working on its own, as today.
2. **The Agent's signature cannot be replayed.** A signature made over one request's nonce is refused in another request.
3. **Only the PIN opens the window.** Another key cannot write U, and a wrong PIN cannot. The wrong PIN counts toward the lockout like any wrong PIN today.
4. **Lock and logout close the window inside the TPM.** After the Agent writes 0, the match branch fails until the PIN is entered again. The PIN keeps working throughout.
5. **A reboot and a power loss close it too, and suspend does not.** After a reboot U is unwritten, the match branch fails, and even the Agent's key cannot write U: only the PIN can. A power loss behaves like a reboot. After suspend and resume U keeps its value, so the Agent has to write 0 *before* the machine sleeps if a resume should need the PIN.
6. **Replacing U gains the TPM's owner nothing.** The owner can delete U and define it again with the same description. The new U is unwritten, so the match branch fails, and it can only be written through the "PIN" branch. This is the difference from spike 0142's design.
7. **The lockout is one counter for the whole TPM.** A second user's wrong PINs raise the same counter. Once the TPM is in lockout, the first user's correct PIN is refused too. That answers the threat model's open question 2 on this TPM, and it agrees with the TPM 2.0 specification, which keeps one counter (`failedTries`) for every object that is not exempt. In the default variant the first user's match branch is refused as well, because reading U and signing with the credential key are password checks that count. When U and the credential key are exempt ("no DA"), a session that was already unlocked keeps working by fingerprint or face while another user's wrong PINs hold the TPM in lockout. The exemption costs nothing: U's password is empty, and a credential key's password is a value the TPM computes, not a human secret. The PIN itself (R and K) still counts.
8. **A refused assertion does not count toward the lockout.** A bad signature is not a password guess, so a program that keeps asking with the wrong key cannot lock the TPM.

### Not run

- **A hardware TPM.** Nothing was run on a hardware TPM. The machine that ran the script has one, but the lockout part changes the TPM's dictionary-attack settings and drives it into lockout, and a hardware TPM's owner hierarchy and lockout may be shared with other programs on the machine, such as disk unlocking. That run is for the maintainer to start, with the lockout part left out. It must show, at least: points 1 to 4 as above; that `TPMA_NV_CLEAR_STCLEAR` empties U after a real reboot and keeps it over a real suspend; and the time one use takes. The brief's rule stands: if B does not hold on the hardware TPM, the decision falls back to C.
- **The cost of one use.** The match branch adds two TPM commands (`PolicyNV`, `PolicySigned`) and one signature with A to every use. It was not timed; spike 0142 measured a similar extra policy step at a few tens of milliseconds on swtpm, most of it the tools' own process start.
- **Many users.** Each user needs one 1-byte NV index. How many a hardware TPM holds was not measured (spike 0142 has the same gap).

## Answer

**Yes, on a software TPM.** The TPM can bound a biometric match itself: the PIN is needed after every reboot, and lock, logout and reboot close the way in inside the TPM. Every use also needs the Agent's own TPM key. Two parts of the issue's sketch had to change: the Agent key is fixed, not new per boot, and a second PIN-protected key, not R, proves the PIN to the unlock index. What B does **not** stop is a compromised Agent: it holds A's password and hears every match, so it can approve any use while the window is open, and it can reopen the window after a lock without the PIN until the next reboot. fprintd and Howdy are trusted in the same way, because their "match" is what the Agent acts on. The hardware run is still open.

[ADR-0029](../adr/0029-biometric-unlock-tpm-policy.md) records the decision on these results.

### What follows

- **Test names** for the follow-up code: `biometric_match_outside_a_tpm_bounded_window_does_not_load_a_key` (property P-06), `unlock_needs_the_pin_again_after_every_boot` (P-07), `unlock_ends_when_the_session_locks_or_the_user_logs_out` (P-15). ADR-0029 says what each states.
- **The lockout answer** feeds property P-14 ("one user's failed PINs cannot lock out another user"): the TPM cannot keep users apart, so the Agent's own per-user count stays necessary, and the "no DA" exemption keeps unlocked sessions working during another user's lockout.

## Appendix: the script

Run it with `bash spike.sh`, or `LOCKOUT_FREE=1 bash spike.sh` for the second variant. It needs swtpm and tpm2-tools, and it starts its own simulator on a random local port; it never touches the machine's TPM.

```bash
#!/usr/bin/env bash
# Spike 0136, option B: the root key R gets a second way in that a biometric match can use, and the
# TPM bounds it to the time between PIN entry and lock, logout or reboot.
#
#   R: the user's root key, as today: its password is the (stretched) PIN, counted by the TPM's
#      dictionary-attack lockout. New: its policy, the match branch, PolicyNV(U == 1) + PolicySigned(A).
#   U: the user's unlock index, 1 byte, TPMA_NV_CLEAR_STCLEAR (unwritten again after every reboot),
#      written only through its own policy, PolicyOR of
#        "pin":  PolicyCommandCode(NV_Write) + PolicySecret(K)              PIN entry writes 1
#        "lock": PolicyCommandCode(NV_Write) + PolicyNvWritten(yes) + PolicySigned(A)
#                                                                          lock/logout writes 0
#   K: the PIN-proof key, a small key whose password is also the PIN. U cannot name R (R's policy
#      names U, and each name contains the other's policy), so K proves the PIN for U.
#   A: the Agent's signing key; its private part never leaves the TPM.
#
# LOCKOUT_FREE=1 marks U and the credential key C "no DA", so that an unlocked session keeps working
# by face while the TPM is in dictionary-attack lockout.
#
# Runs against a private swtpm. Prints one [ok]/[FAIL] line per property and [info] lines.
set -uo pipefail
work=$(mktemp -d); port=$(( 20000 + RANDOM % 5000 * 2 )); ctrl=$((port + 1))
trap 'swtpm_ioctl --tcp :$ctrl -s >/dev/null 2>&1; rm -rf "$work"' EXIT; trap 'exit 130' INT TERM
cd "$work"
start_swtpm() {
  swtpm socket --tpmstate dir="$work" --tpm2 --server type=tcp,port=$port --ctrl type=tcp,port=$ctrl --flags not-need-init,startup-clear >/dev/null 2>&1 &
  for _ in $(seq 50); do swtpm_ioctl --tcp :$ctrl -g >/dev/null 2>&1 && return 0; sleep 0.2; done
  echo "[FAIL] swtpm did not start on port $port"; exit 1
}
start_swtpm
export TPM2TOOLS_TCTI="swtpm:port=$port"
log=/dev/null
# Run a tool quietly, then flush loaded objects: swtpm holds only three, and without a resource
# manager the tools leave every object they load in the TPM.
q() { "$@" >/dev/null 2>>"$log"; local rc=$?; tpm2_flushcontext -t >/dev/null 2>&1; return $rc; }
fails=0
report() { if [[ $2 == 0 ]]; then echo "[ok]   $1"; else echo "[FAIL] $1"; fails=$((fails+1)); fi; }
expect_fail() { if [[ $2 != 0 ]]; then echo "[ok]   $1"; else echo "[FAIL] $1"; fails=$((fails+1)); fi; }
lockcount() { tpm2_getcap properties-variable | awk '/TPM2_PT_LOCKOUT_COUNTER:/{print $2}'; }
U=0x01800011
nda=${LOCKOUT_FREE:+|no_da}; knda=${LOCKOUT_FREE:+|noda}
if [[ -n ${LOCKOUT_FREE:-} ]]; then echo "[info] variant: lockout-free (U and C are no-DA)"; else echo "[info] variant: default (U and C count toward lockout)"; fi

q tpm2_dictionarylockout -s -n 5 -t 600 -l 600; q tpm2_dictionarylockout -c
primary() { q tpm2_createprimary -C o -g sha256 -G ecc -c primary.ctx; }   # the same after a reboot
primary
# A, and a second key X that stands for "any other key". No DA: A's password is a random secret.
q tpm2_create -C primary.ctx -G ecc -g sha256 -p agent-secret -a "fixedtpm|fixedparent|sensitivedataorigin|userwithauth|sign|noda" -u a.pub -r a.priv; report "create the Agent key A" $?
q tpm2_create -C primary.ctx -G ecc -g sha256 -p other-secret -a "fixedtpm|fixedparent|sensitivedataorigin|userwithauth|sign|noda" -u x.pub -r x.priv
# K: the PIN-proof key. Its password is the PIN, and wrong PINs count toward lockout.
q tpm2_create -C primary.ctx -G ecc -g sha256 -p pin -a "fixedtpm|fixedparent|sensitivedataorigin|userwithauth|sign" -u k.pub -r k.priv; report "create the PIN-proof key K (password = PIN)" $?
load_keys() { for k in a x k; do q tpm2_load -C primary.ctx -u $k.pub -r $k.priv -c $k.ctx; done; }
load_keys

# signed <session> <signing key ctx> <its password> [digest out]: PolicySigned over the session's nonce.
signed() {
  q tpm2_policysigned -S "$1" -g sha256 -c a.ctx -x --raw-data tbs.bin || return 1
  q tpm2_sign -c "$2" -p "$3" -g sha256 -o sig.bin tbs.bin || return 1
  q tpm2_policysigned -S "$1" -g sha256 -s sig.bin -c a.ctx -x ${4:+-L "$4"}
}

# U's write policy, from trial sessions.
q tpm2_startauthsession -S t.ctx; q tpm2_policycommandcode -S t.ctx TPM2_CC_NV_Write; q tpm2_policysecret -S t.ctx -c k.ctx -L w-pin.dat pin; q tpm2_flushcontext t.ctx
q tpm2_startauthsession -S t.ctx; q tpm2_policycommandcode -S t.ctx TPM2_CC_NV_Write; q tpm2_policynvwritten -S t.ctx s; signed t.ctx a.ctx agent-secret w-lock.dat; report "digest of U's lock branch (PolicySigned in a trial session)" $?; q tpm2_flushcontext t.ctx
q tpm2_startauthsession -S t.ctx; q tpm2_policyor -S t.ctx -l sha256:w-pin.dat,w-lock.dat -L u-policy.dat; q tpm2_flushcontext t.ctx
define_u() { q tpm2_nvdefine $U -C o -s 1 -a "policywrite|authread|clear_stclear$nda" -L u-policy.dat; }
define_u; report "define the unlock index U (written only by its policy, unwritten after a reboot)" $?

# write_u <byte> pin <PIN> | write_u <byte> lock <key ctx> <password>
write_u() {
  printf "\\x$1" > val.bin
  q tpm2_startauthsession --policy-session -S w.ctx; q tpm2_policycommandcode -S w.ctx TPM2_CC_NV_Write
  local rc
  if [[ $2 == pin ]]; then q tpm2_policysecret -S w.ctx -c k.ctx "$3"; rc=$?
  else q tpm2_policynvwritten -S w.ctx s; rc=$?; [[ $rc == 0 ]] && { signed w.ctx "$3" "$4"; rc=$?; }; fi
  if [[ $rc == 0 ]]; then q tpm2_policyor -S w.ctx -l sha256:w-pin.dat,w-lock.dat; q tpm2_nvwrite $U -C $U -P session:w.ctx -i val.bin; rc=$?; fi
  q tpm2_flushcontext w.ctx; return $rc
}
# PolicyNV can only be evaluated on a written index, so the PIN writes U once before R is made.
write_u 01 pin pin; report "PIN entry writes U = 1 (proven with K)" $?
printf '\x01' > eq1.bin
q tpm2_startauthsession -S t.ctx; q tpm2_policynv -S t.ctx -i eq1.bin -C $U -P "" $U eq; signed t.ctx a.ctx agent-secret r-match.dat; report "digest of R's match branch" $?; q tpm2_flushcontext t.ctx
q tpm2_create -C primary.ctx -G ecc -p pin -L r-match.dat -a "fixedtpm|fixedparent|sensitivedataorigin|userwithauth|restricted|decrypt" -u r.pub -r r.priv; report "create R: password = PIN, policy = match branch" $?
load_r() { q tpm2_load -C primary.ctx -u r.pub -r r.priv -c r.ctx; }
load_r
q tpm2_create -C r.ctx -P pin -G ecc -a "fixedtpm|fixedparent|sensitivedataorigin|userwithauth|sign$knda" -u c.pub -r c.priv; report "create a credential key C under R with the PIN" $?

echo hello > msg
# use_c pin <PIN> | use_c match <key ctx> <password>: load C under R, then sign with C.
use_c() {
  local auth rc=0
  if [[ $1 == pin ]]; then auth=$2
  else
    q tpm2_startauthsession --policy-session -S s.ctx
    q tpm2_policynv -S s.ctx -i eq1.bin -C $U -P "" $U eq; rc=$?
    [[ $rc == 0 ]] && { signed s.ctx "$2" "$3"; rc=$?; }
    auth=session:s.ctx
  fi
  [[ $rc == 0 ]] && { q tpm2_load -C r.ctx -P "$auth" -u c.pub -r c.priv -c c.ctx; rc=$?; }
  [[ $1 == match ]] && q tpm2_flushcontext s.ctx
  [[ $rc == 0 ]] && { q tpm2_sign -c c.ctx -g sha256 -o sig msg; rc=$?; }
  return $rc
}

echo "--- (1) after PIN entry a match opens R without the PIN, and only the Agent's key can assert it"
use_c match a.ctx agent-secret; report "with U = 1, an assertion signed by A loads C and C signs, no PIN" $?
use_c match x.ctx other-secret; expect_fail "an assertion signed by another key does not open R" $?
use_c pin pin; report "the PIN still opens R directly" $?
q tpm2_startauthsession --policy-session -S s1.ctx; q tpm2_policysigned -S s1.ctx -g sha256 -c a.ctx -x --raw-data tbs1.bin; q tpm2_sign -c a.ctx -p agent-secret -g sha256 -o sig1.bin tbs1.bin; q tpm2_flushcontext s1.ctx
q tpm2_startauthsession --policy-session -S s.ctx; q tpm2_policynv -S s.ctx -i eq1.bin -C $U -P "" $U eq
q tpm2_policysigned -S s.ctx -g sha256 -s sig1.bin -c a.ctx -x; expect_fail "a signature made over another session's nonce is refused (no replay)" $?; q tpm2_flushcontext s.ctx

echo "--- (2) only the PIN writes U = 1; lock, logout and reboot close the match branch"
before=$(lockcount)
write_u 01 lock x.ctx other-secret; expect_fail "another key cannot write U" $?
write_u 01 pin wrong; expect_fail "a wrong PIN cannot write U" $?
after=$(lockcount); [[ $after -gt $before ]]; report "the wrong PIN counts toward the TPM's lockout ($before -> $after)" $?
q tpm2_startauthsession --policy-session -S w.ctx; q tpm2_policycommandcode -S w.ctx TPM2_CC_NV_Write
tpm2_loadexternal -C o -u k.pub -c kpub.ctx >/dev/null 2>>"$log" && tpm2_policysecret -S w.ctx -c kpub.ctx "" >/dev/null 2>>"$log"; expect_fail "K's public half alone, loaded from its file, does not prove the PIN" $?
q tpm2_flushcontext w.ctx
write_u 00 lock a.ctx agent-secret; report "lock: the Agent writes U = 0 with its key, no PIN" $?
use_c match a.ctx agent-secret; expect_fail "after the lock, the match branch does not open R" $?
use_c pin pin; report "after the lock, the PIN still opens R" $?
write_u 01 pin pin; report "the next PIN entry writes U = 1 again" $?
use_c match a.ctx agent-secret; report "and the match branch opens R again" $?
# Suspend to RAM: Shutdown(STATE), then Startup(STATE) on resume.
tpm2_flushcontext -s >/dev/null 2>&1; q tpm2_shutdown; q swtpm_ioctl --tcp :$ctrl -i; q tpm2_startup; primary; load_keys; load_r
use_c match a.ctx agent-secret; report "after suspend and resume (Startup(STATE)) U keeps its value: the match branch opens R" $?
# Reboot: Shutdown(CLEAR), then Startup(CLEAR).
tpm2_flushcontext -s >/dev/null 2>&1; q tpm2_shutdown -c; q swtpm_ioctl --tcp :$ctrl -i; q tpm2_startup -c; primary; load_keys; load_r
tpm2_nvreadpublic $U | grep -q written; expect_fail "after a reboot U is unwritten (clear_stclear)" $?
use_c match a.ctx agent-secret; expect_fail "after a reboot the match branch does not open R" $?
write_u 01 lock a.ctx agent-secret; expect_fail "after a reboot the Agent's key cannot write U (PolicyNvWritten)" $?
use_c pin pin; report "after a reboot the PIN opens R" $?
write_u 01 pin pin; report "after a reboot the PIN writes U = 1" $?
use_c match a.ctx agent-secret; report "then the match branch opens R again" $?
# Power loss: no orderly shutdown at all.
tpm2_flushcontext -s >/dev/null 2>&1; q swtpm_ioctl --tcp :$ctrl -s; sleep 1; start_swtpm; q tpm2_startup -c; primary; load_keys; load_r
use_c match a.ctx agent-secret; expect_fail "after a power loss the match branch does not open R" $?
# The owner (empty owner password on most Linux machines) deletes U and defines it again.
write_u 01 pin pin
q tpm2_nvundefine $U -C o; report "the owner can delete U" $?
define_u; report "and define it again with the same description" $?
use_c match a.ctx agent-secret; expect_fail "a re-defined U is unwritten, so the match branch does not open R" $?
write_u 01 lock a.ctx agent-secret; expect_fail "and the Agent's key cannot write it: only the PIN can" $?
write_u 01 pin pin; report "the PIN writes the re-defined U" $?
use_c match a.ctx agent-secret; report "and R's match branch accepts it (same name)" $?

echo "--- (3) lockout: one counter for the whole TPM"
before=$(lockcount); use_c match x.ctx other-secret; after=$(lockcount)
[[ $after == "$before" ]]; report "a refused assertion does not count toward lockout ($before -> $after)" $?
q tpm2_create -C primary.ctx -G ecc -g sha256 -p pin2 -a "fixedtpm|fixedparent|sensitivedataorigin|userwithauth|sign" -u r2.pub -r r2.priv
try_r2() { tpm2_load -C primary.ctx -u r2.pub -r r2.priv -c r2.ctx >/dev/null 2>>"$log"; q tpm2_sign -c r2.ctx -p wrong -g sha256 -o sig msg; }
before=$(lockcount); try_r2; after=$(lockcount)
[[ $after -gt $before ]]; report "a second user's wrong PIN raises the same counter ($before -> $after)" $?
for _ in 1 2 3 4 5 6; do try_r2; done
echo "[info] counter after more wrong PINs of the second user: $(lockcount), in lockout: $(tpm2_getcap properties-variable | awk '/inLockout/{print $2}')"
use_c pin pin; expect_fail "in lockout, the first user's correct PIN is refused too" $?
use_c match a.ctx agent-secret; rc=$?
if [[ -n ${LOCKOUT_FREE:-} ]]; then report "in lockout, the first user's unlocked session still works by match (U and C no-DA)" $rc
else expect_fail "in lockout, the match branch is refused too (U and C count toward lockout)" $rc; fi
echo "--- $fails failed"
```
