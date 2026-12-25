# Compact Library and Queue duration speech

On 19 December 2026, a Debug simulator build from source `11872522` with
Navigation Preview compiled in passed 62 focused unit tests and four speech
tests on an iPhone 17 Pro simulator running iOS 27.2, English (US), Xcode 27.2.
The speech tests covered the duration matcher, seeded episode 166 on both
screens, and the paired example below. The AX351 prefix is the existing
logger name. This was a local test build with a disposable seed.

## Same episode in both lists

Run `python3 scripts/accessibility/run.py speech --case testPairedDuration`
to stage the fixture and run the paired case with the standard test runner.
The runner uses its own Debug version overrides. The recorded run used
the same staged fixture with the Earshot scheme and NavigationPreview.xcconfig.

Each example launches once into Library and opens the show. Queue points at
the same unplayed River journey episode with 2,760 seconds of duration.
VoiceOver is enabled for each row check and disabled for tab navigation.
The test focuses the episode, moves forward to Forest trail with no duration,
and moves backward to River journey. It records the button label, value and
VoiceOver utterances in the test attachments.

| Synthetic example | Identical Library and Queue value |
| --- | --- |
| Talking Scripture | 46 minutes, 00:00 Mountain introduction 03:12 Valley discussion |
| Meridian Magazine | 46 minutes, Sunrise edition. A conversation on travel and culture. |

In all four row checks the button spoke 46 minutes before the notes on initial
focus and on return. Forest trail spoke its notes without a length. Library
led with “Queued, River journey” and Queue with “River journey” and the show
name. Both ended with “Button Double tap to play now Actions available”.

In normal compact browsing, EpisodeListView.rowContainer uses EpisodeRow.
Both EpisodeRow and QueueScreen use EpisodeRowLabel for the label and
EpisodeRowSpeech.value for the value while VoiceOver is enabled. That helper
appends EpisodeTimeLogic.spokenText before the cached description. The
duration preference, played state, playback position and available duration
matter. Selection mode and episode details are separate paths.

## Physical check still needed

The notes and durations above are synthetic. They establish no facts about
either publisher's feed. On the affected iPhone, record the app build and
iOS version, spoken duration and description preferences, and the exact
episode title, played state, position and displayed length. With VoiceOver
on throughout, compare the same queued episode in Library → show and Queue
without starting playback or refreshing. Touch the row, let speech finish,
then move away and back. Record the spoken order on both screens and whether
the discrepancy depends on touch versus swiping.
