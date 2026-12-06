# Cathedral Mount — Godot 4.5 game

The life-sim version of Cathedral Mount. The city comes from the three.js generator in the repo root
(seed 1795); this folder is the playable Godot game that ships as a Windows `.exe`.

Plug-in contract for other systems (NPCs, life, jobs, education, furniture, crime): [`docs/INTERFACES.md`](docs/INTERFACES.md).

## Run

1. Install [Godot 4.5.1](https://godotengine.org/download) (standard, not .NET).
2. Open `godot/project.godot` in the editor and press F5, or run `godot --path godot`.

## Controls

| Key | Action |
|---|---|
| W A S D | Walk 1.4 m/s; hold **Shift** to run 4 m/s |
| Mouse | Look (click to recapture the mouse) |
| Space | Jump |
| E | Use what you are looking at (open a door, sit, take the stairs). **Hold E** or **Tab** for all actions |
| Tab (looking at nothing) or Q | Everything you can do yourself or at this place: exercise, phone, shop, study, apply for a job, crimes |
| R | People you know (relationship tiers) |
| M | City map (wheel to zoom, drag to pan); shows you and your workplace |
| C | First / third person |
| Esc | Pause menu (save, load, settings, quit) |
| F | Free-fly (debug builds only) |

All keys can be rebound in Settings → Controls.

**Time:** 1 in-game hour = 1 real minute. A new life starts on Day 1 (Monday) at 08:00.

## Build the Windows .exe

```bash
# one-time: install export templates 4.5.1 (Editor → Manage Export Templates, or unzip the .tpz
# into ~/.local/share/godot/export_templates/4.5.1.stable/)
godot/tools/windows/build_windows.sh dist/        # → dist/CathedralMount-v<version>-windows.zip
```

The zip holds `CathedralMount.exe`, `CathedralMount.pck` (kept next to the exe, not embedded) and
`README-FIRST.txt`. The exe carries version info, publisher (`Larika-Dev`) and the game icon. A separate
pck matters: antivirus heuristics often flag Godot exes with a large blob appended to the end.

**Code signing.** Unsigned builds show SmartScreen's "Windows protected your PC" (More info → Run anyway).
`build_windows.sh` signs automatically once a certificate is configured; see `tools/windows/sign.sh` for
the env vars (Azure Artifact Signing via jsign, or a `.pfx` via osslsigncode). Signing does not give
instant SmartScreen trust; reputation builds as signed releases get downloaded, and every release
must be signed with the same identity. Bump `application/file_version` in `export_presets.cfg` with the
game version.

## Tests

```bash
godot --headless --path godot res://tests/smoke_test.tscn      # clock, spawn, interiors, doors, stairs, walking, save/load
xvfb-run godot --path godot res://tests/shots.tscn -- /tmp/shots  # review screenshots (needs a real renderer)
godot --headless --path godot -s res://world/tests/props_test.gd < /dev/null   # street props, decals, café furniture
xvfb-run godot --path godot res://tests/env_shots.tscn -- /tmp/env   # 9 street-level environment views
xvfb-run godot --path godot res://tests/prop_gallery.tscn -- /tmp/gallery.png [--lod] [model ...]   # prop catalog
godot --headless --path godot -s res://tests/buildings_test.gd   # modeled building exteriors, all quality tiers
xvfb-run godot --path godot --rendering-driver vulkan res://tests/building_shots.tscn -- /tmp/shots after-  # building review shots
```

## Buildings

Every non-landmark building's exterior is modeled in code (`world/buildings/`): `BuildingDetail` builds
walls with real window and door openings (taken from the exterior openings in `rooms.json`, so they line
up with the streamed interiors), sashes and muntins, sills, lintels, shutters, storefronts with signs and
awnings, porches, cornices, gable / hip / gambrel roofs with gutters and downspouts, chimneys, fire
escapes, balconies, utility clutter and rooftop units. `BuildingStreamer` builds them on worker threads
around the camera and swaps between three levels: a simple massing far away, the modeled building, and a
"fine" layer of small parts close up. Ranges follow the quality preset and the "Detailed building
distance" setting (Low 70 m, Medium 110 m, High 160 m, Ultra 240 m). Surfaces use `facade.gdshader`
(material kind in the vertex alpha: brick, siding, fieldstone, slate, shingle, canvas ... plus grime,
drips, moss) and `window_glass.gdshader` (interior-mapped rooms and lit shops).

## Updating the city

The map and data are generated from the three.js project. After the city changes:

```bash
npm run data && npm run export   # repo root: data/*.json, export/cathedral-mount-map.glb
tools/godot/sync-data.sh         # copies data into godot/data and rebuilds godot/assets/map
```

`city.glb` is the map-detail city (terrain, roads, building massing, landmark exteriors). Walkable
interiors are built at runtime from `rooms.json` within 35 m of the player (`world/interior_streamer.gd`),
with hinged doors and stair/elevator travel between floors.

Street dressing comes from `data/props.json` (`tools/godot/export-godot-props.ts`, placed on the web city's
road network): lamp posts, signals, signs, benches, bins, hydrants, bike racks and bicycles, parked cars,
café seating (real Furniture pieces), planters, mailboxes, dumpsters, utility poles with wires, litter,
shrubs, ferns, and ground decals (leaves, needles, cracks, patches, puddles, oil, mulch). Props are
code-built meshes (`world/props/`), drawn as 64 m chunk MultiMeshes with LODs; the graphics preset scales
their density and draw distance, and solid props get colliders near the player (`world/street_props.gd`,
`world/ground_decals.gd`).

## Layout

```
core/       autoloads: GameClock, GameState, Settings, CityData; interaction/interactable.gd
world/      city scene, day/night, interior streamer, doors, floor travel, trees, street props, decals
player/     player controller and procedural character body
ui/         UI autoload (theme, toasts, panels, action menu), title, settings, character creator, HUD, pause
data/       buildings.json, rooms.json, palette.json, map labels, trees.json, props.json
assets/     map GLBs and fonts (open licenses in assets/fonts)
tests/      smoke test and screenshot scenes
```
