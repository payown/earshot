"""Collect only the three fresh test outputs on the named disposable simulator."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys

device, since, output = sys.argv[1:]
inventory = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "--json"]))
matches = [d for group in inventory["devices"].values() for d in group
           if d["udid"] == device and d["name"] == "LP369-Isolated"]
if len(matches) != 1:
    sys.exit("Expected exactly one disposable Listening Places test simulator.")
# Xcode can power down the simulator when testing ends. get_app_container
# requires a running device. simctl's dataPath works in either state.
base = Path(matches[0]["dataPath"]).resolve() / "Containers/Data/Application"
files = {"guide-reviewed.json": "a1b2c3d4", "places-tree.json": "abc123ab", "places-synthetic.json": "abc123ab"}
containers = set()
for name, writer in files.items():
    found = [p for p in base.glob("*/Documents/" + name)
             if p.resolve() == p and p.is_file() and p.stat().st_mtime >= float(since) and p.stat().st_size <= 8192]
    if len(found) != 1:
        sys.exit("Expected one fresh synthetic output for " + name)
    source = found[0]
    containers.add(source.parent)
    raw = source.read_bytes()
    obj = json.loads(raw)
    if len(containers) != 1 or obj["device"] != writer or obj["format"] != "listening-places/1":
        sys.exit("Unexpected synthetic writer or container.")
    for row in obj["records"]:
        for key in ("feed_url", "feed"):
            if key in row and row[key] not in ("https://example.org/clean", "https://example.org/feed"):
                sys.exit("Unexpected fixture feed.")
    with (Path(output) / name).open("xb") as stream:
        stream.write(raw)
    print(name, hashlib.sha256(raw).hexdigest())
