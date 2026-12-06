import Foundation
import WidgetKit

/// The `kind` of every Fuely widget, shared by the widget definitions (FuelyWidgets) and the code
/// that reloads them. The strings identify the widgets the user has placed: changing one removes
/// that widget from the lock screen / Home Screen, so they never change.
public enum FuelyWidgetKind {
    /// Fuely Text (`accessoryInline`, G1): no picker.
    public static let text = "FuelyText"
    /// Fuely Line (`accessoryRectangular`, G2).
    public static let line = "FuelyLine"
    /// Fuely Rings (`accessoryRectangular`, G3).
    public static let rings = "FuelyRings"
    /// Fuely Circle (`accessoryCircular`, G4).
    public static let circle = "FuelyCircle"
    /// The Home Screen widget (small + medium, G5).
    public static let home = "FuelyHome"

    public static let all = [text, line, rings, circle, home]

    /// The widgets that show the amount picker (W6b). The Home Screen and the lock screen each have
    /// their own draft (`WaterDraft.Slot`): a picker tap (start, − / +, preset, ✕) changes only its
    /// side's picker, so only that side's kinds (`WaterDraft.Slot.kinds`) reload; logging changes the totals everywhere and reloads all of them.
    public static let picker = [line, rings, circle, home]
}

/// Which widgets to reload after a write.
public enum WidgetReload {
    /// Something every widget shows changed (water logged, settings, Health refresh).
    case all
    /// Only these widget kinds changed (e.g. one side's amount picker, `WaterDraft.Slot.kinds`).
    case kinds([String])

    public func perform() {
        switch self {
        case .all:
            WidgetCenter.shared.reloadAllTimelines()
        case .kinds(let kinds):
            for kind in kinds {
                WidgetCenter.shared.reloadTimelines(ofKind: kind)
            }
        }
    }
}
