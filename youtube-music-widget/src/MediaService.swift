import AppKit
import ApplicationServices
import AudioToolbox
import Compression
import CoreAudio
import Foundation

struct NowPlayingSnapshot: Codable, Equatable {
    let source: String         // "YT MUSIC", "YOUTUBE", "MUSIC", "SPOTIFY", "VLC", "CHROME", "SAFARI", "AUDIO", "IDLE"
    let title: String
    let artist: String
    let album: String
    let artworkDataURL: String? // data:image/... or https://...
    let isPlaying: Bool
    let positionSec: Double
    let durationSec: Double
    let canSeek: Bool
    let volumePct: Int
    let isMuted: Bool
}

private struct YouTubeOEmbed: Decodable {
    let title: String?
    let author_name: String?
    let thumbnail_url: String?
}

private struct FirefoxTabInfo {
    let url: String
    let title: String
    let isYouTubeMusic: Bool
    let lastAccessed: Double
}

final class MediaService {
    var onMetadataUpdated: (() -> Void)?

    private let queue = DispatchQueue(label: "com.antigravity.nowplaying.media", qos: .utility)
    private var lastArtworkTrackKey = ""
    private var cachedArtworkDataURL: String?
    private var activeBundleID: String?

    // Firefox sessionstore mtime cache (0 CPU when unchanged)
    private var cachedFirefoxPath: String?
    private var cachedFirefoxMTime: Date?
    private var cachedFirefoxSize: UInt64 = 0
    private var cachedFirefoxTab: FirefoxTabInfo?

    // YouTube oEmbed cache (keyed by videoId)
    private var oembedCache: [String: YouTubeOEmbed] = [:]
    private var oembedInFlight: Set<String> = []
    private let oembedLock = NSLock()

    func poll(completion: @escaping (NowPlayingSnapshot) -> Void) {
        let runningBundles = Set(
            NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier?.lowercased() }
        )

        queue.async { [weak self] in
            guard let self = self else { return }
            let (vol, muted) = Self.readSystemVolume()

            // 1. Spotify (if running & active)
            if runningBundles.contains("com.spotify.client"),
               let snap = self.querySpotify(vol: vol, muted: muted) {
                self.activeBundleID = "com.spotify.client"
                DispatchQueue.main.async { completion(snap) }
                return
            }

            // 2. Apple Music (if running & active)
            if runningBundles.contains("com.apple.music"),
               let snap = self.queryAppleMusic(vol: vol, muted: muted) {
                self.activeBundleID = "com.apple.music"
                DispatchQueue.main.async { completion(snap) }
                return
            }

            // 3. VLC (if running & active)
            if runningBundles.contains("org.videolan.vlc"),
               let snap = self.queryVLC(vol: vol, muted: muted) {
                self.activeBundleID = "org.videolan.vlc"
                DispatchQueue.main.async { completion(snap) }
                return
            }

            // 4. Firefox YouTube Music / YouTube tab (zero-subprocess mozLz4 + optional AX title + YouTube oEmbed)
            if runningBundles.contains("org.mozilla.firefox"),
               let snap = self.queryFirefox(vol: vol, muted: muted) {
                self.activeBundleID = "org.mozilla.firefox"
                DispatchQueue.main.async { completion(snap) }
                return
            }

            // 5. Google Chrome active media tab (YouTube Music / YouTube / SoundCloud / Spotify Web)
            if runningBundles.contains("com.google.chrome"),
               let snap = self.queryChrome(vol: vol, muted: muted) {
                self.activeBundleID = "com.google.chrome"
                DispatchQueue.main.async { completion(snap) }
                return
            }

            // 6. Safari active media tab (YouTube Music / YouTube)
            if runningBundles.contains("com.apple.safari"),
               let snap = self.querySafari(vol: vol, muted: muted) {
                self.activeBundleID = "com.apple.safari"
                DispatchQueue.main.async { completion(snap) }
                return
            }

            // 7. Fallback: zero-subprocess CoreAudio check (detects any system/browser audio)
            let audioActive = Self.isSystemAudioRunning()
            self.activeBundleID = runningBundles.contains("org.mozilla.firefox") ? "org.mozilla.firefox" : nil
            let fallback = NowPlayingSnapshot(
                source: audioActive ? "AUDIO" : "IDLE",
                title: audioActive ? "System Audio" : "Nothing Playing",
                artist: audioActive ? "Playing on Mac" : "Open YouTube Music or press Play",
                album: "",
                artworkDataURL: nil,
                isPlaying: audioActive,
                positionSec: 0,
                durationSec: 0,
                canSeek: false,
                volumePct: vol,
                isMuted: muted
            )
            DispatchQueue.main.async { completion(fallback) }
        }
    }

    func sendCommand(_ cmd: String) {
        let runningBundles = Set(
            NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier?.lowercased() }
        )
        queue.async { [weak self] in
            let active = self?.activeBundleID
            if active == "com.spotify.client" || (active == nil && runningBundles.contains("com.spotify.client")) {
                let verb = cmd == "next" ? "next track" : (cmd == "prev" ? "previous track" : "playpause")
                _ = Self.runOSAScript("tell application \"Spotify\" to \(verb)")
                return
            }
            if active == "com.apple.music" || (active == nil && runningBundles.contains("com.apple.music")) {
                let verb = cmd == "next" ? "next track" : (cmd == "prev" ? "previous track" : "playpause")
                _ = Self.runOSAScript("tell application \"Music\" to \(verb)")
                return
            }
            if active == "org.videolan.vlc" || (active == nil && runningBundles.contains("org.videolan.vlc")) {
                let verb = cmd == "next" ? "next" : (cmd == "prev" ? "previous" : "play")
                _ = Self.runOSAScript("tell application \"VLC\" to \(verb)")
                return
            }
            // Universal macOS Hardware Media Keys (controls Firefox YouTube Music, Safari, Chrome, etc.!)
            let keyType: Int32 = (cmd == "next") ? 17 : ((cmd == "prev") ? 18 : 16) // NX_KEYTYPE_PLAY=16, NEXT=17, PREV=18
            Self.postMediaKey(keyType)
        }
    }

    func seek(to fraction: Double) {
        let clamped = min(max(fraction, 0.0), 1.0)
        let runningBundles = Set(
            NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier?.lowercased() }
        )
        queue.async {
            if runningBundles.contains("com.spotify.client") {
                _ = Self.runOSAScript("""
                tell application "Spotify"
                    set d to (duration of current track) / 1000
                    set player position to (d * \(clamped))
                end tell
                """)
            } else if runningBundles.contains("com.apple.music") {
                _ = Self.runOSAScript("""
                tell application "Music"
                    set d to duration of current track
                    set player position to (d * \(clamped))
                end tell
                """)
            }
        }
    }

    func nudgeVolume(deltaPct: Int) {
        queue.async {
            let (cur, _) = Self.readSystemVolume()
            let next = min(100, max(0, cur + deltaPct))
            Self.setSystemVolume(Float32(next) / 100.0)
        }
    }

    func openActivePlayerApp() {
        let running = NSWorkspace.shared.runningApplications
        var candidates: [String] = []
        if let active = activeBundleID { candidates.append(active) }
        candidates.append(contentsOf: [
            "org.mozilla.firefox",
            "com.google.chrome",
            "com.apple.safari",
            "com.spotify.client",
            "com.apple.music",
            "org.videolan.vlc"
        ])
        for bid in candidates {
            if let app = running.first(where: { $0.bundleIdentifier?.lowercased() == bid }) {
                app.activate(options: [])
                return
            }
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "org.mozilla.firefox") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        }
    }

    // MARK: - Firefox YouTube Music / YouTube Reader (Zero-Subprocess)

    private func queryFirefox(vol: Int, muted: Bool) -> NowPlayingSnapshot? {
        let audioActive = Self.isSystemAudioRunning()

        // 1. Optional instant title check via Accessibility if trusted (updates immediately before Firefox's 15s sessionstore flush)
        let liveAXTitle = Self.readFirefoxYouTubeMusicWindowTitle()

        // 2. Native mtime-cached mozLz4 sessionstore reader (works with zero permissions, even on background tabs)
        let tab = readLatestFirefoxMediaTab()

        if tab == nil && liveAXTitle == nil {
            return nil
        }

        let isYTM = (tab?.isYouTubeMusic ?? false) || (liveAXTitle != nil)
        let urlStr = tab?.url ?? ""
        let videoID = Self.extractYouTubeVideoID(from: urlStr)

        var rawTitle = liveAXTitle ?? tab?.title ?? ""
        rawTitle = Self.cleanYouTubeTitle(rawTitle)

        var artist = isYTM ? "YouTube Music" : "YouTube"
        var album = "Firefox"
        var artworkURL: String? = nil

        if let vid = videoID {
            if let meta = cachedOrFetchOEmbed(videoID: vid) {
                // Only override title if liveAXTitle isn't showing a newer song than the flushed sessionstore URL
                if liveAXTitle == nil || rawTitle.isEmpty || rawTitle.lowercased() == "youtube music" {
                    if let t = meta.title, !t.isEmpty {
                        rawTitle = t
                    }
                }
                if let a = meta.author_name, !a.isEmpty {
                    artist = Self.cleanTopicArtist(a)
                }
                artworkURL = meta.thumbnail_url ?? "https://i.ytimg.com/vi/\(vid)/hqdefault.jpg"
            } else {
                // Immediate crisp thumbnail while oEmbed JSON finishes (<100ms)
                artworkURL = "https://i.ytimg.com/vi/\(vid)/hqdefault.jpg"
            }
        }

        // If title has "Song - Artist" pattern and artist is still generic, split cleanly
        if (artist == "YouTube Music" || artist == "YouTube"), let split = Self.splitDashTitle(rawTitle) {
            artist = split.artist
            rawTitle = split.title
        }

        if rawTitle.isEmpty || rawTitle.lowercased() == "youtube music" {
            rawTitle = audioActive ? "YouTube Music" : "YouTube Music"
            artist = audioActive ? "Playing in Firefox" : "Paused in Firefox"
            album = ""
        }

        return NowPlayingSnapshot(
            source: isYTM ? "YT MUSIC" : "YOUTUBE",
            title: rawTitle,
            artist: artist,
            album: album,
            artworkDataURL: artworkURL,
            isPlaying: audioActive,
            positionSec: 0,
            durationSec: 0,
            canSeek: false,
            volumePct: vol,
            isMuted: muted
        )
    }

    private func readLatestFirefoxMediaTab() -> FirefoxTabInfo? {
        let path = locateFirefoxRecoveryFile()
        guard let recoveryPath = path else { return nil }

        guard let attrs = try? FileManager.default.attributesOfItem(atPath: recoveryPath),
              let mtime = attrs[.modificationDate] as? Date,
              let size = (attrs[.size] as? NSNumber)?.uint64Value else {
            return cachedFirefoxTab
        }

        if cachedFirefoxPath == recoveryPath,
           cachedFirefoxMTime == mtime,
           cachedFirefoxSize == size {
            return cachedFirefoxTab
        }

        cachedFirefoxPath = recoveryPath
        cachedFirefoxMTime = mtime
        cachedFirefoxSize = size

        guard let compressed = try? Data(contentsOf: URL(fileURLWithPath: recoveryPath)),
              let jsonData = Self.decompressMozLz4(compressed),
              let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let windows = root["windows"] as? [[String: Any]] else {
            cachedFirefoxTab = nil
            return nil
        }

        var bestYTMWatch: FirefoxTabInfo?
        var bestYTMOther: FirefoxTabInfo?
        var bestYTWatch: FirefoxTabInfo?

        for win in windows {
            guard let tabs = win["tabs"] as? [[String: Any]] else { continue }
            for tab in tabs {
                if (tab["hidden"] as? Bool) == true { continue }
                guard let entries = tab["entries"] as? [[String: Any]], !entries.isEmpty else { continue }
                let idx = max(0, min(entries.count - 1, ((tab["index"] as? Int) ?? entries.count) - 1))
                let entry = entries[idx]
                guard let url = entry["url"] as? String else { continue }
                let lower = url.lowercased()
                let title = (entry["title"] as? String) ?? ""
                let lastAccessed = (tab["lastAccessed"] as? Double) ?? 0

                if lower.contains("music.youtube.com/watch") {
                    let info = FirefoxTabInfo(url: url, title: title, isYouTubeMusic: true, lastAccessed: lastAccessed)
                    if bestYTMWatch == nil || lastAccessed > bestYTMWatch!.lastAccessed {
                        bestYTMWatch = info
                    }
                } else if lower.contains("music.youtube.com") {
                    let info = FirefoxTabInfo(url: url, title: title, isYouTubeMusic: true, lastAccessed: lastAccessed)
                    if bestYTMOther == nil || lastAccessed > bestYTMOther!.lastAccessed {
                        bestYTMOther = info
                    }
                } else if lower.contains("youtube.com/watch") {
                    let info = FirefoxTabInfo(url: url, title: title, isYouTubeMusic: false, lastAccessed: lastAccessed)
                    if bestYTWatch == nil || lastAccessed > bestYTWatch!.lastAccessed {
                        bestYTWatch = info
                    }
                }
            }
        }

        let chosen = bestYTMWatch ?? bestYTMOther ?? bestYTWatch
        cachedFirefoxTab = chosen
        return chosen
    }

    private func locateFirefoxRecoveryFile() -> String? {
        let base = "\(NSHomeDirectory())/Library/Application Support/Firefox/Profiles"
        guard let profiles = try? FileManager.default.contentsOfDirectory(atPath: base) else { return nil }
        var newestPath: String?
        var newestDate: Date = .distantPast
        for p in profiles {
            let candidate = "\(base)/\(p)/sessionstore-backups/recovery.jsonlz4"
            if let attrs = try? FileManager.default.attributesOfItem(atPath: candidate),
               let mtime = attrs[.modificationDate] as? Date,
               mtime > newestDate {
                newestDate = mtime
                newestPath = candidate
            }
        }
        return newestPath
    }

    private static func decompressMozLz4(_ data: Data) -> Data? {
        // Header: 8 bytes "mozLz40\0" + 4 bytes little-endian uint32 uncompressed size
        guard data.count > 12 else { return nil }
        let magic = Data("mozLz40\0".utf8)
        guard data.prefix(8) == magic else { return nil }

        let uncompressedSize = data.subdata(in: 8..<12).withUnsafeBytes {
            $0.load(as: UInt32.self).littleEndian
        }
        guard uncompressedSize > 0, uncompressedSize < 64 * 1024 * 1024 else { return nil }

        let dstCap = Int(uncompressedSize)
        var dst = Data(count: dstCap)
        let decodedCount: Int = data.withUnsafeBytes { srcRaw in
            dst.withUnsafeMutableBytes { dstRaw in
                guard let srcBase = srcRaw.baseAddress?.assumingMemoryBound(to: UInt8.self),
                      let dstBase = dstRaw.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                    return 0
                }
                return compression_decode_buffer(
                    dstBase, dstCap,
                    srcBase.advanced(by: 12), data.count - 12,
                    nil,
                    COMPRESSION_LZ4_RAW
                )
            }
        }
        guard decodedCount > 0 else { return nil }
        if decodedCount < dstCap {
            dst.count = decodedCount
        }
        return dst
    }

    private static func readFirefoxYouTubeMusicWindowTitle() -> String? {
        guard AXIsProcessTrusted() else { return nil }
        guard let ff = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleIdentifier?.lowercased() == "org.mozilla.firefox"
        }) else { return nil }

        let appEl = AXUIElementCreateApplication(ff.processIdentifier)
        var winRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &winRef) == .success,
              let windows = winRef as? [AXUIElement] else { return nil }

        for win in windows {
            var titleRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(win, kAXTitleAttribute as CFString, &titleRef) == .success,
               let title = titleRef as? String,
               title.localizedCaseInsensitiveContains("YouTube Music") {
                return title
            }
        }
        return nil
    }

    // MARK: - YouTube oEmbed Metadata Enrichment

    private func cachedOrFetchOEmbed(videoID: String) -> YouTubeOEmbed? {
        oembedLock.lock()
        if let hit = oembedCache[videoID] {
            oembedLock.unlock()
            return hit
        }
        let shouldFetch = !oembedInFlight.contains(videoID)
        if shouldFetch {
            oembedInFlight.insert(videoID)
        }
        oembedLock.unlock()

        if shouldFetch {
            let urlStr = "https://www.youtube.com/oembed?url=https://www.youtube.com/watch?v=\(videoID)&format=json"
            if let url = URL(string: urlStr) {
                var req = URLRequest(url: url, timeoutInterval: 6.0)
                req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
                URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
                    guard let self = self else { return }
                    var decoded: YouTubeOEmbed? = nil
                    if let d = data {
                        decoded = try? JSONDecoder().decode(YouTubeOEmbed.self, from: d)
                    }
                    self.oembedLock.lock()
                    self.oembedInFlight.remove(videoID)
                    if let meta = decoded {
                        if self.oembedCache.count > 120 {
                            self.oembedCache.removeAll()
                        }
                        self.oembedCache[videoID] = meta
                    }
                    self.oembedLock.unlock()

                    if decoded != nil {
                        DispatchQueue.main.async {
                            self.onMetadataUpdated?()
                        }
                    }
                }.resume()
            }
        }
        return nil
    }

    private static func extractYouTubeVideoID(from urlStr: String) -> String? {
        guard let comps = URLComponents(string: urlStr) else { return nil }
        if let v = comps.queryItems?.first(where: { $0.name == "v" })?.value, !v.isEmpty {
            return v
        }
        return nil
    }

    private static func cleanYouTubeTitle(_ raw: String) -> String {
        var s = raw
        for suffix in [
            " — Mozilla Firefox",
            " - Mozilla Firefox",
            " - YouTube Music",
            " — YouTube Music",
            " - YouTube",
            " — YouTube"
        ] {
            if s.hasSuffix(suffix) {
                s = String(s.dropLast(suffix.count))
            }
        }
        // Strip leading notification count like "(1) "
        if let range = s.range(of: #"^\(\d+\)\s+"#, options: .regularExpression) {
            s.removeSubrange(range)
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func cleanTopicArtist(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in [" - Topic", " – Topic", "VEVO"] {
            if s.hasSuffix(suffix) {
                s = String(s.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return s
    }

    private static func splitDashTitle(_ s: String) -> (artist: String, title: String)? {
        let parts = s.components(separatedBy: " - ")
        if parts.count == 2 {
            let left = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let right = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if !left.isEmpty && !right.isEmpty {
                return (left, right)
            }
        }
        return nil
    }

    // MARK: - Other Player Queries (Spotify, Apple Music, VLC, Chrome, Safari)

    private func querySpotify(vol: Int, muted: Bool) -> NowPlayingSnapshot? {
        let script = """
        tell application "Spotify"
            set st to player state as string
            if st is "stopped" then return "STOPPED"
            set tName to name of current track
            set tArt to artist of current track
            set tAlb to album of current track
            set tUrl to artwork url of current track
            set tDur to (duration of current track) / 1000
            set tPos to player position
            return st & "|||" & tName & "|||" & tArt & "|||" & tAlb & "|||" & tUrl & "|||" & (tPos as string) & "|||" & (tDur as string)
        end tell
        """
        guard let out = Self.runOSAScript(script), out != "STOPPED" else { return nil }
        let p = out.components(separatedBy: "|||")
        guard p.count >= 7 else { return nil }
        let playing = p[0].lowercased() == "playing"
        let art = p[4].trimmingCharacters(in: .whitespacesAndNewlines)
        return NowPlayingSnapshot(
            source: "SPOTIFY",
            title: p[1],
            artist: p[2],
            album: p[3],
            artworkDataURL: art.isEmpty ? nil : art,
            isPlaying: playing,
            positionSec: Double(p[5]) ?? 0,
            durationSec: Double(p[6]) ?? 0,
            canSeek: true,
            volumePct: vol,
            isMuted: muted
        )
    }

    private func queryAppleMusic(vol: Int, muted: Bool) -> NowPlayingSnapshot? {
        let script = """
        tell application "Music"
            set st to player state as string
            if st is "stopped" then return "STOPPED"
            set tName to name of current track
            set tArt to artist of current track
            set tAlb to album of current track
            set tDur to duration of current track
            set tPos to player position
            return st & "|||" & tName & "|||" & tArt & "|||" & tAlb & "|||" & (tPos as string) & "|||" & (tDur as string)
        end tell
        """
        guard let out = Self.runOSAScript(script), out != "STOPPED" else { return nil }
        let p = out.components(separatedBy: "|||")
        guard p.count >= 6 else { return nil }
        let playing = p[0].lowercased() == "playing"
        let trackKey = "music|\(p[1])|\(p[2])|\(p[3])"
        if trackKey != lastArtworkTrackKey {
            lastArtworkTrackKey = trackKey
            cachedArtworkDataURL = Self.fetchAppleMusicArtworkDataURL()
        }
        return NowPlayingSnapshot(
            source: "MUSIC",
            title: p[1],
            artist: p[2],
            album: p[3],
            artworkDataURL: cachedArtworkDataURL,
            isPlaying: playing,
            positionSec: Double(p[4]) ?? 0,
            durationSec: Double(p[5]) ?? 0,
            canSeek: true,
            volumePct: vol,
            isMuted: muted
        )
    }

    private static func fetchAppleMusicArtworkDataURL() -> String? {
        let tmpPath = "/tmp/agy_nowplaying_art.img"
        try? FileManager.default.removeItem(atPath: tmpPath)
        let script = """
        tell application "Music"
            if (count of artworks of current track) > 0 then
                set rawData to raw data of artwork 1 of current track
                set f to open for access POSIX file "\(tmpPath)" with write permission
                set eof f to 0
                write rawData to f
                close access f
                return "OK"
            end if
        end tell
        return "NONE"
        """
        guard runOSAScript(script) == "OK",
              let data = try? Data(contentsOf: URL(fileURLWithPath: tmpPath)),
              !data.isEmpty else { return nil }
        try? FileManager.default.removeItem(atPath: tmpPath)
        let mime = data.starts(with: [0x89, 0x50, 0x4E, 0x47]) ? "image/png" : "image/jpeg"
        return "data:\(mime);base64,\(data.base64EncodedString())"
    }

    private func queryVLC(vol: Int, muted: Bool) -> NowPlayingSnapshot? {
        let script = """
        tell application "VLC"
            if name of current item is missing value then return "STOPPED"
            set tName to name of current item
            set tPlaying to playing
            set tDur to duration of current item
            set tPos to current time
            return (tPlaying as string) & "|||" & tName & "|||" & (tPos as string) & "|||" & (tDur as string)
        end tell
        """
        guard let out = Self.runOSAScript(script), out != "STOPPED" else { return nil }
        let p = out.components(separatedBy: "|||")
        guard p.count >= 4 else { return nil }
        return NowPlayingSnapshot(
            source: "VLC",
            title: p[1],
            artist: "VLC Media Player",
            album: "",
            artworkDataURL: nil,
            isPlaying: p[0].lowercased() == "true",
            positionSec: Double(p[2]) ?? 0,
            durationSec: Double(p[3]) ?? 0,
            canSeek: false,
            volumePct: vol,
            isMuted: muted
        )
    }

    private func queryChrome(vol: Int, muted: Bool) -> NowPlayingSnapshot? {
        let script = """
        tell application "Google Chrome"
            repeat with w in windows
                repeat with t in tabs of w
                    set u to URL of t
                    if u contains "music.youtube.com" then
                        return (title of t) & "|||" & u
                    end if
                end repeat
            end repeat
            repeat with w in windows
                repeat with t in tabs of w
                    set u to URL of t
                    if u contains "youtube.com/watch" or u contains "soundcloud.com" or u contains "open.spotify.com" then
                        return (title of t) & "|||" & u
                    end if
                end repeat
            end repeat
        end tell
        return "NONE"
        """
        guard let out = Self.runOSAScript(script), out != "NONE" else { return nil }
        return buildBrowserSnapshot(browserName: "Chrome", rawOut: out, vol: vol, muted: muted)
    }

    private func querySafari(vol: Int, muted: Bool) -> NowPlayingSnapshot? {
        let script = """
        tell application "Safari"
            repeat with w in windows
                repeat with t in tabs of w
                    set u to URL of t
                    if u contains "music.youtube.com" then
                        return (name of t) & "|||" & u
                    end if
                end repeat
            end repeat
            repeat with w in windows
                repeat with t in tabs of w
                    set u to URL of t
                    if u contains "youtube.com/watch" or u contains "soundcloud.com" or u contains "open.spotify.com" then
                        return (name of t) & "|||" & u
                    end if
                end repeat
            end repeat
        end tell
        return "NONE"
        """
        guard let out = Self.runOSAScript(script), out != "NONE" else { return nil }
        return buildBrowserSnapshot(browserName: "Safari", rawOut: out, vol: vol, muted: muted)
    }

    private func buildBrowserSnapshot(browserName: String, rawOut: String, vol: Int, muted: Bool) -> NowPlayingSnapshot? {
        let p = rawOut.components(separatedBy: "|||")
        guard p.count >= 2 else { return nil }
        let urlStr = p[1]
        let isYTM = urlStr.lowercased().contains("music.youtube.com")
        var title = Self.cleanYouTubeTitle(p[0])
        var artist = isYTM ? "YouTube Music" : (URL(string: urlStr)?.host?.replacingOccurrences(of: "www.", with: "") ?? browserName)
        var artworkURL: String? = nil

        if let vid = Self.extractYouTubeVideoID(from: urlStr) {
            if let meta = cachedOrFetchOEmbed(videoID: vid) {
                if title.isEmpty || title.lowercased() == "youtube music", let t = meta.title {
                    title = t
                }
                if let a = meta.author_name, !a.isEmpty {
                    artist = Self.cleanTopicArtist(a)
                }
                artworkURL = meta.thumbnail_url ?? "https://i.ytimg.com/vi/\(vid)/hqdefault.jpg"
            } else {
                artworkURL = "https://i.ytimg.com/vi/\(vid)/hqdefault.jpg"
            }
        }
        return NowPlayingSnapshot(
            source: isYTM ? "YT MUSIC" : browserName.uppercased(),
            title: title.isEmpty ? "YouTube Music" : title,
            artist: artist,
            album: browserName,
            artworkDataURL: artworkURL,
            isPlaying: Self.isSystemAudioRunning(),
            positionSec: 0,
            durationSec: 0,
            canSeek: false,
            volumePct: vol,
            isMuted: muted
        )
    }

    // MARK: - CoreAudio (Zero-Subprocess Volume & Active Audio Detection)

    static func defaultOutputDevice() -> AudioDeviceID {
        var devID = AudioDeviceID(0)
        var sz = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &sz, &devID)
        return status == noErr ? devID : kAudioObjectUnknown
    }

    static func isSystemAudioRunning() -> Bool {
        let devID = defaultOutputDevice()
        guard devID != kAudioObjectUnknown else { return false }
        var running: UInt32 = 0
        var sz = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(devID, &addr, 0, nil, &sz, &running)
        return status == noErr && running != 0
    }

    static func readSystemVolume() -> (Int, Bool) {
        let devID = defaultOutputDevice()
        guard devID != kAudioObjectUnknown else { return (50, false) }

        var vol: Float32 = 0.5
        var volSz = UInt32(MemoryLayout<Float32>.size)
        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectGetPropertyData(devID, &volAddr, 0, nil, &volSz, &vol) != noErr {
            volAddr.mSelector = kAudioDevicePropertyVolumeScalar
            volAddr.mElement = 1
            _ = AudioObjectGetPropertyData(devID, &volAddr, 0, nil, &volSz, &vol)
        }

        var muted: UInt32 = 0
        var muteSz = UInt32(MemoryLayout<UInt32>.size)
        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectGetPropertyData(devID, &muteAddr, 0, nil, &muteSz, &muted) != noErr {
            muteAddr.mElement = 1
            _ = AudioObjectGetPropertyData(devID, &muteAddr, 0, nil, &muteSz, &muted)
        }
        return (Int(round(vol * 100.0)), muted != 0)
    }

    static func setSystemVolume(_ scalar: Float32) {
        let devID = defaultOutputDevice()
        guard devID != kAudioObjectUnknown else { return }
        var val = min(max(scalar, 0.0), 1.0)
        let sz = UInt32(MemoryLayout<Float32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectSetPropertyData(devID, &addr, 0, nil, sz, &val) != noErr {
            addr.mSelector = kAudioDevicePropertyVolumeScalar
            addr.mElement = 1
            _ = AudioObjectSetPropertyData(devID, &addr, 0, nil, sz, &val)
        }
    }

    private static func postMediaKey(_ keyType: Int32) {
        func send(down: Bool) {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00)
            let data1 = Int((keyType << 16) | (down ? 0xa00 : 0xb00))
            if let ev = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: flags,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            )?.cgEvent {
                ev.post(tap: .cgSessionEventTap)
            }
        }
        send(down: true)
        send(down: false)
    }

    private static func runOSAScript(_ source: String) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", source]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }
            return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return nil
        }
    }
}
