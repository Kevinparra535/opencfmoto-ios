# Geometry and altitude of a few well-known public roads, to measure how often a road alert would come up.
import base64, gzip, json, math, time, urllib.request
UA = {"User-Agent": "road-geometry-test/1.0", "Content-Type": "application/json"}
ROADS = {
    "stelvio": [(46.4679, 10.3702), (46.6202, 10.5966)],       # Bormio - Prato: hairpins
    "letras": [(5.2010, -74.8890), (5.0670, -75.5174)],        # Mariquita - Manizales: long climb
    "linea": [(4.4389, -75.2322), (4.5339, -75.6811)],         # Ibague - Armenia: mountain trunk road
    "teide": [(28.4142, -16.5480), (28.0994, -16.6810)],       # La Orotava - Arona: volcano road
    "meseta": [(40.4168, -3.7038), (41.6488, -0.8891)],        # Madrid - Zaragoza: motorway
    "ciudad": [(41.3851, 2.1734), (41.4469, 2.2450)],          # Barcelona - Badalona: streets
}

def post(url, body):
    r = urllib.request.Request(url, json.dumps(body).encode(), UA)
    return urllib.request.urlopen(r, timeout=60).read()

def get(url):
    return urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": UA["User-Agent"]}), timeout=60).read()

def decode(s, k=1e6):
    out, i, la, lo = [], 0, 0, 0
    while i < len(s):
        v = []
        for _ in range(2):
            shift = res = 0
            while True:
                b = ord(s[i]) - 63; i += 1
                res |= (b & 31) << shift; shift += 5
                if b < 32: break
            v.append(~(res >> 1) if res & 1 else res >> 1)
        la += v[0]; lo += v[1]
        out.append((la / k, lo / k))
    return out

def hav(a, b):
    p = math.pi / 180
    x = math.sin((b[0]-a[0])*p/2)**2 + math.cos(a[0]*p)*math.cos(b[0]*p)*math.sin((b[1]-a[1])*p/2)**2
    return 2 * 6371000 * math.asin(math.sqrt(x))

for name, ends in ROADS.items():
    try:
        body = {"locations": [{"lat": a, "lon": b} for a, b in ends], "costing": "motorcycle", "directions_options": {"units": "kilometers"}}
        raw = post("https://valhalla1.openstreetmap.de/route", body)
        trip = json.loads(raw)["trip"]
        pts = [p for leg in trip["legs"] for p in decode(leg["shape"])]
        cum = [0.0]
        for a, b in zip(pts, pts[1:]): cum.append(cum[-1] + hav(a, b))
        n = max(2, min(400, math.ceil(cum[-1] / 300) + 1))
        want = [cum[-1] * i / (n - 1) for i in range(n)]
        ele, k = [], 0
        sample = []
        for m in want:
            while k + 1 < len(cum) - 1 and cum[k + 1] < m: k += 1
            t = (m - cum[k]) / max(cum[k + 1] - cum[k], 1e-9)
            sample.append(tuple(pts[k][j] + (pts[k + 1][j] - pts[k][j]) * min(max(t, 0), 1) for j in (0, 1)))
        for at in range(0, n, 100):
            part = sample[at:at + 100]
            u = "https://api.open-meteo.com/v1/elevation?latitude=%s&longitude=%s" % (
                ",".join("%.3f" % p[0] for p in part), ",".join("%.3f" % p[1] for p in part))
            ele += json.loads(get(u))["elevation"]
            time.sleep(1)
        blob = json.dumps({"route": json.loads(raw), "along": want, "elevation": ele}, separators=(",", ":")).encode()
        text = base64.b64encode(gzip.compress(blob, 9)).decode()
        print("MAP road %s km=%.0f points=%d altitudes=%d" % (name, cum[-1] / 1000, len(pts), len(ele)))
        for at in range(0, len(text), 3000): print("MAPD %s %s" % (name, text[at:at + 3000]))
    except Exception as e:
        print("MAP road %s failed: %s" % (name, type(e).__name__), getattr(e, "code", ""))
    time.sleep(2)
