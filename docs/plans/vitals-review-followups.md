# Review follow-ups: Vitals Dock

Source: read-only code review of all of `Sources/`, `Tests/`, `scripts/`, `Resources/` on 2026-12-20, plus the plan's probe/runtime notes. **Nothing here was run.** Items marked (verify) are suspected from reading and need a runtime check before fixing.

## Needs a user decision first
- [x] **D1 — Alert thresholds are miscalibrated.** `AlertLevel.swift:7-8` goes amber at >=35°C. Runtime notes show a normal battery at 38.5°C, so the tile is amber all day and the alert carries no signal. Proposal: warm >=40°C, hot >=45°C, 1°C hysteresis (see B5). Keep `.serious/.critical` thermal-state triggers. Put thresholds in one place (constants, optionally `UserDefaults`). **Ask the user before changing.**
- [x] **D2 — Health % disagrees with macOS.** App shows "Estimated health ~83%"; `system_profiler SPPowerDataType` says 86%. Option A: keep the labeled estimate. Option B: find the key macOS uses (dump every registry key incl. nested dicts, look for 86 / names containing Percent/Health/Metric; `BatterySensor.swift:31` looks for `Maximum Capacity Percent`, which is the system_profiler label, not necessarily a registry key). Option C: read `system_profiler` once per day and cache (shells out, so needs the user's OK). Recommend B, then A.

## Bugs / UX problems (fix in this order)
- [x] **B1 — CPU card changes content 2s after opening.** `CPUSensor.read` returns nil on the first read after a reset (`CPUSensor.swift:29-33`), and `VitalsStore` resets it on every closed sample (`VitalsStore.swift:50-52`). On open, the card first shows "Hottest die °C" as the headline, then flips to load % at the next 2s tick, changing the card's layout. Fix: baseline read at open + one quick follow-up sample (~400ms), and render a stable placeholder (e.g. `—% load`) until the first delta exists.
- [x] **B2 — Stale values flash on open.** `battery/cpu/memory/thermal` are only updated while open (`VitalsStore.swift:162-172`), so a reopen shows the last session's numbers until the first sample lands. Fix: always publish battery and thermal (cheap), and clear cpu/memory on close, or hold the panel's entrance until the first sample is back.
- [x] **B3 — Focus not returned after dismiss (verify).** Clicking the Dock icon activates this app. After Esc / close button / Dock-toggle, no click-away happens, so the previously focused app stays inactive and typing goes nowhere. Try `NSApp.deactivate()` after the collapse completes (`PanelController.dismiss`, `PanelController.swift:43-59`). Make sure it doesn't trigger a reopen loop or reopen the panel.
- [x] **B4 — Transparent panel frame (verify).** The panel is a clear 444x390 window flush above the Dock (`PanelController.swift:107-122`). Check clicks pass through its empty areas to windows behind, while open and during/after collapse. If they don't, shrink the frame to the card bounds or set `ignoresMouseEvents` appropriately.
- [x] **B5 — Alert flicker.** `AlertLevel.evaluate` is a pure threshold with no hysteresis, so a reading oscillating around the boundary flips the tint and redraws the tile each sample. Add enter/exit thresholds (e.g. enter warm at 40, leave at 39) with the previous level passed in; update `AlertLevelTests`.
- [x] **B6 — Visuals never inspected.** The plan notes say screen capture was unavailable. Glass is nested: the panel has `.glassEffect` and each `MetricCard` (`PanelView.swift:190`) adds another inside one `GlassEffectContainer(spacing: 16)`, over a manual black scrim (`PanelView.swift:71-79`). Overlapping shapes in one container may blend into the panel instead of reading as separate cards. Get a screenshot (user, or grant screen recording) and judge it. Per the user, **looks win over performance**: fix any muddy glass even if it costs rendering.

## Distribution
- [x] **P1 — Stable install path.** `scripts/bundle.sh` outputs `build/Vitals.app` inside the project and re-signs ad-hoc each build (`bundle.sh:21-24`). A Dock pin and `SMAppService` login item both depend on a stable path/identity. Add `scripts/install.sh`: build, copy to `~/Applications/Vitals.app`, print "pin it to the Dock from there". Do not auto-modify Dock prefs.

## Improvements (optional, in value order)
- [ ] **I1 — Warm panel cache.** Opening builds a fresh `NSHostingView` every time (`destroyPanel`, `PanelController.swift:145-153`); runtime notes show 14-19% CPU transients on open. Keep the hosting view alive for ~60s after close, then tear down. Measure time-to-first-frame before and after; keep closed-state idle cost near 0.
- [ ] **I2 — Battery context.** Show plugged-in / not-charging (`ExternalConnected`, `FullyCharged`) so "Charge 80%" while plugged in at the cap isn't ambiguous; time remaining if available.
- [ ] **I3 — Temperature trend.** Small ring buffer of battery temp (e.g. 120 samples at 20s ≈ 40 min) with a sparkline and "peak since open / last 40 min" in the Battery card. Directly serves the heat-watching goal; memory cost is trivial.
- [ ] **I4 — Pause sampling when the display is asleep/locked** (`NSWorkspace.screensDidSleep/Wake`) in addition to system sleep (`AppDelegate.swift:23-26`).
- [ ] **I5 — Extract pure logic for tests:** `PanelController.placement` (bottom/left/right Dock, auto-hide, clamp, multi-screen), CPU tick-delta math, HID sensor-name classification (`HIDTemperature.swift:105-106`), memory page math. Tests today cover only `AlertLevel` and battery parsing.
- [ ] **I6 — Housekeeping:** the directory is not a git repo and has no backup. Ask the user whether to `git init` plus a `.gitignore` for `.build/` and `build/` (do not do it unprompted). Tick the Step 0 decision-gate box in `docs/plans/vitals-dock.md` (resolved: HID battery sensor works), and update the design doc's thresholds after D1.

## Checked and fine (no action)
Memory formula and pressure sysctl values; `host_processor_info` deallocation; sampling off the main actor with a generation ticket; timer tolerance and sleep/wake handling; IOKit service reuse; Dock-click vs click-away race (the 220ms window plus `clickAway.cancel()` in `toggle`); Equatable snapshot de-dup.


## Follow-up verification

- D1 and B5. The approved thresholds are 40°C amber and 45°C red. A descending temperature leaves those bands at 39°C and 44°C. Thermal state overrides remain independent. Tests cover 38.5°C as normal and both sides of each boundary.
- D2. System Information reported 86%. The recursive registry check inspected 409 keys and found no calibrated health percentage. Public power sources returned charge only, and the precise call returned `kIOReturnNotPrivileged`. The card keeps the labeled estimate, approximately 83% for the checked snapshot.
- B1 and B2. The first CPU read showed the placeholder and load was populated at the 0.60-second observation. Battery and thermal were already available on open. CPU and memory were cleared when collapse completed, preserving the outgoing cards through the animation.
- B3. The original panel left Vitals active after Escape. The follow-up returned foreground ownership to the former app in the Escape test. Launch Services reopen toggled the installed window. Physical typing and the close-button focus path were not exercised.
- B4. The original window intercepted the transparent margin in the WindowServer hit test. The updated margin and collapsing window returned the lower window. The interior is enabled by the rounded hit shape, but a physical mouse click on the controls was not exercised.
- B6. An installed-window screenshot showed the full glass panel, aligned cards, and brighter secondary labels. The glass, spring, morph, and numeric transitions remain in place.
- P1. The staged installer signed, installed, and launched `~/Applications/Vitals.app`. The login switch was displayed as enabled. Dock pinning and changing login registration were not exercised.
- Performance. The final build sampled near 0% with the panel closed and 4.9–12.3% in the steady open run, above the 3% target. Stack sampling showed SwiftUI layout and Liquid Glass material work. The visual effects were retained.
