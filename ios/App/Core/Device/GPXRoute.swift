import CoreLocation
import Foundation

/// The points of a route file: GPX (tracks, else routes, else waypoints), KML, GeoJSON,
/// or a text, CSV or JSON file with a latitude and a longitude per point.
struct GPXRoute {
    let points: [CLLocationCoordinate2D]

    init?(data: Data) {
        points = Self.xmlPoints(data) ?? Self.jsonPoints(data) ?? Self.textPoints(data) ?? []
        guard points.count > 1 else { return nil }
    }

    private static func xmlPoints(_ data: Data) -> [CLLocationCoordinate2D]? {
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse() else { return nil }
        return [reader.track, reader.route, reader.line, reader.waypoints].first { $0.count > 1 }
    }

    private static func point(_ latitude: Double, _ longitude: Double) -> CLLocationCoordinate2D? {
        let point = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        return CLLocationCoordinate2DIsValid(point) ? point : nil
    }

    private static func jsonPoints(_ data: Data) -> [CLLocationCoordinate2D]? {
        guard let json = try? JSONSerialization.jsonObject(with: data) else { return nil }
        let found = collect(json)
        return found.count > 1 ? found : nil
    }

    /// GeoJSON puts the longitude first in its "coordinates"; anything else names them.
    private static func collect(_ value: Any) -> [CLLocationCoordinate2D] {
        if let object = value as? [String: Any] {
            if let coordinates = object["coordinates"] { return geoJSON(coordinates) }
            func number(_ names: [String]) -> Double? {
                names.lazy.compactMap { name in
                    (object[name] as? NSNumber)?.doubleValue ?? (object[name] as? String).flatMap(Double.init)
                }.first
            }
            if let lat = number(["latitude", "lat"]), let lon = number(["longitude", "lon", "lng", "long"]) {
                return [point(lat, lon)].compactMap { $0 }
            }
            for name in ["features", "geometry", "geometries", "points", "route", "locations", "track"] {
                if let inner = object[name] {
                    let found = collect(inner)
                    if !found.isEmpty { return found }
                }
            }
            return []
        }
        if let pair = value as? [NSNumber], pair.count >= 2 {
            return [point(pair[0].doubleValue, pair[1].doubleValue)].compactMap { $0 }
        }
        return (value as? [Any])?.flatMap(collect) ?? []
    }

    private static func geoJSON(_ value: Any) -> [CLLocationCoordinate2D] {
        if let pair = value as? [NSNumber] {
            return pair.count >= 2 ? [point(pair[1].doubleValue, pair[0].doubleValue)].compactMap { $0 } : []
        }
        return (value as? [Any])?.flatMap(geoJSON) ?? []
    }

    private static func textPoints(_ data: Data) -> [CLLocationCoordinate2D]? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let found = text.split(whereSeparator: \.isNewline).compactMap { line -> CLLocationCoordinate2D? in
            let numbers = line.split(whereSeparator: { ",;\t ".contains($0) }).compactMap { Double($0) }
            return numbers.count >= 2 ? point(numbers[0], numbers[1]) : nil
        }
        return found.count > 1 ? found : nil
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
        /// KML: a line's coordinates, or a track's points.
        var line: [CLLocationCoordinate2D] = []
        private var text: String?

        func parser(_ parser: XMLParser, foundCharacters string: String) { text? += string }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            guard let text else { return }
            self.text = nil
            if name == "gx:coord" {
                add(text.split(separator: " "))
            } else {
                text.split(whereSeparator: \.isWhitespace).forEach { add($0.split(separator: ",")) }
            }
        }

        private func add(_ parts: [Substring]) {
            let numbers = parts.compactMap { Double($0) }
            guard numbers.count >= 2 else { return }
            let point = CLLocationCoordinate2D(latitude: numbers[1], longitude: numbers[0])
            if CLLocationCoordinate2DIsValid(point) { line.append(point) }
        }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            if name == "coordinates" || name == "gx:coord" { text = "" }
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
        // Siri knows the places by name.
        AltLoadShortcuts.updateAppShortcutParameters()
    }
}
