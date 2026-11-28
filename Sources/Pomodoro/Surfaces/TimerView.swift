import SwiftUI

enum TimerVariant {
    case full
    case compact
}

struct TimerView: View {
    @EnvironmentObject private var appModel: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var confirmingEnd = false
    var variant: TimerVariant = .full

    private var engine: TimerEngine { appModel.engine }
    private var palette: PhasePalette { PomodoroColors.palette(for: engine.phase) }

    var body: some View {
        Group {
            switch variant {
            case .full: fullBody
            case .compact: compactBody
            }
        }
        .background(palette.canvas)
    }

    private var isPaused: Bool { engine.runState == .paused }
    private var tint: Color { isPaused ? palette.accentSoft : palette.accent }
    private var digitInk: Color {
        isPaused || engine.phase == .idle ? palette.inkDim : palette.ink
    }

    private var fullBody: some View {
        VStack(spacing: 20) {
            Text(appModel.stateLabel)
                .pomodoroLabelStyle()
                .foregroundStyle(tint)
            ring(digitSize: 56, ringSize: 220, lineWidth: 14)
            sessionIdentity
            controls
        }
        .padding(24)
    }

    private var compactBody: some View {
        HStack(spacing: 12) {
            ring(digitSize: nil, ringSize: 44, lineWidth: 5)
            VStack(alignment: .leading, spacing: 2) {
                Text(appModel.stateLabel)
                    .pomodoroLabelStyle()
                    .foregroundStyle(tint)
                Text(timeString)
                    .font(PomodoroFont.timer(28))
                    .foregroundStyle(digitInk)
                    .lineLimit(1)
                    .fixedSize()
                titleText(.body)
            }
            Spacer(minLength: 0)
            primaryButton(compact: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func titleText(_ role: PomodoroTextRole) -> some View {
        Text(sessionTitle)
            .pomodoroText(role)
            .foregroundStyle(palette.ink)
            .lineLimit(1)
            .truncationMode(.tail)
            .help(sessionTitle)
    }

    private func ring(digitSize: CGFloat?, ringSize: CGFloat, lineWidth: CGFloat) -> some View {
        ZStack {
            Circle()
                .stroke(palette.line, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: appModel.progress)
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : PomodoroMotion.ringFill, value: appModel.progress)
            if let digitSize {
                Text(timeString)
                    .font(PomodoroFont.timer(digitSize))
                    .foregroundStyle(digitInk)
            }
        }
        .frame(width: ringSize, height: ringSize)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(appModel.stateLabel)
        .accessibilityValue("\(timeString) remaining")
    }

    private var sessionIdentity: some View {
        VStack(spacing: 8) {
            titleText(.headline)
            if let ticket = appModel.activeTicket {
                TicketBadge(ticket: ticket, palette: palette) {
                    appModel.openTicket(ticket)
                }
            }
        }
    }

    private var skipHint: String {
        engine.phase == .focus ? "Skips to the break. This block won't count." : "Skips the break."
    }

    private var controls: some View {
        HStack(spacing: 12) {
            secondaryButton(icon: "stop.fill", label: "End session") {
                confirmingEnd = true
            }
            primaryButton(compact: false)
            secondaryButton(icon: "forward.end.fill", label: "Skip phase", hint: skipHint, action: appModel.skip)
                .keyboardShortcut(.rightArrow, modifiers: [])
        }
        .confirmationDialog("End this session?", isPresented: $confirmingEnd) {
            Button("End session", role: .destructive, action: appModel.endSession)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Finished blocks stay in your history. The block in progress won't count.")
        }
    }

    private func secondaryButton(
        icon: String,
        label: String,
        hint: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        let idle = engine.runState == .idle
        return Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .bold))
                .frame(width: 46, height: 46)
                .foregroundStyle(palette.inkDim)
                .background(palette.surface, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(idle)
        .opacity(idle ? 0.4 : 1)
        .help(hint ?? label)
        .accessibilityLabel(label)
        .accessibilityHint(hint ?? "")
    }

    @ViewBuilder
    private func primaryButton(compact: Bool) -> some View {
        let label = appModel.primaryActionLabel
        let isReady = engine.runState == .ready
        Button(action: appModel.togglePauseResume) {
            if isReady && !compact {
                Text(label)
                    .pomodoroText(.title)
                    .foregroundStyle(palette.onAccent)
                    .padding(.horizontal, 24)
                    .frame(height: 46)
                    .background(tint, in: Capsule())
            } else {
                Image(systemName: primaryIcon)
                    .font(.system(size: compact ? 15 : 20, weight: .heavy))
                    .frame(width: compact ? 36 : 64, height: compact ? 36 : 64)
                    .foregroundStyle(palette.onAccent)
                    .background(tint, in: Circle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .keyboardShortcut(.space, modifiers: [])
    }

    private var primaryIcon: String {
        engine.runState == .running ? "pause.fill" : "play.fill"
    }

    private var sessionTitle: String {
        appModel.activeName.isEmpty ? "Focus session" : appModel.activeName
    }

    private var timeString: String {
        let seconds = max(0, engine.remainingSeconds)
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

struct TicketBadge: View {
    let ticket: TicketRef
    let palette: PhasePalette
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: ticket.kind == .github ? "chevron.left.forwardslash.chevron.right" : "ticket.fill")
                    .font(.system(size: 9, weight: .bold))
                Text(ticket.displayBadge)
                    .pomodoroText(.label)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .foregroundStyle(palette.onAccent)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(palette.accentSoft, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(ticket.deepLink == nil)
        .help(ticket.displayBadge)
        .accessibilityLabel("Ticket \(ticket.displayBadge)")
        .accessibilityHint(ticket.deepLink == nil ? "" : "Opens the ticket")
    }
}
