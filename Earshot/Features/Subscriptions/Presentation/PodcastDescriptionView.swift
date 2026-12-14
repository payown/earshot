import SwiftUI

/// Value-owned sheet state for opening a podcast's full description from a row
/// action. Keeping only strings avoids retaining a SwiftData model while the
/// sheet is presented and lets subscribed and directory podcasts share the view.
struct PodcastDescriptionPresentation: Identifiable {
    let id = UUID()
    let title: String
    let descriptionHTML: String

    init?(title: String, descriptionHTML: String?) {
        guard let descriptionHTML,
              !descriptionHTML.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        self.title = title
        self.descriptionHTML = descriptionHTML
    }
}

/// A bounded-description row's "Read full description" destination. Paragraphs
/// remain separate accessibility elements so VoiceOver users can move through a
/// long description without listening to one uninterruptible announcement.
struct PodcastDescriptionView: View {
    private let title: String
    private let sourceParagraphs: [String]

    init(presentation: PodcastDescriptionPresentation) {
        title = presentation.title
        sourceParagraphs = EpisodeSummary.paragraphs(presentation.descriptionHTML)
    }

    // Show detail has already stripped markup and decoded entities.
    init(title: String, plainText: String) {
        self.title = title
        sourceParagraphs = [plainText]
    }

    @Environment(\.dismiss) private var dismiss

    private struct Paragraph: Identifiable {
        let id: String
        let text: String
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.md) {
                    Text(title)
                        .font(.title2)
                        .accessibilityAddTraits(.isHeader)

                    ForEach(paragraphs) { paragraph in
                        Text(paragraph.text)
                            .font(.body)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                }
                .padding()
            }
            .navigationTitle("Podcast Description")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                        .accessibilityHint("Closes the podcast description")
                }
            }
        }
    }

    private var paragraphs: [Paragraph] {
        let visible = sourceParagraphs.isEmpty
            ? ["No description is available for this podcast."]
            : sourceParagraphs
        // The presentation is immutable for the sheet's lifetime. Combining the
        // fixed position with text gives duplicate paragraphs distinct, stable
        // identities without relying on ForEach indices or mutable model fields.
        return visible.enumerated().map { index, text in
            Paragraph(id: "\(index):\(text)", text: text)
        }
    }
}

/// A description taller than the viewport can strand VoiceOver on the list's
/// scroll indicator. Keep the full spoken text in one stop and give the
/// unabridged visual text its own scroll view at accessibility sizes.
struct ShowDetailDescription: View {
    let title: String
    let text: String

    @Environment(\.dynamicTypeSize) private var size
    @State private var showingDescription = false
    @AccessibilityFocusState(for: .voiceOver) private var readButtonFocused: Bool

    static func needsPreview(_ text: String, at size: DynamicTypeSize) -> Bool {
        size.isAccessibilitySize && !text.dropFirst(80).isEmpty
    }

    var body: some View {
        if Self.needsPreview(text, at: size) {
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Text(text)
                    .font(.body)
                    .lineLimit(3)
                    .accessibilityLabel(Text(verbatim: text))
                Button("Read full description") { showingDescription = true }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.tint)
                    .accessibilityFocused($readButtonFocused)
            }
            .sheet(isPresented: $showingDescription, onDismiss: {
                readButtonFocused = true
            }) {
                PodcastDescriptionView(title: title, plainText: text)
            }
        } else {
            Text(text).font(.body)
        }
    }
}
