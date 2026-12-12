#!/usr/bin/env bash
#
# SessionStart hook: inject this plugin's COST-AWARE routing policy as session
# context, so the discipline (delegate above the break-even, keep Claude's context
# lean, always verify agy's output) applies even when the `antigravity` skill isn't
# explicitly invoked. Prints the hookSpecificOutput JSON on stdout.
#
# Toggle off via plugin userConfig `coding_policy` (env CLAUDE_PLUGIN_OPTION_CODING_POLICY:
# off / false / 0 / no / disabled). Default: on.
#
set -uo pipefail
_src="$0"; _i=0
while [ -L "$_src" ] && [ "$_i" -lt 40 ]; do
  _i=$((_i + 1))
  _dir="$(CDPATH='' cd -P -- "$(dirname -- "$_src")" && pwd 2>/dev/null)" || break
  _next="$(readlink -- "$_src" 2>/dev/null)" || break
  case "$_next" in /*|[A-Za-z]:/*|[A-Za-z]:\\*) _src="$_next" ;; *) _src="$_dir/$_next" ;; esac
done
HERE="$(CDPATH='' cd -P -- "$(dirname -- "$_src")" && pwd 2>/dev/null || true)"
unset _src _dir _next _i

raw="$(printf '%s' "${CLAUDE_PLUGIN_OPTION_CODING_POLICY:-on}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
case "$raw" in
  off|false|0|no|disabled) exit 0 ;;
esac

[ -n "$HERE" ] && [ -r "$HERE/policy-context.json" ] && cat "$HERE/policy-context.json"
exit 0
