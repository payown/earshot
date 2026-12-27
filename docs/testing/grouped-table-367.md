# Grouped Queue device preview study

## Decision and scope

Keep the experiment off by default. No phone access, release, CI run or Apple submission in this step. The earlier standalone report was filed separately as FB26138530. The three submitted archives are unchanged.

The [366 comparison](refresh-and-queue-366.md) reproduced incorrect previous headings for long sections. In a separate UIKit control, native table headers passed 356 commands across 14 cases. A SwiftUI shell with hosted rows passed four cases covering 78 labels. Those results motivated trying the actual Earshot Queue. They do not identify a specific internal OS fault.

The local branch starts at 91bc9d4167b1732d847a5f7b67be262f7abbd8ca, including the earlier refresh candidate based on released main 2015c9f06338d0b5c323bd59ad38da04bfb2116a. Product commit 7aa9fd3ab25e7aa113437ad0847ac885558a9cd7 adds the opt-in [preview configuration](../../config/GroupedQueuePreview.xcconfig). Standard builds and NavigationPreview.xcconfig omit EARSHOT_GROUPED_TABLE_PREVIEW. The Xcode project adds two source memberships only.

With that flag, VoiceOver and a grouped Queue, the existing filtered podcast or folder projection feeds one native table. Native headers use the group kind and hosted rows use persistent episode IDs. Duplicate IDs fall back to the original renderer. The separate Queue toolbar heading, search, selection bar, existing repository, playback origin, grouping and actions remain in QueueScreen. Flat Queue, multi-select, explicit drag editing and browsing with VoiceOver off retain SwiftUI List. No custom rotor, second queue store or schema change. Only an explicit successful group move requests focus on the relocated heading. Row focus bindings, default actions, focus across renderer transitions and scrolling after a move still need physical verification.

## Controls

Xcode 27.2 (27B52), iOS 27.2, iPhone 17 Pro simulator, synthetic data only. XCUIVoiceOverService supplies current utterances. Rotor input uses VO-Command-Right then VO-Up or VO-Down for keyboard and rotation then swipe for touch. Require the spoken Headings selection and the expected group number and count at every move. No direct focus assignment in the route. Focus timestamps come from elementFocusedNotification. Speech strings and command-return delays cannot establish audible onset.

With the default renderer, the 835-item evenly populated fixture reached Podcast 26 in 25 moves. The first reverse call took 5,284 ms and returned Podcast 26 again. The next reported Heading not found. Focus records showed another object for 26 followed by Queue. With the table the first matched rerun reached 25 in 539 ms of driver time and returned to 01 in sequence. The focus object for 25 was identical in both directions at Y 631.5 and 249.5 points.

### Action activation is a separate gate

The [independent simulator control](../../scripts/queue367/activation) has a UIKit button, a heading and a result label. Generate with xcodegen inside a disposable copy. Run scheme ActivateProbe on the disposable iPhone. All four custom-action trials selected Inspect. Double tapping the button executed its default instead. Double tapping the heading left Waiting. VO-Space left Waiting on both and even failed the ordinary button control. The ordinary button double tap succeeded. Five strict failures in six tests. No Earshot code participates. The simulator route cannot establish that a real user can invoke a selected action. A direct call to an action handler in an Earshot test exercises the mutation only.

## Physical test plan after separate permission

1. Confirm the actual installed version, development identity, phone compatibility and an available signed in-place fallback first. Do not remove the app. Do not reset, import, replace or seed the real library. Stop if the install is not eligible for an update or the signed identity differs.
2. **First pass is read-only.** Open the familiar Queue and verify a known download still says downloaded. With grouping by podcast already enabled, start on a podcast heading, turn to Headings, flick down several groups and then up. Compare names in reverse. If the library looks different, a download is missing or the queue changed, stop immediately. Do not try to repair by deleting anything.
3. When ready, repeat at idle from the first podcast heading, excluding the Queue toolbar heading. Count 15 successful down moves to group 16. Immediately reverse 15 to group 01. Repeat with 25 to 26 and 30 to 31. If there are fewer groups, report the actual distance. Check one more up reaches Queue. On a duplicate title, check the first episode to disambiguate. Record ordinal, direction, spoken count, delay, focus jump and scroll. Keep names private. Repeat during Library refresh and after completion. Note any collision with the completion announcement separately.
4. On a synthetic library, use Actions on a middle group. Confirm Play Group comes first. Select Pick up group, activate, then Cancel move. Verify no playback or order change. Activate Move Group Down once and Move Group Up once. Check the same heading stays focused, adjacent order changes then returns, and the order survives reopening. Repeat for an episode within a group. Test folder groups, unfiled, filtered counts, selection cancellation and drag editing separately. Check default episode action and details, quick action order, and only intentionally test playback in a disposable setup. On a real library require permission for mutations first.
5. Repeat in compact and wide layouts, with larger text and both navigation settings. Check that search, toolbar and row stops remain available after switching VoiceOver off and on. Do not infer real speech timing from simulator results.

## Preview and fallback

Reserve numbers at install time. The local 367 and 368 overrides make no reservation. Build 368 here refers only to a simulator fallback exercise. Build a fresh Release development app at the tested commit with GroupedQueuePreview.xcconfig, version 1.3.2 and an unused higher build number. Prepare a second development build with NavigationPreview.xcconfig and a higher number again to recover the original renderer while retaining the refresh work. Verify both signed products before requesting installation. Install only in place after explicit authorization, leave closed and verify installed metadata without looking at the library. If an in-place update is rejected, stop. Never uninstall to recover. For source rollback omit the experimental configuration or revert the isolated renderer commit on the branch.

## Storage and local development signatures

The signed baseline was rebuilt from 008fefc7238ace99d6cbf8f5dafbf28be319fbe5 using NavigationPreview.xcconfig. The original installed binary was unavailable. The initial candidate used 7aa9fd3a. The final local product used b5da2c59a893a968cb8ab0dc1a1dfe7afcfa0fa6 after the Dynamic Type correction. Both were compared with the same rebuilt baseline. Both generic iOS Release builds used the Earshot project and scheme, automatic development signing with existing assets, team 72PH974742, 1.3.2, and command-line build overrides 365 and 367. Both passed strict deep signature verification through the local trust service. In the sandbox the trust check had returned CSSMERR_TP_NOT_TRUSTED. No trust or signing settings changed. The [identity check](../../scripts/queue367/identity.py) compared the complete signed entitlement dictionaries for all three products, with equality including get-task-allow.

| Product | Signed application identifier | App Group | iCloud container |
| --- | --- | --- | --- |
| Phone | 72PH974742.media.payown.earshot | None | iCloud.media.payown.earshot |
| Watch | 72PH974742.media.payown.earshot.watchkitapp | group.media.payown.earshot.watch | iCloud.media.payown.earshot |
| Widget | 72PH974742.media.payown.earshot.watchkitapp.widgets | group.media.payown.earshot.watch | None |

Phone executable SHA-256 values for these specific local builds

- 365 — 4a3d09d77d7d8cdb51aeb83fdbc496e6e1903a22a1dfc176a03a6299c5981861
- Initial 367 — ac09ee262e4705b3f46ef827885688c4d4dade713b7d5184b0f0082bef2d7e24
- Final 367 — 3204b4c0487e353edd63173a517fe65b0ba9fd9cd2a471d484d8cda45be5ac8e

The [storage staging script](../../scripts/queue367/storage.py) substitutes a DEBUG simulator-only entry in a new local git archive. It uses the existing V14 mirrored and local schemas on disk with cloud access disabled, the real QueueRepository and a dedicated synthetic Documents subdirectory. No changes under Earshot/Data, entitlements or project.yml between baseline and product. On a new disposable simulator install the 365 fixture once, launch with -synthetic367 -seed367, terminate, then install the 7aa9fd3a fixture as 367 over it and launch with -synthetic367 alone. Repeat over 367 using the original 365 source and configuration with build override 368. Use simctl install without uninstalling, resolve the data path afresh after each install, and compare all three Documents/storage367 JSON files. Only the first launch can seed.

All three runs reopened 36 groups, 835 ordered GUIDs and positions 611 through 1445 seconds. The same local download status, owner feed and episode, bare filename and 256 synthetic bytes survived. The container path changed twice. The ordered persistent ID JSON files compared byte-for-byte equal (SHA-256 402675b2bd2b973b814e1e0ddafcc2ff0f8c4ad077b29bc37a2710a142084045). The file hash was 40aff2e9d2d8922e47afd4648e6967497158785fbd1da870e7110266bf944880. These are synthetic sentinel bytes. No audio playback, ordinary launch services, real account, full app recovery, phone installation, distribution-to-development transition or private data was exercised.

## Reproduce synthetic navigation

Use a fresh temporary directory and only a disposable simulator UDID. Keep test sources and stores away from any device build. Use the same configuration and simulator per comparison. For the default control set CONFIG to NavigationPreview.xcconfig in the same config directory. Run the refresh route alone so the app log corresponds to that launch.

```sh
RUN=$(mktemp -d)
CONFIG="$PWD/config/GroupedQueuePreview.xcconfig"
python3 -B scripts/queue367/stage.py "$RUN/source"
TEST_RUNNER_EARSHOT_SPEECH=1 xcodebuild test -project "$RUN/source/Earshot.xcodeproj" \
  -scheme Earshot -xcconfig "$CONFIG" -destination "id=$SIM" \
  -parallel-testing-enabled NO -derivedDataPath "$RUN/dd" ONLY_ACTIVE_ARCH=YES \
  -only-testing:EarshotUITests/EarshotUITests/testTableRefresh >"$RUN/test.log" 2>&1
DATA=$(xcrun simctl get_app_container "$SIM" media.payown.earshot data)
python3 -B scripts/queue367/measure.py "$RUN/test.log" "$DATA/Documents/entry362.log"
```

Use the same xcodebuild command with EarshotUITests/EarshotSpeechTests/testTable25 as the single original failure. For the full matrix use testTableControls, testTableKeys and testTableSwipes in that class. Use the existing unmodified repository test targets separately from the staged navigation harness. The timed route navigates Library to Queue at idle, returns to Library, invokes Refresh library and returns to Queue, then alternates the heading and first episode. On the final pass it stays on Queue after completion. The test records two seconds without input at each phase start. Include only calls fully inside refresh activity for active percentiles. The synthetic Queue contains 279 groups of up to three rows in this stress test. The longer sections in the reversal test use 36 groups with seven groups of 24 and 29 of 23.

The timed comparison and initial numbered iPhone matrix used 7aa9fd3a before the accessibility-size estimate change. The two navigation comparisons used the same simulated iPhone, debug builds, navigation preview compiled in and the same 288 offline feed responses with one new episode each. A separate simulator was running the long swipe control concurrently. Compilation of the generic device product finished during the baseline setup. These are descriptive observations from a shared host. Main-thread CPU deltas come from a nominal 50 ms scheduling probe. Focus delay is time from issuing the command to the first matching app focus event, distinct from the driver's return and from audible speech. Badge values, callback success, focus and row configuration counts are synthetic diagnostic evidence only.

## Timed focus and refresh results

Each run seeded 57,600 episodes and 835 Queue items. The Inbox badge changed from 2,880 to 2,881 and then 3,168. The Queue count stayed 835. The default refresh activity interval was 67.175 seconds and the preview interval 33.356 seconds. The test makes the same 64 continuous calls from Queue, so different numbers of calls fit inside those intervals. Both also issue 16 idle and 16 settled calls. Each active phase starts with a forward move from Show 000 to Audio 0 10. Times below are milliseconds, using nearest-rank percentiles.

| Renderer and phase | Forward / reverse count | Median focus to episode | Median focus to heading | Worst focus | Driver p95 | Main scheduling p95 | Main CPU / observed interval |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Default idle | 8 / 8 | 20.32 | 19.82 | 50.18 | 558.76 | 2.75 | 1,221 / 12,434 |
| Default active | 18 / 18 | 1,111.91 | 11.11 | 1,250.95 | 1,777.17 | 438.79 | 28,754 / 43,730 |
| Default settled | 8 / 8 | 22.58 | 23.28 | 24.84 | 523.37 | 1.77 | 1,252 / 12,480 |
| Preview idle | 8 / 8 | 10.09 | 10.90 | 12.75 | 518.53 | 0.27 | 837 / 12,426 |
| Preview active | 9 / 8 | 4.47 | 4.09 | 95.85 | 514.76 | 29.34 | 2,949 / 12,986 |
| Preview settled | 8 / 8 | 7.33 | 8.32 | 16.15 | 615.27 | 0.09 | 712 / 12,613 |

- During the measured active windows, default had 188 progress events and 19 checkpoints. Preview had 117 and 12. The latter window had 72 updates rejected by the equality check. Across the entire preview run there was one snapshot, six cell configurations and 160 unchanged updates. This does not count internal SwiftUI body evaluations or the work of building the input projection.
- After entering Queue during refresh there were 114 unchanged updates, zero further snapshots or cell configurations and only two focus identities through the badge update and final command. There were no focus changes in any two-second hold. Both renderers kept alternating the expected labels. The comparison supports a renderer-dependent stall on this particular synthetic route. It does not isolate an OS implementation detail or establish that all refresh pauses are gone.
- **Completion is still a risk.** A crossing call excluded from the active percentiles reached focus after 1,021 ms on default and 277 ms on preview. Respective driver returns were 1,527 and 769 ms. The Library refreshed finish event reported success false on both. The preview badge settled 237 ms after the end, between two expected focus targets. No announcement logic changed.
- The idle and active tab-entry driver intervals were 13.65 and 11.98 seconds on default and 11.32 and 11.41 on preview. These include XCTest synthesizing a tap, polling, double tapping and querying hierarchy. They cannot establish a human's time to interact.

## Native Headings evidence

The iPhone control ran testTableControls, testTableKeys and testTableSwipes in 1,140 seconds with zero failures. Both three-group variants passed, including two groups with identical Disney labels. After reversing from the third group, the next ordinary stop was Harbor lights in the first Disney group. Across the numbered routes all 280 commands returned the correct label and had matching app focus. The [cross-check](../../scripts/queue367/headings.py) takes the driver log and synthetic entry362.log as arguments. The stable ID column counts revisited intermediate groups in each run. The turn and the initial heading are excluded.

| Input | Down and up | Stable focus objects | Median focus ms | Worst focus ms | First reverse focus ms | Median driver ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Keyboard | 15 + 15 | 14 / 14 | 294 | 344 | 296 | 453 |
| Keyboard | 25 + 25 | 24 / 24 | 404 | 3,633 | 455 | 511 |
| Keyboard | 30 + 30 | 29 / 29 | 449 | 1,136 | 913 | 611 |
| Touch | 15 + 15 | 14 / 14 | 405 | 466 | 407 | 5,554 |
| Touch | 25 + 25 | 24 / 24 | 383 | 467 | 361 | 5,542 |
| Touch | 30 + 30 | 29 / 29 | 410 | 3,736 | 460 | 5,555 |

Long moves still took seconds in some cases. The native header path preserved order in these trials. Do not claim consistent speed or a physical rotor pass. The initial matrix stops at Podcast 01. The follow-up on b5da2c59 with --toolbar and testTable25 verified the entire 50-command route again. A further Up reached Queue Heading and Down returned to Podcast 01, 24 episodes Heading. All 24 revisited intermediate focus objects matched. Median focus 272 ms, maximum 295 ms, first reverse 284 ms. The physical toolbar check remains open.

## Dynamic Type and iPad follow-up

Use the same staging command with --layout or --large-text and testTable25 on the disposable iPad. The latter requests accessibility large for the app launch only. Check both the table trait collection and SwiftUI size. For the original estimate control use the 7aa9fd3a GroupTableBridge.swift in the temporary copy before building. The 835 rows and identities remain identical. Width changes between normal and accessibility sizes follow the existing split layout policy. Only compare estimates within the same size.

- Standard large, 417-point pane. All 50 commands matched focus and speech. Median focus 584 ms, maximum 908 ms. All 24 intermediate heading identities matched on the return.
- Accessibility large, accessibility2, 834 points. At the original fixed 87-point estimate, the first Down from Podcast 01 returned Heading not found on both runs. The following Up reached Queue without ever reaching 26. This is a forward failure at a different text size.
- In alternating runs with the same launch argument, scaling just the 87-point estimate via UIFontMetrics for body text passed both times, 50 of 50 each, including every focus match. Median and maximum focus times were 366 and 496 ms, then 347 and 408 ms. All 24 intermediate headings kept identity both times. The first reverse reached Podcast 25 in 343 and 407 ms respectively.
- Commit b5da2c59 changes that single line only. Actual heights still use automaticDimension. Changing text size with an already open Queue, intermediate sizes, very long titles, landscape and the reported physical OS remain open. The comparisons establish sensitivity to estimated geometry in this configuration. They cannot identify private framework internals.

## Regression record

The initial three controller tests plus 67 QueueRepository tests passed. A fourth larger test exposed a test setup problem on its first run. An unattached table had no visible cells. The test now attaches to a temporary simulator test window, tears it down and retains the visible-cell assertion (aba3b4354e2c4a7513ca8aecdf5269f6e79a5ab3). The same first unit run hit the [known source inventory issue](refresh-and-queue-366.md) with /tmp versus /private/tmp. It finished with 3,098 executed, 35 skipped, two failures. The combined runner therefore failed despite the eight later UI passes.

Recreated the committed sources under DerivedData outside the alias. Checked all 556 input files against their Git blob IDs before running the entire EarshotTests target with GroupedQueuePreview.xcconfig and serial testing. No checks or thresholds changed. At aba3b435 the suite executed 3,098, with 35 existing skips and zero failures. The windowed test saw 32 unchanged updates in 24.17 ms total, no cell or snapshot work and the same header instance. The direct native action handler moved the intended same-title group, preserved the durable ordering and rejected a stale identity. The rollback and folder repository checks are included in the full suite.

Eight existing EarshotUITests cases passed on 7aa9fd3a. They cover an alternate Details stop, selection versus play, explicit reorder mode, selection cancellation and bulk removal, survivors during held refresh, one stop per row, checkbox activation and confirmation before removal. Remove and mark took 8.66 seconds idle, then 8.47 and 9.09 during the two held refreshes including automation waits. Physical Actions invocation, episode move focus, menu order, search changes during active focus, both navigation settings and playback origin still need hands-on acceptance. The entire UI suite and protected CI were not run in this local experiment.

The complete final suite on b5da2c59 used a second independently verified 556-file extraction. All 3,098 cases completed in 267.9 seconds with 3,063 passes, 35 existing skips and zero failures. The large Queue test took 22.28 ms for the 32 unchanged renders combined. The final product also passed the large-text and toolbar checks above. The full 280-command matrix, eight existing UI cases, synthetic store roundtrip and active timing comparison preceded the one-line estimate change. No further iPhone action is authorized. The primary uncertainty remains real Actions invocation and focus after mutations. A device preview would be for testing, with the default renderer retained for ordinary builds.
