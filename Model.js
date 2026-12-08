.pragma library

// Pure helpers for the Claude history panel, kept out of QML so they can be
// tested with plain node (tests/model.test.js).

var MAX_ROWS = 500

// Lowercase and strip diacritics so "configuracion" finds "configuración".
function fold(text) {
  return String(text || "").toLowerCase().normalize("NFD").replace(/[̀-ͯ]/g, "")
}

// The helper's JSON, bounded and validated. Anything malformed yields [].
function parseSessions(text) {
  var data
  try { data = JSON.parse(String(text || "")) } catch (e) { return [] }
  if (!Array.isArray(data)) return []
  var uuid = /^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/
  var out = []
  for (var i = 0; i < data.length && out.length < MAX_ROWS; i++) {
    var s = data[i]
    if (!s || typeof s !== "object" || typeof s.id !== "string" || !uuid.test(s.id)) continue
    var last = Number(s.last)
    out.push({
      id: s.id,
      title: String(s.title || s.id).slice(0, 200),
      prompt: String(s.prompt || "").slice(0, 300),
      project: String(s.project || "").slice(0, 1024),
      projectShort: String(s.projectShort || s.project || "").slice(0, 160),
      last: isFinite(last) && last > 0 ? last : 0,
      prompts: Math.max(0, Math.floor(Number(s.prompts) || 0)),
      resumable: s.resumable === true,
      running: s.running === true,
      pinned: s.pinned === true,
      haystack: fold([s.title, s.prompt, s.projectShort].join(" ")),
      projectKey: fold(s.projectShort || s.project)
    })
  }
  return out
}

// Every word of the query must appear somewhere in the session's text, and
// every "@word" in its project folder. `project` (exact path, or "") pins one
// project, as Ctrl+P and the terminal's folder do. With `hits` ({id: snippet},
// from the search inside the transcripts) the words are not matched against the
// title at all: the chats listed are exactly those hits. Pinned chats come first.
function filterSessions(sessions, query, showArchived, project, hits) {
  var words = fold(query).split(/\s+/).filter(function(w) { return w.length > 0 })
  var text = [], places = []
  for (var i = 0; i < words.length; i++) {
    if (words[i].charAt(0) === "@") { if (words[i].length > 1) places.push(words[i].slice(1)) }
    else text.push(words[i])
  }
  var found = (sessions || []).filter(function(s) {
    if (!showArchived && !s.resumable) return false
    if (project && s.project !== project) return false
    for (var j = 0; j < places.length; j++) if (s.projectKey.indexOf(places[j]) < 0) return false
    if (hits) return hits[s.id] !== undefined
    for (var i = 0; i < text.length; i++) if (s.haystack.indexOf(text[i]) < 0) return false
    return true
  })
  return found.filter(function(s) { return s.pinned }).concat(found.filter(function(s) { return !s.pinned }))
}

// The words of a query that search text (not "@folder"), joined; what the
// transcript search runs on. "" when too short to be worth a search.
function textQuery(query) {
  var words = fold(query).split(/\s+/).filter(function(w) { return w.length > 0 && w.charAt(0) !== "@" })
  var joined = words.join(" ")
  return joined.replace(/ /g, "").length >= 3 ? joined : ""
}

// The transcript search's JSON, bounded: {id: snippet}.
function parseHits(text) {
  var data
  try { data = JSON.parse(String(text || "")) } catch (e) { return ({}) }
  if (!data || typeof data !== "object" || Array.isArray(data)) return ({})
  var uuid = /^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/
  var out = {}, n = 0
  for (var id in data) {
    if (!uuid.test(id) || typeof data[id] !== "string") continue
    out[id] = data[id].replace(/[\u0000-\u001f\u007f]/g, " ").slice(0, 160)
    if (++n >= 500) break
  }
  return out
}

// Text as rich-text markup with the given ranges behind a highlighter color.
// Everything from the text is escaped first, so the only markup is ours.
function highlightHtml(text, ranges, color, preserveSpaces) {
  text = String(text || "")
  function esc(t) {
    t = t.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;")
    if (preserveSpaces) t = t.replace(/ /g, "&nbsp;")
    return t.replace(/\n/g, "<br>")
  }
  var safeColor = /^#[0-9a-fA-F]{6}$/.test(String(color)) ? color : "#806020"
  var out = "", at = 0
  for (var i = 0; i < (ranges || []).length; i++) {
    var r = ranges[i]
    if (r.start < at || r.end > text.length || r.end <= r.start) continue
    out += esc(text.slice(at, r.start)) + '<span style="background-color:' + safeColor + '">'
         + esc(text.slice(r.start, r.end)) + "</span>"
    at = r.end
  }
  return out + esc(text.slice(at))
}

// A title typed for a chat, cleaned like the helper cleans it; "" for none.
function cleanTitle(text) {
  return String(text || "").replace(/[\u0000-\u001f\u007f-\u009f]/g, " ").split(/\s+/)
    .filter(function(w) { return w.length > 0 }).join(" ").slice(0, 200)
}

// A copy of `sessions` with one chat changed, its search text kept in step.
function withSession(sessions, id, changes) {
  return (sessions || []).map(function(s) {
    if (s.id !== id) return s
    var c = {}
    for (var k in s) c[k] = s[k]
    for (var k2 in changes) c[k2] = changes[k2]
    c.haystack = fold([c.title, c.prompt, c.projectShort].join(" "))
    return c
  })
}

// The tabs: "all" first, then every project that still has a chat you can
// resume, most recently used first. [{ project, label, short, count }], where
// project "" is the "all" tab and count is what the tab will list.
function projectTabs(sessions, showArchived) {
  var seen = {}, tabs = []
  var total = 0
  for (var i = 0; i < (sessions || []).length; i++) {
    var s = sessions[i]
    if (showArchived || s.resumable) total++
    if (!s.resumable || !s.project) continue
    if (seen[s.project] === undefined) {
      seen[s.project] = tabs.length
      tabs.push({ project: s.project, label: projectLabel(s.projectShort || s.project), short: s.projectShort, count: 0, last: 0 })
    }
  }
  for (var j = 0; j < (sessions || []).length; j++) {
    var t = sessions[j]
    if (seen[t.project] !== undefined && (showArchived || t.resumable)) {
      var tab = tabs[seen[t.project]]
      tab.count++
      if (t.last > tab.last) tab.last = t.last
    }
  }
  // Most chats first; a tie goes to the most recently active.
  tabs.sort(function(a, b) { return b.count - a.count || b.last - a.last })
  return [{ project: "", label: "", short: "", count: total }].concat(tabs)
}

// A tab's name: the folder's own name, "~" for home.
function projectLabel(short) {
  var parts = String(short || "").split("/").filter(function(p) { return p.length > 0 })
  return parts.length ? parts[parts.length - 1] : "/"
}

// Tab index after stepping, wrapping at both ends.
function stepTab(index, delta, count) {
  if (count <= 0) return 0
  return ((index + delta) % count + count) % count
}

// The project a terminal folder belongs to: the same folder, or the deepest
// project above it. Home itself never counts: everything is under it.
function projectForFolder(projects, folder, home) {
  folder = String(folder || "").replace(/\/+$/, "")
  if (!folder || folder === home) return ""
  var best = ""
  for (var i = 0; i < (projects || []).length; i++) {
    var p = projects[i].project
    if (!p || p === home) continue
    if ((folder === p || folder.indexOf(p + "/") === 0) && p.length > best.length) best = p
  }
  return best
}

// The transcript preview, bounded and validated:
// [{ role: "user" | "assistant", blocks: [{ t, x }] }], t one of BLOCK_KINDS.
var BLOCK_KINDS = ["p", "h", "li", "q", "code", "math", "table"]

// The reader asks for more: parsePreview(text, 2000, 300, 20000).
function parsePreview(text, maxMessages, maxBlocks, maxChars) {
  maxMessages = maxMessages || 20
  maxBlocks = maxBlocks || 12
  maxChars = maxChars || 1000
  var data
  try { data = JSON.parse(String(text || "")) } catch (e) { return [] }
  if (!Array.isArray(data)) return []
  var out = []
  for (var i = Math.max(0, data.length - maxMessages); i < data.length; i++) {
    var m = data[i]
    if (!m || (m.role !== "user" && m.role !== "assistant") || !Array.isArray(m.blocks)) continue
    var blocks = []
    for (var j = 0; j < m.blocks.length && blocks.length < maxBlocks; j++) {
      var b = m.blocks[j]
      if (!b || BLOCK_KINDS.indexOf(b.t) < 0) continue
      var x = String(b.x || "").slice(0, maxChars)
      var lang = typeof b.l === "string" && /^[\w+#.-]{1,20}$/.test(b.l) ? b.l : ""
      if (x) blocks.push({ t: b.t, x: x, l: lang, h: b.h === true })
    }
    var ts = Number(m.ts)
    if (blocks.length) out.push({ role: m.role, hit: m.hit === true, ts: isFinite(ts) && ts > 0 ? ts : 0, blocks: blocks })
  }
  return out
}

// Clamped, not wrapping: holding Down stops at the bottom of a long list.
function moveSelection(index, delta, count) {
  if (count <= 0) return 0
  return Math.max(0, Math.min(count - 1, index + delta))
}

// The day group a chat falls in, for the list's headers: today, yesterday,
// a weekday within the last week, or its month. `key` changes exactly where a
// header goes.
function dayGroup(timestamp, now) {
  var d = new Date(timestamp), n = new Date(now)
  var today = new Date(n.getFullYear(), n.getMonth(), n.getDate()).getTime()
  var yesterday = new Date(n.getFullYear(), n.getMonth(), n.getDate() - 1).getTime()
  var weekAgo = new Date(n.getFullYear(), n.getMonth(), n.getDate() - 6).getTime()
  if (timestamp >= today) return { key: "today", kind: "today", ts: timestamp }
  if (timestamp >= yesterday) return { key: "yesterday", kind: "yesterday", ts: timestamp }
  if (timestamp >= weekAgo)
    return { key: "d" + d.getFullYear() + "-" + d.getMonth() + "-" + d.getDate(), kind: "weekday", ts: timestamp }
  return { key: "m" + d.getFullYear() + "-" + d.getMonth(), kind: "month", ts: timestamp,
           sameYear: d.getFullYear() === n.getFullYear() }
}

// The list as drawn: a header row before each day group, then its chats;
// pinned chats (first in `sessions`) under a "pinned" header of their own.
// Session rows carry their index into `sessions`, which is what the keyboard
// selection counts in.
function buildRows(sessions, now) {
  var rows = [], last = ""
  for (var i = 0; i < (sessions || []).length; i++) {
    var g = sessions[i].pinned ? { key: "pinned", kind: "pinned", ts: sessions[i].last }
                               : dayGroup(sessions[i].last, now)
    if (g.key !== last) { rows.push({ header: true, group: g, sessionIndex: -1 }); last = g.key }
    rows.push({ header: false, group: g, session: sessions[i], sessionIndex: i })
  }
  return rows
}

function rowIndexOf(rows, sessionIndex) {
  for (var i = 0; i < (rows || []).length; i++) if (rows[i].sessionIndex === sessionIndex) return i
  return -1
}

// A chat whose only prompts were slash commands has one of them as its title.
function isUntitled(session) {
  return !!session && /^\/\S*$/.test(String(session.title || "").trim())
}

// Where the searched words fall in a title: merged [{ start, end }] ranges of
// characters, matched without regard to accents or case. "@word" matches the
// project, not the title, so it marks nothing here.
function matchRanges(text, query) {
  text = String(text || "")
  var words = fold(query).split(/\s+/).filter(function(w) { return w.length > 0 && w.charAt(0) !== "@" })
  if (words.length === 0) return []
  // Match on the folded text, mapping each folded char back to its source char.
  var folded = "", map = []
  for (var i = 0; i < text.length; i++) {
    var f = fold(text.charAt(i))
    for (var k = 0; k < f.length; k++) { folded += f.charAt(k); map.push(i) }
  }
  var marks = []
  for (var m = 0; m < text.length; m++) marks.push(false)
  for (var w = 0; w < words.length; w++) {
    var from = 0, at
    while ((at = folded.indexOf(words[w], from)) >= 0) {
      for (var j = at; j < at + words[w].length; j++) marks[map[j]] = true
      from = at + words[w].length
    }
  }
  var ranges = []
  for (var c = 0; c < text.length; c++) {
    if (!marks[c]) continue
    if (ranges.length && ranges[ranges.length - 1].end === c) ranges[ranges.length - 1].end = c + 1
    else ranges.push({ start: c, end: c + 1 })
  }
  return ranges
}

// The search a payload asks the menu to open with, bounded; "" for none.
function payloadQuery(payloadJson) {
  var data
  try { data = JSON.parse(String(payloadJson || "{}")) } catch (e) { return "" }
  if (!data || typeof data.query !== "string") return ""
  return data.query.replace(/[\u0000-\u001f\u007f]/g, " ").slice(0, 200)
}

// ---- rich blocks ------------------------------------------------------------
// The helper keeps inline emphasis as pairs of Unicode noncharacters:
// U+FDD0/1 bold, U+FDD2/3 italic, U+FDD4/5 code. splitInline() takes them out,
// leaving the plain text and where each kind applies.
function splitInline(text) {
  text = String(text || "")
  var plain = "", spans = [], open = {}
  var kinds = { "\ufdd0": ["b", true], "\ufdd1": ["b", false], "\ufdd2": ["i", true],
                "\ufdd3": ["i", false], "\ufdd4": ["c", true], "\ufdd5": ["c", false] }
  for (var i = 0; i < text.length; i++) {
    var ch = text.charAt(i), k = kinds[ch]
    if (k) {
      if (k[1]) open[k[0]] = plain.length
      else if (open[k[0]] !== undefined) {
        if (plain.length > open[k[0]]) spans.push({ start: open[k[0]], end: plain.length, kind: k[0] })
        delete open[k[0]]
      }
    } else if (ch >= "\ufdd0" && ch <= "\ufdef") {
      continue
    } else plain += ch
  }
  return { plain: plain, spans: spans }
}

// Comments and strings in a code block: [{start, end, kind: "comment"|"string"}].
// A small tokenizer, not a highlighter: enough to tell what is not code.
var HASH_LANGS = ["python", "py", "bash", "sh", "zsh", "fish", "shell", "console", "yaml", "yml", "toml",
                  "ruby", "rb", "perl", "r", "conf", "ini", "dockerfile", "make", "makefile", "nix", "elixir"]
var SLASH_LANGS = ["js", "javascript", "ts", "typescript", "tsx", "jsx", "c", "cpp", "c++", "h", "hpp", "java",
                   "kotlin", "swift", "go", "rust", "rs", "qml", "css", "scss", "dart", "zig", "php", "cs", "json5"]
var DASH_LANGS = ["sql", "lua", "haskell", "hs"]

function codeSpans(text, lang) {
  lang = String(lang || "").toLowerCase()
  var comment
  if (HASH_LANGS.indexOf(lang) >= 0) comment = "#[^\\n]*"
  else if (SLASH_LANGS.indexOf(lang) >= 0) comment = "//[^\\n]*|/\\*[\\s\\S]*?\\*/"
  else if (DASH_LANGS.indexOf(lang) >= 0) comment = "--[^\\n]*"
  else comment = "(?:^|\\s)#[^\\n]*|//[^\\n]*"
  var re = new RegExp("(" + comment + ")|(\"(?:[^\"\\\\\\n]|\\\\.)*\"|'(?:[^'\\\\\\n]|\\\\.)*')", "gm")
  var spans = [], m
  while ((m = re.exec(text)) !== null) {
    if (m[0].length === 0) { re.lastIndex++; continue }
    spans.push({ start: m.index, end: m.index + m[0].length, kind: m[1] !== undefined ? "comment" : "string" })
  }
  return spans
}

function escapeHtml(t, preserveSpaces) {
  t = String(t).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;")
  if (preserveSpaces) t = t.replace(/ /g, "&nbsp;")
  return t.replace(/\n/g, "<br>")
}

function safeHex(c, fallback) { return /^#[0-9a-fA-F]{6}$/.test(String(c)) ? String(c) : fallback }

// Plain text plus styled ranges as rich-text markup. Every character of the
// text is escaped; the only markup is the spans built here from fixed styles.
// colors: { mark, chip, comment, string }.
function styledHtml(plain, spans, colors, preserveSpaces) {
  var cuts = [0, plain.length]
  for (var i = 0; i < spans.length; i++) cuts.push(spans[i].start, spans[i].end)
  cuts = cuts.filter(function(v, k, a) { return v >= 0 && v <= plain.length && a.indexOf(v) === k })
             .sort(function(a, b) { return a - b })
  var mark = safeHex(colors.mark, "#806020"), chip = safeHex(colors.chip, "#333344")
  var comment = safeHex(colors.comment, "#777788"), str = safeHex(colors.string, "#c08060")
  var out = ""
  for (var c = 0; c + 1 < cuts.length; c++) {
    var a = cuts[c], b = cuts[c + 1]
    if (b <= a) continue
    var on = {}
    for (var j = 0; j < spans.length; j++) if (spans[j].start <= a && spans[j].end >= b) on[spans[j].kind] = true
    var style = []
    if (on.b) style.push("font-weight:bold")
    if (on.i || on.comment) style.push("font-style:italic")
    if (on.comment) style.push("color:" + comment)
    else if (on.string) style.push("color:" + str)
    if (on.mark) style.push("background-color:" + mark)
    else if (on.c) style.push("background-color:" + chip)
    var body = escapeHtml(plain.slice(a, b), preserveSpaces || on.c)
    out += style.length ? '<span style="' + style.join(";") + '">' + body + "</span>" : body
  }
  return out
}

// A preview block as rich text, or null when plain text says it all.
// kind/body/lang/header as the helper sent them; query highlights its words.
function blockHtml(kind, body, lang, header, query, colors) {
  if (kind === "table") {
    var rows = String(body || "").split("\n"), html = '<table cellspacing="0" cellpadding="4">'
    for (var r = 0; r < rows.length; r++) {
      html += "<tr>"
      var cells = rows[r].split("\t")
      for (var k = 0; k < cells.length; k++) {
        var cell = splitInline(cells[k].trim())
        var cs = cell.spans.slice()
        if (header && r === 0) cs.push({ start: 0, end: cell.plain.length, kind: "b" })
        if (query) {
          var mr = matchRanges(cell.plain, query)
          for (var q = 0; q < mr.length; q++) cs.push({ start: mr[q].start, end: mr[q].end, kind: "mark" })
        }
        html += "<td>" + styledHtml(cell.plain, cs, colors, false) + "</td>"
      }
      html += "</tr>"
    }
    return html + "</table>"
  }
  var code = kind === "code"
  var parts = code ? { plain: String(body || ""), spans: codeSpans(String(body || ""), lang) } : splitInline(body)
  var plain = (kind === "math" ? "ƒ  " : "") + parts.plain
  var shift = kind === "math" ? 3 : 0
  var spans = parts.spans.map(function(sp) { return { start: sp.start + shift, end: sp.end + shift, kind: sp.kind } })
  if (query) {
    var marks = matchRanges(plain, query)
    for (var m = 0; m < marks.length; m++) spans.push({ start: marks[m].start, end: marks[m].end, kind: "mark" })
  }
  if (spans.length === 0) return null
  return styledHtml(plain, spans, colors, code || kind === "math")
}

// The block's text with the markers taken out, for plain display.
function plainOf(kind, body) {
  if (kind === "table") return String(body || "").split("\n").map(function(r) { return splitInline(r).plain.split("\t").join("  ·  ") }).join("\n")
  return (kind === "math" ? "ƒ  " : "") + (kind === "code" ? String(body || "") : splitInline(body).plain)
}

// ---- project picker (Ctrl+P) -------------------------------------------------
// The tabs a picker query keeps, best first, as [{ index, tab }]. Folder names
// starting with the query come first, then names containing it, then paths
// containing it; each group keeps the tabs' order (most chats first). "All"
// (index 0) is offered only while the query is empty.
function pickProjects(tabs, query) {
  var q = fold(query).replace(/^@/, "").trim()
  var groups = [[], [], []]
  for (var i = 0; i < (tabs || []).length; i++) {
    var t = tabs[i]
    if (i === 0) { if (!q) groups[0].push({ index: 0, tab: t }); continue }
    if (!q) { groups[0].push({ index: i, tab: t }); continue }
    var name = fold(t.label), path = fold(t.short || t.project)
    if (name.indexOf(q) === 0) groups[0].push({ index: i, tab: t })
    else if (name.indexOf(q) >= 0) groups[1].push({ index: i, tab: t })
    else if (path.indexOf(q) >= 0) groups[2].push({ index: i, tab: t })
  }
  return groups[0].concat(groups[1], groups[2])
}

// How long ago, coarsely: { unit: "now" | "min" | "hour" | "day", n }.
function ago(timestamp, now) {
  var mins = Math.floor(Math.max(0, now - timestamp) / 60000)
  if (mins < 1) return { unit: "now", n: 0 }
  if (mins < 60) return { unit: "min", n: mins }
  if (mins < 60 * 24) return { unit: "hour", n: Math.floor(mins / 60) }
  return { unit: "day", n: Math.floor(mins / 1440) }
}

