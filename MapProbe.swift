// Throwaway: how SwiftUI's Map reports its camera, and what a question to MapProxy outside a drawing pass does.
import SwiftUI
import MapKit

let args = ProcessInfo.processInfo.arguments
func say(_ s: String) { print("MAP " + s); fflush(stdout) }
func f(_ v: Double) -> String { String(format: "%.2f", v) }

struct Proj { var x0, sx, y0, sy: Double
    init?(_ proxy: MapProxy, _ s: CGSize) {
        let a = CGPoint(x: s.width * 0.25, y: s.height * 0.25), b = CGPoint(x: s.width * 0.75, y: s.height * 0.75)
        guard let ca = proxy.convert(a, from: .named("m")), let cb = proxy.convert(b, from: .named("m")) else { return nil }
        let ma = MKMapPoint(ca), mb = MKMapPoint(cb)
        sx = (b.x - a.x) / (mb.x - ma.x); sy = (b.y - a.y) / (mb.y - ma.y); x0 = a.x - ma.x * sx; y0 = a.y - ma.y * sy
    }
    init(_ r: MKMapRect, _ s: CGSize) { sx = s.width / r.width; sy = s.height / r.height; x0 = -r.minX * sx; y0 = -r.minY * sy }
    func at(_ m: MKMapPoint) -> CGPoint { CGPoint(x: x0 + m.x * sx, y: y0 + m.y * sy) }
}
let bogota = MKMapPoint(CLLocationCoordinate2D(latitude: 4.65, longitude: -74.08))
func rect(_ s: CGSize, _ perPoint: Double, dx: Double = 0) -> MKMapRect {
    MKMapRect(x: bogota.x + dx - s.width / 2 * perPoint, y: bogota.y - s.height / 2 * perPoint, width: s.width * perPoint, height: s.height * perPoint)
}

struct Measure: View {
    @State private var camera: MapCameraPosition = .automatic
    @State private var size = CGSize(width: 390, height: 300)
    @State private var inset: CGFloat = 34
    @State private var step = "start"
    @State private var calls = 0
    @State private var last: MKMapRect?
    @State private var asked = MKMapRect.null
    var body: some View {
        MapReader { proxy in
            ZStack {
                Map(position: $camera, interactionModes: []) {}
                    .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
                    .mapControlVisibility(.hidden)
                    .safeAreaPadding(.bottom, inset)
                    .onMapCameraChange(frequency: .continuous) { c in
                        calls += 1; last = c.rect
                        if calls % 6 == 1 { compare("moving", proxy, c.rect) }
                    }
                Color.black.opacity(0.2)
            }
            .coordinateSpace(.named("m"))
            .task { await run(proxy) }
        }
        .frame(width: size.width, height: size.height)
    }
    func compare(_ what: String, _ proxy: MapProxy, _ r: MKMapRect?) {
        guard let p = Proj(proxy, size) else { say("\(step) \(what): no proxy"); return }
        let t = MKMapPoint(x: bogota.x + 40_000, y: bogota.y + 30_000), truth = p.at(t)
        func off(_ q: Proj) -> String { let v = q.at(t); return "\(f(v.x - truth.x)),\(f(v.y - truth.y))" }
        var s = "\(step) \(what): at \(f(truth.x)),\(f(truth.y)) calls \(calls)"
        if let r {
            s += " | cb full \(off(Proj(r, size))) | cb minus inset \(off(Proj(r, CGSize(width: size.width, height: size.height - inset))))"
        }
        s += " | asked full \(off(Proj(asked, size))) | asked minus inset \(off(Proj(asked, CGSize(width: size.width, height: size.height - inset))))"
        say(s)
    }
    func go(_ name: String, _ proxy: MapProxy, _ change: () -> Void) async {
        step = name; calls = 0; last = nil
        change()
        for ms in [150, 350, 1000, 2500] {
            try? await Task.sleep(for: .milliseconds(ms))
            compare("+\(ms)", proxy, last)
        }
    }
    func run(_ proxy: MapProxy) async {
        await go("first", proxy) { asked = rect(size, 700); camera = .rect(asked) }
        await go("animated", proxy) { asked = rect(size, 1500, dx: 90_000); withAnimation(.easeInOut(duration: 0.8)) { camera = .rect(asked) } }
        await go("shorter", proxy) { size.height = 200; asked = rect(size, 1500, dx: 90_000); withAnimation(.easeInOut(duration: 0.8)) { camera = .rect(asked) } }
        await go("onlysize", proxy) { size.height = 260 }
        await go("jump", proxy) { asked = rect(size, 400); camera = .rect(asked) }
        await go("noinset", proxy) { inset = 0; asked = rect(size, 900); camera = .rect(asked) }
        await go("narrow", proxy) { inset = 34; size.width = 220; asked = rect(size, 900); camera = .rect(asked) }
        say("END measure"); exit(0)
    }
}

/// Home's shape: the map and its marks come and go with a fade, and a task asks the map where things are.
struct Storm: View {
    let asks: Bool
    @State private var camera: MapCameraPosition = .rect(rect(CGSize(width: 390, height: 300), 700))
    @State private var shown = true
    @State private var marks = 6
    @State private var height: CGFloat = 300
    @State private var seen: CGPoint = .zero
    var body: some View {
        ZStack {
            if shown {
                MapReader { proxy in
                    ZStack {
                        Map(position: $camera, interactionModes: []) {}
                            .safeAreaPadding(.bottom, 34)
                            .onMapCameraChange(frequency: .continuous) { c in seen.x = c.rect.minX }
                        ForEach(0 ..< marks, id: \.self) { i in Text("mark \(i)").position(x: 40 + CGFloat(i) * 40, y: 90 + seen.y).transition(.opacity) }
                    }
                    .coordinateSpace(.named("m"))
                    .task(id: height) { @MainActor in
                        for _ in 0 ..< 200 {
                            try? await Task.sleep(for: .milliseconds(5))
                            if Task.isCancelled { return }
                            if asks, let p = Proj(proxy, CGSize(width: 390, height: height)) { seen.y = p.y0.truncatingRemainder(dividingBy: 9) }
                        }
                    }
                }
                .frame(width: 390, height: height).transition(.opacity)
            } else { Color.gray.transition(.opacity) }
        }
        .task {
            for i in 1 ... 600 {
                try? await Task.sleep(for: .milliseconds(17))
                withAnimation(i % 3 == 0 ? .easeInOut(duration: 0.05) : nil) {
                    marks = i % 7; height = i % 2 == 0 ? 300 : 240
                    if i % 5 == 0 { shown.toggle() }
                    camera = .rect(rect(CGSize(width: 390, height: height), 500 + Double(i % 9) * 90))
                }
                if i % 100 == 0 { say("storm asks=\(asks) \(i)") }
            }
            say("END storm asks=\(asks)"); exit(0)
        }
    }
}

@main struct ProbeApp: App {
    var body: some Scene { WindowGroup {
        if args.contains("measure") { Measure() } else { Storm(asks: args.contains("asks")) }
    } }
}
