#!/bin/bash
# Single-process macOS SwiftData exercise. The iOS suites cover full models and CloudKit.
set -euo pipefail
base=Earshot/Features/ListeningPlaces
work=$(mktemp -d)
{
    sed '/^actor ListeningPlacesFileTransport/,$d' "$base/Data/ListeningPlacesFileTransport.swift"
    sed -n '/^enum ListeningPlacesFileError/,$p' "$base/Data/ListeningPlacesFileTransport.swift"
    cat "$base/Domain/ListeningPlacesFormat.swift" "$base/Domain/ListeningPlacesInboundParser.swift" "$base/Domain/PlacesLibrary.swift"
    cat Earshot/Data/Persistence/FeedURLIdentity.swift
    # Exclude unrelated episode, runtime and display name dependencies.
    sed -e '/    var refreshedAt: Date? {/,/^    }/d' -e '/inverse: \\Episode.podcast/,/    var listeningSessions:/d' \
        -e '/self.episodes = /d' -e '/self.listeningSessions = /d' -e '/^\/\/ Personal names/,$d' Earshot/Data/Models/Podcast.swift
    cat Earshot/Data/Models/{PodcastFolder,FolderMembership}.swift
    echo '@Model'
    sed -n '/^final class LocalAppSetting {/,/^}/p' Earshot/Data/Models/LocalState.swift
    sed -n '/^enum LocalAppSettingIdentity {/,/^}/p' Earshot/Data/Persistence/IdentityRepairService.swift
    sed '/^enum PodcastQuery/,$d' Earshot/Features/Subscriptions/Domain/PodcastSubscriptionState.swift
    cat "$base"/Data/{ListeningPlacesFeedPrivacy,ListeningPlacesPublicFeedApproval,PlacesLibraryStore}.swift
    cat "$base/Domain/ListeningPlacesMergePlanner.swift" EarshotTests/ListeningPlacesGuideTests.swift
    cat <<'SWIFT'
let guideStore = try ModelContainer(for: Podcast.self, PodcastFolder.self, LocalAppSetting.self,
    configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
let reviewed = try ListeningPlacesGuide.library(in: ModelContext(guideStore))
try reviewed.write(to: URL(filePath: CommandLine.arguments[2]).appending(path: "guide-reviewed.json"), options: .atomic)
print("Guide 18 and 22–24 passed with SwiftData")
@Model final class EpisodeFolderMembership { var folder: PodcastFolder?; init() {} }
func stableID(_ row: LocalAppSetting) -> String { String(describing: row.persistentModelID) }
enum PendingCloudFollowIntent { static func feedURLs(in context: ModelContext) throws -> Set<String> { [] } }
typealias PendingCloudUnfollowIntent = PendingCloudFollowIntent

let store = URL(filePath: CommandLine.arguments[1]).appending(path:"graph.store")
let container = try ModelContainer(for: Podcast.self, PodcastFolder.self, LocalAppSetting.self,
    configurations: ModelConfiguration(url: store, cloudKitDatabase: .none))
let own = "abc123ab"
let now = Date(timeIntervalSince1970: 1_798_500_000)
var options = PlacesOptions(enabled: true, folders: true, speeds: true, titles: true)
let context = ModelContext(container)
let url = "https://example.org/feed"
try ListeningPlacesPublicFeedApproval.stageVerifiedDirectoryEvidence(.init(
    origin: .appleITunesDirectory, directoryResponseURL: "https://itunes.apple.com/search",
    directoryFeedURL: url, requestedFeedURL: url, resolvedFeedURL: url, redirectCount: 0,
    access: .provenAnonymous, hasStoredCredentials: false, deviceOnly: false), in: context)
try context.save()
let data = try Data(contentsOf: URL(filePath: "EarshotTests/Fixtures/ListeningPlaces/cast-tree.json"))
let events = PlacesEvent.read([.init(fileName: "1234abcd.json", data: data)], own: own, now: now)
precondition(events.count == 4)
for name in ["Synthetic", "Early", "Talk", "Radio"] {
    let local = ModelContext(container)
    let graph = try PlacesLibraryStore(local, options: options, own: own, now: now)
    try graph.merge(events, accepting: events.filter { ($0.row.name ?? $0.row.title) == name }, limit: 10)
    _ = try graph.snapshot()
    try local.save()
}
let local = ModelContext(container)
let show = try local.fetch(FetchDescriptor<Podcast>()).first!
let leaf = try local.fetch(FetchDescriptor<PodcastFolder>()).first { $0.name == "Early" }!
precondition(leaf.parent?.name == "Talk" && leaf.parent?.parent?.name == "Radio")
precondition(show.folderMemberships?.count == 2 && show.speedOverride == 1.25)
leaf.memberships!.first!.sortOrder = 87
leaf.name = "Late"
try local.save()
@MainActor func snapshot(_ offset: Double) throws -> [PlacesRow] {
    let c = ModelContext(container)
    let graph = try PlacesLibraryStore(c, options: options, own: own, now: now.addingTimeInterval(offset))
    try graph.merge(events, limit: 10)
    let rows = try graph.snapshot()
    try c.save()
    return rows
}
var single = events.first { !$0.row.folder }!
single.row.folders = ["folder:9f91161f"]
single.row.updated_at = PlacesRow.stamp(now.addingTimeInterval(1))
let review = ModelContext(container)
let graphBefore = try PlacesLibraryStore(review, options: options, own: own, now: now.addingTimeInterval(2))
try graphBefore.merge([single], accepting: [single], limit: 10)
let proof = try graphBefore.snapshot()
try review.save()
let check = ModelContext(container)
let retainedPosition = try check.fetch(FetchDescriptor<FolderMembership>()).contains { $0.sortOrder == 87 }
precondition(retainedPosition && proof.first { !$0.folder }?.folders?.count == 2)
let rows = try snapshot(2)
precondition(rows.first { $0.name == "Late" }?.id == "folder:9f91161f")
precondition(rows.first { !$0.folder }?.folders == ["folder:9f91161f", "folder:4813494d"])
let base = try ListeningPlacesFormat.encodedDeviceFile(deviceID: own, appVersion: "earshot/1.3.2", writtenAt: now, records: [])
let payload = try PlacesPublication.compose(base, rows: rows, label: false, prior: nil)!
let replay = try PlacesPublication.compose(base, rows: snapshot(3), label: false, prior: payload)
precondition(replay == nil)
try payload.write(to: URL(filePath: CommandLine.arguments[2]).appending(path: "places-tree.json"), options: .atomic)
options.titles = false
let redacted = try snapshot(4)
precondition(redacted.first { !$0.folder }?.updated_at == rows.first { !$0.folder }?.updated_at)
let deletion = PlacesEvent(row: PlacesRow(id: "folder:9f91161f", updated_at: PlacesRow.stamp(now.addingTimeInterval(9)), deleted: true), source: "1234abcd")
let c = ModelContext(container)
let graph = try PlacesLibraryStore(c, options: options, own: own, now: now.addingTimeInterval(10))
try graph.merge([deletion], accepting: [deletion], limit: 10)
_ = try graph.snapshot()
try c.save()
let counts = try (c.fetchCount(FetchDescriptor<Podcast>()), c.fetchCount(FetchDescriptor<FolderMembership>()), c.fetchCount(FetchDescriptor<PodcastFolder>()))
precondition(counts == (1, 1, 2))
print("macOS SwiftData child-first individual review, rename, replay, disclosure clock and safe folder removal passed")
let second = try ModelContainer(for: Podcast.self, PodcastFolder.self, LocalAppSetting.self,
    configurations: ModelConfiguration(url: store.deletingLastPathComponent().appending(path:"android.store"), cloudKitDatabase: .none))
let verify = ModelContext(second)
try ListeningPlacesPublicFeedApproval.stageVerifiedDirectoryEvidence(.init(
    origin: .appleITunesDirectory, directoryResponseURL: "https://itunes.apple.com/search",
    directoryFeedURL: url, requestedFeedURL: url, resolvedFeedURL: url, redirectCount: 0,
    access: .provenAnonymous, hasStoredCredentials: false, deviceOnly: false), in: verify)
options = PlacesOptions(enabled: true, folders: true, speeds: true, titles: true,
                        automaticFollows: true, automaticUnfollows: true, reviewed: true)
try PlacesLedger.save(options, key: PlacesLedger.config, in: verify)
try verify.save()
let later = PlacesRow.date("2026-12-30T12:00:00Z")!
var prior: Data?
for name in ["android-library", "cast-library", "android-library", "cast-1", "cast-2", "cast-3", "cast-4", "cast-5", "cast-5"] {
    let input = try Data(contentsOf: URL(filePath: "EarshotTests/Fixtures/ListeningPlaces/" + name + ".json"))
    let device = name.hasPrefix("android") ? "abcdef12" : "1234abcd"
    let events = PlacesEvent.read([.init(fileName: device + ".json", data: input)], own: own, now: later)
    let c = ModelContext(second)
    let graph = try PlacesLibraryStore(c, options: options, own: own, now: later)
    try graph.merge(events, limit: 10)
    let records = try graph.snapshot()
    try c.save()
    let shows = try c.fetch(FetchDescriptor<Podcast>())
    precondition(shows.count == 1 && shows[0].isFollowed == (name != "cast-2"), name)
    let groups = try c.fetch(FetchDescriptor<PodcastFolder>())
    precondition(groups.count == (["cast-4","cast-5"].contains(name) ? 3 : 2), name)
    if name == "cast-1" {
        precondition(shows[0].speedOverride == 1.75 && groups.contains { $0.name == "Archives" })
        precondition(records.first { !$0.folder }?.folders == ["folder:6e317bcd6839e887","folder:259aa8ef98a8b91d"])
    }
    if name.hasSuffix("library") {
        precondition(shows[0].speedOverride == 1.5 && shows[0].folderMemberships?.count == 2)
        let episode = try ListeningPlacesInboundParser.parse(data: input, now: later).entries.first!.record
        let base = try ListeningPlacesFormat.encodedDeviceFile(deviceID: own, appVersion: "earshot/1.3.2", writtenAt: now, records: [episode])
        let payload = try PlacesPublication.compose(base, rows: records, label: true, prior: nil)!
        try payload.write(to: URL(filePath: CommandLine.arguments[2]).appending(path: "places-synthetic.json"), options: .atomic)
    }
    if name == "cast-5" {
        let output = try PlacesPublication.compose(base, rows: records, label: false, prior: prior)
        if prior != nil { precondition(output == nil) }
        prior = output
    }
}
let edit = ModelContext(second)
let retained = try edit.fetch(FetchDescriptor<Podcast>()).first!
let kept = try PlacesLedger.retainSharedCatalog(retained, in: edit)
precondition(kept)
try edit.save()
let removed = try PlacesLibraryStore(edit, options: options, own: own, now: later)
let tombstones = try removed.snapshot()
precondition(tombstones.first { !$0.folder }?.removed == true)
try edit.save()
retained.subscriptionStateRaw = nil
try edit.save()
let follow = try PlacesLibraryStore(edit, options: options, own: own, now: later.addingTimeInterval(20))
let followed = try follow.snapshot()
precondition(followed.first { !$0.folder }?.removed == false)
print("Android and Stable fixtures, Cast edits and omissions, local and remote unfollow and refollow passed")
SWIFT
} > "$work/store.swift"
ulimit -c 0
nice -n 19 xcrun swift -swift-version 6 "$work/store.swift" "$work" "$1"
