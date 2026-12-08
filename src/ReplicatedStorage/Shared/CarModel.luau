--!strict
-- CarModel: the car, built by code, shared so the server and client agree on it
-- (docs/game/features/drift-model.md "Art and sound").
--
-- There are six bodies and the simulation cannot tell them apart:
--
--   the four  `balanced`, `gripper`, `slider`, `bruiser`: OUR OWN art, assembled out of
--             boxes and wedges by code from a table each (`Shared/Cars/Bodies`, T-028).
--             One per archetype, and `CarBody = "auto"` draws whichever archetype is
--             active when a car is BUILT, so a car brings its own shape with it. Nothing
--             to download. See "when a switch lands", below, for what F4 does and does
--             not move.
--   `liftback` THE GAME'S OWN CAR, and the default (T-111): the 1980s liftback modelled
--             for this game (docs/game/features/car-model.md), 168 mesh pieces read out of
--             the place it was imported into and written down in `Shared/Cars/Liftback`.
--             A v2 RIG (CONTRACTS.md "The car rig"): its doors, hood, hatch, pop-up lights,
--             wheels on their hubs, needles and pedals are groups that `CarParts` moves,
--             assembled by `Shared/Cars/MeshRig`. Drawn for the `liftback` archetype, which
--             has the approved car's numbers to the bit.
--   `ae86`    the car the user added to the Main place, read out of it and written down in
--             `Shared/Cars/AE86`. 98 parts of shell and wheels, scaled onto the config.
--             NOT APPROVED TO PUBLISH (`assets/car-ae86/MANIFEST.md`) -- it is still here
--             because it is the shape the feel gate was passed on, and setting
--             `CarBody = "ae86"` still drives it on any archetype's numbers.
--   `block`   the original: a box and four cylinders. Still here because a place whose
--             meshes will not load still has to run, and because the tests need something
--             that cannot fail to build.
--
-- EITHER WAY the car's shape to the rest of the game is identical: a BasePart named `Body`
-- and four named `WheelFL`/`FR`/`RL`/`RR`, at exactly `wheelOffsets()`. The simulation's
-- ground rays, `Render`, the camera and the tests all go through those five parts and
-- never look at the shell. With a shell present the five are simply made invisible and a
-- `Shell` model of matching groups rides along, pivoted by `Render` to the same places.
--
-- HARD RULE (docs/game/DECISIONS.md, 2026-11-03): Roblox physics never moves this car.
-- Every part is anchored, and the model holds no BodyMover, VectorForce, AlignPosition,
-- AlignOrientation, constraint, joint or seat. DriftTests asserts it, because this is the
-- rule most easily broken later -- and the AE86 arrived as a fully scripted A-Chassis
-- vehicle, which is exactly how it gets broken.
--
-- MeshParts cannot be given a mesh after they exist (`MeshId` is not writable from a
-- script), so the shell is built once through `AssetService:CreateMeshPartAsync`, which
-- yields, and cloned per car. The server starts that the moment this module loads, long
-- before anyone can join, so `build()` almost never waits.

local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Bodies = require(ReplicatedStorage.Shared.Cars.Bodies)
local Cars = require(ReplicatedStorage.Shared.Cars)
local MeshRig = require(ReplicatedStorage.Shared.Cars.MeshRig)
local Config = require(ReplicatedStorage.Shared.Config)

local CarModel = {}

CarModel.WHEEL_NAMES = { "WheelFL", "WheelFR", "WheelRL", "WheelRR" }
CarModel.BODY_NAME = "Body"
CarModel.SHELL_NAME = "Shell"

-- The MESH bodies this game can build, and the module in `Shared/Cars` each reads. The
-- four PARTS bodies -- one per archetype, assembled out of boxes and wedges by code --
-- are in `Shared/Cars/Bodies` and need none of the machinery below: no asset, no
-- download, no yield (T-028).
-- A module whose data has `groups` and `pieces` is a rigged mesh car (`Cars/MeshRig`);
-- otherwise it is the old shape, a `Body` and four `Wheel*` groups (`Cars/AE86`).
CarModel.BODIES = { ae86 = "AE86", liftback = "Liftback", restyled = "Restyled" } -- restyled: T-287, the default

-- `CarBody = "auto"` means "whatever body the ACTIVE archetype owns", which is what ties
-- the shape to the car being driven. Any other value overrides it for every car, which is
-- how the AE86 is still driven on any archetype's numbers.
CarModel.AUTO = "auto"

-- Which one a car is built with. `Config.Drift.CarBody` decides it; this is the fallback
-- if that key is ever absent.
--
-- A BODY IS NOT A CAR. Which shape is drawn and which archetype is driven are separate
-- axes on purpose (`Shared/Cars`, docs/game/features/car-archetypes.md): any body may
-- wear any archetype's numbers, and `"auto"` is simply the setting that keeps the two
-- in step. The geometry a body is built around is still the ACTIVE car's, read through
-- `Config.Drift`, because that is where the ground rays go.
local DEFAULT_BODY = CarModel.AUTO
local bodyOverride: string? = nil

-- How long `build()` will wait for the shell before giving up and handing back a block,
-- and how long the meshes themselves get. Cold, every mesh is a download; measured, the
-- 82 of them take about 15 s one after another and about a second all at once, which is
-- why they are fetched together below.
local SHELL_TIMEOUT = 40
local MESH_TIMEOUT = 30

-- Where each wheel sits, relative to the car's origin. Front is -Z (the look vector).
function CarModel.wheelOffsets(): { [string]: Vector3 }
	local C = Config.Drift
	local halfBase = C.Wheelbase * 0.5
	local halfTrack = C.TrackWidth * 0.5
	local y = C.WheelDiameter * 0.5 - C.RideHeight
	return {
		WheelFL = Vector3.new(-halfTrack, y, -halfBase),
		WheelFR = Vector3.new(halfTrack, y, -halfBase),
		WheelRL = Vector3.new(-halfTrack, y, halfBase),
		WheelRR = Vector3.new(halfTrack, y, halfBase),
	}
end

function CarModel.isFrontWheel(name: string): boolean
	return name == "WheelFL" or name == "WheelFR"
end

-- Which body the next car gets. `"auto"` resolves to the active archetype's own body -- a
-- parts body or a mesh body of the same name -- and falls back to the block if that
-- archetype has no art yet, so an archetype with no body is a block car, not an error.
function CarModel.bodyName(): string
	local name = bodyOverride
	if not name then
		local configured = (Config.Drift :: any).CarBody
		name = if type(configured) == "string" then configured else DEFAULT_BODY
	end
	if name == CarModel.AUTO then
		local key = Cars.activeKey()
		return if Bodies.exists(key) or CarModel.BODIES[key] then key else "block"
	end
	return name :: string
end

-- Tests and the user's own switch: `setBody("block")` puts the box back, `setBody(nil)`
-- hands the choice back to the config.
function CarModel.setBody(name: string?)
	bodyOverride = name
end

local function newPart(name: string, size: Vector3, colour: Color3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = colour
	part.Material = Enum.Material.SmoothPlastic
	part.Anchored = true -- never physics
	part.CanCollide = false -- our own sweep handles walls
	part.CanQuery = false -- our own ground rays must not hit the car
	part.CanTouch = false
	part.CastShadow = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return part
end

-- ---------------------------------------------------------------------- the shell

-- The scales the shell is built at. The config is the truth and the model is not: the
-- AE86 is a real car's proportions and the config's body box is not, so the two cannot
-- both be honoured by one number (T-020, and the report).
--
-- `Wheelbase` sets the body's scale, because the wheel arches have to land on the wheels
-- the simulation actually rays from. `WheelDiameter` sets the wheels' own, so each one
-- touches the road exactly. The two come out within 1.5% of each other, so nothing looks
-- stretched -- but they are kept apart deliberately, so a config change moves the right
-- thing and the gap at each corner stays zero.
local function scales(measured): (number, number)
	local C = Config.Drift
	return C.Wheelbase / measured.wheelbase, C.WheelDiameter / measured.wheelDiameter
end

local function toCFrame(d, scale: number): CFrame
	local p = d.p
	local r = d.r
	if r then
		return CFrame.new(
			p[1] * scale,
			p[2] * scale,
			p[3] * scale,
			r[1],
			r[2],
			r[3],
			r[4],
			r[5],
			r[6],
			r[7],
			r[8],
			r[9]
		)
	end
	return CFrame.new(p[1] * scale, p[2] * scale, p[3] * scale)
end

-- A SurfaceAppearance's maps can only be written by a plugin ("lacking capability
-- Plugin"), so a running game cannot make one -- and this car has 33. What it CAN write is
-- a MeshPart's `TextureID`, and a colour map is exactly that: the albedo, in the mesh's own
-- UVs. So the colour map becomes the texture and the normal, metalness and roughness maps
-- are dropped. The car keeps its paint and its markings and loses its PBR shading, which on
-- a placeholder is nothing. (The alternative is shipping 33 SurfaceAppearance instances in
-- an .rbxmx for Lync to sync and cloning those; it is worth it only if the user wants the
-- extra depth -- see the report.)
-- Asset ids the car carries that Roblox will not serve us: "Asset is not approved for the
-- requester", once per part per join. They are left in `Shared/Cars/AE86` because that
-- file is the record of what the model actually had; they are skipped here because the
-- part looks the same without them and the console should not.
--   1539341292  the brake caliper's texture. The caliper keeps its colour
local DENIED = {
	["rbxassetid://1539341292"] = true,
}

local function colourMap(kids): string?
	if not kids then
		return nil
	end
	for _, k in kids do
		if k.k == "sa" and k.cm ~= "" then
			return k.cm
		end
	end
	return nil
end

local function addKids(part: BasePart, kids)
	if not kids then
		return
	end
	for _, k in kids do
		if k.k == "sa" then
			-- handled by `colourMap`, above: nothing to make here
		elseif (k.k == "tex" or k.k == "dec") and DENIED[k.t] then
			-- skipped, see DENIED
		elseif k.k == "tex" then
			local t = Instance.new("Texture")
			t.Texture = k.t
			t.Face = (Enum.NormalId :: any)[k.f]
			t.Transparency = k.tr
			t.Color3 = Color3.new(k.c[1], k.c[2], k.c[3])
			t.StudsPerTileU = k.su
			t.StudsPerTileV = k.sv
			t.OffsetStudsU = k.ou
			t.OffsetStudsV = k.ov
			t.Parent = part
		elseif k.k == "dec" then
			local dec = Instance.new("Decal")
			dec.Texture = k.t
			dec.Face = (Enum.NormalId :: any)[k.f]
			dec.Transparency = k.tr
			dec.Color3 = Color3.new(k.c[1], k.c[2], k.c[3])
			dec.Parent = part
		elseif k.k == "sm" then
			local sm = Instance.new("SpecialMesh")
			sm.MeshType = (Enum.MeshType :: any)[k.mt]
			sm.MeshId = k.id
			sm.TextureId = k.tid
			sm.Scale = Vector3.new(k.sc[1], k.sc[2], k.sc[3])
			sm.Offset = Vector3.new(k.off[1], k.off[2], k.off[3])
			sm.VertexColor = Vector3.new(k.vc[1], k.vc[2], k.vc[3])
			sm.Parent = part
		elseif k.k == "mesh" then
			local mesh = Instance.new(k.cls) :: any
			mesh.Scale = Vector3.new(k.sc[1], k.sc[2], k.sc[3])
			mesh.Offset = Vector3.new(k.off[1], k.off[2], k.off[3])
			mesh.Parent = part
		end
	end
end

-- Every distinct mesh the body needs, fetched all at once. A MeshPart cannot be given a
-- mesh after it exists, so each id is turned into one prototype part here and cloned
-- wherever the body uses it. Serially this is the slowest thing in the build by far; in
-- parallel it is about a second, cold.
local function fetchMeshes(data): { [string]: MeshPart }
	local wanted: { [string]: boolean } = {}
	local function collect(list)
		for _, d in list do
			if d.c == "MeshPart" then
				wanted[d.mesh] = true
			end
		end
	end
	collect(data.shell)
	for _, name in CarModel.WHEEL_NAMES do
		collect(data.wheels[string.sub(name, 6)])
	end

	local made: { [string]: MeshPart } = {}
	local pending = 0
	for id in wanted do
		pending += 1
		task.spawn(function()
			local ok, res = pcall(function()
				return AssetService:CreateMeshPartAsync(id, {
					CollisionFidelity = Enum.CollisionFidelity.Box,
					RenderFidelity = Enum.RenderFidelity.Automatic,
				})
			end)
			if ok then
				made[id] = res
			end
			pending -= 1
		end)
	end
	local deadline = os.clock() + MESH_TIMEOUT
	while pending > 0 and os.clock() < deadline do
		task.wait()
	end
	return made
end

-- One shell part. `at` is the frame the part's recorded place is relative to, already in
-- the group's own coordinates. Returns nil only when a mesh will not load.
local function shellPart(d, scale: number, at: CFrame, meshes: { [string]: MeshPart }): BasePart?
	local part: BasePart
	if d.c == "MeshPart" then
		local prototype = meshes[d.mesh]
		if not prototype then
			return nil
		end
		local mp = prototype:Clone()
		local texture = d.tex or colourMap(d.kids)
		if texture and not DENIED[texture] then
			mp.TextureID = texture
		end
		mp.DoubleSided = d.ds == true
		part = mp
	else
		local p = Instance.new("Part")
		if d.shape then
			p.Shape = (Enum.PartType :: any)[d.shape]
		end
		part = p
	end

	part.Name = d.n
	part.Size = Vector3.new(d.s[1], d.s[2], d.s[3]) * scale
	local offset = at * toCFrame(d, scale)
	part.CFrame = offset
	-- Where this part sits in its group, written down rather than inferred. `Render` reads
	-- it once and then writes every shell part an ABSOLUTE CFrame each frame, the same way
	-- it already writes the five simulation parts.
	--
	-- Moving the group with `Model:PivotTo` instead looks right and is wrong: a shell part
	-- belongs to the server, the server re-asserts its CFrame, and a pivot is a DELTA, so
	-- each re-assertion is applied again and the shell walks away from the car. Measured,
	-- it was 2 500 studs out inside a minute. An absolute write cannot drift.
	part:SetAttribute("L", offset)
	part.Color = Color3.new(d.col[1], d.col[2], d.col[3])
	part.Material = (Enum.Material :: any)[d.m]
	part.Transparency = d.tr or 0
	part.Reflectance = d.rf or 0
	part.CastShadow = d.sh ~= false

	-- The five rules that keep a 98-part car out of Roblox's hands entirely.
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false -- the ground rays must not hit the car
	part.CanTouch = false
	part.Locked = true

	addKids(part, d.kids)
	return part
end

-- A group of shell parts, built about its own origin. Its pivot is set there too, which
-- `Render` does not use (it writes each part absolutely) but `car:PivotTo()` and Studio
-- both do, so the group moves sensibly with the car it is parented into.
local function shellGroup(
	name: string,
	parts,
	scale: number,
	at: CFrame,
	meshes: { [string]: MeshPart }
): (Model, number, number)
	local group = Instance.new("Model")
	group.Name = name
	local built, failed = 0, 0
	for _, d in parts do
		local part = shellPart(d, scale, at, meshes)
		if part then
			part.Parent = group
			built += 1
		else
			failed += 1
		end
	end
	group.WorldPivot = CFrame.identity
	-- How many parts to expect. A Model replicates before its contents, so a client has to
	-- know when it has all of them (Drift/Render, `resolve`).
	group:SetAttribute("N", built)
	return group, built, failed
end

-- One template per mesh body, built once and cloned per car: a test that asks for another
-- body does not throw away the one every car is wearing.
type Template = { state: string, model: Model? } -- state: building | ready | failed
local templates: { [string]: Template } = {}

-- Build the shell once. Yields: every mesh goes through `CreateMeshPartAsync`. Returns
-- nil, having said why, when there is no shell to be had.
local function buildShell(name: string): Model?
	local moduleName = CarModel.BODIES[name]
	local cars = ReplicatedStorage.Shared:FindFirstChild("Cars")
	local module = if moduleName and cars then cars:FindFirstChild(moduleName) else nil
	if not module or not module:IsA("ModuleScript") then
		warn(`[CarModel] no body '{name}' in Shared/Cars; the car is a block`)
		return nil
	end

	local okRequire, data = pcall(require, module)
	if not okRequire then
		warn(`[CarModel] body '{name}' would not load: {data}; the car is a block`)
		return nil
	end

	-- A rigged mesh car: its groups and its pieces, assembled through `Cars/Rig` (T-111).
	if data.groups and data.pieces then
		local shell, built, failed = MeshRig.build(data)
		if failed > 0 then
			warn(`[CarModel] body '{name}': {failed} of {built + failed} meshes would not load`)
		end
		return shell
	end

	local meshes = fetchMeshes(data)
	local bodyScale, wheelScale = scales(data.measured)
	local shell = Instance.new("Model")
	shell.Name = CarModel.SHELL_NAME

	-- The shell's own origin is the centre of the four hubs, on the hub plane; the car's
	-- is `RideHeight` above the road. This is the one offset between them, and it is the
	-- same number the wheels are drawn at.
	local hubPlane = CFrame.new(0, Config.Drift.WheelDiameter * 0.5 - Config.Drift.RideHeight, 0)

	local built, failed = 0, 0
	local body, b, f = shellGroup(CarModel.BODY_NAME, data.shell, bodyScale, hubPlane, meshes)
	body.Parent = shell
	built += b
	failed += f
	task.wait()

	for _, wheelName in CarModel.WHEEL_NAMES do
		local key = string.sub(wheelName, 6) -- WheelFL -> FL
		local group, wb, wf = shellGroup(wheelName, data.wheels[key], wheelScale, CFrame.identity, meshes)
		group.Parent = shell
		built += wb
		failed += wf
		task.wait()
	end

	for _, prototype in meshes do
		prototype:Destroy()
	end
	shell.WorldPivot = CFrame.identity

	if failed > 0 then
		-- A third party's uploads: one of them being taken down is a real way for this to
		-- break (docs/old/workflow/PLATFORM-RISKS.md, "Copyright and trademarks").
		warn(`[CarModel] body '{name}': {failed} of {built + failed} meshes would not load`)
	end
	if built == 0 then
		shell:Destroy()
		return nil
	end
	return shell
end

-- Anything that goes wrong in there has to end the wait, not outlive it: a thread that
-- dies half way leaves `build()` waiting the whole timeout for a shell that is never
-- coming, and every car after it too.
local function buildTemplate(name: string)
	local entry: Template = { state = "building", model = nil }
	templates[name] = entry
	local ok, res = pcall(buildShell, name)
	if not ok then
		warn(`[CarModel] body '{name}' would not build: {res}; the car is a block`)
	end
	if ok and res then
		entry.model = res
		entry.state = "ready"
	else
		entry.state = "failed"
	end
end

-- Start the build without waiting for it. The server calls this as soon as this module
-- loads, so the template is there before the first player is.
function CarModel.preload()
	local name = CarModel.bodyName()
	-- A parts body has nothing to fetch and nothing to wait for: it is built fresh every
	-- time, in microseconds.
	if name ~= "block" and not Bodies.exists(name) and not templates[name] then
		task.spawn(buildTemplate, name)
	end
end

-- A shell for one car, or nil for a block car. Waits for the template only if the preload
-- has not finished.
function CarModel.shell(): Model?
	local name = CarModel.bodyName()
	if name == "block" then
		return nil
	end
	-- A PARTS BODY IS NOT CACHED, on purpose. It is twenty-odd `Instance.new` calls, which
	-- is microseconds, and it is built against the ACTIVE car's geometry -- so a cache
	-- would be a body drawn for the last archetype the first time two archetypes have
	-- different wheelbases. The mesh bodies below keep a template each because those cost
	-- 82 and 168 downloads.
	if Bodies.exists(name) then
		return Bodies.build(name)
	end
	if not templates[name] then
		task.spawn(buildTemplate, name)
	end
	local entry = templates[name]
	local deadline = os.clock() + SHELL_TIMEOUT
	while entry.state == "building" and os.clock() < deadline do
		task.wait()
	end
	if entry.state ~= "ready" or not entry.model then
		if entry.state == "building" then
			warn(`[CarModel] body '{name}' took longer than {SHELL_TIMEOUT}s; this car is a block`)
		end
		return nil
	end
	return (entry.model :: Model):Clone()
end

-- ---------------------------------------------------------------------- the car

-- A fresh car model at the origin. The caller parents it and pivots it into place.
function CarModel.build(): Model
	local C = Config.Drift

	local model = Instance.new("Model")
	model.Name = "Car"

	local body = newPart("Body", Vector3.new(C.BodyWidth, C.BodyHeight, C.BodyLength), Color3.fromRGB(196, 62, 54))
	body.Parent = model
	model.PrimaryPart = body

	-- A Roblox cylinder's axis runs along its local X, which is the car's right, so a wheel
	-- needs no extra rotation to sit the right way round.
	local wheelSize = Vector3.new(C.WheelWidth, C.WheelDiameter, C.WheelDiameter)
	for name, offset in CarModel.wheelOffsets() do
		local wheel = newPart(name, wheelSize, Color3.fromRGB(28, 28, 32))
		wheel.Shape = Enum.PartType.Cylinder
		wheel.CFrame = CFrame.new(offset)
		wheel.Parent = model
	end

	CarModel.dress(model, CarModel.shell())
	model:PivotTo(CFrame.identity)
	return model
end

-- Put a shell on a car, or take one off (`shell = nil` is a block car). Separate from
-- `build` because the client re-dresses its own car when the driver switches archetype,
-- below.
function CarModel.dress(model: Model, shell: Model?)
	local old = model:FindFirstChild(CarModel.SHELL_NAME)
	if old then
		old:Destroy()
	end
	-- Which body this car is wearing, so the watcher below can tell that it is no longer
	-- the one the active car asks for without rebuilding anything to find out.
	model:SetAttribute("Body", CarModel.bodyName())
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") then
			-- The five simulation parts stay, exactly where they were: everything else in
			-- the game still finds the car through them. With a shell on they simply stop
			-- being what you see.
			part.Transparency = if shell then 1 else 0
			part.CastShadow = shell == nil
		end
	end
	if shell then
		shell.Parent = model
	end
	-- An attribute arrives with the Model itself, ahead of its hundred parts, so a client
	-- that catches the car mid-replication knows to wait for a shell rather than deciding
	-- there is not one (Drift/Render, `resolve`).
	model:SetAttribute(CarModel.SHELL_NAME, shell ~= nil or nil)
end

-- WHEN A SWITCH LANDS, AND WHY IT HAD TO BE THE SERVER THAT LANDED IT.
--
-- `bodyName()` answers for the active archetype the instant F4 switches it, so every car
-- BUILT after that is the right shape -- and since T-033 the SERVER re-dresses a car that
-- is already spawned (`CarService:SetCar`), so a switch changes the shape at once and
-- every other client sees it. What follows is why a CLIENT could never have done it.
--
-- Closing that gap from the client does not work, and this is the measurement rather than
-- an opinion (T-028, in `DR-Lane1`): the car belongs to the server, and a client that
-- destroys its `Shell` gets it back, whole, inside half a second -- 5 parts, then 34
-- again at +0.5 s, +1.0 s, +1.5 s and +2.0 s. The client's own `Body` attribute goes back
-- with it. A client re-dress is therefore a flicker, not a feature.
--
-- THE HONEST FIX IS IN (T-033). The server is told which car each player is in, over
-- `CarSwitch`, and it re-dresses the car itself through `CarService:SetCar` -- so the
-- shape now follows a switch on a car that is already spawned, and every other client
-- sees it, because the `Body` attribute and the new `Shell` replicate like anything else
-- the server does. The measurement above is why it had to be the server: a client
-- re-dress is a flicker, not a feature.

-- ---------------------------------------------------------------------- the rules

-- Everything in a car model that would hand it back to Roblox physics. Empty is the rule.
function CarModel.physicsOffenders(model: Instance): { string }
	local offenders = {}
	for _, d in model:GetDescendants() do
		if
			d:IsA("BodyMover")
			or d:IsA("Constraint")
			or d:IsA("JointInstance")
			or d:IsA("Motor")
			or d:IsA("WeldConstraint")
			or d:IsA("NoCollisionConstraint")
		then
			table.insert(offenders, `{d:GetFullName()} is a {d.ClassName}`)
		elseif d:IsA("Seat") or d:IsA("VehicleSeat") then
			-- A seat drives itself and carries a player: both are physics by another name,
			-- and the AE86 arrived with one.
			table.insert(offenders, `{d:GetFullName()} is a {d.ClassName}`)
		elseif d:IsA("BasePart") and not d.Anchored then
			table.insert(offenders, `{d:GetFullName()} is not anchored`)
		end
	end
	return offenders
end

-- Everything that is not physics but has no business in a car either: the scripts, sounds,
-- lights and emitters the user asked to be rid of ("ditch all the scripts attached to
-- it"). Kept apart from `physicsOffenders` because breaking this one is untidy, not fatal.
function CarModel.strayOffenders(model: Instance): { string }
	local offenders = {}
	for _, d in model:GetDescendants() do
		if
			d:IsA("LuaSourceContainer")
			or d:IsA("Sound")
			or d:IsA("ParticleEmitter")
			or d:IsA("Light")
			or d:IsA("Smoke")
			or d:IsA("Fire")
			or d:IsA("Trail")
			or d:IsA("Beam")
			or d:IsA("ClickDetector")
			or d:IsA("ProximityPrompt")
			or d:IsA("LayerCollector")
			or d:IsA("RemoteEvent")
			or d:IsA("RemoteFunction")
			or d:IsA("BindableEvent")
			or d:IsA("BindableFunction")
			or d:IsA("Attachment")
		then
			table.insert(offenders, `{d:GetFullName()} is a {d.ClassName}`)
		end
	end
	return offenders
end

-- The server owns every car, so it is the one that pays for the shell, once, at boot.
if RunService:IsServer() then
	CarModel.preload()
end

return CarModel
