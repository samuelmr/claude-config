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

# The folder the command runs in: a leading `cd dir &&`, else the session cwd. Git runs
# there, or in the first `git -C dir`, relative to it.
resolve() {  # resolve <path> <relative-to>
  local p="${1/#\~/$HOME}"
  case "$p" in '') echo "$2" ;; /*) echo "$p" ;; *) echo "$2/$p" ;; esac
}
base=$(resolve "$(printf '%s' "$cmd" | perl -ne 'print $1 if /^\s*cd ("[^"]+"|\x27[^\x27]+\x27|\S+)\s*&&/' | tr -d "\"'")" "${cwd:-.}")
dir=$(resolve "$(printf '%s' "$cmd" | perl -ne 'print $1 if /\bgit -C ("[^"]+"|\x27[^\x27]+\x27|\S+)/' | tr -d "\"'")" "$base")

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

# git push and git branch: classify what the command would do. Branch deletions come out
# one per line as `branch-D dir name` and `delete dir remote name`, separated by \x1f
# (not tabs: read would merge the empty dir field into its neighbours).
flags=$(printf '%s' "$cmd" | perl -ne '
  sub unq { my $s = shift // ""; $s =~ s/^["\x27]|["\x27]$//g; $s }
  my $C = qr/(?:\s+-C\s+("[^"]+"|\x27[^\x27]+\x27|\S+))?/;
  while (/\bgit$C\s+push\b([^;&|\n]*)/g) {
    my ($dir, $args) = (unq($1), $2);
    my (@pos, @gone, %f, $del);
    for (split " ", $args) {
      if (/^--force-with-lease|^--force-if-includes/) { $f{lease} = 1 }
      elsif (/^--force$/ or /^-[a-zA-Z]*f[a-zA-Z]*$/) { $f{force} = 1 }
      elsif (/^--(mirror|prune)$/) { $f{"delete-unchecked"} = 1 }
      elsif (/^--delete$/ or /^-[a-zA-Z]*d[a-zA-Z]*$/) { $del = 1 }
      elsif (/^-/) { }
      else { push @pos, unq($_) }
    }
    my $remote = shift @pos;
    $f{current} = 1 unless @pos;     # no refspec: pushes the current branch
    for (@pos) {
      $f{force} = 1 if s/^\+//;
      push @gone, $_ if $del or /^:/;
      $f{current} = 1 if $_ eq "HEAD";
      $f{main} = 1 if m{(^|:)(refs/heads/)?main$};
    }
    $f{"delete-unchecked"} = 1 if $del and !@gone;
    for (@gone) { s{^:}{}; s{^refs/heads/}{}; print "delete\x1f$dir\x1f$remote\x1f$_\n" }
    print "$_\n" for keys %f;
  }
  while (/\bgit$C\s+branch\b([^;&|\n]*)/g) {
    my ($dir, $args) = (unq($1), $2);
    my $a = " $args ";
    next unless $a =~ /\s-[a-zA-Z]*D/ or ($a =~ /\s(--delete|-[a-zA-Z]*d)/ and $a =~ /\s(--force|-[a-zA-Z]*f)/);
    my @names = grep { !/^-/ } split " ", $args;
    print "branch-D-unchecked\n" unless @names;
    print "branch-D\x1f$dir\x1f" . unq($_) . "\n" for @names;
  }')
has() { printf '%s\n' "$flags" | grep -qx "$1"; }

# Whether main (local, or the remote's as last fetched) already has a commit's work:
# merged, rebased or cherry-picked in, or squashed in.
in_main() {
  local d="$1" tip="$2" remote="${3:-origin}" b mb p f files
  for b in main "$remote/main"; do
    git -C "$d" rev-parse -q --verify "$b^{commit}" >/dev/null || continue
    git -C "$d" merge-base --is-ancestor "$tip" "$b" && return 0
    mb=$(git -C "$d" merge-base "$b" "$tip") || continue
    # Rebased or cherry-picked: every commit of the branch has an equal patch on main.
    git -C "$d" cherry "$b" "$tip" | grep -q '^+' || return 0
    # Squashed: main has the branch's version of every file the branch changed...
    files=()
    while IFS= read -r -d '' f; do files+=("$f"); done < <(git -C "$d" diff -z --name-only "$mb" "$tip")
    [ ${#files[@]} -gt 0 ] && git -C "$d" diff --quiet "$tip" "$b" -- "${files[@]}" && return 0
    # ...or, if main changed those files again since, a commit on main has the branch's whole diff.
    p=$(git -C "$d" diff "$mb" "$tip" | git -C "$d" patch-id --stable | cut -d' ' -f1)
    [ -n "$p" ] && git -C "$d" log -p --no-merges --max-count=1000 "$mb..$b" |
      git -C "$d" patch-id --stable | grep -q "^$p " && return 0
  done
  return 1
}
unmerged_local=() unmerged_remote=()
while IFS=$'\x1f' read -r kind d a b; do
  # This deletion's own `git -C`, else the command's folder. Not a repository here: ask.
  if [ -n "$d" ]; then d=$(resolve "$d" "$base"); else d="$dir"; fi
  if ! git -C "$d" rev-parse --git-dir >/dev/null 2>&1; then
    if [ "$kind" = branch-D ]; then unmerged_local+=("$a"); else unmerged_remote+=("$a/$b"); fi
    continue
  fi
  case "$kind" in
    branch-D)
      # A branch that doesn't exist can't be lost; git reports the error.
      git -C "$d" rev-parse -q --verify "refs/heads/$a^{commit}" >/dev/null || continue
      in_main "$d" "refs/heads/$a" || unmerged_local+=("$a") ;;
    delete)
      # Check the remote's own tip, not the last fetched copy: it may have newer commits.
      out=$(GIT_TERMINAL_PROMPT=0 git -C "$d" ls-remote --exit-code "$a" "refs/heads/$b" 2>/dev/null)
      [ $? = 2 ] && continue   # no such branch on the remote
      sha=${out%%[[:space:]]*}
      if [ -n "$sha" ] && git -C "$d" cat-file -e "$sha^{commit}" 2>/dev/null && in_main "$d" "$sha" "$a"; then
        continue
      fi
      unmerged_remote+=("$a/$b") ;;
  esac
done < <(printf '%s\n' "$flags" | grep -E $'^(branch-D|delete)\x1f')

if has force; then
  echo "Blocked: git push --force (or a +refspec) can overwrite others' work. Use --force-with-lease, which asks the user first." >&2
  exit 2
fi

reasons=()
has lease && reasons+=("git push --force-with-lease rewrites the remote branch")
has delete-unchecked && reasons+=("git push --mirror, --prune or --delete without a branch name can delete remote branches")
[ ${#unmerged_remote[@]} -gt 0 ] && reasons+=("git push deletes ${unmerged_remote[*]}, which main doesn't have yet (or the remote couldn't be checked)")
if has main || { has current && [ "$(git -C "$dir" rev-parse --abbrev-ref HEAD 2>/dev/null)" = main ]; }; then
  reasons+=("git push to main")
fi
has branch-D-unchecked && reasons+=("git branch -D without a branch name")
[ ${#unmerged_local[@]} -gt 0 ] && reasons+=("git branch -D deletes ${unmerged_local[*]}, which main doesn't have yet")

if [ ${#reasons[@]} -gt 0 ]; then
  reason="Needs the user's approval: $(printf '%s; ' "${reasons[@]}")"
  printf '%s' "${reason%; }." |
    perl -MJSON::PP -0777 -ne 'print encode_json({hookSpecificOutput => {hookEventName => "PreToolUse", permissionDecision => "ask", permissionDecisionReason => $_}})'
fi
exit 0
