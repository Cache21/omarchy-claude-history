import QtQuick
import qs.Commons

// A small outlined tag, like "● open" beside a chat that is running.
Rectangle {
  id: pill

  property string text: ""
  property color tone: Color.menu.selectedText

  implicitWidth: label.implicitWidth + Style.space(12)
  implicitHeight: label.implicitHeight + Style.space(4)
  width: implicitWidth
  height: implicitHeight
  radius: Style.cornerRadius
  color: Qt.rgba(tone.r, tone.g, tone.b, 0.1)
  border.width: Style.spacing.hairline
  border.color: Qt.rgba(tone.r, tone.g, tone.b, 0.45)

  Text {
    id: label
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: "● " + pill.text
    color: pill.tone
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
  }
}
