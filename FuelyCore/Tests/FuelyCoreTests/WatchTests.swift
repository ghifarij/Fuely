import Foundation
import Testing
@testable import FuelyCore

/// The Digital Crown amount on the watch (DECISIONS AW2, AW3).
@Suite struct CrownAmountTests {
    @Test func rangeMatchesTheWidgetPicker() {
        #expect(CrownAmount.rangeML == 50...1000)
        #expect(CrownAmount.rangeML == SettingsLimits.widgetDraftML)
        #expect(CrownAmount.stepML == 50)
    }

    @Test(arguments: [(250, 250), (50, 50), (1000, 1000), (275, 300), (274, 250), (225, 250), (330, 350),
                      (24, 50), (0, 50), (-100, 50), (1020, 1000), (1030, 1000), (5000, 1000)])
    func startsAtTheDefaultRoundedAndClamped(defaultML: Int, expected: Int) {
        #expect(CrownAmount(defaultML: defaultML).amountML == expected)
    }

    @Test func eachDetentStepsFiftyMillilitres() {
        var amount = CrownAmount(defaultML: 250)
        #expect(amount.step(by: 1) == CrownStep(amountML: 300, hitEdge: false))
        #expect(amount.step(by: -2) == CrownStep(amountML: 200, hitEdge: false))
        #expect(amount.step(by: 3) == CrownStep(amountML: 350, hitEdge: false))
        #expect(amount.amountML == 350)
    }

    @Test func zeroDetentsChangesNothing() {
        var amount = CrownAmount(defaultML: 250)
        #expect(amount.step(by: 0) == CrownStep(amountML: 250, hitEdge: false))
    }

    @Test func reachingAnEndIsNotAnEdgeHitButPushingPastItIs() {
        var amount = CrownAmount(defaultML: 950)
        #expect(amount.step(by: 1) == CrownStep(amountML: 1000, hitEdge: false))
        #expect(amount.isAtMaximum)
        #expect(amount.step(by: 1) == CrownStep(amountML: 1000, hitEdge: true))
        #expect(amount.amountML == 1000)

        var low = CrownAmount(defaultML: 100)
        #expect(low.step(by: -1) == CrownStep(amountML: 50, hitEdge: false))
        #expect(low.isAtMinimum)
        #expect(low.step(by: -1) == CrownStep(amountML: 50, hitEdge: true))
    }

    @Test func aBigSpinClampsAtTheEndAndReportsTheHit() {
        var amount = CrownAmount(defaultML: 900)
        #expect(amount.step(by: 10) == CrownStep(amountML: 1000, hitEdge: true))
        #expect(amount.step(by: -100) == CrownStep(amountML: 50, hitEdge: true))
    }

    @Test func neverWraps() {
        var amount = CrownAmount(defaultML: 1000)
        for _ in 0..<5 { amount.step(by: 1) }
        #expect(amount.amountML == 1000)
        amount = CrownAmount(defaultML: 50)
        for _ in 0..<5 { amount.step(by: -1) }
        #expect(amount.amountML == 50)
    }

    @Test func crownDetentsAreAnIndexOfTheFiftyMillilitreSteps() {
        #expect(CrownAmount.detentRange == 0...19)
        #expect(CrownAmount(defaultML: 50).detent == 0)
        #expect(CrownAmount(defaultML: 250).detent == 4)
        #expect(CrownAmount(defaultML: 1000).detent == 19)
        #expect(CrownAmount.rangeML.lowerBound + CrownAmount.detentRange.upperBound * CrownAmount.stepML
                == CrownAmount.rangeML.upperBound)
    }

    @Test func turningTheCrownSetsTheAmountFromTheDetent() {
        var amount = CrownAmount(defaultML: 250)
        #expect(amount.turn(toDetent: 5) == false)
        #expect(amount.amountML == 300)
        #expect(amount.turn(toDetent: 2) == false)
        #expect(amount.amountML == 150)
        #expect(amount.detent == 2)
    }

    @Test func arrivingAtAnEndByCrownPlaysTheEndStop() {
        var amount = CrownAmount(defaultML: 950)
        #expect(amount.turn(toDetent: 19) == true)
        #expect(amount.isAtMaximum)
        // Settling again on the same end (no change) plays nothing more.
        #expect(amount.turn(toDetent: 19) == false)
        #expect(amount.turn(toDetent: 18) == false)

        var low = CrownAmount(defaultML: 200)
        #expect(low.turn(toDetent: 0) == true)
        #expect(low.amountML == 50)
        #expect(low.turn(toDetent: 0) == false)
    }

    @Test func crownDetentsOutsideTheRangeClampAndNeverWrap() {
        var amount = CrownAmount(defaultML: 500)
        #expect(amount.turn(toDetent: 25) == true)
        #expect(amount.amountML == 1000)
        #expect(amount.turn(toDetent: -3) == true)
        #expect(amount.amountML == 50)
        #expect(amount.turn(toDetent: Int.min) == false)
        #expect(amount.amountML == 50)
        #expect(amount.turn(toDetent: Int.max) == true)
        #expect(amount.amountML == 1000)
    }

    @Test func startsFromTheWatchContextDefault() {
        let context = WatchContext(goalML: 2400, defaultAmountML: 350)
        #expect(CrownAmount(context: context).amountML == 350)
    }
}

/// Undo replaces Log for ~5 s after a log (DECISIONS AW2).
@Suite struct WatchUndoWindowTests {
    let loggedAt = Date(timeIntervalSince1970: 1_800_000_000)
    let entryID = UUID()

    @Test func lastsThreeSeconds() {
        let window = WatchUndoWindow(entryID: entryID, loggedAt: loggedAt)
        #expect(WatchUndoWindow.duration == 3)
        #expect(window.expiresAt == loggedAt.addingTimeInterval(3))
        #expect(window.isOpen(at: loggedAt))
        #expect(window.isOpen(at: loggedAt.addingTimeInterval(2.9)))
        #expect(!window.isOpen(at: loggedAt.addingTimeInterval(3)))
        #expect(!window.isOpen(at: loggedAt.addingTimeInterval(60)))
    }

    @Test func aWindowFromTheFutureIsClosed() {
        // Clock moved back: never leave Undo stuck on screen.
        let window = WatchUndoWindow(entryID: entryID, loggedAt: loggedAt)
        #expect(!window.isOpen(at: loggedAt.addingTimeInterval(-1)))
    }

    @Test func remainingCountsDownAndStopsAtZero() {
        let window = WatchUndoWindow(entryID: entryID, loggedAt: loggedAt)
        #expect(window.remaining(at: loggedAt) == 3)
        #expect(window.remaining(at: loggedAt.addingTimeInterval(2)) == 1)
        #expect(window.remaining(at: loggedAt.addingTimeInterval(9)) == 0)
        #expect(window.remaining(at: loggedAt.addingTimeInterval(-3)) == 0)
    }

    @Test func buttonIsUndoInsideTheWindowElseLog() {
        let window = WatchUndoWindow(entryID: entryID, loggedAt: loggedAt)
        #expect(WatchUndoWindow.button(for: window, at: loggedAt.addingTimeInterval(1)) == .undo(entryID))
        #expect(WatchUndoWindow.button(for: window, at: loggedAt.addingTimeInterval(3)) == .log)
        #expect(WatchUndoWindow.button(for: nil, at: loggedAt) == .log)
    }
}

/// What the watch and the iPhone send each other over WatchConnectivity (DECISIONS AW4, AW6).
@Suite struct WatchPayloadTests {
    let date = Date(timeIntervalSince1970: 1_800_000_123.5)
    let id = UUID()

    @Test func messageRoundTripsThroughADictionary() throws {
        for kind in [WatchWaterMessage.Kind.log, .undo] {
            let message = WatchWaterMessage(kind: kind, entryID: id, amountML: 300, date: date)
            let decoded = try #require(WatchWaterMessage(dictionary: message.dictionary))
            #expect(decoded == message)
            #expect(decoded.entryID == id)
            #expect(decoded.syncID == id.uuidString)
        }
    }

    @Test func messageDictionaryHoldsOnlyPropertyListValues() {
        let dictionary = WatchWaterMessage(kind: .log, entryID: id, amountML: 300, date: date).dictionary
        #expect(PropertyListSerialization.propertyList(dictionary, isValidFor: .binary))
        #expect(dictionary[WatchPayloadKey.version] as? Int == 1)
        #expect(dictionary[WatchPayloadKey.type] as? String == WatchWaterMessage.type)
    }

    @Test func messageCodableRoundTrip() throws {
        let message = WatchWaterMessage(kind: .log, entryID: id, amountML: 300, date: date)
        let data = try JSONEncoder().encode(message)
        #expect(try JSONDecoder().decode(WatchWaterMessage.self, from: data) == message)
    }

    @Test func messageRefusesBrokenOrForeignDictionaries() {
        let good = WatchWaterMessage(kind: .log, entryID: id, amountML: 300, date: date).dictionary
        func without(_ key: String) -> [String: Any] { var d = good; d.removeValue(forKey: key); return d }
        func with(_ key: String, _ value: Any) -> [String: Any] { var d = good; d[key] = value; return d }
        #expect(WatchWaterMessage(dictionary: [:]) == nil)
        #expect(WatchWaterMessage(dictionary: without(WatchPayloadKey.version)) == nil)
        #expect(WatchWaterMessage(dictionary: with(WatchPayloadKey.version, 2)) == nil)
        #expect(WatchWaterMessage(dictionary: with(WatchPayloadKey.type, WatchContext.type)) == nil)
        #expect(WatchWaterMessage(dictionary: with(WatchPayloadKey.kind, "refill")) == nil)
        #expect(WatchWaterMessage(dictionary: with(WatchPayloadKey.syncID, "not-a-uuid")) == nil)
        #expect(WatchWaterMessage(dictionary: without(WatchPayloadKey.amountML)) == nil)
        #expect(WatchWaterMessage(dictionary: with(WatchPayloadKey.amountML, 0)) == nil)
        #expect(WatchWaterMessage(dictionary: with(WatchPayloadKey.amountML, 1001)) == nil)
        #expect(WatchWaterMessage(dictionary: with(WatchPayloadKey.amountML, "300")) == nil)
        #expect(WatchWaterMessage(dictionary: without(WatchPayloadKey.date)) == nil)
        #expect(WatchWaterMessage(dictionary: with(WatchPayloadKey.date, Double.nan)) == nil)
    }

    @Test func contextRoundTripsThroughADictionary() {
        let context = WatchContext(goalML: 2800, defaultAmountML: 400)
        #expect(WatchContext(dictionary: context.dictionary) == context)
        #expect(PropertyListSerialization.propertyList(context.dictionary, isValidFor: .binary))
        #expect(context.dictionary[WatchPayloadKey.version] as? Int == 1)
    }

    @Test func contextComesFromSettings() {
        var settings = FuelySettings.default
        settings.waterGoalML = 3100
        settings.widgetAmountML = 450
        #expect(WatchContext(settings: settings) == WatchContext(goalML: 3100, defaultAmountML: 450))
    }

    @Test func contextFallsBackTo2400And250() {
        #expect(WatchContext.fallback == WatchContext(goalML: 2400, defaultAmountML: 250))
        #expect(WatchContext.fallback.goalML == FuelySettings.default.waterGoalML)
        #expect(WatchContext.fallback.defaultAmountML == WaterLogging.defaultWidgetAmountML)
        #expect(WatchContext(dictionary: [:]) == .fallback)
        var other = WatchContext(goalML: 2800, defaultAmountML: 400).dictionary
        other[WatchPayloadKey.version] = 99
        #expect(WatchContext(dictionary: other) == .fallback)
    }

    @Test func contextFallsBackFieldByField() {
        var dictionary = WatchContext(goalML: 2800, defaultAmountML: 400).dictionary
        dictionary[WatchPayloadKey.defaultAmountML] = 5000
        #expect(WatchContext(dictionary: dictionary) == WatchContext(goalML: 2800, defaultAmountML: 250))
        dictionary[WatchPayloadKey.goalML] = -1
        #expect(WatchContext(dictionary: dictionary) == .fallback)
    }

    @Test func contextCodableIsTolerant() throws {
        let context = WatchContext(goalML: 2800, defaultAmountML: 400)
        let data = try JSONEncoder().encode(context)
        #expect(try JSONDecoder().decode(WatchContext.self, from: data) == context)
        let partial = Data(#"{"goalML": 3000}"#.utf8)
        #expect(try JSONDecoder().decode(WatchContext.self, from: partial) == WatchContext(goalML: 3000, defaultAmountML: 250))
    }
}

/// Which HealthKit water samples are Fuely's own (DECISIONS AW5, W7).
@Suite struct WaterSampleOwnershipTests {
    let phone = "com.afgaghifari.fuely"
    let watch = "com.afgaghifari.fuely.watchkitapp"

    @Test func bundleIDs() {
        #expect(WaterSampleOwnership.phoneAppBundleID == phone)
        #expect(WaterSampleOwnership.watchAppBundleID == watch)
        #expect(WaterSampleOwnership.healthKitSyncVersion == 1)
    }

    @Test func phoneAndWatchSamplesAreFuelysOnEitherDevice() {
        for own in [phone, watch] {
            #expect(WaterSampleOwnership.isFuelyOwned(sourceBundleID: phone, ownBundleID: own))
            #expect(WaterSampleOwnership.isFuelyOwned(sourceBundleID: watch, ownBundleID: own))
            #expect(WaterSampleOwnership.fuelyBundleIDs(ownBundleID: own) == [phone, watch])
        }
    }

    @Test func otherAppsAreNotFuelys() {
        for source in ["com.apple.Health", "com.example.waterapp", "com.afgaghifari.fuelyx",
                       "com.afgaghifari.fuely.watchkitapp.extra", "com.afgaghifari.fuely.widgets", ""] {
            #expect(!WaterSampleOwnership.isFuelyOwned(sourceBundleID: source, ownBundleID: phone), "\(source)")
        }
    }
}

/// Importing the watch's nudge into the iPhone's App Group log (DECISIONS AW4, AW5, W4a).
@Suite struct WatchImportTests {
    let cal = Calendar.test()
    var now: Date { cal.at(2026, 12, 2, 10) }
    var today: DateInterval { DateInterval(start: cal.at(2026, 12, 2), end: cal.at(2026, 12, 3)) }

    private func logMessage(_ id: UUID = UUID(), ml: Int = 300, at date: Date? = nil) -> WatchWaterMessage {
        WatchWaterMessage(kind: .log, entryID: id, amountML: ml, date: date ?? now.addingTimeInterval(-30))
    }

    /// Fuely's HealthKit copy of a watch entry, as `LiveHealthKitClient` maps it.
    private func healthKitCopy(of message: WatchWaterMessage) -> WaterEntry {
        WaterEntry(id: message.entryID, date: message.date, amountML: message.amountML, source: .fuely,
                   healthKitSampleID: UUID())
    }

    @Test func aLogNudgeAddsAFuelyEntryWithoutQueuingAHealthKitSave() {
        var log = WaterLog()
        let message = logMessage()
        #expect(log.applyWatchMessage(message, receivedAt: now) == .imported)
        let entry = log.entry(id: message.entryID)
        #expect(entry?.amountML == 300)
        #expect(entry?.date == message.date)
        #expect(entry?.source == .fuely)
        #expect(entry?.isDeletable == true)
        #expect(entry?.importedAt == now)
        #expect(entry?.healthKitSampleID == nil)
        // The watch already wrote the HealthKit sample; a phone save would be a second sample.
        #expect(log.pending.isEmpty)
    }

    @Test func theSameNudgeTwiceCountsOnce() {
        var log = WaterLog()
        let message = logMessage()
        log.applyWatchMessage(message, receivedAt: now)
        #expect(log.applyWatchMessage(message, receivedAt: now.addingTimeInterval(5)) == .alreadyKnown)
        #expect(log.entries.count == 1)
    }

    @Test func nudgeThenHealthKitCopyIsOneEntry() {
        var log = WaterLog()
        let message = logMessage()
        log.applyWatchMessage(message, receivedAt: now)
        let copy = healthKitCopy(of: message)
        log.reconcile(withHealthKit: [copy], in: today, readStartedAt: now.addingTimeInterval(60))
        #expect(log.entries.count == 1)
        #expect(log.entry(id: message.entryID)?.healthKitSampleID == copy.healthKitSampleID)
        #expect(log.pending.isEmpty)
    }

    @Test func healthKitCopyThenNudgeIsOneEntry() {
        var log = WaterLog()
        let message = logMessage()
        log.reconcile(withHealthKit: [healthKitCopy(of: message)], in: today, readStartedAt: now)
        #expect(log.entries.count == 1)
        #expect(log.applyWatchMessage(message, receivedAt: now.addingTimeInterval(1)) == .alreadyKnown)
        #expect(log.entries.count == 1)
    }

    @Test func anImportStaysWhileItsHealthKitCopyIsOnTheWay() {
        var log = WaterLog()
        let message = logMessage()
        log.applyWatchMessage(message, receivedAt: now)
        log.reconcile(withHealthKit: [], in: today, readStartedAt: now.addingTimeInterval(60))
        #expect(log.entry(id: message.entryID) != nil)
        log.reconcile(withHealthKit: [], in: today, readStartedAt: now + WaterLog.watchImportGrace - 1)
        #expect(log.entry(id: message.entryID) != nil)
    }

    @Test func anImportNeverSeenInHealthKitIsDroppedAfterTheGrace() {
        // E.g. the watch undid it while the iPhone was unreachable. HealthKit is the source of truth.
        var log = WaterLog()
        let message = logMessage()
        log.applyWatchMessage(message, receivedAt: now)
        log.reconcile(withHealthKit: [], in: today, readStartedAt: now + WaterLog.watchImportGrace)
        #expect(log.entry(id: message.entryID) == nil)
        #expect(!log.isDeleted(message.entryID))
        #expect(log.pending.isEmpty)
        // If its copy turns up after all, it comes back (W4a restore).
        log.reconcile(withHealthKit: [healthKitCopy(of: message)], in: today,
                      readStartedAt: now + WaterLog.watchImportGrace + 60)
        #expect(log.entry(id: message.entryID) != nil)
    }

    @Test func anImportDeletedInHealthIsRemoved() {
        var log = WaterLog()
        let message = logMessage()
        log.applyWatchMessage(message, receivedAt: now)
        log.reconcile(withHealthKit: [healthKitCopy(of: message)], in: today, readStartedAt: now.addingTimeInterval(60))
        log.reconcile(withHealthKit: [], in: today, readStartedAt: now.addingTimeInterval(120))
        #expect(log.entry(id: message.entryID) == nil)
    }

    @Test func anUndoNudgeRemovesTheEntryAndTombstonesIt() {
        var log = WaterLog()
        let message = logMessage()
        log.applyWatchMessage(message, receivedAt: now)
        let undo = WatchWaterMessage(kind: .undo, entryID: message.entryID, amountML: 300, date: message.date)
        #expect(log.applyWatchMessage(undo, receivedAt: now.addingTimeInterval(3)) == .removed)
        #expect(log.entry(id: message.entryID) == nil)
        #expect(log.isDeleted(message.entryID))
        // The watch deletes its own sample; the iPhone queues nothing.
        #expect(log.pending.isEmpty)
        // A late duplicate of the log nudge doesn't bring it back.
        #expect(log.applyWatchMessage(message, receivedAt: now.addingTimeInterval(4)) == .alreadyDeleted)
        #expect(log.entries.isEmpty)
    }

    @Test func anUndoBeforeItsLogStillWins() {
        var log = WaterLog()
        let message = logMessage()
        let undo = WatchWaterMessage(kind: .undo, entryID: message.entryID, amountML: 300, date: message.date)
        #expect(log.applyWatchMessage(undo, receivedAt: now) == .notFound)
        #expect(log.isDeleted(message.entryID))
        #expect(log.applyWatchMessage(message, receivedAt: now.addingTimeInterval(1)) == .alreadyDeleted)
        #expect(log.entries.isEmpty)
    }

    @Test func anImportedEntryCanBeDeletedOnThePhone() {
        var log = WaterLog()
        let message = logMessage()
        log.applyWatchMessage(message, receivedAt: now)
        let deleted = log.delete(entryID: message.entryID, enqueuedAt: now.addingTimeInterval(10))
        #expect(deleted)
        #expect(log.isDeleted(message.entryID))
        #expect(log.pending.map(\.kind) == [.delete])
    }

    @Test func oldImportsArePrunedEvenWithoutAHealthKitCopy() {
        var log = WaterLog()
        let old = logMessage(at: cal.at(2026, 11, 20, 9))
        log.applyWatchMessage(old, receivedAt: cal.at(2026, 11, 20, 9, 1))
        let recent = logMessage(at: now)
        log.applyWatchMessage(recent, receivedAt: now)
        log.pruneSyncedEntries(before: cal.at(2026, 11, 25))
        #expect(log.entries.map(\.id) == [recent.entryID])
    }

    @Test func importedAtSurvivesTheStoreFormat() throws {
        var log = WaterLog()
        let message = logMessage()
        log.applyWatchMessage(message, receivedAt: now)
        let data = try JSONEncoder().encode(log)
        let decoded = try JSONDecoder().decode(WaterLog.self, from: data)
        #expect(decoded.entry(id: message.entryID)?.importedAt == now)
        // Entries written before this field existed decode with nil.
        let legacy = Data(#"{"id": "\#(UUID().uuidString)", "date": 0, "amountML": 250}"#.utf8)
        #expect(try JSONDecoder().decode(WaterEntry.self, from: legacy).importedAt == nil)
    }

    @Test func storeAppliesWatchMessages() throws {
        let store = makeTempStore()
        let message = logMessage()
        #expect(try store.applyWatchMessage(message, receivedAt: now) == .imported)
        #expect(try store.waterLog().entry(id: message.entryID)?.amountML == 300)
        #expect(try store.todaySummary(now: now, calendar: cal).water.totalML == 300)
        #expect(try store.applyWatchMessage(message, receivedAt: now) == .alreadyKnown)
        #expect(try store.todaySummary(now: now, calendar: cal).water.totalML == 300)
    }
}
