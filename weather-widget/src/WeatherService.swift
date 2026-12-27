import Foundation

struct WeatherSlot: Codable {
    let tempC: Double
    let icon: String       // sun, partly, cloud, fog, rain, snow, storm, moon
    let condition: String
    let precipProb: Int
}

struct WeatherDayForecast: Codable {
    let dateISO: String
    let dayLabel: String   // TODAY, SUN, MON...
    let dateShort: String  // Dec 26
    let highC: Double
    let lowC: Double
    let precipMax: Int
    let morning: WeatherSlot
    let afternoon: WeatherSlot
    let evening: WeatherSlot
}

struct WeatherSnapshot: Codable {
    let location: WeatherLocation
    let useFahrenheit: Bool
    let currentTempC: Double
    let feelsLikeC: Double
    let highTodayC: Double
    let lowTodayC: Double
    let condition: String
    let icon: String
    let humidity: Int
    let windKmh: Double
    let uvIndex: Double
    let uvIndexMax: Double
    let precipProbNow: Int
    let sunrise: String
    let sunset: String
    let days: [WeatherDayForecast]
    let timestamp: String
    let error: String?
}

struct GeocodingResult: Codable {
    let name: String
    let admin1: String
    let country: String
    let countryCode: String
    let latitude: Double
    let longitude: Double
    let timezone: String
}

final class WeatherService {
    private let session: URLSession

    init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 15
        cfg.httpAdditionalHeaders = ["User-Agent": "AntigravityWeatherWidget/1.0"]
        self.session = URLSession(configuration: cfg)
    }

    static func mapWMO(_ code: Int, isNight: Bool = false) -> (icon: String, label: String) {
        switch code {
        case 0:
            return (isNight ? "moon" : "sun", isNight ? "CLEAR NIGHT" : "CLEAR SKY")
        case 1:
            return (isNight ? "moon" : "sun", "MAINLY CLEAR")
        case 2:
            return (isNight ? "partly-night" : "partly", "PARTLY CLOUDY")
        case 3:
            return ("cloud", "OVERCAST")
        case 45, 48:
            return ("fog", "FOG")
        case 51, 53, 55, 56, 57:
            return ("rain", "DRIZZLE")
        case 61, 63, 65, 66, 67, 80, 81, 82:
            return ("rain", code >= 65 || code >= 81 ? "HEAVY RAIN" : "RAIN")
        case 71, 73, 75, 77, 85, 86:
            return ("snow", code == 75 || code == 86 ? "HEAVY SNOW" : "SNOW")
        case 95, 96, 99:
            return ("storm", "THUNDERSTORM")
        default:
            return ("cloud", "CLOUDY")
        }
    }

    func searchLocations(query: String, completion: @escaping ([GeocodingResult]) -> Void) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2,
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://geocoding-api.open-meteo.com/v1/search?name=\(encoded)&count=6&language=en&format=json") else {
            DispatchQueue.main.async { completion([]) }
            return
        }

        session.dataTask(with: url) { data, _, err in
            guard err == nil, let data = data,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let items = root["results"] as? [[String: Any]] else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            var out: [GeocodingResult] = []
            for item in items {
                guard let name = item["name"] as? String,
                      let lat = item["latitude"] as? Double,
                      let lon = item["longitude"] as? Double else { continue }
                let admin1 = (item["admin1"] as? String) ?? ""
                let country = (item["country"] as? String) ?? ""
                let cc = (item["country_code"] as? String) ?? ""
                let tz = (item["timezone"] as? String) ?? "auto"
                out.append(GeocodingResult(
                    name: name,
                    admin1: admin1,
                    country: country,
                    countryCode: cc,
                    latitude: lat,
                    longitude: lon,
                    timezone: tz
                ))
            }
            DispatchQueue.main.async { completion(out) }
        }.resume()
    }

    func fetchWeather(for location: WeatherLocation, useFahrenheit: Bool, completion: @escaping (WeatherSnapshot) -> Void) {
        let lat = String(format: "%.5f", location.latitude)
        let lon = String(format: "%.5f", location.longitude)
        let urlStr = "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&timezone=auto&forecast_days=7"
            + "&current=temperature_2m,relative_humidity_2m,apparent_temperature,precipitation,weather_code,wind_speed_10m,uv_index,is_day"
            + "&hourly=temperature_2m,weather_code,precipitation_probability"
            + "&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,uv_index_max,sunrise,sunset"

        guard let url = URL(string: urlStr) else {
            DispatchQueue.main.async {
                completion(self.errorSnapshot(location: location, useFahrenheit: useFahrenheit, message: "INVALID FORECAST URL"))
            }
            return
        }

        session.dataTask(with: url) { data, _, err in
            let nowFmt = DateFormatter()
            nowFmt.dateFormat = "HH:mm:ss"
            let ts = nowFmt.string(from: Date())

            guard err == nil, let data = data,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let current = root["current"] as? [String: Any],
                  let hourly = root["hourly"] as? [String: Any],
                  let daily = root["daily"] as? [String: Any] else {
                DispatchQueue.main.async {
                    completion(self.errorSnapshot(location: location, useFahrenheit: useFahrenheit, message: "NETWORK / TELEMETRY OFFLINE"))
                }
                return
            }

            let curTemp = (current["temperature_2m"] as? Double) ?? 0
            let feels = (current["apparent_temperature"] as? Double) ?? curTemp
            let humid = Int(round((current["relative_humidity_2m"] as? Double) ?? 0))
            let wind = (current["wind_speed_10m"] as? Double) ?? 0
            let uv = (current["uv_index"] as? Double) ?? 0
            let curCode = (current["weather_code"] as? Int) ?? 0
            let isDay = ((current["is_day"] as? Int) ?? 1) == 1
            let mappedCur = Self.mapWMO(curCode, isNight: !isDay)

            let hTimes = (hourly["time"] as? [String]) ?? []
            let hTemps = (hourly["temperature_2m"] as? [Double]) ?? []
            let hCodes = (hourly["weather_code"] as? [Int]) ?? []
            let hProbs = (hourly["precipitation_probability"] as? [Int]) ?? []

            var hourlyIndex: [String: (Double, Int, Int)] = [:]
            for i in 0..<min(hTimes.count, min(hTemps.count, hCodes.count)) {
                let p = i < hProbs.count ? hProbs[i] : 0
                hourlyIndex[hTimes[i]] = (hTemps[i], hCodes[i], p)
            }

            let dTimes = (daily["time"] as? [String]) ?? []
            let dMax = (daily["temperature_2m_max"] as? [Double]) ?? []
            let dMin = (daily["temperature_2m_min"] as? [Double]) ?? []
            let dCodes = (daily["weather_code"] as? [Int]) ?? []
            let dProbs = (daily["precipitation_probability_max"] as? [Int]) ?? []
            let dUVMax = (daily["uv_index_max"] as? [Double]) ?? []
            let dSunrise = (daily["sunrise"] as? [String]) ?? []
            let dSunset = (daily["sunset"] as? [String]) ?? []

            let inDateFmt = DateFormatter()
            inDateFmt.dateFormat = "yyyy-MM-dd"
            inDateFmt.locale = Locale(identifier: "en_US_POSIX")
            let wdFmt = DateFormatter()
            wdFmt.dateFormat = "EEE"
            wdFmt.locale = Locale(identifier: "en_US_POSIX")
            let shortFmt = DateFormatter()
            shortFmt.dateFormat = "MMM d"
            shortFmt.locale = Locale(identifier: "en_US_POSIX")

            func makeSlot(dateStr: String, hour: String, isEvening: Bool, fallbackTemp: Double, fallbackCode: Int, fallbackProb: Int) -> WeatherSlot {
                let key = "\(dateStr)T\(hour)"
                if let entry = hourlyIndex[key] {
                    let m = Self.mapWMO(entry.1, isNight: isEvening)
                    return WeatherSlot(tempC: entry.0, icon: m.icon, condition: m.label, precipProb: entry.2)
                }
                let m = Self.mapWMO(fallbackCode, isNight: isEvening)
                return WeatherSlot(tempC: fallbackTemp, icon: m.icon, condition: m.label, precipProb: fallbackProb)
            }

            var days: [WeatherDayForecast] = []
            let count = min(7, min(dTimes.count, min(dMax.count, dMin.count)))
            for i in 0..<count {
                let dateStr = dTimes[i]
                let hi = dMax[i]
                let lo = dMin[i]
                let code = i < dCodes.count ? dCodes[i] : 3
                let prob = i < dProbs.count ? dProbs[i] : 0
                let parsedDate = inDateFmt.date(from: dateStr)
                let dayLabel = (i == 0) ? "TODAY" : (parsedDate.map { wdFmt.string(from: $0).uppercased() } ?? "DAY")
                let dateShort = parsedDate.map { shortFmt.string(from: $0) } ?? dateStr

                let mid = (hi + lo) / 2.0
                let morning = makeSlot(dateStr: dateStr, hour: "09:00", isEvening: false, fallbackTemp: (lo + mid) / 2.0, fallbackCode: code, fallbackProb: prob)
                let afternoon = makeSlot(dateStr: dateStr, hour: "15:00", isEvening: false, fallbackTemp: hi, fallbackCode: code, fallbackProb: prob)
                let evening = makeSlot(dateStr: dateStr, hour: "21:00", isEvening: true, fallbackTemp: mid, fallbackCode: code, fallbackProb: prob)

                days.append(WeatherDayForecast(
                    dateISO: dateStr,
                    dayLabel: dayLabel,
                    dateShort: dateShort,
                    highC: hi,
                    lowC: lo,
                    precipMax: prob,
                    morning: morning,
                    afternoon: afternoon,
                    evening: evening
                ))
            }

            let sr = dSunrise.first.flatMap { $0.split(separator: "T").last.map(String.init) } ?? "--:--"
            let ss = dSunset.first.flatMap { $0.split(separator: "T").last.map(String.init) } ?? "--:--"
            let todayHi = dMax.first ?? curTemp
            let todayLo = dMin.first ?? curTemp
            let todayProb = dProbs.first ?? 0
            let todayUVMax = dUVMax.first ?? uv

            let snap = WeatherSnapshot(
                location: location,
                useFahrenheit: useFahrenheit,
                currentTempC: curTemp,
                feelsLikeC: feels,
                highTodayC: todayHi,
                lowTodayC: todayLo,
                condition: mappedCur.label,
                icon: mappedCur.icon,
                humidity: humid,
                windKmh: wind,
                uvIndex: uv,
                uvIndexMax: todayUVMax,
                precipProbNow: todayProb,
                sunrise: sr,
                sunset: ss,
                days: days,
                timestamp: ts,
                error: nil
            )
            DispatchQueue.main.async { completion(snap) }
        }.resume()
    }

    private func errorSnapshot(location: WeatherLocation, useFahrenheit: Bool, message: String) -> WeatherSnapshot {
        let nowFmt = DateFormatter()
        nowFmt.dateFormat = "HH:mm:ss"
        return WeatherSnapshot(
            location: location,
            useFahrenheit: useFahrenheit,
            currentTempC: 0,
            feelsLikeC: 0,
            highTodayC: 0,
            lowTodayC: 0,
            condition: message,
            icon: "cloud",
            humidity: 0,
            windKmh: 0,
            uvIndex: 0,
            uvIndexMax: 0,
            precipProbNow: 0,
            sunrise: "--:--",
            sunset: "--:--",
            days: [],
            timestamp: nowFmt.string(from: Date()),
            error: message
        )
    }
}
