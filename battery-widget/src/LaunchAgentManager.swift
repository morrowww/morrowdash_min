import Foundation

enum LaunchAgentManager {
    static let label = "com.antigravity.battery-widget"

    static var plistURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
            .appendingPathComponent("\(label).plist")
    }

    static var executablePath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let appBinary = "\(home)/Applications/BatteryWidget.app/Contents/MacOS/BatteryWidget"
        if FileManager.default.isExecutableFile(atPath: appBinary) {
            return appBinary
        }
        return Bundle.main.executablePath ?? appBinary
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Bool {
        let fm = FileManager.default
        if enabled {
            let dir = plistURL.deletingLastPathComponent()
            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let plist: [String: Any] = [
                    "Label": label,
                    "ProgramArguments": [executablePath],
                    "RunAtLoad": true,
                    "KeepAlive": false,
                    "ProcessType": "Interactive",
                    "StandardOutPath": "/tmp/battery-widget.out.log",
                    "StandardErrorPath": "/tmp/battery-widget.err.log"
                ]
                let data = try PropertyListSerialization.data(
                    fromPropertyList: plist,
                    format: .xml,
                    options: 0
                )
                try data.write(to: plistURL, options: .atomic)
                return true
            } catch {
                NSLog("Failed to write BatteryWidget LaunchAgent plist: %@", error.localizedDescription)
                return false
            }
        } else {
            if fm.fileExists(atPath: plistURL.path) {
                try? fm.removeItem(at: plistURL)
            }
            return true
        }
    }
}
