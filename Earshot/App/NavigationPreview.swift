#if EARSHOT_NAVIGATION_PREVIEW
import SwiftUI

/// Device-local experiment. Neither key participates in synced app settings.
enum PreviewTab: String, CaseIterable, Identifiable, Hashable {
    case inbox, queue, library, discover, downloads, settings, navigate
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
        case .navigate: "square.grid.2x2"
        }
    }
}

struct PreviewOrder: Equatable {
    static let enabledKey = "earshot.navigationPreview.v1.enabled"
    static let orderKey = "earshot.navigationPreview.v1.order"
    static let capacity = 4
    static let defaults: [PreviewTab] = [.inbox, .queue, .library, .discover]
    private(set) var pins: [PreviewTab]
    var tabs: [PreviewTab] { pins + [.navigate] }
    var available: [PreviewTab] { PreviewTab.allCases.filter { !tabs.contains($0) } }
    var encoded: String { pins.map(\.rawValue).joined(separator: ",") }

    init(_ stored: String = "") {
        var unique: [PreviewTab] = []
        for part in stored.split(separator: ",") {
            guard let tab = PreviewTab(rawValue: String(part)), tab != .navigate,
                  !unique.contains(tab) else { continue }
            unique.append(tab)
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
        pins.swapAt(index, index + delta)
    }

    mutating func toggle(_ tab: PreviewTab) {
        guard tab != .library, tab != .navigate else { return }
        if pins.contains(tab) { pins.removeAll { $0 == tab } }
        else if pins.count < Self.capacity { pins.append(tab) }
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

struct PreviewTabEditor: View {
    @AppStorage(PreviewOrder.orderKey) private var stored = ""
    @Environment(\.dismiss) private var dismiss
    @AccessibilityFocusState private var focused: PreviewTab?
    @State private var pendingFocus: PreviewTab?
    @State private var feedback: String?
    private var order: PreviewOrder { PreviewOrder(stored) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Pinned tabs").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text("Pin up to four tabs. Library stays pinned. Navigate is always last and includes every destination.")
                    ForEach(order.pins) { tab in
                        editorRow(tab)
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.background, in: RoundedRectangle(cornerRadius: 14))
                    }
                    Text("Other destinations").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    ForEach(order.available) { tab in
                        Button("Pin \(tab.title)") { toggle(tab) }
                            .disabled(order.pins.count >= PreviewOrder.capacity)
                            .accessibilityFocused($focused, equals: tab)
                            .frame(minHeight: 44)
                    }
                    Button("Restore Default Tabs") {
                        pendingFocus = nil
                        stored = PreviewOrder().encoded
                        feedback = String(localized: "Default tabs restored")
                    }
                    .frame(minHeight: 44)
                }
                .padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Manage Tabs")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task(id: feedback) {
                guard let message = feedback else { return }
                // Let the rows finish moving before asking VoiceOver to
                // locate the same tab, including when an edge button vanished.
                do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
                if let pendingFocus {
                    if !order.pins.contains(pendingFocus) || order.pins.first == pendingFocus || order.pins.last == pendingFocus {
                        focused = pendingFocus
                    }
                    self.pendingFocus = nil
                    do { try await Task.sleep(for: .milliseconds(700)) } catch { return }
                }
                Announcer.announce(message)
                feedback = nil
            }
        }
    }

    @ViewBuilder
    private func editorRow(_ tab: PreviewTab) -> some View {
        if let index = order.pins.firstIndex(of: tab) {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(tab.title), \(index + 1) of \(order.pins.count)")
                    .font(.headline)
                    .accessibilityFocused($focused, equals: tab)
                if index > 0 {
                    Button("Move Left") { move(tab, -1) }
                        .accessibilityLabel("Move Left, \(tab.title)")
                        .frame(minHeight: 44)
                }
                if index + 1 < order.pins.count {
                    Button("Move Right") { move(tab, 1) }
                        .accessibilityLabel("Move Right, \(tab.title)")
                        .frame(minHeight: 44)
                }
                if tab != .library {
                    Button("Unpin \(tab.title)") { toggle(tab) }
                        .frame(minHeight: 44)
                }
            }
            .buttonStyle(.borderless)
        }
    }

    private func move(_ tab: PreviewTab, _ delta: Int) {
        var next = order
        next.move(tab, by: delta)
        save(next, focusing: tab)
    }

    private func toggle(_ tab: PreviewTab) {
        var next = order
        next.toggle(tab)
        save(next, focusing: tab)
    }

    private func save(_ next: PreviewOrder, focusing tab: PreviewTab) {
        guard next != order else { return }
        stored = next.encoded
        focused = nil
        pendingFocus = tab
        if let index = next.pins.firstIndex(of: tab) {
            feedback = String(localized: "\(tab.title), position \(index + 1) of \(next.pins.count)")
        } else {
            feedback = String(localized: "\(tab.title) unpinned. Available in Navigate.")
        }
    }
}
#endif
