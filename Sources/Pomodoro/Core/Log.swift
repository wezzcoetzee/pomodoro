import OSLog

extension Logger {
    private static let subsystem = "com.wcoetzee.pomodoro.app"

    static let alerts = Logger(subsystem: subsystem, category: "alerts")
    static let history = Logger(subsystem: subsystem, category: "history")
    static let loginItem = Logger(subsystem: subsystem, category: "login-item")
}
