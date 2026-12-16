# City Wars

Android-first isometric business strategy game.

## Prototype 0.1

This first milestone is a single-device Godot prototype focused on:
- A 50 × 50 isometric city grid.
- Roads, water, parkland, trees and selectable plots.
- Touch-friendly pan, pinch zoom and tile selection.
- Starter businesses and a War Bucks economy.
- Local saving and capped offline earnings.

Shared multiplayer, accounts, server-authoritative earnings, sabotage, alliances and push notifications are planned later milestones, not part of this prototype.

## Run

Open this folder in Godot 4.x Standard (not the .NET build), import `project.godot`, and run the main scene.

## Android

The project is intended for landscape Android devices. Configure the Android SDK, Java SDK and Godot Android export template, then export a debug APK. The package identifier is `com.citywars.game`.

## Controls

- Drag one finger to pan.
- Pinch two fingers to zoom.
- Tap a tile to select it.
- Select a business from the build bar, then tap a valid plot to construct it.

## Economy

Starting wallet: 500 WB. Unowned plots cost 50 WB.

| Business | Cost | Earnings |
|---|---:|---:|
| Hot Dog Stand | 150 WB | 2 WB/min |
| Coffee Cart | 250 WB | 4 WB/min |
| Corner Shop | 400 WB | 6 WB/min |

Offline earnings are banked for up to eight hours.

## Roadmap

1. 0.1 — Living city and local economy.
2. 0.2 — Business upgrades, demand and districts.
3. 0.3 — Backend, accounts and shared city state.
4. 0.4 — Balanced sabotage, defence and notifications.
5. 1.0 — Alliances, leaderboards, polish and release preparation.

No pay-to-win mechanics are planned.
