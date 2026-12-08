# Docs

Every doc in this game, and what it holds. The rules for agents are in `AGENTS.md`, at the top of the repo.

## The game (`docs/game/`)

These are the game's own. They start as prompts: replace them with answers as the game takes shape.

| Doc | Holds |
|---|---|
| `PROJECT.md` | The game's details, read at the start of every session: name, code, phase, places, its own rules |
| `PITCH.md` | The idea in a few lines: the hook, who it's for, why they'd come back |
| `GDD.md` | The design: the core loop, pacing, what brings players back, and links to each feature's spec |
| `features/` | One spec per feature, copied from `_TEMPLATE.md` |
| `ROADMAP.md` | The phases, what each needs, and what's next |
| `DECISIONS.md` | What the user decided, one dated line each |
| `ARCHITECTURE.md` | The code as built: systems, controllers, shared modules, libraries |
| `CONTRACTS.md` | What code must agree on: saved data, remotes, tags, attributes, analytics events |
| `ART-DIRECTION.md` | The look: pillars, the world's style, the UI's style |
| `WORLD.md` | The map: areas and named spots |
| `UI-INVENTORY.md` | Every screen and component, and the settings menu |
| `AUDIO.md` | The sound: direction, and the list of sounds and music |
| `MONETIZATION.md` | What players can buy, and why |

## How the work is done (`docs/guides/`)

| Guide | Read it |
|---|---|
| `PHASES.md` | Starting a phase, or unsure what the current phase allows |
| `CODING.md` | Writing any Luau |
| `TESTING.md` | Before using Studio tools or starting a playtest |
| `UI.md` | Any UI work |
| `WORLD-BUILDING.md` | Laying out, building or changing the world |
| `PLATFORM-RISKS.md` | Anything players pay for, age ratings, chat and text, copyright |
| `RELEASING.md` | Before a publish, after one, and when one goes wrong |

## Workflows (`docs/workflows/`)

Guides the user added from Rocco's Workflows page, one per topic, listed in `INSTALLED.md` when there are any. One
takes the place of the guide above on its topic; a nested one (`ui/icons`) adds to its parent for that narrower work.
Rocco keeps these files: they're changed from Rocco, not by hand.

How Rocco itself works (cards, lanes, merging) isn't here: an agent runs `rocco help` for that.
