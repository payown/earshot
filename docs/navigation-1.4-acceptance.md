# Navigation Preview • January 1.4 planning

Baseline 1.3.2 (374), released tree at `a7917dbc`. This is a local development plan. All seven GitHub issues were open on December 31. Keep the compilation gate and device-local opt-in. Verify the legacy five tabs with the preview off.

| Request | Implementation and evidence | Remaining acceptance |
| --- | --- | --- |
| [1130 • Bottom tabs](https://github.com/payown/earshot/issues/1130) | Manage Tabs supports horizontal moves, pin, unpin and restore. Library stays pinned and Navigate stays last. Personal Audio is available. Earlier simulator checks covered persistence and editor focus. | Direct native-tab movement remains open. On a phone swap pins, relaunch, test repeated edge moves, badges, Settings access and unchanged media. Favorites lacks a standalone route. |
| [1131 • Tab actions](https://github.com/payown/earshot/issues/1131) | Navigate rows expose actions. Earlier public native tab experiments did not reliably expose Search Podcasts to VoiceOver. | Verify actions on an unselected native tab while preserving selection, normal double-tap and focus. No bulk controls added. Require state, confirmation, cancellation and recovery checks before adding them. |
| [1132 • Discover and Now Playing](https://github.com/payown/earshot/issues/1132) | Preview pins Discover by default. Earlier simulator checks covered search, feed entry and returning to results. | Check actual device Back and scrub separately. Optional Now Playing still needs the existing player, empty state, notes, controls and no autoplay. Leave it unpinned by default. |
| [1133 • Navigate](https://github.com/payown/earshot/issues/1133) | Manage Navigate orders the list independently of pins. Settings opens both editors. This branch adds per-row ordering for Discover, Downloads and Settings. | Check actual rotor order after pin changes and relaunch. Download Settings opens preferences. Pause and Resume sharing a slot, retry and removal remain unimplemented. The optional pinned filter is deferred. |
| [1134 • Personal pins](https://github.com/payown/earshot/issues/1134) | Built-in destinations only. | Start with shows and folders. Require stable IDs, rename, missing destination recovery, full-bar choices and non-destructive removal. Specific episodes are optional. |
| [1135 • Listening Places](https://github.com/payown/earshot/issues/1135) | Sharing preferences exist. Named place navigation is a separate requirement. | Confirm the list and individual place routes before exposing either. Test rename, missing targets, retained progress and no playback or consent changes. |
| [1136 • Unexpected autoplay](https://github.com/payown/earshot/issues/1136) | Separate regression. Earlier simulator probe did not reproduce the report. | With unrelated audio playing, open an unfollowed result, return, follow without refreshing and activate the same show. Confirm details open and the original audio continues. Keep open pending device evidence. |

## Listener check for action order

1. Enable Navigation Preview. Open Settings → Navigate Actions → Downloads. Move Manage Navigate above Download Settings.
2. Relaunch and use the Downloads row in Navigate. Compare the Actions rotor and long-press menu. Open Download Settings and return. Ordinary activation should still open Downloads.
3. Pin, move and unpin Downloads. Verify that its order survives and the Discover and Settings orders are unchanged. Restore Default Actions in Downloads and verify only that list resets.
4. Check rapid actions, focus and next swipe during refresh and playback. Repeat with VoiceOver off. Never infer physical rotor order from the accessibility tree alone.

See [earlier acceptance evidence](navigation-issue-checks.md) and [simulator setup](navigation-preview.md). The next native experiment needs direct action selection on a phone before considering any replacement for system tabs.
