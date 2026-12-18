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

# Each chat carries when its transcript last changed, so a new reply refreshes the preview.
u1=$("$h" list | python3 -c 'import json,sys; print([s for s in json.load(sys.stdin) if s["id"] == sys.argv[1]][0]["updated"])' "$id")
[[ $u1 =~ ^[0-9]+$ && $u1 -gt 0 ]] || fail "list gives the transcript's update time"
touch -d '+1 minute' "$tmp/projects/-p/$id.jsonl"
u2=$("$h" list | python3 -c 'import json,sys; print([s for s in json.load(sys.stdin) if s["id"] == sys.argv[1]][0]["updated"])' "$id")
(( u2 > u1 )) || fail "update time follows the transcript"

# The title cache: later lines are read on the next list, a replaced file from scratch.
f="$tmp/projects/-p/$id.jsonl"
[[ -s $tmp/state/omarchy-claude-history/titles.json ]] || fail "list keeps a title cache"
printf '{"type":"custom-title","customTitle":"Second name","sessionId":"%s"}\n' "$id" >>"$f"
"$h" list | grep -q '"title": "Second name"' || fail "cache picks up appended titles"
printf '{"type":"ai-title","aiTitle":"Half a li' >>"$f"
"$h" list | grep -q '"title": "Second name"' || fail "an unfinished line is left for later"
printf 'ne"}\n' >>"$f"
"$h" list | grep -q '"title": "Second name"' || fail "a custom title wins over a later AI title"
head -n 2 "$f" >"$f.new"; printf '{"type":"ai-title","aiTitle":"Fresh","sessionId":"%s"}\n' "$id" >>"$f.new"; mv "$f.new" "$f"
"$h" list | grep -q '"title": "Fresh"' || fail "a replaced transcript is read again"
echo '{not json' >"$tmp/state/omarchy-claude-history/titles.json"
"$h" list | grep -q '"title": "Fresh"' || fail "a broken cache is rebuilt"

# Preview of a long chat reads from the end: same messages as reading it whole.
long=22222222-3333-4444-5555-666666666666
python3 - "$tmp/projects/-p/$long.jsonl" <<'PY'
import json, sys
C = dict(separators=(",", ":"))
with open(sys.argv[1], "w") as f:
    for k in range(400):
        f.write(json.dumps({"type": "user", "message": {"content": f"question {k}"}}, **C) + "\n")
        f.write(json.dumps({"type": "user", "message": {"content": [{"type": "tool_result", "content": "x" * 20000}]}}, **C) + "\n")
        for part in range(2):
            f.write(json.dumps({"type": "assistant", "message": {"content": [{"type": "text", "text": f"answer {k} part {part}"}]}}, **C) + "\n")
PY
"$h" preview "$long" | python3 -c '
import json, sys
d = json.load(sys.stdin)
texts = [m["blocks"][0]["x"] for m in d]
assert len(d) == 16, len(d)
assert texts[-1] == "answer 399 part 0" and d[-1]["blocks"][1]["x"] == "answer 399 part 1", texts[-1]
assert texts[0] == "question 392", texts[0]
' || fail "preview from the end of a long chat"

# Search: many tool lines with the word before the message that says it.
noisy=33333333-4444-5555-6666-777777777777
{ for k in $(seq 50); do echo '{"type":"user","message":{"content":[{"type":"tool_result","content":"quokka noise"}]}}'; done
  echo '{"type":"user","message":{"content":"where is the quokka?"}}'; } >"$tmp/projects/-p/$noisy.jsonl"
"$h" search "quokka" | grep -q "$noisy" || fail "search looks past tool output that holds the word"

# Reader of a chat longer than its limit: an early hit stays in the window.
huge=44444444-5555-6666-7777-888888888888
python3 - "$tmp/projects/-p/$huge.jsonl" <<'PY'
import json, sys
with open(sys.argv[1], "w") as f:
    for k in range(2100):
        f.write(json.dumps({"type": "user" if k % 2 == 0 else "assistant", "message": {"content": "pangolin" if k == 10 else f"m {k}"}}, separators=(",", ":")) + "\n")
PY
"$h" full "$huge" "pangolin" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert len(d) == 2000 and any(m["hit"] for m in d)' || fail "full keeps an early hit"

# Rename appends at the real end, even when the file grew after it was opened.
"$h" rename "$id" "Third name"
tail -n 1 "$f" | grep -q '"customTitle":"Third name"' || fail "rename appends a line"
echo "helper tests ok"
