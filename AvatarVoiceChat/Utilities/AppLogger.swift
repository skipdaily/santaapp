import Foundation
import os

/// Centralized logging using Apple's unified logging system.
/// Usage: `AppLogger.audio.info("Session started")`
enum AppLogger {
    static let general  = Logger(subsystem: subsystem, category: "General")
    static let audio    = Logger(subsystem: subsystem, category: "Audio")
    static let webrtc   = Logger(subsystem: subsystem, category: "WebRTC")
    static let realtime = Logger(subsystem: subsystem, category: "Realtime")
    static let avatar   = Logger(subsystem: subsystem, category: "Avatar")

    private static let subsystem = Bundle.main.bundleIdentifier ?? "com.avatarvoicechat"
}
