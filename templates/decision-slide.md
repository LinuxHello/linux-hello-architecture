---
type: template
subject: One-slide decision for the maintainer (ADR-0031, decision 5)
artifact: decision-slide
status: active
owner: "@atterdag"
concepts: [decision-making, governance]
tags: [template, process]
sources: ["../adr/0031-lead-works-under-standing-rules.md"]
date: 2026-12-09
---

# {{question, ending in a question mark}}

**Recommendation: {{letter}}. {{one sentence: what to do}}**

| | |
| :-- | :-- |
| **Situation** | {{what is true today, at most two lines}} |
| **Complication** | {{why it cannot stay that way, at most two lines}} |
| **Resolution** | {{what the recommendation does, at most two lines}} |

| Option | Gain | Cost |
| :-- | :-- | :-- |
| **{{letter}}. {{name}}** (recommended) | {{main gain}} | {{main cost}} |
| {{letter}}. {{name}} | {{main gain}} | {{main cost}} |

**Door:** {{one-way: the Lead waits for your reply | two-way: the Lead acts on the recommendation now; reply with another letter to reverse it}}

**Reply with one letter.** Details: {{links to the ADR, pull request or issue}}

<!--
Rules for the Lead (ADR-0031):
- Exactly one slide: it fits one screen without scrolling. Two to four options.
- The recommendation comes first and names one letter. No "it depends".
- Situation, Complication and Resolution in plain words, at most two lines each.
- Each option has one gain and one cost, in the reader's terms, not the implementation's.
- Post it as an issue in LinuxHello/linux-hello labelled `decision`, the question as its title.
- Record the reply in the issue, act on it, and close the issue.
-->
