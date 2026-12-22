import SwiftUI

/// Files on their way out of AltLoad, as an item for `.sheet(item:)`.
struct SharedFiles: Identifiable {
    let id = UUID()
    let urls: [URL]
}

/// The system's share sheet, for files that are only made once it's asked for.
struct ShareSheet: UIViewControllerRepresentable {
    let files: SharedFiles

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: files.urls, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

extension View {
    /// An alert that says what went wrong, while `problem` has something to say.
    func problemAlert(_ problem: Binding<String?>) -> some View {
        alert(String(localized: "That didn't work"), isPresented: Binding(get: { problem.wrappedValue != nil }, set: { if !$0 { problem.wrappedValue = nil } })) {
            Button("OK", role: .cancel) { problem.wrappedValue = nil }
        } message: {
            Text(problem.wrappedValue ?? "")
        }
    }

    func shareSheet(_ files: Binding<SharedFiles?>) -> some View {
        sheet(item: files) { ShareSheet(files: $0).presentationDetents([.medium, .large]) }
    }
}

/// A title with a small line under it.
struct TwoLineRow: View {
    let title: String
    let detail: String
    var mono = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Aurora.frost)
            Text(detail)
                .font(mono ? .caption.monospaced() : .caption)
                .foregroundStyle(Aurora.secondaryText)
                .lineLimit(2)
                .truncationMode(.middle)
        }
    }
}
