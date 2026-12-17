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
  // For the components: an id isn't visible across files.
  readonly property var translations: strings
  property bool contextApplied: false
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
    projectPicker.input.text = ""
    root.pickerIndex = 0
    // Start on the tab already shown, so Enter alone changes nothing.
    var items = Model.pickProjects(root.tabs, "")
    for (var i = 0; i < items.length; i++) if (items[i].index === root.tabIndex) root.pickerIndex = i
    root.pickerOpen = true
    Qt.callLater(function() { projectPicker.input.forceActiveFocus() })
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

  // Preview of the selected chat, cached until its transcript changes
  // (Model.previewKey); each list reload drops what no longer matches.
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
  // A chat is one line; the selected one has a second for its folder and prompts.
  readonly property int rowH: Math.max(Style.space(36), titleSize + Style.space(16))
  readonly property int rowOpenH: titleSize + Style.font.caption + Style.space(20)
  readonly property int groupH: Style.font.caption + Style.space(16)
  readonly property int headerH: Math.max(Style.space(34), Style.font.subtitle + Style.space(18))
  readonly property int tabsH: Style.font.bodySmall + Style.space(18)
  readonly property int listH: 11 * rowH + rowOpenH + 3 * groupH
  readonly property int leftW: Math.min(Style.space(480), win.width - Style.space(80))
  // The preview gets the wider side: it holds code and tables.
  readonly property int previewW: Style.space(560)
  readonly property bool previewShown: win.width > (leftW + previewW + Style.space(160))

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // Code takes its colors from the theme's own terminal palette, the one its
  // terminal and editor use; read again whenever the theme changes.
  Commons.WatchedFile { id: themePalette; path: Commons.Color.currentThemePath + "/colors.toml" }
  function hexOf(c) {
    function h(v) { var x = Math.round(v * 255).toString(16); return x.length < 2 ? "0" + x : x }
    return "#" + h(c.r) + h(c.g) + h(c.b)
  }
  readonly property var syntax: Model.themeSyntax(themePalette.text, {
    red: hexOf(Commons.Color.urgent), yellow: hexOf(Commons.Color.warning), green: hexOf(root.accent),
    magenta: hexOf(root.claudeTone), orange: hexOf(root.claudeTone), cyan: hexOf(root.accent), blue: hexOf(root.accent)
  })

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
    root.contextApplied = false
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

  // Read the list once at startup, so even the first opening has it.
  Component.onCompleted: if (!listProc.running) listProc.running = true

  // The terminal's project tab, once per opening. The list kept from last
  // time is enough, so it doesn't wait for the fresh one; only a project
  // that list doesn't know yet waits for it.
  function applyContext() {
    if (root.contextApplied || root.contextPending || !root.loaded) return
    var project = Model.projectForFolder(root.tabs.slice(1), root.terminalFolder, root.home)
    if (project === "") {
      var folder = root.terminalFolder
      if (folder === "" || !root.listPending) root.contextApplied = true
      return
    }
    root.contextApplied = true
    if (root.query !== "") return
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
    var kids = previewPane.column.children
    for (var i = 0; i < kids.length; i++) {
      if (kids[i].isHit) {
        var max = Math.max(0, previewPane.scroll.contentHeight - previewPane.scroll.height)
        previewPane.scroll.contentY = Math.max(0, Math.min(max, kids[i].y - Style.space(12)))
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
    var max = Math.max(0, previewPane.scroll.contentHeight - previewPane.scroll.height)
    var from = previewPane.glide.running ? previewPane.glide.to : previewPane.scroll.contentY
    var to = Math.max(0, Math.min(max, from + direction * previewPane.scroll.height * 0.6))
    previewPane.glide.stop()
    if (Math.abs(to - previewPane.scroll.contentY) < 1) return
    previewPane.glide.from = previewPane.scroll.contentY
    previewPane.glide.to = to
    previewPane.glide.start()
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
    readerView.glide.stop()
    var data = root.readerData || []
    for (var i = 0; i < data.length; i++)
      if (data[i].hit) {
        readerView.list.positionViewAtIndex(i, ListView.Beginning)
        readerView.list.contentY = Math.max(readerView.list.originY, readerView.list.contentY - Style.space(24))
        return
      }
    readerView.list.positionViewAtEnd()
  }

  // A message's time in the reader; with its day when that changed.
  function messageTime(ts, prev) {
    var d = new Date(ts)
    var sameDay = prev && prev.ts && new Date(prev.ts).toDateString() === d.toDateString()
    return sameDay ? d.toLocaleTimeString(root.labelLocale, "HH:mm")
      : root.capitalized(d.toLocaleString(root.labelLocale, "ddd d MMM, HH:mm"))
  }

  function scrollReader(delta) {
    var top = readerView.list.originY
    var max = top + Math.max(0, readerView.list.contentHeight - readerView.list.height)
    var from = readerView.glide.running ? readerView.glide.to : readerView.list.contentY
    var to = Math.max(top, Math.min(max, from + delta))
    readerView.glide.stop()
    if (Math.abs(to - readerView.list.contentY) < 1) return
    readerView.glide.from = readerView.list.contentY
    readerView.glide.to = to
    readerView.glide.start()
  }

  function readerKey(e) {
    var ctrl = !!(e.modifiers & Qt.ControlModifier)
    var key = e.key
    var line = Style.space(60), page = readerView.list.height * 0.85
    if (key === Qt.Key_Escape || (ctrl && key === Qt.Key_O)) root.readerOpen = false
    else if (key === Qt.Key_Down || (ctrl && (key === Qt.Key_J || key === Qt.Key_N))) root.scrollReader(line)
    else if (key === Qt.Key_Up || (ctrl && (key === Qt.Key_K || key === Qt.Key_P))) root.scrollReader(-line)
    else if (key === Qt.Key_PageDown || key === Qt.Key_Space) root.scrollReader(page)
    else if (key === Qt.Key_PageUp) root.scrollReader(-page)
    else if (key === Qt.Key_Home) { readerView.glide.stop(); readerView.list.positionViewAtBeginning() }
    else if (key === Qt.Key_End) { readerView.glide.stop(); readerView.list.positionViewAtEnd() }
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
    var key = Model.previewKey(s, q)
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
    previewPane.glide.stop()
    if (root.previewQuery) root.revealHit()
    else previewPane.scroll.contentY = Math.max(0, previewPane.scroll.contentHeight - previewPane.scroll.height)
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
      if (code === 0) root.previewCache = Model.prunePreviews(root.previewCache, root.sessions)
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
      height: Math.min(root.pad * 2 + root.headerH + root.tabsH + root.listH + Style.space(8) * 2,
                       win.height * 0.82)
      anchors.centerIn: parent
      color: Color.menu.background
      border.color: Color.menu.border
      border.width: Math.max(1, Style.normalBorderWidth)
      radius: Style.cornerRadius

      MouseArea { anchors.fill: parent; onClicked: {} }

      // ---- Ctrl+P: the project picker, over the list ----
      ProjectPicker { id: projectPicker; anchors.fill: parent; z: 19; menu: root; strings: root.translations }

      // ---- F1: every shortcut, in two columns of short sections ----
      HelpScreen { anchors.fill: parent; menu: root; strings: root.translations }

      // ---- reader: the whole chat, in the preview's bubbles ----
      ReaderView { id: readerView; anchors.fill: parent; menu: root; strings: root.translations }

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

            // A quiet filled field; in message search or renaming it takes a
            // warm tint, so the mode shows.
            Rectangle {
              anchors.fill: parent
              anchors.leftMargin: -Style.space(10)
              anchors.rightMargin: -Style.space(10)
              radius: Style.cornerRadius
              readonly property color tone: root.deep || root.renaming ? root.claudeTone : Color.menu.text
              color: Qt.rgba(tone.r, tone.g, tone.b, root.deep || root.renaming ? 0.12 : 0.06)
            }

            Text {
              id: searchIcon
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: root.renaming ? "󰏫" : root.deep ? "󰍉" : "󱅳"
              color: root.renaming || root.deep ? root.claudeTone : Color.menu.text
              opacity: root.renaming || root.deep ? 1 : 0.5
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

          // The chats, under day headers.
          Item {
            width: parent.width
            height: parent.height - root.headerH - root.tabsH - parent.spacing * 2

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

              delegate: SessionRow { menu: root; strings: root.translations }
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

            // A passing note (copied, pinned, …), floating over the list's foot.
            Rectangle {
              visible: root.note.length > 0
              anchors.bottom: parent.bottom
              anchors.bottomMargin: Style.space(8)
              anchors.horizontalCenter: parent.horizontalCenter
              width: Math.min(parent.width - Style.space(16), noteText.implicitWidth + Style.space(28))
              height: noteText.implicitHeight + Style.space(12)
              radius: height / 2
              color: Qt.tint(Color.menu.background, Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.16))
              border.width: Style.spacing.hairline
              border.color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.4)

              Text {
                id: noteText
                anchors.centerIn: parent
                width: Math.min(implicitWidth, parent.width - Style.space(28))
                textFormat: Text.PlainText
                elide: Text.ElideRight
                text: root.note
                color: root.accent
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
            }

            // Without the preview, the way to the shortcuts sits here.
            HelpButton {
              visible: !root.previewShown && root.note.length === 0
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              anchors.margins: Style.space(6)
              menu: root
              label: strings.t("help.title")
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
        PreviewPane {
          id: previewPane
          visible: root.previewShown
          width: root.previewW
          height: parent.height
          menu: root
          strings: root.translations
        }
      }
    }
  }
}
