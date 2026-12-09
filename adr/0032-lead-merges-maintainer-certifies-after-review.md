---
type: adr
subject: The Lead merges green pull requests into main itself, and the maintainer certifies everything merged since his last certification at once, after his review, with one signed tag; nothing is released before that
artifact: adr
status: accepted
owner: "@atterdag"
concepts: [ai-assisted-development, governance, dco, code-review, release]
tags: [adr, process]
sources: ["0004-agent-roles.md", "0006-attested-quality-gates-and-releases.md", "0031-lead-works-under-standing-rules.md", "https://developercertificate.org/", "https://github.com/LinuxHello/linux-hello/issues/546", "https://github.com/LinuxHello/linux-hello/blob/main/AGENTS.md#certification-under-the-dco"]
date: 2026-12-09
---

# ADR-0032: The Lead merges; the maintainer certifies after his review, once for everything merged since the last time

## Status

Accepted, 2026-12-09: option A, decided by the maintainer on [linux-hello#546](https://github.com/LinuxHello/linux-hello/issues/546). Amends [ADR-0004](0004-agent-roles.md), which says the Lead does not merge, and [ADR-0031](0031-lead-works-under-standing-rules.md), decision 1, which certifies each pull request when the maintainer merges it.

## Context

Since ADR-0031, one step is left for the maintainer on every pull request: he runs `make merge`, which squash-merges it and adds his `Signed-off-by:` to the squash commit. That line is his certification under the [Developer Certificate of Origin](https://developercertificate.org/) (DCO), a short statement that the contributor has the right to submit the code. The `dco` check on `main` refuses a commit without it.

That one step still makes him the bottleneck. He has asked the Lead, Claude, to merge too, and he will review the whole code base for security afterwards.

The Lead can merge: it works under his GitHub account. It cannot write his `Signed-off-by:`. That line is his personal statement, and the Lead writing it would be signing his name (ADR-0031, option E). So the DCO certification has to move from each merge to a later act of his.

## Decision

**The Lead squash-merges green pull requests into `main`. The maintainer certifies everything merged since his last certification at once, after his review, with one signed tag. Nothing is released before that (option A).**

1. **The Lead merges.** With `make lead-merge PR=<n> [REPO=<repo>]` in linux-hello-workstation, the Lead squash-merges a pull request that is open, not a draft, not from a fork, and that GitHub reports as ready to merge (every required check green). The squash commit carries the pull request's `Assisted-by:` trailers and no `Signed-off-by:`. The maintainer can still merge with `make merge`, which adds his sign-off as before.
2. **`main` accepts the Lead's merges as awaiting certification.** The `dco` check on `main` passes a new commit that carries a `Signed-off-by:` or an `Assisted-by:` trailer. A commit with neither still fails it, and `quality-gate` then makes no attestation.
3. **The maintainer certifies a range, after his review.** `make certify [REPO=<repo>]` lists the commits on `main` since the last certification tag that carry no `Signed-off-by:`. It then creates a signed annotated tag `dco-certified-<date>` at that `main` commit and pushes it. The tag message lists the commits and ends with his `Signed-off-by:`. A tag covers every commit it reaches. Only he runs it; the Lead never creates or moves such a tag.
4. **A release requires certification.** linux-hello's release workflow refuses to release a commit unless every commit it reaches carries a `Signed-off-by:` or is reached by a `dco-certified-*` tag (`dco-check.sh certified`). Uncertified code can be on `main`, but it cannot be released.
5. **What stays with the maintainer:** the certification, tags and releases, accepting ADRs, the one-way doors of ADR-0031, and repository settings. The pull requests that change this process itself, the `dco` check, the release gate and the merge tools, are his to merge.

*Example.* During a week the Lead merges twenty pull requests; each lands on `main` as a squash commit with `Assisted-by: Claude Code (…)`. On Friday the maintainer reviews `main` and runs `make certify`. It lists the twenty commits and pushes the signed tag `dco-certified-2026-12-12` with his `Signed-off-by:`. A release tag on any of those commits now passes the release gate. A pull request the Lead merges on Saturday is not covered until the next `make certify`.

### Options

| Option | Gain | Cost |
| :-- | :-- | :-- |
| **A. The Lead merges to `main`; the maintainer certifies a range later with one signed tag** (chosen) | Nothing waits for the maintainer; `main` is always current; one act after the review | Code on `main` is uncertified until the tag; the `dco` check, ADR-0004, ADR-0031 and the agent rules change; a certification after the fact is unusual |
| B. The Lead merges into a branch `next`; after his review the maintainer certifies and merges `next` into `main` once | `main` holds only certified code, and the DCO process does not change | `main` lags behind `next`; the work lands on `main` as one squashed commit; CI runs twice |
| C. Keep `make merge` per pull request | No change | The maintainer stays the step every pull request waits for |
| D. The Lead adds the maintainer's `Signed-off-by:` | No change to the checks | Not possible: it would sign his name to a statement he has not made |

## Consequences

**Easier:**

- The backlog moves without the maintainer: a green pull request is merged by the Lead in the same working session.
- The maintainer reviews `main` as a whole, at a time he chooses, and certifies it in one act.
- Releases stay as safe as before: a release still needs the quality-gate attestation (ADR-0006), and now also the certification.

**Harder:**

- `main` can hold code that nobody has certified or read. Until his review, the maintainer must treat `main` as unreviewed, and no release, tag or package may come from it.
- The Lead merges with the maintainer's account, so GitHub records his merges as the maintainer's. Which ones the Lead made shows only in the `Assisted-by:` trailer and in the absence of a `Signed-off-by:`.
- A certification after the fact covers everything the tag reaches. If the maintainer certifies without reading part of it, that part is certified unread. This is the risk of ADR-0031 decision 1, moved from each merge to the review.
- The certification rests on the tag being his. *Assumption, checked only in configuration:* the tag ruleset requires signed tags and lets only repository administrators create them. The release gate does not verify the tag's signature itself.
- The Lead, merging, can now change what reaches `main` without the maintainer seeing it first. A merge it should not have made is undone with a revert commit, which the Lead also merges, and which the next certification covers too.
