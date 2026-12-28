#!/bin/bash
# Single-process Swift wire test for hosts without a free simulator.
# Accept only the synthetic tree. The SwiftData replay runs separately.
set -euo pipefail
base=Earshot/Features/ListeningPlaces
input=EarshotTests/Fixtures/ListeningPlaces/cast-tree.json
work=$(mktemp -d)
pin=a8d49b4d55d77cea47d6531e91d0143adf92437a
for file in vectors.json abcdef12.json 1234abcd.json duplicate-key.invalid SHA256SUMS; do
    git -C "$HOME/code/earshot-android" show "$pin:src/androidTest/assets/places-v1/$file" > "$work/$file"
done
(cd "$work" && shasum -a 256 -c SHA256SUMS)
cmp "$work/abcdef12.json" EarshotTests/Fixtures/ListeningPlaces/android-library.json
{
    sed '/^actor ListeningPlacesFileTransport/,$d' "$base/Data/ListeningPlacesFileTransport.swift"
    sed -n '/^enum ListeningPlacesFileError/,$p' "$base/Data/ListeningPlacesFileTransport.swift"
    cat "$base/Domain/ListeningPlacesFormat.swift" "$base/Domain/ListeningPlacesInboundParser.swift" "$base/Domain/PlacesLibrary.swift"
    cat "$base/Domain/ListeningPlacesMergePlanner.swift"
    sed '/^import SwiftData/,$d' EarshotTests/ListeningPlacesGuideTests.swift
    echo 'try ListeningPlacesGuide.run()'
    echo 'print("Guide 1 through 16, 20 and 21 passed")'
    cat <<'SWIFT'
let root = URL(filePath: CommandLine.arguments[3])
let duplicate = try Data(contentsOf: root.appending(path: "duplicate-key.invalid"))
precondition(!PlacesJSONKeys.unambiguous(duplicate))
let corpus = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appending(path:"vectors.json"))) as! [String: Any]
let cases = corpus["cases"] as! [String: [String: Any]]
let expected = corpus["expected"] as! [String: Any]
let clock = PlacesRow.date(expected["clock"] as! String)!
let own = expected["local_writer"] as! String
let id = ListeningPlacesFormat.episodeID(guid: "  guid  ", enclosureURL: "")
precondition(cases.count == 17)
for (name, item) in cases {
    let data = try JSONSerialization.data(withJSONObject: item["document"]!)
    let file = try ListeningPlacesInboundParser.parse(data: data, now: clock)
    let device = file.deviceID
    let library = item["library"] as! Bool
    let rows = library ? PlacesEvent.read([.init(fileName: device + ".json", data: data)], own: own, now: clock) : []
    let ids = file.entries.map { $0.record.id } + rows.map { $0.id }
    if name == "missing-folder" {
        precondition(ids.isEmpty && !PlacesRow.validFolder("folder:unknown"))
    } else if name == "malformed" {
        precondition(rows.isEmpty && ids == [id,id,id] && file.futureClockCorrectionCount == 1)
        precondition(file.entries.first?.record.positionMilliseconds == 0)
    } else {
        let wanted = (item["expected_ids"] as! [String]).filter { !$0.hasPrefix("file:") }
        precondition(ids.sorted() == wanted.sorted(), name)
    }
    let remote = file.entries.map { ListeningPlacesRemoteEvent(deviceID: device, entry: $0) }
    func decide(_ loaded: Bool) -> ListeningPlacesMergeDecision {
        ListeningPlacesMergePlanner.decide(id: id, local: .knownNoEvent, remote: remote,
                                            isLoaded: loaded, ownDeviceID: own)
    }
    if name == "conflicting-duplicate" { precondition(decide(false) == .keepLocal) }
    if name == "rewind" || name == "old-and-new" {
        guard case .apply(let fact) = decide(false) else { fatalError(name) }
        precondition(fact.positionMilliseconds == 250 && decide(true) == .deferLoaded(fact))
    }
    if name == "clamped" { precondition(file.entries.first?.record.positionMilliseconds == 30000) }
    if name == "played" { precondition(file.entries.first?.record.played == true) }
}
print("17 Android vectors checked. iOS rejects nonhex folder keys, omits file audio and normalizes negative and future playback values.")

let now = Date(timeIntervalSince1970: 1_798_500_000)
let peer = try Data(contentsOf: URL(filePath: CommandLine.arguments[1]))
let records = PlacesEvent.read([.init(fileName: "1234abcd.json", data: peer)], own: "abc123ab", now: now)
var rows = records.map(\.row)
precondition(rows.count == 4)
let leaf = rows.firstIndex { $0.name == "Early" }!
precondition(rows[leaf].parent == "folder:a4888af4")
precondition(rows.first { $0.name == "Talk" }?.parent == "folder:4813494d")
precondition(rows.first { !$0.folder }?.folders == ["folder:9f91161f", "folder:4813494d"])
rows[leaf].updated_at = PlacesRow.stamp(now)
rows[leaf].name = "Late"
let base = try ListeningPlacesFormat.encodedDeviceFile(deviceID: "abc123ab", appVersion: "earshot/1.3.2",
                                                      writtenAt: now, records: [])
let result = try PlacesPublication.compose(base, rows: rows, label: false, prior: nil)!
let replay = try PlacesPublication.compose(base, rows: rows, label: false, prior: result)
precondition(replay == nil)
try result.write(to: URL(filePath: CommandLine.arguments[2]), options: .atomic)
print("Swift wire parser, renamed folder, ordered memberships and no-op replay passed")
SWIFT
} > "$work/replay.swift"
nice -n 19 xcrun swift -swift-version 6 "$work/replay.swift" "$input" "$1/places-tree.json" "$work"
