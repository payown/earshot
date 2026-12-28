#!/bin/bash
# Run from the feature checkout. Only use a disposable LP369 simulator.
set -euo pipefail
device=$1
derived=$2
lock=/tmp/earshot-heavy-test.lock
owner="Earshot-LP-iOS-$$-$(uuidgen)"
idle() {
    uptime
    if pgrep -x Runner.Worker || pgrep -x xcodebuild || pgrep -f '/qemu-system-[^ ]+ .*avd'; then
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
xcrun simctl list devices available | grep -F "LP369-Isolated ($device)" >/dev/null
if [[ ${3:-} == --replay-since ]]; then
    started=$4
else
    started=$(date +%s)
    suites=()
    for file in EarshotTests/ListeningPlaces*Tests.swift; do
        suites+=("-only-testing:EarshotTests/$(basename "$file" .swift)")
    done
    TEST_RUNNER_PLACES_SCALE=1 python3 -B scripts/places/run-native.py "$owner" -project Earshot.xcodeproj \
        -scheme Earshot -destination "platform=iOS Simulator,id=$device" \
        -derivedDataPath "$derived" -jobs 2 -parallel-testing-enabled NO \
        -only-testing:EarshotTests/GroupedTableTests \
        -only-testing:EarshotTests/PlacesLibraryTests \
        -only-testing:EarshotTests/CloudProjectionCoordinatorTests/testPlacesUnfollowDoesNotPublishPrivateDeleteOrReactivate \
        -only-testing:EarshotTests/CloudProjectionCoordinatorTests/testActiveRemoteSubscriptionPromotesCatalogAndRestartsGraphActivation \
        -only-testing:EarshotTests/CloudProjectionCoordinatorTests/testCatalogGraphStaysLocalAcrossEveryProjectionEntity \
        -only-testing:EarshotTests/SubscriptionRepositoryTests/testSubscribePromotesCatalogShellAndPreservesEpisodeUserState \
        -only-testing:EarshotTests/SubscriptionRepositoryTests/testBackgroundUnfollowUsesBackgroundExecutorAndRemovesOnlyTarget \
        -only-testing:EarshotUITests/EarshotUITests/testListeningPlacesSubscriptionReview \
        -only-testing:EarshotUITests/EarshotUITests/testListeningPlacesReceivingStartsOffInSettings \
        "${suites[@]}"
fi
fixtures=$(mktemp -d "$derived/places-results.XXXXXX")
echo "Native outputs in $fixtures"
python3 -B scripts/places/collect.py "$device" "$started" "$fixtures"
python3 -B scripts/places/guide.py "$fixtures/guide-reviewed.json"
nice -n 19 python3 -B scripts/places/peers.py "$fixtures/places-synthetic.json"
