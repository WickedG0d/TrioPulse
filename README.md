# TrioPulse: run Claude Code, Codex and Antigravity as one AI coding team

[![tests](https://github.com/WickedG0d/TrioPulse/actions/workflows/tests.yml/badge.svg)](https://github.com/WickedG0d/TrioPulse/actions/workflows/tests.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

**Claude leads. Codex advises. Antigravity does the work.** TrioPulse is a multi-agent orchestrator for the terminal. It lets Claude Code hand work to OpenAI Codex CLI and Google Antigravity CLI (Gemini) agents that run in parallel in tmux panes. It runs natively on Windows, with no WSL, and it won't start an agent on a plan that is nearly used up. Every agent runs in its own terminal pane, so you can watch it think, and one live board shows who is running, how much quota is left and which models each tool offers right now.

[Features](#features) · [Requirements](#requirements) · [Install](#install) · [Quick start](#quick-start) · [Commands](#commands) · [Configuration](#configuration) · [Troubleshooting](#troubleshooting) · [FAQ](#faq)

**New here? Follow the [step-by-step how-to](HOWTO.md).**

![TrioPulse board showing Claude Code, Codex and Antigravity limits, models and running agents](docs/triopulse.png)

<details>
<summary>The board as text</summary>

```
  TrioPulse  ·  my-app  ·  session trio-my-app   21:23:12

  Limits ─────────────────────────────────────────────────────────────────────
    agy     5h   ██████████░░  83%  resets Mon 00:31  week ███████████░  90%  resets Thu 17:24
    codex   5h   ████████████  99%  resets Mon 02:21  week ████████████ 100%  resets Sun 21:21   as of 21:21
    claude  type /usage inside Claude Code

  Models ─────────────────────────────────────────────────────────────────────
    agy     gemini-helium-{low,medium,high,xhigh}  gemini-4-hydrogen-{low,medium,high,xhigh}   v1.6.1
    codex   gpt-6.3-astra  gpt-6.2-astra  gpt-6.2-sol  gpt-6.1-terra  gpt-6.1-sol  +4 more   v0.172.0
    claude  fable  opus  sonnet  haiku   v2.1.353
    default worker gemini-helium-medium   advisor gpt-6.3-astra

  Running (2) ────────────────────────────────────────────────────────────────
    ● tests           agy   gemini-helium-high        running    4.2m   88.1k  %14
    ● ui              agy   gemini-helium-xhigh       running    2.9m   51.3k  %15
  Recent (3 of 41) ───────────────────────────────────────────────────────────
    ✓ advisor         codex gpt-6.3-astra             done       1.8m   13.1k        21:02
    ✓ trace           agy   gemini-helium-high        done       3.1m   40.2k        20:55
    ✗ docs            agy   gemini-helium-low         failed     0.6m    9.4k        20:41
    38 older hidden, 112 archived  (trio clean tidies up; names keep their memory)
```

</details>

## Why

[Claude Code](https://claude.com/claude-code) is a great lead: it plans, writes briefs, reviews diffs and makes the calls. It is also the most expensive seat at the table. TrioPulse lets it hand the legwork to the other subscriptions you already pay for:

| Seat | Tool | Good for |
|---|---|---|
| **Lead** | Claude Code (`claude`) | Deciding, briefing, reviewing every result, committing |
| **Advisor** | OpenAI Codex CLI (`codex`) | Second opinions on design and approach. Read-only by default |
| **Workers** | Google Antigravity CLI (`agy`) | Tracing code, focused edits, test writing, in parallel |

Workers are plain CLI processes in tmux panes. Nothing is hidden, and you can scroll back through any pane to see exactly what an agent did.

## Features

**Run agents**

- **One command per agent.** `trio spawn -Name ui -Brief brief.md` opens a pane, runs the agent and saves its final answer to `.trio/results/ui.md`.
- **A read-only advisor.** `trio ask` gets a second opinion from Codex without letting it touch your files.
- **Parallel coders.** `-Worktree` gives an agent its own git worktree and branch, so two workers can't trip over each other.
- **One-shot setup.** `trio start` opens a Windows Terminal window with three tabs: Claude, Board and Shell. The Claude tab is told that it leads the team, so it uses trio agents instead of its built-in subagents.

**Keep context**

- **Memory per name.** Each agent name keeps a memory file that it can rewrite after every task. Name agents by speciality (`trace`, `ui`, `tests`) so what they learn about your codebase carries over.
- **Team memory.** Every agent reads `.trio/memory/TEAM.md`, the place for facts they all need.
- **Resume.** `-Resume` continues the agent's last conversation, so it doesn't re-read everything.

**Save quota**

- **Effort that fits the job.** Searches run at low effort, edits at medium and advice at high, unless you pass `-Effort`.
- **A low-limit guard.** Trio won't start an agent whose plan has under 15% left, unless you pass `-Force`.
- **Short answers.** Agents are asked for at most 15 lines, and `trio result` shortens anything long, so Claude spends less on reading.
- **Cost per agent.** `trio stats` shows runs, failures and tokens for each agent, and points out runs too small to be worth it.

**See what's going on**

- **Live limits at no token cost.** Antigravity's 5-hour and weekly quota come from its local `/usage` command. Codex limits come from the last snapshot in your Codex session files, with its age shown.
- **Live models.** When the board starts, it asks each CLI what it offers, so new versions of a model show up without a code change.
- **A board that stays short.** Finished panes close after 30 minutes and old records are archived after 3 days. `trio clean` does both now. Names keep their memory and conversation either way.

## Requirements

- **PowerShell**: Windows PowerShell 5.1 (built in) or PowerShell 7 (`pwsh`)
- **tmux**: on Windows, [psmux](https://github.com/marlocarlo/psmux) (`winget install marlocarlo.psmux`)
- **At least one agent CLI**, signed in:
  - Antigravity: `winget install Google.AntigravityCLI`, then `agy login`
  - Codex: `npm install -g @openai/codex`, then `codex login`
  - Claude Code: see [claude.com/claude-code](https://claude.com/claude-code)
- **Optional:** git (project root and worktrees), Windows Terminal (`trio start`)

The original project was tested on Windows 10 with Windows PowerShell 5.1, psmux 3.4, agy 1.6, Codex CLI 0.172 and Claude Code 2.1. macOS and Linux (pwsh and tmux) should work through the `trio` shell shim but are untested so far. Reports are welcome.

## Install

```powershell
git clone https://github.com/WickedG0d/TrioPulse.git
cd TrioPulse
powershell -ExecutionPolicy Bypass -File install.ps1
```

The installer checks what you have, then asks before each change:

1. Adding its `bin` folder to your user PATH, so `trio` works everywhere. Open a new terminal afterwards.
2. Copying the Claude Code skill to `~/.claude/skills/triopulse`, so Claude knows how to delegate.
3. Adding a marked section to `~/.claude/CLAUDE.md` that makes TrioPulse the default for every prompt, in every project. Say no if you'd rather ask for workers yourself, or delete the section later to turn it off.

Pass `-Yes` to accept all three. Run `trio doctor` at any time to check your tools again. Keep the cloned folder: `trio` runs from it.

On macOS or Linux, link `bin/trio` into a folder on your PATH.

### As a Claude Code plugin

You can add the skill and the `trio` command from inside Claude Code instead. You still need the [requirements](#requirements) above, and `trio` is then available to Claude but not in your own terminal.

```text
/plugin marketplace add WickedG0d/TrioPulse
/plugin install triopulse@triopulse
```

### On a second machine

Repeat the steps above and sign in to each CLI there. Git does not carry over two things, so copy them by hand if you want them:

- `config.json`, your global settings
- `<project>/.trio/`, which holds a project's agent memory, results and logs. Copy only `.trio/memory/` to bring what the agents have learned.

### Updating

Run `git pull` in the TrioPulse folder, then run `install.ps1` again to refresh the skill and the default section.

## Quick start

```powershell
cd C:\code\my-app          # any project; trio uses its git root
trio start                   # Claude, Board and Shell tabs
```

Then just ask Claude, for example: *"get Codex's opinion on the cache design, and have two agy workers write the missing tests"*. With the skill installed, Claude writes the briefs, spawns the agents, waits for them and reviews the results.

You can also drive it by hand:

```powershell
trio spawn -Name trace -Mode plan -Task "Find every place that writes the session cookie. Change no files."
trio ask   -Task "Is a write-through cache the right call for the user profile? Read src/profile first."
trio wait  -Names trace,advisor
trio result -Name trace
```

## Commands

| Command | What it does |
|---|---|
| `trio start [-NoClaude]` | Opens Windows Terminal with Claude, Board and Shell tabs (elsewhere: attaches the board) |
| `trio attach` | Opens the board in this terminal. `Ctrl+b n` / `p` switch windows, `Ctrl+b d` leaves |
| `trio spawn -Name n -Task "..." \| -Brief f.md` | Starts a worker. Options: `-Role agy\|codex`, `-Model`, `-Effort low..max`, `-Mode plan\|accept-edits\|auto`, `-Sandbox`, `-Worktree`, `-Resume`, `-Force` |
| `trio ask -Task "..."` | Asks the Codex advisor (read-only; name `advisor` unless `-Name`) |
| `trio wait -Names a,b [-TimeoutMin 60]` | Waits until they finish; exits 2 on timeout |
| `trio result -Name n [-Full]` | Prints the agent's final message, shortened unless `-Full` |
| `trio stop -Name n` | Kills its pane and marks it stopped |
| `trio status` | Prints the board once (Claude reads this) |
| `trio clean [-All] [-OlderThanHours h]` | Closes finished panes and archives finished agents |
| `trio stats` | Shows runs, failures and tokens per agent |
| `trio usage` | Prints agy and Codex limits |
| `trio models [-Refresh]` | Lists the models each CLI offers |
| `trio doctor` | Checks what's installed, and that trio can still read each CLI's models and limits |

## How a run works

1. trio writes a brief to `.trio/briefs/<name>-<time>.md`. It holds the shared rules (`lib/brief-header.md`), the team memory, the agent's own memory and your task.
2. It opens a pane (up to 6 per window, tiled) and runs `lib/run-agent.ps1`. The runner calls `agy -p` (streaming JSON, rendered live) or `codex exec`.
3. The final message lands in `.trio/results/<name>.md` and the full log in `.trio/logs/<name>.log`.
4. The agent's `## Memory` section replaces `.trio/memory/<name>.md`, unless it says `unchanged`. `.trio/memory/TEAM.md` is shared by everyone, and you or Claude curate it.

`.trio/` contains its own `.gitignore`, so it never reaches your repo.

## Configuration

Copy `config.example.json` to `config.json` next to `trio.ps1` for global settings, or to `<project>/.trio/config.json` for one project:

| Key | Default | Meaning |
|---|---|---|
| `agyModels` | `["gemini-helium-{effort}", "gemini-4-hydrogen-{effort}"]` | Worker model preference. The first one the CLI offers wins |
| `codexModel` | first listed model | Advisor model |
| `effortPlan` | `low` | Effort for `-Mode plan` workers |
| `effortWork` | `medium` | Effort for other workers |
| `effortAdvisor` | `high` | Effort for Codex |
| `minLimitPercent` | 15 | Don't start an agent when its plan has less than this left. 0 turns it off |
| `resultLines` | 30 | Lines `trio result` prints without `-Full`. 0 prints them all |
| `panesPerWindow` | 6 | Panes before a new `agentsN` window opens |
| `keepFinished` | 6 | Finished agents shown on the board |
| `autoClosePaneMinutes` | 30 | Finished panes close after this |
| `archiveAfterHours` | 72 | Finished records move to `.trio/archive` after this |
| `limitsRefreshSeconds` | 120 | How often the board refreshes limits |
| `claudeDir` | project root | Folder the Claude tab starts in |
| `worktreeRoot` | `<project>-trio` next to the project | Where `-Worktree` checkouts go |
| `session` | `trio-<project>` | tmux session name. Give each project its own |
| `briefHeader` | `lib/brief-header.md` | Your own rules file for every brief |

Relative paths are resolved from the project root.

To replace the rules every agent gets, set `briefHeader`, or put your own `brief-header.md` in `<project>/.trio/`.

To share one setup with everyone on a project, copy `trio.ps1`, `lib/` and a `config.json` into a folder of that repo, for example `scripts/trio/`, and commit them.

## Safety

- Agents are told never to commit, push or deploy. **That is a rule in the brief, not a sandbox.** Review every diff before you commit.
- The Codex advisor runs in Codex's `read-only` sandbox unless you pass `-Sandbox workspace-write`.
- `-Mode auto` lets a worker act with fewer checks. Pair it with `-Worktree` to keep its edits on a separate branch.
- Briefs and logs in `.trio/` can hold your code and prompts. That folder ignores itself in git, but take care when you copy it.

## Troubleshooting

| Problem | What to do |
|---|---|
| `trio` is not recognized | Open a new terminal. If that fails, run `install.ps1` again |
| A worker shows **failed** with no answer | Headless agy denies tools that need approval, including shell commands and MCP tools, and that ends the run. The pane names what was denied. Trio tells workers this and resumes once after a denial. If it still fails, check `.trio/logs/<name>.log`. Only `-Mode auto` lets a worker run commands |
| Models, limits or results stop working after a CLI update | Run `trio doctor`. It says which CLI's output trio can no longer read |
| The board stays empty while Claude works | Claude is doing the work itself or using its built-in subagents, which the board can't show. Start Claude with `trio start`, which tells it to use trio, or say "use trio workers" |
| An agent shows **lost** | Its pane was closed, by hand or by a restart. Spawn it again, with `-Resume` to continue |
| Codex limits are missing or old | They come from your last Codex session that recorded them, up to 8 days back. Run Codex once to refresh them |
| Claude limits are missing | Claude Code doesn't expose them. Type `/usage` inside Claude |
| A long `-Task` breaks on quotes | Write it to a file and use `-Brief` |
| `Not started`: only a few percent left | The low-limit guard. Wait for the reset, or pass `-Force` |
| A new model isn't listed | Run `trio models -Refresh` |

## FAQ

**Can Claude Code use Codex and Gemini as subagents?**
Yes, that is what TrioPulse does. The skill teaches Claude Code to brief them with the `trio` command, wait for them and review their results.

**Do I need API keys?**
No. TrioPulse calls the official CLIs you are already signed in to, so work counts against those plans.

**Do I need all three tools?**
No. Workers need only Antigravity and the advisor needs only Codex. You can also run `trio` by hand without Claude Code.

**Does it work on Windows without WSL?**
Yes. It runs in PowerShell, with psmux providing the tmux panes.

## Tests

```powershell
powershell -ExecutionPolicy Bypass -File tests\run-tests.ps1
```

The tests use stand-ins for the CLIs, so they spend no quota. They run on GitHub for every push. `trio doctor` covers the other half: whether the real CLIs on your machine still answer in a format trio can read.

See [CONTRIBUTING.md](CONTRIBUTING.md) to report a problem or send a change.

## Origin

TrioPulse continues the agent-trio project started by [mclovin-9917](https://github.com/mclovin-9917). It is now owned and maintained by [WickedG0d](https://github.com/WickedG0d).

## License

MIT. See [LICENSE](LICENSE).
