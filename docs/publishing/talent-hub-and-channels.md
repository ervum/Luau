# Roblox Portfolio Publishing Pack (Ready to Paste After Local Review)

> **Status:** Local-first build complete. Keep Roblox DMs and **Ecto Co.** outreach paused until you review everything locally, record the short Studio clips below, and publish your updated Talent Hub + Poseur links.

---

## 1. Roblox Talent Hub Profile Copy

### Headline
```
Luau Systems & Gameplay Scripter | DataStore Versioning, Procedural Generation & Modular UI
```

### About / Bio
```
17yo Luau & full-stack developer based in Argentina (GMT-3, aligned with US East Coast working hours). I write strict-typed (--!strict), zero-global modular systems, custom Studio tooling, and full client-server gameplay pipelines.

What I build regularly:
- Modular client UI frameworks (draggable/resizable window managers, proximity bottom-peek drawers, FPS/Ping HUDs, Bezier camera cutscenes)
- Hardened DataStore & player state pipelines (atomic UpdateAsync, native DataStore Versioning/rollback, strict allowlisted client replication)
- Seeded procedural generators (obby/stage generation with 3D anti-overlap + vertical drop-skip checks, multi-octave fBm terrain generators)
- Custom Roblox Studio external tooling (Silicon: Python HTTP long-polling two-way Luau + DataModel sync daemon)

Recent open-source proof:
- Luau: 93 strict Luau modules (~19.9k lines) in Silicon DataModel format (`Game/`) with unified `Library` lazy-loading, server/client Bootstrappers, zero `_G` globals, and credited third-party adaptations
- Silicon: Published Roblox Creator Store plugin (ID 130303466729127) & open-source CLI daemon

Rates & availability: Available 20-35 hrs/week. Preferred rails: PayPal, US bank transfer (DolarApp), or crypto.
```

### Skills Tags (Talent Hub)
`Scripting`, `Luau`, `User Interface`, `DataStores`, `Procedural Generation`, `Plugin Development`, `Optimization`

---

## 2. Talent Hub Project Experience Entries

### Project 1: Luau (Open-Source Roblox Framework & Generators)
- **Role:** Sole Developer / Architecture Refactor
- **Description:**
```
Extracted, bugfixed, and expanded 93 --!strict Luau modules (~19.9k lines) into a modular Roblox Studio DataModel architecture with unified Library lazy-loading and zero _G globals.

Highlights:
- Interface Suite: OOP WindowManager (per-window Janitor, Pulse dragging/resizing, parallax backgrounds, bottom-peek proximity drawers), DeclarativeUI reactive framework (Atoms/Computed/Effects), PerformanceHUD, InputManager, and Bezier VFX cutscenes.
- Networking, Lifecycle & Gameplay: Schema-validated Blink networking, Replicator delta sync, ECS world, finite StateMachine, Observer suite, SpatialCaster swept hitboxes, and session-locked ProfileManager with MessagingService handoff + DataStore Versioning rollback.
- Seeded Procedural Generators: ObbyMapGenerator (3D AABB + vertical drop-skip corridor checks) and multi-octave fBm TerrainGenerator with frame-budgeted chunk yielding.
- Third-party modules cleanly separated in Library/Adapted/ with original author credits (HugeInteger, Cacher, ViewportFitter, DebrisGobbler, BinaryHeap).
```
- **Link:** `https://github.com/ervum/Luau`

### Project 2: Silicon (Two-Way Studio <-> IDE Sync Tool)
- **Role:** Creator (Core Python & Luau Sync Engine)
- **Description:**
```
Built a two-way HTTP long-polling sync daemon connecting local IDEs and Roblox Studio using ScriptEditorService and HttpService. Syncs Source.[server|client|shared].luau files, Properties.yaml engine attributes/tags, and moves deletions into non-destructive Studio & OS Recycle Bins.

Wrote the core Python HTTP server and Luau sync logic by hand; later expanded ribbon packaging and docs with AI assistance. Includes APIService (7995685995) inside the plugin tree.
```
- **Links:**
  - Creator Store: `https://create.roblox.com/store/asset/130303466729127`
  - GitHub: `https://github.com/ervum/Silicon`

---

## 3. Roblox Creator Store Packaging Checklist
1. Open an empty baseplate in Roblox Studio.
2. Start Silicon (`python Silicon.py Import -p "C:\Dev\Luau\Game"`) so `ReplicatedStorage.Library`, `ServerScriptService`, and `StarterPlayer` build cleanly with all 93 strict modules.
3. Verify zero script errors in Studio Script Analysis / Output with `--!strict` enabled.
4. Right-click `Library` -> **Save to Roblox...** -> distribute as free model/package linking `https://github.com/ervum/Luau` and the DevForum post URL.

---

## 4. 3-Clip Studio Demo Recording Shot List (15-25 Seconds Each)
Keep clips crisp, 1080p/60fps, cursor visible, zero background music:
1. **Clip 1 (`ObbyMapGenerator` Seeded Generation & Anti-Overlap Proof):**
   - Zoom out overhead in Studio Play Solo / Run mode -> call `Generator:Generate(101)` then `Generator:Reset(nil, 202)` -> orbit to show non-overlapping multi-stage paths, checkpoints lighting up, and touching a checkpoint + resetting character to respawn there.
2. **Clip 2 (`WindowManager` UX + `PerformanceHUD` + `VFX` Camera Cutscene):**
   - Show top-center FPS/Ping HUD pill running -> drag/resize a window -> double-click handle to snap back to default size/position -> walk into a proximity part so the bottom-peek drawer slides up and drag it open -> trigger a smooth Bezier `VFX.Cutscene`.
3. **Clip 3 (`Silicon` Two-Way Live Sync):**
   - Side-by-side VS Code + Studio -> edit a line in a `.luau` file -> hit save -> show immediate live update inside Studio script editor without closing the tab.

---

## 5. Pre-Outreach Gate Check (Before Messaging Roblox Leads / Ecto Co.)
- [x] `C:\Dev\Luau` pushed to `https://github.com/ervum/Luau`
- [ ] `C:\Dev\Poseur` / live `Ervum.Poseur` web mirror deployed (GitHub Pages / Vercel from `C:\Dev\Ervum-Portfolio-Static`)
- [ ] DevForum posts published (`devforum-luau-systems.md`, optionally `devforum-silicon.md`)
- [ ] At least Clips 1 & 2 recorded and linked in DevForum + Talent Hub
- [ ] Manual Roblox verification completed in `#✅︱verify` inside Roblox Studio Community Discord when ready
