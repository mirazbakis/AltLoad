import SwiftUI

/// Settings › Error Help: what common errors mean, by code or by words.
struct ErrorHelpView: View {
    @State private var query = ""

    private var found: [ErrorHelp] {
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return ErrorHelp.all }
        // A whole error message can be pasted too.
        if let match = ErrorHelp.matching(words) { return [match] }
        return ErrorHelp.all.filter { ($0.title + $0.steps + $0.id).localizedCaseInsensitiveContains(words) }
    }

    var body: some View {
        List {
            Section {
                if found.isEmpty { Text("Nothing here about that. Settings › Logs › Report a Problem reaches the developer.").foregroundStyle(Aurora.secondaryText) }
                ForEach(found) { ErrorHelpRow(help: $0) }
            }
            .auroraRow()
        }
        .auroraListBackground()
        .searchable(text: $query, prompt: Text("Code or message"))
        .navigationTitle(String(localized: "Error Help"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ErrorHelpRow: View {
    let help: ErrorHelp

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(help.title).font(.subheadline.weight(.semibold)).foregroundStyle(Aurora.frost)
            Text(help.steps).font(.footnote).foregroundStyle(Aurora.secondaryText).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
