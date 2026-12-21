#!/bin/bash
# PreToolUse guard for Claude's Bash calls. Exit 2 blocks the call and shows stderr to Claude.
# A JSON "ask" decision on stdout makes Claude Code ask the user, even for allowed commands.
input=$(cat)
# Perl and its JSON::PP ship with macOS, so the hook needs no jq.
field() { printf '%s' "$input" | perl -MJSON::PP -0777 -e '$v = eval { decode_json(<STDIN>) } // {}; print(($ARGV[0] eq "cwd" ? $v->{cwd} : $v->{tool_input}{command}) // "")' "$1"; }
cmd=$(field command)
cwd=$(field cwd)
[ -n "$cmd" ] || exit 0

# BSD sed: -i needs an explicit suffix argument ('' for none); GNU --in-place doesn't exist.
if printf '%s' "$cmd" | perl -0ne 'exit(/\bsed\b[^|;&\n]*?(\s-[a-zA-Z]*i(\s+(?!\x27\x27|"")|$)|--in-place)/ ? 0 : 1)'; then
  echo "Blocked: macOS uses BSD sed. Write sed -i '' 's/a/b/' file (or prefer the Edit tool)." >&2
  exit 2
fi

# git commit without a message opens an editor and stalls the session.
if printf '%s' "$cmd" | grep -Eq '\bgit( -C [^ ]+)? commit\b' &&
   ! printf '%s' "$cmd" | grep -Eq -- '(-[a-zA-Z]*[mFC]\b|--message|--file|--no-edit|--fixup|--reuse-message)'; then
  echo "Blocked: pass the commit message with -m or -F <file>; an editor would hang." >&2
  exit 2
fi

# Never commit node_modules (e.g. a symlink created in a worktree).
if printf '%s' "$cmd" | grep -Eq '\bgit( -C [^ ]+)? commit\b' &&
   git -C "${cwd:-.}" diff --cached --name-only 2>/dev/null | grep -Eq '(^|/)node_modules'; then
  echo "Blocked: node_modules is staged. Unstage it (git restore --staged node_modules) first." >&2
  exit 2
fi

# The folder the command runs git in: `git -C dir`, a leading `cd dir &&`, else the session cwd.
dir=$(printf '%s' "$cmd" | perl -ne 'print $1 if /\bgit -C ("[^"]+"|\x27[^\x27]+\x27|\S+)/ or /^\s*cd ("[^"]+"|\x27[^\x27]+\x27|\S+)\s*&&/' | tr -d "\"'")
dir="${dir/#\~/$HOME}"
case "$dir" in '') dir="${cwd:-.}" ;; /*) ;; *) dir="${cwd:-.}/$dir" ;; esac

# Redirects (> or >>) onto files git tracks: edit those with the Edit or Write tool.
while IFS= read -r t; do
  [ -n "$t" ] || continue
  t="${t/#\~/$HOME}"
  case "$t" in /dev/*) continue ;; /*) abs="$t" ;; *) abs="$dir/$t" ;; esac
  tdir=$(dirname "$abs")
  if [ -d "$tdir" ] && git -C "$tdir" ls-files --error-unmatch -- "$(basename "$abs")" >/dev/null 2>&1; then
    echo "Blocked: this redirects output onto $t, a file git tracks. Change it with the Edit or Write tool, or write to a temp file and move it into place." >&2
    exit 2
  fi
done < <(printf '%s' "$cmd" | perl -ne 'while (/(?<![<>&=\-])\d*>>?(?!&)\|?\s*("[^"]+"|\x27[^\x27]+\x27|[^\s;&|<>()]+)/g) { ($t = $1) =~ s/^["\x27]|["\x27]$//g; print "$t\n" }')

# git push and git branch: classify what the command would do.
flags=$(printf '%s' "$cmd" | perl -ne '
  while (/\bgit(?:\s+-C\s+\S+)?\s+push\b([^;&|\n]*)/g) {
    my (@pos, %f);
    for (split " ", $1) {
      if (/^--force-with-lease|^--force-if-includes/) { $f{lease} = 1 }
      elsif (/^--force$/ or /^-[a-zA-Z]*f[a-zA-Z]*$/) { $f{force} = 1 }
      elsif (/^--(delete|mirror|prune)$/ or /^-[a-zA-Z]*d[a-zA-Z]*$/) { $f{delete} = 1 }
      elsif (/^-/) { }
      else { push @pos, $_ }
    }
    shift @pos;                      # the remote
    $f{current} = 1 unless @pos;     # no refspec: pushes the current branch
    for (@pos) {
      s/^["\x27]|["\x27]$//g;
      $f{force} = 1 if s/^\+//;
      $f{delete} = 1 if /^:/;
      $f{current} = 1 if $_ eq "HEAD";
      $f{main} = 1 if m{(^|:)(refs/heads/)?main$};
    }
    print "$_\n" for keys %f;
  }
  while (/\bgit(?:\s+-C\s+\S+)?\s+branch\b([^;&|\n]*)/g) {
    my $a = " $1 ";
    print "branch-D\n" if $a =~ /\s-[a-zA-Z]*D/ or ($a =~ /\s(--delete|-[a-zA-Z]*d)/ and $a =~ /\s(--force|-[a-zA-Z]*f)/);
  }')
has() { printf '%s\n' "$flags" | grep -qx "$1"; }

if has force; then
  echo "Blocked: git push --force (or a +refspec) can overwrite others' work. Use --force-with-lease, which asks the user first." >&2
  exit 2
fi

reasons=()
has lease && reasons+=("git push --force-with-lease rewrites the remote branch")
has delete && reasons+=("git push deletes remote refs (--delete, -d, :branch, --mirror or --prune)")
if has main || { has current && [ "$(git -C "$dir" rev-parse --abbrev-ref HEAD 2>/dev/null)" = main ]; }; then
  reasons+=("git push to main")
fi
has branch-D && reasons+=("git branch -D deletes a branch even if it isn't merged")

if [ ${#reasons[@]} -gt 0 ]; then
  reason="Needs the user's approval: $(printf '%s; ' "${reasons[@]}")"
  printf '%s' "${reason%; }." |
    perl -MJSON::PP -0777 -ne 'print encode_json({hookSpecificOutput => {hookEventName => "PreToolUse", permissionDecision => "ask", permissionDecisionReason => $_}})'
fi
exit 0
