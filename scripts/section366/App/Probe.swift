import SwiftUI

@main struct Probe: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                NavigationStack { Sample() }
                    .tabItem { Label("Queue", systemImage: "list.bullet") }
                Text("Other").tabItem { Label("Other", systemImage: "circle") }
            }
        }
    }
}

struct Show: Identifiable {
    let id: Int
    let count: Int
    var title: String { String(format: "Podcast %02d", id) }
    var label: String { "\(title), \(count) " + (count == 1 ? "episode" : "episodes") }
}

struct Sample: View {
    @State private var query = ""
    let mode = ProcessInfo.processInfo.environment["VARIANT"] ?? "long"
    var shows: [Show] {
        (1...36).map { i in
            let count = mode == "short" ? (i <= 31 ? 1 : (i == 36 ? 160 : 161)) : (i <= 7 ? 24 : 23)
            let near = mode.hasPrefix("after") ? 5 : 4
            let gap = mode == "stretch" ? 8 : (Int(mode.replacingOccurrences(of: "after", with: "")) ?? 24)
            return Show(id: i, count: count + (i == near ? gap - 24 : (i == 36 ? 24 - gap : 0)))
        }
    }
    var body: some View {
        searchableList
            .navigationTitle("Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .principal) {
                Text("Queue").accessibilityAddTraits(.isHeader)
            }}
            .onAppear { Trace.shared.start(mode) }
    }
    @ViewBuilder var searchableList: some View {
        if mode == "none" { rows }
        else if mode == "plain" {
            rows.listStyle(.plain).searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search queue")
        } else if mode == "automatic" {
            rows.searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Search queue")
        } else if mode == "spacing" {
            rows.listSectionSpacing(0).searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search queue")
        } else {
            rows.searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search queue")
        }
    }
    var fourthHeight: CGFloat { mode == "stretch" ? 261 : (mode == "compact" ? 58 : 87) }
    var rows: some View {
        List {
            ForEach(shows) { show in
                Section {
                    ForEach(0..<show.count, id: \.self) { n in
                        Button(n == 0 ? "Opening \(show.id)" : "Item \(show.id)-\(n)") {}
                            .frame(height: show.id == 4 ? fourthHeight : 87)
                            .listRowInsets(EdgeInsets())
                    }
                } header: {
                    Text(show.title)
                        .frame(minHeight: mode == "tall" ? 60 : 0)
                        .accessibilityLabel(show.label)
                        .accessibilityAddTraits(.isHeader)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                            Trace.shared.write("frame \(show.id) \(frame.minY) \(frame.maxY)")
                        }
                        .onAppear { Trace.shared.write("appear \(show.id)") }
                        .onDisappear { Trace.shared.write("disappear \(show.id)") }
                }
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            Trace.shared.write("list \(frame.minY) \(frame.maxY)")
        }
        .onScrollGeometryChange(for: [CGFloat].self) { g in
            [g.contentOffset.y, g.contentInsets.top, g.contentInsets.bottom, g.containerSize.height]
        } action: { _, v in Trace.shared.write("scroll \(v)") }
    }
}

@MainActor final class Trace: NSObject {
    static let shared = Trace()
    let file: FileHandle? = {
        let path = URL.documentsDirectory.appending(path: "synthetic.log")
        if !FileManager.default.fileExists(atPath: path.path) {
            FileManager.default.createFile(atPath: path.path, contents: nil)
        }
        let file = try? FileHandle(forWritingTo: path)
        _ = try? file?.seekToEnd()
        return file
    }()
    func start(_ mode: String) {
        write("mode \(mode)")
        NotificationCenter.default.removeObserver(self)
        NotificationCenter.default.addObserver(self, selector: #selector(focused(_:)),
            name: UIAccessibility.elementFocusedNotification, object: nil)
    }
    func write(_ s: String) {
        try? file?.write(contentsOf: Data("\(ProcessInfo.processInfo.systemUptime*1000) \(s)\n".utf8))
    }
    @objc func focused(_ note: Notification) {
        guard let item = note.userInfo?[UIAccessibility.focusedElementUserInfoKey] as? NSObject,
              let label = item.accessibilityLabel else { return }
        write("focus \(item.accessibilityFrame.midY) \(label)")
    }
}
