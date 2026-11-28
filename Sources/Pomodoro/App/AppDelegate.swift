import AppKit
import Combine
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let preferences = Preferences()
    private let clock: () -> Date = Date.init
    lazy var engine = TimerEngine(preset: preferences.cyclePreset, clock: clock)
    lazy var model = AppModel(engine: engine, preferences: preferences, clock: clock)

    private var statusItemController: StatusItemController?
    private var surfaceController: SurfaceController?
    private var orbController: OrbController?
    private var alertCenter: AlertCenter?
    private var welcomeWindowController: WelcomeWindowController?
    private lazy var settingsWindowController = SettingsWindowController(model: model)
    private let bannerPresenter = ForegroundBannerPresenter()
    private var tickTimer: Timer?
    private var cancellables: Set<AnyCancellable> = []
    #if DEBUG
        private var screenshotMode: ScreenshotMode?
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
            if ScreenshotMode.isActive {
                let mode = ScreenshotMode(engine: engine)
                screenshotMode = mode
                mode.present()
                return
            }
        #endif
        let statusItemController = StatusItemController(engine: engine, preferences: preferences)
        let surfaceController = SurfaceController(model: model)

        surfaceController.attach(statusButton: statusItemController.button)
        statusItemController.onClick = { [weak surfaceController] in
            surfaceController?.toggle()
        }
        statusItemController.onEndSession = { [weak model] in model?.endSession() }
        statusItemController.onOpenSettings = { [weak model] in model?.openSettings() }

        self.statusItemController = statusItemController
        self.surfaceController = surfaceController

        let orbController = OrbController(model: model)
        orbController.onOpenTimer = { [weak surfaceController] in surfaceController?.reveal() }
        self.orbController = orbController

        model.onOpenSettings = { [weak self] in self?.settingsWindowController.present() }
        UNUserNotificationCenter.current().delegate = bannerPresenter
        let alertCenter = AlertCenter(preferences: preferences)
        model.alertCenter = alertCenter
        model.onAlert = { [weak alertCenter] kind in
            alertCenter?.fire(kind)
        }
        model.onPeonEvent = { [weak alertCenter] event in
            alertCenter?.firePeon(event)
        }
        self.alertCenter = alertCenter

        model.onRequestReplayOnboarding = { [weak self] in self?.presentOnboarding() }

        observePresetChanges()
        startTicking()

        if !preferences.hasCompletedOnboarding {
            presentOnboarding()
        }
    }

    private func presentOnboarding() {
        guard let alertCenter else { return }
        if let existing = welcomeWindowController {
            existing.present()
            return
        }
        let controller = WelcomeWindowController(
            preferences: preferences,
            alertCenter: alertCenter,
            onComplete: { [weak self] in self?.finishOnboarding() },
            onSkip: { [weak self] in self?.finishOnboarding() }
        )
        welcomeWindowController = controller
        controller.present()
    }

    private func finishOnboarding() {
        preferences.hasCompletedOnboarding = true
        welcomeWindowController?.dismiss()
        welcomeWindowController = nil
        surfaceController?.reveal()
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Only a normal launch builds the surfaces; screenshot mode never touches the real store.
        guard surfaceController != nil else { return }
        model.onPeonEvent = nil  // quitting isn't abandoning; no "what?" on the way out
        model.endSession()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        alertCenter?.refreshAuthorizationStatus()
        preferences.refreshLaunchAtLogin()
    }

    private func observePresetChanges() {
        preferences.$cyclePreset
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak engine] preset in engine?.updatePreset(preset) }
            .store(in: &cancellables)
    }

    private func startTicking() {
        let timer = Timer(timeInterval: 1, repeats: true) { [weak engine] _ in
            MainActor.assumeIsolated {
                engine?.tick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer
    }
}
