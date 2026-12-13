<p align="center">
  <img src="./banner.jpg" alt="NavPathX banner" width="500px" height="auto">
</p>
<h1 align="center">NavPathX</h1>

- A forked and optimized upgrade to [SimplePath](https://github.com/ahmicy/simplepath) (GitHub repository), built to outperform the original across any use case—delivering cleaner, more reliable pathfinding for standard low-speed NPCs as well as high-speed Nextbots and non-humanoid entities.
- Resolves **RPD (Raw Path Desync)** at high `WalkSpeed`—eliminating **SOR (Stale Origin Rewind)** and **LPP (Lateral Ping-Pong)** while reducing **WPO (Waypoint Overshoot)** by ~75%—via bisector waypoint trimming, straight-corridor lookahead, and corner anticipation.
- Self-contained visual debugging using `SphereHandleAdornment`s (no external folders or templates required in the Standard Edition).
- Full documentation available [here](https://github.com/elcapykkzxd/NavPathX/blob/main/Docs.md).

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
