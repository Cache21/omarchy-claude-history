import QtQuick
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// Ctrl+O: the whole chat across the card, in the preview's bubbles. The menu
// owns its data (readerData, readerSession, readerQuery) and its keys.
Item {
  id: view

  // The menu (Menu.qml) this belongs to, and its translations.
  property var menu
  property var strings
  property alias list: readerList
  property alias glide: readerGlide

  Item {
    id: reader
    visible: menu.readerOpen && !menu.helpOpen
    anchors.fill: parent
    anchors.margins: menu.pad
    readonly property real column: Math.min(width, Style.space(820))

    Column {
      id: readerHeader
      anchors.horizontalCenter: parent.horizontalCenter
      width: reader.column
      spacing: Style.space(4)

      Item {
        width: parent.width
        height: menu.headerH - Style.space(14)

        Text {
          anchors.left: parent.left
          anchors.right: readerPill.left
          anchors.rightMargin: Style.space(10)
          anchors.bottom: parent.bottom
          textFormat: Text.PlainText
          elide: Text.ElideRight
          text: !menu.readerSession ? ""
            : Model.isUntitled(menu.readerSession) ? strings.t("untitled") : menu.readerSession.title
          color: Color.menu.text
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }

        StatusPill {
          id: readerPill
          visible: menu.readerSession !== null && menu.readerSession.running
          width: visible ? implicitWidth : 0
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          text: strings.t("running")
          tone: menu.accent
        }
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        elide: Text.ElideMiddle
        text: !menu.readerSession ? ""
          : [menu.readerSession.projectShort,
             menu.capitalized(new Date(menu.readerSession.last).toLocaleString(menu.labelLocale, "dddd d MMM, HH:mm")),
             strings.tn("messages", (menu.readerData || []).length).arg(Commons.I18n.formatNumber((menu.readerData || []).length))].join("  ·  ")
        color: Color.menu.text
        opacity: 0.45
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
    }

    Rectangle {
      id: readerRule
      anchors.top: readerHeader.bottom
      anchors.topMargin: Style.space(14)
      anchors.horizontalCenter: parent.horizontalCenter
      width: reader.column
      height: Style.spacing.hairline
      color: Color.menu.text
      opacity: 0.12
    }

    ListView {
      id: readerList
      anchors.top: readerRule.bottom
      anchors.bottom: parent.bottom
      anchors.horizontalCenter: parent.horizontalCenter
      width: reader.column
      clip: true
      spacing: 0
      boundsBehavior: Flickable.StopAtBounds
      model: menu.readerData || []
      header: Item { width: 1; height: Style.space(14) }
      footer: Item { width: 1; height: Style.space(6) }
      onMovementStarted: readerGlide.stop()

      // Who and when above each change of speaker; the same speaker's
      // messages in a row sit closer, without repeating it.
      delegate: Column {
        id: readerItem
        required property var modelData
        required property int index
        readonly property var prev: index > 0 && menu.readerData ? menu.readerData[index - 1] : null
        readonly property bool newSpeaker: !prev || prev.role !== modelData.role
        readonly property bool mine: modelData.role === "user"
        width: readerList.width
        topPadding: index === 0 ? 0 : newSpeaker ? Style.space(18) : Style.space(6)
        spacing: Style.space(5)

        Text {
          visible: readerItem.newSpeaker
          width: parent.width
          horizontalAlignment: readerItem.mine ? Text.AlignRight : Text.AlignLeft
          textFormat: Text.PlainText
          text: (readerItem.mine ? strings.t("you") : "Claude")
            + (readerItem.modelData.ts ? "  ·  " + menu.messageTime(readerItem.modelData.ts, readerItem.prev) : "")
          color: readerItem.mine ? menu.accent : menu.claudeTone
          opacity: 0.8
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
        }

        ChatBubble {
          width: parent.width
          message: readerItem.modelData
          full: true
          claudeTone: menu.claudeTone
          query: menu.readerQuery
          markColor: menu.markHex
        }
      }

      NumberAnimation {
        id: readerGlide
        target: readerList
        property: "contentY"
        duration: Style.duration(180)
        easing.type: Easing.OutCubic
      }
    }

    EdgeFade {
      anchors.top: readerList.top
      anchors.horizontalCenter: parent.horizontalCenter
      width: reader.column
      height: Style.space(28)
      visible: !readerList.atYBeginning
    }

    EdgeFade {
      reversed: true
      anchors.bottom: readerList.bottom
      anchors.horizontalCenter: parent.horizontalCenter
      width: reader.column
      height: Style.space(20)
      visible: !readerList.atYEnd
    }

    Text {
      anchors.centerIn: readerList
      visible: !menu.readerData || menu.readerData.length === 0
      textFormat: Text.PlainText
      text: menu.readerData === null ? strings.t("loading") : strings.t("preview.empty")
      color: Color.menu.text
      opacity: 0.4
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
    }

  }
}
