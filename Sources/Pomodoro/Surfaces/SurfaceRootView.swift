import SwiftUI

struct SurfaceRootView: View {
    @EnvironmentObject private var appModel: AppModel
    var variant: TimerVariant = .full

    @State private var showingHistory: Bool

    init(variant: TimerVariant = .full, showHistory: Bool = false) {
        self.variant = variant
        _showingHistory = State(initialValue: showHistory)
    }

    private var palette: PhasePalette { PomodoroColors.palette(for: appModel.engine.phase) }

    var body: some View {
        switch variant {
        case .compact:
            TimerView(variant: .compact)
        case .full:
            fullSurface
        }
    }

    private var fullSurface: some View {
        let celebrating = appModel.celebration != nil
        return ZStack {
            currentPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.canvas)
                .overlay(alignment: .topTrailing) { toolbar }
                .accessibilityHidden(celebrating)
                .disabled(celebrating)
            if celebrating {
                CelebrationView()
            }
        }
    }

    @ViewBuilder
    private var currentPane: some View {
        if showingHistory {
            HistoryView()
        } else if appModel.showsSetup {
            SessionSetupView()
        } else {
            TimerView(variant: .full)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 0) {
            toolbarButton(icon: "gearshape.fill", label: "Settings", action: appModel.openSettings)
                .keyboardShortcut(",", modifiers: .command)
            toolbarButton(
                icon: showingHistory ? "xmark" : "clock.arrow.circlepath",
                label: showingHistory ? "Close history" : "Show history"
            ) {
                showingHistory.toggle()
            }
        }
        .padding(8)
    }

    private func toolbarButton(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(palette.inkDim)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}
