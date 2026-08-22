import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "StatsModel.js" as Stats

// Icon + today's words on the bar; left-click opens the panel.
// The collector owns the snapshot under XDG_STATE_HOME.
BarWidget {
  id: root
  moduleName: "ash.vox-board"

  property int count: 0
  property int wpm: 0
  property int seconds: 0
  property var days: []
  property var destinations: []

  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string stateHome: Quickshell.env("XDG_STATE_HOME") || (home + "/.local/state")
  readonly property string stateDir: stateHome + "/ash.vox-board"
  readonly property string statePath: stateDir + "/session.json"

  function apply(raw) {
    var next = Stats.load(raw)
    count = next.words
    wpm = next.wpm
    seconds = next.seconds
    days = next.days
    destinations = next.destinations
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

  readonly property real openPanelIndicatorWidth: countLabel.implicitWidth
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
    onLoadFailed: {
      root.count = 0
      root.wpm = 0
      root.seconds = 0
      root.days = []
      root.destinations = []
    }
  }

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
    tooltipText: "Vox board"
    labelVisible: false
    hasVisualContent: true
    horizontalMargin: 8.75
    verticalPadding: 8.75
    fixedWidth: contentRow.implicitWidth + button.scaledHorizontalMargin * 2

    onPressed: function(buttonCode) {
      if (buttonCode === Qt.LeftButton)
        root.togglePanel()
    }

    Row {
      id: contentRow
      anchors.centerIn: parent
      spacing: Style.space(6)

      Item {
        width: Style.bar.iconCanvas
        height: Style.bar.iconCanvas
        anchors.verticalCenter: parent.verticalCenter

        Image {
          id: mark
          anchors.fill: parent
          source: Qt.resolvedUrl("assets/vox-board.svg")
          sourceSize.width: Math.round(width * 2)
          sourceSize.height: Math.round(height * 2)
          fillMode: Image.PreserveAspectFit
          visible: false
          layer.enabled: true
        }

        MultiEffect {
          anchors.fill: mark
          source: mark
          colorization: 1.0
          colorizationColor: button.foreground
        }
      }

      Text {
        id: countLabel
        anchors.verticalCenter: parent.verticalCenter
        text: String(root.count)
        color: button.foreground
        font.family: button.fontFamily
        font.pixelSize: button.fontSize
        renderType: Text.NativeRendering
      }
    }
  }
}
