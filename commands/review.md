---
description: Get an independent cross-model review of the current diff from Antigravity (Gemini), then reconcile as the final judge.
argument-hint: "[--adversarial] [scope: paths or git range]"
---

Use Antigravity (`agy` / Gemini) as an **independent, different-model reviewer** of the
current changes, then reconcile the findings yourself (you are the final judge).

Scope/flags: $ARGUMENTS

Do this:
1. Capture the diff: `git diff` (or the range/paths in the scope above; default to
   uncommitted + last commit if unspecified).
2. Delegate the review to agy (`pro` tier = Gemini Neon High, falling back automatically through legacy Gemini 4 Neon, Carbon, Argon, and 3.1 Pro on plans or older agy versions without Neon) — pipe the diff in on stdin with `--read-only`:
   `git diff | agy-delegate --read-only --tier pro -`
   (This runs as YOU, the conductor. The `antigravity-delegate` subagent cannot pipe —
   its PreToolUse gate refuses every pipeline since GHSA-hwv2-vjgj-8rcv, because `git`
   with arbitrary arguments executes arbitrary commands and `cat` feeding the wrapper
   ships any file to the external model. If you delegate this step, pass `--read-only --dir .`.)
   with an instruction to find correctness/security/performance bugs, be skeptical, and
   list each as `file:line — issue`. If `--adversarial` is set, also have it challenge the
   design decisions and tradeoffs, not just line bugs.
3. **Reconcile**: for each finding, corroborate it against the actual code. Drop false
   positives; keep what's real. Agreement across two model families is a stronger signal;
   disagreement is a prompt to look closer.
4. Report the reconciled findings (most severe first) and your verdict.
