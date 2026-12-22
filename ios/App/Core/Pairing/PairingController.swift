// Pairing flow adapted from StikPair (c) 2026 StephenDev0 — see LICENSE.md and THIRD_PARTY_NOTICES.md.
import BackgroundTasks
import CoreLocation
import Foundation
import AltLoadFFI
import UserNotifications

@MainActor
final class PairingController: ObservableObject {

    static let shared = PairingController()
    static let taskIdentifier = (Bundle.main.bundleIdentifier ?? "com.mirazbakis.altload") + ".pairing"

    enum Phase: Equatable {
        case idle
        case waiting
        case showPin(String)
        case success(SavedPairing)
        case failed(String)
    }

    /// What the Rust side reports, before the file is moved into the store.
    private enum RawOutcome {
        case paired(name: String, model: String, udid: String, path: String)
        case failed(String)
    }

    @Published var phase: Phase = .idle {
        didSet {
            guard phase != oldValue else { return }
            switch phase {
            case .idle: break
            case .waiting: AppLog.shared.info(.pairing, "Pairing started, waiting for a device")
            // The code itself stays out of the log.
            case .showPin: AppLog.shared.info(.pairing, "Showing the pairing code")
            case .success(let saved): AppLog.shared.info(.pairing, "Paired with a \(saved.model.isEmpty ? "device" : saved.model)")
            case .failed(let message): AppLog.shared.error(.pairing, "Pairing failed: \(message)")
            }
        }
    }

    @Published var keepAliveAudio: Bool = PairingController.defaultOn("keepAlive.audio") {
        didSet { UserDefaults.standard.set(keepAliveAudio, forKey: "keepAlive.audio") }
    }
    @Published var keepAliveLocation: Bool = PairingController.defaultOn("keepAlive.location") {
        didSet { UserDefaults.standard.set(keepAliveLocation, forKey: "keepAlive.location") }
    }

    /// The last try ended after its code was shown, or before one was: tap it again.
    @Published private(set) var tapAgain = false
    /// Pairing without Wi-Fi, which iOS often lists but can't connect to.
    @Published private(set) var withoutWiFi = false

    /// Current Location permission, so the UI can guide the user to the right button.
    @Published var locationAuthorization: CLAuthorizationStatus = CLLocationManager().authorizationStatus

    /// Defaults a keep-alive toggle to ON the first time (before the user has set it).
    private static func defaultOn(_ key: String) -> Bool {
        if UserDefaults.standard.object(forKey: key) == nil { return true }
        return UserDefaults.standard.bool(forKey: key)
    }

    /// iOS 27 lets the iPhone pair with a host on the network, which is how
    /// AltLoad pairs with itself. Earlier versions need an imported pairing file.
    static var canPairOnDevice: Bool {
        if #available(iOS 27, *) { return true }
        return false
    }

    private let bindAddress = "0.0.0.0"
    /// Shown on the other device as "Pair with AltLoad".
    private let hostName = "AltLoad"

    private let store = PairingStore.shared
    private var netService: NetService?
    private var advertised: String?
    private let localNetwork = LocalNetworkAuthorization()
    private let keepAlive = KeepAlive()

    /// The BGContinuedProcessingTask, kept untyped because that class needs iOS 26
    /// and AltLoad still runs on older versions (where it only imports pairing files).
    private var bgTaskObject: AnyObject?
    @available(iOS 26, *)
    private var bgTask: BGContinuedProcessingTask? {
        get { bgTaskObject as? BGContinuedProcessingTask }
        set { bgTaskObject = newValue }
    }
    private var pairingStarted = false
    /// Pairing someone else's iPhone: its file is kept apart from this iPhone's.
    private(set) var forAnotherDevice = false
    private var cancelRequested = false
    /// No Wi-Fi: the core announces to this iPhone itself instead of NetService.
    private var loopback = false
    private var taskFinished = false

    var isRunning: Bool {
        if pairingStarted { return true }
        switch phase {
        case .waiting, .showPin: return true
        default: return false
        }
    }

    private init() {}

    nonisolated func registerBackgroundTask() {
        guard #available(iOS 26, *) else { return }
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: PairingController.taskIdentifier,
            using: DispatchQueue.main
        ) { task in
            guard let task = task as? BGContinuedProcessingTask else { return }
            MainActor.assumeIsolated {
                PairingController.shared.runPairing(task: task)
            }
        }
    }

    // MARK: - iPhone / iPad

    func start(forAnotherDevice other: Bool = false) {
        guard Self.canPairOnDevice, !isRunning else { return }
        forAnotherDevice = other
        loopback = !other && !NetworkStatus.hasLocalNetwork
        withoutWiFi = loopback
        tapAgain = false
        altload_set_loopback_announce(loopback)
        // A new host every time: an iPhone that already knows one asks to verify that old
        // pairing instead of showing a code.
        altload_set_pairing_identity(nil)
        cancelRequested = false
        if loopback { AppLog.shared.info(.pairing, "No Wi-Fi, announcing to this iPhone directly") }
        phase = .waiting

        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }

        // Start the keep-alives right away so leaving for Settings doesn't
        // suspend us. Location is requested in-app (no Settings trip needed);
        // the Pair screen tells the user which button to tap.
        if keepAliveAudio { keepAlive.startAudio() }
        if keepAliveLocation { keepAlive.startLocation() }
        // Started now, while AltLoad is in front; the code is filled in later
        // from the background.
        PairingLiveActivity.shared.start(hostName: hostName)

        Task {
            guard await localNetwork.request() else {
                keepAlive.stopAll()
                PairingLiveActivity.shared.endAll()
                phase = .failed(Self.localNetworkMessage)
                return
            }
            guard !cancelRequested else { return }
            if #available(iOS 26, *) { submitBackgroundTask() }
        }
    }

    /// Called by KeepAlive when the Location permission changes.
    func locationAuthorizationChanged(_ status: CLAuthorizationStatus) {
        locationAuthorization = status
    }

    /// Ask for Location again (e.g. from the guidance card). A second request
    /// once "While Using" is granted surfaces the "Always Allow" option.
    func requestLocationAuthorization() {
        keepAlive.requestLocationAuthorization()
    }

    func reset() {
        guard !isRunning else { return }
        phase = .idle
    }

    /// Ends a pairing that's waiting or stuck, at any point.
    func cancel() {
        guard isRunning else { return }
        cancelRequested = true
        if pairingStarted {
            altload_cancel_host()
        } else {
            keepAlive.stopAll()
            PairingLiveActivity.shared.endAll()
            phase = .idle
        }
    }

    // MARK: - Host pairing (runs while the user is in Settings)

    @available(iOS 26, *)
    private func submitBackgroundTask() {
        let request = BGContinuedProcessingTaskRequest(
            identifier: PairingController.taskIdentifier,
            title: "AltLoad",
            subtitle: "Waiting for a device to connect…")
        request.strategy = .queue

        do {
            try BGTaskScheduler.shared.submit(request)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self, !self.pairingStarted, !self.cancelRequested else { return }
                self.runPairing(task: nil)
            }
        } catch {
            runPairing(task: nil)
        }
    }

    @available(iOS 26, *)
    private func runPairing(task: BGContinuedProcessingTask?) {
        guard !pairingStarted else { return }
        pairingStarted = true
        taskFinished = false
        bgTask = task

        task?.progress.totalUnitCount = 100
        task?.progress.completedUnitCount = 5
        if let task { showProgress(of: task) }
        task?.expirationHandler = { [weak self] in
            guard let self else { return }
            // iOS ends tasks that seem stuck, and waiting for the user looks like that. The
            // silent audio or location keeps AltLoad running without it.
            if self.keepAliveAudio || self.keepAliveLocation, self.isRunning {
                AppLog.shared.info(.pairing, "iOS ended the background task; still waiting")
                self.finishTask(success: false)
                return
            }
            self.keepAlive.stopAll()
            altload_cancel_host()
            self.finishTask(success: false)
            PairingLiveActivity.shared.finish(success: false)
            if self.isRunning {
                self.phase = .failed(String(localized: "Background time expired before a device connected. Tap Pair to try again."))
            }
        }

        let bind = bindAddress
        let name = hostName
        let outPath = PairingPaths.temporaryPath()
        let ctxBits = UInt(bitPattern: Unmanaged.passRetained(self).toOpaque())

        DispatchQueue.global(qos: .userInitiated).async {
            let ctx = UnsafeMutableRawPointer(bitPattern: ctxBits)
            var result = AltLoadResult()
            let rc = bind.withCString { bindC in
                name.withCString { nameC in
                    "Mac17,7".withCString { modelC in
                        outPath.withCString { outC in
                            altload_run_host(
                                bindC, 0, nameC, modelC, outC,
                                readyCallback, pinCallback, ctx, &result)
                        }
                    }
                }
            }
            let raw = Self.rawOutcome(rc: rc, result: result, fallback: String(localized: "Pairing failed"))
            altload_result_free(&result)
            let notes = altload_pairing_notes().map { raw in
                defer { altload_string_free(raw) }
                return String(cString: raw)
            } ?? ""
            if let ctx = ctx { Unmanaged<PairingController>.fromOpaque(ctx).release() }

            DispatchQueue.main.async {
                self.stopAdvertising()
                self.keepAlive.stopAll()
                self.pairingStarted = false
                for note in notes.split(separator: "\n") { AppLog.shared.info(.pairing, String(note)) }
                self.phase = self.cancelRequested ? .idle : self.finalize(raw)
                let succeeded: Bool
                if case .success = self.phase { succeeded = true } else { succeeded = false }
                if succeeded {
                    self.bgTask?.progress.completedUnitCount = 100
                    self.postReturnNotification()
                }
                PairingLiveActivity.shared.finish(success: succeeded)
                self.finishTask(success: succeeded)
            }
        }
    }

    /// A task whose progress stands still is ended early, so it creeps up while waiting.
    @available(iOS 26, *)
    private func showProgress(of task: BGContinuedProcessingTask) {
        Task { @MainActor [weak self, weak task] in
            while let self, let task, self.bgTask === task, self.pairingStarted {
                if case .waiting = self.phase, task.progress.completedUnitCount < 45 { task.progress.completedUnitCount += 1 }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private nonisolated static func rawOutcome(rc: Int32, result: AltLoadResult, fallback: String) -> RawOutcome {
        if rc == 0 {
            return .paired(
                name: cString(result.device_name),
                model: cString(result.device_model),
                udid: cString(result.device_udid),
                path: cString(result.pairing_file_path))
        }
        let message = cString(result.error)
        return .failed(message.isEmpty ? "\(fallback) (code \(rc))" : message)
    }

    private func finalize(_ raw: RawOutcome) -> Phase {
        switch raw {
        case .failed(let message):
            return .failed(message)
        case .paired(let name, let model, let udid, let path):
            do {
                let saved = try store.save(fromTemporaryPath: path, name: name, model: model, udid: udid, forThisDevice: !forAnotherDevice)
                return .success(saved)
            } catch {
                return .failed(String(localized: "Paired, but the pairing file couldn't be saved: \(error.localizedDescription)"))
            }
        }
    }

    private func finishTask(success: Bool) {
        guard !taskFinished else { return }
        taskFinished = true
        if #available(iOS 26, *) { bgTask?.setTaskCompleted(success: success) }
        bgTaskObject = nil
    }

    fileprivate func startAdvertising(serviceID: String, port: Int32, txt: [String: Data]) {
        // The core says it's ready again when a code was used up or it changed identity.
        if advertised != nil {
            tapAgain = true
            if case .showPin = phase {
                phase = .waiting
                PairingLiveActivity.shared.waitAgain()
            }
        }
        guard advertised != serviceID else { return }
        stopAdvertising()
        advertised = serviceID
        guard !loopback else { return }
        let service = NetService(
            domain: "",
            type: "_remotepairing-pairable-host._tcp.",
            name: serviceID,
            port: port)
        service.setTXTRecord(NetService.data(fromTXTRecord: txt))
        service.publish()
        netService = service
    }

    fileprivate func presentPin(_ pin: String) {
        tapAgain = false
        phase = .showPin(pin)
        PairingLiveActivity.shared.show(code: pin)
        if #available(iOS 26, *) {
            bgTask?.progress.completedUnitCount = 50
            bgTask?.updateTitle(String(localized: "AltLoad"), subtitle: String(localized: "Enter code \(pin) on this device"))
        }
        if keepAliveAudio || keepAliveLocation {
            notify(id: "altload.pin",
                   title: String(localized: "AltLoad pairing code"),
                   body: String(localized: "Enter \(pin) on this device to pair."))
        }
    }

    private func stopAdvertising() {
        netService?.stop()
        netService = nil
        advertised = nil
    }

    private func postReturnNotification() {
        notify(id: "altload.done",
               title: String(localized: "Pairing complete"),
               body: String(localized: "Return to AltLoad to export the pairing file."))
    }

    private func notify(id: String, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    private static let localNetworkMessage =
        String(localized: "Local Network permission is required. Enable it in Settings › AltLoad › Local Network, then try again.")
}

// MARK: - C callbacks

private let readyCallback: AltLoadReadyCb = { ctx, serviceID, port, keys, vals, count in
    guard let ctx = ctx, let serviceID = serviceID else { return }
    let controller = Unmanaged<PairingController>.fromOpaque(ctx).takeUnretainedValue()
    let id = String(cString: serviceID)

    var txt: [String: Data] = [:]
    if let keys = keys, let vals = vals {
        for i in 0..<Int(count) {
            guard let k = keys[i], let v = vals[i] else { continue }
            txt[String(cString: k)] = Data(String(cString: v).utf8)
        }
    }

    DispatchQueue.main.async {
        controller.startAdvertising(serviceID: id, port: Int32(port), txt: txt)
    }
}

private let pinCallback: AltLoadPinCb = { pin, ctx in
    guard let ctx = ctx, let pin = pin else { return }
    let controller = Unmanaged<PairingController>.fromOpaque(ctx).takeUnretainedValue()
    let pinString = String(cString: pin)
    DispatchQueue.main.async {
        controller.presentPin(pinString)
    }
}

private func cString(_ ptr: UnsafeMutablePointer<CChar>?) -> String {
    guard let ptr = ptr else { return "" }
    return String(cString: ptr)
}
