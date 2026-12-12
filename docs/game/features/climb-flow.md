# Feature: Climbs that flow like the rutted descent

**Status:** built 2026-12-12 behind `Range.ClimbFlow`, on, in a lane for the user's drive; not merged. **Owner task:** DR-16.

## Goal

Climbs feel like the turquoise descent on the rutted slopes (the uphill study's reference, seed 343742320, pass 2): a driver can carry a drift from one bend into the next, left-right-left-right, with smaller bends between hairpins and some breathing room. Today's climbs hold a straight line along each leg between hairpins, so most of a climb is long straights.

The user, 2026-12-12: bring the flowing, squiggly character of the rutted downhill roads into uphill generation, combining the study's A (sustained linked corners) with B's smaller directional changes between hairpins; keep the mountain; allow short, controlled cuts; fit for streaming generation, with no seven whole-route simulations in the live loop.

## How it plays

Along each climb leg the road swings up and down the face in phrases: a run of linked bends (about 340 to 430 studs apart along the leg, three to five bends), then two or three smaller ones, then linked again. Near a hairpin the swing dies away, so every hairpin is met from the surveyed line as before, and it eases out under the crest. On a steep face, or where the leg below is close, the bends are smaller or the road holds its line. The hairpins, the legs' layout, the run to the pass and every descent are laid by the same code as before.

## Left out

- The mountain, its height function and every landscape number: unchanged.
- Descents, hairpins (fans, lobes, tight ones), the run to the pass: unchanged code. A different climb can still move where the next descent starts, so descents differ seed by seed (measured below).
- Any search over whole routes: each leg's line is planned once, from the ground across that leg.

## Rules and numbers

All in `Config.Range` (`ClimbFlow...`); `Road/SplineClimbFlow` is the module, with small hooks in `SplineGen._planRange`, `_weaveAt` and `_track`. Off, the road is main's knot for knot.

**The line, planned once a leg** (`ClimbFlow.weave`, when `_planRange` surveys a climb leg):

| Value | Built | What |
|---|---|---|
| `ClimbFlowLinkedWave` | 680 to 860 studs | a whole wave of the linked bends, along the leg (drawn per leg from `frng`, the flow's own stream: four draws a leg) |
| `ClimbFlowLinkedLean` | 1.0 | their swing off the leg, rise over run (headings up to 45 degrees off it) |
| `ClimbFlowLinkedWaves` | 2.5 | waves a linked phrase, or as many half waves as the leg has left (three bends at least) |
| `ClimbFlowSmallWave`, `...Lean`, `...Waves` | 460 to 600, 0.75, 1.5 | the smaller bends between |
| `ClimbFlowLinkedFirst` | 1 | a leg starts with a linked phrase |
| `ClimbFlowAllow`, `ClimbFlowRoom` | 40 studs, 0.6 | a phrase is linked only where the face's rise over the swing is within `Allow` (at `Room` of the full swing), smaller where that fits, calm where neither does |
| `ClimbFlowEase`, `ClimbFlowCrestEase` | 250, 300 studs | the swing grows in after a hairpin and dies away before the next; it eases out under the crest's margin |
| `ClimbFlowStep`, `...Cell`, `...Reach` | 20, 20, 160 studs | the ground is read once along the leg every 20 studs, and across it up to 160 up and down the face |
| `ClimbFlowPhases` | 8 | starts tried; the one whose swing best fits the ground is kept (up the face where a gully would want filling, down it round a spur) |
| `ClimbFlowGrade`, `ClimbFlowTol`, `ClimbFlowEarth`, `ClimbFlowTrims` | 7 degrees, 6, 12 studs, 3 | a cheap stand-in for the road following the ground (grade and grade-rate limited, looking `FollowAhead` on) predicts the misfit: past `Tol` costs, past `Earth` the swing there is cut back, three times at most |
| `ClimbFlowRoomEvery`, `...RoomStep`, `...RoomReach` | 4 samples, 60, 720 studs | how far up and down the face old road is (the leg below, near a hairpin); a swing toward it is held to what leaves room for the 560-stud straight every section must keep clear. Without it the road swung at the leg below, found nothing clear and boxed itself in |

**The guard, every section along a flowing leg** (`_track`):

| Value | Built | What |
|---|---|---|
| `ClimbFlowCurveCost` | 1 | bends cost less than on other legs (`TrackCurveCost` 4), so the road follows the line |
| `ClimbFlowCheck` | 12 | options judged on their earthwork (8 elsewhere), and up to 12 more as they are reached |
| `ClimbFlowCutTol`/`Cost`, `FillTol`/`Cost`, `EndTol`/`Cost` | 22/7, 10/6, 10/5 | a stud of cut, fill, or ending off the ground past these costs this much: a brief cut buys a bend, and the road comes back to grade soon |
| `ClimbFlowCutMax`, `ClimbFlowFillMax`, `ClimbFlowRun` | 28, 23, 150 studs | past these (or deeper than 20 for longer than `Run`) an option is laid only if nothing else is clear; then the swing is dropped for half a wave and the options judged again, so the road keeps to the surveyed line; past the limits still, the best as if there were no guard (in a trench the least earthwork is straight up the fall line, out of the leg) |

## Server and client

Server only: `SplineGen` chooses, clients replay the knots. Deterministic: the same seed is the same road (checked in Studio against the offline harness, knot for knot).

## Contracts

None.

## Testing

`ClimbFlowTests` (`run()`, pure maths; `drive` in a playtest): the switch off is main's road knot for knot (fingerprints of seeds 1 to 4 taken from main 8d9ad0f), a seed is one road, no stall on `RangeTests`' 16 roads, and the flowing legs at most 2% more than 20 studs off the ground; `drive` puts the real car model down a climb with `RunTests`' autopilot.

**Offline, on current main (8d9ad0f), the same seeds both ways** (the uphill study's harness rebuilt on today's code, `E:\Drift-road-study\uphill\DR-16`; Studio lays the same knots). Climbs, seeds that finished both passes both ways:

| | 96-seed cohort today | proposed | 96 unseen today | proposed |
|---|---|---|---|---|
| Linked pairs / 10 000 studs | 0.67 | 1.13 (+0.32 to +0.60) | 0.66 | 1.13 (+0.33 to +0.60) |
| Smaller pairs / 10 000 studs | 1.52 | 2.88 | 1.45 | 2.89 |
| Climbs with 3 / 4 linked bends in a row | 12% / 3.7% | 20% / 5.8% | 12% / 3.2% | 23% / 5.8% |
| Long-straight share | 28.2% | 13.2% | 28.4% | 12.5% |
| More than 20 off the ground | 1.11% | 0.84% | 1.20% | 1.14% |
| Cut deeper than 20 / filled higher than 20 | 1.01% / 0.10% | 0.76% / 0.08% | 1.04% / 0.16% | 1.02% / 0.12% |
| Climbs with a cut run past 150 studs | 31% | 19% | 26% | 29% (not significant) |
| Flicks / 1 000 studs (the rutted descent: 2.18) | 0.88 | 1.56 | 0.88 | 1.60 |
| Stalls (all 288 seeds, both arms) | 2 | 2 | | |

(95% intervals from a paired bootstrap over whole seeds.) Where the line actually swings (more than 10 studs) it is 0.11% more than 20 off the ground and walls nothing in; what earthwork the flowing legs leave is at their ends next to hairpins, where they keep the surveyed line as today's do. Descents, laid by the same code, differ seed by seed because the climb before them ends somewhere else; over all 288 seeds none of their numbers moves beyond chance (more than 20 off the ground 1.70% to 1.85%, -0.16 to +0.49 points; linked pairs 0.72 to 0.74), though single descents swing both ways (the deepest cut on a descent, 438 today on one seed, 381 with it on another).

**Cost**, 32 seeds one at a time: a step's median 1.47 ms today, 1.65 with it, p99 10.5 and 11.3, worst 26.8 and 26.7; a whole two-pass road 919 ms against 973 (+6%). The line costs 0.9 ms a leg (worst 3.4). The study's selection laid seven whole two-pass roads a seed (about 6 400 ms).

**In lane 1** (build 1c6c7d6, 2026-12-12). Studio lays the offline harness's knots exactly (seeds 1 to 4 fingerprinted both ways; the piece number at every drive point below the same). Passing: `ClimbFlowTests` 5/5 (flowing legs 0.45% more than 20 off the ground on the 16 roads, none stalled; worst step 49.5 ms on, 123.9 off), `RangeTests` 18/18, `RoadShapeTests` 3/3, `SplineGenTests` 10/10, `HairpinTests` 45/45, `TightHairpinTests` 39/39, `TightTurnTests`, `OffRoadTests` 8/8, `SplineTurnTests` 9/9, `HairpinHintTests` 12/12, `GroundTests` 19/19, `RunoffGroundTests` 5/5, `RailCrashTests` 5/5. Failing with the switch off as well (main's): `RunTests`' fall off the side (16/17), `SplineMeshTests`' mesh budget, `SplineTests`' section cost on this PC (mean 4.6 ms off, 4.8 on; the median road's worst 28.4 and 28.5), and two of `SplineContourTests`. Changed by the switch:
- `SplineContourTests` (seed 7's third climb, after the recorded drive) 8/10 off, 7/10 on: the gorge check now passes, but its run to the pass, unchanged code reached somewhere else, cuts 84 deep and walls in 850 studs where main's 125.
- `SplineTests`' tight edges: 21 of 821 points of one tight cliff edge where the ground falls less than the check reads (the edge is chosen on drops read every `DropSample`; the curvier climb dips between them).
- `SplineMeshTests`' hazard panels: a K-rail run reaches the end of its 8 000-stud road, so its far panel is not built yet (a test edge).

The car, `RunTests`' autopilot driving the real model (`ClimbFlowTests.drive`): the best sequence (seed 1332119961, 39 800 to 43 400), seed 343742320's pass-2 climb (28 455 to 33 500) and descent (48 925 to 52 500), a typical climb (2100506993, 2 000 to 7 000) and the worst case (1754320807, 28 500 to 31 000): 0 steps off the tarmac, airborne, against a wall or stuck; at most 6.0 studs off the centre line; 28 to 125 studs/s. On today's road the typical seed's autopilot drive stuck against a wall at piece 30. Offline, on every climb: crest sight distance unchanged (5th percentile 155 studs both), bank at most 10 degrees with the same rate, and no grade change a car at 110 studs/s would leave the ground over.

## Open questions

- The user's drive: whether the linked runs carry a drift, and whether the smaller bends between them are too busy or too few.
- Four-bend runs are still rarer than three (about one climb in seventeen): the hillside rarely leaves room for a whole linked phrase.
