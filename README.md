# Luau

Modular `--!strict` Luau game framework, runtime utilities, UI systems, and procedural generators for Roblox Studio, exported in [Silicon](https://github.com/ervum/Silicon) DataModel format (`Game/`).

All library modules resolve dependencies cleanly through `ReplicatedStorage/Library` with zero `_G` globals, pairing server-authoritative Services and client Controllers via prioritized `Bootstrapper` lifecycles.

## Setup (via Silicon)

1. Install and run [Silicon](https://github.com/ervum/Silicon) ([Creator Store plugin `130303466729127`](https://create.roblox.com/store/asset/130303466729127)):
   ```bash
   python Silicon.py Import -p "C:\Dev\Luau\Game"
   ```
2. Or drag any folder under `Game/ReplicatedStorage/Library/` into an existing place—each module uses `--!strict` Luau and clean DataModel metadata (`Properties.yaml`).

---

## Architecture (`Game/`, 91 `.luau` files, ~21.9k lines)

### `Game/ReplicatedStorage/Library/`
Core loader (`Source.shared.luau`, 708 lines): unified lazy-loading module, communication, `Instance`, `CollectionService` tag, and GUI locator (`Library.Module.*`, `Library.Communication.*`, `Library.Instance.*`, `Library.Tagged.*`, `Library.GUI.*`).

- **`Interface/` (8 modules):**
  - `WindowManager`: OOP window manager with per-window `Janitor` cleanup, `Pulse` dragging/resizing with cancellable transform tweens, parallax backgrounds, bottom-peek proximity drawers, `SoundManager` clicks, and `Typewriter` text effects.
  - `DeclarativeUI`: Fine-grained reactive UI framework (`Atom`, `Computed`, `Effect`, `Show`, `ForEach`).
  - `InputManager`: Action-based cross-platform input layer for keyboard, gamepad, mobile touch buttons, tap/hold detection, and rebinding.
  - `PerformanceHUD`: Top-center client performance pill displaying rolling-window FPS and live server Ping.
  - `ProximityController`: `Observer`-driven continuous distance peek/auto-open UI (`Proximity Aura` / `Interaction Region`) & throttled zone audio/banner controller.
  - `SoundManager`: `SoundGroup` bus mixer with 2D/3D one-shots, pitch jitter, `DebrisGobbler` cleanup, and duplicate-safe music crossfading.
  - `TweenManager`: GUI tween utilities with `Offset`-preserving resizing and cancellable wiggles.
  - `VFX`: Promise-backed camera/instance `Shake` and Bezier `Cutscene` controller.

- **`Utility/` (23 modules across core primitives, functions, instances, math & tables):**
  - **Architecture & State:** `Blink` (schema-validated, rate-limited, buffer-capable networking), `Bootstrapper` (prioritized `Initialize`/`Start` + `BindToClose`), `DataConstructor` (reactive dot-path typed state container), `ECS` (Entity-Component-System world with smallest-store query intersection), `Observer` (self-cleaning tag/player/character/attribute/property/child observers), `Promiser` (cancellable Promises with `Race`/`All`/`AllSettled`), `Replicator` (`Heartbeat`-batched delta state sync), `Serializer` (lossless Roblox DataType + JSON codec), `Signal` (pooled coroutine linked-list signal), `StateMachine` (typed FSM with guarded transitions), `Janitor` (lifecycle cleanup), and `Table` (776-line consolidated PascalCase deep clone/compare/freeze/merge/dot-path/flatten/expand/shuffle library).
  - **Functions & Runtime:** `Benchmarker` (warmup + sparse-arg micro-benchmarker), `Blunderer` (protected calls with sparse nil preservation), `Ensurer` (typed assertions & rules), `Pulse` (`RunService` interval/timeout/`RenderStep` scheduler), `ClockSync` (`Workspace:GetServerTimeNow()` UTC clock with optional server-side HTTP `Date` header half-RTT calibration, daily UTC keys, and countdown formatting), `Logger`, `Typewriter` (grapheme-safe typewriting, fuzzy matching, localization).
  - **Instances & Math:** `Debouncer` (`os.clock()` cooldown tracker), `GetPlayer`, `SpatialCaster` (raycasts, cursor/screen casts, AoE detection, swept-hitbox melee engine, rotated OBB world bounds, Box/Cylinder/Ball containment, and 5-point grounded floor sampling), and `Mathematics` (combinatorics, Bezier interpolation, formatting, durations, seeded `Random.new()` streams).

- **`Gameplay/` (6 modules):**
  - `ProfileManager`: Session-locked DataStore persistence with `MessagingService` lock handoff, DataStore Versioning rollback, `Pulse` autosave, and `BadgeService` awards.
  - `RegionSpawnerService`: Reusable grounded region spawner with 5-point floor sampling, spacing avoidance, leak-free managed replenish pools, and optional rising/floating item tweens.
  - `CodesService`, `DayCycleService`, `SoftShutdownService`, `SummonService`.

- **`Generators/` (2 modules):**
  - `ObbyMapGenerator`: Seeded procedural obby generator with 3D bounding-box and vertical drop-skip corridor checks, `Cacher` construction, and `Observer`-managed checkpoints.
  - `TerrainGenerator`: Seeded multi-octave fBm (`math.noise`) grid terrain generator with configurable biomes and cancellation-safe batching.

- **`Shared/` (30 modules):**
  - `Services` (lazy service locator), `Constants/` (`CoordinateFrames`, `Dimensions`, `NumberNames`, `NumberOrdinals`, `NumberSuffixes`, `Settings`, `TimeSuffixes`), and `Gameplay/` typed schemas (`Codes`, `DatabaseName`, `Inventory/*`, `Player/*`, `Universe/*` + `UniverseIndex`).

- **`Adapted/` (5 credited third-party modules modified by Ervum):**
  - `HugeInteger` (adapted from `bigint.lua` by `empyreuma` + `123eee555`), `Cacher` (by `ToldFable`), `ViewportFitter` (`ViewportModel` by `EgoMoose`), and `DebrisGobbler` + `BinaryHeap` (by `verret001`). Original authors are credited at the top of each file.

### `Game/ServerScriptService/` & `Game/StarterPlayer/`
- **Server (`ServerScriptService/`):** `ServerBootstraper` (registers `Blink` session middleware + boots services) and 6 `Services/` (`DataService`, `EnemySpawnerService`, `SoftShutdownRunner`, `SummonServerService`, `WorldLoaderService`, `ZoneUnlockService`).
- **Client (`StarterPlayer/StarterPlayerScripts/`):** `ClientBootstrapper` and 8 `Controllers/` (`AudioController`, `ClientDataController`, `InterfaceController`, `OverheadController`, `SprintController`, `TargetSelectionController`, `WorldVisualController`, `ZoneController`).

---

## Quick Example

```luau
--!strict

local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage:WaitForChild('Library'));

local DataConstructor = Library.Module.DataConstructor;
local ObbyMapGenerator = Library.Module.ObbyMapGenerator;
local ClockSync = Library.Module.ClockSync;

local PlayerState = DataConstructor.New({
	Coins = 0,
	Stage = 1,
	LastDailyClaim = ClockSync.GetDayKey(),
	Settings = { GFX = true, Music = true },
});

PlayerState:OnChanged('Stage', function(NewStage: number): ()
	print(`Reached stage {NewStage}!`);
end);

PlayerState:Increment('Coins', 50);

local Generator = ObbyMapGenerator.New({ Seed = 4219, StageCount = 8 });
Generator:Generate();
```

## License

MIT License, Yeryos Camún (Ervum), 2026. See [LICENSE](LICENSE) (third-party modules in `Game/ReplicatedStorage/Library/Adapted/` retain their original attributions).
