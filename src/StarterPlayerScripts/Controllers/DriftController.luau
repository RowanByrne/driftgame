--!nonstrict
-- DriftController: the drift model's lifecycle on the client that drives the car.
--
-- The model itself is Drift/Model; the fixed step is Drift/Sim; the Workspace queries are
-- Drift/World; drawing is Drift/Render. This module is only the wiring: take the car the
-- server spawned, read the input once a frame, spend the frame in whole simulation steps,
-- put the car where the model says, and tell the server at 20 Hz.
--
-- One thing this module does not do is decide where the car goes. A car that has fallen
-- off the world asks the server for a respawn and waits for the position it sends back
-- (`CarRespawn`); moving itself would be indistinguishable from a cheat, and the server
-- rejects it as one (ServerScriptService/Services/CarService).
--
-- Roblox physics never touches the car (docs/game/DECISIONS.md, 2026-11-03). Every part is
-- anchored and its CFrame is written from the simulation; there is no BodyMover, no force
-- and no constraint anywhere in the car.
--
-- Which is why the one thing this module must never stop doing is WRITING. The car is
-- drawn only by `Render.apply`; the moment it has nothing to write through, the car stops
-- dead while everything else -- the simulation, the camera, the packets -- carries on
-- without it, and the player is left looking at empty world (`_ensureRig`, T-016).
--
-- THE DRIVER IS DRAWN HERE TOO (T-096, features/car-v2.md). The avatar in the seat is held
-- by nothing -- no Seat, no weld -- so its anchored root is written straight after the car,
-- from the body that was just drawn (`Drift/Driver`), and can never lag it. While the
-- player is out of the car the simulation is HELD: nothing steps, nothing is sent, and the
-- car is drawn where the server parked it, which is what lets its door swing for everyone
-- to see. `CarEntryController` decides when; this module only holds, parks and drives.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)

local DriftFolder = script.Parent.Parent:WaitForChild("Drift")
local DebugHud = require(DriftFolder.DebugHud)
local Driver = require(DriftFolder.Driver)
local DriftModel = require(DriftFolder.Model)
local EngineSound = require(DriftFolder.EngineSound)
local RemoteCars = require(DriftFolder.RemoteCars)
local Render = require(DriftFolder.Render)
local Sim = require(DriftFolder.Sim)
local Scrape = require(DriftFolder.Scrape)
local ScoreEvents = require(DriftFolder.ScoreEvents)
local SkidSound = require(DriftFolder.SkidSound)
local SuspensionSound = require(DriftFolder.SuspensionSound)
local Trajectory = require(DriftFolder.Trajectory)
local Suspension = require(DriftFolder.Suspension)
local Wheels = require(DriftFolder.Wheels)
local World = require(DriftFolder.World)
local SplineWorld = require(DriftFolder.SplineWorld)
local SplineRoadView = require(DriftFolder.SplineRoadView)
local GroundMeshView = require(DriftFolder.GroundMeshView)
local VistaView = require(DriftFolder.VistaView)

local CarInputController = require(script.Parent.CarInputController)
local SkyController = require(script.Parent.SkyController)

local DriftController = {}

DriftController.Priority = 10 -- after CarInputController (20), before the camera (5)

local STEP_NAME = "DriftSim"

-- Is this rig still holding parts that are in the world?
--
-- A rig is a handful of direct references to the car's parts, taken once. Two things make
-- one useless, and both leave `Render.apply` silently writing nothing -- which looks
-- exactly like a car that has stopped following the simulation (T-016):
--
--   * it was built from a model whose parts had not replicated yet, so it caught nothing;
--   * its parts have since left the car (a part replaced, a model streamed out).
--
-- `IsDescendantOf` rather than `.Parent ==` on purpose: a car model is free to put its
-- parts inside a folder or a sub-model (Shared/CarModel), and a rig built from one is
-- still a rig this controller can write through.
--
-- THE SHELL IS CHECKED TOO, a group at a time by its first part, exactly as
-- `Drift/RemoteCars` has always checked another player's car. Since T-033 the SERVER
-- re-dresses a car when its driver switches archetype, which destroys the old `Shell` and
-- replicates a new one: without this the rig goes on writing to parts that no longer
-- exist and the new body is never placed at all. Measured in DR-Lane1 before the check
-- was here: the new shell's parts sat 282.68 studs from the car, where the server's own
-- copy of it is.
local function shellStands(shell, car: Model): boolean
	if not shell then
		return true -- no shell group is not a missing one: a block car has none
	end
	local first = shell.parts[1]
	return first ~= nil and first.part:IsDescendantOf(car)
end

local function rigIsLive(rig, car: Model?): boolean
	if not rig or not car or rig.car ~= car then
		return false
	end
	if not rig.body or not rig.body:IsDescendantOf(car) then
		return false
	end
	local wheels = rig.wheels
	if not wheels or #wheels == 0 then
		return false
	end
	for _, wheel in wheels do
		if not wheel.part or not wheel.part:IsDescendantOf(car) then
			return false
		end
		if not shellStands(wheel.shell, car) then
			return false
		end
	end
	if not shellStands(rig.bodyShell, car) then
		return false
	end
	return true
end

local function rigParts(rig): number
	if not rig then
		return 0
	end
	return (if rig.body then 1 else 0) + #(rig.wheels or {})
end

function DriftController:Init()
	self.runner = nil
	self.rig = nil
	self.car = nil
	self.spawnCFrame = CFrame.new(0, Config.Drift.RideHeight, 0)
	self.frameSeconds = 0
	self.sendClock = 0
	self.respawns = 0
	self.respawnsAsked = 0
	-- put back for being too far off the road (T-258), and when that was last checked
	self.putBacks = 0
	self.putBackClock = 0
	self.rigAttempts = 0 -- how many times the rig has been taken for the car we hold
	self.rigFirstParts = -1 -- parts the first attempt found: 0 is the race in "the rig"
	self.rigLiveAfter = -1 -- seconds from the first attempt until it caught the parts
	self.rigAskedAt = 0
	self.rigWarned = false
	self.awaitingRespawn = false
	self.askedAt = 0
	-- Held: the player is getting out, out, or getting back in. Nothing steps and nothing
	-- is sent; the car is drawn where it stands (T-096).
	self.held = false
	-- While held, where the car is drawn, if something other than "where it stopped" says:
	-- the garage's turntable turning it (T-103). A function, asked once a frame.
	self.heldPose = nil
	-- While held after Get out: the car settled on its four wheels where it stopped (T-191).
	self.parkState = nil
	self.worldRebuilds = 0
	-- The tyre marks and the smoke (T-062, features/car-fx.md). The object is free until a
	-- rig exists: it holds no instance and does no work without one, and its sixteen are
	-- built once, when the rig is caught, and never again. The car's SOUNDS sit beside it
	-- (T-064) and take the same two calls, `Attach` on the rig and `Update` on the frame.
	self.wheels = Wheels.new()
	-- The engine note and the tyre squeal (T-064, features/car-fx.md). Free until a rig
	-- exists, exactly as the wheels are: no `Sound` is made until the car's parts have
	-- arrived, and then one each, once. BOTH ARE THE CLIENT'S AND THE LOCAL CAR'S -- no
	-- remote, no packet field, no server instance, and another player's car is silent
	-- this round. In an agent's playtest they are muted at the instance and go on
	-- computing, so a silent test still measures the whole state machine
	-- (ReplicatedFirst/QuietPlay, docs/old/workflow/TESTING.md).
	self.engineSound = EngineSound.new()
	self.skidSound = SkidSound.new()
	-- The suspension's clunks and the landing (T-223): stepped with the simulation, below.
	self.suspensionSound = SuspensionSound.new()
	-- Sparks and the scrape off the floor resting on something (T-097): looks only, read
	-- off the model's floor contacts. Its spark parts sit in the camera, not in the car.
	self.scrape = Scrape.new()
	require(DriftFolder.PebbleSound).start(self) -- T-292: stones off the road; sets self.pebbleSound and drives itself
	self._carSpawn = Net.event("CarSpawn")
	self._carRespawn = Net.event("CarRespawn")
	self._carState = Net.unreliable("CarState")
	self._carStateOther = Net.unreliable("CarStateOther")
	-- Whoever wants every simulation step, as it happens (`OnStep`): the score (T-119).
	-- Plain functions called in order, not a Signal -- a Signal spawns a thread per handler,
	-- and this fires 120 times a second.
	self.stepListeners = {}
	-- The score events (T-295, features/score-events.md): the engine and its detectors, one
	-- per event in `Drift/Events`, each stepped with the simulation BEFORE the score's own
	-- step, so a held event's bar fill lands on the step it was held. Each later event adds
	-- its detector to `scoreDetectors` in `Start`, one line.
	self.scoreDetectors = {}
	self.scoreDetectorErrors = {}
	self._onStep = function(state)
		local step = Config.Drift.FixedStep
		self.suspensionSound:Step(step, state)
		self:_stepScoreEvents(step, state)
		for _, fn in self.stepListeners do
			fn(step, state)
		end
	end
	-- One line for the debug readout from somebody else: the score's (T-119). A function,
	-- asked only while the readout is drawn.
	self.readoutScore = nil
end

function DriftController:Start()
	local carsFolder = workspace:WaitForChild("Cars", 30)
	if not carsFolder then
		warn("[DriftController] Workspace.Cars never appeared; is CarService running?")
		carsFolder = Instance.new("Folder")
		carsFolder.Name = "Cars"
		carsFolder.Parent = workspace
	end
	self.carsFolder = carsFolder
	self.remoteCars = RemoteCars.new(carsFolder, nil)

	-- The projected line (T-032). A dev tool: the object is free -- it creates no instance
	-- and does no work until it is switched on -- so it is always here, and
	-- `Config.Drift.TrajectoryLine` only decides whether it starts on. F6 toggles it.
	self.trajectory = Trajectory.new()
	self:_rebuildWorld()
	self:_watchCharacters()
	self.trajectory:BindToggle()
	self.trajectory:SetEnabled(Config.Drift.TrajectoryLine)

	self:_startScoreEvents()

	if Config.Drift.DebugReadout then
		self.hud = DebugHud.new()
		CarInputController.DebugToggled:Connect(function()
			self.hud:Toggle()
		end)
	end

	self._carSpawn.OnClientEvent:Connect(function(car, spawnCFrame)
		self:_attach(car, spawnCFrame)
	end)

	self._carRespawn.OnClientEvent:Connect(function(cf)
		self:_placeAt(cf)
	end)

	self._carStateOther.OnClientEvent:Connect(function(userId, cf, velocity, drifting, lift)
		if type(userId) == "number" and typeof(cf) == "CFrame" then
			self.remoteCars:OnState(userId, cf, velocity, drifting, lift)
		end
	end)

	-- CarSpawn can fire before this controller is listening, and the car model can
	-- replicate after it. Either way the car is picked up: the folder is the backstop.
	-- Bail only on the car we are ALREADY driving, never on "we hold some car". The server
	-- may replace a player's car -- a run ending and handing out a fresh one is the case
	-- that is coming -- and the old test, `if self.car then return`, ignored the new model
	-- for ever (T-016). `_attach` already re-rigs when the model differs; it was never
	-- reached.
	--
	-- This fires on a model that usually has NO CHILDREN YET -- the parts are still on the
	-- wire -- and that is fine here and handled in `_ensureRig`. Nothing in this function
	-- may assume the car has parts.
	local function claim(child: Instance)
		if child == self.car then
			return
		end
		if child:IsA("Model") and child:GetAttribute("UserId") == Players.LocalPlayer.UserId then
			self:_attach(child, child:GetPivot())
		end
	end
	carsFolder.ChildAdded:Connect(claim)
	for _, child in carsFolder:GetChildren() do
		claim(child)
	end

	RunService:BindToRenderStep(STEP_NAME, Enum.RenderPriority.Input.Value + 1, function(dt)
		self:_frame(dt)
	end)
end

-- WHAT THE CAR'S RAYS MUST NEVER SEE: the cars, and since T-096 every avatar. The sweep
-- and the overlap hit anything solid that is not in this list, and a seated driver sits
-- INSIDE the car's box -- left in, the car is pushed out of its own driver on the first
-- step. A player walking about is not a wall either: running people over is out of scope
-- (features/car-v2.md "Left out"), and nothing in a car is physics to bump them with.
--
-- `World.live` copies the list into its filters once, so a character arriving or leaving
-- means a new world. Coalesced: one rebuild per frame's worth of changes.
function DriftController:_worldIgnore(): { Instance }
	local list: { Instance } = { self.carsFolder }
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(list, player.Character)
		end
	end
	for _, stand in Driver.debugCharacters do
		table.insert(list, stand)
	end
	return list
end

function DriftController:_rebuildWorld()
	self.worldDirty = false
	local old = self.world
	local live = World.live(self:_worldIgnore())
	-- ON THE SPLINE ROAD the curve's maths answers first and the live world everywhere else
	-- (features/spline-road.md, T-134). Off it, exactly the world it always was.
	if self.spline then
		local sw = SplineWorld.new(self.spline, live)
		sw.setClosing(self.splineClosing)
		self.world = sw
	else
		self.world = live
	end
	self.worldRebuilds += 1
	if self.trajectory then
		self.trajectory:SetWorld(self.world)
	end
	if old and old.destroy then
		old.destroy()
	end
end

-- Drive on a spline road (a `Road/Spline`), or nil to go back to the parts world. The road
-- is the client's own copy, replayed from the server's sections.
-- The road is drawn here too, as meshes round the car (`Drift/SplineRoadView`, T-135): the
-- server makes no road parts.
function DriftController:UseSpline(spline: any?)
	if self.splineView then
		self.splineView:Destroy()
		self.splineView = nil
	end
	if self.groundView then
		self.groundView:Destroy()
		self.groundView = nil
	end
	if self.vista then
		self.vista:Destroy()
		self.vista = nil
	end
	self.spline = spline
	self.splineAlong = nil -- where the car last was along this road (T-275)
	self.splineClosing = nil
	if spline then
		self.splineView = SplineRoadView.new(spline)
		-- the ground (T-218): the mountain the road is cut into, drawn as its own meshes
		if spline.mountain then
			self.groundView = GroundMeshView.new(spline)
		end
		-- the painted ridges and the cloud sea round the run, at the height of the road's
		-- start, tinted by the sky's look (T-266)
		if Config.Vista.Enabled then
			self.vista = VistaView.new(spline.origin.y, function()
				return SkyController:Look()
			end)
		end
	end
	self:_rebuildWorld()
end

-- The closing barrier across the spline road behind the run's window, or nil for none
-- (T-136). The road has no other barrier (T-140).
function DriftController:SetSplineClosing(s: number?)
	self.splineClosing = s
	local w: any = self.world
	if w and w.setClosing then
		w.setClosing(s)
	end
	if self.splineView then
		self.splineView:SetClosing(s)
	end
end

-- The painted vista round the run (T-266): each layer's trail, the cloud sea, the cost.
function DriftController:DebugVista(resetCost: boolean?)
	local v = self.vista
	if not v then
		return { on = false }
	end
	if resetCost then
		v:DebugResetCost()
	end
	local out = v:DebugState()
	out.on = true
	return out
end

-- The drawn ground (T-218, `Drift/GroundMeshView`), when a road is up.
function DriftController:DebugGroundView(paused: boolean?)
	local view = self.groundView
	if not view then
		return { on = false }
	end
	if paused ~= nil then
		view.paused = paused -- Studio checks: stop building, to time the rest
	end
	local out = view:DebugState()
	out.on = true
	return out
end

-- How well the ground's mesh follows the cut walls and drops beside the road (T-231,
-- `GroundMeshView.DebugWalls`).
function DriftController:DebugGroundWalls(ahead: number?, step: number?, behind: number?)
	local view: any = self.groundView
	if not view or not view.DebugWalls then
		return { on = false }
	end
	return view:DebugWalls(ahead, step, behind)
end

-- Any of the drawn ground's own `Debug...` checks, by name (T-251: `DebugRunoffGap`,
-- `DebugDriveGap`).
function DriftController:DebugGround(name: string, ...)
	local view: any = self.groundView
	if not view or type(name) ~= "string" or name:sub(1, 5) ~= "Debug" or type(view[name]) ~= "function" then
		return { on = false }
	end
	return view[name](view, ...)
end

-- The drawn road's chunks, and a way to draw them as a device with no meshes would.
function DriftController:DebugSplineView(forceFallback: boolean?)
	local view = self.splineView
	if not view then
		return { on = false }
	end
	if forceFallback ~= nil then
		view.forceFallback = forceFallback
	end
	return view:DebugState()
end

function DriftController:_worldChanged()
	if self.worldDirty then
		return
	end
	self.worldDirty = true
	task.defer(function()
		if self.worldDirty then
			self:_rebuildWorld()
		end
	end)
end

function DriftController:_watchCharacters()
	local function watch(player: Player)
		player.CharacterAdded:Connect(function()
			self:_worldChanged()
		end)
		player.CharacterRemoving:Connect(function()
			self:_worldChanged()
		end)
		if player.Character then
			self:_worldChanged()
		end
	end
	Players.PlayerAdded:Connect(watch)
	Players.PlayerRemoving:Connect(function()
		self:_worldChanged()
	end)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
end

function DriftController:_attach(car: Model, spawnCFrame: CFrame)
	if typeof(spawnCFrame) ~= "CFrame" or not car or not car:IsA("Model") then
		warn("[DriftController] CarSpawn arrived without a car and a CFrame")
		return
	end
	self.spawnCFrame = spawnCFrame
	if self.car == car and self.runner then
		return -- already driving it; the folder and the remote both found the same car
	end
	self.car = car
	self.held = false -- a car the server has just handed out has its driver in it
	self.heldPose = nil
	self.rig = nil
	self.rigAttempts = 0
	self.rigFirstParts = -1
	self.rigLiveAfter = -1
	self.rigAskedAt = os.clock()
	self.rigWarned = false
	self.runner = Sim.newRunner(spawnCFrame)
	self.remoteCars:SetOwnCar(car)
	self.wheels:Cut()
	self.engineSound:Cut()
	self.skidSound:Cut()
	self.suspensionSound:Cut()
	self.scrape:Cut()
	if self:_ensureRig() then
		Render.apply(self.rig, self.runner.state)
		self.wheels:Attach(self.rig)
		self.engineSound:Attach(self.rig)
		self.skidSound:Attach(self.rig)
		self.suspensionSound:Attach(self.rig)
		self.scrape:Attach(self.rig)
	end
end

-- Hold a rig that can actually draw the car, and take it again until it can.
--
-- THIS IS THE WHOLE OF T-016. A Model replicates BEFORE its parts do: when the server
-- hands this client a car mid-session -- `CarService:Spawn` again, which is the path a run
-- ending will take -- `Workspace.Cars.ChildAdded` fires on a model with ZERO children, and
-- a rig taken at that instant catches no body and no wheels. `Render.apply` then writes
-- nothing, for ever: the simulation drives on, the camera follows the simulation, and the
-- car the player sees stays at the spawn with the right model held and its parts parented
-- in the world. Measured in DR-Lane3: 0 children at the event, 5 of them 0.5 s later, and
-- the car 380 studs behind the simulation by the time it was asked.
--
-- So the rig is not something taken once at attach. It is taken until it holds parts that
-- are in the world, and taken again if it ever stops holding them.
function DriftController:_ensureRig(): boolean
	local car = self.car
	if not car then
		return false
	end
	if rigIsLive(self.rig, car) then
		return true
	end
	self.rig = Render.rig(car)
	self.rigAttempts += 1
	if self.rigFirstParts < 0 then
		self.rigFirstParts = rigParts(self.rig)
	end
	if rigIsLive(self.rig, car) then
		if self.rigLiveAfter < 0 then
			self.rigLiveAfter = os.clock() - self.rigAskedAt
		end
		return true
	end
	-- A car whose parts never arrive is a car the player will never see, and silence is
	-- what made this bug cost a day. Said once per car.
	if not self.rigWarned and os.clock() - self.rigAskedAt > Config.Drift.RespawnAnswerWait then
		self.rigWarned = true
		warn(
			`[DriftController] {car.Name} still has no parts to draw after {self.rigAttempts} tries; `
				.. `the car will not move`
		)
	end
	return false
end

-- Ask the server to put the car back. The car keeps falling until the answer comes: it is
-- the server that decides where a respawned car goes, and a client that helps itself is a
-- client the server cannot tell from a cheat. Asking again is held off for
-- `RespawnAnswerWait`, so one long fall is one request and not one a frame, and a lost
-- answer still gets the car back.
function DriftController:_askForRespawn()
	if not self.runner then
		return
	end
	local now = os.clock()
	if self.awaitingRespawn and now - self.askedAt < Config.Drift.RespawnAnswerWait then
		return
	end
	self.awaitingRespawn = true
	self.askedAt = now
	self.respawnsAsked += 1
	self._carRespawn:FireServer()
end

-- The answer: the server has moved the car, and this is where it is.
function DriftController:_placeAt(cf: CFrame)
	if typeof(cf) ~= "CFrame" then
		warn("[DriftController] CarRespawn arrived without a CFrame")
		return
	end
	self.awaitingRespawn = false
	self.spawnCFrame = cf
	if not self.runner then
		return
	end
	self.runner = Sim.newRunner(cf)
	self.respawns += 1
	-- Everything off BEFORE the car is put down. A trail that is still enabled across a
	-- jump draws one straight black line from where the car was to where it now is,
	-- across the whole world (T-062). The sounds are cut with them: a squeal that was
	-- fading up must not carry across the jump, and the gearbox goes back to first rather
	-- than walking down five gears half a second each (T-064).
	self.wheels:Cut()
	self.engineSound:Cut()
	self.skidSound:Cut()
	self.suspensionSound:Cut()
	self.scrape:Cut()
	if self:_ensureRig() then
		Render.apply(self.rig, self.runner.state)
	end
end

function DriftController:_frame(dt: number)
	self.frameSeconds = dt
	if not self.runner then
		if self.wheels then
			self.wheels:Update(nil, nil, dt)
		end
		-- Still updated with no car: both fade to their floor rather than holding
		-- whatever they were at when the car went away.
		if self.engineSound then
			self.engineSound:Update(nil, nil, dt)
		end
		if self.skidSound then
			self.skidSound:Update(nil, nil, dt)
		end
		if self.scrape then
			self.scrape:Update(nil, dt)
		end
		if self.hud then
			self.hud:Update(nil, nil)
		end
		if self.trajectory then
			self.trajectory:Update(nil, nil, dt)
		end
		return
	end

	if self.held then
		self:_frameHeld(dt)
		return
	end

	-- The model wants one number and a handbrake, and that is exactly what the input
	-- controller answers now (T-013): `steer` is the car's rate of turn as a share of
	-- `MaxSteeringSpeed`, and the handbrake only stops the car once a run is over. There
	-- is no drift input left -- rotating is drifting.
	local input = CarInputController:Get()
	local steps = Sim.advance(self.runner, dt, input, self.world, self._onStep)
	local state = self.runner.state

	-- The spline road is drawn round where the car is along it (T-135). `locate` also puts
	-- the world's lookup hint back on the car after anything else has asked it elsewhere.
	if self.splineView then
		local w: any = self.world
		local along = if w and w.locate then w.locate(state.position) else nil
		if along then
			self.splineAlong = along
		end
		-- off the road altogether (falling, far out, up to `OffRoad.PutBack` beside it): keep
		-- the window round where the car last was on it, so what is drawn stays, and a Road
		-- ahead or Road behind changed meanwhile still shows at once (T-275)
		if self.splineAlong then
			self.splineView:Update(self.splineAlong)
		end
	end
	if self.groundView then
		self.groundView:Update(state.position.X, state.position.Z)
	end

	if state.fell then
		self:_askForRespawn()
	end

	-- TOO FAR OFF THE ROAD (T-258, features/car-edges.md): past the grass the car drives on
	-- the drawn mountain, and more than `OffRoad.PutBack` studs from the nearest road it is
	-- wrecked and put back, by the server, as a fall is: at the nearest road it knows
	self.putBackClock += dt
	if self.putBackClock >= Config.Drift.OffRoad.PutBackEvery then
		self.putBackClock = 0
		local w: any = self.world
		if w and w.offRoad and w.offBy and not self.awaitingRespawn then
			if not w.offBy(state.position, Config.Drift.OffRoad.PutBack) then
				self.putBacks += 1
				self:_askForRespawn()
			end
		end
	end

	-- Drawn at THIS FRAME'S moment, not at the last completed step: the accumulator's
	-- leftover is handed to Render, which carries the pose across it (T-025, Drift/Render
	-- header). Without it the car is drawn a varying fraction of a step behind itself --
	-- up to 1.49 studs at top speed -- and a varying lag is a judder.
	if self:_ensureRig() then
		Render.apply(self.rig, state, self.runner.accumulator)
		-- The driver, from the body just drawn: the same frame, the same pose (T-096).
		self:_placeDriver()
		-- The wheel effects hang off the rig's own body, so they are attached here and
		-- nowhere else: the rig is the one thing that knows the car's parts have arrived,
		-- and `Attach` does nothing at all once it has built for a body (T-062).
		self.wheels:Attach(self.rig)
		-- The sounds hang off the same body and are attached in the same place, for the
		-- same reason (T-064).
		self.engineSound:Attach(self.rig)
		self.skidSound:Attach(self.rig)
		self.suspensionSound:Attach(self.rig)
		self.scrape:Attach(self.rig)
	end
	-- Marks and smoke, from this frame's state and this frame's input: the handbrake is an
	-- input and not model state, so both go in (Drift/Wheels). The drawn ground too: grass
	-- marks are laid on it (T-265).
	self.wheels:Update(state, input, dt, self.groundView)
	-- The engine note, from the road speed alone, and the squeal, from the slip angle.
	self.engineSound:Update(state, input, dt)
	self.skidSound:Update(state, input, dt)
	self.scrape:Update(state, dt)
	self.remoteCars:Update(dt)

	-- Where the car would go if the finger stayed exactly where it is: the real model run
	-- forward from a COPY of this state, so the line is the car and not a guess at it
	-- (Drift/Trajectory). Off by default and free when it is off.
	if self.trajectory then
		self.trajectory:Update(state, input, dt)
	end

	-- One packet a frame at most, and never a backlog: a frame that took a second (the
	-- first few, while the place is still loading) must not be paid back as a burst of
	-- sends at frame rate, which is a burst the server's rate limit drops.
	local period = 1 / math.max(Config.Drift.StateSendRate, 1)
	self.sendClock = math.min(self.sendClock + dt, period)
	if self.sendClock >= period then
		self.sendClock -= period
		if not self.awaitingRespawn then
			-- Nothing is sent between asking and being put back. Where the car is while
			-- it waits is of no interest to anyone, and the fewer packets in flight over
			-- a respawn, the less the server has to forgive on the other side of it.
			self:_send(state)
		end
	end

	if self.hud then
		self.hud:Update(state, {
			steps = steps,
			frameSeconds = dt,
			steerInput = input.steer,
			handbrake = input.handbrake,
			device = CarInputController:Device(),
			surfaceTag = self.world.usingTag,
			score = if self.readoutScore then self.readoutScore() else nil,
			engine = if self.engineSound then self.engineSound.engine else nil,
		})
	end
end

-- A held frame: the player is getting out, is out, or is getting back in. The car is drawn
-- where it stands every frame all the same -- its door is moving (`Shared/CarParts`
-- attributes, set by the server) and only drawing shows it -- and the driver is placed in
-- it while the server still has them in the seat. No step, no fall test, no packet: the
-- car is parked, and the server drops a `CarState` for a parked car anyway.
function DriftController:_frameHeld(dt: number)
	local state = self.runner.state
	if self.heldPose then
		local ok, cf = pcall(self.heldPose)
		if ok and typeof(cf) == "CFrame" then
			DriftController._pose(state, cf)
		end
	end
	if self:_ensureRig() then
		Render.apply(self.rig, state, 0)
		self:_placeDriver()
	end
	-- The engine and the squeal fade to nothing; the marks and the smoke stop.
	self.wheels:Update(nil, nil, dt)
	self.engineSound:Update(nil, nil, dt)
	self.skidSound:Update(nil, nil, dt)
	self.scrape:Update(nil, dt)
	self.remoteCars:Update(dt)
	if self.trajectory then
		self.trajectory:Update(nil, nil, dt)
	end
	if self.hud then
		self.hud:Update(state, { steps = 0, frameSeconds = dt, steerInput = 0, handbrake = false,
			device = CarInputController:Device(), surfaceTag = self.world.usingTag })
	end
end

function DriftController:_placeDriver()
	local body = self.rig and self.rig.body
	if body and self.car then
		Driver.placeIn(self.car, body.CFrame)
	end
end

-- ---------------------------------------------------------------- getting in and out
--
-- `CarEntryController` calls these; the server's answers are what it calls them on.

-- Is the simulation running (the player is driving), rather than held?
function DriftController:IsDriving(): boolean
	return self.runner ~= nil and not self.held
end

-- THE PARKED CAR STANDS ON ITS FOUR WHEELS (T-191, features/car-v2.md "Parked"). A copy of
-- `state`, settled where it stopped: the model is stepped in place -- the handbrake on, and
-- after every step its position across the ground, its heading and every speed put back --
-- so the height, the tilt (grade, bank, the plane through the wheels over the road's lip
-- and bevel), each wheel's travel and the body on its springs come to rest exactly as the
-- model would hold them, and nothing slides. It stops once nothing moves by more than
-- `SETTLE_EPS` a step, `SETTLE_MAX` steps at most. Asks the world, so it runs at the press
-- of Get out, before anything is held (`RoadGroundController`'s tiles exist only while held).
local SETTLE_MIN, SETTLE_MAX, SETTLE_EPS = 24, 360, 1e-5
local SETTLE_INPUT = table.freeze({ steer = 0, handbrake = true })

function DriftController._settle(state, world): any
	local s = table.clone(state)
	s.travel = table.clone(state.travel)
	s.wheelLift = table.clone(state.wheelLift)
	s.body = table.clone(state.body)
	s.wheelsDown = table.clone(state.wheelsDown)
	s.supportCache = nil
	local x, z, yaw = s.position.X, s.position.Z, s.yaw
	local dt = Config.Drift.FixedStep
	local function still()
		s.position = Vector3.new(x, s.position.Y, z)
		s.yaw = yaw
		s.velocity = Vector3.zero
		s.r, s.u, s.v, s.vy, s.slip = 0, 0, 0, 0, 0
		s.drifting, s.braking, s.gripAccel = false, false, 0
	end
	s.strut = table.clone(state.strut)
	s.heave, s.tiltRate = 0, Vector2.zero
	still()
	for i = 1, SETTLE_MAX do
		local y, up, b = s.position.Y, s.up, s.body
		local z0, p0, q0, roll = b.z, b.p, b.q, s.bodyRoll
		local l1, l2, l3, l4 = s.wheelLift[1], s.wheelLift[2], s.wheelLift[3], s.wheelLift[4]
		DriftModel.step(s, SETTLE_INPUT, dt, world)
		still()
		local w, bb = s.wheelLift, s.body
		local moved = math.max(
			math.abs(s.position.Y - y),
			(s.up - up).Magnitude,
			math.abs(bb.z - z0) + math.abs(bb.p - p0) + math.abs(bb.q - q0) + math.abs(s.bodyRoll - roll),
			math.abs(w[1] - l1) + math.abs(w[2] - l2) + math.abs(w[3] - l3) + math.abs(w[4] - l4)
		)
		if i >= SETTLE_MIN and moved < SETTLE_EPS then
			break
		end
	end
	-- the springs' last speeds are below a hundred-thousandth: at rest is at rest
	local b = s.body
	b.vz, b.vp, b.vq, b.kick = 0, 0, 0, 0
	s.heave, s.tiltRate = 0, Vector2.zero
	s.supportCache = nil
	return s
end

-- Stop the car where it is, now, and say where that is: the press of Get out. Nothing
-- steps until `Resume` (refused) or `Park` (accepted). What is said is the car settled on
-- its wheels (`_settle`); the state it stopped in is kept as it was, for `Resume`.
function DriftController:Hold(): CFrame?
	if not self.runner then
		return nil
	end
	local ok, rest = pcall(DriftController._settle, self.runner.state, self.world)
	self.parkState = if ok then rest else nil
	if not ok then
		warn(`[DriftController] settling the parked car failed: {rest}`)
	end
	self.held = true
	return DriftModel.cframe(self.parkState or self.runner.state)
end

-- The car as it will be parked, settled on its wheels (`Hold`); nil when not held.
function DriftController:HeldState()
	return if self.held then self.parkState else nil
end

-- A new state at `cf`, standing as the settled `rest` stood if `rest` is the same place:
-- its tilt, its wheels' travel and the body on its springs. Otherwise at `cf`'s own tilt.
local function standing(cf: CFrame, rest: any?)
	local runner = Sim.newRunner(cf)
	local s = runner.state
	if rest and (rest.position - cf.Position).Magnitude < 0.05 then
		s.up, s.groundUp = rest.up, rest.groundUp
		s.height = rest.height
		s.strut = table.clone(rest.strut)
		s.travel = table.clone(rest.travel)
		s.wheelLift = table.clone(rest.wheelLift)
		s.body = table.clone(rest.body)
		s.groundY, s.fallFrom = rest.groundY, rest.fallFrom
		s.floor = rest.floor
	elseif cf.UpVector.Y > 0.5 then
		s.up, s.groundUp = cf.UpVector, cf.UpVector
	end
	return runner
end

-- Refused: drive on from exactly where it was held, at the speed it had.
function DriftController:Resume()
	if not self.runner then
		return
	end
	self.held = false
	self.parkState = nil
	self.runner.accumulator = 0
	self.sendClock = 0
end

-- Accepted: the car is parked where the server says, at rest, and stays held.
function DriftController:Park(cf: CFrame)
	if typeof(cf) ~= "CFrame" or not self.runner then
		return
	end
	self.held = true
	self.runner = standing(cf, self.parkState)
	self.parkState = self.runner.state
	self.wheels:Cut()
	self.engineSound:Cut()
	self.skidSound:Cut()
	self.suspensionSound:Cut()
	self.scrape:Cut()
	if self:_ensureRig() then
		Render.apply(self.rig, self.runner.state, 0)
	end
end

-- Put a held state at a pose, at rest: its position and its heading, as `Model.new` reads
-- them. Nothing else in the state moves, so the car is drawn standing.
function DriftController._pose(state, cf: CFrame)
	local _, yaw = cf:ToEulerAnglesYXZ()
	state.position = cf.Position
	state.yaw = yaw
	state.velocity = Vector3.zero
end

-- While held, draw the car where `fn()` says each frame (nil goes back to where it stands).
-- The garage's turntable (T-103): the server turns the car, and this client draws it on the
-- deck it can see, so the two never part on screen.
function DriftController:SetHeldPose(fn: (() -> CFrame?)?)
	self.heldPose = fn
end

-- Back in: drive off from where the server parked the car, from rest.
function DriftController:Drive(cf: CFrame?)
	self.heldPose = nil
	if not self.runner then
		return
	end
	if typeof(cf) == "CFrame" then
		-- standing as it was parked, so it does not drop level for a moment as it drives off
		self.runner = standing(cf, if self.held then self.parkState else nil)
		self.spawnCFrame = cf
	end
	self.held = false
	self.parkState = nil
	self.awaitingRespawn = false
	self.runner.accumulator = 0
	self.sendClock = 0
end

-- `velocity` overrides the state's own: the settled parked car is sent with the speed the
-- car really had when Get out was pressed, which is what the server judges it by.
function DriftController:_send(state, velocity: Vector3?)
	-- `drifting` is read off the car, not off the input: rotating is drifting, and there
	-- is no drift input left to report (Config.Drift.MinSlipAngleForDrift).
	-- And the four wheels' suspension, one byte each, so others see them move (T-095).
	self._carState:FireServer(
		DriftModel.cframe(state),
		velocity or state.velocity,
		state.drifting,
		Suspension.pack(state.wheelLift)
	)
end

-- The camera asks for this every frame (docs/game/ARCHITECTURE.md "Studio tools").
function DriftController:CurrentState()
	return self.runner and self.runner.state or nil
end

-- How far into the current step this frame is, in seconds (0 .. FixedStep): what Sim's
-- accumulator has left over after the whole steps it spent. The car is DRAWN this far past
-- the last step (Drift/Render) and the camera follows the same carried-forward pose, so
-- the two agree about where the car is (T-025).
function DriftController:SubStep(): number
	return self.runner and self.runner.accumulator or 0
end

-- Call `fn(dt, state)` after every simulation step the player's car takes: never while it
-- is held (out of the car, T-096) or absent, because neither steps. `dt` is
-- `FixedStep`. Returns the way to stop. For the score (T-119), which must see the steps
-- themselves, not frames, to come out the same at every frame rate.
function DriftController:OnStep(fn: (number, any) -> ()): () -> ()
	table.insert(self.stepListeners, fn)
	return function()
		local i = table.find(self.stepListeners, fn)
		if i then
			table.remove(self.stepListeners, i)
		end
	end
end

-- ------------------------------------------------------------- score events (T-295)

-- The engine fed to the run's score, and the detectors. What a detector is handed as `rig`:
-- the car's world, the road and where the car is along it, and the car, each asked when
-- wanted (all of them change: a new road, a new car).
function DriftController:_startScoreEvents()
	local scoreController = nil
	-- The score to feed, only while a run is on. Looked up late: ScoreController requires
	-- this module, so it cannot be required at the top.
	ScoreEvents.bind(function()
		scoreController = scoreController or require(script.Parent.ScoreController)
		return if scoreController.inRun then scoreController.score else nil
	end)
	self.scoreRig = {
		world = function()
			return self.world
		end,
		spline = function()
			return self.spline
		end,
		along = function()
			return self.splineAlong
		end,
		car = function()
			return self.car
		end,
	}
	local events = DriftFolder:WaitForChild("Events")
	local sink = ScoreEvents.sink()
	self.scoreDetectors = {
		Jump = require(events.Jump).new(sink, self.scoreRig),
		WheelLift = require(events.WheelLift).new(sink, self.scoreRig),
		NearMiss = require(events.NearMiss).new(sink, self.scoreRig),
		BumperGrind = require(events.BumperGrind).new(sink, self.scoreRig),
		LaneDrift = require(events.LaneDrift).new(sink, self.scoreRig),
		PerfectLaneDrift = require(events.PerfectLaneDrift).new(sink, self.scoreRig),
		PerfectHairpin = require(events.PerfectHairpin).new(sink, self.scoreRig),
		ReverseEntry = require(events.ReverseEntry).new(sink, self.scoreRig),
		ScandiFlick = require(events.ScandiFlick).new(sink, self.scoreRig),
	}
end

-- Once per simulation step: the engine, then each detector. A detector that errors is
-- reported once and skipped, never allowed to stop the car's step.
function DriftController:_stepScoreEvents(dt: number, state)
	ScoreEvents.step(dt, state)
	for name, detector in self.scoreDetectors do
		local ok, err = pcall(detector.Update, detector, dt, state)
		if not ok and not self.scoreDetectorErrors[name] then
			self.scoreDetectorErrors[name] = true
			warn(`[DriftController] score event detector {name} failed: {err}`)
		end
	end
end

-- The score events: the engine's counts, live lines and last finished ones, and each
-- detector's own state and counts.
function DriftController:DebugScoreEvents()
	local out = { engine = ScoreEvents.debug(), detectors = {} }
	for name, detector in self.scoreDetectors do
		out.detectors[name] = detector:DebugState()
	end
	return out
end

-- Studio only: an event of `kind` at `size`, without driving to it, for the feed. A one-off
-- fires; a held kind starts, is held `seconds` (default 1) in one go, and banks.
function DriftController:DebugScoreEvent(kind: string, size: number?, seconds: number?)
	if not RunService:IsStudio() then
		return nil
	end
	local k = Config.ScoreEvents.Kinds[kind]
	if not k then
		return nil
	end
	if k.Mode == "oneOff" then
		ScoreEvents.oneOff(kind, size or 1)
	else
		local h = ScoreEvents.start(kind)
		h:update(size or 1, seconds or 1)
		h:finish(true)
	end
	return ScoreEvents.debug().log
end

-- The debug readout's score line: `fn()` returns `{ score, multiplier, progress, inRun }`.
function DriftController:SetReadoutScore(fn: (() -> any)?)
	self.readoutScore = fn
end

function DriftController:Car(): Model?
	return self.car
end

-- The model's full state, for tests and agent playtests.
function DriftController:DebugState()
	local s = self:CurrentState()
	if not s then
		return { hasCar = false, spawn = self.spawnCFrame.Position, awaitingRespawn = self.awaitingRespawn }
	end
	return {
		hasCar = true,
		position = s.position,
		headingDeg = math.deg(s.yaw) % 360,
		speed = DriftModel.speed(s),
		velocity = s.velocity,
		forwardSpeed = s.u,
		lateralSpeed = s.v,
		yawRate = s.r, -- rad/s, and it IS the finger times MaxSteeringSpeed
		verticalSpeed = s.vy,
		-- the body on its springs (T-196): its real vertical speed, and its pitch (nose up +)
		-- and roll (right side up +) with their rates
		heave = s.heave,
		pitchDeg = math.deg((Suspension.tiltOf(s.yaw, s.up))),
		rollDeg = math.deg((select(2, Suspension.tiltOf(s.yaw, s.up)))),
		tiltRate = s.tiltRate,
		groundUp = s.groundUp,
		slipDeg = math.deg(s.slip), -- + means the car is travelling out to its LEFT
		steer = s.steer, -- the finger: a share of the car's maximum rate of turn
		throttle = s.throttle, -- eased in over FullThrottleSeconds; never an input
		gripAccel = s.gripAccel, -- studs/s^2 of lateral pull this step
		braking = s.braking, -- past 90 deg of slip: the pull is against the travel
		drifting = s.drifting,
		surfaceGrip = s.surfaceGrip,
		surfaceScore = s.surfaceScore,
		wheelsDown = s.wheelsDown, -- FL, FR, RL, RR
		rearDown = s.rearDown,
		grounded = s.grounded,
		airborne = s.airborne,
		groundY = s.groundY,
		wallHit = s.wallHit,
		simSeconds = s.time,
		stepSeconds = Config.Drift.FixedStep,
		stepsLastFrame = self.runner.steps,
		totalSteps = self.runner.totalSteps,
		frameSeconds = self.frameSeconds,
		respawns = self.respawns,
		respawnsAsked = self.respawnsAsked,
		putBacks = self.putBacks, -- asked for for being too far off the road (T-258)
		awaitingRespawn = self.awaitingRespawn,
		-- Out of the car, or on the way in or out: nothing steps, nothing is sent (T-096).
		held = self.held,
		worldRebuilds = self.worldRebuilds,
		-- Each wheel's travel and lift, the body on its springs, and which floor points
		-- rest on something with where and how fast they slide (T-095, Drift/Suspension).
		suspension = Suspension.DebugState(s),
		-- The one number T-016 is about: how far the car the player SEES is from the car
		-- the simulation says is there. It is a frame of lag at most -- under a stud at
		-- any speed -- and anything more means the drawing has stopped.
		drawnGap = self:DrawnGap(),
		rigParts = rigParts(self.rig),
		usingSurfaceTag = self.world and self.world.usingTag or false,
		surfaceParts = self.world and self.world.surfaceCount or 0,
		remoteCars = self.remoteCars and #self.remoteCars:DebugState() or 0,
	}
end

-- Where the car is on the spline road, if it is on one (features/spline-road.md, T-134):
-- its distance along the curve, its distance off the centre line, how far its ride height
-- is off the surface, and what the spline world has answered so far.
function DriftController:DebugSpline()
	local spline = self.spline
	local w: any = self.world
	local s = self:CurrentState()
	if not spline then
		return { on = false }
	end
	local out: { [string]: any } = { on = true, length = spline.length, closing = w and w.closing }
	if w and w.stats then
		out.stats = table.clone(w.stats)
	end
	if s then
		local along, across = spline:project(s.position.X, s.position.Z, Config.Road.Width * 0.5 + 400)
		out.s, out.d = along, across
		if along and across then
			local y = spline:terrainY(along, across)
			out.surfaceY = y
			-- the mountainside where the car is (T-140): what is under it, and each side
			local kind = spline:groundKind(along, across)
			out.ground = if kind == 0 then "tarmac" elseif kind == 1 then "grass" elseif kind == 2 then "gravel" else "nothing"
			-- (`uphill`: the mountain's side, T-261; past the runoff is the drawn ground, T-258)
			local up = spline:uphillAt(along)
			out.left = { runoff = spline:runoffAt(along, -1), uphill = up == -1, kRail = spline:kRailAt(along, -1) ~= nil }
			out.right = { runoff = spline:runoffAt(along, 1), uphill = up == 1, kRail = spline:kRailAt(along, 1) ~= nil }
			out.rideError = s.position.Y - (y + Config.Drift.RideHeight)
			out.bankDeg = math.deg(spline:bankAt(along))
			out.gradeDeg = math.deg(math.atan(spline:gradeAt(along)))
			out.radius = if spline:curvatureAt(along) ~= 0 then 1 / spline:curvatureAt(along) else math.huge
		end
	end
	return out
end

-- The car as it stands (T-191): its pitch and roll, the ground's normal under its middle
-- and the angle between the two, each wheel's drawn lift and the gap from where its tyre
-- touches (the contact at `Rest`, raised by its lift) down to the ground under it, and the
-- drawn body's position. For proving a parked car sits on its wheels and does not move.
function DriftController:DebugParked()
	local s = self:CurrentState()
	local w: any = self.world
	if not s or not w then
		return nil
	end
	local cf = DriftModel.cframe(s)
	local out: { [string]: any } = {
		held = self.held,
		position = s.position,
		pitchDeg = math.deg(math.asin(math.clamp(cf.LookVector.Y, -1, 1))),
		rollDeg = math.deg(math.asin(math.clamp(cf.RightVector.Y, -1, 1))),
		lift = table.clone(s.wheelLift),
		body = { z = s.body.z, p = s.body.p, q = s.body.q },
		gaps = {},
	}
	local mid = w.probe(s.position)
	if mid then
		out.groundNormal = mid.normal
		out.tiltOffDeg = math.deg(math.acos(math.clamp(mid.normal:Dot(cf.UpVector), -1, 1)))
	end
	for i = 1, 4 do
		local at = cf * (Suspension.wheelContact(i) + Vector3.new(0, s.wheelLift[i], 0))
		local hit = w.probe(at)
		out.gaps[i] = if hit then at.Y - hit.y else false
	end
	-- the tyres as drawn: each shell wheel's hub, and its gap to the ground along the
	-- ground's normal less the tyre's radius (half its largest extent)
	local shell = self.car and self.car:FindFirstChild("Shell")
	if shell then
		out.tyreGaps = {}
		for i, name in Suspension.WHEEL_NAMES do
			local g = shell:FindFirstChild(name)
			if g and g:IsA("Model") and #g:GetChildren() > 0 then
				local hub = g:GetPivot().Position
				local size = g:GetExtentsSize()
				local hit = w.probe(hub)
				if hit then
					local rel = hub - Vector3.new(hub.X, hit.y, hub.Z)
					out.tyreGaps[i] = rel:Dot(hit.normal) - math.max(size.X, size.Y, size.Z) * 0.5
				end
			end
		end
	end
	local body = self.rig and self.rig.body
	out.drawnBody = body and body.CFrame or nil
	return out
end

-- Spots to park on, for tests (T-191): every `every` studs of the laid curve from `from`,
-- its grade and bank in degrees. And the pose of a car at distance `s` along it, `d` off its
-- centre line, facing along it, at ride height over the ground there.
function DriftController:DebugCurveScan(from: number?, every: number?)
	local spline = self.spline
	if not spline then
		return nil
	end
	local list = {}
	local s = from or 0
	while s <= spline.length and #list < 400 do
		table.insert(list, { s = s, grade = math.deg(math.atan(spline:gradeAt(s))), bank = math.deg(spline:bankAt(s)) })
		s += every or 20
	end
	return list
end

function DriftController:DebugCurvePose(s: number, d: number): CFrame?
	local spline = self.spline
	if not spline then
		return nil
	end
	local x, _, z = spline:surfaceXYZ(s, d)
	local y = spline:terrainY(s, d)
	local yaw = spline:yawAt(s)
	return CFrame.new(x, y + Config.Drift.RideHeight, z) * CFrame.Angles(0, yaw, 0)
end

-- How far the drawn car is from where the simulation says it is, in studs, or -1 when
-- there is nothing drawn to measure. Read off a part in the world, not off the rig, so a
-- rig holding parts that left the car still reads as the long gap it is.
--
-- Measured against where the car is AT THIS MOMENT, which is the last completed step
-- carried across the accumulator's leftover -- not against the step itself (T-025). The
-- two differ by up to 1.49 studs at top speed, and the carried-forward one is the honest
-- answer: `state.position` is where the car was up to 1/120 s ago. The alarm this number
-- exists to raise is unchanged, because a car that has stopped being drawn is hundreds of
-- studs out, not one (T-016).
function DriftController:DrawnGap(): number
	local state = self:CurrentState()
	local rig = self.rig
	local body = rig and rig.body
	if not state or not body or not self.car or not body:IsDescendantOf(self.car) then
		return -1
	end
	local drawnAt = Render.subStep(state, self:SubStep())
	return (body.Position - drawnAt).Magnitude
end

-- What the car is being drawn through, and what it cost to get hold of it. `firstParts`
-- is the T-016 race, in one number: 0 means the model arrived before its parts did, and
-- `attempts` and `liveAfter` are how long it took to catch them.
function DriftController:DebugRig()
	return {
		car = self.car and self.car.Name or nil,
		carInWorld = self.car ~= nil and self.car.Parent ~= nil,
		live = rigIsLive(self.rig, self.car),
		parts = rigParts(self.rig),
		wheels = self.rig and #(self.rig.wheels or {}) or 0,
		hasBody = self.rig ~= nil and self.rig.body ~= nil,
		attempts = self.rigAttempts,
		firstParts = self.rigFirstParts,
		liveAfter = self.rigLiveAfter,
		drawnGap = self:DrawnGap(),
	}
end

-- Run the model with no player and return the path it took. Deterministic: the same
-- inputs from the same start give the same line (features/drift-model.md "Determinism").
-- `opts`: { fps, sample, start, velocity, world }. `live = true` uses the real Workspace
-- instead of a flat plane, so a recorded drive can be measured on the playground itself,
-- and `velocity` starts the car already moving, which is how a slide is measured without
-- waiting out the run-up.
function DriftController:DebugDrive(inputs, seconds: number, opts)
	opts = opts or {}
	local start = opts.start or self.spawnCFrame
	local world = opts.world
	if world == nil and opts.live then
		world = self.world
	end
	return Sim.drive(inputs, seconds, {
		fps = opts.fps,
		sample = opts.sample,
		start = start,
		velocity = opts.velocity,
		world = world,
	})
end

-- Studio only: put the car back, so a measured run always starts the same. It asks the
-- server, like everything else does, and waits for the answer -- which is why it takes no
-- CFrame any more: where a car goes is not the client's to say.
function DriftController:DebugReset()
	self:_askForRespawn()
	local deadline = os.clock() + Config.Drift.RespawnAnswerWait
	while self.awaitingRespawn and os.clock() < deadline do
		task.wait()
	end
	return self:DebugState()
end

-- Studio only, and a cheat on purpose: move the car without asking the server. Every
-- CarState that follows is a jump from where the server put the car, and the server drops
-- it -- that is the whole point of the server owning respawns, and it is what the proof in
-- features/drift-model.md "Testing" measures.
function DriftController:DebugTeleport(cf: CFrame)
	if typeof(cf) ~= "CFrame" or not self.runner then
		return nil
	end
	self.runner = Sim.newRunner(cf)
	self.wheels:Cut()
	self.engineSound:Cut()
	self.skidSound:Cut()
	self.suspensionSound:Cut()
	self.scrape:Cut()
	if self:_ensureRig() then
		Render.apply(self.rig, self.runner.state)
	end
	return self:DebugState()
end

-- The projected line, on or off (T-032). No argument toggles it. Returns whether it is on
-- after the call; switching it off destroys its folder and every part in it.
function DriftController:DebugTrajectory(on: boolean?): boolean
	if not self.trajectory then
		return false
	end
	if on == nil then
		return self.trajectory:Toggle()
	end
	return self.trajectory:SetEnabled(on == true)
end

-- What the line is costing, what it drew and how far ahead it reaches.
function DriftController:DebugTrajectoryState()
	if not self.trajectory then
		return { enabled = false }
	end
	return self.trajectory:DebugState()
end

-- The predicted path itself, as points: for measuring the line against where the car
-- really goes. Predicted from the LIVE state with the finger held exactly where it is now,
-- which is the same call the drawn line makes.
function DriftController:DebugTrajectoryPoints(opts)
	local state = self:CurrentState()
	if not state then
		return nil
	end
	local input = CarInputController:Get()
	local prediction = Trajectory.predict(state, input, opts)
	return {
		points = prediction.points,
		length = prediction.length,
		steps = prediction.steps,
		seconds = prediction.seconds,
		endSpeed = prediction.endSpeed,
		stoppedEarly = prediction.stopped,
	}
end

-- What each wheel's marks and smoke are doing, and WHICH GATE decided it (T-062,
-- features/car-fx.md "Testing"). Read against the live state and the live input, so a
-- playtest can say "the fronts are not emitting because the slip is 22 degrees and their
-- threshold is 30" rather than "no smoke".
function DriftController:DebugWheels()
	if not self.wheels then
		return { enabled = false, attached = false }
	end
	local input = CarInputController:Get()
	local out = self.wheels:DebugState(self:CurrentState(), input)
	out.liveInstances = self.wheels:CountInstances()
	return out
end

-- The wheel effects on or off wholesale. Where a `show effects` setting would land, and
-- how the frame cost is measured: the same drive with it true and with it false. It
-- creates and destroys nothing either way.
function DriftController:DebugWheelFx(on: boolean?): boolean
	if not self.wheels then
		return false
	end
	if on == nil then
		return self.wheels:SetEnabled(not self.wheels.enabled)
	end
	return self.wheels:SetEnabled(on == true)
end

-- What the car's two sounds are doing, and WHY (T-064, features/car-fx.md "Testing").
-- Read against the live state, so a playtest can say "the squeal is silent because the
-- slip is 3 degrees" and "the pitch is 1.44 because the box just shifted into second at
-- 23.6 studs/s" rather than "no sound".
--
-- `quiet` being true means an agent's playtest has MUTED the instances and nothing else:
-- every number below is computed and reported exactly as it would be with sound on.
function DriftController:DebugSound()
	local state = self:CurrentState()
	return {
		engine = self.engineSound and self.engineSound:DebugState(state) or { attached = false },
		skid = self.skidSound and self.skidSound:DebugState(state) or { attached = false },
		suspension = self.suspensionSound and self.suspensionSound:DebugState() or { attached = false },
		pebbles = self.pebbleSound and self.pebbleSound:DebugState(state) or { attached = false },
	}
end

-- The largest single-frame change in each sound's value since this was last called, and
-- the counters reset. The "pitch is continuous" check: `engine` follows the fake engine's
-- rpm (`Drift/Engine`), which chases its target at `RevUpRate`/`RevDownRate`, so outside
-- the limiter it stays under `(MaxPitch - MinPitch) * max(rate) * dt`.
function DriftController:DebugSoundMeasure()
	return {
		engine = self.engineSound and self.engineSound:ResetMeasure() or 0,
		skid = self.skidSound and self.skidSound:ResetMeasure() or 0,
		suspension = self.suspensionSound and self.suspensionSound:ResetMeasure() or nil,
	}
end

-- The car's sounds on or off wholesale, the same switch `DebugWheelFx` is. It creates and
-- destroys nothing either way. No argument toggles.
function DriftController:DebugSoundFx(on: boolean?): boolean
	if not self.engineSound or not self.skidSound then
		return false
	end
	local want = if on == nil then not self.engineSound.enabled else on == true
	self.skidSound:SetEnabled(want)
	self.suspensionSound:SetEnabled(want)
	return self.engineSound:SetEnabled(want)
end

-- What the floor's sparks and scrape are doing, and where (T-097).
function DriftController:DebugScrape()
	if not self.scrape then
		return { attached = false }
	end
	return self.scrape:DebugState()
end

function DriftController:DebugToggleReadout(): boolean
	if not self.hud then
		return false
	end
	return self.hud:Toggle()
end

return DriftController
