# Refresh and grouped Queue follow-up on 366

## Current findings

- **Grouped Queue**. Public simulator inputs can select the actual Headings rotor. On the iPhone simulator the evenly populated Queue reproduced a jump to the separate Queue toolbar heading after a single reverse swipe, even with no refresh running. [Swipe evidence](queue-366-touch.csv) and [the shorter reproducer](queue-366-phone-short.csv) show this directly. The [paced keyboard and touch comparison](queue-366-matched.csv) independently reached the same incorrect toolbar heading. Earlier successful sequential and iPad controls are insufficient to close the report. No product changes to grouping or accessibility.
- **Refresh**. Only the redundant loads in an uncapped automatic Queue checkpoint have a local product change. [Two](refresh-366-candidate.csv) [repeats](refresh-366-repeat.csv) show fewer loads. Repeated physical pauses on all three screens remain unexplained. Completion coincided with navigation focus and unsuccessful UIKit callbacks. No change to announcement delivery. The full local unit suite and 10 selected app UI checks passed on clean rerun. Separate diagnostic failures remain below.
- **Release**. Local audit only. No physical device interaction, external CI run, submission or distribution. Use the physical plan below with separate authorization.

## Scope and checkpoints

26 December 2026, Pacific time. Release source is PR #1142, `2015c9f06338d0b5c323bd59ad38da04bfb2116a`, tree `36543a9f771c513ba13a1975e67a0b8d88b1522c`. The linked audit branch started clean. The primary checkout and the previous release worktree are separate.

- 14:19–14:34. Verified the base, Xcode 27.2 (27B52) and available simulators. Staged the existing 57,600-episode fixture from the archive-source harness with three matched routes, a main-thread CPU sample and focus instrumentation. Replaced a Swift 6 non-Sendable notification capture in the disposable probe with a main-actor selector. The staged test targets built. The only available recent runtime here is 27.2.
- Physical evidence supplied for 366 on iPhone 18 Pro Max, iOS 27.3. One initial Inbox pause around two seconds. Three separate refresh passes produced seven pauses in Inbox, eight in Library and eight in Settings, about 0.5–2 seconds each. Speech was eventually correct and response recovered after checking. Positive 365 feedback on another phone remains a separate observation. No voice comparison is warranted by these reports alone.
- Grouped Queue headings were present. After 15 successful downward heading moves, 11–13 upward moves returned to the top with jumps near 2–4. After 25, the return took 14–15 with a jump near 2. After 30, the return took 14–15 with jumps near 2–3 and 4–6. These are reported counts, not inferred skipped podcast identities. Playback stops and position were not tested in this report.

## Scope of measurement

A fresh simulator app launch per screen creates two temporary SQLite stores with CloudKit disabled, 288 shows, 200 episodes each and 2,880 initial Inbox candidates. Auto-download is off. Each visit starts from Library. A tap on Inbox through a hittable first episode includes runner and idle waits. Selection through first row appearance uses app events. Neither measures audible speech. The real Library toolbar starts a manual run with 250 ms synthetic parsed responses, one new item per show, and an overlapping request expected to be rejected. This includes scheduling, saves, merging, progress reporting, SwiftUI and simulator accessibility. It excludes HTTP, parsing, live sync, downloads, playback and background entry.

The service moves forward six times then alternates back and forth. Each route has 18 idle, 72 crossing the check, and 18 separately restarted movements after the button becomes available. Use the actual activity events for boundaries. The first UIKit focus notification within a call can be unrelated to its returned speech. CPU samples use the accumulated main-thread CPU clock, independent of elapsed wait to enter MainActor from a detached task. Timing instrumentation runs in the disposable copy only.

## Reproduce locally

Use a dedicated, booted iOS 27.2 simulator with English settings. Set SIM to its simulator ID. Run in a linked checkout with the release history available. The staging script uses the original probes from archive source `008fefc7238ace99d6cbf8f5dafbf28be319fbe5` and the baseline loader from `5ad820cb0563fe786db9f8a812beda22ad0850e5`. It copies current versioned build inputs and overlays test code outside them. Nothing in the shipping app reads these flags. For baseline, copy the audit scripts into a disposable linked checkout of the base commit. The load-count assertion should fail there. Use the test runner environment variable to enable the speech cases. Check for actual passes, including all six speech cases.

```sh
set -e
RUN="$(mktemp -d)"
python3 -B scripts/audit366/stage.py "$RUN/source"
status_code=0
TEST_RUNNER_EARSHOT_SPEECH=1 xcodebuild test -project "$RUN/source/Earshot.xcodeproj" \
  -scheme Earshot -xcconfig "$PWD/config/NavigationPreview.xcconfig" \
  -destination "id=$SIM" -derivedDataPath "$RUN/dd" -parallel-testing-enabled NO ONLY_ACTIVE_ARCH=YES \
  -only-testing:EarshotUITests/EarshotUITests/testRefresh366Inbox \
  -only-testing:EarshotUITests/EarshotUITests/testRefresh366Library \
  -only-testing:EarshotUITests/EarshotUITests/testRefresh366Settings \
  -only-testing:EarshotUITests/EarshotUITests/testContinuous366Auto \
  -only-testing:EarshotUITests/EarshotUITests/testContinuous366Rows \
  -only-testing:EarshotUITests/EarshotUITests/testRows366Inbox \
  -only-testing:EarshotUITests/EarshotUITests/testAuto366Inbox \
  -only-testing:EarshotUITests/EarshotUITests/testAuto366Library \
  -only-testing:EarshotUITests/EarshotUITests/testAuto366Settings \
  -only-testing:EarshotUITests/EarshotSpeechTests/testDuplicateHeadings \
  -only-testing:EarshotUITests/EarshotSpeechTests/testDuplicateHeadingsImmediate \
  -only-testing:EarshotUITests/EarshotSpeechTests/testDistinctHeadingsImmediate \
  -only-testing:EarshotUITests/EarshotSpeechTests/testQueue366Fifteen \
  -only-testing:EarshotUITests/EarshotSpeechTests/testQueue366TwentyFive \
  -only-testing:EarshotUITests/EarshotSpeechTests/testQueue366Thirty >"$RUN/tests.log" 2>&1 || status_code=$?
DATA="$(xcrun simctl get_app_container "$SIM" media.payown.earshot data)"
cp "$DATA/Documents/entry362.log" "$RUN/events"
python3 -B scripts/audit366/report.py "$RUN/events" "$RUN/tests.log" --partial >"$RUN/screens.csv"
python3 -B scripts/audit366/queue_report.py "$RUN/events" "$RUN/tests.log" >"$RUN/queue.csv"
python3 -B scripts/audit366/completion.py "$RUN/events" "$RUN/tests.log"
python3 -B scripts/audit366/check_loads.py "$RUN/events" "$RUN/tests.log"
test "$status_code" -eq 0
```

Start with a fresh simulator or use only the appended event lines for this run. System uptime resets across host restarts. The original three routes ran separately before the additional tests. Rows and Auto start with 835 already queued, dismissed episodes outside the Inbox. Auto also enables automatic Queue enrollment for every feed as a stress test. The two additional Inbox routes seek the first two episode labels before reversing, avoiding the changing location of the inline status. This is a synthetic condition, not a claim about any tester's preferences.

## Physical follow-up when separately authorized

1. On the same phone, keep voice, rate, locale, app settings and library fixed. Open Library, then Inbox for the first time. Note tap, first visible row, first focus and first audible word separately. Compare a second visit.
2. At idle, alternate right and left on two adjacent episodes. Repeat on Library and Settings, noting the two controls. Start one new Library toolbar check per screen, return to those controls immediately and repeat while progress advances. Keep moving across completion and for ten seconds after. Count pauses by screen and note whether movement, focus, speech or all three lag. Note the last label before completion, the completion words and the next label. If speech alone varies with stable focus, repeat the same route with a second voice at the same rate.
3. At idle on a disposable library only, group Queue by podcast. For an eventual dedicated test harness, the numbered seed accepts `-speechMatrix -numbered366` and optionally `-even366`. The even variant has 24 episodes in groups 01–07 and 23 in the other 29. Choose Headings, start on Podcast 01, move down 15 successful headings to 16, reverse immediately up to 01. Repeat from 01 for 25 to 26 and 30 to 31. Count successful moves separately from attempts. Record each ordinal, exact spoken heading and count, gesture and first speech times, focus, scroll boundary and whether the previous group was onscreen. At a jump, record expected and actual without correcting the position. In a separate repeat check the first episode, Opening NN, to distinguish names. Repeat the [Disney and Adventure control](queue-headings-358.md) and compare 27.3 and 27.2 with the same data where available. Do not reorganize a personal Queue for this test.

## 14:44 baseline checkpoint

All three simulator cases passed. Each produced 288 progress callbacks, 30 successful checkpoint callbacks, 288 durable insertions, zero failed feeds, rejection of the overlap and one result post. [Raw aggregate windows](refresh-366.csv) use milliseconds except seconds and CPU percentage. Nearest rank percentiles. Active calls start during checking. Steady is the subset finishing at least one second before the end signal, excluding the completion transition. Tail runs from that signal through the remaining calls, settled is the separate later visit. Whole covers the full check including setup and VoiceOver enablement, without repeating movement counts. CPU is the change in main-thread CPU time over the time between the first and last samples inside the window. Wait is assigned by enqueue time, even if serviced in the next window. Callback elapsed time includes suspension. Overlapping windows must not be added.

| Screen | Idle median | Steady calls | Steady median / max | First focus p95 | Main CPU idle / steady | Worst steady scheduling wait |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Inbox | 510 | 37 | 520 / 540 | 65 | 9.0% / 10.4% | 11.7 |
| Library | 516 | 40 | 515 / 537 | 42 | 9.4% / 9.0% | 5.8 |
| Settings | 519 | 35 | 514 / 536 | 7 | 5.5% / 5.2% | 7.4 |

- All 112 steady calls had a focus notification. None coincided with a full Inbox validation or a rebuild of the Library or Settings body. The live status text was evaluated 428, 468 and zero times respectively. These are evaluations, not announcements. The same movements landed on a different pair during refresh on Inbox and Library because the added progress element occupies a stop. Settings retained Playback and Inbox. These results do not explain the repeated physical pauses.
- The first Inbox selection to first row took 803, 783 and 657 ms. The corresponding runner tap through existence and hittability took 3.55, 3.47 and 3.45 seconds including idle waits. In the first pass the 2,880-row resolution finished at 387 ms and membership validation took 15 ms. The remainder included rendering. There was a 414 ms main-actor wait in that interval. The initial visit preceded service enablement.
- At completion the Inbox move returned “Library refreshed” in 1,044 ms. The next two returned “Select Button,” the latter in 2,429 ms without a new focus event. In Library the system reported focus on Library options but the service returned “Library refreshed” in 774 ms. Two subsequent calls took 2,331 and 2,323 ms. In Settings the post fell between calls and neither control was lost. One sequence per screen cannot establish an audible interruption or blame the selected voice. These checks preserve completion speech and its timing policy.

## 14:50 Queue checkpoint

All six simulator speech cases passed, including both immediate-reversal controls and the longer original duplicate-name case. The three 835-item runs each started on the actual “Podcast 01, 1 episode Heading Actions available” utterance. Each of the first 31 groups contains one distinct Opening NN episode. The remaining 804 episodes are split across the last five groups. This deliberately allows a large number of viewport crossings without pretending a single ordinary movement skips an entire section. The even layout is a separate seed used in the later rotor comparisons.

| Forward headings | Last heading | Reverse headings | Heading calls median / max ms | Matching UIKit focus p95 / max ms | Different AX object tokens on return |
| ---: | --- | ---: | ---: | ---: | ---: |
| 15 | Podcast 16 | 15 | 516 / 524 | 37 / 56 | 5 |
| 25 | Podcast 26 | 25 | 519 / 527 | 36 / 68 | 15 |
| 30 | Podcast 31 | 30 | 520 / 527 | 37 / 65 | 17 |

[All starts and 280 sequential movements](queue-366.csv) include the exact simulator text, ordinal, header status, service call duration, first matching UIKit focus event delay and center Y in points. Each returned the expected label and had a matching focused element. The start has no move time. Object tokens are process-local, anonymized and can be reused. Group numbers map to stable QueueGroup.Kind values checked via a within-run hash. Plus and minus denote SwiftUI header appearance and disappearance since the preceding call, including prefetch. They cannot locate an exact clipping edge. For example Podcast 01 disappeared during the advance past 11. Reversing from 16 realized 05 and 04 again, then 03 and 02, then 01. Stable grouping survived these changes. The List uses a Section per persistent group with the original header trait, focus binding and actions unchanged.

The service has no direct Headings rotor selector. The independent gesture and keyboard experiments below check other routes. Neither the return order nor these time measurements establish rotor behavior or audible latency on iOS 27.3. There is no evidence here supporting a change to grouping, focus assignment or lazy loading. The native issue remains open.

## 15:01 automatic Queue checkpoint

The [second release-source run](refresh-366-stress.csv) used the same 57,600 episodes and added 835 queued rows from the dismissed history. Two of ten staged UI cases failed. Each Inbox route reached two episodes at idle but failed the active seek, with ten successive “Vertical scroll bar” results after the folder filter. Both times a synthetic episode received a UIKit event with center Y at zero, followed 52 or 74 ms later by the scroll bar. Only one pass auto-queued arrivals. The other had a single Inbox entry load during checking. Neither reached the planned alternating movement block. The CSV explicitly marks incomplete routes. The six independent Queue speech cases and both other screens passed.

The automatic Queue pass sent 30 Queue notifications, one per durable checkpoint. Each ordinary notification reloaded the Queue badge as intended, but it also restarted the Inbox badge and any visible Inbox snapshot. During the 35.76-second check, 29 global snapshots started and 28 resolved before completion, all with 2,880 candidates. Summed start to resolution was 6,171 ms, including async work. Snapshot return to resolution accounted for 493 ms in aggregate. These intervals are not main-thread CPU time. Only four full membership passes occurred including entry and VoiceOver changes. Both other screens started 62 combined badge loads too. There is no basis to infer these settings on a person's device.

The count assertion in `scripts/audit366/check_loads.py` failed against release. The local candidate marks only a bulk checkpoint composed entirely of single, uncapped auto-queue additions, using the actor's cap state and the existing complete single-insertion test. Such episodes are already dismissed from Inbox. The Inbox tab count and visible snapshot ignore just that Queue signal. Mixed checkpoints, single-show refresh, synced shell seeding, multi-insert, cap eviction risk, corrections, reentries and ordinary Queue changes retain their existing behavior. The actor still publishes the early and final Inbox signals. Queue observers, actual ordering and enrollment, sweep ownership, sync, download settings and speech remain unchanged.

The initial unit fixture accidentally modeled a synced shell by omitting historical episodes. Its conservative reload was correct. Retained the shell case and added local dismissed history for ordinary and mixed cases. The first instrumented candidate run passed the count assertion with one 228 ms active Inbox load, 32 combined badge loads, 30 Queue notifications and 30 downloader checks. The 40 alternating calls starting during the check returned the expected two episodes, 20 each. The non-auto failure on unchanged code prevents attributing the transient focus behavior to auto-queue work.

## 15:35 completion checkpoint

The [363 interaction case](refresh-363-interaction.md) returned “Library refreshed” on a 769 ms reverse movement. [364](active-364.md) measured first focus at +15.52 ms, posting at +319.43 ms and service return at +764.59 ms with subsequent normal movement. Queued nonassertive delivery was already enabled. The initial 366 probes inherited the earlier finish event without a success field. Those events cannot establish success. The repeat captured the matching UIKit result text category and the actual success field.

| Repeat on candidate | First focus | Result posted | Service return | Finish after post | UIKit success |
| --- | ---: | ---: | ---: | ---: | --- |
| Inbox | 5.71 | 252.96 | 784.41 | 686.49 | false |
| Library | 17.42 | 254.33 | 785.43 | 655.53 | false |
| Settings | 6.77 | 307.44 | 778.07 | 579.62 | false |

All intervals are milliseconds. The first three time columns are relative to movement invocation. The service returned “Library refreshed” each time. UIKit had reported focus on an episode, the running progress element, and the Inbox option in Settings, respectively. A subsequent movement began before the finish callback in all three cases. On Settings the next two calls returned Playback and Inbox normally. On Library two later calls lasted 2.31 and 2.33 seconds, including one repeat of the progress label. A false flag is a report that UIKit did not finish the announcement successfully. It cannot say whether speech started, what was heard, or why the system ended it. A service response is not a measurement of first audible speech.

For physical comparison, use the same idle and active pairs above. In one pass pause gestures just before completion until speech ends. In another keep alternating through completion. Record first audible navigation word, whether the result starts and finishes, whether a label is cut off, and the next focused item. Note any pauses earlier in the check independently. Preserve completed, partial and failed announcements. No timing, queuing, label, focus or trait changes were made.

## 15:43 continuous VoiceOver and repeat results

- After the first staged pass, repeated the same three automatic Queue routes and the four focused unit cases against `5f3d83fc75be0f0c1dd9604ba3304b3443636624` with the added success field. All seven passed. The general movement test requires a nonempty service result, while the separate continuous test checks exact pairs. Compare [first candidate](refresh-366-candidate.csv) and [repeat](refresh-366-repeat.csv). Both passed the separate count gate. All three screens issued 32 combined badge loads instead of 62, retaining 30 Queue signals, 30 download checks and two Inbox signals per refresh. The visible Inbox entered once during each active check. There was another snapshot after completion.
- Steady Library service medians in ms were 515 on release, 515 and 514 on the two candidates. Settings measured 515, 516 and 519. Candidate Inbox medians were 515 and 520 with no comparable release pair due to the failed seek. Whole-check durations within each screen differed by less than one second. The reduction in store work is repeatable. A general improvement in latency has not been established.
- A separate control enabled the service in Library before triggering the check. The initial setup failed once with no current speech and once by reaching the end of the tab bar. The corrected harness waits for speech readiness and taps the Inbox heading for a verified starting point after selecting the tab. That added anchor and the different timing prevent attributing a difference to service enablement alone. The first three episode buttons were hittable. Both controls moved through the running status and folder filter to two episodes. Neither reproduced the scroll-bar loop. No change to app focus policy.
- Auto-queue succeeded with all 16 exact reverse/forward results, median 517 ms and first matching focus median 5.6 ms. This control ended while refresh was in progress. The Inbox-arrival case passed 15 moves, median 514 ms, then **failed** on the last expected episode. UIKit reported that episode at +8.58 ms. Completion posted at +313.32 ms and the service returned “Library refreshed” at +769.36 ms. No corresponding finish callback was captured before teardown. The strict assertion remains. These controls use ordinary navigation and are independent of the native Queue Headings rotor.
- The initial cold/active/settled movements, the header-anchored tests and the exact-pair tests are separate routes. No human speech was captured. The earlier repeated physical pauses, scroll-bar behavior in automation and completion collision should each be tracked independently. A real 27.3 comparison remains necessary. No voice settings, app distribution or other devices were touched.

## Source and rollback

Local branch `codex/366-refresh-and-queue` contains `8dfb2b990d50e652f827736975a5daf855e6c610` for the four product files and scoped refresh tests. Commit `5f3d83fc75be0f0c1dd9604ba3304b3443636624` adds a 36-show interleaved 835-episode persistence and grouping test. Neither commit changes schema or stored settings. Revert just `8dfb2b99` on a review branch to restore all prior reloads. Keep the queue ordering test and disposable probes. No branch was pushed. Protected review and CI remain required before integration.

## 16:06 uninstrumented regression checkpoint

The first run from the linked worktree executed 3,094 unit cases, 35 skipped, one failure. The Listening Places writer inventory compared paths with an extra checkout directory. Every count matched. As [on 362](performance-362.md), Xcode compiled via /tmp and enumeration resolved /private/tmp. Extracted the committed app, Watch, project, config, tests, project.yml and Inbox guide under DerivedData. Verified all 553 files against Git blob IDs. The unchanged full EarshotTests suite there executed 3,094, with 3,059 passes, 35 existing skips and zero failures. The inventory passed. Xcode 27.2, iOS 27.2, NavigationPreview.xcconfig, ONLY_ACTIVE_ARCH=YES, serial testing. No test exclusions or threshold edits.

On the reused simulator the first ten uninstrumented UI cases produced three passes and seven failures. In the first Inbox failure the navigation bar still read Queue after a tap, similar to the service focus-only behavior seen in the separate control. The test state is a possible confounder. A new iPhone 17 Pro simulator on the same runtime isolated the repeat with the exact same project and test selectors. The first eight, including all seven prior failures, passed. The unit and UI reruns overlapped on separate simulators and are functional checks only. No remote CI was triggered.

The original uninstrumented ten UI cases then completed with 10 passes, zero skips or failures in 403 seconds. They covered Discover return, removal of a selected Inbox item, losing podcast or folder scope, one VoiceOver stop per episode, Queue cleanup during a held refresh, status following the selected tab, Settings during changed feeds, opt-in navigation enable/edit/restore/disable and VoiceOver tab movement. The held Queue case retained survivors and did not restore either removed or played rows. Its remove-and-mark operation took 8.52 seconds idle and 8.27 and 8.32 seconds in the two held checks, including XCTest waits. The clean repeat supports a simulator-state explanation for the earlier failures without isolating which state. These are selected local UI tests, not the full required remote workflow.

## 16:09–16:33 independent rotor controls

Apple’s [XCUIVoiceOverService](https://developer.apple.com/documentation/xcuiautomation/xcuivoiceoverservice) lists speech, service state and four navigation methods. The installed 27.2 XCUIVoiceOverService.h agrees. None selects a rotor item. The earlier runner only used that service for navigation. [XCUIElement](https://developer.apple.com/documentation/xcuiautomation/xcuielement) separately supports synthesized two-touch rotation on iOS and keyboard interaction on iPadOS 15 or later. XCUIElement.h includes rotate and swipe in the iOS gesture declarations. The key-input declarations are visible to the iOS simulator SDK. Their presence alone cannot establish delivery as VoiceOver keyboard commands.

Apple’s [rotor guide](https://support.apple.com/en-lamr/guide/iphone/iph3e2e3a6d/27/ios/27) describes context-dependent options. Require speech identifying Headings before using a vertical gesture, then a direct move from Double Tap to Disney past Opening, and a direct return. An ordinary next-item move must reach Opening. Do not count scroll, programmatic targeting, labels that include the singular trait “Heading” or two ordinary movements as a rotor jump.

- On a new iPhone 17 Pro 27.2 simulator with distinct names, the initial utterance was “Double Tap, 1 episode Heading Actions available.” Moving forward returned Opening, then backward returned Double Tap. Rotation via `app.rotate(_:withVelocity:)` changed the VoiceOver service text. Positive turns repeatedly cycled through “Containers”, “Words” and “Actions Activate”. Immediate and 300 ms later readings agreed. No Headings selection was observed.
- Separate runs used 16 positive then eight negative 60° turns at 4 radians per second, six positive turns near 26° then four at 36° and one negative at 36° at speed 2, and six slower 45° turns at 0.8 followed by seven 60° turns at 3 after focusing Opening. Signed negative velocities accompanied negative turns. The episode yielded the same three choices. The combined repeat in Rotation.swift.txt used 18 positive and four negative turns. The last four all still reported “Actions Activate”. A stale value alone cannot confirm a turn. All four probes **failed** the Headings precondition. No vertical gesture was sent.
- A separate read-only check on this disposable simulator reached Accessibility, VoiceOver. The Rotor cell reported enabled and hittable. Tapping the text and later the cell left the navigation title at VoiceOver. No list of rotor choices could be verified. No preferences were changed. This Settings inspection is excluded from the reusable app probes.

## 16:40–16:46 iPad keyboard control

Apple’s [VoiceOver keyboard commands](https://support.apple.com/en-lamr/guide/iphone/iph6c494dc6/27/ios/27) furnished a second route. On a disposable iPad Pro simulator with iPadOS 27.2, the first service read timed out without speech before any key. The retry enabled the service, waited two seconds and tapped the starting heading, requiring the correct returned label. The public `XCUIElement.typeKey(_:modifierFlags:)` method with Control and Option delivered ordinary Right to Opening and Left back to Double Tap. With Command added, five Right presses yielded Characters, Words, Speaking Rate 50%, Containers and **Headings**. The speaking rate was read and never adjusted.

With Control and Option alone, one Down returned “Disney, 2 episodes Heading”, one Up returned “Double Tap, 1 episode Heading”. No direct focus setting between moves. The first matching UIKit events arrived 417 and 485 ms after issuing the keys, and the first post-command service reads at 677 and 747 ms. A second pass independently confirmed these jumps with matching events at 307 and 340 ms and reads at 570 and 553 ms. Neither pair included an Opening focus event. All times include the test driver's key injection overhead. This establishes a supported indirect system rotor route in this simulator and corrects the earlier runner limitation. The two simulator form factors and inputs differ. The three options observed on iPhone do not establish its complete option list.

## 16:49 Headings checkpoint

The [numbered iPad rotor log](queue-366-rotor.csv) uses the sequential CSV columns. Here a call is one keyboard command through the first different service text, including key synthesis. Every route independently focused Podcast 01, verified the literal Headings response, sent the full sequence of Down commands and reversed immediately using Up. No targeting, refocusing or scrolling commands between movements. All 140 commands reached their exact neighbor, with matching UIKit focus. No ordinary traversal was used to fill gaps.

| Distance | Down / up | Last heading | Down / up median ms | First matching focus median down / up ms | Headers reappearing on return | Changed AX tokens on return |
| ---: | --- | --- | --- | --- | ---: | ---: |
| 15 | 15 / 15 | 16 | 570 / 628 | 339 / 367 | 0 | 0 |
| 25 | 25 / 25 | 26 | 641 / 679 | 377 / 377 | 10 | 7 |
| 30 | 30 / 30 | 31 | 654 / 675 | 383 / 377 | 15 | 7 |

On both longer runs the first header disappeared as focus advanced to 17 and reappeared on return to 11. The initial group identities were retained. Lifecycle changes and differing object tokens alone did not predict a skip. The cadence, wider hardware layout and 27.2 runtime differ from the physical iPhone report.

## 16:54 longer section checkpoint

The [even distribution](queue-366-even.csv) put 24 episodes in the first seven groups and 23 in the other 29. Same 835 items, 36 groups, public keyboard route, 11-inch iPad Pro M4 simulator, iPadOS 27.2. Again 15, 25 and 30 Down commands reversed in exactly 15, 25 and 30 Up commands. Every command had the expected full service string and matching UIKit focus. The first header disappeared on advancing to 03 and reappeared only during the final Up. On return 14, 24 and 29 headers reappeared, with the same counts of changed AX object tokens. Reverse command medians were 577, 583 and 579 ms. First matching focus medians were 492, 486 and 489 ms. No cadence or speech claim follows from these simulator timings.

The full event windows included one extra label. In the 30-move reversal, focus on 06 was reported at +499 ms during the command for 06 and again +105 ms into the command for 05. Focus on 05 followed at +501 and +565 ms, and the service returned 05 at +585 ms. No episode received focus during any of the 280 heading commands across the two distributions. The CSV records only the first matching event per command. The identity tokens have no meaning across launches. No evidence of the reported jump on these routes. Native iPhone touch, audible timing, different scroll geometry, rapid cadence and 27.3 remain open.

## 16:57 adjacent names and iPhone calibration

The iPad adjacent control repeated the [358 setup](queue-headings-358.md) at idle. Each pass confirmed Headings and used Down, Down, Up, then ordinary Right to identify the neighbor. With distinct titles the headings were Disney, Adventure, Disney. With both named Disney the returned heading words and counts were identical. In both passes the centers in points were 378.25, 611.25, 378.25, followed by Harbor lights at 442.25. UIKit returned to the original Disney AX object after visiting a different one. The neighbor distinguishes the first group from the second, which begins with Morning ferry. The short functional controls overlapped a separate simulator run. Do not compare their timing.

On the 17 Pro simulator a separate angle sweep requested positive turns of 7, 10, 12, 15, 18, 21 and 24 degrees at 1.25 radians per second. It yielded Containers, Speaking Rate 50%, Words, Actions Activate, Containers, Words, Actions Activate. The runner exited unexpectedly before a negative turn returned, logging “freed pointer was not the last allocation”. The restarted runner ran zero cases. Xcode reported failure. This does not establish an Earshot crash. The next positive-only test passed. Starting at Double Tap after the Opening control, a single 10-degree turn at 1.25 returned **Headings** immediately after the call and again 300 ms later. Public `app.swipeDown()` returned “Disney, 2 episodes Heading” and `app.swipeUp()` returned “Double Tap, 1 episode Heading”. No intermediate targeting. The calibrated public path supersedes the unsuccessful angle trials above. Xcode describes gesture synthesis as best effort, so verify the selected option on every run.

## 17:07 iPhone backward failure

Reproduced a backward Headings jump at idle on the 17 Pro iOS 27.2 simulator. Kept the shipping Queue view and semantics with disposable logging only. All three fresh launches used even distribution and confirmed the starting label and Headings rotor. All 70 downward commands reached the exact next numbered group. All five upward commands across the three runs missed their expected destinations. The strict diagnostic failed with five assertions. [Per-command synthetic evidence](queue-366-touch.csv) includes expected ordinal on the uninterrupted path, actual service string, first UIKit event matching that result, center Y, process-local object, all focus notifications and header appearance transitions. The start row includes initial setup events before the anchor. Plus and minus are SwiftUI lifecycle events, independent of clipping, and can repeat during one swipe.

| Down | Last group | Up results, in order | Median forward matching focus ms | Matching focus ms on each Up |
| ---: | ---: | --- | ---: | --- |
| 15 | 16 | Queue | 552 | 2,712 |
| 25 | 26 | 36, 32, Queue | 545 | 2,247 / 2,713 / 4,036 |
| 30 | 31 | Queue | 601 | 4,309 |

A single Up from 16 coincided with 32 header appearances and 32 disappearances, including two passes through earlier headers. UIKit reported 16 again at +1,617 ms and Queue at +2,712 ms. From 26, one Up produced focus on 36. During the next Up, an episode in group 32 and its header alternated before the service returned 32. The final swipe from 32 had 64 appearances and 64 disappearances. From 31 the first Up coincided with 62 of each. Group identities matched across repeated appearances. The Queue toolbar heading is outside the List. Focus there does not establish a scroll reset. The test stopped each reversal at the first non-podcast result. It did not navigate back to a desired row to complete the sequence.

Median forward driver returns took 5.62–5.65 seconds including XCTest waits. The driver issued the next command immediately upon return, far slower than human flicks. These jumps agree in direction with the physical report, not in exact sequence or magnitude. The first two reversals preceded the parallel iPad layout control. No feed refresh or private data. No attribution to a voice, input method, app focus policy or OS defect.

## 17:15 matched touch controls

Both [iPhone](queue-366-phone-short.csv) and [iPad](queue-366-pad-short.csv) used the same 10-degree rotation, Headings verification, app swipes, 36 groups, 835 total items and 01 → 05 → 01 target sequence. Both began with the small distinct-name control. The long sections came first, then the one-episode prefix, in fresh launches. The driver returned roughly every 5.5–5.7 seconds. The absolute distance and gesture count were held fixed within each simulator.

- iPhone long sections failed. Moving to 05 removed 04 and realized 05 at center Y 684. One Up passed through appearances of 04, 03, 02, 01 and 05 twice. UIKit reported another 05 at +828 ms followed by the toolbar Queue heading at +1,245 ms. The last header to appear was 05. The initial target was 04.
- iPhone short sections passed. Headers 01–05 were all present at entry. From 05, Up reached 04 in 300 ms by UIKit focus and returned the expected service text. No header reappearance was required.
- iPad passed both. On long sections 04 remained realized on reaching 05. The first Up returned to the same 04 object. The next three previous groups reappeared during their respective steps. Requiring realization alone therefore cannot account for every failure. These profiles differ in viewport and compact versus two-pane presentation. The experiment does not isolate width from height or other system differences.

## 17:25 same iPhone, same 25-step route

The public key-input method actually delivered VoiceOver commands on the iOS 27.2 iPhone 17 Pro simulator. This is a local observation beyond the iPadOS scope described on Apple's element overview. There is no assumption of portable keyboard support on other phones or OS versions. Right and Left reached Opening and Double Tap. The fifth rotor turn identified Headings. Down and Up reached Disney and Double Tap directly. The PAD366 prefix in the keyboard probe identifies the shared helper, not the device.

[Matched command evidence](queue-366-matched.csv) comes from one serial test invocation with the same app binary, simulator, orientation, data distribution, settings and passive global frame logging. Keyboard ran first, touch second. Each launched a fresh, even Queue, focused 01, verified Headings and sent 25 downward commands. Both correctly reached 26. Target start interval 6.5 seconds, including the command itself, with an extra two seconds before reversing. There were no header frame, appearance, disappearance or AX focus events in the final 7.5 seconds before either Up. The service still reported “Podcast 26, 23 episodes Heading” at that point. This is a settled focus and layout check. No audio was measured.

| iPhone route | Actual median interval ms | Down median matching focus / service read ms | Start interval at reversal ms | First Up focus / service read ms | Result |
| --- | ---: | --- | ---: | --- | --- |
| Control-Option arrows | 6,552 | 475 / 544 | 8,544 | 3,979 / 4,025 | Queue Heading |
| Synthesized swipes | 6,507 | 549 / 5,622 | 8,512 | 3,993 / 5,628 | Queue Heading |

Both strict checks **failed**. The first Up produced 52 appearances and 52 disappearances on each route. The previous group 25 became realized with global Y bounds 139.7–160.0 points at +379 and +2,456 ms with keys and +443 and +2,416 ms with touch. Neither pass reported focus there. Focus returned to 26 at +2,330 or +2,284 ms, then to the toolbar at center Y 84. Group 26 was the sole realized header before and after, at Y 673.7–694.0. The service still returned Queue on another read 650 ms after each result. The same failure with both inputs argues against a touch-only explanation. The different service return times illustrate why those alone cannot measure focus latency. No physical iPhone inference.

## 17:28 viewport checkpoint

Repeated the short touch controls with public [scroll geometry](https://developer.apple.com/documentation/swiftui/scrollgeometry) and header frame logging. The 402 × 874 point iPhone app reported the navigation bar at Y 62–170 and Search queue at 116–160 before service enablement. The list's settled global bounds were 170–791. The last [scroll geometry callback](https://developer.apple.com/documentation/swiftui/view/onscrollgeometrychange%28for%3Aof%3Aaction%3A%29) before Up from Podcast 05 reported vertical offset 7,919.7, top and bottom insets 170 and 83, container height 874 and visible rect Y 7,919.7–8,793.7. No different offset was reported during that reversal before termination. Transient changes may be coalesced.

The previous header 04 appeared at +435 and +982 ms with Y 139.7–160.0, above the measured list area, in the vertical range of the previously measured search field. So did 03, 02 and 01. Header 05 returned to Y 673.7–694.0 twice. Focus on 05 occurred at +884 ms, then on Queue at +1,335 ms. The last realized header was still 05. With one episode each, 04 was already present and received focus at Y 624.8. The overlap is a geometry observation, not proof that the search field stole focus. The search field never received focus during the jump.

## 17:31 isolated layout trial

In a separate simulator copy only, the original groupHeader view was placed first inside Section instead of in its supplementary header slot. It kept the same label, native header trait, actions and binding. The short Double Tap → Disney → Double Tap control passed, but the first heading shifted from center Y 190 to 231 points. On the long groups, the first Down from 01 returned “Heading not found”. In the one-episode prefix, 02–04 succeeded, then the command for 05 returned “Heading not found”. The following Up commands started from the wrong anchor and cannot count as valid reversals. This trial regressed forward traversal and was rejected. No structural change to the shipping view.

## 17:34 top inset control and limits

On a second disposable copy the original native Section headers remained in place. Added one point of top padding to the grouped list only. The first heading moved one point. The list started at Y 171, the top content inset changed from 170 to zero, and the container height became 703. Before Up from 05 the last reported vertical offset was 8,090.7. Header 04 appeared at Y 140.7–161.0 twice, still ending ten points above the list. UIKit again reported focus on 05 then Queue, the latter at +1,326 ms. All eight short-section moves retained the correct order. One driver call took 6.09 seconds and most were near 0.52 seconds, so this pass does not control for pace. Rejected this change. Neither layout trial is in the product.

A system-selected rotor failure is reproducible without a refresh, repeated human gestures, duplicate names or direct focus reassignment. The incoming header is outside the measured list bounds in these failing iPhone cases. There is no evidence yet that a particular Earshot observer or a specific Apple defect causes that positioning. A further isolation test would match the list bounds, search placement, row height and native Section header in a minimal SwiftUI list of value types, then vary one dimension at a time. Keep both the successful small control and the failed long-group checks. Avoid extra focus assignments, hidden duplicate headings, synthetic announcements or a replacement rotor. Confirm on a physical phone before accepting any eventual fix.

## Repeat only on disposable simulators

Use the staged project above. For the calibrated rotation, set SIM to the disposable iPhone and CASE to testSystemRotorRotation366. This now runs the small control and the three distances on the even distribution. For the keyboard set SIM to the disposable iPad and CASE to testPadKeyboard366 for the control and all three distances, or testPadAdjacent366 for adjacent groups. Set TEST_RUNNER_EARSHOT_EVEN=1 on the testPadKeyboard366 command to change the 835-episode distribution. Run separately. The probes fail closed if initial focus, selection or the one-command jump cannot be confirmed. They do not turn on Quick Nav or edit any rotor preference. Session teardown restores the original VoiceOver service state. All probes are staged outside the product and regular CI. Use a separate log for each route. The CSV command applies only to completed numbered runs with all three distances. Keep the original test log for any unexpected sequence.

```sh
status_code=0
TEST_RUNNER_EARSHOT_SPEECH=1 xcodebuild test -project "$RUN/source/Earshot.xcodeproj" \
  -scheme Earshot -xcconfig "$PWD/config/NavigationPreview.xcconfig" \
  -destination "id=$SIM" -derivedDataPath "$RUN/$CASE" -parallel-testing-enabled NO ONLY_ACTIVE_ARCH=YES \
  -only-testing:"EarshotUITests/EarshotSpeechTests/$CASE" >"$RUN/$CASE.log" 2>&1 || status_code=$?
# After a numbered run, before the next build
DATA="$(xcrun simctl get_app_container "$SIM" media.payown.earshot data)"
python3 -B scripts/audit366/queue_report.py "$DATA/Documents/entry362.log" "$RUN/$CASE.log" --rotor
test "$status_code" -eq 0
```

For the short layout pair use TEST_RUNNER_EARSHOT_SHORT=1 with testSystemRotorRotation366. For the viewport check stage with `--frames --viewport`. To reproduce the discarded experiments, use separate staging directories adding either `--row-trial` or `--inset-trial` to these two flags. These edits apply only to the staged copy. For short runs and for iPhone failures substitute touch_report.py for queue_report.py and omit --rotor. It preserves the observed trajectory including misses. XCTest remains the pass condition. Do not infer a complete run from a CSV.

To reproduce the paced test use a fresh RUN and the same iPhone simulator. Keep the failure status. In the matched CSV, startDeltaMs is the interval between command starts and realizedFrames lists the last reported minimum and maximum Y for each realized header. These are layout measurements, not visibility assertions.

```sh
RUN="$(mktemp -d)"
python3 -B scripts/audit366/stage.py "$RUN/source" --frames
status_code=0
TEST_RUNNER_EARSHOT_SPEECH=1 xcodebuild test -project "$RUN/source/Earshot.xcodeproj" \
  -scheme Earshot -xcconfig "$PWD/config/NavigationPreview.xcconfig" \
  -destination "id=$SIM" -derivedDataPath "$RUN/dd" -parallel-testing-enabled NO ONLY_ACTIVE_ARCH=YES \
  -only-testing:EarshotUITests/EarshotSpeechTests/testPhoneKeyboard366 \
  -only-testing:EarshotUITests/EarshotSpeechTests/testPhoneSwipe366 >"$RUN/matched.log" 2>&1 || status_code=$?
DATA="$(xcrun simctl get_app_container "$SIM" media.payown.earshot data)"
python3 -B scripts/audit366/touch_report.py "$DATA/Documents/entry362.log" "$RUN/matched.log" --frames
test "$status_code" -eq 0
```
