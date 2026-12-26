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
print(call("https://overpass-api.de/api/status")[1].decode()[:400].replace("\n"," | "))
ov("around 1.5 km step",around(sample(1500))); time.sleep(2)
for km in (10,25):
    q,n=boxes(km); b=ov(f"{n} boxes of {km} km",q); time.sleep(2)
    try:
        el=json.loads(b)["elements"]; P=[(e.get("lat") or e["center"]["lat"],e.get("lon") or e["center"]["lon"]) for e in el]; S=sample(300)
        print("   beside the road:",sum(1 for p in P if min(d(p,q) for q in S)<=2000))
    except Exception as e: print("   ",e)
ov("around again",around(sample(1500))); time.sleep(2)
print(call("https://overpass-api.de/api/status")[1].decode()[:400].replace("\n"," | "))
for i in range(6): ov(f"burst {i+1}",f'[out:json][timeout:25];(node["amenity"="fuel"](around:8000,5.0{i},-74.47);way["amenity"="fuel"](around:8000,5.0{i},-74.47););out center 60;')
print(call("https://overpass-api.de/api/status")[1].decode()[:500].replace("\n"," | "))
def ph(name,path):
    c,b,s,_=call("https://photon.komoot.io/"+path,timeout=25)
    try: f=json.loads(b)["features"]; r=" | ".join(f"{x['properties'].get('name')} <{x['properties'].get('osm_value')}> {x['properties'].get('city') or x['properties'].get('county')}" for x in f[:8]); n=len(f)
    except Exception: n="-"; r=b[:200].decode(errors="replace")
    print(f"PH {name}: {c} {s:.1f}s n={n}: {r}",flush=True); time.sleep(.4)
Q=urllib.parse.quote_plus; bias="&lat=4.61&lon=-74.06"
for t in ("Embalse del Neusa","Neusa","Represa del Neusa"): ph(t,f"api/?q={Q(t)}&limit=12{bias}")
ph("Villeta + fuel tag",f"api/?q=Villeta&osm_tag=amenity:fuel&limit=30{bias}")
ph("Honda + fuel tag",f"api/?q=Honda&osm_tag=amenity:fuel&limit=30{bias}")
ph("Villa de Leyva + hotel tag",f"api/?q={Q('Villa de Leyva')}&osm_tag=tourism:hotel&limit=30{bias}")
ph("reverse fuel Villeta 8 km","reverse?lat=5.012&lon=-74.471&osm_tag=amenity:fuel&radius=8&limit=40")
ph("reverse fuel Honda 15 km","reverse?lat=5.204&lon=-74.742&osm_tag=amenity:fuel&radius=15&limit=40")
for t in ("Embalse del Neusa",):
    c,b,s,_=call(f"https://nominatim.openstreetmap.org/search?format=jsonv2&limit=8&q={Q(t)}"); 
    print("NO",t,c,f"{s:.1f}s",[ (x['name'],x['type']) for x in json.loads(b)] if c==200 else b[:200])
