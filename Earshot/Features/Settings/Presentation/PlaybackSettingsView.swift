import SwiftUI

/// Settings → Playback: speed, skip intervals, audio processing, chapter navigation
/// buttons, auto-advance, and queue grouping. Extracted from the former single
/// Settings form so each category has its own dedicated screen. Native controls
/// (`Toggle`, `AdjustableOptionPicker`) stay VoiceOver- and Dynamic-Type-friendly.
struct PlaybackSettingsView: View {
    @Environment(SettingsStore.self) private var settings

    private static let skipIntervals = [10, 15, 30, 45, 60]
    private static let resumeRewindIntervals = [0, 5, 10, 15, 30, 60]

    // Ordered ascending so a VoiceOver flick up means "more" (faster / longer).
    private var speedAdjustableOptions: [AdjustableOptionPicker<Double>.Option] {
        PlaybackLogic.speedMenuValues.map {
            .init(value: $0, title: String(format: "%g×", $0), spoken: PlaybackLogic.spokenRate($0))
        }
    }

    private var skipAdjustableOptions: [AdjustableOptionPicker<Int>.Option] {
        Self.skipIntervals.map { .init(value: $0, title: "\($0)s", spoken: "\($0) seconds") }
    }

    private var resumeRewindOptions: [AdjustableOptionPicker<Int>.Option] {
        Self.resumeRewindIntervals.map { seconds in
            seconds == 0
                ? .init(value: 0, title: "Saved position", spoken: "Saved position")
                : .init(value: seconds, title: "\(seconds)s earlier", spoken: "\(seconds) seconds earlier")
        }
    }

    private var positionStepOptions: [AdjustableOptionPicker<PlaybackPositionStep>.Option] {
        PlaybackPositionStep.allCases.map { .init(value: $0, title: $0.title, spoken: $0.title) }
    }

    private var volumeBoostOptions: [AdjustableOptionPicker<VolumeBoostLevel>.Option] {
        VolumeBoostLevel.allCases.map {
            .init(value: $0, title: $0.title, spoken: $0.spokenValue)
        }
    }

    private var compressionOptions: [AdjustableOptionPicker<DynamicRangeCompressionLevel>.Option] {
        DynamicRangeCompressionLevel.allCases.map {
            .init(value: $0, title: $0.title, spoken: $0.title.lowercased())
        }
    }

    private var equalizerOptions: [AdjustableOptionPicker<EqualizerBandGain>.Option] {
        EqualizerBandGain.allCases.map {
            .init(value: $0, title: $0.title, spoken: $0.spokenValue)
        }
    }

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                // VoiceOver: flick up/down to change. The visual menu still opens
                // on tap for sighted/low-vision users. Off-grid stored speeds
                // (set via the in-player precise stepper) display as the nearest
                // curated value and only snap to grid when actually adjusted.
                AdjustableOptionPicker(
                    "Playback speed",
                    options: speedAdjustableOptions,
                    selection: Binding(
                        get: { PlaybackLogic.nearestMenuSpeed(settings.globalSpeed) },
                        set: { settings.globalSpeed = $0 }
                    ),
                    hint: "Flick up for faster, down for slower"
                )
                AdjustableOptionPicker(
                    "Skip forward",
                    options: skipAdjustableOptions,
                    selection: $settings.skipForwardSeconds,
                    hint: "Flick up for a longer skip, down for shorter"
                )
                AdjustableOptionPicker(
                    "Skip back",
                    options: skipAdjustableOptions,
                    selection: $settings.skipBackSeconds,
                    hint: "Flick up for a longer skip, down for shorter"
                )
                AdjustableOptionPicker(
                    "Volume boost",
                    options: volumeBoostOptions,
                    selection: $settings.volumeBoost,
                    hint: "Flick up for more boost, down for less or off"
                )
                Toggle("Trim silence", isOn: $settings.skipSilenceEnabled)

                // The footer below explains this toggle; a matching hint would make
                // VoiceOver read the same sentence twice (#515).
                Toggle("Chapter navigation buttons", isOn: $settings.chapterNavButtonsVisible)
            } footer: {
                // No section header: the "Playback" navigation title already names
                // the screen, so a matching header would be a redundant VoiceOver
                // heading stop. The distinct Auto-advance and Queue sections keep
                // their headers.
                Text("Shows Previous and Next chapter buttons beside the chapter name. For episodes with chapters, you can also focus Episode artwork in Now Playing and use the VoiceOver Actions rotor to choose Previous chapter or Next chapter, even when the buttons are hidden.")
            }

            Section {
                AdjustableOptionPicker(
                    "Resume from",
                    options: resumeRewindOptions,
                    selection: $settings.resumeRewindSeconds,
                    hint: "Flick up to rewind farther from a saved place, down to rewind less"
                )
            } footer: {
                Text("A saved podcast episode starts at its saved place or the chosen number of seconds earlier. The offset alone does not change the saved place. Skip back remains a separate control.")
            }

            Section {
                AdjustableOptionPicker(
                    "Playback position adjustment",
                    options: positionStepOptions,
                    selection: $settings.playbackPositionStep,
                    hint: "Flick up or down to choose an adjustment interval"
                )
            } footer: {
                Text("Controls how far VoiceOver moves playback position with each flick. Automatic adjusts the interval to the episode length. Skip buttons use their own settings.")
            }

            Section {
                AdjustableOptionPicker(
                    "Dynamic-range compression",
                    options: compressionOptions,
                    selection: $settings.compressionLevel,
                    hint: "Flick up for stronger compression, down for less or off"
                )
            } header: {
                Text("Compression")
            } footer: {
                Text("Narrows the difference between quiet and loud audio. Light, Balanced, and Strong include modest makeup gain. Volume boost remains a separate control.")
            }

            Section {
                Toggle("Enable equalizer", isOn: $settings.equalizerEnabled)
                if settings.equalizerEnabled {
                    AdjustableOptionPicker(
                        "Bass",
                        options: equalizerOptions,
                        selection: $settings.equalizerBass,
                        hint: "Flick up to increase low frequencies, down to decrease"
                    )
                    AdjustableOptionPicker(
                        "Speech",
                        options: equalizerOptions,
                        selection: $settings.equalizerSpeech,
                        hint: "Flick up to increase middle frequencies, down to decrease"
                    )
                    AdjustableOptionPicker(
                        "Treble",
                        options: equalizerOptions,
                        selection: $settings.equalizerTreble,
                        hint: "Flick up to increase high frequencies, down to decrease"
                    )
                }
            } header: {
                Text("Equalizer")
            } footer: {
                Text("Each band ranges from minus 6 to plus 6 decibels; 0 is neutral. Audio processing may be unavailable for some streams, including live HLS playback.")
            }

            Section {
                // Tightest-to-widest reading order: "after episode" nests inside
                // "after group", so episode comes first and focus order matches
                // the boundary nesting.
                Toggle("Continue after episode ends", isOn: $settings.continueAfterEpisode)
                Toggle("Continue after group ends", isOn: $settings.continueAfterGroupEnds)
            } header: {
                Text("Auto-advance")
            } footer: {
                // One footer explains the nesting for both toggles. Per-toggle
                // accessibilityHints would make VoiceOver read the same sentence
                // twice (matches the Inbox/Privacy sections' approach).
                Text("When both are on, playback moves to the next episode automatically. Turn off \"after episode ends\" to stop after each episode, or \"after group ends\" to stop when a podcast's episodes run out.")
            }

            Section {
                Toggle("Wrap Queue to remaining episodes", isOn: $settings.wrapQueue)
            } footer: {
                Text("After the last queued episode finishes, continue from the first remaining unplayed episode. Completed episodes are not added back. Auto-advance settings, sleep timers, and Stop after this episode still apply. Previous and Next in Queue do not wrap.")
            }

            Section {
                Toggle("Open the player when you play an episode", isOn: $settings.openPlayerOnPlay)
            } footer: {
                Text("When on, playing an episode opens the full player screen. When off, it plays in the background — tap the mini player to open it.")
            }

            Section {
                Toggle(
                    "Dismiss the player when playback ends",
                    isOn: $settings.dismissPlayerWhenPlaybackEnds
                )
            } footer: {
                Text("Closes the full player after an episode finishes and playback stops. The player stays open when the next queued episode starts.")
            }

            Section {
                Toggle("Keep finished episodes in Queue", isOn: $settings.keepFinishedEpisodesInQueue)
            } footer: {
                Text("On: a queued episode stays in Queue when playback finishes or you mark it played. Off: either action removes its Queue entry. Mark as played and next in Queue still advances and removes it. Automatic playback skips played episodes; choose Play to listen again. Download deletion follows your Downloads settings.")
            }

            Section("Queue") {
                Picker("Group queue", selection: $settings.queueGrouping) {
                    ForEach(QueueGrouping.allCases) { mode in
                        Text(mode.optionLabel).tag(mode)
                    }
                }
            }
        }
        .navigationTitle("Playback")
    }
}
