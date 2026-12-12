--!nonstrict
-- CarCameraController: the drift camera.
--
-- A port of the reference game's camera (docs/game/features/drift-model.md "Camera"),
-- written from a description of how it works.
--
-- CORRECTED 2026-11-03. The decompile holds TWO cameras and the first build was made
-- against the wrong one: the predecessor, with a 45-degree roll and a drift zoom, which
-- nothing in the reference runs. The user drove it -- "it spins/rotates wayyyyy to far" --
-- and that was the roll. The game's camera has NO ROLL, NO ZOOM and NO POSITION
-- SMOOTHING. If any of the three comes back, it is the wrong camera again.
--
-- AMENDED 2026-11-04 (T-072), honestly: ONE OF THE THREE IS BACK, ON PURPOSE. The roll
-- returns at `CamRollMax = 4` degrees saturating at 45 degrees of slip and chased at rate
-- 6 -- against the predecessor's 45 at 20 chased at 20, which is about a ninth of the
-- gain. The sentence above still holds for the other two and for the SIZE of this one: the
-- shape was never what was wrong, the numbers were, and a roll anywhere near the old gain
-- is the wrong camera again. It is zeroable and zero is exactly the level horizon this
-- file shipped with, proved step for step. THE ZOOM AND THE POSITION SMOOTHING STAY OUT.
--
-- What it is, all four parts (and the two the rendered camera gets on top, below):
--
--   1. IT LOOKS AT A POINT JUST AHEAD OF THE CAR (`CamLookAt`), with only that point's
--      HEIGHT eased (`CamHeightRate`), so a crest does not throw the horizon about. It
--      looks AT the car, which is why the horizon is always level.
--   2. IT KEEPS A FIXED RADIUS. The camera is placed at `|CamOffset|` from the car, in a
--      direction that eases toward the resting direction at `CamAngleRate`. The
--      DIRECTION eases, never the position: the camera swings around the car rather than
--      being dragged behind it. That is the dial that decides whether the car rotates in
--      front of the camera or stays pinned to it.
--   3. IT LEANS TOWARD WHERE THE CAR IS GOING as the slip opens, by an ease-in-out of
--      |slip| / 180 deg toward a point behind the car's TRAVEL, and then only
--      `CamVelocityBlend` of that lean is taken. A tenth is not a typo: the leaned target
--      is what the next step's resting direction is measured from, so it compounds, and
--      what it buys is the camera dropping and swinging wide through a drift.
--   4. THE FOV OPENS WITH SPEED: `CamFovBase + CamFovPerSpeed * speed`, eased at
--      `CamFovRate`.
--
-- T-071 moved three of those numbers, and nothing else: the camera is 9.5 studs closer and
-- 7 degrees steeper, the lean takes 0.12 of itself rather than 0.05, and the FOV's swing
-- was reshaped to fall inside the speeds a car is actually driven at. All three are in
-- Config.Camera with the measurements that chose them.
--
-- AND TWO THINGS SIT ON TOP OF ALL FOUR (T-072), the style the user asked for:
--
--   5. A TOUCH OF ROLL. The camera banks into the corner with the slide, by a clamped
--      linear reading of the slip angle eased at `CamRollRate`. See the amendment above:
--      this is the predecessor's formula at a ninth of its gain, and the gain is the
--      whole difference between a lean and the thing that was rejected.
--   6. THE SPEED SHAKE, the reference's own (`CameraShake.cs`): a new random rotation and
--      position kick every `ShakePeriod`, decaying toward zero between kicks at
--      `ShakeRestoreRate`. Its size is read off speed as a share of the car's top speed,
--      but NOT in a straight line any more (T-082): nothing at all below
--      `ShakeSpeedStart` of the top, then the full scale over what is left, so it is a
--      flat-out effect rather than something felt while pulling away. Busy at speed,
--      invisible anywhere below it.
--
-- BOTH ARE APPLIED TO THE RENDERED CAMERA, downstream of the fixed-step targets, exactly
-- as the pan is -- `rig.position` and `rig.lookPoint` never see either of them, so neither
-- can join the feedback loop in part 3. That is why they do not have to be stepped.
--
-- The camera is PLACED at its target each frame and told to look at the look-at point.
-- There is no spring and no look easing: all the easing there is lives inside how the
-- target is worked out. On a run ending the camera lets go (`Release`) and holds its last
-- target.
--
-- Offsets are in the car's own flat axes: +x right, +y up, +z BEHIND. The car's pitch and
-- roll are deliberately NOT in that basis -- the camera follows the heading and the height
-- only.
--
-- THE TARGETS RUN ON A FIXED STEP (`CamTargetStep`), and they have to. Part 3 feeds its
-- own output back in as part 2's input, so where the camera settles depends on how often
-- it is stepped; left at frame rate it sat 16.2 studs above a drifting car at 30 FPS and
-- 10.1 at 120, which is two players getting different games. The rendered camera is
-- interpolated between steps, so a 144 Hz screen still gets its own smooth motion. The FOV
-- has no feedback and is eased once a frame.
--
-- THE PAN (T-036) is the player's own hand on top of all of that, and it is an ORBIT, not
-- a second aim. The right mouse button held and dragged turns a yaw and a pitch offset
-- that the camera's placed position is rotated by ABOUT THE CAR, at the same fixed radius,
-- still looking at the same look-at point. So the car stays centred and followed, the lean
-- and the FOV keep doing exactly what they did, and the player is only moving round the
-- car to see something.
--
-- It is applied to the RENDERED position, after the fixed-step targets are done with, and
-- it is written nowhere the targets can read it. That is the whole reason it cannot
-- disturb the camera: part 3 feeds back into part 2, and the pan is downstream of both.
-- `_advance` with no pan argument -- which is how the tests call it -- is the camera
-- exactly as it was.
--
-- Let go and it comes back: a moment's grace (`CamPanReturnDelay`) so a nudge of the mouse
-- does not snap the view out of the player's hand, and then an ease home. The input itself
-- is eased too, lightly: "smoothened slightly ... a bit cinematic" is the brief, and this
-- camera is already calm, so a heavy filter here reads as lag rather than as cinema.
--
-- THE WHEEL'S ZOOM (T-152) is the player's hand too, and it is NOT the zoom the 2026-11-03
-- note above keeps out: that was the predecessor's automatic drift zoom. This one never moves
-- on its own. Each wheel notch multiplies a target distance (`PlayerZoomStep`), clamped to
-- `PlayerZoomMin`..`PlayerZoomMax`, and the camera eases to it at `PlayerZoomRate`. It scales
-- the RENDERED camera's offset from the car, after the pan, so like the pan it is downstream
-- of every target and the feedback loop never sees it. Zoom 1 is the default and skips it
-- entirely. It lives on the rig and `_seed` keeps it, so it lasts the session. While driving
-- the wheel is sunk above Roblox's own camera, which would otherwise zoom the avatar's view.
--
-- THE HILL PITCH (T-156) tips the rendered view about the car by a share of the road's grade
-- (`HillPitchUp` climbing, `HillPitchDown` descending), eased at `HillPitchRate`, so a climb
-- does not hide the road ahead. It reads the car's ground normal, never the camera's motion;
-- it runs before the pan and zoom and nothing upstream reads it. Its other half,
-- `HillLookFollow`, IS in the targets: it carries part 1's eased look height up a steady
-- climb with the road, because that easing alone left the look point 8 studs under a
-- climbing car and the view pitched DOWN on hills. On flat ground, or with the shares at
-- zero, neither runs: the camera above, bit for bit. "Offsets ignore the car's pitch"
-- below still holds for the offsets themselves.
--
-- THE ROAD LIFT (DR-14) lets the eye see over a hilltop. It reads the spline road's own
-- profile from the camera to `RoadLiftAhead` studs past the car, and where a top stands in
-- the way of the road beyond it, the rendered camera is raised straight up by as much as it
-- takes to see over (`RoadLiftShare` of it, capped), still looking at the same look-at point,
-- eased up at `RoadLiftRiseRate` and down slower at `RoadLiftFallRate`. A climb, the flat
-- and a straight descent have no top in the way, so the lift is exactly zero there: the
-- camera above, bit for bit. It runs after the hill pitch and before the pan and zoom, and
-- nothing upstream reads it.
--
-- Every number is in Config.Camera; none is in here (T-071: they moved out of
-- Config.Drift, name for name, because the camera is a look and not the model).

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local CarModel = require(ReplicatedStorage.Shared.CarModel)
local Config = require(ReplicatedStorage.Shared.Config)

local DriftFolder = script.Parent.Parent:WaitForChild("Drift")
local DriftModel = require(DriftFolder.Model)
-- The car is drawn at the frame's own moment rather than at the last completed step, and
-- the camera asks Render for that same carried-forward pose so the two never disagree
-- about where the car is (T-025).
local Render = require(DriftFolder.Render)

local DriftController = require(script.Parent.DriftController)

-- EVERY NUMBER THE CAMERA USES IS IN HERE, and it is a different file from the model's
-- (T-071): the camera reads `Drift/Model`'s state and writes nothing, so its numbers are a
-- look rather than a simulation. The keys kept their `Cam` prefix when they moved, so
-- `Cam.CamOffset` reads oddly and every other line about this camera still says the thing
-- it always said. `Config.Drift` is still reached for the CAR's own numbers -- `TopSpeed`
-- and `RideHeight`, in the probes at the bottom -- and for nothing else.
local Cam = Config.Camera

local CarCameraController = {}

CarCameraController.Priority = 5 -- after DriftController, so a state exists to follow

local STEP_NAME = "DriftCamera"
local ZOOM_ACTION = "DriftCameraZoom"
local EPS = 1e-4

-- The shake's random sequence is seeded (T-072), so the same drive shakes the same way
-- twice and a measurement means something. See `newRig`.
local SHAKE_SEED = 20261104

-- The pan's numbers are Config's, like everything else here: `CamPanSensitivity`,
-- `CamPanRate`, `CamPanReturnDelay`, `CamPanReturnRate`, and the four limits. The four
-- angles are DEGREES in Config, because degrees are what the tuning conversation uses, and
-- are converted here once rather than on every frame.
local PanPitchMin = math.rad(Cam.CamPanPitchMin)
local PanPitchMax = math.rad(Cam.CamPanPitchMax)
local PanElevationMin = math.rad(Cam.CamPanElevationMin)
local PanElevationMax = math.rad(Cam.CamPanElevationMax)

-- What the camera needs of the car, and nothing else. Built from the model's state, or
-- made up by DebugProbe, which is how the curves below are measured without a car.
export type View = {
	position: Vector3,
	yaw: number, -- radians, Roblox sense
	velocity: Vector3, -- world studs/s
	slip: number, -- radians, signed: + means the car is travelling out to its LEFT
	speed: number, -- horizontal, studs/s
	up: Vector3?, -- the car's smoothed ground normal (`state.up`), for the hill pitch (T-156).
	-- nil is flat ground, which is what every made-up car in the probes and tests is
	road: any?, -- the spline road the car is on (`Road/Spline`), for the road lift (DR-14). nil
	-- is no road to read -- the garage, the playground, every made-up car -- and no lift
	along: number?, -- where the car is along that road, in studs
}

-- ---------------------------------------------------------------- the maths

-- Frame-rate independent form of the reference's `Lerp(a, b, dt * rate)`.
local function ease(dt: number, rate: number): number
	return 1 - math.exp(-dt * math.max(rate, 0))
end

-- Quadratic ease-in-out on 0..1: flat at both ends, steepest in the middle. This is what
-- makes a small slide barely move the camera and a big one move it properly.
local function easeInOut(t: number): number
	t = math.clamp(t, 0, 1)
	if t < 0.5 then
		return 2 * t * t
	end
	return -1 + (4 - 2 * t) * t
end

-- A point in the car's own flat axes: +x right, +y up, +z behind.
local function carPoint(view: View, offset: Vector3): Vector3
	local fwd, right = DriftModel.axes(view.yaw)
	return view.position + right * offset.X + Vector3.yAxis * offset.Y - fwd * offset.Z
end

local function safeUnit(v: Vector3, fallback: Vector3): Vector3
	return if v.Magnitude > EPS then v.Unit else fallback
end

-- The short way round between two angles.
local function lerpAngle(a: number, b: number, t: number): number
	local d = (b - a + math.pi) % (2 * math.pi) - math.pi
	return a + d * t
end

-- Where the car was a fraction of the way through this frame. A frame that owes the
-- accumulator two steps must not hand both of them the same car pose: that samples the car
-- at frame rate inside a fixed-step loop, and it is how the camera ends up depending on
-- frame rate even once its geometry does not.
local function lerpView(a: View, b: View, t: number): View
	return {
		position = a.position:Lerp(b.position, t),
		yaw = lerpAngle(a.yaw, b.yaw, t),
		velocity = a.velocity:Lerp(b.velocity, t),
		slip = lerpAngle(a.slip, b.slip, t),
		speed = a.speed + (b.speed - a.speed) * t,
		up = if a.up and b.up then a.up:Lerp(b.up, t) else b.up,
		road = b.road,
		along = if a.along and b.along and a.road == b.road then a.along + (b.along - a.along) * t else b.along,
	}
end

-- ---------------------------------------------------------------- the rig
--
-- Everything the camera remembers between frames, in one table, so DebugProbe can run a
-- second one against a made-up car without touching the live view.

-- Public so a test can settle a camera of its own against a made-up car without touching
-- the live one (ServerScriptService/Tests/JitterTests, DebugProbe).
function CarCameraController.newRig(view: View?)
	local rig = {
		ready = false,
		position = Vector3.zero,
		lookPoint = Vector3.zero, -- where it is actually looking this frame
		lookTarget = Vector3.zero,
		velTarget = Vector3.zero,
		restTarget = Vector3.zero, -- behind the nose: what the lean is measured from
		target = Vector3.zero, -- after the lean
		lastTarget = Vector3.zero,
		lastCarPos = Vector3.zero,
		fov = Cam.CamFovBase,
		released = false,
		-- The fixed-step accumulator, and the step before the current one, so a frame that
		-- lands between two steps is rendered between them rather than on whichever step
		-- happened last.
		accumulator = 0,
		prevTarget = Vector3.zero,
		prevLookTarget = Vector3.zero,
		steps = 0,
		lastView = nil, -- the car as the previous frame saw it, for the sub-step lerp
		-- The pan: where the player's hand has put the view (`panTarget*`) and where the
		-- view has eased to (`pan*`). Both are offsets, both are zero when nobody is
		-- panning, and NOTHING above this line ever reads them.
		panYaw = 0,
		panPitch = 0,
		panTargetYaw = 0,
		panTargetPitch = 0,
		panHeld = false,
		panIdle = 0, -- seconds since the button came up, for the grace
		-- The style (T-072), and the same rule as the pan: all of it is applied to the
		-- RENDERED camera and NOTHING ABOVE THIS LINE EVER READS IT.
		roll = 0, -- radians, signed, what the horizon is actually leaning by
		shakeRot = Vector3.zero, -- radians of pitch, yaw and roll, in the camera's axes
		shakePos = Vector3.zero, -- studs, in the camera's axes
		shakeTimer = 0, -- toward the next kick
		-- SEEDED, so a probe measures the same shake twice and 30, 60 and 120 FPS get the
		-- same kicks. Nobody can tell a fixed seed from a random one at twenty kicks a
		-- second, and a test can.
		shakeRng = Random.new(SHAKE_SEED),
		-- The player's zoom (T-152), a multiplier on the distance: what the wheel asked for
		-- (`zoomTarget`) and where the camera has eased to (`zoom`). The same rule as the pan
		-- and the style: applied to the RENDERED camera and NOTHING ABOVE THIS LINE READS IT.
		-- NOT reset by `_seed`, so it lasts the session, across respawns and runs.
		zoom = 1,
		zoomTarget = 1,
		-- The hill pitch (T-156): radians the whole view is tipped about the car to follow
		-- the road's grade, + is nose up. The same rule again: the RENDERED camera only.
		hillPitch = 0,
		hillGrade = 0, -- radians, the grade it was last measured against, for the debug state
		-- The road lift (DR-14): studs the camera is raised by to see over a hilltop, and the
		-- shortfall it was last measured against. The RENDERED camera only, like the rest.
		lift = 0,
		liftRise = 0,
		-- The framing (T-291): radians the rendered view was last aimed up by, after the
		-- guard. The RENDERED camera only, like the rest of this block.
		aim = 0,
	}
	if view then
		CarCameraController._seed(rig, view)
	end
	return rig
end

-- Start where the camera would have settled, so the first frame of a run is not a swoop
-- in from the origin.
function CarCameraController._seed(rig, view: View)
	rig.lookTarget = carPoint(view, Cam.CamLookAt)
	rig.lookRawY = rig.lookTarget.Y -- the look height's own trail, before its cap (T-294)
	rig.restTarget = carPoint(view, Cam.CamOffset)
	rig.velTarget = rig.restTarget
	rig.target = rig.restTarget
	rig.position = rig.restTarget
	rig.lookPoint = rig.lookTarget
	rig.lastTarget = rig.restTarget
	rig.lastCarPos = view.position
	rig.fov = Cam.CamFovBase + Cam.CamFovPerSpeed * view.speed
	rig.speedFov = rig.fov
	rig.aim = math.rad(Cam.CamAimUp or 0) -- the framing (T-291), eased down by its guard from here
	rig.accumulator = 0
	rig.prevTarget = rig.target
	rig.prevLookTarget = rig.lookTarget
	rig.lastView = view
	rig.panYaw, rig.panPitch = 0, 0
	rig.panTargetYaw, rig.panTargetPitch = 0, 0
	rig.panHeld, rig.panIdle = false, 0
	rig.roll = 0
	rig.hillPitch, rig.hillGrade = 0, 0
	rig.lift, rig.liftRise = 0, 0
	rig.shakeRot, rig.shakePos, rig.shakeTimer = Vector3.zero, Vector3.zero, 0
	rig.shakeRng = Random.new(SHAKE_SEED)
	-- The zoom is the player's and lasts the session (T-152): kept, and arrived at, so a
	-- respawn starts at the distance they chose rather than easing out to it.
	rig.zoomTarget = math.clamp(rig.zoomTarget or 1, Cam.PlayerZoomMin, Cam.PlayerZoomMax)
	rig.zoom = rig.zoomTarget
	rig.ready = true
end

-- ---------------------------------------------------------------- the pan

-- An angle brought back inside -pi .. pi, so the view always comes home the short way
-- round however far the player dragged it.
local function wrapPi(a: number): number
	return (a + math.pi) % (2 * math.pi) - math.pi
end

-- One frame of the player's hand. `pan` is `{ held, dx, dy }` in PIXELS, drained from
-- CarInputController, or nil for "nobody is panning" -- which is what every headless
-- caller passes, and which costs nothing once the offsets are home.
local function stepPan(rig, dt: number, pan)
	if pan and pan.held then
		rig.panHeld = true
		rig.panIdle = 0
		-- Mouse right turns the view right, mouse down looks down, the way Roblox's own
		-- camera does. The view turning right is the camera swinging the other way round
		-- the car, hence the minus.
		rig.panTargetYaw = wrapPi(rig.panTargetYaw - pan.dx * Cam.CamPanSensitivity)
		rig.panTargetPitch = math.clamp(rig.panTargetPitch + pan.dy * Cam.CamPanSensitivity, PanPitchMin, PanPitchMax)
	else
		rig.panHeld = false
		if rig.panTargetYaw ~= 0 or rig.panTargetPitch ~= 0 then
			rig.panIdle += dt
			if rig.panIdle >= Cam.CamPanReturnDelay then
				local home = ease(dt, Cam.CamPanReturnRate)
				rig.panTargetYaw -= rig.panTargetYaw * home
				rig.panTargetPitch -= rig.panTargetPitch * home
				-- Land exactly, so a rig that is home stops doing arithmetic for ever.
				if math.abs(rig.panTargetYaw) < 1e-5 and math.abs(rig.panTargetPitch) < 1e-5 then
					rig.panTargetYaw, rig.panTargetPitch = 0, 0
				end
			end
		end
	end

	local k = ease(dt, Cam.CamPanRate)
	rig.panYaw = wrapPi(rig.panYaw + wrapPi(rig.panTargetYaw - rig.panYaw) * k)
	rig.panPitch += (rig.panTargetPitch - rig.panPitch) * k
end

-- Swing the placed camera round the car by the pan, at the radius it already has. The
-- RADIUS IS PRESERVED EXACTLY -- the whole camera is built on a fixed distance from the
-- car -- and the look point is not touched, so the car stays centred.
local function applyPan(rig, carPos: Vector3)
	if math.abs(rig.panYaw) < 1e-5 and math.abs(rig.panPitch) < 1e-5 then
		return
	end
	local o = rig.position - carPos
	local radius = o.Magnitude
	if radius < EPS then
		return
	end
	local flat = Vector3.new(o.X, 0, o.Z)
	local dir = if flat.Magnitude > EPS then flat.Unit else Vector3.zAxis
	local elevation = math.atan2(o.Y, flat.Magnitude)
	-- The offset is clamped as the player drags it; the RESULT is clamped again here,
	-- because the camera's own elevation moves too (the lean drops it through a drift) and
	-- it is the sum that must never be under the road or straight down the roof.
	-- The guard never makes the shot worse than the camera had it on its own: if the lean
	-- has already taken it below the floor, that is where the floor is for this frame.
	-- Otherwise the first pixel of a pan would snap the view up to the limit.
	local floor = math.min(PanElevationMin, elevation)
	local ceiling = math.max(PanElevationMax, elevation)
	elevation = math.clamp(elevation + rig.panPitch, floor, ceiling)
	dir = CFrame.Angles(0, rig.panYaw, 0) * dir
	rig.position = carPos + dir * (radius * math.cos(elevation)) + Vector3.yAxis * (radius * math.sin(elevation))
end

-- ---------------------------------------------------------------- the zoom (T-152)
--
-- The player's own wheel, and the same design as the pan: a multiplier on the RENDERED
-- camera's offset from the car, stored where no target reads it. Distance and height scale
-- together down to the dolly start. Inside it, the chase eye rises with the horizon held.
-- Zoom 1 skips both adjustments.

-- Move the zoom's target by `notches` of the wheel: + is nearer (wheel forward), - is
-- farther. Multiplied, so a notch is the same size of step at any distance.
function CarCameraController.zoomBy(rig, notches: number)
	local step = math.max(Cam.PlayerZoomStep, 1 + EPS)
	local target = (rig.zoomTarget or 1) * step ^ -notches
	rig.zoomTarget = math.clamp(target, Cam.PlayerZoomMin, Cam.PlayerZoomMax)
end

-- Ease the zoom toward its target, in log space so zooming in and out feel the same.
local function stepZoom(rig, dt: number)
	local target = rig.zoomTarget
	if rig.zoom == target then
		return
	end
	local logZoom = math.log(rig.zoom)
	local logTarget = math.log(target)
	logZoom += (logTarget - logZoom) * ease(dt, Cam.PlayerZoomRate)
	rig.zoom = if math.abs(logTarget - logZoom) < 1e-5 then target else math.exp(logZoom)
end

local function applyZoom(rig, carPos: Vector3)
	if rig.zoom == 1 then
		return
	end
	local offset = (rig.position - carPos) * rig.zoom
	rig.position = carPos + offset
	if rig.zoom < Cam.PlayerZoomDollyStart and offset.Magnitude > EPS then
		-- Scale both endpoints about the car to keep the direction at the dolly start.
		local scale = rig.zoom / Cam.PlayerZoomDollyStart
		rig.lookPoint = carPos:Lerp(rig.lookPoint, scale)
		-- Lift the close eye above the roof to uncover the driving line. Move the look point
		-- equally, so this changes framing without tilting the horizon.
		local heightScale = 1 + (1 - scale) * Cam.PlayerZoomLift
		local raised = Vector3.new(offset.X, offset.Y * heightScale, offset.Z).Unit * offset.Magnitude
		local shift = raised - offset
		rig.position += shift
		rig.lookPoint += shift
	end
end

-- ---------------------------------------------------------------- the hill pitch (T-156)
--
-- "the camera keeps it's pitch the same as if it's flat. can u have it adjust slightly to
-- pitch up according to the strength of hte hill". On a climb the whole view -- camera and
-- look point together -- is tipped about the car, nose up, by a share of the road's grade:
-- the camera drops a little behind the car and the view pitches up by exactly that angle,
-- so the road ahead stays in the picture. Downhill the same the other way, by a smaller
-- share, so the camera does not stare at the tarmac.
--
-- THE GRADE IS THE ROAD'S, read off the car's smoothed ground normal (`view.up`, the
-- model's `state.up`), measured along the way the car is TRAVELLING -- not off the camera's
-- own motion, which would feed it its own swing, and not along the view, which in a slide
-- looks across the road and would read a banked corner as a hill (measured: 2 degrees of
-- false grade swerving across a flat-but-banked stretch). At a crawl the travel means
-- nothing, so the heading is blended in by speed. Eased on top at `HillPitchRate`.
-- It is applied to the RENDERED camera before the pan and zoom, which then work on the
-- tipped camera exactly as they did on the level one, and nothing above reads it. With
-- every `HillPitch*` share at zero, or on flat ground, none of this runs.

-- The flat direction the camera looks along, before the pan: the one the grade is read in.
local function viewFlat(rig, view: View): Vector3
	local d = rig.lookPoint - rig.position
	local flat = Vector3.new(d.X, 0, d.Z)
	if flat.Magnitude > EPS then
		return flat.Unit
	end
	return (DriftModel.axes(view.yaw))
end

-- The way the car is going, flat: its travel, with the heading weighted in as if it were
-- `HILL_HEADING_SPEED` studs/s of travel, so a standing car reads along its nose and a
-- moving one along its path, with no switch between the two.
local HILL_HEADING_SPEED = 8

local function travelFlat(view: View): Vector3
	local fwd = DriftModel.axes(view.yaw)
	local v = Vector3.new(view.velocity.X, 0, view.velocity.Z) + fwd * HILL_HEADING_SPEED
	return safeUnit(v, fwd)
end

-- The road's grade along the car's travel, in radians: + is climbing.
local function hillGrade(up: Vector3?, along: Vector3): number
	if not up or up.Y < 0.3 then
		return 0 -- flat, or a normal no road has: leave the camera level
	end
	return math.atan2(-(up.X * along.X + up.Z * along.Z), up.Y)
end

local function stepHill(rig, dt: number, view: View)
	-- Flat ground short-circuits before any arithmetic, so the camera there is bit for bit
	-- the one without this.
	local grade = if view.up == nil or view.up == Vector3.yAxis then 0 else hillGrade(view.up, travelFlat(view))
	rig.hillGrade = grade
	local share = if grade > 0 then Cam.HillPitchUp or 0 else Cam.HillPitchDown or 0
	local lid = math.rad(math.max(Cam.HillPitchMax or 0, 0))
	local want = math.clamp(grade * share, -lid, lid)
	if want == 0 and rig.hillPitch == 0 then
		return -- level ground, or zeroed: the camera is bit for bit the level one
	end
	rig.hillPitch += (want - rig.hillPitch) * ease(dt, Cam.HillPitchRate or 0)
	if want == 0 and math.abs(rig.hillPitch) < 1e-6 then
		rig.hillPitch = 0 -- land exactly, so back on the flat it stops for ever
	end
end

-- Tip the camera and its look point about the car, about the horizontal axis square to
-- the view: + raises what is ahead. A rigid turn, so the radius is kept and the view's
-- pitch changes by exactly `hillPitch`.
local function applyHill(rig, carPos: Vector3, flat: Vector3)
	if rig.hillPitch == 0 then
		return
	end
	local axis = flat:Cross(Vector3.yAxis)
	if axis.Magnitude < EPS then
		return
	end
	local turn = CFrame.fromAxisAngle(axis.Unit, rig.hillPitch)
	rig.position = carPos + turn * (rig.position - carPos)
	rig.lookPoint = carPos + turn * (rig.lookPoint - carPos)
end

-- ---------------------------------------------------------------- the road lift (DR-14)
--
-- "auto adjust camera height to maintain a certain elevation above the road", and then, the
-- first build sent back: "the main reason i added it was for situations that occur mostly
-- while going downhill ... the uphill cam i had no issues with". The moment, in the user's
-- own pick: GOING OVER A HILLTOP, THE ROAD PAST THE TOP DROPS OUT OF SIGHT.
--
-- Measured first: on a straight climb, on the flat and down a straight descent, the road
-- itself never hides the road ahead and it never leaves the frame. Over a hilltop it does:
-- the eye sits a fixed 20 studs above the car, and as the car climbs toward the top the top
-- is higher than the car, so the line from the eye over it falls too shallow to see the road
-- dropping away beyond. Only a higher eye sees over a top (T-291's finding); aiming the view
-- cannot.
--
-- Measured: on the generator's sharpest crest (8 degrees up into 8 down) the road past the
-- top is never strictly hidden until it is 90 studs past it, but from 87 studs short of the
-- top those 90 studs are a sliver: about 0.4 degrees of screen, six pixels of a 1080-line
-- picture. It is not hidden, it is skimmed. Seeing it means the eye looking DOWN the far side,
-- as it looks down a flat road, and that takes height.
--
-- So "a certain elevation above the road", made exact. Take every point of the road out to
-- `RoadLiftAhead` studs past the car and every bit of road between the eye and it, and carry
-- the line through the two back to where the eye stands. On road that is one plane -- a
-- straight climb, the flat, a straight descent -- every such line IS the road under the car,
-- carried back, and the eye already sits its own approved height above it. Over a top the
-- line from the road beyond through the top rises back steeply, ABOVE the road under the car:
-- how far above is how much the top is in the way, and that is what the camera is raised by.
-- Less `RoadLiftFree`, times `RoadLiftShare`, capped at `RoadLiftMax`. So a climb, the flat,
-- a dip and a straight descent ask for nothing and the camera there is the approved one bit
-- for bit; only a top ahead of the car -- a crest, or a descent tipping over into a steeper
-- one -- asks for height. The road's own profile
-- along its length, off the curve (`Road/Spline`): never a ray and never the car's own
-- height, so the springs and a jump cannot move it, and every machine gets the same answer.
-- It rises at `RoadLiftRiseRate` and comes back down slower at `RoadLiftFallRate`, so it is
-- up before the top and does not bob.
--
-- The answer is continuous as the car moves (the road is read on a grid that slides with the
-- car, and the most of continuous things is continuous), and eased on top.
--
-- THE LIFT IS STRAIGHT UP: the camera keeps its place behind the car and only climbs,
-- still looking at the same look point. A swing up about the car at the same radius was
-- built first and measured worse on both counts that matter: for the same height it pitched
-- the view further down (at 14 studs of lift, 39.5 degrees against 33.3) and dropped the car
-- further down the screen (8.5 degrees below the look axis against 6.3), because it brings
-- the camera in over the car. Straight up never moves the camera further back than the zoom
-- already lets it go, which is what GroundTiles and the vista read. It is applied to the
-- RENDERED camera after the hill pitch and before the pan and zoom, and nothing above reads
-- it. No top ahead, no road at all, or `RoadLiftShare` at 0: no lift, and the camera is bit
-- for bit the one without this.

-- How far a top ahead stands in the eye's way, in studs: the most that any line through two
-- points of the road (out to `RoadLiftAhead` past the car), carried back to where the eye
-- stands, rises above the road under the car carried back the same way. 0 on a plane, in a
-- dip, or with no road. Worked in the road's own profile: distance along it against height.
local function roadShortfall(view: View, eye: Vector3): number
	local road, along = view.road, view.along
	local ahead = Cam.RoadLiftAhead or 0
	if not road or not along or ahead <= 0 then
		return 0
	end
	-- Which way along the road "ahead" is: the car's travel against the road's heading, so a
	-- car turned round on the road reads the road it is actually driving into.
	local yaw = road:yawAt(along)
	local travel = travelFlat(view)
	local sign = if -math.sin(yaw) * travel.X - math.cos(yaw) * travel.Z >= 0 then 1 else -1
	local fwd = Vector3.new(-math.sin(yaw), 0, -math.cos(yaw)) * sign
	-- Where the eye stands along the road: how far behind the car it is, measured along it.
	local back = math.max((view.position - eye):Dot(fwd), 0)
	local every = math.max(Cam.RoadLiftSample or 8, 1)
	local first = road.firstSample * road.step
	-- The road's height on a grid that slides with the car: from the eye to `ahead` past it.
	local behind = math.floor(back / every)
	local n = math.floor(ahead / every)
	local xs, hs = {}, {}
	for j = -behind, n do
		local s = along + sign * j * every
		if s < first or s > road.length then
			if j > 0 then
				break -- not laid yet: nothing there to see
			end
		else
			table.insert(xs, j * every + back) -- distance from the eye, along the road
			table.insert(hs, road:heightAt(s))
		end
	end
	-- The road under the car, carried back to the eye along its own grade.
	local plane = road:heightAt(along) - sign * road:gradeAt(along) * back
	-- Both points AHEAD of the car: the road behind it is not what hides the road in front,
	-- and in a dip it would count against the car's own plane road that is in fact below the
	-- eye (measured: a -10 into +10 dip lifted the camera 5 studs until this).
	local most = 0
	for t = 1, #xs do
		local xT = xs[t]
		if xT > back + EPS then
			local hT = hs[t]
			for u = 1, t - 1 do
				local xU, hU = xs[u], hs[u]
				if xU >= back - EPS then
					most = math.max(most, hU - (hT - hU) * xU / (xT - xU) - plane)
				end
			end
		end
	end
	return most
end

local function stepLift(rig, dt: number, view: View)
	local share = Cam.RoadLiftShare or 0
	-- read against the camera as the layers above left it: the eye before any lift
	local short = if share > 0 and view.road then roadShortfall(view, rig.position) else 0
	rig.liftRise = short
	local want = math.clamp((short - (Cam.RoadLiftFree or 0)) * share, 0, math.max(Cam.RoadLiftMax or 0, 0))
	if want == 0 and rig.lift == 0 then
		return -- no top ahead, no road, or zeroed: the camera is bit for bit the one without it
	end
	local rate = if want > rig.lift then Cam.RoadLiftRiseRate else Cam.RoadLiftFallRate
	rig.lift += (want - rig.lift) * ease(dt, rate or 0)
	if want == 0 and rig.lift < 1e-4 then
		rig.lift = 0 -- land exactly, so past the top it stops for ever
	end
end

local function applyLift(rig)
	if rig.lift == 0 then
		return
	end
	rig.position += Vector3.yAxis * rig.lift
end

-- -------------------------------------------------------- the roll and the shake (T-072)
--
-- Both live down here with the pan rather than up with the targets, and that is the whole
-- design: they are applied to the RENDERED camera, they are stored in fields nothing above
-- this line reads, and so they cannot feed back into where the camera sits. Anything that
-- fed back would have to be stepped (see the header); the cheapest way not to think about
-- it is not to feed back.

-- How far the camera should be leaning, in radians, signed.
--
-- The sign is the one thing here that is a judgement. `view.slip` positive is the car
-- travelling out to its LEFT -- which is a RIGHT-hand drift, because the nose is turned
-- into the corner while the tail goes out to the left -- and the camera banks RIGHT with
-- it, into the corner, the way a motorcycle or an aircraft does. A camera's right vector
-- going DOWN is a right bank, so the target is negative for a positive slip. A negative
-- `CamRollMax` is the other convention, and it is one character.
local function rollTarget(view: View): number
	local at = Cam.CamRollAtAngle
	if Cam.CamRollMax == 0 or at <= 0 then
		return 0
	end
	return -math.rad(Cam.CamRollMax) * math.clamp(math.deg(view.slip) / at, -1, 1)
end

local function stepRoll(rig, dt: number, view: View)
	local want = rollTarget(view)
	-- Zeroed, this is not an easing toward zero that takes a while: `rig.roll` was never
	-- anything but zero, so the camera is bit for bit the one that has no roll.
	if want == 0 and rig.roll == 0 then
		return
	end
	rig.roll += (want - rig.roll) * ease(dt, Cam.CamRollRate)
	if want == 0 and math.abs(rig.roll) < 1e-6 then
		rig.roll = 0 -- land exactly, so a car driven straight stops rolling for ever
	end
end

-- The shake decays by an EXACT exponential, `exp(-rate * dt)`, which composes: two half
-- steps leave it exactly where one whole step would. That is what makes the shake land in
-- the same place at 30, 60 and 120 FPS, and it is why the stepping below bothers to split
-- a frame at the moment a kick falls rather than kicking once a frame.
local function decayShake(rig, dt: number)
	local k = math.exp(-dt * math.max(Cam.ShakeRestoreRate, 0))
	rig.shakeRot *= k
	rig.shakePos *= k
end

-- A new kick, scaled by speed as a share of the CAR's top speed -- the reference scales by
-- its own car's max speed, so a faster car does not shake harder at the same speed.
--
-- A DEAD ZONE THEN A RAMP (T-082), not a straight line: nothing at all below
-- `ShakeSpeedStart` of top speed, then the full scale from there to the top. The shake's
-- SIZE AT TOP SPEED IS UNCHANGED by this -- `t` is still exactly 1 at and above the top --
-- and `ShakeSpeedStart = 0` collapses the remap back to today's plain `speed / top`, which
-- is the behaviour this replaced. `ShakeSpeedStart >= 1` would be a divide by zero, so it
-- is read as "only at the very top": every speed below it gets nothing.
local function kickShake(rig, speed: number)
	local top = Config.Drift.TopSpeed
	local start = math.clamp(Cam.ShakeSpeedStart or 0, 0, 1)
	local span = 1 - start
	local t = 0
	if top and top > EPS then
		if span > EPS then
			t = math.clamp((speed / top - start) / span, 0, 1)
		else
			t = if speed >= top then 1 else 0
		end
	end
	local rng = rig.shakeRng
	local rot = Cam.ShakeRotation * t
	local pos = Cam.ShakePosition * t
	rig.shakeRot = Vector3.new(
		math.rad(rot.X) * rng:NextNumber(-1, 1),
		math.rad(rot.Y) * rng:NextNumber(-1, 1),
		math.rad(rot.Z) * rng:NextNumber(-1, 1)
	)
	rig.shakePos =
		Vector3.new(pos.X * rng:NextNumber(-1, 1), pos.Y * rng:NextNumber(-1, 1), pos.Z * rng:NextNumber(-1, 1))
end

-- One frame of the shake, on its own clock. A frame longer than `ShakePeriod` takes every
-- kick it is owed, each at its own moment, so the sequence does not depend on the frame
-- rate -- and neither does what it has decayed to by the time the frame is drawn.
local function stepShake(rig, dt: number, speed: number)
	if Cam.ShakeRotation.Magnitude <= 0 and Cam.ShakePosition.Magnitude <= 0 then
		-- Zeroed: nothing to decay, nothing to choose, and the rendered camera is
		-- untouched. The random sequence is not advanced either, so a zeroed run is
		-- repeatable to the bit.
		rig.shakeRot, rig.shakePos, rig.shakeTimer = Vector3.zero, Vector3.zero, 0
		return
	end
	local period = math.max(Cam.ShakePeriod, EPS)
	local left = dt
	local guard = 0
	while rig.shakeTimer + left >= period and guard < 64 do
		guard += 1
		local toKick = period - rig.shakeTimer
		decayShake(rig, toKick)
		left -= toKick
		rig.shakeTimer = 0
		kickShake(rig, speed)
	end
	decayShake(rig, left)
	rig.shakeTimer += left
end

-- One fixed step of the targets, and nothing else. `dt` here is always `CamTargetStep`.
local function stepTargets(rig, view: View, dt: number)
	if rig.released then
		return -- a run has ended: hold whatever the targets last were
	end

	-- (1) The look-at: ahead of the nose, with only its HEIGHT eased. A car cresting a
	-- jump keeps the horizon still while the camera itself follows the car up.
	local wantLook = carPoint(view, Cam.CamLookAt)
	-- ON A HILL (T-156) the eased height is first carried up (or down) with the road: by the
	-- climb the car's grade and speed make, `HillLookFollow` of it. Without this a steady
	-- climb leaves the look point `climb / CamHeightRate` studs BELOW the car -- 8 studs at 90
	-- studs/s up 5 degrees, measured as the view pitched 3.7 degrees further DOWN than on the
	-- flat, which is what the user saw. The grade is the road's (the smoothed normal), not
	-- the car's own vertical speed, so a bump or a jump is still eased exactly as before; on
	-- flat ground `climb` is 0 and this is the line it always was.
	local baseY = rig.lookRawY or rig.lookTarget.Y
	local follow = Cam.HillLookFollow or 0
	if follow ~= 0 and view.up and view.up ~= Vector3.yAxis then
		baseY += view.speed * math.tan(hillGrade(view.up, travelFlat(view))) * follow * dt
	end
	local lookY = baseY + (wantLook.Y - baseY) * ease(dt, Cam.CamHeightRate)
	-- IN THE AIR (T-294) that easing was the whole problem: the camera itself is placed at a
	-- fixed radius from the car and drops with it, while the look height trailed the fall at
	-- 1/s -- falling at 40 studs/s it sat about 40 studs ABOVE the car, so the view tipped up
	-- and up as the car fell out of the bottom of the frame. The trail is now soft-capped at
	-- `CamLookLagMax` studs. THE EASING ITSELF IS UNTOUCHED (`lookRawY` trails exactly as
	-- before) and only what the camera looks at is squashed, by tanh: a road's small bumps (a
	-- stud or less) look as they did, a fall is followed with the trail pinned just under the
	-- cap, and on landing the raw trail runs down at its old rate while the squash keeps the
	-- view still, so there is no snap. Squashing the stored value instead (the first try)
	-- pulled the view down a stud in a frame on landing.
	-- The raw trail is itself held within three caps of the car, where the squash is already
	-- flat (tanh 3 is 0.995), so the hold cannot be seen -- without it a long fall banked
	-- tens of studs of trail and the view sat high for seconds after landing.
	local lagMax = Cam.CamLookLagMax or 0
	if lagMax > 0 then
		lookY = math.clamp(lookY, wantLook.Y - 3 * lagMax, wantLook.Y + 3 * lagMax)
		rig.lookRawY = lookY
		lookY = wantLook.Y + lagMax * math.tanh((lookY - wantLook.Y) / lagMax)
	else
		rig.lookRawY = lookY
	end
	rig.lookTarget = Vector3.new(wantLook.X, lookY, wantLook.Z)

	-- (2) The resting place: `|CamOffset|` from the car, in a direction that follows the
	-- car round at `CamAngleRate`. The length is always the offset's own length, so easing
	-- the direction can never change how far away the camera is -- it swings around the
	-- car instead of being dragged behind it.
	local wantDir = safeUnit(carPoint(view, Cam.CamOffset) - view.position, Vector3.yAxis)
	local haveDir = safeUnit(rig.lastTarget - rig.lastCarPos, wantDir)
	local dir = safeUnit(haveDir:Lerp(wantDir, ease(dt, Cam.CamAngleRate)), wantDir)
	rig.restTarget = view.position + dir * Cam.CamOffset.Magnitude

	-- (3) The lean. A point the same height and the same distance behind, but behind the
	-- VELOCITY instead of the nose, hung off the look-at point rather than off the car. It
	-- follows at `CamSwingRate`, so it is always a long way behind the truth at speed --
	-- which is part of why the blend below is small.
	local flatVel = Vector3.new(view.velocity.X, 0, view.velocity.Z)
	local fwd = DriftModel.axes(view.yaw)
	local back = safeUnit(-flatVel, -fwd)
	local wantVel = rig.lookTarget + back * Cam.CamOffset.Z + Vector3.yAxis * Cam.CamOffset.Y
	rig.velTarget = rig.velTarget:Lerp(wantVel, ease(dt, Cam.CamSwingRate))

	-- ...and only `CamVelocityBlend` of it is taken. Small because it compounds: the next
	-- line is what the next step's `haveDir` is measured from. Measured, 0.12 settles the
	-- camera 93% of the way round to the travel in a sustained 60-degree drift and 52% of
	-- the way one second in, which is the figure that matters (Config.Camera).
	local leanT = easeInOut(math.abs(math.deg(view.slip)) / 180)
	rig.target = rig.restTarget:Lerp(rig.restTarget:Lerp(rig.velTarget, leanT), Cam.CamVelocityBlend)

	rig.lastTarget = rig.target
	rig.lastCarPos = view.position
end

-- One frame. Returns the camera's CFrame.
function CarCameraController._advance(rig, view: View, dt: number, pan): CFrame
	if not rig.ready then
		CarCameraController._seed(rig, view)
	end
	dt = math.clamp(dt, 0, 0.25) -- a loading hitch must not teleport the camera

	-- The targets, in whole fixed steps (see the header). The car's own pose is whatever
	-- this frame says it is: the camera samples the car at frame rate, and only the
	-- camera's own feedback is held to the step.
	--
	-- EACH STEP IS FED THE CAR AS IT WAS AT THAT STEP'S OWN MOMENT (T-025). A step does not
	-- fall at an even share of the frame: it falls where the accumulator crosses the step,
	-- which depends on what was left over from the frame before. Feeding it `i / steps`
	-- instead -- an even share -- files the car's position under the wrong instant by up to
	-- a whole frame, and a target built at the wrong instant is a camera that creeps and
	-- snaps even when the car it is following is perfectly smooth. Measured on a 100 Hz
	-- clock: 1.07 studs of camera movement a frame that the car had not made.
	local step = math.max(Cam.CamTargetStep, EPS)
	local before = rig.accumulator
	rig.accumulator = math.min(rig.accumulator + dt, step * math.max(Cam.CamMaxTargetSteps, 1))
	-- What the frame actually contributed, which is `dt` unless the clamp above ate some
	-- of it; either way it is the span the fractions below are measured against.
	local span = math.max(rig.accumulator - before, EPS)
	local steps = math.floor(rig.accumulator / step)
	local from = rig.lastView or view
	for i = 1, steps do
		rig.prevTarget, rig.prevLookTarget = rig.target, rig.lookTarget
		stepTargets(rig, lerpView(from, view, math.clamp((i * step - before) / span, 0, 1)), step)
		rig.accumulator -= step
	end
	rig.steps = steps
	rig.lastView = view

	-- ...and the frame is rendered between the last two of them, so a 90 or a 144 Hz
	-- screen gets its own smooth motion out of a 60 Hz target.
	local alpha = math.clamp(rig.accumulator / step, 0, 1)
	rig.position = rig.prevTarget:Lerp(rig.target, alpha)
	rig.lookPoint = rig.prevLookTarget:Lerp(rig.lookTarget, alpha)

	-- The hill pitch (T-156), first of the rendered layers: the view tips with the road's
	-- grade, and the pan and zoom then work on the tipped camera.
	stepHill(rig, dt, view)
	if rig.hillPitch ~= 0 then
		applyHill(rig, view.position, viewFlat(rig, view))
	end
	-- The road lift (DR-14), after the hill pitch: the eye climbs to see over the road ahead.
	stepLift(rig, dt, view)
	applyLift(rig)

	-- The player's own hand, LAST: downstream of every target, so the fixed-step feedback
	-- above cannot see it and the camera is unchanged whenever nobody is panning.
	stepPan(rig, dt, pan)
	applyPan(rig, view.position)
	-- The wheel's zoom (T-152), after the pan and on the same terms: the rendered camera
	-- only. The pan keeps the radius, so the order does not matter for the distance.
	stepZoom(rig, dt)
	applyZoom(rig, view.position)

	-- The FOV has no feedback in it, so it is eased once a frame.
	local wantFov = Cam.CamFovBase + Cam.CamFovPerSpeed * view.speed
	rig.speedFov += (wantFov - rig.speedFov) * ease(dt, Cam.CamFovRate)
	rig.fov = rig.speedFov
	if rig.zoom < 1 then
		-- Open the lens before the last wheel stops. The framing guard can then
		-- aim over the roof without changing the angle as the car draws closer.
		local travel = math.clamp((1 - rig.zoom) / (1 - Cam.PlayerZoomDollyStart), 0, 1)
		local maxFov = Cam.CamFovBase + Cam.CamFovPerSpeed * Config.Drift.TopSpeed
		rig.fov += math.max(0, maxFov - rig.speedFov) * Cam.PlayerZoomFovBlend * travel
	end

	-- The style, LAST and on the rendered camera only (T-072): the roll leans the horizon
	-- with the slide and the shake buzzes at speed. Neither is written anywhere a target
	-- can read it, which is the whole reason they do not need the fixed step.
	stepRoll(rig, dt, view)
	stepShake(rig, dt, view.speed)

	-- Placed, not eased into place, and looking AT the car. The horizon is level until the
	-- roll leans it, and with `CamRollMax` at zero nothing below this line runs at all.
	local toLook = rig.lookPoint - rig.position
	if toLook.Magnitude < EPS then
		return CFrame.new(rig.position)
	end
	local cf = CFrame.lookAt(rig.position, rig.lookPoint)
	-- THE ROLL GOES ON BEFORE THE FRAMING'S AIM (T-291), about the look axis that runs
	-- through the car, so the horizon banks about the car. The other way round it would
	-- bank about a point 17 degrees above the car and swing the car sideways with it.
	if rig.roll ~= 0 then
		cf *= CFrame.Angles(0, 0, rig.roll)
	end
	-- The framing (T-291): the view is aimed UP by `CamAimUp` degrees, so the car sits
	-- nearer the bottom of the screen. A turn of the rendered camera about its own right
	-- axis, after everything above: it moves nothing the targets read, so the lag, the lean
	-- and the swing are untouched. Zero is the camera before it, bit for bit.
	-- THE GUARD: a narrow FOV (a standstill's 52 degrees) or the wheel zoomed in makes the
	-- car big enough that the full aim would cut its bottom off, so the aim is capped where
	-- the car's lowest point -- `CamFrameCarRadius` studs below its middle, as seen from
	-- here -- would cross `CamFrameBottom` of the screen. Never below level aim: the cap can
	-- take the framing away, never push the car up past where the camera puts it alone.
	-- THE GUARD READS THE CAMERA AT REST, not this frame's camera: where the car sits below
	-- the look axis is worked out from `CamOffset`, `CamLookAt` and the wheel's zoom alone,
	-- so the cap moves only with the FOV and the zoom, which are both eased. Read off this
	-- frame's camera and car instead, it handed their frame-to-frame wobble straight to the
	-- picture: JitterTests measured 0.47 degrees a frame of shimmer at full lock against a
	-- 0.1 limit. The hill pitch turns the camera and its look point together about the car,
	-- so it does not change the angle; the lean drops the camera in a drift, which puts the
	-- car a little HIGHER on screen than at rest, so rest is the cautious reading.
	-- The road lift (DR-14) is the one exception that IS read: raising the camera puts the
	-- car lower on screen, so rest is raised by the same eased lift. It is eased, like the
	-- FOV and the zoom, so it hands the guard no frame-to-frame wobble.
	-- And the aim is eased toward the cap (`CamAimRate`) rather than set, so a zoom notch
	-- or a launch reframes rather than snaps.
	local aimUp = Cam.CamAimUp or 0
	if aimUp ~= 0 or rig.aim ~= 0 then
		local want = math.rad(aimUp)
		if want > 0 and Cam.CamFrameBottom then
			local scale = math.max(rig.zoom, Cam.PlayerZoomDollyStart)
			local off = Cam.CamOffset * scale + Vector3.yAxis * (rig.lift * scale)
			local dist = off.Magnitude
			if dist > EPS then
				local below = math.atan2(off.Y, off.Z)
					- math.atan2(off.Y - Cam.CamLookAt.Y, off.Z - Cam.CamLookAt.Z)
				local reach = math.asin(math.clamp((Cam.CamFrameCarRadius or 0) / dist, 0, 1))
				local tanHalf = math.tan(math.rad(rig.fov) * 0.5)
				local room = math.atan((2 * Cam.CamFrameBottom - 1) * tanHalf) - below - reach
				want = math.min(want, math.max(room, 0))
			end
		end
		local rate = Cam.CamAimRate or 0
		rig.aim = if rate > 0 then rig.aim + (want - rig.aim) * ease(dt, rate) else want
		cf *= CFrame.Angles(rig.aim, 0, 0)
	end
	-- The shake's position is in the camera's OWN axes and is a rendered offset: it moves
	-- the picture, never `rig.position`, so the next step's geometry is untouched.
	if rig.shakePos ~= Vector3.zero then
		cf *= CFrame.new(rig.shakePos)
	end
	if rig.shakeRot ~= Vector3.zero then
		cf *= CFrame.Angles(rig.shakeRot.X, rig.shakeRot.Y, rig.shakeRot.Z)
	end
	return cf
end

-- How far the lean actually moved the camera's target, in studs.
local function leanStuds(rig): number
	return (rig.target - rig.restTarget).Magnitude
end

-- ---------------------------------------------------------------- lifecycle

-- The car as the camera sees it, AT THE FRAME'S OWN MOMENT -- the last completed step
-- carried across whatever the simulation's accumulator has left over, which is exactly the
-- pose Render draws the car at (T-025). Following `state.position` instead means the
-- camera chases a car that is quantised to 1/120 while the car on screen is not, and the
-- two disagree by up to 1.49 studs: the car shimmers against its own camera even though
-- both are individually smooth.
local function viewFrom(state, rem: number): View?
	if not state then
		return nil
	end
	local position, yaw = Render.subStep(state, rem)
	return {
		position = position,
		yaw = yaw,
		velocity = state.velocity,
		slip = state.slip,
		speed = DriftModel.speed(state),
		-- the GROUND's smoothed normal, not the body's own tilt on its springs (T-196)
		up = state.groundUp or state.up,
		-- the spline road and where the car last was along it, for the road lift (DR-14): nil
		-- off the endless run, which is no lift
		road = DriftController.spline,
		along = DriftController.splineAlong,
	}
end

function CarCameraController:Init()
	self.rig = CarCameraController.newRig()
	-- Out of the car the camera is Roblox's own, following the avatar (T-096): this one
	-- lets go entirely and takes the camera back when the player is in the seat again.
	self.driving = true
	self.handovers = 0
	-- Another view holding the camera (the garage, T-103): a function asked once a frame
	-- for `(cframe, fieldOfView)`. While it is set, the drift rig is not run at all.
	self.view = nil
	self.viewName = nil
end

-- Hand the camera to `fn` (nil hands it back to the drift camera, re-seeded behind the
-- car rather than swung there from wherever the other view left it). `name` is for the
-- debug state only.
function CarCameraController:SetView(fn: ((dt: number) -> (CFrame?, number?))?, name: string?)
	self.view = fn
	self.viewName = if fn then name or "view" else nil
	self.rig.ready = false
	self:_claim(workspace.CurrentCamera)
end

-- Whose camera it is. The drift camera's while driving; Roblox's (`Custom`, on the avatar's
-- Humanoid) while walking. Coming back, the rig is re-seeded behind the car rather than
-- swung there from wherever the walking camera was.
function CarCameraController:SetDriving(on: boolean)
	on = on == true
	if self.driving ~= on then
		self.handovers += 1
	end
	self.driving = on
	self:_claim(workspace.CurrentCamera)
end

function CarCameraController:_claim(cam: Camera?)
	if not cam then
		return
	end
	self.camera = cam
	if self.view then
		cam.CameraType = Enum.CameraType.Scriptable
		cam.CameraSubject = nil
	elseif self.driving then
		cam.CameraType = Enum.CameraType.Scriptable
		cam.CameraSubject = nil
		self.rig.ready = false
	else
		local character = Players.LocalPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		cam.CameraType = Enum.CameraType.Custom
		if humanoid then
			cam.CameraSubject = humanoid
		end
		cam.FieldOfView = Config.CarEntry.WalkFieldOfView
	end
end

function CarCameraController:Start()
	local camera = workspace.CurrentCamera
	if not camera then
		warn("[CarCameraController] there is no CurrentCamera")
		return
	end
	self:_claim(camera)

	-- Required HERE and not at the top of the file: this is the client's own lifecycle,
	-- and JitterTests requires this module on the SERVER to settle a rig of its own. A
	-- top-level require would drag the whole input stack, its GUI and its WaitForChilds
	-- onto the server with it.
	self._input = require(script.Parent.CarInputController)

	-- A new camera arrives on respawn and on some Studio actions; take it over again.
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		self:_claim(workspace.CurrentCamera)
	end)

	RunService:BindToRenderStep(STEP_NAME, Enum.RenderPriority.Camera.Value, function(dt)
		self:_frame(dt)
	end)

	-- The wheel's zoom (T-152), in two halves, because of the steering pad.
	--
	-- HEARD on UserInputService, gameProcessed or not: the steering pad (`DriftControls
	-- .DragArea`) is an Active frame over the whole screen, so every wheel notch arrives
	-- already "processed" and a ContextActionService action never fires at all. A notch
	-- over a ScrollingFrame is left to the list, so a menu that scrolls still scrolls.
	--
	-- SUNK on ContextActionService, ABOVE Roblox's own camera (which binds the wheel there
	-- at the default priority), for any notch that is not over the pad: while this camera
	-- is driving, the avatar camera's zoom must not move underneath it. The sink zooms
	-- nothing itself, so a notch is only ever counted once, by the listener above.
	--
	-- Out of the car, or with another view holding the camera (the garage), both pass the
	-- wheel straight through. Mouse wheel only: no pinch, no gamepad.
	UserInputService.InputChanged:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseWheel or not self:_zoomLive() then
			return
		end
		local z = input.Position.Z
		if z == 0 or self:_overScroller(input.Position) then
			return
		end
		self:Zoom(math.clamp(z, -3, 3))
	end)
	ContextActionService:BindActionAtPriority(ZOOM_ACTION, function()
		return if self:_zoomLive() then Enum.ContextActionResult.Sink else Enum.ContextActionResult.Pass
	end, false, Enum.ContextActionPriority.High.Value, Enum.UserInputType.MouseWheel)
end

-- Whether the wheel is the drift camera's right now: driving, and no other view has it.
function CarCameraController:_zoomLive(): boolean
	return self.driving == true and self.view == nil and not (self._input and self._input:IsMenuBlocked())
end

-- Whether a notch at this screen point belongs to a scrolling list instead.
function CarCameraController:_overScroller(at: Vector3): boolean
	local gui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if not gui then
		return false
	end
	for _, object in gui:GetGuiObjectsAtPosition(at.X, at.Y) do
		if object:IsA("ScrollingFrame") and object.ScrollingEnabled then
			return true
		end
	end
	return false
end

-- Zoom by `notches` of the wheel: + nearer, - farther (T-152). What the wheel calls, and
-- what a test calls through the DebugBridge.
function CarCameraController:Zoom(notches: number)
	CarCameraController.zoomBy(self.rig, notches)
end

function CarCameraController:_frame(dt: number)
	local camera = self.camera
	if camera and self.view then
		if camera.CameraType ~= Enum.CameraType.Scriptable then
			self:_claim(camera)
		end
		local ok, cf, fov = pcall(self.view, dt)
		if ok and typeof(cf) == "CFrame" then
			camera.CFrame = cf
			if type(fov) == "number" then
				camera.FieldOfView = fov
			end
		end
		return
	end
	if not camera or not self.driving then
		return
	end
	-- An avatar spawning hands the camera to its Humanoid; while driving, it is ours.
	if camera.CameraType ~= Enum.CameraType.Scriptable then
		self:_claim(camera)
	end
	local view = viewFrom(DriftController:CurrentState(), DriftController:SubStep())
	if not view then
		return
	end
	-- Drained once a frame, here and nowhere else.
	local pan = if self._input then self._input:PanInput() else nil
	camera.CFrame = CarCameraController._advance(self.rig, view, dt, pan)
	camera.FieldOfView = self.rig.fov
end

-- A run has ended: let go and hold the last target. `Follow` picks the car up again.
function CarCameraController:Release()
	self.rig.released = true
end

function CarCameraController:Follow()
	self.rig.released = false
end

-- ---------------------------------------------------------------- debug

function CarCameraController:DebugState()
	local rig = self.rig
	local state = DriftController:CurrentState()
	local carPos = state and state.position or nil
	local cf = self.camera and self.camera.CFrame or nil
	return {
		hasCamera = self.camera ~= nil,
		driving = self.driving, -- false while the player walks: the camera is Roblox's (T-096)
		view = self.viewName, -- another view holding the camera: "garage" (T-103)
		handovers = self.handovers,
		cameraType = self.camera and self.camera.CameraType.Name or "none",
		ready = rig.ready,
		released = rig.released,
		position = rig.position,
		lookPoint = rig.lookPoint,
		fieldOfView = rig.fov,
		-- The roll (T-072), MEASURED OFF THE REAL CFRAME rather than asserted, which is
		-- how `rollDeg` proved there was none before there was any. It reads a little
		-- under `rolledDeg` because the camera is pitched down and some of a roll about
		-- the look axis goes into the pitch rather than the horizon.
		rollDeg = if cf then math.deg(math.asin(math.clamp(cf.RightVector.Y, -1, 1))) else nil,
		rolledDeg = math.deg(rig.roll), -- what the camera was actually told to roll by
		-- The shake (T-072): the kick currently applied, decayed to where it is now.
		shakeRotDeg = Vector3.new(
			math.deg(rig.shakeRot.X),
			math.deg(rig.shakeRot.Y),
			math.deg(rig.shakeRot.Z)
		),
		shakePosStuds = rig.shakePos,
		leanStuds = leanStuds(rig),
		slipDeg = state and math.deg(state.slip) or nil,
		speed = state and DriftModel.speed(state) or nil,
		distanceToCar = carPos and (rig.position - carPos).Magnitude or nil,
		heightAboveCar = carPos and (rig.position.Y - carPos.Y) or nil,
		stepsLastFrame = rig.steps,
		-- The pan: what the hand asked for, what the view has eased to, and where that
		-- leaves the camera above the car.
		panHeld = rig.panHeld,
		panYawDeg = math.deg(rig.panYaw),
		panPitchDeg = math.deg(rig.panPitch),
		panTargetYawDeg = math.deg(rig.panTargetYaw),
		panTargetPitchDeg = math.deg(rig.panTargetPitch),
		panIdle = rig.panIdle,
		-- The wheel's zoom (T-152): where it has eased to and what the wheel asked for.
		zoom = rig.zoom,
		zoomTarget = rig.zoomTarget,
		-- The hill pitch (T-156): the road's grade along the view (+ climbing), and how far
		-- the view has been tipped to follow it (+ nose up).
		hillGradeDeg = math.deg(rig.hillGrade or 0),
		hillPitchDeg = math.deg(rig.hillPitch or 0),
		-- The road lift (DR-14): how much higher the eye would need to be to see over the road
		-- ahead (a hilltop), and how many studs the camera has been raised by.
		liftShortStuds = rig.liftRise or 0,
		liftStuds = rig.lift or 0,
		-- The framing's aim (T-291): how far the view is turned up to put the car low.
		aimUpDeg = math.deg(rig.aim or 0),
		-- The rendered camera's own pitch, off the real CFrame: + looking up.
		pitchDeg = if cf then math.deg(math.asin(math.clamp(cf.LookVector.Y, -1, 1))) else nil,
		elevationDeg = if carPos
			then math.deg(
				math.atan2(
					rig.position.Y - carPos.Y,
					Vector3.new(rig.position.X - carPos.X, 0, rig.position.Z - carPos.Z).Magnitude
				)
			)
			else nil,
	}
end

-- A key the probes' `config` overrode that HAD NO VALUE before: `saved[key] = nil` would
-- leave no entry at all, the restore loop would never iterate it, and the override would
-- stay on `Config.Camera` for the whole Studio session, because the module is cached. So
-- an absent original is stored as this unique table and turned back into `nil` on the way
-- out. It is never a value a config key could hold, so it can never be mistaken for one.
local WAS_NIL = {}

-- Take a table of Camera overrides for one probe run; returns what `restoreConfig` needs.
local function applyConfig(config)
	local saved = {}
	if config then
		for key, value in config do
			local was = Cam[key]
			if was == nil then
				was = WAS_NIL
			end
			saved[key] = was
			Cam[key] = value
		end
	end
	return saved
end

-- Put every original back, the absent ones included. ALWAYS run this, even when the
-- measurement errored: a probe that leaves an override on poisons every later reader.
local function restoreConfig(saved)
	for key, value in saved do
		if value == WAS_NIL then
			Cam[key] = nil
		else
			Cam[key] = value
		end
	end
end

-- Settle a throwaway rig against a car held at a fixed slip angle, and report what the
-- camera does there. This is how the curves are measured: no car, no Workspace and no
-- waiting.
--
-- `opts`: { slipDeg, speed, seconds, fps, blend, config, yawDeg, sweepSeconds }. `config`
-- is a table of Camera numbers to use for this run only, which is how the zeroed camera is
-- measured beside the shipped one. `blend` overrides
-- `CamVelocityBlend` for the run only (it is put back afterwards) so the same drift can be
-- measured at 0.05 and at anything else. `sweepSeconds` swings the slip from +slipDeg to
-- -slipDeg and back over that long instead of holding it, which is what the jitter numbers
-- want: a target that never moves cannot catch an interpolation that judders.
function CarCameraController:DebugProbe(opts)
	opts = opts or {}
	local C = Config.Drift
	local slip = math.rad(opts.slipDeg or 0)
	local speed = opts.speed or C.TopSpeed
	local yaw = math.rad(opts.yawDeg or 15) -- never a world axis: see the spec's note
	local fps = math.max(opts.fps or 60, 1)
	local seconds = math.clamp(opts.seconds or 12, 0, 60)
	local dt = 1 / fps

	local fwd = DriftModel.axes(yaw)
	-- + slip means the car is travelling out to its LEFT, so the velocity is the nose
	-- rotated by +slip about the world up.
	local view: View = {
		position = Vector3.new(0, C.RideHeight, 0),
		yaw = yaw,
		velocity = (CFrame.Angles(0, slip, 0) * fwd).Unit * speed,
		slip = slip,
		speed = speed,
	}

	local was = Cam.CamVelocityBlend
	if opts.blend then
		Cam.CamVelocityBlend = opts.blend
	end
	-- Any other camera number, for the length of this run only (T-072): `config =
	-- { CamRollMax = 0, ShakeRotation = Vector3.zero }` is how the zeroed camera is
	-- measured beside the shipped one without editing a file between the two.
	local saved = applyConfig(opts.config)

	local rig = CarCameraController.newRig(view)
	local maxPosStep, maxLookStep, maxRollDeg, maxRollStepDeg = 0, 0, 0, 0
	local maxRenderedRollDeg = 0
	local prevRollDeg = 0
	local prevPos, prevLook = rig.position, rig.lookPoint
	local steps = math.floor(seconds * fps)
	local settled = math.floor(steps * 0.75) -- the jitter numbers ignore the settling in
	local ok, err = pcall(function()
		for i = 1, steps do
			local s = slip
			if opts.sweepSeconds then
				s = slip * math.sin(2 * math.pi * (i * dt) / opts.sweepSeconds)
			end
			-- A FRESH table each frame, because the rig keeps the previous frame's view to
			-- interpolate its sub-steps from: handing it the same table mutated in place
			-- would make that interpolation a no-op and hide what it is there to fix.
			view = {
				position = view.position + view.velocity * dt,
				yaw = yaw,
				velocity = (CFrame.Angles(0, s, 0) * fwd).Unit * speed,
				slip = s,
				speed = speed,
			}
			local cf = CarCameraController._advance(rig, view, dt)
			-- THE ROLL IS `rig.roll`, the one and only roll state: what the camera was
			-- told to apply (T-086). Reading it off the rendered CFrame instead would
			-- add the speed shake's roll kick (`ShakeRotation.Z`), which is applied to
			-- that same CFrame, so `CamRollMax = 0` would report a non-zero "roll".
			local rollDeg = math.deg(rig.roll)
			-- Roll AND shake together, off the rendered CFrame: the number to use for
			-- "how much is the horizon actually moving", not "how big is the roll".
			maxRenderedRollDeg = math.max(
				maxRenderedRollDeg,
				math.abs(math.deg(math.asin(math.clamp(cf.RightVector.Y, -1, 1))))
			)
			if math.abs(rollDeg) > math.abs(maxRollDeg) then
				maxRollDeg = rollDeg -- SIGNED, so the probe says which way it leans
			end
			if i > 1 then
				maxRollStepDeg = math.max(maxRollStepDeg, math.abs(rollDeg - prevRollDeg))
			end
			prevRollDeg = rollDeg
			if i > settled then
				maxPosStep = math.max(maxPosStep, (rig.position - prevPos - view.velocity * dt).Magnitude)
				maxLookStep = math.max(maxLookStep, (rig.lookPoint - prevLook - view.velocity * dt).Magnitude)
			end
			prevPos, prevLook = rig.position, rig.lookPoint
		end
	end)

	Cam.CamVelocityBlend = was
	restoreConfig(saved)
	if not ok then
		return { error = tostring(err) }
	end

	local toCar = rig.position - view.position
	-- Where the lean actually took the target, split into the car's own axes.
	local lean = rig.target - rig.restTarget
	local sFwd, sRight = DriftModel.axes(yaw)
	return {
		slipDeg = opts.slipDeg or 0,
		speed = speed,
		blend = opts.blend or was,
		distance = toCar.Magnitude,
		height = toCar.Y,
		flatDistance = Vector3.new(toCar.X, 0, toCar.Z).Magnitude,
		maxRollDeg = maxRollDeg, -- the furthest the camera was told to roll (T-072,
		-- T-086), SIGNED so it says which way it leans. Exactly 0 with `CamRollMax` at
		-- zero: it is `rig.roll`, the roll alone, with no shake in it
		maxRollStepDeg = maxRollStepDeg, -- the worst single frame of that roll: the proof
		-- that the roll is a lean and not a flick. Also exactly 0 at `CamRollMax = 0`
		maxRenderedRollDeg = maxRenderedRollDeg, -- the roll AND the speed shake's roll
		-- kick together, read off the rendered CFrame (T-086): what the horizon actually
		-- did. Use it for "how much is the picture moving", never for "how big is the
		-- roll". Below `ShakeSpeedStart` there is no shake and it matches |maxRollDeg|
		rollDeg = math.deg(rig.roll), -- where it settled, for a slip held steady
		leanStuds = leanStuds(rig),
		leanSideways = lean:Dot(sRight), -- + is out to the car's right
		leanBackwards = -lean:Dot(sFwd), -- + is further behind the nose
		leanDown = -lean.Y,
		fullLeanStuds = (rig.velTarget - rig.restTarget).Magnitude, -- before the blend
		fov = rig.fov,
		-- Drift left over after the car's own motion is taken out: anything but ~0 means
		-- the camera has not settled, or is jittering.
		maxPosStep = maxPosStep,
		maxLookStep = maxLookStep,
	}
end

-- What the shake actually does to the picture, at a speed (T-072). The only honest unit
-- for it is SCREEN PIXELS, because a rotation of the camera and a sideways shift of it an
-- arm's length behind the car are the same thing to the player: both move the whole image.
-- So everything below is reported in degrees of arc AND in pixels of a 1080-line screen at
-- the FOV the camera is actually running at that speed.
--
-- `opts`: { speed, seconds, fps, viewportY, config }. The car is driven straight, because
-- the shake does not care about the slip and a drift would only add the camera's own
-- movement to what is being measured.
function CarCameraController:DebugShakeProbe(opts)
	opts = opts or {}
	local C = Config.Drift
	local speed = opts.speed or C.TopSpeed
	local fps = math.max(opts.fps or 60, 1)
	local dt = 1 / fps
	local seconds = math.clamp(opts.seconds or 10, 0, 60)
	local viewportY = opts.viewportY or 1080
	local yaw = math.rad(15)

	local saved = applyConfig(opts.config)

	local fwd = DriftModel.axes(yaw)
	local function viewAt(position)
		return { position = position, yaw = yaw, velocity = fwd * speed, slip = 0, speed = speed }
	end
	local view = viewAt(Vector3.new(0, C.RideHeight, 0))
	local rig

	-- The picture's own movement, with the camera's geometry taken out: the angle from the
	-- look axis to a point fixed to the car, which is what the player watches.
	local function aimDeg(cf: CFrame, point: Vector3): Vector2
		local p = cf:PointToObjectSpace(point)
		local depth = math.max(-p.Z, 1e-3)
		return Vector2.new(math.deg(math.atan2(p.X, depth)), math.deg(math.atan2(p.Y, depth)))
	end

	local maxKickDeg, maxKickStuds = 0, 0
	local maxAimStepDeg, meanAimStepDeg, n = 0, 0, 0
	local maxAimDeg = 0
	local prevAim = nil
	local frames = math.floor(seconds * fps)
	-- Wrapped, like DebugProbe's loop, so an error still reaches the restore below and
	-- comes back as `{ error = ... }` rather than a half-measured table (T-084).
	local ok, err = pcall(function()
		rig = CarCameraController.newRig(view)
		for i = 1, frames do
			view = viewAt(view.position + view.velocity * dt)
			local cf = CarCameraController._advance(rig, view, dt)
			maxKickDeg = math.max(maxKickDeg, math.deg(rig.shakeRot.Magnitude))
			maxKickStuds = math.max(maxKickStuds, rig.shakePos.Magnitude)
			-- The car's own point, against the camera: the shake is the only thing moving
			-- it, because a car driven straight sits still on screen once the camera has
			-- settled.
			local aim = aimDeg(cf, view.position)
			if i > fps then -- past the settling
				maxAimDeg = math.max(maxAimDeg, aim.Magnitude)
				if prevAim then
					local stepDeg = (aim - prevAim).Magnitude
					maxAimStepDeg = math.max(maxAimStepDeg, stepDeg)
					meanAimStepDeg += stepDeg
					n += 1
				end
			end
			prevAim = aim
		end
	end)

	restoreConfig(saved)
	if not ok then
		return { error = tostring(err) }
	end

	local pxPerDeg = viewportY / math.max(rig.fov, 1)
	return {
		speed = speed,
		speedFraction = speed / math.max(C.TopSpeed, 1),
		fps = fps,
		fov = rig.fov,
		pxPerDeg = pxPerDeg,
		maxKickDeg = maxKickDeg, -- the biggest rotation kick that survived to a frame
		maxKickPx = maxKickDeg * pxPerDeg,
		maxKickStuds = maxKickStuds, -- and the biggest position kick
		maxAimStepDeg = maxAimStepDeg, -- how far the car moved on screen in one frame
		maxAimStepPx = maxAimStepDeg * pxPerDeg,
		meanAimStepPx = (if n > 0 then meanAimStepDeg / n else 0) * pxPerDeg,
		maxAimDeg = maxAimDeg, -- and how far off centre it ever got
		maxAimPx = maxAimDeg * pxPerDeg,
	}
end

-- What the camera sees of the road ahead (DR-14), measured on the LIVE spline road: a made-up
-- car is driven down the middle of it from `from` to `to` at `speed`, through a throwaway rig
-- and the real `_advance`, and every `every` studs it reports where the camera is and how
-- far along the road the player can see. Run with `config = { RoadLiftShare = 0 }` it is the
-- camera before the lift; `compare = true` runs both and also reports how far apart they
-- ever were on frames where the lift was zero, which is the proof that road with no top
-- ahead is untouched. No Workspace: the road is the curve's own maths, and the car a box.
--
-- `firstSeen` is the nearest the road's centre line (a stud above it) shows past the car's
-- body, and `sightStuds` how far ahead it then stays in view without a break: not hidden by
-- the road itself (a top), the car, or the edge of the frame. It reads the road's own
-- surface only, never the mountain beside it, so it is a top's answer and not a bend's.
-- `opts`: { from, to, speed, fps, every, sightMax, config, compare, profile, carSize }.
function CarCameraController:DebugRoadProbe(opts)
	opts = opts or {}
	local road = DriftController.spline
	-- `profile = { { len, gradeDeg }, ... }` lays a straight test road instead, each leg easing
	-- its grade to `gradeDeg` over `len` studs: how a hilltop sharper than the live run's is
	-- measured. The generator's sharpest is `Config.Spline.MaxGradeRate` (0.0015 a stud).
	if opts.profile then
		local Spline = require(ReplicatedStorage.Shared.Road.Spline)
		road = Spline.new({ x = 0, y = 500, z = 0, yaw = 0 })
		for _, leg in opts.profile do
			local len = leg[1]
			road:append({ len = len, k = { len, 0 }, g = { len, math.tan(math.rad(leg[2])) }, b = { len, 0 } })
		end
	end
	if not road then
		return { error = "no spline road" }
	end
	local C = Config.Drift
	local speed = opts.speed or 110
	local fps = math.max(opts.fps or 60, 1)
	local dt = 1 / fps
	local first = road.firstSample * road.step
	local from = math.max(opts.from or first, first)
	local to = math.min(opts.to or from + 600, road.length - 1)
	local every = math.max(opts.every or 20, 1)
	local sightMax = opts.sightMax or 400

	local function viewAt(s: number): View
		local x, y, z = road:surfaceXYZ(s, 0)
		local yaw = road:yawAt(s)
		local fwd = DriftModel.axes(yaw)
		return {
			position = Vector3.new(x, y + C.RideHeight, z),
			yaw = yaw,
			velocity = fwd * speed + Vector3.yAxis * (road:gradeAt(s) * speed),
			slip = 0,
			speed = speed,
			up = road:normalAt(s, 0),
			road = road,
			along = s,
		}
	end

	-- The ground under a point, off the curve: the road, its runoff, and level past that.
	local function groundAt(p: Vector3, hint: number): (number?, number?)
		local s, d = road:projectFrom(p.X, p.Z, hint)
		if not s or not d then
			return nil, nil
		end
		return road:terrainY(s, d), s
	end

	-- Whether the road's own surface stands between the eye and `p` (at `s` along the road).
	local function hidden(eye: Vector3, p: Vector3, camS: number, s: number): boolean
		for k = 1, 15 do
			local t = k / 16
			local q = eye:Lerp(p, t)
			local gy = groundAt(q, camS + (s - camS) * t)
			if gy and q.Y < gy then
				return true
			end
		end
		return false
	end

	-- The car as a box on the road at `view`, and the screen rectangle it covers: the road
	-- behind that rectangle is hidden by the car (sizes from the live car, else an AE86's).
	local carSize = opts.carSize
	if not carSize then
		local car = DriftController.car
		carSize = if car and car:IsA("Model") then (select(2, car:GetBoundingBox())) else Vector3.new(6.8, 4.4, 14)
	end
	local function toScreen(cf: CFrame, tanHalf: number, p: Vector3): (number?, number?)
		local lp = cf:PointToObjectSpace(p)
		if -lp.Z <= EPS then
			return nil, nil
		end
		-- x as a share of the width (16:9), y of the height, both from the top left
		return 0.5 + 0.5 * (lp.X / -lp.Z) / (tanHalf * 16 / 9), 0.5 - 0.5 * (lp.Y / -lp.Z) / tanHalf
	end
	local function carRect(cf: CFrame, tanHalf: number, view: View)
		local body = CFrame.new(view.position)
			* CFrame.Angles(0, view.yaw, 0)
			* CFrame.Angles(math.atan(road:gradeAt(view.along or 0)), 0, 0)
		local h = carSize * 0.5
		local x0, x1, y0, y1 = math.huge, -math.huge, math.huge, -math.huge
		for _, c in { Vector3.new(1, 1, 1), Vector3.new(1, 1, -1), Vector3.new(1, -1, 1), Vector3.new(1, -1, -1), Vector3.new(-1, 1, 1), Vector3.new(-1, 1, -1), Vector3.new(-1, -1, 1), Vector3.new(-1, -1, -1) } do
			local x, y = toScreen(cf, tanHalf, body * (h * c))
			if x and y then
				x0, x1, y0, y1 = math.min(x0, x), math.max(x1, x), math.min(y0, y), math.max(y1, y)
			end
		end
		return { x0 = x0, x1 = x1, y0 = y0, y1 = y1 }
	end

	-- What becomes of the road's centre line `x` studs ahead of the car (`lift` studs above
	-- it): a screen height, or why it cannot be seen -- "car" (behind the car), "road"
	-- (behind the road itself: a top), "frame" (off the screen), "unlaid".
	local function look(cf: CFrame, tanHalf: number, rect, s0: number, x: number, lift: number): (any, number?)
		local s = s0 + x
		if s > road.length then
			return "unlaid"
		end
		local px, py, pz = road:surfaceXYZ(s, 0)
		local p = Vector3.new(px, py + lift, pz)
		local sx, sy = toScreen(cf, tanHalf, p)
		if not sx or not sy or sy < 0 or sy > 1 or sx < 0 or sx > 1 then
			return "frame"
		end
		local eye = cf.Position
		local camS = road:projectFrom(eye.X, eye.Z, s0 - 40) or (s0 - 40)
		if hidden(eye, p, camS, s) then
			return "road"
		end
		if sx >= rect.x0 and sx <= rect.x1 and sy >= rect.y0 and sy <= rect.y1 then
			return "car", sy
		end
		return math.floor(sy * 1000 + 0.5) / 1000
	end

	-- How far ahead of the car the road (a stud above it) first shows past the car, and how
	-- far from there it stays in sight without a break, and what ends it.
	local function sight(cf: CFrame, fov: number, s0: number, rect): (number?, number, string)
		local tanHalf = math.tan(math.rad(fov) * 0.5)
		local firstSeen = nil
		local x = 4
		while x <= sightMax do
			local got = look(cf, tanHalf, rect, s0, x, 1)
			if type(got) == "number" then
				firstSeen = firstSeen or x
			elseif firstSeen or got ~= "car" then
				return firstSeen, x - 4, got
			end
			x += 4
		end
		return firstSeen, sightMax, "max"
	end

	local function roadOnScreen(cf: CFrame, fov: number, s0: number, x: number, rect): any
		local got = look(cf, math.tan(math.rad(fov) * 0.5), rect, s0, x, 0.5)
		return got
	end

	-- The next top within 200 studs ahead (a high point with lower road after it), and how
	-- many pixels of a 1080-line screen the 60 studs of road past it take up: how well the far
	-- side can be read, not just whether some sliver of it shows. nil with no top ahead.
	local function pastTop(cf: CFrame, fov: number, s0: number, rect): (number?, any)
		local best, bestX = -math.huge, nil
		for x = 0, 200, 4 do
			local s = s0 + x
			if s > road.length then
				break
			end
			local h = road:heightAt(s)
			if h > best then
				best, bestX = h, x
			end
		end
		if not bestX or bestX >= 196 or road:heightAt(s0 + bestX + 60) > best - 0.5 then
			return nil, nil
		end
		local tanHalf = math.tan(math.rad(fov) * 0.5)
		local top = look(cf, tanHalf, rect, s0, bestX, 0.5)
		local past = look(cf, tanHalf, rect, s0, bestX + 60, 0.5)
		if type(top) ~= "number" then
			return bestX, top
		end
		if type(past) ~= "number" then
			return bestX, "past " .. tostring(past)
		end
		return bestX, math.floor((top - past) * 1080 + 0.5)
	end

	local function run(config, against)
		local saved = applyConfig(config)
		local out = {
			samples = {},
			minSight = math.huge,
			maxLift = 0,
			maxLiftStep = 0, -- studs a frame
			maxLiftJerk = 0, -- studs a frame, a frame
			maxEyeJerk = 0,
			maxDiffNoLift = 0,
			framesNoLift = 0,
		}
		local cfs = {}
		local lastLift, lastLiftStep = 0, 0
		local lastEyeY, lastEyeStep = nil, nil
		local ok, err = pcall(function()
			local s = from
			local rig = CarCameraController.newRig(viewAt(s))
			local nextSample = from
			local frame = 0
			while s <= to do
				s += speed * dt
				frame += 1
				local view = viewAt(s)
				local cf = CarCameraController._advance(rig, view, dt)
				cfs[frame] = cf
				out.maxLift = math.max(out.maxLift, rig.lift)
				-- How the lift moves the eye frame to frame, and the change in that: the second
				-- difference is what reads as a bob or a jolt (JitterTests' measure).
				local liftStep = rig.lift - lastLift
				out.maxLiftStep = math.max(out.maxLiftStep, math.abs(liftStep))
				out.maxLiftJerk = math.max(out.maxLiftJerk, math.abs(liftStep - lastLiftStep))
				lastLift, lastLiftStep = rig.lift, liftStep
				-- ...and the same of the eye's whole height, which the road's own crests move too
				local eyeY = cf.Position.Y
				if lastEyeY then
					local eyeStep = eyeY - lastEyeY
					if lastEyeStep then
						out.maxEyeJerk = math.max(out.maxEyeJerk, math.abs(eyeStep - lastEyeStep))
					end
					lastEyeStep = eyeStep
				end
				lastEyeY = eyeY
				if against and against[frame] and rig.lift == 0 then
					local o = against[frame]
					-- the look vectors' difference, not an acos of their dot: a float unit
					-- vector's dot with itself is not exactly 1, and acos turns that into
					-- hundredths of a stud of difference that is not there
					local diff = (cf.Position - o.Position).Magnitude + (cf.LookVector - o.LookVector).Magnitude * 46
					if diff > out.maxDiffNoLift then
						out.maxDiffNoLift, out.maxDiffNoLiftAt = diff, s
					end
					out.framesNoLift += 1
				end
				if s >= nextSample then
					nextSample += every
					local eye = cf.Position
					local roadY = road:heightAt(s)
					local under = groundAt(eye, s - 40)
					local tanHalf = math.tan(math.rad(rig.fov) * 0.5)
					local rect = carRect(cf, tanHalf, view)
					local firstSeen, seen, by = sight(cf, rig.fov, s, rect)
					local topAt, topPx = pastTop(cf, rig.fov, s, rect)
					out.minSight = math.min(out.minSight, seen)
					local lp = cf:PointToObjectSpace(view.position)
					table.insert(out.samples, {
						s = math.floor(s + 0.5),
						gradeDeg = math.floor(math.deg(math.atan(road:gradeAt(s))) * 10 + 0.5) / 10,
						shortfall = math.floor(rig.liftRise * 10 + 0.5) / 10,
						lift = math.floor(rig.lift * 100 + 0.5) / 100,
						aboveCarRoad = math.floor((eye.Y - roadY) * 10 + 0.5) / 10,
						aboveRoadUnder = if under then math.floor((eye.Y - under) * 10 + 0.5) / 10 else nil,
						firstSeen = firstSeen, -- the nearest road showing past the car's roof
						sightStuds = seen, -- how far ahead the road stays in sight from there
						sightEnd = by, -- and what ends it: "road" is a top, "car" the car
						carTopY = math.floor(rect.y0 * 1000 + 0.5) / 1000,
						-- the next top ahead, and the pixels the 60 studs past it take
						topAhead = topAt,
						pastTopPx = topPx,
						pitchDeg = math.floor(math.deg(math.asin(math.clamp(cf.LookVector.Y, -1, 1))) * 10 + 0.5) / 10,
						-- the car's middle as a share of screen height from the top
						carScreenY = math.floor((0.5 - 0.5 * (lp.Y / math.max(-lp.Z, EPS)) / tanHalf) * 1000 + 0.5) / 1000,
						-- the camera's height above the road's surface at the car, square to it:
						-- how high it sits over the slope it is looking down
						clearNormal = math.floor((eye - road:surface(s, 0)):Dot(road:normalAt(s, 0)) * 10 + 0.5) / 10,
						-- where the road's centre line sits on screen this far ahead of the car
						-- (string keys: a bridge drops a table's sparse number keys)
						roadAt = {
							at15 = roadOnScreen(cf, rig.fov, s, 15, rect),
							at30 = roadOnScreen(cf, rig.fov, s, 30, rect),
							at60 = roadOnScreen(cf, rig.fov, s, 60, rect),
							at100 = roadOnScreen(cf, rig.fov, s, 100, rect),
							at200 = roadOnScreen(cf, rig.fov, s, 200, rect),
							at300 = roadOnScreen(cf, rig.fov, s, 300, rect),
						},
					})
				end
			end
		end)
		restoreConfig(saved)
		if not ok then
			return { error = tostring(err) }, cfs
		end
		return out, cfs
	end

	if opts.compare then
		local before, cfs = run({ RoadLiftShare = 0 })
		local after = run(opts.config, cfs)
		return { before = before, after = after }
	end
	return (run(opts.config))
end

-- Drag the pan by a measured number of pixels against a car held at a fixed slip, let go,
-- and report what the view did: the angles reached, the limits holding, how long the
-- return takes and its worst single frame. No car, no Workspace, no waiting, and nothing
-- made up -- it runs the same `_advance` the live camera runs, through the same pan input
-- shape CarInputController hands it.
--
-- `opts`: { dxPx, dyPx, dragSeconds, fps, seconds, slipDeg, speed, yawDeg }. The drag is
-- spread evenly over `dragSeconds`, exactly as a real mouse would deliver it.
function CarCameraController:DebugPanProbe(opts)
	opts = opts or {}
	local C = Config.Drift
	local fps = math.max(opts.fps or 60, 1)
	local dt = 1 / fps
	local seconds = math.clamp(opts.seconds or 8, 0, 60)
	local dragSeconds = math.clamp(opts.dragSeconds or 0.5, dt, seconds)
	local dragFrames = math.max(math.floor(dragSeconds * fps), 1)
	local frames = math.floor(seconds * fps)
	local dxPx, dyPx = opts.dxPx or 0, opts.dyPx or 0
	local slip = math.rad(opts.slipDeg or 0)
	local speed = opts.speed or C.TopSpeed
	local yaw = math.rad(opts.yawDeg or 15)

	local fwd = DriftModel.axes(yaw)
	local function viewAt(position)
		return {
			position = position,
			yaw = yaw,
			velocity = (CFrame.Angles(0, slip, 0) * fwd).Unit * speed,
			slip = slip,
			speed = speed,
		}
	end
	local view = viewAt(Vector3.new(0, C.RideHeight, 0))
	local rig = CarCameraController.newRig(view)
	-- A settling second before the drag, so what follows is the camera at rest and not
	-- the seed working itself out.
	for _ = 1, math.floor(fps) do
		view = viewAt(view.position + view.velocity * dt)
		CarCameraController._advance(rig, view, dt, nil)
	end

	local out = {
		dxPx = dxPx,
		dyPx = dyPx,
		fps = fps,
		dragFrames = dragFrames,
		elevationRest = 0,
		yawAtRelease = 0,
		pitchAtRelease = 0,
		yawPeak = 0, -- the furthest the view actually got, after the easing caught up
		pitchPeak = 0,
		targetYaw = 0,
		targetPitch = 0,
		elevationPeak = 0,
		radiusError = 0, -- the pan must never change how far away the camera is
		maxDragStepDeg = 0,
		returnSeconds = -1, -- until both offsets are inside 0.5 deg
		maxReturnStepDeg = 0, -- worst frame-to-frame movement of the view on the way home
		maxReturnStepStuds = 0, -- the same in studs, the car's own motion taken out
		endYawDeg = 0,
		endPitchDeg = 0,
		-- How far the view moved on each of the first frames of the way home. This is the
		-- proof that the return is not a snap: it has to RAMP, because the applied angle
		-- only ever eases toward the target at `CamPanRate`.
		returnTrace = {},
	}

	local before = rig.position - view.position
	out.elevationRest =
		math.deg(math.atan2(before.Y, Vector3.new(before.X, 0, before.Z).Magnitude))
	local restRadius = before.Magnitude

	local prevYaw, prevPitch = 0, 0
	local prevOffset = before
	local released = -1
	for i = 1, frames do
		local pan = nil
		if i <= dragFrames then
			pan = { held = true, dx = dxPx / dragFrames, dy = dyPx / dragFrames }
		end
		view = viewAt(view.position + view.velocity * dt)
		CarCameraController._advance(rig, view, dt, pan)

		local o = rig.position - view.position
		out.radiusError = math.max(out.radiusError, math.abs(o.Magnitude - restRadius))
		local elevation = math.deg(math.atan2(o.Y, Vector3.new(o.X, 0, o.Z).Magnitude))
		out.elevationPeak = math.max(out.elevationPeak, elevation)
		out.elevationFloor = math.min(out.elevationFloor or elevation, elevation)
		if math.abs(rig.panYaw) > math.abs(math.rad(out.yawPeak)) then
			out.yawPeak = math.deg(rig.panYaw)
		end
		if math.abs(rig.panPitch) > math.abs(math.rad(out.pitchPeak)) then
			out.pitchPeak = math.deg(rig.panPitch)
		end
		out.targetYaw = math.max(out.targetYaw, math.abs(math.deg(rig.panTargetYaw)))
		out.targetPitch = if math.abs(math.deg(rig.panTargetPitch)) > math.abs(out.targetPitch)
			then math.deg(rig.panTargetPitch)
			else out.targetPitch

		local stepDeg = Vector2.new(
			math.deg(wrapPi(rig.panYaw - prevYaw)),
			math.deg(rig.panPitch - prevPitch)
		).Magnitude
		-- The camera's own movement with the car's taken out, so a fast car is not
		-- mistaken for a jumpy view.
		local stepStuds = (o - prevOffset).Magnitude
		if i <= dragFrames then
			out.maxDragStepDeg = math.max(out.maxDragStepDeg, stepDeg)
		else
			if released < 0 then
				released = i
				out.yawAtRelease = math.deg(rig.panYaw)
				out.pitchAtRelease = math.deg(rig.panPitch)
			end
			out.maxReturnStepDeg = math.max(out.maxReturnStepDeg, stepDeg)
			out.maxReturnStepStuds = math.max(out.maxReturnStepStuds, stepStuds)
			if #out.returnTrace < 24 then
				table.insert(out.returnTrace, math.floor(stepDeg * 1000 + 0.5) / 1000)
			end
			if
				out.returnSeconds < 0
				and math.abs(math.deg(rig.panYaw)) < 0.5
				and math.abs(math.deg(rig.panPitch)) < 0.5
			then
				out.returnSeconds = (i - released + 1) * dt
			end
		end
		prevYaw, prevPitch, prevOffset = rig.panYaw, rig.panPitch, o
	end
	out.endYawDeg = math.deg(rig.panYaw)
	out.endPitchDeg = math.deg(rig.panPitch)
	return out
end

-- Watch the LIVE camera for `seconds` and report the worst frame of it: how far the
-- camera and its look point jumped between frames, how far the view turned, and how far
-- off the centre of the screen the car ever got. Studio only, and it yields.
--
-- It also carries the judder figures (T-025), because the real frame clock is the only
-- place they can honestly be taken -- a headless harness has to make its frame times up,
-- and on the clean ones (30, 60, 120 dead steady) every judder in this game measures zero:
--
--   `jumpStuds`    the car's drawn position, frame to frame, with the frame's own length
--                  divided out. Smooth motion on an uneven clock is zero here; a drawing
--                  that quantises to the simulation step is a whole step of it.
--   `shimmerDeg`   the same for the angle from the camera's look axis to the car, which is
--                  what the player actually watches. About 12 screen pixels a degree on a
--                  1080-line display at this game's field of view.
--   `drawnGapStuds` how far the drawn car is from where the simulation has it at that
--                  frame's moment: the proof that none of the above was bought with lag.
function CarCameraController:DebugRecord(seconds: number)
	seconds = math.clamp(seconds or 5, 0, 30)
	local camera = self.camera
	if not camera then
		return { error = "no camera" }
	end
	local out = {
		frames = 0,
		seconds = 0,
		maxPosStep = 0, -- studs the camera moved between two frames, car's own motion included
		maxLookStep = 0,
		maxTurnDeg = 0, -- degrees the view direction turned between two frames
		maxRollDeg = 0, -- the furthest the camera was told to roll (T-072, T-086): the
		-- live rig's own `roll`, with no shake in it, so `CamRollMax` at zero reads 0
		maxRenderedRollDeg = 0, -- the roll AND the speed shake's roll kick together, off
		-- the rendered CFrame (T-086): what the horizon actually did. The number for
		-- "how much is the picture moving", not for "how big is the roll"
		maxScreenOffsetPx = 0,
		maxScreenOffsetFrac = 0, -- of half the screen's smaller side: 1 is the edge
		offScreenFrames = 0,
		minDistance = math.huge,
		maxDistance = 0,
		maxSlipDeg = 0,
		maxSpeed = 0,
		minFov = math.huge,
		maxFov = 0,
		-- the judder figures
		minDt = math.huge,
		maxDt = 0,
		meanDt = 0,
		maxJumpStuds = 0, -- the car's drawn position, frame length divided out
		maxCameraJumpStuds = 0, -- the camera's own
		maxShimmerDeg = 0, -- the car against the camera's look axis
		maxShimmerPx = 0,
		maxDrawnGapStuds = 0,
	}

	-- The previous frame's steps, kept so this frame can be compared with the frame
	-- length taken out: a long frame moving further is not a jump.
	local prevPos, prevLook, prevDir = nil, nil, nil
	local lastCar, lastCarStep, lastDt = nil, nil, nil
	local lastCamStep, lastAngle, lastAngleStep = nil, nil, nil
	local clock = 0
	while clock < seconds do
		local dt = RunService.RenderStepped:Wait()
		clock += dt
		out.frames += 1
		out.seconds = clock
		out.minDt = math.min(out.minDt, dt)
		out.maxDt = math.max(out.maxDt, dt)
		local cam = self.camera
		if not cam then
			break
		end
		local cf = cam.CFrame
		local pos = cf.Position
		local look = pos + cf.LookVector
		local dir = cf.LookVector
		local scale = if lastDt and lastDt > 1e-9 then dt / lastDt else 1
		if prevPos then
			out.maxPosStep = math.max(out.maxPosStep, (pos - prevPos).Magnitude)
			out.maxLookStep = math.max(out.maxLookStep, (look - prevLook).Magnitude)
			out.maxTurnDeg = math.max(out.maxTurnDeg, math.deg(math.acos(math.clamp(dir:Dot(prevDir), -1, 1))))
			local camStep = pos - prevPos
			if lastCamStep then
				out.maxCameraJumpStuds = math.max(out.maxCameraJumpStuds, (camStep - lastCamStep * scale).Magnitude)
			end
			lastCamStep = camStep
		end
		prevPos, prevLook, prevDir = pos, look, dir
		-- The roll off the live rig, which is the only roll state; the CFrame figure
		-- beside it is roll plus the shake's roll kick (T-086).
		out.maxRollDeg = math.max(out.maxRollDeg, math.abs(math.deg(self.rig.roll)))
		out.maxRenderedRollDeg =
			math.max(out.maxRenderedRollDeg, math.abs(math.deg(math.asin(math.clamp(cf.RightVector.Y, -1, 1)))))
		out.minFov = math.min(out.minFov, cam.FieldOfView)
		out.maxFov = math.max(out.maxFov, cam.FieldOfView)

		local state = DriftController:CurrentState()
		local car = DriftController:Car()
		local body = car and car:FindFirstChild(CarModel.BODY_NAME)
		-- Where the car is actually DRAWN, read off the part in the world rather than off
		-- the model: that is what the player is looking at.
		local drawn = if body and body:IsA("BasePart") then body.Position else state and state.position
		if state and drawn then
			local d = (pos - drawn).Magnitude
			out.minDistance = math.min(out.minDistance, d)
			out.maxDistance = math.max(out.maxDistance, d)
			out.maxSlipDeg = math.max(out.maxSlipDeg, math.abs(math.deg(state.slip)))
			out.maxSpeed = math.max(out.maxSpeed, DriftModel.speed(state))
			out.maxDrawnGapStuds = math.max(out.maxDrawnGapStuds, DriftController:DrawnGap())

			if lastCar then
				local carStep = drawn - lastCar
				if lastCarStep then
					out.maxJumpStuds = math.max(out.maxJumpStuds, (carStep - lastCarStep * scale).Magnitude)
				end
				lastCarStep = carStep
			end
			lastCar = drawn

			-- The angle from the camera's own look axis to the car: the shimmer the player
			-- sees, in degrees and then in pixels off this screen.
			local local3 = cf:PointToObjectSpace(drawn)
			local depth = math.max(-local3.Z, 1e-3)
			local angle = Vector2.new(math.deg(math.atan2(local3.X, depth)), math.deg(math.atan2(local3.Y, depth)))
			if lastAngle then
				local angleStep = angle - lastAngle
				if lastAngleStep then
					local shimmer = (angleStep - lastAngleStep * scale).Magnitude
					out.maxShimmerDeg = math.max(out.maxShimmerDeg, shimmer)
					local size = cam.ViewportSize
					if size.Y > 0 and cam.FieldOfView > 0 then
						out.maxShimmerPx = math.max(out.maxShimmerPx, shimmer * size.Y / cam.FieldOfView)
					end
				end
				lastAngleStep = angleStep
			end
			lastAngle = angle

			local point, onScreen = cam:WorldToViewportPoint(drawn)
			local size = cam.ViewportSize
			local centre = Vector2.new(size.X, size.Y) / 2
			local offset = (Vector2.new(point.X, point.Y) - centre).Magnitude
			if point.Z > 0 then
				out.maxScreenOffsetPx = math.max(out.maxScreenOffsetPx, offset)
				out.maxScreenOffsetFrac = math.max(out.maxScreenOffsetFrac, offset / math.min(centre.X, centre.Y))
			end
			if not onScreen then
				out.offScreenFrames += 1
			end
		end
		lastDt = dt
	end
	if out.minDistance == math.huge then
		out.minDistance = 0
	end
	if out.minFov == math.huge then
		out.minFov = 0
	end
	if out.minDt == math.huge then
		out.minDt = 0
	end
	out.meanDt = if out.frames > 0 then out.seconds / out.frames else 0
	return out
end

return CarCameraController
