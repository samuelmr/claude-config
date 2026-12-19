#!/bin/bash
# Upstream issue drafts of a project: <main checkout>/.claude/drafts/issues/, kept out of git.
# Usage: issues.sh dir | list | body <file>
set -u

main=$(git worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')
if [ -z "$main" ]; then
  echo "Not inside a git repository." >&2
  exit 1
fi
dir="$main/.claude/drafts/issues"

# A draft starts with "# <title>", then a line "Repo: <owner/name> · Fix branch: <url> · Posted: <url or ->".
meta() { sed -n '3s/.*'"$1"': \([^·]*\).*/\1/p' "$2" | sed 's/ *$//'; }

case "${1:-}" in
  dir)
    # Creates the folder, excludes .claude/drafts/ from the project's git, prints the path.
    mkdir -p "$dir"
    exclude="$(git -C "$main" rev-parse --git-common-dir)/info/exclude"
    case "$exclude" in /*) ;; *) exclude="$main/$exclude" ;; esac
    mkdir -p "$(dirname "$exclude")"
    grep -qxF '.claude/drafts/' "$exclude" 2>/dev/null || echo '.claude/drafts/' >>"$exclude"
    echo "$dir"
    ;;
  list)
    # Prints the checklist: one line per draft, posted ones ticked.
    ls "$dir"/*.md >/dev/null 2>&1 || { echo "No drafts in $dir"; exit 0; }
    for f in "$dir"/*.md; do
      title=$(sed -n '1s/^# //p' "$f")
      repo=$(meta Repo "$f")
      posted=$(meta Posted "$f")
      if [ -n "$posted" ] && [ "$posted" != "-" ]; then
        echo "- [x] ${repo:-?} · $title · $posted"
      else
        echo "- [ ] ${repo:-?} · $title · $(basename "$f")"
      fi
    done
    ;;
  body)
    # Prints the issue body (everything after the header) for gh issue create --body-file -.
    f="${2:-}"
    [ -f "$f" ] || { echo "Usage: issues.sh body <file>" >&2; exit 2; }
    sed '1,4d' "$f"
    ;;
  *)
    echo "Usage: issues.sh dir | list | body <file>" >&2
    exit 2
    ;;
esac
