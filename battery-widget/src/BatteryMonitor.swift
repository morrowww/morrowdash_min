import AppKit
import Foundation
import IOKit
import IOKit.ps

@_silgen_name("IOPSCopyPowerSourcesByType")
private func IOPSCopyPowerSourcesByType(_ type: Int32) -> Unmanaged<CFTypeRef>?

struct BatteryDevice: Codable, Equatable {
    let id: String
    let name: String
    let category: String        // "mac", "airpods", "case", "headphones", "keyboard", "mouse", "trackpad", "phone", "other"
    let percentage: Int         // 0..100
    let isCharging: Bool
    let isPluggedIn: Bool
    let isConnected: Bool
    let detail: String?         // e.g. "3h 50m left", "L 100% · R 100%", "Charged"
    let subLevels: [SubLevel]?  // e.g. Left / Right buds when split
    let transport: String       // "Internal", "Bluetooth", "USB"
    let sortPriority: Int

    struct SubLevel: Codable, Equatable {
        let label: String
        let percentage: Int
    }
}

struct MacSystemStats: Codable, Equatable {
    let modelName: String
    let powerSource: String     // "Battery Power" or "AC Power"
    let healthPercent: Int?
    let cycleCount: Int?
    let temperatureC: Double?
    let watts: Double?
    let timeRemainingText: String?
}

struct BatterySnapshot: Codable, Equatable {
    let timestamp: String
    let devices: [BatteryDevice]
    let macStats: MacSystemStats
}

final class BatteryMonitor {
    var onUpdate: ((BatterySnapshot) -> Void)?

    private var runLoopSource: CFRunLoopSource?
    private var pollTimer: Timer?
    private var btQueue = DispatchQueue(label: "com.antigravity.battery-widget.bt", qos: .utility)
    private var iosQueue = DispatchQueue(label: "com.antigravity.battery-widget.ios", qos: .utility)
    private var cachedBluetoothDevices: [BluetoothBatteryInfo] = []
    private var cachedIOSDevices: [String: IOSBatteryRecord] = [:]
    private var lastBluetoothPoll: Date = .distantPast
    private var lastIOSPoll: Date = .distantPast
    private var isPollingIOS = false
    private var isPaused = false
    private var lastEmittedDevices: [BatteryDevice] = []
    private var lastEmittedMacStats: MacSystemStats?
    private let btRefreshInterval: TimeInterval = 90.0
    private let iosRefreshInterval: TimeInterval = 120.0
    private let iosCacheKey = "batteryWidget.iosDeviceCache"

    struct IOSBatteryRecord: Codable {
        let udid: String
        let name: String
        let category: String // "phone" or "ipad"
        let percentage: Int
        let isCharging: Bool
        let isPluggedIn: Bool
        let isFullyCharged: Bool
        let transport: String // "USB" or "Wi-Fi"
        let updatedAt: Date
    }

    struct BluetoothBatteryInfo {
        let name: String
        let address: String
        let minorType: String
        let isConnected: Bool
        let mainLevel: Int?
        let leftLevel: Int?
        let rightLevel: Int?
        let caseLevel: Int?
    }

    func start() {
        loadIOSCache()
        registerPowerSourceNotifications()
        refreshBluetoothAsync(force: true)
        refreshIOSDevicesAsync(force: true)
        emitSnapshot()

        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 60.0, repeats: true) { [weak self] _ in
            guard let self = self, !self.isPaused else { return }
            self.refreshBluetoothAsync(force: false)
            self.refreshIOSDevicesAsync(force: false)
            self.emitSnapshot()
        }
        pollTimer?.tolerance = 15.0
    }

    func pause() {
        isPaused = true
        pollTimer?.invalidate()
        pollTimer = nil
    }

    func resume() {
        guard isPaused else { return }
        isPaused = false
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 60.0, repeats: true) { [weak self] _ in
            guard let self = self, !self.isPaused else { return }
            self.refreshBluetoothAsync(force: false)
            self.refreshIOSDevicesAsync(force: false)
            self.emitSnapshot()
        }
        pollTimer?.tolerance = 15.0
        refreshBluetoothAsync(force: false)
        emitSnapshot()
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        if let src = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .defaultMode)
            runLoopSource = nil
        }
    }

    func forceRefresh() {
        lastEmittedMacStats = nil
        refreshBluetoothAsync(force: true)
        refreshIOSDevicesAsync(force: true)
        emitSnapshot()
    }

    private func registerPowerSourceNotifications() {
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        if let src = IOPSNotificationCreateRunLoopSource({ context in
            guard let context = context else { return }
            let monitor = Unmanaged<BatteryMonitor>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async {
                guard !monitor.isPaused else { return }
                // Do NOT force-spawn system_profiler SPBluetoothDataType on every battery wattage tick!
                monitor.refreshBluetoothAsync(force: false)
                monitor.emitSnapshot()
            }
        }, ctx)?.takeRetainedValue() {
            runLoopSource = src
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
        }
    }

    private func refreshBluetoothAsync(force: Bool) {
        let now = Date()
        if !force && now.timeIntervalSince(lastBluetoothPoll) < btRefreshInterval {
            return
        }
        lastBluetoothPoll = now

        btQueue.async { [weak self] in
            let parsed = Self.queryBluetoothProfiler()
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.cachedBluetoothDevices = parsed
                self.emitSnapshot()
            }
        }
    }

    private func emitSnapshot() {
        let macStats = Self.readMacSystemStats()
        let devices = buildDeviceList(macStats: macStats)

        // Skip waking WebKit when battery levels & Mac stats haven't changed
        if devices == lastEmittedDevices && macStats == lastEmittedMacStats {
            return
        }
        lastEmittedDevices = devices
        lastEmittedMacStats = macStats

        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"

        let snapshot = BatterySnapshot(
            timestamp: df.string(from: Date()),
            devices: devices,
            macStats: macStats
        )
        onUpdate?(snapshot)
    }

    private func buildDeviceList(macStats: MacSystemStats) -> [BatteryDevice] {
        var devices: [BatteryDevice] = []
        var seenNames = Set<String>()

        // 1. Primary source: IOPSCopyPowerSourcesByType(0) — exact source used by macOS Batteries widget
        if let blob = IOPSCopyPowerSourcesByType(0)?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] {
            for ps in list {
                guard let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any] else {
                    continue
                }
                let rawName = (desc["Name"] as? String) ?? "Device"
                let psType = (desc["Type"] as? String) ?? ""
                let accCategory = (desc["Accessory Category"] as? String) ?? ""
                let partId = (desc["Part Identifier"] as? String) ?? ""
                let transport = (desc["Transport Type"] as? String) ?? "Internal"
                let cur = (desc["Current Capacity"] as? Int) ?? -1
                let maxCap = max(1, (desc["Max Capacity"] as? Int) ?? 100)
                guard cur >= 0 else { continue }
                let pct = min(100, max(0, Int(round(Double(cur) * 100.0 / Double(maxCap)))))

                let isCharging = (desc["Is Charging"] as? Bool) ?? ((desc["Is Charging"] as? Int) == 1)
                let stateStr = (desc["Power Source State"] as? String) ?? ""
                let isPluggedIn = (stateStr == "AC Power")
                let isCharged = (desc["Is Charged"] as? Bool) ?? ((desc["Is Charged"] as? Int) == 1)

                if psType == "InternalBattery" || rawName.hasPrefix("InternalBattery") {
                    let displayName = macStats.modelName
                    var detailText: String? = macStats.timeRemainingText
                    if isCharged && isPluggedIn {
                        detailText = "Fully Charged"
                    } else if isPluggedIn && !isCharging {
                        detailText = "On AC Power"
                    }
                    devices.append(BatteryDevice(
                        id: "mac:internal",
                        name: displayName,
                        category: "mac",
                        percentage: pct,
                        isCharging: isCharging,
                        isPluggedIn: isPluggedIn,
                        isConnected: true,
                        detail: detailText,
                        subLevels: nil,
                        transport: "Internal",
                        sortPriority: 0
                    ))
                    seenNames.insert(displayName.lowercased())
                    continue
                }

                // Accessory power source (AirPods, Case, Beats, Magic Keyboard/Mouse/Trackpad, etc.)
                let category = Self.classifyCategory(name: rawName, accessoryCategory: accCategory, partId: partId)
                let normalized = Self.normalizeName(rawName)
                seenNames.insert(normalized)

                // Enrich AirPods buds with individual L / R percentages from Bluetooth cache if available
                var subLevels: [BatteryDevice.SubLevel]? = nil
                var detail: String? = isCharging ? "Charging" : (isCharged && isPluggedIn ? "Charged" : nil)

                if category == "airpods" {
                    if let btMatch = cachedBluetoothDevices.first(where: { Self.namesMatch($0.name, rawName) }) {
                        var subs: [BatteryDevice.SubLevel] = []
                        if let l = btMatch.leftLevel { subs.append(.init(label: "L", percentage: l)) }
                        if let r = btMatch.rightLevel { subs.append(.init(label: "R", percentage: r)) }
                        if !subs.isEmpty {
                            subLevels = subs
                            if !isCharging {
                                detail = subs.map { "\($0.label) \($0.percentage)%" }.joined(separator: " · ")
                            }
                        }
                    }
                } else if category == "case" {
                    if detail == nil { detail = "Charging Case" }
                }

                let priority: Int
                switch category {
                case "airpods", "headphones": priority = 10
                case "case": priority = 11
                case "keyboard": priority = 20
                case "mouse", "trackpad": priority = 21
                default: priority = 30
                }

                let stableId = "acc:\(category):\(normalized)"
                devices.append(BatteryDevice(
                    id: stableId,
                    name: Self.cleanDisplayName(raw: rawName, category: category),
                    category: category,
                    percentage: pct,
                    isCharging: isCharging,
                    isPluggedIn: isPluggedIn,
                    isConnected: true,
                    detail: detail,
                    subLevels: subLevels,
                    transport: transport,
                    sortPriority: priority
                ))
            }
        }

        // 2. IORegistry HID peripherals (Magic Mouse/Keyboard/Trackpad, Logitech/third-party HID)
        for hid in Self.queryIORegistryHIDBatteries() {
            let norm = Self.normalizeName(hid.name)
            if seenNames.contains(norm) || devices.contains(where: { Self.namesMatch($0.name, hid.name) }) {
                continue
            }
            seenNames.insert(norm)
            devices.append(hid)
        }

        // 3. Connected Bluetooth devices from SPBluetoothDataType not already covered by IOPS
        for bt in cachedBluetoothDevices where bt.isConnected {
            if devices.contains(where: { Self.namesMatch($0.name, bt.name) }) {
                continue
            }
            if let main = bt.mainLevel {
                let cat = Self.classifyCategory(name: bt.name, accessoryCategory: bt.minorType, partId: "")
                devices.append(BatteryDevice(
                    id: "acc:\(cat):\(Self.normalizeName(bt.name))",
                    name: Self.cleanDisplayName(raw: bt.name, category: cat),
                    category: cat,
                    percentage: main,
                    isCharging: false,
                    isPluggedIn: false,
                    isConnected: true,
                    detail: bt.minorType.isEmpty ? "Bluetooth" : bt.minorType,
                    subLevels: nil,
                    transport: "Bluetooth",
                    sortPriority: 25
                ))
            } else if bt.leftLevel != nil || bt.rightLevel != nil {
                let levels = [bt.leftLevel, bt.rightLevel].compactMap { $0 }
                let minLevel = levels.min() ?? 0
                var subs: [BatteryDevice.SubLevel] = []
                if let l = bt.leftLevel { subs.append(.init(label: "L", percentage: l)) }
                if let r = bt.rightLevel { subs.append(.init(label: "R", percentage: r)) }
                devices.append(BatteryDevice(
                    id: "acc:airpods:\(Self.normalizeName(bt.name))",
                    name: Self.cleanDisplayName(raw: bt.name, category: "airpods"),
                    category: "airpods",
                    percentage: minLevel,
                    isCharging: false,
                    isPluggedIn: false,
                    isConnected: true,
                    detail: subs.map { "\($0.label) \($0.percentage)%" }.joined(separator: " · "),
                    subLevels: subs,
                    transport: "Bluetooth",
                    sortPriority: 15
                ))
                if let casePct = bt.caseLevel {
                    devices.append(BatteryDevice(
                        id: "acc:case:\(Self.normalizeName("\(bt.name) case"))",
                        name: Self.cleanDisplayName(raw: "\(bt.name) Case", category: "case"),
                        category: "case",
                        percentage: casePct,
                        isCharging: false,
                        isPluggedIn: false,
                        isConnected: true,
                        detail: "Charging Case",
                        subLevels: nil,
                        transport: "Bluetooth",
                        sortPriority: 16
                    ))
                }
            }
        }

        // 4. iOS devices (iPhone / iPad) via libimobiledevice (USB & Wi-Fi sync) with sleep-tolerant cache
        let now = Date()
        for rec in cachedIOSDevices.values {
            let age = now.timeIntervalSince(rec.updatedAt)
            if age > 12 * 3600 { continue } // drop entries older than 12 hours
            if devices.contains(where: { Self.namesMatch($0.name, rec.name) }) { continue }

            let detail: String
            if rec.isCharging {
                detail = age > 180 ? "Charging · \(Self.formatAge(age))" : "Charging (\(rec.transport))"
            } else if rec.isFullyCharged && rec.isPluggedIn {
                detail = "Fully Charged (\(rec.transport))"
            } else if age > 180 {
                detail = "\(rec.transport) · \(Self.formatAge(age))"
            } else {
                detail = rec.transport
            }

            devices.append(BatteryDevice(
                id: "ios:\(rec.udid)",
                name: Self.cleanDisplayName(raw: rec.name, category: rec.category),
                category: rec.category,
                percentage: rec.percentage,
                isCharging: rec.isCharging,
                isPluggedIn: rec.isPluggedIn,
                isConnected: age <= 180,
                detail: detail,
                subLevels: nil,
                transport: rec.transport,
                sortPriority: rec.category == "phone" ? 5 : 6
            ))
        }

        let savedOrder = BatteryWidgetSettings.shared.deviceOrder
        var orderIndex: [String: Int] = [:]
        for (idx, id) in savedOrder.enumerated() {
            orderIndex[id] = idx
        }

        return devices.sorted { a, b in
            let ia = orderIndex[a.id]
            let ib = orderIndex[b.id]
            switch (ia, ib) {
            case let (x?, y?):
                return x < y
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                if a.sortPriority != b.sortPriority {
                    return a.sortPriority < b.sortPriority
                }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
        }
    }

    // MARK: - Helpers

    private static func normalizeName(_ name: String) -> String {
        name.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func namesMatch(_ a: String, _ b: String) -> Bool {
        let na = normalizeName(a)
        let nb = normalizeName(b)
        return na == nb || na.contains(nb) || nb.contains(na)
    }

    private static func classifyCategory(name: String, accessoryCategory: String, partId: String) -> String {
        let combined = "\(name) \(accessoryCategory) \(partId)".lowercased()
        if combined.contains("case") { return "case" }
        if combined.contains("dualsense") || combined.contains("dualshock") || combined.contains("xbox") ||
           combined.contains("controller") || combined.contains("gamepad") || combined.contains("joy-con") ||
           combined.contains("8bitdo") || combined.contains("playstation") || combined.contains("nintendo") {
            return "controller"
        }
        if combined.contains("airpods max") { return "headphones" }
        if combined.contains("airpod") || combined.contains("beats") || combined.contains("buds") || combined.contains("wf-") { return "airpods" }
        if combined.contains("headphone") || combined.contains("headset") || combined.contains("wh-") ||
           combined.contains("xm") || combined.contains("qc") || combined.contains("bose") ||
           combined.contains("sennheiser") || combined.contains("audio") {
            return "headphones"
        }
        if combined.contains("keyboard") { return "keyboard" }
        if combined.contains("trackpad") { return "trackpad" }
        if combined.contains("mouse") { return "mouse" }
        if combined.contains("iphone") || combined.contains("phone") { return "phone" }
        if combined.contains("ipad") { return "ipad" }
        if combined.contains("watch") { return "watch" }
        if combined.contains("pencil") { return "pencil" }
        return "other"
    }

    private static func cleanDisplayName(raw: String, category: String) -> String {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // Strip leading possessive owner names like "Moe’s ", "Laith's ", etc.
        if let regex = try? NSRegularExpression(pattern: #"^[^'’]+['’]s\s+"#, options: [.caseInsensitive]) {
            let range = NSRange(cleaned.startIndex..., in: cleaned)
            cleaned = regex.stringByReplacingMatches(in: cleaned, options: [], range: range, withTemplate: "")
        }
        let low = cleaned.lowercased()
        switch category {
        case "mac":
            if low.contains("macbook pro") { return "MacBook Pro" }
            if low.contains("macbook air") { return "MacBook Air" }
            if low.contains("macbook") { return "MacBook" }
            return cleaned
        case "airpods":
            if low.contains("airpods pro") { return "AirPods Pro" }
            if low.contains("airpods max") { return "AirPods Max" }
            if low.contains("airpods") { return "AirPods" }
            return cleaned
        case "case":
            if low.contains("airpods pro") { return "AirPods Pro Case" }
            if low.contains("airpods") { return "AirPods Case" }
            return cleaned
        case "phone":
            if low.hasPrefix("iphone") { return cleaned }
            return "iPhone"
        case "ipad":
            if low.hasPrefix("ipad") { return cleaned }
            return "iPad"
        case "watch":
            if low.contains("watch") { return "Apple Watch" }
            return cleaned
        default:
            return cleaned
        }
    }

    private static func mapAppleProductType(_ productType: String) -> String? {
        let map: [String: String] = [
            "iPhone11,2": "iPhone XS", "iPhone11,4": "iPhone XS Max", "iPhone11,6": "iPhone XS Max", "iPhone11,8": "iPhone XR",
            "iPhone12,1": "iPhone 11", "iPhone12,3": "iPhone 11 Pro", "iPhone12,5": "iPhone 11 Pro Max", "iPhone12,8": "iPhone SE",
            "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12", "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
            "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max", "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13",
            "iPhone14,6": "iPhone SE", "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus",
            "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max",
            "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus",
            "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
            "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max", "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus", "iPhone17,5": "iPhone 16e",
            "iPhone18,1": "iPhone 17 Pro", "iPhone18,2": "iPhone 17 Pro Max", "iPhone18,3": "iPhone 17", "iPhone18,4": "iPhone 17 Air",
        ]
        if let exact = map[productType] { return exact }
        if productType.hasPrefix("iPhone") { return "iPhone" }
        if productType.hasPrefix("iPad") { return "iPad" }
        return nil
    }

    private static func readMacModelName() -> String {
        var size: Int = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var modelChars = [CChar](repeating: 0, count: max(1, size))
        sysctlbyname("hw.model", &modelChars, &size, nil, 0)
        let raw = String(cString: modelChars)
        if raw.hasPrefix("MacBookPro") || raw.hasPrefix("Mac14,") || raw.hasPrefix("Mac15,") || raw.hasPrefix("Mac16,") {
            let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
            if service != 0 {
                defer { IOObjectRelease(service) }
                if let prop = IORegistryEntryCreateCFProperty(service, "product-name" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Data,
                   let friendly = String(data: prop, encoding: .utf8)?.trimmingCharacters(in: CharacterSet.controlCharacters.union(.whitespacesAndNewlines)),
                   !friendly.isEmpty {
                    return cleanDisplayName(raw: friendly, category: "mac")
                }
            }
            return "MacBook Pro"
        }
        return cleanDisplayName(raw: Host.current().localizedName ?? "MacBook", category: "mac")
    }

    private static func readMacSystemStats() -> MacSystemStats {
        let modelName = readMacModelName()
        var powerSource = "Battery Power"
        var healthPct: Int? = nil
        var cycleCount: Int? = nil
        var tempC: Double? = nil
        var watts: Double? = nil
        var timeRemainingText: String? = nil

        // Read time remaining & AC state from IOPS
        if let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
           let first = list.first,
           let desc = IOPSGetPowerSourceDescription(blob, first)?.takeUnretainedValue() as? [String: Any] {
            if let state = desc["Power Source State"] as? String {
                powerSource = state
            }
            let isCharging = (desc["Is Charging"] as? Bool) ?? false
            let mins: Int? = isCharging
                ? (desc["Time to Full Charge"] as? Int)
                : (desc["Time to Empty"] as? Int)

            if let m = mins, m > 0, m < 6000 {
                let h = m / 60
                let rem = m % 60
                let suffix = isCharging ? "to full" : "left"
                timeRemainingText = h > 0 ? "\(h)h \(rem)m \(suffix)" : "\(rem)m \(suffix)"
            } else if isCharging {
                timeRemainingText = "Charging"
            }
        }

        // Read AppleSmartBattery health / cycles / temperature / watts
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if service != 0 {
            defer { IOObjectRelease(service) }
            var propsRef: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let props = propsRef?.takeRetainedValue() as? [String: Any] {
                if let rawMax = props["AppleRawMaxCapacity"] as? Int,
                   let design = props["DesignCapacity"] as? Int, design > 0 {
                    healthPct = min(100, Int(round(Double(rawMax) * 100.0 / Double(design))))
                }
                if let cycles = props["CycleCount"] as? Int {
                    cycleCount = cycles
                }
                if let t = props["Temperature"] as? Int, t > 0 {
                    tempC = Double(t) / 100.0
                }
                if let mv = props["Voltage"] as? Int,
                   let maRaw = props["InstantAmperage"] as? NSNumber {
                    let signedMA = Int64(bitPattern: maRaw.uint64Value)
                    let w = (Double(mv) / 1000.0) * (Double(signedMA) / 1000.0)
                    watts = w
                }
            }
        }

        return MacSystemStats(
            modelName: modelName,
            powerSource: powerSource,
            healthPercent: healthPct,
            cycleCount: cycleCount,
            temperatureC: tempC,
            watts: watts,
            timeRemainingText: timeRemainingText
        )
    }

    private static func queryIORegistryHIDBatteries() -> [BatteryDevice] {
        var result: [BatteryDevice] = []
        var seen = Set<String>()
        let serviceClasses = [
            "AppleDeviceManagementHIDEventService",
            "IOHIDDevice",
            "IOBluetoothHIDDriver"
        ]

        for cls in serviceClasses {
            var iterator: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(cls), &iterator) == KERN_SUCCESS else {
                continue
            }
            defer { IOObjectRelease(iterator) }

            var service = IOIteratorNext(iterator)
            while service != 0 {
                defer {
                    IOObjectRelease(service)
                    service = IOIteratorNext(iterator)
                }
                var propsRef: Unmanaged<CFMutableDictionary>?
                guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                      let props = propsRef?.takeRetainedValue() as? [String: Any],
                      let pct = props["BatteryPercent"] as? Int else {
                    continue
                }
                let name = (props["Product"] as? String)
                    ?? (props["DeviceName"] as? String)
                    ?? "HID Peripheral"
                let norm = normalizeName(name)
                if seen.contains(norm) { continue }
                seen.insert(norm)

                let transport = (props["Transport"] as? String) ?? "Bluetooth"
                let cat = classifyCategory(name: name, accessoryCategory: "", partId: "")
                result.append(BatteryDevice(
                    id: "acc:\(cat):\(norm)",
                    name: cleanDisplayName(raw: name, category: cat),
                    category: cat,
                    percentage: min(100, max(0, pct)),
                    isCharging: false,
                    isPluggedIn: false,
                    isConnected: true,
                    detail: transport,
                    subLevels: nil,
                    transport: transport,
                    sortPriority: cat == "controller" ? 18 : 22
                ))
            }
        }
        return result
    }

    private static func parsePercentString(_ val: Any?) -> Int? {
        guard let str = val as? String else { return nil }
        let digits = str.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)
        return Int(digits)
    }

    private static func formatAge(_ seconds: TimeInterval) -> String {
        let mins = Int(seconds / 60)
        if mins < 60 { return "\(mins)m ago" }
        let hrs = mins / 60
        return "\(hrs)h ago"
    }

    private func loadIOSCache() {
        guard let data = UserDefaults.standard.data(forKey: iosCacheKey),
              let decoded = try? JSONDecoder().decode([String: IOSBatteryRecord].self, from: data) else {
            return
        }
        let now = Date()
        cachedIOSDevices = decoded.filter { now.timeIntervalSince($0.value.updatedAt) <= 12 * 3600 }
    }

    private func saveIOSCache() {
        if let data = try? JSONEncoder().encode(cachedIOSDevices) {
            UserDefaults.standard.set(data, forKey: iosCacheKey)
        }
    }

    private func refreshIOSDevicesAsync(force: Bool) {
        let now = Date()
        if isPollingIOS { return }
        if !force && now.timeIntervalSince(lastIOSPoll) < iosRefreshInterval { return }
        lastIOSPoll = now
        isPollingIOS = true

        let existing = cachedIOSDevices
        iosQueue.async { [weak self] in
            let fresh = Self.queryIOSDevices(existingCache: existing)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isPollingIOS = false
                if !fresh.isEmpty {
                    for rec in fresh {
                        self.cachedIOSDevices[rec.udid] = rec
                    }
                    self.saveIOSCache()
                    self.emitSnapshot()
                }
            }
        }
    }

    private static func findBinary(_ name: String) -> String? {
        for dir in ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"] {
            let p = "\(dir)/\(name)"
            if FileManager.default.isExecutableFile(atPath: p) {
                return p
            }
        }
        return nil
    }

    private static func runWithTimeout(_ path: String, args: [String], timeout: TimeInterval = 4.5) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice

        let sem = DispatchSemaphore(value: 0)
        proc.terminationHandler = { _ in sem.signal() }

        do {
            try proc.run()
        } catch {
            return nil
        }

        if sem.wait(timeout: .now() + timeout) == .timedOut {
            proc.terminate()
            return nil
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard proc.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func parseKeyValueLines(_ output: String) -> [String: String] {
        var map: [String: String] = [:]
        for line in output.split(separator: "\n") {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces)
            let val = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if !key.isEmpty { map[key] = val }
        }
        return map
    }

    private static func queryIOSDevices(existingCache: [String: IOSBatteryRecord]) -> [IOSBatteryRecord] {
        guard let idBin = findBinary("idevice_id"),
              let infoBin = findBinary("ideviceinfo") else {
            return []
        }

        // Discover USB devices first, then Wi-Fi (-n) devices; prefer USB if a device appears on both
        var targets: [(udid: String, isNetwork: Bool)] = []
        var seen = Set<String>()

        if let usbOut = runWithTimeout(idBin, args: ["-l"], timeout: 3.0) {
            for raw in usbOut.split(separator: "\n") {
                let udid = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if !udid.isEmpty && !seen.contains(udid) {
                    seen.insert(udid)
                    targets.append((udid, false))
                }
            }
        }

        if let netOut = runWithTimeout(idBin, args: ["-n"], timeout: 3.0) {
            for raw in netOut.split(separator: "\n") {
                let udid = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if !udid.isEmpty && !seen.contains(udid) {
                    seen.insert(udid)
                    targets.append((udid, true))
                }
            }
        }

        // Also probe previously paired/cached UDIDs over Wi-Fi in case mDNS skipped a beat
        for udid in existingCache.keys where !seen.contains(udid) {
            seen.insert(udid)
            targets.append((udid, true))
        }

        var results: [IOSBatteryRecord] = []
        for target in targets {
            var baseArgs: [String] = []
            if target.isNetwork { baseArgs.append("-n") }
            baseArgs.append(contentsOf: ["-u", target.udid])

            guard let battOut = runWithTimeout(infoBin, args: baseArgs + ["-q", "com.apple.mobile.battery"], timeout: 4.5) else {
                continue
            }
            let batt = parseKeyValueLines(battOut)
            guard let capStr = batt["BatteryCurrentCapacity"], let pct = Int(capStr) else {
                continue
            }

            let isCharging = (batt["BatteryIsCharging"]?.lowercased() == "true")
            let isPluggedIn = (batt["ExternalConnected"]?.lowercased() == "true") || isCharging
            let isFullyCharged = (batt["FullyCharged"]?.lowercased() == "true")

            // Always prefer clean Apple hardware model name (from ProductType) instead of custom device identifier
            var name = existingCache[target.udid]?.name ?? ""
            var category = existingCache[target.udid]?.category ?? "phone"
            let needsModelLookup = name.isEmpty || (!name.lowercased().hasPrefix("iphone") && !name.lowercased().hasPrefix("ipad"))
            if needsModelLookup {
                if let prodType = runWithTimeout(infoBin, args: baseArgs + ["-k", "ProductType"], timeout: 3.5)?
                    .trimmingCharacters(in: .whitespacesAndNewlines), !prodType.isEmpty {
                    let lowPT = prodType.lowercased()
                    if lowPT.contains("ipad") {
                        category = "ipad"
                    } else if lowPT.contains("watch") {
                        category = "watch"
                    } else {
                        category = "phone"
                    }
                    name = Self.mapAppleProductType(prodType) ?? (category == "ipad" ? "iPad" : "iPhone")
                } else {
                    name = (category == "ipad") ? "iPad" : "iPhone"
                }
            }

            results.append(IOSBatteryRecord(
                udid: target.udid,
                name: name,
                category: category,
                percentage: min(100, max(0, pct)),
                isCharging: isCharging,
                isPluggedIn: isPluggedIn,
                isFullyCharged: isFullyCharged,
                transport: target.isNetwork ? "Wi-Fi" : "USB",
                updatedAt: Date()
            ))
        }
        return results
    }

    private static func queryBluetoothProfiler() -> [BluetoothBatteryInfo] {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        proc.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice

        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let btArray = json["SPBluetoothDataType"] as? [[String: Any]] else {
                return []
            }

            var out: [BluetoothBatteryInfo] = []
            for entry in btArray {
                for (sectionKey, isConn) in [("device_connected", true), ("device_not_connected", false)] {
                    guard let list = entry[sectionKey] as? [[String: Any]] else { continue }
                    for item in list {
                        for (devName, rawInfo) in item {
                            guard let info = rawInfo as? [String: Any] else { continue }
                            let mainLvl = parsePercentString(info["device_batteryLevelMain"])
                            let leftLvl = parsePercentString(info["device_batteryLevelLeft"])
                            let rightLvl = parsePercentString(info["device_batteryLevelRight"])
                            let caseLvl = parsePercentString(info["device_batteryLevelCase"])
                            guard mainLvl != nil || leftLvl != nil || rightLvl != nil || caseLvl != nil else {
                                continue
                            }
                            out.append(BluetoothBatteryInfo(
                                name: devName,
                                address: (info["device_address"] as? String) ?? devName,
                                minorType: (info["device_minorType"] as? String) ?? "",
                                isConnected: isConn,
                                mainLevel: mainLvl,
                                leftLevel: leftLvl,
                                rightLevel: rightLvl,
                                caseLevel: caseLvl
                            ))
                        }
                    }
                }
            }
            return out
        } catch {
            return []
        }
    }
}
