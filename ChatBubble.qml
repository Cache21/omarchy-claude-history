import QtQuick
import qs.Commons
import qs.Commons as Commons

// One message as a chat bubble: yours in an accent tint on the right, Claude's
// in a faint warm one on the left. Used by the preview and by the reader.
// `hit` messages (where a message search landed) are outlined in the
// highlighter's color; `query` highlights its words inside the blocks.
Item {
  id: msg

  property var message: null
  property color claudeTone: Commons.Color.warning
  property string query: ""
  property string markColor: "#806020"
  // Whole messages: no line limits, long code wraps.
  property bool full: false

  readonly property bool mine: !!message && message.role === "user"
  readonly property bool isHit: !!message && message.hit === true
  readonly property real bubblePad: Style.space(10)

  height: bubble.height

  Rectangle {
    id: bubble
    readonly property color tone: msg.mine ? Commons.Color.accent : msg.claudeTone
    anchors.right: msg.mine ? parent.right : undefined
    anchors.left: msg.mine ? undefined : parent.left
    width: blocksColumn.implicitWidth + msg.bubblePad * 2
    height: blocksColumn.implicitHeight + msg.bubblePad * 2
    radius: Style.cornerRadius
    color: Qt.rgba(tone.r, tone.g, tone.b, msg.mine ? 0.16 : 0.09)
    border.width: msg.isHit ? Math.max(2, Style.spacing.hairline * 2) : Style.spacing.hairline
    border.color: msg.isHit ? Commons.Color.warning
      : Qt.rgba(tone.r, tone.g, tone.b, msg.mine ? 0.35 : 0.22)

    Column {
      id: blocksColumn
      x: msg.bubblePad
      y: msg.bubblePad
      spacing: Style.space(6)

      Repeater {
        model: msg.message ? msg.message.blocks : []

        PreviewBlock {
          required property var modelData
          kind: modelData.t
          body: modelData.x
          lang: modelData.l || ""
          header: modelData.h === true
          stringTone: msg.claudeTone
          query: msg.query
          markColor: msg.markColor
          full: msg.full
          fit: true
          // Yours narrower, so the two sides stay apart.
          maxWidth: msg.width * (msg.mine ? 0.82 : 0.92) - msg.bubblePad * 2
        }
      }
    }
  }
}
