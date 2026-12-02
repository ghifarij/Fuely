import SwiftUI

/// Fuely's brand on the watch (DECISIONS D1, AW9): deep ocean blue + aqua on a full-black
/// background, SF Pro Rounded. The watch is always dark, so the asset colors are the iPhone app's
/// dark-mode values (`Fuely/Assets.xcassets`).
enum WatchColor {
    /// Water (aqua): the ring and the amount.
    static let water = Color(.fuelyAqua)
    /// Deep ocean blue: the Undo button.
    static let ocean = Color(.fuelyOcean)
    /// Light ocean ink for secondary text on black.
    static let ink = Color(.fuelyOceanLight)
    /// The Log button and the ring's start (aqua, dark enough for white text).
    static let action = Color(.fuelyAction)
    /// Ring track.
    static let track = Color(.fuelyAqua).opacity(0.18)
}

extension View {
    /// The big Log / Undo button: Liquid Glass on watchOS 26+, a filled button before (AW9).
    @ViewBuilder
    func watchProminentButton(tint: Color) -> some View {
        if #available(watchOS 26, *) {
            buttonStyle(.glassProminent).tint(tint)
        } else {
            buttonStyle(.borderedProminent).tint(tint)
        }
    }
}
