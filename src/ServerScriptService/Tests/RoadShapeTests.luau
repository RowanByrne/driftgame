--!nonstrict
-- RoadShapeTests: the road's long straights (features/road-shape.md). Pure maths, Studio only:
--   require(game.ServerScriptService.Tests.RoadShapeTests).run()
--   ...road(nil, { variants = true })   -- the report alone, and how other numbers would count
-- About a minute for its 17 roads: from execute_luau, run it in a task.spawn.
--
-- On `RangeTests`' road seeds (1 to 16, 50 000 studs each), and seed 7 again to 100 000 (past
-- its recorded drive), each road's:
--   * LONG STRAIGHTS: a run of at least `Range.LongStraight` studs whose heading stays within
--     `Range.StraightBand` (between its most-left and most-right), read every `STEP` studs, runs
--     that overlap being one straight (a long gentle sweep is one), as the generator counts them;
--     each with its length, the climb or descent it is on and what laid it (the sections under
--     it, by length);
--   * A CLIMB is the road on the face of the ridge ahead, a DESCENT the road on the face of the
--     one behind, toward the ridge ahead (`Range.shape`'s ridge against `Range.ridgeAhead`, split
--     on the valley floor), never going back to one it has left: the rule the guard counts by
--     (`Road/SplineStraights`);
--   * FLICKS: the curvature changing side, both sides tighter than `Range.StraightBreak`, per
--     1 000 studs;
--   * WALLED IN: `SplineContourTests`' measure, every 25 studs both shoulders (37 studs out) more
--     than 30 studs under h, on climbs and descents; the deepest cut and the highest fill;
--   * a FINGERPRINT of every section's numbers, so two builds can be shown to lay the same road.
-- A long straight with an escape, a rescue or a section the guard laid not fitting under it
-- (FALLBACK: laid only when nothing else would do), or on seed 7's recorded drive, is listed but
-- not counted against its climb or descent. One mostly a planned turn's own road (PLANNED: a
-- hairpin's run out, a tight hairpin's legs, which the guard never touches) is counted, and the
-- report says how many climbs and descents are over the limit without those too.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

assert(RunService:IsStudio(), "RoadShapeTests is Studio only")

local Config = require(ReplicatedStorage.Shared.Config)
local Ground = require(ReplicatedStorage.Shared.Road.Ground)
local Range = require(ReplicatedStorage.Shared.Road.Range)

local Tests = {}

local ROAD_SEEDS = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 } -- `RangeTests`'
local ROAD_LENGTH = 50000 -- studs (`RangeTests`')
local LONG_SEED, LONG_LENGTH = 7, 100000 -- seed 7 again, past its recorded drive
local RECORDED_SEED7_END = 36555 -- `RangeTests`': the recorded drive ends here
local STEP = 8 -- studs between headings read (the clearance grid's spacing)
local WALL_STEP, WALL_OUT, WALL_HIGH = 25, 37, 30 -- studs (`SplineContourTests`' measure)
local CUT_STEP = 16 -- studs
-- (what other numbers would count, for `variants`: {length, band})
local VARIANTS = { { 300, 10 }, { 400, 5 }, { 400, 10 }, { 400, 15 }, { 600, 10 }, { 800, 10 } }

-- what a planned turn laid
local PLANNED = { hairpin = true, ["tight hairpin"] = true, straighten = true }

-- the stretch a random section was laid in, by the plan item's `what`
local STRETCH = {
	pass = "run to the pass",
	leg = "old leg",
	wait = "wait (a refused turn)",
	traverse = "leg (random)",
}

local function fmt(x: number, p: number?): string
	return string.format("%." .. tostring(p or 0) .. "f", x)
end

local function numbers(longStraight: number?, band: number?)
	local R = Config.Range
	return longStraight or R.LongStraight or 400, math.rad(band or R.StraightBand or 10), 1 / (R.StraightBreak or 600), R.StraightAllowed or 1
end

-- A climb or descent, from its key (`phase`).
local function phaseName(key: number): string
	return if key % 2 == 1 then `climb {(key - 1) // 2}` else `descent {key // 2}`
end

-- The climb or descent at (x, z), as a number that only grows along the road: 2k toward ridge k
-- coming down, 2k + 1 climbing it.
local function phase(r, x: number, z: number): number
	local k = Range.ridgeAhead(r, x, z)
	return 2 * k + (if Range.shape(r, x, z).ridge == k then 1 else 0)
end

-- A fingerprint of a value: every number to 17 digits, every key in order.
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

-- Lay one road to `length`, recording what laid each section. The generator's methods are
-- wrapped on this one road only, and pass everything straight through: the road is the same.
function Tests.lay(_, seed: number, length: number, SplineGen)
	SplineGen = SplineGen or require(ReplicatedStorage.Shared.Road.SplineGen)
	local gen = SplineGen.new(seed, { x = 0, y = 0, z = 0, yaw = 0 })
	local laid = {}
	-- (the first section is laid by `new`, before the wrapping)
	do
		local first = gen.sections[1]
		table.insert(laid, { 0, gen.spline.length, if first and first.tag == "Start" then "start" else "recorded", first and first.tag })
	end
	local made = {}
	local function mark(name: string, label: string)
		local original = SplineGen[name]
		gen[name] = function(self, ...)
			local a, b, c, d = original(self, ...)
			if type(a) == "table" and made[a] == nil then
				made[a] = label
			end
			return a, b, c, d
		end
	end
	mark("_track", "track")
	mark("_candidate", "random")
	mark("_follow", "follow")
	mark("_rescue", "rescue")
	mark("_tight", "tight hairpin")
	do
		local contour = SplineGen._contour
		gen._contour = function(self, original)
			local a = contour(self, original)
			if a ~= original and made[a] == nil then
				made[a] = "contour"
			end
			return a
		end
		local turn = SplineGen._turn
		gen._turn = function(self, item)
			local a = turn(self, item)
			if type(a) == "table" and made[a] == nil then
				made[a] = if item.what == "turnaround" then "hairpin" else item.what
			end
			return a
		end
	end
	local commit = SplineGen._commit
	local misses = 0 -- (`stats.guardFallbacks`, counted before a section is laid)
	gen._commit = function(self, sec)
		local s0 = self.spline.length
		local src = made[sec]
		local miss = (self.stats.guardFallbacks or 0) > misses
		misses = self.stats.guardFallbacks or 0
		local what
		if src == "track" then
			what = if self.leg and self.leg.climb then "climb leg" else "descent leg"
		elseif src == "random" or src == "follow" or src == "contour" then
			local head = self.plan[1]
			local stretch = if head and not head.turn then head.what else "?"
			what = (STRETCH[stretch] or stretch) .. (if src == "random" then "" else ` ({src})`)
		elseif src then
			what = src
		elseif sec.tag == "Escape" then
			what = "escape"
		else
			what = "recorded"
		end
		commit(self, sec)
		table.insert(laid, { s0, self.spline.length, what, sec.tag, miss })
	end
	local t0 = os.clock()
	gen:extendTo(length)
	return gen, laid, (os.clock() - t0) * 1000
end

-- Every long straight in headings `Y` read at `S`, as the generator counts them
-- (`Road/SplineStraights`): at each heading the run back from it within `band`; where that is
-- `minLen` long the road is on a long straight, from the run's start, and one whose run starts
-- before the last one's end is that one carrying on (a long gentle sweep is one straight).
local function straights(S, Y, minLen: number, band: number): { { number } }
	local out = {}
	local cur = nil
	local hiQ, loQ = {}, {}
	local hh, lh, l = 1, 1, 1
	for i = 1, #S do
		local y = Y[i]
		while #hiQ >= hh and Y[hiQ[#hiQ]] <= y do
			table.remove(hiQ)
		end
		table.insert(hiQ, i)
		while #loQ >= lh and Y[loQ[#loQ]] >= y do
			table.remove(loQ)
		end
		table.insert(loQ, i)
		while Y[hiQ[hh]] - Y[loQ[lh]] > band do
			l += 1
			if hiQ[hh] < l then
				hh += 1
			end
			if loQ[lh] < l then
				lh += 1
			end
		end
		if S[i] - S[l] >= minLen then
			if cur and S[l] < S[cur[2]] then
				cur[2] = i
			else
				cur = { l, i }
				table.insert(out, cur)
			end
		end
	end
	return out
end

-- One road's report (`lay`'s road and its record).
function Tests.measure(_, gen, laid, opts)
	local minLen, band, kBreak, allowed = numbers(opts and opts.longStraight, opts and opts.band)
	local sp, f = gen.spline, gen.ground
	local r = f.range
	local from = if r.basins then RECORDED_SEED7_END else 0 -- the generated road starts here
	local S, Y, K, P = {}, {}, {}, {}
	local key = -math.huge
	for s = 0, sp.length, STEP do
		local x, z = sp:planAt(s)
		key = math.max(key, phase(r, x, z))
		table.insert(S, s)
		table.insert(Y, sp:yawAt(s))
		table.insert(K, sp:curvatureAt(s))
		table.insert(P, key)
	end
	-- what laid s0..s1, by length
	local function under(s0: number, s1: number): ({ { any } }, boolean)
		local by, order, total = {}, {}, 0
		local fallback = false
		for _, l in laid do
			local a, b = math.max(l[1], s0), math.min(l[2], s1)
			if b > a then
				if not by[l[3]] then
					by[l[3]] = 0
					table.insert(order, l[3])
				end
				by[l[3]] += b - a
				total += b - a
				if l[3] == "escape" or l[3] == "rescue" or l[5] then
					fallback = true
				end
			end
		end
		local mix = {}
		for _, what in order do
			table.insert(mix, { what, by[what] / math.max(total, 1e-9) })
		end
		table.sort(mix, function(a, b)
			return a[2] > b[2]
		end)
		return mix, fallback
	end
	local list = {}
	local perPhase, ownPhase, phases = {}, {}, {}
	local longest = 0
	for _, w in straights(S, Y, minLen, band) do
		local s0, s1 = S[w[1]], S[w[2]]
		local mid = (w[1] + w[2]) // 2
		local mix, fallback = under(s0, s1)
		local mx, mz = sp:planAt(S[mid])
		local st = {
			s0 = s0,
			s1 = s1,
			len = s1 - s0,
			phase = P[mid],
			mix = mix,
			valley = Ground.where(f, mx, mz).kind == "valley",
			grade = (sp:heightAt(s1) - sp:heightAt(s0)) / math.max(s1 - s0, 1),
			recorded = s0 < from,
			fallback = fallback,
		}
		st.excused = st.recorded or st.fallback
		-- (mostly a planned turn's own road: a hairpin's run out, a tight hairpin's legs, which the
		-- guard never holds to turning)
		st.hairpin = PLANNED[mix[1][1]] == true and mix[1][2] >= 0.5
		table.insert(list, st)
		longest = math.max(longest, st.len)
		if not st.excused then
			if not perPhase[st.phase] then
				perPhase[st.phase] = 0
				ownPhase[st.phase] = 0
				table.insert(phases, st.phase)
			end
			perPhase[st.phase] += 1
			if not st.hairpin then
				ownPhase[st.phase] += 1
			end
		end
	end
	local most, over, onClimbs, onDescents, overOwn = 0, 0, 0, 0, 0
	for _, key in phases do
		local n = perPhase[key]
		most = math.max(most, n)
		if n > allowed then
			over += 1
		end
		if ownPhase[key] > allowed then
			overOwn += 1
		end
		if key % 2 == 1 then
			onClimbs += n
		else
			onDescents += n
		end
	end
	-- every climb and descent the road was on (generated), and its length
	local allPhases, phaseLen = {}, {}
	for i = 1, #S do
		if S[i] >= from then
			if not phaseLen[P[i]] then
				phaseLen[P[i]] = 0
				table.insert(allPhases, P[i])
			end
			phaseLen[P[i]] += STEP
		end
	end
	-- left-right flicks, on the generated road
	local flicks, lastSide = 0, 0
	for i = 1, #S do
		if S[i] >= from and math.abs(K[i]) >= kBreak - 1e-12 then
			local side = if K[i] > 0 then 1 else -1
			if lastSide ~= 0 and side ~= lastSide then
				flicks += 1
			end
			lastSide = side
		end
	end
	-- walled in, the deepest cut and the highest fill, on climbs and descents
	local walls = { [0] = 0, [1] = 0 }
	local cut = { [0] = 0, [1] = 0 }
	local fill = { [0] = 0, [1] = 0 }
	for s = 0, sp.length, WALL_STEP do
		local p = P[math.min(#P, s // STEP + 1)] % 2
		local lx, ly, lz = sp:surfaceXYZ(s, -WALL_OUT)
		local rx, ry, rz = sp:surfaceXYZ(s, WALL_OUT)
		if math.min(Ground.h(f, lx, lz) - ly, Ground.h(f, rx, rz) - ry) > WALL_HIGH then
			walls[p] += WALL_STEP
		end
	end
	for s = 0, sp.length, CUT_STEP do
		local p = P[math.min(#P, s // STEP + 1)] % 2
		local x, z = sp:planAt(s)
		local off = Ground.h(f, x, z) - sp:heightAt(s)
		cut[p] = math.max(cut[p], off)
		fill[p] = math.max(fill[p], -off)
	end
	local escapes, rescues = 0, 0
	for _, l in laid do
		if l[3] == "escape" then
			escapes += 1
		elseif l[3] == "rescue" then
			rescues += 1
		end
	end
	local out = {
		length = sp.length,
		generated = sp.length - from,
		straights = list,
		counted = onClimbs + onDescents,
		onClimbs = onClimbs,
		onDescents = onDescents,
		most = most,
		over = over,
		overOwn = overOwn,
		phases = #allPhases,
		longest = longest,
		flicks = flicks,
		walls = walls,
		cut = cut,
		fill = fill,
		escapes = escapes,
		rescues = rescues,
		fingerprint = fingerprint(gen.sections),
		stats = gen.stats,
	}
	if opts and opts.variants then
		out.variants = {}
		for _, v in VARIANTS do
			local n, nLong = 0, 0
			for _, w in straights(S, Y, v[1], math.rad(v[2])) do
				if S[w[1]] >= from then
					n += 1
					if S[w[2]] - S[w[1]] >= 2 * v[1] then
						nLong += 1
					end
				end
			end
			table.insert(out.variants, { v[1], v[2], n, nLong })
		end
	end
	return out
end

-- Every road (`ROAD_SEEDS` to `ROAD_LENGTH`, and `LONG_SEED` to `LONG_LENGTH`), its report and
-- lines, and the totals. `opts.seeds`, `opts.length` and `opts.long = false` change which.
function Tests.road(_, opts)
	local seeds = (opts and opts.seeds) or ROAD_SEEDS
	local length = (opts and opts.length) or ROAD_LENGTH
	local roads = {}
	local jobs = {}
	for _, seed in seeds do
		table.insert(jobs, { seed, length, tostring(seed) })
	end
	if not (opts and opts.long == false) then
		table.insert(jobs, { LONG_SEED, LONG_LENGTH, `{LONG_SEED} long` })
	end
	local lines = {}
	local tot = {
		length = 0,
		generated = 0,
		straights = 0,
		counted = 0,
		onClimbs = 0,
		onDescents = 0,
		most = 0,
		over = 0,
		overOwn = 0,
		phases = 0,
		longest = 0,
		flicks = 0,
		walls = { [0] = 0, [1] = 0 },
		cut = { [0] = 0, [1] = 0 },
		fill = { [0] = 0, [1] = 0 },
		escapes = 0,
		rescues = 0,
		stalls = 0,
		worstMs = 0,
		bySource = {},
		sources = {},
		guarded = 0,
		fallbacks = 0,
	}
	for _, job in jobs do
		local gen, laid, ms = Tests.lay(nil, job[1], job[2], opts and opts.SplineGen)
		local m = Tests.measure(nil, gen, laid, opts)
		m.name, m.ms = job[3], ms
		table.insert(roads, m)
		local st = m.stats
		-- (the 16 roads' totals: seed 7 long is reported by itself)
		if job[3] ~= `{LONG_SEED} long` then
			tot.length += m.length
			tot.generated += m.generated
			tot.straights += #m.straights
			tot.counted += m.counted
			tot.onClimbs += m.onClimbs
			tot.onDescents += m.onDescents
			tot.most = math.max(tot.most, m.most)
			tot.over += m.over
			tot.overOwn += m.overOwn
			tot.phases += m.phases
			tot.longest = math.max(tot.longest, m.longest)
			tot.flicks += m.flicks
			for p = 0, 1 do
				tot.walls[p] += m.walls[p]
				tot.cut[p] = math.max(tot.cut[p], m.cut[p])
				tot.fill[p] = math.max(tot.fill[p], m.fill[p])
			end
			tot.escapes += m.escapes
			tot.rescues += m.rescues
			tot.stalls += if st.stalled then 1 else 0
			tot.worstMs = math.max(tot.worstMs, st.worstMs)
			tot.guarded += st.guarded or 0
			tot.fallbacks += st.guardFallbacks or 0
			for _, s in m.straights do
				if not s.recorded then
					local what = s.mix[1][1]
					if not tot.bySource[what] then
						tot.bySource[what] = 0
						table.insert(tot.sources, what)
					end
					tot.bySource[what] += 1
				end
			end
		end
		local each = {}
		for _, s in m.straights do
			local mix = {}
			for i = 1, math.min(3, #s.mix) do
				table.insert(mix, `{s.mix[i][1]} {fmt(100 * s.mix[i][2])}%`)
			end
			table.insert(
				each,
				`{fmt(s.s0 / 1000, 1)}k {fmt(s.len)} ({phaseName(s.phase)}{if s.valley then ", valley floor" else ""}, grade {fmt(100 * s.grade, 1)}%{if s.recorded then ", RECORDED" elseif s.fallback then ", FALLBACK" elseif s.hairpin then ", PLANNED" else ""}: {table.concat(mix, ", ")})`
			)
		end
		local variants = ""
		if m.variants then
			local v = {}
			for _, x in m.variants do
				table.insert(v, `{x[1]}/{x[2]}deg {x[3]}`)
			end
			variants = ` | other numbers: {table.concat(v, ", ")}`
		end
		table.insert(
			lines,
			`seed {m.name}: {fmt(m.length)} studs{if st.stalled then " STALLED" else ""} in {fmt(ms)} ms (worst step {fmt(st.worstMs, 1)}) | long straights {#m.straights}, counted {m.counted} (climbs {m.onClimbs}, descents {m.onDescents}; most in one {m.most}, over the limit {m.over} of {m.phases}, {m.overOwn} not counting planned turns' own), longest {fmt(m.longest)} | flicks {fmt(1000 * m.flicks / math.max(m.generated, 1), 2)}/1000 | walled climbs {m.walls[1]}, descents {m.walls[0]} | cut {fmt(math.max(m.cut[0], m.cut[1]))}, fill {fmt(math.max(m.fill[0], m.fill[1]))} | escapes {m.escapes}, rescues {m.rescues}, guarded {st.guarded or 0} (fallbacks {st.guardFallbacks or 0}) | {m.fingerprint}{variants}`
		)
		table.insert(lines, "    " .. (if #each > 0 then table.concat(each, "; ") else "none"))
		task.wait()
	end
	local src = {}
	table.sort(tot.sources, function(a, b)
		return tot.bySource[a] > tot.bySource[b]
	end)
	for _, what in tot.sources do
		table.insert(src, `{what} {tot.bySource[what]}`)
	end
	table.insert(
		lines,
		`ALL ({#seeds} roads): {fmt(tot.length)} studs, {tot.stalls} stalled | long straights {tot.straights}, counted {tot.counted} (climbs {tot.onClimbs}, descents {tot.onDescents}) over {tot.phases} climbs and descents; most in one {tot.most}, over the limit {tot.over} ({tot.overOwn} not counting planned turns' own); longest {fmt(tot.longest)} | laid by: {table.concat(src, ", ")} | flicks {fmt(1000 * tot.flicks / math.max(tot.generated, 1), 2)}/1000 | walled climbs {tot.walls[1]}, descents {tot.walls[0]} | deepest cut climbs {fmt(tot.cut[1])}, descents {fmt(tot.cut[0])}; highest fill climbs {fmt(tot.fill[1])}, descents {fmt(tot.fill[0])} | escapes {tot.escapes}, rescues {tot.rescues}, guarded {tot.guarded} (fallbacks {tot.fallbacks}) | worst step {fmt(tot.worstMs, 1)} ms`
	)
	return { lines = lines, totals = tot, roads = roads, text = table.concat(lines, "\n") }
end

function Tests.run(_, opts)
	local checks = {}
	local function check(name: string, ok: boolean, detail: string?)
		table.insert(checks, { name = name, ok = ok, detail = detail })
	end
	local ok, err = pcall(function()
		local R = Config.Range
		local res = Tests.road(nil, opts)
		local t = res.totals
		local long = res.roads[#res.roads]
		if R.StraightCap then
			check(
				"at most one long straight a climb or descent, bar fallbacks and planned turns' own",
				t.overOwn == 0 and (long == nil or long.overOwn == 0),
				`{t.overOwn} climbs and descents over the limit (seed {LONG_SEED} long: {if long then long.overOwn else 0}); with planned turns' own counted, {t.over}, most in one {t.most}`
			)
		else
			check("the long straights, counted (StraightCap is off: nothing guards them)", true, `{t.counted} over {t.phases} climbs and descents, most in one {t.most}`)
		end
		check("no road stalls", t.stalls == 0, `{t.stalls} stalled`)
		check("the report", true, res.text)
	end)
	if not ok then
		check("the road shape tests ran", false, tostring(err))
	end
	local passed = true
	for _, c in checks do
		if not c.ok then
			passed = false
		end
	end
	return { passed = passed, checks = checks }
end

return Tests
