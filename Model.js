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
      updated: isFinite(Number(s.updated)) && Number(s.updated) > 0 ? Math.floor(Number(s.updated)) : 0,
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

// The preview cache key: a chat's preview stays valid until its transcript
// changes (Claude's replies are written there, not to history.jsonl), so the
// key carries when the transcript last changed, its last prompt and the query.
function previewKey(session, query) {
  if (!session) return ""
  return session.id + ":" + (session.updated || 0) + ":" + (session.last || 0) + ":" + String(query || "")
}

// The cached previews still worth keeping: those whose key matches a chat as
// the list now has it. Older versions and chats no longer listed are dropped,
// so the cache doesn't grow for as long as the shell runs.
function prunePreviews(cache, sessions) {
  var live = {}
  for (var i = 0; i < (sessions || []).length; i++) live[previewKey(sessions[i], "")] = true
  var out = {}
  for (var key in cache || {}) {
    // The query itself may hold colons: the chat's part ends at the third one.
    var parts = key.split(":")
    if (parts.length < 4) continue
    if (live[parts.slice(0, 3).join(":") + ":"]) out[key] = cache[key]
  }
  return out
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

// ---- code highlighting ------------------------------------------------------
// A small lexer for any language: comments, strings, numbers, keywords, types,
// definitions, calls, built-ins and attributes, as [{start, end, kind}] that
// never overlap. Each language family brings its comment style and word lists;
// a fence without a known language gets a generic family that still finds
// everything but the language's own keywords. The colors come from the theme's
// terminal palette (see themeSyntax), so each kind reads the same everywhere.

function words(text) {
  var set = {}, list = text.split(" ")
  for (var i = 0; i < list.length; i++) if (list[i]) set[list[i]] = true
  return set
}

var CODE_FAMILIES = {
  python: { line: "#", str: ["'''", '"""', '"', "'"], deco: true,
    kw: words("and as assert async await break class continue def del elif else except finally for from global if import in is lambda nonlocal not or pass raise return try while with yield match case"),
    bi: words("True False None self cls print len range open super isinstance enumerate zip map filter sorted min max sum any all repr iter next getattr setattr hasattr"),
    ty: words("int str float bool bytes list dict set tuple object type complex frozenset bytearray Exception"),
    def: words("def class") },
  js: { line: "//", block: true, str: ['"', "'", "`"], deco: true,
    kw: words("break case catch class const continue debugger default delete do else export extends finally for from function if import in instanceof let new of return static super switch throw try typeof var void while with yield async await interface type enum implements readonly declare namespace as satisfies keyof property signal required"),
    bi: words("true false null undefined this console NaN Infinity window document globalThis require module exports Math JSON Object Array Promise"),
    ty: words("string number boolean any unknown never void object bigint symbol int real bool"),
    def: words("function class interface type enum") },
  rust: { line: "//", block: true, str: ['"'], chr: true, attr: "#!?\\[[^\\]\\n]*\\]", macro: true,
    kw: words("as async await break const continue crate dyn else enum extern fn for if impl in let loop match mod move mut pub ref return self Self static struct super trait type unsafe use where while"),
    bi: words("true false Some None Ok Err"),
    ty: words("i8 i16 i32 i64 i128 isize u8 u16 u32 u64 u128 usize f32 f64 bool char str String Vec Option Result Box Rc Arc HashMap"),
    def: words("fn struct enum trait type mod union") },
  go: { line: "//", block: true, str: ['"', "`"], chr: true,
    kw: words("break case chan const continue default defer else fallthrough for func go goto if import interface map package range return select struct switch type var"),
    bi: words("true false nil iota append cap close copy delete len make new panic print println recover"),
    ty: words("int int8 int16 int32 int64 uint uint8 uint16 uint32 uint64 uintptr float32 float64 complex64 complex128 string bool byte rune error any"),
    def: words("func type") },
  c: { line: "//", block: true, str: ['"'], chr: true, pre: true, deco: true,
    kw: words("break case catch class const constexpr continue default delete do else enum explicit extern final for friend goto if import inline namespace new noexcept operator override package private protected public return sizeof static struct super switch template this throw try typedef typename union using virtual volatile while fun val var when interface implements extends abstract sealed companion is in func let guard defer throws async await yield record"),
    bi: words("true false null nullptr NULL nil this self std printf println System"),
    ty: words("int long short char float double void bool unsigned signed size_t auto uint8_t uint16_t uint32_t uint64_t int8_t int16_t int32_t int64_t string String Int Double Float Boolean Long Unit Any"),
    def: words("class struct enum interface fun func record") },
  sh: { line: "#", str: ['"', "'"], vars: true,
    kw: words("if then else elif fi for while until do done case esac in function select return break continue local export readonly declare unset"),
    bi: words("echo cd printf read exit source set shift test eval exec trap true false sudo cat grep sed awk git ls cp mv rm mkdir chmod chown curl"),
    ty: {}, def: words("function") },
  sql: { line: "--", block: true, str: ["'"], fold: true,
    kw: words("select from where and or not insert into values update set delete create table index view drop alter add column primary key foreign references join left right inner outer full on as group by order having limit offset distinct union all case when then else end is like in between exists returning with begin commit rollback transaction default unique check constraint publication subscription for if replace function returns language trigger schema grant revoke cascade asc desc"),
    bi: words("count sum avg min max now coalesce true false null current_timestamp"),
    ty: words("int integer bigint smallint text varchar char boolean bool date time timestamp timestamptz numeric decimal real double serial bigserial uuid jsonb json bytea"),
    def: {} },
  lua: { line: "--", str: ['"', "'"],
    kw: words("and break do else elseif end for function goto if in local not or repeat return then until while"),
    bi: words("true false nil self print require pairs ipairs table string math vim"),
    ty: {}, def: words("function") },
  ruby: { line: "#", str: ['"', "'"],
    kw: words("alias and begin break case class def do else elsif end ensure for if in module next not or redo rescue retry return super then undef unless until when while yield"),
    bi: words("true false nil self puts print require attr_accessor attr_reader raise"),
    ty: {}, def: words("def class module") },
  conf: { line: "#", str: ['"', "'"], keys: true,
    kw: {}, bi: words("true false yes no on off null"), ty: {}, def: {} },
  json: { str: ['"'], keys: true, kw: {}, bi: words("true false null"), ty: {}, def: {} },
  css: { block: true, str: ['"', "'"], keys: true, deco: true,
    kw: words("important"), bi: {}, ty: {}, def: {} },
  // Tags as keywords, attribute names as keys; the text between stays plain.
  markup: { tags: true, str: ['"', "'"], kw: {}, bi: {}, ty: {}, def: {} },
  hs: { line: "--", str: ['"'],
    kw: words("case class data deriving do else if import in infix instance let module newtype of then type where"),
    bi: words("True False Nothing Just print return map"), ty: words("Int Integer String Bool Double Float Maybe IO"), def: {} },
  generic: { line: "//", hash: true, block: true, str: ['"', "'", "`"], deco: true,
    kw: words("if else elif for while do return function func fn def class struct enum import from export let const var match case switch break continue in of new try catch except finally throw raise async await yield public private static use pub mut impl trait interface type package module then end not and or is with as"),
    bi: words("true false null nil None True False undefined this self"),
    ty: words("int str string bool float double void char long"),
    def: words("function func fn def class struct enum trait interface") }
}

var CODE_LANGS = {
  python: "python", py: "python", python3: "python", ipython: "python", pyi: "python",
  js: "js", javascript: "js", jsx: "js", mjs: "js", cjs: "js", ts: "js", typescript: "js", tsx: "js", qml: "js", vue: "js", svelte: "js",
  rust: "rust", rs: "rust", zig: "rust",
  go: "go", golang: "go",
  c: "c", h: "c", cpp: "c", "c++": "c", cc: "c", hpp: "c", cxx: "c", cs: "c", csharp: "c", java: "c", kotlin: "c", kt: "c",
  kts: "c", scala: "c", swift: "c", dart: "c", php: "c", groovy: "c", objc: "c", glsl: "c", hlsl: "c",
  sh: "sh", bash: "sh", zsh: "sh", shell: "sh", console: "sh", fish: "sh", ksh: "sh", shellscript: "sh", dockerfile: "sh", make: "sh", makefile: "sh",
  sql: "sql", psql: "sql", postgres: "sql", postgresql: "sql", mysql: "sql", sqlite: "sql", plsql: "sql",
  lua: "lua", ruby: "ruby", rb: "ruby", elixir: "ruby", ex: "ruby", crystal: "ruby",
  toml: "conf", ini: "conf", conf: "conf", cfg: "conf", yaml: "conf", yml: "conf", env: "conf", dotenv: "conf", properties: "conf", hyprlang: "conf",
  json: "json", jsonc: "json", json5: "json",
  css: "css", scss: "css", sass: "css", less: "css",
  haskell: "hs", hs: "hs", elm: "hs", purescript: "hs",
  html: "markup", htm: "markup", xml: "markup", xhtml: "markup", svg: "markup", jsp: "markup", erb: "markup", jinja: "markup",
  vue_template: "markup", plist: "markup", xaml: "markup"
}

function codeFamily(lang) {
  lang = String(lang || "").toLowerCase().trim()
  return CODE_FAMILIES[CODE_LANGS[lang] || "generic"]
}

function escapeRe(s) { return s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") }

// The lexer's one regex for a family; the first group that matches wins.
function codeRegex(f) {
  var alts = []
  // 1 comment
  var com = []
  if (f.block) com.push("/\\*[\\s\\S]*?(?:\\*/|$(?![\\s\\S]))")
  if (f.tags) com.push("<!--[\\s\\S]*?(?:-->|$(?![\\s\\S]))|<%--[\\s\\S]*?(?:--%>|$(?![\\s\\S]))")
  if (f.line === "#") com.push("#[^\\n]*")
  else if (f.line) com.push(escapeRe(f.line) + "[^\\n]*")
  // Unknown language: # starts a comment only at a line's start or after a space.
  if (f.hash) com.push("(?:^|[ \\t])#(?![\\[!{])[^\\n]*")
  alts.push(com.length ? com.join("|") : "(?!)")
  // 2 string
  var str = []
  for (var i = 0; i < f.str.length; i++) {
    var q = f.str[i]
    if (q.length === 3) str.push(escapeRe(q) + "[\\s\\S]*?(?:" + escapeRe(q) + "|$(?![\\s\\S]))")
    else if (q === "`") str.push("`(?:[^`\\\\]|\\\\[\\s\\S])*`")
    else str.push(q + "(?:[^" + q + "\\\\\\n]|\\\\.)*" + q)
  }
  if (f.chr) str.push("'(?:\\\\.|[^'\\\\\\n])'")
  alts.push(str.join("|"))
  // 3 attribute: Rust #[...], decorators and annotations, C preprocessor, shell variables
  var at = []
  if (f.attr) at.push(f.attr)
  if (f.pre) at.push("^[ \\t]*#[ \\t]*[A-Za-z]+")
  if (f.deco) at.push("@[A-Za-z_][\\w.]*")
  if (f.vars) at.push("\\$(?:\\{[^}\\n]*\\}|[A-Za-z_]\\w*|[0-9@#?*$!-])")
  alts.push(at.length ? at.join("|") : "(?!)")
  // 4 number, with a type suffix (2u64, 1.5f) or a CSS unit
  alts.push("\\b(?:0[xX][0-9a-fA-F_]+|0[bB][01_]+|0[oO][0-7_]+|\\d[\\d_]*(?:\\.\\d[\\d_]*)?(?:[eE][+-]?\\d+)?)(?:[A-Za-z%]\\w*)?|#[0-9a-fA-F]{3,8}\\b")
  // 5 word, with a Rust macro's !
  // Letters past ASCII count too, so "asíncrono" stays one word.
  alts.push("[A-Za-z_\\u00c0-\\uffff][\\w\\u00c0-\\uffff]*" + (f.macro ? "!?" : ""))
  return new RegExp("(" + alts.join(")|(") + ")", "gm")
}

// Whether position i of markup sits inside a tag, between its < and >.
function insideTag(text, i) {
  return text.lastIndexOf("<", i) > text.lastIndexOf(">", i - 1)
}

function codeSpans(text, lang) {
  text = String(text || "")
  var f = codeFamily(lang)
  var re = codeRegex(f), spans = [], m, prevWord = ""
  while ((m = re.exec(text)) !== null) {
    if (m[0].length === 0) { re.lastIndex++; continue }
    var start = m.index, end = start + m[0].length, kind = null
    if (m[1] !== undefined) {
      kind = "comment"
      // The generic # rule may take the space before it.
      if (/^[ \t]/.test(m[0])) start += 1
    }
    else if (m[2] !== undefined) {
      // A quoted key followed by a colon (JSON, YAML) is a key, not a value.
      kind = f.keys && /^[ \t]*:/.test(text.slice(end, end + 8)) ? "key" : "string"
    }
    else if (m[3] !== undefined) kind = "attr"
    else if (m[4] !== undefined) kind = "number"
    else {
      var w = m[0], k = f.fold ? w.toLowerCase() : w
      var after = text.slice(end, end + 40)
      var lineStart = text.lastIndexOf("\n", start - 1) + 1
      if (f.tags) {
        // Markup: a tag's name, or an attribute's; text between tags stays plain.
        if (/<\/?[\w:.-]*$/.test(text.slice(Math.max(0, start - 2), start)) && /[<\/]$/.test(text.slice(0, start))) kind = "keyword"
        else if (/^[\w:.-]*=/.test(text.slice(start, start + 60)) && /[\s"']$/.test(text.slice(0, start)) && insideTag(text, start)) kind = "key"
        prevWord = ""
        if (!kind) continue
      }
      // A member (obj.name) is never a keyword: a call when it is called.
      else if (text.charAt(start - 1) === "." && text.charAt(start - 2) !== ".") kind = /^[ \t]*\(/.test(after) ? "call" : null
      else if (f.macro && w.charAt(w.length - 1) === "!") kind = "builtin"
      else if (f.keys && /^[ \t]*[:=](?![:=])/.test(after) && /^[ \t-]*[\w.-]*$/.test(text.slice(lineStart, start))) kind = "key"
      else if (f.kw[k] === true) kind = "keyword"
      else if (f.def[prevWord] === true) kind = "def"
      else if (f.ty[k] === true) kind = "type"
      else if (f.bi[k] === true) kind = "builtin"
      else if (!f.fold && /^[A-Z][a-z0-9]\w*$/.test(w)) kind = "type"
      else if (/^[ \t]*\(/.test(after)) kind = "call"
      // The word after a definition keyword is the definition's name.
      prevWord = k
      if (!kind) continue
    }
    if (m[5] === undefined) prevWord = ""
    spans.push({ start: start, end: end, kind: kind })
  }
  return spans
}

// The theme's terminal palette (colors.toml, `name = "#rrggbb"` lines) as the
// color of each kind of code; a name it lacks takes the fallback's.
var SYNTAX_SLOTS = { keyword: "red", def: "yellow", type: "yellow", string: "green", number: "magenta",
                     builtin: "orange", attr: "cyan", call: "blue", key: "blue" }

function themeSyntax(toml, fallback) {
  var pal = {}, lines = String(toml || "").split("\n")
  for (var i = 0; i < lines.length && i < 400; i++) {
    var m = /^\s*([a-z_]+)\s*=\s*"(#[0-9a-fA-F]{6})"/.exec(lines[i])
    if (m) pal[m[1]] = m[2]
  }
  var out = {}
  for (var kind in SYNTAX_SLOTS) {
    var slot = SYNTAX_SLOTS[kind]
    out[kind] = safeHex(pal[slot], safeHex((fallback || {})[slot], "#a0a0a0"))
  }
  return out
}

function escapeHtml(t, preserveSpaces) {
  t = String(t).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;")
  if (preserveSpaces) t = t.replace(/ /g, "&nbsp;")
  return t.replace(/\n/g, "<br>")
}

function safeHex(c, fallback) { return /^#[0-9a-fA-F]{6}$/.test(String(c)) ? String(c) : fallback }

// Plain text plus styled ranges as rich-text markup. Every character of the
// text is escaped; the only markup is the spans built here from fixed styles.
// colors: { mark, chip, comment } and one per kind of code (SYNTAX_SLOTS).
var CODE_KINDS = ["comment", "string", "number", "keyword", "def", "type", "builtin", "attr", "call", "key"]

function styledHtml(plain, spans, colors, preserveSpaces) {
  var cuts = [0, plain.length]
  for (var i = 0; i < spans.length; i++) cuts.push(spans[i].start, spans[i].end)
  cuts = cuts.filter(function(v, k, a) { return v >= 0 && v <= plain.length && a.indexOf(v) === k })
             .sort(function(a, b) { return a - b })
  var mark = safeHex(colors.mark, "#806020"), chip = safeHex(colors.chip, "#333344")
  var out = ""
  for (var c = 0; c + 1 < cuts.length; c++) {
    var a = cuts[c], b = cuts[c + 1]
    if (b <= a) continue
    var on = {}
    for (var j = 0; j < spans.length; j++) if (spans[j].start <= a && spans[j].end >= b) on[spans[j].kind] = true
    var style = []
    if (on.b || on.def) style.push("font-weight:bold")
    if (on.i || on.comment) style.push("font-style:italic")
    for (var q = 0; q < CODE_KINDS.length; q++) {
      if (!on[CODE_KINDS[q]]) continue
      style.push("color:" + safeHex(colors[CODE_KINDS[q]], "#a0a0a0"))
      break
    }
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

