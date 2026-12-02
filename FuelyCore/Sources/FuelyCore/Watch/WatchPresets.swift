import Foundation

/// How the watch logs (DECISIONS AW2, AW3): six presets that log with one tap, and a Custom crown
/// editor that starts at the iPhone's default amount. All six presets always show, also when one
/// of them equals the default.
public struct WatchPresets: Sendable, Hashable {
    /// The preset buttons, in order (ml).
    public static let presetsML = [150, 200, 250, 300, 400, 500]

    /// Where the Custom editor starts: the iPhone's default widget amount (W6, fallback 250 ml),
    /// snapped to 50 ml and clamped to the crown's 50–1000 ml.
    public let customStartML: Int

    public init(context: WatchContext) {
        customStartML = CrownAmount(context: context).amountML
    }

    public var presetsML: [Int] { Self.presetsML }

    /// The crown editor's amount each time it opens.
    public var editorStart: CrownAmount { CrownAmount(defaultML: customStartML) }
}
