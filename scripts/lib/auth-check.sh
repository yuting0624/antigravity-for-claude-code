#!/usr/bin/env bash
# Shared auth-route detection and Consumer OAuth ToS §6 guard helpers.
#
# Sourced by scripts/agy-delegate.sh, scripts/agy-handoff.sh, scripts/agy-job.sh,
# scripts/doctor.sh, and hooks/check-agy.sh.
#
# Design constraints:
#   * Zero OS Keychain secret reads (never calls macOS `security -w`, never reads
#     or prints token values or API keys).
#   * Bash 3.2 + BSD userland portable (macOS /bin/bash 3.2.57); probes Python 3
#     across `python3`, `python`, and `py -3`, with a pure-POSIX shell fallback
#     when no Python 3 interpreter is on PATH.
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

_agy_on_windows() {
  case "${OSTYPE:-}" in msys*|cygwin*|win32*) return 0 ;; esac
  if [ -n "${MSYSTEM:-}" ]; then return 0; fi
  case "$(uname -s 2>/dev/null || true)" in MINGW*|MSYS*|CYGWIN*) return 0 ;; esac
  return 1
}

# True when $1 is a Windows UNC, Win32 device, or NT object path that must not
# be passed to filesystem stat calls (prevents outbound SMB/NTLM lookups).
_agy_is_unsafe_path() {
  case "${1:-}" in
    '\\'*|'\??'*|'/??'*) return 0 ;;
    '///'*) return 1 ;;
    '//'*) if _agy_on_windows; then return 0; fi ;;
  esac
  return 1
}

# Probe Python 3 across `python3`, `python` (verifying major >= 3), and `py -3`.
# Prints the command on stdout and returns 0 when a working Python 3 is found.
_agy_find_python3() {
  if command -v python3 >/dev/null 2>&1 \
     && python3 -c 'import sys; sys.exit(0 if sys.version_info[0] >= 3 else 1)' >/dev/null 2>&1; then
    printf 'python3\n'
    return 0
  fi
  if command -v python >/dev/null 2>&1 \
     && python -c 'import sys; sys.exit(0 if sys.version_info[0] >= 3 else 1)' >/dev/null 2>&1; then
    printf 'python\n'
    return 0
  fi
  if command -v py >/dev/null 2>&1 \
     && py -3 -c 'import sys; sys.exit(0 if sys.version_info[0] >= 3 else 1)' >/dev/null 2>&1; then
    printf 'py -3\n'
    return 0
  fi
  return 1
}

# Strip full-line `//` JSONC comments and collapse newlines to spaces, ending
# with a single trailing newline so BSD `sed` always processes the line.
_agy_json_flatten_file() {
  local f="${1:-}"
  [ -n "$f" ] && [ -f "$f" ] && [ -r "$f" ] || return 1
  sed '/^[[:space:]]*\/\//d' "$f" 2>/dev/null | tr '\r\n' '  '
  printf '\n'
}

_agy_json_flatten_str() {
  printf '%s\n' "${1:-}" | sed '/^[[:space:]]*\/\//d' | tr '\r\n' '  '
  printf '\n'
}

# Extract the body of a `"gateway": { ... }` object from flattened JSON on stdin.
_agy_extract_gateway_block() {
  sed -n 's/.*"gateway"[[:space:]]*:[[:space:]]*{\([^}]*\)}.*/\1/p'
}

# Extract a trimmed, ASCII-lowercased JSON string field value from flattened JSON on stdin.
_agy_json_str_field() {
  local key="$1" val=""
  val="$(sed -n 's/.*"'"$key"'"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
  val="${val#"${val%%[![:space:]]*}"}"
  val="${val%"${val##*[![:space:]]}"}"
  printf '%s' "$val" | tr '[:upper:]' '[:lower:]'
}

# Pure-POSIX fallback for agy_detect_auth_route() when no Python 3 interpreter is
# on PATH (e.g. minimal containers or Windows Git Bash without Python). Mirrors the
# exact precedence of the Python detector without printing or storing token secrets
# and without using `grep -q` in pipelines (avoiding SIGPIPE under `set -o pipefail`).
_agy_detect_auth_route_posix() {
  local custom_settings="${1:-}" gw_env="${2:-}" app_dir="${3:-}" cfg_dir="${4:-}"

  # (a) Enterprise gateway (MDM admin_settings.json, env, or user config.json)
  local mdm_path="" mdm_ov="" pd="" cand=""
  if [ -n "${AGY_ADMIN_SETTINGS_PATH:-}" ]; then
    mdm_ov="$AGY_ADMIN_SETTINGS_PATH"
    mdm_ov="${mdm_ov#"${mdm_ov%%[![:space:]]*}"}"
    mdm_ov="${mdm_ov%"${mdm_ov##*[![:space:]]}"}"
    if [ -n "$mdm_ov" ] && ! _agy_is_unsafe_path "$mdm_ov" && [ -f "$mdm_ov" ] && [ -r "$mdm_ov" ]; then
      mdm_path="$mdm_ov"
    fi
  else
    pd="${ProgramData:-}"
    pd="${pd#"${pd%%[![:space:]]*}"}"
    pd="${pd%"${pd##*[![:space:]]}"}"
    for cand in \
      "/etc/antigravity/admin_settings.json" \
      "/Library/Application Support/Antigravity/admin_settings.json" \
      "${pd:+${pd}/Antigravity/admin_settings.json}"; do
      if [ -n "$cand" ] && ! _agy_is_unsafe_path "$cand" && [ -f "$cand" ] && [ -r "$cand" ]; then
        mdm_path="$cand"
        break
      fi
    done
  fi

  local mdm_gw_disabled=0 mdm_gw_blk=""
  if [ -n "$mdm_path" ]; then
    mdm_gw_blk="$(_agy_json_flatten_file "$mdm_path" | _agy_extract_gateway_block || true)"
    if printf '%s\n' "$mdm_gw_blk" | grep -E '"enabled"[[:space:]]*:[[:space:]]*false([^[:alnum:]_]|$)' >/dev/null 2>&1; then
      mdm_gw_disabled=1
    fi
    if [ "$mdm_gw_disabled" -eq 0 ] \
       && printf '%s\n' "$mdm_gw_blk" | grep -E '"url"[[:space:]]*:[[:space:]]*"[[:space:]]*[^"[:space:]]' >/dev/null 2>&1; then
      printf 'gateway\thigh\tadmin_settings\n'
      return 0
    fi
  fi

  if [ "$mdm_gw_disabled" -eq 0 ]; then
    local gw_trim="$gw_env"
    gw_trim="${gw_trim#"${gw_trim%%[![:space:]]*}"}"
    if [ -n "$gw_trim" ]; then
      printf 'gateway\thigh\tenv\n'
      return 0
    fi
    if [ -n "$cfg_dir" ] && [ -f "$cfg_dir/config.json" ] && [ -r "$cfg_dir/config.json" ]; then
      local cfg_gw_blk=""
      cfg_gw_blk="$(_agy_json_flatten_file "$cfg_dir/config.json" | _agy_extract_gateway_block || true)"
      if ! printf '%s\n' "$cfg_gw_blk" | grep -E '"enabled"[[:space:]]*:[[:space:]]*false([^[:alnum:]_]|$)' >/dev/null 2>&1 \
         && printf '%s\n' "$cfg_gw_blk" | grep -E '"url"[[:space:]]*:[[:space:]]*"[[:space:]]*[^"[:space:]]' >/dev/null 2>&1; then
        printf 'gateway\thigh\tuser_config\n'
        return 0
      fi
    fi
  fi

  # (b) Vertex AI Application Default Credentials
  if agy_env_truthy "${AGY_ADC_AUTH:-}"; then
    printf 'adc\thigh\tAGY_ADC_AUTH\n'
    return 0
  fi

  # (c) Direct Gemini API key (`modelProvider == "gemini"` from --settings or settings.json)
  local cs="$custom_settings" cs_provider="" set_provider="" eff_provider="" eff_src=""
  cs="${cs#"${cs%%[![:space:]]*}"}"
  cs="${cs%"${cs##*[![:space:]]}"}"
  if [ -n "$cs" ]; then
    case "$cs" in
      '{'*)
        cs_provider="$(_agy_json_flatten_str "$cs" | _agy_json_str_field "modelProvider" || true)" ;;
      *)
        if ! _agy_is_unsafe_path "$cs" && [ -f "$cs" ] && [ -r "$cs" ]; then
          cs_provider="$(_agy_json_flatten_file "$cs" | _agy_json_str_field "modelProvider" || true)"
        fi ;;
    esac
  fi
  if [ -n "$cs_provider" ]; then
    eff_provider="$cs_provider"
    eff_src="--settings"
  elif [ -n "$app_dir" ] && [ -f "$app_dir/settings.json" ] && [ -r "$app_dir/settings.json" ]; then
    set_provider="$(_agy_json_flatten_file "$app_dir/settings.json" | _agy_json_str_field "modelProvider" || true)"
    if [ -n "$set_provider" ]; then
      eff_provider="$set_provider"
      eff_src="settings.json"
    fi
  fi
  if [ "$eff_provider" = "gemini" ]; then
    printf 'gemini_api_key\thigh\t%s\n' "$eff_src"
    return 0
  fi

  # Read onboarding previousAuthMethod once (non-secret; used for conflict check & OS keyring fallback)
  local onb_path="" prev_auth=""
  if [ -n "$app_dir" ]; then
    onb_path="$app_dir/cache/onboarding.json"
    if [ -f "$onb_path" ] && [ -r "$onb_path" ]; then
      prev_auth="$(_agy_json_flatten_file "$onb_path" | _agy_json_str_field "previousAuthMethod" || true)"
    fi
  fi

  # (d) File token (`~/.gemini/antigravity-cli/antigravity-oauth-token`)
  # Pipe directly into grep boolean tests so token contents never enter shell vars or stdout/stderr.
  local tok_path="" has_file_token=0
  if [ -n "$app_dir" ]; then
    tok_path="$app_dir/antigravity-oauth-token"
    if [ -f "$tok_path" ] && [ -r "$tok_path" ] \
       && _agy_json_flatten_file "$tok_path" | grep -E '"token"[[:space:]]*:[[:space:]]*[{][[:space:]]*"' >/dev/null 2>&1; then
      has_file_token=1
      if _agy_json_flatten_file "$tok_path" | grep -E '"wif_provider"[[:space:]]*:[[:space:]]*"[[:space:]]*[^"[:space:]]' >/dev/null 2>&1 \
         || _agy_json_flatten_file "$tok_path" | grep -Ei '"auth_method"[[:space:]]*:[[:space:]]*"[[:space:]]*wif[[:space:]]*"' >/dev/null 2>&1; then
        printf 'wif\thigh\toauth_token_file\n'
        return 0
      fi
      if _agy_json_flatten_file "$tok_path" | grep -Ei '"auth_method"[[:space:]]*:[[:space:]]*"[[:space:]]*gcp[[:space:]]*"' >/dev/null 2>&1; then
        printf 'gcp\thigh\toauth_token_file\n'
        return 0
      fi
      if _agy_json_flatten_file "$tok_path" | grep -Ei '"auth_method"[[:space:]]*:[[:space:]]*"[[:space:]]*consumer[[:space:]]*"' >/dev/null 2>&1; then
        if [ "$prev_auth" = "gcp" ] || [ "$prev_auth" = "wif" ]; then
          printf 'unknown_oauth\tlow\toauth_token_file_conflict\n'
          return 0
        fi
        printf 'consumer\thigh\toauth_token_file\n'
        return 0
      fi
    fi
  fi

  # (e) OS Keyring fallback via cache/onboarding.json (plus cli.log tie-breaker on mixed history)
  if [ -n "$onb_path" ] && [ -f "$onb_path" ] && [ -r "$onb_path" ]; then
    if [ "$prev_auth" = "gcp" ]; then
      printf 'gcp\thigh\tonboarding.json\n'
      return 0
    fi
    if [ "$prev_auth" = "wif" ]; then
      printf 'wif\thigh\tonboarding.json\n'
      return 0
    fi

    local onb_flat="" ent=0 cons=0 leg=0 file_only_host=0
    onb_flat="$(_agy_json_flatten_file "$onb_path" || true)"
    if printf '%s\n' "$onb_flat" | grep -E '"enterpriseOnboardingComplete"[[:space:]]*:[[:space:]]*true([^[:alnum:]_]|$)' >/dev/null 2>&1; then
      ent=1
    fi
    if printf '%s\n' "$onb_flat" | grep -E '"consumerOnboardingComplete"[[:space:]]*:[[:space:]]*true([^[:alnum:]_]|$)' >/dev/null 2>&1; then
      cons=1
    fi
    if printf '%s\n' "$onb_flat" | grep -E '"onboardingComplete"[[:space:]]*:[[:space:]]*true([^[:alnum:]_]|$)' >/dev/null 2>&1; then
      leg=1
    fi
    if [ -e "$app_dir/cache/antigravity-keyring-unavailable" ] \
       || agy_env_truthy "${AGY_CLI_FORCE_FILE_TOKEN_STORAGE:-}"; then
      file_only_host=1
    fi

    if [ "$ent" -eq 1 ] && [ "$cons" -eq 0 ] && [ "$leg" -eq 0 ]; then
      printf 'gcp\thigh\tonboarding.json\n'
      return 0
    fi

    if [ "$prev_auth" = "consumer" ] \
       || { { [ "$cons" -eq 1 ] || [ "$leg" -eq 1 ]; } && [ "$ent" -eq 0 ] && [ -z "$prev_auth" ]; }; then
      if [ "$file_only_host" -eq 1 ] && [ "$has_file_token" -eq 0 ]; then
        printf 'unknown\tnone\tfile_storage_no_token\n'
        return 0
      fi
      printf 'consumer\thigh\tonboarding.json\n'
      return 0
    fi

    if { [ "$cons" -eq 1 ] || [ "$leg" -eq 1 ]; } && [ "$ent" -eq 1 ] && [ -z "$prev_auth" ]; then
      if [ "$file_only_host" -eq 1 ] && [ "$has_file_token" -eq 0 ]; then
        printf 'unknown\tnone\tfile_storage_no_token\n'
        return 0
      fi
      local cli_log="$app_dir/cli.log" last_method=""
      if [ -f "$cli_log" ] && [ -r "$cli_log" ]; then
        last_method="$({ head -c 1048576 "$cli_log" 2>/dev/null || true; printf '\n'; tail -c 1048576 "$cli_log" 2>/dev/null || true; } \
          | sed -n -e '/applyAuthResult:/!d' -e 's/^/ /' -e 's/.*[^A-Za-z0-9_]authMethod=\([A-Za-z0-9_-][A-Za-z0-9_-]*\).*/\1/p' \
          | tail -n 1 \
          | tr '[:upper:]' '[:lower:]' || true)"
      fi
      case "$last_method" in
        gcp)      printf 'gcp\tmedium\tcli.log\n'; return 0 ;;
        wif)      printf 'wif\tmedium\tcli.log\n'; return 0 ;;
        consumer) printf 'consumer\thigh\tcli.log\n'; return 0 ;;
      esac
      printf 'unknown_oauth\tlow\tonboarding.json\n'
      return 0
    fi
  fi

  if [ "$has_file_token" -eq 1 ]; then
    printf 'unknown_oauth\tlow\toauth_token_file\n'
    return 0
  fi

  printf 'unknown\tnone\tno_python3\n'
  return 0
}

# Detect the effective agy auth route without reading any OS Keychain secrets.
# Prints one TAB-separated line: `<route>\t<confidence>\t<source>`
#   route:      gateway | adc | gemini_api_key | gcp | wif | consumer | unknown_oauth | unknown
#   confidence: high | medium | low | none
# Optional $1: raw value of `--settings <inline-json-or-path>` if passed to agy-delegate.
agy_detect_auth_route() {
  local custom_settings="${1:-}"
  local gw_env="${AGY_LLM_GATEWAY_URL:-${AGY_GATEWAY_URL:-}}"
  local app_dir=""
  if [ -n "${HOME:-}" ]; then
    app_dir="${HOME}/.gemini/antigravity-cli"
  fi
  local cfg_dir="${AGY_CONFIG_DIR:-}"
  if [ -z "$cfg_dir" ] && [ -n "${HOME:-}" ]; then
    cfg_dir="${HOME}/.gemini/config"
  fi

  local has_mdm=0 mdm_ov="" pd=""
  if [ -n "${AGY_ADMIN_SETTINGS_PATH:-}" ]; then
    mdm_ov="$AGY_ADMIN_SETTINGS_PATH"
    mdm_ov="${mdm_ov#"${mdm_ov%%[![:space:]]*}"}"
    mdm_ov="${mdm_ov%"${mdm_ov##*[![:space:]]}"}"
    if [ -n "$mdm_ov" ] && ! _agy_is_unsafe_path "$mdm_ov" && [ -r "$mdm_ov" ]; then
      has_mdm=1
    fi
  else
    pd="${ProgramData:-}"
    pd="${pd#"${pd%%[![:space:]]*}"}"
    pd="${pd%"${pd##*[![:space:]]}"}"
    if [ -r "/etc/antigravity/admin_settings.json" ] \
       || [ -r "/Library/Application Support/Antigravity/admin_settings.json" ] \
       || { [ -n "$pd" ] && ! _agy_is_unsafe_path "${pd}/Antigravity/admin_settings.json" && [ -r "${pd}/Antigravity/admin_settings.json" ]; }; then
      has_mdm=1
    fi
  fi

  # Fast path when no auth/config signals exist on disk or in the environment.
  if [ "$has_mdm" -eq 0 ] && [ -z "$custom_settings" ] && [ -z "$gw_env" ] && [ -z "${AGY_ADC_AUTH:-}" ] \
     && { [ -z "$cfg_dir" ] || [ ! -r "$cfg_dir/config.json" ]; } \
     && { [ -z "$app_dir" ] || { [ ! -r "$app_dir/settings.json" ] \
          && [ ! -r "$app_dir/antigravity-oauth-token" ] \
          && [ ! -r "$app_dir/cache/onboarding.json" ]; }; }; then
    printf 'unknown\tnone\tnone\n'
    return 0
  fi

  local py_cmd=""
  if ! py_cmd="$(_agy_find_python3)"; then
    _agy_detect_auth_route_posix "$custom_settings" "$gw_env" "$app_dir" "$cfg_dir"
    return 0
  fi

  local py_argv=()
  case "$py_cmd" in
    "py -3") py_argv=(py -3) ;;
    *)       py_argv=("$py_cmd") ;;
  esac

  "${py_argv[@]}" - "$custom_settings" <<'PY' 2>/dev/null || printf 'unknown\tnone\terror\n'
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


def is_unsafe_path(p):
    if p.startswith("\\\\") or p.startswith("\\??") or p.startswith("/??"):
        return True
    if p.startswith("//") and not p.startswith("///"):
        ost = (os.environ.get("OSTYPE") or "").lower()
        if (
            os.name == "nt"
            or sys.platform.lower().startswith(("win", "msys", "cygwin"))
            or ost.startswith(("msys", "cygwin", "win32"))
            or bool(os.environ.get("MSYSTEM"))
        ):
            return True
    return False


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
    if is_unsafe_path(s):
        return {}
    return load_json_dict(s)


def find_admin_settings_path():
    override = (os.environ.get("AGY_ADMIN_SETTINGS_PATH") or "").strip()
    if override:
        if is_unsafe_path(override):
            return ""
        return override if os.path.isfile(override) else ""
    candidates = [
        "/etc/antigravity/admin_settings.json",
        "/Library/Application Support/Antigravity/admin_settings.json",
    ]
    prog_data = (os.environ.get("ProgramData") or "").strip()
    if prog_data:
        candidates.append(os.path.join(prog_data, "Antigravity", "admin_settings.json"))
    for p in candidates:
        if not is_unsafe_path(p) and os.path.isfile(p):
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
# $1 = caller name (e.g. agy-delegate, agy-handoff, or agy-job), $2 = detection source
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

# Synchronous pre-flight Consumer OAuth ToS §6 guard shared by agy-handoff and
# agy-job start (and any wrapper without its own signal() helper).
# Args: $1 = caller name (e.g. agy-handoff | agy-job)
#       $2 = optional --settings raw value (inline JSON or path)
#       $3 = optional model name for AGY_SIGNAL
# Returns 0 when allowed, or prints remediation + AGY_SIGNAL (and tees to
# AGY_USAGE_LOG / CLAUDE_PLUGIN_OPTION_USAGE_LOG if set) and returns 11.
agy_guard_consumer_oauth() {
  local caller="${1:-agy-delegate}" custom_settings="${2:-}" model="${3:-}"
  if agy_env_truthy "${AGY_ALLOW_CONSUMER_OAUTH:-}"; then
    return 0
  fi
  local auth_line="" auth_route="" auth_conf="" auth_src=""
  auth_line="$(agy_detect_auth_route "$custom_settings" 2>/dev/null || true)"
  IFS=$'\t' read -r auth_route auth_conf auth_src <<EOF
$auth_line
EOF
  if [ "$auth_route" = "consumer" ] && [ "$auth_conf" = "high" ]; then
    agy_print_consumer_oauth_block "$caller" "$auth_src"
    local safe_src="" safe_model="" sig_line="" ulog=""
    safe_src="$(printf '%s' "$auth_src" | tr '\n\r\t' '   ' | tr -d '"\\' | cut -c1-80)"
    safe_model="$(printf '%s' "$model" | tr '\n\r\t' '   ' | tr -d '"\\' | cut -c1-120)"
    sig_line="$(printf 'AGY_SIGNAL {"status":"CONSUMER_OAUTH_BLOCKED","reason":"Consumer OAuth detected (%s) — switch to GCP / Vertex ADC / Gemini API key (Antigravity ToS §6)","model":"%s","retry":""}' "$safe_src" "$safe_model")"
    printf '%s\n' "$sig_line" >&2
    ulog="${AGY_USAGE_LOG:-${CLAUDE_PLUGIN_OPTION_USAGE_LOG:-}}"
    if [ -n "$ulog" ]; then
      mkdir -p "$(dirname "$ulog")" 2>/dev/null || true
      printf '%s\n' "$sig_line" >>"$ulog" 2>/dev/null || true
    fi
    return 11
  fi
  return 0
}
