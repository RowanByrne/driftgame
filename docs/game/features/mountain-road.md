# Feature: The mountain road

**Status:** building (`T-140`, lane 1, branch `feature/mountain-road`). Step 1, grass, edges and K-rails to drive on (`T-141`), and step 2, drawing them (`T-142`), are built and waiting for the user's drive. **Owner task:** `T-140`.

## Goal

The user, 2026-11-12: *"endless spline mode is the direction we are taking the game. I want to pick
a scenery that we are going to use to get started, and that's going to be Japan. We will start with
classic japanese mountain roads ... we are not longer going to be in the endless sky void with no
edges on the track. time to ditch our barriers for good. on the edge of the road, we want to add
runoff, which can just be grass for now. at some point in the distance on the sides of the road,
that will terminate. for now the temrination can just be a hedge, a rocky face (mimicking uphill of
a mountain road) or a cliff drop. we will add K rail barriers in some places too."*

The endless spline road (`spline-road.md`) stops being a strip of tarmac between two walls in the
sky and becomes a road on a mountainside: grass either side, then a hedge, the mountain rising, or
the drop. Running wide is no longer stopped by a wall; it costs you grip, then the edge decides.

## How it plays

1. **START ENDLESS RUN** lays the spline road. It is now the run's only road (`Config.Road.Mode`
   defaults to `"spline"`).
2. **No side barriers.** Either side of the tarmac is a strip of **grass runoff**, a few car widths
   wide, widening and narrowing as the road goes. Grass holds about half as well as tarmac and
   scores about half, as dirt does today: a drift that runs wide onto it washes out.
3. **Past the grass is the drawn ground** (T-258, T-261, `features/car-edges.md`): the car and a
   walker meet the ground they see, steep rises are walls and steep drops are drops. What
   follows is how it was until then, kept as history: **each side ended in one of three edges**,
   never drawn after T-247:
   - **Rock face:** the mountain rising on the uphill side. A wall: you hit it and grind along it.
   - **Hedge:** a low green wall. A wall, as the rock face. **No longer chosen since T-189**: it
     comes back later as decoration only.
   - **Cliff drop:** the grass ends at an edge and the ground falls away. Go over and it is a fall,
     and the run puts you back on the road as it does today.
4. **K-rails**, drawn as **metal crash barriers** (a rounded W-beam steel guardrail held off square
   posts on spacer blocks, bolted at its splices, a yellow-and-black striped hazard panel at
   each end of a run), stand at the tarmac's edge where the ground falls away beside the road:
   round corners above a steep drop, through hairpins with a big drop, and along cliffs
   ("Where the K-rails stand", T-306). They stop you like a wall, before the grass. They were first drawn as concrete
   jersey barriers; on 2026-11-12 the user said "the K rails you made are not what I meant, my
   bad. These concrete barriers arn't what i was looking for - i meant the metal crash
   barriers", so T-149 redrew them. Only the look changed: where they go and how they stop the
   car did not. The code keeps the `KRail` names. The user then sent reference photos (T-155,
   2026-11-12): "model the metal barriers like these things please. with the begining and end
   having this type of hazard end piece thing on it", so the beam was rounded and the spacers,
   bolts and end panels added.
5. **Tight cliff edges** (T-181). The user, 2026-11-13: *"some cliff edges should be barrier
   rails that are right on the edge of the asphalt with less than 3 or 4 studs of gravel before
   the cliff."* Now and then, on a side with a cliff the whole way along a section, the runoff
   closes in to a strip of **gravel** 2.5 to 3.5 studs wide, a crash barrier stands on the
   tarmac's edge, and the lip is just past it; then it opens out to grass again. Gravel grips
   and scores as grass to start (`GripGravel`, `ScoreGravel`, their own numbers).
6. Everything else is the run as it is: the score, the closing barrier behind you, joining
   another player's road, respawn after a fall.

## Left out

- **The view past the edges:** the valley floor, distant mountains, trees (other than the groves
  on the runoff, T-183), villages, lighting and
  time of day. The drop fades into a light haze for now. That is the next feature, with the
  setting's art direction and references.
- **Final art.** Programmer colours and very low poly shapes: green grass (with a painted
  tile, T-187), a green box hedge,
  faceted grey rock, a grey cliff face, galvanized grey crash barriers (white is a one-line
  swap in `Config.Spline`'s `KRailColour`).
- **Road dressing:** kerbs, road signs, mirrors, painted edge lines, crash barriers anywhere but the K-rail runs.
- **A cost for a wall hit or a fall** in the score: still none (`endless-score.md`).
- **Obstacles, shortcuts, set pieces and changing stretches** (`T-137`, `T-138`): later, on top of
  this.
- **Road stacked over road** (a switchback seen below you): the no-crossing rule stays in plan.
- **Removing the piece road's code.** The spline road becomes the default; the piece road stays
  behind the switch until a cleanup task takes it out. The track and the playground are untouched.

## Rules and numbers

Starting values. All of them go in `Config.Spline` (a `Terrain` block) as numbers, not code.

### The cross-section

Each side of the centre line, at every `s`, is: tarmac (`Config.Road.Width / 2`, 25 studs), then
runoff, then an edge. Every width changes smoothly along the road (smoothstep knots, as the bank
does), so nothing steps.

| | Start | Notes |
|---|---|---|
| Runoff width | 12 to 40 studs, each side on its own | About 2 to 5 car widths |
| Tight cliff edge (T-181) | Gravel 2.5 to 3.5 studs wide for 80 to 270 studs, easing in and out at 0.4 stud per stud (`Tight*` in `Terrain`) | A K-rail over the narrow part and 12 studs (at most half the easing) past each end; the gravel covers the same stretch |
| Runoff on the inside of a bend | Never past 60% of the way to the bend's centre | So the inside of a hairpin keeps a strip, not a spike |
| Carved apex (T-182) | Inside runoff down to 1 stud at the apex, for 20 to 50 studs | Only on bends of radius 220 or less with the rock inside and the cliff outside; see "Carved apexes" |
| Runoff slope | Follows the road's bank, then eases flat | A banked road's grass doesn't lip up into a ramp |
| Rock face (gone, T-261) | A solid body: rises 25 to 60 studs at 50 to 70 degrees near a turnaround, up to 140 to 220 at 64 to 78 degrees mid-leg ("Grand cliffs") | Height is looks; to the car it is a wall |
| Raised road (T-184) | The grass sits `RoadLip` 1 stud below the tarmac's edge, down a gravel bevel `RoadLipWidth` 3 studs across (18°) | See "The raised road" below |
| Hedge (gone, T-261) | 6 studs high, 4 thick | |
| Cliff (gone, T-261) | The ground ends; the face drops 80 studs into haze near a turnaround, up to 200 mid-leg | Past the lip, nothing to stand on |
| K-rail (metal crash barrier) | 3 studs high, 2 thick, at the tarmac's edge | Runs of 40 studs and up, as long as the corner or cliff (T-306; 60 to 300 before). To the car a wall that size; drawn as a 1.2-stud rounded W-beam, top at 3 studs, face on the tarmac's edge; square posts every 7 studs on spacer blocks behind it, inside the wall; a striped hazard panel at each end |

### Where each edge goes

A mountain road has the mountain on one side and the drop on the other, so the generator picks
**which side is uphill** and keeps it for a long stretch:

- **Uphill side:** always rock face (T-189). **Since T-261 only the side is kept** (`Spline:uphillAt`,
  the section's `up` spans): nothing is chosen at the edge. K-rails, tight edges and carved
  apexes were placed by it until T-306 measured that the side it calls downhill is the rising
  one about half the time; they are placed by the ground itself now (K-rails and tight edges
  T-306, carved apexes T-308). The tight edge still tries the side it calls downhill first.
- **Downhill side:** always cliff drop (T-189); the drawn ground since T-261.
- **No hedges as a road edge** (the user, 2026-11-13, T-189: "ditch the hedge concept as a road
  barrier. hedges going forward will just be decoration and we will bring them back later").
  The generator never chooses one; the hedge's kind (2), its numbers and its drawing code stay,
  unused, so hedges can come back as decoration. The two random draws that chose one are still
  made and thrown away, so the curve and every other draw are the same (the road per seed is
  identical; more sides are cliff now, so a few more bends and tight edges qualify).
- The uphill side changes only through a turnaround (T-166), **at one point**: where the heading
  crosses the fall line, the middle of the turn. The rock face ends on one side exactly where it
  starts on the other, and the drop the same, so the mountain carries on through the turn with no
  gap. (Before T-189: a stretch of hedge both sides through the turn, then 400 studs of hedge on
  the uphill side, T-168.)
- **K-rails:** where the ground falls away beside the road, round steep corners, through
  hairpins with a big drop and along cliffs ("Where the K-rails stand" below, T-306). Until
  T-306: on the outside of a bend the fall line called downhill, about half the time, and the
  odd stretch elsewhere, at random.
- **Tight cliff edges:** in a section with a cliff the whole way along one side, 30% of the
  time, if the section is long enough for the easing in, 80 studs narrow and the easing out,
  and (T-306) only where the ground really falls away all along it, as for any rail.
  Its rail joins a K-rail already placed on that side. The section carries it as
  its runoff knots, a K-rail run and a gravel run (`gl`). **A grove wins:** groves are chosen first (T-183), and a side with a grove never gets a tight edge.
- **Seeded and replayed,** like the curve: the server chooses, the edges go to the clients with
  each section (`RoadSpline`), and the clients replay them. A client never chooses.

### Where the K-rails stand

T-306. The user, 2026-11-17: *"fix guardrail placement. it's all wrong. 1st: only on the
downhill sides. 2nd: longer sections protecting cliffs on corners. hairpins with big drops
should have them too."*

- **Why it was wrong:** rails went on the side the fall line calls downhill (`up` spans), on
  half the bends at random and the odd stretch anywhere. Measured over three seeds of 30 000
  studs (31337, 101, 2024), that side is the rising one about half the time: only 50%, 42% and
  22% of the rail length stood where the ground actually falls away. Steep corners (outside
  dropping 20 studs or more) were railed 21%, 10% and 8% of the way round on average, no true
  hairpin with a big drop was railed through, and runs were 60 to 300 studs (median about 120).
- **The drop beside the road** is read off the mountain itself (`Road/Ground.h`) every 4 studs
  along a section as it is laid (`SplineGen.sideDrops`): how far the ground is below the
  grass's outer edge `Probe` (40) studs past it. On the inside of a bend the reading is
  taken no further than `InsideReach` (0.8) of the way to the bend's centre and scaled up
  to the same slope; nearer than `ProbeMin` (10) studs the bend encloses that side and it
  has no drop. Negative: the ground rises.
- **The rules,** each side on its own, no random draw. Since T-327 the dressing layer stands them on each finished section (`Road/RoadDressing`, `features/road-dressing.md`), and the names below are `Config.Dressing.Barrier`'s, without the `KRail` prefix:
  1. **Only the downhill side.** A rail stands only where the ground falls at least
     `FallDrop` (8 studs within those 40). Never against a rising bank or rock cut.
  2. **Corners above a drop, the whole way round.** A corner is road tighter than
     `CornerRadius` (340, medium bends and tighter) turning one way. If its outside drops
     `CornerDrop` (20 studs, an average slope of about 27 degrees) anywhere along it, the
     rail runs from `LeadIn` (40) studs before it to `RunOut` (60) after it.
  3. **Hairpins with a big drop.** A tight bend (tighter than `HairpinRadius`, 130, the
     double yellow's, so every hairpin) is railed the same way on either side that drops
     `HairpinDrop` (15 studs, about 21 degrees): a turnaround turns through the drop, so
     its inside can be the drop.
  4. **Cliffs anywhere else:** a drop of `CliffDrop` (40 studs, 45 degrees) is railed with
     the same lead-in and run-out.
  5. Pieces under `MinRun` (40) studs are dropped; never on a grove's side or the start.
- **Across sections:** the run-out (and a railed bend still turning at a section's end) carries
  on into the next section, and `Spline.append` joins a run that starts where the last one on
  its side ended, so a long rail is one run with one pair of hazard panels. A lead-in can't
  reach back into a section already laid: a corner that starts at a section's start (most do)
  has its own easing in as its lead-in.
- **Unchanged:** the random stream's draws (still made and thrown away, so grove widths are
  the road they were), the curve, the rail's shape and physics, `kRailAt` / `kRailsIn`.
- **Tight cliff edges** need the ground to fall the whole stretch too: the side the fall line
  calls downhill is tried first, then the other, so fewer are laid (4, 4 and 6 on the three
  seeds, from 11, 11 and 10). A carved apex never takes a tight edge's side.
- **Measured after (`SplineGenTests`, the same three seeds, 30 000 studs each):**
  - **Only downhill:** 7 307 of 7 307 rail points (100%) have the drawn ground (cut, fill and
    every other road included) below the grass's edge 40 studs out, at least 2.7 studs below.
  - **Steep corners** (outside dropping 20 studs or more): railed 98.6% of the way round on
    average, 82 of 85 over 90% (before: 21%, 10% and 8%, none over 95%).
  - **True hairpins** (`Road/Hairpins`): every side with a big drop railed through the bend,
    34 of 34 sides on 32 hairpins (before: none).
  - **Runs:** 35, 31 and 41 runs; median 258, 213 and 202 studs, longest 1 179 (before: 42, 34
    and 28 runs, median about 120, longest 300). **More rail in all:** 39%, 22% and 36% of the
    road's length has one on a side (before 19%, 15% and 12%), all of it above a fall. The
    numbers above are the knobs if it reads as too much.
  - The same rails from the same seed and in a client's replay; none on a grove's side; no
    random draw moved, so the curve, runoff and groves are as they were.

### Carved apexes

T-182. The user, 2026-11-13: *"some mountain rock faces should come right up to the edge of the
road, like at an apex of a sharp turn on, which would be paired with a clifside, so it feels like
the road was carved into a cliff."*

- **Where:** a bend of radius 220 studs or less (hairpins, tight bends, the tightest medium ones)
  whose inside is RISING ground all along the carve. Every such bend that has room for the
  easing gets one (`CarvedChance` 1). A turnaround hairpin usually turns through the drop, so
  its inside falls and it gets none.
- **Which side, from the ground (T-308):** the user queued it after T-306 found the side the
  fall line calls the mountain's is the falling one about half the time. The inside must rise
  at least `CarvedRise` (8) studs, read as the barriers read the drop, with the planner's own `Drop*` settings (`SplineGen.dropBeside`,
  40 studs past the carved edge), at every point from the start of the easing in to the end of
  the easing out; never on a side that falls away, and never where a K-rail stands on that side.
  Before (`up` spans), over seeds 31337, 101 and 2024, 30 000 studs each: 4 apexes, 1 of them
  on ground that falls (5 studs at its worst). After: 15 apexes (3, 1 and 11), all 15 on rising
  ground (at least 14 studs up), none on a railed side. The curve, runoff, groves and rails are
  the same to the bit (the same random draws; road points and rail runs compared seed by seed).
- **What:** the inside runoff narrows to `CarvedGap` (1 stud) at the apex, the middle of the
  bend's held arc, holds there 20 to 50 studs, then widens again, all inside the section. The
  apex moves later in the bend (toward the exit) when the easing needs the room.
- **Eased:** smoothstep knots, no faster than `CarvedRate` (0.4 studs per stud on average, so
  the wall leans in at 31 degrees at the steepest; the runoff's own rule is 0.25, which fits a
  carve in too few bends to notice). The car's wall carries that lean, so it grinds.
- **Only the runoff knots change** (`rl`/`rr`, no new section data), only on the rising side,
  chosen by the server from a random stream of their own, and the section still ends at the
  width it was given, so with `CarvedChance` 0 the rest of the road is identical (measured: no
  other field differs over 890 sections). Never on a grove's side (T-183) nor a tight cliff
  edge's (T-181, which needs the ground to fall); the two can share a bend, one each side. No new parts
  or triangles.
- **Measured (DR-Lane4), before T-308:** about 1.1 carved apexes per 10 000 studs since the merge with groves
  and tight edges (10 seeds of 20 000 studs; 1.7 to 1.9 before, when a carve could also lower
  the width its section ended at); rock to tarmac at the apex 1.00 stud. A scripted drive held the inside line through
  each of seed 31337's 5 apexes at 40 and 70 studs/s, with the car's centre 1 and 3 studs off the
  rock line: 20 of 20 got through. The worst speed lost in one frame on the rock was 34 studs/s
  on the easing in and 13 at the apex, against 32 grinding an ordinary rock face the same way,
  where 9 of 36 such drives stalled.

### Driving on it, from the maths

The road stays purely visual: the car still reads everything from the curve (`SplineWorld`).

| The model asks | Now answered |
|---|---|
| `probe`: the ground under a point | Tarmac or grass, by lateral offset, with its grip and score; the grass `RoadLip` below the tarmac, down a gravel bevel (T-184). Past the runoff, the drawn ground (T-258; until then nothing past a cliff's lip) |
| `sweep`: how far the car may move | Stops at drawn ground too steep to drive (T-258) or a K-rail, with the wall's normal (until T-261 a rock face or a hedge). Nothing at the tarmac's edge any more |
| Surface | Grass uses dirt's numbers to start (`GripDirt` 0.5, `ScoreDirt` 0.5), as its own `GripGrass` / `ScoreGrass` so they can part later. Gravel (T-181) the same, as `GripGravel` / `ScoreGravel` |

- **The side barriers go, for good,** and with them the guardrail switch (`setRails`, the TEST
  ONLY button). The closing barrier behind you stays.
- **No-crossing grows:** two stretches of road now keep their *edges* apart, not their barriers:
  the clearance covers the tarmac, both runoffs and the edges. This makes the road a little less
  twisty; the build measures by how much and says so.

### Crashing into a K-rail (DR-10)

The user, 2026-12-11: *"its super easy to get stuck on a rail barrier by hitting it. you glitch
into it very easily. can you fix it pls. you should crash into it with proper physics."*

**Why it happened (measured, `Tests/RailCrashTests`).** Two ways into the rail, and one way it
then held the car:

- **A hit on a banked bend threw the body up.** Crossing the bank toward a rail on its high side,
  the car climbs at up to 16 studs/s; the hit stopped the crossing but not the body, which flew on
  up on its springs (140 studs/s at 60° on a 6° bank: 3 studs up in a third of a second). The
  rail stood for the car only while its *box* (the middle of the body) was below the rail's top,
  so a fifth of a second after the hit the rail stopped existing for it, wheels still below its
  top, and the nose drove on in.
- **A run's end slipped between the outline points.** The car meets walls with six points (its
  corners and side middles); a rail is 2 studs thick, so driven at along the road its end passed
  between the two front corners.
- **Then the trap:** each outline point was held by whichever face of the 2-stud rail it started
  on. A point once past the rail's middle was held by the *back* face while the rest of the car
  was held by the front one, so the car sat astride the rail and could not leave it.

**What a K-rail is to the car now** (`Drift/SplineWorld`, `Drift/Model`):

- **The car's middle decides which side of a rail it is on,** and every point of it is held by
  that face. A point past it, however far, is pushed back out to the car's side.
- **A rail stands beside the car until the car's wheels clear its top**, not its box.
- **The corners of each run's ends are met by the car's whole box**, as a grove's trunks are,
  so an end cannot slip between the outline points. Where one run carries straight on from
  another there is no end.
- **A hard hit bounces and costs speed:** past 25 studs/s into a wall (`WallBounceFrom`, the
  bumper grind's own line between a meeting and a crash), 0.3 of the rest comes back out of it
  (`WallBounce`). The wall's scrub now takes the body's vertical speed too, as it always took the
  car's in the air. A graze, or a tail laid on a rail to grind it, slides along as before.

**Measured (DR-Lane1, seed 2024's first four runs of rail, `RailCrashTests` `measure`: 1 104
drives, hits at 8 to 85 degrees and 40 to 180 studs/s with the nose straight or 40 degrees out
and the finger still or turning, and drives into both ends of each run):**

| | Before | After |
|---|---|---|
| Drives that left the car in a rail | 197 | **0** |
| Deepest the car's box got past a rail's face | 8.7 studs | never (0.04 short) |
| Deepest a run's end got inside the car | 3.2 studs | never |
| Square on at 141 studs/s, a tenth of a second later | 1.5 studs/s still into the rail | 26 studs/s away from it |
| Square on at 141 studs/s, a quarter second later | 0 studs/s | 15 studs/s |
| 8 degrees at 143 studs/s, a quarter second later | 123 studs/s | 123 studs/s |

(Before is the same drives measured by the test's first version, which also counted a car over a
rail's top as in it.) Three seconds after every drive, driven off, none was in a rail, through one
or crawling beside one. Live in the lane, the car driven into real rails at 30 to 80 degrees stopped 0.04 to 0.12
studs short of the face.

**The grind is unchanged.** GrindEventsTests' tail-into-the-rail drives used to start with the
tail 1.4 studs inside the rail, where the old collision held the car astride it, rattling (873
contact steps, up to 4.4 studs past the face); that is what made its check "the grace reads a held
contact as continuous" reach 95%. They now start with the tail half a stud clear
(`railStartD`), and the code from before DR-10 and after it drive them the same: 221 contact
steps, 84.1% of short gaps bridged by `WallContactGrace`, the same twelve end speeds. The check
asks for 80% now; `WallContactGrace` and the grind's tuning are untouched.

### Drawing it

- **Still within eight meshes.** A client may hold only eight `EditableMesh`es and the road uses
  six (`spline-road.md` "The mesh"). So the runoff is drawn **in the same chunk mesh** as the
  tarmac, coloured by vertex, not as meshes of its own. The rock and cliff faces go in that mesh
  too if the triangle budget holds, else as cheap non-colliding parts; the build measures which.
- **Hedges and K-rails are plain parts,** one box per stretch of cross-section, pitched along the
  grade as the barriers were.
- **Measured (T-142):** the rock and cliff faces fit in the chunk mesh. A chunk is about 1 700
  triangles (940 before the faces), the window round the car about 8 600; a chunk builds in 7 ms
  on average, 13 at worst.
- **Crash barriers (T-149):** the beam is three parts per piece (two flattened cylinders for
  the rounded ridges, a box for the groove between), a piece up to 12 studs on a straight and cut
  finer round a bend; a square post and its spacer block every 7 studs; two bolt heads at every
  second post (a splice; `KRailSpliceBolts = 0` drops them); a hazard panel at each end, its
  stripes one `UIGradient` on a `SurfaceGui`, no image. Measured on seed 31337, 8 000 studs: 522
  parts for 675 studs of rail (116 as concrete K-rails, 322 as the first plain guardrail), 213 at
  most in one chunk (50, then 135); about 377 plain parts in the window round the car. From the
  grass side the car stops at the wall's back face, about 0.9 studs behind the posts.
  A device that cannot make a mesh still draws the tarmac only.
- **Tight cliff edges (T-181):** the gravel is the runoff's own strips in the chunk mesh, in
  `GravelColour`, so no mesh and no triangle more; its rail is the crash barrier as drawn
  anywhere else. Walking on it, the ground tiles are Pebble. Chosen from a stream of its own
  (four draws a section, whatever happens), so it changes nothing else the road chooses, and
  `TightChance = 0` gives the road exactly as it was. Measured with the groves in (T-183), 5
  seeds of 20 000 studs: 40 tight edges, **4.0 per 10 000 studs**, 6.3% of the road's length;
  gravel 2.52 to 3.47 studs at its narrowest; a cliff past it and a rail on the tarmac's edge
  at every one of 3 177 points sampled; none on a grove's side; a client's replay the same.
  Seed 31337, 8 000 studs: the window still 5 meshes, about 485 plain parts in it. The car
  driven square at a tight edge's rail at 50 studs/s stops with its nose at the rail's face,
  3.35 studs short of the lip; driven at it glancing (30 degrees, 60 studs/s) it is held on
  the tarmac, on the ground. Driven live into one at 45 degrees, it grinds along the rail with
  its middle 18 studs out and never leaves the tarmac.
- **Nothing drawn collides.** As now.
- **The grass's texture (T-187).** The user, 2026-11-13: *"give grass it's own texture."* A
  first tile of fine blades drawn in code read as *"a bit static-y"* in game, so four looks were
  shown on the card from one daylight view (soft mottled patches, faint blurred blades, a
  painted image, colour patches with no texture) and the user picked **the painted tile**
  (DECISIONS.md). It is a painted grass image from the image tool, made grey offline and evened
  out to average `Shade` (`Config.Spline.Grass.Image`; `assets/grass-texture/`, MANIFEST.md
  there). `Road/GrassTexture` loads it into one `EditableImage` that every chunk shares and sets
  its corners; the vertex colour still makes it `GrassColour`. No mesh and no part more.
  - **v2, after "very visible repeating patterns" (the user):** v1 (256 px every 24 studs)
    showed short double lines on a grid and repeated plainly. The lines were the source image's
    own seam (it does not wrap: a step of 7 across its edge against 3 inside), which v1's
    cross-fade had only moved to the middle of each tile edge (a step of 17 there). v2 is made
    seamless by a four-way blend of the image and its half-offset copies, each weighted to zero
    along its own seams (steps of 5 to 6 across the wrap and across the middle, as anywhere),
    is 512 px, and tiles every `TileStuds` (48) studs, the same 10.7 pixels a stud. Over it,
    **blotches**: each grass vertex's colour is `GrassColour` lightened or darkened by up to
    `Blotch` (12%) from smooth world-space noise over `BlotchStuds` (70) cells, blended across
    each face, so neighbouring tiles never look alike.
  - **Why this way:** a client had **no EditableMesh to spare** while the road is drawn
    (measured: 0 free), so the grass cannot be a mesh or part of its own. A built-in material
    covers the whole part: `Grass` on the chunk put grass on the tarmac, rock and trees too
    (measured: a MeshPart's material is projected, it ignores the mesh's UVs). A texture is
    mapped by UVs, so only the grass faces get UVs (world X and Z over `TileStuds`, shifted a
    whole number of tiles per chunk, so the tiling runs on across chunks).
  - **What it changes on the rest:** a texture replaces Asphalt's colour map on the whole part
    (measured: the tarmac went flat and about twice as bright). So every face that is not grass
    samples the tile's plain corner, set to `Shade` grey (0.49, what the Asphalt map averaged,
    measured side by side) when the image is loaded; that is why it is an EditableImage and not
    the asset id on the part. The 4 x 4 plain block is the tile's mean grey, so where the grass
    samples it, it does not show. The tarmac, gravel, rock and trees keep their brightness but
    **lose Asphalt's fine grain**: flat colour, as the faceted faces are meant to be. `Shade`
    lightens or darkens them all; `Enabled = false` gives the road exactly as before.
  - **Measured** (v2; seed 31337, 17 chunks, with T-189 and T-193 in; SplineMeshTests 17 of 17
    pass): 9 988 grass faces mapped in world studs, worst 0.002 studs off; all 43 613 other faces
    on the plain corner; blotches 0.90 to 1.11 of the grass colour; no triangle, vertex, mesh or
    part more. Work per chunk, three A/B pairs: 17.1 to 17.9 ms with the texture and blotches,
    15.0 to 15.7 without (about 2 ms more), spread over frames by T-193's slices (worst frame
    5.0 ms). The tile loads once, about 170 ms of wall time (an asset fetch, waited on, not
    frame work); its corners read 125/255 and it averages 0.490. A top-down capture across a
    tile boundary: the row-mean step there 0.19, against a median of 0.10 and 0.6 at most
    elsewhere, and no thin line anywhere in the grass. A device that will not load the image
    draws flat grass, as before.

### The raised road

T-184. The user, 2026-11-13: *"the road itself should be slightly elevated above the surrounding
runoff and grass areas. one or two studs should be fine, and when the car slips off the road in a
drift, the back wheels should drop down for a moment as they go off the edge of the road showing
off our suspension."* After the first cut (a 1.5-stud near-vertical step): *"really good
mechanically. change this to 1.2 studs height, and ad in an angled section of like gravel or
something that bridges the gap from the road down to the grass."* After the second (1.2 studs
down a 2-stud bevel): *"close - do 1 stud of height instead. and make the gravel zone 3 studs
wide."*

- **The ground:** past the tarmac's edge a straight **gravel bevel** slopes down `RoadLip`
  (1 stud) over `RoadLipWidth` (3 studs, about 18°). The ground stays that much lower out to
  the edge (`Spline.terrainY`; `Spline.lipAt` says how far down a point is, and
  `Spline.lipWidthAt` how wide the bevel is). On a narrow runoff the bevel takes at most
  `LipShare` (0.75) of it:
  - **A tight cliff edge** (2.5 to 3.5 studs of gravel) gets a bevel 1.9 to 2.6 studs wide,
    then 0.6 to 0.9 studs of flat gravel before the lip. Its rail on the tarmac's edge stands
    over the bevel, with the posts reaching down to the gravel.
  - **A carved apex** (1 stud of grass) gets a bevel 0.75 wide, so the rock rises from a narrow
    gravel gutter.

  Everything on the runoff stands on the lower ground: the grass, a hedge, the foot of a rock
  face, a cliff's lip, a grove.
- **Surface:** the bevel is gravel. `groundKind` answers `GRAVEL` on it, it grips and scores as
  `GripGravel` / `ScoreGravel` (0.5, the same as grass for now), it is drawn as one more strip
  each side in `GravelColour`, flat-shaded on its own slope, and walking it sounds as Pebble.
- **To the car it is no wall, and no slope for the forces.** `probe` gives the bevel's height,
  so a wheel rolls down it, and the grass's own normal. **Since `T-196` the car's body takes
  the bevel on its four springs** (`features/car-body-physics.md`): a wheel that drops down it
  hangs, the car tips that way, and a wheel coming back up it pushes its corner up. Nothing is
  special to the bevel; `Hit.stepped` and the plane through the wheels (`T-184`) are gone.
  **The forces still don't see it:** grip, drive and gravity act in the ground's own frame
  (`State.groundUp`, which follows the normals), and the climb still reads the normals. The
  bevel changes what the body does, never the line or the speed.
- **Measured before `T-196`, with the drawn tilt (seed 31337, offline runs of the model on the curve, at 1 stud with a 3-stud bevel).** The lean and ride numbers are the old ones; the line and speed still match (`SplineWorldTests`, `BodyTests`):
  - **Tail over the edge.** A slide at 42 studs/s with the tail running out over the bevel and
    back: the drawn car leans up to 4.3° off the ground (5.5° at 1.2 studs, 7.2° with the
    first 1.5 step). The rear wheel over the edge hangs at full droop (travel 0), then is pushed
    up to 0.45 to 0.6 coming back. Same line and speed as with no drop, to 0.0000 studs and
    0.000 studs/s. No airborne steps, no wall stops, no upward speed.
  - **Back on from the grass**, at 15°, 35°, 60° and 90° and 40 studs/s: no wall stops, nothing
    airborne, no upward speed. Line and speed match no drop to 0.006 studs and 0.0004
    studs/s. The drawn lean is at most 7°, and the front wheels reach full travel on the way up.
  - **Ride error on the tarmac**, from 60 s of autopilot: worst 0.051, mean 0.010 once settled
    (0.051 and 0.009 with no drop). The plane tilt never acted with all four wheels on the
    tarmac. In the first half second back on, the height is still easing up the bevel: up to
    0.13.
  - **Tight cliff edges:** the rail still stops the car before the drop, square on and
    glancing (SplineWorldTests).
  - **Walking** (measured at 1.2 studs with the 2-stud bevel): an avatar walks down the bevel
    onto the grass and back up a Pebble slope tile, feet within 0.0001 of the ground either side.
- **Known:** with two wheels down the bevel, the default floor box's middle can come down level
  with the tarmac's edge (worked out from the geometry, not measured). The floor
  solve that would catch it only runs below 15 studs/s.

### Walking on the road

T-154. The user, 2026-11-12: *"when i get out of the car in endless mode, i want to be able to
stand on the ground, instead i fall through."* Nothing on the road is solid (the car stands on the
maths), so an avatar out of the car (`car-v2.md`) had nothing under it.

- **What it is:** while our own avatar is out of the car, `RoadGroundController` (client) keeps a
  patch of invisible, anchored, colliding tiles round it, built from this client's curve: the
  tarmac and the grass on the surface's own slope (a Pebble slope tile down the road's gravel bevel, T-184), a wall at a rock face (80 high, unclimbable), a
  hedge (12 high: the drawn hedge is 6, which a jump clears into nothing), a K-rail (the car's
  wall, 3 high: it can be jumped, onto the grass behind it) and the closing barrier. **Nothing
  past a cliff's lip** or past the end of the laid road: walking off falls, and the fall does
  what it always did (the server sits the avatar back in the car).
- **How:** tiles on a fixed lattice along the road, 4 studs a row, up to 6 wide, 6 rows each way
  of the avatar and 24 studs either side of it, so the tile underfoot never moves. Rebuilt only
  when the avatar crosses a row or a band, the closing barrier moves, or more road arrives.
  Footsteps sound right: tarmac tiles are Asphalt, grass Grass.
- **Only our own avatar:** each client simulates its own character, so each makes ground for its
  own; everyone else's avatar is seen standing where its own client keeps it.
- **The car never meets them:** they exist only while the car is held (not driving), when
  nothing asks the car's world anything, and they go the moment the server seats the avatar,
  checked every frame before the drift step. None is tagged `DriftSurface`.
- **Measured (DR-Lane3, seed of the day):** feet 0.002 studs above the curve's ground over 5 s
  standing; on the grass 0.000 to 0.01; stopped at a rock face 0.7 from its line, at a hedge
  0.6 (a jump does not clear it), at a K-rail 0.5 (a running jump does, onto grass at 0.000), at
  the closing barrier 0.6; walking off a cliff's lip, in freefall 2.5 studs past it (the root's middle, read every 0.1 s
  at walking pace, so most of that is the step between reads). About 70 to 145
  parts; a rebuild costs about 1.4 ms (1.9 at worst), about four times a second at a walk. Back
  in the car, 604 and 785 frames driving with no tile in the world, and the car drove on as
  before (grounded, ride error -0.02, no wall stops).

### Groves

T-183. The user, 2026-11-13: *"some flatter sections should have large runoffs with trees,
bushes, etc. which should help occlude long angle views."*

- **Where:** a section qualifies when none of it is tighter than 200 studs of radius, steeper
  than 6 degrees or shorter than 120 studs (straights, sweepers, the gentler medium bends). Then
  80% of the time one side's runoff is a **grove**, 30% of those both sides. The road averages
  2.3 degrees down and only about a fifth of its sections qualified then, so groves came in stretches. Since the range doubled (T-245), about 2% qualify (49 of 2 236 sections, measured by T-257): about 1.5 grove stretches every 10 000 studs, fewer on the long first climb.
- **The wide runoff:** a grove side's runoff widths are drawn from 46 to 58 studs instead of 12
  to 40, eased in and out at the usual quarter of a stud per stud, so it widens over the
  section and narrows over the next. **No-crossing needs nothing new:** two stretches of road
  keep their centre lines apart by both widest runoffs (40), both edges and a 20-stud gap, so one
  side may take the gap and still never reach the other road's edge (58 is the most; 60 would
  touch). The edge past it (rock, hedge, cliff) is chosen as before. No K-rail stands on a
  grove's side (one that would have is dropped).
- **The trees:** one item every 3 to 7 studs along the grove: half conifers (20 to 34 studs
  tall), a fifth broadleaves (14 to 22), the rest bushes (2.5 to 5). A tree stands at least 16
  studs past the tarmac and a bush 8, out to the grass's outer edge less half its own spread,
  so they sit back from the road rather than wall it in, and fill the grass where it is wide.
  Very low poly and flat-shaded: a conifer is a four-sided trunk and two five-sided cones, a
  broadleaf a trunk and a faceted blob, a bush a faceted lump; a few greens each.
- **Seeded and replayed:** the section carries one whole-number seed per grove side (`gv`); the
  server chooses it with the section, from a random stream of its own, so groves change nothing
  else the road chooses (measured: every curve and edge knot the same with groves off). Every
  device places the same trees from the seed and its copy of the curve (`Road/SplineGrove`); no
  tree goes over the wire.
- **Solid:** a tree's trunk is a wall to the car, a circle its trunk's width and the tree's
  height, met by the car's whole box (`Drift/SplineWorld`): the car stops against it and is
  pushed out of it as from a rock face. A bush is not solid: the car drives through it.
- **Drawn in the chunk's own mesh,** not as parts: a grove costs triangles (about 20 an item),
  no parts and no EditableMesh of its own. A chunk with a grove is built over two frames, the
  road then its trees, so no frame pays for both. A device that cannot make a mesh draws no
  trees (it draws the tarmac only, as before).
- **Walking:** the trunks are not solid to an avatar out of the car (`RoadGroundController`
  makes no tiles for them); a walker passes through a tree. Left for now.
- **Measured (DR-Lane5):** over 100 000 studs on five seeds, 6.2 grove stretches per 10 000
  studs, 10% of the road's sides; 3 904 items, none on the tarmac, inside its setback or past the
  grass. A chunk with a grove holds 60 items on average, 191 at most (about 4 000 triangles);
  65 of 209 chunks have one. A grove chunk builds in 10.4 ms on average across its two frames,
  the trees 7.2 ms at worst. Driving through a run at 80 studs a second, teleported along the
  curve: through two groves (211 trees in the window, 752 plain parts, none of them trees) frames
  were 8.3 ms mean, 10.5 p99, 17.6 worst; on road with no grove, 8.3, 10.5 and 17.1. A trunk
  stopped 60 of 60 drives at it, the box ending clear of it; a box inside one was pushed out
  60 of 60; a sweep and a push near a grove cost about 0.1 ms.

### Grand cliffs

T-185. The user, 2026-11-13: *"cliffs should be more solid bodied and grand. the farther you get
from a switchback, we can have sections where the average cliff height is huge, and then comes
back down again as we near a switchback"*. Read as both edges: the rock face rising on the uphill
side (where "height" applies most) and the cliff drop on the downhill side.

- **Solid bodies.** A rock face is no longer a sheet with a ledge: it is a body with a jagged face
  (three facets up), a top of scrub (14 studs deep near a turnaround, 36 grand), and a back slope
  down to the ground again (36% of its height behind it), its ends closed where it starts and
  stops. A cliff face is jagged too (four facets down), stepping further out the deeper it goes
  (7 to 16 studs), its ends closed straight down from the lip.
- **How grand, by distance from a turnaround.** Each section carries a **grandeur**, 0 to 1, as
  eased knots every 60 studs or so (`gd`). It is 0 within 250 studs of the nearest turnaround (a
  hairpin, either bend of a switchback, either of a double hairpin's), either way along the road,
  and rises (smoothstep) to 1 at 850. The faces grow with it: rock 25-60 studs tall near, 140-220
  grand; slope 50-70 degrees near, 64-78 grand; the cliff 80 deep near, up to 200 grand. (Before
  T-189, just past a hairpin the uphill side was hedge for 400 studs.)
- **Chosen by the server, from no random stream:** the distance behind is from where the last
  turnaround ended, the distance ahead from the plan (the stretches still to run before the next
  one, which can only come later than that, never sooner). Clients replay the knots. Measured:
  with and without it, every curve, runoff, edge, K-rail and grove knot is the same.
- **The leg above stays on top.** Wherever a rock body that grand would reach under older road
  on its uphill side (that road's width plus 30 studs), its top stays 12 studs under that road;
  short of it, it may stand above it by at most 2 studs for every stud it keeps off. Then the
  grandeur never rises or eases faster than 0 to 1 over 300 studs (a cut-back as a section
  begins can be faster: 18 of 1 884 knots, measured).
- **To the car nothing changed:** a rock face is still a wall `RockHeight[1]` (25) high at the
  grass's outer edge, a cliff still a lip.
- **Measured (DR-Lane5), five seeds of 20 000 studs**, studs from the nearest turnaround:

  | Distance | Grandeur | Rock height, mean (most) | Cliff drop, mean |
  |---|---|---|---|
  | 0 to 250 | 0.00 | 47 (64) | 72 |
  | 250 to 550 | 0.08 | 60 (145) | 81 |
  | 550 to 850 | 0.43 | 108 (226) | 118 |
  | 850 and on | 0.78 | 160 (230) | 156 |

  No rock point stands above older road it is under; none within 190 studs of a turnaround is
  grand at all. Choosing it costs a section about 0.02 ms (0.24 mean, 1.2 worst, all in).
- **Drawing cost (seed 31337, 8 000 studs):** about 2 490 triangles a chunk (1 850 before), the
  window round the car about 12 500 (9 200); a chunk builds in 9.1 to 9.9 ms on average, 14 to 16
  at worst (7.2 and 10.8 before). Driving a run at 80 studs a second through a grand leg and down
  to its hairpin, teleported along the curve: frames 8.3 ms mean, 10.2 p99, 23.5 worst; 8 chunks
  of 2 190 triangles on average, 5 meshes alive. Again on another seed, 2 400 studs from the
  start through a leg at full grandeur: 8.3, 10.4 and 14.8 (the groves' measure was 8.3, 10.5 and
  17.6).
- **Their shadows: the hidden boxes are gone (T-229).** From T-178 to 2026-11-15 the faces and
  the road's surface cast through plain boxes hidden behind and under them (`RockShade_*`,
  `RockShadeTop_*`, `CliffShade_*`, `RoadShade_*`, about 78 of a chunk's 186 parts), because a
  MeshPart drawn from an EditableMesh casts no shadow. The user had them removed completely on
  2026-11-15: *"remove the system that builds the shadow boxes under the track please - get rid
  of it fully. we will take a diff approach to shadows"*. Until that approach lands, the mesh
  road, its rock and cliff faces cast no shadow; the hedges, guardrails, the parts road and the
  car still do (DECISIONS.md).
- **Built a few ms a frame (T-193).** A chunk's build hands the frame back whenever 3 ms of it
  is spent (`Mesh.SliceMs`) and carries on next frame; the chunk is put in the world only when
  all of it is done, so nothing arrives late. A chunk drawn short (the road had not reached its
  end) stays up until its redraw is whole. Driving the same three stretches at 80 studs a second
  (seed 1453038578): frames over 20 ms 7, 2 and 0 before, 0, 0 and 0 after; the worst frame 98,
  32 and 20 ms before, 19, 14 and 12 after. A chunk now takes 4 to 6 frames and the most any one
  frame pays is about 4 ms on the client (6 at worst in the tests, where one step overruns).
- **Rock on the inside of a tight bend (T-193).** Within `TightRockLook` (60 studs) of a bend
  tighter than `TightRockRadius` (250) on its side, a rock body is less grand (none at the
  tightest bend), reaches no further than `TightRockReach` (0.65, up from 0.9) of the way to the
  bend's centre, and once squeezed is no taller than `TightRockAspect` (2.5) times its reach,
  so it no longer folds over itself where the profiles turn in. (Its shadow-box cutting went with
  the boxes, T-229.)

### One mountain through the turns (no hedges)

T-189. With no hedge to hide the change of sides, the mountain is joined through each turnaround:

- **One point, both sides.** The edges change sides where the heading crosses the fall line (or at
  the section's start, if that crossing was in a section already laid), both sides at once.
- **Where the rock meets the drop on one side** (the outside's rock ends where its cliff starts,
  the inside's the other way round), each body's end is closed by its cap (T-185), and a wall in
  the plane of the join, drawn both ways, closes the space under the rock body's end from the
  cliff's face out to the body's back foot and down to the cliff's foot, so nothing shows through
  under the rock from the drop side.
- **Low rock under the leg above.** Just past a hairpin the uphill rock is right under the leg you
  came down, and even a near-turnaround body (25-60 studs) would stand up through that road. So
  the grandeur goes **below 0, to -1** (`gd`), checked at every knot including the turnaround
  itself: the body shrinks toward `LowRockHeight` (4 studs) with a 3-stud scrub top, until its
  top is 12 studs under the road it reaches beneath. Only road the body reaches under counts at 0
  and below (the "2 studs per stud beside it" rule stays for grand bodies). To the car the rock is
  still a 25-stud wall.
- **Measured (DR-Lane3), five seeds of 20 000 studs (100 468 studs of road), before / after:**
  - hedge stretches: 163 (16.2 per 10 000 studs) / 0
  - gaps between one rock body and the next (any side, more than 1.5 studs): 84 (8.4 per 10 000
    studs, mean 467 studs, longest 1 558; 46 of them on the same side) / 0
  - changes of side: 41 (4.1 per 10 000 studs), both sides within 0.25 studs of each other, all
    inside the band along the fall line
  - rock lowered below the near-turnaround size: 22% of rock points (2 studs apart), about 4%
    of them all the way to 4 studs; no rock point stands above older road it is under
  - **a wall ahead in a turnaround** (46 turnarounds, a ray along the heading meeting a rock
    face's foot within 4 studs): at the turn's middle, within 150 studs 4 / 5 times (at 98 to 147
    studs), none within 1 000 studs 38 / 37 times, since the outside's rock ends there. A quarter
    of the way into the turn, 23 of 46 meet the outside's rock within 150 studs (89 to 145 studs)
    after T-189. This is the "staring at the mountain" the continuous-mountain plan (T-190,
    `continuous-mountain.md`) sets out to fix.
  - drawing (seed 31337, 8 085 studs): 53 601 triangles in 17 chunks, still within the mesh
    budget.
- **What is still a ribbon** (T-190's work): a rock body on the outside of a hairpin stands over
  nothing, so from below or beyond it its underside shows; between two legs there is still haze.

## UI

None. The TEST ONLY panel loses its guardrail button.

## Server and client

- **Server:** chooses the edges with the curve, sends them with the sections, places the car and
  the respawn as now.
- **Client:** replays the edges, draws them, and drives on them through `SplineWorld`.

## Contracts

- `RoadSpline`'s section data gains each side's runoff and edge knots, and the K-rail runs
  (`CONTRACTS.md`, in the same commit); since T-181, its gravel runs (`gl`) too.
- And, with T-185, the faces' grandeur knots `gd` (`CONTRACTS.md`, in the same commit).
- T-189: no hedge (kind 2) is sent any more, and `gd` runs from -1 to 1 (`CONTRACTS.md`, in the
  same commit).
- `setRails` and the guardrail message are removed.
- `Config.Road.Mode` defaults to `"spline"`.

## Analytics

None yet.

## Monetization

None.

## Platform risks

None. A Japanese mountain road is a setting, not a real place, brand or road: no real road layout,
signs or names are copied.

## Art and sound

Programmer art only, as "Left out" says. The setting's look (references, palette, lighting) is set
in `ART-DIRECTION.md` "World" with the next feature.

## Testing

- **Unit tests** (the spline tests, run from the DebugBridge): the cross-section at a point gives
  the right surface and edge on both sides; a cliff lip ends `probe`; a rock face, a hedge and a
  K-rail stop `sweep`; server and client replays give the same edges; no-crossing holds with the
  wider clearance over long seeded roads; the grass stands `RoadLip` below the tarmac past a gravel bevel, and the
  bevel is no slope to the car (T-184). SplineWorldTests: a tail over the bevel tips the drawn car
  and changes nothing else (line, speed, walls, air).
- **In the lane:** a scripted run with the car steered wide on purpose: it reaches the grass,
  slows, hits a rock face and grinds, goes off a cliff and is respawned. Count each. Frame time,
  meshes in use (at most eight), triangles per chunk, parts per chunk.
- **Then the user drives it there,** before it merges.

## Open questions

- None blocking. The numbers above are first guesses to drive and tune.
