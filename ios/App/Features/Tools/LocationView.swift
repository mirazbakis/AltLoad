import MapKit
import SwiftUI
import UniformTypeIdentifiers

/// Tools › Location: pick a spot on the map and this iPhone reports it as its
/// location until you stop. Uses the developer location simulation, so every app sees it.
struct LocationView: View {
    @ObservedObject private var spoofer = LocationSpoofer.shared
    @ObservedObject private var pairings = PairingStore.shared

    @State private var position: MapCameraPosition = .automatic
    @State private var pin: CLLocationCoordinate2D?
    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var places = SavedPlace.load()
    @State private var route: GPXRoute?
    @State private var speed = 5.0
    @State private var showRouteImporter = false
    @State private var naming = false
    @State private var placeName = ""
    @State private var importError: String?
    @State private var planning = false
    /// Places the next planned route goes through, in order.
    @State private var stops: [CLLocationCoordinate2D] = []
    @State private var renaming: SavedPlace?
    @AppStorage("location.routeEnd") private var routeEnd: LocationSpoofer.RouteEnd = .stay
    @AppStorage(LocationSpoofer.driftKey) private var drift = false

    var body: some View {
        ZStack(alignment: .bottom) {
            MapReader { proxy in
                Map(position: $position) {
                    if let pin {
                        Marker(String(localized: "Simulated"), systemImage: "location.fill", coordinate: pin)
                            .tint(Aurora.accent)
                    }
                    ForEach(Array(stops.enumerated()), id: \.offset) { index, stop in
                        Marker("\(index + 1)", systemImage: "\(min(index + 1, 50)).circle.fill", coordinate: stop).tint(Aurora.ember)
                    }
                    if let route {
                        MapPolyline(coordinates: route.points).stroke(Aurora.accent, lineWidth: 4)
                    }
                    UserAnnotation()
                }
                .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
                .onTapGesture { point in
                    if let coordinate = proxy.convert(point, from: .local) { pin = coordinate }
                }
            }
            .ignoresSafeArea(edges: .bottom)

            controls
                .padding(16)
        }
        .navigationTitle(String(localized: "Location"))
        .toolbarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: String(localized: "Search for a place"))
        .searchSuggestions {
            ForEach(results, id: \.self) { item in
                Button {
                    choose(item)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name ?? String(localized: "Place"))
                        if let subtitle = item.subtitle {
                            Text(subtitle).font(.caption).foregroundStyle(Aurora.secondaryText)
                        }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if let pin {
                        Button(String(localized: "Save This Pin…"), systemImage: "star") {
                            placeName = String(format: "%.4f, %.4f", pin.latitude, pin.longitude)
                            naming = true
                        }
                    }
                    if let pin, let start = routeStart {
                        Menu(String(localized: "Route to This Pin"), systemImage: "arrow.triangle.turn.up.right.diamond") {
                            Button(String(localized: "On Foot"), systemImage: "figure.walk") { plan(from: start, to: pin, onFoot: true) }
                            Button(String(localized: "By Car"), systemImage: "car") { plan(from: start, to: pin, onFoot: false) }
                        }
                        .disabled(planning)
                    }
                    if let pin, stops.count < 20 {
                        Button(String(localized: "Add Pin as a Stop"), systemImage: "plus.circle") { stops.append(pin) }
                    }
                    if !stops.isEmpty {
                        Menu(String(localized: "Stops: \(stops.count)"), systemImage: "point.3.connected.trianglepath.dotted") {
                            if allStops.count > 1 {
                                Button(String(localized: "Plan on Foot"), systemImage: "figure.walk") { planStops(onFoot: true) }
                                Button(String(localized: "Plan by Car"), systemImage: "car") { planStops(onFoot: false) }
                            }
                            Button(String(localized: "Remove the Last Stop"), systemImage: "minus.circle") { stops.removeLast() }
                            Button(String(localized: "Remove All Stops"), systemImage: "trash", role: .destructive) { stops = [] }
                        }
                        .disabled(planning)
                    }
                    Button(String(localized: "Open Route File…"), systemImage: "point.topleft.down.to.point.bottomright.curvepath") {
                        showRouteImporter = true
                    }
                    if !places.isEmpty {
                        Section(String(localized: "Saved Places")) {
                            ForEach(places) { place in
                                Button(place.name, systemImage: "mappin") { show(place.coordinate) }
                            }
                        }
                        Menu(String(localized: "Rename a Place"), systemImage: "pencil") {
                            ForEach(places) { place in
                                Button(place.name) {
                                    placeName = place.name
                                    renaming = place
                                }
                            }
                        }
                        Menu(String(localized: "Remove a Place"), systemImage: "trash") {
                            ForEach(places) { place in
                                Button(place.name, role: .destructive) {
                                    places.removeAll { $0.id == place.id }
                                    SavedPlace.save(places)
                                }
                            }
                        }
                    }
                    Section {
                        Toggle(String(localized: "Move a Little, Like a Real Phone"), systemImage: "dot.radiowaves.left.and.right", isOn: $drift)
                        if spoofer.isRunning {
                            Menu(String(localized: "Stop by Itself"), systemImage: "timer") {
                                ForEach([15, 30, 60, 180, 480], id: \.self) { minutes in
                                    Button(Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide))) {
                                        spoofer.stop(after: Double(minutes) * 60)
                                    }
                                }
                                if spoofer.stopsAt != nil {
                                    Button(String(localized: "Don't Stop")) { spoofer.stop(after: nil) }
                                }
                            }
                        }
                    }
                } label: {
                    Label(String(localized: "Places and Routes"), systemImage: "star")
                }
            }
        }
        .filePicker(isPresented: $showRouteImporter, types: Self.gpxTypes, extensions: ["gpx", "kml", "geojson"]) { result in
            do { try openRoute(result.get()) } catch { importError = error.localizedDescription }
        }
        .alert(String(localized: "Name this place"), isPresented: $naming) {
            TextField(String(localized: "Name"), text: $placeName)
            Button(String(localized: "Save")) {
                guard let pin else { return }
                let name = placeName.trimmingCharacters(in: .whitespaces)
                places.append(SavedPlace(name: name.isEmpty ? String(localized: "Place") : name, latitude: pin.latitude, longitude: pin.longitude))
                SavedPlace.save(places)
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        }
        .alert(String(localized: "Rename Place"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(String(localized: "Name"), text: $placeName)
            Button(String(localized: "Save")) {
                let name = placeName.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty, let index = places.firstIndex(where: { $0.id == renaming?.id }) else { return }
                places[index].name = name
                SavedPlace.save(places)
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        }
        .alert(String(localized: "Couldn't open the route"), isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
            Button(String(localized: "OK")) { importError = nil }
        } message: {
            Text(importError ?? "")
        }
        .onSubmit(of: .search) { Task { await runSearch() } }
        .task(id: query) {
            try? await Task.sleep(for: .milliseconds(300))
            await runSearch()
        }
        .onAppear {
            if case .active(let coordinate) = spoofer.state {
                pin = coordinate
                position = .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 2000, longitudinalMeters: 2000))
            }
        }
    }

    private var controls: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                statusLine
                if let stopsAt = spoofer.stopsAt {
                    Text("Stops in \(stopsAt, style: .relative)").font(.footnote).foregroundStyle(Aurora.secondaryText)
                }
                if let pin {
                    InfoRow(title: "Pin", value: String(format: "%.5f, %.5f", pin.latitude, pin.longitude), monospaced: true)
                } else {
                    Text("Tap the map or search to drop a pin.")
                        .font(.footnote)
                        .foregroundStyle(Aurora.secondaryText)
                }
                if let route {
                    HStack {
                        Text(String(format: "%.1f km", route.length / 1000)).font(.footnote.monospacedDigit())
                        Slider(value: $speed, in: 3...120)
                        Text(String(format: "%.0f km/h", speed)).font(.footnote.monospacedDigit())
                    }
                    Picker(String(localized: "At the end"), selection: $routeEnd) {
                        ForEach(LocationSpoofer.RouteEnd.allCases) { Text($0.title).tag($0) }
                    }
                    .font(.footnote)
                    if spoofer.isDriving {
                        ProgressView(value: spoofer.routeProgress).tint(Aurora.accent)
                    }
                    HStack(spacing: 10) {
                        Button {
                            spoofer.drive(route, speed: speed / 3.6, end: routeEnd)
                        } label: {
                            Label(String(localized: "Drive Route"), systemImage: "car.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(AltLoadButtonStyle(prominent: false))
                        .disabled(pairings.selfPairing == nil)
                        if spoofer.isDriving {
                            Button {
                                spoofer.setPaused(!spoofer.isPaused)
                            } label: {
                                Label(spoofer.isPaused ? String(localized: "Go On") : String(localized: "Pause"),
                                      systemImage: spoofer.isPaused ? "play.fill" : "pause.fill").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(AltLoadButtonStyle(prominent: false))
                        }
                    }
                }
                HStack(spacing: 10) {
                    Button {
                        if let pin { spoofer.simulate(pin) }
                    } label: {
                        Label(spoofer.isRunning ? String(localized: "Move Here") : String(localized: "Simulate"), systemImage: "location.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(AltLoadButtonStyle())
                    .disabled(pin == nil || pairings.selfPairing == nil)

                    if spoofer.isRunning {
                        Button {
                            spoofer.stop()
                        } label: {
                            Label(String(localized: "Stop"), systemImage: "stop.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(AltLoadButtonStyle(prominent: false))
                    }
                }
            }
        }
        .frame(maxWidth: 560)
    }

    @ViewBuilder
    private var statusLine: some View {
        switch spoofer.state {
        case .idle:
            Label(pairings.selfPairing == nil ? String(localized: "Pair this iPhone first") : String(localized: "Using the real location"),
                  systemImage: "location")
                .font(.subheadline.weight(.semibold))
        case .starting(let stage):
            HStack(spacing: 10) {
                ProgressView()
                Text(stage).font(.subheadline)
            }
        case .active:
            Label(String(localized: "Simulating. Every app sees the pin."), systemImage: "location.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Aurora.success)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(Aurora.danger)
        }
    }

    /// GPX has no system type, so the extension's type comes with plain fallbacks.
    private static let gpxTypes: [UTType] = [
        UTType(filenameExtension: "gpx"),
        UTType(filenameExtension: "gpx", conformingTo: .xml),
        UTType(filenameExtension: "gpx", conformingTo: .data),
        UTType(filenameExtension: "kml", conformingTo: .data),
        UTType(filenameExtension: "geojson", conformingTo: .data),
    ].compactMap { $0 } + [.xml, .json, .commaSeparatedText, .plainText, .data]

    /// Where a planned route begins: the spot being simulated.
    private var routeStart: CLLocationCoordinate2D? {
        if case .active(let coordinate) = spoofer.state { return coordinate }
        return nil
    }

    private func plan(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D, onFoot: Bool) {
        planning = true
        Task {
            defer { planning = false }
            do {
                show(try await RoutePlanner.route(from: RoutePlanner.item(start), to: RoutePlanner.item(end), onFoot: onFoot), pin: end)
                speed = onFoot ? 5 : 50
            } catch {
                importError = error.localizedDescription
            }
        }
    }

    /// The stops, from the simulated spot if there is one.
    private var allStops: [CLLocationCoordinate2D] { (routeStart.map { [$0] } ?? []) + stops }

    private func planStops(onFoot: Bool) {
        let all = allStops
        planning = true
        Task {
            defer { planning = false }
            do {
                show(try await RoutePlanner.route(through: all, onFoot: onFoot), pin: all.last)
                speed = onFoot ? 5 : 50
            } catch {
                importError = error.localizedDescription
            }
        }
    }

    private func openRoute(_ url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let opened = GPXRoute(data: try Data(contentsOf: url)) else {
            importError = String(localized: "That file has no route AltLoad can read.")
            return
        }
        show(opened, pin: opened.points.first)
    }

    private func show(_ opened: GPXRoute, pin spot: CLLocationCoordinate2D?) {
        route = opened
        pin = spot
        let box = opened.points.map(MKMapPoint.init).reduce(MKMapRect.null) {
            $0.union(MKMapRect(origin: $1, size: MKMapSize(width: 1, height: 1)))
        }
        position = .rect(box.insetBy(dx: -box.width * 0.2 - 500, dy: -box.height * 0.2 - 500))
    }

    private func show(_ coordinate: CLLocationCoordinate2D) {
        pin = coordinate
        position = .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 2000, longitudinalMeters: 2000))
    }

    private func runSearch() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { results = []; return }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        results = (try? await MKLocalSearch(request: request).start().mapItems) ?? []
    }

    private func choose(_ item: MKMapItem) {
        let coordinate: CLLocationCoordinate2D
        if #available(iOS 26, *) {
            coordinate = item.location.coordinate
        } else {
            coordinate = item.placemark.coordinate
        }
        pin = coordinate
        position = .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 2000, longitudinalMeters: 2000))
        query = ""
        results = []
    }
}

private extension MKMapItem {
    /// A short address under the place's name.
    var subtitle: String? {
        if #available(iOS 26, *) {
            return address?.shortAddress
        }
        return placemark.title
    }
}
