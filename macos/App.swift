import AppKit
import WebKit

private final class DemoServer {
    private var process: Process?
    private var output: Pipe?
    private var parentConnection: Pipe?
    private var timer: Timer?
    private var startupOutput = Data()
    private var ready = false

    var onReady: ((URL) -> Void)?
    var onError: ((String) -> Void)?

    func start() {
        stop()
        let backend = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/bea-server/bea-server")
        guard FileManager.default.isExecutableFile(atPath: backend.path) else {
            onError?("The bundled demo server is missing. Rebuild or replace Bea.app.")
            return
        }

        do {
            let support = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true
            ).appendingPathComponent("Bea", isDirectory: true)
            let pipe = Pipe()
            let parentConnection = Pipe()
            let task = Process()
            task.executableURL = backend
            task.arguments = ["--database", support.appendingPathComponent("bea.sqlite3").path, "--exit-with-parent"]
            task.standardInput = parentConnection
            task.standardOutput = pipe
            task.standardError = FileHandle.nullDevice
            pipe.fileHandleForReading.readabilityHandler = { [weak self, weak task] handle in
                let data = handle.availableData
                if data.isEmpty { handle.readabilityHandler = nil }
                DispatchQueue.main.async {
                    guard let self, let task, self.process === task else { return }
                    self.read(data)
                }
            }
            task.terminationHandler = { [weak self] task in
                DispatchQueue.main.async {
                    guard let self, self.process === task else { return }
                    self.fail("The demo server stopped. Click Retry to start it again.")
                }
            }
            process = task
            output = pipe
            self.parentConnection = parentConnection
            try task.run()
            try? parentConnection.fileHandleForReading.close()
            try? pipe.fileHandleForWriting.close()
            timer = Timer.scheduledTimer(withTimeInterval: 12, repeats: false) { [weak self] _ in
                self?.fail("The demo took too long to start. Click Retry to try again.")
            }
        } catch {
            fail("Bea couldn’t start its offline demo. " + error.localizedDescription)
        }
    }

    private func read(_ data: Data) {
        guard !ready, !data.isEmpty else { return }
        startupOutput.append(data)
        if startupOutput.count > 256 {
            fail("Bea couldn’t start its offline demo. Click Retry to try again.")
            return
        }
        guard let lineEnd = startupOutput.firstIndex(of: 10) else { return }
        let line = String(decoding: startupOutput.prefix(upTo: lineEnd), as: UTF8.self)
        guard let url = URL(string: line), url.scheme == "http",
              url.host == "127.0.0.1", let port = url.port, (1...65535).contains(port)
        else {
            fail("The demo server returned an unexpected address.")
            return
        }
        ready = true
        timer?.invalidate()
        timer = nil
        onReady?(url)
    }

    private func fail(_ description: String) {
        stop()
        onError?(description)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        ready = false
        startupOutput.removeAll()
        let previous = process
        process = nil
        output?.fileHandleForReading.readabilityHandler = nil
        output = nil
        try? parentConnection?.fileHandleForWriting.close()
        parentConnection = nil
        if let previous, previous.isRunning { previous.terminate() }
    }
}

private final class DemoMapBridge: NSObject, WKScriptMessageHandler {
    weak var controller: BeaWindowController?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        controller?.handleMapMessage(message)
    }
}

private struct DemoLiveMapState {
    let origin: UCRTrackingViewController.Place
    let destination: UCRTrackingViewController.Place
    let waypoints: [UCRTrackingViewController.Place]
    let routeName: String?
    let progress: Double?
    let incidentProgress: Double?
    let reports: [UCRTrackingViewController.ConditionReport]
    let flagged: [UCRTrackingViewController.ConditionRange]
    let selectedReportID: String?
    let showReports: Bool
}

final class BeaWindowController: NSWindowController, WKNavigationDelegate {
    private let server = DemoServer()
    private lazy var liveLocation = LiveLocationViewController()
    private var locationViewLoaded = false
    private let demo: WKWebView
    private let body = NSView()
    private let demoArea = NSView()
    private lazy var tracking = UCRTrackingViewController()
    private lazy var gpsButton = NSButton(title: "Use live GPS", target: self, action: #selector(toggleCampusGPS))
    private var trackingViewLoaded = false
    private var trackingVisible = false
    private var liveRoute: DemoLiveMapState?
    private lazy var demoFullWidth = demoArea.trailingAnchor.constraint(equalTo: body.trailingAnchor)
    private var demoBesideGPS: [NSLayoutConstraint] = []
    private let status = NSTextField(wrappingLabelWithString: "Starting the offline demo…")
    private lazy var retry = NSButton(title: "Retry", target: self, action: #selector(startDemo))
    private let mode = NSSegmentedControl(labels: ["Investor Demo", "Live GPS"], trackingMode: .selectOne, target: nil, action: nil)
    private var modeIndex = 0
    private var demoURL: URL?
    private var demoLoaded = false
    private var startupFailed = false

    init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        demo = WKWebView(frame: .zero, configuration: configuration)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1320, height: 920),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false
        )
        super.init(window: window)
        window.title = "Bea"
        window.minSize = NSSize(width: 700, height: 560)
        window.appearance = NSAppearance(named: .darkAqua)
        if let frame = NSScreen.main?.visibleFrame {
            window.setContentSize(NSSize(width: min(1320, frame.width - 60), height: min(920, frame.height - 75)))
        }
        window.center()
        installMapBridge()
        buildInterface(window)
        server.onReady = { [weak self] url in
            self?.demoURL = url
            self?.demo.load(URLRequest(url: url))
        }
        server.onError = { [weak self] message in self?.showError(message) }
        startDemo()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    private func installMapBridge() {
        let bridge = DemoMapBridge()
        bridge.controller = self
        let scripts = demo.configuration.userContentController
        scripts.add(bridge, name: "openLiveMap")
        scripts.add(bridge, name: "setLiveRoute")
        let source = """
            document.documentElement.setAttribute("data-bea-mac", "");
            document.getElementById("use-live-map")?.addEventListener("click", () => {
                window.webkit.messageHandlers.openLiveMap.postMessage(null);
            });
            """
        scripts.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
    }

    fileprivate func handleMapMessage(_ message: WKScriptMessage) {
        guard message.webView === demo, message.frameInfo.isMainFrame,
              isDemoURL(message.frameInfo.request.url) else { return }
        switch message.name {
        case "openLiveMap":
            if !trackingVisible { toggleCampusGPS() }
        case "setLiveRoute":
            guard let selection = message.body as? [String: Any],
                  let from = selection["origin"] as? String, let to = selection["destination"] as? String,
                  from != to, let origin = LiveCampusPlaces.find(from),
                  let destination = LiveCampusPlaces.find(to) else { return }
            let segments = selection["segments"] as? [String] ?? []
            let waypoints = LiveCampusPlaces.waypoints(for: segments, between: origin, and: destination)
            liveRoute = DemoLiveMapState(
                origin: origin, destination: destination, waypoints: waypoints,
                routeName: selection["routeName"] as? String,
                progress: fraction(selection["progress"]),
                incidentProgress: fraction(selection["incidentProgress"]),
                reports: conditionReports(selection["reports"]),
                flagged: conditionRanges(selection["flagged"]),
                selectedReportID: selection["selectedReportID"] as? String,
                showReports: selection["showReports"] as? Bool ?? true
            )
            updateLiveRoute()
        default:
            break
        }
    }

    private func fraction(_ value: Any?) -> Double? {
        guard let number = value as? Double, (0...1).contains(number) else { return nil }
        return number
    }

    private func conditionReports(_ value: Any?) -> [UCRTrackingViewController.ConditionReport] {
        (value as? [[String: Any]] ?? []).compactMap { report in
            guard let id = report["id"] as? String, let label = report["label"] as? String,
                  let progress = fraction(report["progress"]),
                  let verified = report["verified"] as? Bool,
                  let count = report["count"] as? Int, count > 0 else { return nil }
            return .init(id: id, label: label, progress: progress, verified: verified, count: count)
        }
    }

    private func conditionRanges(_ value: Any?) -> [UCRTrackingViewController.ConditionRange] {
        (value as? [[String: Any]] ?? []).compactMap { stretch in
            guard let start = fraction(stretch["start"]), let end = fraction(stretch["end"]), start < end else { return nil }
            return .init(start: start, end: end)
        }
    }

    private func updateLiveRoute() {
        guard trackingVisible, let liveRoute else { return }
        tracking.setDemoRoute(start: liveRoute.origin, destination: liveRoute.destination,
                              waypoints: liveRoute.waypoints, name: liveRoute.routeName)
        tracking.setWalkSimulation(progress: liveRoute.progress, incidentProgress: liveRoute.incidentProgress)
        tracking.setConditionOverlays(reports: liveRoute.reports, flagged: liveRoute.flagged,
                                      selectedReportID: liveRoute.selectedReportID, showReports: liveRoute.showReports)
    }

    private func buildInterface(_ window: NSWindow) {
        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(srgbRed: 0.09, green: 0.06, blue: 0.14, alpha: 1).cgColor
        window.contentView = root

        let toolbar = NSView()
        toolbar.wantsLayer = true
        toolbar.layer?.backgroundColor = NSColor(srgbRed: 0.13, green: 0.09, blue: 0.18, alpha: 1).cgColor
        mode.target = self
        mode.action = #selector(selectMode)
        mode.selectedSegment = 0
        mode.setWidth(128, forSegment: 0)
        mode.setWidth(92, forSegment: 1)
        mode.setAccessibilityLabel("Bea mode")

        gpsButton.bezelStyle = .rounded
        gpsButton.controlSize = .regular
        gpsButton.toolTip = "Use the live UCR map in the investor demo"

        let divider = NSBox()
        divider.boxType = .separator
        let overlay = NSStackView(views: [status, retry])
        overlay.orientation = .vertical
        overlay.alignment = .centerX
        overlay.spacing = 14
        status.alignment = .center
        status.textColor = .secondaryLabelColor
        status.font = .systemFont(ofSize: 15, weight: .medium)
        retry.bezelStyle = .rounded
        retry.isHidden = true
        demo.underPageBackgroundColor = NSColor(srgbRed: 0.09, green: 0.06, blue: 0.14, alpha: 1)
        demo.navigationDelegate = self
        demo.setAccessibilityLabel("Bea investor demo")

        [toolbar, body].forEach { root.addSubview($0); $0.translatesAutoresizingMaskIntoConstraints = false }
        [mode, gpsButton, divider].forEach { toolbar.addSubview($0); $0.translatesAutoresizingMaskIntoConstraints = false }
        body.addSubview(demoArea)
        demoArea.translatesAutoresizingMaskIntoConstraints = false
        [demo, overlay].forEach { demoArea.addSubview($0); $0.translatesAutoresizingMaskIntoConstraints = false }
        pin(demo, to: demoArea)
        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: root.topAnchor),
            toolbar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: 42),
            mode.centerXAnchor.constraint(equalTo: toolbar.centerXAnchor),
            mode.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),
            gpsButton.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor, constant: -14),
            gpsButton.centerYAnchor.constraint(equalTo: toolbar.centerYAnchor),
            divider.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor),
            divider.bottomAnchor.constraint(equalTo: toolbar.bottomAnchor),
            body.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            body.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            body.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            demoArea.topAnchor.constraint(equalTo: body.topAnchor),
            demoArea.leadingAnchor.constraint(equalTo: body.leadingAnchor),
            demoArea.bottomAnchor.constraint(equalTo: body.bottomAnchor),
            demoFullWidth,
            overlay.centerXAnchor.constraint(equalTo: demoArea.centerXAnchor),
            overlay.centerYAnchor.constraint(equalTo: demoArea.centerYAnchor),
            overlay.widthAnchor.constraint(lessThanOrEqualToConstant: 450),
            overlay.leadingAnchor.constraint(greaterThanOrEqualTo: demoArea.leadingAnchor, constant: 20),
            overlay.trailingAnchor.constraint(lessThanOrEqualTo: demoArea.trailingAnchor, constant: -20),
        ])
    }

    private func pin(_ child: NSView, to container: NSView) {
        NSLayoutConstraint.activate([
            child.topAnchor.constraint(equalTo: container.topAnchor),
            child.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            child.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            child.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
    }

    @objc func toggleCampusGPS() {
        if trackingVisible {
            closeCampusGPS()
            return
        }
        guard modeIndex == 0, demoLoaded else { return }
        if !trackingViewLoaded {
            let panel = tracking.view
            trackingViewLoaded = true
            body.addSubview(panel)
            panel.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                panel.topAnchor.constraint(equalTo: body.topAnchor),
                panel.trailingAnchor.constraint(equalTo: body.trailingAnchor),
                panel.bottomAnchor.constraint(equalTo: body.bottomAnchor),
            ])
            let proportionalWidth = demoArea.widthAnchor.constraint(equalTo: body.widthAnchor, multiplier: 0.36)
            proportionalWidth.priority = .defaultHigh
            demoBesideGPS = [
                demoArea.trailingAnchor.constraint(equalTo: panel.leadingAnchor),
                demoArea.widthAnchor.constraint(greaterThanOrEqualToConstant: 340),
                demoArea.widthAnchor.constraint(lessThanOrEqualToConstant: 510),
                proportionalWidth,
            ]
        }
        demoFullWidth.isActive = false
        NSLayoutConstraint.activate(demoBesideGPS)
        trackingVisible = true
        tracking.view.isHidden = false
        gpsButton.title = "Back to demo map"
        gpsButton.toolTip = "Stop location updates and restore the offline map"
        syncMapMode()
        tracking.startTracking()
        updateLiveRoute()
    }

    private func closeCampusGPS() {
        guard trackingVisible else { return }
        tracking.stopTracking()
        tracking.view.isHidden = true
        trackingVisible = false
        NSLayoutConstraint.deactivate(demoBesideGPS)
        demoFullWidth.isActive = true
        gpsButton.title = "Use live GPS"
        gpsButton.toolTip = "Use the live UCR map in the investor demo"
        syncMapMode()
    }

    private func syncMapMode() {
        guard demoLoaded else { return }
        demo.evaluateJavaScript("document.documentElement.toggleAttribute('data-live-map', \(trackingVisible))")
    }

    @objc private func selectMode() {
        displayMode(mode.selectedSegment)
    }

    @objc func showInvestorDemo() { displayMode(0) }
    @objc func showLiveGPS() { displayMode(1) }

    private func displayMode(_ index: Int) {
        mode.selectedSegment = index
        modeIndex = index
        if index == 1 { closeCampusGPS() }
        if index == 1, !locationViewLoaded {
            let view = liveLocation.view
            locationViewLoaded = true
            body.addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
            pin(view, to: body)
        }
        if locationViewLoaded {
            if index == 0 { liveLocation.stopRequests() }
            liveLocation.view.isHidden = index == 0
        }
        updateVisibility()
    }

    @objc private func startDemo() {
        demoURL = nil
        demoLoaded = false
        startupFailed = false
        status.stringValue = "Starting the offline demo…"
        updateVisibility()
        server.start()
    }

    private func updateVisibility() {
        demoArea.isHidden = modeIndex != 0
        gpsButton.isHidden = modeIndex != 0
        gpsButton.isEnabled = demoLoaded
        demo.isHidden = modeIndex != 0 || !demoLoaded
        status.isHidden = modeIndex != 0 || demoLoaded
        retry.isHidden = modeIndex != 0 || !startupFailed
    }

    private func showError(_ message: String) {
        closeCampusGPS()
        demoLoaded = false
        startupFailed = true
        status.stringValue = message
        updateVisibility()
    }

    func stop() {
        closeCampusGPS()
        if locationViewLoaded { liveLocation.stopRequests() }
        server.stop()
    }

    private func isDemoURL(_ url: URL?) -> Bool {
        demoURL != nil && url?.scheme == "http" && url?.host == "127.0.0.1" && url?.port == demoURL?.port
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(isDemoURL(navigationAction.request.url) ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        demoLoaded = true
        syncMapMode()
        updateVisibility()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        showError("Bea couldn’t load the demo. Click Retry to try again.")
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        showError("Bea couldn’t load the demo. Click Retry to try again.")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        showError("The demo view closed unexpectedly. Click Retry to reload it.")
    }
}

private final class BeaDelegate: NSObject, NSApplicationDelegate {
    private var controller: BeaWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = BeaWindowController()
        self.controller = controller
        buildMenus(controller)
        controller.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.stop()
    }

    private func buildMenus(_ controller: BeaWindowController) {
        let menu = NSMenu()
        let app = NSMenu(title: "Bea")
        app.addItem(withTitle: "Quit Bea", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let edit = NSMenu(title: "Edit")
        for (label, action, key) in [
            ("Cut", "cut:", "x"), ("Copy", "copy:", "c"),
            ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a"),
        ] {
            edit.addItem(withTitle: label, action: NSSelectorFromString(action), keyEquivalent: key)
        }

        let view = NSMenu(title: "View")
        let demo = view.addItem(withTitle: "Investor Demo", action: #selector(BeaWindowController.showInvestorDemo), keyEquivalent: "1")
        let gps = view.addItem(withTitle: "Live GPS", action: #selector(BeaWindowController.showLiveGPS), keyEquivalent: "2")
        demo.target = controller
        gps.target = controller

        for submenu in [app, edit, view] {
            let item = NSMenuItem()
            item.submenu = submenu
            menu.addItem(item)
        }
        NSApp.mainMenu = menu
    }
}

@main
struct BeaApplication {
    static func main() {
        let application = NSApplication.shared
        let delegate = BeaDelegate()
        application.setActivationPolicy(.regular)
        application.delegate = delegate
        application.run()
        withExtendedLifetime(delegate) {}
    }
}
