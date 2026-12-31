#if EARSHOT_NAVIGATION_PREVIEW
import SwiftUI
import SwiftData
#if DEBUG && targetEnvironment(simulator)
import notify
#endif

/// Device-store identifiers only. No feed URLs, titles, paths or provider data
/// are copied into preferences. A different store never falls back to a name.
enum PreviewLink: Codable, Hashable {
    case show(PersistentIdentifier)
    case folder(PersistentIdentifier)
    case episode(PersistentIdentifier)
    case place(PersistentIdentifier)
    case listeningPlaces

    var symbol: String {
        switch self {
        case .show: "mic"
        case .folder: "folder"
        case .episode: "waveform"
        case .place: "bookmark"
        case .listeningPlaces: "book.closed"
        }
    }

    var key: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(self) else { return "" }
        return "link-" + data.base64EncodedString()
    }

    // An in-memory SwiftData ID and its decoded equivalent can compare
    // equal yet hash differently. Use the same canonical key for both.
    func hash(into hasher: inout Hasher) {
        hasher.combine(key)
    }

    init?(key: String) {
        guard key.hasPrefix("link-"), let data = Data(base64Encoded: String(key.dropFirst(5))),
              let link = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        self = link
    }

    @MainActor
    func resolve(in context: ModelContext) -> PreviewTarget? {
        switch self {
        case .show(let id):
            guard id.entityName == "Podcast" else { return nil }
            var query = FetchDescriptor<Podcast>(predicate: #Predicate { $0.persistentModelID == id })
            query.fetchLimit = 1
            guard let match = try? context.fetch(query).first, match.persistentModelID == id else { return nil }
            return .show(match)
        case .folder(let id):
            guard id.entityName == "PodcastFolder" else { return nil }
            var query = FetchDescriptor<PodcastFolder>(predicate: #Predicate { $0.persistentModelID == id })
            query.fetchLimit = 1
            guard let match = try? context.fetch(query).first, match.persistentModelID == id else { return nil }
            return .folder(match)
        case .episode(let id), .place(let id):
            guard id.entityName == "Episode" else { return nil }
            var query = FetchDescriptor<Episode>(predicate: #Predicate { $0.persistentModelID == id })
            query.fetchLimit = 1
            guard let match = try? context.fetch(query).first, match.persistentModelID == id else { return nil }
            if case .place = self { return .place(match) }
            return .episode(match)
        case .listeningPlaces: return .listeningPlaces
        }
    }
}

enum PreviewTarget {
    case show(Podcast)
    case folder(PodcastFolder)
    case episode(Episode)
    case place(Episode)
    case listeningPlaces

    @MainActor var title: String? {
        switch self {
        case .show(let show):
            guard show.modelContext != nil, !show.isDeleted, show.isFollowed else { return nil }
            return show.displayName
        case .folder(let folder):
            guard folder.modelContext != nil, !folder.isDeleted else { return nil }
            return folder.name
        case .episode(let episode):
            guard episode.modelContext != nil, !episode.isDeleted, let show = episode.podcast,
                  show.modelContext != nil, !show.isDeleted, show.isFollowed else { return nil }
            return String(localized: "\(episode.title), \(show.displayName)")
        case .place(let episode):
            guard let label = Self.episode(episode).title,
                  EpisodeListFilter.partiallyPlayed.includes(episode) else { return nil }
            return String(localized: "Listening place, \(label)")
        case .listeningPlaces: return String(localized: "Listening Places")
        }
    }
}

/// Resolve only the saved links, never scan a Library on each refresh or flick.
@MainActor @Observable
final class PreviewLinks {
    private var targets: [PreviewLink: PreviewTarget] = [:]

    private(set) var pinned: Set<PreviewTab> = []
    private(set) var listed: Set<PreviewTab> = []
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var bar: PreviewOrder { PreviewOrder(defaults.string(forKey: PreviewOrder.orderKey) ?? "") }
    private var destinations: PreviewOrder {
        PreviewOrder(defaults.string(forKey: PreviewOrder.destinationsKey) ?? "", destinations: true)
    }

    func actions(_ link: PreviewLink, full: @escaping () -> Void) -> [QuickActionItem] {
        let tab = PreviewTab.shortcut(link)
        let remove = listed.contains(tab)
        let unpin = pinned.contains(tab)
        return [
            QuickActionItem(id: "navigateLink", label: remove ? "Remove from Navigate" : "Add to Navigate",
                            isDestructive: false) { self.list(tab, add: !remove) },
            QuickActionItem(id: "pinLink", label: unpin ? "Unpin from Tab Bar" : "Pin to Tab Bar",
                            isDestructive: false) {
                if !unpin && self.bar.isFull { full() }
                else { self.pin(tab, add: !unpin) }
            }
        ]
    }

    func list(_ tab: PreviewTab, add: Bool) {
        var next = destinations
        guard add ? next.addDestination(tab) : next.removeDestination(tab) else { return }
        defaults.set(next.encoded, forKey: PreviewOrder.destinationsKey)
        Announcer.announce(add ? "Added to Navigate" : "Removed from Navigate")
    }

    func pin(_ tab: PreviewTab, add: Bool, replacing old: PreviewTab? = nil) {
        var next = bar
        guard tab.link != nil else { return }
        let changed = old.map { next.replace($0, with: tab) } ?? next.setPinned(add, tab: tab)
        guard changed else { return }
        defaults.set(next.encoded, forKey: PreviewOrder.orderKey)
        Announcer.announce(add ? "Pinned to tab bar" : "Unpinned from tab bar")
    }

    func reload(in context: ModelContext) {
        let tabs = bar.pins + destinations.pins
        pinned = Set(bar.pins)
        listed = Set(destinations.pins)
        let links = Set(tabs.compactMap(\.link))
        guard !links.isEmpty || !targets.isEmpty else { return }
        var next: [PreviewLink: PreviewTarget] = [:]
        for link in links { next[link] = link.resolve(in: context) }
        targets = next
    }

    func invalidateDeleted(_ notification: Notification) {
        guard !targets.isEmpty, let info = notification.userInfo else { return }
        let key = ModelContext.NotificationKey.deletedIdentifiers
        let value = info[key] ?? info[key.rawValue]
        guard let deleted = (value as? Set<PersistentIdentifier>) ?? (value as? [PersistentIdentifier]).map(Set.init),
              !deleted.isEmpty else { return }
        for link in Array(targets.keys) {
            switch link {
            case .show(let id), .folder(let id), .episode(let id), .place(let id):
                if deleted.contains(where: { $0 == id }) { targets.removeValue(forKey: link) }
            case .listeningPlaces: break
            }
        }
    }

    func target(_ link: PreviewLink) -> PreviewTarget? {
        guard let target = targets[link], target.title != nil else { return nil }
        return target
    }

    func title(_ tab: PreviewTab) -> String {
        guard let link = tab.link else { return tab.title }
        return targets[link]?.title ?? String(localized: "Unavailable shortcut")
    }
}

struct PreviewReplacement: ViewModifier {
    @Binding var pending: PreviewLink?
    @Environment(PreviewLinks.self) private var links: PreviewLinks?

    func body(content: Content) -> some View {
        content.confirmationDialog("Tab bar full", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), titleVisibility: .visible, presenting: pending) { link in
            if let links {
                let tab = PreviewTab.shortcut(link)
                ForEach(links.bar.pins.filter { links.bar.canUnpin($0) }) { old in
                    Button("Replace \(links.title(old))") { links.pin(tab, add: true, replacing: old) }
                }
                if !links.listed.contains(tab) {
                    Button("Add to Navigate Instead") { links.list(tab, add: true) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Choose a tab to replace. This changes only your shortcuts.")
        }
    }
}

struct PreviewPinMenu: View {
    let link: PreviewLink
    @Environment(PreviewLinks.self) private var links: PreviewLinks?
    @State private var pending: PreviewLink?

    var body: some View {
        if let links {
            let actions = links.actions(link) { pending = link }
            if link == .listeningPlaces {
                VStack(alignment: .leading) {
                    ForEach(actions) { action in
                        Button(action.label) { action.run() }
                            .buttonStyle(.borderless)
                            .frame(minHeight: 44)
                    }
                }
                .modifier(PreviewReplacement(pending: $pending))
            } else {
                Menu("Shortcuts") {
                    ForEach(actions) { action in Button(action.label) { action.run() } }
                }
                .rotorActions(actions)
                .quickActionsContextMenu(actions)
                .modifier(PreviewReplacement(pending: $pending))
            }
        }
    }
}

struct PreviewLinkDestination: View {
    let link: PreviewLink
    @Environment(PreviewLinks.self) private var links

    @ViewBuilder var body: some View {
        switch links.target(link) {
        case .show(let show):
            EpisodeListView(podcast: show, showsBackToShows: false, showsPlacementStatus: true)
                .id(show.persistentModelID)
        case .folder(let folder):
            FolderDetailScreen(folder: folder)
        case .episode(let episode):
            EpisodeDetailPane(episode: episode).navigationTitle("Episode details")
        case .place(let episode):
            EpisodeDetailPane(listeningPlace: episode).navigationTitle("Episode details")
        case .listeningPlaces:
            PreviewListeningPlaces()
        case nil:
            ContentUnavailableView {
                Label("Shortcut unavailable", systemImage: "questionmark.folder")
            } description: {
                Text("This item may have been removed or may be unavailable on this device.")
            } actions: {
                let tab = PreviewTab.shortcut(link)
                if links.listed.contains(tab) {
                    Button("Remove from Navigate") { links.list(tab, add: false) }
                }
                if links.pinned.contains(tab) {
                    Button("Unpin from Tab Bar") { links.pin(tab, add: false) }
                }
            }
        }
    }
}

/// A local playback place uses the episode's existing identity and progress.
/// Only this screen queries partial plays. Opening it never starts a sync.
struct PreviewListeningPlaces: View {
    @Environment(PreviewLinks.self) private var links
    @State private var pending: PreviewLink?
    @Query(filter: #Predicate<Episode> { $0.positionSeconds > 0 && $0.playedAt == nil },
           sort: \Episode.pubDate, order: .reverse) private var candidates: [Episode]

    var body: some View {
        let episodes = candidates.filter { PreviewTarget.place($0).title != nil }
        List {
            Section {
                PreviewPinMenu(link: .listeningPlaces)
            } footer: {
                Text("In-progress episodes from podcasts you follow on this device. Opening a place shows episode details without playing or syncing.")
            }
            if episodes.isEmpty {
                Text("No episodes in progress")
            }
            ForEach(episodes) { episode in
                let link = PreviewLink.place(episode.persistentModelID)
                let actions = links.actions(link) { pending = link }
                NavigationLink {
                    EpisodeDetailPane(listeningPlace: episode)
                        .navigationTitle("Episode details")
                } label: {
                    VStack(alignment: .leading) {
                        Text(episode.title)
                        Text(episode.podcast?.displayName ?? "").foregroundStyle(.secondary)
                        if let time = EpisodeTimeLogic.spokenText(positionSeconds: episode.positionSeconds,
                            durationSeconds: episode.durationSeconds, isPlayed: false) {
                            Text(time).font(.subheadline)
                        }
                    }
                }
                .rotorActions(actions)
                .quickActionsContextMenu(actions)
            }
        }
        .navigationTitle("Listening Places")
        .modifier(PreviewReplacement(pending: $pending))
    }
}

enum PreviewTab: RawRepresentable, CaseIterable, Identifiable, Hashable {
    case inbox, queue, library, discover, downloads, settings, personalAudio, nowPlaying, navigate
    case shortcut(PreviewLink)

    static let allCases: [PreviewTab] = [
        .inbox, .queue, .library, .discover, .downloads, .settings, .personalAudio, .nowPlaying, .navigate
    ]

    var link: PreviewLink? {
        if case .shortcut(let link) = self { return link }
        return nil
    }

    init?(rawValue: String) {
        switch rawValue {
        case "inbox": self = .inbox
        case "queue": self = .queue
        case "library": self = .library
        case "discover": self = .discover
        case "downloads": self = .downloads
        case "settings": self = .settings
        case "personalAudio": self = .personalAudio
        case "nowPlaying": self = .nowPlaying
        case "navigate": self = .navigate
        default:
            guard let link = PreviewLink(key: rawValue) else { return nil }
            self = .shortcut(link)
        }
    }

    var rawValue: String {
        switch self {
        case .inbox: "inbox"
        case .queue: "queue"
        case .library: "library"
        case .discover: "discover"
        case .downloads: "downloads"
        case .settings: "settings"
        case .personalAudio: "personalAudio"
        case .nowPlaying: "nowPlaying"
        case .navigate: "navigate"
        case .shortcut(let link): link.key
        }
    }

    var id: Self { self }

    init(_ tab: RootTab) {
        switch tab {
        case .inbox: self = .inbox
        case .queue: self = .queue
        case .library: self = .library
        case .downloads: self = .downloads
        case .settings: self = .settings
        }
    }

    var title: String {
        switch self {
        case .inbox: String(localized: "Inbox")
        case .queue: String(localized: "Queue")
        case .library: String(localized: "Library")
        case .discover: String(localized: "Discover")
        case .downloads: String(localized: "Downloads")
        case .settings: String(localized: "Settings")
        case .personalAudio: String(localized: "Personal Audio")
        case .nowPlaying: String(localized: "Now Playing")
        case .navigate: String(localized: "Navigate")
        case .shortcut: String(localized: "Shortcut")
        }
    }

    var symbol: String {
        switch self {
        case .inbox: "tray"
        case .queue: "list.bullet"
        case .library: "books.vertical"
        case .discover: "magnifyingglass"
        case .downloads: "arrow.down.circle"
        case .settings: "gearshape"
        case .personalAudio: "waveform"
        case .nowPlaying: "play.circle"
        case .navigate: "square.grid.2x2"
        case .shortcut(let link): link.symbol
        }
    }
}

/// A proposal belongs to one ordered collection. Never transfer membership.
struct PreviewMove {
    enum Side { case before, after }
    let item: PreviewTab
    let index: Int
    let result: [PreviewTab]

    init?(_ item: PreviewTab, relativeTo target: PreviewTab, side: Side, in members: [PreviewTab]) {
        guard item != target, let old = members.firstIndex(of: item) else { return nil }
        var next = members
        next.remove(at: old)
        guard let anchor = next.firstIndex(of: target) else { return nil }
        let index = side == .before ? anchor : anchor + 1
        guard index != old else { return nil }
        next.insert(item, at: index)
        self.item = item
        self.index = index
        result = next
    }
}

struct PreviewOrder: Equatable {
    static let enabledKey = "earshot.navigationPreview.v1.enabled"
    static let orderKey = "earshot.navigationPreview.v1.order"
    static let destinationsKey = "earshot.navigationPreview.v1.destinations"
    static let capacity = 4
    static let defaults: [PreviewTab] = [.inbox, .queue, .library, .discover]
    private(set) var pins: [PreviewTab]
    var tabs: [PreviewTab] { pins + [.navigate] }
    var available: [PreviewTab] { PreviewTab.allCases.filter { !tabs.contains($0) } }
    var encoded: String { pins.map(\.rawValue).joined(separator: ",") }

    init(_ stored: String = "", destinations: Bool = false) {
        var unique: [PreviewTab] = []
        for part in stored.split(separator: ",") {
            guard let tab = PreviewTab(rawValue: String(part)), tab != .navigate,
                  !unique.contains(tab) else { continue }
            unique.append(tab)
        }
        if destinations {
            pins = unique + PreviewTab.allCases.filter { $0 != .navigate && !unique.contains($0) }
            return
        }
        if unique.isEmpty { unique = Self.defaults }
        pins = Array(unique.prefix(Self.capacity))
        if !pins.contains(.library) {
            if pins.count == Self.capacity { pins.removeLast() }
            pins.append(.library)
        }
    }

    /// An unpinned launch destination opens in Navigate without changing the pins.
    func resolve(_ destination: PreviewTab) -> (selection: PreviewTab, detail: PreviewTab?) {
        tabs.contains(destination) ? (destination, nil) : (.navigate, destination)
    }

    mutating func move(_ tab: PreviewTab, by delta: Int) {
        guard delta == -1 || delta == 1, let index = pins.firstIndex(of: tab),
              pins.indices.contains(index + delta) else { return }
        move(tab, to: index + delta)
    }

    mutating func move(_ tab: PreviewTab, to target: Int) {
        guard let index = pins.firstIndex(of: tab), pins.indices.contains(target),
              index != target else { return }
        guard let move = PreviewMove(tab, relativeTo: pins[target],
                                     side: index < target ? .after : .before, in: pins) else { return }
        pins = move.result
    }

    mutating func addDestination(_ tab: PreviewTab) -> Bool {
        guard tab.link != nil, !pins.contains(tab) else { return false }
        pins.append(tab)
        return true
    }

    mutating func removeDestination(_ tab: PreviewTab) -> Bool {
        guard tab.link != nil, let index = pins.firstIndex(of: tab) else { return false }
        pins.remove(at: index)
        return true
    }

    mutating func replace(_ old: PreviewTab, with tab: PreviewTab) -> Bool {
        guard tab.link != nil, isFull, canUnpin(old), !pins.contains(tab),
              let index = pins.firstIndex(of: old) else { return false }
        pins[index] = tab
        return true
    }

    var isFull: Bool { pins.count >= Self.capacity }

    func canUnpin(_ tab: PreviewTab) -> Bool {
        tab != .library && tab != .navigate && pins.contains(tab)
    }

    // A delayed action must never toggle the destination back the other way.
    @discardableResult
    mutating func setPinned(_ pinned: Bool, tab: PreviewTab) -> Bool {
        if pinned {
            guard !isFull, !pins.contains(tab), tab != .navigate else { return false }
            pins.append(tab)
        } else {
            guard canUnpin(tab) else { return false }
            pins.removeAll { $0 == tab }
        }
        return true
    }
}

/// Device-local order for the actions on a Navigate row. Never keyed by pin or index.
enum PreviewShortcut: String, Hashable, StableQuickActionPresentation {
    case manageNavigate, manageTabs, search, downloadSettings

    var id: Self { self }
    var isDestructive: Bool { false }

    var label: String {
        switch self {
        case .manageNavigate: String(localized: "Manage Navigate")
        case .manageTabs: String(localized: "Manage Tabs")
        case .search: String(localized: "Search Podcasts")
        case .downloadSettings: String(localized: "Download Settings")
        }
    }

    static func key(for tab: PreviewTab) -> String {
        "earshot.navigationPreview.v1.actions.\(tab.rawValue)"
    }

    static func defaults(for tab: PreviewTab) -> [Self] {
        switch tab {
        case .discover: [.manageNavigate, .search]
        case .settings: [.manageNavigate, .manageTabs]
        case .downloads: [.downloadSettings, .manageNavigate]
        default: [.manageNavigate]
        }
    }

    static func ordered(for tab: PreviewTab, stored: String) -> [Self] {
        var remaining = defaults(for: tab)
        var result: [Self] = []
        for value in stored.split(separator: ",") {
            guard let action = Self(rawValue: String(value)),
                  let index = remaining.firstIndex(of: action) else { continue }
            result.append(remaining.remove(at: index))
        }
        return result + remaining
    }
}

struct PreviewShortcutRow: View {
    @Environment(PreviewLinks.self) private var links: PreviewLinks?
    @State private var pending: PreviewLink?
    let tab: PreviewTab
    let select: () -> Void
    let perform: (PreviewShortcut) -> Void
    @AppStorage private var stored: String

    init(tab: PreviewTab, select: @escaping () -> Void, perform: @escaping (PreviewShortcut) -> Void) {
        self.tab = tab
        self.select = select
        self.perform = perform
        _stored = AppStorage(wrappedValue: "", PreviewShortcut.key(for: tab))
    }

    var body: some View {
        let actions = PreviewShortcut.ordered(for: tab, stored: stored)
        let row = Button(action: select) {
            Label(links?.title(tab) ?? tab.title, systemImage: tab.symbol)
        }
        if let link = tab.link, let links {
            let commands = links.actions(link) { pending = link } + actions.map { action in
                QuickActionItem(id: action.rawValue, label: action.label, isDestructive: false) { perform(action) }
            }
            row.rotorActions(commands).quickActionsContextMenu(commands)
                .modifier(PreviewReplacement(pending: $pending))
        } else {
            row.stableActionsRotor(actions, perform: perform)
                .stableActionsContextMenu(actions, perform: perform)
        }
    }
}

private struct PreviewShortcutEditor: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(PreviewTab.allCases.filter { PreviewShortcut.defaults(for: $0).count > 1 }) { tab in
                        NavigationLink(tab.title) { PreviewShortcutOrder(tab: tab) }
                    }
                } footer: {
                    Text("Choose the order of VoiceOver actions and menu items for each row in Navigate. Moving or unpinning a tab keeps its action order.")
                }
            }
            .navigationTitle("Navigate Actions")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct PreviewShortcutOrder: View {
    let tab: PreviewTab
    @AppStorage private var stored: String
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @AccessibilityFocusState private var focused: PreviewShortcut?

    init(tab: PreviewTab) {
        self.tab = tab
        _stored = AppStorage(wrappedValue: "", PreviewShortcut.key(for: tab))
    }

    private var order: [PreviewShortcut] { PreviewShortcut.ordered(for: tab, stored: stored) }

    var body: some View {
        let actions = order
        List {
            ForEach(actions, id: \.self) { action in
                if let index = actions.firstIndex(of: action) {
                    HStack {
                        Text(action.label)
                            .accessibilityValue("\(index + 1) of \(actions.count)")
                            .accessibilityFocused($focused, equals: action)
                            .accessibilityActions {
                                if index > 0 { Button("Move Up") { move(action, by: -1) } }
                                if index + 1 < actions.count { Button("Move Down") { move(action, by: 1) } }
                            }
                        Spacer()
                        if index > 0 {
                            Button("Move Up") { move(action, by: -1) }
                                .accessibilityLabel("Move Up, \(action.label)")
                                .accessibilityHidden(voiceOver)
                        }
                        if index + 1 < actions.count {
                            Button("Move Down") { move(action, by: 1) }
                                .accessibilityLabel("Move Down, \(action.label)")
                                .accessibilityHidden(voiceOver)
                        }
                    }
                    .buttonStyle(.borderless)
                }
            }
            Button("Restore Default Actions") { stored = "" }
        }
        .navigationTitle(tab.title)
    }

    private func move(_ action: PreviewShortcut, by delta: Int) {
        var next = order
        guard let index = next.firstIndex(of: action), next.indices.contains(index + delta) else { return }
        next.swapAt(index, index + delta)
        stored = next.map(\.rawValue).joined(separator: ",")
        if voiceOver {
            focused = action
            Announcer.announce(String(localized: "\(action.label), position \(index + delta + 1) of \(next.count)"))
        }
    }
}

struct NavigationPreviewSettings: View {
    @AppStorage(PreviewOrder.enabledKey) private var enabled = false
    @State private var editing = false
    @State private var editingDestinations = false
    @State private var editingActions = false

    var body: some View {
        Toggle("Navigation Preview", isOn: $enabled)
            .accessibilityHint("Try customizable tabs on this device. Navigate always includes Settings.")
        if enabled {
            Button("Manage Tabs") { editing = true }
                .sheet(isPresented: $editing) { PreviewTabEditor() }
            Button("Manage Navigate") { editingDestinations = true }
                .accessibilityHint("Reorder destinations in Navigate without changing your tabs.")
                .sheet(isPresented: $editingDestinations) { PreviewTabEditor(destinations: true) }
            Button("Navigate Actions") { editingActions = true }
                .sheet(isPresented: $editingActions) { PreviewShortcutEditor() }
        }
    }
}

enum PreviewFocus: Hashable {
    case position(PreviewTab)
    case left(PreviewTab)
    case right(PreviewTab)
    case pin(PreviewTab)

    func resolved(in pins: [PreviewTab]) -> Self {
        switch self {
        case .left(let tab) where pins.first == tab: .position(tab)
        case .right(let tab) where pins.last == tab: .position(tab)
        default: self
        }
    }
}

/// One ordered accessibility container for the non-Edit rows. Edit mode
/// uses the existing SwiftUI controls, including the drag and keyboard paths.
struct PreviewDestinationRows: UIViewRepresentable {
    @Environment(PreviewLinks.self) private var links: PreviewLinks?
    let pins: [PreviewTab]
    let move: (PreviewTab, [PreviewTab], Int) -> [PreviewTab]?

    func makeUIView(context: Context) -> Stack {
        let stack = Stack()
        NotificationCenter.default.addObserver(stack, selector: #selector(Stack.abandon),
                                               name: UIApplication.didEnterBackgroundNotification, object: nil)
        stack.axis = .vertical
        stack.spacing = 12
        stack.isAccessibilityElement = false
        stack.accessibilityContainerType = .semanticGroup
        return stack
    }

    static func dismantleUIView(_ stack: Stack, coordinator: ()) {
        NotificationCenter.default.removeObserver(stack)
        stack.invalidate()
    }

    func updateUIView(_ stack: Stack, context: Context) {
        stack.titles = Dictionary(uniqueKeysWithValues: pins.map { ($0, links?.title($0) ?? $0.title) })
        stack.render(pins, move: move)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: Stack, context: Context) -> CGSize? {
        guard let width = proposal.width else { return nil }
        return uiView.systemLayoutSizeFitting(
            CGSize(width: width, height: 0),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        )
    }

    final class Stack: UIStackView {
        var titles: [PreviewTab: String] = [:]
        private var order: [PreviewTab] = []
        private var rows: [PreviewTab: UILabel] = [:]
        private var apply: ((PreviewTab, [PreviewTab], Int) -> [PreviewTab]?)?

        private var held: PreviewTab?
        private var revision = 0

        func invalidate() {
            revision += 1
            held = nil
            apply = nil
        }

        @objc func abandon() {
            guard held != nil else { return }
            held = nil
            configureActions()
        }

        private func configureActions() {
            revision += 1
            let token = revision
            for (index, tab) in order.enumerated() {
                var actions: [UIAccessibilityCustomAction] = []
                func add(_ name: String, _ body: @escaping (Stack) -> Bool) {
                    actions.append(UIAccessibilityCustomAction(name: name) { [weak self] _ in
                        guard let self, self.revision == token else { return false }
                        return body(self)
                    })
                }
                if let source = held {
                    for side in [PreviewMove.Side.before, .after] {
                        guard let proposal = PreviewMove(source, relativeTo: tab, side: side, in: order) else { continue }
                        let name = side == .before ? String(localized: "Drop Before") : String(localized: "Drop After")
                        add(name) { $0.finish(proposal.item, at: proposal.index) }
                    }
                    // Keep cancellation on the picked row. A focus jump from
                    // another row can leave VoiceOver on the wrong destination.
                    if source == tab {
                        add(String(localized: "Cancel Move")) { stack in
                            stack.abandon()
                            Announcer.announce(String(localized: "Move cancelled"))
                            return true
                        }
                    }
                } else {
                    if index > 0 {
                        add(String(localized: "Move Up")) { $0.finish(tab, at: index - 1) }
                    }
                    if index + 1 < order.count {
                        add(String(localized: "Move Down")) { $0.finish(tab, at: index + 1) }
                    }
                    if order.count > 1 {
                        add(String(localized: "Pick Up")) { stack in
                            stack.held = tab
                            stack.configureActions()
                            Announcer.announce(String(localized: "Picked up \(stack.titles[tab] ?? tab.title). Choose Drop Before or Drop After on a destination. Return to \(stack.titles[tab] ?? tab.title) to cancel."))
                            return true
                        }
                    }
                }
                rows[tab]?.accessibilityCustomActions = actions
            }
        }

        private func finish(_ tab: PreviewTab, at index: Int) -> Bool {
            guard let apply, let next = apply(tab, order, index) else {
                abandon()
                return false
            }
            render(next, move: apply)
            layoutIfNeeded()
            UIAccessibility.post(notification: .layoutChanged, argument: rows[tab])
            return true
        }

        func render(_ pins: [PreviewTab], move: @escaping (PreviewTab, [PreviewTab], Int) -> [PreviewTab]?) {
            apply = move
            if order == pins {
                for (index, tab) in pins.enumerated() {
                    let title = String(localized: "\(titles[tab] ?? tab.title), \(index + 1) of \(pins.count)")
                    if rows[tab]?.text != title { rows[tab]?.text = title }
                }
                return
            }
            for tab in order where !pins.contains(tab) {
                rows.removeValue(forKey: tab)?.superview?.removeFromSuperview()
            }
            held = nil
            order = pins
            for (index, tab) in pins.enumerated() {
                let label = rows[tab] ?? makeLabel()
                rows[tab] = label
                if let card = label.superview, arrangedSubviews[index] !== card {
                    removeArrangedSubview(card)
                    insertArrangedSubview(card, at: index)
                    insertSubview(card, at: index)
                }
                label.text = String(localized: "\(titles[tab] ?? tab.title), \(index + 1) of \(pins.count)")
                label.accessibilityIdentifier = "position.\(tab.rawValue)"
            }
            configureActions()
            accessibilityElements = pins.compactMap { rows[$0] }
            setNeedsLayout()
        }

        private func makeLabel() -> UILabel {
            let card = UIView()
            card.backgroundColor = .systemBackground
            card.layer.cornerRadius = 14
            let label = UILabel()
            label.numberOfLines = 0
            label.font = .preferredFont(forTextStyle: .headline)
            label.adjustsFontForContentSizeCategory = true
            label.isAccessibilityElement = true
            label.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
                label.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
                label.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
                label.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16)
            ])
            addArrangedSubview(card)
            return label
        }

    }
}

struct PreviewTabEditor: View {
    @Environment(PreviewLinks.self) private var links: PreviewLinks?
    private func title(_ tab: PreviewTab) -> String { links?.title(tab) ?? tab.title }
    private let destinations: Bool
    @AppStorage private var stored: String

    init(destinations: Bool = false) {
        self.destinations = destinations
        _stored = AppStorage(wrappedValue: "", destinations ? PreviewOrder.destinationsKey : PreviewOrder.orderKey)
    }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @AccessibilityFocusState private var focused: PreviewFocus?
    @State private var pendingFocus: PreviewFocus?
    #if DEBUG
    @State private var focusTrace = ""
    #endif
    @State private var editingOrder = false
    @State private var dragSession = UUID().uuidString
    @State private var feedback: String?
    private var order: PreviewOrder { PreviewOrder(stored, destinations: destinations) }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroll in
                editor
                    .onChange(of: stored) { _, _ in
                        if let pendingFocus {
                            if case .pin(let tab) = pendingFocus { scroll.scrollTo(tab) }
                            if case .position(let tab) = pendingFocus { scroll.scrollTo(tab) }
                            focused = pendingFocus
                        }
                        pendingFocus = nil
                        if let feedback { Announcer.announce(feedback) }
                        feedback = nil
                    }
            }
        }
    }

    private var editor: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(destinations ? "Destinations" : "Pinned tabs").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                if destinations {
                    Text("Move destinations up or down without changing your bottom tabs.")
                } else {
                    Text("Pin up to four tabs. Library stays pinned. Navigate is always last and includes every built-in destination.")
                }
                if destinations && !editingOrder {
                    PreviewDestinationRows(pins: order.pins) { tab, snapshot, destination in
                        guard !editingOrder, order.pins == snapshot else { return nil }
                        return commitMove(tab, to: destination, from: .position(tab))
                    }
                } else {
                    ForEach(order.pins) { tab in
                        editorRow(tab)
                            .id(tab)
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.background, in: RoundedRectangle(cornerRadius: 14))
                            .dropDestination(for: String.self, action: { items, _ in
                                guard editingOrder, items.count == 1,
                                      let source = order.pins.first(where: { dragID($0) == items[0] }),
                                      let target = order.pins.firstIndex(of: tab), source != tab else { return false }
                                commitMove(source, to: target, from: .position(source))
                                return true
                            }, isTargeted: { _ in })
                    }
                }
                if !destinations {
                    Text("Other destinations").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    let other = (links?.listed ?? []).filter { $0.link != nil && !order.pins.contains($0) }
                    ForEach(order.available + other.sorted { title($0) < title($1) }) { tab in
                        availableRow(tab).id(tab)
                    }
                }
                Button(destinations ? "Restore Navigate Order" : "Restore Default Tabs") {
                    pendingFocus = nil
                    let keep = destinations ? order.pins.filter { $0.link != nil } : []
                    stored = (PreviewOrder(destinations: destinations).pins + keep).map(\.rawValue).joined(separator: ",")
                    Announcer.announce(destinations ? "Navigate order restored" : "Default tabs restored")
                }
                .frame(minHeight: 44)
            }
            .padding()
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(destinations ? "Manage Navigate" : "Manage Tabs")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(editingOrder ? "Finish Editing" : "Edit") {
                    dragSession = UUID().uuidString
                    editingOrder.toggle()
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-traceTabFocus") {
                    Button("Done") { dismiss() }.accessibilityValue(focusTrace)
                } else {
                    Button("Done") { dismiss() }
                }
                #else
                Button("Done") { dismiss() }
                #endif
            }
        }
        #if DEBUG
        #if targetEnvironment(simulator)
        .task {
            let args = ProcessInfo.processInfo.arguments
            guard args.contains("-uiTestScreenshotSeed"), args.contains("-traceTabFocus") else { return }
            if destinations && args.contains("-exercisePair") {
                await exercisePair(reverse: args.contains("-reversePair"))
            } else if destinations && args.contains("-exerciseDestinationActions") {
                let moves = args.contains("-reverseDestination")
                    ? ["Move Down", "Move Down", "Move Up", "Move Down", "Move Up"] : ["Move Down"]
                await exerciseActions(on: "Inbox", names: moves)
            } else if !destinations && args.contains("-exerciseQueueActions") {
                await exerciseActions(on: "Queue", names: ["Unpin", "Pin", "Move Left", "Move Left", "Move Right", "Unpin"])
            }
        }
        #endif
        .task(id: stored) {
            guard ProcessInfo.processInfo.arguments.contains("-traceTabFocus") else { return }
            var trace = [stored]
            for ms in [0, 100, 400, 1100] {
                do { try await Task.sleep(for: .milliseconds(ms)) } catch { return }
                let item = UIAccessibility.focusedElement(using: .notificationVoiceOver) as? NSObject
                // SwiftUI's focus objects can omit UIAccessibilityIdentification.
                // Record the object, role and unique control label separately from speech.
                let role = item?.accessibilityTraits.contains(.button) == true ? "button" : "text"
                let identity = item.map { String(describing: ObjectIdentifier($0)) } ?? "none"
                trace.append(identity + ":" + role + ":" + (item?.accessibilityLabel ?? "nil"))
            }
            focusTrace = trace.joined(separator: "|")
        }
        #endif
    }

    #if DEBUG && targetEnvironment(simulator)
    // The test process signals only after the preceding spoken swipe returns.
    // Do not fire on an intermediate focus change during the previous move.
    private func exercisePair(reverse: Bool) async {
        var token: Int32 = 0
        guard notify_register_check("media.payown.earshot.tests.destination", &token) == 0 else { return }
        defer { notify_cancel(token) }
        var changed: Int32 = 0
        notify_check(token, &changed)
        let steps = ProcessInfo.processInfo.arguments.contains("-relativeDrops")
            ? [("Inbox", "Pick Up"), ("Inbox", "Cancel Move"), ("Queue", "Pick Up"),
               ("Library", "Drop Before"), ("Inbox", "Pick Up"), ("Queue", "Drop After")]
            : [(reverse ? "Inbox" : "Queue", "Move Up"), (reverse ? "Queue" : "Inbox", "Move Down")]
        let skip = ProcessInfo.processInfo.arguments.contains("-relativeDrops") && !ProcessInfo.processInfo.arguments.contains("-cancelFirst")
        for (title, name) in steps.dropFirst(skip ? 2 : 0) {
            while !Task.isCancelled {
                guard notify_check(token, &changed) == 0 else { return }
                if changed != 0 { break }
                do { try await Task.sleep(for: .milliseconds(20)) } catch { return }
            }
            guard !Task.isCancelled,
                  let item = UIAccessibility.focusedElement(using: .notificationVoiceOver) as? NSObject,
                  item.accessibilityLabel?.components(separatedBy: ",").first == title,
                  let action = item.accessibilityCustomActions?.first(where: { $0.name == name }),
                  action.actionHandler?(action) == true else { return }
        }
    }

    // XCUIVoiceOverService can navigate but cannot select rotor actions. On
    // seeded simulator runs only, invoke the actual focused element's public
    // handlers. Stop on lost focus instead of moving it from the test.
    private func exerciseActions(on title: String, names: [String]) async {
        for name in names {
            let deadline = ContinuousClock.now + .seconds(45)
            while !Task.isCancelled {
                guard ContinuousClock.now < deadline else { return }
                if let item = UIAccessibility.focusedElement(using: .notificationVoiceOver) as? NSObject,
                   item.accessibilityLabel?.components(separatedBy: ",").first == title,
                   let action = item.accessibilityCustomActions?.first(where: { $0.name == name }),
                   let invoke = action.actionHandler {
                    guard invoke(action) else { return }
                    // Allow the existing focus samples and speech to complete.
                    do { try await Task.sleep(for: .seconds(3)) } catch { return }
                    break
                }
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            }
        }
    }
    #endif

    private func availableRow(_ tab: PreviewTab) -> some View {
        HStack {
            Text(title(tab))
                .accessibilityIdentifier("available.\(tab.rawValue)")
                .accessibilityValue(order.isFull ? "Not pinned. Tabs full. Unpin another tab first." : "Not pinned")
                .accessibilityFocused($focused, equals: .pin(tab))
                .accessibilityActions {
                    if !order.isFull {
                        Button("Pin") { setPinned(true, tab: tab) }
                    }
                }
            Spacer()
            Button("Pin") { setPinned(true, tab: tab) }
                .accessibilityLabel("Pin \(title(tab))")
                .disabled(order.isFull)
                .frame(minHeight: 44)
                .accessibilityHidden(voiceOver)
        }
    }

    @ViewBuilder
    private func editorRow(_ tab: PreviewTab) -> some View {
        if let index = order.pins.firstIndex(of: tab) {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(title(tab)), \(index + 1) of \(order.pins.count)")
                    .font(.headline)
                    .accessibilityIdentifier("position.\(tab.rawValue)")
                    .accessibilityFocused($focused, equals: .position(tab))
                    .accessibilityActions {
                        if index > 0 {
                            Button(destinations ? "Move Up" : "Move Left") { move(tab, -1, from: .position(tab)) }
                        }
                        if index + 1 < order.pins.count {
                            Button(destinations ? "Move Down" : "Move Right") { move(tab, 1, from: .position(tab)) }
                        }
                        if !destinations && order.canUnpin(tab) {
                            Button("Unpin") { setPinned(false, tab: tab) }
                        }
                    }
                if editingOrder {
                    Image(systemName: "line.3.horizontal")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                        .draggable(dragID(tab))
                        .accessibilityLabel("Drag \(title(tab))")
                        .accessibilityIdentifier("handle.\(tab.rawValue)")
                        .accessibilityHidden(voiceOver)
                    if index > 0 {
                        Button(destinations ? "Move Up" : "Move Left") { move(tab, -1, from: .left(tab)) }
                            .accessibilityLabel(destinations ? "Move Up, \(title(tab))" : "Move Left, \(title(tab))")
                            .accessibilityIdentifier("Left.\(tab.rawValue)")
                            .accessibilityFocused($focused, equals: .left(tab))
                            .frame(minHeight: 44)
                            .accessibilityHidden(voiceOver && !destinations)
                    }
                    if index + 1 < order.pins.count {
                        Button(destinations ? "Move Down" : "Move Right") { move(tab, 1, from: .right(tab)) }
                            .accessibilityLabel(destinations ? "Move Down, \(title(tab))" : "Move Right, \(title(tab))")
                            .accessibilityIdentifier("Right.\(tab.rawValue)")
                            .accessibilityFocused($focused, equals: .right(tab))
                            .frame(minHeight: 44)
                            .accessibilityHidden(voiceOver && !destinations)
                    }
                }
                if !destinations && order.canUnpin(tab) {
                    Button("Unpin \(title(tab))") { setPinned(false, tab: tab) }
                        .frame(minHeight: 44)
                        .accessibilityHidden(voiceOver)
                }
            }
            .buttonStyle(.borderless)
        }
    }

    private func move(_ tab: PreviewTab, _ delta: Int, from origin: PreviewFocus) {
        guard let index = order.pins.firstIndex(of: tab) else { return }
        commitMove(tab, to: index + delta, from: origin)
    }

    private func dragID(_ tab: PreviewTab) -> String { dragSession + String(tab.hashValue) }

    @discardableResult
    private func commitMove(_ tab: PreviewTab, to destination: Int, from origin: PreviewFocus) -> [PreviewTab]? {
        var next = order
        next.move(tab, to: destination)
        guard next != order, let index = next.pins.firstIndex(of: tab) else { return nil }
        // The ordered container restores its own focus after layout.
        if destinations && !editingOrder {
            stored = next.encoded
            return next.pins
        }
        let target = origin.resolved(in: next.pins)
        pendingFocus = target
        // The position label itself speaks the result when focus moves there.
        if target != .position(tab) {
            feedback = String(localized: "\(title(tab)), position \(index + 1) of \(next.pins.count)")
        }
        stored = next.encoded
        return next.pins
    }

    private func setPinned(_ pinned: Bool, tab: PreviewTab) {
        guard !destinations else { return }
        var next = order
        guard next.setPinned(pinned, tab: tab) else {
            focused = next.pins.contains(tab) ? .position(tab) : .pin(tab)
            return
        }
        // The newly focused row speaks the new state. No second announcement.
        pendingFocus = pinned ? .position(tab) : .pin(tab)
        if !pinned && tab.link != nil && links?.listed.contains(tab) != true { pendingFocus = .position(.library) }
        stored = next.encoded
    }
}
#endif
