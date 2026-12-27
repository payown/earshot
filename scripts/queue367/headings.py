"""Check numbered route utterances against app-side focus in a synthetic run."""
from pathlib import Path
from statistics import median
import sys

log, events = [Path(p).read_text().splitlines() for p in sys.argv[1:]]
focus = [(float(t), obj, " ".join(words)) for line in events if " ax ObjectIdentifier(" in line
         for t,_,obj,y,*words in [line.split()]]
routes = []
for line in log:
    if not line.startswith("ROUTE366 "):
        continue
    _, distance, direction, ordinal, t, duration, *label = line.split()
    if direction == "start":
        routes.append((int(distance), []))
        continue
    routes[-1][1].append((int(ordinal), float(t), float(duration), " ".join(label)))
assert routes
for n, moves in routes:
    assert [i for i,*_ in moves] == list(range(2,n+2)) + list(range(n,0,-1))
    ids = {}
    elapsed = []
    for i, start, duration, speech in moves:
        heading = f"Podcast {i:02d}, {24 if i<=7 else 23} episodes"
        assert speech.startswith(heading + " Heading"), speech
        hits = [(t,obj) for t,obj,label in focus if start <= t <= start+duration+100 and label == heading]
        assert hits, (n,i,start)
        t,obj = hits[0]
        ids.setdefault(i,set()).add(obj)
        elapsed.append(t-start)
    print(n,"moves",len(moves),"revisited IDs stable", sum(len(ids[i])==1 for i in range(2,n+1)),
          "of",n-1,"focus median/max ms",round(median(elapsed),1),round(max(elapsed),1),
          "first reverse ms", round(elapsed[n],1),"driver median ms",round(median(m[2] for m in moves),1))
