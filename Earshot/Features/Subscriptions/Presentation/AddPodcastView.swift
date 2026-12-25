import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Keep the destination and its return target local to the originating stack.
struct DiscoverEntry: ViewModifier {
    @State private var presented = false
    @State private var restoreFocus = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    DiscoverButton(presented: $presented, restoreFocus: $restoreFocus)
                        .frame(width: 44, height: 44)
                }
            }
            .navigationDestination(isPresented: $presented) {
                AddPodcastView()
            }
    }
}

/// The system toolbar proxy does not propagate SwiftUI accessibility focus.
/// Own the actual control so the return notification can target this button.
private struct DiscoverButton: UIViewRepresentable {
    @Binding var presented: Bool
    @Binding var restoreFocus: Bool

    @MainActor
    final class Coordinator {
        var pending: Task<Void, Never>?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    static func dismantleUIView(_ button: UIButton, coordinator: Coordinator) {
        coordinator.pending?.cancel()
    }

    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: "plus"), for: .normal)
        button.accessibilityLabel = String(localized: "Discover podcasts")
        button.addAction(UIAction { _ in
            restoreFocus = UIAccessibility.isVoiceOverRunning
            presented = true
        }, for: .primaryActionTriggered)
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) {
        let coordinator = context.coordinator
        guard !presented, restoreFocus else {
            coordinator.pending?.cancel()
            coordinator.pending = nil
            return
        }
        // Refresh updates can arrive throughout the pop. Schedule once and
        // cancel if the toolbar disappears or Discover opens again.
        guard coordinator.pending == nil else { return }
        coordinator.pending = Task { @MainActor [weak button, weak coordinator] in
            // Back still owns focus during the native transition.
            do { try await Task.sleep(for: .milliseconds(650)) }
            catch { return }
            coordinator?.pending = nil
            guard let button, button.window != nil, !presented, restoreFocus else { return }
            restoreFocus = false
            if UIAccessibility.isVoiceOverRunning {
                UIAccessibility.post(notification: .layoutChanged, argument: button)
            }
        }
    }
}

/// The shared Discovery screen, pushed within the originating tab's existing
/// `NavigationStack` so the app-level mini player remains reachable throughout
/// browsing. Following a show is the primary action, so this lands the user in
/// directory search (``SearchView`` in the `.addPodcast` scope) — type a show and
/// tap Follow, no intermediate menu.
///
/// Category browsing plus the two less-common ways to add a podcast — paste an RSS
/// URL and import an OPML file — stay reachable as real rows in the search results
/// `List`, supplied to ``SearchView`` via its auxiliary-content slot. This placement is
/// deliberate and is what makes them reliably reachable by VoiceOver:
///
/// - The nav bar fails: once the auto-focused `.searchable` field is active, iOS
///   replaces nav-bar bar-button items with the search/Cancel affordance, so a "more
///   options" menu there vanishes exactly while the user is typing.
/// - The keyboard accessory toolbar (`ToolbarItemGroup(placement: .keyboard)`) fails
///   too: keyboard-accessory items are an input-accessory layer, not scroll content,
///   and VoiceOver does not reliably include them in the linear swipe order — on
///   device they could not be reached at all.
/// - List content does NOT fail: rows in the results `List` are ordinary content
///   elements, always present in the accessibility tree and always in VoiceOver's
///   swipe path regardless of keyboard or `.searchable` state, and VoiceOver scrolls
///   them into view automatically. So a VoiceOver user swiping through the screen
///   reaches "Add by RSS URL" and "Import OPML file" without dismissing anything.
///
/// Autofocus is also suppressed while VoiceOver is running (see ``SearchView``), so a
/// VoiceOver user lands on a calm, fully swipe-navigable screen instead of one forced
/// into active-search state; sighted users still land in the search field and type
/// immediately.
///
/// Native back navigation is always available, and the explicit VoiceOver escape
/// action pops back to the originating screen. When Library becomes visible again it reloads its
/// scalar podcast projection, so newly followed shows appear without a live
/// `@Query` over the full episode graph.
struct AddPodcastView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(OPMLImportCoordinator.self) private var opmlImportCoordinator

    @State private var showingAddByURL = false
    @State private var importingOPML = false

    var body: some View {
        // The search-first screen IS the directory search. Category browsing and
        // secondary add paths are passed as in-content rows so they stay in
        // VoiceOver's swipe path while the keyboard is up.
        SearchView(
            scope: .addPodcast,
            title: "Discover podcasts",
            autoFocusSearch: true,
            usesCompactLanding: true
        ) {
            discoverySection
            otherWaysToAddSection
        }
        .accessibilityAction(.escape) { dismiss() }
        .sheet(isPresented: $showingAddByURL) { AddFeedView() }
        .fileImporter(
            isPresented: $importingOPML,
            allowedContentTypes: [UTType(filenameExtension: "opml") ?? .xml, .xml]
        ) { result in
            handleImport(result)
        }
    }

    private var discoverySection: some View {
        Section(header: Text("Discover").accessibilityAddTraits(.isHeader)) {
            NavigationLink {
                PodcastCategoriesView()
            } label: {
                Label("Browse categories", systemImage: "square.grid.2x2")
            }
            .accessibilityHint("Browse Apple Podcasts charts by category")
        }
    }

    /// The two secondary add paths, rendered as a titled section of real `List` rows
    /// after active search results (or beneath Discover on the empty landing screen).
    /// Each row is a single, clearly-labelled
    /// VoiceOver node — a `Label` (leading SF Symbol + text, so the signal is icon +
    /// text, never colour) inside a system `Button`, which already carries the button
    /// trait and a 44pt-tall List-row hit target. The header trait is on the section
    /// title `Text` itself so VoiceOver reads "Other ways to add, heading" without
    /// merging the rows into the header.
    @ViewBuilder
    private var otherWaysToAddSection: some View {
        Section(header: Text("Other ways to add").accessibilityAddTraits(.isHeader)) {
            Button {
                showingAddByURL = true
            } label: {
                Label("Add by RSS URL", systemImage: "link")
            }
            .accessibilityHint("Paste a podcast's RSS feed address to follow it")

            Button {
                importingOPML = true
            } label: {
                Label("Import OPML file", systemImage: "square.and.arrow.down")
            }
            .accessibilityHint("Pick an OPML file to follow several podcasts at once")
        }
    }

    /// Imports a user-picked OPML file via the shared importer, exactly as Settings
    /// and onboarding do. The read, security scope, import, and "Imported N
    /// podcasts" announcement all live in ``OPMLFileImporter`` so this path behaves
    /// identically everywhere. Passing the shared `importProgress` drives the
    /// app-wide import-progress screen (presented from `RootView`), so it appears
    /// over this sheet automatically — we don't present it here, and we don't
    /// duplicate its announcement.
    private func handleImport(_ result: Result<URL, Error>) {
        guard case let .success(url) = result else {
            if case let .failure(error) = result {
                AppLog.data.error("Add podcast OPML import: picker failed: \(error.localizedDescription, privacy: .public)")
            }
            return
        }
        Task {
            await OPMLFileImporter.previewFile(at: url, coordinator: opmlImportCoordinator)
        }
    }
}
