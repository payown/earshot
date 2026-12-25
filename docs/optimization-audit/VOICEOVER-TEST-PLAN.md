# Physical VoiceOver verification

Use a test phone and a paired test Watch with disposable subscriptions and a separate test account. Use an approved test build when available. These steps do not require resetting a library. Never use a personal sync folder for conflict tests.

## Before testing

1. Record the build, OS versions, hardware, voice, speaking rate, text size and network. Compare the previous and candidate builds with the same settings, audio and test subscriptions.
2. Have a tester prepare 250 to 300 subscriptions, long and short titles, custom podcast names, a one-episode folder, a Queue of at least 20 items, downloads, bookmarks and partially played episodes. The XCTest stores in this branch are ephemeral. They cannot be opened on a phone after the tests.
3. Turn on VoiceOver. Keep speech at a comfortable rate. Note delayed speech separately from an ignored gesture or a pause in audio. Record the screen, last spoken label, next expected action and elapsed delay for each problem.

## Fast checks on iPhone

1. Launch after restarting the phone. Time until the first useful item speaks and responds. Terminate and relaunch twice, then background and resume twice. Record each separately.
2. Visit Inbox, Queue, Library, Downloads and Settings in order. Repeat in reverse. Flick forward ten times and backward ten times on each list. Try rapid flicks. Expect one stop per episode, predictable headings, correct badge counts and no lost gestures.
3. In Library, check two shows with matching names, a custom name, an article and a numbered title. Switch alphabetical and last-published order. Rename a test show, return and repeat. Check exact label, value, hint, trait, order and selected state against the previous build.
4. Open a show and use the Actions rotor. Verify the customized order, default double tap, podcast settings and episode details. Navigate a long episode list, search inside it, clear search and return. Verify focus after Back and after closing a sheet.
5. Select several episodes. Invert selection, cancel, reselect and add to Queue. Confirm one copy per chosen episode in the right order. Mark disposable items Played. Check announcement count against actual changes, then reopen. Delete a disposable episode. Verify focus lands on a surviving row or heading.
6. With a second test device, empty the currently selected one-item Inbox folder. Check whether Done remains available and the folder filter can be changed. Record a missing exit as PERF-007. Do not repeat on a personal library.

## Historical build 331 check

1. Open Library, Folders, a test folder, Folder options and Add podcasts. Lock and unlock with no refresh. Note the time to the first usable row and the first spoken response to a flick separately.
2. Repeat with a controlled refresh finishing around unlock. Have the engineer record foreground entry and actual refresh completion on the same clock. Compare several flicks before and after completion against the control. A delay near completion alone cannot establish the cause.

## Load and playback

1. Play local audio, then stream a test feed. During each run start a download, refresh the Library and sync only to the isolated destination. Navigate Inbox and Settings while work is active and after it settles. Check for delayed speech, audio gaps, repeated announcements, missing rows and count drift.
2. Over at least 30 minutes alternate 1× and faster playback. Switch episodes with the same cover, then a different cover, then no cover. Pause and resume rapidly, seek backward and to zero, skip chapters, change speed and set a short sleep timer. Check lock screen title, cover, rate and position after each transition.
3. Try Bluetooth disconnect, AirPlay, an interruption and return from background. Check pause policy and resume position. Stop and reopen. Compare the saved place and listening history. Cancel a download offline, reconnect and retry. Expect no duplicate job or unexpected removal.
4. For engineering measurement, profile an approved Release build with a compatible Xcode. Capture App Launch and signposts, then Time Profiler, Hangs and SwiftUI. Repeat with Allocations, Leaks, File Activity, Network and Power Profiler in separate runs. Record an idle minute, steady playback, ten transitions and the combined workload. Record usable-control time and first utterance separately. Keep traces local, especially when they may contain account or feed data.

## Watch and two-device checks

1. On Watch, visit Home, Library, Inbox, Up Next, Now Playing and the widget. Check full titles, counts, chapter actions, selected states, Crown navigation and action order. Move first, middle and last Queue entries. Report focus jumps or incorrect position speech.
2. Disconnect the phone and Watch. Remove an episode on Watch. On the phone reorder the old Queue without adding the episode again. Reconnect and refresh twice. Expect it to stay removed. Explicitly add it again later. Verify that the later add arrives exactly once.
3. Start a long episode at ten minutes. Pause during buffering. Check both saved places before resuming. An unrequested zero is a failure. Repeat with a deliberate seek to zero and confirm it persists.
4. Use two disposable Listening Places files with different positions. Apply newer, then older data. Confirm no unintended rewind or revived subscription. Repeat while offline, reconnect and ensure updates settle. Keep excluded feeds and labels out of the shared file.

## Appearance and acceptance

1. Repeat the Library, Queue and Settings checks at the largest accessibility text size. Have a sighted reviewer inspect clipping, toolbar reachability and contrast in light and dark appearance, with Increase Contrast and Reduce Motion on. Test on iPad in a narrow and a wide window.
2. Record pass, failure or untested for each group. Treat a lost action, inaccurate success announcement, wrong listening place, revived Queue entry, inaccessible exit or interrupted audio as a release blocker. Return settings on test devices to their previous values.

This follows Apple's [VoiceOver evaluation criteria](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/voiceover-evaluation-criteria), [VoiceOver guidance](https://developer.apple.com/documentation/accessibility/voiceover) and [accessibility testing workflow](https://developer.apple.com/documentation/accessibility/performing-accessibility-testing-for-your-app). The [automated audit](https://developer.apple.com/documentation/accessibility/performing-accessibility-audits-for-your-app) supplements physical verification.

## Short acceptance pass for the follow-up

Only after authorization, install matching locally signed Release phone and Watch builds of the reviewed code revision in [results](RESULTS.md) on a dedicated test pair. Use the same disposable library on the audit control at `3e6ef2c3`. Leave the App Review build and personal devices alone.

1. On Library check the full heading, Personal Audio count, long author and last visible unplayed count. Repeat at default and largest text, in light and dark, with Increase Contrast and Reduce Motion. Scroll the last row fully above the tab bar. Record whether a clipped glyph or low contrast follows the row. Confirm the same spoken order and actions. On iOS 26.5 have the engineer inspect the two titles and count at the lower boundary, then scroll each one clear. Record the actual element and foreground and background colors.
2. With 300 test shows, flick from the same show heading to Podcast settings at idle, during a held refresh and after completion. Log first usable row, first spoken response and audio continuity separately. Follow the build 331 control above. A responsive row with late speech points to a different path from simultaneous row and speech delay. Match a stall to a symbolicated sample before assigning cause.
3. Resume a slow test episode at ten minutes on Watch and pause immediately. Reopen and check ten minutes survives. Advance to fifteen on the paired test phone and sync. Retry using the Watch button and remote Play. Explicitly seek to zero and verify zero survives relaunch and peer reconciliation. Reorder Up Next and confirm spoken positions, counts and rotor order.
4. Refresh one downloaded show with a corrected enclosure and the same GUID. Keep a second episode referring to the old file. Verify one new transfer, both episodes playable, intact Queue, history and bookmark. Cancel and retry, then verify a newer transfer survives a late completion.
5. For the approved changes, use the [three exact scripts](REMEDIATION-PLAN.md#michaels-approval-decisions). Use a separate developer test build for injected failures. A normal Release installation cannot force the save hook. Confirm durable state after relaunch and check the second device. Stop if an uncommitted mutation appears, speech overstates success, or an exit is lost.

## PERF-017 boundary check on authorized hardware

1. Use a dedicated test phone and a sighted reviewer. Open Library with a long list. Start at standard Large. Repeat at maximum text after a cold launch and after changing size while Library is visible.
2. Read the heading, then Personal Audio, first with no files and then with one fixture file. Check the whole heading is comfortably legible, both words and the count fit, and the same single row announces the correct value.
3. Choose one show partly behind the floating tabs. Record its title and count. Flick to it and check whether focus brings the text clear of the bar. Scroll it fully above the tabs, then repeat with the next show. At the actual end of the list check that the final show can be revealed and activated.
4. Have the reviewer compare contrast on the same unobscured text and behind the bar. Use Accessibility Inspector to identify any 26.5 contrast targets. Record OS, size, row, bar position and speech separately. A failure that follows the fully visible row or leaves a focused action obscured needs a new capture before sign-off.
