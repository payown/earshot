"""Preserve unexpected rotor destinations without relaxing the route assertions."""
import csv
from pathlib import Path
import sys

events = sorted((float(r[0]), r[1], r[2:]) for line in Path(sys.argv[1]).read_text().splitlines()
                if len(r := line.split()) > 1 and r[1] in {"pid", "frame", "ax", "appear", "disappear"})
log = Path(sys.argv[2]).read_text().splitlines()
out = csv.writer(sys.stdout, lineterminator="\n")
frames = "--frames" in sys.argv
extra = ["driver", "startDeltaMs", "realizedFrames"] if frames else []
out.writerow("distance direction expected returnedSpeech callMs matchedFocusMs midY object focusSequence lifecycle".split() + extra)
for index, line in enumerate(log):
    if not line.startswith("ROUTE366 "):
        continue
    _, goal, direction, expected, start, elapsed, speech = line.split(maxsplit=6)
    t, ms = float(start), float(elapsed)
    if direction == "start":
        selection = next(r for r in log[index+1:] if r.startswith("ROUTE366 ") or r.endswith(" rotor " + goal + " Headings"))
        assert selection in (f"PHONE366 rotor {goal} Headings", f"PAD366 rotor {goal} Headings")
        driver = "touch" if selection.startswith("PHONE366") else "keyboard"
        objects, groups, realized, bounds = {}, {}, set(), {}
        previous = None
        last = max(u for u, k, _ in events if k == "pid" and u < t)
    changes, focus = [], []
    matched = ["", "", ""]
    for u, k, v in events:
        if not last < u <= t+ms:
            continue
        if k == "ax":
            label = " ".join(v[2:])
            obj = objects.setdefault(v[0], len(objects)+1)
            name = label.split(",")[0]
            focus.append(f"{name}@{u-t:.1f}#{obj}")
            if not matched[2] and speech.startswith(label + " Heading"):
                matched = [round(u-t, 1) if u>=t else "", round(float(v[1]), 1), obj]
        elif k == "frame" and v[0] == "Podcast":
            bounds[v[1]] = f"{float(v[2]):.1f}..{float(v[3]):.1f}"
        elif k in ("appear", "disappear") and v[0] == "Podcast":
            assert groups.setdefault(v[1], v[2]) == v[2], ("changed group identity", v[1])
            (realized.add if k == "appear" else realized.discard)(v[1])
            changes.append(("+" if k=="appear" else "-")+v[1])
    if frames:
        extra = [driver, round(t-previous, 1) if previous else "",
                 " ".join(i+"@"+bounds.get(i, "?") for i in sorted(realized))]
        if direction != "start":
            previous = t
    out.writerow([goal, direction, expected, speech, round(ms, 1), *matched, " / ".join(focus), " ".join(changes)] + extra)
    last = t+ms
