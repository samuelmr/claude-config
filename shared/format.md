# Plan format

Shared by the `ideate`, `refine` and `execute` skills. A plan is personal: it belongs
to one developer, is never committed to the project, and anything other contributors
could pick up belongs in a GitHub issue instead.

## Where the plan lives

`<main checkout>/.claude/plan/`, where the main checkout is the first path that
`git worktree list` prints. Worktrees have no copy, so always use that absolute path.

The folder is its own small git repository, separate from the project's. It may have
a private remote (for plans used on several machines) or none (one machine only).
The project ignores it through `.git/info/exclude`, never through `.gitignore`.

Use `plan-sync.sh` (next to this file) for everything that touches the plan's git:

- `plan-sync.sh path`: prints the plan folder (exit 1 if there is none).
- `plan-sync.sh init [remote-url]`: creates the folder from the templates, runs
  `git init`, adds the exclude, and sets the remote if given.
- `plan-sync.sh pull`: fetches changes made on other machines. Run it before reading.
- `plan-sync.sh push "<message>"`: commits the plan and pushes if there is a remote.
  Run it after every change.
- `plan-sync.sh task <n>`: creates the mailbox of task `<n>` (see "Task mailbox") and
  prints its folder.

**Who writes.** Only sessions running in the main checkout (`/ideate`, `/refine`,
`/execute`) edit the plan, and several of them may be open at once: see "Several
chats at once". A session doing one task (a subagent, or a chat opened with `/work`)
never edits it, even though an editor chat starts in the main checkout: a subagent
reports in its reply, a task chat writes only its own outbox, and the session that
dispatched it records the result.

## Several chats at once

Two chats in the main checkout edit the same files on disk. `plan-sync.sh pull` only
brings in other machines' changes, so it doesn't protect one local chat from another.
What a chat read earlier in the conversation may be out of date by the time it writes.
So every chat that edits the plan follows these rules:

- **Re-read before every write.** Read the file again right before changing it, not
  only at the start of the session. Base the change on what is there now.
- **Small edits, never a whole file.** Change one card, one line or one section at a
  time with Edit. Never write `plan.md`, `backlog.md` or `decisions.md` out whole from
  what you remember of them.
- **Say what changed.** If the re-read shows that another chat changed something since
  your last read, tell the user in one line per change, for example "#14 is now
  `in progress` (another chat)", and take it into account before going on.
- **Numbers at the last moment.** Work out a new `#n` or `D##` right before writing
  it, from the files as they are then, never earlier in the conversation.
- **Reordering.** Agree the order with the user as a list of numbers. To apply it,
  re-read `plan.md`, move the cards into that order one by one, and leave cards the
  list doesn't name (added by another chat) where they are; tell the user about them.
- **Who owns what.** The `/execute` chat owns task statuses from `in progress` on,
  `archive.md` entries for done tasks, and the mailboxes. `/refine` owns card contents
  (except Status), `ready`/`draft`/`parked`, and the order. `/ideate` owns
  `backlog.md`, apart from the items `/refine` moves out. If a change belongs to the
  other chat, suggest it to the user instead of making it.
- **Append only** to `log.md`, at the end, re-reading it first.
- **Push right after each change**, so a commit holds only that change. `plan-sync.sh
  push` commits everything in the folder, so another chat's change can still land in
  your commit; that is harmless, the files are what count.

## Chat names

The user tells the chats apart by their names in the tab and the session list. Each
of these skills names its chat when it starts, before it records its session name
anywhere:

- `/work <n>`: `#<n> <shortname>`, for example `#14 notes-export`
- `/execute`: `/execute`
- `/refine`: `/refine`
- `/ideate` without an argument: `/ideate` (a quick add with an argument doesn't rename)

Rename with the session-rename tool (`mcp__claude-vscode__renameSession` in VS Code;
load it with ToolSearch if it is deferred), with `isAskedFor: true`: typing the
command is the user's request. Without such a tool, as in a terminal, skip this.
Renaming may change the name ListAgents shows, so read the session name after
renaming. `/work` without a number doesn't rename.

## Files

| File | Holds | Written by |
| --- | --- | --- |
| `plan.md` | header (goal, out of scope, conventions), tasks in priority order, dependency graph | refine, execute |
| `backlog.md` | wishes: rough ideas not yet planned | ideate (refine moves items out) |
| `decisions.md` | numbered decisions with their reasons | all three |
| `log.md` | append-only facts, newest last | all three |
| `archive.md` | finished, dropped or split items, one line each | execute, refine |
| `tasks/<n>/` | mailbox of a task running in its own chat; not in git | execute (`inbox.md`), the task chat (`outbox.md`) |

Read only what the job needs. `archive.md` is rarely needed: just its numbers, to
find the next free one.

## Numbers and shortnames

Every item has one number and one shortname for its whole life, from wish to archive:
`#14 notes-export` stays `#14 notes-export` when it moves from `backlog.md` to
`plan.md` to `archive.md`.

**Shortname**: one to three lowercase words joined by hyphens, naming the thing rather
than the action (`notes-export`, not `add-export-feature`), unique within the plan.
It is given when the item is created and never changes, even if the title does. It is
also the default branch and worktree name: `<n>-<shortname>`. An item from before
shortnames existed gets one the next time a skill edits it; tell the user in one line.

**Referring to items.** When you mention an item to the user, in chat or in a question,
write the number and the shortname together: `#14 notes-export`, then the title if it
helps. A bare number is fine only when the user just used it themselves (for example
right after `/work 14`, about that task) or in a table that has a shortname column.
In the plan files, headings, archive lines, log lines and the dependency graph carry
both; `Depends:` and `Parallel with:` lists may use bare numbers.

**Numbers.** A new item takes the
highest number found in `backlog.md`, `plan.md` and `archive.md`, plus one:

```sh
grep -ohE '^(###|-) #[0-9]+' backlog.md plan.md archive.md | grep -oE '[0-9]+' | sort -n | tail -1
```

Run it right before writing the new item, not earlier (see "Several chats at once").
Never reuse a number or a shortname. When an item is split, the parts get new numbers
and shortnames and the original goes to the archive as
`split into #23 export-zip, #24 export-menu`. When items are merged, the merged task
keeps one item's number and shortname.

## Backlog item

```markdown
### #14 · notes-export · Export notes as Markdown
- Added: 2026-10-21 · Source: ideate interview
- What the user said, in their words where possible. Rough is fine: open questions,
  alternatives, links. No implementation detail is required yet.
```

## Plan task (the card)

```markdown
### #14 · notes-export · Export notes as Markdown
- Status: `ready` · Model: sonnet · Effort: medium · Mode: autonomous
- Depends: #12 · Parallel with: #15, #17
- Repos: app (only when the task touches more than the current repo)
- Touches: src/export.js (new), src/routes.js, web/notes-menu.js
- Goal: users can take their notes to another tool. Out of scope: importing them back.
- Contracts: `GET /notes/export` returns a zip with one `<slug>.md` file per note.
- Done when: `npm test` green; exporting the demo notebook gives one file per note,
  with title and tags in front matter; the menu has an "Export" item.
- Notes: anything the worker needs that isn't obvious from the code.
- ⚠ Needs you: (empty when ready)
```

Status values:

- `draft`: in the plan but not ready yet
- `ready`: meets the definition of ready
- `in progress (<branch>, <worktree>, <date>, <machine>)`
- `review`: work finished, waiting for the user's approval
- `blocked (<why>)`
- `parked`: kept, but not to be worked on for now

Done tasks leave `plan.md` and go to `archive.md`:

```markdown
- #14 · notes-export · Export notes as Markdown · done 2026-10-22 (a1b2c3d) · sonnet/medium
```

The order of tasks in `plan.md` is the priority order. Keep the dependency graph at
the end of `plan.md` current whenever dependencies change:

```text
#12 note-slugs ─► #14 notes-export ─┐
#15 tag-filter ─────────────────────┼─► #18 share-link
#17 notes-search ───────────────────┘
```

## Definition of ready

A task is `ready` when every card field is filled in, `⚠ Needs you` is empty, and the
user has approved the card. In addition:

- "Done when" can be checked: commands to run, plus what the user will look at.
- It fits one session: one agent can do it without running out of context. If not,
  split it.
- Its dependencies are `ready` or done, and its contracts with other tasks are written
  down on both sides.
- Its Touches list doesn't overlap a task it is said to run in parallel with.

**Claude fills in the fields; the user checks them.** Read the code, the project's
CLAUDE.md and the plan, then draft every field with the defaults below. Only these
things go under `⚠ Needs you`, because they are the user's to decide:

- what data is stored, for whom and for how long; privacy and retention
- user-visible wording, policy and legal text
- contracts with other repositories or other people
- changes that are hard to undo: migrations, deploys, external services, deleting data
- noticeable cost: paid APIs, long Opus runs, generation credits
- scope that the code and the conversation don't settle

## Defaults

Model and effort:

| Kind of work | Model | Effort |
| --- | --- | --- |
| Design decisions, unfamiliar territory, spec- or crypto-heavy work, interop debugging, cross-repo changes | opus | high |
| Well-specified implementation, tests, refactors with a clear target | sonnet | medium |
| Mechanical edits: config, docs, renames, copy changes | haiku | low |

Raise effort one step for tricky or risky code; use `xhigh` or `max` only when the
user asks.

Mode:

- `autonomous`: a subagent can do it from the card alone, without asking anything.
- `interactive`: the work needs the user along the way, for example approving
  wording, reviewing visuals round by round, hands-on testing on real devices or
  third-party apps, or a credential only the user can enter. It runs in a chat the user
  opens with `/work <n>`.

## Task mailbox

A chat can't open another chat, so a task that runs in its own chat talks to the
`/execute` chat through two files in `<plan>/tasks/<n>/`:

- `inbox.md`: written only by the `/execute` chat. Message 1 is the brief.
- `outbox.md`: written only by the task chat.

`tasks/` is in the plan's `.gitignore`: messages never leave this machine, so a task
chat runs on the same machine as its `/execute` chat. The `/execute` chat deletes the
folder when the task is merged or dropped.

Each file has a header, then messages appended under numbered headings, oldest first:

```markdown
# #14 · outbox (written by the task chat)

Session: ctrldash-14
Read up to: inbox 2

## 1 · 2026-11-01 14:02 · plan
Exporting needs a stable slug per note. Suggest a new task before #18 share-link: "Add note slugs".
Agreed with the user: this task only reads slugs; it doesn't create them.

## 2 · 2026-11-01 15:40 · report
Branch 14-notes-export; ...
```

- `Session`: the writer's session name, as ListAgents shows it ("This session is
  <name>"), or `-`.
- `Read up to`: the last message of the *other* file that the writer has handled, so
  nothing is handled twice, even after a chat's context has been summarised.
- Inbox kinds: `brief`, `answer` (to a question), `change` (rework asked at review).
- Outbox kinds: `plan` (a change to the plan, or to this task's scope or Done-when),
  `decision` (with its reason), `question` (for the `/execute` chat, not the user),
  `report` (the hand-back at the end).
- Never edit or delete a message. Correct it with a new one.

**Doorbell.** The files are the channel; the doorbell only says "look". Between chats
on one machine, a SendMessage wakes an idle chat within seconds and reaches a busy one
between its steps. A message to a closed chat fails at once and is lost, and a
reopened chat keeps its history but gets a new session name. So:

- Before writing a message, check this session's name (ListAgents: "This session is
  <name>") and update your file's `Session` if it has changed.
- After writing, if the other file's `Session` names a session that ListAgents lists,
  send it one line: `New message in <plan>/tasks/<n>/<file>.md`.
- If it isn't listed or the send fails, tell the user in one line: the other chat will
  see the message when they next talk to it (`/execute`), or run `/work` there.
- A doorbell that arrives in the middle of work waits for the next natural point:
  finish the current step, then read.

## Conventions the skills read from the project

The skills don't hard-code project specifics. They read them from the project's
`CLAUDE.md`, preferably from these headings:

- `## Verify`: how to run tests and lint
- `## Try it`: how to run the app so the user can look at a change
- `## After merge`: steps to run once a task is merged into main, such as pushing,
  waiting for a deploy, checking the live result, or a follow-up change that has to
  wait for the deploy. `/execute` runs them in order and stops at the first failure.
  The project repository is pushed only if this section says so.
- branch, worktree and merge rules, under any heading

Where the project says nothing, use these defaults: worktree
`.claude/worktrees/<n>-<shortname>` on branch `<n>-<shortname>` from local `main`; merge with
`git merge --no-ff`; nothing after the merge but Verify on main; never push the
project repository unless the user asks.

`## Verify` checks the code locally, before and at the merge. `## After merge` checks
what happens outside the repository once the change is published.

## Log entry

```markdown
- 2026-10-22 · #14 notes-export · sonnet/medium · Done on 14-notes-export, 112/112 tests green.
  Surprise: notes had no stable slug; added one.
```

Facts only: decisions with their reasons go to `decisions.md`, with a log line that
points there.
