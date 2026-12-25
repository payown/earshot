"""Extract only synthetic Queue section and episode ordinals from AUDIT captures."""
import csv
import re
import sys
from pathlib import Path

out = csv.writer(sys.stdout, lineterminator="\n")
out.writerow(["run", "step", "headers", "first_show", "first_entry", "last_show", "last_entry", "buttons"])
for file in map(Path, sys.argv[1:]):
    for line in file.read_text().splitlines():
        match = re.fullmatch(r"AUDIT (flat|grouped|settled|queue\d+|next\d+|back\d+) (/.*)", line)
        if not match:
            continue
        name, root = match.groups()
        path = Path(root + ".txt").resolve()
        if "CoreSimulator/Devices/" not in str(path) or path.name != name + ".txt":
            raise ValueError("Expected the synthetic simulator runner's capture")
        text = path.read_text()
        headings = re.findall(r"StaticText, .*label: 'Program (\d+), \d+ episodes'", text)
        buttons = re.findall(r"Button, .*label: 'Entry (\d+), Program (\d+)", text)
        if not buttons:
            raise ValueError(f"No episode buttons in {name}")
        first, last = buttons[0], buttons[-1]
        out.writerow([file.stem, name, "/".join(headings), first[1], first[0], last[1], last[0], len(buttons)])
