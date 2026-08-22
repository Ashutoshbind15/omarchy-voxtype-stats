import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// Number on the bar; left-click opens the words panel. The collector
// owns the session total; this file only displays it and writes 0 on reset.
BarWidget {
  id: root
  moduleName: "ash.vox-board"

  property int count: 0

  readonly property string sessionPath: {
    const xdg = Quickshell.env("XDG_RUNTIME_DIR")
    if (xdg && xdg.length > 0)
      return xdg + "/voxtype/session-words"
    return "/run/user/1000/voxtype/session-words"
  }

  function apply(raw) {
    const n = parseInt(String(raw || "").trim(), 10)
    count = isNaN(n) ? 0 : n
  }

  function reset() {
    count = 0
    sessionFile.setText("0\n")
  }

  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false

  function open() {
    if (panelLoader.item) panelLoader.item.open()
  }

  function close() {
    if (panelLoader.item) panelLoader.item.close()
  }

  function togglePanel() {
    if (panelLoader.item) panelLoader.item.toggle()
  }

  readonly property real openPanelIndicatorWidth: button.labelWidth
  readonly property real openPanelIndicatorHeight: Math.max(Style.space(10), Math.round(Style.bar.iconSlot * 0.55))
  readonly property bool popoutSwitchClosing: panelLoader.item ? panelLoader.item.popoutSwitchClosing === true : false

  function closeForPopoutSwitch() {
    if (panelLoader.item) panelLoader.item.closeForPopoutSwitch()
  }

  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    if ("bar" in target) target.bar = root.bar
    if ("settings" in target) target.settings = root.settings
    if ("anchorItem" in target) target.anchorItem = button
    if ("hostWidget" in target) target.hostWidget = root
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()

  FileView {
    id: sessionFile
    path: root.sessionPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.apply(text())
    onLoadFailed: root.count = 0
  }

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: String(root.count)
    tooltipText: "Words"
    horizontalMargin: 8.75
    verticalPadding: 8.75

    onPressed: function(buttonCode) {
      if (buttonCode === Qt.RightButton || buttonCode === Qt.MiddleButton)
        root.reset()
      else
        root.togglePanel()
    }
  }
}
