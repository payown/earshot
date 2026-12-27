"""Cross-reference simulator uptime stamps. No extrapolation to audible speech."""
import csv
from math import ceil
from pathlib import Path
import sys

events = []
for line in Path(sys.argv[1]).read_text().splitlines():
    try:
        t, key, *details = line.split()
        events.append((float(t), key, details))
    except ValueError:
        continue  # Wrapped synthetic utterance
events.sort()
lines = Path(sys.argv[2]).read_text().splitlines()
out = csv.writer(sys.stdout, lineterminator="\n")

def stats(samples):
    values = sorted(samples)
    if not values:
        return [""] * 3
    return [round(values[ceil(len(values) * p) - 1], 1) for p in (.5, .95, 1)]

def isolate(t):
    start = max(u for u, k, _ in events if u <= t and k == "pid")
    end = min((u for u, k, _ in events if u > start and k == "pid"), default=float("inf"))
    return [(u, k, v) for u, k, v in events if start <= u < end]

out.writerow(("screen phase seconds moves median p95 max over1000 focusCount focusMedian focus95 focusMax "
              "cpuPct mainWait95 mainWaitMax waitsOver100 saves checkpoints callbackMs progress "
              "statusReads bodyLibrary bodySettings inboxChecks checkMs renders alerts queuePosts badgeLoads snapshots coldTap coldRow").split())
for line in lines:
    if not line.startswith("COLD366 "):
        continue
    _, screen, cold, tap = line.split()
    data = isolate(float(cold))
    def times(key):
        return [u for u, k, v in data if k == key]
    moves = [(phase, float(t), float(ms)) for name, tab, phase, i, t, ms, *_ in
             (l.split() for l in lines if l.startswith("MOVE366 " + screen + " "))]
    incomplete = len(moves) != 108
    if incomplete:
        print(f"{screen} incomplete, {len(moves)} of 108 calls. Inspect XCTest failure.", file=sys.stderr)
        assert "--partial" in sys.argv[3:]
    assert [v for u, k, v in data if k == "outcome"] == [["288", "0", "288"]]
    assert len(times("overlapRejected")) == 1 and len(times("progress")) == 288
    start, end = times("activity")
    selected = next(u for u, k, v in data if k == "select" and v == ["inbox"])
    row = next(t for t in times("inboxRow") if t >= selected)
    for name in ["idle", "active", "steady", "tail", "settled", "whole"]:
        batch = [(t, ms) for phase, t, ms in moves if (phase == name and (name != "active" or start <= t < end))
                 or (name == "steady" and phase == "active" and start <= t and t+ms < end-1000)
                 or (name == "tail" and phase == "active" and t >= end)]
        if name == "whole":
            a, b = start, end
        elif not batch:
            continue
        else:
            a, b = batch[0][0], batch[-1][0] + batch[-1][1]
            if name == "active":
                b = min(end, b)
            if name == "tail":
                a = end
        def count(k):
            return sum(a <= t < b for t in times(k))
        def spans(begin, finish):
            return [u-t for t, u in zip(times(begin), times(finish), strict=True) if a <= t < b]
        samples = [(u, float(v[0]), float(v[1])) for u, k, v in data if a <= u < b and k == "cpu"]
        # Use enqueue time so a long wait crossing completion is not attributed to the tail.
        waits = [float(v[1]) for u, k, v in data if k == "cpu" and a <= u-float(v[1]) < b]
        cpu = 100*(samples[-1][1]-samples[0][1])/(samples[-1][0]-samples[0][0]) if len(samples)>1 else None
        calls = [ms for t, ms in batch]
        focus = [min(matches) for t, ms in batch if (matches := [u-t for u in times("focus") if t <= u <= t+ms])]
        callbacks = spans("mainStart", "mainEnd")
        checks = spans("check", "checked")
        out.writerow([screen + (" (incomplete)" if incomplete else ""), name, round((b-a)/1000, 2), len(batch), *stats(calls), sum(ms>=1000 for ms in calls),
                      len(focus), *stats(focus), round(cpu, 1) if cpu is not None else "", *stats(waits)[1:],
                      sum(w>100 for w in waits), count("didSave"), len(callbacks), round(sum(callbacks), 1),
                      count("progress"), count("statusText"), count("body-library"), count("settingsBody"),
                      len(checks), round(sum(checks), 1), count("render"), count("posted"), count("queue"), count("badgeStart"), count("global"),
                      round(float(tap), 1) if name == "idle" else "", round(row-selected, 1) if name=="idle" else ""])
