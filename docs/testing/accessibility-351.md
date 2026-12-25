# Earshot accessibility checks for 1.3.2 (351)

Use the repository root of the test worktree. The reference source is 42422af5.
The runner uses Python 3, Xcode 27.2 (27B52), an iPhone 17 simulator and iOS 27.2.
Keep one speech run active at a time. The test app requests English (US). Use an English simulator for system speech.
Each invocation creates a disposable simulator and Debug build. Allow time for a cold boot and build.

```sh
python3 scripts/accessibility/run.py speech
python3 scripts/accessibility/run.py speech --case testLibraryKnownDuration
python3 scripts/accessibility/run.py screens
python3 scripts/accessibility/run.py journeys
python3 scripts/accessibility/run.py logic
python3 scripts/accessibility/run.py audit
python3 scripts/accessibility/run.py audit --appearance dark
python3 scripts/accessibility/run.py all
```

Use --runtime and --model with installed CoreSimulator identifiers for other devices.
Speech requires iOS 27 or newer. Use screens, logic and audit separately on older runtimes.
The opt-in flag is TEST_RUNNER_EARSHOT_SPEECH=1. Use the runner for the fixture and isolation.
It copies versioned build inputs and injects the additional seed only into a temporary DEBUG copy.
The ordinary #166 comparison uses the original screenshot seed. The new speech tests restore
the simulator's previous VoiceOver setting in teardown. The runner deletes its own simulator on exit.
It prints the artifact directory containing transcript.txt, run.log and run.xcresult.
Save that directory before temporary storage expires. Inspect failed audits in Xcode for screenshots.
A skipped or missing selection fails the runner. Record setup failures separately and rerun the same case.
Do not convert a silent service, wrong focus or unavailable screen into a duration failure.

## Reading the evidence

* A snapshot reports an exposed label and value. With VoiceOver enabled, the episode value can include a description.
* [Apple’s VoiceOver test service](https://developer.apple.com/documentation/xcuiautomation/xcuivoiceoverservice)
  supplies Output.utterance for current speech and sequential movement. Check the title and control before interpreting the time.
  This captures the intended utterance. Playback through speakers and interruption by another announcement still require listening.
* Known unplayed #166 has 2,760 seconds and duration speech enabled by default. Move past it and back.
  The separate detail test selects the row with VoiceOver off and then focuses Play with VoiceOver on.
  Play has its own label and hint. The controls pair Harbor lights (unknown) with Twilight crossing
  (played with duration enabled, or unplayed with duration disabled). No episode descriptions in those controls.
  The parser rejects a blank name, a Play prefix, wrong units, wrong duration and missing time.
* Native audits cover visible content for contrast, hit regions, element detection, descriptions, Dynamic Type,
  clipping and traits. Review individual findings and rerun after scrolling or changing presentation.
  An audit warning needs inspection before treating it as a confirmed user-facing defect.

## Coverage matrix

Entries identify executable probes, independent of the latest result. A dash means no selected probe.
Update this table when adding a workflow. Keep the command, OS, fixture, observed output and open gaps with each run.

| Workflow | Speech or sequential focus | Semantics, actions and audit | Next device or missing check |
| --- | --- | --- | --- |
| Inbox | journeys one stop per episode | screens unique row and selected tab, audit | Keep focus through insert, refresh and return |
| Library, folders and search | — | screens names and count, journeys folder, search placement and Personal Audio empty state, audit | Restore focus on folder exit and after clearing search |
| Show and episode details | speech #166 both directions, time controls and detail Play | snapshot value, All filter, show audit | Compare actual speech after changing verbosity, touch exploration and custom action selection |
| Grouped and flat Queue | speech known time, controls and duplicate Disney groups, journeys removal | grouping, cancel and bulk removal, Queue audit | Use Headings rotor forward and backward across both groups while scrolling, then after refresh |
| Discover | journeys description and mini player return | screens search, categories and Top Fiction entry | Empty results, pagination and order after dismissing search |
| Downloads | journeys removal confirmation | screens failure summary, journeys delayed failure and retry, audit | Announcements during retry and focus after cancellation |
| Player and mini player | journeys return from Discover | screens names and target geometry, journeys largest text and speed, audit | Audio interruption, route change, lock screen and seek feedback |
| Settings | — | screens duration switch and state changes, audit | Return to episode and verify persisted preference by ear |
| OPML | journeys selective preview | search and cancel | Invalid file, large import, progress announcements and final focus |
| Feed Repair | journeys decision | decision controls in same test | Ambiguous matches, failed save, Undo and focus restoration |
| Episode actions | journeys selected defaults and confirmations | logic tests action order, dynamic names, time and row labels | Check actual Actions rotor enumeration and activation |

## Variants and limits

* Repeat screens and audit in light and dark. Check increased contrast and Reduce Transparency separately.
  Repeat largest accessibility type, Bold Text and landscape on a small phone and iPad with split view.
  Existing largest-text checks cover selected player controls and a Discover return path only.
* With Reduce Motion on, dismiss sheets and return from playback during refresh. Check that the focus target
  survives, the interface settles and speech finishes. Repeat cold launch, foregrounding and interruption recovery.
* For Voice Control use Show Names and activate repeated labels. For Switch Control scan through groups and
  complete confirmation and cancellation. For Full Keyboard Access tab both ways, activate and dismiss.
  For hardware braille pan over each title and time, route to a row and check selection and status changes.
  These are manual gaps across all workflows.
* On hardware record device, OS, build, language, speech rate, hints, verbosity, Earshot duration preference,
  grouping, episode state and exact gesture. Compare an older supported OS and the current OS. Use synthetic shows.
  For duplicate headings record neighboring episode titles to distinguish identical names. Compare the Headings
  rotor with individual swipes. Check that movement from the second Disney reaches the first before Double Tap.
* watchOS is separate. EarshotWatchUITests contains home, offline Library, Queue sync, Downloads, chapter,
  speed, timer and playback checks. This iOS runner does not run them. Watch speech, Digital Crown operation,
  VoiceOver gestures, complications and phone handoff need separate verification.

## Findings from the 351 simulator run

On iPhone 17, iOS 27.2, both list rows exposed and uttered “46 minutes” on #166,
including on return from #165. Library also said “Queued” and Queue included the show name.
The detail Play control spoke the title, Button and “Starts playback immediately” without time.
The unknown, played and duration-off rows omitted time. The two Disney headings and intervening
episode names occurred in order in both directions. Neither tester report can be closed from these results.

Repeat the following checks before changing presentation. These are native audit findings.

1. Inspect player elapsed time and Show notes, and Queue’s Select episodes in both appearances.
   All three failed contrast in both. The second player time failed in dark mode.
2. Identify the three small hit areas in each of Inbox and Queue using the Xcode audit overlays.
   The callbacks did not supply stable element names for those findings. Check touch and Switch Control.
3. Check Sort oldest to newest and Play in this order at larger text sizes. The episode list
   audit warned about scaling and clipping for both. Also check the Downloads search field and
   navigation titles. Distinguish system controls from app-owned text before choosing fixes.

### Run record for December 17, 2026

Across targeted runs 149 logic tests, nine speech tests (including the parser control), six screen tests and
14 existing journeys passed. Early speech probes returned no output or failed to move focus. The final speech
checks wait for a nonempty utterance. The journey run passed 11 initially. Download status timed out,
Feed Repair had no initial speech and Inbox failed to move forward. All three passed on a separate run.
The Settings test now enters through the tab and taps the trailing switch because the screenshot
shortcut opens Downloads settings and the switch frame includes its label.

The seven audit tests each reported issues in light and dark. These 14 screen and appearance combinations
remain failing. One failure can contain several findings, including “Contrast nearly passed”.
No findings are suppressed. Check the saved Xcode results alongside the transcript before triaging.
