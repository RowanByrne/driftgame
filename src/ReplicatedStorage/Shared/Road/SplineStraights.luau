--!strict
-- SplineStraights: the road's long straights, counted as `Road/SplineGen` lays it, and the
-- guard that keeps a climb or descent to its allowed ones (features/road-shape.md; DECISIONS.md
-- 2026-12-11). Pure maths: no instances. Used only while `Config.Range.StraightCap` is on.
--
-- A LONG STRAIGHT is a run of `LongStraight` studs whose heading stays within `StraightBand`
-- (between its most-left and most-right heading). The heading is read every `CheckStep` studs
-- as each section is laid, and the RUN is the longest stretch back from the road's end whose
-- heading stays within the band.
--
-- Each CLIMB and each DESCENT (`phase`) may have `StraightAllowed` of them, the first that
-- form: a run is counted the moment it reaches `LongStraight`, and runs on as far as it would
-- have. After that the road is HELD (`held`): a section is chosen only if it FITS (`fits`): along
-- it the run never reaches `LongStraight`, and where it ends the run is within `StraightGuard`
-- (both from the counted straight's end, where the run overlaps it). So a nearly straight run
-- grows to `StraightGuard` at most, and then the road bends out of its band. The count starts
-- again on each climb and descent; a counted straight that carries on into the next one counts
-- there too.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Range = require(script.Parent.Range)
local Spline = require(script.Parent.Spline)

local Straights = {}

export type Tracker = {
	key: number, -- the climb or descent the road's end is on (`phase`)
	count: number, -- long straights counted on it
	countedTo: number, -- s: how far the last counted straight reached
	s: { number }, -- the road's heading every `CheckStep` studs...
	y: { number },
	first: number, -- ...from the run's start (the index in `s`)
	at: number, -- s: the next heading to read
}

local KEEP = 256 -- headings behind the run kept before they are let go

-- The climb or descent at (x, z): 2k on the face of ridge k - 1 coming down toward ridge k
-- (the valley floor's near half included), 2k + 1 on ridge k's own face climbing it. Along the
-- road the tracker keeps the highest it has seen, so a road that falls back onto a valley floor
-- is still on its climb.
function Straights.phase(r: Range.Range, x: number, z: number): number
	local k = Range.ridgeAhead(r, x, z)
	return 2 * k + (if Range.shape(r, x, z).ridge == k then 1 else 0)
end

function Straights.new(): Tracker
	return { key = -math.huge, count = 0, countedTo = -math.huge, s = {}, y = {}, first = 1, at = 0 }
end

-- After a section is laid: read the headings of the new road and, at each, the run back from
-- it; a run that has just reached `LongStraight` and does not overlap the last counted straight
-- is a new one, counted. `key` is the phase at the road's end. Returns true when one was counted.
function Straights.laid(tr: Tracker, spline: Spline.Spline, key: number): boolean
	local R = Config.Range
	local step = Config.Spline.CheckStep
	local band = math.rad(R.StraightBand)
	local S, Y = tr.s, tr.y
	local fresh = #S + 1
	while tr.at <= spline.length + 1e-6 do
		table.insert(S, tr.at)
		table.insert(Y, spline:yawAt(tr.at))
		tr.at += step
	end
	local n = #S
	if key > tr.key then
		-- a new climb or descent: its count starts again, with the counted straight the road is
		-- still on if it carries on into it
		tr.key = key
		tr.count = if fresh > 1 and tr.countedTo >= S[fresh - 1] then 1 else 0
	end
	local counted = false
	for i = fresh, n do
		-- (back from heading i while the band holds: never past the last run's start, whose band
		-- already broke one heading further back)
		local hi, lo = Y[i], Y[i]
		local j = i
		while j > tr.first do
			local y = Y[j - 1]
			local h2, l2 = math.max(hi, y), math.min(lo, y)
			if h2 - l2 > band then
				break
			end
			hi, lo, j = h2, l2, j - 1
		end
		tr.first = j
		if S[i] - S[j] >= R.LongStraight then
			if S[j] >= tr.countedTo then
				tr.count += 1
				counted = true
			end
			tr.countedTo = S[i]
		end
	end
	local j = tr.first
	if j > KEEP then
		local m = n - j + 1
		table.move(S, j, n, 1)
		table.move(Y, j, n, 1)
		for i = n, m + 1, -1 do
			S[i] = nil
			Y[i] = nil
		end
		tr.first = 1
	end
	return counted
end

-- Whether the road is held, and if so how long its run is (studs, from the counted straight's
-- end if it overlaps it) at `length`, the road's end: nil while this climb's or descent's
-- allowed straights are not all used, or the road is still on the counted one, running on.
function Straights.held(tr: Tracker, length: number): number?
	local R = Config.Range
	local n = #tr.s
	if n == 0 or tr.count < R.StraightAllowed then
		return nil
	end
	local from = tr.s[tr.first]
	if from < tr.countedTo and tr.s[n] - from >= R.LongStraight then
		return nil
	end
	return length - math.max(from, tr.countedTo)
end

-- The heading `u` studs into curvature knots `knots` (as `Spline.Section.k`), from `yaw0`, `k0`.
local function yawAt(yaw0: number, k0: number, knots: { number }, u: number): number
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
	return yaw + k * (u - s)
end

-- Whether a section of curvature knots `knots`, laid from the road's end (`length`, heading
-- `yaw0`, curvature `k0`), fits: read every `CheckStep` studs along it, the run (the longest
-- stretch back within the band, from the counted straight's end if it overlaps it) never
-- reaches `LongStraight`, and is within `StraightGuard` where the section ends. So a section
-- either ends before the run has grown past `StraightGuard`, or bends far enough out of it in
-- time; a bend that keeps within the band is still the straight.
function Straights.fits(tr: Tracker, length: number, yaw0: number, k0: number, knots: { number }): boolean
	local R = Config.Range
	local band = math.rad(R.StraightBand)
	local step = Config.Spline.CheckStep
	local len = knots[#knots - 1]
	-- the run's headings (no run ending further on starts before it), the road's end, then the
	-- section's
	local ss, ys = {}, {}
	for i = tr.first, #tr.s do
		table.insert(ss, tr.s[i])
		table.insert(ys, tr.y[i])
	end
	if #ss == 0 or length > ss[#ss] + 1e-6 then
		table.insert(ss, length)
		table.insert(ys, yaw0)
	end
	local before = #ss
	local u = 0
	repeat
		u = math.min(u + step, len)
		table.insert(ss, length + u)
		table.insert(ys, yawAt(yaw0, k0, knots, u))
	until u >= len
	-- the run back from each heading (two pointers, the most-left and most-right kept in order)
	local hiQ, loQ = {}, {}
	local hh, lh, l = 1, 1, 1
	for i = 1, #ss do
		local y = ys[i]
		while #hiQ >= hh and ys[hiQ[#hiQ]] <= y do
			table.remove(hiQ)
		end
		table.insert(hiQ, i)
		while #loQ >= lh and ys[loQ[#loQ]] >= y do
			table.remove(loQ)
		end
		table.insert(loQ, i)
		while ys[hiQ[hh]] - ys[loQ[lh]] > band do
			l += 1
			if hiQ[hh] < l then
				hh += 1
			end
			if loQ[lh] < l then
				lh += 1
			end
		end
		if i > before then
			local run = ss[i] - math.max(ss[l], tr.countedTo)
			if run >= R.LongStraight then
				return false
			end
			if i == #ss then
				return run <= R.StraightGuard
			end
		end
	end
	return true
end

return Straights
