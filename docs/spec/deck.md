# The deck: the phone as a landscape companion screen

iOS addition (step 1). The phone mounted on the bike becomes a second screen with big buttons, like a
stream deck: the rider picks what the **dash** shows and answers what it asks, with one tap and no
typing. The dash keeps its own handlebar controls; the deck only adds a second way to drive the same
dash UI.

Step 2, «Un solo ser» (the ecosystem): the deck and the dash act as one thing. The deck shows the same
subject as the dash in more depth, each command sparks an amber thread on both screens, and the road
ahead (rain, cold, altitude) reaches the dash only when it matters.

Code: `Packages/OpenCfMotoKit/Sources/OpenCfMotoAppModel/Deck/DeckModel.swift` (what the deck shows and
does, Linux-tested in `DeckModelTests`), `Deck/EcoModel.swift` (the road ahead, the thread, the profile,
the lyrics, the pause; `EcoModelTests`), `OpenCfMotoCore/Dash/DashEco.swift` (what the dash draws for it;
`DashEcoTests`, snapshots `docs/screenshots/dash/eco-*.png`), `App/Sources/UI/Deck/` (the SwiftUI screen,
the living panel, labels, orientation).

## When it is on screen

- A full-screen cover, like «Modo bolsillo», and never both: `RideModel.enterDeck()` turns pocket mode
  off and `enterRideMode()` turns the deck off. One root cover shows one or the other (`RootCover`).
- The screen stays awake while the deck is up (the idle timer is off, as in pocket mode). Locking the
  phone still works and the dash stays live through the background encoder, exactly as before.
- **Landscape only**: while the deck is up the app allows only landscape (`DeckOrientation`, through
  the app delegate), and asks for landscape right if the phone was in portrait. This works with the
  iPhone's rotation lock on. Leaving the deck gives portrait back.
- It opens:
  - by hand from Home («Deck», always there, so it can be tried at home with the Dash view);
  - by itself when the dash goes live (`.connected`) and the interface is already in landscape (a
    mounted phone), instead of the pocket-mode countdown;
  - a Go with the phone in landscape offers nothing (the rider is watching the phone, not pocketing it).
- It closes with «Salir» held 1 s (a bump never closes it), or «Bolsillo» switches to pocket mode.
- System edge swipes are deferred (`defersSystemGestures`): with gloves, Control Center and the home
  gesture need a deliberate second swipe.

## Layout (iPhone 14 Pro Max landscape: 932 × 430 pt)

- **Rail** (92 pt, left): the four tabs **Mapa · Ruta · Música · Gasolina** — what the dash shows —
  then «Bolsillo» and «Salir». The amber pill slides to the chosen tab. While the dash asks something
  or the trip is paused, the tabs wait (dimmed).
- **Living panel** (the middle): a glance strip (link dot, speed, next turn) over the chosen subject
  in more depth — see below.
- **Buttons** (right, ~44 %, 300–460 pt: gloves get the larger share): a 3 × 2 grid (a banner on top while the dash asks something).
  A button may span columns and rows, in half columns (`DeckTile.halfColumns/rows`: two per column, so
  Previous and Next can share a row under a full-width Play); `DeckGridLayout` places them first-fit in
  reading order and never overlaps them. A full-width, one-row button sets its symbol and word side by side. A view without buttons gives the panel the whole width.
- **The thread**: a thin amber line along the top edge, 150/932 of the width in from each side, fading out
  at both ends and breathing (30 % ↔ 95 %, 4 s) — the dash draws the same one at its bottom edge while the
  deck is up. Each command runs a spark along both (260 ms) that lands at the right end (320 ms).
- Black, big type, toggles name their current state («Voz activada» / «Voz silenciada»), disabled
  buttons dimmed, and a button's font shrinks a little rather than split a word («Acercar», «Siguiente»). Motion is short and has a reason (the tab pill, a symbol bounce on each tap, the
  panel's content sliding in, the song card); **Reduce Motion** turns it into plain fades.

## The tabs

| View | On the dash | Living panel | Its buttons |
|------|-------------|--------------|-------------|
| Mapa | closes any sheet and recenters | a north-up map about 2.6× the dash's span: route (done grey, ahead blue, rain as drops), rider, destination, and **the dash's frame in amber** in the middle, turned with a heading-up dash (the map around it follows the dash's zoom; a route preview shows the proposed route). Navigating, a strip at the bottom — destination · distance · time · «llegas 15:40» — opens «Lugares» | **ZOOM** (− and + in one frame, a title and a divider), Rumbo/Norte arriba, Voz, Grabar viaje, **Lugares** («cambiar destino», a quiet amber edge) |
| Ruta, navigating | `DashIntent.routeOverview`: the whole route, north up, **held**; with «Perfil» on, the altitude/temperature profile instead | **Ruta viva**, the whole width (no button grid, no glance strip): ALTITUD (and «sube a 3.120 m») · AHORA (the sky symbol, the temperature, «Nublado · seco») · LLEGADA (the clock time, «128 km · 2 h 18»), with «Lugares» and «En la moto · Perfil/Mapa» beside them; the profile (below); three cards — LLUVIA, LO MÁS FRÍO, LO MÁS CÁLIDO (without a forecast: LO MÁS ALTO); the Open-Meteo credit | in the panel: **Lugares**, **En la moto** (the profile on the dash; enabled with a stored profile) |
| Ruta, no route | nothing on the dash | «Sin ruta» | Ir a casa + five favourites (a preview each) |
| Música | opens the dash's Music sheet | the cover (the same image the dash shows), title, artist, progress; **stopped** (under 2 km/h for 3 s), the song's own lyrics, the line being sung large and amber | Reproducir/Pausa across the top (the biggest target), Anterior and Siguiente under it, half a row each |
| Gasolina | nothing (the dash keeps the map) | the refuel flow's stage (app-features §15.10.1): the station, how far, «sobre la ruta · desvío 200 m», and a line from the rider to the station, the reserve and the destination; or the margin to arrive. At the pump, after leaving it, the ¼ ½ ¾ picker, the options and the confirmation take the whole deck | by stage: **Ir a cargar** (big, breathing while offered) · Ahora no · Opciones · Tanque lleno; with the stop: Tanque lleno · Quitar parada; at the last chance «Tengo gasolina» instead of «Ahora no» |

### Ruta viva: the profile (design «Deck · Ruta viva», 932 × 430)

`RouteProfileChart` (Core) lays it out for both screens — the dash draws the same chart with its own
renderer — and the deck paints it in layers:

- dashed altitude levels (round steps, one or two) with their labels; the wet stretch ahead as a blue band;
- the area under the line in the temperature colours (fading to black at the bottom), and **the line
  itself coloured by the temperature expected when the rider gets there**, drawn in on entry
  (1.8 s, cubic-bezier .3 0 .2 1);
- what is behind the rider dimmed; drops falling in the wet band (eight per 49 pt, 1.1 s each); a chip
  «14:40» at the start of the rain;
- the coldest and the warmest points ahead as pills («7°» blue, «26°» orange — the warm one only when at
  least 2° warmer) on a ring; the refuel pick as a pump ring; a flag at the end;
- the rider: a line down, the «Tú» pill, a dot breathing every 2 s (×3.4, fading);
- the clock times under it: now (white), the coldest / warmest / refuel times, the arrival.

The three cards rise one after the other (0.6 s, delays 0.2 / 0.3 / 0.4 s). **Reduce Motion**: no
draw-in, still drops, no pulse, no rise.

### Lo que viene: a trip with stops (designs «DeckViene», «DeckParadas», «DeckEnParada»)

- **«Ruta» with stops ahead**: the header is the next stop's — PRÓXIMA PARADA («42 km», the name, «20 min»), LLEGAS (the
  hour, «sales 10:34»), A CASA or LLEGADA — with the profile's switch (only its symbol) and **Paradas**. On the profile the
  stops carry their number and their hour, and the sharp curves are drawn in coral. The three cards are what the road does
  next: the climb, the descent and the curves ahead, each once and the nearest first; the weather's cards fill the places
  left (`EcoModel.roadCards`). Without altitude the curves still show.
- **«Tus paradas»** (`DeckTripStops`): the ones done, passed or skipped, where the rider is («Aquí», which goes back to «En
  la parada») and the ones ahead. Stopped, a stop is dragged by its handle (or moved with VoiceOver's actions) and the
  route is asked again; riding, the order is locked. **Mejor orden** compares the orders with the router's times and
  says how much it saves, or «Es el mejor orden» when nothing moves. With no signal it goes by straight lines: it may still
  change the order (without a saving), and when it finds nothing better it says «Sin señal para comparar». The refuel flow's
  station, and the stops before it, never move. **Saltar la siguiente**, **Terminar aquí** (it asks on the dash). Under them, when
  the trip ends, what is left, and the fuel: «te sobran», «tanqueas en» or that it is not enough.
- **«En la parada»** (`DeckStay`), once the rider stands at a stop: the time left in a ring, the note of the plan, what the
  leg to the next stop brings (dry or rain at an hour, how much it climbs or drops, whether there is fuel there), **10 min
  más** and **Seguir ahora**. Past the time it counts «+12» and the arrival moves. Without a time in the plan it counts how
  long the rider has been there. Any other tab puts it away for that stop; «Aquí» brings it back.
- **«¿Volvemos a…?»**: a stop ridden past, over the map: **Volver** or **Seguir** (navigation-dash.md §17.3).
- **Reduce Motion**: the ring does not draw in, the numbers do not roll, the rows do not slide.

## Lugares (change where the ride goes)

«Lugares» (on «Mapa», on «Ruta» and from the map's trip strip) takes the panel and the buttons:

- **Left, the trip now**: CAMINO A · the destination; FALTAN / TIEMPO / LLEGAS; the road's shape (the
  altitude line in amber, the rider on it, «Punto más alto 2.940 m a 21 km · 9 °C»); **Recalcular** and
  **Terminar ruta** (caution: it asks on the dash). Without a route: «¿A dónde?».
- **Right, the places**: «Cerrar»; Casa and up to six favourites; **Cerca de ti** — Gasolina, Comida, Café:
  one tap searches around the rider (`NavigationModel.searchNearby`) and lists up to six results, with
  «Atrás» to the saved list; **Recientes** — the last three places gone to that are not home or a
  favourite (never «Recorrido libre» or a GPX track).
- Each place shows how far it is in a straight line from the rider and **opens the dash's route preview**
  (Go / Otra ruta / Cancelar), as the bike's own menu does: nothing changes until Go.
- **Navigating to somewhere else, a place is a choice** (`NavigationSession.previewStop`): the session routes
  the trip through it and straight to it at once, and the deck shows the place, «12 km · 18 min desde aquí»
  and two rows — **Como parada** («luego sigue a Mirador del Alto · llegada 15:58 · +18 min») and **Como
  destino** («deja Mirador del Alto · llegada 15:08») — with **Añadir parada** (the big button),
  **Cambiar destino** and **Cancelar**. A row shows that trip on the dash (the stop as an amber ring, the
  destination pin beyond it). Añadir parada keeps the destination, so the dash's Go takes it without the
  change card; Cambiar destino asks on the dash first, like any change of route. The dash's own Go adds the
  stop or changes the destination, whichever it shows.
- **Up to eight stops** (`NavigationSession.maxStops`): a new one goes where it lengthens the trip least
  (`NavigationSession.insertStop`, straight lines between the rider, the stops in order and the destination);
  the preview already routes through all of them in that order (`StopChoice.stops`). With eight, a place can
  only be the new destination. Every reroute passes through the stops left (`RouteOrchestrator.route(…,
  vias:)`; offline, the straight line bends through them). Within 50 m the next one is reached — «Llegaste a
  Café La Curva. Seguimos a Laguna Verde» (the next stop, else the destination) — and dropped; ridden past
  (40 m beyond it along the route, counted in riding order) it is dropped quietly. The refuel flow's station
  joins them the same way and replaces only an earlier station (`setStop`); «Quitar parada» there drops only
  the station. On the left of «Lugares», the stops in order replace the road's shape: the next one amber, each
  with a 52 pt «×» (`DeckAction.removeStop`; the route is asked again through the others). The phone's route
  card lists them too, and a search pick while navigating is the same stop-or-destination preview. They are
  saved with the trip (`ActiveTrip.stops`; a file with only `stop` still reads) and come back on «Retomar
  ruta»; ending the trip or changing the destination forgets them. Logs say «stop reached/passed (2 left)»,
  never the place.
- A rail tab, a place, Recalcular, Terminar ruta or Cerrar closes it (a pending nearby search is cleared).
- Logs name a row by its slot only: «favorite 2», «recent 1», «result 3», «nearby 1».

The rail follows the dash: the Music sheet closing by itself, or a recenter from the handlebar,
puts «Mapa» back (`DeckModel.view` reconciles the rider's pick with `DashUIState`); «Ruta» stays while
the profile is on the dash; any other tab puts the map back on the dash.

## The road ahead (route sky)

When a trip with a route starts, the trip pack asks Open-Meteo once for the altitude (≤ 100 points, every
≥ 500 m) and the hourly weather (≤ 40 points, every ≥ 10 km) along it, with coordinates rounded to 3
decimals, and saves the answer with the pack (`RouteSky`). On the way nothing is asked: `RouteSkyReader`
reads the stored sky again as the rider moves (every snapshot, and every 30 s for the hours): the
altitude here, the temperature now, the first rain ahead (where, when, how long, how strong), the
coldest, warmest and highest points ahead, and the profile.

On the dash (`DashEco`), only what helps:

- **Rain ahead** (within 30 km, or here): a card at the bottom right — «LLUVIA ADELANTE · 8 km · Lluvia
  · 08:33 · 40 min · luego 7° en el alto» — that slides in and after 12 s folds into a chip (a drop and
  the distance); the wet stretch is drawn as light drops over the route. Out of the way of the turn
  card, the metrics, the speed, the buttons and the map credit: it ends 8 dp above whatever is right under
  it (`DashEcoDraw.cardBottom`), so a credit or a card on the left does not lift it. On the CFDL16 none of
  the cards goes under the dash's own media pill (`DashLayout.dashMediaPill`).
- **The song card**: when a deck skip changes the song, a card unfolds from the top edge for 4 s
  (cover, «DESDE EL DECK», title, artist).
- **The profile** (asked with «Perfil», design «Moto · Perfil de la ruta», 800 × 384): the whole picture,
  black — the compact turn card (arrow 44, «2,4 km» 34, the street) and the limit sign on top; ALTITUD ·
  AHORA (the sky symbol and the temperature) · FRÍO ADELANTE («7° 36 min», in the cold's own colour) at
  64 dp, rising in over 0.5 s; under them the chart the whole width (`RouteProfileChart`, `.dash` style:
  no top row, pills 28 high) — the line and the area in the temperature colours (6-px columns: the dash
  has no gradients), the part ridden dimmed, the wet band with falling drops, the coldest / warmest pills,
  the flag, the rider pulsing every 2 s — and the thread in two halves that breathe (25 % ↔ 90 %, 4 s).
  It shows only while the map has no buttons: one handlebar press brings the map and its buttons back
  for 8 s, then the profile rises in again; never over a sheet, a preview, the arrival card or the hold
  picture. The loops step at 20 fps (at most 20 new pictures a second for the encoder). The refuel pick is
  the map's station marker (a pump in an amber ring), and no temperature pill covers it, the flag or the
  rider; a temperature's ring gives way beside the refuel mark (22 dp) and the flag (16 dp). A word about
  the map's camera («Vista de la ruta · norte arriba») does not show over the profile. On the CFDL16 the
  rider never sits under the dash's own media pill: once the phone has played something since the link
  started (`DashModel.mediaPill`, RideModel asks every 5 s), the rider is at x 322 from the start and the
  road ahead keeps one scale to the end (what is behind is squeezed only when it must). While nothing has
  played there is no pill and the road takes the whole width. It does not jump back when the music stops:
  we cannot see when the dash takes its pill away.
- **The thread** while the deck is up, and its spark on each deck command.

### Micro-animations (design «Movimiento»)

Each one says something; nothing moves for decoration and all of them stop with Reduce Motion.

| | Deck | Dash |
|---|---|---|
| 01 «El toque viaja» | the button sinks to 88 % and flashes amber (120 ms), springs back; the spark runs the thread (260 ms) and lands at its end (320 ms, spring) | the spark crosses the thread (260 ms) and blooms at its end (320 ms) |
| 02 «Canción nueva» | the background takes the cover's colour (about 18 %, 600 ms) | the song card unfolds (380 ms) in the cover's colour (`DashEco.songTint`) |
| 03 «Giro cerca» | from 300 m a 7-pt amber bar on the left edge beats (15 % ↔ 100 %), faster as the turn comes; a light band runs down it when the turn is taken | the turn card's amber ring beats with it, on the same clock (`DashEco.turnBeat`: 1 s, 0.6 s under 150 m, 0.35 s under 60 m); a sweep over the card when taken (450 ms) |
| 04 «Lluvia adelante» | drops on the profile | the blue card slides in (360 ms); the wet stretch is drawn blue |
| 05 «Apagas y enciendes» | the thread all but goes out (6 %); «Retomar» breathes (an amber glow, 4 s) | on resume the route ahead draws itself again from the rider (900 ms, 18 pictures) |

The dash steps every loop at 20 fps; the beat and the redraw rebuild nothing else.

None of it shows while a dash sheet is open; without a deck and with nothing ahead the dash is exactly
as before (the existing snapshots are unchanged).

## A dash without buttons

The map's buttons are on the phone while the deck is up (`DashEco.deckLinked`), so the dash hides them:
the search pill with Circuit / Lap, the column of Recenter, +, −, compass and menu, and the
now-playing tile. The map, the turn card, the trip numbers, the speed chip, the clock, the map credit
and the ecosystem's cards stay. (`DashUIController.Options.deckHidesMapButtonsAfter`, 8 s.)

- **The handlebar still works.** The first press of ★, ◀ ▶ ▲ ▼ or the knob only brings the buttons
  back, with the knob on the usual item (Recenter while navigating): nothing the rider cannot see is
  pressed. They go again 8 s after the last press.
- HOME still opens the menu and the assistant key the search; BACK still cancels a preview.
- A touch (touch dashes) brings them back when it ends: the tap itself only hits what was on screen.
- Cards keep their buttons: the route preview, the arrival card and the confirm card answer at once.
- Without the deck, or with the option off, the map is the same as before.

Snapshots: `docs/screenshots/dash/land-deck-quiet.png`, `land-deck-quiet-nav.png`, `land-deck-peek-nav.png`.

### The map's buttons off (the default)

Settings ▸ Dash ▸ «Map buttons on the dash» (`ios.dash_map_buttons`, global, iOS-only, not in the settings
export; `DashModel.mapButtons`) is **off** unless the rider turns it on. Off, the map never has the pill,
the FAB column or the now-playing tile, with or without the deck: on the road the dash only shows, and
the deck (or the phone) is where search, zoom, the menu and music are touched.

- No press or touch brings them back: ◀ ▶ ▲ ▼ and the knob on the bare map act on nothing; a tap
  where a button used to be opens nothing.
- **★ opens the menu**, on Recenter (issue #3): nothing on the bare map can be selected, and neither the
  default button map nor «★ only» has HOME, so a route could not be ended from the bars. HOME opens it too
  and the assistant key opens the search; BACK on the map shows no buttons afterwards.
- Cards keep their buttons (route preview, arrival, confirm, refuel).
- Over the deck's profile, a press still brings the map back for 8 s, without buttons; the next ★ opens the menu.
- Horizonte's limit sign moves to the safe edge (no FAB lane to keep clear of).
- On, the map behaves as described above (hidden only while the deck is up).

Snapshots: `land-horizon-nobuttons.png`, `land-horizon-nobuttons-free.png`. The E2E harness turns the
buttons on (its touch and music scenarios press them).

## The pause

When the bike is switched off at a stop on the way (`TripContinuityModel`), the deck turns into the
pause screen: how long ago, what is left, the rain ahead (or «Sin lluvia en la ruta»), the cold ahead,
where to refuel, and whether the map is saved for no signal. **Retomar ruta** (big) resumes the
guidance at once (`TripContinuityModel.resumeNow()`), without waiting for the bike's link; «Terminar
ruta» asks on the dash first, as always.

## What the dash asks

While the dash waits for an answer a banner says what it asks and the buttons answer it:

| Dash | Deck buttons |
|------|--------------|
| Route preview | **Ir** (big, enabled once a route is there), Cancelar, Otra ruta |
| Confirm card (`DashUIState.confirmKind`) | **Seguir con la ruta** (big), Sí, terminarla / Sí, cambiarla |
| Arrival card | **Listo** (big), Estacionar aquí |

## Rules

- Every button goes through what the dash itself does: `RideModel.performDashIntent` (so the dash
  shows its feedback toast, and ending or changing a route still asks on the dash first) or
  `NavigationModel` (a favourite opens a preview, never a route by itself).
- A tap on a button that is not on the current page, or is disabled, does nothing (a stale tap from
  the page before can never end a route).
- Logs say `DECK view x` / `DECK <action>`; a favourite is `favorite N`, never a place name. The road
  ahead logs only what happened («rain ahead on the dash», «dash profile on»), never a place, a
  temperature or a song; lyrics log «synced», «plain» or «none».
- Lyrics are the song's own (`MPMediaItem.lyrics`), read on the phone, never looked up online, and shown
  only while stopped.

## Next steps

Auto-open with the rotation lock on (Core Motion), an «al conectar» setting; bike telemetry for the real fuel
level; custom buttons.

The refuel flow lights a dot on «Gasolina» (red when urgent) and turns the deck to it once per station, unless
«Lugares» is open.
