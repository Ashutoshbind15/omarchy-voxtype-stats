// Qt-free snapshot math. QML imports this; node requires it
// (test/vox-board-test.sh).

var CHART_SPAN = 14
var DAYS_CAP = 42

function toInt(value) {
  var n = Math.floor(Number(value))
  return isFinite(n) && n > 0 ? n : 0
}

function pad2(value) {
  var n = Math.floor(Number(value))
  return (n < 10 ? "0" : "") + n
}

function dateKeyFromDate(d) {
  return d.getFullYear() + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate())
}

function parseKey(key) {
  var parts = String(key || "").split("-")
  if (parts.length !== 3) return null
  var d = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]), 12, 0, 0)
  return isNaN(d.getTime()) ? null : d
}

function addDays(key, delta) {
  var d = parseKey(key)
  if (!d) return ""
  d.setDate(d.getDate() + Number(delta || 0))
  return dateKeyFromDate(d)
}

function paceWpm(pacedWords, seconds) {
  var spoken = toInt(seconds)
  if (spoken < 1) return 0
  return Math.floor(toInt(pacedWords) * 60 / spoken)
}

function emptySnapshot() {
  return { words: 0, wpm: 0, seconds: 0, takes: 0, pacedWords: 0, date: "", days: [] }
}

function normalizeDays(raw) {
  var days = []
  var list = Array.isArray(raw) ? raw : []
  for (var i = 0; i < list.length; i++) {
    var row = list[i]
    if (!row || row.date == null || String(row.date) === "") continue
    days.push({
      date: String(row.date),
      words: toInt(row.words),
      takes: toInt(row.takes),
      seconds: toInt(row.seconds)
    })
  }
  return days
}

function load(raw) {
  var model = emptySnapshot()
  var obj = raw
  if (typeof raw === "string") {
    try {
      obj = raw === "" ? null : JSON.parse(raw)
    } catch (e) {
      return model
    }
  }
  if (!obj || typeof obj !== "object") return model

  model.words = toInt(obj.words)
  model.seconds = toInt(obj.seconds)
  model.takes = toInt(obj.takes)
  model.pacedWords = toInt(obj.pacedWords)
  model.date = obj.date == null ? "" : String(obj.date)
  model.days = normalizeDays(obj.days)
  if (typeof obj.wpm === "number") model.wpm = toInt(Math.round(obj.wpm))
  else model.wpm = paceWpm(model.pacedWords || model.words, model.seconds)
  return model
}

function trimDays(days, todayKey, cap) {
  var keep = cap == null ? DAYS_CAP : cap
  var end = parseKey(todayKey)
  if (!end) return []
  var cutoff = new Date(end.getTime())
  cutoff.setDate(cutoff.getDate() - (keep - 1))
  var kept = []
  var list = Array.isArray(days) ? days : []
  for (var i = 0; i < list.length; i++) {
    var row = list[i]
    var stamp = row && parseKey(row.date)
    if (!stamp || stamp < cutoff) continue
    kept.push({
      date: String(row.date),
      words: toInt(row.words),
      takes: toInt(row.takes),
      seconds: toInt(row.seconds)
    })
  }
  kept.sort(function (a, b) { return a.date < b.date ? -1 : (a.date > b.date ? 1 : 0) })
  return kept
}

function chartSeries(days, todayWords, todaySeconds, todayKey, span) {
  var length = span == null ? CHART_SPAN : span
  var map = {}
  var list = Array.isArray(days) ? days : []
  var i
  for (i = 0; i < list.length; i++) {
    var row = list[i]
    if (!row || !row.date) continue
    map[String(row.date)] = {
      date: String(row.date),
      words: toInt(row.words),
      takes: toInt(row.takes),
      seconds: toInt(row.seconds)
    }
  }
  if (toInt(todayWords) > 0 || toInt(todaySeconds) > 0) {
    var cur = map[todayKey] || { date: todayKey, words: 0, takes: 0, seconds: 0 }
    if (toInt(todayWords) > cur.words) cur.words = toInt(todayWords)
    if (toInt(todaySeconds) > cur.seconds) cur.seconds = toInt(todaySeconds)
    map[todayKey] = cur
  }

  var out = []
  for (i = length - 1; i >= 0; i--) {
    var key = addDays(todayKey, -i)
    var hit = map[key]
    out.push({
      date: key,
      words: hit ? hit.words : 0,
      takes: hit ? hit.takes : 0,
      seconds: hit ? hit.seconds : 0
    })
  }
  return out
}

function peakWords(series) {
  var peak = 1
  var list = Array.isArray(series) ? series : []
  for (var i = 0; i < list.length; i++) {
    if (toInt(list[i].words) > peak) peak = toInt(list[i].words)
  }
  return peak
}

function voiceDays(series) {
  var n = 0
  var list = Array.isArray(series) ? series : []
  for (var i = 0; i < list.length; i++) {
    if (toInt(list[i].words) > 0 || toInt(list[i].takes) > 0) n++
  }
  return n
}

function talkLabel(seconds) {
  var total = toInt(seconds)
  if (total < 60) return total + "s"
  var mins = Math.floor(total / 60)
  var hours = Math.floor(mins / 60)
  mins = mins % 60
  if (hours <= 0) return mins + "m"
  return hours + "h " + (mins < 10 ? "0" : "") + mins + "m"
}

if (typeof module !== "undefined") {
  module.exports = {
    CHART_SPAN: CHART_SPAN,
    DAYS_CAP: DAYS_CAP,
    load: load,
    paceWpm: paceWpm,
    trimDays: trimDays,
    chartSeries: chartSeries,
    peakWords: peakWords,
    voiceDays: voiceDays,
    talkLabel: talkLabel,
    addDays: addDays
  }
}
