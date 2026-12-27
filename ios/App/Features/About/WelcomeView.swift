import SwiftUI

/// Shown once, the first time AltLoad opens. Continue goes on to the app.
struct WelcomeView: View {
    let onContinue: () -> Void
    @State private var appeared = false
    @State private var pickingLanguage = false

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 0) {
                Spacer()
                VStack(spacing: 18) {
                    AltLoadMark(size: 140)
                        .scaleEffect(appeared ? 1 : 0.85)
                    VStack(spacing: 6) {
                        Text("AltLoad")
                            .font(.system(size: 38, weight: .bold))
                            .foregroundStyle(Aurora.frost)
                        Text("Created by Miraz Bakis")
                            .font(.headline)
                            .foregroundStyle(Aurora.mist)
                    }
                }
                .opacity(appeared ? 1 : 0)
                Spacer()
                VStack(spacing: 12) {
                    GlassActionButton(title: "Continue", prominent: true, action: onContinue)
                    Text("Official downloads: altload.org")
                        .font(.caption)
                        .foregroundStyle(Aurora.secondaryText)
                }
                .frame(maxWidth: 480)
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
        }
        // The first thing to choose, so it's in the language AltLoad opened in, by its own name.
        .overlay(alignment: .topTrailing) {
            Button { pickingLanguage = true } label: {
                Label { Text(verbatim: shownLanguage) } icon: { Image(systemName: "globe") }
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .cardSurface(radius: 22)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Aurora.frost)
            .accessibilityLabel(String(localized: "Language"))
            .accessibilityValue(shownLanguage)
            .padding(.horizontal, 20)
            .padding(.top, 8)
        }
        .sheet(isPresented: $pickingLanguage) {
            NavigationStack {
                LanguagePicker()
                    .toolbar { ToolbarItem(placement: .topBarTrailing) { CloseButton { pickingLanguage = false } } }
            }
            .auroraTheme()
        }
        .onAppear {
            withAnimation(.spring(duration: 0.7, bounce: 0.25)) { appeared = true }
        }
    }

    private var shownLanguage: String {
        let code = Bundle.main.preferredLocalizations.first ?? "en"
        return AppLanguage.all.first { $0.code == code }?.name ?? "English"
    }
}

#Preview {
    WelcomeView {}
        .auroraTheme()
}
