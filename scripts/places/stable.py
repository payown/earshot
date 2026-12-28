"""Locate the independently extracted, pinned public release without changing QUILL."""
from pathlib import Path
import hashlib
import os
import sys

TAG = "quill-cast-v2.0.0-build.1"
COMMIT = "78f6a3020d66ffc6d94fd862e71086dfbf7b03b9"
root = Path(os.environ.get("CAST_STABLE", "/tmp/lp369ios/stable"))
for module, digest in {
    "subscriptions_sync": "e56a2fdc169c141e3b9601c9600eda835819aab2d52627668a90f3d8f1454268",
    "places_interchange": "44c8ad49702b8486e566ab299a8c2050df55d79eeeb6ad975031476a85064890",
    "listening_places": "8fb3495c4b2a8ea5a7486430354012c770d5f479188fc1292774f8a01e0eab9c",
}.items():
    source = root / "quill/core/sync" / (module + ".py")
    if not source.is_file() or hashlib.sha256(source.read_bytes()).hexdigest() != digest:
        raise RuntimeError("Set CAST_STABLE to an extracted copy of " + TAG + " at " + COMMIT)
sys.dont_write_bytecode = True
sys.path.insert(0, str(root))
