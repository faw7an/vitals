# Vitals Dock — Design (approved: option A)

## Intent
Stop opening btop to check Mac vitals. Primary goal: notice heat early so it doesn't degrade battery health.
A native Dock-resident app. Dock tile shows live battery temp; clicking it springs a liquid-glass panel upward from the icon.

## Goals
- Dock tile: live battery temperature (e.g. `34°`), tinted amber/red on heat.
- Click tile -> glass panel grows upward from the icon (spring), Esc / click-away collapses it.
- Cards: Battery (temp, health %, cycles, charging), CPU (load, temp if readable), Memory (used, pressure), Thermal state.
- Does not add heat itself: poll ~2s with panel open, ~20s closed.

## Non-goals
- Real Dock widgets (no public API), App Store distribution, notifications, history charts, fan control, third-party dependencies.

## Anti-goals
- Wrong/stale temperature shown as truth. If a sensor can't be read, hide the card/value.
- Monitor itself becoming a top CPU consumer.

## Constraints (verified from this machine, 2026-12-20)
- macOS 27.2.1, arm64, Xcode 27.3. `glassEffect(_:in:)` available macOS 26+ (docs-checked).
- `ioreg AppleSmartBattery`: CycleCount=93, DesignCapacity=4563, AppleRawMaxCapacity=3676, NominalChargeCapacity=3803, `MaxCapacity=100` (a percent, NOT mAh — do not use for health).
- **`Temperature` key did NOT appear in the grep output.** Battery temperature source is unverified -> Step 0 probe is mandatory before building the headline metric.
- Health: raw 3676/4563 = 80.6%; nominal 3803/4563 = 83.3%. Use the one matching System Settings > Battery > Battery Health (verify in probe).

## Approaches considered
- **A (chosen):** Dock icon + custom panel anchored above it. Truly in the Dock; fluidity is ours (custom NSPanel + SwiftUI spring).
- B: floating card strip above Dock (matches mockup, but a window, fights Dock auto-hide). Possible later mode reusing the same cards.
- C: menu-bar popover (robust, not what was asked). Optional later: menu-bar temp readout reusing same store.

## Decisions (my calls — user can override)
- Stack: Swift + SwiftUI + AppKit, SwiftPM executable + `scripts/bundle.sh` to assemble `.app` (needed for `SMAppService`). No dependencies.
- Non-sandboxed, local build. Launch at login via `SMAppService.mainApp`.
- Panel anchor: `NSEvent.mouseLocation` at reopen (cursor is on the icon) -> no Accessibility permission.
- Toggle: `applicationShouldHandleReopen` returns false and toggles panel; hide on `applicationDidResignActive` / Esc.
- Dock tile: `NSDockTile.contentView` + `display()` on timer.
- Alerts: amber at 40°C and red at 45°C, easing at 39°C and 44°C respectively. Thermal state `.serious` or `.critical` independently raises the tint to amber or red. Alerts only change the icon tint.
- Data: battery via IOKit `AppleSmartBattery`; CPU `host_processor_info`; memory `host_statistics64`; thermal `ProcessInfo.thermalState`; CPU/SoC temps via private HID sensors, best-effort, risk flagged.
- Look: native `.glassEffect()` in `GlassEffectContainer`, plus liquid-glass-ui tokens (radius, border, spring).

## Stack decision: Swift only (no Rust engine)
Workload is a few cheap kernel/IOKit reads every 2-20s. Cost is dominated by wakeups and UI redraws, not language speed. IOKit/Mach/NSDockTile/AppKit are native; Rust would add an FFI bridge, a second toolchain and build step for no measurable gain. Revisit Rust only for a cross-platform core.

## Performance patterns (required)
- One adaptive timer (2s open / 20s closed) with `tolerance` set (~10-20%) so wakeups coalesce; pause sampling while system asleep.
- Sampling in a dedicated actor off the main thread; publish one immutable `VitalsSnapshot` value to the `@MainActor` store.
- Never shell out (`ioreg`, `powermetrics`, `top`); call IOKit/Mach directly. Open IOKit service / HID client once, reuse handles; reuse CPU tick buffers.
- Don't build the panel's SwiftUI hierarchy while closed; tear down on hide. Closed state only updates the Dock tile.
- Redraw the Dock tile only when the rounded displayed value or alert level changes.
- Skip publishing if the snapshot equals the previous one (Equatable); `@Observable` per-card state so only changed cards redraw.
- **Looks come first.** Visual quality is not traded for performance: full liquid glass on every card, rich spring/morph animations, blur, gradients, animated number transitions, glass morphing between cards. Use `GlassEffectContainer` as the proper way to get morphing (not as a cost cut).
- Performance work is confined to the non-visual side (sampling, wakeups, handles) and to free wins in rendering: only render while the panel is visible (closed = zero rendering), prefer GPU-friendly effects, `drawingGroup()` only where profiling shows a win.
- Budget (guidance, not a hard cap): closed <0.5% CPU avg; open (animating) may spike freely, ~3% steady. If a visual effect costs more, keep it and report the cost.

## Left to builder
Card layout details, exact spring params, icon artwork, panel size, sensor name matching for HID temps.
