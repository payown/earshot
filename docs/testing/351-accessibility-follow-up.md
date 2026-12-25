# Earshot accessibility verification after build 351

Local source and tests at `1d4f457758` on `codex/ax-next`. Both simulators ran iOS 27.2 on iPhone 17 with Xcode 27.2, synthetic fixtures and the same Debug 1.3.2 (351) version overrides. No new distribution number, upload, phone install or live purchase.

**40 warnings remain.** Two of the prior 42 cleared with matching color and interaction evidence. The remaining 40 consist of 20 possible clipping reports, 12 partial scaling reports, four contrast failures and four near misses. These are individual occurrences across appearances, not 40 independent defects. No new unmatched findings appeared in the seven initial screen states.

| Screen | 351 light | f58dba11 light | 1d4f4577 light | 351 dark | f58dba11 dark | 1d4f4577 dark |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Inbox | 18 | 1 | 1 | 7 | 2 | 2 |
| Queue | 18 | 1 | 1 | 8 | 1 | 1 |
| Library | 2 | 1 | 1 | 2 | 1 | 1 |
| Episode list | 15 | 9 | 9 | 7 | 7 | 7 |
| Downloads | 2 | 1 | 1 | 3 | 2 | 2 |
| Player | 5 | 1 | 0 | 3 | 0 | 0 |
| Settings | 12 | 9 | 8 | 7 | 6 | 6 |
| Total | 72 | 23 | 21 | 37 | 19 | 19 |

The 351 columns count each screen once per appearance. The [original ledger](351-accessibility-occurrences.md) retains the 38 repeated observations as well. The [earlier candidate report](351-accessibility-candidate.md) covers the changes through f58dba11, Discover indexing, nested Back, benchmark conditions and earlier test limitations.

## Speech and interaction

For the same known unplayed episode 166, the simulator VoiceOver service spoke 46 minutes on the Library show list, in Queue and in the detail sheet. The detail duration is a separate stop from Play. Three new tests independently open played, unknown and duration-disabled examples, check that the duration element is absent, obtain title speech and move through Play to Show notes. All three omit duration. The first passive speech attempt timed out on setup. Explicit title focus made the start observable. No timeout counts as a negative assertion.

The service reached both identically titled Disney headings in both directions with sequential moves. This does not exercise the Headings rotor or establish the cause of the tester’s report. No navigation changes were made on that basis.

## Test results by source revision

- At `713bb161`, 320 regression tests passed (289 unit, 12 simulator speech and 19 workflow cases), as did 10 screen checks and two supplemental diagnostic checks. These included Queue and downloaded audio removal confirmations, Feed Repair, OPML, delayed download failure, held refresh, search, selection and the player. The diagnostic captures led to the additional row fix.
- At `1d4f4577`, all 304 final regression tests passed, covering 289 unit tests, 12 speech tests and three affected journeys covering one Inbox stop per episode, placement in Library search results and selection versus Play. All five additional screen checks passed with no skips, exercising the episode badge layout, list sizing, Play targets, Inbox and player. The unit selection includes 30 PaywallLogic, three PaywallViewModel, 11 EarshotPlusProduct and nine ProductCatalogService cases. The purchase checks use local configuration.
- Each final appearance run includes seven screen audits and a separate open and close test for the upgrade sheet. The Player audit and upgrade interaction passed in each. Six other audits failed in each appearance. The findings are all recorded below. Repeats are separate from regression counts.
- The regression copy differed from the candidate only in the test runner’s synthetic ScreenshotFixtures.swift. The separate screen and audit copies matched the committed app and UI tests. The earlier Discover route benchmark and nested navigation evidence remain attached to the earlier source revision. This pass did not time live network activity or repeat the entire Discover suite.

## How the controls were identified

For every final audit the UI test now saves a hierarchy before requesting contrast, hit region, sufficient element description, element detection, Dynamic Type, clipping and traits. Its issue handler returns false for every finding. No waivers or exclusions. The retained results include failures. The two audit runs use the committed app source without the expanded speech fixtures.

The Inspector application could not provide a window on this host (cgWindowNotFound, -10005). No host permissions changed. Instead, a disposable diagnostic copy logged UIKit and SwiftUI accessibility frames, the visible hierarchy, the element description during contrast callbacks and screenshots. Repeating at the same scroll positions, then moving the affected labels into view and varying one style at a time, located the seven previously anonymous reports. These are inferred matches from repeat observations. A diagnostic contrast-only handler returned true to collect comparisons. Its callbacks are retained separately and **none of those runs counts as a pass**. No instrumentation or diagnostic handling is in the shipping app.

Contrast estimates below use sRGB relative luminance, sampling the dominant background and solid foreground in the same part of the text. They do not describe antialiased edges, transparency while scrolling or every display setting. Frames are in points.

### Upgrade

The button at x 16, y 156.3 is distinct from its section heading. Only the foreground of the upgrade text changed in the protected area. The light sample went from blue on white (3.52 to 1) to black on white (21 to 1). The dark sample went from blue on dark gray (5.26 to 1) to white on dark gray (17.01 to 1). The test checks the named enabled button, opens Earshot Plus, closes it and checks the button again. No offer was selected. The action, wording, hint, prices, purchase and restore paths, analytics and entitlements are unchanged.

### Protected heading

The separate Earshot Plus heading at x 16, y 116 measured 3.29 to 1 in light and 6.36 to 1 in dark. The approved color change covers the upgrade button alone. Seek separate approval for changing just this heading’s foreground, then repeat the two Settings audits and sheet test.

### Chapter

The player warning matched the chapter name at x 72, y 732.7. Changing speed styling alone did not remove it. Using primary text for the chapter title and list symbol raised the light title contrast from 3.44 to 1 to 21 to 1. The test verifies the value of the Chapter group matches the name of its child button, opens Chapters, dismisses it and returns to the mini player. The initial test mistakenly queried Chapter as the button. The corrected query follows the recorded hierarchy.

### Sync heading

The Library and sync heading starts at y 861.7 under the floating tab bar. When scrolled to y 574.3, the unobscured heading measured 3.29 to 1 before and 18.82 to 1 with primary text. The visible label improved. The at-rest overlap still needs investigation alongside the covered episode row.

### Covered row

In the light repeat, episode 170’s title starts at y 800, Not downloaded at y 846.3 and the remaining and total time at y 854.3. The floating tab bar occupies approximately y 791–874. Dark mode flagged Not downloaded. Scrolling the row fully into view cleared those labels and moved warnings to other labels near the edges. Hiding the bar in a diagnostic copy removed these reports but also removed navigation. A hard scroll edge increased them to four light and three dark, a visible tab background retained three light and one dark, and clipping the list did not resolve them. None of those experiments was kept.

A separate scrolled check exposed low contrast on the fully visible In Inbox badge for episode 169. Its text now uses primary color, improving the light sample from 3.52 to 1 to 21 to 1. The symbol keeps the accent and the combined row retains its existing speech. The same shared label draws queued and playing status. This additional observation is outside the original 42. Partial coverage of another badge, episode dates, titles, descriptions and Settings labels near top or bottom chrome still requires checking. Inspect the fully visible and partially covered positions separately before changing list insets or scroll behavior.

### Search

The native search prompts have clipping warnings. Inbox and Downloads also have dark contrast warnings. The light and dark Inbox and Downloads samples were about 3.24 and 5.93 to 1. The Queue samples were 2.95 and 3.15 to 1. These estimates do not override the platform findings. Explicit primary foreground on the SwiftUI prompt did not change the pixels. Forcing the drawer always visible in Inbox and Downloads removed the dark warning while lowering the measured dark ratio to 3.15 to 1. Both experiments were discarded. Verify placeholder, active input, clear, cancel, keyboard and focus across sizes before replacing a system field.

### Show title

The inline navigation title abbreviates Technically Working. The full in-content heading remains. A two-line compressed title and a condensed headline variant fit the fixture at standard size but triggered a scaling warning in the constrained toolbar. Neither was retained. Verify a flexible toolbar layout on narrow devices with long titles, four actions and Back, including the scrolled position where the in-content heading is offscreen.

### List labels

The sizing test measures actual button frames, not just accessible names. From Large to Accessibility XXXL, Personal Audio, Sort oldest to newest, Play in this order and History & Stats grew from 52 to 155.3 points. Apple Watch Downloads and Apple Watch Playback grew from 52 to 217.3. The unplayed count grew from 40.3 to 145.3. The controls remained reachable and the large captures show wrapped text. A taller control cannot prove that every glyph scales correctly in every environment. Retain the individual warnings pending comparison with the affected size in Inspector.

### Additional wrapping defect

The first full pass at `713bb161` included screenshots at standard Large and Accessibility XXXL. Supplemental captures at XXXL, Accessibility M and Accessibility XXL exposed a problem between the endpoints. On episode 169, In Inbox broke into fragments including a single letter. On episode 170, remaining time and total time were truncated at Accessibility XXL. Constraining only the time label still left Not downloaded truncated. These observations came from scrolling beyond the original screen state, so they do not change the 42-item denominator.

At `1d4f4577`, EpisodeRowContent stacks badges starting at XL and lets the group take its required height. Text, placement order, row actions and combined accessibility label are unchanged. The new testEpisodeBadgeWrapping locates the actual episode button, checks placement above duration and available duration width, and keeps screenshots at XXXL and Accessibility XXL. The first assertion failed on the original horizontal layout. The revised geometry passed and the screenshots show complete status, remaining time, total and download text. This test checks the fixture layout, not arbitrary localized strings. An intermediate light run was stopped when the remaining download truncation was identified. Only the subsequent complete light and dark results count toward the ledger.

## Repeating the checks

Use the repository runner with a disposable simulator. The audit commands are expected to return failures while open findings persist.

```sh
python3 scripts/accessibility/run.py logic
python3 scripts/accessibility/run.py speech
python3 scripts/accessibility/run.py screens
python3 scripts/accessibility/run.py journeys
python3 scripts/accessibility/run.py audit --appearance light
python3 scripts/accessibility/run.py audit --appearance dark
```

For each appearance, also run EarshotSurfaceTests/testUpgradeContrastControl. The local evidence package includes the exact regression and screen selections, comparison.json, per-test transcripts, contrast logs, screenshots and xcresult bundles. For each ID, use its bundle and testAudit screen, then use the Complete Issue description and corresponding screenshot in attachment order. The original evidence names and the previous two audit bundles are unchanged. Identical group matches in the ledger below are alternatives, not extra reports.

## Remaining iPhone checks

1. In grouped Queue, use the actual Headings rotor from Double Tap through both Disney headings, then reverse. Repeat across a scroll boundary during refresh. Note device, OS, build, heading and focus after each move.
2. With duration speech enabled, compare one known unplayed episode in its Library show list, its Play button, detail and Queue. Repeat played, unknown, partially played and disabled. Listen for interruptions and duplicate announcements.
3. Inspect the episode list and Settings in both appearances. Start at rest, scroll the partially hidden labels fully into view, then move them back under the bars. In Accessibility Inspector capture the selected node, frame, measured colors and exact size for any visible warning. Check focus never lands behind a bar.
4. On a compact display, try the named actions, navigation title and search prompts through intermediate and maximum text sizes. Check long localized titles, keyboard entry and dismissal, Voice Control, Switch Control and braille. Confirm a filtered Queue selection and VoiceOver focus return after opening the first new Top Fiction show, backing up to its results and closing Discover.

## Follow-up for all 42 findings from f58dba11

App and UI tests at 1d4f457758. See the [original ledger](351-accessibility-occurrences.md) for the 147 build 351 observations and each original link to the 42 entries below. The old ledger is unchanged. Both comparisons used iPhone 17, iOS 27.2, English and unmodified default text size. The internal audit sizes are unspecified. The case name is testAudit followed by the screen name in EarshotSurfaceTests. Each evidence ID consists of the bundle name, screen and report ordinal.

Element names are from XCTest unless marked as recovered. For the three light findings on the first episode, the original audit gave neither a crop nor an element. The repeat isolated the three labels as a group. The order of the three anonymous IDs cannot be established. No order was guessed. Missing warnings without a demonstrated change remain unverified.

### Queue · grouped, three queued episodes

- **lightVerified-Queue-01 · light · Text clipped** — Search queue. Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. See [Search](#search). **Still fails**. Candidate matches lightChecked-Queue-01.
- **darkVerified-Queue-01 · dark · Text clipped** — Search queue. Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. See [Search](#search). **Still fails**. Candidate matches darkChecked-Queue-01.

### Library · seeded show list

- **lightVerified-Library-01 · light · Text clipped** — Personal Audio. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels). **Still fails**. Candidate matches lightChecked-Library-01.
- **darkVerified-Library-01 · dark · Text clipped** — Personal Audio. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels). **Still fails**. Candidate matches darkChecked-Library-01.

### EpisodeList · Technically Working, Unplayed

- **lightVerified-EpisodeList-01 · light · Dynamic Type font sizes are partially unsupported** — Play in this order. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels). **Still fails**. Candidate matches lightChecked-EpisodeList-03.
- **lightVerified-EpisodeList-02 · light · Dynamic Type font sizes are partially unsupported** — 5 unplayed episodes. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels). **Still fails**. Candidate matches lightChecked-EpisodeList-02.
- **lightVerified-EpisodeList-03 · light · Dynamic Type font sizes are partially unsupported** — Sort oldest to newest. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels). **Still fails**. Candidate matches lightChecked-EpisodeList-01.
- **lightVerified-EpisodeList-04 · light · Text clipped** — Play in this order. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels). **Still fails**. Candidate matches lightChecked-EpisodeList-06.
- **lightVerified-EpisodeList-05 · light · Text clipped** — Sort oldest to newest. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels). **Still fails**. Candidate matches lightChecked-EpisodeList-04.
- **lightVerified-EpisodeList-06 · light · Text clipped** — Technically Working. Text of this UILabel may be clipped at larger Dynamic Type sizes. See [Show title](#show-title). **Still fails**. Candidate matches lightChecked-EpisodeList-05.
- **lightVerified-EpisodeList-07 · light · Contrast failed** — First visible episode, one of title, time or download status (recovered). Contrast failed for SwiftUI.AccessibilityNode. See [Covered row](#covered-row). **Still fails**. Candidate matches lightChecked-EpisodeList-07, lightChecked-EpisodeList-08, lightChecked-EpisodeList-09.
- **lightVerified-EpisodeList-08 · light · Contrast failed** — First visible episode, one of title, time or download status (recovered). Contrast failed for SwiftUI.AccessibilityNode. See [Covered row](#covered-row). **Still fails**. Candidate matches lightChecked-EpisodeList-07, lightChecked-EpisodeList-08, lightChecked-EpisodeList-09.
- **lightVerified-EpisodeList-09 · light · Contrast failed** — First visible episode, one of title, time or download status (recovered). Contrast failed for SwiftUI.AccessibilityNode. See [Covered row](#covered-row). **Still fails**. Candidate matches lightChecked-EpisodeList-07, lightChecked-EpisodeList-08, lightChecked-EpisodeList-09.
- **darkVerified-EpisodeList-01 · dark · Dynamic Type font sizes are partially unsupported** — Sort oldest to newest. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels). **Still fails**. Candidate matches darkChecked-EpisodeList-03.
- **darkVerified-EpisodeList-02 · dark · Dynamic Type font sizes are partially unsupported** — 5 unplayed episodes. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels). **Still fails**. Candidate matches darkChecked-EpisodeList-01.
- **darkVerified-EpisodeList-03 · dark · Dynamic Type font sizes are partially unsupported** — Play in this order. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels). **Still fails**. Candidate matches darkChecked-EpisodeList-02.
- **darkVerified-EpisodeList-04 · dark · Text clipped** — Technically Working. Text of this UILabel may be clipped at larger Dynamic Type sizes. See [Show title](#show-title). **Still fails**. Candidate matches darkChecked-EpisodeList-06.
- **darkVerified-EpisodeList-05 · dark · Text clipped** — Sort oldest to newest. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels). **Still fails**. Candidate matches darkChecked-EpisodeList-05.
- **darkVerified-EpisodeList-06 · dark · Text clipped** — Play in this order. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels). **Still fails**. Candidate matches darkChecked-EpisodeList-04.
- **darkVerified-EpisodeList-07 · dark · Contrast nearly passed** — Not downloaded (recovered). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. See [Covered row](#covered-row). **Still fails**. Candidate matches darkChecked-EpisodeList-07.

### Settings · main form at Accessibility

- **lightVerified-Settings-01 · light · Contrast nearly passed** — Earshot Plus (recovered). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. See [Protected heading](#protected-heading). **Still fails**. Candidate matches lightChecked-Settings-01.
- **lightVerified-Settings-02 · light · Contrast nearly passed** — Upgrade to Earshot Plus. Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. See [Upgrade](#upgrade). **Verified fixed**. Candidate matches none.
- **lightVerified-Settings-03 · light · Contrast failed** — Library and sync (recovered). Contrast failed for SwiftUI.AccessibilityNode. See [Sync heading](#sync-heading). **Still fails**. Candidate matches lightChecked-Settings-02.
- **lightVerified-Settings-04 · light · Dynamic Type font sizes are partially unsupported** — Apple Watch Downloads. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels). **Still fails**. Candidate matches lightChecked-Settings-05.
- **lightVerified-Settings-05 · light · Dynamic Type font sizes are partially unsupported** — Apple Watch Playback. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels). **Still fails**. Candidate matches lightChecked-Settings-03.
- **lightVerified-Settings-06 · light · Dynamic Type font sizes are partially unsupported** — History & Stats. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels). **Still fails**. Candidate matches lightChecked-Settings-04.
- **lightVerified-Settings-07 · light · Text clipped** — Apple Watch Downloads. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels). **Still fails**. Candidate matches lightChecked-Settings-07.
- **lightVerified-Settings-08 · light · Text clipped** — Apple Watch Playback. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels). **Still fails**. Candidate matches lightChecked-Settings-06.
- **lightVerified-Settings-09 · light · Text clipped** — History & Stats. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels). **Still fails**. Candidate matches lightChecked-Settings-08.
- **darkVerified-Settings-01 · dark · Dynamic Type font sizes are partially unsupported** — Apple Watch Playback. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels). **Still fails**. Candidate matches darkChecked-Settings-01.
- **darkVerified-Settings-02 · dark · Dynamic Type font sizes are partially unsupported** — Apple Watch Downloads. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels). **Still fails**. Candidate matches darkChecked-Settings-03.
- **darkVerified-Settings-03 · dark · Dynamic Type font sizes are partially unsupported** — History & Stats. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels). **Still fails**. Candidate matches darkChecked-Settings-02.
- **darkVerified-Settings-04 · dark · Text clipped** — Apple Watch Downloads. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels). **Still fails**. Candidate matches darkChecked-Settings-05.
- **darkVerified-Settings-05 · dark · Text clipped** — Apple Watch Playback. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels). **Still fails**. Candidate matches darkChecked-Settings-04.
- **darkVerified-Settings-06 · dark · Text clipped** — History & Stats. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels). **Still fails**. Candidate matches darkChecked-Settings-06.

### Inbox · three episodes after switching from Queue

- **lightVerified-Inbox-01 · light · Text clipped** — Search inbox. Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. See [Search](#search). **Still fails**. Candidate matches lightChecked-Inbox-01.
- **darkVerified-Inbox-01 · dark · Contrast nearly passed** — Search inbox. Contrast is not high enough for UISearchBarTextField unless font size is larger. See [Search](#search). **Still fails**. Candidate matches darkChecked-Inbox-01.
- **darkVerified-Inbox-02 · dark · Text clipped** — Search inbox. Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. See [Search](#search). **Still fails**. Candidate matches darkChecked-Inbox-02.

### Downloads · empty downloads list

- **lightVerified-Downloads-01 · light · Text clipped** — Search downloads. Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. See [Search](#search). **Still fails**. Candidate matches lightChecked-Downloads-01.
- **darkVerified-Downloads-01 · dark · Contrast nearly passed** — Search downloads. Contrast is not high enough for UISearchBarTextField unless font size is larger. See [Search](#search). **Still fails**. Candidate matches darkChecked-Downloads-01.
- **darkVerified-Downloads-02 · dark · Text clipped** — Search downloads. Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. See [Search](#search). **Still fails**. Candidate matches darkChecked-Downloads-02.

### Player · seeded Now Playing

- **lightVerified-Player-01 · light · Contrast nearly passed** — Getting your levels right so people hear you (recovered). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. See [Chapter](#chapter). **Verified fixed**. Candidate matches none.

## Full after-run list

- **lightChecked-Downloads-01 · Text clipped** — Search downloads. Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. See [Search](#search).
- **lightChecked-EpisodeList-01 · Dynamic Type font sizes are partially unsupported** — Sort oldest to newest. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels).
- **lightChecked-EpisodeList-02 · Dynamic Type font sizes are partially unsupported** — 5 unplayed episodes. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels).
- **lightChecked-EpisodeList-03 · Dynamic Type font sizes are partially unsupported** — Play in this order. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels).
- **lightChecked-EpisodeList-04 · Text clipped** — Sort oldest to newest. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels).
- **lightChecked-EpisodeList-05 · Text clipped** — Technically Working. Text of this UILabel may be clipped at larger Dynamic Type sizes. See [Show title](#show-title).
- **lightChecked-EpisodeList-06 · Text clipped** — Play in this order. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels).
- **lightChecked-EpisodeList-07 · Contrast failed** — First visible episode, one of title, time or download status (recovered). Contrast failed for SwiftUI.AccessibilityNode. See [Covered row](#covered-row).
- **lightChecked-EpisodeList-08 · Contrast failed** — First visible episode, one of title, time or download status (recovered). Contrast failed for SwiftUI.AccessibilityNode. See [Covered row](#covered-row).
- **lightChecked-EpisodeList-09 · Contrast failed** — First visible episode, one of title, time or download status (recovered). Contrast failed for SwiftUI.AccessibilityNode. See [Covered row](#covered-row).
- **lightChecked-Inbox-01 · Text clipped** — Search inbox. Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. See [Search](#search).
- **lightChecked-Library-01 · Text clipped** — Personal Audio. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels).
- **lightChecked-Queue-01 · Text clipped** — Search queue. Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. See [Search](#search).
- **lightChecked-Settings-01 · Contrast nearly passed** — Earshot Plus (recovered). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. See [Protected heading](#protected-heading).
- **lightChecked-Settings-02 · Contrast failed** — Library and sync (recovered). Contrast failed for SwiftUI.AccessibilityNode. See [Sync heading](#sync-heading).
- **lightChecked-Settings-03 · Dynamic Type font sizes are partially unsupported** — Apple Watch Playback. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels).
- **lightChecked-Settings-04 · Dynamic Type font sizes are partially unsupported** — History & Stats. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels).
- **lightChecked-Settings-05 · Dynamic Type font sizes are partially unsupported** — Apple Watch Downloads. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels).
- **lightChecked-Settings-06 · Text clipped** — Apple Watch Playback. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels).
- **lightChecked-Settings-07 · Text clipped** — Apple Watch Downloads. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels).
- **lightChecked-Settings-08 · Text clipped** — History & Stats. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels).
- **darkChecked-Downloads-01 · Contrast nearly passed** — Search downloads. Contrast is not high enough for UISearchBarTextField unless font size is larger. See [Search](#search).
- **darkChecked-Downloads-02 · Text clipped** — Search downloads. Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. See [Search](#search).
- **darkChecked-EpisodeList-01 · Dynamic Type font sizes are partially unsupported** — 5 unplayed episodes. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels).
- **darkChecked-EpisodeList-02 · Dynamic Type font sizes are partially unsupported** — Play in this order. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels).
- **darkChecked-EpisodeList-03 · Dynamic Type font sizes are partially unsupported** — Sort oldest to newest. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels).
- **darkChecked-EpisodeList-04 · Text clipped** — Play in this order. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels).
- **darkChecked-EpisodeList-05 · Text clipped** — Sort oldest to newest. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels).
- **darkChecked-EpisodeList-06 · Text clipped** — Technically Working. Text of this UILabel may be clipped at larger Dynamic Type sizes. See [Show title](#show-title).
- **darkChecked-EpisodeList-07 · Contrast nearly passed** — Not downloaded (recovered). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. See [Covered row](#covered-row).
- **darkChecked-Inbox-01 · Contrast nearly passed** — Search inbox. Contrast is not high enough for UISearchBarTextField unless font size is larger. See [Search](#search).
- **darkChecked-Inbox-02 · Text clipped** — Search inbox. Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. See [Search](#search).
- **darkChecked-Library-01 · Text clipped** — Personal Audio. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels).
- **darkChecked-Queue-01 · Text clipped** — Search queue. Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. See [Search](#search).
- **darkChecked-Settings-01 · Dynamic Type font sizes are partially unsupported** — Apple Watch Playback. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels).
- **darkChecked-Settings-02 · Dynamic Type font sizes are partially unsupported** — History & Stats. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels).
- **darkChecked-Settings-03 · Dynamic Type font sizes are partially unsupported** — Apple Watch Downloads. User will not be able to change the font size of this SwiftUI.AccessibilityNode. See [List labels](#list-labels).
- **darkChecked-Settings-04 · Text clipped** — Apple Watch Playback. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels).
- **darkChecked-Settings-05 · Text clipped** — Apple Watch Downloads. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels).
- **darkChecked-Settings-06 · Text clipped** — History & Stats. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. See [List labels](#list-labels).
