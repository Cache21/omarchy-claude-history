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
      haystack: fold([s.title, s.prompt, s.projectShort].join(" ")),
      projectKey: fold(s.projectShort || s.project)
    })
  }
  return out
}

// Every word of the query must appear somewhere in the session's text, and
// every "@word" in its project folder. `project` (exact path, or "") pins one
// project, as Ctrl+P and the terminal's folder do.
function filterSessions(sessions, query, showArchived, project) {
  var words = fold(query).split(/\s+/).filter(function(w) { return w.length > 0 })
  var text = [], places = []
  for (var i = 0; i < words.length; i++) {
    if (words[i].charAt(0) === "@") { if (words[i].length > 1) places.push(words[i].slice(1)) }
    else text.push(words[i])
  }
  return (sessions || []).filter(function(s) {
    if (!showArchived && !s.resumable) return false
    if (project && s.project !== project) return false
    for (var i = 0; i < text.length; i++) if (s.haystack.indexOf(text[i]) < 0) return false
    for (var j = 0; j < places.length; j++) if (s.projectKey.indexOf(places[j]) < 0) return false
    return true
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
      tabs.push({ project: s.project, label: projectLabel(s.projectShort || s.project), short: s.projectShort, count: 0 })
    }
  }
  for (var j = 0; j < (sessions || []).length; j++) {
    var t = sessions[j]
    if (seen[t.project] !== undefined && (showArchived || t.resumable)) tabs[seen[t.project]].count++
  }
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

function parsePreview(text) {
  var data
  try { data = JSON.parse(String(text || "")) } catch (e) { return [] }
  if (!Array.isArray(data)) return []
  var out = []
  for (var i = Math.max(0, data.length - 8); i < data.length; i++) {
    var m = data[i]
    if (!m || (m.role !== "user" && m.role !== "assistant") || !Array.isArray(m.blocks)) continue
    var blocks = []
    for (var j = 0; j < m.blocks.length && blocks.length < 12; j++) {
      var b = m.blocks[j]
      if (!b || BLOCK_KINDS.indexOf(b.t) < 0) continue
      var x = String(b.x || "").slice(0, 1000)
      if (x) blocks.push({ t: b.t, x: x })
    }
    if (blocks.length) out.push({ role: m.role, blocks: blocks })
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

// The list as drawn: a header row before each day group, then its chats.
// Session rows carry their index into `sessions`, which is what the keyboard
// selection counts in.
function buildRows(sessions, now) {
  var rows = [], last = ""
  for (var i = 0; i < (sessions || []).length; i++) {
    var g = dayGroup(sessions[i].last, now)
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
