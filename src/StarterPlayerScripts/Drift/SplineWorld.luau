--!strict
-- SplineWorld: the drift model's world questions answered from the spline road's own maths
-- (features/spline-road.md "Collision, from the curve", T-134; features/mountain-road.md
-- "Driving on it, from the maths", T-140).
--
-- The model asks four things of a world (`Model.World`): the ground under a point, how far
-- the car may move before a wall, which way is out of a wall it is in, and where a step's
-- face is. On the spline road NONE of them touches an instance. The road's mesh is purely
-- visual -- nothing collides with it, nothing can query it -- and every answer here is the
-- curve's arithmetic:
--
--   probe        the ground at the point's (s, d): the tarmac (`GripTarmac`), the grass
--                runoff either side (`GripGrass`, `ScoreGrass`), and past it the drawn
--                ground (below). The grass is `RoadLip` below the tarmac's edge (T-184), and
--                the car's springs take that step as they take any other (T-196,
--                `Suspension.ride`)
--   sweep        the walls: the drawn ground where it is too steep (below), and a K-rail on
--                the tarmac's edge where one stands. The car's footprint is six points (its
--                corners and the middle of each long side), and the step is cut where the
--                first of them would cross a wall. A grove's tree trunks (T-183) are
--                circles met by the whole box (`Road/SplineGrove`), and so are the corners
--                of each run of K-rail's two ends (DR-10)
--   penetration  the deepest point already past a wall, and the way back out
--   edge         nothing: the road has no steps
--
-- PAST THE RUNOFF, ON A MOUNTAIN ROAD, THE CAR DRIVES ON THE DRAWN GROUND (T-258,
-- features/car-edges.md): the mountain with the road pressed into it, the ground the player
-- sees (`Drift/OffRoadGround`, from `Road/Ground`). Until T-261 each side was secretly a rock
-- face (a wall at the grass's edge) or a cliff (nothing past it).
-- Gentle slopes and valleys are driven on like the grass; ground steeper than `WallAngle`
-- is a WALL to a car below its top (a cut beside the road, a rise on the mountain) and a
-- DROP to one above it, which it goes over and lands on the ground below. A road with no
-- mountain (a bare road, the tests' yardstick) is walled at its runoff's outer edge
-- (`BareWallHeight`), where the old barriers stood, and its grass carries on past it.
--
-- THERE ARE NO SIDE BARRIERS ANY MORE (T-140): running wide costs grip on the grass, then
-- the edge decides. The closing barrier behind the window stays, across the tarmac and both
-- runoffs, so nobody drives round it on the grass.
--
-- WRAPPED ROUND ANOTHER WORLD, not instead of it: the live world (`World.live`) still
-- answers wherever the spline does not -- the playground, the track, the garage -- and its
-- walls still count on the road, so anything solid that is ever put there is still solid.
-- The spline answers first wherever the car is over the road.
--
-- IT KEEPS ITS OWN `s`, the car's distance along the road, and starts every lookup from
-- it: two or three Newton steps, a few microseconds (`Road/Spline`). Only when that fails
-- -- a respawn, a teleport, the first step -- does it search the road's grid.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Spline = require(ReplicatedStorage.Shared.Road.Spline)
local SplineGrove = require(ReplicatedStorage.Shared.Road.SplineGrove)
local Model = require(script.Parent.Model)
local OffRoadGround = require(script.Parent.OffRoadGround)

local SplineWorld = {}

-- The same margin `Drift/World` keeps from a part it is pushed out of, for the same reason:
-- the car is held a hair clear of the line rather than exactly on it.
local PENETRATION_MARGIN = 0.05

-- How far past the widest runoff a point may be and still be asked about. A point further
-- out than this is not near the road at all.
local REACH_PAST_EDGE = 30

-- How a wall stop is counted.
local KIND_SIDE, KIND_KRAIL, KIND_CLOSING, KIND_TREE, KIND_GROUND = 1, 2, 3, 4, 5

local RAIL_SIDES = { 1, -1 }

-- WHAT WAS HIT, AND BY WHICH PART OF THE CAR (T-297, features/score-events.md "Contracts"):
-- handed to the model as `sweep`'s and `penetration`'s third and fourth returns, for the
-- score's grind events. LOOK ONLY: nothing here changes where the car may go. A bare road's
-- runoff wall and anything the live world stopped are "other"; the drawn ground too steep to
-- drive (a cut beside a mountain road) is "rock".
local KIND_NAMES = { [KIND_SIDE] = "other", [KIND_KRAIL] = "krail", [KIND_CLOSING] = "closing", [KIND_TREE] = "tree", [KIND_GROUND] = "rock" }
SplineWorld.KIND_NAMES = KIND_NAMES

-- The footprint's six outline points, as bits of the points mask (`Model.WALL_POINTS`):
-- 1 front right, 2 middle right, 3 rear right, 4 front left, 5 middle left, 6 rear left.
-- A point within this many studs, along the step, of the first one to cross is touching
-- too: a car square to a wall touches it with a whole side at once.
local TIE_STUDS = 0.1

export type Stats = {
	probes: number,
	hits: number,
	grass: number, -- probes that found grass
	gravel: number, -- probes that found gravel (a tight edge, T-181)
	searches: number, -- lookups that fell back to the grid
	sweeps: number,
	wallStops: number, -- a bare road's wall at its runoff's edge
	kRailStops: number,
	closingStops: number,
	treeStops: number, -- a grove's tree trunk (T-183)
	groundStops: number, -- ground too steep to drive, past the runoff (T-258)
	offRoad: number, -- probes that found the drawn ground past the runoff (T-258)
	pushes: number,
}

export type SplineWorld = Model.World & {
	spline: Spline.Spline,
	base: Model.World?,
	hint: number?,
	closing: number?,
	stats: Stats,
	-- the drawn ground past the runoff, on a mountain road (T-258); nil on a bare road
	offRoad: OffRoadGround.OffRoadGround?,
	setClosing: (s: number?) -> (),
	locate: (pos: Vector3) -> (number?, number?),
	-- how far past the tarmac's edge the nearest road is, out to `out` studs; nil further
	offBy: (pos: Vector3, out: number) -> number?,
	destroy: () -> (),
}

function SplineWorld.new(spline: Spline.Spline, base: Model.World?): SplineWorld
	local C = Config.Drift
	local R = Config.Road
	local T = Config.Spline.Terrain
	-- the tarmac's edge eases in and out along the road (DR-8): `spline:halfAt(s)` wherever an
	-- s is known; a search reaches for the widest it can be
	local reach = R.EdgeReach + T.RunoffMax + REACH_PAST_EDGE
	local rayTop = C.GroundRayUp
	local rayBottom = C.GroundRayUp - C.GroundRayLength
	-- the car's box, as `Drift/World` has it: its body, not its track
	local bw, bl = C.BodyWidth * 0.5, C.BodyLength * 0.5
	local bh = C.BodyHeight * 0.6 * 0.5
	local railT = T.KRailThickness
	-- THE DRAWN GROUND past the runoff (T-258), on a road cut into a mountain
	local O = C.OffRoad
	local off = if spline.mountain then OffRoadGround.new(spline, spline.mountain) else nil
	local tanWall = math.tan(math.rad(O.WallAngle))
	local wallStep = O.WallStep

	local self: any = {
		spline = spline,
		base = base,
		hint = nil,
		closing = nil,
		stats = {
			probes = 0,
			hits = 0,
			grass = 0,
			gravel = 0,
			searches = 0,
			sweeps = 0,
			wallStops = 0,
			kRailStops = 0,
			closingStops = 0,
			treeStops = 0,
			groundStops = 0,
			offRoad = 0,
			pushes = 0,
		},
		offRoad = off,
	}
	local stats: Stats = self.stats

	-- (s, d) of a plan point, from the hint when there is one, else by search. Returns nil
	-- for a point not within `reach` of the centre line.
	local function locate(x: number, z: number, hint: number?): (number?, number?)
		local s, d
		if hint then
			s, d = spline:projectFrom(x, z, hint)
		end
		if not s or not d or math.abs(d) > reach then
			stats.searches += 1
			s, d = spline:project(x, z, reach)
		end
		if not s or not d or math.abs(d) > reach then
			return nil, nil
		end
		return s, d
	end

	-- Is a point at (s, d) -- or nowhere near the road, with no (s, d) -- on the drawn
	-- ground rather than the road's own: past the runoff on `d`'s side, less `slack`.
	local function onDrawn(s: number?, d: number?, slack: number): boolean
		if not s or not d then
			return true
		end
		local side = if d >= 0 then 1 else -1
		return math.abs(d) > spline:halfAt(s, side) + spline:runoffAt(s, side) - slack
	end

	-- The drawn ground's height at (x, z), and its normal.
	local function drawn(x: number, z: number): (number, Vector3)
		local y, gx, gz = (off :: OffRoadGround.OffRoadGround).sample(x, z)
		return y, Vector3.new(-gx, 1, -gz).Unit
	end

	function self.locate(pos: Vector3): (number?, number?)
		local s, d = locate(pos.X, pos.Z, self.hint)
		if s then
			self.hint = s
		end
		return s, d
	end

	-- How far a point is from the road: past the tarmac's edge of the nearest road, any leg.
	-- Nil when no road is within `out` studs of the edge (T-258: the car is put back).
	function self.offBy(pos: Vector3, out: number): number?
		local s, d = locate(pos.X, pos.Z, self.hint)
		if not s or not d then
			s, d = spline:project(pos.X, pos.Z, R.EdgeReach + out)
		end
		if not s or not d then
			return nil
		end
		local over = math.abs(d) - spline:halfAt(s, if d < 0 then -1 else 1)
		if over > out then
			return nil -- (the search reaches for the widest road; this one is narrower here)
		end
		return math.max(over, 0)
	end

	function self.setClosing(s: number?)
		self.closing = s
	end

	------------------------------------------------------------------ the ground
	function self.probe(pos: Vector3): Model.Hit?
		stats.probes += 1
		local s, d = locate(pos.X, pos.Z, self.hint)
		if off and onDrawn(s, d, 0) then
			if s then
				self.hint = s
			end
			local y, normal = drawn(pos.X, pos.Z)
			local dy = y - pos.Y
			if dy <= rayTop and dy >= rayBottom then
				stats.hits += 1
				stats.offRoad += 1
				return { y = y, normal = normal, grip = C.GripGrass, score = C.ScoreGrass, surface = "grass" }
			end
		elseif s and d then
			local kind = spline:groundKind(s, d)
			self.hint = s
			local y = spline:terrainY(s, d)
			-- the same window a ground ray has: from GroundRayUp above the point down
			-- GroundRayLength. A car far under the road does not find it over its head.
			local dy = y - pos.Y
			if dy <= rayTop and dy >= rayBottom then
				stats.hits += 1
				if kind == Spline.TARMAC then
					return { y = y, normal = spline:normalAt(s, d), grip = C.GripTarmac, score = C.ScoreTarmac, surface = "tarmac" }
				end
				if kind == Spline.GRAVEL then
					stats.gravel += 1
					return { y = y, normal = spline:terrainNormal(s, d), grip = C.GripGravel, score = C.ScoreGravel, surface = "gravel" }
				end
				stats.grass += 1
				return { y = y, normal = spline:terrainNormal(s, d), grip = C.GripGrass, score = C.ScoreGrass, surface = "grass" }
			end
		end
		if base then
			return base.probe(pos)
		end
		return nil
	end

	------------------------------------------------------------------ the walls
	-- THE CAR'S BOX IS TILTED ON TO THE SURFACE, as `Drift/World` tilts it (T-073), so its
	-- shadow on the ground is what meets a wall: on a 10-degree bank its top corner leans
	-- out past its wheels by `bh x sin(10)`. Same two numbers `World.penetration` uses, from
	-- the ground's own normal; flat in the air, as there.
	local function boxReach(pos: Vector3, yaw: number): (number, number)
		local flatFwd, flatRight = Model.axes(yaw)
		local s, d = locate(pos.X, pos.Z, self.hint)
		local y: number, up: Vector3
		if off and onDrawn(s, d, 0) then
			y, up = drawn(pos.X, pos.Z)
		elseif not s or not d then
			return bw, bl
		else
			y, up = spline:terrainY(s, d), spline:terrainNormal(s, d)
		end
		if pos.Y - (y + C.RideHeight) > C.AirborneMargin then
			return bw, bl
		end
		local right = flatFwd:Cross(up)
		if right.Magnitude < 1e-4 then
			return bw, bl
		end
		right = right.Unit
		local fwd = up:Cross(right)
		local hw = bw * math.sqrt(right.X * right.X + right.Z * right.Z) + bh * math.abs(up:Dot(flatRight))
		local hl = bl * math.sqrt(fwd.X * fwd.X + fwd.Z * fwd.Z) + bh * math.abs(up:Dot(flatFwd))
		return hw, hl
	end

	-- The six points of the car's footprint at a position: corners and side middles.
	local SIDES = { { 1, 1 }, { 1, 0 }, { 1, -1 }, { -1, 1 }, { -1, 0 }, { -1, -1 } }
	local function footprint(pos: Vector3, yaw: number, out: { number })
		local fwd, right = Model.axes(yaw)
		local hw, hl = boxReach(pos, yaw)
		for i, p in SIDES do
			local ox = right.X * hw * p[1] + fwd.X * hl * p[2]
			local oz = right.Z * hw * p[1] + fwd.Z * hl * p[2]
			out[i * 2 - 1] = pos.X + ox
			out[i * 2] = pos.Z + oz
		end
	end

	-- Is a wall `height` tall, standing on the ground at (s, d), beside a car at `carY`? A
	-- car well above it (a jump) or well under it (fallen off the side) is not.
	local function standsBeside(s: number, d: number, height: number, carY: number): boolean
		local footY = spline:terrainY(s, d)
		return carY - bh < footY + height and carY + bh > footY - R.Thickness
	end

	-- THE SIDE WALL at (s, d), on a road with no mountain only (T-261): on d's side, at the
	-- runoff's outer edge. Its line is |d| = half + runoff(s); how far a point is inside it (positive is
	-- clear) and the way back toward the road. The runoff narrows and widens along the
	-- road, so the wall line leans: its normal carries that lean, which is what lets a car
	-- grind along a narrowing runoff rather than stick in it. (The tarmac's width eases too,
	-- DR-8: its lean is in the wall's.)
	local function sideWall(s: number, d: number): (number, Vector3)
		local side = if d >= 0 then 1 else -1
		local function edgeAt(sa: number): number
			return spline:halfAt(sa, side) + spline:runoffAt(sa, side)
		end
		local edge = edgeAt(s)
		local yaw = spline:yawAt(s)
		local rx, rz = math.cos(yaw), -math.sin(yaw)
		local fx, fz = -math.sin(yaw), -math.cos(yaw)
		local lean = (edgeAt(s + 0.5) - edgeAt(s - 0.5)) / math.max(0.2, 1 + spline:curvatureAt(s) * d)
		local n = Vector3.new(-side * rx + lean * fx, 0, -side * rz + lean * fz).Unit
		return edge - math.abs(d), n
	end

	local function sideWallStands(s: number, d: number, carY: number): boolean
		if off then
			return false -- the drawn ground decides (T-258)
		end
		local side = if d >= 0 then 1 else -1
		return standsBeside(s, side * (spline:halfAt(s, side) + spline:runoffAt(s, side)), T.BareWallHeight, carY)
	end

	-- THE DRAWN GROUND AS A WALL (T-258): a point of it steeper than `WallAngle` that stands
	-- more than `WallStep` above where the car's wheels touch (`RideHeight` under the car at
	-- `carY`). How far a point at (x, z) is short of it across the ground (the height still to
	-- climb, over the slope: positive is clear), the way back out (downhill, level), and the
	-- slope. Nil where the ground is not steep, or not past the runoff (less a stud).
	local function groundWall(x: number, z: number, s: number?, d: number?, carY: number): (number?, Vector3?, number)
		if not off or not onDrawn(s, d, 1) then
			return nil, nil, 0
		end
		local y, gx, gz = off.sample(x, z)
		local g = math.sqrt(gx * gx + gz * gz)
		if g <= tanWall then
			return nil, nil, g
		end
		local top = carY - C.RideHeight + wallStep
		return (top - y) / g, Vector3.new(-gx / g, 0, -gz / g), g
	end

	-- A K-RAIL is a slab on the tarmac's edge, `railT` thick: solid from both sides, as the
	-- closing barrier is, and the corners of its run's two ends are met by the whole box (below).
	--
	-- IT STANDS BESIDE THE CAR UNTIL THE CAR'S WHEELS CLEAR ITS TOP (DR-10), not its box. The
	-- box is only the middle of the body, `bh` either side of the car's middle, and a car that
	-- hits a rail on a banked bend leaves the ground: it was climbing the bank as it crossed it,
	-- and the hit stops the climb but not the body, which flies on up on its springs. Measured,
	-- a 140 studs/s hit at 60 degrees on a 6-degree bank: its box was over the rail's top a
	-- fifth of a second later, with its wheels still well below it, so the rail stopped standing
	-- for it and the drivetrain pushed its nose on into the rail.
	local function railBeside(s: number, side: number, carY: number): boolean
		local footY = spline:terrainY(s, side * spline:halfAt(s, side)) -- (the tarmac's edge there, DR-8)
		return carY - C.RideHeight < footY + T.KRailHeight and carY + bh > footY - R.Thickness
	end

	-- Is one standing at (s, d) for a car at `carY`?
	local function kRailStands(s: number, d: number, carY: number): (number?, number?)
		local side = if d >= 0 then 1 else -1
		local a, b = spline:kRailAt(s, side)
		if not a then
			return nil, nil
		end
		if not railBeside(s, side, carY) then
			return nil, nil
		end
		return a, b
	end

	-- WHICH SIDE OF A RAIL THE CAR IS ON, and so which face of it is the wall for EVERY point of
	-- the car: the car's middle decides (DR-10), `dc` its lateral (nil is a middle too far out to
	-- find, which is not the road's side). It used to be each point's own: whichever face the
	-- point started on. That is a trap. Anything that once put a point past the rail's middle --
	-- the run's end slipping between the outline points, the car bounced up over the top -- left
	-- that point held by the BACK face while the rest of the car was held by the front one, and
	-- the car sat astride the rail, stuck on it. Now a point past the face on the car's side,
	-- however far, is pushed back out of it.
	-- (`sc` the car's middle along the road: the tarmac's edge is read there, DR-8)
	local function onRoadSide(sc: number?, dc: number?, side: number): boolean
		return sc ~= nil and dc ~= nil and dc * side < spline:halfAt(sc, side) + railT * 0.5
	end

	-- Does the rail on `side` stop at `s`, rather than carry on as the next run? An end of a run
	-- another run carries on from is no end.
	local function railEnds(s: number, side: number, past: number): boolean
		return spline:kRailAt(s + past, side) == nil
	end

	-- THE CORNERS OF A RUN'S ENDS ARE MET BY THE CAR'S WHOLE BOX (DR-10), as a grove's trunks
	-- are (`Road/SplineGrove`), because the end of a rail is narrower than the gaps between the
	-- car's outline points: driven at along the road, it slipped between the two front corners
	-- and the car rode on up the rail astride it. With its two corners kept out of the box and
	-- the box's own corners kept out of the slab, nothing of either is ever inside the other.
	-- `ends` holds x, z, s and side for each corner near the car; looked for again only once the
	-- car has moved `ENDS_AGAIN` along the road, or the road has grown.
	local ENDS_REACH = 40 -- studs along the road either side of the car an end is looked for
	local ENDS_AGAIN = 10
	local ends: { number } = {}
	local endsAt, endsLength = math.huge, -1
	local function endsNear(s: number)
		if math.abs(s - endsAt) < ENDS_AGAIN and spline.length == endsLength then
			return
		end
		endsAt, endsLength = s, spline.length
		table.clear(ends)
		for _, side in RAIL_SIDES do
			local runs = spline:kRailsIn(s - ENDS_REACH, s + ENDS_REACH, side)
			for i = 1, #runs, 2 do
				for k = 0, 1 do
					local sEnd = runs[i + k]
					if railEnds(sEnd, side, if k == 0 then -0.05 else 0.05) then
						local cx, cz = spline:planAt(sEnd)
						local yaw = spline:yawAt(sEnd)
						local h = spline:halfAt(sEnd, side) -- (the tarmac's edge at the end, DR-8)
						for _, across in { h, h + railT } do
							table.insert(ends, cx + side * across * math.cos(yaw))
							table.insert(ends, cz - side * across * math.sin(yaw))
							table.insert(ends, sEnd)
							table.insert(ends, side)
						end
					end
				end
			end
		end
	end

	-- The gap between the car's box (centre px, pz; right and forward axes; half width and
	-- length) and an upright circle (tx, tz, radius; a point at 0): positive clear, negative
	-- overlapping; and the way the car goes to get clear (unit, flat). `Road/SplineGrove`'s,
	-- for its trunks.
	local function boxGap(px: number, pz: number, rx: number, rz: number, fx: number, fz: number, hw: number, hl: number, tx: number, tz: number, tr: number): (number, number, number)
		local ex, ez = tx - px, tz - pz
		local lx, lz = ex * rx + ez * rz, ex * fx + ez * fz
		local qx, qz = math.abs(lx) - hw, math.abs(lz) - hl
		local gx, gz, dist
		if qx > 0 or qz > 0 then
			local ox, oz = math.max(qx, 0), math.max(qz, 0)
			local m = math.sqrt(ox * ox + oz * oz)
			dist = m - tr
			gx, gz = ox / m * (if lx < 0 then -1 else 1), oz / m * (if lz < 0 then -1 else 1)
		elseif qx > qz then
			dist, gx, gz = qx - tr, if lx < 0 then -1 else 1, 0
		else
			dist, gx, gz = qz - tr, 0, if lz < 0 then -1 else 1
		end
		return dist, -(gx * rx + gz * fx), -(gx * rz + gz * fz)
	end

	local function lateralNormal(s: number, side: number): Vector3
		local yaw = spline:yawAt(s)
		return Vector3.new(side * math.cos(yaw), 0, side * -math.sin(yaw))
	end

	-- THE CLOSING BARRIER IS A SLAB, `CLOSING_DEPTH` studs thick, its front face at `closing`:
	-- solid from both sides, as the piece road's box is. A car in front of it cannot reverse
	-- through it, and a car left behind it (the slower of two players: the barrier follows
	-- whoever is furthest) is stopped at its back face rather than being pushed through to
	-- the front. Measured from the front face, positive ahead. It reaches across the tarmac
	-- and the runoff either side, to the edges.
	local CLOSING_DEPTH = 1
	local function closingMargin(x: number, z: number): (number?, Vector3?)
		local sc = self.closing
		if not sc then
			return nil, nil
		end
		local cx, cz = spline:planAt(sc)
		local yaw = spline:yawAt(sc)
		local fx, fz = -math.sin(yaw), -math.cos(yaw)
		local ex, ez = x - cx, z - cz
		-- only across the road and its runoff: the plane is not infinite
		local lateral = ex * math.cos(yaw) - ez * math.sin(yaw)
		local side = if lateral >= 0 then 1 else -1
		if math.abs(lateral) > spline:halfAt(sc, side) + spline:runoffAt(sc, side) + T.EdgeDepth + 1 then
			return nil, nil
		end
		return ex * fx + ez * fz, Vector3.new(fx, 0, fz)
	end

	local fromPts: { number } = table.create(12, 0)
	local toPts: { number } = table.create(12, 0)
	-- each outline point's earliest crossing this sweep (T-297), for the points mask
	local pointT: { number } = table.create(6, math.huge)

	-- The first moment, as a share of the step, at which any footprint point crosses a
	-- wall, that wall's normal, and what kind of wall it was; and (T-297, look only) which
	-- outline points touch at that moment, as a mask.
	local function firstContact(from: Vector3, to: Vector3, yaw: number): (number?, Vector3?, number, number)
		footprint(from, yaw, fromPts)
		footprint(to, yaw, toPts)
		local hint = self.hint
		-- the car's middle: which side of each rail it is on (DR-10)
		local sc, dc = locate(from.X, from.Z, hint)
		local best, bestN, bestKind = math.huge, nil :: Vector3?, 0
		local point = 0 -- the outline point being asked about; 0 is the whole box (a tree)
		for k = 1, 6 do
			pointT[k] = math.huge
		end
		local function consider(m0: number, m1: number, n: Vector3, kind: number)
			if m1 >= 0 then
				return
			end
			local t
			if m0 <= 0 then
				if m1 >= m0 then
					return -- already in, and coming out: penetration's business
				end
				t = 0
			else
				t = m0 / (m0 - m1)
			end
			if point > 0 and t < pointT[point] then
				pointT[point] = t
			end
			if t < best then
				best, bestN, bestKind = t, n, kind
			end
		end
		for i = 1, 6 do
			point = i
			local x0, z0 = fromPts[i * 2 - 1], fromPts[i * 2]
			local x1, z1 = toPts[i * 2 - 1], toPts[i * 2]
			local s0, d0 = locate(x0, z0, hint)
			local s1, d1 = locate(x1, z1, s0 or hint)
			-- the same side of the road at both ends, or it is not one wall
			if s0 and d0 and s1 and d1 and (d0 >= 0) == (d1 >= 0) then
				local side = if d1 >= 0 then 1 else -1
				if sideWallStands(s1, d1, to.Y) then
					local m0 = sideWall(s0, d0)
					local m1, n = sideWall(s1, d1)
					consider(m0, m1, n, KIND_SIDE)
				end
				-- a K-rail standing at both ends: the face on the car's side of it (DR-10)
				if kRailStands(s1, d1, to.Y) and spline:kRailAt(s0, side) then
					local a0, a1 = math.abs(d0), math.abs(d1)
					local h0, h1 = spline:halfAt(s0, side), spline:halfAt(s1, side) -- (the tarmac's edge at each end, DR-8)
					if onRoadSide(sc, dc, side) then
						consider(h0 - a0, h1 - a1, lateralNormal(s1, -side), KIND_KRAIL)
					else
						consider(a0 - h0 - railT, a1 - h1 - railT, lateralNormal(s1, side), KIND_KRAIL)
					end
				end
			end
			-- the drawn ground where it is too steep (T-258): the step's end against the face
			-- it is on, and its start against the same face
			if off then
				local m1, n, g = groundWall(x1, z1, s1, d1, to.Y)
				if m1 and n then
					local y0 = off.sample(x0, z0)
					consider((to.Y - C.RideHeight + wallStep - y0) / g, m1, n, KIND_GROUND)
				end
			end
			local c0 = closingMargin(x0, z0)
			local c1, cn = closingMargin(x1, z1)
			if c0 and c1 and cn then
				if c0 > -CLOSING_DEPTH * 0.5 then
					consider(c0, c1, cn, KIND_CLOSING) -- in front of it (or in its front half)
				else
					-- behind it: its back face is the wall, facing back down the road
					consider(-CLOSING_DEPTH - c0, -CLOSING_DEPTH - c1, -cn, KIND_CLOSING)
				end
			end
		end
		-- A GROVE'S TREE TRUNKS (T-183): circles against the car's whole box, not its six points
		point = 0
		if hint then
			local hw, hl = boxReach(from, yaw)
			local fwd, right = Model.axes(yaw)
			local m0, m1, n = SplineGrove.sweep(spline, hint, from, to, fwd, right, hw, hl, bh)
			if m0 and m1 and n then
				consider(m0, m1, n, KIND_TREE)
			end
		end
		-- THE CORNERS OF THE RAILS' RUNS' ENDS (DR-10): against the whole box, as the trunks
		if sc then
			endsNear(sc)
			if #ends > 0 then
				local hw, hl = boxReach(from, yaw)
				local fwd, right = Model.axes(yaw)
				local rx, rz, fx, fz = right.X, right.Z, fwd.X, fwd.Z
				local dx, dz = to.X - from.X, to.Z - from.Z
				for i = 1, #ends, 4 do
					local cx, cz = ends[i], ends[i + 1]
					if railBeside(ends[i + 2], ends[i + 3], from.Y) then
						local g0, ox0, oz0 = boxGap(from.X, from.Z, rx, rz, fx, fz, hw, hl, cx, cz, 0)
						local g1 = boxGap(to.X, to.Z, rx, rz, fx, fz, hw, hl, cx, cz, 0)
						if g0 <= 0 then
							-- already touching: going in further is stopped at once
							if g1 < g0 then
								consider(g0, g1, Vector3.new(ox0, 0, oz0), KIND_KRAIL)
							end
						elseif g1 < 0 then
							-- the moment it touches, by halving: the gap along a straight move is convex
							local lo, hi = 0, 1
							for _ = 1, 12 do
								local m = (lo + hi) * 0.5
								if boxGap(from.X + dx * m, from.Z + dz * m, rx, rz, fx, fz, hw, hl, cx, cz, 0) > 0 then
									lo = m
								else
									hi = m
								end
							end
							local _, ox, oz = boxGap(from.X + dx * hi, from.Z + dz * hi, rx, rz, fx, fz, hw, hl, cx, cz, 0)
							consider(lo, lo - 1, Vector3.new(ox, 0, oz), KIND_KRAIL)
						end
					end
				end
			end
		end
		if bestN then
			-- the points touching when the first one does (T-297): within `TIE_STUDS` of it
			local dx, dz = to.X - from.X, to.Z - from.Z
			local tie = TIE_STUDS / math.max(math.sqrt(dx * dx + dz * dz), 1e-4)
			local mask = 0
			for k = 1, 6 do
				if pointT[k] <= best + tie then
					mask = bit32.bor(mask, bit32.lshift(1, k - 1))
				end
			end
			return best, bestN, bestKind, mask
		end
		return nil, nil, 0, 0
	end

	-- Where the car may get to, and the normal of what stopped it; and (T-297, look only)
	-- what that was (`KIND_NAMES`) and which of the car's outline points touched it (a mask).
	function self.sweep(from: Vector3, to: Vector3, yaw: number): (Vector3?, Vector3?, string?, number)
		stats.sweeps += 1
		local delta = to - from
		local flat = Vector3.new(delta.X, 0, delta.Z)
		local travel = flat.Magnitude
		local safe: Vector3?, normal: Vector3? = nil, nil
		local hitKind: string?, hitPoints = nil, 0
		if travel > 1e-4 then
			local t, n, kind, mask = firstContact(from, Vector3.new(to.X, from.Y, to.Z), yaw)
			if t and n then
				local allowed = math.max(t * travel - C.WallPush, 0)
				safe, normal = from + (flat / travel) * allowed, n
				hitKind, hitPoints = KIND_NAMES[kind], mask
				if kind == KIND_CLOSING then
					stats.closingStops += 1
				elseif kind == KIND_KRAIL then
					stats.kRailStops += 1
				elseif kind == KIND_TREE then
					stats.treeStops += 1
				elseif kind == KIND_GROUND then
					stats.groundStops += 1
				else
					stats.wallStops += 1
				end
			end
		end
		-- anything solid in the live world still counts: the nearer stop wins
		if base and base.sweep then
			local bSafe, bNormal = base.sweep(from, to, yaw)
			if bSafe and bNormal then
				if not safe or (bSafe - from).Magnitude < ((safe :: Vector3) - from).Magnitude then
					safe, normal = bSafe, bNormal
					hitKind, hitPoints = "other", 0
				end
			end
		end
		return safe, normal, hitKind, hitPoints
	end

	-- The way out of whatever the car is in, and how far; and (T-297, look only) what it is
	-- in and which outline points are in it (a mask), as `sweep` says them.
	function self.penetration(pos: Vector3, yaw: number): (Vector3?, number, string?, number)
		footprint(pos, yaw, toPts)
		local worst, worstN = 0, nil :: Vector3?
		local worstKind, inside = 0, 0
		local hint = self.hint
		local point = 0
		-- the car's middle: which side of each rail it is on (DR-10)
		local sc, dc = locate(pos.X, pos.Z, hint)
		local function take(depth: number, n: Vector3, kind: number)
			if depth > 0 and point > 0 then
				inside = bit32.bor(inside, bit32.lshift(1, point - 1))
			end
			if depth > worst then
				worst, worstN, worstKind = depth, n, kind
			end
		end
		for i = 1, 6 do
			point = i
			local x, z = toPts[i * 2 - 1], toPts[i * 2]
			local s, d = locate(x, z, hint)
			if s and d then
				local side = if d >= 0 then 1 else -1
				if sideWallStands(s, d, pos.Y) then
					local m, n = sideWall(s, d)
					take(PENETRATION_MARGIN - m, n, KIND_SIDE)
				end
				-- in a K-rail, or past it: back out of the face on the car's side of it, however
				-- far past that face the point is (DR-10); or out of the run's end, if that is
				-- nearer and the run does end there
				local a, b = kRailStands(s, d, pos.Y)
				if a and b then
					local ad = math.abs(d)
					local half = spline:halfAt(s, side) -- (the tarmac's edge there, DR-8)
					local depth, dir = 0, nil :: Vector3?
					if onRoadSide(sc, dc, side) then
						if ad > half - PENETRATION_MARGIN then
							depth, dir = ad - half + PENETRATION_MARGIN, lateralNormal(s, -side)
						end
					elseif ad < half + railT + PENETRATION_MARGIN then
						depth, dir = half + railT - ad + PENETRATION_MARGIN, lateralNormal(s, side)
					end
					if dir then
						local stretch = math.max(0.2, 1 + spline:curvatureAt(s) * d)
						local yawS = spline:yawAt(s)
						local fwd = Vector3.new(-math.sin(yawS), 0, -math.cos(yawS))
						local back = (s - a) * stretch + PENETRATION_MARGIN
						if back < depth and railEnds(a, side, -0.05) then
							depth, dir = back, -fwd
						end
						local ahead = (b - s) * stretch + PENETRATION_MARGIN
						if ahead < depth and railEnds(b, side, 0.05) then
							depth, dir = ahead, fwd
						end
						take(depth, dir :: Vector3, KIND_KRAIL)
					end
				end
			end
			-- into ground too steep to drive (T-258): back out downhill
			if off then
				local m, n = groundWall(x, z, s, d, pos.Y)
				if m and n then
					take(PENETRATION_MARGIN - m, n, KIND_GROUND)
				end
			end
			local c, cn = closingMargin(x, z)
			-- inside the slab: out of whichever face is nearer
			if c and cn and c < PENETRATION_MARGIN and c > -CLOSING_DEPTH - PENETRATION_MARGIN then
				local forward = PENETRATION_MARGIN - c
				local back = c + CLOSING_DEPTH + PENETRATION_MARGIN
				if back < forward then
					take(back, -cn, KIND_CLOSING)
				else
					take(forward, cn, KIND_CLOSING)
				end
			end
		end
		-- inside a tree's trunk (T-183): out the nearest way
		point = 0
		if hint then
			local hw, hl = boxReach(pos, yaw)
			local fwd, right = Model.axes(yaw)
			local depth, n = SplineGrove.push(spline, hint, pos, fwd, right, hw, hl, bh, PENETRATION_MARGIN)
			if n then
				take(depth, n, KIND_TREE)
			end
		end
		-- a corner of a rail's end inside the box (DR-10): off it the nearest way, as off a trunk
		if sc then
			endsNear(sc)
			if #ends > 0 then
				local hw, hl = boxReach(pos, yaw)
				local fwd, right = Model.axes(yaw)
				for i = 1, #ends, 4 do
					if railBeside(ends[i + 2], ends[i + 3], pos.Y) then
						local g, ox, oz = boxGap(pos.X, pos.Z, right.X, right.Z, fwd.X, fwd.Z, hw, hl, ends[i], ends[i + 1], 0)
						if PENETRATION_MARGIN - g > 0 then
							take(PENETRATION_MARGIN - g, Vector3.new(ox, 0, oz), KIND_KRAIL)
						end
					end
				end
			end
		end
		local dir: Vector3?, depth = worstN, worst
		local inKind: string? = KIND_NAMES[worstKind]
		if base and base.penetration then
			local bDir, bDepth = base.penetration(pos, yaw)
			if bDir and bDepth > depth then
				dir, depth = bDir, bDepth
				inKind, inside = "other", 0
			end
		end
		if dir and depth > 0 then
			if dir == worstN then
				stats.pushes += 1
			end
			return dir, depth, inKind, inside
		end
		return nil, 0, nil, 0
	end

	function self.edge(from: Vector3, to: Vector3): Vector3?
		if base and base.edge then
			return base.edge(from, to)
		end
		return nil
	end

	function self.destroy()
		local b: any = base
		if b and b.destroy then
			b.destroy()
		end
	end

	return self :: SplineWorld
end

return SplineWorld
