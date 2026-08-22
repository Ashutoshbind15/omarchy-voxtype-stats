#!/usr/bin/env bash
# Node + collector tests, same shape as omarchy test/shell.d/clock-test.sh:
# Qt-free Model.js under node, then the writer against a temp XDG.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
TODAY=2026-08-22
failed=0

pass() { echo "ok - $1"; }
fail() { echo "not ok - $1"; failed=1; }

node - "$ROOT/StatsModel.js" "$TODAY" <<'JS'
const assert = require("assert")
const Stats = require(process.argv[2])
const today = process.argv[3]
const add = (delta) => Stats.addDays(today, delta)

function dayRow(date, words) {
  return {
    date: date,
    words: words,
    takes: words === 0 ? 0 : Math.max(1, Math.floor(words / 40)),
    seconds: words === 0 ? 0 : Math.max(8, Math.floor(words / 2))
  }
}

const pattern = [80, 0, 160, 240, 40, 0, 300, 120, 90, 0, 200, 280, 60, 220]
const days14 = pattern.map(function (words, i) { return dayRow(add(i - 13), words) })
const last14 = days14[days14.length - 1]
const series14 = Stats.chartSeries(days14, last14.words, last14.seconds, today, Stats.CHART_SPAN)
assert.strictEqual(series14.length, 14, "14-day series length")
assert.strictEqual(series14[0].date, add(-13))
assert.strictEqual(series14[13].date, today)
assert.strictEqual(series14[1].words, 0, "gap day stays a zero bar")
assert.strictEqual(series14[6].words, 300, "tallest dummy bar")
assert.strictEqual(series14[13].words, 220, "today is the last bar")
assert.strictEqual(Stats.voiceDays(series14), 11)
assert.strictEqual(Stats.peakWords(series14), 300)

assert.strictEqual(Stats.paceWpm(180, 90), 120)
assert.strictEqual(Stats.load({ words: 180, seconds: 90, pacedWords: 180 }).wpm, 120)
assert.strictEqual(Stats.talkLabel(90), "1m")

const days42 = []
for (var offset = 49; offset >= 0; offset--) {
  var words, takes, seconds
  if (offset === 49) { words = 888; takes = 8; seconds = 400 }
  else if (offset === 41) { words = 999; takes = 9; seconds = 450 }
  else if (offset % 7 === 0) { words = takes = seconds = 0 }
  else {
    words = 40 + (offset % 9) * 25
    takes = Math.max(1, Math.floor(words / 50))
    seconds = Math.max(10, Math.floor(words / 2))
  }
  days42.push({ date: add(-offset), words: words, takes: takes, seconds: seconds })
}
assert.strictEqual(days42.length, 50, "overflow list before trim")
const trimmed = Stats.trimDays(days42, today, Stats.DAYS_CAP)
assert.strictEqual(trimmed.length, 42)
assert.strictEqual(trimmed[0].date, add(-41))
assert.strictEqual(trimmed[0].words, 999)
assert.ok(!trimmed.some(function (row) { return row.words === 888 }), "day 49 is dropped")
const today42 = days42[days42.length - 1]
const series42 = Stats.chartSeries(trimmed, today42.words, today42.seconds, today, Stats.CHART_SPAN)
assert.strictEqual(series42.length, 14, "chart stays 14 bars on a 42-day snapshot")
assert.strictEqual(series42[0].date, add(-13))

const empty = Stats.load("")
assert.strictEqual(empty.words, 0)
assert.strictEqual(empty.days.length, 0)
JS
pass "node StatsModel: 14-day chart, wpm, 42-day trim"

python3 - "$ROOT" "$TODAY" <<'PY'
import sys
from datetime import datetime, timedelta
from pathlib import Path

root = Path(sys.argv[1])
today = sys.argv[2]
sys.path.insert(0, str(root / "collector"))
from update import apply_take, trim_days, DAYS_CAP

# WPM holds when a take has words but no duration.
first = apply_take({}, 10, 5, today)
assert first["wpm"] == 120, first
assert first["pacedWords"] == 10
held = apply_take(first, 40, 0, today)
assert held["words"] == 50
assert held["seconds"] == 5
assert held["pacedWords"] == 10
assert held["wpm"] == 120, held
again = apply_take(held, 10, 5, today)
assert again["seconds"] == 10
assert again["pacedWords"] == 20
assert again["wpm"] == 120, again

# Date rollover parks yesterday and resets today's pace.
rolled = apply_take(again, 6, 3, "2026-08-23")
assert rolled["date"] == "2026-08-23"
assert rolled["words"] == 6
assert rolled["wpm"] == 120
assert any(row["date"] == today and row["words"] == 60 for row in rolled["days"])

start = datetime.strptime(today, "%Y-%m-%d")
overflow = []
for offset in range(49, -1, -1):
    day = (start - timedelta(days=offset)).date().isoformat()
    if offset == 49:
        words, takes, seconds = 888, 8, 400
    elif offset == 41:
        words, takes, seconds = 999, 9, 450
    elif offset % 7 == 0:
        words = takes = seconds = 0
    else:
        words = 40 + (offset % 9) * 25
        takes = max(1, words // 50)
        seconds = max(10, words // 2)
    overflow.append({"date": day, "words": words, "takes": takes, "seconds": seconds})

trimmed = trim_days(overflow, today, DAYS_CAP)
assert len(trimmed) == 42
assert trimmed[0]["date"] == (start - timedelta(days=41)).date().isoformat()
assert trimmed[0]["words"] == 999
assert all(row["words"] != 888 for row in trimmed)
seed = {
    "schemaVersion": 1,
    "date": today,
    "words": overflow[-1]["words"],
    "seconds": overflow[-1]["seconds"],
    "pacedWords": overflow[-1]["words"],
    "wpm": 0,
    "takes": overflow[-1]["takes"],
    "days": overflow,
}
after = apply_take(seed, 2, 1, today)
assert len(after["days"]) == 42
assert all(row["words"] != 888 for row in after["days"])
print("python update: wpm hold + 42-day trim")
PY
pass "python update: wpm hold + 42-day trim"

tmpdir=$(mktemp -d)
runtime=$(mktemp -d)
cleanup() { rm -rf "$tmpdir" "$runtime"; }
trap cleanup EXIT

mkdir -p "$tmpdir/ash.vox-board" "$runtime/ash.vox-board"
printf '%s\n' '{"schemaVersion":1,"words":0,"seconds":0,"pacedWords":0,"wpm":0}' > "$tmpdir/ash.vox-board/session.json"

out=$(printf 'hello world\n' | env XDG_STATE_HOME="$tmpdir" XDG_RUNTIME_DIR="$runtime" VOX_BOARD_TODAY="$TODAY" "$ROOT/collector/log")
[[ $out == "hello world" ]] || fail "collector echoes stdin unchanged"
[[ $(python3 -c "import json;print(json.load(open('$tmpdir/ash.vox-board/session.json'))['words'])") == 2 ]] || fail "collector counts words"

# Seed 50 dummy days, then one take — overflow day must disappear.
python3 - "$tmpdir/ash.vox-board/session.json" "$TODAY" <<'PY'
import json, sys
from datetime import datetime, timedelta
from pathlib import Path
today = sys.argv[2]
start = datetime.strptime(today, "%Y-%m-%d")
days = []
for offset in range(49, -1, -1):
    day = start - timedelta(days=offset)
    words = 888 if offset == 49 else (999 if offset == 41 else 10)
    days.append({"date": day.date().isoformat(), "words": words, "takes": 1, "seconds": 5})
seed = {"schemaVersion": 1, "date": today, "words": 10, "seconds": 5, "pacedWords": 10, "wpm": 120, "takes": 1, "days": days}
Path(sys.argv[1]).write_text(json.dumps(seed) + "\n")
PY
date +%s > "$runtime/ash.vox-board/take-start"
printf 'one two\n' | env XDG_STATE_HOME="$tmpdir" XDG_RUNTIME_DIR="$runtime" VOX_BOARD_TODAY="$TODAY" "$ROOT/collector/log" >/dev/null
python3 - "$tmpdir/ash.vox-board/session.json" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
assert len(data["days"]) == 42, data["days"]
assert all(row["words"] != 888 for row in data["days"]), data["days"][0]
assert data["days"][0]["words"] == 999
print("collector 42-day cap")
PY
pass "collector: stdin + 42-day cap"

if [ "$failed" -ne 0 ]; then
  echo "failed"
  exit 1
fi
echo "all tests passed"
