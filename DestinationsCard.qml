import QtQuick
import qs.Commons
import "StatsModel.js" as Stats

// Today's words by where the focused window was when the take started.
// Six fixed buckets — empty rows stay so the mix is readable at a glance.
Item {
  id: root

  property var destinations: []
  property color foreground: Color.foreground
  property string fontFamily: Style.font.family

  readonly property var shares: Stats.destinationShares({ destinations: root.destinations })
  property string selectedId: ""

  implicitHeight: column.implicitHeight
  implicitWidth: column.implicitWidth

  Column {
    id: column
    width: parent.width
    spacing: Style.space(8)

    Text {
      width: parent.width
      text: "Landed in"
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
      font.bold: true
    }

    Repeater {
      model: root.shares

      Item {
        required property var modelData
        width: column.width
        implicitHeight: Math.max(nameLabel.implicitHeight, countLabel.implicitHeight) + Style.space(10)

        readonly property bool active: rowMouse.containsMouse || root.selectedId === modelData.id

        Rectangle {
          anchors.fill: parent
          radius: Style.cornerRadius
          color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b,
            active ? 0.10 : 0)
        }

        Text {
          id: nameLabel
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(70)
          text: modelData.label
          color: root.foreground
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
          radius: height / 2
          color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.12)

          Rectangle {
            width: Math.round(parent.width * (Number(modelData.pct || 0) / 100))
            height: parent.height
            radius: parent.radius
            color: Qt.rgba(
              root.foreground.r, root.foreground.g, root.foreground.b,
              modelData.id === root.selectedId ? 0.92 : 0.55
            )
          }
        }

        Text {
          id: countLabel
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(36)
          horizontalAlignment: Text.AlignRight
          text: String(modelData.words || 0)
          color: root.foreground
          opacity: 0.7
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
