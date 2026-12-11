# Feature: One long straight a climb or descent

**Status:** specced 2026-12-11. Not built. **Owner task:** none yet.

## Goal

The road keeps the layout it has: legs across the face, hairpins where the hill offers them, flowing as it does. What changes is that a long straight happens at most once on each climb and each descent, so the road never settles into straight after straight.

The user, 2026-12-11: *"the general layout/design of the downhill isn't bad. it flows pretty great depending on seed. i really do just want to avoid those long straights that can form from happening more than 1 time per climb/descent"*. This replaced the first proposal the same day (random bends along the legs, or legs that hug the hillside), which changed the whole shape: the user wants the layout kept.

## Where long straights come from

Read from the code, not yet measured (the first job is to measure it, below):

- **Along a leg** (descents since T-326, climbs since T-332), `SplineGen._track` follows the surveyed line and pays `Range.TrackCurveCost` for every curve, so where the line is straight it lays straights or 1 000 to 2 000-stud bends. Climbs have no weave at all (`ClimbWeaveOff` 0), and on descents the weave fades out over the last 300 studs before each hairpin and the first 250 after it, and is cut down on steep faces.
- **Escapes**: 260 studs straight (`Spline.EscapeLength`) when no section fits.
- **Possibly** the run straight for a pass (up to `Range.DirectReach`, 1 800 studs), and the old legs a climb falls back to.

## How it plays

Each climb and each descent may have one long straight, the first one that forms. After it, wherever the road would run on straight, it bends instead: on a leg it swings off the line and back, a gentle S, and keeps the leg's layout and its hairpins.

## Left out

- The layout: leg lengths, how often the road zigzags, hairpins and tight hairpins, the weave, valley floors and the run to the pass are unchanged.
- The first proposal's random bends along legs and hillside-hugging legs: dropped by the user.
- The client: it only replays what the server lays.

## Rules and numbers

All new values in `Config.Range`; no existing value changes, so with the switch off the road is exactly today's.

| Value | Proposed | What |
|---|---|---|
| `StraightCap` | true | the rule below; false is today's road |
| `LongStraight` | 400 studs | a run this long whose heading stays within `StraightBand` is a long straight |
| `StraightBand` | 10 degrees | between the run's most-left and most-right heading |
| `StraightGuard` | 250 studs | once the allowed one is used, a run this long only takes sections that turn |
| `StraightBreak` | 600 studs | the widest radius a section counts as turning at |
| `StraightAllowed` | 1 | long straights allowed per climb and per descent |

- **A climb** is from the valley floor to the pass; **a descent** from the pass (or the crest the road starts on) to the valley floor: the generator's own `descending` state and the ridge it heads for. The count starts again at each.
- **The guard:** once the allowed long straight is used, a nearly straight run that reaches `StraightGuard` takes, for its next section, only options turning at `StraightBreak` or tighter. In `_track` that means its straight and gentle options (radius over `StraightBreak`) are left out for that section, and it picks the best of the rest, so the road bends off the line and the line's own pull brings it back. Among random sections, the straight is skipped. Every other check (crowding, escape, how far off the hillside) still applies.
- **Not guarded:** planned hairpins, and the layouts laid only when nothing else fits (the escape and the rescue). Those still happen when they must, and each is counted and reported, so a seed that keeps needing them shows.

## Server and client

Server only: `SplineGen` chooses, clients replay the knots.

## Contracts

None.

## Testing

On `RangeTests`' road seeds (1 to 16, `ROAD_LENGTH` each) plus seed 7, the same seeds with the switch off and on:

1. **First, today's road:** every long straight, with its length, whether it is on a climb or a descent, and what laid it (a descent's leg, a climb's leg, the run to a pass, an escape, an old leg, a valley floor). This says where the guard has to work, and whether the proposed numbers catch what the user sees.
2. **With the guard:** long straights per climb and per descent (the goal: never more than one, bar escapes and rescues, which are listed), the longest straight, and left-right flicks per 1 000 studs (curvature changing side, both sides under 600 studs radius).
3. **Health, against today:** every `RangeTests` road check (stalls, crossings, climbing against descending, falls back, trenches), studs walled in on climbs and descents, deepest cut and fill, escapes, and the slowest section to choose (`worstMs`). The guard ships on only if every road check passes.
4. **In a lane:** a quiet playtest on a seed that had several long straights, no errors in the console. The user compares it with the Main place on the same seed (admin console `seed`).

## Open questions

- Whether 400 studs and 10 degrees match what the user calls a long straight: the measurement in step 1 lists today's, to check against.
