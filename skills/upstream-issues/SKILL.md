---
name: upstream-issues
description: Draft upstream issues (for example to Sphereon, OWF or DIIP repositories) for bugs fixed on fork branches, one file per bug from a fixed template, and keep a checklist of which ones have been posted. Use when the user runs /upstream-issues, or asks to draft upstream issues, write issues for the fixes, or see which drafts are posted.
argument-hint: "[status | posted <draft> <url> | branch or bug ...]"
---

# Upstream issues: one draft per bug, and a checklist

Arguments: `$ARGUMENTS`

Drafts live in the project's `<main checkout>/.claude/drafts/issues/<repo>-<slug>.md`,
kept out of the project's git. Each follows [template.md](template.md). The user reviews
and posts them; this skill never posts anything and never changes code: it only drafts.

Run `${CLAUDE_SKILL_DIR}/issues.sh dir` first. It creates the folder, excludes it from
git, and prints its path.

## `status`: the checklist

Run `${CLAUDE_SKILL_DIR}/issues.sh list` and show its output as is.

## `posted <draft> <url>`: mark a draft as posted

Set the `Posted:` field on the draft's third line to the URL. The draft may be named by
file name, slug or title. Then show the checklist. If the user says they posted
several, mark all of them.

## Drafting (no argument, or branches or bugs named)

### 1. Collect the bugs

- Bugs fixed in this session: list them from the conversation.
- Branches named in the arguments, or none named and nothing in this session: list the
  fork's branches that aren't merged upstream (`git branch -a`, `git log
  upstream/main..<branch>` or the project's equivalent) and ask which to draft.
- Skip a bug whose draft already exists, unless the user asks to redo it.

For each bug, write a brief from what you already know: the upstream repo
(`owner/name`), the fix branch and its URL on the fork's host, what breaks and how
it showed up, the spec and section if one applies, and the slug for the file name.
Show the list of bugs with their target repos in a few lines and go on, unless a
target repo or branch is unclear: then ask once, for all of them.

### 2. Draft

- One or two bugs: draft them here.
- Three or more: start one subagent per bug, all in one message so they run in
  parallel, with `model: "sonnet"` and the prompt below.

```text
Draft one upstream issue. Only draft: don't change code, don't push, don't post.

Template: <absolute path of template.md>. Write the draft to <drafts dir>/<repo>-<slug>.md,
filling in every section. Keep the first three lines' format exactly.

Brief:
- Upstream repo: <owner/name>
- Fix branch: <branch> (<URL>), in <local repo path>
- What breaks: <...>
- How it showed up: <...>
- Spec: <name, version, section, link> or none

Read the fix with `git log -p <base>..<branch>` in the local repo, to get the exact
behaviour, versions and a minimal reproduction. Write for the upstream maintainers:
their terms, their code paths, no internal context. Leave out internal hostnames,
customer or project names, credentials and tokens. If you can't fill in a section from
the brief and the code, write "TODO: <what is missing>" there instead of guessing.
Reply with the file path and any TODOs, in two lines.
```

### 3. Check and hand over

Read every draft yourself. Fix anything that breaks the template, and remove internal
details that slipped in. Then show:

- the checklist (`issues.sh list`)
- the TODOs that need the user, per draft
- for each draft whose repo is on GitHub, the command to post it, for the user to run,
  with absolute paths filled in:
  `<skill dir>/issues.sh body <file> | gh issue create -R <owner/name> -t "<title>" --body-file -`

Close with one line: when they have posted some, `/upstream-issues posted <draft>
<url>` (or just telling you the URLs) ticks them off.
