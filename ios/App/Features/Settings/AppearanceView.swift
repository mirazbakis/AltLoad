import SwiftUI

/// Settings › Appearance: the color and sounds.
struct AppearanceView: View {
    @AppStorage(AccentColor.key) private var accent = AccentColor.blue
    @AppStorage(Sounds.key) private var sounds = false
    @State private var custom = AccentColor.color(UserDefaults.standard.string(forKey: AccentColor.key) ?? AccentColor.blue)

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
    }

    private func choose(_ hex: String) {
        AccentColor.choose(hex)
        accent = hex
        custom = AccentColor.color(hex)
    }
}
