import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "StatsModel.js" as Stats

// Talk-time icon on the bar; left-click opens the panel.
// The collector owns the snapshot under XDG_STATE_HOME.
BarWidget {
  id: root
  moduleName: "io.github.ashutoshbind15.omarchy-voxtype-stats"

  property int count: 0
  property int wpm: 0
  property int seconds: 0
  property var days: []
  property var destinations: []
  // "on" when collector/history.py counts from voxtype history; see
  // Stats.HISTORY_STATES. Drives the panel's status line and the sync timer.
  property string historyState: ""
  // Last good answer: one failed status check must not stop the sync timer.
  property bool historySyncOn: false

  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string stateHome: Quickshell.env("XDG_STATE_HOME") || (home + "/.local/state")
  readonly property string stateDir: stateHome + "/io.github.ashutoshbind15.omarchy-voxtype-stats"
  readonly property string statePath: stateDir + "/session.json"
  readonly property string historyScript: decodeURIComponent(String(Qt.resolvedUrl("collector/history.py")).replace(/^file:\/\//, ""))

  function apply(raw) {
    var next = Stats.load(raw)
    count = next.words
    wpm = next.wpm
    seconds = next.seconds
    days = next.days
    destinations = next.destinations
    historyState = next.history
    historySyncOn = Stats.historySyncOn(next.history, historySyncOn)
  }

  function syncHistory() {
    if (!historySync.running) historySync.running = true
  }

  function reloadSnapshot() {
    snapshotRead.running = false
    snapshotRead.running = true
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

  function toggle() {
    root.togglePanel()
  }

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
  onOpenedChanged: if (opened) syncHistory()

  Process {
    id: ensureDir
    running: true
    command: ["mkdir", "-p", root.stateDir]
    onExited: {
      root.reloadSnapshot()
      root.syncHistory()
    }
  }

  // Live (streaming) takes never reach the post_process hook, so with voxtype
  // history on, collector/history.py counts every take from voxtype's history
  // files and writes counts only to session.json. Nothing in the shell reads
  // those files. It runs once at load (which also finds out whether history
  // is on), whenever the panel opens (fresh numbers when you look), and every
  // two minutes while history mode is on, so a day is counted before voxtype's
  // short retention prunes it even if the panel stays closed. A status check
  // that fails once keeps the timer going; only history off stops it, and
  // then opening the panel checks again. Output is discarded and
  // `timeout` bounds each run.
  Process {
    id: historySync
    running: false
    command: ["timeout", "20", "python3", root.historyScript]
    onExited: root.reloadSnapshot()
  }

  Timer {
    interval: 120000
    running: root.historySyncOn
    repeat: true
    onTriggered: root.syncHistory()
  }

  // Watch only — FileView would otherwise slurp an oversized snapshot into
  // the long-lived shell. Reads go through a byte-capped Process.
  FileView {
    id: sessionFile
    path: root.statePath
    watchChanges: true
    preload: false
    printErrors: false
    onFileChanged: root.reloadSnapshot()
  }

  Process {
    id: snapshotRead
    running: false
    command: ["head", "-c", String(Stats.SNAPSHOT_MAX_BYTES + 1), root.statePath]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var raw = String(text || "")
        if (raw.length > Stats.SNAPSHOT_MAX_BYTES) {
          root.apply("")
          return
        }
        root.apply(raw)
      }
    }
  }

  // One-shot, same FileView startup race as omarchy.weather: the first
  // read can miss a file that appears after mkdir. FileView watchChanges
  // owns later updates — this is not a poll loop.
  Timer {
    interval: 1500
    running: true
    repeat: false
    onTriggered: root.reloadSnapshot()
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

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    tooltipText: "Voxtype stats"
    iconComponent: Component {
      TalkMark {
        color: button.foreground
      }
    }

    onPressed: function(buttonCode) {
      if (buttonCode === Qt.LeftButton)
        root.togglePanel()
    }
  }
}
