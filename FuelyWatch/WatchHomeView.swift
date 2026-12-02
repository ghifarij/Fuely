import FuelyCore
import SwiftUI

/// The watch's one screen (DECISIONS AW2, AW7, AW9): the ring with the crown amount inside, one big
/// Log button (Undo for 5 s after logging). No scrolling; the ring shrinks to fit the text size.
/// Without Health access, an explanation replaces it.
struct WatchHomeView: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        Group {
            if let message = WatchCopy.accessMessage(model.access) {
                WatchAccessView(title: message.title, message: message.body)
            } else {
                WatchLogScreen()
            }
        }
        .fontDesign(.rounded)
        .background(Color.black.ignoresSafeArea())
    }
}

private struct WatchLogScreen: View {
    @Environment(WatchModel.self) private var model
    @FocusState private var crownFocused: Bool

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 8) {
            ring
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .focusable()
                .focused($crownFocused)
                .focusEffectDisabled()
                .digitalCrownRotation($model.crownValue, from: WatchModel.crownRange.lowerBound,
                                      through: WatchModel.crownRange.upperBound,
                                      by: Double(CrownAmount.stepML), sensitivity: .medium,
                                      isContinuous: false, isHapticFeedbackEnabled: false)
                .onChange(of: model.crownValue) { _, value in model.crownDidChange(to: value) }
            logButton
        }
        .onAppear { crownFocused = true }
        .alert(model.errorText ?? "", isPresented: Binding(get: { model.errorText != nil },
                                                           set: { if !$0 { model.dismissError() } })) {
            Button("OK", role: .cancel) {}
        }
    }

    private var ring: some View {
        ZStack {
            WatchRing(fraction: model.progress.fraction, lineWidth: 9)
                .accessibilityElement()
                .accessibilityLabel(WatchCopy.ringLabel)
                .accessibilityValue(model.progress.accessibilityValue)
            amount
                .padding(16)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private var amount: some View {
        VStack(spacing: 0) {
            // One Text, so "1000 ml" scales down as a whole instead of truncating the number on a
            // 40 mm watch or at large text sizes.
            Text("\(amountNumber) ml")
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .foregroundStyle(WatchColor.water)
                .minimumScaleFactor(0.3)
                .contentTransition(.numericText(value: Double(model.amount.amountML)))
                .animation(.snappy, value: model.amount.amountML)
            Text(model.progress.totalText)
                .font(.system(.caption2, design: .rounded, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(WatchColor.ink)
                .minimumScaleFactor(0.5)
                .accessibilityHidden(true)
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WatchCopy.amountLabel)
        .accessibilityValue(FuelyFormat.waterSpoken(model.amount.amountML))
        .accessibilityHint(WatchCopy.amountHint)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: model.adjustAmount(by: 1)
            case .decrement: model.adjustAmount(by: -1)
            @unknown default: break
            }
        }
    }

    private var amountNumber: Text {
        Text(verbatim: "\(model.amount.amountML)")
            .font(.system(.title, design: .rounded, weight: .bold))
            .monospacedDigit()
    }

    private var logButton: some View {
        let isLog = model.button == .log
        return Button(action: model.tapButton) {
            Label(isLog ? WatchCopy.logTitle : WatchCopy.undoTitle,
                  systemImage: isLog ? "drop.fill" : "arrow.uturn.backward")
                .font(.system(.headline, design: .rounded, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
        }
        .watchProminentButton(tint: isLog ? WatchColor.action : WatchColor.ocean)
        .disabled(!model.isButtonEnabled)
        .accessibilityLabel(WatchCopy.buttonLabel(model.button, amountML: model.buttonAmountML))
    }
}

/// Health is off or missing (AW7): logging is disabled and the screen says where to turn it on.
/// This screen may scroll at large text sizes.
private struct WatchAccessView: View {
    var title: String
    var message: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "drop.fill")
                    .font(.title2)
                    .foregroundStyle(WatchColor.water)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(.headline, design: .rounded, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(message)
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(WatchColor.ink)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Keeps the text off the display edge (it touched the edge on 40 mm and Ultra).
            .scenePadding(.horizontal)
        }
    }
}

private func previewModel(_ health: PreviewWatchHealth) -> WatchModel {
    let model = WatchModel(health: health, cache: WatchContextCache(defaults: nil))
    model.appDidOpen()
    return model
}

#Preview("Log") {
    WatchHomeView().environment(previewModel(PreviewWatchHealth()))
}

#Preview("Past the goal") {
    WatchHomeView().environment(previewModel(PreviewWatchHealth(loggedML: 3100)))
}

#Preview("Health denied") {
    WatchHomeView().environment(previewModel(PreviewWatchHealth(access: .denied)))
}
