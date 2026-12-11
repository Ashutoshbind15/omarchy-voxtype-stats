import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "StatsModel.js" as Stats

// Popup for today's words, WPM, where they landed, and the last two weeks.
Panel {
  id: root
  moduleName: "io.github.ashutoshbind15.omarchy-voxtype-stats"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  readonly property int count: hostWidget && "count" in hostWidget ? hostWidget.count : 0
  readonly property int wpm: hostWidget && "wpm" in hostWidget ? hostWidget.wpm : 0
  readonly property int seconds: hostWidget && "seconds" in hostWidget ? hostWidget.seconds : 0
  readonly property var days: hostWidget && "days" in hostWidget ? hostWidget.days : []
  readonly property var destinations: hostWidget && "destinations" in hostWidget ? hostWidget.destinations : []
  readonly property string historyState: hostWidget && "historyState" in hostWidget ? hostWidget.historyState : ""
  readonly property var note: Stats.historyNote(root.historyState)
  // Without a bar (the `omarchy agent look` preview) fall back to the theme.
  // Qualified: a bare `Color` here resolves to QtQuick's, which has no foreground.
  readonly property color contentForeground: bar && bar.foreground !== undefined ? bar.foreground : Commons.Color.foreground
  readonly property color contentDim: Qt.darker(contentForeground, 1.55)
  readonly property string contentFontFamily: bar && bar.fontFamily ? bar.fontFamily : Style.font.family

  function open() {
    root.controller.show()
    Qt.callLater(function() {
      if (root.opened) setCenterHoverRevealSuppressed(true)
    })
  }

  function close() {
    setCenterHoverRevealSuppressed(false)
    root.controller.hide()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  function setCenterHoverRevealSuppressed(value) {
    if (root.bar && typeof root.bar.setCenterHoverRevealSuppressed === "function")
      root.bar.setCenterHoverRevealSuppressed(value)
    else if (root.bar && "centerHoverRevealSuppressed" in root.bar)
      root.bar.centerHoverRevealSuppressed = value
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(300))
    contentHeight: panel.fittedContentHeight(body.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: body
        width: parent.width
        spacing: Style.space(16)

        Row {
          width: parent.width

          Column {
            width: parent.width / 2
            spacing: Style.space(4)

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: String(root.count)
              color: root.contentForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.displayLarge
              font.bold: true
              horizontalAlignment: Text.AlignHCenter
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: "WORDS TODAY"
              color: root.contentDim
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 1.2
              horizontalAlignment: Text.AlignHCenter
            }
          }

          Column {
            width: parent.width / 2
            spacing: Style.space(4)

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: String(root.wpm)
              color: root.contentForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.displayLarge
              font.bold: true
              horizontalAlignment: Text.AlignHCenter
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: "WORDS PER MINUTE"
              color: root.contentDim
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 1.2
              horizontalAlignment: Text.AlignHCenter
            }
          }
        }

        PanelSeparator {
          foreground: root.contentForeground
        }

        DestinationsCard {
          width: parent.width
          destinations: root.destinations
          foreground: root.contentForeground
          fontFamily: root.contentFontFamily
        }

        PanelSeparator {
          foreground: root.contentForeground
        }

        DaysChart {
          width: parent.width
          days: root.days
          todayWords: root.count
          todaySeconds: root.seconds
          foreground: root.contentForeground
          fontFamily: root.contentFontFamily
        }

        PanelSeparator {
          visible: root.note.text !== ""
          foreground: root.contentForeground
        }

        // Whether live (streaming) dictation is counted, and how to turn it on.
        Column {
          width: parent.width
          visible: root.note.text !== ""
          spacing: Style.space(6)

          Text {
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: root.note.text
            color: root.contentDim
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
          }

          Text {
            width: parent.width
            visible: root.note.commands.length > 0
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: root.note.commands.join("\n")
            color: root.contentForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
          }
        }
      }
    }
  }
}
