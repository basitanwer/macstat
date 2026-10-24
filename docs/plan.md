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
| Temperature | Popover leads with **Chip** = average of the always-reporting GPU and other-die sensors (`Tg*`/`Te*`), so it doesn't jump when the performance cores wake; P-core avg/max shown underneath. Alert source (chip vs sustained P-core average) to settle in M5 Normal < 60 °C, orange 60–70 °C, red ≥ 70 °C. "Show sensors" expands every reading. Future fan control: full speed from 60 °C, only ever raising the minimum, macOS thermal state overrides |

## Stack

- Swift 6.3 (strict concurrency), SwiftUI + AppKit, macOS 14+ deployment target (needed for `@Observable` and `SMAppService`; tested on 26.5).
- Project generated with **XcodeGen** (`project.yml` checked in, `.xcodeproj` gitignored). No third-party packages. Charts use Swift Charts.
- `LSUIElement` agent app (no Dock icon). Hardened Runtime on, sandbox off (see feasibility §Decisions).

## Architecture

```
MacPulse.app
├─ App/            AppDelegate, NSStatusItem controller, popover + window hosting
├─ UI/             SwiftUI views: Popover/, Dashboard/, Settings/, Components/ (gauges, sparkline, metric row)
├─ Core/           (framework target MacPulseCore — no UI imports, fully unit-tested)
│  ├─ Model/       Metric snapshots, Provenance, Reading<T> (.value / .unavailable(reason))
│  ├─ Collectors/  CPUCollector, MemoryCollector, ThermalStateCollector, IOReportPowerCollector,
│  │               SMCSensorCollector, ProcessCollector
│  ├─ Hardware/    SMCClient (read-only), IOReportBridge (dlopen)
│  ├─ Sampling/    Sampler actor: schedules collectors at the configured interval, demand-driven
│  ├─ History/     Fixed-capacity ring buffers + downsampling (1 h @ interval, 24 h @ 1 min)
│  └─ Alerts/      Threshold rules with hysteresis → UserNotifications
└─ Tests/          MacPulseCoreTests (calculations, ring buffer, downsampling, parsing, error paths)
```

Key contracts:

- `protocol Collector: Sendable { associatedtype Output; func sample() async -> Output }`. Pure delta math (CPU ticks, energy → watts) lives in value types that take two raw samples, so it is testable without hardware.
- `Sampler` (actor) owns collectors and publishes `SystemSnapshot` to a `@MainActor @Observable MetricsStore`. It runs one task loop, not a timer per collector.
- **Demand-driven sampling:** with the popover closed, only menu bar metrics are sampled. Processes and secondary sensors are sampled only while visible.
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

- Popover ~340 pt wide, sections: header (thermal badge + uptime), CPU, Memory, Power, Temperatures & Fans, Top Processes, footer (Dashboard / Settings / Quit).
- Monospaced digits (`.monospacedDigit()`), SF Symbols, semantic colours that adapt to light and dark; colour signals state only (green/yellow/red by threshold), not decoration.
- Menu bar: one template-rendered image, default **per-core P/E bars + memory pie** (see `docs/design/menubar-mockup.html`). Core types come from the IODeviceTree `cpus` nodes (`cluster-type` E/P): on M2 Pro CPUs 0–3 are E, 4–11 are P.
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
- [ ] Idle overhead is 0.5 % CPU (Release, 2 s, popover closed; 13 MB footprint, flat over 3 min; re-measured after M2 with power sampled only while the popover is open), above the 0.3 % budget. Cost is AppKit redrawing the status item image; try a layer-backed custom view in M6

### M2 — Power (component-level)
- [x] Re-verify IOReport on macOS 27: only `GPU Energy` still advances; CPU/ANE/DRAM counters frozen for unprivileged apps (see feasibility)
- [x] `IOReportEnergyReader` (dlopen, pruned subscription, CF ownership) + channel/unit mapping tests
- [x] `EnergyTracker` (energy → W, staleness guard: flat or long-frozen counters are unavailable, never 0 W) + tests
- [x] Power section in popover (no chip total unless every component is live); power sampled only while the popover is open (IOReport every 2 s cost +0.2 % CPU)
- [x] Optional `powermetrics` source via sudo rule: parser, monitor (runs only while the popover is open, `sudo -n -l` check), per-component override, source tooltips, `docs/admin-power.md` + tests
- [ ] End-to-end check and overhead measurement with the rule installed (user installs it; this session can't grant sudo permissions)
- [ ] Optional watts in the menu bar: moved to M5 with the other menu bar settings
- [ ] `Provenance` type: deferred to the M5 diagnostics table, its first real consumer (popover uses a tooltip naming IOReport)

### M3 — Temperatures & fans (read-only SMC)
- [x] `SMCConnection` read-only (explicit 80-byte request with offsets verified by `offsetof`; checks the SMC `result` byte); no write method exists
- [x] Value decoders (`flt ` little-endian; `ui8/16/32`, `sp78`, `fpe2` big-endian) + tests with real bytes
- [x] Key discovery (`Tp*` CPU, `Tg*` GPU, case-sensitive, name filter before key info) + per-sample 20–110 °C filter + tests on fixtures from real bytes
- [x] `SensorCatalog.read`: CPU/GPU max+avg, fan actual/min/max (mode and target left out: meanings unclear). Live test asserts this Mac's fan limits
- [x] SMC failure shows "—" with the reason and retries on the next popover open (tested)
- [x] ~~HID temperature fallback~~ dropped: HID sensors don't track CPU load (see feasibility)
- [x] Temperature & fans section (sampled only while the popover is open; CPU shows "—" while the performance cores are idle). Fans are "Fan 1/2": no `F0ID` key says which is left or right
- [x] Chip tile showing the average (owner's choice; first built as hottest sensor), hottest underneath (owner chose it over a P-core-only CPU tile), threshold colours, expandable sensor list; `Te*` added as "other die sensors" (used for the hotspot, never labelled CPU)
- [ ] Check the expanded sensor list by hand (the popover isn't reachable by accessibility scripting)
- [ ] Optional temp/RPM in menu bar: M5, which must also turn on sensor sampling while the popover is closed (`includeSensors`)

### M4 — Processes
- [x] `DarwinProcessReader` + `ProcessTracker` (libproc; CPU from Mach-tick deltas keyed by pid + start time; physical footprint; per-process power) + tests, live check against `getrusage`
- [x] Verified `ri_energy_nj` advances every second for other processes → Power tab (not in the original mockup)
- [x] Top processes section (CPU / Memory / Power), app names and icons for apps, "N system processes not shown" note. Root-owned WindowServer and kernel_task never appear
- [x] `SampleDetail` option set replaces per-reading flags; processes sampled only while the popover is open
- [x] "Top apps": processes grouped by the app macOS holds responsible (helpers and terminal commands count toward their app; services under their own name). User confirmed Firefox, Spotify, Ghostty rows
- [x] Escape closes the popover (verified by the user with a real click; scripted accessibility clicks can't activate the app, so they can't test this)
- [x] Popover-open cost measured: MacPulse 2.4 % + powermetrics 1.9 % of a core, 33 MB footprint. powermetrics is restarted if it exits (10 s back-off) and stops when the popover closes

### D1 — Dashboard & Settings design (before M5)
- [ ] HTML mockup of the Dashboard window (1 h / 24 h charts, diagnostics table)
- [ ] HTML mockup of the Settings window (menu bar styles, units, refresh, login, alerts)
- [ ] Review with user and lock both

### M5 — Dashboard, settings, alerts
- [ ] History downsampler (1 h raw, 24 h at 1 min averages) + tests
- [ ] Dashboard window: CPU, memory, power, temperature charts (Swift Charts), diagnostics table with raw sensor keys and provenance
- [ ] Settings: launch at login, menu bar metrics, units, refresh interval, appearance (`@AppStorage`)
- [ ] Alert rules with hysteresis + cooldown + tests: CPU temp, thermal state, memory pressure, sustained CPU; UserNotifications (permission requested only when the user enables an alert)

### M6 — Hardening & docs
- [ ] Measure the app's own CPU and RSS over 10 min idle; tune intervals to meet budget
- [ ] Simulate unavailable providers (fake collectors) → UI tests/snapshots show "—"
- [ ] README: build instructions, permissions (none), validated limitations, performance numbers
- [ ] Final warning-free build + full test run
