# The deck: the phone as a landscape companion screen

iOS addition (step 1). The phone mounted on the bike becomes a second screen with big buttons, like a
stream deck: the rider picks what the **dash** shows and answers what it asks, with one tap and no
typing. The dash keeps its own handlebar controls; the deck only adds a second way to drive the same
dash UI.

Code: `Packages/OpenCfMotoKit/Sources/OpenCfMotoAppModel/Deck/DeckModel.swift` (what the deck shows and
does, Linux-tested in `DeckModelTests`), `App/Sources/UI/Deck/` (the SwiftUI screen, labels, orientation).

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

- **Left panel** (~30 %, 220–300 pt): link status, speed (large), next turn, fuel range, song,
  «Bolsillo» and «Salir».
- **Right**: a 76-pt top row and a 3 × 2 grid of buttons (about 170 × 150 pt each). A button may span
  columns and rows (`DeckTile.columns/rows`); the grid places them first-fit in reading order and
  never overlaps them.
- Black background, static, no map and no animation: it must read at a glance and cost little power.
  Toggles name their current state («Voz activada» / «Voz silenciada»). Disabled buttons are dimmed.

## The top row

On the main page it is the selector **Mapa · Ruta · Música** — what the dash shows:

| View | Selecting it does | Its six buttons |
|------|-------------------|-----------------|
| Mapa | closes any sheet and recenters (the map follows the rider) | Alejar, Acercar, Rumbo/Norte arriba, Voz, Ir a casa, Grabar viaje |
| Ruta, navigating | `DashIntent.routeOverview`: the whole route, north up, **held** (no 12-s auto-recenter) | Recalcular, Voz, Terminar ruta, Ir a casa, two favourites |
| Ruta, no route | nothing on the dash | Ir a casa + five favourites (a preview each) |
| Música | opens the dash's Music sheet | Anterior, Reproducir/Pausa, Siguiente (tall) |

The selector follows the dash: the Music sheet closing by itself, or a recenter from the handlebar,
puts «Mapa» back (`DeckModel.view` reconciles the rider's pick with `DashUIState`).

While the dash waits for an answer the top row says what it asks and the buttons answer it:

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
- Logs say `DECK view x` / `DECK <action>`; a favourite is `favorite N`, never a place name.

## Next steps

2. Auto-open with the rotation lock on (Core Motion), an «al conectar» setting, a range/refuel button
   with the moving lock. 3. New dash views (speed only, trip stats, fuel card). 4. Custom buttons.
5. The app's own name and look.
