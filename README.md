<div align="center">
  <img src="docs/icon.png" width="112" alt="Glancelane icon">
  <h1>Glancelane</h1>
  <p><b>Your GitLab projects, issue boards and merge requests in a native Apple widget.</b></p>
  <p>Mac · iPhone · iPad · Apple Watch</p>
  <p>English · <a href="README.pt-BR.md">Português</a></p>
</div>

![Moving issues between lanes by dragging them](docs/board.gif)

*Glance* + *lane*: see where the work stands, and move it, without opening the browser.

## What it does

- **Projects** from every GitLab account you add, with a count of merge requests that need you.
- **Issue board** with your project's own lanes. Drag cards in the app, or move them with a tap in the widget.
- **Merge requests** grouped like GitLab's own page. Red means changes were requested, orange means a reviewer commented.
- **Filters** by assignee, author, label and milestone, plus text search in the app.
- **Notifications** when someone comments on your issues and merge requests, or assigns an issue to one of your accounts.
- **Desktop panel** on the Mac: a widget-like panel that accepts dragging and scrolling.
- **Apple Watch** app with projects, board and merge requests. Turn the Digital Crown to switch screens and tap an issue to move it. Complications count the merge requests that need you.
- **Any GitLab over HTTPS**: gitlab.com or self-managed, several accounts at once.

The interface is currently in Brazilian Portuguese.

## Screenshots

| Filter and move issues without opening the app | Merge requests waiting for you |
| --- | --- |
| <img src="docs/widget.gif" width="380" alt="Filtering by label and moving an issue in the widget layout"> | <img src="docs/merge-requests.png" width="520" alt="Merge requests grouped by status"> |

Every size reorganizes its content, in light and dark:

![Widgets in small, large and extra large sizes](docs/widgets.png)

![Choosing filters in the widget](docs/filters.png)

All images use the sample data that ships with the app.

## Built with

| Technology | Used for |
| --- | --- |
| **SwiftUI** | One set of views shared by the app, the widgets and the desktop panel |
| **WidgetKit** | Home Screen and desktop widgets in every size |
| **App Intents** | Buttons that act inside the widget, and per-widget options |
| **UserNotifications and BackgroundTasks** | Alerts, and background checks on iPhone and iPad |
| **Swift Concurrency** | `async`/`await` networking and refresh |
| **AppKit and UIKit** | The desktop panel and the press-and-drag gesture |
| **WatchConnectivity** | Sending accounts from the iPhone to the Watch |
| **Keychain and App Groups** | Token storage, and data shared between app and widget |
| **Liquid Glass** | Controls on OS 26 and later, with a fallback for older versions |

There are no third-party dependencies.

## Getting started

You need Xcode 16 or later, and iOS/iPadOS 17, macOS 14 or watchOS 10 or later.

1. Clone the repository and create your local settings, which Git ignores:

   ```sh
   cp Config/Local.example.xcconfig Config/Local.xcconfig
   ```

2. In `Config/Local.xcconfig`, set `DEVELOPMENT_TEAM` to your Team ID and `BUNDLE_PREFIX` to an identifier of your own, such as `com.yourname`.
3. Open `Glancelane.xcodeproj` and run the **Glancelane** scheme.
4. Add the **Board e MRs** widget to your desktop or Home Screen.

Without an account, everything runs on sample data.

### Installing on Apple Watch

1. Turn on **Developer Mode** on the watch, in **Settings > Privacy & Security**.
2. In Xcode, run the **GlancelaneWatch** scheme on your watch. Keep the watch unlocked and close to the Mac: the first time, Xcode copies support files, which can take several minutes.
3. Open Glancelane on the iPhone, then tap **Buscar contas do iPhone** (Get accounts from iPhone) on the watch.

With a free Apple account, the iPhone's Watch app can't install it, so use Xcode as above. Apps signed with a free account also expire after 7 days.

### Connecting GitLab

In **Contas** (Accounts), enter the server and a personal access token. The link on that screen opens GitLab's token page with the `api` scope selected, which is required to move issues.

The token is stored in the Keychain and sent only to that account's server.

## Good to know

- Apple allows only buttons and toggles inside widgets, so dragging and scrolling work in the app and in the Mac panel.
- To swipe between screens on iPhone or iPad, add three widgets of the same size, pick a different **Tela** (screen) for each in **Edit Widget**, and stack them.
- Notifications cover issues and merge requests where you are the author or assignee, plus merge requests you review. Your own comments don't alert you. Turn them off in **Contas** (Accounts).
- There is no push server: the app asks GitLab every 2 minutes while it is open. On the Mac it keeps checking with the window closed, until you quit it. On iPhone and iPad, the system decides when to check in the background, so alerts can take a while.
- To show the Mac panel, turn on **Mostrar na mesa** in the app. Drag its title or edges to move it, and right-click to resize or remove it.
- Widgets ask for new data every 30 minutes, but the system decides when. The refresh button fetches right away.
- The board shown is the first one with lists in the project or its parent group, and only label lists appear.
- Large projects load up to 200 open issues, up to 200 more of yours, and the 20 most recently closed.
- The Apple Watch app works on a physical watch, tested on an Apple Watch SE with watchOS 26.

## Development

```sh
swift test          # board, filter, merge request, link and notification rules
xcodegen generate   # only after adding files or changing project.yml
```

| Folder | Contents |
| --- | --- |
| `Shared` | Models, GitLab client, state and actions |
| `UI` | Views used by the app and the widgets |
| `App`, `Widget`, `Watch` | Entry points for each target |
| `Tests` | Unit tests |

## License

[MIT](LICENSE). Independent project, not affiliated with GitLab Inc.
