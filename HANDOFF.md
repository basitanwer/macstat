# Handoff — 2026-11-14

## Goal

MacPulse is a native macOS menu bar system monitor for Apple Silicon (Swift 6, SwiftUI + AppKit, XcodeGen). **M0–M5 and the network feature are committed on `main`** (M5 in `e64f6ed`, its docs in `fb4dfe1`). The only open M5 items are the owner's alert and launch-at-login checks (below; hover passed 2026-10-25); **next job: M6** (idle CPU to the 0.3 % budget, "—" coverage tests, README).

Read in this order: `CLAUDE.md`, this file, `docs/plan.md` (locked decisions table at the top, then the M5 list and M6), `docs/design/dashboard-mockup.html`, `docs/design/settings-mockup.html`.

## Owner's working rules (important)

- **Ask before committing**, and commit only when the owner says so.
- New UI surfaces need an approved HTML mockup. The Dashboard and Settings mockups are approved, so build to them. Anything they don't cover (e.g. a new window or tab) needs a mockup first.
- **Never synthesise mouse clicks or key presses**; the owner is using the Mac.
  - To check something in the popover or a window, ask the owner to open it and say "now", then take a screenshot with `screencapture -x`.
  - Scripted accessibility clicks can open the popover but can't reach its contents.
  - **Debug builds** open any surface on request, no clicking: post the distributed notification `com.basitanwer.MacPulse.debug` with `settings.0`–`settings.2`, `dashboard.charts.hour|day`, `dashboard.diagnostics`, `popover.system|network` or `close` (JXA: `$.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately(name, object, $(), true)`), then `screencapture -x -o -l <windowID>` with the ID from `CGWindowListCopyWindowInfo` (owner "MacPulse"; the popover is on layer 25). See `Sources/MacPulse/App/DebugCommands.swift`.
  - Overhead runs must have **every MacPulse window and the popover closed**; two runs this session were polluted by an open Dashboard. Switch configurations with `defaults write com.basitanwer.MacPulse menuBarExtras -int N` before launch, and export/import the owner's defaults around it (`defaults import` merges, so delete keys you added).
- **No sudo.** If something needs admin rights, tell the owner the command to run.
- **Never fabricate a reading.** Missing or unparseable data is `Reading.unavailable(reason:)`, shown as "—" with the reason on hover. Never 0, and never a substitute sensor.
- Keep idle cost down.
  - Measure with a Release build and plain `ps` CPU time over about 180 s: `xcodebuild -scheme MacPulse -configuration Release -derivedDataPath build build`, then run the app from `build/Build/Products/Release/`.
  - Report the numbers.
- Tests are required for calculators, trackers and edge cases. Keep the live tests that catch unit or format mistakes on real hardware.
- Build and test with `xcodegen generate && xcodebuild -scheme MacPulse -destination 'platform=macOS' build test`. Warnings are errors.
- Test fixtures use documentation addresses only (192.0.2.x, 198.51.100.x, 203.0.113.x, 2001:db8::, 100.64.x). Never paste the owner's real addresses into the repo.

## Current progress

- **Committed on `main`:** M0–M5, the network feature, the D1 mockups. 199 tests, zero warnings at the M5 commit. `docs/plan.md` M5 section is ticked with details.
- **Docs** checked against the code on 2026-10-25. The working tree is clean.

**What exists today:**
- **Menu bar** (`MenuBarRenderer`, built from parts): CPU P/E bars, Graph, Number or Hidden; memory Pie, Number or Hidden; network Graph + speeds, Graph, Speeds or Hidden (at least one part stays); extras chip temperature, fan 1, chip power. Units °C/°F and KB/s/Mbps. Not a template image (colours resolved per appearance).
- **Right-click menu and popover footer:** Dashboard…, Settings…, Quit.
- **Popover:** unchanged pages (System, Network), now in the user's units and appearance; 60 s graphs resize with the refresh interval.
- **Settings window** (`SettingsWindowController`, toolbar tabs, 620 pt wide, made on open and released on close): General (launch at login via `SMAppService.mainApp`, refresh 1/2/5 s, units, appearance, history toggle, admin-rule status opening the bundled `admin-power.md`), Menu Bar (live preview, styles, extras), Alerts (four alerts, permission status, example banner).
- **Settings model:** `AppSettings` (UserDefaults). Not `@AppStorage`, because the menu bar and the sampling loop read the values too; `AppDelegate.apply` copies them into `MetricsStore`.
- **Dashboard window** (`DashboardWindowController`, made on first open, content released on close, frame autosaved as "Dashboard"): six summary tiles, six charts with hatched gaps and the reason on hover, shared crosshair, 1 h / 24 h; Diagnostics table with `Provenance` and "Copy as text". While open it samples power + sensors (`MetricsStore.dashboardDetail`), so powermetrics runs.
- **History** (`History`, in memory): every sample for an hour (ring of 3,960) and 1-minute averages for a day (1,440), read by date. The loop adds `SampleDetail.history` once a minute (temperatures, fans, power from a separate `EnergyTracker(staleAfter: 150)`), gated by the history setting.
- **Charts** come from `ChartTrack.build`: ~360 buckets per window, segments split at gaps. A reading equal to `Sampler.notSampledReason` (not read because nothing showed it) doesn't break a line by itself; longer stretches become a gap. `DashboardTracks` builds every track for a range.
- **Alerts** (`AlertRule`, `AlertMonitor` in core; `AlertNotifier` in the app): sustain, re-arm after clearing (5 °C or 10 points below), 10-minute cooldown. All off by default; permission asked when the first one is turned on. While a temperature or CPU alert is building, processes are sampled every refresh so the notification can name the busiest app.

## Overhead (Release, M2 Pro, 2 s refresh, popover closed, 180 s with `ps`)

| Configuration | MacPulse | powermetrics | Footprint |
|---|---|---|---|
| Before M5 | 0.51 % | — | 15 MB |
| M5 default (history on, no extras) | 0.58–0.59 % (two runs) | — | 14–15 MB |
| + chip temperature extra (SMC every refresh) | +0.18 % | — | 15 MB |
| + chip power extra (IOReport + powermetrics every refresh) | +0.40 % | 1.7 % | 15 MB |

The extras were measured before the rate-width cache (baseline 0.65 % in that run), so they're given as differences. Fan speed uses the same SMC read as chip temperature. With the **Dashboard open** (1 h charts, untouched): MacPulse 1.96 %, powermetrics 1.5 %, 78 MB; before the chart caching it was 8.5 % and 108 MB. For comparison, the popover's System page is 2.4 % plus powermetrics 1.9 %.

The idle budget is 0.3 %; M6 should try a layer-backed status item view instead of a new `NSImage` per sample (it was 0.5 % before M5 too).

**M6 (2026-11-14), 10-minute runs, defaults, after a 1-minute settle:** 0.58 % before, 0.42 % with the palette and bitmap fixes, and **0.17 %** with the layer, 15 MB `footprint` throughout. A build with the image frozen after its first draw idled at 0.07 %. Setting `button.image` triggers `_updateReplicants` snapshots every sample; swapping a sublayer's `contents` doesn't, and the owner confirmed the item still updates and looks the same. Three-minute runs of one build varied 0.49–0.65 %, so compare 10-minute runs. With the owner's settings (chip temperature extra plus the temperature alert) the full SMC catalog is read every refresh, about half the samples in that profile; the original code measured 0.77 % in 180 s.

## What worked

- **Checking each data source live before coding** (N1). Several plan assumptions were wrong (below), and finding that out first saved rework. Record results in `docs/feasibility.md`.
- **Stateless `Sendable` hardware readers behind protocols, with pure trackers and calculators** for all the delta math. That made the fakes-based tests easy (`ThroughputTracker`, `ConnectionTrafficTracker`, `EnergyTracker`, `NettopParser`, `InterfaceList`).
- **Live tests against system tools** (`netstat -ib`, `ipconfig getifaddr`, real `nettop`, one real icanhazip request). They catch layout, unit and format mistakes that fakes can't.
- **Owner-in-the-loop UI checks:** ask the owner to open the popover and say "now", then run `screencapture -x` and crop with `sips`. That's how the 482 W bug was found.
- **Headless Chrome screenshots of mockups before publishing**: `"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --screenshot=… file://…`.
- **Splitting one test file's hunks** across commits, when two changes touched it: `git diff file | python3 … > patch; git apply --cached patch`.

- **Debug-only open-on-notification hook + `screencapture -l`** for UI checks: every Settings tab, both Dashboard views and both popover pages, light and dark, in a couple of minutes and without touching the owner's input. It found a dozen layout bugs that compiled fine.
- **A throwaway probe test printing IOReport deltas once a second**, plus temporary `os.Logger` lines read with `/usr/bin/log show` (zsh's `log` builtin shadows it), settled the GPU spike in minutes instead of guessing.

## What didn't work (don't repeat)

- **Setting `NSStatusItem.button.image` every sample** costs about 0.35 % idle on macOS 27 (AppKit re-snapshots the item each time). Keep a blank image of the right size on the button and swap a sublayer's `contents` instead.
- **Redrawing the status item on every `effectiveAppearance` change.** AppKit flips the button's appearance twice per snapshot (Dark Aqua → Vibrant Dark → back), and system red resolves differently in the two, so each sample rebuilt the image three times. Colours are now resolved under the vibrant appearance, and the image is drawn once into a bitmap (a drawing-handler `NSImage` re-ran all drawing inside every snapshot).
- **Screenshotting the status item** on macOS 27: neither `screencapture -R` nor `CGWindowList` shows it. Ask the owner to look.

- **`NET_RT_IFLIST2` / `getifaddrs` byte counters.** For unprivileged apps on macOS 27 they are truncated to 32 bits and rounded to 1 KiB. Use `IFMIB_IFDATA` (`net.link.generic.ifdata.<index>.general`), which is exact 64-bit and matches `netstat` across sleep too.
- **nettop streaming mode** (`-L 0 -s 2`) costs ~140 % of a core. Use one-shot `-L 1` per sample (~10 ms).
- **nettop per-process totals** only cover open connections and drop when one closes. Track per connection.
- **Trusting the first IOReport change after a baseline.** When powermetrics starts, frozen counters catch up in one jump; that showed as 482 W CPU and 59 W memory. `EnergyTracker` now discards the first change after any baseline. **This matters for the 1-minute background read too:** each read after a pause starts a new baseline, so GPU power needs two consecutive reads before it shows a value. Design the history read so it keeps its own continuous `EnergyTracker` (the GPU counter is live on its own), rather than resetting it whenever the popover closes.
- **Two samples moments apart.** Opening a view samples at once; the loop's tick could land 0.01 s later. The GPU counter steps about once a second, so 0.2 J over 0.014 s read as 16 W. Fixed twice over: the loop waits after a recent sample (`MetricsStore.waitBeforeSampling`) and `EnergyTracker` ignores windows under 0.9 s. This also removed the popover's "extra column".
- **Building windows at launch.** An eagerly made Settings window (three SwiftUI forms) and UserNotifications pushed the idle footprint from 15 MB to 38 MB. Make windows on first open; touch `UNUserNotificationCenter` only when alerts are used.
- **Measuring text on every menu bar redraw** (`NSAttributedString.size()` for the fixed rate width) added idle CPU; cache it.
- **Rebuilding chart tracks and redrawing six Swift Charts every sample** cost ~8 % CPU with the Dashboard open. Tracks are now rebuilt once per chart bucket and the charts view is `Equatable`.
- **Picking the popover page from the click position** (graph → Network): built, then replaced at the owner's request by always opening on System.
- **`#require` around a throwing or mutating call** fails to compile in Swift Testing; assign to a local first.
- **Static `CFArray`/`NSFont` constants** under Swift 6: not Sendable. Use strings, or mark the enum `@MainActor`. A `@MainActor` enum's nested struct isn't isolated.
- **Capturing a `Process` in a `@Sendable` timer closure** isn't allowed. `NettopReader` captures the pid, which is safe because the child isn't reaped until a lock-protected "finished" flag is set.
- **A custom `AxisContent` struct** doesn't conform on this SDK; return `some AxisContent` from a function. `AxisValueLabel(anchor:)` per mark only behaves when the anchor is chosen from the mark's date (`value.index` didn't work); five 12-hour labels collide, four fit.
- **A labelled segmented `Picker` in a grouped `Form`** is moved under its label when it's wide (macOS sizes every segment like the widest). Use `LabeledContent` with `.labelsHidden().fixedSize()`.
- **Replacing an `NSWindow`'s content controller** resizes it to the content's minimum, and with autosave on that's saved over the user's frame. Restore the frame before turning autosave on, and keep the frame when replacing content.
- **Swift Charts `.foregroundStyle(.primary)`** draws in the default series colour (blue); use `Color(nsColor: .labelColor)`.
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
- **Activation:** since macOS 14 it's cooperative. The popover calls `NSApp.activate()` and makes its panel key. The Dashboard and Settings window controllers do the same, which an `LSUIElement` app needs to come to the front.
- On macOS 27 the popover is quite translucent over busy windows. That's native behaviour; ask before adding an opaque background.

## Next steps

1. **Owner checks by hand** (can't be scripted without input):
   - Turn on an alert: macOS asks for permission once; the Alerts tab shows "Allowed". To see a real notification, set the CPU alert to 50 % for 1 minute and run a build.
   - Turn on Launch at login **only from an installed copy**: `SMAppService.mainApp` registers whatever bundle is running, which today is `build/…/Release`.
2. **M6 remainder:** nothing on the budget, which is met at 0.17 %. Owner checks still worth doing: light mode, the click highlight, and a second display (the layer shows one image, so a display whose menu bar has a different tint may get the wrong colours). Optional: read only the SMC keys the menu bar extra or alert needs (unread groups stay `.unavailable`).

**Known behaviour worth knowing:**
- The hottest-P-core temperature alert can't re-arm while those sensors are idle (they only report under load); it re-arms the next time they report below threshold − 5 °C.
- CPU power on the 24 h chart is gapped while powermetrics isn't running; the hover reason there is the frozen-counter text ("…in the last 150 seconds"), not the mockup's powermetrics wording.
- `waitBeforeSampling` reads `snapshot?.date`, which the on-screen sample sets only once its task has run; if the loop wakes in that same instant, two samples can still land close together. `EnergyTracker.minimumWindow` covers power; `ThroughputTracker` and `ProcessTracker` have no such guard.
- Summary tiles in the Dashboard update with the chart buckets (every 10 s in the 1 h view), not every sample.

## Other open items

- **Not done, by choice:**
  - Ethernet link speed, because `ifi_baudrate` couldn't be verified without Ethernet connected.
  - The VPN shows "VPN", not the app name.
- **M6:** idle CPU down to 0.3 %, "—" coverage tests, README.
- **Later:** fan control (full speed from 60 °C, only raise the minimum, macOS thermal state overrides). First check whether SMC writes are accepted on 27.
