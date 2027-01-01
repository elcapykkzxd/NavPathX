--[[
=======================================================================
NavPathX Smart AI Navigation System Module - Standard Edition
Version: 1.5.5 | Last Updated: 2027-01-01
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
	CanJump = true, -- Enable/Disable NPC jumping (true = Enabled | false = Disabled)
	UseEarlyAdvance = true, -- Advance past a vertex the bot already overshot instead of waiting for MoveToFinished (true = Enabled | false = Disabled)
	ForceNetworkOwner = true, -- Automatically assign server network ownership (nil) once on initialization (true = Enabled | false = Disabled)
	--FakeLatency = 0, -- Simulate latency in seconds (0 = no latency)
	TimeVariance = 0.01, -- Minimum movement distance in studs before triggering a stuck check
	--MinRunInterval = 0.07, -- Minimum seconds between ComputeAsync calls per agent
	--MaxComputeTime = 0.25, -- ComputeAsync duration threshold (seconds) to detect queue saturation
	--InfractionTimeout = 0.75, -- Cooldown in seconds applied when PathfindingService is saturated
	ComparisonChecks = 1, -- Stuck position checks before triggering jump
	CorridorWidth = 1.5, -- Max sideways deviation in studs from the straight corridor line before the lookahead stops
	CorridorLookahead = 120, -- Max forward lookahead distance in studs along straight paths (stops at corners and jumps)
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
		if not Condition then
			error(Prefix .. Msg, 3)
		end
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
		TargetUnreachable = "TargetUnreachable",
		ComputationError = "ComputationError",
		AgentStuck = "AgentStuck"
	}
}

PathConfig.__index = function(tbl, index)
	if index == "Stopped" and not rawget(tbl, "_Humanoid") then
		Log("error", `Attempt to use PathConfig.Stopped on a non-humanoid.`)
	end
	local Events = rawget(tbl, "_Events")
	local EventWrapper = Events and Events[index]
	if EventWrapper then
		return EventWrapper.Event
	end
	if index == "LastError" then
		return rawget(tbl, "_LastError")
	elseif index == "Status" then
		return rawget(tbl, "_Status")
	elseif index == "Visualize" then
		return rawget(tbl, "_OriginalVisualize")
	elseif index == "IsPartialPath" then
		return rawget(tbl, "_IsPartialPath")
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
	IsPartialPath = false,
	Run = NoOp,
	Stop = NoOp,
	Destroy = NoOp,
	Jump = NoOp,
	Unstuck = NoOp,
	GetCurrentWaypoint = NoOp
}
DestroyedConfig.__index = DestroyedConfig
DestroyedConfig.__newindex = NoOp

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

local Terrain = workspace.Terrain
const function CreateVisualPoint(Color1, Pos, Radius)
	local Adornment = Instance.new("SphereHandleAdornment")
	Adornment.Adornee = Terrain
	Adornment.AlwaysOnTop = true
	Adornment.Color3 = Color1
	Adornment.Radius = Radius or 0.15
	Adornment.CFrame = CFrame.new(Pos)
	Adornment.Parent = Terrain
	return Adornment
end

const function DestroyVisualWaypoints(Waypoints)
	if Waypoints then
		for i, Waypoint in Waypoints do
			if typeof(Waypoint) == "Instance" then
				pcall(Waypoint.Destroy, Waypoint)
			end
			Waypoints[i] = nil
		end
	end
	return Waypoints
end

const function ClearJumpMarkers(self)
	if not self._JumpMarkers then
		return
	end
	for Marker in self._JumpMarkers do
		if Marker and Marker.Parent then
			pcall(Marker.Destroy, Marker)
		end
	end
	table.clear(self._JumpMarkers)
	self._JumpMarkers = nil
end

PathConfig.__newindex = function(tbl2, index2, Value1)
	if index2 == "Visualize" then
		local IsEnabled = not not Value1
		rawset(tbl2, "_OriginalVisualize", IsEnabled)
		rawset(tbl2, "_Visualize", IsEnabled)
		if not IsEnabled then
			local VisualWaypoints = rawget(tbl2, "_VisualWaypoints")
			if VisualWaypoints then
				DestroyVisualWaypoints(VisualWaypoints)
			end
			ClearJumpMarkers(tbl2)
		end
		return
	end
	rawset(tbl2, index2, Value1)
end

const function CreateSignal(Async)
	local WaitEvent
	local Destroyed = false
	local Event2 = {}
	local Listeners = {}
	function Event2:Connect(fn2)
		if Destroyed then
			return {
				Connected = false,
				Disconnect = NoOp
			}
		end
		local Connection
		Connection = {
			Connected = true,
			Disconnect = function()
				if Destroyed or not Connection.Connected then
					return
				end
				Connection.Connected = false
				Listeners[Connection] = nil
			end
		}
		Listeners[Connection] = fn2
		return Connection
	end
	function Event2:Once(fn2)
		local Connection2
		Connection2 = Event2:Connect(function(...)
			if Connection2 and Connection2.Connected then
				Connection2:Disconnect()
				Connection2 = nil
			end
			return fn2(...)
		end)
		return Connection2
	end
	function Event2:Wait()
		if Destroyed then
			return nil
		end
		local EventObj = WaitEvent
		if not EventObj then
			EventObj = Instance.new("BindableEvent")
			WaitEvent = EventObj
		end
		return EventObj.Event:Wait()
	end
	return {
		Event = Event2,
		Fire = function(_, ...)
			if Destroyed or (not next(Listeners) and not WaitEvent) then
				return false
			end
			if Async then
				local EventObj2 = WaitEvent
				if EventObj2 then
					EventObj2:Fire(...)
				end
				if not Destroyed and next(Listeners) then
					for Connection3, fn3 in table.clone(Listeners) do
						if not Destroyed and Connection3.Connected then
							task.spawn(fn3, ...)
						end
					end
				end
				return false
			end
			local Handled = false
			if next(Listeners) then
				for Connection4, fn4 in table.clone(Listeners) do
					if not Destroyed and Connection4.Connected and fn4(...) then
						Handled = true
					end
				end
			end
			local EventObj = WaitEvent
			if not Destroyed and EventObj then
				EventObj:Fire(...)
			end
			return Handled
		end,
		Destroy = function()
			if Destroyed then
				return
			end
			Destroyed = true
			for Connection in Listeners do
				Connection.Connected = false
			end
			table.clear(Listeners)
			if WaitEvent then
				pcall(WaitEvent.Destroy, WaitEvent)
				WaitEvent = nil
			end
		end
	}
end

const function CreateVisualWaypoints(Waypoints2: {PathWaypoint})
	local VisualWaypoints2 = {}
	local Total = #Waypoints2
	for k, Waypoint2: PathWaypoint in Waypoints2 do
		local Color2 = if k == Total then Color3.new(1) elseif Waypoint2.Action == Enum.PathWaypointAction.Jump then Color3.fromRGB(112, 255, 172) elseif Waypoint2.Action == Enum.PathWaypointAction.Custom then Color3.fromRGB(98, 87, 255) elseif Waypoint2.Action == Enum.PathWaypointAction.Walk then Color3.new(1, 1, 1) else Color3.fromRGB(255, 139, 0)
		table.insert(VisualWaypoints2, CreateVisualPoint(Color2, Waypoint2.Position, 0.15))
	end
	return VisualWaypoints2
end

const function CreateJumpMarker(self, Pos2)
	if not self._Visualize then
		return
	end
	if not self._JumpMarkers then
		self._JumpMarkers = {}
	end
	local Marker2 = CreateVisualPoint(Color3.new(1, 1), Pos2, 0.35)
	self._JumpMarkers[Marker2] = true
	DelayTask(5, function()
		if self._JumpMarkers then
			self._JumpMarkers[Marker2] = nil
		end
		if Marker2 and Marker2.Parent then
			pcall(Marker2.Destroy, Marker2)
			Marker2 = nil
		end
	end)
end

const function GetNonHumanoidWaypoint(self)
	for j = 2, #self._Waypoints do
		if (self._Waypoints[j].Position - self._Waypoints[j - 1].Position).Magnitude > 1 then
			return j
		end
	end
	return 2
end

const function DisconnectMoveConnection(self)
	if not getmetatable(self) then
		return
	end
	if self._MoveConnection and self._MoveConnection.Connected then
		self._MoveConnection:Disconnect()
		self._MoveConnection = nil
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

const function JumpTo(self, JumpGoal)
	if not self._PrimaryPart or not self._PrimaryPart.Parent then
		return
	end
	local CurrentPos = self._PrimaryPart.Position
	local VerticalDist = math.max(JumpGoal.Y - CurrentPos.Y, 0.1)
	local RawJumpPower = math.sqrt(2 * workspace.Gravity * VerticalDist)
	local VerticalTime = (RawJumpPower / workspace.Gravity) * 2
	local HorizontalDist = Vector3.new(JumpGoal.X - CurrentPos.X, 0, JumpGoal.Z - CurrentPos.Z).Magnitude
	local HorizontalTime = math.min(HorizontalDist, 25) / math.max(self._Humanoid.WalkSpeed, 1)
	local SpeedCompensation = math.max(HorizontalTime / VerticalTime, 1)
	local PredictedJumpPower = math.clamp(RawJumpPower * SpeedCompensation, 25, 220)
	local JumpDelay = math.clamp(math.max((PredictedJumpPower / workspace.Gravity) * 2, math.min(HorizontalDist, 25) / math.max(self._Humanoid.WalkSpeed, 1)) + 0.3, 0.5, 3)
	if not self._IsJumping then
		self._LastJumpPower = self._Humanoid.JumpPower
		self._LastUseJumpPower = self._Humanoid.UseJumpPower
	end
	local PreJumpPower = self._LastJumpPower
	local PreUseJumpPower = self._LastUseJumpPower
	const function EndJump()
		self._IsJumping = false
		self._JumpThread = nil
		if self._Humanoid then
			self._Humanoid.JumpPower = PreJumpPower
			self._Humanoid.UseJumpPower = PreUseJumpPower
		end
	end
	self._IsJumping = true
	self._Humanoid.UseJumpPower = true
	self._Humanoid.JumpPower = PredictedJumpPower + 10
	self._Humanoid.Jump = true
	CreateJumpMarker(self, CurrentPos)
	CancelThreads(self._JumpThread)
	self._JumpThread = nil
	self._JumpThread = DelayTask(JumpDelay, function()
		const State = self._Humanoid:GetState()
		if State == Enum.HumanoidStateType.Jumping or State == Enum.HumanoidStateType.Freefall then
			self._JumpThread = DelayTask(0.5, EndJump)
		else
			EndJump()
		end
	end)
end

const function SetJumpState(self, targetWaypoint)
	if not self._PrimaryPart or not self._PrimaryPart.Parent then
		return
	end
	const State2 = self._Humanoid:GetState()
	if State2 == Enum.HumanoidStateType.Jumping or State2 == Enum.HumanoidStateType.Freefall then
		return
	end
	local Point = self._Waypoints[targetWaypoint]
	local raycastResult = Point and workspace:Raycast(Point.Position, Vector3.new(0, -10, 0), self._RaycastParams)
	if not Point or (raycastResult and raycastResult.Material == Enum.Material.Water) then
		self._Humanoid.Jump = true
		CreateJumpMarker(self, self._PrimaryPart.Position)
		return
	end
	JumpTo(self, Point.Position)
end

const function MoveAgent(self)
	if self._Settings.CanJump and (self._Waypoints[self._CurrentWaypoint].Action == Enum.PathWaypointAction.Jump or self._Waypoints[self._CurrentWaypoint].Label == "Jump" or not self._target) then
		self:Jump()
	end
	self._Humanoid:MoveTo(self._Waypoints[self._CurrentWaypoint].Position)
end

const function DeclareError(self, ErrorType)
	self._LastError = ErrorType
	return self._Events.Error:Fire(ErrorType)
end

const function InvokeWaypointReached(self)
	local LastWaypoint = self._Waypoints[self._CurrentWaypoint - 1]
	local NextWaypoint = self._Waypoints[self._CurrentWaypoint]
	self._Events.WaypointReached:Fire(self._agent, LastWaypoint, NextWaypoint)
end

const function EndPathing(self)
	DisconnectMoveConnection(self)
	self._count = 0
	self._Status = PathConfig.StatusType.Idle
	self._VisualWaypoints = DestroyVisualWaypoints(self._VisualWaypoints)
end

const function GetCorridorTargetIndex(Waypoints3: {PathWaypoint}, MaxDistance, MaxWidth, StartIndex)
	MaxWidth = math.max(MaxWidth, 0.1)
	local From = StartIndex or 2
	local count = #Waypoints3
	if From >= count then
		return count
	end
	local BasePosition = Waypoints3[From - 1].Position
	local FirstSegment = Waypoints3[From].Position - BasePosition
	if FirstSegment.Magnitude <= 0.01 then
		return From
	end
	local targetIdx = From
	local BaseDirection = FirstSegment.Unit
	local AccumulatedDistance = FirstSegment.Magnitude
	for n = From, count do
		if Waypoints3[n].Action == Enum.PathWaypointAction.Jump or Waypoints3[n].Label == "Jump" then
			targetIdx = math.max(From, n - 1)
			break
		end
		if n == count or AccumulatedDistance >= MaxDistance then
			break
		end
		local Segment = Waypoints3[n + 1].Position - Waypoints3[n].Position
		local SegmentLen = Segment.Magnitude
		if SegmentLen <= 0.01 then
			targetIdx = n + 1
			continue
		end
		if Segment.Unit:Dot(BaseDirection) <= 0.94 then
			break
		end
		local Off = Waypoints3[n + 1].Position - BasePosition
		if (Off - BaseDirection * Off:Dot(BaseDirection)).Magnitude > MaxWidth then
			break
		end
		AccumulatedDistance += SegmentLen
		targetIdx = n + 1
	end
	return targetIdx
end

const function MoveToFinish(self, WaypointReached, SkipLookahead)
	if not getmetatable(self) or not self._Waypoints then
		return
	end
	if not self._Humanoid then
		if WaypointReached and self._CurrentWaypoint + 1 <= #self._Waypoints then
			local ExpectedWaypoints = self._Waypoints
			InvokeWaypointReached(self)
			if not getmetatable(self) or not self._Waypoints or self._Waypoints ~= ExpectedWaypoints then
				return
			end
			self._CurrentWaypoint += 1
		elseif WaypointReached then
			self._target = nil
			self._VisualWaypoints = DestroyVisualWaypoints(self._VisualWaypoints)
			self._Events.Reached:Fire(self._agent, self._Waypoints[self._CurrentWaypoint], self._IsPartialPath)
		else
			self._IsPartialPath = false
			self._target = nil
			self._VisualWaypoints = DestroyVisualWaypoints(self._VisualWaypoints)
			DeclareError(self, self.ErrorType.TargetUnreachable)
		end
		return
	end
	if WaypointReached and self._CurrentWaypoint + 1 <= #self._Waypoints then
		local MaxLookahead = math.min(self._Settings.CorridorLookahead or 120, math.max(self._Humanoid.WalkSpeed, 1) * 4)
		local NextIndex = if not SkipLookahead and self._Settings.UseEarlyAdvance and self._CurrentWaypoint + 1 < #self._Waypoints then GetCorridorTargetIndex(self._Waypoints, MaxLookahead, self._Settings.CorridorWidth or 1.5, self._CurrentWaypoint + 1) else self._CurrentWaypoint + 1
		local ExpectedWaypoints2 = self._Waypoints
		local ExpectedWaypoint = self._CurrentWaypoint
		if NextIndex < #self._Waypoints then
			InvokeWaypointReached(self)
			if not getmetatable(self) or not self._Humanoid or self._Status ~= PathConfig.StatusType.Active or self._Waypoints ~= ExpectedWaypoints2 or self._CurrentWaypoint ~= ExpectedWaypoint then
				return
			end
		end
		self._CurrentWaypoint = NextIndex
		MoveAgent(self)
	elseif WaypointReached then
		EndPathing(self)
		self._Events.Reached:Fire(self._agent, self._Waypoints[self._CurrentWaypoint], self._IsPartialPath)
	else
		self._IsPartialPath = false
		EndPathing(self)
		DeclareError(self, self.ErrorType.TargetUnreachable)
	end
end

const function ComparePosition(self, CurrentPos2, targetWaypointIndex)
	local FinalWaypoint = self._Waypoints[#self._Waypoints]
	local CurrentPos3 = CurrentPos2 or self._PrimaryPart.Position
	if self._CurrentWaypoint == #self._Waypoints or (FinalWaypoint and (CurrentPos3 - FinalWaypoint.Position).Magnitude <= 3) then
		self._count = 0
		self._Last = CurrentPos3
		return
	end
	if (CurrentPos3 - self._Last).Magnitude >= self._Settings.TimeVariance then
		self._count = 0
		self._LastMovedTime = os.clock()
	elseif os.clock() - (self._LastMovedTime or 0) >= 0.25 then
		self._count += 1
	end
	self._Last = CurrentPos3
	if self._count >= self._Settings.ComparisonChecks then
		local ExpectedStatus = self._Status
		local ExpectedWaypoints3 = self._Waypoints
		local ExpectedWaypoint2 = self._CurrentWaypoint
		local Handled2 = DeclareError(self, self.ErrorType.AgentStuck)
		if not getmetatable(self) or not self._Humanoid or self._Waypoints ~= ExpectedWaypoints3 or self._CurrentWaypoint ~= ExpectedWaypoint2 or self._Status ~= ExpectedStatus then
			return
		end
		if not Handled2 and self._Settings.CanJump then
			self:Jump(targetWaypointIndex)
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
const function ForceNetworkOwnership(self, BasePart1)
	if not RunService:IsServer() or not self._Settings.ForceNetworkOwner then
		return
	end
	self._NetworkOwnerThread = DelayTask(0.1, function()
		self._NetworkOwnerThread = nil
		if not getmetatable(self) or not BasePart1 or not BasePart1:IsA("BasePart") or BasePart1.Anchored or not BasePart1:IsDescendantOf(workspace) then
			return
		end
		local Assigned, Reason = pcall(BasePart1.SetNetworkOwner, BasePart1, nil)
		if not Assigned then
			Log("warn", `Unable to assign NetworkOwner as nil to "\{{table.concat(GetInstancePath(BasePart1), ".")}\}": {Reason}`)
		end
	end)
end

const PathfindingService = game:GetService("PathfindingService")
function PathConfig.new(agent, agentParameters, Visualize, Override)
	Log("assert", `agent must be a Model or BasePart`, typeof(agent) == "Instance" and (agent:IsA("Model") or agent:IsA("BasePart")))
	local Humanoid = if agent:IsA("Model") then agent:FindFirstChildOfClass("Humanoid") else nil
	local PrimaryPart = if agent:IsA("BasePart") then agent else (agent.PrimaryPart or (Humanoid and Humanoid.RootPart) or agent:FindFirstChild("HumanoidRootPart") or agent:FindFirstChildOfClass("BasePart"))
	Log("assert", `agent must have a valid PrimaryPart or BasePart`, PrimaryPart)
	if Humanoid then
		const State3 = Humanoid:GetState()
		if State3 == Enum.HumanoidStateType.Dead then
			Log("warn", `Humanoid is dead. (State: {State3.Name})`)
			return nil
		end
	end
	if agentParameters and type(agentParameters) ~= "table" then
		Log("warn", `Invalid agentParameters: table expected, got {typeof(agentParameters)}`)
	end
	if type(Visualize) == "table" and not Override then
		Override = Visualize
		Visualize = false
	end
	local Path: Path = PathfindingService:CreatePath(agentParameters)
	local self = setmetatable({
		_Settings = Override or table.clone(Settings),
		_Events = {
			Error = CreateSignal(),
			Blocked = CreateSignal(),
			Unblocked = CreateSignal(true),
			Reached = CreateSignal(true),
			WaypointReached = CreateSignal(true),
			Stopped = CreateSignal(true)
		},
		_agent = agent,
		_Humanoid = Humanoid,
		_PrimaryPart = PrimaryPart,
		_Path = Path,
		_target = nil,
		_JumpThread = nil,
		_JumpMarkers = nil,
		_RaycastParams = nil,
		_MoveConnection = nil,
		_DeathConnection = nil,
		_BlockedConnection = nil,
		_UnblockedConnection = nil,
		_NetworkOwnerThread = nil,
		_DestroyingConnection = nil,
		_Status = "Idle",
		_IsJumping = false,
		_IsPartialPath = false,
		_Visualize = Visualize or false,
		_OriginalVisualize = Visualize or false,
		_Waypoints = {},
		_VisualWaypoints = {},
		_count = 0,
		_RunToken = 0,
		_StopToken = 0,
		_AppliedToken = 0,
		_TrimOffset = 0,
		_CurrentWaypoint = 1,
		--_Time = -math.huge,
		--_LastPathingInfraction = -math.huge,
		_LastMovedTime = os.clock(),
		_Last = Vector3.new(),
		_LastJumpPower = if Humanoid then Humanoid.JumpPower else 0
	}, PathConfig)
	for b, v in Settings do
		if self._Settings[b] == nil then
			self._Settings[b] = v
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
		local AdjustedIdx = BlockedWaypointIdx - (self._TrimOffset or 0)
		if (self._Humanoid and self._Status ~= PathConfig.StatusType.Active) or not self._Waypoints or AdjustedIdx <= 1 or AdjustedIdx > #self._Waypoints or self._CurrentWaypoint > AdjustedIdx then
			return
		end
		local ExpectedStatus2 = self._Status
		local ExpectedWaypoints4 = self._Waypoints
		local ExpectedWaypoint3 = self._CurrentWaypoint
		if self._Events.Blocked:Fire(self._agent, self._Waypoints[AdjustedIdx]) or self._CurrentWaypoint ~= ExpectedWaypoint3 or self._Status ~= ExpectedStatus2 or self._Waypoints ~= ExpectedWaypoints4 or self._IsJumping then
			return
		end
		if not self._Humanoid then
			if self._target then
				self:Run(self._target)
			end
			return
		end
		if self._Settings.CanJump and os.clock() - (self._LastMovedTime or 0) > 0.5 then
			self:Jump()
			const State4 = self._Humanoid:GetState()
			if State4 ~= Enum.HumanoidStateType.Jumping and State4 ~= Enum.HumanoidStateType.Freefall then
				self:Run(self._target)
			end
		end
	end)
	self._UnblockedConnection = self._Path.Unblocked:Connect(function(UnblockedWaypointIdx)
		if not getmetatable(self) or not self._agent then
			return
		end
		if type(UnblockedWaypointIdx) ~= "number" then
			Log("warn", `UnblockedWaypointIdx is not a number (type: {typeof(UnblockedWaypointIdx)})`)
			return
		end
		local AdjustedIdx2 = UnblockedWaypointIdx - (self._TrimOffset or 0)
		if (self._Humanoid and self._Status ~= PathConfig.StatusType.Active) or not self._Waypoints or AdjustedIdx2 <= 1 or AdjustedIdx2 > #self._Waypoints or self._CurrentWaypoint > AdjustedIdx2 then
			return
		end
		self._Events.Unblocked:Fire(self._agent, self._Waypoints[AdjustedIdx2], AdjustedIdx2)
	end)
	if Humanoid then
		self._DeathConnection = Humanoid.Died:Once(function()
			if self._DeathConnection and self._DeathConnection.Connected then
				self._DeathConnection:Disconnect()
				self._DeathConnection = nil
			end
			if self._Visualize and self._VisualWaypoints then
				task.wait(0.05)
				DestroyVisualWaypoints(self._VisualWaypoints)
			end
			self:Destroy()
		end)
	end
	self._DestroyingConnection = agent.Destroying:Once(function()
		if self._DestroyingConnection and self._DestroyingConnection.Connected then
			self._DestroyingConnection:Disconnect()
			self._DestroyingConnection = nil
		end
		self:Destroy()
	end)
	local raycastParams = RaycastParams.new()
	raycastParams.IgnoreWater = false
	raycastParams.RespectCanCollide = true
	raycastParams.FilterType = Enum.RaycastFilterType.Exclude
	raycastParams:AddToFilter(agent)
	self._RaycastParams = raycastParams
	ForceNetworkOwnership(self, PrimaryPart)
	return self
end

function PathConfig:Jump(targetWaypointIndex2)
	if not getmetatable(self) or not self._Humanoid then
		return
	end
	SetJumpState(self, targetWaypointIndex2 or self._CurrentWaypoint)
end

const function SafeDestroyVisualWaypoints(self)
	if not self._VisualWaypoints then
		rawset(self, "_VisualWaypoints", {})
	end
	DestroyVisualWaypoints(self._VisualWaypoints)
	self._VisualWaypoints = nil
end

function PathConfig:Destroy()
	if not getmetatable(self) then
		return
	end
	self._StopToken += 1
	DisconnectMoveConnection(self)
	CancelThreads(self._JumpThread)
	CancelThreads(self._NetworkOwnerThread)
	SafeDestroyVisualWaypoints(self)
	ClearJumpMarkers(self)
	for _, t in self._Events do
		if t.Destroy then
			t.Destroy()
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
	if self._UnblockedConnection and self._UnblockedConnection.Connected then
		self._UnblockedConnection:Disconnect()
		self._UnblockedConnection = nil
	end
	if self._DeathConnection and self._DeathConnection.Connected then
		self._DeathConnection:Disconnect()
		self._DeathConnection = nil
	end
	if self._DestroyingConnection and self._DestroyingConnection.Connected then
		self._DestroyingConnection:Disconnect()
		self._DestroyingConnection = nil
	end
	self._JumpThread = nil
	self._IsJumping = false
	self._Humanoid = nil
	self._PrimaryPart = nil
	self._agent = nil
	self._Waypoints = nil
	self._target = nil
	self._NetworkOwnerThread = nil
	table.clear(self)
	setmetatable(self, DestroyedConfig)
end

function PathConfig:Stop()
	if not getmetatable(self) then
		return
	end
	if not self._Humanoid then
		Log("error", `Attempt to call PathConfig:Stop() on a non-humanoid.`)
		return
	end
	if self._Status == PathConfig.StatusType.Idle then
		Log("warn", `Attempt to run PathConfig:Stop() in idle state.`)
		return
	end
	if not self._VisualWaypoints then
		rawset(self, "_VisualWaypoints", {})
	end
	self._StopToken += 1
	self._target = nil
	self._IsPartialPath = false
	EndPathing(self)
	self._Events.Stopped:Fire(self._agent)
end

function PathConfig:GetCurrentWaypoint()
	if not getmetatable(self) then
		return nil, nil
	end
	local Waypoints4 = rawget(self, "_Waypoints")
	local index2 = rawget(self, "_CurrentWaypoint")
	local Waypoint3: PathWaypoint? = Waypoints4 and index2 and Waypoints4[index2]
	return Waypoint3 and Waypoint3.Position, index2
end

function PathConfig:Unstuck()
	if not getmetatable(self) or not self._Humanoid or not self._PrimaryPart or not self._PrimaryPart.Parent then
		return
	end
	self._Humanoid:MoveTo(self._PrimaryPart.Position + self._PrimaryPart.CFrame.LookVector * 5)
	self:Jump()
end

const function GetAgentPosition(agent2, BasePart2, Humanoid2)
	if BasePart2 and BasePart2.Parent then
		return BasePart2.Position
	end
	if not agent2 or not agent2.Parent then
		return nil
	end
	if agent2:IsA("BasePart") then
		return agent2.Position
	end
	if agent2:IsA("Model") then
		local BasePart3 = agent2.PrimaryPart or (Humanoid2 and Humanoid2.RootPart) or agent2:FindFirstChild("HumanoidRootPart") or agent2:FindFirstChildOfClass("BasePart")
		return if BasePart3 and BasePart3.Parent then BasePart3.Position else nil
	end
	return nil
end

const function GetProjectedIndex(Waypoints5: {PathWaypoint}, Pos3)
	local BestIndex = 2
	local BestDistance = math.huge
	for s = 1, #Waypoints5 - 1 do
		local A = Waypoints5[s].Position
		local AB = Waypoints5[s + 1].Position - A
		local Len2 = AB:Dot(AB)
		local T = if Len2 > 0 then math.clamp((Pos3 - A):Dot(AB) / Len2, 0, 1) else 0
		local distance = (A + AB * T - Pos3).Magnitude
		if distance <= BestDistance then
			BestDistance = distance
			BestIndex = s + 1
		end
	end
	return BestIndex
end

const function TrimPassedWaypoints(Waypoints6: {PathWaypoint}, Pos4, MaxLateral2)
	local First = 2
	for g = 2, #Waypoints6 - 1 do
		if Waypoints6[g].Action == Enum.PathWaypointAction.Jump or Waypoints6[g].Label == "Jump" then
			break
		end
		local In1 = Waypoints6[g].Position - Waypoints6[g - 1].Position
		local Out1 = Waypoints6[g + 1].Position - Waypoints6[g].Position
		if In1.Magnitude <= 0.01 or Out1.Magnitude <= 0.01 then
			continue
		end
		local Bisector = In1.Unit + Out1.Unit
		if Bisector.Magnitude > 0.01 and (Pos4 - Waypoints6[g].Position):Dot(Bisector) > 0 then
			First = g + 1
		else
			break
		end
	end
	if First == 2 then
		return Waypoints6, 2, 0
	end
	local Result, index3, TrimOffset
	local A2 = Waypoints6[First - 1].Position
	local Rel = Pos4 - A2
	local Segment2 = Waypoints6[First].Position - A2
	local direction = if Segment2.Magnitude > 0.01 then Segment2.Unit else Vector3.zero
	local Lateral = (Rel - direction * Rel:Dot(direction)).Magnitude
	if Lateral > MaxLateral2 then
		Result = Waypoints6
		index3 = GetProjectedIndex(Waypoints6, Pos4)
		TrimOffset = 0
	else
		Result = table.move(Waypoints6, First - 1, #Waypoints6, 1, {})
		index3 = 2
		TrimOffset = First - 2
	end
	return Result, index3, TrimOffset
end

export type Goal = Vector3 | BasePart
function PathConfig:Run(target: Goal?)
	if not getmetatable(self) then
		return nil
	end
	if self._agent and not self._agent:IsDescendantOf(workspace) then
		DestroyVisualWaypoints(self._VisualWaypoints)
		self._Visualize = false
	else
		self._Visualize = self._OriginalVisualize
	end
	if not target and not self._Humanoid and self._target then
		MoveToFinish(self, true)
		return true
	end
	if not (typeof(target) == "Vector3" or (typeof(target) == "Instance" and target:IsA("BasePart"))) then
		Log("warn", `target must be a valid Vector3 or BasePart.`)
		return nil
	end
	if self._Humanoid and (self._Humanoid.Health <= 0 or self._Humanoid:GetState() == Enum.HumanoidStateType.Dead) then
		self:Destroy()
		return nil
	end
	if (not self._PrimaryPart or not self._PrimaryPart.Parent) and self._agent and self._agent:IsA("Model") then
		self._PrimaryPart = self._agent.PrimaryPart or (self._Humanoid and self._Humanoid.RootPart) or self._agent:FindFirstChild("HumanoidRootPart") or self._agent:FindFirstChildOfClass("BasePart")
	end
	local agentPos = GetAgentPosition(self._agent, self._PrimaryPart, self._Humanoid)
	if not agentPos then
		Log("warn", `Unable to resolve current position for agent.`)
		self:Destroy()
		return nil
	end
	local targetPos = typeof(target) == "Vector3" and target or target.Position
	if self._Humanoid then
		const State5 = self._Humanoid:GetState()
		if State5 == Enum.HumanoidStateType.Jumping or State5 == Enum.HumanoidStateType.Freefall then
			local raycastResult2 = workspace:Raycast(agentPos, Vector3.new(0, -10, 0), self._RaycastParams)
			if (not raycastResult2 or raycastResult2.Distance > 10) and agentPos.Y > targetPos.Y + 10 then
				self._StopToken += 1
				self._VisualWaypoints = DestroyVisualWaypoints(self._VisualWaypoints)
				self._Humanoid:MoveTo(targetPos)
				return true
			end
			if State5 == Enum.HumanoidStateType.Freefall then
				self._StopToken += 1
				self._VisualWaypoints = DestroyVisualWaypoints(self._VisualWaypoints)
				return true
			end
		end
	end
	--[[local Now2 = os.clock()
	if Now2 - self._LastPathingInfraction < self._Settings.InfractionTimeout or Now2 - self._Time < self._Settings.MinRunInterval then
		DeclareError(self, self.ErrorType.LimitReached)
		return false, self.ErrorType.LimitReached
	end
	self._Time = Now2]]
	self._RunToken += 1
	local MyToken = self._RunToken
	local MyStopToken = self._StopToken
	local PathComputed, ComputeError = pcall(self._Path.ComputeAsync, self._Path, agentPos, targetPos)
	--[[if self._Settings.FakeLatency > 0 then
		task.wait(self._Settings.FakeLatency)
	end]]
	if not getmetatable(self) or self._StopToken ~= MyStopToken or MyToken < self._AppliedToken then
		return nil
	end
	self._AppliedToken = MyToken
	if not PathComputed then
		Log("warn", `ComputeAsync error: {ComputeError}`)
	end
	--[[if os.clock() - Now2 > self._Settings.MaxComputeTime then
		self._LastPathingInfraction = os.clock()
	end]]
	local PathStatus = if PathComputed then self._Path.Status else nil
	local ComputedWaypoints = if PathStatus and PathStatus ~= Enum.PathStatus.NoPath then self._Path:GetWaypoints() else nil
	if not ComputedWaypoints or #ComputedWaypoints < 2 then
		self._IsPartialPath = false
		self._VisualWaypoints = DestroyVisualWaypoints(self._VisualWaypoints)
		DeclareError(self, self.ErrorType.ComputationError)
		return false, self.ErrorType.ComputationError
	end
	if self._Humanoid and self._Humanoid:GetState() == Enum.HumanoidStateType.Freefall then
		self._StopToken += 1
		self._VisualWaypoints = DestroyVisualWaypoints(self._VisualWaypoints)
		return true
	end
	local CurrentAgentPos = GetAgentPosition(self._agent, self._PrimaryPart, self._Humanoid) or agentPos
	local WasActive = self._Status == PathConfig.StatusType.Active
	local IsNewTarget = self._target ~= target
	if IsNewTarget then
		self._target = target
	end
	self._Waypoints = ComputedWaypoints
	self._TrimOffset = 0
	self._IsPartialPath = PathStatus == Enum.PathStatus.ClosestNoPath
	if self._Humanoid then
		local GoalWaypoint = self._Waypoints[#self._Waypoints]
		local HorizontalGoalDistance = if GoalWaypoint then Vector3.new(CurrentAgentPos.X - GoalWaypoint.Position.X, 0, CurrentAgentPos.Z - GoalWaypoint.Position.Z).Magnitude else math.huge
		local VerticalGoalDistance = if GoalWaypoint then math.abs(CurrentAgentPos.Y - GoalWaypoint.Position.Y) else math.huge
		if HorizontalGoalDistance <= 3 and VerticalGoalDistance <= 6 then
			EndPathing(self)
			if WasActive or IsNewTarget then
				self._Events.Reached:Fire(self._agent, GoalWaypoint, self._IsPartialPath)
			end
			return true
		end
	end
	self._Status = if self._Humanoid then PathConfig.StatusType.Active else PathConfig.StatusType.Idle
	if self._Humanoid and not WasActive then
		self._count = 0
		self._LastMovedTime = os.clock()
	end
	local UseLookahead = false
	if self._Humanoid then
		local TrimIdx
		self._Waypoints, TrimIdx, self._TrimOffset = TrimPassedWaypoints(self._Waypoints, CurrentAgentPos, self._Settings.MaxLateral or 1e3)
		UseLookahead = TrimIdx == 2 and self._Settings.UseEarlyAdvance
		local MaxLookahead = math.min(self._Settings.CorridorLookahead or 120, math.max(self._Humanoid.WalkSpeed, 1) * 4)
		local targetIdx2 = if UseLookahead then GetCorridorTargetIndex(self._Waypoints, MaxLookahead, self._Settings.CorridorWidth or 1.5) else TrimIdx
		self._CurrentWaypoint = targetIdx2 - 1
		ComparePosition(self, CurrentAgentPos, targetIdx2)
		if not getmetatable(self) or self._StopToken ~= MyStopToken or MyToken < self._AppliedToken then
			return nil
		end
	else
		self._CurrentWaypoint = 2
	end
	DestroyVisualWaypoints(self._VisualWaypoints)
	self._VisualWaypoints = if self._Visualize then CreateVisualWaypoints(self._Waypoints) else {}
	if self._Humanoid and not self._MoveConnection then
		self._MoveConnection = self._Humanoid.MoveToFinished:Connect(function(WaypointReached2)
			MoveToFinish(self, WaypointReached2)
		end)
	end
	if self._Humanoid then
		MoveToFinish(self, true, UseLookahead)
	elseif #self._Waypoints == 2 then
		self._target = nil
		self._VisualWaypoints = DestroyVisualWaypoints(self._VisualWaypoints)
		self._Events.Reached:Fire(self._agent, self._Waypoints[2], self._IsPartialPath)
	else
		self._CurrentWaypoint = GetNonHumanoidWaypoint(self)
		MoveToFinish(self, true)
	end
	return true
end
return PathConfig
