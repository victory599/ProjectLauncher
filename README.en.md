# Project Launcher

[![简体中文](./.github/badges/zh-CN.svg)](./README.md) [![English](./.github/badges/en.svg)](./README.en.md)

Project Launcher is a macOS app for running local development services in one window. Group frontend dev servers, Java applications, and other command-line services by project, start them together or in sequence, and follow the output of each process.

The first time you open the app, the service list is empty. On subsequent launches, the app restores your list and waits for you to start the services.

The interface is in Simplified Chinese. This guide includes the Chinese labels for key controls.

## Add a service

1. Click **Add Service** (添加服务) or the **+** button in the sidebar, or press **⌘N**.
2. Choose a group and select the directory where the command should run. If you leave the name blank, choosing a folder fills in its name. You can change it to make the service easier to identify.
3. Enter the full startup command in **启动命令**. The default is `pnpm dev`. You can also pick a command from **常用命令** and add your own arguments.
4. Click **Add** (添加) to save the service, then click the play button beside its name to start it.

Each service has its own working directory and command. For example, a local shop project might use these four entries.

| Service | Working directory | Startup command |
| --- | --- | --- |
| Local API | `~/Projects/shop/api` | `java -jar server.jar` |
| Admin dashboard | `~/Projects/shop/admin` | `pnpm dev` |
| Admin preview | `~/Projects/shop/admin` | `pnpm run preview --port 4174` |
| Documentation | `~/Projects/docs` | `npm run dev -- --port 4000` |

Give each service a unique name. You can run different commands in the same directory. If two services run at the same time, make sure they listen on different ports.

## Organize groups and services

- Click the folder icon with a plus sign in the sidebar or press **⇧⌘N** to create a group. Click the group name to collapse or expand it. The count shows how many services are running out of the group total.
- Click the startup mode under the group name or choose **… → 分组设置** to rename the group, change its startup mode, or set a timeout. Deleting a group moves its services to **Ungrouped** (未分组) at the bottom of the list. Running processes and their logs stay intact.
- Drag the six-dot handle to reorder groups or services. Drop a service above or below another service to set its position, or onto a group header to append it to that group. You can also right-click a service and choose **Move Up** (上移), **Move Down** (下移), or **Move to Group** (移到分组).
- The app saves the order, group membership, and collapsed state automatically. Moving a service leaves its project files and running process untouched. To change a group’s membership or order during sequential startup, cancel the remaining startup steps first.

## Start a group

The three controls in a group header, from left to right, start, restart, and stop the group. Restart waits for the group’s existing processes to exit before starting the services again. Groups run independently. **Start All** (全部启动) respects each group’s startup mode.

| Mode | Best for | Behavior |
| --- | --- | --- |
| Concurrent (异步启动, default) | Independent services | Launches commands in list order without waiting for readiness. Skips running services and continues if one fails. |
| Sequential (顺序启动) | Services with dependencies | Waits for each service to become ready. Skips services already marked ready and checks existing processes without starting duplicates. The timeout defaults to 60 seconds per service and can be set from 1 to 3,600 seconds. |

Choose a readiness check when adding or editing a service. Checks run only during sequential startup and stop once the service is ready.

| Readiness check | What counts as ready |
| --- | --- |
| Detect local URL (自动识别本地地址, default) | The app finds a local URL in the output and receives a 2xx or 3xx response to a `HEAD` request at the root path. |
| HTTP health check (HTTP 健康检查) | A `GET` request to the specified local HTTP or HTTPS endpoint returns 2xx or 3xx. The app does not follow redirects. |
| Local port (本机端口) | The specified local TCP port accepts a connection. Make sure another process is not already listening on that port. |
| Log keyword (日志关键字) | The output of the current process contains the exact, case-sensitive text. This works well for Java services with a distinct startup message. |
| Process uptime (进程持续运行) | The process stays alive for one second. Use this only when you do not need to verify that the service can handle requests. |

For example, to start a Java API before an admin dashboard, drag the API above the dashboard. Set the API’s readiness check to its local health endpoint or a keyword from its startup log. Keep automatic URL detection for the dashboard and select sequential startup for the group.

If a service exits before it is ready or the check times out, the group pauses. Earlier services keep running, and a timeout leaves the current process running too. Click the service name in the progress panel to inspect its logs.

- **Retry** (重试) checks the running process again or starts it again if it has exited.
- **Skip** (跳过) moves on to the next service. **Cancel Remaining** (取消后续启动) leaves running processes in place.
- **Stop Group** (停止本组) cancels the queue and stops the group’s processes. **Stop All** (全部停止) stops all services and cancels every group’s queue.

## Everyday controls

- Select a service in the sidebar to view its logs while the others keep running. Press **⌘R** to start or stop the selected service. **Start All** skips services that are already running.
- **Running** (运行中) means the process has started. When a local URL appears in the output, click the link next to the working directory to open it in your browser. The link uses the port reported by the service.
- Stop a service and click the pencil icon to edit its name, directory, or command, or to remove it. Removing an entry leaves the project files intact.
- Services keep running when you minimize the window or hide the app with **⌘H**. If you close the window or quit while services are running, the app asks whether to stop them and exit.
- The console combines standard output and standard error. You can select, copy, or clear text and toggle automatic scrolling. The app keeps roughly the latest 384–512 KiB per service in memory. Restarting a service clears its output. Quitting clears all output.

## Local data

The first time you save a service or group, the app creates `~/Library/Application Support/ProjectLauncher/services.json`. Older configuration files containing a list of services load into **Ungrouped** in their original order. The app writes the new format on your next edit. It removes the file when the service list is empty and group settings are back at their defaults.

To reset the app, choose **项目启动器 → 清除本机数据并退出…** and confirm. The app stops the services it started, clears saved groups, service configurations, and window settings, then quits. Project directories, dependencies, and project caches stay intact.

**Commands are stored in plain text.** Keep passwords and tokens out of them. Only run projects and commands you trust.

## Runtime environment

Project Launcher runs commands in the selected directory using a non-interactive `/bin/zsh -c` shell. Install the runtimes, package managers, and project dependencies you need first. The app adds common executable directories for pnpm, NVM, Volta, Bun, and Homebrew to `PATH`. If a command relies on interactive shell aliases or environment variables, use the executable’s absolute path or set the required variables in the command.

For `pnpm dev`, the app sets pnpm’s dependency check to warning mode for that process. The project’s own settings still control the listening address, proxy, and whether to open a browser automatically.

The app manages only process groups it starts. When stopped, a group receives `SIGTERM`. After 2.5 seconds, any remaining processes in that group receive `SIGKILL`. The console is read-only. Use long-running foreground commands that do not prompt for input or detach into the background.

## Build and test

You need macOS 14 or later and the Xcode Command Line Tools with the Swift compiler. The app uses SwiftUI and AppKit and has no third-party runtime dependencies.

Run these commands from the repository root. The app bundle uses its Chinese name on disk.

```sh
./build.sh
open build/项目启动器.app
```

The bundle identifier is `local.projectlauncher` and the executable is `ProjectLauncher`. The build script applies an ad hoc signature and leaves the app in the build directory. Set `BUILD_DIR` to use another output directory.

Run `./test.sh` to check configuration compatibility, group ordering, startup queues, failure recovery, logging, and process management.

If Node.js, pnpm, npm, and Vite are on your `PATH`, run `./test.sh --vite` as well. It tests local HTTP and TCP readiness, creates two temporary projects, and runs `pnpm dev` and `npm run dev` on loopback addresses. It checks that the services become ready in sequence and release their ports when stopped.
