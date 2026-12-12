--!strict
--!native
-- Road/TightHairpin: the touge hairpin whose two legs run side by side with a narrow island
-- of ground between them, laid as a FIXED SHAPE rather than found by search
-- (features/tight-hairpins.md, T-329). Pure maths: no instances.
--
-- THE SHAPE, one section, from the road's tip:
--
--   ease straight      if the road is still bending, back to straight at the road's own rate
--   lead               straight, so no older road lies beside the leg out (`build`)
--   leg in             `Parallel` studs straight: the upper leg's side by side run
--   the turn           a LOBE (DR-17): from the neck the road bends out, away from the leg
--                      out, then round at 1 / `Radius`, then out and back to straight, easing
--                      at the turn's own rate (1 / `Radius` over `Ease`); as hard out as brings
--                      the legs' edges `NeckGap` apart at the neck, and round a half turn less
--                      `Spread`, so the turn bulges wider than the legs and they part in a V
--   leg out            `Parallel` studs straight, opening from the leg in by `Spread`
--   diverge            a bend of `DivergeRadius` back the other way, away from the leg in, by
--                      how far short of a half turn the next leg's heading is (within
--                      `DivergeDegrees`), less the V's `Spread`: a hairpin through the
--                      downhill side ends short of a half turn by twice the legs' tilt down
--                      the face
--   run on             straight until the leg out is `clear` from the leg in's line, and the
--                      island has handed back to the mountain
--
-- with the grade eased to `Grade` (signed by the caller: falling on a descent) and the bank
-- to flat, and both held. Section tag "TightHairpin"; its `th` field says where the island
-- is: { sIn, sA, sB, sOut, dir, sFree, sBack, sGone } along the section (the leg in's side by
-- side run starts, the turn starts, the turn ends, the leg out's run ends; `dir` 1 turns left,
-- -1 right; past `sFree` the legs are far enough apart that the island is no longer between
-- them, and it starts handing back; from `sBack` on the leg in to `sGone` on the leg out the
-- island has a say in the ground, so that side has no runoff).
--
-- THE ISLAND (`island`, `islandAt`): the ground between the legs is a BANK, straight across
-- from the leg in's inner edge to the leg out's, at each distance from the tip, down a rung
-- square to the legs. Round the tip the rungs shorten to nothing at the apex, so the bank is
-- continuous there; past the side by side run it hands back to the mountain over
-- `IslandGone` apart. Nothing between the legs is read off the mountain: that is what "pre-planned"
-- means here, and why the two legs' edges meet the island cleanly.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local TightHairpin = {}

export type Th = { number } -- { sIn, sA, sB, sOut, dir, sFree, sBack, sGone }, along the section

-- One tight hairpin on a laid road, in the road's own `s` (`Spline.append` keeps these).
export type Entry = { sIn: number, sA: number, sB: number, sOut: number, dir: number, sFree: number, sBack: number, sGone: number, sStart: number, sEnd: number }

-- What `island` makes of an entry: the island's frame and its two inner edges, sampled.
export type Island = {
	entry: Entry,
	ox: number,
	oz: number,
	xx: number, -- across, from the leg in toward the leg out
	xz: number,
	yx: number, -- along, from the tip toward the open end
	yz: number,
	yFull: number, -- the side by side run ends here
	yEnd: number, -- the edges are sampled this far
	ly: { number }, -- the leg in's inner edge: local y (rising), x, ground height
	lx: { number },
	lh: { number },
	ry: { number }, -- the leg out's
	rx: { number },
	rh: { number },
	minX: number, -- world box
	maxX: number,
	minZ: number,
	maxZ: number,
}

local function sign(x: number): number
	return if x > 0 then 1 elseif x < 0 then -1 else 0
end

-- The road's own easing length from k0 to k1 (`SplineGen`'s `transition`).
local function transition(k0: number, k1: number): number
	local C = Config.Spline
	local dk = math.abs(k1 - k0)
	if dk < 1e-12 then
		return 0
	end
	return math.max(C.MinTransition, dk / C.MaxCurvatureRate)
end

-- A track ramped from v0 to `target` no faster than `rate` a stud, then held to `len`.
local function ramp(v0: number, target: number, rate: number, len: number): { number }
	local dv = target - v0
	if math.abs(dv) < 1e-9 then
		return { len, target }
	end
	local L = math.min(math.max(math.abs(dv) / rate, 1), len - 1)
	return { L, target, len, target }
end

-- Plan positions along curvature knots from (0, 0) heading -Z (yaw 0), every stud.
local function trace(k0: number, knots: { number }): ({ number }, { number })
	local xs, zs = { 0 }, { 0 }
	local x, z, yaw = 0, 0, 0
	local s, k, j = 0, k0, 1
	local len = knots[#knots - 1]
	local i = 0
	while i < len do
		local u = i + 0.5
		while knots[j] < u and j < #knots - 1 do
			s, k = knots[j], knots[j + 1]
			j += 2
		end
		local s1, k1 = knots[j], knots[j + 1]
		local km = k + (k1 - k) * (u - s) / math.max(s1 - s, 1e-9)
		local ym = yaw + km * 0.5
		x -= math.sin(ym)
		z -= math.cos(ym)
		yaw += km
		i += 1
		xs[i + 1], zs[i + 1] = x, z
	end
	return xs, zs
end

-- The shape, from the road's tip: its curvature `k0`, grade `g0` and bank `b0` there.
-- `dir` 1 turns left, -1 right; `extra` (radians) is how far short of a half turn the next
-- leg's heading is; `grade` the signed grade to hold; `clear` the road's clearance. Returns the
-- section.
--
-- THE LEAD: the leg in starts with a straight of its own, as long as it takes for no road
-- before the shape to lie beside the leg out until the leg out is clear of the leg in's line
-- and the island has handed back (`need`, and `LeadMargin`).
-- So the shape's legs are close only to each other: every road laid before it, and everything
-- on that road (its groves' trees), keeps the road's whole clearance from it.
function TightHairpin.build(k0: number, g0: number, b0: number, dir: number, extra: number, grade: number, clear: number): any
	local C, S = Config.TightHairpin, Config.Spline
	local lo, hi = math.rad(C.DivergeDegrees[1]), math.rad(C.DivergeDegrees[2])
	-- (the legs' V takes `Spread` of the way short of a half turn; the diverge bend the rest)
	local spread = math.rad(C.Spread)
	local theta = math.max(math.clamp(extra, lo, hi) - spread, 0)
	-- THE LOBE (DR-17, the user's photo of a real one: "the in run and out run aligning very
	-- close to each other, but the hairpin itself has more of a lobe or teardrop shape"): from the
	-- neck each leg first bends OUT, away from the other, at up to the turn's own curvature, then
	-- round the turn, so the turn bulges wider than the legs are apart. `kc` is how hard the legs
	-- bend out (0 is the plain half circle); the road eases curvature at the turn's own rate
	-- (1 / `Radius` over `Ease`). Knots from the neck (0, curvature 0); `H` holds the turn for the
	-- whole to come to a half turn less the V.
	local kt = 1 / C.Radius
	local rate = kt / C.Ease
	local function lobe(kc: number): { number }
		local Ec, Em = kc / rate, (kc + kt) / rate
		local H = (math.pi - spread + kc * Ec - Em * (kt - kc)) / kt
		local k: { number } = {}
		local u = 0
		if kc > 1e-9 then
			u += Ec
			table.insert(k, u)
			table.insert(k, -dir * kc)
		end
		u += Em
		table.insert(k, u)
		table.insert(k, dir * kt)
		u += H
		table.insert(k, u)
		table.insert(k, dir * kt)
		u += Em
		table.insert(k, u)
		table.insert(k, if kc > 1e-9 then -dir * kc else 0)
		if kc > 1e-9 then
			u += Ec
			table.insert(k, u)
			table.insert(k, 0)
		end
		return k
	end
	-- the legs' centre lines `Width` + `NeckGap` apart at the neck: as hard out as that takes
	local function neck(kc: number): number
		local xs, zs = trace(0, lobe(kc))
		local n = #xs
		return math.sqrt((xs[n] - xs[1]) ^ 2 + (zs[n] - zs[1]) ^ 2)
	end
	local want = Config.Road.Width + C.NeckGap
	local kc = 0
	if neck(0) > want then
		local a, b = 0, kt
		if neck(kt) > want then
			a = kt
		else
			for _ = 1, 24 do
				local m = (a + b) * 0.5
				if neck(m) > want then
					a = m
				else
					b = m
				end
			end
		end
		kc = a
	end
	local lobeKnots = lobe(kc)
	local kd = 1 / C.DivergeRadius
	local Td = transition(0, kd)
	local Hd = theta / kd - Td
	local kp = kd
	if Hd < 0 then
		Hd = 0
		kp = theta / Td
	end
	-- (and far enough for the island to hand back to the mountain inside the shape)
	local need = math.max(clear, Config.Road.Width + C.IslandGone + 10)
	local function knotsFor(lead: number)
		local k: { number } = {}
		local u = 0
		local T0 = transition(k0, 0)
		if T0 > 0 then
			u = T0
			table.insert(k, u)
			table.insert(k, 0)
		end
		u += lead
		local sIn = u
		u += C.Parallel
		table.insert(k, u)
		table.insert(k, 0)
		local sA = u
		for j = 1, #lobeKnots, 2 do
			table.insert(k, sA + lobeKnots[j])
			table.insert(k, lobeKnots[j + 1])
		end
		u = sA + lobeKnots[#lobeKnots - 1]
		local sB = u
		u += C.Parallel
		table.insert(k, u)
		table.insert(k, 0)
		local sOut = u
		-- away from the leg in: back the other way round
		u += Td
		table.insert(k, u)
		table.insert(k, -dir * kp)
		if Hd > 0 then
			u += Hd
			table.insert(k, u)
			table.insert(k, -dir * kp)
		end
		u += Td
		table.insert(k, u)
		table.insert(k, 0)
		-- run on until clear of the leg in's line (traced: the shape is its own, so is its check)
		local xs, zs = trace(k0, k)
		local ia, ib = math.floor(sIn) + 1, math.floor(sA) + 1
		local ax, az = xs[ia], zs[ia]
		local lx, lz = xs[ib] - ax, zs[ib] - az
		local ll = math.max(math.sqrt(lx * lx + lz * lz), 1e-9)
		lx, lz = lx / ll, lz / ll
		local n = #xs
		local ex, ez = xs[n], zs[n]
		local px, pz = xs[n - 1], zs[n - 1]
		local fx, fz = ex - px, ez - pz
		local fl = math.max(math.sqrt(fx * fx + fz * fz), 1e-9)
		fx, fz = fx / fl, fz / fl
		local across = math.abs((ex - ax) * lz - (ez - az) * lx)
		local opening = math.abs(fx * lz - fz * lx) -- how fast the leg out leaves the line a stud
		local run = math.max((need - across) / math.max(opening, 0.05), 0) + 20
		u += run
		table.insert(k, u)
		table.insert(k, 0)
		-- how far back past the side by side run the leg out still lies within `clear` of the
		-- leg in's line: the lead that keeps the road before the shape out of its way; and where
		-- the island is no longer between the legs (`IslandFull` between their edges)
		local back, backGone = 0, 0
		local free, gone = u, u
		for i = math.floor(sOut) + 1, n + math.floor(run) do
			local qx, qz
			if i <= n then
				qx, qz = xs[i], zs[i]
			else
				qx, qz = ex + fx * (i - n), ez + fz * (i - n)
			end
			local rx, rz = qx - ax, qz - az
			local lat = math.abs(rx * lz - rz * lx)
			-- (the island's whole hand-back too, and a margin for a road that was still bending)
			if lat < need + C.LeadMargin then
				back = math.max(back, -(rx * lx + rz * lz))
			end
			if lat >= Config.Road.Width + C.IslandFull and i - 1 < free then
				free = i - 1
			end
			-- (and where the island has no say at all, `IslandGone` between the edges: on the
			-- leg out, and back along the leg in, the rung it shares with it; 10 studs more, as
			-- the island measures the gap along its rungs, square to the leg in, and the leg
			-- out leaves aslant: one rung measured 4 studs under `IslandGone` here)
			if lat < Config.Road.Width + C.IslandGone + 10 then
				backGone = math.max(backGone, -(rx * lx + rz * lz))
			elseif i - 1 < gone then
				gone = i - 1
			end
		end
		free = math.max(math.min(free, u), sOut)
		return k, sIn, sA, sB, sOut, u, back, free, math.max(sIn - backGone, 0), math.max(math.min(gone, u), free)
	end
	local _, _, _, _, _, _, back = knotsFor(0)
	local lead = if back > 0 then back + 2 * S.CheckStep else 0
	local k, sIn, sA, sB, sOut, len, _, sFree, sBack, sGone = knotsFor(lead)
	return {
		len = len,
		k = k,
		g = ramp(g0, grade, S.MaxGradeRate, len),
		-- (the bank track eases between knots: its steepest is 1.5 times a straight ramp's)
		b = ramp(b0, 0, math.rad(S.MaxBankRate) / 1.5, len),
		tag = "TightHairpin",
		th = { sIn, sA, sB, sOut, dir, sFree, sBack, sGone },
	}
end

--------------------------------------------------------------------------------
-- The island
--------------------------------------------------------------------------------

local SAMPLE = 2 -- studs along each leg's inner edge


-- The island's frame and its two inner edges, sampled once (the road under it never changes).
-- `spline` is the laid road (`Road/Spline`).
function TightHairpin.island(spline: any, e: Entry): Island
	local C = Config.TightHairpin
	local under = Config.Spline.Ground.Under
	local ax, az = spline:planAt(e.sA)
	local bx, bz = spline:planAt(e.sB)
	local ox, oz = (ax + bx) * 0.5, (az + bz) * 0.5
	local dx, dz = bx - ax, bz - az
	local yaw = spline:yawAt(e.sA)
	local yx, yz = math.sin(yaw), math.cos(yaw) -- back along the leg in: away from the tip
	-- across: square to the leg in, toward the leg out (the rungs `build`'s hand-back is
	-- measured on; the leg out leaves it in a V, DR-17, so not along the neck)
	local xx, xz = yz, -yx
	if xx * dx + xz * dz < 0 then
		xx, xz = -xx, -xz
	end
	local apex = (e.sA + e.sB) * 0.5
	local isl: any = {
		entry = e,
		ox = ox,
		oz = oz,
		xx = xx,
		xz = xz,
		yx = yx,
		yz = yz,
		ly = {},
		lx = {},
		lh = {},
		ry = {},
		rx = {},
		rh = {},
		minX = math.huge,
		maxX = -math.huge,
		minZ = math.huge,
		maxZ = -math.huge,
	}
	local function edge(s: number, ys: { number }, xs: { number }, hs: { number })
		-- (the tarmac's edge where it is: the road's width eases along it, DR-8)
		local d = -e.dir * (spline:halfAt(s, -e.dir) + C.IslandRunoff)
		local cx, cz = spline:planAt(s)
		local yw = spline:yawAt(s)
		local px, pz = cx + d * math.cos(yw), cz - d * math.sin(yw)
		local rx, rz = px - ox, pz - oz
		local ly = rx * yx + rz * yz
		-- (only while the edge keeps moving away from the tip: a rung meets each edge once)
		if #ys > 0 and ly <= ys[#ys] then
			return false
		end
		table.insert(ys, ly)
		table.insert(xs, rx * xx + rz * xz)
		table.insert(hs, spline:heightAt(s) + d * math.tan(spline:bankAt(s)) - under)
		isl.minX = math.min(isl.minX, px)
		isl.maxX = math.max(isl.maxX, px)
		isl.minZ = math.min(isl.minZ, pz)
		isl.maxZ = math.max(isl.maxZ, pz)
		return true
	end
	-- (each edge over the shape's whole section: the lead and the run on are as long as the
	-- island takes to hand back, and the road either side of the shape is the mountain's)
	local s = apex
	while s >= e.sStart and s >= 0 do
		if not edge(s, isl.ly, isl.lx, isl.lh) and s < e.sA then
			break
		end
		s -= SAMPLE
	end
	s = apex
	while s <= e.sEnd and s <= spline.length do
		if not edge(s, isl.ry, isl.rx, isl.rh) and s > e.sB then
			break
		end
		s += SAMPLE
	end
	-- the side by side run, in the frame's y: the shorter leg's
	local function yOf(sv: number): number
		local cx, cz = spline:planAt(sv)
		return (cx - ox) * yx + (cz - oz) * yz
	end
	isl.yFull = math.min(yOf(e.sIn), yOf(e.sOut))
	isl.yEnd = math.min(isl.ly[#isl.ly] or 0, isl.ry[#isl.ry] or 0)
	return isl :: Island
end

-- (x and h on an edge at local y, rising; nil past either end)
local function along(ys: { number }, xs: { number }, hs: { number }, y: number): (number?, number?)
	local n = #ys
	if n < 2 or y < ys[1] or y > ys[n] then
		return nil, nil
	end
	local lo, hi = 1, n
	while hi - lo > 1 do
		local mid = (lo + hi) // 2
		if ys[mid] <= y then
			lo = mid
		else
			hi = mid
		end
	end
	local t = (y - ys[lo]) / math.max(ys[hi] - ys[lo], 1e-9)
	return xs[lo] + (xs[hi] - xs[lo]) * t, hs[lo] + (hs[hi] - hs[lo]) * t
end

local function smooth(t: number): number
	return t * t * (3 - 2 * t)
end

-- The island's ground at (x, z): its height, and how much the island decides it there (1 on
-- the side by side run, easing to 0 by `yEnd`). nil off the island.
function TightHairpin.islandAt(isl: Island, x: number, z: number): (number?, number)
	if x < isl.minX or x > isl.maxX or z < isl.minZ or z > isl.maxZ then
		return nil, 0
	end
	local rx, rz = x - isl.ox, z - isl.oz
	local ly = rx * isl.yx + rz * isl.yz
	local lx = rx * isl.xx + rz * isl.xz
	local xl, hl = along(isl.ly, isl.lx, isl.lh, ly)
	local xr, hr = along(isl.ry, isl.rx, isl.rh, ly)
	if not xl or not xr or not hl or not hr then
		return nil, 0
	end
	local a, b = math.min(xl, xr), math.max(xl, xr)
	if lx < a or lx > b then
		return nil, 0
	end
	local t = if b - a > 1e-6 then (lx - xl) / (xr - xl) else 0.5
	local h = hl + (hr - hl) * t
	-- the bank wholly while the legs are close, handing back to the mountain as they part:
	-- by `IslandGone` apart each leg's own cut or fill has room to reach h before the other's
	local C = Config.TightHairpin
	local w = 1 - smooth(math.clamp((b - a - C.IslandFull) / (C.IslandGone - C.IslandFull), 0, 1))
	if w <= 0 then
		return nil, 0
	end
	return h, w
end

-- The steepest the island gets, and its narrowest gap between the legs' inner edges on the side
-- by side run: what the tests hold it to.
function TightHairpin.measure(isl: Island): (number, number)
	local steep, narrow = 0, math.huge
	local y = math.max(isl.ly[1], isl.ry[1])
	while y <= isl.yFull do
		local xl, hl = along(isl.ly, isl.lx, isl.lh, y)
		local xr, hr = along(isl.ry, isl.rx, isl.rh, y)
		if xl and xr and hl and hr then
			local gap = math.abs(xr - xl)
			if y > 1 then
				narrow = math.min(narrow, gap)
			end
			if gap > 1 then
				steep = math.max(steep, math.deg(math.atan(math.abs(hr - hl) / gap)))
			end
		end
		y += 1
	end
	return steep, narrow
end

TightHairpin.sign = sign

return TightHairpin
