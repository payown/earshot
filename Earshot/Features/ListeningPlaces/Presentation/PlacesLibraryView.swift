import SwiftUI
import SwiftData

struct PlacesLibrarySection: View {
    @Environment(ListeningPlacesService.self) private var service
    @Environment(PlayerService.self) private var player
    @AccessibilityFocusState private var statusFocused: Bool

    private func choice(_ key: WritableKeyPath<PlacesOptions, Bool>) -> Binding<Bool> {
        Binding(get: { service.library[keyPath: key] }, set: { value in
            Task { await service.changeLibrary(key, to: value) }
        })
    }

    var body: some View {
        Section {
            Text("Anyone with folder access can read shared feed URLs, included titles and shared folder names. Only verified public feeds qualify.")
            Toggle("Exchange public subscriptions", isOn: choice(\.enabled))
                .disabled(service.folderName == nil)
                .accessibilityHint("Review changes before readable feed URLs are shared with everyone who can access the folder.")
            if service.library.enabled {
                Toggle("Share folder names and memberships", isOn: choice(\.folders))
                Toggle("Share per-podcast speed", isOn: choice(\.speeds))
                Toggle("Include subscription titles and Apple artwork URLs", isOn: choice(\.titles))
                Toggle("Include device label, Earshot iOS", isOn: choice(\.deviceLabel))
                Toggle("Automatically follow and update after review", isOn: choice(\.automaticFollows))
                Toggle("Automatically unfollow after review", isOn: choice(\.automaticUnfollows))
            }
            NavigationLink("Public and device-only podcasts") { PlacesPrivacyView() }
            Button("Sync Now") {
                Task {
                    await service.receiveAtLaunch { player.nowPlayingEpisode?.persistentModelID }
                    if !service.library.enabled && service.enabled { await service.writeNow() }
                    statusFocused = true
                }
            }
            .disabled(service.syncingLibrary || service.isReceivingPlayback ||
                      !(service.library.enabled || service.receivePlaybackEnabled || service.enabled))
            Text(service.libraryStatus)
                .accessibilityFocused($statusFocused)
            if service.library.enabled && (!service.library.reviewed || !service.review.isEmpty) {
                NavigationLink("Review changes, \(service.review.count) incoming") { PlacesReviewView() }
            }
        } header: {
            Text("Subscriptions")
        } footer: {
            Text("First sync requires review. Later checks run at launch and with Sync Now. Unfollowing from this folder keeps your episodes. Turning off exchange cannot remove copies others already have.")
        }
    }
}

private struct PlacesReviewView: View {
    @Environment(ListeningPlacesService.self) private var service
    @AccessibilityFocusState private var focus: String?

    private func folderName(_ id: String) -> String {
        service.review.first { $0.id == id }?.event.row.name
            ?? service.preview.first { $0.id == id }?.name
            ?? id
    }

    private func decide(_ event: PlacesEvent, apply: Bool) {
        let index = service.review.firstIndex { $0.id == event.id } ?? 0
        Task {
            await service.syncLibrary(accepting: apply ? [event] : [], declining: apply ? [] : [event])
            focus = service.review.indices.contains(index) ? service.review[index].id : "status"
        }
    }

    var body: some View {
        List {
            Text(service.libraryStatus).accessibilityFocused($focus, equals: "status")
            ForEach(service.review) { change in
                Section {
                    Text(change.summary)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($focus, equals: change.id)
                    if service.library.folders {
                        if let parent = change.event.row.parent {
                            Text("Parent folder, \(folderName(parent))")
                        }
                        if let ids = change.event.row.folders {
                            Text(ids.isEmpty ? "No shared folders" : "Folders, " + ids.map(folderName).joined(separator: ", "))
                        }
                    }
                    if let url = change.event.row.feed_url {
                        Text(verbatim: url)
                        if change.needsProof {
                            NavigationLink("Verify public feed") { PlacesVerification(url: url) }
                        }
                    }
                    if let speed = change.event.row.prefs?.speed, service.library.speeds {
                        Text("Speed \(speed.formatted())")
                    }
                    if let fields = change.event.row.reviewedNumbers {
                        Text("Applying also shares these extra ordering fields without changing how Earshot sorts your library.")
                        ForEach(fields.keys.sorted(), id: \.self) { key in
                            Text(verbatim: "\(key), \(fields[key] ?? 0)")
                        }
                    }
                    if !change.needsProof {
                        Button("Apply, \(change.summary)") {
                            decide(change.event, apply: true)
                        }
                    }
                    Button("Keep local choice, \(change.summary)") {
                        decide(change.event, apply: false)
                    }
                }
                .disabled(service.syncingLibrary)
            }
            if !service.preview.isEmpty {
                Section("This device will share") {
                    ForEach(service.preview) { row in
                        if row.removed { Text("Previous removal, \(row.id)") }
                        else if let name = row.name { Text("Folder, \(name)") }
                        else if let url = row.feed_url {
                            VStack(alignment: .leading) {
                                if let title = row.title { Text(verbatim: title) }
                                Text(verbatim: url)
                                if let speed = row.prefs?.speed { Text("Speed \(speed.formatted())") }
                            }
                        }
                    }
                }
            }
            if !service.library.reviewed {
                Button("Finish review and start sharing") {
                    Task { await service.syncLibrary(finishReview: true); focus = "status" }
                }
                .disabled(!service.hasLibraryPreview || !service.review.isEmpty || service.syncingLibrary)
            }
        }
        .navigationTitle("Review Changes")
        .task { if !service.library.reviewed { await service.syncLibrary() } }
    }
}

private struct PlacesPrivacyView: View {
    @Query(sort: \Podcast.title) private var shows: [Podcast]
    var body: some View {
        List(shows) { show in
            PlacesPrivacyRow(title: show.title, feed: show.feedURL)
        }
        .navigationTitle("Podcast Privacy")
    }
}

private struct PlacesPrivacyRow: View {
    @Environment(ListeningPlacesService.self) private var service
    @Environment(\.modelContext) private var context
    let title: String
    let feed: String
    @State private var excluded = true
    @State private var verified = false

    private func reload() {
        let local = ModelContext(context.container)
        excluded = (try? ListeningPlacesFeedPrivacy.isDeviceOnly(feedURL: feed, in: local)) ?? true
        verified = (try? ListeningPlacesPublicFeedApproval.isApproved(feed, in: local)) == true
    }

    var body: some View {
        VStack(alignment: .leading) {
            Toggle("Keep \(title) on this device only for Listening Places", isOn: Binding(
                get: { excluded },
                set: { value in Task { await service.deviceOnly(feed, enabled: value); reload() } }
            ))
            if !excluded {
                if verified { Text("Verified public feed") }
                else if PlacesRow.safeURL(feed) {
                    NavigationLink("Verify \(title) for sharing") { PlacesVerification(url: feed) }
                } else { Text("Ineligible for sharing") }
            }
        }
        .onAppear { reload() }
    }
}

struct NoFallback: FeedFetching {
    func fetch(_ urlString: String) async throws -> ParsedFeed { throw URLError(.badURL) }
}

private struct PlacesVerification: View {
    @Environment(ListeningPlacesService.self) private var service
    let url: String
    @State private var term = ""
    @State private var result = ""
    @State private var busy = false

    var body: some View {
        Form {
            Text("Enter a public search term for Apple Podcasts. Only that term goes to Apple. Earshot checks an exact directory match anonymously with the publisher. Redirected or signed-in feeds stay excluded.")
            TextField("Public search term", text: $term)
            Button("Verify public feed") {
                busy = true
                Task {
                    defer { busy = false }
                    result = await service.verify(feed: url, term: term)
                        ? "Verified. Return to review changes." : "Could not verify. Check the search term and connection."
                }
            }
            .disabled(term.isEmpty || busy)
            Text(result)
        }
        .navigationTitle("Verify Public Feed")
    }
}
