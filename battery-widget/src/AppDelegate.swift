import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var widgetWindow: DesktopBatteryWindow!
    private var batteryVC: BatteryViewController!
    private let monitor = BatteryMonitor()
    private let flipAnimator = WidgetFlipAnimator()
    private var statusItem: NSStatusItem!
    private var agyFollowTimer: Timer?
    private var lastObservedAgyFrame: NSRect = .zero
    private var lastMeasuredContentHeight: CGFloat = 420

    private var isWidgetHidden = false
    private var isFlippedHidden = false

    private var toggleFloatItem: NSMenuItem!
    private var showHideItem: NSMenuItem!
    private var launchAtLoginItem: NSMenuItem!
    private var layoutItems: [BatteryLayoutPreset: NSMenuItem] = [:]
    private var opacityItems: [BatteryOpacityPreset: NSMenuItem] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let settings = BatteryWidgetSettings.shared
        lastObservedAgyFrame = BatteryWidgetSettings.antigravityWidgetFrame()

        batteryVC = BatteryViewController()
        widgetWindow = DesktopBatteryWindow()
        widgetWindow.contentViewController = batteryVC
        widgetWindow.applyOpacity(settings.opacityPreset)
        widgetWindow.updateDockedFrame(animated: false)
        flipAnimator.prepare(window: widgetWindow)

        batteryVC.onRefreshRequested = { [weak self] in
            self?.monitor.forceRefresh()
        }
        batteryVC.onReorderDevices = { [weak self] newOrder in
            // Merge new visible order with any previously saved disconnected devices
            let existing = BatteryWidgetSettings.shared.deviceOrder
            let remaining = existing.filter { !newOrder.contains($0) }
            BatteryWidgetSettings.shared.deviceOrder = newOrder + remaining
            self?.monitor.forceRefresh()
        }
        batteryVC.onContentHeightChanged = { [weak self] naturalHeight in
            guard let self = self else { return }
            self.lastMeasuredContentHeight = naturalHeight
            if !self.isFlippedHidden && BatteryWidgetSettings.shared.layoutPreset == .adaptive {
                self.widgetWindow.updateAdaptiveHeight(naturalHeight, animated: true)
            }
        }
        batteryVC.onResizeWidthDelta = { [weak self] delta in
            guard let self = self else { return }
            var frame = self.widgetWindow.frame
            let newW = min(max(frame.width + delta, 150), 600)
            frame.size.width = newW
            self.widgetWindow.setFrame(frame, display: true)
        }
        batteryVC.onResizeHeightDelta = { [weak self] delta in
            guard let self = self else { return }
            let preset = BatteryWidgetSettings.shared.layoutPreset
            if preset == .tall || preset == .adaptive {
                BatteryWidgetSettings.shared.layoutPreset = .compact
            }
            var frame = self.widgetWindow.frame
            let newH = min(max(frame.height + delta, 220), 1100)
            let topY = frame.maxY
            frame.size.height = newH
            frame.origin.y = topY - newH
            self.widgetWindow.setFrame(frame, display: true)
        }
        batteryVC.onResizeEnded = { [weak self] in
            guard let self = self else { return }
            BatteryWidgetSettings.shared.width = self.widgetWindow.frame.width
            BatteryWidgetSettings.shared.height = self.widgetWindow.frame.height
            self.syncMenuStates()
        }
        batteryVC.onWindowMoved = { [weak self] in
            guard let self = self else { return }
            BatteryWidgetSettings.shared.customOrigin = self.widgetWindow.frame.origin
            self.syncMenuStates()
        }
        batteryVC.onContextMenu = { [weak self] event, view in
            guard let self = self else { return }
            let menu = self.buildMenu()
            NSMenu.popUpContextMenu(menu, with: event, for: view)
        }

        monitor.onUpdate = { [weak self] snapshot in
            self?.batteryVC.update(snapshot: snapshot)
        }
        monitor.start()

        setupStatusItem()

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

        let wsnc = NSWorkspace.shared.notificationCenter
        wsnc.addObserver(self, selector: #selector(handleScreenSleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        wsnc.addObserver(self, selector: #selector(handleScreenWake), name: NSWorkspace.screensDidWakeNotification, object: nil)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        // Gently follow CalendarWidget / AntigravityWidget frame changes at low power (paused while screen sleeps)
        startFollowTimer()

        widgetWindow.orderFront(nil)
    }

    private func startFollowTimer() {
        agyFollowTimer?.invalidate()
        guard !isFlippedHidden else { return }
        agyFollowTimer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { [weak self] _ in
            guard let self = self, !self.isFlippedHidden else { return }
            guard !BatteryWidgetSettings.shared.useCustomOrigin else { return }
            let cur = BatteryWidgetSettings.liveWeatherWidgetFrame() ?? BatteryWidgetSettings.antigravityWidgetFrame()
            let moved = abs(cur.maxX - self.lastObservedAgyFrame.maxX) > 2
                || abs(cur.minY - self.lastObservedAgyFrame.minY) > 2
                || abs(cur.height - self.lastObservedAgyFrame.height) > 2
            if moved {
                self.lastObservedAgyFrame = cur
                self.widgetWindow.updateDockedFrame(animated: true)
            }
        }
        agyFollowTimer?.tolerance = 10.0
    }

    @objc private func handleScreenSleep() {
        agyFollowTimer?.invalidate()
        agyFollowTimer = nil
        monitor.pause()
    }

    @objc private func handleScreenWake() {
        guard !isFlippedHidden else { return }
        monitor.resume()
        startFollowTimer()
    }

    func applicationWillTerminate(_ notification: Notification) {
        agyFollowTimer?.invalidate()
        monitor.stop()
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let icon = NSImage(systemSymbolName: "battery.100.bolt", accessibilityDescription: "Battery Telemetry Widget")
            icon?.isTemplate = true
            button.image = icon
            button.toolTip = "Battery Telemetry Desktop Widget"
        }

        let menu = buildMenu()
        menu.delegate = self
        statusItem.menu = menu
        syncMenuStates()
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        layoutItems.removeAll()
        opacityItems.removeAll()

        toggleFloatItem = NSMenuItem(
            title: widgetWindow.isFloatingMode ? "Pin Back to Desktop" : "Float on Top",
            action: #selector(menuToggleFloat),
            keyEquivalent: ""
        )
        toggleFloatItem.target = self
        menu.addItem(toggleFloatItem)

        showHideItem = NSMenuItem(
            title: isWidgetHidden ? "Show Widget" : "Hide Widget",
            action: #selector(menuToggleVisibility),
            keyEquivalent: ""
        )
        showHideItem.target = self
        menu.addItem(showHideItem)

        menu.addItem(.separator())

        let refreshItem = NSMenuItem(
            title: "Refresh Devices Now",
            action: #selector(menuRefresh),
            keyEquivalent: "r"
        )
        refreshItem.target = self
        menu.addItem(refreshItem)

        let snapItem = NSMenuItem(
            title: "Snap Right of Calendar",
            action: #selector(menuSnapBesideAgy),
            keyEquivalent: ""
        )
        snapItem.target = self
        menu.addItem(snapItem)

        let resetOrderItem = NSMenuItem(
            title: "Reset Device Order",
            action: #selector(menuResetDeviceOrder),
            keyEquivalent: ""
        )
        resetOrderItem.target = self
        menu.addItem(resetOrderItem)

        menu.addItem(.separator())

        let layoutParent = NSMenuItem(title: "Size & Layout", action: nil, keyEquivalent: "")
        let layoutMenu = NSMenu()
        for preset in BatteryLayoutPreset.allCases {
            let item = NSMenuItem(title: preset.title, action: #selector(menuSelectLayout(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.rawValue
            layoutMenu.addItem(item)
            layoutItems[preset] = item
        }
        layoutMenu.addItem(.separator())
        let dragHint = NSMenuItem(title: "Tip: Drag header to move, edges to resize", action: nil, keyEquivalent: "")
        dragHint.isEnabled = false
        layoutMenu.addItem(dragHint)
        layoutParent.submenu = layoutMenu
        menu.addItem(layoutParent)

        let opacityParent = NSMenuItem(title: "Opacity", action: nil, keyEquivalent: "")
        let opacityMenu = NSMenu()
        for preset in BatteryOpacityPreset.allCases {
            let item = NSMenuItem(title: preset.title, action: #selector(menuSelectOpacity(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.rawValue
            opacityMenu.addItem(item)
            opacityItems[preset] = item
        }
        opacityParent.submenu = opacityMenu
        menu.addItem(opacityParent)

        menu.addItem(.separator())

        launchAtLoginItem = NSMenuItem(
            title: "Launch at Login",
            action: #selector(menuToggleLaunchAtLogin),
            keyEquivalent: ""
        )
        launchAtLoginItem.target = self
        menu.addItem(launchAtLoginItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit Battery Widget",
            action: #selector(menuQuit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        syncMenuStates()
    }

    private func syncMenuStates() {
        let settings = BatteryWidgetSettings.shared
        toggleFloatItem?.title = widgetWindow.isFloatingMode ? "Pin Back to Desktop" : "Float on Top"
        showHideItem?.title = isWidgetHidden ? "Show Widget" : "Hide Widget"
        launchAtLoginItem?.state = LaunchAgentManager.isEnabled ? .on : .off

        for (preset, item) in layoutItems {
            item.state = (settings.layoutPreset == preset) ? .on : .off
        }
        for (preset, item) in opacityItems {
            item.state = (settings.opacityPreset == preset) ? .on : .off
        }
    }

    // MARK: - Actions

    @objc private func screenParametersChanged() {
        if !isFlippedHidden {
            widgetWindow.updateDockedFrame(animated: false)
        }
    }

    @objc private func handleDesktopFlipNotification(_ note: Notification) {
        let parsed = WidgetFlipAnimator.parsePayload(note.object)
        let hide = parsed.hide
        isFlippedHidden = hide
        isWidgetHidden = hide
        let preset = BatteryWidgetSettings.shared.opacityPreset
        flipAnimator.animate(
            window: widgetWindow,
            hide: hide,
            baseTime: parsed.baseTime,
            delay: hide ? 0.20 : 0.00,
            duration: 0.36,
            restAlpha: preset.alphaValue,
            onStateWillChange: { [weak self] isHiding in
                if !isHiding {
                    self?.monitor.start()
                    self?.startFollowTimer()
                }
            },
            onCompleted: { [weak self] isHiding in
                if isHiding {
                    self?.agyFollowTimer?.invalidate()
                    self?.agyFollowTimer = nil
                    self?.monitor.stop()
                }
            }
        )
        syncMenuStates()
    }

    @objc private func handleCalmModeNotification(_ note: Notification) {
        let enabled = (note.object as? String) == "true"
        batteryVC.setCalmMonochrome(enabled)
    }

    @objc private func menuToggleFloat() {
        if isWidgetHidden {
            isWidgetHidden = false
            widgetWindow.orderFront(nil)
        }
        widgetWindow.applyMode(floating: !widgetWindow.isFloatingMode)
        widgetWindow.orderFront(nil)
        syncMenuStates()
    }

    @objc private func menuToggleVisibility() {
        isWidgetHidden.toggle()
        if isWidgetHidden {
            widgetWindow.orderOut(nil)
        } else {
            widgetWindow.orderFront(nil)
        }
        syncMenuStates()
    }

    @objc private func menuRefresh() {
        monitor.forceRefresh()
    }

    @objc private func menuSnapBesideAgy() {
        BatteryWidgetSettings.shared.useCustomOrigin = false
        lastObservedAgyFrame = BatteryWidgetSettings.antigravityWidgetFrame()
        widgetWindow.updateDockedFrame(animated: true)
        syncMenuStates()
    }

    @objc private func menuResetDeviceOrder() {
        BatteryWidgetSettings.shared.deviceOrder = []
        monitor.forceRefresh()
    }

    @objc private func menuSelectLayout(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let preset = BatteryLayoutPreset(rawValue: raw) else { return }
        let settings = BatteryWidgetSettings.shared
        settings.layoutPreset = preset
        settings.width = preset.defaultWidth
        if preset == .adaptive {
            settings.height = lastMeasuredContentHeight
            widgetWindow.updateDockedFrame(animated: true)
            widgetWindow.updateAdaptiveHeight(lastMeasuredContentHeight, animated: true)
        } else {
            if let h = preset.defaultHeight {
                settings.height = h
            }
            widgetWindow.updateDockedFrame(animated: true)
        }
        syncMenuStates()
    }

    @objc private func menuSelectOpacity(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let preset = BatteryOpacityPreset(rawValue: raw) else { return }
        BatteryWidgetSettings.shared.opacityPreset = preset
        widgetWindow.applyOpacity(preset)
        syncMenuStates()
    }

    @objc private func menuToggleLaunchAtLogin() {
        LaunchAgentManager.setEnabled(!LaunchAgentManager.isEnabled)
        syncMenuStates()
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}
