# Navigation Preview for 1.4

This experiment starts from internal build 352 (`9c235cc9`). That distributed build has no preview. For a local or explicitly approved beta build, pass `-xcconfig config/NavigationPreview.xcconfig` to xcodebuild. The normal project has no reference to that file. Keep the override out of production builds. Both Debug and Release support the opt-in. No receipt or account check is involved.

On a preview-capable build, turn on **Settings → Navigation Preview**. Start with Inbox, Queue, Library and Discover. Navigate stays last and lists all built-in destinations and the personal shortcuts you add. Use **Navigate → Manage Tabs** to move one position at a time, unpin, pin or restore the defaults. Library remains pinned so show and folder routes always have their original stack. To turn the preview off, use **Navigate → Settings** even if Settings is unpinned.

The switch and pin order are local, versioned preferences. The preview has a separate selection per scene. Turning it off returns to the legacy selection in that scene. A fresh scene can use the saved launch preference. Switching layouts rebuilds navigation stacks, so finish any transient sheet before switching. Turning off retains the preview order for next time. Restore Default Tabs changes only that order.

## Personal shortcuts

From Library, use the show or folder’s VoiceOver actions or context menu. For an individual episode, open its details and choose Shortcuts. **Add to Navigate** puts the item in the list. **Pin to Tab Bar** adds a tab. You can use either or both. If all four slots are full, choose a replacement, add to Navigate instead or cancel.

Go to **Settings → Listening Places → In-progress episodes** to see saved positions for followed podcasts on this device. You can pin this list or a single episode in progress. Sharing can stay off. A listening place opens the current episode details. Only Play starts playback. A completed episode drops out of the list and its place shortcut becomes unavailable. Use a regular episode shortcut if you want it to stay available after completion.

To change order, use **Manage Navigate** or **Manage Tabs**. Removing a shortcut leaves the underlying item alone. If the original item is no longer available on this device, open the shortcut for removal options.

## Repeatable checks

Run on a fresh disposable iOS 27 simulator with synthetic data. Replace SIMULATOR_ID with its UDID.

```sh
xcodebuild -project Earshot.xcodeproj -scheme Earshot \
  -destination "platform=iOS Simulator,id=SIMULATOR_ID" \
  -xcconfig config/NavigationPreview.xcconfig -parallel-testing-enabled NO \
  -only-testing:EarshotTests/NavigationPreviewTests \
  -only-testing:EarshotUITests/NavigationPreviewUITests test
```

Build the same scheme and destination with `-configuration Release build` both with and without the override. Only the opt-in binary should contain `earshot.navigationPreview.v1.enabled`. Also check the ordinary UI with the preference forced on. It should keep the five original tabs and omit the switch.

## On iPhone

1. Play an episode. Enable the preview, switch tabs, then disable it. Listen for gaps and confirm the same episode and queue continue.
2. With VoiceOver, double-tap each tab. In Manage Tabs move Inbox right and left. Check speech, focus, edge controls and badges. Repeat quickly at both edges and verify focus never lands on Unpin or a stale direction. Unpin Queue, reach it in Navigate, then pin another destination. Relaunch and restore defaults.
3. In Discover, search, follow and open the same show without starting playback. Check Back, temporary tab switches, a second page of Top Fiction, and Add by RSS URL.
4. Check a notification, Spotlight show and Now Playing folder return with Library moved. Check large text, the Headings rotor and the usual VoiceOver gestures on the phone.

## Simulator observations

On Xcode 27.2 with iOS 27.2, a scratch build with a Search Podcasts accessibility action attached to the Discover tab label spoke “Discover Tab 4 of 5” again on a vertical swipe. The action was not exposed in that trial. Use the ordinary search field and the visible editor buttons. The existing Discover toolbar shortcuts still push the shared screen within their own stacks.

A separate instrumented simulator run used synthetic audio and a local feed. All 671 player samples between starting the scenario and explicitly playing a new episode had the same title, playing state and increasing position. This covered switching layouts, opening the search result, following and reopening it with VoiceOver. The longest sampling gap was 0.68 seconds. This cannot rule out brief audible gaps or establish real device behavior.

The automated route check uses the app's screenshot harness through the same root selection function. External notification delivery, Spotlight, multiple active windows, audio routes and physical VoiceOver still need device checks.
