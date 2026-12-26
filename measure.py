import json,math,time,urllib.request,urllib.parse,urllib.error
UA={"User-Agent":"RoadTripProbe/1 (one-off check)","Accept":"application/json"}
def call(url,data=None,timeout=40):
    t=time.time()
    try:
        r=urllib.request.urlopen(urllib.request.Request(url,data=data,headers=UA),timeout=timeout); b=r.read(); c=r.status; h=dict(r.headers)
    except urllib.error.HTTPError as e: b=e.read(); c=e.code; h=dict(e.headers)
    except Exception as e: b=b""; c=type(e).__name__+": "+str(e)[:80]; h={}
    return c,b,time.time()-t,h
OV="https://overpass-api.de/api/interpreter"
def ov(name,q):
    c,b,s,h=call(OV,("data="+urllib.parse.quote_plus(q)).encode())
    n="-"
    try: n=len(json.loads(b)["elements"])
    except Exception: n=b[:160].decode(errors="replace").replace("\n"," ") if c!=200 else "?"
    print(f"OV {name}: {c} {s:.1f}s query {len(q)}B n={n} retry={h.get('Retry-After')}",flush=True); return b
A=(4.6058,-74.0565)
c,b,s,_=call(f"https://router.project-osrm.org/route/v1/driving/{A[1]},{A[0]};-74.742,5.204?overview=full&geometries=geojson")
pts=[(y,x) for x,y in json.loads(b)["routes"][0]["geometry"]["coordinates"]]
def d(a,b): return math.hypot((a[0]-b[0])*111320,(a[1]-b[1])*111320*math.cos(math.radians(a[0])))
L=sum(d(a,b) for a,b in zip(pts,pts[1:])); print(f"road {L/1000:.0f} km {len(pts)} points {s:.1f}s")
def sample(step):
    out=[pts[0]]; acc=0
    for a,b in zip(pts,pts[1:]):
        acc+=d(a,b)
        if acc>=step: out.append(b); acc=0
    return out+[pts[-1]]
def around(line,r=2000,out=300):
    c=",".join(f"{round(a,3)},{round(o,3)}" for a,o in line)
    return f'[out:json][timeout:25];\n(\n  node["amenity"="fuel"](around:{r},{c});\n  way["amenity"="fuel"](around:{r},{c});\n);\nout center {out};'
def boxes(km):
    parts=[];cur=[pts[0]];acc=0
    for a,b in zip(pts,pts[1:]):
        acc+=d(a,b);cur.append(b)
        if acc>=km*1000: parts.append(cur);cur=[b];acc=0
    if len(cur)>1: parts.append(cur)
    q="[out:json][timeout:25];\n(\n"
    for p in parts:
        s,n=min(x[0] for x in p)-.02,max(x[0] for x in p)+.02; w,e=min(x[1] for x in p)-.02,max(x[1] for x in p)+.02
        q+=f'  nwr["amenity"="fuel"]({s:.2f},{w:.2f},{n:.2f},{e:.2f});\n'
    return q+");\nout center 500;",len(parts)
from concurrent.futures import ThreadPoolExecutor
Q=urllib.parse.quote_plus
def photon(t,settle):
    u=f"https://photon.komoot.io/api/?q={Q(t)}&lat=4.61&lon=-74.06&limit={10 if settle else 12}&location_bias_scale={0.12 if settle else 0.2}&lang=default"+("&osm_tag=place:city&osm_tag=place:town&osm_tag=place:municipality" if settle else "")
    c,b,s,h=call(u,timeout=20)
    try: r=" | ".join(f"{x['properties'].get('name')} <{x['properties'].get('osm_value')}>" for x in json.loads(b)["features"][:3])
    except Exception: r=b[:120].decode(errors="replace").replace("\n"," ")
    return f"{'towns' if settle else 'all'} {c} {s:.1f}s {r}"
def nomi(t,extra=""):
    c,b,s,_=call(f"https://nominatim.openstreetmap.org/search?q={Q(t)}&format=jsonv2&addressdetails=1&limit=20&viewbox=-75.66,6.21,-72.46,3.01&bounded=0"+extra)
    try: r=[(x['name'],(x.get('namedetails') or {}).get('name'),x['type']) for x in json.loads(b)][:6]
    except Exception: r=b[:120]
    print("NO",t,extra,c,f"{s:.1f}s",r,flush=True); time.sleep(1.2)
with ThreadPoolExecutor(2) as ex:
    for t in ("Villeta","Terpel","Villa de Leyva","Embalse del Neusa","Parque Simón Bolívar","Embalse del Neusa","La Dorada"):
        a,b=ex.submit(photon,t,False),ex.submit(photon,t,True); print("PH",t,"::",a.result(),"::",b.result(),flush=True); time.sleep(1.5)
nomi("Embalse del Neusa"); nomi("Embalse Neusa"); nomi("Parque Simón Bolívar","&namedetails=1"); nomi("Catedral de Sal","&namedetails=1")
def tag(k,v,out=1000):
    return around(sample(1500),out=out).replace('"amenity"="fuel"',f'"{k}"="{v}"')
for k,v in (("tourism","hotel"),("amenity","restaurant"),("tourism","viewpoint"),("tourism","hotel"),("amenity","cafe"),("amenity","fuel")):
    b=ov(f"road {v}",tag(k,v)); print("    bytes",len(b),flush=True); time.sleep(4)
