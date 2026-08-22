#!/usr/bin/env bash
# Node + collector tests, same shape as omarchy test/shell.d/clock-test.sh:
# Qt-free Model.js under node, then the writer against a temp XDG.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../collector/paths.sh
. "$ROOT/collector/paths.sh"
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
assert.strictEqual(empty.destinations.length, 6)
assert.strictEqual(empty.destinations[4].id, "agent")

assert.strictEqual(Stats.load("x".repeat(Stats.SNAPSHOT_MAX_BYTES + 1)).words, 0)
assert.strictEqual(Stats.load("x".repeat(Stats.SNAPSHOT_MAX_BYTES + 1)).days.length, 0)
const fatDays = []
for (var fat = 0; fat < 400; fat++) {
  fatDays.push({ date: add(-fat), words: 1, takes: 1, seconds: 1 })
}
const loadedFat = Stats.load({ days: fatDays })
assert.ok(loadedFat.days.length <= Stats.DAYS_CAP)
assert.ok(loadedFat.days.length <= Stats.DAYS_LOAD_CAP)
const fatDest = []
for (var extra = 0; extra < 400; extra++) {
  fatDest.push({ id: extra === 0 ? "browser" : "junk-" + extra, words: extra === 0 ? 7 : extra })
}
const loadedDest = Stats.load({ destinations: fatDest })
assert.strictEqual(loadedDest.destinations.length, 6)
assert.strictEqual(loadedDest.destinations[0].words, 7)

const shares = Stats.destinationShares(Stats.load({
  destinations: [
    { id: "browser", words: 40 },
    { id: "editor", words: 40 },
    { id: "terminal", words: 20 },
    { id: "chat", words: 0 },
    { id: "agent", words: 0 },
    { id: "other", words: 0 }
  ]
}))
assert.strictEqual(shares.length, 6)
assert.strictEqual(shares.reduce(function (n, row) { return n + row.pct }, 0), 100)
assert.strictEqual(shares[0].pct, 40)
assert.strictEqual(shares[1].pct, 40)
assert.strictEqual(shares[2].pct, 20)
assert.strictEqual(shares[5].words, 0)
JS
pass "node StatsModel: 14-day chart, wpm, 42-day trim, destinations"

python3 - "$ROOT" "$TODAY" <<'PY'
import sys
from datetime import datetime, timedelta
from pathlib import Path

root = Path(sys.argv[1])
today = sys.argv[2]
sys.path.insert(0, str(root / "collector"))
from update import apply_take, destination_id, load_snapshot, trim_days, DAYS_CAP, SNAPSHOT_MAX_BYTES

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

# Token class → bucket. Short needles must not steal unrelated apps.
assert destination_id("") == "other"
assert destination_id("google-chrome") == "browser"
assert destination_id("org.mozilla.firefox") == "browser"
assert destination_id("Cursor") == "editor"
assert destination_id("Code") == "editor"
assert destination_id("org.codeberg.dnkl.foot") == "terminal"
assert destination_id("com.mitchellh.ghostty") == "terminal"
assert destination_id("org.omarchy.terminal") == "terminal"
assert destination_id("org.omarchy.agent") == "agent"
assert destination_id("vesktop") == "chat"
assert destination_id("io.elementary.terminal") == "terminal"
assert destination_id("thunderbird") == "other"
assert destination_id("discord") == "chat"

# Destinations are today-scoped and reset on date change.
landed = apply_take({}, 10, 5, today, "google-chrome")
assert landed["destinations"][0]["id"] == "browser"
assert landed["destinations"][0]["words"] == 10
assert landed["destinations"][0]["takes"] == 1
more = apply_take(landed, 6, 3, today, "org.omarchy.agent")
assert more["destinations"][0]["words"] == 10
assert more["destinations"][4]["id"] == "agent"
assert more["destinations"][4]["words"] == 6
rolled_dest = apply_take(more, 4, 2, "2026-08-23", "kitty")
assert rolled_dest["destinations"][0]["words"] == 0
assert rolled_dest["destinations"][2]["id"] == "terminal"
assert rolled_dest["destinations"][2]["words"] == 4
# Oversized or array-stuffed snapshots must not be walked wholesale.
import tempfile
with tempfile.TemporaryDirectory() as td:
    p = Path(td) / "session.json"
    p.write_bytes(b"{" + b"x" * (SNAPSHOT_MAX_BYTES + 8) + b"}")
    assert load_snapshot(p) == {}
    p.write_text('{"words": 9, "seconds": 1, "pacedWords": 9}\n')
    assert load_snapshot(p)["words"] == 9

fat_days = [{"date": today, "words": 1, "takes": 1, "seconds": 1} for _ in range(400)]
capped = apply_take({"days": fat_days, "date": today, "words": 1, "seconds": 1, "takes": 1}, 1, 1, today)
assert len(capped["days"]) <= DAYS_CAP
fat_dests = [{"id": "junk-%s" % i, "words": i} for i in range(400)]
fat_dests[0] = {"id": "browser", "words": 7, "takes": 1, "seconds": 1}
landed_fat = apply_take({"destinations": fat_dests}, 2, 1, today, "google-chrome")
assert len(landed_fat["destinations"]) == 6
assert landed_fat["destinations"][0]["words"] == 9

print("python update: wpm hold + 42-day trim + destinations")
PY
pass "python update: wpm hold + 42-day trim + destinations + snapshot caps"

tmpdir=$(mktemp -d)
runtime=$(mktemp -d)
cleanup() { rm -rf "$tmpdir" "$runtime"; }
trap cleanup EXIT

mkdir -p "$tmpdir/$PLUGIN_ID" "$runtime/$PLUGIN_ID"
printf '%s\n' '{"schemaVersion":1,"words":0,"seconds":0,"pacedWords":0,"wpm":0}' > "$tmpdir/$PLUGIN_ID/session.json"

out=$(printf 'hello world\n' | env XDG_STATE_HOME="$tmpdir" XDG_RUNTIME_DIR="$runtime" TALK_STATS_TODAY="$TODAY" "$ROOT/collector/log")
[[ $out == "hello world" ]] || fail "collector echoes stdin unchanged"
[[ $(python3 -c "import json;print(json.load(open('$tmpdir/$PLUGIN_ID/session.json'))['words'])") == 2 ]] || fail "collector counts words"

# Seed 50 dummy days, then one take — overflow day must disappear.
python3 - "$tmpdir/$PLUGIN_ID/session.json" "$TODAY" <<'PY'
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
printf '%s\n%s\n' "$(date +%s)" "google-chrome" > "$runtime/$PLUGIN_ID/take-start"
printf 'one two\n' | env XDG_STATE_HOME="$tmpdir" XDG_RUNTIME_DIR="$runtime" TALK_STATS_TODAY="$TODAY" "$ROOT/collector/log" >/dev/null
python3 - "$tmpdir/$PLUGIN_ID/session.json" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
assert len(data["days"]) == 42, data["days"]
assert all(row["words"] != 888 for row in data["days"]), data["days"][0]
assert data["days"][0]["words"] == 999
by_id = {row["id"]: row for row in data["destinations"]}
assert by_id["browser"]["words"] == 2
assert by_id["browser"]["takes"] == 1
assert by_id["agent"]["words"] == 0
print("collector 42-day cap + destination")
PY
pass "collector: stdin + 42-day cap + destination"

printf '%s\n%s\n' "$(date +%s)" "org.omarchy.agent" > "$runtime/$PLUGIN_ID/take-start"
printf 'talk to the agent please\n' | env XDG_STATE_HOME="$tmpdir" XDG_RUNTIME_DIR="$runtime" TALK_STATS_TODAY="$TODAY" "$ROOT/collector/log" >/dev/null
python3 - "$tmpdir/$PLUGIN_ID/session.json" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
by_id = {row["id"]: row for row in data["destinations"]}
assert by_id["agent"]["words"] == 5, by_id
assert by_id["browser"]["words"] == 2
print("collector agent class")
PY
pass "collector: org.omarchy.agent → agent"

# If python3 cannot run, the stub writer must not wipe days or destinations.
fakebin=$(mktemp -d)
printf '%s\n' '#!/bin/sh' 'exit 1' > "$fakebin/python3"
chmod +x "$fakebin/python3"
python3 - "$tmpdir/$PLUGIN_ID/session.json" <<'PY'
import json, sys
from pathlib import Path
data = json.load(open(sys.argv[1]))
data["days"] = [{"date": "2026-08-21", "words": 77, "takes": 2, "seconds": 20}]
data["destinations"][0]["words"] = 42
Path(sys.argv[1]).write_text(json.dumps(data) + "\n")
PY
printf 'should stay\n' | env PATH="$fakebin:$PATH" XDG_STATE_HOME="$tmpdir" XDG_RUNTIME_DIR="$runtime" TALK_STATS_TODAY="$TODAY" "$ROOT/collector/log" >/dev/null
python3 - "$tmpdir/$PLUGIN_ID/session.json" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
assert any(row["words"] == 77 for row in data["days"]), data
assert data["destinations"][0]["words"] == 42, data["destinations"]
print("collector python-fail keeps rollup")
PY
pass "collector: python failure keeps days and destinations"
rm -rf "$fakebin"

# timeout/INT must not leave the 0600 transcript in $XDG_RUNTIME_DIR.
clean_runtime=$(mktemp -d)
yes "secret plaintext leftover" 2>/dev/null | env XDG_STATE_HOME="$tmpdir" XDG_RUNTIME_DIR="$clean_runtime" TALK_STATS_TODAY="$TODAY" \
  timeout -k 0.2 0.15 "$ROOT/collector/log" >/dev/null 2>/dev/null || true
leftovers=$(find "$clean_runtime" -name 'talk-words.*' 2>/dev/null || true)
[[ -z "$leftovers" ]] || fail "timeout left talk-words temp: $leftovers"
if grep -R -l -F "secret plaintext leftover" "$clean_runtime" >/dev/null 2>&1; then
  fail "timeout left plaintext in runtime dir"
else
  pass "collector: timeout deletes stdin temp"
fi
rm -rf "$clean_runtime"

# Huge stdin still echoes in full, is not stored whole, and does not linger.
cap_tmp=$(mktemp -d)
cap_run=$(mktemp -d)
mkdir -p "$cap_tmp/$PLUGIN_ID" "$cap_run/$PLUGIN_ID"
python3 - "$ROOT" "$cap_tmp" "$cap_run" "$TODAY" "$PLUGIN_ID" <<'PY'
import json, os, subprocess, sys
from pathlib import Path
root, state, runtime, today, plugin = sys.argv[1:6]
payload = ("word " * 80000).encode()
assert len(payload) > 262144
proc = subprocess.run(
    [str(Path(root) / "collector" / "log")],
    input=payload,
    stdout=subprocess.PIPE,
    env={
        **os.environ,
        "XDG_STATE_HOME": state,
        "XDG_RUNTIME_DIR": runtime,
        "TALK_STATS_TODAY": today,
    },
    check=False,
)
assert proc.stdout == payload, "echoes all stdin over the store cap"
assert list(Path(runtime).glob("talk-words.*")) == [], Path(runtime).glob("talk-words.*")
data = json.loads((Path(state) / plugin / "session.json").read_text())
assert 0 < data["words"] < 80000, data["words"]
print("collector stdin cap + leftover-free")
PY
pass "collector: stdin size cap + no leftover temp"
rm -rf "$cap_tmp" "$cap_run"

if [ "$failed" -ne 0 ]; then
  echo "failed"
  exit 1
fi
echo "all tests passed"
