#!/bin/bash
# PostToolUse hook for Claude's Bash calls: after a git push, show the repo's latest GitHub
# Actions runs to Claude, as a nudge to watch them. Never blocks; any failure stays silent.
input=$(cat)
# Perl and its JSON::PP ship with macOS, so the hook needs no jq.
field() { printf '%s' "$input" | perl -MJSON::PP -0777 -e '$v = eval { decode_json(<STDIN>) } // {}; print(($ARGV[0] eq "cwd" ? $v->{cwd} : $v->{tool_input}{command}) // "")' "$1"; }
cmd=$(field command)
printf '%s' "$cmd" | grep -Eq '\bgit( -C [^ ]+)? push\b' || exit 0
printf '%s' "$cmd" | grep -Eq -- '(--dry-run|\s-n\b)' && exit 0
command -v gh >/dev/null || exit 0

# Run gh where the push happened: `git -C dir` or a leading `cd dir &&`, else the session cwd.
dir=$(field cwd)
d=$(printf '%s' "$cmd" | perl -ne 'print $1 if /\bgit -C ("[^"]+"|\x27[^\x27]+\x27|\S+)/ or /^\s*cd ("[^"]+"|\x27[^\x27]+\x27|\S+)\s*&&/' | tr -d "\"'")
[ -n "$d" ] && dir="${d/#\~/$HOME}"
cd "${dir:-.}" 2>/dev/null || exit 0
branch=$(git rev-parse --abbrev-ref HEAD 2>/dev/null) || exit 0
# Stay silent in repos without GitHub Actions workflows.
top=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0
ls "$top"/.github/workflows/*.y*ml >/dev/null 2>&1 || exit 0

# GitHub needs a moment to register the run the push triggered.
sleep 5
runs=$(gh run list --branch "$branch" --limit 3 2>/dev/null) || exit 0
[ -n "$runs" ] || runs="(no runs yet for $branch)"

printf '%s' "Latest GitHub Actions runs on $branch after the push:
$runs
Watch the new run with: gh run watch" |
  perl -MJSON::PP -0777 -ne 'print encode_json({hookSpecificOutput => {hookEventName => "PostToolUse", additionalContext => $_}})'
exit 0
