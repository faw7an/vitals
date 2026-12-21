# bridge.md

## 1. Target Agent & Task Name
**Executor:** OpenCode / Codex
**Task:** Vitals Dock, round 3: restore the fluid upward open/close (B0, blocker), then fix the review findings R8–R13 and nits. Rounds 1–2 and the tap-to-expand history graphs are built and pass 24 tests; this round fixes what the review of that code found.

## 2. Plan Reference
- Checklist and evidence (file:line): `docs/plans/vitals-round3.md`
- Background: `docs/plans/vitals-round2.md`, `docs/plans/vitals-detail-graphs.md`, `docs/plans/vitals-review-followups.md`, `docs/plans/vitals-dock.md`, `docs/superpowers/specs/2026-12-20-vitals-dock-design.md`
Order: **B0 first** → R8 → R9 → R10 (+R11 screenshots) → R13 → R12 → nits. Features F1, F4 (watts), F5–F7 and items I1, I4, I6 stay queued; start none unprompted. F5 needs explicit user approval; I6 needs the user's OK before `git init`.

## 3. Files to Create / Modify
- B0: `Sources/Vitals/PanelController.swift` (`show()`, `dismiss()`, close-in-progress state, focus restore after collapse), `Sources/Vitals/PanelView.swift` (`PanelPresentation`, entrance/collapse, origin glass morph if restored via SwiftUI)
- R8/R13: `Sources/Vitals/AppDelegate.swift` (`willSleep` save; timeout in `applicationShouldTerminate`)
- R9/R11: `Sources/Vitals/PanelView.swift` (content box height), `Sources/Vitals/Detail/DetailView.swift` (`primaryScale`), `Detail/BatteryDetail.swift`
- R10: `Sources/Vitals/Detail/DetailView.swift` (refetch cadence), `Sources/Vitals/History/HistoryStore.swift` (merge instead of sort), possibly `VitalsStore.swift` (`historyRevision`)
- R12: `Sources/Vitals/History/HistoryStore.swift`, `VitalsStore.swift`
- Nits: `Detail/HistoryChart.swift:36`, `Detail/BatteryDetail.swift:27`, `Detail/DetailView.swift:256`, `VitalsStore.swift:20,32`, `History/HistoryStore.swift`
- Tests: extend `Tests/VitalsTests/` (HistoryStore merge/ordering, refetch cadence, durationText, any new pure logic)

## 4. Constraints & Edge Cases
- **B0 is a user requirement, not a preference:** the panel must grow upward from the cursor/icon with a spring and collapse the same way. Do not ship a fade. Compare techniques by looking (screen recording or screenshots), not only CPU. If a hard technical reason blocks it, stop and report with evidence; the user decides.
- **Looks beat performance** (user decision): keep full liquid glass, spring/morph animation, numeric transitions. R10 removes non-visual cost only.
- Report honestly: the previous notes said "visual effects were retained" when they were not, and ticked R5 with the target unmet. Mark anything not physically exercised as "not exercised"; don't tick a box without the evidence its description asks for.
- Swift only; Swift Charts is a system framework (no `Package.swift` change); no other dependencies without asking. Keep the performance patterns in the design doc and zero extra cost while the panel is closed.
- Keep: 40°C/45°C alert thresholds with 1°C hysteresis, battery temp from HID "gas gauge battery", the single gap rule (>90s, bridged up to 15 min), monotone interpolation (never Catmull-Rom), min/avg/max bucketing with the band, the 220ms click-away vs Dock-toggle handling, focus return after dismiss, `install.sh` running-instance safety.
- Click-through (`ignoresMouseEvents`) and the hit-testing in `PanelController` must stay correct during open and collapse animations.
- Close animation (fixed at the user's request): `PanelController.animate` collapses with a critically damped spring cut to `closeDuration` (0.26s) plus a window-level alpha fade (not layer opacity, which would flatten the glass); open starts at window alpha 0 and fades in over 0.12s. Measured before: the panel sat as a ~22pt blob for ~200ms and then vanished at full opacity (a visible pop). Do not go back to `settlingDuration` for the close, and keep `Tests/VitalsTests/PanelMotionTests.swift` passing.
- Real battery health (user request): macOS's "Maximum Capacity" % is not in the IORegistry; powerd serves it through the entitled `IOPSCopyPowerSourcesInfoPrecise` (third parties get `kIOReturnNotPrivileged`). `BatteryHealthReader` reads it from `pmset -g batt -xml` (key `Maximum Capacity Percent`, currently 86%), cached 6 h, refreshed early when the cycle count changes, retried after 30 min on failure. The capacity ratio (~83.5%) stays only as a labelled "Estimated health" fallback. This is the one place the app shells out; keep it out of the 2s/20s sample path.
- Graph breaks: `HistorySeries.gap` is now 90 s (was 40 s, too close to 20 s ticks plus timer jitter). Gaps up to `bridgeLimit` (15 min), e.g. an app restart, are drawn as a dashed link with the fill continuing; longer gaps stay real breaks. Never invent data across a gap.
- CPU detail has a History / Cores switch. Cores shows each logical core's load, typed E/P from the device tree (`IODeviceTree:/cpus/cpuN` `cluster-type`; this M2 is cpu0-3 = E, cpu4-7 = P), plus every HID temperature sensor grouped by name. Apple does not document which `tdie` sensor sits by which core, so they are listed as sensors, not as per-core temperatures.
- Swap + storage (user request): swap comes from `sysctl vm.swapusage` and shows on the Memory card/detail ("None" under 0.05 GiB). Storage is a slim `StorageStrip` under the 2x2 grid (not a tile, so the grid and card animations are unchanged), from the home volume's `volumeAvailableCapacityForImportantUsage` (Finder's figure, decimal GB like System Settings). Panel height 448 -> 494. No history/detail view for storage on purpose: it changes too slowly to chart.
- Round 5 (user-approved): (1) Heat notification: `HeatNotifier` posts via UserNotifications when the Dock alert level rises (amber >=40 C, red >=45 C or thermal state), `HeatNotificationPolicy` (AlertLevel.swift) allows one per level per 30 min; "Heat alerts" toggle in the panel footer (UserDefaults `heatNotifications`, default on); app menu has "Send Test Heat Alert". The notifier is a no-op outside a .app bundle, so tests only cover the policy. (2) History: `HistoryMetric.swap`/`.storage`; swap is the small second trace on Memory detail; Storage strip is tappable -> `DetailMetric.storage` with a zoomed scale (`storageScale`). Old `history.json` files without these keys still decode. (3) Top apps: `ProcessSampler` (libproc `proc_pid_rusage` v4, grouped by `.app` bundle name) runs only while the Apps page is visible, every 2 s; CPU is % of one core, memory is `ri_phys_footprint`. Root-owned processes that libproc refuses are absent. Pages: CPU = History/Cores/Apps, Memory = History/Apps (`DetailMetric.pages`).
- Commit/push only when the user asks; see **Git & Remote State** below. Never add co-author or "Generated with" trailers. Don't read `.build/` or lockfiles.

## 5. Verification & Tests to Run
```
swift build
swift test
./scripts/install.sh --restart
```
Manual, report each as pass / fail / not exercised:
- B0: open and close recorded; the panel grows from the cursor x and collapses before disappearing; a Dock click mid-collapse reopens cleanly; focus returns to the previous app after close; click-through during both animations.
- R8: sleep, wake: `history.json` mtime updates at sleep.
- R9: screenshots of Battery, CPU, Memory and Thermal detail with empty and full history; nothing clipped into the footer.
- R10: matched 30s `top` before/after with the mouse moving and Battery detail open on 15 min and 24 h; report numbers against the ~3% guidance.
- R11: screenshots of the Battery graph with the old and new scale; show the user if unsure.
- R13: quit while the app is mid-sample: exits within ~3s.
- Closed idle CPU ~0%.

## Git & Remote State
- **Workflow (user decision):** all work happens on `dev`. When a piece of work is complete and verified, fast-forward `main` to `dev`; that push is what cuts a release. Never commit directly to `main`.
- **Remote:** `origin` = https://github.com/faw7an/vitals (public). Branches: `dev` (tracks `origin/dev`, current), `main` (tracks `origin/main`).
- **Last release:** `v1.0.14` (GitHub release + Homebrew cask `faw7an/tap/vitals`, assets re-hosted in `faw7an/homebrew-tap` release `brew-vitals-1.0.14`).
- **Latest commit:** see `git log --oneline -3` (the commit that introduced this section is the newest on `dev`). Uncommitted/staged: none at the time of writing.
- **Next steps for an executor:**
  1. `git switch dev && git pull --ff-only`
  2. Work, then `swift build && swift test`; commit; `git push origin dev` (CI builds and tests, no release).
  3. To release: `git switch main && git merge --ff-only dev && git push origin main && git switch dev`. Docs-only pushes (`**.md`, `docs/**`) do not release.
- **One manual step still open:** the repo secret `HOMEBREW_TAP_GITHUB_TOKEN` (fine-grained PAT, Contents read/write on `faw7an/homebrew-tap`) is **not set** on `faw7an/vitals`, so the `homebrew` job skips and the cask is not updated automatically. The user sets it with `gh secret set HOMEBREW_TAP_GITHUB_TOKEN -R faw7an/vitals`. Until then, after each release update the tap by hand with `scripts/update_cask.py` in the tap repo (see the cask bootstrap in the tap's git history).
- **CI notes:** runner `macos-26` has Xcode 26.6 / Swift 6.3.3, older than the local Xcode 27, so write code that older toolchains accept (it rejected a chained `compactMap/min/flatMap` expression and crashed on a method-reference thunk). `PanelMotionTests` is skipped when `CI` is set (needs a real display).
- **Cmd+Tab (done, on `dev`):** macOS lists every app that has a Dock icon, so hiding from Cmd+Tab means no Dock icon. The `Dock icon` switch (now on the Settings page) (UserDefaults `showInDock`, default on, observed with KVO in `AppDelegate.applyPresentationMode`) switches `NSApp` between `.regular` and `.accessory`; in `.accessory` a `StatusItemController` shows the temperature in the menu bar (right-click: Show in Dock / Quit) and the panel hangs below it (`PanelPlacement.resolveBelow`, `PanelController.statusAnchor`), growing downward. The status icon is drawn into an image because the menu bar flattens coloured button text.

- **Settings page (user request):** the three switches (Launch at login, Heat alerts, Dock icon) live on `SettingsView`, opened by the `Settings`/`Done` button under the panel (`PanelPresentation.showsSettings`; Esc closes it first). The old `LoginFooter` is gone; its `SMAppService` logic moved into `SettingsView`. New switches go there.

- **Performance pass (measured, release build):** closed-panel samples no longer build the 39-sensor list (`VitalsSampling.read(resetSensors:detailed:)`; `detailed` = panel open) and storage is cached for 30 s in `VitalsSampler` (the volume query cost ~5.6 ms CPU per tick). Closed idle was already ~0.1% CPU, 16 MB footprint at launch. Panel open/close shows no leak once the run loop drains (an earlier probe without a run loop looked like +1.4 MB/open; it was the probe).
