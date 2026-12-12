# Architecture

This game's code as built: what each module does and where things are registered. The rules every game follows are in docs/old/workflow/CODING.md; what other code relies on (data, remotes, tags, attributes, events) is in `CONTRACTS.md` and `EVENT-CATALOG.md`. Started in the Foundation phase; update it in the same commit as the code it describes. Replace each prompt with the answer.

**Where it stands:** the game remains a prototype, with the drift, run, score, garage and admin systems listed below implemented. T-201 supplies the first small native UI kit for settings. DataService, PlayerData, a general Sounds API, notifications, analytics and live config remain unbuilt. The prototype garage uses its documented throwaway development store; it is not a player-profile foundation. The current phase is recorded in `PROJECT.md`.

## Overview

The server builds the world and owns spawning; the client simulates its own car and draws it. They talk through remotes in `ReplicatedStorage.Remotes`, created by the server and listed in `CONTRACTS.md`.

The car is **not** driven by Roblox's physics (`DECISIONS.md`, 2026-11-03). Its parts are anchored and it is moved by our own fixed-step simulation each frame, on the client that drives it.

## Services (server)

> Every module in `src/ServerScriptService/Services/`, one line each.

| Service | What it does | Main entry points (signatures in `CONTRACTS.md`) |
|---|---|---|
| `PlaygroundService` | Builds the playground from its layout module and gives out its named spots. A place that also has a hand-placed track gets this one built **out of its way** (`PlaygroundOffsetFromTrack`) rather than not at all | `GetSpot(name)`, `Bounds()`, `DebugState()` |
| `TrackService` | Adopts a hand-placed track: tags its road by colour, leaves everything else as dirt, anchors what is loose, deletes what runs, keeps the baseplate as the floor of last resort, and finds a spawn on the road by ray | `HasTrack()`, `SpawnCFrame()`, `Bounds()`, `DebugState()`, `DebugRoadWidths(lines?)` |
| `CarService` | Spawns a car per player, replicates each car's state to the other clients, and owns **which archetype each player is in** and **which of the three worlds they are in** -- the road being a world that comes and goes (`features/endless-run.md`) | `SpawnCFrame()`, `CarKey(player)`, `SetCar(player, key)`, `Respawn(player, to?)`, `Place(player, cf)`, `WorldAt(position)`, `DebugState()` |
| `RoadService` | The endless road: generates it from numbers, keeps a rolling window of about 14 pieces round the car, moves a closing barrier up behind it, and owns progress -- **and the run**: who is on the road, which world each of them came from, and where a fall puts them back. **Off until somebody presses the start button** -- nothing builds at `Init` (`features/track-generation.md`, `features/endless-run.md`) | `Generate(seed?)`, `Stop()`, `HasRoad()`, `StartRun(player)`, `EndRun(player)`, `InRun(player)`, `RunState(player?)`, `SpawnCFrame()`, `JoinCFrame()`, `SafeStart(position?)`, `PieceAt(position)`, `Progress(position)`, `Bounds()`, `DebugState()` |
| `GarageService` | The player's tuned cars: validates a save against `Shared/Cars/Garage`, keeps them in a **throwaway dev store** (not `DataService`, which is still unbuilt), and widens the server's speed bound to cover a tuned car rather than dropping its packets | `Get(player)`, `Save(player, name, car)`, `Delete(player, name)`, `SetTune(player, car?)`, `DebugState()` |

| `CmdrService` | Registers the admin console commands and types; checks server permissions and per-user rate limits | `Allowed(player)`, `DebugState()`, `DebugRun(text, userId?)`, `DebugClearLimits()` |

## Controllers (client)

> Every module in `src/StarterPlayerScripts/Controllers/`, one line each.

| Controller | What it does | Main entry points (signatures in `CONTRACTS.md`) |
|---|---|---|
| `DriftController` | The drift model: the fixed-step simulation that moves the local player's car | `DebugState()`, `DebugDrive(inputs, seconds)` |
| `ScoreController` | The endless run's score, on the client: steps `Drift/Score` on every simulation step while the server says this player is in a run (`features/endless-score.md`) | `View()`, `DebugState()` |
| `RoadMapController` | The road-ahead map, top left (`features/road-ahead-map.md`, T-234): reads the client's spline road and its own car, and draws the next 800 studs as a line round an arrow, road-up, tight bends orange, in `Drift/RoadMapView`. Client only, sends nothing | `DebugState()`, `DebugCheck()`, `DebugFixture(name?)` |
| `CarInputController` | Steering, drift and brake input across keyboard, touch and gamepad | `DebugState()` |
| `UiVisibilityController` | Session P shortcut plus owner-aware HUD suppression for menus; preserves screen visibility ownership (`T-200`, T-201) | `Toggle()`, `Changed(hidden)`, `SetOverlayHidden(owner, on, exceptions?)`, `DebugState()` |
| `SettingsController` | Smoked-glass driving settings, session pointer preferences, menu/focus lifecycle and client scene blur (T-201) | `Open()`, `Close()`, `DebugState()`, `DebugAction()`, `DebugFixture()`, `DebugNavigate()`, Studio layout methods below |
| `CarCameraController` | The reference game's in-game camera: it looks at the car from a fixed radius, swings that place round as the car turns, and leans it toward the travel as the slip opens. **A touch of roll and a speed shake since `T-072`** -- both applied to the rendered camera only, downstream of the stepped targets, so neither can reach the feedback loop. Still no zoom and no position smoothing: those were the predecessor camera the user rejected. Its targets run on their own fixed step (`CamTargetStep`), interpolated between, so every frame rate puts the camera in the same place | `Release()`, `Follow()`, `DebugState()`, `DebugProbe(opts)`, `DebugShakeProbe(opts)`, `DebugRoadProbe(opts)`, `DebugRecord(seconds)` |
| `SkyController` | The sky and the day-night cycle (`features/day-night.md`, `T-144`): works the moment out from the server's clock, asks `Shared/DayNight` for its look and sets this client's Lighting, atmosphere, clouds and colour grading. Nothing is sent; the server sets no lighting | `DebugState()`, `DebugLook(t)`, `DebugKeyTimes()`, `DebugHold(t)`, `DebugSpeed(k, t?)`, `DebugResume()` |
| `RoadGroundController` | Solid ground for the local avatar while it is out of the car on the spline road (`T-154`, `features/mountain-road.md` "Walking on the road"): a patch of invisible anchored tiles over tarmac and grass, walls at rock faces, hedges, crash barriers and the closing barrier, nothing past a cliff's lip. Client-only `Workspace.RoadGround`, never tagged `DriftSurface`, and gone whenever the car is driven | `DebugState()`, `DebugPoint(s, d)` |
| `HeadlightsController` | Every car's headlights on this client, from dusk to dawn by `SkyController:LightsOn()` (`T-146`): a SpotLight per lamp in `Workspace.Headlights`, the rig's pop-up pods opened through `CarParts`, the headlight and tail-lamp lenses made Neon. Off in the garage room | `DebugState()` |

| `CmdrController` | F2 admin console, command dispatch, and targeted client car/score actions | `Run(text)`, `Act(action, ...)`, `onlyMe(players?)`, `Show()`, `Hide()`, `DebugState()` |

## Shared modules

### Settings UI kit (client, T-201)

The first small UI kit is implemented for settings; the broader foundation remains incomplete. `UI/Theme` owns semantic surface, type, selection and focus tokens; `UI/Create` creates native instances; `UI/Layers` owns the settings DisplayOrder; `UI/Glass` supplies panel/label/button and transparency handling. Buttons expose Normal/Hover/Pressed/Selected/Focus/Disabled state attributes. Disabled buttons are non-interactable and non-selectable. No generated image, atlas or baked text is required.

`Settings/SettingsView` implements `new(parent)`, `setData(snapshot)`, `show()`, `hide()`, `describe()`, `setLayoutOffset(name, Vector2)` and `destroy()`, with `ActionRequested` for `open`, `close`, `category`, `mode` and `sensitivity`. Its fixtures cover steering, centred mode, interface, long copy and largest text/opaque panes. Global pointer listeners are disconnected by destroy and drags end on hide, window focus loss, resize or input-type change.

`UI/Dev/LayoutDrag` is copied unchanged from the template. In Studio, `SettingsController:DebugDrag(on, "items" or "groups")`, `DebugSnap(on)`, `DebugExportLayout()` and `DebugResetLayout()` expose the page's whole-widget layout handles and exports. This page-specific preview is available through the existing debug bridge; a general UI-preview browser/admin command remains unbuilt.

`UI/MenuInput` tracks independent input owners. Car input, camera zoom, car entry, garage entry, tuner and the legacy debug/trajectory bindings consult that ownership. Settings avoids the walking camera by opening only while driving, closes for car/avatar respawn and garage entry, yields to the console, and suspends for P or Roblox's menu. `CarInputController:SetSettings/GetSettings` is the intentional runtime preference API; the older Studio-only overrides remain available for existing tests.


> The modules in `src/ReplicatedStorage/Shared/` that other code requires.

| Module | What it holds |
|---|---|
| `Loader` | The shared half of both loaders: require, Init by Priority, Start in threads, and the Studio debug bridge |
| `Net` | The remotes registry: `event`, `unreliable`, `func`. The server creates them, the client waits |
| `Signal` | Events between modules: `new`, `Connect`, `Once`, `Fire`, `Wait`, `DisconnectAll` |
| `Config` | Every tuning number, one child module per feature, loaded on first use (`Config.Drift`) |
| `CarModel` | The car's shape and dimensions, built by code, shared so the server and client agree |
| `Cars` | Which archetype is active, how a key resolves, the live tune layer, the grip curve and the stat panel's data (`features/car-archetypes.md`) |
| `Road/Spline`, `Road/SplineGen` | The spline road (`T-132`, in progress) as pure maths: one continuous curve from curvature, grade and bank knots along arc length, the ground and normal under any point, and the seeded generator that lays it in sections with no crossing and no traps, over the mountain range (`Road/Ground`, `Road/Range`) toward its passes (T-238; the old descent planner and the belts mountain went with `features/legacy-removal.md`). `Config.Spline` and `Config.Range` hold its numbers. `Road/SplineParts` lays the same road as parts: the tests' yardstick, and a stand-in to look at before the mesh |
| `Drift/SplineWorld` | The car's world on the spline road (`T-134`): ground, walls and push-out from the curve's maths, wrapped round `World.live` for everywhere else. `DriftController:UseSpline` switches to it; `DebugSpline` reads where the car is on the curve |
| `Road/SplineMesh`, `Drift/SplineRoadView` | The spline road drawn on each client (`T-135`): one mesh surface per 480-stud chunk, copied into a fixed-size mesh once built (a client has about 640 tiles of 128 triangles in all, images included (`Config.Spline.Mesh.Budget`, T-273); the road builds in one kept growable mesh and the ground takes what is left; a chunk uses 1 600 to 3 600), barriers and dashes as plain parts, a parts fallback; the view keeps the road from `Drift/RoadBehind`'s setting behind the car (T-230) to `Drift/RoadAhead`'s ahead (the same four steps both ways since T-263, 3 000 to 9 600 studs; chunks past `Mesh.Near` drawn at `Mesh.Far`'s coarser detail), dropping road behind first when memory runs short **Since T-274** each chunk is opaque content made from a fixed-size template, so a drawn chunk holds no mesh memory and no growable mesh is kept |
| `Road/RoadTexture` | The tarmac's and the road-side gravel's texture painted in code into one shared EditableImage, and where the double yellow runs (T-268, T-270, `features/road-surface.md`) **Since T-274** the tarmac is an uploaded image (the same pixels), so it holds no mesh memory; the code painting stays for the gravel band and as `__tarmac_painted` |
| `Road/SplineGrove` | Groves (`T-183`): the trees and bushes on a widened runoff, placed from each section's grove seed by every device alike, drawn into the chunk's mesh (no parts), their trunks solid to `Drift/SplineWorld`. `GroveTests` checks them |
| `Road/SplineTurnFit` | Pure terrain preflight for sharp turns (`T-199`): samples the mountain (`Road/Ground`) beside and ahead of the completed candidate. `SplineGen` decorates detached copies with cloned scenery streams, includes the real escape/next-leg continuation, ranks up to three safe radii, retries `Ground.TurnRetries` locations, then records any preferred-limit fallback. Plan samples overlay the source and hash buckets copy on read; rejected previews cannot change the emitted road. `SplineTurnTests` checks isolation, exact emitted measurements, ranking, bounded retries, crossing safety and replay |
| `Road/SplineStraights` | The road's long straights (`DR-12`, `features/road-shape.md`), behind `Range.StraightCap`: counts them as `SplineGen` lays the road (a run of `LongStraight` studs within `StraightBand`, per climb and per descent) and, once a climb's or descent's allowed one is used, says which sections fit (`held`, `fits`): `_track`, random, contour and follow choices take only those. Off, it is never made and the road is exactly as before. `RoadShapeTests` measures every long straight, flicks, walls, cut and fill on `RangeTests`' seeds |
| `Road/SplineClimbFlow` | A climb that flows (`DR-16`, `features/climb-flow.md`), behind `Range.ClimbFlow`: when `SplineGen._planRange` surveys a climb leg, `weave` plans the line the road keeps to along it (the leg swung up and down the face in phrases of linked and smaller bends, sized by the hillside and the room to old road, its start fitted to the ground read once across the leg, cut back where a cheap follower predicts it would dig in); `at` is that line for `_weaveAt`; `earth` and `run` judge `_track`'s options on the cut and fill they leave, past the limits only when nothing else is clear. Its own stream (`frng`). Off, it is never called and the road is exactly as before. `ClimbFlowTests` checks the switch, determinism and the earthwork, and drives the car down a climb |
| `Road/GrassTexture` | The grass's texture (`T-187`): the painted grass tile (`Config.Spline.Grass.Image`) loaded once into one `EditableImage` every chunk shares, its corners set to `Shade`; grass faces map it in world studs, with `blotch` lightening or darkening each grass vertex so tiles never repeat alike; every other face samples the plain corner. `SplineMeshTests` checks the mapping and the tile |
| `Road/SplineSequence`, `Controllers/SplineRoadController` | The endless run on the spline road (`T-136`): the spline as a sequence of pieces for `RoadService`, which then lays no parts and sends sections on `RoadSpline`; the client controller replays them into the curve the car drives on and the view draws |
| `Cars/Garage` | The tuner's eight sliders **and every rule about what a tuned car may be**. Shared so the client draws from it and the server validates against it (`features/car-tuner.md`) |

Loaders: `ServerScriptService/Main.luau` loads `Services/`, `StarterPlayerScripts/Client.luau` loads `Controllers/`. Both call `Init()` on every module in `Priority` order (highest first, nothing yields), then `Start()` on each in its own thread. A module that fails to load is warned about and skipped.

## Wheel marks (T-207)

`StarterPlayerScripts/Drift/Wheels.luau` places each mark span perpendicular to that wheel's actual rendered contact travel, projected onto its ground plane. It preserves the natural angle-dependent body-right projection down to `Config.Fx.Marks.MinWidthRatio` (0.25), so the narrowest ribbon is one quarter of its configured normal width (1.2 to 0.3 studs; trench 1.9 to 0.475). The complete body-local transform preserves the contact centre through body pitch, roll and suspension movement. A bounded motion fallback covers stationary starts; stable endpoint ordering avoids a ribbon flip on reversal. `Cut`, reattachment and cleanup reset the direction history. Ordinary updates retain trail history and allocate no instances.

Three fixed emitter anchors per wheel keep smoke, dust, grass and dirt at their existing offsets while the mark endpoints rotate. Names and parents are in `CONTRACTS.md`. At one built smoking surface, the budget is 8 instances per wheel, 46 per car (T-265, T-269: every mark is a `Drift/GroundMarks` ribbon, not a trail); `Clear` removes them all. Green and brown grass marks remain mutually exclusive. `DebugState.patchResidualY` measures the fixed source through the full body-local transform and wheel lift.

`FxTests` checks projected width through both slip signs, near-sideways motion, banks, sprung pitch/roll, moving/rest/reverse transitions, fixed particle sources, gates and allocation cleanup. Lane3 also measured a moving client fixture; the measured result and visual review boundary are recorded in `features/car-fx.md`.

## Registries

Where each kind of thing is listed in code, so nothing gets scattered.

| What | Module |
|---|---|
| Remotes | `Shared/Net` (names in `CONTRACTS.md`) |
| Config and tuning | `Shared/Config`, one child module per feature |
| Sounds | (not built yet) |
| Asset ids | (not built yet) |
| Analytics events | (not built yet) |
| Live config keys | (the config wrapper; keys and live values in `live/EXPERIENCE.md` "Configs") |
| Timed releases | (not built yet) |
| Update log | (only if the game has one, `PROJECT.md`) |

## Studio tools

> What tests and agents can reach (docs/old/workflow/TESTING.md).

- **Debug bridge members:**
  - Server, `game.ServerStorage.DebugBridge:Invoke(...)`: `PlaygroundService:DebugState()`, `DebugWalk(stepId, lateral, every)`, `DebugBounds()` and `DebugObstacles()`, `TrackService:DebugState()` and `DebugRoadWidths(lines?)`, `CarService:DebugState()`, `DebugRespawn(userId?)`, `DebugCross(world?, userId?)` (puts the car in the other world), `DebugGroundUnder(position)` and `DebugBelieve(userId, position)` (tells the server it has agreed a car is there -- every question about which world a car is in hangs off that one position, and a test with no client cannot send a `CarState` the movement check would accept), `RoadService:DebugState()`, `DebugAdvance(position)`, `DebugAdvanceTo(n)`, `DebugGenerator()`, `DebugPieces()`, `DebugPress(want, userId?)` (presses the start button through the real handler, guards and all), `DebugJoin(userId)` / `DebugLeave(userId)` (a second driver with no car behind it, because Studio gives a test one player), `DebugTick()` and `DebugClearLimits()`, and `DebugDriftTests "useCar" <key>` (moves the SERVER's car and re-dresses every live one). `DebugRunTests` takes `"run"` or `"drive"` and **needs a playtest with a player in it**.
  - Client, `game.Players.LocalPlayer.PlayerScripts.DebugBridge:Invoke(...)`: `DriftController:DebugState()`, `DebugDrive(inputs, seconds, opts)`, `DebugParked()` (the car's pitch and roll, the ground's normal under it, each wheel's lift and each drawn tyre's gap to the ground, the drawn body: T-191), `DebugCurveScan(from?, every?)` and `DebugCurvePose(s, d)` (grade and bank along the spline road, and a car pose on it, for picking spots), `DebugReset()` (asks the server for a respawn; where a car goes is not the client's to say) and `DebugTeleport(cf)` (moves it without asking, to prove the server rejects that), `CarInputController:DebugState()`, `DebugSetInput(steer, handbrake)`, `DebugClearInput()`, `DebugDrag(offsetPx, originPx)` (the real gesture, not a bypass), `DebugTravelPx(sensitivity?)` and `DebugSettings(mode?, sensitivity?)` (stands in for the settings screen), `CarCameraController:DebugState()`, `DebugProbe(opts)` (settles a throwaway rig against a car held at a fixed slip: `{ slipDeg, speed, seconds, fps, blend, yawDeg, sweepSeconds }`, where `blend` overrides `CamVelocityBlend` for that run only), `DebugRoadProbe(opts)` (drives a made-up car down the live spline road, or a straight test road laid from `profile = { { len, gradeDeg }, ... }`, through a throwaway rig: `{ from, to, speed, fps, every, sightMax, config, compare, profile, carSize }`, reporting the camera's height over the road, where the road shows past the car's body, how far ahead it stays in sight, how many pixels the 60 studs past the next hilltop take, and the lift's smoothness, before and after the road lift with `compare = true`; DR-14) and `DebugRecord(seconds)` (watches the live camera and returns the worst frame: position step, view turn, roll step, and the car's distance from the screen centre).
  - **Two LocalScripts in `Drift/` carry their own bridges,** because the client loader's `DebugBridge` resolves loaded Controllers and neither is one: `PlayerScripts.TunerBridge` (the car tuner) and `PlayerScripts.RoadHudBridge` (`Invoke("DebugState")`, `Invoke("DebugPress")` -- the start button, pressed through its real handler).
  - Client, the sky: `SkyController:DebugHold(t)` holds the cycle at `t` seconds in (noon 60, sunset 130, midnight 200, sunrise 270), `DebugSpeed(k, t?)` runs it `k` times as fast, `DebugResume()` puts it back on the server's clock; `SkyController:LightsOn()` and `HeadlightsController:DebugState()` (each car: on, fade level, beams in the body's frame, pods, glowing lenses, in the garage).
  - Tests: `Debug<Name>Tests` reaches `ServerScriptService/Tests/<Name>Tests`.
- **Test profiles:** none yet; there is no DataService.
- **Admin commands:** none yet.

## Vendored libraries

> One row per library in `src/` (docs/old/workflow/CODING.md "Third-party code"). Source is its GitHub repo, like `github.com/owner/name`, so Rocco can check for new releases; local patches are what we changed, or "none".

| Library | Version | Source | Local patches |
|---|---|---|---|
| Cmdr, at `src/ServerStorage/Cmdr` (the admin console, `features/admin-console.md`) | v1.13.1 | `github.com/evaera/Cmdr` | `CmdrClient/DefaultEventHandlers.luau`: looks up `TextChatService.TextChannels.RBXSystem` when an announcement arrives instead of waiting for it on require, which hung the client forever on a place still on LegacyChatService; with no channel, an announcement goes to the console window. `LICENSE` added beside it (MIT) |

## World and streaming

**Built by code at runtime.** The playground is created by `PlaygroundService` from one layout module (`ServerScriptService/Playground/Layout.luau`), which holds every position and size; no gameplay code holds a coordinate. This keeps the world in git, identical in every lane and place, and changeable in a commit.

Named spots come from `PlaygroundService:GetSpot(name)`, never from coordinates in the code that uses them (`WORLD.md` "Named spots").

`StreamingEnabled` is **off**: the playground is small and the car moves fast enough that streaming in surfaces under it would be felt as the ground failing a ray.
