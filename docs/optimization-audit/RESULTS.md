# Verification results

December 11, 2026. Use the [baseline and commands](BASELINE.md) and [findings register](AUDIT.md) together. The original six addressed findings cover two correctness defects and four reductions in work. The data support specific speedups. They do not demonstrate a faster end-to-end tab switch.

## First checkpoint. Library and Watch performance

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

## First checkpoint test record

Counts below overlap. Each line describes an invocation or pair of equivalent invocations.

- Standard unsigned Debug phone suite on iOS 26.5 before the final Listening Places fix, 3,015 executed, 38 skipped, 2,977 passed, zero failures. Baseline used iOS 27.2. Skips include OS-specific intents, opt-in diagnostics and external migration fixtures. No StoreKit exclusion. Routine migration tests ran. No schema change.
- After the final Listening Places change, seven related suites passed 119 of 119 on iOS 26.5 Debug. Five passes verified stable exclusion, unchanged records, withdrawal from a simulated legacy file, encoded output and no further rewrite. The complete suite was not repeated after this last change.
- Optimized Debug iOS 27.2, 25 of 25 passed with each comparator. Includes offline refresh, metadata cancellation, ordering and scale tests.
- Standard Debug watchOS 26.5, 66 of 67 unit tests passed with the optional measurement skipped. All eight UI tests passed. Optimized Watch sync runs progressed from a failing removal test to 16 of 16 then 17 of 17 passing with the measurement enabled. The later undated repair regression also passed in the standard suite.
- Debug iOS 27.2 candidate UI, first set four of five passed including Queue bulk removal, Listening Places default, tab smoke and VoiceOver movement. The combined navigation and accessibility test failed during audit. After separation two of three passed, including navigation and launch. The audit failed. No full phone UI suite claim.
- Unsigned Release generic iOS Simulator build succeeded, including the embedded Watch app and widget. All timings above are simulator measurements. No archive or distribution.

## First checkpoint review and limits

Independent reviews covered SwiftUI, SwiftData, accessibility, concurrency, audio, synchronization and test assumptions. The configured accessibility lead was unavailable. An independent reviewer used the repository's Earshot and mobile accessibility checklists, reviewed the complete changed Library view and checked an isolated simulator. This was an equivalent review. No named Claude reviewer is claimed. The reviewers challenged undated duplicate repair, benchmark representativeness, task overlap and privacy checks. The final sync review prompted coverage of legacy collision withdrawal. The branch includes the undated correction, a separate stored-title comparison and the tightened artwork test. No label, trait, action or focus modifier was edited.

Unmeasured areas include physical launch and resume, actual time to playable audio and episode switching, a 30-minute playback soak, combined playback, download, refresh and sync, paired-device reconciliation, actual idle CPU, allocation lifetime, leaks, power, real disk and network traffic, SwiftUI update rates and frame deadlines. Instruments and xctrace were installed. App Launch, Allocations, Leaks, File Activity, Network and Power profiling remain device work. See the [physical protocol](VOICEOVER-TEST-PLAN.md). No tracing payload, test store or account data is committed.

## Replaying the changed behavior

Use the [benchmark commands](BASELINE.md) and the normal Debug scheme on a clean simulator. Select EarshotTests/ListeningPlacesServiceTests/testDeviceOnlyCollisionStaysExcludedAcrossRepeatedSnapshots for the public approval scenario. The stale reorder and undated collision tests are in EarshotWatchTests/WatchCloudSyncTests. The optimized runs select the full LibrarySortTests and PlayerAsyncMetadataTests classes. All of these correctness cases run by default. Only the expensive diagnostic runs need environment flags.

## December follow-up measurements

The first checkpoint was `3e6ef2c36564754d37831a11a58e12b65682d28f`. Compare the [controls](BASELINE.md#follow-up-controls) on isolated simulators with Xcode 27.2. The test counts below overlap. The 27.2 simulator and 26.5 simulator use different system libraries.

### PERF-017 and PERF-006

At the first checkpoint, the toolbar title actually became “Libr…” at maximum text. The full audit flagged partial Dynamic Type support for Library, clipping for Library and Personal Audio, eight near-contrast results for two author labels, counts 2 and 5 and four counts of 10, and one failed contrast check on “10 unplayed episodes”. The first truncated audit run on the original base does not establish whether all twelve were present there.

After 5080e871 the same unsuppressed Debug audit failed with three issues. Library still has partial Dynamic Type support. The full heading fits but is small. The remaining clipping flag names Personal Audio. The remaining contrast failure names “10 unplayed episodes”. The attachment shows a partially covered row beneath the tab bar. A reviewer verified the fully visible count and full Personal Audio text separately. Occlusion is a possible explanation for the contrast flag. Neither flag was waived.

A second unsuppressed audit on iOS 26.5 at 08527b27 failed with five issues. Library had the same partial scaling warning and Personal Audio had the same clipping warning. Both supplied element crops show complete text at the captured size. Each of the other three reports only says contrast failed on a SwiftUI node. All three attach the identical full-screen image without a target crop or element name. The visible screen includes toolbar controls, a selected tab, red badges and a partially obscured row. The original attachments could not identify the three elements. The [later repeat](#perf-017-follow-up-at-ddc84e26) supplied individual crops. The two runtime totals overlap and must not be added together.

An independent reviewer compared standard and largest accessibility size in light and dark with both contrast settings. Reduce Motion was on for the final check. Visible labels, roles, values and sequence matched in all eight comparisons. The long author wrapped and the nonzero Personal Audio count moved below its label at accessibility sizes. Verify reading comfort and focus on device.

The original four VoiceOver automation calls per phase totaled 2.050 seconds idle, 2.067 held and 2.064 settled. The repeat with the revised heading took 2.050, 2.240 and 2.067 seconds respectively. One earlier attempt stopped with an automation error after idle. The successful repeat reached Podcast settings in all phases. No claim of reduced speech latency or attribution of the 486 ms stall. The build 331 check above is separate.

### PERF-010 and PERF-011

- A controlled pause at a pending initial seek wrote zero instead of 600. Retrying with a loaded item later used 600 after a saved peer advance to 900. Tests now retain 600 without a reset, choose 900 for retry and persist an intentional zero with a reset. The test drives play, pause, toggle, the remote command handler and seek with a simulated completion. Verify real audio and the paired runtime separately.
- The single-show repository entry used by the episode list missed the replacement request. A corrected URL now creates one request. Stale replay, pre-save cancellation, shared-file retention, the queued episode’s 42-second listening position, history and manual player correction are covered. The first focused run passed 238 cases. Review then reproduced a changed live token and lost downloading status after a forced actor save failure. The post-commit fix preserves the original token and status in both live and fresh reads. No system background transfer was launched.

### PERF-013 through PERF-016

- Watch Debug, four checkpoints. Sorted collection reloads fell from four to zero, eliminating twelve fetches. Four local notifications and one coalesced pending event remained. A structural edit triggered a reload. Physical energy and communication were unmeasured.
- The position-only publication test counted one redundant lookup pass before and zero after. The 25-bookmark alias fixture counted 25 passes before and one after. Only successful matches are reused. The count measures calls with nonempty key sets, excluding the mandatory followed-feed check.
- On the optimized 50-show OPML fixture, candidate visits to preflight dropped from 442 to 50. A separate 51-input actor case includes a final alias and checks all results and 50 network fixture calls. The pre-change median import took 830.50 ms over three runs. Later three-run medians included 771.59 and 916.14 ms with concurrent jobs. No consistent end-to-end improvement established. Preserve cap and commit checks.
- With 100 Watch Queue rows, Debug medians over three evaluations were 494.52 ms for the former two ordered queries per row and 7.43 ms with one ordered list. The synthetic comparison times generation of all spoken values. It excludes UI rendering and speech. The regression checks first, last, moved and non-Queue states. A paired repeat at `3d62b2ab2dbfb0aaa3359c204abed2af1c98bd3e` compared all 100 generated values on each iteration. They matched. Control times were 485.97, 463.10 and 525.89 ms. Candidate times were 7.75, 7.29 and 7.71 ms. The control always ran first, so cache warmth could favor the second calculation.
- Temporary Debug markers on the seeded folder navigation counted 6,178 row constructions, 12,356 membership counts and 6,178 sibling computations before. After moving these reads to the parent, the same route recorded two row constructions, one count pass and one sibling grouping. Before, Time Profiler sampled folder row construction in 137 of 3,077 main-thread samples. The trace ended when the app exited and warned of a missing input source. The test took 63.9 and 17.2 seconds respectively under different host loads, with logging on both sides and profiling only before. Treat the timings and absolute render counts as diagnostic, not a causal estimate. No markers or traces remain in source.

### PERF-018

The original gated loop used 4.300 of 4.986 seconds and 3.905 of 4.586 in a temporary instrumented comparison. URL memoization still missed the unmodified limit under contention at 5.032 and 4.920 seconds. That approach was discarded. With bounded exclusion of unrelated raw URLs the disk fixture took 3.728 and 3.251 seconds. The strengthened repeat at `0d8c74efd9b709d5706b22eb9b46daf998836dc9` took 4.359 and 4.539. Both runs were optimized Debug without coverage, with other simulator jobs active. The first also had a deliberately failing bookmark call-count control. The repeat passed 277 of 277 including coordinator, feed, download, manual media and import tests. All five-second thresholds remain intact. This is evidence for this input and runtime only.

### Approved controls and failure handling

Michael approved all three [availability and speech changes](REMEDIATION-PLAN.md#michaels-approval-decisions) on December 11. Each regression now runs by default. The controls originally ran with `TEST_RUNNER_EARSHOT_AUDIT=1`. The routine test suite now exercises the approved cases without that flag.

1. PERF-007. EarshotUITests.testAuditEmptySelectedFolderExit reproduced a lost Done after a synthetic update dismissed all visible episodes. b4470d87 keeps the exit. Select remains hidden at zero rows outside selection. The picker interaction test follows the current folder through the native menu. No new focus target or action.
2. PERF-008. InboxBadgeCountTests.testAuditSelectionAnnouncementRequiresCommit injects the second failure, then all three failures. Originally both cases returned “Marked 3 episodes as played”. The new summary counts only durable writes. Each case checks another context, unrelated edits and retry. The entry point is the selection handler called by the view. DownloadManagerTests.testInboxCommitPrecedesCleanupAndProtectsSharedFile checks a failed Queue mutation, two owners, the first successful owner removal and final cleanup. The per-row commit still allows partial success. Files are left in place on failed eligibility or owner reads. A crash between commits can retain media. The single swipe’s existing announcement remains outside the approved bulk wording.
3. PERF-009. WatchCloudSyncTests.testAuditFailedEnqueueDoesNotSignalPeerSuccess originally observed “Added One to Play Next” and a Queue callback with no persistent Queue entry or outbox event. An intermediate fix gated success but exposed stale retained models after rollback. Refetching the affected collections and outbox restored the original values. Tests retain the episode and an existing coalesced event to check membership clocks, payload and date. Also check a failed Mark Played, bookmark insertion, silent completion, unrelated pending insert, retry and silent removal. The failure path starts with a clean context. Pre-existing unsaved changes must save separately or the action is refused without rolling them back. No global store reset. Existing Watch heading focus timing may still interrupt a spoken failure and needs a physical test.

Independent follow-up review checked the action handlers and the retained outbox. It also identified a second cancellation ambiguity in PERF-008. An empty feed string produces a local row key but falls back to a bare GUID for download tasks. With no attempt ID, the phone control on iOS 27.2 removed the active record and cleared the runtime status. The new guard in `08527b2768574c67155d7dfa5f2f7b5d04780d29` leaves such transfers intact and still saves Played. No live URLSession cancellation was tested.

The failure hooks exercise the branch just before persistence. The tests check text passed for announcement, callbacks and durable state. They cannot reproduce actual disk-full partial commits or prove delivery of speech to the listener.

## Follow-up test record

These checks used unsigned Debug simulator builds unless stated. Counts overlap. The standard runs kept StoreKit enabled and used the existing skip conditions. The failures and reruns below are separate observations.

- At `9bd94c3f302fa6493e9336d4b3e752bd32f6554a`, the watchOS 26.5 run passed 70 of 71 unit tests with one diagnostic skipped. All eight UI tests passed.
- At `0d8c74efd9b709d5706b22eb9b46daf998836dc9`, the iOS 26.5 standard phone unit run executed 3,022 with 39 skipped and one failure. The reconciliation admission test timed out during concurrent work. It passed unchanged on repeat. This is distinct from the five-second disk fixture.
- The iOS 26.5 retry control exposed a difference between a fresh reader and a retained episode after a failed save. The store was right but an immediate retry skipped the episode. The targeted refetch in `f92da31313fd25e076a1d3a06c326023bf453255` restored the retained values. The retry now checks both the partial and total failure cases.
- At `c488141ed738559d3ad3f539e41bbf093df375ae`, all 159 focused iOS 27.2 tests passed in DownloadManagerTests, DownloadsInboxLogicTests and InboxBadgeCountTests. Five UI tests passed. They covered the empty-folder exit, stale episode selection, changed folder membership, changed podcast membership and VoiceOver selection with Mark Played. One additional UI test, the opt-in Library audit, failed on all three issues listed under PERF-017. No issue filter was applied.
- During the first split iPhone UI sweep, eight tests in the first two groups failed. They covered Files, compact Inbox and Library navigation, selection, held refresh, Library filtering, search and Mark All Played. All eight passed on retry. An intermediate version of the new Done test also failed. It first used a wrong picker query and then exposed the Debug fixture restoring the starting folder each time All folders appeared. The fixture now seeds once. The final test taps Done, changes scope in the picker and checks that Select returns.
- With the production and unit sources at `f92da31313fd25e076a1d3a06c326023bf453255`, the complete iOS 26.5 phone unit suite executed 3,023 in 375 seconds. There were 2,985 passes, 38 skips and no failures. With the updated Debug fixture, both the failed-save retry and the empty-folder UI test also passed separately on iOS 26.5. The latter took 22.071 seconds including automation.
- At `dbe6e41ff11c238e32e2d479f762bb5e4ac39eee` the watchOS 26.5 rerun had 71 unit passes, one diagnostic skip and eight UI passes. The added test starts in Inbox at 600 seconds, fails Mark Played, then seeks to 615. The retained row and next durable position payload show no Played, dismissal or reset. The first draft assumed an initializer created an Inbox episode. It creates a dismissed one, so the fixture now explicitly starts in Inbox. Production Watch code was unchanged.

## Final code and review scope

The last production change is `08527b2768574c67155d7dfa5f2f7b5d04780d29`. The [review code](https://github.com/payown/earshot/commit/3d62b2ab2dbfb0aaa3359c204abed2af1c98bd3e) adds only the paired Watch test control to that version. The Watch run at this revision passed 71 unit tests and all eight UI tests, with one optional diagnostic skipped. The separate paired Queue diagnostic passed with the flag enabled.

The generic unsigned Release simulator build at the production revision succeeded with embedded Watch and widget targets. The final and preceding incremental Release logs both show six unique Swift warning locations. They concern PlayerService.swift 1922 and 3100 for Sendable conversions, EpisodeRow.swift 35 for ModelContext visibility, LibraryAutomationIntents.swift 125 and PodcastMediaIntents.swift 104 for deprecations and ListeningDonations.swift 102 for an unchanged variable. These locations are outside the changes. This comparison does not establish a clean build on the minimum SDK. No warning suppression was added.

At 08527b27, EarshotTests on iOS 26.5 executed 3,024 tests in 394.87 seconds. There were 2,986 passes, 38 skips and no failures. This run included the malformed feed guard, shared file, single-show replacement, failed-save retry and reconciliation admission cases. The latter reached the checkpoint and passed in 0.409 seconds. The separately enabled disk fixture is reported under PERF-018.

The second full UI sweep used Debug iOS 27.2 and the same c488141e products across three destinations. All 92 method names matched the source exactly once. Group one had 27 passes, three skips and one failure. Group two had 28 passes and three skips. Group three had 26 passes, three skips and one failure. The first attempts total 81 passed, nine skipped and two failed. The skips were six iPad cases and three opt-in checks. The only subsequent phone change was the legacy guard and its unit test. The same Watch app was embedded.

The two c488141e failures were testPersonalAudioAddOpensFilesPicker, which did not find Browse within five seconds, and testDownloadActivityUpdatesAfterDelayedFailureAndOffersBoundedRetry, which did not observe the expected summary within fifteen seconds. Both passed unchanged on the second destination using the same build. No time limit or expected text changed. Passing retries do not make the full run green or establish the cause.

At 3d62b2ab, a fresh iOS 27.2 test invocation passed all three unit checks for shared-file cleanup, ambiguous legacy transfer and partial or failed save retry. All five Inbox UI checks named above passed, including switching back to All folders. Files also passed separately on the original failing simulator in 15.774 seconds. No hands-on VoiceOver speech or actual remote transfer was involved. Run the full suite in CI at the review tip and investigate repeat failures individually.

## PERF-017 follow-up at ddc84e26

On December 11, Xcode 27.2 ran the seeded Library on iPhone 17 simulators with iOS 27.2 and 26.5. Unsigned Debug, portrait, 402 by 874 points. The control was the same source with only SubscriptionsView.swift from 3e6ef2c3, before 5080e871. The candidate ran first. A temporary XCTest used the existing held-refresh Library seed. It captured each screen and hierarchy before a full accessibility audit and recorded the reported label and frame when available. The issue handler returned false for every finding. No flag was waived. No permanent source or test change was made in this follow-up.

Use a fresh launch at Large, then at Accessibility XXXL. At each size start at the top, then make two upward drags from 60% across and 79% down the screen. Use 78 and 44 points at Large, 165 twice at maximum, speed 130 points per second with a 0.6 second hold before release. Match actual content positions. The measured displacements were 0, 68 and 102 points at Large and approximately 0, 155 and 309 at maximum. Positions below are screen coordinates.

### Contrast and overlap

- The tab bar frame began at y 791 on both systems. At Large on iOS 27.2, in both builds, the 18-point-high count for ZZ Scale show 4 failed at y 801.8. After scrolling it was fully readable at y 733.8 and 699.8. It no longer failed. In the control it still received a near-contrast warning. The candidate had no near-contrast warnings there.
- After the first drag, show 5’s title and count failed at y 795.5 and 819.8 in both builds. After the second drag its title cleared the bar at y 761.5 and the title failure disappeared. Its count at y 785.8 still crossed the bar and failed. A candidate flag also named show 6 at y 847.5. At the upper boundary Personal Audio picked up a contrast failure only when scrolled under the navigation controls at y 99 and 65.
- At maximum on iOS 27.2 the candidate flagged Technically Working at y 838 and then at y 683.3 with height 187.3. After the next drag that title was fully visible at y 528.7 and no longer flagged. One returned count label and frame differed from the pre-audit screenshot on that pass. Do not assign it to a specific show. On 26.5 all three original contrast issues had no live element, and the number of unassigned issues varied with scroll. The unmodified repeat below supplied the missing element crops.
- The 27.2 contrast failures track changing overlap. A row can scroll clear and remain readable. There is no evidence here for a color change, added inset or altered focus order. These checks cover the bottom of the viewport, not the end of the entire collection.

### Matched audit totals and text sizes

Each sequence lists the top of Library, first drag and second drag. Totals include repeated reports on the same elements. Each configuration ran once.

- iOS 27.2 Large. Control 12, 14, 13. Candidate 3, 4, 4.
- iOS 27.2 maximum. Control 4, 3, 3. Candidate 3, 2, 2.
- iOS 26.5 Large. Control 14, 14, 17. Candidate 5, 4, 7.
- iOS 26.5 maximum. Control 4, 3, 3. Candidate 3, 2, 3.

At maximum the control showed “Libr…” on both systems. The full candidate heading is visible at both sizes. On both systems the inner heading frame went from 56.3 by 20.3 points at Large to 49.3 by 25.3 at maximum. Height increased about 25% while width shrank. These are element frames. They do not measure glyph size or prove adequate readability. The original clipping flag cleared. The partial scaling warning remained at every position in both versions. The native inline toolbar leaves limited room between its five actions. A separate reviewer also observed very little enlargement in earlier captures. Preserve the current reading order pending a readability decision.

In the 27.2 control the first word wrapped with a hyphen. The candidate’s Personal Audio in the zero-item seed occupied one complete line at Large and two complete lines at maximum. On both systems its text height increased from 20.3 to 125.3 points within a 155.3-point row. Both controls and candidates flagged clipping at the top at both sizes. No missing letter or ellipsis was visible there. The nonzero count was checked separately during the earlier appearance review. Neither the uncertainty around font scaling nor an unassigned contrast failure justifies hiding an audit result.

### Original audit after removing the temporary probe

The restored testSeededLibraryAccessibilityAudit still failed with three issues on iOS 27.2 and five on 26.5. Both named Library for partial Dynamic Type and Personal Audio for possible clipping. On 27.2 the contrast report named “10 unplayed episodes”. On 26.5 this repeat supplied individual screenshots for all three contrast reports. They show the bottom of ZZ Scale show 4 cut off by the upper edge of the tab bar, a “10 unplayed episodes” count behind the Queue and Library icons, and ZZ Scale show 5 faded at the bottom edge. The repeated count itself does not uniquely identify a row. This directly ties all three captures to the lower screen boundary. It cannot establish how a focused item will scroll on a physical phone. Keep PERF-017 open for [hardware verification](VOICEOVER-TEST-PLAN.md#perf-017-boundary-check-on-authorized-hardware).
