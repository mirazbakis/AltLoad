import MapKit

/// Plans a route along the roads with Apple Maps.
enum RoutePlanner {
    static func route(from: MKMapItem, to: MKMapItem, onFoot: Bool) async throws -> GPXRoute {
        let request = MKDirections.Request()
        request.source = from
        request.destination = to
        request.transportType = onFoot ? .walking : .automobile
        guard let line = try await MKDirections(request: request).calculate().routes.first?.polyline, line.pointCount > 1 else { throw NoRoute() }
        var points = [CLLocationCoordinate2D](repeating: .init(), count: line.pointCount)
        line.getCoordinates(&points, range: NSRange(location: 0, length: line.pointCount))
        return GPXRoute(points: points)
    }

    /// One route through every stop, in order.
    static func route(through stops: [CLLocationCoordinate2D], onFoot: Bool) async throws -> GPXRoute {
        var points: [CLLocationCoordinate2D] = []
        for (from, to) in zip(stops, stops.dropFirst()) {
            points += try await route(from: item(from), to: item(to), onFoot: onFoot).points
        }
        guard points.count > 1 else { throw NoRoute() }
        return GPXRoute(points: points)
    }

    static func item(_ coordinate: CLLocationCoordinate2D) -> MKMapItem {
        MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
    }

    struct NoRoute: LocalizedError {
        var errorDescription: String? { String(localized: "There's no route between those places.") }
    }
}
