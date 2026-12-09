import AppKit
import CoreLocation
import MapKit

/// Shows live routes and keeps device location in this view.
final class UCRTrackingViewController: NSViewController, CLLocationManagerDelegate, MKMapViewDelegate {
    struct Place: Hashable {
        let id: String
        let name: String
        let latitude: Double
        let longitude: Double

        var coordinate: CLLocationCoordinate2D {
            CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }
    }

    struct ConditionReport: Equatable {
        let id: String
        let label: String
        let progress: Double
        let verified: Bool
        let count: Int
    }

    struct ConditionRange: Equatable {
        let start: Double
        let end: Double
    }

    private struct Itinerary: Hashable {
        let start: Place
        let destination: Place
        let waypoints: [Place]
        let name: String?

        init(start: Place, destination: Place, waypoints: [Place] = [], name: String? = nil) {
            self.start = start
            self.destination = destination
            self.waypoints = waypoints
            self.name = name
        }

        var places: [Place] { [start] + waypoints + [destination] }

        var description: String {
            let endpoints = "\(start.name) to \(destination.name)"
            guard let name else { return endpoints }
            return "\(name) · \(endpoints)"
        }
    }

    private final class RouteRequest {
        let legs: [MKDirections]
        var results: [MKRoute?]

        init(itinerary: Itinerary) {
            let items = itinerary.places.map { place in
                let item = MKMapItem(placemark: MKPlacemark(coordinate: place.coordinate))
                item.name = place.name
                return item
            }
            legs = zip(items, items.dropFirst()).map { source, destination in
                let request = MKDirections.Request()
                request.source = source
                request.destination = destination
                request.transportType = .walking
                return MKDirections(request: request)
            }
            results = Array(repeating: nil, count: legs.count)
        }
    }

    private struct RouteResult {
        let line: MKPolyline
        let expectedTravelTime: TimeInterval

        init?(legs: [MKRoute]) {
            var points: [MKMapPoint] = []
            for leg in legs {
                let line = leg.polyline
                let section = UnsafeBufferPointer(start: line.points(), count: line.pointCount)
                guard let first = section.first else { return nil }
                if let last = points.last {
                    let separation = last.distance(to: first)
                    // Apple Maps can place nearby leg endpoints slightly apart.
                    guard separation <= 20 else { return nil }
                    points.append(contentsOf: separation < 0.1 ? section.dropFirst() : section[...])
                } else {
                    points.append(contentsOf: section)
                }
            }
            guard points.count >= 2 else { return nil }
            line = MKPolyline(points: points, count: points.count)
            expectedTravelTime = legs.reduce(0) { $0 + $1.expectedTravelTime }
        }

    }

    private struct RouteGeometry {
        let points: [MKMapPoint]
        let distances: [Double]

        init?(line: MKPolyline) {
            guard line.pointCount >= 2 else { return nil }
            points = Array(UnsafeBufferPointer(start: line.points(), count: line.pointCount))
            var lengths = [0.0]
            for index in points.indices.dropFirst() {
                lengths.append(lengths[index - 1] + points[index - 1].distance(to: points[index]))
            }
            guard let length = lengths.last, length > 0 else { return nil }
            distances = lengths
        }

        var length: Double { distances[distances.count - 1] }

        func point(at distance: Double) -> MKMapPoint {
            if distance <= 0 { return points[0] }
            if distance >= length { return points[points.count - 1] }
            guard let upper = distances.firstIndex(where: { $0 >= distance }) else {
                return points[points.count - 1]
            }
            let lower = upper - 1
            let fraction = (distance - distances[lower]) / (distances[upper] - distances[lower])
            let start = points[lower]
            let end = points[upper]
            return MKMapPoint(x: start.x + (end.x - start.x) * fraction, y: start.y + (end.y - start.y) * fraction)
        }

        func segment(near distance: Double) -> MKPolyline {
            let radius = min(26, length * 0.08)
            let start = max(0, distance - radius)
            let end = min(length, distance + radius)
            return segment(from: start, to: end)
        }

        func segment(from start: Double, to end: Double) -> MKPolyline {
            var section = [point(at: start)]
            section += zip(points, distances).compactMap { $0.1 > start && $0.1 < end ? $0.0 : nil }
            section.append(point(at: end))
            return MKPolyline(points: section, count: section.count)
        }
    }

    private enum Incident: Int {
        case lighting, obstruction

        var label: String {
            switch self {
            case .lighting: return "Simulated poor lighting"
            case .obstruction: return "Simulated sidewalk obstruction"
            }
        }

        var icon: String {
            switch self {
            case .lighting: return "moon.fill"
            case .obstruction: return "exclamationmark.triangle.fill"
            }
        }

        var color: NSColor {
            switch self {
            case .lighting: return NSColor(srgbRed: 0.99, green: 0.80, blue: 0.34, alpha: 1)
            case .obstruction: return NSColor(srgbRed: 0.99, green: 0.62, blue: 0.30, alpha: 1)
            }
        }
    }

    private static let campus = CLLocation(latitude: 33.97371, longitude: -117.32813)
    private static let previewStart = CLLocationCoordinate2D(latitude: 33.97504, longitude: -117.33316)
    private static let campusRadius: CLLocationDistance = 1_500
    private static let maxRouteAccuracy: CLLocationAccuracy = 150
    private static let freshness: TimeInterval = 90

    private static let surface = NSColor(srgbRed: 0.14, green: 0.10, blue: 0.20, alpha: 1)
    private static let coral = NSColor(srgbRed: 1, green: 0.604, blue: 0.525, alpha: 1)
    private static let mint = NSColor(srgbRed: 0.57, green: 0.92, blue: 0.79, alpha: 1)
    private static let muted = NSColor(srgbRed: 0.76, green: 0.69, blue: 0.81, alpha: 1)
    private static let lavender = NSColor(srgbRed: 0.62, green: 0.40, blue: 0.93, alpha: 1)
    private static let verifiedReport = NSColor(srgbRed: 1, green: 0.76, blue: 0.37, alpha: 1)
    private static let unconfirmedReport = NSColor(srgbRed: 0.51, green: 0.68, blue: 0.91, alpha: 1)
    private static let flaggedStroke = NSColor(srgbRed: 0.69, green: 0.22, blue: 0.44, alpha: 1)

    private let map = MKMapView()
    private let status = NSTextField(wrappingLabelWithString: "Location is off.")
    private let routeStatus = NSTextField(wrappingLabelWithString: "Live directions from Apple Maps.")
    private lazy var center = button("Show my location", #selector(centerMap))
    private lazy var route = button("Preview UCR route", #selector(requestRoute))
    private let devicePin = Pin(.device)
    private let walkerPin = Pin(.walker)
    private let incidentPin = Pin(.incident)
    private let incidentChoice = NSPopUpButton()
    private let incidentLabel = NSTextField(labelWithString: "Simulated hazard")
    private let incidentControls = NSStackView()
    private let simulationLegend = NSTextField(wrappingLabelWithString:
        "Simulated walker in purple · Live location in green")
    private let conditionLegend = NSTextField(wrappingLabelWithString: "")

    private var manager: CLLocationManager?
    private var position: CLLocation?
    private var followDevice = false
    private var locationStarted = false
    private var firstFixTimer: Timer?
    private var freshnessTimer: Timer?
    private var directions: RouteRequest?
    private var directionsTimer: Timer?
    private var plannedRoute: Itinerary?
    private var plannedRouteTimer: Timer?
    private var displayedRoute: MKPolyline?
    private var cachedPlans: [Itinerary: RouteResult] = [:]
    private var routeGeometry: RouteGeometry?
    private var walkerProgress: Double?
    private var incidentProgress: Double?
    private var renderedWalkerProgress: Double?
    private var walkerAnimation: Timer?
    private var incidentLine: MKPolyline?
    private var conditionReports: [ConditionReport] = []
    private var conditionRanges: [ConditionRange] = []
    private var showsConditionReports = false
    private var selectedConditionReportID: String?
    private var pendingConditionFocusID: String?
    private var conditionPins: [String: Pin] = [:]
    private var conditionLines: [MKPolyline] = []

    override func loadView() {
        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = Self.surface.cgColor
        view = root

        let title = NSTextField(labelWithString: "Live at UCR")
        title.font = .systemFont(ofSize: 21, weight: .semibold)
        status.font = .systemFont(ofSize: 13)
        status.textColor = Self.muted
        status.setAccessibilityLabel("Device location status")
        routeStatus.font = .systemFont(ofSize: 12)
        routeStatus.textColor = Self.muted
        incidentChoice.addItems(withTitles: ["Poor lighting", "Sidewalk obstruction", "Off"])
        incidentChoice.target = self
        incidentChoice.action = #selector(chooseIncident)
        incidentChoice.setAccessibilityLabel("Simulated hazard")
        incidentLabel.font = .systemFont(ofSize: 12, weight: .medium)
        incidentLabel.textColor = Self.muted
        simulationLegend.font = .systemFont(ofSize: 12)
        simulationLegend.textColor = Self.muted
        conditionLegend.font = .systemFont(ofSize: 12)
        conditionLegend.textColor = Self.muted
        conditionLegend.isHidden = true

        incidentControls.addArrangedSubview(incidentLabel)
        incidentControls.addArrangedSubview(incidentChoice)
        incidentControls.orientation = .horizontal
        incidentControls.alignment = .centerY
        incidentControls.spacing = 10
        updateSimulationControls()

        map.delegate = self
        map.showsZoomControls = true
        map.setAccessibilityLabel("Live map of UC Riverside")
        map.wantsLayer = true
        map.layer?.cornerRadius = 10
        map.layer?.masksToBounds = true
        showCampus()

        let elements = [title, status, map, simulationLegend, conditionLegend, incidentControls, center, route, routeStatus]
        let content = NSStackView(views: elements)
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 8
        content.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            content.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 13),
            content.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -13),
            content.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -13),
            map.heightAnchor.constraint(greaterThanOrEqualToConstant: 205),
        ] + elements.map { $0.widthAnchor.constraint(equalTo: content.widthAnchor) })
        // Resize the map first to keep the controls readable.
        map.setContentHuggingPriority(.defaultLow, for: .vertical)
        map.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        updateControls()
    }

    private func button(_ title: String, _ action: Selector) -> NSButton {
        let control = NSButton(title: title, target: self, action: action)
        control.bezelStyle = .rounded
        control.controlSize = .regular
        return control
    }

    func startTracking() {
        _ = view
        guard manager == nil else { return }
        setStatus("Finding your Mac’s location…")
        let service = CLLocationManager()
        service.desiredAccuracy = kCLLocationAccuracyBest
        service.distanceFilter = kCLDistanceFilterNone
        manager = service
        updateControls()
        service.delegate = self
        if service.authorizationStatus == .notDetermined {
            setStatus("Allow location access to show your position.")
            service.requestWhenInUseAuthorization()
        }
        locationManagerDidChangeAuthorization(service)
    }

    func stopTracking() {
        stopLocation()
        cancelRoute()
        plannedRoute = nil
        cachedPlans.removeAll()
        walkerProgress = nil
        incidentProgress = nil
        conditionReports = []
        conditionRanges = []
        showsConditionReports = false
        selectedConditionReportID = nil
        pendingConditionFocusID = nil
        guard isViewLoaded else { return }
        clearPosition()
        clearRoute()
        showCampus()
        setStatus("Location is off.")
        routeStatus.stringValue = "Live directions from Apple Maps."
        updateControls()
        updateSimulationControls()
        updateConditionLegend()
    }

    private func stopLocation() {
        firstFixTimer?.invalidate()
        firstFixTimer = nil
        freshnessTimer?.invalidate()
        freshnessTimer = nil
        manager?.delegate = nil
        manager?.stopUpdatingLocation()
        manager = nil
        locationStarted = false
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard manager === self.manager else { return }
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            guard !locationStarted else { return }
            locationStarted = true
            setStatus("Finding your Mac’s location…")
            firstFixTimer = Timer.scheduledTimer(withTimeInterval: 22, repeats: false) { [weak self] _ in
                self?.unavailable("Your Mac hasn’t returned a location. Check Wi-Fi or try again.")
            }
            freshnessTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
                self?.expirePosition()
            }
            manager.startUpdatingLocation()
        case .denied, .restricted:
            unavailable("Allow Bea in System Settings → Privacy & Security → Location Services.")
        case .notDetermined:
            break
        @unknown default:
            unavailable("Your Mac couldn’t authorize location. Try the UCR route preview.")
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations updates: [CLLocation]) {
        guard manager === self.manager else { return }
        acceptLocationUpdates(updates)
    }

    func acceptLocationUpdates(_ updates: [CLLocation]) {
        guard let location = updates.filter({ isRecent($0) }).max(by: { $0.timestamp < $1.timestamp })
        else { return }
        if let position, location.timestamp < position.timestamp { return }

        firstFixTimer?.invalidate()
        firstFixTimer = nil
        let firstFix = position == nil
        position = location
        devicePin.coordinate = location.coordinate
        if !map.annotations.contains(where: { $0 === devicePin }) {
            map.addAnnotation(devicePin)
        }
        if firstFix && isNearCampus(location) && plannedRoute == nil && directions == nil && displayedRoute == nil {
            followDevice = true
            showDevice(location)
        } else if followDevice {
            map.setCenter(location.coordinate, animated: true)
        }
        updateLocationStatus(location)
        updateControls()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard manager === self.manager else { return }
        if (error as? CLError)?.code == .locationUnknown { return }
        if (error as? CLError)?.code == .denied {
            unavailable("Allow Bea in System Settings → Privacy & Security → Location Services.")
        } else {
            unavailable("Your Mac couldn’t determine a location. Try again or preview the UCR route.")
        }
    }

    private func isRecent(_ location: CLLocation) -> Bool {
        let age = Date().timeIntervalSince(location.timestamp)
        return location.horizontalAccuracy >= 0 && (-5..<Self.freshness).contains(age)
            && CLLocationCoordinate2DIsValid(location.coordinate)
    }

    private func isNearCampus(_ location: CLLocation) -> Bool {
        location.distance(from: Self.campus) <= Self.campusRadius
    }

    private var routablePosition: CLLocation? {
        guard let position, isRecent(position), isNearCampus(position),
              position.horizontalAccuracy <= Self.maxRouteAccuracy else { return nil }
        return position
    }

    private func setStatus(_ message: String) {
        guard status.stringValue != message else { return }
        status.stringValue = message
        NSAccessibility.post(element: status, notification: .titleChanged)
    }

    private func updateLocationStatus(_ location: CLLocation) {
        let accuracy = location.horizontalAccuracy.formatted(.number.precision(.fractionLength(0)))
        if !isNearCampus(location) {
            setStatus("Your Mac is away from UCR · ±\(accuracy) m")
        } else {
            setStatus("Live location near UCR · ±\(accuracy) m")
        }
    }

    private func expirePosition() {
        guard let position, !isRecent(position) else { return }
        clearPosition()
        setStatus("Waiting for a fresh location update…")
        updateControls()
    }

    private func unavailable(_ message: String) {
        stopLocation()
        clearPosition()
        setStatus(message)
        updateControls()
    }

    private func clearPosition() {
        position = nil
        followDevice = false
        map.removeAnnotation(devicePin)
    }

    private func updateControls() {
        if position != nil {
            center.title = followDevice ? "Center on UCR" : "Show my location"
            center.isEnabled = true
        } else {
            center.title = manager == nil ? "Retry location" : "Show my location"
            center.isEnabled = manager == nil
        }
        let loading = directions != nil || plannedRouteTimer != nil
        if plannedRoute != nil {
            route.title = loading ? "Finding walking route…" : displayedRoute == nil ? "Retry walking route" : "Show full route"
        } else {
            route.title = routablePosition == nil ? "Preview UCR route" : "Walk to Bell Tower"
        }
        route.isEnabled = !loading
    }

    @objc private func centerMap() {
        guard let position else {
            startTracking()
            return
        }
        followDevice.toggle()
        if followDevice { showDevice(position) }
        else { showCampus() }
        updateControls()
    }

    private func showCampus() {
        map.setRegion(MKCoordinateRegion(center: Self.campus.coordinate, latitudinalMeters: 1_300,
                                         longitudinalMeters: 1_300), animated: false)
    }

    private func showDevice(_ position: CLLocation) {
        let span = max(550, position.horizontalAccuracy * 3)
        map.setRegion(MKCoordinateRegion(center: position.coordinate, latitudinalMeters: span,
                                         longitudinalMeters: span), animated: true)
    }

    @objc private func requestRoute() {
        guard directions == nil, plannedRouteTimer == nil else { return }
        if let plannedRoute {
            if let displayedRoute {
                focus(on: displayedRoute)
            } else {
                calculate(plannedRoute, isPlan: true)
            }
            return
        }

        let origin = routablePosition
        let start = origin?.coordinate ?? Self.previewStart
        let end = Self.campus.coordinate
        if let origin, origin.distance(from: Self.campus) <= 20 {
            routeStatus.stringValue = "You’re already near the UCR Bell Tower."
            return
        }

        let itinerary = Itinerary(
            start: Place(id: origin == nil ? "westEntrance" : "device", name: origin == nil ? "UCR West Entrance" : "Your location",
                         latitude: start.latitude, longitude: start.longitude),
            destination: Place(id: "bellTower", name: "UCR Bell Tower", latitude: end.latitude, longitude: end.longitude)
        )
        showEndpoints(itinerary, startsAtDevice: origin != nil)
        calculate(itinerary, isPlan: false)
    }

    /// Draws a continuous route through the selected campus waypoints.
    func setDemoRoute(start: Place, destination: Place, waypoints: [Place] = [], name: String? = nil) {
        _ = view
        let itinerary = Itinerary(start: start, destination: destination, waypoints: waypoints, name: name)
        let places = itinerary.places
        guard start.id != destination.id, places.allSatisfy({ CLLocationCoordinate2DIsValid($0.coordinate) }),
              zip(places, places.dropFirst()).allSatisfy({ $0.id != $1.id }) else { return }
        guard itinerary != plannedRoute else { return }

        cancelRoute()
        plannedRoute = itinerary
        showEndpoints(itinerary, startsAtDevice: false)
        if let cached = cachedPlans[itinerary] {
            display(cached, for: itinerary, isPlan: true)
            return
        }

        // Wait for the selection to settle before asking for directions.
        plannedRouteTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            guard let self, self.plannedRoute == itinerary else { return }
            self.plannedRouteTimer = nil
            self.calculate(itinerary, isPlan: true)
        }
        routeStatus.stringValue = "\(itinerary.description)\nGetting walking directions…"
        updateControls()
    }

    func setWalkSimulation(progress: Double?, incidentProgress: Double?) {
        _ = view
        let nextWalker = normalized(progress)
        let nextIncident = normalized(incidentProgress)
        if nextWalker != walkerProgress {
            walkerProgress = nextWalker
            updateWalker()
        }
        if nextIncident != self.incidentProgress {
            self.incidentProgress = nextIncident
            updateIncident()
        }
        updateSimulationControls()
    }

    /// Place sample conditions along the displayed route.
    func setConditionOverlays(reports: [ConditionReport], flagged: [ConditionRange],
                              selectedReportID: String?, showReports: Bool) {
        _ = view
        let oldSelection = selectedConditionReportID
        let reportsWereVisible = showsConditionReports
        let previousReport = conditionReports.first { $0.id == oldSelection }
        let nextReport = reports.first { $0.id == selectedReportID }
        let reportContentChanged = conditionReports != reports || showsConditionReports != showReports
        let flagsChanged = conditionRanges != flagged
        guard reportContentChanged || flagsChanged || oldSelection != selectedReportID else { return }
        conditionReports = reports
        conditionRanges = flagged
        showsConditionReports = showReports
        selectedConditionReportID = selectedReportID
        if oldSelection != selectedReportID || previousReport != nextReport || (!reportsWereVisible && showReports) {
            pendingConditionFocusID = selectedReportID
        }
        if !showReports { pendingConditionFocusID = nil }

        if reportContentChanged { updateReportPins() }
        if flagsChanged { updateConditionBands() }
        if let oldSelection, oldSelection != selectedReportID, let pin = conditionPins[oldSelection] {
            map.deselectAnnotation(pin, animated: false)
        }
        showSelectedConditionReport()
        updateConditionLegend()
    }

    private func updateReportPins() {
        map.removeAnnotations(Array(conditionPins.values))
        conditionPins.removeAll()
        guard showsConditionReports, let routeGeometry else { return }

        for report in conditionReports {
            guard let progress = normalized(report.progress), conditionPins[report.id] == nil else { continue }
            let pin = Pin(report.verified ? .verifiedReport : .unconfirmedReport)
            pin.title = "Demo report · \(report.label)"
            let confirmation = report.verified ? "Verified" : "Unconfirmed"
            let noun = report.count == 1 ? "report" : "reports"
            pin.subtitle = "\(confirmation) · \(report.count) independent \(noun)"
            pin.coordinate = routeGeometry.point(at: progress * routeGeometry.length).coordinate
            conditionPins[report.id] = pin
        }
        map.addAnnotations(Array(conditionPins.values))
    }

    private func updateConditionBands() {
        map.removeOverlays(conditionLines)
        conditionLines.removeAll()
        guard let routeGeometry else { return }

        conditionLines = conditionRanges.compactMap { range in
            guard let start = normalized(range.start), let end = normalized(range.end), start < end else { return nil }
            return routeGeometry.segment(from: start * routeGeometry.length, to: end * routeGeometry.length)
        }
        if let incidentLine {
            for line in conditionLines { map.insertOverlay(line, below: incidentLine) }
        } else {
            map.addOverlays(conditionLines, level: .aboveRoads)
        }
    }

    private func showSelectedConditionReport() {
        guard let id = pendingConditionFocusID, id == selectedConditionReportID,
              let pin = conditionPins[id] else { return }
        pendingConditionFocusID = nil
        followDevice = false
        map.setCenter(pin.coordinate, animated: true)
        map.selectAnnotation(pin, animated: true)
    }

    private func updateConditionLegend() {
        var entries: [String] = []
        if !conditionPins.isEmpty { entries.append("Demo reports · gold verified · blue unconfirmed") }
        if !conditionLines.isEmpty { entries.append("Flagged demo stretches in dashed pink") }
        conditionLegend.stringValue = entries.joined(separator: " · ")
        conditionLegend.isHidden = entries.isEmpty
    }

    private func normalized(_ progress: Double?) -> Double? {
        guard let progress, progress.isFinite else { return nil }
        return min(1, max(0, progress))
    }

    private var chosenIncident: Incident? {
        Incident(rawValue: incidentChoice.indexOfSelectedItem)
    }

    @objc private func chooseIncident() {
        updateIncident()
    }

    private func updateSimulationControls() {
        simulationLegend.isHidden = walkerProgress == nil
        incidentControls.isHidden = incidentProgress == nil
    }

    private func updateWalker() {
        walkerAnimation?.invalidate()
        walkerAnimation = nil
        guard let routeGeometry, let walkerProgress else {
            renderedWalkerProgress = nil
            map.removeAnnotation(walkerPin)
            return
        }

        if let previous = renderedWalkerProgress, walkerProgress > previous,
           walkerProgress - previous < 0.25, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let started = ProcessInfo.processInfo.systemUptime
            walkerAnimation = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] timer in
                guard let self else { timer.invalidate(); return }
                let fraction = min(1, (ProcessInfo.processInfo.systemUptime - started) / 0.4)
                self.placeWalker(at: previous + (walkerProgress - previous) * fraction, on: routeGeometry)
                if fraction >= 1 {
                    timer.invalidate()
                    self.walkerAnimation = nil
                }
            }
        } else {
            placeWalker(at: walkerProgress, on: routeGeometry)
        }
    }

    private func placeWalker(at progress: Double, on geometry: RouteGeometry) {
        renderedWalkerProgress = progress
        walkerPin.coordinate = geometry.point(at: progress * geometry.length).coordinate
        if !map.annotations.contains(where: { $0 === walkerPin }) {
            map.addAnnotation(walkerPin)
        }
    }

    private func updateIncident() {
        map.removeAnnotation(incidentPin)
        if let incidentLine { map.removeOverlay(incidentLine) }
        incidentLine = nil
        guard let routeGeometry, let incidentProgress, let chosenIncident else { return }

        let distance = incidentProgress * routeGeometry.length
        incidentPin.title = chosenIncident.label
        incidentPin.coordinate = routeGeometry.point(at: distance).coordinate
        let segment = routeGeometry.segment(near: distance)
        incidentLine = segment
        map.addOverlay(segment, level: .aboveRoads)
        map.addAnnotation(incidentPin)
    }

    private func showEndpoints(_ itinerary: Itinerary, startsAtDevice: Bool) {
        clearRoute()
        followDevice = false
        if !startsAtDevice { addPin(.start, for: itinerary.start) }
        addPin(.destination, for: itinerary.destination)
        map.showAnnotations(map.annotations.filter { $0 !== devicePin || startsAtDevice }, animated: true)
    }

    private func calculate(_ itinerary: Itinerary, isPlan: Bool) {
        let batch = RouteRequest(itinerary: itinerary)
        directions = batch
        updateControls()
        routeStatus.stringValue = "\(itinerary.description)\nGetting walking directions…"
        directionsTimer = Timer.scheduledTimer(withTimeInterval: 18, repeats: false) { [weak self, weak batch] _ in
            guard let self, let batch, self.directions === batch else { return }
            self.completeRoute("\(itinerary.description)\nApple Maps took too long. Try again when you’re online.")
        }
        for (index, leg) in batch.legs.enumerated() {
            leg.calculate { [weak self, weak batch] response, error in
                DispatchQueue.main.async {
                    guard let self, let batch, self.directions === batch else { return }
                    guard let result = response?.routes.first else {
                        let message = (error as? MKError)?.code == .directionsNotFound
                            ? "Apple Maps found no walking route between these points."
                            : "Apple Maps couldn’t load directions. Check your connection."
                        self.completeRoute("\(itinerary.description)\n\(message)")
                        return
                    }
                    batch.results[index] = result
                    let legs = batch.results.compactMap { $0 }
                    guard legs.count == batch.legs.count else { return }
                    guard let result = RouteResult(legs: legs) else {
                        self.completeRoute("\(itinerary.description)\nApple Maps couldn’t connect the walking legs.")
                        return
                    }
                    self.display(result, for: itinerary, isPlan: isPlan)
                }
            }
        }
    }

    private func display(_ result: RouteResult, for itinerary: Itinerary, isPlan: Bool) {
        if isPlan { cachedPlans[itinerary] = result }
        let line = result.line
        displayedRoute = line
        routeGeometry = isPlan ? RouteGeometry(line: line) : nil
        map.addOverlay(line, level: .aboveRoads)
        updateConditionBands()
        updateReportPins()
        updateWalker()
        updateIncident()
        focus(on: line)
        showSelectedConditionReport()
        updateConditionLegend()
        let minutes = max(1, Int((result.expectedTravelTime / 60).rounded()))
        let title = isPlan ? itinerary.description : itinerary.start.id == "device" ? "To UCR Bell Tower" : "UCR walking preview"
        completeRoute("\(title)\n\(minutes) min walk · Apple Maps")
    }

    private func focus(on line: MKPolyline) {
        followDevice = false
        map.setVisibleMapRect(line.boundingMapRect,
                              edgePadding: NSEdgeInsets(top: 42, left: 34, bottom: 48, right: 44),
                              animated: true)
        updateControls()
    }

    private func completeRoute(_ message: String) {
        cancelRoute()
        routeStatus.stringValue = message
        NSAccessibility.post(element: routeStatus, notification: .titleChanged)
        updateControls()
    }

    private func cancelRoute() {
        plannedRouteTimer?.invalidate()
        plannedRouteTimer = nil
        let current = directions
        directions = nil
        current?.legs.forEach { $0.cancel() }
        directionsTimer?.invalidate()
        directionsTimer = nil
    }

    private func clearRoute() {
        displayedRoute = nil
        routeGeometry = nil
        walkerAnimation?.invalidate()
        walkerAnimation = nil
        renderedWalkerProgress = nil
        incidentLine = nil
        conditionLines.removeAll()
        conditionPins.removeAll()
        map.removeOverlays(map.overlays)
        map.removeAnnotations(map.annotations.filter { $0 !== devicePin })
        updateConditionLegend()
    }

    private func addPin(_ kind: Pin.Kind, for place: Place) {
        let pin = Pin(kind)
        pin.coordinate = place.coordinate
        pin.title = place.name
        map.addAnnotation(pin)
    }

    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        guard let pin = annotation as? Pin else { return nil }
        let reuse = pin.kind.rawValue
        let marker = mapView.dequeueReusableAnnotationView(withIdentifier: reuse) as? MKMarkerAnnotationView
            ?? MKMarkerAnnotationView(annotation: pin, reuseIdentifier: reuse)
        marker.annotation = pin
        marker.canShowCallout = true
        marker.displayPriority = .required
        let tint: NSColor
        let icon: String
        switch pin.kind {
        case .device:
            tint = Self.mint
            icon = "location.fill"
        case .walker:
            tint = Self.lavender
            icon = "figure.walk"
            marker.zPriority = .max
        case .incident:
            tint = chosenIncident?.color ?? Self.coral
            icon = chosenIncident?.icon ?? "exclamationmark.triangle.fill"
            marker.centerOffset = CGPoint(x: 17, y: -9)
        case .verifiedReport, .unconfirmedReport:
            let verified = pin.kind == .verifiedReport
            tint = verified ? Self.verifiedReport : Self.unconfirmedReport
            icon = verified ? "checkmark" : "exclamationmark"
            marker.displayPriority = .defaultHigh
            marker.centerOffset = CGPoint(x: -13, y: -4)
        case .start, .destination:
            tint = Self.coral
            icon = "mappin"
        }
        marker.markerTintColor = tint
        marker.glyphImage = NSImage(systemSymbolName: icon, accessibilityDescription: pin.title)
        marker.titleVisibility = pin.kind == .walker || pin.kind == .incident ? .visible : .adaptive
        return marker
    }

    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
        let renderer = MKPolylineRenderer(polyline: line)
        let isIncident = line === incidentLine
        if isIncident {
            renderer.strokeColor = chosenIncident?.color ?? Self.coral
            renderer.lineWidth = 7
            renderer.lineDashPattern = [4, 4]
        } else if conditionLines.contains(where: { $0 === line }) {
            renderer.strokeColor = Self.flaggedStroke
            renderer.lineWidth = 8
            renderer.lineDashPattern = [6, 5]
        } else {
            renderer.strokeColor = Self.coral
            renderer.lineWidth = 5
        }
        renderer.lineCap = .round
        renderer.lineJoin = .round
        return renderer
    }
}

private final class Pin: MKPointAnnotation {
    enum Kind: String {
        case device, start, destination, walker, incident, verifiedReport, unconfirmedReport
    }

    let kind: Kind

    init(_ kind: Kind) {
        self.kind = kind
        super.init()
        if kind == .device { title = "Your Mac’s live location" }
        if kind == .walker { title = "Simulated walker" }
    }
}
