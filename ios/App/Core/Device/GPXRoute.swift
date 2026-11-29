import CoreLocation
import Foundation

/// The points of a GPX file: its tracks, else its routes, else its waypoints.
struct GPXRoute {
    let points: [CLLocationCoordinate2D]

    init?(data: Data) {
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse() else { return nil }
        points = [reader.track, reader.route, reader.waypoints].first { $0.count > 1 } ?? []
        guard points.count > 1 else { return nil }
    }

    init(points: [CLLocationCoordinate2D]) { self.points = points }

    /// Length in metres.
    var length: CLLocationDistance {
        zip(points, points.dropFirst()).reduce(0) { $0 + Self.distance($1.0, $1.1) }
    }

    /// Where someone is after going `distance` metres along the route.
    func position(after distance: CLLocationDistance) -> CLLocationCoordinate2D {
        var left = max(0, distance)
        for (a, b) in zip(points, points.dropFirst()) {
            let step = Self.distance(a, b)
            if left <= step, step > 0 {
                let t = left / step
                return CLLocationCoordinate2D(
                    latitude: a.latitude + (b.latitude - a.latitude) * t,
                    longitude: a.longitude + (b.longitude - a.longitude) * t)
            }
            left -= step
        }
        return points[points.count - 1]
    }

    private static func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var track: [CLLocationCoordinate2D] = []
        var route: [CLLocationCoordinate2D] = []
        var waypoints: [CLLocationCoordinate2D] = []

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            guard let lat = attributes["lat"].flatMap(Double.init), let lon = attributes["lon"].flatMap(Double.init) else { return }
            let point = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            guard CLLocationCoordinate2DIsValid(point) else { return }
            switch name {
            case "trkpt": track.append(point)
            case "rtept": route.append(point)
            case "wpt": waypoints.append(point)
            default: break
            }
        }
    }
}

/// A spot saved in Tools › Location.
struct SavedPlace: Codable, Identifiable, Hashable {
    var id = UUID()
    let name: String
    let latitude: Double
    let longitude: Double

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }

    private static let key = "location.places"

    static func load() -> [SavedPlace] {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([SavedPlace].self, from: $0) } ?? []
    }

    static func save(_ places: [SavedPlace]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(places), forKey: key)
    }
}
