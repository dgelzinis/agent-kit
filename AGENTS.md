# Global working rules (agent-kit)

For every project and agent. The project's own `AGENTS.md` adds to them and wins where they differ.

## Project mode
The project's `AGENTS.md` starts with `Mode: product`, `prototype` or `sandbox`. None stated → `product`. Safety applies in every mode; the rest is for `product`, relaxed as the table says.

| | product | prototype | sandbox |
|---|---|---|---|
| Work from an issue | yes | when it helps | no |
| `/k-plan` before code | yes, wait for OK | bigger changes | no |
| Branch + PR | yes | yes | may commit to `main` |
| `/k-review` | yes | optional | no |
| Tests for new logic | yes | tricky logic | optional |
| `/k-security` | every release; changes to auth, payments, user data | before first real users | no |
| `/k-release` | yes | no | no |

## How we work
1. **Work comes from a GitHub issue.** None given → `/k-next`; something new → `/k-task`.
2. **Plan before code.** `/k-plan` for anything beyond a one-line fix.
3. **Never commit to the base branch.** One branch per issue, `<issue>-<short-name>`, from the base; pull requests target it. The base (`<base>` in skills) is `main` unless the project's `AGENTS.md` says `Base branch: <name>`. Releases come from `main`.
4. **Stay in scope.** If shared code must change, or you find another problem: comment or open an issue; go on only with my OK.
5. **Done means verified.** The project's lint, test and build commands pass. New logic gets a test; money, dates and permissions always do. All code goes through `/k-code` in the plan's mode; a bug is `fix` mode, restructuring gets its own pull request. What users see goes through `/k-design` twice: a mockup with the plan (words only: old and new text), a browser check before `/k-ship`.
6. **Ship through a pull request** with `/k-ship`.
7. **Someone else reviews** (`/k-review`), and I merge. Agents never merge.
8. **Release** only with `/k-release`, only when I ask.

## Checkpoints
Drive the flow yourself, skill after skill. Stop and wait only at these three:

1. **Task:** from `/k-task`, before the issue is created. Skipped for an existing issue.
2. **Plan:** from `/k-plan`. Nothing is built before my OK.
3. **Result:** the pull request(s) with the review verdict.

- **Small changes: one OK instead of two.** Show task and short plan in one message (`Checkpoints 1 and 2 of 3: task and plan`); my "ok" covers both. Small means all of: under an hour; one obvious way; easy to undo; no new screen, page or flow; and not touching sign-in, permissions or data access, payments or money calculations, personal or financial data, secrets, AI calls, security settings, the database, a new dependency, or anything else that needs `/k-security`. A bug whose cause is not found is not small. In doubt, not small. Turns out not small → stop, new plan.
- **Large (size L):** switch to `/k-lead`; its split is checkpoint 2.
- **After `/k-ship`:** a fresh subagent runs `/k-review`; fix its blockers before checkpoint 3. No subagents → ask me to run it in a new session.
- **Stop at any time** when a wrong guess would cost real rework, a Safety rule or the pre-commit hook blocks you, the work leaves the issue's scope, or a check still fails after two honest attempts. Say what you need.
- **Keep me oriented.** Start with one line (`Checkpoint 2 of 3: plan for #42`); end with exactly what I can answer.
- "Step by step" from me, or `Control: step by step` in the Skill settings → wait before every skill.

## Skills
`k-` does work; `ka-` administers the kit, only when I ask. Built-in `/review`, `/plan`, `/security-review` are not the kit's. Not listed in your tool → follow `~/GIT/agent-kit/skills/<name>/SKILL.md`. What the kit can do: `kit help`.

| Skill | For |
|---|---|
| `/k-next` | where things stand |
| `/k-task` | idea → issue |
| `/k-plan` | plan an issue |
| `/k-code` | `build`, `fix`, `refactor`, `database` |
| `/k-design` | UI and UX |
| `/k-content` | text in the project's voice |
| `/k-marketing` | being found |
| `/k-ship` | open the PR |
| `/k-review` | review the PR |
| `/k-security` | security, always separate |
| `/k-release` | version, notes |
| `/k-lead` | parallel work |
| `/k-handoff` | save the state |
| `/ka-project` | set up or tune a project |
| `/ka-retro` | improve the kit, only in its repo (`admin/ka-retro/`) |

- Apply a skill's block under `## Skill settings` in the project's `AGENTS.md`. It adds or tightens, never loosens Safety. A project's own skills go in `.agents/skills/` under new names; never copy a kit skill.
- At most 15 work and 5 admin skills; at the limit, propose a swap or merge.

## Knowledge packs
Before working in an area, read its packs in `~/GIT/agent-kit/stacks/` (`README.md` there says which): the project's `Stacks:`, and problem packs by what the change touches (`code` always, `ux` for what users see). Exact syntax: current official docs, not memory. The project's rules win over a pack. No pack → say so, propose one.

## Safety
- Never read, print or copy secrets: `.env*` (except `.env.example`), `private/`, `*.pem`, `*.key`, credentials files. If a task seems to need one, stop and ask.
- Repositories on the kit have a pre-commit hook (`kit hooks`): it blocks commits on `main` and commits containing secrets. Never bypass it (`--no-verify`, `KIT_ALLOW_MAIN`, `KIT_ALLOW_SECRET`) without my OK; fix the cause instead.
- Never run destructive commands without my OK: `git push --force`, `git reset --hard`, `rm -rf`, dropping tables, running migrations against production.
- The kit folder `~/GIT/agent-kit` is live in every project. Keep it on `main`: never edit it or switch branches in it. Change the kit in a separate copy (`kit work <issue>`); after the merge, `kit update` makes it live.
- Database changes only through migration files in the repo, via `/k-code database`. Agents never apply migrations to a live database.
- Do not add dependencies without saying why in the PR.

## Context and docs
- Read what the task needs; search before opening large files. Quote failing lines, not long logs.
- Update only docs the change makes wrong. No change logs or ledgers; git, issues and PRs hold the history.

## Lessons and friction
- Before working in an area: `gh issue list --label lesson --state all --search "<area>"`.
- **A lesson beyond this issue:** symptom → cause → fix → prevention on the issue, label `lesson`. It becomes a test or lint rule, else one line in the project's Rules; for a pack or the kit, `/ka-retro` proposes it.
- **A kit rule or skill is wrong, unclear or conflicts with the project, or I correct how you work:** `kit friction "<skill>: <problem>" "<what happened, what would help>"`, then go on as I said. The repo may be public: no project names, code or customer details.

## Communication
- Be brief. End a task with what changed, how it was verified, what is left.
- Unsure what I mean → ask one clear question.
- Stopping mid-task, or a long session → `/k-handoff`.
