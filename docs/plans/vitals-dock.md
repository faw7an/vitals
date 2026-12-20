# Plan: Vitals Dock

Design: `docs/superpowers/specs/2026-12-20-vitals-dock-design.md`

## Step 0 — Probes (no app code; throwaway scripts in `scratch/`, delete after)
- [x] `scratch/probe_battery.swift`: read ALL `AppleSmartBattery` properties via `IORegistryEntryCreateCFProperties`; find any temperature key (`Temperature`, `VirtualTemperature`, inside `BatteryData`). Record findings in this file under "Probe results".
- [x] `scratch/probe_hid.swift`: enumerate `IOHIDEventSystemClient` temperature sensors (usage page 0xff00, usage 5); list names/values; find battery / SoC / CPU die sensors.
- [x] Compare the capacity ratios with the system-reported health and select a labeled estimate if neither matches.
- [ ] Decision gate: if no battery temp from either source, headline metric falls back to hottest HID sensor and the label must say which sensor. Stop and report to user.

## Step 1 — Package skeleton
- [x] `Package.swift`: executable target `Vitals`, test target `VitalsTests`, platform `.macOS(.v26)`, no deps.
- [x] `Resources/Info.plist` (bundle id `com.faw7an.vitals`, `LSUIElement` false).
- [x] `scripts/bundle.sh`: `swift build -c release` -> assemble `build/Vitals.app` (binary + Info.plist), ad-hoc codesign.

## Step 2 — Sensors (TDD for pure logic)
- [x] `Sources/Vitals/Sensors/BatterySensor.swift`: `BatterySnapshot { tempC?, healthPct, cycles, isCharging, percent }`; parsing separated from IOKit so it's testable.
- [x] `Sources/Vitals/Sensors/CPUSensor.swift`: load % from `host_processor_info` tick deltas.
- [x] `Sources/Vitals/Sensors/MemorySensor.swift`: used/total, pressure from `host_statistics64`.
- [x] `Sources/Vitals/Sensors/ThermalSensor.swift`: `ProcessInfo.thermalState`.
- [x] `Sources/Vitals/Sensors/HIDTemperature.swift`: best-effort CPU/SoC temps; returns nil on failure.
- [x] `Sources/Vitals/AlertLevel.swift`: pure function (battery temp, thermal state) -> `.normal/.warm/.hot`.
- [x] `Tests/VitalsTests/AlertLevelTests.swift`, `BatteryParsingTests.swift` (use the real numbers from this machine as fixtures).

## Step 3 — Store
- [x] `Sources/Vitals/VitalsStore.swift`: `@Observable @MainActor`; timer 2s when `panelOpen`, 20s otherwise; sensors read off main actor.

## Step 4 — Dock tile
- [x] `Sources/Vitals/DockTileView.swift`: draws icon + temp text + alert tint; updated via `NSApp.dockTile.contentView` + `display()`.
- [x] Verify that the Dock reading refreshes while the app is backgrounded.

## Step 5 — Panel
- [x] `Sources/Vitals/PanelController.swift`: borderless non-activating `NSPanel`, level above Dock, anchored bottom-center at cursor x, clamped to screen; show/hide with spring (scale+offset from bottom anchor).
- [x] `Sources/Vitals/PanelView.swift` + `Sources/Vitals/Cards/{Battery,CPU,Memory,Thermal}Card.swift`: `GlassEffectContainer` + `.glassEffect()`; hide card when its data is nil.
- [x] `Sources/Vitals/AppDelegate.swift` + `Sources/Vitals/VitalsApp.swift`: reopen toggle (`applicationShouldHandleReopen` -> false), resign-active & Esc dismiss, `SMAppService.mainApp` toggle in panel footer.

## Step 6 — Verify (see bridge.md)
- [x] Idle CPU of the app < 1% closed, < 3% open (sampled with `top`).
- [x] Panel temperature matches the independent HID probe within ~1°C.
- [ ] Panel opens within ~1 frame of click, animates smoothly, clamps near screen edges, works with Dock on bottom (and doesn't break if Dock is left/right — degrade to centered).

## Risks
- Battery temp key missing on macOS 27 (see probe). Private HID sensors may break on OS updates. Dock tile refresh throttling.

## Probe results
Probed on macOS 27.2.1 (arm64), December 20, 2026.

- `IORegistryEntryCreateCFProperties` returned 50 top-level properties for `AppleSmartBattery`. Neither the top level nor `BatteryData` contained a live temperature. The boot-history fields `AverageBattSkinTemp` and `AverageBattVirtualTemp` were both zero.
- The registry listed 37 `AppleARMPMUTempSensor` entries, including six named `gas gauge battery` on usage page `0xff00`, usage `5`. The HID event client returned nil for matching services with every tested client type. Looking up the 37 services individually by registry ID yielded zero temperature readings. Launch Services also failed to open the signed probe bundle (`-10827`) in that environment.
- The battery reported 93 cycles. At the first sample, raw maximum capacity was 3667 mAh, nominal charge capacity was 3794 mAh, and design capacity was 4563 mAh. Those ratios were 80.4% and 83.1%. A later sample yielded 81.3% and 84.0%. macOS System Information (`system_profiler SPPowerDataType`) reported 86% maximum capacity and condition Normal. The System Settings screen was not verified. Neither proposed ratio matches the system-reported percentage, and `MaxCapacity=100` represents the charge scale.
- The initial environment blocked the HID readings. After local access was expanded, the probe returned six battery values between 37.0°C and 37.2°C, plus named die sensors such as `PMU tdie1`. The app uses the hottest valid battery sensor and labels the hottest HID sensor by name when battery temperature is unavailable.
- The precise power-source call returned `kIOReturnNotPrivileged`. The Battery card labels the nominal/design ratio as estimated health, with raw/design as a fallback if nominal capacity is unavailable. It does not claim to reproduce the system-reported 86%.


## Runtime verification

- `swift build`, five Swift Testing tests, release bundling, and strict signature verification passed.
- The panel opened through the Launch Services reopen callback at 444 × 390, clamped within the bottom-Dock screen's visible frame. An instrumented release build received an Escape key event and a click outside the panel through the AppKit event loop. Both closed the panel and removed its window. Hardware-click animation timing, side-Dock positioning, and the login-item switch were not exercised. Screen capture access was unavailable for visual inspection of the compositor output.
- The release app settled at 0.0% CPU in the closed samples and 0.0–0.3% in the steady open samples with `top`. Short startup and panel-opening samples reached 14.4% and 18.6%, respectively. Those transient costs include system and SwiftUI setup, and were not attributed to individual effects.
- The running app sampled 38.5–38.6°C from the battery and rounded to 39° for the Dock. The independent probe read up to 38.7°C during the same test. The alert remained amber.
- An instrumented release build sampled in the background for 123 seconds at 20–23 second intervals. It redrew the tile when the rounded value changed from 38° to 39° and continued sampling without redundant redraws. No App Nap activity assertion was needed.
