# «Mis rutas» — trips prepared before riding

iOS design (no Android counterpart). A plan is where a trip starts, when, up to eight stops in order — each with what it
is for, how long and a note — and whether it comes back. It is prepared with time, at home; on its day Home shows it and
one tap rides it.

This document: the list, the planner, the hours, the fuel check, the best order, ideas, GPX in, Home's «Hoy», riding a
plan, trips of several days (§6), sharing a route (§7), refuelling as a group (§8), the page of a place (§12) and the copy in
iCloud (§13). What the road brings and the stops while riding are in
navigation-dash.md §17 and deck.md «Lo que viene». Not here yet: the group live.

## 1. The plan (`Core/Nav/Plan`)

- `PlannedRoute`: name, start (`here`, `home` as it is on the day, or a place), departure (nil: no date), stops
  (`maxStops = 8` a day, §6), `roundTrip`, what the road keeps off (`avoidHighways`, `avoidTolls`,
  `avoidUnpaved`, `avoidFerries`), `curvy` («Divertida»), `load` (nil: as the bike almost always goes), times ridden, and
  an outline of the last road drawn.
- `PlannedStop`: place, kind (`food, fuel, photo, rest, sleep, other` — told apart by the icon, never by colour), stay in
  minutes, note (280 characters). A new stop takes its kind from the place's category and its stay from the kind.
- **The drawn road is not stored.** It is asked again when the plan opens, and stored whole by the trip pack before
  leaving (navigation-dash.md, «Trip pack»). `PlanOutline` is ≤ 60 points for the picture in the list.
- `PlannedRouteStore`: one JSON file in the app's support folder, replaced atomically; 200 plans at most. Places and
  notes are never logged and are not in the settings export.
- One way, the last stop is the destination and stays last. A round trip ends where it starts.

## 2. What it works out

| | How |
|---|---|
| Hours (`PlanTimeline`) | the legs of the road drawn, plus the stays. Without internet, straight lines × a road factor; the figures carry «~» |
| Fuel (`PlanFuelCheck`) | from one station of the plan to the next and to the end. Today: what is in the tank, when that is trustworthy; another day: a full tank |
| Half a tank (`PlanFuelAdvice`) | the same count down to the point the rider likes to refuel at (app-features.md §15.12). It is advice: «A los 140 km bajas de medio tanque: agrega una gasolinera ahí» |
| Best order (`StopOrder`) | every order of the stops over the OSRM table (straight lines without it). The real road of the winner is then drawn, and it is offered only when it saves 2 min or more. Without internet it is offered with no figures |
| Sky | altitude and forecast at the hours of the plan, up to 7 days ahead; further away the app says there is no forecast yet |

### 2.1 «Cómo ir» (`PlanRoadScreen`, `PlanModel.readsWays`, `PlanWays`)

What the page shows is about **this** trip, never a general promise. While it is open the plan asks for three roads —
the one drawn, the same places going the other way, and the same way keeping off nothing — and what the first and the
third are made of (`RouteOrchestrator.roadUse`). They are kept for the session (40 roads).

| On a tile (`AvoidNote`) | When |
|---|---|
| «No hay en esta ruta» | the road has none, ticked or not |
| «45 km en esta ruta» | not ticked, and the road has some |
| «Quita 9 km sin asfalto» | ticked, and other things ticked change the road too |
| «18 min más» | ticked, and it is the only thing that changes the road; with several, the line below says what they cost together |
| «Quedan 4 km: no hay otra» (amber) | ticked, and there is no road without it |
| «Aún no se sabe» | the router that answered does not say |

- Less than 100 m does not count (the yard of a petrol station), nor does a motorway under 1 km (a ramp). A toll is a gate
  more often than a stretch: under 1 km no distance is given.
- **There is no other way** (`avoidsIgnored`): the road is drawn all the same and the planner says what it has
  (`avoidsLeft`) before saving. With Valhalla down no other road could be asked for, and the text says that instead.
- «El mapa no conoce todos los tramos sin asfalto»: always on the page. OpenStreetMap says nothing about the surface of
  many roads, and the app never promises that a route is all asphalt.
- «Divertida» is a road with fewer motorways, more curves and 20–30 % more time (navigation-dash.md §6.3.1). When both
  take the same road the page says so.
- «Cómo vas esta vez»: the passenger and the luggage of this plan (app-features.md §15.6.1). The figures and the fuel
  check follow; when the fuel falls short, «Añadir» opens the stations along the road.

## 3. Saving

- A plan never saved keeps itself as a draft at every change; an empty one is forgotten. The list shows it first
  («Sin terminar»).
- A saved plan changes only with «Guardar ruta»; leaving with changes asks (save, leave it as it was, keep editing), and
  the swipe back is off meanwhile.
- Applying the best order and removing a stop can be undone for 7 s. Deleting a plan too.
- **Ideas** (`PlanIdea`: Dominical, Fin de semana, Viaje largo, Expedición) only set date, avoids, round trip and stays.
- **GPX** (`PlanImport`): its named points become the stops, in the order the track passes them (the plan says how many did
  not fit); a track that names none keeps four of its own points. The exact line is not kept. To ride the line as recorded, open the file in the Map instead.

## 4. Riding it (`PlansModel.ride`)

The navigation takes the stops in the plan's order, its avoids (kept for reroutes and for a resumed trip) and the road
already drawn when the rider is where it starts. With a bike in the garage it also connects; without one the phone
guides alone. Another trip on its way is replaced only after asking. The station of the refuel flow goes on top of the
eight stops. A plan counts as done, and loses its date, only when the trip arrives where the plan ends.

## 5. Screens (`App/Sources/UI/Plan`, `Trips`, `Home/HomeToday`)

| Screen | Route |
|---|---|
| Viajes · Por hacer / Hechos | `MainRoute.trips`, `MainRouter.tripsPane` |
| The plan: map, hours, altitude, sky, stops, Conectar y salir | `.plan(id)` |
| The planner: stops moved by their handle, stay menu, order, fuel | `.planEditor(id)` |
| A stop: what for, how long, note | `.planStop(id, stop)` |
| Where it starts and when | `.planStart(id)` |
| How to go | `.planRoad(id)` |
| Stops by touching the map | `.planTouch(id)` |
| Several days, and another place to sleep | `.planDays(id)`, `HomeSheet.planNight` |
| A route somebody shared | `.planReceived(id)` |
| New plan, place, day and hour, share | `HomeSheet.newPlan`, `.planPlace`, `.planDate`, `.planShare` |

Pages carry the id and take the model from `PlansModel.open`; RootView closes a plan when no page of it is left.
Home's «Hoy» (`HomeMoment.today`, app-features.md §16.1) shows the plan of the day until it is ridden or put away with ✕.

Open: once, on a slow CI simulator, the list stayed with the old order after a drag while the map and the hours had the
new one (the dropped row still where the finger left it). It did not happen again in about 300 drags in a row, calm or
under load, so nothing works around it; `PlanGestureTests` still checks it on every full run.

## 6. Several days (`PlanNights`, `PlanModel+Days`, `PlanDaysScreen`)

- **A night is a stop to sleep** (`PlannedStop.kind == .sleep`) with the hour the rider leaves in the morning
  (`leaveMin`, 8:00 by default). The days are what is between nights (`PlannedRoute.days`): up to 7 days, 8 stops in
  each, 40 in all. Nothing else is stored about them; `dayHours` is «Manejar por día» and `daysDone` how many are ridden.
- **«Manejar por día»** (5 h by default). When a day has more riding than that (5 % of slack) the app cuts the road:
  `PlanNights.spot` gives the stretch where the day should end, and one Overpass request asks for the towns and lodgings
  within 6 km of that stretch. The best is near where the day should end, near the road and with beds. If there is none, the
  page says where and lets the rider choose. A night the app put is looked for again when the hours change; one the
  rider chose («Cambiar») stays.
- The map knows few hostels: a town without any still counts, and the app never says there is a free room.
- **The road** is one: each day is asked for on its own (the public Valhalla takes 10 places at most) and joined.
- **Fuel**: each day leaves with what the one before left; a night in a town is not a refuel.
- **Weather**: each day has its own, up to 7 days ahead; further away the page says it appears about a week before.
- **Riding it**: «Conectar y salir» rides the next day. At the night the trip is done and the plan stays, with
  «Día 2» next on Home. «Volver a empezar» forgets the days ridden.

## 7. Sharing a route (`RouteShare`, `PlansModel+Share`, `PlanShareScreen`)

| How | What it carries |
|---|---|
| QR code | the link below, at most **1,200 characters**; longer: «Muy larga para un código. Mándala como archivo» |
| Link | `https://kevinparra535.github.io/opencfmoto-ios/r/#<route>`: after the `#`, which a browser never sends |
| File | `.roadtrip`, JSON (`format: roadtrip.route`, version 1) |
| GPX | the stops as waypoints and the drawn road as a track, for other apps |

- **What goes**: the name, the stops with their kind, stay and morning hour, whether it comes back, what the road keeps
  off, «Divertida», the hours a day, the km and minutes. **What never goes**: the date, the bike, the fuel, the weights,
  what was ridden.
- **Home is hidden** unless the rider turns «Ocultar mi casa» off: the route begins and ends at the first and last stop,
  and the GPX track is cut there. A stop within 200 m of home counts as home. Notes go only with «Incluir mis notas».
- **The code** (`SharedRoute.payload`): a version byte, flags, variable-length integers, each place as the difference
  with the one before (1e-5 degrees, about a metre), names of 80 characters at most, a CRC-16 and base64url. Tested both
  ways with 600 random routes. A code of a newer version, cut or damaged is refused whole: «No pude leer esta ruta. Pide
  que la manden otra vez»; nothing is left half saved.
- **The page of the link** (`site/r/index.html`) has no server behind it: a script of ten lines reads the part after
  the `#` in the browser and puts it in the button «Abrir en RoadTrip» (`roadtrip://r#…`). Without the app it says how
  to install it. `tools/site/check_site.py` pins that script by its SHA-256.
- **Receiving**: a link, a file opened from another app, a code scanned («Traer una ruta», and also from the bike's own
  scanner) or a link pasted. The route opens on its own page with what it is for this bike today — the fuel, how far it
  begins, the weather, the notes — and is not saved until «Guardar en Mis rutas». «Salir ahora» saves it and rides.
- The route is in no log.

## 8. «Rodada» (`BikeCard`, `GroupFuelPlan`, `PartyModel`, `App/Sources/UI/Party`)

Everybody leaves with a full tank and fills it at every stop, so only one bike matters: the one with the **shortest
range**. It decides where the whole group refuels.

- **A bike's card** (`BikeCard`): the model, the kilometres of a full tank down to its reserve, whether it carries a
  passenger and luggage, and whether that range was measured. **Never** the rider's name, a phone number, a position, the
  name of the bike in the Garage or its dash's Wi-Fi. A range outside 40–1,500 km is refused.
- **Its code and link**: `https://kevinparra535.github.io/opencfmoto-ios/m/#<card>` (`site/m/index.html`, which hands it to
  `roadtrip://m#…`), written like a route's, with a mark of its own so that neither passes for the other.
- **Adding a bike** («Sumar una moto»): its code with the camera or from a photo; one that rode with the group before (the
  last 8, on this phone); one of the catalogue with passenger and luggage; or, when it is not there, its name and a rough
  answer to «¿Cuánto rinde?» (150, 220 or 300 km): no figure is made up. A card opened from its link joins the group on
  screen; anywhere else it waits among the ones of before.
- **The group is kept with the plan** (`PlannedRoute.party`, 8 bikes besides the rider's) and is not a change of it: it never
  asks to be saved. It does not travel with a shared route.
- **The refuels** (`GroupFuelPlan.make`): the stations the rider put in the plan stay where they are; between them, the
  fewest others that leave the deciding bike a margin (30 % of its range, 60 km at most); if there is no way, half of it,
  and then none, and the page says «Muy justo». Among equals, the one that leaves more, then the shorter detour. A station
  on a road ridden there and back counts at each pass.
- **A stretch without stations** longer than that range: «La … no llega», how long it is and where it begins, and the way to
  «Probar otro camino». A map that did not answer is never taken for a road without stations.
- **The stations** come from the same map search as the planner's, asked only while the page is open, somebody else is in
  the group and the plan's own are not enough; they are kept while the road goes by the same places.
- **«Usar estas cargas»** puts them in the plan as stops, each where the road passes it, and saves it if it had no changes.
  They are marked as the app's: if the group changes, it may move them or take them out; the rider's own, never. Then the
  button shares the route, refuels included.
- Logs say how many bikes, requests and stops; never models, ranges, places or hours.

Demo and pictures: `-demo -demoSeed -uiScreen plans` + `new`, `empty`, `detail`, `edit`, `order`, `stop`, `start`,
`touch`, `road`, `noway` and `nowayedit` (no road without tolls), `date`, `place`; `days`, `daysplan`, `daysdetail`, `dayslist`, `daysleep`, `daysnight` (a trip of three days); `share`, `received`, `receivedbad`; `party`, `partyused`, `partyempty`, `partygap`, `partyadd`, `partyhand`, `partymine`; `hometoday` for Home; `deckahead`, `deckstops`, `deckstay`, `deckmissed` for the same
loop being ridden (`DemoRide`). Their roads and sky are made up (`DemoPlans`).

## 12. The page of a place (`PlaceStory`, `PlaceStoriesModel`, `App/Sources/UI/Place`)

A photo, two or three lines and the altitude, plus what the app already knows: km, arrival, the weather there and
whether the fuel is enough. From the card of a place on Home and from a stop of a plan.

- **Where it comes from**: Wikipedia in the rider's language, then in the other one. Many small places have no article:
  the page then has no photo and says nothing about it.
- **What is asked**: the articles around a point rounded to 2 decimals (about 1 km), then the article by its number. The
  name never leaves the phone; `PlaceStoryRules` compares it here. A doubt means no story: the photo of the wrong place is
  worse than none («Hotel Monserrate» is not Monserrate; a hill and the church on it are two places).
- **Never asked**: home, where the bike is parked, and what is within 300 m of them; addresses, streets, coordinates,
  stations and other everyday kinds; a name that only says what the place is («Mirador»).
- **The photo**: only a JPEG with a licence and an author (or in the public domain), 1,280 px wide at most, 3 MB. The page
  shows author, licence and «Wikipedia · CC BY-SA 4.0», with links to both pages.
- **Kept on the phone** (`PlaceStoryStore`, `<support>/place-stories/`): 120 places; the ones of saved routes and favourites
  are the last to go. A text is asked again after 180 days, a «nothing» after 30. Saving a route reads its stops, to have
  them without signal.
- Logs say how many, never which.

## 13. «Copia en iCloud» (`CloudCopy`, `CloudCopyModel`, `CloudAdapter`, `CloudCopyScreen`)

A backup for changing phones, **not** a live sync between two iPhones. It comes turned off; while off nothing reads or
writes iCloud. It lives in the rider's own iCloud (`NSUbiquitousKeyValueStore`, no server and no account of ours).

| Goes | Never goes |
|---|---|
| planned routes with their notes and dates | recorded rides, recent places, the plan being edited |
| home, favourites, markers | where the bike is parked |
| each bike's name, model, consumption, counter and refuels (not a name equal to its Wi-Fi's) | its code, keys, Wi-Fi name, serial and garage id |
| how it is usually loaded | weights, the group's bikes, API keys |

- **A bike is recognised** by `CloudCopy.tag(ssid:)`: 16 bits of a hash of its Wi-Fi name; many names give the same.
- **One copy per phone** (`copy.v1.<uuid>`), 5 at most: two iPhones never write over each other. If the copy under this
  phone's name is not the one it wrote last (iOS moved the settings to a new iPhone), it takes a new name. An empty phone
  writes nothing.
- **Writing**: 20 s after a change, and when the app goes to the background. A counter that only went on is not worth a
  write by itself.
- **Bringing** («Traer») only adds what the phone is missing; what it already has wins. A bike not scanned yet waits until
  its code is; its counter records the gap.
- **Room**: Apple gives 1 MB. If it does not fit, the copy goes without the little pictures of the routes and with the last
  200 refuels of each bike; if not even so, «No cabe en tu iCloud».
- **The permission** (`com.apple.developer.ubiquity-kvstore-identifier`) is only in builds with `OCM_ICLOUD = YES`
  (`Config/OpenCfMoto.xcconfig`): the identifier is Apple's default, made from the team and the bundle id at signing.
  TestFlight turns it on by itself when Apple's profile carries it (docs/TESTFLIGHT.md). Without it the page says so and
  nothing can be turned on.
- Logs say how many of each and the size, never what.

Pictures: `-uiScreen placecard`, `placephoto`, `placeplain`; `cloudoff`, `cloudon`, `cloudfound` (an iCloud in memory).
