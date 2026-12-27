# Previous Heading skips in a standalone SwiftUI List

This simulator-only XcodeGen project has no Earshot dependencies. Compare [the matched Earshot experiment](../../docs/testing/refresh-and-queue-366.md#1725-same-iphone-same-25-step-route). The app uses 36 stable, numbered value types, native Section headers, 835 inert episode buttons and an independent Queue toolbar heading. No persistence, networking, refresh, selection binding, focus assignment or custom rotor.

## Repeat on a disposable iPhone 17 Pro simulator

Use Xcode 27.2 (27B52), XcodeGen 2.46.0, iOS 27.2, portrait and default text size. Set SIM to its booted simulator ID. Run from this folder in a temporary copy. The tests temporarily enable simulator VoiceOver and restore its original state. They intentionally fail at the first wrong label and are outside Earshot's schemes.

```sh
xcodegen generate
xcodebuild test -project SectionProbe.xcodeproj -scheme SectionProbe -destination "id=$SIM" -parallel-testing-enabled NO ONLY_ACTIVE_ARCH=YES -only-testing:SectionProbeUI/Rotor/testShort -only-testing:SectionProbeUI/Rotor/testLong
```

Omit both filters for all variants. Check START for the ordinary move to Opening 1 and back, SELECT for Headings, then STEP for each response. From Podcast 01, move forward four headings, wait one second, verify 05, then reverse through 04, 03, 02, 01. Use Control-Option-Command-Right to select and Control-Option-Down or Up to move. The swipe variant uses rotation and downward or upward swipes. No post-jump recovery is counted.

## December 26 simulator evidence

[Command data](evidence.csv) joins driver timestamps to the probe's Documents/synthetic.log using system uptime. Each row includes the service text, command duration, first UIKit focus matching the returned label, previous target frame when active, list bounds, last scroll offset, focus events and target frames in points with milliseconds from command start. Active sets come from SwiftUI appearance (+) and disappearance (−) callbacks. These are proxies for realization. They cannot show the private accessibility cache or every transient scroll. Service text and driver time cannot establish audible timing.

The default list matched Earshot at 402 × 874 points, search Y 116–160, list 170–791, first heading center 190.2 and 87-point rows. Groups 01–07 have 24 episodes, the rest 23. The short control gives 01–31 one episode each and puts the balance in 32–36. It passed all eight moves. The long control failed on the first Up with keys and swipes. In both, only 05 was active at reversal. The app laid out 04 at Y 139.7–160.0 twice, then focus ended on the toolbar. The last offset stayed 7,919.7.

All 25 forward moves to 26 succeeded. One Up triggered two passes through headers 25 down to 01 and back to 26, 52 appearances and 52 disappearances, as in Earshot. Header 25 appeared at +299 and +1,052 ms. UIKit reported 26 at +1,017 and Queue at +1,725 ms. Focus on the separate toolbar heading does not establish a list reset.

Removing search moved the list start to 116 and the previous header to 85.7–106.0. The jump persisted. Automatic search, zero section spacing and a 60-point header also failed. Plain style reached 04 then skipped to 02. None is a safe correction.

### Isolating geometry from count

At 87 points per row, 8 or 16 episodes in 04 allowed 05 → 04 → 03, then skipped 02. With 20 or 24 the first Up failed. The excess rows went to 36. At the same 1,392 points, 16 × 87 and 24 × 58 both retained 04 above the viewport and passed two reverse steps. At 2,088 points, 24 × 87 and 8 × 261 both lost 04 and failed the first Up at offset 7,919.7. The same episode count can pass or fail the first step when only height changes.

Keeping 04 fixed at 24 × 87 and changing 05 to 1, 8, 12 or 16 still skipped 04. Coming back from 06 and pausing a second at 05 also failed with 1 or 16, even with both 05 and 06 active. The successful 04 → 03 above required a fresh 03. Its first frame also ended ten points above the list, then moved to Y 220–240.3. An offscreen target or the number of active headers alone cannot explain the jump.

The four batches cover 28 test invocations as controls were added. All three short cases passed. The other 25 failed strict navigation assertions. The verified reproduction isolates a layout-sensitive native SwiftUI List and VoiceOver interaction independent of Earshot code on iOS 27.2 (24B8117). Internal system cause and physical iOS 27.3 behavior remain open. The sample is isolated from the app. Remove this directory to roll it back.
