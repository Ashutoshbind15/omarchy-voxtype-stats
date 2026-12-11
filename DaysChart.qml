import QtQuick
import qs.Commons
import qs.Ui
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

  readonly property color dim: Qt.darker(root.foreground, 1.55)
  readonly property color trackColor: Style.selectedFillFor(root.foreground, Color.accent)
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

    PanelSectionHeader {
      width: parent.width
      text: "LAST 14 DAYS"
      foreground: root.foreground
      fontFamily: root.fontFamily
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

          readonly property bool selected: modelData.date === root.selectedDate
          readonly property bool today: modelData.date === root.todayKey

          Rectangle {
            anchors.fill: parent
            radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, width / 2) : 0
            color: dayMouse.containsMouse
              ? Style.hoverFillFor(root.foreground, Color.accent)
              : root.trackColor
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
            radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, width / 2) : 0
            color: selected
              ? Style.selectedStateColor(root.foreground, Color.accent)
              : (today ? root.foreground : Util.alpha(root.foreground, 0.55))
          }

          Rectangle {
            visible: today
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: -Style.space(3)
            width: Math.min(parent.width, Style.space(6))
            height: Style.space(2)
            radius: Style.cornerRadius > 0 ? height / 2 : 0
            color: Style.selectedStateColor(root.foreground, Color.accent)
          }

          MouseArea {
            id: dayMouse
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
      textFormat: Text.PlainText
      text: root.voiceDays + (root.voiceDays === 1 ? " voice day" : " voice days")
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: root.dayCaption()
      color: Qt.darker(root.foreground, 1.9)
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
  }
}
