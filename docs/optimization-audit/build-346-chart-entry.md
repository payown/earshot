# First chart entry with VoiceOver in build 346

On the first Fiction visit Michael heard “Loading podcasts”, then delayed clicks after repeated right flicks. Exploring by touch restored navigation. Paging and reopening Fiction worked on that attempt. Health & Fitness initially seemed near the bottom. These are separate from [paging, refresh and app return](build-346-voiceover.md).

**A forward move from the loading row could enter the bottom tabs before results arrived.** In both charts in the Slow run, five moves reached Inbox, Queue, Library, Downloads and Settings. The next four calls each took 2.28–2.31 seconds. One returned the count announcement and three repeated Settings, without another named focus change. Touching the first show and moving right reached the second. This reproduces a route out of the list. It cannot identify the phone’s focused element, clicks or speech onset.

Except for the two Fresh runs, each run opened Library, Discover podcasts, Browse categories, Fiction, Top Fiction shows, then backed out, reopened Fiction and opened Top Health & Fitness shows. Times are milliseconds from the model’s load call. Replace marks the state change. Announce marks the count announcement request. First gives the first named focus event after load, which can still belong to the outgoing screen. Right marks the first forward request. Next gives the first named focus event after that request. Gap is the largest display callback interval ending between load and the end of the move sequence. Negative requests started before load. Show numbers start at zero.

| Run | Chart | Replace | Announce | First | Right | Next | Gap |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Slow | Fiction | 3533 | 3595 | 195 Loading | 544 | 632 Inbox | 110 |
| Slow | Reopen | 57 | 108 | 421 Back | 533 | 583 Fiction | 198 |
| Slow | Health | 3512 | 3535 | 165 Loading | 532 | 608 Inbox | 83 |
| Wait | Fiction | 3548 | 3611 | 157 Loading | 5143 | 5152 Show 1 | 127 |
| Wait | Reopen | 50 | 102 | 478 Back | 2160 | 2196 Fiction | 124 |
| Wait | Health | 3510 | 3522 | 143 Loading | 5135 | 5150 Show 1 | 84 |
| 900 ms | Fiction | 944 | 1009 | 181 Loading | 550 | 636 Inbox | 144 |
| 900 ms | Reopen | 60 | 107 | 431 Back | 531 | 584 Fiction | 128 |
| 900 ms | Health | 908 | 919 | 154 Loading | 520 | 589 Inbox | 66 |
| Immediate | Fiction | 60 | 111 | 471 Back | 575 | 640 Fiction | 196 |
| Immediate | Reopen | 56 | 104 | 407 Back | 530 | 581 Fiction | 190 |
| Immediate | Health | 44 | 57 | 313 Back | 511 | 563 Health & Fitness | 92 |
| One | Fiction | 3564 | 3631 | 189 Loading | 561 | 640 Inbox | 125 |
| One | Reopen | 37 | 74 | 298 Comedy Fiction | -56 | 298 Comedy Fiction | 86 |
| One | Health | 3518 | 3540 | 133 Loading | 514 | 591 Inbox | 81 |
| Fresh 900 | Health | 952 | 994 | 131 Alternative Health | -53 | 131 Alternative Health | 91 |
| Fresh Wait | Health | 3556 | 3600 | 172 Loading | 5166 | 5183 Show 1 | 114 |

Slow, Wait and One each injected 1.75 seconds per response. Immediate added no delay. Reopen hit the chart cache without network requests. Wait allowed focus to settle before moving. Show 0 received focus without input 1,402 ms after replacement in Fiction and 1,256 ms after replacement in Health. Right then reached show 1. The 900 ms run used two 450 ms delays. In Health, Inbox gained focus at 589 ms, yet the first move returned the count announcement at 1,286 ms. Queue followed. Speech alone would have missed the first change.

We ran a Debug build from the [existing review branch](https://github.com/payown/earshot/commit/dc43980627e5a0fdd6a8f793ff925c4b3054e313) on an iPhone 17 Pro simulator with iOS 27.2 and Xcode 27.2. Temporary URLProtocol responses supplied 100 synthetic chart IDs and reversed lookup results through the real service and session cache. Categories had distinct feeds. A 300-subscription in-memory fixture, synthetic descriptions and local artwork kept live data out. No paging, feed refresh or app switch occurred. The first four runs enabled VoiceOver before selecting each chart and disabled it after measuring that visit.

The One run kept VoiceOver enabled between visits. One right move during each slow load reached Inbox. After 5.5 seconds without input, current speech gave the count. Two left moves reached Load 25 more results and the 25th show. Two right moves returned to Inbox. This demonstrates how navigation can reach the bottom without any automatic jump to a late show. Reopening cached Fiction was an outlier. The first right request began 56 ms before load, while the prior screen was still producing focus events. Back and the Fiction heading followed. Three more moves repeated Fiction in 2.33–2.34 seconds each. There was no new named focus event. The other four reopens and both immediate uncached visits traversed the headings to the first show.

All visits evaluated 75 row bodies for 25 shows across initial display and two description updates. A 28.63-second Time Profiler recording covered the One run’s first Fiction entry. During the first 600 ms after replacement, 29 of 256 main-thread samples included DirectoryPodcastResults.body. Sample counts cannot establish elapsed work. Instruments warned of a table without an input source and returned no hang rows at the 250 ms threshold. The trace cannot exclude a device stall. XCTest returns include automation time. Focus notifications are independent of those returns.

Michael also found focus near the top after force-quitting and reopening Health & Fitness. This does not establish cache state. Fresh 900 and Fresh Wait opened Health first in new processes with the same delays as 900 ms and Wait respectively. In Fresh 900 the first request began before load and the next moved to Inbox. Fresh Wait reached show 0 without a move 1,315 ms after replacement, similar to Wait after Fiction. No automatic jump to a late show was observed. Keep native focus and actions intact. A future authorized device capture should distinguish outgoing-screen focus, loading, tab focus, result publication and speech before considering a change. Forcing focus on every response could interrupt deliberate tab navigation.
