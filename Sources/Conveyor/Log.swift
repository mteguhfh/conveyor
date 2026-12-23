import Foundation
import os

/// One logger for the whole app. Read it with:
///
///     log show --last 5m --predicate 'subsystem == "app.conveyor.mac"'
///
/// Nothing here leaves the machine; it only writes to the unified log.
enum Log {
    private static let engine = Logger(subsystem: "app.conveyor.mac", category: "engine")
    private static let input = Logger(subsystem: "app.conveyor.mac", category: "input")

    static func engine(_ message: String) {
        engine.notice("\(message, privacy: .public)")
    }

    static func input(_ message: String) {
        input.notice("\(message, privacy: .public)")
    }
}
