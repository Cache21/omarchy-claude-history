import QtQuick
import qs.Commons
import "Model.js" as Model

// One block of a previewed message, as bin/claude-history preview cleaned it
// out of the markdown: a paragraph, heading, list item, quote, code, a display
// formula (flattened to one line) or table rows. Everything is plain text;
// code, formulas and tables sit on a faint box, quotes behind a rule.
//
// `fit` shrinks the block to its text, up to maxWidth, for a chat bubble.
// With a `query`, its words are drawn behind a highlighter: the text is then
// rich text built by Model.highlightHtml, which escapes all of it first.
Item {
  id: block

  property string kind: "p"
  property string body: ""
  property real maxWidth: Style.space(300)
  property bool fit: false
  property color foreground: Color.menu.text
  property string query: ""
  // In the reader: whole text, long code wrapped instead of cut.
  property bool full: false
  property string markColor: "#806020"

  readonly property string shown: kind === "math" ? "ƒ  " + body : body
  readonly property var marks: query !== "" ? Model.matchRanges(shown, query) : []

  readonly property bool boxed: kind === "code" || kind === "math" || kind === "table"
  readonly property real insetX: boxed ? Style.space(8) : (kind === "q" ? Style.space(10) : 0)
  readonly property real insetY: boxed ? Style.space(5) : 0

  width: fit ? Math.min(maxWidth, label.implicitWidth + insetX * 2) : maxWidth
  implicitWidth: width
  height: label.height + insetY * 2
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

  Text {
    id: label
    x: block.insetX
    y: block.insetY
    width: block.width - block.insetX * 2
    textFormat: block.marks.length ? Text.RichText : Text.PlainText
    text: block.marks.length
      ? Model.highlightHtml(block.shown, block.marks, block.markColor, block.kind === "code" || block.kind === "math")
      : block.shown
    wrapMode: block.full ? Text.WrapAtWordBoundaryOrAnywhere
      : block.kind === "code" || block.kind === "math" ? Text.NoWrap : Text.Wrap
    elide: Text.ElideRight
    maximumLineCount: block.full ? 100000 : block.kind === "code" ? 8 : block.kind === "math" ? 1 : block.kind === "h" ? 2 : 6
    color: block.foreground
    opacity: block.kind === "h" ? 1 : block.boxed || block.kind === "q" ? 0.72 : 0.88
    font.family: Style.font.family
    font.pixelSize: block.boxed ? Style.font.caption : block.kind === "h" ? Style.font.body : Style.font.bodySmall
    font.bold: block.kind === "h"
    font.italic: block.kind === "math"
  }
}
