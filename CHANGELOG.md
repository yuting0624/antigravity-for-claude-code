# Changelog

All notable changes to **Antigravity for Claude Code**. Format loosely follows
[Keep a Changelog](https://keepachangelog.com/); versions are in `.claude-plugin/plugin.json`.

## 0.32.4

- **`measure-session` counts each Claude reply once (#139).** A session transcript writes one line per content block of a reply, and each line repeats the reply's `message.usage`; `scripts/measure-session.py` added every line, so `turns`, the token totals, COST-WEIGHTED and est. USD came out too high (three times, for a reply of thinking + text + one tool call). Usage is now keyed by `message.id` + `requestId`, keeping the largest value of each field because earlier lines can carry a partial `output_tokens`; lines without an id are counted as before, and tool calls are unchanged. Figures recorded with the earlier script are not comparable with new runs; added corresponding notes to `docs/AB-RESULTS.md` and `README.md`.
- **Support `agy 1.6` model display names (without `"4"`) and keep legacy `"Gemini 4 ..."` fallbacks (#136, #138).** `agy 1.6` dropped `"4"` from model display names (e.g. `Gemini Neon (High)`, `Gemini Hydrogen (High)`, `Gemini Carbon (High)`, `Gemini Argon (High)`), causing `v0.32.3` tier defaults and fallback lists to exit `14` (`MODEL_UNAVAILABLE`). Updates `scripts/agy-delegate.sh`, `scripts/doctor.sh`, `scripts/agy-cost-compare.sh`, `scripts/agy-handoff.sh`, `.claude-plugin/plugin.json`, `hooks/policy-context.json`, and docs to the `agy 1.6` display names while keeping each tier's legacy `"Gemini 4 ..."` name in the Stage B fallback chains for `agy < 1.6` (retaining display names rather than slugs in fallback lists because `agy 1.6`'s `Available models:` error block is 1-column display names only). Thanks to `@kripiman` for #136 and `@GreatAuk` for reporting #138!
- **Handle `(Extra High)` vs `(XHigh)` display-name split and same-family `(High)` step-down on `--effort xhigh|max` (#136).** `agy 1.6` labels `xhigh` as `(XHigh)` on some auth routes and `(Extra High)` on Vertex AI ADC / GCP PayGo, and omits `XHigh`/`Extra High` for `Gemini Hydrogen` on Vertex ADC. Extends `rewrite_display_effort()` in `scripts/agy-delegate.sh` to recognize `*(Extra High)` (preserving `(Extra High)` when rewriting to `xhigh`/`max`) and cap `max` to `xhigh` on `Gemini Helium`. When `--effort` rewrites a display name to `(XHigh)` or `(Extra High)`, seeds the sibling spelling first (including for explicit `--model` / remapped `tier_*` without switching models or touching `tier-models-v1.tsv`), and for unremapped tiers flushes the same model family's `(High)` step-down before moving to a different model family so `--tier pro --effort xhigh` resolves `Gemini Neon (Extra High)` (instead of dropping to `Gemini Carbon (High)`) and `--tier flash` / `--tier hydrogen --effort xhigh` stays on `Gemini Hydrogen (High)` on routes without Hydrogen `XHigh` (instead of dropping to `Gemini 3.8 Flash (High)`).
- **Add opt-in `--tier helium` / `--tier hydrogen` aliases and dedicated `gemini_helium` pricing (#136).** Keeps `flash` and `flash-lo` (`lite`) on `Gemini Hydrogen (High)` / `(Low)` in `v0.32.4` (with `Gemini Helium` right behind legacy `Gemini 4 Hydrogen` in the fallback chain) while adding `--tier helium` (`tier_helium`) and `--tier hydrogen` (`tier_hydrogen`) to `scripts/agy-delegate.sh`, `scripts/agy-cost-compare.sh`, `.claude-plugin/plugin.json`, and `suggest_models()` in `scripts/doctor.sh`. Adds a dedicated `gemini_helium` entry (`$1.50` in / `$7.50` out / `$0.075` cached-in per 1M global tokens, +10% non-global) to `prices.json` and routes `helium` to `gemini_helium` instead of `gemini_flash` in `scripts/agy-cost-compare.sh`.
- **Verification.** Verified via offline stubs (`tests/run-tests.sh` and `tests/test-migrate.sh`) on Ubuntu (incl. ShellCheck) and macOS `/bin/bash 3.2` in CI, and live on Linux against `agy 1.6.4` under Vertex AI ADC (`AGY_ADC_AUTH=true`). Gemini Helium published pricing (`$1.50` / `$7.50` / `$0.075` cached-in, implicit-only, no storage fee) re-verified `2026-12-29` against `ai.google.dev/gemini-api/docs/pricing` and `cloud.google.com/vertex-ai/generative-ai/pricing`. Consumer OAuth, `agy < 1.6`, and native Windows were covered via offline stubs only (not live-tested in `v0.32.4`).

## 0.32.3

- **Prevent Git Bash / MSYS2 path conversion on slash-command `agy -p /...` probes (#131).** On native Windows Git Bash / MSYS2, leading-`/` arguments passed to native `agy.exe` were rewritten into Windows paths under `C:/Program Files/Git/...` (turning `-p /model` into `C:/Program Files/Git/model` and `-p /permissions` into `C:/Program Files/Git/permissions`), causing `agy-doctor` to falsely warn `--model does NOT take effect` and breaking `agy-handoff`'s `--new-project` registration probe. Scopes `MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'` cleanly inside the subshell calls for `scripts/doctor.sh` (`-p /model` and `-p /permissions`, inherited across `timeout`/`gtimeout` in `agy_guard` without leaking to the parent shell or other probes) and `scripts/agy-handoff.sh` (`agy --new-project --output-format json -p /model`), while leaving `scripts/agy-delegate.sh`'s main `agy` invocation untouched so POSIX path conversion on `--add-dir` / `--json-schema` / `--settings` continues to work on Git Bash. Verified via offline stubs on Ubuntu and macOS `/bin/bash 3.2` in CI (native Windows Git Bash runtime itself was not live-tested here; stub tests verify `MSYS_NO_PATHCONV=1`, `MSYS2_ARG_CONV_EXCL=*`, literal `/model` and `/permissions` delivery, and non-leakage). Thanks to `@FIFER-Mods` for reporting #131!
- **Portable symlink resolution for all `bin/` shims, `scripts/`, and `hooks/` (#133).** Previously, all ten `bin/*` shims (`agy-cost-compare`, `agy-delegate`, `agy-doctor`, `agy-handoff`, `agy-job`, `agy-media`, `agy-migrate`, `agy-trace`, `cloud-debug`, `measure-session`), `scripts/*.sh`, `scripts/measure-session.py`, and `hooks/{check-agy,inject-policy}.sh` computed the plugin root from `dirname "$0"` (or `os.path.abspath(__file__)`), causing symlinked shims (e.g. `ln -s <plugin>/bin/agy-delegate ~/.local/bin/agy-delegate`) to fail with exit `126` (`../scripts/...: No such file or directory`). Replaces path resolution across all ten `bin/*` shims (preserving `bin/agy-migrate`'s `set -u` and `exit 16` missing-`python3` guard), `scripts/*.sh` (including `scripts/agy-handoff.sh`'s `usage()` and `--background` re-exec via resolved `SELF`), `hooks/{check-agy,inject-policy}.sh` (preserving `exit 0` hook semantics), and `scripts/measure-session.py` (`os.path.realpath(__file__)`) with a POSIX `readlink` + `CDPATH='' cd -P` symlink-following loop (40-hop cap; no `readlink -f`, compatible with macOS < 12.3, `/bin/bash 3.2`, Linux, BSD, Git Bash, relative/chained symlinks, symlinked parent directories, and paths containing spaces). Also extends `.github/workflows/ci.yml` ShellCheck to cover `bin/*` and `scripts/lib/*.sh` and `py_compile` to cover `scripts/agy-migrate.py`. Verified via unit tests on Ubuntu and macOS `/bin/bash 3.2` in CI and live E2E on Linux with `agy 1.5.24` through symlinked `bin/*` shims in a space-containing directory (mixing absolute, relative, and 2-hop chained symlinks across all ten shims). Thanks to `@ust` for reporting #133!

## 0.32.2

- **Allow Consumer OAuth by default + optional enterprise opt-in (`AGY_BLOCK_CONSUMER_OAUTH=1`), aligned with the `2026-12-01` Antigravity Terms §6 & FAQ update — behavior change.** Google's `2026-12-01` update to `https://antigravity.google/terms` §6 and `https://antigravity.google/docs/faq` explicitly permits running the unmodified Antigravity CLI in headless mode (`agy -p`) as a tool or subagent from another harness such as Claude Code (while OAuth token extraction outside the official Antigravity runtime, modifying/bypassing the runtime or repurposing `agy` as a raw model proxy, and account sharing/pooling/reselling remain prohibited, and Terms violations affect only Antigravity access with an appeal path and no impact on the broader Google account). `scripts/lib/auth-check.sh` keeps `agy_detect_auth_route()` intact (`python3`/`python`/`py -3` probing, depth-aware pure-POSIX `awk` fallback, zero OS Keychain reads) and flips `agy_guard_consumer_oauth()` to **default-allow**: when `AGY_BLOCK_CONSUMER_OAUTH` is unset or non-truthy, `agy-delegate`, `agy-handoff`, and `agy-job start` allow Consumer OAuth cleanly with zero block and zero stderr warning; when `AGY_BLOCK_CONSUMER_OAUTH` is truthy (`1|true|on`, and `AGY_ALLOW_CONSUMER_OAUTH` is not truthy), high-confidence Consumer OAuth still blocks synchronously with **`exit 11`**, `AGY_SIGNAL {"status":"CONSUMER_OAUTH_BLOCKED",...}`, zero background job directories, and remediation instructions for Google Cloud / Vertex AI ADC / Gemini API key or unsetting `AGY_BLOCK_CONSUMER_OAUTH`.
- **Shared guard deduplication in `scripts/agy-delegate.sh` and updated diagnostics (`scripts/doctor.sh`, `hooks/check-agy.sh`, `scripts/agy-job.sh`).** Refactors `scripts/agy-delegate.sh` to call the shared `agy_guard_consumer_oauth()` helper directly (skipping on `--print-command`), eliminating its duplicate inline guard block (PR #129 review follow-up), while keeping runtime HTTP 403 `"violation of Terms of Service"` / `"Terms of Service violation"` classification as non-retryable `exit 11` (`TOS_BLOCKED`) with updated Antigravity-only scope and appeal-path wording. Updates `scripts/agy-job.sh` `rc_label 11` and usage header, updates `scripts/doctor.sh` (`ok` on Consumer OAuth by default with Google Workspace `2. Use a Google Cloud project` / `AGY_ADC_AUTH=true` and `AGY_BLOCK_CONSUMER_OAUTH=1` guidance; `bad` when `AGY_BLOCK_CONSUMER_OAUTH=1` is active without override; `warn` on `unknown_oauth` only when `AGY_BLOCK_CONSUMER_OAUTH=1` is active, `ok` otherwise; preserves `warn` on bare `GEMINI_API_KEY` without `modelProvider: "gemini"` and unrecognized `AGY_ADC_AUTH=yes`), and makes `hooks/check-agy.sh` quiet on Consumer OAuth by default (warning on stderr with `exit 0` only when `AGY_BLOCK_CONSUMER_OAUTH=1` is active).
- **Documentation & test suite updates (`README.md`, `commands/setup.md`, `commands/delegate.md`, `agents/antigravity-delegate.md`, `skills/antigravity/SKILL.md`, `docs/TROUBLESHOOTING.md`, `tests/run-tests.sh`).** Updates all user-facing docs for the `2026-12-01` Antigravity Terms & FAQ policy, `AGY_BLOCK_CONSUMER_OAUTH=1` opt-in guard (including synchronous `exit 11` from `agy-job start`), Workspace `1. Google OAuth` starter-quota guidance, bare `GEMINI_API_KEY` trap, and `google-gemini/gemini-api-cli` positioning, removing superseded pre-12/1 default-block claims and forum references. Updates `tests/run-tests.sh` to isolate `AGY_BLOCK_CONSUMER_OAUTH` and verify both default-allow and opt-in `AGY_BLOCK_CONSUMER_OAUTH=1` block matrices across `agy-delegate`, `agy-handoff`, `agy-job start`, `doctor.sh`, `hooks/check-agy.sh`, `hooks/validate-delegate-bash.sh`, and no-`python3` (`python`/`py -3`/pure-POSIX `awk`) stubs. Verified via offline stubs on Ubuntu and macOS `/bin/bash 3.2` in CI (not re-run against a live `agy` binary or native Windows host in `v0.32.2`).

## 0.32.1

- **No-`python3` Consumer OAuth guard coverage (`scripts/lib/auth-check.sh`) — PR #128 review follow-up.** Previously, `agy_detect_auth_route()` checked only `python3` on `PATH` and returned `unknown/none/no_python3` (failing open) when `python3` was absent — targeting minimal environments and Windows Git Bash (where Python 3 is commonly `python` or `py -3`) — even when `~/.gemini/antigravity-cli/antigravity-oauth-token` explicitly recorded `"auth_method": "consumer"`. `scripts/lib/auth-check.sh` now probes Python 3 across `python3`, `python` (verifying `sys.version_info[0] >= 3` and skipping broken/stub shims), and `py -3`, and falls back to a depth-aware pure-POSIX shell/`awk` JSON object inspector (`sed`/`awk`/`tr`, stripping `//` comment lines, matching only depth-1 top-level keys and depth-2 keys directly inside top-level `gateway` while ignoring nested objects/arrays and rejecting malformed/unclosed JSON, skipping UNC/device paths on `--settings` and MDM overrides, and emitting only whitelisted enum/boolean flags so token secrets never leave the parser) implementing the full precedence order (MDM / env / user `config.json` gateway → `AGY_ADC_AUTH` → effective `modelProvider: "gemini"` from `--settings` or `settings.json` → `antigravity-oauth-token` + `onboarding.json` conflict downgrade → `cache/onboarding.json` + `cli.log` tie-breaker). Verified via hermetic `PATH` stubs on Ubuntu and macOS `/bin/bash 3.2` in CI (including `python`-only, `py -3`-only, broken-`python3` + `python`, zero-Python, nested-JSON, and malformed-JSON fixtures); **untested on native Windows, macOS Keychain, or live `agy` in `v0.32.1`**.
- **Synchronous pre-flight Consumer OAuth guard in `scripts/agy-job.sh start` (and shared `agy_guard_consumer_oauth()` helper).** Previously, `agy-job start` spawned the background subshell and exited `0` with a job ID under high-confidence Consumer OAuth, recording `rc=11` only asynchronously. `scripts/agy-job.sh` now sources `scripts/lib/auth-check.sh`, parses `agy-delegate` options before creating a job directory or backgrounding (extracting `--settings` and `-m`/`--model` while skipping `--print-command` / `-h` / `--help`, ignoring option-like tokens inside positional prompts or after `--`, and pinned in lockstep against `scripts/agy-delegate.sh`'s option switch by a unit test), and aborts synchronously via shared `agy_guard_consumer_oauth()` (also used by `scripts/agy-handoff.sh`, aligning `agy-handoff` with `agy-delegate` by honoring `CLAUDE_PLUGIN_OPTION_USAGE_LOG` when `AGY_USAGE_LOG` is unset) with **`exit 11`**, `AGY_SIGNAL {"status":"CONSUMER_OAUTH_BLOCKED",...}`, remediation instructions, and **zero background job directories created**. Verified via offline stubs in CI.
- **Test hardening & documentation/provenance clarifications (`tests/run-tests.sh`, `hooks/validate-delegate-bash.sh`, `README.md`, `skills/antigravity/SKILL.md`, `docs/TROUBLESHOOTING.md`).** Replaces the loose `"only"` substring check on the `antigravity-delegate` subagent env-override gate test with exact block-reason assertions across all three bypass shapes (`AGY_ALLOW_CONSUMER_OAUTH=1 agy-delegate …`, `env AGY_ALLOW_CONSUMER_OAUTH=1 agy-delegate …`, and `export AGY_ALLOW_CONSUMER_OAUTH=1; agy-delegate …`), adds a comment in `hooks/validate-delegate-bash.sh` (`is_windows_env()`) explaining why `OSTYPE` is checked alongside `os.name`, `sys.platform`, and `MSYSTEM`, and clarifies verification provenance across `v0.32.x`: the `v0.32.0` live Linux `agy 1.5.20` checks covered Consumer OAuth blocking, `AGY_ADC_AUTH=true`, and unknown `-r` fail-fast, whereas `prepaid wallet` / `prepaid_balance_exhausted` matchers, `cli.log` tie-breaking, macOS Keychain, native Windows (Git Bash / `py -3` / UNC skipping), no-`python3` fallback, and synchronous `agy-job start` blocking are verified via offline stubs on Ubuntu and macOS CI runners only (not re-run against a live `agy` binary in `v0.32.1`).

## 0.32.0

- **Fail-closed Consumer OAuth ToS §6 guard (`scripts/lib/auth-check.sh`, `agy-delegate.sh`, `agy-handoff.sh`, `doctor.sh`, `hooks/check-agy.sh`) — behavior change.** Adds a shared auth-route detector (`scripts/lib/auth-check.sh`) that inspects non-secret auth metadata in `agy`'s precedence order (enterprise MDM / gateway → `AGY_ADC_AUTH` → effective `modelProvider: "gemini"` from `--settings` or `settings.json` → `~/.gemini/antigravity-cli/antigravity-oauth-token` → `~/.gemini/antigravity-cli/cache/onboarding.json` plus `cli.log` `applyAuthResult:` tie-breaker on mixed OS-keyring history) with **zero OS Keychain secret reads** (never calls `security -w`, never prints tokens). When high-confidence Consumer OAuth is detected (Free, Google AI Pro/Ultra, or Google Workspace signed in via `1. Google OAuth`), `scripts/agy-delegate.sh` (skipping `--print-command`) and `scripts/agy-handoff.sh` (skipping `--print-command`, before `--background` and `agy --new-project`) abort before invoking `agy` with **`exit 11`** and `AGY_SIGNAL {"status":"CONSUMER_OAUTH_BLOCKED",...}` plus remediation instructions for compliant routes (`2. Use a Google Cloud project` PayGo / Gemini Enterprise, `AGY_ADC_AUTH=true`, `{"modelProvider": "gemini"}` + `GEMINI_API_KEY`, or official `google-gemini/gemini-api-cli`). Ambiguous (`unknown_oauth`) and fresh/logged-out (`unknown`) states never block. Adds a human-only shell escape hatch (`AGY_ALLOW_CONSUMER_OAUTH=1`, never a CLI flag, blocked for the `antigravity-delegate` subagent by `hooks/validate-delegate-bash.sh`), classifies runtime HTTP 403 `"violation of Terms of Service"` / `"Terms of Service violation"` errors as non-retryable **`exit 11`** (`TOS_BLOCKED`), updates `scripts/doctor.sh` (`bad` on active Consumer OAuth without post-`/logout` false positives, `warn` on `unknown_oauth` / bare `GEMINI_API_KEY` without `modelProvider: "gemini"` / unrecognized `AGY_ADC_AUTH=yes`, `ok` on compliant routes, fixes `AGY_ADC_AUTH` parsing to `true|1|on`, and updates `tier_cache_key()` in lockstep with `scripts/agy-delegate.sh`), updates `scripts/agy-job.sh` `rc_label 11`, and adds a fast non-blocking stderr warning (`exit 0` always) to `hooks/check-agy.sh`. Verified live on Linux with `agy 1.5.20` (both Consumer OAuth block and `AGY_ADC_AUTH=true` pass) and via offline stubs in CI.
- **`agy 1.5.17+` Gemini Enterprise prepaid balance exhaustion classification fix (`exit 10`).** Adds `*"prepaid balance is insufficient"*`, `*"prepaid wallet"*`, `*prepaid_balance_exhausted*`, and `*resource_exhausted*` to `scripts/agy-delegate.sh`'s `QUOTA_EXHAUSTED` (`exit 10`) classifier so `agy 1.5.17+`'s `"Your organization's prepaid balance is insufficient. Contact your administrator to add funds."` / `AGY_ERROR` `"status":"RESOURCE_EXHAUSTED"` no longer regresses to generic `exit 2` (`AGY_FAILED`). Stub-tested in CI.
- **`agy 1.5.19`–`1.5.20` catch-up docs & regression tests (`conversations list|clean|compact`, unknown `-r` fail-fast, custom/`gemini-api://...` `--effort xhigh|max`, Linux AppArmor `--mode auto` fallback warning) and ToS / `gemini-api-cli` documentation.** Updates `README.md` (top compliance alert, Auth requirements table, Workspace `1. Google OAuth` & bare `GEMINI_API_KEY` traps, complementary positioning vs. official `google-gemini/gemini-api-cli`, and missing `handoff`/`migrate` entries under `commands/`), `commands/setup.md`, `skills/antigravity/SKILL.md`, `agents/antigravity-delegate.md`, and `docs/TROUBLESHOOTING.md` (citing public primary sources only). Documents `agy 1.5.20` fail-fast unknown `-r`/`--resume`/`--conversation` handling (`exit 2`, no tier fallback; verified live on `agy 1.5.20` and stub-tested), `agy 1.5.19`–`1.5.20` `agy conversations list|clean|compact` (preserving `brain/<id>/.system_generated/logs/transcript.jsonl` for `agy-trace`), `agy 1.5.20` `--model gemini-api://... --effort xhigh|max` forwarding (stub-tested), and `agy 1.5.19` `-p --mode auto` Linux AppArmor userns fallback warning. Also isolates `HOME`, `AGY_ADMIN_SETTINGS_PATH`, and auth env vars at the top of `tests/run-tests.sh` so developer host credentials never leak into unit tests.

## 0.31.3

- **`agy 1.5.16` `-r` / `--resume <id>` support across `agy-delegate`, `agy-job start`, and `validate-delegate-bash.sh`.** Adds `-r <id>`, `--resume <id>`, `--resume=<id>`, and `--conversation=<id>` alongside `--conversation <id>` in `scripts/agy-delegate.sh` and `hooks/validate-delegate-bash.sh` (`DELEGATE_VAL_OPTS`, leaving `agy-handoff` unchanged), normalizing all forms to `--conversation "$CONV_ID"` so `-r`/`--resume` works across `agy 1.0.x`–`1.5.16+` without probing `agy --help` (measured manually on Linux with `agy 1.5.16` under `AGY_ADC_AUTH=true` across multi-turn `Gemini 4 Neon (High)` and `Gemini 4 Hydrogen (High)` resume runs, and stub-tested in CI). Rejects empty, whitespace-containing, or flag-shaped (`-*`) conversation IDs, conflicting `--conversation` vs `-r`/`--resume` IDs, and `-c`/`--continue` combined with a conversation ID (`exit 1`).
- **`--read-only` / `--allow-url` hardening (**behavior change** on conflicting flags) and `agy 1.5.14`–`1.5.16` `Auto` mode accuracy.** **Behavior change:** `scripts/agy-delegate.sh` now exits `1` when `--read-only` or `--allow-url` is combined with `--yolo`, `--settings`, or `--mode accept-edits` / `--mode auto` (combinations that previously ran and let the later permission/mode flag override `RO_SETTINGS`; `--read-only --mode plan` and `--allow-url --mode plan` remain valid), and injects `"allowNonWorkspaceAccess":false` into `RO_SETTINGS` so a persisted `"allowNonWorkspaceAccess": true` in `~/.gemini/antigravity-cli/settings.json` cannot leak non-workspace `read_file` access. Measured live on Linux with `agy 1.5.16` (`AGY_ADC_AUTH=true`): `--read-only` denies additive `write_file` inside an external Git repository (`exit 15`, `denied: write_file`) and denies `read_file` on non-workspace host paths (`exit 15`, `denied: read_file`) even when `settings.json` sets `"allowNonWorkspaceAccess": true` (note `agy` still permits `read_file` under `/tmp` while denying writes there). Updates the unflagged write-task note (suppressing it on `--mode auto`) and documentation (`SECURITY.md`, `README.md`, `skills/antigravity/SKILL.md`, `agents/antigravity-delegate.md`, `docs/TROUBLESHOOTING.md`) to describe `agy 1.5.7+` default `Auto` mode per upstream `agy` release notes (`1.5.7+` workspace edits + vetted/sandboxed commands when the OS terminal sandbox is active, `1.5.14+` outside-workspace reads, `1.5.16+` outside-workspace VCS-repository and additive writes; `1.5.10+` OS sandbox default denies for `~/.config`, `%APPDATA%`, and `~/.git-credentials`).
- **Pre-stat Windows UNC, Win32 device, and NT object path rejection (`agy 1.5.14` parity).** `hooks/validate-delegate-bash.sh` (`check_dir_val`), `scripts/agy-delegate.sh` (`-d`/`--dir`/`--add-dir` and `--json-schema`), and `scripts/agy-handoff.sh` (`-d`/`--dir`) reject `\\*`, `\??*`, and `/??*` paths on all platforms — plus 2-slash UNC `//[!/]*` paths on Windows/MSYS/Cygwin while preserving POSIX `///foo` (pinned in lockstep across all three scripts via `OSTYPE`/`MSYSTEM` parity tests) — before `os.path.realpath()` or `[ -d ... ]` stat checks so path arguments cannot trigger outbound SMB/NTLM lookups.
- **Date-aware `effective_from` pricing transitions (`2026-12-01` Carbon/Argon, `2027-01-01` Flash 3.6–3.8) and `2026-11-30` Consumer 3P sunset.** Adds `"effective_from": "2026-12-01"` to `gemini_carbon_post_2026_12` / `gemini_argon_post_2026_12` (`$4.00 / $20.00 / $0.20`) and `"effective_from": "2027-01-01"` to `gemini_flash_3{6,7,8}_post_2026` (`$1.50 / $7.50 / $0.15`) in `prices.json`, resolved automatically by `scripts/agy-cost-compare.sh` against UTC date (or deterministic `AGY_PRICING_DATE=YYYY-MM-DD`), and documents the `2026-11-30` Consumer OAuth legacy 3P (`Claude Sonnet 4.6`, `Claude Opus 4.6 (Thinking)`, `GPT-OSS 120B`) sunset in favor of paid Pro/Ultra `Claude Sonnet 5.5` / `Claude Opus 5.5`.
- **`agy 1.5.10`–`1.5.16` operational updates (`agy-trace.sh`, `doctor.sh`, and migration/runtime docs).** Replaces `ls -t "$BRAIN"/*/...` shell globs in `scripts/agy-trace.sh` with a BSD/Linux-portable Python `os.scandir` mtime helper (verified live on `agy 1.5.16` and unit-tested across 550 conversations + spaced `$BRAIN` paths); surfaces MDM `pluginControls` (`pluginsDisabled` / `marketplaceDisabled`, unit-tested against stubbed `admin_settings.json`; per upstream `1.5.16` release notes, built-in plugins stay active) and `1.5.16+` macOS SSH unlocked login Keychain reuse in `scripts/doctor.sh` (per upstream changelog); and documents `1.5.16` `~/.agents/skills` discovery (`~/.gemini` wins on collision), `1.5.15` `AGY_CLI_AUTO_COMPACT_OVERRIDE`, and `1.5.10` `4m` rate-limit backoff / `10m` silent-thinking timeout (`--timeout 15m` guidance, per upstream `1.5.10`–`1.5.16` release notes).

## 0.31.2

- **Gemini 4 Neon (`Gemini 4 Neon (High)`) as the `pro` tier default and `--tier neon` / `--tier carbon` aliases, with Vertex AI / Gemini API pricing (#122).** Updates `scripts/agy-delegate.sh`, `scripts/doctor.sh`, `scripts/agy-cost-compare.sh`, `.claude-plugin/plugin.json` (`userConfig.tier_neon` and `userConfig.tier_carbon`, both `"default": ""`), `hooks/policy-context.json`, `agents/antigravity-delegate.md`, `commands/delegate.md`, `commands/review.md`, `skills/antigravity/SKILL.md`, `README.md`, `docs/TROUBLESHOOTING.md`, and `prices.json` (`gemini_neon`: `$3.00` in / `$15.00` out / `$0.15` cached-in per 1M global tokens, 95% implicit prefix cache discount ≥ 4,096 tokens; `--tier carbon` and `--tier argon` retain their `$2.00 / $10.00 / $0.10` introductory rate through `2026-11-30` before moving to `$4.00 / $20.00 / $0.20` standard pricing on `2026-12-01`). Per upstream Antigravity docs/changelog, Neon is offered on Google AI Pro and Ultra as well as Vertex AI, Gemini Enterprise, and Gemini API (`1.5.12+` API key, `1.5.13+` `AGY_ADC_AUTH` and Gateway; consumer AI Pro/Ultra, API-key, and Gateway routes not re-measured here), supports `low|medium|high|xhigh` effort levels (`max` caps to `xhigh`, and `rewrite_display_effort()` / `adapt_fallback_effort()` cap `xhigh` to `High` on Carbon/Argon/Flash), updates the unremapped `pro` fallback chain to `Neon → Carbon → Argon → 3.1 Pro → Hydrogen → 3.8 Flash` (`carbon` falls back `Neon → Argon → 3.1 Pro → Hydrogen → 3.8 Flash`), and skips writing `tier-models-v1.tsv` if `agy` self-updates its binary mid-invocation so an older binary's fallback never poisons the newly installed binary's stat fingerprint. Verified live on Linux via Vertex AI ADC (`AGY_ADC_AUTH=true`) on `agy 1.5.9` (1-hop fallback from `Neon` to `Gemini 4 Carbon (High)`) and `agy 1.5.14` (direct `Gemini 4 Neon (High/XHigh)` execution across 38 models), and via offline stubs in `tests/run-tests.sh`. Thanks to `@sanurielf` for #122!
- **`CLI_FLAG_ERROR` (exit `16`), unit-less `--timeout` normalization, `25m` write-run default timeout, stderr tool-name fallback on exit `15`, and `antigravity-delegate` relay / `accept-edits` guardrails (#123).** Fixes all five issues reported in #123: (1) adds `cli_flag_error_blob()` at the top of `agy-delegate.sh`'s `RC != 0` classifier (matching singular/plural `flag(s) provided but not defined`, `invalid value … for flag`, `missing unit in duration`, `--settings` / `--json-schema` / `--input-format` option errors, and `rc=2` `Usage of …` dumps) to emit `AGY_SIGNAL CLI_FLAG_ERROR` and exit `16` (synced across `agy-job.sh` `rc_label` for both `1` and `16`, `agy-handoff.sh` fast-abort switches for both `1` and `16` so wrapper usage or CLI flag errors abort immediately without running `verify`, `agy-media.sh`, and `docs/TROUBLESHOOTING.md`), while tightening bare `*"dangerously-skip-permissions"*` to `*"re-run with --dangerously-skip-permissions"*` and `*"print-timeout"*` to `*"--print-timeout expired"*` so `Usage of agy:` can never misclassify as `PERMISSION_DENIED` (exit `15`) or `TIMEOUT` (exit `12`); (2) adds `normalize_timeout()` (`900` → `900s`, `0` → `0s`, compound/fractional Go durations, upfront `exit 1` on invalid `--timeout`, warning + fallback on invalid `AGY_TIMEOUT` / `timeout` config) and upgrades the standalone `outer_timeout_secs()` guard to parse compound (`1h30m`) and sub-second (`500ms`) durations without resetting to `300s`; (3) scales the unset default timeout to **`25m`** for write runs (`--mode accept-edits`, `--mode auto`, or `--yolo` when `--read-only` is not set and `MODE != "plan"`) while keeping **`5m`** for read/plan runs (noting `agy-job start` for interactive write runs exceeding Claude Code's 10m sync Bash cap), and changes `.claude-plugin/plugin.json` `timeout.default` from `"5m"` to `""` so Claude Code's `/plugin` config UI and hook env injection do not override the mode-aware default; (4) adds diagnostic-only `extract_denied_actions()` (`$ERR` + `$JSON_ERROR`, never scanning `$OUT` model replies and never leaking file paths or command arguments) to populate `DENIED_ACTIONS` when `.denied_actions` is absent or empty; and (5) updates `agents/antigravity-delegate.md`, `commands/delegate.md`, `hooks/policy-context.json`, and `skills/antigravity/SKILL.md` so the relay never claims "no edits were made" without `git` access (always instructing the caller to run `git status` / `git diff`) and write briefs under headless `--mode accept-edits` explicitly forbid shell/test commands. Thanks to `@ust` for the detailed report in #123!

## 0.31.1

- **Cross-platform `agy-job cancel` recursive process-tree termination and atomic `cancelled` state (#117).** `agy-job cancel <id>` previously ran `pkill -P "$pid"` and `kill "$pid"`, which left `timeout` and `agy` (`agy.exe`) running and spending quota: Git for Windows ships no `pkill`, and even on POSIX a job is a 4-process chain (`bash` job subshell → `agy-delegate.sh` → `timeout` → `agy`), so signaling only direct children orphaned grandchildren. Both normal job completion (`start` and `agy-handoff --background`) and `cancel` now claim `$jd/final` atomically by hard-linking a pre-populated temp file (`rc:<code>` vs `cancelled`, with `set -C` `O_CREAT|O_EXCL` fallback), closing any completion/cancel TOCTOU or mid-flight `SIGKILL` gap (and recording `ps -p <pid> -o lstart=` on GNU/BSD `ps` so a recycled PID is not signaled, degrading to `kill -0` on Git Bash/BusyBox where `-o lstart=`/`stat=` are unsupported). `cancel` snapshots the full descendant tree top-down before signaling any parent (`ps -eo pid=,ppid=` on Linux/macOS; `ps -e` on `MINGW*|MSYS*|CYGWIN*` handling both status-prefixed `'S'`/`'I'` rows and numeric-first rows to extract `WINPID`, excluding `$$` and its `ps`/`awk` pipeline): on POSIX (measured live on Linux with `agy 1.5.9`, and exercised via stubs on Ubuntu and macOS `/bin/bash 3.2` in CI; not manually measured against live `agy` on macOS), it freezes parents top-down with `SIGSTOP` (POSIX only; re-snapshotting once, with an `INT/TERM/HUP` rollback trap) before sending `SIGTERM` + `SIGCONT` → `0.3s` poll → `SIGKILL` escalation so parent shells cannot wake on a killed child and spawn a follow-up step; on Windows Git Bash/MSYS (no `SIGSTOP` parent-freeze against hand-off respawn), it relies on top-down `ps -e` + `taskkill.exe /PID <winpid> /T /F` (`MSYS_NO_PATHCONV=1`), adapting the fix reported working on Windows 11 / Git for Windows 2.52.0 in #117 (exercised via stubs in CI; not re-run on a live Windows host here). `job_state()`, `list`, and `status` report `state=cancelled` (without a misleading crash `rc=` label), `result` prints `[cancelled]` on stderr and exits `0` (syncing `/antigravity:status`, `:cancel`, and `:result`), and repeating `cancel` reports `already cancelled` (after finishing tree cleanup if an earlier `cancel` was `SIGKILL`ed mid-flight). Thanks to `@speedyrulz` for the root-cause analysis and Windows diagnosis in #117.
- **Primary Gemini 4 ADC measurements on `agy 1.5.9` (`AGY_ADC_AUTH=true`) and Google Workspace OAuth starter-tier troubleshooting.** Documents manual maintainer verification on Linux with `agy 1.5.9` via Vertex AI Application Default Credentials (`AGY_ADC_AUTH=true`, `GOOGLE_CLOUD_LOCATION=global`) across primary `Gemini 4 Hydrogen (High/Low/XHigh)`, `Gemini 4 Carbon (High/Medium)`, and `Gemini 4 Argon (High)` (`agy-delegate`, `--effort`, `agy-cost-compare`, `--read-only`, `--mode accept-edits`, `--json-schema`, scoped `agy-media`, `agy-handoff`, `agy-job cancel`, and OAuth↔ADC `tier-models-v1.tsv` cache-key isolation; offline stubbed in CI). Adds a troubleshooting section to `docs/TROUBLESHOOTING.md` (with notes in `README.md` and `skills/antigravity/SKILL.md`) explaining why, as observed on `agy 1.5.9`, Google Workspace accounts signed in via `1. Google OAuth` (`auth_method: "consumer"`) ignore `settings.json`'s `"gcp"` block at runtime and receive consumer starter quota (~6 models, no Gemini 4) regardless of Google Workspace Admin Console licenses, and how to switch to `2. Use a Google Cloud project` (`Pay As You Go` or `Gemini Enterprise` `Subscriptions`) or `AGY_ADC_AUTH=true`.
- **`validate-delegate-bash.sh` and `SECURITY.md` clarifications.** Clarifies in `BLOCK_MSG`, code comments, and `SECURITY.md` that `-d` / `--dir` / `--add-dir` confinement in `hooks/validate-delegate-bash.sh` bounds which workspace roots `agy` mounts while `--yolo` still grants machine-wide tool execution when passed, and updates `check_dir_val` so path arguments containing shell, tilde, glob, or brace metacharacters (`$`, backtick, `~`, `*`, `?`, `[]`, `{}`) emit a dedicated metacharacter rejection message instead of reporting the path as outside `cwd`.

## 0.31.0

- **Gemini 4 model lineup (`Hydrogen` + `Carbon`) across the 3-tier defaults, with 2-layer zero-delay plan fallback.** `model_for_tier()` in `scripts/agy-delegate.sh` (mirrored in `scripts/doctor.sh`, `scripts/agy-cost-compare.sh`, and `.claude-plugin/plugin.json` descriptions while preserving `"default": ""`) now defaults `flash` to `Gemini 4 Hydrogen (High)`, `flash-lo` (and alias `lite`) to `Gemini 4 Hydrogen (Low)`, and `pro` to `Gemini 4 Carbon (High)`, with convenience `--tier` aliases `argon` (`Gemini 4 Argon (High)`) and `flash-38` (`Gemini 3.8 Flash (High)`) (Gemini 4 display names from `agy 1.5.x` model catalogs; consumer-plan direct entitlement not exercised live). Unremapped `pro`, `flash`, and `flash-lo`/`lite` tiers resolve plan-entitled fallbacks (`pro`: Carbon → Argon → 3.1 Pro → 3.1 Pro High → 3.1 Pro Low → Hydrogen → 3.8 Flash; `flash`: Hydrogen → 3.8 Flash → 3.7 Flash → 3.6 Flash → 3.5 Flash; `flash-lo`: Hydrogen Low → 3.8 Flash Low → 3.5 Flash Lite → 3.7 Flash Low → 3.1 Flash Lite) in two layers: **Layer 1** parses the `Available models:` list from `agy 1.5.x` error output (fallback path measured on `agy 1.5.9`) to jump directly to the first entitled candidate in a single retry (or exit `14` immediately with zero extra spawns if none match), and **Layer 2** caches resolved fallbacks for 6 hours in `~/.cache/antigravity-claude/tier-models-v1.tsv` keyed by `(agy binary stat, oauth presence, settings.json & onboarding.json content cksum, auth env, tier)` (gated on real `> 64 KB` `agy` binaries unless `AGY_TIER_CACHE=on`, and immune to `agy 1.5.9`'s per-invocation `onboarding.json` mtime rewrites — measured on `1.5.9` — and OAuth token refreshes). `doctor.sh` reports `ok` when an unremapped tier resolves via its fallback chain and pre-seeds `tier-models-v1.tsv` so the very first delegation skips cold-miss retries.
- **Gemini 4 rate decks in `prices.json` and exact `AGY_USAGE` token + `cache_read` pricing in `agy-cost-compare.sh`.** Adds `gemini_hydrogen` (`$1.50 / $7.50 / $0.075` per 1M, mirrored by `gemini_flash`), `gemini_carbon` (`$2.00 / $10.00 / $0.10` intro through 2026-11-30) + `gemini_carbon_post_2026_12` (`$4.00 / $20.00 / $0.20`), and `gemini_flash_lite_35` / `gemini_flash_lite_31`. `agy-cost-compare.sh` adds `-m|--model` and `-e|--effort`, resolves public model names from `AGY_USAGE.model` to their exact `prices.json` deck after runtime fallbacks, and prices `AGY_USAGE` runs from actual `input`, `output`, and additive `cache_read` tokens (`input×in + output×out + cache_read×cached_in`) instead of `chars/4` whenever `AGY_USAGE` carries non-zero token counts.
- **Scoped headless permissions for `agy 1.4.10–1.5.9` (`--read-only`, `--allow-url`, `--settings`, `--add-dir`), zero-`--yolo` `agy-media.sh`, and `1.5.7+` `--mode accept-edits`.** `agy-delegate.sh` adds `--read-only` (and `--allow-url` for `/antigravity:research`), synthesizing `--settings` with `agentMode: ""`, `toolPermission: "request-review"`, `permissions.allow: []` (or `["read_url(*)"]` with `--allow-url`), and `permissions.ask: ["write_file(*)", "command(*)"]` (outranking workspace `Allow` grants on Gemini Enterprise / Gateway Permissions V1 while keeping workspace `read_file` auto-granted without host-wide `read_file(*)`) whenever `agy --help` advertises `--settings` (omitting `--settings` cleanly on `< 1.4.10` without injecting `--mode plan`), plus `--settings` and repeatable `--add-dir`. `agy-media.sh` replaces `--yolo` on `agy ≥ 1.4.10` with `( cd "$DIR" && ... )`, `--add-dir "$DIR"`, JSON-escaped `--settings` (`write_file($OUT)`), still-image OCR/visual `STEP 1` instructions (without audio speaker timestamps on `.png`/`.jpg`/`.webp`), and an explicit `run_command`-disabled prompt guard, while retaining the legacy `--yolo` fallback and whole-machine warning on older `agy`. `hooks/validate-delegate-bash.sh` blocks raw `--settings` from the `antigravity-delegate` subagent and restricts which workspace roots `-d`, `--dir`, and `--add-dir` mount to literal paths resolving inside `cwd` (`--yolo` still grants machine-wide tool execution when passed). `cloud-debug.sh` and `/antigravity:review` now pass `--read-only`, and `agy-delegate.sh` suppresses the ungranted-write warning when `--mode accept-edits` (`agy 1.5.7+` workspace write grant) or `--read-only` is set.
- **Reasoning `--effort` (`low|medium|high|xhigh|max`) and `--json-schema` structured output (`agy 1.4.10–1.5.9`, measured on `1.5.9`).** `agy-delegate.sh` (and `agy-handoff.sh` / `agy-cost-compare.sh`) accepts `-e|--effort`, rewriting `(Effort)` suffixes on display names (including Hydrogen's `(XHigh)` and adapting `(XHigh)` → `(High)` when falling back to models without an XHigh variant) and forwarding `--effort` for effortless slugs or custom/gateway models. `--json-schema <json|path>` forwards structured output schemas to `agy` and serializes `.structured_output` when `.response` is empty so schema-only replies return valid JSON with exit `0`.
- **`agy 1.5.9` health checks in `doctor.sh` and migration updates in `agy-migrate.py`.** `doctor.sh` matches col 2 (`<slug>\t<display name>`) in its `-p /model` probe so `1.5.x` internal slug mismatches no longer false-warn, checks active auth routes (`modelProvider: "gemini"`, `AGY_ADC_AUTH`, `AGY_GATEWAY_URL`), warns on enterprise MDM `gateway.routeWebFetch` fail-closed policies (`1.5.9`), suggests `agy acp --login` over SSH, and checks executable bits on `agy-handoff`, `agy-job`, and `agy-migrate`. `agy-migrate.py` documents `xhigh|max` effort levels, `.agents/skills.json` containment (`1.5.2+`), and `ErrPluginsDisabledByAdmin` (`1.5.8+`) during `agy plugin import claude`.

## 0.30.3

- **`--print-timeout` expiry on `agy 1.5.0+` is classified as `TIMEOUT` (exit `12`) with partial output preserved (#115).** `agy 1.5.0+` exits `3` (instead of `0` as on `1.1.28–1.4.x`), sets `finished_reason: "print_timeout"` in the JSON envelope alongside the partial `.response`, and writes `AGY_ERROR: {..."reason":"print_timeout"}` on stderr — both mid-turn and while waiting on non-daemon background tasks. `scripts/agy-delegate.sh` now matches `finished_reason == "print_timeout"`, the structured `AGY_ERROR` reason, and both `[agy] print timeout after …` stderr shapes across `rc 0` and `rc 3` (including post-timeout shutdown kills, `rc 124/137`), prints any partial reply on stdout, relays abandoned-task diagnostics on stderr, skips model-fallback retries, and exits `12` with `AGY_SIGNAL TIMEOUT` (plus catches startup `"timeout waiting for cascade"` as exit `12`) without false-positiving when a real `rc 3` error quotes `"print timeout"`. `/antigravity:research` now accepts `[--tier flash|flash-lo|pro] [--timeout 15m]` and defaults fan-out search to `--timeout 15m` (`10m` for single-URL quote checks).
- **Prompts above 64 KB are piped via a temp file (`< "$PROMPTF"`) instead of `-p "$PROMPT"`, fixing Linux `Argument list too long` (`E2BIG`).** Linux caps any single `argv` element at `MAX_ARG_STRLEN = 131072` bytes (128 KB), which broke 130–200 KB `cloud-debug.sh` log digests and large `git diff` reviews. Above 65,536 UTF-8 bytes (`LC_ALL=C`, pre-filtered at `> 16,384` chars so 4-byte UTF-8 never slips past), `agy-delegate.sh` writes the prompt to a `mktemp` file and passes it on stdin without `-p` (measured on `agy 1.4.8` and `1.5.9` with a `162.6 KB` prompt: `agy` reads non-TTY stdin directly into print mode, `--print-command` reflects the stdin route, and regular files rewind cleanly across fallback retries); short prompts keep `-p "$PROMPT" < /dev/null`.
- **Outer wall-clock guard honors `--timeout 0` and `agy 1.5.5+`'s 30 s headless shutdown bound, and PR #110's hang recovery requires an empty `finished_reason`.** `outer_timeout_secs` returns `0` (disabling `timeout`) when `--timeout 0`/`0s` is passed instead of killing an unbounded run after 10 s, raises the minimum outer pad from 10 s to 35 s so `agy`'s 30 s background-task shutdown cap finishes cleanly, and restricts PR #110's `rc 124/137 -> 0` recovery to `SUCCESS` envelopes with no `finished_reason`.
- **Default `--disable-slash-commands` and `agy 1.5.x` error / policy classifiers.** `agy-delegate.sh` passes `--disable-slash-commands` whenever `agy --help` advertises it and `MODE != "plan"` (opt out with `--allow-slash-commands`; measured on `agy 1.5.9`, where raw `agy` exits `2` on a prompt starting with `/clear`) so prompts beginning with `/clear`, `/credits`, or `/remote-control` are sent verbatim as prose; broadens `model_unavailable_blob()` (exit `14` + pro fallback, anchored to `model … is unavailable:` / `model … is currently available to` / `model … is no longer available` and checked before quota/timeout substrings) for `1.5.3+` Vertex project/location and consumer plan-gating errors, exit `10` for Vertex/Gemini API spend-cap and `MONETIZATION_DENIED` errors, exit `11` for missing `GEMINI_API_KEY` under `"modelProvider": "gemini"`, and exit `15` under `--yolo` (`policy_blocked`: Gemini Enterprise admin policy or `permissions.deny` overriding `--dangerously-skip-permissions` on `agy 1.5.2+`). Updates retired `gemini-2.5-flash` in `docs/DEMO-KIT.md` to `gemini-3.8-flash`.

## 0.30.2

- **`cloud-debug` no longer splits multibyte UTF-8 characters when byte-clipping logs.**
  `scripts/cloud-debug.sh` clips `LOGS` to `CLOUD_DEBUG_MAX_BYTES` under `LC_ALL=C`, which
  could cut inside a multibyte UTF-8 sequence; wrappers that reject invalid UTF-8 in
  `argv` (such as uutils coreutils `timeout` 0.8.0) then failed the delegation call with
  exit `5`. Trailing continuation bytes (`0x80`–`0xBF`) and their lead byte (`0xC0`–`0xFF`)
  are now stripped after the byte cut (#109).

## 0.30.1

- **A finished run that agy fails to exit is no longer a timeout.** agy 1.4.4 can print
  its complete result and then stay alive, because shutdown waits on a conversation-title
  request that is never cancelled
  ([antigravity-cli#1313](https://github.com/google-antigravity/antigravity-cli/issues/1313));
  the wall-clock guard then killed it and the wrapper exited `12`, discarding a finished
  reply. When the guard fires and JSON mode parsed a `SUCCESS` envelope with a non-empty
  response, the wrapper now prints the reply, warns on stderr that agy did not exit, and
  goes through the normal success checks (exit `0`). Plain-text output has no end marker,
  so it still exits `12`.

## 0.30.0

- **Hand-off mode: `agy-handoff` and `/antigravity:handoff`.** The one delegation shape
  that measured cheaper than Claude Code alone on implementation work (PR-replay
  benchmark on `agy 1.2.2`, 8 merged PRs × 2, 2026-09; PR #91; the `agy-handoff` script
  encoding that protocol is verified against the suite's `agy` stub in CI): the whole
  requirement goes to agy in one
  delegation, Claude reads nothing, the wrapper runs the repository's verification
  command (detected from `go.mod` / `package.json` / `Cargo.toml` / `pyproject.toml` /
  `Makefile`, or `--verify`), sends at most one fix-up quoting the failing output, checks
  that the named test files (`--tests`) were not modified (uncommitted or committed against
  initial `HEAD`), and reports (`--json` for
  machines). Measured: 16/16 tests passed at **0.58× a solo Opus 5 run per passing task**
  (0.43× on large tasks, 1.20× on small — the size gate is in the skill), Claude side
  0.16×, wall-clock 3.6×, blinded review 0.6 of 5 below solo (about 0.2 below the
  human-merged PR) — so the output is a first draft for human review, and the skill says
  what to look for. The wrapper refuses a dirty tree, `$HOME` and `/`, rejects option values
  starting with `-` (including `--`), registers the repository with agy first
  (`agy --new-project`, the 450 s → 119 s fix), aborts without running verification when
  `agy-delegate` exits with any unrecoverable status (`10` quota, `11` auth, `13` missing CLI,
  `14` model unavailable, `15` permission denied), and detaches as an `agy-job` with
  `--background` for interactive sessions (`agy-job` adds labels for exit `4` and `6`).
  Per-file delegation with the conductor reading cost 1.3–1.7× in the same study, and a
  self-review pass by the executor recovered nothing (+0.07 of 5 for $1 a run), so neither
  is offered as a mode. The `antigravity-delegate` subagent's Bash gate admits `agy-handoff`
  while blocking `--verify` and `--no-verify` at any token position so the subagent cannot
  pass a command-line `bash -c` string (`agy-handoff` still runs the target repository's
  detected test target and invokes `agy` with `--yolo`); the session policy names the mode.
  On the 1.0 line (PR #92) the shipped MCP server never writes, so this is the contract a
  future writing tool would wrap: `agy-handoff --json`.

## 0.29.1

- **Docs: what the `pro` fallback costs, measured, and what was measured separated from what
  was reported.** An unremapped `--tier pro` can run agy up to three times (Argon,
  `Gemini 3.1 Pro`, `Gemini 3.1 Pro (High)`). The retry fires only when agy answers with its
  "model not recognized" error; a timed-out attempt exits 12 and is not retried. That
  rejection is not instant: on agy 1.4.2 (enterprise plan, four runs of
  `agy --model "Gemini 3.1 Pro (High)" -p "Reply OK"`) it took 37 s, 26 s, 4.6 s and 9.9 s. So on
  a plan that has none of the three the cost is up to three such starts before exit 14 — each
  well under a `--print-timeout`, never three timeouts. TROUBLESHOOTING's exit-14 row, the
  skill's pro-tier paragraph and `/antigravity:status` say exactly that, and
  `/antigravity:status` points at `/antigravity:result <id>` as the place the
  `pro fell back to …` stderr line is visible (`AGY_USAGE.model` is the record of what ran).
  Separately, the consumer-plan shape (no 3.1 Pro, Argon present) and the API-key /
  GCP-project shape are known from issue reports (#102, #104), while only the enterprise shape
  was measured; the skill, TROUBLESHOOTING and `prices.json`'s Argon note now phrase them that
  way instead of as fact. No code changes.

## 0.29.0

- **`pro` tier now defaults to `Gemini 4 Argon (High)` with an automatic fallback to
  `Gemini 3.1 Pro` / `Gemini 3.1 Pro (High)`, and `agy-cost-compare` prices Argon accordingly.**
  (#104) On `agy 1.4.2`, `--model "Gemini 3.1 Pro (High)"` fails with exit 14
  (`MODEL_UNAVAILABLE`) on **both** consumer Google AI plans — which dropped 3.1 Pro in favour of
  `Gemini 4 Argon (High|Medium|Low)` (per #102 / #104 issue reports) — and enterprise plans
  (measured on `agy 1.4.2`), where `gemini-3.1-pro-high`'s display name changed to
  `Gemini 3.1 Pro` (no `(High)` suffix) while `Gemini 4 Argon (High)`
  (`gemini-launch-candidate-high`) is served alongside it. `Gemini 4 Argon (High)` is the display
  name both plans share. If an unremapped `--tier pro` call hits `MODEL_UNAVAILABLE` on a plan
  that does not expose Argon (such as API-key / GCP project configurations or older `agy` builds,
  per issue reports), `agy-delegate.sh` automatically retries with `Gemini 3.1 Pro` and then
  `Gemini 3.1 Pro (High)`, noting the fallback on stderr (`AGY_USAGE.model` records the model
  that actually ran). `agy-cost-compare.sh --tier pro` streams `agy-delegate` stderr live while
  capturing `AGY_USAGE`, selecting `gemini_argon` from `prices.json` when the model that ran is
  Argon and `gemini_pro` otherwise.
- **`agy-delegate.sh`, `doctor.sh`, and `agy-cost-compare.sh` now read `pluginConfigs` options
  from `${CLAUDE_CONFIG_DIR:-~/.claude}/settings.json` via `scripts/lib/plugin-options.sh`.**
  (#101) Claude Code injects `userConfig` values as `CLAUDE_PLUGIN_OPTION_*` into hook processes
  only, never into `Bash`-tool subshells — so options saved under
  `pluginConfigs["antigravity@antigravity-for-claude-code"].options` were ignored by delegation,
  health checks, and cost comparison unless duplicated into top-level `env`. All three scripts
  now source `scripts/lib/plugin-options.sh` to load unset `CLAUDE_PLUGIN_OPTION_*` variables
  from `settings.json` (`CLAUDE_CONFIG_DIR` honoured; explicit environment variables still win).
  **Behaviour change for existing configs:** a `tier_pro` value previously saved under
  `pluginConfigs` now takes effect and suppresses the unremapped `pro` fallback above, so a stale
  or invalid model name in `settings.json` will now fail with exit 14 (`doctor.sh` flags it and
  suggests valid replacements).
- **`doctor.sh` matches tier models by exact slug or display name instead of substring, and
  suggests available replacements.** (#102, #104) `model_present()` previously passed
  whenever the configured name was a substring of a line in `agy models`, so
  `tier_pro="Gemini 4 Argon"` read green against `Gemini 4 Argon (High)` and
  `"Gemini 3.1 Pro (High)"` read green against `gemini-3.1-pro-high  Gemini 3.1 Pro` while
  `agy -p --model` rejected both with exit 14. Two-column `agy models` lines (including
  single-word slugs like `auto`) now compare a slug against the slug column and a display name
  against the display-name column for exact normalized equality, and a missing tier model prints
  up to three candidate matches from `agy models` (ranking direct substring matches ahead of
  generic family matches across the full list, and skipping specialist orchestrator entries).
- **`AGY_USAGE_LOG` now creates a missing parent directory before appending and warns once if
  unwritable.** (#103) Setting `AGY_USAGE_LOG` (or `usage_log`) to a path whose parent folder
  did not yet exist silently dropped every `AGY_USAGE` and `AGY_SIGNAL` line because `>>` does
  not create directories. `tee_usage()` now runs `mkdir -p` on the parent directory first, and
  emits a single non-fatal `agy-delegate: usage log not writable: <path>` notice on stderr (while
  suppressing raw bash redirection errors) when the path cannot be created or appended to.
- **Catch-up to `agy 1.4.2`.** `agy-delegate.sh` accepts `--mode auto` (added in `agy 1.3.5`
  for dynamic plan/execute switching, per upstream release notes) alongside `accept-edits` and
  `plan`, and classifies Google AI credits / spend-cap exhaustion diagnostics (`agy 1.2.12+`
  release notes) as exit 10 (`QUOTA_EXHAUSTED`). Measured directly against enterprise `agy 1.4.2`;
  consumer-plan and API-key / GCP-project model availability are from issue reports (#102, #104).
  Suite 350 -> 375 (376 with PR base check).

## 0.28.1

- **`agy-job status|result|cancel <unknown id>` now exits 1 and prints no state, instead
  of reporting `state=failed` with exit 0.** (#96) `jobdir()` calls `die` to reject an
  unknown or ambiguous id, but every caller ran it inside `$(...)`, so `die` only left the
  subshell: the parent carried on with `jd=""`, `job_state ""` found no `rc` file and
  rendered `failed`, and a caller that read the state — `/antigravity:status` handed a
  Claude Code task id, in the report — was told a run had failed when it had never existed.
  The three call sites now read `jd="$(jobdir ...)" || exit 1`. Four checks pin it: each
  subcommand on an unknown id (non-zero, no `state=` line, the `no such job` message on
  stderr) and `status` on an empty id.
- **`agy-migrate` on Windows: three fixes, with one regression test each, contributed in
  #98 by @strekapp.** (1) `tests/test-migrate.sh` isolated itself by setting `HOME` only,
  but Python on Windows resolves `~` from `USERPROFILE` and `CLAUDE_CONFIG_DIR` overrides
  both, so its `--apply` and `--uninstall --apply` runs acted on the developer's real
  `~/.gemini` (the reporter lost a real migration to it). The suite now exports
  `USERPROFILE`, clears `CLAUDE_CONFIG_DIR`, and refuses to run (exit 2) unless `home()`,
  `claude_dir()` and `gemini_root()` all resolve inside the synthetic HOME. (2) The plugin
  import crashed with `'str' object has no attribute 'items'` on a manifest whose
  `mcpServers` is a path or a list of paths (the official `cloudflare` plugin ships
  `"./.mcp.json"`), and the exception took the whole `plugins` unit with it. The field is
  now read in all three shapes the Claude Code manifest allows. (3) One directory recorded
  under several spellings (`C:/Dev/x`, `c:/Dev/x`, a symlinked alias) was walked once per
  spelling, so the second `AGENTS.md` symlink failed and the run exited 17.
  `default_roots()` collapses on filesystem identity (`st_dev`, `st_ino`) and a new
  `path_within()` compares `normcase(abspath())` for both the nesting check and
  `trustedWorkspaces`. Review caught that FAT32/exFAT and some network shares report
  `st_ino == 0` for every path, where that key would have merged every project on the
  volume into the first one and silently stopped scanning the rest — so the identity key
  falls back to `normcase(realpath())` when there is no inode, with its own test. Measured
  on Linux: migrate suite 51 -> 58 passing checks (the `trustedWorkspaces` fixture also
  carries a `tmp/..` spelling so that test fails on unfixed code on POSIX, not only on
  Windows); the reporter measured 38/17 -> 41/16 on Windows with the 16 pre-existing
  failures untouched.
- **`prices.json` priced the models of two generations ago.** (#1) `claude_opus` was
  5 / 25 and `claude_sonnet` 3 / 15 (the 4.x list), while the deck that actually
  orchestrates today is Opus 5.5 at 4 / 20 (Sonnet 5.5: 2 / 10), so every
  `measure-session` **est. USD** line and `agy-cost-compare` figure overstated the Claude
  side by 25%. The COST-WEIGHTED units are untouched: those multipliers (output 5x,
  cache_write 1.25x, cache_read 0.1x) are a fixed convention that every row in
  `docs/AB-RESULTS.md` was recorded in, so new runs stay comparable with old ones;
  `measure-session.py` now says so where it computes them.
  Re-verified 2026-10-19 against the Vertex AI and Anthropic pricing pages: Opus and
  Sonnet repriced, `cache_read_mult` 0.10 -> 0.05 (the 5.5 generation reads cache at 5% of
  input; `measure-session.py`'s fallback for a missing key moves with it), `gemini_pro`
  gains its `cached_in` (0.20), and two rows are added for **Gemini 4 Argon** — the
  `pro`-class model consumer Google AI plans list instead of 3.1 Pro (#104):
  `gemini_argon` at the introductory 2 / 10 / 0.10 through 2026-11-30 and
  `gemini_argon_post_2026_12` at the standard 4 / 20 / 0.20. The list rates come from the
  public pricing pages; the note that at least one pay-as-you-go project was billed the
  standard Argon rate during the promo window comes from that project's Cloud Billing
  export, not from a page — so check your own invoice. `agy-cost-compare.sh`'s hardcoded
  Claude fallbacks move with the file (the drift check in the suite would have failed
  otherwise). Suite 345 -> 349.

## 0.28.0

- **`AGY_USAGE` now names the model that ran, the tier it was picked from, and agy's own
  `duration_seconds` / `num_turns`.** The line carried status, error, five token counters
  and the conversation id, but not *which* model produced them — so pricing a mixed-tier
  usage log meant joining every line back to the command that produced it: by conversation
  id when the command's output had been kept, by order when it had not. Four keys are
  appended and none of the existing ones move. `model` is the display name the wrapper
  passed to `--model`; `tier` is the tier that name was derived from and is **empty** for
  an explicit `--model` or a `default_model` remap — never guessed; `duration_seconds` and
  `num_turns` pass through agy's 1.2.x envelope untouched and read `0` on an agy that does
  not send them. Measured on agy 1.2.x with `--tier flash-lo`: `"model": "Gemini 3.8 Flash
  (Low)", "tier": "flash-lo", "duration_seconds": 2.644133, "num_turns": 1`. Nine checks
  pin the default tier, `--tier pro`, an explicit `--model` (tier empty), the zero
  fallbacks and the 1.2.x passthrough; dropping the key, the tier bookkeeping or the
  passthrough fails them. README, SKILL.md and the PoC playbook's measurement table say
  so. Suite 336 -> 345.

## 0.27.4

- **CI refuses a CHANGELOG entry filed under a section that has already shipped.** #77
  put its line inside the released 0.27.0, and #82 did it again — branched before #81
  opened `## 0.27.2`, merged after. Neither is a git conflict, because the two PRs touch
  different lines of the same file, so both were caught by eye after merging and both
  cost a later `release:` commit that only moved paragraphs. No rule over one file can
  see this: which lines are new is not in the file. So on `pull_request` the suite reads
  the base's `CHANGELOG.md` and `plugin.json` and judges only the added lines — they may
  sit under a heading this PR opens, or under the newest heading when its version is
  ahead of the base's, which is what a `release:` PR needs. Where there is no base, on a
  local run or a push, it reports **skipped** and the summary line grows a `SKIP=` field;
  a check that could not run is not one that passed.
  Measured against the real merge commits rather than only fixtures: #77 and #82 fail,
  #76, #80, #81, #84 and #85 pass. **#87 fails too** — it added to `## 0.27.3` after #85
  had shipped that version, which is the stacked-PR limitation now written down in
  CONTRIBUTING: rebasing onto master is not enough once the other PR has merged, the
  entry needs the next heading. Rewording a section that has already shipped fails too,
  and no shape of PR makes it pass — a `release:` PR does not, because only the newest
  heading is exempt; since this is not a required status check, a deliberate history edit
  is merged over the red line and declared. Suite 327 -> 336 checks, plus the one skipped.

## 0.27.3

- **`--include-repos` without `git` on PATH now stops, instead of calling every
  repository a non-repository.** `git_root()` caught every exception, so a missing git
  binary was indistinguishable from "not a repository" — and both callers state that
  second fact out loud. Measured on a HOME whose single recorded project *is* a git
  repository, with git removed from PATH: the dry run reported its `CLAUDE.md` as
  `not-a-repo` ("not in a git repository"), its memory as `out-of-reach` ("consider
  global scope"), never proposed the `AGENTS.md` symlink, and exited **0** — 3 to
  apply / 0 warnings / 0 skipped became 2 / 1 / 1, every difference a falsehood. The
  flag now checks for git up front and exits **18**, the code already used for a
  missing prerequisite, naming both ways out; git is asked for only when the flag is
  passed, so an ordinary run is unchanged and says nothing about git.
  `git_root()` no longer swallows `FileNotFoundError` either, so a future caller cannot
  inherit the same confusion. Migrate suite 48 -> 51 checks.
- **`%APPDATA%` and `%LOCALAPPDATA%` are excluded whole, the way `~/Library` already
  was.** The exclusion list is unconditional — an entry that does not exist never
  matches — and it held all of macOS's `~/Library` but only two named leaves under
  `%LOCALAPPDATA%`, so `AppData`, which is not dot-prefixed, was otherwise walked in
  full. Dart and Flutter defaulted to `%APPDATA%\Pub\Cache` (Roaming) before Dart 3.0,
  and a cached package can be a git clone, so neither the leaf list nor 0.27.2's
  git-repo rule kept that one out; pip, npm, pnpm, Temp and every editor's extension
  tree were in the same position. The two leaves are gone, subsumed: dropping the new
  roots fails the two package-cache checks 0.27.2 added as well as the two new ones.
  Still no `os.name` branch in the exclusion list — the file's only one is in
  `native_import_env()`, where the staging HOME needs Windows' own home variables.
  **A project kept inside `AppData` is no longer scanned** — the same trade `~/Library`
  has always made, and the exclusion is silent.
- **The exclusion list is built once per process, not per call.** `under_excluded()`
  rebuilt it every time — three `expanduser`, six environment reads, the joins, then
  `abspath` + `normcase` over every root — and since 0.27.2 it runs on each `dirpath` as
  well as each child, roughly twice per directory. Measured over 200k calls on the same
  machine: **18.47 us/call before, 1.26 us/call after, 93% less**, or ~37 us to ~2.5 us
  per directory walked, against ~63 us for `os.walk` itself on a warm local filesystem.
  Safe to cache: nothing in the tool writes to `os.environ`, and every run is a fresh
  process. Migrate suite 51 -> 54 checks.

## 0.27.2

- **Docs: user-level Claude Code assets are no longer described as nonexistent**
  ([#79](https://github.com/yuting0624/antigravity-for-claude-code/issues/79)).
  `docs/MIGRATION.md` listed `~/.claude/agents/`, `~/.claude/commands/` and
  `~/.claude/CLAUDE.md` as locations people will not find, and said hooks exist only inside
  plugins. All four are real once the user creates them (hooks live under `settings.json`'s
  `hooks` key). They are now in the §1 layout table and the §6 matrix as *not read*, and the
  README asset table says what becomes of them instead of leaving them out. No behaviour
  change.

- **`--include-repos` no longer proposes `AGENTS.md` symlinks inside package caches**
  ([#78](https://github.com/yuting0624/antigravity-for-claude-code/issues/78)): `~` is
  routinely one of the directories `~/.claude.json` records, and the scan then walks the
  whole home directory — so a real run offered 6 symlinks and 8 conflicts inside Dart pub
  and uv caches, vendored source a package manager owns and replaces. The flag now writes
  only inside a git repository, which is what its name and the docs already claimed, and a
  `CLAUDE.md` outside one is reported as a `not-a-repo` skip rather than dropped in
  silence. Git alone would not have covered uv's `git-v0/checkouts/`, which holds real
  clones, so the pub, uv and Go module cache roots join the excluded trees beside
  `node_modules` and each tool's own config dir — the same run had 23 more `CLAUDE.md`
  files in `$GOPATH/pkg/mod`. Measured over one real `$HOME`, that run goes from 31
  proposals and 17 conflicts, 25 and 12 of them vendored, to 6 and 5, none vendored.
  Migrate suite 44 -> 47 checks (on top of 0.27.1).
- **A root that is itself an excluded tree is no longer scanned** — found while measuring
  the fix above. `walk_user_tree()` pruned excluded *children*, so `~/.claude`, a recorded
  project on any machine where Claude Code has been run from the home directory and often
  a git repository of its own, was walked as a root: `--include-repos` offered an
  `AGENTS.md` symlink beside `~/.claude/CLAUDE.md`, inside the tree this tool treats as
  read-only. The exclusion is tested on each `dirpath` now, not only on the names below
  it. One more check, 48.

## 0.27.1

- **`agy-migrate` runs on Windows**
  ([#75](https://github.com/yuting0624/antigravity-for-claude-code/issues/75)): the drive
  `:` collapses like any other separator, so projects resolve instead of every one of them
  looking orphaned; the staged native import sets `USERPROFILE` / `HOMEDRIVE` / `HOMEPATH`
  beside `HOME`, which is what a Go binary actually reads; and the report reconfigures its
  streams to UTF-8, falling back to ASCII glyphs rather than dying on a console that cannot
  encode them. Migrate suite 41 -> 44 checks.
- CONTRIBUTING told contributors to file changelog lines under an "Unreleased" heading the
  file has never had, which is how the line above first landed inside the already-released
  0.27.0. It now says what actually happens: a fix takes the next `## x.y.z` heading and the
  maintainer bumps the two version fields to match; a behaviour change bumps them in its own
  PR. The suite already pins `plugin.json` and `SKILL.md` to the same version.

## 0.27.0

Catch-up to agy **1.2.0** — 1.1.26 through 1.2.0 landed in the week after 0.26.0. Two of
those changes touch the wrapper's contract; both were measured on 1.2.0 before anything
was written, and one of them had the 0.26.0 wrapper reporting a truncated reply as a
finished one.

- **An expired `--print-timeout` is no longer a failure on agy's side, and the wrapper was
  passing the truncation off as success.** agy 1.1.28 returns the partial reply with rc 0,
  one stderr line — `[agy] print timeout after 5s with turn in progress; returning partial
  output` — and an envelope that says SUCCESS with every usage counter at zero. Measured
  through the 0.26.0 wrapper on 1.2.0: exit 0, 1357 bytes of a 2500-word essay on stdout,
  `AGY_USAGE` of zero. A truncated answer handed to the conductor as a finished one, with
  the spend unrecorded. It now prints the partial reply and exits **12** with a `TIMEOUT`
  signal and a note that the usage line undercounts; `--continue` resumes the
  conversation. Anchored on agy's stderr line, never on the reply — a reply that merely
  quotes the wording is a success, and a negative control pins that.
- **`denied_actions` is the exit-15 signal now.** agy 1.1.27 puts the refused tools in the
  envelope — `[{"action":"write_file","display_name":"WriteToFile"}]` — with the rest of
  the shape unchanged: rc 0, SUCCESS, an empty response even when the prompt asks for text
  around the write, the notice on stderr. The JSON path reads that field first and names
  the tool in its message and `AGY_SIGNAL` (`denied: write_file`); the stderr anchors stay
  for plain-text mode and older agy. **URL reads are denied headless since 1.1.28** —
  fetching a URL asks first now — and arrive as `read_url`. The message, and every
  document that said "web search needs `--yolo`", now say URL reads do too and name the
  narrow rule, `read_url(<target>)`. The `/antigravity:research` recipe was already
  passing `--yolo` on both calls, so it keeps working; the sentence explaining why has
  caught up.
- Not measured, from agy's notes: 1.1.28 prints fatal `-p` errors with a stable `error:`
  marker and explains runs that used to end silently; 1.2.0 surfaces a content-filter stop
  reason instead of a spurious "no candidate found". Neither changed the wrapper; both
  arrive on stderr and are relayed as before.
- Tests: fixtures verbatim from 1.2.0 for the write and `read_url` denials and for the
  partial-timeout reply (JSON and plain), a negative control for the timeout wording, and
  the exit-15 file-level guard now requires `denied_actions` beside 1.1.13 and 1.1.20.
  316 -> 327. Each new assertion killed by a mutation: disabling the `denied_actions`
  block (the soft route still exits 15, but the tool name in the signal disappears),
  disabling the partial-timeout block, letting the timeout check read the reply, and
  rewriting `denied_actions` in README, and making the partial-timeout note mention
  `AGY_USAGE` unconditionally again (plain-text mode prints no such line).

## 0.26.0

Catch-up to agy **1.1.25** — the newest upstream release, so nothing here asks you to update
agy; it asks whether what the wrapper says about agy is still true. The last route-level
verification was 1.1.13 (0.24.0); the last measurement of anything was 1.1.19 (0.25.1).

- **The `flash` tiers move to Gemini 3.8 Flash (High) / (Low).** agy 1.1.25 added it to the
  catalog; `agy models` lists `gemini-3.8-flash-high|medium|low` here, and
  `agy --model "Gemini 3.8 Flash (High)" -p /model` answers `gemini-3.8-flash-high` at
  zero tokens, so doctor's probe keeps working and the display-name convention holds.
  Price is the argument and it does not change: 3.8, 3.7 and 3.6 carry identical list
  prices — $0.75 / $3.75 / $0.075 per 1M through 2026-12-31, then $1.50 / $7.50 / $0.15 —
  checked 2026-09-03 against ai.google.dev and Google Cloud's Agent Platform page
  (non-global endpoints +10%). **No quality claim**, and one caveat the 0.24.0 note left
  implicit: an identical per-token price is not an identical per-task cost, because
  thinking bills as output and nothing here has measured how much of it 3.8 does. Read the
  `AGY_USAGE` line. agy's own note lists 3.8 "when connecting with a `GEMINI_API_KEY`"; it
  is served on the GCP-project sign-in used here too. If a plan lacks it, doctor warns and
  a delegation exits 14; 3.7 and 3.6 are cost-identical remaps. `prices.json` gains
  `gemini_flash_38` and `gemini_flash_38_post_2026`.
- **agy 1.1.20 reverted the hard error, and exit 15 survived — measured, not assumed.**
  agy's 1.1.20 notes say print mode no longer treats "permission denials as fatal run
  failures with non-zero exit codes". That sentence names the exact route 0.24.0 rebuilt
  around 1.1.13's rc 1, so it was measured on 1.1.25 before anything was written: a write
  with no grant returns **rc 0, an envelope saying SUCCESS with an empty response, and the
  soft-deny notice on stderr again** — reworded (`jetski: no output produced — a tool
  required the "write_file" permission that headless mode cannot prompt for, so it was
  auto-denied. ... re-run with --dangerously-skip-permissions`) but carrying the anchors.
  Asking the model for text around the write changes nothing: agy drops the reply and
  prints the notice, so there is no silent-success sub-case to chase. The wrapper's rc 0 +
  empty route — kept in 0.24.0 "for older agy" — is the current route: **exit 15 with
  `PERMISSION_DENIED` in both structured and plain-text mode**, verified through the
  wrapper on 1.1.25. No classifier change. The suite gains the 1.1.25 output verbatim (both
  modes) so this is pinned to the real shape rather than the 1.1.3 paraphrase, plus a
  **negative control**: the same denial wording inside the model's reply with clean
  diagnostics must exit 0, because the classifier reads agy's stderr and the envelope's
  `error` field and never the reply — killed by making the wrapper scan `$OUT`. The
  history is now three shapes in every surface that describes exit 15 — soft 1.1.3+, hard
  1.1.13–1.1.19, soft again from 1.1.20 — and the file-level guard requires the 1.1.20
  fact next to the 1.1.13 one (mutation: rewriting "1.1.20" in README fails it). The
  denied run still cost 23k input tokens, so a test pins that `AGY_USAGE` survives the
  exit-15 path; without it a measured PoC undercounts every denied attempt.
- **Found while running it: 3.8 High under `--digest` goes looking when there is nothing
  to look at.** The digest contract asks for findings; handed a bare "reply OK" ping, 3.8
  High ran a command to produce some — 6 of 7 runs on agy 1.1.25, which headless without
  a grant is exit 15 (the trajectory shows eight denied attempts and 55-77k input tokens
  for a one-word prompt). 3.7 High 0 of 3, 3.8 Medium 1 of 6, 3.8 Low 0 of 2, 3.8 High
  without `--digest` 0 of 2; rewording the contract to scope tool use changed nothing
  (3 of 3). Given a real task — a file behind `--dir`, code pasted into the prompt — 3.8
  High answered 6 of 6, so the default stands and README, SKILL.md and TROUBLESHOOTING
  say: give it a task, or drop `--digest` for a ping. Small n, one machine, stated as such.
- **`--yolo` is the wrapper's flag, not agy's.** agy 1.1.25 answers a literal `--yolo` with
  `flags provided but not defined: -yolo`; only `--dangerously-skip-permissions` exists.
  The wrapper has translated it since 0.18.2, so nothing broke — but three documents
  introduced it with agy's flag in parentheses, which reads as an alias agy accepts, and
  the fan-out recipe's comment said `--yolo` without qualification. They now say whose flag
  it is and what reaches agy.
- **Two 1.1.18 facts, one pinned.** `--print --sandbox 'task'` is now a usage error (rc 2,
  `-p took "--sandbox" as its prompt` — verified at zero cost) where it used to run with
  the prompt `--sandbox` and no sandbox. The wrapper has always put `-p <prompt>` last with
  nothing after it; a test asserts that on the `--print-command` output, killed by moving
  `-p` ahead of the flags. And a dropped agent stream exits non-zero since 1.1.18 instead
  of rc 0 + empty, so the wrapper's exit 3 now means agy genuinely returned nothing — from
  agy's changelog, not reproduced, and the exit-3 row says which.
- **1.1.24 fixed the issue-#37 hang upstream** (`FD_CLOEXEC` on the preserved streams). The
  wrapper keeps routing agy's output through files: it costs nothing and older agy still
  hangs. The comment and README say so instead of presenting the workaround as the only
  thing between you and a hang.
- Four assertions still had the 3.7 tier name written out, two releases after the entry
  that said the suite derives them; they read `$DEF_FLASH` now.

308 -> 315. One more measured negative, recorded so nobody proposes it: across 193 local
conversations no denial was ever written to `transcript.jsonl` as a step, so
`agy-trace --audit` cannot see one either.

## 0.25.2

- **agy-delegate.sh no longer burns a CPU core on large outputs on macOS.** The two
  whitespace-emptiness checks stripped every whitespace character from the whole output
  (`${OUT//[...]/}`) just to test if anything was left — on the bash 3.2.57 that macOS
  ships, that gets drastically slower as output grows (measured: 26.6 s at 8 KB; two real
  wrappers spun at ~99% CPU for 24 min and 2+ hours after agy had already finished). Both
  checks are now a glob that stops at the first non-whitespace character, with the same
  whitespace set and unchanged exit-code behavior (#66).
- **The same shape was live in `cloud-debug.sh`, and worse.** Found by review of the fix
  above, not by the fix. `${LOGS//[[:space:]]/}` decided "did gcloud return any logs?" on
  the raw `gcloud logging read` output — and the 200 KB cap sits *after* that line, so a
  chatty service could pin a core before the cap ever ran. Measured on 3.2.57: the POSIX
  class spelling costs the same as the ANSI-C one (23.8s vs 24.4s at 8 KB), so the first
  static guard, which matched only the ANSI-C form, reported all-clear over it.
  A cheap glob now runs first and the strip is reached only when the string is already
  nothing but whitespace and brackets — exactly equivalent, checked on 19 probes.
- **Why 305 tests on a bash-3.2 machine saw none of this.** The cost switches on whether
  there is a *match at all*, not on how many: same 8 KB, 0% whitespace 0.04s, 2% or more
  21-25s. Both large fixtures in the suite sat on the fast side — the delegate's `big` is
  solid `x` and `$( )` strips its one trailing newline, and the gcloud `big` mode is solid
  `A` inside JSON. Neither contained a single space. Both now have whitespace-bearing
  counterparts, and both new tests kill the run at 30s rather than waiting it out, because
  bash cannot service SIGTERM inside the substitution: `timeout 90` around the unfixed
  wrapper returned after 205s, which is also why `agy-job status` kept saying `running`.

## 0.25.1

The `--sandbox` follow-up 0.25.0 deferred, now that agy runs again — and the answer is no.

- **`--sandbox` is not containment, and four documents were recommending it as such.**
  0.25.0 held it back because agy was failing every run with an eligibility error and this
  repository does not ship behavioural changes it cannot measure. Measured now, on macOS
  with agy 1.1.19: **with `--yolo`, the flag changes nothing.** A write to an absolute path
  *outside* `--dir` succeeded (rc 0, 8 bytes, verified by content), `id` ran and returned a
  real uid, and `curl https://example.com` returned 200 — identical with and without it.
  agy's own `--help` says "terminal restrictions"; whatever it restricts, it is not those,
  not in this combination. Not tested on Linux, and the claim is scoped to what was run.
  Withholding it in 0.25.0 turned out to be the right call for the wrong reason: it would
  have been a flag that reads as containment and provides none, which is the exact shape
  this repository keeps having to remove.
- **The warning 0.25.0 added to `agy-media` understated the exposure.** It said `--dir`
  exposes the containing directory. The same measurement shows `--dir` is not a boundary —
  it is where agy starts looking. `--yolo` is a grant over the **whole machine**, and the
  message says that now.
- Two guards, both mutation-verified: no user-facing file may recommend `--sandbox` as
  containment, and the media warning must say the grant covers the machine.
  **The containment rule needed five shapes; four were killed by a mutation, not by reading.** Matching
  per line exempted any line containing "is not" — and the measurement sentence pasted
  after the claim says "it is not those", so re-adding "adds containment" passed. Per line
  with the negation required *adjacent* to the word fixed that and then missed a claim
  split across a wrap, which is how prose is written. Two-line windows fixed the wrap and
  then exempted a bad sentence sitting beside a good one, because the neighbour's negation
  satisfied the whole window. `tests/check-sandbox-claims.py` judges **sentences**, so each
  claim carries its own negation or none — and adjacent PAIRS are judged too, after a
  fourth mutation showed a claim can be spread across two sentences ("Add `--sandbox` for
  isolation. It contains the untrusted commands."), which neither half trips alone. Both
  passes run and neither subsumes the other. The negation also accepts contractions:
  requiring the literal word would have flagged "`--sandbox` doesn't contain the agent",
  a *correct* sentence, which is the opposite failure and the one that gets a checker
  deleted. It does NOT catch a claim spread over three or more sentences, and that is left
  alone on purpose: a window of N is beatable at N+1, so widening is a race the checker
  cannot win, and each widening adds false-positive surface. It guards against drift; it
  is not a proof. All six shapes are pinned by the checker's own tests — and the contraction case
  had to be rewritten, because its first version said "does not contain anything; it
  doesn't contain the agent", where the bare "not" matched first and the case passed with
  contraction support deleted outright. Both reviewers caught that independently.
- The comments in `agy-media.sh` and the test block still framed the exposure as the
  containing directory, directly above the new text saying the opposite, and `SKILL.md`'s
  recipes still passed `--yolo --sandbox` — teaching a flag the same file had just called
  useless. Both found in review.

298 -> 305.

## 0.25.0 — security

Fixes **GHSA-hwv2-vjgj-8rcv** (CVSS 8.6), reported privately by @Valkyness with
non-destructive, exit-code-only proofs for every claim. `SECURITY.md` names
`hooks/validate-delegate-bash.sh` as the only control on what the prompt-injectable
`antigravity-delegate` subagent may run, so a bypass there is the highest-severity class
this project has. Three of them were open at once.

- **The gate authenticated a command by BASENAME.** `base()` reduced the first token to
  its filename, so any executable called `agy-delegate`, `agy-job`, or an allowed producer
  passed *from anywhere*: `./agy-delegate` out of a cloned repository, `/tmp/evil/agy-job`.
  Untrusted repository content is the exact prompt-injection source `SECURITY.md` names,
  so the control was defeated by the checkout it exists to survive. A wrapper must now be
  a **bare name** — no `/`, no `\`. Nothing needed a path: `agents/`, `commands/` and
  `skills/` have invoked these by bare name since 0.14.0, because the plugin puts `bin/`
  on the Bash tool PATH and `$CLAUDE_PLUGIN_ROOT` is not exported to model-run Bash
  (issue #11). A bare name resolves through PATH; a path resolves through the working
  directory, which an attacker controls.
- **The producer allowlist is gone entirely**, which closes the other two findings at
  once. It was the second half of the #29 hardening, kept so
  `git diff | agy-delegate -` would work, and that convenience was the hole:
  - `git` with unrestricted arguments is a living-off-the-land binary.
    `git -c alias.x='!cmd' x` runs `cmd`; so do `git --exec-path=<dir>` and
    `git -c core.pager=<cmd>`. The last two are not in the advisory — they turned up while
    reproducing it, which is the point: the defect is allowing a command by NAME while
    ignoring its ARGUMENTS, not any one flag. `git push --force`, `git clean -fdx` and
    `git reset --hard` were reachable through the same slot.
  - `cat`, `echo` and `printf` feeding `agy-delegate -` were a file and secret
    exfiltration primitive. The scanner blocks `$(` but allows `$VAR`, and the right-hand
    side sends stdin to the external model as the prompt: `cat ~/.ssh/id_ed25519 |
    agy-delegate -` and `printf %s "$AWS_SECRET_ACCESS_KEY" | agy-delegate -` were both
    allowed, with no file allowlist and no confirmation.

  Nothing needed the pipeline. This subagent's own contract already said the gate "blocks
  every Bash command except the delegation wrapper" and showed only
  `agy-delegate [options] "<task>"`; the documented
  `git diff | agy-delegate --tier pro -` in `commands/review.md` runs as the **main**
  Claude, and this hook is registered in the agent frontmatter, so it never gated that.
  The gate is now what its own documentation always claimed. The denial says so and points
  at `--dir <repo-root>` instead.
- **`agy-media` now says what it is about to expose.** The advisory flagged it as a
  contributing factor rather than a bypass: every real run passes `--yolo` (all tools,
  including terminal) together with `--dir` on the media file's *containing* directory, so
  choosing one recording hands over everything beside it — which "transcribe this file" does
  not suggest. It prints the directory and how many entries are in it. `--sandbox` is the
  candidate narrowing and is **not** applied: agy on the maintainer's account currently
  fails every run with `Eligibility check failed`, so it could not be measured, and this
  repository does not ship untested behavioural changes to working features.

12 regression tests, every one of the advisory's proofs among them, each verified to fail
against the unfixed gate. The two extra `git` vectors are included, and so is a liveness
assertion — a PoC harness that cannot produce an *allowed* command would let every deny
assertion pass on a broken payload, which has happened in this suite before.

## 0.24.0
- **agy turned the write-without-grant denial into a hard error, and exit 15 quietly
  stopped happening.** Since 1.1.3 a denied tool in headless mode came back as rc 0 with
  empty stdout and `auto-denied` on stderr; the wrapper matched that and returned **15**
  with the guidance that names `permissions.allow`, `--yolo` and `agy-doctor`. By agy
  1.1.13 the same denial fails the run: rc 1, and `permission check failed for write_file
  "...": user denied permission for write_file(...)` — none of the old anchors, and it
  lands in the rc != 0 branch, above the soft-deny check entirely. So the single most
  documented failure in this plugin (issue #10) came back as a bare `agy exited 1`.
  Both shapes now route through one function, so they cannot drift apart again. Measured,
  not inferred: a plain write and `--mode accept-edits` were each run against a real
  1.1.13 and both produced the hard error; after the fix the same run returns 15.
  **0.22.5 said this path was intact.** It checked that `auto-denied` and
  `permissions.allow` were still present in the agy binary and concluded the classifier
  was safe. The strings were there. The route was not — agy no longer takes it. Verifying
  an anchor is not verifying that anything still reaches it.
- **The `flash` tiers move to Gemini 3.7 Flash (High) / (Low).** 3.6 and 3.7 are priced
  *identically*, and both undercut the 3.5 this plugin has defaulted to since the
  beginning on every axis: input and cached-input are exactly **half** ($1.50 -> $0.75,
  $0.15 -> $0.075) and output is cheaper still, **$9.00 -> $3.75** — a 58% cut, not a
  halving, which the first draft of this entry got wrong in three files.
  That is promotional pricing which **ends 2026-12-31**, after which they settle at
  $1.50 / $7.50 / $0.15 — still cheaper than 3.5 on output, identical on the rest.
  Checked on 2026-08-17 against ai.google.dev and Google Cloud's Agent Platform page.
  **No quality claim is attached.** The reason is price and currency; this repo has
  already retracted a 3.5-vs-3.6 comparison for being measured on a build where `--model`
  was ignored, and nothing has been re-measured since. The old default was justified on
  "broad plan availability", which still argues the other way for a model four days old —
  but that failure is loud, not silent: `doctor` warns the tier model is absent from
  `agy models`, and a delegation exits 14 naming the fix. 3.6 is a cost-identical remap.
  `prices.json` gains `gemini_flash_35/36/37` plus `_post_2026` entries carrying the rates
  that take over on 2027-01-01, and the note says which key `gemini_flash` currently
  mirrors. The old note claimed 3.6's "input and cached-input unchanged" — true only
  after the promotion ends; today both are half.
- **`doctor` validates the rules agy RESOLVED, not the one file it used to read.**
  0.22.5 added `permissions.allow` validation by parsing
  `~/.gemini/antigravity-cli/settings.json`. agy applies more than that: a `shared` scope
  lives in `~/.gemini/config/config.json`, so a broken rule there was reported clean —
  a check that says all-clear about a file it never opened. agy 1.1.12 answers
  `-p /permissions` with one `<scope>\t<action>\t<rule>` record per line, no agent turn
  and no tokens, so doctor stops guessing which files to open. Below 1.1.12, and whenever
  the answer comes back empty, it falls back to the file — empty is also what a hang looks
  like, and the difference between "nothing to report" and "nothing was looked at" is the
  whole point. On this machine the resolved view returns 13 rules where the file returned
  12.
- **`--mode accept-edits` is not a write grant, and the old explanation was unsound.**
  Four places said it "auto-applied file edits headless on 1.1.0–1.1.2 but is soft-denied
  on 1.1.3". agy 1.1.12's own notes say `--mode` was *ignored in headless `-p`* until it
  was fixed — so on the builds that claim was formed on, the flag was never applied, and
  the observation could not tell a denial apart from the flag doing nothing. Re-measured
  on 1.1.13, where it IS applied: the write is denied exactly like one without the flag.
  The conclusion survives; the reasoning behind it did not, and now says so.
- **The tier defaults are read from the wrapper in the test suite instead of written out
  again.** Moving `flash` to 3.7 broke four assertions and two stub model lists that had
  the old name baked in, and `doctor` keeps its own copy of all three defaults — a
  mismatch there makes it warn that a tier model is missing while delegation happily uses
  a different one. The suite now derives all three from `model_for_tier()`, builds the
  stub's slug list from them, and asserts doctor's copies match. The `prices.json` check
  likewise derives its key from the default rather than enumerating 3.5 and 3.6 and
  telling you to reconcile by hand for anything else — which is exactly what it did when
  3.7 arrived.
- **Four things this release got wrong on the first pass, all caught in review.** The
  `permissions.allow` check was nested inside `if [ -f settings.json ]` — so on a machine
  configured only through the `shared` scope, the one case it was written for, it ran no
  check and said nothing. The `# Exit codes:` header, which `--help` prints verbatim, still
  described 15 as the 1.1.3 soft deny after this release made it cover both shapes. agy's
  own diagnostic printed twice on the hard-error path, because the rc != 0 branch dumps
  `$ERR` before classifying and the handler dumped it again. And "half of 3.5 on every
  axis" was wrong in three files: input and cached-input halve exactly, output goes
  $9.00 -> $3.75, which is 58%. Each now has a test, including the duplicate-output one,
  which had none until a mutation showed the fix could be reverted in silence.
  **Then the terminology sweep missed files three separate times** — README and SKILL.md
  still said an ungranted write leaves the run "succeeding" while TROUBLESHOOTING already
  said it fails; then POC-PLAYBOOK.md, `commands/delegate.md` and
  `agents/antigravity-delegate.md` were found still describing exit 15 as the 1.1.3 soft
  deny alone, and so was the `info` line doctor actually prints. Reviewers caught each
  round. A grep would have caught all of them, so there is one now: any user-facing file
  that describes exit 15 must also name the 1.1.13 shape. FILE level rather than line
  level on purpose — a line rule needs exceptions for the version history, the
  subagent-spawn case and single-branch code comments, and a guard with three exceptions
  gets deleted. What actually went wrong was coarser: a whole file was never opened.
  A fourth round then found the `--help` text still calling `--mode accept-edits` "the
  safer choice for pure write tasks" — the claim this release retracts in seven other
  places — plus a sentence in `commands/delegate.md` spliced in half by an incomplete
  find/replace, and a comment justifying a `set -e` fix by citing the wrong `set` line
  (copied from doctor.sh, which has no `-e`; this file does). The accept-edits guard is
  LINE level for that reason: file level could not see it, because the same file retracts
  the claim three hundred lines further down.
  A fifth round found `agy-job.sh`'s `rc_label()` — which mirrors these exact codes — still
  telling a background job to "pass --yolo (agy >= 1.1.3)". The guard added to prevent
  exactly that had **enumerated** the files it knew about and left this one out; both
  reviewers named the enumeration itself. It is a glob now, it triggers on the code as
  well as the phrase (this file writes a bare `15)` case arm and never the words "exit
  15"), and it checks LINE level as well as file level — because the stale arm survived
  the file-level rule twice, once through the glob's omission and once because a comment
  two lines above mentioned 1.1.13 and satisfied the file. What all five had in common is
  narrower and checkable: the code named beside the old version alone.

## 0.23.0
- **New: `/antigravity:migrate` — move an existing Claude Code setup onto agy.**
  `agy plugin import claude` already exists, and on any current install it prints
  `No claude extensions found.` and exits 0: it scans `~/.claude/plugins/<name>/` one
  level deep, and Claude Code 2.x keeps plugins at
  `plugins/cache/<marketplace>/<plugin>/<version>/`. It also does not follow symlinks.
  It does, however, run without authentication — so `agy-migrate` copies the real
  plugins flat into a staging `HOME`, lets the native importer do the conversion there,
  repairs its output, and merges. Keeping Google's converter in the loop means the
  output tracks their format instead of ours.
  Two repairs are not optional. The importer turns a remote MCP server
  (`{"type":"http","url":…}`) into `{"command":"","args":null}` — the URL is discarded
  and no `serverUrl` written, leaving an entry that fails on PATH lookup. And it copies
  hooks byte-for-byte, though Antigravity's `hooks.json` is a map of *named* hooks, its
  matchers are step types (`run_command`, not `Bash`), it fires five events rather than
  Claude's nine, and it never sets `${CLAUDE_PLUGIN_ROOT}`.
- **Skills are linked, not copied.** `~/.gemini/config/skills.json` gets an entry
  pointing at `~/.claude/skills`, so both tools read one set of files. The path is
  written absolute: `~/` is not expanded in the global config, only in workspace ones.
- **Memory is rewritten, not stripped.** A rule without `trigger: always_on` in its
  frontmatter is ignored by Antigravity with no error and no warning — the failure mode
  a "strip the frontmatter" migration would produce is invisible. Global memory becomes
  a `claude-code-memory` plugin's rules (the only always-on channel that works with no
  project bound); per-repo memory goes to `<repo>/.agents/rules/` **and** registers the
  repo in `~/.gemini/config/projects/`, because workspace customizations do not load at
  all for an unbound session.
  Oversized notes are split on paragraph boundaries at the undocumented 12,000-character
  per-rule cap, and `[[wikilinks]]` resolve to relative links or flatten.
- **Permissions are proposed, never applied silently.** Claude's `allow` list holds whole
  command *lines* — quoted prompts included — not prefixes, so nothing maps 1:1 onto
  agy's `command()`. Collapsing them always widens the grant, so the result goes to
  `~/.gemini/.agy-migrate/proposed-permissions.json` and needs `--apply-permissions`.
  `model`, `effortLevel` and `env` are reported and deliberately not written.
- Dry-run by default; `--apply` backs up first and `--uninstall --apply` reverses it,
  including merged JSON keys. Re-running is a no-op, and a generated file whose marker
  comment you removed is treated as yours. The Claude Code config dir is never written
  to — the one exception is an `AGENTS.md` symlink beside a `CLAUDE.md`, under
  `--include-repos`.
- Failure is propagated, not swallowed: a step that fails prints `✗`, is named in a
  summary, and makes the run exit non-zero. The manifest is written after **every** step rather
  than once at the end, so a crash halfway through still leaves `--uninstall` able to
  find what was already written.
- `bin/agy-migrate` exits **16** when python3 is missing — the next free code in the
  plugin's contract. 13 is "agy not on PATH" and 14 is "model unavailable"; reusing
  either would misreport which dependency is actually absent.
- `--include-orphan-memory` writes flat into `rules/` with a filename prefix rather than
  a `rules/orphan-<id>/` subdirectory. Whether Antigravity descends into a rules
  subdirectory was never measured, and shipping an unverified layout is the exact silent
  no-op this tool exists to prevent.
- **The scan no longer walks `$HOME` for `.mcp.json`.** Running the migration on a real
  machine imported **40 MCP servers the user had never configured** — vendored plugin
  catalogues found in two separate caches (`~/.claude/plugins/marketplaces/` and Claude
  Desktop's `local-agent-mode-sessions/.../rpm/plugin_*/`). Blocklisting caches is a
  losing game, so discovery now consults only the project roots Claude Code itself
  records, plus the desktop config. `CLAUDE.md` still walks, with both config trees,
  `~/Library` and dot-directories pruned.
- A misspelt `--only`/`--skip` unit is a usage error instead of an empty plan that
  reads as "nothing to migrate" — the same silent no-op class the rest of this
  entry is about.
- `--roots` narrows MCP discovery, not only `CLAUDE.md`. It previously folded in every
  project recorded in `~/.claude.json` regardless of the flag, so it could only ever
  broaden the scan — which is not what the help text or the skill's flag table said.
- Exclusion compares on a path boundary, not a bare string prefix. `~/.claude-pro` —
  a second Claude Code profile selected with `CLAUDE_CONFIG_DIR` — shares a prefix with
  the excluded `~/.claude` and was being pruned from the scan, silently, as was
  anything like `~/Library-notes`.
- An MCP entry referencing `${CLAUDE_PLUGIN_ROOT}` is reported, not imported.
  Antigravity never sets it, so the server could only ever fail to start.
- **Registering an agy project is not enough, and the tool no longer implies it is.**
  `agy -p` always uses the id in `antigravity-cli/cache/default_project_id.txt`
  regardless of cwd, so per-repo `.agents/rules/` stays inert in headless runs. The
  report now prints `agy --project <id>` for each repo. (The written project shape is
  confirmed correct: passing that id back does load the workspace's rules.)
- An encoded project directory that maps to two different real paths (`a_b` and `a/b`
  both encode to `a-b`) resolves to neither. Picking by dict order could file one
  repo's memory into another repo's `.agents/rules/`.
- `--uninstall` removes our *entries* from `skills.json` and `import_manifest.json`,
  not the files. Both are shared with agy and the desktop apps, which append to them
  after a migration; deleting the file wholesale — which is what "we created it, so we
  can remove it" amounted to — would have taken those additions with it. The file is
  deleted only if nothing remains once our keys are gone.
- Exit codes conform to the plugin's shared table rather than carving out exceptions:
  a bad flag exits **1** (argparse's own 2 would have read as "agy failed"), a missing
  prerequisite exits **18**, and a failed run exits **17**. All three are in
  `docs/TROUBLESHOOTING.md`.
- Session history is **not** migrated and cannot be: Antigravity stores conversations as
  opaque protobuf blobs inside per-conversation SQLite files. `docs/MIGRATION.md` has the
  full layout reference and compatibility matrix.

## 0.22.5
- **`doctor` now asks agy which model it will run, instead of inferring it from a version
  string.** 0.22.4 added a warning for agy below 1.1.10, where `--model` was ignored in
  headless `-p`. That warning is the best a version comparison can do, and a version
  comparison is a proxy: it is right about the releases we know about and silent about
  every other way the flag can fail to land. agy 1.1.11 answers the read-only slash
  commands in print mode without starting an agent turn, so `doctor` requests a tier model
  with `-p /model` and reports which one comes back — `usage.total_tokens: 0`, no quota
  spent, no conversation left behind. It reads the tab-separated reply's slug and matches
  it against a tier configured as a display name, the same either-direction comparison
  `agy models` needed in 0.20.x.
  **Gated at 1.1.11 and tested as a fact, not as prose.** Below that version the slash
  command is not recognised, falls through as literal prompt text, and the model answers as
  though it had run — so probing there would spend a real turn *and* then trust the answer
  it invented. The stub agy in the suite logs every invocation, so "never probes below
  1.1.11" is asserted against the log. An empty answer draws no conclusion in either
  direction: an older build than the version claims, a hang, or a plan that refuses the
  probe is not evidence that routing is broken.
- **`doctor` validates `permissions.allow` entries.** The plugin recommends such a rule in
  eight places as the *narrow* alternative to `--yolo`, and the recommendation ships a
  placeholder — `write_file(<dir>)`. A rule agy cannot parse announces itself in neither
  direction, and which way it fails depends on the version: from **1.1.11** it matches
  nothing, so the grant is absent and the write is soft-denied (exit 15) with the rule
  sitting visibly in the file; **before 1.1.11** an entry that tokenized to zero command
  words matched **every** command and silently auto-approved anything the agent ran —
  broader than the `--yolo` it was chosen instead of. `doctor` flags the entry, names the
  reason, and scopes the consequence **twice**: to your agy version, and to the reason.
  Every class means the grant is absent; only a `command(...)` rule naming no command also
  carries the match-everything history, so that sentence is printed only when such an entry
  is actually present. A mistyped `write_file()` never had it, and putting a security claim
  in front of someone holding one would be worse than saying less. (Both reviewers caught
  the first cut attaching it to every finding.)
  The zero-command-word test follows upstream's own examples (`command(time)` — a shell
  reserved word that prefixes a command without being one — a comment-only entry, and an
  empty compound `()`), plus the unsubstituted `<...>` placeholder, which is ours — matched
  as that *shape*, not as a bare angle bracket, so a rule carrying a literal redirect
  (`command(echo hi > /tmp/f)`) is not misread as a template nobody filled in. Rules it
  cannot judge are left alone: unbalanced quotes are agy's parser's business, and
  `write_file(...)` is a different matcher from `command(...)`. A false positive here sends
  someone to edit a rule that was always fine, so the well-formed case is pinned as hard as
  the broken ones.
- **Verified against agy 1.1.11, no change needed:** all three tiers still resolve
  (`flash` → `gemini-3.5-flash-high`, `flash-lo` → `-low`, `pro` → `gemini-3.1-pro-high`);
  the exit-14 classifier still fires on an unknown model; and 1.1.11's reworded
  model-loading errors do not disturb the exit-15 path, whose message still contains
  `auto-denied` and `permissions.allow` verbatim — two independent anchors the classifier
  already matches.
  **`/usage` and `/quota` were considered for `doctor` and rejected on evidence:** they
  return zero bytes here, which is not a bug but this account type — 1.1.11's own notes say
  credits do not apply to accounts signed in through a Google Cloud project or ADC.
  `/model`, `/effort` and `/skills` all return data on the same setup, which is what made
  the probe above possible.
- **The suite had a false-negative construct in 25 assertions, and this release woke it
  up.** `printf '%s' "$x" | grep -q PAT` is the shape fixed in 0.21.1 and explained in a
  comment in this very file: `grep -q` exits at the first match and closes the pipe, the
  writer dies of SIGPIPE (141), and `set -o pipefail` marks the whole pipeline failed — so
  the assertion reads "not found" while the text is right there. The window is whatever the
  writer still has to emit *after* the matched line, which is why it survives review and
  why adding output below a match can revive it: the 1.1.9 version-gate assertion started
  failing 1–4 times in 8 concurrent runs on this branch and never on master.
  Diagnosed rather than guessed. Instrumenting the *test* made it vanish (it changes the
  timing), so the trace went inside `doctor` instead: `mktemp` never failed and `AGY_VER`
  was never empty, which left only the assertion misreading output that had in fact been
  printed. All 25 now use a `case`-based `has()` — same test, no second process, no pipe —
  and the five `sed … | grep -q` source scans give `grep` a process substitution instead,
  so `sed`'s death is no longer `pipefail`'s business. Those five failed **silently**: a
  false negative there reads as "the property holds", and among them are the guards for
  the delegate wrapper's `--help` probe, `agy_guard`'s pipe rule, and the `sort -V`
  dependency. 24 consecutive clean runs at the concurrency that reproduced it; each
  converted scan re-checked by mutation.
  **That fix then shipped the same defect in a new shape, and both reviewers caught it.**
  `has()` was defined beside the doctor tests, above which two call sites already sat —
  and bash does not hoist, so those two were `command not found`, exit 127, `else` taken
  unconditionally, `ok` printed regardless. One of them was the "json envelope leaked to
  stdout" assertion, which had already been voided once before by a different accident.
  Helpers now live at the top of the file, and `tests/check-helper-order.py` runs first
  and fails the suite if any function is called above its definition. bash 4's
  `command_not_found_handle` was tried for this and **removed**: macOS ships bash 3.2,
  where merely defining it is a silent no-op — a guard that reads as protection and
  provides none, which is the defect this whole entry is about. The static check works on
  any shell and was verified by putting the original bug back: it names the call site and
  the definition line. Its first regex missed `elif`, a call inside a `case` branch, and a
  brace group — all three confirmed against the old pattern — so it now splits the line
  into command segments and compares each segment's first word, with no list of contexts
  to keep complete. The checker has its own tests, including a no-false-positive case,
  because a guard that misses a shape is the defect it exists to prevent. It also flagged
  its own test data, which is fair: a fixture written across real lines is not
  distinguishable from code, so the fixtures are single-line now.
- **The exit-15 message now points at the rule itself.** It is the one place someone
  actually lands when a write is soft-denied, and it recommended `permissions.allow`
  without allowing that the rule *is* the problem: "if a rule is ALREADY in that file and
  you are still reading this, suspect the rule: run `agy-doctor`". Same caveat added to
  `agents/antigravity-delegate.md` and `commands/delegate.md`, the two operational files
  consulted while building a delegation call. The pre-run write nudge got the short half only — `<dir>` is a placeholder, `agy-doctor` will say whether yours parses — because that one fires on every write-looking task, while the diagnosis belongs where the failure is.
  **And the same overclaim the code fix removed was still sitting in the prose it was
  copied from.** Five documents put the placeholder caveat next to the pre-1.1.11
  match-everything history, which reads as though a mistyped `write_file(<dir>)` carried
  it — the exact conflation `bad_allow_rules` classifies apart (`unparseable`, not
  `zerowords`). Fixing the output and leaving the sentence that produced it just relocates
  the error, so all five now say the placeholder grants nothing on any version and name
  `command(...)` explicitly for the part that is version-sensitive.
- **The remaining 24 piped assertions are converted too, because the direction that was
  left is the dangerous one.** Review flagged them as a follow-up on the grounds that they
  are positive matches, where a SIGPIPE produces a noisy false FAIL. A scan says the
  opposite: 17 of them are *negative* assertions, and SIGPIPE is only possible when
  `grep -q` finds a match and exits early — which for a negative assertion is exactly the
  moment it is supposed to fail. They cannot flake in CI, because they only break when
  they have a real bug to report. Each becomes `grep … <<<"$x"`: a here-string has no
  writer process to kill and the pipeline is one command, so `pipefail` has nothing to
  poison, and `-F` / `-i` / `-E` / BRE semantics survive untouched — unlike a rewrite to
  `case`. Verified by mutation on both the plain and the `-qE` alternation forms.
  The first pass at this shipped a regex that truncated a grep pattern at a `)` inside it,
  producing valid shell that searched for the wrong string and hung a polling loop. Caught
  because the suite stopped completing, not because anything reported it.
- **A quote in a *comment* disabled the whole allow-rule validator, and only the positive
  tests noticed.** A single quote inside `python3 -c '...'` closes the shell string; bash
  parses the rest as arguments and redirections, which stays valid shell, so `bash -n` and
  shellcheck both pass, python runs a truncated program, and — with stderr on `/dev/null`
  as these blocks have — the caller reads "nothing to report". Every *negative* allow-rule
  test still passed. `tests/check-embedded-python.py` now runs over `scripts/` and `hooks/`
  and fails the suite on either signature of a truncation: a body ending on a comment line
  (where an apostrophe in prose lands) or one that no longer compiles (where an apostrophe
  in code lands). Both verified by mutation. The first attempt looked for the closing quote
  at the start of a line and false-positived on `hooks/nudge-delegation.sh`, where it sits
  at the end of one — the shell string ends at the FIRST quote, and that is the only part
  of this that is unambiguous.
- **Three claims in this entry now have tests behind them.** `command()`, a bare `()` and a
  comment-only rule were named as the zero-command-word examples and exercised by nothing;
  `write_file()` was described as *not* carrying that history and likewise untested. All
  four are pinned now, along with a partly-substituted path (`write_file(/repos/<name>)`,
  flagged) and an angle-bracketed literal inside a command rule (`command(grep -F <TAG>
  file.txt)`, left alone). That last one narrowed the placeholder test: shape alone is not
  enough, so it is applied only outside `command(...)`, where shell syntax lives and where
  the placeholder is never recommended. The cost is a placeholder inside a command rule
  going unflagged — a miss, which this file prefers to a false positive that sends someone
  to edit a working rule.
- **The report is tab-separated and a rule is user-supplied JSON**, so an entry containing
  a tab shifted every field after it — and the field that moves is the *class*, which
  decides whether the security consequence prints at all. A newline was worse: it split one
  finding across two lines, and the reader dropped the orphan while the count still counted
  it, so the header promised more entries than it named. Class goes first now and the entry
  is escaped. The two orderings fail *differently*, and one assertion cannot see both: with
  the entry last the orphan line has no rule text, the reader drops it, and only the count
  is wrong; with the entry first the orphan keeps rule text and prints as a finding with no
  reason. An earlier pass here dropped the empty-reason check after mutating only the
  escaping and concluding it pinned nothing — reverting the *ordering* then went unnoticed,
  which both reviewers caught. Both assertions are in, each verified against the mutation
  the other misses.
- **And the exit-15 message, a `.sh`, was missed by the sweep that fixed the same overclaim
  in five `.md` files.** It told anyone who reached it that "an entry agy cannot parse
  grants nothing (and before agy 1.1.11 granted everything)" — handing the command-rule
  history to the `write_file(<dir>)` placeholder it had named two sentences earlier. Now
  scoped, and pinned by a test, which is what the five documents still lack.

## 0.22.4
- **`--tier` did nothing on agy below 1.1.10, and nothing said so.** agy 1.1.10 fixed
  `--model` and `--effort` being *ignored in headless `-p`* — the flag was applied after
  model configuration had initialised, so the run silently fell back to the persisted
  default. This wrapper resolves every `--tier` (and every `tier_*` remap) to `--model` and
  always runs `-p`, so on an older agy **the entire routing story was inert while looking
  like it worked**: the call succeeds, returns sensible text, reports usage. Only a
  bogus model surfaced anything, because validation still ran — which is why
  `--model no-such-model` correctly returned exit 14 all along and hid the rest.
  `doctor` now warns on agy < 1.1.10, with the version compare done properly: a string
  compare puts 1.1.10 *below* 1.1.9, and the boundary is the whole point of the check.
- **Retracted: the 3.5 / 3.6 / `flash-medium` token comparisons** from 0.22.0. Two
  independent reasons, either sufficient. Those runs were made on agy **1.1.8–1.1.9**, so
  `--model` was being ignored and every arm may have executed the same persisted default.
  And the numbers did not survive their own ranges: 3.5-high spanned **[421k, 509k]** input
  against 3.6-high's **[305k, 412k]** at n=2 — separated by 2% — while `flash-medium`
  **overlapped `high` outright**, and "−31% input" was a mean-vs-mean claim across those
  overlapping ranges. `docs/POC-PLAYBOOK.md` tells you to report ranges rather than means
  for exactly this reason; this repo published the mean anyway.
  What stands: Gemini 3.6 Flash's **output rate ($7.50/M vs 3.5's $9.00/M)**, which came
  from checking two pricing sources, not from those runs. The `flash` default is unchanged.
- Version-gate tests cover 1.1.9 (warns), **1.1.10 (must not warn — the boundary)**, a later
  minor, and an unparseable version, which is left alone rather than warned about.

## 0.22.3
- **The bash gate now says *why* it blocked** ([#51](https://github.com/yuting0624/antigravity-for-claude-code/issues/51),
  reported by @potch8228 with a six-case repro table that reproduced exactly).
  `hooks/validate-delegate-bash.sh` rejects an unquoted newline — correctly, since a bare
  newline separates commands in bash — but `BLOCK_MSG` was **one fixed string for every
  rejection**, and the header comment listed the metacharacters it rejects without mentioning
  newline. So a command refused for a stray trailing `\n` returned character-for-character the
  same message as one refused for not being `agy-delegate` at all. A caller could not tell
  "harmless formatting" from "you tried to run something else", and retried the same shape.
  The gate knew the reason at the moment it decided and threw it away. It now prints it to
  stderr — the path `BLOCK_MSG` already uses, which Claude Code feeds back to the agent —
  naming the newline and the remedy, the specific metacharacter, command substitution
  (including inside double quotes), an unterminated quote, a wrong `argv[0]`, too many pipes,
  or a non-allowlisted pipeline producer.
  **The reason never quotes ANY of the command back** — not even `argv[0]`. It lands in the
  agent's context and a blocked command routinely carries a delegation prompt; a character
  name and an offset are enough. `argv[0]` looks like a safe exception and is not: `head()`
  returns `shlex.split(seg)[0]`, the first shell *word*, so `"some prompt text" agy-delegate
  ...` makes attacker-chosen content `argv[0]`. Restricting it to name-shaped tokens does not
  help either — an API key is name-shaped. Caught by **both** PR reviewers, whose finding also
  exposed that the test written to cover it could not fail: it placed the marker after a valid
  `argv[0]` and behind a `;`, so the scan rejected the command first and the branch under test
  never ran. Five replacement cases now exercise the branches directly.
- **Leading and trailing whitespace is stripped before scanning.** Line 45 already computed
  `cmd.strip()` to test for emptiness and discarded it. bash ignores surrounding whitespace, so
  this cannot change what a command does, and a newline with nothing after it cannot begin a
  second one — it is the case you hit whenever a command is composed programmatically.
  **Internal newlines are untouched and still blocked**: `agy-delegate\n  "hi"` is genuinely two
  commands, so the reporter's case 6 does *not* flip, and neither does a newline after an
  unquoted pipe. Stripping also cannot rescue an unterminated quote.
  Not taken: allowing a newline immediately after an unquoted `|`. Safe in isolation, but it
  means editing the scanner's state machine rather than normalising before it — a different
  risk class on the one file that is the only restriction on what the delegate subagent may
  run, and change one already tells the caller how to fix it.
- Verified the block set did not move: 22 representative payloads produce identical verdicts
  before and after, and only the three intended whitespace cases flip. **23 new tests**
  (191 → 214): 11 fail against the gate as it was, 5 fail against this change's own first
  attempt, and the rest pin behaviour that must not regress — an internal newline, a newline
  after an unquoted pipe, an unbalanced quote, and an escaped backslash followed by a bare
  newline (which is *not* a line continuation, and which the first version of that test got
  wrong).

## 0.22.2
- **Correction: `--yolo` is not the only way to grant a headless write, and we said it was
  in eight places.** A `write_file(<dir>)` entry under `permissions.allow` in
  `~/.gemini/antigravity-cli/settings.json` grants writes **recursively beneath `<dir>`**
  with no flag at all. Confirmed on **agy 1.1.9** by @rickberguer with a controlled A/B
  ([#37](https://github.com/yuting0624/antigravity-for-claude-code/issues/37)): a covered
  target wrote, an uncovered one returned `PERMISSION_DENIED`, the rule the only variable.
  agy's own soft-deny message names the rule and offers `--yolo` as the *alternative* — the
  CLI had been saying this for a while and we had not.
  This matters beyond accuracy: we were recommending `--dangerously-skip-permissions`, which
  approves **every** tool, where a grant scoped to one directory subtree would do. `--yolo`
  is still what you need when no rule covers the target, and for web / Vertex AI Search /
  terminal / `define_subagent` — a `write_file` rule covers writes only.
  **The eighth place was the wrapper itself.** The write-task nudge fired immediately before
  a write that then succeeded, telling the user headless agy "will NOT write to your
  workspace without it". Corrected, along with the exit-15 message — which is exactly where
  someone lands after a denial and so is the best place to name the narrower fix. Also
  README, SKILL.md, POC-PLAYBOOK.md, TROUBLESHOOTING.md (both the fix list and the exit-code
  table), `commands/delegate.md` and the delegate subagent's own instructions.
  Scoped to what was actually measured: not verified below agy 1.1.9, and a glob form
  (`write_file(/path/**)`) was reported *not* to match. The wrapper cannot see
  `settings.json`, so the nudge stays a warning rather than a check — it just no longer
  asserts something false.
- Tests assert the wrapper offers the `permissions.allow` route on both the warning and the
  exit-15 path, and that it no longer claims `--yolo` is required. The warning assertion now
  matches a stable substring — that string has been reworded twice and an exact-phrase test
  breaks on prose edits rather than on behaviour.
- **Confirmed: the #37 hang fix clears the reporting environment.** 16 MCP servers (9 stdio,
  7 remote): `agy-doctor` 3.5s all-pass and a delegation round-trip in 6.7s, both previously
  hanging. The remote servers are spelled `serverUrl`, matching what 0.22.1's detector
  assumes.

## 0.22.1
- **Fix: every wrapper hung forever when stdio MCP servers were configured.** Reported by
  @rickberguer (#37) on macOS with a healthy, authenticated agy. `agy`'s stdio MCP children
  **inherit its stdout and outlive it**, so they hold the write end of a command-substitution
  pipe open and `OUT="$(agy ...)"` never sees EOF. **The wall-clock guard cannot help**: it
  kills `agy`, not the grandchildren — which is why this presented as an unbounded hang
  despite the timeout that exists for exactly this class of problem. Isolated cleanly by the
  reporter: same machine, only `mcp_config.json` changed — 16 servers hung on a pipe and
  returned in 6.5s to a file; 0 servers returned in 5.6s either way.
  Blast radius was everything. `doctor` hung inside `agy_guard`, so `/antigravity:setup`
  reported a broken or unauthenticated CLI while auth was fine, and `agy-delegate` hung on
  every call, taking `agy-job`, `delegate`, `review`, `research` and the delegate subagent
  with it.
  `agy` stdout now goes to a temp file, which children inherit harmlessly — the main call,
  and the `agy --help` capability probe, which had the same hazard and was not in the report
  (that line has now been wrong twice, for two unrelated reasons; see 0.21.1). Cleanup is
  folded into the existing `EXIT` trap, so it also happens on the timeout path where a
  trailing `rm -f` never runs. `doctor`'s `agy_guard` redirects internally and `cat`s at the
  end, so `cat` is the only writer to the caller's pipe and it always exits. `agy-job.sh`
  already redirected to files and needed no change.
  Guarded by shape, not symptom — a hang cannot be asserted on cheaply and the next refactor
  is where it returns: tests reject any command-substitution capture of `agy` in either
  script, plus a stub that reproduces the inherited-stdout hang and shows the file form
  returning. All verified to fail against the unfixed code.
- **`doctor` now names stdio MCP servers when `agy models` times out.** The precondition is
  invisible from the plugin's side and currently reads as an auth failure, which sends people
  off re-authenticating for nothing. Counts **both** sources agy documents — the global
  `~/.gemini/config/mcp_config.json` *and* `plugins/<name>/mcp_config.json` — because a
  diagnostic that undercounts fails silently, for exactly the person it exists for. Remote
  servers are identified by `serverUrl` on agy 1.1.9, not the `url`/`httpUrl` other MCP
  clients use. The hint describes agy **blocking internally on a server that never finishes
  connecting** — which reproduces with stdout on a file and is what can still hang here —
  not the pipe mechanism this release removes.

## 0.22.0
- **Docs: the number of delegations is the lever — batch them.** Benchmarking this
  plugin (Opus 5 conductor · Gemini 3.6 Flash High executor · agy 1.1.8 · n=3/arm, cold
  cache) confirmed the per-delegation economics and located what actually breaks them.
  Offloading a large corpus worked as designed — the conductor's `cache_read` fell **61%**,
  it never opened the corpus itself, each digest came back at ~4k tokens — but **each
  `agy-delegate` call is an independent session sharing no cache with the last**, so a
  conductor that delegated 7.3× against the same corpus paid to ingest it 7.3×.
  **Two-thirds of the executor's cost was re-reading material it had already read**;
  break-even was ~5.7 delegations.
  **Correction to shipped guidance:** rule 6 told you to keep an agy session alive with
  `--continue` so the working context "lives on the cheap side". Measured, that is
  backwards — resuming carries the whole prior conversation forward *and* agy re-reads the
  material anyway, so the continued call cost **+82% / +277%** vs a fresh one (n=2), with
  `cache_read` 3–14× higher. `--continue` is for resuming after a quota/timeout failure,
  not a cost lever. The only lever that actually removes a re-ingestion is folding related
  units into one fully-specified delegation (rule 4). Also recorded: delegation **moves** work
  rather than removing it (~2.8× the normalized token volume for the same result), and
  agy's own prompt cache covers only ~2/3 of its context re-reads — both push toward
  fewer, larger delegations. Stated as direction from one configuration, not as constants.
- **`AGY_USAGE_LOG` — a side channel the conductor's own habits can't truncate.**
  `AGY_USAGE`/`AGY_SIGNAL` go to stderr, but this skill tells the conductor to keep its
  context lean, so it writes `agy-delegate ... 2>&1 | tail -N`; stdout (the digest) is
  emitted *after* the usage line, so `tail` keeps the digest and drops the usage. Measured
  in the wild: a benchmark harness lost most of its Gemini-side cost data this way, making
  the hybrid look cheaper than it was. Set `AGY_USAGE_LOG=/path` (or the `usage_log`
  option) and both line types are appended to that file as well. Appends (never
  truncates), off by default, and an unwritable path is non-fatal — measurement must not
  break the work.
- **`agy-trace` now covers plain delegations, not just internal-fan-out subagents.**
  Every agy run leaves a readable `transcript.jsonl`, and `agy-delegate` prints the
  `conversationId` in `AGY_USAGE`, so cost and trajectory join 1:1 (verified 10/10 in the
  benchmark). New **`--audit`** (step-type counts + every non-zero exit) and **`--last`**.
  This makes the skill's non-negotiable "never trust agy's self-reported GREEN" rule
  actually checkable: measured, a delegation reported SUCCESS while **6 commands inside it
  failed**. Documented limit: the command **strings** are recorded nowhere (not in
  `transcript.jsonl`, `transcript_full.jsonl`, or `cli-*.log`) — you get that a command
  ran, its exit code and its output; to attribute a filesystem change, diff the tree.
- **Fix: structured-error classification broke on any error containing quotes.** agy
  quotes the offending value in its message (`invalid model selection (--model \"X\" ...):
  model X is not recognized as a known model`), and the wrapper pulled the `error` field out
  with `sed 's/.*"error": *"\([^"]*\)".*/\1/'` — which stops at that first escaped quote,
  discarding the diagnostic phrase that follows it. The classifier therefore never saw it:
  a bad `--model` or `tier_*` remap reported a generic **"agy failed" (exit 2)** instead of
  **MODEL_UNAVAILABLE (exit 14)** with the "run `agy models`" hint. Present since 0.21.0,
  i.e. the structured-output release existed to stop exactly this kind of misclassification.
  python now writes the raw error to its own file instead of it being re-parsed with sed.
  The old stub's error string had **no embedded quotes**, which is why the suite stayed
  green while this shipped — the new stub uses agy's real wording.
- **`prices.json`: recorded Gemini 3.6 Flash's rates without repricing the shipped
  default.** The VM confirmed 3.6 Flash output at **7.50/M** (vs 3.5's 9.00; in and
  cached-in unchanged) — but `agy-cost-compare.sh` picks the `gemini_flash` key by **tier
  name**, and `model_for_tier()`'s `flash` tier still resolves to **Gemini 3.5 Flash
  (High)**. So `gemini_flash` stays at 9.00, which is correct for what ships, and 3.6's
  rates live in a new `gemini_flash_36` for anyone who remaps `tier_flash`.
  *(An earlier commit in this branch changed `gemini_flash.out` to 7.50 and asserted 3.6
  was the default — contradicting this same PR's SKILL.md text, and understating Gemini
  output by 17% out of the box. Caught in review.)*
  Also added `cached_in` (Gemini prices cached input at a flat rate — *not*
  `cache_read_mult × in`, which is Claude-deck only) and a note that Gemini's
  context-cache **storage** is time-billed and unreported by agy, so figures computed
  here are a **lower bound**. `cached_in` has no consumer yet: `measure-session.py`
  prices the orchestrator deck only.
  Two tests now hold this together: every hardcoded fallback in `agy-cost-compare.sh`
  must match `prices.json`, and `gemini_flash` must match whatever the `flash` tier
  actually resolves to.
- **Docs: Gemini 3.6 Flash High measured against 3.5.** ⚠️ **Retracted in 0.22.4** — these
  runs were on agy 1.1.8–1.1.9, where `--model` was ignored in headless `-p`, and the
  ranges overlapped. −23% input tokens for the same
  task (n=2, order-reversed) and output at $7.50/M vs $9.00/M — but it does **not** reduce
  `cache_read` (+6%) and is ~29% slower. `flash-medium` is −31% input / −21% wall but
  **`cache_read` +43%** (n=3, reproduced), so it loses on cache_read-dominated agentic
  work. The `flash` default stays on 3.5 for plan availability; remap `tier_flash` to
  `gemini-3.6-flash-high` when your plan serves it.

## 0.21.1
- **Fix: the JSON-mode capability probe could silently disable structured output
  (SIGPIPE race).** `agy-delegate.sh` probed support with
  `agy --help 2>&1 | grep -q -- '--output-format'`. `grep -q` exits at the first match and
  closes the pipe, so `agy --help` can die of **SIGPIPE (141)**; under `set -o pipefail`
  the whole pipeline reads as *failed*, JSON mode stays off, and **no `AGY_USAGE` line is
  emitted** — which is indistinguishable from "no delegation happened". Measured on a
  loaded container during a benchmark run: **~75% of calls** lost their usage line
  (2/25 locally under no load). The probe now captures `agy --help` once into a variable
  and matches with a shell glob — no pipe, no `grep`, no race. Regression tests assert
  both the absence of the pipe and 20 stable probes.
  *(Found by @yuting0624's benchmark harness — exactly the "silent success" failure class
  this plugin exists to catch elsewhere.)*
- **Docs: corrected the `AGY_USAGE` accounting semantics.** `total = input + output`
  (`thinking` is inside `output`), and **`cache_read` is a separate counter — not part of
  `total`, and not a subset of `input`**: in an agentic delegation it can far exceed
  `input` (measured 1,356,694 vs 243,117). Price the Gemini side as three separate terms.
  This is the opposite convention from the Claude/Harbor side, where cache-read tokens
  *are* an inner subset of the input total. An earlier note in 0.21.0 stated the subset
  reading; that was over-concluded from a sample where `cache_read < input`.

## 0.21.0
- **Structured output (agy 1.1.8): reliable failure classification + real executor token
  usage.** agy 1.1.8 shipped `--output-format json` — the thing we'd tracked as "not
  externally available" since 0.13. The wrapper now uses it **internally**, and the
  **stdout contract is unchanged** (callers still get the model's text):
  - **Failures are classified from the structured `status`/`error`** instead of
    pattern-matching prose. This matters: agy's stderr wording has shifted repeatedly
    (the same failure surfaced as both "invalid argument" and a hang), and in JSON mode
    stderr is empty — the diagnostic moves into the envelope. The wrapper reads the
    envelope first and still falls back to stderr patterns.
  - **New `AGY_USAGE {...}` line on stderr** with the executor's real token accounting —
    `input` / `output` / `thinking` / **`cache_read`** / `total` + `conversation_id`.
    The Gemini side of a delegation can now be **measured, not estimated** (stderr, so it
    never pollutes the conductor's context).
  - **Gated and reversible**: only when agy advertises `--output-format`, `python3` is
    present, and the new `structured_output` option isn't `off` — otherwise the
    dependency-free plain-text path runs unchanged. Tests cover both paths.
  - Verified live on agy 1.1.8 (success, model-unavailable → exit 14, opt-out), plus
    stubs for quota/fallback.
- **Upstream caveat found while implementing**: agy 1.1.8 emits a **raw newline inside the
  `response` string**, so the payload is rejected by strict JSON parsers. The wrapper
  parses leniently; worth reporting upstream.
- Docs corrected everywhere they claimed `--output-format json` doesn't exist (README,
  SKILL) — that statement is no longer true as of agy 1.1.8.

## 0.20.0
- **New: multimodal delegation — `/antigravity:media` (`agy-media`).** Claude Code can't
  hear audio or watch video, and doing it locally means an ffmpeg + speech-model stack.
  Gemini is natively multimodal, so this delegates the perception to agy — **no local
  transcription stack required**. Verified end to end on agy 1.1.7 (audio transcribed;
  video analyzed with per-scene visuals + OCR + speech).
  - **Cost discipline built in (the differentiator):** agy writes the **full timestamped
    transcript to a file** and returns only a compact **digest** (summary · timestamped
    outline · key points · quotes with `[mm:ss]` · action items · visuals · uncertainty
    notes). A 1-hour recording is ~10k words — exactly the `cache_read` blow-up the plugin
    exists to avoid, so it never lands in the conductor's context; Claude reads *slices* of
    the transcript on demand to verify.
  - **Format pre-flight:** agy's media handling is narrower than the Gemini API. Verified
    working: `wav mp3 flac ogg opus | mp4 mov webm | png jpg webp`. **`.m4a` / `.aiff`
    fail** (inconsistently — "invalid argument" or a hang) despite Gemini itself accepting
    them — an agy-side gap. Rather than surfacing that cryptic failure, the engine checks
    the extension first, exits `5` with the exact conversion one-liner, and `--convert`
    does it for you (macOS `afconvert`, else `ffmpeg`).
  - **Verification framing:** the digest must flag inaudible passages and uncertain
    names/numbers; the command tells Claude to treat those as unverified and check the
    transcript slice before relying on them. Warns if agy returns a digest without
    actually writing the transcript file.
  - Long media: default `--timeout 15m`, size heads-up over 25 MB, and guidance to split
    (~30-min chunks) if it still times out.

## 0.19.0
- **Security: harden the delegate subagent's Bash gate against command-injection bypass**
  ([#29](https://github.com/yuting0624/antigravity-for-claude-code/issues/29), reported by
  **@ktseo41**). `hooks/validate-delegate-bash.sh` is the *only* restriction on what the
  `antigravity-delegate` subagent can run via Bash; it matched the wrapper name as a
  **substring anywhere in the command**, so payloads like `... # agy-delegate` or
  `echo $(...) agy-job` were approved — arbitrary command execution under prompt injection.
  The gate now:
  - requires the **first command token** (argv[0], basename, optional `.sh`) to be exactly
    `agy-delegate` / `agy-job` — a token check, not a substring match;
  - allows only one pipeline shape, `<git|cat|echo|printf> | agy-delegate|agy-job -`
    (so `git diff | agy-delegate -` keeps working);
  - rejects **unquoted** `;` `&` `|` `<` `>` `(` `)` `#`, backticks, and `$(` (command
    substitution) — while permitting those characters **inside a quoted prompt** (no false
    positives on legitimate prompts; `$(...)`/backticks inside double quotes are still
    blocked because bash would expand them);
  - **fails closed** (block) if the JSON is unparseable or `python3` is unavailable (the
    old fallback matched against the raw JSON, which was fail-open-ish).
  - Regression tests cover both the bypass vectors and legitimate-usage false positives.
- **Added `SECURITY.md`** with a private vulnerability-reporting channel (the reporter
  noted its absence). Report via GitHub Security advisories.

## 0.18.4
- **`bin/measure-session` shim** — `measure-session.py` was the only script without a `bin/`
  entrypoint, so it couldn't be run by bare name from a marketplace install (only via the
  `scripts/` path, which doesn't resolve from a user's own repo). It now has a shim like the
  others, so `measure-session <session-id>` works on the PATH. (`doctor` + contract tests
  cover it.)
- **Fan-out recipe corrected for agy 1.1.3+.** The skill's internal fan-out example now
  leads with the preferred `define_subagent → invoke_subagent` form and **requires `--yolo`**
  — on 1.1.3+ the subagent tools are soft-denied headless without it (the old "spawning needs
  no `--yolo`" note was 1.0.x behavior). Re-verified live on 1.1.5 (two parallel subagents,
  each with an auditable `transcript.jsonl` via `agy-trace`).

## 0.18.3
- **`doctor` fix — recognize tier models across `agy models` format changes.** agy 1.1.5
  switched `agy models` output from **display names** (`Gemini 3.5 Flash (High)`) to
  **slugs** (`gemini-3.5-flash`), which broke doctor's strict `grep` and made it **falsely
  warn that every tier model was missing** (they still work). doctor now normalizes both
  sides (lowercase-alphanumeric, bidirectional substring), so it survives either format.
- **Verified against agy 1.1.4 / 1.1.5.** Default `flash` delegation, tier resolution, and
  exit-code classification all work on 1.1.5 (1.1.4/1.1.5 were mostly interactive/UX:
  `--effort`, stable model slugs, `/model` picker, MCP fixes).
- **Gemini 3.6 Flash** now appears in `agy models` and **works** (verified all effort
  variants through the wrapper). The `flash` **default stays Gemini 3.5 Flash (High)** for
  broad plan availability (newer models can lag on enterprise Vertex) — remap `tier_flash`
  to `Gemini 3.6 Flash (High)` if your plan serves it. (Both display names and 1.1.5 slugs
  are accepted by `--model`.)
- **Still unchanged upstream** (re-confirmed on 1.1.5): headless writes need `--yolo` (a
  `permissions.allow` write-rule was still soft-denied in testing despite 1.1.4's
  "honor settings.json headless"), `--output-format json` not externally available yet,
  native Windows headless (`#508`/`#6`) unresolved.

## 0.18.2
- **agy 1.1.3: headless write model changed again — `--yolo` is now the durable grant.**
  All verified live on 1.1.3:
  - 1.1.3 **removes the scratch-divert**: a write/tool needing permission is now
    **soft-denied** in headless mode with a clear stderr notice (rc=0 + empty stdout).
    This is the upstream's intended behavior (announced), not a bug — the evolved issue #10.
  - **`--mode accept-edits` no longer grants headless writes** (soft-denied for create AND
    edit on 1.1.3 — it had been riding the auto-approve behavior that 1.1.3 closed). Docs,
    the `delegate` command, and the write-task warning now point to **`--yolo`** as the
    reliable headless write/tool grant across versions; `--mode` passthrough stays but is
    no longer recommended for writes.
  - **New structured failure `15` — permission denied**: the wrapper detects the soft-deny
    stderr (rc=0 + empty) and returns exit `15` + `AGY_SIGNAL {PERMISSION_DENIED}` with an
    actionable message ("add `--yolo`"), instead of a bare "empty output". `agy-job`
    renders it.
  - Note: `--output-format json` is **still not externally available**, and native Windows
    headless (`#508`/`#6`) is **still unresolved** — WSL guidance and plain-text parsing stay.

## 0.18.1
- **New structured failure `14` — model unavailable** (agy 1.1.2): agy now **hard-fails**
  (instead of silently downgrading to the default model) when `--model` can't be resolved.
  The wrapper classifies this into exit `14` + `AGY_SIGNAL {MODEL_UNAVAILABLE}` and prints
  an actionable hint (run `agy models`; fix `--model` / `tier_*` / `default_model`) — the
  common failure when a tier remap points at a model your plan doesn't expose. `agy-job`
  renders the new code.
- **Note on agy 1.1.x upstream fixes** (verified against release notes): 1.1.1 fixed
  `agy -p` hanging inside a subprocess/script and print mode silently exiting success on a
  server-side error; both are now non-zero + stderr, so the wrapper classifies them
  correctly. Native Windows headless (`#508`/`#6`) is **still not resolved upstream**, and
  `--output-format json` is **still not externally available** — the WSL guidance and
  plain-text parsing stay.

## 0.18.0
- **agy 1.1.0 support — `--mode accept-edits|plan` passthrough** (all behaviors below
  verified live on 1.1.0):
  - 1.1.0 makes **review-first** the default execution mode. Headless consequence
    (measured): a write task **without** write permission no longer just "describes" —
    agy writes the files to its **own scratch dir** (`~/.gemini/antigravity-cli/scratch`)
    and reports success, while your workspace stays untouched (the evolved #10 failure
    mode).
  - New wrapper flag **`--mode accept-edits`**: auto-applies FILE EDITS to the real
    workspace *without* granting terminal/tool permissions — a **narrower grant than
    `--yolo`**, now the recommended way to run pure write delegations. `--yolo` remains
    for tasks that also need tools (web / Vertex AI Search / terminal); verified
    backward-compatible on 1.1.0. `--mode plan` passes through for strategize-only runs.
  - The write-task warning now fires only when *neither* `--mode accept-edits` nor
    `--yolo` is set, and explains the scratch-divert behavior.
  - Subagents re-verified on 1.1.0 (`define_subagent` → `invoke_subagent`, transcript
    path unchanged); they are **officially documented** as of 1.1.0, with static config
    at `<workspace>/.agents/agents/*.md` and global `~/.gemini/config/agents/` — the
    skill's fan-out recipe now points at the official docs.
  - `delegate` command, skill safety section, and README write guidance updated to the
    "prefer `--mode accept-edits`, escalate to `--yolo` only for tools" split.

## 0.17.0
- **Frictionless delegation — no slash command required, judgment stays with Claude.**
  Two additions reduce the "you must type `/antigravity:delegate` every time" friction,
  while deliberately NOT auto-routing (full automation below the break-even is a
  measured net loss):
  - **Proactive subagent selection**: the `antigravity-delegate` description now tells
    Claude to use it *proactively* for bulk work (scaffolding / exhaustive tests /
    migrations / fan-out search) — with the explicit counterweight that the break-even
    judgment is Claude's, every time.
  - **Prompt-level nudge** (`hooks/nudge-delegation.sh`, UserPromptSubmit): a cheap,
    deterministic heuristic (volume/fan-out phrases, EN + JA) adds a short advisory note
    when a prompt looks above the break-even. Advisory material only — the note itself
    says "THE JUDGMENT IS YOURS". Only the `prompt` field is scanned (no cwd/path false
    positives), the user's prompt is never echoed back (no injection surface), and it
    stays silent when the user is already delegating. Toggle via the new
    `delegation_nudge` plugin option.

## 0.16.1
- **Internal fan-out recipe updated for agy 1.0.16** (re-verified per the recipe's own
  "re-verify after upgrades" caveat — which became real within a day): **dynamic custom
  subagents now work** — `define_subagent` a named specialist in-session, then
  `invoke_subagent` it by TypeName (1.0.13–1.0.15 shipped this broken, upstream #521;
  fixed in 1.0.16 via the JSON→Markdown definition change). The `self`+Role pattern
  stays as the any-version fallback (re-verified on 1.0.16). `transcript.jsonl`
  location is unchanged across 1.0.12→1.0.16, so `agy-trace` is unaffected. The recipe
  now flags the whole surface as fast-moving (4 upstream releases in a week; official
  static agent-config docs drift from behavior, upstream #527).

## 0.16.0
- **Internal fan-out recipe + `agy-trace`** (community pointer to upstream
  antigravity-cli#105; **verified headless on agy 1.0.12**): agy's `invoke_subagent`
  sandbox only allows TypeNames `self`/`research` — custom TypeNames are rejected. The
  skill now documents the **role-delegation pattern** (TypeName `self` + a specialist
  `Role`) for one-delegation internal fan-out, so coordination tokens land on the cheap
  (Gemini) side instead of the frontier side. Spawning needs no `--yolo` (writes inside
  the work still do).
  - Each spawned subagent leaves a **readable step-by-step `transcript.jsonl`** under
    `~/.gemini/antigravity-cli/brain/<conversationId>/` — unlike the opaque conversation
    `.db` blobs. New **`agy-trace`** (script + bin shim) pretty-prints one (`agy-trace
    <conversationId>`), lists recent ones (`--list`), or emits raw JSONL (`--raw`) so
    Claude can run a real trajectory audit on what subagents actually did.
  - Skill's trajectory-check gate updated accordingly; `doctor` covers the new script/shim.
- **`--digest` flag + digest-size guard** — the cost discipline's biggest lever ("ingest
  digests, not dumps") is now enforced in code, not just prose
  ([#5](https://github.com/yuting0624/antigravity-for-claude-code/issues/5)):
  - `agy-delegate --digest` appends a digest-only **output contract** to the prompt
    (compact bullets + a one-line `DIGEST:` trailer; no full files / raw logs).
  - The wrapper now **warns on stderr when a reply comes back dump-sized** (default
    threshold 8000 chars) so the conductor doesn't silently ingest a raw dump. New plugin
    option `digest_warn_chars` tunes it (`0` disables).
  - `delegate` command + skill updated to use `--digest` for bulk reads and to not ingest
    a flagged dump.
- **Support docs — one-round-trip diagnosis**: every environment bug so far (#6, #10,
  #11, #15) needed the same three facts, so they're now asked up front:
  - **Issue templates** (`.github/ISSUE_TEMPLATE/`): the bug form requires `agy-doctor`
    output, OS/platform, and install method (marketplace vs `--plugin-dir`).
  - **`docs/TROUBLESHOOTING.md`**: symptom-first fixes — Windows headless hang (and the
    "agy works when I type it" console explanation), WSL `/mnt` slowness, silent
    no-write without `--yolo`, exit-code/`AGY_SIGNAL` table, tier remaps, updating.

## 0.15.1
- **Injected routing policy no longer references `$CLAUDE_PLUGIN_ROOT`**
  ([#15](https://github.com/yuting0624/antigravity-for-claude-code/issues/15), fix by
  **@Masterisk-F** in #16): the SessionStart `additionalContext` in
  `hooks/policy-context.json` still told the model to run
  `"$CLAUDE_PLUGIN_ROOT/scripts/agy-delegate.sh"` — but that variable isn't exported to
  model-run Bash (same root cause as #11), so it expanded empty and the model had to
  rediscover the `bin/` entrypoint. Now uses the bare `agy-delegate` bin name. (The #11
  bin/ migration updated commands/skill/agents but missed this injected string.)
  - This ships as a **version bump** so `/plugin marketplace update` recognizes the fix —
    #16 landed on `master` without one, leaving installs on 0.15.0 unable to see it.
- **Regression guard widened**: the contract test now also fails if any SessionStart
  `additionalContext` references `$CLAUDE_PLUGIN_ROOT` (not just commands/skill markdown),
  so this class of bug can't recur in injected context.
- **Version-drift guard**: the contract test now asserts `SKILL.md`'s `version:` matches
  `plugin.json` — they had drifted (skill stuck at 0.14.0 while the plugin was 0.15.0);
  re-synced to 0.15.1.

## 0.15.0
- **New command — `/antigravity:cloud-run-debug`** (Conductor/Executor demo): diagnose a failing
  Cloud Run service. agy (Gemini) does the bulk, cheap work — pulling `severity>=ERROR` logs via
  `gcloud logging read` and clustering them into a structured digest (error clusters /
  representative stack traces / time distribution / likely root-cause candidates) — and Claude
  ingests only that digest to infer the root cause and propose a fix. The lean handoff keeps
  Claude's context (and cost) down.
  - **Read-only by default** — diagnosis + proposal only. `--apply` is the only write path, and it
    only ever lands the fix on a dedicated branch with the diff shown for a human to review/merge;
    nothing is deployed or merged automatically.
  - **Narrow surface, generic engine:** one user-facing command, but the engine
    (`scripts/cloud-debug.sh`, shimmed as `bin/cloud-debug`) takes `--resource-type` (default
    `cloud_run_revision`) so a future gke-/functions-debug can reuse it without a rewrite. The
    digest reuses `agy-delegate.sh` — no new delegation logic.
  - **Safety:** uses the existing `gcloud` ADC (never asks for tokens); a missing
    `roles/logging.viewer` exits with the exact `add-iam-policy-binding` fix.
  - **`--apply` dirty-tree guard + project visibility:** before branching, `--apply` checks
    `git status --short` and stops if the tree is dirty (so a user's uncommitted changes can't
    leak into the fix's diff/commit); and `--project` is now a surfaced flag, with the command
    confirming the resolved project when it isn't passed (avoids reading the wrong GCP project).
  - **Lean by construction:** the log payload handed to agy is field-projected
    (`--format='json(timestamp,severity,textPayload,jsonPayload,httpRequest.status)'`,
    dropping resource/insertId noise ~5-10x) and byte-capped before the handoff
    (`CLOUD_DEBUG_MAX_BYTES`, default 200000; the tail is clipped — byte-accurate
    across locales, so multibyte logs are bounded too — and agy is told the clipped
    JSON is partial/invalid) — so the "cheap / lean handoff" claim holds even on
    noisy services where `--limit` alone bounds entry *count* but not byte volume.
  - `doctor` checks the new script/shim; `tests/` stub `gcloud` + `agy` and cover the
    fetch→digest, default `--since`, read-only (no writes / no `--apply` in the engine), and
    permission-denied paths.

## 0.14.0
- **`bin/` entrypoints — fixes `$CLAUDE_PLUGIN_ROOT` failures on marketplace installs**
  ([#11](https://github.com/yuting0624/antigravity-for-claude-code/issues/11)):
  `$CLAUDE_PLUGIN_ROOT` is only substituted in structured config (hooks/MCP/LSP) and is
  **not** exported to model-run Bash — so commands/skills that ran
  `"$CLAUDE_PLUGIN_ROOT/scripts/…"` expanded to an empty path and failed. Scripts are now
  invoked by **bare name via `bin/` shims** (Claude Code adds a plugin's `bin/` to the
  Bash-tool PATH): `agy-delegate` / `agy-job` / `agy-cost-compare` / `agy-doctor`. Commands,
  the skill, and the delegate subagent were updated; the PreToolUse gate accepts the bin
  names; `doctor` checks the shims. (`scripts/` is unchanged — the shims forward to it.)
- **Write-delegation guidance + guard**
  ([#10](https://github.com/yuting0624/antigravity-for-claude-code/issues/10)): without
  `--yolo`, headless agy only *describes* edits and returns a confident success **while
  writing no files**. The `delegate` command now makes `--yolo` explicit for write tasks
  (on a branch), notes the harness may prompt for / block `--dangerously-skip-permissions`,
  and flags the ~2-min sync Bash limit (→ background job). `agy-delegate.sh` now warns when a
  write-looking prompt lacks `--yolo`. (The verification gate already caught the no-write.)
- Thanks to **@erszcz** (#10) and **@Masterisk-F** (#11) for the reports.

## 0.13.0
- **Windows headless hang fixed / diagnosed** ([#6](https://github.com/yuting0624/antigravity-for-claude-code/issues/6)):
  on native Windows without a console (ConPTY), headless `agy -p` / `agy models` could
  hard-hang with a 0-byte log when stdio is redirected.
  - **`agy-delegate.sh`**: wraps agy in a wall-clock guard (GNU `timeout`/`gtimeout`,
    with `--kill-after`) sized from `--timeout` + head-room, so a hang now returns a
    structured **TIMEOUT (exit 12)** + `AGY_SIGNAL` instead of blocking forever. Warns on
    native Windows when no `timeout` binary is available.
  - **`doctor.sh`**: `agy models` (and the version probe) are now time-bounded and **distinguish a hang from an
    auth failure** — it no longer tells you to re-authenticate when agy is actually hung
    headless (the misdiagnosis that cost the reporter hours). A genuine empty result still
    reports "not authenticated".
  - **README**: added a Platform-support note (macOS/Linux/WSL supported; native Windows
    not recommended for headless delegation) and a known-limit entry.
  - **tests**: added a hang → wall-clock-guard → exit 12 case (skips cleanly without `timeout`).
  - Thanks to **@rokushikii** for the detailed, reproducible report.

## 0.12.0
- **Configurable executor model** (agy is multi-model): tiers still default to Gemini, but
  each is remappable to any `agy models` entry (Claude/GPT on plans that expose them) via
  `tier_flash` / `tier_flash_lo` / `tier_pro`, plus a `default_model` (exact name) option —
  all `CLAUDE_PLUGIN_OPTION_*`. Precedence: `--model` > explicit `--tier` > `default_model`
  > default tier. Keeps Gemini as the recommended default (a different/cheaper executor is
  what yields the cost + cross-model-verification benefit).
- **doctor**: tier-model check now respects the remaps and **warns instead of failing** when a
  model isn't in `agy models` (agy is plan-dependent), with a remap hint.
- (Reported via Reddit: agy supports Claude/GPT on non-Vertex plans.)

## 0.11.1
- **WSL slow-mount guard**: `agy-delegate.sh` warns when `--add-dir` targets a Windows
  mount (`/mnt/*`) under WSL — agy reads it over a slow 9p bridge, so even trivial calls
  can take 20s+ — and `doctor` flags a workspace on `/mnt/*`. Fix: keep the repo on the
  WSL Linux filesystem (`~`). Also documented in known-limits. (Reported via Reddit.)

## 0.11.0
- **Auto-injected routing policy** (`hooks/`): a `SessionStart` hook injects the
  plugin's **cost-aware** routing policy as session context (delegate above the
  break-even, keep Claude's context lean, always verify) so the discipline applies
  without invoking the skill. Toggle via the `coding_policy` plugin option. A second
  hook does a fast `agy` presence/auth check on session start.
- **Delegation subagent** (`agents/antigravity-delegate.md`): `tools: Bash, Read, Glob`
  with a `PreToolUse` gate (`hooks/validate-delegate-bash.sh`) that permits only the
  delegation wrapper — no `Write`/`Edit`, no arbitrary Bash — so file *writing* runs on
  agy/Gemini (no Claude tokens spent generating file contents); it returns a digest for
  Claude to verify.
- **Structured exit codes + signal**: `agy-delegate.sh` now classifies failures into
  `10` quota · `11` auth · `12` timeout · `13` agy-missing and prints a machine-readable
  `AGY_SIGNAL {...}` line; `agy-job.sh` surfaces the code/label/signal in `status`/`result`.
- **Plugin options** (`userConfig`): `default_tier`, `timeout`, `coding_policy` — read by
  the wrapper/hook via `CLAUDE_PLUGIN_OPTION_*` (explicit flags still override).
- **`/antigravity:research`** command: surfaces the skill's Claude-orchestrated deep-research
  recipe — agy fans out grounded web search (compact digests), Claude verifies each
  load-bearing claim across ≥2 independent sources and synthesizes a cited report.
- **`--print-command`** (agy-delegate dry run): prints the resolved `agy …` invocation
  without executing — for debugging/trust; works even without agy installed.
- **Plugin-contract test**: asserts the manifests, that every hook/agent file reference
  resolves, command/skill/agent frontmatter is present, and hook scripts are executable —
  catches a broken reference before release.
- **CI**: shellcheck + JSON validation now also cover `hooks/`.

## 0.10.0
- **Pricing config** (`prices.json`): single source of current Vertex rates (Opus 4.8
  5/25, Sonnet 4.6 3/15, Gemini 3.5 Flash 1.50/9, Gemini 3.1 Pro 2/12). `measure-session.py`
  now prints an estimated **USD** figure; `agy-cost-compare.sh` defaults come from it
  (env still overrides; Gemini rate picked by tier).
- **doctor**: validates each tier→model name still exists in `agy models` (guards against
  agy renaming models across versions).
- **CHANGELOG.md** added.
- **CI** (GitHub Actions): shellcheck + dependency-free test suite + JSON manifest
  validation on every push/PR.

## 0.9.0
- **Background jobs** (`scripts/agy-job.sh`, codex-style): `start`/`list`/`status`/
  `result`/`cancel`, daemonized worker + per-job registry. Slash commands
  `/antigravity:status|result|cancel`. For interactive sessions; headless stays synchronous.

## 0.8.0
- **Code-review fixes**: mktemp+trap for stderr (was a fixed `/tmp` path = concurrency
  race); friendly arg validation; content-anchored `usage()`; `--yolo` passthrough +
  div-by-zero guard in cost-compare; `with open` + scope caveat + multi-match warning in
  measure-session.
- **Slash commands** `/antigravity:delegate|review|setup`; `scripts/doctor.sh`;
  dependency-free `tests/run-tests.sh`.

## 0.7.x
- Repackaged for public release: sanitized internal identifiers, genericized references,
  MIT `LICENSE`, disclaimer.

## 0.4.0–0.6.0
- Deep-research recipe; verification gates incl. agy tamper-detection; cost-discipline
  section (break-even, lean context, digest, cache-TTL trap); `measure-session.py`;
  `docs/AB-RESULTS.md` (measured A/B) and `docs/DEMO-KIT.md`.

## 0.1.0–0.3.0
- Initial plugin: `agy-delegate.sh` wrapper, `antigravity` skill (SDLC model routing,
  conductor/orchestrator), `agy-cost-compare.sh`, marketplace + plugin manifests.
