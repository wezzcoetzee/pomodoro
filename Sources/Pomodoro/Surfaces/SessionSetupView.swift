import SwiftUI

struct SessionSetupView: View {
    @EnvironmentObject private var appModel: AppModel

    @State private var name: String = ""
    @State private var ticketInput: String = ""
    @FocusState private var nameFocused: Bool

    private let palette = PomodoroColors.palette(for: .focus)

    private var parsedTicket: TicketRef? {
        TicketRefParser.parse(ticketInput, jiraSite: appModel.preferences.jiraSiteURL)
    }

    private var ticketInputIsInvalid: Bool {
        !ticketInput.trimmingCharacters(in: .whitespaces).isEmpty && parsedTicket == nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("New session")
                .pomodoroText(.headline)
                .foregroundStyle(palette.ink)

            field(label: "What are you focusing on?") {
                TextField("What are you focusing on?", text: $name, prompt: prompt("Name this block").fontWeight(.regular))
                    .textFieldStyle(.plain)
                    .pomodoroText(.title)
                    .foregroundStyle(palette.ink)
                    .focused($nameFocused)
                    .onSubmit(start)
            }

            field(label: "Ticket") {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Ticket", text: $ticketInput, prompt: prompt("Paste a Jira key or GitHub link"))
                        .textFieldStyle(.plain)
                        .pomodoroText(.body)
                        .foregroundStyle(palette.ink)
                        .onSubmit(start)
                    ticketFeedback
                }
            }

            presetSummary

            Button(action: start) {
                Text("Start focus")
                    .pomodoroText(.title)
                    .foregroundStyle(palette.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.defaultAction)

            if let alertCenter = appModel.alertCenter, appModel.preferences.alertPolicy.masterEnabled {
                NotificationsOffHint(alertCenter: alertCenter, palette: palette)
            }
        }
        .padding(24)
        .onAppear { nameFocused = true }
    }

    private func prompt(_ text: String) -> Text {
        Text(text).foregroundStyle(palette.inkDim)
    }

    @ViewBuilder
    private var ticketFeedback: some View {
        if let ticket = parsedTicket {
            TicketBadge(ticket: ticket, palette: palette) {}
                .allowsHitTesting(false)
        } else if ticketInputIsInvalid {
            Text("Not a recognized ticket. You can start without one.")
                .pomodoroText(.label)
                .foregroundStyle(palette.accentSoft)
        }
    }

    private var presetSummary: some View {
        let preset = appModel.engine.preset
        let summary = "\(preset.focusSeconds / 60) min focus · \(preset.shortBreakSeconds / 60) min break · long break every \(preset.blocksPerLongBreak)"
        return Button(action: appModel.openSettings) {
            Text(summary)
                .pomodoroText(.body)
                .foregroundStyle(palette.inkDim)
        }
        .buttonStyle(.plain)
        .help("Change the cycle in Settings")
    }

    private func field<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .pomodoroLabelStyle()
                .foregroundStyle(palette.inkDim)
            content()
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(ticketInputIsInvalid && label == "Ticket" ? palette.accentSoft : palette.line, lineWidth: 1)
                )
        }
    }

    private func start() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        appModel.startSession(name: trimmed, ticket: parsedTicket)
    }
}

private struct NotificationsOffHint: View {
    @ObservedObject var alertCenter: AlertCenter
    let palette: PhasePalette

    var body: some View {
        if alertCenter.authorizationDenied {
            HStack(spacing: 8) {
                Text("Notifications are off, so you won't hear when a block ends.")
                    .pomodoroText(.label)
                    .foregroundStyle(palette.inkDim)
                Button("Turn on", action: alertCenter.openSystemNotificationSettings)
                    .buttonStyle(.plain)
                    .pomodoroText(.label)
                    .foregroundStyle(palette.accent)
            }
        }
    }
}
