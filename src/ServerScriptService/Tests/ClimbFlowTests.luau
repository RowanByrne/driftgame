--!nonstrict
-- ClimbFlowTests: a climb that flows (features/climb-flow.md, DR-16). Studio only.
--   require(game.ServerScriptService.Tests.ClimbFlowTests).run()   -- pure maths, a minute or two:
--     from execute_luau, run it in a task.spawn
--   game.ServerStorage.DebugBridge:Invoke("DebugClimbFlowTests", "drive", { seed = ..., from = ..., to = ... })
--     -- IN A PLAYTEST, one player: the real car model down a climb by `RunTests`' autopilot
--
-- `run` checks, on `RangeTests`' road seeds (1 to 16, 50 000 studs, origin 0):
--   * the switch off (`Range.ClimbFlow` false) lays the road main laid before the switch, knot for
--     knot (`TODAY`, fingerprints taken from main by the offline harness; `RoadShapeTests`'
--     fingerprint), so the switch is the only difference;
--   * the road with it on is the same road every time it is laid (a seed is a road);
--   * along the legs that flow (sections `_track` laid with a flowing line), the earthwork it
--     leaves: the share more than 20 studs off the ground, the deepest cut, the highest fill and
--     the longest stretch deeper than 20, against the same legs' road with the switch off; and
--     how often the guard found nothing within its limits (`stats.flowOver`);
--   * the slowest step either way.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Players = game:GetService("Players")

assert(RunService:IsStudio(), "ClimbFlowTests is Studio only")

local Config = require(ReplicatedStorage.Shared.Config)
local Ground = require(ReplicatedStorage.Shared.Road.Ground)

local Tests = {}

local SEEDS = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 } -- `RangeTests`'
local LENGTH = 50000 -- studs
local ORIGIN = { x = 0, y = 0, z = 0, yaw = 0 }
local STEP = 8 -- studs between readings of the ground
-- main's road before the switch (commit 8d9ad0f), the first 20 000 studs of seeds 1 to 4 from
-- the origin, fingerprinted as `RoadShapeTests` does (seed 7 is Studio's recorded drive here,
-- so it is not among them). Taken again with DR-19 (fans only on full hairpins), which changes
-- only the sections' fans and the barriers beside them: the curve, grade, bank and width knots
-- of these four roads are main's to the bit (fingerprinted alone, both ways, in lane 1)
local TODAY_LENGTH = 20000
local TODAY = {
	[1] = "6d5377c752311558",
	[2] = "743fceab244f4816",
	[3] = "007c32ea1ba47890",
	[4] = "0e481ccd31c6deff",
}

local function fmt(x: number, p: number?): string
	return string.format("%." .. tostring(p or 1) .. "f", x)
end

-- Lay one road, noting which sections `_track` laid along a flowing climb leg.
local function lay(seed: number, length: number, flow: boolean)
	local SplineGen = require(ReplicatedStorage.Shared.Road.SplineGen)
	local R = Config.Range
	local was = R.ClimbFlow
	R.ClimbFlow = flow
	local ok, res = pcall(function()
		local gen = SplineGen.new(seed, ORIGIN)
		local flowing = {}
		local track = SplineGen._track
		gen._track = function(self, ...)
			local sec = track(self, ...)
			if sec and self.weave and self.weave.profile and self.leg and self.leg.climb then
				flowing[sec] = true
			end
			return sec
		end
		local spans = {}
		local commit = SplineGen._commit
		gen._commit = function(self, sec)
			local s0 = self.spline.length
			commit(self, sec)
			if flowing[sec] then
				table.insert(spans, { s0, self.spline.length })
			end
		end
		local t0 = os.clock()
		gen:extendTo(length)
		return { gen = gen, spans = spans, ms = (os.clock() - t0) * 1000 }
	end)
	R.ClimbFlow = was
	if not ok then
		error(res, 0)
	end
	return res
end

-- The earthwork along stretches `spans` of a road (all of it if nil).
local function earthwork(gen, spans)
	local sp, f = gen.spline, gen.ground
	local n, over, cut, fill, run, longest = 0, 0, 0, 0, 0, 0
	local function read(s)
		local x, z = sp:planAt(s)
		local off = Ground.h(f, x, z) - sp:heightAt(s)
		n += 1
		cut, fill = math.max(cut, off), math.max(fill, -off)
		if math.abs(off) > 20 then
			over += 1
			run += STEP
			longest = math.max(longest, run)
		else
			run = 0
		end
	end
	if spans then
		for _, span in spans do
			for s = span[1], span[2], STEP do
				read(s)
			end
		end
	else
		for s = 0, sp.length, STEP do
			read(s)
		end
	end
	return { n = n, studs = n * STEP, over = over, cut = cut, fill = fill, longest = longest }
end

-- `RoadShapeTests`' fingerprint of every section's numbers (copied: it keeps it to itself)
local function fingerprint(sections): string
	local h1, h2 = 7, 11
	local function feed(text: string)
		for i = 1, #text do
			local b = string.byte(text, i)
			h1 = (h1 * 131 + b) % 2147483647
			h2 = (h2 * 137 + b) % 2147483629
		end
	end
	local function walkValue(v)
		local t = type(v)
		if t == "number" then
			feed(string.format("%.17g;", v))
		elseif t == "table" then
			local keys = {}
			for k in v do
				table.insert(keys, k)
			end
			table.sort(keys, function(a, b)
				return tostring(a) < tostring(b)
			end)
			feed("{")
			for _, k in keys do
				feed(tostring(k) .. "=")
				walkValue(v[k])
			end
			feed("}")
		else
			feed(tostring(v) .. ";")
		end
	end
	for _, sec in sections do
		walkValue(sec)
	end
	return string.format("%08x%08x", h1, h2)
end

local function suite(check, opts)
	local seeds = (opts and opts.seeds) or SEEDS
	local length = (opts and opts.length) or LENGTH

	-- the switch off is main's road, knot for knot
	do
		local same, n, detail = 0, 0, {}
		for seed, want in TODAY do
			if want ~= "" then
				n += 1
				local got = fingerprint(lay(seed, TODAY_LENGTH, false).gen.sections)
				if got == want then
					same += 1
				else
					table.insert(detail, `seed {seed} {got} (main {want})`)
				end
			end
		end
		check("with the switch off, the road is main's, knot for knot", n > 0 and same == n, `{same} of {n} roads the same` .. (if #detail > 0 then ": " .. table.concat(detail, ", ") else ""))
	end

	-- a seed is a road
	do
		local a = fingerprint(lay(2, 20000, true).gen.sections)
		local b = fingerprint(lay(2, 20000, true).gen.sections)
		check("with the switch on, a seed is the same road every time", a == b, `{a} and {b}`)
	end

	-- the earthwork along the flowing legs, and the slowest step
	local on, off = { studs = 0, over = 0, cut = 0, fill = 0, longest = 0, worstMs = 0, flowOver = 0, legs = 0, stalls = 0 }, { worstMs = 0, stalls = 0, studs = 0, over = 0 }
	local lines = {}
	for _, seed in seeds do
		local a = lay(seed, length, true)
		local b = lay(seed, length, false)
		local e = earthwork(a.gen, a.spans)
		local whole, wholeOff = earthwork(a.gen, nil), earthwork(b.gen, nil)
		on.studs += e.studs
		on.over += e.over
		on.cut = math.max(on.cut, e.cut)
		on.fill = math.max(on.fill, e.fill)
		on.longest = math.max(on.longest, e.longest)
		on.worstMs = math.max(on.worstMs, a.gen.stats.worstMs)
		on.flowOver += a.gen.stats.flowOver
		on.legs += a.gen.stats.flowLegs
		on.stalls += if a.gen.stats.stalled then 1 else 0
		off.worstMs = math.max(off.worstMs, b.gen.stats.worstMs)
		off.stalls += if b.gen.stats.stalled then 1 else 0
		off.studs += wholeOff.studs
		off.over += wholeOff.over
		table.insert(lines, `seed {seed}: {a.gen.stats.flowLegs} legs flow over {fmt(e.studs, 0)} studs, {fmt(100 * e.over / math.max(e.n, 1), 2)}% past 20 off (longest {e.longest}, cut {fmt(e.cut, 0)}, fill {fmt(e.fill, 0)}), past the guard {a.gen.stats.flowOver} | whole road past 20: {fmt(100 * whole.over / math.max(whole.n, 1), 2)}% on, {fmt(100 * wholeOff.over / math.max(wholeOff.n, 1), 2)}% off | worst step {fmt(a.gen.stats.worstMs)} ms on, {fmt(b.gen.stats.worstMs)} off{if a.gen.stats.stalled then " | STALLED on" else ""}{if b.gen.stats.stalled then " | STALLED off" else ""}`)
		task.wait()
	end
	local share = on.over / math.max(on.studs / STEP, 1)
	check("the road on the range never boxes itself in with the switch on", on.stalls == 0, `{on.stalls} of {#seeds} stalled (off: {off.stalls})`)
	check(
		"the flowing legs keep within the earthwork limits: at most 2% more than 20 off the ground",
		share <= 0.02,
		`{fmt(100 * share, 2)}% of {fmt(on.studs, 0)} studs of {on.legs} flowing legs (longest {on.longest}, deepest cut {fmt(on.cut, 0)}, highest fill {fmt(on.fill, 0)}; {on.flowOver} sections past the guard's limits as nothing else was clear)`
	)
	check("the report", true, table.concat(lines, "\n") .. `\nworst step: {fmt(on.worstMs)} ms on, {fmt(off.worstMs)} ms off`)
end

function Tests.run(_, opts)
	local checks = {}
	local function check(name: string, ok: boolean, detail: string?)
		table.insert(checks, { name = name, ok = ok, detail = detail })
	end
	local ok, err = pcall(suite, check, opts)
	if not ok then
		check("the climb flow tests ran", false, tostring(err))
	end
	local passed = true
	for _, c in checks do
		if not c.ok then
			passed = false
		end
	end
	return { passed = passed, checks = checks }
end

-- THE CAR ON A CLIMB, IN A PLAYTEST: the road laid from `opts.seed`, the window moved to the
-- piece at `opts.from` studs, the car put down there and driven by `RunTests`' autopilot (the
-- real model, on the live road's maths) to `opts.to`. Returns the drive's numbers: steps off
-- the tarmac, airborne, touching a wall, speeds, how much of it sideways.
-- Studio only, IN A PLAYTEST: set `Range.ClimbFlow` in the server's own copy of the config, so
-- another suite can be run through the bridge with the switch off and on (`switch(false)`, then
-- the suite, then `switch(true)`). Returns what it was.
function Tests.switch(_, on: boolean): boolean
	local was = Config.Range.ClimbFlow
	Config.Range.ClimbFlow = on
	return was
end

function Tests.drive(_, opts)
	-- (`opts.flow` false: the same seed's road with the switch off, today's, to compare; the switch
	-- is read as each leg is planned, so it stays set for the whole drive)
	local R = Config.Range
	local was = R.ClimbFlow
	if opts.flow ~= nil then
		R.ClimbFlow = opts.flow
	end
	local ok, res = pcall(Tests._drive, opts)
	R.ClimbFlow = was
	if not ok then
		error(res, 0)
	end
	return res
end

function Tests._drive(opts)
	local RoadService = require(ServerScriptService.Services.RoadService)
	local CarService = require(ServerScriptService.Services.CarService)
	local RunTests = require(ServerScriptService.Tests.RunTests)
	local player = assert(Players:GetPlayers()[1], "drive needs a player: start a playtest")
	RoadService:Generate(opts.seed)
	RoadService:DebugClearLimits()
	RoadService:DebugPress(true, player.UserId)
	local gen = RoadService:DebugGenerator()
	local function pieceAt(s: number): number
		local n = gen.first
		while true do
			if n > gen.last then
				gen:extendTo(n)
			end
			local p = gen:piece(n)
			if not p or p.s1 >= s then
				return n
			end
			n += 1
		end
	end
	local n0 = pieceAt(opts.from)
	RoadService:DebugAdvanceTo(n0)
	local pose = gen:poseOn(gen:piece(n0), 0, Config.Drift.RideHeight)
	CarService:DebugBelieve(player.UserId, pose.Position)
	RoadService:DebugTick()
	local n1 = pieceAt(opts.to)
	local r = RunTests:drive({ player = player, pieces = n1, startCFrame = pose, startSpeed = opts.speed or 50 })
	return {
		seed = opts.seed,
		flow = Config.Range.ClimbFlow,
		from = opts.from,
		to = opts.to,
		pieces = { n0, n1, r.reached },
		seconds = r.seconds,
		steps = r.steps,
		offRoad = r.offRoadSteps,
		airborne = r.airSteps,
		wall = r.wallSteps,
		backwards = r.backwardsSteps,
		worstLateral = r.worstLateral,
		speed = { r.minSpeed, r.maxSpeed },
		drifting = r.driftShare,
		stuckSeconds = r.stuckSeconds,
		fell = r.modelFellSteps,
		worstMs = gen.gen.stats.worstMs,
	}
end

return Tests
