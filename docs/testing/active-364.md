# Refresh interaction after the 364 preview

Reproduce this historical experiment in the [original diagnostic checkout](release-366.md#reproduction).

## Physical acceptance remains open

Michael tested the device-only 1.3.2 (364) preview and still experienced sluggish navigation while refreshing. He reported that navigation seems to recover on its own. Keep issue 9c28f59b-7b82-4275-8a4b-a910a60c07fb open. The previous [download policy optimization](refresh-363-interaction.md) remains in place. This follow-up concerns the time spent checking feeds. It does not resolve the independent playback, grouped Queue, rotor, intermittent freeze or previous native accessibility audit reports.

## Checkpoint 1. Isolating hidden work

Started with clean codex/post362-bottlenecks at ae8e08b1e2f11006dd399b8470852142a9ba2fcb. Xcode 27.2 (27B52), iPhone 17 Pro simulator on iOS 27.2, Debug, experimental navigation compiled in, standard tab layout for the measurements. All stores, titles and feeds are synthetic. No phone access.

The [previous touch route](refresh-363-interaction.md) recorded 31 hidden membership passes taking 490 ms with Settings selected. In the longer changed-feed run, from one second after Settings selection to refresh end, there were 55 passes taking 865.6 ms and 1,068 inline text evaluations. The diagnostic SwiftUI change log repeatedly identified the folder query on InboxScreen, with 54 query invalidations observed even though this fixture had no folders. Per-feed progress separately reached both retained inline status views. A status text evaluation can be for display or for the accessibility label. It does not count utterances.

The stricter regression window starts at the first Settings navigation move, after enabling the simulator VoiceOver service. This separates one legitimate environment change on service activation from repeated work during navigation. On the original source the changed-feed assertion failed with 47 nonempty checks and 916 text evaluations. The 304 control recorded zero checks and 826 evaluations in this window.

## Checkpoint 2. Changes and safeguards

- InboxFolderSource owns the existing sorted SwiftData query. It passes the ordered folder models and tab activity to InboxScreen. The picker still observes live models. No membership data is cached, and deletion, scope validation, snapshot generation, row identity and mutation paths are unchanged.
- The existing top insets subscribe to live progress only while their tab is selected, including the pinned and Navigate routes in the experimental layout. They read the current snapshot on return. The visible status, focus binding, speech strings, progress cadence, completion cue and delivery policy are unchanged.
- The status test starts an actual held Library toolbar refresh, visits Settings, checks status availability on Inbox and Library, then checks it disappears on success. The performance assertion runs in a temporary instrumented copy. No instrumentation is linked into the app.

## Method

Each launch uses two temporary SQLite stores with 288 shows, 57,600 episodes, 2,880 initial Inbox candidates and automatic downloads off. The refresh stub waits 250 ms per request. It returns a parsed new episode per show, a not-modified result, a parsed existing episode with identical supplied fields, or 72 timeouts interleaved with 216 not-modified results. The changed route requests an overlapping manual check during the first checkpoint and requires rejection. The real actor, persistence, merge, status, callbacks, tabs and VoiceOver service run. HTTP transport, XML parsing, live sync, playback, background scheduling, active downloads and device speech are outside this comparison. An existing-episode response can still update refresh metadata.

Each launch opens Inbox, returns to Library, visits Settings for 14 idle moves, returns through Inbox, starts Refresh library, then visits Settings for 72 moves crossing completion. The app stays foregrounded. The test logs whether the alternating moves return the expected strings, a completion, or another value. It does not discard mismatches. It then opens Inbox again and requires a hittable row and the expected resolved and rendered counts.

- Idle covers the 14 calls. Entry spans Settings selection through service setup. Checking covers moves starting before the end activity signal. Post includes service disablement before returning to Inbox. Whole spans both activity signals and overlaps the other windows. Calls are assigned by start time, including any call crossing completion.
- Time values are milliseconds except the seconds column. Calls include XCTest overhead. Focus times use the first UIKit focus notification inside each call, which may refer to a different element. A returned utterance, focus notification or announcement callback cannot establish audible timing or native rotor behavior.
- A detached task samples the wait to enter the main actor every 100 ms plus scheduling delay. Callback elapsed time can include suspension. Saves count notifications inside the indicated window. A first row can be retained content before the fresh snapshot resolves. Tap through hittability includes XCTest idle waits. Logging and simulator host load affect timings. A single run per case cannot establish a general speedup.

## Reproduction

Use only a dedicated simulator with iOS 27.2. Set SIM to its identifier. From this worktree run the following in a shell. Staging creates a fresh directory and changes only the disposable copy. The auxiliary SwiftUI change log captures the latest launch only. The numeric log appends, and the report selects the processes using the current XCTest timestamps.

```sh
set -e
RUN="$(mktemp -d)"
python3 -B scripts/active364/stage.py "$RUN/source" --changes
xcodebuild test -project "$RUN/source/Earshot.xcodeproj" -scheme Earshot \
  -xcconfig "$PWD/config/NavigationPreview.xcconfig" -destination "id=$SIM" \
  -derivedDataPath "$RUN/dd" -parallel-testing-enabled NO ONLY_ACTIVE_ARCH=YES \
  -only-testing:EarshotUITests/EarshotUITests/testActive364 > "$RUN/run.log" 2>&1
xcrun simctl bootstatus "$SIM" -b
DATA="$(xcrun simctl get_app_container "$SIM" media.payown.earshot data)"
cp "$DATA/Documents/entry362.log" "$RUN/events.txt"
python3 -B scripts/active364/report.py "$RUN/events.txt" "$RUN/run.log" --require-quiet
```

For the red control, stage the same harness using the three original product files from ae8e08b1 in a disposable copy. Omit the final flag to collect all rows on the original. The failure is specifically the hidden-work assertion. The XCTest traversal itself runs through completion. Do not run the diagnostic against a listener's library.

## Physical retest when a preview is separately authorized

1. Keep speech rate and audio route fixed. Open Inbox once. While idle, open Settings and flick right five times, then left and right over the same two controls. Switch back to Inbox. Note separately when focus moves and when the first label starts.
2. Choose Library, Refresh library. While checking, repeat the Settings moves. Switch to Inbox and back to Library. Check that progress is current, that the first row responds, and that focus remains on the intended control.
3. Repeat the check and stay in Settings. Keep alternating across the same two controls as the check ends. Note whether the completion message queues, interrupts a label, replaces one, or moves focus. Repeat immediately and five seconds later without leaving the app.
4. Report build, iOS, approximate delay, direction, whether the action happened before speech, and the recovery time. A short description is enough. No episode titles, feed names or private logs needed.

## Completion and focus

On the candidate's 304 pass, the 31st refresh-phase call (forward) returned “Library refreshed” instead of the previously traversed label. The first UIKit focus event was 15.52 ms into the move. The Library body evaluated at +157 ms, a podcast reload ran from +297 to +319 ms, the completion was posted at +319.43 ms and the call returned at +764.59 ms. The following reverse and forward calls matched their expected labels. The announcement-finished notification arrived about 549 ms after posting. Its arrival does not establish speech success. This reproduces the [earlier collision](refresh-363-interaction.md) in automation even with hidden progress removed.

The toolbar path calls Announcer once for the result. The default is nonassertive with the speech queue attribute enabled. This overlap can affect the result of a move even when the earlier focus notification was prompt. It does not explain sluggishness throughout a long check. No new focus post, delay, suppression, wording change or speech priority change was introduced. Verify audibly before deciding whether to change delivery.

## Checkpoint 3. Controlled comparison

[Machine-readable results for all windows](active-364.csv) include the overlapping whole-check rows. Do not sum whole with its subintervals. “364” means the instrumented preview source. Each pair below is original then candidate. Numbers cover steady Settings moves except for the final column.

| Response | Moves | Nonempty checks | Validation ms | Hidden text reads | Main wait p95 ms | First focus p95 ms | Whole seconds |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Changed | 46 / 40 | 47 / 0 | 738.69 / 0 | 916 / 0 | 65.26 / 0.03 | 75.07 / 13.57 | 34.03 / 30.37 |
| 304 | 32 / 31 | 0 / 0 | 0 / 0 | 826 / 0 | 4.50 / 0.17 | 38.98 / 21.42 | 25.57 / 25.41 |
| Existing entry | 38 / 38 | 22 / 0 | 342.06 / 0 | 868 / 0 | 35.11 / 0.04 | 89.88 / 22.19 | 29.22 / 28.93 |
| Timeouts | 31 / 31 | 0 / 0 | 0 / 0 | 884 / 0 | 2.95 / 0.59 | 28.71 / 21.73 | 25.63 / 25.39 |

The changed route's idle, checking and post-check median call times were 516, 511 and 515 ms before, then 513, 511 and 516 ms. The service itself consumes roughly half a second per move here. The improved scheduling tail did not produce a comparable change in median move duration. On 304 the maximum call rose from 525 to 765 ms during the completion overlap. All eight completion posts overlapped calls. One candidate call returned the announcement. The other 687 moves across both sets produced no recorded mismatch, including initial moves used to establish the expected order. A first focus event was recorded in every call.

Every launch produced 288 progress callbacks, two activity signals, two Library activity callbacks and one actual result announcement. The service was enabled after refresh started. No per-feed announcements, repeated Settings body evaluations during steady moves, queued-download sweeps, free-tier scans or Queue changes were observed. The changed route had two Inbox broadcasts and two badge requests, the controls one each. Whole-check saves and checkpoint callbacks stayed at 32 and 30 for changed, 31 and 29 for 304 and existing entries, 24 and 22 for timeouts. Changed checkpoint elapsed time was 205.50 / 202.68 ms. All changed arrivals settled at 57,888 in Library and 3,168 in Inbox. Other cases settled at 57,600 and 2,880. The deliberately overlapping request was rejected on both runs.

Candidate entry and post windows each retained one membership pass per launch around service activation and deactivation. The maximum sampled wait over the whole changed check rose from 122 to 161 ms during entry even though steady navigation improved. Repeated validation disappeared while navigating. Tab entry, service toggling, completion and the final Library reload can still be expensive. No evidence here establishes a persistent post-check slowdown.

A separate candidate run added six root folders, 18 children and one membership per show. Pass `--folders` to both staging and reporting for this changed-only check. Across 41 checking moves it recorded zero hidden checks and zero text reads. Main wait p95 was 11.26 ms and first focus p95 was 45.51 ms. The longest move was 770 ms. There was no returned-label mismatch. The picker was populated but the Inbox remained on All folders. The folder-removal regression exercises a selected scope separately.

## Checkpoint 4. Touch entry point

Repeated the previous [touch comparison](refresh-363-interaction.md) using `scripts/refresh363/stage.py --workers --interaction` with the destination before the flags and `testRefresh363Interaction`. The reference is the previous green bda8366a run. The product files in the staged copies differed only in RootView, InboxScreen and SubscriptionsView. No SwiftUI diagnostic printing on this route. Both busy sequences completed inside the measured activity window. Each cell is the median of two samples, in ms.

| Action | 364 idle | 364 checking | Candidate idle | Candidate checking |
| --- | ---: | ---: | ---: | ---: |
| Settings tap | 2278 | 2349 | 2230 | 2204 |
| Swipe up | 2605 | 2461 | 2573 | 2494 |
| Swipe down | 2254 | 2565 | 2241 | 2333 |
| Inbox tap through hittability | 3804 | 3925 | 3839 | 3783 |
| App selection to first Inbox row | 209 | 201 | 226 | 219 |

During refresh with Settings selected, 31 nonempty validations taking 489.95 ms fell to one taking 16.49 ms, including tab transitions. Both trials settled at 57,888 episodes, with zero actual announcement posts and zero stream-only catalog scans. The check took 34.70 / 31.56 seconds. First-row time increased slightly in both conditions. These mixed timings support a narrower claim about hidden work only.

## Local verification and rollback

Tested product and UI regression commit `ded901fbbf2b37b58fb30edb48757e3e07186d76` on top of ae8e08b1. The fixture, report and evidence are separate. The uninstrumented simulator run used the Earshot scheme, NavigationPreview.xcconfig, ONLY_ACTIVE_ARCH=YES and parallel testing disabled. All 3,088 unit cases completed with the same 35 skips as the previous run and zero failures. The 10 selected UI tests passed with no skips. No existing checks were changed. This was a targeted UI run. Other OS versions, physical audio, native Headings and the full UI suite remain unverified here.

- DiscoverRouteTests ran testInboxReturn.
- EarshotUITests ran testInboxBatchCountDropsWhenSelectedEpisodeLeavesInbox, testInboxBatchDoesNotMarkEpisodePlayedAfterFolderMembershipLeavesScope, testInboxBatchDoesNotMarkEpisodePlayedAfterPodcastLeavesScope and testInboxVoiceOverHasOneStopPerEpisode.
- EarshotUITests also ran testQueueSelectionDuringHeldLargeLibraryRefreshKeepsSurvivorsAndSettles, testRefreshStatusFollowsSelectedTab and testSettingsVoiceOverDuringChangedFeedRefresh. Queue removal and mark-played took 8.46 seconds idle and 8.37 / 8.37 seconds during held checks, including fixed waits. The survivor remained after settlement.
- NavigationPreviewUITests ran testEnableEditRestoreAndDisable and testVoiceOverTabs.

To back out the product change and its added UI case, revert ded901fb on the isolated branch. No schema, store, preferences, build number, signing or distribution changes are required. The 364 preview and TestFlight 362 were untouched. The prior Inbox snapshot and rollback repairs, playback recovery and bda8366a download policy stay in place.
