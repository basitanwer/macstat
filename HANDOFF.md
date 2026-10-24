# Handoff — 2026-10-24 (end of M4)

## State

- **M0 and M1 done.** MacPulse builds with zero warnings, 31 tests pass, and the app runs as a real menu bar item showing live per-core P/E bars and a memory pie. The popover has a header (chip, RAM, uptime, thermal pill), a CPU section (big %, 60 s sparkline, per-core bars split P/E, user/system) and a memory section (used/total, app/wired/compressed bar, swap, cached files, pressure).
- Machine is now **macOS 27.0.1** (Xcode 26.6, Swift 6.3.3). SMC re-checked on 27 and still readable without root. IOReport not re-checked yet.
- Nothing committed yet (user hasn't asked). `MacPulse.xcodeproj` and `build/` are gitignored.
- Docs: `docs/plan.md` (decisions + task list, ticked through M1), `docs/feasibility.md`, `docs/design/menubar-mockup.html`, `CLAUDE.md`.

## Open items from M1

- Idle overhead: **0.5 % CPU**, 13 MB footprint flat over 3 min (Release, 2 s refresh, popover closed; re-measured after M2). Power is sampled only while the popover is open: sampling IOReport every 2 s added 0.2 % CPU. Budget is 0.3 %. Profiling shows the cost is AppKit redrawing the status item image every sample. Rounding values to visible steps didn't help (bars change every sample) and was reverted. Next idea for M6: a layer-backed custom view in the status item instead of a new `NSImage` per sample.
- On macOS 27 the popover is quite translucent over busy windows. It's native behaviour; ask the user before adding an opaque background.

## Gotchas learned

- `MacPulseCore` must be a **static** framework. With hardened runtime and ad-hoc signing, a dynamic framework fails to load in Release ("different Team IDs"); Debug hides this.
- Run `xcodegen generate` after adding or removing files, or the new files won't compile.
- In the IODeviceTree, `logical-cpu-id` is a CFNumber while `cluster-type` is raw bytes (`"E\0"`/`"P\0"`). `CoreTopology.integer` accepts both.
- In SwiftUI, use `.focusable(false)` on popover buttons; `.focusEffectDisabled()` didn't remove the initial focus ring.
- Xcode 26.6 on macOS 27 prints CoreSimulator/DVTCoreDevice plugin errors during `xcodebuild`; they're harmless for this macOS-only project. Filter on `** BUILD` / `** TEST` lines.
- Popover screenshots for checking: `osascript -e 'tell application "System Events" to tell process "MacPulse" to click menu bar item 1 of menu bar 1'`, then `screencapture -x`.

## M2 finding (macOS 27)

IOReport "Energy Model": only `GPU Energy` (nJ) still advances. `CPU Energy`, cluster CPU, `ANE0` and `DRAM0` (mJ) stayed frozen for 122 s under full load, with rare irregular jumps. There's no unprivileged refresh call (`powermetrics` imports nothing extra) and no other live energy channel among 9,542. Decision: ship GPU power; CPU/ANE/DRAM show "—" with the reason whenever their counter stops advancing (so 26.x still gets them). Don't substitute SMC `P*` keys.

## Optional admin route (in progress, uncommitted)

- User chose the opt-in sudo rule for `powermetrics` (reviewed by a Fable agent: `powermetrics` has the private entitlement `com.apple.private.pmgr.nrg.reporting`, so a self-written root helper likely still sees frozen counters).
- Code done and tested (55 tests): `PowermetricsParser`, `PowermetricsMonitor`, `ChipPower.overriding`, source tooltips, `docs/admin-power.md`.
- The session's permission classifier blocked installing `/etc/sudoers.d/macpulse`; the user installs it from Terminal (command in `docs/admin-power.md`).
- After it's installed: open the popover, confirm live CPU power with the powermetrics tooltip, and measure overhead while the popover is open (expected 1–3 % of a core).
- `proc_pid_rusage` `ri_energy_nj` still advances unprivileged on 27; use it for M4's energy column.

## M3 (uncommitted at time of writing)

- Read-only SMC client, decoders, sensor catalog, Temperature & fans section. 71 tests, including a live test of this Mac's fan limits.
- CPU temperature (`Tp*`) is only valid while the performance cores are busy. Owner chose a **Chip** tile = average of the always-reporting `Te*`/`Tg*` sensors (first built as hottest, then all-sensor average; switched because waking P-cores made it jump), P-core avg/max in the detail line. These sensors read ~55–58 °C in a heavy build vs P-cores 63–84 °C, so the 70 °C alert may need the P-core average (decide in M5) (about 45 °C idle, matching what iStat showed them), with "P-cores idle" or the P-core max in the detail line. Thresholds from the owner: orange at 60 °C (fans should be flat out), red at 70 °C (machine stalls); alert at 70 °C for 30 s.
- "Show sensors" expands every plausible reading by group; verified to build and test, not yet clicked open (popover isn't scriptable).
- Excluded on evidence: `Te*` (no proven mapping), `Tf*` (stuck at 88.2 °C), HID (doesn't track load).

## M4 (committed as 8d910e2; app grouping uncommitted at time of writing)

- Top apps: processes grouped by responsible app (`responsibility_get_pid_responsible_for_pid`), CPU / Memory / Power tabs, 90 tests. CPU times are Mach ticks (live test vs `getrusage`). Names: kernel process name, path only to undo 15–16 char truncation (versioned installs like `versions/2.1.310` otherwise show as a number).
- Popover open costs ~2.4 % CPU (MacPulse) + 1.9 % (powermetrics). Closed cost unchanged (0.48 %).
- When testing popover behaviour, ask the user not to use the mouse: any click closes the transient popover and invalidates measurements.

## Next steps

1. M2 done (uncommitted at time of writing): `IOReportEnergyReader`, `EnergyTracker`, Power section. 48 tests pass. Next is M3. Open question for the user: on macOS 27 three of four power rows are always "—" (hide them, or keep?).
2. M3 (SMC temps/fans, read-only), M4 (processes), D1 (Dashboard/Settings HTML mockups for approval), M5, M6.

## Verified facts worth not re-deriving

- SMC without root: 2 fans (`F0Ac`/`F1Ac`, 0 RPM at idle, ranges 1350–5349 / 1458–5777), CPU `Tp*`, GPU `Tg*`. On macOS 27: 54 plausible `Tp*`, 10 `Tg*`.
- IOReport "Energy Model" (on 26.5): CPU ≈ 10.9 W, GPU ≈ 0.35 W, DRAM ≈ 1.6 W without root. Units vary per channel.
- HID PMU temperature sensors read 5–25 °C lower than SMC `Tp*`; fallback only, never mixed.
- CPUs 0–3 are efficiency cores and 4–11 are performance cores on this M2 Pro (read at runtime, not hard-coded).
