<!--
  PUBLISH CHECKLIST (LOCAL DRAFT - DO NOT POST YET):
  1. Push C:\Dev\Luau-Systems to https://github.com/ervum/Luau-Systems
  2. Export LuauSystems.rbxm for optional Creator Store mirror
  3. Record 2 short 15-25s Studio clips (ObbyMapGenerator + WindowManager/PerformanceHUD) and attach below
  Target category: #resources:community-resources
-->

# [Open Source] Luau-Systems: Window Manager, Seeded Obby/Terrain Generators & Strict OOP Utility Suite

Hey everyone, I pulled together, cleaned up, and decoupled the systems I originally wrote across a few of my unreleased Roblox projects into one standalone `--!strict` Luau pack. Everything uses explicit relative `require(...)` calls with zero `_G` globals, so you can drop the folder into `ReplicatedStorage` via Rojo (`default.project.json`) or [Silicon](https://create.roblox.com/store/asset/130303466729127) and use whatever pieces you need.

## Links
- **GitHub:** https://github.com/ervum/Luau-Systems *(ready locally, pending push before publishing)*
- **Portfolio:** https://github.com/ervum

---

## What is in the repo (68 `.luau` files, ~9.7k lines)

### 1. Interface (`src/Interface/`)
- **WindowManager** (upgraded OOP `GUIManager`):
  - Per-window `Janitor` lifecycle and ZIndex layering fixes
  - Cursor-offset dragging + viewport-aware corner resizing (`AbsoluteSize` listener)
  - Double-click the drag handle to tween `Position`, `Size`, and `UIAspectRatioConstraint` back to defaults
  - Fixed mouse-driven parallax background (no read-only `Vector2` property crashes)
  - Drag-to-open bottom-peek drawers for `ProximityController` (window peeks above the bottom edge on zone entry, drags up to snap open, or closes when leaving)
- **PerformanceHUD**: Compact top-center pill displaying rolling-window FPS and live `Data Ping` (`ms`) with threshold colors.
- **VFX & TweenManager**: Bezier camera cutscenes on `RenderStepped` using orthonormalized `CFrame.lookAt` (saves/restores `CameraType` and returns a cancellable `Promiser`), screen/instance shake, and weak-keyed GUI tween caches.
- **ProximityController**: `CollectionService`-tagged region listener with zone audio crossfading and bottom-peek drawers.

### 2. Core OOP Utilities (`src/Utility/`)
- **`Signal`, `Janitor`, `Promiser`**: Coroutine-reusing signals, typed cleanup tracker (`Instance`, `RBXScriptConnection`, `thread`, `function`, destroyable objects), and Promises (`.new`, `.try`, `.delay`, `.all`, `.race`, `:await`, `:cancel`).
- **`Serializer` & `DataConstructor`**: Recursive Roblox DataType encoder/decoder (`Vector3`, `Vector2`, `CFrame`, `Color3`, `UDim2`, `UDim`, `BrickColor`, `NumberRange`, `Rect`, `EnumItem`, `ColorSequence`, `NumberSequence`) + reactive dot-path state container (`:Get`, `:Set`, `:Increment`, `:OnChanged`, `:Reset`, `:Serialize`).
- **`Pulse`**: `RunService` loop scheduler (`Heartbeat`, `Stepped`, `RenderStepped`, `BindToRenderStep`) returning an OOP `PulseHandle` (`:Stop`, `:Await`, `:IsRunning`, `:GetElapsed`) with timeouts and optional delta-time forwarding.
- **`Table/` (12 modules + index)**: `Cloner` (cycle-safe), `Comparer`, `Counter`, `Expander`, `Filler`, `Finder`, `Flattener` (non-destructive), `Merger`, `Modifier` (`{SELF}` expressions), `Returner`, `Shuffler`, `Unpacker`.
- **`Math/` & `Instances/`**: `NumberManager` (Bernstein/Bezier curves, abbreviation/deabbreviation, `ToOrdinal`, factorial up to `170!`), seeded `Randomizer.CreateSeeded(Seed)`, `Debouncer` (`os.clock()`), and typed cursor/viewport `Raycast`.

### 3. Seeded Generators (`src/Generators/`)
- **`ObbyMapGenerator`**: Generates `StraightPath`, `AltitudeSquares`, and `MultiPlatform` courses deterministically from a seed, checking 3D rotated AABBs plus vertical drop-skip corridors before committing any stage so later stages do not overlap or generate underneath earlier drop zones. Includes integrated checkpoint binding and cooldown-guarded `:Reset()`.
- **`TerrainGenerator`**: Seeded multi-octave fBm (`math.noise`) grid generator with Sand/Grass/Rock/Snow biome thresholds and frame-budgeted chunk yielding so Studio and live servers do not stall.

### 4. Gameplay Services (`src/Gameplay/`)
- **`DatabaseManager` & `DataManager`**: Exponential-backoff `UpdateAsync` persistence, native Roblox DataStore Versioning helpers (`:ListVersions`, `:GetVersion`, `:RestoreVersion`), strict all-key client write validation, leave-safe cache cleanup, and hardened welcome badge checks (`GetBadgeInfoAsync` enabled check + `UserHasBadgeAsync` + `AwardBadge`).
- **`SummonService`, `IngredientsSpawnerService`, `CodesService`, `SoftShutdownService`, `DayCycleService`**: Bugfixed game services with per-player rate limits, fixed `PointToWorldSpace` region math, expiry grace checks, and `ReserveServer`/`TeleportAsync` shutdown flow.

---

## Quick Usage Examples

### Reactive Data State (`DataConstructor`)
```luau
--!strict

local LuauSystems = require(game:GetService('ReplicatedStorage'):WaitForChild('LuauSystems'));
local DataConstructor = LuauSystems.Utility.DataConstructor;

local PlayerState = DataConstructor.new({
	Coins = 0,
	Stage = 1,
	Settings = { GFX = true, Music = true },
});

PlayerState:OnChanged('Stage', function(NewStage: number, OldStage: number?): ()
	print(`Stage changed from {tostring(OldStage)} to {NewStage}`);
end);

PlayerState:Increment('Coins', 25);
PlayerState:Set('Stage', 2);

local JSONSnapshot: string = PlayerState:SerializeJSON();
```

### Seeded Anti-Overlap Obby Generation (`ObbyMapGenerator`)
```luau
--!strict

local LuauSystems = require(game:GetService('ReplicatedStorage'):WaitForChild('LuauSystems'));
local ObbyMapGenerator = LuauSystems.Generators.ObbyMapGenerator;

local Generator = ObbyMapGenerator.new({
	Seed               = 8412,
	StageCount         = 9,
	DropSkipClearanceY = 12.0,
});

local MapFolder: Folder = Generator:Generate();
```

### Draggable Windows + Proximity Peek + FPS/Ping HUD
```luau
--!strict

local Players = game:GetService('Players');
local LuauSystems = require(game:GetService('ReplicatedStorage'):WaitForChild('LuauSystems'));

local WindowManager = LuauSystems.Interface.WindowManager;
local PerformanceHUD = LuauSystems.Interface.PerformanceHUD;

local PlayerGui: Instance = (Players.LocalPlayer :: Player):WaitForChild('PlayerGui');
local HUD = PerformanceHUD.new(PlayerGui, { StartVisible = true });
local Manager = WindowManager.new(PlayerGui:WaitForChild('Interface'));

local ShopWindow = Manager:RegisterWindow(PlayerGui:FindFirstChild('ShopWindow', true) :: GuiObject, {
	Draggable          = true,
	Resizable          = true,
	DoubleClickRestore = true,
	ParallaxBackground = true,
	ProximityPeek      = true,
});

ShopWindow:SetProximityPeek(true);
```

---

## Credits & Third-Party Adaptations (`src/Adapted/`)
I did not write everything from scratch. Every adapted third-party module lives separately inside `src/Adapted/` with attribution at the top of the file:
- **`HugeInteger.luau`**: Adapted from `bigint.lua` by `empyreuma` (`https://github.com/empyreuma/bigint.lua`, human-readable names contribution by `123eee555`). I added `BigInt.random()`, fixed inverted validation checks in `checkForErrors()`, removed `_G`, and typed it for `--!strict`.
- **`Cacher.luau`**: Adapted from `Cacher` (formerly `Dispeller`) by `ToldFable`. Fixed `__index`/`__newindex` metamethod keys and added standalone fallback folder creation.
- **`ViewportFitter.luau`**: Adapted from `ViewportModel` by `EgoMoose`. Added direct `BasePart` support alongside `Model` bounds and strict typing.
- **`DebrisGobbler.luau` & `BinaryHeap.luau`**: Adapted from `DebrisGobbler` by `verret001`. Fixed `ExpiryReferences` cleanup indexing and added strict typing.
- **`Typewriter.luau`**: Grapheme-safe typewriter with `LocalizationService` lookup and HTML tag stripping.

---

## Notes & License
Released under MIT (third-party modules in `src/Adapted/` keep their original attributions). If you catch any edge cases when dropping individual modules into an existing Rojo project, feel free to reply or open an issue on GitHub once it's live.
