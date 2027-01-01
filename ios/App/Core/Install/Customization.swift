import AltLoadFFI
import UIKit

/// A value from a property list, so any key of an Info.plist can be kept and edited.
enum PlistValue: Codable, Equatable {
    case bool(Bool)
    case int(Int)
    case real(Double)
    case string(String)
    case date(Date)
    case data(Data)
    case array([PlistValue])
    case dictionary([String: PlistValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Int.self) { self = .int(v) }
        else if let v = try? c.decode(Double.self) { self = .real(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode(Date.self) { self = .date(v) }
        else if let v = try? c.decode(Data.self) { self = .data(v) }
        else if let v = try? c.decode([PlistValue].self) { self = .array(v) }
        else { self = .dictionary(try c.decode([String: PlistValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .bool(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .real(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .date(let v): try c.encode(v)
        case .data(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .dictionary(let v): try c.encode(v)
        }
    }

    /// One line for a list.
    var summary: String {
        switch self {
        case .bool(let v): v ? String(localized: "Yes") : String(localized: "No")
        case .int(let v): String(v)
        case .real(let v): String(v)
        case .string(let v): v
        case .date(let v): v.formatted()
        case .data(let v): String(localized: "\(v.count) bytes")
        case .array(let v): String(localized: "List of \(v.count)")
        case .dictionary(let v): String(localized: "Group of \(v.count)")
        }
    }

    /// The value as property list XML, without the header and the outer tag.
    var xml: String {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .xml
        guard let data = try? encoder.encode(["v": self]), let text = String(data: data, encoding: .utf8),
              let start = text.range(of: "<key>v</key>"), let end = text.range(of: "</dict>", options: .backwards) else { return "" }
        return text[start.upperBound..<end.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    init?(xml: String) {
        let text = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict><key>v</key>\(xml)</dict></plist>"
        guard let value = try? PropertyListDecoder().decode([String: PlistValue].self, from: Data(text.utf8))["v"] else { return nil }
        self = value
    }
}

/// What to change about an app when it's signed. The core reads the same keys
/// (core/src/install/customize.rs). Empty or false leaves the app as it is.
struct CustomOptions: Codable, Equatable {
    var name = ""
    var bundleId = ""
    var version = ""
    var build = ""
    var minimumOs = ""
    var appearance = ""
    var liquidGlass = ""
    var fileSharing = false
    var documentBrowser = false
    var proMotion = false
    var gameMode = false
    var fullScreen = false
    var removeUrlSchemes = false
    var addUrlSchemes: [String] = []
    var removeDeviceLimits = false
    var removeWatch = false
    var hideProfile = false
    var tweaks: [String] = []
    var useRpath = false
    var inRoot = false
    var required = false
    var intoExtensions = false
    var replaceSubstrate = false
    var dropLibraries: [String] = []
    var removeFiles: [String] = []
    var infoSet: [String: PlistValue] = [:]
    var infoRemove: [String] = []
    var entitlementsSet: [String: PlistValue] = [:]
    var entitlementsRemove: [String] = []
    /// There's an icon in the icon folder.
    var hasIcon = false
    /// New with every change, to tell whether an installed app has the latest ones.
    var revision = ""

    var isEmpty: Bool {
        var copy = self
        copy.revision = ""
        return copy == CustomOptions()
    }
}

/// A custom IPA's changes on disk: a folder named after the IPA, so refreshes use them too.
enum Customization {
    private static let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Customizations", isDirectory: true)

    static func folder(for ipa: URL) -> URL { root.appendingPathComponent(ipa.lastPathComponent, isDirectory: true) }
    /// The changes the installed app was signed with.
    static func installedFolder(for ipa: URL) -> URL { root.appendingPathComponent(ipa.lastPathComponent + ".installed", isDirectory: true) }
    static func tweaksFolder(for ipa: URL) -> URL { folder(for: ipa).appendingPathComponent("tweaks", isDirectory: true) }
    private static func iconFolder(for ipa: URL) -> URL { folder(for: ipa).appendingPathComponent("icon", isDirectory: true) }

    /// Where a store's changes are kept. Its IPA has another name with every version, and the
    /// changes go on from one to the next. Not for AltLoad itself.
    static func key(for store: StoreApp) -> URL? {
        store == .altload ? nil : StoreCatalog.cacheDirectory.appendingPathComponent("Store-\(store.rawValue)")
    }

    static var ellekitPath: String { Bundle.main.path(forResource: "ellekit", ofType: "deb") ?? "" }

    static func load(for ipa: URL) -> CustomOptions { load(from: folder(for: ipa)) }

    static func load(from folder: URL) -> CustomOptions {
        // Saved keys go over the defaults, so options added later don't lose older ones.
        guard let saved = try? Data(contentsOf: folder.appendingPathComponent("options.plist")),
              let keys = try? PropertyListDecoder().decode([String: PlistValue].self, from: saved),
              let defaults = try? PropertyListEncoder().encode(CustomOptions()),
              let all = try? PropertyListDecoder().decode([String: PlistValue].self, from: defaults),
              let merged = try? PropertyListEncoder().encode(all.merging(keys) { $1 }),
              let options = try? PropertyListDecoder().decode(CustomOptions.self, from: merged) else { return CustomOptions() }
        return options
    }

    /// Saves the changes. With nothing changed, the folder goes.
    static func save(_ options: CustomOptions, icon: UIImage?, for ipa: URL) throws {
        let files = FileManager.default
        let folder = folder(for: ipa)
        guard !options.isEmpty else {
            try? files.removeItem(at: folder)
            return
        }
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        if !options.hasIcon || icon != nil { try? files.removeItem(at: iconFolder(for: ipa)) }
        if options.hasIcon, let icon { try write(icon, to: iconFolder(for: ipa)) }
        for file in (try? files.contentsOfDirectory(atPath: tweaksFolder(for: ipa).path)) ?? [] where !options.tweaks.contains(file) {
            try? files.removeItem(at: tweaksFolder(for: ipa).appendingPathComponent(file))
        }
        var options = options
        options.revision = UUID().uuidString
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(options).write(to: folder.appendingPathComponent("options.plist"), options: .atomic)
    }

    static func savedIcon(for ipa: URL) -> UIImage? {
        UIImage(contentsOfFile: iconFolder(for: ipa).appendingPathComponent("AltLoadIcon60x60@3x.png").path)
    }

    private static func write(_ image: UIImage, to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, side) in [("60x60@2x", 120.0), ("60x60@3x", 180.0), ("76x76@2x~ipad", 152.0), ("83.5x83.5@2x~ipad", 167.0)] {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let scale = max(side / image.size.width, side / image.size.height)
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let png = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).pngData { _ in
                image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
            }
            try png.write(to: folder.appendingPathComponent("AltLoadIcon\(name).png"))
        }
    }

    /// Copies a tweak in and returns its file name.
    static func addTweak(_ url: URL, for ipa: URL) throws -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard ["dylib", "deb", "zip"].contains(url.pathExtension.lowercased()) else { throw CustomizeError.notATweak(url.lastPathComponent) }
        let folder = tweaksFolder(for: ipa)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appendingPathComponent(url.lastPathComponent)
        var coordination: NSError?
        var failure: Error?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordination) { readable in
            do {
                let data = try Data(contentsOf: readable)
                try data.write(to: destination, options: .atomic)
            } catch { failure = error }
        }
        if let error = coordination ?? failure { throw error }
        return destination.lastPathComponent
    }

    /// Remembers what the app that was just installed looks like.
    static func installed(_ ipa: URL) {
        replace(installedFolder(for: ipa), with: folder(for: ipa))
    }

    /// Moves the changes to another copy of the IPA. The first copy goes back to what
    /// its installed app was signed with.
    static func move(from ipa: URL, to copy: URL) {
        replace(folder(for: copy), with: folder(for: ipa))
        replace(folder(for: ipa), with: installedFolder(for: ipa))
    }

    /// A newer version of the app keeps the changes, except the version itself.
    static func carryOver(from old: URL, to new: URL) {
        guard !FileManager.default.fileExists(atPath: folder(for: new).path) else { return }
        replace(folder(for: new), with: folder(for: old))
        var options = load(for: new)
        guard !options.isEmpty else { return }
        options.version = ""
        options.build = ""
        try? save(options, icon: nil, for: new)
    }

    static func remove(for ipa: URL) {
        try? FileManager.default.removeItem(at: folder(for: ipa))
        try? FileManager.default.removeItem(at: installedFolder(for: ipa))
    }

    private static func replace(_ folder: URL, with other: URL) {
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.copyItem(at: other, to: folder)
    }

    // MARK: - Settings to use again

    /// The choices that make sense for another app, without names, files or the icon.
    private static func preset(_ options: CustomOptions) -> CustomOptions {
        var preset = options
        (preset.name, preset.bundleId, preset.version, preset.build, preset.revision) = ("", "", "", "", "")
        (preset.tweaks, preset.dropLibraries, preset.removeFiles) = ([], [], [])
        preset.hasIcon = false
        return preset
    }

    static func presetFile(_ options: CustomOptions) -> URL? {
        let preset = preset(options)
        guard !preset.isEmpty else { return nil }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .xml
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("AltLoad Customize.plist")
        guard let data = try? encoder.encode(preset), (try? data.write(to: url, options: .atomic)) != nil else { return nil }
        return url
    }

    /// Takes over a file's settings. The app's own name, files and icon stay.
    static func applying(preset data: Data, to options: CustomOptions) throws -> CustomOptions {
        guard let read = try? PropertyListDecoder().decode(CustomOptions.self, from: data) else {
            throw CustomizeError.core(String(localized: "That file doesn't have AltLoad's customize settings."))
        }
        var new = preset(read)
        (new.name, new.bundleId, new.version, new.build, new.revision) = (options.name, options.bundleId, options.version, options.build, options.revision)
        (new.tweaks, new.dropLibraries, new.removeFiles, new.hasIcon) = (options.tweaks, options.dropLibraries, options.removeFiles, options.hasIcon)
        return new
    }

    // MARK: - The core

    struct Contents {
        struct Icon: Identifiable {
            let title: String
            let image: UIImage
            var id: String { title }
        }
        var info: [String: PlistValue] = [:]
        var icons: [Icon] = []
        var files: [String] = []
        var libraries: [String] = []
        var encrypted = false

        func text(_ key: String) -> String {
            if case .string(let value) = info[key] { return value }
            return ""
        }
        var name: String { text("CFBundleDisplayName").isEmpty ? text("CFBundleName") : text("CFBundleDisplayName") }
    }

    /// Looks into an IPA without unpacking it.
    static func inspect(_ ipa: URL) async throws -> Contents {
        try await Task.detached(priority: .userInitiated) {
            struct Answer: Decodable {
                struct Icon: Decodable { let title: String; let file: String }
                var error: String?
                var icons: [Icon]?
                var files: [String]?
                var libraries: [String]?
                var encrypted: Bool?
            }
            let out = FileManager.default.temporaryDirectory.appendingPathComponent("inspect-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: out) }
            let answer = try decode(Answer.self, altload_ipa_inspect(ipa.path, out.path))
            if let error = answer.error { throw CustomizeError.core(error) }
            var contents = Contents(files: answer.files ?? [], libraries: answer.libraries ?? [], encrypted: answer.encrypted ?? false)
            contents.info = try PropertyListDecoder().decode([String: PlistValue].self, from: Data(contentsOf: out.appendingPathComponent("Info.plist")))
            contents.icons = (answer.icons ?? []).compactMap { icon in
                (try? Data(contentsOf: out.appendingPathComponent(icon.file))).flatMap(UIImage.init(data:)).map { .init(title: icon.title, image: $0) }
            }
            return contents
        }.value
    }

    /// Saves the changed app as an unsigned IPA. Returns it and what to know about it.
    static func export(_ ipa: URL, changes: URL, name: String) async throws -> (URL, [String]) {
        try await Task.detached(priority: .userInitiated) {
            struct Answer: Decodable { var error: String?; var notes: [String]? }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("customized", isDirectory: true)
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let safe = name.components(separatedBy: CharacterSet(charactersIn: "/:")).joined(separator: "-")
            let out = folder.appendingPathComponent("\(safe.isEmpty ? "App" : safe).ipa")
            let answer = try decode(Answer.self, altload_ipa_customize(ipa.path, Self.folder(for: changes).path, ellekitPath, out.path))
            if let error = answer.error { throw CustomizeError.core(error) }
            return (out, answer.notes ?? [])
        }.value
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ raw: UnsafeMutablePointer<CChar>?) throws -> T {
        guard let raw else { throw CustomizeError.core(String(localized: "AltLoad's core didn't answer.")) }
        defer { altload_string_free(raw) }
        return try JSONDecoder().decode(type, from: Data(String(cString: raw).utf8))
    }

    enum CustomizeError: LocalizedError {
        case notATweak(String)
        case core(String)

        var errorDescription: String? {
            switch self {
            case .notATweak(let name): String(localized: "\(name) isn't a .dylib, .deb or .zip.")
            case .core(let message): message
            }
        }
    }
}
