import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

/// Settings › Logs: what AltLoad did, in one black box, for bug reports. Apple ID emails
/// are masked and passwords, codes, tokens and pairing files are never written.
struct LogBox: View {
    @State private var lines: [LogLine] = []
    @State private var copied = false
    @State private var confirmClear = false

    /// Copy and Share include every line; the box shows the newest of them.
    private static let shownLines = 500

    var body: some View {
        VStack(spacing: 12) {
            box
            HStack(spacing: 10) {
                Button(action: copy) {
                    Label(copied ? String(localized: "Copied") : String(localized: "Copy"),
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(AltLoadButtonStyle(prominent: false))

                ShareLink(item: LogExport(lines: lines), preview: SharePreview(String(localized: "AltLoad log"))) {
                    Label(String(localized: "Share"), systemImage: "square.and.arrow.up")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(AltLoadButtonStyle(prominent: false))

                Button(role: .destructive) { confirmClear = true } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(AltLoadButtonStyle(prominent: false, tint: Aurora.danger))
                .accessibilityLabel(String(localized: "Clear Log"))
            }
            .disabled(lines.isEmpty)
        }
        .confirmationDialog(String(localized: "Clear the log?"), isPresented: $confirmClear, titleVisibility: .visible) {
            Button(String(localized: "Clear Log"), role: .destructive) { AppLog.shared.clear() }
            Button(String(localized: "Cancel"), role: .cancel) {}
        }
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: AppLog.didChange)) { _ in reload() }
    }

    /// Oldest at the top, scrolled to the newest line.
    private var box: some View {
        let shown = Array(lines.suffix(Self.shownLines))
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if shown.isEmpty {
                        Text("Nothing logged yet.").foregroundStyle(Aurora.secondaryText)
                    }
                    ForEach(shown) { line in
                        Text(verbatim: "\(AppLog.timestamp(line.date).dropFirst(11).prefix(8)) \(line.text)")
                            .foregroundStyle(line.level == .error ? Aurora.danger : Color.white.opacity(0.88))
                            .fixedSize(horizontal: false, vertical: true)
                            .id(line.id)
                    }
                }
                .font(.caption2.monospaced())
                // Log lines stay English for bug reports, so keep the box
                // left-to-right even in RTL languages.
                .environment(\.layoutDirection, .leftToRight)
                .multilineTextAlignment(.leading)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
            }
            .contentMargins(.vertical, 12, for: .scrollContent)
            .frame(height: 320)
            .background(Color.black, in: .rect(cornerRadius: 14))
            .clipShape(.rect(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Aurora.hairline, lineWidth: 1) }
            .onAppear { if let id = shown.last?.id { proxy.scrollTo(id, anchor: .bottom) } }
            .onChange(of: shown.last?.id) { _, id in if let id { proxy.scrollTo(id, anchor: .bottom) } }
        }
    }

    private func copy() {
        UIPasteboard.general.string = AppLog.deviceSummary + "\n\n" + AppLog.shared.text(lines)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
        }
    }

    private func reload() {
        lines = AppLog.shared.snapshot()
    }
}

/// The log as a .txt file for ShareLink, written only when it's shared.
struct LogExport: Transferable {
    let lines: [LogLine]

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { export in
            SentTransferredFile(AppLog.shared.exportFile(export.lines))
        }
    }
}
