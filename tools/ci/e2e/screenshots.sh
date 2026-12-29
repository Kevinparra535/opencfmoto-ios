#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-or-later
# Screenshot every app screen in the booted simulator with the demo services + demo content
# (`-demo -demoSeed -uiScreen <name>`, App/Sources/Services/AppLaunchOptions.swift).
#
# usage: screenshots.sh <udid> <bundle id> <out dir>
# Writes <out>/screens/<name>.png (long side scaled to 1400 px) and <out>/screens/status.tsv
# (name, launch result, whether the app was still running when the screenshot was taken).

UDID=$1
BUNDLE=$2
OUT=$3
DIR="$OUT/screens"
mkdir -p "$DIR/logs"
STATUS="$DIR/status.tsv"
printf "screen\tlaunch\talive\tseconds\n" > "$STATUS"

# shoot <name> <wait seconds> <app arguments…>
shoot() {
  local name=$1 wait=$2
  shift 2
  local t0 out pid alive
  t0=$(date +%s)
  out=$(xcrun simctl launch --terminate-running-process --stdout="$DIR/logs/$name.out" --stderr="$DIR/logs/$name.err" \
        "$UDID" "$BUNDLE" "$@" 2>&1)
  if [ $? -ne 0 ]; then
    echo "::warning title=screenshot $name::launch failed: $out"
    printf "%s\tlaunch-failed\tno\t0\n" "$name" >> "$STATUS"
    return 0
  fi
  pid=${out##*: }
  sleep "$wait"
  if kill -0 "$pid" 2>/dev/null; then alive=yes; else alive=no; fi
  xcrun simctl io "$UDID" screenshot --type=png "$DIR/$name.png" > /dev/null 2>&1 \
    || echo "::warning title=screenshot $name::simctl io screenshot failed"
  [ "$alive" = yes ] || echo "::warning title=screenshot $name::the app was not running any more after ${wait}s (crash?) — see screens/logs/$name.err"
  printf "%s\tok\t%s\t%s\n" "$name" "$alive" "$(( $(date +%s) - t0 ))" >> "$STATUS"
}

DEMO=(-demo -demoSeed)
# Warm-up launch (first launch after install is slow), not kept.
shoot _warmup 8 "${DEMO[@]}"
rm -f "$DIR/_warmup.png"

shoot home 5 "${DEMO[@]}"
shoot dash 9 "${DEMO[@]}" -uiScreen dash
# Apple Music on the dash: the Dash view with the Music sheet open (fake Music app of -demoSeed).
# The sheet closes itself after 10 s without dash input while the bike moves (contract §3.7; the
# demo GPS rides), so -uiDashSheet taps it open again every 3 s; no map tiles show under it.
shoot dash_music 7 "${DEMO[@]}" -uiScreen dash -uiDashSheet music
shoot navigate 9 "${DEMO[@]}" -uiScreen navigate
for s in trips settings controls logs garage about mirror onboarding scan ride; do
  shoot "$s" 5 "${DEMO[@]}" -uiScreen "$s"
done
# A bike that only sends ★, with the sound on headphones: what the Controls screen says (issues #1 and #3).
shoot controls_star 5 "${DEMO[@]}" -uiScreen controlsstar
shoot es_controls_star 5 "${DEMO[@]}" -uiScreen controlsstar -AppleLanguages "(es)" -AppleLocale es_CO
shoot controls_starhint 5 "${DEMO[@]}" -uiScreen controlsstar -uiSettingsAnchor tester
shoot es_controls_starhint 5 "${DEMO[@]}" -uiScreen controlsstar -uiSettingsAnchor tester -AppleLanguages "(es)" -AppleLocale es_CO
# Fuel MVP «Combustible» (-demoFuel ok|low|aged|setup; the fuel sheets refuse to open while moving, so
# -uiScreen fuel / refuel / fuelpicker / fueledit / fuellevel imply -demoStill: the demo GPS player is not
# started). On Home the demo GPS reports only while something needs it (a session, a route, the Map), so
# `home` shows the card unlocked; -uiScreen fuelmoving turns the location preview on: the 45 km/h demo ride
# then shows the moving lock («Detente para registrar la carga»).
shoot fuel 6 "${DEMO[@]}" -uiScreen fuel
shoot es_fuel 6 "${DEMO[@]}" -uiScreen fuel -AppleLanguages "(es)" -AppleLocale es_ES
# The Garage with two bikes, going with a passenger and luggage, and the list of bikes (docs/spec/rutas.md «Cómo vas»).
shoot es_garage 6 "${DEMO[@]}" -uiScreen garageload -AppleLanguages "(es)" -AppleLocale es_ES
shoot es_garage_bikes 5 "${DEMO[@]}" -uiScreen garagebikes -AppleLanguages "(es)" -AppleLocale es_ES
# «Autonomía y gasolina»: half a tank, extra, what the bike shows, and the demo's Bluetooth adapter.
shoot garage_range 5 "${DEMO[@]}" -uiScreen garagerange
shoot es_garage_range 5 "${DEMO[@]}" -uiScreen garagerange -AppleLanguages "(es)" -AppleLocale es_CO
shoot es_garage_adapter 6 "${DEMO[@]}" -uiScreen garageadapter -AppleLanguages "(es)" -AppleLocale es_CO
shoot es_fuel_reading 5 "${DEMO[@]}" -uiScreen fuelreading -AppleLanguages "(es)" -AppleLocale es_CO
shoot refuel 5 "${DEMO[@]}" -uiScreen refuel
shoot es_refuel 5 "${DEMO[@]}" -uiScreen refuel -AppleLanguages "(es)" -AppleLocale es_ES
shoot fuel_picker 5 "${DEMO[@]}" -demoFuel setup -uiScreen fuelpicker
shoot es_fuel_picker 5 "${DEMO[@]}" -demoFuel setup -uiScreen fuelpicker -AppleLanguages "(es)" -AppleLocale es_ES
shoot home_fuel_setup 5 "${DEMO[@]}" -demoFuel setup -demoStill
shoot es_home_fuel_low 5 "${DEMO[@]}" -demoFuel low -demoStill -AppleLanguages "(es)" -AppleLocale es_ES
shoot es_home_fuel_aged 5 "${DEMO[@]}" -demoFuel aged -demoStill -AppleLanguages "(es)" -AppleLocale es_ES
shoot home_fuel_moving 6 "${DEMO[@]}" -demoFuel ok -uiScreen fuelmoving
shoot es_home_fuel_moving 6 "${DEMO[@]}" -demoFuel ok -uiScreen fuelmoving -AppleLanguages "(es)" -AppleLocale es_ES
shoot fuel_edit 5 "${DEMO[@]}" -uiScreen fueledit
shoot es_fuel_edit 5 "${DEMO[@]}" -uiScreen fueledit -AppleLanguages "(es)" -AppleLocale es_ES
shoot es_fuel_level 5 "${DEMO[@]}" -uiScreen fuellevel -AppleLanguages "(es)" -AppleLocale es_ES
shoot route_verdict 12 "${DEMO[@]}" -uiScreen routeverdict
shoot es_route_verdict 12 "${DEMO[@]}" -uiScreen routeverdict -AppleLanguages "(es)" -AppleLocale es_ES
# The riskier fuel states (Home card: reserve, «¿Cargaste gasolina?», no refuel yet, a partial without litres,
# aged by a gap / no GPS), the Garage section without a profile, the gallon default of es_CO («Por galón»), an
# accessibility text size, and the route verdict on reserve («Necesitas cargar gasolina en el camino»).
for m in reserve check norefuel partial gap nogps; do
  shoot "es_home_fuel_$m" 5 "${DEMO[@]}" -demoFuel "$m" -demoStill -AppleLanguages "(es)" -AppleLocale es_ES
done
shoot home_fuel_reserve 5 "${DEMO[@]}" -demoFuel reserve -demoStill
shoot es_fuel_setup 6 "${DEMO[@]}" -demoFuel setup -uiScreen fuel -AppleLanguages "(es)" -AppleLocale es_ES
shoot es_co_refuel 5 "${DEMO[@]}" -uiScreen refuel -AppleLanguages "(es)" -AppleLocale es_CO
shoot es_co_fuel_picker 5 "${DEMO[@]}" -demoFuel setup -uiScreen fuelpicker -AppleLanguages "(es)" -AppleLocale es_CO
AX=(-UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityL)
shoot es_home_fuel_low_ax 5 "${DEMO[@]}" -demoFuel low -demoStill "${AX[@]}" -AppleLanguages "(es)" -AppleLocale es_ES
shoot es_fuel_picker_ax 5 "${DEMO[@]}" -demoFuel setup -uiScreen fuelpicker "${AX[@]}" -AppleLanguages "(es)" -AppleLocale es_ES
shoot es_garage_range_ax 5 "${DEMO[@]}" -uiScreen garagerange "${AX[@]}" -AppleLanguages "(es)" -AppleLocale es_CO
shoot es_garage_ax 6 "${DEMO[@]}" -uiScreen garageload "${AX[@]}" -AppleLanguages "(es)" -AppleLocale es_ES
shoot es_route_verdict_reserve 12 "${DEMO[@]}" -demoFuel reserve -uiScreen routeverdict -AppleLanguages "(es)" -AppleLocale es_ES
# An opened GPX track shown as a preview over a running route (UI/UX P0, UX-17).
shoot gpx_preview 9 "${DEMO[@]}" -uiScreen gpx
shoot es_gpx_preview 9 "${DEMO[@]}" -uiScreen gpx -AppleLanguages "(es)" -AppleLocale es_ES
shoot pocket_offer 5 "${DEMO[@]}" -uiScreen pocketOffer
shoot es_pocket_offer 5 "${DEMO[@]}" -uiScreen pocketOffer -AppleLanguages "(es)" -AppleLocale es_ES
# Settings scrolled to "Apple Music on the dash" (the -demoSeed fake Music app: on, access allowed).
shoot settings_music 5 "${DEMO[@]}" -uiScreen settings -uiSettingsAnchor music
shoot dash_landscape_raw 9 "${DEMO[@]}" -uiScreen dash -uiOrientation landscape
shoot es_home 5 "${DEMO[@]}" -AppleLanguages "(es)" -AppleLocale es_ES
shoot es_settings 5 "${DEMO[@]}" -uiScreen settings -AppleLanguages "(es)" -AppleLocale es_ES
shoot es_settings_music 5 "${DEMO[@]}" -uiScreen settings -uiSettingsAnchor music -AppleLanguages "(es)" -AppleLocale es_ES
shoot es_dash 9 "${DEMO[@]}" -uiScreen dash -AppleLanguages "(es)" -AppleLocale es_ES
shoot es_dash_music 7 "${DEMO[@]}" -uiScreen dash -uiDashSheet music -AppleLanguages "(es)" -AppleLocale es_ES
# Home's moments (docs/spec/app-features.md §16), in the design's order, then a few in English.
ES=(-AppleLanguages "(es)" -AppleLocale es_ES)
for m in linked mirroring joining failed waiting firsttime search mode help; do
  shoot "es_home_$m" 7 "${DEMO[@]}" -uiScreen "home$m" "${ES[@]}"
done
for m in destination riding guided; do
  shoot "es_home_$m" 14 "${DEMO[@]}" -uiScreen "home$m" "${ES[@]}"
done
# «Cargué» shows once the demo rider has stood still for a while.
for m in paused arrived; do
  shoot "es_home_$m" 27 "${DEMO[@]}" -uiScreen "home$m" "${ES[@]}"
done
shoot es_home_low 9 "${DEMO[@]}" -demoFuel low "${ES[@]}"
shoot home_destination 14 "${DEMO[@]}" -uiScreen homedestination
shoot home_linked 7 "${DEMO[@]}" -uiScreen homelinked
shoot home_riding 14 "${DEMO[@]}" -uiScreen homeriding
# The largest text sizes: nothing cut, nothing on top of something else.
for m in ready linked; do shoot "es_home_${m}_ax" 7 "${DEMO[@]}" -uiScreen "home$m" "${AX[@]}" "${ES[@]}"; done
for m in destination riding; do shoot "es_home_${m}_ax" 14 "${DEMO[@]}" -uiScreen "home$m" "${AX[@]}" "${ES[@]}"; done
shoot es_home_landscape_raw 7 "${DEMO[@]}" -uiScreen homeready -uiOrientation landscape "${ES[@]}"
# A place with its photo (docs/spec/rutas.md §12): its card on Home, its page, and the page of one nobody wrote about.
for p in card photo plain; do shoot "es_place_$p" 14 "${DEMO[@]}" -uiScreen "place$p" "${ES[@]}"; done
shoot es_place_photo_ax 14 "${DEMO[@]}" -uiScreen placephoto "${AX[@]}" "${ES[@]}"
shoot place_photo 14 "${DEMO[@]}" -uiScreen placephoto
shoot es_place_landscape_raw 14 "${DEMO[@]}" -uiScreen placephoto -uiOrientation landscape "${ES[@]}"
# «Copia en iCloud» (§13): as it comes, turned on, and on a new phone with the copy of the old one. The iCloud is in memory.
for p in off on found; do shoot "es_cloud_$p" 14 "${DEMO[@]}" -uiScreen "cloud$p" "${ES[@]}"; done
shoot es_cloud_found_ax 14 "${DEMO[@]}" -uiScreen cloudfound "${AX[@]}" "${ES[@]}"
shoot cloud_found 14 "${DEMO[@]}" -uiScreen cloudfound
# «Mis rutas» (docs/spec/rutas.md) with the demo's plans, their roads and their sky made up: the list, a new plan, the
# plan, the planner before and after the best order, a stop, the start, touching the map, its sheets, and what a search
# finds along the road, in a town, and when it finds nothing.
for p in "" new empty detail edit stop start touch road noway nowayedit date place search town nothing; do
  shoot "es_plans${p:+_$p}" 8 "${DEMO[@]}" -uiScreen "plans$p" "${ES[@]}"
done
shoot es_plans_order 6 "${DEMO[@]}" -uiScreen plansorder "${ES[@]}"
shoot es_home_today 10 "${DEMO[@]}" -uiScreen hometoday "${ES[@]}"
shoot home_today 10 "${DEMO[@]}" -uiScreen hometoday
for p in "" detail edit road; do shoot "plans${p:+_$p}" 8 "${DEMO[@]}" -uiScreen "plans$p"; done
for p in "" detail edit stop road; do shoot "es_plans${p:+_$p}_ax" 8 "${DEMO[@]}" -uiScreen "plans$p" "${AX[@]}" "${ES[@]}"; done
# Sharing a plan: its code, a route that came from another phone, and one that came damaged.
for p in share received receivedbad; do shoot "es_plans_$p" 10 "${DEMO[@]}" -uiScreen "plans$p" "${ES[@]}"; done
for p in share received; do
  shoot "plans_$p" 10 "${DEMO[@]}" -uiScreen "plans$p"
  shoot "es_plans_${p}_ax" 10 "${DEMO[@]}" -uiScreen "plans$p" "${AX[@]}" "${ES[@]}"
done
# «Rodada»: the bikes, the refuels before and after they are in the route, nobody yet, a stretch without a station, and
# «Sumar una moto»: a card just read, by hand, and the rider's own.
for p in party partyused partyempty partygap partyadd partyhand partymine; do shoot "es_plans_$p" 9 "${DEMO[@]}" -uiScreen "plans$p" "${ES[@]}"; done
for p in party partyadd partymine; do shoot "plans_$p" 9 "${DEMO[@]}" -uiScreen "plans$p"; done
for p in party partyhand partymine; do shoot "es_plans_${p}_ax" 9 "${DEMO[@]}" -uiScreen "plans$p" "${AX[@]}" "${ES[@]}"; done
# The code as the screen shows it, mark and all, is read back.
xcrun swift "$(dirname "$0")/read_code.swift" "$DIR"/{es_plans_share,plans_share,es_plans_share_ax,es_plans_partymine,plans_partymine}.png > "$DIR/codes.tsv" 2> "$DIR/logs/read_code.err" \
  || echo "::warning title=shared code::the code on the screen could not be read — see screens/codes.tsv"
cat "$DIR/codes.tsv"
# A trip of three days: «Varios días», the planner, its page, the list, one of its nights and other places for it.
for p in days daysplan daysdetail dayslist daysleep daysnight; do shoot "es_plans_$p" 9 "${DEMO[@]}" -uiScreen "plans$p" "${ES[@]}"; done
for p in days daysdetail; do
  shoot "plans_$p" 9 "${DEMO[@]}" -uiScreen "plans$p"
  shoot "es_plans_${p}_ax" 9 "${DEMO[@]}" -uiScreen "plans$p" "${AX[@]}" "${ES[@]}"
done
shoot es_plans_edit_landscape_raw 8 "${DEMO[@]}" -uiScreen plansedit -uiOrientation landscape "${ES[@]}"
# The landscape deck (docs/spec/deck.md): «Mapa», «Ruta» without a route, and a route preview to answer.
# The deck turns the interface to landscape right itself; -uiOrientation does it first (same side).
shoot deck_raw 7 "${DEMO[@]}" -uiScreen deck -uiOrientation landscape
shoot es_deck_raw 7 "${DEMO[@]}" -uiScreen deck -uiOrientation landscape -AppleLanguages "(es)" -AppleLocale es_ES
shoot es_deck_route_raw 7 "${DEMO[@]}" -uiScreen deckroute -uiOrientation landscape -AppleLanguages "(es)" -AppleLocale es_ES
shoot es_deck_preview_raw 12 "${DEMO[@]}" -uiScreen deckpreview -uiOrientation landscape -AppleLanguages "(es)" -AppleLocale es_ES
shoot es_deck_music_raw 8 "${DEMO[@]}" -uiScreen deckmusic -uiOrientation landscape -AppleLanguages "(es)" -AppleLocale es_ES
# Riding to «Monserrate» with the demo sky: «Ruta» (the profile) and «Lugares» over it.
shoot es_deck_ride_raw 14 "${DEMO[@]}" -uiScreen deckride -uiOrientation landscape -AppleLanguages "(es)" -AppleLocale es_ES
shoot es_deck_places_raw 14 "${DEMO[@]}" -uiScreen deckplaces -uiOrientation landscape -AppleLanguages "(es)" -AppleLocale es_ES
# A favourite picked on that ride: a stop on the way, or the new destination.
shoot es_deck_stop_raw 20 "${DEMO[@]}" -uiScreen deckstop -uiOrientation landscape -AppleLanguages "(es)" -AppleLocale es_ES
# The Sunday loop being ridden: the road ahead with its stops, «Tus paradas», «En la parada», and a stop ridden past.
shoot es_deck_ahead_raw 18 "${DEMO[@]}" -uiScreen deckahead -uiOrientation landscape "${ES[@]}"
shoot es_deck_stops_raw 36 "${DEMO[@]}" -uiScreen deckstops -uiOrientation landscape "${ES[@]}"
shoot es_deck_stay_raw 22 "${DEMO[@]}" -uiScreen deckstay -uiOrientation landscape "${ES[@]}"
shoot es_deck_missed_raw 16 "${DEMO[@]}" -uiScreen deckmissed -uiOrientation landscape "${ES[@]}"
shoot deck_ahead_raw 18 "${DEMO[@]}" -uiScreen deckahead -uiOrientation landscape
shoot deck_stay_raw 22 "${DEMO[@]}" -uiScreen deckstay -uiOrientation landscape
# The profile on the dash, as the bike gets it (800 × 384, saved by the app): with the demo song, and without music.
dash_route() {
  local prefix=$1 data
  shift
  shoot "${prefix}dash_route_raw" 20 "${DEMO[@]}" -uiScreen dashroute -uiOrientation landscape "$@"
  data=$(xcrun simctl get_app_container "$UDID" "$BUNDLE" data 2>/dev/null)
  for f in dash-route dash-route-music; do
    if [ -f "$data/Documents/$f.png" ]; then
      mv "$data/Documents/$f.png" "$DIR/${prefix}bike_${f//-/_}.png"
    else
      echo "::warning title=screenshot ${prefix}$f::the app saved no picture of the dash"
    fi
  done
}
dash_route ""
dash_route es_ "${ES[@]}"
xcrun simctl terminate "$UDID" "$BUNDLE" > /dev/null 2>&1 || true

# The Simulator framebuffer stays portrait: the landscape-right interface is drawn rotated 90°
# clockwise, so rotate the shot back by 270°.
for raw in "$DIR"/*_raw.png; do
  [ -f "$raw" ] || continue
  shot="${raw%_raw.png}.png"
  mv "$raw" "$shot" && sips -r 270 "$shot" > /dev/null
done

# Keep the artifact branch small: long side 1400 px.
for f in "$DIR"/*.png; do
  case "$f" in */bike_* | */es_bike_*) continue ;; esac # the dash's own 800 × 384 stays as it is
  [ -f "$f" ] && sips -Z 1400 "$f" > /dev/null 2>&1
done
# SwiftUI's own warning that a view reads what depends on it: such a view can stay with old values on screen.
grep -c "AttributeGraph: cycle" "$DIR"/logs/*.err 2>/dev/null | sed 's|.*/||; s|\.err:|\t|' > "$DIR/cycles.tsv" || true
# Launch logs: keep only the tails.
for f in "$DIR"/logs/*; do
  [ -f "$f" ] || continue
  tail -n 80 "$f" > "$f.tail" && mv "$f.tail" "$f"
  [ -s "$f" ] || rm -f "$f"
done
cat "$STATUS"
