#!/usr/bin/env bash
# Node + collector tests, same shape as omarchy test/shell.d/clock-test.sh:
# Qt-free Model.js under node, then the writer against a temp XDG.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../collector/paths.sh
. "$ROOT/collector/paths.sh"
TODAY=2026-08-22
failed=0

# Never read or write the real voxtype config, history, or plugin state.
sandbox=$(mktemp -d)
export XDG_CONFIG_HOME="$sandbox/config" XDG_DATA_HOME="$sandbox/data"
export PYTHONDONTWRITEBYTECODE=1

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

// History status: only known states pass; anything else reads as "".
assert.strictEqual(Stats.load({ history: "on" }).history, "on")
assert.strictEqual(Stats.load({ history: "<img src=x>" }).history, "")
assert.strictEqual(Stats.load({ history: ["on"] }).history, "")
assert.strictEqual(Stats.load("").history, "")
assert.ok(/including live/.test(Stats.historyNote("on").text))
assert.strictEqual(Stats.historyNote("on").commands.length, 0)
assert.ok(/isn't counted/.test(Stats.historyNote("off").text))
assert.deepStrictEqual(Stats.historyNote("off").commands, ["voxtype history enable", "voxtype history retention 2"])
assert.ok(/2 days/.test(Stats.historyNote("off").text))
// The sync timer survives a failed status check; only a definite answer stops it.
assert.strictEqual(Stats.historySyncOn("on", false), true)
assert.strictEqual(Stats.historySyncOn("unavailable", true), true)
assert.strictEqual(Stats.historySyncOn("", true), true)
assert.strictEqual(Stats.historySyncOn("unavailable", false), false)
assert.strictEqual(Stats.historySyncOn("off", true), false)
assert.strictEqual(Stats.historySyncOn("paused", true), false)
assert.strictEqual(Stats.historySyncOn("unrecognized", true), false)
assert.deepStrictEqual(Stats.historyNote("unavailable"), Stats.historyNote("off"))
assert.deepStrictEqual(Stats.historyNote("paused").commands, ["voxtype history resume"])
assert.ok(/recognized/.test(Stats.historyNote("unrecognized").text))
assert.strictEqual(Stats.historyNote("").text, "")
assert.strictEqual(Stats.historyNote("bogus").text, "")
JS
pass "node StatsModel: 14-day chart, wpm, 42-day trim, destinations, history note"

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
cleanup() { rm -rf "${tmpdir:?}" "${runtime:?}" "${sandbox:?}"; }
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

# Seconds per take are capped at voxtype's [audio] max_duration_secs, not 60.
cap_state="$sandbox/cap-state"
cap_runtime="$sandbox/cap-run"
cap_config="$sandbox/cap-config"
mkdir -p "$cap_state" "$cap_runtime/$PLUGIN_ID" "$cap_config/voxtype"
take_seconds() {
  # $1: seconds since the take started; prints the take's counted seconds.
  rm -f "${cap_state:?}/${PLUGIN_ID:?}/session.json"
  printf '%s\n%s\n' "$(( $(date +%s) - $1 ))" "kitty" > "$cap_runtime/$PLUGIN_ID/take-start"
  printf 'a long take\n' | env XDG_STATE_HOME="$cap_state" XDG_RUNTIME_DIR="$cap_runtime" XDG_CONFIG_HOME="$cap_config" \
    TALK_STATS_TODAY="$TODAY" "$ROOT/collector/log" >/dev/null
  python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['seconds'])" "$cap_state/$PLUGIN_ID/session.json"
}
printf '[audio]\nmax_duration_secs = 300 # five minutes\n\n[other]\nmax_duration_secs = 5\n' > "$cap_config/voxtype/config.toml"
got=$(take_seconds 200)
[[ $got == 200 || $got == 201 ]] || fail "200s take with max 300 counts 200s (got $got)"
printf '[audio]\nmax_duration_secs = 120\n' > "$cap_config/voxtype/config.toml"
got=$(take_seconds 200)
[[ $got == 120 ]] || fail "take capped at max_duration_secs 120 (got $got)"
# Real TOML: underscores in numbers and indented headers.
printf '  [audio]\n  max_duration_secs = 1_200\n' > "$cap_config/voxtype/config.toml"
got=$(take_seconds 1000)
[[ $got == 1000 || $got == 1001 ]] || fail "max_duration_secs = 1_200 under an indented header (got $got)"
got=$(take_seconds 1500)
[[ $got == 1200 ]] || fail "take capped at 1_200 (got $got)"
for bad in '"600"' '-5' '0' '2.5' 'nonsense ='; do
  printf '[audio]\nmax_duration_secs = %s\n' "$bad" > "$cap_config/voxtype/config.toml"
  got=$(take_seconds 1000)
  [[ $got == 300 ]] || fail "max_duration_secs = $bad falls back to 300 (got $got)"
done
rm -f "${cap_config:?}/voxtype/config.toml"
got=$(take_seconds 1000)
[[ $got == 300 ]] || fail "no config caps at 300 (got $got)"
pass "collector: seconds capped at max_duration_secs read as TOML (fallback 300)"

# History mode: synthetic voxtype history only, in temp XDG dirs, with a fake
# voxtype on PATH for `voxtype history status --json`.
mkdir -p "$sandbox/history-test"
TZ=Asia/Kolkata python3 - "$ROOT" "$TODAY" "$PLUGIN_ID" "$sandbox/history-test" <<'PY'
import json, os, subprocess, sys, time
from pathlib import Path

root, today, plugin, work = Path(sys.argv[1]), sys.argv[2], sys.argv[3], Path(sys.argv[4])
sys.path.insert(0, str(root / "collector"))
import history

data_home, state_home, runtime, fakebin = (work / n for n in ("data", "state", "run", "bin"))
hist = data_home / "voxtype" / "history"
for d in (hist, state_home / plugin, runtime / plugin, fakebin):
    d.mkdir(parents=True)
session = state_home / plugin / "session.json"
status_file = work / "status.json"
(fakebin / "voxtype").write_text('#!/bin/sh\n[ "$1 $2 $3" = "history status --json" ] || exit 2\ncat "%s"\n' % status_file)
(fakebin / "voxtype").chmod(0o755)
config_home = work / "config"
(config_home / "voxtype").mkdir(parents=True)
env = {**os.environ, "PATH": "%s:%s" % (fakebin, os.environ["PATH"]), "XDG_DATA_HOME": str(data_home),
       "XDG_STATE_HOME": str(state_home), "XDG_RUNTIME_DIR": str(runtime), "XDG_CONFIG_HOME": str(config_home),
       "TALK_STATS_TODAY": today, "TZ": "Asia/Kolkata"}

def set_config(history_on):
    # What the hook reads on every take: voxtype's config, not the last sync.
    (config_home / "voxtype" / "config.toml").write_text(
        "[audio]\nmax_duration_secs = 300\n\n  [history]\n  enabled = %s\n  retention_days = 2\n"
        % ("true" if history_on else "false"))

set_config(True)

def set_status(**info):
    status_file.write_text(json.dumps({"count": 0, "enabled": True, "paused": False, "recording": True,
                                       "retention_days": 1, **info}))

def entry(eid, ts, text, audio_ms, **extra):
    row = {"schema": 1, "id": eid, "ts_start": ts, "ts_end": ts, "audio_ms": audio_ms, "transcribe_ms": 300,
           "streaming": False, "engine": "whisper", "outcome": "delivered", "delivered": True,
           "text": text, "raw_text": text}
    row.update(extra)
    return json.dumps(row)

def sync():
    return subprocess.run(["python3", str(root / "collector" / "history.py")], env=env, timeout=30).returncode

def hook(text, klass="kitty"):
    (runtime / plugin / "take-start").write_text("%d\n%s\n" % (time.time() - 3, klass))
    out = subprocess.run([str(root / "collector" / "log")], input=text.encode(), stdout=subprocess.PIPE,
                         env=env, timeout=30).stdout
    assert out == text.encode(), "hook must echo stdin unchanged"

def snap():
    return json.loads(session.read_text())

def dest(data, dest_id):
    return next(row for row in data["destinations"] if row["id"] == dest_id)

def day(data, date):
    return next((row for row in data["days"] if row["date"] == date), None)

session.write_text(json.dumps({"schemaVersion": 1, "date": today, "words": 999, "seconds": 60, "pacedWords": 999,
    "wpm": 999, "takes": 9, "days": [{"date": "2026-08-10", "words": 50, "takes": 2, "seconds": 20},
                                     {"date": "2026-08-21", "words": 77, "takes": 3, "seconds": 30}]}))
(hist / "2026-08-22.jsonl").write_text("\n".join([
    entry("a1", "2026-08-22T10:00:00.123456789+05:30", "one two three", 2000, app="google-chrome"),
    entry("a2", "2026-08-22T10:05:00+05:30", "live words four five", 3000, streaming=True, engine="parakeet"),
    entry("a1", "2026-08-22T10:00:00.123456789+05:30", "one two three", 2000, app="google-chrome"),
    entry("a3", "2026-08-22T10:06:00+05:30", "cancelled take", 900, outcome="cancelled", delivered=False),
    entry("a4", "2026-08-22T10:07:00+05:30", "markup app", 1000, app='<img src="https://example.invalid/x">'),
    entry("a5", "2026-08-22T10:08:00+05:30", "no speech", 400, outcome="no_speech", delivered=False),
    entry("old", "2026-08-10T09:00:00+05:30", "day pruned already", 1000),
    "{not json",
    entry("late", "2026-08-22T11:00:00+05:30", "cut off mid write", 1000)[:40],
]) + "\n")
# 20:00 UTC on the 21st is 01:30 on the 22nd in Asia/Kolkata: counts today.
(hist / "2026-08-21.jsonl").write_text("\n".join([
    entry("b1", "2026-08-21T12:00:00+05:30", "yesterday had five words", 5000, app="kitty"),
    entry("b2", "2026-08-21T20:00:00Z", "after midnight", 1000, app="org.omarchy.agent"),
]) + "\n")
outside = work / "outside.jsonl"
outside.write_text(entry("evil", "2026-08-20T10:00:00+05:30", "should never count", 1000) + "\n")
(hist / "2026-08-20.jsonl").symlink_to(outside)
(hist / ".lock").write_text("")

set_status()
assert sync() == 0
data = snap()
assert data["source"] == "history" and data["history"] == "on", data
assert data["words"] == 3 + 4 + 2 + 2, data          # a1 once, a2 live, a4, b2
assert data["takes"] == 4, data
assert data["seconds"] == 7 and data["pacedWords"] == 11 and data["wpm"] == 94, data
assert dest(data, "browser")["words"] == 3 and dest(data, "browser")["seconds"] == 2
assert dest(data, "other")["words"] == 6 and dest(data, "other")["takes"] == 2   # no app + markup app
assert dest(data, "agent")["words"] == 2
assert day(data, "2026-08-21")["words"] == 4 and day(data, "2026-08-21")["takes"] == 1, data["days"]
assert day(data, "2026-08-10")["words"] == 50, "a day voxtype no longer holds keeps its snapshot counts"
assert day(data, "2026-08-20") is None, "symlinked day file is not followed"
assert day(data, today)["words"] == 11
assert oct(session.stat().st_mode & 0o777) == "0o600"
blob = session.read_text()
for secret in ("one two", "live words", "example.invalid", "<img", "should never", "yesterday"):
    assert secret not in blob, secret
print("history: batch + live, dedupe, delivered only, local day, other bucket, symlink skipped")

before, stamp = session.read_bytes(), session.stat().st_mtime_ns
assert sync() == 0
assert session.read_bytes() == before and session.stat().st_mtime_ns == stamp, "rerun is a no-op"
print("history: rerun is idempotent")

hook("this batch take is already in history", "google-chrome")
assert session.read_bytes() == before, "hook must not count while history is on in the config"
assert not (runtime / plugin / "take-start").exists()
assert not list(runtime.glob("talk-words.*"))
print("history: hook echoes but does not count")

# History on: the hook decides before reading stdin and writes nothing at all.
# A spying mktemp/tee and an empty runtime dir prove no transcript file ever exists.
spybin, empty_run, spy_log = work / "spybin", work / "empty-run", work / "spy.log"
spybin.mkdir()
empty_run.mkdir()
for tool in ("mktemp", "tee"):
    (spybin / tool).write_text('#!/bin/sh\necho %s >> "%s"\nexec /usr/bin/%s "$@"\n' % (tool, spy_log, tool))
    (spybin / tool).chmod(0o755)
payload = b"exact  bytes\twith <b>markup</b>\n\nand no final newline \xc3\xa9"
proc = subprocess.run([str(root / "collector" / "log")], input=payload, stdout=subprocess.PIPE, timeout=30,
                      env={**env, "PATH": "%s:%s" % (spybin, env["PATH"]), "XDG_RUNTIME_DIR": str(empty_run)})
assert proc.returncode == 0 and proc.stdout == payload, proc.stdout
assert not spy_log.exists(), spy_log.read_text()
assert list(empty_run.iterdir()) == [], list(empty_run.iterdir())
assert session.read_bytes() == before
# Hook mode, same spies: the temp file is used (and removed), so the spy is live.
set_config(False)
proc = subprocess.run([str(root / "collector" / "log")], input=b"counted here", stdout=subprocess.PIPE, timeout=30,
                      env={**env, "PATH": "%s:%s" % (spybin, env["PATH"]), "XDG_RUNTIME_DIR": str(empty_run)})
assert proc.stdout == b"counted here" and "mktemp" in spy_log.read_text()
assert not list(empty_run.glob("talk-words.*"))
session.write_bytes(before)
set_config(True)
print("history: hook writes no transcript file and echoes byte-identically")

# A take added to today's file is picked up; the earlier ones are not added twice.
with open(hist / "2026-08-22.jsonl", "a") as fh:
    fh.write(entry("a6", "2026-08-22T12:00:00+05:30", "one more", 1000, app="Code") + "\n")
assert sync() == 0
assert snap()["words"] == 13 and dest(snap(), "editor")["words"] == 2

# Unknown schema: say so and hand counting back to the hook, numbers untouched.
today_file = hist / "2026-08-22.jsonl"
kept = today_file.read_text()
with open(today_file, "a") as fh:
    fh.write(json.dumps({"schema": 2, "id": "new", "ts_start": "2026-08-22T13:00:00+05:30", "words": 3}) + "\n")
assert sync() == 0
data = snap()
assert data["source"] == "hooks" and data["history"] == "unrecognized", data
assert data["words"] == 13
hook("hook counts again")
assert snap()["words"] == 16
today_file.write_text(kept)
print("history: unknown schema falls back to the hook")

# Stale snapshot: the last sync said history, but the user has since turned
# it off in the config. The hook follows the config and counts.
set_status()
assert sync() == 0 and snap()["source"] == "history" and snap()["words"] == 13
set_config(False)
hook("history is off now")
assert snap()["words"] == 17, snap()["words"]
# And the other way round: the snapshot says hooks, the config says history.
set_config(True)
set_status(enabled=False)
assert sync() == 0 and snap()["source"] == "hooks"
before = session.read_bytes()
hook("history is on again")
assert session.read_bytes() == before, "config says history: the hook must not count"
print("history: the hook follows voxtype's config, not a stale snapshot")

for info, expect in (({"enabled": False}, "off"), ({"paused": True}, "paused"), ({"enabled": "yes"}, "unrecognized")):
    set_status(**info)
    assert sync() == 0
    assert snap()["source"] == "hooks" and snap()["history"] == expect, (info, snap())
status_file.write_text("not json")
assert sync() == 0 and snap()["history"] == "unavailable"
(fakebin / "voxtype").unlink()
assert sync() == 0 and snap()["history"] == "unavailable"
print("history: off / paused / unrecognized / unavailable stay on the hook")

# voxtype status output is read with a hard byte cap and a time limit.
old_path = os.environ["PATH"]
os.environ["PATH"] = env["PATH"]
try:
    status_file.write_text(json.dumps({"enabled": True, "pad": "x" * 200000}))
    (fakebin / "voxtype").write_text('#!/bin/sh\ncat "%s"\n' % status_file)
    (fakebin / "voxtype").chmod(0o755)
    assert history.voxtype_status() == "unavailable", "over 64 KiB of status output"
    set_status()
    assert history.voxtype_status() == "on"
    (fakebin / "voxtype").write_text('#!/bin/sh\nexec sleep 30\n')
    history.STATUS_TIMEOUT_SECS = 0.5
    started = time.monotonic()
    assert history.voxtype_status() == "unavailable"
    assert time.monotonic() - started < 5, "a hanging voxtype is killed"
finally:
    os.environ["PATH"] = old_path
    history.STATUS_TIMEOUT_SECS = 5
print("history: voxtype status output capped and time-limited")

# Bounded reads: the per-file byte cap, the line cap, and the file count.
big = work / "big"
big.mkdir()
line = entry("x", "2026-08-22T10:00:00+05:30", "w " * 40, 1000)
with open(big / "2026-08-22.jsonl", "w") as fh:
    for n in range(history.FILE_MAX_BYTES // len(line) + 5000):
        fh.write(line.replace('"x"', '"x%d"' % n, 1) + "\n")
assert (big / "2026-08-22.jsonl").stat().st_size > history.FILE_MAX_BYTES
import inspect
assert inspect.isgenerator(history.read_day_files(big)), "day files are read one at a time"
files = list(history.read_day_files(big))
assert len(files) == 1 and len(files[0][1]) == history.FILE_MAX_BYTES
days, unrecognized = history.tally(history.read_day_files(big), today)
assert unrecognized == 0 and 0 < days[today]["takes"] <= history.LINES_CAP, days[today]["takes"]
del files
for n in range(history.FILES_CAP + 3):
    (big / ("2026-07-%02d.jsonl" % (n + 1))).write_text("")
assert len(list(history.read_day_files(big))) == history.FILES_CAP
print("history: oversized file and file count are bounded")

assert history.local_day("2026-08-22T00:10:00+05:30") == "2026-08-22"
assert history.local_day("2026-08-21T19:00:00Z") == "2026-08-22"
assert history.local_day("yesterday") is None and history.local_day(None) is None

# State files are private from creation, even under a loose umask.
import update
old_umask = os.umask(0o022)
try:
    seen_modes = []
    real_replace = os.replace
    def spy_replace(src, dst, *a, **k):
        seen_modes.append(os.stat(src).st_mode & 0o777)
        return real_replace(src, dst, *a, **k)
    os.replace = spy_replace
    try:
        update.write_snapshot(work / "umask" / "session.json", {"words": 1})
    finally:
        os.replace = real_replace
    assert seen_modes == [0o600], [oct(m) for m in seen_modes]
    fresh = work / "fresh-state"
    proc = subprocess.run(["python3", str(root / "collector" / "history.py")], timeout=30,
                          env={**env, "XDG_STATE_HOME": str(fresh)})
    assert proc.returncode == 0
    for path, mode in ((fresh / plugin, 0o700), (fresh / plugin / "session.json", 0o600),
                       (fresh / plugin / "session.json.lock", 0o600)):
        assert path.stat().st_mode & 0o777 == mode, (path, oct(path.stat().st_mode))
finally:
    os.umask(old_umask)
print("history: state files 0600 and dir 0700 under umask 022")
PY
pass "history: counts live + batch, dedupes, idempotent, hook stays quiet, bounded"

if [ "$failed" -ne 0 ]; then
  echo "failed"
  exit 1
fi
echo "all tests passed"
