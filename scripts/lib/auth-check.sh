#!/usr/bin/env bash
# Shared auth-route detection and optional Consumer OAuth policy guard helpers.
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
#   * Default-allow since v0.32.2 (running unmodified `agy -p` as a tool/subagent
#     is permitted under the 2026-12-01 Antigravity Terms & FAQ). When the opt-in
#     enterprise policy `AGY_BLOCK_CONSUMER_OAUTH=1|true|on` is set (and
#     `AGY_ALLOW_CONSUMER_OAUTH` is not truthy), fails closed ONLY on
#     high-confidence Consumer OAuth (`consumer` + `high`); ambiguous
#     (`unknown_oauth`) and fresh/unauthenticated (`unknown`) states never block.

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

# Depth-aware pure-POSIX awk JSON object inspector for comment-stripped JSON on stdin.
# Emits one TAB-separated line of whitelisted enum/boolean fields only (never arbitrary
# file text or secrets):
#   <gw_url>\t<gw_disabled>\t<model_provider>\t<prev_auth>\t<has_token>\t<has_wif>\t<auth_method>\t<ent><cons><leg>
# Only inspects depth-1 (top-level) keys and depth-2 keys directly inside top-level
# "gateway" (skipping nested objects/arrays at depth >= 3) and rejects malformed/unclosed
# or non-object JSON just like Python's json.loads().
_agy_posix_inspect_json() {
  awk '
    function trim_lower(s) {
      sub(/^[ \t\r\n]+/, "", s)
      sub(/[ \t\r\n]+$/, "", s)
      return tolower(s)
    }
    function hex_byte(h2,   d1, d2, hx) {
      hx = "0123456789abcdef"
      d1 = index(hx, tolower(substr(h2, 1, 1))) - 1
      d2 = index(hx, tolower(substr(h2, 2, 1))) - 1
      if (d1 < 0 || d2 < 0) return -1
      return d1 * 16 + d2
    }
    function record_val(vtype, vval,   v) {
      if (depth == 1) {
        if (k1 == "gateway") {
          gw_url = 0; gw_disabled = 0; in_gw = (vtype == "{") ? 1 : 0
        } else if (k1 == "token") {
          has_token = 0; in_tok = (vtype == "{") ? 1 : 0
        } else if (k1 == "modelProvider") {
          if (vtype == "str") {
            v = trim_lower(vval)
            model_provider = (v == "") ? "none" : ((v == "gemini") ? "gemini" : "other")
          } else {
            model_provider = "none"
          }
        } else if (k1 == "previousAuthMethod") {
          if (vtype == "str") {
            v = trim_lower(vval)
            if (v == "") prev_auth = "none"
            else if (v == "gcp" || v == "wif" || v == "consumer") prev_auth = v
            else prev_auth = "other"
          } else {
            prev_auth = "none"
          }
        } else if (k1 == "auth_method") {
          if (vtype == "str") {
            v = trim_lower(vval)
            if (v == "") auth_method = "none"
            else if (v == "gcp" || v == "wif" || v == "consumer") auth_method = v
            else auth_method = "other"
          } else {
            auth_method = "none"
          }
        } else if (k1 == "wif_provider") {
          has_wif = (vtype == "str" && trim_lower(vval) != "") ? 1 : 0
        } else if (k1 == "enterpriseOnboardingComplete") {
          ent = (vtype == "lit" && vval == "true") ? 1 : 0
        } else if (k1 == "consumerOnboardingComplete") {
          cons = (vtype == "lit" && vval == "true") ? 1 : 0
        } else if (k1 == "onboardingComplete") {
          leg = (vtype == "lit" && vval == "true") ? 1 : 0
        }
      } else if (depth == 2 && in_gw) {
        if (k2 == "url") {
          gw_url = (vtype == "str" && trim_lower(vval) != "") ? 1 : 0
        } else if (k2 == "enabled") {
          gw_disabled = (vtype == "lit" && vval == "false") ? 1 : 0
        }
      }
    }
    BEGIN {
      src = ""
      gw_url = 0; gw_disabled = 0; model_provider = "none"; prev_auth = "none"
      has_token = 0; has_wif = 0; auth_method = "none"; ent = 0; cons = 0; leg = 0
      in_gw = 0; in_tok = 0; k1 = ""; k2 = ""
      saw_root = 0; depth = 0; err = 0
    }
    { src = src $0 "\n" }
    END {
      pos = 1; len = length(src)
      while (pos <= len && !err) {
        ch = substr(src, pos, 1)
        if (ch == " " || ch == "\t" || ch == "\r" || ch == "\n") { pos++; continue }
        tok_type = ""; tok_val = ""
        if (ch == "{" || ch == "}" || ch == "[" || ch == "]" || ch == ":" || ch == ",") {
          tok_type = ch; tok_val = ch; pos++
        } else if (ch == "\"") {
          pos++; s = ""; closed = 0
          while (pos <= len) {
            c = substr(src, pos, 1)
            if (c == "\"") { pos++; closed = 1; break }
            if (c == "\n" || c == "\r" || c == "\t") { err = 1; break }
            if (c == "\\") {
              pos++
              if (pos > len) { err = 1; break }
              ec = substr(src, pos, 1)
              if (ec == "\"" || ec == "\\" || ec == "/") s = s ec
              else if (ec == "t") s = s "\t"
              else if (ec == "n") s = s "\n"
              else if (ec == "r") s = s "\r"
              else if (ec == "b" || ec == "f") s = s " "
              else if (ec == "u") {
                if (pos + 4 > len) { err = 1; break }
                hx = substr(src, pos + 1, 4)
                if (hx !~ /^[0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]$/) { err = 1; break }
                if (substr(hx, 1, 2) == "00") {
                  cp = hex_byte(substr(hx, 3, 2))
                  if (cp >= 32 && cp <= 126) s = s sprintf("%c", cp)
                  else if (cp == 9 || cp == 10 || cp == 13) s = s " "
                  else s = s "\\u" hx
                } else {
                  s = s "\\u" hx
                }
                pos += 4
              } else { err = 1; break }
              pos++; continue
            }
            s = s c; pos++
          }
          if (!closed) { err = 1; break }
          tok_type = "str"; tok_val = s
        } else {
          start = pos
          while (pos <= len) {
            c = substr(src, pos, 1)
            if (c == " " || c == "\t" || c == "\r" || c == "\n" || c == "," || c == "}" || c == "]" || c == ":" || c == "{" || c == "[" || c == "\"") break
            pos++
          }
          lit = substr(src, start, pos - start)
          if (lit == "true" || lit == "false" || lit == "null" || lit ~ /^-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?$/) {
            tok_type = "lit"; tok_val = lit
          } else {
            err = 1; break
          }
        }

        if (depth == 0) {
          if (!saw_root && tok_type == "{") {
            saw_root = 1; depth = 1; ctype[1] = "obj"; st[1] = "key_or_end"
          } else {
            err = 1; break
          }
          continue
        }

        cur_t = ctype[depth]; cur_s = st[depth]
        if (cur_t == "obj") {
          if (cur_s == "key_or_end") {
            if (tok_type == "}") {
              if (depth == 2) { in_gw = 0; in_tok = 0 }
              depth--
            } else if (tok_type == "str") {
              if (depth == 1) k1 = tok_val
              else if (depth == 2) {
                if (in_tok) has_token = 1
                if (in_gw) k2 = tok_val
              }
              st[depth] = "colon"
            } else { err = 1; break }
          } else if (cur_s == "key") {
            if (tok_type == "str") {
              if (depth == 1) k1 = tok_val
              else if (depth == 2) {
                if (in_tok) has_token = 1
                if (in_gw) k2 = tok_val
              }
              st[depth] = "colon"
            } else { err = 1; break }
          } else if (cur_s == "colon") {
            if (tok_type == ":") st[depth] = "val"
            else { err = 1; break }
          } else if (cur_s == "val") {
            if (tok_type == "{") {
              record_val("{", "")
              st[depth] = "comma_or_end"
              depth++; ctype[depth] = "obj"; st[depth] = "key_or_end"
            } else if (tok_type == "[") {
              record_val("[", "")
              st[depth] = "comma_or_end"
              depth++; ctype[depth] = "arr"; st[depth] = "val_or_end"
            } else if (tok_type == "str" || tok_type == "lit") {
              record_val(tok_type, tok_val)
              st[depth] = "comma_or_end"
            } else { err = 1; break }
          } else if (cur_s == "comma_or_end") {
            if (tok_type == ",") st[depth] = "key"
            else if (tok_type == "}") {
              if (depth == 2) { in_gw = 0; in_tok = 0 }
              depth--
            } else { err = 1; break }
          }
        } else {
          if (cur_s == "val_or_end" && tok_type == "]") {
            depth--
          } else if (cur_s == "val_or_end" || cur_s == "val") {
            if (tok_type == "{") {
              st[depth] = "comma_or_end"
              depth++; ctype[depth] = "obj"; st[depth] = "key_or_end"
            } else if (tok_type == "[") {
              st[depth] = "comma_or_end"
              depth++; ctype[depth] = "arr"; st[depth] = "val_or_end"
            } else if (tok_type == "str" || tok_type == "lit") {
              st[depth] = "comma_or_end"
            } else { err = 1; break }
          } else if (cur_s == "comma_or_end") {
            if (tok_type == ",") st[depth] = "val"
            else if (tok_type == "]") depth--
            else { err = 1; break }
          }
        }
      }
      if (!err && saw_root && depth == 0) {
        printf "%d\t%d\t%s\t%s\t%d\t%d\t%s\t%d%d%d\n", \
          gw_url, gw_disabled, model_provider, prev_auth, has_token, has_wif, auth_method, ent, cons, leg
      } else {
        printf "0\t0\tnone\tnone\t0\t0\tnone\t000\n"
      }
    }
  '
}

_agy_posix_inspect_file() {
  local f="${1:-}"
  if [ -n "$f" ] && [ -f "$f" ] && [ -r "$f" ]; then
    sed '/^[[:space:]]*\/\//d' "$f" 2>/dev/null | _agy_posix_inspect_json
  else
    printf '0\t0\tnone\tnone\t0\t0\tnone\t000\n'
  fi
}

_agy_posix_inspect_str() {
  printf '%s\n' "${1:-}" | sed '/^[[:space:]]*\/\//d' | _agy_posix_inspect_json
}

# Pure-POSIX fallback for agy_detect_auth_route() when no Python 3 interpreter is
# on PATH (e.g. minimal environments or Windows Git Bash without Python). Uses
# _agy_posix_inspect_json() to inspect top-level keys and top-level `gateway`
# fields accurately (ignoring nested keys and rejecting malformed JSON) without
# ever storing or emitting token secrets.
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

  local mdm_gw_disabled=0 mdm_gw_url=0 row=""
  if [ -n "$mdm_path" ]; then
    row="$(_agy_posix_inspect_file "$mdm_path" || true)"
    IFS=$'\t' read -r mdm_gw_url mdm_gw_disabled _ <<EOF
$row
EOF
    if [ "${mdm_gw_disabled:-0}" -eq 0 ] && [ "${mdm_gw_url:-0}" -eq 1 ]; then
      printf 'gateway\thigh\tadmin_settings\n'
      return 0
    fi
  fi

  if [ "${mdm_gw_disabled:-0}" -eq 0 ]; then
    local gw_trim="$gw_env"
    gw_trim="${gw_trim#"${gw_trim%%[![:space:]]*}"}"
    if [ -n "$gw_trim" ]; then
      printf 'gateway\thigh\tenv\n'
      return 0
    fi
    if [ -n "$cfg_dir" ] && [ -f "$cfg_dir/config.json" ] && [ -r "$cfg_dir/config.json" ]; then
      local cfg_gw_url=0 cfg_gw_disabled=0
      row="$(_agy_posix_inspect_file "$cfg_dir/config.json" || true)"
      IFS=$'\t' read -r cfg_gw_url cfg_gw_disabled _ <<EOF
$row
EOF
      if [ "${cfg_gw_disabled:-0}" -eq 0 ] && [ "${cfg_gw_url:-0}" -eq 1 ]; then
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
  local cs="$custom_settings" cs_provider="none" set_provider="none" eff_provider="none" eff_src=""
  cs="${cs#"${cs%%[![:space:]]*}"}"
  cs="${cs%"${cs##*[![:space:]]}"}"
  if [ -n "$cs" ]; then
    row=""
    case "$cs" in
      '{'*)
        row="$(_agy_posix_inspect_str "$cs" || true)" ;;
      *)
        if ! _agy_is_unsafe_path "$cs" && [ -f "$cs" ] && [ -r "$cs" ]; then
          row="$(_agy_posix_inspect_file "$cs" || true)"
        fi ;;
    esac
    if [ -n "$row" ]; then
      IFS=$'\t' read -r _ _ cs_provider _ <<EOF
$row
EOF
    fi
  fi
  if [ "${cs_provider:-none}" != "none" ]; then
    eff_provider="$cs_provider"
    eff_src="--settings"
  elif [ -n "$app_dir" ] && [ -f "$app_dir/settings.json" ] && [ -r "$app_dir/settings.json" ]; then
    row="$(_agy_posix_inspect_file "$app_dir/settings.json" || true)"
    IFS=$'\t' read -r _ _ set_provider _ <<EOF
$row
EOF
    if [ "${set_provider:-none}" != "none" ]; then
      eff_provider="$set_provider"
      eff_src="settings.json"
    fi
  fi
  if [ "$eff_provider" = "gemini" ]; then
    printf 'gemini_api_key\thigh\t%s\n' "$eff_src"
    return 0
  fi

  # Read cache/onboarding.json once (used for conflict check on file tokens & OS keyring fallback)
  local onb_path="" prev_auth="none" onb_flags="000" has_onb=0
  if [ -n "$app_dir" ]; then
    onb_path="$app_dir/cache/onboarding.json"
    if [ -f "$onb_path" ] && [ -r "$onb_path" ]; then
      row="$(_agy_posix_inspect_file "$onb_path" || true)"
      IFS=$'\t' read -r _ _ _ prev_auth _ _ _ onb_flags <<EOF
$row
EOF
      if [ "${prev_auth:-none}" != "none" ] || [ "${onb_flags:-000}" != "000" ]; then
        has_onb=1
      fi
    fi
  fi

  # (d) File token (`~/.gemini/antigravity-cli/antigravity-oauth-token`)
  # _agy_posix_inspect_file emits only whitelisted enum/boolean flags (never token secrets).
  local tok_path="" has_file_token=0 tok_has_wif=0 tok_auth_method="none"
  if [ -n "$app_dir" ]; then
    tok_path="$app_dir/antigravity-oauth-token"
    if [ -f "$tok_path" ] && [ -r "$tok_path" ]; then
      row="$(_agy_posix_inspect_file "$tok_path" || true)"
      IFS=$'\t' read -r _ _ _ _ has_file_token tok_has_wif tok_auth_method _ <<EOF
$row
EOF
      if [ "${has_file_token:-0}" -eq 1 ]; then
        if [ "${tok_has_wif:-0}" -eq 1 ] || [ "${tok_auth_method:-none}" = "wif" ]; then
          printf 'wif\thigh\toauth_token_file\n'
          return 0
        fi
        if [ "${tok_auth_method:-none}" = "gcp" ]; then
          printf 'gcp\thigh\toauth_token_file\n'
          return 0
        fi
        if [ "${tok_auth_method:-none}" = "consumer" ]; then
          if [ "${prev_auth:-none}" = "gcp" ] || [ "${prev_auth:-none}" = "wif" ]; then
            printf 'unknown_oauth\tlow\toauth_token_file_conflict\n'
            return 0
          fi
          printf 'consumer\thigh\toauth_token_file\n'
          return 0
        fi
      fi
    fi
  fi

  # (e) OS Keyring fallback via cache/onboarding.json (plus cli.log tie-breaker on mixed history)
  if [ "$has_onb" -eq 1 ]; then
    if [ "${prev_auth:-none}" = "gcp" ]; then
      printf 'gcp\thigh\tonboarding.json\n'
      return 0
    fi
    if [ "${prev_auth:-none}" = "wif" ]; then
      printf 'wif\thigh\tonboarding.json\n'
      return 0
    fi

    local ent=0 cons=0 leg=0 file_only_host=0
    case "${onb_flags:-000}" in
      1??) ent=1 ;;
    esac
    case "${onb_flags:-000}" in
      ?1?) cons=1 ;;
    esac
    case "${onb_flags:-000}" in
      ??1) leg=1 ;;
    esac
    if [ -e "$app_dir/cache/antigravity-keyring-unavailable" ] \
       || agy_env_truthy "${AGY_CLI_FORCE_FILE_TOKEN_STORAGE:-}"; then
      file_only_host=1
    fi

    if [ "$ent" -eq 1 ] && [ "$cons" -eq 0 ] && [ "$leg" -eq 0 ]; then
      printf 'gcp\thigh\tonboarding.json\n'
      return 0
    fi

    if [ "${prev_auth:-none}" = "consumer" ] \
       || { { [ "$cons" -eq 1 ] || [ "$leg" -eq 1 ]; } && [ "$ent" -eq 0 ] && [ "${prev_auth:-none}" = "none" ]; }; then
      if [ "$file_only_host" -eq 1 ] && [ "${has_file_token:-0}" -eq 0 ]; then
        printf 'unknown\tnone\tfile_storage_no_token\n'
        return 0
      fi
      printf 'consumer\thigh\tonboarding.json\n'
      return 0
    fi

    if { [ "$cons" -eq 1 ] || [ "$leg" -eq 1 ]; } && [ "$ent" -eq 1 ] && [ "${prev_auth:-none}" = "none" ]; then
      if [ "$file_only_host" -eq 1 ] && [ "${has_file_token:-0}" -eq 0 ]; then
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

  if [ "${has_file_token:-0}" -eq 1 ]; then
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

# Print remediation instructions when opt-in AGY_BLOCK_CONSUMER_OAUTH blocks Consumer OAuth before spawning agy.
# $1 = caller name (e.g. agy-delegate, agy-handoff, or agy-job), $2 = detection source
agy_print_consumer_oauth_block() {
  local caller="${1:-agy-delegate}" src="${2:-oauth}"
  cat >&2 <<EOF
${caller}: blocked — Consumer OAuth detected (${src}) while AGY_BLOCK_CONSUMER_OAUTH=${AGY_BLOCK_CONSUMER_OAUTH:-1} is active.
${caller}: AGY_BLOCK_CONSUMER_OAUTH (1|true|on) enforces a Google Cloud / Gemini API key / Enterprise
${caller}: Gateway policy and rejects consumer logins (Free, Google AI Pro/Ultra, or Google
${caller}: Workspace signed in via "1. Google OAuth").
${caller}:
${caller}: Switch to a Google Cloud or API-key authentication route:
${caller}:   1. Google Cloud project (PayGo or Gemini Enterprise):
${caller}:      run \`agy\` -> \`/logout\` -> choose "2. Use a Google Cloud project"
${caller}:   2. Vertex AI ADC (headless / VM / CI):
${caller}:      export AGY_ADC_AUTH=true GOOGLE_CLOUD_PROJECT=<id> GOOGLE_CLOUD_LOCATION=global
${caller}:   3. Gemini API key:
${caller}:      set {"modelProvider":"gemini"} in ~/.gemini/antigravity-cli/settings.json
${caller}:      and export GEMINI_API_KEY=<key>
${caller}:   4. Official stateless API-key CLI for agents (no Google Cloud setup):
${caller}:      https://github.com/google-gemini/gemini-api-cli
${caller}:
${caller}: Or, if consumer OAuth is permitted in your environment (unmodified \`agy -p\` is
${caller}: permitted under https://antigravity.google/terms §6), unset AGY_BLOCK_CONSUMER_OAUTH
${caller}: (or set AGY_ALLOW_CONSUMER_OAUTH=1 in your shell environment).
EOF
}

# Optional synchronous pre-flight Consumer OAuth policy guard shared by
# agy-delegate, agy-handoff, and agy-job start.
# Default (AGY_BLOCK_CONSUMER_OAUTH unset or non-truthy): returns 0 immediately.
# Opt-in (AGY_BLOCK_CONSUMER_OAUTH truthy 1|true|on and AGY_ALLOW_CONSUMER_OAUTH
# not truthy): blocks high-confidence Consumer OAuth (`consumer` + `high`) with
# remediation + AGY_SIGNAL (teeing to AGY_USAGE_LOG / CLAUDE_PLUGIN_OPTION_USAGE_LOG
# when set) and returns 11.
# Args: $1 = caller name (e.g. agy-delegate | agy-handoff | agy-job)
#       $2 = optional --settings raw value (inline JSON or path)
#       $3 = optional model name for AGY_SIGNAL
agy_guard_consumer_oauth() {
  local caller="${1:-agy-delegate}" custom_settings="${2:-}" model="${3:-}"
  if ! agy_env_truthy "${AGY_BLOCK_CONSUMER_OAUTH:-}"; then
    return 0
  fi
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
    sig_line="$(printf 'AGY_SIGNAL {"status":"CONSUMER_OAUTH_BLOCKED","reason":"Consumer OAuth detected (%s) while AGY_BLOCK_CONSUMER_OAUTH is active — switch to Google Cloud / Vertex ADC / Gemini API key or unset AGY_BLOCK_CONSUMER_OAUTH","model":"%s","retry":""}' "$safe_src" "$safe_model")"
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
