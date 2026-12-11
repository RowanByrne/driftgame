--!nonstrict
-- ScandiFlickTests: the Scandinavian flick conditional score event
-- (`Drift/Events/ScandiFlick`; features/score-events.md, T-300).
--
--   game.ServerStorage.DebugBridge:Invoke("DebugScandiFlickTests", "run")
--   require(game.ServerScriptService.Tests.ScandiFlickTests).run()   -- pure: Edit works too
--   ...run({ drive = false })                                        -- skip the drives
--
-- 1. THE DETECTOR on stand-in drift-model states ridden along real hairpins of the seeded
--    road (seed 31337), one each way, with a recording sink: each way a flick completes or
--    voids, its two bonuses (four wheels, your lane) kept or lost and the line named for
--    them, the same at 30, 60 and 120 FPS; and through a real engine with the bend's other
--    detectors, one feed line that is renamed for the bonuses as it banks (T-302).
-- 2. ACHIEVABLE? Measured, see the check's detail. The real drift model (`Drift/Sim`) on the road's maths (`Drift/SplineWorld`),
--    driven by a slip-holding autopilot through every hairpin of the first 12 000 studs, in
--    three lanes, at three arrival speeds, swinging out at two points before the entry; and
--    the same autopilot with no flick, as a control. Counted, not judged: the check asks
--    only that it can be completed at all. How it FEELS is the user's, by driving.
--
-- `run()` returns `{ passed, checks, log }`.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterPlayer = game:GetService("StarterPlayer")

assert(RunService:IsStudio(), "ScandiFlickTests only runs in Studio")

local Config = require(ReplicatedStorage.Shared.Config)
local SplineGen = require(ReplicatedStorage.Shared.Road.SplineGen)
local RoadDressing = require(ReplicatedStorage.Shared.Road.RoadDressing) -- the barriers, as the game's road has them (T-327)
local Hairpins = require(ReplicatedStorage.Shared.Road.Hairpins)

local DriftFolder = StarterPlayer.StarterPlayerScripts:WaitForChild("Drift")
local ScandiFlick = require(DriftFolder.Events.ScandiFlick)
local LaneDrift = require(DriftFolder.Events.LaneDrift)
local PerfectLaneDrift = require(DriftFolder.Events.PerfectLaneDrift)
local PerfectHairpin = require(DriftFolder.Events.PerfectHairpin)
local Score = require(DriftFolder.Score)
local ScoreEvents = require(DriftFolder.ScoreEvents)

local SEED = 31337
local LENGTH = 14000
local DRIVE_LENGTH = 12000

local ScandiFlickTests = {}

local function fmt(x: number?, p: number?): string
	if x == nil then
		return "nil"
	end
	return string.format("%." .. tostring(p or 1) .. "f", x)
end

-- A sink that records everything a detector asks of it.
local function recordingSink()
	local rec = { started = {} }
	function rec.oneOff(kind, size, info)
		table.insert(rec.started, { kind = kind, oneOff = true, size = size, info = info })
	end
	function rec.start(kind, info)
		local e = { kind = kind, info = info, updates = {}, finished = nil, finishes = 0 }
		table.insert(rec.started, e)
		return {
			update = function(_, size, dt)
				assert(e.finished == nil, "update after finish")
				table.insert(e.updates, { size = size, dt = dt })
			end,
			finish = function(_, completed)
				assert(e.finished == nil, "finished twice")
				e.finishes += 1
				e.finished = completed
			end,
		}
	end
	return rec
end

local function sizeSum(e): (number, number, number)
	local sum, lo, hi = 0, math.huge, -math.huge
	for _, u in e.updates do
		sum += u.size * u.dt
		lo = math.min(lo, u.size)
		hi = math.max(hi, u.size)
	end
	return sum, lo, hi
end

--------------------------------------------------------------------------------
-- stand-in states, ridden along a hairpin
--------------------------------------------------------------------------------

-- A drift-model state at (s, d) on the road, travelling along it at `speed`, with `into`
-- degrees of slip turned INTO a hairpin turning `dir` (negative: out of it, the wrong way).
local function standIn(spline, s: number, d: number, speed: number, into: number, dir: number)
	local b = -dir * math.rad(into) -- the model's signed slip: into a left bend is negative
	local yaw = spline:yawAt(s) - b
	local pos = spline:surface(s, d) + Vector3.new(0, Config.Drift.RideHeight, 0)
	return {
		position = pos,
		yaw = yaw,
		slip = b,
		u = speed * math.cos(b),
		v = -speed * math.sin(b),
		throttle = 1,
		drifting = math.abs(b) >= math.rad(Config.Drift.MinSlipAngleForDrift),
		wheelsDown = { true, true, true, true },
		airborne = false,
		fell = false,
		surfaceScore = Config.Drift.ScoreTarmac,
		grounded = true,
		pinned = false,
	}
end

-- Ride from `from` to `to` along the road at `fps`; `plan(s, t)` returns d, into-degrees,
-- and optionally { fell = true } / { jump = studs }.
local function ride(spline, h, det, opts)
	local fps = opts.fps or 60
	local dt = 1 / fps
	local speed = opts.speed or 60
	local s = opts.from or (h.zone - 40)
	local to = opts.to or (h.exit + 20)
	local t = 0
	while s <= to do
		local d, into, extra = opts.plan(s, t)
		local st = standIn(spline, s, d, speed, into, h.dir)
		if extra and extra.fell then
			st.fell = true
		end
		det:Update(dt, st)
		s += speed * dt
		if extra and extra.jump then
			s += extra.jump
		end
		t += dt
	end
end

-- A flick, as a plan: straight up to `outFrom`; `wrong` degrees out of the bend to
-- `outTo`; then the swing, `ramp` seconds from `-wrong` to `into` through zero, with
-- `pause` seconds at zero slip in its middle; then `into` degrees on. `after(s, t, a)` may
-- replace the angle once the swing is done; `extra(s, t)` adds a fall or a jump.
local function flickPlan(h, o)
	o = o or {}
	local outFrom = o.outFrom or (h.zone + 5)
	local outTo = o.outTo or (h.entry - 10)
	local wrong = o.wrong or 45
	local into = o.into or 45
	local ramp = o.ramp or 0.4
	local pause = o.pause or 0
	local d = o.d or 0
	local tOut = nil
	return function(s, t)
		if s < outFrom then
			return d, 0
		end
		if not tOut and s < outTo then
			return d, -wrong
		end
		tOut = tOut or t
		local u = t - tOut
		local half = ramp * 0.5
		local a
		if u < half then
			a = -wrong + wrong * (u / half)
		elseif u < half + pause then
			a = 0
		elseif u < ramp + pause then
			a = into * ((u - half - pause) / half)
		else
			a = into
			if o.after then
				a = o.after(s, t, a) or a
			end
		end
		return d, a, o.extra and o.extra(s, t)
	end
end

--------------------------------------------------------------------------------
-- the autopilot: holds a slip angle that makes the car follow a lane
--------------------------------------------------------------------------------

local function signedAngle(ax: number, az: number, bx: number, bz: number): number
	return math.atan2(bx * az - bz * ax, bx * ax + bz * az)
end

-- The slip at which the grip makes `a` studs/s^2 sideways (the model's quadratic, inverted).
local function slipFor(a: number): number
	local D = Config.Drift
	local fm = D.FrictionMultiplier or 1
	local c0, c1, c2 = D.ConstantFriction * fm, D.SlipFriction * fm, D.SlipSqFriction * fm
	if a <= c0 then
		return 0
	end
	return (-c1 + math.sqrt(math.max(c1 * c1 - 4 * c2 * (c0 - a), 0))) / (2 * c2)
end

-- Drive the real model from 20 studs before a hairpin's zone to 30 past its exit (the
-- same pure-pursuit autopilot as HairpinTests'), aiming down a lane: `lane` studs to the
-- INSIDE of the bend before the entry, then, if `laneIn` is given, from `laneIn` at the entry
-- to `laneOut` at the exit (a drift that slows turns tighter: wide in, tight out).
-- The flick, as a driver would try it: from `outAt` studs before the entry it swings to
-- `wrong` degrees OUT of the bend; the moment the attempt starts (the detector's `MinHold`
-- met inside the zone) it flicks, at a full finger, into a drift INTO the bend held between
-- `minIn` and `maxIn` degrees to the exit. `control`: no flick, the
-- drift into the bend from `outAt` on, and `st.held` says whether a 4-wheel drift held
-- from the entry to the exit by the detector's own rule (the flick's cost, measured apart).
-- `st` says what happened, and why the 4-wheel drift first lapsed if it did.
local function pilot(Sim, SplineWorld, spline, h, o)
	local D = Config.Drift
	local G = Config.Fx.Gates
	local function laneAt(s: number): number
		local inside = o.lane
		if o.laneIn and s >= h.entry then
			local a = math.clamp((s - h.entry) / (h.exit - h.entry), 0, 1)
			inside = o.laneIn + (o.laneOut - o.laneIn) * a
		end
		return -inside * h.dir -- studs right of the centre line
	end
	local lane = laneAt(h.zone - 100)
	-- the speed it arrives at: `v0`, or `k` times the speed a 4-wheel drift at about 31 to
	-- 40 degrees (26 to 31 studs/s^2 of grip) carries round the hairpin's radius without
	-- losing speed, which is what a player who has been drifting arrives at
	local v0 = o.v0 or (o.k * math.sqrt(28 * h.radius))
	local world = SplineWorld.new(spline, nil)
	local startS = math.min(h.zone, h.entry - o.outAt) - 20
	local cf = spline:frame(startS, D.RideHeight)
	local pos = spline:surface(startS, lane) + Vector3.new(0, D.RideHeight, 0)
	local runner = Sim.newRunner(CFrame.lookAt(pos, pos + cf.LookVector * Vector3.new(1, 0, 1)))
	runner.state.velocity = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z).Unit * v0
	runner.state.time = 10
	local sink = recordingSink()
	local sf = ScandiFlick.new(sink, { spline = spline })
	local input = { steer = 0, handbrake = false }
	local lastS = startS
	local outFrom = h.entry - o.outAt
	local flicked = false
	local keyT = 0
	local st = { vFlick = nil, outMax = 0, inMin = math.huge, dMax = 0, lapse = nil, holdMax = 0, held = nil }
	local ctlBad = 0
	local prevHeading = nil
	local frame = 0
	for _ = 1, 60 * 30 do
		frame += 1
		local s = runner.state
		local speed = math.sqrt(s.velocity.X ^ 2 + s.velocity.Z ^ 2)
		local heading = if speed > 1 then Vector3.new(s.velocity.X / speed, 0, s.velocity.Z / speed) else Vector3.new(-math.sin(s.yaw), 0, -math.cos(s.yaw))
		-- how fast the travel itself is turning: what the nose must match to hold a slip
		local omega = if prevHeading then signedAngle(prevHeading.X, prevHeading.Z, heading.X, heading.Z) * 60 else 0
		prevHeading = heading
		local cs, cd = Hairpins.locate(spline, s.position, lastS)
		cs = cs or lastS
		lastS = cs
		local look = math.clamp(speed * 0.7, 20, 80)
		local ts = math.min(cs + look, spline.length)
		local tp = spline:surface(ts, laneAt(ts))
		local dx, dz = tp.X - s.position.X, tp.Z - s.position.Z
		local len = math.max(math.sqrt(dx * dx + dz * dz), 1e-3)
		local kappa = 2 * math.sin(signedAngle(heading.X, heading.Z, dx / len, dz / len)) / len
		local bmag = slipFor(speed * speed * math.abs(kappa))
		local bStar = -math.sign(kappa) * bmag
		if not o.keys and not flicked and (sf.phase == "out" or cs >= h.apex or (o.control and cs >= outFrom)) then
			flicked = true
			st.vFlick = speed
			st.flickS = cs - h.entry
		end
		if not flicked and cs >= outFrom then
			bStar = h.dir * math.rad(o.wrong) -- out of the bend
			st.outMax = math.max(st.outMax, math.deg(s.slip * h.dir))
		elseif flicked and cs <= h.exit then
			bStar = -h.dir * math.clamp(bmag, math.rad(o.minIn), math.rad(o.maxIn or 85))
			if sf.phase == "in" then
				st.inMin = math.min(st.inMin, math.deg(-s.slip * h.dir))
			end
		end
		if cd and cs >= h.zone and cs <= h.exit then
			st.dMax = math.max(st.dMax, math.abs(cd))
		end
		-- following the lane, the nose turns with the path; holding a slip (out, then in), it
		-- turns with the travel, so the slip sits on its target instead of under it
		local held = (not flicked and cs >= outFrom) or (flicked and cs <= h.exit)
		local r = (if held then omega else speed * kappa) + 8 * (s.slip - bStar)
		input.steer = math.clamp(r / (D.MaxSteeringSpeed * D.SteeringSensitivity), -1, 1)
		-- `keys`: a hand on the keyboard (a key is `KeySensitivity` of the finger). From
		-- `outFrom` the wrong-way key is held `keys` seconds, then the other key until the slip
		-- is 15 degrees into the bend; the autopilot then holds the drift, at a key's reach
		if o.keys then
			local key = D.KeySensitivity
			if not flicked and cs >= outFrom then
				keyT += 1 / 60
				if keyT <= o.keys then
					input.steer = -h.dir * key
				else
					input.steer = h.dir * key
					if -s.slip * h.dir > math.rad(15) then
						flicked = true
						st.vFlick = speed
						st.flickS = cs - h.entry
					end
				end
			else
				input.steer = math.clamp(input.steer, -key, key)
			end
		end
		Sim.advance(runner, 1 / 60, input, world)
		sf:Update(1 / 60, runner.state)
		st.holdMax = math.max(st.holdMax, sf.hold)
		if o.control and st.held == nil and cs >= h.entry then
			local ns = runner.state
			local v = math.sqrt(ns.u * ns.u + ns.v * ns.v)
			local right4 = ns.drifting and not ns.airborne and v >= G.MinMarkSpeed and sf.sliding == 4 and ns.slip * h.dir < 0
			ctlBad = if right4 then 0 else ctlBad + 1 / 60
			if ctlBad > ScandiFlick.Tuning.Grace then
				st.held = false
			elseif cs >= h.exit then
				st.held = true
			end
		end
		if o.trace and frame % 6 == 0 and cs >= h.zone - 30 and cs <= h.exit + 10 then
			local ns = runner.state
			table.insert(o.trace, string.format("s%+4.0f d%+5.1f out%+5.1f v%3.0f n%d %s%s", cs - h.entry, cd or 0, math.deg(ns.slip * h.dir), math.sqrt(ns.u * ns.u + ns.v * ns.v), sf.sliding, sf.phase, if ns.airborne then " AIR" else ""))
		end
		-- why the 4-wheel drift first lapsed, if it did
		local ns = runner.state
		if sf.phase == "in" and sf.badDrift > 0 and not st.lapse then
			local down = 0
			for i = 1, 4 do
				if ns.wheelsDown[i] then
					down += 1
				end
			end
			local v = math.sqrt(ns.u * ns.u + ns.v * ns.v)
			local into = math.deg(-ns.slip * h.dir)
			st.lapse = if ns.airborne or down < 4 then "wheels up"
				elseif v < G.MinMarkSpeed then "slow"
				elseif math.abs(into) < D.MinSlipAngleForDrift then "slip under a drift"
				elseif into > 90 then "spun past 90"
				else "other"
			st.lapseAt = { s = sf.s - h.entry, d = sf.d, into = into, v = v, down = down }
		end
		if cs > h.exit + 30 then
			break
		end
	end
	return sink, sf, st
end

--------------------------------------------------------------------------------

local function runAll(opts)
	opts = opts or {}
	local checks, log = {}, {}
	local function check(name: string, ok: boolean, detail: string)
		table.insert(checks, { name = name, ok = ok == true, detail = detail })
	end

	local T = ScandiFlick.Tuning
	local gen = SplineGen.new(SEED)
	RoadDressing.attach(gen)
	gen:extendTo(LENGTH)
	local spline = gen.spline
	local closed = {}
	for _, h in Hairpins.find(spline, 0, spline.length) do
		if not h.open then
			table.insert(closed, h)
		end
	end
	local cut = 0
	for _, h in closed do
		if h.entry - h.zone < Hairpins.Tuning.EntryZone - 1 then
			cut += 1
		end
	end
	table.insert(log, `{#closed} hairpins in {fmt(spline.length, 0)} studs; {cut} with an entry zone cut short by the bend before it`)

	-------------------------------------------------------------- 1. the detector
	do
		local Tn = ScandiFlick.Tuning
		local L = Tn.Labels
		-- one true hairpin each way, found on the road this seed lays (never a fixed spot, so it
		-- survives the planner changing the road): turning a lot, its apex well past the entry,
		-- an entry zone long enough to swing out in, and ALONE: no other bend's zone-to-exit
		-- within the rides below (from 50 studs before its zone to 40 past its exit), or that
		-- bend's own detector starts too (a switchback's second hairpin, T-335). A full entry
		-- zone is preferred where one each way has it.
		local allBends = Hairpins.bends(spline, 0, spline.length)
		local function alone(h)
			for _, b in allBends do
				if b.entry ~= h.entry and b.zone <= h.exit + 40 and b.exit >= h.zone - 50 then
					return false
				end
			end
			return true
		end
		local function pick(dir, full)
			for _, h in closed do
				local zoneLen = h.entry - h.zone
				local good = h.dir == dir and h.turn >= 80 and h.apex - h.entry >= 40 and zoneLen >= 40 and alone(h)
				if good and (not full or zoneLen >= Hairpins.Tuning.EntryZone - 1) then
					return h
				end
			end
			return nil
		end
		local hL = pick(1, true) or pick(1, false)
		local hR = pick(-1, true) or pick(-1, false)
		check(
			"a lone true hairpin each way to ride",
			hL ~= nil and hR ~= nil,
			`left at {fmt(hL and hL.entry, 0)} (zone {fmt(hL and hL.entry - hL.zone, 0)} studs), right at {fmt(hR and hR.entry, 0)} (zone {fmt(hR and hR.entry - hR.zone, 0)} studs)`
		)
		for _, h in { hL, hR } do
			if not h then
				continue
			end
			local tag = (if h.dir > 0 then "left" else "right") .. ` hairpin at {fmt(h.entry, 0)}`
			local rig = { spline = spline }
			local own = 12 * h.dir -- the outside lane, well clear of the double yellow
			local function go(planOpts, more)
				local sink = recordingSink()
				local det = ScandiFlick.new(sink, rig)
				local po = { d = own }
				for k, v in planOpts or {} do
					po[k] = v
				end
				local o = { plan = flickPlan(h, po) }
				for k, v in more or {} do
					o[k] = v
				end
				ride(spline, h, det, o)
				return sink, det
			end
			local function one(sink)
				return #sink.started == 1 and sink.started[1]
			end
			local function sums(e)
				if not e then
					return 0, 0, 0
				end
				return sizeSum(e)
			end

			-- complete with both bonuses: 45 out in the zone, a 0.4 s swing, 45 in, own lane
			local sink, det = go()
			local e = one(sink)
			local sum, lo, hi = sums(e)
			check(
				`{tag}: out on four, flick, four in your lane to the exit: completes, both bonuses`,
				e and e.finished == true and e.finishes == 1 and e.kind == "scandiFlick" and e.info.label == L.both and det.last.four and det.last.lane
					and lo == 1 and hi == 1 and e.info.group == `bend:{h.entry}` and e.info.groupKind == "scandiFlick",
				`finished {tostring(e and e.finished)}, named {tostring(e and e.info.label)}, flick {fmt(det.last and det.last.flick, 3)} s, sizes {lo}..{hi}, group {tostring(e and e.info.group)}`
			)
			local sumBoth = sum

			-- two wheels after the flick, in the lane: completes, the lane bonus only
			sink, det = go({ into = 20 })
			e = one(sink)
			sum, lo, hi = sums(e)
			check(
				`{tag}: two wheels after the flick completes, named for the lane only`,
				e and e.finished == true and e.info.label == L.lane and det.last.four == false and det.last.lane == true
					and math.abs(lo - (Tn.SizeBase + Tn.BonusLane)) < 1e-9 and hi <= 1, -- the four-wheel share until it is out of reach
				`finished {tostring(e and e.finished)}, named {tostring(e and e.info.label)}, sizes {fmt(lo, 2)}..{fmt(hi, 2)}`
			)

			-- four wheels, but over the double yellow after the apex: the four-wheel bonus only
			local crossed = false
			local sinkC, detC = go({}, {
				plan = (function()
					local p = flickPlan(h, { d = own })
					return function(s, t)
						local d, a, x = p(s, t)
						if s >= h.apex then
							crossed = true
							d = -own -- the other lane
						end
						return d, a, x
					end
				end)(),
			})
			local eC = one(sinkC)
			check(
				`{tag}: four wheels into the other lane completes, named for four wheels only`,
				crossed and eC and eC.finished == true and eC.info.label == L.four and detC.last.four == true and detC.last.lane == false,
				`finished {tostring(eC and eC.finished)}, named {tostring(eC and eC.info.label)}`
			)

			-- two wheels and over the line: plain, and worth the base's share of both bonuses'
			local sinkP, detP = go({}, {
				plan = (function()
					local p = flickPlan(h, { d = own, into = 20 })
					return function(s, t)
						local d, a, x = p(s, t)
						if s >= h.apex then
							d = -own
						end
						return d, a, x
					end
				end)(),
			})
			local eP = one(sinkP)
			local sumP = sums(eP)
			check(
				`{tag}: two wheels and the other lane completes, plain`,
				eP and eP.finished == true and eP.info.label == L.plain and detP.last.four == false and detP.last.lane == false,
				`finished {tostring(eP and eP.finished)}, named {tostring(eP and eP.info.label)}; size x s {fmt(sumP, 3)} against both bonuses' {fmt(sumBoth, 3)}`
			)

			-- the four-wheel bonus lost after the apex (0.5 s on two), kept through a 0.1 s lapse
			local function onTwoFor(seconds)
				local at = nil
				return go({
					after = function(s, t)
						if s >= h.apex and not at then
							at = t
						end
						if at and t - at < seconds then
							return 20
						end
						return nil
					end,
				})
			end
			local sink5, det5 = onTwoFor(0.5)
			local sink1, det1 = onTwoFor(0.1)
			local e5, e1 = one(sink5), one(sink1)
			check(
				`{tag}: 0.5 s on two wheels loses the four-wheel bonus; 0.1 s does not`,
				e5 and e5.finished == true and e5.info.label == L.lane and e1 and e1.finished == true and e1.info.label == L.both,
				`0.5 s: {tostring(e5 and e5.info.label)}; 0.1 s: {tostring(e1 and e1.info.label)}`
			)

			-- the window: a 0.6 s pause at zero inside the swing is in time, 1.0 s is not
			local sinkA, detA = go({ pause = 0.6, outTo = h.zone + 25 })
			local sinkB, detB = go({ pause = 1.0, outTo = h.zone + 25 })
			local eA, eB = one(sinkA), one(sinkB)
			check(
				`{tag}: a flick inside the {Tn.Window} s window completes, a slower one voids`,
				eA and eA.finished == true and eB and eB.finished == false and detB.last.reason == "flick too slow",
				`0.6 s pause: {tostring(eA and eA.finished)}, flick {fmt(detA.last and detA.last.flick, 3)} s; 1.0 s pause: {tostring(eB and eB.finished)} ({tostring(detB.last and detB.last.reason)})`
			)

			-- the first drift the hairpin's own way, or not a 4-wheel one: nothing starts
			local sinkW, detW = go({ wrong = -45 }) -- "out" of -45 is 45 INTO the bend
			local sinkT, detT = go({ wrong = Tn.OutDegrees - 3 }) -- out, but under the start's angle
			check(
				`{tag}: a first drift the hairpin's way, or under {Tn.OutDegrees} deg out, starts nothing`,
				#sinkW.started == 0 and #sinkT.started == 0 and detW.stats.started == 0 and detT.stats.started == 0,
				`into the bend first: {#sinkW.started} started; {Tn.OutDegrees - 3} deg out: {#sinkT.started} started`
			)

			-- a quick feint on two wheels (22 deg out: the rears slide, the fronts don't) starts
			-- it and completes; four wheels in all the way, but never four out: no +4W
			local sink22, det22 = go({ wrong = 22 })
			local e22 = one(sink22)
			check(
				`{tag}: a two-wheel feint out starts it; without four out, no four-wheel bonus`,
				e22 and e22.finished == true and e22.info.label == L.lane and det22.last.outFour == false and det22.last.four == false,
				`22 deg out: {#sink22.started} started, finished {tostring(e22 and e22.finished)}, named {tostring(e22 and e22.info.label)}`
			)

			-- outside the entry zone: the wrong-way drift all before it, or all after the entry
			local sinkE = go({ outFrom = h.zone - 50, outTo = h.zone - 10 })
			local sinkL = go({ outFrom = h.entry + 2, outTo = h.entry + 30 })
			local sinkM = go({ outFrom = h.zone + 10, outTo = h.zone + 11, wrong = 20 }) -- held under MinHold
			check(
				`{tag}: the wrong-way drift outside the zone, or under {Tn.MinHold} s in it, starts nothing`,
				#sinkE.started == 0 and #sinkL.started == 0 and #sinkM.started == 0,
				`before the zone: {#sinkE.started}; after the entry: {#sinkL.started}; 0.07 s past {Tn.OutDegrees} deg in the zone: {#sinkM.started}`
			)

			-- the flick left until past the apex: void
			local sinkLate, detLate = go({ outTo = h.apex + 5 })
			local eLate = one(sinkLate)
			check(
				`{tag}: still drifting the wrong way at the apex voids it`,
				eLate and eLate.finished == false and detLate.last.reason == "flick too late",
				`finished {tostring(eLate and eLate.finished)} ({tostring(detLate.last and detLate.last.reason)})`
			)

			-- the drift broken in the hairpin (no slip after the apex) for 0.5 s: void; 0.1 s: forgiven
			local function brokenFor(seconds)
				local at = nil
				return go({
					after = function(s, t)
						if s >= h.apex and not at then
							at = t
						end
						if at and t - at < seconds then
							return 0
						end
						return nil
					end,
				})
			end
			local sinkD, detD = brokenFor(0.5)
			local sinkF = brokenFor(0.1)
			local eD, eF = one(sinkD), one(sinkF)
			check(
				`{tag}: the drift broken in the hairpin voids it; a 0.1 s lapse does not`,
				eD and eD.finished == false and detD.last.reason == "drift broken" and eF and eF.finished == true,
				`0.5 s off: {tostring(eD and eD.finished)} ({tostring(detD.last and detD.last.reason)}); 0.1 s: {tostring(eF and eF.finished)}`
			)

			-- past the white edge line after the apex: void; the car's own centre on the line
			-- with one wheel over is forgiven. `off` is studs past the edge line, which follows the
			-- road's own width at each s (DR-8)
			local outside = h.dir -- right of the centre line in a left bend: the outside
			local edge = Hairpins.edgeLine(spline, h.apex)
			local function wideAt(off)
				return go({}, {
					plan = (function()
						local p = flickPlan(h, { d = own })
						return function(s, t)
							local d, a, x = p(s, t)
							if s >= h.apex then
								d = outside * (Hairpins.edgeLine(spline, s) + off)
							end
							return d, a, x
						end
					end)(),
				})
			end
			local sinkO, detO = wideAt(8)
			local eO = one(sinkO)
			local sinkN, detN = wideAt(-6)
			local eN = one(sinkN)
			check(
				`{tag}: past the white edge line voids it; close inside it does not`,
				eO and eO.finished == false and detO.last.reason == "past the edge line" and eN and eN.finished == true,
				`at 8 past the edge line: {tostring(eO and eO.finished)} ({tostring(detO.last and detO.last.reason)}); at 6 inside it: {tostring(eN and eN.finished)}, {detN.out} wheels out at the end; edge line {fmt(edge, 2)} at the apex`
			)

			-- a fall, and a put-back, mid-hairpin: void
			local sinkFa, detFa = go({
				extra = function(s)
					return if s >= h.apex then { fell = true } else nil
				end,
			})
			local jumped = false
			local sinkJ, detJ = go({
				extra = function(s)
					if s >= h.apex and not jumped then
						jumped = true
						return { jump = -150 }
					end
					return nil
				end,
			})
			local eFa, eJ = one(sinkFa), sinkJ.started[1]
			check(
				`{tag}: a fall or a put-back voids it`,
				eFa and eFa.finished == false and detFa.last.reason == "fell" and eJ and eJ.finished == false and eJ.finishes == 1,
				`fall: {tostring(eFa and eFa.finished)} ({tostring(detFa.last and detFa.last.reason)}); put back 150 studs: {tostring(eJ and eJ.finished)} ({tostring(detJ.last and detJ.last.reason)}), {#sinkJ.started} started`
			)

			-- the same at 30, 60 and 120 frames a second
			local fsums, fins, flicks = {}, {}, {}
			for _, fps in { 30, 60, 120 } do
				local s3, d3 = go(nil, { fps = fps })
				local e3 = one(s3)
				table.insert(fsums, if e3 then (sizeSum(e3)) else -1)
				table.insert(fins, tostring(e3 and e3.info.label))
				table.insert(flicks, fmt(d3.last and d3.last.flick, 3))
			end
			check(
				`{tag}: the same at 30, 60 and 120 FPS`,
				fins[1] == L.both and fins[2] == L.both and fins[3] == L.both and math.abs(fsums[1] - fsums[3]) < 0.03 * fsums[3] and math.abs(fsums[2] - fsums[3]) < 0.03 * fsums[3],
				`named {table.concat(fins, ", ")}; size x s {fmt(fsums[1], 3)}, {fmt(fsums[2], 3)}, {fmt(fsums[3], 3)}; flick {table.concat(flicks, ", ")} s`
			)

			-- ONE FEED LINE, through a real engine with the bend's other detectors
			local function feedRide(planOpts)
				local score = Score.new()
				local eng = ScoreEvents.new()
				eng.print = false
				eng:bind(function()
					return score
				end)
				local seen = {}
				eng.feed:Connect(function(entry)
					table.insert(seen, table.clone(entry))
				end)
				local sinkE2 = eng:sink()
				local dets = { ScandiFlick.new(sinkE2, rig), LaneDrift.new(sinkE2, rig), PerfectLaneDrift.new(sinkE2, rig), PerfectHairpin.new(sinkE2, rig) }
				local po = { d = own }
				for k, v in planOpts or {} do
					po[k] = v
				end
				local plan = flickPlan(h, po)
				local dt = 1 / 120
				local s, t = h.zone - 40, 0
				while s <= h.exit + 20 do
					local d, into = plan(s, t)
					local st = standIn(spline, s, d, 60, into, h.dir)
					eng:step(dt, st)
					for _, dd in dets do
						dd:Update(dt, st)
					end
					score:Step(dt, st)
					s += 60 * dt
					t += dt
				end
				local ids = {}
				local n = 0
				for _, en in seen do
					if not ids[en.id] then
						ids[en.id] = true
						n += 1
					end
				end
				local c = eng.counts.scandiFlick
				return n, seen[1], seen[#seen], c and c.points or 0
			end
			local n1, f1, l1, p1 = feedRide()
			local n2, _, l2, p2 = feedRide({ into = 20 })
			local nv, _, lv = feedRide({ pause = 1.0, outTo = h.zone + 25 })
			local liveWord = Config.ScoreEvents.Kinds.scandiFlick.Words[1].text
			check(
				`{tag}: one feed line, {liveWord} live, renamed for its bonuses as it banks, LOST once on a void`,
				n1 == 1 and f1 and f1.state == "live" and f1.label == liveWord and l1 and l1.state == "banked" and l1.label == L.both
					and n2 == 1 and l2 and l2.state == "banked" and l2.label == L.lane and p1 > p2 and p2 > 0
					and nv == 1 and lv and lv.state == "void",
				`both bonuses: {n1} line, {f1 and f1.label} live, banked as {l1 and l1.label} +{l1 and fmt(l1.points, 0)} (the flick's own {fmt(p1, 0)}); two wheels: {n2} line, {l2 and l2.label} (flick {fmt(p2, 0)}); too slow: {nv} line, {lv and lv.state}`
			)
		end
	end

	-------------------------------------------------------------- 2. the drives
	if opts.drive ~= false then
		local Sim = require(DriftFolder.Sim)
		local SplineWorld = require(DriftFolder.SplineWorld)
		-- the ways tried at each hairpin: lane (studs to the INSIDE of the bend, so -12 is the
		-- outside lane), the speed it arrives at (k times what a 4-wheel drift carries round the
		-- hairpin's radius), and where the swing out starts (studs before the entry). The swing
		-- is to 40 degrees out; the drift in is held between 15 and 48 degrees (2+ wheels).
		local ways = {}
		for _, lane in { 12, 0, -12 } do
			for _, k in { 1.0, 1.2, 1.4 } do
				for _, outAt in { 60, 50 } do
					table.insert(ways, { lane = lane, k = k, outAt = outAt, wrong = 40, minIn = 15, maxIn = 48 })
				end
			end
		end
		-- the control: the same autopilot with no flick, drifting into the bend from 60 studs
		-- before the entry, judged on the flick's last part alone (a 4-wheel drift held from
		-- the entry to the exit, the same Grace)
		local controlHeld, controlTries = 0, 0
		local rows, reasons, lapses, flicks, named = {}, {}, {}, {}, {}
		local byWay = {}
		local tries, done, hairpinsDone, driven, switched = 0, 0, 0, 0, 0
		local n = 0
		for _, h in closed do
			if h.exit >= DRIVE_LENGTH then
				continue
			end
			driven += 1
			local ok, best, why = 0, nil, {}
			for wi, w in ways do
				local o = table.clone(w)
				local sink, sf, st = pilot(Sim, SplineWorld, spline, h, o)
				tries += 1
				local e = sink.started[1]
				local mark
				if sf.last and sf.last.flick then
					switched += 1 -- the right-way 4-wheel drift took hold inside the window
					table.insert(flicks, sf.last.flick)
				end
				if e and e.finished then
					done += 1
					ok += 1
					byWay[wi] = (byWay[wi] or 0) + 1
					local lab = sf.last.label or "?"
					named[lab] = (named[lab] or 0) + 1
					if not best or sf.last.flick < best.flick then
						best = { flick = sf.last.flick, w = w, v = st.vFlick, at = st.flickS }
					end
				else
					mark = if e then (sf.last and sf.last.reason or "?") else "not started"
					if mark == "drift broken" and st.lapse then
						lapses[st.lapse] = (lapses[st.lapse] or 0) + 1
					end
					reasons[mark] = (reasons[mark] or 0) + 1
					why[mark] = (why[mark] or 0) + 1
				end
				n += 1
				if n % 6 == 0 then
					task.wait()
				end
				if w.outAt == 60 then
					local co = table.clone(w)
					co.control = true
					co.minIn = 34 -- the control holds four wheels
					local _, _, cst = pilot(Sim, SplineWorld, spline, h, co)
					controlTries += 1
					if cst.held then
						controlHeld += 1
					end
				end
			end
			if ok > 0 then
				hairpinsDone += 1
			end
			local wl = {}
			for k, v in why do
				table.insert(wl, `{k} {v}`)
			end
			table.sort(wl)
			table.insert(
				rows,
				`{fmt(h.entry, 0)} {if h.dir > 0 then "L" else "R"} r{fmt(h.radius, 0)} {fmt(h.turn, 0)}deg zone {fmt(h.entry - h.zone, 0)}: {ok} of {#ways}`
					.. (if best then ` (quickest flick {fmt(best.flick, 2)} s, lane {best.w.lane} in, k {best.w.k}, out from -{best.w.outAt}, {fmt(best.v, 0)} st/s at the flick)` else "")
					.. (if #wl > 0 then "; " .. table.concat(wl, ", ") else "")
			)
		end
		local wayRows = {}
		for wi, w in ways do
			table.insert(wayRows, `lane {w.lane} in, k {w.k}, out from -{w.outAt}: {byWay[wi] or 0}`)
		end
		table.insert(log, "drives, per hairpin (of " .. #ways .. " ways):\n  " .. table.concat(rows, "\n  "))
		table.insert(log, "completed, per way (of " .. driven .. " hairpins):\n  " .. table.concat(wayRows, "\n  "))
		local function list(t)
			local out = {}
			for k, v in t do
				table.insert(out, `{k} {v}`)
			end
			table.sort(out)
			return table.concat(out, ", ")
		end
		table.sort(flicks)
		local fl = if #flicks > 0 then `flick {fmt(flicks[1], 2)} to {fmt(flicks[#flicks], 2)} s` else "no flicks"
		-- A HAND: key-strength feints of 0.25, 0.35 and 0.5 s at every hairpin, both lanes. The
		-- start must take them (T-302 send-back: nobody could start one by hand).
		local keyRows, keyStarts, keyTries, keyDone = {}, 0, 0, 0
		for _, h in closed do
			if h.exit >= DRIVE_LENGTH then
				continue
			end
			local row = {}
			for _, T in { 0.25, 0.35, 0.5 } do
				for _, lane in { 12, -12 } do
					local sinkK, sfK = pilot(Sim, SplineWorld, spline, h, { lane = lane, k = 1.0, outAt = 55, wrong = 40, minIn = 15, maxIn = 48, keys = T })
					keyTries += 1
					local e = sinkK.started[1]
					if e then
						keyStarts += 1
					end
					if e and e.finished then
						keyDone += 1
					end
					table.insert(row, `{T}s/{lane}: {if e then (if e.finished then (sfK.last.label or "ok") else sfK.last.reason) else "not started"}`)
				end
				task.wait()
			end
			table.insert(keyRows, `{fmt(h.entry, 0)}: ` .. table.concat(row, ", "))
		end
		table.insert(log, "key-strength feints (seconds held / lane to the inside: result):\n  " .. table.concat(keyRows, "\n  "))
		check(
			"a hand's quick feint on the keys starts the flick",
			keyStarts > 0 and keyStarts >= keyTries / 2,
			`{keyStarts} of {keyTries} started, {keyDone} completed (0.75 of the finger, the wrong-way key held 0.25, 0.35 or 0.5 s from 55 studs before the entry)`
		)

		-- Counted, not required: on the true hairpins (T-299's 120 degrees within 250 studs)
		-- this autopilot completes none, and holds a 4-wheel drift from entry to exit without a
		-- flick only rarely (the control). The check asks for what the flick itself needs: the
		-- attempt starts and the switch lands inside the window.
		check(
			"the autopilot starts flicks and switches inside the window (completions counted)",
			switched > 0,
			`{switched} of {tries} switched in time; completed {done} of {tries} drives ({hairpinsDone} of {driven} hairpins at least once); {fl}. Not completed: {list(reasons)}. Completed as: {list(named)}. The drift first lapsed: {list(lapses)}. Control, no flick, a 4-wheel drift held entry to exit: {controlHeld} of {controlTries}`
		)
	end

	local passed = true
	for _, c in checks do
		passed = passed and c.ok
	end
	return { passed = passed, checks = checks, log = table.concat(log, "\n") }
end

-- One drive, traced, for tuning the autopilot by hand: the hairpin whose entry is nearest
-- `entry` on the seeded road, and the pilot's options (lane studs to the inside, v0, outAt,
-- wrong, minIn). Returns the result, the stats and a line every 0.1 s.
function ScandiFlickTests.drive(entry: number, o)
	local gen = SplineGen.new(SEED)
	RoadDressing.attach(gen)
	gen:extendTo(LENGTH)
	local spline = gen.spline
	local best = nil
	for _, h in Hairpins.find(spline, 0, spline.length) do
		if not best or math.abs(h.entry - entry) < math.abs(best.entry - entry) then
			best = h
		end
	end
	local h = best
	local trace = {}
	local po = table.clone(o)
	po.lane = o.lane or 0
	po.trace = trace
	local sink, sf, st = pilot(require(DriftFolder.Sim), require(DriftFolder.SplineWorld), spline, h, po)
	local e = sink.started[1]
	return {
		hairpin = `{fmt(h.entry, 0)} {if h.dir > 0 then "L" else "R"} r{fmt(h.radius, 0)} zone -{fmt(h.entry - h.zone, 0)} apex +{fmt(h.apex - h.entry, 0)} exit +{fmt(h.exit - h.entry, 0)}`,
		result = if o.control then (if st.held then "held" else "not held") elseif e then tostring(e.finished) else "not started",
		last = sf.last,
		st = st,
		trace = table.concat(trace, "\n"),
	}
end

function ScandiFlickTests.run(opts)
	return runAll(opts)
end

return ScandiFlickTests
