import Foundation

/// The amount picked with the Digital Crown in the watch's Custom editor (DECISIONS AW3): 50 ml steps from
/// 50 to 1000 ml (the widget picker range, W5b). It stops at the ends and never wraps.
/// The crown turns `detent`; VoiceOver's adjustable action uses `step(by:)`.
public struct CrownAmount: Sendable, Hashable {
    public static let rangeML: ClosedRange<Int> = SettingsLimits.widgetDraftML
    public static let stepML = SettingsLimits.widgetDraftStepML

    public private(set) var amountML: Int

    /// Starts at the iPhone's default widget amount (AW3), rounded to the nearest 50 ml (halves up)
    /// and clamped into `rangeML`.
    public init(defaultML: Int) {
        amountML = Self.snapped(defaultML)
    }

    /// Starts at the default amount from the iPhone's context (or its fallback).
    public init(context: WatchContext) {
        self.init(defaultML: context.defaultAmountML)
    }

    public var isAtMinimum: Bool { amountML == Self.rangeML.lowerBound }
    public var isAtMaximum: Bool { amountML == Self.rangeML.upperBound }

    /// Moves `detents` steps of 50 ml (negative = down). `hitEdge` is true when the move asked to go
    /// past an end and was stopped there (the "end stop" haptic); reaching an end exactly is not a hit.
    @discardableResult
    public mutating func step(by detents: Int) -> CrownStep {
        let (product, overflow) = Self.stepML.multipliedReportingOverflow(by: detents)
        let (target, overflow2) = amountML.addingReportingOverflow(product)
        let requested = (overflow || overflow2) ? (detents > 0 ? Int.max : Int.min) : target
        return move(to: requested)
    }

    /// The crown's detents: 0 = 50 ml, 1 = 100 ml … 19 = 1000 ml. The crown turns in the bound value's
    /// own units (a turn moves it a few units, whatever the stride), so the editor binds this index
    /// with a stride of 1, not millilitres with a stride of 50 (which needed ~50 units of turn per step).
    public static let detentRange: ClosedRange<Int> = 0...((rangeML.upperBound - rangeML.lowerBound) / stepML)

    /// The current amount as a crown detent (see `detentRange`).
    public var detent: Int { (amountML - Self.rangeML.lowerBound) / Self.stepML }

    /// The crown settled on `detent` (the editor's `digitalCrownRotation(detent:)`); clamped into
    /// `detentRange`. True when this turn arrived at 50 or 1000 ml (the end-stop haptic): with a
    /// non-continuous crown, watchOS sends nothing once the crown is stopped at an end, so the end is
    /// marked as it's reached. No change returns false. The detent clicks themselves are the system's.
    @discardableResult
    public mutating func turn(toDetent detent: Int) -> Bool {
        let before = amountML
        let bounded = SettingsLimits.clamp(detent, Self.detentRange)
        amountML = Self.rangeML.lowerBound + bounded * Self.stepML
        return amountML != before && (isAtMinimum || isAtMaximum)
    }

    /// `ml` rounded to the nearest step (halves up) and clamped into `rangeML`.
    public static func snapped(_ ml: Int) -> Int {
        let clamped = SettingsLimits.clamp(ml, rangeML)
        let rounded = (clamped + stepML / 2) / stepML * stepML
        return SettingsLimits.clamp(rounded, rangeML)
    }

    private mutating func move(to requested: Int) -> CrownStep {
        amountML = SettingsLimits.clamp(requested, Self.rangeML)
        return CrownStep(amountML: amountML, hitEdge: !Self.rangeML.contains(requested))
    }
}

/// The result of turning the crown.
public struct CrownStep: Sendable, Hashable {
    public var amountML: Int
    /// The turn tried to go past 50 or 1000 ml and was stopped (play the end-stop haptic).
    public var hitEdge: Bool

    public init(amountML: Int, hitEdge: Bool) {
        self.amountML = amountML
        self.hitEdge = hitEdge
    }
}
