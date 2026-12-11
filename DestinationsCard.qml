import QtQuick
import qs.Commons
import qs.Ui
import "StatsModel.js" as Stats

// Today's words by where the focused window was when the take started.
// Six fixed buckets — empty rows stay so the mix is readable at a glance.
Item {
  id: root

  property var destinations: []
  property color foreground: Color.foreground
  property string fontFamily: Style.font.family

  readonly property color dim: Qt.darker(root.foreground, 1.55)
  readonly property color trackColor: Style.selectedFillFor(root.foreground, Color.accent)
  readonly property var shares: Stats.destinationShares({ destinations: root.destinations })
  property string selectedId: ""

  implicitHeight: column.implicitHeight
  implicitWidth: column.implicitWidth

  Column {
    id: column
    width: parent.width
    spacing: Style.space(8)

    PanelSectionHeader {
      width: parent.width
      text: "LANDED IN"
      foreground: root.foreground
      fontFamily: root.fontFamily
    }

    Repeater {
      model: root.shares

      Item {
        required property var modelData
        width: column.width
        implicitHeight: Math.max(nameLabel.implicitHeight, countLabel.implicitHeight) + Style.space(10)

        readonly property bool selected: root.selectedId === modelData.id

        Rectangle {
          anchors.fill: parent
          radius: Style.cornerRadius
          color: selected
            ? Style.selectedFillFor(root.foreground, Color.accent)
            : (rowMouse.containsMouse
              ? Style.hoverFillFor(root.foreground, Color.accent)
              : "transparent")
        }

        Text {
          id: nameLabel
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(70)
          textFormat: Text.PlainText
          text: modelData.label
          color: rowMouse.containsMouse
            ? Style.hoverStateColor(root.foreground, Color.accent)
            : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }

        Rectangle {
          id: track
          anchors.left: nameLabel.right
          anchors.right: countLabel.left
          anchors.leftMargin: Style.space(8)
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          height: Style.space(6)
          radius: Style.cornerRadius > 0 ? height / 2 : 0
          color: root.trackColor

          Rectangle {
            width: Math.round(parent.width * (Number(modelData.pct || 0) / 100))
            height: parent.height
            radius: parent.radius
            color: selected
              ? Style.selectedStateColor(root.foreground, Color.accent)
              : Util.alpha(root.foreground, 0.55)
          }
        }

        Text {
          id: countLabel
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(36)
          horizontalAlignment: Text.AlignRight
          textFormat: Text.PlainText
          text: String(modelData.words || 0)
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }

        MouseArea {
          id: rowMouse
          anchors.fill: parent
          hoverEnabled: true
          preventStealing: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.selectedId = modelData.id
        }
      }
    }
  }
}
