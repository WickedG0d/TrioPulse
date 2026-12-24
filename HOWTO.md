# How to use TrioPulse

A walkthrough from a fresh computer to a finished task. For every option, see the [README](README.md#commands).

## 1. Set up a computer (once)

Install the tools. Skip any you already have.

```powershell
winget install Git.Git
winget install marlocarlo.psmux
winget install Google.AntigravityCLI
npm install -g @openai/codex
```

`npm` comes with [Node.js](https://nodejs.org). Install Claude Code from [claude.com/claude-code](https://claude.com/claude-code). Then open a new terminal and sign in to each one:

```powershell
agy login
codex login
claude
```

Get TrioPulse and run its installer. Answer `y` to both questions.

```powershell
git clone https://github.com/WickedG0d/TrioPulse.git
cd TrioPulse
powershell -ExecutionPolicy Bypass -File install.ps1
```

Open a new terminal and check that everything works:

```powershell
trio doctor
```

Every line should have a tick. `codex limits` may show `!` if you haven't used Codex in the last week.

## 2. Start working

Go to any project and start:

```powershell
cd C:\code\my-app
trio start
```

A window opens with three tabs: **Claude**, where you type; **Board**, which shows agents and limits; and **Shell**, for your own commands.

## 3. Ask Claude to use the team

In the Claude tab, ask in plain words:

> Have a worker find every place we read the session cookie, then summarise it.

> Get Codex's opinion on this database design before we build it.

> Use two workers in separate worktrees: one writes the missing API tests, the other updates the docs.

TrioPulse is the default: Claude follows this process for every prompt, so you don't have to type `/triopulse`. Outside `trio start`, that needs the section `install.ps1` adds to `~/.claude/CLAUDE.md`.

Claude decides when a job is big enough for a worker. To be sure it uses one, say **"use trio workers"**. Small jobs it does itself, and those don't show on the board.

Claude writes the instructions, starts the agents, waits, and checks their work. To watch the agents, open the Board tab and press `Ctrl+b` then `n` for the next window.

## 4. Or run agents yourself

| I want to | Command |
|---|---|
| Search the code without changing it | `trio spawn -Name trace -Mode plan -Task "Find where orders are saved"` |
| Have a worker edit files | `trio spawn -Name ui -Mode accept-edits -Brief brief.md` |
| Keep its edits apart from mine | Add `-Worktree` |
| Get a second opinion | `trio ask -Task "Is this cache design sound? Read src/cache first."` |
| Wait for agents to finish | `trio wait -Names trace,ui` |
| Read an answer | `trio result -Name trace` |
| Read all of a long answer | `trio result -Name trace -Full` |
| Continue with the same agent | `trio spawn -Name trace -Resume -Task "Now check refunds too"` |
| Stop an agent | `trio stop -Name ui` |

Reuse names. Each name keeps its own memory, so `trace` gets to know your project.

### What to put in a brief

For anything longer than a sentence, write a file and pass it with `-Brief`:

```markdown
Goal: add tests for the discount rules.
Files: src/discount.js (read only), tests/discount.test.js (create).
Done means: every rule has one passing and one failing case.
Commands: don't run any. The lead will run the tests.
```

### Bring worktree edits into your project

A `-Worktree` agent works in `<project>-trio\<name>` next to your project, on branch `trio/<name>`. Look at its changes, commit them there, then merge:

```powershell
git -C ..\my-app-trio\ui diff
git -C ..\my-app-trio\ui add -A
git -C ..\my-app-trio\ui commit -m "Update the settings page"
git merge trio/ui
```

`git diff` does not list new files. Use `git status` in that folder to see them.

## 5. Save quota

- **Don't delegate tiny jobs.** An agy run costs about 20k tokens before it starts work. Put several small jobs in one brief.
- **Leave `-Effort` out.** Searches use low, edits use medium and advice uses high. Raise it only for hard problems.
- **Check what it costs.** `trio stats` shows runs, failures and tokens per agent.
- **Let the guard work.** Trio won't start an agent when its plan has under 15% left. `-Force` overrides that once.

To change these, copy `config.example.json` to `config.json` and edit `effortPlan`, `effortWork`, `effortAdvisor`, `resultLines` and `minLimitPercent` (0 turns the guard off).

## 6. Keep it tidy and up to date

| When | Do this |
|---|---|
| The board gets long | `trio clean` |
| You want the latest TrioPulse | `git pull` in the TrioPulse folder, then run `install.ps1` again |
| A CLI updated and something broke | `trio doctor` |
| An agent failed | Read `.trio\logs\<name>.log` in your project |

More fixes are in [Troubleshooting](README.md#troubleshooting).
