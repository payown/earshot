"""Run one child only. Yield with SIGINT to that exact xcodebuild if a CI worker starts."""
import signal
import subprocess
import sys
from pathlib import Path

owner = sys.argv[1]
receipt = Path("/tmp/earshot-heavy-test.lock/owner")

def busy():
    if not receipt.is_file() or receipt.read_text().strip() != owner:
        return True
    return subprocess.run(["pgrep", "-x", "Runner.Worker"], stdout=subprocess.DEVNULL).returncode != 1

if busy():
    sys.exit("No idle slot.")
with subprocess.Popen(["nice", "-n", "15", "xcodebuild", *([] if sys.argv[2] == "build" else ["test"]), *sys.argv[2:]]) as child:
    print("LP iOS owns xcodebuild", child.pid, flush=True)
    while True:
        try:
            sys.exit(child.wait(timeout=4))
        except subprocess.TimeoutExpired:
            if busy():
                print("Yielding this run to CI. Keeping all logs.", flush=True)
                child.send_signal(signal.SIGINT)
                child.wait()
                sys.exit(75)
