"""Stage a local, offline diagnostic. Only modifies a fresh disposable copy."""
from pathlib import Path
import subprocess
import sys

here = Path(__file__).parent
dst = Path(sys.argv[1]).resolve()
subprocess.run([sys.executable, "-B", "scripts/active364/stage.py", str(dst)], check=True)
if "--364" in sys.argv or "--candidate" in sys.argv:
    for name in ["CloudProjection", "IdentityRepairService"]:
        path = Path("Earshot/Data/Persistence", name + ".swift")
        (dst / path).write_bytes(subprocess.check_output(["git", "show", "6811d243:" + str(path)]))
if "--364" in sys.argv:
    patch = subprocess.check_output(["git", "diff", "-U1", "6811d243", "ae8e08b1", "--", "Earshot"])
    subprocess.run(["git", "apply", "-C1"], cwd=dst, input=patch, check=True)

def edit(name, anchor, extra, before=False):
    path, = dst.glob("Earshot/**/" + name + ".swift")
    code = path.read_text()
    assert code.count(anchor) == 1, (name, anchor)
    path.write_text(code.replace(anchor, extra + anchor if before else anchor + extra))

with (dst / "EarshotUITests/EarshotUITests.swift").open("a") as output:
    route = (here / "Route.swift.txt").read_text()
    if "--mid" in sys.argv:
        route = route.replace('["sync", "both", "feed", "idle"]', '["sync"]')
        route = route.replace("0..<46", "0..<64")
    output.write(route)
with (dst / "Earshot/App/Screenshots/ScreenshotHarness.swift").open("a") as output:
    seed = (here / "Seed.swift.txt").read_text()
    if "--mid" in sys.argv:
        seed = seed.replace('let worker = await', 'try! await Task.sleep(for: .seconds(13)); let worker = await')
    output.write(seed)

edit("ScreenshotHarness", "writer.insert(p)", "p.createdAt = old; ", True)
edit("ScreenshotHarness", "guard startProbe else { return }", "\n        seedProjection(writer, old: old)")
edit("RootView", "let oldTab = currentTab", "if newTab == .inbox { Audit.enteredInbox() }; ", True)
edit("EpisodeRow", "// A remote unfollow cascades", 'let _ = Audit.mark("rowBody")\n        ', True)
edit("EpisodeRow", "private var accessibilityLabel: String {", '\n        Audit.mark("rowLabel")')
edit("InboxScreen", "if let selectedFolder {\n        let _ = Audit.mark", 'let _ = Audit.mark("inboxBody")\n            ', True)
edit("CloudProjection", "// Exclude only exact raw", 'Audit.mark("active"); defer { Audit.mark("activeEnd") }\n        ', True)
edit("CloudProjection", "if modelContext.hasChanges { try remoteSubscriptionSave(modelContext) }",
     'Audit.mark(changed ? "changed" : "equal"); if modelContext.hasChanges { Audit.mark("subSave") }\n        ', True)
for anchor, label in [
    ("private func applyRemoteEpisodeStates(", "states"),
    ("private func applyRemoteListeningHistory(", "history")]:
    path = dst / "Earshot/Data/Persistence/CloudProjection.swift"
    code = path.read_text()
    start = code.index(anchor)
    edit("CloudProjection", code[start:code.index("-> Bool {",start)+9],
         f'\n        Audit.mark("{label}"); defer {{ Audit.mark("{label}End") }}')
edit("IdentityRepairService", "func allScalarPodcasts() throws -> [Podcast] {",
     '\n        Audit.mark("scalar"); defer { Audit.mark("scalarEnd") }')
edit("IdentityRepairService", "let podcasts = try PodcastIdentityService(context: context).allScalarPodcasts()\n        var report",
     'Audit.mark("repair"); defer { Audit.mark("repairEnd") }\n        ', True)

path = dst / "Earshot/Data/Persistence/IdentityRepairService.swift"
code = path.read_text()
start = code.index("try context.fetch", code.index("static func intents(prefix:"))
end = code.index(".compactMap {", start)
probe = 'Audit.mark("intents"); defer { Audit.mark("intentsEnd") }\n        '
fetch = code[start:end]
# Count actual matches inside the same lookup in the mid-traversal runs.
if "--mid" in sys.argv:
    probe += f"let matches = {fetch}\n        " + r'Audit.mark("intentRows \(matches.count)")'
    fetch = "matches"
    probe += "\n        "
path.write_text(code[:start] + probe + "return " + fetch + code[end:])
