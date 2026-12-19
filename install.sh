#!/bin/bash
# Links this repo's skills, hooks and global CLAUDE.md into ~/.claude. Safe to re-run.
# An existing file that isn't already our link is moved aside to <name>.bak-<date>.
set -eu
repo="$(cd "$(dirname "$0")" && pwd)"
claude="$HOME/.claude"
stamp=$(date +%Y%m%d-%H%M%S)

link() {
  src="$1" dst="$2"
  if [ -L "$dst" ] && [ "$(readlink "$dst")" = "$src" ]; then
    return
  fi
  if [ -e "$dst" ] || [ -L "$dst" ]; then
    mv "$dst" "$dst.bak-$stamp"
    echo "moved aside: $dst.bak-$stamp"
  fi
  ln -s "$src" "$dst"
  echo "linked: $dst"
}

mkdir -p "$claude/skills" "$claude/hooks"
link "$repo/CLAUDE.md" "$claude/CLAUDE.md"
for s in "$repo"/skills/*/; do
  link "${s%/}" "$claude/skills/$(basename "$s")"
done
for h in "$repo"/hooks/*; do
  link "$h" "$claude/hooks/$(basename "$h")"
done

# Ignore worktrees under .claude/worktrees/ in every repo. Unignored, a `git add -A` in the
# main checkout would stage each one as an embedded repository.
ignore=$(git config --global --get core.excludesFile || true)
ignore="${ignore/#\~/$HOME}"
[ -n "$ignore" ] || ignore="${XDG_CONFIG_HOME:-$HOME/.config}/git/ignore"
mkdir -p "$(dirname "$ignore")"
if ! grep -qxF '.claude/worktrees/' "$ignore" 2>/dev/null; then
  echo '.claude/worktrees/' >>"$ignore"
  echo "ignored .claude/worktrees/ in $ignore"
fi

# Register the hooks in settings.json once each (settings.json itself stays machine-local).
# python3 comes with the Command Line Tools that git needs; jq may be missing. The new file
# replaces settings.json only once it has been written completely.
settings="$claude/settings.json"
[ -f "$settings" ] || echo '{}' >"$settings"
python3 - "$settings" "$stamp" <<'PY'
import json, shutil, sys
path, stamp = sys.argv[1], sys.argv[2]
wanted = [  # (event, matcher, command)
    ("PreToolUse", "Bash", "~/.claude/hooks/bash-guard.sh"),
    ("PostToolUse", "Bash", "~/.claude/hooks/post-push-runs.sh"),
]
with open(path) as f:
    settings = json.load(f)
added = []
for event, matcher, cmd in wanted:
    entries = settings.setdefault("hooks", {}).setdefault(event, [])
    if any(h.get("command") == cmd for entry in entries for h in entry.get("hooks", [])):
        continue
    entries.append({"matcher": matcher, "hooks": [{"type": "command", "command": cmd}]})
    added.append(cmd.rsplit("/", 1)[-1])
if not added:
    sys.exit(0)
shutil.copy2(path, f"{path}.bak-{stamp}")
with open(f"{path}.tmp", "w") as f:
    json.dump(settings, f, indent=2, ensure_ascii=False)
    f.write("\n")
shutil.move(f"{path}.tmp", path)
print(f"added {', '.join(added)} to settings.json (backup: {path}.bak-{stamp})")
PY
