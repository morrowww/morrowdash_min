import AppKit
import Foundation

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: DesktopNowPlayingWindow!
    private var viewController: NowPlayingViewController!
    private let mediaService = MediaService()
    private let ytmService = YouTubeMusicService.shared
    private let playerEngine = YouTubePlayerEngine()
    private let flipAnimator = WidgetFlipAnimator()
    private let notesStore = NotesStore.shared
    private let hotKeyManager = NowPlayingHotKeyManager()
    private var isShowingNotes = false

    private var pollTimer: Timer?
    private var dockSyncTimer: Timer?
    private var lastSnapshot: NowPlayingSnapshot?
    private var lastPlayerPosition: Double = 0
    private var upNextQueue: [YTMTrack] = []
    private var playHistory: [YTMTrack] = []
    private var isFlippedHidden = false
    private var isScreenAsleep = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupEditMenu()

        window = DesktopNowPlayingWindow()
        let initialFrame = DesktopNowPlayingWindow.computeDockedFrame()
        viewController = NowPlayingViewController(playerWebView: playerEngine.webView)
        viewController.view.frame = NSRect(origin: .zero, size: initialFrame.size)
        window.contentViewController = viewController
        window.setFrame(initialFrame, display: true)
        flipAnimator.prepare(window: window)

        // Load saved Listen Again and Rolling Notes immediately
        viewController.pushRecentTracks(ytmService.getRecentTracks())
        viewController.pushNotes(notesStore.getPayload())

        // Global Option+A shortcut: smoothly flip YouTube Music <-> Rolling Notepad
        hotKeyManager.registerOptionA { [weak self] in
            self?.toggleNotesFlip()
        }

        // Wire built-in YouTube Music playback & account history sync callbacks
        playerEngine.onStateUpdate = { [weak self] st in
            self?.handleEmbeddedPlayerState(st)
        }
        playerEngine.onAuthStateChanged = { [weak self] signedIn in
            self?.viewController.setAuthState(signedIn: signedIn)
        }
        playerEngine.onHistorySynced = { [weak self] listenAgain, quickPicks in
            guard let self = self else { return }
            if !listenAgain.isEmpty {
                let updated = self.ytmService.replaceWithListenAgain(listenAgain)
                self.viewController.pushRecentTracks(updated)
            }
            if !quickPicks.isEmpty {
                self.viewController.pushQuickPicks(quickPicks)
            }
        }

        viewController.onSearch = { [weak self] query in
            self?.ytmService.searchSongs(query: query) { tracks in
                self?.viewController.pushSearchResults(tracks)
            }
        }

        viewController.onPlayTrack = { [weak self] track in
            self?.handlePlaySelection(track)
        }

        viewController.onCommand = { [weak self] cmd in
            self?.handleTransportCommand(cmd)
        }

        viewController.onSeek = { [weak self] fraction in
            guard let self = self else { return }
            if self.playerEngine.isLoaded {
                self.playerEngine.seek(fraction: fraction)
            } else {
                self.mediaService.seek(to: fraction)
                self.scheduleFastPoll(delay: 0.25)
            }
        }

        viewController.onVolumeDelta = { [weak self] delta in
            self?.mediaService.nudgeVolume(deltaPct: delta)
            self?.scheduleFastPoll(delay: 0.14)
        }

        viewController.onVolumeSet = { [weak self] pct in
            let clamped = min(100, max(0, pct))
            DispatchQueue.global(qos: .userInitiated).async {
                MediaService.setSystemVolume(Float32(clamped) / 100.0)
            }
            self?.scheduleFastPoll(delay: 0.12)
        }

        viewController.onOpenPlayer = { [weak self] in
            guard let self = self else { return }
            if let track = self.playerEngine.currentTrack,
               let url = URL(string: "https://music.youtube.com/watch?v=\(track.videoId)") {
                NSWorkspace.shared.open(url)
            } else {
                self.mediaService.openActivePlayerApp()
            }
        }

        viewController.onOpenSignIn = { [weak self] in
            self?.playerEngine.openSignInWindow()
        }

        viewController.onSyncHistory = { [weak self] in
            self?.playerEngine.checkAuthAndSyncIfSignedIn()
        }

        viewController.onSaveNotes = { [weak self] payload in
            self?.notesStore.savePayload(payload)
        }

        viewController.onNotesFlipToggled = { [weak self] showNotes in
            self?.setNotesFlipped(showNotes)
        }

        viewController.onRefresh = { [weak self] in
            self?.pollNow(force: true)
        }

        viewController.onWindowMoved = { [weak self] in
            guard let self = self else { return }
            let settings = NowPlayingSettings.shared
            settings.useCustomFrame = true
            settings.customOrigin = self.window.frame.origin
            settings.width = self.window.frame.width
            settings.height = self.window.frame.height
        }

        viewController.onContextMenu = { [weak self] event, view in
            self?.showContextMenu(event: event, in: view)
        }

        mediaService.onMetadataUpdated = { [weak self] in
            self?.pollNow(force: true)
        }

        window.orderFrontRegardless()
        pollNow(force: true)
        playerEngine.checkAuthAndSyncIfSignedIn()
        startTimers()

        let wsnc = NSWorkspace.shared.notificationCenter
        wsnc.addObserver(self, selector: #selector(handleWake), name: NSWorkspace.didWakeNotification, object: nil)
        wsnc.addObserver(self, selector: #selector(handleScreenSleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        wsnc.addObserver(self, selector: #selector(handleScreenWake), name: NSWorkspace.screensDidWakeNotification, object: nil)

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleDesktopFlipNotification(_:)),
            name: WidgetFlipAnimator.notificationName,
            object: nil
        )
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleCalmModeNotification(_:)),
            name: WidgetFlipAnimator.calmModeNotificationName,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScreenChange),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    // MARK: - Embedded YouTube Music Player Control

    private func handlePlaySelection(_ item: YTMTrack) {
        // 1. Direct song or video
        if !item.videoId.isEmpty {
            playEmbeddedTrack(item, pushCurrentToHistory: true)
            return
        }
        // 2. Playlist / Album / Artist Radio with playlistId
        if let pid = item.playlistId, !pid.isEmpty {
            ytmService.fetchPlaylistTracks(playlistId: pid) { [weak self] tracks in
                guard let self = self, let first = tracks.first else { return }
                self.upNextQueue = Array(tracks.dropFirst())
                self.viewController.pushUpNextTracks(self.upNextQueue)
                self.playEmbeddedTrack(first, pushCurrentToHistory: true)
            }
            return
        }
        // 3. Artist card (e.g., Lorn, Bibi Babydoll) -> play their top song + queue their tracks
        ytmService.searchSongs(query: item.title) { [weak self] tracks in
            guard let self = self, let first = tracks.first else { return }
            self.upNextQueue = Array(tracks.dropFirst())
            self.viewController.pushUpNextTracks(self.upNextQueue)
            self.playEmbeddedTrack(first, pushCurrentToHistory: true)
        }
    }

    private func playEmbeddedTrack(_ track: YTMTrack, pushCurrentToHistory: Bool) {
        if pushCurrentToHistory, let prev = playerEngine.currentTrack, prev.videoId != track.videoId {
            playHistory.append(prev)
            if playHistory.count > 25 { playHistory.removeFirst() }
        }

        lastPlayerPosition = 0
        playerEngine.play(track: track)

        // Update Recently Played immediately
        let updatedRecent = ytmService.recordPlayed(track)
        viewController.pushRecentTracks(updatedRecent)

        // Push optimistic snapshot immediately so UI feels instant
        let (vol, muted) = MediaService.readSystemVolume()
        let snap = NowPlayingSnapshot(
            source: "YT MUSIC",
            title: track.title,
            artist: track.artist,
            album: track.album,
            artworkDataURL: track.artworkURL,
            isPlaying: true,
            positionSec: 0,
            durationSec: track.durationSec,
            canSeek: true,
            volumePct: vol,
            isMuted: muted
        )
        lastSnapshot = snap
        viewController.update(snapshot: snap, currentVideoId: track.videoId)

        // Refresh Up Next Radio queue in background (excluding currently playing track)
        ytmService.fetchUpNext(videoId: track.videoId) { [weak self] queue in
            guard let self = self else { return }
            let filtered = queue.filter { $0.videoId != track.videoId }
            if !filtered.isEmpty {
                self.upNextQueue = filtered
                self.viewController.pushUpNextTracks(filtered)
            }
        }
    }

    private func handleEmbeddedPlayerState(_ st: EmbeddedPlayerState) {
        guard playerEngine.isLoaded, let track = playerEngine.currentTrack else { return }
        lastPlayerPosition = st.positionSec

        if st.ended {
            playNextTrack()
            return
        }

        let (vol, muted) = MediaService.readSystemVolume()
        let dur = st.durationSec > 0 ? st.durationSec : track.durationSec
        let snap = NowPlayingSnapshot(
            source: st.isAd ? "YT AD" : "YT MUSIC",
            title: st.isAd ? "Ad Playing…" : track.title,
            artist: st.isAd ? "YouTube Music" : track.artist,
            album: st.isAd ? "" : track.album,
            artworkDataURL: track.artworkURL,
            isPlaying: st.isPlaying,
            positionSec: st.positionSec,
            durationSec: dur,
            canSeek: !st.isAd && dur > 0,
            volumePct: vol,
            isMuted: muted
        )
        if snap != lastSnapshot {
            lastSnapshot = snap
            viewController.update(snapshot: snap, currentVideoId: track.videoId)
        }
    }

    private func handleTransportCommand(_ cmd: String) {
        if playerEngine.isLoaded {
            switch cmd {
            case "playpause":
                playerEngine.togglePlayPause()
            case "next":
                playNextTrack()
            case "prev":
                playPreviousTrack()
            default:
                break
            }
            return
        }

        // If built-in player isn't loaded and external system is idle, play most recent track on Play
        if cmd == "playpause",
           (lastSnapshot?.source == "IDLE" || lastSnapshot == nil),
           let firstRecent = ytmService.getRecentTracks().first {
            playEmbeddedTrack(firstRecent, pushCurrentToHistory: false)
            return
        }

        mediaService.sendCommand(cmd)
        scheduleFastPoll(delay: 0.28)
    }

    private func playNextTrack() {
        if !upNextQueue.isEmpty {
            let next = upNextQueue.removeFirst()
            viewController.pushUpNextTracks(upNextQueue)
            playEmbeddedTrack(next, pushCurrentToHistory: true)
            return
        }
        // Fallback to another recent track if queue is empty
        let recent = ytmService.getRecentTracks()
        if let curId = playerEngine.currentTrack?.videoId,
           let next = recent.first(where: { $0.videoId != curId }) {
            playEmbeddedTrack(next, pushCurrentToHistory: true)
        }
    }

    private func playPreviousTrack() {
        if lastPlayerPosition > 4.0 {
            playerEngine.seek(fraction: 0)
            return
        }
        if let prev = playHistory.popLast() {
            playEmbeddedTrack(prev, pushCurrentToHistory: false)
            return
        }
        playerEngine.seek(fraction: 0)
    }

    // MARK: - Timers & System Polling

    private func startTimers() {
        stopTimers()
        guard !isFlippedHidden, !isScreenAsleep else { return }

        // Battery-friendly coalesced timers (zero subprocesses when idle; 30s locked-frame check)
        pollTimer = Timer.scheduledTimer(withTimeInterval: 8.0, repeats: true) { [weak self] _ in
            self?.pollNow(force: false)
        }
        pollTimer?.tolerance = 2.0

        dockSyncTimer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { [weak self] _ in
            guard let self = self, !self.isFlippedHidden else { return }
            self.window.updateDockedFrame(animated: false)
        }
        dockSyncTimer?.tolerance = 10.0
    }

    private func stopTimers() {
        pollTimer?.invalidate()
        pollTimer = nil
        dockSyncTimer?.invalidate()
        dockSyncTimer = nil
    }

    private func scheduleFastPoll(delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.pollNow(force: true)
        }
    }

    private func pollNow(force: Bool) {
        guard !isFlippedHidden, !isScreenAsleep else { return }

        // When built-in YouTube Music player is active, only refresh system volume without overriding track state
        if playerEngine.isLoaded {
            if let cur = lastSnapshot {
                let (vol, muted) = MediaService.readSystemVolume()
                if force || vol != cur.volumePct || muted != cur.isMuted {
                    let updated = NowPlayingSnapshot(
                        source: cur.source,
                        title: cur.title,
                        artist: cur.artist,
                        album: cur.album,
                        artworkDataURL: cur.artworkDataURL,
                        isPlaying: cur.isPlaying,
                        positionSec: cur.positionSec,
                        durationSec: cur.durationSec,
                        canSeek: cur.canSeek,
                        volumePct: vol,
                        isMuted: muted
                    )
                    lastSnapshot = updated
                    viewController.update(snapshot: updated, currentVideoId: playerEngine.currentTrack?.videoId)
                }
            }
            return
        }

        mediaService.poll { [weak self] snap in
            guard let self = self, !self.playerEngine.isLoaded else { return }
            if !force, snap == self.lastSnapshot { return }
            self.lastSnapshot = snap
            self.viewController.update(snapshot: snap, currentVideoId: nil)
        }
    }

    @objc private func handleWake() {
        isScreenAsleep = false
        startTimers()
        pollNow(force: true)
    }

    @objc private func handleScreenSleep() {
        isScreenAsleep = true
        stopTimers()
    }

    @objc private func handleScreenWake() {
        isScreenAsleep = false
        startTimers()
        pollNow(force: true)
    }

    @objc private func handleScreenChange() {
        if !NowPlayingSettings.shared.useCustomFrame {
            window.updateDockedFrame(animated: false)
        }
    }

    @objc private func handleDesktopFlipNotification(_ note: Notification) {
        let (hide, baseTime) = WidgetFlipAnimator.parsePayload(note.object)
        let restAlpha = NowPlayingSettings.shared.opacityPreset.alphaValue
        // Domino wave: Top Deck spanning Col 2+3
        let delay: TimeInterval = hide ? 0.11 : 0.06
        flipAnimator.animate(
            window: window,
            hide: hide,
            baseTime: baseTime,
            delay: delay,
            duration: 0.36,
            restAlpha: restAlpha,
            onStateWillChange: { [weak self] hidden in
                guard let self = self else { return }
                self.isFlippedHidden = hidden
                if hidden {
                    self.stopTimers()
                    self.viewController.setUiSleeping(true)
                    self.playerEngine.setFlipSleeping(true)
                } else {
                    self.viewController.setUiSleeping(false)
                    self.playerEngine.setFlipSleeping(false)
                }
            },
            onCompleted: { [weak self] hidden in
                if !hidden {
                    self?.startTimers()
                    self?.pollNow(force: true)
                }
            }
        )
    }

    @objc private func handleCalmModeNotification(_ note: Notification) {
        let enabled = ((note.object as? String) == "true") || WidgetFlipAnimator.readPersistedCalmMode()
        viewController.setCalmMonochrome(enabled)
    }

    // MARK: - Option+A Rolling Notepad Flip

    private func toggleNotesFlip() {
        guard !isFlippedHidden else { return }
        setNotesFlipped(!isShowingNotes)
    }

    private func setNotesFlipped(_ showNotes: Bool) {
        isShowingNotes = showNotes
        if showNotes {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKey()
        }
        viewController.setNotesFlipped(showNotes)
    }

    // MARK: - Context Menu

    private func showContextMenu(event: NSEvent, in view: NSView) {
        let menu = NSMenu()
        let settings = NowPlayingSettings.shared

        let flipItem = NSMenuItem(
            title: isShowingNotes ? "Flip to YouTube Music (⌥A)" : "Flip to Notepad (⌥A)",
            action: #selector(menuToggleNotesFlip),
            keyEquivalent: ""
        )
        flipItem.target = self
        menu.addItem(flipItem)
        menu.addItem(.separator())

        let signInItem = NSMenuItem(title: "Sign in to YouTube Music…", action: #selector(menuSignIn), keyEquivalent: "")
        signInItem.target = self
        menu.addItem(signInItem)

        if playerEngine.isLoaded {
            let stopItem = NSMenuItem(title: "Stop Built-in Player", action: #selector(menuStopPlayer), keyEquivalent: "")
            stopItem.target = self
            menu.addItem(stopItem)
        }

        let openItem = NSMenuItem(title: "Open in Browser", action: #selector(menuOpenPlayer), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        menu.addItem(.separator())

        let snapItem = NSMenuItem(title: "Snap Above Weather", action: #selector(menuSnapDocked), keyEquivalent: "")
        snapItem.target = self
        menu.addItem(snapItem)

        let floatItem = NSMenuItem(title: "Always on Top", action: #selector(menuToggleFloating), keyEquivalent: "")
        floatItem.target = self
        floatItem.state = settings.floatingMode ? .on : .off
        menu.addItem(floatItem)

        let opacityItem = NSMenuItem(title: "Opacity", action: nil, keyEquivalent: "")
        let opacitySub = NSMenu()
        for preset in NowPlayingOpacityPreset.allCases {
            let item = NSMenuItem(title: preset.label, action: #selector(menuSetOpacity(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.rawValue
            item.state = (settings.opacityPreset == preset) ? .on : .off
            opacitySub.addItem(item)
        }
        opacityItem.submenu = opacitySub
        menu.addItem(opacityItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Now Playing Widget", action: #selector(menuQuit), keyEquivalent: "")
        quitItem.target = self
        menu.addItem(quitItem)

        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    @objc private func menuToggleNotesFlip() {
        toggleNotesFlip()
    }

    @objc private func menuSignIn() {
        playerEngine.openSignInWindow()
    }

    @objc private func menuStopPlayer() {
        playerEngine.stopAndUnload()
        upNextQueue = []
        viewController.pushUpNextTracks([])
        lastSnapshot = nil
        pollNow(force: true)
    }

    @objc private func menuOpenPlayer() {
        if let track = playerEngine.currentTrack,
           let url = URL(string: "https://music.youtube.com/watch?v=\(track.videoId)") {
            NSWorkspace.shared.open(url)
        } else {
            mediaService.openActivePlayerApp()
        }
    }

    @objc private func menuSnapDocked() {
        NowPlayingSettings.shared.useCustomFrame = false
        window.updateDockedFrame(animated: true)
    }

    @objc private func menuToggleFloating() {
        let next = !NowPlayingSettings.shared.floatingMode
        NowPlayingSettings.shared.floatingMode = next
        window.applyMode(floating: next)
    }

    @objc private func menuSetOpacity(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let preset = NowPlayingOpacityPreset(rawValue: raw) else { return }
        NowPlayingSettings.shared.opacityPreset = preset
        window.applyOpacity(preset)
    }

    private func setupEditMenu() {
        let mainMenu = NSMenu()
        let editRoot = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editRoot.submenu = editMenu
        mainMenu.addItem(editRoot)
        NSApp.mainMenu = mainMenu
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}
