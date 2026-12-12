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

## 4. Resolve reliability risks. Open

1. Address PERF-018 by timing the per-feed locked reads on the disposable disk fixture. Keep the five-second assertion. Test against simultaneous subscription removal before considering a faster read.
2. PERF-010 and PERF-011 need controllable seek and transfer boundaries before any write or cleanup change. Require no lost position, media or shared file after cancellation, restart or stale completion.
3. PERF-007 through PERF-009 need Michael's sign-off for Done availability and revised spoken outcomes. First add empty-scope and failed-save tests. Verify durable changes, coalesced notifications, no duplicate sync, preserved shared audio and correct count before changing feedback. These are three protected proposals.

## 5. Profile remaining costs. Open

Capture PERF-006 on device, then investigate PERF-013 through PERF-016 with call counts and allocations. For 300 shows, aim for under 500 ms from action to usable Inbox, Queue and Settings. Confirm a meaningful reduction in repeated work with no increase in energy, memory growth or background traffic. Keep the current event-driven badge, pagination and schema. Do not infer the cause of a hang from a nearby signpost.

## 6. Accessibility and release gate. Open

Resolve PERF-017 with targeted inspection. Follow the [physical test plan](VOICEOVER-TEST-PLAN.md). Require a clean candidate verification, maintainer review, successful CI and physical acceptance. No approval to merge, distribute or edit protected behavior is implied.
