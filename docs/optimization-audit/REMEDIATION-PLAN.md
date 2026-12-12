# Remediation and acceptance plan

See the [findings and rollback instructions](AUDIT.md), [measurement protocol](BASELINE.md) and [results](RESULTS.md). Use one reversible change at a time.

## 1. Establish controls. Complete for the available simulators

Reproduce the actual code path before changing it. Test failed Queue membership before the fix, confirm unchanged StoreKit coverage and run mixed histories up to 100,000 episodes. The [Apple performance workflow](https://developer.apple.com/documentation/xcode/improving-your-app-s-performance) motivates repeat measurement with the same input. Keep acceptance on hardware separate.

## 2. Protect Queue membership. Implemented

PERF-001 must keep a removal when an older member moves. Retain movement for surviving members and bootstrap undated legacy rows. Fresh-context tests and two-source projections are required. Independent review added a previously missing undated collision. Verify disconnected Watch behavior before merging.

## 3. Reduce measured work. Implemented with device verification open

- PERF-002 and PERF-003 require the same titles, raw membership and order. Aim for 30% lower medians with 100 shows and 1,000 Watch episodes. Neither change removes full sorted reloads on checkpoints.
- PERF-004 requires one name resolution per item, exact tie ordering and no persistent cache. Compare stored-title and unsorted input. The 100 ms interaction budget from [responsiveness guidance](https://developer.apple.com/documentation/xcode/improving-app-responsiveness) applies to actual main-thread work. An automation round trip includes waits.
- PERF-005 requires one loader invocation for twenty overlapping requests, retry on nil and no stale cover after switching or stopping. Do not change playback cadence or session behavior.

PERF-012 also belongs to the completed correctness work. A three-generation reproducer confirmed oscillating output. The regression includes withdrawal from an older file and preserves unrelated progress. Test real provider behavior separately in an isolated folder.

## 4. Resolve reliability risks. Implemented with device verification open

1. PERF-018 keeps fresh reads and the five-second limit. Repeat with 99 active shows, 948 tombstones and 53,944 episodes. Test a fresh alias, disappearance, tombstone, promotion and cancellation. Check the raw-string predicate on minimum OS and hardware before adoption.
2. PERF-010 and PERF-011 include controllable seek and transfer tests. Require no lost position or shared file after cancellation, restart or delayed completion. Verify real AVPlayer timing, OS download relaunch and paired listening progress separately.
3. PERF-007 through PERF-009 have explicit approval and regression tests. See the exact decisions below. Require fresh-store state, retry, honest announcements and no premature peer callback or file removal.

## 5. Reduce remaining costs. Measured paths implemented

PERF-013 through PERF-016 now limit repeated reads, preflight and row work. Keep the current event-driven badge, pagination and schema. Inspect allocations, energy, outbox behavior and UI responsiveness on devices. For 300 shows, time the first usable Inbox, Queue and Settings item against the 500 ms target. Capture PERF-006 with symbols. The prior busy stall is unassigned.

## 6. Accessibility and release gate. Open

PERF-017 still has three unsuppressed flags on iOS 27.2 and five on iOS 26.5. The [repeat captures](RESULTS.md#perf-017-follow-up-at-ddc84e26) place the contrast flags at the screen boundary. Verify focused-row visibility and heading readability on hardware. Follow the [physical test plan](VOICEOVER-TEST-PLAN.md). Require maintainer review, successful CI and physical acceptance. No merge or distribution.

## Michael’s approval decisions

Michael approved all three changes independently on December 11. The descriptions below compare the prior control with the approved behavior. Existing success timing and focus routines remain in place.

1. **PERF-007. Keep Done available during selection.** Previously the leading toolbar button disappeared when the filtered Inbox becomes empty. Offer the same native “Done” button whenever selecting, even at zero visible or selected rows. Keep the hint “Leaves selection mode” and the existing “Selection mode off” announcement on manual exit. Preserve the current focus target and exit routine. Outside selection, keep “Select” available only for a nonempty Inbox. Verify that the folder picker works again after exit.
2. **PERF-008. Announce only durable Played results.** Previously all three cases said “Marked 3 episodes as played”. Keep that exact phrase on full success. With two durable saves, say “Marked 2 of 3 episodes as played. 1 episode could not be saved.” With no saves, say “No episodes were marked as played. Please try again.” Inflect counts for other sizes. Keep one assertive announcement and existing selection exit and focus timing. Count only committed rows, preserve unrelated pending edits, retain Queue and sync rules, and defer cleanup until a successful commit and fresh shared-file and owner checks.
3. **PERF-009. Suppress Watch success on failed persistence.** The original injected failure posted “Added One to Play Next” and called the Queue peer handler. Keep success speech on commit. On save failure, replace the success with “Could not save this change. Please try again.” once and send no Queue success callback. Apply the same rule to “Added One to Play Later”, “Marked One played”, “Marked One unplayed”, “Removed One from Inbox”, “Removed One from Queue”, “Moved One up in Queue”, “Moved One down in Queue”, “Bookmarked at 1:02” and “Bookmark deleted”. “One” and “1:02” are fixture values. Keep silent paths silent. Isolate failed writes so later saves cannot publish them. Test retry plus a simultaneous unrelated edit, with no rollback of unrelated work.

Use a disposable store only. For each gate, run the named diagnostic in [results](RESULTS.md), then verify exact speech, focus and retry on authorized test hardware. A save failure injected before the framework call tests the error path. Disk exhaustion, cross-store partial commits and actual speech require separate verification.
