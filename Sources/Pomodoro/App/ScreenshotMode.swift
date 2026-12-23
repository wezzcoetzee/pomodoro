#if DEBUG
    import AppKit
    import SwiftUI

    /// Reports 2x so text rasterizes sharply whatever display is attached.
    private final class RetinaWindow: NSWindow {
        override var backingScaleFactor: CGFloat { 2 }
    }

    /// Drives the app into deterministic, presentable states for App Store
    /// screenshots. Activated by launching with `-uiScreenshots -uiScreen <name>`;
    /// uses an in-memory store seeded with demo data and presents the surface in a
    /// regular window so `screencapture` can find it (popovers sit at a window
    /// layer screenshot tooling cannot reach). Screens: focus, setup, break, ready,
    /// paused, history, history-empty, celebration, mini, settings, onboarding, orb.
    @MainActor
    final class ScreenshotMode {
        static var isActive: Bool {
            CommandLine.arguments.contains("-uiScreenshots")
        }

        private let model: AppModel
        private var window: NSWindow?

        /// Never the user's real defaults: captures must be deterministic and must
        /// not read or write the installed app's preferences.
        private static func isolatedPreferences() -> Preferences {
            let suite = "com.wcoetzee.pomodoro.screenshots"
            UserDefaults().removePersistentDomain(forName: suite)
            return Preferences(defaults: UserDefaults(suiteName: suite)!)
        }

        init(engine: TimerEngine) {
            let preferences = Self.isolatedPreferences()
            preferences.jiraSite = "yourteam.atlassian.net"  // ticket chips dim without a site to link to
            let store = Self.requestedScreen == "history-empty" ? try! SessionStore(inMemory: true) : Self.makeSeededStore()
            model = AppModel(engine: engine, store: store, preferences: preferences)
        }

        func present() {
            // `-uiAppearance light|dark` pins the system controls (Settings) regardless of the Mac's setting.
            switch Self.argumentValue("-uiAppearance") {
            case "light": NSApp.appearance = NSAppearance(named: .aqua)
            case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
            default: break
            }
            let screen = Self.requestedScreen
            configureState(for: screen)

            let root: AnyView
            let size: CGSize
            if screen == "onboarding" {
                root = AnyView(onboardingRoot)
                size = OnboardingView.windowSize
            } else if screen == "orb" {
                root = AnyView(orbSheet)
                size = Self.orbSheetSize
            } else if screen == "settings" {
                // A grouped Form scrolls, so it has no natural height; pick one that shows every section.
                size = CGSize(width: 420, height: 1400)
                root = AnyView(
                    SettingsView(preferences: model.preferences)
                        .environmentObject(model)
                        .frame(height: size.height)
                        .background(Color(nsColor: .windowBackgroundColor))
                )
            } else if screen == "mini" {
                root = AnyView(
                    SurfaceRootView(variant: .compact)
                        .environmentObject(model)
                        .frame(width: SurfaceMetrics.miniWidth, height: SurfaceMetrics.miniHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                )
                size = CGSize(width: SurfaceMetrics.miniWidth, height: SurfaceMetrics.miniHeight)
            } else {
                root = AnyView(
                    SurfaceRootView(variant: .full, showHistory: screen.hasPrefix("history"))
                        .environmentObject(model)
                        .frame(width: SurfaceMetrics.mainWidth, height: SurfaceMetrics.mainHeight)
                        .background(PomodoroColors.palette(for: model.engine.phase).canvas)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                )
                size = CGSize(width: SurfaceMetrics.mainWidth, height: SurfaceMetrics.mainHeight)
            }

            let window = RetinaWindow(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.contentViewController = NSHostingController(rootView: root)
            window.center()
            window.makeKeyAndOrderFront(nil)
            self.window = window
            NSApp.activate(ignoringOtherApps: true)

            if screen == "celebration" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [model] in
                    model.notifyFocusCompleted()
                }
            }

            if let out = Self.argumentValue("-uiScreenshotOut") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    self?.writeCapture(to: out)
                    NSApp.terminate(nil)
                }
            }
        }

        /// Renders the window's own content to PNG, so captures need no Screen
        /// Recording permission and never include other windows or the cursor.
        private func writeCapture(to path: String) {
            guard let view = window?.contentView,
                let rep = Self.retinaBitmap(size: view.bounds.size)
            else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            guard let data = rep.representation(using: .png, properties: [:]) else { return }
            let url = URL(fileURLWithPath: path)
            try? FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try? data.write(to: url)
        }

        private static func retinaBitmap(size: NSSize) -> NSBitmapImageRep? {
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: Int(size.width * 2),
                pixelsHigh: Int(size.height * 2),
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            )
            rep?.size = size
            return rep
        }

        private var onboardingRoot: some View {
            let steps: [String: OnboardingView.Step] = [
                "welcome": .welcome, "loop": .loop,
                "notifications": .notifications, "ready": .ready,
            ]
            let step = Self.argumentValue("-uiOnboardingStep").flatMap { steps[$0] } ?? .welcome
            return OnboardingView(
                preferences: model.preferences,
                alertCenter: AlertCenter(preferences: model.preferences),
                onComplete: {},
                onSkip: {},
                initialStep: step
            )
        }

        /// Every orb state on one sheet, each tile with its own engine so idle and
        /// running states can sit side by side.
        private static let orbSheetSize = CGSize(width: 720, height: 708)

        private var orbSheet: some View {
            let base = Date()
            let preferences = model.preferences
            let tiles: [(caption: String, minutesIdle: Double, hover: Bool, corner: OrbCorner, phase: TimerPhase?)] = [
                ("Quiet", 3, false, .bottomRight, nil),
                ("Quiet, hover", 3, true, .bottomRight, nil),
                ("Nudge, 20 min", 25, false, .bottomRight, nil),
                ("Urge, 45 min", 52, false, .bottomRight, nil),
                ("Urge, hover", 52, true, .bottomRight, nil),
                ("Urge, left corner", 52, false, .bottomLeft, nil),
                ("Focusing", 0, false, .bottomRight, .focus),
                ("Focusing, hover", 0, true, .bottomRight, .focus),
                ("Paused", 0, false, .bottomRight, .focus),
                ("Block done", 0, false, .bottomRight, .shortBreak),
                ("Break", 0, false, .bottomRight, .shortBreak),
            ]
            return VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(tiles.enumerated()), id: \.offset) { _, tile in
                    let engine = TimerEngine()
                    let tileModel = AppModel(engine: engine, store: Self.makeSeededStore(), preferences: preferences)
                    if let phase = tile.phase {
                        tileModel.startSession(name: "", ticket: nil)
                        engine.debugConfigure(
                            phase: phase,
                            remainingSeconds: phase == .focus ? 17 * 60 + 32 : 3 * 60 + 47,
                            runState: tile.caption == "Paused" ? .paused : .running
                        )
                    }
                    let state = OrbViewState(now: base.addingTimeInterval(tile.minutesIdle * 60), corner: tile.corner)
                    state.isHovering = tile.hover
                    state.isCelebrating = tile.caption == "Block done"
                    return HStack {
                        Text(tile.caption)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color(white: 0.85))
                            .frame(width: 180, alignment: .leading)
                        OrbView(state: state)
                            .environmentObject(tileModel)
                            .frame(maxWidth: .infinity, alignment: tile.corner.isLeading ? .leading : .trailing)
                    }
                    .frame(height: 60)
                }
            }
            .padding(24)
            .frame(width: Self.orbSheetSize.width, height: Self.orbSheetSize.height, alignment: .topLeading)
            .background(OKLCH(l: 0.30, c: 0.03, h: 255).color)
        }

        private static func argumentValue(_ flag: String) -> String? {
            let args = CommandLine.arguments
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }

        private static var requestedScreen: String {
            let args = CommandLine.arguments
            guard let flag = args.firstIndex(of: "-uiScreen"), flag + 1 < args.count else {
                return "focus"
            }
            return args[flag + 1]
        }

        private func configureState(for screen: String) {
            switch screen {
            case "setup", "history", "history-empty", "settings":
                break
            case "paused":
                model.startSession(name: "Fix flaky auth test", ticket: demoTicket("IV-1287"))
                model.engine.debugConfigure(phase: .focus, remainingSeconds: 9 * 60 + 12, runState: .paused, completedBlocksInCycle: 1)
            case "ready":
                // Auto-advance off: the break is loaded and waiting for the user to start it.
                model.startSession(name: "Fix flaky auth test", ticket: demoTicket("IV-1287"))
                model.engine.debugConfigure(phase: .shortBreak, remainingSeconds: 5 * 60, runState: .ready, completedBlocksInCycle: 1)
            case "mini":
                model.startSession(name: "Refactor the sync engine retry loop", ticket: demoTicket("IV-1244"))
                model.engine.debugConfigure(phase: .focus, remainingSeconds: 12 * 60 + 5, completedBlocksInCycle: 2)
            case "break":
                model.startSession(name: "Fix flaky auth test", ticket: demoTicket("IV-1287"))
                model.engine.debugConfigure(phase: .shortBreak, remainingSeconds: 3 * 60 + 47, completedBlocksInCycle: 2)
            case "celebration":
                model.startSession(name: "Ship sync engine fix", ticket: demoTicket("IV-1287"))
            // The overlay auto-dismisses after 1.4s, so it is triggered from
            // present() shortly before the capture fires rather than here.
            default:
                model.startSession(name: "Fix flaky auth test", ticket: demoTicket("IV-1287"))
                model.engine.debugConfigure(phase: .focus, remainingSeconds: 17 * 60 + 32, completedBlocksInCycle: 1)
            }
        }

        private func demoTicket(_ key: String) -> TicketRef? {
            TicketRefParser.parse(key, jiraSite: model.preferences.jiraSiteURL)
        }

        private static func makeSeededStore() -> SessionStore {
            let store = try! SessionStore(inMemory: true)
            let calendar = Calendar.current
            let today = calendar.startOfDay(for: Date())

            let days: [(offset: Int, sessions: [(name: String, ticket: String, blocks: Int)])] = [
                (0, [("Fix flaky auth test", "IV-1287", 2)]),
                (1, [("Refactor sync engine", "IV-1244", 4), ("Review release notes", "", 1)]),
                (2, [("Design review prep", "IV-1198", 3), ("Bug triage", "", 2)]),
                (3, [("Refactor sync engine", "IV-1244", 3)]),
                (4, [("Spike: widget support", "IV-1150", 2), ("Inbox zero", "", 1)]),
                (5, [("Write architecture doc", "", 4)]),
                (7, [("Onboarding flow polish", "IV-1102", 3)]),
                (8, [("Fix crash on resume", "IV-1096", 2)]),
            ]

            for day in days {
                guard let dayStart = calendar.date(byAdding: .day, value: -day.offset, to: today) else { continue }
                var blockStart = dayStart.addingTimeInterval(9 * 3600)
                for spec in day.sessions {
                    let ticket = TicketRefParser.parse(spec.ticket)
                    let session = store.beginSession(
                        name: spec.name,
                        ticketRaw: ticket?.raw ?? "",
                        ticketKind: ticket?.kind ?? .none,
                        plannedSeconds: 25 * 60,
                        startedAt: blockStart
                    )
                    for _ in 0..<spec.blocks {
                        let blockEnd = blockStart.addingTimeInterval(25 * 60)
                        store.recordBlock(
                            phase: .focus,
                            startedAt: blockStart,
                            endedAt: blockEnd,
                            wasCompleted: true,
                            in: session
                        )
                        blockStart = blockEnd.addingTimeInterval(5 * 60)
                    }
                    store.endSession(session, outcome: .completed, endedAt: blockStart)
                    blockStart = blockStart.addingTimeInterval(30 * 60)
                }
            }
            return store
        }
    }
#endif
