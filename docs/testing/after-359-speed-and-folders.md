# Playback speed and folder picker checks after 359

The local branch starts at f1b0560e. Its application sources match the 1.3.2 (359) archive at fcd8a26f. Checks used iPhone 17 Pro simulators on iOS 27.2 and Debug builds with the same compilation condition as 359. No physical phone was involved.

## [#1110](https://github.com/payown/earshot/issues/1110)

Before the change, the test used the same model assignment and save as the Podcast Settings binding. The loaded player and Now Playing both stayed at 1.25× after selecting 1.5×. The paused player kept the previous default after selecting 1.75×. Resuming applied the saved 1.75×, which then remained stale after choosing Use global. There was no need to relaunch to reproduce the discrepancy.

The saved change now updates the loaded show in the shared main context. A separate regression caught a stale paused Now Playing default even after the player default was correct. The final tests cover both rates, play state, position, a different show, a handoff override, another episode of the same show and returning to the global rate.

Three UI tests selected 1.5× in Podcast Settings, the Library context menu’s Edit per-podcast speed action and a folder’s podcast detail → Podcast settings. A disposable Debug copy also loaded a synthetic 120-second silent WAV and checked the actual player default rate, Now Playing current and default rates, unchanged playhead and playing state during each edit. All six playing and paused combinations passed. The extra instrumentation is absent from app source.

A folder podcast row has a fixed Remove from folder action. It has no direct speed action. No menu was added. On a phone, verify audible speed while playing and on resume, including the Library VoiceOver action and adjustable picker. Check a different show and Use global. Keep the report open for those checks.

## [#1100](https://github.com/payown/earshot/issues/1100)

In the real Manage folders picker, the fixture starts with membership in Technology › Accessibility and a second Work › Accessibility branch. New folder preselected the existing parent. The test checked the destination before confirmation, chose Create and Add, and verified that parent and child were selected while Work › Accessibility stayed unselected. VoiceOver traversed the child as “selected Technology › Accessibility › Screen Readers Button Removes this podcast from the folder”.

FolderRepository tests cover reading saved membership from a fresh context, Move, a disappearing parent and failed saves. The in-memory UI fixture does not survive relaunch. Confirm reopening on a device, the creation announcement and immediate focus, cancellation and keyboard use before closing. No shipping picker code changed.

## Migration tests

Build 359 testing had intermittent file-byte differences on the V12 metadata gate and V11 restore rollback comparisons. The test fixtures now finish pending SQLite writes before the snapshots. Both byte comparisons remain intact. There is no production migration change. The evidence is consistent with SQLite checkpoint timing and does not establish that timing as the only possible cause.

## Results

At 7f77cf65 the focused run passed 325 unit and five UI cases, with 11 opt-in migration fixtures skipped. Each of the two migration comparisons then passed five consecutive executions. Those repeats and the six instrumented speed checks are separate from the focused totals.
