import SwiftUI

/// A source a link asked to add, until the user decides.
@MainActor
final class SourceLink: ObservableObject {
    static let shared = SourceLink()
    @Published var pending: String?
    @Published var result: String?
    private init() {}

    func add(_ source: String) {
        pending = nil
        Task {
            do {
                try await AppSources.shared.add(source)
                result = String(localized: "The source was added.")
            } catch {
                result = error.localizedDescription
            }
        }
    }
}

/// altload:// links that open a screen. Anything that changes something is confirmed first.
@MainActor
enum AppLinks {
    private static let tools: [String: ToolRoute] = [
        "pair": .pair, "jit": .jit, "location": .location, "certificates": .certificates, "portal": .portal,
        "app-ids": .appIDs, "entitlements": .entitlements, "apps": .deviceApps, "altserver": .altServer,
        "pairing-files": .pairingToApps,
    ]

    /// Returns false for a link this doesn't know.
    static func open(_ url: URL, tab: Binding<AppTab>) -> Bool {
        guard let host = url.host()?.lowercased() else { return false }
        if host == "source" {
            guard let link = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "url" })?.value,
                  let source = AppSources.normalize(link) else { return true }
            SourceLink.shared.pending = source.absoluteString
            return true
        }
        // Back from the shortcut that switches mobile data; MobileDataLink sees the change itself.
        if host == "mobile-data" { return true }
        if host == "refresh" {
            tab.wrappedValue = .install
            Task { await AutoRefresh.shared.run() }
            return true
        }
        guard let route = tools[host] else { return false }
        tab.wrappedValue = .tools
        ToolsRouter.shared.path = [route]
        return true
    }
}
