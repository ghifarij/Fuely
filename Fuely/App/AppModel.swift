import FuelyCore
import Foundation
import Observation
import OSLog
import UserNotifications
import WidgetKit

/// The app's single source of UI state. Loads the `TodaySummary` from the App Group store,
/// refreshes from HealthKit on launch and foreground, and routes every water write through
/// `WaterLogService` (store first, then HealthKit; DECISIONS W4). Reloads the widgets and
/// reschedules the reminders (R5) after every refresh and write.
@Observable
@MainActor
final class AppModel {
    let store: FuelyStore
    /// nil in previews, tests and when HealthKit is unavailable.
    private let healthKit: (any HealthKitClient)?
    private let calendar: Calendar
    private let now: () -> Date
    private let reloadsWidgets: Bool
    /// False in previews: no system permission prompts.
    private let asksSystemPermissions: Bool
    /// Schedules the reminder notifications; nil in previews and tests.
    private let notifications: (any NotificationScheduling)?

    private(set) var settings: FuelySettings = .default
    /// The settings were read from the store at least once (so a failed read never shows onboarding
    /// to someone who already finished it).
    private(set) var hasLoadedSettings = false
    private(set) var summary: TodaySummary
    /// Fuely's own entries today, newest first (swipe to delete, DECISIONS W7).
    private(set) var todayEntries: [WaterEntry] = []
    /// What Undo would remove: today's newest Fuely entry.
    private(set) var undoCandidate: WaterEntry?
    private(set) var isRefreshing = false
    /// Why the last HealthKit read failed (e.g. locked); nil after a good refresh.
    private(set) var refreshIssue: HealthSyncIssue?
    /// A store read/write failed; shown as a small error line.
    private(set) var storeError: String?
    /// Requests from outside the Today view (deep links) to show the quick-log sheet.
    var isQuickLogPresented = false
    /// Fuely's write access to Apple Health water (the only permission HealthKit reveals).
    private(set) var healthAccess: HealthAccessStatus = .unavailable
    /// Whether iOS shows Fuely's notifications (Settings → Reminders).
    private(set) var notificationPermission: NotificationPermission = .allowed
    @ObservationIgnored private var rescheduleTask: Task<Void, Never>?
    /// Called with the watch's context (goal, default amount) after every reload; the connector
    /// sends it when it changed (DECISIONS AW6).
    @ObservationIgnored var watchContextDidChange: ((WatchContext) -> Void)?

    /// The weekly recap on screen and what waits behind the quick-log sheet (DECISIONS WR7, WR9).
    private var recapFlow = WeeklyRecapFlow()
    /// An open of the app (launch, foreground) still has to check for a new weekly recap.
    @ObservationIgnored private var needsRecapCheck = false

    /// Wall-clock time of the latest request for the Today drop's opening rise (DECISIONS T4a);
    /// nil once the drop played it. Only `WaterDropMotion` decides when to request it.
    /// Only set when Today's drop can pick it up within `WaterDropMotion.pendingRiseLifetime` (T4g).
    private(set) var openingRiseRequestedAt: Date?
    /// Bumped on every drink logged in Fuely (quick-log sheet). The drop splashes and plays the light
    /// haptic only for these, not for other apps' water arriving with a Health refresh (T4e).
    private(set) var fuelyLogCount = 0
    @ObservationIgnored private var hasBecomeActive = false
    @ObservationIgnored private var backgroundedAt: Date?
    /// Where the last celebrated day (T4c) is remembered; nil keeps it in memory only (previews).
    @ObservationIgnored private let celebrationDefaults: UserDefaults?
    @ObservationIgnored private var lastCelebratedDay: Date?
    private static let lastCelebratedDayKey = "waterGoalLastCelebratedDay"

    private static let log = Logger(subsystem: "com.afgaghifari.fuely", category: "AppModel")

    init(store: FuelyStore, healthKit: (any HealthKitClient)?, calendar: Calendar = .current,
         now: @escaping () -> Date = Date.init, reloadsWidgets: Bool = true, asksSystemPermissions: Bool = true,
         notifications: (any NotificationScheduling)? = nil, celebrationDefaults: UserDefaults? = nil) {
        self.store = store
        self.celebrationDefaults = celebrationDefaults
        self.lastCelebratedDay = celebrationDefaults?.object(forKey: Self.lastCelebratedDayKey) as? Date
        self.healthKit = healthKit
        self.calendar = calendar
        self.now = now
        self.reloadsWidgets = reloadsWidgets
        self.asksSystemPermissions = asksSystemPermissions
        self.notifications = notifications
        self.summary = TodaySummary.make(settings: .default, waterLog: WaterLog(), snapshot: nil,
                                         now: now(), calendar: calendar)
        reload()
        updateHealthAccess()
    }

    /// The live model: App Group store + live HealthKit client (app process only).
    static func live() -> AppModel {
        let store: FuelyStore
        do {
            store = try FuelyStore.appGroup()
        } catch {
            // Without the App Group the widget can't see the data, but the app still works.
            log.error("App Group unavailable, using a local store: \(error.localizedDescription)")
            let support = URL.applicationSupportDirectory.appending(path: "Fuely", directoryHint: .isDirectory)
            store = FuelyStore(directory: support)
        }
        let healthKit: (any HealthKitClient)? = WaterLogService.canUseHealthKit ? LiveHealthKitClient() : nil
        migrateOnboardingFlag(into: store)
        return AppModel(store: store, healthKit: healthKit, notifications: LiveNotificationCenter(),
                        celebrationDefaults: .standard)
    }

    /// Phase 2A kept the onboarding flag in `UserDefaults`; it now lives in `FuelySettings`.
    private static func migrateOnboardingFlag(into store: FuelyStore) {
        let key = "hasCompletedOnboarding"
        guard UserDefaults.standard.bool(forKey: key) else { return }
        do {
            try store.updateSettings { $0.hasCompletedOnboarding = true }
            UserDefaults.standard.removeObject(forKey: key)
        } catch {
            log.error("Onboarding flag migration failed: \(error.localizedDescription)")
        }
    }

    var currentDate: Date { now() }

    /// Show the first-launch onboarding (DECISIONS O1).
    var needsOnboarding: Bool { hasLoadedSettings && !settings.hasCompletedOnboarding }

    /// Marks onboarding as done and remembers when (the flag and the date live in `FuelySettings`;
    /// weekly recaps start from that date, WR10).
    func completeOnboarding() {
        let date = now()
        updateSettings { $0.completeOnboarding(at: date) }
    }

    /// Keeps the pace and the day current while the Today screen stays open: re-derives the summary
    /// from the store at the start of every minute. Never touches HealthKit. Runs until cancelled.
    func runMinuteTicks() async {
        while !Task.isCancelled {
            let seconds = 60 - Double(calendar.component(.second, from: Date()))
            do {
                try await Task.sleep(for: .seconds(max(seconds, 1)))
            } catch {
                return
            }
            reload()
        }
    }

    /// The sync problem to show (a failed push wins over a failed read).
    var syncHint: TodayCopy.SyncHint? { TodayCopy.syncHint(summary.syncIssue ?? refreshIssue) }

    // MARK: Water drop moments (DECISIONS T4a, T4c)

    /// Call when the scene becomes active: requests the opening rise on a cold launch or after
    /// ≥ 30 min in the background.
    func sceneDidBecomeActive() {
        let play = WaterDropMotion.shouldPlayOpeningRise(isColdLaunch: !hasBecomeActive,
                                                         backgroundedAt: backgroundedAt, now: Date())
        hasBecomeActive = true
        backgroundedAt = nil
        if play { openingRiseRequestedAt = Date() }
    }

    /// Call when the scene enters the background (starts the 30 min clock).
    func sceneDidEnterBackground() {
        backgroundedAt = Date()
    }

    /// The drop played (or skipped) the requested rise.
    func consumeOpeningRise() {
        openingRiseRequestedAt = nil
    }

    /// True once per calendar day, the first time today's water reaches the goal; remembers the day.
    func claimGoalCelebration() -> Bool {
        let date = now()
        guard WaterDropMotion.shouldCelebrate(fraction: summary.water.fraction, lastCelebratedDay: lastCelebratedDay,
                                              now: date, calendar: calendar) else { return false }
        lastCelebratedDay = date
        celebrationDefaults?.set(date, forKey: Self.lastCelebratedDayKey)
        return true
    }

    // MARK: Loading

    /// Re-reads the stored state (no HealthKit). Cheap; call after any change.
    func reload() {
        let date = now()
        do {
            let settings = try store.settings()
            let waterLog = try store.waterLog()
            self.settings = settings
            hasLoadedSettings = true
            summary = TodaySummary.make(settings: settings, waterLog: waterLog, snapshot: try store.healthSnapshot(),
                                        now: date, calendar: calendar)
            todayEntries = waterLog.entries(onDayOf: date, calendar: calendar).sorted { $0.date > $1.date }
            undoCandidate = waterLog.undoCandidate(now: date, calendar: calendar)
            storeError = nil
            watchContextDidChange?(WatchContext(settings: settings))
        } catch {
            Self.log.error("Store read failed: \(error.localizedDescription)")
            storeError = "Couldn't read your Fuely data."
        }
    }

    /// A launch or a return to the foreground: the Health refresh, then the weekly recap check (WR7).
    func refreshOnOpen() async {
        needsRecapCheck = true
        await refresh()
    }

    /// Pushes queued water to HealthKit and reads sleep, workouts and other apps' water
    /// (HealthSync.refresh). Call on launch and whenever the scene becomes active.
    ///
    /// One at a time. The recap check of an open runs at the end of the refresh that is in flight,
    /// inside the same guard, so it never runs twice at once.
    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        let signpost = FuelySignpost.begin("App refresh")
        defer {
            isRefreshing = false
            FuelySignpost.end(signpost)
        }
        if let healthKit {
            do {
                try await HealthSync(store: store, healthKit: healthKit, calendar: calendar).refresh(now: now())
                refreshIssue = nil
            } catch {
                refreshIssue = HealthSyncIssue(error)
                Self.log.notice("HealthKit refresh failed: \(error.localizedDescription)")
            }
            reload()
            updateHealthAccess()
        } else {
            reload()
        }
        reloadWidgets()
        await rescheduleReminders()
        while needsRecapCheck {
            needsRecapCheck = false
            await checkWeeklyRecap()
        }
    }

    /// Asks for Health access (onboarding and the "Health access off" hint), then refreshes.
    func requestHealthAuthorization() async {
        guard let healthKit else { return }
        do {
            try await healthKit.requestAuthorization()
        } catch {
            Self.log.notice("Health authorization failed: \(error.localizedDescription)")
        }
        updateHealthAccess()
        await refresh()
    }

    private func updateHealthAccess() {
        healthAccess = healthKit?.waterWriteAccess() ?? .unavailable
    }

    /// Asks for permission to send reminders (onboarding O1, Settings), then schedules them.
    @discardableResult
    func requestNotificationAuthorization() async -> Bool {
        guard asksSystemPermissions else { return false }
        var granted = false
        do {
            granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        } catch {
            Self.log.notice("Notification authorization failed: \(error.localizedDescription)")
        }
        await rescheduleReminders()
        return granted
    }

    // MARK: Reminders (DECISIONS R1, R1b, R2–R5)

    /// Re-reads the notification permission and replaces Fuely's pending reminders with a fresh plan
    /// from the store. Called after every refresh, water change and settings change.
    /// Re-reads whether iOS shows Fuely's notifications (Settings opens, returns from iOS Settings).
    func refreshNotificationPermission() async {
        guard let notifications else { return }
        notificationPermission = await notifications.permission()
    }

    /// Runs one at a time, in call order, so a quick off→on never ends with the older plan applied last.
    func rescheduleReminders() async {
        guard let notifications else { return }
        let previous = rescheduleTask
        let task = Task { @MainActor in
            await previous?.value
            notificationPermission = await notifications.permission()
            await ReminderScheduler(store: store, center: notifications, calendar: calendar)
                .rescheduleQuietly(now: now(), leadTime: ReminderPlanner.leadAfterActivity)
        }
        rescheduleTask = task
        await task.value
    }

    // MARK: Water

    private var waterService: WaterLogService {
        WaterLogService(store: store, healthKit: healthKit, calendar: calendar)
    }

    /// Logs a drink (quick-log buttons or custom amount). Returns the entry, nil on failure.
    @discardableResult
    func logWater(amountML: Int) async -> WaterEntry? {
        do {
            let (entry, _) = try await waterService.log(amountML: amountML, at: now())
            reload()
            fuelyLogCount += 1
            reloadWidgets()
            await rescheduleReminders()
            return entry
        } catch {
            Self.log.error("Log water failed: \(error.localizedDescription)")
            storeError = "Couldn't save that drink. Please try again."
            return nil
        }
    }

    /// A nudge from the watch app (DECISIONS AW4, AW4a): imports the drink logged there (the watch
    /// already saved it to HealthKit, so nothing is queued) or removes the one undone there. When the
    /// totals changed, the widgets and reminders follow as after any other log.
    func applyWatchMessage(_ message: WatchWaterMessage) async {
        do {
            guard try store.applyWatchMessage(message, receivedAt: now()).changedTotals else { return }
        } catch {
            Self.log.error("Watch import failed: \(error.localizedDescription)")
            return
        }
        reload()
        reloadWidgets()
        await rescheduleReminders()
    }

    /// Undo: removes today's newest Fuely entry (DECISIONS W7).
    func undoLatest() async {
        guard let entry = undoCandidate else { return }
        await delete(entry)
    }

    /// Deletes a Fuely entry and its HealthKit sample, from Today or today's day detail (the entry
    /// may exist only in HealthKit). Other apps' entries and finished days are read-only (W7, W7a).
    func delete(_ entry: WaterEntry) async {
        guard entry.isDeletable, isEditable(day: entry.date) else { return }
        do {
            try await waterService.delete(entry, at: now())
        } catch {
            Self.log.error("Delete failed: \(error.localizedDescription)")
            storeError = "Couldn't delete that drink. Please try again."
        }
        reload()
        reloadWidgets()
        await rescheduleReminders()
    }

    // MARK: Weekly recap (DECISIONS §11)

    /// The recap to show full screen over everything; nil = none.
    var presentedRecap: WeeklyRecap? { recapFlow.presented }

    private var recapService: WeeklyRecapService {
        WeeklyRecapService(store: store,
                           loader: WeekHistoryLoader(store: store, healthKit: healthKit, calendar: calendar),
                           calendar: calendar)
    }

    private var recapContext: WeeklyRecapFlow.Context {
        WeeklyRecapFlow.Context(isOnboarded: hasLoadedSettings && settings.hasCompletedOnboarding,
                                isQuickLogOpen: isQuickLogPresented)
    }

    /// Makes the recaps of finished weeks and pops up the newest one if it was never shown (WR7,
    /// WR8). Only from `refresh`, after the Health refresh of an open. Failures stay quiet.
    private func checkWeeklyRecap() async {
        guard recapContext.isOnboarded else { return }
        do {
            let recap = try await recapService.refresh(now: now())
            recapFlow.offer(recap, in: recapContext)
        } catch {
            Self.log.notice("Weekly recap check failed: \(error.localizedDescription)")
        }
    }

    /// The saved recap of the week containing `date`, for the Week view's button (WR9).
    func savedRecap(forWeekContaining date: Date) -> WeeklyRecap? {
        do {
            return try recapService.recap(forWeekContaining: date)
        } catch {
            Self.log.notice("Weekly recap read failed: \(error.localizedDescription)")
            return nil
        }
    }

    /// The Week view's "Weekly recap" button: the same full screen, without counting as the pop-up.
    func reopenRecap(_ recap: WeeklyRecap) {
        recapFlow.reopen(recap)
    }

    /// The recap is on screen: the pop-up is recorded as shown, so it never pops up again (WR7).
    func recapDidAppear() {
        guard let recap = recapFlow.didAppear() else { return }
        do {
            try recapService.markShown(recap)
        } catch {
            Self.log.notice("Weekly recap mark failed: \(error.localizedDescription)")
        }
    }

    /// "Start this week".
    func closeRecap() {
        recapFlow.close()
    }

    /// The recap has left the screen: a quick-log request that waited for it opens now.
    func recapDidDismiss() {
        if recapFlow.recapDidDismiss(in: recapContext) { isQuickLogPresented = true }
    }

    /// The quick-log sheet has closed: a recap that waited for it pops up now (WR7).
    func quickLogDidDismiss() {
        recapFlow.quickLogDidDismiss(in: recapContext)
    }

    // MARK: History

    /// The Monday–Sunday week containing `date` (DECISIONS T3, K2): HealthKit when it can be read,
    /// otherwise the stored data. nil only when the store can't be read.
    func week(containing date: Date) async -> (week: WeekHistory, issue: HealthSyncIssue?)? {
        let loader = WeekHistoryLoader(store: store, healthKit: healthKit, calendar: calendar)
        do {
            return try await loader.load(weekContaining: date, now: now())
        } catch {
            Self.log.error("Week load failed: \(error.localizedDescription)")
            return nil
        }
    }

    var calendarForDisplay: Calendar { calendar }

    /// Whether drinks on `day` can still be deleted: today only, checked against the current time on
    /// every call (W7a).
    func isEditable(day: Date) -> Bool {
        DayEditability.isEditable(day: day, now: now(), calendar: calendar)
    }

    // MARK: Settings (Settings and Onboarding write through here)

    /// Writes the settings (clamped to `SettingsLimits`), then reloads the Today state and the widgets.
    func updateSettings(_ body: (inout FuelySettings) -> Void) {
        do {
            try store.updateSettings { settings in
                body(&settings)
                settings = settings.sanitized()
            }
        } catch {
            Self.log.error("Settings write failed: \(error.localizedDescription)")
            storeError = "Couldn't save your settings."
        }
        reload()
        reloadWidgets()
        Task { await rescheduleReminders() }
    }

    // MARK: Deep links

    func handle(_ url: URL) {
        switch FuelyDeepLink(url: url) {
        case .quickLog?:
            // Never over the recap: there the sheet waits until "Start this week".
            if recapFlow.requestQuickLog() { isQuickLogPresented = true }
        case .today?, nil: break
        }
    }

    private func reloadWidgets() {
        guard reloadsWidgets else { return }
        WidgetCenter.shared.reloadAllTimelines()
    }
}
