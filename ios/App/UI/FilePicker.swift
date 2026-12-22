import SwiftUI
import UniformTypeIdentifiers

extension View {
    /// Picks one file in Files and hands over a copy of it.
    ///
    /// SwiftUI's own importer opens the original instead. iOS only allows that when the app's
    /// bundle ID matches its signature, which isn't so for every signed copy of AltLoad: the
    /// files are listed there, but tapping one does nothing. A copy works in all of them.
    ///
    /// Files in AltLoad's own folder can stay dead to taps even then. AltLoad can read those
    /// without iOS's help, so the ones with these `extensions` are offered first.
    func filePicker(isPresented: Binding<Bool>, types: [UTType], extensions: [String], onPick: @escaping (Result<URL, Error>) -> Void) -> some View {
        filePicker(isPresented: isPresented, types: types, extensions: extensions, multiple: false) { urls in
            if let url = urls.first { onPick(.success(url)) }
        }
    }

    func filePicker(isPresented: Binding<Bool>, types: [UTType], extensions: [String], multiple: Bool, onPick: @escaping ([URL]) -> Void) -> some View {
        background {
            FilePickerHost(isPresented: isPresented, types: types, extensions: extensions, multiple: multiple, onPick: onPick)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }
}

private struct FilePickerHost: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let types: [UTType]
    let extensions: [String]
    let multiple: Bool
    let onPick: ([URL]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> UIViewController {
        let host = UIViewController()
        host.view.backgroundColor = .clear
        host.view.isUserInteractionEnabled = false
        return host
    }

    func updateUIViewController(_ host: UIViewController, context: Context) {
        guard isPresented, !context.coordinator.isOpen else { return }
        let coordinator = context.coordinator
        coordinator.isOpen = true
        coordinator.onPick = onPick
        coordinator.close = { isPresented = false }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = multiple
        picker.shouldShowFileExtensions = true
        picker.delegate = coordinator
        Task { @MainActor in
            // The menu or alert that asked for it can still be on its way out.
            for _ in 0..<30 {
                if let presenter = host.presenter {
                    let nearby = FilesNearby.find(extensions)
                    presenter.present(nearby.isEmpty ? picker : choice(nearby, from: presenter, picker: picker, coordinator: coordinator), animated: true)
                    return
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
            AppLog.shared.error(.app, "The file picker couldn't open")
            coordinator.finish()
        }
    }

    /// The files in AltLoad's folder, and Browse for everything else.
    private func choice(_ files: [URL], from presenter: UIViewController, picker: UIViewController, coordinator: Coordinator) -> UIAlertController {
        let sheet = UIAlertController(title: String(localized: "In AltLoad's folder"), message: nil, preferredStyle: .actionSheet)
        for file in files {
            sheet.addAction(UIAlertAction(title: file.lastPathComponent, style: .default) { _ in
                coordinator.finish()
                AppLog.shared.info(.app, "Took a .\(file.pathExtension.lowercased()) from AltLoad's folder")
                coordinator.onPick([file])
            })
        }
        sheet.addAction(UIAlertAction(title: String(localized: "Browse Files…"), style: .default) { _ in
            presenter.present(picker, animated: true)
        })
        sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel) { _ in coordinator.finish() })
        sheet.popoverPresentationController?.sourceView = presenter.view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
        sheet.popoverPresentationController?.permittedArrowDirections = []
        return sheet
    }

    @MainActor
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var isOpen = false
        var onPick: ([URL]) -> Void = { _ in }
        var close: () -> Void = {}

        func finish() {
            isOpen = false
            close()
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            finish()
            AppLog.shared.info(.app, "Picked \(urls.map { $0.pathExtension.lowercased() }.joined(separator: ", "))")
            // What comes next is often an alert, which can't open over the closing picker.
            Task { @MainActor in
                for _ in 0..<20 where controller.presentingViewController != nil { try? await Task.sleep(for: .milliseconds(100)) }
                onPick(urls)
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            finish()
        }
    }
}

/// Files the user put in Files › On My iPhone › AltLoad, or shared to AltLoad.
enum FilesNearby {
    static func find(_ extensions: [String], in folder: URL = .documentsDirectory) -> [URL] {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        // Pairings holds the files AltLoad already uses.
        let folders = [folder, folder.appendingPathComponent("Inbox", isDirectory: true)]
        let found = folders.flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: keys, options: .skipsHiddenFiles)) ?? [] }
        func changed(_ url: URL) -> Date { (try? url.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast }
        return found.filter { extensions.contains($0.pathExtension.lowercased()) }
            .sorted { changed($0) > changed($1) }
            .prefix(8).map { $0 }
    }
}

private extension UIViewController {
    /// The controller on screen that holds this one, or nil while it shows something else.
    var presenter: UIViewController? {
        guard viewIfLoaded?.window != nil else { return nil }
        var top: UIViewController = self
        while let parent = top.parent { top = parent }
        return top.presentedViewController == nil && !top.isBeingDismissed ? top : nil
    }
}
