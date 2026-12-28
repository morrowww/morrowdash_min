import AppKit
import WebKit

final class DraggableCalendarWebView: WKWebView {
    var onDragWindowStart: ((NSEvent) -> Void)?
    var onRightClickMenu: ((NSEvent) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        // Drag the widget from the top-left header area (leaving top-right refresh button clickable)
        let loc = convert(event.locationInWindow, from: nil)
        if bounds.height - loc.y <= 48 && loc.x < bounds.width - 66 {
            onDragWindowStart?(event)
            return
        }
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

final class CalendarEdgeResizeHandleView: NSView {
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

final class CalendarViewController: NSViewController, WKScriptMessageHandler, WKNavigationDelegate {
    private var webView: DraggableCalendarWebView!
    private let rightHandle = CalendarEdgeResizeHandleView(edge: .right)
    private let bottomHandle = CalendarEdgeResizeHandleView(edge: .bottom)

    private var webReady = false
    private var pendingSnapshot: CalendarSnapshot?
    private var calmModeEnabled = WidgetFlipAnimator.readPersistedCalmMode()

    var onRefreshRequested: (() -> Void)?
    var onAddFeed: ((String, String, String) -> Void)?
    var onRemoveFeed: ((String) -> Void)?
    var onToggleFeed: ((String) -> Void)?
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
        contentController.add(self, name: "calendar")

        let config = WKWebViewConfiguration()
        config.userContentController = contentController

        webView = DraggableCalendarWebView(frame: .zero, configuration: config)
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
            webDir = URL(fileURLWithPath: "\(NSHomeDirectory())/CalendarWidget/web", isDirectory: true)
        }
        let indexURL = webDir.appendingPathComponent("index.html")
        webView.loadFileURL(indexURL, allowingReadAccessTo: webDir)
    }

    func setCalmMonochrome(_ enabled: Bool) {
        calmModeEnabled = enabled
        guard webReady else { return }
        webView.evaluateJavaScript("window.__setCalmMode && window.__setCalmMode(\(enabled ? "true" : "false"))", completionHandler: nil)
    }

    func setSleeping(_ sleeping: Bool) {
        guard webReady else { return }
        webView.evaluateJavaScript("window.__setSleeping && window.__setSleeping(\(sleeping ? "true" : "false"))", completionHandler: nil)
    }

    func update(snapshot: CalendarSnapshot) {
        pendingSnapshot = snapshot
        guard webReady else { return }
        pushBase64(snapshot, fn: "window.__updateCalendar")
    }

    func openFeedManager() {
        guard webReady else { return }
        if let win = view.window {
            NSApp.activate(ignoringOtherApps: true)
            win.makeKey()
        }
        webView.evaluateJavaScript("window.__openFeedManager()", completionHandler: nil)
    }

    func pasteIntoActiveInput() {
        guard webReady, let text = NSPasteboard.general.string(forType: .string) else { return }
        let b64 = Data(text.utf8).base64EncodedString()
        webView.evaluateJavaScript("window.__pasteText && window.__pasteText('\(b64)')", completionHandler: nil)
    }

    private func pushBase64<T: Encodable>(_ value: T, fn: String) {
        do {
            let data = try JSONEncoder().encode(value)
            let b64 = data.base64EncodedString()
            webView.evaluateJavaScript("\(fn)('\(b64)')", completionHandler: nil)
        } catch {
            NSLog("CalendarWidget encode error: %@", error.localizedDescription)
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
                pushBase64(snap, fn: "window.__updateCalendar")
            }
        case "refresh":
            onRefreshRequested?()
        case "focusInput":
            if let win = view.window {
                NSApp.activate(ignoringOtherApps: true)
                win.makeKey()
            }
        case "addFeed":
            let name = (body["name"] as? String) ?? ""
            let url = (body["url"] as? String) ?? ""
            let color = (body["color"] as? String) ?? "#b86bff"
            onAddFeed?(name, url, color)
        case "removeFeed":
            if let id = body["id"] as? String {
                onRemoveFeed?(id)
            }
        case "toggleFeed":
            if let id = body["id"] as? String {
                onToggleFeed?(id)
            }
        case "openMaps":
            if let loc = (body["location"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !loc.isEmpty {
                openLocationInFirefoxGoogleMaps(loc)
            }
        case "openUrl":
            if let urlStr = body["url"] as? String, let url = URL(string: urlStr) {
                let browser = (body["browser"] as? String)?.lowercased() ?? ""
                openURL(url, preferFirefox: browser == "firefox")
            }
        default:
            break
        }
    }

    private func openLocationInFirefoxGoogleMaps(_ location: String) {
        // If the event location is already a direct URL (e.g., maps.app.goo.gl), open it directly
        if location.lowercased().hasPrefix("http://") || location.lowercased().hasPrefix("https://"),
           let direct = URL(string: location) {
            openURL(direct, preferFirefox: true)
            return
        }

        // Fold diacritics (e.g., Café -> Cafe) and use Google Maps ?q=
        // so both international street addresses and named venues resolve to their real place card + red pin.
        let cleaned = location
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\n", with: ", ")
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
            .trimmingCharacters(in: .whitespacesAndNewlines)

        var comps = URLComponents(string: "https://www.google.com/maps")!
        comps.queryItems = [URLQueryItem(name: "q", value: cleaned)]
        if let url = comps.url {
            openURL(url, preferFirefox: true)
        }
    }

    private func openURL(_ url: URL, preferFirefox: Bool) {
        if preferFirefox {
            let candidates = [
                "/Applications/Firefox.app",
                "\(NSHomeDirectory())/Applications/Firefox.app",
                "/Applications/Firefox Developer Edition.app",
                "/Applications/Firefox Nightly.app"
            ]
            if let appPath = candidates.first(where: { FileManager.default.fileExists(atPath: $0) }) {
                let appURL = URL(fileURLWithPath: appPath)
                let cfg = NSWorkspace.OpenConfiguration()
                cfg.activates = true
                NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: cfg, completionHandler: nil)
                return
            }
        }
        NSWorkspace.shared.open(url)
    }
}
