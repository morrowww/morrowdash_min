import AppKit
import WebKit

final class DraggableBatteryWebView: WKWebView {
    var onDragWindowStart: ((NSEvent) -> Void)?
    var onRightClickMenu: ((NSEvent) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        return true
    }

    override func mouseDown(with event: NSEvent) {
        // Allow dragging the borderless widget from the top 46px header band
        let loc = convert(event.locationInWindow, from: nil)
        if bounds.height - loc.y <= 46 && loc.x < bounds.width - 36 {
            onDragWindowStart?(event)
            return
        }
        super.mouseDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClickMenu?(event)
    }
}

final class EdgeResizeHandleView: NSView {
    enum Edge { case right, bottom }
    let edge: Edge
    var onDragDelta: ((CGFloat) -> Void)?
    var onDragEnded: (() -> Void)?

    private var lastLoc: NSPoint = .zero

    init(edge: Edge) {
        self.edge = edge
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: edge == .right ? .resizeLeftRight : .resizeUpDown)
    }

    override func mouseDown(with event: NSEvent) {
        lastLoc = NSEvent.mouseLocation
    }

    override func mouseDragged(with event: NSEvent) {
        let cur = NSEvent.mouseLocation
        let delta = (edge == .right) ? (cur.x - lastLoc.x) : (lastLoc.y - cur.y)
        lastLoc = cur
        if abs(delta) > 0.25 {
            onDragDelta?(delta)
        }
    }

    override func mouseUp(with event: NSEvent) {
        onDragEnded?()
    }
}

final class BatteryViewController: NSViewController, WKScriptMessageHandler, WKNavigationDelegate {
    private var webView: DraggableBatteryWebView!
    private let rightHandle = EdgeResizeHandleView(edge: .right)
    private let bottomHandle = EdgeResizeHandleView(edge: .bottom)

    private var webReady = false
    private var pendingSnapshot: BatterySnapshot?
    private var calmModeEnabled = WidgetFlipAnimator.readPersistedCalmMode()

    var onRefreshRequested: (() -> Void)?
    var onReorderDevices: (([String]) -> Void)?
    var onContentHeightChanged: ((CGFloat) -> Void)?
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
        contentController.add(self, name: "battery")

        let config = WKWebViewConfiguration()
        config.userContentController = contentController

        webView = DraggableBatteryWebView(frame: .zero, configuration: config)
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
            webDir = URL(fileURLWithPath: "\(NSHomeDirectory())/BatteryWidget/web", isDirectory: true)
        }
        let indexURL = webDir.appendingPathComponent("index.html")
        webView.loadFileURL(indexURL, allowingReadAccessTo: webDir)
    }

    func setCalmMonochrome(_ enabled: Bool) {
        calmModeEnabled = enabled
        guard webReady else { return }
        webView.evaluateJavaScript("window.__setCalmMode && window.__setCalmMode(\(enabled ? "true" : "false"))", completionHandler: nil)
    }

    func update(snapshot: BatterySnapshot) {
        pendingSnapshot = snapshot
        guard webReady else { return }
        pushSnapshot(snapshot)
    }

    private func pushSnapshot(_ snapshot: BatterySnapshot) {
        do {
            let data = try JSONEncoder().encode(snapshot)
            let b64 = data.base64EncodedString()
            webView.evaluateJavaScript("window.__updateBatteries('\(b64)')", completionHandler: nil)
        } catch {
            NSLog("Failed to encode battery snapshot: %@", error.localizedDescription)
        }
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }

        switch type {
        case "ready":
            webReady = true
            setCalmMonochrome(calmModeEnabled)
            if let snap = pendingSnapshot {
                pushSnapshot(snap)
            }
        case "refresh":
            onRefreshRequested?()
        case "reorder":
            if let order = body["order"] as? [String] {
                onReorderDevices?(order)
            }
        case "contentHeight":
            if let h = body["height"] as? Double {
                onContentHeightChanged?(CGFloat(h))
            } else if let h = body["height"] as? Int {
                onContentHeightChanged?(CGFloat(h))
            }
        default:
            break
        }
    }
}
