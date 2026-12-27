import SwiftUI

/// Settings › Appearance: the color, the app icon and sounds.
struct AppearanceView: View {
    @AppStorage(AccentColor.key) private var accent = AccentColor.blue
    @AppStorage(Sounds.key) private var sounds = false
    @State private var custom = AccentColor.color(UserDefaults.standard.string(forKey: AccentColor.key) ?? AccentColor.blue)
    @State private var icon = UIApplication.shared.alternateIconName
    @State private var problem: String?

    private struct Icon: Identifiable {
        /// Nil is the one AltLoad comes with.
        let name: String?
        let title: String
        let colors: [String]
        var id: String { name ?? "" }
    }

    private let icons = [
        Icon(name: nil, title: String(localized: "Original"), colors: ["09111F", "063B28"]),
        Icon(name: "AltLoad-Midnight", title: String(localized: "Midnight"), colors: ["08090E", "171A24"]),
        Icon(name: "AltLoad-Blue", title: String(localized: "Blue"), colors: ["0D245C", "296BE6"]),
        Icon(name: "AltLoad-Violet", title: String(localized: "Violet"), colors: ["1A0D47", "7542DB"]),
        Icon(name: "AltLoad-Sunset", title: String(localized: "Sunset"), colors: ["4D0F38", "F26B33"]),
    ]

    var body: some View {
        List {
            Section {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 14) {
                    ForEach(AccentColor.presets, id: \.self) { hex in
                        Button { choose(hex) } label: {
                            Circle().fill(AccentColor.color(hex)).frame(width: 44, height: 44)
                                .overlay { if accent == hex { Image(systemName: "checkmark").font(.headline).foregroundStyle(.white) } }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(String(localized: "Color \((AccentColor.presets.firstIndex(of: hex) ?? 0) + 1)"))
                        .accessibilityAddTraits(accent == hex ? .isSelected : [])
                    }
                }
                .padding(.vertical, 6)
                ColorPicker(String(localized: "Your Own Color"), selection: $custom, supportsOpacity: false)
                    .onChange(of: custom) { _, color in
                        let hex = AccentColor.hex(color)
                        if hex != accent { choose(hex) }
                    }
            } header: {
                Text("Color")
            } footer: {
                Text("Screens that are already open take the new color when you open them again.")
            }
            .auroraRow()

            if UIApplication.shared.supportsAlternateIcons {
                Section(String(localized: "App Icon")) {
                    ForEach(icons) { item in
                        Button { choose(item) } label: {
                            HStack(spacing: 14) {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(LinearGradient(colors: item.colors.map(AccentColor.color), startPoint: .top, endPoint: .bottom))
                                    .frame(width: 38, height: 38)
                                    .overlay { Image(systemName: "square.and.arrow.down.fill").font(.system(size: 15)).foregroundStyle(.white) }
                                Text(item.title).foregroundStyle(Aurora.frost)
                                Spacer()
                                if icon == item.name { Image(systemName: "checkmark").foregroundStyle(Aurora.accent) }
                            }
                        }
                        .accessibilityAddTraits(icon == item.name ? .isSelected : [])
                    }
                }
                .auroraRow()
            }

            Section {
                Toggle(String(localized: "Sounds"), isOn: $sounds).onChange(of: sounds) { _, on in if on { Sounds.done.play() } }
            } footer: {
                Text("Sounds play when an install is done, stops, or needs you.")
            }
            .auroraRow()
        }
        .auroraListBackground()
        .navigationTitle(String(localized: "Appearance"))
        .navigationBarTitleDisplayMode(.inline)
        .problemAlert($problem)
    }

    private func choose(_ hex: String) {
        AccentColor.choose(hex)
        accent = hex
        custom = AccentColor.color(hex)
    }

    private func choose(_ item: Icon) {
        guard icon != item.name else { return }
        UIApplication.shared.setAlternateIconName(item.name) { error in
            Task { @MainActor in
                if let error { problem = error.localizedDescription } else { icon = item.name }
            }
        }
    }
}
