# Feature: One long straight a climb or descent

**Status:** built 2026-12-11 (DR-12) behind `Range.StraightCap`, measured below. On in the card's branch so the user can compare it in a lane; with it on, `RangeTests` fails two road checks on its seeds (doubling back, a trench), so it does not ship on until that is settled. Off, the road is exactly today's. **Owner task:** DR-12.

## Goal

The road keeps the layout it has: legs across the face, hairpins where the hill offers them, flowing as it does. What changes is that a long straight happens at most once on each climb and each descent, so the road never settles into straight after straight.

The user, 2026-12-11: *"the general layout/design of the downhill isn't bad. it flows pretty great depending on seed. i really do just want to avoid those long straights that can form from happening more than 1 time per climb/descent"*. This replaced the first proposal the same day (random bends along the legs, or legs that hug the hillside), which changed the whole shape: the user wants the layout kept.

## Where long straights come from

Measured on today's road (`RoadShapeTests`, switch off): `RangeTests`' 16 road seeds, 50 000 studs each (802 544 in all), and seed 7 again out to 100 000. A long straight is a run of 400 studs whose heading stays within 10 degrees; runs that overlap are one straight, so a long gentle sweep counts once.

- **351 long straights** on the 16 roads, 339 of them generated (12 are on seed 7's recorded drive): 215 on climbs, 124 on descents, over 73 climbs and descents. That is 4.6 a climb or descent; **54 of the 73 have more than one**.
- **The worst:** 15 in one climb (seed 2's first, from the start to 18 000 studs), 13 (seed 12), 12 (seed 14), 11 (seeds 6, 10 and 13). The longest is 3 624 studs (seed 10, a descent on old legs). Seed 7 to 100 000: 42 (30 generated), at most 10 in one.
- **What laid them** (whatever laid most of each): a climb's leg 165, a descent's leg 67, old legs 44 (36 of them mostly a contour bend's 160-stud straight), a tight hairpin's own legs 31, a hairpin with its 260-stud run out 23, the run to a pass 5, a wait after a refused turn 3, a straighten 1. No escape or rescue laid one. Climbs have the most because their legs have no weave.

**Do 400 studs and 10 degrees catch what the user calls a long straight?** They catch a lot: many of today's are 400 to 500 studs along a climb's leg. How other numbers would count today's 16 roads (generated road only):

| Length, band | Long straights | A climb or descent |
|---|---|---|
| 300 studs, 10° | 568 | 7.8 |
| 400, 5° | 240 | 3.3 |
| **400, 10° (built)** | **339** | **4.6** |
| 400, 15° | 385 | 5.3 |
| 600, 10° | 150 | 2.1 |
| 800, 10° | 72 | 1.0 |

## How it plays

Each climb and each descent may have one long straight, the first one that forms, and it runs as long as it would have. After it, a nearly straight stretch grows to 250 studs at most, and then the road bends out of its 10-degree band before it is 400 long: on a leg it swings off the line and the line's own pull brings it back, a gentle S, keeping the leg's layout and its hairpins.

## Left out

- The layout: leg lengths, how often the road zigzags, hairpins and tight hairpins, the weave, valley floors and the run to the pass are unchanged.
- The first proposal's random bends along legs and hillside-hugging legs: dropped by the user.
- The client: it only replays what the server lays.

## Rules and numbers

All new values in `Config.Range`; no existing value changes, so with the switch off the road is exactly today's (measured: the same knots on all 17 roads).

| Value | Built | What |
|---|---|---|
| `StraightCap` | true (in the branch) | the rule below; false is today's road |
| `LongStraight` | 400 studs | a run this long whose heading stays within `StraightBand` is a long straight |
| `StraightBand` | 10 degrees | between the run's most-left and most-right heading |
| `StraightGuard` | 250 studs | once the allowed one is used, the longest a nearly straight run may end a section on |
| `StraightBreak` | 600 studs | along a leg, when nothing that keeps the guard is clear: the widest radius taken first |
| `StraightAllowed` | 1 | long straights allowed per climb and per descent |

- **Counting** (`Road/SplineStraights`): as each section is laid, the heading is read every 8 studs and, at each, the run back from it within the band. A run that reaches `LongStraight` without overlapping the last counted straight is a new one; one that overlaps it is that one carrying on.
- **A climb** is the road on the face of the ridge ahead; **a descent** the road on the face of the one behind, heading for the ridge ahead (`Range.shape`'s ridge against `Range.ridgeAhead`, split on the valley floor). It is read at the road's end and never goes back to one it has left, so a road that falls back onto a valley floor is still on its climb. The count starts again at each, with the counted straight carried in if the road is still on it. (This is the generator's own descending state and target ridge, read point by point, so the generator and `RoadShapeTests` count the same.)
- **The guard, as built:** once the allowed long straight is used, a section is laid only if it *fits*: read along it, the run never reaches `LongStraight`, and where it ends the run is within `StraightGuard` (both from the counted straight's end where they overlap). Along a leg, `_track` lays the best option that fits; if none that fits is clear, the best turning at `StraightBreak` or tighter (counted as a guard fallback). A random straight is cut to the room the run has left (none below the shortest), and a random bend, contour bend or follow bend that does not fit is passed over. Every other check (crowding, escape, how far off the hillside) still applies.
- **Why not as first specced** ("a run that reaches `StraightGuard` takes, for its next section, only options turning at `StraightBreak` or tighter"): measured on the 16 roads, it left 295 of the 405 then counted, with 53 of 71 climbs and descents still over. A section is 60 to 165 studs and a 600-stud bend needs about 115 to turn 10 degrees, so runs that set the guard off at 250 ended at 400 to 600; and a 600-stud bend one way then the other stays within the band and is still the straight.
- **Not guarded:** planned hairpins (their run out, a tight hairpin's legs), and the layouts laid only when nothing else fits (the escape and the rescue). Those still happen when they must; each is counted (`stats.guardFallbacks`) and `RoadShapeTests` lists the straights over them.

## Server and client

Server only: `SplineGen` chooses, clients replay the knots.

## Contracts

None.

## Testing

`RoadShapeTests` (`run()`, or `road()` for the report) measures every long straight, flicks, walls, cut and fill on `RangeTests`' road seeds (1 to 16, 50 000 studs) and seed 7 to 100 000; `RangeTests` and `SplineContourTests` are the road's checks. Measured 2026-12-11 in lane 4, today against the guard on (`StraightGuard` 250):

| | Today (switch off) | Guard on |
|---|---|---|
| Same knots as today, switch off | 17 of 17 roads | |
| Long straights, 16 roads | 351 | 92 |
| Climbs and descents over one | 54 of 73 | 17 of 74, **0** bar planned turns' own |
| Most in one climb or descent | 15 | 4 (tight hairpins' legs) |
| Longest straight | 3 624 | 2 232 (the climb's allowed one) |
| Seed 7 to 100 000: straights, over one | 42, 4 | 17, 1 (0 bar planned) |
| Left-right flicks per 1 000 studs | 1.83 | 2.47 |
| Walled in, climbs / descents (studs) | 225 / 75 | 1 600 / 600 |
| Deepest cut, climbs / descents | 64 / 42 | 111 / 97 |
| Highest fill, climbs / descents | 38 / 140 | 49 / 101 |
| Escapes, rescues, guard fallbacks | 0, 0, 0 | 0, 0, 1 |
| Slowest section to choose | 61 ms | 62 ms |
| `RangeTests` road checks | all pass | **2 fail** |

- **`RangeTests` with the guard on:** "no doubling back" fails (2 times, at most 1; furthest 516, seeds 4 and 14), and "no deep trench" fails (832 studs over 60 deep on seed 3, at most 600; deepest 111, at most 150). Stalls, crossings and climbing against descending pass. With `StraightGuard` 300: one road boxes itself in (seed 4 at 17 375 studs) and it doubles back 4 times (furthest 1 763).
- **Most of what fails is downstream, not held:** a different road anywhere changes every leg after it. Seed 4's doubling back is on a climb's leg before that climb's straight was used (the guard was not holding), seed 3's trench is on old legs after a climb's leg survey found none, and at 300 seed 7's 328-stud cut (to 100 000) is on a descent's leg the guard was not holding.
- **On 32 more seeds** (17 to 48, 50 000 studs each), the same measures: today doubles back 4 times (furthest 1 332) with 0.06% of the road over 60 deep (longest 336, deepest 91); with the guard, 4 times (furthest 586), 0.04% (longest 208, deepest 89). No stalls either way. The slowest section rose from 70 to 111 ms. Today's road would fail "no doubling back" on those seeds too.
- **`SplineContourTests`:** 7 of 10 today (three already fail on main: the third climb's hairpins, cuts and fills under 60, the third climb's walls); 7 of 10 with the guard, a different three (cuts and fills, the third climb's walls, the 600-stud gain taking 4 800 studs).
- **In a lane:** lane 4, seed 2 (15 long straights in its first climb today, 1 with the guard; 5 on its whole 50 000 studs against 26). A quiet one-player playtest: the live road's pieces match the guarded road section for section, the client draws it, no script errors. The user compares it with the Main place on the same seed (admin console `seed 2`).

## Open questions

- **Ship it on?** It does what the user asked (no climb or descent has a second long straight bar a hairpin's own), but `RangeTests` fails two road checks on its seeds with it on, and climbs and descents are walled in more on those seeds (on 32 others, no worse than today). The user's call, after trying seed 2 in the lane.
- Whether 400 studs and 10 degrees match what the user calls a long straight: today's counts by other numbers are above.
- A tight hairpin's lead and legs are a long straight of their own (22 of the 92 left); the guard never touches a planned hairpin.
