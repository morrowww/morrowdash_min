import AppKit
import Foundation

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: DesktopCalendarWindow!
    private var viewController: CalendarViewController!
    private let calendarService = CalendarService()
    private let flipAnimator = WidgetFlipAnimator()
    private var refreshTimer: Timer?
    private var dockSyncTimer: Timer?
    private var lastSnapshot: CalendarSnapshot?
    private var lastFetchAt: Date = .distantPast
    private var isFlippedHidden = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupEditMenu()

        window = DesktopCalendarWindow()
        let initialFrame = DesktopCalendarWindow.computeDockedFrame()
        viewController = CalendarViewController()
        viewController.view.frame = NSRect(origin: .zero, size: initialFrame.size)
        window.contentViewController = viewController
        window.setFrame(initialFrame, display: true)
        flipAnimator.prepare(window: window)

        viewController.onRefreshRequested = { [weak self] in
            self?.fetchNow()
        }
        viewController.onAddFeed = { [weak self] name, url, color in
            guard let self = self else { return }
            let cleanURL = CalendarFeed.sanitizeURL(url)
            guard !cleanURL.isEmpty else { return }
            var list = CalendarWidgetSettings.shared.feeds
            if let idx = list.firstIndex(where: { $0.url == cleanURL }) {
                list[idx].name = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? list[idx].name : name
                list[idx].color = color
                list[idx].enabled = true
            } else {
                list.append(CalendarFeed(
                    id: UUID().uuidString,
                    name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                    url: cleanURL,
                    color: color,
                    enabled: true
                ))
            }
            CalendarWidgetSettings.shared.feeds = list
            self.fetchNow()
        }
        viewController.onRemoveFeed = { [weak self] id in
            guard let self = self else { return }
            var list = CalendarWidgetSettings.shared.feeds
            list.removeAll { $0.id == id }
            CalendarWidgetSettings.shared.feeds = list
            self.fetchNow()
        }
        viewController.onToggleFeed = { [weak self] id in
            guard let self = self else { return }
            var list = CalendarWidgetSettings.shared.feeds
            if let idx = list.firstIndex(where: { $0.id == id }) {
                list[idx].enabled.toggle()
                CalendarWidgetSettings.shared.feeds = list
                self.fetchNow()
            }
        }
        viewController.onWindowMoved = { [weak self] in
            guard let self = self else { return }
            let settings = CalendarWidgetSettings.shared
            settings.useCustomFrame = true
            settings.customOrigin = self.window.frame.origin
            settings.width = self.window.frame.width
            settings.height = self.window.frame.height
        }
        viewController.onResizeWidthDelta = { [weak self] delta in
            guard let self = self else { return }
            var f = self.window.frame
            let newW = min(max(f.width + delta, 280), 640)
            f.size.width = newW
            self.window.setFrame(f, display: true)
        }
        viewController.onResizeHeightDelta = { [weak self] delta in
            guard let self = self else { return }
            let screen = NSScreen.screens.first ?? NSScreen.main
            let minBottom = (screen?.frame.minY ?? 0) + DesktopCalendarWindow.bottomDockClearance
            var f = self.window.frame
            let topY = f.maxY
            let newH = min(max(f.height + delta, 260), topY - minBottom)
            f.size.height = newH
            f.origin.y = topY - newH
            self.window.setFrame(f, display: true)
        }
        viewController.onResizeEnded = { [weak self] in
            guard let self = self else { return }
            let settings = CalendarWidgetSettings.shared
            settings.useCustomFrame = true
            settings.customOrigin = self.window.frame.origin
            settings.width = self.window.frame.width
            settings.height = self.window.frame.height
        }
        viewController.onContextMenu = { [weak self] event, view in
            self?.showContextMenu(event: event, in: view)
        }

        window.orderFrontRegardless()
        fetchNow()

        startRefreshTimer()
        startDockSyncTimer()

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
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleTimeZoneOrDayChange),
            name: .NSSystemTimeZoneDidChange,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleTimeZoneOrDayChange),
            name: .NSCalendarDayChanged,
            object: nil
        )
    }

    /// Enables Cmd+V / Cmd+C / Cmd+X / Cmd+A inside the feed URL input field for an LSUIElement app.
    private func setupEditMenu() {
        let mainMenu = NSMenu()
        let editRoot = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editRoot.submenu = editMenu
        mainMenu.addItem(editRoot)
        NSApp.mainMenu = mainMenu
    }

    private func startRefreshTimer() {
        refreshTimer?.invalidate()
        guard !isFlippedHidden else { return }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 900, repeats: true) { [weak self] _ in
            guard let self = self, !self.isFlippedHidden else { return }
            self.fetchNow()
        }
        refreshTimer?.tolerance = 90
    }

    private func startDockSyncTimer() {
        dockSyncTimer?.invalidate()
        guard !isFlippedHidden else { return }
        dockSyncTimer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { [weak self] _ in
            guard let self = self, !self.isFlippedHidden, !CalendarWidgetSettings.shared.useCustomFrame else { return }
            self.window.updateDockedFrame(animated: true)
        }
        dockSyncTimer?.tolerance = 10.0
    }

    private func pauseAllTimers() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        dockSyncTimer?.invalidate()
        dockSyncTimer = nil
    }

    @objc private func handleScreenSleep() {
        pauseAllTimers()
        viewController.setSleeping(true)
    }

    @objc private func handleScreenWake() {
        guard !isFlippedHidden else { return }
        viewController.setSleeping(false)
        startRefreshTimer()
        startDockSyncTimer()
        if !CalendarWidgetSettings.shared.useCustomFrame {
            window.updateDockedFrame(animated: false)
        }
        if Date().timeIntervalSince(lastFetchAt) >= 900 {
            fetchNow()
        }
    }

    @objc private func handleWake() {
        guard !isFlippedHidden else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self = self, !self.isFlippedHidden else { return }
            self.fetchNow()
        }
    }

    @objc private func handleScreenChange() {
        if !isFlippedHidden {
            window.updateDockedFrame(animated: false)
        }
    }

    @objc private func handleDesktopFlipNotification(_ note: Notification) {
        let parsed = WidgetFlipAnimator.parsePayload(note.object)
        let hide = parsed.hide
        isFlippedHidden = hide
        let preset = CalendarWidgetSettings.shared.opacityPreset
        if hide {
            pauseAllTimers()
            viewController.setSleeping(true)
        }
        flipAnimator.animate(
            window: window,
            hide: hide,
            baseTime: parsed.baseTime,
            delay: hide ? 0.06 : 0.10,
            duration: 0.36,
            restAlpha: preset.alphaValue,
            onCompleted: { [weak self] isHiding in
                guard let self = self, !isHiding else { return }
                self.viewController.setSleeping(false)
                self.startRefreshTimer()
                self.startDockSyncTimer()
                if Date().timeIntervalSince(self.lastFetchAt) >= 900 {
                    self.fetchNow()
                }
            }
        )
    }

    @objc private func handleCalmModeNotification(_ note: Notification) {
        let enabled = (note.object as? String) == "true"
        viewController.setCalmMonochrome(enabled)
    }

    @objc private func handleTimeZoneOrDayChange() {
        NSTimeZone.resetSystemTimeZone()
        fetchNow()
    }

    private func fetchNow() {
        lastFetchAt = Date()
        let feeds = CalendarWidgetSettings.shared.feeds
        calendarService.fetchAll(feeds: feeds) { [weak self] snap in
            self?.lastSnapshot = snap
            self?.viewController.update(snapshot: snap)
        }
    }

    private func showContextMenu(event: NSEvent, in view: NSView) {
        let settings = CalendarWidgetSettings.shared
        let menu = NSMenu()

        let refreshItem = NSMenuItem(title: "Refresh Calendar", action: #selector(menuRefresh), keyEquivalent: "")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let feedsItem = NSMenuItem(title: "Manage Proton ICS Feeds…", action: #selector(menuManageFeeds), keyEquivalent: "")
        feedsItem.target = self
        menu.addItem(feedsItem)

        menu.addItem(.separator())

        let snapItem = NSMenuItem(title: "Snap Beside Antigravity Widget", action: #selector(menuSnapRightOfBattery), keyEquivalent: "")
        snapItem.target = self
        menu.addItem(snapItem)

        let floatItem = NSMenuItem(title: "Always on Top", action: #selector(menuToggleFloating), keyEquivalent: "")
        floatItem.target = self
        floatItem.state = settings.floatingMode ? .on : .off
        menu.addItem(floatItem)

        let opSub = NSMenu()
        for preset in CalendarOpacityPreset.allCases {
            let item = NSMenuItem(title: preset.label, action: #selector(menuSelectOpacity(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.rawValue
            item.state = (settings.opacityPreset == preset) ? .on : .off
            opSub.addItem(item)
        }
        let opRoot = NSMenuItem(title: "Opacity", action: nil, keyEquivalent: "")
        opRoot.submenu = opSub
        menu.addItem(opRoot)

        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "Quit Calendar Widget", action: #selector(menuQuit), keyEquivalent: "")
        quitItem.target = self
        menu.addItem(quitItem)

        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    @objc private func menuRefresh() { fetchNow() }
    @objc private func menuManageFeeds() { viewController.openFeedManager() }
    @objc private func menuSnapRightOfBattery() {
        CalendarWidgetSettings.shared.useCustomFrame = false
        window.updateDockedFrame(animated: true)
    }
    @objc private func menuToggleFloating() {
        let next = !CalendarWidgetSettings.shared.floatingMode
        CalendarWidgetSettings.shared.floatingMode = next
        window.applyMode(floating: next)
    }
    @objc private func menuSelectOpacity(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let preset = CalendarOpacityPreset(rawValue: raw) else { return }
        CalendarWidgetSettings.shared.opacityPreset = preset
        window.applyOpacity(preset)
    }
    @objc private func menuQuit() { NSApp.terminate(nil) }
}
