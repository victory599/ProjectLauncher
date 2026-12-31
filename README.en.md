# Project Launcher

[![简体中文](./.github/badges/zh-CN.svg)](./README.md) [![English](./.github/badges/en.svg)](./README.en.md)

A native macOS app for managing local development services in one window (SwiftUI + AppKit, zero third-party runtime dependencies). Organize frontend dev servers, Java apps, and CLI services by group with live starting/running status, sequential startup, isolated logs, and a collapsible sidebar.

![Project Launcher Main Window](./.github/screenshots/main-en.png)

## Highlights

- **Frontend & Java ready**: Pick a project folder or directly select a `.jar` file to auto-detect `java -jar`, Maven, Gradle, or pnpm/npm/yarn/bun commands.
- **Grouped cards & smooth drag-and-drop**: Live animated reordering within and across groups, plus one-click group start, restart, stop, and log clearing.
- **Live Starting → Running status & sequential startup**: Pulsing blue **Starting** indicator transitions to green **Running** once ready; launch groups concurrently or sequentially with HTTP, TCP port, log keyword, or auto-detected readiness checks.
- **Flexible sidebar**: Drag the split divider to resize freely, or collapse (`⌘\`) into a compact rail showing group initials and one-click start/stop toggles.
- **Per-service terminal & bilingual UI**: Isolated stdout/stderr console with ready/error highlighting and clickable local URLs; follows your macOS language by default with live **English / 简体中文** switching from the menu bar (**Project Launcher → Language / 语言**).

## Quick Start

Requires **macOS 14+** and **Xcode Command Line Tools** (with `swiftc`):

```sh
./build.sh
open "build/Project Launcher.app"
```

> The script applies an ad hoc signature and builds into `build/` (override with `BUILD_DIR`) without installing into `/Applications`.

## Usage

### Add a Service

1. Click **+** in the sidebar or on a group header, or press `⌘N`.
2. Choose a group, then click **Folder…** or **JAR…**:
   - Picking a folder auto-detects runnable `.jar` files, `pom.xml`, `build.gradle`, and `package.json`, pre-filling the best matching command.
   - Picking a `.jar` file automatically fills the working directory, service name, and `java -jar ...` command.
3. Customize the command freely or choose from the categorized **Presets** menu (*Detected in Folder* / *Java / Spring Boot* / *Frontend / Node.js*).

| Service | Working Directory | Example Command |
| --- | --- | --- |
| Order API | `~/Projects/shop/order` | `java -jar target/order-1.0.0.jar` |
| Admin Dashboard | `~/Projects/shop/admin` | `pnpm dev` |
| Admin Preview | `~/Projects/shop/admin` | `pnpm run preview --port 4174` |
| Docs | `~/Projects/docs` | `npm run dev -- --port 4000` |

> Service names must be unique. Multiple commands can share a directory as long as they use different ports when running concurrently.

### Groups, Reordering & Sidebar

- **Group controls**: Press `⇧⌘N` to create a group; click a group header to fold/unfold; the group toolbar provides **Start / Restart / Stop / Clear Group Logs**, with full actions in the `…` and right-click menus.
- **Ungrouped**: Built-in default group pinned at the bottom. Its name is locked and it cannot be deleted, though its launch mode and timeout can be edited.
- **Deletion**: Stopped services can be removed directly from the sidebar row, detail toolbar, or right-click menu. Deleting a custom group requires its services to be stopped first and **removes the group together with its services from the launcher** (project files on disk stay intact).
- **Live drag-and-drop**: Drag services or groups to smoothly preview and reorder in real time, including across groups or onto collapsed groups.
- **Resize & collapse**: Drag the vertical divider to resize the sidebar (double-click to reset); press `⌘\` or click the sidebar button to toggle the compact rail with group initial badges and one-click group start/stop.

![Collapsed Sidebar Rail](./.github/screenshots/collapsed-en.png)

### Startup Status, Group Launch & Readiness Checks

Groups progress independently, and **Start All** respects each group's launch mode:

| Mode | Best For | Behavior |
| --- | --- | --- |
| Concurrent (default) | Independent services | Launches services in list order without waiting; skips active services and continues if one fails |
| Sequential | Dependent services | Waits for each service to become ready before starting the next (default timeout 60s, configurable 1–3600s) |

**Readiness Check** drives both the **Starting → Running** transition and sequential startup order, and stops probing once ready:

| Check | Criteria |
| --- | --- |
| Auto-detect Local URL (default) | Detects a local URL from logs and waits for a `HEAD` 2xx/3xx response at `/` |
| HTTP Health Check | `GET` to a local HTTP/HTTPS endpoint (no redirects), expecting 2xx/3xx |
| Local TCP Port | Specified local TCP port accepts connections |
| Log Keyword | Current process output contains the exact case-sensitive string |
| Process Uptime | Process stays alive for 1 second |

- **Port priority**: Manually configured **Local TCP Port** or **HTTP Health Check** takes highest priority for display. Otherwise, the app extracts local URLs from logs or conservatively parses the first Spring Boot HTTP container port (`Tomcat / Undertow / Jetty`, including `context path`).
- **Failure recovery**: On early exit or timeout, sequential startup pauses while keeping already-started services alive. Use **Retry**, **Skip**, or **Cancel Remaining** from the group progress bar.

## Shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘N` | Add service |
| `⇧⌘N` | New group |
| `⌘R` | Start / stop selected service |
| `⌘\` | Collapse / expand sidebar |
| `⌘H` | Hide window (services keep running) |

## Local Data, Runtime & Tests

<details>
<summary>Expand technical details</summary>

- **Local data**: Saved to `~/Library/Application Support/ProjectLauncher/services.json` (plain text — do not store passwords or tokens in commands). Use **Project Launcher → Clear Local Data & Quit…** to stop launched services and clear all saved launcher data, language, and window preferences while keeping project files untouched.
- **Language switching**: Defaults to **Follow System** and can be switched anytime without restarting via **Project Launcher → Language / 语言**.
- **Runtime**: Runs commands via non-interactive `/bin/zsh -c` in the service directory, prepending common pnpm, NVM, Volta, Bun, and Homebrew paths. Sets pnpm's dependency check to warning mode for `pnpm dev`. Use foreground commands that do not require interactive input.
- **Processes & logs**: Stops managed process groups with `SIGTERM`, falling back to `SIGKILL` after 2.5 seconds. The read-only console retains roughly the latest 384–512 KiB per service in memory and clears on restart or quit.
- **Tests**:
  - `./test.sh`: Verifies config persistence, group CRUD/reordering, JAR import & project detection, Starting → Running transitions, port priority, localization switching, sequential launch recovery, and process cleanup.
  - `./test.sh --vite`: Also verifies local HTTP/TCP readiness probes and sequential startup/shutdown of two temporary Vite projects (requires Node.js, pnpm, npm, and Vite in `PATH`).

</details>
