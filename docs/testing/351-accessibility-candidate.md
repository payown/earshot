# Earshot accessibility candidate after 351

Local app and test commit `f58dba11` includes `9ef0c933` over the shared Discover branch `8c08e45f`. The simulator used Debug version 1.3.2 (351) for comparison. This work has no distribution build number. It has not been uploaded.

## Audit result

The [occurrence ledger](351-accessibility-occurrences.md) preserves all 147 original observations and describes every candidate warning. Two Settings setup failures produced no usable audits. Replacement runs supply both Settings appearances. The original light runs also repeated 38 observations on Episode List, Player and Queue. Counting each screen once per appearance gives the following comparison.

| Screen | Light 351 | Light candidate | Dark 351 | Dark candidate |
| --- | ---: | ---: | ---: | ---: |
| Inbox | 18 | 1 | 7 | 2 |
| Queue | 18 | 1 | 8 | 1 |
| Library | 2 | 1 | 2 | 1 |
| Episode list | 15 | 9 | 7 | 7 |
| Downloads | 2 | 1 | 3 | 2 |
| Player | 5 | 1 | 3 | 0 |
| Settings | 12 | 9 | 7 | 6 |
| Total | 72 | 23 | 37 | 19 |

**42 warnings remain.** Across the 109 comparable original observations, 20 named findings were verified fixed, 35 named findings persisted, 11 still failed at group level, 8 need manual identification and 35 were absent without sufficient evidence for individual attribution. Different observations can map to the same anonymous candidate warning. Never add these outcome counts to infer the number of current warnings.

- All 12 comparable anonymous hit-area warnings disappeared. The Play images now use their entire padded area for touch. The target test independently measures three buttons per list at a minimum of 44 by 44 points, with a floating-point tolerance of one billionth of a point.
- The 20 clipping and 12 scaling warnings include native search fields, the inline show title, Personal Audio, Watch and History links, episode actions and count. The full show name appears as an in-content heading, but the toolbar abbreviates it. An experimental custom title still clipped and added a warning, so it was discarded. A passing tap or a readable capture at a single size cannot clear the full Dynamic Type range.
- Of 10 contrast warnings, four fail outright and six nearly pass. Three unnamed failures are on the light episode list and one is in light Settings. The named upgrade warning needs separate purchase UI approval. No purchase behavior or control was changed. One anonymous player warning reappeared on a repeat light audit. Use Accessibility Inspector to isolate unidentified nodes before assigning them to controls.
- Largest-text screenshots exposed two additional problems. In Inbox the badge text wrapped one letter per line. Stacking the badges restored readable text. Queue's native search prompt was missing despite a correct accessible label and working input. Making the drawer always visible restored it. Reserving room for the compressed Library title also brought that heading back into view. Smaller widths, longer localizations and right-to-left languages need device checks.

## Discover, duration and focus

Colby suggested direct Discover access. The shared route remains intact. In the initial regression, searching Queue for Passkey hid Select and Discover. Keeping the navigation toolbar visible during search restores both. The touch journey checks the filtered list, one selected episode, the first added result after expanding Top Fiction from 25 to 50, its vertical position within five points after Back, and the original Queue query and selection after returning. The VoiceOver test enables speech after selecting the episode. It checks the Discover opener, moves through the chart, and reads actual utterances on return. Initially the simulator spoke Browse categories Back button on returning from the preview despite correct scrolling. The candidate restores focus to the preview opener by result identity after the transition. It cancels on new navigation.

In a scratch copy, a synthetic category with one followed podcast built the same canonical library index twice on touch pagination and four times through VoiceOver activation and the first 25 descriptions. The candidate built it once in each comparison. Both touch runs fetched one chart and one preview. The baseline speech probe could not finish pagination, so the comparison ends at the first 25 descriptions. This isolates duplicate work without establishing a human latency improvement. The cache checks instance identity, order and raw feed URLs each render. Tests include replacement at the same URL, feed repair, duplicate order, removal and metadata updates.

Paul's exact Library screen and OS are unknown. The same unplayed 2,760-second episode was tested in the show list and Queue. The detail pane previously lacked duration. It now uses the row time logic for total or remaining time and respects the spoken-duration preference. The Play button remains separate. Sequential traversal of Double Tap and both identically named Disney headings is distinct from testing the Headings rotor. No speculative heading change was made.

## Verification on December 17, 2026

Xcode 27.2 (27B52), iPhone 17 simulators with iOS 27.2, English and synthetic data. The final regression bundles recorded **274 passed, zero skipped, zero failed**. Those were 223 logic tests, 9 speech tests, 9 screen checks, 19 workflow tests and 14 Discover tests. The separate screen audits ran 14 cases with zero skips. Only the dark Player case had no findings. The 13 other cases failed with the 42 warnings above.

The speech service returned “46 minutes” on the same episode in the show list, Queue and detail. It spoke the time on backward traversal in both lists. The played, unknown and disabled list controls passed. Separate detail checks for all negative states remain open. The service spoke both Disney headings in both directions using sequential moves. The nested return test spoke “Fixture show 25” after Back and “Discover podcasts” after the outer return. The selected episode and the Passkey filter remained. Queue and audio removal confirmation tests passed.

A single timed journey from Inbox to a hittable Top Fiction result took 10.51 seconds idle and 10.41 seconds during a synthetic held refresh, including XCTest overhead. The search field became hittable at 3.18 and 3.21 seconds respectively. These are single runs on a shared simulator host. They do not establish live-feed latency or eliminate the reported multi-second stalls.

An earlier incremental build crashed constructing the Settings tab. Its log recompiled SettingsScreen without recompiling RootView. Fresh builds launched and the crash did not recur. This suggests a stale build artifact, without proving a cause. A one-finger swipe with VoiceOver enabled did not scroll the chart, so the test now moves forward with the service. An earlier large-text harness overscrolled Settings. The revised check enters at the top and scrolls to each link. Intermediate runs stopped to change candidates are excluded.

### Reproduction

Use a detached scratch copy of the candidate with the repository's synthetic test runner. Run these groups separately so the expected audit failures cannot hide a regression result.

```sh
python3 scripts/accessibility/run.py logic
python3 scripts/accessibility/run.py speech
python3 scripts/accessibility/run.py screens
python3 scripts/accessibility/run.py journeys
python3 scripts/accessibility/run.py audit --appearance light
python3 scripts/accessibility/run.py audit --appearance dark
```

The measured runs staged the runner's DEBUG speech fixture in a disposable copy for the regression set. The only differing app source was ScreenshotFixtures.swift. The separate Discover and audit runs used the unmodified local candidate. Run EarshotUITests/DiscoverRouteTests on a disposable simulator with parallel testing disabled. The regression selection also includes ApplePodcastCategoryTests, ITunesSearchServiceTests, DirectoryPodcastDescriptionServiceTests, PodcastPreviewModelTests and SearchResultPositionTests, plus the episode and Queue selection versus Play checks, held-refresh toolbar, category landing order and preview expansion tests. The local evidence folder contains the exact selection, utterances, per-run summaries, result bundles and evidence.json mapping each occurrence to exported attachments.

## iPhone checks before closing

1. Use the Headings rotor forward and backward through Double Tap and the two Disney groups. Repeat across a screen boundary during refresh with one group initially offscreen.
2. With spoken duration enabled, compare a known episode in Library, detail and Queue. Repeat while partially played, played, unknown and with speech disabled. Check Play separately.
3. Filter Queue, select an episode, open Discover, load more Top Fiction shows, open the first new show and back out. Listen for the same show and then the Discover button. Confirm selection, filter, scroll position, speech interruptions and rotor actions.
4. Try intermediate and largest text in light and dark on a compact screen. Inspect both titles, prompt visibility, row wrapping and contrast. Try a hardware keyboard, Voice Control, Switch Control and a braille display. Simulator results cannot certify these checks.
