# MacPulse — Implementation Plan

See [feasibility.md](feasibility.md) for the data sources behind each metric.

## Product decisions (locked 2026-10-24)

| Topic | Decision |
|---|---|
| Scope | No whole-system power or battery (covered by `../aldente-free`) |
| Admin rights | None required. Optional sudo rule for `powermetrics` gives live CPU/GPU/ANE power on macOS 27 (`docs/admin-power.md`) |
| Hardware | Apple Silicon only. M2 Pro fully verified; other M-series chips work through runtime discovery and show "—" for anything not found. No Intel |
| Distribution | Local ad-hoc signed build. No Developer ID or notarization for now |
| History | In memory only: 1 h at the sampling rate + 24 h at 1-minute averages. Nothing written to disk |
| Menu bar | One combined item. Default: CPU per-core P/E bars + memory pie, no numbers beside them. Optional: CPU number or graph, memory number, extras (temperature, fans, chip power) |
| Clicks | Left-click opens the popover. Right-click shows a small menu: Dashboard, Settings, Quit |
| Alerts (v1, all off by default) | High chip temperature (chip average 70 °C for 30 s, the owner's "machine gets stuck" point), thermal state Serious/Critical, memory pressure Warning/Critical, total CPU > 90 % for 2 min (names top process) |
| Design process | HTML mockup approved before each new UI surface. Dashboard and Settings mockups (D1) happen before M5 |
| Defaults | Refresh 2 s (options 1 / 2 / 5 s), °C, follow system appearance |
| Network (owner request, locked 2026-10-24) | Menu bar: mirrored upload/download graph, drawn as filled lines (owner, 2026-10-25; first built as bars) (upload above the centre line in the menu bar text colour, download below in red, each half scaled to its own peak with a 16 KB/s floor) plus fixed-width stacked rates; the item stops being a template image and redraws on appearance change. Popover gets two pages under the header, **System** (today's sections) and **Network** (rates + graph, primary interface card, local/router/DNS/public addresses with copy on click, other interfaces, apps using the network sorted by download or upload); the popover always opens on System (owner, 2026-10-24: replaced the click-target page choice); the switch shows Network. Public IP from `ipv4.icanhazip.com` / `ipv6.icanhazip.com`, fetched when the Network page opens, cached 10 min, refetched on primary-interface change, never while closed. No Location permission: Wi-Fi shown without its name. nettop and public IP run only while the Network page shows; SMC/IOReport/process sampling only while System shows. Approved mockup: `docs/design/network-mockup.html` |
| Dashboard & Settings (locked 2026-10-24) | Approved mockups: `docs/design/dashboard-mockup.html`, `docs/design/settings-mockup.html`. **24-hour history:** temperatures, fans and GPU power are read once a minute while the popover is closed (in memory only; a General setting, on by default); CPU/memory/ANE power stay gapped without powermetrics. **High-temperature alert** watches the Chip average by default (hottest P-core, sustained, selectable). Settings tabs: General, Menu Bar (styles or hidden per part, extras), Alerts |
| Temperature | Popover leads with **Chip** = average of the always-reporting GPU and other-die sensors (`Tg*`/`Te*`), so it doesn't jump when the performance cores wake; P-core avg/max shown underneath. Alert source: Chip average by default (owner, 2026-10-24). Normal < 60 °C, orange 60–70 °C, red ≥ 70 °C. "Show sensors" expands every reading. Future fan control: full speed from 60 °C, only ever raising the minimum, macOS thermal state overrides |

## Stack

- Swift 6.3 (strict concurrency), SwiftUI + AppKit, macOS 14+ deployment target (needed for `@Observable` and `SMAppService`; tested on 26.5 and 27.0.1).
- Project generated with **XcodeGen** (`project.yml` checked in, `.xcodeproj` gitignored). No third-party packages. Charts use Swift Charts.
- `LSUIElement` agent app (no Dock icon). Hardened Runtime on, sandbox off (see feasibility §Decisions).

## Architecture

```
Sources/MacPulse/            app target (AppKit + SwiftUI)
├─ App/                      AppDelegate, StatusItemController (status item, popover, right-click menu),
│                            MenuBarRenderer, Dashboard/Settings window controllers, AppSettings,
│                            AlertNotifier, LaunchAtLogin, DebugCommands (Debug builds only)
└─ UI/                       popover sections, Dashboard/, Settings/, Components/ (sparkline, graphs, metric rows)
Sources/MacPulseCore/        static framework, no UI imports, unit-tested
├─ Model/                    Reading<T> (.value / .unavailable(reason)), SystemSnapshot, Provenance, per-metric models
├─ Hardware/                 stateless Sendable readers behind protocols: Darwin (Mach/sysctl/libproc), SMC (read-only),
│                            IOReport (dlopen), powermetrics, network (IFMIB_IFDATA, SystemConfiguration, CoreWLAN, nettop)
├─ Calculation/              pure delta math and parsers: CPU load, memory, EnergyTracker, ProcessTracker,
│                            ThroughputTracker, ConnectionTrafficTracker, SensorCatalog, NettopParser
├─ Sampling/                 Sampler actor, MetricsStore (@MainActor @Observable, one loop), SampleDetail, PublicAddressFetcher
├─ History/                  RingBuffer, History (1 h raw + 24 h of 1-minute averages), ChartTrack, DashboardTracks
├─ Alerts/                   AlertRule, AlertMonitor (sustain, hysteresis, cooldown)
├─ Settings/                 MenuBarOptions, DisplayUnits
└─ Formatting/               MetricFormat, Diagnostics
Tests/MacPulseCoreTests/     Swift Testing: calculators, trackers, parsers, history, alerts, plus live checks on real hardware
```

Key contracts:

- Hardware readers are protocols (`SystemReading`, `SMCReading`, `EnergyReading`, `ProcessReading`, `NetworkReading`, …) with stateless `Sendable` implementations. Delta math (CPU ticks, energy → watts, bytes → rates) lives in value types that take two raw samples, so it is testable with fakes.
- `Sampler` (actor) owns the readers and trackers and returns a `SystemSnapshot`; `MetricsStore` (`@MainActor @Observable`) runs one task loop, not a timer per reader, and keeps the 60 s and 1 h/24 h histories.
- **Demand-driven sampling (`SampleDetail`):** with every window closed, only menu bar metrics are sampled (plus the once-a-minute history read). Power, sensors, processes and network details are sampled only while something on screen shows them.
- Raw `UInt32` SMC FourCC parsing, `flt `/`ui8 `/`ui16`/`sp78` decoding are isolated, pure functions that each get unit tests.

## Milestones

| # | Milestone | Outcome |
|---|---|---|
| M0 | Scaffold | XcodeGen project, app + core + tests targets, git init, builds clean with zero warnings |
| M1 | **Vertical slice** | Menu bar item showing live CPU % and memory; popover with CPU (P/E), memory breakdown and pressure, thermal state, 60 s sparklines |
| M2 | Power | CPU/GPU/ANE/DRAM watts (IOReport). On macOS 27 only GPU is live without admin rights; the rest show as unavailable. Whole-system power and battery are out of scope (`../aldente-free`) |
| M3 | Sensors | Read-only SMC client; CPU/GPU temperature (max/avg); fan RPM with min/max and an "Off" state |
| M4 | Processes | Top 5 by CPU and memory in the popover; energy column only if verified |
| D1 | Dashboard & Settings design | HTML mockups approved before M5 |
| M5 | History, settings, alerts | Dashboard window with 1 h / 24 h charts; settings (login item via `SMAppService.mainApp`, menu bar metrics, units °C/°F, refresh 1/2/5 s, appearance); the four v1 alerts |
| M6 | Hardening | Overhead measurement, degradation tests (sensor missing), README with build steps + validated limitations |
| Later | Fan control | Separate design doc + privileged helper; opt-in only |

## Design notes

- Popover ~340 pt wide: header (thermal badge + uptime), then two pages, **System** (CPU, Memory, Power, Temperatures & Fans, Top Processes) and **Network**, then the footer (Dashboard… / Settings… / Quit).
- Monospaced digits (`.monospacedDigit()`), SF Symbols, semantic colours that adapt to light and dark; colour signals state only (green/yellow/red by threshold), not decoration.
- Menu bar: one image (not a template since the network graph; colours resolved per menu bar appearance), default **per-core P/E bars + memory pie** (see `docs/design/menubar-mockup.html`). Core types come from the IODeviceTree `cpus` nodes (`cluster-type` E/P): on M2 Pro CPUs 0–3 are E, 4–11 are P.
- Unavailable readings render as "—" with a tooltip explaining why, never as 0.

## Task list

### D0 — Menu bar & popover design (first)
- [x] HTML mockup of the menu bar item and popover (light + dark, menu bar variants) — `docs/design/menubar-mockup.html`
- [x] Menu bar CPU style: per-core bar graph, P-cores and E-cores as separate groups (plus Number, Graph)
- [x] Menu bar memory style: pie (plus Number)
- [x] Review with user, lock layout, sections, and default menu bar metrics before M1 UI work

### M0 — Scaffold
- [x] `git init`, `.gitignore`, `project.yml` (app, MacPulseCore static framework, tests), Info.plist (`LSUIElement`)
- [x] Verify `xcodegen generate && xcodebuild build test` passes with zero warnings (warnings are errors)

### M1 — Vertical slice (CPU + memory + popover)
- [x] Core models: `Reading<T>`, `SystemSnapshot`, `MachineInfo` (`Provenance` deferred to M2/M3, when the first undocumented source arrives)
- [x] `CPULoadCalculator` (tick deltas → total, per-core, P/E) + tests
- [x] CPU ticks in `DarwinSystemReader` (`host_processor_info`, correct `vm_deallocate`)
- [x] Memory counters in `DarwinSystemReader` (`host_statistics64`, swap, pressure level) + `MemoryCalculator` tests
- [x] Thermal state (`ProcessInfo.thermalState`, read each sample)
- [x] `RingBuffer<T>` + tests
- [x] `Sampler` actor + `MetricsStore` (@Observable) + tests with a fake reader. Demand-driven switch deferred to M3/M4 (everything sampled in M1 is shown in the menu bar)
- [x] `CoreTopology` (IODeviceTree `cluster-type` per logical CPU; all `.unknown` if missing) + parsing tests, `CoreGroup` grouping
- [x] `StatusItemController` (NSStatusItem + NSPopover, transient; popover content created only while open; right-click menu has Quit; Dashboard/Settings items added in M5)
- [x] `MenuBarRenderer`: template image with P/E core bars + memory pie
- [x] Popover UI: header, CPU section, memory section, sparkline component, footer
- [x] Launch the app, inspect visually (light popover, dark menu bar), fix layout
- [x] Check the popover in dark mode
- [x] Idle overhead is 0.5 % CPU (Release, 2 s, popover closed; 13 MB footprint, flat over 3 min; re-measured after M2 with power sampled only while the popover is open), above the 0.3 % budget. After M5 (history on): 0.58–0.59 %, 14–15 MB. Cost is AppKit redrawing the status item image; try a layer-backed custom view in M6 (M6: cut to 0.17 %, see below)

### M2 — Power (component-level)
- [x] Re-verify IOReport on macOS 27: only `GPU Energy` still advances; CPU/ANE/DRAM counters frozen for unprivileged apps (see feasibility)
- [x] `IOReportEnergyReader` (dlopen, pruned subscription, CF ownership) + channel/unit mapping tests
- [x] `EnergyTracker` (energy → W, staleness guard: flat or long-frozen counters are unavailable, never 0 W) + tests
- [x] Power section in popover (no chip total unless every component is live); power sampled only while the popover is open (IOReport every 2 s cost +0.2 % CPU)
- [x] Optional `powermetrics` source via sudo rule: parser, monitor (runs only while the popover is open, `sudo -n -l` check), per-component override, source tooltips, `docs/admin-power.md` + tests
- [x] End-to-end check with the rule installed: live CPU power 2.1 W; powermetrics costs 1.9 % of a core while the popover is open and stops when it closes
- [x] Optional watts in the menu bar: the M5 "Chip power" extra (needs the admin rule; "—" otherwise)
- [x] `Provenance` type: built in M5 for the Diagnostics table (popover still uses a tooltip naming IOReport)

### M3 — Temperatures & fans (read-only SMC)
- [x] `SMCConnection` read-only (explicit 80-byte request with offsets verified by `offsetof`; checks the SMC `result` byte); no write method exists
- [x] Value decoders (`flt ` little-endian; `ui8/16/32`, `sp78`, `fpe2` big-endian) + tests with real bytes
- [x] Key discovery (`Tp*` CPU, `Tg*` GPU, case-sensitive, name filter before key info) + per-sample 20–110 °C filter + tests on fixtures from real bytes
- [x] `SensorCatalog.read`: CPU/GPU max+avg, fan actual/min/max (mode and target left out: meanings unclear). Live test asserts this Mac's fan limits
- [x] SMC failure shows "—" with the reason and retries on the next popover open (tested)
- [x] ~~HID temperature fallback~~ dropped: HID sensors don't track CPU load (see feasibility)
- [x] Temperature & fans section (sampled only while the popover is open; CPU shows "—" while the performance cores are idle). Fans are "Fan 1/2": no `F0ID` key says which is left or right
- [x] Chip tile showing the average (owner's choice; first built as hottest sensor), hottest underneath (owner chose it over a P-core-only CPU tile), threshold colours, expandable sensor list; `Te*` added as "other die sensors" (used for the hotspot, never labelled CPU)
- [x] Check the expanded sensor list by hand (owner confirmed 2026-10-24)
- [x] Optional temp/RPM in menu bar: M5 extras, which add sensor sampling to every refresh while they are on

### M4 — Processes
- [x] `DarwinProcessReader` + `ProcessTracker` (libproc; CPU from Mach-tick deltas keyed by pid + start time; physical footprint; per-process power) + tests, live check against `getrusage`
- [x] Verified `ri_energy_nj` advances every second for other processes → Power tab (not in the original mockup)
- [x] Top processes section (CPU / Memory / Power), app names and icons for apps, "N system processes not shown" note. Root-owned WindowServer and kernel_task never appear
- [x] `SampleDetail` option set replaces per-reading flags; processes sampled only while the popover is open
- [x] "Top apps": processes grouped by the app macOS holds responsible (helpers and terminal commands count toward their app; services under their own name). User confirmed Firefox, Spotify, Ghostty rows
- [x] Escape closes the popover (verified by the user with a real click; scripted accessibility clicks can't activate the app, so they can't test this)
- [x] Popover-open cost measured: MacPulse 2.4 % + powermetrics 1.9 % of a core, 33 MB footprint. powermetrics is restarted if it exits (10 s back-off) and stops when the popover closes

### N — Network (after M4; proposed order N0 → N1 → N2 → N3, then N4–N6)

**N0 — Decisions and design**
- [x] Owner decisions: icanhazip (IPv4 and IPv6 hosts) on Network page open, cached 10 min; no Location permission; mirrored graph + stacked rates (see the locked decisions table)
- [x] HTML mockup: `docs/design/network-mockup.html` (menu bar graph + rates, two-page popover, Network page, missing-data states)
- [x] Review with owner and lock the design (approved 2026-10-24, two-page popover)

**N1 — Feasibility checks** (before code)
- [x] Interface counters: `NET_RT_IFLIST2`/`getifaddrs` are truncated to 32 bits and rounded to 1 KiB for unprivileged apps on 27; `IFMIB_IFDATA` per interface is exact 64-bit (matches `netstat -ib`). Use that
- [x] Interface counters across sleep (2026-10-24, 102 s sleep plus a dark wake): en0 kept index 14, counters kept counting up and matched `netstat -ib` exactly after wake; menu bar resumed normal rates without a spike
- [x] `nettop`: streaming costs ~140 % of a core → one-shot `-L 1` per sample (~10 ms). Totals cover only open connections → track per-connection rows, not per-process totals
- [x] CoreWLAN without Location permission: RSSI, noise, rate, channel/band/width, PHY, security work; SSID/BSSID/country nil
- [x] Public IP: icanhazip v4/v6 hosts return the bare address + newline (~30 ms); without IPv6 the v6 host fails to resolve

**N2 — Throughput core + menu bar graph**
- [x] `DarwinNetworkReader` (per interface, `IFMIB_IFDATA` 64-bit) + `ThroughputTracker` (baseline keyed by interface name + index; counter resets, interface switches and re-attach, gaps > 15 s rebaseline) + tests, live test against `netstat -ib`
- [x] Primary interface from SCDynamicStore (`PrimaryInterfaceMonitor`, change notifications, no polling)
- [x] Up/down history ring buffers (same 60 s window as CPU); missing samples stored as `nil` and drawn as gaps, never 0
- [x] `MenuBarRenderer`: mirrored graph (`ThroughputScale`: per-half peak, 16 KB/s floor) + fixed-width stacked rates; non-template image drawn with colours resolved for the menu bar appearance, redrawn on appearance change. Checked on the dark menu bar by screenshot
- [x] Sample throughput while the popover is closed (needed for the graph); idle re-measured (Release, `ps` CPU time over 180 s): **0.46 %** vs 0.48 % before, 14 MB footprint. No added cost; still over the 0.3 % budget (M6)

**N3 — Interfaces and addresses**
- [x] Interface list (`InterfaceList.build`): kind and name (SystemConfiguration, cached until a new interface appears), local IPv4/IPv6 without link-local, router, DNS, per-interface rates + tests with fixtures from this Mac and live checks against `ipconfig getifaddr`. Link speed dropped: `ifi_baudrate` isn't a reliable link speed for Wi-Fi, and the Wi-Fi card shows the transmit rate instead
- [x] Wi-Fi details via CoreWLAN (`WiFiDescription` names checked against the SDK header; unknown values → nil, shown as "—"): standard, band/channel/width, signal and noise (dBm), transmit rate, security. No network name (owner decision)
- [x] Copy on click for every address, with a brief "Copied" confirmation

**N4 — Public IP**
- [x] `PublicAddressFetcher`: icanhazip IPv4 and IPv6 hosts in parallel, coalesced, cached 10 min per primary interface (a failure, e.g. no IPv6, retried after 1 min), 5 s timeout, response validated with `inet_pton`, offline → unavailable with the reason; requested only while the Network page shows + tests with a fake transport and one live request
- [x] Show both in the Network section, copy on click

**N5 — Apps using the network**
- [x] `nettop` reader: one-shot `nettop -L 1 -n -x -J bytes_in,bytes_out` per sample while the Network page shows (streaming costs ~140 % CPU, see feasibility); CSV parser + tests on captured output
- [x] Per-connection tracker (growth per connection key, new connections count in full, closed ones drop out) → per-process rates grouped by responsible app (reuse `ProcessTracker` grouping); Download / Upload ranking
- [x] Format guard: unknown output → unavailable with the reason, never guessed (parser rejects any unexpected header, field count or number; live test parses the real output)

**N6 — Network UI**
- [x] Two-page popover (System | Network switch; always opens on System) and the Network page per the approved mockup
- [x] Demand-driven sampling per page (`MetricsStore.visibleDetail`): nettop + interface details + public IP only on the Network page; SMC/IOReport/processes only on System
- [x] Owner check of both pages by hand (2026-10-24): opens on System, no power spike after the EnergyTracker fix, address copy pastes correctly
- [x] Network chart in the Dashboard (M5) and network settings (graph on/off, units bits/bytes) in Settings (M5)

### D1 — Dashboard & Settings design (before M5)
- [x] HTML mockup of the Dashboard window (1 h / 24 h charts, diagnostics table) — `docs/design/dashboard-mockup.html`
- [x] HTML mockup of the Settings window (menu bar styles, units, refresh, login, alerts) — `docs/design/settings-mockup.html`
- [x] Review with user and lock both (approved 2026-10-24; history once a minute while closed, temperature alert on the Chip average)

### M5 — Dashboard, settings, alerts
- [x] History downsampler (1 h raw, 24 h at 1 min averages) + tests: `History`, `HistoryPoint`, `MinuteAverage`; `MetricsStore.history` records every sample
- [x] Background read once a minute (`SampleDetail.history`): SMC temperatures and fans plus power from its own continuous `EnergyTracker` (staleAfter 150 s), gated by "Keep 24-hour history while closed"; readings skipped because nothing shows them carry `Sampler.notSampledReason`
- [x] Settings model (`AppSettings`, UserDefaults; an observable model rather than `@AppStorage` because the menu bar and sampling loop read it too) and the Settings window (General, Menu Bar, Alerts toolbar tabs), launch at login via `SMAppService.mainApp`, admin-rule status with the bundled `admin-power.md`
- [x] Menu bar styles (P/E bars, Graph, Number, Hidden per part; at least one stays) and extras (chip temperature, fan 1, chip power), °F and Mbps; extras add their readings to every sample (`MenuBarOptions.sampleDetail`)
- [x] Dashboard window: summary tiles, six charts (Swift Charts) with hatched gaps and their reasons (`ChartTrack`, ~360 buckets per range), shared hover crosshair; samples power and sensors while open; tracks rebuilt once per chart bucket, charts `Equatable`
- [x] Diagnostics table with `Provenance` (Official / Undocumented / Derived / Third party) and "Copy as text"
- [x] Alert rules with sustain, hysteresis (5 °C / 10 points) and a 10-minute cooldown + tests (`AlertRule`, `AlertMonitor`); UserNotifications, permission asked when the first alert is turned on; processes sampled only while a sustained alert is building, so the notification can name the busiest app
- [x] Right-click menu and popover footer: Dashboard…, Settings…
- [x] Fixed: an on-screen sample followed moments later by a loop tick rated a tiny interval (a 16 W GPU spike; also the popover's extra history column). The loop now waits after a recent sample, and `EnergyTracker` ignores windows under 0.9 s
- [x] UI checked from Debug-build screenshots (Settings tabs, Dashboard charts/diagnostics, popover pages, light and dark, menu bar styles); `DebugCommands` opens each surface on a distributed notification
- [x] Owner check of hover (2026-10-25): crosshair on all six charts, tiles and headers follow, gap reason shown; sleep spans matched `pmset -g log`. Threshold labels now sit on a backing above the lines; the Fans tile says "stayed off" instead of "peak Off"
- [ ] Owner check of turning on an alert (permission prompt, a real notification)
- Overhead (Release, 2 s refresh, popover closed, 180 s, `ps`): 0.58–0.59 % CPU and 14–15 MB with history on (0.51 % before M5); chip temperature or fan extra +0.18 %; chip power extra +0.40 % plus powermetrics 1.7 %. Details in HANDOFF.md
- [x] Dashboard-open cost: MacPulse 1.96 % + powermetrics 1.5 %, 78 MB (8.5 % / 108 MB before the chart caching)

### M6 — Hardening & docs
- [x] Measure the app's own CPU and RSS over 10 min idle; tune intervals to meet budget. **Measured 2026-11-14** (Release, defaults, 2 s, everything closed, 10 min, `ps` + `footprint`): 0.58 % → 0.42 % → **0.17 %**, 15 MB throughout. Profiling showed three costs. (1) The status item rebuilt its image on every appearance flip AppKit made while snapshotting it: the button reports Dark Aqua, the menu bar uses Vibrant Dark, and system red differs between them. (2) A redrawing `NSImage` re-ran all drawing inside each snapshot. (3) Setting `button.image` at all made AppKit re-snapshot the item every sample; a build that froze the image idled at 0.07 %. Fixes: colours resolved under the vibrant appearance, one bitmap per sample, shown through a `CALayer` on the button while the button keeps a blank image of the same size for layout. Owner confirmed it looks the same and updates (2026-11-14)
- [x] Simulate unavailable providers (fake collectors): `UnavailableProvidersTests` fails every source at once and checks each reading is unavailable with a reason, and that history, chart tracks, Diagnostics ("—" rows), alerts and the menu bar's minute histories never turn that into a number. The test target links only Core, so the SwiftUI views themselves aren't snapshot-tested
- [x] README: build instructions, permissions (none), validated limitations, performance numbers
- [x] Final warning-free build + full test run (202 tests)
