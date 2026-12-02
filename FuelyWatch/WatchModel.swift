import Foundation
import FuelyCore
import Observation
import OSLog

/// The feedback the watch plays (DECISIONS AW2).
enum WatchHaptic {
    /// One 50 ml crown step.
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

/// The watch's one screen (DECISIONS AW2–AW7): the crown amount, today's total, Log and Undo.
/// Water goes to the watch's own HealthKit store first (AW4); `onWaterChange` then tells the
/// iPhone (the nudge). The pure rules live in FuelyCore (`CrownAmount`, `WatchUndoWindow`,
/// `WatchToday`, `WatchProgress`, `WatchHealthAccess`).
@Observable
@MainActor
final class WatchModel {
    /// The crown runs one detent past each end, so a turn past 50 or 1000 ml is seen (the end-stop
    /// haptic) and the value is snapped back.
    static let crownRange: ClosedRange<Double> =
        Double(CrownAmount.rangeML.lowerBound - CrownAmount.stepML)...Double(CrownAmount.rangeML.upperBound + CrownAmount.stepML)

    @ObservationIgnored private let health: (any WatchWaterHealth)?
    @ObservationIgnored private let cache: WatchContextCache
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let haptics: @MainActor (WatchHaptic) -> Void

    /// Goal and default amount from the iPhone (AW6).
    private(set) var context: WatchContext
    private(set) var amount: CrownAmount
    /// Bound to `digitalCrownRotation`; always one of the amounts (or one detent past an end).
    var crownValue: Double
    /// Today's water in the watch's HealthKit (all sources).
    private(set) var todayTotalML = 0
    private(set) var access: WatchHealthAccess
    private(set) var button: WatchLogButton = .log
    private(set) var isWorking = false
    /// A short error under the button; nil when all is well.
    private(set) var errorText: String?

    /// The last drink logged here, what Undo removes.
    @ObservationIgnored private var lastLog: WatchWaterMessage?
    @ObservationIgnored private var undoWindow: WatchUndoWindow?
    @ObservationIgnored private var undoExpiry: Task<Void, Never>?
    @ObservationIgnored private var activeTasks: [Task<Void, Never>] = []
    @ObservationIgnored private var refreshGeneration = 0
    /// The crown moved since the app opened (a new context then keeps the user's amount).
    @ObservationIgnored private var crownTouched = false
    /// Called after a drink is saved to or deleted from HealthKit (the iPhone nudge, AW4).
    @ObservationIgnored var onWaterChange: ((WatchWaterMessage) -> Void)?

    private static let log = Logger(subsystem: "com.afgaghifari.fuely.watchkitapp", category: "WatchModel")

    init(health: (any WatchWaterHealth)?, cache: WatchContextCache, calendar: Calendar = .current,
         now: @escaping () -> Date = Date.init, haptics: @escaping @MainActor (WatchHaptic) -> Void = { _ in }) {
        self.health = health
        self.cache = cache
        self.calendar = calendar
        self.now = now
        self.haptics = haptics
        let context = cache.load()
        self.context = context
        let amount = CrownAmount(context: context)
        self.amount = amount
        crownValue = Double(amount.amountML)
        access = WatchHealthAccess(health?.waterWriteAccess() ?? .unavailable)
    }

    var progress: WatchProgress { WatchProgress(totalML: todayTotalML, goalML: context.goalML) }

    /// The amount the button acts on: the crown amount for Log, the logged drink for Undo.
    var buttonAmountML: Int {
        if case .undo = button, let lastLog { return lastLog.amountML }
        return amount.amountML
    }

    /// Log needs Health; while not asked yet, a tap asks first (AW7).
    var isButtonEnabled: Bool {
        !isWorking && (access == .ready || access == .needsPermission)
    }

    // MARK: Lifecycle

    /// The app opened (launch, or back from the background): the amount starts again at the
    /// iPhone's default (AW3), then the screen goes live.
    func appDidOpen() {
        resetAmount()
        becameActive()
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

    /// A new goal / default amount from the iPhone (AW6). The amount follows the new default unless
    /// the crown was already turned or Undo is showing.
    func apply(_ context: WatchContext) {
        cache.save(context)
        guard context != self.context else { return }
        self.context = context
        if !crownTouched, button == .log { resetAmount() }
    }

    private func resetAmount() {
        amount = CrownAmount(context: context)
        crownValue = Double(amount.amountML)
        crownTouched = false
    }

    // MARK: Crown (AW2)

    /// The crown binding changed: snap to 50 ml, click per step, end-stop haptic past an end.
    func crownDidChange(to value: Double) {
        let before = amount.amountML
        let step = amount.set(crownValue: value)
        if step.hitEdge {
            haptics(.edge)
        } else if step.amountML != before {
            haptics(.step)
            crownTouched = true
        }
        if Double(step.amountML) != value { crownValue = Double(step.amountML) }
    }

    /// VoiceOver's adjustable action: one 50 ml step up or down.
    func adjustAmount(by detents: Int) {
        let step = amount.step(by: detents)
        haptics(step.hitEdge ? .edge : .step)
        crownTouched = true
        crownValue = Double(step.amountML)
    }

    // MARK: Log and Undo (AW2, AW4)

    func tapButton() {
        switch button {
        case .log: Task { await log() }
        case .undo(let id): Task { await undo(entryID: id) }
        }
    }

    func log() async {
        guard let health, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        if access == .needsPermission { await requestAccess() }
        guard access.canLog else { return }
        let date = now()
        let entry = WaterEntry(date: date, amountML: amount.amountML, source: .fuely)
        do {
            _ = try await health.saveWater(entry)
        } catch {
            Self.log.error("Save failed: \(error.localizedDescription)")
            errorText = WatchCopy.saveFailed
            haptics(.failure)
            updateAccess()
            return
        }
        errorText = nil
        haptics(.success)
        todayTotalML += entry.amountML
        let message = WatchWaterMessage(kind: .log, entryID: entry.id, amountML: entry.amountML, date: date)
        lastLog = message
        // The 5 s start once the drink is saved, so Undo is never cut short by a slow save.
        undoWindow = WatchUndoWindow(entryID: entry.id, loggedAt: now())
        refreshButton()
        onWaterChange?(message)
        await refreshTotal()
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
