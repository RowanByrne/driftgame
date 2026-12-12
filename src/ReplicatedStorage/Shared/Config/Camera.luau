--!nonstrict
-- Every number the drift camera is made of, and none of them in the logic
-- (docs/game/features/drift-camera.md "Rules and numbers").
--
-- MOVED OUT OF `Config/Drift.luau` BY T-071, name for name. They sat among the
-- model's numbers for historical reasons and have nothing to do with how the car drives:
-- the camera reads the model's state and writes nothing anywhere. `Config.Drift` keeps the
-- simulation, this keeps the look, and `CamOffset` is still `CamOffset`.
--
-- THE PREFIX IS KEPT ON PURPOSE. `Config.Camera.CamOffset` reads oddly against
-- `Config.Camera.Offset`, and that is the point: every reader, every test, every line of
-- `CarCameraController` and every sentence of the spec says `CamOffset`, so renaming
-- seventeen keys to save three letters would be a change nothing asked for in a file whose
-- whole job was to move house quietly.
--
-- A PLAIN TABLE, with no write guard, unlike `Config.Drift`: there is no car/model split
-- to protect here, and a Studio session sweeps these numbers (`CarCameraController
-- :DebugProbe` overrides `CamVelocityBlend` for the length of one run).
--
-- T-071 THEN CHANGED THREE OF THEM, and only three -- `CamOffset`, `CamVelocityBlend` and
-- the FOV's `CamFovBase` / `CamFovPerSpeed` / `CamFovRate`. Each one carries the
-- measurement that chose it, including the one that says the brief's premise was wrong.
-- The move itself was proved free first: with the old values in this file, a recorded
-- drive put the camera and its look point in exactly the same place, step for step, as
-- the build before the file existed.
--
-- T-072 THEN ADDED SIX, and only six: `CamRollMax` / `CamRollAtAngle` / `CamRollRate` and
-- `ShakePeriod` / `ShakeRotation` / `ShakePosition` / `ShakeRestoreRate`. Both effects are
-- applied to the RENDERED camera, downstream of the stepped targets, exactly as the pan
-- is, so neither joins the feedback loop that makes this camera frame-rate independent.
-- EVERY ONE OF THEM IS ZEROABLE AND ZERO IS TODAY: with `CamRollMax = 0` and
-- `ShakeRotation` / `ShakePosition` at zero, the same recorded drive matched the build
-- before them to every digit printed, step for step. That is the test that lets the roll
-- ship at all. Still no zoom and no position smoothing.
--
-- CORRECTED 2026-11-03: the decompile holds two cameras and the spec described the
-- predecessor, which nothing in the reference runs. The game's camera has NO ZOOM and NO
-- POSITION SMOOTHING -- it is placed at its target each frame and looks at the car.
-- `CamDriftDistance`, `CamZoomAtAngle`, `CamZoomRate`, `CamSmoothTime`, `CamLookRate` and
-- `CamFovTop` were that predecessor's and are gone; if one turns up in this table again,
-- something has drifted back to the wrong camera.
--
-- THE ROLL IS BACK, DELIBERATELY (T-072), and it is the one exception to the paragraph
-- above. It was taken out because the PREDECESSOR'S numbers were violent -- 45 degrees of
-- it, saturating at 20 degrees of slip, chased at rate 20 -- and the user drove that and
-- said it "spins/rotates wayyyyy to far". The shape was never the problem. What is here is
-- the same formula at about a ninth of the gain, measured (`CamRollMax` below), and
-- `CamRollMax = 0` gives the level horizon back exactly. `CamZoom*` and `CamSmoothTime`
-- stay gone.
--
-- T-152 ADDED A PLAYER ZOOM ON THE MOUSE WHEEL (`PlayerZoom*`), which is not the drift zoom
-- above: it never moves on its own, it is applied to the rendered camera like the pan, and
-- at its default of 1 the camera is exactly the approved one.
--
-- Offsets are in the CAR's own axes, Roblox sense: +x right, +y up, +z BEHIND the car (the
-- spec quotes the reference's Unity figures, where behind is -z). Angles are DEGREES
-- wherever a name says Angle, Pitch or Elevation, because degrees are what the tuning
-- conversation uses. Every number says where it came from, as the model's do: EXACT
-- (written in the reference's own logic), FALLBACK (what its code declares when no editor
-- asset overrides it) or OURS.

local Camera = {
	CamOffset = Vector3.new(0, 20.18, 41.37), -- studs. OURS (T-291): THE SAME 46.0-STUD
	-- RADIUS, raised from 22 to 26 degrees, so the eye is
	-- 3 studs higher and sees further over a crest. On the
	-- endless road's 8-degree climb, 140 studs short of its
	-- top, the road stayed in sight to 176 studs ahead of
	-- the car at 22 and 188 at 26 (30 degrees gave 216).
	-- The radius is what GroundTiles and the vista tests
	-- read, and it is unchanged. Was (0, 17.2, 42.7):
	-- T-071's (below), driven and measured.
	-- A 46.0-STUD RADIUS AT 22 DEGREES, against the
	-- 55.5 at 14.9 this shipped with -- the reference's
	-- own fallback, (0, 4, -15 m). Its LENGTH is the
	-- radius the camera keeps from the car and its
	-- direction is the resting direction.
	-- NINE AND A HALF STUDS CLOSER: the car subtends
	-- 16.5 deg rather than 13.8, about a fifth bigger on
	-- screen. THE SEVEN EXTRA DEGREES OF ELEVATION ARE
	-- NOT A STYLE CHOICE, they pay for the raised
	-- `CamVelocityBlend` below: the lean drops the camera
	-- as it swings wide, and at the old flat 14.9 deg the
	-- new blend left it 5.9 studs above the car in a
	-- 60-degree drift against today's 8.5, which is
	-- roof height. At 22 it settles at 7.2 and a drift
	-- frames about as it does now.
	-- THE RADIUS IS THE ONE NUMBER HERE THAT IS A
	-- JUDGEMENT, not a measurement. Measured
	-- alternatives, same blend: (0, 14.3, 43.7) is the
	-- same flat angle as today, 9.5 studs closer and
	-- 5.9 up in a drift; (0, 20.2, 41.3) is steeper
	-- still and holds 8.4 up; the reference's other
	-- default, (0, 28.6, 35.7), is 45.7 at 38.7 deg and
	-- reads like a drone shot
	CamLookAt = Vector3.new(0, 0, -10.7), -- studs. EXACT. What it looks at, AHEAD of the
	-- car. Only its HEIGHT is eased (`CamHeightRate`)
	CamVelocityBlend = 0.12, -- OURS (T-071). The reference's is 0.05. How much of the lean
	-- toward where the car is actually going is taken each step.
	-- IT COMPOUNDS -- the leaned target is what the next step's
	-- resting direction is measured from, so this fraction is
	-- applied again every step and the number is nothing like the
	-- answer. Where the camera ACTUALLY SETTLES, measured, behind a
	-- car held at 60 degrees of slip: 0.05 puts it 46 deg round,
	-- 77% of the way to the travel; 0.12 puts it 56 deg, 93%.
	-- SO THE SETTLED ANGLE WAS NEVER THE PROBLEM. What this number
	-- really buys is HOW LONG IT TAKES, and most drifts are a
	-- second, not twenty. One second into a 60-degree drift: 0.05
	-- has come 36% round, 0.12 has come 52%. At 30 degrees of
	-- slip, where the quadratic ease keeps the camera calm, 16%
	-- against 28%. Past about 0.25 the camera is behind the travel
	-- before the slide has finished opening, which is the side-on
	-- shot this was small to avoid. The camera also DROPS as it
	-- leans, which is why `CamOffset` above went up seven degrees
	-- when this went up
	CamSwingRate = 1, -- per second. FALLBACK. How fast the behind-the-travel point follows
	CamAngleRate = 1, -- per second. FALLBACK. How fast the resting DIRECTION follows the
	-- car round -- the camera swings around the car at a fixed radius
	-- rather than being dragged behind it. THE MAIN FEEL DIAL: low is
	-- a camera that lags and lets the car rotate in front of it, high
	-- is one glued behind the nose
	CamHeightRate = 1, -- per second. FALLBACK. How fast the look-at height follows
	CamLookLagMax = 2, -- studs. OURS (T-294). The most the look height may trail the car,
	-- soft-capped (tanh). Without it a falling car left the look point tens of
	-- studs above it and the view tipped up and up through a jump. 0 is the
	-- old uncapped trail
	-- THE FOV, and the one place T-071 found the obvious reading of the brief to be wrong.
	-- Measured before anything was changed, over a 60-second drive from a standstill with
	-- the shipped 60 / 0.14 / 0.5: the FOV swings 22.0 degrees, 60.0 to 82.1, and it is
	-- NOT behind its own target -- worst lag 3.6 deg, because the car takes 16 seconds to
	-- reach speed and the FOV's own time constant was 2. So `CamFovRate` was never too
	-- slow to arrive. The trouble is that ALL 22 DEGREES ARE SPENT IN THAT FIRST 16
	-- SECONDS. Once up to speed the car lives between 115 and 159 studs/s, and across the
	-- rest of the drive the FOV only ever moved inside a 5.4-degree band (76.6 to 82.1,
	-- median 80.1) -- wide the whole time, and never visibly changing. "Pick up some FOV
	-- while the speed increases" was asking for something that measurably was not
	-- happening WHERE IT WOULD BE SEEN, while 22 degrees happened once, slowly, at the
	-- start of a run.
	-- So the fix is the SHAPE, not the size: a lower base and a steeper slope put the
	-- swing inside the speeds that are actually driven, and a faster rate lets the dips a
	-- drift takes out of the speed show at all. Measured on the same drive, these three:
	-- 52.0 to 80.9 over the whole run, and 70.7 to 80.9 -- a 10.2-degree band -- once up
	-- to speed, which is nearly double. THE TOP IS UNCHANGED (80.9 against 82.1), so
	-- nothing gets wider than it already was; what moved is the bottom.
	CamFovBase = 52, -- deg at a standstill. OURS (T-071); the FALLBACK is 60
	CamFovPerSpeed = 0.18, -- deg per stud/s. OURS (T-071); the FALLBACK is 0.14 (0.5 per
	-- m/s). 52 + 0.18 x 179 is 84 deg at top speed, against 85
	CamFovRate = 2, -- per second. OURS (T-071); the FALLBACK is 0.5. A 500 ms time
	-- constant rather than two seconds. At 0.5 the FOV ran up to 3.6 deg
	-- behind its target and smoothed away exactly the speed the car loses
	-- in a drift, which is the only FOV movement there is at racing speed.
	-- Worst lag at 2 is 2.0 deg. Higher is not better: a wall hit drops the
	-- speed instantly, and this is what decides whether that reads as a
	-- shove or as a snap
	-- THE ROLL (T-072), and the one number in this file with a history. The camera banks
	-- with the slide: `CamRollMax` degrees of it, reached at `CamRollAtAngle` degrees of
	-- slip, eased at `CamRollRate`. THE PREDECESSOR'S WERE 45, 20 AND 20 -- the horizon at
	-- 45 degrees while the car was barely sideways -- and the user drove that and said it
	-- "spins/rotates wayyyyy to far". These are about a NINTH of that gain: a ninth of the
	-- angle, over more than twice the slip, chased at a third of the rate.
	-- WHICH WAY IT GOES: the camera banks INTO the corner, as a motorcycle does. A
	-- positive slip is the car travelling out to its LEFT, which is a RIGHT-hand drift
	-- (the nose is turned into the corner and the tail is out to the left), and the camera
	-- rolls right with it. NEGATE `CamRollMax` to go the other way -- the user said of the
	-- predecessor that they were "not even sure if it's the right direction", and this is
	-- where that is settled, with one minus sign
	CamRollMax = 4, -- deg, at `CamRollAtAngle` of slip. OURS (T-072). The predecessor's
	-- was 45. Measured over a full-lock drift the camera reaches its
	-- 4.00 deg stop and the HORIZON tilts 3.92 -- a little less, because
	-- the camera is pitched down and some of a roll about the look axis
	-- goes into the pitch rather than into the horizon. Four degrees
	-- moves the edge of a 1080-line screen by 67 pixels, so it is
	-- nothing like invisible; five is one line away if it wants more
	CamRollAtAngle = 45, -- deg of slip at which the roll saturates. OURS (T-072). The
	-- predecessor's was 20, which is why it was at full tilt before the
	-- car looked sideways at all. Measured, held: 10 deg of slip leans
	-- 0.89, 20 leans 1.78 (where the predecessor was at 45), 30 -- an
	-- ordinary drift -- leans 2.67, and 45 and anything past it is at
	-- the stop
	CamRollRate = 6, -- per second. OURS (T-072); a 167 ms time constant. The
	-- predecessor's was 20, which is most of why it read as a flick rather
	-- than a lean. Measured over a hard 20-second drive, the worst single
	-- frame of roll is 0.147 deg at 60 FPS (0.293 at 30, 0.073 at 120 --
	-- the same angular speed, which is what the exponential ease is for).
	-- A twenty-fifth of the whole lean in a frame: it arrives, and it is
	-- never caught moving
	-- THE SPEED SHAKE (T-072), the reference's own (`CameraShake.cs`). A new random kick
	-- is chosen every `ShakePeriod`, sized from speed as a share of the CAR's top speed
	-- (`Config.Drift.TopSpeed`, so a faster car does not shake harder for the same speed)
	-- -- a DEAD ZONE AND THEN A RAMP since T-082, not a straight line: see
	-- `ShakeSpeedStart` below for where it starts and how to move it. The camera eases
	-- back toward zero between kicks at `ShakeRestoreRate`. The
	-- result is a camera that gets BUSY at speed rather than violent -- the biggest "this
	-- feels fast" lever there is after the FOV.
	-- IT IS APPLIED TO THE RENDERED CAMERA ONLY and never written where a target can read
	-- it, so it cannot move where the camera sits; and the kicks are chosen on their own
	-- clock from a seeded sequence, so 30, 60 and 120 FPS get the SAME kicks at the SAME
	-- moments and decay by the same exact exponential between them.
	ShakeSpeedStart = 0.75, -- share of the car's top speed below which there is NO shake at
	-- all. OURS (T-082). WHY IT EXISTS: the shake used to be plain
	-- `speed / TopSpeed`, so it was already visible pulling out of a
	-- standstill -- a quarter of top speed, 45 studs/s, moved the
	-- picture 1.2 px in its worst frame -- and the user said it
	-- arrives too early. It is meant to say "this is flat out", not
	-- "the car is moving". IN REAL TERMS, at a 179 stud/s top speed,
	-- 0.75 is 134 studs/s: below that the camera is dead still, and
	-- over the last quarter of the speed range the kick ramps from
	-- nothing to its full size. THE SIZE AT TOP SPEED IS UNCHANGED by
	-- this number -- `ShakeRotation` and `ShakePosition` still say
	-- how big the shake gets, this only says where it starts.
	-- THIS IS THE ONE NUMBER TO MOVE if the shake should come in
	-- earlier or later: lower starts it sooner and spreads it over
	-- more of the range (0.5 starts it at 90 studs/s), higher makes
	-- it a top-end flourish (0.9 is 161 studs/s and the ramp is
	-- steep). 0 REPRODUCES THE OLD LINEAR BEHAVIOUR EXACTLY,
	-- measured, which is the test that says the remap is only a
	-- remap; 1 or more means shake only at the very top speed
	ShakePeriod = 0.05, -- s. EXACT (`_shakePeriod`). Twenty kicks a second
	ShakeRotation = Vector3.new(0.15, 0.15, 0.1), -- DEGREES of pitch, yaw and roll at top
	-- speed. OURS (T-072). The rotation is what is
	-- actually seen, and THE ONLY HONEST UNIT FOR IT
	-- IS SCREEN PIXELS: at top speed the FOV is 84
	-- deg, so a 1080-line screen is 12.8 px to the
	-- degree, and this makes the picture move
	-- 3.3 px in the worst frame and 0.65 px in the
	-- average one. For scale, the car itself is
	-- about 210 px tall there, so the buzz is one
	-- and a half per cent of the car. THE
	-- CONSTRAINT IS THAT THE CAR STAYS EASY TO LOOK
	-- AT while the player is placing a drift, and
	-- what was measured against this is the whole
	-- ladder: 0.10 is 2.2 px worst and 0.44 mean,
	-- which is under what is felt; 0.20 is 4.5 and
	-- 0.88; 0.30 is 6.7 and 1.3, which is a shimmer
	-- rather than a buzz.
	-- WHERE IT IS SPENT changed in T-082: the kick
	-- used to be linear in speed (0.043 deg at a
	-- quarter of top speed, 0.086 at half, 0.129 at
	-- three quarters, 0.172 at the top) and is now
	-- exactly nothing below `ShakeSpeedStart` and
	-- linear from there to the same 0.172 at the top.
	-- At 0.75: nothing at all up to 134 studs/s, then
	-- 0.069 deg at 85% of top speed and the full
	-- 0.172 at the top
	ShakePosition = Vector3.new(0.07, 0.07, 0), -- STUDS, in the camera's own axes, at top
	-- speed. OURS (T-072). At a 46-stud radius
	-- 0.07 studs is 0.09 deg of arc, about a pixel,
	-- and it is there for texture under the rotation
	-- rather than for its own sake. THE Z IS ZERO ON
	-- PURPOSE: a tenth of a stud along the look axis
	-- is a 0.2 per cent change of scale and nothing
	-- else, so it costs a multiply and buys nothing
	ShakeRestoreRate = 14, -- per second. OURS (T-072); the reference's own is 1, applied
	-- to a kick it ADDS every frame rather than sets, which makes
	-- its shake depend on the frame rate. A kick here decays to
	-- half of itself in the 50 ms before the next one, so the
	-- camera is always moving and never sits still at a corner.
	-- Measured at the same magnitude, 8 is a sway (4.0 px worst,
	-- 0.69 mean) and 24 is a fizz (2.5 and 0.59)
	-- The pan (T-036): hold right and look around. An ORBIT OFFSET on the placed camera,
	-- about the car, at the same radius -- applied downstream of the targets, so the
	-- feedback that makes this camera frame-rate independent never sees it.
	CamPanSensitivity = 0.005, -- rad per pixel of mouse travel: 0.286 deg/px, so a
	-- 400-pixel drag is 114.6 deg. OURS, and about what Roblox's
	-- own camera does
	CamPanRate = 9, -- per second. OURS. How fast the view follows the hand: a 111 ms time
	-- constant. THE "SLIGHTLY SMOOTHENED" DIAL -- lower is more cinematic,
	-- and past about 5 it starts reading as lag rather than as weight
	CamPanReturnDelay = 0.5, -- s. OURS. How long after letting go before the view starts
	-- coming home. Without it a release snaps and feels cheap; much
	-- past a second and the player is driving again before it lets go
	CamPanReturnRate = 2, -- per second. OURS. How fast it comes home once it starts: a
	-- 500 ms time constant, about 2.1 s from a big pan to centred
	CamPanPitchMin = -12, -- deg. OURS. How far the player may drag the view DOWN, as an
	-- offset from where the camera already sits
	CamPanPitchMax = 60, -- deg. OURS. And UP
	CamPanElevationMin = 1, -- deg. OURS. The hard guard, on the RESULT rather than the
	-- offset: the camera may never sit below this above the car,
	-- or it is under the road
	CamPanElevationMax = 80, -- deg. OURS. Nor past this, or it is straight down the roof
	-- THE PLAYER'S ZOOM (T-152): the mouse wheel moves the camera nearer or farther along
	-- its current offset from the car, distance and height together, so the framing keeps
	-- its shape. NOT THE PREDECESSOR'S DRIFT ZOOM (see the header): nothing automatic, only
	-- the player's hand, and like the pan it is applied to the RENDERED camera, downstream
	-- of the stepped targets, so it can never join the feedback loop. A multiplier on the
	-- distance: 1 IS EXACTLY TODAY'S CAMERA, and someone who never scrolls never leaves it.
	-- The prefix is `PlayerZoom`, never `CamZoom`, so the predecessor's names stay gone.
	PlayerZoomMin = 0.4, -- 18.4 studs from the car at rest with the wheel fully forward (T-321).
	PlayerZoomDollyStart = 0.6, -- Closer than this, move the camera while preserving this chase angle.
	PlayerZoomLift = 0.2, -- Lift the close eye over the roof while retaining the chase radius.
	PlayerZoomFovBlend = 0.35, -- Share of the remaining speed-FOV range used by the close lens.
	PlayerZoomMax = 1.8, -- x at its farthest. OURS (T-152). 82.8 studs, 36 up (T-291; 31 at 22): the car is
	-- small but the road around it reads
	PlayerZoomStep = 1.12, -- x per wheel notch, multiplied (so in and out are the same size
	-- of step at any distance). OURS (T-152).
	PlayerZoomRate = 10, -- per second. OURS (T-152). How fast the camera eases to the zoom a
	-- notch asked for: a 100 ms time constant, about 0.3 s to arrive. A
	-- notch never jumps the camera; a burst of notches eases to the sum
	-- THE HILL PITCH (T-156): "here i'm going up a steep hill, but the camera keeps it's
	-- pitch the same as if it's flat. can u have it adjust slightly to pitch up according to
	-- the strength of hte hill". The rendered view -- camera and look point together -- is
	-- tipped about the car by a share of the road's grade along the view, read off the car's
	-- smoothed ground normal. Like the pan, the zoom and the roll it is applied downstream of
	-- the stepped targets, so it never joins the feedback loop. `HillLookFollow` is the one
	-- part inside the targets (see it). `HillPitchUp`, `HillPitchDown` AND `HillLookFollow`
	-- AT 0 IS EXACTLY THE CAMERA BEFORE IT, and so is flat ground at any setting.
	HillPitchUp = 0.5, -- share of the CLIMB's grade the view pitches up by. OURS (T-156).
	-- The endless road's grades top out at 8 deg (`Config.Spline.MaxGrade`),
	-- so this is 4 deg at the steepest: "slightly"
	HillPitchDown = 0.3, -- share of a DESCENT's grade the view pitches down by. OURS (T-156).
	-- Weaker than the climb's: looking down a hill already shows the
	-- road, and more would put the camera on the tarmac. 2.4 deg at 8
	HillPitchMax = 10, -- deg. OURS (T-156). A lid on the tip, for a ramp far steeper than any
	-- road: at 0.5 it bites only past 20 deg of grade
	HillLookFollow = 1, -- share of the road's climb the look point's eased HEIGHT is carried
	-- with. OURS (T-156). THE OTHER HALF OF THE FIX, found by measuring:
	-- the look height eases at `CamHeightRate` (1/s), so on a steady
	-- climb it sits `climb rate / 1` studs below the car -- 8 studs at
	-- 90 studs/s up 5 deg -- and the view pitched DOWN on a climb, not
	-- level. 1 removes that lag on a steady grade and leaves bumps and
	-- jumps eased as before (it follows the road's normal, not the car's
	-- vertical speed). 0 is the lag back. Unlike the tip, this one is in
	-- the stepped targets, because the look point is one
	HillPitchRate = 3, -- per second. OURS (T-156). How fast the tip follows the grade: a 333
	-- ms time constant, on top of the model's own smoothing of the normal,
	-- so a crest rolls the view over rather than flicking it
	-- THE ROAD LIFT (DR-14): "auto adjust camera height to maintain a certain elevation above
	-- the road", for the moment the user picked: going over a hilltop, the road past the top
	-- drops out of sight. The spline road's profile is read from the camera to the road ahead,
	-- and where a top stands in the way the rendered camera is raised straight up until it
	-- looks down the far side, still looking at the same point. Like the hill pitch it is applied
	-- downstream of the stepped targets. `RoadLiftShare` AT 0 IS EXACTLY THE CAMERA BEFORE
	-- IT, and so is any road with no top ahead -- climbs, flat and straight descents -- and no
	-- road at all.
	RoadLiftAhead = 120, -- studs past the car the road is read to. OURS (DR-14)
	RoadLiftSample = 8, -- studs between the heights read along it. OURS (DR-14)
	RoadLiftFree = 1, -- studs of a top in the eye's way ignored, so the road's small
	-- undulations do nothing. OURS (DR-14)
	RoadLiftShare = 1, -- studs the camera rises by per stud a top stands in the eye's way
	-- (above the road under the car, carried back to the eye). OURS (DR-14)
	RoadLiftMax = 14, -- studs. OURS (DR-14). The most the camera is raised by
	RoadLiftRiseRate = 2, -- per second. OURS (DR-14). How fast it climbs: a 500 ms time
	-- constant. Measured against 3, it shows the far side all but as well (93 pixels of the
	-- 60 studs past the top, 40 studs short of it, against 95) and moves the eye at most 0.26
	-- studs a frame rather than 0.38
	RoadLiftFallRate = 1, -- per second. OURS (DR-14). How fast it comes back down: slower
	-- than the climb, so a rolling road settles the camera high rather than bobbing it
	-- THE FRAMING (T-291): "I want the car to sit lower on the screen, closer to the bottom".
	-- The rendered view is aimed UP by this many degrees, so the car sits lower in the frame.
	-- It turns the RENDERED camera only, after the pan, zoom and hill pitch, so nothing the
	-- targets read moves: the lag, the lean and the swing are the approved camera's. 0 IS
	-- THE CAMERA BEFORE IT, bit for bit.
	-- Measured at 120 studs/s with `CamOffset` above: the car's middle sits 0.75 of the way
	-- down the screen and its bottom 0.87, against 0.54 and 0.63 before; in a held 90-degree
	-- drift 0.73 and 0.81. The aim alone does not show more road past a crest -- that is
	-- hidden by the road itself, and only the eye's height helps, which is why `CamOffset`
	-- went up with it -- it shows the same road with the car out of its way.
	-- DEGREES, a fixed angle, so nothing moves the aim but the guard below: the car rides a
	-- little higher as the FOV opens with speed and a little lower below 120 studs/s
	-- (measured below). THE ROLL IS APPLIED BEFORE IT, about the axis through the car, so
	-- the horizon banks about the car rather than swinging it sideways.
	CamAimUp = 16.7, -- deg. OURS (T-291)
	CamAimRate = 4, -- per second. OURS (T-291). How fast the aim follows what the guard
	-- below allows: a 250 ms time constant, so a zoom notch or pulling
	-- away reframes rather than snaps. THE GUARD READS THE CAMERA AT REST
	-- (this offset, `CamLookAt`, the zoom and the FOV), never this frame's
	-- camera: read live, it handed the camera's frame-to-frame wobble to
	-- the picture (JitterTests: 0.47 deg a frame at full lock, limit 0.1)
	CamFrameBottom = 0.95, -- share of the screen's height, from the top. OURS (T-291). The
	-- guard: the aim is capped so the car's lowest point never sits below
	-- this. It bites at low speed (a standstill's 52 deg FOV makes the car
	-- big) and with the wheel zoomed in; at the default zoom at 120
	-- studs/s and up it does not
	CamFrameCarRadius = 9, -- studs. OURS (T-291). How far below its middle the car's
	-- lowest point is, as the guard sees it: a sphere's worth, where the
	-- AE86's real box is closer to 6.7 at the default distance but its
	-- near corner reaches further down the screen close up. Measured,
	-- the worst bottom of the car's box across a standstill, a held
	-- 90-degree drift, an 8-degree dip at top speed and the wheel at
	-- `PlayerZoomMin`: 7 let it reach 0.985 of the screen, 8 reached
	-- 0.961, 9 holds 0.945. At a standstill it sits at 0.73 (bottom
	-- 0.90), and zoomed fully in at a standstill the aim is off and the
	-- car is where the camera alone puts it (bottom 0.945, against 0.903
	-- before T-291). A bigger car wants a bigger number
	CamTargetStep = 1 / 60, -- s. OURS, and NOT `FixedStep`. The camera's targets feed back
	-- into themselves (the swung target is what the next frame's resting
	-- direction is measured from), so where they settle depends on how
	-- often they are stepped: left at frame rate, the camera sat 16.2
	-- studs above a drifting car at 30 FPS and 10.1 at 120. They run on
	-- this fixed step instead, interpolated between, and 60 is the rate
	-- the reference ran at -- so this number reproduces its look, and
	-- changing it changes how the camera sits in a drift at every frame
	-- rate at once. The model's own step is finer and deliberately
	-- separate: the camera does not need 120 and the feedback is why.
	CamMaxTargetSteps = 8, -- safety, as `MaxStepsPerFrame` is for the model: a stalled
	-- frame must not be paid back as a burst of camera steps
}

return Camera
