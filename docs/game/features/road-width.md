# Feature: Road width that varies

**Status:** in progress (DR-8: steps 1 and 2 of 4 built). **Owner task:** `feature/road-width-that-varies-8`.

## Goal

The road eases narrower through tight cliff and twisty stretches and wider on the sweepers you drift
(the plan said open sweepers and round hairpins: see step 2 for why that changed), then back to normal, so the road has a rhythm and the narrow bits feel committing. Not squiggly:
it narrows where it makes sense and widens again (the user, 2026-12-11).

## How it plays

- Most of the road is the normal 50 studs, kerb to kerb.
- In places it eases in to the narrowest, or out to the widest, over a hundred studs or more, holds there,
  and eases back. The edge never kinks: the grass, gravel bevel, edge lines, K-rails, trees and the car's
  own grip all move with the tarmac's edge.

## The plan (DR-8)

1. **Width that eases smoothly along the road** (built): the width is one more eased track on the road's
   curve, sent with each section, and everything that reads the tarmac's edge reads it there. Where it
   narrowed was a stand-in: stretches of 500 to 1 000 studs, each narrow, normal or wide at random.
2. **Narrow and wide where it fits the road** (built and measured): the stand-in replaced by the road's
   own character (`SplineGen._width`):
   - **narrow** on a tight cliff edge (gravel and a rail above the drop), a carved apex (rock to the
     tarmac's edge), or a twisty stretch: a bend of radius 200 or less within 250 studs of the last
     such bend's end, so a run of tight bends closes in from its second bend on
   - **wide** on a sweeper you drift (radius 340 to 400). The gentler sweepers (600 to 2000) are about
     40% of the road: widening them too left it wide for 53 to 73% of its length (measured), so they
     stay normal
   - **normal** on a round hairpin (radius 100 or less, turning 120 degrees or more; a narrow stretch
     still holding carries on through it); on a tight hairpin (its shape is laid for 50); and anywhere else. The plan had
     round hairpins wide, but widened (to 62, and to 56) the inside of a few crowded the ground the
     road's own fill shapes there, and the barriers missed a drop or stood on level ground
     (SplineGenTests, measured 2026-12-12); at 50 every barrier check passes
   - a narrow or wide stretch holds 200 studs past the section that set it, so it never flickers. The
     ease starts where the section does, so a hairpin widens through its entry.
3. **Barriers, trees, map and scoring follow the width:** checked and finished (most already follow from
   step 1: the K-rails, trees, edge-line scoring in hairpins and the road map's search).
4. **Tune the narrowest and widest with the user.**

## Left out

- The no-crossing clearance (`SplineGen.limits`) still uses the normal width: the widest road's extra 6
  studs a side fit inside the 20-stud `ClearanceGap`.
- The generator's planning reads (the drop beside a section, the contour survey, a turn's fit) read the
  normal width, so the width moves no other choice: the curve, mountainside and dressing are the road
  they were.
- A tight hairpin's own shape (`Road/TightHairpin.build`) is laid for the normal width, so a section with
  one aims for normal. Its island reads the width where it is.

## Rules and numbers

In `Config.Road`:

| | | |
|---|---|---|
| `Width` | 50 | studs, normal. The user's number (DECISIONS 2026-11-04); the plan keeps it |
| `WidthNarrow` | 40 | studs, 5.6 car widths. First guess, to tune with the user |
| `WidthWide` | 62 | studs, 8.7 car widths. First guess; also sizes the searches for the tarmac's edge |
| `WidthRate` | 0.08 | studs of width per stud of road, averaged over an ease (1.5x at smoothstep's steepest) |
| `WidthSweeperMax` | 400 | studs of radius, the gentlest sweeper that widens |

Measured on four 20 000-stud roads (seeds 3, 31337, 77, 1234): normal 52 to 64% of the length, wide 10
to 17%, narrow 8 to 18%, easing between them the rest; 0.4 to 0.7 stretches off normal a km. A client's
replay has the same width to the stud.

The width is eased (smoothstep) between its knots, like the runoff, so its slope is continuous. A change
too big for one section carries on into the next.

**The painted tarmac** is painted for 50 studs. On any other width the outer half of each side (the
outermost of the mesh's four strips) is mapped stud for stud from the edge, so the edge lines and the dusty
edge keep their size; only the middle half, plain tarmac, stretches or squeezes (`RoadTexture.uv`).

## Server and client

The server's generator chooses the width (`SplineGen._width`, its own random stream) and writes it into
each section as `wd`; clients replay it with the rest of the section and choose nothing.

## Contracts

- `Spline.Section.wd`: width knots `{ds, w, ...}`, the last at `len`. Optional: missing, the width holds.
- `Spline:widthAt(s)`, `halfAt(s)`, `halfSlopeAt(s)`, `widestIn(s0, s1)`.
- `SplineSequence:locate` returns the half width as a fourth value; `RoadService:PieceAt` carries `half`.
- `Hairpins.edgeLine(spline?, s?)` and `BendDrift.wheelsOut(ds, side, edge?)`.

## Platform risks

None.

## Art and sound

None new.

## Testing

In a lane, on a run: `spline:widthAt(s)` sampled along the road shows the stretches and their eases; the
drawn tarmac's edge vertices sit at `halfAt(s)`; the car's ground probe calls a point tarmac exactly out to
`halfAt(s)`. `SplineTests` and friends still pass on hand-made roads (no `wd`: 50 throughout).

## Where step 2 is (2026-12-12)

Built and measured. The road checks, run in a playtest's server, match the normal-width baseline:
SplineGenTests' barrier checks all pass once round hairpins keep the normal width (above). Steps 1 and
2 go to the user together in the lane.

**The user's memory question (13 GB after a 12-hour playtest):** that playtest had hung starting (the
Studio MCP plugin failed to load in PlayServer and PlayClient, in every lane that day). A parked run
sampled for 9 minutes idle held the process flat (5 043 to 5 003 MB); the client's and server's Lua heaps
only rose between collections. A read of the code found nothing that grows while idle, so the 13 GB was
the hung start, not the game.

## Open questions

- The narrowest and widest (step 4).
