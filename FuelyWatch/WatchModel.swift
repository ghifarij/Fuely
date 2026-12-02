import Foundation
import FuelyCore
import Observation
import OSLog

/// The feedback the watch plays (DECISIONS AW2, AW3).
enum WatchHaptic {
    /// One 50 ml crown step in the editor.
    case step
    /// The crown was turned past 50 or 1000 ml.
    case edge
    /// A drink was logged.
    case success
    /// The drink was undone.
    case undo
    /// Saving or undoing failed.
    case failure
}

/// A screen pushed from the main screen (AW3).
enum WatchLogRoute: Hashable {
    /// The Custom crown editor, starting at the default amount.
    case custom
}

/// Where the main screen scrolls to (it opens at the top).
enum WatchScrollTarget: Hashable {
    case top
    /// The last preset row (DEBUG screenshots).
    case presets
}

/// The watch app (DECISIONS AW2–AW7): the main screen (ring, Custom, presets, Undo in the bottom
/// toolbar for 3 s) and the Custom crown editor. Water goes to the watch's own HealthKit store first
/// (AW4); `onWaterChange` then tells the iPhone (the nudge). The pure rules live in FuelyCore
/// (`WatchPresets`, `CrownAmount`, `WatchUndoWindow`, `WatchToday`, `WatchProgress`,
/// `WatchHealthAccess`).
@Observable
@MainActor
final class WatchModel {
    /// The editor's crown runs one detent past each end, so a turn past 50 or 1000 ml is seen (the
    /// end-stop haptic) and the value is snapped back.
    static let crownRange: ClosedRange<Double> =
        Double(CrownAmount.rangeML.lowerBound - CrownAmount.stepML)...Double(CrownAmount.rangeML.upperBound + CrownAmount.stepML)

    @ObservationIgnored private let health: (any WatchWaterHealth)?
    @ObservationIgnored private let cache: WatchContextCache
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let haptics: @MainActor (WatchHaptic) -> Void
    /// Posts a VoiceOver announcement.
    @ObservationIgnored private let announce: @MainActor (String) -> Void

    /// Goal and default amount from the iPhone (AW6).
    private(set) var context: WatchContext
    /// Screens pushed on the main screen (the Custom editor).
    var path: [WatchLogRoute] = []
    /// A request for the main screen to scroll; `id` changes with each request.
    private(set) var scrollRequest: (id: Int, target: WatchScrollTarget) = (0, .top)
    /// The crown editor's amount; starts at the default each time the editor opens.
    private(set) var editorAmount: CrownAmount
    /// Bound to the editor's `digitalCrownRotation`; always one of the amounts (or one detent past
    /// an end).
    var crownValue: Double
    /// Today's water in the watch's HealthKit (all sources).
    private(set) var todayTotalML = 0
    private(set) var access: WatchHealthAccess
    private(set) var button: WatchLogButton = .log
    private(set) var isWorking = false
    /// A short error under the button; nil when all is well.
    private(set) var errorText: String?
    /// The preset that just logged shows a checkmark for `presetFlashDuration` (AW2).
    private(set) var flashedPresetML: Int?

    /// The last drink logged here, what Undo removes.
    @ObservationIgnored private var lastLog: WatchWaterMessage?
    @ObservationIgnored private var undoWindow: WatchUndoWindow?
    @ObservationIgnored private var undoExpiry: Task<Void, Never>?
    @ObservationIgnored private var activeTasks: [Task<Void, Never>] = []
    @ObservationIgnored private var refreshGeneration = 0
    @ObservationIgnored private var flashExpiry: Task<Void, Never>?
    static let presetFlashDuration: Duration = .seconds(1)
    #if DEBUG
    /// Screenshots only (`WatchDemo`): Undo and the preset checkmark stay instead of timing out.
    @ObservationIgnored var demoHoldsFeedback = false
    #endif
    /// Called after a drink is saved to or deleted from HealthKit (the iPhone nudge, AW4).
    @ObservationIgnored var onWaterChange: ((WatchWaterMessage) -> Void)?

    private static let log = Logger(subsystem: "com.afgaghifari.fuely.watchkitapp", category: "WatchModel")

    init(health: (any WatchWaterHealth)?, cache: WatchContextCache, calendar: Calendar = .current,
         now: @escaping () -> Date = Date.init, haptics: @escaping @MainActor (WatchHaptic) -> Void = { _ in },
         announce: @escaping @MainActor (String) -> Void = { _ in }) {
        self.health = health
        self.cache = cache
        self.calendar = calendar
        self.now = now
        self.haptics = haptics
        self.announce = announce
        let context = cache.load()
        self.context = context
        let start = WatchPresets(context: context).editorStart
        editorAmount = start
        crownValue = Double(start.amountML)
        access = WatchHealthAccess(health?.waterWriteAccess() ?? .unavailable)
    }

    var progress: WatchProgress { WatchProgress(totalML: todayTotalML, goalML: context.goalML) }

    /// The presets and where the Custom editor starts.
    var presets: WatchPresets { WatchPresets(context: context) }

    /// The drink Undo removes; nil while no Undo shows.
    var undoAmountML: Int? {
        if case .undo = button, let lastLog { return lastLog.amountML }
        return nil
    }

    /// Logging needs Health; while not asked yet, a tap asks first (AW7).
    var canLog: Bool {
        access == .ready || access == .needsPermission
    }

    // MARK: Lifecycle

    /// The app opened (launch, or back from the background): it starts on the main screen,
    /// scrolled to the top, then goes live. (A wrist raise keeps whatever was showing.)
    func appDidOpen() {
        path = []
        scroll(to: .top)
        becameActive()
    }

    func scroll(to target: WatchScrollTarget) {
        scrollRequest = (scrollRequest.id + 1, target)
    }

    /// The screen is live (also after a wrist raise): re-checks access, asks for it the first time,
    /// and follows HealthKit and the clock until `resignActive`.
    func becameActive() {
        stopObserving()
        refreshButton()
        updateAccess()
        activeTasks = [
            Task { [weak self] in
                await self?.askForAccessIfNeeded()
                await self?.observeWater()
            },
            Task { [weak self] in await self?.refreshAtMidnight() },
        ]
    }

    func resignActive() {
        stopObserving()
    }

    private func stopObserving() {
        activeTasks.forEach { $0.cancel() }
        activeTasks = []
    }

    /// A new goal / default amount from the iPhone (AW6). The next Custom editor starts at the new
    /// default; an open editor keeps the amount being set.
    func apply(_ context: WatchContext) {
        cache.save(context)
        guard context != self.context else { return }
        self.context = context
    }

    // MARK: Presets and Undo (AW2)

    /// A preset: logs at once (no confirmation); the tile then shows a checkmark for ~1 s and the
    /// bottom toolbar "✓ 250 ml · Undo" for 3 s. The scroll position stays (AW2).
    func logPreset(_ amountML: Int) {
        Task {
            guard await log(amountML: amountML) else { return }
            flashPreset(amountML)
        }
    }

    /// The editor's Log: back to the main screen (where it was scrolled), then log.
    func logFromEditor() {
        let amountML = editorAmount.amountML
        path = []
        Task { await log(amountML: amountML) }
    }

    private func flashPreset(_ amountML: Int) {
        flashedPresetML = amountML
        flashExpiry?.cancel()
        #if DEBUG
        if demoHoldsFeedback { return }
        #endif
        flashExpiry = Task { [weak self] in
            try? await Task.sleep(for: Self.presetFlashDuration)
            guard !Task.isCancelled else { return }
            self?.flashedPresetML = nil
        }
    }

    func tapUndo() {
        guard case .undo(let id) = button else { return }
        Task { await undo(entryID: id) }
    }

    // MARK: Crown editor (AW3)

    /// The editor opened: it starts at the default amount every time.
    func startEditing() {
        editorAmount = presets.editorStart
        crownValue = Double(editorAmount.amountML)
    }

    /// The crown binding changed: snap to 50 ml, click per step, end-stop haptic past an end.
    func crownDidChange(to value: Double) {
        let before = editorAmount.amountML
        let step = editorAmount.set(crownValue: value)
        if step.hitEdge {
            haptics(.edge)
        } else if step.amountML != before {
            haptics(.step)
        }
        if Double(step.amountML) != value { crownValue = Double(step.amountML) }
    }

    /// VoiceOver's adjustable action: one 50 ml step up or down.
    func adjustAmount(by detents: Int) {
        let step = editorAmount.step(by: detents)
        haptics(step.hitEdge ? .edge : .step)
        crownValue = Double(step.amountML)
    }

    // MARK: Log and Undo (AW2, AW4)

    /// Saves a drink to the watch's HealthKit; true when it was saved.
    @discardableResult
    func log(amountML: Int) async -> Bool {
        guard let health, !isWorking else { return false }
        isWorking = true
        defer { isWorking = false }
        if access == .needsPermission { await requestAccess() }
        guard access.canLog else { return false }
        let date = now()
        let entry = WaterEntry(date: date, amountML: CrownAmount.snapped(amountML), source: .fuely)
        do {
            _ = try await health.saveWater(entry)
        } catch {
            Self.log.error("Save failed: \(error.localizedDescription)")
            errorText = WatchCopy.saveFailed
            haptics(.failure)
            updateAccess()
            return false
        }
        errorText = nil
        haptics(.success)
        announce(WatchCopy.loggedAnnouncement(entry.amountML))
        todayTotalML += entry.amountML
        let message = WatchWaterMessage(kind: .log, entryID: entry.id, amountML: entry.amountML, date: date)
        lastLog = message
        // The 3 s start once the drink is saved, so Undo is never cut short by a slow save.
        undoWindow = WatchUndoWindow(entryID: entry.id, loggedAt: now())
        refreshButton()
        onWaterChange?(message)
        await refreshTotal()
        return true
    }

    func undo(entryID: UUID) async {
        guard let health, !isWorking, let logged = lastLog, logged.entryID == entryID else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await health.deleteWater(entryID: entryID)
        } catch {
            Self.log.error("Undo failed: \(error.localizedDescription)")
            errorText = WatchCopy.undoFailed
            haptics(.failure)
            return
        }
        errorText = nil
        haptics(.undo)
        flashedPresetML = nil
        lastLog = nil
        undoWindow = nil
        refreshButton()
        todayTotalML = max(todayTotalML - logged.amountML, 0)
        onWaterChange?(WatchWaterMessage(kind: .undo, entryID: entryID, amountML: logged.amountML, date: logged.date))
        await refreshTotal()
    }

    func dismissError() {
        errorText = nil
    }

    /// Log or Undo for the current time; schedules the switch back to Log.
    private func refreshButton() {
        let date = now()
        button = WatchUndoWindow.button(for: undoWindow, at: date)
        undoExpiry?.cancel()
        guard let undoWindow, button != .log else { return }
        #if DEBUG
        if demoHoldsFeedback { return }
        #endif
        let remaining = undoWindow.remaining(at: date)
        undoExpiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(remaining))
            guard !Task.isCancelled else { return }
            self?.refreshButton()
        }
    }

    // MARK: Health

    private func updateAccess() {
        access = WatchHealthAccess(health?.waterWriteAccess() ?? .unavailable)
    }

    private func askForAccessIfNeeded() async {
        if access == .needsPermission { await requestAccess() }
    }

    /// Water only: read + write `dietaryWater` (AW7).
    private func requestAccess() async {
        guard let health else { return }
        do {
            try await health.requestWaterAuthorization()
        } catch {
            Self.log.notice("Health authorization failed: \(error.localizedDescription)")
        }
        updateAccess()
    }

    /// Reads today's total now and whenever water changes in HealthKit, until cancelled.
    private func observeWater() async {
        guard let health else { return }
        await refreshTotal()
        for await _ in health.waterChanges() {
            guard !Task.isCancelled else { return }
            await refreshTotal()
        }
    }

    /// Today's total resets at local midnight (AW6), also while the app stays open.
    private func refreshAtMidnight() async {
        while !Task.isCancelled {
            let wait = WatchToday.nextMidnight(after: now(), calendar: calendar).timeIntervalSince(now())
            do {
                try await Task.sleep(for: .seconds(max(wait, 1)))
            } catch {
                return
            }
            await refreshTotal()
        }
    }

    /// Sums every water sample since local midnight (W4). A failed read keeps the last total.
    func refreshTotal() async {
        guard let health, access != .unavailable else { return }
        refreshGeneration += 1
        let generation = refreshGeneration
        let today = WatchToday.interval(containing: now(), calendar: calendar)
        do {
            let entries = try await health.waterEntries(in: today)
            guard generation == refreshGeneration else { return }
            todayTotalML = WatchToday.totalML(of: entries)
        } catch {
            Self.log.notice("Water read failed: \(error.localizedDescription)")
        }
    }
}
