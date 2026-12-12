#!/usr/bin/env bash
#
# SessionStart hook: lightweight check that the Antigravity CLI (`agy`) is usable
# and, when optional AGY_BLOCK_CONSUMER_OAUTH=1 policy is active, warns if
# high-confidence Consumer OAuth is configured.
# Warns on stderr but NEVER fails the session (always exits 0). The full health
# check lives in scripts/doctor.sh — this one stays fast (no `agy models` network
# call) so it doesn't slow every session start.
#
set -uo pipefail

if ! command -v agy >/dev/null 2>&1; then
  echo "[antigravity] agy not on PATH — install the Antigravity CLI to enable delegation:" >&2
  echo "[antigravity]   https://antigravity.google/docs/cli/using" >&2
  exit 0
fi

if ! agy --version >/dev/null 2>&1; then
  echo "[antigravity] agy is on PATH but '--version' failed — it may need authentication (run \`agy\` once)." >&2
fi

_src="$0"; _i=0
while [ -L "$_src" ] && [ "$_i" -lt 40 ]; do
  _i=$((_i + 1))
  _dir="$(CDPATH='' cd -P -- "$(dirname -- "$_src")" && pwd 2>/dev/null)" || break
  _next="$(readlink -- "$_src" 2>/dev/null)" || break
  case "$_next" in /*|[A-Za-z]:/*|[A-Za-z]:\\*) _src="$_next" ;; *) _src="$_dir/$_next" ;; esac
done
HERE="$(CDPATH='' cd -P -- "$(dirname -- "$_src")" && pwd 2>/dev/null || true)"
unset _src _dir _next _i
AUTH_LIB="${HERE:+$HERE/../scripts/lib/auth-check.sh}"
if [ -n "$AUTH_LIB" ] && [ -r "$AUTH_LIB" ]; then
  # shellcheck source=../scripts/lib/auth-check.sh
  . "$AUTH_LIB"
  if agy_env_truthy "${AGY_BLOCK_CONSUMER_OAUTH:-}" && ! agy_env_truthy "${AGY_ALLOW_CONSUMER_OAUTH:-}"; then
    AUTH_LINE="$(agy_detect_auth_route "" 2>/dev/null || true)"
    AUTH_ROUTE=""; AUTH_CONF=""; AUTH_SRC=""
    IFS=$'\t' read -r AUTH_ROUTE AUTH_CONF AUTH_SRC <<EOF
$AUTH_LINE
EOF
    if [ "$AUTH_ROUTE" = "consumer" ] && [ "$AUTH_CONF" = "high" ]; then
      echo "[antigravity] WARNING: Consumer OAuth detected ($AUTH_SRC) while AGY_BLOCK_CONSUMER_OAUTH=${AGY_BLOCK_CONSUMER_OAUTH} is active — delegations will be blocked (exit 11)." >&2
      echo "[antigravity]   Switch to: '2. Use a Google Cloud project' (PayGo/Gemini Enterprise), AGY_ADC_AUTH=true, {\"modelProvider\":\"gemini\"} + GEMINI_API_KEY, or unset AGY_BLOCK_CONSUMER_OAUTH" >&2
    fi
  fi
fi

exit 0
