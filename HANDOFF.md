# Handoff — 2026-10-24

## State

MacPulse is a working menu bar app. M0–M4 and the network feature (N0–N6, except the items below) are committed on `main`: the power-spike fix and the network work are the two latest commits. Ask the owner before committing.

- **Menu bar:** one item: per-core bars (8 performance, gap, 4 lighter efficiency), memory pie, then the network part: a mirrored graph (upload above the centre line in the menu bar's text colour, download below in red, each half scaled to its own 60 s peak with a 16 KB/s floor) and fixed-width stacked rates (↑ / ↓).
  - The item is **no longer a template image** (template images are one colour). `StatusItemController` resolves colours under the button's `effectiveAppearance` and redraws on its KVO change. Side effect: no highlight inversion while pressed.
- **Popover: two pages** under the header, switched by a segmented control. It always opens on **System** (owner's choice; an earlier version picked the page from where the item was clicked). Clicking the item while open closes it.
  - **System:** CPU, Memory, Power, Temperature & fans, Top apps (unchanged from M4).
  - **Network:** rates + mirrored graph; primary interface card (Wi-Fi: standard, band, channel, width, signal/noise with bars, rate, security; no network name: no Location permission, owner's decision); addresses (local IPv4/IPv6, router, DNS, public IPv4/IPv6), click to copy with "Copied"; "Show interfaces" for the other active ones (VPN etc.) with their rates; Apps using the network (Download / Upload), grouped by responsible app.
- **Sampling per page** (`MetricsStore.visibleDetail`, set from `PopoverPage.detail`): while closed only CPU, memory and primary-interface throughput (one `IFMIB_IFDATA` sysctl) run. System page adds power, SMC, processes; Network page adds interface details, `nettop` and the public IP lookup.
- **Tests:** 152, all passing; zero warnings. Live tests compare against `netstat -ib`, `ipconfig getifaddr`, real `nettop` output and one real icanhazip request.
- **Overhead (Release, 2 s refresh):**

  | State | MacPulse | Children | Footprint |
  |---|---|---|---|
  | Closed | 0.51 % final build (0.46 % on the N2 build; 0.48 % before network) | none | 15 MB |
  | Network page | 1.25 % (31 s window) | nettop ≈0.5 % (~10 ms per run) | 42 MB |
  | System page | 2.4 % (M4 figure) | powermetrics 1.9 % | 33 MB |

  The idle budget is 0.3 %, still an M6 item. Measured with `ps` CPU time over 180 s each; runs vary by about ±0.05 %, so the network part adds little or nothing at idle.

**Docs:** `docs/plan.md` (locked decisions incl. the network row, task list; resume from the first unchecked task), `docs/feasibility.md` (Network section has the N1 results), `docs/design/network-mockup.html` (approved, also published as a private artifact), `docs/design/menubar-mockup.html`, `docs/admin-power.md`, `CLAUDE.md`.

## Verified with the owner (2026-10-24, screenshots)

- Network page: live rates/graph, Wi-Fi card, all addresses incl. public IPv4/IPv6 (public IPv6 = the temporary local one, as expected without NAT), apps grouped (Spotify, Ghostty, mDNSResponder…).
- System page shown with powermetrics running and nettop not (reached via the old click-target switching, since replaced by always opening on System).
- That screenshot showed **CPU 482.7 W / Memory 58.9 W**: a pre-existing EnergyTracker bug, fixed (see below).
- After the fix and the "always open on System" change, the owner confirmed: the popover opens on System, Power shows "—" then normal watts with no spike, and copying an address pastes correctly.

## Facts that cost time to establish (macOS 27.0.1, M2 Pro)

- **Interface counters:** `NET_RT_IFLIST2` and `getifaddrs` give unprivileged apps byte counts **truncated to 32 bits and rounded down to 1 KiB** (en0 read 2,031,131,648 = 6,326,099,577 mod 2³², rounded). `netstat` is exact only through the private entitlement `com.apple.private.network.statistics`. `sysctl` `net.link.generic.ifdata.<index>.general` (`IFMIB_IFDATA`) is exact 64-bit without admin rights.
- **nettop:** streaming (`-L 0 -s 2`) costs **~140 % of a core**; one-shot `-L 1` ~10 ms. Per-process totals cover only *open* connections and fall when one closes (36.7 MB → 0), so `ConnectionTrafficTracker` tracks each connection; short transfers between samples are still missed. Format details (dots/spaces in names, empty counts for listeners, duplicate `udp4 *:*<->*:*`, `quic6`) are in feasibility and the parser tests. Unknown output → unavailable, never guessed.
- **IOReport catch-up jump:** when powermetrics starts it wakes the frozen IOReport counters, which jump by everything accumulated while frozen. A baseline taken just before (opening the System page) turned that into 482 W. `EnergyTracker` now discards the first change after any baseline, so power appears one sample later (~4 s after the System page opens); GPU too, as the rule applies to every group.
- **CoreWLAN without Location permission:** RSSI, noise, rate, channel/band/width, PHY, security work; SSID, BSSID and country are nil. 320 MHz isn't in the SDK's `CWChannelWidth`, so it isn't named.
- **Public IP:** `ipv4.icanhazip.com` / `ipv6.icanhazip.com` return the bare address + newline (~30 ms, Cloudflare). Plain `icanhazip.com` returned IPv6 here. Without IPv6 the v6 host fails to resolve. Responses are validated with `inet_pton` (a captive portal's HTML is rejected).
- **CPU power:** IOReport CPU, ANE and DRAM energy counters are frozen for unprivileged apps on 27; only `GPU Energy` (nJ) advances. Live CPU power comes from `powermetrics` through the owner's opt-in sudo rule (`/etc/sudoers.d/macpulse`). `EnergyTracker` reports flat or long-frozen counters as unavailable, never 0 W.
- **Temperatures:** SMC `Tp*` only report while the performance cores are busy (0–8.4 °C placeholders at idle). The Chip tile averages the always-reporting `Te*` and `Tg*` sensors; orange from 60 °C, red from 70 °C. `Tf*` is stuck at 88.2 °C; HID sensors don't track load.
- **Fans:** no `F0ID`/`F1ID`, so "Fan 1/2". Limits 1350–5349 and 1458–5777 rpm.
- **Processes:** `proc_pid_rusage` CPU times are Mach ticks (× 125/3); `ri_energy_nj` advances for other processes; ~310 root processes are hidden (EPERM); `responsibility_get_pid_responsible_for_pid` (via `dlsym`) groups helpers under their app, also used for network apps.
- **IODeviceTree:** `logical-cpu-id` is a CFNumber, `cluster-type` raw bytes. CPUs 0–3 efficiency, 4–11 performance.

## Gotchas

- `MacPulseCore` must stay a **static** framework (ad-hoc signing + hardened runtime rejects a dynamic one in Release).
- Run `xcodegen generate` after adding or removing files.
- Xcode 26.6 on macOS 27 prints CoreSimulator/DVTCoreDevice plugin errors; harmless. Filter on `** BUILD` / `** TEST` / `Test run with` / `.swift:` lines.
- The running Release build lives in `build/` (`xcodebuild … -configuration Release -derivedDataPath build`), gitignored.
- **Swift 6:** static `CFArray`/`NSFont` constants aren't Sendable (use strings, or `@MainActor` on the enum); a `@MainActor` enum's nested struct isn't isolated, so store derived values instead of computing from the enum's statics; a `Process` can't be captured by a `@Sendable` timer closure (`NettopReader` captures the pid, safe because the child isn't reaped until after a lock-protected "finished" flag).
- **Swift Testing:** `#require` around a throwing or mutating call fails to compile; assign to a local first. `printf` rounds ties to even (`%.1f` of 1.25 is "1.2").
- **SwiftUI in the popover:** `.focusable(false)` on buttons and pickers.
- **Each page open adds one extra column** to the 60 s histories (`visibleDetail` takes an immediate sample, then the loop samples). Pre-existing pattern for CPU; not fixed.
- **Testing the popover:** scripted clicks can open it but can't reach its contents. **Ask the owner to click; never synthesise input.** `screencapture -x` (owner says "now"), `ps`, `pgrep` are fine.
- **No sudo:** give the owner the command instead.
- Test fixtures use documentation addresses only (192.0.2.x, 198.51.100.x, 203.0.113.x, 2001:db8::, 100.64.x). Don't paste live probe output with the owner's real addresses into the repo.

## Open items

1. **N1 sleep check:** sleep the Mac once and compare `IFMIB_IFDATA` counters before/after. The trackers already rebaseline after a gap > 15 s.
2. **N6 remainder:** network chart in the Dashboard and network settings (graph on/off, bits/bytes) are part of M5.
3. **Not done, by choice:** Ethernet link speed (`ifi_baudrate` unverified without Ethernet); VPN shows "VPN", not the app name (would need the network service's name).
4. **D1:** Dashboard and Settings HTML mockups, then **M5** (history, dashboard, settings, alerts, menu bar extras; 70 °C alert source: Chip average or sustained P-core average).
5. **M6:** idle CPU → 0.3 % (try a layer-backed status item view instead of a new `NSImage` per sample), "—" coverage tests, README.
6. **Owner check (from M3):** the expanded "Show sensors" list hasn't been seen.
7. **Later:** fan control (full speed from 60 °C, only raise the minimum, thermal state overrides). First check whether SMC writes are accepted on 27.
