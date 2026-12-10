import QtQuick
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// The selected chat's last messages beside the list, newest at the bottom:
// a header, then the bubbles in a scroll the menu glides with Ctrl+Up/Down.
Item {
  id: pane

  // The menu (Menu.qml) this belongs to, and its translations.
  property var menu
  property var strings
  property alias scroll: previewScroll
  property alias glide: previewGlide
  property alias column: previewColumn


  Column {
    id: previewHeader
    width: parent.width
    spacing: Style.space(4)

    Item {
      width: parent.width
      height: menu.headerH - Style.space(14)

      Text {
        anchors.left: parent.left
        anchors.right: headerPill.left
        anchors.rightMargin: Style.space(10)
        anchors.bottom: parent.bottom
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: !menu.selected ? ""
          : Model.isUntitled(menu.selected) ? strings.t("untitled") : menu.selected.title
        color: Color.menu.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        font.bold: true
        font.italic: menu.selected !== null && Model.isUntitled(menu.selected)
      }

      StatusPill {
        id: headerPill
        visible: menu.selected !== null && menu.selected.running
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
      text: !menu.selected ? ""
        : [menu.selected.projectShort,
           menu.capitalized(new Date(menu.selected.last).toLocaleString(menu.labelLocale, "dddd d MMM, HH:mm")),
           strings.tn("prompts", menu.selected.prompts).arg(Commons.I18n.formatNumber(menu.selected.prompts))].join("  ·  ")
      color: Color.menu.text
      opacity: 0.45
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
  }

  Rectangle {
    id: previewRule
    anchors.top: previewHeader.bottom
    anchors.topMargin: Style.space(14)
    width: parent.width
    height: Style.spacing.hairline
    color: Color.menu.text
    opacity: 0.12
  }

  Flickable {
    id: previewScroll
    anchors.top: previewRule.bottom
    anchors.topMargin: Style.space(2)
    anchors.bottom: parent.bottom
    width: parent.width
    contentWidth: width
    contentHeight: previewColumn.implicitHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    // Land on the newest message whenever a chat's preview arrives.
    onContentHeightChanged: menu.landPreview()
    // A wheel or drag takes over from a glide in progress.
    onMovementStarted: previewGlide.stop()

    NumberAnimation {
      id: previewGlide
      target: previewScroll
      property: "contentY"
      duration: Style.duration(180)
      easing.type: Easing.OutCubic
    }

    Column {
      id: previewColumn
      width: previewScroll.width
      topPadding: Style.space(14)
      bottomPadding: Style.space(4)
      spacing: Style.space(14)

      // Your messages in an accent-tinted bubble on the right,
      // Claude's in a faint warm one on the left.
      Repeater {
        model: menu.preview || []

        ChatBubble {
          required property var modelData
          width: previewColumn.width
          message: modelData
          claudeTone: menu.claudeTone
          query: menu.previewQuery
          markColor: menu.markHex
        }
      }
    }
  }

  EdgeFade {
    anchors.top: previewScroll.top
    width: parent.width
    height: Style.space(28)
    visible: previewScroll.contentY > 1
  }

  EdgeFade {
    reversed: true
    anchors.bottom: previewScroll.bottom
    width: parent.width
    height: Style.space(20)
    visible: previewScroll.contentY + previewScroll.height < previewScroll.contentHeight - 1
  }

  Text {
    anchors.centerIn: previewScroll
    width: parent.width
    horizontalAlignment: Text.AlignHCenter
    wrapMode: Text.Wrap
    visible: !menu.preview || menu.preview.length === 0
    textFormat: Text.PlainText
    text: !menu.selected ? ""
      : menu.preview === null ? strings.t("loading")
      : strings.t("preview.empty")
    color: Color.menu.text
    opacity: 0.4
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

}
