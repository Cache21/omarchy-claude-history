import QtQuick
import qs.Commons

// A small round "?" that opens the shortcuts screen (F1).
Item {
  id: button

  property var menu
  property string label: ""

  implicitWidth: Style.space(26)
  implicitHeight: Style.space(26)

  Rectangle {
    anchors.fill: parent
    radius: width / 2
    color: mouse.containsMouse ? Qt.rgba(Color.menu.text.r, Color.menu.text.g, Color.menu.text.b, 0.08) : "transparent"
    border.width: Style.spacing.hairline
    border.color: Qt.rgba(Color.menu.text.r, Color.menu.text.g, Color.menu.text.b, 0.22)
  }

  Text {
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: "?"
    color: Color.menu.text
    opacity: 0.6
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
    font.bold: true
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: button.menu.helpOpen = true
  }

  Accessible.role: Accessible.Button
  Accessible.name: button.label
}
