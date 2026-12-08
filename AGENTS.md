# Agent rules

A Roblox game made with Rocco. Its Luau code is in `src/`, and Lync copies it into Roblox Studio as it changes. Git
holds the code and every text file; place files and big art live in the game's folder next to this repo, outside git.

These rules are for whichever coding agent the user works with: Claude Code, Codex, Gemini CLI or another.
`CLAUDE.md` and `GEMINI.md` only point here.

**This game's details are in `docs/game/PROJECT.md`:** its name, code, phase, ports and its own rules. Read it before
any work.

**How Rocco works is in Rocco's own guide, not in this repo.** Run `rocco help` (a worker runs `rocco help worker`)
and follow it for cards, checkouts, lanes, testing in a lane, talking to the user and merging. It always matches the
Rocco you're running in. If anything here disagrees with it, the guide wins.

## The game's folder

```
<Game>\
  repo\          this repo, always on main. Docs and merged code. Nobody writes code here directly.
  work\<name>\   a card's own checkout of this repo, where its code is written
  lanes\laneN\   checkouts that Studio places stay open on, lent to a card to test in
  places\        Studio places: <CODE>-Main.rbxl is served from repo\, <CODE>-LaneN.rbxl from lanes\laneN
```

Rocco makes the lanes, the places and each card's checkout, runs Lync and opens Studio. The folder can move, so never
write an absolute path or a drive letter into a file or script.

## Who does what

| The user | The agent |
|---|---|
| Decides direction: the idea, features, the look, names and prices players see | Proposes, plans, builds, tests, and keeps the docs current |
| Plays the game and says yes or no at each phase gate (`docs/guides/PHASES.md`) | Proves work by measuring, and says what to look at |
| Picks art and sounds | Offers choices, and uses only what the user picked |
| Publishes to players, and changes the game's settings on Roblox's site | Runs the checks before a publish (`docs/guides/RELEASING.md`), never publishes |

## Talking to the user

The user reads you in Rocco, and may not be a programmer.

- **Lead with results:** what's finished, a line each, then what needs their decision or couldn't be checked. Then
  stop.
- **Plain words about the game:** what they'll see and do in it, not the code. No commit hashes, file paths or test
  tallies unless they ask or it changes what they should do.
- **One question at a time,** and only when the work needs the answer.
- Short paragraphs, `-` bullets, **bold** for the few words that matter. Never ALL CAPS.

## Rules

**Git**
- Never `reset --hard`, `checkout --`, `restore`, `clean`, `stash` or force-push to get a clean tree. Commit changes
  you understand; show the user anything unexplained and ask before committing it.
- Merge into `main`, never rebase it or rewrite it.
- Commit messages say what changed for the player, in a short line.

**Code**
- Code changes go in files under `src/`; Lync syncs them into Studio. Never push code into a place with
  `execute_luau`, and never rely on edits made in Studio: they aren't saved to git.
- A `.luau` file is a ModuleScript unless its first line is `--@script:server` (a server Script) or `--@localscript` (a LocalScript, for `StarterPlayerScripts` and the like).
  `default.project.json` says which `src/` folder lands in which Studio service.
- Follow `docs/guides/CODING.md`: systems and controllers with `Init` and `Start`, values in `Config`, remotes
  through `Remotes`, and the server never trusts what a client sends.
- Code against `docs/game/CONTRACTS.md` (saved data, remotes, tags, attributes). A change to a contract updates the
  doc in the same commit.

**Studio**
- Studio is reached through the Roblox Studio MCP. Without it, say so and work without Studio. Read
  `docs/guides/TESTING.md` before using its tools.
- **The Main place is the user's:** they play there. Test in the lane lent to your card, never in Main, and never
  touch a place `docs/game/PROJECT.md` lists as hands-off.
- Never save a lane's place, never leave a playtest running, and leave nothing behind in a place.
- Prove behaviour with numbers: positions, sizes, counts, console lines. Screenshot only to answer "does this look
  right?", and leave the final look to the user.

## Docs

`docs/README.md` lists every doc. Read the guide before the work it covers:

| Read | When |
|---|---|
| `docs/game/` | What this game is, for any work on it |
| `docs/workflows/INSTALLED.md` | Before any guide below, if it exists: a workflow added there takes the place of the guide on its topic, and a nested one adds to it |
| `docs/guides/PHASES.md` | Starting a phase, or unsure what the current phase allows |
| `docs/guides/CODING.md` | Writing any Luau |
| `docs/guides/TESTING.md` | Before using Studio tools or starting a playtest |
| `docs/guides/UI.md` | Any UI work, with `docs/game/ART-DIRECTION.md` and `docs/game/UI-INVENTORY.md` |
| `docs/guides/WORLD-BUILDING.md` | Laying out, building or changing the world, with `docs/game/WORLD.md` |
| `docs/guides/PLATFORM-RISKS.md` | Anything players pay for, age ratings, chat and text, copyright |
| `docs/guides/RELEASING.md` | The user is about to publish, or something published broke |

Keep them current:
- **New feature:** its own spec in `docs/game/features/<name>.md`, copied from `_TEMPLATE.md`. Don't grow one giant
  design doc.
- **User decision:** one dated line in `docs/game/DECISIONS.md`, so it isn't reopened later.
- **New system, remote or saved value:** `docs/game/ARCHITECTURE.md` or `docs/game/CONTRACTS.md`, in the same commit.
- **Passed a phase gate:** change the Phase row in `docs/game/PROJECT.md`.
- **Wrong doc:** fix it when you notice. A stale doc misleads every agent after you.

Anything another session or PC must know goes in this repo, not in an agent's own memory. Game-only rules go in
`docs/game/PROJECT.md`.
