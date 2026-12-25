# 362 incremental performance work

Local candidate based on 1.3.2 (361), 5ad820cb0563fe786db9f8a812beda22ad0850e5. See [the 361 audit](refresh-audit-361.md) for the original refresh sequence, component controls and limitations. Keep the shipping data model, migration routes, launch paths, playback, sync and accessibility contract. The measurements used no production stores and involved no distribution or device installation. See the subsequent [362 release record](release-362.md).

The largest measured win was getting accurate counts sooner. On the final 57,600-episode run, first Library selection to completed counts fell from 4.36 s to 0.81 s. First row appearance moved by only 50 ms. The data do not show whether speech improved. The two other accepted changes remove duplicate work in Inbox and queued downloads. Keep the status signal and Discover implementation for now.

## Plan and decision gates

1. Compare the 361 per-show count predicate with alternatives on the same durable fixture. Keep counts exact including zero, retain unknown rows, cancel superseded work, and test stale publication, selection and focus separately. Measure Library entry independently from worker duration.
2. Verify the two Inbox membership checks have identical inputs in both scopes. Preserve deletion safety, exclusion before property access, detail return, search and loading limits.
3. Trace automatic Queue downloads with opt-in enabled. An awaited refresh handoff and an observer must not lose downloads when using separate managers or when a user edits the Queue.
4. Separate refresh status from content signals. Check the no-change case against failed-feed recovery, eligibility, CloudKit and subscriptions before suppressing any signal.
5. Measure Discover at 25, 50 and 100 results. Preserve ordering, pagination, retry, subscription state, rotor actions and return focus.

Isolate proven changes. Record negative results. Run regression and simulator accessibility gates. A scheduling gap, a focus event, an announcement request and actual audible speech are four different observations.

## Entry results

The [individual visits](entries-362.csv) include the exploratory and final runs. The serial361 and serial362 rows were taken back to back on one simulator with the same instrumentation. Some speech retries on a separate simulator overlapped the 361 control. Both builds passed the actual route and returned every expected total. Warm Library is the median of two returns on the small fixture and three on the large fixture, including the final visit to open Discover. These figures are milliseconds since selection or elapsed milliseconds as marked.

| Fixture and entry | First row 361 / 362 | Count call 361 / 362 | Counts settled 361 / 362 | Maximum sampled interval per visit, median 361 / 362 |
| --- | ---: | ---: | ---: | ---: |
| 24 shows, first | 505 / 390 | 126 / 71 | 672 / 487 | 550 / 435 |
| 24 shows, warm | 104 / 69 | 2.69 / 2.53 | 382 / 329 | 266 / 195 |
| 288 shows, first | 658 / 608 | 3674 / 176 | 4356 / 810 | 702 / 648 |
| 288 shows, warm | 120 / 112 | 3195 / 60 | 3745 / 564 | 376 / 341 |

First-row timing is much less changed than settlement. Both still have sizeable simulator scheduling intervals. Library's high-scale scalar snapshot remained about 22 ms. The count worker starts after the first row. This does not prove the cause of a one- or two-second pause before a spoken word.

The large Inbox performed one global load per selection. Cold resolution measured 766 / 732 ms. Two warm returns measured 579 and 754 ms on 361, then 520 and 504 ms on 362. The interval from completion of membership validation to the next search line, summed over each warm visit's two nonempty renders, went from 11.66 and 14.36 ms to 0.25 and 0.23 ms. The essential validation remained, costing 31–32 ms across two renders on 362. The same redundant work was visible in hidden Inbox renders on Library selection. These are separate measures. Earlier warm Inbox resolution was slower on 362, so the supported claim is removal of the second pass, not consistent improvement of the entire tab.

The exploratory rows labeled 361, busy362 and repeat362 include periods of simultaneous simulator builds, large store tests and accessibility automation. There was a 108,501 ms sampled interval before the small count started and a 15,928 ms interval before the large count started on separate candidate runs. Their first rows had already appeared. The cause was not established. Neither recurred in the final sequential comparison. One exploratory Library reentry started two count calls and settled once. The CSV measures from first start to final settlement for that case. Do not use the outliers to claim or dismiss a device hang. Revisit with a device trace if reproduced.

The entries file records the first scalar snapshot, row appearance, number of count starts, first start to settlement, selection to settlement, total episodes counted, global loads, selection to resolution, nonempty Inbox render pairs, validation time, repeated-pass interval, description key time, page action to key start and maximum sampled interval. Selection is the app's tab-binding setter. Key creation is not completion of layout. The trace has no personal data.

## Library

At 361, `SubscriptionsView.swift:407–458,969–976,1062–1090` takes a scalar snapshot, waits 200 ms to coalesce edits, then runs one cancellable utility-context count per followed ID. The count is based on `playedAt == nil`, including dismissed and queued episodes. A show with no match receives a real zero. An absent key stays visible. Position-only changes do not advance the revision. Cloud import and projection still reload the snapshot. Focus and selection use the same ordered identifiers and existing replacement rule (next survivor, then previous, then heading if empty).

A disposable worker experiment used 288 shows with either 10 or 200 episodes each. Fresh contexts reused the same committed store. Each row below lists elapsed milliseconds in actual execution order. All totals equaled the episode count.

| Predicate variant | 2,880 episodes | 57,600 episodes |
| --- | ---: | ---: |
| 361 optional chain | 139.554 | 2866.577 |
| Explicit optional ID | 128.599 | 2816.451 |
| Played first, no pending changes | 130.005 | 2960.479 |
| Played first, no pending changes | 133.020 | 3003.076 |
| Explicit optional ID | 124.693 | 2846.413 |
| 361 optional chain | 123.686 | 2874.689 |
| Nil guard and direct relationship ID | 29.671 | 65.200 |

This isolates predicate shape, with a warm store advantage for the last trial. It does not prove a particular SQLite query plan. Direct model capture also failed the strict Swift predicate build. The candidate retains all 288 count requests and avoids an unbounded fetch of episodes, a persisted counter, migration, live relationship observation or extra concurrency. The nil guard and relationship unwrap are inside the store predicate. The worker transports only identifiers and counts.

**Compatibility finding.** Trying the direct form on 26.0 produced SwiftData error 1 in three tests, including the one-episode and orphan fixtures. The final implementation keeps the original predicate below 27.2. All 10 Library tests then passed on 26.0. On 27.2 or later, a thrown direct fetch retries that ID with the old predicate, uses the old form for the rest of the pass and still propagates a failed retry. No failure is converted to zero. iOS 18 and 27.0–27.1 use the old code and were not measured. Avoid widening the gate without durable and in-memory tests.

**Blocked result.** The staged VoiceOver test drives the actual Library row and uses a continuation after the old worker has computed one. It saves position, checks the revision, calls the real Inbox mark-played operation, waits for the new count and focus replacement, then delivers the stale value despite task cancellation. It checks the invisible row again before a saved explicit unplayed change restores the row. The unplayed step writes fixture state and posts the app's snapshot notification. The three-second observation window is test-only. The order of the competing results is controlled by explicit gates. No extra delay, cache or focus post was introduced into the app.

## Inbox

At 361, `InboxScreen.swift:126–162,1169,1257` passes the result of `InboxRepository.currentEpisodes` straight to the content builder from both global and folder scopes. The repository at `InboxRepository.swift:230–247` first checks deletion and owning context, then status, dismissal and catalog state. Nothing suspends or mutates the array before the builder immediately repeats deletion, context and status checks. Use the same validated array for search, display, count and the candidate snapshot. Keep exclusions, the live guard before any persisted reads, lifecycle reloads and action-time revalidation. Removing guards on a retained selection would risk the old invalid-backing-data crash.

## Queue and observers

At 361, `SubscriptionRepository.swift:766–784,909–927` posts Queue changes after commit and awaits a sweep. The configured `DownloadManager.swift:468–478,686–695` also schedules a main-actor sweep on the same event. The setting defaults to true in `AppSettingsStore.swift`. A fake downloader without a registered observer could only measure the awaited call. The 361 refresh timing fixture explicitly disabled this policy.

Tag the existing notification with the process-local object identity of the downloader that will run the awaited sweep. Only that same manager skips its notification task. Preserve the notification name and nil object for Queue, Watch, Cloud and badge observers. Other managers, absent owners and unrelated user edits retain their own scans. The identity is never written to disk or sent to a server. Preserve recent downloads, corrected media replacement, Wi-Fi and retry gates and unchanged single-show catch-up. No global debounce or new transfer path.

At `FeedRefreshActor.swift:688,736–766`, early durable arrivals can wake Inbox and the final pass reconciles the store after repair writes. A status checkpoint counts successful work independently. An unchanged 200 still has one final Inbox signal. The [361 matrix](refresh-audit-361.csv) also shows one final broadcast after 29 save batches on the high-scale 304 pass. Unchanged responses can still enforce age and count rules. `CloudProjection.swift:683–696` consumes the catalog signal for previously imported state, and `SubscriptionsView.swift:411–419` distinguishes refresh completion from Inbox eligibility. Omitting the final signal based on zero additions could miss reconciliation. Keep it until an explicit summary covers removals, eligibility, recovery, partial saves and outbox work. Index observer wakes are not synonymous with rebuilds.

## Reproduction and interpretation

The host was the same Apple M3 Pro with 36 GB as the 361 audit. Use Xcode 27.2 (27B52), iOS 27.2 iPhone 17 Pro simulator, Debug and the existing navigation preview xcconfig. The staged probe is outside the app target. Run from a clean checkout of the source being measured. Use the same 362 scripts for 361 and 362. Set `TOOLS` to the absolute path of the 362 scripts/performance362 directory. Set `SIM` to the UUID of a dedicated disposable iOS simulator. Never target an existing user's install. Use separate output directories, keep other builds idle and wait for boot to finish.

```sh
OUT=$(mktemp -d)
python3 -B "$TOOLS/stage.py" "$OUT/source"
xcrun simctl bootstatus "$SIM" -b
xcodebuild test -project "$OUT/source/Earshot.xcodeproj" -scheme Earshot \
  -xcconfig "$PWD/config/NavigationPreview.xcconfig" -destination "id=$SIM" \
  -parallel-testing-enabled NO -derivedDataPath "$OUT/dd" \
  -only-testing:EarshotTests/LibraryUnplayedCountsTests/testMatchedWorkers \
  -only-testing:EarshotTests/SubscriptionRepositoryTests/testMeasureQueueScansAndInboxSignals \
  -only-testing:EarshotTests/DirectoryPodcastDescriptionServiceTests/testChartWorkByPage \
  -only-testing:EarshotUITests/EarshotUITests/testBlockedNonemptyLibraryCount \
  -only-testing:EarshotUITests/EarshotUITests/testLibraryAndInboxEntries > "$OUT/test.log" 2>&1
DATA=$(xcrun simctl get_app_container "$SIM" media.payown.earshot data)
cp "$DATA/Documents/entry362.log" "$OUT/entry.log"
python3 -B "$TOOLS/summary.py" "$OUT/entry.log"
```

Use `sweeps.py` with both build logs in 361 then 362 order. It checks the eight trigger/phase pairs and fails on unexpected counts. The harness seeds a new local pair of V14 stores with no CloudKit database and fixed dates, 384-character descriptions, one HTTP enclosure per ten and the first ten episodes eligible. No real files are transferred. The separate Queue test uses an in-memory app store, 500 downloaded rows, one arrival, automatic queued downloads on, Wi-Fi-only off, recent downloads zero, and a transfer stub. It calls the manual repository factory with toolbar, pull and foreground triggers, then a separate single-show route. The foreground trigger measures the repository contract, not OS background scheduling. The 100 ms drain occurs only in this diagnostic. Cold means first deliberate Library or Inbox selection after seeding and opening Settings. Startup work can already have mounted views. Warm means subsequent tab visits, not a disk-cache guarantee.

The UI test taps actual tabs, checks the first show is hittable, waits for the expected count label and checks Inbox content. The final Library visit enters Discover. All published count maps must contain the expected number of shows and sum. The app-clock trace uses monotonic milliseconds. A row appearance is an in-app readiness proxy. XCTest checks hit testing later. The worker interval includes scheduling through the publication guard. Settlement is measured from tab selection to the completed count map before assignment, not completion of a subsequent layout. The sample loop sleeps 20 ms and logs intervals over 30 ms. A maximum is a full sampled interval ending in that visit and may straddle its boundary. Zero means no sample exceeded threshold. XCTest hierarchy queries and host contention can inflate it. No sampler measures audible speech.

### Paired worker measurements

The [per-pass worker data](workers-362.csv) come from testMatchedWorkers on the candidate. The script copies the exact released loader into a disposable test target under a different name. Each build ran four times on identical committed identifiers in one process in order 361, 362, 362, 361, 362, 361, 361, 362. The first execution has a cache disadvantage. All dictionaries were equal. These are elapsed worker calls including dispatch, not UI or speech.

| Shows × episodes | First 361 / 362 ms | Median 361 / 362 ms | Median excluding each first pass |
| --- | ---: | ---: | ---: |
| 24 × 10 | 9.92 / 6.40 | 2.41 / 2.20 | 2.31 / 2.17 |
| 288 × 200 | 3152.74 / 59.85 | 3110.42 / 63.19 | 3068.10 / 66.07 |

On this large store, the median worker call is about 49 times faster. On the small store the absolute difference is too small to promise a perceived change.

### Queue and publication counts

The [scan records](sweeps-362.csv) show a second 501-row main-actor scan costing 9.10–9.50 ms after a new auto-queued arrival in 361. Changed toolbar, pull, foreground and single-show refresh each went from two scans to one, with a single transfer start in both builds. Total measured sweep times, including the transfer stub, went from 21.54 to 12.68, 19.20 to 11.15, 19.58 to 10.75 and 20.21 to 10.49 ms respectively. Each full refresh still had one status checkpoint and two Inbox notifications with an arrival, one with an unchanged 200. The unchanged full refresh did no Queue scan. The unchanged single-show path still ran one. The probe verifies cumulative transfer starts, not actual network completion or OS wake behavior.

### Discover

The chart route uses the existing 100-result preview fetcher, the actual Top Fiction navigation and three Load 25 more actions. `PodcastCategoriesView.swift:182–224` extends the visible prefix. `DirectoryPodcastResults.swift:32–111,272–327` builds the description task key, reuses a subscription index and prioritizes the first four feeds before loading the full visible prefix. `DirectoryPodcastDescriptionService.swift:34–62` deduplicates, retries failed requests and retains successful or missing values. A 25-item extension must not clear a previously spoken description. The navigation test checked the final sentinel. The UI paging run did not enable VoiceOver. It cannot measure live RSS latency or native rotor traversal.

Separate chart test using 288 synthetic subscriptions, deterministic successful feed descriptions, 58 matches among the first 100 and no external services. Elapsed milliseconds are single observations. Description work includes task scheduling and two merges.

| Visible | Matched | Cumulative stub requests | Index and lookup ms | Description and merge ms |
| ---: | ---: | ---: | ---: | ---: |
| 25 | 25 | 25 | 2.212 | 0.930 |
| 50 | 50 | 50 | 0.409 | 0.435 |
| 75 | 58 | 75 | 0.424 | 0.617 |
| 100 | 58 | 100 | 0.425 | 0.852 |

In the separate existing Discover benchmark, Inbox to search took 3.157 s idle and 4.097 s with refresh held. Top Fiction to the first hittable row took 3.215 s and 3.160 s respectively. These XCTest intervals include automation and idle waits. The first chart key calculation was around 0.1 ms, with the 100-result key under 0.3 ms in the initial runs. Key creation and a second request for already successful descriptions do not account for the large pauses. Hierarchy snapshots were expensive as pages grew. Avoid changing pagination, first-four prioritization, error retries or VoiceOver focus delays until real-device evidence isolates a cause.

## Regression and rollback ledger

The local branch is `codex/refresh-362`. Revert individual product commits if their domain regresses. There is no schema, store migration, settings or project file change.

| Local commit | Purpose | Rollback trigger |
| --- | --- | --- |
| 4c3207ec | Guard and directly compare the Library relationship ID where supported | Mismatched totals, a missing previously visible show, failed store translation without recovery, or a repeatable new focus regression |
| 5a5a5122 | Reuse the current Inbox array | Stale, excluded or deleted items appear, or bulk actions target the wrong membership |
| be04f41f | Suppress only the matching manager's observer scan | A queued download fails to start or waits incorrectly, or a separate observer loses its signal |

The 361 release, including Download All and speed editing, remains an ancestor. No change to the playback save path, OPML, live cloud configuration, navigation defaults, spoken strings, rotor definitions, entitlement checks or Watch code. The UI test staging helpers are outside all application targets. See the [tester checklist](362-tester-notes.md).

### Unit and integration results

On the iOS 27.2 simulator the full EarshotTests run used the navigation preview config, serial testing and the two flags below. It executed 3,079 cases with 33 skipped and two failures. Both failing tests passed unchanged on targeted reruns. This is not a single all-green suite.

```sh
TEST_RUNNER_RUN_CLOUD_PROJECTION_SCALE=1 TEST_RUNNER_RUN_QUEUE_LOOKUP_SCALE=1 \
xcodebuild test -project Earshot.xcodeproj -scheme Earshot \
  -xcconfig "$PWD/config/NavigationPreview.xcconfig" -destination "id=$SIM" \
  -parallel-testing-enabled NO -only-testing:EarshotTests ONLY_ACTIVE_ARCH=YES
```

- Repeated cloud tombstone reconciliation took 5.715 s against 5 s in the concurrent run. The standalone selected cloud scale test passed the same bound. The test includes 99 shows, 948 tombstones, a 12,000-episode show, folders and a durable projection. Treat the miss as a reason to monitor contention. No thresholds changed.
- ListeningPlacesEventJournalTests source inventory reported an extra worktree directory on every key because Xcode compiled under `/tmp` and file enumeration resolved `/private/tmp`. Passing a fully qualified project argument alone did not fix it. Untouched committed build inputs extracted under DerivedData passed the exact same test. No playback writer was added.
- Three additional opt-in tests passed separately. A 45,436-episode show kept 100 published models and fetched selection IDs in 0.041 s. The badge cost diagnostic passed. The large-library memory profile used 288 × 200 rows. Its synthetic legacy full fetch took 1,133 ms. The legacy unbounded and bounded recent-download simulations took 6,137 and 301 ms. These are separate diagnostic operations, not additional time claimed for the candidate. Flags were TEST_RUNNER_RUN_EPISODE_LIST_SCALE_DIAG, TEST_RUNNER_RUN_BADGE_DIAG and TEST_RUNNER_RUN_LARGE_LIB set to 1 with TEST_RUNNER_RUN_LARGE_LIB_SCALES=288 and TEST_RUNNER_RUN_LARGE_LIB_EPISODES=200.
- The other 30 skips cover optional diagnostics, reset measurements, exact historical fixtures, isolated hosts, special low-space conditions and private store copies. No real user store was used. Existing tests covered partial saves, automatic/manual overlap and cancellation, stale failures, Feed Repair, cloud reconciliation, folders, previously played, expired, orphaned, read-only and reassigned episodes, Wi-Fi gating and single resume, playback, ordering, downloads, OPML and the optional navigation paths.
- The staged blocked-count simulator journey passed twice. Example monotonic times relative to the position check in the combined run were 0 ms unchanged revision, 288 ms held one, 585 ms confirmed zero, 1,892 ms next focus, 1,907 ms old result released, 1,908 ms old result rejected and 5,379 ms restored one. There is an intentional three-second observation window before restoration. This sequence verifies ordering under simulator automation. It does not establish a physical focus latency or timing of speech.

### Accessibility

Run `python3 -B scripts/accessibility/run.py all` for the repository gate and `python3 -B scripts/accessibility/run.py audit` from 361 for comparison. These use fresh iPhone 17 iOS 27.2 simulators with default navigation. The runner retains its historical 351 test label and build setting. It compiles the calling checkout's sources. Native audit failures remain enabled.

Both builds reported the same 20 native findings, matched by screen, category, detail and available label. There were no new categories or additional occurrences. These six screen audits still fail. The Player audit passed. Existing findings deserve review independently from performance work.

| Screen | Clipping | Partial Dynamic Type | Contrast |
| --- | ---: | ---: | ---: |
| Downloads, Inbox and Queue | 1 each, native search fields | 0 | 0 |
| Library | 1, Personal Audio | 0 | 0 |
| Episode list | 3 | 3 | 3 |
| Settings | 3 | 3 | 1 |

Additional preview-config journeys passed on the uninstrumented committed source. These included Hide caught-up podcasts and reentry, recovery from a failed feed with no new episode, Library placement labels, Discover idle and held refresh, filtered selected Queue nested return, and Library VoiceOver return. The latter reported Discover podcasts as a button, then a heading, then the originating button again. These measurements did not exercise a physical phone, live CloudKit account, audio transfer, OS-scheduled wake or installation via TestFlight.

The complete accessibility runner executed 149 logic tests and 59 UI tests. The first run passed all logic tests and 46 UI cases. Seven speech cases returned no initial simulator utterance for episode details or Queue headings. All seven passed unchanged on a warmed simulator with TEST_RUNNER_EARSHOT_SPEECH=1. Six audit methods still returned the 20 findings above. All 22 interaction journeys passed on the initial run, including both detail-return controls, global and folder Inbox, changed-feed routing, Settings during refresh, OPML, player and Feed Repair. The 16 non-audit surface tests passed. Do not interpret this as a clean accessibility audit.

The [case ledger](regressions-362.csv) includes the unchanged 361 native control, 362 UI suite, warmed retry, preview-config journeys, staged stale test and 26.0 compatibility checks. The warmed retry also passed five interaction tests covering Inbox batch count, removed podcast and folder membership, and Library actions, selection and settings during held refresh. It ran on an iPhone 17 Pro simulator after earlier UI work rather than the fresh iPhone 17 from the primary runner. The original failed utterance requests remain in the ledger. Session warm-up, host contention and simulator model are confounders. There is no evidence here that changing production speech timing would help.

## Device verification and remaining work

Use the [short script](362-tester-notes.md). For a timed comparison, use matched library and settings across 361 and a separately authorized candidate. Record the OS, hardware, approximate show count, whether Library was already mounted, network type, download policy and whether playback was active. Keep a cold control without refresh. Repeat Inbox → Settings during refresh before and after visiting Library. Repeat the final swipe sequence just before and just after refresh clears. For the blocked-result scenario use the simulator gate for ordering and a real one-unheard show on the phone for announcing and focus.

Keep distinct timestamps for input, first responsive row, app focus change, any announcement request, refresh status end and the next actually audible word. If a screen recording cannot establish one of these, mark it unknown. Use only consented synthetic content. On supported hardware compare the app's existing LibrarySnapshotLoad, InboxReload and WholeRefresh intervals with main-thread hangs and SwiftUI updates. Check Xcode support for the device OS before Instruments capture. A local scheduling sample cannot establish whether a user heard speech.

1. Repeat cold and warm Library and Inbox on hardware. Measure time to a usable row and speech independently. Investigate any prolonged interval before the count worker starts, even if the actual count is fast.
2. Profile the still-active render of Inbox candidates on other tabs, including after cached navigation. Validate membership, selection, focus and detail reentry before gating work on visibility. Preserve the post-save reconciliation broadcast until catalog and status consumers have separate evidence.
3. Recheck Top Fiction at 25, 50 and 100 results during refresh with VoiceOver descriptions on and off. Isolate accessibility hierarchy construction from live RSS waits. Preserve retry, sorting and native Back behavior.
4. Retest the cloud watchdog under contention. Investigate the unchanged six native accessibility findings separately with approval for UI changes. Do not infer that the speed-edit optimization fixed delayed speech. Keep unrelated Queue cleanup and native Headings rotor reports separate unless time evidence links them.
