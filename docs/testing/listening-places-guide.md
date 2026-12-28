# November 30 Listening Places guide conformance

Sam supplied the 24 expected results from section 14 and the relevant rules from sections 4, 7 and 8 on December 27. The examples here use synthetic dates and identifiers. The original worked examples outside the supplied text have not been verified. No account access was used.

The source audit uses the feature branch on facbe06edd9df7be635aa697f6ccd60cecbf10a6. The table describes observed host tests. **Wire** runs Earshot's production parser and planner via the same Swift functions as XCTest. **Store** runs the SwiftData graph with a reduced schema and empty CloudKit intents. **Files** uses the production coordinated file transport on a local temporary directory. **Cast** uses the source at quill-cast-v2.0.0-build.1. For simulator results see the [native run record](listening-places-369.md).

| Case | Result | Evidence |
| --- | --- | --- |
| 1 | 40 min against 40 min 8 s, newer peer accepted without a disagreement | Wire and Cast |
| 2 | 40 min against 52 min, newer peer accepted with one disagreement at Cast's five-minute threshold | Wire and Cast |
| 3 | Newer local position survives a larger older peer position | Wire and Cast |
| 4 | Equal local and peer timestamps choose the peer | Wire and Cast |
| 5 | Missing updated_at ranks below a known event and wins against a known empty history. Unproven legacy history remains protected | Wire and Cast missing-time comparison |
| 6 | Three device files for one episode choose the newest in either enumeration order | Wire and Cast |
| 7 | Newer removal wins as a reset. The journal retains its timestamp to prevent resurrection. The outgoing record is retired, the local episode kept | Wire and Cast decision. Native test testResetRetiresOwnedRecordAndRelaunchDoesNotRewriteFractions covers the file and episode |
| 8 | Empty records leave the current event intact | Wire and Cast |
| 9 | Version 2 counted as unsupported, valid sibling still usable | Wire and Cast |
| 10 | Unknown podcast9 namespace contributes no playback entry and the following episode survives | Wire |
| 11 | 3 MiB rejected before JSON decoding, reported and valid sibling usable | Wire and Cast |
| 12 | Truncated JSON reported separately, good device still processed | Wire and Cast |
| 13 | A file 200 days old is excluded without deletion | Wire and Cast |
| 14 | Three-day future time corrected to written_at | Wire and Cast. If both dates are far ahead, iOS holds the row to avoid a moving clock |
| 15 | Played with zero position remains finished | Wire and Cast |
| 16 | 3,750 seconds clamped to 3,600 | Wire and Cast duration clamp |
| 17 | Foreign edit blocks replacement and removal. Original changed bytes survive | Files and Cast ownership checks |
| 18 | Identical snapshot returns no publication. Repeated Cast write returns false | Store, Wire and Cast |
| 19 | Removing write permission produces a permission error and preserves bytes | Files with mode 0555. Injected native service test covers listener message and retry |
| 20 | A slow clock after 14:00:00 emits at least 14:00:01 | Wire and Cast |
| 21 | Whitespace, HTTPS case, port 443, fragment and slash variants produce sub:c411762416eb5a9a for the test path and query | Wire and Cast |
| 22 | One tokenized feed counted as excluded, no title, URL or record issued | Store |
| 23 | Unfollow, deliberate refollow, replay old removal leaves one followed row | Store |
| 24 | Unrecognized shelf_rank integer 17 survives manual review, reopening the store, re-encoding and a Cast sync | Store and Cast. Opaque bags and arbitrary unknown text are intentionally excluded |

## Named evidence by case

The named entry points below distinguish source paths from proof of execution. All five guide XCTest methods and all 15 Swift Testing library tests passed in the [integrated native run](listening-places-369.md). Tests live in [ListeningPlacesGuideTests.swift](../../EarshotTests/ListeningPlacesGuideTests.swift), [ListeningPlacesServiceTests.swift](../../EarshotTests/ListeningPlacesServiceTests.swift) and [PlacesLibraryTests.swift](../../EarshotTests/PlacesLibraryTests.swift).

- **Examples** runs testNovemberPlaybackAndIdentityExamples, the same ListeningPlacesGuide.run used by domain.sh.
- **Manual** runs testManualSyncPersistsGuidePlaybackAndReportsInvalidSiblings. It invokes ListeningPlacesService.syncPlaybackNow against seven synthetic files, checks the saved rows from a second context and repeats the read. It is a service test, not a tap or physical playback test.
- **Library** runs testReviewedExtrasExclusionAndDeliberateResubscribe. It shares ListeningPlacesGuide.library with store.sh.
- **Reset** runs testResetRetiresOwnedRecordAndRelaunchDoesNotRewriteFractions with local files.

| Case | Integrated source | Named check and boundary |
| --- | --- | --- |
| 1 | ListeningPlacesMergePlanner.disagreement | Examples and Manual, 8-second change excluded from conflict count |
| 2 | ListeningPlacesPlaybackReceiver.applyParsed | Examples and Manual, large gap counted. testReleaseServiceReadsPeerWithoutWritingOwnFileAndDefersLoadedEpisode checks status |
| 3 | ListeningPlacesMergePlanner.decide | Examples and Manual. testNewerBackwardSeekWinsAndOlderFurtherProgressDoesNot |
| 4 | ListeningPlacesMergePlanner.decide | Examples and Manual. testRemoteTiesBeatLocalAndRemoteOrderIsDeterministic |
| 5 | ListeningPlacesInboundParser.parse and ListeningPlacesEventJournal.read | Examples and Manual. testUnknownLegacyStateIsNeverAssignedImportOrExportTime protects migrated history |
| 6 | ListeningPlacesPlaybackReceiver.applyParsed | Examples reverses enumeration. Manual uses three actual peer files |
| 7 | ListeningPlacesSnapshotLoader.attributableRecordIDs | Reset and testNewerResetWinsButOlderResetCannotClearProgress |
| 8 | ListeningPlacesMergePlanner.decide | Examples and Manual. No publication as a side effect of receive-only consent |
| 9 | ListeningPlacesInboundParser.parse | Examples and Manual. testOversizedAndWrongFormatFilesFailBeforeRowsAreUsed |
| 10 | ListeningPlacesInboundParser.validEpisodeID | Examples and Manual, sibling episodes accepted |
| 11 | ListeningPlacesFileTransport.readOtherDeviceFiles | Examples, Manual and testOtherDeviceReadIsNonCreatingBoundedAndIndependentPerFile |
| 12 | ListeningPlacesPlaybackReceiver.parsePeerFiles | Examples and Manual, truncated sibling included in skipped count |
| 13 | ListeningPlacesInboundParser.parse | Examples, Manual and testOldDeviceIsFlaggedButNeverDeleted |
| 14 | ListeningPlacesInboundEntry.effectiveUpdatedAt | Examples and Manual, corrected clock checked in the journal |
| 15 | ListeningPlacesPlaybackReceiver.applyParsed | Examples and Manual, fresh context checks played state and zero seconds |
| 16 | ListeningPlacesInboundParser.parse | Examples and Manual, persisted value clamped |
| 17 | ListeningPlacesService.verifyDigest and coordinated replacement | conflictAndRecovery and testGuardedDeviceFileReplacementPreservesChangedContents, local files |
| 18 | PlacesPublication.compose and ListeningPlacesSnapshotLoader.prepare | Library, Reset and realServiceFirstReviewRestartAndWithdrawal |
| 19 | ListeningPlacesService.fail | testReadOnlyProviderReportsFailureAndCanRetry, injected denial and writable retry. transport.sh uses actual local permissions |
| 20 | ListeningPlacesFormat.nextStamp and ListeningPlacesEventJournal.stageLocalMutation | Examples and testRapidMutationsAdvanceClockWithinOneSecond. guide.py checks Stable's guard_clock_skew |
| 21 | ListeningPlacesSubscriptionIdentity.canonicalURL | Examples and testSubscriptionIdentityMatchesMergedQUILLCanonicalExamples |
| 22 | PlacesLibraryStore.snapshot | Library and privateAndMalformed. testNativeWriterFailsClosedWithoutPublicProvenance covers episode eligibility |
| 23 | PlacesLibraryStore.merge | Library, tombstoneAndResubscribeRetainCatalog, disclosureChangeDoesNotSupersedeAnUnfollow |
| 24 | PlacesRow.decode and PlacesPublication.compose | Library checks the review decision and exact returned integer. guide.py reads the emitted file through Stable sync_interchange |

The separate testListeningPlacesSubscriptionReview drives the listener-facing Settings, Sync Now, Apply, Finish, disconnect and Library path. It does not test all 24 cases in the UI. stableCastThreeLevelsThroughSwiftData, singleFolderPeerAndReorderedReview, unsafeFolderDeletionAndCycles and castLifecycleReplay exercise native folder and membership paths. Android Exchange uses a stand-in DAO. No result here establishes physical VoiceOver speech, live provider propagation, live Simulcast behavior or a Windows or Android UI run.

## Limits and safety checks

- Cases 1 and 2 use Cast's 300,000 ms threshold. Only a winning, applied peer event counts. An already consumed event cannot announce a new disagreement. Unknown timestamps are never promoted to the import time.
- Automatic Queue checks consult consented cached peer results. Only launch and user actions read the provider for incoming changes. Loaded-item checks still run at application and save. A known empty history and an unverified legacy checkpoint are different states.
- The first review checks the outgoing records again at completion. New or changed outgoing rows require inspecting a refreshed preview. Follows requiring proof and folder deletions cannot bypass review. Sharing is off until the decision persists.
- Unknown subscription fields are limited to small reviewed numeric ordering hints. A maximum of four fields with simple names ending in _rank, _index or _order and values from 0 through 9,999 can be presented. Sensitive names and opaque payloads stay out. A new or changed hint requires explicit review even with automatic following enabled. The synthetic shelf_rank is a test input, not a new protocol field. A known Cast favorite and numeric folder sortOrder are carried separately. This is intentionally narrower than arbitrary passthrough.
- Private feed proof, the free limit, collisions and independent sharing choices apply before publication. A removed peer record never authorizes deleting episodes, queue items or downloads. A folder removal cannot discard private members. Parent links and wire membership ordering are separate from the listener's native show ordering.

## Build 371 safety checks

Use disposable folders and synthetic shows. Do not reconnect a real shared folder to reproduce an earlier removal.

- A recognized subscription or folder record that fails validation makes a scan incomplete. Ignore competing events for its ID in either file order. Hold removals and first sharing until the scan is complete. A valid unrelated follow can still reach review. Keep speed, clock and URL validation intact.
- Switching folders or disconnecting retires prior exchange events, pending deletions and review decisions. Keep the local catalog protection used by private Apple sync. Verify both the new preview and the written file. Verify the old file is unchanged. Reselecting the same verified folder with the same writer preserves continuity.
- After initial review, enabling folder names and memberships, titles and artwork, speed or the device label requires another review. Check the outgoing list before finishing. Folder names can include empty folders and folders with only excluded shows. Disabling exchange during a pending review still requests withdrawal of existing shared records.
- A fix cannot retract files already read or infer what somebody previously followed. If a show went missing on 370, check the local Library before sharing again. Keep the app installed.

## Reproduction

From the isolated worktree with the [pinned dependencies](listening-places-369.md) available, run the following commands.

```sh
work=$(mktemp -d)
bash scripts/places/domain.sh "$work"
bash scripts/places/transport.sh
bash scripts/places/store.sh "$work"
python3 -B scripts/places/guide.py "$work/guide-reviewed.json"
python3 -B scripts/places/peers.py "$work/places-synthetic.json"
```

These scripts do not launch simulators, use a cloud provider or contact a feed. The native runner uses the simulator test's own emitted review, tree and library files.
