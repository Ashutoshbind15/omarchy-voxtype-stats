import QtQuick
import QtQuick.Shapes
import qs.Commons

// Waveform settling into a rising chart. Painted in the caller's
// foreground so it follows the theme the same way bar glyphs do.
Item {
  id: root
  property color color: Color.foreground

  readonly property real sx: width / 24
  readonly property real sy: height / 24

  Shape {
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer
    antialiasing: true

    ShapePath {
      strokeColor: root.color
      strokeWidth: Math.max(1.7, 2.3 * root.sx)
      fillColor: "transparent"
      capStyle: ShapePath.RoundCap
      joinStyle: ShapePath.RoundJoin
      startX: 1.7 * root.sx
      startY: 13 * root.sy

      PathCubic {
        control1X: 3.2 * root.sx
        control1Y: 13 * root.sy
        control2X: 3.4 * root.sx
        control2Y: 7.4 * root.sy
        x: 5.1 * root.sx
        y: 7.4 * root.sy
      }
      PathCubic {
        control1X: 6.8 * root.sx
        control1Y: 7.4 * root.sy
        control2X: 6.8 * root.sx
        control2Y: 16.8 * root.sy
        x: 8.6 * root.sx
        y: 16.8 * root.sy
      }
      PathCubic {
        control1X: 10.2 * root.sx
        control1Y: 16.8 * root.sy
        control2X: 10.4 * root.sx
        control2Y: 10 * root.sy
        x: 12 * root.sx
        y: 9.2 * root.sy
      }
    }
  }

  Repeater {
    model: [
      { x: 13.05, y: 8.3, w: 2.55, h: 9.5 },
      { x: 16.25, y: 5.3, w: 2.55, h: 12.5 },
      { x: 19.45, y: 3.1, w: 2.7, h: 14.7 }
    ]

    Rectangle {
      required property var modelData
      x: modelData.x * root.sx
      y: modelData.y * root.sy
      width: modelData.w * root.sx
      height: modelData.h * root.sy
      radius: Math.max(1, 1.25 * root.sx)
      color: root.color
    }
  }
}
