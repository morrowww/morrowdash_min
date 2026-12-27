import AppKit
import Carbon

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var widgetWindow: DesktopWidgetWindow!
    private var terminalVC: TerminalViewController!
    private var statusItem: NSStatusItem!
    private let hotKeyManager = HotKeyManager()
    private let flipAnimator = WidgetFlipAnimator()

    private var previousFrontmostApp: NSRunningApplication?
    private var isWidgetHidden = false
    private var isDesktopFlipped = false
    private var isCalmMonochrome = WidgetFlipAnimator.readPersistedCalmMode()
    private var savedAnimStateBeforeFlip: String?

    private var toggleFloatItem: NSMenuItem!
    private var flipAllItem: NSMenuItem!
    private var calmModeItem: NSMenuItem!
    private var showHideItem: NSMenuItem!
    private var launchAtLoginItem: NSMenuItem!
    private var autoScrollTopItem: NSMenuItem!
    private var sizeItems: [(CGSize, NSMenuItem)] = []
    private var opacityItems: [WidgetOpacityPreset: NSMenuItem] = [:]
    private var hotKeyItems: [HotKeyPreset: NSMenuItem] = [:]
    private var fontSizeItems: [Int: NSMenuItem] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupMainMenu()

        let settings = WidgetSettings.shared

        terminalVC = TerminalViewController()
        widgetWindow = DesktopWidgetWindow(width: settings.width, height: settings.height)
        widgetWindow.contentViewController = terminalVC
        widgetWindow.applyOpacity(settings.opacityPreset)
        widgetWindow.updateWindowFrame(width: settings.width, height: settings.height, animated: false)
        flipAnimator.prepare(window: widgetWindow)

        terminalVC.onRequestFocusWindow = { [weak self] in
            self?.activateWindowForMouseClick()
        }
        terminalVC.onWindowMoved = { [weak self] in
            guard let self = self else { return }
            let screen = NSScreen.screens.first ?? NSScreen.main
            let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1512, height: 950)
            let y = visible.minY + DesktopWidgetWindow.bottomDockClearance
            let fullH = max(DesktopWidgetWindow.minHeight, visible.maxY - DesktopWidgetWindow.edgeInsetTop - y)
            var frame = self.widgetWindow.frame
            frame.origin.y = y
            frame.size.height = fullH
            self.widgetWindow.setFrame(frame, display: true, animate: true)
            WidgetSettings.shared.customOrigin = frame.origin
        }
        terminalVC.onFontSizeChanged = { [weak self] _ in
            self?.syncMenuStates()
        }

        setupStatusItem()
        registerHotKey(settings.hotKeyPreset)
        registerGlobalSuiteHotKeys()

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
            selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        widgetWindow.orderFront(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKeyManager.unregisterAll()
        restorePortraitAnimIfSaved()
        terminalVC.shutdown()
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: "Quit Antigravity Widget",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        let copyItem = NSMenuItem(title: "Copy", action: #selector(menuCopy), keyEquivalent: "c")
        copyItem.target = self
        editMenu.addItem(copyItem)
        let pasteItem = NSMenuItem(title: "Paste", action: #selector(menuPaste), keyEquivalent: "v")
        pasteItem.target = self
        editMenu.addItem(pasteItem)
        let selectAllItem = NSMenuItem(title: "Select All", action: #selector(menuSelectAll), keyEquivalent: "a")
        selectAllItem.target = self
        editMenu.addItem(selectAllItem)
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let icon = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: "AgyAssistant Widget")
            icon?.isTemplate = true
            button.image = icon
            button.toolTip = "AgyAssistant Desktop Widget"
        }

        let menu = NSMenu()
        menu.delegate = self

        toggleFloatItem = NSMenuItem(
            title: "Float on Top (\(WidgetSettings.shared.hotKeyPreset.title))",
            action: #selector(menuToggleFloat),
            keyEquivalent: ""
        )
        toggleFloatItem.target = self
        menu.addItem(toggleFloatItem)

        flipAllItem = NSMenuItem(
            title: "Flip All Widgets Away (⌥W)",
            action: #selector(menuToggleFlipAll),
            keyEquivalent: ""
        )
        flipAllItem.target = self
        menu.addItem(flipAllItem)

        calmModeItem = NSMenuItem(
            title: "Calm Monochrome Mode (⌥E)",
            action: #selector(menuToggleCalmMode),
            keyEquivalent: ""
        )
        calmModeItem.target = self
        menu.addItem(calmModeItem)

        showHideItem = NSMenuItem(
            title: "Hide Widget",
            action: #selector(menuToggleVisibility),
            keyEquivalent: ""
        )
        showHideItem.target = self
        menu.addItem(showHideItem)

        menu.addItem(.separator())

        let swapAssistantItem = NSMenuItem(
            title: "Switch Antigravity ↔ Gemini (⌥Q)",
            action: #selector(menuToggleAssistant),
            keyEquivalent: ""
        )
        swapAssistantItem.target = self
        menu.addItem(swapAssistantItem)

        let newConvItem = NSMenuItem(
            title: "Restart Session (Fresh)",
            action: #selector(menuNewConversation),
            keyEquivalent: ""
        )
        newConvItem.target = self
        menu.addItem(newConvItem)

        let continueConvItem = NSMenuItem(
            title: "Continue Last Conversation",
            action: #selector(menuContinueConversation),
            keyEquivalent: ""
        )
        continueConvItem.target = self
        menu.addItem(continueConvItem)

        autoScrollTopItem = NSMenuItem(
            title: "Start Replies at Top of Message",
            action: #selector(menuToggleAutoScrollTop),
            keyEquivalent: ""
        )
        autoScrollTopItem.target = self
        menu.addItem(autoScrollTopItem)

        menu.addItem(.separator())

        // Window Size submenu
        let sizeParent = NSMenuItem(title: "Window Size", action: nil, keyEquivalent: "")
        let sizeMenu = NSMenu()
        let fullH = max(660, (NSScreen.screens.first?.visibleFrame.height ?? 1131) - DesktopWidgetWindow.edgeInsetTop - DesktopWidgetWindow.bottomDockClearance)
        let presets: [(String, CGSize)] = [
            ("Compact (520 × 580)", CGSize(width: 520, height: 580)),
            ("Default (580 × 660)", CGSize(width: 580, height: 660)),
            ("Tall (580 × Full Height)", CGSize(width: 580, height: fullH)),
            ("Wide & Tall (900 × Full Height)", CGSize(width: 900, height: fullH)),
            ("Ultra-Wide (1280 × Full Height)", CGSize(width: 1280, height: fullH))
        ]
        for (label, sz) in presets {
            let item = NSMenuItem(title: label, action: #selector(menuSelectSize(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = NSValue(size: sz)
            sizeMenu.addItem(item)
            sizeItems.append((sz, item))
        }
        sizeMenu.addItem(.separator())
        let resetPos = NSMenuItem(title: "Reset Position (Top-Left)", action: #selector(menuResetPosition), keyEquivalent: "")
        resetPos.target = self
        sizeMenu.addItem(resetPos)
        let dragHint = NSMenuItem(title: "Locked top-to-bottom (drag top edge to reposition X)", action: nil, keyEquivalent: "")
        dragHint.isEnabled = false
        sizeMenu.addItem(dragHint)
        sizeParent.submenu = sizeMenu
        menu.addItem(sizeParent)

        // Opacity submenu
        let opacityParent = NSMenuItem(title: "Opacity", action: nil, keyEquivalent: "")
        let opacityMenu = NSMenu()
        for preset in WidgetOpacityPreset.allCases {
            let item = NSMenuItem(title: preset.title, action: #selector(menuSelectOpacity(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.rawValue
            opacityMenu.addItem(item)
            opacityItems[preset] = item
        }
        opacityParent.submenu = opacityMenu
        menu.addItem(opacityParent)

        // Font Size submenu
        let fontParent = NSMenuItem(title: "Font Size", action: nil, keyEquivalent: "")
        let fontMenu = NSMenu()
        for size in [11, 12, 13, 14, 15] {
            let item = NSMenuItem(title: "\(size) pt", action: #selector(menuSelectFontSize(_:)), keyEquivalent: "")
            item.target = self
            item.tag = size
            fontMenu.addItem(item)
            fontSizeItems[size] = item
        }
        fontParent.submenu = fontMenu
        menu.addItem(fontParent)

        // Hotkey submenu
        let hotKeyParent = NSMenuItem(title: "Float Hotkey", action: nil, keyEquivalent: "")
        let hotKeyMenu = NSMenu()
        for preset in HotKeyPreset.allCases {
            let item = NSMenuItem(title: preset.title, action: #selector(menuSelectHotKey(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.rawValue
            hotKeyMenu.addItem(item)
            hotKeyItems[preset] = item
        }
        hotKeyParent.submenu = hotKeyMenu
        menu.addItem(hotKeyParent)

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
            title: "Quit Antigravity Widget",
            action: #selector(menuQuit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        syncMenuStates()
    }

    func menuWillOpen(_ menu: NSMenu) {
        syncMenuStates()
    }

    private func syncMenuStates() {
        let settings = WidgetSettings.shared
        let hk = settings.hotKeyPreset.title

        toggleFloatItem.title = widgetWindow.isFloatingMode
            ? "Pin Back to Desktop (\(hk))"
            : "Float on Top (\(hk))"

        flipAllItem?.title = isDesktopFlipped
            ? "Flip All Widgets Back (⌥W)"
            : "Flip All Widgets Away (⌥W)"

        calmModeItem?.state = isCalmMonochrome ? .on : .off

        showHideItem.title = isWidgetHidden ? "Show Widget" : "Hide Widget"
        launchAtLoginItem.state = LaunchAgentManager.isEnabled ? .on : .off
        autoScrollTopItem.state = WidgetSettings.shared.autoScrollTopOfReply ? .on : .off

        for (sz, item) in sizeItems {
            let matchW = abs(widgetWindow.frame.width - sz.width) < 8
            let matchH = abs(widgetWindow.frame.height - sz.height) < 8
            item.state = (matchW && matchH) ? .on : .off
        }
        for (preset, item) in opacityItems {
            item.state = (settings.opacityPreset == preset) ? .on : .off
        }
        for (preset, item) in hotKeyItems {
            item.state = (settings.hotKeyPreset == preset) ? .on : .off
        }
        for (size, item) in fontSizeItems {
            item.state = (settings.fontSize == size) ? .on : .off
        }
    }

    private func registerHotKey(_ preset: HotKeyPreset) {
        WidgetSettings.shared.hotKeyPreset = preset
        hotKeyManager.register(preset: preset) { [weak self] in
            self?.toggleFloatingMode()
        }
        syncMenuStates()
    }

    private func registerGlobalSuiteHotKeys() {
        // Option + W: Domino-wave 3D flip all 4 desktop widgets away / back
        hotKeyManager.registerCustom(
            id: HotKeyManager.flipAllHotKeyID,
            keyCode: UInt32(kVK_ANSI_W),
            modifiers: UInt32(optionKey)
        ) { [weak self] in
            self?.broadcastDesktopFlipToggle()
        }

        // Option + Q: Switch Antigravity <-> Gemini (replaces F2)
        hotKeyManager.registerCustom(
            id: HotKeyManager.switchModelHotKeyID,
            keyCode: UInt32(kVK_ANSI_Q),
            modifiers: UInt32(optionKey)
        ) { [weak self] in
            guard let self = self, !self.isDesktopFlipped, !self.isWidgetHidden else { return }
            self.terminalVC.toggleAssistantMode()
        }

        // Option + E: Toggle low-brightness black & white monochrome across all 4 widgets
        hotKeyManager.registerCustom(
            id: HotKeyManager.calmModeHotKeyID,
            keyCode: UInt32(kVK_ANSI_E),
            modifiers: UInt32(optionKey)
        ) { [weak self] in
            self?.broadcastCalmModeToggle()
        }
    }

    private func broadcastCalmModeToggle() {
        let nextCalm = !isCalmMonochrome
        WidgetFlipAnimator.writePersistedCalmMode(nextCalm)
        DistributedNotificationCenter.default().postNotificationName(
            WidgetFlipAnimator.calmModeNotificationName,
            object: nextCalm ? "true" : "false",
            userInfo: nil,
            deliverImmediately: true
        )
    }

    @objc private func handleCalmModeNotification(_ note: Notification) {
        let enabled = (note.object as? String) == "true"
        isCalmMonochrome = enabled
        terminalVC.setCalmMonochrome(enabled)
        syncMenuStates()
    }

    private func broadcastDesktopFlipToggle() {
        let nextHidden = !isDesktopFlipped
        let payload = WidgetFlipAnimator.makePayload(hide: nextHidden, leadTime: 0.06)
        DistributedNotificationCenter.default().postNotificationName(
            WidgetFlipAnimator.notificationName,
            object: payload,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    @objc private func handleDesktopFlipNotification(_ note: Notification) {
        let parsed = WidgetFlipAnimator.parsePayload(note.object)
        let hide = parsed.hide
        isDesktopFlipped = hide
        isWidgetHidden = hide

        // If floating while flipping away, pin back calmly before hiding
        if hide && widgetWindow.isFloatingMode {
            widgetWindow.applyMode(floating: false)
        }

        let preset = WidgetSettings.shared.opacityPreset
        flipAnimator.animate(
            window: widgetWindow,
            hide: hide,
            baseTime: parsed.baseTime,
            delay: hide ? 0.00 : 0.16,
            duration: 0.36,
            restAlpha: preset.alphaValue,
            onStateWillChange: { [weak self] isHiding in
                if !isHiding {
                    self?.restorePortraitAnimIfSaved()
                }
            },
            onCompleted: { [weak self] isHiding in
                if isHiding {
                    self?.pausePortraitAnimForFlip()
                }
            }
        )
        syncMenuStates()
    }

    private func pausePortraitAnimForFlip() {
        let cfg = "\(NSHomeDirectory())/.config/agy-assistant"
        let statePath = "\(cfg)/anim_state"
        let pidPath = "\(cfg)/anim.pid"
        let cur = (try? String(contentsOfFile: statePath, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? "on"
        if cur == "on" || cur == "fast" {
            savedAnimStateBeforeFlip = cur
            try? "still\n".write(toFile: statePath, atomically: true, encoding: .utf8)
            if let pidStr = try? String(contentsOfFile: pidPath, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
               let pid = Int32(pidStr), pid > 0 {
                kill(pid, SIGUSR1)
            }
        } else {
            savedAnimStateBeforeFlip = nil
        }
    }

    private func restorePortraitAnimIfSaved() {
        guard let saved = savedAnimStateBeforeFlip else { return }
        savedAnimStateBeforeFlip = nil
        let cfg = "\(NSHomeDirectory())/.config/agy-assistant"
        let statePath = "\(cfg)/anim_state"
        let actPath = "\(cfg)/last_activity"
        let pidPath = "\(cfg)/anim.pid"
        try? "\(saved)\n".write(toFile: statePath, atomically: true, encoding: .utf8)
        try? "\(Int(Date().timeIntervalSince1970))\n".write(toFile: actPath, atomically: true, encoding: .utf8)
        if let pidStr = try? String(contentsOfFile: pidPath, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
           let pid = Int32(pidStr), pid > 0 {
            kill(pid, SIGUSR1)
        }
    }

    /// Activates the window on mouse click WITHOUT resetting DOM focus/caret/selection inside the prompt or reply.
    private func activateWindowForMouseClick() {
        if !NSApp.isActive {
            NSApp.activate(ignoringOtherApps: true)
        }
        if !widgetWindow.isKeyWindow {
            widgetWindow.makeKeyAndOrderFront(nil)
        }
    }

    private func focusWidgetInCurrentLayer() {
        NSApp.activate(ignoringOtherApps: true)
        widgetWindow.makeKeyAndOrderFront(nil)
        terminalVC.focusTerminal()
    }

    private func toggleFloatingMode() {
        if isDesktopFlipped {
            broadcastDesktopFlipToggle()
            return
        }
        if isWidgetHidden {
            isWidgetHidden = false
            widgetWindow.orderFront(nil)
        }

        if !widgetWindow.isFloatingMode {
            let currentFront = NSWorkspace.shared.frontmostApplication
            if currentFront?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                previousFrontmostApp = currentFront
            }

            widgetWindow.applyMode(floating: true)
            NSApp.activate(ignoringOtherApps: true)
            widgetWindow.makeKeyAndOrderFront(nil)
            terminalVC.focusTerminal()
        } else {
            widgetWindow.applyMode(floating: false)
            widgetWindow.orderFront(nil)

            if let prev = previousFrontmostApp, !prev.isTerminated {
                prev.activate(options: [])
            }
            previousFrontmostApp = nil
        }

        syncMenuStates()
    }

    // MARK: - Actions

    @objc private func screenParametersChanged() {
        let s = WidgetSettings.shared
        widgetWindow.updateWindowFrame(width: s.width, height: s.height, animated: false)
        terminalVC.refitTerminal()
    }

    @objc private func menuToggleFloat() {
        toggleFloatingMode()
    }

    @objc private func menuToggleFlipAll() {
        broadcastDesktopFlipToggle()
    }

    @objc private func menuToggleCalmMode() {
        broadcastCalmModeToggle()
    }

    @objc private func menuToggleVisibility() {
        isWidgetHidden.toggle()
        if isWidgetHidden {
            widgetWindow.orderOut(nil)
        } else {
            widgetWindow.orderFront(nil)
            if widgetWindow.isFloatingMode {
                focusWidgetInCurrentLayer()
            }
        }
        syncMenuStates()
    }

    @objc private func menuToggleAssistant() {
        terminalVC.toggleAssistantMode()
    }

    @objc private func menuNewConversation() {
        if isWidgetHidden {
            isWidgetHidden = false
            widgetWindow.orderFront(nil)
        }
        terminalVC.startSession(continueConversation: false)
        focusWidgetInCurrentLayer()
    }

    @objc private func menuContinueConversation() {
        if isWidgetHidden {
            isWidgetHidden = false
            widgetWindow.orderFront(nil)
        }
        terminalVC.startSession(continueConversation: true)
        focusWidgetInCurrentLayer()
    }

    @objc private func menuSelectSize(_ sender: NSMenuItem) {
        guard let val = sender.representedObject as? NSValue else { return }
        let sz = val.sizeValue
        WidgetSettings.shared.width = sz.width
        WidgetSettings.shared.height = sz.height
        widgetWindow.updateWindowFrame(width: sz.width, height: sz.height, animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.terminalVC.refitTerminal()
        }
        syncMenuStates()
    }

    @objc private func menuResetPosition() {
        WidgetSettings.shared.useCustomOrigin = false
        let s = WidgetSettings.shared
        widgetWindow.updateWindowFrame(width: s.width, height: s.height, animated: true)
        syncMenuStates()
    }

    @objc private func menuSelectOpacity(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let preset = WidgetOpacityPreset(rawValue: raw) else { return }
        WidgetSettings.shared.opacityPreset = preset
        widgetWindow.applyOpacity(preset)
        syncMenuStates()
    }

    @objc private func menuSelectFontSize(_ sender: NSMenuItem) {
        terminalVC.setFontSize(sender.tag)
        syncMenuStates()
    }

    @objc private func menuSelectHotKey(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let preset = HotKeyPreset(rawValue: raw) else { return }
        registerHotKey(preset)
    }

    @objc private func menuToggleLaunchAtLogin() {
        LaunchAgentManager.setEnabled(!LaunchAgentManager.isEnabled)
        syncMenuStates()
    }

    @objc private func menuToggleAutoScrollTop() {
        WidgetSettings.shared.autoScrollTopOfReply.toggle()
        syncMenuStates()
    }

    @objc private func menuCopy() {
        terminalVC.copySelection()
    }

    @objc private func menuPaste() {
        terminalVC.pasteClipboard()
    }

    @objc private func menuSelectAll() {
        terminalVC.selectAll()
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}
