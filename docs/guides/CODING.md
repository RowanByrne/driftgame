# Coding

Read this before writing or changing any code in `src/`.

This game's own modules are described in `docs/game/ARCHITECTURE.md`. What other code relies on (remotes, tags, attributes, saved data, analytics events) is in `docs/game/CONTRACTS.md`.

## Source and sync

- Code lives in `src/`. `default.project.json` maps each folder to a Studio service, and Lync syncs it into the place.
- A `.luau` file is a ModuleScript unless its first line is `--@script:server` (a server Script) or `--@localscript` (a LocalScript). Use `--@localscript` in `StarterPlayerScripts`, `StarterCharacterScripts` and `StarterGui`: `--@script:client` makes a Script that Roblox runs twice there. Rojo's `.server.luau` and `.client.luau` names don't work: such a file stays a ModuleScript.
- Lync also syncs `.json`, `.yaml` and `.toml` (ModuleScripts returning their data), `.txt` (a StringValue), `.csv` (a LocalizationTable) and `.rbxm` / `.rbxmx` models. Anything else is skipped.
- Instances in a synced folder that have no file of their own are left alone. A file replaces only the instance with its name.
- **Code changes go in files only.** Never edit a script in Studio, and never push code into a place with `execute_luau`: neither reaches git.

## Layout

```
src/ReplicatedFirst/                                  runs first on the client (loading screen)
src/ReplicatedStorage/Shared/Config.luau              the game's name and every tunable value
src/ReplicatedStorage/Shared/Remotes.luau             the one place remotes are made and found
src/ReplicatedStorage/Shared/                         other modules both sides use
src/ServerScriptService/Main.luau                     server loader (--@script:server)
src/ServerScriptService/Systems/                      one ModuleScript per server system
src/ServerStorage/                                    server-only assets and modules
src/StarterGui/                                       UI placed by hand, if any
src/StarterPlayer/StarterPlayerScripts/Main.luau      client loader (--@localscript)
src/StarterPlayer/StarterPlayerScripts/Controllers/   one ModuleScript per client controller
src/StarterPlayer/StarterCharacterScripts/            scripts that restart with each character
src/Workspace/                                        world content kept in files
```

## Systems and controllers

This is the pattern to follow. `Systems/Welcome.luau` and `Controllers/WelcomeLabel.luau` are the worked example: copy their shape.

- **The server loader** requires every ModuleScript in `Systems/` in name order, calls every system's `Init()`, then every system's `Start()`. The client loader does the same over `Controllers/`.
- **`Init()`** sets up the module's own state. It makes no calls into other systems, because they may not be ready yet, and it doesn't wait on anything.
- **`Start()`** connects events and begins work. By now every `Init()` has run, so calling other systems is safe.
- **One job per module.** A new feature is usually one new system, one new controller, and its values in Config. Don't add a second loader script.
- **Only loadable modules go in `Systems/` and `Controllers/`.** Helpers a system owns go in a folder beside them, named for the feature.
- **Split big modules.** When one grows past a few hundred lines, give it a folder of helpers: one shared state module, one module per job. The system keeps only `Init`, `Start` and its public functions.
- **Record each system's public functions** in `ARCHITECTURE.md`.

```lua
local Coins = {}

function Coins.Init()
	-- set up own state
end

function Coins.Start()
	-- connect events, begin work
end

return Coins
```

## Config

- Every tunable value lives in `Shared/Config.luau`: speeds, prices, cooldowns, limits, the game's name.
- No magic numbers scattered in code. If a value might ever be tuned, it's in Config with a name that says what it is.
- When Config grows large, split it into one tuning module per feature, required from Config.

## Remotes

- `Shared/Remotes.luau` is the only place RemoteEvents are made (on the server) and found (on the client): `Remotes.get("Welcome")`. Never call `Instance.new("RemoteEvent")` anywhere else.
- Names are flat, in the form `<Feature><Action>`: `ShopBuy`, `PetEquip`.
- List every remote in `CONTRACTS.md`, with its direction and arguments.

## Server rules

- **The server is the authority.** The client asks; the server checks and applies. Never trust a value a client sends: positions, prices, results, timings.
- **Every handler for a client's remote** checks the type of every argument, limits how often each player may call it, and survives junk. Try new handlers with garbage calls.
- **Anything a client decides that pays out** (a catch, a score, a win) gets a server check, such as whether it was possible in the time taken.
- **Limits and cooldowns are keyed by UserId**, so rejoining doesn't reset them.
- **No `InvokeClient`.** A client can hang it forever.
- **Purchases:** `ProcessReceipt` grants each receipt exactly once, across retries and servers. If the grant can't be saved, return `NotProcessedYet`. Keep checkout closed where nothing can be saved, such as an unpublished place.
- **Prices on screen** come from `MarketplaceService` for that player, never from a number in code.
- **Debug code runs only in Studio** (`RunService:IsStudio()`).

## Saving

Build saving as one system that everything else goes through. A well-known profile library is fine if it keeps these rules; record the choice in `ARCHITECTURE.md`.

- **One key per player**, saved on a timer (every few minutes), on leaving and on shutdown. Never on every action.
- **Session lock.** Loading a profile takes a lock, and every write checks the lock is still ours. A dead server's lock expires, so a crash costs a rejoin, not a lockout.
- **One write at a time per player.** A rejoin waits for the previous session's final save.
- **Retry, then fail loudly.** Leaving and shutdown (`BindToClose`) share one path that ends in the final save.
- **Memory mode** (nothing saved) only in Studio or an unpublished place. A live server never falls back to it: if it can't load a profile, it retries, then kicks with a message to rejoin. It never pretends to have saved.
- **Versions.** Profiles carry a version number. A change to the saved shape ships with a migration tested on data saved by the previous version, and a line in `CONTRACTS.md`.
- **Cap anything that grows without end** (logs, histories), or give it its own store.
- **Limits.** Roblox limits storage per game, the size of a value, and requests per minute. They change: check Roblox's current data store docs before designing around them.

## Conventions

- **Names:** PascalCase for modules and their functions, one module per file, the file named for the module. Studio-only attributes start with `__`.
- **Contracts move first.** A change to `CONTRACTS.md` or `Shared/` that other code builds on goes in as its own small commit, before the code that uses it.
- **Tags and attributes** other code reads are listed in `CONTRACTS.md`.
- **Input:** every action works with keyboard and mouse, touch, and gamepad from its first version. Check Roblox's current input docs for the recommended API before binding actions.
- **Third-party code** is copied into `src/`. Record each library's version, source and local changes in `ARCHITECTURE.md`.
- **The world:** gameplay code never holds world positions. It reads named spots (`WORLD-BUILDING.md`).
- **Sounds:** play them by name through one module that holds the ids, so a missing id is silent instead of an error, and playtests can be made quiet (`TESTING.md`).
- **Text players see** lives in text objects or one strings module, never glued together from pieces, so it can be translated later.
