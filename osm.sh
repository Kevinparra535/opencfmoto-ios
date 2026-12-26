enc() { python3 -c 'import urllib.parse,sys;print(urllib.parse.quote_plus(sys.argv[1]))' "$1"; }
for q in "EDS Guaduas" "EDS Villeta" "Terpel Villeta" "Terpel" "gasolinera" "estación de servicio" "Guatavita" "Mirador La Calera" "Represa del Sisga" "Alto del Vino" "Vereda El Eden Guaduas" "restaurante Guaduas"; do
  echo "== photon «$q»"; curl -s -m 15 "https://photon.komoot.io/api/?q=$(enc "$q")&lat=4.66&lon=-74.09&limit=8&location_bias_scale=0.2&lang=default" -A "search-probe" | python3 -c 'import json,sys
for f in json.load(sys.stdin)["features"]:
  p=f["properties"]; print("  ",p.get("name"),"|",p.get("osm_key"),p.get("osm_value"),"|",p.get("city"),p.get("county"),p.get("state"),p.get("country"),f["geometry"]["coordinates"])'
  sleep 1
done
echo "== overpass fuel 10 km around Guaduas"; time curl -s -m 40 https://overpass-api.de/api/interpreter -A "search-probe" --data-urlencode 'data=[out:json][timeout:25];(node["amenity"="fuel"](around:10000,5.07,-74.60);way["amenity"="fuel"](around:10000,5.07,-74.60););out center 60;' | python3 -c 'import json,sys
for e in json.load(sys.stdin)["elements"]: print("  ",e["tags"].get("name"),e["tags"].get("brand"))'
