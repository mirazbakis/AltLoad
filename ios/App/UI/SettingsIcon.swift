import ObjectiveC
import SwiftUI
import UniformTypeIdentifiers

/// The icon in front of a Settings row: iOS's own, drawn by this iPhone, so it looks like
/// the one in the Settings app of whatever iOS it runs. Where iOS doesn't have it, a white
/// symbol on a coloured square takes its place.
struct SettingsIcon: View {
    /// iOS's name for the icon, as in "com.apple.graphic-icon.vpn".
    let system: String
    let symbol: String
    let color: Color

    init(_ system: String, symbol: String, color: Color) {
        self.system = system
        self.symbol = symbol
        self.color = color
    }

    var body: some View {
        Group {
            if let image = SystemIcon.image(system) {
                Image(uiImage: image).resizable().interpolation(.high)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(color.gradient, in: .rect(cornerRadius: 7, style: .continuous))
            }
        }
        .frame(width: 30, height: 30)
        .accessibilityHidden(true)
    }
}

/// Asks iOS's icon service for an icon. It isn't public API, so everything is looked up by
/// name and checked first: when anything is missing there's no icon, and nothing else breaks.
@MainActor
private enum SystemIcon {
    private static var cache: [String: UIImage?] = [:]

    static func image(_ name: String) -> UIImage? {
        if let known = cache[name] { return known }
        let image = draw("com.apple.graphic-icon.\(name)")
        cache[name] = .some(image)
        return image
    }

    private static func draw(_ type: String) -> UIImage? {
        // For a name it doesn't know, iOS draws a blank document.
        guard UTType(type) != nil,
              dlopen("/System/Library/PrivateFrameworks/IconServices.framework/IconServices", RTLD_LAZY) != nil,
              let iconClass = NSClassFromString("ISIcon"), let sizeClass = NSClassFromString("ISImageDescriptor") else { return nil }
        let initIcon = NSSelectorFromString("initWithType:")
        let initSize = NSSelectorFromString("initWithSize:scale:")
        let prepare = NSSelectorFromString("prepareImageForDescriptor:")
        let cgImage = NSSelectorFromString("CGImage")
        guard class_getInstanceMethod(iconClass, prepare) != nil,
              let makeSize = class_getInstanceMethod(sizeClass, initSize) else { return nil }

        let alloc = NSSelectorFromString("alloc")
        guard let blankIcon = (iconClass as AnyObject).perform(alloc)?.takeUnretainedValue(),
              // alloc gives a stand-in of another class, which is the one that has this.
              blankIcon.responds(to: initIcon),
              let icon = blankIcon.perform(initIcon, with: type)?.takeUnretainedValue(),
              let blankSize = (sizeClass as AnyObject).perform(alloc)?.takeUnretainedValue() else { return nil }
        // Takes numbers, which perform(_:) can't pass on.
        typealias InitSize = @convention(c) (AnyObject, Selector, CGSize, CGFloat) -> AnyObject?
        let call = unsafeBitCast(method_getImplementation(makeSize), to: InitSize.self)
        guard let size = call(blankSize, initSize, CGSize(width: 60, height: 60), 3),
              let drawn = icon.perform(prepare, with: size)?.takeUnretainedValue(), drawn.responds(to: cgImage),
              let result = drawn.perform(cgImage)?.takeUnretainedValue(), CFGetTypeID(result) == CGImage.typeID else { return nil }
        return UIImage(cgImage: result as! CGImage, scale: 3, orientation: .up)
    }
}
