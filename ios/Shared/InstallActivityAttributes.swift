import ActivityKit
import Foundation

/// The install's Live Activity, shared by the app and the widget extension: how far it is,
/// and when it needs something from the user.
struct InstallActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Status: String, Codable, Hashable { case working, needsYou, done, failed }
        var status: Status
        /// The step, or what's needed. Written by the app, in its language.
        var text: String
        /// 0 to 1 over the whole install.
        var progress: Double
    }

    var appName: String
}
