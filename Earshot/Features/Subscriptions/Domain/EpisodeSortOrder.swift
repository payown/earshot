import Foundation

/// User-selectable ordering for a podcast's episode list. Persisted per feed as
/// a String raw value, with the legacy global preference as its default.
///
/// Kept pure so the ordering rules are unit-testable without a model context
/// (mirrors ``EpisodeListFilter`` and ``LibrarySort``). Date ties fall back to
/// article-aware title order so the result is stable and deterministic
/// (important for predictable VoiceOver focus).
enum EpisodeSortOrder: String, Codable, Identifiable, Sendable {
    /// Newest published first. The default for a podcast's episode list, which
    /// preserves the pre-existing pubDate-descending order.
    case latestFirst
    /// Oldest published first.
    case latestLast

    var id: String { rawValue }

    /// User-facing label for the sort menu.
    var title: String {
        switch self {
        case .latestFirst: return "Newest to oldest"
        case .latestLast: return "Oldest to newest"
        }
    }

    /// VoiceOver announcement spoken once when the user genuinely changes the
    /// sort, e.g. "Sorted by Latest first". Pure so the wording is testable.
    var announcement: String {
        "Sorted by \(title)"
    }

    /// The single podcast-screen control toggles only between chronological
    /// directions.
    var chronologicalToggleTarget: EpisodeSortOrder {
        self == .latestLast ? .latestFirst : .latestLast
    }

    /// Describes the action the chronological toggle will perform.
    var chronologicalToggleTitle: String {
        switch chronologicalToggleTarget {
        case .latestFirst: return "Sort newest to oldest"
        case .latestLast: return "Sort oldest to newest"
        }
    }

    /// Orders episodes by this sort. `latestFirst`/`latestLast` order by
    /// `pubDate`; episodes with no `pubDate` always sort last regardless of
    /// direction, so undated episodes never jump to the top.
    func sorted(_ episodes: [Episode]) -> [Episode] {
        episodes.sorted(by: precedes)
    }

    /// Store ordering for the dated bucket. A GUID tie-break makes page
    /// boundaries deterministic even when a feed republishes multiple rows with
    /// identical dates and titles. The bounded page is re-sorted with
    /// ``precedes`` after fetching to retain the existing article-aware title
    /// semantics for loaded rows.
    var storeSortDescriptors: [SortDescriptor<Episode>] {
        [
            SortDescriptor(\Episode.pubDate, order: self == .latestFirst ? .reverse : .forward),
            SortDescriptor(\Episode.title, order: .forward),
            SortDescriptor(\Episode.guid, order: .forward),
        ]
    }

    func precedes(_ lhs: Episode, _ rhs: Episode) -> Bool {
        precedes(lhsDate: lhs.pubDate, lhsTitle: lhs.title, lhsGUID: lhs.guid,
                 rhsDate: rhs.pubDate, rhsTitle: rhs.title, rhsGUID: rhs.guid)
    }

    /// The same ordering for lightweight snapshots collected beyond the visible page.
    func precedes(
        lhsDate: Date?, lhsTitle: String, lhsGUID: String,
        rhsDate: Date?, rhsTitle: String, rhsGUID: String
    ) -> Bool {
        let dateOrdered = Self.inDateOrder(
            lhsDate: lhsDate, lhsTitle: lhsTitle,
            rhsDate: rhsDate, rhsTitle: rhsTitle,
            ascending: self == .latestLast
        )
        if dateOrdered { return true }
        let reverseOrdered = Self.inDateOrder(
            lhsDate: rhsDate, lhsTitle: rhsTitle,
            rhsDate: lhsDate, rhsTitle: lhsTitle,
            ascending: self == .latestLast
        )
        if reverseOrdered { return false }
        return lhsGUID.localizedStandardCompare(rhsGUID) == .orderedAscending
    }

    /// Orders two optional dates. `ascending == false` is newest-first. Missing
    /// dates always sort last regardless of direction. Ties (equal dates, or two
    /// missing dates) fall back to article-aware title order so ordering is
    /// stable and deterministic.
    private static func inDateOrder(
        lhsDate: Date?, lhsTitle: String,
        rhsDate: Date?, rhsTitle: String,
        ascending: Bool
    ) -> Bool {
        switch (lhsDate, rhsDate) {
        case let (l?, r?):
            if l == r { return LibrarySort.titlesInOrder(lhsTitle, rhsTitle) }
            return ascending ? (l < r) : (l > r)
        case (nil, nil):
            return LibrarySort.titlesInOrder(lhsTitle, rhsTitle)
        case (nil, _?):
            return false  // lhs undated → sorts after rhs
        case (_?, nil):
            return true   // rhs undated → lhs sorts before
        }
    }
}
