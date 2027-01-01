import Foundation

/// The errors people run into most, with what they mean and what helps.
struct ErrorHelp: Identifiable {
    let id: String
    /// Any of these in a message means this error.
    let signs: [String]
    let title: String
    let steps: String

    static func matching(_ message: String) -> ErrorHelp? {
        all.first { $0.signs.contains { message.localizedCaseInsensitiveContains($0) } }
    }

    /// The more specific ones first.
    static var all: [ErrorHelp] {
        [
            ErrorHelp(id: "0xe8008021", signs: ["0xe8008021", "maximum number of installed apps", "MaximumNumberOfApps", "reached the maximum number of apps"],
                      title: String(localized: "Too many apps"),
                      steps: String(localized: "A free Apple ID can have 3 apps on an iPhone at once, AltLoad included if it's signed with one. Deactivate an app you don't need right now. AltLoad keeps its data.")),
            ErrorHelp(id: "9401", signs: ["maximum App ID limit", "maximum number of App IDs", "App ID limit", "available app IDs", "9120"],
                      title: String(localized: "No App IDs left"),
                      steps: String(localized: "A free Apple ID can register 10 App IDs a week, and every extension in an app uses one. In Advanced Options, choose Keep, Use Main Profile or Remove Extensions, or wait until the oldest one expires. Tools › Developer Portal shows when.")),
            ErrorHelp(id: "7460", signs: ["7460", "already have a current", "maximum number of certificates"],
                      title: String(localized: "Too many certificates"),
                      steps: String(localized: "Another app made a certificate with this Apple ID. Use that one, by importing its .p12 or asking SideStore for it, or revoke it in Tools › Developer Portal. Apps signed with a revoked certificate have to be signed again.")),
            ErrorHelp(id: "1102", signs: ["Developer error 1102"],
                      title: String(localized: "The Apple ID's owner is too young"),
                      steps: String(localized: "Apple doesn't let this Apple ID sign apps because of its owner's age. Sign in with another Apple ID, such as a parent's.")),
            ErrorHelp(id: "2160", signs: ["Developer error 2160"],
                      title: String(localized: "The email isn't verified"),
                      steps: String(localized: "Apple doesn't let an Apple ID sign apps until its email address is verified. Sign in at account.apple.com, verify it there, then try again.")),
            ErrorHelp(id: "0xe8008015", signs: ["0xe8008015", "0xe800801a", "valid provisioning profile"],
                      title: String(localized: "The profile doesn't fit"),
                      steps: String(localized: "The profile doesn't cover this iPhone or this app. Choose Sign and Install Again. For an imported certificate, check that its profile includes this iPhone and matches the bundle ID.")),
            ErrorHelp(id: "0xe8008018", signs: ["0xe8008018"],
                      title: String(localized: "Certificate revoked"),
                      steps: String(localized: "Apple revoked the certificate this app was signed with, so iOS won't install it. AltLoad can't change that. Choose another certificate, or sign the app with your Apple ID.")),
            ErrorHelp(id: "0xe8008001", signs: ["0xe8008001", "0xe8008016", "0xe800801c", "failed to verify code signature", "ApplicationVerificationFailed"],
                      title: String(localized: "iOS doesn't accept the signature"),
                      steps: String(localized: "Something in the app isn't signed the way iOS wants. Try Remove Extensions in Advanced Options, and turn off changes made in Customize. If only one IPA does this, download it again.")),
            ErrorHelp(id: "MismatchedApplicationIdentifierEntitlement", signs: ["MismatchedApplicationIdentifier", "application-identifier entitlement", "MismatchedBundle"],
                      title: String(localized: "Another copy is in the way"),
                      steps: String(localized: "The app is already installed with another Apple ID or certificate, and iOS won't replace it. Delete that copy first. Its data goes with it, so back it up if you can.")),
            ErrorHelp(id: "DeviceOSVersionTooLow", signs: ["DeviceOSVersionTooLow", "MinimumOSVersion", "requires a newer version of iOS"],
                      title: String(localized: "Your iOS is too old for it"),
                      steps: String(localized: "Pick an older version of the app, or update iOS. Customize can change the version it asks for, but the app may crash.")),
            ErrorHelp(id: "503", signs: ["(503)", "too many requests", "(429)"],
                      title: String(localized: "Apple is busy"),
                      steps: String(localized: "Apple turns sign-ins away for a while when there are too many. Wait 10 to 20 minutes before trying again. Trying often makes it last longer.")),
            // PASSWORD_OR_ANISETTE in sign_in.rs. It mentions a wrong password, but Apple gives
            // the same answer for anisette data, so it can't be called one.
            ErrorHelp(id: "refused", signs: ["Apple turned down the sign-in. It answers"],
                      title: String(localized: "Apple refused the sign-in"),
                      steps: String(localized: "Type your normal password, not an app-specific one. If you're sure it's right, sign in at account.apple.com once, then try again here.")),
            ErrorHelp(id: "-22406", signs: ["-22406", "-20101", "password is incorrect", "wrong password"],
                      title: String(localized: "Wrong Apple ID or password"),
                      steps: String(localized: "Type your normal password, not an app-specific one. If you're sure it's right, sign in at account.apple.com once, then try again here.")),
            ErrorHelp(id: "-45061", signs: ["-29004", "-45061", "-45054", "-80045", "-22410", "anisette"],
                      title: String(localized: "Apple refused the sign-in data"),
                      steps: String(localized: "Switch to another server in Settings › Anisette, then try again in a few minutes. If that doesn't help, tap Reset Anisette Data there. This isn't about your password.")),
            ErrorHelp(id: "-20209", signs: ["-20209", "is locked", "has been locked"],
                      title: String(localized: "The Apple ID is locked"),
                      steps: String(localized: "Unlock it at iforgot.apple.com. AltLoad deleted the saved password so it isn't sent again.")),
            ErrorHelp(id: "pairing", signs: ["no longer accepts the pairing file", "InvalidHostID", "pair-verify"],
                      title: String(localized: "The pairing doesn't work any more"),
                      steps: String(localized: "iOS forgets pairings after an update or a reset of Location & Privacy. Pair again in Tools › Pair.")),
            ErrorHelp(id: "tunnel", signs: ["Couldn't open a tunnel", "Connection refused", "nothing answered", "Broken pipe", "Connection reset"],
                      title: String(localized: "AltLoad can't reach this iPhone"),
                      steps: String(localized: "Check that the AltLoad tunnel is on in WireGuard, and that no other VPN is. Join Wi-Fi if you're on mobile data. Settings › Fix My Connection checks all of it.")),
            ErrorHelp(id: "developer-mode", signs: ["Developer Mode"],
                      title: String(localized: "Developer Mode is off"),
                      steps: String(localized: "Turn it on in iOS Settings › Privacy & Security › Developer Mode. The iPhone restarts.")),
            ErrorHelp(id: "disk-image", signs: ["Developer Disk Image"],
                      title: String(localized: "The Developer Disk Image is missing"),
                      steps: String(localized: "JIT, location and opening apps need it. AltLoad downloads it by itself, so check your internet connection and try again. After an iOS update, restart the iPhone first.")),
            ErrorHelp(id: "space", signs: ["No space left", "InsufficientStorage", "not enough space"],
                      title: String(localized: "Not enough space"),
                      steps: String(localized: "An install needs about three times the app's size for a moment. Delete unused IPAs in Settings › Downloaded IPAs, or free up space in iOS Settings.")),
        ]
    }
}
