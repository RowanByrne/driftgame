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
-- have. After that the road is HELD (`held`): a section is chosen only if it FITS (`fits`),
-- ending with the run still within `StraightGuard` studs (past the counted straight's end), or
-- bending out of the run's band before the run reaches `LongStraight`. The count starts again on
-- each climb and descent; a counted straight that carries on into the next one counts there too.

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
	hi: number, -- the run's most-left heading (radians, as `Spline.yawAt`)...
	lo: number, -- ...and most-right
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
	return { key = -math.huge, count = 0, countedTo = -math.huge, s = {}, y = {}, first = 1, at = 0, hi = 0, lo = 0 }
end

-- After a section is laid: read the headings of the new road, find the run back from the end,
-- and count it if it has just become a long straight. `key` is the phase at the road's end.
-- Returns true when a long straight was counted.
function Straights.laid(tr: Tracker, spline: Spline.Spline, key: number): boolean
	local R = Config.Range
	local step = Config.Spline.CheckStep
	local band = math.rad(R.StraightBand)
	local S, Y = tr.s, tr.y
	while tr.at <= spline.length + 1e-6 do
		table.insert(S, tr.at)
		table.insert(Y, spline:yawAt(tr.at))
		tr.at += step
	end
	local n = #S
	-- (back from the end while the band holds: never past the last run's start, whose band
	-- already broke one heading further back)
	local hi, lo = Y[n], Y[n]
	local j = n
	while j > tr.first do
		local y = Y[j - 1]
		local h2, l2 = math.max(hi, y), math.min(lo, y)
		if h2 - l2 > band then
			break
		end
		hi, lo, j = h2, l2, j - 1
	end
	if j > KEEP then
		local m = n - j + 1
		table.move(S, j, n, 1)
		table.move(Y, j, n, 1)
		for i = n, m + 1, -1 do
			S[i] = nil
			Y[i] = nil
		end
		j, n = 1, m
	end
	tr.first, tr.hi, tr.lo = j, hi, lo
	local from, tip = S[j], S[n]
	local long = tip - from >= R.LongStraight
	if key > tr.key then
		-- a new climb or descent: its count starts again, with the counted straight the road is
		-- still on if it carries on into it
		tr.key = key
		tr.count = if long and from < tr.countedTo then 1 else 0
	end
	local counted = false
	if long then
		if from >= tr.countedTo then
			tr.count += 1
			counted = true
		end
		tr.countedTo = tip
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

-- Whether a section of curvature knots `knots`, laid from the road's end (heading `yaw0`,
-- curvature `k0`) with the run `run` studs long (`held`), fits: it ends with the run still
-- within `StraightGuard`, or it bends out of the run's band before the run reaches
-- `LongStraight`.
function Straights.fits(tr: Tracker, run: number, yaw0: number, k0: number, knots: { number }): boolean
	local R = Config.Range
	local band = math.rad(R.StraightBand)
	local step = Config.Spline.CheckStep
	local len = knots[#knots - 1]
	local hi, lo = math.max(tr.hi, yaw0), math.min(tr.lo, yaw0)
	local u = 0
	while true do
		u = math.min(u + step, len)
		local y = yawAt(yaw0, k0, knots, u)
		hi, lo = math.max(hi, y), math.min(lo, y)
		if hi - lo > band then
			return run + u < R.LongStraight
		end
		if u >= len then
			return run + len <= R.StraightGuard
		end
		if run + u >= R.LongStraight then
			return false
		end
	end
end

return Straights
