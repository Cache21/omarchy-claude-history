import QtQuick
import qs.Commons
import qs.Commons as Commons

// One message. Yours sit in an accent-tinted bubble on the right; Claude's
// read as plain text on the left, under its name (showLabel) or beside a time
// the reader puts in its gutter. Used by the preview and by the reader.
// `hit` messages (where a message search landed) are outlined in the
// highlighter's color; `query` highlights its words inside the blocks.
Item {
  id: msg

  property var message: null
  property color claudeTone: Commons.Color.warning
  property string query: ""
  property string markColor: "#806020"
  // Colors for each kind of code, from the theme's palette.
  property var syntax: ({})
  // Whole messages: no line limits, long code wraps.
  property bool full: false
  // "Claude" above Claude's messages.
  property bool showLabel: true

  readonly property bool mine: !!message && message.role === "user"
  readonly property bool isHit: !!message && message.hit === true
  readonly property real bubblePad: Style.space(10)
  // Claude's text has no bubble, unless a search landed on it.
  readonly property real pad: mine || isHit ? bubblePad : 0
  readonly property bool labelShown: !mine && showLabel
  readonly property real labelH: labelShown ? claudeLabel.implicitHeight + Style.space(5) : 0

  height: labelH + bubble.height

  Text {
    id: claudeLabel
    visible: msg.labelShown
    textFormat: Text.PlainText
    text: "Claude"
    color: msg.claudeTone
    font.family: Style.font.family
    font.pixelSize: Math.round(Style.font.caption * 0.95)
    font.letterSpacing: 0.4
  }

  Rectangle {
    id: bubble
    readonly property color tone: Commons.Color.accent
    y: msg.labelH
    anchors.right: msg.mine ? parent.right : undefined
    anchors.left: msg.mine ? undefined : parent.left
    width: blocksColumn.implicitWidth + msg.pad * 2
    height: blocksColumn.implicitHeight + msg.pad * 2
    radius: Style.cornerRadius
    readonly property color hitTone: Commons.Color.warning
    color: msg.mine ? Qt.rgba(tone.r, tone.g, tone.b, 0.16)
      : msg.isHit ? Qt.rgba(hitTone.r, hitTone.g, hitTone.b, 0.06) : "transparent"
    // Where a message search landed: outlined in the highlighter's color.
    border.width: msg.isHit ? Math.max(2, Style.spacing.hairline * 2) : msg.mine ? Style.spacing.hairline : 0
    border.color: msg.isHit ? hitTone : Qt.rgba(tone.r, tone.g, tone.b, 0.3)

    Column {
      id: blocksColumn
      x: msg.pad
      y: msg.pad
      spacing: Style.space(8)

      Repeater {
        model: msg.message ? msg.message.blocks : []

        PreviewBlock {
          required property var modelData
          kind: modelData.t
          body: modelData.x
          lang: modelData.l || ""
          header: modelData.h === true
          stringTone: msg.claudeTone
          syntax: msg.syntax
          query: msg.query
          markColor: msg.markColor
          full: msg.full
          fit: msg.mine
          // Yours narrower, so the two sides stay apart.
          maxWidth: msg.mine ? msg.width * 0.82 - msg.pad * 2 : msg.width - msg.pad * 2
        }
      }
    }
  }
}
