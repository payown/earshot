"""Require a full auto-queue refresh without per-checkpoint Inbox work."""
import sys
from pathlib import Path

lines = Path(sys.argv[2]).read_text().splitlines()
start = next(float(line.split()[2]) for line in lines if line.startswith("COLD366 AutoInbox "))
rows = [r for line in Path(sys.argv[1]).read_text().splitlines() if len(r := line.split()) > 1]
i = max(i for i, r in enumerate(rows) if r[1] == "pid" and float(r[0]) < start)
j = next((j for j, r in enumerate(rows) if j > i and r[1] == "pid"), len(rows))
events = rows[i:j]
assert [r[2:] for r in events if r[1]=="outcome"] == [["288", "0", "288"]]
a, b = [float(r[0]) for r in events if r[1]=="activity"]
active = [r for r in events if a <= float(r[0]) <= b]
counts = {key: sum(r[1]==key for r in active) for key in
          ["progress", "mainStart", "queue", "downloadQueue", "broadcast", "badgeStart", "global", "resolved"]}
print("AutoInbox", counts)
assert counts["progress"] == 288 and counts["broadcast"] == 2
assert counts["mainStart"] == counts["queue"] == counts["downloadQueue"] == 30
assert counts["resolved"] >= 1
assert all(r[2]=="2880" for r in active if r[1]=="resolved")
# One Inbox entry, plus first-content and final broadcasts. The Queue
# badge must still observe the individual queue mutations.
assert 1 <= counts["global"] <= 3 and 30 <= counts["badgeStart"] <= 32, counts
