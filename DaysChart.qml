import QtQuick
import qs.Commons
import "StatsModel.js" as Stats

// Last two weeks of daily words. Bars only — the caption names the
// selected day. Empty days stay as a faint track so the chart keeps its shape.
Item {
  id: root

  property var days: []
  property int todayWords: 0
  property int todaySeconds: 0
  property color foreground: Color.foreground
  property string fontFamily: Style.font.family

  readonly property string todayKey: Qt.formatDate(new Date(), "yyyy-MM-dd")
  readonly property int span: 14
  readonly property real chartHeight: Style.space(72)
  readonly property real gap: Style.space(3)

  property string selectedDate: todayKey

  readonly property var series: Stats.chartSeries(root.days, root.todayWords, root.todaySeconds, root.todayKey, root.span)
  readonly property int peakWords: Stats.peakWords(series)
  readonly property int voiceDays: Stats.voiceDays(series)

  readonly property var selected: {
    for (var i = 0; i < series.length; i++) {
      if (series[i].date === root.selectedDate) return series[i]
    }
    return series.length ? series[series.length - 1] : null
  }

  readonly property real barWidth: {
    if (series.length <= 0) return Style.space(8)
    return Math.max(4, Math.floor((width - gap * (series.length - 1)) / series.length))
  }

  function dayCaption() {
    var row = root.selected
    if (!row) return "No days yet"
    var parts = String(row.date).split("-")
    var stamp = parts.length === 3
      ? new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]), 12, 0, 0)
      : new Date("")
    var when = isNaN(stamp.getTime()) ? row.date : Qt.formatDate(stamp, "d MMM")
    if (row.words <= 0 && row.takes <= 0)
      return when + " · no takes"
    var bits = [when, row.words + " words"]
    if (row.seconds > 0) bits.push(Stats.talkLabel(row.seconds))
    return bits.join(" · ")
  }

  implicitHeight: column.implicitHeight
  implicitWidth: column.implicitWidth

  Column {
    id: column
    width: parent.width
    spacing: Style.space(8)

    Text {
      width: parent.width
      text: "Last 14 days"
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
      font.bold: true
    }

    Row {
      id: bars
      width: parent.width
      height: root.chartHeight
      spacing: root.gap

      Repeater {
        model: root.series

        Item {
          required property var modelData
          width: root.barWidth
          height: bars.height

          Rectangle {
            anchors.fill: parent
            radius: 2
            color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.07)
          }

          Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: {
              var words = Number(modelData.words) || 0
              if (words <= 0) return 0
              return Math.max(3, Math.round(parent.height * words / root.peakWords))
            }
            radius: 2
            color: Qt.rgba(
              root.foreground.r, root.foreground.g, root.foreground.b,
              modelData.date === root.selectedDate ? 0.92
                : (modelData.date === root.todayKey ? 0.7 : 0.38)
            )
          }

          Rectangle {
            visible: modelData.date === root.todayKey
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: -Style.space(3)
            width: Math.min(parent.width, Style.space(6))
            height: Style.space(2)
            radius: 1
            color: root.foreground
            opacity: 0.7
          }

          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            preventStealing: true
            onClicked: root.selectedDate = modelData.date
          }
        }
      }
    }

    Text {
      width: parent.width
      text: root.voiceDays + (root.voiceDays === 1 ? " voice day" : " voice days")
      color: root.foreground
      opacity: 0.7
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }

    Text {
      width: parent.width
      text: root.dayCaption()
      color: root.foreground
      opacity: 0.55
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
  }
}
