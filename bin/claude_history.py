#!/usr/bin/env python3
"""claude_history.py — the data side of bin/claude-history.

bin/claude-history validates nothing for these commands and passes the
directories first:

  list       <claude_dir> <state_dir>                 sessions, newest first (JSON)
  preview    <claude_dir> <state_dir> <id> [query]    the last messages, or those around a match
  full       <claude_dir> <state_dir> <id> [query]    the whole conversation (JSON)
  transcript <claude_dir> <state_dir> <id>            the whole conversation as plain text
  rename     <claude_dir> <state_dir> <id> <title>    append a custom-title entry
  search     <claude_dir> <state_dir> <query>         {id: snippet} of chats holding every word

Transcripts (~/.claude/projects/*/<id>.jsonl) only ever grow, so list keeps,
in <state_dir>/titles.json, how far it read each one and the titles found so
far; the next run reads only what was appended since.
"""
import glob, json, os, re, sys, unicodedata
from datetime import datetime

UUID_RE = re.compile(r"^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$")
MAX_SESSIONS, MAX_TEXT = 500, 240
CHUNK = 8 << 20


def fold(t):
    return "".join(c for c in unicodedata.normalize("NFD", t.lower()) if not unicodedata.combining(c))


def transcript_path(claude_dir, sid):
    if not UUID_RE.match(sid or ""):
        sys.stderr.write("invalid session id\n")
        sys.exit(2)
    found = glob.glob(os.path.join(glob.escape(claude_dir), "projects", "*", sid + ".jsonl"))
    return found[0] if found else None


# ================================================================ list
def clean(s, n=MAX_TEXT):
    s = " ".join(str(s or "").split())
    return s if len(s) <= n else s[: n - 1] + "…"


def scan_titles(path, start, custom, ai):
    """Read path from byte start to its last complete line; return where that
    ends and the latest custom and AI titles."""
    with open(path, "rb") as f:
        f.seek(start)
        pos, rest = start, b""     # pos: file offset where rest begins
        while True:
            chunk = f.read(CHUNK)
            if not chunk:
                break
            data = rest + chunk
            end = data.rfind(b"\n")
            if end < 0:
                rest = data
                continue
            for line in data[: end + 1].split(b"\n"):
                if b'"custom-title"' in line or b'"ai-title"' in line:
                    try:
                        e = json.loads(line)
                    except ValueError:
                        continue
                    if e.get("type") == "custom-title" and isinstance(e.get("customTitle"), str):
                        custom = e["customTitle"][:1000]
                    elif e.get("type") == "ai-title" and isinstance(e.get("aiTitle"), str):
                        ai = e["aiTitle"][:1000]
            pos += end + 1          # data starts at pos; its complete lines are consumed
            rest = data[end + 1:]
    return pos, custom, ai


def cached_titles(paths, state_dir):
    """{path: title} for paths, reading each only past where the cache left off."""
    cache_file = os.path.join(state_dir, "titles.json")
    try:
        with open(cache_file, encoding="utf-8") as f:
            cache = json.load(f)
        if not isinstance(cache, dict) or cache.get("v") != 1 or not isinstance(cache.get("files"), dict):
            raise ValueError
    except (OSError, ValueError):
        cache = {"v": 1, "files": {}}
    old, new, changed = cache["files"], {}, False
    for path in paths:
        try:
            st = os.stat(path)
        except OSError:
            continue
        c = old.get(path)
        ok = isinstance(c, dict) and c.get("ino") == st.st_ino and isinstance(c.get("off"), int) and 0 <= c["off"] <= st.st_size
        if ok and c["off"] == st.st_size:
            new[path] = c
            continue
        start, custom, ai = (c["off"], c.get("custom"), c.get("ai")) if ok else (0, None, None)
        try:
            off, custom, ai = scan_titles(path, start, custom, ai)
        except OSError:
            continue
        new[path] = {"ino": st.st_ino, "off": off, "custom": custom, "ai": ai}
        changed = True
    if changed or len(new) != len(old):
        try:
            os.makedirs(state_dir, exist_ok=True)
            tmp = cache_file + ".%d" % os.getpid()
            with open(tmp, "w", encoding="utf-8") as f:
                json.dump({"v": 1, "files": new}, f, ensure_ascii=False)
            os.replace(tmp, cache_file)
        except OSError:
            pass
    return {p: (c.get("custom") or c.get("ai")) for p, c in new.items()}


def cmd_list(claude_dir, state_dir):
    try:
        with open(os.path.join(state_dir, "pins"), encoding="utf-8") as f:
            pins = {l.strip() for l in f if l.strip()}
    except OSError:
        pins = set()

    sessions = {}
    try:
        with open(os.path.join(claude_dir, "history.jsonl"), encoding="utf-8", errors="replace") as f:
            for line in f:
                try:
                    e = json.loads(line)
                except ValueError:
                    continue
                sid = e.get("sessionId")
                if not isinstance(sid, str) or not UUID_RE.match(sid):
                    continue
                ts = e.get("timestamp")
                if not isinstance(ts, (int, float)):
                    continue
                text = e.get("display") if isinstance(e.get("display"), str) else ""
                s = sessions.get(sid)
                if s is None:
                    s = sessions[sid] = {"id": sid, "project": "", "first": ts, "last": ts,
                                         "prompts": 0, "firstPrompt": "", "lastPrompt": ""}
                s["prompts"] += 1
                if isinstance(e.get("project"), str):
                    s["project"] = e["project"][:1024]
                if ts <= s["first"]:
                    s["first"] = ts
                if ts >= s["last"]:
                    s["last"] = ts
                    if text.strip():
                        s["lastPrompt"] = text
                # The first real prompt names the session; slash commands are noise.
                if text.strip() and not s["firstPrompt"] and not text.lstrip().startswith("/"):
                    s["firstPrompt"] = text
    except FileNotFoundError:
        pass

    # Transcripts: which sessions can still be resumed, and their titles.
    paths = {}
    for path in glob.glob(os.path.join(glob.escape(claude_dir), "projects", "*", "*.jsonl")):
        sid = os.path.basename(path)[:-6]
        if sid in sessions:
            paths[path] = sid
    titles = {paths[p]: t for p, t in cached_titles(sorted(paths), state_dir).items() if t}
    resumable = set(paths.values())
    # When each transcript last changed (ms): Claude's replies land there and
    # not in history.jsonl, so the menu keys its preview cache on this.
    updated = {}
    for path, sid in paths.items():
        try:
            updated[sid] = max(updated.get(sid, 0), os.stat(path).st_mtime_ns // 1000000)
        except OSError:
            pass

    # Sessions running right now: Claude Code keeps <pid>.json per live process.
    # procStart is the process start time, so a recycled pid doesn't count.
    live = set()
    for path in glob.glob(os.path.join(glob.escape(claude_dir), "sessions", "*.json")):
        try:
            with open(path, encoding="utf-8") as f:
                rec = json.load(f)
            pid = int(rec.get("pid"))
            with open(f"/proc/{pid}/stat") as f:
                start = f.read().rsplit(")", 1)[1].split()[19]
            if str(rec.get("procStart")) == start and isinstance(rec.get("sessionId"), str):
                live.add(rec["sessionId"])
        except Exception:
            continue

    home = os.path.expanduser("~")
    out = []
    for s in sorted(sessions.values(), key=lambda s: s["last"], reverse=True)[:MAX_SESSIONS]:
        project = s["project"]
        short = "~" + project[len(home):] if project == home or project.startswith(home + "/") else project
        out.append({
            "id": s["id"],
            "title": clean(titles.get(s["id"]) or s["firstPrompt"] or s["lastPrompt"] or s["id"], 160),
            "prompt": clean(s["lastPrompt"] or s["firstPrompt"]),
            "project": project,
            "projectShort": clean(short, 120),
            "last": int(s["last"]),
            "updated": updated.get(s["id"], 0),
            "prompts": s["prompts"],
            "resumable": s["id"] in resumable,
            "running": s["id"] in live,
            "pinned": s["id"] in pins,
        })
    json.dump(out, sys.stdout, ensure_ascii=False)


# ================================================================ transcripts
# The messages of a transcript, with their markdown turned into plain blocks
# the panel draws itself: {"role", "blocks": [{"t": kind, "x": text}]}.
# Kinds: p (paragraph), h (heading), li (list item), q (quote), code,
# math (display formula, flattened to one line), table (one row per line).
class LIMITS:
    mode, messages, blocks, chars = "text", 10**9, 10**9, 10**9

GREEK = {n: c for n, c in zip(
    "alpha beta gamma delta epsilon varepsilon zeta eta theta vartheta iota kappa lambda mu nu xi pi rho sigma tau upsilon phi varphi chi psi omega Gamma Delta Theta Lambda Xi Pi Sigma Phi Psi Omega".split(),
    "αβγδεεζηθθικλμνξπρστυφφχψωΓΔΘΛΞΠΣΦΨΩ")}
SYMBOLS = {"cdot": "·", "times": "×", "le": "≤", "leq": "≤", "ge": "≥", "geq": "≥", "neq": "≠", "ne": "≠",
           "approx": "≈", "sim": "∼", "pm": "±", "sum": "∑", "prod": "∏", "int": "∫", "infty": "∞",
           "to": "→", "rightarrow": "→", "leftarrow": "←", "Rightarrow": "⇒", "in": "∈", "partial": "∂",
           "sqrt": "√", "ldots": "…", "dots": "…", "cdots": "⋯", "mid": "|", "quad": " ", "qquad": " ",
           "left": "", "right": "", "big": "", "Big": "", "displaystyle": ""}
SUB = dict(zip("0123456789+-=()aehijklmnoprstuvx", "₀₁₂₃₄₅₆₇₈₉₊₋₌₍₎ₐₑₕᵢⱼₖₗₘₙₒₚᵣₛₜᵤᵥₓ"))
SUP = dict(zip("0123456789+-=()ni", "⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻⁼⁽⁾ⁿⁱ"))

def tex(t):
    """LaTeX to readable Unicode: the common cases, not a renderer."""
    def known(m):
        name = m.group(1)
        if name in GREEK: return GREEK[name] + " "
        if name in SYMBOLS: return SYMBOLS[name] + " "
        return m.group(0)
    # Known symbols first, while every command still ends at a backslash or brace.
    t = re.sub(r"\\([A-Za-z]+)(?![A-Za-z])", known, t)
    for _ in range(3):
        t = re.sub(r"\\(?:text|mathrm|mathbf|mathit|mathcal|mathbb|mathsf|mathscr|operatorname|textbf|boldsymbol)\{([^{}]*)\}", r" \1 ", t)
        t = re.sub(r"\\(?:underbrace|overbrace)\{([^{}]*)\}(?:[_^]\{[^{}]*\})?", r"\1", t)
        t = re.sub(r"\\(?:hat|widehat)(?:\{\s*(\w)\s*\}|\s*([^\W_])(?![^\W_]))", lambda m: (m.group(1) or m.group(2)) + "\u0302", t)
        t = re.sub(r"\\(?:bar|overline)(?:\{\s*(\w)\s*\}|\s*([^\W_])(?![^\W_]))", lambda m: (m.group(1) or m.group(2)) + "\u0304", t)
        t = re.sub(r"\\(?:bar|overline)\{\s*([^{}]*?)\s*\}", lambda m: "".join(c + "\u0305" for c in m.group(1)), t)
        t = re.sub(r"\\widehat\{\s*([^{}]*?)\s*\}", r"\1", t)
        t = re.sub(r"\\[dt]?frac\{([^{}]*)\}\{([^{}]*)\}", r"(\1)/(\2)", t)
        t = re.sub(r"\\sqrt\{([^{}]*)\}", r"√(\1)", t)
    t = re.sub(r"\\(?:mathcal|mathbb|mathsf|mathscr|mathbf|mathrm)\s+(\w)", r"\1", t)
    t = re.sub(r"\\[,;:! ]", " ", t)
    t = re.sub(r"\\([A-Za-z]+)", r"\1", t)          # anything left: its bare name
    def script(table, mark):
        def repl(m):
            body = m.group(1) if m.group(1) is not None else m.group(2)
            body = body.strip()
            if body and all(c in table for c in body):
                return "".join(table[c] for c in body)
            return mark + body if len(body) == 1 else mark + "(" + body + ")"
        return repl
    t = re.sub(r"\s+([_^])", r"\1", t)             # "β _0" -> "β_0"
    t = re.sub(r"_\{([^{}]*)\}|_([A-Za-z0-9])", script(SUB, "_"), t)
    t = re.sub(r"\^\{([^{}]*)\}|\^([A-Za-z0-9])", script(SUP, "^"), t)
    t = t.replace("{", "").replace("}", "")
    t = re.sub(r"\s+([,.;:)])", r"\1", t)
    return " ".join(t.split())

# Inline emphasis survives as pairs of Unicode noncharacters, which never occur
# in real text (any in the input are dropped first); the panel turns them into
# bold, italic and code chips. B/b bold, I/i italic, C/c code.
MB, Mb, MI, Mi, MC, Mc = "\ufdd0", "\ufdd1", "\ufdd2", "\ufdd3", "\ufdd4", "\ufdd5"
MARKS = re.compile("[\ufdd0-\ufdef]")

def inline(t):
    t = re.sub(r"!\[([^\]]*)\]\([^)]*\)", r"\1", t)          # images -> alt text
    t = re.sub(r"\[([^\]]+)\]\([^)]*\)", r"\1", t)           # links -> text
    # Inline code first, its * and _ hidden from the emphasis rules below.
    t = re.sub(r"`([^`]+)`", lambda m: MC + m.group(1).replace("*", "\ufdd6").replace("_", "\ufdd7") + Mc, t)
    t = re.sub(r"(\*\*|__)(.+?)\1", lambda m: MB + m.group(2) + Mb, t)                 # bold
    t = re.sub(r"(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?!\w)", lambda m: MI + m.group(1) + Mi, t)  # italic
    t = t.replace("\ufdd6", "*").replace("\ufdd7", "_")
    t = re.sub(r"\$([^$\n]+)\$", lambda m: tex(m.group(1)), t)  # inline math
    t = re.sub(r"<[^>\n]{1,80}>", "", t)                     # stray tags
    return " ".join(t.split())

def blocks_of(text, focus=""):
    text = MARKS.sub("", text)
    out, para = [], []
    def flush():
        if para:
            out.append({"t": "p", "x": inline(" ".join(para))})
            para.clear()
    lines = text.split("\n")
    i = 0
    while i < len(lines):
        raw = lines[i]; line = raw.strip()
        if line.startswith("```"):
            lang = re.match(r"```\s*([\w+#.-]{1,20})", line)
            flush(); body = []; i += 1
            while i < len(lines) and not lines[i].strip().startswith("```"):
                body.append(lines[i].rstrip()); i += 1
            if len(body) > 8 and LIMITS.mode == "preview": body = body[:8] + ["…"]
            out.append({"t": "code", "x": "\n".join(body), "l": lang.group(1).lower() if lang else ""})
        elif line.startswith("$$"):
            flush(); body = [line[2:]]
            if not (len(line) > 2 and line.endswith("$$")):
                i += 1
                while i < len(lines) and "$$" not in lines[i]:
                    body.append(lines[i].strip()); i += 1
                if i < len(lines): body.append(lines[i].strip())
            formula = " ".join(" ".join(body).replace("$$", " ").split())
            if formula: out.append({"t": "math", "x": tex(formula)})
        elif re.match(r"^#{1,6}\s", line):
            flush(); out.append({"t": "h", "x": inline(line.lstrip("#"))})
        elif line.startswith(">"):
            flush(); out.append({"t": "q", "x": inline(line.lstrip("> "))})
        elif re.match(r"^([-*+]|\d+[.)])\s+", line):
            flush()
            m = re.match(r"^(\d+[.)])\s+(.*)", line)
            out.append({"t": "li", "x": (m.group(1) + " " + inline(m.group(2))) if m else "• " + inline(line[1:])})
        elif line.startswith("|"):
            flush()
            # Rows by line, cells by tab; a separator under the first row makes it a header.
            if re.match(r"^\|[\s:|-]+\|?$", line):
                if out and out[-1]["t"] == "table" and "\n" not in out[-1]["x"]:
                    out[-1]["h"] = True
            else:
                row = "\t".join(inline(c).replace("\t", " ") for c in line.strip().strip("|").split("|"))
                if out and out[-1]["t"] == "table": out[-1]["x"] += "\n" + row
                else: out.append({"t": "table", "x": row, "h": False})
        elif re.match(r"^(-{3,}|\*{3,}|_{3,})$", line) or not line:
            flush()
        else:
            para.append(line)
        i += 1
    flush()
    # The message a search landed on starts just before the block that matched,
    # and a long block is cut so the match stays in view.
    if focus:
        at = next((k for k, b in enumerate(out) if focus in fold(b["x"])), -1)
        if at >= 0:
            b = out[at]
            pos = fold(b["x"]).find(focus)
            if len(b["x"]) > LIMITS.chars and pos > LIMITS.chars - 200:
                cut = max(0, pos - 160)
                out[at] = dict(b, x="…" + b["x"][cut:])
            start = max(0, at - 1)
            out = ([{"t": "p", "x": "…"}] if start > 0 else []) + out[start:]
    # Bound the message: whole blocks while they fit, then an ellipsis.
    kept, used = [], 0
    for b in out:
        if not b["x"]: continue
        if len(kept) >= LIMITS.blocks or used >= LIMITS.chars:
            kept.append({"t": "p", "x": "…"}); break
        if used + len(b["x"]) > LIMITS.chars:
            b = dict(b, x=b["x"][: LIMITS.chars - used].rstrip() + "…")
        kept.append(b); used += len(b["x"])
    return kept


# Structure that never holds conversation. In the JSON a typed quote is
# escaped, so these can't come from what someone wrote.
NOT_TALK = (b'"type":"tool_result"', b'"isSidechain":true', b'"isMeta":true', b'"isCompactSummary":true')



def line_entries(lines):
    """(role, text, ts) for each transcript line (bytes) that is conversation."""
    out = []
    for raw in lines:
        if b'"type":"user"' not in raw and b'"type":"assistant"' not in raw:
            continue
        if any(s in raw for s in NOT_TALK):
            continue
        try:
            e = json.loads(raw)
        except ValueError:
            continue
        if e.get("isSidechain") or e.get("isMeta") or e.get("isCompactSummary") or e.get("type") not in ("user", "assistant"):
            continue
        content = (e.get("message") or {}).get("content")
        if isinstance(content, str):
            parts = [content]
        elif isinstance(content, list):
            parts = [b.get("text", "") for b in content
                     if isinstance(b, dict) and b.get("type") == "text" and isinstance(b.get("text"), str)]
        else:
            continue
        text = "\n".join(p for p in parts if p.strip())
        # Tool results, slash-command echoes and reminders are not conversation.
        if not text.strip() or text.lstrip().startswith("<"):
            continue
        ts = 0
        try:
            ts = int(datetime.fromisoformat(str(e.get("timestamp")).replace("Z", "+00:00")).timestamp() * 1000)
        except (TypeError, ValueError):
            pass
        out.append((e["type"], text, ts))
    return out


def merge(entries):
    """Messages, oldest first; an assistant reply split over entries is one message."""
    msgs = []
    for role, text, ts in entries:
        if msgs and msgs[-1]["role"] == role == "assistant":
            msgs[-1]["text"] += "\n\n" + text
        else:
            msgs.append({"role": role, "text": text, "ts": ts})
    return msgs


def read_messages(path, last=None):
    """Every message, or with last=n at least the last n. Those are read from
    the end of the file backwards, a growing piece at a time, each byte once,
    so a long chat isn't read whole."""
    with open(path, "rb") as f:
        size = f.seek(0, 2)
        if last is None:
            f.seek(0)
            return merge(line_entries(f))
        entries, end, piece, carry = [], size, 1 << 20, b""
        while True:
            start = max(0, end - piece)
            f.seek(start)
            data = f.read(end - start) + carry
            carry = b""
            if start > 0:
                # The first line here began earlier: keep it for the next piece.
                nl = data.find(b"\n")
                carry, data = (data, b"") if nl < 0 else (data[: nl + 1], data[nl + 1:])
            entries = line_entries(data.split(b"\n")) + entries
            msgs = merge(entries)
            if start == 0:
                return msgs
            # The first message may go on before this piece: count only the rest.
            if len(msgs) > last:
                return msgs[1:]
            end, piece = start, piece * 2


def cmd_transcript(path, mode, query=""):
    LIMITS.mode = mode
    LIMITS.messages, LIMITS.blocks, LIMITS.chars = {"preview": (16, 10, 900), "full": (2000, 300, 20000)}.get(mode, (10**9,) * 3)
    query = query[:200]
    words = [w for w in fold(query).split() if not w.startswith("@")]
    focus = max(words, key=len) if words else ""
    msgs = read_messages(path, LIMITS.messages if mode == "preview" and not words else None)

    def first_hit():
        for k, m in enumerate(msgs):
            if all(w in fold(" ".join(m["text"].split())) for w in words):
                return k
        return -1

    if mode == "full":
        # Every message, the first one holding the query marked.
        hit = first_hit() if words else -1
        # The newest messages, or those around the hit when it lies further back.
        start = max(0, len(msgs) - LIMITS.messages)
        if 0 <= hit < start:
            start = max(0, hit - LIMITS.messages // 2)
        json.dump([{"role": m["role"], "hit": k == hit, "ts": m["ts"], "blocks": blocks_of(m["text"])}
                   for k, m in enumerate(msgs)][start:start + LIMITS.messages], sys.stdout, ensure_ascii=False)
    elif mode == "preview":
        # With a query: the first message holding every word, a few on each side.
        hit = first_hit() if words else -1
        if hit >= 0:
            window = range(max(0, hit - 3), min(len(msgs), hit + 4))
        else:
            window = range(max(0, len(msgs) - LIMITS.messages), len(msgs))
        json.dump([{"role": msgs[k]["role"], "hit": k == hit, "ts": msgs[k]["ts"],
                    "blocks": blocks_of(msgs[k]["text"], focus if k == hit else "")} for k in window],
                  sys.stdout, ensure_ascii=False)
    else:
        # Plain text for a pager; control characters out, so the terminal only shows text.
        ctl = re.compile(r"[\x00-\x08\x0b-\x1f\x7f-\x9f]")
        out = sys.stdout
        for m in msgs:
            out.write("\n━━ " + ("You" if m["role"] == "user" else "Claude") + " " + "━" * 60 + "\n\n")
            for b in blocks_of(m["text"]):
                x = ctl.sub("", MARKS.sub("", b["x"]).replace("\t", "  │  ") if b["t"] == "table" else MARKS.sub("", b["x"]))
                if b["t"] in ("code", "table"):
                    out.write("\n".join("    " + l for l in x.split("\n")) + "\n\n")
                elif b["t"] == "math":
                    out.write("    ƒ  " + x + "\n\n")
                elif b["t"] == "h":
                    out.write(x.upper() + "\n\n")
                elif b["t"] == "q":
                    out.write("  │ " + x + "\n\n")
                else:
                    out.write(x + "\n\n")


# ================================================================ rename
def cmd_rename(path, sid, title):
    """A title of your own, stored the way Claude Code's /rename stores it: a
    custom-title entry appended to the transcript, which wins over the AI title."""
    title = " ".join(re.sub(r"[\x00-\x1f\x7f-\x9f]", " ", title).split())[:200]
    if not title:
        sys.exit(2)
    line = json.dumps({"type": "custom-title", "customTitle": title, "sessionId": sid}, ensure_ascii=False, separators=(",", ":"))
    with open(path, "rb") as f:
        lead = b""
        if f.seek(0, 2) > 0:
            f.seek(-1, 2)
            lead = b"" if f.read(1) == b"\n" else b"\n"
    # Append mode: the kernel writes at the real end even if Claude Code wrote meanwhile.
    with open(path, "ab") as f:
        f.write(lead + line.encode("utf-8") + b"\n")


# ================================================================ search
# Sessions whose conversation (your messages and Claude's replies, not tool
# output) contains every word of the query, with a snippet around the first
# hit. ripgrep narrows the transcripts to the lines with the longest word;
# Python checks the rest on the message text only.
ACC = {"a": "aáàâäã", "e": "eéèêë", "i": "iíìîï", "o": "oóòôöõ", "u": "uúùûü", "n": "nñ", "c": "cç"}
def message_texts(e):
    if e.get("isSidechain") or e.get("isMeta") or e.get("isCompactSummary") or e.get("type") not in ("user", "assistant"):
        return []
    content = (e.get("message") or {}).get("content")
    if isinstance(content, str):
        return [content]
    if isinstance(content, list):
        return [b["text"] for b in content if isinstance(b, dict) and b.get("type") == "text" and isinstance(b.get("text"), str)]
    return []


def cmd_search(claude_dir, query):
    MAX_HITS, SNIP = 200, 90
    query = query[:200]
    words = [w for w in fold(query).split() if not w.startswith("@")]
    if not words or sum(map(len, words)) < 3:
        print("{}")
        return
    key = max(words, key=len)
    pattern = "".join("[" + ACC[c] + "]" if c in ACC else re.escape(c) for c in key)
    import subprocess  # here only: importing it costs more than a preview
    root = os.path.join(claude_dir, "projects")
    try:
        proc = subprocess.run(["rg", "--no-config", "-i", "-uu", "--max-depth", "2", "-g", "*.jsonl",
                               "--no-line-number", "--with-filename", "-e", pattern, "--", root],
                              capture_output=True, timeout=15)
        lines = proc.stdout.split(b"\n")
    except (OSError, subprocess.TimeoutExpired):
        lines = []
    hits = {}
    for line in lines:
        path, sep, data = line.partition(b".jsonl:")
        if not sep or any(s in data for s in NOT_TALK):
            continue
        if b'"type":"user"' not in data and b'"type":"assistant"' not in data:
            continue
        sid = os.path.basename(path).decode("utf-8", "replace")
        if not UUID_RE.match(sid) or sid in hits:
            continue
        try:
            e = json.loads(data)
        except ValueError:
            continue
        for t in message_texts(e):
            if t.lstrip().startswith("<"):
                continue
            flat = " ".join(t.split())
            ft = fold(flat)
            if all(w in ft for w in words):
                # fold() keeps one char per source char for Latin text, so the index maps back.
                at = ft.find(key)
                if len(ft) != len(flat):
                    at = max(0, min(at, len(flat) - 1))
                start = max(0, at - 18)
                snip = re.sub(r"[`*_#$]", "", flat[start:start + SNIP])
                hits[sid] = ("…" if start > 0 else "") + snip + ("…" if start + SNIP < len(flat) else "")
                break
        if len(hits) >= MAX_HITS:
            break
    json.dump(hits, sys.stdout, ensure_ascii=False)


# ================================================================ main
def main(argv):
    if len(argv) < 3:
        sys.stderr.write(__doc__)
        return 2
    cmd, claude_dir, state_dir, args = argv[0], argv[1], argv[2], argv[3:]
    arg = lambda i: args[i] if len(args) > i else ""
    if cmd == "list":
        cmd_list(claude_dir, state_dir)
    elif cmd in ("preview", "full"):
        path = transcript_path(claude_dir, arg(0))
        if not path:
            print("[]")
            return 0
        cmd_transcript(path, cmd, arg(1))
    elif cmd == "transcript":
        path = transcript_path(claude_dir, arg(0))
        if not path:
            sys.stderr.write("no transcript\n")
            return 5
        cmd_transcript(path, "text")
    elif cmd == "rename":
        path = transcript_path(claude_dir, arg(0))
        if not path:
            sys.stderr.write("no transcript\n")
            return 5
        cmd_rename(path, arg(0), arg(1))
    elif cmd == "search":
        cmd_search(claude_dir, arg(0))
    else:
        sys.stderr.write(__doc__)
        return 2
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except BrokenPipeError:
        sys.exit(0)
