--!nonstrict
-- RailCrashTests: a car that hits a crash barrier (a K-rail) crashes off it and is never left
-- in it or on it (DR-10, features/car-edges.md "Crash barriers").
--
--   game.ServerStorage.DebugBridge:Invoke("DebugRailCrashTests", "run")
--   game.ServerStorage.DebugBridge:Invoke("DebugRailCrashTests", "measure")
--
-- Each takes ten seconds to a minute or two: call it from a `task.spawn` and poll.
--
-- The user, DR-10: "its super easy to get stuck on a rail barrier by hitting it. you glitch
-- into it very easily ... you should crash into it with proper physics". So every drive here
-- asks the same two things of the real model (`Drift/Model`) on the real road's rails
-- (`Drift/SplineWorld`, seed 2024's mountain road with its barriers laid by the dressing):
--
--   IS ANY OF THE CAR'S BODY IN THE RAIL? Its true box, outline points every 1.75 studs, past
--   the rail's face on the car's side, within the rail's run; and either end of the run
--   inside the box. Written out here, not asked of the world, so a world wrong about its
--   own rails cannot pass its own test.
--   CAN IT DRIVE AWAY? Three seconds of an autopilot down the road after the crash: it gets
--   somewhere, ends on the road, and nothing of it is left in the rail.
--
-- The drives: HITS at the middle of a run, at 8 to 85 degrees, 40 to 180 studs/s, the nose
-- straight or 40 degrees out either way, the finger still or turning into the rail or away;
-- and ENDS, down the road into a run's start and back up it into a run's end, overlapping
-- the rail's line by half a stud to most of the car.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterPlayer = game:GetService("StarterPlayer")

assert(RunService:IsStudio(), "RailCrashTests only runs in Studio")

local Config = require(ReplicatedStorage.Shared.Config)
local SplineGen = require(ReplicatedStorage.Shared.Road.SplineGen)
local RoadDressing = require(ReplicatedStorage.Shared.Road.RoadDressing) -- the barriers, as the game's road has them (T-327)

local DriftFolder = StarterPlayer.StarterPlayerScripts:WaitForChild("Drift")

local Tests = {}

local SEED = 2024 -- SplineWorldTests' road: K-rails on banked bends early on
local RAILS = 4 -- the first runs longer than `MIN_RUN`, either side
local MIN_RUN = 120
local IN_RAIL = 0.25 -- studs: deeper than this is in the rail (the push holds a car 0.05 off)
local AWAY_SECONDS = 3
-- studs/s the car must be doing once it has driven off, if still by the rail. A car the rail
-- holds crawls under the pin's `UnstickSpeed` (5); one driving off from a dead stop after a
-- head-on crash is past this within the three seconds
local AWAY_SPEED = 10
local NEAR = 2 -- studs from the rail's face that is still by it

local function fmt(x: number, p: number?): string
	return string.format("%." .. tostring(p or 2) .. "f", x)
end

local function dir(yaw: number): Vector3
	return Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))
end

-- The grids. `run` drives the small one; `measure` the full one.
local GRIDS = {
	small = {
		theta = { 10, 30, 60, 85 },
		speed = { 60, 140, 180 },
		slip = { 0, -40 }, -- degrees the nose is turned from the travel; - is a drift, the tail out toward the rail
		steer = { 0, 1.5 }, -- rad/s, turning into the rail
		endSpeed = { 40, 120 },
		overlap = { 1, 3.5 },
		endAngle = { 0, 6 },
	},
	full = {
		theta = { 8, 15, 25, 40, 60, 85 },
		speed = { 40, 90, 140, 180 },
		slip = { 0, 40, -40 },
		steer = { 0, 1.5, -1.5 },
		endSpeed = { 30, 70, 120 },
		overlap = { 0.5, 1, 2, 3.5, 5.5 },
		endAngle = { 0, 6 },
	},
}

-- `folder`: a freshly cloned `Drift` folder, so an edit session measures the code as it is now
-- (Studio caches a module's result for the whole session); nil in a playtest.
local function setup(folder: Instance?)
	local from = folder or DriftFolder
	local env = {
		Model = require(from.Model),
		SplineWorld = require(from.SplineWorld),
		D = Config.Drift,
		T = Config.Spline.Terrain,
	}
	local D = env.D
	env.rateK = D.MaxSteeringSpeed * D.SteeringSensitivity * (if D.InvertSteering then 1 else -1)
	local gen = SplineGen.new(SEED)
	RoadDressing.attach(gen)
	gen:extendTo(8300)
	env.sp = gen.spline
	env.rails = {}
	for _, side in { 1, -1 } do
		local runs = env.sp:kRailsIn(300, 8000, side)
		for i = 1, #runs, 2 do
			if runs[i + 1] - runs[i] > MIN_RUN and #env.rails < RAILS then
				table.insert(env.rails, { a = runs[i], b = runs[i + 1], side = side })
			end
		end
	end
	-- the true box's outline: each long side every quarter of the half length, each end in
	-- quarters of the width
	local outline = {}
	for i = 0, 8 do
		table.insert(outline, { 1, -1 + i * 0.25 })
		table.insert(outline, { -1, -1 + i * 0.25 })
	end
	for _, u in { -0.5, 0, 0.5 } do
		table.insert(outline, { u, 1 })
		table.insert(outline, { u, -1 })
	end
	env.outline = outline
	return env
end

-- How far the car is in `rail`: the deepest outline point past the face on the car's side of
-- it (within the run), and the deepest either end of the run is inside the car's box. Studs;
-- negative is clear.
local function inRail(env, st, rail, sHint: number): (number, number)
	local sp, railT = env.sp, env.T.KRailThickness
	local D = env.D
	local side = rail.side
	local bw, bl = D.BodyWidth * 0.5, D.BodyLength * 0.5
	local fwd, right = env.Model.axes(st.yaw)
	-- (the tarmac's edge, and so the rail's face, where each is read: the width varies, DR-8)
	local sc, dc = sp:projectFrom(st.position.X, st.position.Z, sHint)
	local roadSide = not dc or dc * side < sp:halfAt(sc or sHint, side) + railT * 0.5
	-- a car whose wheels are over the rail's top is over it, not in it
	local function below(s: number): boolean
		return st.position.Y - D.RideHeight < sp:terrainY(s, side * sp:halfAt(s, side)) + env.T.KRailHeight
	end
	local worst = -math.huge
	for _, p in env.outline do
		local q = st.position + right * (bw * p[1]) + fwd * (bl * p[2])
		local s, d = sp:projectFrom(q.X, q.Z, sHint)
		if s and d and d * side > 0 and s >= rail.a and s <= rail.b and below(s) then
			local half = sp:halfAt(s, side)
			local depth = if roadSide then d * side - half else half + railT - d * side
			-- a car far out past the rail (off the road somewhere else) is not in it
			if roadSide or d * side < half + railT + 20 then
				worst = math.max(worst, depth)
			end
		end
	end
	local endIn = -math.huge
	for _, sEnd in { rail.a, rail.b } do
		for _, dd in (if below(sEnd) then { 0, railT * 0.5, railT } else {}) do
			local x, _, z = sp:surfaceXYZ(sEnd, side * (sp:halfAt(sEnd, side) + dd))
			local rel = Vector3.new(x - st.position.X, 0, z - st.position.Z)
			endIn = math.max(endIn, math.min(bw - math.abs(rel:Dot(right)), bl - math.abs(rel:Dot(fwd))))
		end
	end
	return worst, endIn
end

-- A player driving off after the crash: the nose turned toward the middle of the road 30 studs
-- on, as hard as the finger allows while it is far off, and the car driven there; or, from
-- behind the rail, on along behind it, as a player would (there is no reverse). (RunTests'
-- autopilot steers by the travel and gently at a crawl: it is for driving, not for getting a
-- car stopped facing the rail going again.)
local function driveOff(env, st, sHint: number, rail)
	local sp = env.sp
	local sc, dc = sp:projectFrom(st.position.X, st.position.Z, sHint)
	local across = 0
	local railT = env.T.KRailThickness
	local half = sp:halfAt(sc or sHint, rail.side)
	if dc and dc * rail.side > half + railT * 0.5 then
		-- behind it: on along a line clear of it, not into its end
		across = rail.side * math.max(dc * rail.side, half + railT + env.D.BodyWidth * 0.5 + 1)
	end
	local sAim = math.min(sHint + 30, sp.length)
	local cx, cz = sp:planAt(sAim)
	local yawAim = sp:yawAt(sAim)
	local tx, tz = cx + across * math.cos(yawAim), cz - across * math.sin(yawAim)
	local nose = dir(st.yaw)
	local dx, dz = tx - st.position.X, tz - st.position.Z
	local len = math.sqrt(dx * dx + dz * dz)
	if len < 1e-3 then
		return { steer = 0, handbrake = false }
	end
	local alpha = math.atan2((dx / len) * nose.Z - (dz / len) * nose.X, (dx / len) * nose.X + (dz / len) * nose.Z)
	return { steer = math.clamp(3 * alpha / env.rateK, -1, 1), handbrake = false }
end

-- One drive: from (s0, d0) travelling along `velYaw` at `v`, the nose at `noseYaw`, the finger
-- turning the car `rate` rad/s (+ is into the rail) for `seconds`; then, with `away`, driven
-- off (`driveOff`) for `AWAY_SECONDS`.
local function drive(env, rail, s0: number, d0: number, velYaw: number, noseYaw: number, v: number, rate: number, seconds: number, away: boolean)
	local sp, D, Model = env.sp, env.D, env.Model
	local side = rail.side
	local world = env.SplineWorld.new(sp, nil)
	local x, y, z = sp:surfaceXYZ(s0, d0)
	local st = Model.new(CFrame.new(x, y + D.RideHeight, z) * CFrame.Angles(0, noseYaw, 0))
	st.velocity = dir(velYaw) * v
	st.time = 10
	local input = { steer = math.clamp(-side * rate / env.rateK, -1, 1), handbrake = false }
	local r = { worst = -math.huge, endIn = -math.huge, inSteps = 0, walls = 0, hitAt = nil, before = 0, after = nil, outAfter = nil, lift = 0, far = nil, through = false }
	local sHint = s0
	local dt = D.FixedStep
	local function observe(i: number)
		local s, dc = sp:projectFrom(st.position.X, st.position.Z, sHint)
		if s then
			sHint = s
		end
		local w, e = inRail(env, st, rail, sHint)
		-- THROUGH: the car's middle crossed the rail's line alongside the run, either way. Gone
		-- round an end, or off the road where no rail stands, is not through it.
		if s and dc and s >= rail.a and s <= rail.b then
			local far = dc * side > sp:halfAt(s, side) + env.T.KRailThickness * 0.5
			if r.far ~= nil and r.far ~= far then
				r.through = true
			end
			r.far = far
		end
		r.worst = math.max(r.worst, w)
		r.endIn = math.max(r.endIn, e)
		if w > IN_RAIL or e > IN_RAIL then
			r.inSteps += 1
		end
		if st.wallHit then
			r.walls += 1
		end
		-- the crash: the speed just before the first wall and a quarter second after it, and
		-- a tenth of a second after it how fast the car is moving away from the rail (+) or
		-- into it (-)
		if st.wallHit and not r.hitAt then
			r.hitAt = i
		end
		if r.hitAt and i == r.hitAt + math.floor(0.1 / dt) then
			local yawS = sp:yawAt(sHint)
			r.outAfter = -side * (st.velocity.X * math.cos(yawS) - st.velocity.Z * math.sin(yawS))
		end
		if r.hitAt and i == r.hitAt + math.floor(0.25 / dt) then
			r.after = Vector3.new(st.velocity.X, 0, st.velocity.Z).Magnitude
		end
		-- how far the crash threw the body up off its ride height, in the second after it, while
		-- it is by the rail (not over a drop it has gone off since)
		if r.hitAt and i <= r.hitAt + math.floor(1 / dt) and st.groundY and w > -NEAR then
			r.lift = math.max(r.lift, st.position.Y - st.groundY - D.RideHeight)
		end
	end
	local steps = math.floor(seconds / dt)
	for i = 1, steps do
		if not r.hitAt then
			r.before = Vector3.new(st.velocity.X, 0, st.velocity.Z).Magnitude
		end
		Model.step(st, input, dt, world)
		observe(i)
	end
	if away then
		local sStart = sHint
		for i = 1, math.floor(AWAY_SECONDS / dt) do
			Model.step(st, driveOff(env, st, sHint, rail), dt, world)
			observe(steps + i)
		end
		local _, dEnd = sp:projectFrom(st.position.X, st.position.Z, sHint)
		local w, e = inRail(env, st, rail, sHint)
		r.progress = sHint - sStart
		r.endD = (dEnd or math.huge) * side
		r.endSpeed = Vector3.new(st.velocity.X, 0, st.velocity.Z).Magnitude
		-- STUCK is the rail's doing: still in it, through it, or still against it and not going.
		-- A car the driver ran off the road somewhere else, or spun to a halt out on the grass,
		-- is not the rail's.
		r.stuck = w > IN_RAIL or e > IN_RAIL or r.through == true or (w > -NEAR and r.endSpeed < AWAY_SPEED)
	end
	return r
end

-- Every drive of a grid, with what each found. `rows` lists the ones in the rail or stuck.
local function sweepGrid(env, grid, families: { [string]: boolean })
	local D = env.D
	local bw = D.BodyWidth * 0.5
	local out = { runs = 0, inRail = 0, stuck = 0, worst = -math.huge, endIn = -math.huge, lift = 0, rows = {}, hits = {} }
	-- yields a few times a second of work, not once a drive: an unfocused Studio can resume a
	-- wait as seldom as a couple of times a second
	local lastYield = os.clock()
	local function record(label: string, r)
		out.runs += 1
		out.worst = math.max(out.worst, r.worst)
		out.endIn = math.max(out.endIn, r.endIn)
		if r.lift > out.lift then
			out.lift, out.liftAt = r.lift, label
		end
		local bad = r.worst > IN_RAIL or r.endIn > IN_RAIL
		if bad then
			out.inRail += 1
		end
		if r.stuck then
			out.stuck += 1
		end
		if bad or r.stuck then
			table.insert(out.rows, string.format("%s: in %s, end in %s (%d steps), %d wall steps%s",
				label, fmt(r.worst), fmt(r.endIn), r.inSteps, r.walls, if r.progress then string.format("; away: %s studs on, d %s, %s studs/s%s", fmt(r.progress, 0), fmt(r.endD, 1), fmt(r.endSpeed, 0), if r.stuck then ", STUCK" else "") else ""))
		end
		if os.clock() - lastYield > 0.2 then
			task.wait()
			lastYield = os.clock()
		end
	end
	for ri, rail in env.rails do
		local side = rail.side
		if families.hit then
			local sAt = (rail.a + rail.b) * 0.5
			local roadYaw = env.sp:yawAt(sAt)
			for _, theta in grid.theta do
				for _, v in grid.speed do
					for _, slip in grid.slip do
						for _, rate in grid.steer do
							local velYaw = roadYaw - side * math.rad(theta)
							-- far enough out to be at full speed, near enough to hit at `sAt`
							local gap = 2 + v * math.sin(math.rad(theta)) * 0.25
							local back = (gap + 1) / math.max(math.tan(math.rad(theta)), 0.05)
							local s0 = math.max(rail.a + 2, sAt - back)
							local r = drive(env, rail, s0, side * (env.sp:halfAt(sAt, side) - bw - 1 - gap), velYaw, velYaw - side * math.rad(slip), v, rate, 2.5, true)
							r.label = string.format("hit rail %d, %d deg, %d studs/s, nose %+d, turning %+.1f", ri, theta, v, slip, rate)
							table.insert(out.hits, { theta = theta, v = v, slip = slip, rate = rate, r = r })
							record(r.label, r)
						end
					end
				end
			end
		end
		if families.ends then
			for _, v in grid.endSpeed do
				for _, overlap in grid.overlap do
					for _, ang in grid.endAngle do
						-- down the road into the run's start
						local s0 = rail.a - 30
						local yaw0 = env.sp:yawAt(s0) - side * math.rad(ang)
						local r = drive(env, rail, s0, side * (env.sp:halfAt(rail.a, side) - bw + overlap), yaw0, yaw0, v, 0, 1.5, true)
						record(string.format("start of rail %d, %d studs/s, %s over its line, %d deg", ri, v, fmt(overlap, 1), ang), r)
						-- back up the road into the run's end
						local s1 = rail.b + 30
						local yaw1 = env.sp:yawAt(s1) + math.pi + side * math.rad(ang)
						local r2 = drive(env, rail, s1, side * (env.sp:halfAt(rail.b, side) - bw + overlap), yaw1, yaw1, v, 0, 1.5, true)
						record(string.format("end of rail %d (driven backwards up the road), %d studs/s, %s over its line, %d deg", ri, v, fmt(overlap, 1), ang), r2)
					end
				end
			end
		end
	end
	table.sort(out.rows)
	return out
end

-- The full grid: what every drive found, for the record.
function Tests.measure(_self, folder, families)
	if _self ~= Tests then
		folder, families = _self, folder
	end
	local env = setup(folder)
	local t0 = os.clock()
	local res = sweepGrid(env, GRIDS.full, families or { hit = true, ends = true })
	local rows = {}
	for i = 1, math.min(#res.rows, 80) do
		rows[i] = res.rows[i]
	end
	return {
		runs = res.runs,
		inRail = res.inRail,
		stuck = res.stuck,
		worst = res.worst,
		endIn = res.endIn,
		lift = res.lift,
		liftAt = res.liftAt,
		rails = #env.rails,
		seconds = os.clock() - t0,
		rows = rows,
		nrows = #res.rows,
	}
end

function Tests.run(_self, folder)
	if _self ~= Tests then
		folder = _self
	end
	local checks = {}
	local function check(name: string, ok: boolean, detail: string?)
		table.insert(checks, { name = name, ok = ok == true, detail = detail })
	end
	local env = setup(folder)
	local D = env.D
	check("the road has K-rails to drive at", #env.rails == RAILS, `{#env.rails} runs of {MIN_RUN} studs or more, seed {SEED}`)

	local res = sweepGrid(env, GRIDS.small, { hit = true, ends = true })
	local function sample()
		local list = {}
		for i = 1, math.min(#res.rows, 6) do
			list[i] = res.rows[i]
		end
		return table.concat(list, "; ")
	end
	check(
		"a hit at any angle and speed never leaves the car in the rail",
		res.inRail == 0,
		`{res.runs} drives: {res.inRail} with the car in a rail (deepest {fmt(res.worst)} studs past its face, an end {fmt(res.endIn)} studs inside the car; the hardest crash lifted it {fmt(res.lift)} studs off its ride height){if res.inRail > 0 then ": " .. sample() else ""}`
	)
	check(
		"after every hit the car drives away",
		res.stuck == 0,
		`{res.runs} drives, {res.stuck} stuck ({AWAY_SECONDS} s after the crash still in the rail, through it, or within {NEAR} studs of it slower than {AWAY_SPEED} studs/s){if res.stuck > 0 then ": " .. sample() else ""}`
	)

	-- THE CRASH ITSELF, on the first rail: a hard hit bounces off and costs speed; a graze
	-- slides along and keeps nearly all of it
	local rail = env.rails[1]
	local side = rail.side
	local sAt = (rail.a + rail.b) * 0.5
	local roadYaw = env.sp:yawAt(sAt)
	local bw = D.BodyWidth * 0.5
	local function hit(theta: number, v: number)
		local velYaw = roadYaw - side * math.rad(theta)
		local gap = 2 + v * math.sin(math.rad(theta)) * 0.25
		local back = (gap + 1) / math.max(math.tan(math.rad(theta)), 0.05)
		return drive(env, rail, math.max(rail.a + 2, sAt - back), side * (env.sp:halfAt(sAt, side) - bw - 1 - gap), velYaw, velYaw, v, 0, 1, false)
	end
	local hard, graze = hit(85, 140), hit(8, 140)
	check(
		"a hard hit bounces the car off the rail and costs it speed",
		hard.hitAt ~= nil and (hard.outAfter or 0) > 5 and (hard.after or math.huge) < hard.before * 0.5,
		`square on at {fmt(hard.before, 0)} studs/s: a tenth of a second later {fmt(hard.outAfter or 0, 1)} studs/s away from the rail, a quarter second later {fmt(hard.after or -1, 0)} studs/s in all`
	)
	check(
		"a graze slides along the rail and keeps its speed",
		graze.hitAt ~= nil and (graze.after or 0) > graze.before * 0.8 and math.abs(graze.outAfter or 0) < 8,
		`8 degrees at {fmt(graze.before, 0)} studs/s: a tenth of a second later {fmt(graze.outAfter or 0, 1)} studs/s away from the rail, a quarter second later {fmt(graze.after or -1, 0)} studs/s in all`
	)

	local passed = true
	for _, c in checks do
		passed = passed and c.ok
	end
	return { passed = passed, total = #checks, checks = checks }
end

return Tests
