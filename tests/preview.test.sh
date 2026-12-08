#!/usr/bin/env bash
# bash tests/preview.test.sh — the preview's markdown and LaTeX cleanup.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
id=11111111-2222-3333-4444-555555555555
mkdir -p "$tmp/projects/-x"
jq -nc --arg id "$id" '
  {type:"user", sessionId:$id, message:{role:"user", content:"hola <img src=\"https://example.invalid/t\">"}},
  {type:"user", sessionId:$id, isCompactSummary:true, message:{role:"user", content:"resumen"}},
  {type:"assistant", sessionId:$id, message:{role:"assistant", content:[{type:"text", text:"## Título\n\n**Negrita** y `code` con $\\beta_0 + \\hat y_i$, $\\hat\\theta \\sim \\mathcal N$ y $\\mathbb{R}^n$.\n\n$$\n\\frac{a}{b} \\cdot \\text{x}_c\n$$\n\n- uno\n> cita\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n```\nprint(1)\n```"}]}}
' > "$tmp/projects/-x/$id.jsonl"
out=$(CLAUDE_CONFIG_DIR=$tmp "$here/bin/claude-history" preview "$id")
check() { jq -e "$1" <<<"$out" >/dev/null || { echo "FAIL: $1"; echo "$out"; exit 1; }; }
check 'length == 2'
check '.[0].blocks[0].x == "hola"'   # tags are dropped, never rendered
check '[.[1].blocks[].t] == ["h","p","math","li","q","table","code"]'
check '.[1].blocks[0].x == "Título"'
check '.[1].blocks[1].x == "\ufdd0Negrita\ufdd1 y \ufdd4code\ufdd5 con β₀ + y\u0302ᵢ, θ\u0302 ∼ N y Rⁿ."'
check '.[1].blocks[2].x == "(a)/(b) · x_c"'
check '.[1].blocks[5].x == "a\tb\n1\t2" and .[1].blocks[5].h == true'
check '.[1].blocks[6].l == ""'
check '[.[1].blocks[] | select(.t == "code")][0].x == "print(1)"'
CLAUDE_CONFIG_DIR=$tmp "$here/bin/claude-history" preview 'bad;id' 2>/dev/null && { echo "FAIL: accepted a bad id"; exit 1; }
echo ok
