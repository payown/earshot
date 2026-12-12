# Build 346 VoiceOver investigation

**A refresh fix is ready for review. Both phone observations remain open.** An automatic foreground refresh on the background actor wrote an unchanged publication date to every podcast in the comparison. On a 300-show synthetic library this repeatedly rebuilt the open chart and the Library underneath it. Skipping that write reduced the work in both comparisons below. Refresh started more than three seconds after scene activation. It can compete with later navigation, but the first move in these comparisons was already complete.

At 25 to 50 shows, the first forward move reached the scroll bar in two trials. The second forward move returned the same control after about 2.3 seconds in the test service. This is a candidate for a device focus trace. No paging, focus, speech, action, playback or scheduling behavior was changed. No instrumentation remains in the app.

## Discover category results

The initial chart request returned 100 synthetic shows. Each button press revealed 25 already present. In the idle run, assigning the count and requesting focus took about a millisecond. The longer prefix appeared in the view builder in 3–6 ms. VoiceOver's count announcement, loading descriptions and reaching another show are different milestones.

With descriptions enabled, each expansion asked the actor for the first four cached feeds and then the full visible set. Only 25 feeds needed new descriptions. In the idle run every earlier row body ran twice, once for the new prefix and once after the description dictionary changed. The 25 new rows also ran twice. For 50, 75 and 100 total shows this meant 100, 150 and 200 row body evaluations respectively. The corresponding feed lookups numbered 125, 175 and 225. This is a measurable source of repeated work. The navigation times did not grow consistently with it.

The next table gives milliseconds from entry to the app action. “Prefix” is the first longer list evaluation. “Descriptions” is the changed dictionary. “Tap done” is when XCTest returned from the double tap. “Move done” is when the first subsequent VoiceOver move returned text. “Gap” is the longest display callback interval ending in the first second. A callback can straddle the input.

| Run | Shows | Prefix | Descriptions | Tap done | Move done | Gap |
| --- | --- | --- | --- | --- | --- | --- |
| Idle | 50 | 3 | 358 | 529 | 1046 | 93 |
| Idle | 75 | 3 | 359 | 531 | 1043 | 101 |
| Idle | 100 | 6 | 377 | 96 | 603 | 94 |
| Small | 50 | 3 | 362 | 515 | 1033 | 102 |
| Small | 75 | 5 | 368 | 531 | 1044 | 97 |
| Small | 100 | 5 | 384 | 102 | 617 | 112 |
| Held | 50 | 6 | 408 | 579 | 1105 | 150 |
| Held | 75 | 5 | 376 | 546 | 1067 | 198 |
| Art | 50 | 2 | 499 | 587 | 1101 | 90 |
| Art | 75 | 4 | 402 | 546 | 1065 | 134 |
| Art | 100 | 8 | 418 | 138 | 653 | 150 |
| Forward | 50 | 4 | 361 | 530 | 1045 | 93 |

Before the app handler ran, double-tap requests took 517–641 ms to reach it in Idle and 528–617 ms in Small. Selecting the control with one tap could itself occupy XCTest for over five seconds. The independent screenshot and hierarchy check confirmed that the first added show occupies the former button location. The next button is below the viewport. Backward then forward returned shows 24 and 25, 49 and 50, then 74 and 75, using zero-based fixture numbering. Show 49 was named Preview paging show. These results do not establish that VoiceOver kept the paging button focused.

**Direction mattered.** In Forward, the test moved forward immediately after the double tap returned. There was no intervening hierarchy or speech query. The scroll bar at 41% came back in 515 ms, then again in 2,303 ms. Moving backward reached show 49 in 517 ms. The handler-to-prefix time was 4 ms. The app had already published its descriptions at 361 ms. It evaluated 100 row bodies, with 53 display ticks in the counter window. An earlier run with a query had the same forward result. The button moves to the end of the new prefix and explicitly requests focus, so a forward move may be passing the button. We could not establish the element focused at that instant. Art at 100 shows similarly reached the scroll bar twice, then show 99 on reversal. That was the final page.

- Idle had 53, 55 and 56 callback ticks in the roughly one-second counter windows. Small had 52, 52 and 54. Held had 44 and 47. The 50 forward calls between presses took a median 515 ms in Idle and 518 ms in Small. The slowest was 788 ms at show 45 in Idle. Held had 25 calls at 507–527 ms.
- Each expansion built the followed index twice. Each construction took 0.87–3.41 ms in Idle versus 0.08–0.28 ms in Small. These are warm measurements. The event record also includes slower initial index builds. Each idle expansion started 50 artwork tasks with nil artwork and zero image fetches. Art used distinct synthetic URLs with a local PNG response. Each page recorded 50 image requests from the view, including repeat calls. These counts do not establish cache misses or successful decodes. The tick counts were 51, 51 and 48. Its 50 intervening moves ranged from 508 to 520 ms.
- During Held, 299 refresh callbacks arrived before paging. The final one arrived while leaving the chart, 2.08 seconds after the second press. Three additional index passes and 225 row body evaluations occurred around completion, with two save notifications on the main thread and callback gaps up to 194 ms. This is one overlap, insufficient to assign the delay to a particular save, the scene transition or refresh.

## Switching from Settings back to Earshot

Control and ControlSmall started on Fixture show 0. The short returns reached the Fiction heading. On both longer returns, the chart hierarchy was queryable within 113 ms of active, yet three moves returned Settings content. The fourth move came **after a four-second pause in the test**. That pause makes the fourth completion an upper bound. The app may have been reachable sooner. The first app focus notification arrived about 1.4 seconds after active in both cases.

The following measurements use scene active as zero. “Away” is background entry to active, including the transition. “Request” is how long before active XCTest requested activation. “Tree” is the first positive hierarchy result. “Focus” is the first app focus notification observed. “Move” is the first numbered forward call returning Earshot content and “Result” is when that call completed. All times are milliseconds. XCTest returned from activation before the scene was active, so the immediate moves could begin during transition. Only Moving and Guarded deliberately issued the first move after active.

| Run | Away | Request | Tree | Focus | Move | Result | Destination |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Control | 728 | 464 | 633 | 162 | 1 | 582 | Fiction |
| Control | 11789 | 511 | 113 | 1435 | 4 | 5645 | Fiction |
| ControlSmall | 754 | 472 | 372 | 403 | 1 | 317 | Fiction |
| ControlSmall | 11764 | 490 | 109 | 1418 | 4 | 5652 | Fiction |
| ControlAuto | 759 | 473 | 369 | 394 | 1 | 329 | Fiction |
| ControlAuto | 11786 | 486 | 104 | 934 | 3 | 1377 | Fiction |
| Idle | 674 | 472 | 875 | 161 | 1 | 822 | Fixture show 76 |
| Idle | 11813 | 503 | 139 | 1291 | 3 | 1675 | Fiction |
| Small | 762 | 477 | 613 | 135 | 1 | 579 | Fixture show 69 |
| Small | 11751 | 491 | 110 | 1477 | 4 | 5663 | Fiction |
| Held | 631 | 1255 | 863 | 177 | 1 | 816 | Fixture show 51 |
| Art | 734 | 514 | 840 | 152 | 1 | 786 | All available results loaded |
| Art | 11838 | 511 | 129 | 1189 | none | none | unknown |
| Library | 3264 | 473 | 502 | 1561 | 2 | 5010 | Folders |
| Library | 11766 | 483 | 133 | 1532 | 2 | 4656 | Folders |
| LibrarySmall | 747 | 471 | 422 | 480 | 1 | 346 | Folders |
| LibrarySmall | 11725 | 490 | 158 | 691 | 3 | 1199 | Folders |
| Warm | 689 | 478 | 597 | 253 | 1 | 568 | Fiction |
| Compare | 772 | 475 | 602 | 235 | 1 | 573 | Fixture show 1 |
| Guarded | 745 | 471 | 752 | 295 | 1 | 720 | Fiction |
| Moving | 741 | 476 | 756 | 259 | 1 | 717 | Fiction |

- Short switches from show 75 returned show 76 in Idle but show 69 in Small. No guarantee of position restoration follows from finding a usable result. The first return call began 433–451 ms before active in the matched controls. This creates a race with the previous app in automation. A hardware flick after active still needs separate measurement.
- No category fetch, root activation, directory index pass, row body or description request occurred on either unexpanded return with automatic maintenance suppressed. Each active event requested the search index and two tab counts. The first 300-show Library run had two moves per return, with the second after the pause. It showed Settings on the first call both times. The Library-only synthetic feed pass finished 3,997 ms after active and its second pass was throttled. With five shows the first pass finished at 3,272 ms.
- Art switched away at the end of the chart. The first short-return move reached the final message. The next moves repeated the scroll bar at 100%. The long return yielded Settings, followed by the scroll bar. Its ownership could not be verified.
- ControlAuto ran five moves before the pause. The first chart heading was available before the three-second maintenance task on both returns. A later slowdown is plausible. Synthetic refresh began 3,186 and 3,328 ms after active. The first pass ended with 254 successes after leaving active. The second finished all 300. Counts from refresh start through 450 ms after maintenance ended were 71 and 65 directory index builds, 1,307 and 1,378 chart row evaluations, and 15,492 and 15,064 underlying Library row constructions. Callback gaps at least 100 ms numbered 15 and 7. Both runs started with synthetic responses, no new episodes and no chart change. The initial fixture lacked publication dates. Ordinary refresh can change those to the distant-past marker. The next experiment separates that initial write from repeat visits.

## Isolating the refresh cost

The follow-up set all 300 subscription publication dates to the same existing timestamp, with ten stored episodes per show. The synthetic fetcher returned a parsed feed with an empty episode list through the modified-response path. The separate regression test returns a known episode. An HTTP 304 takes a different path. Every comparison used the unexpanded chart, a short Settings visit and all 300 successful refreshes. Within each pair a launch argument gated just the equal-value write. Order was reversed for the second pair.

Times below are milliseconds from the scene becoming active. Duration runs from the refresh status start to return from foreground maintenance. Counts cover that interval plus 450 ms for trailing work. They include the followed-feed index builds, chart row body evaluations, Library row container constructions and number of display callback gaps at least 100 ms. Multiple evaluations may belong to the same visible element.

| Run | Skip equal | Start | End | Duration | Index builds | Chart rows | Library rows | Gaps | Max gap |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Warm | No | 3389 | 6459 | 3070 | 63 | 1403 | 14292 | 1 | 221 |
| Compare | Yes | 3431 | 4259 | 828 | 2 | 50 | 1392 | 3 | 127 |
| Guarded | Yes | 3458 | 4314 | 856 | 3 | 75 | 1328 | 1 | 198 |
| Moving | No | 3098 | 6199 | 3101 | 63 | 1475 | 12964 | 2 | 198 |

Warm and Compare left the chart idle during refresh. Moving and Guarded requested the first move 205 and 209 ms after active. Both reached Fiction in 511 ms and proceeded to show 15. Across 18 moves the median was about 513 ms in both. The slowest calls were 521 and 570 ms respectively. Seven calls overlapped refresh in Moving and two in Guarded. The reduction in repeated work reproduced. Neither maximum display gaps nor VoiceOver service latency consistently improved.

[FeedRefreshActor](../../Earshot/Features/Subscriptions/Data/FeedRefreshActor.swift) previously assigned the computed publication mark even when it equaled the stored date. SwiftData included that podcast among updated identifiers on save. The guard compares the optional stored value to the same computed result, so initial values, future-date correction and advances are still written. LocalStateStore still updates the local refresh timestamp on this path. Other reasons for podcast changes remain intact.

[The regression test](../../EarshotTests/FeedRefreshActorTests.swift) watches the target persistent identifier on save from an in-memory background refresh. Before the guard, the unchanged case failed, the only failure among 181 tests. The final test also checks that a newer episode advances the mark and produces an update.

With temporary probes removed, 181 targeted unit tests and 144 broader unit tests passed. The final combined rerun of all 325 also passed at the source in commit 571335c0. The three existing UI tests covered Discover and category order, expanding the chart then the preview and navigating back, and reachability of Podcast settings with VoiceOver during a held refresh. All three passed. The 14 completed instrumented scenarios above were separate observations. Passing UI assertions do not verify spoken latency.

## How to read the measurements

TestFlight 1.3.2 (346) was reported from source ba6ebf4c4019b1f75cbbe0dfc664a60b05d78326. HEAD matched before branching. This experiment ran a Debug build from that source on one new iPhone 17 Pro simulator with iOS 27.2 (24B8117) and Xcode 27.2 (27B52). It did not run the archived binary. Clock values are rounded milliseconds. These are individual observations, with no percentile claims.

Temporary probes used the screenshot harness's in-memory container, 5 or 300 synthetic shows with 10 episodes each, the 100-result Fiction fixture and a description provider returning two short sentences after 20 ms per request. The chart fixture bypasses the live Apple API. Separate category tests cover ranking and deduplication. No real feed, cloud account, device data, microphone, playback or physical lock was involved.

- XCTest opened the real screens and selected the button with VoiceOver on. One tap chose it. Double tap activated it. The app clock starts inside loadMore. In Idle, Small, Held and Art, current speech included the expected added and total counts on all 11 presses. The standard sequence began backward then forward. Forward and the last Art page began with two forward moves and one backward move. Subsequent forward calls traversed the page. The first focus notification can belong to any element. Only returned item text identifies a verified navigation destination.
- On switch tests, Settings was the other app. The runner waited one or twelve seconds there, activated Earshot, immediately requested a forward move, checked the chart navigation bar or Library button, then checked again after a four-second observation interval. Library made one move before the pause. ControlAuto, Art, Warm and Compare made five. Warm and Compare paused for ten seconds. Moving and Guarded waited 650 ms after the activation call returned, then made 18 consecutive moves with the hierarchy query after the first. Other cases made three moves before the pause. The last hierarchy check only establishes availability then. The feed completion and maintenance markers measure data timing separately. The first move can start before the active marker. An answer from Settings is not Earshot focus. The query was after that call, so its completion gives an upper bound. A returned utterance from [Apple's VoiceOver test service](https://developer.apple.com/documentation/xcuiautomation/xcuivoiceoverservice) includes automation overhead. There was no recording of sound onset or measurement of real fingers.
- Only the simulator ran the VoiceOver test service. Simulator activation does not reproduce a device waking. The standard harness suppresses automatic maintenance. For the automatic cases only, the temporary harness admitted the existing background and foreground scene paths after the first departure. It retained the three-second grace, cancellation, throttling, real repository, background actor and status monitor, injecting synthetic feeds. Cloud activation still exited at the screenshot-mode guard. OS wake scheduling and system search indexing stayed disabled. Manual refresh used the real toolbar with the existing first-feed 35-second hold. Pending does not mean 300 simultaneous transfers.
- CADisplayLink recorded callback intervals on main. Counts were flushed about every quarter second. A gap can span suspension, a system snapshot, an automation query or an adjustment to refresh rate. It cannot count dropped frames. A separate build overlapped portions of Control, Art and the second Library return. Profiling overlapped the final Idle page. Temporary logging, simulator scheduling and profiling add overhead. Repetition and a matching device trace are needed before inferring the phone's cause.

## Trace evidence and failed attempts

Time Profiler with the SwiftUI instrument attached to the dedicated simulator process. The Hangs track was usable. The SwiftUI track had no updates and the main call trees contained unknown image addresses. The verified matching arm64 debug dylib and dSYM both had UUID 566B629E-3763-3BE9-B88E-83FAEDB3590A. Instruments rejected the symbol bundle as irrelevant to the Library capture. Separate symbolized process samples every 5 ms helped identify work but cannot assign the entire duration of a specific hang to a function.

- In the 38.65-second Idle capture, the first two stalls began within 15 ms of entering background. They lasted 517.32 and 615.43 ms at 90.0% and 70.3% main CPU. The short switch requested return during the first one. The remaining 304.20 ms event at 80.0% followed the last assertion during VoiceOver teardown. The 33-second sample included SwiftUI AccessibilityViewGraph, list coordination and SubscriptionsView.rowContainer beneath the chart. These are sampled stacks, not invocation counts.
- In the 43.05-second Library capture, 756.60 and 476.30 ms at 87.0% and 83.3% also aligned with entering background. A separate Held sample included UIKit scene snapshot work and accessibility attribute requests. The held run had a 1,486 ms callback gap across background and reactivation, which cannot be treated as continuous main-thread execution.
- In Offscreen, a direct test lookup for the next button after 25 to 50 failed because it had moved offscreen. The 16.08-second trace recorded six busy intervals during the subsequent query and retry window, in chronological order 273.20, 313.09, 299.73, 275.04, 302.61 and 318.43 ms at 79.4–82.1% main CPU. No new row evaluations accompanied those retries. They are excluded from the paging comparison.
- In the vo run after an existence query, the first move reported the vertical scroll bar at 521 ms. All 35 subsequent attempts returned the same control in 2,299–2,435 ms each. A separate sample showed the main thread mostly waiting. This is a navigation boundary worth checking on hardware. The successful backward-then-forward route cannot validate a forward-only flick. Another setup run selected Discover without activating it. A pointer scroll attempt on the small fixture failed as unsupported. The measured sequences used normal touch scrolling to the first button and VoiceOver through the remaining rows.

## Where the work happens

### Expanding a chart

Library, Discover podcasts, Browse categories, Fiction, Top Fiction shows is the route with **Load 25 more results**. In [PodcastCategoriesView](../../Earshot/Features/Search/Presentation/PodcastCategoriesView.swift), the model requests up to 100 once and retains loaded state for the same category. [ApplePodcastCategoryService](../../Earshot/Features/Search/Data/ApplePodcastCategoryService.swift) checks the session cache, resolves ranked chart IDs through lookup, restores order, discards missing feeds and keeps the first canonical feed match. Paging changes a count on the main actor. It copies a longer prefix, posts the added and total counts and sets the existing focus flag for the button or final text.

[DirectoryPodcastResults](../../Earshot/Features/Search/Presentation/DirectoryPodcastResults.swift) observes followed podcasts and folders. It indexes every followed feed on the main actor and builds the description task key from the visible canonical feeds, VoiceOver status and spoken mode. Raw feed URL identifies the row. Each row exposes one button with title, author, optional following and description value, primary open, and stable Follow or Unfollow and conditional Read full description actions. The value modifier takes a different branch when speech appears. Stable feed IDs alone cannot prove focus retention or reuse of accessibility objects.

With VoiceOver and descriptions enabled, [the description actor](../../Earshot/Features/Search/Data/DirectoryPodcastDescriptionService.swift) resolves four feeds first and then the whole prefix. It deduplicates, caches successes and missing values, retries failures and runs at most two fetches per batch concurrently. The main actor merges both batches, preserving earlier values, and writes only changed dictionaries. Row speech uses SpokenDescriptionCache. The lookup counter measures calls inside ForEach. The row counter measures body evaluations by fixture feed ID. Neither counts accessibility objects. Artwork is hidden from VoiceOver. Its URL-keyed utility task checks the prior URL before calling ArtworkCache for data and downsampling. Counting task entries alone overstates downloads.

[Typed directory search](../../Earshot/Features/Search/Presentation/SearchView.swift) shares the renderer. Local search says “Show more podcasts, 25 loaded” and increases a limit before rerunning actor searches. Library itself has no such chart button. The preview pages 50 episodes and the followed episode list and Inbox show 100 more episodes. Those are separate routes.

### Returning to an existing scene

- [RootView](../../Earshot/App/RootView.swift) persists playback in background. SceneStorage remembers tab and selected podcast. Deferred tabs retain selection history. Window focus checks pending presentations and imports. The native player accessory depends on current title. The synthetic runs had no loaded title.
- [EarshotApp](../../Earshot/App/EarshotApp.swift) updates launch state and Watch lifecycle. Becoming active requests Watch queue and search index refresh. Tab badge observers coalesce requests, load counts on workers and publish on main. The icon badge observer refreshes too. DownloadManager requests pending journal replay. Search observes query, queue and cloud changes. Activation alone does not submit a search.
- Leaving active cancels the pending foreground request. Production background handling cancels automatic feed work, schedules another wake and requests a places write. The normal foreground task waits three seconds, retries eligible cloud projection, then checks the feed refresh throttle. The separate system search worker also coalesces for three seconds. FeedRefreshActor does feed processing off main and reports progress and checkpoints to main. Library reloads scalar fields after completion, subscription changes, cloud import or projection. It coalesces unplayed counts for 200 ms before worker queries. It holds a podcast snapshot, while Discover uses a live query. Saves and remote store changes request a search index refresh.

## Measurement record

[Event and outlier data](build-346-observations.csv) uses a separate clock per run, starting with the first recorded scene phase. It includes all recorded display callback intervals of at least 100 ms, including setup and teardown, and all extra forward moves over 600 ms during traversal. The detail field for each gap describes the end of the interval. A speech entry measures the whole service call. Names are abbreviated and Settings items grouped. Counter batches include row evaluations, result lookups, Library row construction when instrumented, artwork task starts and refresh callbacks. An RSS entry lists requested and pending counts. Individual Library index times of 10 ms or more include first access to the followed query. Smaller values are summarized above. Old and new count bodies before and after the last page boundary. The table includes the first focus notification per return. Tree and settled indicate the early and later hierarchy checks.

Idle, Held, Forward and Art use 300 subscriptions. Small uses five. Control and ControlSmall stay at 25 visible results, with 300 and five subscriptions respectively. ControlAuto adds automatic foreground refresh to Control. Library and LibrarySmall use automatic foreground refresh on the Library tab. Warm, Compare, Moving and Guarded are the refresh comparisons. Forward tests a direct forward move from 25. Offscreen, vo, Wheel and setup are partial attempts described above.

## Interpretation and device check

The phone report remains open. Do not change focus, announcements, action order, the foreground grace period or the refresh policy from these measurements. The previous [PERF-006 finding](AUDIT.md#perf-006-a-busy-stall-remains-unattributed-during-voiceover-navigation) was a 486.4 ms busy sample during a different per-show settings investigation. [Build 331 after unlock](RESULTS.md#historical-build-331-report-add-podcasts-after-unlock) concerned a folder’s Add Podcasts sheet. The reverse mini-player report is separate too. None is a baseline for these two interactions.

For an optional check on the already installed 346, allow about three minutes. Use the same chart with at least 75 results throughout. Fiction and Settings were test choices. The original report did not name a category or the other app. No reinstall, import, purchase, lock or recording is needed.

1. With playback stopped and no refresh in progress, open Library, Discover podcasts, Browse categories, then the top shows for a category. On the first show, switch to Settings for about a second, return and immediately flick right twice. Note the first words, whether focus moved and whether either gesture was lost. Repeat after about 12 seconds away.
2. Find Load 25 more results. Double-tap once. Separate the time to the count announcement from the next flick. Flick right twice. If the scroll bar repeats, flick left once and then right once. Note the two titles or any scroll bar, silence or repeated item. Repeat at 50. Then try a short app switch from the expanded chart.
3. If convenient, repeat just the first expansion while Refresh library is running. Note whether it ended during the pause, whether the mini-player was present, and whether the pause affected touch as well as speech. A time, category, page count and first spoken item are enough. No feed list or account details are needed.

For a later authorized trace, check OS support and matching binary UUIDs first. Use a supported profiling build with synthetic data, one 20-second capture per interaction. Include the five seconds before the gesture, main-thread samples, Hangs, SwiftUI dependencies, scene timestamps and first focused element. Align speech separately by consent. If the pause coincides with refresh after three seconds, compare podcast updates and repeated row construction against the guarded build. If it starts before active, inspect snapshot construction of the underlying Library. If it starts on a page action, compare the two row evaluation passes and the speech-value transition. If the app remains responsive but navigation lands on the scroll bar or previous app, isolate focus routing before proposing any semantics change.
