import AudioToolbox
import Foundation

/// Short sounds for how an install went. Off until turned on in Settings › Appearance, and
/// quiet when the iPhone is on silent.
@MainActor
enum Sounds: String {
    case done, failed, attention

    static let key = "appearance.sounds"
    private static var loaded: [Sounds: SystemSoundID] = [:]

    func play() {
        guard UserDefaults.standard.bool(forKey: Self.key) else { return }
        if Self.loaded[self] == nil, let file = Bundle.main.url(forResource: rawValue, withExtension: "wav") {
            var sound: SystemSoundID = 0
            if AudioServicesCreateSystemSoundID(file as CFURL, &sound) == kAudioServicesNoError { Self.loaded[self] = sound }
        }
        if let sound = Self.loaded[self] { AudioServicesPlaySystemSound(sound) }
    }
}
