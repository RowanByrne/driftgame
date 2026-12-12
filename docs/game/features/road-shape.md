# Feature: One long straight a climb or descent

**Status:** built 2026-12-11 (DR-12) behind `Range.StraightCap`, on. A long straight is 600 studs within 10 degrees since 2026-12-12 (the user's pick, DECISIONS.md). With it on, every `RangeTests` road check passes on its seeds; climbs and descents are walled in more than today (below). Off, the road is exactly today's. **Owner task:** DR-12.

## Goal

The road keeps the layout it has: legs across the face, hairpins where the hill offers them, flowing as it does. What changes is that a long straight happens at most once on each climb and each descent, so the road never settles into straight after straight.

The user, 2026-12-11: *"the general layout/design of the downhill isn't bad. it flows pretty great depending on seed. i really do just want to avoid those long straights that can form from happening more than 1 time per climb/descent"*. This replaced the first proposal the same day (random bends along the legs, or legs that hug the hillside), which changed the whole shape: the user wants the layout kept.

## Where long straights come from

Measured on today's road (`RoadShapeTests`, switch off): `RangeTests`' 16 road seeds, 50 000 studs each (802 544 in all), and seed 7 again out to 100 000. A long straight is a run whose heading stays within 10 degrees; runs that overlap are one straight, so a long gentle sweep counts once.

- **At 600 studs: 153 long straights** on the 16 roads (150 generated, 3 on seed 7's recorded drive): 102 on climbs, 48 on descents, over 73 climbs and descents; **37 of the 73 have more than one**. The most in one is 9 (seed 10); seed 2's first climb has 8 (792, 736, 848, 1 240, 632, 696, 992 and 1 896 studs). The longest is 3 624 (seed 10, a descent on old legs).
- **At 400 studs** (first measured): 351 (339 generated), 54 of 73 with more than one, at most 15 in one (seed 2's first climb).
- **What laid them** (at 400; whatever laid most of each): a climb's leg 165, a descent's leg 67, old legs 44 (36 of them mostly a contour bend's 160-stud straight), a tight hairpin's own legs 31, a hairpin with its 260-stud run out 23, the run to a pass 5, a wait after a refused turn 3, a straighten 1. No escape or rescue laid one. Climbs have the most because their legs have no weave.

How other numbers count today's 16 roads (generated road only):

| Length, band | Long straights | A climb or descent |
|---|---|---|
| 300 studs, 10° | 568 | 7.8 |
| 400, 5° | 240 | 3.3 |
| 400, 10° (first built) | 339 | 4.6 |
| 400, 15° | 385 | 5.3 |
| **600, 10° (built)** | **150** | **2.1** |
| 800, 10° | 72 | 1.0 |

## How it plays

Each climb and each descent may have one long straight, the first one that forms, and it runs as long as it would have. After it, a nearly straight stretch grows to 375 studs at most, and then the road bends out of its 10-degree band before it is 600 long: on a leg it swings off the line and the line's own pull brings it back, a gentle S, keeping the leg's layout and its hairpins.

## Left out

- The layout: leg lengths, how often the road zigzags, hairpins and tight hairpins, the weave, valley floors and the run to the pass are unchanged.
- The first proposal's random bends along legs and hillside-hugging legs: dropped by the user.
- The client: it only replays what the server lays.

## Rules and numbers

All new values in `Config.Range`; no existing value changes, so with the switch off the road is exactly today's (measured: the same knots on all 17 roads).

| Value | Built | What |
|---|---|---|
| `StraightCap` | true | the rule below; false is today's road |
| `LongStraight` | 600 studs (400 until 2026-12-12) | a run this long whose heading stays within `StraightBand` is a long straight |
| `StraightBand` | 10 degrees | between the run's most-left and most-right heading |
| `StraightGuard` | 375 studs (250 with 400) | once the allowed one is used, the longest a nearly straight run may end a section on |
| `StraightBreak` | 600 studs | along a leg, when nothing that keeps the guard is clear: the widest radius taken first |
| `StraightAllowed` | 1 | long straights allowed per climb and per descent |

- **Counting** (`Road/SplineStraights`): as each section is laid, the heading is read every 8 studs and, at each, the run back from it within the band. A run that reaches `LongStraight` without overlapping the last counted straight is a new one; one that overlaps it is that one carrying on.
- **A climb** is the road on the face of the ridge ahead; **a descent** the road on the face of the one behind, heading for the ridge ahead (`Range.shape`'s ridge against `Range.ridgeAhead`, split on the valley floor). It is read at the road's end and never goes back to one it has left, so a road that falls back onto a valley floor is still on its climb. The count starts again at each, with the counted straight carried in if the road is still on it. (This is the generator's own descending state and target ridge, read point by point, so the generator and `RoadShapeTests` count the same.)
- **The guard, as built:** once the allowed long straight is used, a section is laid only if it *fits*: read along it, the run never reaches `LongStraight`, and where it ends the run is within `StraightGuard` (both from the counted straight's end where they overlap). Along a leg, `_track` lays the best option that fits; if none that fits is clear, the best turning at `StraightBreak` or tighter (counted as a guard fallback). A random straight is cut to the room the run has left (none below the shortest), and a random bend, contour bend or follow bend that does not fit is passed over. Every other check (crowding, escape, how far off the hillside) still applies.
- **`StraightGuard` with 600:** scaled with the length, 250 to 375, leaving 225 studs to bend out of the band. 450 (the same 150-stud room as at 400) passes `RangeTests` on its seeds too, but over 32 more seeds it doubled back 9 times (today's road: 4) and its slowest section took 112 ms; 375 doubled back 4 times, 61 ms.
- **Why not as first specced** ("a run that reaches `StraightGuard` takes, for its next section, only options turning at `StraightBreak` or tighter"): measured at 400 on the 16 roads, it left 295 of the 405 then counted, with 53 of 71 climbs and descents still over. A section is 60 to 165 studs and a 600-stud bend needs about 115 to turn 10 degrees, so runs that set the guard off ended past the length; and a 600-stud bend one way then the other stays within the band and is still the straight.
- **Not guarded:** planned hairpins (their run out, a tight hairpin's legs), and the layouts laid only when nothing else fits (the escape and the rescue). Those still happen when they must; each is counted (`stats.guardFallbacks`) and `RoadShapeTests` lists the straights over them.

## Server and client

Server only: `SplineGen` chooses, clients replay the knots.

## Contracts

None.

## Testing

`RoadShapeTests` (`run()`, or `road()` for the report) measures every long straight, flicks, walls, cut and fill on `RangeTests`' road seeds (1 to 16, 50 000 studs) and seed 7 to 100 000; `RangeTests` is the road's checks. Measured 2026-12-12 in lane 4, a long straight being 600 studs, today against the guard on (`StraightGuard` 375):

| | Today (switch off) | Guard on |
|---|---|---|
| Same knots as today, switch off | 17 of 17 roads | |
| Long straights, 16 roads | 153 | 64 |
| Climbs and descents over one | 37 of 73 | 9 of 76, **0** bar planned turns' own |
| Most in one climb or descent | 9 | 4 (tight hairpins' legs) |
| Longest straight | 3 624 | 2 904 (a climb's allowed one) |
| Seed 7 to 100 000: straights, over one | 20, 4 | 8, 1 (0 bar planned) |
| Left-right flicks per 1 000 studs | 1.83 | 2.12 |
| Walled in, climbs / descents (studs) | 225 / 75 | 525 / 550 |
| Deepest cut, climbs / descents | 64 / 42 | 56 / 109 |
| Highest fill, climbs / descents | 38 / 140 | 34 / 63 |
| Escapes, rescues, guard fallbacks | 0, 0, 0 | 0, 0, 3 |
| `RangeTests` road checks | all pass | **all pass** |
| ... stalls, ridges crossed, climbing / descending | 0, 28, 53% / 44% | 0, 30, 52% / 45% |
| ... doubling back (at most 1, 600 studs) | 0 | 0 |
| ... over 60 deep (at most 1%, 600 long, 150 deep) | 0.01%, 32, 64 | 0.04%, 272, 109 |
| Slowest section to choose | 70 ms | 49 ms |
| **32 more seeds** (17 to 48): stalls, doubling back | 0, 4 (furthest 1 332) | 0, 4 (furthest 506) |
| ... over 60 deep, longest, deepest | 0.06%, 336, 91 | 0.04%, 288, 107 |
| ... slowest section | 70 ms | 61 ms |

- On the 32 more seeds today's road would itself fail "no doubling back" (4 times, the furthest 1 332); with the guard it doubles back as often, never as far.
- **At 400 studs** (2026-12-11, `StraightGuard` 250) the guard left no climb or descent over one bar planned turns' own too, but walled in 1 600 studs of climbs and 600 of descents and failed two `RangeTests` checks: doubling back (2 times, at most 1) and the trench (832 studs over 60 deep on seed 3, at most 600).
- A different road anywhere changes every leg after it, so walls, cuts and fills move seed by seed both ways: most of the walls left are on seeds 2 (475 and 350) and 7 to 100 000 (625 and 250).
- **In a lane:** lane 4, seed 2 (its first climb has 8 long straights today, 1 with the guard). At 400 studs a quiet one-player playtest on seed 2 laid the guarded road piece for piece in the live game, the client drew it, no script errors; at 600 the playtest was skipped (Studio's test runs hung across the lanes on 2026-12-12). The user compares it with the Main place on the same seed (admin console `seed 2`).

## Open questions

- Climbs and descents are walled in more with the guard (1 075 studs over the 16 roads against 300), though no `RangeTests` check fails.
- A tight hairpin's lead and legs are a long straight of their own; the guard never touches a planned hairpin.
