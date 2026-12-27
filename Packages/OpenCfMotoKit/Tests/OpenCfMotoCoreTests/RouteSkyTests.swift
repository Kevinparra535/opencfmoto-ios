// SPDX-License-Identifier: AGPL-3.0-or-later
// «Ruta viva»: sampling the route, the two Open-Meteo requests and their parsing, and reading the profile and the
// forecast while riding (rain ahead, coldest / warmest / highest point, the profile with temperatures). Lyrics and
// the «stopped» rule for the deck.

import Foundation
import XCTest
@testable import OpenCfMotoCore

final class RouteSkyTests: XCTestCase {
    static func route(km: Double) -> Route {
        let pts = TripPackTests.route(km: km)
        let geo = GeoMath.pathLength(pts)
        return Route(points: pts, distanceM: geo, durationSec: geo / (60_000.0 / 3600))
    }

    // MARK: Sampling and URLs

    func testSamplesAreEvenlySpacedWithBothEnds() {
        let r = RefuelRoute(Self.route(km: 212))
        let elev = RouteSkyPlanner.elevationSamples(r)
        XCTAssertEqual(elev.count, RouteSkyPlanner.maxElevationPoints)
        XCTAssertEqual(elev.first?.alongM, 0)
        XCTAssertEqual(elev.last!.alongM, r.lengthM, accuracy: 0.001)
        let weather = RouteSkyPlanner.weatherSamples(r)
        XCTAssertEqual(weather.count, Int((r.lengthM / 10_000).rounded(.up)) + 1)
        let gaps = zip(weather, weather.dropFirst()).map { $1.alongM - $0.alongM }
        XCTAssertLessThan(gaps.max()! - gaps.min()!, 0.01)
        // A short route still gets two points.
        XCTAssertEqual(RouteSkyPlanner.weatherSamples(RefuelRoute(Self.route(km: 3))).count, 2)
        XCTAssertTrue(RouteSkyPlanner.weatherSamples(RefuelRoute(Route(points: [], distanceM: 0, durationSec: 0))).isEmpty)
    }

    func testURLsRoundCoordinatesAndAskOnlyWhatIsShown() throws {
        let s = [RouteSkySample(alongM: 0, lat: 4.123456, lon: -74.987654), RouteSkySample(alongM: 1, lat: 4.2, lon: -75)]
        let e = try XCTUnwrap(RouteSkyClient.elevationURL(s)).absoluteString
        XCTAssertEqual(e, "https://api.open-meteo.com/v1/elevation?latitude=4.123,4.2&longitude=-74.988,-75.0")
        let f = try XCTUnwrap(RouteSkyClient.forecastURL(s)).absoluteString
        XCTAssertTrue(f.hasPrefix("https://api.open-meteo.com/v1/forecast?latitude=4.123,4.2&longitude=-74.988,-75.0&hourly="))
        XCTAssertTrue(f.contains("temperature_2m,precipitation,weather_code"))
        XCTAssertTrue(f.contains("timeformat=unixtime"))
        XCTAssertFalse(f.contains("4.123456"))
        XCTAssertNil(RouteSkyClient.elevationURL([]))
        XCTAssertNil(RouteSkyClient.forecastURL(Array(repeating: s[0], count: RouteSkyPlanner.maxWeatherPoints + 1)))
    }

    // MARK: Parsing

    func testElevationParsingSkipsBadValuesAndRejectsAMismatch() throws {
        let s = (0 ..< 3).map { RouteSkySample(alongM: Double($0) * 1000, lat: 4, lon: -74) }
        let ok = try RouteSkyClient.parseElevation(Data(#"{"elevation":[2600.0,"x",2640]}"#.utf8), samples: s)
        XCTAssertEqual(ok, [RouteSkyElevation(alongM: 0, elevationM: 2600), RouteSkyElevation(alongM: 2000, elevationM: 2640)])
        XCTAssertThrowsError(try RouteSkyClient.parseElevation(Data(#"{"elevation":[1,2]}"#.utf8), samples: s))
        XCTAssertThrowsError(try RouteSkyClient.parseElevation(Data("nope".utf8), samples: s))
        XCTAssertThrowsError(try RouteSkyClient.parseElevation(Data(#"{"elevation":[99999,null,"x"]}"#.utf8), samples: s))
    }

    func testForecastParsingTakesOneObjectOrAnArray() throws {
        let one = [RouteSkySample(alongM: 0, lat: 4, lon: -74)]
        let obj = #"{"hourly":{"time":[1000,4600],"temperature_2m":[14.2,null],"precipitation":[0.4,0],"weather_code":[61,3]}}"#
        let p = try RouteSkyClient.parseForecast(Data(obj.utf8), samples: one)
        XCTAssertEqual(p, [RouteSkyPoint(alongM: 0, hours: [RouteSkyHour(time: 1000, tempC: 14.2, precipMm: 0.4, code: 61)])])
        let two = one + [RouteSkySample(alongM: 10_000, lat: 4.1, lon: -74)]
        let arr = "[\(obj),{\"hourly\":{\"time\":[1000],\"temperature_2m\":[7],\"precipitation\":[0],\"weather_code\":[2]}}]"
        let q = try RouteSkyClient.parseForecast(Data(arr.utf8), samples: two)
        XCTAssertEqual(q.count, 2)
        XCTAssertEqual(q[1].hours.first?.tempC, 7)
        XCTAssertThrowsError(try RouteSkyClient.parseForecast(Data(arr.utf8), samples: one))
        XCTAssertEqual(try RouteSkyClient.parseForecast(Data(#"{"hourly":{}}"#.utf8), samples: one).first?.hours, [])
    }

    func testClientSendsTwoRequestsThroughTheAppHTTPClient() async throws {
        let http = NavFakeHTTPClient { req in
            let url = req.url.absoluteString
            if url.contains("/elevation") { return .navOK(Data(#"{"elevation":[100,200]}"#.utf8)) }
            return .navOK(Data(#"[{"hourly":{"time":[0],"temperature_2m":[20],"precipitation":[0],"weather_code":[0]}},{"hourly":{"time":[0],"temperature_2m":[10],"precipitation":[3],"weather_code":[63]}}]"#.utf8))
        }
        let client = RouteSkyClient(http: http)
        let s = [RouteSkySample(alongM: 0, lat: 4, lon: -74), RouteSkySample(alongM: 5000, lat: 4.05, lon: -74)]
        let e = try await client.elevation(s)
        let w = try await client.forecast(s)
        XCTAssertEqual(e.map(\.elevationM), [100, 200])
        XCTAssertEqual(w.map { $0.hours.first?.tempC }, [20, 10])
        XCTAssertEqual(http.requests.count, 2)
        XCTAssertEqual(http.requests.first?.headers["User-Agent"], AppHTTPIdentity.userAgent)
    }

    // MARK: Reading while riding

    /// 200 km, 2 600 m → 3 120 m at km 118 → 1 450 m at km 176 → 2 050 m; 14 °C now, 7 °C at the top, 26 °C at
    /// the bottom; rain at the points of km 100 and km 120 (so from km 90 to km 130).
    static func sky(now: TimeInterval) -> RouteSky {
        let elev: [(Double, Double)] = [(0, 2600), (40, 2580), (84, 2640), (100, 2900), (118, 3120), (150, 2200),
                                        (176, 1450), (200, 2050)]
        let temps: [Double: Double] = [0: 15, 20: 14, 40: 14, 60: 13, 80: 14, 100: 10, 120: 7, 140: 12, 160: 20, 180: 26, 200: 22]
        let weather = temps.keys.sorted().map { km -> RouteSkyPoint in
            let hours = (0 ..< 8).map { h -> RouteSkyHour in
                let t = now - 1800 + Double(h) * 3600
                let wet = (100 ... 120).contains(km)
                return RouteSkyHour(time: t, tempC: temps[km]!, precipMm: wet ? 1.2 : 0, code: wet ? 61 : 3)
            }
            return RouteSkyPoint(alongM: km * 1000, hours: hours)
        }
        return RouteSky(elevation: elev.map { RouteSkyElevation(alongM: $0.0 * 1000, elevationM: $0.1) }, weather: weather,
                        fetchedAt: now)
    }

    func testReadingAtKm84() throws {
        let now = 1_800_000_000.0
        // 116 km left in 116 min: 60 km/h.
        let i = RouteSkyReader.read(Self.sky(now: now), lengthM: 200_000, durationSec: 12_000, doneM: 84_000, now: now,
                                    remainSec: 116 * 60)
        XCTAssertEqual(try XCTUnwrap(i.altitudeM), 2640, accuracy: 0.5)
        XCTAssertEqual(i.tempNowC, 14)
        XCTAssertFalse(i.rainingNow)
        let rain = try XCTUnwrap(i.rain)
        XCTAssertEqual(rain.startM, 90_000, accuracy: 1)
        XCTAssertEqual(rain.endM, 130_000, accuracy: 1)
        XCTAssertEqual(rain.inM, 6_000, accuracy: 1)
        XCTAssertEqual(rain.startTime - now, 6 * 60, accuracy: 1)
        XCTAssertEqual(rain.durationSec, 40 * 60, accuracy: 1)
        XCTAssertEqual(rain.intensity, .light)
        let cold = try XCTUnwrap(i.coldAhead)
        XCTAssertEqual(cold.tempC, 7)
        XCTAssertEqual(cold.alongM, 120_000)
        XCTAssertEqual(cold.time - now, 36 * 60, accuracy: 1)
        XCTAssertEqual(i.warmest?.tempC, 26)
        XCTAssertEqual(i.warmest?.alongM, 180_000)
        let high = try XCTUnwrap(i.climbsTo)
        XCTAssertEqual(high.elevationM, 3120)
        XCTAssertEqual(i.profile.count, 8)
        XCTAssertEqual(i.profile.first(where: { $0.alongM == 118_000 })?.wet, true)
        XCTAssertEqual(i.profile.first(where: { $0.alongM == 176_000 })?.wet, false)
        XCTAssertTrue(i.hasWeather)
    }

    func testRainBehindIsIgnoredAndGpsAltitudeWins() {
        let now = 1_800_000_000.0
        let i = RouteSkyReader.read(Self.sky(now: now), lengthM: 200_000, durationSec: 12_000, doneM: 140_000, now: now,
                                    remainSec: 3600, gpsAltitudeM: 2210)
        XCTAssertNil(i.rain)
        XCTAssertEqual(i.altitudeM, 2210)
        XCTAssertNil(i.coldAhead) // 12 °C now, 20–26 °C ahead
        XCTAssertNil(i.climbsTo)
    }

    func testRainingHereStartsAtTheRider() throws {
        let now = 1_800_000_000.0
        let i = RouteSkyReader.read(Self.sky(now: now + 3600), lengthM: 200_000, durationSec: 12_000, doneM: 110_000,
                                    now: now + 3600, remainSec: 5400)
        XCTAssertTrue(i.rainingNow)
        XCTAssertEqual(try XCTUnwrap(i.rain).inM, 0)
    }

    func testNoWeatherAndNoProfileAreHarmless() {
        let i = RouteSkyReader.read(RouteSky(), lengthM: 0, durationSec: 0, doneM: .nan, now: 0, remainSec: nil)
        XCTAssertNil(i.altitudeM)
        XCTAssertNil(i.rain)
        XCTAssertNil(i.coldAhead)
        XCTAssertFalse(i.hasWeather)
        XCTAssertTrue(i.profile.isEmpty)
        // A forecast fetched days ago is not read at all.
        let old = RouteSkyReader.read(Self.sky(now: 0), lengthM: 200_000, durationSec: 12_000, doneM: 0, now: 1_800_000_000,
                                      remainSec: 7200)
        XCTAssertFalse(old.hasWeather)
        XCTAssertNil(old.tempNowC)
    }

    func testSkyRoundTripsThroughJSON() throws {
        let sky = Self.sky(now: 1_800_000_000)
        let data = try JSONEncoder().encode(sky)
        XCTAssertEqual(try JSONDecoder().decode(RouteSky.self, from: data), sky)
    }

    // MARK: Lyrics

    func testSyncedLyricsFollowTheSong() throws {
        let raw = "[ti:Ruta del Sol]\n[offset:+500]\n[00:10.50]con el tanque y la canción\n[00:14.00][00:40.00]cada curva es un hogar\n[00:18]\n[00:20.25]cada pueblo una razón"
        let l = try XCTUnwrap(Lyrics.parse(raw))
        XCTAssertTrue(l.isSynced)
        XCTAssertEqual(l.lines.map(\.text), ["con el tanque y la canción", "cada curva es un hogar", "", "cada pueblo una razón",
                                             "cada curva es un hogar"])
        XCTAssertEqual(try XCTUnwrap(l.lines[0].time), 10, accuracy: 0.001) // offset +500 ms → earlier
        XCTAssertNil(l.currentIndex(at: 5))
        XCTAssertEqual(l.currentIndex(at: 10), 0)
        XCTAssertEqual(l.currentIndex(at: 15), 1)
        XCTAssertEqual(l.currentIndex(at: 18), 2) // the break
        XCTAssertEqual(l.currentIndex(at: 100), 4)
    }

    func testPlainLyricsHaveNoCurrentLine() throws {
        let l = try XCTUnwrap(Lyrics.parse("\n\nverso uno\nverso dos\n\n\n\nverso tres\n\n"))
        XCTAssertFalse(l.isSynced)
        XCTAssertEqual(l.lines.map(\.text), ["verso uno", "verso dos", "", "verso tres"])
        XCTAssertNil(l.currentIndex(at: 30))
        XCTAssertNil(Lyrics.parse("  \n \n"))
        XCTAssertNil(Lyrics.parse("[ar:Los Pistones]\n[00:01.00]"))
        // A bracket that is not a tag stays text.
        XCTAssertEqual(Lyrics.parse("[coro] otra vez")?.lines.first?.text, "[coro] otra vez")
    }

    func testLyricsAreCapped() throws {
        let raw = (0 ..< 2_000).map { "linea \($0)" }.joined(separator: "\n")
        XCTAssertEqual(try XCTUnwrap(Lyrics.parse(raw)).lines.count, Lyrics.maxLines)
    }

    // MARK: Stopped

    func testStoppedNeedsThreeSlowSecondsAndEndsAtOnce() {
        var s = StopDetector()
        XCTAssertFalse(s.update(speedKmh: 0, now: 0))
        XCTAssertFalse(s.update(speedKmh: 1, now: 2.9))
        XCTAssertTrue(s.update(speedKmh: 0, now: 3.0))
        XCTAssertTrue(s.isStopped)
        XCTAssertFalse(s.update(speedKmh: 3, now: 4)) // between the thresholds: unchanged
        XCTAssertTrue(s.isStopped)
        XCTAssertFalse(s.update(speedKmh: nil, now: 5)) // unknown: unchanged
        XCTAssertTrue(s.update(speedKmh: 6, now: 6))
        XCTAssertFalse(s.isStopped)
        // A slow roll that speeds up between thresholds restarts the count.
        s.update(speedKmh: 0, now: 10)
        s.update(speedKmh: 3, now: 11)
        s.update(speedKmh: 0, now: 12)
        XCTAssertFalse(s.update(speedKmh: 0, now: 14.5))
        XCTAssertTrue(s.update(speedKmh: 0, now: 15))
    }

    // MARK: The finer altitude, the stays

    func testTheFinerAltitudeCutsEachStretchInEvenParts() throws {
        let r = RefuelRoute(Self.route(km: 212))
        var sky = RouteSky(elevation: RouteSkyPlanner.elevationSamples(r).map { RouteSkyElevation(alongM: $0.alongM, elevationM: 1_000 + $0.alongM / 100) })
        XCTAssertFalse(sky.isFine)
        let more = RouteSkyPlanner.fineElevationSamples(r, coarse: sky.elevation)
        XCTAssertEqual(more.map(\.count), [100, 100, 97], "three points between each two, no request over the server's limit")
        sky.refine(with: more.reversed().joined().map { RouteSkyElevation(alongM: $0.alongM, elevationM: 1_000 + $0.alongM / 100) })
        XCTAssertTrue(sky.isFine)
        XCTAssertEqual(sky.elevation.count, 397)
        let gaps = zip(sky.elevation, sky.elevation.dropFirst()).map { $1.alongM - $0.alongM }
        XCTAssertGreaterThan(gaps.min() ?? 0, 0, "in riding order")
        XCTAssertLessThan((gaps.max() ?? 0) - (gaps.min() ?? 0), 0.01)
        XCTAssertTrue(RouteSkyPlanner.fineElevationSamples(r, coarse: sky.elevation).isEmpty, "only once")
        // 40 km already has a point every 500 m.
        let short = RefuelRoute(Self.route(km: 40))
        XCTAssertTrue(RouteSkyPlanner.fineElevationSamples(short, coarse: RouteSkyPlanner.elevationSamples(short)
            .map { RouteSkyElevation(alongM: $0.alongM, elevationM: 0) }).isEmpty)
        // Saved and read back; a file from before has no `fine`.
        let back = try JSONDecoder().decode(RouteSky.self, from: JSONEncoder().encode(sky))
        XCTAssertEqual(back, sky)
        let old = try JSONDecoder().decode(RouteSky.self, from: JSONEncoder().encode(RouteSky(elevation: Array(sky.elevation.prefix(3)))))
        XCTAssertFalse(old.isFine)
    }

    func testTheTimeAtTheStopsMovesTheHoursAfterThem() {
        let now = 1_790_000_000.0
        // 60 km at 60 km/h: the rain of the second hour at 45 km, where the rider gets in 45 minutes…
        let hours = { (wet: Bool) in
            (0 ..< 5).map { RouteSkyHour(time: now + Double($0) * 3600, tempC: 15, precipMm: wet && $0 >= 1 ? 2 : 0, code: wet && $0 >= 1 ? 61 : 1) }
        }
        let sky = RouteSky(elevation: [RouteSkyElevation(alongM: 0, elevationM: 1_000), RouteSkyElevation(alongM: 60_000, elevationM: 1_000)],
                           weather: stride(from: 0.0, through: 60_000, by: 10_000).map { RouteSkyPoint(alongM: $0, hours: hours($0 >= 40_000)) })
        func read(_ stays: [RouteSkyStay]) -> RouteSkyInsights {
            RouteSkyReader.read(sky, lengthM: 60_000, durationSec: 3_600, doneM: 0, now: now, remainSec: nil, stays: stays)
        }
        let straight = read([]), rested = read([RouteSkyStay(alongM: 20_000, sec: 3_600)])
        XCTAssertEqual(straight.time(atAlongM: 30_000), now + 1_800, accuracy: 1)
        XCTAssertEqual(rested.time(atAlongM: 10_000), now + 600, accuracy: 1, "before the stop nothing changes")
        XCTAssertEqual(rested.time(atAlongM: 30_000), now + 5_400, accuracy: 1)
        XCTAssertNotNil(rested.rain, "an hour at the café: the rain is there by then")
        XCTAssertGreaterThan(rested.rain?.startTime ?? 0, now + 5_400)
    }
}
