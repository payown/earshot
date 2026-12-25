# Near-end Skip Forward and Queue, issue 1116

The ordinary Queue recurrence remains unconfirmed. Source 11872522,
the build 358 source, already distinguishes two completion policies.
QueueRepository.finishPlayback reads Keep finished episodes in Queue.
A temporary Play in Show Order run uses finishPlaybackPreservingQueue,
which intentionally retains the original membership and order. The latter
path arrived with c30d8edb. The report does not identify which path ran.

## Simulator observations

On 19 December 2026, Xcode 27.2, iPhone 17 Pro simulator, iOS 27.2, Debug
with Navigation Preview compiled in, a temporary test used real AVPlayer
playback of a 30-second silent WAV and three queued episodes. The first
and next items had distinct files. The streaming control served the WAV
from loopback with byte-range support. Delete downloads when done was on.
Queue and played state were read back through a new model context.

The temporary run covered 12 download scenarios and five streaming
scenarios. The saved tests exercise the file lease and the end notification
through the same PlayerService.skipForward() method as the default button.
The system skip-forward and next-track handlers also call that method.
The custom VoiceOver gesture's actual handler on the phone remains unknown.

| Action | Observation |
| --- | --- |
| Ten-second skip from 16 seconds, playing or paused | Around 26 seconds, still unplayed and queued on both transports |
| Ten-second skip from 28 seconds, paused | At 30 seconds with no observed end notification, unplayed and queued on both transports |
| Same skip while playing, or natural playback from 28 seconds | Matching AVPlayerItem ended at 30 seconds, marked played, removed from ordinary Queue and advanced with continuation on |
| Keep finished on or temporary show order | Played and retained, as specified |
| Continue off | No advance. Retention still follows its own setting |
| Five-second Skip Outro | Natural crossing finished the item. A manual skip landing inside the outro left it unplayed at the sampled time |
| Mark as played and next in Queue | Removed and advanced without requiring an end notification |
| Protected download, then Mark as unplayed and Play | Protected file survived. First replay clock was zero |

## Separate cleanup defect

The download ownership change in 4fd03ff1 protects an open file through a
playback lease. When a removal commits, the download flag can clear while
the file remains leased. That is intentional. After explicit stopAndUnload
detached the item, the player still held its URL and lease. Even a retry of
committed file removals then left the unowned file on disk. Clearing the URL
on actual item teardown releases that lease. Existing ownership checks and
retry timing remain in force. The change does not force immediate deletion
at natural end or affect paused playback, retention, or mark-played policy.

The Queue Remove download action cleared status and path while preserving
the unplayed Queue row. After unload and retry, its file was gone and the
next download survived. Separate Queue cancellation tests cover removal
without marking played. The VoiceOver UI check reached the confirmation
dialog. Post-removal speech still needs device verification.

## Minimum physical check

On the affected build, record Keep finished, Delete downloads when done,
continuation and Skip Outro. Start from Queue with a known next episode.
Compare the assigned two-finger swipe right with the Skip Forward button
from the same time and interval, playing versus paused. Record actual end
or advance, played status, Queue membership and download state. Note whether
Play in Show Order was active. Check Remove download separately for the
spoken update and retained row. If replay is affected, mark unplayed and
record the first replay position. Queue position 517 of 667 is an index.
Neither that scale nor the publisher's episode was exercised here.
