# MacPulse — Hardware Measurement Feasibility

Verified on 2026-10-24 on the target machine: **MacBook Pro 16" M2 Pro (8P + 4E cores), 32 GB, macOS 26.5.2, Xcode 26.6, Swift 6.3.**
Every "Verified" row below was read live on this Mac by a non-root process, using throwaway C/Obj-C probes (not part of the app).

**Re-check after updating to macOS 27.0.1 (same day):** SMC reads still work without root (2,360 keys, up from 2,232; 54 plausible `Tp*` CPU sensors, 10 `Tg*` GPU sensors; both fans readable). CPU/memory paths verified by the M1 build. **IOReport on 27:** all channels still exist, but only `GPU Energy` advances; CPU/ANE/DRAM energy counters are frozen for unprivileged readers (see the power rows).

## API classification

| Tier | Meaning |
|---|---|
| **Public** | Documented Apple API; stable; App Store-safe |
| **Undocumented** | Exported symbol or IOKit user client with no docs; works unprivileged today and could change in any macOS release |
| **Privileged** | Needs root (sudo or a privileged helper) |
| **Derived** | Calculated by MacPulse from other readings; labelled as such in the UI |

## Findings by metric

| Metric | Source | Tier | Verified | Confidence | Notes |
|---|---|---|---|---|---|
| CPU usage (total, per core, P/E split) | `host_processor_info` tick deltas | Public | Yes | High | Core cluster sizes come from `hw.perflevel0/1.logicalcpu` (8 P, 4 E) |
| Load average, uptime | `getloadavg`, `sysctl kern.boottime` | Public | Yes | High | |
| Memory used / wired / compressed / app / cached | `host_statistics64(HOST_VM_INFO64)` + `hw.memsize` | Public | Yes | High | We compute "used" with Activity Monitor's formula (app + wired + compressed) |
| Memory pressure | `DispatchSource.makeMemoryPressureSource` + `kern.memorystatus_vm_pressure_level` | Public | Yes | High | Event-driven, so it adds no polling cost |
| Swap | `sysctl vm.swapusage` | Public | Yes | High | |
| Thermal state | `ProcessInfo.thermalState` + notification | Public | Yes | High | Coarse (nominal/fair/serious/critical); the only *official* thermal signal |
| **GPU power** | `libIOReport` "Energy Model" → `GPU Energy` (nJ), energy delta per interval | Undocumented (private dylib) | Yes, on 26.5 and 27.0.1 (≈ 0.35 W idle) | Medium-high | The only energy counter of 9,542 IOReport channels that still advances every second on macOS 27. **Checked in M5:** it advances in steps of about a second (1 s reads alternate 0.00 / 0.44 J around a 0.22 W mean), so a window much shorter than a second can turn one step into a spike; it does not jump when powermetrics starts (only CPU catches up, ~38 J) |
| **CPU / ANE / DRAM power** | `libIOReport` "Energy Model" → `CPU Energy`, `EACC_CPU`/`PACC*_CPU`, `ANE0`, `DRAM0` (mJ) | Undocumented (private dylib) | **26.5: live** (CPU ≈ 10.9 W, DRAM 1.6 W). **27.0.1: frozen for unprivileged apps** | 26.x: medium-high. 27: unavailable | On 27 the raw counters didn't change for 122 s, even with 8 cores fully loaded. They occasionally jump by hundreds of joules at irregular times, probably when a privileged client reads them. `powermetrics` imports no extra refresh call. MacPulse shows these as unavailable when the counter stops advancing, never as 0 W |
| **CPU temperature** | SMC keys `Tp**` (54 keys on M2 Pro, two groups of 27) | Undocumented (AppleSMC user client) | Yes on 27.0.1, **only while the performance cores are busy** | Medium | At idle every `Tp*` key reads placeholders of 0–8.4 °C. In 90 s of normal idle, valid values appeared in only four 1-second bursts, so MacPulse shows "—" rather than holding a stale value. Under load all 54 read 55–69 °C and match the C probe. No `Tp*` key reacts when only the efficiency cores are busy. Show **CPU (max / avg of plausible die sensors, 20–110 °C)**, never "core N" |
| **GPU temperature** | SMC keys `Tg**` | Undocumented | Yes (50–57 °C) | Medium | Same caveat |
| Other temps (SSD, ambient, palm rest) | SMC `TH0*`, `TaL*`/`TaR*` | Undocumented | Yes | Low-medium | Not shown |
| Other SMC families | `Te*` (3 keys, 37–55 °C), `Tf*` (stuck at 88.2 °C under any load), `TPD*` (~36 °C) | Undocumented | Yes | Low | Not used for CPU temperature. `Te*` follows load but has no proven mapping (loading only the efficiency cores barely moved it); `Tf*` doesn't change, so it isn't a usable temperature. `Te*` became part of the Chip average in M3 (owner's choice: it reports at idle); `Tf*` and `TPD*` aren't used |
| HID temperatures | `IOHIDEventSystemClient` (usage page 0xff00/5): "PMU tdie/tdev/TP*" | Undocumented | Yes | — | **Not used.** Under 15 s of full load, HID "tdie" moved 37.8 → 38.7 °C while SMC `Tp*` read 66.7 °C, so it doesn't track CPU load |
| **Fan RPM (actual / min / max / target / mode)** | SMC `FNum`, `F{n}Ac/Mn/Mx/Tg/Md` | Undocumented | Yes (2 fans, 1350–5349 and 1458–5777 RPM) | High | Fans were **0 RPM** at idle. Apple Silicon parks fans at low load, so the UI shows "Off" rather than an error |
| Per-process CPU and memory | `proc_listallpids` + `proc_pid_rusage(RUSAGE_INFO_V6)` (`ri_user_time`/`ri_system_time`, `ri_phys_footprint`) | Public (libproc) | Yes on 27.0.1 | High | CPU times are **Mach ticks** (× 125/3 for ns), verified against `getrusage` in a live test. A full scan of ~1,040 processes takes ~1.6 ms. ~310 root-owned processes (WindowServer, launchd, …) return EPERM and are counted as hidden; `kernel_task` returns ESRCH. Processes that live < ~2 s (short compiler jobs) never appear: they need two samples |
| Per-process power | `proc_pid_rusage` v6 `ri_energy_nj` | Public header, sparse docs | Yes on 27.0.1, for other processes too: a `yes` child read 4.6–4.9 W at 100 % of one core, advancing every second | Medium-high | Shown as **Power** in watts. Not Activity Monitor's "Energy Impact", which uses an undisclosed formula |
| App attribution | `responsibility_get_pid_responsible_for_pid` (exported by libsystem, found with `dlsym`) | Undocumented | Yes on 27.0.1, no admin rights | Medium-high | Firefox helpers → Firefox, terminal commands → the terminal app, services → themselves. Missing symbol → each process stands alone |
| `powermetrics` | `/usr/bin/powermetrics -f plist` (`processor.cpu_power/gpu_power/ane_power`, mW; `elapsed_ns`) | Privileged (opt-in sudo rule) | Yes on 27.0.1: live CPU ≈ 1.5–3.5 W, GPU ≈ 0.1–0.3 W | High | Used only when the user installs the rule, only while chip power is on screen (popover System page, Dashboard, or the chip power menu bar extra). No DRAM figure |
| **Fan control (writes)** | SMC writes `F{n}Md`, `F{n}Tg` (and `Ftst` unlock on Apple Silicon) | Privileged + undocumented | **Not attempted** | — | Needs a root helper (`SMAppService` daemon). Risk: the SMC firmware reclaims control, and a write can stick across sleep. **Out of scope for the MVP.** Investigation only (see below) |

## Network (added 2026-10-24, owner request; verified live in N1 on macOS 27.0.1, M2 Pro)

| Metric | Source | Tier | Verified | Confidence | Notes |
|---|---|---|---|---|---|
| Upload / download throughput per interface | `sysctl` `net.link.generic.ifdata.<index>.general` (`CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, index, IFDATA_GENERAL`) → `ifmibdata.ifmd_data` (`if_data64`) | Public (BSD) | **Yes**: en0 6,326,312,629 B in vs `netstat -ib` 6,326,312,805 B a moment later; exact, 64-bit, no admin rights | High | One sysctl per watched interface (only the primary one while the popover is closed). **Not** `NET_RT_IFLIST2` or `getifaddrs`: for unprivileged processes macOS 27 returns those byte counters truncated to 32 bits and rounded down to 1 KiB (en0 read 2,031,131,648 = 6,326,099,577 mod 2³² rounded to 1,024; utun0's 100 B out read 0). `netstat` gets exact values through the private entitlement `com.apple.private.network.statistics`. Across sleep (verified 2026-10-24): en0 kept its index and its counters kept counting up (no reset), matching `netstat` exactly after wake. The tracker still starts a new baseline after any gap over 15 s |
| Interfaces and their kind | `SCNetworkInterfaceCopyAll` (SystemConfiguration) + `getifaddrs` | Public | **Yes**: types `IEEE80211` (en0 "Wi-Fi"), `Ethernet` (en1–3 "Thunderbolt 1–3", en4–6 "Ethernet Adapter"), `Bridge` (bridge0 "Thunderbolt Bridge"); tunnels have no description. `SCNetworkInterfaceCopyAll` takes ~4 ms, so it's cached until a new interface name appears | High | A `utun` with a routable address is shown as "VPN" (Tailscale's `utun4`); system `utun0–3/5–7`, `awdl0` and `llw0` carry only link-local addresses and are hidden. Ethernet link speed (`ifi_baudrate`) not shown: unverified, no Ethernet connected |
| Primary interface, router, DNS | `SCDynamicStore` `State:/Network/Global/IPv4` (`PrimaryInterface`, `Router`) and `/IPv6`, `State:/Network/Global/DNS` (`ServerAddresses`) | Public | **Yes** (~0.2 ms): primary `en0`; IPv6 router is link-local (`fe80::1`), so only the IPv4 router is shown; global DNS is Tailscale's resolver (100.100.100.100) while it runs | High | Primary interface followed by change notifications (`PrimaryInterfaceMonitor`), not polled |
| Local IPv4 / IPv6 addresses | `getifaddrs` + `getnameinfo` | Public | **Yes** (~0.5 ms), matches `ipconfig getifaddr` (live test). en0 has one IPv4 and two global IPv6 (stable + temporary); the public IPv6 equals the temporary one (no NAT) | High | Link-local addresses left out. Copy on click |
| Wi-Fi details | CoreWLAN `CWWiFiClient.shared().interface()` | Public | **Yes, without Location permission** (status not determined): RSSI −45 dBm, noise −98 dBm, transmit rate 573 Mbps, channel 149 / band 5 GHz / width 40 MHz, PHY mode 802.11ax, security WPA2 Personal, interface name, power state | High | `ssid()`, `bssid()` and `countryCode()` return nil without Location permission (owner decided not to ask). `hardwareAddress()` works but isn't shown |
| Public IPv4 / IPv6 | `https://ipv4.icanhazip.com`, `https://ipv6.icanhazip.com` (Cloudflare) | Network request to a third party | **Yes**: plain text, the address plus a newline, `text/plain`, ~30 ms each. Without IPv6 the v6 host fails to resolve (it has no A record; `curl -4` → "Could not resolve host"). Plain `icanhazip.com` returned the IPv6 address here, so the stack-specific hosts are needed | High | Fetched only while the Network page shows, cached 10 min. Validate the body as an IPv4/IPv6 address; anything else → unavailable with the reason |
| Apps using the network | `nettop -L 1 -n -x -J bytes_in,bytes_out` (Apple CLI on the private NetworkStatistics framework), CSV, run once per sample | Public tool, undocumented output | **Yes** without admin rights, root processes included | Medium | See the nettop findings below |

### nettop findings (N1)

- **Streaming mode is unusable:** `nettop -P -L 0 -s 2` used **~140 % of a core** continuously (cpu time grew 2.8 s per 2 s). **One-shot** `-L 1` takes ~10 ms CPU and 0.01 s wall per run, so one run per 2 s sample ≈ 0.5 % of a core plus the spawn.
- **Totals only cover open connections.** A process row is the sum over its currently open sockets: a Python process downloading 40 MB read 36.7 MB, then 0 the moment the download's connection closed (while an idle socket kept it listed). Processes with no open sockets aren't listed at all; a 3 MB download that started and finished between samples never appeared. So per-process deltas undercount and go negative.
- **Per-connection rows fix most of this.** Without `-P`, each process line (`name.pid,in,out,`) is followed by its connections (`tcp4 192.0.2.100:57136<->198.51.100.135:5223,643119,587759,`). Same cost (~10 ms, ~160 lines). Plan: track each connection key (process + pid + protocol + addresses) and sum its growth; a connection first seen mid-session counts in full (it opened during the interval); a closed one loses at most one interval. Transfers that open and close entirely between samples are still missed.
- **Format details for the parser:** a header line `,bytes_in,bytes_out,` precedes each block; process names can contain dots and spaces (`2.1.310.88567`, `Spotify Helper.3004`), so split the pid on the **last** dot; listening sockets have empty values (`tcp4 *:22<->*:*,,,`); one process can list the same key more than once (`udp4 *:*<->*:*`), so sum duplicates.

## Out of scope

- **Whole-system power and battery** (charge, health, cycles, adapter, `PowerTelemetryData`): covered by the separate `../aldente-free` project, so MacPulse does not duplicate it.

## Decisions

1. **No admin rights by default.** Every metric works as a normal user. **Amended 2026-10-24 (user decision):** because macOS 27 freezes CPU energy for unprivileged apps, MacPulse can optionally run `powermetrics` through a sudo rule the user installs, pinned to exact arguments (`docs/admin-power.md`). `powermetrics` holds the private entitlement `com.apple.private.pmgr.nrg.reporting`, which is likely what unlocks live counters; root alone probably isn't enough, so a self-written root helper was rejected. SMC writes stay excluded.
2. **Not sandboxed / not App Store.** The AppleSMC user client and IOReport are blocked by the App Sandbox. Distribution: a local ad-hoc signed build (no Developer ID or notarization for now). Hardened Runtime stays on.
3. **Undocumented sources sit behind a protocol** (`SMCReading`, `EnergyReading`, `PrivilegedPowerSource`, `NetworkTrafficReading`). If a key or symbol disappears, that provider reports `.unavailable(reason)` and the UI shows "—" with a tooltip. Nothing crashes and nothing substitutes another sensor.
4. **IOReport loaded via `dlopen`/`dlsym`**, not linked, so a missing symbol degrades gracefully instead of failing at launch.
5. **Temperature keys are discovered, not hard-coded.** On the first sensor read we enumerate SMC keys once (`#KEY`, ~2,360 keys on 27, about 30 ms), keep the `Tp*`/`Tg*`/`Te*` keys with type `flt `, then poll only that set; each reading outside 20–110 °C is dropped.
6. **Labelling rule:** every reading has a `Provenance` (Official, Undocumented, Derived, Third party), listed in the Dashboard's Diagnostics table; popover tooltips name undocumented sources.
7. **Staleness guard for energy counters.** A counter is only trusted while it advances. `CPU Energy` is never legitimately flat, so if it hasn't changed for 10 s (150 s for the once-a-minute history read), every PMGR channel (CPU, ANE, DRAM) is reported unavailable. `GPU Energy` comes from a different driver and is guarded on its own. SMC `P*` keys are not used as a stand-in: their meanings are undocumented. The first change after any new baseline, and any window under 0.9 s, is discarded (IOReport catches up in one jump when powermetrics starts).

## Fan-control investigation (deferred, no writes)

- Known-community approach on Apple Silicon: as root, write `Ftst=1`, then `F{n}Md=1` (forced) and `F{n}Tg=<rpm>`. Restore `F{n}Md=0` on exit/sleep.
- Requirements: a privileged helper registered with `SMAppService.daemon`, XPC with code-signing requirements, a watchdog that restores automatic mode if the app dies, and handling for sleep/wake.
- Risk assessment: a wrong value can't override thermal protection (the SMC still throttles and trips), but it can leave fans at the wrong speed until reboot. **Recommendation:** a separate milestone with an explicit opt-in, read-only until then.

## Measured overhead budget (targets, validated in M6)

- Idle CPU at 2 s refresh with the popover closed: **< 0.3 %** of one core.
- Resident memory: **< 40 MB**.
- With the popover closed, sample only the metrics shown in the menu bar. Sample everything only while the popover or window is visible.
