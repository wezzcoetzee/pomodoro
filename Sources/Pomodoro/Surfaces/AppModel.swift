import Combine
import OSLog
import SwiftUI

struct CelebrationMoment: Equatable {
    let streak: Int
    let blocksToday: Int
    /// The block that just finished closed out a full cycle (the long break is next).
    var completedCycle: Bool = false
}

/// View-facing composition of the engine, store, and preferences.
///
/// Surfaces observe this single object from the environment rather than reaching
/// into three separate dependencies. It owns transient UI state (the active
/// session's name and ticket, the pending celebration) while delegating timing
/// to `engine` and persistence to `store`.
@MainActor
final class AppModel: ObservableObject {
    let engine: TimerEngine
    let store: SessionStore
    let preferences: Preferences

    @Published private(set) var activeName: String = ""
    @Published private(set) var activeTicket: TicketRef?
    @Published private(set) var celebration: CelebrationMoment?
    /// When the engine last stopped running a phase; nil while one runs or is paused.
    /// Drives the floating orb's idle escalation.
    @Published private(set) var awaitingStartSince: Date?

    var onAlert: ((AlertKind) -> Void)?
    var onPeonEvent: ((PeonEvent) -> Void)?
    var onRequestReplayOnboarding: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var alertCenter: AlertCenter?

    private var activeSession: FocusSession?
    /// When the current focus block began running. Set on the transition into
    /// `.running` from idle or ready, so time spent waiting to press start (or
    /// on the break before it) is never attributed to the block.
    private var blockStartedAt: Date
    private var celebrationDismissal: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []
    private let clock: () -> Date

    init(engine: TimerEngine, store: SessionStore? = nil, preferences: Preferences, clock: @escaping () -> Date = Date.init) {
        self.engine = engine
        self.store = store ?? AppModel.makeStore(clock: clock)
        self.preferences = preferences
        self.clock = clock
        self.blockStartedAt = clock()
        self.awaitingStartSince = clock()

        engine.objectWillChange
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &cancellables)

        self.store.objectWillChange
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &cancellables)

        engine.$runState
            .removeDuplicates()
            .sink { [weak self] state in self?.trackAwaitingStart(state) }
            .store(in: &cancellables)

        engine.onPhaseFinished = { [weak self] outcome in
            self?.handlePhaseFinished(outcome)
        }
    }

    private static func makeStore(clock: @escaping () -> Date) -> SessionStore {
        do {
            return try SessionStore(clock: clock)
        } catch {
            Logger.history.fault("History store failed to open; sessions this run will not be saved: \(String(describing: error), privacy: .public)")
            return try! SessionStore(inMemory: true, clock: clock)
        }
    }

    var phaseTotalSeconds: Int {
        engine.phase == .idle ? engine.preset.focusSeconds : engine.phaseDurationSeconds
    }

    var progress: Double {
        let total = phaseTotalSeconds
        guard total > 0 else { return 0 }
        let elapsed = Double(total - engine.remainingSeconds)
        return min(max(elapsed / Double(total), 0), 1)
    }

    var phaseLabel: String {
        switch engine.phase {
        case .idle: return "Ready"
        case .focus: return "Focus"
        case .shortBreak: return "Short break"
        case .longBreak: return "Long break"
        }
    }

    /// What the timer is doing right now, for headers and VoiceOver: the phase
    /// while it runs, "Paused" when held, "<phase> ready" when waiting to start.
    var stateLabel: String {
        switch engine.runState {
        case .idle, .running: return phaseLabel
        case .paused: return "Paused"
        case .ready: return "\(phaseLabel) ready"
        }
    }

    /// The primary button's verb, so it never says "Resume" for something that never started.
    var primaryActionLabel: String {
        switch engine.runState {
        case .running: return "Pause"
        case .paused: return "Resume"
        case .idle: return "Start focus"
        case .ready: return engine.phase == .focus ? "Start focus" : "Start break"
        }
    }

    var blocksToday: Int {
        store.dailyCounts(lastNDays: 1).last?.count ?? 0
    }

    var showsSetup: Bool {
        engine.runState == .idle
    }

    func startSession(name: String, ticket: TicketRef?) {
        alertCenter?.requestAuthorizationIfNeeded()
        activeName = name
        activeTicket = ticket
        blockStartedAt = clock()
        activeSession = store.beginSession(
            name: name,
            ticketRaw: ticket?.raw ?? "",
            ticketKind: ticket?.kind ?? .none,
            plannedSeconds: engine.preset.focusSeconds
        )
        engine.start()
        onPeonEvent?(.sessionStarted)
    }

    /// One-click start used by the floating orb: begins an unnamed focus block
    /// from idle, or starts the phase waiting when auto-advance is off.
    func quickStart() {
        switch engine.runState {
        case .idle: startSession(name: "", ticket: nil)
        case .ready: engine.start()
        case .running, .paused: break
        }
    }

    /// Restarts the idle clock, e.g. after the Mac wakes, so time asleep never
    /// counts as time spent avoiding a block.
    func resetAwaitingStart() {
        guard awaitingStartSince != nil else { return }
        awaitingStartSince = clock()
    }

    private func trackAwaitingStart(_ state: TimerRunState) {
        switch state {
        case .idle, .ready:
            if awaitingStartSince == nil { awaitingStartSince = clock() }
        case .running, .paused:
            // Non-nil only while idle or ready, so resuming from pause keeps the original start.
            if state == .running, awaitingStartSince != nil { blockStartedAt = clock() }
            awaitingStartSince = nil
        }
    }

    private func handlePhaseFinished(_ outcome: PhaseOutcome) {
        let now = outcome.finishedAt
        let phase = outcome.finishedPhase
        let completed = outcome.completed
        // Skip is the user moving on deliberately: the block is logged as not
        // completed, nothing celebrates or alerts, and the session carries on.
        let skipped = outcome.skipped

        if phase == .focus, let session = activeSession {
            store.recordBlock(
                phase: .focus,
                startedAt: blockStartedAt,
                endedAt: now,
                wasCompleted: completed,
                in: session
            )
        }
        blockStartedAt = now

        if completed, let alert = Self.alertKind(for: outcome) {
            onAlert?(alert)
        }

        if phase == .focus && completed {
            notifyFocusCompleted(completedCycle: outcome.didCompleteCycle)
        }

        if !completed && !skipped {
            let kept = (activeSession?.completedBlocks ?? 0) > 0
            endActiveSession(outcome: kept ? .completed : .abandoned, at: now)
            onPeonEvent?(.abandoned)
        }
    }

    private func endActiveSession(outcome: SessionOutcome, at moment: Date) {
        if let session = activeSession {
            store.endSession(session, outcome: outcome, endedAt: moment)
        }
        activeSession = nil
        activeName = ""
        activeTicket = nil
    }

    static func alertKind(for outcome: PhaseOutcome) -> AlertKind? {
        switch outcome.finishedPhase {
        case .focus:
            return outcome.didCompleteCycle ? .cycleComplete : .focusEnded
        case .shortBreak, .longBreak:
            return .breakEnded
        case .idle:
            return nil
        }
    }

    /// Ends the session now and returns to the New session form. Finished blocks
    /// stay in history; the block in progress is logged as not completed.
    func endSession() {
        engine.abandon()
    }

    func togglePauseResume() {
        switch engine.runState {
        case .idle:
            quickStart()
        case .ready:
            engine.start()
        case .running:
            engine.pause()
            onPeonEvent?(.paused)
        case .paused:
            engine.resume()
        }
    }

    func skip() {
        engine.skip()
    }

    func notifyFocusCompleted(completedCycle: Bool = false) {
        celebration = CelebrationMoment(
            streak: store.currentStreak(),
            blocksToday: blocksToday,
            completedCycle: completedCycle
        )
        // Cleared here, not by the overlay: surfaces without the overlay (the mini
        // card, a closed popover) would otherwise leave a stale moment for later.
        celebrationDismissal?.cancel()
        celebrationDismissal = Task { [weak self] in
            try? await Task.sleep(for: Self.celebrationDuration)
            guard !Task.isCancelled else { return }
            self?.celebration = nil
        }
    }

    func dismissCelebration() {
        celebrationDismissal?.cancel()
        celebration = nil
    }

    /// Long enough to read; much longer under VoiceOver so the announcement finishes.
    private static var celebrationDuration: Duration {
        let workspace = NSWorkspace.shared
        if workspace.isVoiceOverEnabled { return .seconds(6) }
        return workspace.accessibilityDisplayShouldReduceMotion ? .seconds(2) : .milliseconds(1400)
    }

    /// Brings up Settings through the AppKit-owned window (see SettingsWindowController);
    /// `showSettingsWindow:` is a silent no-op on macOS 14+.
    func openSettings() {
        onOpenSettings?()
    }

    func openTicket(_ ticket: TicketRef) {
        guard let url = ticket.deepLink else { return }
        NSWorkspace.shared.open(url)
    }
}
