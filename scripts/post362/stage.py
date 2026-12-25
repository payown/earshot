"""Add counters to a disposable 362 fixture. Run from the repo root."""
from pathlib import Path
import subprocess
import sys

here = Path(__file__).resolve().parent
dst = Path(sys.argv[1]).resolve()
subprocess.run([sys.executable, "-B", "scripts/performance362/stage.py", str(dst)], check=True)
screen = dst / "Earshot/Features/Inbox/Presentation/InboxScreen.swift"
code = screen.read_text()
for suite, probe in [("EarshotUITests/EarshotUITests", "Route"),
                     ("EarshotTests/SubscriptionRepositoryTests", "Probe")]:
    with (dst / (suite + ".swift")).open("a") as output:
        tests = (here / (probe + ".swift.txt")).read_text()
        if "reusing previous:" not in code:
            tests = tests.replace(", reusing: keep", "")
        output.write(tests)
for anchor, extra in [
    ("let loaded = try await resolveInboxEpisodes(", 'Audit.mark("snapshot"); '),
    ("rowContainer(for: episode, wide: wide)", None)
]:
    assert code.count(anchor) == 1
    replacement = (extra + anchor if extra else anchor +
                   '\n.onAppear { if episode === displayed.first { Audit.mark("inboxRow") } }')
    code = code.replace(anchor, replacement)
screen.write_text(code)

harness = dst / "Earshot/App/Screenshots/ScreenshotHarness.swift"
code = harness.read_text()
anchor = "try await Task.sleep(for: .milliseconds(250))"
assert code.count(anchor) == 1
harness.write_text(code.replace(anchor,
    'try await Task.sleep(for: .milliseconds(CommandLine.arguments.contains("-slow") ? 1200 : 250))'))
