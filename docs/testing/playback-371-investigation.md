# Playback investigation on Earshot 1.3.2 (371)

## Scope and configuration

Baseline d33c691488d8393edbabfa109b182591fbf32f85. Xcode 27.2 (27B52), isolated iOS 27.2 simulator, single test worker. Built with config/NavigationPreview.xcconfig, CURRENT_PROJECT_VERSION=371 and MARKETING_VERSION=1.3.2. The XCTest host and screenshot fixtures use Debug. No physical device, original signed binary, publisher media, listener library or live sync provider was used.

## Resume after a failed stream

The report concerned an older episode with an unspecified Earshot build. The actual media, GUID and HTTP responses are unknown. This investigation found a stalled item. It did not reproduce audible playback restarting at zero. Neither the publication-date repair in #1151 nor the recovered-position work in #1142 establishes the identity or cause of this report.

1. In a disposable store add a single episode to the end of Queue. Disable playback handoff. Start it with playFromEpisodeList using a refused loopback URL. Observe a failed AVPlayerItem. Pass a failed transfer event to DownloadManager.
2. Parse synthetic RSS with the same GUID and a different enclosure. Use the same refreshEpisodeAudio method as the Refresh episode audio action. The refresh replaces the original item. Compare a fresh row and one with a 120-second checkpoint.
3. Serve a 1,900-second silent MP3 on loopback. For the failure case return 404 to the streaming bytes=0-1 probe and 200 with the entire file for an ordinary GET. DownloadManager's injected transfer starter captures its task key. A local URLSession GET supplies the file and the real terminal-event handler commits the finished download. This isolates player behavior from background scheduling, TLS and platform transfer policy.
4. Pause, seek to 1,740 seconds, wait for settlement and use togglePlayPause. Check the loaded URL and object identity, item readiness, completion callback, AVPlayer clock and checkpoint read from a new model context separately. Compare Queue Play afterward.
5. For controls, honor ranges with 206 or ignore the range and serve the full file. Also try playable local audio with and without Refresh Audio, with both starting checkpoints.

On 371 the refreshed failed remote item stayed loaded after the download. The UI and saved position read 1,740. The failed item reported 1,740 but never advanced during the two-second observation despite a rate of 1. No matching successful seek completion was observed before replacement. Queue Play created a local item and advanced. The successful streams and all four local controls advanced normally.

The draft replaces only a failed remote item with the same episode's existing completed local file during a seek or resume. It leaves healthy streams playing. The two failed-stream fixtures reported successful seeks to 1,740 and advanced to 1,741.98 and 1,742.00. Both successful stream controls retained their remote items. No synthetic peer event was needed.

An independent Now Playing UI probe staged an already failed stream followed by a completed local WAV. The real slider selected 29 minutes 24 seconds. On baseline the button changed to Pause but the displayed clock stayed there. The draft advanced to 29 minutes 27 seconds, then 29 minutes 31 seconds after another pause and resume. The UI probe isolates the final transport step. It did not operate the entire download UI.

Run the three AdvancedPlaybackTests cases matching testNowPlayingUsesCompletedDownload or testFailedStreamResume. The two transport cases failed before the change. The controls cover a missing file and a 15-second automatic rewind with 20 seconds saved. The protected checkpoint remained at 20 seconds during the lead-in. The final focused run passed 1,097 XCTest cases across playback, chapters, downloads, Queue, feed refresh and related areas. Existing AVAudioSession main-thread risk diagnostics also appeared during initial Play. No responsiveness measurement or audio-session change is claimed.

## Chapters

The separate report specified 1.3.1 (345), iOS 27.3.1. The precise show, chapter source, episode and speed are unknown.

- Test a synthetic 15-second WAV with three segments and chapter starts at 0, 3 and 8 seconds. Mark the middle chapter skipped. Sample AVPlayer every 50 ms during ordinary playback. Repeat with pause and resume before the boundary. The engine still marked the middle chapter skipped. The clock jumped from 2.981 to 8.000 and from 2.953 to 8.000 seconds.
- In Now Playing, open the chapter list for a synthetic 75-second WAV with description timestamps at 0, 13 and 40 seconds. Tap the trailing middle-row toggle, close the list and press Play. The closing title appeared after 13.16 seconds, or 14.03 seconds including a pause and resume. Reopening the sheet still reported skipped. The draft repeated this in 13.12 and 14.18 seconds.
- These are transport time and UI observations. They do not establish sample-accurate silence at the boundary, hardware output, VoiceOver rotor activation, another playback speed, or persistence across app termination. No chapter fix is proposed.

## Suggested tracker treatment

Keep both reports open and distinct. Link the failed-stream investigation to 62c76239-a3c4-46cf-ae2b-72bce2ac511a as related. For the chapter report, reference aa2104bd-5ce9-417f-98be-032f4e7bb40e only as the separate interruption case. For a follow-up request the exact public episode, app build, streaming versus downloaded state, playback speed and whether reopening from Queue changes the outcome. For chapters check which boundary played, how long it played, whether the skipped label remained and whether playback had been interrupted.
