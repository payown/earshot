"""Summarize the synthetic testTableRefresh run. Durations use shared simulator uptime."""
from collections import Counter
from math import ceil
from pathlib import Path
import sys

driver, app = [Path(p).read_text().splitlines() for p in sys.argv[1:]]
start = max(i for i, line in enumerate(app) if line.endswith(" start367"))
events = [(float(t), k, v) for line in app[start:] for t, k, *v in [line.split()]]
begin, end = [t for t,k,_ in events if k == "activity"]
print("Refresh ms", round(end-begin), "badge counts",
      [(round(t-begin), k, v[0]) for t,k,v in events if k.endswith("Badge")])
print("Table totals", Counter(v[0] for _,k,v in events if k == "table"))

def summary(numbers):
    values = sorted(numbers)
    return [round(values[ceil(p * len(values))-1], 2) for p in (0.5, 0.95, 1)] if values else []

for phase in ["idle","active","settled"]:
    first, = [float(s.split()[2]) for s in driver if s.startswith("HOLD367 "+phase+" ")]
    moves = [(float(t),float(dt), " ".join(label)) for line in driver if line.startswith("STEP367 "+phase+" ")
             for _,_,_,t,dt,*label in [line.split()]]
    if phase == "active":
        moves = [(t,dt,label) for t,dt,label in moves if begin <= t <= t+dt <= end]
    assert moves and (phase != "settled" or first > end)
    last = moves[-1][0] + moves[-1][1]
    window = [(t,k,v) for t,k,v in events if first <= t <= last]
    print(phase, "n",len(moves), "driver ms", summary([dt for _,dt,_ in moves]),
          "labels", Counter(label[:12] for _,_,label in moves))
    cpu = [(float(v[0]),float(v[1])) for _,k,v in window if k == "cpu"]
    print("main CPU ms",round(cpu[-1][0]-cpu[0][0]),"of",round(last-first),
          "main scheduling ms",summary([wait for _,wait in cpu]))
    print("table",Counter(v[0] for _,k,v in window if k=="table"),
          "updates",Counter(k for _,k,_ in window if k in ["progress","checkpoint","badgeEnd","didSave"]))
    focus = [(t, v[0], " ".join(v[2:])) for t,k,v in window if k == "ax"]
    print("focus objects", len(set(ident for _,ident,_ in focus)), "focus changes during hold",
          sum(t < moves[0][0] for t,_,_ in focus))
    delays = [next((a-t for a,_,s in focus if t<=a<=t+dt+100 and label.startswith(s[:10])), None)
              for t,dt,label in moves]
    matched = [d for d in delays if d is not None]
    print("matching AX",len(matched), "ms", summary(matched))
    for prefix in ["Show 000", "Audio 0 10"]:
        subset = [d for (_,_,label),d in zip(moves, delays) if d is not None and label.startswith(prefix)]
        print(prefix, "n",len(subset), "focus ms", summary(subset))

# The Inbox badge settles just outside the refresh activity interval.
# Check the entire continuous navigation sequence, including the settlement gap.
enter, = [float(s.split()[2]) + float(s.split()[3]) for s in driver if s.startswith("ENTER367 active")]
rest = [(t,k,v) for t,k,v in events if t > enter]
print("post-entry table", Counter(v[0] for t,k,v in rest if k == "table"))
focus = [(t, v[0], " ".join(v[2:])) for t,k,v in rest if k == "ax"]
print("post-entry focus", Counter(label[:12] for _,_,label in focus),
      "identities",len(set(ident for _,ident,_ in focus)))
for t,k,v in rest:
    if k != "inboxBadge":
        continue
    previous = [(i, s[:12]) for a,i,s in focus if a < t]
    following = [(i, s[:12]) for a,i,s in focus if a > t]
    print("badge",v, "active focus before",previous[-1][1] if previous else None,
          "next focus", following[0][1] if following else None)

# Fail the specific unchanged-topology control without making a speech claim.
assert [v[0] for _,k,v in events if k == "inboxBadge"][-1] == "3168"
assert set(v[0] for _,k,v in events if k == "queueBadge") == {"835"}
assert any(k == "progress" and enter < t < end for t,k,v in rest)
assert any(k == "inboxBadge" and t >= end for t,k,v in rest)
assert len({ident for _,ident,_ in focus}) == 2
assert {label[:12] for _,_,label in focus} == {"Audio 0 10, ", "Show 000, 3 "}
if any(k == "table" for _,k,_ in events):
    assert sum(k == "table" and v == ["snapshot"] for _,k,v in events) == 1
    assert 0 < sum(k == "table" and v == ["cell"] for _,k,v in events) < 835
    assert {v[0] for _,k,v in rest if k == "table"} == {"unchanged"}
