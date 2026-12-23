# Identity: Manubrio

The iOS app is called **Manubrio** (Spanish for *handlebar*): the phone mounted on the handlebar, used as a
companion screen (the landscape deck) next to the bike's dash, and driven by the handlebar keys. It began as
the iOS port of [OpenCfMoto for Android](https://github.com/zanderp/open-cfmoto) by Alexandru Popa (zanderp)
and keeps its credits, its licence (GNU AGPL v3 or later) and its file formats.

## Name

- Shown name: `Manubrio` (home screen, Settings, permission alerts, in-app texts); the screen mirroring
  extension is `Manubrio Mirror`.
- The upstream project keeps its own name wherever it is credited: «OpenCfMoto for Android», «adapted from
  OpenCfMoto for Android», the About links and `// Ported from OpenCfMoto (Android)` notes in the sources.
- No motorcycle brand in the name or the icon. CFMOTO is named only to say which dashes work with the app.

## What does not change

The rename is visual only, so an update keeps every rider's data:

- bundle ids (`….opencfmoto`, `….opencfmoto.mirror`), the App Group, Keychain items and `UserDefaults` keys;
- the Xcode project, targets, schemes and module names (`OpenCfMoto`, `OpenCfMotoKit`, …);
- export formats (`opencfmoto.settings` v1, map data, GPX), file names of logs and reports, log lines;
- the repository name and URLs, and the sideload IPA file names (until a later step moves them).

## Palette «Ámbar vía»

Road-line amber on asphalt black: 11.1:1 for the amber on the background (the Android orange was 6.6:1), so
buttons read better in sun and through a tinted visor. Tokens live in `App/Sources/UI/Common/Theme.swift`.

| Token | Hex | Use |
| --- | --- | --- |
| `brand` | `#FFB627` | primary buttons, selection, the mark (also `AccentColor`) |
| `brandDark` | `#E09A0A` | pressed primary |
| `background` | `#0B0D10` | screens |
| `surface` / `surfaceHigh` | `#15191F` / `#1E232B` | cards, deck tiles |
| `outline` | `#2B313B` | card edges |
| `text` / `textSecondary` | `#F4F1EA` / `#A3A9B3` | words |
| `onAccent` | `#0B0D10` | words and icons on amber, green, red and orange fills |
| `live` / `busy` / `error` / `idle` | `#34C759` / `#FF8A3D` / `#FF5A52` / `#8A93A3` | status; `busy` is orange so it never reads as the brand |

The bike's dash keeps its own palette (`DashPalette`, docs/spec/navigation-dash.md §11.2).

## Mark and icon

A handlebar seen from the seat, with the phone mounted at its centre.

- App icon source: `docs/media/brand/app-icon.svg` (1024 × 1024), exported as the opaque
  `App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png`.
- In-app mark: `BrandMark` (template vector, `MainBrandMark` in `MainComponents.swift`), tinted `brand`, on
  the Home header, the welcome screen and About.
- The concepts were explored with Higgsfield (Recraft vector); the shipped drawing was redrawn by hand as
  plain SVG paths.
