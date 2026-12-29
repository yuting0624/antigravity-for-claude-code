# Troubleshooting

Symptom-first guide to every problem reported so far. **Start by running `agy-doctor`**
(or `/antigravity:setup` inside Claude Code) — it diagnoses most of the below and prints
the plugin version, agy version/auth route, and platform warnings.

---

## exit 11: Policy block (`CONSUMER_OAUTH_BLOCKED`) or Terms of Service 403 (`TOS_BLOCKED`)

**Cause:**
- **`CONSUMER_OAUTH_BLOCKED` (opt-in policy `AGY_BLOCK_CONSUMER_OAUTH=1`):** Per
  [Antigravity Additional Terms §6](https://antigravity.google/terms) and the
  [Antigravity FAQ](https://antigravity.google/docs/faq) (retrieved `2026-12-01`),
  *"running the unmodified Antigravity harness through its supported interfaces—such as
  wrapping it with a third-party UI (e.g., via agent client protocol), calling it as a
  tool or subagent from another harness, using the Antigravity CLI in headless mode, or
  configuring it through supported customization and extension mechanisms...—is
  permitted."* Since **`v0.32.2`** (**behavior change from `v0.32.0–v0.32.1`**), Consumer
  OAuth is **allowed by default**. You only hit `CONSUMER_OAUTH_BLOCKED` when
  `AGY_BLOCK_CONSUMER_OAUTH=1` (or `true`/`on`) is set in your environment to enforce a
  corporate Google Cloud / Gemini API key / Enterprise Gateway policy: `agy-delegate`,
  `agy-handoff`, and `agy-job start` inspect auth metadata without reading OS Keychain
  secrets (probing `python3` / `python` / `py -3` with a pure-POSIX shell fallback) and
  fail closed synchronously with **`exit 11`** (`AGY_SIGNAL CONSUMER_OAUTH_BLOCKED`,
  creating no background job) when high-confidence Consumer OAuth is detected.
- **`TOS_BLOCKED` (runtime HTTP 403 `"violation of Terms of Service"`):** Still classified
  as non-retryable **`exit 11`**. Per the Terms & FAQ as of `2026-12-01`, extracting/reusing
  Antigravity OAuth tokens directly inside third-party software outside the official `agy`
  runtime, modifying/bypassing the runtime or repurposing `agy` as a raw model proxy for
  an external agent loop or inference backend, and sharing/pooling/reselling entitlements
  remain prohibited; *"Violations may result in suspension of your Antigravity access with
  an appeal path for re-enablement. This will have no impact on your broader Google
  account."*

**Fix:**
- **If `AGY_BLOCK_CONSUMER_OAUTH=1` is set by mistake** and personal Consumer OAuth is
  permitted in your environment, unset `AGY_BLOCK_CONSUMER_OAUTH` in your shell or
  `~/.claude/settings.json` `env` (or export `AGY_ALLOW_CONSUMER_OAUTH=1` as a human-only
  shell override when `AGY_BLOCK_CONSUMER_OAUTH=1` is inherited; both are intentionally
  environment-only — never CLI flags — so Claude and the `antigravity-delegate` subagent
  cannot alter policy automatically).
- **If you hit a runtime HTTP 403 (`TOS_BLOCKED`)**: verify you are running an unmodified
  `agy` binary without credential extraction or proxying, use Antigravity's appeal path for
  re-enablement if needed, or switch to one of the Google Cloud / API-key routes below.
- **Or switch to a Google Cloud / API-key route:**
  1. **Google Cloud project OAuth (Pay As You Go or Gemini Enterprise):**
     Run `agy` interactively → `/logout` → choose **`2. Use a Google Cloud project`** →
     **`1. Continue with Google Cloud`** → **`2. Pay As You Go`** or **`1. Subscriptions`**
     (Gemini Enterprise).
  2. **Vertex AI Application Default Credentials (headless / VM / CI):**
     ```bash
     gcloud auth application-default login   # or use an attached Google Cloud VM service account
     export AGY_ADC_AUTH=true                # accepted values: true, 1, on (not "yes")
     export GOOGLE_CLOUD_PROJECT=<your-gcp-project-id>
     export GOOGLE_CLOUD_LOCATION=global
     ```
  3. **Gemini API key** (governed by the [Gemini API Additional Terms](https://ai.google.dev/gemini-api/terms); standard API terms such as Unpaid vs. Paid data handling, EEA/UK/CH Paid requirement, and non-distillation / key security apply):
     Add `{"modelProvider": "gemini"}` to `~/.gemini/antigravity-cli/settings.json` **and**
     export `GEMINI_API_KEY=<key>`. Per [Antigravity CLI install docs](https://antigravity.google/docs/install),
     setting `GEMINI_API_KEY` alone without `"modelProvider": "gemini"` has no effect — `agy`
     continues using OAuth, and `agy-doctor` warns explicitly when it sees that trap.
  4. **Lightweight stateless API-key calls without Google Cloud setup:**
     Use the official [`google-gemini/gemini-api-cli`](https://github.com/google-gemini/gemini-api-cli)
     (`gemini-api install-skill --agent claude-code`).

---

## "`/scripts/agy-delegate.sh: No such file or directory`" or `$CLAUDE_PLUGIN_ROOT` is empty

**Cause:** you're on a plugin version < 0.14.0. `$CLAUDE_PLUGIN_ROOT` is only substituted
inside structured config (hooks/MCP) — it is **not** exported to the shell commands the
model runs, so marketplace installs saw an empty path ([#11](https://github.com/yuting0624/antigravity-for-claude-code/issues/11),
[#15](https://github.com/yuting0624/antigravity-for-claude-code/issues/15)).

**Fix:** update — since 0.14.0 everything is invoked by bare names (`agy-delegate`,
`agy-handoff`, `agy-job`, `agy-doctor`, `agy-cost-compare`) on the plugin's `bin/` PATH:

```
/plugin marketplace update antigravity-for-claude-code
/reload-plugins
```

---

## Windows: delegation hangs, or exits 12 (TIMEOUT) with a 0-byte log

**Cause (upstream, not the plugin):** on native Windows, headless `agy` needs a real
console (ConPTY). When the plugin runs it as a child process with redirected stdio there
is no console, and agy v1.0.x can hard-hang before producing any output
([#6](https://github.com/yuting0624/antigravity-for-claude-code/issues/6)).

**"But agy works when I type it in my terminal!"** — yes: typed directly, agy has a real
console (interactive mode). Invoked by the plugin, it runs headless (no console). That's
the difference, not Windows vs the plugin.

What the plugin does about it: a wall-clock guard (`timeout`/`gtimeout`) turns the hang
into a clean **TIMEOUT (exit 12)** instead of a freeze, and `agy-doctor` reports "headless
hang" instead of the misleading "not authenticated".

**Fix: use WSL** (fully supported):
1. `wsl --install` (one-time; reboot)
2. Install Claude Code **and** the Antigravity CLI *inside* WSL; authenticate agy there
   (`agy models` should list models)
3. Keep your repo on the WSL Linux filesystem (`~/project`), **not** `/mnt/c/...`
4. Run `/antigravity:setup` from WSL — it should go green

---

## Everything hangs forever, and `/antigravity:setup` says the CLI is broken

**Symptom:** `agy models` and every delegation never return. `agy-doctor` reports a hung or
unauthenticated CLI — but typing `agy models` yourself works fine. macOS and Linux, not just
Windows.

**Cause:** you have **stdio MCP servers configured** and a plugin build older than 0.22.1
([#37](https://github.com/yuting0624/antigravity-for-claude-code/issues/37)). agy's stdio MCP
children **inherit its stdout and outlive agy**. A shell command substitution only returns
once *every* holder of the pipe's write end closes it, so `OUT="$(agy ...)"` waits forever on
children that are still alive. The wall-clock guard cannot rescue this: `timeout` kills
`agy`, not the grandchildren.

The one-line test, from the original report — same machine, only the config changed:

```bash
# stdout to a FILE — returns in ~6s
timeout 60 agy -p "Reply with exactly: PONG" > /tmp/out.txt 2>/dev/null </dev/null

# stdout to a PIPE (what the wrappers used to do) — hangs
timeout 90 bash -c 'O="$(timeout 60 agy -p "Reply with exactly: PONG" 2>/dev/null)"' </dev/null
```

**Fix: update to 0.22.1 or later.** agy's stdout now goes to a temp file, which children
inherit harmlessly. Check with `agy-doctor` (it prints the plugin version).

### It still hangs on 0.22.1+

Then it is a **different mechanism**, and one the plugin cannot fix: agy waits on its MCP
servers at startup, so a server that never finishes connecting blocks `agy` itself — this
reproduces even with stdout on a file. `agy-doctor` now tells you how many stdio MCP servers
you have when `agy models` times out.

To confirm, check agy's log (`~/.gemini/antigravity-cli/log/cli-*.log`) for a server that
never reports ready, or move `~/.gemini/config/mcp_config.json` aside temporarily. Note agy
loads MCP servers from **two** places — that file and `~/.gemini/config/plugins/*/mcp_config.json`.

## WSL: delegation works but is absurdly slow (20s+ for trivial calls)

**Cause:** your repo lives on a Windows mount (`/mnt/c/...`). agy reads `--dir` workspaces
over WSL's 9p bridge, which is ~10x slower than native FS.

**Fix:** move the repo into the WSL Linux filesystem (e.g. `~/projects/...`). Both the
wrapper and `agy-doctor` warn when they detect this.

---

## agy says "done" but wrote no files (or wrote them somewhere else)

**Cause:** write tasks need write permission, and headless agy's behavior depends on version and whether `Auto` mode is active. Prior to `agy 1.5.7` (and whenever `Auto` mode is inactive or `--read-only` / `request-review` is set), **an ungranted write leaves your workspace untouched**; what varies is
whether the run admits it ([#10](https://github.com/yuting0624/antigravity-for-claude-code/issues/10)):
- pre-1.1.0: only *describes* the edits
- 1.1.0–1.1.2: writes to its **own scratch dir** (`~/.gemini/antigravity-cli/scratch/`)
- 1.1.3–1.1.1x: **soft-denies** — rc 0, empty stdout, a stderr notice naming the allow-rule
- by **1.1.13** (through 1.1.19): **hard error** — the run fails (rc 1) with `permission check failed for
  write_file "...": user denied permission for write_file(...)`. Same cause, different
  shape, and none of the older wording. The wrapper classifies both as **exit 15**; a
  plugin before 0.24.0 reports the hard one as a bare `agy exited 1` instead
- **1.1.20 onward: soft again.** agy's changelog stops counting permission denials as run
  failures. Measured on 1.1.25: rc 0, an empty response (even when the prompt asks for
  text around the write — agy drops the reply), and on stderr `jetski: no output produced
  — a tool required the "write_file" permission that headless mode cannot prompt for, so
  it was auto-denied. Add an allow-rule under permissions.allow in settings.json (e.g.
  write_file(<target>)). Alternatively, re-run with --dangerously-skip-permissions to
  auto-approve all tools.` The wrapper's soft-deny route catches it — **exit 15** in both
  structured and plain-text mode
- **1.1.27 onward: the envelope names the tool.** `denied_actions: [{"action":"write_file",
  "display_name":"WriteToFile"}]` alongside the same rc 0 / empty response / notice
  (measured on 1.2.0). The wrapper reads that first and says `denied: write_file` in its
  message and in `AGY_SIGNAL`. 1.1.28 also made URL reads ask first, so a fetch without a
  grant is denied the same way (`read_url`; the narrow rule is `read_url(<target>)`)
- **1.5.7 onward (`Auto` mode default when OS sandbox is active, per `agy` release notes):** unflagged `agy` defaults to **`Auto` mode**, which auto-approves workspace edits and vetted/sandboxed commands (`1.5.7+`), outside-workspace `read_file` (`1.5.14+`), and outside-workspace VCS-repository or additive `write_file`/`edit_file` (`1.5.16+`), while still denying unvetted/destructive commands and non-VCS non-additive outside writes (exit `15`). On **`agy 1.5.19+`**, when `-p --mode auto` cannot initialize the OS sandbox — for example on Linux hosts with `kernel.apparmor_restrict_unprivileged_userns = 1` (unconfined process), `user.max_user_namespaces = 0`, or `kernel.unprivileged_userns_clone = 0` — `agy` emits `warning: --mode auto is not available: <reason>; continuing in the default mode.` on stderr and runs in the default permission mode instead (so ungranted writes/commands may be denied with exit `15` unless covered by `permissions.allow`, `--mode accept-edits`, or `--yolo`). Conversely, if you want a workspace read-only run on `1.5.7+`, pass **`--read-only`** (`agentMode: ""`, `allowNonWorkspaceAccess: false`, `request-review`, `ask: ["write_file(*)","command(*)"]`; incompatible with `--yolo`, `--settings`, or `--mode accept-edits|auto` — measured on Linux with `agy 1.5.16` to deny external-Git `write_file` and non-workspace host `read_file` with exit `15` even when `settings.json` sets `"allowNonWorkspaceAccess": true`, though `agy` still permits `read_file` under `/tmp`)

**Fix:**
- **For a file write, add an allow-rule — the narrower fix.** In
  `~/.gemini/antigravity-cli/settings.json`, under `permissions.allow`, add
  `write_file(<dir>)`. It matches **recursively beneath `<dir>`** and needs no flag.
  This is the rule agy's own denial message is naming. Confirmed on agy 1.1.9 by a
  controlled A/B ([#37](https://github.com/yuting0624/antigravity-for-claude-code/issues/37));
  a glob form (`write_file(/path/**)`) was reported *not* to match.
  **Substitute a real path for `<dir>`** — and if the rule is in place and the write is
  *still* denied, suspect the rule before suspecting agy. An entry agy cannot parse
  grants nothing on any version, which is exactly this exit 15 with the rule sitting
  right there in the file. Only one shape of mistake is version-sensitive, and it is not
  this one: a `command(...)` rule naming no command — `command(time)`, a comment-only
  entry, `()` — matched **every** command before **1.1.11** and silently auto-approved
  anything the agent ran. Run `agy-doctor`: it validates each entry and reports the
  consequence that actually applies to yours.
- **Or pass `--yolo`** — the wrapper's flag, sent to agy as `--dangerously-skip-permissions`
  (agy 1.1.25 rejects a literal `--yolo`) — works across all agy versions,
  but auto-approves **all** tools, not just the write. Required anyway for Vertex AI Search / terminal when no rule covers them (for read-only web / URL research on `agy ≥ 1.4.10`, prefer `--read-only --allow-url` instead of `--yolo`; since agy 1.1.28 URL reads ask first, or add a `read_url(<target>)` rule). (`--mode accept-edits` is version-dependent: on `agy ≥ 1.5.7`, it grants in-workspace `write_file`/`edit_file` while keeping terminal commands gated; on `agy 1.1.13–1.5.6`, `--mode accept-edits` was NOT a headless write grant and denied writes just like a plain call. Earlier notes here said "soft-denied on 1.1.3"; on a build before 1.1.12 where `--mode` was ignored headless, that observation could not tell a denial apart from the flag doing nothing.)
- Claude Code may prompt for (or in auto-mode, block) `--dangerously-skip-permissions` —
  approve it, or pre-allow `Bash(agy-delegate*)` in your permission settings.
- Run write tasks on a **dedicated branch**. `--sandbox` is *not* containment: Measured on macOS with agy 1.1.19: with `--yolo`, `--sandbox` changed nothing — a write to an absolute path OUTSIDE `--dir` succeeded (rc 0), `id` ran and returned a real uid, and `curl https://example.com` returned 200. agy's own help says "terminal restrictions"; whatever it restricts, it is not those, and not in this combination. Not tested on Linux.
- **Always verify files actually changed in your workspace** (`git status`) — never trust
  the self-report. The wrapper maps BOTH denial shapes — the soft deny (1.1.3+, and again
  from 1.1.20; measured on 1.1.25) and the 1.1.13 hard error — to **exit 15**, so you get
  an actionable message instead of a bare "empty output" or "agy exited 1".
- Long write tasks can exceed Claude Code's ~2-min synchronous Bash limit → run them as a
  background job: `ID=$(agy-job start --tier pro --dir . "<task>")`, then
  `/antigravity:status`, `/antigravity:result <id>`, or `/antigravity:cancel <id>` (since 0.31.1, `agy-job cancel` terminates the full descendant process tree — measured live on Linux, CI-tested with stubs on macOS `/bin/bash 3.2`, and stub-tested for Windows Git Bash `ps -e` + `taskkill /T /F` from [#117](https://github.com/yuting0624/antigravity-for-claude-code/issues/117); `SIGSTOP` parent-freeze against hand-off respawn and `ps -p` PID-reuse checks apply on POSIX and degrade to top-down `taskkill /T /F` + `kill -0` on Git Bash/BusyBox — and records `state=cancelled`; `agy-job result` exits `2` while running and exits `0` once finished or cancelled, printing `[exit rc=...]` or `[cancelled]` on stderr; interactive sessions only).

---

## Exit codes & `AGY_SIGNAL`

On classifiable failures the wrapper prints a machine-readable line to stderr:
`AGY_SIGNAL {"status":"...","reason":"...","model":"...","retry":"..."}`

| exit | meaning | what to do |
|---|---|---|
| 0 | success | — |
| 1 | usage error (incl. conflicting flags such as `--read-only`/`--allow-url` combined with `--yolo`, `--settings`, or `--mode accept-edits|auto`, or `-c`/`--continue` combined with `-r`/`--resume`/`--conversation`) | fix the conflicting or invalid flags (`agy-delegate --help`) |
| 2 | agy failed (unclassified, incl. `agy 1.5.11+` `error: ... not available with a Gemini API key` on commands unsupported under `GEMINI_API_KEY`, and `agy 1.5.20+` fail-fast `conversation "<id>" not found` when `-r`/`--resume`/`--conversation` names an unknown or cleaned ID instead of silently starting a fresh conversation) | read the stderr it relayed (for unknown `-r` IDs, check `agy conversations list` or drop `-r`) |
| 3 | agy returned empty output | retry; check model availability (`agy models`). Before agy 1.1.18 a dropped agent stream also landed here as a false clean success; from 1.1.18 it exits non-zero (exit 2 here) — per agy's changelog, not reproduced |
| 4 | verification still failing after the allowed fix-ups (`agy-handoff` only) | read the failing verification output in the report; re-run with a sharper requirement or take over |
| 6 | a named `--tests` file was modified by the executor (`agy-handoff` only) | reject the result (`git checkout -- <tests>`) and re-run stating why the test is right |
| 10 | quota / rate limit (incl. Google AI credits, Vertex / Gemini API spend-cap or prepay exhaustion on agy ≥ 1.2.12, and `agy 1.5.17+` Gemini Enterprise prepaid wallet exhaustion `"Your organization's prepaid balance is insufficient..."` / `RESOURCE_EXHAUSTED`; since `agy 1.5.10`, transient rate limits back off up to `4m` while spend-cap, prepaid-balance, and enterprise weekly-quota exhaustion fail immediately without retrying) | wait or top up credits / prepaid balance / raise spend cap, then resume the same conversation with `--continue` (or `-r <id>` / `--resume <id>`) |
| 11 | auth / policy blocked — `AUTH_REQUIRED` (not signed in, or `"modelProvider": "gemini"` without `GEMINI_API_KEY`), opt-in pre-flight `CONSUMER_OAUTH_BLOCKED` (when `AGY_BLOCK_CONSUMER_OAUTH=1` is set and Consumer OAuth / Workspace `1. Google OAuth` is detected), or runtime HTTP 403 `TOS_BLOCKED` (`"violation of Terms of Service"`, non-retryable; Antigravity access only with an appeal path) | run `agy` to sign in (or `agy` → `/logout` → `2. Use a Google Cloud project` for Workspace/Vertex billing; `agy acp --login` over SSH — on macOS over SSH, `agy 1.5.16+` reuses an unlocked login Keychain and falls back to `~/.gemini/antigravity-cli/antigravity-oauth-token` when locked), export `AGY_ADC_AUTH=true`, set `{"modelProvider": "gemini"}` + `GEMINI_API_KEY`, or unset `AGY_BLOCK_CONSUMER_OAUTH` if personal Consumer OAuth is permitted (see the `exit 11` section above) |
| 12 | timeout (agy's own, the wall-clock guard, or — agy 1.1.28+ — a `--print-timeout` that expired mid-turn or while waiting on background tasks: agy 1.1.28–1.4.x returns the **partial** reply with rc 0, and agy 1.5.0+ exits 3 with `finished_reason: "print_timeout"` / `AGY_ERROR` `"reason":"print_timeout"`; the wrapper prints any partial reply and exits 12. Note `agy 1.5.10+` raises rate-limit retry backoff up to `4m` and silent-thinking stream idle timeout to `10m`, which can exceed the `5m` read-run default — pass `--timeout 15m` when needed, and on `agy 1.5.15+` use `AGY_CLI_AUTO_COMPACT_OVERRIDE` — raw tokens, `K`/`M`, or `%` — to tune automatic context compaction. In `agy-handoff`, exit 12 is returned when an executor call timed out and verification also failed — if the tests pass despite a timed-out turn, `agy-handoff` exits 0. Not a timeout: a complete JSON `SUCCESS` reply after which agy never exits — agy 1.4.4, [antigravity-cli#1313](https://github.com/google-antigravity/antigravity-cli/issues/1313) — is printed, warned about on stderr, and exits 0 once the wall-clock guard kills agy) | raise `--timeout` (e.g. `--timeout 15m`), narrow the task, or `--continue` / `-r <id>` the same conversation; on Windows see the hang section above |
| 13 | agy not on PATH | install the Antigravity CLI |
| 14 | model unavailable | the `--model` / `tier_*` / `default_model` name isn't in `agy models` or isn't entitled in this plan/project/location (agy ≥ 1.1.2 hard-fails instead of silently downgrading; note `agy 1.6` dropped `"4"` from display names, e.g. `Gemini Neon (High)` instead of `Gemini 4 Neon (High)`, and uses `(Extra High)` instead of `(XHigh)` on Vertex AI ADC / GCP PayGo routes). An **unremapped** tier (`pro`, `neon`, `carbon`, `flash`, `flash-lo`/`lite`, `helium`, `hydrogen`, `argon`) automatically resolves plan-entitled and legacy-name fallbacks (`pro`/`neon`: `Gemini Neon (High)` → `Gemini 4 Neon (High)` → `Gemini Carbon (High)` → `Gemini 4 Carbon (High)` → `Gemini Argon (High)` → `Gemini 4 Argon (High)` → `Gemini 3.1 Pro` → `Gemini 3.1 Pro (High)` → `Gemini 3.1 Pro (Low)` → `Gemini Hydrogen (High)` → `Gemini 4 Hydrogen (High)` → `Gemini Helium (High)` → `Gemini 3.8 Flash (High)`; `flash`/`hydrogen`: `Gemini Hydrogen (High)` → `Gemini 4 Hydrogen (High)` → `Gemini Helium (High)` → `Gemini 3.8 Flash (High)` → `Gemini 3.7 Flash (High)` → `Gemini 3.6 Flash (High)` → `Gemini 3.5 Flash`; `flash-lo`: `Gemini Hydrogen (Low)` → `Gemini 4 Hydrogen (Low)` → `Gemini Helium (Low)` → `Gemini 3.8 Flash (Low)` → `Gemini 3.5 Flash Lite` → `Gemini 3.7 Flash (Low)` → `Gemini 3.1 Flash Lite`; `helium`: `Gemini Helium (High)` → `Gemini Hydrogen (High)` → `Gemini 4 Hydrogen (High)` → `Gemini 3.8 Flash (High)` → …; on `--effort xhigh|max`, both `(XHigh)` and `(Extra High)` are tried, followed by the same family's `(High)` variant before switching model families): on `agy 1.5.x`–`1.6.x`, it parses the 1-column display-name `Available models:` block from the error output to jump directly to the first entitled candidate in a single retry (or exit 14 immediately if none match), and caches the resolved model for 6 hours in `~/.cache/antigravity-claude/tier-models-v1.tsv` keyed by `(agy binary stat, OAuth presence bit, settings.json & onboarding.json POSIX cksum, auth env, tier)` (also pre-seeded by `agy-doctor`). Explicit `tier_*` remaps and `--model` never switch to another model (only the `(XHigh)`/`(Extra High)` label synonym may be retried when `--effort` rewrote the suffix, without writing to the tier cache) — run `agy models` and fix the name (note: on Consumer OAuth, legacy 3P `Claude Sonnet 4.6`, `Claude Opus 4.6 (Thinking)`, and `GPT-OSS 120B` sunset on **2026-11-30** in favor of paid Pro/Ultra `Claude Sonnet 5.5` / `Claude Opus 5.5`; for Google Workspace accounts missing Neon/Hydrogen/Helium/Carbon under OAuth, see below) |
| 15 | permission denied | a tool needed permission headless — **both** shapes: the soft deny (rc 0, empty stdout, `auto-denied` on stderr — agy 1.1.3+, and again from 1.1.20, measured on 1.1.25) and 1.1.13's hard error (rc 1, `user denied permission`); since 1.1.27 the tool is named in the envelope's `denied_actions` (measured on 1.2.0), with a diagnostic stderr/error tool-name fallback when `denied_actions` is empty. Add a `permissions.allow` rule covering the target, or pass `--yolo`; if `--yolo` was already passed (`policy_blocked`, agy 1.5.2+), a Gemini Enterprise admin policy or `permissions.deny` rule overrode it — keep targets inside `--dir` or check `agy-doctor` (`agy-doctor` also surfaces MDM `pluginControls.pluginsDisabled` / `marketplaceDisabled`, where built-in plugins stay active on `agy 1.5.16+`) |
| 16 | CLI flag/option error (`agy-delegate`: `CLI_FLAG_ERROR`) · python3 not on PATH (`agy-migrate`) | in `agy-delegate` / `agy-handoff` / `agy-job`, `agy` rejected a CLI flag or option value (e.g. invalid `--settings` JSON, invalid `--json-schema`, or an unknown flag — check the relayed stderr and `agy --help`; classified ahead of permission/timeout matching so `Usage of agy:` never misreports as exit 15 or 12); in `agy-migrate`, install python3 (`brew install python3`) |
| 17 | one or more migration steps failed (`agy-migrate` only) | read the named steps; the run is still revertible with `agy-migrate --uninstall --apply` |
| 18 | prerequisite missing (`agy-migrate` only) | no Claude Code config dir; agy has never been run; or `--include-repos` was passed with no `git` on PATH (git is what decides which directories are repositories — install it, or drop the flag) |

---

## exit 15 on a read-only prompt (Gemini 3.8 Flash High + `--digest`)

**Cause:** the digest contract asks for "findings / decisions / errors", and given a
prompt with nothing to inspect — a bare "reply OK" ping — 3.8 High runs a *command* to
find something to report. Headless without a grant that is a denial: measured on agy
1.1.25, 6 of 7 runs (3.7 High 0 of 3, 3.8 Medium 1 of 6, 3.8 High without `--digest`
0 of 2; rewording the contract to scope tool use changed nothing, 3 of 3). Given a real
task — a file behind `--dir`, or code pasted into the prompt — 3.8 High answered 6 of 6.

**Fix:** give it a task, or drop `--digest` for a ping. `--yolo` here would grant a
command the task never needed.

---

## Google Workspace OAuth login only lists ~6 models (no Gemini Neon / Hydrogen / Helium / Carbon / Argon)

**Symptom:** signing in to `agy` with a Google Workspace account shows only starter models in `agy models` (e.g. `Gemini 3.8 Flash (High/Medium/Low)` — no `Gemini Neon`, `Gemini Hydrogen`, `Gemini Helium`, `Gemini Carbon`, or `Gemini Argon`; note that on Consumer OAuth, legacy 3P models `Claude Sonnet 4.6`, `Claude Opus 4.6 (Thinking)`, and `GPT-OSS 120B` sunset effective **2026-11-30**, with paid Google AI Pro / Ultra plans moving to `Claude Sonnet 5.5` and `Claude Opus 5.5`), even when `~/.gemini/antigravity-cli/settings.json` already configures `"gcp": {"project": "<project>", "location": "global"}` or Google Workspace licenses are assigned.

**Cause** (observed manually on Linux with `agy 1.5.9` by inspecting `antigravity-oauth-token` and CLI logs):
- Choosing **`1. Google OAuth`** during interactive login stores a consumer OAuth token (`"auth_method": "consumer"` in `~/.gemini/antigravity-cli/antigravity-oauth-token`). Observed on `agy 1.5.9`, consumer OAuth ignores `settings.json`'s `"gcp"` block at runtime (it only pre-fills interactive Google Cloud setup prompts), and Google Workspace accounts cannot subscribe to consumer Google One AI Pro / Ultra plans — so they resolve to Antigravity's starter quota regardless of Google Workspace Admin Console licenses (even Workspace AI add-ons do not unlock Gemini Neon/Hydrogen/Helium/Carbon on the consumer OAuth path).
- While running unmodified `agy -p` under personal Consumer OAuth is permitted by the `2026-12-01` [Antigravity Terms §6](https://antigravity.google/terms) update (and allowed by default since `v0.32.2`), Google Workspace users still need Google Cloud project auth (`2. Use a Google Cloud project`), Vertex AI ADC (`AGY_ADC_AUTH=true`), or a Gemini API key (`"modelProvider": "gemini"` + `GEMINI_API_KEY`) for direct access to primary `Gemini Neon`, `Gemini Hydrogen`, `Gemini Helium`, `Gemini Carbon`, and `Gemini Argon` and centralized Vertex billing. Teams that want to prevent accidental `1. Google OAuth` usage can set `AGY_BLOCK_CONSUMER_OAUTH=1` to fail closed synchronously (`exit 11`).

**Fix** (pick either — no Google Workspace Admin Console change needed):
1. **Persistent OAuth login bound to a Google Cloud project (no env vars needed):** run `agy` interactively, run `/logout`, and sign back in selecting **`2. Use a Google Cloud project`** → **`1. Continue with Google Cloud`** → **`2. Pay As You Go`** (bills Vertex AI usage directly to your Google Cloud project; no seat license required) or **`1. Subscriptions`** (if your account holds an active Google Cloud **Gemini Enterprise** license; legacy Gemini Code Assist Standard/Enterprise SKUs do not entitle Antigravity). Confirm your project ID and `global` location — this saves `"auth_method": "gcp"` in `antigravity-oauth-token`.
2. **Headless / VM / SSH via Vertex AI Application Default Credentials (`AGY_ADC_AUTH=true`):** authenticate ADC (`gcloud auth application-default login`, or attach a VM service account with Vertex AI access) and export in your shell profile (`~/.bashrc` / `~/.zshrc`, or the `"env"` block in `~/.claude/settings.json` for Claude Code):
   ```bash
   export AGY_ADC_AUTH=true
   export GOOGLE_CLOUD_PROJECT=<your-gcp-project-id>
   export GOOGLE_CLOUD_LOCATION=global
   ```
   Measured manually on Linux on `agy 1.5.9`, `1.5.14`, and `1.5.16`: `AGY_ADC_AUTH=true` exposes the full Vertex catalog directly (33 models on `agy 1.5.9`, where `pro` fell back in 1 hop from `Neon` to `Gemini 4 Carbon (High)`; 38 models on `agy 1.5.14` and `1.5.16`, including `Gemini 4 Neon (High/XHigh/Medium/Low)` alongside `Gemini 4 Hydrogen (High/Low/XHigh)`, `Gemini 4 Carbon (High/Medium/Low)`, and `Gemini 4 Argon (High/Medium/Low)` — upstream's changelog notes ADC Neon support started in `1.5.13`), and `~/.cache/antigravity-claude/tier-models-v1.tsv` isolates ADC and OAuth cache keys automatically.

---

## "tier model not in `agy models`" warning from doctor

**Cause:** agy's model list is plan-dependent (e.g. Google AI Ultra vs Google AI Pro vs Free vs Vertex/API-key; some plans expose Claude/GPT). When a tier is **unremapped** (`tier_flash`, `tier_flash_lo`, `tier_pro` left empty), `agy-doctor` checks its built-in fallback chain, reports `ok` if any fallback model is in `agy models`, and pre-seeds `~/.cache/antigravity-claude/tier-models-v1.tsv` so `agy-delegate` skips cold-miss retries. You only see a `warn` if you explicitly set a `tier_*` / `default_model` name that isn't in `agy models`, or if none of the primary or fallback models are available on your plan.

**Fix:** remap tiers to models you actually have — plugin options `tier_flash` /
`tier_flash_lo` / `tier_pro` / `tier_neon` / `tier_carbon` / `tier_helium` / `tier_hydrogen` or `default_model` (exact names from `agy models`), or pass
`--model "<exact name>"` per call.

---

## Output is huge / "looks like a raw dump, not a digest"

**Cause:** the wrapper warns (stderr) when a reply exceeds `digest_warn_chars` (default
8000). Ingesting raw dumps into the conductor's context is where the cost savings die.

**Fix:** re-run with `--digest` (appends a digest-only output contract to the prompt), or
have agy summarize before you ingest. Tune the threshold via the `digest_warn_chars`
plugin option; `0` disables the warning.

---

## Managing conversation storage (`agy conversations list | clean | compact`)

Since `agy 1.5.15`, `agy` no longer auto-prunes conversations past 500 entries, so
`~/.gemini/antigravity-cli/conversations/*.db` can grow over time. On **`agy 1.5.19`–`1.5.20`**,
use the built-in maintenance subcommands:

```bash
agy conversations list                                      # inspect stored conversation IDs & sizes
agy conversations compact --dry-run                         # preview SQLite .db compaction (agy >= 1.5.20)
agy conversations compact --yes                             # compact .db files; originals move to conversations_precompact/
agy conversations compact --undo <id>                       # restore a compacted conversation from backup
agy conversations compact --delete-backups --yes            # remove conversations_precompact/ backups once verified
agy conversations clean --dry-run --older-than 30d          # preview pruning (--keep-recent, --min-size, or IDs)
```

- **Safe for `agy-trace`:** per `agy 1.5.19`–`1.5.20`, both `compact` and `clean` leave
  `~/.gemini/antigravity-cli/brain/<id>/.system_generated/logs/transcript.jsonl` untouched,
  so `agy-trace --audit <id>` keeps working after cleanup.
- **Resuming cleaned IDs:** on `agy ≥ 1.5.20`, passing `-r` / `--resume` / `--conversation <id>`
  for a deleted conversation fails fast with `conversation "<id>" not found` (wrapper `exit 2`,
  no tier fallback) instead of silently starting a fresh conversation.

---

## Updating / checking your version

Third-party marketplace plugins do **not** auto-update by default:

```
/plugin marketplace update antigravity-for-claude-code
/reload-plugins
```

`agy-doctor` prints the installed plugin version (last line of its checks). Fixes land as
version bumps — see [CHANGELOG.md](../CHANGELOG.md).

---

## Still stuck?

[Open a bug report](https://github.com/yuting0624/antigravity-for-claude-code/issues/new/choose)
— the template asks for your `agy-doctor` output, OS, and install method, which is
usually everything needed to diagnose in one round-trip.
