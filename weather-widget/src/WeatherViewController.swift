import AppKit
import WebKit

final class DraggableWeatherWebView: WKWebView {
    var onDragWindowStart: ((NSEvent) -> Void)?
    var onRightClickMenu: ((NSEvent) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        // Allow dragging from the top 14px padding or empty header gap without intercepting the city button or refresh button
        let loc = convert(event.locationInWindow, from: nil)
        let fromTop = bounds.height - loc.y
        if fromTop <= 14 || (fromTop <= 48 && loc.x > 190 && loc.x < bounds.width - 54) {
            onDragWindowStart?(event)
            return
        }
        // Make sure clicks on inputs/buttons focus the window cleanly so typing works immediately
        if let win = self.window {
            NSApp.activate(ignoringOtherApps: true)
            win.makeKey()
        }
        super.mouseDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClickMenu?(event)
    }
}

final class WeatherEdgeResizeHandleView: NSView {
    enum Edge { case right, bottom }
    let edge: Edge
    var onDragDelta: ((CGFloat) -> Void)?
    var onDragEnded: (() -> Void)?
    private var lastLoc: NSPoint = .zero

    init(edge: Edge) {
        self.edge = edge
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: edge == .right ? .resizeLeftRight : .resizeUpDown)
    }

    override func mouseDown(with event: NSEvent) { lastLoc = NSEvent.mouseLocation }
    override func mouseDragged(with event: NSEvent) {
        let cur = NSEvent.mouseLocation
        let delta = (edge == .right) ? (cur.x - lastLoc.x) : (lastLoc.y - cur.y)
        lastLoc = cur
        if abs(delta) > 0.25 { onDragDelta?(delta) }
    }
    override func mouseUp(with event: NSEvent) { onDragEnded?() }
}

final class WeatherViewController: NSViewController, WKScriptMessageHandler, WKNavigationDelegate {
    private var webView: DraggableWeatherWebView!
    private let rightHandle = WeatherEdgeResizeHandleView(edge: .right)
    private let bottomHandle = WeatherEdgeResizeHandleView(edge: .bottom)

    private var webReady = false
    private var pendingSnapshot: WeatherSnapshot?
    private var calmModeEnabled = WidgetFlipAnimator.readPersistedCalmMode()

    var onRefreshRequested: (() -> Void)?
    var onToggleUnit: (() -> Void)?
    var onSearchLocation: ((String) -> Void)?
    var onSelectLocation: ((WeatherLocation) -> Void)?
    var onResizeWidthDelta: ((CGFloat) -> Void)?
    var onResizeHeightDelta: ((CGFloat) -> Void)?
    var onResizeEnded: (() -> Void)?
    var onWindowMoved: (() -> Void)?
    var onContextMenu: ((NSEvent, NSView) -> Void)?

    override func loadView() {
        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.black.cgColor
        self.view = root
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupWebView()
    }

    private func setupWebView() {
        let contentController = WKUserContentController()
        contentController.add(self, name: "weather")

        let config = WKWebViewConfiguration()
        config.userContentController = contentController

        webView = DraggableWeatherWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.setValue(false, forKey: "drawsBackground")
        webView.translatesAutoresizingMaskIntoConstraints = false

        webView.onDragWindowStart = { [weak self] event in
            guard let self = self, let win = self.view.window else { return }
            win.performDrag(with: event)
            self.onWindowMoved?()
        }
        webView.onRightClickMenu = { [weak self] event in
            guard let self = self else { return }
            self.onContextMenu?(event, self.view)
        }

        rightHandle.translatesAutoresizingMaskIntoConstraints = false
        rightHandle.onDragDelta = { [weak self] d in self?.onResizeWidthDelta?(d) }
        rightHandle.onDragEnded = { [weak self] in self?.onResizeEnded?() }

        bottomHandle.translatesAutoresizingMaskIntoConstraints = false
        bottomHandle.onDragDelta = { [weak self] d in self?.onResizeHeightDelta?(d) }
        bottomHandle.onDragEnded = { [weak self] in self?.onResizeEnded?() }

        view.addSubview(webView)
        view.addSubview(rightHandle)
        view.addSubview(bottomHandle)

        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            rightHandle.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            rightHandle.topAnchor.constraint(equalTo: view.topAnchor),
            rightHandle.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            rightHandle.widthAnchor.constraint(equalToConstant: 6),

            bottomHandle.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomHandle.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottomHandle.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            bottomHandle.heightAnchor.constraint(equalToConstant: 6),
        ])

        loadHTML()
    }

    private func loadHTML() {
        let webDir: URL
        if let resURL = Bundle.main.resourceURL?.appendingPathComponent("web", isDirectory: true),
           FileManager.default.fileExists(atPath: resURL.appendingPathComponent("index.html").path) {
            webDir = resURL
        } else {
            webDir = URL(fileURLWithPath: "\(NSHomeDirectory())/WeatherWidget/web", isDirectory: true)
        }
        let indexURL = webDir.appendingPathComponent("index.html")
        webView.loadFileURL(indexURL, allowingReadAccessTo: webDir)
    }

    func setCalmMonochrome(_ enabled: Bool) {
        calmModeEnabled = enabled
        guard webReady else { return }
        webView.evaluateJavaScript("window.__setCalmMode && window.__setCalmMode(\(enabled ? "true" : "false"))", completionHandler: nil)
    }

    func update(snapshot: WeatherSnapshot) {
        pendingSnapshot = snapshot
        guard webReady else { return }
        pushBase64(snapshot, fn: "window.__updateWeather")
    }

    func pushSearchResults(_ results: [GeocodingResult]) {
        guard webReady else { return }
        pushBase64(results, fn: "window.__updateLocationResults")
    }

    func openLocationPicker() {
        guard webReady else { return }
        if let win = view.window {
            NSApp.activate(ignoringOtherApps: true)
            win.makeKey()
        }
        webView.evaluateJavaScript("window.__openLocationPicker()", completionHandler: nil)
    }

    private func pushBase64<T: Encodable>(_ value: T, fn: String) {
        do {
            let data = try JSONEncoder().encode(value)
            let b64 = data.base64EncodedString()
            webView.evaluateJavaScript("\(fn)('\(b64)')", completionHandler: nil)
        } catch {
            NSLog("WeatherWidget encode error: %@", error.localizedDescription)
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }

        switch type {
        case "ready":
            webReady = true
            setCalmMonochrome(calmModeEnabled)
            if let snap = pendingSnapshot {
                pushBase64(snap, fn: "window.__updateWeather")
            }
        case "refresh":
            onRefreshRequested?()
        case "toggleUnit":
            onToggleUnit?()
        case "focusInput":
            if let win = view.window {
                NSApp.activate(ignoringOtherApps: true)
                win.makeKey()
            }
        case "searchLocation":
            if let q = body["query"] as? String {
                onSearchLocation?(q)
            }
        case "selectLocation":
            if let name = body["name"] as? String,
               let lat = body["latitude"] as? Double,
               let lon = body["longitude"] as? Double {
                let loc = WeatherLocation(
                    name: name,
                    admin1: (body["admin1"] as? String) ?? "",
                    countryCode: (body["countryCode"] as? String) ?? "",
                    latitude: lat,
                    longitude: lon,
                    timezone: (body["timezone"] as? String) ?? "auto"
                )
                onSelectLocation?(loc)
            }
        default:
            break
        }
    }
}
