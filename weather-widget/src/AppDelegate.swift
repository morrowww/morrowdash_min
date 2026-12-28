import AppKit
import Foundation

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: DesktopWeatherWindow!
    private var viewController: WeatherViewController!
    private let weatherService = WeatherService()
    private let flipAnimator = WidgetFlipAnimator()
    private var refreshTimer: Timer?
    private var dockSyncTimer: Timer?
    private var lastSnapshot: WeatherSnapshot?
    private var lastFetchAt: Date = .distantPast
    private var isFlippedHidden = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        window = DesktopWeatherWindow()
        let initialFrame = DesktopWeatherWindow.computeDockedFrame()
        viewController = WeatherViewController()
        viewController.view.frame = NSRect(origin: .zero, size: initialFrame.size)
        window.contentViewController = viewController
        window.setFrame(initialFrame, display: true)
        flipAnimator.prepare(window: window)

        viewController.onRefreshRequested = { [weak self] in
            self?.fetchNow()
        }
        viewController.onToggleUnit = { [weak self] in
            guard let self = self else { return }
            WeatherWidgetSettings.shared.useFahrenheit.toggle()
            self.fetchNow()
        }
        viewController.onSearchLocation = { [weak self] query in
            self?.weatherService.searchLocations(query: query) { results in
                self?.viewController.pushSearchResults(results)
            }
        }
        viewController.onSelectLocation = { [weak self] loc in
            WeatherWidgetSettings.shared.location = loc
            self?.fetchNow()
        }
        viewController.onWindowMoved = { [weak self] in
            guard let self = self else { return }
            let settings = WeatherWidgetSettings.shared
            settings.useCustomFrame = true
            settings.customOrigin = self.window.frame.origin
            settings.width = self.window.frame.width
            settings.height = self.window.frame.height
        }
        viewController.onResizeWidthDelta = { [weak self] delta in
            guard let self = self else { return }
            var f = self.window.frame
            let newW = min(max(f.width + delta, 280), 600)
            f.size.width = newW
            self.window.setFrame(f, display: true)
        }
        viewController.onResizeHeightDelta = { [weak self] delta in
            guard let self = self else { return }
            let screen = NSScreen.screens.first ?? NSScreen.main
            let minBottom = (screen?.frame.minY ?? 0) + DesktopWeatherWindow.bottomDockClearance
            var f = self.window.frame
            let topY = f.maxY
            let newH = min(max(f.height + delta, 280), topY - minBottom)
            f.size.height = newH
            f.origin.y = topY - newH
            self.window.setFrame(f, display: true)
        }
        viewController.onResizeEnded = { [weak self] in
            guard let self = self else { return }
            let settings = WeatherWidgetSettings.shared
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
            guard let self = self, !self.isFlippedHidden, !WeatherWidgetSettings.shared.useCustomFrame else { return }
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
    }

    @objc private func handleScreenWake() {
        guard !isFlippedHidden else { return }
        startRefreshTimer()
        startDockSyncTimer()
        if !WeatherWidgetSettings.shared.useCustomFrame {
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
        let preset = WeatherWidgetSettings.shared.opacityPreset
        if hide {
            pauseAllTimers()
        }
        flipAnimator.animate(
            window: window,
            hide: hide,
            baseTime: parsed.baseTime,
            delay: hide ? 0.14 : 0.04,
            duration: 0.36,
            restAlpha: preset.alphaValue,
            onCompleted: { [weak self] isHiding in
                guard let self = self, !isHiding else { return }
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

    private func fetchNow() {
        lastFetchAt = Date()
        let settings = WeatherWidgetSettings.shared
        weatherService.fetchWeather(for: settings.location, useFahrenheit: false) { [weak self] snap in
            self?.lastSnapshot = snap
            self?.viewController.update(snapshot: snap)
        }
    }

    private func showContextMenu(event: NSEvent, in view: NSView) {
        let settings = WeatherWidgetSettings.shared
        let menu = NSMenu()

        let refreshItem = NSMenuItem(title: "Refresh Forecast", action: #selector(menuRefresh), keyEquivalent: "")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let locItem = NSMenuItem(title: "Set Location…", action: #selector(menuChangeLocation), keyEquivalent: "")
        locItem.target = self
        menu.addItem(locItem)

        menu.addItem(.separator())

        let snapItem = NSMenuItem(title: "Snap Below Music Widget", action: #selector(menuSnapUnderBattery), keyEquivalent: "")
        snapItem.target = self
        menu.addItem(snapItem)

        let floatItem = NSMenuItem(title: "Always on Top", action: #selector(menuToggleFloating), keyEquivalent: "")
        floatItem.target = self
        floatItem.state = settings.floatingMode ? .on : .off
        menu.addItem(floatItem)

        let opSub = NSMenu()
        for preset in WeatherOpacityPreset.allCases {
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
        let quitItem = NSMenuItem(title: "Quit Weather Widget", action: #selector(menuQuit), keyEquivalent: "")
        quitItem.target = self
        menu.addItem(quitItem)

        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    @objc private func menuRefresh() { fetchNow() }
    @objc private func menuChangeLocation() { viewController.openLocationPicker() }
    @objc private func menuToggleUnit() {
        WeatherWidgetSettings.shared.useFahrenheit.toggle()
        fetchNow()
    }
    @objc private func menuSnapUnderBattery() {
        WeatherWidgetSettings.shared.useCustomFrame = false
        window.updateDockedFrame(animated: true)
    }
    @objc private func menuToggleFloating() {
        let next = !WeatherWidgetSettings.shared.floatingMode
        WeatherWidgetSettings.shared.floatingMode = next
        window.applyMode(floating: next)
    }
    @objc private func menuSelectOpacity(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let preset = WeatherOpacityPreset(rawValue: raw) else { return }
        WeatherWidgetSettings.shared.opacityPreset = preset
        window.applyOpacity(preset)
    }
    @objc private func menuQuit() { NSApp.terminate(nil) }
}
