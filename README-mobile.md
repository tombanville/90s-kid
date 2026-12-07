# 90's Kid — Scene 1: Bedroom (Godot 4.3+)

A playable vertical slice. Godot 4.3 or newer, Compatibility renderer, GDScript only, no plugins.
Tested headless with Godot 4.3-stable and 4.7.2-stable.

## Import on the Android editor (Godot 4 from the Play Store)
1. Download `90s-kid-bedroom-godot.zip` to the phone (e.g. Downloads). Don't unzip it.
2. Open Godot. If it asks for file access ("All files access"), allow it.
3. In the Project Manager, tap **Import**, browse to the zip, and select it.
4. Pick or create an empty install folder (e.g. `/storage/emulated/0/Godot/90s-kid`), then tap **Import & Edit** (or **Install & Edit**).
5. The first open takes a moment while it imports the art. Then tap **Run** (▶, top right).
6. Landscape works best.

## Import on the web editor (editor.godotengine.org)
1. Use Chrome on Android (Firefox is slower). Open https://editor.godotengine.org/releases/latest/
2. Under **Preload project ZIP**, pick `90s-kid-bedroom-godot.zip`, then tap **Start Godot editor**.
3. When the Project Manager appears, a dialog asks for a folder name. Type `90s-kid`, tap **Create Folder**, then **Install & Edit**.
   - If no dialog appears (a known web-editor bug): tap **Import**, browse to `/tmp/preload.zip`, and install it into `/home/web_user/projects/90s-kid`.
4. Tap **Run** (▶). The game opens in a "Game" tab; switch back with the "Editor" tab.
5. Projects live in the browser's storage. Back them up with **Project > Tools > Download Project Source**.

## How to play
- **Tap** a hotspot: Alex walks over and does the smart default (look first, then use, pick up takeable things).
- **Long-press** (or right-click): Look without walking.
- **Verb bar** (Tap / Look / Use / Talk): forces a verb. "Tap" is the smart mode.
- **Inventory** (bottom strip): tap an item to select it, then tap a hotspot or another item to use them together. Tap the selected item again to use it on its own (e.g. open the remote). Long-press an item to look at it.
- **Dialogue**: tap anywhere to continue.
- **Hint**: walks the hint ladder for whatever puzzle you've already poked at.
- **Menu**: Save, Load, Restart, and **Debug: hotspots** (draws every hotspot rect, walk-to point and floor line).
- The game autosaves after every action and resumes on the next launch. Restart wipes it.
- Keyboard (PC): L/U/T/S verbs, H hint, D debug, Esc menu.

## Project layout
```
project.godot        1280x800 base (16:9 scene + 80px UI bar), canvas_items / keep
main.tscn            root scene (UI is built in code)
scripts/logic.gd     all rules: conditions, actions, combines, sibling warnings, hints, save data
scripts/main.gd      input, walking, drawing, dialogue box, inventory, menu
data/bedroom.json    single source of truth: hotspots, items, combines, flags, lines, hints
art/                 placeholder background, Alex cutout, item icons
audio/beep.wav       Tamagotchi beep
tests/               headless tests (logic walkthrough + UI smoke)
```

## Editing content
Everything the player reads or does is in `data/bedroom.json`. Change a line's text, a hotspot rect (percent of the 16:9 scene), a condition or a combine and re-run. No code changes needed. The condition syntax is documented in `meta.condition_dsl`.

## Swapping in final art
- **Background**: replace `art/bg.png` with the final 16:9 plate (1280x720 or larger; it's scaled to fit). Keep the same camera and layout. Otherwise, adjust the `rect_pct` / `walk_to_pct` values in `data/bedroom.json` with the debug overlay on.
- **Door & closet**: the placeholder art doesn't show them, so `main.gd` draws translucent overlays (`_draw_overlay`, "door" and "closet" sections). Once they're painted into the plate, delete or soften those blocks. Keep the open-closet, magazine-under-door and window-open overlays, or replace them with sprites.
- **Props not in the art** (Walkman, Tamagotchi, remote, knife, Game Boy, screwdriver, hanger) are drawn from `art/*.png` at their hotspot while visible (`WORLD_SPRITES` in `main.gd`). If you paint them into the plate, remove them from that list. Then add a "taken" patch sprite so they vanish when picked up.
- **Alex**: `art/alex_sheet.png` + `art/alex_sheet.json` hold his idle and walk cycles (built by `sprites/tools/build_sprites.py` in the workspace). Height on screen is set by `ALEX_H_FAR` / `ALEX_H_NEAR` in `main.gd` (420–530 px by depth).
- **Item icons**: replace any `art/<item_id>.png` (square-ish transparent PNG, ~160 px).

## Running the tests (PC)
```
godot --headless --path . --import
godot --headless --path . -s res://tests/walkthrough.gd
godot --headless --fixed-fps 60 --path . -s res://tests/ui_smoke.gd
```

## Known limitations
- Placeholder art: the magazine and cassette stay painted on the rug after you pick them up (their hotspots go away).
- The left lava lamp only responds on its glowing top, because the door overlay sits on top of it.
- Walking is a straight line clamped to the floor band, with no pathfinding around furniture.
- No sound besides the beep, and no music yet.
- To export later from desktop Godot, add `data/*.json` to the export filter ("Filters to export non-resource files").
