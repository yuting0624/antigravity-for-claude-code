#!/usr/bin/env bash
# Shared auth-route detection and Consumer OAuth ToS §6 guard helpers.
#
# Sourced by scripts/agy-delegate.sh, scripts/agy-handoff.sh, scripts/doctor.sh,
# and hooks/check-agy.sh.
#
# Design constraints:
#   * Zero OS Keychain secret reads (never calls macOS `security -w`, never reads
#     or prints token values or API keys).
#   * Bash 3.2 + BSD userland portable (macOS /bin/bash 3.2.57).
#   * Fail-closed ONLY on high-confidence Consumer OAuth (`consumer` + `high`);
#     ambiguous (`unknown_oauth`) and fresh/unauthenticated (`unknown`) states
#     never block.

# Return 0 when $1 (trimmed, ASCII-lowercased) is one of `true`, `1`, or `on`
# (matching agy's boolean env var parser — NOT `yes`).
agy_env_truthy() {
  local v="${1:-}"
  v="${v#"${v%%[![:space:]]*}"}"
  v="${v%"${v##*[![:space:]]}"}"
  [ -n "$v" ] || return 1
  v="$(printf '%s' "$v" | tr '[:upper:]' '[:lower:]')"
  case "$v" in
    true|1|on) return 0 ;;
    *) return 1 ;;
  esac
}

# Detect the effective agy auth route without reading any OS Keychain secrets.
# Prints one TAB-separated line: `<route>\t<confidence>\t<source>`
#   route:      gateway | adc | gemini_api_key | gcp | wif | consumer | unknown_oauth | unknown
#   confidence: high | medium | low | none
# Optional $1: raw value of `--settings <inline-json-or-path>` if passed to agy-delegate.
agy_detect_auth_route() {
  local custom_settings="${1:-}"
  local gw_env="${AGY_LLM_GATEWAY_URL:-${AGY_GATEWAY_URL:-}}"
  local app_dir="${HOME:-}/.gemini/antigravity-cli"
  local cfg_dir="${AGY_CONFIG_DIR:-${HOME:-}/.gemini/config}"

  local has_mdm=0
  if [ -n "${AGY_ADMIN_SETTINGS_PATH:-}" ]; then
    [ -r "$AGY_ADMIN_SETTINGS_PATH" ] && has_mdm=1
  else
    if [ -r "/etc/antigravity/admin_settings.json" ] \
       || [ -r "/Library/Application Support/Antigravity/admin_settings.json" ] \
       || { [ -n "${ProgramData:-}" ] && [ -r "${ProgramData}/Antigravity/admin_settings.json" ]; }; then
      has_mdm=1
    fi
  fi

  # Fast path when no auth/config signals exist on disk or in the environment.
  if [ "$has_mdm" -eq 0 ] && [ -z "$custom_settings" ] && [ -z "$gw_env" ] && [ -z "${AGY_ADC_AUTH:-}" ] \
     && [ ! -r "$cfg_dir/config.json" ] \
     && [ ! -r "$app_dir/settings.json" ] \
     && [ ! -r "$app_dir/antigravity-oauth-token" ] \
     && [ ! -r "$app_dir/cache/onboarding.json" ]; then
    printf 'unknown\tnone\tnone\n'
    return 0
  fi

  if ! command -v python3 >/dev/null 2>&1; then
    if [ -n "${gw_env#"${gw_env%%[![:space:]]*}"}" ]; then
      printf 'gateway\thigh\tenv\n'
      return 0
    fi
    if agy_env_truthy "${AGY_ADC_AUTH:-}"; then
      printf 'adc\thigh\tAGY_ADC_AUTH\n'
      return 0
    fi
    printf 'unknown\tnone\tno_python3\n'
    return 0
  fi

  python3 - "$custom_settings" <<'PY' 2>/dev/null || printf 'unknown\tnone\terror\n'
import json
import os
import re
import sys

custom_settings = sys.argv[1] if len(sys.argv) > 1 else ""
home = os.environ.get("HOME") or ""
app_dir = os.path.join(home, ".gemini", "antigravity-cli") if home else ""
cfg_dir = os.environ.get("AGY_CONFIG_DIR") or (
    os.path.join(home, ".gemini", "config") if home else ""
)


def env_truthy(name):
    return (os.environ.get(name) or "").strip().lower() in ("true", "1", "on")


def load_json_dict(path):
    if not path:
        return {}
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            raw = fh.read()
    except OSError:
        return {}
    clean = re.sub(r"(?m)^[ \t]*//.*$", "", raw)
    try:
        data = json.loads(clean)
    except Exception:
        return {}
    return data if isinstance(data, dict) else {}


def load_custom_settings(raw):
    s = (raw or "").strip()
    if not s:
        return {}
    if s.startswith("{"):
        clean = re.sub(r"(?m)^[ \t]*//.*$", "", s)
        try:
            data = json.loads(clean)
            return data if isinstance(data, dict) else {}
        except Exception:
            return {}
    # Never stat UNC, Win32 device, or NT object paths.
    if s.startswith("\\\\") or s.startswith("\\??") or s.startswith("/??"):
        return {}
    if s.startswith("//") and not s.startswith("///"):
        ost = (os.environ.get("OSTYPE") or "").lower()
        if (
            os.name == "nt"
            or ost.startswith(("msys", "cygwin", "win32"))
            or bool(os.environ.get("MSYSTEM"))
        ):
            return {}
    return load_json_dict(s)


def find_admin_settings_path():
    override = (os.environ.get("AGY_ADMIN_SETTINGS_PATH") or "").strip()
    if override:
        return override if os.path.isfile(override) else ""
    candidates = [
        "/etc/antigravity/admin_settings.json",
        "/Library/Application Support/Antigravity/admin_settings.json",
    ]
    prog_data = (os.environ.get("ProgramData") or "").strip()
    if prog_data:
        candidates.append(os.path.join(prog_data, "Antigravity", "admin_settings.json"))
    for p in candidates:
        if os.path.isfile(p):
            return p
    return ""


def emit(route, conf, src):
    sys.stdout.write("%s\t%s\t%s\n" % (route, conf, src))
    sys.exit(0)


# (a) Enterprise gateway (MDM admin_settings.json, env, or user config.json)
mdm_path = find_admin_settings_path()
mdm = load_json_dict(mdm_path) if mdm_path else {}
mdm_gw = mdm.get("gateway") if isinstance(mdm.get("gateway"), dict) else {}
mdm_gw_disabled = mdm_gw.get("enabled") is False
mdm_gw_url = str(mdm_gw.get("url") or "").strip()

if mdm_gw_url and not mdm_gw_disabled:
    emit("gateway", "high", "admin_settings")

if not mdm_gw_disabled:
    env_gw = (
        os.environ.get("AGY_LLM_GATEWAY_URL")
        or os.environ.get("AGY_GATEWAY_URL")
        or ""
    ).strip()
    if env_gw:
        emit("gateway", "high", "env")
    user_cfg = load_json_dict(os.path.join(cfg_dir, "config.json")) if cfg_dir else {}
    cfg_gw = (
        user_cfg.get("gateway") if isinstance(user_cfg.get("gateway"), dict) else {}
    )
    cfg_gw_url = str(cfg_gw.get("url") or "").strip()
    if cfg_gw_url and cfg_gw.get("enabled") is not False:
        emit("gateway", "high", "user_config")

# (b) Vertex AI Application Default Credentials
if env_truthy("AGY_ADC_AUTH"):
    emit("adc", "high", "AGY_ADC_AUTH")

# (c) Direct Gemini API key (`modelProvider == "gemini"` from --settings or settings.json)
custom_obj = load_custom_settings(custom_settings)
settings_obj = (
    load_json_dict(os.path.join(app_dir, "settings.json")) if app_dir else {}
)
eff_provider = ""
eff_src = ""
if "modelProvider" in custom_obj and str(custom_obj.get("modelProvider") or "").strip():
    eff_provider = str(custom_obj.get("modelProvider")).strip().lower()
    eff_src = "--settings"
elif str(settings_obj.get("modelProvider") or "").strip():
    eff_provider = str(settings_obj.get("modelProvider")).strip().lower()
    eff_src = "settings.json"

if eff_provider == "gemini":
    emit("gemini_api_key", "high", eff_src)

# Load cache/onboarding.json once (used for conflict check on file tokens and OS keyring fallback)
onb_path = os.path.join(app_dir, "cache", "onboarding.json") if app_dir else ""
onb = load_json_dict(onb_path) if onb_path else {}
prev_auth = str(onb.get("previousAuthMethod") or "").strip().lower()

# (d) File token (`~/.gemini/antigravity-cli/antigravity-oauth-token`)
# Only act when top-level "token" is a non-empty dict; never read or print secret values.
tok_path = os.path.join(app_dir, "antigravity-oauth-token") if app_dir else ""
tok = load_json_dict(tok_path) if tok_path else {}
tok_inner = tok.get("token")
has_file_token = isinstance(tok_inner, dict) and len(tok_inner) > 0
if has_file_token:
    auth_method = str(tok.get("auth_method") or "").strip().lower()
    wif_provider = str(tok.get("wif_provider") or "").strip()
    if wif_provider or auth_method == "wif":
        emit("wif", "high", "oauth_token_file")
    if auth_method == "gcp":
        emit("gcp", "high", "oauth_token_file")
    if auth_method == "consumer":
        if prev_auth in ("gcp", "wif"):
            emit("unknown_oauth", "low", "oauth_token_file_conflict")
        emit("consumer", "high", "oauth_token_file")

# (e) OS Keyring fallback via cache/onboarding.json (plus cli.log tie-breaker on mixed history)
if onb:
    if prev_auth == "gcp":
        emit("gcp", "high", "onboarding.json")
    if prev_auth == "wif":
        emit("wif", "high", "onboarding.json")

    ent = onb.get("enterpriseOnboardingComplete") is True
    cons = onb.get("consumerOnboardingComplete") is True
    leg = onb.get("onboardingComplete") is True
    file_only_host = (
        bool(app_dir and os.path.exists(os.path.join(app_dir, "cache", "antigravity-keyring-unavailable")))
        or env_truthy("AGY_CLI_FORCE_FILE_TOKEN_STORAGE")
    )

    if ent and not cons and not leg:
        emit("gcp", "high", "onboarding.json")

    if prev_auth == "consumer" or ((cons or leg) and not ent and prev_auth == ""):
        if file_only_host and not has_file_token:
            emit("unknown", "none", "file_storage_no_token")
        emit("consumer", "high", "onboarding.json")

    if (cons or leg) and ent and prev_auth == "":
        if file_only_host and not has_file_token:
            emit("unknown", "none", "file_storage_no_token")
        cli_log = os.path.join(app_dir, "cli.log") if app_dir else ""
        last_method = ""
        if cli_log and os.path.isfile(cli_log):
            try:
                sz = os.path.getsize(cli_log)
                chunks = []
                with open(cli_log, "rb") as fh:
                    if sz <= 20 * 1024 * 1024:
                        chunks.append(fh.read())
                    else:
                        chunks.append(fh.read(1024 * 1024))
                        fh.seek(max(0, sz - 1024 * 1024))
                        chunks.append(fh.read())
                for chunk in chunks:
                    for line in chunk.decode("utf-8", errors="replace").splitlines():
                        if "applyAuthResult:" in line:
                            m = re.search(r"\bauthMethod=([A-Za-z0-9_-]+)", line)
                            if m:
                                last_method = m.group(1).strip().lower()
            except OSError:
                pass
        if last_method == "gcp":
            emit("gcp", "medium", "cli.log")
        if last_method == "wif":
            emit("wif", "medium", "cli.log")
        if last_method == "consumer":
            emit("consumer", "high", "cli.log")
        emit("unknown_oauth", "low", "onboarding.json")

if has_file_token:
    emit("unknown_oauth", "low", "oauth_token_file")

emit("unknown", "none", "none")
PY
}

# Print remediation instructions when Consumer OAuth is blocked before spawning agy.
# $1 = caller name (e.g. agy-delegate or agy-handoff), $2 = detection source
agy_print_consumer_oauth_block() {
  local caller="${1:-agy-delegate}" src="${2:-oauth}"
  cat >&2 <<EOF
${caller}: blocked — Consumer OAuth detected (${src}).
${caller}: Driving \`agy\` from third-party agents (such as Claude Code) under a consumer
${caller}: login (Free, Google AI Pro/Ultra, or Google Workspace signed in via
${caller}: "1. Google OAuth") is prohibited by Antigravity Additional Terms §6
${caller}: (https://antigravity.google/terms, https://antigravity.google/docs/faq)
${caller}: and may result in automated HTTP 403 / account restrictions.
${caller}:
${caller}: Switch to a supported authentication route:
${caller}:   1. Google Cloud project (PayGo or Gemini Enterprise):
${caller}:      run \`agy\` -> \`/logout\` -> choose "2. Use a Google Cloud project"
${caller}:   2. Vertex AI ADC (headless / VM / CI):
${caller}:      export AGY_ADC_AUTH=true GOOGLE_CLOUD_PROJECT=<id> GOOGLE_CLOUD_LOCATION=global
${caller}:   3. Gemini API key:
${caller}:      set {"modelProvider":"gemini"} in ~/.gemini/antigravity-cli/settings.json
${caller}:      and export GEMINI_API_KEY=<key>
${caller}:   4. Official stateless API-key CLI for agents (no GCP setup):
${caller}:      https://github.com/google-gemini/gemini-api-cli
${caller}:
${caller}: (Human-only override, at your own risk: set AGY_ALLOW_CONSUMER_OAUTH=1 in your shell environment.)
EOF
}
