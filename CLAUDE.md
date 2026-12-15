# Depotopia — notes for Claude

Relaxing railway sandbox in the genre of Islands & Trains (that game is only a
genre reference: never copy its name, art, music or content). No goals,
levels or timers: the player shapes islands, lays track, builds depots,
stations and towns, and watches trains run.

Targets: CrazyGames (web, keep the initial download under 20 MB) and
Google Play (Android, the highest-quality version). Yandex Games is out of
scope for now.

## Stack
- Godot 4.8, GDScript only (C# does not export to the web).
- Renderer: GL Compatibility for web. The Android build may switch to the
  Mobile renderer for better lighting.
- World is a grid (`scripts/track_grid.gd`): terrain height per cell
  (-1 water, 0..4 land), track side bitmask, track level (bridges stay level,
  tunnels run under hills, one height step per cell), buildings.
- `scripts/world_renderer.gd` draws everything procedurally from that data.
  Real models from Blender (glTF, one palette texture) will replace the
  placeholder boxes later.

## Rules
- Keep game logic in `TrackGrid` (no nodes) and cover it in
  `tests/test_track_grid.gd`.
- Player-facing text is Russian first; English localisation comes later.
- Touch first: every action must work with one finger; two fingers move
  the camera.

## Commands
```
godot --headless --path . --import
godot --headless --path . --script res://tests/test_track_grid.gd
xvfb-run -a godot --path . --rendering-driver opengl3 --script res://tests/screenshot.gd
godot --headless --path . --export-release "Web" build/web/index.html
```
Pushing to `main` runs `.github/workflows/web.yml`: tests, web export and
deploy to GitHub Pages.
