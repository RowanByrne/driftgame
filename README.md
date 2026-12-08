# Drift

A Roblox game made with Rocco.

## Working on it

Open the game in Rocco and say what you want in its chat. Rocco's agent plans the work as cards, builds each one,
and gives you a Studio window to try it in before it joins the game.

## What's here

| | |
|---|---|
| `docs/game/` | What the game is: the pitch, the design, the roadmap, decisions. Start with `PROJECT.md`. |
| `docs/guides/` | How the work is done: phases, coding, testing, UI, the world, releasing. |
| `src/` | The game's code. Lync copies it into Roblox Studio as it changes. |
| `default.project.json` | Tells Lync which `src/` folder goes where in Studio. |
| `AGENTS.md` | The rules AI agents follow on this game. |
| `assets/`, `pipeline/`, `live/`, `tools/ui/` | The game's art and sound sources, how they were made, its live-ops notes, and UI tools. |
| `docs/old/` | What the game had from before the Rocco app: kept to look things up, never followed as rules. |

The Studio place files are in `places\`, next to this folder. They aren't in git: the game is built from the code
here, so every change is saved and can be undone.
