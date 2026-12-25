# Earshot build 351 accessibility findings against f58dba1164

Each heading names the simulator state. IDs include the run, screen and ordinal. The comparison uses the corresponding testAudit method in EarshotSurfaceTests, in the same appearance. Original and candidate both used English, default simulator text with no size override. XCTest did not identify the specific size it probed internally.

The original runs were surfaces and revised in light, dark and darkSettings in dark. The first Settings setup failed in both appearances. Its successful replacements supply the Settings evidence. All 38 repeat light findings remain listed. The seven checks are contrast, hit region, sufficient description, element detection, Dynamic Type, clipping and traits. No finding is suppressed. The handler returns false for each issue. The system does not report human VoiceOver rotor behavior. Missing element information is explicit. Unnamed issues are compared at group level only. Near and failed contrast are compared together so a severity change cannot close an issue.

## What each check covers

Use the check name on each occurrence to find the intervention, test and remaining work. An absent control means there was no element label or crop. The app image alone cannot identify a particular view. The machine-readable companion maps each ID to the complete issue text, available element crop and app screenshot in the exported bundle. A repeated warning is still a failure even when the action worked. A missing anonymous warning is marked not reproduced because we cannot prove its identity.

- **Native search** — Search fields retain the native iOS control and accessible prompt. testSearchFieldsAtLargestText checks names, hit testing and typed input. Check clipping and placeholder contrast visually in both appearances on compact hardware. Queue keeps toolbar actions available while filtering. Always showing its native drawer restored the missing largest-size prompt.
- **Purchase** — No purchase changes. The upgrade control needs separate approval and a contrast retest.
- **Hit area** — EpisodeRow and QueueRow now use the full padded rectangle for Play. testEpisodePlayTargets checks the six visible frames and hit testing in the seeded lists. The audits did not identify the original three controls per list.
- **Playback** — NowPlayingScreen uses primary text for the clocks, show name and Show notes on an opaque dock. Check testPlayer, largest-text player tests and testAuditPlayer.
- **Unidentified** — Compare all anonymous contrast events in the named screen. Queue and Inbox use primary captions, badges and group text. EpisodeList uses primary author, description, sort, play and count text. Settings uses primary Listening and Personalization headings. Where warnings remain, isolate the exact node with Accessibility Inspector before changing further controls.
- **Heading** — Toolbar headings inherit the screen text size. Check testAudit plus the large-text screen captures for available title space. Giving the Library title space in its toolbar restored its visible text at the largest size. Inspect on smaller phones with the full toolbar.
- **Select** — Queue uses the selection icon with the same accessible name. Check testEpisodePlayTargets, testQueueReturnWithSelection and the filtered nested return journeys.
- **Show title** — Native inline title remains abbreviated with four toolbar actions. The full heading remains in content. A custom principal title added another scaling warning and was rejected. Follow up with a layout that preserves direct actions and heading order.
- **Show controls** — Multiline labels and primary text on the show page. Check testListActionsAtLargestText, count heading and testAuditEpisodeList. Recheck warning locations with large text and offscreen content scrolled into view.
- **Link** — Personal Audio, Watch controls and History use multiline body labels. Check testListActionsAtLargestText and the corresponding audit. Watch entries are iPhone settings links only. Confirm wrapping at intermediate sizes and with longer translations.

## Queue · grouped, three queued episodes

### Light

- **surfaces-Queue-01 · Hit area is too small** — No control supplied (Absent). The size of this SwiftUI.AccessibilityNode is too small for user to interact. Check Hit area. **Not reproduced**. Candidate matches none.
- **surfaces-Queue-02 · Hit area is too small** — No control supplied (Absent). The size of this SwiftUI.AccessibilityNode is too small for user to interact. Check Hit area. **Not reproduced**. Candidate matches none.
- **surfaces-Queue-03 · Hit area is too small** — No control supplied (Absent). The size of this SwiftUI.AccessibilityNode is too small for user to interact. Check Hit area. **Not reproduced**. Candidate matches none.
- **surfaces-Queue-04 · Contrast failed** — Select episodes (Element crop). Contrast failed for SwiftUI.AccessibilityNode. Check Select. **Verified fixed**. Candidate matches none.
- **surfaces-Queue-05 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **surfaces-Queue-06 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **surfaces-Queue-07 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **surfaces-Queue-08 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **surfaces-Queue-09 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **surfaces-Queue-10 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **surfaces-Queue-11 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **surfaces-Queue-12 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **surfaces-Queue-13 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **surfaces-Queue-14 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **surfaces-Queue-15 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **surfaces-Queue-16 · Dynamic Type font sizes are partially unsupported** — Select episodes (Element crop). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Select. **Verified fixed**. Candidate matches none.
- **surfaces-Queue-17 · Dynamic Type font sizes are partially unsupported** — Queue (Element crop). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Heading. **Verified fixed**. Candidate matches none.
- **surfaces-Queue-18 · Text clipped** — Search queue (Element crop). Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. Check Native search. **Still fails**. Candidate matches lightVerified-Queue-01.
- **revised-Queue-01 · Hit area is too small** — No control supplied (Absent). The size of this SwiftUI.AccessibilityNode is too small for user to interact. Check Hit area. **Not reproduced**. Candidate matches none.
- **revised-Queue-02 · Hit area is too small** — No control supplied (Absent). The size of this SwiftUI.AccessibilityNode is too small for user to interact. Check Hit area. **Not reproduced**. Candidate matches none.
- **revised-Queue-03 · Hit area is too small** — No control supplied (Absent). The size of this SwiftUI.AccessibilityNode is too small for user to interact. Check Hit area. **Not reproduced**. Candidate matches none.
- **revised-Queue-04 · Contrast failed** — Select episodes (XCUI). Contrast failed for SwiftUI.AccessibilityNode. Check Select. **Verified fixed**. Candidate matches none.
- **revised-Queue-05 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **revised-Queue-06 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **revised-Queue-07 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **revised-Queue-08 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **revised-Queue-09 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **revised-Queue-10 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **revised-Queue-11 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **revised-Queue-12 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **revised-Queue-13 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **revised-Queue-14 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **revised-Queue-15 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **revised-Queue-16 · Dynamic Type font sizes are partially unsupported** — Select episodes (XCUI). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Select. **Verified fixed**. Candidate matches none.
- **revised-Queue-17 · Dynamic Type font sizes are partially unsupported** — Queue (XCUI). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Heading. **Verified fixed**. Candidate matches none.
- **revised-Queue-18 · Text clipped** — Search queue (XCUI). Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. Check Native search. **Still fails**. Candidate matches lightVerified-Queue-01.

### Dark

- **dark-Queue-01 · Hit area is too small** — No control supplied (Absent). The size of this SwiftUI.AccessibilityNode is too small for user to interact. Check Hit area. **Not reproduced**. Candidate matches none.
- **dark-Queue-02 · Hit area is too small** — No control supplied (Absent). The size of this SwiftUI.AccessibilityNode is too small for user to interact. Check Hit area. **Not reproduced**. Candidate matches none.
- **dark-Queue-03 · Hit area is too small** — No control supplied (Absent). The size of this SwiftUI.AccessibilityNode is too small for user to interact. Check Hit area. **Not reproduced**. Candidate matches none.
- **dark-Queue-04 · Contrast nearly passed** — Search queue (XCUI). Contrast is not high enough for UISearchBarTextField unless font size is larger. Check Native search. **Verified fixed**. Candidate matches none.
- **dark-Queue-05 · Contrast failed** — Select episodes (XCUI). Contrast failed for SwiftUI.AccessibilityNode. Check Select. **Verified fixed**. Candidate matches none.
- **dark-Queue-06 · Dynamic Type font sizes are partially unsupported** — Select episodes (XCUI). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Select. **Verified fixed**. Candidate matches none.
- **dark-Queue-07 · Dynamic Type font sizes are partially unsupported** — Queue (XCUI). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Heading. **Verified fixed**. Candidate matches none.
- **dark-Queue-08 · Text clipped** — Search queue (XCUI). Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. Check Native search. **Still fails**. Candidate matches darkVerified-Queue-01.

## Library · seeded show list

### Light

- **surfaces-Library-01 · Dynamic Type font sizes are partially unsupported** — Library (Element crop). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Heading. **Verified fixed**. Candidate matches none.
- **surfaces-Library-02 · Text clipped** — Personal Audio (Element crop). Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Link. **Still fails**. Candidate matches lightVerified-Library-01.

### Dark

- **dark-Library-01 · Dynamic Type font sizes are partially unsupported** — Library (XCUI). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Heading. **Verified fixed**. Candidate matches none.
- **dark-Library-02 · Text clipped** — Personal Audio (XCUI). Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Link. **Still fails**. Candidate matches darkVerified-Library-01.

## EpisodeList · Technically Working, Unplayed

### Light

- **surfaces-EpisodeList-01 · Dynamic Type font sizes are partially unsupported** — Play in this order (Element crop). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Show controls. **Still fails**. Candidate matches lightVerified-EpisodeList-01.
- **surfaces-EpisodeList-02 · Dynamic Type font sizes are partially unsupported** — Sort oldest to newest (Element crop). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Show controls. **Still fails**. Candidate matches lightVerified-EpisodeList-03.
- **surfaces-EpisodeList-03 · Dynamic Type font sizes are partially unsupported** — 5 unplayed episodes (Element crop). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Show controls. **Still fails**. Candidate matches lightVerified-EpisodeList-02.
- **surfaces-EpisodeList-04 · Text clipped** — Play in this order (Element crop). Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Show controls. **Still fails**. Candidate matches lightVerified-EpisodeList-04.
- **surfaces-EpisodeList-05 · Text clipped** — Technic... (Element crop). Text of this UILabel may be clipped at larger Dynamic Type sizes. Check Show title. **Still fails**. Candidate matches lightVerified-EpisodeList-06.
- **surfaces-EpisodeList-06 · Text clipped** — Sort oldest to newest (Element crop). Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Show controls. **Still fails**. Candidate matches lightVerified-EpisodeList-05.
- **surfaces-EpisodeList-07 · Contrast nearly passed** — Michael Babcock & Damashe Thomas (Element crop). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Show controls. **Manual check needed, candidate did not identify the control**. Candidate matches lightVerified-EpisodeList-07, lightVerified-EpisodeList-08, lightVerified-EpisodeList-09.
- **surfaces-EpisodeList-08 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Still fails as a group, individual identity unavailable**. Candidate matches lightVerified-EpisodeList-07, lightVerified-EpisodeList-08, lightVerified-EpisodeList-09.
- **surfaces-EpisodeList-09 · Contrast nearly passed** — 5 unplayed episodes (Element crop). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Show controls. **Manual check needed, candidate did not identify the control**. Candidate matches lightVerified-EpisodeList-07, lightVerified-EpisodeList-08, lightVerified-EpisodeList-09.
- **surfaces-EpisodeList-10 · Contrast nearly passed** — Sort oldest to newest (Element crop). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Show controls. **Manual check needed, candidate did not identify the control**. Candidate matches lightVerified-EpisodeList-07, lightVerified-EpisodeList-08, lightVerified-EpisodeList-09.
- **surfaces-EpisodeList-11 · Contrast nearly passed** — Play in this order (Element crop). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Show controls. **Manual check needed, candidate did not identify the control**. Candidate matches lightVerified-EpisodeList-07, lightVerified-EpisodeList-08, lightVerified-EpisodeList-09.
- **surfaces-EpisodeList-12 · Contrast failed** — No control supplied (Absent). Contrast failed for SwiftUI.AccessibilityNode. Check Unidentified. **Still fails as a group, individual identity unavailable**. Candidate matches lightVerified-EpisodeList-07, lightVerified-EpisodeList-08, lightVerified-EpisodeList-09.
- **surfaces-EpisodeList-13 · Contrast failed** — No control supplied (Absent). Contrast failed for SwiftUI.AccessibilityNode. Check Unidentified. **Still fails as a group, individual identity unavailable**. Candidate matches lightVerified-EpisodeList-07, lightVerified-EpisodeList-08, lightVerified-EpisodeList-09.
- **surfaces-EpisodeList-14 · Contrast failed** — No control supplied (Absent). Contrast failed for SwiftUI.AccessibilityNode. Check Unidentified. **Still fails as a group, individual identity unavailable**. Candidate matches lightVerified-EpisodeList-07, lightVerified-EpisodeList-08, lightVerified-EpisodeList-09.
- **surfaces-EpisodeList-15 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Still fails as a group, individual identity unavailable**. Candidate matches lightVerified-EpisodeList-07, lightVerified-EpisodeList-08, lightVerified-EpisodeList-09.
- **revised-EpisodeList-01 · Dynamic Type font sizes are partially unsupported** — Play in this order (XCUI). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Show controls. **Still fails**. Candidate matches lightVerified-EpisodeList-01.
- **revised-EpisodeList-02 · Dynamic Type font sizes are partially unsupported** — 5 unplayed episodes (XCUI). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Show controls. **Still fails**. Candidate matches lightVerified-EpisodeList-02.
- **revised-EpisodeList-03 · Dynamic Type font sizes are partially unsupported** — Sort oldest to newest (XCUI). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Show controls. **Still fails**. Candidate matches lightVerified-EpisodeList-03.
- **revised-EpisodeList-04 · Text clipped** — Play in this order (XCUI). Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Show controls. **Still fails**. Candidate matches lightVerified-EpisodeList-04.
- **revised-EpisodeList-05 · Text clipped** — Sort oldest to newest (XCUI). Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Show controls. **Still fails**. Candidate matches lightVerified-EpisodeList-05.
- **revised-EpisodeList-06 · Text clipped** — Technically Working (XCUI). Text of this UILabel may be clipped at larger Dynamic Type sizes. Check Show title. **Still fails**. Candidate matches lightVerified-EpisodeList-06.
- **revised-EpisodeList-07 · Contrast nearly passed** — Michael Babcock & Damashe Thomas (XCUI). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Show controls. **Manual check needed, candidate did not identify the control**. Candidate matches lightVerified-EpisodeList-07, lightVerified-EpisodeList-08, lightVerified-EpisodeList-09.
- **revised-EpisodeList-08 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Still fails as a group, individual identity unavailable**. Candidate matches lightVerified-EpisodeList-07, lightVerified-EpisodeList-08, lightVerified-EpisodeList-09.
- **revised-EpisodeList-09 · Contrast nearly passed** — 5 unplayed episodes (XCUI). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Show controls. **Manual check needed, candidate did not identify the control**. Candidate matches lightVerified-EpisodeList-07, lightVerified-EpisodeList-08, lightVerified-EpisodeList-09.
- **revised-EpisodeList-10 · Contrast nearly passed** — Sort oldest to newest (XCUI). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Show controls. **Manual check needed, candidate did not identify the control**. Candidate matches lightVerified-EpisodeList-07, lightVerified-EpisodeList-08, lightVerified-EpisodeList-09.
- **revised-EpisodeList-11 · Contrast nearly passed** — Play in this order (XCUI). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Show controls. **Manual check needed, candidate did not identify the control**. Candidate matches lightVerified-EpisodeList-07, lightVerified-EpisodeList-08, lightVerified-EpisodeList-09.
- **revised-EpisodeList-12 · Contrast failed** — No control supplied (Absent). Contrast failed for SwiftUI.AccessibilityNode. Check Unidentified. **Still fails as a group, individual identity unavailable**. Candidate matches lightVerified-EpisodeList-07, lightVerified-EpisodeList-08, lightVerified-EpisodeList-09.
- **revised-EpisodeList-13 · Contrast failed** — No control supplied (Absent). Contrast failed for SwiftUI.AccessibilityNode. Check Unidentified. **Still fails as a group, individual identity unavailable**. Candidate matches lightVerified-EpisodeList-07, lightVerified-EpisodeList-08, lightVerified-EpisodeList-09.
- **revised-EpisodeList-14 · Contrast failed** — No control supplied (Absent). Contrast failed for SwiftUI.AccessibilityNode. Check Unidentified. **Still fails as a group, individual identity unavailable**. Candidate matches lightVerified-EpisodeList-07, lightVerified-EpisodeList-08, lightVerified-EpisodeList-09.
- **revised-EpisodeList-15 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Still fails as a group, individual identity unavailable**. Candidate matches lightVerified-EpisodeList-07, lightVerified-EpisodeList-08, lightVerified-EpisodeList-09.

### Dark

- **dark-EpisodeList-01 · Dynamic Type font sizes are partially unsupported** — 5 unplayed episodes (XCUI). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Show controls. **Still fails**. Candidate matches darkVerified-EpisodeList-02.
- **dark-EpisodeList-02 · Dynamic Type font sizes are partially unsupported** — Sort oldest to newest (XCUI). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Show controls. **Still fails**. Candidate matches darkVerified-EpisodeList-01.
- **dark-EpisodeList-03 · Dynamic Type font sizes are partially unsupported** — Play in this order (XCUI). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Show controls. **Still fails**. Candidate matches darkVerified-EpisodeList-03.
- **dark-EpisodeList-04 · Text clipped** — Technically Working (XCUI). Text of this UILabel may be clipped at larger Dynamic Type sizes. Check Show title. **Still fails**. Candidate matches darkVerified-EpisodeList-04.
- **dark-EpisodeList-05 · Text clipped** — Sort oldest to newest (XCUI). Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Show controls. **Still fails**. Candidate matches darkVerified-EpisodeList-05.
- **dark-EpisodeList-06 · Text clipped** — Play in this order (XCUI). Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Show controls. **Still fails**. Candidate matches darkVerified-EpisodeList-06.
- **dark-EpisodeList-07 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Still fails as a group, individual identity unavailable**. Candidate matches darkVerified-EpisodeList-07.

## Settings · main form at Accessibility

### Light

- **revised-Settings-01 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Still fails as a group, individual identity unavailable**. Candidate matches lightVerified-Settings-01, lightVerified-Settings-02, lightVerified-Settings-03.
- **revised-Settings-02 · Contrast nearly passed** — Upgrade to Earshot Plus (XCUI). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Purchase. **Still fails**. Candidate matches lightVerified-Settings-01, lightVerified-Settings-02, lightVerified-Settings-03.
- **revised-Settings-03 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Still fails as a group, individual identity unavailable**. Candidate matches lightVerified-Settings-01, lightVerified-Settings-02, lightVerified-Settings-03.
- **revised-Settings-04 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Still fails as a group, individual identity unavailable**. Candidate matches lightVerified-Settings-01, lightVerified-Settings-02, lightVerified-Settings-03.
- **revised-Settings-05 · Contrast failed** — No control supplied (Absent). Contrast failed for SwiftUI.AccessibilityNode. Check Unidentified. **Still fails as a group, individual identity unavailable**. Candidate matches lightVerified-Settings-01, lightVerified-Settings-02, lightVerified-Settings-03.
- **revised-Settings-06 · Dynamic Type font sizes are partially unsupported** — Apple Watch Playback (XCUI). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Link. **Still fails**. Candidate matches lightVerified-Settings-05.
- **revised-Settings-07 · Dynamic Type font sizes are partially unsupported** — Apple Watch Downloads (XCUI). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Link. **Still fails**. Candidate matches lightVerified-Settings-04.
- **revised-Settings-08 · Dynamic Type font sizes are partially unsupported** — Settings (XCUI). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Heading. **Verified fixed**. Candidate matches none.
- **revised-Settings-09 · Dynamic Type font sizes are partially unsupported** — History & Stats (XCUI). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Link. **Still fails**. Candidate matches lightVerified-Settings-06.
- **revised-Settings-10 · Text clipped** — Apple Watch Downloads (XCUI). Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Link. **Still fails**. Candidate matches lightVerified-Settings-07.
- **revised-Settings-11 · Text clipped** — History & Stats (XCUI). Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Link. **Still fails**. Candidate matches lightVerified-Settings-09.
- **revised-Settings-12 · Text clipped** — Apple Watch Playback (XCUI). Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Link. **Still fails**. Candidate matches lightVerified-Settings-08.

### Dark

- **darkSettings-Settings-01 · Dynamic Type font sizes are partially unsupported** — Apple Watch Downloads (XCUI). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Link. **Still fails**. Candidate matches darkVerified-Settings-02.
- **darkSettings-Settings-02 · Dynamic Type font sizes are partially unsupported** — Settings (XCUI). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Heading. **Verified fixed**. Candidate matches none.
- **darkSettings-Settings-03 · Dynamic Type font sizes are partially unsupported** — History & Stats (XCUI). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Link. **Still fails**. Candidate matches darkVerified-Settings-03.
- **darkSettings-Settings-04 · Dynamic Type font sizes are partially unsupported** — Apple Watch Playback (XCUI). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Link. **Still fails**. Candidate matches darkVerified-Settings-01.
- **darkSettings-Settings-05 · Text clipped** — History & Stats (XCUI). Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Link. **Still fails**. Candidate matches darkVerified-Settings-06.
- **darkSettings-Settings-06 · Text clipped** — Apple Watch Playback (XCUI). Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Link. **Still fails**. Candidate matches darkVerified-Settings-05.
- **darkSettings-Settings-07 · Text clipped** — Apple Watch Downloads (XCUI). Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Link. **Still fails**. Candidate matches darkVerified-Settings-04.

## Inbox · three episodes after switching from Queue

### Light

- **surfaces-Inbox-01 · Hit area is too small** — No control supplied (Absent). The size of this SwiftUI.AccessibilityNode is too small for user to interact. Check Hit area. **Not reproduced**. Candidate matches none.
- **surfaces-Inbox-02 · Hit area is too small** — No control supplied (Absent). The size of this SwiftUI.AccessibilityNode is too small for user to interact. Check Hit area. **Not reproduced**. Candidate matches none.
- **surfaces-Inbox-03 · Hit area is too small** — No control supplied (Absent). The size of this SwiftUI.AccessibilityNode is too small for user to interact. Check Hit area. **Not reproduced**. Candidate matches none.
- **surfaces-Inbox-04 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **surfaces-Inbox-05 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **surfaces-Inbox-06 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **surfaces-Inbox-07 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **surfaces-Inbox-08 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **surfaces-Inbox-09 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **surfaces-Inbox-10 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **surfaces-Inbox-11 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **surfaces-Inbox-12 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **surfaces-Inbox-13 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **surfaces-Inbox-14 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **surfaces-Inbox-15 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified. **Not reproduced**. Candidate matches none.
- **surfaces-Inbox-16 · Dynamic Type font sizes are partially unsupported** — Inbox (3) (Element crop). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Heading. **Verified fixed**. Candidate matches none.
- **surfaces-Inbox-17 · Text clipped** — Inbox (3) (Element crop). Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Heading. **Verified fixed**. Candidate matches none.
- **surfaces-Inbox-18 · Text clipped** — Search inbox (Element crop). Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. Check Native search. **Still fails**. Candidate matches lightVerified-Inbox-01.

### Dark

- **dark-Inbox-01 · Hit area is too small** — No control supplied (Absent). The size of this SwiftUI.AccessibilityNode is too small for user to interact. Check Hit area. **Not reproduced**. Candidate matches none.
- **dark-Inbox-02 · Hit area is too small** — No control supplied (Absent). The size of this SwiftUI.AccessibilityNode is too small for user to interact. Check Hit area. **Not reproduced**. Candidate matches none.
- **dark-Inbox-03 · Hit area is too small** — No control supplied (Absent). The size of this SwiftUI.AccessibilityNode is too small for user to interact. Check Hit area. **Not reproduced**. Candidate matches none.
- **dark-Inbox-04 · Contrast nearly passed** — Search inbox (XCUI). Contrast is not high enough for UISearchBarTextField unless font size is larger. Check Native search. **Still fails**. Candidate matches darkVerified-Inbox-01.
- **dark-Inbox-05 · Dynamic Type font sizes are partially unsupported** — Inbox, 3 episodes (XCUI). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Heading. **Verified fixed**. Candidate matches none.
- **dark-Inbox-06 · Text clipped** — Search inbox (XCUI). Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. Check Native search. **Still fails**. Candidate matches darkVerified-Inbox-02.
- **dark-Inbox-07 · Text clipped** — Inbox, 3 episodes (XCUI). Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Heading. **Verified fixed**. Candidate matches none.

## Downloads · empty downloads list

### Light

- **surfaces-Downloads-01 · Dynamic Type font sizes are partially unsupported** — Downloads (Element crop). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Heading. **Verified fixed**. Candidate matches none.
- **surfaces-Downloads-02 · Text clipped** — Search downloads (Element crop). Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. Check Native search. **Still fails**. Candidate matches lightVerified-Downloads-01.

### Dark

- **dark-Downloads-01 · Contrast nearly passed** — Search downloads (XCUI). Contrast is not high enough for UISearchBarTextField unless font size is larger. Check Native search. **Still fails**. Candidate matches darkVerified-Downloads-01.
- **dark-Downloads-02 · Dynamic Type font sizes are partially unsupported** — Downloads (XCUI). User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Heading. **Verified fixed**. Candidate matches none.
- **dark-Downloads-03 · Text clipped** — Search downloads (XCUI). Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. Check Native search. **Still fails**. Candidate matches darkVerified-Downloads-02.

## Player · seeded Now Playing

### Light

- **surfaces-Player-01 · Contrast failed** — 26:40 (Element crop). Contrast failed for SwiftUI.AccessibilityNode. Check Playback. **Manual check needed, candidate did not identify the control**. Candidate matches lightVerified-Player-01.
- **surfaces-Player-02 · Contrast nearly passed** — 50:05 (Element crop). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Playback. **Manual check needed, candidate did not identify the control**. Candidate matches lightVerified-Player-01.
- **surfaces-Player-03 · Contrast failed** — Show notes (Element crop). Contrast failed for SwiftUI.AccessibilityNode. Check Playback. **Manual check needed, candidate did not identify the control**. Candidate matches lightVerified-Player-01.
- **surfaces-Player-04 · Contrast nearly passed** — Technically Working (Element crop). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Playback. **Manual check needed, candidate did not identify the control**. Candidate matches lightVerified-Player-01.
- **surfaces-Player-05 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Playback. **Still fails as a group, individual identity unavailable**. Candidate matches lightVerified-Player-01.
- **revised-Player-01 · Contrast failed** — 26:40 (XCUI). Contrast failed for SwiftUI.AccessibilityNode. Check Playback. **Manual check needed, candidate did not identify the control**. Candidate matches lightVerified-Player-01.
- **revised-Player-02 · Contrast nearly passed** — 50:05 (XCUI). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Playback. **Manual check needed, candidate did not identify the control**. Candidate matches lightVerified-Player-01.
- **revised-Player-03 · Contrast failed** — Show notes (XCUI). Contrast failed for SwiftUI.AccessibilityNode. Check Playback. **Manual check needed, candidate did not identify the control**. Candidate matches lightVerified-Player-01.
- **revised-Player-04 · Contrast nearly passed** — Technically Working (XCUI). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Playback. **Manual check needed, candidate did not identify the control**. Candidate matches lightVerified-Player-01.
- **revised-Player-05 · Contrast nearly passed** — No control supplied (Absent). Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Playback. **Still fails as a group, individual identity unavailable**. Candidate matches lightVerified-Player-01.

### Dark

- **dark-Player-01 · Contrast failed** — 26:40 (XCUI). Contrast failed for SwiftUI.AccessibilityNode. Check Playback. **Verified fixed**. Candidate matches none.
- **dark-Player-02 · Contrast failed** — 50:05 (XCUI). Contrast failed for SwiftUI.AccessibilityNode. Check Playback. **Verified fixed**. Candidate matches none.
- **dark-Player-03 · Contrast failed** — Show notes (XCUI). Contrast failed for SwiftUI.AccessibilityNode. Check Playback. **Verified fixed**. Candidate matches none.

## Candidate findings including new occurrences

- **lightVerified-Downloads-01 · Text clipped** — Search downloads. Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. Check Native search.
- **lightVerified-EpisodeList-01 · Dynamic Type font sizes are partially unsupported** — Play in this order. User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Show controls.
- **lightVerified-EpisodeList-02 · Dynamic Type font sizes are partially unsupported** — 5 unplayed episodes. User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Show controls.
- **lightVerified-EpisodeList-03 · Dynamic Type font sizes are partially unsupported** — Sort oldest to newest. User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Show controls.
- **lightVerified-EpisodeList-04 · Text clipped** — Play in this order. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Show controls.
- **lightVerified-EpisodeList-05 · Text clipped** — Sort oldest to newest. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Show controls.
- **lightVerified-EpisodeList-06 · Text clipped** — Technically Working. Text of this UILabel may be clipped at larger Dynamic Type sizes. Check Show title.
- **lightVerified-EpisodeList-07 · Contrast failed** — No control supplied. Contrast failed for SwiftUI.AccessibilityNode. Check Unidentified.
- **lightVerified-EpisodeList-08 · Contrast failed** — No control supplied. Contrast failed for SwiftUI.AccessibilityNode. Check Unidentified.
- **lightVerified-EpisodeList-09 · Contrast failed** — No control supplied. Contrast failed for SwiftUI.AccessibilityNode. Check Unidentified.
- **lightVerified-Inbox-01 · Text clipped** — Search inbox. Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. Check Native search.
- **lightVerified-Library-01 · Text clipped** — Personal Audio. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Link.
- **lightVerified-Player-01 · Contrast nearly passed** — No control supplied. Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Playback.
- **lightVerified-Queue-01 · Text clipped** — Search queue. Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. Check Native search.
- **lightVerified-Settings-01 · Contrast nearly passed** — No control supplied. Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified.
- **lightVerified-Settings-02 · Contrast nearly passed** — Upgrade to Earshot Plus. Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Purchase.
- **lightVerified-Settings-03 · Contrast failed** — No control supplied. Contrast failed for SwiftUI.AccessibilityNode. Check Unidentified.
- **lightVerified-Settings-04 · Dynamic Type font sizes are partially unsupported** — Apple Watch Downloads. User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Link.
- **lightVerified-Settings-05 · Dynamic Type font sizes are partially unsupported** — Apple Watch Playback. User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Link.
- **lightVerified-Settings-06 · Dynamic Type font sizes are partially unsupported** — History & Stats. User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Link.
- **lightVerified-Settings-07 · Text clipped** — Apple Watch Downloads. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Link.
- **lightVerified-Settings-08 · Text clipped** — Apple Watch Playback. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Link.
- **lightVerified-Settings-09 · Text clipped** — History & Stats. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Link.
- **darkVerified-Downloads-01 · Contrast nearly passed** — Search downloads. Contrast is not high enough for UISearchBarTextField unless font size is larger. Check Native search.
- **darkVerified-Downloads-02 · Text clipped** — Search downloads. Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. Check Native search.
- **darkVerified-EpisodeList-01 · Dynamic Type font sizes are partially unsupported** — Sort oldest to newest. User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Show controls.
- **darkVerified-EpisodeList-02 · Dynamic Type font sizes are partially unsupported** — 5 unplayed episodes. User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Show controls.
- **darkVerified-EpisodeList-03 · Dynamic Type font sizes are partially unsupported** — Play in this order. User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Show controls.
- **darkVerified-EpisodeList-04 · Text clipped** — Technically Working. Text of this UILabel may be clipped at larger Dynamic Type sizes. Check Show title.
- **darkVerified-EpisodeList-05 · Text clipped** — Sort oldest to newest. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Show controls.
- **darkVerified-EpisodeList-06 · Text clipped** — Play in this order. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Show controls.
- **darkVerified-EpisodeList-07 · Contrast nearly passed** — No control supplied. Contrast is not high enough for SwiftUI.AccessibilityNode unless font size is larger. Check Unidentified.
- **darkVerified-Inbox-01 · Contrast nearly passed** — Search inbox. Contrast is not high enough for UISearchBarTextField unless font size is larger. Check Native search.
- **darkVerified-Inbox-02 · Text clipped** — Search inbox. Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. Check Native search.
- **darkVerified-Library-01 · Text clipped** — Personal Audio. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Link.
- **darkVerified-Queue-01 · Text clipped** — Search queue. Text of this UISearchBarTextField may be clipped at larger Dynamic Type sizes. Check Native search.
- **darkVerified-Settings-01 · Dynamic Type font sizes are partially unsupported** — Apple Watch Playback. User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Link.
- **darkVerified-Settings-02 · Dynamic Type font sizes are partially unsupported** — Apple Watch Downloads. User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Link.
- **darkVerified-Settings-03 · Dynamic Type font sizes are partially unsupported** — History & Stats. User will not be able to change the font size of this SwiftUI.AccessibilityNode. Check Link.
- **darkVerified-Settings-04 · Text clipped** — Apple Watch Downloads. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Link.
- **darkVerified-Settings-05 · Text clipped** — Apple Watch Playback. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Link.
- **darkVerified-Settings-06 · Text clipped** — History & Stats. Text of this SwiftUI.AccessibilityNode may be clipped at larger Dynamic Type sizes. Check Link.
