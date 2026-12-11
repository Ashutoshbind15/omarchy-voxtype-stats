import QtQuick
import qs.Commons
import qs.Ui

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
  readonly property color contentForeground: bar ? bar.foreground : Color.foreground
  readonly property color contentDim: Qt.darker(contentForeground, 1.55)
  readonly property string contentFontFamily: bar ? bar.fontFamily : Style.font.family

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
              text: String(root.count)
              color: root.contentForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.displayLarge
              font.bold: true
              horizontalAlignment: Text.AlignHCenter
            }

            Text {
              width: parent.width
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
              text: String(root.wpm)
              color: root.contentForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.displayLarge
              font.bold: true
              horizontalAlignment: Text.AlignHCenter
            }

            Text {
              width: parent.width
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
      }
    }
  }
}
