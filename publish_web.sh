#!/usr/bin/env bash
# Rebuild the Godot web export and push it to the gh-pages branch (GitHub Pages).
# Usage: ./publish_web.sh
# Requires: Godot 4.3+ (`godot` on PATH, or $GODOT), git, and gh (or GH_TOKEN
# for a credential helper). Never pass a token on the command line or in a remote URL.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)

if [ -f "$SCRIPT_DIR/godot/project.godot" ]; then
  # Workspace layout: /workspace/90s-kid/{godot,web,publish_web.sh}
  PROJECT_DIR="$SCRIPT_DIR/godot"
  WEB_DIR="$SCRIPT_DIR/web"
  REPO_DIR="$SCRIPT_DIR/godot"
elif [ -f "$SCRIPT_DIR/project.godot" ]; then
  # Repo layout: this script lives in the project root
  PROJECT_DIR="$SCRIPT_DIR"
  WEB_DIR="${WEB_DIR:-$SCRIPT_DIR/../web}"
  REPO_DIR="$SCRIPT_DIR"
else
  echo "Could not find project.godot next to this script or in ./godot/" >&2
  exit 1
fi

GODOT_BIN=${GODOT:-}
if [ -z "$GODOT_BIN" ]; then
  for c in godot godot4 "$HOME/bin/godot"; do
    if command -v "$c" >/dev/null 2>&1; then GODOT_BIN=$(command -v "$c"); break; fi
    if [ -x "$c" ]; then GODOT_BIN=$c; break; fi
  done
fi
if [ -z "$GODOT_BIN" ] || [ ! -x "$GODOT_BIN" ]; then
  echo "Godot not found. Put it on PATH or set GODOT=/path/to/godot" >&2
  exit 1
fi

if [ ! -d "$REPO_DIR/.git" ]; then
  echo "No git repo at $REPO_DIR" >&2
  exit 1
fi

mkdir -p "$WEB_DIR"
echo "Exporting Web release to $WEB_DIR ..."
# Import first so a fresh checkout has .godot/, then export.
# Don't fail the whole script if import prints warnings.
"$GODOT_BIN" --headless --path "$PROJECT_DIR" --import >/dev/null 2>&1 || true
"$GODOT_BIN" --headless --path "$PROJECT_DIR" --export-release "Web" "$WEB_DIR/index.html"
cp -f "$PROJECT_DIR/web_shell/manifest.json" \
      "$PROJECT_DIR/web_shell/apple-touch-icon.png" \
      "$PROJECT_DIR/web_shell/icon-512.png" \
      "$WEB_DIR/"
touch "$WEB_DIR/.nojekyll"

# Size check (GitHub's hard limit is 100 MB per file)
python3 - << PY
import os, sys
root = os.environ.get("WEB_DIR") or "$WEB_DIR"
limit = 100 * 1024 * 1024
over = []
for name in os.listdir(root):
    path = os.path.join(root, name)
    if os.path.isfile(path):
        size = os.path.getsize(path)
        print(f"  {size:10d}  {name}")
        if size > limit:
            over.append((name, size))
if over:
    print("ERROR: files over 100 MB:", over, file=sys.stderr)
    sys.exit(1)
PY

# Push to gh-pages using a detached worktree so main stays checked out.
WORKTREE=$(mktemp -d /tmp/90s-kid-pages.XXXXXX)
cleanup() { git -C "$REPO_DIR" worktree remove --force "$WORKTREE" >/dev/null 2>&1 || rm -rf "$WORKTREE"; }
trap cleanup EXIT

if git -C "$REPO_DIR" show-ref --verify --quiet refs/heads/gh-pages || \
   git -C "$REPO_DIR" show-ref --verify --quiet refs/remotes/origin/gh-pages; then
  git -C "$REPO_DIR" fetch origin gh-pages >/dev/null 2>&1 || true
  git -C "$REPO_DIR" worktree add --force "$WORKTREE" gh-pages
else
  git -C "$REPO_DIR" worktree add --force -B gh-pages "$WORKTREE" --orphan
fi

# Replace the branch contents with the new export (keep .git).
find "$WORKTREE" -mindepth 1 -maxdepth 1 ! -name '.git' -exec rm -rf {} +
cp -a "$WEB_DIR/." "$WORKTREE/"
touch "$WORKTREE/.nojekyll"

git -C "$WORKTREE" add -A
if git -C "$WORKTREE" diff --cached --quiet; then
  echo "No changes to publish."
  exit 0
fi
git -C "$WORKTREE" -c user.useConfigOnly=true commit -m "Publish web build $(date -u +%Y-%m-%dT%H:%MZ)"

# Credential helper reads GH_TOKEN from the environment; it is never written
# to a file or a remote URL.
git -C "$WORKTREE" \
  -c "credential.helper=" \
  -c "credential.helper=!f() { echo username=x-access-token; echo password=\${GH_TOKEN}; }; f" \
  push -u origin gh-pages

echo "Pushed gh-pages. Live at https://tombanville.github.io/90s-kid/"
