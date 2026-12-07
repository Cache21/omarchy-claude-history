import QtQuick
import qs.Commons
import qs.Ui

// Bar icon for the Claude Code history menu (Menu.qml): a click toggles it,
// the same as `omarchy-shell shell toggle manuel-artia.claude-history '{}'`.
BarWidget {
  id: root
  moduleName: "manuel-artia.claude-history"

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󱅳"
    tooltipText: strings.t("tooltip")
    onPressed: function(mouseButton) {
      if (!root.bar) return
      var shell = root.bar.shell
      if (!shell || typeof shell.toggle !== "function" || !shell.toggle("manuel-artia.claude-history", "{}"))
        root.bar.run("omarchy-shell shell toggle manuel-artia.claude-history '{}'")
    }
  }
}
