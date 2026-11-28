import XCTest

@testable import Pomodoro

/// Stands in for `SMAppService` so tests never register the test host as a real login item.
private final class FakeLoginItemRegistrar: LoginItemRegistering {
    var isEnabled = false
    var failsToRegister = false

    func register() throws {
        if failsToRegister { throw CocoaError(.featureUnsupported) }
        isEnabled = true
    }

    func unregister() throws {
        isEnabled = false
    }
}

@MainActor
final class PreferencesTests: XCTestCase {
    private let registrar = FakeLoginItemRegistrar()

    private func makeSuite() -> UserDefaults {
        let suiteName = "PreferencesTests.\(UUID().uuidString)"
        return UserDefaults(suiteName: suiteName)!
    }

    private func makePreferences(_ defaults: UserDefaults) -> Preferences {
        Preferences(defaults: defaults, loginItemRegistrar: registrar)
    }

    func testDefaultsMatchDocumentedValues() {
        let preferences = makePreferences(makeSuite())

        XCTAssertEqual(preferences.surfaceMode, .popover)
        XCTAssertTrue(preferences.showCountdownInMenuBar)
        XCTAssertEqual(preferences.alertPolicy, .standard)
        XCTAssertFalse(preferences.launchAtLogin)
    }

    func testFullRoundTripThroughSharedSuite() {
        let defaults = makeSuite()
        let original = makePreferences(defaults)

        original.surfaceMode = .pinnedPanel
        original.showCountdownInMenuBar = false
        original.alertPolicy.masterEnabled = false
        original.alertPolicy.setBannerEnabled(false, for: .focusEnded)
        original.alertPolicy.setBannerEnabled(false, for: .breakEnded)
        original.alertPolicy.setBannerEnabled(false, for: .cycleComplete)
        original.alertPolicy.setSoundEnabled(false, for: .focusEnded)
        original.alertPolicy.setSoundEnabled(false, for: .breakEnded)
        original.alertPolicy.setSoundEnabled(false, for: .cycleComplete)
        original.launchAtLogin = true
        original.jiraSite = "team.atlassian.net"

        let restored = makePreferences(defaults)

        XCTAssertEqual(restored.surfaceMode, .pinnedPanel)
        XCTAssertFalse(restored.showCountdownInMenuBar)
        XCTAssertFalse(restored.alertPolicy.masterEnabled)
        XCTAssertFalse(restored.alertPolicy.rule(for: .focusEnded).bannerEnabled)
        XCTAssertFalse(restored.alertPolicy.rule(for: .breakEnded).bannerEnabled)
        XCTAssertFalse(restored.alertPolicy.rule(for: .cycleComplete).bannerEnabled)
        XCTAssertFalse(restored.alertPolicy.rule(for: .focusEnded).soundEnabled)
        XCTAssertFalse(restored.alertPolicy.rule(for: .breakEnded).soundEnabled)
        XCTAssertFalse(restored.alertPolicy.rule(for: .cycleComplete).soundEnabled)
        XCTAssertTrue(restored.launchAtLogin)
        XCTAssertEqual(restored.jiraSiteURL, URL(string: "https://team.atlassian.net"))
    }

    func testLaunchAtLoginFollowsTheSystemNotTheLastToggle() {
        let defaults = makeSuite()
        makePreferences(defaults).launchAtLogin = true

        registrar.isEnabled = false  // turned off in System Settings

        XCTAssertFalse(makePreferences(defaults).launchAtLogin)
    }

    func testRefreshPicksUpALoginItemTurnedOffWhileRunning() {
        let preferences = makePreferences(makeSuite())
        preferences.launchAtLogin = true

        registrar.isEnabled = false
        preferences.refreshLaunchAtLogin()

        XCTAssertFalse(preferences.launchAtLogin)
    }

    func testLaunchAtLoginSnapsBackWhenRegistrationFails() {
        registrar.failsToRegister = true
        let preferences = makePreferences(makeSuite())

        preferences.launchAtLogin = true

        XCTAssertFalse(preferences.launchAtLogin)
    }

    func testPartialUpdateRoundTripsIndependently() {
        let defaults = makeSuite()
        let original = Preferences(defaults: defaults)

        original.alertPolicy.setSoundEnabled(false, for: .focusEnded)

        let restored = Preferences(defaults: defaults)

        XCTAssertFalse(restored.alertPolicy.rule(for: .focusEnded).soundEnabled)
        XCTAssertTrue(restored.alertPolicy.rule(for: .breakEnded).soundEnabled)
        XCTAssertTrue(restored.alertPolicy.masterEnabled)
    }

    func testSeparateSuitesDoNotLeakState() {
        let preferencesA = Preferences(defaults: makeSuite())
        let preferencesB = Preferences(defaults: makeSuite())

        preferencesA.alertPolicy.masterEnabled = false

        XCTAssertFalse(preferencesA.alertPolicy.masterEnabled)
        XCTAssertTrue(preferencesB.alertPolicy.masterEnabled)
    }

    func testLegacyBooleanKeysMigrateIntoAlertPolicy() {
        let defaults = makeSuite()
        defaults.set(false, forKey: "focusEndSoundEnabled")
        defaults.set(true, forKey: "breakEndSoundEnabled")
        defaults.set(true, forKey: "cycleCompleteSoundEnabled")
        defaults.set(false, forKey: "notificationsEnabled")
        defaults.set(true, forKey: "focusEndedBannerEnabled")
        defaults.set(false, forKey: "breakEndedBannerEnabled")
        defaults.set(true, forKey: "cycleCompleteBannerEnabled")

        let migrated = Preferences(defaults: defaults)

        XCTAssertFalse(migrated.alertPolicy.masterEnabled)
        XCTAssertFalse(migrated.alertPolicy.rule(for: .focusEnded).soundEnabled)
        XCTAssertTrue(migrated.alertPolicy.rule(for: .breakEnded).soundEnabled)
        XCTAssertTrue(migrated.alertPolicy.rule(for: .cycleComplete).soundEnabled)
        XCTAssertTrue(migrated.alertPolicy.rule(for: .focusEnded).bannerEnabled)
        XCTAssertFalse(migrated.alertPolicy.rule(for: .breakEnded).bannerEnabled)
        XCTAssertTrue(migrated.alertPolicy.rule(for: .cycleComplete).bannerEnabled)
    }

    func testAlertPolicyTakesPrecedenceOverLegacyKeysOnceMigrated() {
        let defaults = makeSuite()
        defaults.set(false, forKey: "notificationsEnabled")
        let migrated = Preferences(defaults: defaults)
        XCTAssertFalse(migrated.alertPolicy.masterEnabled)

        migrated.alertPolicy.masterEnabled = true
        let restored = Preferences(defaults: defaults)

        XCTAssertTrue(restored.alertPolicy.masterEnabled)
    }
}
