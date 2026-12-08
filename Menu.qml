// Claude history — Omarchy shell plugin (kind: "menu").
//
// A centered overlay listing your Claude Code chats grouped by day, with the
// projects that still have a resumable chat as tabs and a preview of the
// selected chat's last messages beside the list.
//
// Typing filters (an "@word" matches the project folder only), Tab and
// Shift+Tab switch project tabs, Up/Down (or Ctrl+J/K) move, Enter resumes the
// chat in a terminal in its project folder (or focuses it if it is already
// running), Shift+Enter copies the resume command, Ctrl+H shows chats whose
// transcript is gone, Escape clears the search and then closes.
//
// Ctrl+E renames the selected chat, Ctrl+S pins it to the top, Ctrl+Up/Down
// scroll its preview and Ctrl+O opens the whole chat in the reader: the same
// bubbles across the card, scrolled with the arrows, Esc back to the list.
//
// Ctrl+F switches the field to a search inside the messages: the list holds
// the chats whose messages contain the words, each with the matching passage,
// and the preview opens on that message with the words highlighted.
//
// Opened over a terminal, it starts on that terminal's project tab. Ctrl+P
// opens a picker to jump to any project by typing part of its name.
//
// Lifecycle: the host calls open(payloadJson) after
//   omarchy-shell shell toggle manuel-artia.claude-history '{}'
// and close() on hide. `opened` is read by the host to implement toggle.

import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

Item {
  id: root

  // ---- injected by omarchy-shell ----
  property var shell: null
  property var manifest: null

  // ---- state ----
  property bool opened: false
  property var sessions: []
  property bool loaded: false
  property bool showArchived: false
  property string query: ""
  property int tabIndex: 0
  property int selectedIndex: 0
  property real now: Date.now()
  property string note: ""
  // Where the pointer was when the overlay opened: a row under a pointer that
  // has not moved yet must not steal the selection from the keyboard.
  property point pointerOrigin: Qt.point(-1, -1)

  // Renaming the selected chat in place of the search field.
  property bool renaming: false
  // A chat to keep selected after it moves (pinning sends it to the top).
  property string pendingSelectId: ""

  // The shortcuts screen (F1).
  property bool helpOpen: false

  // Alt held: each of the first nine tabs shows the number that jumps to it.
  property bool altHeld: false

  // The project picker (Ctrl+P).
  property bool pickerOpen: false
  property string pickerQuery: ""
  property int pickerIndex: 0
  readonly property var pickerItems: root.pickerOpen ? Model.pickProjects(root.tabs, root.pickerQuery) : []

  function openPicker() {
    root.pickerQuery = ""
    pickerInput.text = ""
    root.pickerIndex = 0
    // Start on the tab already shown, so Enter alone changes nothing.
    var items = Model.pickProjects(root.tabs, "")
    for (var i = 0; i < items.length; i++) if (items[i].index === root.tabIndex) root.pickerIndex = i
    root.pickerOpen = true
    Qt.callLater(function() { pickerInput.forceActiveFocus() })
  }

  function closePicker() {
    root.pickerOpen = false
    Qt.callLater(function() { searchInput.forceActiveFocus() })
  }

  function choosePicked(i) {
    var item = root.pickerItems[i]
    if (!item) return
    root.tabIndex = item.index
    root.selectedIndex = 0
    root.closePicker()
  }

  function pickerKey(e) {
    var ctrl = !!(e.modifiers & Qt.ControlModifier)
    var key = e.key, n = root.pickerItems.length
    if (key === Qt.Key_Escape || (ctrl && key === Qt.Key_P)) root.closePicker()
    else if (key === Qt.Key_Down || key === Qt.Key_Tab || (ctrl && (key === Qt.Key_J || key === Qt.Key_N)))
      root.pickerIndex = n ? (root.pickerIndex + 1) % n : 0
    else if (key === Qt.Key_Up || key === Qt.Key_Backtab || (ctrl && key === Qt.Key_K))
      root.pickerIndex = n ? (root.pickerIndex - 1 + n) % n : 0
    else if (key === Qt.Key_Return || key === Qt.Key_Enter) root.choosePicked(root.pickerIndex)
    else if (key === Qt.Key_F1) { root.closePicker(); root.helpOpen = true }
    else return
    e.accepted = true
  }

  function agoText(ts) {
    if (!ts) return ""
    var a = Model.ago(ts, root.now)
    return a.unit === "now" ? strings.t("ago.now") : strings.t("ago." + a.unit).arg(Commons.I18n.formatNumber(a.n))
  }

  // F1's screen: sections of [keys, what they do], as translation keys.
  readonly property var helpSections: [
    { title: "help.move", column: 0, items: [
      ["↑ ↓", "help.move.arrows"], ["PgUp PgDn", "help.move.page"], ["Tab", "help.move.tab"], ["Alt 1-9", "help.move.alt"], ["Ctrl P", "help.move.picker"], ["Click", "help.move.click"] ] },
    { title: "help.search", column: 0, items: [
      ["abc", "help.search.type"], ["@word", "help.search.folder"], ["Ctrl F", "help.search.deep"], ["Esc", "help.search.esc"] ] },
    { title: "help.chat", column: 1, items: [
      ["↵", "help.chat.resume"], ["⇧↵", "help.chat.copy"], ["Ctrl E", "help.chat.rename"], ["Ctrl S", "help.chat.pin"],
      ["Ctrl H", "help.chat.archived"], ["Ctrl R", "help.chat.reload"] ] },
    { title: "help.read", column: 1, items: [
      ["Ctrl ↑↓", "help.read.preview"], ["Ctrl O", "help.read.open"], ["PgUp PgDn", "help.read.page"], ["Home End", "help.read.ends"] ] }
  ]

  // The reader (Ctrl+O): the whole selected chat across the card.
  property bool readerOpen: false
  property var readerData: null
  property var readerSession: null
  property string readerQuery: ""

  // Search inside the messages (Ctrl+F) instead of titles and prompts.
  property bool deep: false
  // Its results: hits ({id: snippet}) for hitsQuery, the text part of the
  // query they were searched for; only used while it still matches.
  property var hits: ({})
  property string hitsQuery: ""
  property bool searchPending: false
  readonly property string textQuery: Model.textQuery(query)
  readonly property bool hitsCurrent: textQuery !== "" && hitsQuery === textQuery
  readonly property bool searching: deep && textQuery !== "" && !hitsCurrent
  // The words the preview highlights: the deep search's, once its results are in.
  property string previewQuery: ""

  // The highlighter, solid: the theme's warm color over the card background,
  // as a hex for the preview's rich text.
  readonly property string markHex: {
    var w = Commons.Color.warning, b = Color.menu.background, t = 0.42
    function hx(a, c) { var v = Math.round((a + (c - a) * t) * 255).toString(16); return v.length < 2 ? "0" + v : v }
    return "#" + hx(b.r, w.r) + hx(b.g, w.g) + hx(b.b, w.b)
  }

  // The terminal's folder is read on every open; it picks a tab once the
  // list it is matched against has arrived too.
  property string terminalFolder: ""
  property bool listPending: false
  property bool contextPending: false

  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string scriptPath: Qt.resolvedUrl("bin/claude-history").toString().replace(/^file:\/\//, "")

  readonly property var tabs: Model.projectTabs(sessions, showArchived)
  readonly property string projectFilter: tabIndex > 0 && tabIndex < tabs.length ? tabs[tabIndex].project : ""
  readonly property var visibleSessions: Model.filterSessions(sessions, query, showArchived, projectFilter,
                                                               deep ? (hitsCurrent ? hits : ({})) : null)
  readonly property var rows: Model.buildRows(visibleSessions, now)
  readonly property int selectedRow: Model.rowIndexOf(rows, selectedIndex)
  readonly property var selected: visibleSessions.length > 0
    ? visibleSessions[Math.min(selectedIndex, visibleSessions.length - 1)] : null
  readonly property int archivedCount: {
    var n = 0
    for (var i = 0; i < sessions.length; i++) if (!sessions[i].resumable) n++
    return n
  }

  // Preview of the selected chat, cached per session and last activity.
  property var previewCache: ({})
  property string previewKey: ""
  readonly property var preview: previewKey !== "" && previewCache[previewKey] !== undefined ? previewCache[previewKey] : null

  readonly property var labelLocale: Qt.locale(Commons.I18n.formatLocale)
  readonly property color accent: Color.menu.selectedText

  // Claude's bubble: its orange pulled a third of the way toward the theme's
  // own warm color (yellow/color3), so it reads as Claude in any theme without
  // clashing with the palette around it.
  readonly property color claudeTone: Qt.rgba(
    0.85 * 0.65 + Commons.Color.warning.r * 0.35,
    0.467 * 0.65 + Commons.Color.warning.g * 0.35,
    0.341 * 0.65 + Commons.Color.warning.b * 0.35, 1)

  // Gold for the pinned header: a fixed gold pulled toward the theme's yellow.
  readonly property color goldTone: Qt.rgba(
    0.878 * 0.6 + Commons.Color.warning.r * 0.4,
    0.690 * 0.6 + Commons.Color.warning.g * 0.4,
    0.251 * 0.6 + Commons.Color.warning.b * 0.4, 1)

  readonly property int pad: Style.spacing.panelPadding
  // Chat titles a touch above body size, so they lead their row.
  readonly property int titleSize: Math.round(Style.font.body * 1.1)
  readonly property int rowH: Math.max(Style.space(50), titleSize + Style.font.caption + Style.space(20))
  readonly property int groupH: Style.font.caption + Style.space(16)
  readonly property int headerH: Math.max(Style.space(34), Style.font.subtitle + Style.space(18))
  readonly property int tabsH: Style.font.bodySmall + Style.space(18)
  readonly property int hintH: Style.font.caption + Style.space(10)
  readonly property int listH: 9 * rowH + 2 * groupH
  readonly property int leftW: Math.min(Style.space(560), win.width - Style.space(80))
  readonly property int previewW: Style.space(480)
  readonly property bool previewShown: win.width > (leftW + previewW + Style.space(160))

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  onQueryChanged: { selectedIndex = 0; if (deep) searchTimer.restart() }
  onTabIndexChanged: { selectedIndex = 0; tabStrip.positionViewAtIndex(tabIndex, ListView.Contain) }
  onTabsChanged: if (tabIndex >= tabs.length) tabIndex = 0
  onVisibleSessionsChanged: {
    if (pendingSelectId !== "") {
      for (var i = 0; i < visibleSessions.length; i++)
        if (visibleSessions[i].id === pendingSelectId) { selectedIndex = i; break }
      pendingSelectId = ""
    }
    if (selectedIndex >= visibleSessions.length) selectedIndex = 0
  }
  onSelectedChanged: if (root.opened) previewTimer.restart()
  onSelectedRowChanged: root.revealSelection()

  // ---- lifecycle hooks (called by the host) ----
  // A payload may carry a search to open with: '{"query":"text"}'.
  function open(payloadJson) {
    var initial = Model.payloadQuery(payloadJson)
    root.query = initial
    searchInput.text = initial
    root.tabIndex = 0
    root.selectedIndex = 0
    root.note = ""
    root.deep = false
    root.pointerOrigin = Qt.point(-1, -1)
    root.now = Date.now()
    root.terminalFolder = ""
    root.listPending = true
    root.contextPending = true
    // Read before the overlay takes the keyboard, while the terminal is still the active window.
    if (!contextProc.running) contextProc.running = true
    if (!listProc.running) listProc.running = true
    root.opened = true
    Qt.callLater(function() { searchInput.forceActiveFocus() })
    previewTimer.restart()
  }
  function close() { root.altHeld = false; root.renaming = false; root.readerOpen = false; root.helpOpen = false; root.pickerOpen = false; root.opened = false }
  function ping() { return "ok" }

  function applyContext() {
    if (root.listPending || root.contextPending) return
    var project = Model.projectForFolder(root.tabs.slice(1), root.terminalFolder, root.home)
    if (project === "" || root.query !== "") return
    for (var i = 1; i < root.tabs.length; i++) if (root.tabs[i].project === project) { root.tabIndex = i; return }
  }

  // The first chat brings its day header into view with it.
  function revealSelection() {
    if (root.selectedRow < 0) return
    listView.positionViewAtIndex(root.selectedIndex === 0 ? 0 : root.selectedRow,
                                 root.selectedIndex === 0 ? ListView.Beginning : ListView.Contain)
  }

  function move(delta) {
    root.selectedIndex = Model.moveSelection(root.selectedIndex, delta, root.visibleSessions.length)
  }

  function stepTab(delta) {
    root.tabIndex = Model.stepTab(root.tabIndex, delta, root.tabs.length)
  }

  function resume(session) {
    if (!session) return
    if (!session.resumable && !session.running) { root.flash(strings.t("note.archived")); return }
    if (actionProc.running) return
    actionProc.command = [root.scriptPath, "resume", session.id, session.project]
    actionProc.running = true
  }

  function copy(session) {
    if (!session) return
    Quickshell.execDetached([root.scriptPath, "copy", session.id, session.project])
    root.flash(strings.t("note.copied"))
  }

  function toggleDeep() {
    root.deep = !root.deep
    root.selectedIndex = 0
    root.runSearch()
    previewTimer.restart()
  }

  // Bring the message the deep search landed on into view.
  function revealHit() {
    var kids = previewColumn.children
    for (var i = 0; i < kids.length; i++) {
      if (kids[i].isHit) {
        var max = Math.max(0, previewScroll.contentHeight - previewScroll.height)
        previewScroll.contentY = Math.max(0, Math.min(max, kids[i].y - Style.space(12)))
        return
      }
    }
  }

  function runSearch() {
    if (!root.deep) return
    var q = root.textQuery
    if (q === "" || q === root.hitsQuery) return
    if (searchProc.running) { root.searchPending = true; return }
    searchProc.q = q
    searchProc.command = [root.scriptPath, "search", q]
    searchProc.running = true
  }

  function startRename() {
    var s = root.selected
    if (!s) return
    if (!s.resumable) { root.flash(strings.t("note.archived")); return }
    root.renaming = true
    renameInput.text = Model.isUntitled(s) ? "" : s.title
    renameInput.selectAll()
    renameInput.forceActiveFocus()
  }

  function finishRename(save) {
    var s = root.selected
    var title = Model.cleanTitle(renameInput.text)
    root.renaming = false
    searchInput.forceActiveFocus()
    if (!save || !s || title === "" || title === s.title) return
    root.sessions = Model.withSession(root.sessions, s.id, { title: title })
    Quickshell.execDetached([root.scriptPath, "rename", s.id, title])
    root.flash(strings.t("note.renamed"))
  }

  function togglePin() {
    var s = root.selected
    if (!s) return
    root.pendingSelectId = s.id
    root.sessions = Model.withSession(root.sessions, s.id, { pinned: !s.pinned })
    Quickshell.execDetached([root.scriptPath, "pin", s.id])
    root.flash(strings.t(s.pinned ? "note.unpinned" : "note.pinned"))
  }

  // A glide rather than a jump; presses during the glide add to where it is going.
  function scrollPreview(direction) {
    var max = Math.max(0, previewScroll.contentHeight - previewScroll.height)
    var from = previewGlide.running ? previewGlide.to : previewScroll.contentY
    var to = Math.max(0, Math.min(max, from + direction * previewScroll.height * 0.6))
    previewGlide.stop()
    if (Math.abs(to - previewScroll.contentY) < 1) return
    previewGlide.from = previewScroll.contentY
    previewGlide.to = to
    previewGlide.start()
  }

  function readTranscript() {
    var s = root.selected
    if (!s || readerProc.running) return
    if (!s.resumable) { root.flash(strings.t("note.archived")); return }
    var q = root.deep && root.hitsCurrent ? root.textQuery : ""
    root.readerSession = s
    root.readerQuery = q
    root.readerData = null
    root.readerOpen = true
    readerProc.command = q ? [root.scriptPath, "full", s.id, q] : [root.scriptPath, "full", s.id]
    readerProc.running = true
  }

  // Opens on the message a search landed on, else on the newest.
  function landReader() {
    readerGlide.stop()
    var data = root.readerData || []
    for (var i = 0; i < data.length; i++)
      if (data[i].hit) {
        readerList.positionViewAtIndex(i, ListView.Beginning)
        readerList.contentY = Math.max(readerList.originY, readerList.contentY - Style.space(24))
        return
      }
    readerList.positionViewAtEnd()
  }

  // A message's time in the reader; with its day when that changed.
  function messageTime(ts, prev) {
    var d = new Date(ts)
    var sameDay = prev && prev.ts && new Date(prev.ts).toDateString() === d.toDateString()
    return sameDay ? d.toLocaleTimeString(root.labelLocale, "HH:mm")
      : root.capitalized(d.toLocaleString(root.labelLocale, "ddd d MMM, HH:mm"))
  }

  function scrollReader(delta) {
    var top = readerList.originY
    var max = top + Math.max(0, readerList.contentHeight - readerList.height)
    var from = readerGlide.running ? readerGlide.to : readerList.contentY
    var to = Math.max(top, Math.min(max, from + delta))
    readerGlide.stop()
    if (Math.abs(to - readerList.contentY) < 1) return
    readerGlide.from = readerList.contentY
    readerGlide.to = to
    readerGlide.start()
  }

  function readerKey(e) {
    var ctrl = !!(e.modifiers & Qt.ControlModifier)
    var key = e.key
    var line = Style.space(60), page = readerList.height * 0.85
    if (key === Qt.Key_Escape || (ctrl && key === Qt.Key_O)) root.readerOpen = false
    else if (key === Qt.Key_Down || (ctrl && (key === Qt.Key_J || key === Qt.Key_N))) root.scrollReader(line)
    else if (key === Qt.Key_Up || (ctrl && (key === Qt.Key_K || key === Qt.Key_P))) root.scrollReader(-line)
    else if (key === Qt.Key_PageDown || key === Qt.Key_Space) root.scrollReader(page)
    else if (key === Qt.Key_PageUp) root.scrollReader(-page)
    else if (key === Qt.Key_Home) { readerGlide.stop(); readerList.positionViewAtBeginning() }
    else if (key === Qt.Key_End) { readerGlide.stop(); readerList.positionViewAtEnd() }
    else if (key === Qt.Key_Return || key === Qt.Key_Enter) { root.readerOpen = false; root.resume(root.readerSession) }
    // Anything else is swallowed so it doesn't type into the hidden search.
    e.accepted = true
  }

  function flash(text) {
    root.note = text
    noteTimer.restart()
  }

  function loadPreview() {
    var s = root.selected
    if (!s || !root.opened || !root.previewShown) { root.previewKey = ""; return }
    var q = root.deep && root.hitsCurrent ? root.textQuery : ""
    var key = s.id + ":" + s.last + ":" + q
    root.previewQuery = q
    root.previewKey = key
    if (root.previewCache[key] !== undefined) { Qt.callLater(root.landPreview); return }
    if (previewProc.running) { previewTimer.restart(); return }
    previewProc.key = key
    previewProc.command = q ? [root.scriptPath, "preview", s.id, q] : [root.scriptPath, "preview", s.id]
    previewProc.running = true
  }

  // Where a preview opens: on the deep search's message, else on the newest.
  function landPreview() {
    previewGlide.stop()
    if (root.previewQuery) root.revealHit()
    else previewScroll.contentY = Math.max(0, previewScroll.contentHeight - previewScroll.height)
  }

  function capitalized(text) {
    text = String(text || "")
    return text.charAt(0).toUpperCase() + text.slice(1)
  }

  function groupLabel(group) {
    if (!group) return ""
    if (group.kind === "today") return strings.t("day.today")
    if (group.kind === "yesterday") return strings.t("day.yesterday")
    if (group.kind === "pinned") return strings.t("day.pinned")
    var d = new Date(group.ts)
    if (group.kind === "weekday") return capitalized(root.labelLocale.standaloneDayName(d.getDay(), Locale.LongFormat))
    var month = capitalized(root.labelLocale.standaloneMonthName(d.getMonth(), Locale.LongFormat))
    return group.sameYear ? month : month + " " + d.toLocaleDateString(root.labelLocale, "yyyy")
  }

  // Within a recent day the header says the day, so the row says the time.
  function rowTime(session, group) {
    var d = new Date(session.last)
    var olderPin = group && group.kind === "pinned" && Model.dayGroup(session.last, root.now).kind !== "today"
    return group && (group.kind === "month" || olderPin)
      ? d.toLocaleDateString(root.labelLocale, "d MMM")
      : d.toLocaleTimeString(root.labelLocale, "HH:mm")
  }

  function rowSubtitle(session) {
    // Deep search: where in the messages it was found.
    if (root.deep && root.hitsCurrent && root.hits[session.id] !== undefined)
      return "“" + root.hits[session.id] + "”"
    var parts = []
    if (Model.isUntitled(session)) parts.push(session.title)
    if (!session.resumable) parts.push(strings.t("archived"))
    if (root.tabIndex === 0) parts.push(session.projectShort)
    parts.push(strings.tn("prompts", session.prompts).arg(Commons.I18n.formatNumber(session.prompts)))
    return parts.join("  ·  ")
  }

  function handleKey(e) {
    if (e.key === Qt.Key_Alt || e.key === Qt.Key_AltGr) { root.altHeld = true; return }
    // Alt+1 … Alt+9: straight to that tab ("All" is 1).
    if ((e.modifiers & Qt.AltModifier) && e.key >= Qt.Key_1 && e.key <= Qt.Key_9
        && !root.helpOpen && !root.readerOpen && !root.renaming) {
      var n = e.key - Qt.Key_1
      if (n < root.tabs.length) root.tabIndex = n
      e.accepted = true
      return
    }
    if (e.key === Qt.Key_F1) { root.helpOpen = !root.helpOpen; e.accepted = true; return }
    if (root.helpOpen) {
      // Anything else is swallowed; Esc goes back to where F1 was pressed.
      if (e.key === Qt.Key_Escape) root.helpOpen = false
      e.accepted = true
      return
    }
    if (root.readerOpen) { root.readerKey(e); return }
    var ctrl = !!(e.modifiers & Qt.ControlModifier)
    var shift = !!(e.modifiers & Qt.ShiftModifier)
    var key = e.key
    if (ctrl && key === Qt.Key_F) {
      root.toggleDeep()
    } else if (ctrl && (key === Qt.Key_Up || key === Qt.Key_Down)) {
      root.scrollPreview(key === Qt.Key_Up ? -1 : 1)
    } else if (ctrl && key === Qt.Key_E) {
      root.startRename()
    } else if (ctrl && key === Qt.Key_S) {
      root.togglePin()
    } else if (ctrl && key === Qt.Key_P) {
      root.openPicker()
    } else if (ctrl && key === Qt.Key_O) {
      root.readTranscript()
    } else if (key === Qt.Key_Escape) {
      if (searchInput.text.length) searchInput.text = ""
      else if (root.deep) root.toggleDeep()
      else root.close()
    } else if (key === Qt.Key_Tab || key === Qt.Key_Backtab) {
      root.stepTab(shift || key === Qt.Key_Backtab ? -1 : 1)
    } else if (key === Qt.Key_Down || (ctrl && (key === Qt.Key_J || key === Qt.Key_N))) {
      root.move(1)
    } else if (key === Qt.Key_Up || (ctrl && key === Qt.Key_K)) {
      root.move(-1)
    } else if (key === Qt.Key_PageDown) {
      root.move(8)
    } else if (key === Qt.Key_PageUp) {
      root.move(-8)
    } else if (key === Qt.Key_Return || key === Qt.Key_Enter) {
      if (shift) root.copy(root.selected)
      else root.resume(root.selected)
    } else if (ctrl && key === Qt.Key_H) {
      root.showArchived = !root.showArchived
    } else if (ctrl && key === Qt.Key_R) {
      root.previewCache = ({})
      root.hitsQuery = ""
      root.runSearch()
      if (!listProc.running) listProc.running = true
    } else {
      return
    }
    e.accepted = true
  }

  // ---- processes ----
  Process {
    id: listProc
    command: [root.scriptPath, "list"]
    stdout: StdioCollector { id: listOut }
    onExited: function(code) {
      root.sessions = code === 0 ? Model.parseSessions(listOut.text) : []
      root.loaded = true
      root.listPending = false
      root.applyContext()
      previewTimer.restart()
    }
  }

  Process {
    id: contextProc
    command: [root.scriptPath, "context"]
    stdout: StdioCollector { id: contextOut }
    onExited: function(code) {
      root.terminalFolder = code === 0 ? contextOut.text.trim().slice(0, 4096) : ""
      root.contextPending = false
      root.applyContext()
    }
  }

  Process {
    id: previewProc
    property string key: ""
    stdout: StdioCollector { id: previewOut }
    onExited: function(code) {
      var cache = root.previewCache
      cache[previewProc.key] = code === 0 ? Model.parsePreview(previewOut.text) : []
      root.previewCache = cache
      root.previewCacheChanged()
      // The selection may have moved while this one loaded.
      root.loadPreview()
    }
  }

  Process {
    id: actionProc
    stderr: StdioCollector { id: actionErr }
    onExited: function(code) {
      if (code === 0) root.close()
      else if (code === 4) root.flash(strings.t("note.elsewhere"))
      else root.flash(actionErr.text.trim().slice(0, 160) || strings.t("note.failed"))
    }
  }

  Process {
    id: readerProc
    stdout: StdioCollector { id: readerOut }
    onExited: function(code) {
      root.readerData = code === 0 ? Model.parsePreview(readerOut.text, 2000, 300, 20000) : []
      Qt.callLater(root.landReader)
    }
  }

  Process {
    id: searchProc
    property string q: ""
    stdout: StdioCollector { id: searchOut }
    onExited: function(code) {
      root.hits = code === 0 ? Model.parseHits(searchOut.text) : ({})
      root.hitsQuery = searchProc.q
      if (root.searchPending) { root.searchPending = false; root.runSearch() }
      previewTimer.restart()
    }
  }

  Timer { id: previewTimer; interval: 90; onTriggered: root.loadPreview() }
  Timer { id: searchTimer; interval: 220; onTriggered: root.runSearch() }
  Timer { id: noteTimer; interval: 2600; onTriggered: root.note = "" }

  // A vertical or horizontal fade into the card's background, for the edges
  // where scrolled content would otherwise be cut off mid-line.
  component EdgeFade: Rectangle {
    property bool horizontal: false
    property bool reversed: false
    readonly property color solid: Color.menu.background
    readonly property color clear: Qt.rgba(solid.r, solid.g, solid.b, 0)
    gradient: Gradient {
      orientation: horizontal ? Gradient.Horizontal : Gradient.Vertical
      GradientStop { position: 0; color: reversed ? clear : solid }
      GradientStop { position: 1; color: reversed ? solid : clear }
    }
  }

  // ---- overlay UI ----
  PanelWindow {
    id: win
    visible: root.opened
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayershell.namespace: "omarchy-claude-history"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    exclusionMode: ExclusionMode.Ignore

    Rectangle {
      anchors.fill: parent
      color: Color.menu.scrim
      MouseArea { anchors.fill: parent; onClicked: root.close() }
    }

    Rectangle {
      id: card
      // The row puts a gap on each side of the divider, so two of them.
      width: root.pad * 2 + root.leftW + (root.previewShown ? root.pad * 2 + 1 + root.previewW : 0)
      height: Math.min(root.pad * 2 + root.headerH + root.tabsH + Style.spacing.hairline + root.listH
                         + root.hintH + Style.space(8) * 4,
                       win.height * 0.82)
      anchors.centerIn: parent
      color: Color.menu.background
      border.color: Color.menu.border
      border.width: Math.max(1, Style.normalBorderWidth)
      radius: Style.cornerRadius

      MouseArea { anchors.fill: parent; onClicked: {} }

      // ---- Ctrl+P: the project picker, over the list ----
      MouseArea {
        anchors.fill: parent
        z: 19
        visible: root.pickerOpen
        onClicked: root.closePicker()
      }

      Rectangle {
        anchors.fill: parent
        z: 19
        visible: root.pickerOpen
        radius: Style.cornerRadius
        color: Qt.rgba(Color.menu.background.r, Color.menu.background.g, Color.menu.background.b, 0.6)
      }

      Rectangle {
        id: picker
        z: 20
        visible: root.pickerOpen
        width: Math.min(parent.width - root.pad * 2, Style.space(520))
        height: pickerColumn.implicitHeight + Style.space(12) * 2
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.pad + Style.space(30)
        radius: Style.cornerRadius
        color: Color.menu.background
        border.width: Math.max(1, Style.spacing.hairline)
        border.color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.55)

        MouseArea { anchors.fill: parent; onClicked: {} }

        Column {
          id: pickerColumn
          x: Style.space(12)
          y: Style.space(12)
          width: parent.width - Style.space(24)
          spacing: Style.space(6)

          Item {
            width: parent.width
            height: root.headerH - Style.space(16)

            Text {
              id: pickerIcon
              anchors.left: parent.left
              anchors.leftMargin: Style.space(4)
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "󰉋"
              color: root.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }

            TextInput {
              id: pickerInput
              anchors.left: pickerIcon.right
              anchors.leftMargin: Style.space(10)
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              color: Color.menu.text
              selectionColor: root.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              clip: true
              Keys.priority: Keys.BeforeItem
              Keys.onPressed: function(e) { root.pickerKey(e) }
              onTextChanged: { root.pickerQuery = text; root.pickerIndex = 0 }

              Text {
                visible: pickerInput.text.length === 0
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: strings.t("picker.placeholder")
                color: Color.menu.text
                opacity: 0.35
                font: pickerInput.font
              }
            }

            Rectangle {
              anchors.bottom: parent.bottom
              width: parent.width
              height: Math.max(2, Style.spacing.hairline * 2)
              radius: height / 2
              color: root.accent
              opacity: pickerInput.text.length > 0 ? 0.85 : 0.3
            }
          }

          ListView {
            id: pickerList
            width: parent.width
            height: Math.min(contentHeight, Style.space(40) * 9)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: root.pickerItems
            currentIndex: root.pickerIndex
            onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)

            delegate: Rectangle {
              id: pickRow
              required property var modelData
              required property int index
              readonly property bool current: index === root.pickerIndex
              readonly property bool shownNow: modelData.index === root.tabIndex
              width: pickerList.width
              height: Style.space(40)
              radius: Style.cornerRadius
              color: current ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.16) : "transparent"

              Rectangle {
                visible: pickRow.current
                width: Style.space(3)
                height: parent.height - Style.space(12)
                anchors.verticalCenter: parent.verticalCenter
                radius: width / 2
                color: root.accent
              }

              Column {
                anchors.left: parent.left
                anchors.leftMargin: Style.space(14)
                anchors.right: pickMeta.left
                anchors.rightMargin: Style.space(12)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(1)

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  elide: Text.ElideRight
                  text: pickRow.modelData.index === 0 ? strings.t("tab.all") : pickRow.modelData.tab.label
                  color: pickRow.current ? root.accent : Color.menu.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  font.bold: pickRow.shownNow
                }

                Text {
                  visible: pickRow.modelData.index !== 0
                  width: parent.width
                  textFormat: Text.PlainText
                  elide: Text.ElideMiddle
                  text: pickRow.modelData.tab.short || ""
                  color: Color.menu.text
                  opacity: 0.4
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                }
              }

              Row {
                id: pickMeta
                anchors.right: parent.right
                anchors.rightMargin: Style.space(10)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(12)

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: root.agoText(pickRow.modelData.tab.last)
                  color: Color.menu.text
                  opacity: 0.4
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                }

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: strings.tn("count", pickRow.modelData.tab.count).arg(Commons.I18n.formatNumber(pickRow.modelData.tab.count))
                  color: Color.menu.text
                  opacity: 0.6
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                }
              }

              MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                onEntered: root.pickerIndex = pickRow.index
                onClicked: root.choosePicked(pickRow.index)
              }
            }
          }

          Text {
            visible: root.pickerItems.length === 0
            width: parent.width
            height: Style.space(40)
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: strings.t("noMatches")
            color: Color.menu.text
            opacity: 0.4
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
        }
      }

      // ---- F1: every shortcut, in two columns of short sections ----
      Item {
        id: help
        visible: root.helpOpen
        anchors.fill: parent
        anchors.margins: root.pad * 1.5
        readonly property real colW: (width - Style.space(48)) / 2
        readonly property real keyW: Style.space(118)

        Text {
          id: helpTitle
          textFormat: Text.PlainText
          text: strings.t("help.title")
          color: Color.menu.text
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }

        Text {
          anchors.right: parent.right
          anchors.verticalCenter: helpTitle.verticalCenter
          textFormat: Text.PlainText
          text: strings.t("help.close")
          color: Color.menu.text
          opacity: 0.45
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        Rectangle {
          id: helpRule
          anchors.top: helpTitle.bottom
          anchors.topMargin: Style.space(14)
          width: parent.width
          height: Style.spacing.hairline
          color: Color.menu.text
          opacity: 0.12
        }

        Text {
          id: helpFooter
          anchors.bottom: parent.bottom
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: "Claude history" + (root.manifest && root.manifest.version ? " " + root.manifest.version : "")
            + "  ·  github.com/Cache21/omarchy-claude-history"
          color: Color.menu.text
          opacity: 0.35
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        // The sections, centered in the space between the rule and the footer.
        Item {
          id: helpBody
          anchors.top: helpRule.bottom
          anchors.bottom: helpFooter.top
          width: parent.width
        }

        Row {
          anchors.centerIn: helpBody
          spacing: Style.space(48)

          Repeater {
            model: 2

            Column {
              id: helpColumn
              required property int index
              width: help.colW
              spacing: Style.space(22)

              Repeater {
                model: root.helpSections.filter(function(sec) { return sec.column === helpColumn.index })

                Column {
                  id: helpSection
                  required property var modelData
                  width: help.colW
                  spacing: Style.space(9)

                  // Section name, like the list's day headers.
                  Item {
                    width: parent.width
                    height: sectionText.implicitHeight

                    Text {
                      id: sectionText
                      textFormat: Text.PlainText
                      text: strings.t(helpSection.modelData.title).toUpperCase()
                      color: root.claudeTone
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                      font.letterSpacing: 1.2
                      font.bold: true
                    }

                    Rectangle {
                      anchors.left: sectionText.right
                      anchors.leftMargin: Style.space(10)
                      anchors.right: parent.right
                      anchors.verticalCenter: sectionText.verticalCenter
                      height: Style.spacing.hairline
                      color: Qt.rgba(root.claudeTone.r, root.claudeTone.g, root.claudeTone.b, 0.3)
                    }
                  }

                  Repeater {
                    model: helpSection.modelData.items

                    Row {
                      required property var modelData
                      width: help.colW
                      spacing: Style.space(14)

                      // The keycaps right-aligned in a fixed column, so descriptions line up.
                      Item {
                        width: help.keyW
                        height: Math.max(cap.implicitHeight, desc.implicitHeight)

                        KeyHint {
                          id: cap
                          anchors.right: parent.right
                          anchors.verticalCenter: parent.verticalCenter
                          keys: modelData[0]
                          label: ""
                          spacing: 0
                        }
                      }

                      Text {
                        id: desc
                        width: help.colW - help.keyW - Style.space(14)
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        text: strings.t(modelData[1])
                        color: Color.menu.text
                        opacity: 0.85
                        font.family: Style.font.family
                        font.pixelSize: Style.font.bodySmall
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }

      // ---- reader: the whole chat, in the preview's bubbles ----
      Item {
        id: reader
        visible: root.readerOpen && !root.helpOpen
        anchors.fill: parent
        anchors.margins: root.pad
        readonly property real column: Math.min(width, Style.space(820))

        Column {
          id: readerHeader
          anchors.horizontalCenter: parent.horizontalCenter
          width: reader.column
          spacing: Style.space(4)

          Item {
            width: parent.width
            height: root.headerH - Style.space(14)

            Text {
              anchors.left: parent.left
              anchors.right: readerPill.left
              anchors.rightMargin: Style.space(10)
              anchors.bottom: parent.bottom
              textFormat: Text.PlainText
              elide: Text.ElideRight
              text: !root.readerSession ? ""
                : Model.isUntitled(root.readerSession) ? strings.t("untitled") : root.readerSession.title
              color: Color.menu.text
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              font.bold: true
            }

            StatusPill {
              id: readerPill
              visible: root.readerSession !== null && root.readerSession.running
              width: visible ? implicitWidth : 0
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              text: strings.t("running")
              tone: root.accent
            }
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            elide: Text.ElideMiddle
            text: !root.readerSession ? ""
              : [root.readerSession.projectShort,
                 root.capitalized(new Date(root.readerSession.last).toLocaleString(root.labelLocale, "dddd d MMM, HH:mm")),
                 strings.tn("messages", (root.readerData || []).length).arg(Commons.I18n.formatNumber((root.readerData || []).length))].join("  ·  ")
            color: Color.menu.text
            opacity: 0.45
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
        }

        Rectangle {
          id: readerRule
          anchors.top: readerHeader.bottom
          anchors.topMargin: Style.space(14)
          anchors.horizontalCenter: parent.horizontalCenter
          width: reader.column
          height: Style.spacing.hairline
          color: Color.menu.text
          opacity: 0.12
        }

        ListView {
          id: readerList
          anchors.top: readerRule.bottom
          anchors.bottom: parent.bottom
          anchors.horizontalCenter: parent.horizontalCenter
          width: reader.column
          clip: true
          spacing: 0
          boundsBehavior: Flickable.StopAtBounds
          model: root.readerData || []
          header: Item { width: 1; height: Style.space(14) }
          footer: Item { width: 1; height: Style.space(6) }
          onMovementStarted: readerGlide.stop()

          // Who and when above each change of speaker; the same speaker's
          // messages in a row sit closer, without repeating it.
          delegate: Column {
            id: readerItem
            required property var modelData
            required property int index
            readonly property var prev: index > 0 && root.readerData ? root.readerData[index - 1] : null
            readonly property bool newSpeaker: !prev || prev.role !== modelData.role
            readonly property bool mine: modelData.role === "user"
            width: readerList.width
            topPadding: index === 0 ? 0 : newSpeaker ? Style.space(18) : Style.space(6)
            spacing: Style.space(5)

            Text {
              visible: readerItem.newSpeaker
              width: parent.width
              horizontalAlignment: readerItem.mine ? Text.AlignRight : Text.AlignLeft
              textFormat: Text.PlainText
              text: (readerItem.mine ? strings.t("you") : "Claude")
                + (readerItem.modelData.ts ? "  ·  " + root.messageTime(readerItem.modelData.ts, readerItem.prev) : "")
              color: readerItem.mine ? root.accent : root.claudeTone
              opacity: 0.8
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            ChatBubble {
              width: parent.width
              message: readerItem.modelData
              full: true
              claudeTone: root.claudeTone
              query: root.readerQuery
              markColor: root.markHex
            }
          }

          NumberAnimation {
            id: readerGlide
            target: readerList
            property: "contentY"
            duration: Style.duration(180)
            easing.type: Easing.OutCubic
          }
        }

        EdgeFade {
          anchors.top: readerList.top
          anchors.horizontalCenter: parent.horizontalCenter
          width: reader.column
          height: Style.space(28)
          visible: !readerList.atYBeginning
        }

        EdgeFade {
          reversed: true
          anchors.bottom: readerList.bottom
          anchors.horizontalCenter: parent.horizontalCenter
          width: reader.column
          height: Style.space(20)
          visible: !readerList.atYEnd
        }

        Text {
          anchors.centerIn: readerList
          visible: !root.readerData || root.readerData.length === 0
          textFormat: Text.PlainText
          text: root.readerData === null ? strings.t("loading") : strings.t("preview.empty")
          color: Color.menu.text
          opacity: 0.4
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

      }

      Row {
        visible: !root.readerOpen && !root.helpOpen
        anchors.fill: parent
        anchors.margins: root.pad
        spacing: root.pad

        // ---- left: search, tabs, list, hints ----
        Column {
          id: leftCol
          width: root.leftW
          height: parent.height
          spacing: Style.space(8)

          // Search field and count.
          Item {
            width: parent.width
            height: root.headerH

            // In message search the whole field takes a warm tint, so the mode shows.
            Rectangle {
              anchors.fill: parent
              anchors.leftMargin: -Style.space(8)
              anchors.rightMargin: -Style.space(8)
              radius: Style.cornerRadius
              color: Qt.rgba(root.claudeTone.r, root.claudeTone.g, root.claudeTone.b, 0.09)
              visible: root.deep || root.renaming
            }

            // A line under the field: faint when empty, full once there is text.
            Rectangle {
              anchors.bottom: parent.bottom
              anchors.left: parent.left
              anchors.right: parent.right
              height: Math.max(2, Style.spacing.hairline * 2)
              radius: height / 2
              readonly property color tone: root.deep || root.renaming ? root.claudeTone : root.accent
              color: tone
              opacity: searchInput.text.length > 0 || root.renaming ? 0.85 : 0.3
            }

            Text {
              id: searchIcon
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: root.renaming ? "󰏫" : root.deep ? "󰍉" : "󱅳"
              color: root.renaming || root.deep ? root.claudeTone : root.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
            }

            Text {
              id: countTag
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: root.renaming ? strings.t("rename.title")
                : root.searching ? strings.t("searching")
                : root.deep && root.textQuery === "" ? strings.t("deep.label")
                : strings.tn("count", root.visibleSessions.length).arg(Commons.I18n.formatNumber(root.visibleSessions.length))
              color: Color.menu.text
              opacity: 0.45
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }

            Text {
              anchors.fill: searchInput
              verticalAlignment: Text.AlignVCenter
              visible: !root.renaming && searchInput.text.length === 0 && !searchInput.preeditText
              textFormat: Text.PlainText
              elide: Text.ElideRight
              text: strings.t(root.deep ? "placeholder.deep" : "placeholder")
              color: Color.menu.text
              opacity: 0.4
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
            }

            // Renaming: the field holds the chat's title instead of the search.
            TextInput {
              id: renameInput
              visible: root.renaming
              anchors.fill: searchInput
              verticalAlignment: TextInput.AlignVCenter
              clip: true
              color: Color.menu.text
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              selectByMouse: true
              selectionColor: Color.menu.selectedBackground
              maximumLength: 200
              activeFocusOnTab: false
              Keys.priority: Keys.BeforeItem
              Keys.onPressed: function(e) {
                if (e.key === Qt.Key_F1) root.helpOpen = !root.helpOpen
                else if (root.helpOpen) { if (e.key === Qt.Key_Escape) root.helpOpen = false }
                else if (e.key === Qt.Key_Escape) root.finishRename(false)
                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) root.finishRename(true)
                else if (e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab) {}
                else return
                e.accepted = true
              }
            }

            TextInput {
              id: searchInput
              visible: !root.renaming
              anchors.left: searchIcon.right
              anchors.leftMargin: Style.space(14)
              anchors.right: countTag.left
              anchors.rightMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              height: parent.height
              verticalAlignment: TextInput.AlignVCenter
              clip: true
              color: Color.menu.text
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              selectByMouse: true
              selectionColor: Color.menu.selectedBackground
              focus: true
              // Tab would otherwise move focus out of the field.
              activeFocusOnTab: false
              KeyNavigation.tab: searchInput
              KeyNavigation.backtab: searchInput
              Keys.priority: Keys.BeforeItem
              Keys.onPressed: function(e) { root.handleKey(e) }
              Keys.onReleased: function(e) { if (e.key === Qt.Key_Alt || e.key === Qt.Key_AltGr || !(e.modifiers & Qt.AltModifier)) root.altHeld = false }
              onActiveFocusChanged: if (!activeFocus) root.altHeld = false
              onTextChanged: if (text !== root.query) root.query = text
            }
          }

          // Project tabs, underlined when current; the strip fades at an edge
          // that has more tabs past it.
          Item {
            width: parent.width
            height: root.tabsH

            ListView {
              id: tabStrip
              anchors.fill: parent
              orientation: ListView.Horizontal
              spacing: Style.space(2)
              clip: true
              boundsBehavior: Flickable.StopAtBounds
              model: root.tabs
              currentIndex: root.tabIndex
              highlightMoveDuration: 0

              delegate: Item {
                id: tab
                required property var modelData
                required property int index
                readonly property bool current: index === root.tabIndex
                width: tabRow.implicitWidth + Style.space(20)
                height: tabStrip.height

                Rectangle {
                  anchors.fill: parent
                  anchors.bottomMargin: Style.space(3)
                  radius: Style.cornerRadius
                  color: tabMouse.containsMouse && !tab.current
                    ? Qt.rgba(Color.menu.text.r, Color.menu.text.g, Color.menu.text.b, 0.06) : "transparent"
                }

                Row {
                  id: tabRow
                  anchors.centerIn: parent
                  anchors.verticalCenterOffset: -Style.space(1)
                  spacing: Style.space(6)

                  // While Alt is held, the number that jumps here.
                  KeyHint {
                    visible: root.altHeld && tab.index < 9
                    anchors.verticalCenter: tabName.verticalCenter
                    keys: String(tab.index + 1)
                    label: ""
                    spacing: 0
                  }

                  Text {
                    id: tabName
                    textFormat: Text.PlainText
                    text: tab.index === 0 ? strings.t("tab.all") : tab.modelData.label
                    color: tab.current ? root.accent : Color.menu.text
                    opacity: tab.current ? 1 : 0.65
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                    font.bold: tab.current
                  }

                  Text {
                    anchors.baseline: tabName.baseline
                    textFormat: Text.PlainText
                    text: Commons.I18n.formatNumber(tab.modelData.count)
                    color: tab.current ? root.accent : Color.menu.text
                    opacity: tab.current ? 0.7 : 0.35
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                  }
                }

                Rectangle {
                  visible: tab.current
                  anchors.bottom: parent.bottom
                  anchors.horizontalCenter: parent.horizontalCenter
                  width: tabRow.implicitWidth + Style.space(8)
                  height: Math.max(2, Style.space(2))
                  radius: height / 2
                  color: root.accent
                }

                MouseArea {
                  id: tabMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.tabIndex = tab.index
                }
              }
            }

            EdgeFade {
              horizontal: true
              anchors.left: parent.left
              width: Style.space(28)
              height: parent.height
              visible: tabStrip.contentX > 1
            }

            EdgeFade {
              horizontal: true
              reversed: true
              anchors.right: parent.right
              width: Style.space(28)
              height: parent.height
              visible: tabStrip.contentX + tabStrip.width < tabStrip.contentWidth - 1
            }
          }

          Rectangle {
            width: parent.width
            height: Style.spacing.hairline
            color: Color.menu.text
            opacity: 0.12
          }

          // The chats, under day headers.
          Item {
            width: parent.width
            height: parent.height - root.headerH - root.tabsH - Style.spacing.hairline - root.hintH - parent.spacing * 4

            Column {
              anchors.centerIn: parent
              visible: listView.count === 0
              spacing: Style.space(10)

              Text {
                anchors.horizontalCenter: parent.horizontalCenter
                textFormat: Text.PlainText
                text: "󱅳"
                color: Color.menu.text
                opacity: 0.18
                font.family: Style.font.family
                // Decorative, outside the type scale.
                font.pixelSize: 56
              }

              Text {
                anchors.horizontalCenter: parent.horizontalCenter
                textFormat: Text.PlainText
                text: !root.loaded ? strings.t("loading")
                  : root.deep && root.textQuery === "" ? strings.t("deep.hint")
                  : root.searching ? strings.t("searching")
                  : (root.query || root.projectFilter) ? strings.t("noMatches") : strings.t("empty")
                color: Color.menu.text
                opacity: 0.5
                font.family: Style.font.family
                font.pixelSize: Style.font.body
              }
            }

            ListView {
              id: listView
              anchors.fill: parent
              model: root.rows
              clip: true
              boundsBehavior: Flickable.StopAtBounds
              highlightMoveDuration: 0

              delegate: Item {
                id: row
                required property var modelData
                required property int index
                readonly property var session: modelData.session || null
                readonly property bool current: !modelData.header && modelData.sessionIndex === root.selectedIndex
                readonly property bool untitled: !modelData.header && Model.isUntitled(session)
                width: ListView.view.width
                height: modelData.header ? root.groupH : root.rowH

                // ---- day header: the label in the theme's warm tone, then a rule to the edge ----
                Item {
                  visible: row.modelData.header
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(14)
                  anchors.rightMargin: Style.space(14)

                  readonly property bool pinnedGroup: row.modelData.header && row.modelData.group.kind === "pinned"
                  readonly property color tone: pinnedGroup ? root.goldTone : root.claudeTone

                  Text {
                    id: groupStar
                    visible: parent.pinnedGroup
                    anchors.left: parent.left
                    anchors.verticalCenter: groupText.verticalCenter
                    textFormat: Text.PlainText
                    text: "󰓎"
                    color: parent.tone
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                  }

                  Text {
                    id: groupText
                    anchors.left: parent.pinnedGroup ? groupStar.right : parent.left
                    anchors.leftMargin: parent.pinnedGroup ? Style.space(6) : 0
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: Style.space(4)
                    textFormat: Text.PlainText
                    text: row.modelData.header ? root.groupLabel(row.modelData.group).toUpperCase() : ""
                    color: parent.tone
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    font.letterSpacing: 1.2
                    font.bold: true
                  }

                  Rectangle {
                    anchors.left: groupText.right
                    anchors.leftMargin: Style.space(10)
                    anchors.right: parent.right
                    anchors.verticalCenter: groupText.verticalCenter
                    height: Style.spacing.hairline
                    color: Qt.rgba(parent.tone.r, parent.tone.g, parent.tone.b, 0.3)
                  }
                }

                // ---- chat row ----
                Item {
                  visible: !row.modelData.header
                  anchors.fill: parent

                  Rectangle {
                    anchors.fill: parent
                    anchors.margins: Style.space(1)
                    radius: Style.cornerRadius
                    color: row.current ? Color.menu.selectedBackground
                      : rowMouse.containsMouse ? Qt.rgba(Color.menu.text.r, Color.menu.text.g, Color.menu.text.b, 0.03)
                      : "transparent"
                  }

                  // Where the keyboard is.
                  Rectangle {
                    visible: row.current
                    anchors.left: parent.left
                    anchors.leftMargin: Style.space(1)
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(2, Style.space(3))
                    height: parent.height - Style.space(18)
                    radius: width / 2
                    color: root.accent
                  }

                  Column {
                    anchors.left: parent.left
                    anchors.leftMargin: Style.space(14)
                    anchors.right: rightSide.left
                    anchors.rightMargin: Style.space(12)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(3)

                    Item {
                      width: parent.width
                      height: titleText.implicitHeight

                      // The searched words, under a highlighter in the theme's warm color.
                      MatchMarks {
                        anchors.fill: parent
                        visible: !row.untitled && root.query !== "" && !root.deep
                        text: row.session ? row.session.title : ""
                        ranges: row.session && root.query !== "" ? Model.matchRanges(row.session.title, root.query) : []
                        font: titleText.font
                      }

                      Text {
                        id: titleText
                        width: parent.width
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        text: row.untitled ? strings.t("untitled") : row.session ? row.session.title : ""
                        color: row.current ? root.accent : Color.menu.text
                        opacity: row.untitled ? 0.55 : row.session && row.session.resumable ? 1 : 0.55
                        font.family: Style.font.family
                        font.pixelSize: root.titleSize
                        font.italic: row.untitled
                      }
                    }

                    Item {
                      width: parent.width
                      height: subtitleText.implicitHeight

                      // In a deep search, the found words in the passage.
                      MatchMarks {
                        anchors.fill: parent
                        visible: root.deep
                        text: subtitleText.text
                        ranges: root.deep ? Model.matchRanges(subtitleText.text, root.query) : []
                        font: subtitleText.font
                      }

                      Text {
                        id: subtitleText
                        width: parent.width
                        textFormat: Text.PlainText
                        // A path keeps both ends; a passage keeps its start, where the match is.
                        elide: root.deep ? Text.ElideRight : Text.ElideMiddle
                        text: row.session ? root.rowSubtitle(row.session) : ""
                        color: Color.menu.text
                        opacity: root.deep ? 0.7 : 0.45
                        font.family: Style.font.family
                        font.pixelSize: Style.font.caption
                      }
                    }
                  }

                  Row {
                    id: rightSide
                    anchors.right: parent.right
                    anchors.rightMargin: Style.space(14)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(10)

                    Text {
                      visible: row.session !== null && row.session.pinned
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      text: "󰐃"
                      color: root.claudeTone
                      font.family: Style.font.family
                      font.pixelSize: Style.font.bodySmall
                    }

                    StatusPill {
                      visible: row.session !== null && row.session.running
                      anchors.verticalCenter: parent.verticalCenter
                      text: strings.t("running")
                      tone: root.accent
                    }

                    Text {
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      text: row.session ? root.rowTime(row.session, row.modelData.group) : ""
                      color: Color.menu.text
                      opacity: 0.45
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                    }
                  }

                  MouseArea {
                    id: rowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onPositionChanged: function(m) {
                      var p = mapToItem(null, m.x, m.y)
                      if (root.pointerOrigin.x < 0) { root.pointerOrigin = p; return }
                      if (Math.abs(p.x - root.pointerOrigin.x) + Math.abs(p.y - root.pointerOrigin.y) < 4) return
                      if (root.selectedIndex !== row.modelData.sessionIndex) root.selectedIndex = row.modelData.sessionIndex
                    }
                    onClicked: function(m) {
                      root.selectedIndex = row.modelData.sessionIndex
                      if (m.button === Qt.RightButton) root.copy(row.session)
                      else root.resume(row.session)
                    }
                  }
                }
              }
            }

            EdgeFade {
              anchors.top: parent.top
              width: parent.width
              height: Style.space(18)
              visible: listView.contentY > 1
            }

            EdgeFade {
              reversed: true
              anchors.bottom: parent.bottom
              width: parent.width
              height: Style.space(18)
              visible: listView.contentY + listView.height < listView.contentHeight - 1
            }
          }

          // Status line: a transient note, or the shortcuts as keycaps.
          Item {
            width: parent.width
            height: root.hintH

            Text {
              visible: root.note.length > 0
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width
              textFormat: Text.PlainText
              elide: Text.ElideRight
              text: root.note
              color: root.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }

            // The shortcuts live behind F1; only the way there is shown.
            KeyHint {
              visible: root.note.length === 0
              anchors.verticalCenter: parent.verticalCenter
              keys: "F1"
              label: strings.t("key.help")
              opacity: 0.7
            }
          }
        }

        // ---- divider ----
        Rectangle {
          visible: root.previewShown
          width: 1
          height: parent.height
          color: Color.menu.text
          opacity: 0.12
        }

        // ---- right: the selected chat's last messages, newest at the bottom ----
        Item {
          visible: root.previewShown
          width: root.previewW
          height: parent.height

          Column {
            id: previewHeader
            width: parent.width
            spacing: Style.space(4)

            Item {
              width: parent.width
              height: root.headerH - Style.space(14)

              Text {
                anchors.left: parent.left
                anchors.right: headerPill.left
                anchors.rightMargin: Style.space(10)
                anchors.bottom: parent.bottom
                textFormat: Text.PlainText
                elide: Text.ElideRight
                text: !root.selected ? ""
                  : Model.isUntitled(root.selected) ? strings.t("untitled") : root.selected.title
                color: Color.menu.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                font.bold: true
                font.italic: root.selected !== null && Model.isUntitled(root.selected)
              }

              StatusPill {
                id: headerPill
                visible: root.selected !== null && root.selected.running
                width: visible ? implicitWidth : 0
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                text: strings.t("running")
                tone: root.accent
              }
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              elide: Text.ElideMiddle
              text: !root.selected ? ""
                : [root.selected.projectShort,
                   root.capitalized(new Date(root.selected.last).toLocaleString(root.labelLocale, "dddd d MMM, HH:mm")),
                   strings.tn("prompts", root.selected.prompts).arg(Commons.I18n.formatNumber(root.selected.prompts))].join("  ·  ")
              color: Color.menu.text
              opacity: 0.45
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }

          Rectangle {
            id: previewRule
            anchors.top: previewHeader.bottom
            anchors.topMargin: Style.space(14)
            width: parent.width
            height: Style.spacing.hairline
            color: Color.menu.text
            opacity: 0.12
          }

          Flickable {
            id: previewScroll
            anchors.top: previewRule.bottom
            anchors.topMargin: Style.space(2)
            anchors.bottom: parent.bottom
            width: parent.width
            contentWidth: width
            contentHeight: previewColumn.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            // Land on the newest message whenever a chat's preview arrives.
            onContentHeightChanged: root.landPreview()
            // A wheel or drag takes over from a glide in progress.
            onMovementStarted: previewGlide.stop()

            NumberAnimation {
              id: previewGlide
              target: previewScroll
              property: "contentY"
              duration: Style.duration(180)
              easing.type: Easing.OutCubic
            }

            Column {
              id: previewColumn
              width: previewScroll.width
              topPadding: Style.space(14)
              bottomPadding: Style.space(4)
              spacing: Style.space(14)

              // Your messages in an accent-tinted bubble on the right,
              // Claude's in a faint warm one on the left.
              Repeater {
                model: root.preview || []

                ChatBubble {
                  required property var modelData
                  width: previewColumn.width
                  message: modelData
                  claudeTone: root.claudeTone
                  query: root.previewQuery
                  markColor: root.markHex
                }
              }
            }
          }

          EdgeFade {
            anchors.top: previewScroll.top
            width: parent.width
            height: Style.space(28)
            visible: previewScroll.contentY > 1
          }

          EdgeFade {
            reversed: true
            anchors.bottom: previewScroll.bottom
            width: parent.width
            height: Style.space(20)
            visible: previewScroll.contentY + previewScroll.height < previewScroll.contentHeight - 1
          }

          Text {
            anchors.centerIn: previewScroll
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            visible: !root.preview || root.preview.length === 0
            textFormat: Text.PlainText
            text: !root.selected ? ""
              : root.preview === null ? strings.t("loading")
              : strings.t("preview.empty")
            color: Color.menu.text
            opacity: 0.4
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
        }
      }
    }
  }
}
