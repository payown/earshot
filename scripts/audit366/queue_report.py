"""Retain exact simulator speech, process-relative heading identity and viewport evidence."""
import csv
from pathlib import Path
import sys

rotor = "--rotor" in sys.argv
events = []
for line in Path(sys.argv[1]).read_text().splitlines():
    fields = line.split()
    if len(fields) >= 2 and fields[1] in {"pid", "appear", "disappear", "ax"}:
        events.append((float(fields[0]), fields[1], fields[2:]))
events.sort()
lines = [row.split(maxsplit=6) for row in Path(sys.argv[2]).read_text().splitlines()
         if row.startswith("ROUTE366 " if rotor else "QUEUE366 ")]
out = csv.writer(sys.stdout, lineterminator="\n")
out.writerow("distance direction ordinal heading returnedSpeech callMs firstMatchedFocusMs midY object group lifecycle".split())
for goal in [15, 25, 30]:
    steps = [r for r in lines if int(r[1]) == goal]
    assert steps, ("missing queue route", goal)
    if rotor:
        assert any(line in (f"PAD366 rotor {goal} Headings", f"PHONE366 rotor {goal} Headings")
                   for line in Path(sys.argv[2]).read_text().splitlines())
    started = float(steps[0][4])
    pid = max(t for t, k, _ in events if k == "pid" and t < started)
    last = pid
    objects, groups = {}, {}
    for _, _, direction, ordinal, stamp, elapsed, speech in steps:
        t, ms = float(stamp), float(elapsed)
        header = "Heading" in speech
        expected = ("Podcast " if header else "Opening ") + ordinal.zfill(2)
        assert expected in speech
        end = t + ms
        changes = [(k, v) for u, k, v in events if last < u <= end and k in ("appear", "disappear")]
        for k, v in changes:
            if v[0] == "Podcast":
                assert groups.setdefault(v[1], v[2]) == v[2], ("changed group identity", v[1])
        focus = [(u, v) for u, k, v in events if last < u <= end and k == "ax"
                 and " ".join(v[2:]).startswith(expected)]
        latency = y = obj = ""
        if focus:
            u, v = focus[0]
            latency = round(u-t, 1) if u>=t else ""
            y = round(float(v[1]), 1)
            obj = objects.setdefault(v[0], len(objects)+1)
        group = ordinal.zfill(2)
        assert group in groups and focus, ("missing realization or matching focus", goal, direction, expected)
        out.writerow([goal, direction, ordinal, int(header), speech, round(ms, 1), latency, y, obj, group,
                      " ".join(("+" if k=="appear" else "-") + v[1] for k, v in changes if v[0]=="Podcast")])
        last = end
    expected = [1] + list(range(2,goal+2)) + list(range(goal,0,-1))
    assert [int(r[3]) for r in steps if "Heading" in r[6]] == expected
    assert len(steps) == 1 + (2 if rotor else 4)*goal
    assert len(set(groups.values())) == len(groups), "distinct group tokens required"
