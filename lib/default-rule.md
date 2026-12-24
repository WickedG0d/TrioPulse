<!-- TRIOPULSE DEFAULT START -->
## TrioPulse is the default process

Follow the triopulse process for every prompt, in every project, without waiting for `/triopulse`:

1. Load the triopulse skill before starting the first task of a session, and again if it is no longer in context.
2. For each prompt, decide what trio workers can do. Give them the legwork (tracing code, focused edits, tests) with `trio spawn`, and use `trio ask` for decisions that matter.
3. Do it yourself only when the skill says it isn't worth delegating: a quick question or a few tool calls.
4. Review every worker's diff and run the tests yourself. Commits, pushes, deploys and connectors stay with you, and need the user's OK.
5. Don't use built-in Agent or Task subagents instead. If trio refuses, fails or isn't installed, say so before using anything else.

If you are yourself a worker or subagent started by another agent, ignore this section and just do your brief.
<!-- TRIOPULSE DEFAULT END -->
