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
| **GPU power** | `libIOReport` "Energy Model" → `GPU Energy` (nJ), energy delta per interval | Undocumented (private dylib) | Yes, on 26.5 and 27.0.1 (≈ 0.35 W idle) | Medium-high | The only energy counter of 9,542 IOReport channels that still advances every second on macOS 27 |
| **CPU / ANE / DRAM power** | `libIOReport` "Energy Model" → `CPU Energy`, `EACC_CPU`/`PACC*_CPU`, `ANE0`, `DRAM0` (mJ) | Undocumented (private dylib) | **26.5: live** (CPU ≈ 10.9 W, DRAM 1.6 W). **27.0.1: frozen for unprivileged apps** | 26.x: medium-high. 27: unavailable | On 27 the raw counters didn't change for 122 s, even with 8 cores fully loaded. They occasionally jump by hundreds of joules at irregular times, probably when a privileged client reads them. `powermetrics` imports no extra refresh call. MacPulse shows these as unavailable when the counter stops advancing, never as 0 W |
| **CPU temperature** | SMC keys `Tp**` (54 keys on M2 Pro, two groups of 27) | Undocumented (AppleSMC user client) | Yes on 27.0.1, **only while the performance cores are busy** | Medium | At idle every `Tp*` key reads placeholders of 0–8.4 °C. In 90 s of normal idle, valid values appeared in only four 1-second bursts, so MacPulse shows "—" rather than holding a stale value. Under load all 54 read 55–69 °C and match the C probe. No `Tp*` key reacts when only the efficiency cores are busy. Show **CPU (max / avg of plausible die sensors, 20–110 °C)**, never "core N" |
| **GPU temperature** | SMC keys `Tg**` | Undocumented | Yes (50–57 °C) | Medium | Same caveat |
| Other temps (SSD, ambient, palm rest) | SMC `TH0*`, `TaL*`/`TaR*` | Undocumented | Yes | Low-medium | Diagnostics window only, with raw key names |
| Other SMC families | `Te*` (3 keys, 37–55 °C), `Tf*` (stuck at 88.2 °C under any load), `TPD*` (~36 °C) | Undocumented | Yes | Low | Not used for CPU temperature. `Te*` follows load but has no proven mapping (loading only the efficiency cores barely moved it); `Tf*` doesn't change, so it isn't a usable temperature. List them in the M5 diagnostics table only |
| HID temperatures | `IOHIDEventSystemClient` (usage page 0xff00/5): "PMU tdie/tdev/TP*" | Undocumented | Yes | — | **Not used.** Under 15 s of full load, HID "tdie" moved 37.8 → 38.7 °C while SMC `Tp*` read 66.7 °C, so it doesn't track CPU load |
| **Fan RPM (actual / min / max / target / mode)** | SMC `FNum`, `F{n}Ac/Mn/Mx/Tg/Md` | Undocumented | Yes (2 fans, 1350–5349 and 1458–5777 RPM) | High | Fans were **0 RPM** at idle. Apple Silicon parks fans at low load, so the UI shows "Off" rather than an error |
| Per-process CPU and memory | `proc_listallpids` + `proc_pid_rusage(RUSAGE_INFO_V6)` (`ri_user_time`/`ri_system_time`, `ri_phys_footprint`) | Public (libproc) | Yes on 27.0.1 | High | CPU times are **Mach ticks** (× 125/3 for ns), verified against `getrusage` in a live test. A full scan of ~1,040 processes takes ~1.6 ms. ~310 root-owned processes (WindowServer, launchd, …) return EPERM and are counted as hidden; `kernel_task` returns ESRCH. Processes that live < ~2 s (short compiler jobs) never appear: they need two samples |
| Per-process power | `proc_pid_rusage` v6 `ri_energy_nj` | Public header, sparse docs | Yes on 27.0.1, for other processes too: a `yes` child read 4.6–4.9 W at 100 % of one core, advancing every second | Medium-high | Shown as **Power** in watts. Not Activity Monitor's "Energy Impact", which uses an undisclosed formula |
| App attribution | `responsibility_get_pid_responsible_for_pid` (exported by libsystem, found with `dlsym`) | Undocumented | Yes on 27.0.1, no admin rights | Medium-high | Firefox helpers → Firefox, terminal commands → the terminal app, services → themselves. Missing symbol → each process stands alone |
| `powermetrics` | `/usr/bin/powermetrics -f plist` (`processor.cpu_power/gpu_power/ane_power`, mW; `elapsed_ns`) | Privileged (opt-in sudo rule) | Yes on 27.0.1: live CPU ≈ 1.5–3.5 W, GPU ≈ 0.1–0.3 W | High | Used only when the user installs the rule, only while the popover is open. No DRAM figure |
| **Fan control (writes)** | SMC writes `F{n}Md`, `F{n}Tg` (and `Ftst` unlock on Apple Silicon) | Privileged + undocumented | **Not attempted** | — | Needs a root helper (`SMAppService` daemon). Risk: the SMC firmware reclaims control, and a write can stick across sleep. **Out of scope for the MVP.** Investigation only (see below) |

## Out of scope

- **Whole-system power and battery** (charge, health, cycles, adapter, `PowerTelemetryData`): covered by the separate `../aldente-free` project, so MacPulse does not duplicate it.

## Decisions

1. **No admin rights by default.** Every metric works as a normal user. **Amended 2026-10-24 (user decision):** because macOS 27 freezes CPU energy for unprivileged apps, MacPulse can optionally run `powermetrics` through a sudo rule the user installs, pinned to exact arguments (`docs/admin-power.md`). `powermetrics` holds the private entitlement `com.apple.private.pmgr.nrg.reporting`, which is likely what unlocks live counters; root alone probably isn't enough, so a self-written root helper was rejected. SMC writes stay excluded.
2. **Not sandboxed / not App Store.** The AppleSMC user client and IOReport are blocked by the App Sandbox. Distribution: Developer ID / local build. Hardened Runtime stays on.
3. **Undocumented sources sit behind a protocol** (`SensorReading` providers). If a key or symbol disappears, that provider reports `.unavailable(reason)` and the UI shows "—" with a tooltip. Nothing crashes and nothing substitutes another sensor.
4. **IOReport loaded via `dlopen`/`dlsym`**, not linked, so a missing symbol degrades gracefully instead of failing at launch.
7. **Staleness guard for energy counters.** A counter is only trusted while it advances. `CPU Energy` is never legitimately flat, so if it hasn't changed for 10 s, every PMGR channel (CPU, ANE, DRAM) is reported unavailable. `GPU Energy` comes from a different driver and is guarded on its own. SMC `P*` keys are not used as a stand-in: their meanings are undocumented.
5. **Temperature keys are discovered, not hard-coded.** At launch we enumerate SMC keys once (`#KEY`, ~2,200 keys, about 30 ms), keep the `Tp*`/`Tg*` keys with type `flt ` and values in a plausible range (10–110 °C), then poll only that set.
6. **Labelling rule:** every value carries a `Provenance` (`.official`, `.undocumented`, `.derived`) shown in the diagnostics window and in tooltips.

## Fan-control investigation (deferred, no writes)

- Known-community approach on Apple Silicon: as root, write `Ftst=1`, then `F{n}Md=1` (forced) and `F{n}Tg=<rpm>`. Restore `F{n}Md=0` on exit/sleep.
- Requirements: a privileged helper registered with `SMAppService.daemon`, XPC with code-signing requirements, a watchdog that restores automatic mode if the app dies, and handling for sleep/wake.
- Risk assessment: a wrong value can't override thermal protection (the SMC still throttles and trips), but it can leave fans at the wrong speed until reboot. **Recommendation:** a separate milestone with an explicit opt-in, read-only until then.

## Measured overhead budget (targets, validated in M6)

- Idle CPU at 2 s refresh with the popover closed: **< 0.3 %** of one core.
- Resident memory: **< 40 MB**.
- With the popover closed, sample only the metrics shown in the menu bar. Sample everything only while the popover or window is visible.
