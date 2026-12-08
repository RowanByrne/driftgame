# Phases

Read this when starting a session, and before proposing work, to see what fits the game's current phase.

A game goes through six phases, in order: Concept, Pitch, Prototype, Production, Launch, Live.

The current phase is the "Phase" row of the "At a glance" table in `docs/game/PROJECT.md`. When the user passes a gate, change that row to the next phase's single word (Rocco shows it in its sidebar) and add a line to `docs/game/DECISIONS.md`.

## Rules for every phase

- **The user decides at every gate.** Before asking, write a short review in chat: what's done, what was measured, open risks, and a recommendation. Never move the phase on your own.
- **The phases are a starting point.** The user may skip, merge or reorder them; what they say wins.
- **Going back is fine.** If the game stops being fun in Production, return to Prototype instead of piling on content.
- **Write the docs as you go.** Each phase's docs are part of its work, not a cleanup afterwards.
- **Out-of-phase ideas go in `docs/game/ROADMAP.md` under "Later"**, not into the current work.
- **Flag platform risks early** (`PLATFORM-RISKS.md`): at the pitch, in every feature spec, and before every publish. How much risk to take is the user's call.
- **Design analytics events with the feature they measure**, and list them in `docs/game/CONTRACTS.md` "Analytics events". Never bolt them on at the end.

## 1. Concept

- **For:** turning a loose idea into one the user wants to make.
- **Allowed:** talking it through, looking at comparable Roblox games, proposing 2 or 3 directions when the idea is open, filling in `PROJECT.md`.
- **Not yet:** code, art, a pitch document.
- **Gate:** the user picks a direction and says to write the pitch.

## 2. Pitch

- **For:** deciding what the game is, and why it can work on Roblox, before any code.
- **Allowed:** writing `docs/game/PITCH.md`: the hook in one sentence, the core loop in 3 to 5 steps, who it's for, 2 or 3 games it borrows from and what it takes from each, why players come back, how it makes money, the launch scope, the biggest risks, and the 3 to 5 numbers that will show the game works (day-1 retention, session length, purchase rate). Also a first `ROADMAP.md`. Push on weak spots: a vague hook, no reason to return, a scope too big for weeks.
- **Not yet:** code, art.
- **Gate:** the user approves `PITCH.md`.

## 3. Prototype

- **For:** finding out whether it's fun, as fast as possible.
- **Allowed:** the core loop from the pitch, playable, with placeholder art, plain placeholder UI, and only the world the loop needs as a gray blockout (`WORLD-BUILDING.md`). The loop's section of `docs/game/GDD.md`, a spec per loop feature in `docs/game/features/`, and first versions of `ARCHITECTURE.md` and `CONTRACTS.md`.
- **Rules:** speed over polish, but the code is real. Server authority, contracts and tests still apply (`CODING.md`, `TESTING.md`), because this code ships. Tuning numbers live in Config, never in the logic.
- **Not yet:** final art, anything for sale, content beyond what the loop needs.
- **Gate:** the user plays the first five minutes and says go, change or stop.

## 4. Production

- **For:** building the launch scope in `ROADMAP.md`. It runs in three parts, in this order.
- **Content.** Each feature gets a spec in `features/`. The world is built from a layout the user approved in `docs/game/WORLD.md`. Set `ART-DIRECTION.md` before the first art and `AUDIO.md` before the first sounds. Build the first-time experience from join to the first reward. Fill in `MONETIZATION.md` with the user early, so features leave room for what will be sold. UI stays plain until its look is set: its job is to settle what each screen shows on every supported device (`UI.md`).
- **Finished UI.** In the order `UI.md` gives: a concept sheet the user picks sets the look (`ART-DIRECTION.md`), the sheet gives the component list (`UI-INVENTORY.md`), the components are built once, then each screen is finished out of them. The user may set the look as early as they like. A restyle never changes what a screen does.
- **Things for sale.** Every launch offer, the shop and what each purchase grants, as designed in `MONETIZATION.md`. The user sets prices. The agent never spends Robux. `PLATFORM-RISKS.md` has what Roblox requires around purchases.
- **Rules:** `main` must always play. Scope that isn't in the launch list goes to "Later". A feature isn't done until its analytics events fire.
- **Gate:** the launch scope is done, the user approves every screen, and every offer works end to end in a private published test.

## 5. Launch

- **For:** going public without losing player data or money.
- **Allowed:** the launch checks in `RELEASING.md`, fixes they turn up, the game page. Start early: some of Roblox's checks take days.
- **Not yet:** new features.
- **Gate:** the user publishes publicly. Record the date in `PROJECT.md`.

## 6. Live

- **For:** keeping players coming back and shipping updates safely.
- **Allowed:** updates through the pre-publish checks in `RELEASING.md`, update notes when the user wants them, watching the game after each publish.
- **Weekly:** review the key numbers from the pitch with the user and let them steer `ROADMAP.md`.
- **Rules:** publish often, so the live game doesn't fall far behind `main`. A change to how data is saved ships with a migration tested on saved data from the previous version. Anything that loses data, money or access comes before all other work.
- **Gate:** none. This phase is ongoing.
