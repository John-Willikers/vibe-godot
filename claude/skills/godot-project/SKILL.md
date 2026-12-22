---
name: godot-project
description: How to work in this Godot 4 project from Vibe IDE - run it and read its output through the Godot MCP tools, GDScript style with static typing, how scenes (.tscn), resources (.tres), UIDs, autoloads and the input map work, which files never to edit, and how to add ▶ Run targets. Use for any change to a Godot project (scenes, nodes, GDScript, resources, project settings, exports).
---

# Working in a Godot 4 project (Vibe IDE)

This session works in its own git worktree of a Godot 4 project (the folder
with `project.godot`). Godot is reached through the **Godot MCP server**
(Coding-Solo/godot-mcp) that the Vibe IDE Godot plugin adds; its tools are
named `mcp__plugin_vibe-godot_godot__<tool>`. Every tool takes
`projectPath`: always pass **this worktree's full path**, never another
checkout of the project.

| Tool | Use it to |
|---|---|
| `get_godot_version`, `get_project_info` | Check the Godot version and the project's name, main scene and layout first |
| `run_project` (optional `scene`), `get_debug_output`, `stop_project` | Run the game (or one scene), read its output and errors, stop it |
| `create_scene`, `add_node`, `load_sprite`, `save_scene` | Make a scene, add nodes with properties, set a Sprite2D's texture, save (or save as a variant) |
| `get_uid`, `update_project_uids` | Read a file's UID; re-save resources so their UIDs are written (Godot 4.4+) |
| `export_mesh_library` | Turn a 3D scene into a MeshLibrary for GridMap |
| `launch_editor` | Open the editor (prefer the user's ▶ Run **editor** target) |

If the tools are missing, run `/mcp` and check `plugin:vibe-godot:godot`; it
needs Node.js and Godot 4 (Settings → Server setup, Godot plugin). If the
server says it can't find Godot, set `GODOT_PATH` or install Godot there.

## Before you start

1. Read `project.godot`: the Godot version it was made with
   (`config/features`), the main scene (`run/main_scene`), autoloads
   (`[autoload]`), the input map (`[input]`) and the renderer. APIs differ
   between 4.x versions: check the docs of that version
   (`https://docs.godotengine.org/en/4.x/`, or `/en/stable/`).
2. A fresh worktree has no `.godot/` folder (it's never committed), so the
   first run imports every asset. If something fails on missing imports, run
   the ▶ Run **import** target, or `godot --headless --path <worktree>
   --import` (Godot 4.2+).
3. After a change, run the game or the scene you touched (`run_project`,
   then `get_debug_output`) and read the errors before calling it done. A
   script parse error shows there, or with `godot --headless --path
   <worktree> --check-only --script res://path/to/script.gd`.

## Files: what to edit, what never to touch

- **Never edit or commit `.godot/`.** It's the editor's cache (imports,
  UID cache, editor settings): Godot rebuilds it.
- **Keep the `*.uid` files** (Godot 4.4+, one next to each script and
  shader) and commit them with their file. Scenes refer to scripts and
  resources by `uid://...`; a lost `.uid` file breaks those references.
  Moving or renaming a file: move its `.uid` (and `.import`) file with it,
  or do it in the editor's FileSystem dock, which updates references.
- **`*.import` files are committed** (they hold import settings); the
  imported data they point to lives in `.godot/imported/`.
- **`.tscn` and `.tres` are text, but Godot owns them.** Prefer the MCP
  tools (`add_node`, `save_scene`...) or the editor. When you must edit one
  by hand, keep its format exactly: the `[gd_scene load_steps=... format=3
  uid="uid://..."]` header, `[ext_resource ... id="..."]` entries referenced
  as `ExtResource("id")`, `[sub_resource ... id="..."]` as
  `SubResource("id")`, `[node name="..." type="..." parent="..."]` with
  `parent="."` for the root's children. Keep ids unique, update
  `load_steps` when adding resources, and run the scene afterwards to prove
  it still loads.
- **`project.godot`** may be edited by hand (it's an INI-like file), but
  keep its sections and value syntax; the editor rewrites it on save.
- **`export_presets.cfg`** is made by the editor (Project → Export); commit
  it so exports work in other checkouts. Never put credentials in it
  (keystore passwords go in `.godot/export_credentials.cfg`, not committed).

## GDScript

- **Static typing everywhere**: `var speed: float = 200.0`, `func
  take_damage(amount: int) -> void:`, typed arrays `Array[Enemy]`, typed
  dictionaries `Dictionary[String, int]` (4.4+). Use `:=` only when the type
  is obvious from the right side.
- Style (the official GDScript style guide): tabs, `snake_case` for
  functions, variables and files (`player_controller.gd`), `PascalCase` for
  `class_name` and node names, `CONSTANT_CASE` for constants, signals in the
  past tense (`health_changed`). Order: `class_name`, `extends`, doc
  comment, signals, enums, constants, `@export` vars, public vars, private
  vars (`_name`), `@onready` vars, `_init`, `_ready`, `_process`, other
  virtuals, public methods, private methods.
- **One script per node**, attached to the node it drives; reusable logic
  goes in its own node (a child component) or a `class_name` script, not a
  second script on the same node.
- Get children with `@onready var sprite: Sprite2D = $Sprite2D` (or `%Name`
  for scene-unique nodes) instead of `get_node()` calls in `_process`.
- Prefer signals for "something happened" (call down, signal up); connect
  them in code (`button.pressed.connect(_on_button_pressed)`) or in the
  scene, not both.
- `@export` what designers should tune; `@tool` scripts run in the editor,
  so guard them with `Engine.is_editor_hint()`.

## Autoloads and the input map

- Autoloads (singletons) are in `project.godot` under `[autoload]`:
  `GameState="*res://autoload/game_state.gd"` (the `*` makes it a global by
  that name). Add one only for truly global state or services.
- Input actions live in `[input]` in `project.godot`. Use actions
  (`Input.is_action_pressed("jump")`), never raw keys in gameplay code. The
  event lines are long serialized objects: add actions in the editor
  (Project → Project Settings → Input Map) or ask the user to, unless you
  copy an existing entry's format exactly.

## Run targets (`.vibe/run.toml`)

The ▶ Run view's targets live in `.vibe/run.toml` at the repository root.
Without that file the project gets the Godot plugin's suggested targets
(`editor`, `play`, `export`, `import`, `git-setup`); once the file exists,
**only its targets show**, so a new `run.toml` should keep the ones the
user still wants. When asked to add or change a Godot target, write a
`[[target]]` that uses one of these modules:

| Module | Does | Parameters (default) |
|---|---|---|
| `godot-editor` | Opens the project in the Godot editor, on its own (later runs don't close it) | none |
| `godot-play` | Runs the game: the main scene, or `scene` | `scene`: `res://...tscn` or a path relative to the project (`""`: the main scene) |
| `godot-export` | Exports a release build with an export preset (headless) | `preset`: a preset name from `export_presets.cfg` (`""`: the first one); `output`: the file to write, relative to the project (`""`: the preset's export path) |
| `godot-import` | Imports the assets headless (fills `.godot/` in a fresh worktree) | none |
| `godot-git-setup` | Adds Godot's `.gitignore` and `.gitattributes` (LF, Git LFS for binary assets) | none |

Rules (the Run view refuses a target that breaks one, and says why):

- A target has a `name` and a `module`, plus only that module's parameters
  from the table, and optionally `env = { KEY = "value" }`. **Unknown keys
  are refused** (`scene` on a `godot-export` target, a typo such as
  `scenes`...).
- A target using a module **may not set `build`, `run`, `image`,
  `dockerfile`, `setup`, `ports` or `artifacts`**: the module brings its own
  command.
- **All of these are host targets** (they run on the user's computer, where
  Godot is): don't set `run_on`, or set it to `"host"`.
- **Names use only letters, digits, `-`, `_` and `.`** (no spaces), and are
  unique in the file.
- `scene` ends in `.tscn` or `.scn`, uses `/` (never `\`), has no `..`, and
  must exist: check the project's scenes (`find . -name '*.tscn' -not -path
  './.godot/*'`) rather than guessing.
- `preset` must match a `name="..."` of `export_presets.cfg` exactly, and
  exporting needs the export templates of this Godot version (Editor →
  Manage Export Templates).

One Play target per scene the user works in, next to the plain `play`, and
one export per platform:

```toml
[[target]]
name = "editor"
module = "godot-editor"

[[target]]
name = "play"
module = "godot-play"

[[target]]
name = "play-level-2"
module = "godot-play"
scene = "res://levels/level_2.tscn"

[[target]]
name = "play-ui-sandbox"
module = "godot-play"
scene = "res://ui/ui_sandbox.tscn"

[[target]]
name = "export-windows"
module = "godot-export"
preset = "Windows Desktop"
output = "builds/windows/MyGame.exe"

[[target]]
name = "export-linux"
module = "godot-export"
preset = "Linux"
output = "builds/linux/MyGame.x86_64"

[[target]]
name = "import"
module = "godot-import"
```

## Shell alternative

Godot's own command line works from the shell too (`godot` may be called
`godot4`, or only be found by the plugin's helper: `sh <plugin>/scripts/
godot.sh path`). Always pass `--path <this worktree>`; add `--headless` for
anything that doesn't need a window: `--import`, `--export-release <preset>
<path>`, `--check-only --script <res://...>`, `-s <script>` to run a
`SceneTree`/`MainLoop` script.
