import SwiftUI

/// Today's water as a ring that can pass 100% like the Move ring (DECISIONS W3, AW2): the next
/// lap is drawn on top with a soft shadow at its end. Mirrors the iPhone's `ProgressRing`.
struct WatchRing: View {
    /// 0…∞; values above 1 draw extra laps.
    var fraction: Double
    var lineWidth: CGFloat

    private var clamped: Double { fraction.isFinite ? max(fraction, 0) : 0 }
    private var firstLap: Double { min(clamped, 1) }
    /// Progress of the current overflow lap (0 when ≤ 100%).
    private var overflow: Double {
        guard clamped > 1 else { return 0 }
        let rest = clamped.truncatingRemainder(dividingBy: 1)
        return rest == 0 ? 1 : rest
    }

    /// Runs from the start to the arc's head (aqua at the head). It stops short of a full turn so the
    /// round cap at the start, which reaches back past 0°, keeps the start color instead of the aqua
    /// seam a 0–360° gradient puts there.
    private var gradient: AngularGradient {
        AngularGradient(colors: [WatchColor.action, WatchColor.water], center: .center,
                        startAngle: .degrees(0), endAngle: .degrees(min(max(360 * firstLap, 30), 330)))
    }

    var body: some View {
        ZStack {
            Circle().stroke(WatchColor.track, lineWidth: lineWidth)
            arc(to: firstLap)
            if overflow > 0 {
                arc(to: overflow)
                    .shadow(color: .black.opacity(0.5), radius: lineWidth / 3)
            }
        }
        .padding(lineWidth / 2)
        .animation(.spring(duration: 0.6), value: clamped)
    }

    private func arc(to end: Double) -> some View {
        Circle()
            .trim(from: 0, to: end)
            .stroke(firstLap >= 1 ? AnyShapeStyle(WatchColor.water) : AnyShapeStyle(gradient),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            .rotationEffect(.degrees(-90))
    }
}

#Preview {
    HStack {
        WatchRing(fraction: 0.4, lineWidth: 10)
        WatchRing(fraction: 1.3, lineWidth: 10)
    }
    .padding()
    .background(.black)
}
