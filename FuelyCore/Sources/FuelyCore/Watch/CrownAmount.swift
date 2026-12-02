import Foundation

/// The amount picked with the Digital Crown in the watch's Custom editor (DECISIONS AW3): 50 ml steps from
/// 50 to 1000 ml (the widget picker range, W5b). It stops at the ends and never wraps.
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

    /// Sets the amount from a continuous crown value (e.g. a `digitalCrownRotation` binding):
    /// snapped to the nearest 50 ml, clamped, with `hitEdge` when the value was outside the range.
    /// A non-finite value changes nothing.
    @discardableResult
    public mutating func set(crownValue: Double) -> CrownStep {
        guard crownValue.isFinite else { return CrownStep(amountML: amountML, hitEdge: false) }
        let bounded = min(max(crownValue, -1_000_000), 1_000_000)
        let step = Double(Self.stepML)
        let requested = Int((bounded / step).rounded(.toNearestOrAwayFromZero) * step)
        return move(to: requested)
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
