--!strict
--!native
-- SplineGen: chooses the spline road, one section at a time, from a seed
-- (features/spline-road.md, T-132). Pure maths: no instances.
--
-- A SECTION is one decision: a bend (a radius, a direction, how far it turns) or a
-- straight, with the grade and bank that go with it. It eases in from whatever curvature
-- the road had, holds, and hands its curvature on to the next section, so there is never
-- a kink. What it emits is a `Spline.Section`: a few knots, which is also exactly what is
-- sent to clients, who replay them through `Spline.append` and so draw the same road
-- without ever making a choice of their own.
--
-- THE RULES IT KEEPS, each by construction or by a check before a section is accepted:
--   * no bend tighter than `MinRadius`, no easing faster than `MaxCurvatureRate`
--   * no grade past `MaxGrade` or changing faster than `MaxGradeRate`; height following the
--     mountain (`_followGrade`)
--   * no bank past `MaxBank` or changing faster than `MaxBankRate`
--   * NO CROSSING: every point of a new section keeps `clearance` from every point of
--     road that is not its neighbour along the curve -- including road a long way behind
--   * NO TRAPS: a section is accepted only if the road could straighten up after it and
--     run `EscapeLength` clear. If nothing random passes, that escape IS the next section,
--     and it was checked when the section before it was accepted.
--
-- THE MOUNTAINSIDE (features/mountain-road.md, T-140) is chosen for each section once its
-- curve is accepted, from a random stream of its own so it never changes which curves are
-- tried: the runoff either side, the edge each side ends in, and any K-rails. The mountain
-- follows the heading against the fall line: it is on the side the uphill direction is on,
-- and changes only where the road turns back through a hairpin (T-166, below).
-- Clearance (`limits`) is wide enough for the widest runoff and an
-- edge either side, whatever is chosen.
--
-- THE MOUNTAIN RANGE (features/mountain-range.md, T-238; the only road since T-247,
-- features/legacy-removal.md). Every road is cut into the range (`Road/Ground`): its height
-- follows the mountain (`_followGrade`), and it is laid to a PLAN toward the pass ahead
-- (`_planRange`): legs across the face, each a stretch of random sections that keep within
-- `LegHeadingLimit` of the heading the mountain gives (`_slopeAim`), joined by planned
-- hairpins. A planned turn is built to land exactly on the heading it is for, and is checked
-- for crossings and its escape like any other section; refused, the stretch before it runs
-- on `RetryAfter` and it is tried again. `fall` (the uphill heading) is the old fall line:
-- the range's way on is down it, and the edges' sides are read against it.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Spline = require(script.Parent.Spline)
local SplineTurnFit = require(script.Parent.SplineTurnFit)
local Ground = require(script.Parent.Ground)
local Range = require(script.Parent.Range)
local Seed7Drive = require(script.Parent.Seed7Drive)
local ContourRoute = require(script.Parent.SplineContourRoute)
local Gorge = require(script.Parent.SplineContourGorge)
local Traverse = require(script.Parent.SplineContourTraverse)
local TightHairpin = require(script.Parent.TightHairpin)
local Straights = require(script.Parent.SplineStraights)
local ClimbFlow = require(script.Parent.SplineClimbFlow)

local SplineGen = {}
SplineGen.__index = SplineGen

export type Stats = {
	sections: number,
	tries: number, -- candidates built
	rejectedCrowded: number,
	rejectedHeading: number,
	escapes: number, -- times nothing random passed and the escape was laid
	cornered: number, -- escapes whose own escape was not clear
	stalled: boolean,
	kinds: { [string]: number },
	worstMs: number,
	totalMs: number,
	-- the plan (T-166)
	legs: number,
	turnarounds: number,
	straightens: number,
	hillChecked: number,
	hillRejected: number,
	hillRelaxed: number,
	hillTurns: number,
	turnsRefused: number, -- a planned turn that would have crowded old road, run on and retried
	cliffSwaps: number, -- times the mountain changed sides
	tight: number, -- tight cliff edges laid: gravel and a rail at the lip (T-181)
	carved: number, -- bends whose inside rock face was carved to the tarmac's edge (T-182)
	offGround: number, -- a ground run: candidates passed over for leaving the road off h (T-226)
	offGroundLaid: number, -- ...and sections laid off it all the same, none following it
	follows: number, -- on the range: sections laid by `_follow`, the bend that best follows h (T-242)
	traverses: number, -- preemptive turns away from a forecast cut or fill
	tracked: number, -- sections laid along a descent's leg (T-326)
	tightHairpins: number, -- tight hairpins laid in place of a descent's hairpin (T-333)
	tightRefused: number, -- ...and ones tried that did not fit (gentle face, off h, crowded)
	tightWhy: { [string]: number }, -- why, by reason
	tightTurns: { number }, -- degrees each turnaround tried asked for (a half turn is 180)
	tightNotes: { string }, -- what refused each one that got as far as the mountain
	-- ONE LONG STRAIGHT A CLIMB OR DESCENT (`Range.StraightCap`, features/road-shape.md)
	straights: number, -- long straights counted
	guarded: number, -- sections chosen while the road was held to its allowed straights
	guardFallbacks: number, -- ...of which one that does not fit (`Straights.fits`), as nothing that did was clear
	-- A CLIMB THAT FLOWS (`Range.ClimbFlow`, DR-16)
	flowLegs: number, -- climb legs given a flowing line
	flowOver: number, -- sections laid past the earthwork guard's limits, as nothing else was clear
}

-- One step of the plan: a STRETCH of random sections kept within `limit` of `aim` for
-- `left` studs, or a planned TURN onto heading `to`, turning `dir` (1 left, -1 right) on a
-- radius from `radius`. `window` is the heading the road must be near before the turn.
export type Item = {
	turn: boolean,
	what: string,
	aim: number?,
	limit: number?,
	left: number?,
	to: number?,
	dir: number?,
	radius: { number }?,
	tag: string?,
	window: number?,
	hillRetries: number?, -- bounded location retries for terrain fit (T-190)
	-- the heading this stretch keeps, or this turn lands on, read from the mountain where the
	-- road is when it gets there, not planned ahead (T-226)
	slope: Slope?,
	autoDir: boolean?, -- the turn's direction is toward that heading, whichever way
	-- on the range (T-238): a leg ends once the road is this far across (`Range` v), going
	-- `untilDir` (1 or -1), whatever is left of it
	untilV: number?,
	untilDir: number?,
	refused: number?, -- times this turn was refused
	nextDirV: number?, -- a turnaround after a traverse (T-326): which way across the next leg runs
	traverse: boolean?, -- ...and it ends a descent's surveyed leg
	climb: boolean?, -- a turnaround on a climb (T-333: a tight hairpin there climbs)
	crest: number?, -- a turnaround on a leg across the face (T-332): the ridge whose crest that face is from
	-- T-337: a descent's hairpin planned as a tight one (on steeper ground), the leg's own
	-- heading kept to run on by if it is refused, and the leg's stretch ending this far short
	-- of its end (else `Range.TraverseArrive`)
	tightWanted: boolean?,
	legSlope: Slope?,
	arrive: number?,
}

-- What a heading on the mountain is (T-226, T-238): "leg" across the face toward the pass
-- ahead, tilted enough to descend (or climb) `gd` a stud; "pass" straight for the pass.
-- `side` is which way across the face (the fall line's sides). `swapped` (T-242): the leg
-- has gone over to the other way along its level line.
-- "traverse" (T-326): along the surveyed descent leg (`leg`); "return": the way back across
-- after the hairpin that ends it, `dirV` across the range, falling `gd` a stud (`climb`, T-332:
-- a climb's, rising `gd` a stud up the face of the ridge ahead).
export type Slope = { kind: string, side: number, gd: number?, swapped: boolean?, dirV: number?, climb: boolean? }

export type Gen = typeof(setmetatable(
	{} :: {
		spline: Spline.Spline,
		rng: Random,
		seed: number,
		excessClimb: number, -- rise and fall already used above the sustained approach grade
		excessDescent: number,
		pitchUsed: number, -- the steep pitch's allowance spent (T-326)
		corridor: ContourRoute.Route?,
		-- THE DESCENT (T-326): the leg across the face the road is following, which way the
		-- next leg runs after the hairpin that ends it, and the way the road must make headway
		-- while it follows one (across the range, not on along it)
		leg: Traverse.Leg?,
		nextDirV: number?,
		descending: boolean?, -- coming down from a crest, in legs, until the climb begins
		headway: { number }?,
		setback: { number }?, -- ...and the way a descent's hairpin must not fall back along
		turning: boolean?, -- laying a planned turn (no steep pitch allowance in a hairpin)
		turnFirstAt: number?, -- s: where a climb last turned round before its leg (T-332)
		sections: { Spline.Section },
		recent: { string },
		lastDir: number,
		lastWasBend: boolean,
		fall: number, -- the uphill heading (a yaw), fixed for the road: the range's way on is down it
		-- THE GROUND (T-218): the mountain the road is cut into, the range (T-238); every run's
		ground: Ground.Field,
		legSide: number, -- which way across the slope the current leg runs (1 or -1)
		lastSlope: Slope?, -- the heading the last stretch kept, for a wait (T-226)
		prng: Random, -- the plan's own stream
		plan: { Item },
		turns: { { any } }, -- every planned turn laid, {s0, s1, what}: the server's record, for tests
		turnFits: { any }, -- accepted preflight measurements, server only
		aim: number, -- the heading random sections keep near...
		limit: number, -- ...and how far off it they may go
		upSign: number, -- which way off `aim` (1 left, -1 right) is up the slope; 0 none
		limitUp: number, -- the limit that way
		trng: Random, -- the mountainside's own stream
		grng: Random, -- the groves' own stream (T-183), so they never change the rest
		xrng: Random, -- the tight cliff edges' own stream (T-181), so they never change the rest
		crng: Random, -- the carved apexes' own stream, so they move no other choice (T-182)
		hrng: Random, -- the tight hairpins' own stream (T-333), so they move no other choice
		wrng: Random, -- the descent legs' weave (T-337), its own stream
		frng: Random, -- a climb leg's flowing line (DR-16, `Range.ClimbFlow`), its own stream
		-- the road's width (DR-8, `_width`): the aim and the s it holds to
		-- (`run`: the bend still tight at the last section's end, DR-19: which way, how far it has
		-- turned, its tightest curvature so far, and whether it has had its fan)
		widthMemo: { aim: number, holdTo: number, run: { dir: number, turn: number, peak: number, fanned: boolean }? },
		-- how steep the mountain is across each section `_terrain` has read, on average (0 to 1,
		-- `Ground.steepness`), for its width; weak, so a section dropped is gone from it
		steepness: { [Spline.Section]: number },
		-- the weave of the leg the road is on (T-337): how far either way, over what wave, from
		-- what phase, and where along the leg it is gone by (a climb's that flows, DR-16: its line
		-- planned along the leg, `SplineClimbFlow`)
		weave: { amp: number, wave: number, phase: number, upTo: number, profile: { number }?, step: number?, trim: number? }?,
		tightNext: number, -- s: no tight hairpin is laid before here (T-333)
		tightLast: number, -- s: where the last tight hairpin's shape ended (T-337: `Gap` from it)
		uphill: number, -- the side the mountain is on: -1 left, 1 right
		inBand: boolean, -- heading within `AlongFallLine` of the fall line: the side holds
		crossAt: number, -- s: where the heading last crossed the fall line, inside the band (T-189)
		runoff: { [number]: number }, -- the last runoff width chosen, by side
		-- THE DRESSING (T-327, `Road/RoadDressing.attach`): called with each section once it is
		-- final, before it is laid, to stand what goes beside it. Never by a turn's preview.
		dress: ((Spline.Section) -> ())?,
		clearance: number,
		separation: number,
		stats: Stats,
		-- THE RANGE (T-238): the pass the road heads for, on the ridge ahead, and which way
		-- the planned stretches go to reach it
		target: { x: number, z: number, y: number, k: number }?,
		-- ONE LONG STRAIGHT A CLIMB OR DESCENT (`Range.StraightCap`): the road's long straights,
		-- counted as it is laid (nil with the switch off); while the section being chosen is held
		-- to the allowed ones, the run's length (`Straights.held`); and whether the one laid had
		-- to be one that does not fit
		straight: Straights.Tracker?,
		held: number?,
		guardMiss: boolean?,
	},
	SplineGen
))

local function wrap(a: number): number
	return (a + math.pi) % (2 * math.pi) - math.pi
end

local function sign(x: number): number
	return if x > 0 then 1 elseif x < 0 then -1 else 0
end

-- A fitted turn ends straight; its held bend still determines its outside and carved apex.
local function bendCurvature(knots: {number}): number
	for j=#knots,2,-2 do if knots[j]~=0 then return knots[j] end end
	return 0
end

-- How far apart two centre-line points must be, and how far along the road two points
-- must be before that applies at all. On the tightest bend allowed, two points `sep`
-- apart along it are already `clear` apart in a straight line, so anything closer along
-- the road is a neighbour, not a crossing.
-- `clearOverride` is for the tests' before-and-after measure only (the old road kept 74).
function SplineGen.limits(clearOverride: number?): (number, number)
	local C = Config.Spline
	local R = Config.Road
	local T = C.Terrain
	-- the tarmac, the widest runoff and an edge either side, and a gap (T-140)
	local clear = clearOverride or (R.Width + 2 * (T.RunoffMax + T.EdgeDepth) + C.ClearanceGap)
	local rmin = C.MinRadius
	local ratio = math.min(1, clear / (2 * rmin))
	local sep = 2 * rmin * math.asin(ratio) + 2 * C.CheckStep
	return clear, sep
end

function SplineGen.new(seed: number, origin: Spline.Origin?, clearOverride: number?): Gen
	local clear, sep = SplineGen.limits(clearOverride)
	local spline = Spline.new(origin)
	local M = Config.Spline.Mountain
	local prng = Random.new((seed * 13 + 4099) % 2 ^ 31)
	-- THE FALL LINE: the start heading turned `FallLineTurn` to a side chosen from the seed,
	-- so the first leg runs across the slope
	local q = if prng:NextNumber() < 0.5 then -1 else 1
	local fall = wrap(spline.origin.yaw + q * math.rad(M.FallLineTurn))
	spline.fall = fall -- for the turns' fit (`Road/SplineTurnFit`, T-190)
	-- THE GROUND (T-218, the only ground since T-247): the mountain the road is cut into,
	-- drawn by each client as its own mesh (`Drift/GroundMeshView`)
	local ground = Ground.field(seed, spline.origin, fall)
	spline.mountain = ground
	local self = setmetatable({
		spline = spline,
		rng = Random.new(seed),
		seed = seed,
		excessClimb = 0,
		excessDescent = 0,
		pitchUsed = 0,
		sections = {},
		recent = {},
		lastDir = 0,
		lastWasBend = false,
		fall = fall,
		ground = ground,
		legSide = -q,
		prng = prng,
		plan = {},
		turns = {},
		turnFits = {},
		-- (the first stretch sets both before any section is chosen)
		aim = spline.origin.yaw,
		limit = math.rad(M.LegHeadingLimit),
		upSign = 0,
		limitUp = math.rad(M.LegHeadingLimit),
		trng = Random.new((seed * 7 + 1013) % 2 ^ 31),
		grng = Random.new((seed * 11 + 2027) % 2 ^ 31),
		xrng = Random.new((seed * 17 + 2311) % 2 ^ 31),
		crng = Random.new((seed * 19 + 3089) % 2 ^ 31), -- not the groves' seed: a stream of its own
		hrng = Random.new((seed * 23 + 4099) % 2 ^ 31),
		wrng = Random.new((seed * 29 + 5101) % 2 ^ 31),
		frng = Random.new((seed * 31 + 6113) % 2 ^ 31),
		widthMemo = { aim = Config.Road.Width, holdTo = 0 },
		steepness = setmetatable({}, { __mode = "k" }) :: any,
		tightNext = 0,
		tightLast = -math.huge,
		-- the mountain starts on the side the uphill direction is on (with the fall line square
		-- to the start heading, it is never inside the band)
		uphill = if math.sin(spline.origin.yaw - fall) > 0 then 1 else -1,
		inBand = false,
		crossAt = 0,
		runoff = { [-1] = Config.Spline.Terrain.StartRunoff, [1] = Config.Spline.Terrain.StartRunoff },
		clearance = clear,
		separation = sep,
		straight = if Config.Range.StraightCap then Straights.new() else nil,
		stats = {
			sections = 0,
			tries = 0,
			rejectedCrowded = 0,
			rejectedHeading = 0,
			escapes = 0,
			cornered = 0,
			stalled = false,
			kinds = {},
			worstMs = 0,
			totalMs = 0,
			legs = 0,
			turnarounds = 0,
			straightens = 0,
			turnsRefused = 0,
			hillChecked = 0,
			hillRejected = 0,
			hillRelaxed = 0,
			hillTurns = 0,
			cliffSwaps = 0,
			tight = 0,
			carved = 0,
			offGround = 0,
			offGroundLaid = 0,
			follows = 0,
			traverses = 0,
			tracked = 0,
			tightHairpins = 0,
			tightRefused = 0,
			tightWhy = {},
			tightTurns = {},
			tightNotes = {},
			straights = 0,
			guarded = 0,
			guardFallbacks = 0,
			flowLegs = 0,
			flowOver = 0,
		},
	}, SplineGen)
	if ground.range.basins then
		-- The first recorded section includes the lead-in from the normal spawn.
		self:step()
		return self
	end
	-- the start straight follows the mountain too (T-226), level where it begins
	local L = Config.Spline.StartStraight
	local start: Spline.Section = { len = L, k = { L, 0 }, g = { L, 0 }, b = { L, 0 }, tag = "Start" }
	start.g = (self:_followGrade(start.k, 0, spline.origin.y))
	self:_terrain(start)
	self:_commit(start)
	return self
end

--------------------------------------------------------------------------------
-- The mountainside (T-140)
--------------------------------------------------------------------------------

-- The heading `u` studs into a section whose curvature knots are `knots`, from yaw0 and k0.
local function yawAlong(yaw0: number, k0: number, knots: { number }, u: number): number
	local yaw, k, s = yaw0, k0, 0
	for j = 1, #knots, 2 do
		local s1, k1 = knots[j], knots[j + 1]
		if u <= s1 then
			local L = s1 - s
			local kU = if L > 0 then k + (k1 - k) * (u - s) / L else k1
			return yaw + 0.5 * (k + kU) * (u - s)
		end
		yaw += 0.5 * (k + k1) * (s1 - s)
		s, k = s1, k1
	end
	return yaw
end

-- Choose a section's runoff, edges and K-rails, and write them into it.
function SplineGen._terrain(self: Gen, sec: Spline.Section)
	local T = Config.Spline.Terrain
	local r = self.trng
	local len = sec.len
	local tag = sec.tag
	local bend = tag ~= "Straight" and tag ~= "Escape" and tag ~= "Start"
	local function between(range: { number }): number
		return range[1] + (range[2] - range[1]) * r:NextNumber()
	end

	-- THE GROVES (T-183): on a flat, gentle section, a side's runoff widens and is dressed
	-- with trees. Their own stream, always the same four draws, so a grove changes nothing
	-- else the road chooses: only that side's runoff widths are drawn from a wider range.
	local grove: { [number]: number } = {} -- side -> seed
	do
		local g = self.grng
		local roll, pick, both, seed = g:NextNumber(), g:NextNumber(), g:NextNumber(), g:NextInteger(1, 2 ^ 30)
		local _, _, _, k0, g0 = self.spline:tip()
		local kMost, gMost = math.abs(k0), math.abs(g0)
		for j = 2, #sec.k, 2 do
			kMost = math.max(kMost, math.abs(sec.k[j]))
		end
		for j = 2, #sec.g, 2 do
			gMost = math.max(gMost, math.abs(sec.g[j]))
		end
		local flat = kMost <= 1 / T.GroveMinRadius and gMost <= math.tan(math.rad(T.GroveMaxGrade))
		if tag ~= "Start" and len >= T.GroveMinLength and flat and roll < T.GroveChance then
			local first = if pick < 0.5 then -1 else 1
			grove[first] = seed
			if both < T.GroveBothChance then
				grove[-first] = (seed * 31 + 7) % 2 ^ 30
			end
		end
	end

	-- THE RUNOFF (T-228): from the mountain's side slope, wide on shallow ground and thin on
	-- steep (`_slopeRunoff`), not at random. A grove only where it is shallow the whole way:
	-- its wide runoff on a steep slope would be a deep cut
	local slope = if tag ~= "Start" then self:_slopeRunoff(sec) else nil
	-- (how steep the mountain is across the section, on average: the width reads it, DR-8)
	local steep = 0
	if slope then
		local G = Config.Spline.Ground
		for _, kn in slope do
			steep += kn[4] / #slope
			if math.min(kn[2], kn[3]) < G.RunoffWide - 1 then
				grove[-1], grove[1] = nil, nil
			end
		end
	end
	self.steepness[sec] = steep

	-- Each side on its own, never changing faster than a quarter of a stud per stud, so the
	-- grass's edge never runs at the car faster than about 14 degrees (smoothstep's steepest
	-- is 1.5 times that); each side's own width from `_slopeRunoff`
	local function runoff(side: number): { number }
		if not slope then
			self.runoff[side] = T.StartRunoff
			return { len, T.StartRunoff }
		end
		local out = {}
		local prev, prevAt = self.runoff[side], 0
		for _, kn in slope do
			local at = kn[1]
			local w = if grove[side] then between(T.GroveRunoff) else (if side < 0 then kn[2] else kn[3])
			local most = 0.25 * (at - prevAt)
			w = math.clamp(w, prev - most, prev + most)
			table.insert(out, at)
			table.insert(out, w)
			prev, prevAt = w, at
		end
		self.runoff[side] = prev
		return out
	end
	local startRun = { [-1] = self.runoff[-1], [1] = self.runoff[1] } -- for a tight edge (T-181)
	sec.rl = runoff(-1)
	sec.rr = runoff(1)

	-- THE UPHILL SIDE: the mountain on one side, the drop on the other, and WHICH SIDE follows
	-- from the heading against the fall line (T-166): the side the uphill direction is on.
	-- Heading within `AlongFallLine` of straight up or down the slope counts as neither and
	-- the side holds. Coming out of that band on the other side -- the road has turned back
	-- through a hairpin -- the mountain changes sides, AT ONE POINT: where the heading last
	-- crossed the fall line itself, the middle of the turn (or the section's start, if that
	-- was in a section already laid) (T-189).
	-- IT CHOOSES NOTHING AT THE EDGE (T-261): until then the uphill side was a rock face and
	-- the downhill one a cliff, hidden walls and holes the car met; now past the runoff is the
	-- drawn ground (T-258, features/car-edges.md). It is kept for what is placed by it: the
	-- K-rails above the drop, the tight edges and the carved apexes. The two draws that once
	-- chose a hedge are still made and thrown away, so every choice from this stream (the
	-- K-rails) is the road it was.
	r:NextNumber()
	r:NextNumber()
	local band = math.sin(math.rad(Config.Spline.Mountain.AlongFallLine))
	local _, _, yaw0, k0 = self.spline:tip()
	local s0 = self.spline.length
	local spans: { { number } } = {} -- {dsEnd, up side}
	local cur = self.uphill
	local from = 0 -- where the current span began
	local inBand = self.inBand
	local crossAt = math.max(self.crossAt - s0, 0) -- the last fall-line crossing in the band
	local lastAcross: number?, lastU = nil, 0
	local function close(at: number, side: number)
		if at > from + 1e-6 then
			table.insert(spans, { at, side })
			from = at
		end
	end
	local u = 0
	while true do
		local yaw = yawAlong(yaw0, k0, sec.k, u)
		local across = math.sin(yaw - self.fall)
		if lastAcross and (across > 0) ~= (lastAcross > 0) then
			-- crossed the fall line between the last sample and this one: where, linearly
			crossAt = math.clamp(u - (u - lastU) * across / (across - lastAcross), lastU, u)
		end
		lastAcross, lastU = across, u
		if math.abs(across) < band then
			if not inBand then
				inBand = true
				crossAt = u
			end
		else
			local side = if across > 0 then 1 else -1
			if inBand and side ~= cur then
				close(math.max(crossAt, from), cur)
				cur = side
				self.stats.cliffSwaps += 1
			end
			inBand = false
		end
		if u >= len then
			break
		end
		u = math.min(u + 4, len)
	end
	close(len, cur)
	self.uphill = cur
	self.inBand = inBand
	self.crossAt = s0 + crossAt
	local up = {}
	for _, sp in spans do
		table.insert(up, sp[1])
		table.insert(up, sp[2])
	end
	sec.up = up
	-- is `side` the downhill one over the whole of [a, b] of the section?
	local function downhillOver(side: number, a: number, b: number): boolean
		return SplineGen._uphillOver(up, -side, a, b)
	end

	-- CRASH BARRIERS are not chosen here: the dressing layer stands them beside the finished
	-- section (`Road/RoadDressing`, T-327). Until T-306 they were drawn from this stream
	-- (half the bends whose outside the fall line called downhill, and the odd stretch
	-- anywhere); those draws are still made and thrown away, so everything else this stream
	-- chooses (a grove's widths) is the road it was.
	if len >= 60 then
		if bend then
			r:NextNumber()
		elseif r:NextNumber() < 0.08 then
			r:NextNumber()
			r:NextNumber()
			r:NextNumber()
		end
	end

	-- TIGHT CLIFF EDGES (T-181): now and then, on a side with a cliff the whole way along,
	-- the runoff closes in to a few studs of gravel, the lip just past it. Its width eases in
	-- and out at `TightRate` on the runoff's own smoothstep knots, so nothing steps; the
	-- gravel reaches `TightLead` past the narrow part into the easing (`sec.gl`), and the
	-- dressing stands a crash barrier on the tarmac's edge all along it. A GROVE IS CHOSEN
	-- FIRST (T-183) and wins: a side with a grove never gets a tight edge.
	-- WHICH SIDE (T-306): one where the ground really falls away (`TightFallDrop`) all along
	-- the stretch; the side the fall line calls downhill the whole section is tried first
	-- (until T-306 the only one tried, and it is the rising one about half the time), then
	-- the other.
	-- ITS OWN STREAM, always the same four draws a section, so a tight edge (or a grove
	-- blocking one) changes nothing else the road chooses: with `TightChance = 0` the road is
	-- exactly the one before T-181.
	if tag ~= "Start" then
		local x = self.xrng
		local roll, uWidth, uCore, uAt = x:NextNumber(), x:NextNumber(), x:NextNumber(), x:NextNumber()
		local first = if downhillOver(1, 0, len) then 1 elseif downhillOver(-1, 0, len) then -1 else 1
		local drops: Drops? = nil -- read once, before either side closes in
		for _, side in { first, -first } do
			-- (never on a tight hairpin's island side, T-333: that side is the island's bank, with
			-- no runoff at all, not a cliff)
			if roll >= T.TightChance or grove[side] or sec.gl or (sec.th and side == -sec.th[5]) then
				continue
			end
			drops = drops or self:sideDrops(sec, startRun)
			local w0, w1 = startRun[side], self.runoff[side]
			local wt = T.TightRunoff[1] + (T.TightRunoff[2] - T.TightRunoff[1]) * uWidth
			local rampIn = math.max(T.TightRamp, math.abs(w0 - wt) / T.TightRate)
			local rampOut = math.max(T.TightRamp, math.abs(w1 - wt) / T.TightRate)
			local room = len - rampIn - rampOut - 2
			if room >= T.TightRun[1] then
				local core = math.min(T.TightRun[1] + (T.TightRun[2] - T.TightRun[1]) * uCore, room)
				local a = rampIn + 1 + (room - core) * uAt
				local b = a + core
				local ga = a - math.min(T.TightLead, rampIn * 0.5)
				local gb = b + math.min(T.TightLead, rampOut * 0.5)
				-- b + rampOut is at most len - 1, so the last knot is always its own
				local knots = { a - rampIn, w0, a, wt, b, wt, b + rampOut, w1, len, w1 }
				local was = if side < 0 then sec.rl else sec.rr
				if side < 0 then
					sec.rl = knots
				else
					sec.rr = knots
				end
				-- (falling from the grass's edge as it is, and from the lip once it closes in)
				if not (SplineGen._fallsOver(drops :: Drops, side, ga, gb) and SplineGen._fallsOver(self:sideDrops(sec, startRun), side, ga, gb)) then
					if side < 0 then
						sec.rl = was
					else
						sec.rr = was
					end
				else
					sec.gl = { ga, gb, side }
					self.stats.tight += 1
				end
			end
		end
	end
	if grove[-1] or grove[1] then
		local gv = {}
		for _, side in { -1, 1 } do
			if grove[side] then
				table.insert(gv, side)
				table.insert(gv, grove[side])
			end
		end
		sec.gv = gv
	end
end

-- Is the mountain on `side` over the whole of [a, b] of a section, by its uphill spans
-- `{dsEnd, side, ...}` (T-261)?
function SplineGen._uphillOver(up: { number }, side: number, a: number, b: number): boolean
	local s0 = 0
	for j = 1, #up, 2 do
		if up[j] > a and s0 < b and up[j + 1] ~= side then
			return false
		end
		s0 = up[j]
	end
	return true
end

-- A CARVED APEX (T-182): the road cut into the cliff. On some sharp bends whose inside is
-- the rising ground (T-308: as read off the mountain), the inside runoff narrows to `CarvedGap` at
-- the apex -- the middle of the bend's held arc -- so the rock rises right at the tarmac's
-- edge, then widens again. Only that side's runoff knots change, eased (smoothstep) in and
-- out no faster than `CarvedRate` a stud, so the wall leans in gently enough to grind along.
-- Its own random stream, so no other choice moves. After `_terrain`, before the commit.
function SplineGen._carve(self: Gen, sec: Spline.Section)
	local T = Config.Spline.Terrain
	local tag = sec.tag
	if tag == "Straight" or tag == "Escape" or tag == "Start" or not (sec.rl and sec.rr and sec.up) then
		return
	end
	local k = sec.k
	local kEnd = bendCurvature(k)
	if kEnd == 0 or 1 / math.abs(kEnd) > T.CarvedMaxRadius + 1e-6 then
		return
	end
	local r = self.crng
	if r:NextNumber() >= T.CarvedChance then
		return
	end
	local len = sec.len
	local inside = if kEnd > 0 then -1 else 1 -- a left turn's inside is the left
	-- the held arc: the run of the section at the bend's own curvature
	local _, _, _, kv = self.spline:tip()
	local holdFrom: number?, holdTo: number?, at = nil, nil, 0
	for j = 1, #k, 2 do
		if math.abs(kv - kEnd) < 1e-12 and math.abs(k[j + 1] - kEnd) < 1e-12 then
			holdFrom = holdFrom or at
			holdTo = k[j]
		end
		at, kv = k[j], k[j + 1]
	end
	if not holdFrom or not holdTo or holdTo - holdFrom < 20 then
		return
	end
	local hold = math.min(T.CarvedHold[1] + (T.CarvedHold[2] - T.CarvedHold[1]) * r:NextNumber(), (holdTo - holdFrom) * 0.5)
	local gap, rate = T.CarvedGap, T.CarvedRate
	local old = if inside < 0 then sec.rl else sec.rr
	-- never on a grove's side (T-183); a tight edge (T-181) is on the cliff side, the other
	-- one, so the two can share a bend. In from the width the section starts at and out to
	-- the width it ends at, each no faster than `rate`
	if sec.gv then
		for j = 1, #sec.gv, 2 do
			if sec.gv[j] == inside then
				return
			end
		end
	end
	-- nor on a tight edge's side (T-306: its side is the one the ground falls on, which the
	-- fall line can call the rock's)
	if sec.gl and sec.gl[3] == inside then
		return
	end
	local prev = self.spline:runoffRaw(self.spline.length, inside)
	local eIn = math.max(T.CarvedEase, (prev - gap) / rate)
	-- out to the width the section already ends at, so the next section (and every other
	-- choice) is the same with or without the carve
	local vEnd = old[#old]
	local eOut = math.max(T.CarvedEase, (vEnd - gap) / rate)
	-- the apex is the middle of the held arc, or as near it as the easing allows (a bend
	-- is short: often the rock meets the road late, toward the exit)
	local lo, hi = math.max(eIn, holdFrom), math.min(holdTo - hold, len - eOut - hold)
	if lo > hi + 1e-6 then
		return
	end
	local b = math.min(math.max((holdFrom + holdTo - hold) * 0.5, lo), hi)
	local c = b + hold
	-- (No rail is read here: the dressing stands barriers only where the ground falls, and
	-- the carve needs it to rise, below. Until T-327 a rail on the inside was a guard.)
	local knots = {}
	local function knot(s: number, w: number)
		table.insert(knots, s)
		table.insert(knots, w)
	end
	if b - eIn > 1e-6 then
		knot(b - eIn, prev)
	end
	knot(b, gap)
	knot(c, gap)
	if c + eOut < len - 1e-6 then
		knot(c + eOut, vEnd)
	end
	knot(len, vEnd)
	if inside < 0 then
		sec.rl = knots
	else
		sec.rr = knots
	end
	-- THE GROUND RISES on the inside, all along the carve, read from the carved edge
	-- (T-308): the bend is cut into the hill, never into a side that falls away. Until T-308
	-- the side the fall line calls the mountain's (`up`) was taken for it, and that is the
	-- falling side about half the time. Read off the ground (`sideDrops`), so the draws
	-- above are the same and no other choice moves.
	local startRun = { [-1] = self.spline:runoffRaw(self.spline.length, -1), [1] = self.spline:runoffRaw(self.spline.length, 1) }
	if not SplineGen._risesOver(self:sideDrops(sec, startRun), inside, b - eIn, c + eOut) then
		if inside < 0 then
			sec.rl = old
		else
			sec.rr = old
		end
		return
	end
	self.stats.carved += 1
end

-- THE ROAD'S WIDTH (DR-8, features/road-width.md): the width this section eases to, written
-- into it as knots `wd`. It eases from the width the road has reached, toward an AIM, no
-- faster than `Config.Road.WidthRate`, and holds there; a change too big for the section
-- carries on into the next. It reads the section's curve and mountainside and nothing else
-- reads it back, so the curve, the mountainside and the dressing are the road they were.
--
-- THE AIM IS WHAT A REAL MOUNTAIN ROAD DOES THERE (the user: "it should get narrow where it
-- makes sense, then get wider again", not squiggly; then, 2026-12-12, "research how road
-- width changes irl": wider in tight hairpins, thinner on steep cliffsides):
--   WIDE    a sweeper you drift (`WidthSweeper` to `WidthSweeperMax` radius) where the
--           mountain is not a cliffside (the gentler sweepers are most of the road, so they
--           stay normal)
--   NARROW  the road cut into a cliffside: a tight cliff edge (gravel and a rail above the
--           drop, T-181), a carved apex (the rock to the tarmac's edge, T-182), or the
--           mountain steep across the section (`WidthSteep`, `steepness`, read by `_terrain`)
--   NORMAL  anything else; a tight hairpin (`TightHairpin.build`: its shape, its legs side by
--           side, is laid for the normal width, its lobe's fan inside, DR-17); and any bend tighter than `WidthHairpin`
--           (a hairpin), the lanes normal through it; its extra room is its FAN on the
--           inside instead (DR-15, `_fan`), only when it is a full hairpin (DR-19, `_fullHairpinFan`)
-- A narrow or wide aim HOLDS for `WidthHold` studs past the section that set it, so a
-- stretch never flickers; a new narrow or wide aim takes over at once.
function SplineGen._width(self: Gen, sec: Spline.Section)
	local R = Config.Road
	local T = Config.Spline.Terrain
	local len = sec.len
	local s0 = self.spline.length
	local memo = self.widthMemo
	-- the section's held bend and how far it turns
	local _, _, _, k0 = self.spline:tip()
	local kHeld = math.abs(bendCurvature(sec.k))
	local radius = if kHeld > 1e-9 then 1 / kHeld else math.huge
	local turn, kPrev, sPrev = 0, k0, 0
	for j = 1, #sec.k, 2 do
		turn += 0.5 * (kPrev + sec.k[j + 1]) * (sec.k[j] - sPrev)
		kPrev, sPrev = sec.k[j + 1], sec.k[j]
	end
	turn = math.deg(math.abs(turn))
	local carved = false
	for _, knots in { sec.rl, sec.rr } do
		for j = 2, #(knots or {}), 2 do
			if math.abs((knots :: { number })[j] - T.CarvedGap) < 1e-6 then
				carved = true
			end
		end
	end
	local cliffside = (self.steepness[sec] or 0) >= R.WidthSteep
	-- (any bend tighter than `WidthHairpin`, the user, 2026-12-12: "any hairpins that are tighter
	-- than a certain radius"; a hairpin split over two sections is tight in both)
	local hairpin = sec.tag ~= "Start" and not sec.th and radius <= R.WidthHairpin
	local want: number? = nil
	if sec.tag == "Start" then
		want = R.Width
	elseif sec.th then
		want = R.Width
	elseif hairpin then
		want = R.Width
	elseif sec.gl or carved or cliffside then
		want = R.WidthNarrow
	elseif radius >= R.WidthSweeper and radius <= R.WidthSweeperMax then
		want = R.WidthWide
	end
	if want and (want ~= R.Width or sec.th or sec.tag == "Start" or hairpin) then
		memo.aim, memo.holdTo = want, s0 + len + R.WidthHold
	elseif s0 >= memo.holdTo then
		memo.aim = R.Width
	end
	local aim = memo.aim
	-- (in Studio, `workspace.__road_width_varies = false`: every road made from then on is the
	-- normal width throughout, with no fan, to compare with, and for the tests' before-and-after)
	local varies = not (RunService:IsStudio() and workspace:GetAttribute("__road_width_varies") == false)
	if not varies then
		aim = R.Width
	end
	local w0 = self.spline:laneWidthAt(self.spline.length)
	local ramp = math.abs(aim - w0) / R.WidthRate
	if ramp < 1e-6 then
		sec.wd = { len, w0 }
	elseif ramp <= len - 1 then
		sec.wd = { ramp, aim, len, aim }
	else
		sec.wd = { len, w0 + (if aim > w0 then 1 else -1) * R.WidthRate * len }
	end
	if varies then
		if sec.th then
			-- (a tight hairpin's lobe fans too, DR-17: on the turn's own side only, not where its
			-- legs bend out, and to the island's tip, `FanTipMin` from the lobe's centre)
			self:_fan(sec, Config.TightHairpin.Radius, sec.th[5], R.FanTipMin)
			memo.run = nil
		elseif sec.tag == "Start" then
			self:_fan(sec, nil)
			memo.run = nil
		else
			self:_fullHairpinFan(sec)
		end
	end
end

-- The stretches of a section's curve at least `kMin` tight, each one way round: from `k0` at
-- its start along its knots (curvature is straight between knots), as { a, b, dir, turn, peak }
-- in order: where it starts and ends, which way (1 left, -1 right), how far it turns (radians)
-- and its tightest curvature.
local function tightStretches(k0: number, knots: { number }, kMin: number): { { a: number, b: number, dir: number, turn: number, peak: number } }
	local out = {}
	local cur: { a: number, b: number, dir: number, turn: number, peak: number }? = nil
	local s, k = 0, k0
	for j = 1, #knots, 2 do
		local s1, k1 = knots[j], knots[j + 1]
		if s1 > s then
			-- cut the segment where it crosses either way's threshold, and read each piece at its middle
			local cuts = { 0 }
			for _, level in { kMin, -kMin } do
				if (k - level) * (k1 - level) < 0 then
					table.insert(cuts, (level - k) / (k1 - k))
				end
			end
			table.insert(cuts, 1)
			table.sort(cuts)
			for c = 1, #cuts - 1 do
				local t0, t1 = cuts[c], cuts[c + 1]
				if t1 > t0 then
					local ua, ub = s + (s1 - s) * t0, s + (s1 - s) * t1
					local ka, kb = k + (k1 - k) * t0, k + (k1 - k) * t1
					local km = 0.5 * (ka + kb)
					local dir = if km >= kMin then 1 elseif km <= -kMin then -1 else 0
					if dir ~= 0 then
						if not cur or cur.dir ~= dir or cur.b < ua - 1e-9 then
							cur = { a = ua, b = ua, dir = dir, turn = 0, peak = 0 }
							table.insert(out, cur :: any)
						end
						local c2 = cur :: { a: number, b: number, dir: number, turn: number, peak: number }
						c2.b = ub
						c2.turn += math.abs(km) * (ub - ua)
						c2.peak = math.max(c2.peak, math.abs(ka), math.abs(kb))
					else
						cur = nil
					end
				end
			end
		end
		s, k = s1, k1
	end
	return out
end

-- A FAN ONLY ON A FULL HAIRPIN (DR-19, the user, 2026-12-12: "should require a full, proper
-- hairpin in order to generate one of these"): a tight bend that turned only 90 degrees into an
-- S fanned, lopsided, and a short tight piece of the next bend had a stub of fan. Now a bend
-- gets its fan only when its TIGHT STRETCH (at least `FanTurnRadius` tight, one way round)
-- reaches a hairpin's tightness (`WidthHairpin`) and turns the road round `FanTurn` degrees or
-- more, counted on across the joins: a hairpin laid over two or three sections is one stretch.
-- The section knows only itself and the road behind it, so a stretch split over sections fans
-- in the section where its turn so far reaches `FanTurn`, and the fan eases out again within
-- that section: a hairpin has turned round by then, and the next section almost always eases
-- out of it, where a fan carried over the join eased out across the next bend's entry (55 to
-- 58 studs past the hairpin, measured on 6 of 16). Once fanned, a stretch is not fanned again.
-- Anywhere else the road has no fan.
function SplineGen._fullHairpinFan(self: Gen, sec: Spline.Section)
	local R = Config.Road
	local memo = self.widthMemo
	local _, _, _, k0 = self.spline:tip()
	local stretches = tightStretches(k0, sec.k, 1 / R.FanTurnRadius)
	local prev = memo.run
	local runs = {}
	for i, st in stretches do
		local turn, peak, fanned = st.turn, st.peak, false
		-- (the same bend on from the last section: it starts here still tight, the same way round)
		if i == 1 and prev and st.a < 1e-6 and st.dir == prev.dir then
			turn += prev.turn
			peak = math.max(peak, prev.peak)
			fanned = prev.fanned
		end
		local full = not fanned and peak >= 1 / R.WidthHairpin - 1e-9 and math.deg(turn) >= R.FanTurn
		table.insert(runs, { st = st, turn = turn, peak = peak, full = full, fanned = fanned })
	end
	-- the full hairpin's fan: the one turning furthest, if there is more than one
	local pick = nil
	for _, run in runs do
		if run.full and (not pick or run.turn > pick.turn) then
			pick = run
		end
	end
	if pick then
		-- its fan eases in and out within the part at least `FanHold` as tight as its tightest
		local kFan = R.FanHold * pick.peak
		local a, b = nil :: number?, 0
		for _, st in tightStretches(k0, sec.k, kFan) do
			if st.dir == pick.st.dir and st.b > pick.st.a and st.a < pick.st.b then
				a = if a then math.min(a, st.a) else st.a
				b = math.max(b, st.b)
			end
		end
		if a then
			self:_fan(sec, 1 / pick.peak, nil, nil, { a = a, b = b, dir = pick.st.dir, ends = true })
			for j = 2, #(sec.fn or {}), 2 do
				if math.abs((sec.fn :: { number })[j]) >= R.FanPaintFrom then
					pick.fanned = true
				end
			end
		else
			self:_fan(sec, nil)
		end
	else
		self:_fan(sec, nil)
	end
	-- what the next section carries on: the bend still tight at this one's end
	local last = runs[#runs]
	if last and last.st.b >= sec.len - 1e-6 then
		memo.run = { dir = last.st.dir, turn = last.turn, peak = last.peak, fanned = last.fanned }
	else
		memo.run = nil
	end
end

-- A HAIRPIN'S FAN (DR-15, the user's photos of real ones): on a full hairpin (DR-19,
-- `_fullHairpinFan`) its tarmac fans out on the INSIDE of the turn, past the lanes' edge,
-- `FanDepth` studs round the held arc (no deeper than leaves `FanInsideMin` to the bend's
-- centre past the lanes' half, nor than keeps its edge standable), easing in and out within
-- the stretch at least `FanHold` as tight as the hold, at about `FanRate` studs a stud. Written as `fn`, signed for the inside: + right, - left. It starts
-- from the fan the road has reached, so a hairpin split over two sections carries its fan on
-- across the join (tight from the section's start, the same way round) and one still tight
-- at the section's end holds it there; any fan left over eases out (`radius` nil: not a
-- hairpin, or one the other way first eases to nothing). `only` (1 left, -1 right) counts only
-- the bend that way round as tight, and `insideMin` stands for `FanInsideMin` (a tight
-- hairpin's lobe, DR-17). `span` gives the stretch to fan in, found already (a full hairpin,
-- DR-19, `_fullHairpinFan`), in place of reading it off the section here; with `ends`, the fan
-- is gone by the section's end even where the stretch runs on.
function SplineGen._fan(self: Gen, sec: Spline.Section, radius: number?, only: number?, insideMin: number?, span: { a: number, b: number, dir: number, ends: boolean? }?)
	local R = Config.Road
	local len = sec.len
	local f0 = self.spline:fanAt(self.spline.length)
	-- easing out what is left, no faster than `FanRate`
	local function easeOut()
		if math.abs(f0) > 0.01 then
			local out = math.abs(f0) / R.FanRate
			if out <= len - 0.5 then
				sec.fn = { math.max(out, 0.5), 0, len, 0 }
			else
				-- (too short a section to finish: as far as it goes, the next one carries on)
				sec.fn = { len, f0 - math.sign(f0) * R.FanRate * len }
			end
		end
	end
	if not radius then
		easeOut()
		return
	end
	local _, _, _, k0, g0, b0 = self.spline:tip()
	local kHeld = 1 / radius
	-- the stretch at least `FanHold` as tight as the hold: from the first knot reaching it to the last
	local a, b, dir = nil :: number?, 0, 0
	-- (with `only`, the curvature that way round, signed: a bend the other way is below straight,
	-- and where the road swings from one to the other is read along that swing)
	local function mag(k: number): number
		return if only then k * only else math.abs(k)
	end
	local kPrev, sPrev = k0, 0
	if span then
		a, b, dir = span.a, if span.ends then math.min(span.b, len - 0.5) else span.b, span.dir
	elseif mag(k0) >= kHeld * R.FanHold then
		a, dir = 0, if k0 > 0 then 1 else -1
	end
	for j = 1, if span then 0 else #sec.k, 2 do
		local sj, kj = sec.k[j], sec.k[j + 1]
		if mag(kj) >= kHeld * R.FanHold then
			if not a then
				-- (where along the ease it reaches that, linearly)
				local da = mag(kj) - mag(kPrev)
				a = if da > 1e-12 then sPrev + (sj - sPrev) * math.clamp((kHeld * R.FanHold - mag(kPrev)) / da, 0, 1) else sj
			end
			b = sj
			dir = if kj > 0 then 1 else -1
		elseif a and b == sPrev then
			local db = mag(kPrev) - mag(kj)
			b = if db > 1e-12 then sPrev + (sj - sPrev) * math.clamp((mag(kPrev) - kHeld * R.FanHold) / db, 0, 1) else sPrev
		end
		kPrev, sPrev = kj, sj
	end
	if not a or b - a < 1 then
		easeOut()
		return
	end
	-- the inside: a left turn (k > 0) has its inside on the left
	local inside = -dir
	local carried = a <= 1 and f0 * inside > 0 -- the same hairpin, on from the last section
	local runsOn = b >= len - 1 and not (span and span.ends) -- still tight at the section's end
	-- (a tight hairpin's lobe fans nearer its centre, where an edge moving along the road swings
	-- across the ground faster by as much: eased at `FanTipRate`, DR-17)
	local rate = if insideMin then R.FanTipRate else R.FanRate
	-- the knots for a fan `depth` deep, from `f0`: in order, the last at `len`. EVERY CHANGE AT
	-- NO MORE THAN `FanRate`: a knot that would come sooner is put later (or, past the section,
	-- left for the next to carry on), so the fan's edge never steps
	local function knotsFor(depth: number): { number }
		local f = inside * depth
		-- (in and out within the tight stretch itself, where the grass inside the bend is still
		-- its narrow strip: eased on past it, a fan's edge curved away under wide grass faster
		-- than the drawn ground follows, most of a stud off at its outer edge, measured)
		local ease = depth / rate
		local ks: { number } = {}
		local lastU, lastV = 0, f0
		local function add(u: number, v: number)
			u = math.max(u, lastU + math.max(math.abs(v - lastV) / rate, 0.5))
			if u <= len - 0.5 then
				table.insert(ks, u)
				table.insert(ks, v)
				lastU, lastV = u, v
			end
		end
		if f0 * inside > 0 then
			-- (the same way round: on from the fan the road has, the same hairpin carried over
			-- the join or the next one close behind)
			add(if carried then 0 else a + ease, f)
		else
			if math.abs(f0) > 0.01 then
				-- (a fan the other way, or one left over: gone before this one starts)
				add(0, 0)
			end
			add(a, 0)
			add(a + ease, f)
		end
		if not runsOn then
			add(b - ease, f)
			add(b, 0)
		end
		-- the last knot at the section's end, holding what it reached
		table.insert(ks, len)
		table.insert(ks, lastV)
		return ks
	end
	-- NO STEEPER AT ITS EDGE THAN THE CAR CAN STAND ON (`MaxSurfaceTilt`, less `FanTiltMargin`):
	-- the inside of a turn on a grade climbs as much over a shorter way round, so the nearer
	-- the fan's edge comes to the bend's centre the steeper it leans (`Spline.normalAt`'s
	-- along-slope, read off the section's own knots, straight between them)
	local function along(v0: number, knots: { number }, u: number): (number, number)
		local s, v = 0, v0
		for j = 1, #knots, 2 do
			local s1, v1 = knots[j], knots[j + 1]
			if u <= s1 then
				local L = s1 - s
				local slope = if L > 0 then (v1 - v) / L else 0
				return v + slope * (u - s), slope
			end
			s, v = s1, v1
		end
		return v, 0
	end
	local lanes = self.spline:laneWidthAt(self.spline.length) * 0.5
	local most = math.tan(math.rad(R.MaxSurfaceTilt - R.FanTiltMargin))
	local function standable(ks: { number }): boolean
		for u = 0, len, 2 do
			local fan = along(f0, ks, u)
			if fan * inside > 0 then
				local d = inside * (lanes + math.abs(fan))
				local k = along(k0, sec.k, u)
				local g = along(g0, sec.g, u)
				local bank, bSlope = along(b0, sec.b, u)
				local tb, cb = math.tan(bank), math.cos(bank)
				local slope = (g + d * bSlope / (cb * cb)) / math.max(0.05, 1 + k * d)
				if slope * slope + tb * tb > most * most then
					return false
				end
			end
		end
		return true
	end
	-- (no deeper than it can ease in and out of within the tight stretch, at `FanRate`)
	local eases = (if carried then 0 else 1) + (if runsOn then 0 else 1)
	local depth = math.min(R.FanDepth, radius - R.Width * 0.5 - (insideMin or R.FanInsideMin), if eases > 0 then math.floor(rate * (b - a) / eases * 0.9) else R.FanDepth)
	local ks = knotsFor(math.max(depth, 0))
	while depth >= R.FanPaintFrom and not standable(ks) do
		depth -= 1
		ks = knotsFor(depth)
	end
	if depth < R.FanPaintFrom then
		easeOut()
		return
	end
	sec.fn = ks
end

-- A client's copy: the same road from the same sections, with no choosing.
-- `fall` is the mountain's uphill heading and `seed` the run's, as the server sent them with
-- the road (T-190): with both, the copy carries the same mountain (`Road/Ground`, T-218).
function SplineGen.replay(sections: { Spline.Section }, origin: Spline.Origin?, fall: number?, seed: number?): Spline.Spline
	local spline = Spline.new(origin)
	spline.fall = fall
	if fall and seed then
		spline.mountain = Ground.field(seed, spline.origin, fall)
	end
	for _, sec in sections do
		spline:append(sec)
	end
	return spline
end

-- A STEEP PITCH'S ALLOWANCE (T-326): height gained or lost faster than `PitchSustain`
-- spends it, `PitchRecover` of the shortfall below that pays it back, `PitchBudget` at most.
local function pitchSpend(used: number, ga: number, gb: number, ds: number): number
	local R = Config.Range
	local sustain = math.tan(math.rad(R.PitchSustain))
	local over = 0.5 * (math.abs(ga) + math.abs(gb)) - sustain
	return math.clamp(used + (if over > 0 then over else R.PitchRecover * over) * ds, 0, R.PitchBudget)
end

function SplineGen._commit(self: Gen, sec: Spline.Section)
	local prevU, grade = 0, self.spline:gradeAt(self.spline.length)
	local cruise = math.tan(math.rad(Config.Range.ContourGrade))
	for i = 1, #sec.g, 2 do
		local u, nextGrade = sec.g[i], sec.g[i + 1]
		local ds = u - prevU
		local rise = 0.5 * (grade + nextGrade) * ds
		self.excessClimb = math.clamp(self.excessClimb + rise - cruise * ds, 0, Config.Range.ContourPitchRise)
		self.excessDescent = math.clamp(self.excessDescent - rise - cruise * ds, 0, Config.Range.ContourPitchRise)
		self.pitchUsed = pitchSpend(self.pitchUsed, grade, nextGrade, ds)
		prevU, grade = u, nextGrade
	end
	-- its width (DR-8), once its curve and mountainside are final, before it is dressed
	if not sec.wd then
		self:_width(sec)
	end
	-- dressed (T-327) once it is final, before it is laid, so what stands beside it travels
	-- in it; the dressing reads the section and the road so far, and writes nothing else
	if self.dress then
		self.dress(sec)
	end
	self.spline:append(sec)
	table.insert(self.sections, sec)
	local st = self.stats
	st.sections += 1
	-- the road's long straights, counted as it is laid (features/road-shape.md)
	if self.straight then
		local x, z = self.spline:tip()
		if Straights.laid(self.straight, self.spline, Straights.phase(self.ground.range, x, z)) then
			st.straights += 1
		end
	end
	local tag = sec.tag or "?"
	st.kinds[tag] = (st.kinds[tag] or 0) + 1
end

--------------------------------------------------------------------------------
-- Building one candidate
--------------------------------------------------------------------------------

-- The easing between two curvatures: never shorter than `MinTransition`, never faster
-- than `MaxCurvatureRate`; nothing at all when they are the same.
local function transition(k0: number, k1: number): number
	local C = Config.Spline
	local dk = math.abs(k1 - k0)
	if dk < 1e-12 then
		return 0
	end
	return math.max(C.MinTransition, dk / C.MaxCurvatureRate)
end

-- A ramp of a track's value from v0 toward `target`, no faster than `rate` per stud and
-- no sooner than over `minLen`, inside a section of length `len`. If the section is too
-- short to get there, it gets as far as it can. Knots relative to the section's start.
local function ramp(v0: number, target: number, rate: number, minLen: number, len: number): ({ number }, number)
	local dv = target - v0
	if math.abs(dv) < 1e-12 then
		return { len, v0 }, v0
	end
	local L = math.max(minLen, math.abs(dv) / rate, 1)
	if L >= len - 1e-6 then
		-- reach only what the section allows, at the full rate
		local reach = math.min(math.abs(dv), rate * len)
		local v = v0 + sign(dv) * reach
		return { len, v }, v
	end
	return { L, target, len, target }, target
end

type Plan = {
	sec: Spline.Section,
	kt: number,
	yawEnd: number,
}

-- The curvature knots of a section that eases from k0 to kt and turns `turn` radians in
-- all (signed), or holds kt for `hold` studs when `turn` is nil (a straight).
local function curvatureKnots(k0: number, kt: number, turn: number?, hold: number?): ({ number }?, number)
	local T = transition(k0, kt)
	local H: number
	if turn then
		local byEasing = 0.5 * (k0 + kt) * T
		H = (turn - byEasing) / kt
		if H < 0.5 then
			H = 0
		end
	else
		H = hold or 0
	end
	local len = T + H
	if len < 1 then
		return nil, 0
	end
	if T > 0 and H > 0 then
		return { T, kt, len, kt }, len
	end
	return { len, kt }, len
end

-- Heading reached by the end of a section with these curvature knots, from yaw0 and k0.
local function yawAfter(yaw0: number, k0: number, knots: { number }): number
	local yaw, k, s = yaw0, k0, 0
	for j = 1, #knots, 2 do
		local s1, k1 = knots[j], knots[j + 1]
		yaw += 0.5 * (k + k1) * (s1 - s)
		s, k = s1, k1
	end
	return yaw
end

-- Walk a run of curvature knots from a plan state, calling `emit(sLocal, x, z)` every
-- `every` studs, the first at `first`. Simpson steps of `SampleStep`, the same accuracy as
-- the spline itself, and a step always ends exactly on an emit, so the points emitted are
-- exactly the points the road's own grid will hold once it is laid (T-140: a check that
-- sampled 4 studs off them passed a hairpin it later failed, and the road boxed itself in).
local function walk(x: number, z: number, yaw0: number, k0: number, knots: { number }, every: number, first: number, emit: (number, number, number) -> boolean?, survey: boolean?): boolean
	local step = Config.Spline.SampleStep
	local j = 1
	local sA, kA, yawA = 0, k0, yaw0
	local function yawAt(u: number): number
		-- u within [sA, sB] of the current interval
		local sB, kB = knots[j], knots[j + 1]
		local L = sB - sA
		local slope = if L > 0 then (kB - kA) / L else 0
		local du = u - sA
		return yawA + kA * du + 0.5 * slope * du * du
	end
	local total = knots[#knots - 1]
	local s = 0
	local nextEmit = first
	while s < total - 1e-9 do
		-- advance the interval so that s lies in [sA, knots[j]]
		while s >= knots[j] - 1e-9 and j + 2 <= #knots do
			yawA = yawAt(knots[j])
			sA, kA = knots[j], knots[j + 1]
			j += 2
		end
		local s1 = math.min(knots[j], total, nextEmit)
		if survey and kA == knots[j + 1] then
			-- Survey points are farther apart. Integrate a straight/circular arc directly.
			local y0 = yawAt(s)
			if math.abs(kA) < 1e-10 then
				x -= (s1 - s) * math.sin(y0)
				z -= (s1 - s) * math.cos(y0)
			else
				local y1 = yawAt(s1)
				x += (math.cos(y1) - math.cos(y0)) / kA
				z += (math.sin(y0) - math.sin(y1)) / kA
			end
		else
			s1 = math.min(s + step, s1)
			local y0, ym, y1 = yawAt(s), yawAt((s + s1) * 0.5), yawAt(s1)
			local h = (s1 - s) / 6
			x += h * (-math.sin(y0) - 4 * math.sin(ym) - math.sin(y1))
			z += h * (-math.cos(y0) - 4 * math.cos(ym) - math.cos(y1))
		end
		s = s1
		if s >= nextEmit - 1e-9 then
			if emit(s, x, z) == false then
				return false
			end
			nextEmit += every
		end
	end
	return true
end

-- A ground run's runoff along a section, from the mountain's side slope (T-228):
-- {ds, left width, right width, steepness} every `RunoffSlopeEvery` studs or so, the last at
-- its end. From `Ground.steepness` (0 shallow, 1 steep): `RunoffWide` on shallow ground to
-- `RunoffThin` on steep, each side its own (DR-8): the uphill side, the cut bank's, closes in
-- `RunoffUphill` times sooner. (A deep apron outside a hairpin was tried and taken out: the
-- user's photos of real ones have the barrier close outside, and the room is the tarmac's
-- fan inside, DR-15.)
function SplineGen._slopeRunoff(self: Gen, sec: Spline.Section): { { number } }
	local G = Config.Spline.Ground
	local f = self.ground :: Ground.Field
	local len = sec.len
	local n = math.max(1, math.ceil(len / G.RunoffSlopeEvery - 1e-9))
	local x0, z0, yaw0, k0 = self.spline:tip()
	local D = G.SideSpan
	local out: { { number } } = {}
	walk(x0, z0, yaw0, k0, sec.k, len / n, len / n, function(u, x, z)
		if #out < n then
			local yaw = yawAlong(yaw0, k0, sec.k, u)
			local rx, rz = math.cos(yaw), -math.sin(yaw)
			local q = Ground.steepness(f, x, z, rx, rz)
			local up = if Ground.h(f, x + rx * D, z + rz * D) >= Ground.h(f, x - rx * D, z - rz * D) then 1 else -1
			local w = { [-1] = 0, [1] = 0 }
			for _, side in { -1, 1 } do
				local qs = if side == up then math.min(1, q * G.RunoffUphill) else q
				w[side] = G.RunoffWide + (G.RunoffThin - G.RunoffWide) * qs
			end
			table.insert(out, { if #out == n - 1 then len else u, w[-1], w[1], q })
		end
		return true
	end)
	if #out == 0 then
		table.insert(out, { len, self.runoff[-1], self.runoff[1], 0 })
	elseif out[#out][1] < len then
		out[#out][1] = len
	end
	return out
end

--------------------------------------------------------------------------------
-- The drop beside the road: what a tight cliff edge and a carved apex are read by, and
-- (with its own settings) what the dressing stands its barriers by (T-306, T-327)
--------------------------------------------------------------------------------

-- The drop beside a section, read every `Sample` studs or so from its start to its end:
-- `u` the points, `k` the curvature there, `drop[side]` how far the mountain is below the
-- grass's outer edge `Probe` studs past it (on the inside of a bend scaled from nearer,
-- `InsideReach`; -huge where the bend encloses that side). Negative: the ground rises.
-- `fan` the hairpin fan there, signed (DR-15)
export type Drops = { u: { number }, k: { number }, drop: { [number]: { number } }, fan: { number } }
-- How it is read: the planner's own (`Config.Spline.Terrain.Drop*`), or the dressing's.
export type DropReading = { Probe: number, ProbeMin: number, InsideReach: number, Sample: number }

local function plannerReading(): DropReading
	local T = Config.Spline.Terrain
	return { Probe = T.DropProbe, ProbeMin = T.DropProbeMin, InsideReach = T.DropInsideReach, Sample = T.DropSample }
end

-- A knotted value `u` studs into a section, from `v0` as it starts: straight between its
-- knots (the curvature's own way; the runoff and the bank are eased, near enough for this).
local function knotAlong(v0: number, knots: { number }, u: number): number
	local s, v = 0, v0
	for j = 1, #knots, 2 do
		local s1, v1 = knots[j], knots[j + 1]
		if u <= s1 then
			local L = s1 - s
			return if L > 0 then v + (v1 - v) * (u - s) / L else v1
		end
		s, v = s1, v1
	end
	return v
end

-- The same, EASED between its knots (smoothstep) as the spline eases its runoff, width and
-- fan (`Spline` tracks with `ease`): where a reading is sensitive to a few studs, as a fan's
-- edge on a hairpin's inside is (DR-15)
local function knotEased(v0: number, knots: { number }, u: number): number
	local s, v = 0, v0
	for j = 1, #knots, 2 do
		local s1, v1 = knots[j], knots[j + 1]
		if u <= s1 then
			local L = s1 - s
			if L <= 0 then
				return v1
			end
			local t = (u - s) / L
			return v + (v1 - v) * t * t * (3 - 2 * t)
		end
		s, v = s1, v1
	end
	return v
end

-- The drop beside `sec`, a section about to be laid at the road's tip. `startRun`: each
-- side's runoff as the section starts (its knots carry on from it). `P`: how to read it
-- (the planner's own when nil).
function SplineGen.sideDrops(self: Gen, sec: Spline.Section, startRun: { [number]: number }, P: DropReading?): Drops
	local T = Config.Spline.Terrain
	local R = P or plannerReading()
	-- the tarmac's edge (DR-8): the section's own width once it has one (the dressing reads
	-- it), else the width the road has reached, which a section with none holds; and its fan
	-- on the fan's side the same way (DR-15)
	local w0 = self.spline:laneWidthAt(self.spline.length)
	local f0 = self.spline:fanAt(self.spline.length)
	local f = self.ground
	local len = sec.len
	local n = math.max(1, math.ceil(len / R.Sample - 1e-9))
	local x0, z0, yaw0, k0, g0, b0, y0 = self.spline:tip()
	local us, xs, zs = { 0 }, { x0 }, { z0 }
	walk(x0, z0, yaw0, k0, sec.k, len / n, len / n, function(u, x, z)
		if #us <= n then
			table.insert(us, u)
			table.insert(xs, x)
			table.insert(zs, z)
		end
		return true
	end)
	if #us > 1 then
		us[#us] = len
	end
	local ks: { number } = {}
	local fans: { number } = {}
	local drop: { [number]: { number } } = { [-1] = {}, [1] = {} }
	for i, u in us do
		local k = knotAlong(k0, sec.k, u)
		ks[i] = k
		local yaw = yawAlong(yaw0, k0, sec.k, u)
		local y = yawAlong(y0, g0, sec.g, u) -- (the height is the grade's integral, as the yaw is the curvature's)
		local tb = math.tan(knotAlong(b0, sec.b, u))
		local rx, rz = math.cos(yaw), -math.sin(yaw)
		local lanes = (if sec.wd then knotAlong(w0, sec.wd, u) else w0) * 0.5
		local fan = if sec.fn then knotEased(f0, sec.fn, u) else f0
		fans[i] = fan
		for _, side in { -1, 1 } do
			local half = lanes + (if fan * side > 0 then math.abs(fan) else 0)
			local w = knotAlong(startRun[side], (if side < 0 then sec.rl else sec.rr) :: { number }, u)
			local inside = k ~= 0 and (k > 0) == (side < 0)
			if inside then
				-- as `Spline.runoffAt`: and beside a fan, never under `FanGrass` (DR-15)
				local limit = T.InsideShare / math.abs(k) - half
				if fan * side > 0 then
					limit = math.max(limit, math.min(w, Config.Road.FanGrass))
				end
				w = math.min(w, math.max(limit, 0))
			end
			-- the grass's outer edge, as `Spline.terrainY` has it
			local edgeY = y + side * tb * (half + w * 0.5) - T.RoadLip
			local D = R.Probe
			if inside then
				D = math.min(D, R.InsideReach / math.abs(k) - half - w)
			end
			if D < R.ProbeMin then
				drop[side][i] = -math.huge
			else
				local dist = side * (half + w + D)
				drop[side][i] = (edgeY - Ground.h(f, xs[i] + dist * rx, zs[i] + dist * rz)) * R.Probe / D
			end
		end
	end
	return { u = us, k = ks, drop = drop, fan = fans }
end

-- The same drop read off a LAID road with a mountain, at `s` on `side`, and the grass's edge
-- height and the point it is read at (nil where the bend encloses that side): for the tests.
-- Within a few studs of `sideDrops` (which reads the eased runoff and bank as straight lines).
function SplineGen.dropBeside(sp: Spline.Spline, s: number, side: number, P: DropReading?): (number, number?, number?, number?)
	local T = Config.Spline.Terrain
	local R = P or plannerReading()
	local half = sp:halfAt(s, side) -- (the tarmac's edge there, DR-8; a fan's, DR-15)
	local k = sp:curvatureAt(s)
	local w = sp:runoffAt(s, side)
	local inside = k ~= 0 and (k > 0) == (side < 0)
	local edgeY = sp:terrainY(s, side * (half + w))
	local D = R.Probe
	if inside then
		D = math.min(D, R.InsideReach / math.abs(k) - half - w)
	end
	if D < R.ProbeMin or not sp.mountain then
		return -math.huge, nil, nil, nil
	end
	local x, z = sp:planAt(s)
	local yaw = sp:yawAt(s)
	local dist = side * (half + w + D)
	local px, pz = x + dist * math.cos(yaw), z - dist * math.sin(yaw)
	return (edgeY - Ground.h(sp.mountain, px, pz)) * R.Probe / D, edgeY, px, pz
end

-- Does the ground fall away (`TightFallDrop`) on `side` all along [a, b] of the section,
-- the points either side of each end included? (A tight cliff edge's test.)
function SplineGen._fallsOver(drops: Drops, side: number, a: number, b: number): boolean
	local step = Config.Spline.Terrain.DropSample + 1e-6
	local need = Config.Spline.Terrain.TightFallDrop
	for i, u in drops.u do
		if u > a - step and u < b + step and drops.drop[side][i] < need then
			return false
		end
	end
	return true
end

-- Does the ground RISE at least `CarvedRise` on `side` all along [a, b] of the section, the
-- points either side of each end included (T-308)? A side the bend encloses (no reading) does not.
function SplineGen._risesOver(drops: Drops, side: number, a: number, b: number): boolean
	local step = Config.Spline.Terrain.DropSample + 1e-6
	local need = -Config.Spline.Terrain.CarvedRise
	for i, u in drops.u do
		if u > a - step and u < b + step then
			local d = drops.drop[side][i]
			if d == -math.huge or d > need then
				return false
			end
		end
	end
	return true
end

--------------------------------------------------------------------------------
-- Choosing
--------------------------------------------------------------------------------

local function pickKind(self: Gen, s0: number): any
	local C = Config.Spline
	local counts: { [string]: number } = {}
	local most = 0
	for _, name in self.recent do
		counts[name] = (counts[name] or 0) + 1
		most = math.max(most, counts[name])
	end
	local total = 0
	local weights = {}
	for i, b in C.Bends do
		local w = 0
		if s0 >= b.minS then
			w = (1 + most - (counts[b.name] or 0)) * b.weight
		end
		weights[i] = w
		total += w
	end
	local r = self.rng:NextNumber() * total
	for i, b in C.Bends do
		r -= weights[i]
		if r <= 0 and weights[i] > 0 then
			return b
		end
	end
	return C.Bends[#C.Bends]
end

--------------------------------------------------------------------------------
-- The road on the slope (T-226): in a ground run the mountain leads
--------------------------------------------------------------------------------

-- h's slope at a place: its gradient (uphill), from h `span` studs either side.
local function gradient(f: Ground.Field, x: number, z: number, span: number): (number, number)
	local e = span * 0.5
	return (Ground.h(f, x + e, z) - Ground.h(f, x - e, z)) / span, (Ground.h(f, x, z + e) - Ground.h(f, x, z - e)) / span
end

-- h as the road follows it: the mean of a point and four round it, `r` studs off.
local function followH(f: Ground.Field, x: number, z: number, r: number): number
	local h = Ground.h
	return (2 * h(f, x, z) + h(f, x + r, z) + h(f, x - r, z) + h(f, x, z + r) + h(f, x, z - r)) / 6
end

-- The height gained `u` studs into a ramp from grade `ga` toward `gb` at `rate` a stud, then held.
local function rampRise(u: number, ga: number, gb: number, rate: number): number
	local dg = gb - ga
	local L = math.abs(dg) / rate
	local a = sign(dg) * rate
	if u <= L then
		return ga * u + 0.5 * a * u * u
	end
	return ga * L + 0.5 * a * L * L + gb * (u - L)
end

-- A steep pitch spends height above the sustained grade. Keep enough height in
-- reserve to round back to that grade at the road's existing vertical-curve rate.
local function pitchLimit(used: number, span: number, cruise: number, peak: number): number
	local remaining = math.max(0, Config.Range.ContourPitchRise - used)
	return math.min(peak, cruise + math.min(remaining / span, math.sqrt(2 * Config.Spline.MaxGradeRate * remaining)))
end

-- A ground run's grade for a section whose curvature knots are `knots`, and the furthest
-- its centre line then is from h (studs). Chosen a piece at a time, `FollowSegment` studs
-- each: the grade whose road best fits h over that piece (least squares), and on
-- `FollowAhead` past it (counted `FollowAheadWeight` as much), where the road is taken to ease
-- on toward h's own grade there; past the section's end it is taken to carry on straight.
-- The grade eases at `MaxGradeRate` and never passes `MaxGrade`, as every section's does, so
-- the road stays drivable: it cuts or fills only where h changes faster than that allows.
-- `fill` (T-238): how much more a stud of road ABOVE h counts than one below it (1 unless
-- given): a hairpin on a steep face sits in a cut, a wall on its inside, not out on fill.
-- Returns the grade's knots, the furthest the centre line is from h, and of that, the most it
-- is above h (fill) and below it (cut); and how far above h it ends (below it: negative).
function SplineGen._followGrade(self: Gen, knots: { number }, g0: number, y0: number, fill: number?, gradeLimit: number?): ({ number }, number, number, number, number)
	local C = Config.Spline
	local G = C.Ground
	local f = self.ground :: Ground.Field
	local gMax = math.tan(math.rad(gradeLimit or C.MaxGrade))
	local rate = C.MaxGradeRate
	local len = knots[#knots - 1]
	local ahead = G.FollowAhead
	local path = table.clone(knots)
	table.insert(path, len + ahead)
	table.insert(path, 0)
	local x0, z0, yaw0, k0 = self.spline:tip()
	local us: { number }, hs: { number } = {}, {}
	walk(x0, z0, yaw0, k0, path, G.FollowStep, G.FollowStep, function(u, x, z)
		table.insert(us, u)
		table.insert(hs, followH(f, x, z, G.FollowRadius))
		return true
	end)
	if #us == 0 then
		return ramp(g0, 0, rate, 0, len), 0, 0, 0
	end
	local wAhead = G.FollowAheadWeight
	local seg = G.FollowSegment
	local out: { number } = {}
	local yA, gA, a = y0, g0, 0
	-- along a descent's leg (T-326) a steep pitch lasts only as long as its allowance: the
	-- grade then eases back toward `PitchSustain` and the leg's survey keeps the road on ground
	-- that allows it
	local budget = if self.headway and not self.turning then Config.Range.PitchBudget else nil
	local sustain = math.tan(math.rad(Config.Range.PitchSustain))
	local used = self.pitchUsed
	local worst, worstFill, worstCut = 0, 0, 0
	while a < len - 1e-6 do
		local b = math.min(a + seg, len)
		if len - b < seg * 0.5 then
			b = len
		end
		-- the samples this piece answers for, and h's own grade over the look past it
		local i0, iB, i1 = nil, nil, nil
		for i, u in us do
			if u > a + 1e-6 and not i0 then
				i0 = i
			end
			if u <= b + 1e-6 then
				iB = i
			end
			if u <= b + ahead + 1e-6 then
				i1 = i
			end
		end
		local hB = if iB then hs[iB] else yA
		local uB = if iB then us[iB] else a
		local gAhead = if i1 and iB and us[i1] > uB then (hs[i1] - hB) / (us[i1] - uB) else gA
		gAhead = math.clamp(gAhead, -gMax, gMax)
		local span = b - a
		local function cost(gt: number): number
			local gB = gA + sign(gt - gA) * math.min(math.abs(gt - gA), rate * span)
			local yB = yA + rampRise(span, gA, gB, rate)
			local sum = 0
			if i0 and i1 then
				for i = i0, i1 do
					local u = us[i]
					local y, w
					if u <= b + 1e-6 then
						y, w = yA + rampRise(u - a, gA, gB, rate), 1
					else
						y, w = yB + rampRise(u - b, gB, gAhead, rate), wAhead
					end
					local e = y - hs[i]
					if fill and e > 0 then
						w *= fill
					end
					sum += w * e * e
				end
			end
			return sum
		end
		-- a coarse sweep, then a finer one round the best
		-- (past the allowance, a stud of height the steeper grade gains counts as a stud off
		-- h at every sample: so the grade eases where it can, and still follows a face that
		-- falls away faster rather than leaving a trench or a causeway)
		local lim = gMax
		if budget then
			local remaining = math.max(0, budget - used)
			lim = math.min(gMax, sustain + math.min(remaining / span, math.sqrt(2 * rate * remaining)))
		end
		local nSamples = if i0 and i1 then i1 - i0 + 1 else 1
		local function scored(gt: number): number
			local over = (math.abs(gt) - lim) * span
			return cost(gt) + (if over > 0 then Config.Range.PitchSoft * nSamples * over * over else 0)
		end
		local best, bestCost = gA, math.huge
		local n = 32
		for i = 0, n do
			local gt = -gMax + 2 * gMax * i / n
			local c = scored(gt)
			if c < bestCost then
				best, bestCost = gt, c
			end
		end
		local d = 2 * gMax / n
		local centre = best
		for i = -8, 8 do
			local gt = math.clamp(centre + d * i / 8, -gMax, gMax)
			local c = scored(gt)
			if c < bestCost then
				best, bestCost = gt, c
			end
		end
		-- the piece's knots: ease to the grade, then hold it (or as far as the piece allows)
		local L = math.abs(best - gA) / rate
		local gB
		if L > 1e-6 and L < span - 1e-6 then
			table.insert(out, a + L)
			table.insert(out, best)
			gB = best
		else
			gB = gA + sign(best - gA) * math.min(math.abs(best - gA), rate * span)
		end
		table.insert(out, b)
		table.insert(out, gB)
		if i0 and iB then
			for i = i0, iB do
				local e = yA + rampRise(us[i] - a, gA, gB, rate) - hs[i]
				worst = math.max(worst, math.abs(e))
				worstFill = math.max(worstFill, e)
				worstCut = math.max(worstCut, -e)
			end
		end
		yA += rampRise(span, gA, gB, rate)
		if budget then
			used = pitchSpend(used, gA, gB, span)
		end
		gA, a = gB, b
	end
	-- and how far off h the road ends: above it (+) or below it (-) (T-242)
	local endOff = 0
	for i = #us, 1, -1 do
		if us[i] <= len + 1e-6 then
			endOff = yA - gA * (len - us[i]) - hs[i]
			break
		end
	end
	return out, worst, worstFill, worstCut, endOff
end

-- The heading for a stretch or a planned turn, from the mountain's slope where the road is
-- (T-226, T-238). Returns the heading (a yaw), how far a bend may stray off it down the slope
-- and up it, and which way up is (1 left, -1 right; 0 for no side).
-- `stretch` (T-242): the heading is for the stretch the road is on now, not a turn's target:
-- a leg's way along its level line is then kept from one section to the next, and checked
-- against h itself.
function SplineGen._slopeAim(self: Gen, slope: Slope, stretch: boolean?): (number, number, number, number)
	local C = Config.Spline
	local G, M, R = C.Ground, C.Mountain, Config.Range
	local f = self.ground
	local r = f.range
	local x, z, _, _, _, _, y = self.spline:tip()
	-- CATCHING UP (T-228): a road above the mountain heads more across it, so the mountain
	-- comes back up to it; one below heads more down it. The road's own
	-- grade can't do it alone: it may fall 8 degrees at most, a scarp falls 30 and more
	local catch = (y - followH(f, x, z, G.FollowRadius)) * G.CatchUp
	-- the face's own slope where the road is (not ahead along the way it heads now: a
	-- turnaround's next leg goes the other way), over `AimSpan` of the range, with only
	-- `AimRelief` of the spurs' and gullies': the spurs are as big as a leg is long, and a leg
	-- read on them alone climbed a spur's flank and came down the face
	local e = R.AimSpan * 0.5
	local bx = (Ground.base(f, x + e, z) - Ground.base(f, x - e, z)) / R.AimSpan
	local bz = (Ground.base(f, x, z + e) - Ground.base(f, x, z - e)) / R.AimSpan
	local ax, az = gradient(f, x, z, G.AimSpan)
	local q = R.AimRelief
	local gx, gz = bx + q * (ax - bx), bz + q * (az - bz)
	local S = math.sqrt(gx * gx + gz * gz)
	-- THE WAY ON is the way to the pass ahead: down the slope where the road is coming down to
	-- a valley, UP it where it is climbing to the pass (`sc`, read where the road is now: a leg
	-- that crosses a valley floor turns from coming down to climbing there), and on flat ground
	-- toward the pass itself; "down" below means that way on, and a leg's grade is a climb when
	-- it is up
	-- along a descent's surveyed leg (T-326): a point `TraverseLook` studs on along it
	local leg = self.leg
	if slope.kind == "traverse" and leg then
		local t, v = Range.frame(r, x, z)
		local at, av = Traverse.ahead(leg, t, v, R.TraverseLook)
		local wx, wz = Range.world(r, at, av)
		local lim = math.rad(R.TraverseLimit)
		return math.atan2(x - wx, z - wz), lim, lim, 0
	end
	if slope.kind == "return" then
		-- back across the face after a descent's hairpin (T-326): along the crest the face
		-- falls from, `dirV` across the range (the frame its legs are surveyed in), turned
		-- down the fall line enough to fall `gd` a stud
		-- (a climb's, T-332: along the crest ahead, the one its face rises to, turned up it)
		local d = slope.dirV or 1
		local tgt = self:_target()
		local t, v = Range.frame(r, x, z)
		local e = R.TraverseFrameSpan * 0.5
		local ck = if slope.climb then tgt.k else tgt.k - 1
		local lean = (Range.ridgeT(r, ck, v + e) - Range.ridgeT(r, ck, v - e)) / (2 * e)
		local n = math.sqrt(1 + lean * lean)
		local ct, cv = d * lean / n, d / n
		local dt, dv = 1 / n, -lean / n
		-- how steeply the face falls down that line, over the range's own shape (rises up it)
		local h0 = Ground.base(f, Range.world(r, t - dt * e, v - dv * e))
		local h1 = Ground.base(f, Range.world(r, t + dt * e, v + dv * e))
		local S = math.max((if slope.climb then h1 - h0 else h0 - h1) / (2 * e), 1e-6)
		local tilt = math.asin(math.clamp((slope.gd or 0) / S, 0, math.sin(math.rad(60))))
		local ht, hv = ct * math.cos(tilt) + dt * math.sin(tilt), cv * math.cos(tilt) + dv * math.sin(tilt)
		local hx, hz = ht * r.ux + hv * r.uz, ht * r.uz - hv * r.ux
		return math.atan2(-hx, -hz), math.rad(R.TraverseLimit), math.rad(R.TraverseLimit), 0
	end
	local tgt = self:_target()
	local corridor = self.corridor
	if stretch and corridor and corridor.ridge == tgt.k then
		local t, v = Range.frame(r, x, z)
		if t < corridor.endT - 400 then
			local at, av = ContourRoute.ahead(corridor, t, v, 430)
			local wx, wz = Range.world(r, at, av)
			return math.atan2(x - wx, z - wz), math.rad(40), math.rad(40), 0
		end
	end
	local sc = if Ground.where(f, x, z).ridge == tgt.k then -1 else 1
	local wx, wz = tgt.x - x, tgt.z - z
	local wl = math.max(math.sqrt(wx * wx + wz * wz), 1e-6)
	local dx, dz = -sc * gx + wx / wl * R.TowardBias, -sc * gz + wz / wl * R.TowardBias
	catch *= sc
	if slope.kind == "pass" then
		-- straight for the pass: up to it as steeply as the road may climb; past that, the
		-- legs take over (`_planRange`)
		local aim = math.atan2(-wx, -wz)
		return aim, 0, 0, 0
	end
	-- a leg
	local dl = math.max(math.sqrt(dx * dx + dz * dz), 1e-9)
	dx, dz = dx / dl, dz / dl
	local cy = self.fall + slope.side * math.pi * 0.5
	local cx, cz = -dz, dx
	if cx * -math.sin(cy) + cz * -math.cos(cy) < 0 then
		cx, cz = dz, -dx
	end
	-- the furthest off across the road can head and still keep its grade followable
	local gFollow = math.tan(math.rad(C.CruiseGrade)) * G.FollowGrade
	local steepest = if S > gFollow then math.asin(gFollow / S) else math.pi * 0.5
	-- the tilt down the slope off straight across that makes the mountain fall `gd` a stud
	-- along the road (negative: up it)
	local function tilt(gd: number): number
		if S <= 1e-9 then
			return if gd >= 0 then math.pi * 0.5 else -math.pi * 0.5
		end
		return math.asin(math.clamp(gd / S, -1, 1))
	end
	-- On a steep hillside, take a longer traverse to gain the same altitude.
	local gd = (slope.gd or 0) / (1 + G.LegGradeEase * S)
	-- (never up the slope: toward the leg above, it boxed the road in after a hairpin)
	local t = math.clamp(tilt(gd - catch), 0, math.rad(G.LegTiltMax))
	local hx, hz = cx * math.cos(t) + dx * math.sin(t), cz * math.cos(t) + dz * math.sin(t)
	-- every leg makes headway along the way on, at least `LegOnward` degrees of it (T-238):
	-- near a pass the slope runs sideways toward the peaks either side, and a leg across it
	-- there doubled back down below the one before and boxed the road in
	local on = hx * r.ux + hz * r.uz
	local least = math.sin(math.rad(R.LegOnward))
	-- WHERE THE SLOPE'S LEVEL LINE CURLS BACK (a bowl under a pass, the flank of a peak),
	-- the leg follows it the other way, forward, before forcing a heading up the slope.
	-- For the stretch the road is on (T-242) the leg goes over to the other way only when
	-- the way it is going heads back by `LegOnward` and the other on by as much, and stays
	-- there: until T-242 it took whichever way headed on further, section by section, and
	-- where the level line ran square to the way on that flickered, the heading jumping
	-- 100 to 180 degrees, no bend could follow it, and the road ran on straight, back the
	-- way it came and into the face (a jump in a quarter of the legs' sections)
	local ox, oz = -cx * math.cos(t) + dx * math.sin(t), -cz * math.cos(t) + dz * math.sin(t)
	local oon = ox * r.ux + oz * r.uz
	local swap
	if stretch then
		local sw = slope.swapped == true
		local mine, other = if sw then oon else on, if sw then on else oon
		if mine < -least and other > least then
			sw = not sw
		end
		slope.swapped = sw
		swap = sw
	else
		swap = on < least and oon > on
	end
	if swap then
		hx, hz, on = ox, oz, oon
	end
	if on < least then
		local px, pz = hx - on * r.ux, hz - on * r.uz
		local pl = math.max(math.sqrt(px * px + pz * pz), 1e-9)
		local c = math.cos(math.rad(R.LegOnward))
		hx, hz = r.ux * least + px / pl * c, r.uz * least + pz / pl * c
	end
	local aim = math.atan2(-hx, -hz)
	if stretch then
		-- CHECKED AGAINST h ITSELF (T-242): the heading above reads the face smoothed, with a
		-- third of its spurs, and where a spur's flank is steep that heading ran the road into
		-- it. Every heading `AimLocalStep` degrees apart within `AimLocalSwing` of it is tried
		-- on h, half and all of `AimLocalAhead` studs on: how far the road would still be off
		-- h there, climbing or falling as steeply as it may, plus `AimLocalTurnCost` studs a
		-- degree off the heading and `AimLocalBackCost` for heading straight back the way on
		local L = R.AimLocalAhead
		local best, bestCost = aim, math.huge
		local n = math.floor(R.AimLocalSwing / R.AimLocalStep + 0.5)
		for i = -n, n do
			local a = aim + math.rad(i * R.AimLocalStep)
			local ex, ez = -math.sin(a), -math.cos(a)
			local miss = 0
			for _, k in { 0.5, 1 } do
				local need = (followH(f, x + ex * L * k, z + ez * L * k, G.FollowRadius) - y) / (L * k)
				miss += math.max(0, math.abs(need) - gFollow) * L * k
			end
			local back = math.max(0, -(ex * r.ux + ez * r.uz))
			local cost = miss + R.AimLocalTurnCost * math.abs(i * R.AimLocalStep) + R.AimLocalBackCost * back
			if cost < bestCost then
				best, bestCost = a, cost
			end
		end
		aim = wrap(best)
	end
	local minLimit = math.rad(G.AimMinLimit)
	local down = math.clamp(steepest - t, minLimit, math.rad(M.LegHeadingLimit))
	local up = math.clamp(steepest + t, minLimit, math.rad(M.LegUphillLimit))
	-- the side the leg before is on: back from the way on (below, climbing)
	local upSign = if -dx * -math.cos(aim) + -dz * math.sin(aim) > 0 then 1 else -1
	return aim, down, up, upSign
end

local function pickBank(kt: number, radius: number?, b0: number, T: number, len: number, flat: boolean): { number }
	local C = Config.Spline
	local bt = 0
	if radius and not flat then
		bt = sign(kt) * math.rad(C.MaxBank) * math.min(1, C.FullBankRadius / radius)
	end
	-- the bank eases (smoothstep), whose steepest point is 1.5 times its average slope
	local knots = ramp(b0, bt, math.rad(C.MaxBankRate) / 1.5, T, len)
	return knots
end

-- Is this run of road clear of everything laid, and of itself? `knots` is the candidate
-- followed by its escape, relative to the road's current end.
function SplineGen._clear(self: Gen, knots: { number }, limitSetback: boolean?): boolean
	local sp = self.spline
	local x0, z0, yaw0, k0 = sp:tip()
	local s0 = sp.length
	local clear, sep = self.clearance, self.separation
	local c2 = clear * clear
	local own: { number } = {}
	-- on the grid's own spacing from the road's start (`Spline` files a point every
	-- `CheckStep` of s), so a section's points here are the ones it will be filed with
	local cs = Config.Spline.CheckStep
	local first = cs * (math.floor(s0 / cs + 1e-9) + 1) - s0
	local high = 0
	local range = self.ground.range
	-- (along a descent's leg, T-326, the setback is measured across the range, the way the
	-- leg makes headway: the leg itself may turn up toward a gorge's head. Its hairpin turns
	-- through the downhill side, on along the range, as every turn did)
	local ux, uz = range.ux, range.uz
	if self.headway and not self.turning then
		ux, uz = self.headway[1], self.headway[2]
	elseif self.setback then
		ux, uz = self.setback[1], self.setback[2]
	end
	return walk(x0, z0, yaw0, k0, knots, cs, first, function(u, x, z)
		local s = s0 + u
		if limitSetback then
			local on = (x - x0) * ux + (z - z0) * uz
			high = math.max(high, on)
			if high - on > Config.Range.ContourSetback then return false end
		end
		if sp:crowded(x, z, s, clear, sep) then
			return false
		end
		for j = 1, #own, 3 do
			if s - own[j] > sep then
				local dx, dz = own[j + 1] - x, own[j + 2] - z
				if dx * dx + dz * dz < c2 then
					return false
				end
			end
		end
		local n = #own
		own[n + 1], own[n + 2], own[n + 3] = s, x, z
		return true
	end)
end

-- Append the escape to a section's curvature knots: ease to straight, then run straight.
local function withEscape(knots: { number }, kt: number): { number }
	local out = table.clone(knots)
	local len = knots[#knots - 1]
	local Te = transition(kt, 0)
	if Te > 0 then
		table.insert(out, len + Te)
		table.insert(out, 0)
	end
	table.insert(out, len + Te + Config.Spline.EscapeLength)
	table.insert(out, 0)
	return out
end

-- Check the same exit the terrain survey sees. A turn may briefly wind back around
-- its apex. Its exit must lead onto fresh hillside, away from earlier switchbacks.
function SplineGen._exitClear(self: Gen, knots: { number }, kt: number): boolean
	local exit = withEscape(knots, kt)
	local _, _, yaw, k0 = self.spline:tip()
	local heading = yawAfter(yaw, k0, exit)
	local range = self.ground.range
	-- (along a descent's leg, T-326, headway is across the range: the leg may turn up toward a
	-- gorge's head, back toward the mountain, to cross where it is shallow)
	local wx, wz = range.ux, range.uz
	if self.headway then
		wx, wz = self.headway[1], self.headway[2]
	end
	if -math.sin(heading) * wx - math.cos(heading) * wz < -math.sin(math.rad(Config.Range.LegOnward)) then
		return false
	end
	-- (a descent's hairpin needs less straight road clear past it: the next leg is surveyed
	-- clear of old road from its exit, T-326)
	exit[#exit - 1] = exit[#exit - 3] + (if self.turning and self.setback then Config.Range.TraverseExit else Config.Range.ContourExit)
	return self:_clear(exit, true)
end

-- Survey a bend and its exit while there is still room to turn. Simulate a vertical
-- curve on the natural ground. A short steep patch fits within the pitch allowance;
-- a long ascent at that pitch still incurs a cost, as does a cut on BOTH shoulders.
local function contourCost(self: Gen, knots: { number }, best: number?, bearing: (({ number }, number, number) -> number)?): (number, number, number)
	local C, R = Config.Spline, Config.Range
	local f = self.ground
	local x, z, yaw, k0, grade, _, y = self.spline:tip()
	local step = R.ContourSample
	local peakGrade = math.tan(math.rad(C.MaxGrade))
	local cruise = math.tan(math.rad(R.ContourGrade))
	local shoulder = Config.Road.Width * 0.5 + 12
	local path = withEscape(knots, knots[#knots])
	path[#path - 1] = path[#path - 3] + R.ContourLook
	local positions = table.create(2 * math.floor(path[#path - 1] / step))
	local endX, endZ = x, z
	walk(x, z, yaw, k0, path, step, step, function(u, px, pz)
		if u <= knots[#knots - 1] + step * 0.5 then endX, endZ = px, pz end
		table.insert(positions, px)
		table.insert(positions, pz)
		return true
	end, true)
	local direction = if bearing then bearing(knots, endX, endZ) else 0
	local limit = (best or math.huge) - direction
	if limit <= 0 then return math.huge, endX, endZ end
	local previous = Ground.h(f, x, z)
	local climb, descent, worst, sum = 0, 0, 0, 0
	local lastBanks, bankCost = 0, 0
	local usedClimb, usedDescent = self.excessClimb, self.excessDescent
	local n = math.max(1, #positions / 2)
	for i = 1, #positions, 2 do
		local u = (i + 1) * 0.5 * step
		local px, pz = positions[i], positions[i + 1]
		local terrain = Ground.h(f, px, pz)
		local lo = -pitchLimit(usedDescent, step, cruise, peakGrade)
		local hi = pitchLimit(usedClimb, step, cruise, peakGrade)
		local want = math.clamp(2 * (terrain - y) / step - grade, lo, hi)
		local nextGrade = grade + math.clamp(want - grade, -C.MaxGradeRate * step, C.MaxGradeRate * step)
		local roadRise = 0.5 * (grade + nextGrade) * step
		usedClimb = math.max(0, usedClimb + roadRise - cruise * step)
		usedDescent = math.max(0, usedDescent - roadRise - cruise * step)
		y += roadRise
		grade = nextGrade
		local rise = terrain - previous
		previous = terrain
		climb = math.max(0, climb + rise - step * cruise)
		descent = math.max(0, descent - rise - step * cruise)
		local heading = yawAlong(yaw, k0, path, u)
		if ((i - 1) / 2 + 1) % 5 == 0 then
			local banks = Gorge.along(f, px, pz, -math.sin(heading), -math.cos(heading), terrain)
			-- A brief cross-cut can be clear again on its far bank. A curve aimed
			-- into the bed meets walls on consecutive soundings along its exit.
			bankCost += R.GorgeLocalCost * (0.25 * banks + math.min(lastBanks, banks)) * (200 / path[#path - 1])
			lastBanks = banks
		end
		local dx, dz = shoulder * math.cos(heading), -shoulder * math.sin(heading)
		local both = math.min(Ground.h(f, px - dx, pz - dz), Ground.h(f, px + dx, pz + dz)) - y
		local excavation = math.max(math.abs(terrain - y), both - 12)
		local cost = excavation + 0.8 * math.max(0, math.max(climb, descent) - 16)
		-- A bend farther ahead can still steer away. Give its warning enough weight
		-- to turn before the approach, while protecting the road being laid now.
		local weight = 1 - 0.45 * math.clamp((u - knots[#knots - 1]) / R.ContourLook, 0, 1)
		worst = math.max(worst, weight * cost)
		sum += weight * cost
		if bankCost + worst + 0.3 * sum / n >= limit then return math.huge, endX, endZ end
	end
	return direction + bankCost + worst + 0.3 * sum / n, endX, endZ
end

-- Compare actual drivable curves at the current tip. Each has to clear the old road
-- with room for its escape, including the far leg of a switchback.
function SplineGen._contour(self: Gen, original: Spline.Section): Spline.Section
	local C, R = Config.Spline, Config.Range
	local originalCost, originalX, originalZ = contourCost(self, original.k)
	local x, z, yaw, k0, g0, b0, y0 = self.spline:tip()
	local range = self.ground.range
	local t, v = Range.frame(range, x, z)
	local target = self:_target()
	local corridor = self.corridor
	local _, _, _, face = Range.at(range, t, v)
	if corridor and (corridor.ridge ~= target.k or t >= corridor.endT - 400 or corridor.fromFace ~= face) then
		corridor = nil
		self.corridor = nil
	end
	-- (along a descent's leg, T-326, the leg is the route: no corridor)
	local leg = if self.headway then self.leg else nil
	if leg then
		corridor = nil
	end
	local gorge = 0
	if not corridor and not leg then
		local fx, fz = -math.sin(yaw), -math.cos(yaw)
		for _, ahead in { 350, 850, 1350 } do
			local px, pz = x + fx * ahead, z + fz * ahead
			gorge = math.max(gorge, Gorge.along(self.ground, px, pz, fx, fz, Ground.h(self.ground, px, pz)))
		end
	end
	if not corridor and not leg and (gorge > 3 or originalCost > 2 * R.ContourTrigger) then
		corridor = ContourRoute.new(self.ground, x, z, yaw, target)
		self.corridor = corridor
	end
	local function headingCost(knots: { number }, endX: number, endZ: number): number
		local endYaw = yawAfter(yaw, k0, knots)
		local onward = -math.sin(endYaw) * range.ux - math.cos(endYaw) * range.uz
		if leg then
			local et, ev = Range.frame(range, endX, endZ)
			local at, av, miss = Traverse.ahead(leg, et, ev, R.TraverseLook)
			local wx, wz = Range.world(range, at, av)
			local aim = math.atan2(endX - wx, endZ - wz)
			return 0.48 * miss + 0.55 * math.deg(math.abs(wrap(endYaw - aim)))
		end
		if corridor then
			local et, ev = Range.frame(range, endX, endZ)
			local at, av, miss = ContourRoute.ahead(corridor, et, ev, 350)
			local wx, wz = Range.world(range, at, av)
			local aim = math.atan2(endX - wx, endZ - wz)
			return 0.48 * miss + 0.55 * math.deg(math.abs(wrap(endYaw - aim)))
		end
		return 50 * math.max(0, -onward) + 0.09 * math.deg(math.abs(wrap(endYaw - self.aim)))
	end
	local bestScore = originalCost + headingCost(original.k, originalX, originalZ)
	if bestScore <= R.ContourTrigger then return original end
	bestScore -= R.ContourGain
	local best: { number }?, bestK, bestRadius = nil, 0, nil
	local function try(knots: { number }?, kt: number, radius: number?)
		if not knots then return end
		-- (held to the climb's or descent's allowed straights, only one that fits, features/road-shape.md)
		if self.held and self.straight and not Straights.fits(self.straight, self.spline.length, yaw, k0, knots) then return end
		local score = contourCost(self, knots, bestScore, headingCost)
		if score < bestScore and self:_exitClear(knots, kt) then
			best, bestK, bestRadius, bestScore = knots, kt, radius, score
		end
	end
	try((curvatureKnots(k0, 0, nil, R.FollowStraight)), 0, nil)
	for _, degrees in R.ContourTurns do
		for _, radius in R.ContourRadii do
			for dir = -1, 1, 2 do
				local kt = dir / radius
				try((curvatureKnots(k0, kt, dir * math.rad(degrees), nil)), kt, radius)
			end
		end
	end
	if not best then return original end
	local kn = best :: { number }
	local len = kn[#kn - 1]
	self.stats.traverses += 1
	return {
		k = kn, len = len, g = (self:_followGrade(kn, g0, y0)),
		b = pickBank(bestK, bestRadius, b0, math.min(transition(k0, bestK), len), len, false),
		tag = if not bestRadius then "Straight" elseif bestRadius < 95 then "Hairpin" elseif bestRadius <= 340 then "Medium" else "Sweeper",
	}
end

-- One random candidate: a bend or a straight, its curvature knots, and whether its
-- heading (with its escape) stays inside the limit.
function SplineGen._candidate(self: Gen): (Spline.Section?, string?, number?, number?)
	local C = Config.Spline
	local rng = self.rng
	local sp = self.spline
	local _, _, yaw0, k0, g0, b0, y0 = sp:tip()
	local s0 = sp.length
	local limit = self.limit
	local rel = wrap(yaw0 - self.aim)

	local kt: number, knots: { number }?, len: number, radius: number?, tag: string
	local straight = self.lastWasBend and rng:NextNumber() < C.StraightChance
	-- (held to the climb's or descent's allowed straights, features/road-shape.md: a straight no
	-- longer than the run has room for, and a bend instead where it has less than the shortest)
	local room = if self.held then Config.Range.StraightGuard - self.held else nil
	if straight and room and room < C.StraightLength[1] then
		straight = false
	end
	if straight then
		local lo, hi = C.StraightLength[1], C.StraightLength[2]
		if room then
			hi = math.min(hi, room)
		end
		kt = 0
		knots, len = curvatureKnots(k0, 0, nil, lo + (hi - lo) * rng:NextNumber())
		tag = "Straight"
	else
		local kind = pickKind(self, s0)
		local dir: number
		if self.lastWasBend and rng:NextNumber() < C.SwitchbackChance then
			dir = -self.lastDir
		else
			-- lean back toward the stretch's heading the further it has strayed
			local pLeft = 0.5 - 0.45 * math.clamp(rel / limit, -1, 1)
			dir = if rng:NextNumber() < pLeft then 1 else -1
		end
		local r0, r1 = kind.radius[1], kind.radius[2]
		radius = r0 * (r1 / r0) ^ rng:NextNumber() -- even across the range in log terms
		local t0, t1 = kind.turn[1], kind.turn[2]
		local turn = math.rad(t0 + (t1 - t0) * rng:NextNumber())
		kt = dir / (radius :: number)
		-- keep the heading, with the escape's own easing, inside the limit
		local escapeTurn = 0.5 * kt * transition(kt, 0)
		local room = (if dir == self.upSign then self.limitUp else limit) - dir * (rel + escapeTurn)
		if turn > room then
			turn = room
		end
		if turn < math.rad(t0) * 0.5 then
			return nil, "heading"
		end
		knots, len = curvatureKnots(k0, kt, dir * turn, nil)
		tag = kind.name
	end
	if not knots then
		return nil, "heading"
	end
	-- the final word on the heading, from the knots themselves
	local yawEnd = yawAfter(yaw0, k0, knots)
	local escYaw = 0.5 * kt * transition(kt, 0)
	local off = wrap(yawEnd + escYaw - self.aim)
	if math.abs(off) > (if sign(off) == self.upSign then self.limitUp else limit) + 1e-6 then
		return nil, "heading"
	end
	-- (held, features/road-shape.md: only one that fits)
	if self.held and self.straight and not Straights.fits(self.straight, s0, yaw0, k0, knots) then
		return nil, "straight"
	end
	if not self:_exitClear(knots, kt) then
		return nil, "crowded"
	end
	local T = transition(k0, kt)
	local flat = rng:NextNumber() < C.UnbankedChance
	-- the grade follows the mountain (T-226), and how far off it the road still ends up goes
	-- back with the candidate, so one that follows it can be preferred (and how far off it
	-- the road ends, T-242)
	local g, off, _, _, endOff = self:_followGrade(knots, g0, y0)
	return {
		len = len,
		k = knots,
		g = g,
		b = pickBank(kt, radius, b0, math.min(T, len), len, flat),
		tag = tag,
	},
		nil,
		off,
		endOff
end

--------------------------------------------------------------------------------
-- The range: the road crosses its passes (T-238, features/mountain-range.md)
--------------------------------------------------------------------------------

-- The pass the road is heading for: on the ridge ahead of its end, the one `Ground.passAhead`
-- picks the first time the road is in front of that ridge, and kept until it has crossed it.
function SplineGen._target(self: Gen): { x: number, z: number, y: number, k: number }
	local f = self.ground :: Ground.Field
	local r = f.range :: Range.Range
	local x, z = self.spline:tip()
	local k = Range.ridgeAhead(r, x, z)
	local tgt = self.target
	if not tgt or tgt.k ~= k then
		local px, pz, py, pk = Ground.passAhead(f, x, z)
		tgt = { x = px :: number, z = pz :: number, y = py :: number, k = pk :: number }
		self.target = tgt
	end
	return tgt :: any
end

-- Whether the road can head straight for the pass from (x, z), height `y` (T-344, `Traverse.passClear`)
function SplineGen._passClear(self: Gen, x: number, z: number, y: number, tgt: { x: number, z: number, y: number, k: number }): boolean
	return Traverse.passClear(self.ground :: Ground.Field, x, z, y, tgt)
end

-- Plan the way to the pass ahead, a stretch and a turn at a time:
--   * CLIMBING (the road is on the face of the ridge the pass is on): if the pass is near
--     enough to climb to straight, at `DirectGrade` or less, head for it ("pass"); otherwise
--     a leg across the face, climbing, toward the pass's side, until it is `PassBand / 2`
--     past it across, then a turnaround onto the next leg the other way: switchbacks stacked
--     below the pass, as real passes have.
--   * COMING DOWN (the road is on the far face of the ridge behind, or on a valley floor):
--     legs coming down the same way, toward the next pass across.
-- A turnaround on a climb turns through the uphill side, and on a descent the downhill side.
-- Hairpins on steep ground are as tight as the road allows (`SteepHairpinRadius`), so it
-- spends as little as it can heading straight down or up the face (DECISIONS.md
-- 2026-11-15: hairpins hug the steep face).
function SplineGen._planRange(self: Gen)
	local M, G, R = Config.Spline.Mountain, Config.Spline.Ground, Config.Range
	local f = self.ground :: Ground.Field
	local r = f.range :: Range.Range
	local rng = self.prng
	local function between(range: { number }): number
		return range[1] + (range[2] - range[1]) * rng:NextNumber()
	end
	local plan = self.plan
	local x, z, _, _, _, _, y = self.spline:tip()
	local tgt = self:_target()
	local t, v = Range.frame(r, x, z)
	local pt, pv = Range.frame(r, tgt.x, tgt.z)
	local where = Ground.where(f, x, z)
	-- (past the valley floor, on the target ridge's own face: from the floor on, it is a climb)
	local climbing = where.ridge == tgt.k
	local sc = if climbing then -1 else 1
	self.stats.legs += 1
	local function stretch(len: number, what: string, sl: Slope, untilV: number?)
		table.insert(plan, { turn = false, what = what, aim = self.aim, limit = math.rad(M.LegHeadingLimit), left = len, slope = sl, untilV = untilV })
	end
	-- (a turnaround turns the short way round onto the next leg: legs tilt toward the way on,
	-- so that is through the uphill side on a climb and the downhill side coming down)
	local function turn(what: string, dir: number, radius: { number }, tag: string, sl: Slope)
		table.insert(plan, { turn = true, what = what, to = self.aim, dir = dir, radius = radius, tag = tag, window = self.aim, slope = sl, autoDir = true })
	end
	-- straight for the pass, when it is in reach (from a climb's legs, T-332, at up to
	-- `ClimbDirectGrade`: they end under the pass, short of where the old legs would)
	local dist = math.sqrt((pt - t) ^ 2 + (pv - v) ^ 2)
	local direct = if R.ClimbLegs then R.ClimbDirectGrade else R.DirectGrade
	if climbing and dist <= R.DirectReach and tgt.y - y <= dist * direct and self:_passClear(x, z, y, tgt) then
		stretch(dist + R.PassOver, "pass", { kind = "pass", side = self.legSide })
		return
	end
	-- which way across: toward the pass, or once within the band, the way the last leg did not go
	local function across(side: number): number
		-- how far a leg running `side` straight across the slope goes across the range (v) a stud
		local yaw = wrap(self.fall + side * (math.pi * 0.5))
		local _, dv = Range.frame(r, x - math.sin(yaw), z - math.cos(yaw))
		return dv - v
	end
	-- COMING DOWN (T-326): a leg surveyed across the face, ending in a hairpin where the
	-- hillside offers one; after that hairpin, the next leg the other way, down to the valley
	-- floor and across it. (A road that starts on a valley floor has come down nothing: its
	-- legs below head for the pass, as before.)
	if climbing then
		self.descending = false
	elseif where.kind ~= "valley" then
		self.descending = true
	end
	-- CLIMBING IN LEGS (T-332): a climb's legs are surveyed across the face as a descent's are,
	-- up toward the pass, each ending in a hairpin through the uphill side (`Range.Climb...`)
	if self.descending or (climbing and R.ClimbLegs) then
		local _, _, yaw = self.spline:tip()
		local dirV = self.nextDirV
		self.nextDirV = nil
		-- (old road, bar the last few hundred studs the leg starts from, is out of bounds)
		local sp, s0 = self.spline, self.spline.length
		local clear = self.clearance + R.TraverseClear
		local function blocked(px: number, pz: number): boolean
			return sp:crowded(px, pz, s0, clear, R.TraverseFromTip) ~= nil
		end
		local leg = Traverse.plan(f, x, z, y, yaw, dirV, tgt, blocked, climbing, clear)
		if leg then
			self.leg = leg
			local legSide = if across(1) * leg.dirV > 0 then 1 else -1
			local legSlope: Slope = { kind = "traverse", side = legSide }
			stretch(leg.length * 1.5, "traverse", legSlope)
			if leg.hairpin then
				local grade = if climbing then R.ClimbGrade else R.TraverseGrade
				local nextLeg: Slope = { kind = "return", side = -legSide, gd = math.tan(math.rad(grade)), dirV = -leg.dirV, climb = climbing }
				turn("turnaround", legSide, leg.radius, "Hairpin", nextLeg)
				plan[#plan].nextDirV = -leg.dirV
				plan[#plan].traverse = true
				plan[#plan].climb = climbing
				plan[#plan].crest = leg.crest
				-- ON STEEPER GROUND, A TIGHT ONE (T-337): the leg is left its lead and side by side
				-- run short of its end, so the shape's turn lands where the survey put the hairpin
				-- (on a climb only if `TightHairpin.OnClimbs`, T-332)
				local TH = Config.TightHairpin
				if (not climbing or TH.OnClimbs) and leg.siteSlope >= math.tan(math.rad(TH.DescentFace)) and s0 + leg.length - self.tightLast >= TH.Gap then
					plan[#plan].tightWanted = true
					plan[#plan].legSlope = legSlope
					plan[#plan - 1].arrive = R.TraverseArrive + self:_tightReach()
				end
				self.legSide = -legSide
			else
				self.legSide = legSide
			end
			-- the leg's weave (T-337), gone short of where its stretch ends
			do
				local w = self.wrng
				local amp = R.TraverseWeave[1] + (R.TraverseWeave[2] - R.TraverseWeave[1]) * w:NextNumber()
				local wave = R.TraverseWeaveWave[1] + (R.TraverseWeaveWave[2] - R.TraverseWeaveWave[1]) * w:NextNumber()
				amp = math.min(amp, R.TraverseWeaveLean * wave / (2 * math.pi))
				local legItem = if leg.hairpin then plan[#plan - 1] else plan[#plan]
				local arrive = legItem.arrive or R.TraverseArrive
				self.weave = { amp = amp, wave = wave, phase = w:NextNumber() * 2 * math.pi, upTo = leg.length - arrive - R.TraverseWeaveOut }
				-- (a climb's weaves only as far as `ClimbWeaveOff` allows, T-332: swung up and down
				-- the face it climbs, the road climbs faster than it can on every swing up)
				-- (with `ClimbFlow` on, DR-16, a climb's leg keeps to a line planned along it from
				-- the hillside: linked bends and smaller ones, `Road/SplineClimbFlow`)
				if climbing and R.ClimbFlow then
					self.weave = ClimbFlow.weave(f, leg, self.weave.upTo, self.frng, blocked)
					if self.weave then
						self.stats.flowLegs += 1
					end
				elseif climbing and R.ClimbWeaveOff <= 0 then
					self.weave = nil
				end
			end
			return
		end
		-- (no climbing leg found: the old legs take this stretch, and nothing of the last leg is kept)
		if climbing then
			self.leg = nil
			-- TURNED THE WRONG WAY (T-332): heading away from where a climb's leg can go (after
			-- the old legs' turnaround, or coming off the valley floor), the road turns round
			-- first, through the uphill side, and the leg is surveyed from that hairpin's exit
			-- (no more than once in `ClimbTurnFirstGap`, so it never circles)
			-- (and after a hairpin whose next leg cannot climb, `ClimbTurnAgain`: a second hairpin
			-- straight on, a stack up a headwall)
			if (dirV == nil or R.ClimbTurnAgain) and s0 - (self.turnFirstAt or -math.huge) >= R.ClimbTurnFirstGap then
				local back = Traverse.plan(f, x, z, y, wrap(yaw + math.pi), nil, tgt, blocked, true, clear)
				if back then
					self.turnFirstAt = s0
					local steep = where.slope >= Config.Spline.Ground.SlopeSteep
					local nextLeg: Slope = { kind = "return", side = -self.legSide, gd = math.tan(math.rad(R.ClimbGrade)), dirV = back.dirV, climb = true }
					turn("turnaround", self.legSide, if steep then R.SteepHairpinRadius else M.HairpinRadius, "Hairpin", nextLeg)
					plan[#plan].nextDirV = back.dirV
					plan[#plan].traverse = true
					plan[#plan].climb = true
					plan[#plan].crest = tgt.k
					self.legSide = -self.legSide
					return
				end
			end
		end
	end
	local side = self.legSide
	local half = R.PassBand * 0.5
	if math.abs(pv - v) > half then
		side = if across(1) * (pv - v) > 0 then 1 else -1
	end
	local dirV = if across(side) > 0 then 1 else -1
	local untilV = pv + dirV * half
	local len = math.clamp(math.abs(untilV - v) * 1.15, R.LegMin, R.LegMax)
	local gd = between(G.LegGrade)
	stretch(len, "leg", { kind = "leg", side = side, gd = gd }, untilV)
	plan[#plan].untilDir = dirV
	-- (a climb where no leg across the face was found, T-332: the old leg runs only `ClimbRetry`
	-- studs, with no turnaround, and the climb's legs are surveyed again from there; run its whole
	-- length, up to `LegMax`, the old leg is where climbs dug their trenches)
	if climbing and R.ClimbLegs and R.ClimbRetry > 0 then
		plan[#plan].left = math.min(len, R.ClimbRetry)
		return
	end
	-- the turnaround, onto the next leg the other way: up through the uphill side on a climb
	local steep = where.slope >= Config.Spline.Ground.SlopeSteep
	local radius = if steep then R.SteepHairpinRadius else M.HairpinRadius
	local nextLeg: Slope = { kind = "leg", side = -side, gd = between(G.LegGrade) }
	turn("turnaround", sc * side, radius, "Hairpin", nextLeg)
	plan[#plan].climb = climbing
	self.legSide = -side
end

-- The way out when the road is about to box itself in on the range (T-238): every bend from
-- `RescueTurns` either way, on each of `RescueRadii`, the first (least turn, the end heading
-- most along the way on) that is clear with its escape. nil when none is.
function SplineGen._rescue(self: Gen): Spline.Section?
	local C, R = Config.Spline, Config.Range
	local f = self.ground :: Ground.Field
	local r = f.range :: Range.Range
	local _, _, yaw0, k0, g0, b0, y0 = self.spline:tip()
	local best: { number }?, bestKt, bestScore = nil, 0, -math.huge
	for _, deg in R.RescueTurns do
		for _, dir in { 1, -1 } do
			for _, radius in R.RescueRadii do
				local kt = dir / math.max(radius, C.MinRadius)
				local knots = curvatureKnots(k0, kt, dir * math.rad(deg), nil)
				if knots and self:_exitClear(knots, kt) then
					local yaw = yawAfter(yaw0, k0, knots) + 0.5 * kt * transition(kt, 0)
					local on = -math.sin(yaw) * r.ux - math.cos(yaw) * r.uz
					local score = on - deg / 360
					if score > bestScore then
						best, bestKt, bestScore = knots, kt, score
					end
					break
				end
			end
		end
	end
	if not best then
		return nil
	end
	local knots = best :: { number }
	local len = knots[#knots - 1]
	self.stats.escapes += 1
	return {
		len = len,
		k = knots,
		g = (self:_followGrade(knots, g0, y0)),
		b = pickBank(bestKt, 1 / math.abs(bestKt), b0, math.min(transition(k0, bestKt), len), len, false),
		tag = "Medium",
	}
end

-- THE MOUNTAIN FIRST (T-242): on the range, when no random section keeps the road within
-- `FollowMaxOff` of h, the one that best brings it back: a straight of `FollowStraight` studs,
-- every bend of `FollowTurns` either way on each of `FollowRadii`, and the random one that
-- came nearest (`nearest`: `nearOff` the furthest it strays, `nearEnd` how far off h it ends).
-- Each is judged on where it leads, running on straight `FollowLook` studs past it: how far
-- off h the road is there, half the furthest it strays on the way, `FollowAimCost` studs a
-- degree it ends past its aim's limit, and `FollowBackCost` for heading straight back the way
-- on (in proportion). Until T-242 the random one nearest h was laid, however far it strayed,
-- and when none was within its heading's limit an escape ran straight on: 1 000 studs and
-- more, back the way the road came and 100 to 290 studs into the face.
function SplineGen._follow(self: Gen, nearest: Spline.Section?, nearOff: number?, nearEnd: number?): Spline.Section?
	local C, R = Config.Spline, Config.Range
	local f = self.ground :: Ground.Field
	local r = f.range :: Range.Range
	local _, _, yaw0, k0, g0, b0, y0 = self.spline:tip()
	-- (along a descent's leg, T-326: headway is across the range, and every degree off the
	-- leg counts, so the road keeps to the leg rather than running down a spur's crest)
	local hw = self.headway
	local wx, wz = if hw then hw[1] else r.ux, if hw then hw[2] else r.uz
	local function headingCost(yaw: number): number
		local on = -math.sin(yaw) * wx - math.cos(yaw) * wz
		local off = math.deg(math.abs(wrap(yaw - self.aim)))
		local past = off - math.deg(self.limit)
		return R.FollowAimCost * math.max(0, past) + R.FollowBackCost * math.max(0, -on) + (if hw then R.TraverseFollowCost * off else 0)
	end
	-- how far off h the road is `FollowLook` on past a section with these knots (ending on
	-- curvature `kt`), and the furthest it strays on the way
	local function lead(knots: { number }, kt: number): (number, number)
		local ext = withEscape(knots, kt)
		ext[#ext - 1] = ext[#ext - 3] + R.FollowLook
		local _, worst, _, _, endOff = self:_followGrade(ext, g0, y0)
		return endOff, worst
	end
	local best: Spline.Section?, bestScore = nil, math.huge
	if nearest and nearOff and nearEnd then
		local kn = nearest.k
		local kt = kn[#kn]
		local e, w = lead(kn, kt)
		best = nearest
		bestScore = headingCost(yawAfter(yaw0, k0, kn) + 0.5 * kt * transition(kt, 0)) + math.abs(e) + 0.5 * math.max(w, nearOff)
	end
	local function try(knots: { number }?, kt: number, radius: number?)
		if not knots then
			return
		end
		-- (held to the climb's or descent's allowed straights, only one that fits, features/road-shape.md)
		if self.held and self.straight and not Straights.fits(self.straight, self.spline.length, yaw0, k0, knots) then
			return
		end
		local cost = headingCost(yawAfter(yaw0, k0, knots) + 0.5 * kt * transition(kt, 0))
		if cost >= bestScore then
			return
		end
		-- one fit for the section and the way on past it: the section's grade is its start
		local len = knots[#knots - 1]
		local ext = withEscape(knots, kt)
		ext[#ext - 1] = ext[#ext - 3] + R.FollowLook
		local gx, worst, _, _, e = self:_followGrade(ext, g0, y0)
		cost += math.abs(e) + 0.5 * worst
		if cost >= bestScore or not self:_exitClear(knots, kt) then
			return
		end
		-- (the grade's knots up to `len`, the last one cut there)
		local g: { number } = {}
		local s, v = 0, g0
		for j = 1, #gx, 2 do
			local s1, v1 = gx[j], gx[j + 1]
			if s1 >= len - 1e-6 then
				table.insert(g, len)
				table.insert(g, if s1 - s > 1e-9 then v + (v1 - v) * (len - s) / (s1 - s) else v1)
				break
			end
			table.insert(g, s1)
			table.insert(g, v1)
			s, v = s1, v1
		end
		if #g == 0 or g[#g - 1] < len - 1e-6 then
			table.insert(g, len)
			table.insert(g, v)
		end
		best = {
			len = len,
			k = knots,
			g = g,
			b = pickBank(kt, radius, b0, math.min(transition(k0, kt), len), len, false),
			tag = if radius then "Medium" else "Straight",
		}
		bestScore = cost
	end
	try((curvatureKnots(k0, 0, nil, R.FollowStraight)), 0, nil)
	for _, deg in R.FollowTurns do
		for _, dir in { 1, -1 } do
			for _, radius in R.FollowRadii do
				local kt = dir / math.max(radius, C.MinRadius)
				try((curvatureKnots(k0, kt, dir * math.rad(deg), nil)), kt, radius)
			end
		end
	end
	if best and best ~= nearest then
		self.stats.follows += 1
	end
	return best
end

-- How far up or down the face (along the range's `t`) the line a leg's road keeps to is
-- swung at `along` studs of the leg (T-337): its weave, grown in from the leg's start and
-- gone by `upTo`. 0 with no weave.
function SplineGen._weaveAt(self: Gen, along: number): number
	local w = self.weave
	if not w then
		return 0
	end
	if w.profile then
		return ClimbFlow.at(w :: any, along)
	end
	local R = Config.Range
	local function ease(x: number): number
		local t = math.clamp(x / R.TraverseWeaveIn, 0, 1)
		return t * t * (3 - 2 * t)
	end
	return w.amp * math.sin(2 * math.pi * along / w.wave + w.phase) * ease(along) * ease(w.upTo - along)
end

-- ALONG A DESCENT'S LEG (T-326): the leg was surveyed against the hillside already, so the
-- road keeps to it. Every curvature of `TrackRadii` either way (and straight), eased into and
-- held for each of `TrackHolds`, is judged where it ends: how far off the leg, how far its
-- heading is from a point `TraverseLook` on along the leg, and how sharply it still turns.
-- The best that is clear of old road with room for its escape is laid; nil when none is.
type TrackOption = { score: number, knots: { number }, kt: number, radius: number?, g: { number }?, fits: boolean, over: boolean?, extra: number? }
function SplineGen._track(self: Gen, kept: boolean?): Spline.Section?
	local C, R = Config.Spline, Config.Range
	local leg = self.leg :: Traverse.Leg
	local r = self.ground.range
	local x0, z0, yaw0, k0, g0, b0, y0 = self.spline:tip()
	local options: { TrackOption } = {}
	-- (the weave swings the road up and down the face, so off the hillside by about the face's
	-- fall over the swing: on steep ground it swings no further than `TraverseWeaveOff` would
	-- take it, T-337)
	local swing = 1
	-- (a climb's leg that flows, DR-16: its line was planned against the hillside already, and
	-- every option is judged on the earthwork it leaves, `ClimbFlow.earth`)
	local flow = leg.climb and self.weave ~= nil and self.weave.profile ~= nil
	local run = if flow then ClimbFlow.run(self.ground, self.spline) else 0
	if self.weave and not flow then
		local fall = math.tan(math.rad(Ground.where(self.ground, x0, z0).slope))
		local allow = if leg.climb then R.ClimbWeaveOff else R.TraverseWeaveOff
		swing = math.min(1, allow / math.max(self.weave.amp * fall, 1e-6))
	end
	-- HEADED OFF THE LEG (T-341): how far off it the road would be `TrackProject` studs on, held
	-- straight, past its weave's swing; a descent's leg (climbs keep to theirs) further off than
	-- `TrackProjectGate` judges each section on where it is headed too (below)
	local function headedOff(x: number, z: number, yaw: number, gone: number): number
		local on = math.max(0, R.TrackProject - gone)
		local pt, pv = Range.frame(r, x - math.sin(yaw) * on, z - math.cos(yaw) * on)
		local _, _, pmiss = Traverse.ahead(leg, pt, pv, 0)
		return math.max(0, pmiss - (if self.weave then swing * self.weave.amp else 0))
	end
	local project = R.TrackProjectCost > 0 and not leg.climb and headedOff(x0, z0, yaw0, 0) > R.TrackProjectGate
	-- HELD TO THE CLIMB'S OR DESCENT'S ALLOWED STRAIGHTS (features/road-shape.md): the best that
	-- fits (`Straights.fits`: it ends within `StraightGuard` or bends out of the run's band before
	-- the run is a long straight); none clear, the best turning at `StraightBreak` or tighter,
	-- else the best of the rest
	local guard = if self.held then self.straight else nil
	local function consider(kt: number, hold: number, radius: number?)
		local knots = curvatureKnots(k0, kt, nil, hold)
		if not knots then
			return
		end
		local ex, ez = x0, z0
		walk(x0, z0, yaw0, k0, knots, knots[#knots - 1], knots[#knots - 1], function(_, px, pz)
			ex, ez = px, pz
			return true
		end, true)
		local ye = yawAfter(yaw0, k0, knots)
		local et, ev = Range.frame(r, ex, ez)
		-- (the line kept to is the leg's, swung up or down the face by its weave, T-337)
		-- (aimed a quarter of its wave on while it weaves, not `TraverseLook`, which would cut
		-- across its bends)
		local look = if self.weave then math.min(R.TraverseLook, self.weave.wave * 0.25) else R.TraverseLook
		local nt, nv, _, along = Traverse.ahead(leg, et, ev, 0)
		local miss = math.sqrt((et - (nt + swing * self:_weaveAt(along))) ^ 2 + (ev - nv) ^ 2)
		local at, av = Traverse.ahead(leg, et, ev, look)
		at += swing * self:_weaveAt(along + look)
		local wx, wz = Range.world(r, at, av)
		local err = math.deg(math.abs(wrap(ye - math.atan2(ex - wx, ez - wz))))
		local score = miss + R.TrackHeadingCost * err + (if flow then R.ClimbFlowCurveCost else R.TrackCurveCost) * math.abs(kt) * 1000
		-- (and never far past the weave's own swing from the surveyed line: lagging a bend, the
		-- road overshot the next one, measured 90 studs off the leg the wrong way, in a cut)
		if self.weave then
			local stray = math.abs(et - nt) - (swing * self.weave.amp + R.TrackStrayTol)
			score += R.TrackStrayCost * math.max(0, stray)
		end
		-- (and where it is headed, T-341, once the road is headed off its leg: carried on straight
		-- to `TrackProject` studs from the section's start. Judged on its end alone, a short
		-- straight leaving the leg beat every bend back to it, which first carries the road on
		-- further; off a hairpin heading down the fall line, the road ran 400 to 670 studs off
		-- its leg, on 214 studs of fill across a gorge on seed 101)
		if project then
			score += R.TrackProjectCost * headedOff(ex, ez, ye, knots[#knots - 1])
		end
		local fits = if guard then Straights.fits(guard, self.spline.length, yaw0, k0, knots) else true
		table.insert(options, { score = score, knots = knots, kt = kt, radius = radius, g = nil :: { number }?, fits = fits })
	end
	for _, hold in R.TrackHolds do
		consider(0, hold, nil)
		for _, radius in R.TrackRadii do
			consider(1 / radius, hold, radius)
			consider(-1 / radius, hold, radius)
		end
	end
	local function best(list: { TrackOption }): TrackOption?
		table.sort(list, function(a, b)
			return a.score < b.score
		end)
		-- (and the best few, how far off the hillside each leaves the road, past `TrackOffTol`:
		-- the grade is worked out only for these, as it costs as much again as the rest)
		local function judge(o: TrackOption)
			local g, off, fill, cut, endOff = self:_followGrade(o.knots, g0, y0)
			o.g = g
			o.score += (if leg.climb then R.ClimbTrackOffCost else R.TrackOffCost) * math.max(0, off - R.TrackOffTol)
			if flow then
				local extra, over = ClimbFlow.earth(fill, cut, endOff, o.knots[#o.knots - 1], run)
				o.score += extra
				o.over = over
				o.extra = extra
			end
		end
		for i = 1, math.min(if flow then R.ClimbFlowCheck else R.TrackOffCheck, #list) do
			judge(list[i])
		end
		table.sort(list, function(a, b)
			return a.score < b.score
		end)
		if not flow then
			for _, o in list do
				if self:_exitClear(o.knots, o.kt) then
					return o
				end
			end
			return nil
		end
		-- (along a flowing climb leg, DR-16: one judged within the guard's limits first, then the
		-- rest judged as they are reached, `ClimbFlowCheck` more at most; one past the limits only
		-- if nothing else is clear, judged as without the guard: in a trench the least earthwork
		-- is straight up the fall line, and the road would follow it out of its leg)
		local judged, extra = {}, 0
		for _, o in list do
			if o.g == nil and extra < R.ClimbFlowCheck then
				judge(o)
				extra += 1
			end
			if o.over then
				table.insert(judged, o)
			elseif o.g ~= nil and self:_exitClear(o.knots, o.kt) then
				return o
			end
		end
		table.sort(judged, function(a, b)
			return a.score - (a.extra or 0) < b.score - (b.extra or 0)
		end)
		for _, o in judged do
			if self:_exitClear(o.knots, o.kt) then
				return o
			end
		end
		for _, o in list do
			if o.g == nil and self:_exitClear(o.knots, o.kt) then
				return o
			end
		end
		return nil
	end
	local o: TrackOption?
	if guard then
		local fit: { TrackOption }, turning: { TrackOption }, rest: { TrackOption } = {}, {}, {}
		for _, opt in options do
			table.insert(if opt.fits then fit elseif math.abs(opt.kt) >= 1 / R.StraightBreak - 1e-12 then turning else rest, opt)
		end
		o = best(fit)
		if not o then
			o = best(turning) or best(rest)
			self.guardMiss = o ~= nil
		end
	else
		o = best(options)
	end
	if not o then
		return nil
	end
	-- (a flowing climb leg where nothing within the guard's limits is clear: the swing is dropped
	-- for half a wave on and the options judged again, so the road keeps to the surveyed line
	-- there; past the limits still, the one laid is the best as if there were no guard)
	local weave = self.weave
	if flow and o.over and weave then
		local t0, v0 = Range.frame(r, x0, z0)
		local _, _, _, along = Traverse.ahead(leg, t0, v0, 0)
		if not kept and along > (weave.trim :: number) then
			weave.trim = along + 0.5 * weave.wave
			return self:_track(true)
		end
		weave.trim = math.max(weave.trim :: number, along + 0.5 * weave.wave)
		self.stats.flowOver += 1
	end
	local kn = o.knots
	local len = kn[#kn - 1]
	self.stats.tracked += 1
	return {
		k = kn,
		len = len,
		g = o.g or (self:_followGrade(kn, g0, y0)),
		b = pickBank(o.kt, o.radius, b0, math.min(transition(k0, o.kt), len), len, false),
		tag = if not o.radius then "Straight" elseif o.radius < 95 then "Hairpin" elseif o.radius <= 340 then "Medium" else "Sweeper",
	}
end

-- Detached tables prevent speculative append/terrain choices from touching live state.
local function copyTables(value: any): any
	if type(value) ~= "table" then return value end
	local out=table.clone(value)
	for k,v in value do if type(v)=="table" then out[k]=copyTables(v) end end
	return out
end

-- Plan samples are immutable before the candidate; overlay them instead of copying an
-- hour of road for each radius. Hash buckets are copied on first read, before append
-- can add to one. All other tracks/spans are small mutable tables and get their own copy.
local function forkSpline(source: Spline.Spline): Spline.Spline
	local out=table.clone(source)
	for k,v in source do
		if type(v)=="table" and k~="X" and k~="Z" and k~="hash" and k~="mountain" then out[k]=copyTables(v) end
	end
	out.X=setmetatable({}, {__index=source.X})
	out.Z=setmetatable({}, {__index=source.Z})
	out.hash=setmetatable({}, {__index=function(t,key)
		local old=source.hash[key]
		if old then local bucket=table.clone(old);rawset(t,key,bucket);return bucket end
		return nil
	end})
	return out
end
-- Decorate and append to a detached copy, using cloned scenery streams. The real
-- generator consumes these draws only after a turn has been selected. Global s, the
-- incoming curvature/grade/bank and edge hysteresis are all preserved.
function SplineGen._fitTurn(self: Gen, sec: Spline.Section, item: Item)
	local preview=table.clone(self)
	preview.spline=forkSpline(self.spline)
	preview.stats=table.clone(self.stats)
	preview.runoff=table.clone(self.runoff)
	preview.trng=self.trng:Clone(); preview.grng=self.grng:Clone()
	preview.xrng=self.xrng:Clone(); preview.crng=self.crng:Clone()
	preview.dress=nil -- the preview is the road only: nothing is dressed (T-327)
	-- its width too (DR-8), from a copy of what the width remembers, so the preview is
	-- as wide as the road the commit lays
	preview.widthMemo=table.clone(self.widthMemo)
	local proposed=copyTables(sec)
	preview:_terrain(proposed)
	preview:_carve(proposed)
	preview:_width(proposed)
	preview.spline:append(proposed)
	return SplineTurnFit.measure(preview.spline,self.spline.length,preview.spline.length)
end

-- A TIGHT HAIRPIN (T-333, features/tight-hairpins.md) in place of a turnaround, now and then
-- (a descent's hairpin, or a climb's, which then climbs): the fixed shape `Road/TightHairpin` lays from the tip, its two legs side by side
-- with the island between them. Only where the face is steep enough to want one, far enough
-- from the last, near enough a half turn for its legs to run side by side, within
-- `MaxOff` of h, and clear of old road (its own legs are side by side on purpose: the shape
-- is checked against old road only, and its escape against everything). nil otherwise, and
-- the ordinary hairpin is laid as before.
-- How far a tight hairpin's turn starts past where its shape does (its lead and side by side
-- run, from a straight road), worked out once.
local tightReach: { [number]: number } = {}
function SplineGen._tightReach(self: Gen): number
	local r = tightReach[self.clearance]
	if not r then
		r = TightHairpin.build(0, 0, 0, 1, math.rad(30), 0, self.clearance).th[2] :: number
		tightReach[self.clearance] = r
	end
	return r
end

function SplineGen._tight(self: Gen, item: Item, needed: number): Spline.Section?
	local T = Config.TightHairpin
	local sp = self.spline
	local s0 = sp.length
	local function between(range: { number }): number
		return range[1] + (range[2] - range[1]) * self.hrng:NextNumber()
	end
	-- (a descent's leg planned to end in one, T-337, is held only to `Gap` from the last; the
	-- rest come now and then)
	if item.tightWanted then
		if s0 - self.tightLast < T.Gap then
			return nil
		end
	else
		if self.tightNext <= 0 then
			self.tightNext = between(T.First)
		end
		if s0 < self.tightNext then
			return nil
		end
	end
	-- (the next leg's heading: a half turn, or short of one by its tilt down the face)
	local short = math.pi - needed
	table.insert(self.stats.tightTurns, math.floor(math.deg(needed) + 0.5))
	local function refuse(why: string): nil
		self.stats.tightRefused += 1
		self.stats.tightWhy[why] = (self.stats.tightWhy[why] or 0) + 1
		return nil
	end
	if short < -math.rad(T.ShortOfHalf[1]) or short > math.rad(T.ShortOfHalf[2]) then
		return refuse("turn")
	end
	if item.climb and not T.OnClimbs then
		return refuse("climb")
	end
	local x0, z0, yaw0, k0, g0, b0, y0 = sp:tip()
	local face = Ground.where(self.ground, x0, z0).slope
	if face < T.MinFaceSlope then
		table.insert(self.stats.tightNotes, `gentle {math.floor(face)} deg`)
		return refuse("gentle")
	end
	-- (the grade it is built with is replaced below, from the mountain)
	local sec = TightHairpin.build(k0, g0, b0, item.dir :: number, short, g0, self.clearance)
	-- NEVER ON THE FLAT (T-337, the user: "they look weird when it's flat. it should only happen
	-- on steeper sections"): the mountain has to fall at least `MinFall` across the legs where
	-- their side by side run starts, so the island is a bank. (A steep face at the tip is not
	-- enough: one at 25 degrees there had its legs along the fall line, the ground between them
	-- falling 3 degrees.)
	do
		local pin, pout = sec.th[1], sec.th[4]
		local ax, az, bx, bz
		walk(x0, z0, yaw0, k0, sec.k, 4, 4, function(u, x, z)
			if not ax and u >= pin then
				ax, az = x, z
			end
			if u >= pout then
				bx, bz = x, z
				return false
			end
			return true
		end)
		if ax and bx then
			local across = math.max(math.sqrt((ax - bx) ^ 2 + (az - bz) ^ 2), 1)
			local fall = math.deg(math.atan(math.abs(Ground.h(self.ground, ax, az) - Ground.h(self.ground, bx, bz)) / across))
			if fall < T.MinFall then
				table.insert(self.stats.tightNotes, `flat: falls {math.floor(fall)} deg across the legs`)
				return refuse("flat")
			end
		end
	end
	-- THE GRADE FOLLOWS THE MOUNTAIN except where the legs are side by side. There it is held at
	-- the face's own: the height between where the two legs run beside each other, over the road
	-- between them, within `Grade` (the island is the bank between their heights, so this keeps
	-- it a bank). Before that, along the lead, and after it, past the side by side run, it eases
	-- toward the hillside `FollowLook` studs ahead, as every section's grade does, at
	-- `MaxGradeRate` and never past `MaxGrade`; it starts easing into the held grade in time
	-- to be on it where the legs come side by side.
	do
		local SC = Config.Spline
		local sIn, sOut = sec.th[1], sec.th[4]
		local pts: { { number } } = {}
		walk(x0, z0, yaw0, k0, sec.k, 8, 8, function(u, x, z)
			table.insert(pts, { u, Ground.h(self.ground, x, z) })
			return true
		end)
		local function hAt(u: number): number
			local i = math.clamp(math.floor(u / 8), 1, #pts)
			return pts[i][2]
		end
		local face = (hAt(sOut) - hAt(sIn)) / math.max(sOut - sIn, 1)
		local gt = math.clamp(face, -T.Grade, T.Grade)
		local rate = SC.MaxGradeRate
		local step, look = 16, T.FollowLook
		local lim = math.tan(math.rad(SC.MaxGrade))
		local knots: { number } = {}
		local u, y, g = 0, y0, g0
		local function go(gn: number, du: number)
			y += (g + gn) * 0.5 * du
			u += du
			g = gn
			table.insert(knots, u)
			table.insert(knots, g)
		end
		local function follow(du: number)
			local want = math.clamp((hAt(math.min(u + look, sec.len)) - y) / look, -lim, lim)
			go(g + math.clamp(want - g, -rate * du, rate * du), du)
		end
		-- along the lead, until it is time to ease into the held grade
		while u + step + math.abs(gt - g) / rate < sIn do
			follow(step)
		end
		if sIn - u > 1e-6 then
			local L = sIn - u
			-- (as near the held grade as the road can get by the side by side run)
			gt = g + math.clamp(gt - g, -rate * L, rate * L)
			go(gt, L)
		end
		go(gt, sOut - u)
		while u < sec.len - 1e-6 do
			follow(math.min(step, sec.len - u))
		end
		sec.g = knots
	end
	-- the mountain: how far the shape leaves the road off h, either way
	local G = Config.Spline.Ground
	local gk = sec.g
	local function yAt(u: number): number
		local y, s, g = y0, 0, g0
		for j = 1, #gk, 2 do
			local s1, g1 = gk[j], gk[j + 1]
			if u <= s1 then
				local gu = g + (g1 - g) * (u - s) / math.max(s1 - s, 1e-9)
				return y + (g + gu) * 0.5 * (u - s)
			end
			y += (g + g1) * 0.5 * (s1 - s)
			s, g = s1, g1
		end
		return y + g * (u - s)
	end
	local worst, worstU = 0, 0
	walk(x0, z0, yaw0, k0, sec.k, 8, 8, function(u, x, z)
		local d = yAt(u) - Ground.h(self.ground, x, z)
		local off = math.abs(d)
		if off > worst then
			worst, worstU = off, u
		end
		return true
	end)
	-- (a descent's, as far as its ordinary hairpin may be, T-337: on steeper ground the face
	-- falls further between the legs than the road can round the turn)
	if worst > (if item.traverse then Config.Range.TraverseTurnMaxOff else T.MaxOff) then
		table.insert(self.stats.tightNotes, `off h {math.floor(worst)} at {math.floor(worstU)} of {math.floor(sec.len)} (turn {math.floor(sec.th[2])}-{math.floor(sec.th[3])})`)
		return refuse("off h")
	end
	-- old road, and the escape past the shape against everything
	local clear, sep = self.clearance, self.separation
	local c2 = clear * clear
	local cs = Config.Spline.CheckStep
	local first = cs * (math.floor(s0 / cs + 1e-9) + 1) - s0
	local knots = table.clone(sec.k)
	table.insert(knots, sec.len + Config.Spline.EscapeLength)
	table.insert(knots, 0)
	local own: { number } = {}
	-- (the shape's legs are close only to each other, by its lead: old road keeps the whole
	-- clearance from all of it, and the escape past it from everything)
	local ok = walk(x0, z0, yaw0, k0, knots, cs, first, function(u, x, z)
		local s = s0 + u
		local hit = sp:crowded(x, z, s, clear, sep)
		if hit then
			table.insert(self.stats.tightNotes, `crowded at {math.floor(u)} of {math.floor(sec.len)} by road {math.floor(s0 - hit)} back`)
			return false
		end
		if u > sec.len then
			for j = 1, #own, 3 do
				if s - own[j] > sep then
					local dx, dz = own[j + 1] - x, own[j + 2] - z
					if dx * dx + dz * dz < c2 then
						return false
					end
				end
			end
		end
		local n = #own
		own[n + 1], own[n + 2], own[n + 3] = s, x, z
		return true
	end)
	if not ok then
		return refuse("crowded")
	end
	self.stats.tightHairpins += 1
	self.tightNext = s0 + sec.len + between(T.Every)
	self.tightLast = s0 + sec.len
	return sec
end

-- A planned turn lands on its heading and keeps the crossing/escape safety checks.
-- Sharp turns sample the final candidate hillside. Try the clear radii, choose the best
-- fit, or run on and try again at a new location. Location retries are bounded: when no
-- shape fits there either, retain the least obstructed clear turn and report that limit.
function SplineGen._turn(self: Gen, item: Item): (Spline.Section | string)?
	local C, M = Config.Spline, Config.Spline.Mountain
	local sp = self.spline
	local _, _, yaw0, k0, g0, b0, y0 = sp:tip()
	local dir, to = item.dir :: number, item.to :: number
	local needed = (dir * (to-yaw0)) % (2*math.pi)
	if needed>2*math.pi-math.rad(20) then needed-=2*math.pi end
	if needed<math.rad(3) then return "done" end
	-- now and then a turnaround is a tight hairpin (T-333). One a descent's leg was planned to
	-- end in (T-337) is tried where its turn lands at the leg's end, its lead and side by side
	-- run short of it; refused there, the road runs on to the leg's end for the ordinary one
	if item.what == "turnaround" then
		local tight = self:_tight(item, needed)
		if tight then
			return tight
		end
		if item.tightWanted then
			item.tightWanted = false
			return "later"
		end
	end
	local range=item.radius :: {number}
	local fit = M.TurnChecks and needed>=math.rad(M.TurnCheckAngle)
	local totalTries = if fit then M.TurnFitTries else M.TurnTries
	local best: Spline.Section? = nil
	local reading: any = nil
	for try=1,totalTries do
		local lo=if try>totalTries//2 then math.min(C.MinRadius,range[1]) else range[1]
		local radius=lo*(range[2]/lo)^self.rng:NextNumber()
		local kt=dir/radius
		local esc=.5*math.abs(kt)*transition(kt,0)
		local knots,len=curvatureKnots(k0,kt,dir*(needed-esc),nil)
		self.stats.tries+=1
		if knots then
			local yawEnd=yawAfter(yaw0,k0,knots)+dir*esc
			if math.abs(wrap(yawEnd-to))<math.rad(3) then
				local emitted = if fit then withEscape(knots,kt) else knots
				local emittedLen = emitted[#emitted-1]
				if self:_exitClear(emitted,if fit then 0 else kt) then
					local T=transition(k0,kt)
					local flat=self.rng:NextNumber()<C.UnbankedChance
					local bank=pickBank(kt,radius,b0,math.min(T,len),len,flat)
					if fit then
						-- Make the safe continuation real road, so its effect on the hill is
						-- present during fitting and cannot change just after the turn arrives.
						local tail=ramp(bank[#bank],0,math.rad(C.MaxBankRate)/1.5,0,emittedLen-len)
						for j=1,#tail,2 do table.insert(bank,len+tail[j]);table.insert(bank,tail[j+1]) end
					end
					-- the grade follows the mountain (T-228), and how far off it the turn leaves the
					-- road counts in its fit, so a turn a steep face would leave stranded is laid
					-- further on, where it fits. A turnaround is fitted to sit in a cut rather than on
					-- fill, and judged so (T-238, hairpins hug the steep face)
					local hug = item.what == "turnaround"
					local g, off, worstFill, worstCut = self:_followGrade(emitted, g0, y0, if hug then C.Ground.TurnFill else nil)
					if hug then
						off = math.max(worstFill, worstCut * C.Ground.TurnMaxOff / C.Ground.TurnMaxCut)
					end
					local sec={len=emittedLen,k=emitted,g=g,b=bank,tag=item.tag}
					-- Avoid committing a turnaround whose run-out already heads into rock.
					-- (a hairpin ending a descent's leg, T-326, sits where the leg's survey put it,
					-- and the next leg is surveyed from its exit)
					if not item.traverse and contourCost(self, emitted) > Config.Range.ContourTrigger * 3 then
						self.stats.hillChecked += 1
						self.stats.hillRejected += 1
						continue
					end
					if not fit then return sec end
					local r=self:_fitTurn(sec,item)
					r.off=off
					if off>C.Ground.TurnMaxOff then r.ok=false end
					r.score+=off
					self.stats.hillChecked+=1
					if not r.ok then self.stats.hillRejected+=1 end
					if not reading or (r.ok and not reading.ok) or (r.ok==reading.ok and r.score<reading.score) then best,reading=sec,r end
				else
					self.stats.rejectedCrowded+=1
				end
			end
		end
	end
	if best and reading then
		-- (a descent's hairpin, T-326, sits where its leg's survey put it: past the site the
		-- road runs onto ground nobody chose, so the best clear one is laid there unless it
		-- leaves the road more than `TraverseTurnMaxOff` off h; that one is refused)
		if item.traverse then
			if not reading.ok and (reading.off or 0) > (if item.climb then Config.Range.ClimbTurnMaxOff else Config.Range.TraverseTurnMaxOff) then
				item.hillRetries=(item.hillRetries or 0)+1
				return nil
			end
		elseif not reading.ok and (item.hillRetries or 0)<C.Ground.TurnRetries then
			item.hillRetries=(item.hillRetries or 0)+1
			return nil
		end
		table.insert(self.turnFits,{s0=sp.length,s1=sp.length+best.len,what=item.what,view=reading.view,cut=reading.cut,fill=reading.fill,retries=item.hillRetries or 0,relaxed=not reading.ok})
		self.stats.hillTurns+=1
		if not reading.ok then self.stats.hillRelaxed+=1 end
		return best
	end
	return nil
end
-- The next planned turn, or a bend that first brings the road back near the heading the
-- turn is planned from. nil when it is refused: the stretch before it then runs on.
function SplineGen._planned(self: Gen, item: Item): Spline.Section?
	local M = Config.Spline.Mountain
	local st = self.stats
	local yaw0 = select(3, self.spline:tip())
	-- the turn lands on the heading the mountain gives here (T-226), from the heading the
	-- stretch before it kept
	if item.slope then
		item.to = (self:_slopeAim(item.slope))
		if item.traverse then
			-- a descent's hairpin turns through the downhill side, the way on down the range,
			-- however near half a turn it is (T-326): through the uphill side it met the leg above
			local r = self.ground.range
			local bestDown = -math.huge
			for _, d in { 1, -1 } do
				local mid = yaw0 + d * ((d * ((item.to :: number) - yaw0)) % (2 * math.pi)) * 0.5
				local down = -math.sin(mid) * r.ux - math.cos(mid) * r.uz
				if down > bestDown then
					bestDown, item.dir = down, d
				end
			end
		elseif item.autoDir then
			local d = sign(wrap((item.to :: number) - yaw0))
			if d ~= 0 then
				item.dir = d
			end
		end
		if item.window then
			item.window = self.aim
		end
	end
	local window = item.window
	if window and math.abs(wrap(yaw0 - window)) > math.rad(M.TurnWindow) then
		local fix = self:_turn({
			turn = true,
			what = "straighten",
			to = window,
			dir = sign(wrap(window - yaw0)),
			radius = M.StraightenRadius,
			tag = "Medium",
		})
		-- (only if it keeps the road within `StraightenMaxOff` of h: unchecked, one ran the
		-- road 100 studs into the face just before a hairpin, T-242; the hairpin turns from
		-- whatever heading the road has)
		if typeof(fix) == "table" then
			local _, _, _, _, g0, _, y0 = self.spline:tip()
			local _, off = self:_followGrade((fix :: Spline.Section).k, g0, y0)
			if off > Config.Range.StraightenMaxOff then
				fix = nil
			end
		end
		if typeof(fix) == "table" then
			st.straightens += 1
			return fix :: Spline.Section
		end
	end
	do
		local sec = self:_turn(item)
		if sec == "later" then
			-- (a descent's tight hairpin refused short of the leg's end, T-337: on along the leg to
			-- its end, where the ordinary hairpin is laid as before)
			table.insert(self.plan, 1, { turn = false, what = "traverse", aim = self.aim, limit = self.limit, left = math.huge, slope = item.legSlope })
			return nil
		end
		if sec == "done" or typeof(sec) == "table" then
			table.remove(self.plan, 1)
			if item.what == "turnaround" then
				st.turnarounds += 1
				self.nextDirV = item.nextDirV
			end
			if typeof(sec) == "table" then
				local s0 = self.spline.length
				table.insert(self.turns, { s0, s0 + (sec :: Spline.Section).len, item.what })
				return sec :: Spline.Section
			end
			return nil
		end
	end
	-- refused: run on along the stretch before it, and try again further on
	st.turnsRefused += 1
	-- (a turn refused `GiveUp` times is dropped with the rest of the plan, and the way to the
	-- pass planned again from where the road has got to)
	item.refused = (item.refused or 0) + 1
	-- (a descent's hairpin is given up sooner: past its site the leg's survey has nothing to
	-- say, and the next leg is surveyed from where the road has got to, T-326)
	-- (a climb's, `ClimbGiveUp`, T-344: refused, the road ran on past the leg's end into the face)
	local giveUp = if item.traverse and item.climb then Config.Range.ClimbGiveUp elseif item.traverse then Config.Range.TraverseGiveUp else Config.Range.GiveUp
	if item.refused >= giveUp then
		table.clear(self.plan)
		return nil
	end
	table.insert(self.plan, 1, { turn = false, what = "wait", aim = self.aim, limit = self.limit, left = M.RetryAfter })
	return nil
end

-- Both the recorded drive and the range planner lay ordinary sections. Keep the
-- edge, runoff, bend history and clearance grid continuous when the recording ends.
local function lay(self: Gen, chosen: Spline.Section, started: number)
	self:_terrain(chosen)
	self:_carve(chosen)
	self:_commit(chosen)
	local bend = chosen.tag ~= "Straight" and chosen.tag ~= "Escape" and chosen.tag ~= "Start"
	if bend then
		table.insert(self.recent, chosen.tag :: string)
		if #self.recent > Config.Spline.RecentBends then
			table.remove(self.recent, 1)
		end
		for j = #chosen.k, 2, -2 do
			if chosen.k[j] ~= 0 then
				self.lastDir = sign(chosen.k[j])
				break
			end
		end
	end
	self.lastWasBend = bend and chosen.k[#chosen.k] ~= 0
	local ms = (os.clock() - started) * 1000
	self.stats.totalMs += ms
	self.stats.worstMs = math.max(self.stats.worstMs, ms)
end

-- Lay the next section. Returns it, or nil if the road is stalled.
function SplineGen.step(self: Gen): Spline.Section?
	local st = self.stats
	if st.stalled then
		return nil
	end
	local t0 = os.clock()
	if self.ground.range.basins then
		local _, _, _, _, grade, bank, height = self.spline:tip()
		local recorded = Seed7Drive.section(self.spline.length, bank)
		if recorded then
			recorded.g = (self:_followGrade(recorded.k, grade, height))
			lay(self, recorded, t0)
			return recorded
		end
	end
	local C = Config.Spline
	local sec: Spline.Section? = nil
	local planned = false
	-- HELD (features/road-shape.md): this climb's or descent's allowed long straights are used,
	-- so the section chosen next must fit (`Straights.fits`); a planned turn, the escape and a
	-- rescue are laid as ever
	local tracker = self.straight
	self.held = if tracker then Straights.held(tracker, self.spline.length) else nil
	self.guardMiss = false
	local fallback = false
	-- once the road has crossed the ridge it was heading for (T-238), what was planned to reach
	-- that pass is dropped and the way to the next one planned
	if self.target then
		local x, z = self.spline:tip()
		if Range.ridgeAhead(self.ground.range, x, z) ~= self.target.k then
			table.clear(self.plan)
		-- THE CLIMB SURVEYED FRESH (T-344): a road still on a descent's plan (its leg run on past
		-- the valley floor, or the old legs a descent fell back to) that reaches the face of the
		-- ridge ahead drops it there, and the climb's legs are surveyed from where it has got to.
		-- (a descent's old leg of 7 500 studs climbed a whole face on seed 2, walling in 400)
		elseif self.descending and Config.Range.ClimbFresh and #self.plan > 0 and not self.plan[1].turn
			and Ground.where(self.ground, x, z).ridge == self.target.k then
			table.clear(self.plan)
		end
	end
	if #self.plan == 0 then
		self:_planRange()
	end
	local item = self.plan[1]
	-- (a planned turn makes headway on along the range, as every turn did before T-326; the
	-- hairpin ending a descent's leg, across the range the way the next leg goes)
	self.headway = nil
	self.turning = item.turn
	self.setback = nil
	if item.turn and item.traverse and item.nextDirV then
		local r = self.ground.range
		self.headway = { item.nextDirV * r.uz, -item.nextDirV * r.ux }
		-- (its setback is measured down the face, square to the crest it falls from: on a face
		-- whose crest runs aslant, the way back across runs back along the range)
		local x, z = self.spline:tip()
		local t, v = Range.frame(r, x, z)
		-- (the crest the leg's face is from: behind on a descent, ahead on a climb, T-332)
		local k = item.crest or (if self.leg then self.leg.crest else self:_target().k - 1)
		local e = Config.Range.TraverseFrameSpan * 0.5
		local lean = (Range.ridgeT(r, k, v + e) - Range.ridgeT(r, k, v - e)) / (2 * e)
		local n = math.sqrt(1 + lean * lean)
		local dt, dv = 1 / n, -lean / n
		self.setback = { dt * r.ux + dv * r.uz, dt * r.uz - dv * r.ux }
	end
	if item.turn then
		local wasTraverse = item.traverse == true
		sec = self:_planned(item)
		planned = sec ~= nil
		item = self.plan[1]
		-- (a descent's next leg is surveyed from its hairpin's exit, next step, T-326)
		if not item and not (planned and wasTraverse) then
			self:_planRange()
			item = self.plan[1]
		end
	end
	if not planned and not item.turn then
		self.aim, self.limit = item.aim :: number, item.limit :: number
		-- the heading, and how far bends stray off it, from the mountain where the road is now
		-- (T-226); a wait keeps the stretch before it's kind. Across the slope the bends may
		-- stray less far uphill than down: toward the leg above is where the road would crowd
		-- itself
		local sl = item.slope or self.lastSlope
		if sl then
			self.lastSlope = sl
			local aim, down, up, upSign = self:_slopeAim(sl, true)
			self.aim = aim
			local leg = self.leg
			if sl.kind == "traverse" and leg then
				-- headway along a descent's leg is across the range (T-326)
				local r = self.ground.range
				self.headway = { leg.dirV * r.uz, -leg.dirV * r.ux }
			end
			if sl.kind == "leg" or sl.kind == "traverse" then
				self.limit, self.limitUp, self.upSign = down, up, upSign
			else
				self.limitUp, self.upSign = self.limit, 0
			end
		end
	end
	-- a candidate that leaves the road more than `FollowMaxOff` off the mountain gives way to
	-- one that follows it (T-226)
	local nearest: Spline.Section?, nearestOff, nearEnd = nil, math.huge, nil
	-- along a descent's leg, the section that keeps to it (T-326)
	local tracked = false
	if not planned and self.headway and self.leg then
		sec = self:_track()
		tracked = sec ~= nil
	end
	for _ = 1, if planned or tracked then 0 else C.CandidateTries do
		st.tries += 1
		local cand, why, off, endOff = self:_candidate()
		if cand and off and off > C.Ground.FollowMaxOff then
			st.offGround += 1
			if off < nearestOff then
				nearest, nearestOff, nearEnd = cand, off, endOff
			end
		elseif cand then
			sec = cand
			break
		elseif why == "crowded" then
			st.rejectedCrowded += 1
		else
			st.rejectedHeading += 1
		end
	end
	-- if none does, the section that best brings the road back to h (`_follow`, T-242)
	if not sec and not planned then
		sec = self:_follow(nearest, if nearest then nearestOff else nil, nearEnd)
		if sec and sec == nearest then
			st.offGroundLaid += 1
		end
	end
	if not sec and nearest then
		sec = nearest
		st.offGroundLaid += 1
	end
	if not sec then
		fallback = true
		-- the escape: checked when the section before this one was accepted
		local sp = self.spline
		local _, _, _, k0, g0, b0, y0 = sp:tip()
		local Te = transition(k0, 0)
		local len = Te + C.EscapeLength
		local knots = if Te > 0 then { Te, 0, len, 0 } else { len, 0 }
		-- an escape that is not clear, or whose own escape is not, is the road about to box
		-- itself in (T-238): any bend that gets it clear is taken first, and the way to the
		-- pass planned again from there
		local rescue: Spline.Section? = nil
		if not self:_exitClear(knots, 0) then
			rescue = self:_rescue()
		end
		if rescue then
			sec = rescue
			table.clear(self.plan)
		elseif not self:_clear(knots) then
			st.stalled = true
			warn(`SplineGen: the road is boxed in at {math.floor(sp.length)} studs (seed {self.seed}); it stops growing here`)
			return nil
		else
			st.escapes += 1
			-- a detour that has run into old road ends here, and the turn back onto the leg
			-- comes next (a sideways climb toward the leg above can otherwise box itself in)
			local head = self.plan[1]
			if head and not head.turn and head.what ~= "leg" and head.what ~= "traverse" then
				head.left = 0
			end
			if not self:_clear(withEscape(knots, 0)) then
				st.cornered += 1
			end
			sec = {
				len = len,
				k = knots,
				g = (self:_followGrade(knots, g0, y0)),
				b = pickBank(0, nil, b0, math.min(Te, len), len, true),
				tag = "Escape",
			}
		end
	end
	local chosen = if planned or tracked then sec :: Spline.Section else self:_contour(sec :: Spline.Section)
	if self.held and not planned then
		st.guarded += 1
		if fallback or self.guardMiss then
			st.guardFallbacks += 1
		end
	end
	lay(self, chosen, t0)
	-- a random section counts toward the stretch it was laid in
	local head = self.plan[1]
	if not planned and head and not head.turn then
		head.left = (head.left :: number) - chosen.len
		if head.untilV then
			local x, z = self.spline:tip()
			local _, v = Range.frame(self.ground.range, x, z)
			if (v - head.untilV) * (head.untilDir or 1) >= 0 then
				head.left = 0
			end
		end
		-- a descent's leg ends where the road reaches its end (T-326)
		local leg = self.leg
		if head.what == "traverse" and leg then
			local x, z = self.spline:tip()
			local t, v = Range.frame(self.ground.range, x, z)
			local _, _, _, at = Traverse.ahead(leg, t, v, 0)
			if at >= leg.length - (head.arrive or Config.Range.TraverseArrive) then
				head.left = 0
			end
			-- (a climb's leg, T-332, ends where the pass comes in reach, as the old legs did: the
			-- road heads straight for it from there, `_planRange`)
			if leg.climb then
				local R = Config.Range
				local tgt = self:_target()
				local _, _, _, _, _, _, y = self.spline:tip()
				local pt, pv = Range.frame(self.ground.range, tgt.x, tgt.z)
				local dist = math.sqrt((pt - t) ^ 2 + (pv - v) ^ 2)
				if dist <= R.DirectReach and tgt.y - y <= dist * R.ClimbDirectGrade and self:_passClear(x, z, y, tgt) then
					table.clear(self.plan)
					self.leg = nil
					return chosen
				end
			end
		end
		if (head.left :: number) <= 0 then
			table.remove(self.plan, 1)
		end
	end
	return chosen
end

-- Lay sections until the road reaches `s`. Returns how many were laid.
function SplineGen.extendTo(self: Gen, s: number): number
	local n = 0
	while self.spline.length < s do
		if not self:step() then
			break
		end
		n += 1
	end
	return n
end

return SplineGen
