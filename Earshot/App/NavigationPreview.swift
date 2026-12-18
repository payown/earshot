#if EARSHOT_NAVIGATION_PREVIEW
import SwiftUI

/// Device-local experiment. Neither key participates in synced app settings.
enum PreviewTab: String, CaseIterable, Identifiable, Hashable {
    case inbox, queue, library, discover, downloads, settings, personalAudio, navigate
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
        case .navigate: String(localized: "Navigate")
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
        case .navigate: "square.grid.2x2"
        }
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
        pins.remove(at: index)
        pins.insert(tab, at: target)
    }

    var isFull: Bool { pins.count >= Self.capacity }

    func canUnpin(_ tab: PreviewTab) -> Bool {
        tab != .library && tab != .navigate && pins.contains(tab)
    }

    // A delayed action must never toggle the destination back the other way.
    @discardableResult
    mutating func setPinned(_ pinned: Bool, tab: PreviewTab) -> Bool {
        if pinned {
            guard !isFull, available.contains(tab) else { return false }
            pins.append(tab)
        } else {
            guard canUnpin(tab) else { return false }
            pins.removeAll { $0 == tab }
        }
        return true
    }
}

struct NavigationPreviewSettings: View {
    @AppStorage(PreviewOrder.enabledKey) private var enabled = false
    @State private var editing = false

    var body: some View {
        Toggle("Navigation Preview", isOn: $enabled)
            .accessibilityHint("Try customizable tabs on this device. Navigate always includes Settings.")
        if enabled {
            Button("Manage Tabs") { editing = true }
                .sheet(isPresented: $editing) { PreviewTabEditor() }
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

struct PreviewTabEditor: View {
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
                    Text("Pin up to four tabs. Library stays pinned. Navigate is always last and includes every destination.")
                }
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
                if !destinations {
                    Text("Other destinations").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    ForEach(order.available) { tab in
                        availableRow(tab).id(tab)
                    }
                }
                Button(destinations ? "Restore Navigate Order" : "Restore Default Tabs") {
                    pendingFocus = nil
                    stored = PreviewOrder(destinations: destinations).encoded
                    Announcer.announce(destinations ? "Navigate order restored" : "Default tabs restored")
                }
                .frame(minHeight: 44)
                .accessibilitySortPriority(destinationPriority(order.pins.count))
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
            if destinations && args.contains("-exerciseDestinationActions") {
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
            Text(tab.title)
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
                .accessibilityLabel("Pin \(tab.title)")
                .disabled(order.isFull)
                .frame(minHeight: 44)
                .accessibilityHidden(voiceOver)
        }
    }

    // Stable IDs preserve focus when a row moves. Also give VoiceOver the
    // current reading order, including Restore after the last destination.
    // In Edit, keep the system ordering of each row and its adjacent buttons.
    private func destinationPriority(_ index: Int) -> Double {
        destinations && !editingOrder ? -Double(index + 1) : 0
    }

    @ViewBuilder
    private func editorRow(_ tab: PreviewTab) -> some View {
        if let index = order.pins.firstIndex(of: tab) {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(tab.title), \(index + 1) of \(order.pins.count)")
                    .font(.headline)
                    .accessibilityIdentifier("position.\(tab.rawValue)")
                    .accessibilitySortPriority(destinationPriority(index))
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
                        .accessibilityLabel("Drag \(tab.title)")
                        .accessibilityIdentifier("handle.\(tab.rawValue)")
                        .accessibilityHidden(voiceOver)
                    if index > 0 {
                        Button(destinations ? "Move Up" : "Move Left") { move(tab, -1, from: .left(tab)) }
                            .accessibilityLabel(destinations ? "Move Up, \(tab.title)" : "Move Left, \(tab.title)")
                            .accessibilityIdentifier("Left.\(tab.rawValue)")
                            .accessibilityFocused($focused, equals: .left(tab))
                            .frame(minHeight: 44)
                            .accessibilityHidden(voiceOver && !destinations)
                    }
                    if index + 1 < order.pins.count {
                        Button(destinations ? "Move Down" : "Move Right") { move(tab, 1, from: .right(tab)) }
                            .accessibilityLabel(destinations ? "Move Down, \(tab.title)" : "Move Right, \(tab.title)")
                            .accessibilityIdentifier("Right.\(tab.rawValue)")
                            .accessibilityFocused($focused, equals: .right(tab))
                            .frame(minHeight: 44)
                            .accessibilityHidden(voiceOver && !destinations)
                    }
                }
                if !destinations && order.canUnpin(tab) {
                    Button("Unpin \(tab.title)") { setPinned(false, tab: tab) }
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

    private func dragID(_ tab: PreviewTab) -> String { dragSession + tab.rawValue }

    private func commitMove(_ tab: PreviewTab, to destination: Int, from origin: PreviewFocus) {
        var next = order
        next.move(tab, to: destination)
        guard next != order, let index = next.pins.firstIndex(of: tab) else { return }
        let target = origin.resolved(in: next.pins)
        pendingFocus = target
        // The position label itself speaks the result when focus moves there.
        if target != .position(tab) {
            feedback = String(localized: "\(tab.title), position \(index + 1) of \(next.pins.count)")
        }
        stored = next.encoded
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
        stored = next.encoded
    }
}
#endif
