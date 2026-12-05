import FuelyCore
import SwiftUI

/// The watch's main screen (DECISIONS AW2, AW3, AW7, AW9), like Apple's Timers app: one scrolling
/// page with today's ring on top, a full-width Custom button (pushes the crown editor) and the six
/// presets in two columns, each logging at once. After a log, an "Undo" button shows in the bottom
/// toolbar for 3 s and the tapped preset shows a checkmark for ~1 s; the page doesn't scroll. It opens
/// scrolled to the top. Without Health access, an explanation replaces it.
struct WatchHomeView: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        Group {
            if let message = WatchCopy.accessMessage(model.access) {
                WatchAccessView(title: message.title, message: message.body)
            } else {
                WatchMainScreen()
            }
        }
        .fontDesign(.rounded)
        .background(Color.black.ignoresSafeArea())
    }
}

private struct WatchMainScreen: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
    private static let rowSpacing: CGFloat = 10
    /// Room kept under the ring on the first screen for the Custom button (it may reach into the
    /// bottom safe area, which leaves the ring bigger).
    @ScaledMetric(relativeTo: .headline) private var customReserve: CGFloat = 50
    /// The Custom button's measured height. The reserve never exceeds it plus the spacing: the
    /// scaled reserve grows with Dynamic Type faster than the button does, which shrank the ring and
    /// its text at accessibility sizes.
    @State private var customHeight: CGFloat = 50

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.path) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: Self.rowSpacing) {
                        ring
                            .id(WatchScrollTarget.top)
                        customButton
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { customHeight = $0 }
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(model.presets.presetsML, id: \.self) { ml in
                                presetButton(ml)
                            }
                        }
                        .id(WatchScrollTarget.presets)
                    }
                }
                .onChange(of: model.scrollRequest.id) { _, _ in
                    let target = model.scrollRequest.target
                    withAnimation { proxy.scrollTo(target, anchor: target == .top ? .top : .bottom) }
                }
            }
            .navigationTitle(WatchCopy.mainTitle)
            .containerBackground(Color.black, for: .navigation)
            .navigationDestination(for: WatchLogRoute.self) { _ in
                WatchCrownEditor()
            }
            .toolbar {
                if let undoML = model.undoAmountML {
                    ToolbarItem(placement: .bottomBar) {
                        Button(action: model.tapUndo) {
                            Text(WatchCopy.undoTitle)
                                .font(.system(.headline, design: .rounded, weight: .semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                        }
                        .accessibilityLabel(WatchCopy.undoLabel(undoML))
                    }
                }
            }
            .animation(reduceMotion ? nil : .snappy, value: model.undoAmountML)
        }
        .alert(model.errorText ?? "", isPresented: Binding(get: { model.errorText != nil },
                                                           set: { if !$0 { model.dismissError() } })) {
            Button("OK", role: .cancel) {}
        }
    }

    private var ring: some View {
        ZStack {
            WatchRing(fraction: model.progress.fraction, lineWidth: 10)
            centre
                .padding(18)
        }
        .aspectRatio(1, contentMode: .fit)
        // As big as fits while the Custom button still shows under it on the first screen.
        .containerRelativeFrame(.horizontal) { width, _ in width * 0.8 }
        .containerRelativeFrame(.vertical) { height, _ in max(height - min(customReserve, customHeight + Self.rowSpacing), 60) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WatchCopy.ringLabel)
        .accessibilityValue(model.progress.accessibilityValue)
    }

    /// "1.2 L" large, "of 2.4 L" below; both scale down to fit the ring instead of truncating.
    private var centre: some View {
        VStack(spacing: 0) {
            Text(model.progress.totalText)
                .font(.system(.title, design: .rounded, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(WatchColor.water)
                .minimumScaleFactor(0.25)
                .contentTransition(.numericText(value: Double(model.todayTotalML)))
                .animation(.snappy, value: model.todayTotalML)
            Text(model.progress.goalText)
                .font(.system(.footnote, design: .rounded, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(WatchColor.ink)
                .minimumScaleFactor(0.4)
        }
        .lineLimit(1)
        // The ring itself shrinks as the text below it grows, so its centre stops growing at
        // xxxLarge (and scales down to fit) instead of truncating "1.2 L".
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var customButton: some View {
        NavigationLink(value: WatchLogRoute.custom) {
            Label(WatchCopy.customTitle, systemImage: "digitalcrown.horizontal.arrow.clockwise")
                .font(.system(.headline, design: .rounded, weight: .semibold))
                .foregroundStyle(WatchColor.water)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
        }
        .watchTileButton(shape: .capsule)
        .disabled(!model.canLog)
        .accessibilityLabel(WatchCopy.customLabel)
    }

    /// A Timers-style tile: the number large, "ml" under it. Logs at once; then for ~1 s a checkmark
    /// takes the place of "ml" and an aqua outline shows (no layout shift; no fade with Reduce Motion).
    private func presetButton(_ ml: Int) -> some View {
        let flashed = model.flashedPresetML == ml
        return Button {
            model.logPreset(ml)
        } label: {
            VStack(spacing: 0) {
                Text(verbatim: "\(ml)")
                    .font(.system(.title2, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(WatchColor.water)
                ZStack {
                    Text(WatchCopy.unit)
                        .font(.system(.footnote, design: .rounded, weight: .medium))
                        .foregroundStyle(WatchColor.ink)
                        .opacity(flashed ? 0 : 1)
                    Image(systemName: "checkmark")
                        .font(.system(.footnote, design: .rounded, weight: .bold))
                        .foregroundStyle(WatchColor.water)
                        .opacity(flashed ? 1 : 0)
                        .accessibilityHidden(true)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, minHeight: 56)
        }
        .watchTileButton(shape: .roundedRectangle(radius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(WatchColor.water, lineWidth: 2)
                .opacity(flashed ? 1 : 0)
                .allowsHitTesting(false)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: flashed)
        .disabled(!model.canLog)
        .accessibilityLabel(WatchCopy.presetLabel(ml))
    }
}

/// The Custom crown editor (AW3), pushed from the main screen: a big amount set with the Digital
/// Crown in 50 ml steps (50–1000 ml, end-stop haptic, no wrap), starting at the iPhone's default
/// each time it opens. Log (at the bottom, like Timers' Start) logs and returns to the main screen
/// where it was scrolled; the system back button returns without logging.
private struct WatchCrownEditor: View {
    @Environment(WatchModel.self) private var model
    @FocusState private var crownFocused: Bool

    var body: some View {
        @Bindable var model = model
        let amountML = model.editorAmount.amountML
        VStack(spacing: 6) {
            amount(amountML)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .focusable()
                .focused($crownFocused)
                .focusEffectDisabled()
                // The crown turns the detent index (0…19 = 50…1000 ml), never written back while it
                // turns; the system plays the detent clicks and stops at the ends.
                .digitalCrownRotation(detent: $model.crownDetent,
                                      from: CrownAmount.detentRange.lowerBound,
                                      through: CrownAmount.detentRange.upperBound,
                                      by: 1, sensitivity: .medium,
                                      isContinuous: false, isHapticFeedbackEnabled: true)
                .onChange(of: model.crownDetent) { _, detent in model.crownDidChange(to: detent) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(WatchCopy.amountLabel)
                .accessibilityValue(FuelyFormat.waterSpoken(amountML))
                .accessibilityHint(WatchCopy.editorHint)
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: model.adjustAmount(by: 1)
                    case .decrement: model.adjustAmount(by: -1)
                    @unknown default: break
                    }
                }
            Button(action: model.logFromEditor) {
                Label(WatchCopy.logTitle, systemImage: "drop.fill")
                    .font(.system(.headline, design: .rounded, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
            }
            .watchProminentButton(tint: WatchColor.action)
            .disabled(!model.canLog)
            .accessibilityLabel(WatchCopy.editorLogLabel(amountML))
        }
        .navigationTitle(WatchCopy.editorTitle)
        .containerBackground(Color.black, for: .navigation)
        .onAppear {
            model.startEditing()
            crownFocused = true
        }
    }

    private func amount(_ ml: Int) -> some View {
        VStack(spacing: 0) {
            Text(verbatim: "\(ml)")
                .font(.system(size: 54, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(WatchColor.water)
                .contentTransition(.numericText(value: Double(ml)))
                .animation(.snappy, value: ml)
            Text(WatchCopy.unit)
                .font(.system(.headline, design: .rounded, weight: .semibold))
                .foregroundStyle(WatchColor.ink)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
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

#Preview("Main") {
    WatchHomeView().environment(previewModel(PreviewWatchHealth()))
}

#Preview("Custom editor") {
    let model = previewModel(PreviewWatchHealth(loggedML: 1200))
    model.path = [.custom]
    return WatchHomeView().environment(model)
}

#Preview("Past the goal") {
    WatchHomeView().environment(previewModel(PreviewWatchHealth(loggedML: 3100)))
}

#Preview("Health denied") {
    WatchHomeView().environment(previewModel(PreviewWatchHealth(access: .denied)))
}
