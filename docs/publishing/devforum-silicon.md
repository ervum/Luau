<!--
  PUBLISH CHECKLIST (LOCAL DRAFT - DO NOT POST YET):
  1. Ensure https://github.com/ervum/Silicon has clean README/push state when ready
  2. Record a short 15-20s bidirectional sync clip (VS Code edit -> live Studio update + Recycle Bin safety)
  Target category: #resources:community-resources
-->

# [Open Source] Silicon: Lightweight Two-Way HTTP Sync Daemon for Roblox Studio (Python + Luau)

Hey everyone, sharing **Silicon**, a lightweight two-way sync tool I built between Roblox Studio and local editors using a Python HTTP long-polling daemon and a companion Studio plugin.

## Links
- **Roblox Creator Store Plugin:** https://create.roblox.com/store/asset/130303466729127
- **GitHub:** https://github.com/ervum/Silicon

---

## Why I Built It
I wanted a fast local sync loop where:
1. Edits in Roblox Studio stream straight to local files via `ScriptEditorService` without having to close tabs.
2. Local file edits patch Studio scripts live without breaking cursor/editor focus.
3. Instances and folders store human-readable `Properties.yaml` / `Properties.json` metadata (`CFrame`, `Size`, `Color`, `__Attributes__`, `__Tags__`) next to `.server.luau` / `.client.luau` / `.shared.luau` source files.
4. Deletions are reversible: deleting on disk moves Studio objects into `ReplicatedStorage/Silicon/Recycle Bin`, and pruning in Studio sends local files to the OS Recycle Bin / Trash instead of wiping them permanently.

*(Honest note on development: I wrote the core Python HTTP sync server and Luau export/import engine by hand first, and later used AI tools to help polish the plugin ribbon layout, packaging scripts, and documentation.)*

---

## Quick Setup
1. Install Python 3.9+ with `requests` and `pyyaml`:
   ```bash
   pip install requests pyyaml
   ```
2. Install the [Silicon Studio Plugin](https://create.roblox.com/store/asset/130303466729127) and allow local HTTP requests for localhost in Studio.
3. Start the sync mode you want from `Silicon.py` (or `bin/Silicon.bat`):
   ```bash
   python Silicon.py Bidirectional
   ```
4. Click the matching button in Studio's **Silicon** plugin toolbar (`Bidirectional`, `Bidirectional from Roblox`, `Bidirectional from IDE`, `All Descendants`, `Export`, or `Import`).

### CLI Flags
- `--Target`, `-p`: Workspace export folder (defaults to `Silicon/Game`)
- `--Settings`, `-s`: Custom `Settings.yaml` path
- `--Host`, `-H`: HTTP host (defaults to `localhost`)
- `--Port`, `-P`: HTTP port (defaults to `6969`)
- `--Script`, `-S`: Scope sync to a single script and its ancestry

---

## On-Disk Structure
Each instance maps cleanly to a folder containing `Properties.yaml` plus script source when applicable:
- `Source.server.luau` (`Script`)
- `Source.client.luau` (`LocalScript`)
- `Source.shared.luau` (`ModuleScript`)

`AllDescendants` syncs every child under `game` (Workspace, UI, Folders, Models), while standard modes keep ancestry lean around scripts only.

---

## Credits & Dependencies
- **APIService** (`7995685995`, bundled inside the Studio plugin dependency tree)
- Built-in Roblox `ScriptEditorService` and `HttpService`
- Python `requests` + `pyyaml`

MIT License. Happy to hear feedback if you test it on macOS, Linux, or multi-place setups.
