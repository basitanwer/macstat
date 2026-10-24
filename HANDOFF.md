# Handoff — 2026-10-24

## Goal

MacPulse is a native macOS menu bar system monitor for Apple Silicon (Swift 6, SwiftUI + AppKit, XcodeGen). **Next job: M5**, built from the owner-approved D1 mockups:

- **History:** 1 h at the sampling rate plus 24 h at 1-minute averages, in memory only.
- **Dashboard window:** charts and a Diagnostics table.
- **Settings window:** General, Menu Bar and Alerts tabs.
- **The four v1 alerts.**
- **Menu bar options and extras.**

Read in this order: `CLAUDE.md`, this file, `docs/plan.md` (locked decisions table at the top, then the M5 task list), `docs/design/dashboard-mockup.html`, `docs/design/settings-mockup.html`.

## Owner's working rules (important)

- **Ask before committing**, and commit only when the owner says so.
- New UI surfaces need an approved HTML mockup. The Dashboard and Settings mockups are approved, so build to them. Anything they don't cover (e.g. a new window or tab) needs a mockup first.
- **Never synthesise mouse clicks or key presses**; the owner is using the Mac.
  - To check something in the popover or a window, ask the owner to open it and say "now", then take a screenshot with `screencapture -x`.
  - Scripted accessibility clicks can open the popover but can't reach its contents.
- **No sudo.** If something needs admin rights, tell the owner the command to run.
- **Never fabricate a reading.** Missing or unparseable data is `Reading.unavailable(reason:)`, shown as "—" with the reason on hover. Never 0, and never a substitute sensor.
- Keep idle cost down.
  - Measure with a Release build and plain `ps` CPU time over about 180 s: `xcodebuild -scheme MacPulse -configuration Release -derivedDataPath build build`, then run the app from `build/Build/Products/Release/`.
  - Report the numbers.
- Tests are required for calculators, trackers and edge cases. Keep the live tests that catch unit or format mistakes on real hardware.
- Build and test with `xcodegen generate && xcodebuild -scheme MacPulse -destination 'platform=macOS' build test`. Warnings are errors.
- Test fixtures use documentation addresses only (192.0.2.x, 198.51.100.x, 203.0.113.x, 2001:db8::, 100.64.x). Never paste the owner's real addresses into the repo.

## Current progress

- **Committed on `main`:** M0–M4, the network feature N0–N6 (except the M5 parts below), and a power-spike fix.
- **This handoff's commit** adds the D1 mockups and decisions.
- **Tests:** 152 passing, zero warnings.

**What exists today:**
- **Menu bar** (one item, `MenuBarRenderer`):
  - per-core bars (8 performance, gap, 4 lighter efficiency)
  - memory pie
  - network mirrored graph: upload above the line in the menu bar text colour, download below in red, each half scaled to its own 60 s peak with a 16 KB/s floor (`ThroughputScale`)
  - fixed-width ↑/↓ rates
- **Not a template image.** `StatusItemController` resolves colours under the button's `effectiveAppearance` and redraws on its KVO change. Side effect: no highlight inversion when pressed.
- **Right-click menu** has only "Quit MacPulse". M5 adds Dashboard… and Settings… (locked decision).
- **Popover:** two pages under the header, **System** and **Network**, switched by a segmented control. It always opens on System (owner's choice).
  - **System:** CPU, Memory, Power, Temperature & fans, Top apps.
  - **Network:** rates, graph, Wi-Fi card, addresses with click-to-copy, other interfaces, and apps using the network.
- **Sampling** (`MetricsStore` runs one loop that calls `Sampler.sample(detail:)`; `SampleDetail` option set):
  - With the popover closed: CPU, memory and primary-interface throughput.
  - System page (`[.power, .sensors, .processes]`) adds IOReport/powermetrics power, SMC sensors and processes.
  - Network page (`.network`) adds interface details, `nettop` and the public IP lookup.
  - `MetricsStore.visibleDetail` is set from `PopoverPage.detail`, and adding detail triggers an immediate sample.
- **History today:** `MetricsStore.cpuHistory`, `uploadHistory` and `downloadHistory` are 30-entry `RingBuffer`s (60 s), used only by the popover and menu bar. Missing network samples are stored as `nil` and drawn as gaps.

**Overhead (Release, 2 s refresh):**

| State | MacPulse | Children | Footprint |
|---|---|---|---|
| Popover closed | 0.51 % (±0.05 between runs) | none | 15 MB |
| Network page | ~1.25 % (31 s window) | nettop ~0.5 % | 42 MB |
| System page | 2.4 % | powermetrics 1.9 % | 33 MB |

The idle budget is 0.3 %. That's an M6 item: try a layer-backed status item view instead of a new `NSImage` per sample. It was already over budget before the network work.

## M5 decisions already locked (`docs/plan.md`, table row "Dashboard & Settings")

- **24-hour history while closed:**
  - A background read **once a minute** of SMC temperatures, fans and GPU power (IOReport `GPU Energy`).
  - Kept in memory only.
  - A General setting ("Keep 24-hour history while closed"), **on by default**.
  - CPU, memory and Neural Engine power stay gapped unless powermetrics was running. It runs only while a power view (the popover's System page, or the Dashboard) is open.
- **High-temperature alert** watches the **Chip average** by default. The hottest P-core (sustained) is selectable. Default threshold 70 °C for 30 s.
- **Other alerts:** thermal state (default Serious or worse), memory pressure (Warning), sustained CPU (> 90 % for 2 min, naming the busiest app).
  - All alerts are off by default.
  - Notification permission is requested only when the first alert is turned on.
  - Each alert fires once, then again only after it has cleared (5 °C or 10 % below the threshold) and 10 minutes have passed.
- **Dashboard:**
  - Charts view with a 1 h / 24 h switch: six summary tiles and six charts (CPU, memory used, chip power as four lines, temperature with 60°/70° lines, mirrored network, fans).
  - A shared hover crosshair updates every reading.
  - Unmeasured spans are hatched gaps with the reason on hover.
  - A Diagnostics view: a table of every reading's value, source, kind (Official / Undocumented / Derived / Third party), detail and status, plus "Copy as text". This is the first real user of the deferred `Provenance` type.
- **Settings:**
  - General: launch at login (`SMAppService.mainApp`), refresh 1/2/5 s, °C/°F, KB/s or Mbps, appearance (popover and Dashboard; the menu bar follows macOS), history toggle, admin-rule status with a "How it works…" link to `docs/admin-power.md`.
  - Menu Bar: live preview; CPU (P/E bars, Graph, Number, Hidden), Memory (Pie, Number, Hidden), Network (Graph + speeds, Graph, Speeds, Hidden), with at least one part always visible; Extras checkboxes for chip temperature, fan speed and chip power.
  - Alerts: as above.
  - Persist settings with `@AppStorage`.
- **Series colours** (validated with the dataviz palette checker in light and dark): CPU `#007aff`/`#0a84ff`, GPU `#0f9478`/`#1fa785`, Memory `#c66a00`/`#d57800`, Neural Engine `#a24bd0`/`#bf5af2`. In Swift, use colours equivalent to these, not literal hex scattered around.

## What worked

- **Checking each data source live before coding** (N1). Several plan assumptions were wrong (below), and finding that out first saved rework. Record results in `docs/feasibility.md`.
- **Stateless `Sendable` hardware readers behind protocols, with pure trackers and calculators** for all the delta math. That made the fakes-based tests easy (`ThroughputTracker`, `ConnectionTrafficTracker`, `EnergyTracker`, `NettopParser`, `InterfaceList`).
- **Live tests against system tools** (`netstat -ib`, `ipconfig getifaddr`, real `nettop`, one real icanhazip request). They catch layout, unit and format mistakes that fakes can't.
- **Owner-in-the-loop UI checks:** ask the owner to open the popover and say "now", then run `screencapture -x` and crop with `sips`. That's how the 482 W bug was found.
- **Headless Chrome screenshots of mockups before publishing**: `"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --screenshot=… file://…`.
- **Splitting one test file's hunks** across commits, when two changes touched it: `git diff file | python3 … > patch; git apply --cached patch`.

## What didn't work (don't repeat)

- **`NET_RT_IFLIST2` / `getifaddrs` byte counters.** For unprivileged apps on macOS 27 they are truncated to 32 bits and rounded to 1 KiB. Use `IFMIB_IFDATA` (`net.link.generic.ifdata.<index>.general`), which is exact 64-bit and matches `netstat` across sleep too.
- **nettop streaming mode** (`-L 0 -s 2`) costs ~140 % of a core. Use one-shot `-L 1` per sample (~10 ms).
- **nettop per-process totals** only cover open connections and drop when one closes. Track per connection.
- **Trusting the first IOReport change after a baseline.** When powermetrics starts, frozen counters catch up in one jump; that showed as 482 W CPU and 59 W memory. `EnergyTracker` now discards the first change after any baseline. **This matters for the 1-minute background read too:** each read after a pause starts a new baseline, so GPU power needs two consecutive reads before it shows a value. Design the history read so it keeps its own continuous `EnergyTracker` (the GPU counter is live on its own), rather than resetting it whenever the popover closes.
- **Picking the popover page from the click position** (graph → Network): built, then replaced at the owner's request by always opening on System.
- **`#require` around a throwing or mutating call** fails to compile in Swift Testing; assign to a local first.
- **Static `CFArray`/`NSFont` constants** under Swift 6: not Sendable. Use strings, or mark the enum `@MainActor`. A `@MainActor` enum's nested struct isn't isolated.
- **Capturing a `Process` in a `@Sendable` timer closure** isn't allowed. `NettopReader` captures the pid, which is safe because the child isn't reaped until a lock-protected "finished" flag is set.
- **`printf` rounds ties to even** (`%.1f` of 1.25 is "1.2"); choose test values that aren't ties.

## Facts that cost time to establish (macOS 27.0.1, M2 Pro)

- **CPU power:** IOReport CPU, ANE and DRAM energy counters are frozen for unprivileged apps; only `GPU Energy` (nJ) advances. Live CPU power comes from `powermetrics` through the owner's opt-in sudo rule (`/etc/sudoers.d/macpulse`, exact arguments, `docs/admin-power.md`). While powermetrics runs, the IOReport counters go live too.
- **Temperatures:**
  - SMC `Tp*` (P-cores) report only while the performance cores are busy; at idle they read 0–8.4 °C placeholders and show as "—".
  - Chip = average of the always-reporting `Te*` + `Tg*` sensors. It reached ~55–58 °C in a heavy build, while P-cores read 63–84 °C.
  - `Tf*` is stuck at 88.2 °C. HID sensors don't track load.
- **Fans:** there's no `F0ID`/`F1ID`, so they're "Fan 1/2". Limits are 1350–5349 and 1458–5777 rpm. 0 rpm = "Off".
- **Processes:**
  - `proc_pid_rusage` CPU times are Mach ticks (× 125/3).
  - `ri_energy_nj` advances for other processes.
  - ~310 root processes are hidden (EPERM).
  - `responsibility_get_pid_responsible_for_pid` (via `dlsym`) groups helpers under their app.
- **Network:**
  - CoreWLAN without Location permission gives RSSI, noise, rate, channel/band/width, PHY and security, but no SSID, BSSID or country.
  - Public IP comes from `ipv4.icanhazip.com` / `ipv6.icanhazip.com`, validated with `inet_pton` and cached 10 min (a failure is retried after 1 min).
  - Interface kinds come from SystemConfiguration, cached until a new interface name appears.
- **IODeviceTree:** `logical-cpu-id` is a CFNumber and `cluster-type` is raw bytes. CPUs 0–3 are efficiency cores, 4–11 performance.

## Gotchas

- `MacPulseCore` must stay a **static** framework: ad-hoc signing plus hardened runtime rejects a dynamic one in Release, and Debug hides this.
- Run `xcodegen generate` after adding or removing files.
- Xcode 26.6 on macOS 27 prints CoreSimulator/DVTCoreDevice plugin errors, which are harmless. Filter output on `** BUILD`, `** TEST`, `Test run with`, `✘` and `.swift:` lines.
- The running Release build lives in `build/` (gitignored). Use `pkill -x MacPulse; open build/Build/Products/Release/MacPulse.app` to relaunch.
- In SwiftUI popovers and windows, put `.focusable(false)` on buttons and pickers; `.focusEffectDisabled()` doesn't remove the initial focus ring.
- **Each popover page open adds one extra column** to the 60 s histories: `visibleDetail` takes an immediate sample, then the loop samples. This existed before M5. Keep it in mind when building the 1 h raw history, where an irregular interval matters more.
- **Activation:** since macOS 14 it's cooperative. The popover calls `NSApp.activate()` and makes its panel key. The Dashboard and Settings windows will need the same for an `LSUIElement` app to come to the front.
- On macOS 27 the popover is quite translucent over busy windows. That's native behaviour; ask before adding an opaque background.

## Next steps (M5, suggested order)

1. **History core** (MacPulseCore, tested):
   - A downsampler that keeps 1 h raw and 24 h of 1-minute averages. Averages must skip missing samples, and a minute with no data is a gap, never 0.
   - Series: CPU, memory, power per component, chip and P-core temperature, network up/down, fans.
2. **Background 1-minute read** while the popover is closed, gated by the history setting:
   - SMC temperatures and fans, plus GPU energy with its own continuous `EnergyTracker` (see "What didn't work").
   - Probably a new `SampleDetail` flag and a minute counter in the `MetricsStore` loop.
   - Measure the idle cost (Release, `ps`, 180 s) and record it in `docs/plan.md` and here.
3. **Settings model** (`@AppStorage`):
   - Refresh interval (feeds `MetricsStore.interval`), units, appearance, history, menu bar styles and extras, alerts.
   - Then the Settings window, matching the mockup.
   - Launch at login via `SMAppService.mainApp`.
4. **Menu bar styles and extras** in `MenuBarRenderer`/`MenuBarContent`:
   - Hidden parts, Number and Graph variants, the extras text, Mbps.
   - Extras need sensors sampled while closed; measure that cost too.
5. **Dashboard window:**
   - Swift Charts, one axis per chart, hatched gaps with reasons, a shared crosshair.
   - Diagnostics table with a `Provenance` type and "Copy as text".
   - While it's open, sample like the System page so powermetrics runs.
6. **Alerts:**
   - Rules with hysteresis and cooldown as pure tested logic.
   - `UserNotifications`, asking permission only when the first alert is turned on.
   - The sustained-CPU alert names the top app; it needs process data, so decide whether that rule samples processes while closed (and measure).
7. **Right-click menu:** add Dashboard… and Settings….
8. **Wrap up:**
   - Tick tasks in `docs/plan.md` as they finish.
   - Ask the owner to check each window by eye.
   - Update this file and stop with a summary. Don't commit until the owner says so.

## Other open items

- **Not done, by choice:**
  - Ethernet link speed, because `ifi_baudrate` couldn't be verified without Ethernet connected.
  - The VPN shows "VPN", not the app name.
- **M6:** idle CPU down to 0.3 %, "—" coverage tests, README.
- **Later:** fan control (full speed from 60 °C, only raise the minimum, macOS thermal state overrides). First check whether SMC writes are accepted on 27.
