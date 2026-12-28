"""Create a disposable Debug-only source copy or verify its offline device signature."""
import math
import plistlib
import shutil
import subprocess as sp
import sys
import tempfile
import wave
from pathlib import Path

import yaml

base = "6effb16153e71ebd887821fc26549e36b72e6c51"
bundle = "media.payown.earshot.lp369lab2"
team = "72PH974742"


def require(condition, message):
    if not condition:
        sys.exit(message)


def verify(app):
    sp.run(["codesign", "--verify", "--strict", "--deep", app], check=True)
    info = plistlib.loads((app / "Info.plist").read_bytes())
    require(info["CFBundleIdentifier"] == bundle and info["CFBundleDisplayName"] == "Places Lab"
            and info["EarshotCloudKitEnabled"] in (False, "NO")
            and info["UIBackgroundModes"] == ["audio"] and "CFBundleDocumentTypes" not in info
            and not (app / "Watch").exists() and not (app / "PlugIns").exists()
            and (app / "pulse.wav").is_file(), "Unexpected application contents")
    ent = plistlib.loads(sp.check_output(["codesign", "-d", "--entitlements", "-", "--xml", app]))
    identity = team + "." + bundle
    require(ent["application-identifier"] == identity and ent["get-task-allow"] is True
            and ent["com.apple.developer.team-identifier"] == team
            and ent.get("keychain-access-groups", [identity]) == [identity]
            and not set(ent).difference({"application-identifier", "get-task-allow",
                "com.apple.developer.team-identifier", "keychain-access-groups"}), "Unexpected rights")
    profile = plistlib.loads(sp.check_output(["security", "cms", "-D", "-i",
                                             app / "embedded.mobileprovision"]))
    require(profile["Entitlements"]["application-identifier"] in (identity, team + ".*")
            and profile["Entitlements"]["get-task-allow"] and profile.get("ProvisionedDevices"),
            "Missing matching development profile")
    print("Verified", identity, "development profile expires UTC", profile["ExpirationDate"])
    sp.run(["shasum", "-a", "256", app / info["CFBundleExecutable"]], check=True)


def replace(file, old, new):
    source = file.read_text()
    require(source.count(old) == 1, "Unexpected source " + str(file))
    file.write_text(source.replace(old, new))


def prepare():
    root = Path(tempfile.mkdtemp(prefix="places369-", dir="/private/tmp"))
    print(root, flush=True)
    with sp.Popen(["git", "archive", base, "Earshot", "EarshotUITests", "EarshotTests",
                   "project.yml", "docs/inbox-queue-downloads-guide.md"], stdout=sp.PIPE) as archive:
        sp.run(["tar", "-xf", "-", "-C", root], stdin=archive.stdout, check=True)
        require(archive.wait() == 0, "Incomplete source")
    project = root / "project.yml"
    spec = yaml.safe_load(project.read_text())
    spec["configs"] = {"Debug": "debug", "Release": "release"}
    spec["options"]["defaultConfig"] = "Debug"
    spec["schemes"] = {"Earshot": spec["schemes"]["Earshot"]}
    spec["targets"] = {k: spec["targets"][k] for k in ("Earshot", "EarshotTests", "EarshotUITests")}
    target = spec["targets"]["Earshot"]
    del target["dependencies"], target["entitlements"]
    target["settings"]["configs"] = {"Debug": target["settings"]["configs"]["Debug"]}
    for name, item in spec["targets"].items():
        item["settings"]["base"]["PRODUCT_BUNDLE_IDENTIFIER"] = bundle + name[len("Earshot"):].lower()
    project.write_text(yaml.safe_dump(spec, sort_keys=False))
    app = root / "Earshot/App"
    info = app / "Info.plist"
    data = plistlib.loads(info.read_bytes())
    for key in ("CFBundleDocumentTypes", "UTImportedTypeDeclarations", "BGTaskSchedulerPermittedIdentifiers"):
        data.pop(key)
    data.update(CFBundleDisplayName="Places Lab", UIBackgroundModes=["audio"])
    info.write_bytes(plistlib.dumps(data))
    replace(app / "EarshotApp.swift", "PhoneWatchConnectivity.shared.start(runtime: self)", "")
    replace(app / "EarshotApp.swift", "guard mode == .normal, entitlementContainer == nil else { return }",
            "guard Bundle.main.bundleIdentifier != \"" + bundle + "\" else { return }")
    replace(app / "PlaybackServicesActivation.swift", "self.settings.configure(context: context)",
            "try TrialLibrary.prepare(context)\n            self.settings.configure(context: context)")
    replace(app / "EarshotApp.swift", "isEnabled: runtime.shouldRunBackgroundServices,", "isEnabled: false,")
    replace(next(root.glob("Earshot/**/BackgroundFeedRefresher.swift")),
            ") async -> Bool {\n        guard activeRefreshTask == nil else {",
            ') async -> Bool {\n        guard Bundle.main.bundleIdentifier != "' + bundle + '" else { return false }\n        guard activeRefreshTask == nil else {')
    shutil.copyfile(Path(__file__).with_name("TrialSeedTests.swift"), root / "EarshotTests/TrialSeedTests.swift")
    shutil.copyfile(Path(__file__).with_name("TrialTests.swift"), root / "EarshotUITests/TrialTests.swift")
    shutil.copyfile(Path(__file__).with_name("trial.swift"), app / "TrialLibrary.swift")
    with wave.open(str(app / "pulse.wav"), "wb") as audio:
        audio.setparams((1, 1, 8000, 0, "NONE", ""))
        audio.writeframes(bytes(128 + int(12 * math.sin(i * math.pi / 10)) if i < 800 else 128
                                for i in range(8000)) * 180)
    sp.run(["xcodegen"], cwd=root, check=True)


if __name__ == "__main__":
    if len(sys.argv) == 1:
        prepare()
    else:
        verify(Path(sys.argv[1]))
