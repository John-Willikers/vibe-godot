# vibe-godot

The **Godot 4** plugin for [Vibe IDE](https://github.com/John-Willikers/vibe-ide).
Projects that enable it get:

- **Claude's Godot tools**: the [Coding-Solo/godot-mcp](https://github.com/Coding-Solo/godot-mcp)
  MCP server (run the project and read its output, create scenes, add
  nodes, set sprites, UIDs) and a `godot-project` skill with Godot's
  conventions (GDScript static typing, scenes and resources, UIDs,
  autoloads, input map, Run targets).
- **▶ Run targets**: `editor` (opens the editor on the session's worktree,
  detached), `play` (the main scene, or any scene), `export` (a release
  build with an export preset), `import` (fills `.godot/` in a fresh
  worktree) and `git-setup` (Godot's `.gitignore` and `.gitattributes`).
- **Server setup checks**: Godot 4, Node.js (for the MCP server) and Git LFS,
  each with an install button.

The plugin format is described in vibe-ide's
[`docs/plugins.md`](https://github.com/John-Willikers/vibe-ide/blob/master/docs/plugins.md).

## Install

In Vibe IDE, open **Settings → Plugins**, paste this into **Install** and
press it:

```
https://github.com/John-Willikers/vibe-godot
```

The list then shows `godot` 0.1.0 with its source and commit. **Update**
there fetches the latest `master` again. A given version:
`https://github.com/John-Willikers/vibe-godot#v0.1.0`.

Then, in **Settings → Plugins → Projects**, switch it on for a Godot project
(the page offers it for any project with a `project.godot`). That writes
`.vibe/plugins.toml` and, if the project has none, a `.vibe/run.toml` with
the five targets; commit both.

## What's in here

| Path | What |
|---|---|
| `plugin.toml` | The manifest: detect, requirements, Claude plugin, Run modules |
| `claude/` | The Claude Code plugin (`vibe-godot`): `.mcp.json`, `mcp/godot-mcp.js`, `skills/godot-project/` |
| `scripts/godot.sh`, `scripts/godot.ps1` | Helpers (Linux/macOS, Windows): find Godot 4, `check`, `install`, `path`, `open`, `play`, `export`, `import`, `git-setup` |
| `templates/` | The `.gitignore` and `.gitattributes` `git-setup` merges into a project |
| `ci/manifest-check/` | Loads `plugin.toml` with Vibe IDE's loader and plans every Run target |
| `tests/` | Helper tests against a fake `godot` |

**Finding Godot.** The helpers and the MCP wrapper look in `$GODOT_PATH`,
then `godot` and `godot4` on the `PATH`, then the usual install folders
(`~/.local/bin/godot`, `/usr/local/bin`, `/opt/homebrew/bin`, `/snap/bin`,
`/Applications/Godot.app`; on Windows winget's `Links` and `Packages`
folders, `Program Files\Godot`); the first Godot **4.x** wins. Set
`GODOT_PATH` for anything else.

**Installing Godot** (Settings → Server setup): winget
`GodotEngine.GodotEngine` on Windows, `brew install --cask godot` on macOS,
and on Linux `scripts/godot.sh install`, which downloads the latest official
build (or `GODOT_VERSION=4.8`), checks it against the release's
`SHA512-SUMS.txt`, and links it as `~/.local/bin/godot`.

**Run modules** (for your own `.vibe/run.toml` targets):

| Module | Parameters (default) |
|---|---|
| `godot-editor` | none |
| `godot-play` | `scene`: `res://...tscn` or a path relative to the project (`""`: the main scene) |
| `godot-export` | `preset` (`""`: the first in `export_presets.cfg`), `output` (`""`: the preset's export path) |
| `godot-import` | none (Godot 4.2+) |
| `godot-git-setup` | none |

```toml
[[target]]
name = "play-level-2"
module = "godot-play"
scene = "res://levels/level_2.tscn"

[[target]]
name = "export-windows"
module = "godot-export"
preset = "Windows Desktop"
output = "builds/windows/MyGame.exe"
```

Exporting needs an `export_presets.cfg` (Project → Export in the editor;
commit it) and the export templates of your Godot version (Editor → Manage
Export Templates); the helper says which is missing.

## Manual test

1. **Settings → Plugins → Install** `https://github.com/John-Willikers/vibe-godot`:
   it shows `godot` 0.1.0 and the commit.
2. Make a new Godot 4 project, `git init`, commit, add it to Vibe IDE:
   Settings → Plugins → Projects offers *"This looks like a Godot project"*
   → enable. `.vibe/plugins.toml` and `.vibe/run.toml` (5 targets) are
   written; commit them.
3. **Settings → Server setup**: Godot 4 and Node.js are green (install them
   there if red).
4. Start a Claude session in the project: `/mcp` lists
   `plugin:vibe-godot:godot`, and the `godot-project` skill is there. Ask
   Claude to run the project and read its output.
5. ▶ **editor** opens Godot on the session's worktree (and stays open when
   you run something else); ▶ **play** runs the main scene; ▶ **export**
   builds with a preset (after adding one and the export templates).
6. In the `vibe-godot` project in Vibe IDE, bump the version to 0.1.1 in a
   session (`plugin.toml` and `claude/.claude-plugin/plugin.json`), merge,
   push; **Update** in Settings → Plugins picks it up.

## Development

```sh
sh tests/godot_sh_test.sh                                 # Linux, macOS
powershell -NoProfile -File tests\godot_ps1_test.ps1      # Windows
cargo run --manifest-path ci/manifest-check/Cargo.toml    # manifest + Run targets
```

CI runs all three (Ubuntu, macOS, Windows). See [`CLAUDE.md`](CLAUDE.md)
for the rules a change must keep.

## License

MIT. The Godot MCP server it starts is [Coding-Solo/godot-mcp](https://github.com/Coding-Solo/godot-mcp) (MIT), fetched from npm by `npx`.
