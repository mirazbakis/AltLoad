import SwiftUI
import UIKit

/// App icons for the app menu, already rounded: a menu shows a UIImage as it is.
@MainActor
final class StoreMenuIcons: ObservableObject {
    static let shared = StoreMenuIcons()
    @Published private(set) var images: [StoreApp: UIImage] = [:]

    func load(_ items: [(URL?, StoreApp)]) async {
        for (url, store) in items where images[store] == nil {
            guard let url, let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data) else { continue }
            images[store] = Self.rounded(image, side: 30)
        }
    }

    private static func rounded(_ image: UIImage, side: CGFloat) -> UIImage {
        let rect = CGRect(x: 0, y: 0, width: side, height: side)
        return UIGraphicsImageRenderer(size: rect.size).image { _ in
            UIBezierPath(roundedRect: rect, cornerRadius: side * 0.225).addClip()
            image.draw(in: rect)
        }.withRenderingMode(.alwaysOriginal)
    }
}
