// Qt-free snapshot math. QML imports this; node requires it
// (test/talk-stats-test.sh).

var CHART_SPAN = 14
var DAYS_CAP = 42
// Keep in lockstep with collector/update.py. Reject a snapshot that cannot
// be a 42-day counts file, and bound the arrays we walk even if it sneaks
// through JSON.parse.
var SNAPSHOT_MAX_BYTES = 65536
var DAYS_LOAD_CAP = 256
var DEST_LOAD_CAP = 32
var DESTINATIONS = [
  { id: "browser", label: "Browser" },
  { id: "editor", label: "Editor" },
  { id: "terminal", label: "Terminal" },
  { id: "chat", label: "Chat" },
  { id: "agent", label: "Agent" },
  { id: "other", label: "Other" }
]

// Written by collector/history.py; see SOURCES / HISTORY_STATES in
// collector/update.py. Anything else reads as "" (not checked yet).
var HISTORY_STATES = ["on", "off", "paused", "unrecognized", "unavailable"]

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

function emptyDestinations() {
  var out = []
  for (var i = 0; i < DESTINATIONS.length; i++) {
    out.push({
      id: DESTINATIONS[i].id,
      label: DESTINATIONS[i].label,
      words: 0,
      takes: 0,
      seconds: 0
    })
  }
  return out
}

function emptySnapshot() {
  return {
    words: 0,
    wpm: 0,
    seconds: 0,
    takes: 0,
    pacedWords: 0,
    date: "",
    history: "",
    destinations: emptyDestinations(),
    days: []
  }
}

function normalizeDestinations(raw) {
  var byId = {}
  var list = Array.isArray(raw) ? raw : []
  var i
  var n = list.length > DEST_LOAD_CAP ? DEST_LOAD_CAP : list.length
  for (i = 0; i < n; i++) {
    var row = list[i]
    if (!row || row.id == null || String(row.id) === "") continue
    byId[String(row.id)] = row
    if (Object.keys(byId).length >= DESTINATIONS.length) break
  }
  var dests = []
  for (i = 0; i < DESTINATIONS.length; i++) {
    var src = byId[DESTINATIONS[i].id] || {}
    dests.push({
      id: DESTINATIONS[i].id,
      label: DESTINATIONS[i].label,
      words: toInt(src.words),
      takes: toInt(src.takes),
      seconds: toInt(src.seconds)
    })
  }
  return dests
}

function destinationShares(model) {
  var dests = normalizeDestinations(model && model.destinations)
  var total = 0
  var i
  for (i = 0; i < dests.length; i++) total += dests[i].words

  var rows = []
  if (total <= 0) {
    for (i = 0; i < dests.length; i++) {
      rows.push({
        id: dests[i].id,
        label: dests[i].label,
        words: dests[i].words,
        takes: dests[i].takes,
        seconds: dests[i].seconds,
        pct: 0
      })
    }
    return rows
  }

  var used = 0
  for (i = 0; i < dests.length; i++) {
    var exact = dests[i].words * 100 / total
    var whole = Math.floor(exact)
    rows.push({
      id: dests[i].id,
      label: dests[i].label,
      words: dests[i].words,
      takes: dests[i].takes,
      seconds: dests[i].seconds,
      pct: whole,
      frac: exact - whole
    })
    used += whole
  }

  var remain = 100 - used
  while (remain > 0) {
    var best = -1
    var bestFrac = -1
    for (i = 0; i < rows.length; i++) {
      if (rows[i].frac > bestFrac) {
        bestFrac = rows[i].frac
        best = i
      }
    }
    if (best < 0) break
    rows[best].pct += 1
    rows[best].frac = -1
    remain -= 1
  }

  for (i = 0; i < rows.length; i++) delete rows[i].frac
  return rows
}

function normalizeDays(raw) {
  var days = []
  var list = Array.isArray(raw) ? raw : []
  var n = list.length > DAYS_LOAD_CAP ? DAYS_LOAD_CAP : list.length
  for (var i = 0; i < n; i++) {
    var row = list[i]
    if (!row || row.date == null || String(row.date) === "") continue
    days.push({
      date: String(row.date),
      words: toInt(row.words),
      takes: toInt(row.takes),
      seconds: toInt(row.seconds)
    })
    if (days.length >= DAYS_CAP) break
  }
  return days
}

function load(raw) {
  var model = emptySnapshot()
  var obj = raw
  if (typeof raw === "string") {
    if (raw.length > SNAPSHOT_MAX_BYTES) return model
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
  model.history = HISTORY_STATES.indexOf(obj.history) >= 0 ? obj.history : ""
  model.destinations = normalizeDestinations(obj.destinations)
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
  var n = list.length > DAYS_LOAD_CAP ? DAYS_LOAD_CAP : list.length
  for (var i = 0; i < n; i++) {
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
  if (kept.length > keep) kept = kept.slice(kept.length - keep)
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

// The panel's one status line: whether live (streaming) dictation is counted.
// text is a sentence; commands are shell lines shown on their own.
function historyNote(history) {
  if (history === "on")
    return { text: "Counting from voxtype history, including live (streaming) dictation.", commands: [] }
  if (history === "paused")
    return {
      text: "Voxtype history is paused, so live (streaming) dictation isn't counted. To count it again:",
      commands: ["voxtype history resume"]
    }
  if (history === "unrecognized")
    return {
      text: "This voxtype's history format isn't recognized, so only batch takes are counted. Live (streaming) dictation isn't.",
      commands: []
    }
  if (history === "off" || history === "unavailable")
    return {
      text: "Live (streaming) dictation isn't counted. To count it, turn on voxtype history, then restart voxtype. Voxtype then keeps the text for 2 days; this plugin keeps only counts.",
      commands: ["voxtype history enable", "voxtype history retention 2"]
    }
  return { text: "", commands: [] }
}

// Whether the bar keeps its periodic history sync running. Only a definite
// answer stops it: "unavailable" (voxtype did not answer this once) or no
// answer yet keeps whatever the last good state was.
function historySyncOn(history, wasOn) {
  if (history === "on") return true
  if (history === "unavailable" || history === "") return wasOn === true
  return false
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
    SNAPSHOT_MAX_BYTES: SNAPSHOT_MAX_BYTES,
    DAYS_LOAD_CAP: DAYS_LOAD_CAP,
    DEST_LOAD_CAP: DEST_LOAD_CAP,
    DESTINATIONS: DESTINATIONS,
    load: load,
    paceWpm: paceWpm,
    trimDays: trimDays,
    chartSeries: chartSeries,
    peakWords: peakWords,
    voiceDays: voiceDays,
    talkLabel: talkLabel,
    historyNote: historyNote,
    historySyncOn: historySyncOn,
    HISTORY_STATES: HISTORY_STATES,
    addDays: addDays,
    destinationShares: destinationShares
  }
}
