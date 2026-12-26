"""Pair XCTest commands with synthetic app events by simulator system uptime."""
import csv
from math import ceil
from pathlib import Path
from statistics import median
import sys

events = []
for line in Path(sys.argv[1]).read_text().splitlines():
    t, kind, *args = line.split()
    events.append((float(t), kind, args))
commands = []
for line in Path(sys.argv[2]).read_text().splitlines():
    if line.startswith(("INPUT363 ", "MOVE363 ")):
        tag, phase, *step, t, ms = line.split()
        commands.append((float(t), tag, phase, float(ms)))

writer = csv.writer(sys.stdout, lineterminator="\n")
writer.writerow(["route", "metric", "count", "total_ms", "median_ms", "p95_ms", "max_ms"])
for route in ("INPUT363", "MOVE363"):
    sample = [(t, phase, ms) for t, tag, phase, ms in commands if tag == route]
    assert len(sample) == (20 if route == "INPUT363" else 135)
    begin = max(t for t, k, _ in events if k == "pid" and t < sample[0][0])
    end = min((t for t, k, _ in events if k == "pid" and t > begin), default=float("inf"))
    run = [(t, k, args) for t, k, args in events if begin <= t < end]
    def times(key):
        return [t for t, k, _ in run if k == key]

    def stats(key, values):
        values = sorted(values)
        numbers = [sum(values), median(values), values[ceil(len(values)*.95)-1], max(values)] if values else []
        writer.writerow([route, key, len(values)] + ([round(n, 2) for n in numbers] if numbers else [0,"","",""]))

    assert times("settingsBody")
    start, finish = times("activity")
    assert len(times("progress")) == 288 and len(times("checkpoint")) == 30
    assert len(times("mainStart")) == len(times("autoStart")) == 30
    assert len(times("activitySink")) == 2 and not times("queue")
    # A faster check can end during the last scripted moves. Classify by the
    # measured interval, never by the intended phase alone.
    assert all(t + ms < start for t,p,ms in sample if p.startswith(("idle","warmup")))
    assert all(t > finish for t,p,_ in sample if p == "settled")
    if route == "INPUT363":
        assert all(start < t and t+ms < finish for t,p,ms in sample if p.startswith("busy"))
    if "--require-lazy" in sys.argv[3:]:
        assert not times("capStart") and not times("fetchCapStart"), "stream-only catalog scan"
    stats("refresh", [finish-start])
    low, high = times("didSave"), times("checkpoint")
    opening = max(t for t in low if t < start)
    closing, = times("done")
    assert start < high[-1] < closing
    for event in ["didSave", "checkpoint", "broadcast", "queue", "downloadQueue", "pending",
                  "progress", "body-inline", "statusText", "body-root", "body-library",
                  "settingsBody", "activity", "activitySink", "request", "posted"]:
        writer.writerow([route, event, sum(opening <= t <= closing for t in times(event)), "", "", "", ""])
    for name in ["main", "merge", "auto", "cap", "fetchCap"]:
        stats(name, [b-a for a,b in zip(times(name+"Start"), times(name+"End"), strict=True)])
    stats("mainActorWait", [float(v[0]) for t,k,v in run if k=="wait" and start<t<finish])
    tab = None
    checks = []
    for t, k, v in run:
        if k == "select":
            tab = v[0]
        if k == "check" and int(v[0]) > 0 and start < t < finish:
            checks.append((tab, next(b for b in times("checked") if b >= t)-t))
    for scope in ["settings", "inbox", "library"]:
        stats(scope+"Membership", [duration for tab, duration in checks if tab == scope])
    for phase in (["idle","busy"] if route == "INPUT363" else ["idle","busy","settled"]):
        rows = [(t,p,ms) for t,p,ms in sample if p.startswith(phase)]
        if route == "MOVE363":
            if phase == "busy":
                active = [(t,p,ms) for t,p,ms in rows if start < t and t+ms < finish]
                assert len(active) >= 20
                stats("outsideOrCrossing", [ms for t,p,ms in rows if (t,p,ms) not in active])
                rows = active
            stats(phase+"Move", [ms for _,_,ms in rows])
            first_focus = []
            for t,_,ms in rows:
                matching = [b-t for b in times("focus") if t <= b <= t+ms]
                if matching:
                    first_focus.append(min(matching))
            stats(phase+"FirstFocusEvent", first_focus)
            if phase == "busy":
                pairs = list(zip(times("mainStart"), times("mainEnd"), strict=True))
                overlapping = [ms for t,_,ms in rows if any(t <= b and t+ms >= a for a,b in pairs)]
                stats("moveOverlappingCheckpoint", overlapping)
            continue
        for action in ["settings","up","down","inbox"]:
            stats(phase+"-"+action, [ms for _,p,ms in rows if p.endswith(action)])
        first = []
        for t, p, ms in rows:
            if p.endswith("inbox"):
                selected, = [s for s,k,v in run if k=="select" and v==["inbox"] and t<s<t+ms]
                first.append(min(r for r in times("inboxRow") if selected<r<t+ms)-selected)
        stats(phase+"Row", first)
