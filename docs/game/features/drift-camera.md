# Feature: The drift camera's style

**Status:** approved, **and built** — step 1 (`T-071`): the three numbers that already
existed, measured and then chosen, and the move to `Config/Camera.luau`; step 2 (`T-072`):
the roll and the speed shake. **Owner task:** `T-071`, then `T-072`. What is left is the
user's: how close is closer, whether the roll goes the right way round, and the two
offers below that were deliberately not built.

The camera itself is built and approved (`drift-model.md` "Camera", `DECISIONS.md` 2026-11-03): a
port of the reference game's in-game camera, fixed radius, no roll, no zoom, no position smoothing.
This is the layer of style on top of it. The user asked for five things:

> *"bring the camera in closer by default, then have it pickup some fov while the speed increases,
> just slightly. add some more stylish camera effects you might see in drift games too. the way it
> adjusts automatically to look more in the direction of the drift, a touch of roll maybe? idk see
> what games do that are popular drifting games for the camera."*

## The useful surprise: three of the five already exist

They are numbers, not new code. That is worth saying first, because it changes what this plan is.

| What they asked for | What the camera did before `T-071` | What happened |
|---|---|---|
| **Closer by default** | `CamOffset = (0, 14.3, 53.6)` studs — a **55.5-stud radius**, 14 up and 54 back. The reference's own default is 8 m up and 10 m back, which is **45.7 studs** and much steeper | **Done:** `(0, 17.2, 42.7)`, a **46.0-stud radius at 22°**. See "How close is closer" below — the radius is the one number here that is a judgement, and the user has the last word on it |
| **FOV picks up with speed** | **Already ported.** `CamFovBase 60 + CamFovPerSpeed 0.14 × speed`, eased at `CamFovRate 0.5/s`. At 179 studs/s that targets **85°** | **Measured first, and the premise was wrong both ways.** See "What the FOV was really doing". Reshaped to `52 + 0.18 × speed` at `2/s` |
| **Looks more into the drift** | **Already ported,** and deliberately tiny: the camera eases toward a point behind the car's *travel* by an ease-in-out of slip, and then only `CamVelocityBlend = 0.05` of that is taken. The 5% compounds frame to frame because the leaned target feeds the next frame's resting direction | **Done, and it is about time rather than angle.** See "What the lean was really doing". `0.05 → 0.12` |
| **A touch of roll** | **None, on purpose** | **Done** (`T-072`): 4 deg, saturating at 45 deg of slip, eased at 6/s. See "The roll, and why it was taken out" |
| **More stylish effects** | None | **Done** (`T-072`): the reference's own speed shake. See "The stylish effects" |

## What the FOV was really doing

Measured over a 60-second drive from a standstill, with the shipped `60 / 0.14 / 0.5`,
before anything was changed:

| | |
|---|---|
| Over the whole drive | **60.0° → 82.1°, a 22.0° swing** |
| Worst it ran behind its own target | **3.6°** |
| Once up to speed (`t > 16 s`) | **76.6° → 82.1° — a 5.4° band**, median 80.1° |
| The speeds actually driven then | 115 → 159 studs/s (p5–p95) |
| At 40 / 80 / 110 studs/s | **63.0° / 68.0° / 76.4°** against targets of 65.6 / 71.2 / 75.8 |

**So `CamFovRate` was never too slow to arrive.** The car takes sixteen seconds to reach
speed and the FOV's time constant was two, so it kept up to within 3.6°.

**And 22° is not what the player sees.** All of it is spent in those first sixteen seconds,
once a run. After that the car lives in a 44-stud-wide speed band, 0.14°/stud buys 6° of
it, and the FOV sits wide — around 80° — and never visibly moves. The user asking for the
FOV to "pick up with speed" was right about what they were feeling and the number in the
config was the wrong place to look.

**So the fix is the shape, not the size:** a lower base and a steeper slope put the swing
inside the speeds that are driven, and a faster rate stops the dips a drift takes out of
the speed being smoothed away. `52 / 0.18 / 2` measures **70.7° → 80.9° in play, a 10.2°
band — nearly double — with the top unchanged** (80.9 against 82.1). Nothing got wider than
it already was; the bottom moved.

## What the lean was really doing

Where the camera **settles** behind a car held at a fixed slip, measured, with how far round
toward the travel that is:

| Slip | `0.05` (shipped) | `0.08` | `0.12` (chosen) | `0.18` | `0.25` |
|---|---|---|---|---|---|
| 30° | 12.2° (41%) | 15.8° (53%) | **18.9° (63%)** | 21.9° (73%) | 24.0° (80%) |
| 60° | 45.9° (77%) | 51.4° (86%) | **54.9° (91%)** | 57.4° (96%) | 58.9° (98%) |
| 90° | 83.1° (92%) | 86.9° (97%) | **89.0° (99%)** | 90.5° (101%) | 91.3° (101%) |

**The settled angle was never the problem:** at 0.05 the camera already ends up 77% of the
way round in a sustained 60° drift. What the number really buys is **how long it takes**,
and a real drift is a second, not twenty:

| One second into a drift | `0.05` | `0.12` | `0.18` |
|---|---|---|---|
| at 60° of slip | 36% round | **52%** | 58% |
| at 30° of slip | 16% round | **28%** | 36% |

Past about 0.25 the camera is behind the travel before the slide has finished opening,
which is the side-on shot the small number existed to avoid.

**The lean also drops the camera** as it swings wide, and that is why `CamOffset` gained
seven degrees of elevation in the same change: at the old flat 14.9°, `0.12` left the camera
**5.9 studs** above the car in a 60° drift against today's 8.5 — roof height. At 22° it
settles at 7.2 and a drift frames about as it does now.

## How close is closer

Measured at `CamVelocityBlend = 0.12`, which is what the drift column assumes:

| | Radius | At rest | In a 60° drift | The car on screen |
|---|---|---|---|---|
| Before | 55.5 @ 14.9° | 14.3 up, 58 away | 8.5 up, 59 away | 13.8° — 17% of frame height |
| **Chosen** | **46.0 @ 22°** | **17.2 up, 48 away** | **7.2 up, 52 away** | **16.5° — 21%** |
| Same flat angle | 46.0 @ 18.1° | 14.3 up, 48 away | 5.9 up, 52 away | 16.5° — 21% |
| Steeper still | 46.0 @ 26° | 20.2 up, 48 away | 8.4 up, 52 away | 16.5° — 21% |
| The reference's other default | 45.7 @ 38.7° | 28.6 up, 48 away | 12.7 up, 51 away | 16.7° — 21% |

**The radius is a judgement, not a measurement, and it is the user's.** All five are one
number in `Config/Camera.luau`.

## The roll, and why it was taken out

This is the one place this feature has to be careful, because the user has already rejected roll
once, in those words:

> *"THE camera is off in a big way. it spins/rotates wayyyyy to far and i'm not even sure if it's
> the right direction. just copy drifto for now."*

**What they drove was the reference's *predecessor* camera**, which the decompile also contains and
which the reference does not run. Its numbers are the whole story:

```
CameraController.cs:  maxAngle = 45°,  driftAngleForMaxCameraTilt = 20°,  maxAngleChangeRate = 20
```

**45 degrees of roll, reached at only 20 degrees of slip.** A car is barely sideways at 20° and the
horizon is already at 45°. That is not a tuning problem, it is a different intention, and it is why
the first build was corrected to the in-game camera with no roll at all (`DECISIONS.md`).

So: **the shape is right and the numbers were violent.** The same formula at a ninth of the gain is
a lean you feel and do not notice. That is what "a touch" means, and it ships as three numbers the
user can turn to zero.

**What `T-072` built, measured.** `CamRollMax = 4°`, `CamRollAtAngle = 45°`, `CamRollRate = 6/s`,
against the predecessor's 45 / 20 / 20:

| Slip held | This camera leans | The predecessor leaned |
|---|---|---|
| 10° | **0.89°** | 22.5° |
| 20° | **1.78°** | **45°** — already at full tilt |
| 30° (an ordinary drift) | **2.67°** | 45° |
| 45° and past it | **4.00°**, the stop | 45° |

The **horizon** tilts 3.92° where the camera is told to roll 4.00°, because the camera is pitched
down and some of a roll about the look axis goes into the pitch instead. Four degrees moves the edge
of a 1080-line screen by **67 pixels**, so this is nothing like invisible.

**And it is a lean, not a flick.** Over a hard 20-second drive the worst single frame of roll is
**0.147°** at 60 FPS — a twenty-fifth of the whole lean — and 0.293° at 30 and 0.073° at 120, which
is the same angular speed at every frame rate. The predecessor chased at rate 20 against this 6.

**Which way round it goes is the one judgement in it, and it is the user's.** The camera banks *into*
the corner, the way a motorcycle does: a positive slip is the car travelling out to its left, which
is a **right-hand** drift (the nose is turned into the corner, the tail is out to the left), and the
camera rolls right with it. The user said of the predecessor that they were "not even sure if it's
the right direction" — **negating `CamRollMax` is the other convention**, and it is one character.

**If roll comes back at anything like the old gain, it is the wrong camera again.** That sentence is
in `CarCameraController`'s header; `T-072` amended it rather than deleting it, because one of the
three *is* back and the file should say so.

## The stylish effects, and what Roblox can actually do

The user asked what popular drift games do. Honestly, with what is and is not possible here:

| Effect | What it is | Verdict |
|---|---|---|
| **Speed shake** | The reference has it — `CameraShake.cs`. A random rotation and position kick every `_shakePeriod` (0.05 s), scaled by speed as a share of top speed, lerped back toward zero continuously. The result is a camera that gets *busy* at speed rather than violent | **Built** (`T-072`). See "What the shake really is" |
| **Pull back when sideways** | The predecessor's drift zoom: distance × up to 1.5 at 90° of slip. Very common in drift games — the car gets smaller as it goes sideways, so you can see the whole slide | **Offer it.** Same caution as the roll: it was removed for being the wrong camera, and the same formula at a small multiplier is a different thing from the old one |
| **Speed vignette** | Darkened corners that close in with speed. Not a camera effect — a full-screen UI gradient | **Offer it, cheaply.** No post-processing needed, one `ImageLabel`, and it reads strongly on a phone |
| **Directional / motion blur** | What most racing games use for speed | **Cannot.** Roblox has a `BlurEffect` but it is uniform, not directional — it blurs the car and the road equally, which reads as "out of focus", not "fast" |
| **Chromatic aberration** | Colour fringing at the edges at speed | **Cannot.** No such post effect, and faking it per-frame is not affordable |
| **Camera whip / lag** | The camera falling behind on a hard turn and catching up | **Deliberately not.** This camera has **no position smoothing** by design — it swings at a fixed radius, and reintroducing lag is the third of the three things that made the predecessor wrong |

## What the shake really is

**The only honest unit for a camera shake is screen pixels.** A rotation of the camera and a
sideways shift of it forty-six studs behind the car are the same thing to the player: both move the
whole picture. So the shake was tuned on what the car does on screen, not on the numbers in the
config — at the FOV the camera is actually running at that speed, on a 1080-line display.

At the shipped `ShakeRotation = (0.15, 0.15, 0.10)°` and `ShakePosition = (0.07, 0.07, 0)` studs:

| Speed | The kick | The picture moves, worst frame | …on average |
|---|---|---|---|
| Standing still | **0.0000°** | **0.00 px** | 0.00 px |
| A quarter of top (45) | 0.043° | 1.16 px | 0.23 px |
| Half (90) | 0.086° | 2.04 px | 0.40 px |
| Three quarters (134) | 0.129° | 2.72 px | 0.54 px |
| Top speed (179) | **0.172°** (2.2 px) | **3.27 px** | **0.65 px** |

**Exactly linear in speed**, as the reference's is, and exactly nothing at a standstill.

**None of it is in `maxRollDeg`** (`T-086`): that figure is the roll alone, the angle the camera was
told to apply. The shake appears in **`maxRenderedRollDeg`**, which is roll and shake on the same
rendered CFrame — at 60° of slip at top speed the two read **4.000°** and **4.062°**, and the 0.062°
between them is the shake's roll kick.

**Is that enough, and is it too much?** For scale, the car is about **210 px** tall on that screen,
so the worst frame of the buzz is **one and a half per cent of the car**. The ladder either side was
measured: `0.10` gives 2.2 px worst and 0.44 mean, which is under what is felt; `0.20` gives 4.5 and
0.88; `0.30` gives 6.7 and 1.3, which reads as a shimmer rather than a buzz. `ShakeRestoreRate` is
the texture dial at a fixed size: 8 is a sway (4.0 px worst), 24 is a fizz (2.5).

**The honest answer is that it wants to be small.** A camera that jitters while the player is
placing a drift at 140 studs/s is worse than no shake at all, and the lever that actually sells
speed in this game is still the FOV.

**It does not depend on the frame rate**, which the reference's own does. The kicks are chosen on
their own clock from a seeded sequence and the camera decays toward zero by an *exact* exponential —
two half steps leave it where one whole step would — so 30, 60 and 120 FPS get the same kicks at the
same moments. (The reference *adds* its kick every `Update`, so its shake grows with the frame rate.
That is not ported.)

## How it plays

You sit closer behind the car than you do now. Build speed and the view opens up — not a lot, but
enough that 110 studs/s looks different from 40 — and the picture starts to buzz slightly. Put the
back out and the camera swings wider toward where you are actually travelling, and leans a few
degrees with the slide. Catch it and all of it settles.

**Step 1 (`T-071`) was the closer camera, the reshaped FOV and the wider swing; step 2
(`T-072`) is the buzz and the lean.** All of it is built.

## Zoom

The user (`T-152`): *"allow me to smoothly zoom in and out with the camera"*, then *"via scroll
wheel"*.

- **The mouse wheel moves the camera nearer or farther** along its current offset from the car:
  distance and height scale together down to 0.6×. Closer than that, the camera rises slightly behind
  the car while keeping the chase angle it would have at 0.6× for the current hill, slide and speed.
  The lens opens between 1× and 0.6× so the roof sits lower in the frame and more road shows above it.
- **Smooth:** each notch moves a target by `PlayerZoomStep` (×1.12, multiplied, so a notch is the same
  size of step at any distance), and the camera eases to it at `PlayerZoomRate` (10/s, about 0.3 s to
  arrive). A burst of notches eases to the sum; nothing jumps.
- **Limits:** `PlayerZoomMin` 0.4× (18.4 studs) to `PlayerZoomMax` 1.8× (82.8 studs) of the 46-stud
  distance. **The default is 1×, exactly the approved camera:** at 1 the zoom code does not run.
- **Kept for the session,** across respawns and runs, not saved.
- **It is not the predecessor's drift zoom.** It never moves on its own. Like the pan it scales the
  *rendered* camera, downstream of the stepped targets, so the follow, lean, roll and shake are
  unchanged and the frame-rate rule still holds.
- **While driving, the wheel does nothing else:** it is sunk above Roblox's own camera, so the
  avatar camera's zoom does not move underneath it. It is heard even though the steering pad covers
  the whole screen (the pad marks every notch as already handled, so the zoom listens regardless),
  except over a scrolling list, which keeps its scroll. Out of the car and in the garage the wheel
  is passed through to whatever else wants it.
- **Mouse wheel only.** Touch pinch and gamepad zoom are left out for now.

## Hills

The user (`T-156`): *"here i'm going up a steep hill, but the camera keeps it's pitch the same as if
it's flat. can u have it adjust slightly to pitch up according to the strength of hte hill it's going
up?"*

**What was really happening was worse than "the same as flat":** the camera pitched further *down*
on a climb. The look point's height eases at `CamHeightRate` (1/s), so on a steady climb it sat
`climb rate / 1` studs under the car — 4 to 5 studs at 70 studs/s up 4°, and the view looked 3–4°
further down than on the flat. On a descent the same lag lifted the view 5–6° over the drop.

Two numbers fix it, both off the road's grade under the car (the smoothed ground normal, measured
along the way the car is travelling, so a slide across a banked corner is not read as a hill):

- **`HillLookFollow` (1):** the look point's eased height is carried up or down with the road's
  steady climb. Bumps and jumps are still eased exactly as before, because it follows the road's
  normal, not the car's vertical speed. This one is inside the stepped targets.
- **`HillPitchUp` (0.5) / `HillPitchDown` (0.3):** the rendered view is then tipped about the car by
  that share of the grade — up on a climb, down (less) on a descent — eased at `HillPitchRate`
  (3/s), lidded at `HillPitchMax` (10°). The endless road tops out at 8° of grade, so that is at
  most 4° up and 2.4° down. Like the pan, zoom and roll it is applied to the rendered camera only.

Measured on the spline road, the same recorded drive replayed through the old and the new camera:

| | Old camera | New camera |
|---|---|---|
| Up 4.2° at 70 studs/s | pitched **-23.3°** (3–4° more down than flat) | **-17.1°**: 6.2° higher, about 2° up from flat |
| Over the crest (4.2° to 1.3°) | worst frame 0.168° | worst frame **0.093°**; tip 2.1° to 0.1° in a second |
| Down 3° at 110 studs/s | pitched **-13.1°** (5° *up* from flat) | **-19.1°**: about 1° down from flat |

**Flat ground is exactly today's camera:** on flat ground, or with the three shares at 0, every
frame of a 2,025-frame recorded drive matched bit for bit. **The descent is the judgement call:**
it used to look up over the drop by accident and now looks slightly down the road. To keep the old
descent, it wants `HillLookFollow` split by direction, which is a small change.

## The car lower on screen

The user (`T-291`): *"generally, I want the car to sit lower on the screen, closer to the bottom,
and that means we will be able to see over crests a bit better"*. Framing only: the lag, the lean,
the swing and the roll are the approved camera's.

**Two levers, because the brief is two things.** Aiming the view up puts the car lower, but it
shows **no more road past a crest**: past a crest the road is hidden by the road itself, and only
a higher eye sees over it (measured: the aim alone left the visible road exactly where it was). So:

- **`CamAimUp` (16.7°):** the rendered view is turned up about its own right axis, after
  everything else, so nothing the targets read moves. A fixed angle, so the car rides a little
  higher as the FOV opens with speed. The roll is applied *before* it, about the axis through the
  car, so the horizon banks about the car rather than swinging it sideways.
- **`CamOffset` raised from 22° to 26° at the same 46.0-stud radius** (`(0, 20.18, 41.37)`): the
  eye is 3 studs higher. The radius is what `GroundTiles.limit` and the vista tests read, and it is
  unchanged.
- **A guard** so the car is never cut off: the aim is capped where the car's lowest point
  (`CamFrameCarRadius`, 9 studs below its middle) would pass `CamFrameBottom` (0.95 of the screen),
  and eased there at `CamAimRate` (4/s). It reads the camera **at rest** — offset, zoom and FOV —
  not the live frame: read live, it fed the camera's frame-to-frame wobble into the picture and
  `JitterTests` failed at 0.47° a frame. It bites at low speed (the 52° standstill FOV makes the
  car big) and with the wheel zoomed in; at the default zoom at 120 studs/s and up it does not.

Measured, the car's middle and bottom as a share of screen height from the top (synthetic drives
through the real `_advance`, the AE86's box projected):

| | Before | After |
|---|---|---|
| Straight, 120 studs/s | 0.54 / 0.63 | **0.75 / 0.87** |
| Straight, top speed | 0.53 / 0.60 | **0.70 / 0.80** |
| Standstill (guard: 7.6° of aim) | 0.57 / 0.73 | **0.73 / 0.90** |
| Held 90° drift | 0.52 / 0.58 | **0.74 / 0.81** |
| ±120° spin sweep, worst | 0.53 / 0.63 | **0.74 / 0.86** |
| 8° dip at top speed, worst | 0.53 / 0.61 | **0.70 / 0.81** |
| Wheel at 0.6×, standstill (aim off) | 0.61 / 0.90 | **0.63 / 0.95** |
| Wheel at 0.6×, 8° dip, worst | 0.54 / 0.70 | **0.68 / 0.88** |

The car never left the frame and its bottom never passed 0.95. Over a crest on the endless road
(8° up into 7.5° down), at 120 studs/s, the road stayed in sight past the crest's top:

| Car short of the top | Before (22°) | After (26°) | 30°, not shipped |
|---|---|---|---|
| 160 studs | 32 studs | **44** | 64 |
| 80 studs | 124 | **132** | 144 |
| 40 studs | 148 | **172** | the whole 400 checked |

30° sees much further over a crest and looks more top-down; it is one number (`CamOffset =
(0, 23.02, 39.87)`) if the user wants it.

## In the air

The user (`T-294`): *"when you get air right now (jump) the car falls and the camera slow looks up
and up and up. that's not great, try to keep it fixed on the car"*.

**Why:** the camera is placed at a fixed radius from the car, so it drops with it, but the look
point's height eased at `CamHeightRate` (1/s). Falling at 40-55 studs/s, the look point trailed
25-30 studs above the car, so the view tipped up as much as 28° and the car fell off the bottom
of the screen. Hill pitch, the ground normal and the T-291 guard played no part.

**The fix:** `CamLookLagMax` (2 studs) soft-caps how far the look height may trail. The easing
itself is untouched; only what the camera looks at is squashed (tanh), and the raw trail is held
within three caps, where the squash is already flat. So bumps look as they did, a fall is
followed, and a landing does not snap. `0` gives the old trail back.

Measured on synthetic jumps through the real `_advance` at 120 studs/s (8° kicker, ground pitch
-4.5°), where the car sits as a share of screen height from the top:

| | Before | After |
|---|---|---|
| 10-stud drop: car | 0.71 to 0.98 | **0.73 to 0.79** |
| 10-stud drop: view pitch | -6.3° to +10.5° | **-5.5° to -1.2°** |
| 40-stud drop: car | 0.71 to 1.40 (off screen) | **0.73 to 0.79** |
| 40-stud drop: view pitch | up to +28° | **-5.5° to -1.2°** |
| 40-stud drop at 45° slip: car | 0.67 to 1.33 | **0.70 to 0.78** |
| Worst frame jolt at landing | 0.0195 of the screen | **0.0082** (the car stopping in one frame) |
| Back within 0.5° of ground pitch | 4.1 s after landing | **2.5 s** |

On 2,800 studs of the endless road the capped view differs from the uncapped one by at most 0.04°.

## Seeing over a hilltop

The user (`DR-14`): *"auto adjust camera height to maintain a certain elevation above the road.
When you crest or are going uphill, I don't like that you lose visibility of what's coming
because the camera is so low."*

**The first build was sent back.** It raised the camera whenever the road ahead climbed, up to
14 studs on every climb. The user: *"the main reason i added it was for situations that occur
mostly while going downhill. i don't feel a difference when going downhill. i feel it when im
going uphill and im not sure i like it. the uphill cam i had no issues with"*. Asked which
downhill moment hid the road, they picked **"Going over a hilltop, the road past the top drops
out of sight"**. That build is gone: climbs are the approved camera again.

**What was measured before changing anything** (`DebugRoadProbe`, the camera without a lift):

- **Climbs, the flat, dips and straight descents hide nothing.** The road never drops behind
  itself and never leaves the frame; on a -13° descent it stays in sight past 600 studs. The
  car's own body covers only the first 16 to 32 studs in front of it, on any grade.
- **Over a hilltop the road past the top is skimmed, not hidden.** On the sharpest crest the
  generator lays (8° up into 8° down, `MaxGradeRate`), the 60 studs of road past the top take
  **3 pixels** of a 1080-line screen when the car is 112 studs short of the top, **12** at 88
  studs and **27** at 64. The eye sits a fixed 20 studs over the car, so as the car climbs to the
  top the top is level with the eye's line, and the far side is seen edge-on. Only a higher eye
  looks down it (`T-291`'s finding); aiming the view cannot.

**The road lift, rebuilt:** "a certain elevation above the road", made exact. For every two
points of the spline road ahead of the car, out to `RoadLiftAhead` (120 studs), the line through
them is carried back to where the eye stands. On a plane (a straight climb, the flat, a straight
descent) every such line *is* the road under the car carried back, and the eye already sits its
approved height above it. Over a top, the line from the road beyond through the top rises back
**above** the road under the car: how far above is how much the top is in the way. Less
`RoadLiftFree` (1 stud), times `RoadLiftShare` (1), capped at `RoadLiftMax` (14 studs), that is
how far the camera rises. It rises at `RoadLiftRiseRate` (2/s) and comes down at
`RoadLiftFallRate` (1/s).

- **Only a top ahead of the car lifts it:** a crest, or a descent tipping over into a steeper one.
  Road behind the car is not read, so a dip never lifts it.
- **Straight up,** still looking at the same point. A swing up about the car at the same radius
  was built first and measured worse: for the same height it pitched the view further down and
  put the car lower on screen.
- **Off the road's curve, never a ray** and never the car's own height, so the springs and a jump
  cannot move it, and every machine gets the same answer.
- **Rendered camera only,** after the hill pitch and before the pan and zoom: nothing the stepped
  targets read moves. The framing guard (`CamFrameBottom`) reads the raised camera.
- **No top ahead, and no road** (the garage, the playground): no lift, the approved camera bit for
  bit. So is `RoadLiftShare = 0`.

Measured in lane 1 through the real camera at 110 studs/s, before = `RoadLiftShare` 0. "Pixels
past the top" is how much of a 1080-line screen the 60 studs of road past the next top take:

| Car short of the top | Sharpest crest laid (8° into -8°) | The live run's crest (8.5° into -2.5°) |
|---|---|---|
| ~110 studs | 3 → **15** px | 11 → **21** px |
| ~85 studs | 12 → **30** | 21 → **37** |
| ~60 studs | 27 → **53** | 38 → **59** |
| ~40 studs | 54 → **93** | 68 → **95** |

| Road | Lift | Same camera as before? |
|---|---|---|
| Flat | none | **yes**, every frame to 0.000000000 studs |
| Straight 12° climb | none | **yes** |
| Straight -13° descent | none | **yes** |
| A -10° dip into a +10° climb | none | **yes** |
| Sharpest crest laid | up to 13.2 studs; eye 24.6 → 34.7 over the car | the view looks down 14.9° at most, against 6.9° |
| A -2° descent tipping into -12° | up to 11.3 studs | looks down 15.2° at most, against 8.1° |
| The live run's 8.5° climb, until 180 studs short of its top | none | **yes** |
| The live run's -3° to -13° descent, which steepens as it goes | up to 5.2 studs | looks down 12.1° at most, against 8.6° |

- **It eases:** the lift moves the eye at most 0.26 studs a frame at 110 studs/s (0.28 at 160).
  The eye's frame-to-frame change in vertical speed goes from 0.007 to 0.020 studs over a crest,
  and is unchanged everywhere with no lift.
- **The car stays framed:** its middle sits at most 0.775 of the way down the screen, against
  0.765 without.
- **The cost is the view tilting down over the top,** because the eye is higher and still looks
  at the car: about 8° more than without at the sharpest crest. That tilt is the camera looking
  down the far side.
- `JitterTests` passes unchanged (shimmer 0.0981°): it drives with no road, so the lift does not
  run there.

**Tuning:** `RoadLiftMax` and `RoadLiftShare` decide how high it goes over a top; `RoadLiftAhead`
how early before the top it starts; `RoadLiftFallRate` how long it stays up past the top.

## Left out

- **Anything the player can change**, apart from the wheel's zoom above. All of this is one look,
  tuned once. A camera settings screen
  (shake on/off, roll on/off, a distance slider) belongs in `SETTINGS.md` and the UI phase — though
  the reference does carry a camera-mode switch, and these numbers are already shaped to be
  switched off.
- **A cinematic or replay camera.** There is no end of run to cut to yet (`endless-run.md`).
- **Anything that touches how the car drives.** The camera reads the model and never writes to it.
- **The pan** (`T-036`), the player's own right-drag orbit, which is unchanged and must stay
  downstream of everything here.

## Rules and numbers

**The camera's numbers moved to `Config/Camera.luau`** (`T-071`): all seventeen, name for
name, so `CamOffset` is still `CamOffset`. They have nothing to do with how the car drives,
and the move was proved free before anything else changed — with the old values in the new
file a recorded drive put the camera and its look point in exactly the same place, step for
step, as the build before the file existed. **`T-072` then added seven** (the roll's three
and the shake's four), and proved the same way that zeroing them gives that build back.

| Number | Now | What it does |
|---|---|---|
| `CamOffset` | **`(0, 20.18, 41.37)`** — 46.0 @ 26° | `T-291`: raised 4° at the same radius, to see over crests. Was `(0, 17.2, 42.7)` at 22° (`T-071`), and 55.5 @ 14.9° before that |
| `CamAimUp` | **16.7°** | `T-291`: the view turned up so the car sits lower on screen. 0 is the camera before it |
| `CamAimRate` | **4 /s** | How fast the aim eases to what the guard allows |
| `CamFrameBottom`, `CamFrameCarRadius` | **0.95, 9 studs** | The guard: the car's lowest point, taken as 9 studs below its middle, stays above 0.95 of the screen |
| `CamFovBase`, `CamFovPerSpeed`, `CamFovRate` | **52, 0.18, 2** | Was 60, 0.14, 0.5. The in-play swing roughly doubles; the top is unchanged |
| `CamVelocityBlend` | **0.12** | Was 0.05. How much it leans into the drift. **Compounds step to step**, so the number is nothing like the answer: what it really moves is how fast the camera gets round, not where it ends up |
| `CamRollMax` | **4°** | The whole roll, at `CamRollAtAngle` of slip. The predecessor's was 45. **Negate it to bank the other way** |
| `CamRollAtAngle` | **45°** | Slip at which the roll saturates. The predecessor's was 20 |
| `CamRollRate` | **6 /s** | How fast the roll follows: a 167 ms time constant. The predecessor's was 20, which is most of why it felt like a flick |
| `ShakePeriod` | **0.05 s** | How often a new kick is chosen. EXACT, the reference's own |
| `ShakeSpeedStart` | **0.75** | Share of top speed below which there is NO shake at all (`T-082`). The user said the shake arrived too early: it is meant to say "flat out", not "the car is moving". At a 179 studs/s top speed that is 134 studs/s. **The size at top speed is unchanged by it** -- lower starts it sooner, and 0 is the old straight line |
| `ShakeRotation` | **(0.15, 0.15, 0.10)°** | The rotation kick at top speed. Nothing below `ShakeSpeedStart`, then linear from there to the top. 3.3 px of picture in the worst frame at the top, 0.65 in the average one |
| `ShakePosition` | **(0.07, 0.07, 0) studs** | The position kick, in the camera's own axes. About a pixel; the Z is zero because a dolly along the look axis is a 0.2% scale change and nothing else |
| `ShakeRestoreRate` | **14 /s** | How fast a kick settles back to zero: to half of itself before the next one arrives |
| `PlayerZoomMin`, `PlayerZoomMax` | **0.4×, 1.8×** | The wheel's zoom limits, as multiples of the distance (`T-152`). 1 is the default and today's camera |
| `PlayerZoomDollyStart` | **0.6×** | Below this distance the camera moves closer with the same viewing angle (T-321) |
| `PlayerZoomLift` | **0.2** | Additional eye height through the close range, at the same distance from the car |
| `PlayerZoomFovBlend` | **0.35** | Share of the remaining speed-based FOV range added by 0.6× zoom |
| `PlayerZoomStep` | **×1.12** | One wheel notch |
| `PlayerZoomRate` | **10 /s** | How fast the camera eases to the zoom a notch asked for |
| `HillLookFollow` | **1** | Share of the road's climb the look point's height is carried with (`T-156`). 0 is the old lag |
| `HillPitchUp`, `HillPitchDown` | **0.5, 0.3** | Share of the grade the view tips up on a climb, down on a descent |
| `HillPitchMax` | **10°** | Lid on the tip |
| `HillPitchRate` | **3 /s** | How fast the tip follows the grade |
| `CamLookLagMax` | **2 studs** | `T-294`: the most the look height may trail the car (soft cap), so a jump stays framed. 0 is the old trail |
| `RoadLiftAhead`, `RoadLiftSample` | **120, 8 studs** | `DR-14`: how far past the car the road is read for a hilltop, and how often |
| `RoadLiftFree` | **1 stud** | How far a top may stand in the eye's way before the camera rises, so small undulations do nothing |
| `RoadLiftShare` | **1** | Studs the camera rises per stud a top stands in the eye's way. 0 is the camera before it |
| `RoadLiftMax` | **14 studs** | The most the camera is raised |
| `RoadLiftRiseRate`, `RoadLiftFallRate` | **2 /s, 1 /s** | How fast it rises before a top, and comes back down past it |

**Every one of them must be settable to zero and give exactly today's camera back.** That is the
test that protects the approved feel, and it is how the roll ships without reopening an argument.

## UI

Only the optional speed vignette, if the user wants it: one `ImageLabel` in its own `ScreenGui`,
below everything else in `DisplayOrder`, never `Active` — the whole screen is a steering pad and a
GUI that takes input is a GUI that steals the finger (`endless-run.md` learned this the hard way).

## Server and client

Entirely the client's. The camera reads `Drift/Model`'s state and writes nothing anywhere.

**The fixed-step rule is load-bearing and must survive all of this.** The camera's targets run on
`CamTargetStep`, not the frame, because the lean feeds back into the resting direction — left at
frame rate the camera sat 16.2 studs above a drifting car at 30 FPS and 10.1 at 120, which is two
players getting different games. **The roll and the shake must not join that feedback loop:** both
are applied to the *rendered* camera, downstream of the stepped targets, exactly as the pan is.
Anything that feeds back has to be stepped, and the cheapest way not to think about it is not to
feed back.

**`T-072` held to that, and the measurement says so:** with the roll and the shake on, `rig.position`
and `rig.lookPoint` over a 20-second recorded drive are bit for bit what they were without them.
The roll lives in `rig.roll` and the shake in `rig.shakeRot` / `rig.shakePos`, and nothing that
builds a target reads any of the three — they are only ever multiplied into the CFrame that is
returned. The shake's kicks run on their own clock rather than once a frame, and it decays by an
exact exponential, so it is frame-rate independent without being stepped at all.

## Contracts

In `CONTRACTS.md`: `Config.Camera` now that the numbers have moved, every new number, and
any change to `CarCameraController`'s `DebugState()`. `T-071` changed no debug member and no
remote; the one entry it owes is `Shared/Config/Camera`, which it does not own the file to
add.

`T-072` owes three more, and no remote and no tag: `DebugState()` gains **`rolledDeg`**
(the roll the camera was told to take, where `rollDeg` is what the horizon actually did),
**`shakeRotDeg`** and **`shakePosStuds`** (the kick currently applied, decayed to where it
is now); `DebugProbe` gains **`maxRollStepDeg`** and **`rollDeg`**, takes a **`config`**
table of camera numbers to use for one run only, and its `maxRollDeg` is now **signed**;
and there is a new probe, **`CarCameraController:DebugShakeProbe(opts)`** — `{ speed,
seconds, fps, viewportY, config }` — which reports what the shake does to the picture in
degrees of arc and in screen pixels.

`T-086` changes no behaviour and adds one debug member. **`maxRollDeg`, in both `DebugProbe`
and `DebugRecord`, is now the roll the camera was *told* to apply** (`rig.roll`), not the
angle read off the rendered CFrame: that angle also carries the speed shake's roll kick, so
with `CamRollMax = 0` the old field reported about **0.085°** of "roll" that was entirely
shake. The CFrame figure is kept beside it as **`maxRenderedRollDeg`** (absolute, roll
*and* shake together) — the number for "how much is the horizon actually moving", never for
"how big is the roll". `maxRollStepDeg` follows the roll too, and is exactly 0 when
`CamRollMax` is.

## Analytics

None.

## Monetization

None.

## Platform risks

None.

## Art and sound

None, unless the speed vignette is built, which is one flat gradient and no asset.

## Testing

| Check | Measured |
|---|---|
| **Zeroing it all gives today's camera back** | Every new number at zero: the camera's position and look-at over a recorded drive are **identical** to the current build, step for step. This is the check that protects what the user approved. **`T-071`: passed.** With the old values in the new config file, a 20-second recorded drive sampled every 120 frames matched the previous build to all nine decimals printed, and the summed components over all 1200 frames matched exactly. **`T-072`: passed the same way** — with `CamRollMax`, `ShakeRotation` and `ShakePosition` at zero, the same 20-second drive matched the build before them on camera position, look point and FOV to every digit printed, and the summed components over all 1200 frames matched exactly. **And with the style ON**, `rig.position`, `rig.lookPoint` and the FOV sum are *still* identical to the baseline: only the rendered CFrame differs, which is the proof that neither effect can move where the camera sits |
| What the FOV really does | FOV sampled over a 60-second drive against speed: what it reaches at 40, 80 and 110 studs/s, and how far behind its own target it runs. **Do this before changing the number. `T-071`: done** — see "What the FOV was really doing", and the answer changed the plan |
| The roll stays small | Peak roll over a full-lock drift, and the slip it took to get there. Against the predecessor's 45° at 20° of slip, which is the thing being avoided. **`T-072`: passed.** The camera reaches its **4.00°** stop and the horizon tilts **3.92°**, and it takes **45°** of slip to get there — at 20°, where the predecessor was at full tilt, this leans **1.78°**. The worst single frame of roll on a hard 20-second drive is **0.147°** at 60 FPS, a twenty-fifth of the lean: it is a lean and not a flick. `CamRollMax = 0` measures **0.000000000°** at 90° of slip. **`T-086`: `maxRollDeg` now measures the roll and nothing else** — at `CamRollMax = 0` it is **exactly 0**, where it used to read about -0.085° of shake mistaken for roll; `maxRenderedRollDeg` keeps the horizon figure (4.062° against the roll's 4.000° at 60° of slip at top speed, below `ShakeSpeedStart` 3.941° against 4.000°, the difference there being the camera's pitch, not shake) |
| The lean | Where the camera settles behind a steady drift, at the old blend and the new one. It compounds, so the relationship is not linear and the number alone does not tell you. **`T-071`: done**, at 0.05, 0.08, 0.12, 0.18, 0.25 and 0.4, at 30°, 60° and 90° of slip, settled and one second in |
| The shake is speed-scaled | Kick size at a standstill, at half speed and at top speed. **`T-072`: passed.** **0.0000° / 0.086° / 0.172°**, exactly linear, and the picture moves 0.00 / 2.04 / 3.27 px in its worst frame — see "What the shake really is" for the whole ladder in screen pixels |
| **Frame rate does not change the camera** | The recorded drive at 30, 60 and 120 FPS puts the camera in the same place. This already held and must keep holding — it is why the targets are stepped. **`T-071`: still holds** with the new numbers. A 20-second drive ends within **0.0011 studs** across 30 → 120 FPS, and a sustained 60° drift settles **7.1412 / 7.1413 / 7.1412 studs** above the car at 30 / 60 / 120 — a spread of 0.0001, against the 16.2-vs-10.1 this rule exists to prevent. **`T-072`: still holds with the roll and the shake on.** Ten seconds into the recorded drive the camera sits **48.0810 / 48.0805 / 48.0818 studs** from the car at 30 / 60 / 120 (a spread of 0.0013) at **16.93° / 16.93° / 16.90°** of elevation, and the roll reads **2.583° / 2.574° / 2.581°**. The shake's kicks are chosen on their own clock, so all three frame rates get the same ones at the same moments |
| The pan still cannot disturb it | `T-036`'s existing checks, unchanged. **`T-071`: passed.** The same drive with and without a hand on it leaves `target`, `lookTarget`, `restTarget` and `velTarget` **0.000000000 studs apart**; the pan preserves the radius to 8e-5 studs, comes home to 0.0000° every time, and the elevation guard still holds. **`T-072`: passed, unchanged.** A 20-second drive with a hand on it leaves `target`, `lookTarget`, `restTarget` and `velTarget` **0.000000000 studs** from the same drive without — and the roll **0.000000000°** apart; the radius is preserved to **0.00008011 studs**, bit for bit what `T-071` measured, and every pan figure is identical with the style on and off |
| It does not cost frames | Frame time over a 60-second drive, before and after. **`T-072`: passed.** Sixty seconds of frames through `_advance` costs **0.0011–0.0017 ms a frame** without the style and **0.0016–0.0023 ms** with it: the roll and the shake together are about **half a microsecond a frame**, three thousandths of one per cent of a 60 FPS budget |
| **`JitterTests` still passes** | It measures judder — movement the player should *not* see — as a second difference against a 0.1° limit, and the shake is deliberate movement at 0.37°. **`T-072` turns the shake off for the length of that measurement and nothing else**, which is a six-line change in `JitterTests` with the reason in it. The roll is left ON, and measures nothing: the shimmer figure is **0.0949° either way**, the same number it was before this task. **`T-291`: passes at 0.0981°** against 0.0943° without the aim — close to the limit: a car off the look axis moves a few per cent more per degree of camera wobble. A guard read off the live frame failed at 0.47° |

## Open questions

- **How close is closer?** `T-071` shipped 46.0 studs at 22° and measured four alternatives
  beside it ("How close is closer"). **The user has the last word**; it is one line in
  `Config/Camera.luau`.
- **Is 10° of in-play FOV swing "just slightly"?** It is double what the camera had, with
  the top end unchanged. If it reads as too much, `CamFovPerSpeed` is the dial and
  `CamFovBase` moves with it to keep the top where it is.
- **Does the roll go the right way round?** It banks *into* the corner, like a motorcycle. The
  other convention is `CamRollMax = -4`, one character. The user is the only one who can say, and
  they said of the predecessor that they were not sure it was the right direction.
- **Is 4° the right touch?** It is a ninth of what was rejected and it moves the edge of the screen
  by 67 pixels. `5` is one line away, and so is `0`.
- **Does the drift pull-back come back?** Same history as the roll.
- **Does the speed vignette get built?** It is cheap, it reads well on a phone, and it is the one
  item here that is not a camera at all.
- **Whether any of it becomes a setting.** `SETTINGS.md`, the UI phase.
