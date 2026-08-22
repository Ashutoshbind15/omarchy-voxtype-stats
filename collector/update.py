#!/usr/bin/env python3
"""Apply one take to session.json. Importable for tests; Qt-free like clock Model.js."""
import json
import os
import sys
from datetime import datetime, timedelta
from pathlib import Path

DAYS_CAP = 42


def as_int(value):
    try:
        n = int(value)
    except (TypeError, ValueError):
        return 0
    return n if n > 0 else 0


def load_snapshot(path):
    try:
        data = json.loads(Path(path).read_text(encoding="utf-8"))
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
    for row in days:
        try:
            parts = [int(part) for part in str(row["date"]).split("-")]
            stamp = datetime(parts[0], parts[1], parts[2])
        except Exception:
            continue
        if stamp >= cutoff:
            kept.append(row)
    kept.sort(key=lambda row: row["date"])
    return kept


def apply_take(data, inc_words, inc_seconds, today):
    words = as_int(data.get("words"))
    seconds = as_int(data.get("seconds"))
    paced = as_int(data.get("pacedWords"))
    takes = as_int(data.get("takes"))
    date = str(data.get("date") or "")

    days = []
    raw_days = data.get("days")
    if isinstance(raw_days, list):
        for row in raw_days:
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

    words += max(int(inc_words or 0), 0)
    takes += 1
    if int(inc_seconds or 0) >= 1:
        seconds += int(inc_seconds)
        paced += max(int(inc_words or 0), 0)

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
        "days": trim_days(days, today),
    }


def write_snapshot(path, data):
    session_path = Path(path)
    session_path.parent.mkdir(parents=True, exist_ok=True)
    tmp = session_path.with_name(session_path.name + ".tmp")
    tmp.write_text(json.dumps(data, separators=(",", ":")) + "\n", encoding="utf-8")
    tmp.replace(session_path)


def today_key():
    override = os.environ.get("VOX_BOARD_TODAY")
    if override:
        return override
    return datetime.now().date().isoformat()


def main(argv=None):
    argv = list(sys.argv if argv is None else argv)
    session_path = Path(argv[1])
    inc_words = max(int(argv[2] or 0), 0)
    inc_seconds = max(int(argv[3] or 0), 0)
    write_snapshot(
        session_path,
        apply_take(load_snapshot(session_path), inc_words, inc_seconds, today_key()),
    )


if __name__ == "__main__":
    main()
