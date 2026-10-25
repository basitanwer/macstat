# MacPulse

Native macOS menu bar system monitor (CPU, memory, thermal, chip power, temperatures, fans, processes) for Apple Silicon.

- Plan and task list: `docs/plan.md` (locked product decisions at the top; resume from the first unchecked task)
- Data sources, API tiers, confidence: `docs/feasibility.md`
- Approved designs: `docs/design/menubar-mockup.html` (menu bar + popover), `network-mockup.html`, `dashboard-mockup.html`, `settings-mockup.html`
- Optional admin rule for live CPU power: `docs/admin-power.md`
- Session handoff: `HANDOFF.md`

## Build

```sh
xcodegen generate            # project.yml -> MacPulse.xcodeproj (gitignored); rerun after adding/removing files
xcodebuild -scheme MacPulse -destination 'platform=macOS' build test
```

Swift 6 strict concurrency, warnings are errors, macOS 14+, ad-hoc signing, no sandbox (SMC/IOReport need it off), no third-party packages.

## Layout

- `Sources/MacPulseCore/` — static framework (must stay static: ad-hoc signing + hardened runtime rejects a dynamic one), no UI imports, unit-tested: `Model/`, `Hardware/` (Mach/sysctl/IOKit/SMC/IOReport readers), `Calculation/` (pure delta math), `Sampling/` (Sampler actor, MetricsStore), `History/`, `Alerts/`, `Settings/` (menu bar options, units), `Formatting/`
- `Sources/MacPulse/` — app: `App/` (AppKit: status item, popover, menu bar renderer), `UI/` (SwiftUI popover sections, `Dashboard/`, `Settings/`, `Components/`)
- `Tests/MacPulseCoreTests/` — Swift Testing

## Rules

- Never fabricate a reading or substitute an unrelated sensor. Missing data is `Reading.unavailable(reason:)` and renders as "—" with the reason as a tooltip.
- Label undocumented sources (SMC, IOReport, HID) as such; keep them behind small readers that fail gracefully. IOReport is loaded via `dlopen`.
- No admin rights by default and no SMC writes. One opt-in exception (user decision, 2026-10-24): `powermetrics` via a password-free sudo rule pinned to exact arguments, for live CPU power on macOS 27 (`docs/admin-power.md`). The app must keep working without it. Fan control is a separate future milestone.
- Out of scope: whole-system power and battery (the user builds that in `../aldente-free`).
- Hardware readers are stateless `Sendable` structs; state and delta math live in the Sampler and pure calculators so they can be tested with fakes.
- New UI surfaces get an HTML mockup approved by the user before implementation.
- Keep files small and focused; no force unwraps; no dead code or speculative abstractions.
