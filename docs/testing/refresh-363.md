# VoiceOver responsiveness across a podcast check

Reproduce this historical experiment in the [original diagnostic checkout](release-366.md#reproduction).

## Corrected physical report

The listener clarified that doing anything **during** a podcast check is sluggish and that responsiveness seems to recover on its own. The failure during refresh still stands. Home is no longer a required recovery step. See the [interaction follow-up](refresh-363-interaction.md) for the current test procedure. The original observation and lifecycle comparison below are historical.

## Initial report on December 25

A tester reported barely usable VoiceOver navigation while checking for podcasts. Slowness continued after completion. Home and returning through the app switcher restored navigation without force-quitting. Other podcast apps reportedly did not exhibit it. The report followed the [wireless preview](wireless-363.md) but did not independently establish the running build, trigger, tab, delay after completion or cause. Track this independently of the earlier intermittent pauses, Queue rotor reports and 20 existing audit findings. Treat this as a release blocker pending physical recheck.

## Primary result with production focus dependencies

[Full control measurements](refresh-363-control.csv) from the third lifecycle run. It passed, as did the two exploratory runs and two separate entry checks. A passing route confirms navigation and lifecycle events only. The physical acceptance failure remains unresolved. No app change or new phone installation.

| Phase | Main actor wait p95 in ms | Peak wait in ms | Median XCTest query in ms |
| --- | --- | --- | --- |
| Idle | 11 | 35 | 169 |
| Refresh, 30.46 seconds | 58 | 115 | 163 |
| Completion through two seconds | 59 | 59 | 193 |
| Next 17.62 seconds before Home | 33 | 52 | 185 |
| First two seconds active | 48 | 48 | 157 |
| Next 12.65 seconds | 17 | 55 | 178 |

- The highest wait after tapping Library and before idle was 465 ms. During checking, 24 of 31 waits over 20 ms fell outside the 16 explicit timed tree queries. In the settled window **all 12** waits over 20 ms overlapped such queries. The same was true for all five after the return window. Longest waits outside timed queries in those two windows were 0.138 and 0.091 ms. Overlap compares the entire wait interval with each query interval. It cannot prove causation or exclude additional XCTest polling. All samples remain in the main statistics.
- Refresh and finish combined had 33 save notifications, 30 checkpoints, 288 progress calls, two Inbox broadcasts, two activity posts and two Library deliveries. Library evaluated five times and inline status 318 times, with 580 text getter calls. There were two announcement requests and no actual speech posts. Tree counts went from 201 to 205 and back to 201. The final media census ended 9 ms after the request, tab badge at 215 ms and count settlement at 343 ms. No further measured worker calls, saves, broadcasts or root, inline or Library evaluations during the settled interval. Active triggered two tab badge reloads and an icon drain.
- The control supports extra work during refresh. No measured backlog persisted until Home. An actual VoiceOver interaction trace, including the interval after completion, remains essential before attributing the failure to focus, speech, foreground services or a particular view. The earlier 20 audit findings are independent. No changes to release, navigation, refresh or accessibility semantics.

## What changes when leaving and returning

- A Library button check goes through SubscriptionsView.performRefresh and BackgroundFeedRefresher.runUserInitiatedRefresh. The shared gate rejects overlap. The owned task finishes the status and haptic before clearing ownership and posting the closing activity change. Library reloads, increments the count revision, requests the report announcement and clears local refreshing state. Its count task coalesces for 200 ms. A completed report hides inline status on success. Errors can leave a visible status. Inbox and Library each use LiveFeedRefreshInlineStatus for the changing accessible label. The Announcer VoiceOver guard precedes the actual UIKit post.
- RootView badge observers coalesce within a main queue turn and cancel prior reloads. Both request fresh counts on active. Inbox reloads are scoped and generation checked. AppIconBadgeObserver separately filters saves when downloaded-unheard badging is enabled. CloudProjection.start guards observer registration, ignores its own catalog broadcasts and coalesces overlapping reconciliations via a pending flag. A single activity sink count cannot rule out duplicate observers elsewhere.
- EarshotApp clears the foreground maintenance request on inactive and cancels launch announcement work. Background saves playback and, in normal mode, cancels only a running cold-launch or foreground automatic pass, reschedules background work and requests a Listening Places write. A finished manual check has no gate task for this cancellation to stop. Active republishes Watch lifecycle, requests Watch queue and search refresh, then in normal mode requests a cloud retry and policy-gated refresh after three seconds. LibrarySearchIndex buffers the newest signal. Returning to the foreground also changes system accessibility focus. None of these transitions alone identifies what restored navigation.

## Short physical check on the existing install

1. Confirm version and iOS, navigation mode, current screen and whether refresh is automatic or manual. Keep VoiceOver settings fixed. Use only nonprivate fixtures for recordings. On Library, swipe right and left between two stable controls five times. Note gesture to focus, first audible word and next accepted swipe separately. Mark unknowns.
2. Activate Refresh library once. Repeat the same swipes during the check, immediately after the completion announcement or status change, then 5 and 15 seconds later. Record whether visual response or touch also stalls and whether speech catches up in a burst. Record the completion cue separately from actual responsiveness.
3. Press Home, wait three seconds, return via the app switcher without dismissing the card. Repeat immediately and after five seconds. Note any new launch screen or second refresh. For a time control repeat once staying in the app for the same interval. Stop if navigation becomes unusable.
4. Share only relative timings and counts. If reproducible, a separately authorized, compatible on-device trace should span ten seconds before the check through ten seconds after return. Correlate main-thread runnable versus blocked intervals and stacks, SwiftUI updates, task lifetimes, VoiceOver focus and audible timing with start, end, Home and return. Verify OS/tool compatibility first. Use synthetic data, redact labels and omit private URLs. No phone tracing or additional install was performed for this investigation.

## Simulator method

Use a fresh disposable iPhone 17 Pro simulator on iOS 27.2 (24B8117) with Xcode 27.2. Source 75cc567c has the same product code as a844236a. The test stages a Debug copy and enables the preview compilation flag. No changes to the phone build, app sources or CI. Run from the worktree with SIM set to the disposable simulator UDID. Use `--workers` as shown for the primary result. The earlier exploratory passes used `--legacy-probe` and `--legacy-probe --workers`, respectively. Use a new RUN folder for each pass.

```sh
set -e
RUN="$(mktemp -d)"
python3 -B scripts/refresh363/stage.py "$RUN/source" --workers
xcodebuild test -project "$RUN/source/Earshot.xcodeproj" -scheme Earshot \
  -xcconfig "$PWD/config/NavigationPreview.xcconfig" -destination "id=$SIM" \
  -derivedDataPath "$RUN/dd" -parallel-testing-enabled NO ONLY_ACTIVE_ARCH=YES \
  -only-testing:EarshotUITests/EarshotUITests/testRefresh363Lifecycle > "$RUN/run.log" 2>&1
xcrun simctl bootstatus "$SIM" -b
DATA="$(xcrun simctl get_app_container "$SIM" media.payown.earshot data)"
cp "$DATA/Documents/entry362.log" "$RUN/events.txt"
python3 -B scripts/refresh363/report.py "$RUN/events.txt" "$RUN/run.log"
```

The test launches Settings, taps Library and activates Refresh library on 288 shows with 57,600 episodes. Each simulated fetch waits 250 ms and returns one parsed arrival. This covers real SwiftData writes, merging, manual completion and SwiftUI. It excludes network and parsing, real auto-downloads, CloudKit mirroring, normal foreground maintenance and native VoiceOver speech. It uses Home and XCTest activate, checking scene transitions and continuity of the app log in one process. This approximates resuming through the app switcher. No force quit.

Each run makes 50 timed XCTest descendant queries. Counts measure exposed elements and include offscreen nodes. Query elapsed time includes test IPC and can itself perturb the app. Waiting for the button to become available also polls the hierarchy. App instrumentation records a 20 ms task's inter-sample gaps over 30 ms and the time from a detached task requesting MainActor.run to entry, roughly every 100 ms. Times use system uptime. Samples can miss short stalls. Neither metric is a CPU profile. Body counters measure evaluations, not rendered frames. The announcement counters distinguish attempts, actual Announcer posts, speech completion notifications and focus notifications. They cannot observe all system accessibility work.

The CSV splits at seed completion, first idle query, last save immediately before opening activity, final checkpoint, two seconds after the completion request, inactive, next active and two seconds later. Home includes transitions and possible suspension. Do not classify time there as an in-app freeze. Last window ends 500 ms after the last query. Query windows use start times. A worker spanning windows can finish in a later row. The final checkpoint counts under finish. An initial invocation targeting a retired simulator exited 70 before running any case. A fresh isolated simulator replaced it.

## Exploratory runs with the older focus probe

See [first pass](refresh-363.csv) and [same simulator with worker probes](refresh-363-workers.csv). Timing pairs below give the first and second runs in milliseconds. The harness rebuilt the synthetic store each launch. Scene state and mounted tabs can differ across launches. These are two observations, not a statistical comparison or a performance threshold.

| Interval | Main actor wait p95 | Longest sampled wait | Median hierarchy query | Exposed nodes |
| --- | --- | --- | --- | --- |
| Idle through refresh tap | 37 / 23 | 70 / 50 | 200 / 169 | 201 |
| Checking | 64 / 65 | 295 / 162 | 248 / 173 | 205 |
| Final checkpoint through two seconds after request | 123 / 101 | 123 / 101 | 272 / 202 | 201 |
| Still foreground, next 19.3 / 17.5 seconds | 27 / 11 | 116 / 42 | 171 / 175 | 201 |
| First two seconds active again | 73 / 112 | 73 / 112 | 162 / 169 | 201 |
| Following 12.6 / 12.5 seconds | 27 / 17 | 35 / 45 | 172 / 173 | 201 |

- Each pass recorded 288 progress calls, 30 durable checkpoints, 33 save notifications, two Inbox broadcasts, two refresh activity events and two corresponding Library sink invocations across checking and finish. Final count was 57,888. No Queue event, download sweep or pending-download start in those intervals. Automatic downloading was off. One start and one completion announcement request, zero actual Announcer posts, focus or speech completion events with VoiceOver off. This leaves the native speech path entirely open.
- The live status bodies evaluated 639 / 316 times across those intervals. The second run counted 580 spokenText getter calls, which supply both text and label. These are neither speech nor UIKit event counts. Library evaluated 7 / 8 times, root zero. The first pass included 56 empty Inbox renders and the second none. No continuing status churn appeared beyond two seconds.
- Counts settled 490 / 376 ms after the completion request. Last tab badge delivery was at 558 / 172 ms. The second pass measured the detached MediaTransportDiagnostics census at 39 ms, ending 110 ms before the completion request. No continuing measured workers, saves or refresh announcements in the settled window. Three paired root and Library evaluations appeared 6.7–7.1 seconds after completion only in the first pass. A 116 ms wait coincided. This did not persist. Each return issued and completed two tab badge reloads. The second also drained the icon badge once.
- The simulator showed increased scheduling delays during the check and a short completion tail. It did not establish a sustained slowdown relieved by Home. The same tree size cannot establish equivalent focus, speech or accessibility notification behavior. Do not suppress announcements, change focus or alter refresh scheduling on this evidence.

## An instrumentation artifact in Library entry

The exploratory tests passed but the second captured a 19,581 ms wait while switching to Library before any refresh. There were 225 Library evaluations between selection and the next main-actor sample. A process sample could not be obtained after the process ended. The timing alone was misleading.

The performance362 staging helper inserts an unconditional `.onChange(of: focusedRowID)` to drive its stale-count focus test. The callback checks the test flag, but constructing the modifier still reads the focus state. Earshot itself uses the binding on rows and reads the current value inside action and change handlers. It has no such direct body observer.

On the same simulator, repeated entry with `--workers --entry --legacy-probe` showed 232 Library evaluations after seeding. Debug-only SwiftUI `Self._printChanges()` attributed 227 solely to the row focus state. The longest sampled wait after the tap was 13,787 ms. With `--workers --entry` it was 361 ms, five evaluations total and none attributed to row focus. Both entry tests passed. These runs record changes inside the synthetic simulator's Documents/changes363.txt. The diagnostic covers only entry and does not produce the full CSV. Launch timing can vary. The earlier debug run's source-tab marker printed a literal placeholder, corrected in the control. The control confirmed Settings to Library.

The current staging default drops only this extra observer from the disposable performance copy. The existing stale-count test and staging scripts remain intact. Treat the extreme waits as probe artifacts, not a production regression or evidence of a VoiceOver fix. Prior measurements relying on this helper should be rechecked without its observer before attributing Library entry or cross-tab timings to the app. No change to native accessibility behavior is warranted from this comparison.
