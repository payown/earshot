# Engineering readiness

**Ready for code review and isolated developer testing. Hold the PR and release.** The changes are on `codex/earshot-optimization-audit-20261211` from `978d6b620b77102ff155d8e6958ef673baf0714c`. They preserve the model schema, sync payloads, playback cadence, native controls, focus targets and rotor order. Simulator results cannot certify spoken behavior or device performance.

## Findings and decisions

Of 18 findings, none are P0, 11 are P1, seven are P2 and none are P3. Sixteen findings are addressed in code for the measured or reproduced cases. Two remain open. PERF-006 lacks a cause and PERF-017 has three automated flags on iOS 27.2 and five on iOS 26.5. These overlap across runtimes. Michael approved the three scoped changes to Done availability, partial Played feedback and failed Watch save feedback. No further wording changes are authorized. The [register](AUDIT.md) distinguishes measured scope from remaining risks.

## Required before a PR

1. Resolve the Library audit issues on both runtimes by verifying maximum text size, increased contrast and the last visible row above the tab bar. Require an explicit accessibility decision on any remaining automated flag. Keep tests unsuppressed.
2. Repeat the five-second projection check and symbolicate PERF-006 under load on supported test hardware. Confirm first usable Inbox, Queue and Settings controls at 300 shows. The phone test delay and original navigation stall have different evidence.
3. Complete the [physical VoiceOver checks](VOICEOVER-TEST-PLAN.md) and repository review. Prioritize disconnected Queue removal, intentional zero, rapid pause and retry, saved feedback, corrected enclosure ownership, GUID collisions and the 30-minute combined workload. Run the current predicate, retention, cancellation and rollback checks on minimum supported OS versions.
4. Run CI after review and investigate the intermittent UI failures in [results](RESULTS.md). Split review at `3e6ef2c36564754d37831a11a58e12b65682d28f`. The initial range changes 1,026 lines and is backed up on `codex/earshot-optimization-audit-20261211-phase1`. Review the follow-up separately once its base is accepted into main. Do not submit the combined range as a single PR. Assign eventual drafts against main to @payown.

No distribution, merge, App Store changes, primary checkout changes or real-device installation. The branch’s unchanged project metadata is not a recommendation to distribute that version.

## Engineering health

**76 of 100, provisional. Overall confidence is moderate for the measured paths and low for device experience.** This assessment weighs the evidence in [results](RESULTS.md). It reflects engineering judgment about the branch.

- Performance and scalability, 18 of 25. Large speedups in two measured sort workloads and on Watch. A navigation stall, costly reconciliation and missing physical frame data limit confidence.
- Accessibility, 17 of 25. The full Library title fits in eight comparisons and the selection exit is retained. Open Library audit flags and variable automation results limit confidence. Hands-on testing is pending.
- Reliability and data integrity, 17 of 20. Fresh-context conflict, failed-save, media ownership and offline checks exercised real repositories. OS transfer recovery and cross-device timing remain open.
- Concurrency safety, 8 of 10. Strict Swift 6 builds and generation checks survived cancellation tests. Live seek timing and existing isolation warnings remain.
- Resource efficiency, 8 of 10. Fewer artwork loads, sorted reloads and preflight visits, with lower sort CPU time. No sustained energy, leak or mixed-load evidence.
- Maintainability and coverage, 8 of 10. Broad unit coverage, repeatable synthetic fixtures and small reversible changes. Large services, opt-in tests and outstanding warning cleanup remain.
