# Handoff — 2026-10-24 (end of M1)

## State

- **M0 and M1 done.** MacPulse builds with zero warnings, 31 tests pass, and the app runs as a real menu bar item showing live per-core P/E bars and a memory pie. The popover has a header (chip, RAM, uptime, thermal pill), a CPU section (big %, 60 s sparkline, per-core bars split P/E, user/system) and a memory section (used/total, app/wired/compressed bar, swap, cached files, pressure).
- Machine is now **macOS 27.0.1** (Xcode 26.6, Swift 6.3.3). SMC re-checked on 27 and still readable without root. IOReport not re-checked yet.
- Nothing committed yet (user hasn't asked). `MacPulse.xcodeproj` and `build/` are gitignored.
- Docs: `docs/plan.md` (decisions + task list, ticked through M1), `docs/feasibility.md`, `docs/design/menubar-mockup.html`, `CLAUDE.md`.

## Open items from M1

- Popover not yet checked in dark mode (needs the system appearance switched; don't change it without asking).
- Idle overhead: **0.5 % CPU**, 12 MB footprint (Release, 2 s refresh, popover closed). Budget is 0.3 %. Profiling shows the cost is AppKit redrawing the status item image every sample. Rounding values to visible steps didn't help (bars change every sample) and was reverted. Next idea for M6: a layer-backed custom view in the status item instead of a new `NSImage` per sample.
- On macOS 27 the popover is quite translucent over busy windows. It's native behaviour; ask the user before adding an opaque background.

## Gotchas learned

- `MacPulseCore` must be a **static** framework. With hardened runtime and ad-hoc signing, a dynamic framework fails to load in Release ("different Team IDs"); Debug hides this.
- Run `xcodegen generate` after adding or removing files, or the new files won't compile.
- In the IODeviceTree, `logical-cpu-id` is a CFNumber while `cluster-type` is raw bytes (`"E\0"`/`"P\0"`). `CoreTopology.integer` accepts both.
- In SwiftUI, use `.focusable(false)` on popover buttons; `.focusEffectDisabled()` didn't remove the initial focus ring.
- Popover screenshots for checking: `osascript -e 'tell application "System Events" to tell process "MacPulse" to click menu bar item 1 of menu bar 1'`, then `screencapture -x`.

## Next steps

1. Start M2: re-verify IOReport "Energy Model" on macOS 27, then `IOReportBridge` (dlopen) + `IOReportPowerCollector` + power section. Add `Provenance` with it.
2. M3 (SMC temps/fans, read-only), M4 (processes), D1 (Dashboard/Settings HTML mockups for approval), M5, M6.

## Verified facts worth not re-deriving

- SMC without root: 2 fans (`F0Ac`/`F1Ac`, 0 RPM at idle, ranges 1350–5349 / 1458–5777), CPU `Tp*`, GPU `Tg*`. On macOS 27: 54 plausible `Tp*`, 10 `Tg*`.
- IOReport "Energy Model" (on 26.5): CPU ≈ 10.9 W, GPU ≈ 0.35 W, DRAM ≈ 1.6 W without root. Units vary per channel.
- HID PMU temperature sensors read 5–25 °C lower than SMC `Tp*`; fallback only, never mixed.
- CPUs 0–3 are efficiency cores and 4–11 are performance cores on this M2 Pro (read at runtime, not hard-coded).
