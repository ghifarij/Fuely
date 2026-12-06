# Fuely — Performance

How Fuely is measured: signposts in the code, XCTest performance tests for the core work, UI
performance tests for the app, and an on-device Instruments session for the widgets. The numbers at
the bottom are a **simulator baseline**, indicative only.

## Signposts

One signposter for everything: `FuelySignpost` (FuelyCore, `Performance/FuelySignposts.swift`),
subsystem `com.afgaghifari.fuely`, category `Performance`. Names are static strings; the optional
detail (a widget family, a file name, a picker action) is only formatted while a tool records, and
never holds health values. They ship in Release.

| Interval | Where | Detail |
| --- | --- | --- |
| `Widget intent` | every picker / (+) intent `perform` (widget process, also app) | `start`, `adjust`, `set`, `cancel`, `commit`, `logWater` |
| `Draft apply` | `WaterDraftAction.apply` (draft write + reload of the picker widgets) | the change |
| `Draft commit` | `WaterDraftAction.commit` (✓) | |
| `Log water` | `LogWaterAction.perform` (store write, reminders, summary) | |
| `Widget timeline` | `getTimeline` / `timeline(for:)` of both providers | widget family (+ Circle metric) |
| `Widget entry` | `getSnapshot` / `snapshot(for:)` | widget family (+ Circle metric) |
| `Widget store load` | `WidgetTimelineState.load` (settings, water log, snapshot, draft) | |
| `Store read` / `Store write` | every `FuelyStore` file access (coordinated read / read-modify-write) | file name |
| `Launch to Today` | `FuelyApp.init` → Today's first `onAppear` | |
| `App refresh` | `AppModel.refresh` (Health refresh, reminders, recap check) | |
| `Health refresh` / `Health push` | `HealthSync.refresh` / `pushPending` | |
| `Week view load` / `Day detail load` | the Week screen's and Day detail's `load()` | |
| `Week load` / `Week build` | `WeekHistoryLoader.load` / the `WeekHistory.make` part of it | |
| `Weekly recap refresh` | `WeeklyRecapService.refresh` | |

## Running the performance tests

Both test targets live only in the **FuelyPerformance** scheme; the normal `Fuely` scheme (⌘U, CI)
doesn't build or run them.

- `FuelyCorePerformanceTests` (FuelyCore package, `FuelyCore/Tests/FuelyCorePerformanceTests/`):
  XCTest `measure(metrics:)` with clock, CPU, memory and storage metrics, 5 iterations each, on
  synthetic data in a temporary `FuelyStore` (no real data, fixed UTC calendar, a Wednesday 08:00).
  History sizes: 1 week, 1 year, 3 years of ~8 drinks a day, every 30th drink deleted (tombstone),
  the last day's drinks still queued for HealthKit. About 1 minute.
  - `WidgetPerformanceTests`: store load, decode only, one timeline with the picker open and one
    Idle, one picker tap's reload (the 3 lock screen picker widgets, picker open; a Home Screen tap reloads only Fuely Home), one log's reload (5 widgets,
    Idle, `reloadAllTimelines`), entries only (picker open / Idle), picker start / adjust, ✓ commit
    without HealthKit. The picker-open timeline tests also assert 2 entries per timeline.
  - `AppPerformanceTests`: sleep score (14 nights), a week's 7 scores, Week history (1 week,
    12 weeks, 12 weeks with a 3-year log), weekly recap refresh for 12 weeks, the HealthKit push
    queue with Health access off.
- `FuelyUITests` (Xcode target, a UI test bundle, not shipped): cold launch, launch → Today,
  Today → Week → Day detail, Week scrolling. The app runs with the Debug-only launch argument
  `-FuelyPerfDemo standard|largeLog` (`Fuely/App/PerfDemo.swift`, compiled out of Release):
  sample data in a throwaway store, a fake HealthKit, onboarding done, no permission prompts, no
  widget reloads, no recap pop-up. `largeLog` adds a year of drinks to the local log and no HealthKit.
  Debug only. About 3 minutes.

From Xcode: pick the **FuelyPerformance** scheme and press ⌘U (or run one test from the Test
navigator). Results are in the Report navigator; you can set baselines there. Leave baselines out of
git: they are tied to the machine.

From the command line:

```sh
DEST='platform=iOS Simulator,name=iPhone 17,OS=26.5'

# Core performance tests, Debug (-Onone)
xcodebuild test -project Fuely.xcodeproj -scheme FuelyPerformance -destination "$DEST" \
  -only-testing:FuelyCorePerformanceTests

# Core performance tests, optimized (Release configuration)
xcodebuild test -project Fuely.xcodeproj -scheme FuelyPerformance -destination "$DEST" \
  -configuration Release -only-testing:FuelyCorePerformanceTests

# UI performance tests (Debug only: they need -FuelyPerfDemo)
xcodebuild test -project Fuely.xcodeproj -scheme FuelyPerformance -destination "$DEST" \
  -only-testing:FuelyUITests
```

Each measurement prints a line like `… measured [Clock Monotonic Time, s] average: 0.008, …`.
Lines starting with `[FuelyPerf]` give the store's file sizes, entry counts and entries per
timeline. Run on a quiet Mac; the simulator shares the Mac's CPU, so compare runs from the same
machine only.

To try the demo by hand: run the FuelyPerformance scheme (its Run action passes
`-FuelyPerfDemo standard`), or add the argument to your own scheme.

## On-device session with Instruments (widget picker)

The simulator can't place lock screen widgets or show WidgetKit's render work, so the "black screen
after a picker tap" needs one recorded session on the phone. (Since 2026-12-05 the lock screen
picker has no − / +, DECISIONS W6b; the Home Screen picker still has them.)

1. **Build.** In Xcode pick the `Fuely` scheme and your iPhone, then **Product → Profile** (⌘I). This
   builds Release (the Profile action) and installs it; Instruments opens.
2. **Template.** Pick **Time Profiler**. Then use **+** (Library) to add **os_signpost** and
   **Hangs**. If your Instruments has the **SwiftUI** instrument, add it too (it shows view body
   updates in the widget). For memory use a second run with **Allocations** (step 6).
3. **Target.** In the target menu (top left) choose your iPhone and **All Processes**. The widget
   extension (`FuelyWidgetsExtension`) starts and stops on its own, so recording all processes is
   the reliable way to catch it.
4. **Record.** Lock the phone, wake it and unlock with Face ID, but stay on the lock screen (lock
   screen buttons only run when the phone is unlocked). Press **Record**, wait 3 s, then: tap (+) on
   the Fuely widget, ✕, (+) again about 5 times about 1 s apart (also fast taps), then ✓. For − / +
   use the Home Screen widget. Note the moment the screen goes black, if it does. Stop after ~30 s.
5. **Read it.**
   - os_signpost lane → expand to subsystem `com.afgaghifari.fuely`. Select the lane and open the
     **Summary: Intervals** table at the bottom: count, min, max and average per name. Per tap
     expect one `Widget intent` (`start`, `cancel`, `adjust`) with `Draft apply` and a `Store write`
     of `water-drafts.json` inside it, then one `Widget timeline` per placed widget on the tapped
     side (lock screen: Line, Rings, Circle; Home Screen: Fuely Home; ✓ reloads all of them), each with
     `Widget store load` and its `Store read`s. Note the duration of `Widget timeline` and
     `Store read water-log.json`, and how long after the intent the timelines start.
   - Time Profiler: select the time range of a slow tap, filter the call tree to
     `FuelyWidgetsExtension` and check **Invert Call Tree** + **Hide System Libraries**: shows where
     the extension's CPU went (our code vs. SwiftUI rendering).
   - Hangs: any hang in `SpringBoard` or the extension around the black screen.
   - If the extension disappeared: Settings → Privacy & Security → Analytics & Improvements →
     Analytics Data, look for a `JetsamEvent` from that time that names `FuelyWidgetsExtension`
     (memory limit). In Console.app (phone selected), filter on `FuelyWidgetsExtension` or `chronod`
     for "memory limit" / timeout messages.
6. **Memory (optional second run).** New Instruments document with **Allocations**; tap (+) once so
   the extension runs, then in the target menu attach to the running `FuelyWidgetsExtension` and
   record the same taps. Note **All Heap & Anonymous VM** at its peak (WidgetKit extensions get only
   about 30 MB).
7. **Share the numbers, not the trace.** A `.trace` file holds the device name and may hold your
   data: keep it outside the repo. Write down the per-name durations (min / avg / max), the peak
   memory, how many widgets were placed, and when the black screen happened.

## Baseline (simulator, indicative only)

Simulator iPhone 17, iOS 26.5, Xcode 27.1, on a Mac; synthetic data. Debug = `-Onone`,
Release = the Release configuration (optimized). Averages of 5 iterations. Real devices differ, and
WidgetKit's own work (rendering, process launch, reload throttling) is not in these numbers.

### Widget path (per picker tap)

The baseline columns were measured before the widget changes of 2026-12-05 (a Release re-run that
day before the change matched them within noise); **After** is a Release run with the changes on the
same Mac (1 week / 1 year / 3 years). While the picker is open each timeline is now just
"now" and the expiry (DECISIONS W6b), and a picker tap (start, − / +, preset, ✕) reloads only the
4 widgets with a picker, not Fuely Text. ✓ and other logging still reload all 5 widgets.

*(2026-12-06)* The Idle timeline (after ✓ / ✕ / expiry) no longer runs to midnight: it covers about
the next hour (`WidgetTimelinePlan.idleHorizon`) plus one more plan date where it reloads, so at most
6 entries instead of ~58 (the full day took 1–3 s to render on the phone after ✕ / ✓). The widgets'
`WidgetMetric` `ForEach` ids are now `Codable`, which stops SwiftUI's per-ring "ID type is not
Encodable" warning when WidgetKit archives the views. The two Idle rows below are from before that
change and were not re-measured.

| | 1 week | 1 year | 3 years | After, Release |
| --- | --- | --- | --- | --- |
| Drinks in the local log | 56 | 2,824 | 8,469 | |
| `water-log.json` | 10.5 KB | 502 KB | 1.50 MB | |
| Other files | settings 357 B, snapshot 180 B, draft 38 B | same | same | |
| Store load (4 coordinated reads), Debug / Release | 4 / 4 ms | 15 / 13 ms | 35 / 32 ms | unchanged |
| Water log decode only (no coordination), Release | | | 27 ms | unchanged |
| One timeline, picker open (load + entries), Debug / Release | 9 / 8 ms | 189 / 167 ms | 556 / 486 ms | 4 / 18 / 46 ms |
| … of which entries only (3 years), Release | | | 458 ms | 15 ms |
| Entries per timeline, picker open (from 08:00) | 59 | 59 | 59 | 2 |
| Widgets reloaded per picker tap | 5 | 5 | 5 | 4 |
| Entries WidgetKit gets per picker tap | 295 | 295 | 295 | 8 |
| One picker tap's timelines, Debug / Release (before: 5 full-day timelines, `reloadAllTimelines`) | 40 / 37 ms | 940 / 828 ms | 2.74 / 2.45 s | 40 / 81 / 204 ms (4 short timelines) |
| One Idle timeline (after ✓ / ✕ / expiry; 58 entries from 08:00), Release | same as "One timeline" above | | | 8 / 165 / 484 ms (unchanged) |
| One log's timelines (✓: 5 Idle timelines), Release | same as "One picker tap's" above | | | 43 / 823 / 2,447 ms (unchanged) |
| Peak memory of the test process (≈ 28.0 MB before) | 28.0 MB | 28.0 MB | 33.5 MB | |
| ✓ commit without HealthKit (draft, log write, reminders, summary), Release | 9 ms, 53 KB written | 51 ms, 565 KB written | 134 ms, 1.6 MB written | unchanged |

At 1 week (the normal size) our own timeline code was never the slow part: the coordinated store
reads dominate and are noisy on the simulator (one picker tap's 4 timelines measured 27–60 ms across
runs). The gain there is WidgetKit's side, which these tests can't measure: per picker tap it renders
8 entries instead of 295. With a large log the CPU time per tap also drops about 12× (2.45 s → 0.2 s).

Picker taps before the reload (1-week store, Release): start 2 ms, − / + 1 ms, ~16 KB written per
tap (the draft file, written atomically). Three coordinated reads of the small files: 3 ms.

### App path

| | Debug | Release |
| --- | --- | --- |
| Sleep score, 14 nights (219 samples) | 1 ms | < 1 ms |
| A week's 7 sleep scores (22 nights) | 2 ms | < 1 ms |
| Week history, 1 week (fake HealthKit, 1-week log) | 5 ms | 4 ms |
| Week history, 12 weeks (1-week log) | 81 ms | 49 ms |
| Week history, 12 weeks (3-year log) | 1.25 s | 1.03 s |
| Weekly recap refresh, 12 missing weeks | 112 ms | 65 ms |
| HealthKit push, Health access off, 56 queued saves | 239 ms, ~1 MB written | 221 ms |
| HealthKit push, Health access off, 218 queued saves | 1.98 s, ~15 MB written | 1.68 s |

### UI (Debug, `-FuelyPerfDemo`)

| | |
| --- | --- |
| Cold launch to first responsive frame (`standard`) | 1.22 s |
| Cold launch to first responsive frame (`largeLog`, incl. writing the sample log) | 1.17 s |
| `Launch to Today` (init → Today `onAppear`) | 515 ms |
| `App refresh` / `Health refresh` on open | 28 / 22 ms |
| Today → Week → Day detail: navigation transitions | 502 ms |
| `Week view load` / `Day detail load` / `Week load` | 31 / 31 / 6 ms |
| Week scroll (drag + deceleration) | 0.83 s; hitch metrics are not reported on the simulator |

The local water log is normally small: every Health refresh in the app (launch, foreground) forgets
synced drinks and tombstones older than 7 days (`HealthSync.localRetentionDays`). It only grows when
drinks never sync (e.g. Health write access off) or the app isn't opened for a long time; the 1- and
3-year columns show that case.
