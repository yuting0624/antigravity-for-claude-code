---
description: Verify the Antigravity (agy) CLI is installed, inspect its auth route, and confirm the plugin is ready to use.
---

Run the plugin's doctor and report status.

Run: `agy-doctor`

Then summarize for the user:
- Is `agy` installed, and can it list models (i.e. authenticated)?
- Which **auth route** is active — Consumer OAuth (permitted for unmodified `agy -p` under the 2026-12-01 Antigravity Terms & FAQ; blocked only when `AGY_BLOCK_CONSUMER_OAUTH=1` is set), Google Cloud project (`2. Use a Google Cloud project` PayGo / Gemini Enterprise), Vertex AI ADC (`AGY_ADC_AUTH=true`), Gemini API key (`{"modelProvider": "gemini"}` + `GEMINI_API_KEY`), or Enterprise LLM Gateway?
- Are the plugin scripts and hooks executable?
- What Google Cloud project / region / tier models is `agy` configured for?

If anything is missing or failing, give the **exact** command to fix it:
- **Consumer OAuth blocked by `AGY_BLOCK_CONSUMER_OAUTH=1`** (opt-in enterprise policy): tell the user to switch via `agy` → `/logout` → **`2. Use a Google Cloud project`** (PayGo or Gemini Enterprise), or export `AGY_ADC_AUTH=true GOOGLE_CLOUD_PROJECT=<id> GOOGLE_CLOUD_LOCATION=global`, or set `{"modelProvider": "gemini"}` in `~/.gemini/antigravity-cli/settings.json` + `export GEMINI_API_KEY=<key>` (or unset `AGY_BLOCK_CONSUMER_OAUTH` if personal Consumer OAuth is allowed in their environment; for lightweight stateless API-key calls, mention official [`google-gemini/gemini-api-cli`](https://github.com/google-gemini/gemini-api-cli)).
- **Google Workspace account on Consumer OAuth (`1. Google OAuth`)**: note that Workspace accounts signed in via `1. Google OAuth` receive starter quota (no Gemini 4) — recommend `agy` → `/logout` → **`2. Use a Google Cloud project`** or `AGY_ADC_AUTH=true`.
- **`GEMINI_API_KEY` set without `"modelProvider": "gemini"`**: remind the user that `agy` ignores `GEMINI_API_KEY` on its own and needs `{"modelProvider": "gemini"}` in `~/.gemini/antigravity-cli/settings.json`.
- Missing CLI / non-executable scripts: give the exact install or `chmod +x` command.

Keep it short and actionable.
