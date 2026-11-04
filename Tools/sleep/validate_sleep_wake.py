#!/usr/bin/env python3
"""Compare NOOP Stage A shadow sleep/wake export against a WHOOP sleeps.csv export.

Usage:
  python3 tools/sleep/validate_sleep_wake.py --whoop sleeps.csv --noop noop_sleep_wake_shadow.jsonl

Each line in the NOOP file is a JSON object with `sessions` array (from SleepWakeShadowExporter).
Cohen's kappa for stage agreement is deferred to Stage B (requires epoch-level labels).
"""

from __future__ import annotations

import argparse
import csv
import json
import math
import sys
from datetime import datetime
from typing import Any

DEFAULT_THRESHOLDS = {
    "onset_mae_min": 30.0,
    "wake_mae_min": 30.0,
    "asleep_mae_min": 45.0,
    "in_bed_mae_min": 45.0,
}


def parse_whoop_time(s: str) -> datetime | None:
    s = s.strip()
    if not s:
        return None
    for fmt in ("%Y-%m-%d %H:%M:%S", "%Y-%m-%dT%H:%M:%S"):
        try:
            return datetime.strptime(s, fmt)
        except ValueError:
            continue
    return None


def load_whoop(path: str) -> list[dict[str, Any]]:
    rows: list[dict[str, Any]] = []
    with open(path, newline="", encoding="utf-8") as f:
        reader = csv.DictReader(f)
        for row in reader:
            onset = parse_whoop_time(row.get("Sleep onset", ""))
            wake = parse_whoop_time(row.get("Wake onset", ""))
            if onset is None or wake is None:
                continue
            nap_raw = (row.get("Nap") or "").strip().lower()
            rows.append(
                {
                    "onset": onset,
                    "wake": wake,
                    "nap": nap_raw in ("true", "1", "yes"),
                    "asleep_min": float(row["Asleep duration (min)"]) if row.get("Asleep duration (min)") else None,
                    "in_bed_min": float(row["In bed duration (min)"]) if row.get("In bed duration (min)") else None,
                }
            )
    return rows


def load_noop_jsonl(path: str) -> list[dict[str, Any]]:
    sessions: list[dict[str, Any]] = []
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            obj = json.loads(line)
            for s in obj.get("sessions", []):
                sessions.append(s)
    return sessions


def mae(values: list[float]) -> float:
    return sum(values) / len(values) if values else float("nan")


def pct(values: list[float], p: float) -> float:
    if not values:
        return float("nan")
    s = sorted(values)
    i = min(len(s) - 1, max(0, int(math.ceil(p * len(s)) - 1)))
    return s[i]


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--whoop", required=True, help="WHOOP sleeps.csv path")
    ap.add_argument("--noop", required=True, help="NOOP shadow JSONL export path")
    ap.add_argument("--onset-mae-min", type=float, default=DEFAULT_THRESHOLDS["onset_mae_min"])
    ap.add_argument("--wake-mae-min", type=float, default=DEFAULT_THRESHOLDS["wake_mae_min"])
    ap.add_argument("--asleep-mae-min", type=float, default=DEFAULT_THRESHOLDS["asleep_mae_min"])
    ap.add_argument("--in-bed-mae-min", type=float, default=DEFAULT_THRESHOLDS["in_bed_mae_min"])
    args = ap.parse_args()

    whoop = load_whoop(args.whoop)
    noop = load_noop_jsonl(args.noop)
    if not whoop:
        print("No WHOOP sleep rows parsed", file=sys.stderr)
        return 2
    if not noop:
        print("No NOOP shadow sessions parsed", file=sys.stderr)
        return 2

    main_noop = [s for s in noop if s.get("isMain")]
    if not main_noop:
        main_noop = noop
    main_whoop = [w for w in whoop if not w["nap"]]
    if not main_whoop:
        main_whoop = whoop

    n = min(len(main_noop), len(main_whoop))
    onset_err: list[float] = []
    wake_err: list[float] = []
    asleep_err: list[float] = []
    inbed_err: list[float] = []

    for i in range(n):
        ns = main_noop[i]
        ws = main_whoop[i]
        n_on = datetime.utcfromtimestamp(int(ns["start"]))
        n_wake = datetime.utcfromtimestamp(int(ns["end"]))
        onset_err.append(abs((n_on - ws["onset"]).total_seconds()) / 60.0)
        wake_err.append(abs((n_wake - ws["wake"]).total_seconds()) / 60.0)
        if ws["asleep_min"] is not None and "tstMin" in ns:
            asleep_err.append(abs(float(ns["tstMin"]) - ws["asleep_min"]))
        if ws["in_bed_min"] is not None and "tibMin" in ns:
            inbed_err.append(abs(float(ns["tibMin"]) - ws["in_bed_min"]))

    print(f"Pairs compared (main nights): {n}")
    print(f"Onset MAE (min): {mae(onset_err):.1f}  p90: {pct(onset_err, 0.9):.1f}")
    print(f"Wake MAE (min):  {mae(wake_err):.1f}  p90: {pct(wake_err, 0.9):.1f}")
    if asleep_err:
        print(f"Asleep MAE (min): {mae(asleep_err):.1f}  p90: {pct(asleep_err, 0.9):.1f}")
    if inbed_err:
        print(f"In-bed MAE (min): {mae(inbed_err):.1f}  p90: {pct(inbed_err, 0.9):.1f}")

    failed = False
    if mae(onset_err) > args.onset_mae_min:
        print(f"FAIL onset MAE > {args.onset_mae_min}", file=sys.stderr)
        failed = True
    if mae(wake_err) > args.wake_mae_min:
        print(f"FAIL wake MAE > {args.wake_mae_min}", file=sys.stderr)
        failed = True
    if asleep_err and mae(asleep_err) > args.asleep_mae_min:
        print(f"FAIL asleep MAE > {args.asleep_mae_min}", file=sys.stderr)
        failed = True
    if inbed_err and mae(inbed_err) > args.in_bed_mae_min:
        print(f"FAIL in-bed MAE > {args.in_bed_mae_min}", file=sys.stderr)
        failed = True
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
