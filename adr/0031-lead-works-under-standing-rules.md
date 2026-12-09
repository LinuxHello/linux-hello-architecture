---
type: adr
subject: How the Lead works the backlog without asking the maintainer at each step - certification of a pull request at merge, merge classes, commit signatures, and decisions presented as one slide
artifact: adr
status: accepted
owner: "@atterdag"
concepts: [ai-assisted-development, governance, dco, code-review, decision-making]
tags: [adr, process]
sources: ["0004-agent-roles.md", "0006-attested-quality-gates-and-releases.md", "0007-unattended-agent-loops.md", "../templates/decision-slide.md", "https://developercertificate.org/", "https://github.com/LinuxHello/linux-hello/blob/main/AGENTS.md#certification-under-the-dco"]
date: 2026-12-09
---

# ADR-0031: The Lead works the backlog under standing rules; the maintainer certifies each pull request once, at merge, and decides from one-slide proposals

## Status

Accepted, 2026-12-09: option A, decided by the maintainer on [linux-hello#537](https://github.com/LinuxHello/linux-hello/issues/537). Amends [ADR-0004](0004-agent-roles.md) and makes the sign-off section of [ADR-0007](0007-unattended-agent-loops.md) concrete. Decision 8 amended 2026-12-09: the Lead signs with the maintainer's key ([linux-hello#539](https://github.com/LinuxHello/linux-hello/issues/539)). Decision 1 amended 2026-12-09 by [ADR-0032](0032-lead-merges-maintainer-certifies-after-review.md): when the Lead merges, the maintainer certifies after his review, with one signed tag.

## Context

[ADR-0004](0004-agent-roles.md) gives the work to three agents and keeps every decision and every merge with the maintainer. The Lead (Claude) writes briefs, reviews, fixes pull requests and keeps the documentation current. In practice the Lead stops and waits for the maintainer many times for each piece of work:

- **Sign-off on every commit.** The Lead's commits carry no `Signed-off-by:`, because an agent cannot certify the [Developer Certificate of Origin](https://developercertificate.org/) (DCO). The maintainer certifies them by running `dco-signoff.sh <pr>`, which rewrites the branch. Each time the branch is brought up to date with `main` (the ruleset of `main` requires it), the new merge commit needs another sign-off. On 2026-12-08 one architecture pull request needed three rounds and another two.
- **Every merge**, including lockfile fixes that only follow a yanked crate.
- **Every decision**, including reversible ones, presented in prose of varying length, so the maintainer must read before he can answer.
- **Every next step**, because the Lead ended its turn waiting for "signed off, check CI".

The maintainer is the bottleneck, and most of what he is asked for needs no judgement. Two things do need him: certifying, under the DCO, that the code may be contributed; and decisions that are hard to undo (one-way doors).

A finding that changes the trust model of the ADR-0004 amendment: that amendment calls the maintainer's commit signature "the one control the lead cannot satisfy". That holds for the Lead in the cloud through the Claude GitHub App. It does not hold for the Lead in a Claude Code session on the maintainer's workstation: git there signs every commit with his key through his running `ssh-agent`, and the Lead's commits of 2026-12-08 carry his valid signature. On 2026-12-09 the maintainer allowed the Lead to use that key. Nothing technical then separates the Lead from the maintainer: GitHub attributes the Lead's actions to his account (ADR-0004 amendment), and the signature no longer shows who made a commit. The limits on the Lead are procedural, and this ADR says so instead of relying on a control that is gone.

## Decision

**Option A: the maintainer certifies each pull request once, when he merges it; pull requests are merged by risk class; every decision reaches him as one slide with a recommendation; the Lead acts on its own recommendation for reversible work and does not wait. The Lead's commits are not signed with the maintainer's key.**

1. **Certification at merge.** Commits on a pull request branch that carry an `Assisted-by:` trailer, or whose author is a bot account (`[bot]`), need no `Signed-off-by:` on the branch, provided the branch lives in the repository itself and not in a fork. The maintainer certifies the pull request once, when he squash-merges it: the squash commit message ends with his `Signed-off-by:`. `make merge PR=<n>` in the workstation repository writes it. Every other commit, including every commit from a fork, still carries its author's own sign-off, as [CONTRIBUTING.md](https://github.com/LinuxHello/linux-hello/blob/main/CONTRIBUTING.md) requires.
2. **The `dco` check moves to where the certification is.** On a pull request it refuses a commit without a sign-off unless point 1 exempts it. On a push to `main` it refuses any new commit without a `Signed-off-by:` line. In `linux-hello`, `quality-gate` then fails on `main` and no attestation is made ([ADR-0006](0006-attested-quality-gates-and-releases.md)), so a merge without certification is visible and cannot be released. `dco-signoff.sh` stays for pull requests that predate this ADR.
3. **Branch updates need no new certification.** When a pull request falls behind `main`, the Lead merges `main` into the branch and pushes. Under point 1 the merge commit needs no sign-off, so the maintainer is not asked again.
4. **Merge classes.** The workstation script `merge-class.sh` puts each pull request in one class from the files it changes. Anything it cannot classify is class C.

   | Class | What it changes | How it is merged |
   | :-- | :-- | :-- |
   | **A, routine** | Only `Cargo.lock` files, and Markdown or files under `docs/` that class C does not name | `make merge-ready` lists every green class A pull request, and the maintainer certifies and merges them all with one confirmation, at most once a day |
   | **B, code to a brief** | Anything not in A or C | `make merge PR=<n>` after the maintainer has read the pull request's acceptance table |
   | **C, security and decisions** | `security/`, `policy/`, `crates/pam-linuxhello/`, `crates/linuxhello-tpm-provider/`, `.github/`, `scripts/ci/`, the DCO check, `deny.toml`, any `Cargo.toml`, `rust-toolchain.toml`, the `architecture` pin, `docs/security/`, the rule documents (`AGENTS.md`, `CONTRIBUTING.md`, `GOVERNANCE.md`, `SECURITY.md`, `CLAUDE.md`), and in this repository `adr/` | `make merge PR=<n>` after the maintainer has reviewed the change itself |

5. **Decisions arrive as one slide.** Whatever the maintainer must decide reaches him as an issue in `linux-hello` labelled `decision`, whose body is one slide in the format of [the decision slide template](../templates/decision-slide.md): the question as the title; the recommendation first and unmistakable; Situation, Complication and Resolution in at most two lines each; two to four options, each with its main gain and its main cost; whether it is a one-way or a two-way door; and the reply that decides it, which is one option letter. The Lead records the answer in the issue and closes it. An ADR that needs a decision gets a slide too; the slide links the ADR.
6. **The Lead acts on its recommendation for two-way doors.** A two-way door is a change that is reversible and breaks nothing. The Lead acts on its recommendation as soon as it has posted the slide, and the maintainer reverses it by replying with another letter. For a one-way door it waits for the reply and meanwhile works other items. The one-way doors are those of invariant 1 in [AGENTS.md](https://github.com/LinuxHello/linux-hello/blob/main/AGENTS.md#invariants): licence, names, D-Bus names, crate and package names, the reset model and repository topology. Changes to security properties and to the threat model are treated as one-way doors too. Accepting an ADR stays with the maintainer.
7. **The Lead does not wait.** It never ends a working run waiting for a yes or no. While something waits for the maintainer, it works the next item (`make next`), and it reports what waits in the digest of ADR-0007 (decision 5 of its lead loop): open decisions, and pull requests ready to merge, by class.
8. **Commit signatures.** *Amended 2026-12-09 by the maintainer, reversing [linux-hello#539](https://github.com/LinuxHello/linux-hello/issues/539) (option B for this decision):* the Lead on the maintainer's workstation signs its commits with the maintainer's SSH key, through the agent running there. The `main` rulesets of the three repositories require signed commits again, which GitHub checks on a pull request's commits too, and allow squash merges only (`make merge-rules` in linux-hello-workstation). A signature by the maintainer's key therefore shows that a commit was made on his workstation, by him or by the Lead, not that he made it; the `Assisted-by:` trailer says which. Certification under the DCO is unchanged and separate: the maintainer's Signed-off-by is added at merge (decision 1). *History:* this decision first made the Lead's commits unsigned and said no check needs a signature. That was wrong, because the rule also checks pull request commits. On linux-hello#539 the rule was dropped, and the maintainer then chose to keep it and have the Lead sign.

What does not change: the Lead never merges, never pushes to `main`, never changes settings, rulesets or required checks, and never writes a `Signed-off-by:` line in the maintainer's name. The maintainer decides the one-way doors and accepts ADRs.

### Options

| Option | Gain | Cost |
| :-- | :-- | :-- |
| **A. Certify at merge, merge classes, one-slide decisions; Lead commits unsigned** (chosen) | The maintainer is needed for one action per pull request, or one per day for class A, and decisions take a glance. His signature keeps its meaning | Certification moves to the merge, so a careless merge certifies code nobody read. The `dco` check and the ruleset's use of it change |
| B. As A, but the Lead signs its commits with the maintainer's key through his `ssh-agent` | No change to the workstation's git configuration | A signature by his key no longer shows that he made a commit, and no check needs the signature |
| C. Keep today's process: sign-off on every commit by `dco-signoff.sh` | No change | The maintainer stays the bottleneck: one or more sign-off rounds per pull request, more after every update from `main` |
| D. The Lead gets an identity of its own first (a GitHub App or machine account with its own signing key), and rulesets enforce what it may not do | The limits on the Lead become rules GitHub enforces instead of rules the Lead keeps | The maintainer creates and administers the identity, and the Lead's work stops until it exists. It can follow A later |
| E. The Lead writes the maintainer's sign-off | No action by the maintainer | Not possible: a sign-off is a personal statement by the person who certifies the DCO, and an agent cannot make it for him |

## Consequences

**Easier:**

- The maintainer's work per pull request is one merge command, or one confirmation per day for every class A pull request together. Updating a branch from `main` costs him nothing.
- A decision takes one read of one slide and a one-letter reply, and it can be answered from a phone.
- The backlog keeps moving while decisions wait: the Lead works reversible items on its own recommendation and other items while a one-way door is open.
- The `dco` check on `main` makes an uncertified merge visible and stops its attestation.

**Harder:**

- Certification moves to the merge. The maintainer certifies with the merge, so merging a class B or C pull request without reading it certifies unread code.
- The `dco` check changes in both repositories, and its behaviour on `main` is new. A merge made in the GitHub web interface passes only if the squash message gets the sign-off. *Assumption, not checked:* the organisation's setting that requires sign-off on web-based commits adds it to web squash merges; if it does not, the check on `main` fails, which shows it.
- The class rules are a list that must stay current. A path missing from class C would let a security-relevant change through as class B; classifying unknown paths as C limits this.
- The Lead acts on its own recommendation for reversible changes, so some work is done that the maintainer will reverse.
- A signature by the maintainer's key no longer shows that he made the commit, only that it was made on his workstation (decision 8). A Lead that runs anywhere else, such as an unattended loop in the cloud (ADR-0007), has no key, so its pull requests stay blocked until the maintainer re-signs them with `make signoff`.
- The limits on the Lead stay procedural until option D exists. The Lead acts under the maintainer's account, so GitHub cannot tell its actions from his. This was already true for the Lead in the cloud and is now recorded for the Lead on the workstation too.
