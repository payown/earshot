"""Compare local generic iOS development builds. Do not read provisioning profiles or devices."""
from pathlib import Path
import hashlib
import plistlib
import subprocess
import sys

def check(root):
    subprocess.run(["codesign", "--verify", "--deep", "--strict", str(root)], check=True)
    entries = {}
    for path in [root, *root.rglob("*.app"), *root.rglob("*.appex")]:
        info = plistlib.loads((path / "Info.plist").read_bytes())
        uid = info["CFBundleIdentifier"]
        raw = subprocess.check_output(["codesign", "-d", "--entitlements", ":-", str(path)],
                                      stderr=subprocess.DEVNULL)
        entitlements = plistlib.loads(raw)
        assert entitlements["application-identifier"] == "72PH974742." + uid
        assert uid not in entries
        entries[uid] = entitlements
        print(uid, info["CFBundleShortVersionString"], info["CFBundleVersion"],
              entitlements.get("com.apple.security.application-groups", []),
              entitlements.get("com.apple.developer.icloud-container-identifiers", []),
              entitlements.get("get-task-allow"))
    exe = plistlib.loads((root / "Info.plist").read_bytes())["CFBundleExecutable"]
    print("Executable SHA256", hashlib.sha256((root / exe).read_bytes()).hexdigest())
    return entries

base = check(Path(sys.argv[1]))
assert "media.payown.earshot" in base
for build in sys.argv[2:]:
    assert check(Path(build)) == base, "Signing entitlement mismatch"
