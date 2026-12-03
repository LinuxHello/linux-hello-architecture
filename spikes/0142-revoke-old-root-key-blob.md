---
type: spike
subject: Can a PIN change revoke a copied old root-key file inside the TPM, with the PIN as the password of an NV index?
artifact: spike
status: answered
owner: "@atterdag"
concepts: [tpm, pin, change-auth, nv-index, policy-secret, revocation, swtpm]
tags: [spike, security, tpm]
sources: ["0011-tpm-root-key-change-auth.md", "https://github.com/LinuxHello/linux-hello/issues/142", "https://trustedcomputinggroup.org/resource/tpm-library-specification/"]
date: 2026-12-04
issue: https://github.com/LinuxHello/linux-hello/issues/142
---

# Spike 0142: Revoke the old root-key file on a PIN change

## Question

People usually change a PIN because someone else may have learned it. Linux Hello keeps each user's keys in the Trusted Platform Module (TPM), a chip that holds keys so that no program can copy them out. The keys hang under one *root key* per user. The TPM opens the root key only for the user's PIN, after it has been stretched so that guessing is slow. Outside the TPM, the root key exists only as an encrypted file that only that TPM can load.

[Spike 0011](0011-tpm-root-key-change-auth.md) showed what a PIN change does today. The TPM writes a new root-key file with the new PIN, and Linux Hello deletes the old file. The old file still works with the old PIN. So someone who kept a copy of the old file (from a backup, a disk snapshot or a stolen disk image) and also knows the old PIN can still use every key the user has. A PIN change revokes nothing that was copied before it.

This spike asks whether a PIN change can be made to happen *inside the TPM*, so that a copied old file is useless with the old PIN. It also asks what that costs: time per use, TPM storage, and what happens when the TPM's part is missing. It answers [linux-hello#142](https://github.com/LinuxHello/linux-hello/issues/142).

## Time box

One day.

## Method

The design tried here is new: issue #142 proposed a TPM counter instead (see "Why not a counter" below).

- **The PIN moves into an NV index.** An NV index is a small storage slot in the TPM's own memory, which has its own password. Each user gets one. Its password is the stretched PIN.
- **The root key R gets no password of its own.** Its policy says "prove you know the password of that NV index" (the TPM command `PolicySecret` on the index). A policy is a rule the TPM checks before it uses a key.
- **A PIN change runs `NV_ChangeAuth`.** This command changes the index's password inside the TPM. R's file and its children's files do not change at all, so copying a file gives an attacker nothing new.
- **Only the current PIN can change the PIN.** The index's admin policy allows exactly one action, `NV_ChangeAuth`, and only to someone who proves the current password (`PolicyCommandCode` and `PolicyAuthValue`). Without an admin policy the TPM refuses `NV_ChangeAuth` altogether. The first run showed that.

A shell script drove a private software TPM (swtpm) with the standard command-line tools, tpm2-tools 5.7. It:
- creates R as a storage key and a signing key C under it, as a credential would be;
- uses them with the right and the wrong PIN;
- changes the PIN, and puts back copies of the old files;
- times 20 uses against a key that has a plain password;
- tries to replace the index as the TPM's *owner*, the role that controls the TPM's storage, whose password is empty on most Linux machines unless an administrator set one.

The script is in the appendix. **Not done:** a run on a hardware TPM, which the issue's acceptance asks for. Every number below comes from swtpm.

## Evidence

Run of 2026-12-04 on swtpm, with tpm2-tools 5.7. The TPM's dictionary-attack limit (how many wrong passwords it accepts before it locks) was set to 32 tries so that the run itself would not lock it; swtpm's default is 3.

```text
[info] TPM2_PT_LOCKOUT_COUNTER: 0x0 TPM2_PT_MAX_AUTH_FAIL: 0x20 
[ok]   define the PIN index
[ok]   write it once
[ok]   policy digest of PolicySecret(index)
[ok]   create R with that policy
[ok]   create a credential key C under R with the PIN
[ok]   C loads and signs with the PIN
[info] lockout counter before the wrong PIN: 0x0
[ok]   a wrong PIN does not open R
[ok]   a wrong PIN counts toward the TPM's lockout (0x0 -> 0x1)
[ok]   change the PIN on the index (NV_ChangeAuth, proven by the current PIN)
[ok]   no key file changed
[ok]   the OLD PIN no longer opens R
[ok]   the old PIN with a copy of the old files does not open R either
[ok]   the NEW PIN opens R and C signs
[info] 20 uses: policy 75 ms each, plain authValue 39 ms each (swtpm, tpm2-tools processes included)
[ok]   the owner (empty owner password) can delete the index
[FINDING] a re-created index with the attacker's password opens R: the old blob needs no PIN at all
[ok]   with an owner password set, the index cannot be deleted without it
[ok]   with the index gone, R cannot be opened (fails closed)
[info] TPM2_PT_NV_INDEX_MAX: 0x800 TPM2_PT_MAX_DIGEST: 0x40 TPM2_PT_NV_BUFFER_MAX: 0x400 
[info] defined 199 of 199 more one-byte indices (swtpm; the loop stops at 199)
```

What the lines show:

1. **In-TPM revocation works.** After the change, the old PIN fails both against the current files and against copies of the old ones, and the new PIN works. No key file changed, so nothing that was copied before the change helps.
2. **A wrong PIN counts.** A wrong PIN counts toward the TPM's own lockout, as a wrong PIN for R's password does today, because the index does not carry the "no dictionary-attack protection" attribute.
3. **A missing index fails closed.** Without the index, R cannot be opened.
4. **Cost.** One use (load C under R, then sign) took about 75 ms against 39 ms for a key with a plain password. Most of that gap is the two extra tool processes the shell script starts. In the Agent's code it would be one extra TPM command, `PolicySecret`, in a session that is already open. That cost was not measured on hardware.
5. **Storage.** swtpm accepted all 199 one-byte indices the script tried. A hardware TPM has far less storage, typically a few kilobytes for all indices together. How many users one hardware TPM can hold was not measured.
6. **The finding: on a TPM with an empty owner password, the design is weaker than today.** The policy binds R to the index's *name*. The TPM computes that name from the index's public description (its handle, attributes, admin policy and size), never from its password. Whoever holds the owner authorisation can therefore:
   - delete the index;
   - define a new one with the same public description and a password of their own choice;
   - write it once.

   R then opens with no PIN at all (`[FINDING]` above). Today that attacker would still need the PIN, and every wrong guess counts toward the lockout. With an owner password set, the index cannot be deleted without it.

## Answer

**No, not on its own.** The NV-index design revokes a copied old file inside the TPM, but only on a TPM whose owner password is set and kept from the attacker. On a TPM with an empty owner password it is worse than today: anyone who can send commands to the TPM and has a copy of R's file can replace the index and use every key without the PIN. Linux Hello does not set or manage the owner password. Setting it is a decision about the whole machine, and it affects other programs that use the TPM. So the design cannot be adopted as the default.

### Why not a counter

Issue #142 proposed the other route: a policy that compares an NV *counter* with a fixed number (`PolicyNV`), with the PIN change advancing the counter. A counter cannot be rolled back, even by the owner: a counter that is defined again starts at the highest value any counter ever had. But the number in the policy is fixed when R is created. A PIN change that keeps R (as `ObjectChangeAuth` does) keeps the old number, so advancing the counter shuts out the new file as well as the old one. The new PIN would then need a new R. Every credential key is a child of R and cannot be moved under a new parent unless it was created as movable, which would weaken it. So the counter route revokes only together with re-creating every credential. That was not built.

### What follows

- **Keep today's behaviour.** A PIN change writes a new R file and deletes the old one. Security property P-16 ("the old PIN stops working") stays true for the files on the machine and not for copies made earlier. The threat model should say so: a backup of `/var/lib/linuxhello` together with a PIN known before the change keeps working.
- **A later option.** Where an administrator has set a TPM owner password, Linux Hello could use the NV-index design and say so in `linuxhello-ctl doctor`. It would need to check that the owner password is set, which the TPM reports as the `ownerAuthSet` flag, before choosing the design. It would also need a hardware-TPM run for the cost and the number of indices. That is a new issue if the maintainer wants it, not a change now.
- **Test names, if it is built:** `old_root_key_blob_is_refused_after_a_pin_change` (P-16), `a_recreated_pin_index_does_not_open_the_root_key` (which holds only with an owner password), `a_missing_pin_index_fails_closed`.

## Appendix: the script

It needs `swtpm` and `tpm2-tools`. It flushes the objects it loaded after every tool call, because without a resource manager the software TPM runs out of room for them after a few commands. The ports are arbitrary.

```bash
#!/usr/bin/env bash
# Spike 0142: a root key whose policy is PolicySecret on a per-user NV index, with the PIN as the
# index's authValue. Runs against a private swtpm. Prints one [ok]/[FAIL] line per property.
set -uo pipefail
work=$(mktemp -d); trap 'kill $swtpm_pid 2>/dev/null; rm -rf "$work"' EXIT
cd "$work"
swtpm socket --tpmstate dir="$work" --tpm2 --server type=tcp,port=2501 --ctrl type=tcp,port=2502 --flags not-need-init,startup-clear >/dev/null 2>&1 &
swtpm_pid=$!; sleep 1
export TPM2TOOLS_TCTI="swtpm:port=2501"
q() { "$@" >/dev/null 2>&1; local rc=$?; tpm2_flushcontext -t >/dev/null 2>&1; return $rc; }
report() { if [[ $2 == 0 ]]; then echo "[ok]   $1"; else echo "[FAIL] $1"; fi; }
expect_fail() { if [[ $2 != 0 ]]; then echo "[ok]   $1"; else echo "[FAIL] $1"; fi; }
lock_unused() { :; }
lock() { tpm2_getcap properties-variable | awk '/TPM2_PT_LOCKOUT_COUNTER:/{print $2}'; }
NV=0x01800001
# Dictionary-attack settings: 32 tries, a counter that does not recover by itself during the run.
q tpm2_dictionarylockout -s -n 32 -t 600 -l 600; q tpm2_dictionarylockout -c
echo "[info] $(tpm2_getcap properties-variable | grep -E 'TPM2_PT_(MAX_AUTH_FAIL|LOCKOUT_COUNTER):' | tr '\n' ' ')"
q tpm2_createprimary -C o -g sha256 -G ecc -c primary.ctx
# The PIN's index: authValue = the (stretched) PIN. No data is needed in it; one byte is written so
# that it is a normal, written index. NO_DA is NOT set: wrong PINs count toward dictionary-attack lockout.
# Its admin policy lets the PIN be changed, and only by someone who knows the current one:
# PolicyCommandCode(NV_ChangeAuth) and PolicyAuthValue. Without an admin policy NV_ChangeAuth is impossible.
q tpm2_startauthsession -S t.ctx; q tpm2_policycommandcode -S t.ctx TPM2_CC_NV_ChangeAuth; q tpm2_policyauthvalue -S t.ctx -L admin.dat; q tpm2_flushcontext t.ctx
q tpm2_nvdefine $NV -C o -s 1 -a "authread|authwrite|ownerread|ownerwrite" -L admin.dat -p pin-old; report "define the PIN index" $?
echo -n x > one; q tpm2_nvwrite $NV -C $NV -P pin-old -i one; report "write it once" $?
# The root key R: a storage key (restricted, decrypt) with no userWithAuth, so only its policy opens it.
q tpm2_startauthsession -S trial.ctx
q tpm2_policysecret -S trial.ctx -c $NV -L policy.dat pin-old; report "policy digest of PolicySecret(index)" $?
q tpm2_flushcontext trial.ctx
q tpm2_create -C primary.ctx -G ecc -L policy.dat -a "fixedtpm|fixedparent|sensitivedataorigin|restricted|decrypt" -u r.pub -r r.priv; report "create R with that policy" $?
q tpm2_load -C primary.ctx -u r.pub -r r.priv -c r.ctx
# R's authorisation: a policy session satisfied by the PIN index's authValue.
open_r() { # $1 = PIN; creates or loads under R needs R's authorisation
  q tpm2_startauthsession --policy-session -S s.ctx
  q tpm2_policysecret -S s.ctx -c $NV "$1"; local rc=$?
  echo "$rc" > policy.rc
}
# A credential key C under R (userWithAuth, empty auth): creating it needs R's authorisation.
open_r pin-old
q tpm2_create -C r.ctx -P session:s.ctx -G ecc -a "fixedtpm|fixedparent|sensitivedataorigin|userwithauth|sign" -u c.pub -r c.priv; report "create a credential key C under R with the PIN" $?
q tpm2_flushcontext s.ctx
use_c() { # $1 = PIN: load C under R (needs R's policy) and sign
  open_r "$1"
  q tpm2_load -C r.ctx -P session:s.ctx -u c.pub -r c.priv -c c.ctx; local rc=$?
  q tpm2_flushcontext s.ctx
  [[ $rc == 0 ]] && { echo hello > msg; q tpm2_sign -c c.ctx -g sha256 -o sig msg; rc=$?; q tpm2_flushcontext c.ctx; }
  return $rc
}
use_c pin-old; report "C loads and signs with the PIN" $?
echo "[info] lockout counter before the wrong PIN: $(lock)"
cp r.pub backup-r.pub; cp r.priv backup-r.priv; cp c.pub backup-c.pub; cp c.priv backup-c.priv
before=$(lock)
use_c pin-wrong; expect_fail "a wrong PIN does not open R" $?
after=$(lock)
[[ $after -gt $before ]]; report "a wrong PIN counts toward the TPM's lockout ($before -> $after)" $?
# The PIN change: in the TPM, on the index. R's and C's files do not change.
q tpm2_startauthsession --policy-session -S a.ctx; q tpm2_policycommandcode -S a.ctx TPM2_CC_NV_ChangeAuth; q tpm2_policyauthvalue -S a.ctx
q tpm2_changeauth -c $NV -p session:a.ctx+pin-old pin-new; report "change the PIN on the index (NV_ChangeAuth, proven by the current PIN)" $?
q tpm2_flushcontext a.ctx
cmp -s r.priv backup-r.priv && cmp -s c.priv backup-c.priv; report "no key file changed" $?
use_c pin-old; expect_fail "the OLD PIN no longer opens R" $?
cp backup-r.pub r.pub; cp backup-r.priv r.priv; q tpm2_flushcontext -t; q tpm2_load -C primary.ctx -u r.pub -r r.priv -c r.ctx
use_c pin-old; expect_fail "the old PIN with a copy of the old files does not open R either" $?
use_c pin-new; report "the NEW PIN opens R and C signs" $?
# Cost: 20 uses with the policy against 20 uses of a key with a plain authValue.
q tpm2_create -C primary.ctx -G ecc -p plain -a "fixedtpm|fixedparent|sensitivedataorigin|userwithauth|restricted|decrypt" -u p.pub -r p.priv
q tpm2_load -C primary.ctx -u p.pub -r p.priv -c p.ctx
q tpm2_create -C p.ctx -P plain -G ecc -a "fixedtpm|fixedparent|sensitivedataorigin|userwithauth|sign" -u pc.pub -r pc.priv
t0=$(date +%s%N); for _ in $(seq 20); do use_c pin-new; done; t1=$(date +%s%N)
for _ in $(seq 20); do q tpm2_load -C p.ctx -P plain -u pc.pub -r pc.priv -c pc.ctx; q tpm2_sign -c pc.ctx -g sha256 -o sig msg; q tpm2_flushcontext pc.ctx; done; t2=$(date +%s%N)
echo "[info] 20 uses: policy $(( (t1-t0)/20000000 )) ms each, plain authValue $(( (t2-t1)/20000000 )) ms each (swtpm, tpm2-tools processes included)"
# Re-creation: whoever holds the owner authorisation (empty on most Linux machines) deletes the
# index and defines one with the same public area and a password of their own. Its name, which is
# all that PolicySecret binds, is the same, so R opens without the PIN.
q tpm2_nvundefine $NV -C o; report "the owner (empty owner password) can delete the index" $?
q tpm2_nvdefine $NV -C o -s 1 -a "authread|authwrite|ownerread|ownerwrite" -L admin.dat -p attacker
q tpm2_nvwrite $NV -C $NV -P attacker -i one
use_c attacker; if [[ $? == 0 ]]; then echo "[FINDING] a re-created index with the attacker's password opens R: the old blob needs no PIN at all"; else echo "[ok]   a re-created index does not open R"; fi
q tpm2_changeauth -c o owner-secret; q tpm2_nvundefine $NV -C o; expect_fail "with an owner password set, the index cannot be deleted without it" $?
q tpm2_nvundefine $NV -C o -P owner-secret
# Fail closed: without the index, R cannot be opened.
use_c pin-new; expect_fail "with the index gone, R cannot be opened (fails closed)" $?
# Capacity: how many such indices this TPM holds.
echo "[info] $(tpm2_getcap properties-fixed | awk '/TPM2_PT_NV_INDEX_MAX|TPM2_PT_NV_BUFFER_MAX|TPM2_PT_MAX_DIGEST/{n=$1; getline; print n, $2}' | tr '\n' ' ')"
count=0; for i in $(seq 2 200); do h=$(printf '0x%08x' $((0x01800000 + i))); q tpm2_nvdefine $h -C o -P owner-secret -s 1 -a "authread|authwrite|ownerread|ownerwrite" -p p || break; count=$((count+1)); done
echo "[info] defined $count of 199 more one-byte indices (swtpm; the loop stops at 199)"
```
