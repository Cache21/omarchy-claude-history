import QtQuick
import qs.Commons

// One shortcut in the hint line: the key drawn as a small keycap, then what it does.
Row {
  id: hint

  property string keys: ""
  property string label: ""
  property color foreground: Color.menu.text

  spacing: Style.space(6)

  Rectangle {
    anchors.verticalCenter: parent.verticalCenter
    width: keyText.implicitWidth + Style.space(10)
    height: keyText.implicitHeight + Style.space(2)
    radius: Style.cornerRadius
    color: Qt.rgba(hint.foreground.r, hint.foreground.g, hint.foreground.b, 0.06)
    border.width: Style.spacing.hairline
    border.color: Qt.rgba(hint.foreground.r, hint.foreground.g, hint.foreground.b, 0.22)

    Text {
      id: keyText
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: hint.keys
      color: hint.foreground
      opacity: 0.8
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
  }

  Text {
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: hint.label
    color: hint.foreground
    opacity: 0.5
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
  }
}
