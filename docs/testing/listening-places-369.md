# Listening Places candidate test record

December 27, 2026 on the isolated feature checkout. Xcode 27.2 (27B52), Swift 6.4.2 in Swift 6 mode, XcodeGen 2.46.0. Build 369 source 211c04ca09b69838895425301247df6f6d69aa6b. Debug simulator only. No change to the build number, signing, shipping configuration, Watch schemes or CI.

## Integrated acceptance

**150 selected tests passed, zero failures, zero skipped.** The tested commit is 088709e01f6aa208bcb854ff0be5b580a2c330bc on main facbe06e. The app and test sources did not change during subsequent fixture collection. The Debug product at /tmp/lp369ios/DD/Build/Products/Debug-iphonesimulator/Earshot.app retains the project defaults 1.3.0 (328). The source contains the integrated 1.3.2 build 369 work. This is a simulator test product with no distribution build number assigned.

The 12-27-54 bundle was checked with xcresulttool get test-results summary. The Xcode log is /tmp/lp369ios/facbe06e-accept.log. The breakdown is 133 XCTest including five ListeningPlacesGuideTests and all four GroupedTableTests, 15 Swift Testing library tests and two native UI tests. This is the selected feature and regression scope. It excludes the rest of Earshot's test targets.

- The [24-case audit](listening-places-guide.md) names each implementation and check. The manual sync test read seven synthetic files. It verified the skip count, disagreements, rewinds, played state, clamping and corrected journal time in a fresh SwiftData context. Repeating the read applied zero places. The loaded reset and fractional timestamp test passed.
- The scale run took 82.378 seconds including setup. The preview and publication took 0.528748 seconds during the held refresh. All 666 fetches succeeded with zero failures and cancellations. The 835-item Queue and 666 followed shows survived. The scale fixture began with 242,169 episodes. The one-minute host load rose above 170 after simulator boot even with no active runner or competing emulator. These durations do not establish UI latency or physical VoiceOver responsiveness.
- The verified download state, deliberate resubscribe, single-folder return, nested graph, retained native sort position, local coordinated conflict and disposable V14 store reopen tests all passed. No production store or CloudKit account was used.
- The first integrated attempt at 12-20-54 had two failed test methods. The announcement test inspected asynchronous confirmation too early. It now requires a callback before asserting silence. The simulator crash trace pointed at the first insert in the disposable upgrade test. Its main context outlived a temporary container. Each open now retains its container through the final assertion. The failing bundle is preserved in /tmp/lp369ios/first-integrated-results and its log is facbe06e-first.log.
- The successful native command ended with TEST SUCCEEDED. Its original post-test container lookup returned simulator error 405 because Xcode had shut down the test device. The collector now uses the disposable simulator's dataPath and verifies fixture names, timestamps, container, size and synthetic identities. The replay-only branch succeeded with these same three files, without launching a new simulator. See /tmp/lp369ios/facbe06e-peers.log and /tmp/lp369ios/DD/places-results.jdK9k0. The script released its own lock.

| Native output | SHA-256 | Peer result |
| --- | --- | --- |
| guide-reviewed.json | 58ad2864492f4e658edd71d06149207b3147d2ae90d7bf6b16e64f636521757f | Stable Cast read and returned the authorized extra field |
| places-tree.json | e419e00b1c6d8a5693c85116186ecc4c0305b7fc95e6b6327691975acdb5752e | Android Exchange retained two memberships and both parent links. Stable Cast read Late but retained Early locally |
| places-synthetic.json | 415d767c94ffe02a05407856c9c596c096393deb4e4435dc268119cb6b9e0604 | Pinned Cast and Kotlin parser accepted the iOS playback and subscription projection and repeated merge |

## Earlier evidence by run

1. iPhone 17 Pro simulator LP369-Isolated, iOS 27.2, 78CF9DFA-CFF2-4A58-A126-A6378551DEAA. The 09-15-26 run passed 119 XCTest cases and five Swift Testing cases. The scale test used separate on-disk V14 stores with CloudKit disabled, 666 synthetic shows, 242,169 episodes, 835 queued episodes and a held FeedRefreshActor fetch. The measured review and write took 0.360025042 s in that run. Counts survived. The test took 105.693 s including setup and refresh. Host contention and a held fetch make this unsuitable as a latency baseline.
2. The 09-19-09 run passed 124 XCTest cases including projection and repository guards and both native UI tests. Receiving starts off passed in 34.171 s. The seeded Settings, Sync Now, Apply, Finish Review and Library path passed in 42.941 s. These are total test durations. The Swift Testing suite reported one issue in nine tests with the scale test disabled. A separate context expected an unhydrated transient download path. The revised fixture persists the download through ActiveDownload and checks its local row and runtime state. The 09-22-50 rerun was interrupted to yield to the active CI worker. Neither earlier run certifies subsequent edits.
3. The host checks passed with the pinned Stable source. The Swift wire suite verified all four Android checksums and 17 vectors with the [documented differences](../listening-places-interoperability.md). The SwiftData host test ran the production graph against a reduced disk schema using the app's folder and membership models, Podcast without episode and runtime dependencies, and empty private intent stubs. It passed individual child-first review, rename, replay, privacy clock stability and reviewed removal. The coordinated local file test passed exclusive creation, failed oversized replacement with original preserved, verified replacement, refusal to remove changed bytes and ignoring an interrupted stage.
4. The peer harness used simulator-generated synthetic output for the shared subscription and position and host SwiftData output for the three-level tree. Cast accepted 2,000 ms, speed 1.5, nesting and both memberships. Kotlin parser and merge replay, actual Exchange receive and snapshot with a disposable JVM DAO, Cast return and repeat, Cast speed and folder edits, unsubscribe, refollow and omission of local folder deletion passed. This is source-level evidence. Room transactions, Android UI, Windows UI and remote file propagation remain outside these runs.

5. After separating wire folder order from local show order the host test caught a missing first membership during individual approval. The corrected replay preserved the first and second memberships through a single-folder update, retained the existing local sort position of 87, and passed the Stable and Android return sequence again. The full Mac graph harness also passed Cast edits, omission, local and remote removal and resubscribe. Swift 6 type checking against the iOS 18 simulator target used the previously built Debug module for unchanged dependencies. XcodeGen regeneration was clean and all changed Swift files passed frontend parsing.

At 09:41 PST the self-hosted Runner.Worker and xcodebuild were still active. At 09:45 PST the first worker finished and a second worker immediately took its place. The check script detected the next job before lock acquisition and exited without launching a simulator or competing build. See current.log. The local origin/main reference at 11449a5a contained PRs 1143 and 1146. The remaining 369 integration changes were absent. At 11:40 PST the first post-guide build acquired the lock and started after Android released it. The monitor interrupted this build when the main worker appeared. The log is guide-native.log and the result bundle starts at 11-40-13. This was a scheduling interruption.

## Main reconciliation and expanded checks

After PR 1145 merged, all eight feature commits were replayed onto facbe06edd9df7be635aa697f6ccd60cecbf10a6. The original tip 8337002a is saved at archive/listening-places-369-before-1145. Git range-diff marked every feature patch identical. The only differences between the two trees were upstream CI timeout, changelog and removal of grouped Queue preview guards from the two Queue sources and their tests. The integrated branch includes PRs 1143–1146. The native run now also selects all four GroupedTableTests.

The [November guide matrix](listening-places-guide.md) maps every case to its checks and limitations. The 10:57 host replay in /tmp/lp369ios/guide-acceptance.log passed the Swift checks, local coordination, SwiftData graph, Cast source, Android vectors, JVM exchange and type checking. The earlier simulator bundles were copied to /tmp/lp369ios/before-guide-results before relaunching Xcode.

Local logs are under `/tmp/lp369ios` in scale.log, full.log, final.log, vectors.log, mac.log, transport.log, graph-round.log and store-peers.log. The native bundles are under DD/Logs/Test, named Test-Earshot-2026.12.27_HH-MM-SS--0800.xcresult. Test artifacts contain synthetic data only and stay outside Git.

## Reproduce

Use the feature worktree root. Set CAST_STABLE to the independently extracted Cast tree at the documented commit. Have the pinned Android Git object available in ~/code/earshot-android. Use Python 3, a local JDK and the Gradle cache versions listed in scripts/places/peers.py. The scripts need no login, feed fetch or emulator.

```sh
work=$(mktemp -d)
python3 -B scripts/places/tree.py "$work"
cmp "$work/cast-tree.json" EarshotTests/Fixtures/ListeningPlaces/cast-tree.json
bash scripts/places/domain.sh "$work"
bash scripts/places/store.sh "$work"
bash scripts/places/transport.sh
python3 -B scripts/places/guide.py "$work/guide-reviewed.json"
python3 -B scripts/places/peers.py "$work/places-synthetic.json"
```

Only when CI and other heavy jobs are idle, check host load and use a disposable simulator named LP369-Isolated. The script requires its explicit UDID, checks the runner again and owns a temporary atomic lock. It runs focused tests with two build jobs and a single simulator, then reads only the synthetic fixture outputs for peer verification.

```sh
xcodegen
bash scripts/places/check.sh "$LP_SIMULATOR_UDID" "$work/DD"
```

## Accessibility checklist

- Retain the [369 evidence](release-369.md) and [grouped Queue controls](grouped-table-367.md). No Queue or Inbox presentation source is changed.
- The integrated native automation verified receiving starts off (20.202 seconds), then subscription opt-in, Sync Now, review, Apply, Finish, disconnect confirmation and finding the retained show in Library (48.502 seconds). The UI fixture is limited to DEBUG simulator seeding.
- Manual checks still needed include spoken disclosure order, toggle hints, VoiceOver focus after a disappearing row and spoken failure and retry feedback. Check larger text, hardware keyboard and repeated launch. Native UI automation does not measure spoken output.
- Physical testing requires separate permission for the named device and installation. Use synthetic data and compare VoiceOver navigation during refresh with the same 835-item Queue. Do not infer real speech latency from a simulator or from the scale test.
