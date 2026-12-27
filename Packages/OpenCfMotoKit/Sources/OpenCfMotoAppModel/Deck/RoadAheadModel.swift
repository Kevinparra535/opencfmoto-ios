// SPDX-License-Identifier: AGPL-3.0-or-later
// What the road brings (docs/spec/navigation-dash.md §17): reads the route being ridden once (sharp curves, long climbs
// and descents; again when the finer altitude arrives), and on each navigation snapshot asks RoadAlertPicker what to
// say. The dash gets a card (DashEco.Road), the deck the same road as «Lo que viene». No request, no place in the log.

import Foundation
import Observation
import OpenCfMotoCore

@MainActor
@Observable
public final class RoadAheadModel {
    @ObservationIgnored let core: AppCore

    /// The route's curves and slopes (router metres).
    public private(set) var road = RoadAhead()
    /// Metres done along the route (router metres), as `road` counts them.
    public private(set) var doneM = 0.0

    @ObservationIgnored private(set) var picker = RoadAlertPicker()
    @ObservationIgnored private var key: String?
    @ObservationIgnored private var elevationCount = -1
    @ObservationIgnored private var route: RefuelRoute?
    @ObservationIgnored private var turnsM: [Double] = []
    @ObservationIgnored private var card: DashEco.Road?
    @ObservationIgnored private var readTask: Task<Void, Never>?

    init(core: AppCore) { self.core = core }

    private var mono: TimeInterval { core.services.clock.now() }

    /// The rain card's turn (nil: not said yet, or no rain alert since the route began).
    var rainSince: TimeInterval? {
        if case .rain? = picker.current?.kind { return picker.current?.since }
        return nil
    }

    // MARK: Reading

    /// The route being ridden, its stops (router metres) and its altitudes; the same ones again cost nothing.
    func follow(_ raw: Route, as r: RefuelRoute, key: String, elevation: [RouteSkyElevation], stopsAlongM: [Double] = []) {
        if key != self.key {
            self.key = key
            elevationCount = -1
            route = r
            turnsM = RoadAheadReader.turnsAlongM(raw, scale: r.scale)
            picker.reset()
            card = nil
            road = RoadAhead()
        }
        guard elevation.count != elevationCount else { return }
        let first = elevationCount < 0
        elevationCount = elevation.count
        if first {
            road = RoadAheadReader.read(raw, as: r, elevation: elevation, stopsAlongM: stopsAlongM)
        } else {
            let slopes = RoadAheadReader.slopes(elevation)
            picker.slopesChanged(from: road.slopes, to: slopes)
            road.slopes = slopes
        }
    }

    /// The trip ended.
    func clear() {
        guard key != nil else { return }
        key = nil
        elevationCount = -1
        route = nil
        turnsM = []
        picker.reset()
        card = nil
        road = RoadAhead()
        doneM = 0
    }

    // MARK: Alerts

    /// What to say now. `sky` colours the climb's card; `stop` is the next stop with its hours.
    func update(_ snap: NavSnapshot, doneM: Double, speedMps: Double, fuelCard: Bool, rainWaiting: Bool, sky: RouteSky?,
                insights: RouteSkyInsights?) {
        guard let r = route else { return }
        if self.doneM != doneM { self.doneM = doneM }
        let now = mono
        let onRoute = snap.progress.map { $0.offTrackM <= RouteFollower.offRouteGuideM } ?? false
        // The refuel flow has its own card for its station.
        let next = snap.trip.ahead.first.flatMap { $0.isRefuel ? nil : $0 }
        let stopM = next?.alongM.map { r.routeMetres(fromPolylineM: $0) }
        let turnIn = turnsM.first { $0 > doneM }.map { $0 - doneM }
        let before = picker.current
        let alert = picker.update(RoadAlertInput(
            now: now, doneM: doneM, speedMps: speedMps,
            guided: onRoute && !snap.guidancePaused && snap.preview == nil && snap.arrival == nil && snap.trip.stay == nil,
            turnInM: turnIn, fuelCard: fuelCard, stopAlongM: stopM, rainWaiting: rainWaiting), road: road)
        guard let alert, alert.kind != .rain else {
            if var c = card, c.leavingAt == nil { c.leavingAt = now; card = c }
            if let c = card, let out = c.leavingAt, now - out > 1 { card = nil }
            return
        }
        if alert != before || card == nil || card?.leavingAt != nil {
            card = content(alert.kind, snap, r, doneM: doneM, sky: sky, insights: insights).map {
                DashEco.Road(card: $0, since: alert.since)
            }
            Log.i("DECK", "road alert: \(Self.name(alert.kind))")
        } else if case .stop = alert.kind, let fresh = content(alert.kind, snap, r, doneM: doneM, sky: sky, insights: insights) {
            card?.card = fresh // the hours move
        }
        card?.at = now
        card?.speedMps = speedMps
        switch alert.kind {
        case let .curves(i): card?.inM = max(0, road.curves[i].startM - doneM)
        case .stop: card?.inM = max(0, (stopM ?? doneM) - doneM)
        case .rain, .slope: break
        }
    }

    private static func name(_ k: RoadAlertKind) -> String {
        switch k {
        case .curves: return "curves"
        case .slope: return "slope"
        case .stop: return "stop"
        case .rain: return "rain"
        }
    }

    /// The card on the dash now (still there a moment while it slides out).
    func dashCard(now: TimeInterval) -> DashEco.Road? { card.flatMap { $0.isShown(at: now) ? $0 : nil } }

    private func content(_ kind: RoadAlertKind, _ snap: NavSnapshot, _ r: RefuelRoute, doneM: Double, sky: RouteSky?,
                         insights: RouteSkyInsights?) -> DashEco.Road.Card? {
        switch kind {
        case let .curves(i):
            guard road.curves.indices.contains(i), let first = road.curves[i].curves.first else { return nil }
            let g = road.curves[i]
            return .curves(.init(count: g.count, toTheRight: first.toTheRight, shape: Self.shape(r, g),
                                 announcedM: max(1, g.startM - doneM), routePoints: EcoModel.vertices(r, from: g.startM, to: g.endM)))
        case let .slope(i):
            guard road.slopes.indices.contains(i) else { return nil }
            let s = road.slopes[i]
            return .slope(Self.slope(s, elevation: sky?.elevation ?? [], endTempC: insights.flatMap { Self.temperature($0, at: s.endM) }))
        case .stop:
            guard let next = snap.trip.ahead.first, let along = next.alongM else { return nil }
            let plan = snap.schedule(now: core.services.now())
            let after = plan.flatMap { p in p.stops.dropFirst().first?.legM ?? p.lastLegM }
            let index = r.alongM.firstIndex { $0 >= r.routeMetres(fromPolylineM: along) }
            return .stop(.init(place: next.place.point, name: next.place.name, kind: next.stop.kind, arriveAt: plan?.stops.first?.arriveAt,
                               stayMin: next.stayMin, nextM: after.map { $0 * r.scale }, nextIsEnd: snap.trip.ahead.count == 1,
                               routeIndex: index))
        case .rain: return nil
        }
    }

    // MARK: The drawings

    /// The road through the first curves of a group, seen from the rider: heading up where it starts.
    nonisolated static func shape(_ r: RefuelRoute, _ g: RoadCurves) -> [DashPoint] {
        let a = max(0, g.startM - 45), b = min(r.lengthM, min(g.endM, g.startM + 420) + 45)
        guard b - a > 10 else { return [] }
        let n = 40
        let points = (0 ... n).map { RefuelPlanner.point(r, at: a + (b - a) * Double($0) / Double(n)) }
        guard let o = points.first else { return [] }
        let k = cos(o.lat * .pi / 180)
        let flat = points.map { p in DashPoint((p.lon - o.lon) * k * GeoMath.metresPerDegree, -(p.lat - o.lat) * GeoMath.metresPerDegree) }
        // The way in decides what is up.
        guard let lead = flat.dropFirst().first(where: { hypot($0.x, $0.y) >= 15 }) else { return flat }
        let turn = -.pi / 2 - atan2(lead.y, lead.x)
        let cs = cos(turn), sn = sin(turn)
        return flat.map { DashPoint($0.x * cs - $0.y * sn, $0.x * sn + $0.y * cs) }
    }

    nonisolated static func slope(_ s: RoadSlope, elevation: [RouteSkyElevation], endTempC: Double?) -> DashEco.Road.Slope {
        // A little past its end, so the drawing shows that it is over.
        let end = min(s.endM + s.lengthM * 0.25, elevation.last?.alongM ?? s.endM)
        let n = 36
        let heights = (0 ... n).compactMap { RouteSkyReader.elevation(elevation, at: s.startM + (end - s.startM) * Double($0) / Double(n)) }
        return .init(isClimb: s.isClimb, heightM: s.heightM, lengthM: s.lengthM, gradePct: s.gradePct,
                     endTempC: s.isClimb ? endTempC : nil, profile: heights)
    }

    nonisolated static func temperature(_ i: RouteSkyInsights, at m: Double) -> Double? {
        i.profile.min { abs($0.alongM - m) < abs($1.alongM - m) }?.tempC
    }
}
