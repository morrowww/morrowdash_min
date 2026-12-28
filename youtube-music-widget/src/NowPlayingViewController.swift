import AppKit
import Foundation
import WebKit

final class DraggableNowPlayingWebView: WKWebView {
    var onContextMenu: ((NSEvent, NSView) -> Void)?
    var onWindowMoved: (() -> Void)?

    private var dragStartMouse: NSPoint = .zero
    private var dragStartOrigin: NSPoint = .zero
    private var isDraggingWindow = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        return true
    }

    override func rightMouseDown(with event: NSEvent) {
        onContextMenu?(event, self)
    }

    override func mouseDown(with event: NSEvent) {
        // Position is locked — never drag the window; simply focus for clicking/typing
        if let win = window {
            NSApp.activate(ignoringOtherApps: true)
            win.makeKey()
        }
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        super.mouseDragged(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
    }
}

final class NowPlayingViewController: NSViewController, WKScriptMessageHandler, WKNavigationDelegate {
    var onCommand: ((String) -> Void)?
    var onSeek: ((Double) -> Void)?
    var onVolumeDelta: ((Int) -> Void)?
    var onVolumeSet: ((Int) -> Void)?
    var onOpenPlayer: (() -> Void)?
    var onRefresh: (() -> Void)?
    var onSearch: ((String) -> Void)?
    var onPlayTrack: ((YTMTrack) -> Void)?
    var onOpenSignIn: (() -> Void)?
    var onSyncHistory: (() -> Void)?
    var onSaveNotes: ((NotesPayload) -> Void)?
    var onNotesFlipToggled: ((Bool) -> Void)?
    var onWindowMoved: (() -> Void)?
    var onContextMenu: ((NSEvent, NSView) -> Void)?

    private let playerWebView: WKWebView
    private var webView: DraggableNowPlayingWebView!
    private var isPageReady = false
    private var pendingSnapshot: NowPlayingSnapshot?
    private var pendingRecent: [YTMTrack] = []
    private var pendingQuickPicks: [YTMTrack] = []
    private var pendingUpNext: [YTMTrack] = []
    private var pendingNotes: NotesPayload?
    private var pendingSignedIn: Bool = false
    private var calmModePending: Bool = WidgetFlipAnimator.readPersistedCalmMode()

    init(playerWebView: WKWebView) {
        self.playerWebView = playerWebView
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 690, height: 451))
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.clear.cgColor
        self.view = container

        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "nowplaying")

        webView = DraggableNowPlayingWebView(frame: container.bounds, configuration: config)
        webView.autoresizingMask = [.width, .height]
        webView.navigationDelegate = self
        webView.setValue(false, forKey: "drawsBackground")
        webView.onContextMenu = { [weak self] ev, v in self?.onContextMenu?(ev, v) }
        webView.onWindowMoved = { [weak self] in self?.onWindowMoved?() }
        container.addSubview(webView)

        loadLocalHTML()
    }

    private func loadLocalHTML() {
        if let resURL = Bundle.main.resourceURL?.appendingPathComponent("web/index.html"),
           FileManager.default.fileExists(atPath: resURL.path) {
            webView.loadFileURL(resURL, allowingReadAccessTo: resURL.deletingLastPathComponent())
            return
        }
        let devURL = URL(fileURLWithPath: "\(NSHomeDirectory())/NowPlayingWidget/web/index.html")
        if FileManager.default.fileExists(atPath: devURL.path) {
            webView.loadFileURL(devURL, allowingReadAccessTo: devURL.deletingLastPathComponent())
        }
    }

    func update(snapshot: NowPlayingSnapshot, currentVideoId: String? = nil) {
        pendingSnapshot = snapshot
        guard isPageReady else { return }
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        let b64 = data.base64EncodedString()
        let vidJS = currentVideoId.map { "'\($0)'" } ?? "null"
        webView.evaluateJavaScript("window.__updateNowPlaying('\(b64)', \(vidJS))", completionHandler: nil)
    }

    func pushSearchResults(_ tracks: [YTMTrack]) {
        guard isPageReady, let data = try? JSONEncoder().encode(tracks) else { return }
        let b64 = data.base64EncodedString()
        webView.evaluateJavaScript("window.__setSearchResults('\(b64)')", completionHandler: nil)
    }

    func pushRecentTracks(_ tracks: [YTMTrack]) {
        pendingRecent = tracks
        guard isPageReady, let data = try? JSONEncoder().encode(tracks) else { return }
        let b64 = data.base64EncodedString()
        webView.evaluateJavaScript("window.__setRecentTracks('\(b64)')", completionHandler: nil)
    }

    func pushQuickPicks(_ tracks: [YTMTrack]) {
        pendingQuickPicks = tracks
        guard isPageReady, let data = try? JSONEncoder().encode(tracks) else { return }
        let b64 = data.base64EncodedString()
        webView.evaluateJavaScript("window.__setQuickPicks('\(b64)')", completionHandler: nil)
    }

    func pushUpNextTracks(_ tracks: [YTMTrack]) {
        pendingUpNext = tracks
        guard isPageReady, let data = try? JSONEncoder().encode(tracks) else { return }
        let b64 = data.base64EncodedString()
        webView.evaluateJavaScript("window.__setUpNextTracks('\(b64)')", completionHandler: nil)
    }

    func setCalmMonochrome(_ enabled: Bool) {
        calmModePending = enabled
        guard isPageReady else { return }
        webView.evaluateJavaScript("window.__setCalmMode(\(enabled ? "true" : "false"))", completionHandler: nil)
    }

    func setAuthState(signedIn: Bool) {
        pendingSignedIn = signedIn
        guard isPageReady else { return }
        webView.evaluateJavaScript("window.__setAuthState(\(signedIn ? "true" : "false"))", completionHandler: nil)
    }

    func pushNotes(_ payload: NotesPayload) {
        pendingNotes = payload
        guard isPageReady, let data = try? JSONEncoder().encode(payload) else { return }
        let b64 = data.base64EncodedString()
        webView.evaluateJavaScript("window.__setNotes('\(b64)')", completionHandler: nil)
    }

    func setNotesFlipped(_ showNotes: Bool) {
        guard isPageReady else { return }
        webView.evaluateJavaScript("window.__setNotesFlipped(\(showNotes ? "true" : "false"))", completionHandler: nil)
    }

    func setUiSleeping(_ sleeping: Bool) {
        guard isPageReady else { return }
        webView.evaluateJavaScript("window.__setUiSleeping && window.__setUiSleeping(\(sleeping ? "true" : "false"))", completionHandler: nil)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "nowplaying", let dict = message.body as? [String: Any],
              let type = dict["type"] as? String else { return }

        switch type {
        case "ready":
            isPageReady = true
            setCalmMonochrome(calmModePending)
            setAuthState(signedIn: pendingSignedIn)
            pushRecentTracks(pendingRecent)
            pushQuickPicks(pendingQuickPicks)
            pushUpNextTracks(pendingUpNext)
            if let notes = pendingNotes { pushNotes(notes) }
            if let snap = pendingSnapshot {
                update(snapshot: snap)
            }
        case "command":
            if let cmd = dict["cmd"] as? String {
                onCommand?(cmd)
            }
        case "seek":
            if let frac = dict["fraction"] as? Double {
                onSeek?(frac)
            }
        case "volumeDelta":
            if let delta = dict["delta"] as? Int {
                onVolumeDelta?(delta)
            }
        case "volumeSet":
            if let pct = dict["pct"] as? Int {
                onVolumeSet?(pct)
            }
        case "search":
            if let q = dict["query"] as? String {
                onSearch?(q)
            }
        case "playTrack":
            if let trackObj = dict["track"],
               let jsonData = try? JSONSerialization.data(withJSONObject: trackObj),
               let track = try? JSONDecoder().decode(YTMTrack.self, from: jsonData) {
                onPlayTrack?(track)
            }
        case "openPlayer":
            onOpenPlayer?()
        case "openSignIn":
            onOpenSignIn?()
        case "syncHistory":
            onSyncHistory?()
        case "saveNotes":
            if let payloadObj = dict["payload"],
               let jsonData = try? JSONSerialization.data(withJSONObject: payloadObj),
               let decoded = try? JSONDecoder().decode(NotesPayload.self, from: jsonData) {
                onSaveNotes?(decoded)
            }
        case "toggleNotesFlip":
            if let show = dict["showNotes"] as? Bool {
                onNotesFlipToggled?(show)
            }
        case "refresh":
            onRefresh?()
        default:
            break
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if !isPageReady {
            isPageReady = true
            setCalmMonochrome(calmModePending)
            setAuthState(signedIn: pendingSignedIn)
            pushRecentTracks(pendingRecent)
            pushQuickPicks(pendingQuickPicks)
            pushUpNextTracks(pendingUpNext)
            if let notes = pendingNotes { pushNotes(notes) }
            if let snap = pendingSnapshot {
                update(snapshot: snap)
            }
        }
    }
}
