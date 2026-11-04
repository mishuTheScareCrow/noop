#!/usr/bin/env python3
"""Smoke test for validate_sleep_wake.py using repo fixture sleeps.csv."""

import json
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FIXTURE = ROOT / "Packages/StrandImport/Tests/StrandImportTests/Resources/sleeps.csv"
SCRIPT = ROOT / "tools/sleep/validate_sleep_wake.py"


def main() -> int:
    noop_line = {
        "algoVersion": 1,
        "sessions": [
            {
                "day": "2024-01-02",
                "start": 1704158100,
                "end": 1704184200,
                "isMain": True,
                "isNap": False,
                "tibMin": 455,
                "tstMin": 420,
                "solMin": 10,
                "wasoMin": 25,
                "efficiency": 0.92,
            }
        ],
    }
    with tempfile.NamedTemporaryFile("w", suffix=".jsonl", delete=False) as f:
        f.write(json.dumps(noop_line) + "\n")
        noop_path = f.name
    proc = subprocess.run(
        [sys.executable, str(SCRIPT), "--whoop", str(FIXTURE), "--noop", noop_path,
         "--onset-mae-min", "9999", "--wake-mae-min", "9999"],
        capture_output=True,
        text=True,
    )
    print(proc.stdout)
    if proc.returncode != 0:
        print(proc.stderr, file=sys.stderr)
    return proc.returncode


if __name__ == "__main__":
    raise SystemExit(main())
