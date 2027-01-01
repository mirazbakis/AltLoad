import SwiftUI
import UniformTypeIdentifiers

/// A link to install from, typed in or handed over by altload://install?url=….
@MainActor
final class InstallLink: ObservableObject {
    static let shared = InstallLink()
    @Published var text = ""
    @Published var isPresented = false
    private init() {}
}

/// Pick a store (AltStore, AltStore Beta, SideStore or SideStore + LC), see whether
/// it's really on this iPhone, and install, update or refresh it. The install
/// itself runs in InstallFlowView.
struct InstallView: View {
    @Binding var selectedTab: AppTab
    @StateObject private var controller = InstallController.shared
    @StateObject private var pairings = PairingStore.shared
    @ObservedObject private var autoRefresh = AutoRefresh.shared
    @ObservedObject private var sources = AppSources.shared
    @State private var sourceError: String?
    @State private var takingOff: InstalledApp?
    @State private var takingOffShared: InstalledApp?
    @State private var forgetting: InstalledApp?
    @State private var movingError: String?
    @AppStorage(StoreApp.defaultsKey) private var selectedRaw = StoreApp.altstore.rawValue
    @State private var showImporter = false
    @State private var showSources = false
    @State private var showNews = false
    @ObservedObject private var news = NewsFeed.shared
    @ObservedObject private var refreshAll = RefreshAll.shared
    @ObservedObject private var portal = CertificatesController.shared
    @State private var deleting: InstalledApp?
    @State private var backingUp: InstalledApp?
    @State private var inspecting: OpenedFile?
    @Environment(\.openURL) private var openURL
    @ObservedObject private var menuIcons = StoreMenuIcons.shared
    @State private var importError: String?
    @ObservedObject private var link = InstallLink.shared
    @ObservedObject private var appNotes = AppNotes.shared
    @State private var noting: InstalledApp?
    @State private var noteText = ""
    @State private var appSearch = ""
    @AppStorage("apps.order") private var appOrder = "newest"
    @State private var vpnActive = LoopbackVPN.canReachDevice
    @Environment(\.scenePhase) private var scenePhase

    private var store: StoreApp { StoreApp(rawValue: selectedRaw) ?? .altstore }

    var body: some View {
        NavigationStack {
            AuroraScreen {
                hero

                setup

                if let download = sources.download, download.appID.hasPrefix("https://") {
                    GlassProgressBar(value: download.fraction)
                }

                if store.isSideStore, controller.releases[store] == nil, controller.catalogErrors[store] != nil {
                    repositoryDownCard
                }

                if !controller.apps.isEmpty {
                    yourApps
                }
            }
            .pullToRefresh { await reload() }
            .navigationTitle(String(localized: "Install"))
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(String(localized: "IPA from Files"), systemImage: "folder") { showImporter = true }
                        Button(String(localized: "IPA from Link"), systemImage: "link") { link.isPresented = true }
                        Divider()
                        Button { showSources = true } label: {
                            Label(String(localized: "Sources"), systemImage: "square.stack.3d.down.right")
                            if !AppUpdates.fromSources.isEmpty { Text("Updates: \(AppUpdates.fromSources.count)") }
                        }
                        if #unavailable(iOS 18) {
                            Divider()
                            Button(String(localized: "Refresh"), systemImage: "arrow.clockwise") { Task { await reload() } }
                        }
                    } label: {
                        Label(String(localized: "Add"), systemImage: "plus")
                    }
                    .disabled(controller.isBusy || sources.download != nil)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showNews = true } label: {
                        Label(String(localized: "News"), systemImage: "newspaper")
                            .overlay(alignment: .topTrailing) {
                                if news.unread > 0 { Circle().fill(Aurora.sky).frame(width: 8, height: 8).offset(x: 3, y: -3) }
                            }
                    }
                    .accessibilityValue(news.unread > 0 ? String(localized: "\(news.unread) new") : "")
                }
            }
            .settingsButton()
            .navigationDestination(isPresented: $showSources) { SourcesView() }
            .navigationDestination(isPresented: $showNews) { NewsView() }
            .task {
                if controller.releases.count < StoreApp.allCases.count { await controller.loadCatalogs() }
                await news.load()
                if sources.sources.isEmpty, !sources.urls.isEmpty { await sources.refresh() }
            }
            .task(id: selectedRaw) {
                await controller.checkDevice(store)
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                vpnActive = LoopbackVPN.canReachDevice
                Task { await controller.checkDevice(store) }
            }
            .filePicker(isPresented: $showImporter, types: UTType.ipaFiles, extensions: ["ipa"]) { result in
                guard pairings.selfPairing != nil else {
                    importError = String(localized: "Pair this iPhone first.")
                    return
                }
                switch result {
                case .success(let url):
                    do {
                        controller.begin(.ipa(try StoreCatalog.importIPA(from: url)))
                    } catch {
                        importError = error.localizedDescription
                    }
                case .failure(let error):
                    importError = error.localizedDescription
                }
            }
            .alert(String(localized: "Couldn't install the app"), isPresented: Binding(get: { sourceError != nil }, set: { if !$0 { sourceError = nil } })) {
                Button(String(localized: "OK")) { sourceError = nil }
            } message: {
                Text(sourceError ?? "")
            }
            .installReview(showSources ? InstallReview.unused : .shared)
            .alert(String(localized: "Install from a link"), isPresented: $link.isPresented) {
                TextField("https://…/App.ipa", text: $link.text)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button(String(localized: "Install")) { installFromLink() }
                Button(String(localized: "Cancel"), role: .cancel) { link.text = "" }
            } message: {
                Text("Only use links you trust.")
            }
            .alert(String(localized: "Couldn't import the IPA"), isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
                Button(String(localized: "OK")) { importError = nil }
            } message: {
                Text(importError ?? "")
            }
        }
        .animation(.spring(duration: 0.45, bounce: 0.2), value: selectedRaw)
    }

    // MARK: - Store picker

    // MARK: - Setup

    private var setupDone: Int {
        [pairings.selfPairing != nil, vpnActive, !AppleIDStore.email.isEmpty].filter { $0 }.count
    }

    /// How far setup is. Each step opens where it's done.
    private var setup: some View {
        GlassCard {
            VStack(spacing: 14) {
                HStack {
                    Text("Setup").font(.headline).foregroundStyle(Aurora.frost)
                    Spacer()
                    Text(setupDone == 3 ? String(localized: "Ready") : String(localized: "\(setupDone) of 3"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(setupDone == 3 ? Aurora.success : Aurora.secondaryText)
                        .contentTransition(.numericText())
                }
                GlassProgressBar(value: Double(setupDone) / 3)
                HStack(spacing: 0) {
                    setupStep(String(localized: "Pair"), done: pairings.selfPairing != nil) { RootView.openPair(tab: $selectedTab) }
                    setupStep(String(localized: "VPN"), done: vpnActive) { LoopbackVPN.turnOn() }
                    setupStep(String(localized: "Apple ID"), done: !AppleIDStore.email.isEmpty) {
                        if pairings.selfPairing != nil { controller.begin(.store(store)) }
                    }
                }
            }
        }
        .animation(.spring(duration: 0.4), value: setupDone)
    }

    private func setupStep(_ title: String, done: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(done ? Aurora.success : Aurora.secondaryText)
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(done ? Aurora.frost : Aurora.secondaryText)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(done)
        .accessibilityValue(done ? String(localized: "Done") : String(localized: "Not done"))
    }

    /// The picked app as a field. Tapping it drops a menu down in place: every app
    /// with its icon, grouped, and the version of the picked one.
    private var storeField: some View {
        Menu {
            Picker(String(localized: "Stores"), selection: $selectedRaw) {
                ForEach(StoreApp.stores) { menuItem($0) }
            }
            Section(String(localized: "Emulators")) {
                Picker(String(localized: "Emulators"), selection: $selectedRaw) {
                    ForEach(StoreApp.emulators) { menuItem($0) }
                }
            }
        } label: {
            HStack(spacing: 12) {
                AppIconView(url: controller.releases[store]?.iconURL ?? store.defaultIconURL, symbol: store.fallbackSymbol, size: 30)
                    .id(store)
                    .transition(.opacity)
                Text(store.name)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Aurora.frost)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Image(systemName: "chevron.down")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Aurora.sky)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Aurora.accent.opacity(0.16)))
            }
            .padding(.leading, 12)
            .padding(.trailing, 14)
            .frame(maxWidth: .infinity, minHeight: 56)
            .cardSurface(radius: 18)
            .contentShape(.rect)
        }
        .menuOrder(.fixed)
        .sensoryFeedback(.selection, trigger: selectedRaw)
        .accessibilityLabel(String(localized: "App"))
        .accessibilityValue(store.name)
        .task(id: controller.releases.count) { await StoreMenuIcons.shared.load(StoreApp.allCases.map { (controller.releases[$0]?.iconURL ?? $0.defaultIconURL, $0) }) }
    }

    private func menuItem(_ option: StoreApp) -> some View {
        Label {
            Text(option.name)
            if controller.isInstalledChannel(option) { Text("Installed") }
        } icon: {
            if let icon = menuIcons.images[option] {
                Image(uiImage: icon)
            } else {
                Image(systemName: option.fallbackSymbol)
            }
        }
        .tag(option.rawValue)
    }

    private func reload() async {
        await controller.loadCatalogs()
        await controller.checkDevice(store)
    }

    private func installFromLink() {
        guard pairings.selfPairing != nil else {
            importError = String(localized: "Pair this iPhone first.")
            return
        }
        guard let url = AppSources.normalize(link.text) else {
            importError = String(localized: "Enter an https link to an .ipa file.")
            return
        }
        link.text = ""
        Task {
            do { controller.begin(.ipa(try await sources.downloadIPA(from: url))) } catch { importError = error.localizedDescription }
        }
    }

    /// SideStore's repository and source go down now and then.
    private var repositoryDownCard: some View {
        GlassCard(tint: Aurora.ember) {
            VStack(alignment: .leading, spacing: 10) {
                Label(String(localized: "\(store.name)'s repository is down"), systemImage: "exclamationmark.icloud.fill")
                    .font(.headline)
                Text(StoreCatalog.newestCachedIPA(store) != nil
                     ? String(localized: "AltLoad will use the copy it downloaded last time. You can also pick an IPA you have.")
                     : String(localized: "AltLoad tried the source, its mirror and GitHub. Try again later, or pick a \(store.name) IPA you already have."))
                    .font(.subheadline)
                    .foregroundStyle(Aurora.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button {
                        Task { await controller.loadCatalog(store) }
                    } label: {
                        Label(String(localized: "Retry"), systemImage: "arrow.clockwise").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(AltLoadButtonStyle(prominent: false))
                    Button {
                        showImporter = true
                    } label: {
                        Label(String(localized: "Pick IPA"), systemImage: "doc.badge.plus").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(AltLoadButtonStyle(prominent: false))
                    .disabled(pairings.selfPairing == nil)
                }
            }
        }
    }

    // MARK: - Hero

    /// The picked app, its state in a few words, and the one thing to do next.
    private var hero: some View {
        VStack(spacing: 0) {
            AppIconView(url: controller.releases[store]?.iconURL ?? store.defaultIconURL, symbol: store.fallbackSymbol, size: 120)
                .id(store)
                .transition(.blurReplace)
            Text(status)
                .font(.subheadline)
                .foregroundStyle(statusColor)
                .multilineTextAlignment(.center)
                .padding(.top, 14)
            storeField
                .padding(.top, 22)
            Group {
                if pairings.selfPairing == nil {
                    GlassActionButton(title: "Pair This iPhone", systemImage: "antenna.radiowaves.left.and.right", prominent: true) { RootView.openPair(tab: $selectedTab) }
                } else {
                    GlassActionButton(title: LocalizedStringKey(primaryTitle), systemImage: primarySymbol, prominent: true) { controller.begin(.store(store)) }
                }
            }
            .padding(.top, 12)
        }
        .padding(.top, 28)
        .padding(.bottom, 14)
    }

    /// What's really on the iPhone, from the device check, next to AltLoad's record.
    private var status: String {
        let record = controller.installed(store)
        switch controller.presence[store.base] {
        case .missing where record != nil:
            return String(localized: "Deleted from this iPhone")
        case .installed where record == nil:
            return String(localized: "Installed, not signed by AltLoad")
        default:
            break
        }
        if let record {
            if let other = record.store, other != store { return String(localized: "\(other.name) is installed") }
            if record.isExpired { return String(localized: "Expired") }
            guard let days = record.daysLeft else { return String(localized: "Installed") }
            return days == 1 ? String(localized: "1 day left") : String(localized: "\(days) days left")
        }
        if let release = controller.releases[store] {
            return store.isNightly ? String(localized: "Nightly build") : String(localized: "Version \(release.version)")
        }
        return controller.catalogErrors[store] == nil ? " " : String(localized: "Source unavailable")
    }

    private var statusColor: Color {
        controller.installed(store)?.isExpired == true ? Aurora.danger : Aurora.secondaryText
    }

    private var primaryTitle: String {
        let latest = controller.releases[store]?.version ?? ""
        guard controller.isInstalledChannel(store) else { return String(localized: "Install") }
        return controller.updateAvailable(store) ? String(localized: "Update to \(latest)") : String(localized: "Refresh")
    }

    private var primarySymbol: String {
        guard controller.isInstalledChannel(store) else { return "arrow.down.circle.fill" }
        return controller.updateAvailable(store) ? "sparkles" : "arrow.triangle.2.circlepath"
    }

    // MARK: - Your apps

    /// Everything AltLoad signed, stores and IPAs, with a pill to refresh each one.
    private var yourApps: some View {
        VStack(spacing: 10) {
            HStack {
                SectionLabel(title: "Your Apps")
                if !AppUpdates.fromSources.isEmpty {
                    Button { InstallQueue.shared.start(AppUpdates.fromSources) } label: {
                        Text("Update All")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Aurora.sky)
                            .frame(minHeight: 32)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 10)
                    .disabled(refreshAll.current != nil || controller.isBusy || sources.download != nil)
                }
                if controller.refreshable.count > 1 {
                    Button { refreshAll.start() } label: {
                        Text(refreshAll.current.map { String(localized: "Refreshing \($0.position) of \($0.total)…") } ?? String(localized: "Refresh All"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Aurora.sky)
                            .frame(minHeight: 32)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 6)
                    .disabled(refreshAll.current != nil || controller.isBusy)
                }
            }
                .alert(String(localized: "Refresh All"), isPresented: Binding(get: { refreshAll.summary != nil }, set: { if !$0 { refreshAll.summary = nil } })) {
                    Button(String(localized: "OK")) { refreshAll.summary = nil }
                } message: {
                    Text(refreshAll.summary ?? "")
                }
                .sheet(item: $backingUp) { AppBackupView(app: $0).auroraTheme() }
                .sheet(item: $inspecting) { file in
                    NavigationStack {
                        AppContentsView(ipa: file.url)
                            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { inspecting = nil } } }
                    }
                    .auroraTheme()
                }
                .alert(String(localized: "Delete \(deleting?.name ?? "")?"), isPresented: presence(of: $deleting), presenting: deleting) { app in
                    Button(String(localized: "Delete"), role: .destructive) { delete(app) }
                    Button(String(localized: "Cancel"), role: .cancel) {}
                } message: { _ in
                    Text("The app and its data are removed from this iPhone. This can't be undone.")
                }
                .alert(String(localized: "Deactivate \(takingOff?.name ?? "")?"), isPresented: presence(of: $takingOff), presenting: takingOff) { app in
                    Button(String(localized: "Deactivate")) { deactivate(app) }
                    Button(String(localized: "Cancel"), role: .cancel) {}
                } message: { _ in
                    Text("It leaves your Home Screen, which frees its place for another app. AltLoad saves its data first and puts it back when you tap Activate. Close the app first, and don't delete AltLoad in the meantime.")
                }
                .alert(String(localized: "Some data can't be kept"), isPresented: presence(of: $takingOffShared), presenting: takingOffShared) { app in
                    Button(String(localized: "Deactivate Anyway"), role: .destructive) { deactivate(app, allowShared: true) }
                    Button(String(localized: "Cancel"), role: .cancel) {}
                } message: { app in
                    Text("\(app.name) also keeps data in a shared folder that iOS deletes with the app. AltStore and SideStore keep their list of apps there. Nothing was removed yet.")
                }
                .alert(String(localized: "Note"), isPresented: presence(of: $noting), presenting: noting) { app in
                    TextField(String(localized: "Note"), text: $noteText)
                    Button(String(localized: "Save")) { appNotes.set(noteText, for: app) }
                    Button(String(localized: "Cancel"), role: .cancel) {}
                } message: { app in
                    Text("Shown under \(app.name). Leave it empty to remove it.")
                }
                .alert(String(localized: "Delete its saved data?"), isPresented: presence(of: $forgetting), presenting: forgetting) { app in
                    Button(String(localized: "Delete"), role: .destructive) { controller.forget(app) }
                    Button(String(localized: "Cancel"), role: .cancel) {}
                } message: { app in
                    Text("AltLoad holds the only copy of \(app.name)'s data. It's deleted when you stop tracking the app.")
                }
                .alert(String(localized: "That didn't work"), isPresented: Binding(get: { movingError != nil }, set: { if !$0 { movingError = nil } })) {
                    Button(String(localized: "OK")) { movingError = nil }
                } message: {
                    Text(movingError ?? "")
                }
            if TeamSettings.shared.isFreeTeam(for: AppleIDStore.email) { places }
            if controller.apps.count > 5 { finder }
            ForEach(sortedApps) { app in
                appRow(app)
                    .contextMenu {
                        if let target = app.refreshTarget {
                            if controller.isDeactivated(app) {
                                Button(String(localized: "Activate"), systemImage: "power") { controller.activate(app) }
                            } else {
                                Button(String(localized: "Refresh"), systemImage: "arrow.triangle.2.circlepath") {
                                    controller.begin(target)
                                }
                                if app.canSignAgain {
                                    Button(String(localized: "Sign and Install Again"), systemImage: "signature") {
                                        controller.begin(target, reinstall: true)
                                    }
                                }
                                if !SelfApp.isSelf(app.bundleID) {
                                    Button(String(localized: "Open"), systemImage: "arrow.up.forward.app") {
                                        Task { do { try await AppOpener.open(app) } catch { movingError = error.localizedDescription } }
                                    }
                                    Button(String(localized: "Open with JIT"), systemImage: "bolt") {
                                        JITCenter.shared.start(bundleID: app.bundleID, appName: app.name)
                                    }
                                    .disabled(JITCenter.shared.isRunning)
                                    Button(String(localized: "App Data"), systemImage: "externaldrive") { backingUp = app }
                                        .disabled(controller.isBusy)
                                }
                            }
                        }
                        if !controller.isDeactivated(app) || controller.stillTakesSlot(app), app.bundleID != Bundle.main.bundleIdentifier {
                            if app.canSignAgain, !controller.hasDataWaiting(app) {
                                Button(controller.stillTakesSlot(app) ? String(localized: "Free up a slot") : String(localized: "Deactivate"),
                                       systemImage: "moon.zzz") { takingOff = app }
                                    .disabled(controller.moving != nil || controller.isBusy)
                            }
                            if controller.hasDataWaiting(app) {
                                Button(String(localized: "Put Data Back"), systemImage: "arrow.down.doc") {
                                    Task {
                                        do { try await controller.putDataBack(app) }
                                        catch { movingError = error.localizedDescription }
                                    }
                                }
                                .disabled(controller.isBusy)
                            }
                        }
                        if app.store == nil, let source = sources.sourceApp(for: app) {
                            if sources.hasUpdate(source) {
                                Button(String(localized: "Skip This Update"), systemImage: "forward") { sources.skipUpdate(source, true) }
                            } else if sources.skipsUpdate(source) {
                                Button(String(localized: "Offer the Update Again"), systemImage: "arrow.uturn.backward") { sources.skipUpdate(source, false) }
                            }
                        }
                        Button(appNotes.note(for: app).isEmpty ? String(localized: "Add a Note…") : String(localized: "Edit Note…"), systemImage: "note.text") {
                            noteText = appNotes.note(for: app)
                            noting = app
                        }
                        if let ipa = savedIPA(app) {
                            ShareLink(item: ipa) { Label(String(localized: "Share IPA"), systemImage: "square.and.arrow.up") }
                            Button(String(localized: "Look Inside"), systemImage: "doc.text.magnifyingglass") { inspecting = OpenedFile(url: ipa) }
                        }
                        if app.canSignAgain, let target = app.refreshTarget, !controller.isDeactivated(app), !SelfApp.isSelf(app.bundleID) {
                            Button(String(localized: "Export Signed IPA"), systemImage: "signature") {
                                controller.begin(target, reinstall: true)
                                controller.keepsSigned = true
                            }
                        }
                        Button(String(localized: "Copy Bundle ID"), systemImage: "doc.on.doc") { UIPasteboard.general.string = app.bundleID }
                        if !SelfApp.isSelf(app.bundleID), !controller.isDeactivated(app) {
                            Button(String(localized: "Delete App"), systemImage: "trash", role: .destructive) { deleting = app }
                                .disabled(controller.moving != nil || controller.isBusy)
                        }
                        Button(String(localized: "Stop Tracking"), systemImage: "minus.circle", role: .destructive) {
                            if AppData.isSaved(app.bundleID) { forgetting = app } else { controller.forget(app) }
                        }
                        .disabled(controller.moving != nil)
                    }
            }
        }
    }

    /// Finding an app in a long list.
    private var finder: some View {
        HStack(spacing: 10) {
            TextField(String(localized: "Search"), text: $appSearch)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .cardSurface(radius: 14)
            Menu {
                Picker(String(localized: "Sort"), selection: $appOrder) {
                    Text("Newest").tag("newest")
                    Text("Name").tag("name")
                    Text("Expires").tag("expires")
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down").frame(width: 44, height: 44)
            }
            .accessibilityLabel(String(localized: "Sort"))
        }
    }

    private var sortedApps: [InstalledApp] {
        guard controller.apps.count > 5 else { return controller.apps }
        let words = appSearch.trimmingCharacters(in: .whitespaces)
        let found = words.isEmpty ? controller.apps : controller.apps.filter { $0.name.localizedCaseInsensitiveContains(words) || $0.bundleID.localizedCaseInsensitiveContains(words) }
        switch appOrder {
        case "name": return found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case "expires": return found.sorted { ($0.expiration ?? .distantFuture) < ($1.expiration ?? .distantFuture) }
        default: return found
        }
    }

    /// What a free Apple ID has left: its 3 apps, and its App IDs when Apple said so lately.
    private var places: some View {
        let left = portal.appIDsLeft
        return HStack(spacing: 6) {
            Text("\(min(AppLimit.taking.count, AppLimit.count)) of \(AppLimit.count) apps")
            if let left {
                Text(verbatim: "·")
                Text("App IDs left: \(left)").foregroundStyle(left == 0 ? Aurora.ember : Aurora.secondaryText)
            }
            Spacer(minLength: 0)
        }
        .font(.footnote)
        .foregroundStyle(Aurora.secondaryText)
        .padding(.horizontal, 4)
    }

    /// The IPA AltLoad keeps for an app, as it was before signing.
    private func savedIPA(_ app: InstalledApp) -> URL? {
        if case .ipa(let url)? = app.refreshTarget { return app.canSignAgain ? url : nil }
        return app.store.flatMap { StoreCatalog.newestCachedIPA($0) }
    }

    private func delete(_ app: InstalledApp) {
        Task {
            do {
                try await DeviceOps.run(["op": "remove_app", "bundleId": app.bundleID])
                controller.forget(app)
            } catch {
                movingError = error.localizedDescription
            }
        }
    }

    private func deactivate(_ app: InstalledApp, allowShared: Bool = false) {
        Task {
            do {
                if try await !controller.deactivate(app, allowShared: allowShared) { takingOffShared = app }
            } catch {
                movingError = error.localizedDescription
            }
        }
    }

    private func presence(of app: Binding<InstalledApp?>) -> Binding<Bool> {
        Binding(get: { app.wrappedValue != nil }, set: { if !$0 { app.wrappedValue = nil } })
    }

    private func appRow(_ app: InstalledApp) -> some View {
        AppBannerRow(
            name: app.name,
            detail: appDetail(app),
            detailColor: app.isExpired || autoRefresh.revoked.contains(app.bundleID) ? Aurora.danger : Aurora.secondaryText,
            iconURL: app.store.flatMap { controller.releases[$0]?.iconURL ?? $0.defaultIconURL } ?? sources.sourceApp(for: app)?.iconURL,
            app: app,
            symbol: app.store?.fallbackSymbol ?? "app.fill"
        ) {
            if controller.refreshingID == app.bundleID {
                ProgressPill(caption: String(localized: "Refreshing"), value: controller.overallProgress)
            } else if refreshAll.waiting.contains(app.bundleID) {
                PillButton(title: String(localized: "Waiting"), prominent: false) {}.disabled(true)
            } else if controller.isDeactivated(app), app.refreshTarget != nil {
                PillButton(caption: String(localized: "Inactive"), title: String(localized: "Activate"), prominent: false) { controller.activate(app) }
            } else if let target = app.refreshTarget {
                if app.isExpired {
                    PillButton(caption: String(localized: "Expired"), title: String(localized: "Refresh"), tint: Aurora.danger) { controller.begin(target) }
                } else if let store = app.store, controller.updateAvailable(store) {
                    PillButton(title: String(localized: "Update")) { controller.begin(target) }
                } else if app.store == nil, let source = sources.sourceApp(for: app), sources.hasUpdate(source), let latest = source.latest {
                    PillButton(title: String(localized: "Update")) {
                        SourceInstall.run(source, latest, installError: $sourceError)
                    }
                    .disabled(controller.isBusy || sources.download != nil)
                } else if let days = app.daysLeft {
                    PillButton(caption: String(localized: "Expires in"), title: days == 1 ? String(localized: "1 day") : String(localized: "\(days) days")) { controller.begin(target) }
                } else {
                    PillButton(title: String(localized: "Refresh")) { controller.begin(target) }
                }
            } else {
                // An IPA whose cached file is gone: it has to be picked again.
                PillButton(caption: String(localized: "Expires in"), title: String(localized: "\(app.daysLeft ?? 0) days"), tint: Aurora.mist, prominent: false) {}
                    .disabled(true)
            }
        }
    }

    private func appDetail(_ app: InstalledApp) -> String {
        if let moving = controller.moving, moving.bundleID == app.bundleID {
            return moving.fraction.map { "\(moving.stage) \($0.formatted(.percent.precision(.fractionLength(0))))" } ?? moving.stage
        }
        if controller.isDeactivated(app), !controller.stillTakesSlot(app) { return String(localized: "Deactivated: frees a slot, keeps its data") }
        if controller.hasDataWaiting(app) { return String(localized: "Its old data is waiting in AltLoad") }
        if autoRefresh.revoked.contains(app.bundleID) { return String(localized: "Certificate revoked") }
        if app.store == nil && app.refreshTarget == nil { return String(localized: "Add the IPA again to refresh") }
        let version = String(localized: "Version \(app.version)")
        let note = appNotes.note(for: app)
        let parts = [app.store.flatMap { $0.isNightly ? $0.channel : nil }, version, note.isEmpty ? nil : note]
        return parts.compactMap { $0 }.joined(separator: " · ")
    }
}

private extension View {
    /// On iOS 17 this screen could stop scrolling after launch (#38). The tabs without
    /// pull to refresh didn't, so there Refresh is in the + menu instead.
    @ViewBuilder
    func pullToRefresh(_ action: @escaping @Sendable () async -> Void) -> some View {
        if #available(iOS 18, *) {
            refreshable(action: action)
        } else {
            self
        }
    }
}
