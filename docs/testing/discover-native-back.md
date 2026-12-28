# Discover native Back investigation after 371

The physical 371 report distinguishes two inputs. Scrub returns to the podcast. Activating the top-left Back button leaves focus at the top. A physical retest is still needed. No device was installed or accessed during this investigation.

## Controlled observations

In a Debug build of d33c6914 with NavigationPreview.xcconfig on iOS 27.2, the focused accessibility object labeled Arts on the detail screen was still focused after the native pop, now labeled Browse categories. The original show row remained alive. With no intervening swipe, one trace showed the row receiving focus 68 ms after the SwiftUI request. On this simulator the persistent phone failure did not reproduce on the unchanged app. Both the baseline and candidate passed the ordinary return matrix.

The candidate uses one targeted layout change if the same focused button changes label across the pop and the original row survives. It validates the result ID and feed URL before either path. The weak references fall back to the original SwiftUI mechanism when unavailable. A temporary probe confirmed the direct branch ran for show 16. There is no timer, additional announcement or replacement Back button.

## Simulator checks

Run EarshotUITests/EarshotUITests with the following selections on iOS 27 with parallel testing disabled. The offline launch fixture opens Library, Discover podcasts, Browse categories, Arts or Fiction, then Top shows. Rows 16 and 22 are previews. Row 18 is followed. The tests check scroll position before flicking.

- testLibraryCategoryVoiceOverReturn checks six native Back returns.
- testLibraryCategoryLateDescriptionReturn checks six with deferred chart descriptions and VoiceOver enabled before launch.
- testLibraryCategoryKeyboardBackReturn checks six using Command–[ without moving focus to Back. Keyboard navigation is a control, not a scrub gesture. An initial run stayed on the detail heading. The rerun explicitly verified detail closed and passed.
- testLibraryCategoryScrollOnReturn exercises ordinary touch with VoiceOver off.

The native cases select the left portion of the system Back button, check its speech and double-tap at the same point. An off-button XCTest double-tap activated the control at its coordinates, so it was discarded. XCTest voice output and focus moves do not prove physical touch behavior. The tests require a returned button instead of accepting the detail heading with the same name. Arts checks left and then right. Fiction starts with right.

## Open rapid-flick failure

To reproduce the additional stress case, in a disposable copy of checkCategoryReturn call vo.moveForward() immediately after the CHART immediate sample, before any hierarchy query or wait for row speech. For Arts show 16 require Fixture show 17. Check scroll position separately before ordinary flicks because moving to another row can scroll the list.

With immediate and delayed descriptions, the fast move returned Arts Heading on both 371 and the candidate while currentSpeech still reported Arts Back button. A separate control with a plain NavigationLink and text-only destination also went to the heading. No attempt is made to intercept gestures or override a subsequent user focus choice. The fast failure remains unresolved and is separate from the ordinary returns. Passing the ordinary tests or CI alone does not establish that the physical problem is fixed.

## Device acceptance still needed

On the same phone and VoiceOver configuration, open a later podcast in two different categories, including a followed show and a preview. Activate native Back. Check the first spoken control without moving, then verify the adjacent shows in both directions. Repeat with an immediate flick and with two-finger scrub. Check that delayed descriptions leave focus and scroll position intact. No release is authorized by this record.
