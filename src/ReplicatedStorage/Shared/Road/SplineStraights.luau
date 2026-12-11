--!strict
-- SplineStraights: the road's long straights, counted as `Road/SplineGen` lays it, and when
-- the guard is on (features/road-shape.md; DECISIONS.md 2026-12-11). Pure maths: no
-- instances. Used only while `Config.Range.StraightCap` is on.
--
-- A LONG STRAIGHT is a run of `LongStraight` studs whose heading stays within `StraightBand`
-- (between its most-left and most-right heading). The heading is read every `CheckStep` studs
-- as each section is laid, and the RUN is the longest stretch back from the road's end whose
-- heading stays within the band.
--
-- Each CLIMB and each DESCENT (`phase`) may have `StraightAllowed` of them, the first that
-- form: a run is counted the moment it reaches `LongStraight`, and runs on as far as it would
-- have. After that, the GUARD (`guarded`) is on whenever the run has reached `StraightGuard`
-- studs past the counted straight's end: the next section turns at `StraightBreak` or tighter.
-- The count starts again on each climb and descent; a counted straight that carries on into
-- the next one counts in that one too.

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

-- Whether the next section is held to turning: the climb's or descent's allowed long straights
-- are used and the run has reached `StraightGuard` past the last counted one.
function Straights.guarded(tr: Tracker): boolean
	local R = Config.Range
	local n = #tr.s
	if n == 0 or tr.count < R.StraightAllowed then
		return false
	end
	return tr.s[n] - math.max(tr.s[tr.first], tr.countedTo) >= R.StraightGuard
end

-- Whether a section from heading `yaw0` ending on heading `yaw1` (as `Spline.yawAt`) takes the
-- road out of the run's band: a bend that keeps within it is still the straight.
function Straights.leaves(tr: Tracker, yaw0: number, yaw1: number): boolean
	local hi, lo = math.max(tr.hi, yaw0), math.min(tr.lo, yaw0)
	return math.max(hi, yaw1) - math.min(lo, yaw1) > math.rad(Config.Range.StraightBand)
end

return Straights
