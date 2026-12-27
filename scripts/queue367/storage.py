"""Prepare a new simulator-only synthetic storage copy from a local commit."""
from pathlib import Path
import sys, subprocess, tarfile
dst = Path(sys.argv[1]).resolve()
dst.mkdir()
with subprocess.Popen(["git", "archive", sys.argv[2]], stdout=subprocess.PIPE) as p:
    with tarfile.open(fileobj=p.stdout, mode="r|") as archive:
        archive.extractall(dst, filter="data")
    assert p.wait() == 0
path = dst / "Earshot/App/EarshotApp.swift"
app = path.read_text()
assert app.count("@main\nstruct EarshotApp") == 1
path.write_text(app.replace("@main\nstruct EarshotApp", "struct EarshotApp") +
                Path(__file__).with_name("Storage.swift.txt").read_text())
