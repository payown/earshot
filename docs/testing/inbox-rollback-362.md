# Inbox rollback on iOS 26.5

## Scope and decision

[PR 1140](https://github.com/payown/earshot/pull/1140) at `fcf6631b` contains the application source of 1.3.2 (362), `0b5107c4`. The separate local proposal `codex/inbox-retry-362` changes that source. It is outside the distributed build. Do not classify the required failure as an environment issue or remove its test.

[The required run](https://github.com/payown/earshot/actions/runs/51709863417/job/159851191169) failed on the iPhone 17 simulator with iOS 26.5 and Xcode 27.2 (27B52). DownloadManagerTests.testFailedRemovalPreservesPlayableFileAndDurableOwner failed all three attempts, five assertions on Dismiss per attempt. One isolated execution on a new non-CI iPhone 17 simulator with no preceding tests failed the same five assertions. The existing test passed on the iOS 27.2 iPhone 17 Pro simulator. The OS comparison uses different simulated models.

## What failed

1. InboxScreen.swift lines 831–839 and 868–875 use Clear and Remove from Inbox. InboxRepository.swift lines 372–384 stage dismissal and call the common save path. Dismiss first checks the retained episode's inboxDismissed value. Clear writes the flag unconditionally.
2. Before commit, DownloadManager.swift lines 1591–1682 stage download ownership changes. File removal is deferred until after save. The failed write preserved the owner, bytes and playable file as required.
3. [ModelContext.rollback](https://developer.apple.com/documentation/swiftdata/modelcontext/rollback%28%29) should return changed models to committed state. On 26.5, the context reported no changes and a separate reader saw inboxDismissed false. The retained episode still reported true, even after awaiting AVURLAsset playability. InboxRepository.currentEpisodes therefore dropped the row. Retrying Dismiss hit the guard before save. Clear could retry with the original models but its cached list had already lost the rows.
4. On 27.2 the retained and durable values were both false. This localizes the failure to the retained model on the tested runtime. The underlying framework mechanism is unknown. There was no evidence of premature file deletion or catalog corruption.

## Controls and intervention

[All 56 observations](inbox-rollback-362.csv) use synthetic content. Each case created a fresh pair of V14 SQLite stores, one mirrored schema and one local schema with CloudKit disabled, and a unique copy of the bundled playable audio fixture. Reopen the committed store, hydrate local state without repair, fetch one episode and disable autosave. Recreate the repository on the same main context for retry. Inspect a different context before retry without refetching into the original context. Verify unchanged bytes and AVURLAsset.isPlayable after the failed attempt. No real downloads or user stores are needed.

The CSV records the retained dismissal immediately after rollback (held), pending changes (dirty), the independent reader (disk), audio playability, retained dismissal after the await and immediately before retry. The saves column counts entries to the beforeSave hook, including failed attempts. The last four columns are retry return value, committed dismissal, remaining ownership count and file existence. Each combination was observed once per OS, action and source variant.

| Control | 26.5 on original code | Interpretation |
| --- | --- | --- |
| beforeSave throws a write error on the first attempt | Dismiss reaches one save, Clear reaches two. Both retain true initially. | Reproduces after reopening a durable store |
| process calls processPendingChanges before throwing | Same stale state | Insufficient alone |
| refetch, or both processing and refetch | Both retry successfully | Fetch only the affected ID into the original context after rollback |
| readOnly sets allowsSave false on both stores, without throwing in the hook | Real Cocoa error 513. Retained true, independent reader false. Dismiss fails to reach the second save. | Reproduces without the synthetic failure hook |
| withoutCleanup disables delete after playing | Dismiss still fails before the second save | Independent of download cleanup |
| sameInsert holds the original inserted model | Same failure | Independent of reopening |

The corrected path reached both save attempts in every case. Read-only stores still rejected both saves, retained the owner and kept playback possible. All writable retries committed. With cleanup off, the owner and file remained after success as intended.

## Proposed correction and tests

Regression commit `7daa3bb4` checks both retained and saved state in the original test and adds a scoped Clear case. Before the fix, all 501 previously visible rows were filtered out immediately after failure. The new case also covers an already dismissed episode, an outside episode and zero failure notifications followed by one successful notification.

Commit `56efa827` adds nine lines only to the failure handler in InboxRepository.save. For Dismiss and Clear, capture the affected IDs before rollback, then fetch those IDs into the same context in batches of at most 500. This mirrors the existing Mark Played recovery at lines 427–431, without changing it. There is no successful-path fetch, extra save, notification, UI change, schema change, automatic retry or change to download ownership. A store that also rejects reads may still leave a stale row. Failure still returns false.

Use a separate non-CI simulator and a linked checkout at each checkpoint. Run the following selection on 26.5 and 27.2. For the original checkout omit only the new method that did not yet exist.

```sh
xcodebuild test -project Earshot.xcodeproj -scheme Earshot -configuration Debug \
  -destination "id=$SIM" -parallel-testing-enabled NO \
  -only-testing:EarshotTests/DownloadManagerTests/testFailedRemovalPreservesPlayableFileAndDurableOwner \
  -only-testing:EarshotTests/InboxBadgeCountTests/testFailedScopedClearRestoresRetainedRowsAndRetryPostsOnlyAfterCommit \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
```

## User-facing reproduction

In a disposable Debug copy, use the built-in queue screenshot seed and open the Inbox tab after launch. At the existing beforeSave hook in InboxRepository, inject a single file-write error for the first explicit removal in each launch. Use a fresh launch per case. Leave the second attempt fault-free. Neither the hook configuration nor the UI automation was added to the app. The actual read-only store comparison above covers an independent source of failure.

1. Swipe the first episode partway right and tap Remove from Inbox. Check that the first two rows remain. Retry and verify only the first row disappears.
2. Open Inbox options, select Clear inbox and confirm. Both rows must remain. Repeat the full command and confirm both disappear.

On the iOS 26.5 simulator both original journeys failed at the first row check. Both corrected journeys passed, including the second attempt. These were touch interactions. Speech and physical VoiceOver focus were not measured. No installed phone app, real subscriber library or public feed was used.

## Regression selection and review boundary

At `56efa827`, the same 253 selected tests ran with zero failures and zero skips on each of iOS 26.5 and 27.2. The selection included DownloadManagerTests, DownloadsInboxLogicTests, InboxBadgeCountTests, InboxExpirationServiceTests, InboxHistoryMaintenanceTests, QueueRepositoryTests and three CloudProjectionCoordinatorTests covering independent dismissal, newer reentry and legacy projection. No source probe was present during these runs.

Review this as a separate correction against `codex/reconcile-362-final`. Its only application diff is the failure handler. The original PR remains blocked. If incorporation is approved, explicitly record the divergence from the 362 binary, rerun the full required PR gate on the resulting head and verify the independent post-merge main run. These local results do not substitute for those checks.
