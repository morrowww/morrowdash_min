import Foundation

struct CalendarFeedSummary: Codable {
    let id: String
    let name: String
    let color: String
    let enabled: Bool
    let status: String // "ok", "error", "disabled"
    let error: String?
}

struct CalendarEventItem: Codable {
    let id: String
    let title: String
    let location: String?
    let notes: String?
    let url: String?
    let calendarName: String
    let calendarColor: String
    let isAllDay: Bool
    let isMultiDay: Bool
    let startEpoch: Double
    let endEpoch: Double
    let startTimeLabel: String   // e.g. "08:00" or "ALL DAY"
    let endTimeLabel: String     // e.g. "09:30" or ""
    let fullDateRange: String    // e.g. "Thu, Dec 31 · 01:00 – Sat, Jan 2 · 21:00 EST"
    let origTimeNote: String?    // e.g. "15:00 JST" when event's TZ differs from local TZ
    let origFullRange: String?   // e.g. "Thu, Dec 31 · 15:00 – Sat, Jan 2 · 11:00 JST"
    let dayIndex: Int
}

struct CalendarDayBucket: Codable {
    let dayIndex: Int
    let isoDate: String          // "2026-12-27"
    let dayLabel: String         // "TODAY", "TOMORROW", "TUESDAY, DEC 29", ...
    let dateShort: String        // "DEC 27"
    let weekdayFull: String      // "SUNDAY"
    let dayNumber: String        // "27"
    let timezoneAbbr: String     // e.g. "EST", "JST", "PHT", "HKT"
    let isToday: Bool
    let events: [CalendarEventItem]
}

struct CalendarSnapshot: Codable {
    let timestamp: String
    let todayWeekday: String     // "SUNDAY"
    let todayNumber: String      // "27"
    let todayTimezone: String    // "EST"
    let rangeLabel: String
    let totalEvents: Int
    let nextEvent: CalendarEventItem?
    let days: [CalendarDayBucket]
    let feeds: [CalendarFeedSummary]
    let error: String?
}

private struct ParsedVEvent {
    var uid: String = ""
    var summary: String = "(Untitled)"
    var location: String?
    var description: String?
    var url: String?
    var status: String = "CONFIRMED"
    var dtStart: Date?
    var dtEnd: Date?
    var durationSeconds: TimeInterval?
    var isAllDay: Bool = false
    var tzID: String?
    var rrule: String?
    var exdates: [Date] = []
    var exdateDayKeys: Set<String> = []
    var recurrenceID: Date?
    var recurrenceDayKey: String?
}

final class CalendarService {
    static let horizonDays = 45
    private let session: URLSession

    init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 30
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: cfg)
    }

    func fetchAll(feeds: [CalendarFeed], completion: @escaping (CalendarSnapshot) -> Void) {
        let now = Date()
        let localCal = Calendar.autoupdatingCurrent
        let todayStart = localCal.startOfDay(for: now)
        guard let windowEnd = localCal.date(byAdding: .day, value: Self.horizonDays, to: todayStart) else {
            return
        }

        let enabledFeeds = feeds.filter { $0.enabled && !$0.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

        if feeds.isEmpty {
            let emptySnap = buildSnapshot(
                now: now,
                todayStart: todayStart,
                occurrences: [],
                feedSummaries: [],
                globalError: "NO CALENDARS CONFIGURED — CLICK ✎ TO ADD PROTON ICS LINK"
            )
            DispatchQueue.main.async { completion(emptySnap) }
            return
        }

        if enabledFeeds.isEmpty {
            let summaries = feeds.map {
                CalendarFeedSummary(id: $0.id, name: $0.name.isEmpty ? "Calendar" : $0.name, color: $0.color, enabled: $0.enabled, status: "disabled", error: nil)
            }
            let emptySnap = buildSnapshot(
                now: now,
                todayStart: todayStart,
                occurrences: [],
                feedSummaries: summaries,
                globalError: nil
            )
            DispatchQueue.main.async { completion(emptySnap) }
            return
        }

        let group = DispatchGroup()
        let lock = NSLock()
        var allOccurrences: [Occurrence] = []
        var summaryByID: [String: CalendarFeedSummary] = [:]
        var updatedNames: [String: String] = [:]

        for feed in feeds where !feed.enabled {
            summaryByID[feed.id] = CalendarFeedSummary(
                id: feed.id,
                name: feed.name.isEmpty ? "Calendar" : feed.name,
                color: feed.color,
                enabled: false,
                status: "disabled",
                error: nil
            )
        }

        for feed in enabledFeeds {
            let cleanURLStr = CalendarFeed.sanitizeURL(feed.url)
            guard let url = URL(string: cleanURLStr) else {
                lock.lock()
                summaryByID[feed.id] = CalendarFeedSummary(
                    id: feed.id,
                    name: feed.name.isEmpty ? "Calendar" : feed.name,
                    color: feed.color,
                    enabled: true,
                    status: "error",
                    error: "Invalid URL"
                )
                lock.unlock()
                continue
            }

            group.enter()
            var req = URLRequest(url: url)
            req.setValue("CalendarWidget/1.0 (macOS)", forHTTPHeaderField: "User-Agent")
            session.dataTask(with: req) { data, response, err in
                defer { group.leave() }

                if let err = err {
                    lock.lock()
                    summaryByID[feed.id] = CalendarFeedSummary(
                        id: feed.id,
                        name: feed.name.isEmpty ? "Proton" : feed.name,
                        color: feed.color,
                        enabled: true,
                        status: "error",
                        error: err.localizedDescription
                    )
                    lock.unlock()
                    return
                }

                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    lock.lock()
                    summaryByID[feed.id] = CalendarFeedSummary(
                        id: feed.id,
                        name: feed.name.isEmpty ? "Proton" : feed.name,
                        color: feed.color,
                        enabled: true,
                        status: "error",
                        error: "HTTP \(http.statusCode)"
                    )
                    lock.unlock()
                    return
                }

                guard let data = data, let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                    lock.lock()
                    summaryByID[feed.id] = CalendarFeedSummary(
                        id: feed.id,
                        name: feed.name.isEmpty ? "Proton" : feed.name,
                        color: feed.color,
                        enabled: true,
                        status: "error",
                        error: "Unreadable ICS data"
                    )
                    lock.unlock()
                    return
                }

                let parsed = self.parseICS(
                    text,
                    feedNameFallback: feed.name,
                    feedColor: feed.color,
                    windowStart: todayStart,
                    windowEnd: windowEnd,
                    now: now
                )

                lock.lock()
                allOccurrences.append(contentsOf: parsed.occurrences)
                let resolvedName = feed.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? (parsed.calendarName ?? "Proton")
                    : feed.name
                if feed.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let cn = parsed.calendarName, !cn.isEmpty {
                    updatedNames[feed.id] = cn
                }
                summaryByID[feed.id] = CalendarFeedSummary(
                    id: feed.id,
                    name: resolvedName,
                    color: feed.color,
                    enabled: true,
                    status: "ok",
                    error: nil
                )
                lock.unlock()
            }.resume()
        }

        group.notify(queue: .main) {
            // Auto-populate blank feed names from X-WR-CALNAME on first successful fetch
            if !updatedNames.isEmpty {
                var current = CalendarWidgetSettings.shared.feeds
                var changed = false
                for i in current.indices {
                    if let discovered = updatedNames[current[i].id],
                       current[i].name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        current[i].name = discovered
                        changed = true
                    }
                }
                if changed {
                    CalendarWidgetSettings.shared.feeds = current
                }
            }

            let orderedSummaries = feeds.compactMap { summaryByID[$0.id] }
            let allFailed = !enabledFeeds.isEmpty && orderedSummaries.filter { $0.enabled }.allSatisfy { $0.status == "error" }
            let globalErr = allFailed ? (orderedSummaries.first(where: { $0.error != nil })?.error ?? "SYNC FAILED") : nil

            let snap = self.buildSnapshot(
                now: now,
                todayStart: todayStart,
                occurrences: allOccurrences,
                feedSummaries: orderedSummaries,
                globalError: globalErr
            )
            completion(snap)
        }
    }

    // MARK: - Snapshot Assembly

    private struct Occurrence {
        let uid: String
        let title: String
        let location: String?
        let notes: String?
        let url: String?
        let calendarName: String
        let calendarColor: String
        let isAllDay: Bool
        let start: Date
        let end: Date
        let sourceTZID: String?
    }

    private func buildSnapshot(
        now: Date,
        todayStart: Date,
        occurrences: [Occurrence],
        feedSummaries: [CalendarFeedSummary],
        globalError: String?
    ) -> CalendarSnapshot {
        let localCal = Calendar.autoupdatingCurrent
        let localTZ = TimeZone.autoupdatingCurrent
        let timeFmt = DateFormatter()
        timeFmt.timeZone = localTZ
        timeFmt.dateFormat = "HH:mm"
        let syncFmt = DateFormatter()
        syncFmt.timeZone = localTZ
        syncFmt.dateFormat = "HH:mm:ss"
        let isoFmt = DateFormatter()
        isoFmt.timeZone = localTZ
        isoFmt.dateFormat = "yyyy-MM-dd"
        let shortDateFmt = DateFormatter()
        shortDateFmt.timeZone = localTZ
        shortDateFmt.dateFormat = "MMM d"
        let weekdayShortFmt = DateFormatter()
        weekdayShortFmt.timeZone = localTZ
        weekdayShortFmt.dateFormat = "EEE"
        let weekdayFullFmt = DateFormatter()
        weekdayFullFmt.timeZone = localTZ
        weekdayFullFmt.dateFormat = "EEEE"
        let dayNumFmt = DateFormatter()
        dayNumFmt.timeZone = localTZ
        dayNumFmt.dateFormat = "d"
        let fullDayFmt = DateFormatter()
        fullDayFmt.timeZone = localTZ
        fullDayFmt.dateFormat = "EEE, MMM d"

        // Filter to upcoming / currently active events within the 12-day window
        let windowEnd = localCal.date(byAdding: .day, value: Self.horizonDays, to: todayStart) ?? todayStart.addingTimeInterval(Double(Self.horizonDays) * 86400)
        let active = occurrences.filter { occ in
            guard occ.start < windowEnd else { return false }
            if occ.isAllDay {
                return occ.end > todayStart
            }
            // Keep events that haven't finished yet (or zero-duration events starting >= now - 5m)
            let effectiveEnd = max(occ.end, occ.start.addingTimeInterval(60))
            return effectiveEnd > now
        }.sorted { a, b in
            if a.start != b.start { return a.start < b.start }
            if a.isAllDay != b.isAllDay { return a.isAllDay }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }

        // Deduplicate identical (uid, start, calendarName)
        var seenKeys = Set<String>()
        let deduped = active.filter { occ in
            let key = "\(occ.calendarName)|\(occ.uid)|\(Int(occ.start.timeIntervalSince1970))"
            return seenKeys.insert(key).inserted
        }

        var buckets: [CalendarDayBucket] = []
        var nextItem: CalendarEventItem? = nil

        for dayIdx in 0..<Self.horizonDays {
            guard let dayStart = localCal.date(byAdding: .day, value: dayIdx, to: todayStart),
                  let dayEnd = localCal.date(byAdding: .day, value: 1, to: dayStart) else { continue }

            let dayEvents: [CalendarEventItem] = deduped.compactMap { occ in
                let occEnd = max(occ.end, occ.start.addingTimeInterval(1))
                guard occ.start < dayEnd && occEnd > dayStart else { return nil }

                let spansDays = occ.end.timeIntervalSince(occ.start) > 86400.0
                let isContinuation = occ.start < dayStart && !occ.isAllDay
                let startLbl: String
                let endLbl: String
                if occ.isAllDay {
                    startLbl = "ALL DAY"
                    endLbl = ""
                } else if isContinuation {
                    startLbl = "CONT"
                    endLbl = occ.end <= dayEnd ? timeFmt.string(from: occ.end) : "24:00"
                } else {
                    startLbl = timeFmt.string(from: occ.start)
                    if occ.end > occ.start.addingTimeInterval(60) {
                        endLbl = occ.end <= dayEnd ? timeFmt.string(from: occ.end) : timeFmt.string(from: occ.end) + "+"
                    } else {
                        endLbl = ""
                    }
                }

                // Format rich full date/time range for click-to-inspect detail sheet
                let localStartAbbr = friendlyTZAbbreviation(for: localTZ, at: occ.start)
                let sameLocalDay = localCal.isDate(occ.start, inSameDayAs: occ.end.addingTimeInterval(-1))
                let fullRange: String
                if occ.isAllDay {
                    let inclusiveEnd = occ.end.addingTimeInterval(-1)
                    if localCal.isDate(occ.start, inSameDayAs: inclusiveEnd) {
                        fullRange = "\(fullDayFmt.string(from: occ.start)) · All day"
                    } else {
                        fullRange = "\(fullDayFmt.string(from: occ.start)) – \(fullDayFmt.string(from: inclusiveEnd)) · All day"
                    }
                } else if sameLocalDay {
                    let sT = timeFmt.string(from: occ.start)
                    let eT = timeFmt.string(from: occ.end)
                    fullRange = "\(fullDayFmt.string(from: occ.start)) · \(sT) – \(eT) \(localStartAbbr)"
                } else {
                    let sT = timeFmt.string(from: occ.start)
                    let eT = timeFmt.string(from: occ.end)
                    fullRange = "\(fullDayFmt.string(from: occ.start)) \(sT) – \(fullDayFmt.string(from: occ.end)) \(eT) \(localStartAbbr)"
                }

                // If the event's original Proton timezone differs from the laptop's current timezone,
                // include both a subtle compact tag and a full original-timezone range for the detail sheet.
                var origNote: String? = nil
                var origFull: String? = nil
                if !occ.isAllDay, let srcID = occ.sourceTZID {
                    let srcTZ = resolveTimeZone(srcID)
                    if srcTZ.secondsFromGMT(for: occ.start) != localTZ.secondsFromGMT(for: occ.start) {
                        let origFmt = DateFormatter()
                        origFmt.timeZone = srcTZ
                        origFmt.dateFormat = "HH:mm"
                        let origDayFmt = DateFormatter()
                        origDayFmt.timeZone = srcTZ
                        origDayFmt.dateFormat = "EEE, MMM d"
                        var srcCal = Calendar(identifier: .gregorian)
                        srcCal.timeZone = srcTZ
                        let srcAbbr = friendlyTZAbbreviation(for: srcTZ, at: occ.start)
                        origNote = "\(origFmt.string(from: occ.start)) \(srcAbbr)"
                        if srcCal.isDate(occ.start, inSameDayAs: occ.end.addingTimeInterval(-1)) {
                            origFull = "\(origDayFmt.string(from: occ.start)) · \(origFmt.string(from: occ.start)) – \(origFmt.string(from: occ.end)) \(srcAbbr)"
                        } else {
                            origFull = "\(origDayFmt.string(from: occ.start)) \(origFmt.string(from: occ.start)) – \(origDayFmt.string(from: occ.end)) \(origFmt.string(from: occ.end)) \(srcAbbr)"
                        }
                    }
                }

                return CalendarEventItem(
                    id: "\(occ.uid)-\(dayIdx)-\(Int(occ.start.timeIntervalSince1970))",
                    title: occ.title,
                    location: occ.location,
                    notes: occ.notes,
                    url: occ.url,
                    calendarName: occ.calendarName,
                    calendarColor: occ.calendarColor,
                    isAllDay: occ.isAllDay,
                    isMultiDay: spansDays,
                    startEpoch: occ.start.timeIntervalSince1970,
                    endEpoch: occ.end.timeIntervalSince1970,
                    startTimeLabel: startLbl,
                    endTimeLabel: endLbl,
                    fullDateRange: fullRange,
                    origTimeNote: origNote,
                    origFullRange: origFull,
                    dayIndex: dayIdx
                )
            }

            if nextItem == nil {
                // Prefer first timed/active event, else first all-day event
                nextItem = dayEvents.first(where: { !$0.isAllDay }) ?? dayEvents.first
            }

            let fullWd = weekdayFullFmt.string(from: dayStart).uppercased()
            let shortDt = shortDateFmt.string(from: dayStart).uppercased()
            let label: String
            if dayIdx == 0 {
                label = "TODAY"
            } else if dayIdx == 1 {
                label = "TOMORROW"
            } else {
                label = "\(fullWd), \(shortDt)"
            }

            let tzAbbr = friendlyTZAbbreviation(for: localTZ, at: dayStart.addingTimeInterval(43200))

            buckets.append(CalendarDayBucket(
                dayIndex: dayIdx,
                isoDate: isoFmt.string(from: dayStart),
                dayLabel: label,
                dateShort: shortDt,
                weekdayFull: fullWd,
                dayNumber: dayNumFmt.string(from: dayStart),
                timezoneAbbr: tzAbbr,
                isToday: dayIdx == 0,
                events: dayEvents
            ))
        }

        let lastDay = localCal.date(byAdding: .day, value: Self.horizonDays - 1, to: todayStart) ?? todayStart
        let rangeStr = "\(shortDateFmt.string(from: todayStart).uppercased()) — \(shortDateFmt.string(from: lastDay).uppercased())"
        let todayWd = weekdayFullFmt.string(from: todayStart).uppercased()
        let todayNum = dayNumFmt.string(from: todayStart)
        let todayTZ = friendlyTZAbbreviation(for: localTZ, at: now)

        return CalendarSnapshot(
            timestamp: syncFmt.string(from: now),
            todayWeekday: todayWd,
            todayNumber: todayNum,
            todayTimezone: todayTZ,
            rangeLabel: rangeStr,
            totalEvents: deduped.count,
            nextEvent: nextItem,
            days: buckets,
            feeds: feedSummaries,
            error: globalError
        )
    }

    // MARK: - RFC 5545 ICS Parsing & RRULE Expansion

    private func parseICS(
        _ rawText: String,
        feedNameFallback: String,
        feedColor: String,
        windowStart: Date,
        windowEnd: Date,
        now: Date
    ) -> (calendarName: String?, occurrences: [Occurrence]) {
        // 1. Unfold folded lines per RFC 5545 (CRLF or LF followed by single space/tab)
        let normalized = rawText.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var unfolded: [String] = []
        for rawLine in normalized.components(separatedBy: "\n") {
            if let first = rawLine.first, (first == " " || first == "\t"), !unfolded.isEmpty {
                unfolded[unfolded.count - 1] += String(rawLine.dropFirst())
            } else if !rawLine.isEmpty {
                unfolded.append(rawLine)
            }
        }

        var calName: String?
        var calTZID: String?
        var inEvent = false
        var inAlarm = false
        var cur = ParsedVEvent()
        var events: [ParsedVEvent] = []

        for line in unfolded {
            if line == "BEGIN:VEVENT" {
                inEvent = true
                inAlarm = false
                cur = ParsedVEvent()
                continue
            }
            if line == "END:VEVENT" {
                if inEvent {
                    events.append(cur)
                }
                inEvent = false
                inAlarm = false
                continue
            }
            if line == "BEGIN:VALARM" { inAlarm = true; continue }
            if line == "END:VALARM" { inAlarm = false; continue }
            if inAlarm { continue }

            guard let colonIdx = line.firstIndex(of: ":") else { continue }
            let header = String(line[..<colonIdx])
            let value = String(line[line.index(after: colonIdx)...])

            let headerParts = header.split(separator: ";").map(String.init)
            let propName = (headerParts.first ?? "").uppercased()
            var params: [String: String] = [:]
            for p in headerParts.dropFirst() {
                if let eq = p.firstIndex(of: "=") {
                    let k = String(p[..<eq]).uppercased()
                    let v = String(p[p.index(after: eq)...]).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                    params[k] = v
                }
            }

            if !inEvent {
                if propName == "X-WR-CALNAME" && !value.isEmpty {
                    calName = unescapeICS(value)
                } else if propName == "X-WR-TIMEZONE" && !value.isEmpty {
                    calTZID = value
                }
                continue
            }

            switch propName {
            case "UID":
                cur.uid = value
            case "SUMMARY":
                let s = unescapeICS(value).trimmingCharacters(in: .whitespacesAndNewlines)
                if !s.isEmpty { cur.summary = s }
            case "LOCATION":
                let loc = unescapeICS(value).trimmingCharacters(in: .whitespacesAndNewlines)
                if !loc.isEmpty { cur.location = loc }
            case "DESCRIPTION":
                let desc = unescapeICS(value, preserveNewlines: true).trimmingCharacters(in: .whitespacesAndNewlines)
                if !desc.isEmpty { cur.description = desc }
            case "URL":
                let u = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !u.isEmpty { cur.url = u }
            case "STATUS":
                cur.status = value.uppercased()
            case "RRULE":
                cur.rrule = value
            case "DURATION":
                cur.durationSeconds = parseDuration(value)
            case "DTSTART":
                let tz = params["TZID"] ?? calTZID
                cur.tzID = tz
                let isDateOnly = (params["VALUE"]?.uppercased() == "DATE") || (value.count == 8)
                cur.isAllDay = isDateOnly
                cur.dtStart = parseICSDate(value, tzID: tz, isDateOnly: isDateOnly)
            case "DTEND":
                let tz = params["TZID"] ?? cur.tzID ?? calTZID
                let isDateOnly = (params["VALUE"]?.uppercased() == "DATE") || (value.count == 8)
                cur.dtEnd = parseICSDate(value, tzID: tz, isDateOnly: isDateOnly)
            case "EXDATE":
                let tz = params["TZID"] ?? cur.tzID ?? calTZID
                let isDateOnly = (params["VALUE"]?.uppercased() == "DATE")
                for token in value.split(separator: ",").map(String.init) {
                    let tokenDateOnly = isDateOnly || token.count == 8
                    if let d = parseICSDate(token, tzID: tz, isDateOnly: tokenDateOnly) {
                        cur.exdates.append(d)
                        cur.exdateDayKeys.insert(dayKey(for: d, tzID: tz))
                    }
                }
            case "RECURRENCE-ID":
                let tz = params["TZID"] ?? cur.tzID ?? calTZID
                let isDateOnly = (params["VALUE"]?.uppercased() == "DATE") || (value.count == 8)
                if let d = parseICSDate(value, tzID: tz, isDateOnly: isDateOnly) {
                    cur.recurrenceID = d
                    cur.recurrenceDayKey = dayKey(for: d, tzID: tz)
                }
            default:
                break
            }
        }

        // Index RECURRENCE-ID overrides per UID so master series skip overridden instances
        var overridesByUID: [String: (epochs: Set<Int64>, dayKeys: Set<String>)] = [:]
        for ev in events where ev.recurrenceID != nil {
            var entry = overridesByUID[ev.uid] ?? (Set<Int64>(), Set<String>())
            if let r = ev.recurrenceID {
                entry.epochs.insert(Int64(r.timeIntervalSince1970 / 60.0))
            }
            if let dk = ev.recurrenceDayKey {
                entry.dayKeys.insert(dk)
            }
            overridesByUID[ev.uid] = entry
        }

        let resolvedCalName = feedNameFallback.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (calName ?? "Proton")
            : feedNameFallback

        var results: [Occurrence] = []

        for ev in events {
            guard ev.status != "CANCELLED", let start = ev.dtStart else { continue }
            let duration: TimeInterval
            if let end = ev.dtEnd, end >= start {
                duration = end.timeIntervalSince(start)
            } else if let dur = ev.durationSeconds {
                duration = dur
            } else {
                duration = ev.isAllDay ? 86400 : 3600
            }

            if let rrule = ev.rrule, ev.recurrenceID == nil {
                let starts = expandRRule(
                    rrule: rrule,
                    dtStart: start,
                    tzID: ev.tzID ?? calTZID,
                    windowStart: windowStart.addingTimeInterval(-max(duration, 86400)),
                    windowEnd: windowEnd
                )
                let exMinutes = Set(ev.exdates.map { Int64($0.timeIntervalSince1970 / 60.0) })
                let ov = overridesByUID[ev.uid]
                for occStart in starts {
                    let occMin = Int64(occStart.timeIntervalSince1970 / 60.0)
                    let occDay = dayKey(for: occStart, tzID: ev.tzID ?? calTZID)
                    if exMinutes.contains(occMin) || (ev.isAllDay && ev.exdateDayKeys.contains(occDay)) {
                        continue
                    }
                    if let ov = ov, ov.epochs.contains(occMin) || (ev.isAllDay && ov.dayKeys.contains(occDay)) {
                        continue
                    }
                    let occEnd = occStart.addingTimeInterval(duration)
                    if occEnd > windowStart && occStart < windowEnd {
                        results.append(Occurrence(
                            uid: ev.uid,
                            title: ev.summary,
                            location: ev.location,
                            notes: ev.description,
                            url: ev.url,
                            calendarName: resolvedCalName,
                            calendarColor: feedColor,
                            isAllDay: ev.isAllDay,
                            start: occStart,
                            end: occEnd,
                            sourceTZID: ev.tzID ?? calTZID
                        ))
                    }
                }
            } else {
                let occEnd = start.addingTimeInterval(duration)
                if occEnd > windowStart && start < windowEnd {
                    results.append(Occurrence(
                        uid: ev.uid,
                        title: ev.summary,
                        location: ev.location,
                        notes: ev.description,
                        url: ev.url,
                        calendarName: resolvedCalName,
                        calendarColor: feedColor,
                        isAllDay: ev.isAllDay,
                        start: start,
                        end: occEnd,
                        sourceTZID: ev.tzID ?? calTZID
                    ))
                }
            }
        }

        return (calName, results)
    }

    // MARK: - RRULE Expander

    private func expandRRule(
        rrule: String,
        dtStart: Date,
        tzID: String?,
        windowStart: Date,
        windowEnd: Date
    ) -> [Date] {
        var parts: [String: String] = [:]
        for seg in rrule.split(separator: ";") {
            let kv = seg.split(separator: "=", maxSplits: 1)
            if kv.count == 2 {
                parts[String(kv[0]).uppercased()] = String(kv[1]).uppercased()
            }
        }
        guard let freq = parts["FREQ"] else { return [dtStart] }

        let interval = max(1, Int(parts["INTERVAL"] ?? "1") ?? 1)
        let countLimit = parts["COUNT"].flatMap(Int.init)
        let untilDate: Date? = parts["UNTIL"].flatMap { raw in
            parseICSDate(raw, tzID: tzID, isDateOnly: raw.count == 8).map { d in
                raw.count == 8 ? d.addingTimeInterval(86399) : d
            }
        }

        let effectiveEnd = untilDate.map { min($0, windowEnd) } ?? windowEnd
        if dtStart > effectiveEnd { return [] }

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = resolveTimeZone(tzID)
        let wkst = weekdayNumber(parts["WKST"] ?? "MO") ?? 2 // 1=Sun, 2=Mon...
        cal.firstWeekday = wkst

        let startComps = cal.dateComponents([.year, .month, .day, .hour, .minute, .second, .weekday], from: dtStart)
        let hour = startComps.hour ?? 0
        let minute = startComps.minute ?? 0
        let second = startComps.second ?? 0

        let byDaySpecs = (parts["BYDAY"] ?? "").split(separator: ",").compactMap { parseByDay(String($0)) }
        let byMonthDays = (parts["BYMONTHDAY"] ?? "").split(separator: ",").compactMap { Int($0) }
        let byMonths = (parts["BYMONTH"] ?? "").split(separator: ",").compactMap { Int($0) }

        var results: [Date] = []
        var emittedCount = 0
        let maxSafetySteps = 6000

        func accept(_ candidate: Date) -> Bool {
            if candidate < dtStart { return true }
            if let until = untilDate, candidate > until { return false }
            emittedCount += 1
            if let lim = countLimit, emittedCount > lim { return false }
            if candidate > windowEnd { return false }
            if candidate >= windowStart {
                results.append(candidate)
            }
            return true
        }

        switch freq {
        case "DAILY":
            var dayOffset = 0
            if countLimit == nil && dtStart < windowStart {
                let d0 = cal.startOfDay(for: dtStart)
                let dW = cal.startOfDay(for: windowStart)
                let diff = cal.dateComponents([.day], from: d0, to: dW).day ?? 0
                if diff > interval {
                    dayOffset = ((diff - 2) / interval) * interval
                }
            }
            for _ in 0..<maxSafetySteps {
                guard let dayDate = cal.date(byAdding: .day, value: dayOffset, to: cal.startOfDay(for: dtStart)) else { break }
                var dc = cal.dateComponents([.year, .month, .day], from: dayDate)
                dc.hour = hour; dc.minute = minute; dc.second = second
                guard let cand = cal.date(from: dc) else { break }
                if !byDaySpecs.isEmpty {
                    let wd = cal.component(.weekday, from: cand)
                    if !byDaySpecs.contains(where: { $0.weekday == wd }) {
                        dayOffset += interval
                        if cand > effectiveEnd { break }
                        continue
                    }
                }
                if !accept(cand) { break }
                dayOffset += interval
            }

        case "WEEKLY":
            // Anchor to the start of dtStart's week using WKST
            let startWeek = startOfWeek(for: dtStart, calendar: cal, wkst: wkst)
            let targetWeekdays: [Int] = byDaySpecs.isEmpty
                ? [startComps.weekday ?? 2]
                : Array(Set(byDaySpecs.map { $0.weekday })).sorted {
                    ((($0 - wkst) + 7) % 7) < ((($1 - wkst) + 7) % 7)
                }

            var weekOffset = 0
            if countLimit == nil && startWeek < windowStart {
                let diffDays = cal.dateComponents([.day], from: startWeek, to: cal.startOfDay(for: windowStart)).day ?? 0
                let diffWeeks = diffDays / 7
                if diffWeeks > interval {
                    weekOffset = ((diffWeeks - 2) / interval) * interval
                }
            }

            outerWeekly: for _ in 0..<maxSafetySteps {
                guard let weekBase = cal.date(byAdding: .day, value: weekOffset * 7, to: startWeek) else { break }
                if weekBase > effectiveEnd.addingTimeInterval(7 * 86400) { break }
                for wd in targetWeekdays {
                    let delta = ((wd - wkst) + 7) % 7
                    guard let dayDate = cal.date(byAdding: .day, value: delta, to: weekBase) else { continue }
                    var dc = cal.dateComponents([.year, .month, .day], from: dayDate)
                    dc.hour = hour; dc.minute = minute; dc.second = second
                    guard let cand = cal.date(from: dc) else { continue }
                    if !accept(cand) { break outerWeekly }
                }
                weekOffset += interval
            }

        case "MONTHLY":
            let baseYear = startComps.year ?? 2026
            let baseMonth = startComps.month ?? 1
            var monthOffset = 0
            if countLimit == nil && dtStart < windowStart {
                let wComps = cal.dateComponents([.year, .month], from: windowStart)
                let diffMonths = ((wComps.year ?? baseYear) - baseYear) * 12 + ((wComps.month ?? baseMonth) - baseMonth)
                if diffMonths > interval {
                    monthOffset = ((diffMonths - 2) / interval) * interval
                }
            }

            outerMonthly: for _ in 0..<maxSafetySteps {
                let totalM = (baseMonth - 1) + monthOffset
                let y = baseYear + (totalM / 12)
                let m = (totalM % 12) + 1
                guard let daysInMonth = daysInMonth(year: y, month: m, calendar: cal) else { break }

                var candidateDays: [Int] = []
                if !byDaySpecs.isEmpty {
                    for spec in byDaySpecs {
                        candidateDays.append(contentsOf: matchingDaysInMonth(year: y, month: m, daysInMonth: daysInMonth, spec: spec, calendar: cal))
                    }
                    candidateDays = Array(Set(candidateDays)).sorted()
                } else if !byMonthDays.isEmpty {
                    for md in byMonthDays {
                        let resolved = md > 0 ? md : (daysInMonth + 1 + md)
                        if resolved >= 1 && resolved <= daysInMonth {
                            candidateDays.append(resolved)
                        }
                    }
                    candidateDays = Array(Set(candidateDays)).sorted()
                } else {
                    let d = startComps.day ?? 1
                    if d <= daysInMonth { candidateDays = [d] }
                }

                for d in candidateDays {
                    var dc = DateComponents(year: y, month: m, day: d, hour: hour, minute: minute, second: second)
                    dc.timeZone = cal.timeZone
                    guard let cand = cal.date(from: dc) else { continue }
                    if !accept(cand) { break outerMonthly }
                }
                if let checkFirst = cal.date(from: DateComponents(year: y, month: m, day: 1)), checkFirst > effectiveEnd {
                    break
                }
                monthOffset += interval
            }

        case "YEARLY":
            let baseYear = startComps.year ?? 2026
            let targetMonths = byMonths.isEmpty ? [startComps.month ?? 1] : byMonths.sorted()
            var yearOffset = 0
            if countLimit == nil && dtStart < windowStart {
                let wYear = cal.component(.year, from: windowStart)
                let diffYears = wYear - baseYear
                if diffYears > interval {
                    yearOffset = ((diffYears - 1) / interval) * interval
                }
            }

            outerYearly: for _ in 0..<maxSafetySteps {
                let y = baseYear + yearOffset
                if y > cal.component(.year, from: effectiveEnd) + 1 { break }
                for m in targetMonths {
                    guard let dim = daysInMonth(year: y, month: m, calendar: cal) else { continue }
                    var candidateDays: [Int] = []
                    if !byDaySpecs.isEmpty {
                        for spec in byDaySpecs {
                            candidateDays.append(contentsOf: matchingDaysInMonth(year: y, month: m, daysInMonth: dim, spec: spec, calendar: cal))
                        }
                        candidateDays = Array(Set(candidateDays)).sorted()
                    } else if !byMonthDays.isEmpty {
                        for md in byMonthDays {
                            let resolved = md > 0 ? md : (dim + 1 + md)
                            if resolved >= 1 && resolved <= dim { candidateDays.append(resolved) }
                        }
                        candidateDays = Array(Set(candidateDays)).sorted()
                    } else {
                        let d = startComps.day ?? 1
                        if d <= dim { candidateDays = [d] }
                    }
                    for d in candidateDays {
                        var dc = DateComponents(year: y, month: m, day: d, hour: hour, minute: minute, second: second)
                        dc.timeZone = cal.timeZone
                        guard let cand = cal.date(from: dc) else { continue }
                        if !accept(cand) { break outerYearly }
                    }
                }
                yearOffset += interval
            }

        default:
            return [dtStart]
        }

        return results
    }

    // MARK: - Date / Timezone Helpers

    private struct ByDaySpec {
        let ordinal: Int? // e.g. 2 for 2SU, -1 for -1FR, nil for every occurrence
        let weekday: Int  // 1=Sun .. 7=Sat
    }

    private func parseByDay(_ token: String) -> ByDaySpec? {
        guard token.count >= 2 else { return nil }
        let suffix = String(token.suffix(2))
        guard let wd = weekdayNumber(suffix) else { return nil }
        let prefix = String(token.dropLast(2))
        let ord = prefix.isEmpty ? nil : Int(prefix)
        return ByDaySpec(ordinal: ord, weekday: wd)
    }

    private func weekdayNumber(_ code: String) -> Int? {
        switch code.uppercased() {
        case "SU": return 1
        case "MO": return 2
        case "TU": return 3
        case "WE": return 4
        case "TH": return 5
        case "FR": return 6
        case "SA": return 7
        default: return nil
        }
    }

    private func startOfWeek(for date: Date, calendar: Calendar, wkst: Int) -> Date {
        let dayStart = calendar.startOfDay(for: date)
        let wd = calendar.component(.weekday, from: dayStart)
        let back = ((wd - wkst) + 7) % 7
        return calendar.date(byAdding: .day, value: -back, to: dayStart) ?? dayStart
    }

    private func daysInMonth(year: Int, month: Int, calendar: Calendar) -> Int? {
        guard let d = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
              let range = calendar.range(of: .day, in: .month, for: d) else { return nil }
        return range.count
    }

    private func matchingDaysInMonth(year: Int, month: Int, daysInMonth: Int, spec: ByDaySpec, calendar: Calendar) -> [Int] {
        var matches: [Int] = []
        for day in 1...daysInMonth {
            if let d = calendar.date(from: DateComponents(year: year, month: month, day: day)),
               calendar.component(.weekday, from: d) == spec.weekday {
                matches.append(day)
            }
        }
        guard let ord = spec.ordinal else { return matches }
        if ord > 0 && ord <= matches.count {
            return [matches[ord - 1]]
        } else if ord < 0 && abs(ord) <= matches.count {
            return [matches[matches.count + ord]]
        }
        return []
    }

    private func friendlyTZAbbreviation(for tz: TimeZone, at date: Date) -> String {
        let id = tz.identifier
        let dst = tz.isDaylightSavingTime(for: date)
        // Friendly standard abbreviations for zones where macOS returns "GMT+9" etc.
        let overrides: [String: (std: String, dst: String)] = [
            "Asia/London": ("JST", "JST"),
            "Asia/Seoul": ("KST", "KST"),
            "Asia/Manila": ("PHT", "PHT"),
            "Asia/Shanghai": ("CST", "CST"),
            "Asia/Hong_Kong": ("HKT", "HKT"),
            "Asia/Taipei": ("CST", "CST"),
            "Asia/Singapore": ("SGT", "SGT"),
            "Asia/Bangkok": ("ICT", "ICT"),
            "Asia/Kolkata": ("IST", "IST"),
            "Asia/Dubai": ("GST", "GST"),
            "America/Vancouver": ("PST", "PDT"),
            "America/Mexico_City": ("CST", "CDT"),
            "America/Argentina/San_Juan": ("ART", "ART"),
            "America/Argentina/Buenos_Aires": ("ART", "ART"),
            "America/Sao_Paulo": ("BRT", "BRT"),
            "Australia/Sydney": ("AEST", "AEDT"),
            "Australia/Melbourne": ("AEST", "AEDT"),
            "Pacific/Auckland": ("NZST", "NZDT"),
            "Europe/London": ("GMT", "BST"),
            "Europe/Paris": ("CET", "CEST"),
            "Europe/Berlin": ("CET", "CEST"),
            "Europe/Zurich": ("CET", "CEST"),
            "Europe/Rome": ("CET", "CEST"),
            "Europe/Madrid": ("CET", "CEST"),
            "Europe/Amsterdam": ("CET", "CEST"),
        ]
        if let mapped = overrides[id] {
            return dst ? mapped.dst : mapped.std
        }
        if let abbr = tz.abbreviation(for: date), !abbr.isEmpty {
            return abbr
        }
        return "LOCAL"
    }

    private func resolveTimeZone(_ tzID: String?) -> TimeZone {
        guard let raw = tzID?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return TimeZone.autoupdatingCurrent
        }
        if let tz = TimeZone(identifier: raw) { return tz }
        // Common Windows TZID mappings
        let winMap: [String: String] = [
            "Eastern Standard Time": "America/Toronto",
            "Central Standard Time": "America/Chicago",
            "Mountain Standard Time": "America/Denver",
            "Pacific Standard Time": "America/Los_Angeles",
            "UTC": "UTC",
            "GMT Standard Time": "Europe/London",
        ]
        if let mapped = winMap[raw], let tz = TimeZone(identifier: mapped) {
            return tz
        }
        return TimeZone.autoupdatingCurrent
    }

    private func parseICSDate(_ raw: String, tzID: String?, isDateOnly: Bool) -> Date? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var cal = Calendar(identifier: .gregorian)
        if isDateOnly || s.count == 8 {
            cal.timeZone = TimeZone.autoupdatingCurrent
            guard s.count >= 8,
                  let y = Int(s.prefix(4)),
                  let m = Int(s.dropFirst(4).prefix(2)),
                  let d = Int(s.dropFirst(6).prefix(2)) else { return nil }
            return cal.date(from: DateComponents(year: y, month: m, day: d, hour: 0, minute: 0, second: 0))
        }

        let isUTC = s.hasSuffix("Z")
        let clean = isUTC ? String(s.dropLast()) : s
        guard clean.count >= 15, clean[clean.index(clean.startIndex, offsetBy: 8)] == "T" else { return nil }

        let y = Int(clean.prefix(4))
        let m = Int(clean.dropFirst(4).prefix(2))
        let d = Int(clean.dropFirst(6).prefix(2))
        let hh = Int(clean.dropFirst(9).prefix(2))
        let mm = Int(clean.dropFirst(11).prefix(2))
        let ss = Int(clean.dropFirst(13).prefix(2))
        guard let y = y, let m = m, let d = d, let hh = hh, let mm = mm, let ss = ss else { return nil }

        cal.timeZone = isUTC ? TimeZone(secondsFromGMT: 0)! : resolveTimeZone(tzID)
        return cal.date(from: DateComponents(year: y, month: m, day: d, hour: hh, minute: mm, second: ss))
    }

    private func parseDuration(_ raw: String) -> TimeInterval? {
        // Basic RFC 5545 duration: [+-]P[nW][nD][T[nH][nM][nS]]
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard s.contains("P") else { return nil }
        var total: TimeInterval = 0
        var numBuf = ""
        var inTime = false
        for ch in s {
            if ch == "T" { inTime = true; continue }
            if ch.isNumber {
                numBuf.append(ch)
            } else if let n = Double(numBuf) {
                numBuf = ""
                switch ch {
                case "W": total += n * 7 * 86400
                case "D": total += n * 86400
                case "H": total += n * 3600
                case "M": total += inTime ? n * 60 : 0
                case "S": total += n
                default: break
                }
            }
        }
        return total > 0 ? total : nil
    }

    private func dayKey(for date: Date, tzID: String?) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = resolveTimeZone(tzID)
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private func unescapeICS(_ s: String, preserveNewlines: Bool = false) -> String {
        var out = ""
        var escaped = false
        for ch in s {
            if escaped {
                switch ch {
                case "n", "N": out.append(preserveNewlines ? "\n" : " ")
                case ",": out.append(",")
                case ";": out.append(";")
                case "\\": out.append("\\")
                default: out.append(ch)
                }
                escaped = false
            } else if ch == "\\" {
                escaped = true
            } else {
                out.append(ch)
            }
        }
        return out
    }
}
