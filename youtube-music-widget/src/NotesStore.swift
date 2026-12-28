import Carbon
import Foundation

struct RollingNote: Codable, Equatable {
    let id: String
    var text: String
    let createdAt: Double // Unix epoch seconds
}

struct NotesPayload: Codable {
    var draft: String
    var notes: [RollingNote]
}

final class NotesStore {
    static let shared = NotesStore()

    private let filePath = "\(NSHomeDirectory())/.config/agy-assistant/rolling_notes.json"
    private let lock = NSLock()
    private var payload = NotesPayload(draft: "", notes: [])

    private init() {
        loadFromDisk()
    }

    func getPayload() -> NotesPayload {
        lock.lock()
        defer { lock.unlock() }
        return payload
    }

    func savePayload(_ next: NotesPayload) {
        lock.lock()
        payload = next
        lock.unlock()
        saveToDisk(next)
    }

    private func loadFromDisk() {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: filePath)),
              let decoded = try? JSONDecoder().decode(NotesPayload.self, from: data) else {
            return
        }
        lock.lock()
        payload = decoded
        lock.unlock()
    }

    private func saveToDisk(_ p: NotesPayload) {
        let dir = "\(NSHomeDirectory())/.config/agy-assistant"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(p) {
            let url = URL(fileURLWithPath: filePath)
            try? data.write(to: url, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: filePath)
        }
    }
}

final class NowPlayingHotKeyManager {
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var onTrigger: (() -> Void)?

    private static let signature: OSType = 0x4E504E54 // 'NPNT'
    private static let flipNotesID: UInt32 = 1

    init() {
        installHandler()
    }

    deinit {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
    }

    private func installHandler() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        let callback: EventHandlerUPP = { _, event, userData in
            guard let userData = userData, let event = event else { return noErr }
            var hkID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hkID
            )
            if status == noErr && hkID.signature == NowPlayingHotKeyManager.signature && hkID.id == NowPlayingHotKeyManager.flipNotesID {
                let manager = Unmanaged<NowPlayingHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async {
                    manager.onTrigger?()
                }
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventSpec,
            selfPtr,
            &eventHandlerRef
        )
    }

    func registerOptionA(onTrigger: @escaping () -> Void) {
        if let existing = hotKeyRef {
            UnregisterEventHotKey(existing)
            hotKeyRef = nil
        }
        self.onTrigger = onTrigger
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: Self.signature, id: Self.flipNotesID)
        let status = RegisterEventHotKey(
            UInt32(kVK_ANSI_A),
            UInt32(optionKey),
            hkID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr, let ref = ref {
            hotKeyRef = ref
        }
    }
}
