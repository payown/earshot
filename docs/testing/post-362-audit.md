# Post-362 playback and responsiveness audit

Reproduce this historical experiment in the [original diagnostic checkout](release-366.md#reproduction).

## Scope

The clean linked checkout, main and origin/main all started at `851b39be621e206615aada65f0a11930795a1d9f`. The only app delta from distributed `0b5107c4e1da62b126bcff4459885dda25fa5ec7` was the [nine-line rollback repair](inbox-rollback-362.md). Preserve its [56 observations](inbox-rollback-362.csv). The [release record](release-362.md), [test priorities](362-tester-notes.md), [previous performance baseline](performance-362.md) and [prior refresh audit](refresh-audit-361.md) remain separate. No CI, distribution, tracker, private store, signing, Watch, accessibility semantics or feature flag changes. The main CI result supplied in the handoff predates this work.

The December 24 reports did not establish the exact beta or iOS version. Treat the 360 Inbox switching report on iPhone 18 Pro Max with iOS 27.3 separately. Do not assume the tester ran 362. All new measurements below used disposable fixtures. See [physical checks](post-362-device.md).

## Playback

Report `62c76239-a3c4-46cf-ae2b-72bce2ac511a` covers four unattended locked-phone stops in two days, on AirPods with downloaded episodes across shows. Remote resume was reportedly 60–90 seconds early. There are two separate questions.

**What stopped transport?** Unresolved. PlayerService observes interruptions, route changes, item status, buffer and time control. Interruption begin consumes current intent and pauses, saves and flushes. End requires the corresponding pending flag and permission to resume. Explicit pause cancels that flag. Losing the old device pauses to prevent speaker playback. Buffer recovery requires intent, a paused transport and likely-to-keep-up. Remote Toggle considers both intent and live transport. Remote Play can restore an absent item or consult an enabled handoff. See Apple's [interruption](https://developer.apple.com/documentation/avfaudio/handling-audio-interruptions) and [route change](https://developer.apple.com/documentation/avfaudio/responding-to-audio-route-changes) guidance. No change to any of these policies.

A generated 30-minute silent WAV in Downloads exercised actual AVPlayer clock advancement near 675 s, an injected interruption, authorized resumption, simulated route loss and a remote toggle after transport settled. The test checked position and local URL. Only a short portion played. The audio session was mocked. An initial 27.2 trial that toggled immediately on the display flag failed the instantaneous playing assertion. The final test observes both transport and presentation before and after Toggle. The immediate race remains unverified. No natural stop was reproduced. There was no physical lock, radio route, power pressure or background suspension.

**What could lose position?** Reproduced a distinct startup defect. The live checkpoint is written to defaults at roughly five wall seconds, whereas normal durable anchors include pause, seek, switch and background. Recovery requires a matching last item and respects newer saved events. PlaybackStartup restored 675 s from the live tick over 600 s in SwiftData. CloudProjection can announce a folder, bookmark or other unrelated change. The paused projection handler then sought to 600 and replaced the live cache. Calling the real remote command handler resumed at 600 instead of 675, or 585 instead of 660 with a 15 s preference. Immediate Pause saved 600 in both trials. Eight assertions failed on the original handler. The 75 s gap was deliberately injected, not a measured checkpoint interval. Rewind defaults to zero and is capped at 60 s. There is no evidence of a relaunch, projection, handoff or preference on the reporting phone.

Commit `0e6d55a32d192b31f755957c656ca29633e66a48` records the durable seconds, played state, date and journal value only when paused restoration actually recovered a newer position. While waiting for first resume, an unchanged state cannot overwrite it. A changed position, new reset event even at the same second, missing row or direct handoff follows the existing path. An unreadable journal cannot establish equality. A same-second edit with no change in any recorded value is indistinguishable from no edit. No tick write or startup save was added. The fixed tests preserve 675 through pause, check bytes, and accept another context's 80, 600 with reset, and 720.

An exploratory 27.2 run also trapped in a periodic callback reaching AppSettingIdentity.rows via Now Playing rate during the player tests. The stack does not establish the item or context lifetime. Independently, injecting a tick after stopAndUnload on 26.5 changed the cleared position from 0 to 675. The same commit ignores ticks with no loaded content. The regression now stays at zero. It does not identify the cause of that stack or protect an old sample arriving after another item has loaded.

## Inbox and intermittent pauses

Report `5fe1a164-a88e-433d-800e-90f8ab0bc66c` describes seconds-long freezes without a known trigger. The controlled Settings → Inbox route confirmed an expensive entry phase. It did not reproduce a general freeze. The previous Library count improvement and duplicate Inbox validation removal remain intact.

Commit `ccf64791be781162fc44f82cc8d220eb044dc028` changes only main-context resolution for global and folder Inbox. On a cold 2,880-row snapshot, the old path did 2,880 model lookups and read membership on each potential fault. The new path fetches missing IDs in 29 bounded groups of at most 100 and restores the original order. It yields between groups, reuses only previous candidates in the same context, checks cancellation, and keeps live membership, selection and exclusion checks. These are code-level operations, not SQL statement counts. A fetch error follows the existing loader error path. A failure on an initial load can still leave the loading UI.

The race test captures IDs, holds an unsaved dismissal on a different row, then deletes the first row through a writer. On 27.2 the old code trapped in Episode.status at InboxScreen.swift:1315 because the backing data was missing. The fixed path skips that missing row, retains the pending dismissal and returns the remaining IDs in order. The test covers a missing cold ID. It does not establish safety for arbitrary store replacement or every invalidated retained relationship.

[Four alternating comparisons per build](post-362-worker.csv) used a fresh context for each cold trial and retained the result for the second pass. Milliseconds are medians. The always-fetch control uses the same 100-ID bound and materializes membership fields.

| Component | Original | Candidate |
| --- | ---: | ---: |
| Worker snapshot | 181.61 | 181.26 |
| Main resolution, cold | 481.59 | 165.44 |
| Main resolution, retained | 12.68 | 15.60 |
| Always fetch, cold | 174.78 | 163.93 |
| Always fetch, retained | 100.63 | 94.45 |

The main cold stage fell about 66%. Reusing rows avoided most of the unconditional fetch penalty, with a roughly 3 ms warm cost versus the original. A warm active refresh can still require fetching scattered missing IDs.

[App route ledger](post-362-routes.csv) uses one visit per cell on the same iOS 27.2 iPhone 17 Pro simulator, Debug with navigation preview compiled in. Each launch seeded 288 shows × 200 episodes in two V14 SQLite stores with cloud disabled, 10 initially visible per show. After Library, enter Settings and switch to Inbox twice. Times run from app tab selection to the first row's onAppear, rounded to ms. The UI test separately required a hittable button.

| Visit | Original | Candidate | Candidate with slow arrivals |
| --- | ---: | ---: | ---: |
| Idle first | 1,157 | 808 | — |
| Idle return | 223 | 200 | — |
| Changed first | 1,222 | 746 | 723 |
| Changed return | 223 | 161 | 193 |

The changed first snapshot contained 2,921 rows in both runs. Refresh progress differs on return. On a warm visit the cached row appears before fresh resolution. Idle cold resolution alone took 442 and 104 ms. The largest sampled scheduling interval on that visit barely changed, 440 and 437 ms. A 20 ms main-actor sleep probe records gaps above 30 ms, including scheduling and simulator contention. A gap is neither a measured busy main thread nor a speech delay. XCUI tap through hittability included framework waits of 3.4–4.4 seconds. Host load, first launch, compiler and unrelated simulator work were uncontrolled. Do not promise a percentage improvement to listeners.

## Refresh execution and fanout

The [361 execution map](refresh-audit-361.md) still applies. The following boundaries were rechecked in source.

- EarshotApp starts cold maintenance once ready. Foreground return delays maintenance and retries cloud activation. BackgroundFeedRefresher schedules the OS successor and claims a single owner before automatic throttle checks. Scene cancellation and OS expiration have distinct owners. Toolbar and pull both enter SubscriptionsView.performRefresh. Manual work bypasses the automatic window. An overlap is rejected. In the focused run the automatic/manual rejection, overlapping caller cancellation and scene versus OS cancellation tests all passed.
- FeedRefreshActor reads followed shows, repair exclusions, check dates and validators off main. Cold and foreground use one network slot, manual and OS background use three. FeedService sends conditional requests, retries a stale 412/428 once without validators, handles 304 without XML parsing and passes changed bodies to RSSParser. A timeout can lengthen a pass independently of UI. FeedConditionalRefreshTests uses MockURLProtocol, including repair retry and retained download checks.
- Modified feeds can still require identity, metadata, missing-history, Queue cap, media corrections, opt-in and filtering decisions without new episodes. A 304 can change validators, check time and dismissals. The actor flushes at first durable content, ten feeds, repair boundaries and the tail. A failed batch rolls back. SubscriptionRepository refetches only affected shows and scoped rows on main. Reentry or dismissal, Queue routing, the download manager sweep and corrected files follow successful saves. The matching manager observer suppression from 362 remains. Wi-Fi and automatic opt-ins still apply.
- First content and final Inbox notifications drive active snapshots and badge consumers. Library observes refresh finish and separate revision changes. Search coalesces indexing, Queue reaches player and Watch, and cloud reconciliation can schedule a follow-up and publish user-state or catalog changes. Listening Places has independent consent. The final signal must still reach these consumers even when no arrivals were counted. Manual notifications are assembled at completion, automatic delivery uses checkpoints. The status monitor, throttle stamp, haptics, polite announcement, Library reload and separate count worker can extend work beyond the final response. The shared finish clears ownership before its activity notification. Startup restore, recovery of downloads and expiration are separate sources of work.

### Controlled repository matrix

Each row processed 288 shows. Counts are successful ModelContext save notifications observed across contexts, durable checkpoints, Inbox notifications and Queue notifications. Test configuration has no auto-queue, automatic downloads or live cloud. The injected FeedFetching responses start at decoded results. Time excludes live transport, parsing, automatic scheduling, UI, dependent system services and notification presentation. Trigger values exercise repository policy. They do not simulate OS delivery. The UI route separately exercises real toolbar ownership with a delayed synthetic feed. The 304 foreground pass follows the other phases on the same store.

| Trigger and response | Seconds original / candidate | Failed | Inserted | Saves / checkpoints / Inbox / Queue, both |
| --- | ---: | ---: | ---: | --- |
| Cold 304 | 0.322 / 0.281 | 0 | 0 | 29 / 29 / 1 / 0 |
| Pull unchanged 200, one known item | 8.438 / 6.761 | 0 | 0 | 29 / 29 / 1 / 0 |
| Toolbar changed, one arrival | 18.882 / 15.240 | 0 | 288 | 30 / 30 / 2 / 0 |
| Background, 72 timeouts and 72 delayed 304s | 1.741 / 1.716 | 72 | 0 | 22 / 22 / 1 / 0 |
| Foreground 304 | 0.363 / 0.346 | 0 | 0 | 29 / 29 / 1 / 0 |

No repository implementation changed. These single-pass times demonstrate the cost of modified responses versus 304 and the scale of measurement noise. Do not credit the Inbox change for a faster feed pass. Unchanged 200 still merits a separate metadata query profile. No safe shortcut was established.

## Top Fiction, speed and speech

Both routes traversed Discover from Inbox through Browse categories → Fiction → Top Fiction shows and all three Load 25 more actions. In the ordinary 250 ms per feed control refresh ended while 50 results were displayed, after 40.50 and 39.55 seconds respectively. A third candidate launch used 1.2 s responses and remained active through 100. The fixture terminated with this slow pass still active. The first chart tap through XCTest hittability took 2.15 / 1.95 s idle, 2.54 / 2.09 s during changes, and 1.96 s during the slower pass. These include automation. Each check used synthetic results without public requests.

At 25 results during changes, the covered Inbox performed 28 nonempty membership passes totaling 512 ms on the original and 29 totaling 451 ms on the candidate, versus zero at idle. Those intervals span many updates. Building the directory task key totaled 4.30 and 2.41 ms respectively. On the slow pass, the covered Inbox spent 77, 168, 180 and 122 ms across the four page intervals. This is repeat work worth investigating. Suppressing validation without a reliable visibility and return boundary could expose a deleted episode, stale selection or incorrect focus. No such gating was added.

The chart worker control used 288 subscriptions and a description stub. At 25/50/75/100 results it fetched exactly 25/50/75/100 unique descriptions cumulatively, including the first-four priority phase, with 25/50/58/58 followed matches. Candidate indexing took 2.73/0.41/0.40/0.43 ms and description work 0.42/0.42/0.62/0.87 ms. This exercises the service separately from VoiceOver speech and live description loading. No evidence here of a key or cache cliff at 25.

The largest chart intervals were 1,001 ms on the original at 75 after refresh and 996 ms on the candidate at 50 before completion. A measured 16 ms Inbox pass inside the latter does not account for the missing time. The probe cannot discriminate an XCTest scroll, OS scheduling, SwiftUI, busy main actor or blocking. No sustained two-second interval was identified in these post-seed samples. No claim of fixing generalized freezes, speed speech, first audible word or native rotor behavior. The [20 earlier native findings](performance-362.md#accessibility) across six failing audits remain a separate unresolved baseline. Those audits were not rerun or waived.

## Grouped Queue

**Visibility, f13e126d-4e91-446d-9831-954422b56748.** The synthetic store interleaves 835 rows across 24 distinct podcast IDs. The seed asserted 24 distinct group identities and every expected GUID in first-appearance order, including 19 groups of 35 and five of 34. QueueScreen uses position-sorted QueueItems. QueueRepository.groupedQueue fetches by position again, omits missing podcasts and groups by podcast ID. Empty search groups are filtered out. Each List Section uses QueueGroup.Kind as identity and focus key, with the existing title, count, header trait and actions. A repository fetch failure can return an empty array. No such failure was observed. There is no native rotor index in this code.

On both 26.5 and 27.2 the Queue options → By podcast route showed Program 01 with 35 episodes immediately on the first post-tap snapshot, three seconds later and on all four returns from Settings. Flat entries 001, 002, 003 became 001, 025, 049 in the first group. Seven fast upward swipes crossed Program 02 on swipe four. It was absent mid-section, reappeared on reverse swipe three and Program 01 returned on reverse swipe seven. The main title and visible rows persisted when a section header was outside the captured range. A shorter 26.5 three-swipe control never left the first group. In the [42 sampled states](post-362-queue.csv), queue denotes 26.5 and queue27 denotes 27.2. The snapshots exposed seven to ten episode buttons at a time. This sampled the first two groups only. Total test runtimes including screenshots and tree extraction were 82.9 and 102.9 s. We did not reproduce a disappearing first header at rest.

**Backward jump, 0f6ce96c-5b8d-45ca-927e-b6edf6eda6a8.** The report of roughly 24 forward and three quarters backward, then a jump to main with immediate forward recovery, remains open. The snapshot is a window of realized rows. It cannot identify the next target selected by native Headings, or establish a shared cause with missing headers. [Prior adjacent-title evidence](queue-headings-358.md) covers sequential VoiceOver only. The large fixture uses distinct titles. It does not test same-title disambiguation. Library's SubscriptionsView has a principal Library heading and individual podcast rows keyed by persistent ID, without Queue's grouping pipeline. The separate Library skip still needs screen and neighbor evidence. No focus, rotor, ordering or grouping edits were made.

## Reproduction

Xcode 27.2 (27B52) matched the installed Apple skills. Use dedicated simulators with no personal Apple account, separate DerivedData, the existing Earshot scheme, Debug and `config/NavigationPreview.xcconfig`. Keep the app default untouched. Build each variant from a separate linked checkout. For the baseline, run the candidate's post362 staging script by absolute path from the baseline repo root. Its call to the checked-in performance362 script uses the current tree and requires the historical 361 commit. Use a different destination directory per pass.

```sh
ROOT="$PWD"
RUN="$(mktemp -d /private/tmp/earshot-post362.XXXXXX)"
# Set SIM to the isolated simulator UUID and PROBES to the candidate scripts/post362 directory.
python3 -B "$PROBES/stage.py" "$RUN/source"
xcodebuild test -project "$RUN/source/Earshot.xcodeproj" -scheme Earshot \
  -xcconfig "$ROOT/config/NavigationPreview.xcconfig" -destination "id=$SIM" \
  -derivedDataPath "$RUN/dd" -parallel-testing-enabled NO ONLY_ACTIVE_ARCH=YES \
  -only-testing:EarshotTests/SubscriptionRepositoryTests/testPost362Matrix \
  -only-testing:EarshotTests/DirectoryPodcastDescriptionServiceTests/testChartWorkByPage \
  -only-testing:EarshotUITests/EarshotUITests/testPost362Routes > "$RUN/run.log" 2>&1
grep -E '^(QUERY|RESOLVE|MATRIX|CHART|UIINBOX|UIFIRST|UIPAGE)' "$RUN/run.log"
xcrun simctl bootstatus "$SIM" -b
DATA="$(xcrun simctl get_app_container "$SIM" media.payown.earshot data)"
cp "$DATA/Documents/entry362.log" "$RUN/visits.txt"
python3 -B "$PROBES/report.py" "$RUN/visits.txt"
```

QUERY reports seconds for one full worker call. RESOLVE gives iteration, always-fetch control flag, visit and seconds. MATRIX gives trigger, seconds, attempted, failed, inserted, checkpoints and the three notification counts. CHART gives results, followed matches, cumulative distinct requests and two durations in ms. UI times are seconds and include XCTest waits. The numeric app log uses monotonic ms. The report starts at the latest idle launch. It splits intervals at selection, refresh activity edges and chart pages. It counts nonempty membership checks only. The last Inbox interval includes navigation to Discover through first key construction. The startup interval begins after seeding and may include an initial empty result. Rows in the ledger identify phase by the final launch argument. A blank interval means the marker was absent. The 20 ms task is a scheduling sampler, not Instruments. Baseline ran the idle and standard refresh phases only. The third slow phase was added to ensure activity across the full chart.

For the Queue fixture use an independent source archive. The helper only edits the copy, adds a seed and a UI case, and records synthetic screenshots and hierarchy snapshots inside the simulator runner's temporary directory. Read the AUDIT lines before deleting the simulator.

```sh
mkdir "$RUN/queue"
git archive HEAD Earshot EarshotTests EarshotUITests EarshotWatch EarshotWatchTests \
  EarshotWatchUITests EarshotWatchWidgets Earshot.xcodeproj project.yml \
  docs/inbox-queue-downloads-guide.md | tar -x -C "$RUN/queue"
(cd "$RUN/queue" && python3 -B "$PROBES/queue.py")
xcodebuild test -project "$RUN/queue/Earshot.xcodeproj" -scheme Earshot \
  -xcconfig "$ROOT/config/NavigationPreview.xcconfig" -destination "id=$SIM" \
  -derivedDataPath "$RUN/queueDD" -parallel-testing-enabled NO ONLY_ACTIVE_ARCH=YES \
  -only-testing:EarshotUITests/EarshotUITests/testAudit835 > "$RUN/queue.log" 2>&1
python3 -B "$PROBES/queue_report.py" "$RUN/queue.log"
```

## Regression and rollback

Run uninstrumented tests from the linked checkout. Use the same configuration and destination arguments with `-project Earshot.xcodeproj`. The full unit selection is `-only-testing:EarshotTests`. For the focused selection repeat `-only-testing:EarshotTests/<suite>` for PlayerAudioSessionTests, PlaybackPositionPersistenceTests, PlaybackHandoffTests, ListeningPlacesEventJournalTests, InboxBadgeCountTests, DownloadManagerTests, FeedRefreshResetRaceTests, FeedRefreshStatusTests, QueueRepositoryTests, AdvancedPlaybackTests, PlaybackLogicTests, SubscriptionRepositoryTests and FeedConditionalRefreshTests.

- Both iOS 26.5 iPhone 17 and iOS 27.2 iPhone 17 Pro passed all 599 focused cases. This includes the original retained-download rollback tests. The full 26.5 unit target recorded 3,086 cases with 39 existing skips and zero failures. The full run used default gates. No private stores or missing historical fixtures were supplied. No thresholds, retry policy or workflow edits.
- Three skipped diagnostics passed in a separate iOS 26.5 run with TEST_RUNNER_RUN_CLOUD_PROJECTION_SCALE=1, TEST_RUNNER_RUN_QUEUE_LOOKUP_SCALE=1 and TEST_RUNNER_EARSHOT_AUDIT=1. CloudProjectionCoordinatorTests.testLargeMigratedLibraryFirstProjectionAndFolderReadStayBelowWatchdog measured 2.145 and 2.091 s against 5 s with 99 feeds, 948 tombstones and 53,944 episodes. Its testRemoteQueueLookupAcrossLargeDiskCatalog resolved 300 keys across 30,000 rows in at most two reads, taking 17.2–18.1 ms versus the existing per-show control at 521–550 ms. ScaleDiagnosticTests.testImportAndRefreshAudit ran three passes of 50 OPML shows and 500 episodes, retaining Queue order. Import took 831–853 ms, refresh 306–321 ms and bulk Queue add 235–243 ms. These are existing safeguards. Neither cloud nor OPML code changed.
- On 26.5 four of six selected UI cases ran successfully. Two were skipped by existing iOS 27 availability guards. The passing routes were DiscoverRouteTests.testInboxReturn and the three Inbox batch membership tests. On 27.2 all nine selected UI tests passed, including the two unavailable on 26.5. The additional three checked VoiceOver return from Inbox and Library and changed-feed Settings traversal. The Settings test compared five forward and two reverse utterances, then verified the arrival. The speed case selected 1.5×, verified the override and restored the original value. Neither case measured first audible speech.
- Exploratory failures remain part of the record. The original red recovery case failed eight assertions. The deletion race crashed the test host. An initial transport assertion failed and another test host later trapped in a tick. Xcode attributed that restart to testRemoteStartWithoutSavedEpisodeDoesNotClaimSuccess despite a preceding pass line. An overlapping initial staged UI launch terminated with SIGTERM. The serialized repeat passed. These failed attempts are excluded from the clean run counts above.
- Revert the playback commit separately for a lost seek, ignored peer reset, restart error or transport regression. Revert the Inbox commit for missing or reordered live rows, stale edits, selection, focus or cancellation regressions. Reverting it also brings back the demonstrated missing-ID trap. Neither change migrates the store. Retain the earlier InboxRepository rollback fix. No distribution or server rollback is involved.
