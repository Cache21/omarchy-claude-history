import QtQuick
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// Ctrl+O: the whole chat across the card, read like a document. Times sit in
// a gutter on the left (in Claude's tone for its messages, faint for yours),
// Claude's text runs as prose, yours in bubbles; a map of the chat on the
// right edge shows where you are and where a search landed. The menu owns its
// data (readerData, readerSession, readerQuery) and its keys.
Item {
  id: view

  // The menu (Menu.qml) this belongs to, and its translations.
  property var menu
  property var strings
  property alias list: readerList
  property alias glide: readerGlide

  readonly property int count: (menu.readerData || []).length

  Item {
    id: reader
    visible: menu.readerOpen && !menu.helpOpen
    anchors.fill: parent
    anchors.margins: menu.pad

    // ---- header: back, title and details, resume ----
    Item {
      id: readerHeader
      width: parent.width
      height: Math.max(backButton.height, titleColumn.implicitHeight, resumeButton.height)

      Rectangle {
        id: backButton
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(30)
        height: width
        radius: Style.cornerRadius
        color: Qt.rgba(Color.menu.text.r, Color.menu.text.g, Color.menu.text.b, backMouse.containsMouse ? 0.14 : 0.08)

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: Commons.I18n.rightToLeft ? "󰅂" : "󰅁"
          color: Color.menu.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        MouseArea {
          id: backMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: menu.readerOpen = false
        }

        Accessible.role: Accessible.Button
        Accessible.name: strings.t("reader.back")
      }

      Column {
        id: titleColumn
        anchors.left: backButton.right
        anchors.leftMargin: Style.space(14)
        anchors.right: resumeButton.left
        anchors.rightMargin: Style.space(14)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(3)

        Text {
          width: parent.width
          textFormat: Text.PlainText
          elide: Text.ElideRight
          text: !menu.readerSession ? ""
            : Model.isUntitled(menu.readerSession) ? strings.t("untitled") : menu.readerSession.title
          color: Color.menu.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.bold: true
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          elide: Text.ElideMiddle
          text: !menu.readerSession ? ""
            : [menu.readerSession.projectShort,
               menu.capitalized(new Date(menu.readerSession.last).toLocaleString(menu.labelLocale, "dddd d MMM, HH:mm")),
               strings.tn("messages", view.count).arg(Commons.I18n.formatNumber(view.count))]
              .concat(menu.readerSession.running ? [strings.t("running")] : []).join("  ·  ")
          color: Color.menu.text
          opacity: 0.45
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }

      Rectangle {
        id: resumeButton
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: resumeText.implicitWidth + Style.space(28)
        height: Style.space(32)
        radius: Style.cornerRadius
        color: resumeMouse.containsMouse ? Qt.lighter(menu.accent, 1.08) : menu.accent

        Text {
          id: resumeText
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "↵  " + strings.t("reader.resume")
          color: Color.menu.background
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.bold: true
        }

        MouseArea {
          id: resumeMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: { menu.readerOpen = false; menu.resume(menu.readerSession) }
        }

        Accessible.role: Accessible.Button
        Accessible.name: strings.t("reader.resume")
      }
    }

    Rectangle {
      id: readerRule
      anchors.top: readerHeader.bottom
      anchors.topMargin: Style.space(14)
      width: parent.width
      height: Style.spacing.hairline
      color: Color.menu.text
      opacity: 0.12
    }

    // ---- the chat ----
    ListView {
      id: readerList
      anchors.top: readerRule.bottom
      anchors.bottom: parent.bottom
      anchors.left: parent.left
      anchors.right: chatMap.left
      clip: true
      spacing: 0
      boundsBehavior: Flickable.StopAtBounds
      model: menu.readerData || []
      header: Item { width: 1; height: Style.space(18) }
      footer: Item { width: 1; height: Style.space(10) }
      onMovementStarted: readerGlide.stop()

      // The text column, centered, with the time gutter on its left.
      readonly property real column: Math.min(width - Style.space(24), Style.space(860))
      readonly property real gutter: Style.space(52)
      readonly property real gap: Style.space(18)

      delegate: Item {
        id: readerItem
        required property var modelData
        required property int index
        readonly property var prev: index > 0 && menu.readerData ? menu.readerData[index - 1] : null
        readonly property bool newSpeaker: !prev || prev.role !== modelData.role
        readonly property bool mine: modelData.role === "user"
        readonly property real gapAbove: index === 0 ? 0 : newSpeaker ? Style.space(22) : Style.space(10)
        width: readerList.width
        height: gapAbove + message.height

        Item {
          x: (readerList.width - readerList.column) / 2
          y: readerItem.gapAbove
          width: readerList.column
          height: message.height

          Text {
            visible: readerItem.newSpeaker && !!readerItem.modelData.ts
            width: readerList.gutter
            y: readerItem.mine ? Style.space(9) : Style.space(1)
            horizontalAlignment: Text.AlignRight
            textFormat: Text.PlainText
            text: readerItem.modelData.ts ? menu.messageTime(readerItem.modelData.ts, readerItem.prev) : ""
            color: readerItem.mine ? Color.menu.text : menu.claudeTone
            opacity: readerItem.mine ? 0.45 : 0.9
            font.family: Style.font.family
            font.pixelSize: Math.round(Style.font.caption * 0.95)
          }

          ChatBubble {
            id: message
            x: readerList.gutter + readerList.gap
            width: readerList.column - readerList.gutter - readerList.gap
            message: readerItem.modelData
            full: true
            showLabel: false
            claudeTone: menu.claudeTone
            query: menu.readerQuery
            markColor: menu.markHex
            syntax: menu.syntax
          }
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
      anchors.left: readerList.left
      anchors.right: readerList.right
      height: Style.space(28)
      visible: !readerList.atYBeginning
    }

    EdgeFade {
      reversed: true
      anchors.bottom: readerList.bottom
      anchors.left: readerList.left
      anchors.right: readerList.right
      height: Style.space(20)
      visible: !readerList.atYEnd
    }

    // ---- map of the chat: a mark per message, the part on screen behind
    //      them, search hits in the highlighter's color; click to jump ----
    Item {
      id: chatMap
      anchors.top: readerRule.bottom
      anchors.topMargin: Style.space(12)
      anchors.bottom: parent.bottom
      anchors.right: parent.right
      width: view.count > 1 ? Style.space(34) : 0
      visible: view.count > 1

      property int first: 0
      property int last: 0
      function update() {
        var n = view.count
        if (n === 0) return
        var a = readerList.indexAt(readerList.width / 2, readerList.contentY + Style.space(20))
        var b = readerList.indexAt(readerList.width / 2, readerList.contentY + readerList.height - 2)
        if (a < 0) a = readerList.atYBeginning ? 0 : (b >= 0 ? b : 0)
        if (b < 0) b = readerList.atYEnd ? n - 1 : a
        first = Math.min(a, b)
        last = Math.max(a, b)
      }
      Connections {
        target: readerList
        function onContentYChanged() { chatMap.update() }
        function onHeightChanged() { chatMap.update() }
        function onCountChanged() { Qt.callLater(chatMap.update) }
      }

      readonly property real step: view.count > 0 ? height / view.count : 0

      Rectangle {
        anchors.left: parent.left
        width: Style.spacing.hairline
        height: parent.height
        color: Color.menu.text
        opacity: 0.1
      }

      // On screen.
      Rectangle {
        x: Style.space(6)
        width: parent.width - Style.space(10)
        y: chatMap.first * chatMap.step
        height: Math.max(Style.space(8), (chatMap.last - chatMap.first + 1) * chatMap.step)
        radius: Style.space(3)
        color: Qt.rgba(Color.menu.text.r, Color.menu.text.g, Color.menu.text.b, 0.1)
      }

      Repeater {
        model: menu.readerOpen ? (menu.readerData || []) : []

        Rectangle {
          required property var modelData
          required property int index
          readonly property bool mine: modelData.role === "user"
          readonly property bool hit: modelData.hit === true
          x: hit ? Style.space(6) : mine ? Style.space(17) : Style.space(9)
          width: hit ? chatMap.width - Style.space(10) : mine ? Style.space(10) : Style.space(16)
          y: (index + 0.5) * chatMap.step - height / 2
          height: hit ? Math.max(3, Style.space(4)) : Math.max(1, Math.min(Style.space(3), chatMap.step * 0.6))
          radius: height / 2
          color: hit ? Commons.Color.warning : mine ? menu.accent : menu.claudeTone
          opacity: hit ? 1 : 0.75
        }
      }

      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        function jump(y) {
          if (view.count === 0) return
          var i = Math.max(0, Math.min(view.count - 1, Math.floor(y / chatMap.step)))
          readerGlide.stop()
          readerList.positionViewAtIndex(i, ListView.Center)
        }
        onPressed: function(m) { jump(m.y) }
        onPositionChanged: function(m) { if (pressed) jump(m.y) }
      }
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
