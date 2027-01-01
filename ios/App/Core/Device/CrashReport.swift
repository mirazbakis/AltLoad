import Foundation

/// A crash iOS wrote a report about.
struct CrashEntry: Identifiable, Hashable, Decodable {
    let file: String
    let process: String
    let date: String
    var id: String { file }

    var when: Date? {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd-HHmmss"
        return format.date(from: date)
    }

    static func all() async throws -> [CrashEntry] {
        let result = try await DeviceOps.run(["op": "list_crashes"])
        return try JSONDecoder().decode([CrashEntry].self, from: JSONSerialization.data(withJSONObject: result))
    }

    /// Copies the report off the iPhone's own folder, to read and share.
    func save() async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(file)
        try await DeviceOps.run(["op": "save_crash", "file": file, "path": url.path])
        return url
    }

    static func remove(_ entries: [CrashEntry]) async throws {
        try await DeviceOps.run(["op": "remove_crashes", "files": entries.map(\.file)])
    }
}

/// What a report says, and what that means. An .ips file is two JSON texts: a line about
/// the app, then the crash.
struct CrashReport {
    enum Cause: Equatable {
        case signature, missingLibrary(String), permission, tooSlow, memory, stoppedItself, badMemory, unknown
    }

    let app: String
    let bundleID: String
    let version: String
    let system: String
    let signal: String
    let cause: Cause

    init?(_ text: String) {
        guard let end = text.firstIndex(of: "\n"),
              let head = Self.object(text[..<end]), let body = Self.object(text[end...]) else { return nil }
        app = head["app_name"] as? String ?? body["procName"] as? String ?? ""
        bundleID = head["bundleID"] as? String ?? (body["bundleInfo"] as? [String: Any])?["CFBundleIdentifier"] as? String ?? ""
        version = head["app_version"] as? String ?? ""
        system = head["os_version"] as? String ?? ""
        let exception = body["exception"] as? [String: Any] ?? [:]
        let type = exception["type"] as? String ?? ""
        signal = [type, exception["signal"] as? String ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        cause = Self.cause(type, exception, body["termination"] as? [String: Any] ?? [:])
    }

    private static func object(_ text: Substring) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
    }

    private static func cause(_ type: String, _ exception: [String: Any], _ termination: [String: Any]) -> Cause {
        let space = (termination["namespace"] as? String ?? "").uppercased()
        let reasons = (termination["reasons"] as? [String] ?? []) + [termination["indicator"] as? String ?? "", termination["details"] as? String ?? ""]
        let said = reasons.joined(separator: "\n")
        switch space {
        case "CODESIGNING": return .signature
        case "DYLD":
            if said.contains("code signature") || said.contains("not valid for use in process") { return .signature }
            return .missingLibrary(said.firstMatch(of: /Library not loaded: (\S+)/).map { String($0.1.split(separator: "/").last ?? $0.1) } ?? "")
        case "TCC": return .permission
        case "FRONTBOARD", "SPRINGBOARD", "RUNNINGBOARD":
            if (termination["code"] as? Int) == 0x8BADF00D || said.lowercased().contains("8badf00d") || said.contains("watchdog") { return .tooSlow }
        default: break
        }
        switch type {
        case "EXC_RESOURCE": return .memory
        case "EXC_BAD_ACCESS": return .badMemory
        case "EXC_CRASH" where exception["signal"] as? String == "SIGABRT", "EXC_BREAKPOINT": return .stoppedItself
        default: return .unknown
        }
    }

    var title: String {
        switch cause {
        case .signature: String(localized: "Its signature wasn't accepted")
        case .missingLibrary: String(localized: "A part of the app is missing")
        case .permission: String(localized: "It asked for something without saying why")
        case .tooSlow: String(localized: "It took too long to answer")
        case .memory: String(localized: "It used too much")
        case .stoppedItself: String(localized: "The app stopped itself")
        case .badMemory: String(localized: "A bug in the app")
        case .unknown: String(localized: "iOS doesn't say why")
        }
    }

    var advice: String {
        switch cause {
        case .signature: String(localized: "Sign and install it again. If it needs JIT, open it with Tools › JIT.")
        case .missingLibrary(let name) where !name.isEmpty: String(localized: "\(name) couldn't be loaded. If you added tweaks or took parts out in Customize, undo that and install it again.")
        case .missingLibrary: String(localized: "If you added tweaks or took parts out in Customize, undo that and install it again.")
        case .permission: String(localized: "iOS closes an app that uses the camera, microphone or similar without a text about it. A tweak can cause this.")
        case .tooSlow: String(localized: "iOS closes an app that hangs while it opens or closes. Open it again. If it always happens, try another version.")
        case .memory: String(localized: "Close other apps and try again. For big apps and emulators, turn on Increased Memory Limit in Tools › Entitlements.")
        case .stoppedItself: String(localized: "It ran into something it couldn't go on with. Try it without tweaks, or another version. The report helps its developer.")
        case .badMemory: String(localized: "Try another version, or take out tweaks. The report helps its developer.")
        case .unknown: String(localized: "The report has the details for the app's developer.")
        }
    }
}
