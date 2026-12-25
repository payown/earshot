import SwiftUI

/// Settings home: a list of category rows, each opening a dedicated screen for
/// that group (the iOS Settings.app pattern). This replaced a single long
/// scrolling form of heading sections — one deep list is harder to scan and, for
/// VoiceOver, means many more stops to pass before reaching a given control.
/// Every row is a native `NavigationLink` + `Label` (icon + text, never icon
/// alone) with a hint describing what the screen contains.
struct SettingsScreen: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(SettingsStore.self) private var settings
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    @State private var showPaywall = false
    @State private var paywallMode: PaywallPresentationMode = .upgrade

    var body: some View {
        @Bindable var settings = settings
        Form {
            // Earshot Plus (#633, #632). "Upgrade to Earshot Plus" opens the
            // paywall sheet; entitled members instead get a thank-you and the
            // verified plan type. Restore remains directly reachable for both
            // states, but is visually secondary once access is active.
            Section {
                if entitlements.isEntitled {
                    EarshotPlusThankYouRow(product: entitlements.activeProduct)
                    if PaywallLogic.hasPlanChangeOffers(currentProduct: entitlements.activeProduct) {
                        Button("Change plan") {
                            paywallMode = .changePlan
                            showPaywall = true
                        }
                        .accessibilityHint("Shows available Earshot Plus upgrades")
                    }
                    RestorePurchasesRow(isSecondary: true)
                } else {
                    Button {
                        paywallMode = .upgrade
                        showPaywall = true
                    } label: {
                        Text("Upgrade to Earshot Plus")
                            .foregroundStyle(AppColor.primaryText)
                    }
                    .accessibilityHint("Unlimited podcast subscriptions, no free-tier cap")
                    RestorePurchasesRow()
                }
            } header: {
                Text("Earshot Plus").foregroundStyle(AppColor.primaryText)
            }
            if supportsMultipleWindows {
                Section("Windows") {
                    Button {
                        openWindow(id: "earshot-main")
                    } label: {
                        Label("Open another Earshot window", systemImage: "plus.rectangle.on.rectangle")
                    }
                    .keyboardShortcut("n", modifiers: .command)
                }
            }

            Section {
                NavigationLink {
                    PlaybackSettingsView()
                } label: {
                    Label("Playback", systemImage: "play.circle")
                }
                .accessibilityHint("Speed, skip intervals, volume boost, chapters, auto-advance, and queue grouping")

                NavigationLink {
                    InboxSettingsView()
                } label: {
                    Label("Inbox", systemImage: "tray")
                }
                .accessibilityHint("How many episodes seed the inbox, and opt-in podcasts")

                NavigationLink {
                    DownloadsSettingsView()
                } label: {
                    Label("Downloads", systemImage: "arrow.down.circle")
                }
                .accessibilityHint("Wi-Fi restriction and auto-download")

                NavigationLink {
                    WatchDownloadPickerView()
                } label: {
                    Label {
                        Text("Apple Watch Downloads")
                            .font(.body)
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "applewatch")
                    }
                    .dynamicTypeSize(dynamicTypeSize)
                }
                .accessibilityHint("Choose episodes to download directly on Apple Watch")

                NavigationLink {
                    PhoneWatchControlView()
                } label: {
                    Label {
                        Text("Apple Watch Playback")
                            .font(.body)
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "applewatch")
                    }
                    .dynamicTypeSize(dynamicTypeSize)
                }
                .accessibilityHint("Control audio playing on your Apple Watch")

                NavigationLink {
                    HistorySettingsView()
                } label: {
                    Label {
                        Text("History & Stats")
                            .font(.body)
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "clock")
                    }
                    .dynamicTypeSize(dynamicTypeSize)
                }
                .accessibilityHint("Listening stats and how long history is kept")
            } header: {
                Text("Listening").foregroundStyle(AppColor.primaryText)
            }
            Section {
                NavigationLink {
                    AccessibilitySettingsView()
                } label: {
                    Label("Accessibility", systemImage: "accessibility")
                }
                .accessibilityHint("Choose what VoiceOver speaks in episode and podcast lists")

                #if EARSHOT_NAVIGATION_PREVIEW
                NavigationPreviewSettings()
                #endif

                NavigationLink {
                    AppearanceSettingsView()
                } label: {
                    Label("Appearance", systemImage: "paintpalette")
                }
                .accessibilityHint("Theme, accent color, layout density, launch screen, and episode numbers")

                NavigationLink {
                    QuickActionsSettingsView()
                } label: {
                    Label("Quick Actions", systemImage: "bolt")
                }
                .accessibilityHint("Choose and reorder episode, podcast, Queue, player skip increments, and rewind or fast-forward actions")
            } header: {
                Text("Personalization").foregroundStyle(AppColor.primaryText)
            }
            Section {
                Toggle("Ask where to file newly followed podcasts",
                       isOn: $settings.askWhereToFileNewPodcasts)
                .accessibilityHint("When off, Follow leaves new podcasts unfiled so you can file several later")

                NavigationLink {
                    CloudSyncSettingsView()
                } label: {
                    Label("iCloud Sync", systemImage: "icloud")
                }
                .accessibilityHint("Sync status and what stays on this device")

                NavigationLink {
                    FeedRefreshSettingsView()
                } label: {
                    Label("Feed Refresh", systemImage: "arrow.triangle.2.circlepath")
                }
                .accessibilityHint("See when feeds were checked and the result of the latest refresh")

                NavigationLink {
                    ListeningPlacesSettingsView()
                } label: {
                    Label("Listening Places", systemImage: "folder.badge.gearshape")
                }
                .accessibilityHint("Share listening positions through a folder you already sync")

                NavigationLink {
                    DataSettingsView()
                } label: {
                    Label("Data", systemImage: "externaldrive")
                }
                .accessibilityHint("Podcast import and export, transcript export format, clear this device, or delete the synced library everywhere")
            } header: {
                Text("Library and sync").foregroundStyle(AppColor.primaryText)
            }
            Section("Help and privacy") {
                NavigationLink {
                    SystemSearchSettingsView()
                } label: {
                    Label("Siri and Search", systemImage: "magnifyingglass")
                }

                NavigationLink {
                    PrivacySettingsView()
                } label: {
                    Label("Privacy", systemImage: "hand.raised")
                }
                .accessibilityHint("What Earshot collects, and policy links")

                NavigationLink {
                    HelpSettingsView()
                } label: {
                    Label("Help & About", systemImage: "questionmark.circle")
                }
                .accessibilityHint("Send feedback, app version, credits, and license")
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Settings")
                    .font(.headline)
                    .dynamicTypeSize(dynamicTypeSize)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        // Earshot Plus paywall (#632), dismissible via its own explicit Close
        // button, never drag-only.
        .sheet(isPresented: $showPaywall) { PaywallView(mode: paywallMode) }
    }
}

/// One concise status element for an active Earshot Plus entitlement. The
/// verified product identity is presentation metadata from ``EntitlementStore``;
/// it does not participate in access control.
private struct EarshotPlusThankYouRow: View {
    let product: EarshotPlusProduct?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Label("You have Earshot Plus", systemImage: "checkmark.seal.fill")
                .font(.headline)
                .foregroundStyle(AppColor.accent)
            Text("Thank you for supporting accessible podcast listening!")
            Text("Plan: \(planName)")
                .font(.subheadline)
                .foregroundStyle(AppColor.secondaryText)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("You have Earshot Plus. Thank you for supporting accessible podcast listening! Plan: \(planName).")
    }

    private var planName: String {
        switch product {
        case .plusMonthly: "Monthly"
        case .plusYearly: "Yearly"
        case .plusLifetime: "Lifetime"
        case .tipSmall, .tipMedium, .tipLarge, nil: "Checking purchase details"
        }
    }
}

/// "Restore Purchases" action for Earshot Plus (#633). Re-syncs the current
/// Apple ID's transaction history against StoreKit — covers a reinstall, a
/// new device, or an entitlement that lapsed locally — and announces the
/// result to VoiceOver. Stateless: no entitlement status or upsell copy here,
/// that's #632's paywall.
struct RestorePurchasesRow: View {
    @Environment(EntitlementStore.self) private var entitlements
    @State private var isRestoring = false
    var isSecondary = false

    var body: some View {
        Button {
            restore()
        } label: {
            HStack {
                Text("Restore Purchases")
                    .font(isSecondary ? .footnote : .body)
                    .foregroundStyle(isSecondary ? AppColor.secondaryText : AppColor.primaryText)
                Spacer()
                if isRestoring {
                    ProgressView()
                }
            }
            .frame(minHeight: isSecondary ? Spacing.minTouchTarget : nil)
        }
        .disabled(isRestoring)
        // `.disabled` alone only adds the "dimmed" trait — VoiceOver users get
        // no spoken indication that a restore is actually in flight (the
        // ProgressView above has no accessibility presence of its own once
        // this Button's own accessibilityLabel flattens its children). Swap
        // the label text itself, matching the busy-state pattern already used
        // for AddFeedView's "Adding podcast" ProgressView.
        .accessibilityLabel(isRestoring ? "Restoring purchases" : "Restore Purchases")
        .accessibilityHint("Re-checks your Apple ID for past Earshot Plus purchases")
    }

    private func restore() {
        guard !isRestoring else { return }
        isRestoring = true
        Task {
            let outcome = await entitlements.restorePurchases()
            isRestoring = false
            announce(outcome)
        }
    }

    private func announce(_ outcome: EntitlementStore.RestoreOutcome) {
        switch outcome {
        case .restored:
            Announcer.announce("Earshot Plus restored.", assertive: true)
        case .noChange:
            Announcer.announce("No purchases to restore.", assertive: true)
        case .failed(let reason):
            AppLog.monetization.error("Restore Purchases failed: \(reason, privacy: .public)")
            Announcer.announce("Restore failed. Check your connection and try again.", assertive: true)
        }
    }
}
