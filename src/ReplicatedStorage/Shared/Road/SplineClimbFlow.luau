--!strict
--!native
-- SplineClimbFlow: a climb's leg that flows (DR-16, features/climb-flow.md). Pure maths: no
-- instances. Used only while `Config.Range.ClimbFlow` is on.
--
-- A descent's leg weaves up and down its face (T-337, `SplineGen._weaveAt`); a climb's kept to
-- its surveyed line, so climbs were long straights between hairpins. With this on, a climb's
-- leg keeps to a LINE planned once, when the leg is (`weave`): its surveyed line swung up and
-- down the face in PHRASES, linked bends left-right-left-right (`ClimbFlowLinked...`) with
-- smaller bends between them (`ClimbFlowSmall...`), the way the rutted descents run.
--
-- THE HILLSIDE DECIDES, never a seed, route or distance written in: each phrase is linked only
-- where the face is gentle enough for big bends (`ClimbFlowAllow`), smaller where it is not,
-- and calm where even those would dig in. The swing grows in from the hairpin before and is
-- gone short of the next (over `ClimbFlowEase` either end), and eases out under the crest
-- (`ClimbFlowCrestEase`). Of `ClimbFlowPhases` starts, the one that fits the ground best is
-- kept (the swing up the face where a gully would want filling, down it round a spur), judged
-- on the ground read once across the leg's line; where it would still leave the road more than
-- `ClimbFlowEarth` off the ground, or near old road, its swing is cut back there. A swing toward
-- old road (the leg below, near the hairpin) is held to what leaves room for the straight run
-- on that every section must keep clear (`ClimbFlowRoom...`): swung hard at the leg below, the
-- road found nothing clear and boxed itself in.
--
-- THE GUARD (`earth`): along the leg, `SplineGen._track` judges its best options on how deep a
-- cut or how high a fill each leaves and how far off the ground it ends, so a brief cut buys a
-- bend and the road comes back to grade soon after; past `ClimbFlowCutMax` or `ClimbFlowFillMax`,
-- or deeper than 20 studs for longer than `ClimbFlowRun`, an option is laid only if nothing
-- else is clear (then the swing there is dropped: the road keeps to the surveyed line).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Ground = require(script.Parent.Ground)
local Range = require(script.Parent.Range)

local ClimbFlow = {}

export type Weave = {
	amp: number, -- the widest swing anywhere on the line (studs)
	wave: number, -- the shortest wave on it (studs)
	phase: number,
	upTo: number, -- along the leg, where the swing is gone by
	profile: { number }, -- the swing every `step` studs along the leg, from its start
	step: number,
	trim: number, -- along the leg, the swing is dropped up to here (the guard found no room)
}

-- (t, v) `s` studs along a leg's surveyed line, from point `from` on (the last one found)
local function pointAt(pts: { { t: number, v: number, s: number, y: number } }, s: number, from: number): (number, number, number)
	local i = from
	while i < #pts - 1 and pts[i + 1].s < s do
		i += 1
	end
	local a, b = pts[i], pts[i + 1]
	local u = if b.s > a.s then math.clamp((s - a.s) / (b.s - a.s), 0, 1) else 0
	return a.t + (b.t - a.t) * u, a.v + (b.v - a.v) * u, i
end

local function ease(x: number): number
	local t = math.clamp(x, 0, 1)
	return t * t * (3 - 2 * t)
end

-- The ground under the line at sample i, swung `w` up the face: from the heights read across
-- it every `cell` studs, `reach` either way.
local function groundAt(row: { number }, w: number, cell: number, reach: number): number
	local x = math.clamp((w + reach) / cell, 0, #row - 1)
	local j = math.floor(x)
	if j >= #row - 1 then
		return row[#row]
	end
	local u = x - j
	return row[j + 1] + (row[j + 2] - row[j + 1]) * u
end

-- How far the road would be off the ground along a swung line, as the road follows the
-- ground (`SplineGen._followGrade`, cheaply): heights `g` every `ds[i]` studs, the road aiming
-- at the ground `look` samples on, its grade no steeper than `grade` either way and changing
-- no faster than `MaxGradeRate`. So a swing down the face that leaves the road falling steeply
-- shows the cut it digs into the next rise before the grade can turn. Writes the misfit
-- (ground minus road: a cut positive) into `out`.
local function misfit(g: { number }, ds: { number }, grade: number, look: number, out: { number })
	local n = #g
	local rate = Config.Spline.MaxGradeRate
	local y = g[1]
	local gr = if n > 1 then math.clamp((g[2] - g[1]) / ds[2], -grade, grade) else 0
	out[1] = 0
	for i = 2, n do
		local j = math.min(n, i - 1 + look)
		local dist = 0
		for q = i, j do
			dist += ds[q]
		end
		local want = math.clamp((g[j] - y) / math.max(dist, 1e-6), -grade, grade)
		local d = rate * ds[i]
		gr += math.clamp(want - gr, -d, d)
		y += gr * ds[i]
		out[i] = g[i] - y
	end
end

-- The line a climb's leg keeps to (`SplineGen._planRange`, at a climb leg with `ClimbFlow`
-- on). `leg` is its survey, `upTo` where along it the swing must be gone (its weave's), `rng`
-- the flow's own stream (four draws a leg, always), `blocked` old road (with the leg survey's
-- clearance). nil where the leg is too short to swing at all.
function ClimbFlow.weave(f: Ground.Field, leg: any, upTo: number, rng: Random, blocked: (number, number) -> boolean): Weave?
	local R = Config.Range
	-- (the draws first, so every leg takes the same four whatever follows)
	local lamL = R.ClimbFlowLinkedWave[1] + (R.ClimbFlowLinkedWave[2] - R.ClimbFlowLinkedWave[1]) * rng:NextNumber()
	local lamS = R.ClimbFlowSmallWave[1] + (R.ClimbFlowSmallWave[2] - R.ClimbFlowSmallWave[1]) * rng:NextNumber()
	local linkedFirst = rng:NextNumber() < R.ClimbFlowLinkedFirst
	local phase0 = rng:NextNumber() * 2 * math.pi
	if upTo < R.ClimbFlowMinSpan then
		return nil
	end
	local r = f.range
	local step, cell, reach = R.ClimbFlowStep, R.ClimbFlowCell, R.ClimbFlowReach
	local n = math.floor(upTo / step) + 1
	local J = math.floor(reach / cell)
	reach = J * cell
	-- THE GROUND, read once: the leg's line every `step` studs, and across it up and down the face
	local T, V, H = table.create(n), table.create(n), table.create(n)
	local fall = table.create(n)
	local from = 1
	for i = 1, n do
		local t, v
		t, v, from = pointAt(leg.points, (i - 1) * step, from)
		T[i], V[i] = t, v
		local col = Ground.column(f, v)
		local row = table.create(2 * J + 1)
		for j = -J, J do
			row[j + J + 1] = col(t + j * cell)
		end
		H[i] = row
		fall[i] = math.abs(row[J + 2] - row[J]) / (2 * cell)
	end
	-- THE PHRASES: linked, then smaller, by turns; each as big as the face allows over it
	local lam, amp = table.create(n, lamS), table.create(n, 0)
	local aL = R.ClimbFlowLinkedLean * lamL / (2 * math.pi)
	local aS = R.ClimbFlowSmallLean * lamS / (2 * math.pi)
	local kind = if linkedFirst then 1 else 2
	local s = 0
	while s < upTo do
		local left = upTo - s
		local k = kind
		local L = if k == 1 then lamL * R.ClimbFlowLinkedWaves else lamS * R.ClimbFlowSmallWaves
		local i0 = math.floor(s / step) + 1
		local i1 = math.min(n, math.floor((s + L) / step) + 1)
		local sum, cnt = 0, 0
		for i = i0, i1 do
			sum += fall[i]
			cnt += 1
		end
		local room = R.ClimbFlowAllow / math.max(sum / math.max(cnt, 1), 1e-3)
		-- (as many half waves as the leg has left, up to the phrase's own: three linked bends at
		-- least, two smaller ones)
		if k == 1 then
			local fit = math.min(R.ClimbFlowLinkedWaves, math.floor(2 * left / lamL) * 0.5)
			if fit < 1.5 or room < aL * R.ClimbFlowRoom then
				k = 2
			else
				L = lamL * fit
			end
		end
		if k == 2 then
			local fit = math.min(R.ClimbFlowSmallWaves, math.floor(2 * left / lamS) * 0.5)
			if fit < 1 or room < aS * R.ClimbFlowRoom then
				k = 0
				L = lamS * 0.5
			else
				L = lamS * fit
			end
		end
		local A = if k == 1 then aL elseif k == 2 then aS else 0
		local W = if k == 1 then lamL else lamS
		i1 = math.min(n, math.floor((s + L) / step) + 1)
		for i = i0, i1 do
			lam[i], amp[i] = W, A
		end
		s += L
		kind = if k == 1 then 2 else 1
	end
	-- (eased from one phrase to the next over `ClimbFlowBlend` studs)
	do
		local m = math.max(1, math.floor(R.ClimbFlowBlend / step / 2))
		local l2, a2 = table.create(n), table.create(n)
		for i = 1, n do
			local sl, sa, c = 0, 0, 0
			for j = math.max(1, i - m), math.min(n, i + m) do
				sl += lam[j]
				sa += amp[j]
				c += 1
			end
			l2[i], a2[i] = sl / c, sa / c
		end
		lam, amp = l2, a2
	end
	-- grown in from the hairpin before, gone by `upTo`, and under the crest eased out
	local crestT = function(v: number): number
		return Range.ridgeT(r, leg.crest, v) - r.shift
	end
	local Phi = table.create(n, 0)
	for i = 1, n do
		local at = (i - 1) * step
		local e = ease(at / R.ClimbFlowEase) * ease((upTo - at) / R.ClimbFlowEase)
		local below = crestT(V[i]) - T[i] - R.ClimbCrestMargin
		e *= ease(below / R.ClimbFlowCrestEase)
		amp[i] *= e
		if i > 1 then
			Phi[i] = Phi[i - 1] + 2 * math.pi * step / lam[i]
		end
	end
	-- ROOM either way: how far up and down the face the line may swing before old road (the leg
	-- below, near the hairpin) is nearer than the leg survey keeps clear, read every
	-- `ClimbFlowRoomEvery` samples, `ClimbFlowRoomStep` at a time up to `ClimbFlowRoomReach`. A
	-- swing that way is held to what leaves room for the straight run on that every section must
	-- keep clear (`ContourExit`, `SplineGen._exitClear`), at the swing's steepest heading
	local ampUp, ampDown = table.create(n, 0), table.create(n, 0)
	do
		local E = R.ContourExit
		local every, probe, far = R.ClimbFlowRoomEvery, R.ClimbFlowRoomStep, R.ClimbFlowRoomReach
		local roomUp, roomDown = table.create(n, far), table.create(n, far)
		for i = 1, n, every do
			for sgn = -1, 1, 2 do
				local d = probe
				while d <= far and not blocked(Range.world(r, T[i] + sgn * d, V[i])) do
					d += probe
				end
				local room = d - probe
				for j = i, math.min(n, i + every - 1) do
					if sgn > 0 then
						roomUp[j] = room
					else
						roomDown[j] = room
					end
				end
			end
		end
		-- (the least room within a quarter of the linked wave either way)
		local m = math.max(1, math.floor(lamL * 0.25 / step))
		for i = 1, n do
			local up, down = far, far
			for j = math.max(1, i - m), math.min(n, i + m) do
				up = math.min(up, roomUp[j])
				down = math.min(down, roomDown[j])
			end
			local k = 1 + E * 2 * math.pi / lam[i]
			ampUp[i] = if up >= far then amp[i] else math.min(amp[i], up / k)
			ampDown[i] = if down >= far then amp[i] else math.min(amp[i], down / k)
		end
	end
	-- THE START THAT FITS THE GROUND BEST, of `ClimbFlowPhases`, the drawn one first
	local grade = math.tan(math.rad(R.ClimbFlowGrade))
	local look = math.max(1, math.floor(Config.Spline.Ground.FollowAhead / step))
	local g, ds, m = table.create(n, 0), table.create(n, step), table.create(n, 0)
	local w = table.create(n, 0)
	local function line(phase: number, scale: { number }?)
		for i = 1, n do
			local s = math.sin(phase + Phi[i])
			w[i] = (if s > 0 then ampUp[i] else ampDown[i]) * (if scale then scale[i] else 1) * s
			g[i] = groundAt(H[i], w[i], cell, reach)
			if i > 1 then
				ds[i] = math.sqrt(step * step + (w[i] - w[i - 1]) ^ 2)
			end
		end
		misfit(g, ds, grade, look, m)
	end
	local tol, earth = R.ClimbFlowTol, R.ClimbFlowEarth
	local function cost(): number
		local c = 0
		for i = 1, n do
			local e = math.abs(m[i])
			c += ds[i] * (math.max(0, e - tol) + 4 * math.max(0, e - earth))
		end
		return c
	end
	local best, bestCost = phase0, math.huge
	for q = 0, R.ClimbFlowPhases - 1 do
		local phase = phase0 + 2 * math.pi * q / R.ClimbFlowPhases
		line(phase)
		local c = cost()
		if c < bestCost - 1e-6 then
			best, bestCost = phase, c
		end
	end
	-- CUT BACK where it still leaves the road more than `ClimbFlowEarth` off the ground, or near
	-- old road: the swing there and a quarter wave either side
	local scale = table.create(n, 1)
	for _ = 1, R.ClimbFlowTrims do
		line(best, scale)
		local any = false
		for i = 1, n do
			local e = math.abs(m[i])
			local q = 1
			if e > earth then
				q = earth / e
			end
			if math.abs(w[i]) > cell and i % 2 == 1 and blocked(Range.world(r, T[i] + w[i], V[i])) then
				q = math.min(q, 0.3)
			end
			if q < 1 then
				any = true
				local span = math.max(1, math.floor(lam[i] * 0.25 / step))
				for j = math.max(1, i - span), math.min(n, i + span) do
					local d = math.abs(j - i) / span
					scale[j] = math.min(scale[j], q + (1 - q) * d)
				end
			end
		end
		if not any then
			break
		end
	end
	line(best, scale)
	local profile = table.create(n, 0)
	local most, shortest = 0, math.huge
	for i = 1, n do
		profile[i] = w[i]
		most = math.max(most, math.abs(w[i]))
		if math.max(ampUp[i], ampDown[i]) * scale[i] > 1 then
			shortest = math.min(shortest, lam[i])
		end
	end
	if most < 1 then
		return nil
	end
	return { amp = most, wave = shortest, phase = best, upTo = upTo, profile = profile, step = step, trim = -math.huge }
end

-- The swing `along` studs into the leg (`SplineGen._weaveAt`)
function ClimbFlow.at(w: Weave, along: number): number
	if along <= w.trim then
		return 0
	end
	local p = w.profile
	local x = along / w.step
	if x <= 0 or x >= #p - 1 then
		return 0
	end
	local j = math.floor(x)
	local u = x - j
	-- (after a trim the swing grows back over half a wave)
	return (p[j + 1] + (p[j + 2] - p[j + 1]) * u) * ease((along - w.trim) / (0.5 * w.wave))
end

-- How much worse an option along a flowing climb leg is for the earthwork it leaves: its
-- highest fill, its deepest cut and how far off the ground it ends (`SplineGen._followGrade`),
-- and `run`, how long the road behind it has already been deeper than 20 studs. The second
-- value is true when the option breaks a limit (laid only if nothing else is clear).
function ClimbFlow.earth(fill: number, cut: number, endOff: number, len: number, run: number): (number, boolean)
	local R = Config.Range
	local c = R.ClimbFlowFillCost * math.max(0, fill - R.ClimbFlowFillTol)
		+ R.ClimbFlowCutCost * math.max(0, cut - R.ClimbFlowCutTol)
		+ R.ClimbFlowEndCost * math.max(0, math.abs(endOff) - R.ClimbFlowEndTol)
	local over = cut > R.ClimbFlowCutMax or fill > R.ClimbFlowFillMax or (math.max(cut, fill) > 20 and run + len > R.ClimbFlowRun)
	return c, over
end

-- How far back from the road's end it has been more than 20 studs off the ground (cut or
-- fill), up to `ClimbFlowRun` studs back: read every `CheckStep` on the road laid
function ClimbFlow.run(f: Ground.Field, sp: any): number
	local R = Config.Range
	local step = Config.Spline.CheckStep
	local s = sp.length
	local back = 0
	while back <= R.ClimbFlowRun and back < s do
		local x, z = sp:planAt(s - back)
		if math.abs(Ground.h(f, x, z) - sp:heightAt(s - back)) <= 20 then
			break
		end
		back += step
	end
	return back
end

return ClimbFlow
