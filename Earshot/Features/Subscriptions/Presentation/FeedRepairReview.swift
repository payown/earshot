import AVKit
import SwiftData
import SwiftUI

@MainActor
struct FeedRepairActions {
    let context: ModelContext
    var search = FeedRepair.Search()

    func input(_ podcast: Podcast) throws -> FeedRepair.Input {
        let record = FeedRepair.get(podcast.feedURL, in: context)
        return try FeedRepair.Input(podcast, repair: record, deviceOnly: ListeningPlacesFeedPrivacy.isDeviceOnly(
            feedURL: podcast.feedURL, in: context))
    }

    func change(_ podcast: Podcast, expected: FeedRepair, _ work: (inout FeedRepair) throws -> Void) throws {
        guard !podcast.isDeleted, podcast.isFollowed, expected == FeedRepair.get(podcast.feedURL, in: context)
        else { throw FeedRepair.Problem.changed }
        if context.hasChanges { try context.save() }
        do {
            var updated = expected
            try work(&updated)
            try updated.stage(podcast.feedURL, in: context)
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    func find(_ podcast: Podcast, automatic: Bool = false, title: String? = nil, manual: String? = nil) async throws {
        var info = try input(podcast)
        if automatic {
            guard !info.isPrivate, FeedRepair.automatic(in: context), info.repair.needsSearch && info.repair.pending,
                  Date.now.timeIntervalSince(info.repair.lastSearch ?? .distantPast) >= 30 * 86400 else { return }
            // Reserve before suspension so two active scenes cannot both search.
            try change(podcast, expected: info.repair) {
                $0.lastSearch = .now
                $0.needsSearch = false
            }
            info = try input(podcast)
        }
        let results: [FeedRepair.Candidate]
        if let manual {
            let verified = try await search.validate(.init(address: manual), for: info, manual: true)
            results = [verified.candidate] + info.repair.candidates.filter { $0.id != verified.candidate.id }
        } else {
            results = try await search.find(info, manualTitle: title)
        }
        try Task.checkCancellation()
        try change(podcast, expected: info.repair) {
            $0.pending = $0.pending || !results.isEmpty || $0.failures > 0
            $0.confirmedMissing = results.isEmpty && title == nil && manual == nil && $0.failures > 0
            $0.needsSearch = false
            $0.snoozedUntil = nil
            $0.lastSearch = .now
            $0.candidates = results
        }
    }

    func update(_ podcast: Podcast, candidate: FeedRepair.Candidate, bulk: Bool) async throws {
        let info = try input(podcast)
        guard !bulk || candidate.bulkEligible, info.repair.pending, info.repair.candidates.contains(candidate)
        else { throw FeedRepair.Problem.changed }
        let source = FeedRepair.Search.Source(address: candidate.id, appleID: candidate.appleID)
        let verified = try await search.validate(source, for: info, manual: !bulk)
        guard verified.candidate == candidate, !bulk || verified.candidate.bulkEligible else {
            throw FeedRepair.Problem.changed
        }
        try Task.checkCancellation()
        await BackgroundFeedRefresher.cancelAndWait()
        try Task.checkCancellation()
        try change(podcast, expected: info.repair) { try $0.apply(verified, to: podcast, in: context) }
    }
}

/// Only device-local queue metadata is observed. Automatic checks never approve a move.
struct FeedRepairScheduler: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<LocalAppSetting> { $0.key.starts(with: "feed_repair_") })
    private var records: [LocalAppSetting]

    var body: some View {
        let jobs = records.compactMap { row -> String? in
            guard let value = FeedRepair.decode(row.value), value.pending, value.needsSearch else { return nil }
            return row.key
        }
        let enabled = records.contains { $0.key == FeedRepair.automaticKey && $0.value == "on" }
        Color.clear.frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onChange(of: enabled ? jobs : [], initial: true) { _, ids in
                guard !ids.isEmpty else { return }
                Task {
                    let shows = (try? context.fetch(PodcastQuery.followedDescriptor())) ?? []
                    for show in shows where ids.contains(FeedRepair.key(show.feedURL)) {
                        try? await FeedRepairActions(context: context).find(show, automatic: true)
                    }
                }
            }
    }
}

struct FeedRepairsLink: View {
    enum Route { case library, settings, single(Podcast) }
    let route: Route
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<LocalAppSetting> { $0.key.starts(with: "feed_repair_") })
    private var records: [LocalAppSetting]
    @State private var showing = false

    var body: some View {
        let count = records.compactMap { FeedRepair.decode($0.value) }.count { $0.visible }
        Group {
            switch route {
            case .library:
                if count > 0 || showing {
                    Button("Needs Review (\(count))") { showing = true }
                }
            case .settings:
                Toggle("Automatic repair searches", isOn: Binding(get: {
                    records.contains { $0.key == FeedRepair.automaticKey && $0.value == "on" }
                }, set: { value in
                    do {
                        try LocalAppSettingIdentity.setValue(value ? "on" : "off", for: FeedRepair.automaticKey, in: context)
                        try context.save()
                    } catch { Announcer.announce("Couldn’t save automatic search preference") }
                }))
                Button("Review Feed Repairs") { showing = true }
            case .single:
                Button("Find New Address") { showing = true }
            }
        }
        .sheet(isPresented: $showing) {
            FeedRepairReview(single: single)
        }
    }

    private var single: Podcast? {
        if case .single(let podcast) = route { return podcast }
        return nil
    }
}

extension FeedRepair {
    var visible: Bool { pending && (snoozedUntil ?? .distantPast) <= Date.now }
    var suggested: Candidate? { visible ? candidates.first(where: \.bulkEligible) : nil }
    var notFound: Bool { visible && confirmedMissing && status != nil && !needsSearch && candidates.isEmpty }
}

private struct FeedRepairReview: View {
    let single: Podcast?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(filter: PodcastQuery.followed, sort: \Podcast.title) private var shows: [Podcast]
    @Query(filter: #Predicate<LocalAppSetting> { $0.key.starts(with: "feed_repair_v1:") })
    private var rows: [LocalAppSetting]
    @State private var query = ""
    @State private var active: Podcast?
    @State private var busy = false
    @State private var message = ""
    @State private var bulk = [Podcast]()
    @State private var approved = [PersistentIdentifier: FeedRepair]()
    @State private var removing = false
    @State private var confirming = false
    @State private var nextRow: PersistentIdentifier?
    @AccessibilityFocusState private var focus: PersistentIdentifier?
    @FocusState private var keyFocus: PersistentIdentifier?

    var body: some View {
        let records = Dictionary(rows.compactMap { row in FeedRepair.decode(row.value).map { (row.key, $0) } },
                                 uniquingKeysWith: { first, _ in first })
        let queue = shows.filter { records[FeedRepair.key($0.feedURL)]?.visible == true }
        let filtered = query.isEmpty ? queue : queue.filter { $0.displayName.localizedStandardContains(query) }
        let failing = shows.filter { (records[FeedRepair.key($0.feedURL)]?.failures ?? 0) > 0 }
        let suggested = queue.filter { records[FeedRepair.key($0.feedURL)]?.suggested != nil }
        let missing = queue.filter { records[FeedRepair.key($0.feedURL)]?.notFound == true }
        NavigationStack {
            List {
                if !message.isEmpty { Text(message) }
                if busy { ProgressView("Checking feeds") }
                Section("Review") {
                    TextField("Filter shows", text: $query)
                        .submitLabel(.go)
                        .onSubmit { if filtered.count == 1 { active = filtered.first } }
                        .accessibilityHint("Press Return to open the only match")
                    if filtered.isEmpty { Text(query.isEmpty ? "No pending repairs" : "No matching podcasts") }
                    ForEach(filtered) { show in
                        Button(show.displayName) { nextRow = nil; active = show }
                            .accessibilityFocused($focus, equals: show.persistentModelID)
                            .focused($keyFocus, equals: show.persistentModelID)
                    }
                }
                Section("All failing feeds") {
                    Button("Repair All (\(failing.count))") { run(failing, operation: .find) }
                        .disabled(failing.isEmpty)
                    Button("Update All Suggested (\(suggested.count))") { ask(suggested, remove: false) }
                        .disabled(suggested.isEmpty)
                    Button("Remove All Not Found (\(missing.count))", role: .destructive) { ask(missing, remove: true) }
                        .disabled(missing.isEmpty)
                    ShareLink("Export review queue", item: queue.enumerated().compactMap { index, show in
                        records[FeedRepair.key(show.feedURL)]?.report(index: index + 1)
                    }.joined(separator: "\n\n")).disabled(queue.isEmpty)
                }
                let updated = shows.filter { records[FeedRepair.key($0.feedURL)]?.undo != nil }
                if !updated.isEmpty {
                    Section("Updated addresses") {
                        ForEach(updated) { show in Button(show.displayName) { active = show } }
                    }
                }
            }
            .disabled(busy)
            .navigationTitle("Review Feed Repairs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() }.keyboardShortcut(.cancelAction).disabled(busy) }
            .confirmationDialog(removing ? "Remove \(bulk.count) podcasts and their episodes?" :
                                    "Update \(bulk.count) suggested addresses?", isPresented: $confirming,
                                titleVisibility: .visible) {
                if removing {
                    Button("Remove only shows without downloads", role: .destructive) { run(bulk, operation: .removeKeepingDownloads) }
                    Button("Remove shows and downloads", role: .destructive) { run(bulk, operation: .remove) }
                } else {
                    Button("Update \(bulk.count) suggested addresses") { run(bulk, operation: .update) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This applies to the entire queue, including shows outside the filter.")
            }
            .navigationDestination(item: $active) { show in
                FeedRepairDetail(show: show, initialSearch: single === show) {
                    if single != nil { dismiss(); return }
                    let remaining = filtered.filter { $0 !== show }
                    let index = filtered.firstIndex(where: { $0 === show }) ?? 0
                    let next = remaining.dropFirst(index).first ?? remaining.first
                    nextRow = next?.persistentModelID
                    active = nil
                }
                .onDisappear {
                    guard let nextRow else { return }
                    DispatchQueue.main.async {
                        guard active == nil else { return }
                        keyFocus = nextRow
                        focus = nextRow
                    }
                }
            }
        }
        .onAppear { if let single { active = single } }
        .interactiveDismissDisabled(busy)
    }

    private func ask(_ podcasts: [Podcast], remove: Bool) {
        removing = remove
        bulk = podcasts
        approved = Dictionary(uniqueKeysWithValues: podcasts.map {
            ($0.persistentModelID, FeedRepair.get($0.feedURL, in: context))
        })
        confirming = true
    }

    private enum Operation { case find, remove, removeKeepingDownloads, update }

    private func run(_ podcasts: [Podcast], operation: Operation) {
        guard !busy else { return }
        busy = true
        let action = switch operation {
        case .find: "Checking"
        case .update: "Updating"
        case .removeKeepingDownloads: "Removing shows without downloads from"
        case .remove: "Removing shows and downloads for"
        }
        Announcer.announce("\(action) all \(podcasts.count) podcasts, including any outside the filter")
        Task {
            defer { busy = false }
            let actions = FeedRepairActions(context: context)
            var completed = 0
            for podcast in podcasts where !podcast.isDeleted && podcast.isFollowed {
                do {
                    let item = FeedRepair.get(podcast.feedURL, in: context)
                    switch operation {
                    case .find: try await actions.find(podcast)
                    case .update:
                        guard approved[podcast.persistentModelID] == item, let candidate = item.suggested else { continue }
                        try await actions.update(podcast, candidate: candidate, bulk: true)
                    case .remove, .removeKeepingDownloads:
                        guard approved[podcast.persistentModelID] == item, item.notFound else { continue }
                        if operation == .removeKeepingDownloads {
                            let feed = FeedURLIdentity.canonical(podcast.feedURL)
                            let local = try context.fetch(FetchDescriptor<LocalEpisodeState>(
                                predicate: #Predicate { $0.podcastFeedURL == feed }
                            ))
                            guard !local.contains(where: { $0.downloadPath != nil || $0.downloadStatus != .none }),
                                  !(podcast.episodes ?? []).contains(where: {
                                      $0.downloadPath != nil || $0.downloadAttemptID != nil || $0.downloadStatus != .none
                                  }) else { continue }
                        }
                        guard await SubscriptionRepository(context: context).unsubscribeInBackground(podcast) else { continue }
                    }
                    completed += 1
                } catch { continue }
            }
            message = "Completed \(completed) of \(podcasts.count). Skipped or failed \(podcasts.count - completed)."
            Announcer.announce(message, assertive: true)
        }
    }
}

private struct FeedRepairDetail: View {
    let show: Podcast
    let initialSearch: Bool
    let finish: () -> Void
    @Environment(\.modelContext) private var context
    @State private var record = FeedRepair()
    @State private var address = ""
    @State private var title = ""
    @State private var message = ""
    @State private var checking = false
    @State private var decision: Decision?
    @State private var player: AVPlayer?
    @State private var previewing: String?
    @State private var privateFeed = true

    private enum Decision: Identifiable {
        case replace(FeedRepair.Candidate), remove, undo, keep
        var id: String { question }
        var question: String {
            switch self {
            case .replace(let candidate):
                return candidate.privateSwitch ? "Switch from a private feed to a public podcast?" :
                    "Use \(candidate.title) as the new address?"
            case .remove: return "Unfollow and remove this show, episodes and downloads?"
            case .undo: return "Restore the previous feed and audio addresses?"
            case .keep: return "Keep the old address and resume normal refresh?"
            }
        }
    }

    private var actions: FeedRepairActions { FeedRepairActions(context: context) }

    var body: some View {
        List {
            Section("Current podcast") {
                Text(show.displayName)
                if let author = show.author { Text(author) }
                Text(privateFeed ? "Private or unverified address" : (record.destination ?? show.feedURL))
                if let status = record.status { Text("The publisher returned HTTP \(status).") }
                ForEach((show.episodes ?? []).sorted { ($0.pubDate ?? .distantPast) > ($1.pubDate ?? .distantPast) }.prefix(3)) {
                    Text($0.title)
                }
                if let site = show.websiteURL, FeedRepair.Search.publicURL(site), let url = URL(string: site) {
                    Link("Open publisher website", destination: url)
                }
                if !message.isEmpty { Text(message) }
                if checking { ProgressView("Checking feed addresses") }
            }
            Section("Findings") {
                if record.candidates.isEmpty && !checking {
                    Text(record.lastSearch == nil ? "No address checked yet" : "No new address found")
                }
                ForEach(record.candidates) { candidate in
                    Text(candidate.confidence.rawValue).font(.headline).accessibilityAddTraits(.isHeader)
                    Text(candidate.title)
                    if let author = candidate.author { Text(author) }
                    Text(candidate.id)
                    Text(candidate.evidence)
                    if let site = candidate.website, FeedRepair.Search.publicURL(site), let url = URL(string: site) {
                        Link("Open proposed publisher website", destination: url)
                    }
                    if candidate.privateSwitch {
                        Text("This would switch a private subscription to a public feed. Subscriber episodes may be missing.")
                    }
                    Text("\(candidate.matches) of \(candidate.total) local episodes matched. Unmatched local episodes stay in your library.")
                    Text(candidate.recent.joined(separator: "\n"))
                    Button(previewing == candidate.id ? "Stop preview" : "Preview episode") {
                        if previewing == candidate.id { stopPreview() }
                        else if let url = URL(string: candidate.media) {
                            stopPreview()
                            player = AVPlayer(url: url)
                            player?.play()
                            previewing = candidate.id
                        }
                    }
                    Button("Use this address") { decision = .replace(candidate) }
                        .accessibilityHint(Text(candidate.title))
                }
                Button("Copy report") {
                    UIPasteboard.general.string = record.report(index: 1)
                    Announcer.announce("Report copied")
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            }
            Section("Find New Address") {
                TextField("Enter a public feed address", text: $address)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Validate Address") { perform { try await actions.find(show, manual: address) } }
                    .disabled(address.isEmpty)
                if !privateFeed {
                    TextField("Show title", text: $title)
                    Button("Search by show title") { perform { try await actions.find(show, title: title) } }
                        .disabled(!FeedRepair.Search.safeTitle(title))
                } else {
                    Text("Directory searches are off for private feeds. Enter a public replacement address to check it.")
                }
                Button("Check Again") {
                    let id = show.persistentModelID
                    let url = show.feedURL
                    perform {
                        guard PersistentModelLifetime.podcastExists(id, in: context) else { throw FeedError.notFollowed }
                        do {
                            _ = try await SubscriptionRepository(context: context).refresh(show)
                            guard try PodcastIdentityService(context: ModelContext(context.container))
                                .existingFollowed(feedURL: url)?.persistentModelID == id else { throw FeedError.notFollowed }
                            var next = FeedRepair.get(url, in: context)
                            next.recovered()
                            try next.stage(url, in: context)
                            try context.save()
                            announce("The current address works.")
                            finish()
                        } catch {
                            guard FeedRepair.permanent(error) != nil,
                                  try PodcastIdentityService(context: ModelContext(context.container))
                                    .existingFollowed(feedURL: url)?.persistentModelID == id else { throw error }
                            try await actions.find(show)
                        }
                    }
                }
                if record.undo != nil {
                    Button("Undo address update") { decision = .undo }
                }
                Button("Keep Old Address") { decision = .keep }
                Button("Snooze for 7 days") {
                    decide("Review snoozed") { $0.snoozedUntil = .now.addingTimeInterval(7 * 86400) }
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                Button("Remove show", role: .destructive) { decision = .remove }
            }
        }
        .disabled(checking)
        .interactiveDismissDisabled(checking)
        .navigationTitle("Feed repair report")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(decision?.question ?? "", isPresented: Binding(
            get: { decision != nil }, set: { if !$0 { decision = nil } }
        ), titleVisibility: .visible, presenting: decision) { choice in
            switch choice {
            case .replace(let candidate):
                Button("Update address") {
                    perform {
                        try await actions.update(show, candidate: candidate, bulk: false)
                        announce("Address updated. Refresh the show for new episodes.")
                        finish()
                    }
                }
            case .undo:
                Button("Restore address") {
                    perform {
                        await BackgroundFeedRefresher.cancelAndWait()
                        decide("Previous address restored") { try $0.undoMove(show, in: context) }
                    }
                }
            case .keep:
                Button("Dismiss for 30 days") {
                    decide("Kept old address") { $0.keep(until: .now.addingTimeInterval(30 * 86400)) }
                }
                Button("Never suggest again") { decide("Kept old address") { $0.keep(until: .distantFuture) } }
            case .remove:
                Button("Remove show and downloads", role: .destructive) {
                    perform {
                        guard await SubscriptionRepository(context: context).unsubscribeInBackground(show) else {
                            throw FeedRepair.Problem.changed
                        }
                        announce("Show removed")
                        finish()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .task {
            reload()
            if !privateFeed { title = show.title }
            if initialSearch && !record.pending && record.undo == nil {
                perform { try await actions.find(show) }
            }
        }
        .onDisappear { stopPreview() }
    }

    private func reload() {
        guard !show.isDeleted, show.modelContext != nil,
              PersistentModelLifetime.podcastExists(show.persistentModelID, in: context) else { return }
        record = FeedRepair.get(show.feedURL, in: context)
        privateFeed = (try? actions.input(show).isPrivate) ?? true
    }

    private func stopPreview() {
        player?.pause()
        player = nil
        previewing = nil
    }

    private func announce(_ value: String) {
        message = value
        Announcer.announce(value, assertive: true)
    }

    private func decide(_ words: String, action: (inout FeedRepair) throws -> Void) {
        do {
            try actions.change(show, expected: record, action)
            announce(words)
            finish()
        } catch {
            announce((error as? FeedRepair.Problem)?.localizedDescription ?? "Couldn’t save the change. Try again.")
        }
    }

    private func perform(_ work: @escaping @MainActor () async throws -> Void) {
        guard !checking else { return }
        stopPreview()
        checking = true
        message = ""
        Task {
            defer { checking = false }
            do {
                try await work()
                reload()
                if message.isEmpty {
                    announce(record.candidates.isEmpty ? "No new address found" : "\(record.candidates.count) possible addresses")
                }
            } catch {
                reload()
                announce((error as? FeedRepair.Problem)?.localizedDescription ?? "Couldn’t check this feed. Try again later.")
            }
        }
    }
}
