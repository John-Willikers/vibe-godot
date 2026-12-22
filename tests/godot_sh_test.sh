#!/bin/sh
# Tests of scripts/godot.sh (and the MCP wrapper's Godot lookup) against a
# fake `godot` that logs its arguments. Run: sh tests/godot_sh_test.sh
set -u

repo=$(cd "$(dirname "$0")/.." && pwd)
script="$repo/scripts/godot.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

failures=0
passed=0
fail() { printf 'FAIL: %s\n' "$*"; failures=$((failures + 1)); }
pass() { passed=$((passed + 1)); }

# The fake: `--version` prints $FAKE_GODOT_VERSION, anything else is logged
# to $GODOT_LOG.
mkdir -p "$tmp/bin" "$tmp/godot3"
cat > "$tmp/bin/godot" <<'EOF'
#!/bin/sh
if [ "${1:-}" = --version ]; then
  echo "${FAKE_GODOT_VERSION:-4.8.stable.official.abc1234}"
  exit 0
fi
printf '%s|' "$@" >> "$GODOT_LOG"
printf '\n' >> "$GODOT_LOG"
exit 0
EOF
chmod +x "$tmp/bin/godot"
cp "$tmp/bin/godot" "$tmp/godot3/godot"

log="$tmp/godot.log"
base_path="/usr/bin:/bin"

# run <PATH prefix> <args...>: runs the helper with HOME in $tmp/home, the
# fake's log in $log; output in $out, status in $status.
run() {
  pre=$1; shift
  : > "$log"
  out=$(env -u OS -u GODOT_PATH -u XDG_DATA_HOME HOME="$tmp/home" GODOT_LOG="$log" \
    PATH="${pre:+$pre:}$base_path" ${extra_env:-} sh "$script" "$@" 2>&1)
  status=$?
}
extra_env=""

expect_ok() { [ "$status" -eq 0 ] && pass || fail "$1: exit $status: $out"; }
expect_fail() { [ "$status" -ne 0 ] && pass || fail "$1: should fail: $out"; }
expect_out() {
  case $out in *"$2"*) pass ;; *) fail "$1: output lacks \"$2\": $out" ;; esac
}
expect_log() {
  got=$(cat "$log")
  [ "$got" = "$2" ] && pass || fail "$1: godot got \"$got\", want \"$2\""
}

mkdir -p "$tmp/home"

# A Godot project with a main scene and a second scene.
proj="$tmp/my game"
mkdir -p "$proj/levels"
cat > "$proj/project.godot" <<'EOF'
config_version=5

[application]

config/name="My Game"
run/main_scene="res://main.tscn"
config/features=PackedStringArray("4.8")
EOF
echo '[gd_scene format=3]' > "$proj/main.tscn"
echo '[gd_scene format=3]' > "$proj/levels/level 2.tscn"

# --- check ---
run "$tmp/bin" check
expect_ok "check finds godot on the PATH"
expect_out "check" "Godot 4.8.stable.official.abc1234 ($tmp/bin/godot)"

run "" check
expect_fail "check without Godot"
expect_out "check without Godot" "isn't installed"

extra_env="FAKE_GODOT_VERSION=3.6.stable.official.x"
run "$tmp/godot3" check
expect_fail "check with Godot 3 only"
expect_out "check with Godot 3 only" "needs Godot 4"
extra_env=""

# GODOT_PATH wins, and a Godot 3 on the PATH doesn't hide a Godot 4.
cp "$tmp/bin/godot" "$tmp/custom-godot"
extra_env="GODOT_PATH=$tmp/custom-godot"
run "" check
expect_ok "check with GODOT_PATH"
expect_out "check with GODOT_PATH" "($tmp/custom-godot)"
extra_env=""

mkdir -p "$tmp/home/.local/bin"
cp "$tmp/bin/godot" "$tmp/home/.local/bin/godot"
run "" path
expect_ok "path finds ~/.local/bin/godot"
expect_out "path" "$tmp/home/.local/bin/godot"
rm -f "$tmp/home/.local/bin/godot"

# --- open (detached) ---
run "$tmp/bin" open "$proj"
expect_ok "open"
expect_out "open" "Opening $proj in Godot 4.8"
i=0
while [ ! -s "$log" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
expect_log "open starts the editor" "--path|$proj|--editor|"

run "$tmp/bin" open "$tmp/home"
expect_fail "open a folder that isn't a Godot project"
expect_out "open a non-project" "not a Godot project"

# --- play ---
run "$tmp/bin" play "$proj" ""
expect_ok "play the main scene"
expect_log "play the main scene" "--path|$proj|"

run "$tmp/bin" play "$proj" "levels/level 2.tscn"
expect_ok "play a relative scene"
expect_log "play a relative scene" "--path|$proj|res://levels/level 2.tscn|"

run "$tmp/bin" play "$proj" "res://levels/level 2.tscn"
expect_ok "play a res:// scene"
expect_log "play a res:// scene" "--path|$proj|res://levels/level 2.tscn|"

# (Scenes outside the project exist, so only the path rule refuses them.)
echo '[gd_scene format=3]' > "$tmp/outside.tscn"
echo '[gd_scene format=3]' > "$tmp/x.tscn"
for bad in "../outside.tscn" "res://../x.tscn" "levels/./level 2.tscn" "levels//level 2.tscn" \
  'levels\level 2.tscn' "main.gd" "--script x.tscn" "/etc/x.tscn" "missing.tscn"; do
  run "$tmp/bin" play "$proj" "$bad"
  expect_fail "play refuses scene $bad"
  expect_log "play never runs godot for $bad" ""
done

noscene="$tmp/no-main"
mkdir -p "$noscene"
printf 'config_version=5\n' > "$noscene/project.godot"
run "$tmp/bin" play "$noscene" ""
expect_fail "play without a main scene"
expect_out "play without a main scene" "no main scene"

# --- export ---
run "$tmp/bin" export "$proj" "" ""
expect_fail "export without export_presets.cfg"
expect_out "export without presets" "No export_presets.cfg"

cat > "$proj/export_presets.cfg" <<'EOF'
[preset.0]

name="Linux"
platform="Linux"
runnable=true
export_path="builds/linux/game.x86_64"

[preset.0.options]

name="not a preset name"
binary_format/embed_pck=false

[preset.1]

name="Windows Desktop"
platform="Windows Desktop"
export_path=""

[preset.1.options]
EOF

run "$tmp/bin" export "$proj" "" ""
expect_fail "export without export templates"
expect_out "export without templates" "Manage Export Templates"
expect_log "export without templates never runs godot" ""

if [ "$(uname -s)" = Darwin ]; then
  mkdir -p "$tmp/home/Library/Application Support/Godot/export_templates/4.8.stable"
else
  mkdir -p "$tmp/home/.local/share/godot/export_templates/4.8.stable"
fi
run "$tmp/bin" export "$proj" "" ""
expect_ok "export the first preset to its export path"
expect_log "export the first preset" "--headless|--path|$proj|--export-release|Linux|builds/linux/game.x86_64|"
[ -d "$proj/builds/linux" ] && pass || fail "export creates the output folder"

run "$tmp/bin" export "$proj" "Windows Desktop" ""
expect_fail "export a preset with no export path and no output"
expect_out "export without a path" "has no export path"

run "$tmp/bin" export "$proj" "Windows Desktop" "out/My Game.exe"
expect_ok "export a named preset"
expect_log "export a named preset" "--headless|--path|$proj|--export-release|Windows Desktop|out/My Game.exe|"

run "$tmp/bin" export "$proj" "not a preset name" ""
expect_fail "export an unknown preset"
expect_out "export an unknown preset" "Presets: Linux, Windows Desktop"

run "$tmp/bin" export "$proj" "Linux" "--quit"
expect_fail "export refuses an output starting with -"

# --- import ---
run "$tmp/bin" import "$proj"
expect_ok "import"
expect_log "import" "--headless|--path|$proj|--import|"

extra_env="FAKE_GODOT_VERSION=4.1.3.stable.official.x"
run "$tmp/bin" import "$proj"
expect_fail "import with Godot 4.1"
expect_out "import with Godot 4.1" "4.2 or newer"
extra_env=""

# --- git-setup ---
gitp="$tmp/gitp"
mkdir -p "$gitp"
run "" git-setup "$gitp"
expect_ok "git-setup"
cmp -s "$gitp/.gitignore" "$repo/templates/godot.gitignore" && pass || fail "git-setup copies .gitignore"
cmp -s "$gitp/.gitattributes" "$repo/templates/godot.gitattributes" && pass || fail "git-setup copies .gitattributes"
run "" git-setup "$gitp"
expect_out "git-setup again adds nothing" ".gitignore: 0 line(s) added"

printf 'node_modules/\n.godot/' > "$gitp/.gitignore"
run "" git-setup "$gitp"
grep -qx 'node_modules/' "$gitp/.gitignore" && pass || fail "git-setup keeps the user's lines"
[ "$(grep -cx '.godot/' "$gitp/.gitignore")" = 1 ] && pass || fail "git-setup doesn't repeat .godot/"
grep -qx 'export_credentials.cfg' "$gitp/.gitignore" && pass || fail "git-setup adds missing lines"
grep -qx '# Added by the Vibe IDE Godot plugin' "$gitp/.gitignore" && pass || fail "git-setup marks what it added"

# --- install (Linux), from a fake release site ---
if [ "$(uname -s)" = Linux ] && command -v python3 >/dev/null 2>&1; then
  case "$(uname -m)" in x86_64|amd64) arch=x86_64 ;; *) arch=arm64 ;; esac
  name="Godot_v4.8-stable_linux.$arch"
  rel="$tmp/releases/4.8-stable"
  mkdir -p "$rel"
  cp "$tmp/bin/godot" "$tmp/$name"
  (cd "$tmp" && python3 -c "import sys, zipfile; z = zipfile.ZipFile(sys.argv[1], 'w'); z.write(sys.argv[2]); z.close()" "$rel/$name.zip" "$name")
  (cd "$rel" && sha512sum "$name.zip" > SHA512-SUMS.txt)
  extra_env="GODOT_VERSION=4.8 GODOT_RELEASES_URL=file://$tmp/releases"
  run "" install
  expect_ok "install"
  [ -x "$tmp/home/.local/bin/godot" ] && pass || fail "install links ~/.local/bin/godot"
  extra_env=""
  run "" check
  expect_ok "check after install"

  rm -f "$tmp/home/.local/bin/godot"
  printf '%0128d  %s\n' 0 "$name.zip" > "$rel/SHA512-SUMS.txt"
  extra_env="GODOT_VERSION=4.8 GODOT_RELEASES_URL=file://$tmp/releases"
  run "" install
  expect_fail "install refuses a download that doesn't match its checksum"
  [ ! -e "$tmp/home/.local/bin/godot" ] && pass || fail "a bad download isn't installed"

  extra_env="GODOT_VERSION=3.6 GODOT_RELEASES_URL=file://$tmp/releases"
  run "" install
  expect_fail "install refuses Godot 3"
  extra_env=""
fi

# --- the MCP wrapper's lookup ---
if command -v node >/dev/null 2>&1; then
  mkdir -p "$tmp/bin4"
  cp "$tmp/bin/godot" "$tmp/bin4/godot4"
  got=$(env -u GODOT_PATH HOME="$tmp/home" PATH="$tmp/bin4:$(dirname "$(command -v node)"):$base_path" \
    node "$repo/claude/mcp/godot-mcp.js" --print-path 2>&1)
  [ "$got" = "$tmp/bin4/godot4" ] && pass || fail "godot-mcp.js finds godot4: $got"
  got=$(env FAKE_GODOT_VERSION=3.6.stable HOME="$tmp/home" PATH="$tmp/godot3:$(dirname "$(command -v node)"):$base_path" \
    node "$repo/claude/mcp/godot-mcp.js" --print-path 2>&1)
  [ "$got" = "Godot 4 not found" ] && pass || fail "godot-mcp.js skips Godot 3: $got"
fi

printf '%d passed, %d failed\n' "$passed" "$failures"
[ "$failures" -eq 0 ]
