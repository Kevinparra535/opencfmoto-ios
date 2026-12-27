// SPDX-License-Identifier: AGPL-3.0-or-later
// «Ruta viva» (docs/spec/deck.md §«Ruta viva»): the altitude profile and the weather along the route, fetched ONCE
// when the trip starts (with the trip pack) and read offline for the rest of the ride.
//
// - Elevation: up to 100 points along the route, one Open-Meteo elevation request (Copernicus DEM GLO-90). The trip
//   then asks for the points in between (≤ 297, three requests, spaced out: Open-Meteo counts each point), so the
//   long climbs and descents are where they are (RoadAhead). Until all of them are in, the coarse profile stays.
// - Weather: one point every ~10 km (≤ 40), one Open-Meteo forecast request with the hourly temperature, rain and
//   weather code for two days. Each point is read at the hour the rider is expected there.
// - Coordinates are rounded to 3 decimals (~110 m) before they leave the phone; nothing here is logged with
//   positions. Weather data by Open-Meteo.com (CC BY 4.0): the deck and About credit it.
//
// Pure maths and parsing here; RouteSkyClient does the two requests through the app's HTTP client.

import Foundation

/// One point of the altitude profile.
public struct RouteSkyElevation: Sendable, Equatable, Codable {
    /// Router metres from the start.
    public var alongM: Double
    public var elevationM: Double
    public init(alongM: Double, elevationM: Double) { self.alongM = alongM; self.elevationM = elevationM }
}

/// One forecast hour at one point.
public struct RouteSkyHour: Sendable, Equatable, Codable {
    /// Seconds since 1970 (UTC), the start of the hour.
    public var time: TimeInterval
    public var tempC: Double
    /// Rain in that hour, mm.
    public var precipMm: Double
    /// WMO weather code (0 clear … 99 thunderstorm with hail).
    public var code: Int
    public init(time: TimeInterval, tempC: Double, precipMm: Double, code: Int) {
        self.time = time; self.tempC = tempC; self.precipMm = precipMm; self.code = code
    }
}

/// The forecast at one point of the route.
public struct RouteSkyPoint: Sendable, Equatable, Codable {
    public var alongM: Double
    public var hours: [RouteSkyHour]
    public init(alongM: Double, hours: [RouteSkyHour]) { self.alongM = alongM; self.hours = hours }

    /// The hour closest to `time` (nil: no hours, or the closest is more than 3 h away).
    public func hour(at time: TimeInterval) -> RouteSkyHour? {
        guard let best = hours.min(by: { abs($0.time + 1800 - time) < abs($1.time + 1800 - time) }) else { return nil }
        return abs(best.time + 1800 - time) <= 3 * 3600 ? best : nil
    }
}

/// What was fetched for one route (kept in the trip pack).
public struct RouteSky: Sendable, Equatable, Codable {
    public var elevation: [RouteSkyElevation]
    public var weather: [RouteSkyPoint]
    /// When the forecast was fetched (seconds since 1970).
    public var fetchedAt: TimeInterval
    /// `isFine` (missing in a file from build 18).
    var fine: Bool?

    public init(elevation: [RouteSkyElevation] = [], weather: [RouteSkyPoint] = [], fetchedAt: TimeInterval = 0, isFine: Bool = false) {
        self.elevation = elevation; self.weather = weather; self.fetchedAt = fetchedAt
        fine = isFine ? true : nil
    }

    /// The profile with the points between the coarse ones.
    public mutating func refine(with more: [RouteSkyElevation]) {
        elevation = (elevation + more).sorted { $0.alongM < $1.alongM }
        fine = true
    }

    public var hasElevation: Bool { elevation.count >= 2 }
    /// The points between the coarse ones were asked for (a road the server knows badly may stay with fewer).
    public var isFine: Bool { fine ?? false }
    public var hasWeather: Bool { weather.contains { !$0.hours.isEmpty } }
}

// MARK: - Sampling

public struct RouteSkySample: Sendable, Equatable {
    public var alongM: Double
    public var lat: Double
    public var lon: Double
    public init(alongM: Double, lat: Double, lon: Double) { self.alongM = alongM; self.lat = lat; self.lon = lon }
}

public enum RouteSkyPlanner {
    /// Open-Meteo takes up to 100 coordinates per elevation request.
    public static let maxElevationPoints = 100
    public static let maxWeatherPoints = 40
    public static let weatherSpacingM = 10_000.0

    /// Evenly spaced points along the route, both ends included, at least `minSpacingM` apart.
    public static func samples(_ route: RefuelRoute, maxPoints: Int, minSpacingM: Double) -> [RouteSkySample] {
        let length = route.lengthM
        guard route.points.count >= 2, length.isFinite, length > 0, maxPoints >= 2 else {
            if let p = route.points.first, GeoMath.isValidCoordinate(lat: p.lat, lon: p.lon) {
                return [RouteSkySample(alongM: 0, lat: p.lat, lon: p.lon)]
            }
            return []
        }
        let n = max(2, min(maxPoints, Int((length / max(minSpacingM, 1)).rounded(.up)) + 1))
        return (0 ..< n).compactMap { i in
            let m = length * Double(i) / Double(n - 1)
            let p = RefuelPlanner.point(route, at: m)
            guard GeoMath.isValidCoordinate(lat: p.lat, lon: p.lon) else { return nil }
            return RouteSkySample(alongM: m, lat: p.lat, lon: p.lon)
        }
    }

    public static func elevationSamples(_ route: RefuelRoute) -> [RouteSkySample] {
        samples(route, maxPoints: maxElevationPoints, minSpacingM: 500)
    }

    /// A finer profile has a point at least every this many metres…
    public static let fineSpacingM = 300.0
    /// … with at most this many points for each coarse one.
    public static let maxFineFactor = 4

    /// The points between the coarse ones, in requests of at most `maxElevationPoints`; empty when `coarse` is
    /// already as fine as it gets.
    public static func fineElevationSamples(_ route: RefuelRoute, coarse: [RouteSkyElevation]) -> [[RouteSkySample]] {
        let factor = fineFactor(lengthM: route.lengthM, points: coarse.count)
        guard factor > 1 else { return [] }
        var between: [RouteSkySample] = []
        for (a, b) in zip(coarse, coarse.dropFirst()) {
            for k in 1 ..< factor {
                let m = a.alongM + (b.alongM - a.alongM) * Double(k) / Double(factor)
                let p = RefuelPlanner.point(route, at: m)
                guard GeoMath.isValidCoordinate(lat: p.lat, lon: p.lon) else { continue }
                between.append(RouteSkySample(alongM: m, lat: p.lat, lon: p.lon))
            }
        }
        return stride(from: 0, to: between.count, by: maxElevationPoints).map {
            Array(between[$0 ..< min($0 + maxElevationPoints, between.count)])
        }
    }

    /// How many parts each stretch between two coarse points is cut in (1: fine enough, or already refined).
    static func fineFactor(lengthM: Double, points: Int) -> Int {
        guard points >= 2, points <= maxElevationPoints, lengthM.isFinite, lengthM > 0 else { return 1 }
        return min(maxFineFactor, max(1, Int((lengthM / Double(points - 1) / fineSpacingM).rounded(.down))))
    }

    public static func weatherSamples(_ route: RefuelRoute) -> [RouteSkySample] {
        samples(route, maxPoints: maxWeatherPoints, minSpacingM: weatherSpacingM)
    }
}

// MARK: - Open-Meteo

public enum RouteSkyError: Error, Equatable {
    case badPayload(String)
}

public struct RouteSkyClient: Sendable {
    public static let elevationEndpoint = "https://api.open-meteo.com/v1/elevation"
    public static let forecastEndpoint = "https://api.open-meteo.com/v1/forecast"
    public static let attribution = "Weather data by Open-Meteo.com"
    /// Farther ahead a forecast says little about one hour on one road.
    public static let maxForecastDays = 7

    public let http: HTTPClient
    public init(http: HTTPClient) { self.http = http }

    /// ~110 m: enough for a valley's forecast, not an exact track.
    static func coordinate(_ v: Double) -> String {
        NavNumberFormat.javaString(PlaceSearch.roundedCoordinate(v, decimals: 3))
    }

    public static func elevationURL(_ samples: [RouteSkySample]) -> URL? {
        guard !samples.isEmpty, samples.count <= RouteSkyPlanner.maxElevationPoints else { return nil }
        let lat = samples.map { coordinate($0.lat) }.joined(separator: ",")
        let lon = samples.map { coordinate($0.lon) }.joined(separator: ",")
        return URL(string: "\(elevationEndpoint)?latitude=\(lat)&longitude=\(lon)")
    }

    /// `days`: how many, today included (a plan for next Sunday needs more than a trip that leaves now).
    public static func forecastURL(_ samples: [RouteSkySample], days: Int = 2) -> URL? {
        guard !samples.isEmpty, samples.count <= RouteSkyPlanner.maxWeatherPoints else { return nil }
        let lat = samples.map { coordinate($0.lat) }.joined(separator: ",")
        let lon = samples.map { coordinate($0.lon) }.joined(separator: ",")
        return URL(string: "\(forecastEndpoint)?latitude=\(lat)&longitude=\(lon)"
            + "&hourly=temperature_2m,precipitation,weather_code&timeformat=unixtime&forecast_days=\(min(max(days, 1), maxForecastDays))&timezone=GMT")
    }

    /// `{"elevation":[2600.0, …]}` → one value per sample (NaN or a count mismatch is an error).
    public static func parseElevation(_ data: Data, samples: [RouteSkySample]) throws -> [RouteSkyElevation] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let values = obj["elevation"] as? [Any] else { throw RouteSkyError.badPayload("elevation") }
        guard values.count == samples.count else { throw RouteSkyError.badPayload("elevation count") }
        var out: [RouteSkyElevation] = []
        for (s, v) in zip(samples, values) {
            guard let e = (v as? NSNumber)?.doubleValue, e.isFinite, (-500 ... 9_000).contains(e) else { continue }
            out.append(RouteSkyElevation(alongM: s.alongM, elevationM: e))
        }
        guard out.count >= 2 || samples.count < 2 else { throw RouteSkyError.badPayload("elevation values") }
        return out
    }

    /// One object (one point) or an array of objects (several), each with `hourly.time` and the hourly series.
    public static func parseForecast(_ data: Data, samples: [RouteSkySample]) throws -> [RouteSkyPoint] {
        guard let json = try? JSONSerialization.jsonObject(with: data) else { throw RouteSkyError.badPayload("forecast") }
        let list: [[String: Any]]
        if let one = json as? [String: Any] { list = [one] } else if let many = json as? [[String: Any]] { list = many } else {
            throw RouteSkyError.badPayload("forecast shape")
        }
        guard list.count == samples.count else { throw RouteSkyError.badPayload("forecast count") }
        return zip(samples, list).map { sample, obj in
            RouteSkyPoint(alongM: sample.alongM, hours: hours(obj["hourly"] as? [String: Any]))
        }
    }

    static func hours(_ hourly: [String: Any]?) -> [RouteSkyHour] {
        guard let hourly, let times = hourly["time"] as? [Any] else { return [] }
        let temps = hourly["temperature_2m"] as? [Any] ?? []
        let rain = hourly["precipitation"] as? [Any] ?? []
        let codes = hourly["weather_code"] as? [Any] ?? []
        func num(_ a: [Any], _ i: Int) -> Double? {
            guard i < a.count, let v = (a[i] as? NSNumber)?.doubleValue, v.isFinite else { return nil }
            return v
        }
        var out: [RouteSkyHour] = []
        for i in times.indices {
            guard let t = num(times, i), let temp = num(temps, i), (-60 ... 60).contains(temp) else { continue }
            let mm = max(0, min(num(rain, i) ?? 0, 200))
            let code = Int(num(codes, i) ?? 0)
            out.append(RouteSkyHour(time: t, tempC: temp, precipMm: mm, code: (0 ... 99).contains(code) ? code : 0))
        }
        return out
    }

    public func elevation(_ samples: [RouteSkySample]) async throws -> [RouteSkyElevation] {
        guard let url = Self.elevationURL(samples) else { return [] }
        let data = try await http.get(url, headers: ["User-Agent": AppHTTPIdentity.userAgent], timeout: 20)
        return try Self.parseElevation(data, samples: samples)
    }

    public func forecast(_ samples: [RouteSkySample], days: Int = 2) async throws -> [RouteSkyPoint] {
        guard let url = Self.forecastURL(samples, days: days) else { return [] }
        let data = try await http.get(url, headers: ["User-Agent": AppHTTPIdentity.userAgent], timeout: 20)
        return try Self.parseForecast(data, samples: samples)
    }
}

// MARK: - Reading it while riding

/// The rain the rider meets ahead.
public struct RouteSkyRain: Sendable, Equatable {
    public enum Intensity: String, Sendable, Equatable { case light, moderate, heavy }
    public var startM: Double
    public var endM: Double
    /// Metres from the rider to the start (0 = raining here).
    public var inM: Double
    /// Expected time at the start / at the end (seconds since 1970).
    public var startTime: TimeInterval
    public var endTime: TimeInterval
    public var intensity: Intensity
    public var durationSec: Double { max(0, endTime - startTime) }
}

/// One notable point ahead (the coldest, the warmest, the highest).
public struct RouteSkySpot: Sendable, Equatable {
    public var alongM: Double
    public var inM: Double
    public var time: TimeInterval
    public var tempC: Double?
    public var elevationM: Double?
}

/// What the deck and the dash show about the road ahead.
public struct RouteSkyInsights: Sendable, Equatable {
    public var routeLengthM: Double
    public var doneM: Double
    /// Altitude here: the GPS one when known, else the profile's.
    public var altitudeM: Double?
    public var tempNowC: Double?
    public var codeNow: Int?
    public var rainingNow: Bool
    public var rain: RouteSkyRain?
    public var coldest: RouteSkySpot?
    public var warmest: RouteSkySpot?
    public var highest: RouteSkySpot?
    /// The profile for drawing: elevation samples with the temperature expected when the rider passes there.
    public var profile: [RouteSkyProfilePoint]
    public var hasWeather: Bool
    /// When this was read (Unix seconds) and the pace it assumes ahead (m/s): `time(atAlongM:)`.
    public var now: TimeInterval = 0
    public var speedMps: Double = 0
    /// Where the rider stays a while on the way.
    public var stays: [RouteSkyStay] = []

    /// When the rider gets to `m` (router metres) at the pace ahead; `now` for a point already behind.
    public func time(atAlongM m: Double) -> TimeInterval {
        now + max(0, m - doneM) / max(speedMps, 0.5) + stays.stoodSec(before: m)
    }

    /// Worth a card on the dash: noticeably colder ahead (≥ 4 °C below now, or ≤ 8 °C).
    public var coldAhead: RouteSkySpot? {
        guard let c = coldest, let t = c.tempC else { return nil }
        if let now = tempNowC { return t <= now - 4 || t <= 8 ? c : nil }
        return t <= 8 ? c : nil
    }

    /// Climbing noticeably: the highest point ahead is ≥ 150 m above here.
    public var climbsTo: RouteSkySpot? {
        guard let h = highest, let e = h.elevationM, let a = altitudeM ?? profile.first(where: { $0.alongM >= doneM })?.elevationM
        else { return nil }
        return e >= a + 150 ? h : nil
    }
}

public struct RouteSkyProfilePoint: Sendable, Equatable {
    public var alongM: Double
    public var elevationM: Double
    public var tempC: Double?
    public var wet: Bool
}

/// The rider stands still for `sec` at `alongM` (router metres).
public struct RouteSkyStay: Sendable, Equatable {
    public var alongM: Double
    public var sec: TimeInterval
    public init(alongM: Double, sec: TimeInterval) { self.alongM = alongM; self.sec = sec }
}

extension [RouteSkyStay] {
    func stoodSec(before m: Double) -> TimeInterval { reduce(0) { $1.alongM < m - 1 ? $0 + $1.sec : $0 } }
}

public enum RouteSkyReader {
    /// Rain from 0.3 mm/h, or a rain / shower / thunder code.
    public static func isWet(_ h: RouteSkyHour) -> Bool {
        h.precipMm >= 0.3 || (51 ... 67).contains(h.code) || (80 ... 82).contains(h.code) || (95 ... 99).contains(h.code)
    }

    static func intensity(_ mm: Double) -> RouteSkyRain.Intensity {
        mm >= 7.6 ? .heavy : mm >= 2.5 ? .moderate : .light
    }

    /// - Parameters:
    ///   - doneM: router metres done (RefuelRoute.routeMetres).
    ///   - remainSec: the navigation's ETA (nil: the route's own speed).
    ///   - gpsAltitudeM: the phone's altitude, preferred over the profile's.
    ///   - stays: the stops ahead where the rider stays a while: everything after them is met later.
    public static func read(_ sky: RouteSky, lengthM: Double, durationSec: Double, doneM rawDone: Double, now: TimeInterval,
                            remainSec: Double?, gpsAltitudeM: Double? = nil, stays: [RouteSkyStay] = []) -> RouteSkyInsights {
        let length = lengthM.isFinite && lengthM > 0 ? lengthM : (sky.elevation.last?.alongM ?? 0)
        let doneM = max(0, min(rawDone.isFinite ? rawDone : 0, length))
        let remainM = max(length - doneM, 1)
        let speed: Double = {
            if let r = remainSec, r.isFinite, r > 0 { return remainM / r }
            if durationSec.isFinite, durationSec > 0, length > 0 { return length / durationSec }
            return 60_000.0 / 3600 // 60 km/h
        }()
        func time(at m: Double) -> TimeInterval { now + max(0, m - doneM) / max(speed, 0.5) + stays.stoodSec(before: m) }

        // Weather at each point, read at the hour the rider gets there.
        let read: [(m: Double, hour: RouteSkyHour)] = sky.weather.compactMap { p in
            p.hour(at: time(at: p.alongM)).map { (p.alongM, $0) }
        }
        let spacing = sky.weather.count >= 2 ? (sky.weather.last!.alongM - sky.weather.first!.alongM) / Double(sky.weather.count - 1)
            : RouteSkyPlanner.weatherSpacingM
        let here = read.min { abs($0.m - doneM) < abs($1.m - doneM) }
        let ahead = read.filter { $0.m > doneM + 500 }

        var rain: RouteSkyRain?
        var i = 0
        let wetFlags = read.map { isWet($0.hour) && $0.m + spacing / 2 >= doneM }
        while i < read.count {
            guard wetFlags[i] else { i += 1; continue }
            var j = i
            var peak = read[i].hour.precipMm
            while j + 1 < read.count, wetFlags[j + 1] { j += 1; peak = max(peak, read[j].hour.precipMm) }
            let start = max(doneM, read[i].m - spacing / 2)
            let end = min(length, read[j].m + spacing / 2)
            if end > start {
                rain = RouteSkyRain(startM: start, endM: end, inM: max(0, start - doneM), startTime: time(at: start),
                                    endTime: time(at: end), intensity: intensity(peak))
            }
            break
        }

        func spot(_ e: (m: Double, hour: RouteSkyHour)) -> RouteSkySpot {
            RouteSkySpot(alongM: e.m, inM: e.m - doneM, time: time(at: e.m), tempC: e.hour.tempC,
                         elevationM: elevation(sky.elevation, at: e.m))
        }
        let coldest = ahead.min { $0.hour.tempC < $1.hour.tempC }.map(spot)
        let warmest = ahead.max { $0.hour.tempC < $1.hour.tempC }.map(spot)
        let high = sky.elevation.filter { $0.alongM > doneM + 500 }.max { $0.elevationM < $1.elevationM }
        let highest = high.map {
            RouteSkySpot(alongM: $0.alongM, inM: $0.alongM - doneM, time: time(at: $0.alongM),
                         tempC: temperature(read, at: $0.alongM), elevationM: $0.elevationM)
        }

        let profile = sky.elevation.map { e -> RouteSkyProfilePoint in
            let near = read.min { abs($0.m - e.alongM) < abs($1.m - e.alongM) }
            let wet = near.map { abs($0.m - e.alongM) <= spacing / 2 + 1 && isWet($0.hour) } ?? false
            return RouteSkyProfilePoint(alongM: e.alongM, elevationM: e.elevationM, tempC: temperature(read, at: e.alongM), wet: wet)
        }
        let gps = gpsAltitudeM.flatMap { $0.isFinite && (-500 ... 9_000).contains($0) ? $0 : nil }
        return RouteSkyInsights(
            routeLengthM: length, doneM: doneM, altitudeM: gps ?? elevation(sky.elevation, at: doneM),
            tempNowC: here?.hour.tempC, codeNow: here?.hour.code, rainingNow: here.map { isWet($0.hour) } ?? false,
            rain: rain, coldest: coldest, warmest: warmest, highest: highest, profile: profile, hasWeather: !read.isEmpty,
            now: now, speedMps: speed, stays: stays)
    }

    /// Linear between profile points (nil: no profile).
    public static func elevation(_ profile: [RouteSkyElevation], at m: Double) -> Double? {
        guard let first = profile.first, let last = profile.last else { return nil }
        if m <= first.alongM { return first.elevationM }
        if m >= last.alongM { return last.elevationM }
        guard let k = profile.firstIndex(where: { $0.alongM >= m }), k > 0 else { return first.elevationM }
        let a = profile[k - 1], b = profile[k]
        let t = b.alongM > a.alongM ? (m - a.alongM) / (b.alongM - a.alongM) : 0
        return a.elevationM + (b.elevationM - a.elevationM) * t
    }

    static func temperature(_ read: [(m: Double, hour: RouteSkyHour)], at m: Double) -> Double? {
        guard let first = read.first, let last = read.last else { return nil }
        if m <= first.m { return first.hour.tempC }
        if m >= last.m { return last.hour.tempC }
        guard let k = read.firstIndex(where: { $0.m >= m }), k > 0 else { return first.hour.tempC }
        let a = read[k - 1], b = read[k]
        let t = b.m > a.m ? (m - a.m) / (b.m - a.m) : 0
        return a.hour.tempC + (b.hour.tempC - a.hour.tempC) * t
    }
}

/// The sky in one word, from a WMO weather code (Open-Meteo's `weather_code`).
public enum WeatherKind: String, Sendable, CaseIterable {
    case clear, partlyCloudy, cloudy, fog, drizzle, rain, snow, storm

    public init(wmo code: Int) {
        switch code {
        case 0: self = .clear
        case 1, 2: self = .partlyCloudy
        case 45, 48: self = .fog
        case 51 ... 57: self = .drizzle
        case 61 ... 67, 80 ... 82: self = .rain
        case 71 ... 77, 85, 86: self = .snow
        case 95 ... 99: self = .storm
        default: self = .cloudy
        }
    }
}
