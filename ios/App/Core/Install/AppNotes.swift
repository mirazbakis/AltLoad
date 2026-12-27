import Foundation

/// A line the user writes about an app, such as which account it's signed in to or why it
/// stays on an old version. Shown under its name.
@MainActor
final class AppNotes: ObservableObject {
    static let shared = AppNotes()
    static let key = "apps.notes"

    @Published private(set) var notes = UserDefaults.standard.dictionary(forKey: AppNotes.key) as? [String: String] ?? [:]

    func note(for app: InstalledApp) -> String { notes[app.bundleID] ?? "" }

    func set(_ text: String, for app: InstalledApp) {
        let text = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        notes[app.bundleID] = text.isEmpty ? nil : text
        UserDefaults.standard.set(notes, forKey: Self.key)
    }
}
