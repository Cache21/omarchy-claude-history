import QtQuick
import qs.Commons
import qs.Commons as Commons

// Highlighter marks behind the searched words of a title. Drawn as boxes
// measured against the title's own font rather than as markup in the text, so
// the title stays plain text. Placed under a Text of the same font and width;
// marks past the elided end are clipped away.
Item {
  id: marks

  property string text: ""
  property var ranges: []
  property font font
  property color color: Commons.Color.warning
  property real strength: 0.38

  clip: true

  Repeater {
    model: marks.ranges

    Rectangle {
      required property var modelData

      TextMetrics { id: before; font: marks.font; text: marks.text.slice(0, modelData.start) }
      TextMetrics { id: match; font: marks.font; text: marks.text.slice(modelData.start, modelData.end) }

      x: before.advanceWidth - Style.space(1)
      width: match.advanceWidth + Style.space(2)
      anchors.verticalCenter: parent.verticalCenter
      height: match.height + Style.space(2)
      radius: Math.min(Style.cornerRadius, Style.space(3))
      color: Qt.rgba(marks.color.r, marks.color.g, marks.color.b, marks.strength)
    }
  }
}
