# NavPathX Documentation
<p align="center">
  <img src="./banner.png" alt="NavPathX, Smart pathfinding module" width="500px">
</p>

Complete documentation for **NavPathX v1.5.5** — A high-performance, self-contained pathfinding module for Roblox NPCs, high-speed Nextbots, and non-humanoid entities.

## Table of Contents
- [Overview](#overview)
- [High-Speed Failure Modes (RPD, SOR, LPP, WPO)](#high-speed-failure-modes-rpd-sor-lpp-wpo)
- [Editions](#editions)
- [Installation](#installation)
- [Quick Start](#quick-start)
- [API Reference](#api-reference)
  - [NavPathX.new()](#navpathxnew)
  - [path:Run()](#pathrun)
  - [path:Stop()](#pathstop)
  - [path:Destroy()](#pathdestroy)
  - [path:Jump()](#pathjump)
  - [path:Unstuck()](#pathunstuck)
  - [path:GetCurrentWaypoint()](#pathgetcurrentwaypoint)
  - [Non-Humanoid Edition Methods](#non-humanoid-edition-methods)
  - [Properties](#properties)
  - [Events & Signals](#events--signals)
- [Configuration](#configuration)
  - [Control Panel Settings](#control-panel-settings)
  - [Agent Parameters](#agent-parameters)
- [Usage Examples](#usage-examples)
  - [Basic Nextbot](#basic-nextbot)
  - [Patrolling NPC](#patrolling-npc)
  - [Advanced Zombie AI](#advanced-zombie-ai)
  - [Multiple NPCs Management](#multiple-npcs-management)
  - [Non-Humanoid Entity Movement](#non-humanoid-entity-movement)
- [Visual Waypoints](#visual-waypoints)
- [Best Practices](#best-practices)
- [Performance Tips](#performance-tips)
- [Troubleshooting](#troubleshooting)
- [FAQ](#faq)
- [Credits](#credits)
- [License](#license)

---

## Overview
NavPathX is a heavily reworked fork of [SimplePath](https://github.com/ahmicy/simplepath) (GitHub repository) built to handle both standard NPCs and high-speed pursuit AI (`WalkSpeed` 60–100+) without losing accuracy or responsiveness.

### Key Features
- **High-Speed Stability (Anti-SOR, Anti-LPP & Anti-WPO):** Uses bisector waypoint trimming (`TrimPassedWaypoints`) and straight-corridor lookahead (`GetCorridorTargetIndex`) so fast agents do not snap backward to stale origins or zigzag on straightaways when `ComputeAsync` resolves under latency, and corner anticipation reduces overshoot at vertices. See [High-Speed Failure Modes](#high-speed-failure-modes-rpd-sor-lpp-wpo) for what each one is and where it comes from.
- **Physics-Predicted Jumping:** Dynamically calculates required `JumpPower` from vertical height, horizontal distance, `WalkSpeed`, and `workspace.Gravity`, restoring original `JumpPower` upon landing.
- **Zero External Dependencies:** Visual debugging renders natively via `SphereHandleAdornment`s on `workspace.Terrain` (Standard Edition) or self-managed folders using an incremental `FolderId` counter (Non-Humanoid Edition)—no setup folders, template parts, or `HttpService` required.
- **Unified Signal System (`CreateSignal(Async)`):** All 6 events (`Error`, `Blocked`, `Unblocked`, `Reached`, `WaypointReached`, `Stopped`) expose `:Connect()`, `:Once()`, and `:Wait()` with lazy `BindableEvent` allocation for `:Wait()` and safe post-destroy behavior (no `coroutine` usage).
- **Partial-Path Detection (`ClosestNoPath`):** Continues walking partial routes returned when `SupportPartialPath = true` while exposing `path.IsPartialPath` and forwarding `isPartial` as the 3rd argument to `path.Reached`.
- **Concurrency & Lifecycle Safe:** Both editions use execution/stop/applied tokens (`_RunToken`, `_StopToken`, `_AppliedToken`), `_TrimOffset` index synchronization for `Blocked`/`Unblocked` callbacks, and a post-destroy no-op metatable (`DestroyedConfig`) so stale references never throw errors.
- **Model & BasePart Support:** Works out of the box with `Humanoid` rigs, non-humanoid `Model`s, and standalone `BasePart`s.
- **Per-Instance Overrides & Interceptable Signals:** Clone and override `Settings` per agent, and intercept `Error` or `Blocked` signals synchronously to customize recovery behavior.

---

## High-Speed Failure Modes (RPD, SOR, LPP, WPO)
**RPD (Raw Path Desync)** is the root cause behind all of these behaviors: the agent is following a *raw* path, one that no longer matches where the agent really is. At high `WalkSpeed` (60–100+) the agent covers dozens of studs while `ComputeAsync` is still resolving, and it reaches vertices faster than `Humanoid.MoveToFinished` can react. A path becomes raw in two ways:

- **It is never updated.** The path is computed once and the agent walks it to the end without recomputing, so everything it does is based on a snapshot of where it started.
- **It is updated too late.** Even if you recompute constantly, `ComputeAsync` takes time (more under load or with many agents) and the agent keeps moving at full speed meanwhile. When the new path arrives, it was computed from a position the agent left a while ago, so in practice it is still a raw path, just a recent one that is already outdated. The higher the `WalkSpeed` and the latency, the bigger the gap.

None of them is a SimplePath bug: SOR, LPP and WPO are architectural issues native to Roblox's default movement stack (`Humanoid:MoveTo`, `MoveToFinished`, and physics) following raw `PathfindingService` waypoints at high speed. `PathfindingService` itself only generates the waypoints (navmesh + A*), so even a plain `PathfindingService` agent shows these behaviors. A path computed once and never updated already shows LPP and WPO; SOR needs a recompute that arrives late. NavPathX has a dedicated mechanism for each one:

| Behavior | Origin (Roblox native) | Controlled by | Result in NavPathX |
|----------|------------------------|---------------|--------------------|
| **SOR** (Stale Origin Rewind) | Late recompute + `MoveTo` / `MoveToFinished` | `MaxLateral` (bisector trimming) | Eliminated |
| **LPP** (Lateral Ping-Pong) | `MoveTo` steering + physics | `UseEarlyAdvance`, `CorridorLookahead` | Reduced by ~75% |
| **WPO** (Waypoint Overshoot) | `MoveToFinished` + physics | `UseEarlyAdvance`, `CorridorLookahead`, `CorridorWidth` | Reduced by ~75% |

**Telling them apart:** the three behaviors can look similar, so look at *when* they happen:

| Behavior | When it happens |
|----------|-----------------|
| **SOR** | Right when a new path arrives, and it repeats with every recompute. It never appears on a path that is computed once and never updated. |
| **WPO** | When the agent reaches a vertex, mostly at corners, even if the path is never updated. |
| **LPP** | Continuously along a straight stretch. |

There is one borderline case. If the agent slides past waypoint 2 (the first one it targets) because of inertia and turns back toward it, it can look like SOR. It is not: there is no stale origin and no late recompute, just an agent that overshot a vertex. That is WPO, or LPP depending on how the agent reacts while correcting itself.

**Reproducing RPD on demand:** latency is what makes RPD visible, so it is the best way to test it. NavPathX includes a commented-out `FakeLatency` setting (plus a matching `task.wait` after `ComputeAsync` in `Run`) that simulates a slow path update. With `FakeLatency = 1`, SOR, LPP and WPO become very aggressive on an agent without mitigation, and the higher the value, the worse they get. With NavPathX's mechanisms active it works as a stress test: even at `FakeLatency = 1` SOR does not appear (and it stays gone with higher values), while WPO and LPP are barely noticeable. Above that they become more noticeable, and the larger the value, the more aggressive they get. Leave it disabled in production.

### SOR (Stale Origin Rewind)
- **What you see:** every time a new path arrives, the agent turns around and runs back toward where it was when the computation started, over ground it already covered. It gets worse with more latency and more agents.
- **Why it happens:** when a recompute arrives late, the first waypoint of the new path is born at the old origin, behind the agent. The usual way of following a path (skip waypoint 1 and walk from waypoint 2 on) then sends the agent toward waypoints that are already behind it. The agent turns around, and the next recompute repeats the cycle. It is native to Roblox's default movement stack (`MoveTo` / `MoveToFinished`) and requires no inertia: a plain `PathfindingService` agent that recomputes and restarts from the start of each new path shows it too. SimplePath inherits it and it is harder to fix there: its waypoint index (`_CurrentWaypoint`) only moves forward with `+= 1`, and the reset to `2` is what keeps it sane. Removing that reset does not cure SOR, it makes it worse: the index would carry over from the previous path and the agent would jump to a far waypoint of the new one, skipping everything in between. The real fix is to discard the waypoints the agent has already passed. Only an agent that never recomputes, or that already does that, avoids SOR.
- **How NavPathX handles it:** `TrimPassedWaypoints` runs right after `GetWaypoints()`, discards the waypoints the agent has already passed (using the plane of each corner's bisector), starts movement at the first one still ahead, and returns `_TrimOffset` so `Path.Blocked` and `Path.Unblocked` indices stay aligned with the trimmed `_Waypoints` array. `MaxLateral` is the maximum sideways offset allowed for that trimming (`1000` = never reject). `Jump` waypoints are respected. With this in place SOR does not appear, even under heavy simulated latency (`FakeLatency = 1` and above).

### LPP (Lateral Ping-Pong)
- **What you see:** a left-right zigzag on straight stretches.
- **Why it happens:** the agent aims at a vertex only a few studs ahead (`WaypointSpacing`), so a small lateral offset from a raw path turns into a sharp steering correction at every vertex. `PathfindingService` only supplies the waypoints; this is native to steering with `Humanoid:MoveTo` and physics, not specific to SimplePath.
- **How NavPathX handles it:** corridor lookahead (`UseEarlyAdvance`). `GetCorridorTargetIndex` skips intermediate collinear waypoints and aims at the farthest vertex of the straight corridor: up to `CorridorLookahead` studs ahead, within `CorridorWidth` of the line and with a cumulative turn of about 20° at most. It always stops before corners and jumps. LPP is reduced by about 75%.
- **When it appears:** LPP is inertia, so it needs at least about `45` `WalkSpeed` together with considerable sliding (`CustomPhysicalProperties`); below that it basically does not occur. A very large sideways offset with little forward component is also harder to recover from.

### WPO (Waypoint Overshoot)
- **What you see:** at a corner the agent slides past the vertex and loops back to touch it.
- **Why it happens:** it is native to how `Humanoid:MoveTo` and `MoveToFinished` behave with physics: momentum, sliding caused by `CustomPhysicalProperties`, and the timing of `MoveToFinished`. Rarely, it can also appear slightly at normal speeds or without extra inertia, though high speed amplifies it heavily. A plain `PathfindingService` agent following a raw path reproduces it without NavPathX.
- **How NavPathX handles it:** the corridor lookahead anticipates corners, and since paths are recomputed, waypoints are rebuilt under the agent and a missed vertex is replaced. Overshoot is reduced by about 75%. What remains is physical inertia, which cannot be fully removed from the `MoveTo` movement model. See [Best Practices](#best-practices) for tuning `CorridorLookahead` and `CorridorWidth`.

---

## Editions
NavPathX ships in two specialized editions (both synced at **v1.5.5**):
1. **`NavPathX.luau` (Standard Edition):** Full autonomous movement controller for `Humanoid` NPCs and Nextbots (`MoveTo` management, corridor lookahead, bisector trimming, smart physics jumps, freefall handling, and automatic server network ownership). Also supports basic non-humanoid waypoint stepping.
2. **`NavPathX.Non-Humanoid.luau` (Non-Humanoid Edition):** Lightweight path solver tailored for custom movement loops (`RunService.Heartbeat`, `CFrame` interpolation, physics movers, etc.) without a `Humanoid`. Exposes `path.Version` (`_Version`) for live repath detection, `AdvanceWaypoint()`, `CheckStuck(currentPos?)`, optional `TrimPassed` / `UseCorridorLookahead`, `_RunToken`/`_StopToken`/`_AppliedToken` parity, and optional `CustomFolder` waypoint grouping (auto-created folders use an incremental `FolderId` counter with no `HttpService` dependency and are cleaned up via `_OwnsCustomFolder`).

---

## Installation

### Step 1: Download the Module
Download `NavPathX.luau` (and/or `NavPathX.Non-Humanoid.luau`) from the [GitHub Releases](https://github.com/elcapykkzxd/NavPathX/releases) page.

### Step 2: Place in Your Game
Insert the `ModuleScript` into `ServerScriptService` or `ReplicatedStorage`:
```text
ServerScriptService/
└── NavPathX                (ModuleScript)
```
> **Note:** Starting in **v1.4.4**, you no longer need to create `Workspace/PathWaypoints` or `ReplicatedStorage/WaypointTemplate`. Everything works out of the box.

---

## Quick Start
```lua
local NavPathX = require(game.ServerScriptService.NavPathX)

local NPC = workspace.YourNPC
local path = NavPathX.new(NPC, {}, false)

if not path then
	return
end

while NPC and NPC.Parent do
	path:Run(workspace.TargetPart) -- Accepts either a BasePart or a Vector3
	task.wait(0.1)
end
```

---

## API Reference

> **Naming Note:** The constructor and lifecycle methods were renamed back to SimplePath's original names: `NavPathX.new()` (formerly `SetSettings`), `path:Stop()` (formerly `PathStop`), and `path:Destroy()` (formerly `PathDestroy`). `path:JumpFn()` was shortened to `path:Jump()`, and `ErrorType` keys were standardized to PascalCase (`TargetUnreachable`, `AgentStuck`).

### `NavPathX.new()`
Creates and initializes a new pathfinding controller for an agent.

**Syntax (Standard Edition):**
```lua
local path = NavPathX.new(agent, agentParameters, Visualize, Override)
```

**Syntax (Non-Humanoid Edition):**
```lua
local path = NavPathX.new(agent, agentParameters, Visualize, CustomFolder, Override)
```

**Parameters:**
| Parameter | Type | Required | Default | Description |
|-----------|------|----------|---------|-------------|
| `agent` | `Model \| BasePart` | Yes | - | The NPC `Model` or standalone `BasePart` to navigate |
| `agentParameters` | `table?` | No | `{}` | Roblox `PathfindingService:CreatePath()` parameters (see [Agent Parameters](#agent-parameters)) |
| `Visualize` | `boolean?` | No | `false` | Enable real-time visual waypoint debugging |
| `Override` | `table?` | No | `nil` | Per-instance table overriding keys from `Settings`. On the Standard Edition it can also be passed as the 3rd argument if `Visualize` is omitted; on the Non-Humanoid Edition it can be passed as the 3rd argument (omitting `Visualize` and `CustomFolder`) or 4th argument (omitting `CustomFolder`) |
| `CustomFolder` | `Folder?` | No | Auto-created `Folder` | *(Non-Humanoid Edition)* Custom folder in `workspace` for visual waypoint parts (preserved on `Destroy()`; auto-created folders are deleted automatically) |

**Returns:**
- `PathConfig` object if initialization succeeds.
- `nil` if the agent's `Humanoid` is already in the `Dead` state.

---

### `path:Run()`
Computes and executes pathfinding toward the specified target.

**Syntax:**
```lua
local success, err = path:Run(target)
```

**Parameters:**
| Parameter | Type | Required | Description |
|-----------|------|----------|-------------|
| `target` | `Vector3 \| BasePart` | Yes | Destination position or `BasePart` to track |

**Returns:**
- `true` — Path computed and executing (or agent is currently in `Freefall` steering toward target, or stepping a non-humanoid path without a new target). Check `path.IsPartialPath` to determine whether the computed route was a partial path (`ClosestNoPath`).
- `false, ErrorType` — Path computation failed (`"ComputationError"`, including `NoPath` or fewer than 2 waypoints, or `"LimitReached"` when rate-limiting settings are enabled).
- `nil` — Invalid target, stale async token, dead `Humanoid`, or destroyed agent.

> **Idle-to-Active Reset:** When `Run()` transitions an agent from `"Idle"` to `"Active"`, NavPathX resets `_count = 0` and `_LastMovedTime = os.clock()` so an agent sitting idle for more than `0.25` seconds will not trigger a false `AgentStuck` on its first frame back in motion.

---

### `path:Stop()`
Stops active movement, clears `_target`, resets `IsPartialPath` to `false` and internal stuck counters, sets `path.Status` to `"Idle"`, clears visual waypoints, and fires `path.Stopped`. Clearing `_target` prevents stale `Path.Blocked` events from calling `self:Run(self._target)` and reactivating a stopped agent.

**Syntax:**
```lua
path:Stop()
```
> **Note:** Calling `path:Stop()` on a non-humanoid agent in the Standard Edition logs an error, as movement is driven externally.

---

### `path:Destroy()`
Cancels active threads, disconnects all events and signals (including `_BlockedConnection` and `_UnblockedConnection`), destroys all `CreateSignal` instances (and any lazy `:Wait()` `BindableEvent`), clears visual markers, and transitions the instance into a safe `DestroyedConfig` no-op state. *(On the Non-Humanoid Edition, auto-created waypoint folders are deleted too, while user-provided `CustomFolder` instances are left intact.)*

**Syntax:**
```lua
path:Destroy()
```
> **Note:** NavPathX automatically calls `path:Destroy()` when `Humanoid.Died` or `agent.Destroying` fires, so manual destruction is only needed if you want to dispose of the path earlier.

---

### `path:Jump()`
Manually triggers NavPathX's physics-predicted smart jump toward the given waypoint index, or the current waypoint if omitted (respecting air state and water raycasts).

**Syntax:**
```lua
path:Jump(targetWaypointIndex) -- targetWaypointIndex (number?): Optional waypoint index; defaults to the current waypoint
```

---

### `path:Unstuck()`
Nudges the agent `5` studs forward along its `LookVector` and executes `path:Jump()`.

**Syntax:**
```lua
path:Unstuck()
```

---

### `path:GetCurrentWaypoint()`
Returns the position and array index of the waypoint the agent is currently targeting (plus the `PathWaypoint` object itself in the Non-Humanoid Edition).

**Syntax:**
```lua
-- Standard Edition:
local waypointPos, waypointIndex = path:GetCurrentWaypoint()

-- Non-Humanoid Edition:
local waypointPos, waypointIndex, waypoint = path:GetCurrentWaypoint()
```

**Returns:**
- `waypointPos` (`Vector3?`): Position of the current target waypoint, or `nil` if inactive/destroyed.
- `waypointIndex` (`number?`): Current index inside `_Waypoints`, or `nil`.
- `waypoint` (`PathWaypoint?`): *(Non-Humanoid Edition only)* The current `PathWaypoint` instance, or `nil`.

---

### Non-Humanoid Edition Methods
When using `NavPathX.Non-Humanoid.luau`, these helpers let external movement loops (`TweenService`, `CFrame`, `LinearVelocity`, etc.) drive NavPathX without recomputing every frame:
- **`path:AdvanceWaypoint()`**: Advances `_CurrentWaypoint` when your custom movement loop reaches the current node (firing `WaypointReached` along the way and `Reached` at the end). Returns `(waypointPos, waypointIndex, waypoint)` for the next target, or `nil, nil, nil` if the path finished or was stopped/destroyed.
- **`path:CheckStuck(currentPos?)`**: Compares the agent's position against `TimeVariance`, the `0.25s` hysteresis margin, and `ComparisonChecks`, firing `Error` (`AgentStuck`) if stalled. Pass `currentPos` (`Vector3`) if your loop already read it to avoid redundant position lookups.
- **`path.Version` (`_Version`)**: Integer counter that increments every time a new path is computed or recalculated on `Path.Blocked`. Check `if path.Version ~= lastVersion` inside your `Heartbeat` loop to hot-swap waypoints mid-movement.

---

### Properties
| Property | Type | Access | Description |
|----------|------|--------|-------------|
| `path.Status` | `"Idle" \| "Active"` | Read-only | Current pathfinding execution state (`PathConfig.StatusType`) |
| `path.LastError` | `string?` | Read-only | Most recent error type (`LimitReached`, `TargetUnreachable`, `ComputationError`, `AgentStuck`) |
| `path.Visualize` | `boolean` | Read / Write | Toggles visual waypoints and jump markers live at runtime |
| `path.IsPartialPath` | `boolean` | Read-only | `true` when the latest applied route returned `Enum.PathStatus.ClosestNoPath` (requires `PathSettings = { SupportPartialPath = true }`). Reset to `false` on `Success`, `Stop()`, `TargetUnreachable`, `ComputationError`, or destroy (`false` in `DestroyedConfig`) |
| `path.Version` | `number?` | Read-only | *(Non-Humanoid Edition)* Increments on every new path computation or live repath |

---

### Events & Signals
As of **v1.5.5**, all 6 events in both editions use NavPathX's unified `CreateSignal(Async)` implementation (no `coroutine` usage, no `BindableEvent` instances allocated unless `:Wait()` is called). Every signal supports **`:Connect()`**, **`:Once()`**, and **`:Wait()`**:

- **Synchronous signals** (`Error`, `Blocked`): Listeners run inline so returning `true` cancels NavPathX's default recovery.
- **Asynchronous signals** (`Unblocked`, `Reached`, `WaypointReached`, `Stopped`): Connected listeners are dispatched via `task.spawn`.
- **Trim-Offset & Range Guards:** Both `Blocked` and `Unblocked` adjust incoming indices using `_TrimOffset` (`idx - (self._TrimOffset or 0)`) and ignore indices `<= 1` (origin/anchor), `> #self._Waypoints` (stale events from a previous longer path), `< self._CurrentWaypoint` (already passed), or events fired while inactive (on Standard Edition, non-humanoid agents remain exempt from the `_Status` guard because their `_Status` stays `"Idle"`).
- **`:Once()` behavior:** Disconnects the connection *before* invoking your callback.

```lua
-- Asynchronous Signals (:Connect / :Once / :Wait)
path.Reached:Connect(function(agent, finalWaypoint, isPartial)
	if isPartial then
		print(agent.Name, "reached closest reachable point at", finalWaypoint.Position)
	else
		print(agent.Name, "reached destination at", finalWaypoint.Position)
	end
end)

path.WaypointReached:Connect(function(agent, lastWaypoint, nextWaypoint)
	-- Fires as the agent advances through waypoints
end)

path.Unblocked:Connect(function(agent, unblockedWaypoint, waypointIndex)
	-- Fires when Path.Unblocked triggers on an active upcoming waypoint
	-- waypointIndex is adjusted by _TrimOffset to match path._Waypoints
end)

path.Stopped:Connect(function(agent)
	print(agent.Name, "path stopped")
end)

-- Synchronous Interceptable Signals (:Connect / :Once / :Wait)
-- Return true inside the callback to suppress NavPathX's built-in jump/repath recovery
local errorConn = path.Error:Connect(function(errorType)
	warn("Path error:", errorType)
	if errorType == NavPathX.ErrorType.AgentStuck then
		-- Custom unstuck logic; return true to skip built-in Jump()
		return true
	end
	return false
end)

local blockedConn = path.Blocked:Connect(function(agent, blockedWaypoint)
	-- Fires when Path.Blocked triggers at or ahead of the current waypoint
	-- Return true to handle the blockage manually
	return false
end)

-- To disconnect later:
-- errorConn:Disconnect()
-- blockedConn:Disconnect()
```

---

## Configuration

### Control Panel Settings
Located at the top of `NavPathX.luau`. Can be modified globally or overridden per agent via the 4th argument of `NavPathX.new()`:

```lua
local Settings = {
	CanJump = true,
	UseEarlyAdvance = true,
	ForceNetworkOwner = true,
	--FakeLatency = 0,
	TimeVariance = 0.01,
	--MinRunInterval = 0.07,
	--MaxComputeTime = 0.25,
	--InfractionTimeout = 0.75,
	ComparisonChecks = 1,
	CorridorWidth = 1.5,
	CorridorLookahead = 120,
	MaxLateral = 1e3
}
```

| Setting | Type | Default | Description |
|---------|------|---------|-------------|
| `CanJump` | `boolean` | `true` | Enables/disables automatic jumping over obstacles and jump waypoints |
| `UseEarlyAdvance` | `boolean` | `true` | Skips intermediate collinear waypoints along straight corridors instead of decelerating at every vertex. Single-pass via `SkipLookahead`; setting this to `false` fully disables lookahead in `Run()` and `MoveToFinish()` |
| `ForceNetworkOwner` | `boolean` | `true` | Automatically assigns server network ownership (`nil`) once on initialization |
| `TimeVariance` | `number` | `0.01` | Minimum movement distance (in studs) required between checks to avoid incrementing the stuck counter |
| `ComparisonChecks` | `number` | `1` | Consecutive stationary checks (after the `0.25s` hysteresis margin) required before firing `AgentStuck` (and triggering a jump on Standard Edition) |
| `CorridorWidth` | `number` | `1.5` | Max sideways deviation (in studs) allowed before straight-corridor lookahead stops. The navmesh hugs corners with little clearance, so a wide corridor lets the agent take shortcuts that can clip them; defaults to `1.5` for fast agents—raise it only on open maps where corners are not an issue |
| `CorridorLookahead` | `number` | `120` *(Standard)* / `60` *(Non-Humanoid)* | Max forward lookahead distance (in studs) along straight segments (stops before corners and jumps). In the Standard Edition it is dynamically capped at `math.min(CorridorLookahead, math.max(WalkSpeed, 1) * 4)` to stay safely under Roblox's 8-second `Humanoid:MoveTo()` timeout (full `120` at `WalkSpeed >= 30`) |
| `MaxLateral` | `number` | `1000` | Max lateral offset (in studs) allowed when trimming passed waypoints via segment bisectors |

*(The Non-Humanoid Edition also exposes `TrimPassed = false` and `UseCorridorLookahead = false` in `Settings`.)*

**Per-Instance Override Example:**
```lua
-- Create a custom NPC that cannot jump and uses a tighter corridor lookahead
local path = NavPathX.new(npc, { AgentRadius = 2 }, false, {
	CanJump = false,
	CorridorLookahead = 30
})
```

### Agent Parameters
Standard Roblox `PathfindingService:CreatePath()` options passed as the 2nd argument to `NavPathX.new()`:

```lua
local agentParameters = {
	AgentRadius = 2,
	AgentHeight = 5,
	AgentCanJump = true,
	AgentCanClimb = false,
	WaypointSpacing = 6,
	Costs = {
		Water = math.huge,
		Mud = 10,
		Concrete = 0.5
	},
	PathSettings = {
		SupportPartialPath = true -- Returns ClosestNoPath instead of NoPath when Workspace.PathfindingUseImprovedSearch is Enabled
	}
}
```

> **Note on `SupportPartialPath`:** Even though `Enum.PathStatus.ClosestNoPath` is still marked *Deprecated* in Roblox's API reference, `PathfindingService` still returns it at runtime for partial paths when `Workspace.PathfindingUseImprovedSearch` is enabled and `SupportPartialPath = true`. NavPathX continues walking the partial route, sets `path.IsPartialPath = true`, and passes `isPartial = true` as the 3rd argument of `path.Reached`. Keep in mind that `path.IsPartialPath` stays `true` inside `Reached` callbacks (it is not cleared inside `EndPathing()`) and resets on the next `Run()`, `Stop()`, `TargetUnreachable`, or `ComputationError`.

---

## Usage Examples

### Basic Nextbot
High-speed chaser that tracks the nearest player smoothly without stalling at vertices:
```lua
local Players = game:GetService("Players")
local NavPathX = require(game.ServerScriptService.NavPathX)

local function createNextbot(npc)
	local path = NavPathX.new(npc, {
		AgentRadius = 2,
		AgentHeight = 5,
		AgentCanJump = true,
		WaypointSpacing = 6
	})

	if not path then
		return
	end

	while npc and npc.Parent and npc.Humanoid.Health > 0 do
		local nearestHRP
		local shortestDistance = math.huge

		for _, player in Players:GetPlayers() do
			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if hrp and hum and hum.Health > 0 then
				local dist = (npc.HumanoidRootPart.Position - hrp.Position).Magnitude
				if dist < shortestDistance then
					shortestDistance = dist
					nearestHRP = hrp
				end
			end
		end

		if nearestHRP then
			path:Run(nearestHRP)
		end

		task.wait(0.1)
	end
end

createNextbot(workspace.Nextbot)
```

### Patrolling NPC
Guard patrolling a folder of waypoints:
```lua
local NavPathX = require(game.ServerScriptService.NavPathX)

local function createPatrolNPC(npc, waypointFolder)
	local points = waypointFolder:GetChildren()
	if #points == 0 then
		return
	end

	local path = NavPathX.new(npc, { WaypointSpacing = 4 }, true)
	if not path then
		return
	end

	local currentIndex = 1

	while npc and npc.Parent and npc.Humanoid.Health > 0 do
		local targetPoint = points[currentIndex]
		path:Run(targetPoint.Position)

		repeat
			task.wait(0.1)
		until not npc.Parent or (npc.HumanoidRootPart.Position - targetPoint.Position).Magnitude < 5

		if not npc.Parent then
			break
		end

		path:Stop()
		task.wait(2)
		currentIndex = (currentIndex % #points) + 1
	end
end

createPatrolNPC(workspace.Guard, workspace.PatrolPoints)
```

### Advanced Zombie AI
Detection range, melee attack, and custom stuck handling:
```lua
local Players = game:GetService("Players")
local NavPathX = require(game.ServerScriptService.NavPathX)

local DETECTION_RANGE = 50
local ATTACK_RANGE = 5
local DAMAGE = 15

local function createZombie(zombie)
	local path = NavPathX.new(zombie, {
		AgentRadius = 2,
		AgentHeight = 5,
		AgentCanJump = true,
		Costs = { Water = math.huge }
	})

	if not path then
		return
	end

	local attacking = false

	local function findTarget()
		local nearestChar
		local shortest = DETECTION_RANGE

		for _, player in Players:GetPlayers() do
			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if hrp and hum and hum.Health > 0 then
				local dist = (zombie.HumanoidRootPart.Position - hrp.Position).Magnitude
				if dist <= shortest then
					shortest = dist
					nearestChar = char
				end
			end
		end

		return nearestChar, shortest
	end

	while zombie and zombie.Parent and zombie.Humanoid.Health > 0 do
		local targetChar, distance = findTarget()

		if targetChar then
			if distance <= ATTACK_RANGE then
				if path.Status == NavPathX.StatusType.Active then
					path:Stop()
				end
				if not attacking then
					attacking = true
					local hum = targetChar:FindFirstChildOfClass("Humanoid")
					if hum then
						hum:TakeDamage(DAMAGE)
					end
					task.delay(1, function()
						attacking = false
					end)
				end
			else
				path:Run(targetChar.HumanoidRootPart)
			end
		elseif path.Status == NavPathX.StatusType.Active then
			path:Stop()
		end

		task.wait(0.15)
	end
end

for _, zombie in workspace.Zombies:GetChildren() do
	task.spawn(createZombie, zombie)
end
```

### Multiple NPCs Management
Centralized manager with automatic cleanup (NavPathX also auto-destroys on `Humanoid.Died` and `Destroying`):
```lua
local NavPathX = require(game.ServerScriptService.NavPathX)

local NPCManager = {
	ActiveNPCs = {}
}

function NPCManager:CreateNPC(npcModel, config, override)
	local path = NavPathX.new(npcModel, config or {}, false, override)
	if not path then
		return nil
	end

	local entry = {
		Model = npcModel,
		Path = path,
		Target = nil
	}

	table.insert(self.ActiveNPCs, entry)

	npcModel.Destroying:Once(function()
		local idx = table.find(self.ActiveNPCs, entry)
		if idx then
			table.remove(self.ActiveNPCs, idx)
		end
	end)

	return entry
end

function NPCManager:UpdateAll()
	for _, entry in self.ActiveNPCs do
		if entry.Target then
			entry.Path:Run(entry.Target)
		end
	end
end
```

### Non-Humanoid Entity Movement
Using `NavPathX.Non-Humanoid.luau` with `path.Version` to react to live repaths when obstacles block the route (or use `path:AdvanceWaypoint()` and `path:CheckStuck(currentPos)` to step directly through NavPathX's internal waypoint index):
```lua
local RunService = game:GetService("RunService")
local NavPathX = require(game.ServerScriptService["NavPathX Non-Humanoid"])

local entity = workspace.FloatingOrb
local path = NavPathX.new(entity, { AgentRadius = 2 }, true)

if path and path:Run(workspace.GoalPart) then
	local wpPos = path:GetCurrentWaypoint()
	local lastVersion = path.Version
	local speed = 40

	local conn
	conn = RunService.Heartbeat:Connect(function(dt)
		if not entity or not entity.Parent or path.Status ~= NavPathX.StatusType.Active then
			conn:Disconnect()
			return
		end

		-- Sync target node if Path.Blocked triggered a live recalculation
		if path.Version ~= lastVersion then
			lastVersion = path.Version
			wpPos = path:GetCurrentWaypoint()
		end

		if not wpPos then
			conn:Disconnect()
			return
		end

		local currentPos = entity.Position
		local offset = wpPos - currentPos
		local step = speed * dt

		if offset.Magnitude <= step then
			entity.Position = wpPos
			wpPos = path:AdvanceWaypoint()
		else
			entity.Position = currentPos + offset.Unit * step
			path:CheckStuck(entity.Position)
		end
	end)
end
```

---

## Visual Waypoints
When `Visualize` is enabled (`true`), NavPathX renders always-on-top `SphereHandleAdornment` markers on `workspace.Terrain` color-coded by waypoint action:

| Color | Meaning |
|-------|---------|
| **White** | Standard walking waypoint (`Walk`) |
| **Mint Green** | Jump waypoint (`Jump`) |
| **Purple / Indigo** | Custom pathfinding link (`Custom`) |
| **Red** | Final destination waypoint |
| **Yellow** | Jump takeoff marker (auto-clears after `5` seconds) |

You can toggle visualization at any time without recreating the path:
```lua
path.Visualize = true  -- Show waypoints
path.Visualize = false -- Immediately clear all waypoints and jump markers
```

---

## Best Practices
- **Pass `BasePart` directly when tracking moving targets:** Calling `path:Run(targetHRP)` allows NavPathX to resolve the latest `.Position` right before `ComputeAsync` runs.
- **Let lifecycle hooks handle cleanup:** NavPathX automatically cleans up on `Humanoid.Died` and `agent.Destroying`. Only call `path:Destroy()` manually if you are detaching pathfinding from a living agent.
- **Check `path.IsPartialPath` when using `SupportPartialPath = true`:** If a target is walled off or unreachable, `Reached` still fires at the closest reachable point with `isPartial == true`. Use that flag to avoid running aggressive unstuck/noclip recovery against sealed doors or walls.
- **Tune `CorridorLookahead` to map geometry:** The Standard Edition defaults to `120` studs (automatically capped at `WalkSpeed * 4` so slower NPCs avoid `Humanoid:MoveTo()`'s 8-second timeout; `WalkSpeed >= 30` uses the full `120`), while the Non-Humanoid Edition defaults to `60`. Lower it to `20–30` in tight mazes with frequent turns.
- **Keep `CorridorWidth` small for fast agents:** The navmesh hugs corners with little clearance, and the corridor lets the agent skip intermediate vertices and travel up to `CorridorWidth` studs away from the path. A wide corridor can therefore cut a corner and crash into it, always at the same spots of the same map. Tests with fast agents (`WalkSpeed` around 60) showed this trade-off between `CorridorLookahead` and `CorridorWidth`:

  | `CorridorLookahead` / `CorridorWidth` | Result |
  |---|---|
  | `10` / `4` | No corner collisions, but overshoot (WPO) is aggressive under latency or with many agents |
  | `60` / `4` | Very little overshoot, but agents frequently crash into the same corners |
  | `60` / `1.5` | No corner collisions and near-zero overshoot |

  *(Table above tested with `CorridorLookahead = 60`.)* Start from the Standard Edition defaults (`CorridorLookahead = 120`, `CorridorWidth = 1.5`) for nextbots and raise `CorridorWidth` only on open maps where corners are not an issue.
- **Disable `Visualize` in live servers:** Always leave `Visualize = false` in production builds to avoid creating adornments every recalculation.

---

## Performance Tips
1. **Use `WaypointSpacing = 6`:** Provides optimal waypoint density without bloating `ComputeAsync` times, while `UseEarlyAdvance` keeps straight-line movement smooth.
2. **Stagger `:Run()` intervals:** Avoid updating dozens of bots on the exact same frame; `task.wait(0.1)` to `0.15` is ideal for active chasers, and `0.25–0.4` for distant patrols.
3. **Keep `ForceNetworkOwner = true`:** Prevents physics ownership transfers between server and nearby clients, eliminating micro-stutters on server-controlled NPCs.

---

## Troubleshooting

### NPC Won't Move
1. Ensure the model has a valid `PrimaryPart`, `Humanoid.RootPart`, or `HumanoidRootPart` (or pass a `BasePart` directly).
2. Verify the `Humanoid` is not in the `Dead` state when calling `NavPathX.new()`.
3. Check `path.LastError` if `path:Run()` returns `false` or `nil`:
  - `"ComputationError"`: `PathfindingService` returned `NoPath`, fewer than 2 waypoints (including `ClosestNoPath` right against a wall), or threw an error such as `path request is too long`.
  - `"TargetUnreachable"`: `Humanoid:MoveTo()` timed out (Roblox's hardcoded 8-second limit) or failed to reach the next node. NavPathX automatically caps corridor lookahead to `WalkSpeed * 4` to avoid this on straight runs, so it usually means the agent is physically stuck or its `WalkSpeed` was lowered mid-segment.

### NPC Oscillates or Zigzags at High `WalkSpeed`
1. Ensure `Settings.UseEarlyAdvance = true` and `Settings.MaxLateral = 1e3` are enabled (default since `v1.4.4`).
2. Verify `ForceNetworkOwner = true` so client physics ownership isn't fighting server `MoveTo` calls.

### NPC Crashes Into or Clips Corners
1. Keep `Settings.CorridorWidth` low (default `1.5`) so the shortcut stays close to the navmesh path.
2. If it still clips corners, lower `Settings.CorridorLookahead`; note that very low values make corner overshoot more aggressive (see [Best Practices](#best-practices)).

### NPC Slides Past Corners and Loops Back (Overshoot)
Momentum and sliding (`CustomPhysicalProperties`) carry the agent past a vertex before `Humanoid.MoveToFinished` fires. This is an architectural limitation native to Roblox's default `Humanoid:MoveTo` movement stack, not NavPathX (and rarely, it can even show up slightly at normal speeds or without extra inertia). Keep `UseEarlyAdvance = true` with a high `CorridorLookahead` to reduce it; the remaining overshoot is physical inertia. See [High-Speed Failure Modes](#high-speed-failure-modes-rpd-sor-lpp-wpo).

### NPC Stops Against a Wall When Using `SupportPartialPath = true`
If the target is enclosed or unreachable, `PathfindingService` returns `Enum.PathStatus.ClosestNoPath` with a partial route up to the nearest reachable spot. NavPathX walks that route and fires `path.Reached(agent, finalWaypoint, true)` with `path.IsPartialPath == true`. Check `isPartial` or `path.IsPartialPath` before triggering custom stuck/noclip fallbacks.

### Visual Waypoints Not Appearing
1. Confirm `Visualize` was passed as `true` in `NavPathX.new()` or set via `path.Visualize = true`.
2. Make sure the agent is a descendant of `workspace` (NavPathX automatically suppresses visuals if an agent is parented to `nil` or storage).

---

## FAQ

**Q: Can I use NavPathX with non-humanoid NPCs or moving parts?**  
A: Yes. Use **`NavPathX.Non-Humanoid.luau`** for custom `CFrame` or physics-driven entities (with `path.Version`, `AdvanceWaypoint()`, and `CheckStuck()`), or pass a `BasePart` / non-humanoid `Model` directly to the Standard Edition.

**Q: Does NavPathX support `:Once()` and `:Wait()` on `Error`, `Blocked`, and `Unblocked`?**  
A: Yes. Starting in `v1.5.5`, all 6 signals (`Error`, `Blocked`, `Unblocked`, `Reached`, `WaypointReached`, `Stopped`) use `CreateSignal(Async)` and implement `:Connect()`, `:Once()`, and `:Wait()`.

**Q: Does NavPathX work with both R6 and R15 rigs?**  
A: Yes, it supports R6, R15, and custom rigs.

**Q: How do I make NPCs avoid specific terrain or regions?**  
A: Pass a `Costs` table inside `agentParameters` (e.g., `Costs = { Water = math.huge }`) or use Roblox `PathfindingModifier` volumes in your map.

**Q: Do I need to create `PathWaypoints` or `WaypointTemplate` folders anymore?**  
A: No. Those dependencies were completely removed in `v1.4.4`.

---

## Credits
- [ahmicy](https://github.com/ahmicy) (GitHub) — SimplePath Creator (`@GrayzcaIe` on Roblox).
- [128Cores](https://www.roblox.com/users/622827259/profile) (Roblox) — SimplePath Modded Creator.
- [elcapykkzxd](https://github.com/elcapykkzxd) (GitHub) — NavPathX Owner & Creator.
- [Elysion](https://github.com/Alythion) (GitHub) — NavPathX Contributor.
- [boydev1444](https://github.com/boydev-1444) (GitHub) — NavPathX Contributor.

## License
MIT License — See the `LICENSE` file for details.

---
For more information, visit the [NavPathX GitHub Repository](https://github.com/elcapykkzxd/NavPathX).
