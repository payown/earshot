# Navigating while Earshot checks for podcasts

Reproduce this historical experiment in the [original diagnostic checkout](release-366.md#reproduction).

## Acceptance

Report 9c28f59b-7b82-4275-8a4b-a910a60c07fb concerns the existing 363 wireless preview. Michael clarified that interacting during checking becomes extremely sluggish and that responsiveness seems to recover spontaneously. Measure during the check. Stay in Earshot for a recovery control. The earlier Home comparison is historical. No evidence here establishes a persistent backlog, explains unrelated freezes, or changes the status of the AirPods stop or grouped Queue Headings reports.

## Checkpoint one — source and fixture

Clean branch codex/post362-bottlenecks at 9d45648aea67e59ca8f6bc1fdeed57a10f7a2608. Xcode 27.2 (27B52), iOS 27.2 iPhone 17 Pro simulator. Reuse the [lifecycle instrumentation](refresh-363.md) with production focus dependencies and the navigation preview compiled in. Two temporary SQLite stores hold 288 shows with 200 episodes each, ten initially eligible per show. The Library toolbar starts a manual check. Each synthetic feed supplies a parsed arrival after 250 ms, with no external network, user data or cloud account. The test isolates the free-tier stream-only case. No inference about Michael's entitlement or settings.

The first diagnostic used the older screenshot argument for Settings, which mounts DownloadsSettingsView instead of SettingsScreen. It measured 30 whole-catalog cap lookups taking 645 ms inside 873 ms of main-actor checkpoint callbacks. The following comparisons use the Library launch argument, confirm the Settings navigation bar and require a SettingsScreen body marker. The earlier diagnostic is excluded from the navigation comparison.

## Where the work runs

- FeedRefreshActor saves off main, then awaits SubscriptionRepository's main-actor checkpoint. It validates affected shows, merges affected rows, publishes reentries, signals actual queue additions, evaluates download policy, repairs media, handles queued downloads, delivers durable notifications and updates status. Progress still crosses to the main actor once per feed. A count of callback intervals measures elapsed time including suspension.
- Before this change autoDownloadRecent fetched all followed podcasts for cap enforcement on every nonempty free-tier batch, even when every effective count was zero. It also read both default and fallback counts for every show. Per-feed overrides can opt in when the default is zero. A global early return would break this.
- The change defers the existing rank calculation until the first eligible candidate, once within that invocation before downloading. Policy is still checked per feed. An explicit stream override needs neither count. Inheriting needs only the global count. Explicit automatic download needs the preferred count only when the global count is nonpositive. No cache spans checkpoints. Queue ordering, Wi-Fi, ownership, persistence, cancellation, notifications, automatic triggers and navigation remain unchanged. The shared repository path is also used outside this toolbar test. Existing background and foreground ownership rules are described in the [execution map](post-362-audit.md).

## Physical acceptance plan

Use the existing installation only. A later candidate requires separate authorization. Preserve the library, Queue, files, network, navigation opt-in and download settings. Record only approximate counts, relative times and whether the default or any shows auto-download. No feed names or URLs are needed.

1. With VoiceOver at the usual rate, open Library. Idle, switch to Settings home, move five controls forward, then alternate one backward and one forward five times. Switch to Inbox and move to the first usable episode. Note input to focus, first audible word, missed gestures and the next accepted gesture separately. Mark unknowns.
2. Return to Library, activate Refresh library once, then immediately repeat while checking. Note whether the status still indicates a check during each trial. Record whether visual or touch navigation stalls too if observable. Repeat during an automatic check separately, identifying the trigger only when known.
3. Stay in Earshot. Repeat at completion and again after five seconds. Note any delay before normal navigation returns. Home is optional if recovery fails. On a separate run open Discover podcasts → Browse categories → Fiction → Top Fiction shows. Load through 25, 50 and 100, then use Back and verify return focus. Do not count a page as a refresh trial if checking already ended.
4. Acceptance needs usable, consistent navigation and speech while checking, intact order and focus, no lost commands, and expected arrival and completion feedback. If severe slowness remains, obtain a separately authorized compatible physical trace on synthetic data spanning the check, with main-thread stacks, scheduler waits and timestamps for actions, focus and speech. The automated utterance return time does not measure audible onset.

## Checkpoint two — pre-change failures and controls

Four assertions in testDownloadPolicyReadsOnlyTheCountsNeededByThisFeed failed on the original implementation. The local stream-only assertion in the trace report also failed. The new testMixedAutomaticOverridesStillHonorFreeLimitWhenGlobalStreams passed before the change. It first checks an all-stream invocation, then opts in the second, tenth and eleventh shows out of twelve. Only the second and tenth should download. The rank check is demand-driven, with no stale snapshot across calls. BackgroundFeedRefresher.performRefresh constructs the repository without an entitlement value, so that automatic path already skipped the rank lookup. Entitled listeners also already skipped it. The policy lookup improvement applies to both.

An initial 250 ms response run returned the completion announcement “Library refreshed” on the 36th automated move, where the scripted reverse traversal expected “Listening Heading.” The call began 268 ms before the closing activity event and took 769 ms. A UIKit announcement post was logged. The exact-order assertion failed. This establishes an overlap in the simulator service. It does not prove physical focus loss, unexpected speech, or a cause of slow navigation throughout a check. Preserve the announcement. Explicitly test navigation across completion on the phone.

For matched during-check trials only, the focus fixture delays each response by 500 ms. All 45 moves and original order checks remain. The touch fixture keeps 250 ms. The service is enabled on Settings after switching tabs, then disabled between phases. It does not measure speech on the refresh button. Each phase moves forward five times, then alternates backward and forward between the fourth and fifth stops, with a 120 ms pause between calls. This is ordinary traversal, separate from the native Headings rotor. Timing includes automation overhead. The first focus event in a call need not belong to its target. Neither the event nor the returned utterance measures first audible speech.

## Reproduction

Use a disposable simulator, iOS 27.2, and the Xcode scheme below. Run from the worktree. For the original behavior, stage the same test harness and tests with only the two changed product files taken from 9d45648a before instrumentation. Keep a separate folder per run. Tests intentionally fail on the original count reads. The following is the candidate command.

```sh
set -e
RUN="$(mktemp -d)"
python3 -B scripts/refresh363/stage.py "$RUN/source" --workers --interaction
xcodebuild test -project "$RUN/source/Earshot.xcodeproj" -scheme Earshot \
  -xcconfig "$PWD/config/NavigationPreview.xcconfig" -destination "id=$SIM" \
  -derivedDataPath "$RUN/dd" -parallel-testing-enabled NO ONLY_ACTIVE_ARCH=YES \
  -only-testing:EarshotTests/SubscriptionRepositoryTests/testDownloadPolicyReadsOnlyTheCountsNeededByThisFeed \
  -only-testing:EarshotTests/SubscriptionRepositoryTests/testMixedAutomaticOverridesStillHonorFreeLimitWhenGlobalStreams \
  -only-testing:EarshotUITests/EarshotUITests/testRefresh363Interaction \
  -only-testing:EarshotUITests/EarshotUITests/testRefresh363SettingsFocus > "$RUN/run.log" 2>&1
xcrun simctl bootstatus "$SIM" -b
DATA="$(xcrun simctl get_app_container "$SIM" media.payown.earshot data)"
cp "$DATA/Documents/entry362.log" "$RUN/events.txt"
python3 -B scripts/refresh363/interaction.py "$RUN/events.txt" "$RUN/run.log" --require-lazy
```

## Checkpoint three — results on bda8366a20150377a1e89f1c0c4e141915962a3a

Both new unit cases, both UI routes and the stream-only trace assertion passed. The trace assertion failed on the original. Each trial had 288 progress calls, 30 main-actor callbacks and auto-download evaluations, 33 saves from opening status through completion, two Inbox broadcasts, two activity posts and two Library callbacks. No Queue change, queued download sweep or pending-download start during these checks. Both touch runs settled at 57,888 episodes. The original focus run also recorded that total. In the candidate focus run, the final Library count worker ended 18 ms after switching to Settings, with no final settlement marker. The final displayed count on that run is unverified. The Settings home body evaluated on entry but did not repeatedly evaluate during checking. The status getters are not speech counts.

The touch comparison uses the two 250 ms runs with **zero** actual Announcer posts and two announcement requests each. The old touch run passed before the separate focus test crossed completion. A second old run logged two actual posts and slightly different timing (869 ms checkpoint total, 642 ms in the cap, 235 / 243 ms idle / busy first row). Keep that repeat separate. Both 500 ms focus runs enabled the service on Settings with no actual Announcer posts during the measured refresh.

| Elapsed in ms | Touch original | Touch candidate | Focus original | Focus candidate |
| --- | ---: | ---: | ---: | ---: |
| All 30 main-actor callbacks | 882.73 | 203.72 | 855.82 | 198.07 |
| Median callback | 29.23 | 6.79 | 28.58 | 6.75 |
| Maximum callback | 40.49 | 9.63 | 31.38 | 8.63 |
| Auto-download work within callbacks | 765.60 | 88.79 | 746.31 | 87.35 |
| Catalog check within auto-download | 644.42 | 0 | 633.87 | 0 |
| Merge within callbacks | 44.50 | 43.74 | 41.56 | 41.38 |
| Main-actor wait p95 | 102.56 | 86.68 | 30.11 | 50.05 |
| Maximum sampled wait | 377.06 | 279.46 | 254.00 | 193.31 |
| Whole check | 35,613 | 34,704 | 56,057 | 55,795 |

Each baseline had 30 full cap lookups and each candidate had zero. This removes about 77% of measured callback elapsed time in the tested case. It does not imply a 77% faster app. The detached scheduling sampler and queries perturb timings. There was one comparison per route, host load was uncontrolled and work does not always line up with the same gesture.

| Median in ms | Original idle | Original checking | Candidate idle | Candidate checking |
| --- | ---: | ---: | ---: | ---: |
| Settings swipe up | 2,413 | 2,531 | 2,605 | 2,461 |
| Settings swipe down | 2,395 | 2,482 | 2,254 | 2,565 |
| Settings tap | 2,256 | 2,210 | 2,278 | 2,349 |
| Inbox tap through hittability | 3,873 | 3,844 | 3,804 | 3,925 |
| App selection to first Inbox row appearance | 207 | 207 | 209 | 201 |
| First focus notification within move | 25.67 | 13.58 | 19.44 | 10.95 |
| VoiceOver move to returned utterance | 516.60 | 520.62 | 516.24 | 513.22 |

Two touch trials per cell after warmup. Times include XCTest gesture synthesis, idling and queries except the app row markers. These markers do not establish first visible frame or first word. There were 45 service moves in every phase, including 45 fully inside each check. Twelve original and ten candidate moves overlapped checkpoint callbacks. Correct forward and reverse labels were retained. The original first idle call took 3,287 ms with its first focus event at 2,652 ms. After completion the median focus event / move times were 24.06 / 519.16 ms original and 17.93 / 515.39 ms candidate. The approximately half-second service timing dominates, so no claim of audible improvement. The mixed results leave physical acceptance open.

## Remaining work and rollback

After visiting Inbox, the touch route recorded 29 / 31 nonempty membership validations while Settings was selected, totaling 461 / 490 ms. The focus-only route never visited Inbox and had zero such passes. The touch route computed status text 1,160 times against 580 on the focus-only route. The tabs have distinct inline status subtrees. This is a reason to compare before and after visiting Inbox on hardware. It does not prove a particular observer is responsible. Do not bypass deletion, live membership, search, selection or return focus checks based on visibility alone. No evidence here that the refresh changes fix native Queue heading realization, backward rotor traversal, an unattended audio stop or any of the separate 20 audit findings.

For local rollback revert only bda8366a. No store migration or data operation is required. Keep the original recovery and Inbox commits. No remote, TestFlight, CI, phone, tracker or Watch project change. The original source plus the diagnostic additions can be reviewed separately from the product fix.

## Checkpoint four — uninstrumented regressions

Xcode 27.2, same iPhone 17 Pro simulator, iOS 27.2, preview configuration, parallel testing disabled. Full EarshotTests target at bda8366a executed 3,088 cases with 35 skips and no failures. This includes 77 subscription repository cases, 69 feed actor cases, 107 download manager cases, 99 advanced playback cases, 24 Inbox badge cases and 66 Queue repository cases. All five selected UI tests passed. No checks were removed from the app or CI.

- DiscoverRouteTests.testInboxReturn
- EarshotUITests.testInboxBatchCountDropsWhenSelectedEpisodeLeavesInbox
- EarshotUITests.testInboxVoiceOverHasOneStopPerEpisode
- EarshotUITests.testQueueSelectionDuringHeldLargeLibraryRefreshKeepsSurvivorsAndSettles
- EarshotUITests.testSettingsVoiceOverDuringChangedFeedRefresh

Queue removal and mark-played took 8.63 s idle and 8.35 / 8.29 s during held refresh, including two fixed absence waits and automation. No rows resurrected and the survivor remained. This does not exercise grouped native headings. No second OS, hardware, Release install, full UI suite or native accessibility audit rerun in this pass. Local regression result at `/tmp/c567/check27/Logs/Test/Test-Earshot-2026.12.25_15-56-30--0800.xcresult` is temporary. The measurements above and disposable test scripts are the durable record.
