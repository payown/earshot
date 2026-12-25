# Earshot engineering baseline

Recorded December 11, 2026. Start at [978d6b62](https://github.com/payown/earshot/commit/978d6b620b77102ff155d8e6958ef673baf0714c). The assigned detached checkout matched local origin/main. Work used the linked branch `codex/earshot-optimization-audit-20261211`. Existing release, Discover, folder, download and VoiceOver worktrees stayed separate.

## Environment and historical evidence

- Both project.yml and the committed project say **1.3.0 build 328**. PRs 1124 through 1127 say 1.3.1. No inference about the installed or distributed build follows from either.
- Apple Silicon, Xcode 27.2 (27B52), Swift 6.4.2, XcodeGen 2.46.0. AGENTS requests 27.0 (27A266a) and Swift 6.4. Installed Apple skills match the active compiler suite. CLAUDE and CONTRIBUTING contain older toolchain and skip advice. Swift 6 language mode, complete checking, iOS and iPadOS 18, watchOS 11. No new package, schema, project, signing or deployment changes.
- Available simulator devices initially included iPad 26.0, iPhone 26.5, 27.0 and 27.2. Watch runtimes included 26.5 and 27.0. Used separate clean iPhone 17 simulators on 27.2 for unit and UI work and Series 10 46 mm on watchOS 26.5. The CI simulator was left alone.
- Instruments listed iPhone 27.3 and Watch 26.4 **offline**. The [Xcode support matrix](https://developer.apple.com/support/xcode/) lists a 27.2 SDK and iOS 17 or later device support. SDK version alone does not establish working trace support on a newer beta. Verify pairing and visibility in Instruments before physical work. No personal store, sync folder, account or physical installation was used.
- The requested perf-baseline.md has no entry in reachable local history at docs/perf-baseline.md. See the [September VoiceOver investigation](../testing/2026-09-23-voiceover-performance-review.md), [folder picker review](../testing/2026-09-24-folder-picker-performance.md), [Inbox setting follow-up](../inbox-setting-performance.md) and [scale rules](../../.claude/rules/performance.md). Other named preparation files were present. July reviews predate V14, event-driven badges and current Watch functionality.
- GitHub issues [395](https://github.com/payown/earshot/issues/395), [679](https://github.com/payown/earshot/issues/679), [708](https://github.com/payown/earshot/issues/708), [709](https://github.com/payown/earshot/issues/709) and [710](https://github.com/payown/earshot/issues/710) were closed at inspection. Legacy deletion and reset remain protected. StoreKit ran. ModelContainerFactory returns recovery states. The media transport exception remains for compatibility. DownloadPaths sets backup exclusion. Do not reopen historical items based on old line numbers.

## Starting tests

Debug, unsigned, parallel testing off. EarshotTests ran 3,009 tests, 31 skipped, zero failures in 260.6 seconds. Watch ran 62 unit tests without failure. The initial Watch UI run lost the application during one of eight tests while another test build was underway. The first phone UI runner terminated during setup. Later isolated reruns are in [results](RESULTS.md). No failing test was disabled.

## Repeat the experiments

Use fresh simulators signed out of cloud accounts. Run one job per simulator. Replace the shell variables with their simulator identifiers. Keep logs and result bundles outside Git. For the original phone scale loop use commit f9e8602f and select only testMixedHistoryAudit, testImportAndRefreshAudit and LibrarySortTests. For Watch, 08e857af contains the scale fixture before indexing and cb09f0be adds the indexes. For the comparison on this branch use the same command twice with the legacy flag set to 1 then 0. This switches the measured comparator only. Use the same host, locale, device, thermal state and build flags. Avoid simultaneous builds for acceptance measurements.

```sh
TEST_RUNNER_EARSHOT_AUDIT=1 TEST_RUNNER_EARSHOT_LEGACY_SORT=0 \
xcodebuild test -project Earshot.xcodeproj -scheme Earshot -configuration Debug \
  -destination "platform=iOS Simulator,id=$PHONE" -parallel-testing-enabled NO \
  -enableCodeCoverage NO SWIFT_OPTIMIZATION_LEVEL=-O \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  -only-testing:EarshotTests/ScaleDiagnosticTests/testMixedHistoryAudit \
  -only-testing:EarshotTests/ScaleDiagnosticTests/testLibrarySortMetrics \
  -only-testing:EarshotTests/ScaleDiagnosticTests/testImportAndRefreshAudit \
  -only-testing:EarshotTests/ScaleDiagnosticTests/testOfflineAndInterruptedRefreshPreserveQueueAndProgress \
  -only-testing:EarshotTests/LibrarySortTests -only-testing:EarshotTests/PlayerAsyncMetadataTests

TEST_RUNNER_EARSHOT_AUDIT=1 xcodebuild test -project Earshot.xcodeproj \
  -scheme EarshotWatch -configuration Debug -destination "platform=watchOS Simulator,id=$WATCH" \
  -parallel-testing-enabled NO -enableCodeCoverage NO SWIFT_OPTIMIZATION_LEVEL=-O \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO -only-testing:EarshotWatchTests/WatchCloudSyncTests

TEST_RUNNER_EARSHOT_AUDIT=1 xcodebuild test -project Earshot.xcodeproj \
  -scheme Earshot -configuration Debug -destination "platform=iOS Simulator,id=$UI_PHONE" \
  -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  -only-testing:EarshotUITests/EarshotUITests/testSeededLibraryAccessibilityAudit \
  -only-testing:EarshotUITests/EarshotUITests/testSeededLibraryLaunchMetric \
  -only-testing:EarshotUITests/EarshotUITests/testLargeLibraryTabAudit \
  -only-testing:EarshotUITests/EarshotUITests/testPodcastSettingsVoiceOverCallLatencyIdleHeldAndSettled
```

Run the additional on-disk and pagination checks separately from UI work. For an isolated reconciliation repeat select only the first test. The three stores for that test are created under a unique temporary directory.

```sh
TEST_RUNNER_RUN_CLOUD_PROJECTION_SCALE=1 TEST_RUNNER_RUN_EPISODE_LIST_SCALE_DIAG=1 \
TEST_RUNNER_RUN_LARGE_LIB=1 TEST_RUNNER_RUN_LARGE_LIB_SCALES=300 TEST_RUNNER_RUN_LARGE_LIB_EPISODES=100 \
xcodebuild test -project Earshot.xcodeproj -scheme Earshot -configuration Debug \
  -destination "platform=iOS Simulator,id=$PHONE" -parallel-testing-enabled NO \
  -enableCodeCoverage NO SWIFT_OPTIMIZATION_LEVEL=-O CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  -only-testing:EarshotTests/CloudProjectionCoordinatorTests/testLargeMigratedLibraryFirstProjectionAndFolderReadStayBelowWatchdog \
  -only-testing:EarshotTests/EpisodeListDataSourceTests/testStressPodcastPublishesOnlyFirstHundredModels \
  -only-testing:EarshotTests/LargeLibraryMemoryTests
```

The profiling configuration retains DEBUG test seams and uses -O without coverage. Release excludes the UI fixture. SwiftData in the mixed history loop is in memory with cloud disabled. Titles, feed keys and episode distribution are deterministic. Each show has 100 episodes, 50 played, 10 expired, one queued with downloaded metadata, one started with a bookmark, five visible in Inbox, and one history session. Every third show belongs to a folder. Creation ages and refresh stamps vary. No downloaded audio bytes are fabricated. Queue, episode page and search reuse the main test context. Each Inbox snapshot uses a new context. Timings exclude seeding. RSS is a process sample in MiB, including the host, retained fixture and previous tests.

## Original phone measurements

Medians of five operations in milliseconds, optimized Debug. Each row gives shows, episodes, display-name sort, background Inbox snapshot, Queue fetch, first episode page, search for Story 2 and resident MiB. The title input was already sorted on stored title, as in Library. Compare within a size because presorted runs change the comparison count.

- 10 shows, 1,000 episodes. 0.14, 4.32, 0.28, 3.39, 1.55, 298.
- 50 shows, 5,000 episodes. 2.03, 17.75, 0.86, 4.03, 2.27, 299.
- 100 shows, 10,000 episodes. 5.51, 36.40, 1.46, 4.93, 3.38, 301.
- 250 shows, 25,000 episodes. 4.35, 88.93, 3.35, 7.35, 6.49, 305.
- 300 shows, 30,000 episodes. 5.31, 157.92, 4.18, 8.83, 8.10, 307.
- 500 shows, 50,000 episodes. 8.69, 201.63, 6.21, 11.57, 12.69, 316.
- 1,000 shows, 100,000 episodes. 17.95, 646.47, 13.04, 20.08, 24.20, 340.

Three 50-feed OPML imports with ten parsed episodes per feed gave medians of 911 ms for import and 498 ms for refresh. These exercise persistence and merging with a deterministic FeedFetching double. They exclude RSS parsing, HTTP and disk latency. Other simulator jobs and compiler activity overlapped some samples. No p95 is defensible from three or five repetitions.

The 288-show UI run uses the separate Debug held-refresh screenshot seed with two bundled shows plus 286 ten-episode shows. It bypasses routine startup maintenance and may load public artwork. See [results and limitations](RESULTS.md) for automation overhead, traces and the separate Watch benchmark.

## Follow-up controls

Use [the first audit checkpoint](https://github.com/payown/earshot/commit/3e6ef2c36564754d37831a11a58e12b65682d28f) for the December 11 follow-up. The same toolchain and unsigned simulator settings apply. The Library control had 12 reported issues. Capture four appearance pairs at standard and maximum text size, with Reduce Motion enabled. Scroll any count clear of the tab bar before measuring it.

For the controls introduced during remediation, use the legacy operation with the same synthetic input. The Watch Queue calculation sorts once for the initial list and twice per row to get position and count. Time all 100 values three times in Debug. Count reloads over four clean position saves and read the coalesced outbox in another context. For the phone, count the number of input URLs given to preflight for the 50-show OPML fixture, independently of commit validation. On the large disk test, record both passes individually. The host also ran other builds and simulators during load tests. These are stress observations with uncontrolled contention. Do not use them as paired wall-time estimates or percentiles.

### Repeating the follow-up checks

1. Use the same project, unsigned settings and destinations as above. For the standard run select EarshotTests on the phone. For Watch select EarshotWatchTests and EarshotWatchUITests under the EarshotWatch scheme. Leave the audit flags unset. In Debug the phone UI target also runs the empty Inbox test by default.
2. Use the EarshotUITests target with the same signing flags on a clean iPhone simulator. The second full sweep used three copies of one set of built products. In order of appearance in EarshotUITests.swift, group one took methods 1, 4, 7 and so on. Group two started with method 2 and group three with method 3. Each used test-without-building, explicit method selectors and its own destination. There were 31, 31 and 30 unique methods with no overlap. For timing stability prefer an isolated run. Use the separate opt-in command above to include all Library audit findings.
3. For the measured projection repeat, select CloudProjectionCoordinatorTests, FeedRefreshActorTests, DownloadManagerTests, AdvancedPlaybackTests/testManualEpisodeAudioRefreshUpdatesSameGUIDAndPreservesUserState and ScaleDiagnosticTests/testImportAndRefreshAudit. Enable TEST_RUNNER_RUN_CLOUD_PROJECTION_SCALE and TEST_RUNNER_EARSHOT_AUDIT with value 1. Use the optimized Debug flags shown above. Do not use the suite wall time as the projection measurement.
4. For Watch row measurements select WatchCloudSyncTests/testQueueRowValuesMatchOrderedSnapshot in ordinary Debug with TEST_RUNNER_EARSHOT_AUDIT set to 1. At 3d62b2ab the 100-row case runs the original lookup first and then the candidate on each iteration. Check QUEUE_CONTROL_MS, QUEUE_ROWS_MS and equality of the complete arrays. The default case uses four rows for routine correctness.
