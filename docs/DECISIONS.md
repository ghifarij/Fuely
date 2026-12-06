# Fuely — Product & Technical Decisions

Source of truth for every decision made during the design grilling (2026-11-08).
Change a decision only with the user's approval; record the change in the Changelog at the bottom.

Fuely = "fuel daily". A personal iOS app combining water intake, sleep score and a weekly workout goal.

---

## 1. Platform & constraints

| ID | Decision |
|---|---|
| P1 | iPhone app. Data comes from Apple Watch via HealthKit. **No watchOS app** in v1. *Revised by AW1 (2026-12-02): a watchOS companion app for water logging only is now in scope.* |
| P2 | **Minimum iOS 18.0.** Uses Liquid Glass (`glassEffect` etc.) on iOS 26+, with `#available` fallback to `.regularMaterial`/`.ultraThinMaterial` on iOS 18–25. Same colors and layout everywhere. |
| P3 | Built with Xcode 27.1 (SDK iOS 27.1). Target device: an iPhone running iOS 26+. |
| P4 | Signed with a **free Apple ID (Personal Team)**. Rebuild every 7 days (user accepted). Limits: 10 App IDs / 7 days, 3 apps per device. Each extension needs its own App ID, so keep targets minimal: app + 1 widget extension + 1 watchOS app (AW1; 3 App IDs incl. the widgets). No watch widget/complication extension. |
| P5 | Capabilities: HealthKit + App Groups (both supported on a free team). No push, iCloud or Siri entitlements. |
| P6 | Language **English only**. Units: **ml / L** for water, **kg / cm** for the body. |
| P7 | Replace the existing "Untitled Project.xcodeproj" and the `MyApp/` template with a fresh Fuely project (user approved). |

## 2. Water

| ID | Decision |
|---|---|
| W1 | The user enters **weight (kg)** manually in the app (onboarding + Settings). It is not read from Health. Height is not collected (see W2). |
| W2 | Suggested goal = **weight × 35 ml, rounded to the nearest 100 ml** (e.g. 70 kg → 2500 ml). Height is **not used**: weight-based estimates already scale with body size and height adds little, so Fuely doesn't ask for it. The user can always override the goal. |
| W2a | *Clarification (Phase 1):* goal = weight kg × 35 ml, rounded to the nearest 100 ml (halves round up). Height is not used (W2). |
| W2b | *Clarification (Phase 1):* default water goal before onboarding is completed = **2400 ml**. |
| W3 | Progress is a percentage that **can exceed 100%** (like the Move ring). Workouts do **not** raise the goal automatically. |
| W4 | Storage: **write to Apple Health** (`dietaryWater`). Health is the source of truth, and water logged by other apps counts toward the total. Entries go to App Group storage first, then sync to HealthKit (HealthKit is inaccessible while the phone is locked). The widget reads the App Group cache. |
| W4a | *Clarification (Phase 1):* Health is the source of truth on refresh. A Fuely entry deleted in Health is removed locally. Fuely samples found in Health but missing locally (e.g. after reinstall) are restored. Entries with a pending sync are never touched. Locally deleted entries are tombstoned so they never come back. |
| W4b | *Clarification (Phase 1):* if a HealthKit write fails for a non-lock reason (e.g. access denied), the entry stays local and still counts toward totals; the app can show "Health access off". |
| W5 | Logging paths: (a) widget **(+) adds the widget amount (default 250 ml, W6)**; (b) app quick buttons **150 / 250 / 500 ml + custom amount (1–2000 ml)**; (c) a **"Log Water (amount)" App Intent** with an amount parameter (default 250, editable, **1–1000 ml**; anything outside is refused with "Enter 1 to 1000 ml.") for the user's own Shortcuts. **No Control Center / Lock Screen ControlWidget** (user declined). |
| W5a | *Clarification (Phase 1, W5c / P5):* only the Log Water App Intent ships. **No App Shortcuts** and no Siri phrases. |
| W6b | **Widget (+) flow (in-widget picker):** tapping **+ ml** / (+) turns the same widget into an amount picker. ✓ logs (store first, then HealthKit), ✕ cancels; nothing is logged before ✓. The app is not opened. Editing expires back to normal after ~2 min. No typed input (widgets have no text entry). Replaces instant add from W5(a). **Home Screen** (small, medium): `✕  −  250 ml  +  ✓` (50 ml steps, **50–1000 ml**; presets on medium). **Lock screen** *(revised 2026-12-05)*: no − / +, the picker only shows the amount: Fuely Line and Fuely Rings show `✕  250 ml  ✓`; Fuely Circle (water) shows the amount on top (not a button, no preset cycling) with ✕ / ✓ below. *(revised 2026-12-06)* **The Home Screen and lock screen pickers are separate**: (+) on one side opens only that side's picker, and ✓ / ✕ close only that side. The lock screen widgets (Line, Rings, Circle) share one picker, as do the small and medium Home Screen widgets. The lock screen picker always starts at the Settings widget amount (Home Screen − / + never changes it). |
| W6 | The default widget amount is **250 ml** (was 300), editable in Settings. The home screen medium button is just **"+"** (no text). All pickers (home and lock screen) use **glyph-only ✕ (cancel) and ✓ (log)**, no text. |
| W6a | *Clarification (Phase 1):* widget (+) uses the widget amount from Settings. The Shortcuts "Log Water" amount parameter defaults to 250 ml (independent of the Settings amount). |
| W7 | **Undo** the last entry, and **delete any entry** from Today and History (swipe to delete). Deleting also removes the HealthKit sample. *Revised by W7a: only today's entries can be deleted.* Entries written by other apps are counted and labeled with their source, but are read-only, because HealthKit only lets the app that wrote a sample delete it. |
| W7a | **Finished days are final** (2026-11-09): at **local midnight** every earlier day becomes read-only everywhere (Week list, day detail). Past-day drink rows have **no swipe action at all**, no ⓘ button and no hint text. Today (incl. today's day detail opened from Week) keeps swipe-to-delete, Undo and the ⓘ popover. No backfill into past days. A Fuely sample deleted in Apple Health is still removed locally (W4a). Revises W7. |
| W5b | *Limits (2026-12-02):* custom amount in the app **1–2000 ml** (was 1–5000); Log Water App Intent **1–1000 ml** (out of range → error "Enter 1 to 1000 ml."); widget picker and widget amount **50–1000 ml** in 50 ml steps (was up to 2000), the same range as the watch Crown (AW3). |
| W8 | **On-track pace**: expected-by-now = goal × elapsed fraction of the **drinking window**. Default window **05:00–22:00** (suits early risers). User-adjustable in onboarding and Settings. Not 24 h, because a 24 h window marks the user "behind" every morning for hours spent asleep. The widget shows total/goal; pace drives the on-track state and reminders. |
| W8a | *Clarification (Phase 1):* the window is same-day only (cannot cross midnight); start-inclusive, end-exclusive. "On track" = total ≥ expected pace, no tolerance. An invalid window never marks the user behind. A goal of 0 counts as met. |

## 3. Sleep

| ID | Decision |
|---|---|
| S1 | Apple's Sleep Score **cannot be read** by third-party apps. Verified: `HKDataTypeAppleSleepScore` is private, authorization throws "disallowed", and reading it needs private entitlements. Do not try private APIs. |
| S2 | Fuely **calculates its own score** from `HKCategoryTypeIdentifierSleepAnalysis`, following Apple's published method: **Duration 50 pts, Bedtime consistency 30 pts, Interruptions 20 pts**. Goal: as close to Apple's number as possible. |
| S2a | *Clarification (Phase 1), constants tunable during S4 calibration:* **Duration** = 50 × min(1, asleep / 8 h). **Bedtime** = 30 pts when onset is within ±30 min of the median onset of up to 14 prior main sleeps, linear to 0 at ±150 min; full 30 with fewer than 3 nights of history. **Interruptions** = 20 − 2 per awakening − 0.2 per awake minute (floor 0); an awakening is a gap ≥ 2 min. Each component is rounded; total = sum. |
| S3 | **Zero user effort in the finished app**: no manual sleep entry and no in-app calibration. |
| S4 | **Calibration during development only**: the formula constants are tuned against Apple Health scores during development. |
| S5 | Sleep goal: score **≥ 80** by default, editable. |
| S6 | Which night counts as today's: **follow Apple's Sleep Score logic**. Default approximation: the main sleep that ended between 18:00 yesterday and 14:00 today; naps are excluded. |
| S6a | *Clarification (Phase 1, also S2):* asleep samples are merged; a gap > 60 min starts a new session. A session with < 2 h asleep is a nap (ignored). Main sleep = the longest non-nap session ending in [previous day 18:00, today 14:00). If Apple Watch staged samples (core/deep/REM) form a main sleep, only those are scored; otherwise all sources are merged. |
| S8 | **Match Apple** (2026-11-09, Phase 7): Fuely's score should equal Apple's (total and all three components). The formula was rebuilt and fitted to Apple Health scores during development (shape and constants, not only constants). Rules: sleep from **all sources counts, naps included**; **Duration** is a curve with a kink at 7 h (not linear to 8 h); **Bedtime** compares onset to the **average** and penalises late much more than early (15 min late grace, 60 min early grace), full 30 with no history; **Interruptions** depend mainly on the wake-up count, with a per-wake-up allowance of free minutes. Unit tests pin the formula at synthetic inputs, including its breakpoints. Later mismatches: compare with Apple and re-tune. Replaces S4 and S2's "as close as possible". |
| S8a | *Clarification (Phase 7):* asleep = union of asleep samples from all sources; sessions split at gaps > 2 h; **sleep day D** = sessions ending in (D−1 18:00, D 18:00] (afternoon naps count for the same day); main sleep = longest session, onset = its first asleep sample; **whole clock minutes**: each minute a session touches counts once, labelled asleep or awake by whichever covers more of it (tie → asleep); minutes with no sample are neither; asleep = asleep minutes of all sessions of the sleep day; wake-ups = runs of awake minutes inside the **main sleep only** (no minimum length; gaps without samples are never wake-ups; nap wake-ups ignored); wake-up minutes = awake minutes; bedtime average = mean onset (minutes after noon) over the previous 13 calendar days that have a **real night** (main sleep ≥ 3 h asleep; nap-only days excluded), ≥ 1 night needed, else 30. Fitted to Apple Health scores during development. A day with any asleep data (incl. iPhone-only) gets a score; "—" only with no asleep data (S7 narrowed; see S7b for nap-only days). Constants live in `SleepScoreConfig`. |
| S7 | **Nights without the Watch**: show **"—"** (no data), never 0. That day is **excluded** from the sleep goal and doesn't break streaks or history. Hint: "Wear your Watch to bed to get a sleep score." No manual entry. |
| S7b | (2026-11-09, user) A **nap-only day** (no real night: main sleep < 3 h, e.g. the Watch wasn't worn the night before) gets **no score** ("—"), treated like S7. Deliberate difference from Apple, which scores such days. Naps on a day with a real night still count. |
| S7a | *Clarification (Phase 1):* the widget shows the cached sleep score only on the day it was computed. After midnight it shows "—" until the app refreshes (the widget can't read HealthKit). |

## 4. Workouts

| ID | Decision |
|---|---|
| K1 | Source: **HealthKit workouts** (everything the Watch and Fitness app record, including manually started ones such as cycling). **All workout types** count. |
| K2 | Goal set in onboarding: **minimum minutes per day** and **days per week, 1–7**. Week = **Monday–Sunday**. |
| K3 | A day's workout minutes **add up** (30 min in the morning + 30 min at night = 60). A day counts as one workout day when the total is ≥ the minimum. At most one count per day. |
| K3a | *Clarification (Phase 1):* a workout that crosses midnight counts its whole active duration on its **start** day. |

## 5. Today screen & concept

| ID | Decision |
|---|---|
| T1 | **No separate "daily condition" score.** The app shows three goals: Workout (x/y this week), Sleep (score vs goal), Water (total/goal, % and on-track state). |
| T2 | A friendly, motivational copy line derived from the goals (e.g. "Sleep ✓ and hydrated — you're set for a sharp day."). |
| T3 | **Week view** in v1: daily water %, sleep score per night, workout days. No monthly charts. |
| T4 | **Animated water drop card** (2026-11-09) on Today only (Week, widgets, quick-log sheet and "Today's drinks" list unchanged). Stack, centred: big animated drop with the % inside (text flips ocean → white as the water passes it) → "1.5 L of 2.4 L" → "+ Log water" (opens the existing sheet). Removed from the card: the "Water" title, the pace badge (stays in the quick-log sheet; W8 unchanged) and the "from other apps" note (the total still counts every source, W4). Native SwiftUI, no dependencies; a LottieFiles animation driven by % is the fallback only if the user rejects the native prototype. |
| T4a | Drop look & motion: two layered waves, ocean → aqua gradient, glass highlight (Liquid Glass on iOS 26+, material fallback), a few bubbles. Logging a drink: level rises with a short splash (~1.5 s). Past 100%: drop stays full, % keeps counting (W3). Rise from empty to the current level on a cold launch or on returning to the foreground after ≥ 30 min away; never when coming back from Week. |
| T4b | Battery: wave ~30 fps only while Today is visible and the app is active; slows to a gentle drift after ~10 s idle; fully still in Low Power Mode and with Reduce Motion (no rise, no splash). |
| T4c | Haptics: light impact when a drink is logged; success haptic + one-time sparkle the first time the goal is reached each day (remembered per day, no replay on reopen). |
| T4d | Accessibility: at accessibility text sizes the drop scales down to a cap and text never truncates; VoiceOver reads the drop + total as one element. |
| T4e | *Clarification (2026-11-09):* the splash and light haptic play only for drinks logged **in Fuely** (Today sheet). Water from other apps arriving with a Health refresh raises the level quietly (smooth rise, no splash, no haptic). |
| T4f | *Low Power Mode, revises T4b (2026-11-09), following Apple's energy guidance (stop continuous and decorative motion, keep short feedback the user triggered):* idle waves stop (still frame), no opening rise, no bubbles/splash particles, no sparkle; a drink logged in Fuely still gets a short level change (≤ 0.4 s ease, no spring) and the haptics. Reduce Motion: as T4b (no motion), haptics kept. |
| T4g | *Clarification (2026-11-09):* the ≥ 30 min opening rise plays only if Today is on screen when the app becomes active; returning from Week later never plays it. |
| T5 | **Today layout** (2026-11-10): the date line is removed (the "Today" title and the T2 motivational line stay). Order: water drop card → "Today's drinks (i)" with **Show All ›** on the right → **one** drink row → Sleep / Workouts. The row is the newest Fuely entry (swipe-to-delete kept); with no Fuely entry but other apps' water, the "Other apps · read-only" row; with nothing, "No drinks logged yet today." Show All appears whenever there is at least one drink (Fuely or other apps), even just one, and pushes today's existing day detail. |
| T5a | The drinks title and the one row must be visible without scrolling on every supported iPhone (incl. the 4.7" SE): the drop shrinks on short screens (~140 pt) and keeps its size on larger ones; accessibility sizes still never truncate. |

## 6. Widgets (user picks; like Calendar's widget gallery)

| ID | Decision |
|---|---|
| G1 | **Fuely Text**: `accessoryInline` (slot above the clock): `💧1.2L · 😴82 · 🏃2/3`. Text only, no button (iOS limitation). |
| G2 | **Fuely Line**: `accessoryRectangular` (row below the clock), laid out as a single slim line `💧 1.2/2.4L · 😴 82 · 🏃 2/3  (+)`. (+) logs the widget amount (W6). Tapping the text opens the quick-log sheet. |
| G3 | **Fuely Rings**: `accessoryRectangular`, three mini rings (water, sleep, workout) + (+). |
| G4 | **Fuely Circle**: `accessoryCircular`, configurable (AppIntent configuration): water ring with (+), sleep score, or workouts x/y. |
| G5 | **Home Screen**: one `systemSmall` and one `systemMedium` widget with rings + (+). |
| G6 | Widget buttons work only when the phone is unlocked (iOS limitation; user accepted). |
| G7 | Must render correctly in full-color, vibrant (lock screen) and accented/tinted modes (`widgetRenderingMode`, `widgetAccentedRenderingMode`). |
| G8 | **No animation in widgets** (2026-11-10), lock screen and home screen: no numeric roll, no `invalidatableContent` dimming, no crossfade/transition between states; every change snaps. Goal: logging from a widget as light as possible. W6b picker flow unchanged. |

## 7. Reminders (local notifications)

| ID | Decision |
|---|---|
| R1 | **Water**: at most **2 per day**, only when behind pace, only inside the drinking window. Toggle in Settings. |
| R1a | *Clarification (Phase 1):* at most 2 per day, fired when intake falls behind pace. Minimum spacing **2 h** (2026-11-09; low end of common "drink every 2–3 h" guidance). |
| R1b | *Clarification (Phase 1, closed 2026-11-09):* **one "Reminders" toggle** covers water and workout reminders, default **on**. The workout reminder time row is shown only while it is on. No separate workout toggle. |
| R2 | **Workout**: only when falling behind. Each morning (default **08:00**, editable): `slack = daysLeftInWeek (incl. today) − workoutsStillNeeded`. |
| R3 | slack ≥ 2 → nothing. slack = 1 → one gentle nudge ("2 workouts to go, 3 days left this week."). slack = 0 → one gentle "today's a workout day" note. slack < 0 → one quiet note, then silent for the rest of the week. |
| R3a | *Clarification (Phase 1):* slack 1 → gentle nudge and slack 0 → note, each at most once per day at the reminder time. slack < 0 → one "behind" note, then silent for the rest of the week. Nothing fires before the reminder time. |
| R5 | **Delivery** (2026-11-09): local notifications only. Fuely recomputes and reschedules pending reminders whenever water is logged (app, widget ✓, Shortcuts intent) and on app launch/foreground; the widget extension reschedules too. Water: schedule the moment the user would fall behind pace if nothing more is logged (inside the window, ≤ 2/day, ≥ 2 h apart). Workout: the next reminder-time note from the slack rules. Plus a **best-effort `BGAppRefreshTask`** (iOS decides timing; HealthKit unreadable while locked, so it then uses the App Group store only). The app never depends on it. No HealthKit background delivery. |
| R5a | *Clarification (Phase 6):* a reminder is never planned sooner than **30 min** after a user action in Fuely (1 min from background refresh). Both water reminders are scheduled up front (2nd = 1st + 2 h) and recomputed after any log. A reminder whose fire date passed counts as sent (also when muted by Focus). A missed workout reminder time rolls to the next day; the "behind" note is delivered quietly. |
| R5b | (2026-11-09) A water reminder fires only once the user is **at least 250 ml behind** pace (no 05:01 reminder at window open). The Settings switch is labelled **"Water & workout reminders"**. |
| R4 | Never more than **1 workout reminder per day**. Nothing once today's minutes are met or the weekly goal is reached. Works for any goal from 1 to 7. Tone: encouraging, never nagging. |

## 8. Onboarding

| ID | Decision |
|---|---|
| O1 | A multi-step onboarding on first launch: Welcome → Health permission (sleep, workouts, water read/write) → Body (weight) → Water goal (suggested, editable) → Drinking window (05:00–22:00 default) → Workout goal (min minutes, days/week) → Sleep goal (80) → Notifications permission → Widget tip (how to add the lock screen widget). Everything is editable later in Settings. |

## 9. Design / brand

| ID | Decision |
|---|---|
| D1 | Brand name **Fuely**. Direction **Calm & fresh**: deep ocean blue + aqua, rounded type (SF Pro Rounded), soft Liquid Glass surfaces, water-drop app icon. |
| D2 | Follows the latest Apple HIG (iOS 26/27 Liquid Glass) but with a branded identity, not plain system styling. Supports light and dark mode, Dynamic Type and accessibility labels. |
| D3 | Dates and times everywhere (Today, Week, day detail, widgets) follow the **phone's region** format; no fixed `en_US` locale. Language stays English (P-English only). |
| D4 | **Settings uses the brand design** (ocean glass cards / branded surfaces) in light and dark, matching the other screens, instead of plain system grouped rows. |

## 10. Build & verification workflow

| ID | Decision |
|---|---|
| B1 | Use the **Xcode MCP** (`xcrun mcpbridge`) to build, test and drive the device. Xcode must be open with its MCP setting enabled. |
| B2 | The main session acts as **orchestrator only**, keeping its context thin. Work is delegated to subagents (core logic, app UI, widgets, design review, device QA). |
| B3 | Verify on the real iPhone and in the simulator: screenshots in light and dark, lock screen tinted mode, and widget (+) behavior. Judge the results against HIG and the brand. |

## 11. Weekly recap

| ID | Decision |
|---|---|
| WR1 | **Weekly recap**: one full-screen summary of the previous Monday–Sunday week (K2): how the water, sleep and workout goals went. No comparison with the week before. |
| WR2 | **Text = layered templates in `FuelyCore`**, unit tested. No AI model or service (Apple's on-device model is limited to Apple Intelligence devices on iOS 26+; may be revisited later). Layers: a tier per ring, pattern facts (e.g. which days slipped, best day, extra workout days), a headline from the three rings together, and several phrasings per case picked by week so a given week always reads the same. |
| WR3 | **One screen, no paging, no sheet**: "Last week" + date range (D3) → one large animated emoji → headline → one card with three rows (ring, number, one short line) → one suggestion line → a bottom button **"Start this week"**, the only way to close. Nothing scrolls at normal text sizes down to the 4.7" SE; at accessibility sizes the content scrolls and the button stays pinned. |
| WR4 | **How a week is judged**: water = days the goal was reached out of 7; sleep = average score and nights at/above the goal over **tracked nights only** (S7), with the tracked count shown; workouts = workout days vs the weekly goal, extra days praised. Fewer than 3 tracked nights → no sleep verdict (Watch hint). No tracked nights at all (no Watch) → the recap is still made, the Sleep row reads "No sleep tracked", and headline + emoji use water and workouts only. |
| WR4a | *Clarification (defaults by Claude, tunable after the prototype):* a ring is **strong** when water ≥ 5 of 7 days, sleep average ≥ goal (≥ 3 tracked nights), workouts ≥ weekly goal. A week with no water logged, no sleep and no workouts counts as "not enough data". |
| WR5 | **One suggestion**, for the weakest ring. When every judged ring is strong it becomes a short congratulation. Tone as R4: encouraging, never nagging. |
| WR6 | **One emoji for the whole report** (not per ring), animated natively in SwiftUI (no Lottie, no dependency): 🤩 all judged rings strong · 😄 two strong · 🙂 one strong · 😅 mixed, none strong · 😴 low week · 👀 not enough data. One entrance + soft haptic, then a slow loop; still under Reduce Motion and Low Power Mode (as T4b/T4f). Set and motion subject to the user's approval of the prototype recording. |
| WR7 | **When it shows**: on the first open of the app in a new week, whatever the day, once; after the Health refresh of that open finishes. If the app was opened into the quick-log sheet, the recap appears after the sheet closes. No notification. **No widget change**; logging from widgets never triggers it. |
| WR8 | **Saved and frozen**: each recap is computed once with the goals in force at that moment, saved, and never changes (later goal changes or late Health syncs don't rewrite it; Week still shows live data). Weeks skipped while the app was closed are made quietly on the next open; only the newest pops up. The latest **12** are kept. |
| WR9 | **Reopening**: each past week in the Week view that has a saved recap gets a **"Weekly recap"** button opening it on the same full screen. |
| WR10 | **Only weeks after the user started**: recaps exist only for full Monday–Sunday weeks that begin after onboarding was completed (no partial first week, no recap from older Health data). The onboarding date is saved from now on; for an install that already finished onboarding, the start date is the day of the earliest Fuely water entry. |
| WR3a | **Stats layout (2026-11-16, user chose after the prototype; revises the "three rows" in WR3)**: one card with three ring tiles side by side, the number inside each ring ("6/7", "84", "3/3"; "—" with no sleep verdict), below each the label and a caption ("of 7 days" / "avg sleep score" / "of 3 days"; "not tracked" / "2 nights tracked" with no verdict), then the three detail lines listed under a divider in the same card. At accessibility text sizes it falls back to stacked rows (label, stat line such as "6 of 7 days" / "84 avg sleep score", detail line). On the 4.7" SE the emoji shrinks to make room; text sizes do not. |
| WR6a | The six emoji and their motions were **approved by the user** (2026-11-16) from the prototype recordings. |
| WR4b | *Clarification (core defaults by Claude, 2026-11-16):* sleep below the goal is "mixed" up to 10 points under it (goal 80: 70–79) and "low" beyond; workouts "one short" needs at least one workout day. "Not enough data" = no water at all, no tracked night and no workout minutes; water below the goal or a too-short workout is data (a low week). The suggestion goes to the weakest judged ring; sleep without a verdict is never the weakest. |
| WR8a | *Clarification (2026-11-16):* a week Health could not be read for on that open is not frozen; it is retried on a later open (the recap may pop up one open later). A saved recap is never overwritten. The date range is formatted on display (D3); every other string is frozen. Template length limits keep the screen on one page: headline 22, supporting line 45, detail line 34, closing 60 characters. |
| WR10a | *Clarification (2026-11-16):* the local water log keeps only about a week, so on an existing install the start date is derived once (earliest local Fuely entry, else the current day) and then saved; it never moves afterwards. |

## 12. Apple Watch

| ID | Decision |
|---|---|
| AW1 | **Scope** (2026-12-02): one watchOS app target, a companion to the iPhone app. **Water logging only**: no sleep, workouts or settings on the watch. No complications / Smart Stack widget and no notification actions. Revises P1; target budget in P4. |
| AW2 | **Main screen, like Apple's Timers app** (user decision 2026-12-02; replaces the single crown screen). One vertically scrolling page (crown or swipe), opened scrolled to the top: a big **progress ring** with today's total large ("1.2 L") and "of 2.4 L" under it (can exceed 100%, W3); directly below it a full-width **Custom** button (crown symbol) that pushes the crown editor (AW3); below that the presets **150 · 200 · 250 · 300 · 400 · 500 ml** as a 2-column grid of large rounded buttons. **A preset logs at once** (no confirmation) with a success haptic. There is no Log button and no sheet. **Log confirmation** (the ring may be scrolled off): after any log the pinned bottom toolbar shows just an **"Undo"** button for **3 s**, then it goes (VoiceOver: "Undo, 400 milliliters", so it's clear what is undone; changed 2026-12-03, was "✓ 400 ml · Undo"). The tapped preset shows a checkmark and outline for ~1 s (overlay, no layout shift; no fade with Reduce Motion), and VoiceOver announces "Logged 400 milliliters". The page never scrolls by itself after a log, so the user can log again. Undo deletes the HealthKit sample. Older edits happen on the iPhone. |
| AW3 | **Custom crown editor** (user decision 2026-12-02, following Timers' custom timer; replaces the single crown screen). Pushed from Custom with the standard back button at top-left, no toolbar ✓. A big amount set with the **Digital Crown**: 50 ml steps, **50–1000 ml** (same range as the widget picker, W5b), a click per step (the system's crown detent haptic), a distinct haptic when the crown reaches 50 or 1000 ml (watchOS sends nothing once the crown is stopped at an end, so the end is marked as it's reached), never wraps; the crown is focused on open. It **starts at the iPhone's default widget amount** (W6, cached context, fallback 250 ml) every time it opens. A big **Log** button at the bottom (like Timers' Start) logs, returns to the main screen where it was scrolled, and shows the AW2 confirmation + Undo. VoiceOver: the amount is adjustable (±50 ml). |
| AW4 | **Sync**: the watch writes `dietaryWater` to its **own HealthKit store first** (works with the iPhone away). When the iPhone is reachable it also sends a **WatchConnectivity message (nudge)** that wakes the iPhone app, which imports the entry into the App Group store, reloads widgets and reschedules reminders. HealthKit stays the source of truth (W4); the nudge is only acceleration. Each entry carries **one shared id** (`HKMetadataKeySyncIdentifier` + sync version) so the HealthKit copy and the nudge never double-count. |
| AW4a | *Clarification (2026-12-02, core defaults by Claude):* the iPhone imports a watch entry into the App Group store **without** queuing its own HealthKit save (the watch already wrote the sample; a second save would be a second sample, as sync identifiers are unique per source). The watch's Undo also sends a nudge (kind `undo`), which removes and tombstones the entry on the iPhone. An imported entry whose HealthKit copy hasn't reached the iPhone within **1 h** is dropped (restored if the copy arrives later), so a lost Undo nudge can't leave a phantom drink. Payloads carry a version (`fuely.v` = 1); a reader refuses versions it doesn't know. |
| AW5 | **Ownership**: watch-written samples count as **Fuely's own** on the iPhone (deletable/undoable there like phone entries, unlike other apps' water, W7a). Health deletes propagate via the existing W4a rule. |
| AW6 | **Goal + default amount** are pushed iPhone → watch with `updateApplicationContext` and cached on the watch; fallbacks **2400 ml** (W2b) / **250 ml** (W6). Today's total on the watch is read from the watch's HealthKit and resets at local midnight. |
| AW7 | **HealthKit is required on the watch** (read + write water). If denied or unavailable, logging is disabled and the screen explains how to enable access (iPhone Settings → Health → Data Access & Devices → Fuely, or the Watch app's Health settings). No local queue on the watch. |
| AW8 | **Reminders stay iPhone-only**; tapping one on the watch opens the watch app. Known limitation: water logged on the watch while the iPhone was unreachable can leave a stale "behind pace" reminder that still fires (no HealthKit background delivery, R5a). |
| AW9 | **Platform & look**: **watchOS 11.0+**; Liquid Glass behind `if #available(watchOS 26, *)` with material fallbacks. Brand per D1 (water-drop icon, deep ocean blue + aqua, SF Pro Rounded, full-black watch background), Dynamic Type, accessibility labels on the ring and buttons. |

---

## Changelog
- 2026-11-08 — Initial decisions recorded from the grilling session.
- 2026-11-08 — Phase 1 implementation defaults accepted by the user: added clarifications W2a, W2b, W4a, W4b, W5a, W6a, W8a, S2a, S6a, S7a, K3a, R1a, R1b, R3a (no existing decision changed; R1a spacing and R1b workout toggle remain open).
- 2026-11-08 — W1, W2, W2a, O1: height dropped. The goal uses weight only, and onboarding/Settings no longer ask for height (decided by Claude at the user's request).
- 2026-11-08 — D3 (dates follow phone region) and D4 (branded Settings) added by the user after the Phase 4 simulator review.
- 2026-11-08 — W6: default widget amount 300 → 250 ml; home button label "+ ml". W5 reconfirmed: no ControlWidget (Control Center prototype did nothing on device; user rejected Controls). The widget (+) flow (ask for an amount before logging) is still open: widgets can't show a prompt (device-tested).
- 2026-11-08 — W6b added: widget (+) opens an in-widget amount picker (✕ − 250 ml + ✓) instead of logging instantly (user chose option A "for now").
- 2026-11-08 — W6: medium idle button "+ ml" → "+" only; home-widget picker confirm "✓ Log" → "Log" (text only). Lock screen unchanged (user decision after HIG typography review).
- 2026-11-08 — W6 revised: home-widget picker confirm is the ✓ glyph only (no "Log" text), consistent with the ✕ glyph and the lock screen.
- 2026-11-08 — G2 revised: Fuely Line shows three lines (💧 water / 😴 sleep / 🏃 workouts), emoji sized to the text, (+) on the right of the three lines. G5: the medium idle (+) is a fixed 44 pt circle centered under the water text column (a full-width capsule varied in width with the headline, so the user asked for one consistent button). G3: Rings must fit the slot (was clipped on the right on device).
- 2026-11-08 — G5 / W8: home widgets show only "Water" + litres (no "of goal" / pace line; removed by the user). Medium: water, litres and (+) form one centered group aligned with the rings.
- 2026-11-09 — Grilling for Phases 5–7: W7a (finished days are final at local midnight; revises W7), S8 (match Apple's Sleep Score, all sources + naps, rebuild S2a/S6a), R1a closed (2 h spacing), R1b closed (one Reminders toggle), R5 (delivery: reschedule on change + best-effort background refresh).
- 2026-11-09 — R5a: Phase 6 scheduling defaults (30 min lead after a user action, both water reminders scheduled up front, passed = sent, missed workout time → next day).
- 2026-11-09 — R5b: water reminders need a ≥ 250 ml shortfall; switch label "Water & workout reminders" (user).
- 2026-11-09 — S8a: Phase 7 measurement rules (sleep day 18:00→18:00, all sources, wake-up definition, 13-day mean onset); S7 "—" now only when there is no asleep data at all.
- 2026-11-09 — S8a revised: bedtime average skips nap-only days (main sleep < 3 h); interruptions come from the main sleep only.
- 2026-11-09 — S8a revised: per-clock-minute asleep/awake vote replaces seconds/truncation and gap-based wake-ups. Sleep scoring refined to match Apple's Sleep Score.
- 2026-11-09 — S7b: nap-only days show "—" (user), deliberately unlike Apple.
- 2026-11-09 — Debug-only sleep calibration tools removed; S4/S8/S8a reworded generically (rules unchanged).
- 2026-11-09 — T4–T4d added (animated water drop card on Today, haptics, pace badge moved to the quick-log sheet only) from a grilling session with the user.
- 2026-11-09 — T4e (splash/haptic only for Fuely logs), T4f (Low Power Mode per Apple energy guidance; revises T4b), T4g (opening rise only when Today is on screen) — user answers after the prototype review; T4g decided by Claude at the user's request.
- 2026-11-10 — T5, T5a (Today: date removed, one recent drink + Show All under the water card, drop shrinks on short screens) and G8 (no widget animation) from a grilling session with the user.
- 2026-11-15 — §11 Weekly recap (WR1–WR10) added from a grilling session with the user; WR4a thresholds are Claude's defaults, WR6 emoji set and motion await the prototype review.
- 2026-11-16 — WR3a (ring-tile layout chosen by the user), WR6a (emoji approved), WR4b / WR8a / WR10a (core clarifications, defaults by Claude).
- 2026-12-02 — §12 Apple Watch (AW1–AW9) added from a design interview with the user: a watchOS 11+ companion app for water logging only (Crown amount 50–1000 ml, Log + 5 s Undo, HealthKit first + WatchConnectivity nudge with a shared sync id, watch samples count as Fuely's own, goal/default amount via application context, HealthKit required, reminders iPhone-only). P1 revised (watch app in scope); P4 target budget is now app + widget extension + watch app. W5b added and W5/W6b updated: widget picker/amount max 2000 → 1000 ml, app custom amount 1–5000 → 1–2000 ml, Log Water intent limited to 1–1000 ml ("Enter 1 to 1000 ml.").
- 2026-12-02 — AW4a: watch import rules (no iPhone re-save, Undo nudge, 1 h grace for an import missing from HealthKit, versioned payloads); core defaults by Claude.
- 2026-12-02 — AW2 + AW3 rewritten (user decision after the first watch build): the single crown screen is replaced by a Timers-style main screen (scrolling page: ring, Custom, six presets 150–500 ml that log at once) and a pushed Custom crown editor that starts at the iPhone default and logs with a bottom Log button. Undo window 5 s → **3 s**, shown in the bottom toolbar as "✓ 400 ml · Undo" with a ~1 s checkmark on the tapped preset and a VoiceOver announcement; no auto-scroll after a log. The old "no scrolling" rule and the amount reset on each app open are gone (the app still opens on the main screen, scrolled to the top).
- 2026-12-03 — AW2: the Undo bar is just an "Undo" button (user decision after the first device build; was "✓ 400 ml · Undo"). Its VoiceOver label is "Undo, 400 milliliters"; the 3 s window, success haptic, tile checkmark and "Logged 400 milliliters" announcement are unchanged. AW3 clarified after fixing the crown on device: the detent clicks are the system's crown haptics, and the end-stop haptic plays when the crown reaches 50 or 1000 ml (nothing can be felt past the end, since watchOS sends no crown events there).
- 2026-12-05 — W6b revised (user decision): lock screen −/+ removed because each tap was slow and sometimes blanked the screen. Fuely Line / Rings picker is now `✕  250 ml  ✓` (Settings widget amount), Fuely Circle no longer cycles presets; ✓ logs, ✕ cancels, ~2 min expiry unchanged. Home Screen pickers unchanged.
- 2026-12-06 — W6b revised (user bug report: (+) on the Home Screen widget opened the lock screen picker too): Home Screen and lock screen pickers are separate; lock screen widgets share one picker (as do small + medium Home Screen). The lock screen picker always starts at the Settings widget amount.
