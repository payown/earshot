"""Compare per-trigger scan counts, transfer starts and observer signals."""
from pathlib import Path
import sys
import csv

out = csv.writer(sys.stdout, lineterminator="\n")
out.writerow("build trigger phase queue_items first_ms second_ms starts_cumulative inbox_signals status_checkpoints".split())
for index, name in enumerate(sys.argv[1:]):
    seen = set()
    for line in Path(name).read_text().splitlines():
        if line.startswith("PHASE "):
            _, trigger, phase = line.split()
            scans = []
        if line.startswith("SCAN "):
            _, rows, ms = line.split()
            assert int(rows) == 501
            scans.append(round(float(ms), 3))
        if line.startswith("TOTAL "):
            _, route, result, starts, inbox, checkpoints = line.split()
            assert (route, result) == (trigger, phase)
            seen.add((route, result))
            single = route == "single"
            changed = phase == "changed"
            out.writerow([361 + index, route, result, 501, *scans, *([""] * (2-len(scans))), starts, inbox, checkpoints])
            assert len(scans) == (2 - index if changed else int(single))
            assert int(starts) == 1
            assert int(inbox) == (0 if single else 1 + int(changed))
            assert int(checkpoints) == int(not single)
    assert len(seen) == 8
