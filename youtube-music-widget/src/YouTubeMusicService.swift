import Foundation

struct YTMTrack: Codable, Equatable {
    let videoId: String
    let title: String
    let artist: String
    let album: String
    let durationText: String
    let durationSec: Double
    let artworkURL: String?
    var subtitle: String? = nil
    var isCircle: Bool? = nil
    var isWide: Bool? = nil
    var playlistId: String? = nil
    var browseId: String? = nil
}

final class YouTubeMusicService {
    static let shared = YouTubeMusicService()

    private let recentFilePath = "\(NSHomeDirectory())/.config/agy-assistant/ytm_recent.json"
    private let session: URLSession
    private var recentTracks: [YTMTrack] = []
    private let lock = NSLock()

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 15
        self.session = URLSession(configuration: cfg)
        loadRecentFromDisk()
    }

    // MARK: - Listen Again / Recent Store

    func getRecentTracks() -> [YTMTrack] {
        lock.lock()
        defer { lock.unlock() }
        return recentTracks
    }

    @discardableResult
    func recordPlayed(_ track: YTMTrack) -> [YTMTrack] {
        lock.lock()
        recentTracks.removeAll { !$0.videoId.isEmpty && $0.videoId == track.videoId }
        var item = track
        if item.subtitle == nil || item.subtitle?.isEmpty == true {
            item.subtitle = "Song · \(track.artist)"
        }
        recentTracks.insert(item, at: 0)
        if recentTracks.count > 30 {
            recentTracks = Array(recentTracks.prefix(30))
        }
        let copy = recentTracks
        lock.unlock()
        saveRecentToDisk(copy)
        return copy
    }

    @discardableResult
    func replaceWithListenAgain(_ accountTracks: [YTMTrack]) -> [YTMTrack] {
        guard !accountTracks.isEmpty else { return getRecentTracks() }
        lock.lock()
        recentTracks = Array(accountTracks.prefix(30))
        let copy = recentTracks
        lock.unlock()
        saveRecentToDisk(copy)
        return copy
    }

    private func loadRecentFromDisk() {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: recentFilePath)),
              let decoded = try? JSONDecoder().decode([YTMTrack].self, from: data) else {
            return
        }
        lock.lock()
        recentTracks = decoded
        lock.unlock()
    }

    private func saveRecentToDisk(_ list: [YTMTrack]) {
        let dir = "\(NSHomeDirectory())/.config/agy-assistant"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(list) {
            try? data.write(to: URL(fileURLWithPath: recentFilePath), options: .atomic)
        }
    }

    // MARK: - YouTube Music Search (InnerTube WEB_REMIX)

    func searchSongs(query: String, completion: @escaping ([YTMTrack]) -> Void) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: "https://music.youtube.com/youtubei/v1/search") else {
            DispatchQueue.main.async { completion([]) }
            return
        }

        // Unfiltered YouTube Music search (returns Top Result + Songs + Videos, matching music.youtube.com)
        let body: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "WEB_REMIX",
                    "clientVersion": "1.20250101.01.00",
                    "hl": "en",
                    "gl": "US"
                ]
            ],
            "query": trimmed
        ]

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("https://music.youtube.com", forHTTPHeaderField: "Origin")
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        session.dataTask(with: req) { data, _, _ in
            guard let data = data,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            let tracks = Self.parseSearchResults(root)
            DispatchQueue.main.async { completion(tracks) }
        }.resume()
    }

    // MARK: - Up Next Radio Queue / Playlist Fetch

    func fetchUpNext(videoId: String, completion: @escaping ([YTMTrack]) -> Void) {
        fetchQueue(videoId: videoId, playlistId: "RDAMVM\(videoId)", completion: completion)
    }

    func fetchPlaylistTracks(playlistId: String, completion: @escaping ([YTMTrack]) -> Void) {
        fetchQueue(videoId: nil, playlistId: playlistId, completion: completion)
    }

    private func fetchQueue(videoId: String?, playlistId: String, completion: @escaping ([YTMTrack]) -> Void) {
        guard let url = URL(string: "https://music.youtube.com/youtubei/v1/next") else {
            DispatchQueue.main.async { completion([]) }
            return
        }

        var body: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "WEB_REMIX",
                    "clientVersion": "1.20250101.01.00",
                    "hl": "en",
                    "gl": "US"
                ]
            ],
            "playlistId": playlistId,
            "isAudioOnly": true
        ]
        if let vid = videoId {
            body["videoId"] = vid
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("https://music.youtube.com", forHTTPHeaderField: "Origin")
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        session.dataTask(with: req) { data, _, _ in
            guard let data = data,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            let tracks = Self.parseUpNextResults(root)
            DispatchQueue.main.async { completion(tracks) }
        }.resume()
    }

    // MARK: - Listen Again & Quick Picks Parsers

    static func parseHomeShelves(_ root: [String: Any]) -> (listenAgain: [YTMTrack], quickPicks: [YTMTrack]) {
        guard let contents = root["contents"] as? [String: Any],
              let single = contents["singleColumnBrowseResultsRenderer"] as? [String: Any],
              let tabs = single["tabs"] as? [[String: Any]] else {
            return ([], [])
        }

        var listenAgainItems: [YTMTrack] = []
        var quickPicksItems: [YTMTrack] = []
        var fallbackCarouselItems: [YTMTrack] = []
        var fallbackHistoryItems: [YTMTrack] = []
        var seenLA = Set<String>()
        var seenQP = Set<String>()
        var seenFB = Set<String>()
        var seenHist = Set<String>()

        for tab in tabs {
            guard let tabR = tab["tabRenderer"] as? [String: Any],
                  let tabContent = tabR["content"] as? [String: Any],
                  let sectionList = tabContent["sectionListRenderer"] as? [String: Any],
                  let sections = sectionList["contents"] as? [[String: Any]] else { continue }

            for sec in sections {
                if let carousel = sec["musicCarouselShelfRenderer"] as? [String: Any],
                   let items = carousel["contents"] as? [[String: Any]] {
                    let headerTitle = extractCarouselTitle(carousel).lowercased()
                    let isListenAgain = headerTitle.contains("listen again") || headerTitle.contains("réécouter")
                    let isQuickPicks = headerTitle.contains("quick pick") || headerTitle.contains("sélection") || headerTitle.contains("forgotten") || headerTitle.contains("favorites")

                    for item in items {
                        if let twoRow = item["musicTwoRowItemRenderer"] as? [String: Any] {
                            if isListenAgain {
                                if let t = parseTwoRowItem(twoRow, seen: &seenLA) { listenAgainItems.append(t) }
                            } else if isQuickPicks && quickPicksItems.count < 24 {
                                if let t = parseTwoRowItem(twoRow, seen: &seenQP) { quickPicksItems.append(t) }
                            } else if fallbackCarouselItems.count < 20 {
                                if let t = parseTwoRowItem(twoRow, seen: &seenFB) { fallbackCarouselItems.append(t) }
                            }
                        } else if let r = item["musicResponsiveListItemRenderer"] as? [String: Any] {
                            if isListenAgain {
                                if let t = parseResponsiveItem(r, seen: &seenLA) { listenAgainItems.append(t) }
                            } else if isQuickPicks && quickPicksItems.count < 24 {
                                if let t = parseResponsiveItem(r, seen: &seenQP) { quickPicksItems.append(t) }
                            } else if fallbackCarouselItems.count < 20 {
                                if let t = parseResponsiveItem(r, seen: &seenFB) { fallbackCarouselItems.append(t) }
                            }
                        }
                    }
                }

                if let shelf = sec["musicShelfRenderer"] as? [String: Any],
                   let items = shelf["contents"] as? [[String: Any]] {
                    for item in items {
                        guard let r = item["musicResponsiveListItemRenderer"] as? [String: Any],
                              let t = parseResponsiveItem(r, seen: &seenHist) else { continue }
                        fallbackHistoryItems.append(t)
                        if fallbackHistoryItems.count >= 25 { break }
                    }
                }
            }
        }

        let primary = !listenAgainItems.isEmpty ? listenAgainItems : (!fallbackCarouselItems.isEmpty ? fallbackCarouselItems : fallbackHistoryItems)
        let picks = !quickPicksItems.isEmpty ? quickPicksItems : fallbackCarouselItems
        return (primary, picks)
    }

    static func parseListenAgainResults(_ root: [String: Any]) -> [YTMTrack] {
        return parseHomeShelves(root).listenAgain
    }

    private static func extractCarouselTitle(_ carousel: [String: Any]) -> String {
        guard let header = carousel["header"] as? [String: Any],
              let basic = header["musicCarouselShelfBasicHeaderRenderer"] as? [String: Any],
              let titleObj = basic["title"] as? [String: Any],
              let runs = titleObj["runs"] as? [[String: Any]] else {
            return ""
        }
        return runs.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parseTwoRowItem(_ twoRow: [String: Any], seen: inout Set<String>) -> YTMTrack? {
        let titleRuns = ((twoRow["title"] as? [String: Any])?["runs"] as? [[String: Any]]) ?? []
        let title = titleRuns.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }

        let subRuns = ((twoRow["subtitle"] as? [String: Any])?["runs"] as? [[String: Any]]) ?? []
        let subtitle = subRuns.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)

        // Extract endpoints (watch video, playlist/album, or artist browse)
        var videoId = ""
        var playlistId: String? = nil
        var browseId: String? = nil
        var isArtistPage = false

        if let nav = twoRow["navigationEndpoint"] as? [String: Any] {
            if let watch = nav["watchEndpoint"] as? [String: Any] {
                videoId = (watch["videoId"] as? String) ?? ""
                playlistId = watch["playlistId"] as? String
            } else if let watchPl = nav["watchPlaylistEndpoint"] as? [String: Any] {
                playlistId = watchPl["playlistId"] as? String
            } else if let browse = nav["browseEndpoint"] as? [String: Any] {
                browseId = browse["browseId"] as? String
                if let cfg = browse["browseEndpointContextSupportedConfigs"] as? [String: Any],
                   let mcfg = cfg["browseEndpointContextMusicConfig"] as? [String: Any],
                   let pt = mcfg["pageType"] as? String,
                   pt.contains("ARTIST") {
                    isArtistPage = true
                }
            }
        }

        // Also check the overlay play button endpoint (often provides a direct playlistId/videoId for albums & artists!)
        if let overlay = twoRow["thumbnailOverlay"] as? [String: Any],
           let thumbOv = overlay["musicItemThumbnailOverlayRenderer"] as? [String: Any],
           let content = thumbOv["content"] as? [String: Any],
           let playBtn = content["musicPlayButtonRenderer"] as? [String: Any],
           let playNav = playBtn["playNavigationEndpoint"] as? [String: Any] {
            if videoId.isEmpty, let watch = playNav["watchEndpoint"] as? [String: Any] {
                videoId = (watch["videoId"] as? String) ?? ""
                if playlistId == nil { playlistId = watch["playlistId"] as? String }
            }
            if playlistId == nil, let watchPl = playNav["watchPlaylistEndpoint"] as? [String: Any] {
                playlistId = watchPl["playlistId"] as? String
            }
        }

        let dedupKey = !videoId.isEmpty ? "v:\(videoId)" : (playlistId != nil ? "p:\(playlistId!)" : "b:\(browseId ?? title)")
        guard seen.insert(dedupKey).inserted else { return nil }

        // Detect circle (Artist) vs 16:9 wide (Video) vs square (Song / Album)
        let aspect = (twoRow["aspectRatio"] as? String) ?? ""
        let isWide = aspect.contains("16_9") || aspect.contains("RECTANGLE")

        let mtr = (twoRow["thumbnailRenderer"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any]
        let crop = (mtr?["thumbnailCrop"] as? String) ?? ""
        let isCircle = isArtistPage || crop.contains("CIRCLE") || subtitle.lowercased().contains("subscriber")

        let rawThumb = extractThumbnailURL(from: twoRow["thumbnailRenderer"] as? [String: Any])
        let thumb = isWide ? rawThumb : upgradeArtworkURL(rawThumb)

        // Clean artist extraction from subtitle ("Song • Lorn" -> "Lorn", "COLORS • 361k views" -> "COLORS")
        let subParts = subtitle.components(separatedBy: " • ").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        var artist = title
        if !isCircle {
            let nonLabel = subParts.filter { !["Song", "Video", "Album", "Single", "EP", "Playlist"].contains($0) && !$0.isEmpty }
            artist = nonLabel.first ?? "YouTube Music"
        }

        return YTMTrack(
            videoId: videoId,
            title: title,
            artist: artist,
            album: "",
            durationText: "",
            durationSec: 0,
            artworkURL: thumb,
            subtitle: subtitle.isEmpty ? artist : subtitle,
            isCircle: isCircle,
            isWide: isWide,
            playlistId: playlistId,
            browseId: browseId
        )
    }

    // MARK: - Search & Up Next Parsers

    private static func parseSearchResults(_ root: [String: Any]) -> [YTMTrack] {
        var out: [YTMTrack] = []
        var seen: Set<String> = []

        guard let contents = root["contents"] as? [String: Any],
              let tabbed = contents["tabbedSearchResultsRenderer"] as? [String: Any],
              let tabs = tabbed["tabs"] as? [[String: Any]] else {
            return []
        }

        for tab in tabs {
            guard let tabR = tab["tabRenderer"] as? [String: Any],
                  let tabContent = tabR["content"] as? [String: Any],
                  let sectionList = tabContent["sectionListRenderer"] as? [String: Any],
                  let sections = sectionList["contents"] as? [[String: Any]] else { continue }

            for sec in sections {
                // 1. Top Result Card (musicCardShelfRenderer) — often holds the exact Video or Song match!
                if let card = sec["musicCardShelfRenderer"] as? [String: Any] {
                    if let topTrack = parseCardShelfTopResult(card, seen: &seen) {
                        out.append(topTrack)
                    }
                    if let subItems = card["contents"] as? [[String: Any]] {
                        for item in subItems {
                            if let r = item["musicResponsiveListItemRenderer"] as? [String: Any],
                               let track = parseResponsiveItem(r, seen: &seen) {
                                out.append(track)
                                if out.count >= 18 { return out }
                            }
                        }
                    }
                }

                // 2. Songs / Videos / Top Result shelves (musicShelfRenderer)
                if let shelf = sec["musicShelfRenderer"] as? [String: Any],
                   let items = shelf["contents"] as? [[String: Any]] {
                    for item in items {
                        guard let r = item["musicResponsiveListItemRenderer"] as? [String: Any],
                              let track = parseResponsiveItem(r, seen: &seen) else { continue }
                        out.append(track)
                        if out.count >= 18 { return out }
                    }
                }
            }
        }
        return out
    }

    private static func parseCardShelfTopResult(_ card: [String: Any], seen: inout Set<String>) -> YTMTrack? {
        let titleRuns = ((card["title"] as? [String: Any])?["runs"] as? [[String: Any]]) ?? []
        let title = titleRuns.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }

        var vid = ""
        var playlistId: String? = nil

        for run in titleRuns {
            if let nav = run["navigationEndpoint"] as? [String: Any] {
                if let watch = nav["watchEndpoint"] as? [String: Any], let v = watch["videoId"] as? String {
                    vid = v
                    playlistId = watch["playlistId"] as? String
                    break
                }
            }
        }
        if vid.isEmpty, let onTap = card["onTap"] as? [String: Any],
           let watch = onTap["watchEndpoint"] as? [String: Any],
           let v = watch["videoId"] as? String {
            vid = v
            playlistId = watch["playlistId"] as? String
        }
        if vid.isEmpty, let buttons = card["buttons"] as? [[String: Any]] {
            for b in buttons {
                if let br = b["buttonRenderer"] as? [String: Any],
                   let nav = br["command"] as? [String: Any],
                   let watch = nav["watchEndpoint"] as? [String: Any],
                   let v = watch["videoId"] as? String {
                    vid = v
                    playlistId = watch["playlistId"] as? String
                    break
                }
            }
        }
        guard !vid.isEmpty, seen.insert(vid).inserted else { return nil }

        let subRuns = ((card["subtitle"] as? [String: Any])?["runs"] as? [[String: Any]]) ?? []
        let sub = subRuns.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = sub.components(separatedBy: " • ").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        var durText = ""
        if let last = parts.last, parseDurationSec(last) > 0 {
            durText = last
        }
        let nonLabels = parts.filter {
            !["Song", "Video", "Single", "EP", "Album"].contains($0) && !$0.isEmpty && $0 != durText
        }
        let artist = nonLabels.first ?? "YouTube Music"
        let thumb = upgradeArtworkURL(extractThumbnailURL(from: card["thumbnail"] as? [String: Any]))

        return YTMTrack(
            videoId: vid,
            title: title,
            artist: artist,
            album: "",
            durationText: durText,
            durationSec: parseDurationSec(durText),
            artworkURL: thumb,
            subtitle: sub.isEmpty ? artist : sub,
            playlistId: playlistId
        )
    }

    private static func parseUpNextResults(_ root: [String: Any]) -> [YTMTrack] {
        var out: [YTMTrack] = []
        var seen: Set<String> = []

        guard let contents = root["contents"] as? [String: Any],
              let single = contents["singleColumnMusicWatchNextResultsRenderer"] as? [String: Any],
              let tabbed = single["tabbedRenderer"] as? [String: Any],
              let watchNext = tabbed["watchNextTabbedResultsRenderer"] as? [String: Any],
              let tabs = watchNext["tabs"] as? [[String: Any]] else {
            return []
        }

        for tab in tabs {
            guard let tabR = tab["tabRenderer"] as? [String: Any],
                  let content = tabR["content"] as? [String: Any],
                  let queueR = content["musicQueueRenderer"] as? [String: Any],
                  let queueContent = queueR["content"] as? [String: Any],
                  let panel = queueContent["playlistPanelRenderer"] as? [String: Any],
                  let items = panel["contents"] as? [[String: Any]] else { continue }

            for item in items {
                guard let r = item["playlistPanelVideoRenderer"] as? [String: Any],
                      let vid = r["videoId"] as? String, !seen.contains(vid) else { continue }
                seen.insert(vid)

                let titleRuns = ((r["title"] as? [String: Any])?["runs"] as? [[String: Any]]) ?? []
                let title = titleRuns.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)

                let bylineRuns = ((r["longBylineText"] as? [String: Any])?["runs"] as? [[String: Any]]) ?? []
                let byline = bylineRuns.compactMap { $0["text"] as? String }.joined()
                let parts = byline.components(separatedBy: " • ").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                let artist = parts.first ?? "YouTube Music"
                let album = parts.count > 1 ? parts[1] : ""

                let lenRuns = ((r["lengthText"] as? [String: Any])?["runs"] as? [[String: Any]]) ?? []
                let durText = lenRuns.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)

                let thumbs = ((r["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]) ?? []
                let thumb = upgradeArtworkURL(thumbs.last?["url"] as? String)

                out.append(YTMTrack(
                    videoId: vid,
                    title: title.isEmpty ? "Unknown Track" : title,
                    artist: artist,
                    album: album,
                    durationText: durText,
                    durationSec: parseDurationSec(durText),
                    artworkURL: thumb,
                    subtitle: "Song · \(artist)"
                ))
                if out.count >= 25 { return out }
            }
        }
        return out
    }

    private static func parseResponsiveItem(_ r: [String: Any], seen: inout Set<String>) -> YTMTrack? {
        guard let vid = extractVideoId(from: r), !seen.contains(vid) else { return nil }
        seen.insert(vid)

        let cols = (r["flexColumns"] as? [[String: Any]]) ?? []
        let colTexts: [String] = cols.map { col in
            let cr = col["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any]
            let txt = cr?["text"] as? [String: Any]
            let runs = (txt?["runs"] as? [[String: Any]]) ?? []
            return runs.compactMap { $0["text"] as? String }.joined()
        }

        let fixedCols = (r["fixedColumns"] as? [[String: Any]]) ?? []
        var fixedDur = ""
        for fc in fixedCols {
            let fr = fc["musicResponsiveListItemFixedColumnRenderer"] as? [String: Any]
            let txt = fr?["text"] as? [String: Any]
            let runs = (txt?["runs"] as? [[String: Any]]) ?? []
            let joined = runs.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
            if parseDurationSec(joined) > 0 {
                fixedDur = joined
                break
            }
        }

        let title = colTexts.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Unknown Track"
        let metaRaw = colTexts.count > 1 ? colTexts[1] : ""
        let metaParts = metaRaw.components(separatedBy: " • ").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        var artist = "YouTube Music"
        var album = ""
        var durText = fixedDur

        let filtered = metaParts.filter { !["Song", "Video", "Single", "EP"].contains($0) && !$0.isEmpty }
        if durText.isEmpty, let last = filtered.last, parseDurationSec(last) > 0 {
            durText = last
            let rest = Array(filtered.dropLast())
            if rest.count >= 1 { artist = rest[0] }
            if rest.count >= 2 { album = rest[1] }
        } else {
            if filtered.count >= 1 { artist = filtered[0] }
            if filtered.count >= 2 { album = filtered[1] }
        }

        let thumb = upgradeArtworkURL(extractThumbnailURL(from: r["thumbnail"] as? [String: Any]))
        return YTMTrack(
            videoId: vid,
            title: title,
            artist: artist,
            album: album,
            durationText: durText,
            durationSec: parseDurationSec(durText),
            artworkURL: thumb,
            subtitle: "Song · \(artist)"
        )
    }

    private static func extractVideoId(from r: [String: Any]) -> String? {
        if let overlay = r["overlay"] as? [String: Any],
           let thumbOverlay = overlay["musicItemThumbnailOverlayRenderer"] as? [String: Any],
           let content = thumbOverlay["content"] as? [String: Any],
           let playBtn = content["musicPlayButtonRenderer"] as? [String: Any],
           let nav = playBtn["playNavigationEndpoint"] as? [String: Any],
           let watch = nav["watchEndpoint"] as? [String: Any],
           let vid = watch["videoId"] as? String {
            return vid
        }
        if let playlistItem = r["playlistItemData"] as? [String: Any],
           let vid = playlistItem["videoId"] as? String {
            return vid
        }
        return nil
    }

    private static func extractThumbnailURL(from dict: [String: Any]?) -> String? {
        guard let mtr = dict?["musicThumbnailRenderer"] as? [String: Any],
              let thumbObj = mtr["thumbnail"] as? [String: Any],
              let thumbs = thumbObj["thumbnails"] as? [[String: Any]] else {
            return nil
        }
        return thumbs.last?["url"] as? String
    }

    static func upgradeArtworkURL(_ urlStr: String?) -> String? {
        guard let raw = urlStr, !raw.isEmpty else { return nil }
        if let range = raw.range(of: #"=w\d+-h\d+[^&]*"#, options: .regularExpression) {
            return raw.replacingCharacters(in: range, with: "=w360-h360-l90-rj")
        }
        return raw
    }

    static func parseDurationSec(_ text: String) -> Double {
        let parts = text.split(separator: ":").compactMap { Double($0) }
        if parts.count == 2 { return parts[0] * 60 + parts[1] }
        if parts.count == 3 { return parts[0] * 3600 + parts[1] * 60 + parts[2] }
        return 0
    }
}
