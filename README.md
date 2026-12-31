<p align="center">
  <img src="banner.png" alt="NavPathX, Smart pathfinding module" width="100%">
</p>
<h1 align="center">NavPathX</h1>

- A forked and optimized version of [SimplePath](https://github.com/ahmicy/simplepath) (GitHub repository), built for all kinds of AI—whether slow or fast NPCs, zombies, Nextbots, node entities, or non-humanoid agents.
- Tackles **RPD (Raw Path Desync)** at high `WalkSpeed`: eliminates **SOR (Stale Origin Rewind)** and reduces **LPP (Lateral Ping-Pong)** and **WPO (Waypoint Overshoot)** by ~75%—via bisector waypoint trimming, straight-corridor lookahead, and corner anticipation.
- None of them is a SimplePath bug: SOR, LPP and WPO are architectural issues native to Roblox's default movement stack following raw `PathfindingService` waypoints at high speed, so a plain `PathfindingService` agent shows them too (see [Failure modes](#failure-modes-at-high-speed)).
- Unified `CreateSignal(Async)` event suite (`:Connect()`, `:Once()`, and `:Wait()` across all 6 events, including `Unblocked`), partial-path tracking via `path.IsPartialPath` (`ClosestNoPath`), and `_TrimOffset`-synchronized obstacle callbacks.
- Self-contained visual debugging with zero external dependencies or `HttpService` usage (`SphereHandleAdornment`s on `workspace.Terrain` in the Standard Edition; auto-managed folders in the Non-Humanoid Edition).
- Full documentation available [here](https://github.com/elcapykkzxd/NavPathX/blob/main/Docs.md).

## Failure modes at high speed
At high `WalkSpeed` (60–100+) a path agent covers dozens of studs while `ComputeAsync` is still resolving, and it reaches vertices faster than the native `MoveToFinished` event can react. This umbrella problem is called **RPD (Raw Path Desync)**: the agent is following a *raw* path that no longer matches where it really is, either because the path is computed once and never updated, or because updates arrive too late and the path is already outdated when they do. It shows up as three distinct behaviors:

| Name | What you see | Origin (Roblox native) | NavPathX |
| --- | --- | --- | --- |
| **SOR** (Stale Origin Rewind) | The agent turns around and runs back toward where it was a moment ago every time a new path arrives. | **Late recompute + `MoveTo` / `MoveToFinished`.** When a recompute arrives late, the new path starts at the old origin, behind the agent, and the usual way of following it (skip the first waypoint and walk from the second) sends the agent back toward points it already passed. Requires no inertia; a path that is never recomputed does not show it. | Eliminated (bisector waypoint trimming) |
| **LPP** (Lateral Ping-Pong) | Left-right zigzag on straight stretches. | **`MoveTo` steering + physics.** `PathfindingService` only supplies the waypoints; aiming at a vertex a few studs ahead with `MoveTo` turns a small lateral error into a sharp steering correction, amplified by speed and inertia. | Reduced by ~75% (corridor lookahead) |
| **WPO** (Waypoint Overshoot) | The agent slides past a corner vertex and loops back to touch it. | **`MoveToFinished` + physics.** Reproduced with a plain `PathfindingService` agent following a raw, never-updated path. Caused by high-speed momentum, sliding (`CustomPhysicalProperties`), and the timing of `Humanoid.MoveToFinished` (rarely, it can also appear slightly at normal speeds or without extra inertia). | Reduced by ~75% (corner anticipation); the remaining overshoot is physical inertia and cannot be fully removed from the movement model |

Not sure which one you are seeing? Check *when* it happens: **SOR** right when a new path arrives, **WPO** when the agent reaches a vertex (mostly at corners), **LPP** continuously along a straight stretch.

Full explanation of each behavior, the settings that control it and tuning tips: [Docs.md → High-Speed Failure Modes](./Docs.md#high-speed-failure-modes-rpd-sor-lpp-wpo).

## Credits
- [ahmicy](https://github.com/ahmicy) (GitHub)
  - SimplePath Creator (`@GrayzcaIe` on Roblox).

- [128Cores](https://www.roblox.com/users/622827259/profile) (Roblox)
  - SimplePath Modded Creator.

- [elcapykkzxd](https://github.com/elcapykkzxd) (GitHub)
  - NavPathX Owner & Creator.

- [Elysion](https://github.com/Alythion) (GitHub)
  - NavPathX Contributor.

- [boydev1444](https://github.com/boydev-1444) (GitHub)
  - NavPathX Contributor.
  - Taught how to design smart pathfinding systems.

## Initialization
- As a fork of SimplePath, the internal implementation was redesigned and expanded for concurrency safety and high-speed movement. The constructor and lifecycle methods use SimplePath's original names (`new`, `Stop`, and `Destroy` — formerly `SetSettings`, `PathStop`, and `PathDestroy`), `JumpFn` was shortened to `Jump`, and `ErrorType` keys are standardized in PascalCase (`TargetUnreachable`, `AgentStuck`).
- Basic initialization for the **Standard Edition** is shown below:

```lua
local NavPathX = require("@self/NavPathX") -- Or require(path.to.NavPathX)

local path = NavPathX.new(
	agent, -- <Model BasePart |>: Pathfinding agent
	agentParameters, -- <{[string]: any}?>: Optional PathfindingService parameters
	VisualizePathfinding, -- <boolean?>: Enable/disable runtime visual waypoints
	Override -- <{[string]: any}?>: Optional per-instance Settings override
)

-- Core Methods:
-- path:Run(target: Vector3 | BasePart) -> (boolean?, string?)
-- path:Stop() -> ()
-- path:Destroy() -> ()
-- path:Jump(targetWaypointIndex: number?) -> ()
-- path:Unstuck() -> ()
-- path:GetCurrentWaypoint() -> (Vector3?, number?)

-- Properties:
-- path.Status -> "Idle" | "Active"
-- path.LastError -> "LimitReached" | "TargetUnreachable" | "ComputationError" | "AgentStuck" | nil
-- path.Visualize -> boolean (live-toggleable)
-- path.IsPartialPath -> boolean (true when PathStatus == ClosestNoPath)

-- Unified Signals (all support :Connect(), :Once(), and :Wait()):
-- Async (dispatched via task.spawn):
-- path.Reached:Connect(function(agent, finalWaypoint, isPartial) end)
-- path.WaypointReached:Connect(function(agent, lastWaypoint, nextWaypoint) end)
-- path.Unblocked:Connect(function(agent, unblockedWaypoint, waypointIndex) end)
-- path.Stopped:Connect(function(agent) end)
-- Sync (return true to intercept default recovery):
-- path.Error:Connect(function(errorType) return true end) -- Return true to suppress default unstuck jump
-- path.Blocked:Connect(function(agent, blockedWaypoint) return true end) -- Return true to intercept blocked repath
```

## Available on Roblox Creator Store
- [**NavPathX - Smart Pathfinding Module**](https://create.roblox.com/store/asset/105782363313225/NavPathX-Smart-Pathfinding-Module)
