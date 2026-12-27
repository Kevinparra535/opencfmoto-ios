# «Mis rutas» — trips prepared before riding

iOS design (no Android counterpart). A plan is where a trip starts, when, up to eight stops in order — each with what it
is for, how long and a note — and whether it comes back. It is prepared with time, at home; on its day Home shows it and
one tap rides it.

Phase 1, this document: the list, the planner, the hours, the fuel check, the best order, ideas, GPX in, Home's «Hoy»
and riding a plan. What the road brings and the stops while riding are in
navigation-dash.md §17 and deck.md «Lo que viene». Not here yet: sharing, trips of several days, groups, photos, iCloud.

## 1. The plan (`Core/Nav/Plan`)

- `PlannedRoute`: name, start (`here`, `home` as it is on the day, or a place), departure (nil: no date), stops
  (`maxStops = 8`), `roundTrip`, what the road keeps off (`avoidHighways`, `avoidTolls`,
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
| New plan, place, day and hour | `HomeSheet.newPlan`, `.planPlace`, `.planDate` |

Pages carry the id and take the model from `PlansModel.open`; RootView closes a plan when no page of it is left.
Home's «Hoy» (`HomeMoment.today`, app-features.md §16.1) shows the plan of the day until it is ridden or put away with ✕.

Open: once, on a slow CI simulator, the list stayed with the old order after a drag while the map and the hours had the
new one (the dropped row still where the finger left it). It did not happen again in about 300 drags in a row, calm or
under load, so nothing works around it; `PlanGestureTests` still checks it on every full run.

Demo and pictures: `-demo -demoSeed -uiScreen plans` + `new`, `empty`, `detail`, `edit`, `order`, `stop`, `start`,
`touch`, `road`, `noway` and `nowayedit` (no road without tolls), `date`, `place`; `hometoday` for Home; `deckahead`, `deckstops`, `deckstay`, `deckmissed` for the same
loop being ridden (`DemoRide`). Their roads and sky are made up (`DemoPlans`).
