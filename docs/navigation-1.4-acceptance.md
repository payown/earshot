# Navigation Preview • January 1.4 planning

Baseline 1.3.2 (374), released tree at `a7917dbc`. This is a local development plan. All seven GitHub issues were open on December 31. Keep the compilation gate and device-local opt-in. Verify the legacy five tabs with the preview off.

| Request | Implementation and evidence | Remaining acceptance |
| --- | --- | --- |
| [1130 • Bottom tabs](https://github.com/payown/earshot/issues/1130) | Manage Tabs supports horizontal moves, pin, unpin and restore. Library stays pinned and Navigate stays last. Personal Audio is available. Earlier simulator checks covered persistence and editor focus. | Direct native-tab movement remains open. On a phone swap pins, relaunch, test repeated edge moves, badges, Settings access and unchanged media. Favorites lacks a standalone route. |
| [1131 • Tab actions](https://github.com/payown/earshot/issues/1131) | Navigate rows expose actions. Earlier public native tab experiments did not reliably expose Search Podcasts to VoiceOver. | Verify actions on an unselected native tab while preserving selection, normal double-tap and focus. No bulk controls added. Require state, confirmation, cancellation and recovery checks before adding them. |
| [1132 • Discover and Now Playing](https://github.com/payown/earshot/issues/1132) | Discover stays pinned by default. Now Playing is optional and uses the existing player. Simulator checks covered pinning, moving during playback, unpinning, restore, empty state, transport, notes and the mini-player. | Verify physical VoiceOver adjustment and audio continuity. Check Discover Back and scrub separately. |
| [1133 • Navigate](https://github.com/payown/earshot/issues/1133) | Manage Navigate orders the list independently of pins. Settings opens both editors. This branch adds per-row ordering for Discover, Downloads and Settings. | Check actual rotor order after pin changes and relaunch. Download Settings opens preferences. Pause and Resume sharing a slot, retry and removal remain unimplemented. The optional pinned filter is deferred. |
| [1134 • Personal pins](https://github.com/payown/earshot/issues/1134) | Preview supports independent Library show, folder and episode links. Disk-backed tests exercise identity after reopen, rename, same-name replacement, duplicates, protected Library and unchanged Queue progress. | On device check Actions, full-bar replacement, reordering, missing targets and return focus across relaunch. |
| [1135 • Listening Places](https://github.com/payown/earshot/issues/1135) | The preview adds a local in-progress list from Listening Places settings. Whole-list and individual place pins reuse the editors. The device’s existing episode record supplies the name and saved position. | Confirm the in-progress interpretation. There is no named-location model. Check physical rotor and provider changes independently. |
| [1136 • Unexpected autoplay](https://github.com/payown/earshot/issues/1136) | Separate regression. The simulator spoke the same result before and after Follow and opened details both times without displaying a player. | With unrelated audio playing, open an unfollowed result, return, follow without refreshing and activate the same show. Confirm details open and the original audio continues. Keep open pending device evidence. |

## Listener check for action order

1. Enable Navigation Preview. Open Settings → Navigate Actions → Downloads. Move Manage Navigate above Download Settings.
2. Relaunch and use the Downloads row in Navigate. Compare the Actions rotor and long-press menu. Open Download Settings and return. Ordinary activation should still open Downloads.
3. Pin, move and unpin Downloads. Verify that its order survives and the Discover and Settings orders are unchanged. Restore Default Actions in Downloads and verify only that list resets.
4. Check rapid actions, focus and next swipe during refresh and playback. Repeat with VoiceOver off. Never infer physical rotor order from the accessibility tree alone.

See [earlier acceptance evidence](navigation-issue-checks.md) and [simulator setup](navigation-preview.md). The next native experiment needs direct action selection on a phone before considering any replacement for system tabs.

## Native tab action probe • December 31

On 1.4 development source at `3697c36e`, an isolated iOS 27.2 simulator build attached Search Podcasts using [UIAccessibilityCustomAction](https://developer.apple.com/documentation/uikit/uiaccessibilitycustomaction) on the public [UITabBarItem](https://developer.apple.com/documentation/uikit/uitabbaritem). The probe compared the item's action count with the public VoiceOver focused element. No private tab views were inspected or modified.

- With Library selected, Queue spoke its badge and position. Discover spoke “Discover Tab 4 of 5”. The item had one action. The focused object was different and exposed zero actions. A vertical swipe repeated the tab name and position. Double-tap opened Discover, and focusing it again spoke “selected Discover Tab 4 of 5”.
- As a control, the Discover row inside Navigate spoke “Discover Button Actions available”. The focused object exposed Manage Navigate and Search Podcasts.
- [XCUIVoiceOverService](https://developer.apple.com/documentation/xcuiautomation/xcuivoiceoverservice) supplies speech and focus movement. The simulator gesture alone cannot prove rotor selection or command execution. The probe did not establish a reliable direct action. Issue 1131 stays open.

Keep native tabs and the Navigate row shortcuts for now. A separate visible shortcut control would add a focus stop and still require moving off the tab. Replacing the bar would also require independently reproducing selected state, badges, gestures, keyboard behavior and layout. Before considering either, repeat on a phone with the Actions rotor selected and Library active. Require Search Podcasts to run from Discover, preserve ordinary activation and restore focus on cancellation.


## Optional Now Playing check

1. In Settings → Manage Tabs, unpin a destination other than Library. Pin Now Playing. With nothing loaded, expect “Nothing Playing”. With audio paused, expect Play and the saved position.
2. Open Show notes and return. Adjust Playback position and use Play, Pause and both skip buttons. Confirm focus stays on the control and the next flick reaches its neighbor.
3. While listening, move Now Playing in Manage Tabs. Return to the player. Confirm the same audio continues without a gap. Check the mini-player from Library.
4. Unpin Now Playing. Open it from Navigate, then close it. Restore Default Tabs. Expect Inbox, Queue, Library, Discover and Navigate.

On the iOS 27.2 simulator a synthetic three-minute silent episode advanced from 30 to 42 seconds across a tab reorder. The pause point survived leaving and returning. In a separate run a touch seek to 90 seconds was read back by VoiceOver as adjustable. VoiceOver activation announced Playing and Paused. The next and previous stops were Skip forward and Play. These checks do not establish physical rotor behavior, a VoiceOver adjustment gesture or audible continuity.

## Personal shortcut evidence

The iOS 27.2 simulator used disposable stores and the navigation preview configuration. The Library, Listening Places and Discover commits are `ddcab23b`, `a5985e9e` and `1aa2356f`.

- The disk-backed test reopened the same store, renamed a folder, replaced it with a different same-name folder and checked removal without losing queued progress. A second test added 835 episodes with the same title and rejected a record from another store.
- Initially a managed SwiftData identifier and its decoded equivalent compared equal with different hashes in four launches. The shortcut now hashes the canonical encoded key. All 16 navigation tests passed on each of four fresh test-host launches.
- The Library menu replaced Discover with a show. Its episode details added a Navigate shortcut. VoiceOver spoke “River Episode 1, Sample Stories Button Actions available”. Double-tap opened the details. Removing both shortcuts left the show in Library.
- Settings → Listening Places added the local list. VoiceOver spoke the episode, show, remaining time and available actions. Pinning the row opened details with a Play button. Unpinning left the place in the list. Removing the list and restoring the tabs returned the expected order.
- In Discover the simulator spoke “Preview paging show” and then “Preview paging show Following” after the separate Follow control was tapped. Activating the same result opened the show each time. No mini-player appeared. This case began idle.

These are simulator checks. Verify rotor selection, quick return gestures, active audio, physical relaunch, and the behavior after another device changes a position independently. The local list does not inspect a provider or request a sync. None of these checks establishes direct actions on native tabs.

### Regression scope

- Preview configuration at the combined code revision passed 379 selected XCTest unit cases and 12 UI tests. The Places suite passed with its scale case disabled by default. Checks included Queue selection during held refresh, single episode focus stops, Discover return and next flick, action order, optional Now Playing, mini-player and restoring the legacy layout. The folder menu was visible while XCTest waited twice for missing animation-complete notifications. The case passed, but its duration does not establish physical responsiveness.
- Standard configuration passed 14 rotor tests, two UI checks for Queue and Discover Follow, and 28 Places tests with the scale case enabled. The synthetic store contained 242,169 episodes. A local write took 0.53 seconds during refresh. The final counts remained 835 Queue items and 666 followed shows. This measured the service, not the preview list or a live folder provider.
