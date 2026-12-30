# Task Center

**CPU • GPU • RAM • Disk I/O • Network • Top consumers • End task**

Task Center is a task manager plugin for
[Serpantinum](https://serpantinum.dev). It adds a compact button to the bar;
clicking it opens a native popup with live system totals and a sortable list of
the top resource-consuming processes, with a quick **End** button on every row.

![Task Center popup](preview.png)

English | [Russian](README.ru.md)

## Contents

- [Features](#features)
- [Requirements](#requirements)
- [Installation](#installation)
- [Settings](#settings)
- [Permissions and privacy](#permissions-and-privacy)
- [How it works](#how-it-works)
- [Limitations](#limitations)
- [Troubleshooting](#troubleshooting)
- [Development](#development)
- [License and credits](#license-and-credits)

## Features

- **Bar button** in three native styles: **Button** (neutral Volume-like pill
  with an icon and the **Tasks** label), **Active button** (the same pill in
  the theme accent colour) and **Icon** (icon only). Pick a variant when
  adding the module in **Settings → Bar**. The **Show text on bar button**
  plugin setting turns the Button label on or off — when off, the button
  becomes a compact icon-only pill; on vertical bars the pill is always
  icon-only. Clicking the button opens the Task Center popup anchored under
  the bar; clicking it again closes it.
- **Live totals**: compact single-line CPU, GPU, RAM, Disk and Net summary
  cards, updated automatically while the popup is open. The optional second
  line (**Show summary details**) shows CPU frequency (`current / max`), GPU
  video memory (`used / total`), RAM (`used / total`), disk read/write rates
  and network receive/transmit rates.
- **Process table** with pretty pill column headers (**CPU**, **GPU**, **RAM**,
  **Disk I/O**, **Network**) and alternating row backgrounds like the SMART
  table (can be turned off in settings). Click a header to sort by it, click
  again to reverse the order; the default column and direction are
  configurable. Colour changes across column headers, summary values and
  buttons are smoothly animated; the row hover highlight is instantaneous so
  moving the pointer between rows never flickers.
- **Column filters**: right-click a column header to toggle a filter that
  keeps only processes with activity in that column (for example, GPU or
  Network); filters combine and a filtered column stays highlighted. A
  **Clear filters** button appears when nothing matches.
- **Top consumers first**: highest values appear at the top, so the heaviest
  processes are always immediately visible; scroll the list for the rest.
- **End task** button on each row with an optional two-step confirmation
  (**End** → **Confirm?**). Sends `SIGTERM`, waits briefly, then uses `SIGKILL`
  if the process is still alive. Errors such as insufficient permissions are
  shown in the popup. Rows stay stable across refreshes while hovered, so the
  list does not flicker under the pointer.
- Clean loading, empty, filter-empty, permission-required and error states.
- English and Russian translations.
- Eight persistent plugin settings for the bar button label, sorting
  defaults, refresh interval in milliseconds and popup contents.

## Requirements

- Serpantinum **2.8.3** or newer (plugin API 1, `PluginMain`, `BarFace` and
  popup support).
- `python3` (standard library only) — the only program Task Center runs.
  No `ss`/`iproute2`, `nvidia-smi` or other external utilities are needed,
  and there is no dependency install card or dialog.
- Network per process: Linux `sock_diag` netlink (`NETLINK_SOCK_DIAG`) TCP
  byte counters with inode → PID mapping from `/proc/<pid>/fd`, without `ss`.
- GPU support:
  - per-process usage: Linux DRM `fdinfo` engine counters (`drm-engine-*`,
    for example AMD `amdgpu`, Intel `i915`/`xe`); when the driver exposes
    them, overall GPU load can also be derived from them;
  - overall load: `/sys/class/drm/card*/device/gpu_busy_percent`, or NVML
    through `libnvidia-ml.so.1` (the NVIDIA driver library, loaded via
    `ctypes`) when present;
  - video memory: DRM sysfs `mem_info_vram_used` / `mem_info_vram_total`, or
    NVML; without data the GPU description shows `—`.
  When the driver exposes no GPU counters at all, GPU shows `—`; everything
  else keeps working.
- CPU frequency comes from cpufreq sysfs (`scaling_cur_freq` /
  `cpuinfo_max_freq`) with a `/proc/cpuinfo` fallback.
- No root privileges and no extra Python packages are needed.

## Installation

1. Install the plugin (marketplace, folder or `serpantinum plugin link`).
2. Grant the `exec` permission when Serpantinum asks for it.
3. Open **Settings → Bar**, find **Task Center: Task Center** and add it to the
   bar (choose the Button, Active button or Icon variant).
4. In **Settings → Plugins → Task Center**, enable or disable **Show text on
   bar button** to choose between the labelled pill and a compact icon-only
   button.
5. Click the new bar button to open the task manager.

```bash
serpantinum plugin install nathant.task-center
serpantinum plugin validate .
```

Directly from this repository (unchecked):

```bash
serpantinum plugin install Nathant16/serpantinum-task-center
```

## Settings

**Settings → Plugins → Task Center**:

| Key | Default | Meaning |
| --- | --- | --- |
| `default_sort` | `cpu` | Column used when the popup opens: CPU, GPU, RAM, Disk or Net. |
| `sort_descending` | `true` | Largest values first; clicking a column header reverses the order. |
| `refresh_interval_ms` | `1500` | Milliseconds between snapshots while the popup is open (500–10000 ms, step 100 ms). |
| `bar_show_text` | `true` | Show the Tasks label next to the icon on the Button bar styles; turn off for a compact icon-only pill. |
| `show_summary` | `true` | Show the CPU / GPU / RAM / Disk / Net summary cards above the table. Turning it off gives the list more rows. |
| `show_summary_details` | `false` | Show the second line under the summary values (CPU frequency, GPU video memory, RAM used/total, disk and network rates). |
| `alternate_rows` | `true` | Highlight every second process row like the SMART attributes table. |
| `confirm_end` | `true` | Require a second click on the End button before terminating a process. |

Settings are stored by Serpantinum in the shell configuration under
`plugins["nathant.task-center"].settings`, persist between sessions and apply
to an open popup live. A legacy `refresh_interval` value in seconds is
migrated to milliseconds automatically.

## Permissions and privacy

| Permission | Why it is needed |
| --- | --- |
| `exec` | Runs `python3 helper/taskcenter_helper.py` with the plugin data/run/cache directories. The helper reads `/proc` and `/sys`, queries TCP counters through kernel `sock_diag` netlink and, when available, loads `libnvidia-ml.so.1` via `ctypes` for NVIDIA GPU stats. It never runs other programs, never runs a shell and never invokes `sudo` or a package manager. |

Programs used: `python3` only.

- No network access, no telemetry, no update checks. The helper only reads
  local kernel counters (`/proc`, `/sys` and `sock_diag` netlink).
- The only file written is `sample.json` in the plugin run directory (mode
  `0600`), used to calculate rates between refreshes.
- No system configuration, startup files or compositor files are modified.
- Ending a task is only ever triggered by the user clicking **End** (and
  **Confirm?** when confirmation is enabled). PID 1 and the helper process are
  refused; processes owned by other users return a localized permission error.

## How it works

- **Bar module and popup**: the manifest registers a bar module (`tasks`) and
  a bar-anchored popup (`tasks`, 880×600). `BarTaskCenter.qml` is a native
  `BarFace` that toggles the popup; `TaskCenterPopup.qml` is a `Popup` using
  `WallpaperBlur`, `GlassFill`, `PluginText`, `PluginIcon`, `ClickButton` and
  theme colours.
- **Snapshot helper**: `helper/taskcenter_helper.py snapshot` collects:
  - CPU: total/idle jiffies from `/proc/stat` and current/max frequency from
    cpufreq sysfs (fallback `/proc/cpuinfo`);
  - RAM: `MemTotal` / `MemAvailable` from `/proc/meminfo`;
  - disk I/O: sectors read/written from `/proc/diskstats` for physical block
    devices listed in `/sys/block`;
  - network: receive/transmit bytes from `/proc/net/dev` for physical
    interfaces;
  - processes: `/proc/<pid>/stat`, `statm`, `io`, `/proc/<pid>/comm`; kernel
    threads and zombies are skipped;
  - GPU: unique DRM clients per process from `/proc/<pid>/fdinfo/*`
    (`drm-engine-*` nanoseconds, deduplicated by driver/pdev/client-id);
    overall GPU load from `/sys/class/drm/card*/device/gpu_busy_percent`,
    NVML (`libnvidia-ml.so.1` via `ctypes`) or the summed DRM engine deltas;
    video memory from DRM sysfs `mem_info_vram_used` /
    `mem_info_vram_total`, NVML, or the sum of per-client DRM memory when
    nothing else is available;
  - per-process network: TCP `bytes_sent` / `bytes_received` from kernel
    `sock_diag` netlink, matched to PIDs through socket inodes in
    `/proc/<pid>/fd`.
- **Rate calculation**: the previous counter snapshot is stored in
  `runDir/sample.json`; each refresh computes deltas over the elapsed time.
  The first call (or a call after the popup has been closed for a while)
  takes a 300 ms baseline sample so the first view already has real rates.
- **Stable updates**: the popup mirrors the sorted/filtered list into a
  `ListModel` and updates rows in place, moving rows only when the order
  changes and freezing order while a row is hovered. This avoids hover
  flicker and makes the End button safe to click while stats refresh.
- **Sorting and filters**: the popup sorts the filtered process array in QML;
  left-clicking a column header sorts by it (with a neat ↑/↓ arrow) and
  right-clicking toggles a non-zero filter for that column; all filters
  combine.
- **Ending tasks**: clicking End runs the helper's `kill --pid` command. It
  sends `SIGTERM`, waits up to 0.75 s for the process to exit, then sends
  `SIGKILL` and refreshes the list.
- **Timers**: the refresh timer (configured in milliseconds) runs only while
  the popup is visible; there is no manual Refresh button. The popup resets
  filters and sort to configured defaults on every open and requests a fresh
  snapshot immediately.

## Limitations

- Per-process GPU usage depends on DRM `fdinfo` engine counters exposed by the
  kernel driver; NVIDIA proprietary and some older drivers do not expose them.
  Overall GPU load and video memory use `gpu_busy_percent` / DRM sysfs when
  available, NVML through `libnvidia-ml.so.1` for NVIDIA, or the summed DRM
  engine deltas; without a source they show `—`.
- Per-process network rates cover TCP sockets visible to the current user;
  UDP traffic (for example some voice calls or QUIC) and other users' sockets
  are not attributed per process. System totals still include all physical
  interfaces.
- `/proc/<pid>/io` and `/proc/<pid>/fdinfo` may be unreadable for processes
  owned by other users; those processes show 0 for disk I/O or GPU usage.
- CPU frequency is read from cpufreq sysfs when present; on systems without
  cpufreq (some VMs) it falls back to `/proc/cpuinfo` and may show only the
  current value or `—`.
- Processes are shown individually by PID; child processes of an application
  are listed as separate rows (as in classic process managers).
- Kernel threads and zombies are hidden to keep the list focused on user
  tasks.
- The popup shows a snapshot every refresh interval (from 500 ms to 10 s); a
  process that starts and exits between refreshes may not appear.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| "Run commands permission required" | Enable **Run commands (exec)** for Task Center in **Settings → Plugins**, or run `serpantinum plugin permissions nathant.task-center grant exec`. |
| "python3 is not installed" | Install Python 3 (`python3`); Task Center uses only its standard library. |
| No Task Center button in the bar | Add it in **Settings → Bar** (look for **Task Center**). |
| GPU column shows `—` for every process | The GPU driver does not expose DRM `fdinfo` engine counters; overall GPU load can still appear if `gpu_busy_percent` is available or the NVIDIA NVML library is loaded. |
| Net column is empty | Only TCP sockets of the current user are attributed per process; UDP traffic and sockets of other users show `0`. |
| "Not enough permissions to end this task" | The process belongs to another user (for example root). End it from a terminal or the service manager. |
| "The process has already exited" | The process ended between the snapshot and the click; the list refreshes automatically. |
| CPU/GPU/RAM values look stale | Lower **Refresh interval** (milliseconds) in plugin settings. |
| Summary descriptions are hidden | Enable **Show summary details** in plugin settings. |

## Development

No build step is required; the helper is a single Python 3 script using only
the standard library.

```bash
serpantinum plugin validate .
serpantinum plugin link /path/to/task-center
python3 helper/taskcenter_helper.py --data-dir /tmp/d --run-dir /tmp/r --cache-dir /tmp/c snapshot
python3 helper/taskcenter_helper.py --data-dir /tmp/d --run-dir /tmp/r --cache-dir /tmp/c kill --pid 1234
```

Files:

- `serpantinum-plugin.json` — manifest: bar module (Button/Active button/Icon
  variants), popup and eight settings.
- `Main.qml` — `PluginMain` bridge: runs snapshot/kill helper commands and
  keeps the latest snapshot, loading state and localized errors.
- `BarTaskCenter.qml` — native `BarFace` bar module.
- `TaskCenterPopup.qml` — native popup with compact summary cards and a
  filterable sortable process table.
- `TaskStatCard.qml`, `TaskSortHeader.qml` — small native-style components.
- `helper/taskcenter_helper.py` — process/resource collector and end-task
  command.
- `i18n/en.json`, `i18n/ru.json` — translations.

## License and credits

AGPL-3.0-or-later. See [LICENSE](LICENSE).
