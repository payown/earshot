# December 18 refresh investigation

The 351 iPhone 18 Pro Max report on iOS 27.3 with VoiceOver included an initial four-second block, three shorter pauses and another two seconds. Swiping in Settings on a separate run also paused. Playback position and Queue order held. This remains an open physical report.

## What we measured

Used isolated source archives at 42422af5 (351) and 840be004 (documentation on top of d27f77d9, wireless 353). Both use the same refresh implementation. Debug, legacy tabs, iPhone 18 Pro Max simulator on 27.2. Synthetic in-memory store, 288 shows, 2,863 initial Inbox episodes. A held-feed fixture returned after 160 ms with one new item for feed URLs ending in 0.xml, 29 additions total. No live network or device library. The available whole-library trigger was Library → Refresh library. We tapped it and immediately tapped Inbox or Settings, omitting Refresh for the idle controls. This does not establish the exact trigger the reporter used.

A 20 ms main-queue heartbeat tracked intervals between callbacks, including the timer period. Timed InboxRepository.currentEpisodes separately. Recorded main selection, root and Settings body evaluations, progress, checkpoints, background actor saves, merge, transport statistics and snapshot publication. XCUI measured first element existence from before the first tap, including automation idle waits. That is a coarse proxy, not a measure of speech latency. The original #169 anchor moved below the visible results after new episodes arrived. The last snapshot contained 2,892 items. No claim that the same row remained visible.

## Findings

The resolver fetched model identities in batches of 100 but left the relationships and scalar values unloaded. The first synchronous membership pass then read them together. The change resolves status and catalog membership inside the existing guarded batches and checks cancellation after the last yield. It retains render-time membership validation, sort order and stale-model guards.

In the Settings run, 351 and 353 each delivered 288 progress callbacks, 30 background saves, 30 checkpoints, 26 merges and two observed root evaluations. Settings evaluated seven and two times respectively. Main checkpoint side effects peaked near 41 ms, transport statistics at 4 ms or less. One 351 heartbeat gap reached 1,078 ms during other simulator startup, without a corresponding long checkpoint. Concurrent simulator and build activity make single-run comparisons noisy.

A separate 25-second Time Profiler recording of the 353 path, filtered to PID 61760, found 745 ms during initial UI construction including Settings, 364 ms dominated by an XCTest accessibility snapshot, and 328 ms including subscription row construction. No repeated seconds-long stall was attributed to a persistence call. No Settings, persistence or global notification changes follow from these data.

## Timings

Each cell lists one measurement per run, with both post-change measurements in run order. The second idle run still had a one-second gap outside the membership pass. These results support the narrower membership change and do not establish a consistent improvement in total entry time.

| Inbox case | Longest membership pass (ms) | Longest heartbeat interval after tab selection (ms) | First #169 match (s) |
| --- | --- | --- | --- |
| 351 idle | 521 | 1056 | 3.98 |
| 351 refreshing | 351 | 635 | 4.50 |
| 353 idle | 398 | 1076 | 3.77 |
| 353 refreshing | 372 | 807 | 5.11 |
| Batched idle | 16, 33 | 372, 1016 | 3.56, 4.40 |
| Batched refreshing | 19, 26 | 446, 363 | 4.84, 4.91 |

Settings navigation bar detection took 3.54 s idle and 5.06 s during refresh on 351, 4.10 and 4.79 s on 353, and 4.90 s during refresh after batching. The active timer includes an extra tap. Settings peak heartbeat intervals during refresh were 1078, 401 and 447 ms respectively.

Local evidence on this Mac lives under `/private/tmp/EarshotDec18` while retained. See comp351, baseline, prof, pre1 and pre2 logs and event files, profile.trace, triagePID.txt, stats and summary.py. Scratch probes are excluded from the app. Regression tests in InboxBadgeCountTests exercise multi-batch resolution, dismissal, deletion and cancellation.

## Physical follow-up

Repeat a cold and warm switch with VoiceOver on, both idle and immediately after the same manual refresh. Record the exact starting control, approximate library and Inbox sizes, first usable swipe, speech interruptions while swiping Settings, final Inbox membership, Queue order and playback position. If repeated pauses persist, capture a compatible on-device trace covering that interval.
