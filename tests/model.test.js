// node tests/model.test.js
const fs = require("fs"), path = require("path"), assert = require("assert")
const src = fs.readFileSync(path.join(__dirname, "..", "Model.js"), "utf8").replace(".pragma library", "")
const M = new Function(src + "; return { parseSessions, filterSessions, moveSelection, fold, dayGroup, buildRows, rowIndexOf, isUntitled, matchRanges, payloadQuery, projectTabs, projectLabel, stepTab, projectForFolder, parsePreview, textQuery, parseHits, cleanTitle, withSession, previewKey, prunePreviews, pickProjects, ago, blockHtml, splitInline, plainOf, codeSpans, themeSyntax, styledHtml }")()

const id = "ce6e7f12-d1cc-4286-a396-56b3ba86c57f"
const rows = M.parseSessions(JSON.stringify([
  { id, title: "Configuración de Hyprland", prompt: "x", project: "/home/u/Work", projectShort: "~/Work", last: 1000, prompts: 3, resumable: true, running: true },
  { id: "not-a-uuid", title: "bad" },
  { id: id.replace("c", "d"), title: '<img src="https://example.invalid/t">', prompt: "", project: "/home/u", projectShort: "~", last: 5, prompts: 1, resumable: false },
]))
assert.strictEqual(rows.length, 2, "rejects invalid ids")
assert.strictEqual(rows[1].title, '<img src="https://example.invalid/t">', "markup kept as plain text (rendered with Text.PlainText)")
assert.deepStrictEqual(M.parseSessions("garbage"), [])
assert.deepStrictEqual(M.parseSessions('{"a":1}'), [])
assert.strictEqual(M.filterSessions(rows, "configuracion work", false).length, 1, "accent-insensitive, multi-word")
assert.strictEqual(M.filterSessions(rows, "", false).length, 1, "hides archived")
assert.strictEqual(M.filterSessions(rows, "", true).length, 2, "shows archived")
assert.strictEqual(M.moveSelection(0, -1, 5), 0)
assert.strictEqual(M.moveSelection(4, 1, 5), 4)
assert.strictEqual(M.moveSelection(3, 0, 0), 0)
const now = new Date(2026, 11, 7, 12, 0).getTime()
assert.strictEqual(M.dayGroup(new Date(2026, 11, 7, 0, 5).getTime(), now).kind, "today")
assert.strictEqual(M.dayGroup(new Date(2026, 11, 6, 23, 0).getTime(), now).kind, "yesterday")
assert.strictEqual(M.dayGroup(new Date(2026, 11, 2, 9, 0).getTime(), now).kind, "weekday")
assert.strictEqual(M.dayGroup(new Date(2026, 10, 29, 9, 0).getTime(), now).kind, "month")
assert.strictEqual(M.dayGroup(new Date(2025, 10, 29, 9, 0).getTime(), now).sameYear, false)
const grows = M.buildRows([{ last: now - 1000 }, { last: now - 2000 }, { last: new Date(2026, 10, 1).getTime() }], now)
assert.deepStrictEqual(grows.map(r => r.header ? "H" : r.sessionIndex), ["H", 0, 1, "H", 2])
assert.strictEqual(M.rowIndexOf(grows, 2), 4)
assert.strictEqual(M.isUntitled({ title: "/resume" }), true)
assert.strictEqual(M.isUntitled({ title: "/ruta/a algo" }), false)
assert.strictEqual(M.isUntitled({ title: "Hola" }), false)
assert.deepStrictEqual(M.matchRanges("Configuración de Hyprland", "configuracion"), [{ start: 0, end: 13 }], "accent-insensitive")
assert.deepStrictEqual(M.matchRanges("Plugin para shell", "para pl"), [{ start: 0, end: 2 }, { start: 7, end: 11 }])
assert.deepStrictEqual(M.matchRanges("aaaa", "aa"), [{ start: 0, end: 4 }], "adjacent matches merge")
assert.deepStrictEqual(M.matchRanges("work", "@work"), [], "@ words mark nothing")
assert.deepStrictEqual(M.matchRanges("work", ""), [])
assert.strictEqual(M.payloadQuery('{"query":"para"}'), "para")
assert.strictEqual(M.payloadQuery(JSON.stringify({ query: "a\nb" })), "a b", "control chars dropped")
assert.strictEqual(M.payloadQuery('{"query":42}'), "")
assert.strictEqual(M.payloadQuery("nope"), "")
assert.strictEqual(M.payloadQuery(JSON.stringify({ query: "x".repeat(500) })).length, 200)
assert.strictEqual(rows[0].running, true)
assert.strictEqual(M.filterSessions(rows, "@work", true).length, 1, "@ matches the project only")
assert.strictEqual(M.filterSessions(rows, "@hyprland", true).length, 0, "@ ignores the title")
assert.strictEqual(M.filterSessions(rows, "", true, "/home/u").length, 1, "pinned project")
const tabs = M.projectTabs(rows, false)
assert.deepStrictEqual(tabs.map(t => t.project), ["", "/home/u/Work"], "only projects with a resumable chat")
assert.deepStrictEqual(tabs.map(t => t.count), [1, 1])
assert.strictEqual(M.projectTabs(rows, true)[0].count, 2, "all counts archived when shown")
assert.strictEqual(M.projectLabel("~/Documents/notes-obsidian"), "notes-obsidian")
assert.strictEqual(M.projectLabel("~"), "~")
assert.strictEqual(M.stepTab(0, -1, 3), 2)
assert.strictEqual(M.stepTab(2, 1, 3), 0)
const projects = [{ project: "/home/u/Work" }, { project: "/home/u" }]
assert.strictEqual(M.projectForFolder(projects, "/home/u/Work/sub", "/home/u"), "/home/u/Work")
assert.strictEqual(M.projectForFolder(projects, "/home/u/Work", "/home/u"), "/home/u/Work")
assert.strictEqual(M.projectForFolder(projects, "/home/u", "/home/u"), "", "home never pins")
assert.strictEqual(M.projectForFolder(projects, "/home/u/Workshop", "/home/u"), "", "prefix must be a folder")
const pv = M.parsePreview(JSON.stringify([
  { role: "user", blocks: [{ t: "p", x: "<b>hi</b>" }] },
  { role: "system", blocks: [{ t: "p", x: "x" }] },
  { role: "assistant", blocks: [{ t: "evil", x: "x" }, { t: "code", x: "a".repeat(2000) }, { t: "p", x: "" }] },
  { role: "assistant", blocks: "nope" },
]))
assert.strictEqual(pv.length, 2)
assert.strictEqual(pv[0].blocks[0].x, "<b>hi</b>", "markup kept as plain text (rendered with Text.PlainText)")
assert.deepStrictEqual(pv[1].blocks.map(b => b.t), ["code"], "unknown kinds and empty blocks dropped")
assert.strictEqual(pv[1].blocks[0].x.length, 1000)
assert.deepStrictEqual(M.parsePreview("nope"), [])
console.log("ok")

// ---- preview cache: a new reply (transcript changed) means a new key
{
  const a = "bbbbbbbb-0000-0000-0000-000000000001", b = "bbbbbbbb-0000-0000-0000-000000000002"
  const before = M.parseSessions(JSON.stringify([
    { id: a, title: "A", project: "/p", last: 10, updated: 100, resumable: true },
    { id: b, title: "B", project: "/p", last: 20, resumable: true },
  ]))
  assert.strictEqual(before[0].updated, 100)
  assert.strictEqual(before[1].updated, 0, "missing update time reads as 0")
  assert.strictEqual(M.parseSessions(JSON.stringify([{ id: a, updated: "x" }]))[0].updated, 0, "bad update time reads as 0")
  const after = M.withSession(before, a, { updated: 250 })
  assert.notStrictEqual(M.previewKey(before[0], ""), M.previewKey(after[0], ""), "Claude's reply changes the key")
  assert.notStrictEqual(M.previewKey(before[0], ""), M.previewKey(before[0], "q"), "the query is part of the key")
  assert.strictEqual(M.previewKey(null, ""), "")
  const cache = {}
  cache[M.previewKey(before[0], "")] = "old A"
  cache[M.previewKey(before[0], "a:b")] = "old A, query with a colon"
  cache[M.previewKey(before[1], "")] = "B"
  cache[M.previewKey(before[1], "x:y")] = "B, query with a colon"
  cache["cccccccc-0000-0000-0000-000000000003:1:1:"] = "gone from the list"
  cache["junk"] = 1
  assert.deepStrictEqual(Object.values(M.prunePreviews(cache, after)).sort(), ["B", "B, query with a colon"],
    "keeps what still matches, drops old versions and chats no longer listed")
  assert.deepStrictEqual(M.prunePreviews(null, after), {})
}

// ---- pins, transcript hits, renaming
{
  const a = "aaaaaaaa-0000-0000-0000-000000000001", b = "aaaaaaaa-0000-0000-0000-000000000002"
  const ss = M.parseSessions(JSON.stringify([
    { id: a, title: "Newest", project: "/p", projectShort: "/p", last: 20, prompts: 1, resumable: true },
    { id: b, title: "Older", project: "/p", projectShort: "/p", last: 10, prompts: 1, resumable: true, pinned: true },
  ]))
  const v = M.filterSessions(ss, "", false, "")
  assert.deepStrictEqual(v.map(s => s.id), [b, a], "pinned first")
  const r = M.buildRows(v, 30)
  assert.strictEqual(r[0].group.kind, "pinned", "pinned header")
  assert.strictEqual(r[2].header, true, "day header after the pinned group")
  assert.strictEqual(M.filterSessions(ss, "websocket", false, "").length, 0)
  assert.deepStrictEqual(M.filterSessions(ss, "websocket", false, "", { [a]: "…the websocket…" }).map(s => s.id), [a], "deep search lists exactly its hits")
  assert.deepStrictEqual(M.filterSessions(ss, "newest", false, "", {}).map(s => s.id), [], "deep search ignores titles")
  assert.strictEqual(M.filterSessions(ss, "websocket @zzz", false, "", { [a]: "x" }).length, 0, "@folder still applies")
  const plain = '<img src="x"> a&b\nnew'
  const marks = M.matchRanges(plain, "img").map(r => ({ start: r.start, end: r.end, kind: "mark" }))
  const html = M.styledHtml(plain, marks, { mark: "#aabbcc" })
  assert.strictEqual(html, '&lt;<span style="background-color:#aabbcc">img</span> src=&quot;x&quot;&gt; a&amp;b<br>new', "markup escaped")
  assert.ok(M.styledHtml("x", [{ start: 0, end: 1, kind: "mark" }], { mark: "red;}<b>" }).indexOf("<b>") < 0, "color is validated")
  assert.strictEqual(M.styledHtml("a b", [], {}, true), "a&nbsp;b")
  // Overlapping spans: each piece takes every span covering it.
  assert.strictEqual(M.styledHtml("abcd", [{ start: 0, end: 3, kind: "b" }, { start: 1, end: 2, kind: "mark" }], { mark: "#111111" }),
    '<span style="font-weight:bold">a</span><span style="font-weight:bold;background-color:#111111">b</span><span style="font-weight:bold">c</span>d')
  assert.strictEqual(M.textQuery("ab @proj"), "", "too short")
  assert.strictEqual(M.textQuery("Café  @proj  rápido"), "cafe rapido")
  assert.deepStrictEqual(M.parseHits('{"bad":"x","' + a + '":"a\\u0007b"}'), { [a]: "a b" })
  assert.deepStrictEqual(M.parseHits("[1]"), {})
  assert.strictEqual(M.cleanTitle("  a\u0001  b  "), "a b")
  const ren = M.withSession(ss, a, { title: "Renamed" })
  assert.strictEqual(ren[0].title, "Renamed")
  assert.ok(ren[0].haystack.indexOf("renamed") >= 0, "search text follows the title")
  assert.strictEqual(ss[0].title, "Newest", "original untouched")
}
{
  const tabs = [{ project: "", label: "", short: "", count: 9 },
    { project: "/h/Work", label: "Work", short: "~/Work", count: 3, last: 5 },
    { project: "/h/x/notes-obsidian", label: "notes-obsidian", short: "~/x/notes-obsidian", count: 2, last: 4 },
    { project: "/h/Downloads", label: "Downloads", short: "~/Downloads", count: 1, last: 3 }]
  const ids = q => M.pickProjects(tabs, q).map(x => x.index)
  assert.deepStrictEqual(ids(""), [0, 1, 2, 3])
  assert.deepStrictEqual(ids("o"), [1, 2, 3])        // all contain it: recency order kept
  assert.deepStrictEqual(ids("d"), [3, 2])           // prefix before contains
  assert.deepStrictEqual(ids("@do"), [3])
  assert.deepStrictEqual(ids("x/"), [2])            // path match last
  assert.deepStrictEqual(ids("zzz"), [])
  assert.deepStrictEqual(M.ago(0, 3 * 3600000), { unit: "hour", n: 3 })
  assert.deepStrictEqual(M.ago(0, 30000), { unit: "now", n: 0 })
  const pt = M.projectTabs([{ project: "/a", projectShort: "~/a", resumable: true, last: 7 }, { project: "/a", projectShort: "~/a", resumable: true, last: 9 }], false)
  assert.strictEqual(pt[1].last, 9)
  const order = M.projectTabs([
    { project: "/new", projectShort: "~/new", resumable: true, last: 50 },
    { project: "/big", projectShort: "~/big", resumable: true, last: 40 },
    { project: "/big", projectShort: "~/big", resumable: true, last: 30 },
    { project: "/tie", projectShort: "~/tie", resumable: true, last: 20 }], false).map(t => t.project)
  assert.deepStrictEqual(order, ["", "/big", "/new", "/tie"])   // by count, ties by recency
}
console.log("extra tests ok")


// ---- code highlighting ----
{
  const kinds = (t, l) => M.codeSpans(t, l).map(s => [t.slice(s.start, s.end), s.kind])
  const has = (t, l, word, kind) => assert.ok(kinds(t, l).some(([w, k]) => w === word && k === kind), `${l}: ${word} as ${kind} in ${JSON.stringify(kinds(t, l))}`)
  const py = 'def fetch(url: str) -> bytes:\n    return http.get(url, timeout=10)  # retry\nraise RuntimeError("no")'
  has(py, "python", "def", "keyword"); has(py, "python", "fetch", "def"); has(py, "python", "str", "type")
  has(py, "python", "get", "call"); has(py, "python", "10", "number"); has(py, "python", "# retry", "comment")
  has(py, "python", "RuntimeError", "type"); has(py, "python", '"no"', "string")
  const rs = '#[derive(Debug)]\nfn main() { println!("{}", 2u64); }'
  has(rs, "rust", "#[derive(Debug)]", "attr"); has(rs, "rust", "main", "def"); has(rs, "rust", "println!", "builtin"); has(rs, "rust", "2u64", "number")
  has("SELECT id FROM t -- x", "sql", "SELECT", "keyword"); has("SELECT id FROM t -- x", "sql", "-- x", "comment")
  has('{"a": true}', "json", '"a"', "key"); has('{"a": true}', "json", "true", "builtin")
  has('name = "x"', "toml", "name", "key")
  has('echo "$HOME" # c', "bash", "echo", "builtin"); has('echo "$HOME" # c', "bash", "# c", "comment")
  has('<a href="x">t</a>', "html", "a", "keyword"); has('<a href="x">t</a>', "html", "href", "key")
  // Any language: an unknown fence still gets calls, numbers, strings and # comments.
  has('let y = foo(3) # note', "weird", "foo", "call"); has('let y = foo(3) # note', "weird", "# note", "comment")
  // A member is never a keyword; a word with accents stays one word.
  assert.ok(!kinds("System.out.in", "java").some(([w]) => w === "out" || w === "in"), "members are not keywords")
  assert.ok(!kinds("(asíncrono)", "").some(([w]) => w === "as"), "accented words stay whole")
  // Spans never overlap.
  const sp = M.codeSpans(py + "\n" + rs, "rust")
  for (let i = 1; i < sp.length; i++) assert.ok(sp[i].start >= sp[i - 1].end, "no overlap")
  // The theme's palette: valid hex only, fallbacks otherwise.
  const syn = M.themeSyntax('red = "#ea6962"\ngreen = "#zzzzzz"\nblue = "#7daea3"', { green: "#00ff00" })
  assert.strictEqual(syn.keyword, "#ea6962"); assert.strictEqual(syn.string, "#00ff00"); assert.strictEqual(syn.call, "#7daea3")
  assert.strictEqual(M.themeSyntax("", {}).keyword, "#a0a0a0")
  // Markup in code is escaped; bad colors never reach the markup.
  const html = M.blockHtml("code", 'x = "<img src=y>"', "python", false, "", { string: 'red;background:url(x)' })
  assert.ok(html.indexOf("<img") < 0 && html.indexOf("url(") < 0, html)
  console.log("highlight tests ok")
}
