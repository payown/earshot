"""Report intervals from the app's entry362.log. Use a dedicated simulator."""
import csv
import sys
from pathlib import Path

out = csv.writer(sys.stdout, lineterminator="\n")
out.writerow("build,phase,route,visit,refresh_active,first_row_ms,query_ms,resolve_ms,rows,nonempty_checks,checks_ms,key_calls,key_ms,saves,inbox_posts,max_gap_ms".split(","))


def emit(build, phase, route, visit, busy, events):
    start = events[0][0]

    def stamps(label):
        return [t for t, key, args in events if key == label]

    def elapsed(end, begin=None):
        finishes = stamps(end)
        starts = [start] if begin is None else stamps(begin)
        if not starts or not finishes:
            return ""
        return round(finishes[0] - starts[0], 2)

    gaps = [float(args[0]) for t, key, args in events if key == "gap"]
    rows = [args[0] for t, key, args in events if key == "resolved"]
    checks = [(t, int(args[0])) for t, key, args in events if key == "check"]
    costs = [end - start for (start, count), end in zip(checks, stamps("checked")) if count]
    keys = zip(stamps("key"), stamps("keyEnd"))
    out.writerow([build, phase, route, visit, int(busy), elapsed("inboxRow"),
                  elapsed("snapshot", "global"), elapsed("resolved", "snapshot"),
                  "/".join(rows), len(costs), round(sum(costs), 2), len(stamps("key")),
                  round(sum(b-a for a, b in keys), 3), len(stamps("didSave")),
                  len(stamps("broadcast")), round(max(gaps, default=0), 2)])


for path in map(Path, sys.argv[1:]):
    lines = path.read_text().splitlines()
    first = max(i for i, line in enumerate(lines) if line.endswith(" launch -idle"))
    events = []
    route = ""
    for line in lines[first:] + ["0 launch end"]:
        time, key, *args = line.split()
        if key in {"select", "launch", "activity", "page"} or (key == "key" and route != "chart"):
            if events:
                emit(path.stem, phase, route, visit, active, events)
            events = []
            if key == "launch":
                phase, active, inbox = args[0], False, 0
            if key == "activity":
                active = not active
            route = {"key": "chart", "page": "chart", "activity": "activity"}.get(key, args[0] if args else key)
            if key == "launch":
                route = "startup"
            if route == "inbox":
                inbox += 1
            visit = inbox if route == "inbox" else ""
            if route == "chart":
                visit = int(args[0]) + (25 if key == "page" else 0)
        events.append((float(time), key, args))
