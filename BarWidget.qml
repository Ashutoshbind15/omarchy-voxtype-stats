import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// Number on the bar; left-click opens the words panel. The collector
// owns the session total under XDG_STATE_HOME; this file only displays
// it and writes 0 on reset. Same FileView shape as clipboard / agents.
BarWidget {
  id: root
  moduleName: "ash.vox-board"

  property int count: 0

  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string stateHome: Quickshell.env("XDG_STATE_HOME") || (home + "/.local/state")
  readonly property string stateDir: stateHome + "/ash.vox-board"
  readonly property string statePath: stateDir + "/session.json"

  function apply(raw) {
    var n = 0
    try {
      var parsed = JSON.parse(String(raw || ""))
      if (parsed && typeof parsed.words === "number")
        n = Math.floor(parsed.words)
    } catch (e) {
    }
    count = (!isFinite(n) || n < 0) ? 0 : n
  }

  function persist(n) {
    count = n
    sessionFile.setText(JSON.stringify({ schemaVersion: 1, words: n }) + "\n")
  }

  function reset() {
    persist(0)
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

  Process {
    id: ensureDir
    running: true
    command: ["mkdir", "-p", root.stateDir]
    onExited: sessionFile.reload()
  }

  FileView {
    id: sessionFile
    path: root.statePath
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.apply(text())
    onLoadFailed: root.count = 0
  }

  // First FileView read can race shell startup; one delayed reload
  // self-corrects.
  Timer {
    interval: 1500
    running: true
    onTriggered: sessionFile.reload()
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
