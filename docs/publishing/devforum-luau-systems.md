<!--
  PUBLISH CHECKLIST (LOCAL DRAFT - DO NOT POST YET):
  1. Push C:\Dev\Luau to https://github.com/ervum/Luau
  2. Export Luau.rbxm for optional Creator Store mirror
  3. Record 2 short 15-25s Studio clips (ObbyMapGenerator + WindowManager/PerformanceHUD) and attach below
  Target category: #resources:community-resources
-->

# [Open Source] Luau: Window Manager, DeclarativeUI, Blink Networking, Seeded Generators & Strict OOP Framework

Hey everyone, I pulled together, cleaned up, and expanded the systems I originally wrote across my Roblox projects into one standalone `--!strict` Luau architecture exported in [Silicon](https://github.com/ervum/Silicon) DataModel format (`Game/`, Creator Store plugin [`130303466729127`](https://create.roblox.com/store/asset/130303466729127)). Everything resolves cleanly through `ReplicatedStorage/Library` with zero `_G` globals, `ServerBootstraper`/`ClientBootstrapper`, and `Properties.yaml` metadata.

## Links
- **GitHub:** https://github.com/ervum/Luau
- **Silicon Sync Plugin:** https://github.com/ervum/Silicon
- **Portfolio:** https://github.com/ervum

---

## What is in the repo (`Game/`, 93 `.luau` files, ~19.9k lines)

### 1. Interface (`Game/ReplicatedStorage/Library/Interface/`)
- **WindowManager** (942L OOP manager):
  - Per-window `Janitor` lifecycle and ZIndex layering fixes
  - `Pulse`-driven cursor-offset dragging + viewport-aware corner resizing
  - Double-click drag handle to reset defaults + mouse-driven parallax backgrounds
  - Drag-to-open bottom-peek drawers driven by `ProximityController`, `SoundManager` clicks, and `Typewriter` text effects
- **DeclarativeUI** (357L): Fine-grained reactive UI framework (`Atom`, `Computed`, `Effect`, `Show`, `ForEach`).
- **InputManager, PerformanceHUD, SoundManager, TweenManager, VFX, ProximityController**: Cross-platform action input (keyboard/gamepad/touch + rebinding), top-center FPS/Ping HUD pill, `SoundGroup` bus mixer, Bezier camera cutscenes returning cancellable `Promiser`s, and zone audio crossfading.

### 2. Core OOP Utilities (`Game/ReplicatedStorage/Library/Utility/`)
- **`Blink` & `Replicator`**: Schema-validated, rate-limited, buffer-capable networking (`788L`) paired with `Heartbeat`-batched delta replication for `DataConstructor` stores.
- **`Bootstrapper`, `ECS`, `Observer`, `StateMachine`**: Prioritized server/client boot + `BindToClose` shutdown lifecycle, Entity-Component-System world, self-cleaning attribute/tag/character/child observers, and guarded FSMs.
- **`Signal`, `Janitor`, `Promiser`, `Serializer`, `DataConstructor`**: Coroutine-reusing signals, typed cleanup tracker, cancellable Promises, lossless Roblox DataType + JSON serializer, and reactive dot-path state container.
- **`Table` (776L) & `Mathematics` (501L) & `SpatialCaster` (419L)**: Consolidated PascalCase table utilities, combinatorics/Bezier/formatting/seeded RNG, raycasts, and swept-hitbox melee detection.
- **`Functions/` & `Miscellaneous/`**: `Pulse`, `Blunderer`, `Benchmarker`, `Ensurer`, `Debouncer`, `GetPlayer`, `Logger`, `Typewriter`.

### 3. Seeded Generators (`Game/ReplicatedStorage/Library/Generators/`)
- **`ObbyMapGenerator`**: Seeded `StraightPath`, `AltitudeSquares`, and `MultiPlatform` generator checking 3D rotated AABBs plus vertical drop-skip corridors before committing stages, wired to `Observer` checkpoints and rate-limited `:Reset()`.
- **`TerrainGenerator`**: Seeded multi-octave fBm (`math.noise`) grid generator with Sand/Grass/Rock/Snow biomes, cancellation-safe batching, and `Cacher` pooling.

### 4. Gameplay & Game Architecture (`Library/Gameplay/`, `ServerScriptService/`, `StarterPlayer/`)
- **`ProfileManager` & `DataService`**: Session-locked DataStore persistence (`MessagingService` lock handoff), native DataStore Versioning rollback, `Pulse` autosave, strict `ClientModifiableData` allowlist validation, and hardened badge checks.
- **`SummonService`, `RegionSpawnerService`, `CodesService`, `SoftShutdownService`, `DayCycleService`** plus `ServerBootstraper` + 4 server services and `ClientBootstrapper` + 9 client controllers (`InterfaceController`, `TargetSelectionController`, `SprintController`, `ZoneController`, etc.).

---

## Quick Usage Example

```luau
--!strict

local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage:WaitForChild('Library'));

local DataConstructor = Library.Module.DataConstructor;
local ObbyMapGenerator = Library.Module.ObbyMapGenerator;

local PlayerState = DataConstructor.new({
	Coins = 0,
	Stage = 1,
	Settings = { GFX = true, Music = true },
});

PlayerState:OnChanged('Stage', function(NewStage: number): ()
	print(`Reached stage {NewStage}!`);
end);

PlayerState:Increment('Coins', 25);

local Generator = ObbyMapGenerator.new({ Seed = 8412, StageCount = 9 });
Generator:Generate();
```

---

## Credits & Third-Party Modules
- **`Library/Adapted/`** (explicitly separated & credited at top of each file): `HugeInteger` (`empyreuma` / `123eee555`), `Cacher` (`ToldFable`), `ViewportFitter` (`EgoMoose`), `DebrisGobbler` & `BinaryHeap` (`verret001`).
- **`ReplicatedStorage/GameAudio`** (`GameAudio v2` by Sean Varah) & **`StarterGui/Interface/Wind_`** (`WindLines` community visual effect).

Released under MIT (third-party modules keep their original attributions).
