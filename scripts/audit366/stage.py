"""Add probes and fixtures to a fresh simulator copy only. Run from the repository root."""
from pathlib import Path
import subprocess
import sys
import tempfile

here = Path(__file__).resolve().parent
dst = Path(sys.argv[1]).resolve()
history = "008fefc7238ace99d6cbf8f5dafbf28be319fbe5"
with tempfile.TemporaryDirectory(dir=Path.cwd()) as temp:
    base = Path(temp)
    for layer in ["post362", "refresh363", "active364"]:
        prefix = "scripts/" + layer
        for name in subprocess.check_output(["git", "ls-tree", "-r", "--name-only", history, "--", prefix],
                                            text=True).splitlines():
            if name.endswith(("/stage.py", ".swift.txt")):
                (base / name).parent.mkdir(parents=True, exist_ok=True)
                (base / name).write_bytes(subprocess.check_output(["git", "show", history + ":" + name]))
    for layer in ["accessibility", "performance362"]:
        (base / "scripts" / layer).symlink_to(here.parent / layer)
    subprocess.run([sys.executable, "-B", "scripts/active364/stage.py", str(dst)], cwd=base, check=True)

def edit(name, old, new):
    path, = dst.glob("Earshot*/**/" + name + ".swift")
    code = path.read_text()
    assert code.count(old) == 1, (name, old)
    path.write_text(code.replace(old, new))

edit("ScreenshotFixtures", "if ScreenshotHarness.isSeeding { Audit.seed",
     'if ScreenshotHarness.isSeeding && !CommandLine.arguments.contains("-speechMatrix") { Audit.seed')
anchor = "writer.insert(p)"
edit("ScreenshotHarness", anchor, anchor + """
            if CommandLine.arguments.contains("-auto366") { p.autoQueue = true }""")
anchor = "writer.insert(e)"
edit("ScreenshotHarness", anchor, anchor + """
                if CommandLine.arguments.contains("-largeQueue366"), j >= 10, j < 13 {
                    let n = i * 3 + j - 10
                    if n < 835 {
                        e.status = .inQueue
                        writer.insert(QueueItem(episode: e, position: n))
                    }
                }""")
anchor = "let headingPair = args.contains"
edit("ScreenshotFixtures", anchor, (here / "Numbered.swift.txt").read_text() + "            " + anchor)
edit("ScreenshotHarness", '_ in mark("speechEnd")', """event in
                let ok = event.userInfo?[UIAccessibility.announcementWasSuccessfulUserInfoKey] as? Bool
                let value = event.userInfo?[UIAccessibility.announcementStringValueUserInfoKey]
                let label = (value as? String) ?? (value as? NSAttributedString)?.string
                let tag = label == "Library refreshed" ? "result" : "other"
                mark("speechEnd " + tag + " " + (ok.map { $0 ? "true" : "false" } ?? "unknown"))
            """)
anchor = "@MainActor static func probe() {"
edit("ScreenshotHarness", anchor, anchor + (here / "Probe.swift.txt").read_text())
anchor = ".accessibilityFocused($focusedGroup, equals: group.kind)"
edit("QueueScreen", anchor, anchor + r'''
            .onAppear { Audit.mark("appear \(group.title) \(group.kind.hashValue)") }
            .onDisappear { Audit.mark("disappear \(group.title) \(group.kind.hashValue)") }''')
if "--frames" in sys.argv:
    edit("QueueScreen", anchor, anchor + r"""
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                Audit.mark("frame \(group.title) \(frame.minY) \(frame.maxY)")
            }""")
if "--viewport" in sys.argv:
    end = r"""        .environment(\.editMode, $queueEditMode)
    }

    /// A single heading"""
    edit("QueueScreen", end, r"""        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { r in
            Audit.mark("listY \(r.minY) \(r.maxY)")
        }
        .onScrollGeometryChange(for: [CGFloat].self) { g in
            [g.contentOffset.y, g.contentInsets.top, g.contentInsets.bottom, g.containerSize.height,
             g.visibleRect.minY, g.visibleRect.maxY]
        } action: { _, values in
            Audit.mark("viewport \(values)")
        }
""" + end)
    if "--inset-trial" in sys.argv:
        edit("QueueScreen", end, "        .padding(.top, 1)\n" + end)
if "--row-trial" in sys.argv:
    # Diagnostic only. Keep the native header view but change its list placement.
    edit("QueueScreen", """                } header: {
                    groupHeader(group, folderGrouping: folderGrouping)
                }""", "                }")
    old = """                Section {
                    ForEach(group.episodes) { episode in"""
    edit("QueueScreen", old, old.replace("                    ForEach", """
                    groupHeader(group, folderGrouping: folderGrouping)
                    ForEach""".lstrip("\n")))
with (dst / "EarshotUITests/EarshotUITests.swift").open("a") as f:
    for test in ["Refresh", "Queue", "Rotation", "Keyboard"]:
        f.write((here / (test + ".swift.txt")).read_text())
