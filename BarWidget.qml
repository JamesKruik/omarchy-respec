import QtQuick
import qs.Commons as Commons
import qs.Ui

// A button for the picker. Everything else is in bin/respec, which
// works the same with or without this.
BarWidget {
  id: root
  moduleName: "io.github.jameskruik.respec"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // The copy that came with the plugin, so nothing has to be on the PATH.
  readonly property string script: decodeURIComponent(String(Qt.resolvedUrl("bin/respec")).replace(/^file:\/\//, ""))

  function openPicker() {
    // TUI.float is the class the script leaves out of what it saves.
    if (root.bar) root.bar.run("omarchy-launch-tui --app-id=TUI.float " + Commons.Util.shellQuote(root.script))
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󱂬"
    tooltipText: strings.t("tooltip")
    onPressed: root.openPicker()
  }
}
