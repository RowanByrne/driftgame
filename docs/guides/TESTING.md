# Testing

Read this before testing anything in Roblox Studio.

The rule behind all of it: prove it by measuring, then leave the final look to the user.

## Studio and your place

- **Studio is reached through the Roblox Studio MCP:** `list_roblox_studios`, `execute_luau`, `start_stop_play`, `get_console_output`, `screen_capture` and the rest.
- **Several places are open at once.** Test only in the lane lent to your card: the place named `<CODE>-LaneN`. Find it with `list_roblox_studios` and pass its id to every call. How lanes are lent is in the app's guide: run `rocco help`.
- **The Main place (`<CODE>-Main`) is the user's own test place.** Never start or stop a playtest in it, and never change it. Reading its console when the user points you at something there is fine.
- **Never save a lane's place.** A lane's place is rebuilt from files; saving it bakes test leftovers into it.
- **Studio is for testing and inspecting:** playtests, console output, the instance tree, screenshots. Code goes in files (`CODING.md`).
- **With no lane available,** say so and work without Studio. Don't borrow another place.
- **Unpublished places have no data stores.** Saving runs in memory mode there; that's expected, not an error.

## Every playtest

1. **Check Studio has your code.** A lane's place holds the commit it was lent for, never your uncommitted edits. Commit first, and follow `rocco help` to get it into the lane. A playtest of old code proves nothing.
2. **Mark it quiet.** In the Edit datamodel run `workspace:SetAttribute("__agent_play", DateTime.now().UnixTimestamp)`, then start the playtest straight away. See "Quiet playtests".
3. **Exercise the change.**
4. **Read the console** (`get_console_output`) for errors and warnings.
5. **Stop the playtest.** Never leave one running: it blocks the lane and keeps Studio busy for the user.

## Prove it by measuring

- **Use numbers:** positions and distances, GUI `AbsolutePosition` and `AbsoluteSize`, `Camera:WorldToViewportPoint` projections, instance counts, attribute values, logs.
- **Inspect a running playtest** with `execute_luau` on the Server or Client datamodel. If the world is built by code, the Edit datamodel looks nearly empty: playtest to see the game.
- **Screenshot only to answer "does this look right?"** At most 3 per card, at most one retake each. Then report what you measured and tell the user where to look.
- **Report how you tested:** what you ran, what you measured, what you couldn't check.
- **If a number is off by more than 20%,** look for a coordinate mix-up or stale code before reporting it ("Gotchas").

## Quiet playtests

The user is often at the PC while agents test, so an agent's playtest makes no sound.

- When the game gets its first sound, give the sound module a check: if the playtest started within 60 seconds of `workspace.__agent_play`, play nothing. Do it in Studio only (`RunService:IsStudio()`), so published servers are unaffected.
- A playtest the user starts by pressing Play has no fresh marker, so it has sound.
- For a deliberate audio test, set `workspace.__studio_audio = true` and have the check honour it. Clear it afterwards.
- Forget the marker and the user hears your test.

## Reaching live game state

`execute_luau` gets its own copy of every module, so `require(...)` there can't see the running game's state. Two ways around it:

- **Attributes and values.** Have a system publish what tests need as attributes on its own instances, and read those.
- **A debug bridge.** In Studio only, the loader creates a `BindableFunction` (in `ServerStorage` on the server, in `PlayerScripts` on the client) that calls a named function on a named system and returns the result. Give systems a `DebugState()` function when that makes them easier to test. Record the bridge and those functions in `docs/game/ARCHITECTURE.md`.

A starting state helps too: a Studio-only attribute such as `workspace.__test_profile = "<name>"` that gives a brand-new player a named starting state (past the tutorial, say), so a playtest reaches normal play in about a second.

## Automated tests

- **What gets one:** saving, purchases, odds, and anything a player could exploit. Rerun them after changing that code, and say so in your report.
- **Where:** ModuleScripts in `ServerScriptService/Tests/`, each with a `run()` that returns whether it passed and a list of checks. Each one refuses to run outside Studio.
- **Deterministic:** fixed inputs and seeded random numbers. Data tests use a fake store and stand-in players, never a real player's save.

## Gotchas

- **A running playtest doesn't get file changes.** Stop it and start it again after a change.
- **Stale modules.** `execute_luau`'s `require` cache outlives file edits. To check a pure module's current source, clone it into `ServerStorage`, require the clone, then destroy it.
- **A call that blocks drops the connection.** An `execute_luau` that doesn't return within a few seconds fails, and the next call works again. Run slow work in a `task.spawn` that writes its result into a `StringValue`, return straight away, then poll that value with short calls.
- **Playtest won't start.** If `start_stop_play` hangs, start from the Edit datamodel with `StudioTestService:ExecutePlayModeAsync` inside `task.spawn`, and return straight away.
- **One player only.** Never start a multiplayer test (`StudioTestService:ExecuteMultiplayerTestAsync`, a local server with players) unless the user asked for one. It opens a server and a Studio window for each player, about 2 GB each, beside the lanes already open, and can overload or crash their PC. Check what needs two players by reading the server code, and by testing each player's side alone.
- **Camera changes get reverted** when made while an `execute_luau` call is running. Schedule them with `task.delay` and return.
- **UI coordinates:**
  - A ScreenGui with `IgnoreGuiInset` reports `AbsolutePosition` about 58 px higher than one without: the height of Roblox's top bar. Compare positions only within one coordinate space.
  - Mouse input through the MCP takes coordinates without the top bar: subtract it from a y measured in an `IgnoreGuiInset` gui.
- **UI measurements:**
  - `TextBounds` already includes every ancestor's `UIScale`. Don't multiply it in again.
  - `TextFits` reads false on a hidden label. Check only visible labels.
  - An image off screen or not parented can report `IsLoaded = false` forever. Put it on screen before checking.
  - A client viewport of 1 x 1 means the renderer stalled. Restart the playtest before trusting any pixel.
- **Captures:**
  - `BillboardGui`s don't show.
  - A capture during a playtest can leave the camera `Scriptable`. Put it back.
  - After moving the camera, hold the view for about 5 seconds before capturing, or distant terrain is still at coarse detail.
