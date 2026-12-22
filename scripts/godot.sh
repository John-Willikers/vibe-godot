#!/bin/sh
# Helper of the Vibe IDE Godot plugin, for Linux and macOS (scripts/godot.ps1
# is the Windows one). It finds Godot 4 and drives it.
#
#   godot.sh check                      Setup: is Godot 4 installed?
#   godot.sh install                    Setup: install it (Linux: the official
#                                       build into ~/.local/bin; macOS: brew)
#   godot.sh path                       The Godot 4 binary it uses
#   godot.sh open <project>             Run: open the project in the editor
#   godot.sh play <project> [scene]     Run: run the main scene, or <scene>
#   godot.sh export <project> [preset] [output]
#                                       Run: export a release build
#   godot.sh import <project>           Run: import the assets (fills .godot/)
#   godot.sh git-setup <project>        Run: Godot .gitignore and .gitattributes
#
# Godot is looked for in $GODOT_PATH, then `godot` and `godot4` on the PATH,
# then the usual install folders; the first Godot 4.x wins.
set -u

plugin_dir=$(cd "$(dirname "$0")/.." && pwd)

say() { printf '%s\n' "$*"; }
die() { printf '%s\n' "$*" >&2; exit 1; }

not_on_windows() {
  # Git Bash's sh on Windows: the PowerShell script does this there.
  [ "${OS:-}" != "Windows_NT" ] || die "On Windows, scripts/godot.ps1 does this."
}

# Where Godot may be, best first, one per line.
candidates() {
  [ -n "${GODOT_PATH:-}" ] && printf '%s\n' "$GODOT_PATH"
  for n in godot godot4; do
    command -v "$n" 2>/dev/null
  done
  printf '%s\n' \
    "$HOME/.local/bin/godot" \
    /usr/local/bin/godot \
    /opt/homebrew/bin/godot \
    /usr/bin/godot \
    /snap/bin/godot \
    /Applications/Godot.app/Contents/MacOS/Godot \
    "$HOME/Applications/Godot.app/Contents/MacOS/Godot"
}

# The version a Godot binary reports (4.8.stable.official.abc1234), or
# nothing when it doesn't run.
version_of() {
  "$1" --version 2>/dev/null | tr -d '\r' | head -n 1 | sed 's/[[:space:]]*$//'
}

# Sets $godot and $godot_version to the first Godot 4.x found; returns 1
# (with $other set to a non-4 Godot found, if any) when there is none.
find_godot() {
  godot="" godot_version="" other=""
  list=$(candidates)
  # (A here-document, not a pipe: the loop runs in this shell.)
  while IFS= read -r c; do
    [ -n "$c" ] && [ -f "$c" ] && [ -x "$c" ] || continue
    v=$(version_of "$c")
    case $v in
      4.*) godot=$c godot_version=$v; return 0 ;;
      ?*) [ -n "$other" ] || other="$c ($v)" ;;
    esac
  done <<EOF
$list
EOF
  return 1
}

need_godot() {
  find_godot && return 0
  if [ -n "$other" ]; then
    die "Found $other, but the Godot plugin needs Godot 4: install it in Settings > Server setup."
  fi
  die "Godot 4 isn't installed: install it in Settings > Server setup (Godot plugin), or set GODOT_PATH."
}

need_project() {
  [ -f "$1/project.godot" ] || die "$1 is not a Godot project (no project.godot)."
}

cmd_check() {
  not_on_windows
  if find_godot; then
    say "Godot $godot_version ($godot)"
  elif [ -n "$other" ]; then
    say "Found $other, but the plugin needs Godot 4"
    exit 1
  else
    say "Godot 4 isn't installed"
    exit 1
  fi
}

cmd_path() {
  not_on_windows
  need_godot
  say "$godot"
}

# Linux: the official build from GitHub (the latest, or $GODOT_VERSION like
# 4.8 or 4.8.1), checked against the release's SHA512-SUMS.txt, into
# ~/.local/share/vibe-godot/<tag>/, linked as ~/.local/bin/godot.
# $GODOT_RELEASES_URL replaces the download site (tests).
cmd_install() {
  not_on_windows
  case "$(uname -s)" in
    Linux) ;;
    Darwin)
      command -v brew >/dev/null 2>&1 || die "Install Homebrew (https://brew.sh), then run this again."
      exec brew install --cask godot
      ;;
    *) die "Install Godot 4 from https://godotengine.org/download, then set GODOT_PATH." ;;
  esac
  case "$(uname -m)" in
    x86_64|amd64) arch=x86_64 ;;
    aarch64|arm64) arch=arm64 ;;
    *) die "No official Godot build for $(uname -m): build it from source, then set GODOT_PATH." ;;
  esac
  command -v curl >/dev/null 2>&1 || die "Installing Godot needs curl."
  base=${GODOT_RELEASES_URL:-https://github.com/godotengine/godot/releases/download}
  if [ -n "${GODOT_VERSION:-}" ]; then
    tag="$GODOT_VERSION-stable"
  else
    say "Looking up the latest Godot release..."
    tag=$(curl -fsSL https://api.github.com/repos/godotengine/godot/releases/latest |
      sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
  fi
  printf '%s\n' "$tag" | grep -Eqx '4(\.[0-9]+)+-stable' || die "Not a Godot 4 release: ${tag:-(none found)}"
  name="Godot_v${tag}_linux.$arch"
  zip="$name.zip"
  tmp=$(mktemp -d) || exit 1
  trap 'rm -rf "$tmp"' EXIT
  say "Downloading $zip..."
  curl -fL --retry 3 -o "$tmp/$zip" "$base/$tag/$zip" || die "Couldn't download $base/$tag/$zip"
  curl -fsSL --retry 3 -o "$tmp/SHA512-SUMS.txt" "$base/$tag/SHA512-SUMS.txt" || die "Couldn't download the release's SHA512-SUMS.txt"
  want=$(awk -v f="$zip" '$2 == f { print $1 }' "$tmp/SHA512-SUMS.txt")
  [ -n "$want" ] || die "$zip isn't in the release's SHA512-SUMS.txt"
  if command -v sha512sum >/dev/null 2>&1; then
    got=$(sha512sum "$tmp/$zip" | cut -d' ' -f1)
  else
    got=$(shasum -a 512 "$tmp/$zip" | cut -d' ' -f1)
  fi
  [ "$got" = "$want" ] || die "$zip doesn't match its SHA-512 in SHA512-SUMS.txt: not installed."
  if command -v unzip >/dev/null 2>&1; then
    unzip -q -o "$tmp/$zip" -d "$tmp/x" || die "Couldn't unpack $zip"
  elif command -v python3 >/dev/null 2>&1; then
    python3 -m zipfile -e "$tmp/$zip" "$tmp/x" || die "Couldn't unpack $zip"
  else
    die "Unpacking Godot needs unzip (or python3): sudo apt-get install -y unzip"
  fi
  [ -f "$tmp/x/$name" ] || die "$zip has no $name in it"
  dest="$HOME/.local/share/vibe-godot/$tag"
  mkdir -p "$dest" "$HOME/.local/bin" || exit 1
  mv -f "$tmp/x/$name" "$dest/$name" && chmod +x "$dest/$name" || exit 1
  ln -sf "$dest/$name" "$HOME/.local/bin/godot" || exit 1
  say "Installed Godot ${tag%-stable} as $HOME/.local/bin/godot"
  case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) say "(~/.local/bin isn't on the PATH: the plugin finds Godot there anyway.)" ;;
  esac
}

# The app bundle a macOS Godot binary is in, if any.
app_of() {
  r=$1
  command -v realpath >/dev/null 2>&1 && r=$(realpath "$1" 2>/dev/null || printf '%s' "$1")
  case $r in
    */Contents/MacOS/*) printf '%s\n' "${r%%/Contents/MacOS/*}" ;;
    *) return 1 ;;
  esac
}

cmd_open() {
  p=${1:?usage: godot.sh open <project>}
  need_project "$p"
  need_godot
  say "Opening $p in Godot $godot_version"
  # Start the editor on its own, outside this run: the next run (Play,
  # Export...) stops this one and everything it started.
  case "$(uname -s)" in
    Darwin)
      if app=$(app_of "$godot"); then
        exec open -n -a "$app" --args --path "$p" --editor
      fi
      ;;
    *)
      if command -v setsid >/dev/null 2>&1; then
        (cd "$p" && setsid -f "$godot" --path "$p" --editor </dev/null >/dev/null 2>&1) || exit 1
        say "The editor is starting."
        return 0
      fi
      ;;
  esac
  say "(starting it as part of this run: the next run closes the editor)"
  cd "$p" && exec "$godot" --path "$p" --editor
}

# The res:// path of scene $1 (res://a/b.tscn or a/b.tscn) in project $2,
# or fails: it must end in .tscn or .scn, use /, fit on one line, have no
# '..', '.' or empty parts, and exist in the project.
check_scene() {
  rel=${1#res://}
  case $rel in
    *.tscn|*.scn) ;;
    *) die "The scene must be a .tscn or .scn path like res://levels/level_1.tscn (got: $1)." ;;
  esac
  case $rel in
    *\\*|*'
'*) die "The scene path must use / and fit on one line (got: $1)." ;;
  esac
  case /$rel/ in
    */../*|*/./*|*//*) die "The scene path must be inside the project, with no '..', '.' or empty parts (got: $1)." ;;
  esac
  [ -f "$2/$rel" ] || die "No scene $1 in $2."
  printf 'res://%s\n' "$rel"
}

cmd_play() {
  p=${1:?usage: godot.sh play <project> [scene]}
  scene=${2:-}
  need_project "$p"
  if [ -n "$scene" ]; then
    scene=$(check_scene "$scene" "$p") || exit 1
  elif ! grep -q '^run/main_scene=' "$p/project.godot"; then
    die "The project has no main scene: set one in Project > Project Settings > Application > Run, or give the target a scene."
  fi
  need_godot
  say "Running ${scene:-the main scene} with Godot $godot_version"
  cd "$p" || exit 1
  if [ -n "$scene" ]; then
    exec "$godot" --path "$p" "$scene"
  fi
  exec "$godot" --path "$p"
}

# "<name>\t<export_path>" per preset of export_presets.cfg ($1), in order.
presets() {
  tr -d '\r' < "$1" | awk '
    /^\[/ { in_preset = ($0 ~ /^\[preset\.[0-9]+\]$/); next }
    in_preset && /^name="/ { n = $0; sub(/^name="/, "", n); sub(/"$/, "", n); name[++count] = n }
    in_preset && /^export_path="/ { e = $0; sub(/^export_path="/, "", e); sub(/"$/, "", e); path[count] = e }
    END { for (i = 1; i <= count; i++) printf "%s\t%s\n", name[i], path[i] }
  '
}

# Where the export templates of Godot version $1 (4.8.stable.official.x)
# go: next to Godot when it is self-contained, else the user data folder.
templates_dir() {
  tv=$(printf '%s' "$1" | sed -n 's/^\([0-9][0-9.]*\.[a-z][a-z0-9]*\)\..*/\1/p')
  [ -n "$tv" ] || tv=$1
  case $1 in *.mono.*) tv="$tv.mono" ;; esac
  d=$(dirname "$godot")
  if [ -e "$d/._sc_" ] || [ -e "$d/_sc_" ]; then
    printf '%s\n' "$d/editor_data/export_templates/$tv"
  elif [ "$(uname -s)" = Darwin ]; then
    printf '%s\n' "$HOME/Library/Application Support/Godot/export_templates/$tv"
  else
    printf '%s\n' "${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/$tv"
  fi
}

cmd_export() {
  p=${1:?usage: godot.sh export <project> [preset] [output]}
  preset=${2:-}
  out=${3:-}
  need_project "$p"
  cfg="$p/export_presets.cfg"
  [ -f "$cfg" ] || die "No export_presets.cfg: add an export preset in the editor (Project > Export), then commit export_presets.cfg."
  list=$(presets "$cfg")
  [ -n "$list" ] || die "export_presets.cfg has no presets: add one in the editor (Project > Export)."
  tab=$(printf '\t')
  if [ -z "$preset" ]; then
    preset=$(printf '%s\n' "$list" | head -n 1 | cut -f1)
  fi
  line=$(printf '%s\n' "$list" | awk -F "$tab" -v n="$preset" '$1 == n { print; exit }')
  if [ -z "$line" ]; then
    die "No export preset \"$preset\" in export_presets.cfg. Presets: $(printf '%s\n' "$list" | cut -f1 | paste -sd, - | sed 's/,/, /g')"
  fi
  if [ -z "$out" ]; then
    out=$(printf '%s\n' "$line" | cut -f2)
    [ -n "$out" ] || die "Preset \"$preset\" has no export path: set one in the editor, or give the target an output."
  fi
  case $out in
    -*) die "The output must be a file path (got: $out)." ;;
    *'
'*) die "The output must fit on one line." ;;
  esac
  need_godot
  t=$(templates_dir "$godot_version")
  [ -d "$t" ] || die "No export templates for Godot $godot_version (looked in $t): install them in the editor (Editor > Manage Export Templates), then run this again."
  # Godot needs the output's folder to exist; a relative output is in the project.
  case $out in
    /*) dir=$(dirname "$out") ;;
    *) dir="$p/$(dirname "$out")" ;;
  esac
  mkdir -p "$dir" || exit 1
  say "Exporting \"$preset\" to $out"
  cd "$p" || exit 1
  exec "$godot" --headless --path "$p" --export-release "$preset" "$out"
}

cmd_import() {
  p=${1:?usage: godot.sh import <project>}
  need_project "$p"
  need_godot
  case $godot_version in
    4.0.*|4.1.*) die "Importing from the command line needs Godot 4.2 or newer (this is $godot_version): open the editor instead." ;;
  esac
  say "Importing $p with Godot $godot_version"
  cd "$p" || exit 1
  exec "$godot" --headless --path "$p" --import
}

# Append the lines of template $1 missing from file $2 (blank lines and
# comments aside), or copy it when $2 doesn't exist.
merge_lines() {
  tpl=$1 dest=$2
  if [ ! -e "$dest" ]; then
    cp "$tpl" "$dest"
    say "Created $(basename "$dest")"
    return
  fi
  added=0
  missing=$(while IFS= read -r line; do
    line=$(printf '%s' "$line" | tr -d '\r')
    # ("(pattern)": macOS's bash 3.2 can't parse a bare one inside $(...).)
    case "$line" in (''|'#'*) continue ;; esac
    tr -d '\r' < "$dest" | grep -qxF -- "$line" || printf '%s\n' "$line"
  done < "$tpl")
  if [ -n "$missing" ]; then
    # Make sure the file ends with a line break first.
    [ -z "$(tail -c 1 "$dest")" ] || printf '\n' >> "$dest"
    printf '\n# Added by the Vibe IDE Godot plugin\n%s\n' "$missing" >> "$dest"
    added=$(printf '%s\n' "$missing" | wc -l | tr -d ' ')
  fi
  say "$(basename "$dest"): $added line(s) added"
}

cmd_git_setup() {
  p=${1:?usage: godot.sh git-setup <project>}
  cd "$p" || exit 1
  merge_lines "$plugin_dir/templates/godot.gitignore" .gitignore
  merge_lines "$plugin_dir/templates/godot.gitattributes" .gitattributes
  if git lfs version >/dev/null 2>&1; then
    git lfs install --local >/dev/null && say "Git LFS is on for this repository."
  else
    say "Git LFS isn't installed: install it in Settings > Server setup, then run this again."
  fi
  say "Review and commit .gitignore and .gitattributes. Files committed before"
  say "keep their old form; moving them to LFS rewrites history (git lfs migrate)."
}

case "${1:-}" in
  check) cmd_check ;;
  install) cmd_install ;;
  path) cmd_path ;;
  open) shift; cmd_open "$@" ;;
  play) shift; cmd_play "$@" ;;
  export) shift; cmd_export "$@" ;;
  import) shift; cmd_import "$@" ;;
  git-setup) shift; cmd_git_setup "$@" ;;
  *) die "usage: godot.sh check|install|path|open <project>|play <project> [scene]|export <project> [preset] [output]|import <project>|git-setup <project>" ;;
esac
