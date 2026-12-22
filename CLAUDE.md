# vibe-godot: notes for Claude sessions

This repository **is a Vibe IDE plugin** (Godot 4 support), installed into
Vibe IDE from its GitHub URL (Settings → Plugins → Install
`https://github.com/John-Willikers/vibe-godot`). It is not a Godot project
and not part of the vibe-ide repo: vibe-ide's `docs/plugins.md` is the
format's spec, and its `plugins/unity/` is the sibling plugin this one
mirrors. Read `docs/plugins.md` (in a vibe-ide checkout, or
https://github.com/John-Willikers/vibe-ide/blob/master/docs/plugins.md)
before changing `plugin.toml`.

## Layout

- `plugin.toml`: the manifest (schema 1).
- `claude/`: the Claude Code plugin passed to sessions with `--plugin-dir`.
  `.mcp.json` runs `mcp/godot-mcp.js`, which finds Godot 4, sets
  `GODOT_PATH`, and starts `npx -y @coding-solo/godot-mcp@<pinned>`. The
  skill is `skills/godot-project/SKILL.md`.
- `scripts/godot.sh` (Linux/macOS, POSIX `sh`) and `scripts/godot.ps1`
  (Windows PowerShell 5.1): twins with the same subcommands and messages.
  **Change both together**, and the Godot lookup in `godot-mcp.js` too.
- `templates/`: what `git-setup` merges into a project.
- `ci/manifest-check/`: a Rust program using vibe-ide's `vibe-plugin` and
  `vibe-run` crates (git dependency at a pinned `rev`).
- `tests/`: `godot_sh_test.sh` and `godot_ps1_test.ps1`, against a fake
  `godot` that logs its arguments.

## Rules of `plugin.toml` (from docs/plugins.md)

- **Top-level keys (`schema`, `name`, `version`, `description`, `homepage`,
  `claude_plugin`) go before the first `[table]`**, or TOML puts them in
  that table and the loader refuses them.
- Unknown keys anywhere are errors. Names (`name`, requirement `id`, module
  `name`) are 1–64 of `a-z0-9-`. Paths are relative, no `..`.
- A requirement has exactly one of `check`, `path`, `any_of`; a check gets
  10 seconds and runs in the plugin folder with `VIBE_PLUGIN_DIR` and
  `VIBE_PROJECTS` set.
- Run module templates: `{worktree}`, `{plugin_dir}`, `{target.<key>}`;
  values are inserted already quoted (don't add quotes); literal braces are
  `{{ }}`. `run = { unix = "...", windows = "..." }`: `unix` runs in `sh`,
  `windows` in `cmd.exe` (so no `%` or `"` in values there). Every
  `{target.<key>}` is a parameter a target may set; give it a `defaults`
  entry unless it's required.
- All modules here are `run_on = "host"`: no `image`, no containers. The
  editor must start **detached** (setsid / `open -n` / WMI), since the next
  run stops the previous one with everything it started.
- Anything from a project (scene paths, preset names, outputs) is checked
  before it reaches a `godot` command line: paths stay inside the project,
  nothing starts with `-`, no line breaks.

## Versions and releases

- The version is in **`plugin.toml` and `claude/.claude-plugin/plugin.json`**:
  bump both (CI checks they match). Tag releases `vX.Y.Z` on `master`.
- Vibe IDE's **Update** installs the latest `master`, so `master` must
  always load: run the checks below before merging.
- To check against a newer Vibe IDE, bump `rev` in
  `ci/manifest-check/Cargo.toml` (both crates) and run `cargo update` there.
- Bumping the pinned `@coding-solo/godot-mcp` version: update `PACKAGE` in
  `claude/mcp/godot-mcp.js` and the tool table in the skill if its tools
  changed.

## How to test

```sh
sh tests/godot_sh_test.sh                                 # helper, fake godot
cargo run --manifest-path ci/manifest-check/Cargo.toml    # manifest loads, targets plan
node claude/mcp/godot-mcp.js --print-path                 # which Godot the MCP server gets
```

`godot.ps1` is tested on Windows only (CI's `scripts-windows` job); on this
Linux server it can't run, so push and read the CI result
(`gh run list`, `gh run view --log-failed`).

To try a change in a real Vibe IDE before releasing: in Settings →
Plugins, **Remove** the installed `godot` (a plugin of the same name from
another source is refused), then Install the session's worktree folder (an
absolute path on the server), or
`https://github.com/John-Willikers/vibe-godot#<branch>` once pushed. Remove
it and install the plain GitHub URL again afterwards.

Manual test steps (needs a desktop with Godot) are in `README.md`.
