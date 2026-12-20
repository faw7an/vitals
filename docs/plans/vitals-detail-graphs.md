# Plan: Tap a card to expand it into a detail view with a smooth history graph

Supersedes round-2 features F2 (heat history) and F3 (wear log) as the way history is stored and shown. Do round-2 bugs R1, R3, R4 first (R4 changes the card set this feature builds on).

## Behaviour (user request)
Clicking a card opens it up to show more details and a smooth graph of how that metric has been behaving. Liquid-glass look and spring/morph motion stay at full quality.

## Decisions (my calls, open to override)
- **Interaction:** the tapped card morphs (`glassEffectID` in the existing namespace) into a detail view filling the grid area; the other cards fade out. Panel size does not change. Back chevron, tapping the card header, or **Esc** returns to the grid (Esc goes back one level first, closes the panel second). Cards get a hover highlight and a small chevron so they read as tappable.
- **Detail view contents:** large current value, smooth line chart, range picker (15 min / 1 h / 24 h, default 1 h), min / avg / max for the range, then that metric's detail rows.
  - Battery: temperature graph with the 40°C and 45°C threshold lines and the amber/red bands; charge % as a second series; rows for health, cycles, plug state. "Above 40°C for N min" when applicable.
  - CPU: load graph; die temperature as a second series; peak load.
  - Memory: used GiB graph with a total line; pressure state.
  - Thermal: state as a colored timeline (Nominal / Fair / Serious / Critical bands), time spent in each.
- **Graph style:** smooth **monotone** line (`.interpolationMethod(.monotone)`), **not** Catmull-Rom: Catmull-Rom overshoots and would draw peaks/dips that were never measured (e.g. a 41°C bump on a 39.8°C reading), which breaks the rule against showing wrong temperatures. Plus a soft gradient area fill in the card's tint, a live dot at the newest point, animated range changes, and hover/drag scrubbing that shows the exact value and time. Context7 has no Swift Charts docs, so the executor must confirm `.monotone` and the other chart APIs by compiling (and Apple's docs) before relying on them; if `.monotone` is missing, use `.linear` with dense points rather than Catmull-Rom.
- **Gap rule (single rule):** break the line wherever two neighbouring timestamps are more than 2× the cadence apart (covers sleep, quits and failed reads; no separate gap markers). In Swift Charts, give each contiguous segment its own `series:` value so the line does not join across a gap.
- **Peaks must survive downsampling:** each range is capped at roughly the chart's width in points. Bucket by min/avg/max; draw the average as the line with a faint min–max band (`AreaMark` from bucket min to bucket max). Short heat spikes stay visible.
- **Charting: Swift Charts approved by the user (delegated).** `import Charts` ships with the OS SDK, so `Package.swift` does not change and no package is added.
- **History store:** a `HistoryStore` actor with one ring buffer per series (battery temp, charge %, CPU load, CPU die temp, memory used, thermal state). 20 s cadence, 24 h = 4,320 points per series (a few hundred KB total). Fed by the existing sampler. Longer ranges are downsampled (min/avg/max buckets) when read, not when written.
- **Closed-state sampling grows slightly:** CPU load, CPU die temperature and memory must now be recorded while the panel is closed, on the existing 20 s tick. These are microsecond Mach/HID calls; the CPU delta over 20 s is the average load for that window. The timer cadence does not change. Measure closed idle CPU before/after; it must stay near 0%. **Required code changes, or every closed CPU sample is nil and the history is empty:**
  - remove the `cpu.reset()` on closed ticks (`VitalsStore.swift`, the `else { cpu.reset() }` branch in `VitalsSampler.read`, ~lines 51-52);
  - remove `resetCPU = true` in `setPanelOpen(false)` (~line 102);
  - call `hid.read(needCPU: true, …)` on closed ticks too;
  - keep resets only for first launch and after wake (`resetSensors`), so the `—` placeholder appears only when no delta exists yet.
  Side effect: the first read after opening now has a delta immediately, so round-2 **R4 is mostly resolved** (CPU and memory have values on open) and the 400 ms follow-up from B1 becomes a fallback only. Do not add extra placeholder logic for R4 beyond first-launch/after-wake.
- **Persistence (user approved):** save history to `~/Library/Application Support/Vitals/history.json`, load on launch, drop anything older than 24 h; the time the app wasn't running shows as a gap by the gap rule. **Saving uses the existing timer, no second timer:** write every 30th 20 s tick (~10 min) and on quit, as an atomic write issued from the `HistoryStore` actor. Also append one daily line `{date, cycles, nominal capacity, design capacity, estimated health}` to `health.json` for a weeks-long health trend (old F3), shown as a 30-day line in the Battery detail view once there are ≥2 entries.
- **Live updates:** while a detail view is open, the chart appends points on the normal 2 s open-state tick for a smooth live trace; the stored history still uses the 20 s cadence (live points are not persisted).

## Steps
- [x] `Sources/Vitals/History/HistoryStore.swift`: ring buffers, `append`, `series(_:range:)` with bucket downsampling and gap markers; `Codable` persistence; unit tests (ordering, gap handling, downsampling, 24 h cap, load/save round trip, corrupt file ignored).
- [x] Extend `VitalsSampler.read` / `VitalsStore.sample` so CPU load, CPU die temp and memory are recorded on every 20 s closed tick as well; push each snapshot into `HistoryStore`. Keep the open-state behaviour unchanged.
- [x] `Sources/Vitals/Detail/DetailView.swift` + `Detail/{Battery,CPU,Memory,Thermal}Detail.swift`: layout, range picker, stats row, detail rows.
- [x] `Sources/Vitals/Detail/HistoryChart.swift`: monotone avg line + faint min–max band + area gradient + threshold lines + live dot + scrub overlay + the single gap rule (per-segment `series:`).
- [x] `Sources/Vitals/PanelView.swift` and `Cards/*.swift`: tap → `selected` state (in `PanelPresentation`, reset on close), `glassEffectID` morph, hover affordance, Esc handling (`PanelController` local monitor: dismiss detail before panel).
- [x] `Sources/Vitals/History/HealthLog.swift`: daily wear entry + 30-day trend.
- [x] Tests: stats (min/avg/max), threshold-time ("above 40°C for N min"), thermal time-in-state.

## Constraints / edge cases
- Panel frame is fixed (444×448); the detail view must fit without scrolling. If the content is too tall, tighten spacing before shrinking the chart.
- Click-through and focus-return logic from round 1 must keep working with a detail view open.
- No history writes or timers while the system sleeps; the sleep period shows as a gap.
- Reduce Motion: replace the morph with a cross-fade.
- First launch / empty history: show "Collecting data…" with the current value, no empty axes.
- History file is local and contains only temperatures/loads; no network.

## Verify
`swift build`, `swift test`; manual: tap each card and back (mouse and Esc), switch ranges, scrub the chart, quit and relaunch to see history persist with a gap, sleep/wake gap, closed idle CPU ~0%, chart animation smooth at open-state CPU reported honestly.


## Verification results

- Build, release bundling, signing, and reinstall succeeded. All 24 Swift tests passed.
- AppKit-dispatched clicks opened all four cards at the original 444 × 448 window size. Separate input checks started with Battery detail visibly open. A click in the transparent margin and an outside-window click each dismissed the whole panel. Escape returned from detail to the grid in the keyboard check. Physical clicks, range scrubbing, and compositor animation were not exercised.
- A graceful quit flushed the installed app's history. The stored data contained CPU-load deltas, CPU die temperatures, and memory readings collected while the panel was closed, plus one daily wear record. Reloading the archive, corrupt-data handling, the 24-hour cap, and time gaps passed automated tests. A physical sleep/wake cycle was not exercised.
- Closed CPU use settled near 0% after initial activity. Battery detail averaged 5.6% process CPU across an eight-second visible-panel run in an instrumented release build. The recent 2-second samples are kept in memory and merged with the coarser archive. Secondary series use separate chart tracks with their own units and a shared time range.
