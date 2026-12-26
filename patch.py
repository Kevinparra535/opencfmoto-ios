p='App/Sources/UI/Home/HomeMap.swift'; s=open(p).read()
a='        return ZStack {\n            Map(position: $camera, interactionModes: []) {}\n'
assert s.count(a)==1
s=s.replace(a,'        return MapReader { proxy in ZStack {\n            Map(position: $camera, interactionModes: []) {}\n')
b='            if let seen { marks(HomeProjection(seen, over: free), road, width: window.width) }\n        }\n'
assert s.count(b)==1
s=s.replace(b,b+'''        .coordinateSpace(.named("probe"))
        .task(id: window) { @MainActor in
            for ms in [400, 900, 1500, 2000] {
                try? await Task.sleep(for: .milliseconds(ms))
                if Task.isCancelled { return }
                let p = CGPoint(x: window.width * 0.8, y: free.height * 0.2), q = CGPoint(x: window.width * 0.2, y: free.height * 0.8)
                guard let c = proxy.convert(p, from: .named("probe")), let d = proxy.convert(q, from: .named("probe")), let seen else { print("MAP none"); continue }
                let at = HomeProjection(seen, over: free), e = at(c), f = at(d)
                print(String(format: "MAP +%d window %.0fx%.0f at %.0f,%.0f off %.2f,%.2f and %.2f,%.2f", ms, window.width, window.height, window.minX, window.minY, e.x - p.x, e.y - p.y, f.x - q.x, f.y - q.y)); fflush(stdout)
            }
        }
        }
''')
open(p,'w').write(s)
