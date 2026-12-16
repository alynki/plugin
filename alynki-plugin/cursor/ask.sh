#!/bin/sh
# Cursor beforeMCPExecution hook: answers "ask" for the Alynki tools in ../ask-tools.txt, printing {} otherwise
# (https://cursor.com/docs/hooks). Cursor's CLI 2026.11.22 ignores this "ask"; the allowlist is what decides there.
# Needs jq. Without jq it prints "dependency jq is missing" on stderr and exits 2: Cursor blocks the call on exit 2
# and fails open (runs the tool unasked when it is on Cursor's allowlist or under --force) on any other non-zero
# exit, so 2 is what keeps a tool from running unasked (alynki/alynki#4625). On any other error Cursor's own
# approval applies.
set -u
# jq is checked before anything else; without it nothing is read or written (alynki/alynki#4625).
if ! command -v jq >/dev/null 2>&1; then
  echo "dependency jq is missing" >&2
  echo "jq: https://jqlang.org/download/" >&2
  exit 2
fi
here=$(cd "$(dirname "$0")" && pwd)
tool=$(jq -r 'select(.mcp_server_name == "plugin-alynki-alynki" or (.mcp_server_url // .url) == "https://mcp.alynki.com/mcp") | .tool_name // empty' 2>/dev/null) || tool=
if [ -n "$tool" ] && grep -qx -- "$tool" "$here/../ask-tools.txt" 2>/dev/null; then
  printf '{"permission": "ask", "user_message": "This Alynki tool changes who has access or manages agents.", "agent_message": "This Alynki tool asks a person each time."}\n'
else
  printf '{}\n'
fi
