#!/usr/bin/env bash
# bash tests/helper.test.sh — rename, pin, search and transcript on a throwaway Claude dir.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export CLAUDE_CONFIG_DIR=$tmp XDG_STATE_HOME=$tmp/state
id=11111111-2222-3333-4444-555555555555
mkdir -p "$tmp/projects/-p"
cat >"$tmp/projects/-p/$id.jsonl" <<JSON
{"type":"user","message":{"content":"Why does the reconnect test fail?"},"sessionId":"$id"}
{"type":"assistant","message":{"content":[{"type":"text","text":"It races the **close** handshake."}]}}
{"type":"user","message":{"content":[{"type":"tool_result","content":"zebra in tool output"}]}}
JSON
echo "{\"display\":\"hi\",\"timestamp\":1700000000000,\"project\":\"/tmp\",\"sessionId\":\"$id\"}" >"$tmp/history.jsonl"
h="$here/bin/claude-history"
fail() { echo "FAIL: $*" >&2; exit 1; }

"$h" rename "$id" $'My\x07 <b>title</b>'
"$h" list | grep -q '"title": "My <b>title</b>"' || fail "rename sets the title, control chars dropped"
! "$h" rename "$id" "   " 2>/dev/null || fail "empty title refused"
! "$h" rename "not-an-id" x 2>/dev/null || fail "invalid id refused"
"$h" pin "$id"; "$h" list | grep -q '"pinned": true' || fail "pin"
"$h" pin "$id"; "$h" list | grep -q '"pinned": false' || fail "unpin"
"$h" search "handshake races" | grep -q "$id" || fail "search finds words in replies"
"$h" search "zebra" | grep -q "$id" && fail "tool output never matches"
"$h" search "ab" | grep -qx '{}' || fail "short queries skip the search"
"$h" transcript "$id" | grep -q "It races the close handshake." || fail "transcript as plain text"
"$h" preview "$id" "handshake" | grep -q '"hit": true' || fail "preview marks the message a query lands on"
"$h" preview "$id" | grep -q '"hit": true' && fail "no hit without a query"
"$h" full "$id" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert len(d) == 2 and d[1]["blocks"][0]["x"] == "It races the \ufdd0close\ufdd1 handshake." and d[1]["ts"] == 0' || fail "full transcript as JSON"
"$h" full "$id" "handshake" | grep -q '"hit": true' || fail "full marks the message a query lands on"
echo "helper tests ok"
