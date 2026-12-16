# City Wars

Android-first, landscape, isometric business strategy game.

## Prototype 0.1 — Living City

The first playable milestone is a single-device Godot prototype:
- 50 × 50 isometric city grid.
- Roads, river, pond, tree cover and selectable land.
- Touch drag, pinch zoom and on-screen zoom controls.
- Eight businesses, business upgrades and a War Bucks economy.
- Local persistence and eight-hour capped offline earnings.
- Landscape Android orientation and package ID `com.citywars.game`.

The game now also contains business upgrades, AI demo rivals, balanced sabotage, Heat, security, insurance and a local city news feed.

The optional Supabase integration provides authentication, a shared 50 × 50 city, server-authoritative War Bucks, land ownership, business management, sabotage RPCs, shared city news, rankings, a 24-hour new-player shield and a 10-minute per-business attack cooldown. A Supabase project must be configured before real players can share one world. Live push updates, alliances and push notifications remain later milestones.

See [SUPABASE_SETUP.md](SUPABASE_SETUP.md) for the zero-cost test setup.

## Run on desktop

1. Install [Godot 4.8 Standard](https://godotengine.org/download/archive/4.8-stable/) (not the .NET build).
2. Clone this repository.
3. Import `project.godot`.
4. Press F6/F5 or run the main scene.

## Build for Android

Install the Godot 4.8 export templates, OpenJDK 17 and the Android SDK. Current Godot Android setup uses Android SDK Platform 36, Build Tools 36.1.0, Platform Tools, Command-line Tools, NDK 29.0.14206865 and CMake 3.22.1. Set the Java SDK and Android SDK paths in Godot Editor Settings, then add/select an Android export preset and export a debug APK for device testing.

Official setup guide: https://docs.godotengine.org/en/latest/tutorials/export/exporting_for_android.html

A release APK/AAB needs a release signing key. Do not commit signing keys or passwords to this repository.

## Controls

- Drag with one finger to pan.
- Pinch two fingers to zoom.
- Use the on-screen +/− buttons for zoom.
- Tap a tile to inspect it.
- Select a business from the bottom bar, then tap a clear grass plot beside a road to build.
- Use **Buy Plot** to purchase an empty plot without constructing immediately.

## Starting economy

Starting wallet: **500 WB**. One free starter plot. Additional land costs 50 WB per tile.

| Business | Cost | Earnings |
|---|---:|---:|
| Hot Dog Stand | 150 WB | 2 WB/min |
| Coffee Cart | 250 WB | 4 WB/min |
| Corner Shop | 400 WB | 6 WB/min |
| Corner Cafe | 700 WB | 9 WB/min |
| City Diner | 1,000 WB | 13 WB/min |
| Supermarket | 2,000 WB | 24 WB/min |
| Warehouse | 1,800 WB | 20 WB/min |
| City Hotel | 3,800 WB | 38 WB/min |

Income is calculated from elapsed real time. The first prototype banks up to eight hours of offline earnings.

## Project structure

- `project.godot` — Godot project settings.
- `scenes/main.tscn` — main scene.
- `scripts/city_wars.gd` — isometric city rendering, touch input, UI, economy and local save logic.
- `assets/sprites/` — scalable isometric business, terrain and park artwork.
- `tests/gameplay_smoke.gd` — headless regression tests for map, economy, building, upgrades, sabotage and save/reload.
- `supabase/migrations/0001_city_wars.sql` — shared-world schema and server-side game functions.
- `.gitignore — ignores editor caches and local build outputs.

## Roadmap

1. **0.1 — Living city:** isometric map, touch controls, first businesses, local economy and save.
2. **0.2 — Online world:** create the Supabase Free project, apply the SQL migration, and test two accounts in the shared city.
3. **0.3 — City competition:** complete activity feed, leaderboards, player profiles and richer business management.
4. **0.4 — Social systems:** alliances, district control, auctions and notifications.
5. **1.0 — Release candidate:** device testing, balance, accessibility, security review, signed Android App Bundle and Play Store readiness.

## Design principles

- Android-first; landscape-first.
- No pay-to-win mechanics.
- Server-authoritative economy before public multiplayer.
- No permanent destruction of player businesses.
- Keep the game playable and understandable on a phone.
