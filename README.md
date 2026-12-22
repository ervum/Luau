# Luau

Modular `--!strict` Luau systems I originally wrote across several Roblox Studio projects, cleaned up, decoupled from `_G`, bugfixed, and packaged as standalone reusable modules.

All modules compile under `--!strict` and resolve dependencies explicitly via relative `require(...)` without global state (`_G`). You can drop `src/` directly into `ReplicatedStorage.Luau` via Rojo (`default.project.json`) or [Silicon](https://github.com/ervum/Silicon).

## What's Inside

### `src/Interface/`
- **WindowManager** (`WindowManager.luau`): OOP window manager upgraded from `GUIManager`. Supports per-window `Janitor` lifecycles, ZIndex layering, viewport-aware resizing, cursor-offset dragging, **double-click drag handle to reset defaults**, **mouse-driven parallax background** (fixed `Vector2` mutation crash), and **drag-to-open bottom-peek Proximity drawers**.
- **PerformanceHUD** (`PerformanceHUD.luau`): Compact top-center client pill tracking rolling-window `FPS` and live server `Ping` (`ms`) with threshold colors.
- **VFX** (`VFX.luau`) & **TweenManager** (`TweenManager.luau`): Bezier-smoothed camera cutscenes using orthonormalized `CFrame.lookAt` on `RenderStepped` with saved/restored `CameraType`, `Promiser` cancellation, screen/instance shake, and weak-keyed GUI tween caches.
- **ProximityController** (`ProximityController.luau`): `CollectionService`-tagged region listener triggering bottom-peek drawers, song crossfades, and zone location banners.

### `src/Utility/`
- **Core OOP Primitives**:
  - `Signal.luau`: Coroutine-reusing signal class (`:Connect`, `:Once`, `:Wait`, `:Fire`, `:DisconnectAll`).
  - `Janitor.luau`: Cleanup tracker handling instances, connections, threads, functions, and destroyable objects with `:LinkToInstance`.
  - `Promiser.luau`: Luau Promise implementation (`.new`, `.try`, `.resolve`, `.reject`, `.delay`, `.all`, `.race`, `:andThen`, `:catch`, `:finally`, `:await`, `:cancel`).
  - `Serializer.luau`: Recursive table + Roblox DataType encoder/decoder (`Vector3`, `Vector2`, `CFrame`, `Color3`, `UDim2`, `UDim`, `BrickColor`, `NumberRange`, `Rect`, `EnumItem`, `ColorSequence`, `NumberSequence`, JSON).
  - `DataConstructor.luau`: Reactive data container built over `Table/*`, `Signal`, `Janitor`, and `Serializer` with dot-path `:Get`, `:Set`, `:Increment`, `:OnChanged`, `:Reset`, and `:Serialize`.
- **Scheduler, Error Handling & Helpers**:
  - `Functions/Pulse.luau`: Frame-budgeted `RunService` scheduler (`Heartbeat`, `Stepped`, `RenderStepped`, `BindToRenderStep`) returning an OOP `PulseHandle` (`:Stop`, `:Await`, `:IsRunning`, `:GetElapsed`).
  - `Functions/Blunderer.luau`, `Benchmarker.luau`, `Caller.luau`, `Ensurer.luau`, `Wrapper.luau`.
  - `Math/NumberManager.luau` & `Math/Randomizer.luau`: Bernstein/Bezier interpolation, number abbreviation/deabbreviation, `ToOrdinal`, factorial up to `170!`, and seeded `Randomizer.CreateSeeded(Seed)`.
  - `Instances/GetPlayer.luau`, `Raycast.luau`, `Debouncer.luau`, `Creator.luau`: Respawn-safe player/character/mouse/camera tuple resolver (`GetPlayer`), typed cursor & viewport `Raycast`, `os.clock()` cooldown tracker, and recycled instance helper.
  - `Miscellaneous/Checker.luau`, `Padder.luau`, `Printer.luau`.
  - `Table/` (12 modules + index): `Cloner`, `Comparer`, `Counter`, `Expander`, `Filler`, `Finder`, `Flattener`, `Merger`, `Modifier`, `Returner`, `Shuffler`, `Unpacker`.
  - `Constructor/` + `PlayerClass/`: Dynamic object wrapper (`Deconstruct`, `SafeDeconstruct`, `Reconstruct`) and `ServerPlayerClass` / `ClientPlayerClass` / `SharedPlayerClass`.

### `src/Generators/`
- **ObbyMapGenerator** (`ObbyMapGenerator.luau`): Seeded stage/obstacle generator (`StraightPath`, `AltitudeSquares`, `MultiPlatform`) with 3D rotated AABB and vertical drop-skip corridor checks so later stages cannot generate underneath earlier stages' drop paths, plus integrated checkpoint respawn binding and rate-limited `:Reset`.
- **TerrainGenerator** (`TerrainGenerator.luau`): Seeded multi-octave fractal Brownian motion (`math.noise`) grid terrain generator with Sand/Grass/Rock/Snow biome thresholds and frame-budgeted chunk yielding.

### `src/Gameplay/`
- **DatabaseManager** (`DatabaseManager.luau`): Retry-backoff DataStore wrapper using atomic `UpdateAsync`, non-mutating default clones, and native Roblox DataStore Versioning helpers (`:ListVersions`, `:GetVersion`, `:RestoreVersion`).
- **DataManager** (`DataManager.luau`): Leave-safe player cache lifecycle, strict all-key allowlist validation for client updates, and hardened welcome badge awards (`GetBadgeInfoAsync` enabled check + `UserHasBadgeAsync` + `AwardBadge`).
- **SummonService** (`SummonService.luau`): Luck-weighted multi-summon service with per-player rate limiting and integer bounds checks.
- **IngredientsSpawnerService** (`IngredientsSpawnerService.luau`), **CodesService** (`CodesService.luau`), **SoftShutdownService** (`SoftShutdownService.luau`), and **DayCycleService** (`DayCycleService.luau`).

### `src/Adapted/` (Credited Third-Party Modules Modified by Ervum)
These modules are third-party open-source utilities I adapted, bugfixed, or extended for my games. Original authors are credited below and at the top of each file:
- `HugeInteger.luau`: Adapted from `bigint.lua` by [empyreuma](https://github.com/empyreuma/bigint.lua) (human-readable powers by `123eee555`). Added bounded `BigInt.random()`, fixed inverted validation guards, decoupled `_G`, and typed for `--!strict`.
- `Cacher.luau`: Adapted from `Cacher` (formerly `Dispeller`) by ToldFable. Fixed `__index`/`__newindex` metamethod keys and added standalone cache folder creation.
- `ViewportFitter.luau`: Adapted from `ViewportModel` by EgoMoose. Added direct `BasePart` support alongside `Model` bounding boxes and strict Luau typing.
- `DebrisGobbler.luau` & `BinaryHeap.luau`: Adapted from `DebrisGobbler` by `verret001`. Fixed `ExpiryReferences` cleanup key lookup and added strict typing.
- `Typewriter.luau`: Grapheme-safe typewriter with `LocalizationService` lookup and HTML tag stripping.

## Quick Example

```luau
--!strict

local Luau = require(game:GetService('ReplicatedStorage'):WaitForChild('Luau'));

local DataConstructor = Luau.Utility.DataConstructor;
local ObbyMapGenerator = Luau.Generators.ObbyMapGenerator;
local PerformanceHUD = Luau.Interface.PerformanceHUD;

local PlayerState = DataConstructor.new({
	Coins = 0,
	Stage = 1,
	Settings = { GFX = true, Music = true },
});

PlayerState:OnChanged('Stage', function(NewStage: number): ()
	print(`Reached stage {NewStage}!`);
end);

PlayerState:Increment('Coins', 50);

local Generator = ObbyMapGenerator.new({ Seed = 4219, StageCount = 8 });
Generator:Generate();
```

## License

MIT License, Yeryos Camún (Ervum), 2026. See [LICENSE](LICENSE) (third-party modules in `src/Adapted/` retain their original attributions).
