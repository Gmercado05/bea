import AppKit
import CoreLocation
import MapKit

/// Native map for location and ordinary walking directions. Demo safety data stays in Flask.
final class LiveLocationViewController: NSViewController, CLLocationManagerDelegate, MKMapViewDelegate {
    private static let ink = NSColor(srgbRed: 1, green: 0.953, blue: 0.937, alpha: 1)
    private static let coral = NSColor(srgbRed: 1, green: 0.604, blue: 0.525, alpha: 1)
    private static let mint = NSColor(srgbRed: 0.57, green: 0.92, blue: 0.79, alpha: 1)
    private static let muted = NSColor(srgbRed: 0.76, green: 0.69, blue: 0.81, alpha: 1)
    private static let line = NSColor(srgbRed: 0.32, green: 0.24, blue: 0.38, alpha: 1)
    private static let background = NSColor(srgbRed: 0.09, green: 0.06, blue: 0.14, alpha: 1)
    private static let panel = NSColor(srgbRed: 0.14, green: 0.10, blue: 0.20, alpha: 1)

    private static let ucrWestEntrance = CLLocationCoordinate2D(latitude: 33.97504, longitude: -117.33316)
    private static let ucrBellTower = CLLocationCoordinate2D(latitude: 33.97371, longitude: -117.32813)

    private let map = MKMapView()
    private let destinationField = NSTextField()
    private let status = NSTextField(wrappingLabelWithString: "Use your Mac’s location or preview a route on campus.")
    private let progress = NSProgressIndicator()
    private lazy var routeButton = makeButton("Get walking route", action: #selector(getWalkingRoute))
    private lazy var locationButton = makeButton("Use my location", action: #selector(useLocation))
    private lazy var campusButton = makeButton("Preview UCR route", action: #selector(previewCampus))

    private var position: CLLocation?
    private var manager: CLLocationManager?
    private var requestedLocation = false
    private var search: MKLocalSearch?
    private var directions: MKDirections?
    private var timeout: Timer?
    private var requestID = 0
    private var pending = false

    override func loadView() {
        let root = NSView()
        root.appearance = NSAppearance(named: .darkAqua)
        root.wantsLayer = true
        root.layer?.backgroundColor = Self.background.cgColor
        view = root

        let eyebrow = label("APPLE MAPS · LIVE", size: 12, color: Self.coral, weight: .semibold)
        let title = label("Live location", size: 39, color: Self.ink, weight: .regular)
        title.font = NSFont(name: "Georgia", size: 39) ?? title.font
        let subtitle = label("Find your current location and get walking directions.", size: 15)
        let heading = stack([eyebrow, title, subtitle], spacing: 4)

        let panel = NSView()
        panel.translatesAutoresizingMaskIntoConstraints = false
        panel.wantsLayer = true
        panel.layer?.backgroundColor = Self.panel.cgColor
        panel.layer?.borderColor = Self.line.cgColor
        panel.layer?.borderWidth = 1
        panel.layer?.cornerRadius = 14

        let toolsTitle = label("Plan a live walk", size: 20, color: Self.ink, weight: .semibold)
        let destinationLabel = label("Destination", size: 13, color: Self.ink, weight: .semibold)
        destinationField.placeholderString = "Address or place name"
        destinationField.font = .systemFont(ofSize: 14)
        destinationField.controlSize = .large
        destinationField.target = self
        destinationField.action = #selector(getWalkingRoute)
        destinationField.setAccessibilityLabel("Walking destination")
        destinationField.isEnabled = false
        routeButton.isEnabled = false

        let destination = stack([destinationLabel, destinationField, routeButton], spacing: 6, fill: true)
        let campusNote = label("Try a campus route without using your location.", size: 13)
        let campus = stack([campusNote, campusButton], spacing: 7, fill: true)
        let tools = stack([toolsTitle, locationButton, destination, divider(), campus], spacing: 10, fill: true)

        status.textColor = Self.ink
        status.font = .systemFont(ofSize: 13)
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        progress.style = .spinning
        progress.controlSize = .small
        progress.isDisplayedWhenStopped = false
        let statusRow = NSStackView(views: [progress, status])
        statusRow.alignment = .top
        statusRow.spacing = 7
        let footnote = label("Safety ratings are available in Investor Demo.", size: 12)
        let footer = stack([divider(), statusRow, footnote], spacing: 9, fill: true)
        panel.addSubview(tools)
        panel.addSubview(footer)

        map.translatesAutoresizingMaskIntoConstraints = false
        map.wantsLayer = true
        map.layer?.cornerRadius = 14
        map.layer?.masksToBounds = true
        map.delegate = self
        map.showsCompass = true
        map.showsZoomControls = true
        map.showsScale = true
        map.setAccessibilityLabel("Live Apple map")
        showCampusRegion()

        for item in [heading, panel, map] { root.addSubview(item) }
        NSLayoutConstraint.activate([
            heading.topAnchor.constraint(equalTo: root.topAnchor, constant: 17),
            heading.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            heading.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -24),
            panel.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 14),
            panel.leadingAnchor.constraint(equalTo: heading.leadingAnchor),
            panel.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -17),
            panel.widthAnchor.constraint(equalToConstant: 281),
            map.topAnchor.constraint(equalTo: panel.topAnchor),
            map.bottomAnchor.constraint(equalTo: panel.bottomAnchor),
            map.leadingAnchor.constraint(equalTo: panel.trailingAnchor, constant: 14),
            map.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
            tools.topAnchor.constraint(equalTo: panel.topAnchor, constant: 14),
            tools.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 15),
            tools.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -15),
            footer.topAnchor.constraint(greaterThanOrEqualTo: tools.bottomAnchor, constant: 10),
            footer.leadingAnchor.constraint(equalTo: tools.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: tools.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -13),
        ])
    }

    private func makeButton(_ title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        button.controlSize = .large
        button.font = .systemFont(ofSize: 13, weight: .medium)
        return button
    }

    private func label(_ title: String, size: CGFloat, color: NSColor = LiveLocationViewController.muted,
                       weight: NSFont.Weight = .regular) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: title)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.textColor = color
        return field
    }

    private func stack(_ views: [NSView], spacing: CGFloat, fill: Bool = false) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        if fill {
            for item in views {
                item.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            }
        }
        return stack
    }

    private func divider() -> NSView {
        let line = NSView()
        line.translatesAutoresizingMaskIntoConstraints = false
        line.wantsLayer = true
        line.layer?.backgroundColor = Self.line.cgColor
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return line
    }

    private func showCampusRegion() {
        map.setRegion(MKCoordinateRegion(center: Self.ucrBellTower, latitudinalMeters: 1400,
                                         longitudinalMeters: 1500), animated: false)
    }

    private func beginRequest(_ message: String, timeoutMessage: String) -> Int {
        cancelRequests()
        let id = requestID
        pending = true
        updateControls()
        setStatus(message)
        timeout = Timer.scheduledTimer(withTimeInterval: 20, repeats: false) { [weak self] _ in
            guard let self = self, self.requestID == id else { return }
            self.completeRequest(timeoutMessage)
        }
        return id
    }

    private func cancelRequests() {
        requestID += 1
        timeout?.invalidate()
        timeout = nil
        manager?.delegate = nil
        manager?.stopUpdatingLocation()
        manager = nil
        requestedLocation = false
        search?.cancel()
        search = nil
        directions?.cancel()
        directions = nil
        pending = false
    }

    private func completeRequest(_ message: String) {
        cancelRequests()
        updateControls()
        setStatus(message)
    }

    /// Called by the desktop shell when returning to the campus demo.
    func stopRequests() {
        cancelRequests()
        guard isViewLoaded else { return }
        position = nil
        destinationField.stringValue = ""
        clearMap()
        showCampusRegion()
        updateControls()
        setStatus("Use your Mac’s location or preview a route on campus.")
    }

    private func setStatus(_ text: String) {
        status.stringValue = text
        NSAccessibility.post(element: status, notification: .titleChanged)
    }

    private func updateControls() {
        if pending {
            progress.startAnimation(nil)
        } else {
            progress.stopAnimation(nil)
        }
        locationButton.isEnabled = !pending
        routeButton.isEnabled = !pending && position != nil
        destinationField.isEnabled = position != nil
    }

    @objc private func useLocation() {
        guard !pending else { return }
        position = nil
        clearMap()
        _ = beginRequest("Finding your location…",
                         timeoutMessage: "Location timed out. Check Location Services or try the UCR preview.")
        let manager = CLLocationManager()
        manager.desiredAccuracy = kCLLocationAccuracyBest
        self.manager = manager
        manager.delegate = self
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        locationManagerDidChangeAuthorization(manager)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard manager === self.manager else { return }
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            if !requestedLocation {
                requestedLocation = true
                manager.requestLocation()
            }
        case .denied, .restricted:
            completeRequest("Location is unavailable. Check System Settings → Privacy & Security → Location Services.")
        case .notDetermined:
            break
        @unknown default:
            completeRequest("Your Mac couldn’t authorize location. Try the UCR preview.")
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard manager === self.manager else { return }
        guard let location = locations.reversed().first(where: {
            $0.horizontalAccuracy >= 0 && abs($0.timestamp.timeIntervalSinceNow) < 90
        }) else {
            completeRequest("Your Mac didn’t return a recent location. Try again or preview the UCR route.")
            return
        }

        position = location
        clearMap()
        mark(location.coordinate, title: "Your location", isOrigin: true)
        let span = max(700, location.horizontalAccuracy * 3)
        map.setRegion(MKCoordinateRegion(center: location.coordinate,
                                         latitudinalMeters: span, longitudinalMeters: span), animated: true)
        let accuracy = MeasurementFormatter()
        accuracy.unitOptions = .providedUnit
        accuracy.numberFormatter.maximumFractionDigits = 0
        completeRequest("Location found · about ±" + accuracy.string(from: Measurement(value: location.horizontalAccuracy,
                                                                                       unit: UnitLength.meters)))
        view.window?.makeFirstResponder(destinationField)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard manager === self.manager else { return }
        if (error as? CLError)?.code == .denied {
            completeRequest("Location is unavailable. Check System Settings → Privacy & Security → Location Services.")
        } else {
            completeRequest("Your Mac couldn’t determine a location. Try again or preview the UCR route.")
        }
    }

    @objc private func previewCampus() {
        let id = beginRequest("Getting the UCR walking route…",
                              timeoutMessage: "Apple Maps timed out. Try again when you’re online.")
        let source = mapItem(Self.ucrWestEntrance, name: "UCR West Entrance")
        let target = mapItem(Self.ucrBellTower, name: "UCR Bell Tower")
        calculate(from: source, to: target, request: id)
    }

    @objc private func getWalkingRoute() {
        guard let position = position, !pending else { return }
        let query = destinationField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            setStatus("Enter a destination to get walking directions.")
            view.window?.makeFirstResponder(destinationField)
            return
        }
        let id = beginRequest("Finding your destination…",
                              timeoutMessage: "Apple Maps timed out. Try again when you’re online.")
        let region = MKCoordinateRegion(center: position.coordinate, latitudinalMeters: 20_000,
                                        longitudinalMeters: 20_000)
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.region = region
        let search = MKLocalSearch(request: request)
        self.search = search
        search.start { [weak self] response, error in
            DispatchQueue.main.async {
                guard let self = self, self.requestID == id else { return }
                guard let target = response?.mapItems.first else {
                    let noResults = (error as? MKError)?.code == .placemarkNotFound
                    self.completeRequest(noResults || error == nil
                        ? "No match. Try adding a city or a street number."
                        : "Apple Maps couldn’t search. Check your connection and try again.")
                    return
                }
                self.setStatus("Getting walking directions…")
                self.calculate(from: self.mapItem(position.coordinate, name: "Your location"),
                               to: target, request: id)
            }
        }
    }

    private func mapItem(_ coordinate: CLLocationCoordinate2D, name: String) -> MKMapItem {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = name
        return item
    }

    private func calculate(from source: MKMapItem, to target: MKMapItem, request id: Int) {
        clearMap()
        let from = source.placemark.coordinate
        let to = target.placemark.coordinate
        mark(from, title: source.name ?? "Start", isOrigin: true)
        mark(to, title: target.name ?? "Destination", isOrigin: false)
        let endpoints = MKMapRect(origin: MKMapPoint(from), size: MKMapSize(width: 1, height: 1))
            .union(MKMapRect(origin: MKMapPoint(to), size: MKMapSize(width: 1, height: 1)))
        fit(endpoints)

        let request = MKDirections.Request()
        request.source = source
        request.destination = target
        request.transportType = .walking
        let directions = MKDirections(request: request)
        self.directions = directions
        directions.calculate { [weak self] response, error in
            DispatchQueue.main.async {
                guard let self = self, self.requestID == id else { return }
                guard let route = response?.routes.first else {
                    let unavailable = (error as? MKError)?.code == .directionsNotFound
                    self.completeRequest(unavailable || error == nil
                        ? "Apple Maps found no walking route between these points."
                        : "Apple Maps couldn’t load directions. Check your connection and try again.")
                    return
                }
                self.map.addOverlay(route.polyline, level: .aboveRoads)
                self.fit(route.polyline.boundingMapRect)
                let duration = max(1, Int((route.expectedTravelTime / 60).rounded()))
                let formatter = MeasurementFormatter()
                formatter.numberFormatter.maximumFractionDigits = 1
                let distance = formatter.string(from: Measurement(value: route.distance, unit: UnitLength.meters))
                self.completeRequest("\(source.name ?? "Start") to \(target.name ?? "destination")\n\(duration) min walk · \(distance)")
            }
        }
    }

    private func clearMap() {
        map.removeOverlays(map.overlays)
        map.removeAnnotations(map.annotations)
    }

    private func fit(_ rect: MKMapRect) {
        let minimumSide = 100 * MKMapPointsPerMeterAtLatitude(rect.origin.coordinate.latitude)
        let width = max(rect.size.width, minimumSide)
        let height = max(rect.size.height, minimumSide)
        let region = MKMapRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height)
        map.setVisibleMapRect(region, edgePadding: NSEdgeInsets(top: 55, left: 45, bottom: 55, right: 65),
                              animated: true)
    }

    private func mark(_ coordinate: CLLocationCoordinate2D, title: String, isOrigin: Bool) {
        let marker = WalkMarker(isOrigin: isOrigin)
        marker.coordinate = coordinate
        marker.title = title
        map.addAnnotation(marker)
    }

    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        guard let path = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
        let renderer = MKPolylineRenderer(polyline: path)
        renderer.strokeColor = Self.coral
        renderer.lineWidth = 5
        renderer.lineCap = .round
        renderer.lineJoin = .round
        return renderer
    }

    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        guard let marker = annotation as? WalkMarker else { return nil }
        let reuseID = marker.isOrigin ? "walk-start" : "walk-destination"
        let view = mapView.dequeueReusableAnnotationView(withIdentifier: reuseID) as? MKMarkerAnnotationView
            ?? MKMarkerAnnotationView(annotation: marker, reuseIdentifier: reuseID)
        view.annotation = marker
        view.markerTintColor = marker.isOrigin ? Self.mint : Self.coral
        view.glyphImage = NSImage(systemSymbolName: marker.isOrigin ? "location.fill" : "flag.fill",
                                  accessibilityDescription: marker.title)
        view.canShowCallout = true
        return view
    }
}

private final class WalkMarker: MKPointAnnotation {
    let isOrigin: Bool

    init(isOrigin: Bool) {
        self.isOrigin = isOrigin
        super.init()
    }
}
