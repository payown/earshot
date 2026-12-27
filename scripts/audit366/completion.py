"""Relative times for the move nearest a result post. Never infer audible output."""
import csv
from pathlib import Path
import sys

events = [line.split() for line in Path(sys.argv[1]).read_text().splitlines()]
calls = [line.split(maxsplit=6) for line in Path(sys.argv[2]).read_text().splitlines()
         if line.startswith("MOVE366 ")]
out = csv.writer(sys.stdout, lineterminator="\n")
out.writerow("screen step overlap firstFocusMs postMs returnMs finishAfterPostMs success returnedCompletion".split())
for screen in sorted({row[1] for row in calls}):
    moves = [row for row in calls if row[1]==screen and row[2]=="active"]
    if not moves:
        continue
    first, last = float(moves[0][4]), float(moves[-1][4]) + float(moves[-1][5])
    sample = [(float(t), key, details) for t, key, *details in events if first <= float(t) <= last]
    posts = [u for u, k, _ in sample if k=="posted"]
    if not posts:
        print("No result post in movement window", screen, file=sys.stderr)
        continue
    post, = posts
    _, _, _, step, stamp, latency, words = next(m for m in reversed(moves) if float(m[4]) <= post)
    t, ms = float(stamp), float(latency)
    focus = [round(u-t, 2) for u, k, v in sample if k=="focus" and t<=u<=t+ms]
    finishes = [(round(u-post, 2), v[1] if v else "unrecorded") for u, k, v in sample
                if k=="speechEnd" and u>post and (not v or v[0]=="result")]
    out.writerow([screen, step, int(post<=t+ms), focus[0] if focus else "", round(post-t, 2),
                  round(ms, 2), *(finishes[0] if finishes else ("", "unknown")), int(words=="Library refreshed")])
