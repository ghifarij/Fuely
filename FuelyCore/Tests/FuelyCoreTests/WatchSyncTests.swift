import Foundation
import Testing
@testable import FuelyCore

/// iPhone ↔ watch sync decisions (DECISIONS AW4, AW4a, AW6).
@Suite struct WatchSyncTests {
    private let context = WatchContext(goalML: 2800, defaultAmountML: 400)

    @Test func pushesWhenNothingWasSent() {
        #expect(WatchContextSync.needsPush(context, lastSent: [:]))
        #expect(WatchContextSync.needsPush(.fallback, lastSent: [:]))
    }

    @Test func doesNotPushTheSameContextAgain() {
        #expect(!WatchContextSync.needsPush(context, lastSent: context.dictionary))
    }

    @Test func pushesWhenTheGoalOrDefaultAmountChanges() {
        #expect(WatchContextSync.needsPush(WatchContext(goalML: 3000, defaultAmountML: 400), lastSent: context.dictionary))
        #expect(WatchContextSync.needsPush(WatchContext(goalML: 2800, defaultAmountML: 300), lastSent: context.dictionary))
    }

    @Test func pushesOverAnOldOrForeignPayload() {
        var old = context.dictionary
        old[WatchPayloadKey.version] = 0
        #expect(WatchContextSync.needsPush(context, lastSent: old))
        var foreign = context.dictionary
        foreign[WatchPayloadKey.type] = WatchWaterMessage.type
        #expect(WatchContextSync.needsPush(context, lastSent: foreign))
    }

    @Test func settingsChangesReachTheContext() {
        var settings = FuelySettings.default
        let sent = WatchContext(settings: settings).dictionary
        settings.widgetAmountML = 500
        #expect(WatchContextSync.needsPush(WatchContext(settings: settings), lastSent: sent))
        settings = .default
        settings.drinkingWindow = DrinkingWindow(start: TimeOfDay(hour: 9), end: TimeOfDay(hour: 21))
        #expect(!WatchContextSync.needsPush(WatchContext(settings: settings), lastSent: sent))
    }

    @Test func theWatchKeepsItsCacheUntilSomethingArrives() {
        #expect(WatchContextSync.received([:]) == nil)
        #expect(WatchContextSync.received(context.dictionary) == context)
        var unknown = context.dictionary
        unknown[WatchPayloadKey.version] = 2
        #expect(WatchContextSync.received(unknown) == .fallback)
    }

    @Test func onlyImportsAndUndosChangeTheTotals() {
        #expect(WatchImportOutcome.imported.changedTotals)
        #expect(WatchImportOutcome.removed.changedTotals)
        #expect(!WatchImportOutcome.alreadyKnown.changedTotals)
        #expect(!WatchImportOutcome.alreadyDeleted.changedTotals)
        #expect(!WatchImportOutcome.notFound.changedTotals)
    }

    @Test func aReceivedNudgeRoundTripsIntoTheStore() throws {
        let store = makeTempStore()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let log = WatchWaterMessage(kind: .log, entryID: UUID(), amountML: 350, date: now)
        let received = try #require(WatchWaterMessage(dictionary: log.dictionary))
        #expect(try store.applyWatchMessage(received, receivedAt: now).changedTotals)
        let undo = WatchWaterMessage(kind: .undo, entryID: log.entryID, amountML: 350, date: now)
        let receivedUndo = try #require(WatchWaterMessage(dictionary: undo.dictionary))
        #expect(try store.applyWatchMessage(receivedUndo, receivedAt: now) == .removed)
        #expect(try store.waterLog().entry(id: log.entryID) == nil)
        #expect(try !store.applyWatchMessage(received, receivedAt: now).changedTotals)
    }
}
