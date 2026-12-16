import QtQuick
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// One block of a message, as bin/claude-history cleaned it out of the
// markdown: a paragraph, heading, list item, quote, code, a display formula
// (flattened to one line) or a table. Code, formulas and tables sit on a faint
// box, quotes behind a rule.
//
// Bold, italic and `code` inside the text, each kind of word in code,
// table cells and a search's highlighted words are drawn as rich text built by
// Model.blockHtml, which escapes every character of the message first; a block
// with none of those stays plain text.
//
// `fit` shrinks the block to its text, up to maxWidth, for a chat bubble.
Item {
  id: block

  property string kind: "p"
  property string body: ""
  // Code: its fence's language, shown in the box's corner. Table: whether
  // the first row is a header.
  property string lang: ""
  property bool header: false
  property real maxWidth: Style.space(300)
  property bool fit: false
  property color foreground: Color.menu.text
  property string query: ""
  // In the reader: whole text, long code wrapped instead of cut.
  property bool full: false
  property string markColor: "#806020"
  // Strings in code take Claude's warm tone.
  property color stringTone: Commons.Color.warning

  readonly property bool boxed: kind === "code" || kind === "math" || kind === "table"
  readonly property bool showLang: kind === "code" && lang !== ""
  readonly property real insetX: boxed ? Style.space(8) : (kind === "q" ? Style.space(10) : 0)
  readonly property real insetY: boxed ? Style.space(5) : 0
  readonly property real langH: showLang ? langLabel.implicitHeight + Style.space(3) : 0

  // Colors for the rich text, solid hex over the card's background.
  function hexOf(c) { return Qt.tint(Color.menu.background, c).toString().slice(0, 7) }
  // Each kind of code (keyword, string, number…) in its color from the
  // theme's palette; strings fall back to Claude's tone without one.
  property var syntax: ({})
  readonly property var colors: {
    var c = {
      mark: markColor,
      chip: hexOf(Qt.rgba(foreground.r, foreground.g, foreground.b, 0.13)),
      comment: hexOf(Qt.rgba(foreground.r, foreground.g, foreground.b, 0.5)),
      string: hexOf(Qt.rgba(stringTone.r, stringTone.g, stringTone.b, 0.9))
    }
    for (var k in syntax) if (k !== "mark" && k !== "chip" && k !== "comment") c[k] = syntax[k]
    return c
  }
  readonly property var rich: Model.blockHtml(kind, body, lang, header, query, colors)

  width: fit ? Math.min(maxWidth, Math.max(label.implicitWidth, showLang ? langLabel.implicitWidth : 0) + insetX * 2) : maxWidth
  implicitWidth: width
  height: label.height + insetY * 2 + langH
  implicitHeight: height

  Rectangle {
    visible: block.boxed
    anchors.fill: parent
    radius: Style.cornerRadius
    color: Qt.rgba(block.foreground.r, block.foreground.g, block.foreground.b, 0.07)
  }

  Rectangle {
    visible: block.kind === "q"
    width: Style.space(2)
    height: parent.height
    color: Qt.rgba(block.foreground.r, block.foreground.g, block.foreground.b, 0.3)
  }

  // The code's language, small, at the top of its box.
  Text {
    id: langLabel
    visible: block.showLang
    x: block.insetX
    y: block.insetY
    textFormat: Text.PlainText
    text: block.lang
    color: block.foreground
    opacity: 0.4
    font.family: Style.font.family
    font.pixelSize: Math.round(Style.font.caption * 0.9)
    font.letterSpacing: 0.6
  }

  Text {
    id: label
    x: block.insetX
    y: block.insetY + block.langH
    width: block.width - block.insetX * 2
    textFormat: block.rich !== null ? Text.RichText : Text.PlainText
    text: block.rich !== null ? block.rich : Model.plainOf(block.kind, block.body)
    wrapMode: block.full ? Text.WrapAtWordBoundaryOrAnywhere
      : block.kind === "code" || block.kind === "math" ? Text.NoWrap : Text.Wrap
    elide: Text.ElideRight
    maximumLineCount: block.full || block.kind === "table" ? 100000 : block.kind === "code" ? 8
      : block.kind === "math" ? 1 : block.kind === "h" ? 2 : 6
    color: block.foreground
    opacity: block.kind === "h" ? 1 : block.boxed || block.kind === "q" ? 0.78 : 0.88
    font.family: Style.font.family
    font.pixelSize: block.boxed ? Style.font.caption : block.kind === "h" ? Style.font.body : Style.font.bodySmall
    font.bold: block.kind === "h"
    font.italic: block.kind === "math"
  }
}
