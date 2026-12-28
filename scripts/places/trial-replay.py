"""Replay only the fresh, named lab output, even after simulator shutdown."""
import json
from pathlib import Path
import subprocess
import sys

root = Path(sys.argv[1]).resolve(strict=True)
device = sys.argv[2]
since = float(sys.argv[3])
inventory = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "--json"]))
matches = [Path(d["dataPath"]).resolve() for group in inventory["devices"].values() for d in group
           if d["udid"] == device and d["name"] == "LP369-Isolated"]
if len(matches) != 1:
    sys.exit("Not the isolated simulator")
paths = [p for p in matches[0].glob("Containers/Data/Application/*/Documents/trial369-peer.json")
         if p.resolve() == p and p.is_file() and p.stat().st_mtime >= since and p.stat().st_size <= 16384]
if len(paths) != 1 or json.loads(paths[0].read_bytes())["device"] != "01234567":
    sys.exit("Missing or ambiguous fresh lab fixture")
out = root / ("replay-" + str(int(since)))
out.mkdir()
copy = out / "01234567.json"
copy.write_bytes(paths[0].read_bytes())
subprocess.run([sys.executable, "-B", Path(__file__).resolve().with_name("trial-cast.py"), copy],
               cwd=out, check=True)
