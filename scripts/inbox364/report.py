"""Compare simulator event intervals by system uptime. No podcast text required."""
import csv
from collections import Counter, defaultdict
from math import ceil
from pathlib import Path
from statistics import median
import sys

events = [(float(t), k, args) for t, k, *args in
          (line.split() for line in Path(sys.argv[1]).read_text().splitlines())]
calls = [(mode, float(t), float(ms), result) for tag, mode, step, t, ms, result in
         (line.split() for line in Path(sys.argv[2]).read_text().splitlines() if line.startswith("MOVE364 "))]
out = csv.writer(sys.stdout, lineterminator="\n")
out.writerow(("mode phase seconds moves rows completion medianCall p95Call maxCall focusEvents medianFocus "
              "p95Focus waits p95Wait maxWait over100 active equal changed subSave didSave broadcast queue "
              "inboxBody check checkMs rowBody rowLabel progress syncStart syncEnd intents intentMs "
              "repair repairMs scalar scalarMs statesMs historyMs intentRows posted downloadQueue "
              "syncMoves feedMoves concurrentMoves rowP95 rowMax").split())

def p95(values):
    return round(sorted(values)[ceil(len(values)*.95)-1], 2) if values else ""

def mid(values):
    return round(median(values), 2) if values else ""

midway = "--mid" in sys.argv
for mode in (["sync"] if midway else ["sync", "both", "feed", "idle"]):
    moves = [(t, ms, r) for name, t, ms, r in calls if name == mode]
    assert len(moves) == (64 if midway else 46), (mode, len(moves))
    first = max(t for t, k, _ in events if k == "pid" and t < moves[0][0])
    last = min((t for t, k, _ in events if k == "pid" and t > first), default=float("inf"))
    data = [(t, k, v) for t, k, v in events if first <= t < last]

    by_name = defaultdict(list)
    for t, k, _ in data:
        by_name[k].append(t)

    def times(name):
        return by_name[name]

    assert [v for t, k, v in data if k == "launch"] == [[mode]]
    trial, = times("trial")
    settings, = [t for t, k, v in data if k == "select" and v == ["settings"]]
    back = next(t for t, k, v in data if t > settings and k == "select" and v == ["inbox"])
    assert not times("syncError")
    if mode in ["sync", "both"]:
        assert len(times("syncEnd")) == 1 and len(times("active")) == 288, (mode, len(times("active")))
    if mode in ["feed", "both"]:
        assert [v for t, k, v in data if k == "outcome"] == [["288", "0", "288"]]
        assert len(times("progress")) == 288
    def during(t, begin, finish):
        return bool(times(begin)) and times(begin)[0] <= t < times(finish)[0]
    assert trial < moves[0][0] < moves[-1][0] < settings
    start, end = moves[0][0], moves[-1][0]+moves[-1][1]
    windows = [("entry", trial, start), ("moves", start, end), ("away", settings, back),
               ("trial", trial, back)]
    if mode in ("sync", "both"):
        subStart, subEnd = times("active")[0], times("activeEnd")[-1]
        windows.append(("subscriptions", subStart, subEnd))
        if midway:
            assert any(t < subStart and r == "row" for t, ms, r in moves)
            assert sum(subStart <= t < subEnd and r == "row" for t, ms, r in moves) > 0
    for phase, a, b in windows:
        def elapsed(key):
            ends = times("checked" if key == "check" else key+"End")
            return round(sum(v-u for u, v in zip(times(key), ends, strict=True) if a <= u < b), 2)
        window = [(t, ms, r) for t, ms, r in moves if a <= t < b]
        lengths = [ms for t, ms, r in window]
        rows = [ms for _, ms, r in window if r == "row"]
        sync = {t for t, _, _ in window if during(t, "syncStart", "syncEnd")}
        feed = {t for t, _, _ in window if during(t, "progress", "outcome")}
        focus = [min(hits) for t, ms, r in window
                 if (hits := [u-t for u in times("focus") if t <= u <= t+ms])]
        waits = [float(v[0]) for t, k, v in data if k == "wait" and a <= t < b]
        c = Counter(k for t, k, v in data if a <= t < b)
        out.writerow([mode, phase, round((b-a)/1000, 3), len(window), sum(r=="row" for _,_,r in window),
                      sum(r=="completion" for _,_,r in window), mid(lengths), p95(lengths),
                      round(max(lengths), 2) if lengths else "", len(focus), mid(focus), p95(focus),
                      len(waits), p95(waits), round(max(waits), 2) if waits else "", sum(v>100 for v in waits),
                      c["active"], c["equal"], c["changed"], c["subSave"], c["didSave"], c["broadcast"],
                      c["queue"], c["inboxBody"], c["check"], elapsed("check"), c["rowBody"], c["rowLabel"],
                      c["progress"], c["syncStart"], c["syncEnd"], c["intents"], elapsed("intents"),
                      c["repair"], elapsed("repair"), c["scalar"], elapsed("scalar"), elapsed("states"),
                      elapsed("history"),
                      sum(int(v[0]) for t, k, v in data if a <= t < b and k == "intentRows")
                      if midway else "", c["posted"], c["downloadQueue"],
                      len(sync), len(feed), len(sync & feed), p95(rows),
                      round(max(rows), 2) if rows else ""])
    if "--require-clean" in sys.argv and mode in ("sync", "both"):
        assert len(times("equal")) == 288
        assert not times("subSave"), (mode, len(times("subSave")), "redundant subscription saves")
        if midway:
            counts = [int(v[0]) for t, k, v in data if k == "intentRows" and subStart <= t < subEnd]
            assert counts == [0] * 288, (len(counts), sum(counts), "unexpected pending-intent rows")
