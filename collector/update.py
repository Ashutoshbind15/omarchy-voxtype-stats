#!/usr/bin/env python3
"""Apply one take to session.json. Importable for tests; Qt-free like clock Model.js."""
import fcntl
import json
import os
import re
import sys
import tomllib
from contextlib import contextmanager
from datetime import datetime, timedelta
from pathlib import Path

DAYS_CAP = 42
# Keep in lockstep with StatsModel.js. Reject a snapshot that cannot be a
# 42-day counts file, and bound the arrays we walk even if it sneaks through.
SNAPSHOT_MAX_BYTES = 65536
DAYS_LOAD_CAP = 256
DEST_LOAD_CAP = 32

# Where the counts come from, written by collector/history.py; the panel
# reads `history`. "history": voxtype history (batch and live takes).
# "hooks": the post_process hook counts batch takes; live takes are not seen.
SOURCES = ("history", "hooks")
HISTORY_STATES = ("on", "off", "paused", "unrecognized", "unavailable")

# voxtype's [audio] max_duration_secs default; caps one take's seconds.
DEFAULT_MAX_DURATION_SECS = 300
CONFIG_MAX_BYTES = 262144

# Fixed buckets only. Match Hyprland class tokens (split on non-alnum), not
# loose substrings. Agent is the one extra preset: Omarchy stamps a single
# class on Super+agent windows (`org.omarchy.agent`). CLI agents inside a
# normal terminal stay terminal. Mail and notes stay Other.
DEST_ORDER = (
    ("browser", "Browser"),
    ("editor", "Editor"),
    ("terminal", "Terminal"),
    ("chat", "Chat"),
    ("agent", "Agent"),
    ("other", "Other"),
)
DEST_IDS = {dest_id for dest_id, _ in DEST_ORDER}
AGENT_CLASS = "org.omarchy.agent"
DEST_NEEDLES = (
    (("firefox", "chrome", "chromium", "brave", "zen", "vivaldi",
      "librewolf", "floorp", "qutebrowser", "msedge", "opera"), "browser"),
    (("cursor", "code", "zed", "nvim", "neovide", "helix", "kate",
      "sublime", "emacs", "codium", "vscodium", "vscode", "obsidian"), "editor"),
    (("kitty", "foot", "alacritty", "ghostty", "wezterm", "konsole",
      "terminal"), "terminal"),
    (("slack", "discord", "signal", "telegram", "element", "teams",
      "vesktop", "whatsapp"), "chat"),
)


def as_int(value):
    try:
        n = int(value)
    except (TypeError, ValueError):
        return 0
    return n if n > 0 else 0


def class_tokens(klass):
    return set(re.findall(r"[a-z0-9]+", (klass or "").lower()))


def destination_id(klass):
    hay = (klass or "").strip().lower()
    if not hay:
        return "other"
    if hay in DEST_IDS:
        return hay
    if AGENT_CLASS in hay:
        return "agent"
    toks = class_tokens(hay)
    if not toks:
        return "other"
    for needles, dest in DEST_NEEDLES:
        if toks.intersection(needles):
            return dest
    return "other"


def empty_destinations():
    return [
        {"id": dest_id, "label": label, "words": 0, "takes": 0, "seconds": 0}
        for dest_id, label in DEST_ORDER
    ]


def normalize_destinations(raw):
    by_id = {}
    if isinstance(raw, list):
        for index, row in enumerate(raw):
            if index >= DEST_LOAD_CAP:
                break
            if isinstance(row, dict) and row.get("id"):
                dest_id = str(row["id"])
                if dest_id in DEST_IDS:
                    by_id[dest_id] = row
            if len(by_id) >= len(DEST_ORDER):
                break
    dests = []
    for dest_id, label in DEST_ORDER:
        row = by_id.get(dest_id) or {}
        dests.append({
            "id": dest_id,
            "label": label,
            "words": as_int(row.get("words")),
            "takes": as_int(row.get("takes")),
            "seconds": as_int(row.get("seconds")),
        })
    return dests


def bump_destination(dests, dest_id, words, seconds):
    for row in dests:
        if row["id"] != dest_id:
            continue
        row["words"] += max(int(words or 0), 0)
        row["takes"] += 1
        if int(seconds or 0) >= 1:
            row["seconds"] += int(seconds)
        return dests
    return dests


def read_capped(path, limit=SNAPSHOT_MAX_BYTES):
    with open(path, "rb") as fh:
        blob = fh.read(limit + 1)
    if len(blob) > limit:
        return None
    return blob


def load_snapshot(path):
    try:
        blob = read_capped(path)
        if blob is None:
            return {}
        data = json.loads(blob.decode("utf-8"))
        if isinstance(data, dict):
            return data
    except Exception:
        pass
    return {}


def upsert_day(days, date, words, takes, seconds):
    for row in days:
        if row.get("date") == date:
            row["words"] = words
            row["takes"] = takes
            row["seconds"] = seconds
            return
    days.append({"date": date, "words": words, "takes": takes, "seconds": seconds})


def trim_days(days, today_key, cap=DAYS_CAP):
    y, m, d = (int(part) for part in today_key.split("-"))
    cutoff = datetime(y, m, d) - timedelta(days=cap - 1)
    kept = []
    raw = days if isinstance(days, list) else []
    for index, row in enumerate(raw):
        if index >= DAYS_LOAD_CAP:
            break
        try:
            parts = [int(part) for part in str(row["date"]).split("-")]
            stamp = datetime(parts[0], parts[1], parts[2])
        except Exception:
            continue
        if stamp >= cutoff:
            kept.append(row)
    kept.sort(key=lambda row: row["date"])
    if len(kept) > cap:
        kept = kept[-cap:]
    return kept


def base_snapshot(data, today):
    """Normalize a loaded snapshot and roll it over to `today`.

    A snapshot from an earlier date is parked in `days` and today's totals and
    destinations start from zero.
    """
    snap = {
        "source": data.get("source"),
        "history": data.get("history"),
        "words": as_int(data.get("words")),
        "seconds": as_int(data.get("seconds")),
        "pacedWords": as_int(data.get("pacedWords")),
        "takes": as_int(data.get("takes")),
        "destinations": normalize_destinations(data.get("destinations")),
        "days": [],
    }
    date = str(data.get("date") or "")

    raw_days = data.get("days")
    if isinstance(raw_days, list):
        for index, row in enumerate(raw_days):
            if index >= DAYS_LOAD_CAP:
                break
            if not isinstance(row, dict) or not row.get("date"):
                continue
            snap["days"].append({
                "date": str(row["date"]),
                "words": as_int(row.get("words")),
                "takes": as_int(row.get("takes")),
                "seconds": as_int(row.get("seconds")),
            })

    if date and date != today:
        upsert_day(snap["days"], date, snap["words"], snap["takes"], snap["seconds"])
        snap["words"] = snap["seconds"] = snap["pacedWords"] = snap["takes"] = 0
        snap["destinations"] = empty_destinations()
    return snap


def finish_snapshot(snap, today):
    """Turn a base_snapshot() dict back into the session.json shape."""
    seconds = snap["seconds"]
    wpm = (snap["pacedWords"] * 60 // seconds) if seconds >= 1 else 0
    days = list(snap["days"])
    upsert_day(days, today, snap["words"], snap["takes"], seconds)
    out = {"schemaVersion": 1}
    if snap.get("source") in SOURCES:
        out["source"] = snap["source"]
    if snap.get("history") in HISTORY_STATES:
        out["history"] = snap["history"]
    out.update({
        "date": today,
        "words": snap["words"],
        "seconds": seconds,
        "pacedWords": snap["pacedWords"],
        "wpm": wpm,
        "takes": snap["takes"],
        "destinations": snap["destinations"],
        "days": trim_days(days, today),
    })
    return out


def apply_take(data, inc_words, inc_seconds, today, destination=""):
    snap = base_snapshot(data, today)
    inc_words = max(int(inc_words or 0), 0)
    inc_seconds = max(int(inc_seconds or 0), 0)
    snap["words"] += inc_words
    snap["takes"] += 1
    if inc_seconds >= 1:
        snap["seconds"] += inc_seconds
        snap["pacedWords"] += inc_words
    bump_destination(snap["destinations"], destination_id(destination), inc_words, inc_seconds)
    return finish_snapshot(snap, today)


@contextmanager
def locked(session_path):
    """Hold session.json.lock so the hook and the history sync never write
    over each other's read-modify-write."""
    session_path = Path(session_path)
    session_path.parent.mkdir(parents=True, exist_ok=True)
    lock_path = session_path.with_name(session_path.name + ".lock")
    fd = os.open(lock_path, os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        yield
    finally:
        os.close(fd)


def voxtype_config():
    """voxtype's config.toml as a dict, or {} when missing or unreadable."""
    config_home = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")
    try:
        blob = read_capped(Path(config_home) / "voxtype" / "config.toml", CONFIG_MAX_BYTES)
        return tomllib.loads(blob.decode("utf-8")) if blob is not None else {}
    except (OSError, ValueError):
        return {}


def config_table(config, name):
    table = config.get(name)
    return table if isinstance(table, dict) else {}


def history_enabled(config):
    return config_table(config, "history").get("enabled") is True


def max_duration_secs(config):
    value = config_table(config, "audio").get("max_duration_secs")
    return value if type(value) is int and value > 0 else DEFAULT_MAX_DURATION_SECS


def write_snapshot(path, data):
    session_path = Path(path)
    session_path.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(data, separators=(",", ":")) + "\n"
    try:
        if read_capped(session_path) == text.encode("utf-8"):
            return  # unchanged: no rewrite, so the bar's file watch stays quiet
    except OSError:
        pass
    tmp = session_path.with_name(session_path.name + ".tmp")
    try:
        tmp.unlink()  # a leftover could carry a looser mode
    except FileNotFoundError:
        pass
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        fh.write(text)
    tmp.replace(session_path)
    try:
        session_path.chmod(0o600)
    except OSError:
        pass


def today_key():
    override = os.environ.get("TALK_STATS_TODAY")
    if override:
        return override
    return datetime.now().date().isoformat()


def hook_skips(config, data):
    """True when the post_process hook must not count this take.

    With history on in voxtype's config *now*, history.py counts every take
    from voxtype history; counting it in the hook too would double it. Decided
    from the live config, not the last sync, so turning history off counts
    again at once. The exception: the last sync could not read the history
    format and handed counting back to the hook.
    """
    return history_enabled(config) and data.get("history") != "unrecognized"


def main(argv=None):
    """Hook path: session.json words elapsed-seconds [class].

    `--history-enabled session.json` only answers hook_skips() through the
    exit status (0: skip) so collector/log can decide before it reads stdin.
    """
    os.umask(0o077)
    argv = list(sys.argv if argv is None else argv)
    if len(argv) > 2 and argv[1] == "--history-enabled":
        return 0 if hook_skips(voxtype_config(), load_snapshot(argv[2])) else 1
    session_path = Path(argv[1])
    inc_words = max(int(argv[2] or 0), 0)
    inc_seconds = max(int(argv[3] or 0), 0)
    klass = argv[4] if len(argv) > 4 else ""
    config = voxtype_config()
    # Seconds run from recording start to the hook, so a leftover stamp could
    # be hours old: cap at the configured max take length, not a fixed 60 s,
    # which cut long takes short and inflated WPM.
    inc_seconds = min(inc_seconds, max_duration_secs(config))
    with locked(session_path):
        data = load_snapshot(session_path)
        if hook_skips(config, data):
            return 0  # history turned on while this take was being counted
        write_snapshot(session_path, apply_take(data, inc_words, inc_seconds, today_key(), klass))
    return 0


if __name__ == "__main__":
    sys.exit(main())
