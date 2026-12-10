import QtQuick
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// Ctrl+P: a small list of every project over the menu, filtered as you type.
// The menu owns its state (pickerOpen, pickerQuery, pickerIndex, pickerItems).
Item {
  id: view

  // The menu (Menu.qml) this belongs to, and its translations.
  property var menu
  property var strings
  property alias input: pickerInput
  visible: menu.pickerOpen

  MouseArea {
    anchors.fill: parent
    z: 19
    visible: menu.pickerOpen
    onClicked: menu.closePicker()
  }

  Rectangle {
    anchors.fill: parent
    z: 19
    visible: menu.pickerOpen
    radius: Style.cornerRadius
    color: Qt.rgba(Color.menu.background.r, Color.menu.background.g, Color.menu.background.b, 0.6)
  }

  Rectangle {
    id: picker
    z: 20
    visible: menu.pickerOpen
    width: Math.min(parent.width - menu.pad * 2, Style.space(520))
    height: pickerColumn.implicitHeight + Style.space(12) * 2
    anchors.horizontalCenter: parent.horizontalCenter
    y: menu.pad + Style.space(30)
    radius: Style.cornerRadius
    color: Color.menu.background
    border.width: Math.max(1, Style.spacing.hairline)
    border.color: Qt.rgba(menu.accent.r, menu.accent.g, menu.accent.b, 0.55)

    MouseArea { anchors.fill: parent; onClicked: {} }

    Column {
      id: pickerColumn
      x: Style.space(12)
      y: Style.space(12)
      width: parent.width - Style.space(24)
      spacing: Style.space(6)

      Item {
        width: parent.width
        height: menu.headerH - Style.space(16)

        Text {
          id: pickerIcon
          anchors.left: parent.left
          anchors.leftMargin: Style.space(4)
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: "󰉋"
          color: menu.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        TextInput {
          id: pickerInput
          anchors.left: pickerIcon.right
          anchors.leftMargin: Style.space(10)
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          color: Color.menu.text
          selectionColor: menu.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          clip: true
          Keys.priority: Keys.BeforeItem
          Keys.onPressed: function(e) { menu.pickerKey(e) }
          onTextChanged: { menu.pickerQuery = text; menu.pickerIndex = 0 }

          Text {
            visible: pickerInput.text.length === 0
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: strings.t("picker.placeholder")
            color: Color.menu.text
            opacity: 0.35
            font: pickerInput.font
          }
        }

        Rectangle {
          anchors.bottom: parent.bottom
          width: parent.width
          height: Math.max(2, Style.spacing.hairline * 2)
          radius: height / 2
          color: menu.accent
          opacity: pickerInput.text.length > 0 ? 0.85 : 0.3
        }
      }

      ListView {
        id: pickerList
        width: parent.width
        height: Math.min(contentHeight, Style.space(40) * 9)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: menu.pickerItems
        currentIndex: menu.pickerIndex
        onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)

        delegate: Rectangle {
          id: pickRow
          required property var modelData
          required property int index
          readonly property bool current: index === menu.pickerIndex
          readonly property bool shownNow: modelData.index === menu.tabIndex
          width: pickerList.width
          height: Style.space(40)
          radius: Style.cornerRadius
          color: current ? Qt.rgba(menu.accent.r, menu.accent.g, menu.accent.b, 0.16) : "transparent"

          Rectangle {
            visible: pickRow.current
            width: Style.space(3)
            height: parent.height - Style.space(12)
            anchors.verticalCenter: parent.verticalCenter
            radius: width / 2
            color: menu.accent
          }

          Column {
            anchors.left: parent.left
            anchors.leftMargin: Style.space(14)
            anchors.right: pickMeta.left
            anchors.rightMargin: Style.space(12)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(1)

            Text {
              width: parent.width
              textFormat: Text.PlainText
              elide: Text.ElideRight
              text: pickRow.modelData.index === 0 ? strings.t("tab.all") : pickRow.modelData.tab.label
              color: pickRow.current ? menu.accent : Color.menu.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: pickRow.shownNow
            }

            Text {
              visible: pickRow.modelData.index !== 0
              width: parent.width
              textFormat: Text.PlainText
              elide: Text.ElideMiddle
              text: pickRow.modelData.tab.short || ""
              color: Color.menu.text
              opacity: 0.4
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }

          Row {
            id: pickMeta
            anchors.right: parent.right
            anchors.rightMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(12)

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: menu.agoText(pickRow.modelData.tab.last)
              color: Color.menu.text
              opacity: 0.4
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: strings.tn("count", pickRow.modelData.tab.count).arg(Commons.I18n.formatNumber(pickRow.modelData.tab.count))
              color: Color.menu.text
              opacity: 0.6
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }

          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            onEntered: menu.pickerIndex = pickRow.index
            onClicked: menu.choosePicked(pickRow.index)
          }
        }
      }

      Text {
        visible: menu.pickerItems.length === 0
        width: parent.width
        height: Style.space(40)
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: strings.t("noMatches")
        color: Color.menu.text
        opacity: 0.4
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
    }
  }
}
