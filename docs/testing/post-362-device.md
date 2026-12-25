# Post-362 hardware checks

Use a consenting tester and a separate synthetic library. Record build, iOS build, phone and headset models, battery mode, network, playback rate, VoiceOver voice and speech rate, navigation preference, cloud and Listening Places state. Never include private feeds or account details. No installation, sync enrollment or release is part of this audit. Compare only separately authorized builds. Preserve the original library and downloads.

## Playback stop and lost position

1. Use two locally downloaded spoken fixtures from different shows, one 30 and one 60 minutes long, with audible time markers every five seconds. Confirm both play in airplane mode over Bluetooth. Start at normal speed with Resume Rewind at zero, no outro skip, sleep timer or chapter skips. Record the last marker, file size, Queue order, elapsed clock and whether an external player holds the route.
2. Play at least one entire episode on each show with the phone locked and AirPods connected. Keep both buds in and do not interact. If playback stops, record clock time, last marker, whether Now Playing shows pause or play, any call, Siri, notification, low battery, route transfer or automatic ear detection change. Press the AirPods control once without unlocking. Record first marker heard, time to sound, whether audio came from the expected output and whether the episode changed. Do not seek to repair it before capturing the evidence.
3. In a separate pass deliberately pause by headset, wait until transport settles and resume. Compare an incoming interruption allowed to resume, one without permission and a disconnect. Verify no surprise playback on the speaker, no restart after explicit pause and no double offset. Repeat with a configured 15-second offset, then restore the setting. Compare a normal in-process pause with a saved restart. Do not force a crash on a user device.
4. With an authorized synthetic sync setup repeat the restart, first with an unrelated folder edit, then with an explicit earlier peer place. A genuine saved seek must still win. Capture a redacted timestamped sequence of process start, route, interruption, remote command, item failure, clock, last checkpoint, preference and first resumed marker if available. A cold restore requires evidence of a new process or item load. A position delta alone cannot establish one.

## Queue visibility

Use 835 real fixture rows distributed over 24 distinct podcast identities in first-appearance order. The first 19 shows have 35 episodes, the other five have 34. Give two adjacent groups the same visible title and distinguish them by their first episode. Save the flat order before testing. Leave search blank and selection off. Enter Queue, choose Group by Podcast. Record whether the main Queue heading, first group, first episode and actions are present immediately, after two seconds and after ten. Repeat four cold and four warm entries. Repeat with refresh running. Log any transient appearance, disappearance, scroll offset and whether ordinary sequential navigation still reaches the first group. Verify Play Group, move and sort actions are available without invoking them. Compare flat order afterward.

## Directional Headings traversal

On each available supported OS, starting at the main Queue heading, select Headings on the native rotor. Swipe down through the 24 headings, recording ordinal, count and first neighboring episode for ambiguous titles. At the last group reverse immediately, swipe up to main, then down again without reentering Queue. Record the entire sequence, including skipped groups, duplicate announcements, scroll boundaries and the first unexpected jump. Repeat four times. Compare a second pass after manually scrolling the distant sections into view, then with distinct titles. Use normal left and right movement as a separate control. Repeat with a small three-group Queue.

Run Library separately. Record the precise screen, sort/filter, whether a folder or show was opened, heading immediately before the skip, expected next heading and direction. Compare both directions before counts settle and afterward. Do not infer the 24 Queue sections exist in Library.

## Pauses and speech

Use a matched 288-show library with 200 episodes per show. Alternate idle and refreshing runs on the same phone. Use three cold and three warm repeats per route, before and after mounting Library. Keep download policy fixed. Record each of these times separately, marking unobservable events unknown.

- Input, visible selection or scroll response, first usable row, focus change, announcement request, first actually heard word, next successful swipe, refresh completion and return to normal response.
- Settings → Inbox → episode details → Done. Repeat for a folder, mark one item played, verify removal, selection and focus. Try the Library refresh button and pull gesture. Swipe in Settings across the last checkpoint and for five seconds after completion.
- Inbox → Discover podcasts → Browse categories → Fiction → Top Fiction shows. Check each page through 100, open a show, use native Back and check return focus. Repeat with spoken descriptions off and on. Mark whether refresh is still active on each page.
- Adjust speed one step while paused and playing. Record rate display, next spoken rate, actual speed, pause state and place. Repeat across refresh completion. Restore the original settings.
- Include foreground return and an actual background wake if available. Compare fast changed, 304, unchanged 200, slow and failed fixtures. Attempt a second refresh while one owns the pass. Verify a single owner, durable arrivals and badge, no duplicate Queue downloads, off-Wi-Fi waiting and exactly one start on reconnection.

Use consented external audio and video if needed to align input and speech. On supported hardware align Main Thread, SwiftUI and Hangs tracks with WholeRefresh, InboxReload and LibrarySnapshotLoad. Check Xcode compatibility first. Record a busy main thread separately from a blocked one and a responsive interface with delayed speech. Keep the 20 earlier native audit findings in their own ledger.
