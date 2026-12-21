--[[
=======================================================================
NavPathX Smart AI Navigation System Module - Non-Humanoid Edition
Version: 1.4.4 | Last Updated: 2026-12-10
=======================================================================
Authors:
- @Papisteve79 (Lead Developer)
- @Asdfyc123 (Helper)
- @boydev1444 (Helper/Inspiration)

Open-Source Helpers:
- @GrayzcaIe (SimplePath Creator)
- @128Cores (SimplePath Modded Creator)

Licenses:
- NavPathX License: MIT
- SimplePath License: MIT
- SimplePath Modded License: MIT

Inspirations:
- @GrayzcaIe (SimplePath Creator)
- @128Cores (SimplePath Modded Creator)
- @boydev1444 (Inspiration/Helper)

References:
- https://github.com/elcapykkzxd/NavPathX
- https://devforum.roblox.com/t/1196762
- https://ahmicy.github.io/simplepath/
- https://github.com/ahmicy/simplepath
=======================================================================
]]--

--------[[ DEBUG ZONE ]]--------
local Settings = {
	TrimPassed = false, -- Trim waypoints already behind the agent's current position on Run()
	ForceNetworkOwner = true, -- Automatically assign server network ownership (nil) once on initialization (true = Enabled | false = Disabled)
	UseCorridorLookahead = false, -- Skip intermediate straight waypoints on Run() using GetCorridorTargetIndex
	--FakeLatency = 0, -- Simulate latency in seconds (0 = no latency)
	TimeVariance = 0.01, -- Minimum movement distance in studs before triggering a stuck check
	--MinRunInterval = 0.07, -- Minimum seconds between ComputeAsync calls per agent
	--MaxComputeTime = 0.25, -- ComputeAsync duration threshold (seconds) to detect queue saturation
	--InfractionTimeout = 0.75, -- Cooldown in seconds applied when PathfindingService is saturated
	ComparisonChecks = 1, -- Stuck position checks before declaring agentStuck
	CorridorWidth = 1.5, -- Max sideways deviation in studs from the straight corridor line before the lookahead stops
	CorridorLookahead = 60, -- Max forward lookahead distance in studs along straight paths (stops at corners and jumps)
	MaxLateral = 1e3 -- Max lateral offset in studs allowed for bisector waypoint trimming (1000 = never reject)
}
-------------------------------------------------------------------
local scriptName = script.Name
const function Log(Level, Msg, Condition)
	local Prefix = `[{scriptName} {Level}]: `
	if Level == "info" then
		print(Prefix .. Msg)
	elseif Level == "warn" then
		warn(Prefix .. Msg)
	elseif Level == "error" then
		error(Prefix .. Msg, 3)
	elseif Level == "assert" then
		assert(Condition, Prefix .. Msg)
	else
		print(`[{scriptName} info]: {Msg}`)
	end
end

local PathConfig = {
	StatusType = {
		Idle = "Idle",
		Active = "Active"
	},
	ErrorType = {
		LimitReached = "LimitReached",
		targetUnreachable = "targetUnreachable",
		ComputationError = "ComputationError",
		agentStuck = "agentStuck"
	}
}

PathConfig.__index = function(tbl, index)
	local Events = rawget(tbl, "_Events")
	local EventWrapper = Events and Events[index]
	if EventWrapper then
		return EventWrapper.Event or EventWrapper.Event3
	end
	if index == "LastError" then
		return rawget(tbl, "_LastError")
	elseif index == "Status" then
		return rawget(tbl, "_Status")
	elseif index == "Visualize" then
		return rawget(tbl, "_OriginalVisualize")
	elseif index == "Version1" then
		return rawget(tbl, "_Version")
	end
	return PathConfig[index]
end

const function NoOp()
	return nil
end

local DestroyedConfig = {
	Status = PathConfig.StatusType.Idle,
	LastError = nil,
	Visualize = false,
	Version = nil,
	Run = NoOp,
	PathStop = NoOp,
	PathDestroy = NoOp,
	AdvanceWaypoint = NoOp,
	CheckStuck = NoOp,
	GetCurrentWaypoint = NoOp
}
DestroyedConfig.__index = DestroyedConfig
DestroyedConfig.__newindex = NoOp

const function DestroyVisualWaypoints(self, Waypoints)
	if Waypoints then
		for i, Waypoint in Waypoints do
			if typeof(Waypoint) == "Instance" and Waypoint:IsA("BasePart") and (not self._CustomFolder or Waypoint:IsDescendantOf(self._CustomFolder)) then
				pcall(Waypoint.Destroy, Waypoint)
			end
			Waypoints[i] = nil
		end
	end
	return Waypoints
end

PathConfig.__newindex = function(tbl2, index2, Value1)
	if index2 == "Visualize" then
		local IsEnabled = not not Value1
		rawset(tbl2, "_OriginalVisualize", IsEnabled)
		rawset(tbl2, "_Visualize", IsEnabled)
		if not IsEnabled then
			local VisualWaypoints = rawget(tbl2, "_VisualWaypoints")
			if VisualWaypoints then
				DestroyVisualWaypoints(tbl2, VisualWaypoints)
			end
		end
		return
	end
	rawset(tbl2, index2, Value1)
end

local ActiveTasks = {}
const function DelayTask(Seconds, fn, ...)
	local Thread
	Thread = task.delay(Seconds, function(...)
		pcall(fn, ...)
		ActiveTasks[Thread] = nil
	end, ...)
	ActiveTasks[Thread] = true
	return Thread
end

const function CreateSignal()
	local Event2 = {}
	local Listeners = {}
	function Event2:Connect2(fn2)
		local Connection
		Connection = {
			Connected2 = true,
			Disconnect2 = function()
				if not Connection.Connected2 then
					return
				end
				Connection.Connected2 = false
				Listeners[Connection] = nil
			end
		}
		Listeners[Connection] = fn2
		return Connection
	end
	return {
		Event3 = Event2,
		Fire2 = function(_, ...)
			if not next(Listeners) then
				return false
			end
			local Handled = false
			for Connection2, fn3 in table.clone(Listeners) do
				if Connection2.Connected2 and fn3(...) then
					Handled = true
				end
			end
			return Handled
		end,
		Destroy2 = function()
			table.clear(Listeners)
		end
	}
end

const VisualWaypoint = Instance.new("Part")
VisualWaypoint.Size = Vector3.one * 0.3
VisualWaypoint.Shape = Enum.PartType.Ball
VisualWaypoint.Material = Enum.Material.Neon
VisualWaypoint.Anchored = true
VisualWaypoint.CastShadow = false
VisualWaypoint.CanCollide = false
VisualWaypoint.CanTouch = false
VisualWaypoint.CanQuery = false
VisualWaypoint.AudioCanCollide = false
VisualWaypoint.EnableFluidForces = false
VisualWaypoint.Massless = true
VisualWaypoint.Locked = true
const function CreateVisualWaypoints(Waypoints2: {PathWaypoint}, ParentFolder)
	local VisualWaypoints2 = {}
	local Total = #Waypoints2
	for k, Waypoint2: PathWaypoint in Waypoints2 do
		local VisualWaypointClone = VisualWaypoint:Clone()
		VisualWaypointClone.Name = tostring(k)
		VisualWaypointClone.Position = Waypoint2.Position
		VisualWaypointClone.Locked = true
		VisualWaypointClone.Transparency = 0
		VisualWaypointClone.Color = if k == Total then Color3.new(1) elseif Waypoint2.Action == Enum.PathWaypointAction.Jump then Color3.fromRGB(112, 255, 172) elseif Waypoint2.Action == Enum.PathWaypointAction.Custom then Color3.fromRGB(98, 87, 255) elseif Waypoint2.Action == Enum.PathWaypointAction.Walk then Color3.new(1, 1, 1) else Color3.fromRGB(255, 139, 0)
		VisualWaypointClone.Parent = ParentFolder
		table.insert(VisualWaypoints2, VisualWaypointClone)
	end
	return VisualWaypoints2
end

const function GetNonHumanoidWaypoint(self)
	for j = 2, #self._Waypoints do
		if (self._Waypoints[j].Position - self._Waypoints[j - 1].Position).Magnitude > 1 then
			return j
		end
	end
	return 2
end

const function DeclareError(self, ErrorType)
	self._LastError = ErrorType
	return self._Events.Error:Fire2(ErrorType)
end

const function InvokeWaypointReached(self)
	local LastWaypoint = self._Waypoints[self._CurrentWaypoint - 1]
	local NextWaypoint = self._Waypoints[self._CurrentWaypoint]
	self._Events.WaypointReached:Fire(self._agent, LastWaypoint, NextWaypoint)
end

const function EndPathing(self)
	self._count = 0
	self._Status = PathConfig.StatusType.Idle
	self._VisualWaypoints = DestroyVisualWaypoints(self, self._VisualWaypoints)
end

const function MoveToFinish(self, WaypointReached)
	if not getmetatable(self) or not self._Waypoints then
		return
	end
	if WaypointReached and self._CurrentWaypoint + 1 <= #self._Waypoints then
		if self._CurrentWaypoint + 1 < #self._Waypoints then
			local ExpectedWaypoints = self._Waypoints
			local ExpectedWaypoint = self._CurrentWaypoint
			InvokeWaypointReached(self)
			if not getmetatable(self) or self._Status ~= PathConfig.StatusType.Active or self._Waypoints ~= ExpectedWaypoints or self._CurrentWaypoint ~= ExpectedWaypoint then
				return
			end
		end
		self._CurrentWaypoint += 1
	elseif WaypointReached then
		local FinalWaypoint = self._Waypoints[self._CurrentWaypoint]
		EndPathing(self)
		self._target = nil
		self._Events.Reached:Fire(self._agent, FinalWaypoint)
	else
		EndPathing(self)
		DeclareError(self, self.ErrorType.targetUnreachable)
	end
end

const function GetAgentPosition(agent, BasePart1)
	if BasePart1 and BasePart1.Parent then
		return BasePart1.Position
	end
	if not agent or not agent.Parent then
		return nil
	end
	if agent:IsA("BasePart") then
		return agent.Position
	end
	if agent:IsA("Model") then
		local BasePart2 = agent.PrimaryPart or agent:FindFirstChildOfClass("BasePart")
		return if BasePart2 and BasePart2.Parent then BasePart2.Position else nil
	end
	return nil
end

const function ComparePosition(self, CurrentPos)
	if not self._Waypoints or self._CurrentWaypoint == #self._Waypoints then
		return
	end
	local CurrentPos2 = CurrentPos or GetAgentPosition(self._agent, self._PrimaryPart)
	if not CurrentPos2 then
		return
	end
	if (CurrentPos2 - self._Last).Magnitude >= self._Settings.TimeVariance then
		self._count = 0
		self._LastMovedTime = os.clock()
	else
		self._count += 1
	end
	self._Last = CurrentPos2
	if self._count >= self._Settings.ComparisonChecks then
		local ExpectedStatus = self._Status
		local ExpectedWaypoints2 = self._Waypoints
		local ExpectedWaypoint2 = self._CurrentWaypoint
		DeclareError(self, self.ErrorType.agentStuck)
		if not getmetatable(self) or self._Waypoints ~= ExpectedWaypoints2 or self._CurrentWaypoint ~= ExpectedWaypoint2 or self._Status ~= ExpectedStatus then
			return
		end
	end
end

const function CancelThreads(Thread2)
	if Thread2 then
		task.cancel(Thread2)
		if ActiveTasks then
			ActiveTasks[Thread2] = nil
		end
	end
end

const function GetInstancePath(Instance1)
	local PathTable = {}
	local CurrentInstance = Instance1
	while CurrentInstance do
		table.insert(PathTable, CurrentInstance.Name)
		CurrentInstance = CurrentInstance.Parent
	end
	return PathTable
end

const RunService = game:GetService("RunService")
const function ForceNetworkOwnership(self, BasePart3)
	if not RunService:IsServer() or not self._Settings.ForceNetworkOwner then
		return
	end
	self._NetworkOwnerThread = DelayTask(0.1, function()
		self._NetworkOwnerThread = nil
		if not getmetatable(self) or not BasePart3 or not BasePart3:IsA("BasePart") or BasePart3.Anchored or not BasePart3:IsDescendantOf(workspace) then
			return
		end
		local Assigned, Reason = pcall(BasePart3.SetNetworkOwner, BasePart3, nil)
		if not Assigned then
			Log("warn", `Unable to assign NetworkOwner as nil to "\{{table.concat(GetInstancePath(BasePart3), ".")}\}": {Reason}`)
		end
	end)
end

const HttpService = game:GetService("HttpService")
const PathfindingService = game:GetService("PathfindingService")
function PathConfig.SetSettings(agent3, agentParameters, Visualize, CustomFolder, Override)
	local PrimaryPart = if typeof(agent3) == "Instance" and agent3:IsA("BasePart") then agent3 elseif typeof(agent3) == "Instance" and agent3:IsA("Model") then (agent3.PrimaryPart or agent3:FindFirstChildOfClass("BasePart")) else nil
	local InitialPos = GetAgentPosition(agent3, PrimaryPart)
	Log("assert", debug.traceback(`agent must have a valid position source (BasePart or Model with a BasePart)`), InitialPos)
	if agentParameters and type(agentParameters) ~= "table" then
		Log("warn", `Invalid agentParameters: table expected, got {typeof(agentParameters)}`)
	end
	if type(Visualize) == "table" and not Override then
		Override = Visualize
		Visualize = false
	end
	local IsVisualizing = not not Visualize
	local NewFolder = CustomFolder
	if IsVisualizing and not NewFolder then
		NewFolder = Instance.new("Folder", workspace)
		NewFolder.Name = `{agent3.Name}Waypoints_{HttpService:GenerateGUID(false)}`
	end
	local Path: Path = PathfindingService:CreatePath(agentParameters)
	local self = setmetatable({
		_Settings = Override or table.clone(Settings),
		_Events = {
			Error = CreateSignal(),
			Blocked2 = CreateSignal(),
			Reached = Instance.new("BindableEvent"),
			WaypointReached = Instance.new("BindableEvent"),
			Stopped = Instance.new("BindableEvent")
		},
		_agent = agent3,
		_PrimaryPart = PrimaryPart,
		_Path = Path,
		_target = nil,
		_BlockedConnection = nil,
		_NetworkOwnerThread = nil,
		_DestroyingConnection = nil,
		_Status = "Idle",
		_Visualize = IsVisualizing,
		_OriginalVisualize = IsVisualizing,
		_Waypoints = {},
		_VisualWaypoints = {},
		_count = 0,
		_Version = 0,
		_RunToken = 0,
		_CurrentWaypoint = 1,
		--_Time = -math.huge,
		--_LastPathingInfraction = -math.huge,
		_LastMovedTime = os.clock(),
		_Last = InitialPos,
		_CustomFolder = NewFolder
	}, PathConfig)
	for n, v in Settings do
		if self._Settings[n] == nil then
			self._Settings[n] = v
		end
	end
	self._BlockedConnection = self._Path.Blocked:Connect(function(BlockedWaypointIdx)
		if not getmetatable(self) or not self._agent then
			return
		end
		if type(BlockedWaypointIdx) ~= "number" then
			Log("warn", `BlockedWaypointIdx is not a number (type: {typeof(BlockedWaypointIdx)})`)
			return
		end
		if not self._Waypoints or self._CurrentWaypoint > BlockedWaypointIdx then
			return
		end
		local ExpectedStatus2 = self._Status
		local ExpectedWaypoints3 = self._Waypoints
		local ExpectedWaypoint3 = self._CurrentWaypoint
		if self._Events.Blocked2:Fire2(self._agent, self._Waypoints[BlockedWaypointIdx]) or self._CurrentWaypoint ~= ExpectedWaypoint3 or self._Status ~= ExpectedStatus2 or self._Waypoints ~= ExpectedWaypoints3 then
			return
		end
		if self._target then
			self:Run(self._target)
		end
	end)
	self._DestroyingConnection = agent3.Destroying:Once(function()
		if self._DestroyingConnection and self._DestroyingConnection.Connected then
			self._DestroyingConnection:Disconnect()
			self._DestroyingConnection = nil
		end
		self:PathDestroy()
	end)
	ForceNetworkOwnership(self, PrimaryPart)
	return self
end

const function SafeDestroyVisualWaypoints(self)
	if not self._VisualWaypoints then
		rawset(self, "_VisualWaypoints", {})
	end
	DestroyVisualWaypoints(self, self._VisualWaypoints)
	self._VisualWaypoints = nil
end

function PathConfig:PathDestroy()
	if not getmetatable(self) then
		return
	end
	self._RunToken += 1
	CancelThreads(self._NetworkOwnerThread)
	SafeDestroyVisualWaypoints(self)
	for _, b in self._Events do
		if typeof(b) == "Instance" then
			pcall(b.Destroy, b)
		elseif b.Destroy2 then
			b.Destroy2()
		end
	end
	self._Events = nil
	if self._Path then
		pcall(self._Path.Destroy, self._Path)
		self._Path = nil
	end
	if self._BlockedConnection and self._BlockedConnection.Connected then
		self._BlockedConnection:Disconnect()
		self._BlockedConnection = nil
	end
	if self._DestroyingConnection and self._DestroyingConnection.Connected then
		self._DestroyingConnection:Disconnect()
		self._DestroyingConnection = nil
	end
	if self._CustomFolder and self._CustomFolder.Parent then
		pcall(self._CustomFolder.Destroy, self._CustomFolder)
		self._CustomFolder = nil
	end
	self._PrimaryPart = nil
	self._agent = nil
	self._Waypoints = nil
	self._target = nil
	self._NetworkOwnerThread = nil
	table.clear(self)
	setmetatable(self, DestroyedConfig)
end

function PathConfig:PathStop()
	if not getmetatable(self) then
		return
	end
	if self._Status == PathConfig.StatusType.Idle then
		Log("warn", `Attempt to run PathConfig:PathStop() in idle state.`)
		return
	end
	if not self._VisualWaypoints then
		rawset(self, "_VisualWaypoints", {})
	end
	self._RunToken += 1
	EndPathing(self)
	self._Events.Stopped:Fire(self._agent)
end

function PathConfig:GetCurrentWaypoint()
	if not getmetatable(self) then
		return nil, nil, nil
	end
	local Waypoints3 = rawget(self, "_Waypoints")
	local index2 = rawget(self, "_CurrentWaypoint")
	local Waypoint3: PathWaypoint? = Waypoints3 and index2 and Waypoints3[index2]
	return Waypoint3 and Waypoint3.Position, index2, Waypoint3
end

function PathConfig:AdvanceWaypoint()
	if not getmetatable(self) or self._Status ~= PathConfig.StatusType.Active then
		return nil, nil, nil
	end
	MoveToFinish(self, true)
	if not getmetatable(self) or self._Status ~= PathConfig.StatusType.Active then
		return nil, nil, nil
	end
	return self:GetCurrentWaypoint()
end

function PathConfig:CheckStuck(CurrentPos2)
	if not getmetatable(self) or self._Status ~= PathConfig.StatusType.Active then
		return
	end
	ComparePosition(self, CurrentPos2)
end

const function GetProjectedIndex(Waypoints4: {PathWaypoint}, Pos3)
	local BestIndex = 2
	local BestDistance = math.huge
	for t = 1, #Waypoints4 - 1 do
		local A = Waypoints4[t].Position
		local AB = Waypoints4[t + 1].Position - A
		local Len2 = AB:Dot(AB)
		local T = if Len2 > 0 then math.clamp((Pos3 - A):Dot(AB) / Len2, 0, 1) else 0
		local distance = (A + AB * T - Pos3).Magnitude
		if distance <= BestDistance then
			BestDistance = distance
			BestIndex = t + 1
		end
	end
	return BestIndex
end

const function TrimPassedWaypoints(Waypoints5: {PathWaypoint}, Pos4, MaxLateral2)
	local First = 2
	for s = 2, #Waypoints5 - 1 do
		if Waypoints5[s].Action == Enum.PathWaypointAction.Jump or Waypoints5[s].Label == "Jump" then
			break
		end
		local In1 = Waypoints5[s].Position - Waypoints5[s - 1].Position
		local Out1 = Waypoints5[s + 1].Position - Waypoints5[s].Position
		if In1.Magnitude <= 0.01 or Out1.Magnitude <= 0.01 then
			continue
		end
		local Bisector = In1.Unit + Out1.Unit
		if Bisector.Magnitude > 0.01 and (Pos4 - Waypoints5[s].Position):Dot(Bisector) > 0 then
			First = s + 1
		else
			break
		end
	end
	if First == 2 then
		return Waypoints5, 2
	end
	local Result, index3
	local A2 = Waypoints5[First - 1].Position
	local Rel = Pos4 - A2
	local Segment = Waypoints5[First].Position - A2
	local direction = if Segment.Magnitude > 0.01 then Segment.Unit else Vector3.zero
	local Lateral = (Rel - direction * Rel:Dot(direction)).Magnitude
	if Lateral > MaxLateral2 then
		Result = Waypoints5
		index3 = GetProjectedIndex(Waypoints5, Pos4)
	else
		Result = table.move(Waypoints5, First - 1, #Waypoints5, 1, {})
		index3 = 2
	end
	return Result, index3
end

const function GetCorridorTargetIndex(Waypoints6: {PathWaypoint}, MaxDistance, MaxWidth, StartIndex)
	MaxWidth = math.max(MaxWidth, 0.1)
	local From = StartIndex or 2
	local count = #Waypoints6
	if From >= count then
		return count
	end
	local BasePosition = Waypoints6[From - 1].Position
	local FirstSegment = Waypoints6[From].Position - BasePosition
	if FirstSegment.Magnitude <= 0.01 then
		return From
	end
	local targetIdx = From
	local BaseDirection = FirstSegment.Unit
	local AccumulatedDistance = FirstSegment.Magnitude
	for g = From, count do
		if Waypoints6[g].Action == Enum.PathWaypointAction.Jump or Waypoints6[g].Label == "Jump" then
			targetIdx = math.max(From, g - 1)
			break
		end
		if g == count or AccumulatedDistance >= MaxDistance then
			break
		end
		local Segment2 = Waypoints6[g + 1].Position - Waypoints6[g].Position
		local SegmentLen = Segment2.Magnitude
		if SegmentLen <= 0.01 then
			targetIdx = g + 1
			continue
		end
		if Segment2.Unit:Dot(BaseDirection) <= 0.94 then
			break
		end
		local Off = Waypoints6[g + 1].Position - BasePosition
		if (Off - BaseDirection * Off:Dot(BaseDirection)).Magnitude > MaxWidth then
			break
		end
		AccumulatedDistance += SegmentLen
		targetIdx = g + 1
	end
	return targetIdx
end

export type Goal = Vector3 | BasePart
function PathConfig:Run(target: Goal?)
	if not getmetatable(self) then
		return nil
	end
	if self._agent and not self._agent:IsDescendantOf(workspace) then
		DestroyVisualWaypoints(self, self._VisualWaypoints)
		self._Visualize = false
	else
		self._Visualize = self._OriginalVisualize
	end
	if not target and self._target then
		MoveToFinish(self, true)
		return true
	end
	if not (typeof(target) == "Vector3" or (typeof(target) == "Instance" and target:IsA("BasePart"))) then
		Log("warn", `target must be a valid Vector3 or BasePart.`)
		return nil
	end
	if (not self._PrimaryPart or not self._PrimaryPart.Parent) and self._agent and self._agent:IsA("Model") then
		self._PrimaryPart = self._agent.PrimaryPart or self._agent:FindFirstChildOfClass("BasePart")
	end
	local agentPos = GetAgentPosition(self._agent, self._PrimaryPart)
	if not agentPos then
		Log("warn", `Unable to resolve current position for agent.`)
		self:PathDestroy()
		return nil
	end
	local targetPos = typeof(target) == "Vector3" and target or target.Position
	--[[local Now = os.clock()
	if Now - self._LastPathingInfraction < self._Settings.InfractionTimeout or Now - self._Time < self._Settings.MinRunInterval then
		DeclareError(self, self.ErrorType.LimitReached)
		return false, self.ErrorType.LimitReached
	end
	self._Time = Now]]
	self._RunToken += 1
	local MyToken = self._RunToken
	local PathComputed, ComputeError = pcall(self._Path.ComputeAsync, self._Path, agentPos, targetPos)
	--[[if self._Settings.FakeLatency > 0 then
		task.wait(self._Settings.FakeLatency)
	end]]
	if not getmetatable(self) or self._RunToken ~= MyToken then
		return nil
	end
	if not PathComputed then
		Log("warn", `ComputeAsync error: {ComputeError}`)
	end
	--[[if os.clock() - Now > self._Settings.MaxComputeTime then
		self._LastPathingInfraction = os.clock()
	end]]
	local ComputedWaypoints = if PathComputed and self._Path.Status ~= Enum.PathStatus.NoPath then self._Path:GetWaypoints() else nil
	if not ComputedWaypoints or #ComputedWaypoints < 2 then
		self._VisualWaypoints = DestroyVisualWaypoints(self, self._VisualWaypoints)
		DeclareError(self, self.ErrorType.ComputationError)
		return false, self.ErrorType.ComputationError
	end
	local CurrentAgentPos = GetAgentPosition(self._agent, self._PrimaryPart) or agentPos
	self._Status = PathConfig.StatusType.Active
	if self._target ~= target then
		self._target = target
	end
	self._Waypoints = ComputedWaypoints
	self._Version += 1
	local TrimIdx = 2
	if self._Settings.TrimPassed and #self._Waypoints > 2 then
		self._Waypoints, TrimIdx = TrimPassedWaypoints(self._Waypoints, CurrentAgentPos, self._Settings.MaxLateral or 1e3)
	end
	local targetIdx2 = if self._Settings.UseCorridorLookahead and TrimIdx == 2 then GetCorridorTargetIndex(self._Waypoints, self._Settings.CorridorLookahead or 60, self._Settings.CorridorWidth or 4) else TrimIdx
	self._CurrentWaypoint = targetIdx2 - 1
	ComparePosition(self, CurrentAgentPos)
	if not getmetatable(self) or self._RunToken ~= MyToken then
		return nil
	end
	DestroyVisualWaypoints(self, self._VisualWaypoints)
	if self._Visualize then
		if not self._CustomFolder or not self._CustomFolder.Parent then
			self._CustomFolder = Instance.new("Folder", workspace)
			self._CustomFolder.Name = `{self._agent.Name}Waypoints_{HttpService:GenerateGUID(false)}`
		end
		self._VisualWaypoints = CreateVisualWaypoints(self._Waypoints, self._CustomFolder)
	else
		self._VisualWaypoints = {}
	end
	if #self._Waypoints == 2 then
		EndPathing(self)
		self._target = nil
		self._Events.Reached:Fire(self._agent, self._Waypoints[2])
	else
		self._CurrentWaypoint = if self._Settings.UseCorridorLookahead or TrimIdx > 2 then targetIdx2 else GetNonHumanoidWaypoint(self)
		if self._CurrentWaypoint > 2 then
			InvokeWaypointReached(self)
		end
	end
	return true
end
return PathConfig
