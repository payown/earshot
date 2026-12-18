import SwiftUI
import UIKit

/// Pure formatting for the Inbox tab badge. Kept separate from the UIKit bridge
/// so the visible string has one source of truth and can be unit-tested without a
/// tab bar (mirrors the project's logic-test convention).
enum TabBadgeFormat {
    /// The visible badge string (the red bubble). `nil` clears the bubble.
    static func badgeText(_ count: Int) -> String? {
        count > 0 ? "\(count)" : nil
    }
}

/// Sets the Inbox tab's unread count as a native `UITabBarItem.badgeValue` (the
/// red bubble) and suppresses the badge's duplicate VoiceOver announcement.
///
/// Why this exists: on iOS 26/27 a tab badge — whether from SwiftUI's `.badge`
/// or UIKit's `badgeValue` — is rendered as `BadgeContainerView` ->
/// `_UIBarBadgeView` -> `UILabel`, and that inner `UILabel` has
/// `isAccessibilityElement == true`. So VoiceOver stops on a standalone "163"
/// element *in addition to* the tab button, which already announces
/// "Inbox, 163 items". The duplicate is what users heard when flicking from the
/// Inbox tab toward Queue. We can't suppress it from SwiftUI because the badge
/// lives in UIKit's private tab-bar hierarchy, so we reach in and mark the badge
/// subtree `accessibilityElementsHidden` (the bubble stays visible). The tab
/// button keeps UIKit's native "Inbox, N items" announcement — attempts to
/// override it to "N new episodes" don't stick (UIKit re-derives the value on a
/// later layout pass), so we leave the reliable native string.
///
/// The view itself renders nothing; it only needs to be in the hierarchy so its
/// `updateUIView` runs whenever `count` changes. Each connected Earshot window
/// has its own native tab bar, so a badge update applies to all of them.
struct TabBarBadgeApplier: UIViewRepresentable {
    /// The count belongs to a destination, even if the user moves or unpins it.
    let tab: RootTab
    /// Count to show. Zero or negative clears the badge entirely.
    let count: Int

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isHidden = true
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        Self.apply(tab: tab, count: count)
    }

    static func apply(tab: RootTab, count: Int) {
        #if EARSHOT_NAVIGATION_PREVIEW
        latest[tab] = count
        if UserDefaults.standard.bool(forKey: PreviewOrder.enabledKey) {
            refreshPositions()
            return
        }
        #endif
        if tab == .inbox { apply(tabIndex: 0, count: count) }
        if tab == .queue { apply(tabIndex: 1, count: count) }
    }

    #if EARSHOT_NAVIGATION_PREVIEW
    private static var latest: [RootTab: Int] = [:]

    static func refreshPositions() {
        let defaults = UserDefaults.standard
        let tabs: [PreviewTab] = defaults.bool(forKey: PreviewOrder.enabledKey)
            ? PreviewOrder(defaults.string(forKey: PreviewOrder.orderKey) ?? "").tabs
            : [.inbox, .queue, .library, .downloads, .settings]
        // Queue a complete snapshot in one run loop, including zeros for
        // previously badged positions. All windows share this device's pins.
        for (index, tab) in tabs.enumerated() {
            let count = switch tab {
            case .inbox: latest[.inbox] ?? 0
            case .queue: latest[.queue] ?? 0
            default: 0
            }
            apply(tabIndex: index, count: count)
        }
    }
    #endif

    private static var pendingCounts: [Int: Int] = [:]
    private static var flushScheduled = false
    private static var settledSuppression: DispatchWorkItem?

    /// Sets (or clears) the native badge on the tab at `tabIndex`, then hides the
    /// badge subtree from accessibility. Deferred one runloop so the tab bar
    /// exists on first launch. Shared by `updateUIView` and the selection-change
    /// re-assert in RootView.
    static func apply(tabIndex: Int, count: Int) {
        pendingCounts[tabIndex] = count
        guard !flushScheduled else { return }
        flushScheduled = true
        DispatchQueue.main.async {
            flushScheduled = false
            let counts = pendingCounts
            pendingCounts.removeAll(keepingCapacity: true)
            let tabBars = findTabBars()
            for tabBar in tabBars {
                guard let items = tabBar.items else { continue }
                for (index, count) in counts where items.indices.contains(index) {
                    let value = TabBadgeFormat.badgeText(count)
                    if items[index].badgeValue != value { items[index].badgeValue = value }
                }
                // UIKit may have recreated a badge during a tab selection.
                tabBar.layoutIfNeeded()
                hideBadgeAccessibility(in: tabBar)
            }
            settledSuppression?.cancel()
            let suppression = DispatchWorkItem {
                for tabBar in tabBars { hideBadgeAccessibility(in: tabBar) }
            }
            settledSuppression = suppression
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: suppression)
        }
    }

    /// Recursively marks any tab-bar badge subtree (`BadgeContainerView` /
    /// `_UIBarBadgeView` and descendants) hidden from assistive tech, so the
    /// standalone count element disappears while the red bubble stays visible.
    /// Matched by private class-name substring, so it fails safe: if Apple
    /// renames the views, nothing is hidden and we're back to the (non-crashing)
    /// duplicate, never a broken tab bar.
    private static func hideBadgeAccessibility(in root: UIView) {
        if String(describing: type(of: root)).contains("Badge") {
            // Reassigning these properties can invalidate the accessibility
            // hierarchy even when UIKit's badge subtree is already correct.
            // Still visit every pass so newly created/reset badges are repaired.
            if !root.accessibilityElementsHidden {
                root.accessibilityElementsHidden = true
            }
            setIsAccessibilityElementFalse(in: root)
            return
        }
        for sub in root.subviews { hideBadgeAccessibility(in: sub) }
    }

    private static func setIsAccessibilityElementFalse(in view: UIView) {
        if view.isAccessibilityElement {
            view.isAccessibilityElement = false
        }
        for sub in view.subviews { setIsAccessibilityElementFalse(in: sub) }
    }

    /// Locates the native tab bar in each scene. The counts come from the same
    /// shared store, while UIKit owns separate badge views per window.
    private static func findTabBars() -> [UITabBar] {
        var bars: [UITabBar] = []
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                if let root = window.rootViewController,
                   let bar = tabBar(in: root) {
                    bars.append(bar)
                }
            }
        }
        return bars
    }

    private static func tabBar(in controller: UIViewController) -> UITabBar? {
        if let tbc = controller as? UITabBarController { return tbc.tabBar }
        for child in controller.children {
            if let found = tabBar(in: child) { return found }
        }
        if let presented = controller.presentedViewController {
            return tabBar(in: presented)
        }
        return nil
    }
}
