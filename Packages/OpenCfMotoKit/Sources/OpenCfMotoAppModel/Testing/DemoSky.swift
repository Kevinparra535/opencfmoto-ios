// SPDX-License-Identifier: AGPL-3.0-or-later
// `-demoSeed`: a made-up sky for the route the demo rides, so the deck's «Ruta», the dash's profile and Home show
// every part of the design in the E2E screenshots without asking Open-Meteo: a climb of about 520 m to the
// middle of the route and down again, rain over the first part ahead, the coldest air at the top and the
// warmest at the end. Demo data only; nothing here is a real forecast.

import Foundation
import OpenCfMotoCore

public enum DemoSky {
    /// The road from `baseM`: up about 520 m to the middle of the route, then down to 120 m above the start.
    public static func elevation(_ samples: [RouteSkySample], baseM: Double = 2_620) -> [RouteSkyElevation] {
        let total = max(samples.last?.alongM ?? 0, 1)
        return samples.map { s in
            let f = s.alongM / total
            let hill = 520 * pow(sin(Double.pi * min(1, f / 0.9)), 1.4)
            let tail = 120 * max(0, f - 0.5) / 0.5
            return RouteSkyElevation(alongM: s.alongM, elevationM: baseM + hill + (f > 0.45 ? tail : 0))
        }
    }

    /// Hourly weather at each point, from an hour before `now` (six hours after it, or as many as asked): light rain from 12 % to 34 %
    /// of the route, 14 °C at the start, 7 °C around the top, 24 °C over the last tenth.
    public static func forecast(_ samples: [RouteSkySample], now: TimeInterval, hours count: Int = 8) -> [RouteSkyPoint] {
        let total = max(samples.last?.alongM ?? 0, 1)
        let hour0 = (now / 3600).rounded(.down) * 3600 - 3600
        return samples.map { s in
            let f = s.alongM / total
            let wet = f >= 0.12 && f <= 0.34
            // Flat at the top and at the end, so the 10-km forecast grid of any route lands on 7 °C and 24 °C.
            let temp: Double = f < 0.35 ? 14 - 7 * (f / 0.35) : f <= 0.55 ? 7 : 7 + 17 * min(1, (f - 0.55) / 0.35)
            let hours = (0 ..< count).map { h in
                RouteSkyHour(time: hour0 + Double(h) * 3600, tempC: temp, precipMm: wet ? 1.2 : 0,
                             code: wet ? 61 : (f < 0.6 ? 3 : 1))
            }
            return RouteSkyPoint(alongM: s.alongM, hours: hours)
        }
    }

    /// Home's sky: 14 °C under clouds, rain in three hours.
    public static func here(_ samples: [RouteSkySample], now: TimeInterval) -> [RouteSkyPoint] {
        let hour0: TimeInterval = (now / 3600).rounded(.down) * 3600
        var hours: [RouteSkyHour] = []
        for h in 0 ..< 12 {
            let wet = h == 3 || h == 4
            hours.append(RouteSkyHour(time: hour0 + Double(h) * 3600, tempC: 14, precipMm: wet ? 1.5 : 0, code: wet ? 61 : 3))
        }
        return samples.map { RouteSkyPoint(alongM: $0.alongM, hours: hours) }
    }
}

public extension AppModel {
    /// `-demoSeed`: the trip pack reads the made-up sky (DemoSky) instead of Open-Meteo.
    func useDemoSky() {
        let now = core.services.now
        tripPack.elevationQuery = { samples in DemoSky.elevation(samples) }
        tripPack.forecastQuery = { samples in DemoSky.forecast(samples, now: now().timeIntervalSince1970) }
        home.forecastQuery = { samples in DemoSky.here(samples, now: now().timeIntervalSince1970) }
        home.stationQuery = { [Place(name: "Estación Norte", lat: 4.7012, lon: -74.0415, category: "fuel")] }
    }
}
