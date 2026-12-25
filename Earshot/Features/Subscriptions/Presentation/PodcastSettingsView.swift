import SwiftUI
import SwiftData
import UIKit
import UserNotifications

/// Per-podcast settings sheet. Opened from a toolbar button on `EpisodeListView`.
/// All controls bind directly to the `Podcast` SwiftData model — changes persist
/// immediately without a save button.
///
enum PodcastSettingsFocus: Hashable {
    case playbackSpeed
    case queueAgeLimit
}

struct PodcastSettingsView: View {
    @Bindable var podcast: Podcast
    let initialFocus: PodcastSettingsFocus?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(SettingsStore.self) private var settings
    @Environment(PlayerService.self) private var player

    /// Bumped each time the notification toggle is switched ON — or the
    /// "Enable Notifications" button below is tapped, which just bumps this
    /// same token to reuse the identical request flow. A `.task(id:)` keyed on
    /// this token owns the async `requestAuthorization()` call so it runs with
    /// the view's lifetime rather than in an unowned `Task {}` that SwiftUI may
    /// tear down before it reaches the system prompt (#421).
    @State private var showingNameEditor = false
    @State private var confirmingUnfollow = false
    @State private var unfollowName = ""
    @State private var didUnfollow = false
    @State private var unfollowFeedbackState = UnfollowFeedbackState()
    @State private var nameFeedback: String?
    @AccessibilityFocusState private var nameButtonFocused: Bool
    @State private var authRequestToken = 0
    /// iOS-level notification authorization, or `nil` before the first check
    /// completes. Checked on appear, after any authorization request, and
    /// whenever the app returns to active (e.g. after visiting Settings) —
    /// distinguishing `.denied` from `.notDetermined` matters because they
    /// need different remedies: Settings only has an entry for this app once
    /// it has genuinely been denied, never for `.notDetermined` (#600, #602).
    @State private var authorizationStatus: UNAuthorizationStatus?

    /// Presents the folder picker sheet. Its edits are written immediately, so
    /// dismissing it re-evaluates this view's body and the Folders section below
    /// reads back the podcast's current memberships.
    @State private var showingFolderPicker = false
    @State private var downloadPolicy: PodcastDownloadPolicy = .useGlobal
    @AccessibilityFocusState private var focusedSetting: PodcastSettingsFocus?

    init(podcast: Podcast, initialFocus: PodcastSettingsFocus? = nil) {
        self.podcast = podcast
        self.initialFocus = initialFocus
    }

    /// Observed so the Folders section reflects folder creates/renames/deletes
    /// live. `Podcast` has no inverse to `FolderMembership` (the F2 decision), so
    /// the podcast can't observe membership changes on its own; querying the
    /// folders here — and re-reading on the sheet's dismissal — keeps the list
    /// current.
    @Query(sort: [SortDescriptor(\PodcastFolder.sortOrder), SortDescriptor(\PodcastFolder.name)])
    private var allFolders: [PodcastFolder]

    /// Factory for the notification service, injectable so a test can supply a
    /// mock `NotificationScheduling` and assert the permission request fires.
    var makeNotificationService: () -> NotificationService = { NotificationService() }

    // MARK: Speed options

    /// Speed override options shown in the Picker.
    /// nil = fall back to the global setting.
    private static let speedOptions: [(label: String, value: Double?)] = {
        var options: [(String, Double?)] = [("Use global", nil)]
        let speeds: [Double] = [0.5, 0.6, 0.7, 0.8, 0.9, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]
        for s in speeds {
            // Format without trailing zeros: 1.0 → "1", 1.25 → "1.25"
            let formatted = s.truncatingRemainder(dividingBy: 1) == 0
                ? String(Int(s))
                : String(s)
            options.append(("\(formatted)×", s))
        }
        return options
    }()

    /// Test-visible accessor for speed options. Only use in tests.
    static var speedOptionsForTesting: [(label: String, value: Double?)] { speedOptions }

    /// Test-visible accessor for intro-skip options. Only use in tests.
    static var introSkipOptionsForTesting: [(label: String, value: Int?)] { introSkipOptions }
    static var outroSkipOptionsForTesting: [(label: String, value: Int?)] { outroSkipOptions }

    private var silenceTrimOptions: [AdjustableOptionPicker<Bool?>.Option] {
        let inherited = settings.skipSilenceEnabled ? "on" : "off"
        return [
            .init(value: nil, title: "Use global", spoken: "Use global, currently \(inherited)"),
            .init(value: false, title: "Off", spoken: "Off"),
            .init(value: true, title: "On", spoken: "On"),
        ]
    }

    // MARK: Intro skip options (#456)

    private static let introSkipOptions: [(label: String, value: Int?)] = [
        ("Off", nil),
        ("5 seconds", 5),
        ("10 seconds", 10),
        ("15 seconds", 15),
        ("30 seconds", 30),
        ("45 seconds", 45),
        ("1 minute", 60),
        ("1.5 minutes", 90),
    ]

    private static let outroSkipOptions: [(label: String, value: Int?)] = introSkipOptions

    // MARK: Queue age limit options

    private static let queueAgeLimitOptions: [(label: String, value: Int?)] = [
        ("No limit", nil),
        ("1 day", 1),
        ("2 days", 2),
        ("3 days", 3),
        ("5 days", 5),
        ("1 week", 7),
        ("2 weeks", 14),
        ("3 weeks", 21),
        ("30 days", 30),
    ]

    // MARK: Inbox episode count options

    private static let inboxMaxOptions: [(label: String, value: Int?)] = [
        ("No limit", nil),
        ("1 episode", 1),
        ("3 episodes", 3),
        ("5 episodes", 5),
        ("10 episodes", 10),
        ("20 episodes", 20),
    ]

    // MARK: Inbox age limit options (stored as hours in the model)

    private static let inboxAgeLimitOptions: [(label: String, value: Int?)] = [
        ("No limit", nil),
        ("12 hours", 12),
        ("1 day", 24),
        ("2 days", 48),
        ("7 days", 168),
        ("14 days", 336),
    ]

    // MARK: Body

    var body: some View {
        NavigationStack {
            Form {
                if !didUnfollow {
                    if podcast.isFollowed {
                        Section("Podcast name") {
                            Button("Rename podcast") { showingNameEditor = true }
                                .accessibilityValue(podcast.displayName)
                                .accessibilityFocused($nameButtonFocused)
                            Text("Publisher name: \(podcast.title)")
                        }
                    }
                    playbackSection
                    downloadSection
                    queueSection
                    inboxSection
                    episodeFiltersSection
                    foldersSection
                    notificationsSection
                    if podcast.isFollowed { Section { FeedRepairsLink(route: .single(podcast)) } }
                    if podcast.isFollowed {
                        Section {
                            Button("Unfollow", role: .destructive) {
                                unfollowName = podcast.displayName
                                confirmingUnfollow = true
                            }
                            .accessibilityHint("Asks before removing this podcast and its episodes from your library")
                        }
                    }
                }
            }
            .alert("Unfollow \(unfollowName)?", isPresented: $confirmingUnfollow) {
                Button("Unfollow", role: .destructive, action: unfollow)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes \(unfollowName) and its episodes from your library. This can't be undone.")
            }
            .unfollowFeedback($unfollowFeedbackState)
            .navigationTitle("Podcast Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .accessibilityLabel("Done")
                    .accessibilityHint("Closes podcast settings")
                }
            }
            .sheet(isPresented: $showingNameEditor, onDismiss: {
                nameButtonFocused = true
                if let message = nameFeedback {
                    nameFeedback = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        Announcer.announce(message)
                    }
                }
            }) {
                PodcastNameEditor(podcast: podcast) { nameFeedback = $0 }
            }
            .sheet(isPresented: $showingFolderPicker) {
                PodcastFolderPickerView(podcast: podcast)
            }
            .onAppear {
                downloadPolicy = AppSettingsStore(context: modelContext)
                    .podcastDownloadPolicy(forFeedURL: podcast.feedURL)
                requestInitialFocus()
            }
            .onReceive(NotificationCenter.default.publisher(for: .earshotPodcastDownloadPolicyDidChange)) { notification in
                guard notification.object as? String == SettingsKey.podcastDownloadPolicy(
                    feedURL: podcast.feedURL
                ) else { return }
                downloadPolicy = AppSettingsStore(context: modelContext)
                    .podcastDownloadPolicy(forFeedURL: podcast.feedURL)
            }
        }
    }

    private func unfollow() {
        guard unfollowFeedbackState.begin(podcast) else { return }
        Task {
            await UnfollowFeedbackState.holdForUITestIfRequested()
            guard !podcast.isDeleted else {
                unfollowFeedbackState.finish(succeeded: true)
                didUnfollow = true
                dismiss()
                return
            }
            didUnfollow = true
            let removed = await SubscriptionRepository(context: modelContext).unsubscribeInBackground(podcast)
            unfollowFeedbackState.finish(succeeded: removed)
            guard removed else {
                didUnfollow = false
                return
            }
            // Stop reading the deleted model while the sheet dismisses. The
            // repository's existing notification also closes an owning episode list.
            didUnfollow = true
            dismiss()
            let message = "Unfollowed \(unfollowName)"
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                Announcer.announce(message)
            }
        }
    }

    // MARK: Sections

    private var downloadPolicyBinding: Binding<PodcastDownloadPolicy> {
        Binding(
            get: { downloadPolicy },
            set: { policy in
                let store = AppSettingsStore(context: modelContext)
                let saved = store.podcastDownloadPolicy(forFeedURL: podcast.feedURL)
                guard policy != saved else {
                    downloadPolicy = saved
                    return
                }
                store.setPodcastDownloadPolicy(policy, forFeedURL: podcast.feedURL)
                downloadPolicy = store.podcastDownloadPolicy(forFeedURL: podcast.feedURL)
            }
        )
    }

    private var downloadSection: some View {
        let effective = downloadPolicy.effectiveLabel(globalCount: settings.autoDownloadCount)
        return Section {
            Picker("New episode downloads", selection: downloadPolicyBinding) {
                Text("Use global setting").tag(PodcastDownloadPolicy.useGlobal)
                Text("Stream on demand").tag(PodcastDownloadPolicy.streamOnDemand)
                Text("Automatically download new episodes")
                    .tag(PodcastDownloadPolicy.automaticallyDownload)
            }
            .accessibilityValue(
                downloadPolicy == .useGlobal
                    ? "Use global setting. Currently: \(effective)"
                    : effective
            )
            Text("Effective setting: \(effective)")
        } header: {
            Text("Downloads").accessibilityAddTraits(.isHeader)
        } footer: {
            Text("This device uses this setting for new episodes found during feed refresh. Changing it does not download the back catalog or remove saved audio. Auto-download queued episodes in global Downloads settings is separate and may still save queued episodes from this show. Wi-Fi-only still applies.")
        }
    }

    private var playbackSection: some View {
        return Section {
            speedPicker
            silenceTrimPicker
            introSkipPicker
            outroSkipPicker
        } header: {
            Text("Playback")
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var queueSection: some View {
        Section {
            Toggle("Add new episodes to queue", isOn: autoQueueBinding)
            queueAgeLimitPicker
        } header: {
            Text("Queue")
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text("Remove from queue after limits how long episodes stay in the Queue. Unlimited turns off this time limit. Finished episodes still leave the Queue, even when Delete downloads when done is off in Downloads settings.")
        }
    }

    private var inboxSection: some View {
        Section {
            // Only relevant in opt-in mode (#668): with "Opt-in podcasts only"
            // off, every podcast is in the inbox by default and this toggle
            // has nothing to opt into. Shown above the limit pickers below —
            // a count/age cap is meaningless for a podcast that can't join the
            // inbox at all, so this ordering matters for VoiceOver users
            // navigating top to bottom. A plain Toggle gets the system
            // "On"/"Off" announcement for free, matching `autoQueue` above.
            if settings.inboxOptInOnly {
                Toggle("Include in Inbox", isOn: inboxIncludedBinding)
            } else {
                // Companion to the opt-in Toggle above, for normal mode (#671):
                // with "Opt-in podcasts only" off, every podcast is in the
                // inbox by default and this is the only way to keep one
                // specific noisy podcast out of it. Mutually exclusive with
                // the branch above since only one inbox mode is ever active.
                Toggle("Exclude from Inbox", isOn: inboxExcludedBinding)
            }
            inboxMaxPicker
            inboxAgeLimitPicker
        } header: {
            Text("Inbox")
                .accessibilityAddTraits(.isHeader)
        } footer: {
            if settings.inboxOptInOnly {
                Text("\"Opt-in podcasts only\" is on in Inbox settings, so new episodes only appear in the inbox for podcasts you include here.")
            } else {
                Text("New episodes from this podcast appear in the inbox unless you exclude it here.")
            }
        }
    }

    private var episodeFiltersSection: some View {
        let needsReview = AppSettingsStore(context: modelContext)
            .episodeFilterNeedsReview(forFeedURL: podcast.feedURL)
        return Section {
            NavigationLink {
                EpisodeFiltersView(podcast: podcast)
            } label: {
                HStack {
                    Label("Episode Filters", systemImage: "line.3.horizontal.decrease.circle")
                    if needsReview {
                        Spacer()
                        Text("Needs review")
                            .foregroundStyle(.orange)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(needsReview ? "Episode Filters, needs review" : "Episode Filters")
            .accessibilityHint("Configures which future episodes enter the inbox or queue")
        } header: {
            Text("Episodes").accessibilityAddTraits(.isHeader)
        } footer: {
            Text("Test filters against recent episodes before saving. Filtered episodes remain in the library.")
        }
    }

    /// Shown in the Folders section when this podcast belongs to no folder.
    /// Descriptive text rather than a blank row — the "Manage folders…" button
    /// below it is the call to action.
    static let notInAnyFolderText = "Not in any folder"
    static let manageFoldersButtonLabel = "Manage folders…"

    /// The folders this podcast currently belongs to, each rendered by its full
    /// breadcrumb path. Recomputed whenever the body re-evaluates — including
    /// when the picker sheet is dismissed after an immediate-write edit.
    private var containingFolders: [PodcastFolder] {
        guard !allFolders.isEmpty else { return [] }
        return FolderRepository(context: modelContext).folders(containing: podcast)
            .sorted { FolderLogic.pathString($0) < FolderLogic.pathString($1) }
    }

    private var foldersSection: some View {
        let folders = containingFolders
        return Section {
            if folders.isEmpty {
                Text(Self.notInAnyFolderText)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(folders, id: \.persistentModelID) { folder in
                    let path = FolderLogic.pathString(folder)
                    Label {
                        Text(path)
                    } icon: {
                        Image(systemName: "folder")
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(path)
                }
            }
            Button {
                showingFolderPicker = true
            } label: {
                Label(Self.manageFoldersButtonLabel, systemImage: "folder.badge.plus")
            }
            .accessibilityHint("Opens a list of folders to add or remove this podcast")
        } header: {
            Text("Folders")
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text("Folders group your podcasts. A podcast can be in more than one folder.")
        }
    }

    private var notificationsSection: some View {
        Section {
            Toggle("Notify on new episodes", isOn: notificationEnabledBinding)
                .accessibilityHint("Earshot checks for new episodes during background refresh")
                // Request notification permission the first time the user turns
                // this on. The async request is owned by a `.task(id:)` keyed on
                // `authRequestToken` (below) — NOT a bare `Task {}` — so it is
                // guaranteed to run and be awaited with the view's lifetime even
                // though writing a SwiftData @Model property doesn't reliably
                // fire `.onChange` (the model diffs old == new by the time
                // SwiftUI compares) (#421). requestAuthorization() is idempotent:
                // it never re-prompts once the user has decided (#72). Re-check
                // status afterward so a denial/grant is reflected immediately,
                // without waiting for the sheet to reopen (#600).
                .task(id: authRequestToken) {
                    guard authRequestToken > 0 else { return }
                    await makeNotificationService().requestAuthorization()
                    // Announce only on THIS path (a live toggle flip or a tap on
                    // "Enable Notifications" below), not the silent appear/
                    // scenePhase checks — a user who just asked for
                    // notifications and hit a standing problem needs to hear
                    // that it didn't work, since nothing else here tells them
                    // (#600).
                    await refreshAuthorizationStatus(announceIfStillProblematic: true)
                }
            // Only relevant once the user has actually asked for notifications
            // on this show — a denied/undetermined status is moot noise while
            // the toggle is off.
            if podcast.notificationEnabled == true {
                // Icon carries the warning color, text stays at label contrast
                // (never color alone) — matches the app's established
                // icon-carries-color error pattern (AddFeedView, #462).
                switch authorizationStatus {
                case .denied:
                    // Settings has an entry for this app once it's genuinely
                    // been asked and denied — "Open Settings" is the correct
                    // remedy here.
                    Label {
                        Text("Notifications are turned off for Earshot. Enable them in Settings to get new episode alerts.")
                    } icon: {
                        Image(systemName: "bell.slash")
                            .foregroundStyle(.orange)
                    }
                    Button("Open Settings") { openSystemSettings() }
                        .accessibilityHint("Opens the Settings app to Earshot's notification permissions")
                case .notDetermined:
                    // No Settings entry exists yet for an app that's never been
                    // asked (#602) — "Open Settings" would lead nowhere. The
                    // remedy is to actually ask, which reuses the exact same
                    // request flow as the toggle by bumping the same token.
                    Label {
                        Text("Notifications haven't been turned on for Earshot yet.")
                    } icon: {
                        // Plain `bell`, not `bell.badge` — the badge glyph reads
                        // as "you have a pending notification" to a sighted
                        // user scanning icons, the opposite of "not yet
                        // enabled." VoiceOver only speaks the Text either way.
                        Image(systemName: "bell")
                            .foregroundStyle(.orange)
                    }
                    Button("Enable Notifications") { authRequestToken += 1 }
                        .accessibilityHint("Asks iOS for permission to send notifications")
                default:
                    EmptyView()
                }
            }
        } header: {
            Text("New Episode Notifications")
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text("Sends a notification when new episodes are detected during a background refresh.")
        }
        // Checked once when the sheet appears, so a standing problem from a
        // PRIOR session shows up without needing to toggle anything (#600),
        // and again whenever the app returns to active — e.g. after visiting
        // Settings and back, so the sheet doesn't need to be closed/reopened
        // to reflect a change made there (#602). Both silent: neither is a
        // live user action in this view, so nothing to announce.
        .task {
            await refreshAuthorizationStatus()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await refreshAuthorizationStatus() }
        }
    }

    /// Re-reads authorization status. `announceIfStillProblematic` fires a
    /// VoiceOver announcement when the status is anything other than granted
    /// after a live request — and only when the caller is responding to that
    /// live toggle-flip/button-tap, never on the silent appear/scenePhase
    /// checks, so those never re-announce already-known state.
    private func refreshAuthorizationStatus(announceIfStillProblematic: Bool = false) async {
        let status = await makeNotificationService().currentAuthorizationStatus()
        authorizationStatus = status
        guard announceIfStillProblematic else { return }
        switch status {
        case .denied:
            Announcer.announce(
                "Notifications are off for Earshot in Settings. Enable them there to get alerts for this podcast."
            )
        case .notDetermined:
            Announcer.announce("Notifications are still not enabled for Earshot.")
        default:
            break
        }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    /// Binding for the "Notify on new episodes" toggle. The `set` performs the
    /// model write AND, when the toggle goes ON, bumps `authRequestToken` so the
    /// `.task(id:)` above runs `requestAuthorization()` with the view's lifetime.
    /// Doing the permission trigger here (rather than via `.onChange` on the
    /// @Model property) is the fix for #421: the toggle now reliably surfaces the
    /// iOS permission prompt the first time it is switched on.
    private var notificationEnabledBinding: Binding<Bool> {
        Binding(
            // `notificationEnabled` is `Bool?` (nil = off, see Podcast / #425);
            // read nil as false so it can drive a `Toggle(isOn:)`.
            get: { podcast.notificationEnabled ?? false },
            set: { isOn in
                let decision = NotificationPermissionTrigger.apply(newValue: isOn)
                podcast.notificationEnabled = decision.persistedValue
                persistPodcastProjectionChange()
                if decision.shouldRequestAuthorization { authRequestToken += 1 }
            }
        )
    }

    // MARK: Pickers

    // Adjustable options reuse the existing curated lists (sentinel first), so a
    // VoiceOver flick steps through them; the visual menu still opens on tap.

    private var speedAdjustableOptions: [AdjustableOptionPicker<Double?>.Option] {
        Self.speedOptions.map {
            .init(value: $0.value, title: $0.label, spoken: speedAccessibilityLabel(for: $0))
        }
    }

    private var introSkipAdjustableOptions: [AdjustableOptionPicker<Int?>.Option] {
        Self.introSkipOptions.map { .init(value: $0.value, title: $0.label, spoken: $0.label) }
    }

    private var outroSkipAdjustableOptions: [AdjustableOptionPicker<Int?>.Option] {
        Self.outroSkipOptions.map { .init(value: $0.value, title: $0.label, spoken: $0.label) }
    }

    private var queueAgeAdjustableOptions: [AdjustableOptionPicker<Int?>.Option] {
        Self.queueAgeLimitOptions.map { .init(value: $0.value, title: $0.label, spoken: $0.label) }
    }

    private var inboxMaxAdjustableOptions: [AdjustableOptionPicker<Int?>.Option] {
        Self.inboxMaxOptions.map { .init(value: $0.value, title: $0.label, spoken: $0.label) }
    }

    private var inboxAgeAdjustableOptions: [AdjustableOptionPicker<Int?>.Option] {
        Self.inboxAgeLimitOptions.map { .init(value: $0.value, title: $0.label, spoken: $0.label) }
    }

    private var speedPicker: some View {
        AdjustableOptionPicker(
            "Playback speed",
            options: speedAdjustableOptions,
            selection: speedOverrideBinding,
            hint: "Playback speed for this podcast. Use global uses the app-wide setting. Flick up for faster."
        )
        .accessibilityFocused($focusedSetting, equals: .playbackSpeed)
    }

    private var introSkipPicker: some View {
        AdjustableOptionPicker(
            "Skip intro",
            options: introSkipAdjustableOptions,
            selection: introSkipBinding,
            hint: "Automatically skips this much time the first time you play a new episode of this podcast. Resuming an episode you already started never skips again."
        )
    }

    private var outroSkipPicker: some View {
        AdjustableOptionPicker(
            "Skip outro",
            options: outroSkipAdjustableOptions,
            selection: outroSkipBinding,
            hint: "Finishes episodes of this podcast this much time before the end during normal playback. Seeking or resuming near the end does not skip it."
        )
    }

    private var silenceTrimPicker: some View {
        AdjustableOptionPicker(
            "Trim silence",
            options: silenceTrimOptions,
            selection: silenceTrimOverrideBinding,
            hint: "Controls silence trimming for this podcast. Flick up or down to change."
        )
    }

    private var queueAgeLimitPicker: some View {
        AdjustableOptionPicker(
            "Remove from queue after",
            options: queueAgeAdjustableOptions,
            selection: queueAgeLimitBinding,
            hint: "Episodes older than this are automatically removed from the queue"
        )
        .accessibilityFocused($focusedSetting, equals: .queueAgeLimit)
    }

    private var inboxMaxPicker: some View {
        AdjustableOptionPicker(
            "Inbox episode limit",
            options: inboxMaxAdjustableOptions,
            selection: inboxMaxBinding,
            hint: "Maximum number of episodes from this podcast in the inbox at one time"
        )
    }

    private var inboxAgeLimitPicker: some View {
        AdjustableOptionPicker(
            "Remove from inbox after",
            options: inboxAgeAdjustableOptions,
            selection: inboxAgeLimitBinding,
            hint: "Episodes older than this are automatically removed from the inbox"
        )
    }

    // MARK: Bindings

    /// Preserves the native Toggle's label, value, traits, focus, and system
    /// announcement while adding the approved false -> true enrollment behavior.
    private var autoQueueBinding: Binding<Bool> {
        Binding(
            get: { podcast.autoQueue },
            set: { newValue in
                QueueRepository(context: modelContext)
                    .setAutoQueue(newValue, for: podcast)
                persistPodcastProjectionChange()
            }
        )
    }

    /// Maps between `Optional<Double>` on the model and the Picker's tag type.
    private var speedOverrideBinding: Binding<Double?> {
        Binding(
            get: { podcast.speedOverride },
            set: {
                do {
                    try PodcastSettingsPersistence.setSpeed($0, for: podcast, in: modelContext, player: player)
                } catch {
                    AppLog.data.error("Failed to persist podcast speed: \(error.localizedDescription, privacy: .public)")
                }
            }
        )
    }

    /// Maps between `Optional<Int>` on the model (introSkipSeconds) and the Picker.
    private var introSkipBinding: Binding<Int?> {
        Binding(
            get: { podcast.introSkipSeconds },
            set: {
                podcast.introSkipSeconds = $0
                persistPodcastProjectionChange()
            }
        )
    }

    private var outroSkipBinding: Binding<Int?> {
        Binding(
            get: {
                AppSettingsStore(context: modelContext)
                    .podcastOutroSkip(forFeedURL: podcast.feedURL)
            },
            set: {
                AppSettingsStore(context: modelContext)
                    .setPodcastOutroSkip($0, forFeedURL: podcast.feedURL)
            }
        )
    }

    private var silenceTrimOverrideBinding: Binding<Bool?> {
        Binding(
            get: { podcast.trimSilenceOverride },
            set: {
                podcast.trimSilenceOverride = $0
                persistPodcastProjectionChange()
                NotificationCenter.default.post(
                    name: .earshotSkipSilenceSettingDidChange,
                    object: podcast.feedURL
                )
            }
        )
    }

    /// Maps between `Optional<Int>` on the model and the Picker's tag type.
    private var queueAgeLimitBinding: Binding<Int?> {
        Binding(
            get: { podcast.queueAgeLimitDays },
            set: {
                podcast.queueAgeLimitDays = $0
                persistPodcastProjectionChange()
            }
        )
    }

    /// Maps between `Optional<Int>` on the model (inboxMaxEpisodes) and the Picker.
    ///
    /// The setter ALSO writes the value through to the feed-URL-keyed AppSetting
    /// (`podcast_inbox_cap_<feedURL>`) so the cap survives unsubscribe →
    /// re-subscribe, where a fresh `Podcast` is created with a nil cap (#548).
    /// The model field stays the live source of truth for every existing flow.
    ///
    /// This write-through is also the lazy backfill for existing subscribers who
    /// set a cap before the keyed setting existed: their current `Podcast` rows
    /// still hold the cap (which is all any live path reads), and the keyed copy
    /// only matters on a future re-subscribe — so persisting it on their next
    /// edit is sufficient and no launch migration is needed.
    private var inboxMaxBinding: Binding<Int?> {
        Binding(
            get: { podcast.inboxMaxEpisodes },
            set: { newValue in
                podcast.inboxMaxEpisodes = newValue
                AppSettingsStore(context: modelContext)
                    .setPodcastInboxCap(newValue, forFeedURL: podcast.feedURL)
                persistPodcastProjectionChange()
            }
        )
    }

    /// Maps between `Optional<Int>` on the model (inboxAgeLimitHours) and the Picker.
    private var inboxAgeLimitBinding: Binding<Int?> {
        Binding(
            get: { podcast.inboxAgeLimitHours },
            set: {
                podcast.inboxAgeLimitHours = $0
                persistPodcastProjectionChange()
            }
        )
    }

    private var inboxIncludedBinding: Binding<Bool> {
        Binding(
            get: { podcast.inboxIncluded },
            set: {
                podcast.inboxIncluded = $0
                persistPodcastProjectionChange()
            }
        )
    }

    private var inboxExcludedBinding: Binding<Bool> {
        Binding(
            get: { podcast.inboxExcluded },
            set: { excluded in
                do {
                    try PodcastSettingsPersistence.setInboxExcluded(excluded, for: podcast, in: modelContext)
                } catch {
                    AppLog.data.error(
                        "Failed to persist Inbox exclusion: \(error.localizedDescription, privacy: .public)"
                    )
                }
            }
        )
    }

    private func persistPodcastProjectionChange() {
        do {
            try PodcastSettingsPersistence.save(podcast, in: modelContext)
        } catch {
            AppLog.data.error(
                "Failed to persist podcast settings: \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    private func requestInitialFocus() {
        guard let initialFocus else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            focusedSetting = initialFocus
        }
    }

    // MARK: Helpers

    private func speedAccessibilityLabel(for option: (label: String, value: Double?)) -> String {
        guard let value = option.value else { return "Use global speed setting" }
        let formatted = value.truncatingRemainder(dividingBy: 1) == 0
            ? String(Int(value))
            : String(value)
        return "\(formatted) times speed"
    }
}

/// Scalar preference edits do not change folder membership or subscription state.
/// Keep the save immediate, but scope downstream work to this one podcast.
@MainActor
enum PodcastSettingsPersistence {
    nonisolated static let settingsOnlyKey = "podcastSettingsOnly"
    nonisolated static let inboxEligibilityOnlyKey = "podcastInboxEligibilityOnly"

    /// This event changes candidate eligibility but neither catalog rows nor
    /// played state. A Library recount or Cloud catalog reconcile cannot help.
    nonisolated static func isInboxEligibilityOnly(_ notification: Notification) -> Bool {
        notification.userInfo?[inboxEligibilityOnlyKey] as? Bool == true
    }

    @discardableResult
    static func setInboxExcluded(
        _ excluded: Bool, for podcast: Podcast, in context: ModelContext,
        center: NotificationCenter = .default,
        save: (ModelContext) throws -> Void = { try $0.save() }
    ) throws -> Bool {
        let previous = podcast.inboxExcluded
        guard previous != excluded else { return false }
        podcast.inboxExcluded = excluded
        do {
            try save(context)
        } catch {
            // Restore only this preference, not unrelated pending user edits.
            podcast.inboxExcluded = previous
            throw error
        }
        center.post(
            name: .earshotSubscriptionsDidChange,
            object: podcast.feedURL,
            userInfo: [settingsOnlyKey: true, inboxEligibilityOnlyKey: true]
        )
        center.post(name: .earshotInboxDidChange, object: nil, userInfo: [inboxEligibilityOnlyKey: true])
        return true
    }

    @MainActor
    static func setSpeed(
        _ speed: Double?, for podcast: Podcast, in context: ModelContext, player: PlayerService
    ) throws {
        let previous = podcast.speedOverride
        guard previous != speed else { return }
        podcast.speedOverride = speed
        do {
            try save(podcast, in: context)
        } catch {
            podcast.speedOverride = previous
            throw error
        }
        player.podcastSpeedDidChange(podcast)
    }

    static func save(
        _ podcast: Podcast, in context: ModelContext,
        center: NotificationCenter = .default
    ) throws {
        if context.hasChanges { try context.save() }
        publishSavedSettings(for: podcast, center: center)
    }

    static func publishSavedSettings(for podcast: Podcast, center: NotificationCenter = .default) {
        center.post(
            name: .earshotSubscriptionsDidChange,
            object: podcast.feedURL,
            userInfo: [settingsOnlyKey: true]
        )
    }
}

/// A draft is isolated from the saved preference until Save succeeds.
private struct PodcastNameEditor: View {
    let podcast: Podcast
    let onSaved: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var draft = ""
    @State private var errorMessage: String?
    @FocusState private var editingName: Bool
    @AccessibilityFocusState private var nameFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Podcast name", text: $draft)
                        .accessibilityLabel("Podcast name")
                        .focused($editingName)
                        .accessibilityFocused($nameFocused)
                        .submitLabel(.done)
                        .onSubmit { if PodcastNamePolicy.normalized(draft) != nil { save(draft) } }
                    Text("Publisher name: \(podcast.title)")
                    Button("Restore original name") { save(nil) }
                } footer: {
                    Text("Your personal name appears throughout Earshot and syncs with your private iCloud library. Shared files keep the publisher's name.")
                }
            }
            .navigationTitle("Rename podcast")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(draft) }
                        .disabled(PodcastNamePolicy.normalized(draft) == nil)
                }
            }
            .task {
                draft = podcast.displayName
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                editingName = true
                nameFocused = true
            }
            .alert("Could not save podcast name", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { nameFocused = true }
            } message: { Text(errorMessage ?? "Please try again.") }
        }
    }

    private func save(_ name: String?) {
        do {
            try PodcastDisplayNames.shared.save(name, for: podcast, context: context)
            onSaved(name == nil ? "Original podcast name restored" : "Podcast name saved")
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
