#!/usr/bin/env python3
"""Apply one take to session.json. Importable for tests; Qt-free like clock Model.js."""
import json
import os
import re
import sys
from datetime import datetime, timedelta
from pathlib import Path

DAYS_CAP = 42
# Keep in lockstep with StatsModel.js. Reject a snapshot that cannot be a
# 42-day counts file, and bound the arrays we walk even if it sneaks through.
SNAPSHOT_MAX_BYTES = 65536
DAYS_LOAD_CAP = 256
DEST_LOAD_CAP = 32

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


def apply_take(data, inc_words, inc_seconds, today, destination=""):
    words = as_int(data.get("words"))
    seconds = as_int(data.get("seconds"))
    paced = as_int(data.get("pacedWords"))
    takes = as_int(data.get("takes"))
    date = str(data.get("date") or "")
    dests = normalize_destinations(data.get("destinations"))
    dest = destination_id(destination)

    days = []
    raw_days = data.get("days")
    if isinstance(raw_days, list):
        for index, row in enumerate(raw_days):
            if index >= DAYS_LOAD_CAP:
                break
            if not isinstance(row, dict) or not row.get("date"):
                continue
            days.append({
                "date": str(row["date"]),
                "words": as_int(row.get("words")),
                "takes": as_int(row.get("takes")),
                "seconds": as_int(row.get("seconds")),
            })

    if date and date != today:
        upsert_day(days, date, words, takes, seconds)
        words = seconds = paced = takes = 0
        dests = empty_destinations()

    inc_words = max(int(inc_words or 0), 0)
    inc_seconds = max(int(inc_seconds or 0), 0)
    words += inc_words
    takes += 1
    if inc_seconds >= 1:
        seconds += inc_seconds
        paced += inc_words

    dests = bump_destination(dests, dest, inc_words, inc_seconds)

    wpm = (paced * 60 // seconds) if seconds >= 1 else 0
    upsert_day(days, today, words, takes, seconds)
    return {
        "schemaVersion": 1,
        "date": today,
        "words": words,
        "seconds": seconds,
        "pacedWords": paced,
        "wpm": wpm,
        "takes": takes,
        "destinations": dests,
        "days": trim_days(days, today),
    }


def write_snapshot(path, data):
    session_path = Path(path)
    session_path.parent.mkdir(parents=True, exist_ok=True)
    tmp = session_path.with_name(session_path.name + ".tmp")
    tmp.write_text(json.dumps(data, separators=(",", ":")) + "\n", encoding="utf-8")
    tmp.chmod(0o600)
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


def main(argv=None):
    argv = list(sys.argv if argv is None else argv)
    session_path = Path(argv[1])
    inc_words = max(int(argv[2] or 0), 0)
    inc_seconds = max(int(argv[3] or 0), 0)
    klass = argv[4] if len(argv) > 4 else ""
    write_snapshot(
        session_path,
        apply_take(
            load_snapshot(session_path),
            inc_words,
            inc_seconds,
            today_key(),
            klass,
        ),
    )


if __name__ == "__main__":
    main()
