# Luau

Modular `--!strict` Luau game framework, runtime utilities, Knit-style asynchronous chaining (`Promiser`, `Spawner`, `Constructor`, `Bootstrapper`, `Enumerated`), function/property nesting & introspection (`Nester`, `Registry`), declarative Instance trees (`Stocker`), uniform `.Raw` fast paths, UI systems, and procedural generators for Roblox Studio, exported in [Silicon](https://github.com/ervum/Silicon) DataModel format (`Game/`).

All library modules resolve dependencies cleanly through `ReplicatedStorage/Library` with zero `_G` globals, pairing `Constructor.Service` server modules and `Constructor.Controller` client modules via prioritized, chainable `Bootstrapper` lifecycles.

## Setup (via Silicon)

1. Install and run [Silicon](https://github.com/ervum/Silicon) ([Creator Store plugin `130303466729127`](https://create.roblox.com/store/asset/130303466729127)):
   ```bash
   python Silicon.py --Target "C:\Dev\Luau\Game"
   ```
   Then in Roblox Studio's Silicon plugin UI, confirm the target folder is `C:\Dev\Luau\Game` (or `C:\Dev\Luau`) and trigger Import/Sync from the plugin.
2. Or drag any folder under `Game/ReplicatedStorage/Library/` into an existing place—each module uses `--!strict` Luau and clean DataModel metadata (`Properties.yaml`).

---

## Architecture (`Game/`, 97 `.luau` files, ~21.4k lines)

### `Game/ReplicatedStorage/Library/`
Core loader (`Source.shared.luau`, 708 lines): unified lazy-loading module, communication, `Instance`, `CollectionService` tag, and GUI locator (`Library.Module.*`, `Library.Communication.*`, `Library.Instance.*`, `Library.Tagged.*`, `Library.GUI.*`).

- **`Interface/` (8 modules):**
  - `WindowManager`: OOP window manager with fluent `WindowHandle` chaining (`:Focus():Open()`), live `.Opened`/`.Minimized` properties, child `Janitor`/`Spawner` lifecycles, `Pulse` dragging/resizing with cancellable transform tweens, parallax backgrounds, bottom-peek proximity drawers, `SoundManager` clicks, and `Typewriter.TypewriteAsynchronously` / `Spawner.Batch` notifications & banners.
  - `DeclarativeUI`: Fine-grained reactive UI framework (`Atom`, `Computed`, `Effect`, `Show`, `ForEach`).
  - `InputManager`: Action-based cross-platform input layer for keyboard, gamepad, mobile touch buttons, `Spawner.Delay` tap/hold detection, `Debouncer.Raw` throttling, rebinding, live `.ActionCount`, and `Registry.InputManager`.
  - `PerformanceHUD`: Top-center client performance pill built declaratively with `Stocker`, displaying rolling-window FPS (`Pulse.Raw.Start`) and live server Ping with `TweenHandle` slide transitions, live `.Visible`/`.FPS`/`.Ping` properties, and fluent `:Show()`/`:Hide()`/`:Toggle()`.
  - `ProximityController`: `Observer`-driven continuous distance peek/auto-open UI (`Proximity Aura` / `Interaction Region`) & throttled zone audio/banner controller.
  - `SoundManager`: `SoundGroup` bus mixer with fluent bus controls, 2D/3D one-shots, pitch jitter, `DebrisGobbler` cleanup, and duplicate-safe music crossfading.
  - `TweenManager`: GUI tween utilities with `TweenManager.Create()` stateful `TweenHandle` (`:Play()`, `:IsCompleted()`/`.Completed`, `:PlayAsynchronously()`), `Offset`-preserving resizing, cancellable wiggles, Promise-backed `*Asynchronously` helpers, and `TweenManager.Raw`.
  - `VFX`: Typed `Promiser`-backed camera/instance `Shake` and Bezier `Cutscene` controller.

- **`Utility/` (28 modules across asynchronous primitives, OOP construction, nesting, introspection, instances, math & tables):**
  - **Asynchronous, Lifecycle, Nesting & OOP:**
    - `Nester`: Zero-dependency callable-table, live read-only computed property, and zero-closure `.Raw` accessor engine (`Wrap`, `Is`, `Unwrap`, `AttachProperties`, `AttachModuleProperties`, `AttachClassIndex`, `CreateRawAccessor`).
    - `Promiser`: Cancellable Promises with Knit-style `:Then()`, `:Tap()`, `:Catch()`, `:Finally()`, `:Timeout()`, `:Expect()`, `:AwaitStatus()`, live `.Status`/`.Pending`/`.Resolved`/`.Rejected`/`.Cancelled` properties, `Promiser.Raw`, plus `.Try()`, `.Defer()`, `.FromEvent()`, `.Any()`, `.All()`, `.AllSettled()`, `.Race()`, `.Retry()`, and frozen `Enumerated.PromiseStatus` states.
    - `Spawner`: Asynchronous task spawner & concurrency toolkit (`Run`/`Spawn`, `Defer`, `Delay`, `Wrap`, `WaitFor`, `FromEvent`, `Retry` with exponential backoff, bounded `MaximumConcurrency` / frame-budgeted `Batch`, auto-pruning `CreateScope()` with hierarchical `Scope:CreateChild()`, and `Spawner.Raw` / `Scope.Raw`).
    - `Constructor`: Modern OOP `Class` / `Service` / `Controller` factory supporting single inheritance (`Extends`/`Extend`), opt-in mixins (`TableOperations`, `Serializable`), `ComputedProperties`, `RawMethods` (`Instance.Raw:Method()`), automatic `_Janitor` / `Spawner` `_Scope` / `AutoSignals`, Knit-style `AsynchronousLifecycle` (`:Start():Then():Catch()`), declarative `Client` `Blink` endpoints, `Deconstruct`/`Clone`, and opt-in `BindMethods`.
    - `Bootstrapper`: Fluent `Register`/`RegisterList` + `Promiser`-returning `Start()`/`Boot()`, `WhenBooted()`, `Registered()`, `CloseHooks()`, live `.Booted`/`.ModuleCount` properties, `Registry.Bootstrapper`, reverse-order `Shutdown()`, and prioritized `game:BindToClose` hooks.
  - **Architecture & State:** `Blink` (schema-validated, rate-limited, buffer-capable networking with `InvokeServerAsynchronously`/`InvokeClientAsynchronously`, `Endpoint.Raw`, and `Registry.Blink`), `DataConstructor` (reactive dot-path typed state container with `Keys` + `DataConstructor.Raw`), `ECS` (Entity-Component-System world with fluent `:RegisterSystem():Start()`, live `.EntityCount`, and `ECS.Raw`), `Observer` (self-cleaning tag/player/character/attribute/property/child observers with live `.ActiveCount` and `Registry.Observer`), `Replicator` (`Heartbeat`-batched structured delta state synchronization with `WaitForStoreAsynchronously` and `Registry.Replicator`), `Serializer` (lossless Roblox DataType + JSON codec + `Serializer.Raw`), `Signal` (pooled coroutine linked-list signal with `:WaitAsynchronously()`, `.ConnectionCount`, and `Signal.Raw`), `StateMachine` (typed FSM with guarded transitions, live `.CurrentState`, fluent `:StartUpdating()`, and `StateMachine.Raw`), `Janitor` (lifecycle cleanup with hierarchical `:CreateChild()`/`:AddChild()`, `.TaskCount`, and `Janitor.Raw`), and `Table` (consolidated PascalCase deep clone/compare/freeze/merge/dot-path/flatten/expand/ensure/delete/walk/map/filter/difference/patch/shuffle library with `Enumerated.Table` sentinels and `Table.Raw`).
  - **Functions, Introspection & Runtime:** `Registry` (central decoupled introspection hub: `Registry.Logger()`, `Registry.Bootstrapper()`, `Registry.Blink()`, `Registry.Replicator()`, `Registry.Observer()`, `Registry.SoundManager()`, `Registry.Stocker()`, `Registry.Blunderer()`, `Registry.Ensurer()`, `Registry.Summary()`), `Logger` (bounded 1,000-entry history registry via `Logger.Registry` / `Registry.Logger`, `Nester`-wrapped `.Count` counters, and `Logger.Raw`), `Benchmarker` (warmup + sparse-argument micro-benchmarker), `Blunderer` (protected calls with sparse nil preservation, `Nester` counters, and `Blunderer.Raw`), `Ensurer` (typed assertions & rules with `'callable'` support, `Nester` counters, and `Ensurer.Raw`), `Pulse` (`RunService` interval/timeout/`RenderStep` scheduler with `Enumerated.Pulse` control flags, live `.Running`/`.Elapsed`, `Pulse.Raw`, and lazy `:ToPromise()`/`:Then()`/`:Catch()`/`:Finally()`), `Chronometrist` (`Workspace:GetServerTimeNow()` UTC clock with optional HTTP `Date` half-RTT calibration, `SynchronizeAsynchronously()`, live `.CurrentTime`/`.Offset`/`.DayKey`, and `Chronometrist.Raw`), and `Typewriter` (grapheme-safe typewriting with `TypewriteAsynchronously`/`LoadTranslatorAsynchronously`, fuzzy matching, localization).
  - **Instances & Math:** `Stocker` (declarative nested Roblox `Instance` hierarchy builder on top of `Cacher` with `Attributes`, `Tags`, `Events`, named `References`, off-tree batching, `Janitor` binding, `Capture()`, `Release()`, and `Stocker.Raw`), `Debouncer` (`os.clock()` cooldown tracker with `.ActiveCount`, `:GetActiveKeys()`, and `Debouncer.Raw`), `GetPlayer` (`Resolve` & `ResolveAsynchronously`), `SpatialCaster` (raycasts, cursor/screen casts, AoE detection, swept-hitbox melee engine, rotated OBB world bounds, Box/Cylinder/Ball containment, and 5-point grounded floor sampling), and `Mathematics` (combinatorics, Bezier interpolation, formatting, durations, seeded `Random.new()` streams, and `Mathematics.Raw`).

- **`Gameplay/` (6 modules):**
  - `ProfileManager`: Session-locked DataStore persistence with `MessagingService` lock handoff, DataStore Versioning rollback, `Pulse` autosave, `BadgeService` awards, and non-breaking `*Asynchronously` Promise counterparts.
  - `RegionSpawnerService`: Reusable grounded region spawner with 5-point floor sampling, spacing avoidance, hierarchical `Janitor:CreateChild()` replenish pools, and `TweenManager.Create()` (`TweenHandle`) rising/floating/rotating item tweens.
  - `CodesService`, `DayCycleService`, `SoftShutdownService`, `SummonService`.

- **`Generators/` (2 modules):**
  - `ObbyMapGenerator`: Seeded procedural obby generator with 3D bounding-box and vertical drop-skip corridor checks, `Cacher` construction, `Observer`-managed checkpoints, and `GenerateAsynchronously`/`ResetAsynchronously`.
  - `TerrainGenerator`: Seeded multi-octave fBm (`math.noise`) grid terrain generator with configurable biomes, cancellation-safe batching, and cancellable `GenerateAsynchronously`.

- **`Shared/` (31 modules):**
  - `Services` (full-name lazy service locator), `Constants/` (`CoordinateFrames`, `Dimensions`, `Enumerated`, `NumberNames`, `NumberOrdinals`, `NumberSuffixes`, `Settings`, `TimeSuffixes`), and `Gameplay/` typed schemas (`Codes`, `DatabaseName`, `Inventory/*`, `Player/*`, `Universe/*` + `UniverseIndex`).

- **`Adapted/` (5 credited third-party modules modified by Ervum):**
  - `HugeInteger` (adapted from `bigint.lua` by `empyreuma` + `123eee555`), `Cacher` (by `ToldFable`), `ViewportFitter` (`ViewportModel` by `EgoMoose`), and `DebrisGobbler` + `BinaryHeap` (by `verret001`). Original authors are credited at the top of each file.

### `Game/ServerScriptService/` & `Game/StarterPlayer/`
- **Server (`ServerScriptService/`):** `ServerBootstraper` (registers `Blink` session middleware using `DataService.Raw.GetProfile` + chainable `Bootstrapper.RegisterList(...):Start():Timeout(30.0):Tap(...):Catch(...)` logging boot time and `Registry.Count`) and 6 `Constructor.Service` modules (`DataService`, `EnemySpawnerService`, `SoftShutdownRunner`, `SummonServerService`, `WorldLoaderService`, `ZoneUnlockService`) with live `ComputedProperties`, `Registry` introspection providers, hierarchical `Janitor`/`Spawner` child scopes, `Stocker` VFX/remote trees, `TweenHandle` asynchronous drop animations, `Spawner.Batch` initial spawns, concurrent `Promiser.AllSettled` saves, and boundary-safe `.Raw` hot paths.
- **Client (`StarterPlayer/StarterPlayerScripts/`):** `ClientBootstrapper` and 8 `Constructor.Controller` modules (`AudioController`, `ClientDataController`, `InterfaceController`, `OverheadController`, `SprintController`, `TargetSelectionController`, `WorldVisualController`, `ZoneController`) using `Registry` providers, live `ComputedProperties`, non-blocking `Replicator.WaitForStoreAsynchronously()`, `Scope:WaitFor()`, declarative `Stocker` UI/wind-trail blueprints, `TweenHandle` animations, cascading child `Janitor`/`Spawner` lifecycles, and `.Raw` frame/debounce paths.

---

## Quick Example

```luau
--!strict

local ReplicatedStorage = game:GetService('ReplicatedStorage');
local Library = require(ReplicatedStorage:WaitForChild('Library'));

local Bootstrapper = Library.Module.Bootstrapper;
local Constructor = Library.Module.Constructor;
local Spawner = Library.Module.Spawner;
local Chronometrist = Library.Module.Chronometrist;

local Arena = Constructor.Class({
	Name                  = 'Arena',
	AutoJanitor           = true,
	AsynchronousLifecycle = true,
	AutoSignals           = { 'WaveStarted' },
	Defaults              = { Wave = 0, DayKey = '' },

	OnStart = function(self: any): ()
		self.Wave = 1;
		self.DayKey = Chronometrist.GetDayKey();
		self.WaveStarted:Fire(self.Wave);
	end,
});

local Match = Arena.New();

Match:Start()
	:Then(function(): ()
		return Spawner.Delay(2.0, function(): ()
			print(`Arena live for UTC day {Match.DayKey}`);
		end);
	end)
	:Catch(warn);

Bootstrapper.RegisterList({ MyServiceA, MyServiceB })
	:Start()
	:Then(function(ElapsedMilliseconds: number): ()
		print(`Booted in {string.format('%.1f', ElapsedMilliseconds)}ms`);
	end)
	:Catch(warn);
```

## License

MIT License, Yeryos Camún (Ervum), 2026. See [LICENSE](LICENSE) (third-party modules in `Game/ReplicatedStorage/Library/Adapted/` retain their original attributions).
