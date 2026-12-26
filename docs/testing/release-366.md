# Earshot 1.3.2 (366) TestFlight

[What to try](366-tester-notes.md) and [complete TestFlight notes including Chapter 144](../kashe.md). The last section after the separator in the story file is the en-US payload. Confirm the build on each tester group separately. The archive itself cannot establish availability or delivery of a notification.

## Release inputs

- The previous [signed 362](release-362.md) came from `0b5107c4e1da62b126bcff4459885dda25fa5ec7`. Verified its source tree, retained IPA checksum, Apple build ID, approved status, both groups and matching notes. Main `851b39be` includes the additional [dismissal retry repair](inbox-rollback-362.md) from #1141 and #1140. That is the only app difference between signed 362 and the starting main.
- Build 365 was a development preview only. The tester confirmed the library looked normal and Inbox felt much faster during an active refresh. The completion announcement can still compete with a label. This result does not settle the separate AirPods stop, intermittent freeze or reverse Headings reports.
- App Store Connect showed 362 as latest, with neither 365 nor 366 in any processing state. Use 366 to distinguish TestFlight from the local preview. The archive used a clean [008fefc7](https://github.com/payown/earshot/commit/008fefc7238ace99d6cbf8f5dafbf28be319fbe5), tree `c52980a8ab101ae8ca4ac18af4111f0ad73f9163`. [Swift CI on that commit](https://github.com/payown/earshot/actions/runs/51905072083) is separate from the PR check and the main run.
- Product commits in order were `0e6d55a3`, `ccf64791`, `bda8366a`, `ded901fb` and `5684c80f`. Their copies on the review branch preserve the same app, test, project, configuration and Watch files. Compare with `git diff 008fefc7 HEAD -- Earshot EarshotTests EarshotUITests EarshotWatch EarshotWatchTests EarshotWatchUITests EarshotWatchWidgets Earshot.xcodeproj project.yml config` at integration.
- Xcode 27.2 (27B52), Earshot.xcodeproj, Earshot scheme, Release, generic iOS, automatic signing, existing team, NavigationPreview.xcconfig, CURRENT_PROJECT_VERSION=366 and MARKETING_VERSION=1.3.2. Same explicit overrides and App Store Connect export options as 362. No project bump, migration, entitlement change or change to the opt-in default.
- Exported IPA SHA-256 `050b021d2c90d02812af6d201317a6070dd130b3609808678afbdeae571ec3bd`. Both archive and unpacked IPA passed deep strict signature checks. The iOS app, embedded Watch app and widget matched 362's corresponding signed entitlements, identifiers and minimum versions. Distribution profiles were current with no device list, debugging disabled, production iCloud on phone and Watch, production push on phone and the shared Watch group on Watch and widget. Non-exempt encryption declared false. Confirmed the navigation flag and checked for test-only markers.

## Reproduction

The [complete diagnostic checkout](https://github.com/payown/earshot/tree/008fefc7238ace99d6cbf8f5dafbf28be319fbe5) preserves all disposable scripts outside the review diff. Use a fresh linked worktree at that commit for the final candidate, with the earlier commits specified in the historical reports for each comparison. Never run the fixtures against personal data.

1. [Playback and cold Inbox](post-362-audit.md) and [physical checks](post-362-device.md).
2. [Refresh and foreground return](refresh-363.md) and [download policy experiments](refresh-363-interaction.md).
3. [Hidden Inbox and tab work](active-364.md) and [rapid Inbox traversal during reconciliation](inbox-364-reconciliation.md). The latter records 3,090 unit cases with 35 skips and no failures, three additional opt-in checks, 10 selected UI passes, and all six synthetic traversal runs. The earlier 20 native accessibility audit findings remain separate.

For a separately authorized rollback, use the reconciled 362 base with the retry repair, matching signing and configuration, a fresh build number and the usual checks. Never erase a listener's library. No database rollback is required.
