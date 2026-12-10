import QtQuick
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// F1: every shortcut, in two columns of short sections.
Item {
  id: view

  // The menu (Menu.qml) this belongs to, and its translations.
  property var menu
  property var strings
  // F1's screen: sections of [keys, what they do], as translation keys.
  readonly property var sections: [
    { title: "help.move", column: 0, items: [
      ["↑ ↓", "help.move.arrows"], ["PgUp PgDn", "help.move.page"], ["Tab", "help.move.tab"], ["Alt 1-9", "help.move.alt"], ["Ctrl P", "help.move.picker"], ["Click", "help.move.click"] ] },
    { title: "help.search", column: 0, items: [
      ["abc", "help.search.type"], ["@word", "help.search.folder"], ["Ctrl F", "help.search.deep"], ["Esc", "help.search.esc"] ] },
    { title: "help.chat", column: 1, items: [
      ["↵", "help.chat.resume"], ["⇧↵", "help.chat.copy"], ["Ctrl E", "help.chat.rename"], ["Ctrl S", "help.chat.pin"],
      ["Ctrl H", "help.chat.archived"], ["Ctrl R", "help.chat.reload"] ] },
    { title: "help.read", column: 1, items: [
      ["Ctrl ↑↓", "help.read.preview"], ["Ctrl O", "help.read.open"], ["PgUp PgDn", "help.read.page"], ["Home End", "help.read.ends"] ] }
  ]
  Item {
    id: help
    visible: menu.helpOpen
    anchors.fill: parent
    anchors.margins: menu.pad * 1.5
    readonly property real colW: (width - Style.space(48)) / 2
    readonly property real keyW: Style.space(118)

    Text {
      id: helpTitle
      textFormat: Text.PlainText
      text: strings.t("help.title")
      color: Color.menu.text
      font.family: Style.font.family
      font.pixelSize: Style.font.subtitle
      font.bold: true
    }

    Text {
      anchors.right: parent.right
      anchors.verticalCenter: helpTitle.verticalCenter
      textFormat: Text.PlainText
      text: strings.t("help.close")
      color: Color.menu.text
      opacity: 0.45
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }

    Rectangle {
      id: helpRule
      anchors.top: helpTitle.bottom
      anchors.topMargin: Style.space(14)
      width: parent.width
      height: Style.spacing.hairline
      color: Color.menu.text
      opacity: 0.12
    }

    Text {
      id: helpFooter
      anchors.bottom: parent.bottom
      anchors.horizontalCenter: parent.horizontalCenter
      textFormat: Text.PlainText
      text: "Claude history" + (menu.manifest && menu.manifest.version ? " " + menu.manifest.version : "")
        + "  ·  github.com/Cache21/omarchy-claude-history"
      color: Color.menu.text
      opacity: 0.35
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }

    // The sections, centered in the space between the rule and the footer.
    Item {
      id: helpBody
      anchors.top: helpRule.bottom
      anchors.bottom: helpFooter.top
      width: parent.width
    }

    Row {
      anchors.centerIn: helpBody
      spacing: Style.space(48)

      Repeater {
        model: 2

        Column {
          id: helpColumn
          required property int index
          width: help.colW
          spacing: Style.space(22)

          Repeater {
            model: view.sections.filter(function(sec) { return sec.column === helpColumn.index })

            Column {
              id: helpSection
              required property var modelData
              width: help.colW
              spacing: Style.space(9)

              // Section name, like the list's day headers.
              Item {
                width: parent.width
                height: sectionText.implicitHeight

                Text {
                  id: sectionText
                  textFormat: Text.PlainText
                  text: strings.t(helpSection.modelData.title).toUpperCase()
                  color: menu.claudeTone
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  font.letterSpacing: 1.2
                  font.bold: true
                }

                Rectangle {
                  anchors.left: sectionText.right
                  anchors.leftMargin: Style.space(10)
                  anchors.right: parent.right
                  anchors.verticalCenter: sectionText.verticalCenter
                  height: Style.spacing.hairline
                  color: Qt.rgba(menu.claudeTone.r, menu.claudeTone.g, menu.claudeTone.b, 0.3)
                }
              }

              Repeater {
                model: helpSection.modelData.items

                Row {
                  required property var modelData
                  width: help.colW
                  spacing: Style.space(14)

                  // The keycaps right-aligned in a fixed column, so descriptions line up.
                  Item {
                    width: help.keyW
                    height: Math.max(cap.implicitHeight, desc.implicitHeight)

                    KeyHint {
                      id: cap
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      keys: modelData[0]
                      label: ""
                      spacing: 0
                    }
                  }

                  Text {
                    id: desc
                    width: help.colW - help.keyW - Style.space(14)
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    text: strings.t(modelData[1])
                    color: Color.menu.text
                    opacity: 0.85
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
