// SPDX-License-Identifier: AGPL-3.0-or-later
// Giving a route away and receiving one (docs/spec/rutas.md, «Compartir una ruta»). What goes out is a `SharedRoute`:
// the places in order and how to go. What comes in opens as a plan nobody saved: closing its page leaves nothing.

import Foundation
import OpenCfMotoCore

extension PlanModel {
    /// The home is in this plan: there is something to hide.
    public var showsHome: Bool {
        guard let home = plans.navigation.home else { return false }
        if case .home = plan.start { return true }
        if case let .place(p) = plan.start, SharedRoute.isHome(p.point, home) { return true }
        return plan.stops.contains { SharedRoute.isHome($0.place.point, home) }
    }

    public var noteCount: Int { plan.stops.filter { !$0.note.isEmpty }.count }

    /// The route as it goes out.
    public func shared(_ options: SharedRoute.Options) -> SharedRoute {
        SharedRoute(plan, home: plans.navigation.home, timeline: timeline, options: options, startName: plans.words.startingPoint)
    }

    /// From where the rider is to where a received route begins. nil: not known where the rider is, or it is right there.
    public var wayToStart: (meters: Double, seconds: Double?, isRough: Bool)? {
        guard received != nil else { return nil }
        if case .here = plan.start {
            guard start != nil, let t = timeline, let leg = t.stops.first?.leg, leg.distanceM > 200 else { return nil }
            return (leg.distanceM, leg.durationSec, t.isEstimate)
        }
        guard let here = plans.hereProvider(), let start else { return nil }
        let m = GeoMath.haversineM(here, start.point) * PlanTimeline.roadFactor
        return m > 200 ? (m, nil, true) : nil
    }

    /// Kilometres of the route itself, without the way to where it begins. nil: not known yet.
    public var ownDistanceM: Double? {
        if let t = timeline, !t.isEstimate {
            if received != nil, case .here = plan.start { return max(0, t.distanceM - (t.stops.first?.leg.distanceM ?? 0)) }
            return t.distanceM
        }
        return received.flatMap { $0.km > 0 ? Double($0.km) * 1000 : nil }
    }
}

extension PlansModel {
    // MARK: Out

    /// `.roadtrip`: the whole route, for another phone with the app.
    public func exportRoute(_ r: SharedRoute) throws -> ExportedFile {
        let text = String(decoding: try r.file(), as: UTF8.self)
        return try export(text, name: r.name, ext: SharedRoute.fileExtension, type: SharedRoute.typeIdentifier)
    }

    /// For other apps: the road drawn and the stops.
    public func exportGPX(_ r: SharedRoute, of m: PlanModel) throws -> ExportedFile {
        try export(r.gpx(road: m.isMeasured ? m.road : nil), name: r.name, ext: "gpx", type: "com.topografix.gpx")
    }

    private func export(_ text: String, name: String, ext: String, type: String) throws -> ExportedFile {
        let base = String(GpxWriter.suggestedFileName(for: name.isEmpty ? words.untitled : name).dropLast(4))
        let file = try LogicData.writeExport(text, fileName: base + "." + ext, typeIdentifier: type, in: core.services.files.exportsDirectory)
        Log.i("PLAN", "route shared as .\(ext)")
        return file
    }

    // MARK: In

    /// The text of a code, or a link. False: it is not a route of this app (nothing is said); a damaged one says so in
    /// `importError`.
    @discardableResult
    public func receive(_ text: String) -> Bool {
        if receiveCard(text) { return true }
        guard SharedRoute.payload(in: text) != nil else { return false }
        take(SharedRoute(link: text))
        return true
    }

    /// What was copied from a chat: the link, alone or inside a message.
    public func paste(_ text: String) {
        importError = nil
        let words = text.split { $0.isWhitespace || "()[]<>«»\"'".contains($0) }.map(String.init)
        if !words.contains(where: { receive($0) }) { importError = self.words.noRouteThere }
    }

    /// A `.roadtrip` file. False: it is something else.
    @discardableResult
    public func receive(file data: Data, fileName: String) -> Bool {
        guard fileName.lowercased().hasSuffix("." + SharedRoute.fileExtension) || SharedRoute.looksLikeFile(data) else { return false }
        take(SharedRoute(file: data))
        return true
    }

    private func take(_ r: SharedRoute?) {
        guard let r else {
            importError = words.unreadableRoute
            Log.w("PLAN", "a shared route could not be read")
            return
        }
        importError = nil
        let m = openNew(r.plan(now: now.timeIntervalSince1970))
        m.received = r
        arrived = m.id
        requestPosition()
        Log.i("PLAN", "a route received (\(r.stops.count) stop(s))")
    }

    /// Its page is open.
    public func arrivedShown() { if arrived != nil { arrived = nil } }

    /// «Guardar en Mis rutas».
    public func keep(_ m: PlanModel) {
        m.save()
        m.received = nil
    }
}
