"""Summarize the last complete synthetic run, using simulator system uptime."""
from collections import Counter
import csv
from math import ceil
from pathlib import Path
from statistics import median
import sys

def rows(path):
    return [line.split() for line in Path(path).read_text().splitlines() if line.strip()]

trees = [(float(t), label, int(n), float(ms)) for tag, label, t, n, ms in
         (row for row in rows(sys.argv[2]) if row[0] == "TREE363")]
assert Counter(x[1] for x in trees) == dict(idle=6, busy=16, after=16, returned=12)
events = [(float(t), event, rest) for t, event, *rest in rows(sys.argv[1])]
events = events[max(i for i, row in enumerate(events) if row[1] == "pid"):]
def times(event):
    return [t for t, kind, _ in events if kind == event]

edges = times("activity")
assert len(edges) == 2
# Include the opening status save and synchronous closing observers.
start = max(t for t in times("didSave") if trees[0][0] < t < edges[0])
finish = times("checkpoint")[-1]
assert start <= edges[0] < finish <= edges[1]
done, = times("done")
background, = [t for t, kind, args in events if kind == "phase" and args == ["background"]]
inactive = min(t for t, kind, args in events if kind == "phase" and args == ["inactive"] and t > done)
active, = [t for t, kind, args in events if kind == "phase" and args == ["active"] and t > background]
assert trees[0][0] < start < finish <= done < background < active < trees[-1][0]
assert all({"idle": t < start, "busy": start < t < finish, "after": done < t < background,
            "returned": t > active}[label] for t, label, _, _ in trees)
keys = "progress checkpoint didSave broadcast queue activity activitySink load count settle badgeStart badgeEnd downloadQueue pending body-root body-library body-inline render request posted speechEnd focus".split()
if times("censusStart"):
    keys.extend("statusText countWorkerStart countWorkerEnd censusStart censusEnd iconStart iconEnd keyIn keyOut windowFocus voChange".split())
out = csv.writer(sys.stdout, lineterminator="\n")
out.writerow("phase seconds samples p95WaitMs maxWaitMs gapsOver30ms maxGapMs queries minNodes maxNodes medianQueryMs maxQueryMs waitsOver20ms overlappingQuery maxOutsideQueryMs".split() + keys)
for label, a, b in [("entry",times("seed")[0],trees[0][0]), ("idle",trees[0][0],start),
                    ("refresh",start,finish),
                    ("finish",finish,done+2000),("settled",done+2000,inactive),
                    ("home",inactive,active), ("return",active,active+2000),("resumed",active+2000,trees[-1][0]+trees[-1][3]+500)]:
    segment = [(kind,args) for t,kind,args in events if a <= t < b]
    counts = Counter(k for k,_ in segment)
    waits = sorted(float(v[0]) for k,v in segment if k == "wait")
    gaps = [float(v[0]) for k,v in segment if k == "gap"]
    # Report overlap separately. Keep all samples in the headline statistics.
    timed = [(t, float(v[0])) for t, k, v in events if a <= t < b and k == "wait"]
    outside = [w for t, w in timed if not any(
        begin <= t and t - w <= begin + duration for begin, _, _, duration in trees)]
    over = sum(w > 20 for w in waits)
    nodes = [n for t,_,n,_ in trees if a <= t < b]
    queries = [ms for t,_,_,ms in trees if a <= t < b]
    out.writerow([label,round((b-a)/1000,2),len(waits),round(waits[ceil(.95*len(waits))-1],2),
                  round(max(waits),2),len(gaps),round(max(gaps,default=0),2),len(nodes),
                  min(nodes,default=""),max(nodes,default=""),round(median(queries),2) if queries else "",
                  round(max(queries),2) if queries else "", over,
                  over - sum(w > 20 for w in outside), round(max(outside, default=0), 3)]+[counts[k] for k in keys])
