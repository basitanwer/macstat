# MacPulse

A native macOS menu bar system monitor for Apple Silicon. It shows CPU (per-core P/E bars), memory, network, thermal state, chip power, temperatures, fans and the busiest apps.

<p align="center"><img src="docs/images/menubar.gif" width="480" alt="The MacPulse menu bar item, then its popover opening and updating live as CPU load rises and falls"></p>

- **Menu bar:** one item. By default it shows per-core CPU bars, a memory pie and a mirrored upload/download graph with rates. Each part can be restyled or hidden, and optional extras show chip temperature, fan speed and chip power.
- **Popover** (left-click): a **System** page (CPU, memory, power, sensors, processes) and a **Network** page (rates, interfaces, addresses, apps using the network).
- **Dashboard** (right-click → Dashboard…): 1-hour and 24-hour charts, plus a Diagnostics table that lists where every reading comes from.
- **Settings:** refresh interval (1, 2 or 5 s), units (°C or °F, KB/s or Mbps), appearance, launch at login, menu bar styles, and four alerts (chip temperature, thermal state, memory pressure, sustained CPU), all off by default.

History is kept in memory only (1 hour at the refresh rate, 24 hours at one-minute averages). Nothing is written to disk and nothing is sent anywhere, except a public IP lookup to `icanhazip.com` while the Network page is open.

## Requirements

- An Apple Silicon Mac. It's verified on an M2 Pro. Other M-series chips work through runtime discovery and show "—" for anything that isn't found. Intel isn't supported.
- macOS 14 or later. Tested on macOS 26.5 and 27.0.1.
- To build: Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

## Build and run

```sh
xcodegen generate
xcodebuild -scheme MacPulse -configuration Release -derivedDataPath build build
open build/Build/Products/Release/MacPulse.app
```

Run the tests with:

```sh
xcodebuild -scheme MacPulse -destination 'platform=macOS' build test
```

The project is generated from `project.yml`; the `.xcodeproj` isn't checked in. Run `xcodegen generate` again after adding or removing files. The build is ad-hoc signed with Hardened Runtime on and no sandbox. It uses Swift 6 strict concurrency, treats warnings as errors, and has no third-party packages.

To launch at login, copy the app to `/Applications` first, then turn on Settings → General → Launch at login. macOS registers whichever copy is running, so turning it on from the build folder registers that copy.

## Permissions

None are required. MacPulse runs as your user with no admin rights, no Location access and no other prompts.

- **Notifications:** asked once, only when you turn on the first alert.
- **Optional:** live CPU and Neural Engine power on macOS 27 need an admin rule for `powermetrics`, pinned to one exact command. It's off unless you install it; see [docs/admin-power.md](docs/admin-power.md). Without it, those rows show "—".

## Where the numbers come from

Every reading is labelled in the Dashboard's Diagnostics table as **Official** (public API), **Undocumented**, **Derived** or **Third party**. A missing reading is shown as "—", with the reason on hover. MacPulse never shows a zero or a substitute sensor in its place.

| Reading | Source |
|---|---|
| CPU, per core | `host_processor_info` tick deltas; P/E cores from the IODeviceTree |
| Memory, pressure, swap | `host_statistics64`, `kern.memorystatus_vm_pressure_level`, `vm.swapusage` |
| Thermal state | `ProcessInfo.thermalState` |
| GPU power | IOReport energy counters (undocumented, loaded with `dlopen`) |
| CPU / Neural Engine power | IOReport on macOS 26; on macOS 27 only through the optional `powermetrics` rule |
| Temperatures, fans | SMC keys, read-only (undocumented), discovered at runtime |
| Per-app CPU, memory, power | `proc_pid_rusage` |
| Network | `IFMIB_IFDATA` counters, SystemConfiguration, CoreWLAN, `nettop` for per-app traffic |

See [docs/feasibility.md](docs/feasibility.md) for the full findings.

## Known limitations

These were checked on an M2 Pro running macOS 27.0.1.

- **CPU, Neural Engine and memory power on macOS 27:** Apple froze these counters for apps without admin rights. CPU and Neural Engine power need the optional rule. Memory power stays "—", because `powermetrics` doesn't report it either.
- **Performance-core temperatures** only report while those cores are busy; at idle they show "—". The headline **Chip** temperature averages the GPU and other-die sensors, which always report.
- **Fans** read 0 rpm at low load, because Apple Silicon parks them. MacPulse shows "Off" rather than an error.
- **Wi-Fi** is shown without the network name, because that would need Location permission.
- **Per-app network traffic** comes from `nettop` and only counts open connections. A transfer that starts and finishes between two samples is missed.
- **About 310 root-owned processes** (WindowServer, launchd and others) can't be read without admin rights. The process list says how many are hidden.
- **Ethernet link speed** isn't shown. It couldn't be verified without Ethernet connected.
- **Fan control** isn't implemented. MacPulse never writes to the SMC.

## Performance

Measured with a Release build on an M2 Pro (macOS 27.0.1), default settings, 2 s refresh, popover and windows closed, 10 minutes idle after a 1-minute settle. CPU is `ps` CPU time over the window; memory is `footprint`.

| | CPU (one core) | Memory footprint |
|---|---|---|
| Idle, default menu bar | 0.17 % | 15 MB |
| + chip temperature or fan extra (SMC read every refresh) | about +0.2 % | — |
| + chip power extra (runs `powermetrics`) | about +0.4 %, plus about 1.7 % in `powermetrics` | — |
| Dashboard open | about 2 %, plus about 1.5 % in `powermetrics` | 78 MB |

The budget is 0.3 % idle. The menu bar item is drawn once per sample into a bitmap shown through a Core Animation layer: setting the status item's image instead made AppKit re-snapshot it every sample (0.42 %). Costlier readings (sensors, processes, per-app network) are taken only while something on screen shows them.

## Repository layout

- `Sources/MacPulseCore/`: a static framework with no UI code: models, hardware readers, pure calculators, the sampler, history, alerts, settings and formatting. It's unit-tested in `Tests/MacPulseCoreTests/` with Swift Testing.
- `Sources/MacPulse/`: the app. `App/` holds the AppKit status item, popover, menu bar renderer and window controllers; `UI/` holds the SwiftUI popover, Dashboard and Settings.
- `docs/`: the plan, the feasibility findings, the approved HTML mockups and the admin-rule guide.

## License

MIT. See [LICENSE](LICENSE).
