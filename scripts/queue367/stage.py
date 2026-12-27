"""Layer simulator-only grouped Queue routes on the existing offline 366 fixture."""
from pathlib import Path
import subprocess
import sys

root = Path(__file__).resolve().parent
dst = Path(sys.argv[1]).resolve()
subprocess.run([sys.executable, "-B", root.parent / "audit366/stage.py", dst], check=True)

def edit(name, anchor, value):
    path, = dst.glob("Earshot*/**/" + name + ".swift")
    body = path.read_text()
    assert body.count(anchor) == 1, (name, anchor)
    path.write_text(body.replace(anchor, value))

anchor = "@MainActor static func probe() {"
edit("ScreenshotHarness", anchor, anchor + """
        #if EARSHOT_GROUPED_TABLE_PREVIEW
        GroupTableController.record = { mark("table " + $0) }
        #endif
        mark("start367")""")
with (dst / "EarshotUITests/EarshotUITests.swift").open("a") as f:
    f.write((root / "Routes.swift.txt").read_text())
anchor = 'settings.setLaunchScreen(.inbox)'
edit("ScreenshotHarness", anchor, anchor + """
        if CommandLine.arguments.contains("-group367") { settings.setQueueGrouping(.podcast) }""")
path = dst / "Earshot/App/RootView.swift"
code = path.read_text()
anchor = 'Audit.mark("badgeEnd")'
assert code.count(anchor) == 2
before, between, after = code.split(anchor)
path.write_text(before + anchor + r'; Audit.mark("inboxBadge \(loaded.count)")' + between +
                anchor + r'; Audit.mark("queueBadge \(loaded.count)")' + after)
# Optional app-local Dynamic Type request on a separate disposable run.
if "--large-text" in sys.argv:
    anchor = 'let args = ["-speechMatrix", "-numbered366"] + (even ? ["-even366"] : [])'
    edit("EarshotUITests", anchor, anchor + ' + ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]')
if "--layout" in sys.argv or "--large-text" in sys.argv:
    anchor = 'Self.record?("snapshot")'
    edit("GroupTableBridge", anchor, anchor + r'''
            Self.record?("layout \(next.state.size) \(tableView.traitCollection.preferredContentSizeCategory.rawValue)")''')
    anchor = 'Self.record?("cell")'
    edit("GroupTableBridge", anchor, anchor + r'''
        Self.record?("width \(tableView.bounds.width)")''')
if "--toolbar" in sys.argv:
    anchor = '''                    if !speech.hasPrefix("Podcast ") || (reverse && speech.hasPrefix("Podcast 01,")) { break }
                }
            }'''
    edit("EarshotUITests", anchor, anchor + '''
            guard speech.hasPrefix(first + " Heading") else { return XCTFail("Missing first group on return") }
            for previous in [true, false] {
                let expected = previous ? "Queue Heading" : first + " Heading"
                if touch {
                    if previous { app.swipeUp() } else { app.swipeDown() }
                } else {
                    app.typeKey(previous ? .upArrow : .downArrow, modifierFlags: [.control,.option])
                }
                speech = try await read(speech)
                print("EDGE367", speech)
                XCTAssertTrue(speech.hasPrefix(expected))
            }''')
