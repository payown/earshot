# Earshot rendered text and scroll-boundary checks

The local candidate is `f679a2994c` on `codex/ax-next`, following `6d837230`. Xcode 27.2 (27B52) ran Debug 1.3.2 (351) against synthetic English data on two new iPhone 17 simulators with iOS 27.2. No distribution build was created. The 526 tracked files compared under the iOS app, tests and Xcode project matched the committed source in the final scratch build. No live purchase or physical device was involved.

**39 of 40 observations remain in the full audit.** The Earshot Plus heading cleared. The remaining 20 possible clipping reports, 12 scaling reports, four contrast failures and three near misses all match earlier reports. No findings were suppressed. The audits returned a failure for six of seven screens in each appearance, with Player passing in both.

| Screen | Prior light | Final light | Prior dark | Final dark |
| --- | ---: | ---: | ---: | ---: |
| Inbox | 1 | 1 | 2 | 2 |
| Queue | 1 | 1 | 1 | 1 |
| Downloads | 1 | 1 | 2 | 2 |
| Library | 1 | 1 | 1 | 1 |
| Episode list | 9 | 9 | 7 | 7 |
| Settings | 8 | 7 | 6 | 6 |
| Player | 0 | 0 | 0 | 0 |
| Total | 21 | 20 | 19 | 19 |

The [previous 42-item comparison](351-accessibility-follow-up.md) and [original 147-item record](351-accessibility-occurrences.md) remain unchanged. The ledger below carries all 40 outstanding observations forward, including repeats across appearances. A report can persist even when we cannot reproduce the visible defect at the sampled settings.

## Heading

Only the foreground of the Earshot Plus section heading changed in Settings. The header now uses the same primary text color as the other high-contrast headings. The test looks up the heading separately, checks that it sits above the button and opens and closes the same upgrade sheet. The button, text, purchase and restore actions, prices and entitlements were untouched.

| Sample | Before light | Final light | Before dark | Final dark |
| --- | ---: | ---: | ---: | ---: |
| Earshot Plus heading | 3.29 | 18.82 | 6.36 | 21.00 |
| Upgrade to Earshot Plus | 21.00 | 21.00 | 17.01 | 17.01 |
| Library and sync fully visible | 18.82 | 18.82 | 21.00 | 21.00 |

Ratios are relative to 1. The heading remained at x 16, y 116, width 370, height 40.3 points. The upgrade control remained at x 16, y 156.3, width 370, height 52. Screenshots were sampled inside the labels using the dominant background and strongest solid foreground with more than 80 pixels, then sRGB relative luminance. Edge antialiasing, moving material and other device settings can change perceived contrast.

## Labels

We captured the screen and XCUI hierarchy together at XXXL, Accessibility M and Accessibility XXXL. In both appearances all seven named labels rendered in full at the positions inspected. We inspected the actual words as well as checking control reachability. The table records the inner text frames in points, including the list section header for the count. The earlier report measured the outer buttons.

| Visible text | XXXL | Accessibility M | Accessibility XXXL |
| --- | ---: | ---: | ---: |
| Personal Audio | 27.7 | 33.7 | 125.3 |
| Sort oldest to newest | 28.0 | 33.7 | 125.3 |
| Play in this order | 27.7 | 33.7 | 125.3 |
| 5 unplayed episodes | 47.7 | 53.7 | 145.3 |
| Apple Watch Downloads | 30.3 | 67.7 | 187.3 |
| Apple Watch Playback | 30.3 | 67.7 | 187.3 |
| History & Stats | 29.3 | 33.7 | 125.3 |

The partial scaling and possible clipping warnings disagree with these samples. They are possible false positives in these specific states. XCTest does not identify its internal size or expose a measurement proving why a specific label failed. The reports remain open for other sizes, compact widths and localized text. The measured labels already use scalable styles and can wrap. No replacement controls were warranted.

## Title

The standard inline bar abbreviates Technically Working at default size and can omit its visible text at larger sizes. The full show name already appears on the content heading. That same heading now explicitly allows unlimited lines and reserves its full vertical height. It keeps its heading trait and Mark All as Played action. The test looks for one hittable full title **below** the navigation bar and saves the screenshot. It does not count the navigation bar identifier as visible text.

The content title was already readable for this fixture before the change. It measures 27.7, 33.7 and 125.3 points high at the three settings. At maximum it wraps to two full lines. The new constraints guard against inherited clipping. They cannot make the inline title persist when the content is scrolled away. The native title finding stays open. A duplicate always-visible heading could add a focus stop or displace the four actions.

## Search

The system search fields grew from 58 to 68 to 124 points high. The actual prompts Search queue, Search inbox and Search downloads were all readable without ellipses at the three sizes in both appearances. The longer Downloads prompt uses smaller glyphs at maximum. A larger field alone would have missed that. We did not reproduce clipping here. The platform warnings remain in the ledger.

Prompt contrast is a separate concern. Sampling inside x 92–280 across the center half of each search field excludes the magnifier. Queue measured about 2.91–2.93 to 1 in light and 3.15 to 1 in dark. Inbox and Downloads measured 3.24 to 1 in light and 5.93 to 1 in dark. The native dark near misses on Inbox and Downloads do not agree with these samples. Conversely, Queue deserves review even though XCTest did not flag its contrast. Earlier prompt tint experiments had no effect, and forcing the same drawer mode lowered dark contrast. No system search control was replaced. Retest active text, placeholder and cancel behavior on a narrow phone under default and increased contrast.

## Boundary

The scratch probe used the same synthetic states and scroll delta in both appearances. All contrast callbacks returned false. The two diagnostic tests failed as expected. The totals below are occurrences at rest and after scrolling, including any newly covered controls. They do not add to the seven-screen audit totals.

| Treatment | Episode light | Episode dark | Settings light | Settings dark |
| --- | --- | --- | --- | --- |
| System layout | 3 then 7 | 1 then 5 | 1 then 4 | 0 then 3 |
| 16-point clear bottom safe-area inset | 3 then 7 | 1 then 5 | 1 then 4 | 0 then 3 |
| 24-point bottom scroll content margin | 3 then 7 | 1 then 5 | 1 then 4 | 0 then 3 |
| One point of outer bottom padding | 4 then 2 | 3 then 2 | 0 then 2 | 0 then 3 |

Episode 170 starts at y 800 with its time and download labels below, behind the floating tab bar. Library and sync starts at y 861.7. After a controlled drag the title moves to about y 513 and the Settings heading to y 574.3. Those fully visible labels no longer trigger contrast findings. The new reports follow the top and bottom overlays to other words, including the show description, episode dates, playback and data links. The diagnostic records retain all their names and frames. Padding cut off content at the safe-area boundary and introduced another date warning. Neither the inset nor the margin resolved the overlap. No experimental treatment was kept. Moving a report by hiding content would not verify a fix.

## Test evidence

The comparison uses 39 paired screenshots and hierarchies per appearance on each revision. Across the 66 measured frames per revision, the text and search controls retained the same widths and heights. The final light audit identified episode 170’s title, Not downloaded and 23 min left · 50 min total, in that order. Its fourth hard failure identified Library and sync. The dark episode report remained anonymous in the full audit. The contrast-only repeat at the same position identified Not downloaded. All 88 contrast callbacks across 32 experimental states are retained separately in edges.json, including the findings on unrelated words at the scroll boundaries.

All 69 final non-audit test executions passed with no skips. They include ten rendering and upgrade checks across both appearances, 53 local product and paywall checks, search entry at maximum size in both appearances, Settings navigation, Library duration speech, toolbar actions and simulator VoiceOver order during held refresh. Repeated cases across appearances are counted as executions. The seven-screen audits and intentionally failing boundary probes are separate. The simulator reached Podcast settings during refresh. This provides no evidence about reverse navigation using the physical Headings rotor.

## Reproduction and remaining checks

Run these groups separately. The rendering group saves screenshot and hierarchy pairs. Use the audit failures to locate residuals without confusing them with an interaction regression.

```sh
for appearance in light dark
do
    python3 scripts/accessibility/run.py rendering --appearance "$appearance"
    python3 scripts/accessibility/run.py screens --case testUpgradeContrastControl --appearance "$appearance"
    python3 scripts/accessibility/run.py audit --appearance "$appearance"
done
```

On a compact iPhone, reverse the actual Headings rotor through both Disney headings during refresh. Confirm the title action and toolbar focus order, then scroll the affected episode and Settings labels under the bars and back. Check whether VoiceOver ever leaves a focused control covered. Try long show names and the search fields with a hardware keyboard. The simulator cannot establish physical rotor behavior, speech interruption timing or braille output.

## All 40 prior reports

Each line gives the earlier evidence ID, reported type, control, result and matching final ID. Each ID encodes appearance, screen and report order. Use the corresponding testAudit screen in the result bundle. Original anonymous light episode reports are still grouped because the earlier result lacks a reliable order. The three current IDs are counted only once each.

- **lightChecked-Downloads-01** — Text clipped · Search downloads. Still reported. See [Search](#search). lightBounded-Downloads-01.
- **lightChecked-EpisodeList-01** — Dynamic Type font sizes are partially unsupported · Sort oldest to newest. Still reported. See [Labels](#labels). lightBounded-EpisodeList-03.
- **lightChecked-EpisodeList-02** — Dynamic Type font sizes are partially unsupported · 5 unplayed episodes. Still reported. See [Labels](#labels). lightBounded-EpisodeList-01.
- **lightChecked-EpisodeList-03** — Dynamic Type font sizes are partially unsupported · Play in this order. Still reported. See [Labels](#labels). lightBounded-EpisodeList-02.
- **lightChecked-EpisodeList-04** — Text clipped · Sort oldest to newest. Still reported. See [Labels](#labels). lightBounded-EpisodeList-06.
- **lightChecked-EpisodeList-05** — Text clipped · Technically Working. Still reported. See [Title](#title). lightBounded-EpisodeList-04.
- **lightChecked-EpisodeList-06** — Text clipped · Play in this order. Still reported. See [Labels](#labels). lightBounded-EpisodeList-05.
- **lightChecked-EpisodeList-07** — Contrast failed · Episode 170, title / download / time group. Still reported. See [Boundary](#boundary). lightBounded-EpisodeList-07, lightBounded-EpisodeList-08, lightBounded-EpisodeList-09.
- **lightChecked-EpisodeList-08** — Contrast failed · Episode 170, title / download / time group. Still reported. See [Boundary](#boundary). lightBounded-EpisodeList-07, lightBounded-EpisodeList-08, lightBounded-EpisodeList-09.
- **lightChecked-EpisodeList-09** — Contrast failed · Episode 170, title / download / time group. Still reported. See [Boundary](#boundary). lightBounded-EpisodeList-07, lightBounded-EpisodeList-08, lightBounded-EpisodeList-09.
- **lightChecked-Inbox-01** — Text clipped · Search inbox. Still reported. See [Search](#search). lightBounded-Inbox-01.
- **lightChecked-Library-01** — Text clipped · Personal Audio. Still reported. See [Labels](#labels). lightBounded-Library-01.
- **lightChecked-Queue-01** — Text clipped · Search queue. Still reported. See [Search](#search). lightBounded-Queue-01.
- **lightChecked-Settings-01** — Contrast nearly passed · Earshot Plus heading. Verified fixed. See [Heading](#heading). No matching final report.
- **lightChecked-Settings-02** — Contrast failed · Library and sync. Still reported. See [Boundary](#boundary). lightBounded-Settings-07.
- **lightChecked-Settings-03** — Dynamic Type font sizes are partially unsupported · Apple Watch Playback. Still reported. See [Labels](#labels). lightBounded-Settings-02.
- **lightChecked-Settings-04** — Dynamic Type font sizes are partially unsupported · History & Stats. Still reported. See [Labels](#labels). lightBounded-Settings-01.
- **lightChecked-Settings-05** — Dynamic Type font sizes are partially unsupported · Apple Watch Downloads. Still reported. See [Labels](#labels). lightBounded-Settings-03.
- **lightChecked-Settings-06** — Text clipped · Apple Watch Playback. Still reported. See [Labels](#labels). lightBounded-Settings-06.
- **lightChecked-Settings-07** — Text clipped · Apple Watch Downloads. Still reported. See [Labels](#labels). lightBounded-Settings-05.
- **lightChecked-Settings-08** — Text clipped · History & Stats. Still reported. See [Labels](#labels). lightBounded-Settings-04.
- **darkChecked-Downloads-01** — Contrast nearly passed · Search downloads. Still reported. See [Search](#search). darkBounded-Downloads-01.
- **darkChecked-Downloads-02** — Text clipped · Search downloads. Still reported. See [Search](#search). darkBounded-Downloads-02.
- **darkChecked-EpisodeList-01** — Dynamic Type font sizes are partially unsupported · 5 unplayed episodes. Still reported. See [Labels](#labels). darkBounded-EpisodeList-02.
- **darkChecked-EpisodeList-02** — Dynamic Type font sizes are partially unsupported · Play in this order. Still reported. See [Labels](#labels). darkBounded-EpisodeList-03.
- **darkChecked-EpisodeList-03** — Dynamic Type font sizes are partially unsupported · Sort oldest to newest. Still reported. See [Labels](#labels). darkBounded-EpisodeList-01.
- **darkChecked-EpisodeList-04** — Text clipped · Play in this order. Still reported. See [Labels](#labels). darkBounded-EpisodeList-04.
- **darkChecked-EpisodeList-05** — Text clipped · Sort oldest to newest. Still reported. See [Labels](#labels). darkBounded-EpisodeList-05.
- **darkChecked-EpisodeList-06** — Text clipped · Technically Working. Still reported. See [Title](#title). darkBounded-EpisodeList-06.
- **darkChecked-EpisodeList-07** — Contrast nearly passed · Episode 170, Not downloaded. Still reported. See [Boundary](#boundary). darkBounded-EpisodeList-07.
- **darkChecked-Inbox-01** — Contrast nearly passed · Search inbox. Still reported. See [Search](#search). darkBounded-Inbox-01.
- **darkChecked-Inbox-02** — Text clipped · Search inbox. Still reported. See [Search](#search). darkBounded-Inbox-02.
- **darkChecked-Library-01** — Text clipped · Personal Audio. Still reported. See [Labels](#labels). darkBounded-Library-01.
- **darkChecked-Queue-01** — Text clipped · Search queue. Still reported. See [Search](#search). darkBounded-Queue-01.
- **darkChecked-Settings-01** — Dynamic Type font sizes are partially unsupported · Apple Watch Playback. Still reported. See [Labels](#labels). darkBounded-Settings-02.
- **darkChecked-Settings-02** — Dynamic Type font sizes are partially unsupported · History & Stats. Still reported. See [Labels](#labels). darkBounded-Settings-01.
- **darkChecked-Settings-03** — Dynamic Type font sizes are partially unsupported · Apple Watch Downloads. Still reported. See [Labels](#labels). darkBounded-Settings-03.
- **darkChecked-Settings-04** — Text clipped · Apple Watch Playback. Still reported. See [Labels](#labels). darkBounded-Settings-06.
- **darkChecked-Settings-05** — Text clipped · Apple Watch Downloads. Still reported. See [Labels](#labels). darkBounded-Settings-04.
- **darkChecked-Settings-06** — Text clipped · History & Stats. Still reported. See [Labels](#labels). darkBounded-Settings-05.
