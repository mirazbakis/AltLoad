import SwiftUI
import UIKit

/// Opens AltLoad's bug report form on GitHub with the versions and the error filled in.
/// The log goes on the clipboard, not into the link, so it's read before it's posted.
enum ProblemReport {
    static func url(error: String?) -> URL {
        var items = [
            URLQueryItem(name: "template", value: "bug_report.yml"),
            URLQueryItem(name: "altload", value: AppLog.appVersion),
            URLQueryItem(name: "ios", value: "\(AppLog.deviceModel), \(AppLog.systemVersion)"),
        ]
        if let error, !error.isEmpty {
            let text = String(AppLog.redact(error).prefix(1500))
            let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
            items.append(URLQueryItem(name: "title", value: String(firstLine.prefix(90))))
            items.append(URLQueryItem(name: "what", value: text))
        }
        var components = URLComponents(string: "https://github.com/mirazbakis/AltLoad/issues/new")!
        components.queryItems = items
        // URLComponents leaves + as it is, and a form reads that as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url!
    }

    @MainActor
    static func open(error: String?) {
        UIPasteboard.general.string = AppLog.shared.report(error: error ?? "-", lastLines: 200)
        UIApplication.shared.open(url(error: error))
    }
}

extension View {
    /// Says what will happen before leaving for GitHub, since reports are public.
    func problemReport(isPresented: Binding<Bool>, error: String? = nil) -> some View {
        alert(String(localized: "Report a Problem"), isPresented: isPresented) {
            Button(String(localized: "Open on GitHub")) { ProblemReport.open(error: error) }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text("AltLoad copies the log and opens GitHub Issues. Paste it into the Log field. Reports are public, so read the log first.")
        }
    }
}
