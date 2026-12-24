---
name: triopulse
description: Delegate work from Claude Code to Codex (advisor) and Antigravity agy (workers) that run in tmux/psmux panes, using the trio command. Use INSTEAD OF the built-in Agent/Task subagents whenever the user asks for workers, subagents, parallel agents or delegation. This is the default process: follow it for every prompt without being asked, above all before work that reads many files, makes repetitive edits or writes a set of tests, and when the user wants Codex's or GPT's opinion, Gemini or agy workers, the agent board, or agy/codex limits or models.
---

# TrioPulse: delegating to Codex and Antigravity

You are the lead. Workers do focused legwork; you decide, brief, review and commit (commits only with the user's OK).

## Roles
- **Codex advisor** (`trio ask`): read-only second opinions on design, architecture and approach. Use it sparingly, for decisions that matter.
- **agy workers** (`trio spawn`): tracing code, focused edits, tests. Cheaper than you, so give them the legwork. Run several in parallel when the tasks are independent.

## Default for every prompt
The user doesn't have to type `/triopulse`. For each prompt, first decide what workers can do, using "Is it worth delegating?" below, then follow the workflow. Quick questions and small edits stay with you.

## Use trio, not built-in subagents
When the user says "workers", "subagents" or "in parallel", they mean trio agents. Built-in Agent/Task subagents spend Claude quota and never show on the user's board. Use one only if the user names it, if trio refuses or fails (say so), or if the job needs tools only Claude has, such as its connectors.

Workers can't push, deploy or merge. For a task that mixes both, keep those steps yourself and give workers the reading, testing and editing around them.

## Is it worth delegating?
Every agy run costs about 20k tokens before the work starts, plus your own tokens to brief and review it.
- **Do it yourself** when it takes a few tool calls: one search, a small edit in one or two files, a quick question.
- **Batch** small related jobs into one brief for one worker, not one worker each.
- **Delegate** when the work means reading many files, making repetitive edits or writing a set of tests.

## Workflow
1. Run `trio status` to see limits, models and who is running. Don't start big batches when the agy 5h bar is low.
2. Write each brief to a file (not an inline -Task string). State the goal, the exact files in scope, and what "done" means. Workers can't run commands (only `-Mode auto` allows that), so don't ask them to run tests: run those yourself afterwards.
3. Spawn: `trio spawn -Name <speciality> -Brief <file> [-Mode plan|accept-edits] [-Effort low|medium|high|xhigh] [-Worktree]`
   - Leave `-Effort` out for normal work: it defaults to low for `-Mode plan`, medium for edits and high for the advisor. Raise it only for hard problems.
   - Name agents by speciality (`trace`, `ui`, `tests`): each name keeps its own memory.
   - Use `-Mode plan` for read-only work, and `-Worktree` when two workers edit code at once.
   - Use `-Resume` for a follow-up to the same agent.
   - If trio refuses because a limit is low, tell the user. Don't pass `-Force` unless they agree.
   - Advisor: `trio ask -Brief <file> [-Effort high]`
4. Wait: `trio wait -Names a,b -TimeoutMin 30`, then `trio result -Name a`. It is shortened; add `-Full` only when you need the rest. Don't read `.trio/logs` unless a run failed.
5. **Verify everything yourself.** Start with `git diff --stat`, then read the diffs of the files that matter. Check anything risky in full. Re-run the tests and checks, and check claims against the code. Workers can be wrong, and headless agy may have been denied shell commands (the run then shows as failed; see `.trio/logs/<name>.log`).
6. Tell the user what each agent did and what you verified. `trio stats` shows runs, failures and tokens per agent. Run `trio clean` when the board gets long.

## Rules
- Workers never commit, push, deploy or touch production. You handle those, and only with the user's OK.
- Keep shared, durable facts in `.trio/memory/TEAM.md`, which every agent reads.
- Don't pick models from memory: `trio models` shows what each CLI offers today.
