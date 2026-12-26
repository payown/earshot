# Rapid Inbox navigation and reconciliation on Earshot 364

Reproduce this historical experiment in the [original diagnostic checkout](release-366.md#reproduction).

## Physical evidence

The [previous work](active-364.md) reduces hidden work during refresh. Michael still reported severe sluggishness on the physical 1.3.2 (364) preview, built from ae8e08b1. The later candidate at 6811d243 has not been installed. Physical acceptance remains open.

Three coordinated recordings attached to Earshot only using Xcode 27.2 on iOS 27.3. For a separately authorized retest, verify the connected device has a unique name and match its running Earshot PID again. Use the Blank template with Time Profiler and Hangs only (100 ms threshold), attach by PID with the device selected by name, and never launch the app through the profiler. The first UDID-based attempt failed to resolve the running process, consistent with [Apple's documented attachment issue](https://developer.apple.com/documentation/xcode-release-notes/xcode-27_3-release-notes) 191118993. No screen, audio, personal library content, system recording or raw traces are included.

To analyze a local recording, verify the time bounds with `xctrace export --toc`. Use `xctrace triage --process` scoped to the verified process with `--style hangs --limit none`. Use `xctrace show` on its process track with `--calltree Profile --format markdown --arrange-columns '# Samples|...|Library Name|Symbol Names'`. Use tree level and thread roots, count inclusive samples once per matching path, and restrict windows by start and end nanoseconds. A row includes descendants, so the columns overlap. CPU samples measure neither gesture counts nor audible timing.

| Route | Trace seconds | Main samples | Main samples/s | Focus movement | EpisodeRow.body | Label getter | Inbox membership | Reconciliation worker |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Hands-off Settings | 6.40 | 113 | 18 | 0 | 0 | 0 | 0 | 5,775 |
| Mixed route | 41.31 | 31,845 | 771 | 45 | 5,513 | 2,067 | 2,059 | 35,774 |
| Inbox only | 46.41 | 11,238 | 242 | 4,514 | 36 | 7 | 8 | 0 |

- The hands-off run included feed pipeline, apply and save work even though the visible check was reported finished. Of 6,623 samples, 657 worker samples matched refresh paths. The worker reconciliation paths included 3,249 under remote listening history. Hangs triage reported no data.
- The mixed run had 75 flagged intervals. The longest (1.402 s) involved a scene update around the estimated cue. In the last 13.31 s, 59 brief intervals totaled about 7.13 s. In that window 2,452 main samples included row construction, 903 label construction, 882 membership checks and 11,814 worker samples scheduled reconciliation. Across the full run 27,329 worker samples included applying active subscriptions, 13,675 pending unfollow checks and 6,339 identity repair. Similar view work occurred before the cue. There was a sampled background skip and no firm evidence of active manual feed processing in the late window. Michael reported reproducing the slowdown when rapidly flicking in Inbox, but this specific focus-movement frame was absent from the late window. Exact gesture overlap is unknown.
- The separate Inbox run used a different process. Michael did not experience the issue during about 30 s of rapid flicks without a manual refresh. The single 305 ms delay preceded the cue. The central 25 s contained 3,510 samples in the accessibility move-focus path and zero sampled membership checks. No sampled feed or scheduled reconciliation paths. This control cannot establish that sync caused the difference or exclude suspended work.

## Reproduction on the isolated simulator

The clean starting point was 6811d2436774708d1791f73aa7d55d645d010ba0 on codex/post362-bottlenecks. Xcode 27.2 (27B52), iPhone 17 Pro simulator, iOS 27.2. Use a dedicated test simulator only. The scripts extend the previous disposable 364 harness. No personal stores, CloudKit connection, production network, downloaded media or real account are needed. Cloud means the real reconciliation actor reading a separate local SQLite projection with CloudKit disabled. The actor is invoked once and does not start a live account observer.

The fixture seeds 288 followed shows, 57,600 episodes and 2,880 Inbox candidates, plus 576 unrelated settings. It supplies 288 remote subscriptions matching the local fields, 576 remote position updates and 1,152 distinct listening sessions. Matching subscriptions exercise pending-unfollow and identity-repair checks. Separate regressions exercise genuine pending records, removal, aliases and real metadata changes. The manual Library toolbar check uses the same 250 ms parsed-feed stub as the prior run with one arrival per show. The four launches exercise sync, both jobs, feed checks alone and neither. Each launch gets fresh temporary stores.

The test warms Inbox, returns to Library, optionally checks feeds, then opens Inbox. The second Inbox selection starts reconciliation on the two sync routes. Each launch enables the simulator VoiceOver service, issues 46 sequential moves with no artificial delay, enters at least five distinct episode rows, and alternates directions. It then visits Settings and Library and verifies a hittable row on return. The service imposes its own latency. These are the fastest sequential calls in this test and cannot reproduce an individual listener's speech rate. The delayed sync variant uses 64 moves and starts the worker 13 seconds into the Inbox visit to isolate traversal among episodes.

Entry includes tab work and service setup. The moves window spans the first call through the last return. The subscriptions window spans the first through last under-gate subscription application. Trial runs from the second Inbox selection until the third, overlapping those windows. Timings use simulator uptime. A focus event may refer to any target during a move. A missing event does not establish lost speech. A detached task samples main-actor wait approximately every 100 ms plus delay. Counts include body and label getter evaluations, not actual utterances or distinct rows. Counters, XCTest and Debug overhead perturb durations. Repair intervals include scalar reads and should not be added together.

### Running the diagnostic

From this worktree, set SIM to the dedicated iOS 27.2 simulator identifier. This installs the instrumented test app only on that simulator. Use a new directory each time. Run the same commands for each source. Add `--364` to staging to restore the original product files, `--candidate` for the preceding candidate, or neither for this fix. Add `--mid` to **both** Python commands for the delayed run. For the two historical versions omit `--require-clean` to collect every row before trying the assertion. Each successful XCTest must run to completion before reporting. No product code records these counters.

```sh
set -e
RUN="$(mktemp -d)"
python3 -B scripts/inbox364/stage.py "$RUN/source"
xcodebuild test -project "$RUN/source/Earshot.xcodeproj" -scheme Earshot \
  -xcconfig "$PWD/config/NavigationPreview.xcconfig" -destination "id=$SIM" \
  -derivedDataPath "$RUN/dd" -parallel-testing-enabled NO ONLY_ACTIVE_ARCH=YES \
  -only-testing:EarshotUITests/EarshotUITests/testInbox364Matrix > "$RUN/run.log" 2>&1
xcrun simctl bootstatus "$SIM" -b
DATA="$(xcrun simctl get_app_container "$SIM" media.payown.earshot data)"
cp "$DATA/Documents/entry362.log" "$RUN/events.txt"
python3 -B scripts/inbox364/report.py "$RUN/events.txt" "$RUN/run.log" --require-clean
```

The numeric log appends. The reporter matches the process boundaries to the XCTest clock. All columns with time values are milliseconds except seconds. Calls count by start time, including crossings. Feed overlap uses the first progress callback through the result, sync overlap the coordinator call through its return. The row subset uses only calls returning an episode label. A progress or completion utterance is outside that subset. The reported p95 uses nearest rank. Save notifications include all observed contexts. The narrower subSave counter records the final save branch for each active subscription. Intent row counts are instrumented in the delayed run only. Timings can include scheduling delays, store waits and concurrent work. They do not isolate lock ownership or count SQLite statements.

## What the controls establish

The staging comparison restores product files from ae8e08b1e2f11006dd399b8470852142a9ba2fcb for the 364 control. Both historical versions passed the four-launch XCTest and delayed traversal. Both failed the separate no-redundant-save assertion with 288 matching subscriptions and 288 final writes. On 364 the first four sync-only calls and three combined calls started during the subscription stage, before any returned episode label. A long entry call alone would not have reproduced the reported row traversal. Delaying the same sync work put 51 episode calls inside the 364 subscription stage.

The earlier ded901fb change already removed the repeated row work in the delayed candidate control. The fresh cloud pass still dirtied matching models. The coordinator assigns the complete projected subscription before checking for a change and deciding whether to save. A false value comparison for “changed” and a dirty SwiftData context can coexist. In a separate three-show regression the old code saved three times for one real Inbox change and six times cumulatively after the identical second pass. Reading pending unfollows also materialized 580 settings per active feed, including all 576 unrelated fixtures.

### Scope of the additional change

- Build the existing projection value once, take the later of the local and projected feed marks, and compare with the captured local value before assigning any fields. Keep the exact stored URL check to preserve normalization and approval revocation. The same comparison applies to the later merge pass. There is no new cache across suspensions.
- Filter pending intents by their existing prefix at fetch time. Still verify the prefix, UUID, canonical feed and token ordering in Swift. Still read under the per-feed gate. Do not reuse a stale snapshot across an unfollow or a concurrent identity change.
- Continue gap tracking, identity repair, insertion, catalog promotion, activation markers, rollback, dirty-context saves and post-save Inbox scope notifications. No new flag suppresses saves. No change to UI observation, focus, strings, gestures, download policy, playback, queue ordering, Watch, navigation or the schema.
- With the change, the focused XCTest observed one write across both passes and verified the fresh local exclusion and both stores' high-water marks. The pending-intent test passed before and after, including a pending insertion, a pending deletion, malformed token, canonical alias, separate namespaces and a fresh read after save.

### Delayed sync during episode traversal

Each row uses the subscription window only. The three runs completed 64 moves each, including 59 returning episode labels. In the window every returned label was an episode. All 288 active decisions were equal in all three passes. The settings column counts model results, including repeats.

| Source | Seconds | Moves | Call p95 ms | First focus p95 ms | Main waits >100 ms | Body / label each | Checks | Subscription saves | Settings rows | Intent ms | Repair ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 364 | 41.054 | 51 | 2291 | 1120 | 31 | 32,900 | 155 | 288 | 167,040 | 5452 | 24809 |
| 6811d243 | 10.379 | 21 | 512 | 6.94 | 0 | 0 | 0 | 288 | 167,040 | 1060 | 6994 |
| Additional fix | 9.183 | 18 | 523 | 7.26 | 0 | 0 | 0 | 0 | 0 | 113 | 7233 |

Two of 51 overlapping moves on 364 had no matching focus event. All 21 and 18 in the candidate windows did. The longest 364 episode call took 2536 ms. Comparing the two candidates, the newer change removes 288 unnecessary saves and 167,040 materialized settings, with slightly higher p95 call and focus times in this sample. The original improvement in rendering belongs to the earlier work. Across all 64 moves each candidate still had one main wait over 100 ms outside the subscription window. The new run retained three save notifications and one Inbox invalidation in the overall trial as the other work proceeded.

### Remaining costs

The repair stage still scans scalar podcast metadata per locked feed to discover legacy aliases and duplicates. The new delayed pass spent 6.84 s in those nested reads. The coordinator refreshes clean contexts under each gate. A precomputed winner list could silently miss a fresh follow, tombstone or alias. The remote episode state and listening history phases took another 3.91 and 3.88 s. History sorts by modification date and session ID before and after deduplication. These total phase times cannot identify the cost of comparisons alone. No change to the repair scan, comparator, history winner selection or gate is justified by the focus timings here. A follow-up could separately time URL-only reads and stable value sort keys, with cross-context insertion and alias tests.

### Four-way comparison on entry

Product commit `5684c80f227019558bc5c544882eb09381c0377e` includes both changes and both unit tests. All three versions used the same four routes, 46 moves per route. [The aggregate CSV](inbox-364-reconciliation.csv) includes all windows, calls overlapping each job, durations of worker phases, entry, tab switches, publication and focus counts. "Entry" timing in the CSV selects the four-way experiment, while "entry" in the phase column selects the pre-movement part of a trial. The table below uses the moves phase only.

| Source | Jobs | Call p95 ms | Max ms | First focus p95 ms | Main wait p95 ms | Max wait ms | Checks | Row bodies |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 364 | None | 530 | 532 | 51 | 2.87 | 9 | 0 | 0 |
| 364 | Feed | 769 | 774 | 194 | 72.65 | 106 | 44 | 8,800 |
| 364 | Sync | 2254 | 2304 | 58 | 90.14 | 154 | 77 | 15,563 |
| 364 | Both | 1526 | 2372 | 272 | 101.09 | 171 | 87 | 17,700 |
| 6811d243 | None | 529 | 538 | 57 | 1.14 | 7 | 0 | 0 |
| 6811d243 | Feed | 531 | 757 | 62 | 3.05 | 186 | 1 | 200 |
| 6811d243 | Sync | 777 | 1577 | 233 | 5.64 | 23 | 0 | 0 |
| 6811d243 | Both | 525 | 765 | 72 | 3.49 | 160 | 2 | 300 |
| 5684c80f | None | 520 | 533 | 46 | 0.75 | 13 | 0 | 0 |
| 5684c80f | Feed | 515 | 534 | 62 | 3.62 | 241 | 1 | 200 |
| 5684c80f | Sync | 524 | 541 | 54 | 1.29 | 144 | 0 | 0 |
| 5684c80f | Both | 524 | 779 | 60 | 4.28 | 160 | 2 | 300 |

- On 364 the feed-only and sync-only routes each caused work during navigation. The combined route had 19 moves starting during both jobs, then 31 on 6811d243 and 25 on 5684c80f. Active overlap and host scheduling varied. Each 364 sync route had two calls without a focus notification. All calls on both candidates had at least one.
- Both feed routes on all three versions reached 288 progress calls, 288 durable insertions and zero failures. With both jobs, trial saves were 324, 325 and 36 respectively. The small variation outside subscription writes is why the regression targets the precise save branch. No Queue-change notification or queued-download sweep in these trial windows. This setup does not exercise active download transfers.
- On each candidate, combined move 43 (zero-based 42) returned the completion message between episode moves. Its 765 / 779 ms included the longest call of each run. The longest episode label calls in those two runs were 525 / 524 ms. This is an unresolved competing utterance. No announcement delivery, wording or focus policies were changed.
- The additional change reduced writes consistently. It did not produce uniformly lower latency. The new feed-only maximum main wait reached 241 ms. The combined trial included a 584 ms wait outside movement and even idle tab transitions reached 449 ms. The feed-only control does not run this sync pass. A single run per condition, variable job overlap and the service's roughly 0.5 s idle calls limit inferences about fast physical flicks. The measurements do not establish a persistent backlog after refresh.

## Physical acceptance still required

The phone-only 1.3.2 (364) and TestFlight 362 remain unchanged. No new phone use, install or release is part of this synthetic follow-up. The original report concerns checking while interacting, with apparent self-recovery. The later Inbox-only control felt normal. Neither candidate has physical acceptance. The simulator calls measure accessibility service interaction with the built app. They do not measure audible speech onset, exact human flick cadence, native rotor behavior, radio or CloudKit scheduling. Playback stops, grouped Queue headings and reverse rotor traversal, the separate intermittent freeze reports and the prior 20 native audit findings remain independent.

For a separately approved device preview, record the build, keep speech rate and audio route fixed, and use the same tabs and gestures each time. No titles, account details or listening history are needed.

1. With no visible check, open Inbox and alternate rapid right and left flicks across several episodes for 15 seconds. Note whether focus keeps up and separately whether speech starts promptly.
2. Choose Library, Refresh library, then Inbox immediately. Repeat for 15 seconds while checking. If time permits, switch to Settings and back to Inbox. Record the approximate time of any delayed response, missing focus, interrupted label or lost place.
3. Continue flicking through completion and for five seconds afterwards. Did the completion announcement interrupt the label, did focus move, and did responsiveness recover without leaving the app? If the check finished before traversal, mark the overlap unknown.
4. Only if separately coordinated, repeat with a short app-only Time Profiler and Hangs capture on the same device and running process. Mark approximate start, refresh, first delayed gesture and recovery against the capture clock. Compare a quiet traversal to a busy one, including any reconciliation during either. No screen, audio or personal library capture.

## Verification and rollback

The uninstrumented build used the Earshot scheme, NavigationPreview.xcconfig, the same simulator, ONLY_ACTIVE_ARCH=YES and parallel testing disabled. The product commit ran all EarshotTests and the same 10 UI selectors listed in [the preceding verification](active-364.md#local-verification-and-rollback). No checks were removed or weakened.

The unit run completed 3,090 cases in 256.16 s. There were 3,055 passes and zero failures. Comparing test names to the previous run found the same 35 skipped cases, no omissions and just the two new passes. CloudProjectionCoordinatorTests completed 116 cases with two opt-in skips. All 13 IdentityRepairServiceTests passed. All six disposable UI experiments also passed, for 552 entry-route and 192 delayed service calls in total. The two original versions failed the targeted save assertion on both timings. The new version passed both, including the delayed intent row assertion. Restaging after the runs changed only a line break in a temporary timing probe on the entry routes to avoid a Swift warning.

All 10 UI cases passed with zero skips in 408.95 s. The Queue removal and mark-played sequence including fixed waits took 8.33 s idle and 8.26 / 8.28 s during held checks. The survivor remained after settlement. This selection covered Inbox scope and selection, row stops, Queue safety, return navigation, tab progress, Settings interaction, experimental navigation editing and VoiceOver tabs. The full UI suite, Watch runtime and other OS versions were outside this pass.

Three opt-in synthetic cases from the normal skip set passed separately in 57.92 s. To repeat, prefix the uninstrumented xcodebuild test invocation with `TEST_RUNNER_RUN_CLOUD_PROJECTION_SCALE=1 TEST_RUNNER_RUN_QUEUE_LOOKUP_SCALE=1 TEST_RUNNER_EARSHOT_AUDIT=1` and select only these three tests. The standard simulator test host reported CloudKit NoAccount diagnostics. No signed-in sync or private library was used. The instrumented projection itself disables CloudKit.

- CloudProjectionCoordinatorTests/testLargeMigratedLibraryFirstProjectionAndFolderReadStayBelowWatchdog kept 99 subscriptions, 948 tombstones and 53,944 episodes. First and repeat reconciliation took 3.168 / 3.087 s against the unchanged 5 s limits.
- CloudProjectionCoordinatorTests/testRemoteQueueLookupAcrossLargeDiskCatalog resolved 300 keys in a 30,000-episode store in 10–13 ms per batched pass, with the same results as individual lookups.
- ScaleDiagnosticTests/testImportAndRefreshAudit imported 50 synthetic feeds, refreshed 50 successfully and preserved the order of 500 queued episodes on each of three passes. Refresh times were 368, 349 and 347 ms.

To back out only this follow-up, revert `5684c80f227019558bc5c544882eb09381c0377e` on the isolated branch. This restores the previous persistence code and removes its two new tests. The diagnostic scripts and evidence are separate and can be reverted independently. No migration, settings reset, reinstall or data rollback is needed. Earlier Inbox, playback and refresh fixes remain in place. No deployment, version, tracker, workflow or distribution changes were made.
