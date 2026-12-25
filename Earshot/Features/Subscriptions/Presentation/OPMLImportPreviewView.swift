import SwiftUI
import SwiftData

/// Onboarding is a full-screen presentation, so the active presentation
/// host owns the entire handoff from preview to progress and retry.
struct OPMLImportPresenter: ViewModifier {
    let active: Bool
    @Environment(\.modelContext) private var modelContext
    @Environment(OPMLImportCoordinator.self) private var opmlImportCoordinator
    @Environment(OPMLImportProgress.self) private var importProgress
    @Environment(DownloadManager.self) private var downloads
    @Environment(EntitlementStore.self) private var entitlements
    @State private var presented: OPMLImportPreview?
    @State private var showOPMLPaywall = false
    @State private var resumeImportAfterPaywall = false
    @State private var confirmOPMLReplacement = false
    @State private var confirmUnreadableOPMLReplacement = false

    func body(content: Content) -> some View {
        content
        .onChange(of: active, initial: true) { _, active in
            guard active else {
                confirmOPMLReplacement = false
                confirmUnreadableOPMLReplacement = false
                return
            }
            presentPreview()
            handlePendingOPMLState()
        }
        .onChange(of: opmlImportCoordinator.preview?.id) { _, _ in presentPreview() }
        .sheet(item: $presented, onDismiss: {
            guard let review = opmlImportCoordinator.preview else { return }
            Task { await opmlImportCoordinator.finishPreview(review) }
        }) { review in
            OPMLImportPreviewView(review: review)
        }
        .onChange(of: opmlImportCoordinator.state) { _, _ in
            handlePendingOPMLState()
        }
        .confirmationDialog(
            "Replace pending OPML import?",
            isPresented: $confirmOPMLReplacement,
            titleVisibility: .visible
        ) {
            Button("Replace pending import", role: .destructive) {
                Task { try? await opmlImportCoordinator.confirmReplacement() }
            }
            Button("Keep pending import", role: .cancel) {
                opmlImportCoordinator.cancelReplacement()
            }
        } message: {
            Text("Earshot can keep one OPML file ready to continue. Replacing it discards the currently pending file.")
        }
        .confirmationDialog(
            "Can't continue the saved OPML import",
            isPresented: $confirmUnreadableOPMLReplacement,
            titleVisibility: .visible
        ) {
            Button("Import the new file") {
                Task {
                    do {
                        try await opmlImportCoordinator.confirmReplacement()
                    } catch {
                        Announcer.announce("Earshot couldn't preserve the previous import or save the new file. Try again.", assertive: true)
                    }
                }
            }
            Button("Cancel", role: .cancel) {
                opmlImportCoordinator.cancelReplacement()
            }
        } message: {
            Text("The saved import is damaged or uses an unsupported format. Earshot will keep a protected copy of it before importing the new file.")
        }
        .sheet(isPresented: $showOPMLPaywall, onDismiss: {
            guard resumeImportAfterPaywall else { return }
            resumeImportAfterPaywall = false
            continuePendingOPMLImport()
        }) {
            PaywallView(showsRestorePurchases: true)
        }
        .onChange(of: entitlements.isEntitled) { wasEntitled, isEntitled in
            guard !wasEntitled, isEntitled, showOPMLPaywall,
                  opmlImportCoordinator.pendingImport?.stopReason == .freeTierLimit else { return }
            resumeImportAfterPaywall = true
            showOPMLPaywall = false
        }
        // Bulk OPML import progress, presented over whichever tab is active. The
        // binding is read-only off the shared state: it appears when an import calls
        // `start()` and auto-dismisses when `finish()` flips `isImporting` false.
        // There's no manual dismiss for v1 (no cancel) — the import is short and the
        // "Imported N podcasts" announcement closes the loop. `.interactiveDismiss`
        // is disabled so a drag can't orphan an in-flight import; auto-dismiss is the
        // only path, which also keeps it off a drag gesture screen-reader users
        // can't reliably perform.
        .sheet(isPresented: Binding(
            get: { importProgress.isImporting },
            set: { _ in }
        )) {
            ImportProgressView(progress: importProgress)
                .interactiveDismissDisabled(true)
                .presentationDetents([.medium])
        }
    }

    private func presentPreview() {
        guard active, presented == nil, let review = opmlImportCoordinator.preview else { return }
        presented = review
    }

    private func handlePendingOPMLState() {
        guard active else { return }
        switch opmlImportCoordinator.state {
        case .readyToImport:
            continuePendingOPMLImport()
        case .replacementRequested:
            confirmOPMLReplacement = true
        case .unreadableReplacementRequested:
            confirmUnreadableOPMLReplacement = true
        default:
            break
        }
    }

    private func continuePendingOPMLImport() {
        guard !importProgress.isImporting else { return }
        Task {
            let result = await OPMLFileImporter.continuePendingImport(
                coordinator: opmlImportCoordinator,
                context: modelContext,
                progress: importProgress,
                downloader: downloads,
                isEntitled: entitlements.isEntitled
            )
            if case .pending(_, .freeTierLimit) = result, !entitlements.isEntitled {
                showOPMLPaywall = true
            }
        }
    }
}

struct OPMLImportPreviewView: View {
    @Bindable var review: OPMLImportPreview
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var followed = Set<String>()

    var body: some View {
        NavigationStack {
            List {
                switch review.result {
                case .loading:
                    ProgressView("Reading OPML file")
                case .invalid:
                    Text("The OPML file isn't valid. Choose a corrected file.")
                case .unreadable:
                    Text("Couldn't read that OPML file. Choose a different file or try again.")
                case .ready where review.entries.isEmpty:
                    Text("No podcasts in this file")
                case .ready:
                    // Native navigation search can replace the confirmation
                    // toolbar while filtering. Keep Import and Cancel reachable.
                    HStack {
                        TextField("Search podcasts", text: $review.query)
                            .accessibilityLabel("Search podcasts")
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                        if !review.query.isEmpty {
                            Button("Clear search", systemImage: "xmark.circle.fill") { review.query = "" }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                        }
                    }
                    OPMLSelectionActions(review: review)
                    if review.matches.isEmpty {
                        Text("No matching podcasts")
                    } else {
                        ForEach(review.matches) { entry in
                            OPMLPreviewRow(entry: entry, followed: followed.contains(entry.id), review: review)
                        }
                    }
                }
            }
            .navigationTitle("Import Podcasts")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.immediately)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import \(review.selected.count)") {
                        if review.confirm() { dismiss() }
                    }
                    .disabled(review.selected.isEmpty)
                    .accessibilityHint("Imports all selected podcasts, including those outside this search")
                }
            }
            .onChange(of: review.selected.count) { _, _ in
                Announcer.announce(review.countText)
            }
            .task {
                let descriptor = FetchDescriptor<Podcast>(predicate: PodcastQuery.followed)
                if let shows = try? context.fetch(descriptor) {
                    let aliases = (try? FeedRepair.movedAddresses(in: context)) ?? [:]
                    followed = Set(shows.map { FeedURLIdentity.canonical($0.feedURL) }).union(aliases.keys)
                }
            }
        }
    }
}

private struct OPMLSelectionActions: View {
    let review: OPMLImportPreview

    var body: some View {
        Section {
            Text(review.countText)
            if review.selected.count < review.entries.count {
                Button("Select All") { review.select(true, matchingOnly: false) }
                    .accessibilityHint("Selects every podcast in the file, including hidden results")
            }
            if !review.selected.isEmpty {
                Button("Deselect All") { review.select(false, matchingOnly: false) }
                    .accessibilityHint("Deselects every podcast in the file, including hidden results")
            }
        } header: {
            Text("Entire file")
        }
        if review.filtered && !review.matches.isEmpty {
            Section {
                Button("Select Matching") { review.select(true, matchingOnly: true) }
                Button("Deselect Matching") { review.select(false, matchingOnly: true) }
            } header: {
                Text("Search results (\(review.matches.count))")
            }
        }
    }
}

private struct OPMLPreviewRow: View {
    let entry: OPMLDocument.Entry
    let followed: Bool
    let review: OPMLImportPreview

    var body: some View {
        let selected = review.selected.contains(entry.id)
        Button {
            review.toggle(entry)
        } label: {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .accessibilityHidden(true)
                VStack(alignment: .leading) {
                    Text(verbatim: entry.title)
                        .foregroundStyle(.primary)
                    if !entry.path.isEmpty {
                        Text(verbatim: entry.path.joined(separator: " › "))
                            .foregroundStyle(.secondary)
                            .font(.subheadline)
                    }
                    if followed { Text("Already followed").font(.subheadline) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityValue(selected ? Text("") : Text("Not selected"))
        .accessibilityHint("Toggles inclusion in this import")
    }
}
