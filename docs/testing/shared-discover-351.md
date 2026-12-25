# Shared Discover entry

Colby suggested direct access to Discover. This work starts at 1af166a7, the local accessibility
suite on Earshot 1.3.2 (351), 42422af5. It is a local development change.

## Route and state

Inbox, Queue, Library and Downloads each include the DiscoverEntry modifier. A single toolbar button drives
a native navigation destination that pushes AddPodcastView in the current navigation hierarchy. The plus symbol and spoken name
“Discover podcasts” come from the original Library toolbar. Empty Library keeps the same
toolbar item and drops its second link. There is no change to tab selection, tab count, or
the mini player. Library keeps its native split navigation. Search, category navigation,
RSS, OPML and VoiceOver escape still belong to the existing destination.

The toolbar uses a system UIButton with a 44-point frame. The original toolbar item
spoke correctly on activation but never reflected focus in AccessibilityFocusState.
A targeted layout-change notification can reference the actual button after Back.
The request is limited to a VoiceOver-initiated visit and runs once after the pop
transition. Its coordinator cancels pending work on dismantle or re-entry. The
650-millisecond delay needs a listener check for interrupted speech and quick swipes.
Check that focus does not pull back if you start navigating immediately.

## Repeatable checks

From this worktree with Xcode 27.2 and an installed iOS 27.2 runtime, use a new simulator.
Do not select a phone or an existing personal simulator.

```sh
(
  set -eu
  results=$(mktemp -d)
  echo "$results"
  id=$(xcrun simctl create EarshotDiscover com.apple.CoreSimulator.SimDeviceType.iPhone-17 com.apple.CoreSimulator.SimRuntime.iOS-27-2)
  remove_discover_simulator() {
    xcrun simctl shutdown "$id" 2>/dev/null || true
    xcrun simctl delete "$id"
  }
  trap remove_discover_simulator EXIT
  TEST_RUNNER_EARSHOT_SPEECH=1 xcodebuild test -project Earshot.xcodeproj -scheme Earshot \
    -destination "platform=iOS Simulator,id=$id" -parallel-testing-enabled NO \
    ONLY_ACTIVE_ARCH=YES MARKETING_VERSION=1.3.2 CURRENT_PROJECT_VERSION=351 \
    -derivedDataPath "$results/dd" -resultBundlePath "$results/Discover.xcresult" \
    -only-testing:EarshotUITests/DiscoverRouteTests \
    -only-testing:EarshotUITests/EarshotSurfaceTests/testDiscover \
    -only-testing:EarshotUITests/EarshotUITests/testAddPodcastSearchAndCategoryLandingOrder \
    -only-testing:EarshotUITests/EarshotUITests/testUnfollowedPreviewPageExpansionKeepsBackAvailable \
    -only-testing:EarshotUITests/EarshotUITests/testShowTextDiscoverMiniReturn \
    -only-testing:EarshotTests/SearchResultPositionTests \
    -only-testing:EarshotTests/ITunesSearchServiceTests \
    -only-testing:EarshotTests/ApplePodcastCategoryTests \
    -only-testing:EarshotTests/DirectoryPodcastDescriptionServiceTests \
    -only-testing:EarshotTests/PodcastPreviewModelTests
)
```

The DEBUG screenshot store is in memory. The preview fixture supplies 100 chart results,
a 120-episode feed and offline directory responses. In this fixture only, “empty” returns
zero results and “retry” fails until the immediate Try Again action. Other terms including
partial input return a synthetic show. The search field, debounce, error UI, retry,
category view and page controls are the actual app code. Service tests cover responses
below the fixture boundary. No conclusions about live Apple or publisher latency follow.

## iPhone verification before rollout

1. Enable VoiceOver. From each of the four tabs, find Discover podcasts once, activate,
   then use Back and separately the two-finger scrub. Check the original tab, visible
   rows and return focus. Repeat in empty Library and with larger accessibility text.
2. Select an episode in Queue. Enter Discover and return. Verify selection, order,
   scroll position and mini player. Cancel selection without removing anything.
3. Search for a public show. Check result count speech and that typing is uninterrupted.
   Try a nonsense query and a network failure, restore connectivity and retry.
4. While feeds refresh, open Browse categories, Fiction, Top Fiction shows. Listen for
   the count once. Load another page, check focus, open a show and return to the same
   row. Repeat idle. Record OS, build, speech rate, elapsed time and any missed gestures.
5. Use the Headings and Actions rotors, then braille if available. Check landscape,
   largest text and an iPad split view separately. Confirm the action remains reachable
   alongside existing menus, with no unintended tab switch or playback interruption.

## Code paths and observations

* SearchView.scheduleDirectorySearch cancels the prior task, debounces typing and maps the
  three outcomes to results, an empty message or Try Again. A retry bypasses the debounce.
  announceDirectory deduplicates summaries. The search test checks the rendered responses.
  Announcement delivery and speech interruptions still need a listener.
* PodcastCategoryResultsModel.load preserves loaded results for the same category.
  PodcastCategoryResultsView shows 25 of 100 initially. loadMore extends the visible prefix,
  requests focus and posts a delta announcement. In an instrumented disposable copy of the
  first shared-link candidate, opening page two and visiting the same preview twice produced
  three category load calls, one chart fetch, two index constructions, two openDetail calls
  and two preview fetches. The second preview was a fresh visit. No duplicate chart fetch
  appeared on return. The preview expanded from 50 to 100 episodes and Back remained usable.
* DirectoryPodcastResults.body builds DirectoryPodcastLibraryIndex from followed podcasts.
  openDetail and toggleFollow separately scan the current followed results by feed identity.
  Each preview opening above went through openDetail. The trace did not measure the cost of
  the scan. In the separate largest-text Arts run there were six index constructions with
  one chart fetch before a VoiceOver startup timeout. This is a reason to profile invalidation
  on a device, insufficient evidence for a new cache. The description service initially
  prioritizes four feeds, then asks for the visible set. The service caches descriptions
  and known misses. Overlap in the input lists does not establish duplicate network requests.
* Test fixtures use the original screenshot seed with synthetic listening state and no personal
  store. The held version adds 286 shows with ten episodes each. The manual refresh uses
  HeldRefreshUITestFeed, which suspends its first fetch for 35 seconds. The benchmark waits
  for Refreshing library, switches to Inbox, then starts timing. The idle run has the same seed.
  This measures interaction while waiting for a feed. It does not simulate a burst of insertions.
* On the original route, active search replaces Back with Close. The test closes search first,
  then uses the native Back button. With VoiceOver running the existing search view avoids
  keyboard autofocus. The original Library route returned to Search your library. The initial
  direct Inbox link returned to Select. Requesting focus immediately when the destination
  binding cleared reproduced both outcomes.

## Timing on December 17, 2026

Serial checks per condition on the same iPhone 17 simulator, iOS 27.2, Xcode 27.2.
Seconds include XCUI query, tap, animation, idle and existence waits. The baseline test replaced the direct-entry assertion with one Library tab tap.
Both used the same fixture. Neither route enabled VoiceOver during these measurements.

| Route and refresh | Inbox to hittable search | Top Fiction tap to first hittable result | Inbox to first result |
| --- | ---: | ---: | ---: |
| 351 via Library, idle | 5.71 | 3.24 | 13.07 |
| Initial shared button, idle | 3.20 | 3.17 | 10.48 |
| Final direct button, idle | 3.23 | 3.20 | 10.53 |
| 351 via Library, held | 5.59 | 3.20 | 12.95 |
| Initial shared button, held | 3.12 | 3.18 | 10.42 |
| Final direct button, held | 3.25 | 3.19 | 10.50 |

The initial shared button ran first, then the 351 baseline and finally the direct button with return focus.
Removing the Library step shortened this automated path. Treat chart times as similar.
These samples cannot establish a speedup inside Discover or predict device latency.
A separate original run took 6.08 seconds to search in both conditions. An early
direct-link build took 10.68 idle and 3.14 held while another simulator was active.
The slow run included 7.82 seconds waiting for the app to idle after tapping Discover.
Two further attempts with simulator VoiceOver still active did not reach the timed
section. The suite now restores the original setting in an XCTest teardown block.


## VoiceOver transcript summary

The final iOS 27.2 simulator runs used XCUIVoiceOverService.currentSpeech().utterance.
The action sequence was identical for Inbox, Queue, Library and Downloads.

| Step | Speech |
| --- | --- |
| Touch the entry | Discover podcasts Button |
| Activate it | Discover podcasts Heading |
| Activate the Back button and wait for return focus | Discover podcasts Button |

Inbox started on Select, Queue on Select episodes, Library on Search your library and Downloads
on Download activity. These were different from the final focus target. The speech test waits for
the target and can miss intervening words. It does not prove the absence of speech interruptions.
An earlier disposable simulator returned no initial utterance. The final checks ran serially with
the service ready. No host accessibility setting or physical device was changed.

## Final verification

The combined serial run passed all 89 selected checks with no skips or failures.
The 73 logic tests covered search transport, category models, description retrieval,
preview behavior and result indexing. The 16 UI tests included all four VoiceOver returns,
one empty Library entry, scrolled Library, Queue selection, Downloads at largest text,
directory error and retry, both timed paths, two category entry checks, five mini-player
reverse moves in one test and preview pagination. The remaining device checks above
include live services, scrub, fast navigation during focus recovery and real speech timing.
