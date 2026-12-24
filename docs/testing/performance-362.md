# 362 incremental performance work

Local candidate based on 1.3.2 (361), 5ad820cb0563fe786db9f8a812beda22ad0850e5. See [the 361 audit](refresh-audit-361.md) for the original refresh sequence, component controls and limitations. Keep the shipping data model, migration routes, launch paths, playback, sync and accessibility contract. No production stores, external distribution or device installation.

## Plan and decision gates

1. Compare the 361 per-show count predicate with alternatives on the same durable fixture. Keep counts exact including zero, retain unknown rows, cancel superseded work, and test stale publication, selection and focus separately. Measure Library entry independently from worker duration.
2. Verify the two Inbox membership checks have identical inputs in both scopes. Preserve deletion safety, exclusion before property access, detail return, search and loading limits.
3. Trace automatic Queue downloads with opt-in enabled. An awaited refresh handoff and an observer must not lose downloads when using separate managers or when a user edits the Queue.
4. Separate refresh status from content signals. Check the no-change case against failed-feed recovery, eligibility, CloudKit and subscriptions before suppressing any signal.
5. Measure Discover at 25, 50 and 100 results. Preserve ordering, pagination, retry, subscription state, rotor actions and return focus.

Isolate proven changes. Record negative results. Run regression and simulator accessibility gates. A scheduling gap, a focus event, an announcement request and actual audible speech are four different observations.
