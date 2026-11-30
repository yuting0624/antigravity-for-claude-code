---
description: Verify the Antigravity (agy) CLI is installed, uses a ToS-compliant auth route, and the plugin is ready to use.
---

Run the plugin's doctor and report status.

Run: `agy-doctor`

Then summarize for the user:
- Is `agy` installed, and can it list models (i.e. authenticated)?
- Which **auth route** is active — compliant Google Cloud project (`2. Use a Google Cloud project` PayGo / Gemini Enterprise), Vertex AI ADC (`AGY_ADC_AUTH=true`), Gemini API key (`{"modelProvider": "gemini"}` + `GEMINI_API_KEY`), or Enterprise LLM Gateway — vs. **blocked Consumer OAuth** (Free, Google AI Pro/Ultra, or Workspace signed in via `1. Google OAuth`)?
- Are the plugin scripts and hooks executable?
- What GCP project / region / tier models is `agy` configured for?

If anything is missing or failing, give the **exact** command to fix it:
- **Consumer OAuth detected** (blocked under [Antigravity Additional Terms §6](https://antigravity.google/terms) and [FAQ](https://antigravity.google/docs/faq)): tell the user to switch via `agy` → `/logout` → **`2. Use a Google Cloud project`** (PayGo or Gemini Enterprise), or export `AGY_ADC_AUTH=true GOOGLE_CLOUD_PROJECT=<id> GOOGLE_CLOUD_LOCATION=global`, or set `{"modelProvider": "gemini"}` in `~/.gemini/antigravity-cli/settings.json` + `export GEMINI_API_KEY=<key>` (or use the official [`google-gemini/gemini-api-cli`](https://github.com/google-gemini/gemini-api-cli) for lightweight stateless API-key calls).
- **`GEMINI_API_KEY` set without `"modelProvider": "gemini"`**: remind the user that `agy` ignores `GEMINI_API_KEY` on its own and needs `{"modelProvider": "gemini"}` in `~/.gemini/antigravity-cli/settings.json`.
- Missing CLI / non-executable scripts: give the exact install or `chmod +x` command.

Keep it short and actionable.
