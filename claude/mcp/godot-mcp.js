#!/usr/bin/env node
// Starts the Godot MCP server (Coding-Solo/godot-mcp, MIT, from npm) for the
// Vibe IDE Godot plugin, with GODOT_PATH set to the Godot 4 it finds: the
// server itself only looks for `godot` on the PATH and a few fixed folders,
// which misses `godot4`, winget's install and ~/.local/bin on macOS.
//
// It looks where scripts/godot.sh and scripts/godot.ps1 look: $GODOT_PATH,
// `godot` and `godot4` on the PATH, then the usual install folders; the
// first Godot 4.x wins. `node godot-mcp.js --print-path` prints it and exits.
"use strict";

const { execFileSync, spawn } = require("child_process");
const fs = require("fs");
const os = require("os");
const path = require("path");

// Pinned: a new release of the server is picked up by a new plugin version.
const PACKAGE = "@coding-solo/godot-mcp@0.1.1";

const win = process.platform === "win32";
const home = os.homedir();

function onPath(name) {
  const exts = win ? (process.env.PATHEXT || ".EXE;.CMD;.BAT").split(";") : [""];
  for (const dir of (process.env.PATH || "").split(path.delimiter)) {
    if (!dir) continue;
    for (const ext of exts) {
      const p = path.join(dir, name + ext.toLowerCase());
      if (isFile(p)) return p;
    }
  }
  return null;
}

function isFile(p) {
  try {
    return fs.statSync(p).isFile();
  } catch {
    return false;
  }
}

function candidates() {
  const list = [];
  if (process.env.GODOT_PATH) list.push(process.env.GODOT_PATH);
  for (const n of ["godot", "godot4"]) {
    const p = onPath(n);
    if (p) list.push(p);
  }
  if (win) {
    const local = process.env.LOCALAPPDATA;
    if (local) {
      list.push(path.join(local, "Microsoft", "WinGet", "Links", "godot.exe"));
      const pkgs = path.join(local, "Microsoft", "WinGet", "Packages");
      let dirs = [];
      try {
        dirs = fs.readdirSync(pkgs).filter((d) => d.startsWith("GodotEngine.GodotEngine_"));
      } catch {}
      for (const d of dirs) {
        let files = [];
        try {
          files = fs.readdirSync(path.join(pkgs, d));
        } catch {}
        files
          .filter((f) => /^Godot_v4.*\.exe$/i.test(f) && !/_console\.exe$/i.test(f))
          .sort()
          .reverse()
          .forEach((f) => list.push(path.join(pkgs, d, f)));
      }
    }
    for (const pf of [process.env.ProgramFiles, process.env["ProgramFiles(x86)"]]) {
      if (!pf) continue;
      list.push(path.join(pf, "Godot", "Godot.exe"), path.join(pf, "Godot_4", "Godot.exe"));
    }
    list.push(path.join(home, "Godot", "Godot.exe"));
  } else {
    list.push(
      path.join(home, ".local", "bin", "godot"),
      "/usr/local/bin/godot",
      "/opt/homebrew/bin/godot",
      "/usr/bin/godot",
      "/snap/bin/godot",
      "/Applications/Godot.app/Contents/MacOS/Godot",
      path.join(home, "Applications", "Godot.app", "Contents", "MacOS", "Godot"),
    );
  }
  return list;
}

// On Windows, the console twin of a Godot executable (godot_console.exe,
// Godot_v4.x_win64_console.exe), which prints where it's asked to.
function consoleTwin(exe) {
  if (!win) return exe;
  const twin = exe.replace(/\.exe$/i, "_console.exe");
  return twin !== exe && isFile(twin) ? twin : exe;
}

// The version a Godot binary reports, or null.
function versionOf(exe) {
  try {
    const out = execFileSync(consoleTwin(exe), ["--version"], {
      encoding: "utf8",
      timeout: 10000,
      stdio: ["ignore", "pipe", "ignore"],
      windowsHide: true,
    });
    return out.split(/\r?\n/)[0].trim() || null;
  } catch {
    return null;
  }
}

function findGodot() {
  for (const c of candidates()) {
    if (!isFile(c)) continue;
    const v = versionOf(c);
    if (v && v.startsWith("4.")) return c;
  }
  return null;
}

// npx, run with this Node (no shell, which Windows needs for npx.cmd).
function npx() {
  const dir = path.dirname(process.execPath);
  for (const cli of [
    path.join(dir, "node_modules", "npm", "bin", "npx-cli.js"),
    path.join(dir, "..", "lib", "node_modules", "npm", "bin", "npx-cli.js"),
  ]) {
    if (isFile(cli)) return { command: process.execPath, args: [cli], shell: false };
  }
  return { command: "npx", args: [], shell: win };
}

const godot = findGodot();
if (process.argv.includes("--print-path")) {
  if (!godot) {
    console.error("Godot 4 not found");
    process.exit(1);
  }
  console.log(godot);
  process.exit(0);
}

// npm's notices stay out of the server's output.
const env = { ...process.env, npm_config_update_notifier: "false", npm_config_fund: "false" };
if (godot) {
  env.GODOT_PATH = godot;
} else {
  console.error(
    "[vibe-godot] Godot 4 not found: install it in Vibe IDE (Settings > Server setup), or set GODOT_PATH.",
  );
}

const run = npx();
const child = spawn(run.command, [...run.args, "-y", PACKAGE], {
  env,
  stdio: "inherit",
  shell: run.shell,
  windowsHide: true,
});
for (const sig of ["SIGINT", "SIGTERM", "SIGHUP"]) {
  process.on(sig, () => child.kill(sig));
}
child.on("error", (e) => {
  console.error(`[vibe-godot] couldn't start ${PACKAGE}: ${e.message}`);
  process.exit(1);
});
child.on("exit", (code, signal) => process.exit(code ?? (signal ? 1 : 0)));
