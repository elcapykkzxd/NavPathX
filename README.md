<p align="center">
  <img src="./banner.jpg" alt="NavPathX banner" width="500px" height="auto">
</p>
<h1 align="center">NavPathX</h1>

- A forked and optimized version of [SimplePath](https://github.com/ahmicy/simplepath) (GitHub repository), built for all kinds of AI—whether slow or fast NPCs, zombies, Nextbots, node entities, or non-humanoid agents.
- Tackles **RPD (Raw Path Desync)** at high `WalkSpeed`: eliminates **SOR (Stale Origin Rewind)**, eliminates **LPP (Lateral Ping-Pong)** and reduces **WPO (Waypoint Overshoot)** by ~75%—via bisector waypoint trimming, straight-corridor lookahead, and corner anticipation.
- Only SOR comes from SimplePath. LPP and WPO are not SimplePath bugs: they come from following `PathfindingService` waypoints at high speed, so a plain PathfindingService agent shows them too (see [Failure modes](#failure-modes-at-high-speed)).
- Self-contained visual debugging using `SphereHandleAdornment`s (no external folders or templates required in the Standard Edition).
- Full documentation available [here](https://github.com/elcapykkzxd/NavPathX/blob/main/Docs.md).

## Failure modes at high speed
At high `WalkSpeed` (60–100+) a path agent covers dozens of studs while `ComputeAsync` is still resolving, and it reaches vertices faster than the native `MoveToFinished` event can react. This umbrella problem is called **RPD (Raw Path Desync)**: the desynchronization between continuous movement and a discrete, asynchronous ("raw") path. It shows up as three distinct behaviors:

| Name | What you see | Origin | NavPathX |
| --- | --- | --- | --- |
| **SOR** (Stale Origin Rewind) | The agent turns around and runs back toward where it was a moment ago every time a new path arrives. | **SimplePath-derived.** SimplePath resets the waypoint index after every recompute (`_CurrentWaypoint = 2`) while the new path still starts at the old origin. Agents that follow the path without that reset do not show it. | Eliminated (bisector waypoint trimming) |
| **LPP** (Lateral Ping-Pong) | Left-right zigzag on straight stretches. | **Native** to following PathfindingService waypoints: aiming at a vertex a few studs ahead turns a small lateral error into a sharp steering correction. | Eliminated (corridor lookahead) |
| **WPO** (Waypoint Overshoot) | The agent slides past a corner vertex and loops back to touch it. | **Native** (reproduced with a plain PathfindingService agent following a raw, never-updated path). Caused by high-speed momentum, sliding (`CustomPhysicalProperties`) and the timing of `Humanoid.MoveToFinished`. | Reduced by ~75% (corner anticipation); the remaining overshoot is physical inertia and cannot be fully removed from the movement model |

## Tuning the corridor lookahead
`CorridorLookahead` and `CorridorWidth` (Early Advance) control how far the agent aims ahead along a straight corridor:

- **`CorridorLookahead`:** higher values skip more intermediate vertices and keep overshoot low even under latency or with many agents. Low values (around 10) make the agent follow the path vertex by vertex, which is safe near walls but makes WPO more aggressive when paths are raw.
- **`CorridorWidth`:** the maximum sideways deviation (in studs) allowed between the skipped vertices and the straight line. The navmesh hugs corners with only about `AgentRadius` of clearance, so a wide corridor can make the agent cut a corner and hit it, always at the same corners of the same map.
- **Tested for fast agents:** `CorridorLookahead = 60` with `CorridorWidth = 1.5` gave no corner collisions and near-zero WPO. `60` with the default `4` also had very little WPO, but agents crashed into corners frequently.

## Credits
- [ahmicy](https://github.com/ahmicy) (GitHub)
  - SimplePath Creator (`@GrayzcaIe` on Roblox).

- [128Cores](https://www.roblox.com/users/622827259/profile) (Roblox)
  - SimplePath Modded Creator.

- [elcapykkzxd](https://github.com/elcapykkzxd) (GitHub)
  - NavPathX Owner & Creator.

- [Asdfyc123](https://www.roblox.com/users/3669138152/profile) (Roblox)
  - NavPathX Contributor.

- [boydev1444](https://github.com/boydev-1444) (GitHub)
  - NavPathX Contributor.
  - Taught how to design smart pathfinding systems.

## Initialization
- As a fork of SimplePath, the constructor and lifecycle methods were redesigned and expanded for concurrency safety and high-speed movement.
- Basic initialization for the **Standard Edition** is shown below:

```lua
local NavPathX = require("@self/NavPathX") -- Or require(path.to.NavPathX)

local path = NavPathX.SetSettings(
	agent, -- <Model BasePart |>: Pathfinding agent
	agentParameters, -- <{[string]: any}?>: Optional PathfindingService parameters
	VisualizePathfinding, -- <boolean?>: Enable/disable runtime visual waypoints
	Override -- <{[string]: any}?>: Optional per-instance Settings override
)

-- Core Methods:
-- path:Run(target: Vector3 | BasePart) -> boolean?
-- path:PathStop() -> ()
-- path:PathDestroy() -> ()
-- path:JumpFn() -> ()
-- path:Unstuck() -> ()
-- path:GetCurrentWaypoint() -> (Vector3?, number?)

-- Properties:
-- path.Status -> "Idle" | "Active"
-- path.LastError -> "LimitReached" | "targetUnreachable" | "ComputationError" | "agentStuck" | nil
-- path.Visualize -> boolean (live-toggleable)

-- Events & Signals:
-- path.Reached:Connect(function(agent, finalWaypoint) end)
-- path.WaypointReached:Connect(function(agent, lastWaypoint, nextWaypoint) end)
-- path.Stopped:Connect(function(agent) end)
-- path.Error:Connect2(function(errorType) return true end) -- Return true to suppress default unstuck jump
-- path.Blocked2:Connect2(function(agent, blockedWaypoint) return true end) -- Return true to intercept blocked repath
```

## Available on Roblox Creator Store
- [**NavPathX - Smart Pathfinding Module**](https://create.roblox.com/store/asset/105782363313225/NavPathX-Smart-Pathfinding-Module)
