import QtQuick
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// One row of the list: a day header, or a chat with its title, subtitle,
// pin, open pill and time. The list's model gives modelData and index.
Item {
  id: row

  // The menu (Menu.qml) this belongs to, and its translations.
  property var menu
  property var strings
  required property var modelData
  required property int index
  readonly property var session: modelData.session || null
  readonly property bool current: !modelData.header && modelData.sessionIndex === menu.selectedIndex
  readonly property bool untitled: !modelData.header && Model.isUntitled(session)
  width: ListView.view.width
  height: modelData.header ? menu.groupH : menu.rowH

  // ---- day header: the label in the theme's warm tone, then a rule to the edge ----
  Item {
    visible: row.modelData.header
    anchors.fill: parent
    anchors.leftMargin: Style.space(14)
    anchors.rightMargin: Style.space(14)

    readonly property bool pinnedGroup: row.modelData.header && row.modelData.group.kind === "pinned"
    readonly property color tone: pinnedGroup ? menu.goldTone : menu.claudeTone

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
      text: row.modelData.header ? menu.groupLabel(row.modelData.group).toUpperCase() : ""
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
      color: menu.accent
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
          visible: !row.untitled && menu.query !== "" && !menu.deep
          text: row.session ? row.session.title : ""
          ranges: row.session && menu.query !== "" ? Model.matchRanges(row.session.title, menu.query) : []
          font: titleText.font
        }

        Text {
          id: titleText
          width: parent.width
          textFormat: Text.PlainText
          elide: Text.ElideRight
          text: row.untitled ? strings.t("untitled") : row.session ? row.session.title : ""
          color: row.current ? menu.accent : Color.menu.text
          opacity: row.untitled ? 0.55 : row.session && row.session.resumable ? 1 : 0.55
          font.family: Style.font.family
          font.pixelSize: menu.titleSize
          font.italic: row.untitled
        }
      }

      Item {
        width: parent.width
        height: subtitleText.implicitHeight

        // In a deep search, the found words in the passage.
        MatchMarks {
          anchors.fill: parent
          visible: menu.deep
          text: subtitleText.text
          ranges: menu.deep ? Model.matchRanges(subtitleText.text, menu.query) : []
          font: subtitleText.font
        }

        Text {
          id: subtitleText
          width: parent.width
          textFormat: Text.PlainText
          // A path keeps both ends; a passage keeps its start, where the match is.
          elide: menu.deep ? Text.ElideRight : Text.ElideMiddle
          text: row.session ? menu.rowSubtitle(row.session) : ""
          color: Color.menu.text
          opacity: menu.deep ? 0.7 : 0.45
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
        color: menu.claudeTone
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }

      StatusPill {
        visible: row.session !== null && row.session.running
        anchors.verticalCenter: parent.verticalCenter
        text: strings.t("running")
        tone: menu.accent
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: row.session ? menu.rowTime(row.session, row.modelData.group) : ""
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
        if (menu.pointerOrigin.x < 0) { menu.pointerOrigin = p; return }
        if (Math.abs(p.x - menu.pointerOrigin.x) + Math.abs(p.y - menu.pointerOrigin.y) < 4) return
        if (menu.selectedIndex !== row.modelData.sessionIndex) menu.selectedIndex = row.modelData.sessionIndex
      }
      onClicked: function(m) {
        menu.selectedIndex = row.modelData.sessionIndex
        if (m.button === Qt.RightButton) menu.copy(row.session)
        else menu.resume(row.session)
      }
    }
  }

}
