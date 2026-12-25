"""Emit individual entry and chart samples from the numeric simulator probes."""
import csv
import sys
from pathlib import Path

out = csv.writer(sys.stdout, lineterminator="\n")
out.writerow("source size screen visit snapshot_ms row_ms starts count_ms settle_ms episodes query_count resolved_ms pairs validation_ms repeat_ms key_ms page_to_key_ms max_interval_ms".split())


def emit(name, scale, screen, index, events):
    start = events[0][0]

    def values(key):
        return [(t, args) for t, tag, *args in events if tag == key]

    def stamp(key):
        return next((t for t, *_ in values(key)), None)

    def diff(end, begin=start):
        return "" if end is None or begin is None else round(end - begin, 3)

    def pairs(a, b):
        return [y - x for (x, _), (y, _) in zip(values(a), values(b))]

    checks = [(t, a) for t, a in values("check") if a[0] != "0"]
    valid = [t for t, args in values("render") if args[0] != "0"]
    repeat = [t - max(x for x, _ in values("checked") if x < t) for t in valid]
    if screen == "library":
        assert len(values("settle")) == 1 and values("settle")[0][1] == (
            ["288", "57600"] if scale == "high" else ["24", "240"]
        )
    if screen == "inbox":
        assert len(values("global")) == 1 and values("resolved")[0][1] == (
            ["2880"] if scale == "high" else ["240"]
        )
    key = values("key")
    if screen == "chart" and not key:
        return
    out.writerow([name, scale, screen, key[0][1][0] if key else index,
                  diff(stamp("loaded"), stamp("load")), diff(stamp("row")),
                  len(values("count")), diff(stamp("settle"), stamp("count")), diff(stamp("settle")),
                  next((args[1] for _, args in values("settle")), ""),
                  len(values("global")), diff(stamp("resolved")), len(checks),
                  round(sum(pairs("check", "checked")), 3), round(sum(repeat), 3),
                  round(sum(pairs("key", "keyEnd")), 3), diff(stamp("key")) if events[0][1] == "page" else "",
                  round(max((float(a[0]) for _, a in values("gap")), default=0), 3)])


for filename in sys.argv[1:]:
    file = Path(filename)
    screen = None
    # A simulator reinstall can preserve the previous log. Read the most
    # recent small/large pair and reject an incomplete capture.
    lines = file.read_text().splitlines()
    start = max(i for i, line in enumerate(lines) if line.endswith(" launch -small"))
    assert sum(line.endswith(" launch -high") for line in lines[start:]) == 1
    for line in lines[start:] + ["0 launch end"]:
        t, tag, *args = line.split()
        if tag in ("launch", "select", "page") or (tag == "key" and screen == "library"):
            if screen:
                emit(file.stem, scale, screen, visits[screen], events)
            screen = None
            if tag == "launch":
                if args[0] == "-high":
                    assert visits == dict(library=3, inbox=3, chart=0)
                if args[0] == "end":
                    assert visits == dict(library=4, inbox=3, chart=4)
                scale = args[0].strip("-")
                visits = dict(library=0, inbox=0, chart=0)
            elif tag in ("key", "page"):
                screen = "chart"
            elif args[0] in ("library", "inbox"):
                screen = args[0]
            if screen:
                visits[screen] += 1
                events = []
        if screen:
            events.append([float(t), tag, *args])
