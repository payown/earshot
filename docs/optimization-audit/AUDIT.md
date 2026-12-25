# Earshot findings register

Source locations refer to the [starting tree](https://github.com/payown/earshot/tree/978d6b620b77102ff155d8e6958ef673baf0714c). Phone feature paths are under Earshot/Features. Confidence refers to the finding as stated. Only measured entries have runtime estimates. Review scope covers the native source tree, tests and project configuration through repository-wide searches and targeted source review. Coverage varies across the 324 Swift files.

## Follow-up disposition

The original descriptions below preserve control behavior and rollback guidance. The following evidence supersedes their initial confidence and status. Use [results](RESULTS.md) for measurements and [approval decisions](REMEDIATION-PLAN.md#michaels-approval-decisions) for the protected cases.

- **PERF-006 stays open.** Four moves still reached Podcast settings in every phase on repeat. An automation timing difference cannot explain the historical CPU stall or speech latency.
- **PERF-007, PERF-008 and PERF-009 were confirmed and approved by Michael.** b4470d87 keeps Done during selection. In 35999590 the selection summary counts successful saves, with cleanup in a separate local context only after commit. f92da313 refreshes a failed row before retry. 08527b27 protects a legacy download that lacks both a feed URL and a transfer ID. In 9bd94c3f Watch action handlers check persistence before success and Queue callbacks. A failed action restores the clean starting state and refetches retained instances. Revert the corresponding commit if the approved outcome regresses. These changes do not redesign single-swipe speech, unrelated bulk actions or the background downloader. See the failure evidence and remaining risks in [results](RESULTS.md).
- **PERF-010 is confirmed and addressed in code.** WatchPlayer now guards initial seek persistence and periodic callbacks and retries from saved position. Toggle and remote Play both cover newer peer progress. Explicit zero persists. The controlled callback does not cover an AVPlayer seek returning false or a live Watch handoff. Revert 060da77b, e9b87d3f and 32e9d576 together if needed.
- **PERF-011 is confirmed and addressed in code.** SubscriptionRepository routes the same-GUID repair after commit. FeedRefreshActor captures ownership, then publishes the replacement token under the LocalRuntimeState lock only on success. DownloadManager validates the durable source and owner before and after suspension and checks all durable file owners. Review 11ce84bf with afb1630e. Test interrupted OS transfers and termination between commit and restart before release.
- **PERF-013 is addressed.** WatchPlayer skips sorted reloads only for a clean position checkpoint. WatchLibrary still saves and publishes. An unrelated insert forces a reload. Revert 15762c5d independently.
- **PERF-014 is addressed for measured inputs.** In CloudProjection, compact position snapshots avoid the additional explicit Played lookup. Bookmark application reuses up to 128 successful matches within the synchronous pass, keyed by canonical feed and GUID. Never cache a miss. Many distinct episodes still require individual fetches. Avoid grouping failures without separate error tests. Revert 0d8c74ef.
- **PERF-015 is addressed.** Unrestricted imports visit the next candidate window. Capped imports inspect the full suffix, including at zero slots. Both production callers deduplicate canonical URLs. The scalar store scan per window remains. Revert 190edd0b for a capacity or progress discrepancy.
- **PERF-016 is addressed for the measured repeated work.** FoldersScreen groups the current query results per render. WatchQueueView shares one sorted array for row presentation. Duplicate counts and first-match identity rules are preserved. Revert 3ae0110e or 981c02a3 separately. Further measurements are needed for deep trees and actual speech latency.
- **PERF-017 is partially resolved.** SubscriptionsView lines 175–191, 226–232 and 671–686 show the complete title and author with stronger text contrast. There are three unfiltered flags on iOS 27.2 and five on 26.5. The final 26.5 repeat supplied all three previously missing contrast crops at the tab bar. The [matched scroll comparison](RESULTS.md#perf-017-follow-up-at-ddc84e26) showed the 27.2 contrast failures moving between rows as they crossed the bars. The heading is complete with limited enlargement. The visible Personal Audio label wrapped without loss. Confirm readability on hardware. Revert 5080e871 if readability or focus regresses.
- **PERF-018 has a measured mitigation.** CloudProjection lines 1089–1125 and 1189–1220 exclude up to 800 exact ASCII strings known to canonicalize to inactive feeds. These strings cannot match any active target. The coordinator fetches the current candidates after taking each gate, including newly arrived aliases, deletions and changed winners. The test inspects intermediate commits as well as final membership. No persisted index, copied models or per-pass remote winner is used for admission. The fallback still scales with other active feeds and unfiltered tombstones. Revert the filter in 83eb7c72 if the minimum OS handles the predicate differently.

## Findings addressed on this branch

### PERF-001. Watch Queue removal can be undone by an unrelated reorder

P1. High confidence, deterministic failure. EarshotWatch/WatchCloudSync.swift 415–453, pullQueue, and WatchLibrary.swift 256–310, repairLegacyIdentities. Insert a removed item with membership time 200 and order time 100. Reconcile a phone contribution with membership 50 and order 300. The old code restored position 3. The order-only branch treated a move as permission to queue. Duplicate repair also let the last order win membership.

Require an existing member for order-only updates. Choose duplicate membership before order, bootstrap an undated queued copy above untouched state, and keep real removals authoritative. Regression tests cover fresh-context reads, undated outbox staging, reordered survivors and stale peers. Medium risk where older installs lack clocks. No new wire fields or migrations. Exact equal-time cross-device policy still needs paired testing. Roll back the two Queue commits together if divergence occurs. See [Queue sync history](../watchos-queue-sync-311.md).

### PERF-002. Watch reconciliation repeatedly parses the same feeds

P1. High confidence, measured. EarshotWatch/WatchCloudSync.swift 199–211 and 337–373. pullSubscriptions scanned all episodes per subscription, then applyPairedQueueTitles searched podcasts for every episode. Both repeatedly canonicalized URLs on the main actor. Reproduce with testWatchLibraryScale. Five-pass median fell from 492.50 to 41.33 ms for 100 shows and 1,000 episodes.

Use one temporary index per pass, rebuilding after Queue shell creation. Keep the first local alias, original canonicalization, remote deletion filtering and local title precedence. Low to medium risk from alias collisions. Verify path case, orphan, newer local, newer peer and title fallback. Expect linear title matching only. Remaining per-feed state fetches still matter. Revert the WatchCloudSync lookup diff independently of membership. See [Watch architecture](../watchos-architecture-2026-11-06.md).

### PERF-003. Watch Inbox repeatedly searches subscriptions

P2. High confidence, measured. EarshotWatch/WatchLibrary.swift 576–580, inbox. Read the home count with the same scale fixture. Each eligible episode previously walked podcasts until a raw URL matched. Median fell from 42.85 to 1.42 ms with one transient Set. Preserve exact raw membership and episode order. Low risk, linear additional space in show count. Check dismissed, played, orphan and path-case variants. Restore the previous filter if membership changes. See [Watch accessibility review](../watchos-accessibility-review.md).

### PERF-004. Library resolves display names inside the sort comparator

P1. High confidence, measured. Subscriptions/Presentation/SubscriptionsView.swift 129–145, sortedPodcasts, and Earshot/Data/Models/Podcast.swift 193–196. Alphabetical comparisons canonicalized both feeds and normalized both names repeatedly. Run testLibrarySortMetrics with both flags. On 1,000 unsorted models the median fell from 173.41 to 9.55 ms. The existing title-sorted fetch is a substantially easier input.

Decorate each item once, sort with the same localized key and full-title tie break, discard the snapshot. No retained cache. Last-published sorting stays unchanged. Low risk from ordering changes. Test 1,000 title reads, numeric order, accents, ties, overrides, rename and VoiceOver focus. Revert the Library sort commit if order changes. See [baseline methodology](BASELINE.md).

### PERF-005. Repeated transport changes start duplicate artwork loads

P2. High confidence, deterministic loader count. Player/Data/PlayerService.swift 4607–4662 and 4694–4722. Send 20 loads for a common URL while the loader waits. Before success the previous lastArtworkURL guard allowed 20 loader calls. The new owned task allows one. HTTP request count and byte volume remain unknown.

Cancel ownership on URL change or clear, retain generation checks after suspension, permit retry after nil. Medium risk from late completion or stale lock screen art. Run PlayerAsyncMetadataTests including A to B to A, stop and retry. Verify real remote, local and absent cover transitions with [the playback checks](VOICEOVER-TEST-PLAN.md). Revert the PlayerService commit for stale artwork.

### PERF-012. A shared GUID causes alternating Listening Places exports

P1. High confidence, deterministic. ListeningPlaces/Domain/ListeningPlacesFormat.swift 8–14 and Data/ListeningPlacesService.swift 123–190, 260–290. Record IDs prefer the GUID over the enclosure URL. Prepare three snapshots with a dated public episode, a device-only episode with the same GUID but no progress and an unrelated public episode. Stage synthetic approval for both shows. Before the fix the shared ID was included, withdrawn, then included. This would cause unnecessary writes and ambiguous attribution. No private audio or actual external disclosure was observed. Production publishing requires public evidence. The reproducer explicitly provides that evidence in a disposable test.

Apply the existing private-match rule to generated and prior IDs together before encoding or capping. Remove corresponding signatures and timestamps, keeping unrelated records. Require stable output, legacy withdrawal, unchanged local progress and no extra payload on repeat. Medium risk. Mixed exports without previous records now need an attribution scan when there are candidates. A withheld zero may need a new local event after the conflict clears. Validate delayed approval, cancellation and device-only withdrawal before rollout. Revert the snapshot commit independently if needed, keeping ambiguous records out of external files during investigation. See [Listening Places design](../listening-places-1.2.0-plan.md).

## P1 findings at the first audit checkpoint

### PERF-006. A busy stall remains unattributed during VoiceOver navigation

Measured event, high confidence in occurrence and low in attribution. EarshotUITests/EarshotUITests.swift 66–110, testPodcastSettingsVoiceOverCallLatencyIdleHeldAndSettled. Debug, 288-show seed. Instruments recorded 486 ms at 92% mean main-thread CPU. Symbols were insufficient to isolate a function. The global Settings tab and per-show settings button are distinct. The [build 331 Add Podcasts check](RESULTS.md#historical-build-331-report-add-podcasts-after-unlock) in FolderPodcastPickerView.swift 14–62 is a separate historical lead. Do not assign the stall to a specific screen or a library-size threshold.

Repeat on a supported phone with matching symbols and SwiftUI dependencies, then isolate expensive work and repeat rapid forward and backward navigation. Medium risk of stale UI or reordered focus if loading changes. Expect fewer stalls above 100 ms. Keep existing presentation until attribution. Revert any later scheduling experiment independently. See [trace limitations](RESULTS.md).

### PERF-007. Inbox selection can lose Done

High confidence by inspection. Inbox/Presentation/InboxScreen.swift 372–394, 439–454, 486–499 and 604. Select the last item in a filtered folder and remove it remotely. The toolbar condition hides Done with an empty Inbox while selection disables the folder picker. A listener may lose their exit. Keep Done while selecting after approval. Check empty scope, filter, subsequent selection and focus using the existing stale-selection fixture. Medium focus risk. Revert only the toolbar change. See [Inbox guide](../inbox-queue-downloads-guide.md).

### PERF-008. Bulk Played reports requested count even on partial failure

High confidence by inspection. InboxScreen.swift 809–817, markSelectedPlayed, and Inbox/Data/InboxRepository.swift 397–416 and 455–479. Select N episodes and inject a failed Queue lookup or store save. The UI unconditionally announces N. Each row can perform Queue resolution, cleanup, save and notification. A rollback does not undo filesystem operations. Actual file loss was not reproduced.

Require a durable result and attempt-owned cleanup after commit before batching. Preserve started, shared and retained audio and sync clocks. Test mixed failures, notification count, relaunch and exact focus. High data and speech risk. Needs sign-off for announcements. Keep the old path available until failure injection passes. See [download validation](../download-activity-validation.md).

### PERF-009. Watch success feedback can outlive failed persistence

High confidence by inspection. EarshotWatch/WatchLibrary.swift 458–564 and 584–590. Inject a failed save during enqueue, mark or bookmark. persist catches the error but callers continue with success announcements or Queue callbacks. Return a commit outcome, isolate staged changes and verify a fresh context and peer outbox. High risk from rolling back unrelated work. Approval required for different speech. Revert the caller and result changes as a unit. See [Watch testing](../watchos-device-testing.md).

### PERF-010. Watch pause during initial seek may publish zero

Probable, medium confidence. EarshotWatch/WatchPlayer.swift 191–211, 257–267 and 420–425. Resume at 600 seconds with a slow source and pause before initial seek completes. A provisional zero can reach savePosition after seek invalidation. WatchLibrary.swift 593–598 can interpret a backward jump as a reset. Actual timing and peer overwrite remain unverified.

Keep the last confirmed position until the owning seek completes. High risk because an explicit seek to zero must survive. Require a controllable seek seam, cancellation, immediate pause, handoff and two-device reset tests. Revert the seek guard if it drops intentional resets. See [handoff plan](../playback-handoff-plan.md).

### PERF-011. Single-show refresh omits the corrected-media handoff

High confidence in the missing call by inspection. Subscriptions/Data/SubscriptionRepository.swift 708–749 versus 878–880. Refresh a downloaded episode with the same GUID and corrected enclosure in EpisodeListView. FeedRefreshActor.swift 768–769 and 1794–1799 return media repair work. The single-show path ignores it. A replacement may be missed. Destructive cleanup was not exercised.

Instrument a downloader spy and check changed attempt ownership before and after every suspension in Downloads/Data/DownloadManager.swift 861–902. Preserve shared files, history and Queue. Then share post-commit repair between refresh paths. High risk of deleting a newer transfer. Revert routing independently. See [download validation](../download-activity-validation.md).

### PERF-018. Large phone projection exceeds its five-second test budget

High confidence in measured overrun under load, medium confidence in contributors. Earshot/Data/Persistence/CloudProjection.swift 1084–1110 and 1154–1205, reconcile and applyRemoteActiveSubscriptionWhileLocked. Run the on-disk stress command in [baseline](BASELINE.md). In a mixed simulator workload first and repeat reconciliations took 7.873 and 7.203 seconds. The separate test run with no concurrent UI load passed at 4.339 and 4.161 seconds. All three count assertions held. This measures background reconciliation duration. No actual watchdog termination was observed.

For 99 active subscriptions with 948 tombstones, the locked read fetches and filters all 1,047 projections per active feed, up to 103,653 row checks before identity repair. This differs from the downstream episode work in PERF-014. Separate the time for locked lookup, duplicate repair, saves and episode publication with local signposts. Investigate a bounded lookup with an alias-safe fallback. Require both passes under five seconds and re-read under the gate after competing unfollows, newer tombstones, catalog promotion and cancellation. High risk of reviving removed subscriptions if a pass-wide snapshot replaces the locked read. Keep the current recheck until fault injection proves equivalence. Revert lookup changes alone. See [projection storage](../sync-a1-storage-map.md).

## P2 findings at the first audit checkpoint

### PERF-013. Watch progress checkpoints reload three collections

High confidence by inspection. WatchPlayer.swift 389–425 to WatchLibrary.swift 330–338 and 584–590. Play past multiple 15-second boundaries. Each persistence pass fetches sorted shows, episodes and bookmarks and schedules local change handling. This predicts 12 fetches per steady minute at 1×, excluding sync. Measure allocations and battery before separating position-only saves. Preserve outbox, update visibility and retry. Medium risk. Compare lifecycle pause, restart, completion and widget state, reverting only the checkpoint split. See [Watch playback](../watchos-playback-quality-314.md).

### PERF-014. Cloud projection re-reads subscriptions and episodes

High confidence by inspection. Earshot/Data/Persistence/CloudProjection.swift 2317–2334, 2938–2941, 2994–3017 and 3692–3755. Send a position-only snapshot, then reconcile multiple bookmarks. The followed-feed scan precedes a second scalar scan and per-feed lookup used for explicit Played checks. Bookmark resolution repeats singleton lookup. Count fetches on a disposable projection store before pruning non-explicit keys and grouping lookups. Keep canonical alias handling, current membership and stale Played protection. Medium risk from stale clocks and fetch errors. Test reordered snapshots, tombstones and bookmark conflicts. Revert lookup changes without changing schema. See [storage map](../sync-a1-storage-map.md).

### PERF-015. Import preflight repeatedly visits the remaining catalog

High confidence by inspection. Subscriptions/Data/FeedRefreshActor.swift 965–1006 and 1146–1178. For 300 distinct eligible URLs in windows of three, the decreasing suffixes contain 15,150 candidates before commit checks. The 50-feed import timing includes other work. Measure gate waits and repeated scalar reads separately. Limit unlimited-plan preflight to the active window only after testing duplicate URLs, cancellation, capacity transitions and commit-time rechecks. Medium risk of over-enrollment. Restore full preflight on discrepancy. See [scale rules](../../.claude/rules/performance.md).

### PERF-016. Folder and Watch rows repeat collection work

High confidence by inspection. Folders/Presentation/FoldersScreen.swift 106–118 and 157–242 recount memberships for visual and spoken rows and sort siblings repeatedly. EarshotWatch/EarshotWatchApp.swift 555–561 and 716–725 reads sorted Queue for position and count. Profile 100 folders and long queued lists while navigating. Prefer one count and sibling snapshot per render and one ordered Watch snapshot. Medium risk from stale positions and action availability. Preserve duplicate counting, identity, labels and move behavior. Compare rotor and spoken order, revert derived values independently. See [folder picker review](../testing/2026-09-24-folder-picker-performance.md).

### PERF-017. Library truncates at maximum Dynamic Type and raises contrast flags

High confidence from the default audit and independent simulator inspection. EarshotUITests/EarshotUITests.swift 2628 at 3f370bc6, testSeededLibraryAccessibilityAudit. Open the seeded Library and use the largest accessibility size. Its heading becomes “Libr…” while the default size fits. The navigation title has limited space. Counts and authors using secondary styling drew contrast flags. The first baseline audit stopped after a near-threshold warning, so the full set of 12 candidate flags cannot establish a new regression. See [candidate results](RESULTS.md).

Inspect the flagged element with Accessibility Inspector and repeat at largest text, light and dark, increased contrast and Reduce Motion. Require no clipped content or lost actions. Medium risk of changing native semantics. Obtain approval before changing labels or focus. Revert any later appearance change if other settings regress. See [VoiceOver plan](VOICEOVER-TEST-PLAN.md).

## Cross-cutting review and decision record

### Presentation and persistence

RootView.swift 53–248 isolates badge reads from playback ticks. The live Inbox uses background ID snapshots and generation checks, with main-context resolution in chunks. The old badge benchmark deliberately exercises an expensive alternative. Its extrapolated CPU is not current idle CPU. SettingsScreen uses native links and environment stores without a whole-episode query. SubscriptionsView uses a scalar descriptor. Its worker at 1053–1081 still counts per podcast, with cancellation forwarding. EpisodeListDataSource pages 100 models and uses a separate partial-scan actor. QueueRepository.add performs a single ordered batch and compaction, while grouped and search rendering still scales with Queue length. Reviewed Folder, search, Downloads, Stats, player, onboarding, sheet and adaptive navigation patterns for repeated work and identity changes. No evidence justified replacing controls, moving focus or changing view architecture.

The [SwiftUI performance guide](https://developer.apple.com/documentation/xcode/understanding-and-improving-swiftui-performance), [performance analysis tools](https://developer.apple.com/documentation/swiftui/performance-analysis) and [WWDC25 Instruments session](https://developer.apple.com/videos/play/wwdc2025/306/) distinguish expensive bodies from frequent invalidation. PERF-004 removes demonstrable comparator work. The missing update track leaves dependencies and update frequency open for PERF-006 and PERF-016.

Use [FetchDescriptor](https://developer.apple.com/documentation/swiftdata/fetchdescriptor) to bound candidate rows before evaluating enum-based eligibility. Whole-library counts cannot replace exact eligibility. A captured array across optional podcast relationships has a documented project failure mode in InboxRepository.swift 65–70. Keep [ModelContext](https://developer.apple.com/documentation/swiftdata/modelcontext) and [ModelActor](https://developer.apple.com/documentation/swiftdata/modelactor) ownership local and pass IDs or snapshots. No evidence justifies an index migration. StoreMigration guards old and newer stores. Keep [migration plans](https://developer.apple.com/documentation/swiftdata/schemamigrationplan), V14 and prior snapshots frozen. Cloud records, app data and device-local state remain separate.

### Playback, concurrency and background work

Reviewed PlayerService load, route and interruption observers, item replacement, periodic callbacks, seek generations, chapters, speed, sleep, background playback, remote state and teardown. PlaybackLogic.swift 315–396 separates five-second persistence, 15-second metadata and 60-second projection thresholds. Discontinuities have independent writes. No interval, audio processing or command behavior changed. Existing main-thread session warnings warrant physical trace attribution. The [audio session guidance](https://developer.apple.com/documentation/avfaudio/avaudiosession), [time observation lifecycle](https://developer.apple.com/documentation/avfoundation/monitoring-playback-progress-in-your-app) and [remote command center](https://developer.apple.com/documentation/mediaplayer/mpremotecommandcenter) inform the pause, interruption, route and lock screen checks.

A text scan found 36 detached-task references and 18 unchecked Sendable references across phone and Watch, including comments. Counts are review leads. ArtworkCache protects mutable resources with locks. A lock cannot prove callback ownership across an await. In PERF-005, follow [Swift data isolation](https://www.swift.org/migration/documentation/swift-6-concurrency-migration-guide/dataracesafety/) and [task cancellation semantics](https://docs.swift.org/swift-book/documentation/the-swift-programming-language/concurrency/) by retaining main-actor ownership and checking generation after awaits. Cancellation alone cannot invalidate an already returned image. The local file read may finish even after cancellation. No new unchecked conformance, timer or logging payload.

### Network, sync and Watch

FeedService.swift 144–245 separates metadata from full parsing, sends validators and handles conditional responses. RSSParser handles date variants and enclosure metadata. FeedRefreshActor.swift 76–85 and 169–232 bounds producer slots by trigger and cancels outstanding work. Saves group ten refreshes. Bulk subscription saves group two and OPML starts with ten episodes. High-water marks separate initial backfill from genuinely new episodes. Review republished items separately from new GUIDs. ArtworkCache.swift 127–264 uses bounded URL caching and downsampling. DownloadManager owns attempts and journal recovery, and Wi-Fi deferral must survive relaunch. Follow [URLSession](https://developer.apple.com/documentation/foundation/urlsession), [background transfers](https://developer.apple.com/documentation/foundation/downloading-files-in-the-background) and [task scheduling](https://developer.apple.com/documentation/backgroundtasks/bgtaskscheduler) when checking expiration, file moves and attempt ownership for PERF-011. No real server failure or cellular policy change was induced.

Listening Places uses user-selected file storage, which can include a Dropbox provider. The projection store and paired queue overlay are separate. PhoneWatchConnectivity.swift 279–361 publishes state. Immediate paired Queue snapshots are disabled by PairedQueueTransportPolicy in Earshot/Core/PairedQueueProjection.swift 9. The paging code is dormant under that policy. Preserve fallback and generation rules because [WCSession](https://developer.apple.com/documentation/watchconnectivity/wcsession) immediate messaging depends on reachability. WatchWidgetSnapshot.swift 7–23 reloads timelines on changes or expiry. The widget checks freshness against 24 hours. No phone polling or widget timeline change was introduced.

The roughly 4,900-line PlayerService and 4,200-line CloudProjection warrant small extractions only with behavior tests. App Intent entity resolution filters bridge content and retains existing identifiers. Existing warnings include missing explicit SwiftData import in EpisodeRow, sendability at player callbacks, deprecated confirmation in LibraryAutomationIntents, and actor isolation in test setup. No suppressions added. No changes to reset, purchase views, privacy policy, legacy DB deletion, project settings, archived Flutter code or synchronization formats.
