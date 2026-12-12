# Discover chart entry with VoiceOver, build 346

**Keep native tab navigation.** The first tab can follow the loading row while there are no shows. None of the observed events distinguishes a person looking for shows from someone deliberately flicking to the tabs. This review adds a cancellation test and makes no application change.

## What the phone established

One authorized, synthetic, optimized Fiction pass recorded Loading at +152 ms, the first tab at +566 ms and further tab events before results at +3,649 ms. The first evaluation of 25 rows followed at +3,650 ms, the count request at +3,677 ms and first-show focus at +3,809 ms. Times start at the chart load. The only main timer interval at least 100 ms during chart entry and traversal lasted 126 ms and ended at +3,731 ms. The 223 ms session maximum was during startup. The two fake directory replies were deliberately delayed.

Michael reported reaching the bottom bar, touching mid-screen and flicking again. He did not experience the earlier sluggishness during this pass. The trace has no gesture or speech timestamps. It cannot say what triggered the first-show event, whether a flick was delayed, or what caused the original stall. The measurements do not evaluate refresh, loading another page or foreground return.

## Where focus can move

1. Open Library → Discover podcasts → Browse categories → Fiction → Top Fiction shows. Health & Fitness uses the same [category link and result list](../../Earshot/Features/Search/Presentation/PodcastCategoriesView.swift). The loading section combines its progress indicator and text into one element. In the observed fixture the first forward move from there reached Inbox. Tab focus alone does not select a tab or leave the chart.
2. The view task awaits [ranked IDs and lookup](../../Earshot/Features/Search/Data/ApplePodcastCategoryService.swift) on a miss. The session cache is keyed by category, region and limit. After awaiting, the model checks cancellation before publishing. Returning to an already loaded model for the same category keeps its rows.
3. The loading section is replaced by Top shows, the first 25 [directory rows](../../Earshot/Features/Search/Presentation/DirectoryPodcastResults.swift) and the next-page button when available. The count goes through [Announcer](../../Earshot/Core/Accessibility/Announcer.swift) as a queued announcement. There is no focus assignment on completion. The chart writes its focus binding only when someone activates the paging button. That binding follows the button or final message.
4. The root requests Library or Inbox entry focus on tab selection. We found no chart-completion callback selecting a tab. In the single-forward simulator trials the first backward move from Inbox after loading reached the paging button and the next reached show 25. This is a route to the bottom without an automatic jump to a later show.

## Simulator checks

These are saved synthetic observations rechecked in this review. The optimized diagnostic used build 346 source at `ba6ebf4c`, an in-memory 300-show library, Xcode 27.2 and an iPhone 17 Pro simulator on iOS 27.2. No UI app or runner was installed for this review.

| Fiction, optimized | Loading | Tab events before results | Results | Next observed focus after results |
| --- | --- | --- | --- | --- |
| Three forward, pause five seconds, one backward | 205 | 659, 1111, 1634 | 3631 | Tab at 7176 |
| Four forward, explore first show by touch | 166 | 605, 1065, 1586, 2100 | 3597 | First show at 4244 |

All times are milliseconds from load. For each visit, take the last named focus notification from load up to but excluding result publication. Leave the state unknown if there was none. Both optimized visits had a tab as the last observed element. Among 17 earlier Debug visits on the separate performance branch, seven ended it on a tab, three on Loading and seven had no such notification. The latter seven comprised two immediate responses and five cached reopens. An early flick on one cached reopen coincided with outgoing focus and repeated heading responses. A cache hit does not guarantee smooth traversal. In the three hands-off slow cases the first show gained focus 1,402 ms after replacement in Fiction and 1,256 and 1,315 ms after replacement in Health & Fitness.

| Proposed completion behavior | Consequence for those observations |
| --- | --- |
| Always request the first show | Conflicts with all nine tab observations if the user meant to stay there. Also intervenes on fast transitions without a known focus target. |
| Request it only if Loading still has focus | Does nothing in all nine tab cases. The three hands-off cases already reached the first show. |
| Redirect after a pause on a tab | A deliberate pause produces the same events. A queued redirect could also outlive the screen. |

This comparison evaluates the rules against recorded inputs. It is not a new VoiceOver run or evidence of a speedup. Hiding tabs, inserting inert stops or trapping forward navigation would change accessibility behavior.

## Cancellation regression

[ApplePodcastCategoryTests](../../EarshotTests/ApplePodcastCategoryTests.swift) cancels a view-equivalent task as each category's valid cached response returns, checks that the departing model does not publish and verifies an independent reopen with no request. This exercises the model once the task is cancelled. It cannot establish when SwiftUI cancels a task on Back or a tab switch.

We ran the category, directory description, iTunes search and HTTP retry suites twice with the same arm64 simulator build. The Release app objects used Swift 6, `-O`, testability and scheme coverage. The tests used `-O` with the command-line XCTest runner on an isolated iOS 27.2 simulator. No app entry point ran. Use the same four suites and injected fixtures to repeat the comparison.

| Configuration | Both runs |
| --- | --- |
| Original build 346 tests and model | 54 passed |
| New test, temporary model copy without the post-fetch cancellation guard | Two assertions failed in the new test, one for each category |
| New test, original build 346 model | 55 passed |

The negative control only measures whether the test detects late publication. The passing comparison adds coverage without changing focus behavior.

## Next decision

Keep the original stall open. If a future change is approved, compare a hands-off slow open with one deliberate forward move to Inbox, then a pause through replacement, in both categories. Check Back before completion, selecting another tab, cached reopen, and 25 → 50 → 75 separately. Keep the selected tab and Back destination undisturbed. Check paging focus and actions independently. A spontaneous departure without navigation or a repeatable delay while the chart still owns focus would justify a different investigation. No further phone pass is requested here.
