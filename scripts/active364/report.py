"""Read the disposable simulator's numeric events and corresponding XCTest output."""
import csv
from math import ceil
from pathlib import Path
from statistics import median
import sys

events = [(float(t), k, args) for t, k, *args in
          (line.split() for line in Path(sys.argv[1]).read_text().splitlines())]
lines = Path(sys.argv[2]).read_text().splitlines()
calls = [(mode, float(t), float(ms), result) for tag, mode, phase, step, t, ms, result in
         (line.split() for line in lines if line.startswith("FOCUS364 "))]
rows = [(mode, float(ms)) for tag, mode, visit, t, ms in
        (line.split() for line in lines if line.startswith("ROW364 "))]
out = csv.writer(sys.stdout, lineterminator="\n")
out.writerow(("mode phase seconds moves medianCall p95Call maxCall focusEvents medianFocus p95Focus "
              "other completion saves callbacks callbackMs progress inlineBodies textReads "
              "inboxChecks inboxMs renders waits p95Wait maxWait posts settingsBodies "
              "libraryBodies focusNotifications overlappingPost nextInboxRow nextSnapshot tapToHittable").split())


def timings(values):
    values = sorted(values)
    if not values:
        return [0, "", "", ""]
    return [len(values), round(median(values), 2), round(values[ceil(len(values)*.95)-1], 2),
            round(max(values), 2)]


modes = ["changed"] if "--folders" in sys.argv[3:] else ["changed", "304", "unchanged", "failures"]
for mode in modes:
    moves = [(t, ms, r) for name, t, ms, r in calls if name == mode]
    assert len(moves) == 86
    first = max(t for t, k, _ in events if k == "pid" and t < moves[0][0])
    last = min((t for t, k, _ in events if k == "pid" and t > first), default=float("inf"))
    data = [(t, k, v) for t, k, v in events if first <= t < last]

    def times(name):
        return [t for t, k, v in data if k == name]

    assert [v for t, k, v in data if k == "launch"] == [[mode]]
    inserted = 288 if mode == "changed" else 0
    assert [v for t, k, v in data if k == "outcome"] == [
        ["288", "72" if mode == "failures" else "0", str(inserted)]]
    assert len(times("overlapRejected")) == int(mode == "changed")
    assert len(times("progress")) == 288 and len(times("activitySink")) == 2
    start, end = times("activity")
    idle, busy = [t for t, k, v in data if k == "select" and v == ["settings"]]
    cold, warm, back = [t for t, k, v in data if k == "select" and v == ["inbox"]]
    _, idleTap, backTap = [ms for name, ms in rows if name == mode]
    assert cold < idle < warm < start < busy < moves[14][0] < end < moves[-1][0] < back
    assert any(start <= t < busy for t in times("statusText")), "Missing live Library status"
    assert any(t > back and k == "resolved" and v == [str(2880+inserted)] for t, k, v in data)
    assert any(t > back and k == "render" and v == [str(2880+inserted)] for t, k, v in data)
    # Keep tab selection and VoiceOver enablement separate from steady navigation.
    for phase, a, b in [("idle", moves[0][0], moves[13][0]+moves[13][1]+1),
                        ("entry", busy, moves[14][0]), ("checking", moves[14][0], end),
                        ("post", end, back), ("whole", start, end)]:
        window = [(t, ms, r) for t, ms, r in moves if a <= t < b]

        def count(key):
            return sum(a <= t < b for t in times(key))

        focus = [min(hits) for t, ms, r in window
                 if (hits := [u-t for u in times("focus") if t <= u <= t+ms])]
        checks = [next(u for u in times("checked") if u >= t)-t for t, k, v in data
                  if a <= t < b and k == "check" and int(v[0]) > 0]
        main = [u-t for t, u in zip(times("mainStart"), times("mainEnd"), strict=True) if a <= t < b]
        waits = [float(v[0]) for t, k, v in data if k == "wait" and a <= t < b]
        visit = ["", "", ""]
        if phase in ["idle", "post"]:
            selection, tap = (warm, idleTap) if phase == "idle" else (back, backTap)
            visit = [round(min(t for t in times(k) if t > selection)-selection, 2)
                     for k in ["inboxRow", "resolved"]] + [round(tap, 2)]
        out.writerow([mode, phase, round((b-a)/1000, 2), *timings([v for t, v, r in window]),
                      *timings(focus)[:3], sum(r == "different" for t, v, r in window),
                      sum(r == "completion" for t, v, r in window), count("didSave"), len(main),
                      round(sum(main), 2), count("progress"), count("body-inline"), count("statusText"),
                      len(checks), round(sum(checks), 2), count("render"), len(waits), *timings(waits)[2:],
                      count("posted"), count("settingsBody"), count("body-library"), count("focus"),
                      sum(any(t <= u <= t+ms for u in times("posted")) for t, ms, _ in window), *visit])
        if phase == "checking" and "--require-quiet" in sys.argv[3:]:
            assert not checks and count("statusText") == 0, (mode, len(checks), count("statusText"))
