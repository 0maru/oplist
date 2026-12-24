# Oplist

**Own PR List** is a native macOS app for keeping track of your GitHub pull requests across repositories. Check approvals and CI in a small window, then open a PR in your default browser. The list stays open and remembers your place in each saved search.

The interface is in Japanese. Oplist uses SwiftUI and AppKit, with no external Swift packages.

## Install on macOS

[Download Oplist.dmg](../../releases/latest/download/Oplist.dmg) · macOS 15 or later · Apple silicon and Intel

1. Open the disk image in Finder. Quit any running copy of Oplist, then drag **Oplist** to **Applications**.
2. Eject the disk image and open Oplist from Applications.
3. Oplist uses [GitHub CLI](https://cli.github.com/) for authentication. If you haven't signed in yet, install the CLI and run `gh auth login --hostname github.com` once. You can close the terminal afterwards.

The app is ad-hoc signed. It has no Developer ID signature or Apple notarization. If macOS cannot verify the developer, review [Apple's instructions](https://support.apple.com/102445) and proceed only if you trust the download.

To verify the download, save `Oplist.dmg.sha256` from the [same release](../../releases/latest) beside the disk image and run `shasum -a 256 -c Oplist.dmg.sha256` in that directory.

## Saved searches

Click the preset name or the **…** menu to add, edit, duplicate, or delete a preset. Each preset has a unique name and a [GitHub search query](https://docs.github.com/en/search-github/searching-on-github/searching-issues-and-pull-requests). The default search is

```text
is:pr author:@me state:open archived:false sort:created-desc
```

Oplist sends the query to GitHub unchanged. It keeps the result order, skips issues, and follows pagination up to the first 1,000 search results. Include `is:pr` to avoid spending that limit on issues.

The first five presets cover your own PRs. Three additional [review searches](https://docs.github.com/en/search-github/searching-on-github/searching-issues-and-pull-requests#search-by-pull-request-review-status-and-reviewer) are available by default.

| Preset | What it shows |
| --- | --- |
| レビュー依頼（自分宛て） | Open PRs awaiting your direct review, most recently updated first |
| レビュー依頼（チーム含む） | Open PRs awaiting review from you or one of your teams, most recently updated first |
| 変更依頼あり | Your open PRs with requested changes, newest first |

On upgrade, Oplist appends these presets once, preserving the current selection and skipping matching names or queries. Edit or delete them like any other preset, in the app or via MCP. Deleted presets stay deleted.

Click **リポジトリ別** or press ⌘G to group PRs by repository. Each header shows the owner, repository name, and number of matching PRs. Repositories appear in the order of their first match. PRs within each repository keep their GitHub order. Oplist remembers the layout and saves a separate scroll position for each layout in each preset.

Press ⌘F to filter the current results by title, repository, or PR number. Typing selects the first match, updates the counts, and hides empty groups. Clear the filter or press Esc to return to your previous place in the list.

- **Labels** appear below the PR title in both layouts. Each badge uses the label color from GitHub. Badges wrap on narrow windows. Hover over the row to read the full names.
- **Approve** counts reviewers whose latest decisive review is an approval. Hover over the count to see GitHub usernames and approval times, or click to keep the panel open. Select an entry marked ↗ to open that review on GitHub. An approval with no available author still counts and appears as **ユーザー不明**. Check the PR on GitHub for branch rules and the final merge decision.
- **CI** shows GitHub's combined status for the latest commit. Hover over the status to see individual checks, or click to keep the details open until you click outside. GitHub's `status:failure` search may match a different set of PRs.
- **Date** shows creation time by default and update time for `sort:updated-desc` or `sort:updated-asc`. Hover over a row to see both timestamps.

The **レビュー依頼中** section in the Approve panel lists outstanding GitHub review requests, even when the approval count is zero. Team requests appear once under the team's name. If someone with an existing approval has been asked to review again, their pending entry is marked **再依頼**. Pending requests never increase the approval count. Oplist loads up to 100 requests per PR and shows how many more are available on GitHub.

Approval, review request, and CI details load with the list. Hovering and clicking either indicator make no API requests. Press ⌘R for a fresh snapshot or Esc to close the panel. When the results are unchanged, the refresh time still advances and the list keeps its position.

Only the selected preset refreshes automatically. Use the bottom menu to turn polling off or set it to 1, 3, 5, or 15 minutes. The default is one minute after each request finishes. A failed refresh leaves the last successful results visible with an error message. The pin keeps the window above other windows.

### Changes since your last check

The first successful search sets a baseline for that preset. A blue dot marks a PR that joined the results or differs from its last acknowledged state. Hover over the dot for details, or click to keep the panel open. Click the blue count at the bottom to show only changed PRs. Click again to return to the full list.

Oplist compares approvals, outstanding review requests, requested changes, CI status, total comment count, draft status, and PR state. These values come from the list request. A change that reverts leaves no difference. Edits that keep the same comment count do not trigger a dot.

Open a PR from the list or choose **確認済みにする** in the panel or row menu to acknowledge it. **… → 表示中の変更をすべて確認済みにする** acknowledges the current filtered results. Hovering, refreshing, hiding the window and restarting the app preserve unacknowledged differences. Each preset tracks its own results. Changing its query resets its baseline. A PR that leaves the results and later returns counts as newly listed.

## Inspect CI

Failed checks appear first, followed by active jobs and other results. Each entry shows the job name and, when available, its workflow and a short message from the check provider. Choose **ログ** to open a GitHub Actions job, **詳細** for other GitHub details, or the displayed domain for an external CI provider. Only HTTPS links are available. The footer opens the PR's Checks tab.

The timestamp shows when the list last refreshed. The search query includes up to 100 checks per PR. If some checks are missing, the panel shows the displayed and total counts. The overall status still covers all checks. Oplist does not download log files.

## Label display rules

Choose **… → ラベルの表示ルール…** or open settings with ⌘, and click **表示ルールを編集…**. Click **ルールを追加**, type a label name or pick one from the current results, then choose the badge text and color. The preview shows the badge and the optional row highlight. For example, a rule for `needs-triage` can show an orange **Triage** badge.

Rules start empty and apply across all presets on this Mac. Matching uses the whole label name, ignoring case and surrounding whitespace. Each label can have one rule. When a PR matches several rules, the first enabled match wins. Use the arrows to set priority, the switch to pause a rule, and the pencil or trash button to edit or delete it.

Rules only affect the display. They never change approvals, CI, labels, or merge permissions. Check the PR on GitHub before merging.

## Keyboard controls

| Action | Shortcut |
| --- | --- |
| Show or hide Oplist while running | Control + Option + P |
| Toggle grouping by repository | ⌘G |
| Switch between the first nine presets | ⌘1 through ⌘9 |
| Select a PR and open it in the browser | ↑ or ↓, then Return |
| Filter locally by title, repository, or PR number | ⌘F |
| Close the filter or hide the window | Esc |
| Add or edit a preset | ⌘N or ⌘E |
| Refresh now | ⌘R |
| Open settings | ⌘, |
| Quit | ⌘Q |

To change the global shortcut, click the shortcut field in settings and press the new combination. Use Command, Control, or Option with another key, or use a function key. Press Escape to cancel or Delete to clear the shortcut. If registration fails, the old shortcut remains active.

The shortcut hides the window when it is visible, even if another app has focus. It brings the window forward when hidden, minimized, or fully covered. Closing the window hides the app. Use the shortcut or the Dock to bring it back. Oplist does not install a login item.

## Optional MCP integration

Launch Oplist, then click **MCP 接続設定をコピー** in settings to copy the JSON configuration for its current location. Add the configuration to a trusted MCP client. If you move the app, copy the configuration again.

For an installation in Applications, the configuration looks like this.

```json
{
  "mcpServers": {
    "oplist": {
      "command": "/Applications/Oplist.app/Contents/MacOS/Oplist",
      "args": ["--mcp"]
    }
  }
}
```

The client launches a [stdio MCP server](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports#stdio) that forwards requests to the running app through a local macOS message port. It does not open a listening network socket. Close any editing or settings sheet before asking MCP to make changes.

| Tool | Behavior |
| --- | --- |
| `list_presets` | Return preset IDs, names, queries, and selection state. |
| `add_preset`, `edit_preset` | Save and select a preset using `name` and `query`. Editing also requires `id`. |
| `select_preset`, `delete_preset` | Select or remove a local preset by `id`. |
| `get_settings` | Read the current preset, refresh interval, shortcut, window settings, `window_visible`, `group_by_repository`, last successful refresh, and result count. |
| `set_refresh_interval` | Set `seconds` to 0, 60, 180, 300, or 900. Zero turns polling off. |
| `set_shortcut` | Set `shortcut` to a combination such as `Ctrl+Option+P` or to `off`. |
| `set_window_pinned`, `set_query_visible` | Set `enabled` to true or false. |
| `set_group_by_repository` | Set `enabled` to true for repository sections or false for a flat list. |
| `list_label_rules` | Return rule IDs and settings in priority order. |
| `add_label_rule` | Append a rule with `label` and `text` (up to 40 characters). Optional fields are `color` (blue, green, orange, red, purple, or teal), `highlight`, and `enabled`. Defaults are blue, true, and true. |
| `edit_label_rule` | Send `id` and the fields to change. Set `highlight` to false for a badge only. |
| `move_label_rule` | Move a rule by `id` to a one-based `position`. Position 1 has the highest priority. |
| `delete_label_rule` | Remove one local display rule by `id`. |
| `refresh` | Request an immediate refresh. Check `get_settings` for completion. |

## Data and privacy

GitHub CLI handles authentication. Oplist does not store tokens or write to GitHub. Presets, label rules, per-preset scroll anchors, window position, and preferences are saved locally in macOS user defaults.

Oplist also stores a compact comparison baseline in user defaults for the PRs in each preset's latest successful search. It includes GitHub node IDs, counts, status values, and fingerprints of approvals and review requests. It omits titles, URLs, comment bodies, and reviewer names. Deleting a preset removes its baseline.

Clients connected to MCP can read saved queries and label rules and change local settings. These settings may include private names. Keep local configuration out of source control. MCP does not return PR content, diffs, or credentials.

## Development

With Xcode and Swift 6 installed, run `./Scripts/build-app.sh` to build `dist/Oplist.app` for your Mac. Run `./Scripts/build-dmg.sh` to build a Universal disk image and its SHA-256 checksum. The script mounts the image read-only and checks both architectures, the app signature, the Applications shortcut and the MCP version.

Open `Package.swift` in Xcode or run `swift test` for the offline tests. To include read-only searches using the signed-in GitHub account, run `OPLIST_LIVE_TEST=1 swift test`. Quit other copies of Oplist before testing the global shortcut.

### Publish a release

Update `CFBundleShortVersionString` and increment `CFBundleVersion` in `Scripts/Info.plist`. Once the change is on `main`, choose **Actions → Release → Run workflow** on `main`. The workflow creates a tag such as `v1.2.3` at the tested commit. Pushing a matching version tag directly also triggers the workflow.

The macOS job runs the offline tests, builds the DMG, and verifies its contents. A separate job checks the downloaded artifact and publishes `Oplist.dmg` and `Oplist.dmg.sha256` to GitHub Releases. Only that job has repository write access. The workflow uses the built-in GitHub token and needs no personal credentials.
