#!/bin/bash
# Run from the feature checkout. Only use a disposable LP369 simulator.
set -euo pipefail
device=78CF9DFA-CFF2-4A58-A126-A6378551DEAA
root=$1
lock=/tmp/earshot-heavy-test.lock
owner="Earshot-LP-iOS-$$-$(uuidgen)"
idle() {
    uptime
    python3 -c 'import os,sys; sys.exit("Host still busy") if os.getloadavg()[0] >= os.cpu_count() else None'
    if pgrep -x Runner.Worker || pgrep -x xcodebuild || pgrep -f '/qemu-system-[^ ]+'; then
        echo "Another job has priority." >&2
        return 1
    fi
}
idle
mkdir "$lock"
printf '%s\n' "$owner" > "$lock/owner"
release() {
    if [[ "$(cat "$lock/owner")" = "$owner" ]]; then
        mv "$lock/owner" "/tmp/$owner.receipt"
        rmdir "$lock"
    fi
}
trap release EXIT
idle
args=(-project "$root/Earshot.xcodeproj" -scheme Earshot -configuration Debug -jobs 2 -derivedDataPath "$root/DD")
run=(python3 -B scripts/places/run-native.py "$owner")
case "$2" in
  device)
    "${run[@]}" build "${args[@]}" -destination generic/platform=iOS DEVELOPMENT_TEAM=72PH974742 CODE_SIGN_STYLE=Automatic
    python3 scripts/places/trial.py "$root/DD/Build/Products/Debug-iphoneos/Earshot.app"
    ;;
  smoke)
    since=$(date +%s)
    xcrun simctl list devices available | grep -F "LP369-Isolated ($device)" >/dev/null
    "${run[@]}" "${args[@]}" -destination "platform=iOS Simulator,id=$device" -parallel-testing-enabled NO \
      -only-testing:EarshotTests/PlacesLibraryTests \
      -only-testing:EarshotTests/TrialSeedTests \
      -only-testing:EarshotUITests/TrialTests \
      -only-testing:EarshotUITests/EarshotUITests/testListeningPlacesSubscriptionReview \
      -only-testing:EarshotUITests/EarshotUITests/testListeningPlacesReceivingStartsOffInSettings
    python3 -B scripts/places/trial-replay.py "$root" "$device" "$since"
    ;;
  *) exit 2 ;;
esac
