//! `cargo run -- <plugin folder>` (default: this repository's root): loads
//! the plugin with `vibe_plugin::Plugin::load`, checks what this plugin is
//! meant to declare, and plans every Run target it suggests (plus a few
//! with parameters) for both host shells, as the Run view would.

use std::path::{Path, PathBuf};
use std::process::ExitCode;

use vibe_run::{Modules, PlanContext, Shell};

const SUGGESTED: &[(&str, &str)] = &[
    ("editor", "godot-editor"),
    ("play", "godot-play"),
    ("export", "godot-export"),
    ("import", "godot-import"),
    ("git-setup", "godot-git-setup"),
];

/// Targets with parameters, as a project's .vibe/run.toml would have them.
const RUN_TOML: &str = r#"
[[target]]
name = "play-level-2"
module = "godot-play"
scene = "res://levels/level 2.tscn"

[[target]]
name = "export-windows"
module = "godot-export"
preset = "Windows Desktop"
output = "builds/windows/My Game.exe"
"#;

fn main() -> ExitCode {
    let dir = std::env::args_os()
        .nth(1)
        .map(PathBuf::from)
        .unwrap_or_else(|| Path::new(env!("CARGO_MANIFEST_DIR")).join("../.."));
    match check(&dir) {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("error: {e}");
            ExitCode::FAILURE
        }
    }
}

fn check(dir: &Path) -> Result<(), String> {
    let plugin = vibe_plugin::Plugin::load(dir).map_err(|e| e.to_string())?;
    let m = &plugin.manifest;
    println!("loaded {} {} from {}", m.name, m.version, dir.display());

    ensure(m.name == "godot", "the plugin is named `godot`")?;
    ensure(m.detect.files == ["project.godot"], "[detect] files = [\"project.godot\"]")?;
    ensure(m.claude_plugin.as_deref() == Some("claude"), "claude_plugin = \"claude\"")?;
    let ids: Vec<_> = m.requires.iter().map(|r| r.id.as_str()).collect();
    ensure(ids == ["godot", "node", "git-lfs"], "requires godot, node and git-lfs")?;
    for r in &m.requires {
        ensure(
            r.install.windows.is_some() && r.install.macos.is_some() && r.install.linux.is_some(),
            &format!("requirement {} installs on every OS", r.id),
        )?;
    }

    let modules = Modules::with_plugins([&plugin]);
    let suggested = modules.suggested();
    let got: Vec<_> = suggested
        .iter()
        .map(|t| (t.name.as_str(), t.module.as_deref().unwrap_or("")))
        .collect();
    ensure(got == SUGGESTED, &format!("suggests {SUGGESTED:?} (got {got:?})"))?;

    let extra = vibe_run::parse(RUN_TOML).map_err(|e| e.to_string())?.targets;
    let worktree = Path::new("/home/me/games/my game");
    for shell in [Shell::Posix, Shell::Cmd] {
        let cx = PlanContext {
            worktree,
            host_shell: shell,
        };
        for t in suggested.iter().chain(&extra) {
            let p = modules
                .plan(t, &cx)
                .map_err(|e| format!("{shell:?}: target {}: {e}", t.name))?;
            ensure(
                p.run_on == vibe_run::RunOn::Host,
                &format!("target {} runs on the host", t.name),
            )?;
            let run = p.run.ok_or(format!("target {} has no run command", t.name))?;
            println!("{shell:?} {}: {run}", t.name);
        }
    }

    // The Claude plugin's files.
    let claude = dir.join("claude");
    for f in [
        ".claude-plugin/plugin.json",
        ".mcp.json",
        "mcp/godot-mcp.js",
        "skills/godot-project/SKILL.md",
    ] {
        ensure(claude.join(f).is_file(), &format!("claude/{f} exists"))?;
    }
    let pj = std::fs::read_to_string(claude.join(".claude-plugin/plugin.json"))
        .map_err(|e| e.to_string())?;
    ensure(
        pj.contains("\"name\": \"vibe-godot\""),
        "claude/.claude-plugin/plugin.json is named vibe-godot",
    )?;
    ensure(
        pj.contains(&format!("\"version\": \"{}\"", m.version)),
        "claude/.claude-plugin/plugin.json has plugin.toml's version",
    )?;
    println!("ok");
    Ok(())
}

fn ensure(ok: bool, what: &str) -> Result<(), String> {
    if ok { Ok(()) } else { Err(format!("expected: {what}")) }
}
