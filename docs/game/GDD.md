# Game design

The map of the game's design: how the parts fit together. Keep it short. Each feature's detail lives in its own spec in `features/`, linked from here, and exact numbers live in the config modules (CODING.md). Started in the Core loop phase and kept current after that (docs/old/workflow/WORKFLOW.md). Replace each prompt with the answer.

## Overview

Drift is a car game about clean drifts. The player slides a low-poly car through corners, controlling speed and angle with the slide itself rather than the brake, and chases the feeling of a perfect, unbroken line. The cars are driven by our own movement code, not Roblox physics. Controls are simple enough for one finger on a phone, so the skill is in reading the corner and holding the slide, not in working the inputs. What sits on top of that feeling — progression, a meta game, the long-term scale — is deliberately undecided until the drifting feels right.

## Core loop

1. **Approach.** The player reads the next corner and builds speed on the way in. *(sees: the road ahead and current speed)*
2. **Break loose.** One input throws the car into a slide. *(does: a single held input)*
3. **Hold.** The player steers through the corner on the slide, bleeding and carrying speed with the drift angle. *(sees: the car's angle and the line it's drawing)*
4. **Catch.** The exit is caught cleanly and the speed carries into the next corner, or the drift breaks and the chain ends.
5. **Read back.** How clean the drift was is shown, and the player goes again.

**(proposed)** A free-roam run is endless; a scored run is 60 to 90 seconds. To settle after the first prototype.

## Systems

> Every feature, one line each, linked to its spec.

| System | What it does | Spec |
|---|---|---|
| Drift model and one-finger control | The car. The finger IS its rate of turn; the drift is momentum lagging behind, and a quadratic grip force pulling it back. **Built and approved** | `features/drift-model.md` |
| The playground | A flat plate with buildings, alleys and a ramp: the place the feel was proved in. **Built** | `features/drift-playground.md` |
| Car archetypes and stats | Four cars that measurably differ, each with its own body, plus the stat breakdown and the grip curve. **Built** | `features/car-archetypes.md` |
| The car tuner | Eight sliders named for what the driver feels, live on the next simulation step, and a garage of saved cars. **Built — a dev tool, not a player feature** | `features/car-tuner.md` |
| Track pieces and the endless road | Socket-to-socket pieces chosen against repetition, with a lookahead so the road cannot trap itself. **Specced, not built** | `features/track-generation.md` |
| The spline road | The endless road as one continuous curve: bends of any radius, smooth crests and banking, a mesh to see and the curve's maths to drive on. **In progress** (`T-132`) | `features/spline-road.md` |
| Road width that varies | The road narrows on steep cliffsides (40 studs) and widens on drift sweepers (62), as real mountain roads do; true hairpins fan out on the inside into a striped paved bowl, and the super-tight ones are lobes with their legs close; each side's grass follows its own ground; normal stays 50 studs. **Done** (DR-8) | `features/road-width.md` |
| Climbs that flow | Each climb leg swings up and down the face in runs of linked bends with smaller ones between, sized by the hillside, so a drift carries from bend to bend uphill as on the rutted descents; cuts kept brief. **Built, in a lane for the user's drive** (DR-16) | `features/climb-flow.md` |
| The mountain road | The spline road's setting: grass runoff, then a rock face, a hedge or a cliff drop, and K-rails in places; no side barriers. Japan's mountain roads first. **Specced** (`T-139`) | `features/mountain-road.md` |
| Sky and the day-night cycle | Roblox's own sky over the road, a 2-minute day and 2-minute night with 20-second sunrises and sunsets, the same for every player; headlights at night. **Specced** (`T-143`) | `features/day-night.md` |
| The mountain horizon | Three layers of low-poly ridges and a snow peak round the endless run, always on the horizon, and a valley floor below the cliffs. **Removed** 2026-11-16 (`T-243`): nothing is drawn in the distance for now | `features/horizon.md` |
| Drift score and the multiplier ladder | Points from slip × speed × surface, and a 1–9 ladder. **Specced, deliberately not built** (`DECISIONS.md`) | `features/drift-model.md` "Score" |

| Admin console | F2 opens Cmdr for admins, with commands for cars, runs, locations, scores, sky and diagnostics; player targets come first. **Built and approved** (`T-159`) | `features/admin-console.md` |
| Settings menu | Smoked-glass settings with steering mode, sensitivity and interface guidance. **Built and approved; feature closed** (`T-201`) | `features/settings-menu.md` |
| Road biomes | Linked steep-cliff, smaller-cliff and field stretches, with gentler terrain most of the time and matching ground, bends and rails. **Built, then rolled back on 2026-11-15; not in the game** (`T-203`, `DECISIONS.md`) | `features/road-biomes.md` |
| Ground-first mountain trial | One mountain the road is cut into, built two ways (our own mesh, Roblox Terrain) on the same stretch for the user to drive and pick. **Specced; awaiting plan approval** | `features/ground-trial.md` |
| Split Feed score sounds | Tape Deck rank tones and bank sounds with Cassette Relay clicks for individual events. **Proposed for lane review.** | [Split Feed score sounds](features/split-feed-audio.md) |

## Progression

> How the player grows: levels, unlocks and gates. How long each should take is in `PACING.md`.

Not decided. The user wants the drift feel proven first (see "Open after the prototype").

## Economy

> Every currency, where it comes from and where it goes. Prices and amounts are in the config modules; this shows the shape. Each source and sink is also an analytics event (ANALYTICS.md).

| Currency | Sources | Sinks |
|---|---|---|
| | | |

## Content

> What there is to find, collect or beat (items, areas, creatures, quests), with counts.

## World

> The places in the game and how the player moves between them, in a few lines. The detail (areas, routes, named spots, the map) is in `WORLD.md`.

## Social

> What players do with or around each other: playing together, trading, competing, showing off. Server size, private servers and teleports are in `live/EXPERIENCE.md` "Multiplayer"; what brings players back is in `RETENTION.md`.

## First five minutes

The player learns how to drive. That's all that's settled: the user's words were "not too important right now, we will revisit later".

To revisit once the drifting works, beat by beat, from join to the first reward.

### Open after the prototype

The user asked for these to be written down rather than guessed at now:

- How a player is taught to drift: a tutorial, a guided first corner, or just a forgiving space to try.
- What the first reward is, and when it lands.
- Meta progression: what the player grows, unlocks or collects.
- The "big scale group" direction — what the game is beyond a single run.
- Scored runs vs. free roam, and how a run is framed and ends.
- Whether other players share a server, and what they do around each other.
- How money is made (the cosmetic-only proposal in `PITCH.md` is a placeholder).
