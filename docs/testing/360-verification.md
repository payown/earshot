# Local verification for 1.3.2 (360)

This is an engineering record. Use [the listening checklist](360-local-retest.md) for beta retests.

## Preservation

The 359 archive source fcd8a26f is an ancestor. The release behavior changes are confined to PlayerService and PodcastSettingsView for [#1110](https://github.com/payown/earshot/issues/1110). The [original reproduction and three entry points](after-359-speed-and-folders.md) include playing and paused checks. Screenshot and synthetic feed changes support offline Debug fixtures. The SQLite checkpoint changes are test-only.

The opt-in navigation implementation from f0399431, 7cb10503, 4c8a514c, d27f77d9, e23ddc66, 237e05c7, abb02c6e and 11872522 was already in 359. Both versions used config/NavigationPreview.xcconfig and the default remains off. No alternate preview branch was imported.

A disposable hosted test populated the normal store and defaults in a simulator build of fcd8a26f. Before and after installing 360 over 359, assertions checked Queue GUIDs third, first, second in that order, first unplayed at 12 seconds, the downloaded flag and readable 480044-byte verify-359.wav, membership in Technology › Accessibility, enabled opt-in and library,queue,inbox,settings order. The 360 reader did not seed data. These were Debug builds with test-only instrumentation outside the application, separate from clean simulator checks.

## Scope of the checks

* [#1101](https://github.com/payown/earshot/issues/1101) uses the existing default off. Exercise both direct Follow and preview from Discover search and Browse categories. The sheet requires both opt-in and available folders. Check explicit filing and cancellation. A visible following state and absence of player UI do not establish exact VoiceOver focus or the subsequent row activation in [#1136](https://github.com/payown/earshot/issues/1136).
* [#1100](https://github.com/payown/earshot/issues/1100) uses two parents named Accessibility under Technology and Work. The picker test types a name, cancels, checks the selection, then creates Screen Readers under Technology › Accessibility. Check automatic focus after dismissal, announcements and hardware keyboard on a phone.
* [#1102](https://github.com/payown/earshot/issues/1102) uses testLibraryRefreshHonorsOppositePodcastPoliciesWithoutPlayback. Manual refresh runs with synthetic feeds and a recording downloader. Both opposite overrides, repeat refresh and older episodes are checked before Play. Completion uses a generated local audio file. Confirm network delivery and offline playback on device. Download All remains separate.
* [#1116](https://github.com/payown/earshot/issues/1116) uses testDownloadedNearEndSkipAndNaturalEndPreserveUnrelatedQueueRows. A 10-second skip at 28 of 30 seconds while playing and a natural end both complete and advance. Paused skip seeks to the end without marking played. Unrelated history stays in Queue. The original stuck Played row did not reproduce. The custom two-finger right swipe and tester-specific configuration require an iPhone.

## Simulator evidence and limits

The focused iOS 27.2 run passed 676 unit tests and skipped 11 opt-in cases. A prior prefetch mismatch passed in isolation and in this combined run. The changed-feed Settings test enters via Refresh library, the current manual control. Inbox VoiceOver traversal is checked separately. Neither reproduces the reporter’s earlier Refresh Inbox command. Queue selection survived three held-refresh trials. Chapter help and action logic were checked separately from physical rotor gestures.

The picker announced the selected Screen Readers path after creation. On the disposable persistent store, a separate process called createAndFile under the existing Accessibility parent. A fresh test-host launch then read both Technology › Accessibility and Technology › Accessibility › Screen Readers. The screenshot UI fixture itself is in memory.

Navigation uses the simulator VoiceOver service for forward and backward traversal and speech, with harness-driven actions. The two-move sequence spoke Library 3, Inbox 2, Queue 1, Inbox 2, Library 3. The reverse case spoke Library 2, Inbox 1, Library 2, Queue 3. Pin and Unpin checks used focus traces and speech. Check the physical Actions rotor on a phone. One initial cancel/drop run reached the expected order then stalled on relaunch and was terminated. One initial Inbox run returned VoiceOver automation error 3. Keep the first attempts separate from reruns.
