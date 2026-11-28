import ServiceManagement

protocol LoginItemRegistering {
    /// Whether the app is registered to open at login, counting a registration
    /// still waiting for approval in System Settings. The user can change this
    /// there, so it is read live rather than remembered.
    var isEnabled: Bool { get }
    func register() throws
    func unregister() throws
}

struct SMAppServiceLoginItemRegistrar: LoginItemRegistering {
    var isEnabled: Bool {
        switch SMAppService.mainApp.status {
        case .enabled, .requiresApproval: return true
        case .notRegistered, .notFound: return false
        @unknown default: return false
        }
    }

    func register() throws {
        try SMAppService.mainApp.register()
    }

    func unregister() throws {
        try SMAppService.mainApp.unregister()
    }
}
