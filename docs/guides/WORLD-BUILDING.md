# World building

Read this before laying out, building or moving any part of the game's world.

The user decides the layout and approves each stage. The agent sketches, builds, measures, and keeps `docs/game/WORLD.md` current. The look follows `docs/game/ART-DIRECTION.md`.

## When

- **Prototype:** only the world the core loop needs, as a gray blockout.
- **Production:** the whole layout is sketched and approved before any area is built. Then areas are built one at a time.

## By code or by hand

Decide early, and record it in `docs/game/ARCHITECTURE.md`.

- **By code:** modules in `src/` build the world when the game starts. It's reviewed and merged like any code, and every lane gets the same world. Best for worlds made of repeated pieces: islands, terrain, paths, rooms. The Edit datamodel looks nearly empty, so playtest to see it.
- **By hand:** built in Studio by the user, or by the agent only when the user asks. Best for one-off, sculpted spaces. Hand-built content lives in a place file, not in git, so ask the app's guide (`rocco help`) how it reaches the lanes before relying on it.
- **Mixed** is common: a code-built layout with hand-built set pieces. Record which parts are which.
- **One card changes the map at a time.** Two at once collide.

## Stages

The user approves each stage before the next starts.

1. **Layout sketch.** A top-down map of the areas in `WORLD.md`: every area, route, landmark and spawn, with distances and travel times worked out from the player's walk speed. Gate: the user approves the layout.
2. **Blockout.** The layout in gray parts and rough terrain, at true scale, with the named spots in place. Walk every route and time it against the sketch, check landmarks can be seen from where players need them, and check locked areas can't be reached early. Gate: the user plays the blockout and approves it.
3. **Build.** Terrain, buildings and props, following `ART-DIRECTION.md`. The named spots stay where the blockout put them unless the user moves them. Gate: the user approves the built area, from screenshots and a playtest.
4. **Dress and light.** Details, foliage, lighting and ambient sound (`docs/game/AUDIO.md`). Gate: the user approves the area, and `WORLD.md` marks it approved.

A change to an approved area goes back to the stage it touches. Moving an area is a new layout sketch; adding a prop is a build change.

## Rules

- **No world positions in gameplay code.** Code finds places by marker parts, tags and attributes, or from one layout module. List each in `WORLD.md` and `docs/game/CONTRACTS.md`. Then moving an area means moving its markers, not hunting through code.
- **Every named spot gets a Studio-only debug teleport,** so testers and agents get there in one step.
- **Tag a map version before moving areas:** `git tag map-v<N>`, noted in `WORLD.md`. Rolling back is reverting to the tag.
- **Before moving an area, list what depends on it:** every named spot, route, quest waypoint, camera shot, signpost and line of text that mentions it. Fix them all in the same change.
- **Measure, then show.** Distances, heights, travel times and part counts come from Studio, not from the sketch. Screenshots only answer "does this look right?" (`TESTING.md`).
- **New players first.** After every layout change, walk the route from spawn to the first reward, on touch and on keyboard.
- **Keep fixed camera spots per area,** in the layout module, so before-and-after screenshots line up.

## Map audit

Build a Studio-only check when the world is first built, and run it after every map change. It checks that:

- every named spot stands on ground (nothing floating, nothing buried)
- every route is clear and walkable
- locked areas can't be reached early
- nothing a player needs is outside the streaming radius, if the game streams its world
- the world is within its part budget

It prints pass, warn and fail counts. Fix a fail before the change is merged.
