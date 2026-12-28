import SwiftData
import SwiftUI
import UIKit

/// Capture playback order before grouping or search. The cache is local to a
/// Queue screen and never retains live SwiftData objects. Cells only look up IDs.
@MainActor final class QueuePlaybackPositions {
    private let order: [PersistentIdentifier]
    private let ranks: [PersistentIdentifier: Int]
    var total: Int { order.count }

    private init(_ ids: [PersistentIdentifier]) {
        order = ids
        ranks = Dictionary(ids.enumerated().map { ($0.element, $0.offset + 1) },
                           uniquingKeysWith: { first, _ in first })
    }

    subscript(id: PersistentIdentifier) -> Int? { ranks[id] }

    @MainActor final class Cache {
        private var current: QueuePlaybackPositions?

        func positions(for episodes: [Episode]) -> QueuePlaybackPositions {
            let ids = episodes.map(\.persistentModelID)
            if let current, current.order == ids { return current }
            let updated = QueuePlaybackPositions(ids)
            current = updated
            return updated
        }
    }
}

/// Invalid or transient duplicate identities fall back to the existing renderer.
@MainActor struct GroupTableState {
    struct Section: Equatable {
        let kind: QueueGroup.Kind
        let title: String
        let ids: [PersistentIdentifier]
    }

    let sections: [Section]
    let groups: [QueueGroup.Kind: QueueGroup]
    let episodes: [PersistentIdentifier: (Episode, QueueGroup.Kind)]
    let mode: QueueMoveMode
    let picked: QueuePickedItem?
    let detail: PersistentIdentifier?
    let order: [QueueItemAction]
    let size: DynamicTypeSize
    let positions: QueuePlaybackPositions?

    init?(groups: [QueueGroup], mode: QueueMoveMode = .grouped,
          picked: QueuePickedItem? = nil, detail: PersistentIdentifier? = nil,
          order: [QueueItemAction] = [], size: DynamicTypeSize = .large,
          positions: QueuePlaybackPositions? = nil) {
        self.positions = positions
        var index = [QueueGroup.Kind: QueueGroup]()
        var rows = [PersistentIdentifier: (Episode, QueueGroup.Kind)]()
        var sections = [Section]()
        for group in groups {
            guard index.updateValue(group, forKey: group.kind) == nil else { return nil }
            var ids = [PersistentIdentifier]()
            for episode in group.episodes {
                let id = episode.persistentModelID
                guard rows.updateValue((episode, group.kind), forKey: id) == nil else { return nil }
                ids.append(id)
            }
            sections.append(Section(kind: group.kind, title: group.podcast?.displayName ?? group.title, ids: ids))
        }
        self.groups = index
        self.sections = sections
        self.episodes = rows
        self.mode = mode
        self.picked = picked
        self.detail = detail
        self.order = order
        self.size = size
    }

    func sameTopology(as other: Self) -> Bool {
        sections.count == other.sections.count && zip(sections, other.sections).allSatisfy {
            $0.kind == $1.kind && $0.ids == $1.ids
        }
    }

    func samePresentation(as other: Self) -> Bool {
        // Flat order can change while visible sections stay identical.
        // Refresh those cells without rebuilding the snapshot or moving focus.
        positions === other.positions && sections == other.sections && mode == other.mode && picked == other.picked &&
        detail == other.detail && order == other.order && size == other.size
    }
}

struct GroupTableBridge: UIViewControllerRepresentable {
    struct MoveFocus {
        let kind: QueueGroup.Kind
        let token = UUID()
    }
    var moveFocus: MoveFocus? = nil
    let state: GroupTableState
    let actions: (QueueGroup) -> [QuickActionItem]
    let content: (Episode, QueueGroup.Kind) -> AnyView

    func makeUIViewController(context: Context) -> GroupTableController {
        GroupTableController(style: .insetGrouped)
    }
    func updateUIViewController(_ controller: GroupTableController, context: Context) {
        controller.update(self)
    }
}

final class GroupTableController: UITableViewController {
    typealias Kind = QueueGroup.Kind
    private var presentation: GroupTableBridge?
    private var headers = [Kind: UITableViewHeaderFooterView]()
    private var source: UITableViewDiffableDataSource<Kind, PersistentIdentifier>!
    #if DEBUG
    static var record: ((String) -> Void)?
    #endif

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "queue")
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = UIFontMetrics(forTextStyle: .body).scaledValue(for: 87)
        tableView.estimatedSectionHeaderHeight = 0
        tableView.estimatedSectionFooterHeight = 0
        tableView.sectionHeaderTopPadding = 0
        source = UITableViewDiffableDataSource(tableView: tableView) { [weak self] table, path, id in
            let cell = table.dequeueReusableCell(withIdentifier: "queue", for: path)
            self?.configure(cell, id: id)
            return cell
        }
    }

    private func configure(_ cell: UITableViewCell, id: PersistentIdentifier) {
        guard let presentation, let (episode, kind) = presentation.state.episodes[id], !episode.isDeleted else {
            cell.contentConfiguration = nil
            return
        }
        #if DEBUG
        Self.record?("cell")
        #endif
        let row = presentation.content(episode, kind)
        cell.selectionStyle = .none
        cell.contentConfiguration = UIHostingConfiguration { row.id(id) }
    }

    func update(_ next: GroupTableBridge) {
        loadViewIfNeeded()
        let old = presentation?.state
        let priorMove = presentation?.moveFocus?.token
        presentation = next
        guard old?.samePresentation(as: next.state) != true else {
            #if DEBUG
            Self.record?("unchanged")
            #endif
            return
        }
        let structureChanged = old?.sameTopology(as: next.state) != true
        if structureChanged {
            #if DEBUG
            Self.record?("snapshot")
            #endif
            headers = headers.filter { next.state.groups[$0.key] != nil }
            var snapshot = NSDiffableDataSourceSnapshot<Kind, PersistentIdentifier>()
            for section in next.state.sections {
                snapshot.appendSections([section.kind])
                snapshot.appendItems(section.ids, toSection: section.kind)
            }
            source.apply(snapshot, animatingDifferences: false) { [weak self] in
                // Only an explicit successful group move can request focus.
                guard old != nil, let move = next.moveFocus, move.token != priorMove,
                      let self, self.presentation?.moveFocus?.token == move.token,
                      self.tableView.window != nil, UIAccessibility.isVoiceOverRunning,
                      let section = self.source.index(for: move.kind) else { return }
                self.tableView.layoutIfNeeded()
                self.tableView.scrollRectToVisible(self.tableView.rectForHeader(inSection: section), animated: false)
                self.tableView.layoutIfNeeded()
                if let target = self.tableView.headerView(forSection: section), target === self.headers[move.kind] {
                    UIAccessibility.post(notification: .layoutChanged, argument: target)
                }
            }
        }
        for (kind, header) in headers { configure(header, kind: kind) }
        if old != nil {
            for path in tableView.indexPathsForVisibleRows ?? [] {
                if let cell = tableView.cellForRow(at: path), let id = source.itemIdentifier(for: path) {
                    configure(cell, id: id)
                }
            }
        }
    }

    override func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        ceil(UIFont.preferredFont(forTextStyle: .headline).lineHeight) + (section == 0 ? 20 : 38)
    }
    override func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat {
        .leastNormalMagnitude
    }
    override func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard let kind = source.sectionIdentifier(for: section) else { return nil }
        if let existing = headers[kind] { return existing }
        let header = UITableViewHeaderFooterView(reuseIdentifier: nil)
        headers[kind] = header
        configure(header, kind: kind)
        return header
    }

    private func configure(_ header: UITableViewHeaderFooterView, kind: Kind) {
        guard let presentation, let group = presentation.state.groups[kind] else { return }
        let title = group.podcast?.displayName ?? group.title
        let count = group.episodes.count
        var configuration = header.defaultContentConfiguration()
        configuration.text = title
        configuration.textProperties.font = .preferredFont(forTextStyle: .headline)
        header.contentConfiguration = configuration
        header.isAccessibilityElement = true
        header.accessibilityTraits = [.staticText, .header]
        header.accessibilityLabel = "\(title), \(count) " + (count == 1 ? "episode" : "episodes")
        header.accessibilityCustomActions = presentation.actions(group).map { action in
            let id = action.id
            return UIAccessibilityCustomAction(name: action.label) { [weak self] _ in
                guard let current = self?.presentation, let live = current.state.groups[kind],
                      let command = current.actions(live).first(where: { $0.id == id }) else { return false }
                command.run()
                return true
            }
        }
    }
}
