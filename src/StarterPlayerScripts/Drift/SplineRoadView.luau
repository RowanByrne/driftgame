--!strict
-- SplineRoadView: the spline road drawn round the car, chunk by chunk, on this device
-- (features/spline-road.md "The mesh, purely visual", T-135).
--
-- The server makes no road parts at all. Each client draws its own copy of the curve as
-- meshes (`Road/SplineMesh`), `ChunkLength` studs at a time, from the player's "Road behind"
-- (`Drift/RoadBehind`, T-230) behind the car to the player's "Road ahead" (`Drift/RoadAhead`,
-- T-263) in front, and takes chunks down as the car leaves them. One chunk is built at a time,
-- nearest the car first, so a frame never pays for more than one.
--
-- OUT OF MESH BUDGET (T-230, T-273, T-274): the road near the car never gives way.
--   1. A chunk once drawn holds none of the client's mesh memory, and building one holds only
--      its own size for a moment, never a growable mesh (`SplineMesh` "THE TEMPLATES", T-274).
--   2. A chunk that still cannot be made asks the other mesh users to give way first
--      (`Drift/MeshBudget`: the ground's spare tiles, then coarser ground far out).
--   3. Then it lets this road's own FAR chunks go, never one within `Mesh.Near` of the car:
--      behind the car first, the furthest first, then the furthest ahead past the one it
--      builds. The window that side stays that short (`behindCap`, `aheadCap`) until the
--      player changes a setting, but never shorter than `Near`.
--   4. A chunk already drawn that could not be redrawn (far to whole as the car nears it,
--      or to more road) KEEPS ITS OLD MESH, and nothing is redrawn for `Mesh.Budget.HoldSeconds`.
--      Only a chunk with nothing drawn at all is drawn as parts (below), and redrawn as a mesh
--      once there is room.
--
-- A DEVICE THAT CANNOT MAKE A MESH still sees the road: the chunk is drawn as parts instead
-- (`Road/SplineParts`, nothing queryable, tarmac only), and `fallbacks` counts how often.
-- Either way the car drives on the maths, not on anything drawn here.
--
-- FEWER REDRAWS (T-288): every chunk drawn is an opaque content, and a client may make only
-- `Mesh.OpaqueCap` of them a session (`Road/OpaqueBudget`, T-284). So two redraws that showed
-- for moments are skipped, neither changing what the player sees:
--   1. A whole chunk that falls `Near.Behind` behind the car is not drawn again far when it
--      leaves the window within a chunk (`_leavesIn`): at Short behind it left about 120 studs
--      later, so half the defaults' contents went to chunks shown for two seconds. It stays
--      whole until it goes. Only a chunk that holds no mesh memory (opaque): one holding a
--      fixed-size mesh (past the cap) is still drawn far, which frees most of it; and when the
--      budget asks, it is let go as any far chunk is (`_isFar` is by position).
--   2. The far chunk at the road's end (Longest ahead reaches it) is drawn, and drawn again as
--      the road grows, only once there is `GROW_FAR_END` of a chunk more road for it, or it
--      can be whole (`_worthDrawing`): it was redrawn every section (~200 studs), up to 40% of
--      builds. So the drawn road may end up to that much short of the road's end, which is at
--      least the longest "Road ahead" past the leader's section (`RoadService`): at Longest,
--      never nearer than about 2 260 studs from the car. A chunk within `Near` is drawn as before.
-- In Studio, `workspace.__redraw_all = true` redraws as before T-288, to compare.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Spline = require(ReplicatedStorage.Shared.Road.Spline)
local SplineMesh = require(ReplicatedStorage.Shared.Road.SplineMesh)
local SplineParts = require(ReplicatedStorage.Shared.Road.SplineParts)
local MeshBudget = require(script.Parent.MeshBudget)
local RoadAhead = require(script.Parent.RoadAhead)
local RoadBehind = require(script.Parent.RoadBehind)

local SplineRoadView = {}
SplineRoadView.__index = SplineRoadView

-- (T-288) a far chunk at the road's end is drawn again only once the road has grown this share
-- of a chunk past what it shows (or it can be whole)
local GROW_FAR_END = 0.5
-- (T-288) a whole chunk behind the car is not drawn again far if it leaves the window within
-- this share of a chunk
local LEAVES_WITHIN = 1

local isStudio = RunService:IsStudio()

-- Studio only: redraw as before T-288, to compare
local function redrawAll(): boolean
	return isStudio and Workspace:GetAttribute("__redraw_all") == true
end

export type View = typeof(setmetatable(
	{} :: {
		spline: Spline.Spline,
		folder: Folder,
		chunks: { [number]: Instance },
		building: number?,
		forceFallback: boolean,
		dead: boolean,
		built: number,
		fallbacks: number,
		removed: number,
		lastMs: number,
		worstMs: number,
		lastSliceMs: number, -- the most of the last build any one frame paid (T-193)
		worstSliceMs: number,
		lastSlices: number, -- frames the last build was spread over
		triangles: number,
		lastError: string?,
		closing: BasePart?,
		closingS: number?,
		short: { [number]: number }, -- chunk -> the road's length when it was built short
		rebuilt: number,
		-- THE ROAD BEHIND (T-230): the car's chunk at the last update, chunks the budget made
		-- us let go of, how many whole chunks behind the car's own may stay since (nil: the
		-- setting's), each held chunk's triangles, and the setting's connection
		here: number,
		at: number, -- the car's distance along the road at the last update
		squeezed: number,
		behindCap: number?,
		aheadCap: number?, -- whole chunks ahead of the car's own that may stay (T-273)
		tris: { [number]: number },
		fixed: { [number]: boolean }, -- chunk -> holds a fixed-size mesh, not opaque (T-274)
		far: { [number]: boolean }, -- chunk -> built at the far detail (T-263)
		behindConn: any,
		aheadConn: any, -- the player's "Road ahead" (T-263)
		-- OUT OF MESH MEMORY (T-273): no chunk already drawn is redrawn before `holdUntil`;
		-- the times the others were asked to give way, a redraw kept the old mesh, and a
		-- build was out of memory at all
		holdUntil: number,
		asked: number,
		kept: number,
		budgetFails: number,
		-- FEWER REDRAWS (T-288): whole chunks left whole as they leave behind (each counted once),
		-- far chunks drawn again far (behind), and draws of the road's far end put off for more road
		keptWhole: { [number]: boolean },
		farKept: number,
		farRedrawn: number,
		endWaits: number,
		endWaiting: { [number]: number }, -- chunk -> the road's length when it was last put off
	},
	SplineRoadView
))

function SplineRoadView.new(spline: Spline.Spline, parent: Instance?): View
	local folder = Instance.new("Folder")
	folder.Name = "SplineRoad"
	folder.Parent = parent or Workspace
	local self = setmetatable({
		spline = spline,
		folder = folder,
		chunks = {},
		building = nil,
		forceFallback = false,
		dead = false,
		built = 0,
		fallbacks = 0,
		removed = 0,
		lastMs = 0,
		worstMs = 0,
		lastSliceMs = 0,
		worstSliceMs = 0,
		lastSlices = 0,
		triangles = 0,
		lastError = nil,
		closing = nil,
		closingS = nil,
		short = {},
		rebuilt = 0,
		here = 0,
		at = 0,
		squeezed = 0,
		behindCap = nil,
		aheadCap = nil,
		tris = {},
		fixed = {},
		far = {},
		behindConn = nil,
		aheadConn = nil,
		holdUntil = 0,
		asked = 0,
		kept = 0,
		budgetFails = 0,
		keptWhole = {},
		farKept = 0,
		farRedrawn = 0,
		endWaits = 0,
		endWaiting = {},
	}, SplineRoadView)
	-- a longer setting asks again, whatever the budget said before
	self.behindConn = RoadBehind.Changed:Connect(function()
		self.behindCap = nil
		self.aheadCap = nil
	end)
	-- and a shorter road ahead leaves room for the road behind again (T-263); a longer one is
	-- built on the next `Update`, nearest the car first, and pays for itself by letting the
	-- road behind go if it must
	self.aheadConn = RoadAhead.Changed:Connect(function()
		self.behindCap = nil
		self.aheadCap = nil
	end)
	return self
end

-- THE CLOSING BARRIER (T-136): a wall across the road and its runoff at `s`, the piece
-- road's colour and see-through, drawn here because the server builds nothing.
-- `Drift/SplineWorld` is what makes it solid.
function SplineRoadView.SetClosing(self: View, s: number?)
	self.closingS = s
	if not s then
		if self.closing then
			self.closing:Destroy()
			self.closing = nil
		end
		return
	end
	local R = Config.Road
	local part = self.closing
	if not part then
		local p = Instance.new("Part")
		p.Name = "ClosingBarrier"
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Material = R.BarrierMaterial
		p.Color = R.Colours.Closing
		p.Transparency = R.BarrierTransparency
		p.Parent = self.folder
		self.closing = p
		part = p
	end
	local spline = self.spline
	local x, y, z = spline:surfaceXYZ(s, 0)
	local height = R.BarrierHeight + R.Thickness
	local wider = math.max(spline:runoffAt(s, -1), spline:runoffAt(s, 1)) + Config.Spline.Terrain.EdgeDepth
	local wide = 2 * math.max(spline:halfAt(s, -1), spline:halfAt(s, 1)) + 2 * wider -- (about the centre line, DR-15)
	-- tall enough to cover the banked road edge to edge
	local bankRise = wide * 0.5 * math.abs(math.tan(spline:bankAt(s)))
	local p = part :: BasePart
	p.Size = Vector3.new(wide, height + 2 * bankRise, 1)
	-- the slab `Drift/SplineWorld` makes solid: 1 stud deep, its front face at `s`
	p.CFrame = CFrame.new(x, y + (R.BarrierHeight - R.Thickness) * 0.5, z) * CFrame.Angles(0, spline:yawAt(s), 0) * CFrame.new(0, 0, 0.5)
end

local function removeChunk(chunk: Instance)
	if chunk:IsA("Model") then
		SplineMesh.destroy(chunk)
	else
		chunk:Destroy()
	end
end

-- Take chunk `i` down and forget it.
function SplineRoadView._drop(self: View, i: number)
	local chunk = self.chunks[i]
	if chunk then
		removeChunk(chunk)
	end
	self.chunks[i] = nil
	self.short[i] = nil
	self.tris[i] = nil
	self.fixed[i] = nil
	self.far[i] = nil
	self.keptWhole[i] = nil
	self.endWaiting[i] = nil
	self.removed += 1
end

-- (T-288) Studs the car has still to go before chunk `i`, behind it, leaves the window: the
-- player's "Road behind" (`RoadBehind.from`), or fewer chunks if the budget made the window
-- shorter (`behindCap`). math.huge for a chunk not behind the car.
function SplineRoadView._leavesIn(self: View, i: number): number
	if i >= self.here then
		return math.huge
	end
	local L = Config.Spline.Mesh.ChunkLength
	-- `RoadBehind.from(at)` passes chunk i once at - studs >= (i + 1) L
	local leave = (i + 1) * L + RoadBehind.studs()
	if self.behindCap then
		-- `here - behindCap` passes i once floor(at / L) >= i + 1 + behindCap
		leave = math.min(leave, (i + 1 + self.behindCap) * L)
	end
	return leave - self.at
end

-- (T-288) Whether a whole chunk that is now far behind the car is worth drawing again far: not
-- if it leaves the window within `LEAVES_WITHIN` of a chunk and holds none of the mesh memory
-- (opaque). One holding a fixed-size mesh (past the cap, or refused) is drawn far as before,
-- which frees most of what it holds.
function SplineRoadView._farAgain(self: View, i: number): boolean
	if redrawAll() or self.fixed[i] then
		return true
	end
	local L = Config.Spline.Mesh.ChunkLength
	if self:_leavesIn(i) > LEAVES_WITHIN * L then
		return true
	end
	if not self.keptWhole[i] then
		self.keptWhole[i] = true
		self.farKept += 1
	end
	return false
end

-- (T-288) Whether chunk `i` is worth drawing (again) with the road there is now: always if it can
-- be whole or is within `Near` of the car; a far one at the road's end only once the road has
-- grown `GROW_FAR_END` of a chunk past what it shows (`builtTo`, or its start if nothing is
-- drawn). So the drawn road ends at most that much short of the road's end.
function SplineRoadView._worthDrawing(self: View, i: number, builtTo: number?): boolean
	local L = Config.Spline.Mesh.ChunkLength
	local length = self.spline.length
	if redrawAll() or length >= (i + 1) * L - 1e-6 or not self:_isFar(i) then
		return true
	end
	if length - (builtTo or i * L) >= GROW_FAR_END * L then
		return true
	end
	if self.endWaiting[i] ~= length then
		self.endWaiting[i] = length
		self.endWaits += 1
	end
	return false
end

-- Whether chunk `i` is wholly past `Mesh.Near` of the car (T-263): drawn at the far detail,
-- and the only kind this road may let go of when the device is out of mesh memory (T-273).
function SplineRoadView._isFar(self: View, i: number): boolean
	local M = Config.Spline.Mesh
	local L, N, at = M.ChunkLength, M.Near, self.at
	return (i + 1) * L <= at - N.Behind or i * L >= at + N.Ahead
end

-- The chunk to let go when the device has no room for chunk `i` (T-273), and which side of
-- the car it is: a far one behind the car first (behind `i` too, if `i` is behind), the
-- furthest first; then a far one ahead past `i`, the furthest first. Never one near the car.
function SplineRoadView._victim(self: View, i: number): (number?, string?)
	local here = self.here
	local best: number? = nil
	for j in self.chunks do
		if j ~= i and j < here and (i >= here or j < i) and self:_isFar(j) and (not best or j < best) then
			best = j
		end
	end
	if best then
		return best, "behind"
	end
	for j in self.chunks do
		if j > i and j > here and self:_isFar(j) and (not best or j > best) then
			best = j
		end
	end
	if best then
		return best, "ahead"
	end
	return nil, nil
end

-- OUT OF MESH MEMORY (T-273): make room for chunk `i`. First the other mesh users give way
-- (`Drift/MeshBudget`); then one of this road's far chunks goes, and the window that side
-- stays that short. Returns whether anything was freed now, and whether something will be
-- over the next frames (the ground merging tiles), so waiting is worth it.
function SplineRoadView._makeRoom(self: View, i: number): (boolean, boolean)
	local B = Config.Spline.Mesh.Budget
	self.asked += 1
	local now, soon = MeshBudget.ask(B.AskTiles)
	if now > 0 then
		return true, soon > 0
	end
	if soon > 0 then
		return false, true
	end
	local victim, side = self:_victim(i)
	if not victim then
		return false, false
	end
	self:_drop(victim)
	self.squeezed += 1
	if side == "behind" then
		self.behindCap = math.max(0, self.here - victim - 1)
	else
		self.aheadCap = math.max(0, victim - self.here - 1)
	end
	warn(`[SplineRoadView] out of mesh budget: let far chunk {victim} ({side} the car) go to draw chunk {i}`)
	return true, false
end

function SplineRoadView._build(self: View, i: number, far: boolean?)
	local M = Config.Spline.Mesh
	local L = M.ChunkLength
	local s0 = i * L
	local s1 = math.min((i + 1) * L, self.spline.length)
	local t0 = os.clock()
	-- room asked for if the chunk's mesh does not fit (T-273, T-274)
	local opts: any = {
		forceFail = self.forceFallback,
		onShort = function(): boolean
			return (self:_makeRoom(i))
		end,
	}
	if far then
		-- FAR AWAY (T-263): fewer cross-sections and one strip across, so the long settings fit
		-- the mesh budget; rebuilt whole as the car comes within `Near`
		local F = M.Far
		opts.tolerance, opts.maxStep, opts.across = F.Tolerance, F.MaxStep, F.Across
		opts.leanTrees = F.LeanTrees -- (T-273)
	end
	local model, info = SplineMesh.build(self.spline, s0, s1, self.folder, opts)
	-- out of memory: make room (the others first, then this road's far chunks) and try again
	local waitForRoom = false
	local tries = 0
	while not model and not self.forceFallback and not self.dead and MeshBudget.isShort(info) do
		self.budgetFails += 1
		tries += 1
		local freed, soon = self:_makeRoom(i)
		if soon then
			waitForRoom = true
		end
		if not freed or tries > M.Budget.MaxTries then
			break
		end
		model, info = SplineMesh.build(self.spline, s0, s1, self.folder, opts)
	end
	local ms = (os.clock() - t0) * 1000
	self.lastMs = ms
	self.worstMs = math.max(self.worstMs, ms)
	self.built += 1
	if self.dead then
		if model then
			removeChunk(model)
		end
		return
	end
	if model then
		self.triangles += info.triangles
		self.tris[i] = info.triangles
		if info.opaque then
			self.fixed[i] = nil
		else
			self.fixed[i] = true -- (T-274) it holds its fixed-size mesh
		end
		self.lastSliceMs = info.sliceMs or 0
		self.worstSliceMs = math.max(self.worstSliceMs, self.lastSliceMs)
		self.lastSlices = info.slices or 1
		-- a chunk rebuilt to more road replaces the old one only now it is whole (T-193), so the
		-- road never has a hole while the new one is built over several frames
		self.far[i] = far == true
		self.endWaiting[i] = nil
		local old = self.chunks[i]
		self.chunks[i] = model
		if old and old ~= model then
			removeChunk(old)
		end
		-- built up to where the road ended at the time: rebuild it once more road arrives
		if s1 < (i + 1) * L - 1e-6 then
			self.short[i] = s1
		else
			self.short[i] = nil
		end
		return
	end
	self.lastError = info
	local short = MeshBudget.isShort(info) and not self.forceFallback
	-- nothing more is redrawn for a moment: what is drawn stays up meanwhile
	self.holdUntil = os.clock() + (if waitForRoom then M.Budget.WaitSeconds else M.Budget.HoldSeconds)
	local current = self.chunks[i]
	if current and not self.forceFallback then
		-- A CHUNK ALREADY DRAWN KEEPS WHAT IT HAS (T-273): far detail, or built to an older end
		-- of the road, it is still road. (It was replaced by parts before: plain grey chunks,
		-- and with every chunk behind let go too, "the road behind me was being deleted".)
		self.kept += 1
		local builtTo = current:GetAttribute("S1")
		if type(builtTo) == "number" and builtTo < (i + 1) * L - 1e-6 then
			self.short[i] = builtTo -- tried again after the hold
		end
		return
	end
	if short and self:_isFar(i) then
		-- far away, with nothing drawn: left for now, and tried again after the hold
		return
	end
	-- near the car with nothing drawn, or this device cannot make a mesh at all: draw the
	-- chunk as parts instead, so there is always road under the car
	self.fallbacks += 1
	self.tris[i] = nil
	self.fixed[i] = nil
	local folder = Instance.new("Folder")
	folder.Name = `Chunk_{math.floor(s0)}_parts`
	SplineParts.build(self.spline, s0, s1, folder, { step = M.FallbackStep, queryable = false, barriers = false })
	folder:SetAttribute("Fallback", true)
	folder:SetAttribute("S0", s0)
	folder:SetAttribute("S1", s1)
	folder.Parent = self.folder
	self.far[i] = far == true
	local old = self.chunks[i]
	self.chunks[i] = folder
	if old and old ~= folder then
		removeChunk(old)
	end
	if s1 < (i + 1) * L - 1e-6 then
		self.short[i] = s1
	else
		self.short[i] = nil
	end
end

-- Keep the chunks round `s` (the car's distance along the road) and no others.
function SplineRoadView.Update(self: View, s: number?)
	if self.dead then
		return
	end
	local M = Config.Spline.Mesh
	local L = M.ChunkLength
	local N = M.Near
	local at = s or 0
	self.at = at
	local last = math.max(0, math.ceil(self.spline.length / L) - 1)
	self.here = math.clamp(math.floor(at / L), 0, last)
	-- the chunks within `Near` of the car: never let go, whatever the budget said (T-273)
	local nearLo = math.clamp(math.floor((at - N.Behind) / L), 0, last)
	local nearHi = math.clamp(math.floor((at + N.Ahead) / L), 0, last)
	-- from the chunk the player's "Road behind" reaches back into (T-230), or fewer if this
	-- device ran out of room for them
	local lo = math.clamp(math.floor(RoadBehind.from(at) / L), 0, last)
	if self.behindCap then
		lo = math.min(math.max(lo, self.here - self.behindCap), nearLo)
	end
	-- to the chunk the player's "Road ahead" reaches into (T-263), or the road's end, or fewer
	-- if this device ran out of room for them (T-273)
	local hiSetting = math.clamp(math.floor((at + RoadAhead.studs()) / L), 0, last)
	local hi = hiSetting
	if self.aheadCap then
		hi = math.max(math.min(hi, self.here + self.aheadCap), math.min(nearHi, hiSetting))
	end
	for i in self.chunks do
		if i < lo or i > hi then
			self:_drop(i)
		end
	end
	-- the detail each chunk wants (T-263): whole within `Near` of the car, `Far` past it
	local function far(i: number): boolean
		return (i + 1) * L <= at - N.Behind or i * L >= at + N.Ahead
	end
	if self.building then
		return
	end
	-- OUT OF MESH MEMORY A MOMENT AGO (T-273): only a missing chunk near the car is drawn
	-- (as parts if it must be) until the hold is up; everything already drawn stays as it is
	local holding = os.clock() < self.holdUntil
	-- a chunk drawn to the old end of a road that has since grown: take it down to redraw
	-- (the old one stays up until the new one is whole, T-193)
	if not holding then
		for i, builtTo in self.short do
			if self.spline.length > builtTo + 1e-6 and self.chunks[i] and self:_worthDrawing(i, builtTo) then
				self.short[i] = nil
				self.rebuilt += 1
				self:_start(i, far(i))
				return
			end
		end
	end
	-- nearest the car first: the chunk it is in, then ahead, then behind. A chunk is wanted
	-- if it is missing, or drawn far and now near (it is rebuilt whole, the far one staying up
	-- until then), or drawn as parts for want of room (T-273)
	local function wanted(i: number): boolean
		local chunk = self.chunks[i]
		if not chunk then
			-- (T-288) the far chunk at the road's end waits for enough road to be worth it
			return (not holding or not far(i)) and self:_worthDrawing(i, nil)
		end
		if holding then
			return false
		end
		if not chunk:IsA("Model") then
			return not self.forceFallback
		end
		return self.far[i] == true and not far(i)
	end
	local here = math.clamp(math.floor(at / L), lo, hi)
	local want: number? = nil
	for i = here, hi do
		if wanted(i) then
			want = i
			break
		end
	end
	if not want then
		for i = here - 1, lo, -1 do
			if wanted(i) then
				want = i
				break
			end
		end
	end
	-- and last, a chunk drawn whole that is now far (the road behind, mostly): drawn again at
	-- the far detail, the furthest first, so the long settings stay within the budget; but not
	-- one about to leave the window that holds no mesh memory (T-288, `_farAgain`)
	if not want and not holding then
		local best = nil
		for i in self.chunks do
			if self.far[i] == false and far(i) and self.chunks[i]:IsA("Model") and self:_farAgain(i) then
				if not best or math.abs(i - self.here) > math.abs(best - self.here) then
					best = i
				end
			end
		end
		want = best
	end
	if want then
		if self.far[want] == false and far(want) and want < self.here then
			self.farRedrawn += 1
		end
		self:_start(want :: number, far(want :: number))
	end
end

-- Build chunk `i` in its own thread: it takes a few frames (T-193).
function SplineRoadView._start(self: View, i: number, far: boolean?)
	self.building = i
	task.spawn(function()
		local ok, err = pcall(self._build, self, i, far)
		if not ok then
			self.lastError = tostring(err)
			warn(`[SplineRoadView] chunk {i} failed: {err}`)
		end
		self.building = nil
	end)
end

function SplineRoadView.Destroy(self: View)
	self.dead = true
	if self.behindConn then
		self.behindConn:Disconnect()
		self.behindConn = nil
	end
	if self.aheadConn then
		self.aheadConn:Disconnect()
		self.aheadConn = nil
	end
	for i, chunk in self.chunks do
		removeChunk(chunk)
		self.chunks[i] = nil
	end
	self.closing = nil
	self.folder:Destroy()
end

function SplineRoadView.DebugState(self: View)
	local n, meshes, parts, first, lastChunk = 0, 0, 0, nil, nil
	local L = Config.Spline.Mesh.ChunkLength
	local held = 0
	for _, k in self.tris do
		held += k
	end
	for i, chunk in self.chunks do
		n += 1
		first = if first then math.min(first, i) else i
		lastChunk = if lastChunk then math.max(lastChunk, i) else i
		if chunk:IsA("Model") then
			meshes += 1
		else
			parts += #chunk:GetDescendants()
		end
	end
	return {
		chunks = n,
		meshChunks = meshes,
		fallbackParts = parts,
		built = self.built,
		removed = self.removed,
		fallbacks = self.fallbacks,
		building = self.building,
		lastMs = self.lastMs,
		worstMs = self.worstMs,
		lastSliceMs = self.lastSliceMs,
		worstSliceMs = self.worstSliceMs,
		lastSlices = self.lastSlices,
		trianglesBuilt = self.triangles,
		forceFallback = self.forceFallback,
		lastError = self.lastError,
		closingS = self.closingS,
		rebuilt = self.rebuilt,
		length = self.spline.length,
		-- the road behind (T-230)
		behind = RoadBehind.get(),
		behindName = RoadBehind.name(),
		behindStuds = RoadBehind.studs(),
		-- the road ahead (T-263)
		ahead = RoadAhead.get(),
		aheadName = RoadAhead.name(),
		aheadStuds = RoadAhead.studs(),
		behindCap = self.behindCap,
		aheadCap = self.aheadCap, -- (T-273)
		squeezed = self.squeezed,
		-- out of mesh memory (T-273): builds that were, times the others were asked to give
		-- way, redraws that kept the old mesh, seconds left of the hold, how the chunks' meshes
		-- were made (T-274), and who gave how much
		budgetFails = self.budgetFails,
		asked = self.asked,
		keptOld = self.kept,
		holding = math.max(0, self.holdUntil - os.clock()),
		buildState = SplineMesh.BuildState(),
		-- the chunks drawn now that hold a fixed-size mesh (could not be made opaque), and
		-- their triangles: what the road holds of the mesh memory between builds
		fixedChunks = (function()
			local k = 0
			for _ in self.fixed do
				k += 1
			end
			return k
		end)(),
		fixedTriangles = (function()
			local k = 0
			for i in self.fixed do
				k += self.tris[i] or 0
			end
			return k
		end)(),
		chunkTris = (function()
			local list = {}
			for _, k in self.tris do
				table.insert(list, k)
			end
			table.sort(list)
			return list
		end)(), -- each drawn chunk's triangles, fewest first
		meshBudget = MeshBudget.DebugState(),
		here = self.here,
		firstChunk = first,
		drawnFrom = if first then first * L else nil, -- where the drawn road starts
		lastChunk = lastChunk,
		-- where the drawn road ends (T-263): the last chunk's end, or where the road ended when it
		-- was drawn, if that was short of it (T-288: read off the chunk)
		drawnTo = if lastChunk
			then (function()
				local s1 = self.chunks[lastChunk]:GetAttribute("S1")
				return if type(s1) == "number" then s1 else math.min((lastChunk + 1) * L, self.spline.length)
			end)()
			else nil,
		at = self.at, -- the car's distance along the road at the last update
		-- fewer redraws (T-288): whole chunks left whole as they left behind, far ones drawn again
		-- far behind the car, and times the road's far end was put off for more road
		farKept = self.farKept,
		farRedrawn = self.farRedrawn,
		endWaits = self.endWaits,
		redrawAll = redrawAll(),
		trianglesHeld = held, -- in the chunks drawn now
		farChunks = (function()
			local k = 0
			for _, v in self.far do
				if v then
					k += 1
				end
			end
			return k
		end)(), -- drawn at the far detail (T-263)
	}
end

return SplineRoadView
