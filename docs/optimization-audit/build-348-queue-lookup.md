# Queue lookup during sync on the 348 source

The app could become hard to navigate with VoiceOver in Library, Queue and the OPML preview. The tests below identify expensive synchronous work that can run while any of those screens is open. No trace ties a particular reported pause to this work.

## Why measure this lookup

On the shipped 348 source `a335e234`, the cloud projection coordinator observes both cloud imports and catalog updates. Feed refresh can post a final Inbox change even without a new episode. When reconciliation runs, most work is on the projection actor. The step applying Queue changes goes to MainActor to read pending local edits and write the same graph used by playback. It did one episode fetch per resolved feed before deciding what to add, keep or remove.

The candidate keeps that transaction synchronous. It batches up to 384 requested keys, restricts by podcast ID and episode GUID, then checks the exact pair and the selected Podcast object. If the fetch could be incomplete or finds duplicate candidates for one key, the batch uses the original per-show query. One-show batches use that query directly. A library with many repeated GUIDs or duplicates can still pay the original cost plus a bounded preliminary read.

## Reproduce with the app's stores

Use a disposable simulator and the Earshot scheme. All three stores in the broader reconciliation tests are local. The Queue benchmark uses separate temporary application and device stores and never starts CloudKit.

```sh
TEST_RUNNER_RUN_QUEUE_LOOKUP_SCALE=1 xcodebuild test \
  -project Earshot.xcodeproj -scheme Earshot -configuration Debug \
  -destination "platform=iOS Simulator,id=$SIMULATOR_ID" \
  -parallel-testing-enabled NO -enableCodeCoverage NO \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  -only-testing:EarshotTests/CloudProjectionCoordinatorTests/testRemoteQueueLookupAcrossLargeDiskCatalog
```

The test seeds 300 shows with 100 episodes each. Each show contributes one Queue entry with the same GUID. Four paired passes alternate which lookup goes first. The control fetches the one matching episode per show. Each pass checks that all 300 result objects are identical. The regression asserts a fetch budget without a time threshold. Times exclude seeding, remote winner selection, the rest of reconciliation and UI work.

| Debug simulator, Xcode 27.2 | Per-show lookup, ms | Batched lookup, ms |
| --- | --- | --- |
| iOS 27.2 | 741, 700, 662, 690 | 14, 12, 11, 12 |
| iOS 26.5 | 723, 800, 708, 732 | 20, 19, 18, 19 |

With Swift optimization enabled on iOS 27.2, the four control times were 558, 538, 533 and 538 ms. Batched times were 9.57, 10.44, 9.38 and 10.28 ms. The separate 53,944-episode reconciliation test passed both original five-second assertions. The simulator also passed the playback completion race with an unresolved second feed, VoiceOver navigation and selection in Queue, and Queue cleanup through a held refresh.

## Paired local controls

An optimized Swift fixture on the Mac used the original lookup loop and the candidate helper with the same model types and a local SQLite store. It alternated order and verified object identity each pass. These are medians in milliseconds. Each nonempty candidate run below issued one fetch. An empty plan issued none.

| Catalog episodes | Requested keys | Shows represented | Passes | Original | Candidate |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 100 | 5 | 5 | 5 | 0.80 | 0.32 |
| 6,000 | 300 | 300 | 10 | 115.34 | 8.27 |
| 30,000 | 5 | 5 | 10 | 6.97 | 1.79 |
| 30,000 | 300 | 15 | 10 | 37.17 | 11.22 |
| 30,000 | 300 | 100 | 10 | 146.21 | 9.59 |
| 30,000 | 300 | 300 | 10 | 412.06 | 9.69 |

For the last row, ranges were 402.12–440.68 and 8.80–10.58 ms. The earlier 397 ms observation was a separate baseline. The older 486 ms busy sample still has no verified cause.

## Remaining check

On a future authorized device build, compare navigation with a large Queue while idle and near refresh completion. Check focus order, spoken responses and whether touch also pauses. Keep playback progress, finished removals and Queue order intact through a subsequent sync. The simulator UI fixtures use seeded data and do not measure VoiceOver over live cloud traffic.
