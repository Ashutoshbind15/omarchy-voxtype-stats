#!/usr/bin/env python3
"""Count words from voxtype's dictation history into session.json.

Why: voxtype never runs [output.post_process] while streaming, so
collector/log never sees live (streaming) takes. When the user turns voxtype
history on, voxtype writes every take, batch and live, to
$XDG_DATA_HOME/voxtype/history/YYYY-MM-DD.jsonl, and this script counts from
there instead.

Privacy: this is the only part of the plugin that opens the history files.
Transcript text is split and counted in memory and then dropped. Only counts
are written, to the same session.json the hook writes. Nothing is logged.

Idempotent: every day voxtype still holds is recomputed from scratch
(deduplicated by entry id) and replaces that day in the snapshot. Older days
stay as they were. Running it twice changes nothing.

When it runs: the bar widget starts it when it loads, when the panel opens,
and every two minutes while history mode is on (see BarWidget.qml).
"""
import json
import os
import re
import stat
import subprocess
import sys
import threading
from datetime import datetime
from pathlib import Path

sys.dont_write_bytecode = True  # keep the plugin folder free of __pycache__
import update  # noqa: E402

# Keep in lockstep with collector/paths.sh and manifest.json.
PLUGIN_ID = "io.github.ashutoshbind15.omarchy-voxtype-stats"

# Bounds on what one run reads. With retention 1 voxtype holds one or two day
# files; these only matter for long retention or a damaged file.
FILES_CAP = 7                    # newest day files read per run
FILE_MAX_BYTES = 8 * 1024 * 1024  # per day file; the rest is not counted
LINES_CAP = 20000                # entries per day file
TAKE_MAX_MS = 3600 * 1000        # ignore absurd audio lengths
STATUS_TIMEOUT_SECS = 5
STATUS_MAX_BYTES = 65536

DAY_FILE = re.compile(r"^(\d{4}-\d{2}-\d{2})\.jsonl$")
TIMESTAMP = re.compile(r"^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})(?:\.(\d+))?(Z|[+-]\d{2}:\d{2})$")


def session_path(argv):
    if len(argv) > 1 and argv[1]:
        return Path(argv[1])
    state_home = os.environ.get("XDG_STATE_HOME") or os.path.join(os.path.expanduser("~"), ".local", "state")
    return Path(state_home) / PLUGIN_ID / "session.json"


def history_dir():
    data_home = os.environ.get("XDG_DATA_HOME") or os.path.join(os.path.expanduser("~"), ".local", "share")
    return Path(data_home) / "voxtype" / "history"


def voxtype_status():
    """'on', 'off', 'paused', 'unrecognized' or 'unavailable'.

    Asks voxtype itself, so its own defaults and config path apply. Only this
    script runs it, never the typing path.
    """
    try:
        proc = subprocess.Popen(
            ["voxtype", "history", "status", "--json"],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
        )
    except OSError:
        return "unavailable"
    # Read at most STATUS_MAX_BYTES + 1 and kill voxtype if it runs too long.
    timer = threading.Timer(STATUS_TIMEOUT_SECS, proc.kill)
    timer.start()
    try:
        out = proc.stdout.read(STATUS_MAX_BYTES + 1)
        if len(out) > STATUS_MAX_BYTES:
            proc.kill()
        proc.stdout.close()
        returncode = proc.wait()
    finally:
        timer.cancel()
    if returncode != 0 or len(out) > STATUS_MAX_BYTES:
        return "unavailable"
    try:
        info = json.loads(out.decode("utf-8"))
    except ValueError:
        return "unavailable"
    if not isinstance(info, dict):
        return "unavailable"
    if not isinstance(info.get("enabled"), bool):
        return "unrecognized"
    if not info["enabled"]:
        return "off"
    if info.get("paused") is True:
        return "paused"
    return "on"


def read_day_files(directory):
    """Yield the newest day files as (date, bytes), one at a time, each read up
    to FILE_MAX_BYTES, so at most one file's bytes are held at once.

    Opens the directory and each file with O_NOFOLLOW and reads regular files
    only, so a symlink cannot lead the read anywhere else.
    """
    try:
        dir_fd = os.open(directory, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    except OSError:
        return
    try:
        names = sorted((name for name in os.listdir(dir_fd) if DAY_FILE.match(name)), reverse=True)
        for name in names[:FILES_CAP]:
            try:
                fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=dir_fd)
            except OSError:
                continue
            with os.fdopen(fd, "rb") as fh:
                if not stat.S_ISREG(os.fstat(fh.fileno()).st_mode):
                    continue
                blob = fh.read(FILE_MAX_BYTES)
            yield name[:10], blob
            del blob
    finally:
        os.close(dir_fd)


def local_day(stamp):
    """Local calendar date (YYYY-MM-DD) of an RFC 3339 timestamp, or None."""
    match = TIMESTAMP.match(stamp) if isinstance(stamp, str) else None
    if not match:
        return None
    base, fraction, zone = match.groups()
    text = base + ("." + fraction[:6].ljust(6, "0") if fraction else "") + ("+00:00" if zone == "Z" else zone)
    try:
        return datetime.fromisoformat(text).astimezone().date().isoformat()
    except ValueError:
        return None


def tally(files, today):
    """Per-day counts from history lines. Returns (days, unrecognized).

    days: {date: {"words", "takes", "ms", "pacedWords", "dests": {id: [words, takes, ms]}}}
    Only delivered, schema-1 entries count, once per id, on the local date of
    ts_start, and only for a day whose own file was read (so a day voxtype has
    already pruned keeps its snapshot counts).
    """
    present = set()
    days = {}
    seen = set()
    unrecognized = 0
    for date, blob in files:
        present.add(date)
        lines = blob.split(b"\n")[:LINES_CAP]
        del blob  # count, then drop: one file in memory at a time
        for raw in lines:
            try:
                entry = json.loads(raw)
            except ValueError:
                continue  # blank, cut off by the size cap, or mid-write
            if not isinstance(entry, dict):
                continue
            schema = entry.get("schema")
            if type(schema) is not int or schema != 1:
                unrecognized += 1
                continue
            if entry.get("outcome") != "delivered" or entry.get("delivered", True) is not True:
                continue
            entry_id = entry.get("id")
            text = entry.get("text")
            day = local_day(entry.get("ts_start"))
            if not isinstance(entry_id, str) or not entry_id or len(entry_id) > 128 or entry_id in seen:
                continue
            if not isinstance(text, str) or day is None or day > today:
                continue
            seen.add(entry_id)

            words = len(text.split())
            ms = entry.get("audio_ms")
            ms = ms if type(ms) is int and 0 < ms <= TAKE_MAX_MS else 0
            app = entry.get("app")
            dest = update.destination_id(app if isinstance(app, str) else "")

            row = days.setdefault(day, {"words": 0, "takes": 0, "ms": 0, "pacedWords": 0, "dests": {}})
            row["words"] += words
            row["takes"] += 1
            if ms:
                row["ms"] += ms
                row["pacedWords"] += words
            per_dest = row["dests"].setdefault(dest, [0, 0, 0])
            per_dest[0] += words
            per_dest[1] += 1
            per_dest[2] += ms
    # Only days whose own file was read: a pruned day keeps its snapshot counts.
    return {day: row for day, row in days.items() if day in present}, unrecognized


def ms_to_seconds(ms):
    return (ms + 500) // 1000


def merge_history(data, days, today):
    """Snapshot `data` with every day in `days` replaced by its history counts."""
    snap = update.base_snapshot(data, today)
    for date, row in days.items():
        seconds = ms_to_seconds(row["ms"])
        if date != today:
            update.upsert_day(snap["days"], date, row["words"], row["takes"], seconds)
            continue
        snap["words"] = row["words"]
        snap["takes"] = row["takes"]
        snap["seconds"] = seconds
        snap["pacedWords"] = row["pacedWords"] if seconds else 0
        dests = update.empty_destinations()
        for dest in dests:
            words, takes, ms = row["dests"].get(dest["id"], (0, 0, 0))
            dest.update(words=words, takes=takes, seconds=ms_to_seconds(ms))
        snap["destinations"] = dests
    snap["source"] = "history"
    snap["history"] = "on"
    return update.finish_snapshot(snap, today)


def main(argv=None):
    os.umask(0o077)  # state files and dirs are private from creation
    argv = list(sys.argv if argv is None else argv)
    path = session_path(argv)
    today = update.today_key()
    status = voxtype_status()
    days = {}
    if status == "on":
        # Read and count before taking the lock, so the hook never waits on it.
        days, unrecognized = tally(read_day_files(history_dir()), today)
        if unrecognized:
            # A newer history format: counting it could be wrong, so fall back
            # to the hook (batch takes) and say so in the panel.
            status = "unrecognized"
            days = {}
    with update.locked(path):
        data = update.load_snapshot(path)
        if status == "on":
            out = merge_history(data, days, today)
        else:
            snap = update.base_snapshot(data, today)
            snap["source"] = "hooks"
            snap["history"] = status
            out = update.finish_snapshot(snap, today)
        update.write_snapshot(path, out)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:
        sys.exit(1)  # never print anything that could carry history content
