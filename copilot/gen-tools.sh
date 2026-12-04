#!/usr/bin/env bash
# Regenerates copilot/mcp-tools.json from the live server's tools/list (alynki/alynki#3453).
#
#   copilot/gen-tools.sh <token-file> [url]
#
# Copilot pins the tools because it cannot discover them: mcp.alynki.com answers initialize and
# tools/list with 401 to a caller with no token, so dynamic discovery finds nothing and no call
# ever prompts the sign-in. <token-file> holds an interactive credential (a person's tools are the
# ones Copilot gets); it is read with cat, sent only as the Authorization header, never printed.
# Writes each tool's name, description, inputSchema and annotations, sorted by name, then refuses
# unless the names equal the plugin's tool list (alynki-plugin/tools.txt and ask-tools.txt when present).
# Then sets alynki-plugin.json's functions ({name, description, capabilities.confirmation for each write tool, from confirm.json}: the admin centre requires a description
# on each function, alynki/alynki#3458) and run_for_functions to the same tools, in the same order.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tf=${1:?usage: copilot/gen-tools.sh <token-file> [url]}
url=${2:-https://mcp.alynki.com/mcp}
[ -s "$tf" ] || { echo "gen-tools.sh: cannot read the token file $tf" >&2; exit 1; }
hdr=(-H "Content-Type: application/json" -H "Accept: application/json, text/event-stream" -H "MCP-Protocol-Version: 2025-06-18")
auth() { printf 'header = "Authorization: Bearer %s"\n' "$(cat "$tf")"; }
heads=$(mktemp); trap 'rm -f "$heads"' EXIT
auth | curl -sf -K - "${hdr[@]}" -D "$heads" -X POST "$url" -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"copilot-gen-tools","version":"1"}}}' >/dev/null
sid=$({ grep -i '^mcp-session-id:' "$heads" || true; } | tr -d '\r' | awk '{print $2}') # a stateless server sends none
auth | curl -sf -K - "${hdr[@]}" ${sid:+-H "Mcp-Session-Id: $sid"} -X POST "$url" -d '{"jsonrpc":"2.0","method":"notifications/initialized"}' >/dev/null
r=$(auth | curl -sf -K - "${hdr[@]}" ${sid:+-H "Mcp-Session-Id: $sid"} -X POST "$url" -d '{"jsonrpc":"2.0","id":2,"method":"tools/list"}')
d=$(printf '%s' "$r" | sed -n 's/^data: //p' | tail -1); [ -n "$d" ] || d=$r
printf '%s' "$d" | jq -e '.result.nextCursor == null' >/dev/null || { echo "gen-tools.sh: tools/list is paged; this script reads one page" >&2; exit 1; }
printf '%s' "$d" | jq '{tools: [.result.tools[] | {name, description, inputSchema} + (if .annotations then {annotations} else {} end)] | sort_by(.name)}' >"$here/mcp-tools.json.new"
want=$(cat "$here/../alynki-plugin/tools.txt" "$here/../alynki-plugin/ask-tools.txt" 2>/dev/null | sort)
got=$(jq -r '.tools[].name' "$here/mcp-tools.json.new" | sort)
[ "$got" = "$want" ] || { rm -f "$here/mcp-tools.json.new"; echo "gen-tools.sh: the server's tools differ from the plugin's tool list; update the list first" >&2; exit 1; }
mv "$here/mcp-tools.json.new" "$here/mcp-tools.json"
# Every state-changing tool (readOnlyHint not true) carries a confirmation prompt from confirm.json
# (name -> {title, body}); Copilot shows it before the call (Microsoft Teams Store ticket 6016902, issue 12).
# Refuse when a write tool has no entry, or an entry names no tool or a read-only tool.
jq -e -n --slurpfile t "$here/mcp-tools.json" --slurpfile c "$here/confirm.json" '
  ([$t[0].tools[] | select(.annotations.readOnlyHint != true) | .name] | sort) as $w
  | ($c[0] | keys | sort) as $k
  | ($w - $k) as $missing | ($k - $w) as $extra
  | if ($missing | length) > 0 or ($extra | length) > 0 then error("confirm.json mismatch: missing \($missing) extra \($extra)") else true end' >/dev/null \
  || { echo "gen-tools.sh: confirm.json must have exactly one entry for each state-changing tool" >&2; exit 1; }
jq --slurpfile t "$here/mcp-tools.json" --slurpfile c "$here/confirm.json" '.functions = [$t[0].tools[] | {name, description}
    + (if $c[0][.name] then {capabilities: {confirmation: ({type: "AdaptiveCard"} + $c[0][.name])}} else {} end)]
  | .runtimes[0].run_for_functions = [$t[0].tools[].name]' "$here/alynki-plugin.json" >"$here/alynki-plugin.json.new"
mv "$here/alynki-plugin.json.new" "$here/alynki-plugin.json"
echo "wrote $here/mcp-tools.json and the functions of $here/alynki-plugin.json ($(jq '.tools | length' "$here/mcp-tools.json") tools)"
