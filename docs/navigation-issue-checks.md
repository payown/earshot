# Navigation Preview 353 acceptance checks

The issue numbers below refer to payown/earshot. “Tested” means a synthetic simulator or unit check. “Phone pending” means the implementation is present and the physical workflow remains to be checked. Local lab build numbers are independent of TestFlight.

## [1130 — Bottom tabs](https://github.com/payown/earshot/issues/1130)

- Tested. Move Queue before Inbox, move again without finding the same button, move in both directions, and return focus to the moved tab when a direction disappears. Move Left and Move Right correspond to horizontal tab order. The editor can be reached through Settings or Navigate. No drag required.
- Tested. Four pins plus Navigate avoid More. Library can move but stays pinned for existing routes. Unpin, access the hidden Queue, relaunch with saved order, restore defaults and return to the legacy layout. Settings stays reachable.
- Phone pending. Activate named row actions with the rotor, especially rapid repeats at an edge. Check the cursor and actual next action. Swap an optional pin for Personal Audio and back with test downloads, subscriptions and Queue populated. Only order preferences are changed by the editor.
- Deferred. Directly dragging or moving from a native tab button. The system proxies did not reliably expose custom actions. Favorites has no matching standalone screen.

## [1131 — Quick actions](https://github.com/payown/earshot/issues/1131)

- Tested. Normal double-tap on Discover and Navigate and separate visible entry points. The app-owned Navigate list keys its actions by destination, independent of pinning.
- Phone pending. Listen for selected state, try the Discover row's Search Podcasts action or the Settings row's Manage Tabs action, then Manage Navigate. Check gestures with downloads running, empty lists and reordered destinations. These actions navigate and should land on their destination. Returning should preserve the original screen.
- Deferred. Native-tab actions while a different tab remains selected. The experimental Search Podcasts action did not appear reliably on the native tab. Navigate itself stays fixed and cannot infer which other tab to move. No replacement tab bar or parallel long-press menu.
- Deferred. Downloads pause, resume, retry or removal, Queue playback or clearing, Inbox queue changes or clearing, Library refresh, recent folders and followed-show search, download preferences, imports and Favorites commands. These require separate state, error, cancellation or playback checks. No bulk command, confirmation, Undo or deletion path was introduced.

## [1132 — Discover and player](https://github.com/payown/earshot/issues/1132)

- Tested. Discover is a movable default tab. Existing browse, show details, paginated category return, RSS entry and cancel, query retention across Back and temporary tabs. The search shortcut uses the same Discover screen inside Navigate and leaves a separate open Discover stack alone.
- Phone pending. Speech when results arrive and following succeeds, focus on the exact returning result, keyboard and interrupt behavior. Complete a public feed add only if desired.
- Deferred. Optional Now Playing tab, empty state, notes, seek, skip and tab actions. A second player surface was outside this approval. The existing player and mini-player remain in use.

## [1133 — Navigate](https://github.com/payown/earshot/issues/1133)

- Tested. Inbox, Queue, Library, Discover, Downloads, Settings and Personal Audio are reachable without changing pin choices. Navigate order is separate, includes every supported destination once and survives relaunch. Move Up and Move Down are in Manage Navigate.
- Physical regression on wireless 355. In Navigate → Manage Navigate, put Inbox, Library and Queue first in that order. With Edit off, use the Inbox Actions rotor → Move Down. The iPhone said Inbox 2, then a right flick went to Library 1. Keep this open until verified on the phone.
- Acceptance. Expect focus on Inbox 2 with one position update. Flick right, left, left, right. Expect Queue 3, Inbox 2, Library 1, Inbox 2. Match actual speech, focus, geometry and saved order. Repeat after a middle move up, down, immediate reversal and consecutive moves without refocusing. At the edges offer only valid moves. Reopen and relaunch, check the Navigate list too, then verify independent tab order and restore. Check Edit buttons, keyboard and touch drag separately.
- Local 356 retest candidate. In the ordinary Manage Navigate list, each position and the Restore control now supply explicit VoiceOver sort priorities. Row identity, move logic, announcements, the Edit controls and Manage Tabs behavior are unchanged. The physical cause remains unconfirmed.
- Evidence. On the iOS 27.2 simulator, both the 355 source and candidate returned Queue 3 → Inbox 2 → Library 1 → Inbox 2 on the immediate check. The iOS 27.0 baseline returned those same neighbors but the service still reported Inbox 1 for the initial position in one run. The candidate spoke Inbox 2. On 27.2 the candidate also spoke Inbox 2 → 3 → 2 → 3 → 2 on consecutive actions without refocusing. Four final samples showed the same Inbox accessibility object, with Library above and Queue below. This does not prove a hardware fix.
- Reuse NavigationPreviewUITests/testDestinationImmediateTraversal, testDestinationRotorTraversal and testDestinationReversalTraversal. The seeded Debug simulator invokes the focused row’s actual named action handler and reads VoiceOver utterances. The service cannot choose the rotor gesture. Startup errors without speech are harness failures. The ordinary keyboard probe did not establish keyboard focus. Full Keyboard Access, spoken interruptions and the original gesture need an iPhone.
#### Two different destinations in one Manage Navigate session

- Physical report on 356. With Edit off start at Inbox 1, Library 2, Queue 3. On Queue use Actions → Move Up. From Queue 2 flick right, left, left to Library 3, Queue 2, Inbox 1. On Inbox use Move Down. On the iPhone the numbers changed but swiping intermittently left Inbox before Queue. Do not close the sheet or refocus between actions.
- Acceptance. Expect Inbox 2, then immediately right, left, left, right, right to Library 3, Inbox 2, Queue 1, Inbox 2, Library 3. The visual order, accessible children and saved order must all be Queue, Inbox, Library. From Inbox 2 move up, flick right to Queue 2, move it down and immediately go left, left, right, right to Library 2, Inbox 1, Library 2, Queue 3. Repeat with speech running, relaunch and check the order. Confirm no duplicated positions, legal edge actions, independent tab layout and uninterrupted playback.
- Investigation. The 356 source passed the forward sequence once with simulator speech. A correct saved order did not guarantee traversal in experiments. Fixed SwiftUI positions left focus on the old slot. Replacing the reading group lost focus. A deferred UIKit update showed Queue 3 in focus snapshots while speech still returned Queue 2 and the next swipe reached Library 2.
- Local 357 experiment. Outside Edit, one vertical stack keeps labels keyed by destination. The move handler synchronously applies the committed order to the arranged views and explicit accessibility children, lays out, and sends one layout change for the moved label. No manual position announcement or timed focus retry. Edit still uses the SwiftUI buttons and drag path. Both share the same order validation and device-local destination preference. Manage Tabs retains its own controls and preference.
- Regression checks. Run NavigationPreviewUITests/testTwoDestinationActions and testReverseDestinationActions with NavigationPreview.xcconfig. A seeded Debug simulator registers a local test notification only in this editor. After each incoming swipe returns speech, the driver invokes the named action on the actual VoiceOver-focused element. Read the PAIR utterances and compare the row frames and order after relaunch. The simulator service cannot select a rotor item via the physical gesture. Michael confirmed the two-move reading order on iPhone 357. Repeat on each new candidate. This acceptance excludes drag and Full Keyboard Access.

- Phone pending. Check focus after Back from hidden Settings and Discover. Verify spoken position, row actions and ends of the vertical order.
- Deferred. Optional pinned filter and customization of action order. All destinations stay visible. A Downloads action order and substitution of Pause for Resume depend on the corresponding commands.

## [1134 — Personal shortcuts](https://github.com/payown/earshot/issues/1134)

With Navigation Preview enabled, use the Library show or Folders row menu or VoiceOver actions. Episode details offer Shortcuts. Add to Navigate and Pin to Tab Bar are independent. When full, choose which optional tab to replace, add to Navigate instead or cancel. Library cannot be replaced. Manage Tabs and Manage Navigate reorder their own lists. Restoring the Navigate order keeps personal entries after the built-ins. Restoring default tabs clears custom tab pins.

Check a renamed folder, duplicate titles, a removed item and a relaunch. The device-local SwiftData store and record identify each destination. A removed record, an unfollowed show or a store change can leave an unavailable shortcut. Open it to remove the link. There is no lookup by title and no follow, playback or Queue operation in pinning.

## [1135 — Listening Places](https://github.com/payown/earshot/issues/1135)

The current app stores playback positions and has no named-place directory. The preview interprets a place as a followed episode in progress on this device. In Settings → Listening Places, open In-progress episodes or use Add to Navigate or Pin to Tab Bar for the whole list. On an individual row use the menu or VoiceOver actions. Its shortcut opens details with the current saved position. Completing the episode or clearing its position makes the place unavailable. An ordinary episode shortcut remains independent. Check that removing a shortcut leaves the position and sharing controls unchanged. Confirm this interpretation with the requester before treating #1135 as accepted.

## [1136 — Following and playback](https://github.com/payown/earshot/issues/1136)

Track separately. The earlier lab simulation did not reproduce autoplay. The phone check must start with an unrelated episode playing. Open the unfollowed search result, go Back and follow without leaving search. Touch-explore that result and double-tap again. Only explicit Play should replace the episode. No speculative playback change was made.

## How the checks were run

The isolated Debug build uses the same three changed app files as local commit d27f77d9, with the phone-only sandbox and signing configuration from lab 352. Xcode 27.2, iOS 27.2 iPhone simulator and synthetic libraries. Build 353 is a local lab number only.

The earlier editor cleared focus after every edit. Its delayed task could only target a tab label and never targeted a surviving button. In the updated editor the target is the destination plus direction, with the position label taking over at an edge. No application timer drives focus. An opt-in Debug test probe samples the VoiceOver object, role and label at the edit and about 100, 500 and 1600 milliseconds later. It is inactive during normal use. The service can report the outgoing control during the transition. Test rapid moves on the phone. The native action selector is not exposed by XCUIVoiceOverService. The row spoke “Actions available” but simulated swipes did not verify the individual commands.

The iOS 27.1 Duo needed sidebar selectors. Its four horizontal moves passed before a separate failure to locate Done after restoring defaults. A vertical test confirmed moving Queue to first place, the new spoken position, settled focus and Done. Repeat full restore on Duo. No iOS 27.3 simulator was available.

The separate instrumented 1136 scenarios used local audio and a synthetic directory and feed. There were 552 increasing, same-episode player samples with simulator VoiceOver and 299 with ordinary touch before explicit Play. Follow was a separate touch activation. Service startup initially timed out. Only runs with actual speech and a confirmed change after explicit Play were counted for the spoken scenario. These samples do not rule out subsecond audio gaps. The tester’s report remains open.

## December 18 staged work after wireless 353

The installed baseline remains 353. The following work is local.

1. Clean up both editors. Keep directional VoiceOver Actions on the position row in the ordinary view. Use Edit for a drag handle and named buttons that also support keyboard activation. Test moving one slot, jumping several slots, edge fallback, independent Restore commands and saved order. Verify no playback or navigation change.
2. Track direct reorder on the bottom tab separately under #1130. Track additional actions on an unselected bottom tab separately under #1131. First try Search Podcasts on Discover. A successful Navigate shortcut does not satisfy either tab requirement. Keep any replacement controls behind the preview gate until physical VoiceOver confirms names, badges, selected state, default activation, swipe order, focus and announcements after actions and moves.
3. Add customizable action order under #1133 only after the action surfaces work. Keep this order independent of the Navigate list and pinned tabs.
4. Try an optional Now Playing pin first, preserving the mini-player and never starting playback. Follow with Favorites and Listening Places once stable destinations exist, then a chosen show or folder, later a single place or episode. Keep Navigate fixed and the default bar uncluttered. Do not add bulk commands as part of this work.

### Actual bottom-tab experiment

On a disposable 27.2 simulator, a local prototype assigned a public UIAccessibilityCustomAction to the native Discover UITabBarItem. The app logged “Native action installed Search Podcasts” before the VoiceOver test. With Library selected, touching Discover produced “Tab Bar Discover Tab 4 of 5”. Double-tap opened the existing search field. A second focus produced “selected Discover Tab 4 of 5”. Neither utterance advertised actions. The app-owned position row in the same environment did speak “Actions available”. The service cannot enumerate or choose the rotor commands, so lack of an announcement does not prove the action is impossible on every device.

The prototype was removed. A command attached to the item alone is insufficient evidence of working #1131. Direct #1130 movement on the physical tab remains open as well. Avoid reaching into private UIKit tab views. The next experiment should compare physical VoiceOver on a gated native prototype against 353 before considering custom tab controls. Preserve default selection and validate badges, focus, traversal and activation separately. No changes to #1136 playback behavior.

### Local editor verification

Run NavigationPreviewTests and NavigationPreviewUITests with config/NavigationPreview.xcconfig on a disposable iOS 27.2 simulator. Use the ordinary Settings or Navigate entry point. Only use synthetic screenshot fixtures. Overriding the order with a launch argument can mask an in-session change. The drag test restores orders through the controls instead, then checks both persisted values through the UI after relaunch.

The December 18 drag case moved Inbox over Queue in both editors, dismissed each editor, checked Navigate selection, checked for unintended mini-player loading, verified badges and order, relaunched and restored each layout independently. Unit coverage compares all source and destination pairs with one-slot moves. The narrator checks distinguish the name of the moved destination, its updated spoken position and the actual focused element over time. Repeated polls can read the same current speech. They cannot count audible interruptions or prove a single audible announcement.

On a future phone candidate, try the following in priority order.

1. Use Navigate → Manage Tabs with Edit off. From Inbox use the Actions rotor to move right twice and left twice. Expect one position per move, no left action at the first position and focus on Inbox. Repeat with Move Up and Move Down in Manage Navigate.
2. Turn Edit on. Repeat using the same visible button without finding it again. At an edge expect the position row. Repeat using Full Keyboard Access and with fewer pins. Try a drag several places. Check swipe order, badges, large text, no accidental activation and uninterrupted unrelated audio.
3. Relaunch. Restore one order, check the other and then restore it. Check Discover search and returning to the same show. Recheck #1136 with the same search result before and after Follow. Only explicit Play should replace audio.

Final local simulator results on 27.2 include nine passing navigation UI tests across uiFinal, focusFinal and vertical under /private/tmp/EarshotDec18. Both editor axes passed repeated visible-button moves with spoken positions and sampled element identity. Native tab selection and the separate Navigate search shortcut passed. The drag test started without active audio. Real rotor execution, hardware keyboard interaction, ongoing audio during drag and human speech timing remain physical checks.

### Manage Tabs after wireless 354 • local only

Michael confirmed on the iPhone that moving with the Actions rotor worked in Manage Tabs. This establishes the moves he tried. It does not cover all orders, repeated movement, Pin, Unpin or the actual bottom tab bar. In Edit he reached the drag image, heard a sound after double-tap and hold, heard no spoken destination while sliding and could not complete the move.

The local editor gives each destination one VoiceOver stop. The position row offers valid Move Left and Move Right actions and Unpin when allowed. Library stays pinned. Navigate stays fixed and outside the editor. An unpinned destination offers Pin when space exists. With four pins, the row explains how to free a slot. An ordinary double-tap should leave the order unchanged. Sighted and keyboard controls remain available. Test the new rows with Edit both off and on, starting from Settings and from Navigate. Check speech, focus after crossing sections, first and last items, relaunch and uninterrupted audio. No changes to physical bottom-tab actions.

#### Drag investigation

354 uses [SwiftUI drag and drop](https://developer.apple.com/documentation/swiftui/drag-and-drop). The handle starts a String transfer scoped to one editing session. The card accepts a matching source and inserts it at the destination index. The callback ignores the drop location. Moving down lands after the target and moving up lands before it. A gesture sound does not indicate that VoiceOver located or accepted a drop.

Apple describes spoken relative positions and a separate move action on the [iPhone Home Screen](https://support.apple.com/guide/iphone/operate-iphone-when-voiceover-is-on-iph3e2e2329/ios). SwiftUI provides [drag points](https://developer.apple.com/documentation/swiftui/view/accessibilitydragpoint(_:description:)) and [drop points](https://developer.apple.com/documentation/swiftui/modifiedcontent/accessibilitydroppoint(_:description:)). UIKit also has [location descriptors](https://developer.apple.com/documentation/uikit/uiaccessibilitylocationdescriptor) for views. Those APIs describe points. Two labels on the same index-only handler could announce a result that the callback cannot honor. No private tab views or newer deployment target are needed for the current change.

#### Manage Navigate placement in preview 358

With Edit off, choose Pick Up from the row’s Actions rotor. Explore destinations normally. Only effective Drop Before and Drop After actions appear. Return to the picked row for Cancel Move, as announced on pickup. Holding belongs to one editor instance. Cancelling leaves focus on the source. In the discarded alternative, cancelling on Library spoke the cancellation but the next swipe reached Queue instead of Library. A screen-change notification and rebuilding the accessible child array also failed to return focus consistently. Backgrounding, changing mode, leaving the editor or replacing the order invalidates pending commands. Only a successful move writes the destination order. No clipboard, long press, bottom-tab action or pin change is involved. Manage Tabs keeps its existing Pin and Unpin actions.

PreviewMove resolves a destination ID relative to a second ID after removing the source. The existing directional controls and Edit drag use the same operation. The visible handle still has a single index-based target per card. Keep it out of VoiceOver traversal until native targets and spoken placement can be verified on a phone.

**Physical retest** in Navigate → Manage Navigate

1. Restore Navigate Order. In Edit, move Queue down once and finish editing. Expect Inbox, Library, Queue.
2. Pick up Inbox. Read Library, flick left back to Inbox, then choose Cancel Move. Flick right to Library. Expect one cancellation, focus back on Inbox and no order change.
3. Pick up Queue and Drop Before Library. From Queue, flick right, left, left to Library, Queue, Inbox. Pick up Inbox and Drop After Queue. Expect Inbox 2 once, then immediate right, left, left to Library 3, Inbox 2, Queue 1. Check the saved order after relaunch.
4. Repeat the 357 two-move test above. Pick up a row, background and return. Check that no drop remains. Repeat with Done and reentry. Confirm bottom tabs and audio are unchanged. With Full Keyboard Access, activate the named Edit moves and verify focus. Native VoiceOver drag remains unverified.

**Local simulator evidence for 358** on iOS 27.2, iPhone 17, Xcode 27.2. NavigationPreviewTests covered two independent containers, proposal boundaries, cancellation and stale callbacks after abandon or teardown. These simulate lifecycle callbacks. testDirectRelativeDrops and testRelativeDestinationDrops passed via Navigate → Manage Navigate. The latter heard Inbox 1, Library 2, Inbox 1, Move cancelled, Library 2. Both heard Queue 2 after Drop Before, Inbox 2 after Drop After, then Library 3, Inbox 2, Queue 1, Inbox 2, Library 3. Both checked vertical frames and relaunched order. The driver calls the actual named handler on the focused row. It cannot select the physical rotor or count speech interruptions. The initial pass also exercised touch drag in both editors, independent restores, no new mini-player and Manage Tabs swipe stops. The named Edit buttons were tapped. No hardware keyboard was used. No change to bottom-tab behavior or playback code.

#### Automated checks for the new actions

Run NavigationPreviewTests and NavigationPreviewUITests with config/NavigationPreview.xcconfig in a disposable simulator. The one-stop tests cover both routes, including Edit, swiping through the section boundary and the full-bar instruction. They double-tap a pinned row and confirm it stays pinned. The model tests also reject stale duplicate commands, required-tab removal and overflow.

The two horizontal VoiceOver action tests use a seeded Debug simulator only. The simulator speech API cannot choose a rotor entry. The test driver inspects the currently focused Queue element's public accessibilityCustomActions and calls the named actionHandler. It never sets focus itself. The test reads the resulting order, samples the actual focused element and checks speech for Unpin, Pin, two moves left, one right and Unpin. The result should be “Queue, Not pinned” or Queue with its new position. The driver is excluded from device and release builds. Recheck actual rotor selection, announcement count and fast repeated commands physically.

On 27.2, seven model tests and seven distinct UI cases passed across focused runs. The two action cases initially passed, then a repeat missed the first sample while a simulated tap waited for UI idleness. Entering Queue with a forward swipe from Inbox instead captured all six transitions on each route. The remaining UI cases covered one-stop traversal in both routes, touch drag and independent restoration, preview disable and the vertical Navigate editor. Touch drag was tested with no active audio. Hardware keyboard use, uninterrupted playing audio and actual VoiceOver gestures still need an iPhone.
