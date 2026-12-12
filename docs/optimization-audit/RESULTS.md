# Verification results

December 11, 2026. Use the [baseline and commands](BASELINE.md) and [findings register](AUDIT.md) together. The six addressed findings cover two correctness defects and four reductions in work. The data support specific speedups. They do not demonstrate a faster end-to-end tab switch.

## Library and Watch performance

Optimized Debug, no coverage, simulator. Five observations per operation. Time values are medians in milliseconds. The paired phone runs used the same binary with only the test's sort comparator selected by environment. The old algorithm remains available in tests. For input fetched in stored-title order the old and new display-name sort times were as follows.

- 10 shows, 0.142 to 0.106.
- 50 shows, 2.035 to 0.380.
- 100 shows, 5.541 to 0.792.
- 250 shows, 4.507 to 1.481.
- 300 shows, 5.239 to 1.739, down 67%.
- 500 shows, 9.128 to 2.926.
- 1,000 shows, 24.271 to 5.896, down 76%.

A separate 1,000-show unsorted test with articles gave 173.411 to 9.553 ms wall time, down 94.5%, and 174.224 to 10.128 ms CPU time. Peak physical memory medians were 24,529 and 24,480 kB. Both reported zero logical writes. The [XCTest performance tests](https://developer.apple.com/documentation/xctest/performance-tests) pair [monotonic clock time](https://developer.apple.com/documentation/xctest/xctclockmetric) with CPU, storage and memory to check whether wall-time changes coincide with reduced CPU work. Physical memory deltas were noisy. No memory savings claim.

Watch Series 10 simulator, watchOS 26.5, 100 shows and 1,000 eligible episodes. Local projection reconciliation took 492.50 before, 491.52 with the Queue fix alone and 41.33 with the indexes, down 91.6%. Inbox membership took 42.85, 43.19 and 1.42 respectively, down 96.7%. This measures in-memory application of synthetic phone data. Network transfer, real Watch battery and real CloudKit were outside the experiment.

## Other operations and controls

- Candidate mixed history at 300 shows and 30,000 episodes gave 114.39 ms for a background Inbox ID snapshot, 4.20 for Queue, 8.72 for the first page and 8.40 for a search within one 100-episode show. Resident test process size was 346 MiB. At 1,000 shows and 100,000 episodes these values were 344.12, 12.63, 19.22, 23.59 and 375 MiB.
- With the legacy comparator selected, the unchanged Inbox snapshot measured 99.31 and 914.86 ms at those two scales. A preliminary candidate run recorded 277.82 and 633.97 ms for those two Inbox snapshots. Different test order, host activity and store warmth can dominate these comparisons. No Inbox query changed on iPhone. Neither run measures screen or speech latency.
- Three repetitions per comparator run. Median 500-item Queue add took 254 to 250 ms. The 50-show OPML import took 830 to 1,051 ms and its subsequent fixture refresh took 454 to 490 ms. The runs verified order, counts and no duplicate episodes. These unchanged paths show substantial variability and merit separate profiling.
- Before the artwork change, 20 overlapping visits produced 20 loader calls. The regression test now observes one call while suspended, then a retry after nil. Review tightened the test to use bundled audio and wait for the first in-flight load before issuing 19 more. The older count came from the initial reproducer. Loader calls give no direct byte or energy estimate.
- The stale Queue test first failed with a restored position of 3. After the change the episode stayed absent. Legacy duplicate tests independently check newer removals, moves of retained entries and undated queued copies in a fresh context. Offline and interrupted refreshes kept both Queue entries, dismissal flags and 45-second positions after reopening the context.
- The approved synthetic Listening Places fixture originally generated 388 and 624 bytes of replacement data on the second and third unchanged preparations. A device-only GUID collision bypassed filtering whenever the prior snapshot did not contain the ID. No production folder was accessed. The fix checks new and retained identities in one pass. With excluded shows and new candidates, even the first snapshot must now scan for private matches in 256-row pages. A fully colliding export may pay that cost on every attempt. The test's inspected-count field excludes this work. This is a correctness tradeoff.

## Extra stress tests

Optimized Debug iOS 27.2. The first three-test stress run passed pagination and the memory probe. The projection test failed both duration assertions. No timeout was changed.

- With 45,436 episodes under one podcast, the list published 100 models and retained that count while resolving 45,436 IDs in 33.4 ms. The whole test took 388.7 seconds including seeding. A two-second process sample while preparing the fixture found all 89 sampled test stacks in relationship assignment or insertion, EpisodeListDataSourceTests.swift 25–26. Keep that setup cost separate from interaction timing.
- The separate 300 by 100 legacy memory diagnostic fetched all episodes in 585 ms and sampled 656 to 675 MiB resident memory, then 676 MiB after resolving 900 Inbox entries in 77 ms. Resolving 30,000 IDs individually took 3,206 ms versus 318 ms with the existing ten-per-show cap. One sample in a reused test process. These are deliberate comparison paths from an older investigation. No new optimization credit.
- The isolated temporary stores contained 99 subscriptions, 948 tombstones and 53,944 episodes. Both reconciliation passes preserved folder membership and record counts. With other simulator work underway they took 7.873 and 7.203 seconds. The standalone repeat took 4.339 and 4.161 seconds, passing the unchanged five-second limit. These are individual passes. The measured interval excludes subsequent folder inspection. See PERF-018.

## Navigation, launch and accessibility

Debug iOS 27.2 simulator, 288 shows. Three-cycle medians in milliseconds, baseline then candidate then a second candidate run. These include UI automation, idle synchronization, polling and assertion time. Several runs overlapped other simulator activity.

- Launch to first known Library button, 7,614 to 8,364 then 8,776. First launches were 9,353, 8,364 and 11,849 respectively.
- Background activation to that button, 2,629 to 2,841 then 3,051.
- Inbox to known episode, 3,785 to 4,021 then 3,930.
- Settings to Playback control, 3,620 to 4,045 then 4,044.
- Queue to navigation bar, 3,534 to 3,803 then 3,763.
- Library to known button, 3,699 to 4,703 then 4,059.
- Episode list to navigation bar, 1,807 to 2,273 then 2,218.

Candidate automation medians were slower. The sub-500 ms navigation goal remains unverified. Following Apple's [launch analysis](https://developer.apple.com/documentation/xcode/reducing-your-app-s-launch-time) and [metrics guidance](https://developer.apple.com/documentation/xcode/performance-and-metrics), measure system launch separately from identifying a usable control. The candidate seeded XCTApplicationLaunchMetric reported 13.003, 3.533, 3.438, 3.819 and 3.606 seconds, median 3.606. Large variation and the injected seed prevent inference about normal cold or warm production launch.

The VoiceOver automation service took four forward moves to reach per-show settings. Idle totals were 2.050 to 2.071 seconds, held refresh 2.067 to 2.056 and settled 2.064 to 2.066. A held refresh simulates pending work. It does not drive real simultaneous transfers. A preliminary automation service failure and off-screen Settings probe were retried on a clean destination with a visible Playback target before comparing. Neither actual speech onset nor rapid physical flicks were measured.

Time Profiler with the SwiftUI instrument during the service scenario captured a 486.4 ms busy microhang at 92.2% main CPU in a 10.60-second baseline window. One separate EpisodeListInitialPage signpost took 1.63 ms. A 10.57-second candidate capture had no hang rows. Different windows, incomplete symbols and no usable SwiftUI update table preclude attribution or a resolution claim. The full SwiftUI template could not run its Hitches instrument on this simulator.

The first default audit stopped at near-threshold contrast before changes and partial Dynamic Type support after. Splitting navigation from the audit and continuing through failures exposed 12 issues in one candidate test. One partial Dynamic Type flag, two clipping flags, eight near-contrast flags and one contrast failure remain unfiltered. A second reviewer confirmed the truncated Library heading at maximum accessibility size. Personal Audio wrapped with all letters visible in that capture. Five ordered tabs, named toolbar controls, the Personal Audio count and the first show's title, count and author remained available in the hierarchy at both sizes. The simulator cannot establish physical speech, focus or visual acceptance.

## Historical build 331 report. Add Podcasts after unlock

A tester reported five to ten seconds of VoiceOver lag shortly after unlocking in a folder’s Add Podcasts sheet. Refresh completion was a hypothesis. This check used the audit branch based on build 328. Build 331 itself was unavailable for this experiment. It does not establish the cause or contradict the physical report.

One paired Debug test on the iOS 27.2 simulator passed. The existing screenshot fixture used two bundled shows plus 298 generated shows, ten episodes per synthetic show and the one-member scope folder. Use Library, Folders, Scope test folder, Folder options, Add podcasts. Check the Our Perspective toggle, press Home, wait two seconds and reactivate the app. In the second run tap Refresh library first, enter the same sheet, then press Home about 30 seconds after the tap. The existing held feed delays its first response for 35 seconds. Temporary local markers recorded active scene entry and return from the refresh after Library reload. The UI runner polled existence and hittability with a 400 ms pause. Timing uses system uptime in seconds. The temporary instrumentation and count override were removed. No review build or phone was touched.

- No-refresh control. Activation requested at 298304.953. Scene active at 298306.730. First positive row check returned at 298307.133, 403 ms after active. Four of four checks were positive. No refresh completion was expected or logged.
- Held refresh. Activation requested at 298351.494. Scene active at 298351.906. First positive row check returned at 298351.951, 45 ms after active. Refresh completed at 298355.876, 3.970 seconds after active. The query spanning completion ran from 298355.305 to 298355.965, lasting 660 ms. All 21 checks through 298364.173 were positive.
- Both initial queries began before the active marker. The numbers measure observed return times including automation. A Release build was compiling on the same host. No five-to-ten-second gap appeared in row checks. There was no real lock or unlock, speech recording, VoiceOver gesture timing or real network in the controlled refresh. Physical VoiceOver lag remains unverified. Keep this report separate from PERF-006.

## Test record

Counts below overlap. Each line describes an invocation or pair of equivalent invocations.

- Standard unsigned Debug phone suite on iOS 26.5 before the final Listening Places fix, 3,015 executed, 38 skipped, 2,977 passed, zero failures. Baseline used iOS 27.2. Skips include OS-specific intents, opt-in diagnostics and external migration fixtures. No StoreKit exclusion. Routine migration tests ran. No schema change.
- After the final Listening Places change, seven related suites passed 119 of 119 on iOS 26.5 Debug. Five passes verified stable exclusion, unchanged records, withdrawal from a simulated legacy file, encoded output and no further rewrite. The complete suite was not repeated after this last change.
- Optimized Debug iOS 27.2, 25 of 25 passed with each comparator. Includes offline refresh, metadata cancellation, ordering and scale tests.
- Standard Debug watchOS 26.5, 66 of 67 unit tests passed with the optional measurement skipped. All eight UI tests passed. Optimized Watch sync runs progressed from a failing removal test to 16 of 16 then 17 of 17 passing with the measurement enabled. The later undated repair regression also passed in the standard suite.
- Debug iOS 27.2 candidate UI, first set four of five passed including Queue bulk removal, Listening Places default, tab smoke and VoiceOver movement. The combined navigation and accessibility test failed during audit. After separation two of three passed, including navigation and launch. The audit failed. No full phone UI suite claim.
- Unsigned Release generic iOS Simulator build succeeded, including the embedded Watch app and widget. All timings above are simulator measurements. No archive or distribution.

## Review and limits

Independent reviews covered SwiftUI, SwiftData, accessibility, concurrency, audio, synchronization and test assumptions. The configured accessibility lead was unavailable. An independent reviewer used the repository's Earshot and mobile accessibility checklists, reviewed the complete changed Library view and checked an isolated simulator. This was an equivalent review. No named Claude reviewer is claimed. The reviewers challenged undated duplicate repair, benchmark representativeness, task overlap and privacy checks. The final sync review prompted coverage of legacy collision withdrawal. The branch includes the undated correction, a separate stored-title comparison and the tightened artwork test. No label, trait, action or focus modifier was edited.

Unmeasured areas include physical launch and resume, actual time to playable audio and episode switching, a 30-minute playback soak, combined playback, download, refresh and sync, paired-device reconciliation, actual idle CPU, allocation lifetime, leaks, power, real disk and network traffic, SwiftUI update rates and frame deadlines. Instruments and xctrace were installed. App Launch, Allocations, Leaks, File Activity, Network and Power profiling remain device work. See the [physical protocol](VOICEOVER-TEST-PLAN.md). No tracing payload, test store or account data is committed.

## Replaying the changed behavior

Use the [benchmark commands](BASELINE.md) and the normal Debug scheme on a clean simulator. Select EarshotTests/ListeningPlacesServiceTests/testDeviceOnlyCollisionStaysExcludedAcrossRepeatedSnapshots for the public approval scenario. The stale reorder and undated collision tests are in EarshotWatchTests/WatchCloudSyncTests. The optimized runs select the full LibrarySortTests and PlayerAsyncMetadataTests classes. All of these correctness cases run by default. Only the expensive diagnostic runs need environment flags.
