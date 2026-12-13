# Feature: Road width that varies

**Status:** done (DR-8: every step built and on main, the widths kept as built, 2026-12-12). **Owner task:** `feature/road-width-that-varies-8`.

## Goal

The road changes width where a real mountain road does: narrow where it is cut into a steep cliffside,
wide through tight hairpins and on the sweepers you drift over gentler ground, normal elsewhere; and the
grass beside it follows its own ground on each side, with a deep apron outside a hairpin. Not squiggly:
it narrows where it makes sense and widens again (the user, 2026-12-11). Then, sending step 2 back on
2026-12-12: "research how road width changes irl ... larger depth and width in tight hairpins, and
thinner sections on steep cliffsides. Also, logically apply these adjustments to the width of the grass".

## How it plays

- Most of the road is the normal 50 studs, kerb to kerb.
- In places it eases in to the narrowest, or out to the widest, over a hundred studs or more, holds there,
  and eases back. The edge never kinks: the grass, gravel bevel, edge lines, K-rails, trees and the car's
  own grip all move with the tarmac's edge.

## The plan (DR-8)

1. **Width that eases smoothly along the road** (built): the width is one more eased track on the road's
   curve, sent with each section, and everything that reads the tarmac's edge reads it there. Where it
   narrowed was a stand-in: stretches of 500 to 1 000 studs, each narrow, normal or wide at random.
2. **Narrow and wide where it fits the road** (built; sent back once and rebuilt from real roads): the
   stand-in replaced by what a real mountain road does there (`SplineGen._width`):
   - **wide** through a tight hairpin (radius 120 or less, turning 120 degrees or more): curve
     widening, since a car's rear wheels track inside its fronts on a tight turn (road manuals widen
     most on hairpins, on the inside or split, never only outside); and on a sweeper you drift (radius
     340 to 400) where the mountain is not a cliffside. The gentler sweepers (600 to 2000) are about
     40% of the road, and widening them too left it wide for 53 to 73% of its length, so they stay normal
   - **narrow** where the road is cut into a cliffside: the mountain steep across the section
     (`Ground.steepness` averaging `WidthSteep` 0.8 or more), a tight cliff edge (gravel and a rail above
     the drop), or a carved apex (rock to the tarmac's edge). How tight a bend is no longer narrows it
     on its own (the first build narrowed twisty runs; real roads narrow on the cliff, not the bends)
   - **normal** anywhere else, and on a tight hairpin (its shape, its legs side by side, is laid for 50)
   - a narrow or wide stretch holds 200 studs past the section that set it, so it never flickers. The
     ease starts where the section does, so a hairpin widens through its entry.
   - **The grass, each side its own** (`SplineGen._slopeRunoff`): a road cut across a slope has the cut
     bank close on its uphill side and a shoulder on the fill on its downhill side, until the slope turns
     to cliff. So the downhill side is 40 studs on shallow ground to 12 on steep, as before, and the
     uphill side closes in 1.8 times sooner (`RunoffUphill`). On the outside of a bend tighter than 120
     the grass is at least the APRON, 54 studs on shallow ground to 34 on steep (the user chose "wider
     tarmac + deep apron" for "depth"), opening at the grass's usual quarter of a stud a stud.
   - **Barriers through a hairpin** (`RoadDressing`): a tight bend running on past its section's end over
     ground already falling there is read on 60 studs (`LookAhead`), the curve easing out; if its drop
     reaches the hairpin's 15 there, it is railed now, since the next section cannot rail back into this
     one. Wide hairpins left one such side half railed without it.
   (Steps 1 and 2 were approved together and merged, b7c476f, 2026-12-12. The user then sent photos of
   real hairpins, so the hairpin's extra room became its own step, below; it replaces the wide hairpin
   lanes and the outside apron described above.)
3. **Hairpin fans** (DR-15, built): from the user's photos of real hairpins (Japanese touge and
   Taiwanese switchbacks): the tarmac FANS OUT on the inside of a round hairpin, a deep paved bowl
   painted with white stripes, the barrier close on the outside, a small grass island in the middle.
   - **The lanes stay normal through a hairpin**, any bend of radius 90 or tighter (`WidthHairpin`;
     the user: "any hairpins that are tighter than a certain radius". It was first radius 120 and a
     100-degree turn in one section, which missed hairpins split over two sections; then 120 alone,
     which fanned broad U-turns "not tight enough to deserve this"), and the room is the FAN: extra
     tarmac on the inside only (`Section.fn`, signed; `SplineGen._fan`), `FanDepth` 26 studs round the
     held arc, easing in and out at no more than `FanRate` 0.35 studs a stud, within the stretch at
     least `FanHold` 0.8 as tight as the hold (eased on to where the bend loosens, the grass inside it
     widened under the fan's moving edge and the drawn ground lagged up to a stud behind); no deeper
     than it has room to ease in and out of there, and never nearer than `FanInsideMin` 18 to the
     bend's centre. A fan starts from the fan the road has reached, so a hairpin split over two
     sections carries it on across the join, and what is left eases out in the next section; no
     change anywhere is faster than `FanRate` (one fan easing out as another eased in once stepped
     26 studs in half a stud, measured). Measured on three 15 000-stud roads: 5 to 10 fans each, 6 to
     26 studs deep. (Since DR-19, below, a fan is only on a full hairpin and eases out within it.)
   - **Only on a full hairpin** (DR-19, the user, 2026-12-12: "should require a full, proper hairpin
     in order to generate one of these"): a tight bend that turned only about 90 degrees into an S
     fanned, lopsided, and a short tight piece of the next bend had a stub of fan. Now the bend's
     TIGHT STRETCH (the road at least `FanTurnRadius` 150 tight, one way round) must reach
     `WidthHairpin` and turn the road round `FanTurn` 150 degrees or more, counted on across
     section joins (`SplineGen._fullHairpinFan`). Where it doesn't, the road has no fan at all.
     A section knows only itself and the road behind it, so a hairpin laid over two or three
     sections fans in the one where its turn so far reaches 150; and the fan eases out within
     that section, where one carried over the join had eased out 55 to 58 studs past the hairpin,
     across the next bend's entry. Once fanned, a stretch is not fanned again. The tight hairpins'
     lobes (step 4) are fanned as before.
     Measured on eight 20 000-stud roads (seeds 3, 31337, 77, 1234, 2, 5, 42, 99): 81 fans before,
     of them 59 on bends turning under 150 (stubs 6 to 12 deep on short tight pieces, and full
     26-deep fans on bends of 74 to 133 degrees); after, 17 (13 hairpins turning 150 to 172, at
     radius 79 to 89, 19 to 26 deep, and the 4 lobes), none on a lesser bend and none reaching
     past its tight stretch. Two 40 000-stud roads (11, 2024): 13 fans, all on bends of 152 to
     204. Left: a hairpin whose last 33 studs come in a section of their own reaches 150 only
     there, too short to ease a fan in and out, so it has none (seed 31337 at 1 196 studs, 153
     degrees); and one split over three sections fans from the third (seed 5 at 11 190, its fan
     starting 68 studs into the tight stretch). Bends of 138 to 149 degrees (about one a seed)
     are not fanned: `FanTurn` is the number to lower if they should be.
   - **Never steeper at its edge than the car can stand on**: the inside of a turn on a grade climbs as
     much over a shorter way round, so a fan's edge near the centre leaned up to 43 degrees; each fan
     is made only as deep as keeps its edge within `MaxSurfaceTilt` less 3 degrees (measured: most 26,
     the steepest hairpins 9 to 24).
   - **A strip of grass beside it**, `FanGrass` 3 studs (with the road's gravel step down): the fan
     takes the room the inside grass had (`InsideShare`), and with none the step went too.
   - **Its paint**: the image's white edge line runs on along the fan's outer edge (each side's edge is
     mapped stud for stud from wherever it is); a white line stays where the lanes end; white stripes
     cross the fan every `FanStripeEvery` 9 studs of road. Drawn as flat parts like the centre line's
     dashes (`SplineMesh`), not mesh: a fanned hairpin's chunk is the heaviest there is, and its paint
     as mesh put it 292 triangles past the mesh budget's spare room.
   - **No barrier beside a fan** (`RoadDressing`): as on the real ones, the barrier is on the outside;
     the inside is the paved bowl round its island (a rail along the fan read the road's own fill as
     a drop). The outside APRON tried in step 2's rebuild is gone (the photos have the barrier close
     outside).
   - **Every reading of the tarmac's edge takes a side** (`Spline:halfAt(s, side)`): the car's ground,
     walls and barriers, the drawn ground, the mesh, the trees, the dressing and the checks.
   - A hairpin barrier whose fall at the exit is a little short of `MinRun` inside its run-out may run on
     one reading (`Sample`, 4 studs) to make it, within the run-out the user set (T-334).
4. **Tight hairpins: a lobe with a fan** (DR-17): the planned super-tight 180s
   (`Road/TightHairpin`) get the fan too, reshaped as a real one: the legs in and out close side by
   side, the turn itself a lobe or teardrop (the user's photo, 2026-12-12).
   - **The neck:** the legs' tarmac edges `NeckGap` (18) apart where the turn starts, against 31 before.
     Not nearer: at 14 the upper leg's ground reached 0.12 studs up under the lower leg's tarmac edge
     (the ground blends the nearer roads softly), against a bar of 0.05.
   - **The lobe:** from the neck each leg bends out first, then round the 40-stud turn, so the turn is
     80 studs across on its centre line against 68 at the neck: about 6 studs of bulge a side.
   - **The V:** the legs open from the neck by `Spread` (10 degrees), so the island widens as the
     height between the legs grows (18 studs at the neck, about 39 after the 120-stud run).
   - **The grade** through the shape is 0.05 at most (0.075 before): with about 240 studs of road
     between the legs at the neck, 0.075 would make the island there a 45-degree wall; 0.05 makes it 34.
   - **The fan** fills the lobe's inside on the turn's own side (not where the legs bend out), down to
     `FanTipMin` (9) from the lobe's centre: the island ends in a round tip as wide as the neck. It
     eases at `FanTipRate` (0.17, half an ordinary fan's): so near the lobe's centre an edge eased at
     the ordinary rate swept across the ground faster than the drawn ground followed (a stud off).
5. **Tune the narrowest and widest with the user** (DR-18): kept as built, the user's call after driving
   them on main (2026-12-12): narrow 40, normal 50, wide 62, the hairpin fans and the lobe hairpins.

## Left out

- The no-crossing clearance (`SplineGen.limits`) still uses the normal width: the widest road's extra 6
  studs a side fit inside the 20-stud `ClearanceGap`.
- The generator's planning reads (the contour survey, the clearance) read the normal width, so the width
  moves no other choice of curve. The grass per side does change the cut and fill beside the road, so
  roads from the same seed differ from before step 2's rebuild.
- A barrier case found on a road outside the tests' own seeds, rare: a tight hairpin whose outside drop
  opens only in its last few studs can leave a fall shorter than `MinRun` inside its run-out, so it
  takes no rail (seed 77, at normal width too: the user's run-out rule, T-334, and `MinRun` cannot both
  hold there).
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
| `WidthSteep` | 0.8 | the mountain's steepness across a section, averaged, from which it is a cliffside |
| `WidthHairpin` | 90 | studs of radius, at most, for a hairpin: its lanes normal (DR-15) |
| `FanTurn` | 150 | degrees its tight stretch must turn, across joins, for a fan (DR-19) |
| `FanTurnRadius` | 150 | studs of radius, at most, where the bend counts toward `FanTurn` |

In `Config.Spline.Ground`: `RunoffUphill` 1.8, `ApronRadius` 120, `Apron` {54, 34}. In
`Config.Dressing.Barrier`: `LookAhead` 60.

Measured on four 20 000-stud roads (seeds 3, 31337, 77, 1234): narrow 6 to 25% of the length (as steep
as that mountain is), wide 20 to 38%, normal 33 to 52%, easing between them the rest; 0.4 to 0.7
stretches off normal a km. Hairpins 54 to 62 studs wide at their middle (one met in a narrow stretch
is still easing out of it), their outside grass 30 to 48. The two sides' grass differ by 1 to 6 studs
at the median, 11 to 14 at the 90th percentile. A client's replay has the same width and grass to the
stud.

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

Rebuilt from real roads after the user's send-back, and measured. The road checks, run in a playtest's
server, match the normal-width baseline (the timing checks and the four that failed before DR-8 aside);
SplineGenTests passes in full with wide hairpins once the barriers read a hairpin's drop on past its
section (above). Steps 1 and 2 go to the user together in the lane.

**The user's memory question (13 GB after a 12-hour playtest):** that playtest had hung starting (the
Studio MCP plugin failed to load in PlayServer and PlayClient, in every lane that day). A parked run
sampled for 9 minutes idle held the process flat (5 043 to 5 003 MB); the client's and server's Lua heaps
only rose between collections. A read of the code found nothing that grows while idle, so the 13 GB was
the hung start, not the game.

## Open questions

- None: the narrowest and widest are settled (step 5).
