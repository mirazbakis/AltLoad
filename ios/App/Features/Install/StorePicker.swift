import SwiftUI

/// Every app AltLoad installs, to pick one for the Install screen.
struct StorePicker: View {
    @Binding var selectedRaw: String
    @ObservedObject private var controller = InstallController.shared
    @Environment(\.dismiss) private var dismiss

    private let groups: [(LocalizedStringKey, [StoreApp])] = [
        ("Stores", [.altstore, .altstoreBeta, .sidestore, .sidestoreNightly, .sidestoreLC, .sidestoreLCNightly]),
        ("Emulators", [.husk, .utm, .melonx, .madeira]),
    ]

    var body: some View {
        NavigationStack {
            AuroraScreen {
                ForEach(groups.indices, id: \.self) { i in
                    VStack(spacing: 10) {
                        SectionLabel(title: groups[i].0)
                        ForEach(groups[i].1) { row($0) }
                    }
                }
            }
            .navigationTitle(String(localized: "Choose an App"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Done")) { dismiss() }.fontWeight(.semibold)
                }
            }
        }
    }

    private func row(_ option: StoreApp) -> some View {
        let selected = selectedRaw == option.rawValue
        return Button {
            selectedRaw = option.rawValue
            dismiss()
        } label: {
            HStack(spacing: 14) {
                AppIconView(url: controller.releases[option]?.iconURL ?? option.defaultIconURL, symbol: option.fallbackSymbol, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.name)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Aurora.frost)
                    if controller.isOnDevice(option), !option.isNightly {
                        Text("Installed").font(.footnote).foregroundStyle(Aurora.success)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(selected ? Aurora.accent : Aurora.secondaryText)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface(tint: selected ? Aurora.accent : nil, radius: 20)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
