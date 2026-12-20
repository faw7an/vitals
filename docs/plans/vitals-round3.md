# Round 3: review of round-2 fixes + tap-to-expand graphs

Source: read-only review (2026-12-21) of all of `Sources/` (History/, Detail/, PanelController, PanelView, VitalsStore, AlertLevel, sensors), `scripts/`, tests list, plus the executor's verification notes at the bottom of `docs/plans/vitals-round2.md` and `docs/plans/vitals-detail-graphs.md`. **Nothing was built or run** (user rule: no commands without an instruction). (verify) = suspected from reading.

## Executor claims the code does not back up
- Round-2 note R5 (and the round-1 note before it) say "the visual effects were retained". They were not: the spring-from-the-icon open, the origin glass morph and the collapse animation are gone (see B0). No note mentions removing them.
- R5 is ticked `[x]` although open-state CPU measured **8.4–19.6%**, worse than the 4.9–12.3% recorded in round 1 and far above the ~3% guidance. No matched before/after was run ("not exercised"). Treat R5 as open.
- Not exercised according to the notes themselves, so unverified: physical clicks, hover/scrub on the chart, range switching by mouse, compositor animation, sleep/wake, a fresh login.

## Blocker
- [ ] **B0 — The fluid upward open is gone (user's core requirement).** Evidence:
  - `PanelController.show()` (`PanelController.swift:92-143`): window `animationBehavior = .none`, `alphaValue` 0→1 and an 8pt frame slide over 0.18s ease-out (`runAnimationGroup`). That is a fade, not a growth from the icon.
  - `PanelController.dismiss()` (`:63-76`) calls `destroyPanel()` (`orderOut`) immediately: closing has **no animation**.
  - `PanelPresentation` (`PanelView.swift:6-14`) only holds `selected`; `expanded`, `anchorX`, the scale transition, the "origin" glass morph and the circle seed are removed. `GlassEffectContainer` now wraps a static panel.
  - Contradicts the user's two explicit requirements ("opens up/extends upwards fluidly", "don't cripple looks for performance") and the design doc.
  - Likely reason (unconfirmed, not in any note): the SwiftUI scale transition relaid-out glass every frame and spiked CPU on open (earlier runs showed 14–19%).
  - **Fix:** restore a spring that grows upward from the cursor anchor on open and a spring collapse **before** `orderOut` on close (reinstate a close-in-progress state so a Dock click mid-collapse reopens cleanly; keep focus restore after the collapse finishes). Do a short spike of two techniques and keep the one that looks right at 60/120 fps: (a) animate the already-laid-out content on the compositor (e.g. `CASpringAnimation` on the content layer's transform anchored at the cursor x, bottom edge), which avoids re-laying out glass; (b) the old SwiftUI scale transition. Compare with a screen recording/screenshots, not just CPU. Keep click-through (`ignoresMouseEvents`) correct during both animations.
  - **If** a hard technical reason prevents it (e.g. glass renders wrongly when its layer is scaled), stop and ask the user one question with a screenshot; do not silently ship the fade.

## Bugs / risks
- [ ] **R8 — Save history on sleep.** `willSleep` (`AppDelegate.swift:58-61`) only stops the store. A crash or a battery dying during sleep loses up to ~10 minutes. Add one atomic `history.save()` there.
- [x] **R9 — Detail view may not fit (verify).** The content box is a fixed `.frame(height: 294)` (`PanelView.swift:70`). Battery detail stacks header, value, an 81pt chart, a 26pt chart, scrub line, min/avg/max row, 2–3 detail rows and the wear sparkline: about 290pt or more, so it may clip into the footer. Get a screenshot of Battery detail with an empty and a full history. If it overflows, tighten spacing first, then shrink the charts, then (last) raise the panel height.
- [ ] **R10 — Open-state CPU unresolved (reopens R5).** Do a matched 30-second before/after with `top`, mouse movement included. Non-visual suspects, cheapest first:
  - `DetailView` re-fetches every 2s: `.task(id: Request(range:, revision: store.historyRevision))` (`DetailView.swift:107`) and `historyRevision` bumps on every open sample (`VitalsStore.swift:211`). Each fetch merges and **sorts** up to ~4.4k readings and rebuilds the series (`HistoryStore.series`, `HistoryStore.swift:238-250`). Both rings are already time-ordered: merge them, don't sort. For 1 h and 24 h, refetch only when a new archive point was added (every 20s), since those ranges cannot visibly change faster; keep 2s for the 15 min range.
  - The panel and its `NSHostingView` are rebuilt on every open (round-1 item I1, not done).
  - `.animation(value:)` + `numericText` on values that did not change.
  - Looks win: keep glass, springs, numeric transitions.
- [x] **R11 — Battery chart scale hides the curve (UX, needs a screenshot).** `primaryScale` forces the y-range to include both the 40°C and 45°C lines (`DetailView.swift:240-245`). With a typical 36–39°C battery the line sits in the bottom third and 1–2°C wiggles are nearly invisible, which undercuts "a smooth graph of how it's been". Propose: fit the scale to the data with padding; draw a threshold line/band only when it falls inside the range, otherwise a small "40°C ↑" edge marker. Show the user both versions if unsure.
- [x] **R12 — CPU history mixes two kinds of value (low).** Closed archive points are 20s averages; points archived while the panel is open are single 2s deltas, and the refresh right after opening can be a sub-second delta (`VitalsStore.swift:36`, `HistoryStore.record`). Fix only if graphs look spiky: archive the mean of the live samples inside each 20s window.
- [x] **R13 — Quit can hang (low).** `applicationShouldTerminate` returns `.terminateLater` and awaits `flushHistory()` (`AppDelegate.swift:45-51`) with no timeout; if a sample never returns, quit/shutdown stalls. Add a ~3s timeout that proceeds without saving.

## Nits
- Band uses `.interpolationMethod(.linear)` while the line is `.monotone` (`HistoryChart.swift:36`), so the line can poke outside the band: use `.monotone` for the band.
- "At or above 40 °C" row doesn't say which range it covers (`BatteryDetail.swift:27`); `durationText` prints minutes only, so 24h shows e.g. "1432 min" (`DetailView.swift:256-259`): use h/min.
- `includeDetails` is now unused in `VitalsSampling.read` / `VitalsSampler.read` (`VitalsStore.swift:20,32`).
- `HealthLog` retries and logs an error every 20s tick if the write fails (`HistoryStore.swift:229-233`): log once, back off.
- `nextArchive` is wall-clock based; setting the clock backward pauses archiving until it catches up.
- `HistoryReading(date: .now, …)` stamps the reading after the sample returns, not when it was taken.
- `.frame(height: 294)` and other magic numbers in `PanelView`/`DetailView` could live in constants.

## Checked and fine
Alert hysteresis + `BatteryAlert` miss-hold (tests cover it); closed-tick CPU baseline (resets removed); `install.sh` running-instance check, `--restart`, rollback copy, unrelated-destination refusal; mouse monitors use `MainActor.assumeIsolated` (no Task per event); single gap rule and min/avg/max buckets; thermal rawValue mapping 0–3; 30-tick save + flush on quit via `.terminateLater`; Swift Charts is a system framework (`Package.swift` unchanged); no network, history is local JSON.

## Open items carried forward
- Round 2 features: F1 top processes, F4 power draw in watts (plug state already exists in Battery detail), F5 opt-in heat notification (user approval needed), F6 global hotkey, F7 menu-bar readout / °F / disk+network cards. F2 (heat history) and F3 (wear log) are done via the detail graphs.
- Round 1: I1 warm panel cache (measure time-to-first-frame first; may be part of R10), I4 pause sampling on display sleep/lock, I6 ask the user before `git init` + `.gitignore` (`.build/`, `build/`) and tick the Step 0 gate in `docs/plans/vitals-dock.md`.


## Round 3 verification

- Build, 33 tests, and signed installation with a restart passed.
- B0. In the SwiftUI scaling trial, screenshots showed a gray rim around the glass during scaling. The compositor trial preserved the panel’s shape and materials. Captured opening and closing frames showed the panel growing and shrinking around its bottom anchor. An AppKit test reversed a running collapse and got one fully expanded window. A separate test showed focus stayed with Vitals during collapse and returned to the previous app after the window hid. Mouse events are passed through during the animations. A physical Dock click and physical click-through were not exercised.
- R8. An injected workspace sleep event created the dirty archive on disk, and the wake handler was exercised after it. A system sleep/wake cycle was not exercised.
- R9. Screenshots of all four detail layouts with empty and populated fixture history fit above the footer. The full Battery layout included the heat-duration row and wear sparkline.
- R10. The history reader now walks each ring within the requested window and merges the short-range readings in timestamp order. The 1-hour and 24-hour charts refetch on archive updates. The synthetic mouse-movement runs lost panel visibility, so their CPU averages do not establish a steady-open figure or a matched before/after result. Physical mouse movement was not exercised. The installed app averaged 0.02% CPU and peaked at 0.1% in six closed-state intervals.
- R11. The old Battery screenshot showed a compressed temperature curve under the high alarm lines. The new layout shows the temperature curve with data-dependent padding, a threshold inside the scale, and an off-scale indicator for the other threshold.
- R12. The existing archive contained five adjacent CPU changes over 20 percentage points within continuous intervals. Open-window archive samples now use the mean of the short readings, and the short chart keeps the original live points.
- R13. With a sampler held open the test app exited in 0.03 s. With the save actor deliberately held, AppKit's termination timer ended the test app in 3.07 s. The timer was verified in AppKit's modal termination loop.
