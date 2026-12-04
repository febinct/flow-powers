---
name: flow-powers
description: |
  Runs substantive work as a compounding loop: flow supplies memory + task
  lifecycle (the OUTER loop), and the inner loop matches the work — superpowers
  for repo builds, or a hypothesis/probe/gate loop for research and ops work.
  Use when starting or resuming real implementation work in a repo — a feature,
  a non-trivial bug, a migration — OR non-repo work such as experiments,
  benchmarks, research spikes, cloud/infra ops, and evaluating ideas against a
  gate. Triggers: "build", "implement", "start on", "let's start on", "work on
  this", "let's work on", "continue", "keep going on", "add a feature", "fix
  this bug", "refactor", "migrate", "ship this", "pick up where I left off",
  "resume the plan", "restart the plan", "run an experiment", "benchmark",
  "research spike", "evaluate this idea". flow binds + remembers; the inner
  loop executes; every close grows the KB so the next session starts smarter.
---

# flow-powers

Two tools, each doing only what it is best at. Don't blur them.

- **flow owns the WHAT/WHY and the memory.** Which task, why it matters, status
  across days, progress notes, and — the point — a KB that `flow done` grows
  from each finished session and auto-injects into every future session.
- **The inner loop owns the HOW**, chosen by task mode:
  - **Build mode (git repo):** **superpowers** owns the HOW end to end
    (`brainstorming` → `writing-plans` → `subagent-driven-development` →
    `finishing-a-development-branch`). **Do not re-invent its phases or
    micromanage its chain.** Let it run.
  - **Research / ops mode (no git repo, plan doc, or branch):** a disciplined
    experiment loop (`hypothesis` → `probe / experiment` with a pre-stated
    go/no-go gate → `measure` → `log result` → `decide` → `KB sweep`).

**Announce at start:**
- Build mode: *"Running the flow-powers loop (build mode) — flow for memory, superpowers for the build."*
- Research / ops mode: *"Running the flow-powers loop (research/ops mode) — flow for memory, experiment log + go/no-go gates for execution."*

## The flywheel (why this beats either tool alone)

```
   flow KB (auto-injected)  ──►  next brainstorm / experiment starts WARM
            ▲                                   │
            │                                   ▼
   flow done sweeps the          Build: plan → gated build → finish
   transcript into the KB   ◄──  Research/Ops: hypothesis → probe (go/no-go)
                                 → measure → log → decide
```

superpowers alone forgets everything at session end. flow alone has no opinion
on execution. Research/ops sessions without a git repo shouldn't lose the flow
half of the flywheel either. Chained, every disciplined build or experiment
permanently upgrades the "team-member": the KB gets richer, so the next session
starts sharper.

## The stack (ambient boosters the installer wires in)
Three capabilities the loop assumes are present (best-effort — it still runs without
them, just noisier and blinder):
- **context-mode** — route large/raw tool output (test runs, logs, greps, file
  dumps) through its `ctx_*` tools so the bytes stay in the sandbox, not the
  conversation. A gated superpowers build produces a lot of output; this is what
  keeps a long session from drowning in it.
- **LSP parsers** (pyright / vtsls / jdtls / gopls / …) — real code intelligence
  (definitions, references, diagnostics) for superpowers' edits and its
  verification gate. They surface as diagnostics after edits, **not** as callable
  tools — so "nothing new in the tool list" is expected, not a failure.
- **Playwright MCP** (`mcp__playwright__browser_*`) — agent browser control for
  the frontend verification arm of the gate: drive the running app, snapshot,
  screenshot. Evidence that a UI change actually renders and behaves (see loop
  step 2A). Not a test runner — it's how the agent *looks* at the change.

## Mode selection (Build vs. Research/Ops)

`hooks/session-start` selects the mode automatically for a bound task in this
precedence order:

1. **Explicit task tag** — `mode:research` or `mode:ops` → **research/ops**;
   `mode:build` → **build** (overrides `work_dir`).
2. **Bound task's `work_dir`** — inside a git repo → **build**; existing
   non-git directory → **research/ops**.
3. **Ambiguous (`work_dir` missing/unset and no mode tag)** — ask the user
   **once** at bind time whether this is a repo build or research/ops work, and
   persist the choice: `flow update task <slug> --tag mode:build` or
   `flow update task <slug> --tag mode:research` (or `mode:ops`).

## The one rule (prevents drift)

| Mode | Canonical for **HOW** | Canonical for **WHY + status** |
|---|---|---|
| **Build** | Plan doc (`docs/superpowers/plans/…md`, git-tracked with the code) | Flow brief (`~/.flow/tasks/<slug>/brief.md`), which *links* to the plan |
| **Research / Ops** | Experiment log in the task's `updates/` (e.g., `updates/YYYY-MM-DD-experiment-log.md`) | Flow brief (`~/.flow/tasks/<slug>/brief.md`), which *links* to the log |

Never duplicate one into the other.

---

## The loop

### 1. Bind & load — flow (MANDATORY, first)
Binding is the spine, not a convenience. flow **refuses `in-progress` without a
bound session**, and **`flow done` refuses to close without one** (its KB sweep
reads the transcript). No bind → no lifecycle, no memory.
- Already bound? Good. Otherwise: new work → flow intake to create the task,
  then **`flow do --here <slug>`** (binding is what flips it to `in-progress` —
  never set status by hand; `flow update -status in-progress` is rejected
  without a session). Resuming → `flow do <slug>`.
- The bind auto-injects the brief + KB. **That is your warm start — read it, do
  not cold-start.**
  - In **build mode**: if the brief links a plan with unchecked `- [ ]` steps,
    hand superpowers the plan and resume mid-execution.
  - In **research/ops mode**: read the latest experiment log and progress notes
    in `updates/` and resume from the current hypothesis/gate.

### 2A. Build mode — superpowers (let it drive)
Hand control to superpowers and stay out of its way. **Which chain it runs
depends on the task shape** — don't force a plan onto a one-line fix:
- **Feature / new work →** `brainstorming` the spec (now seeded by the injected
  KB — a real head start), then `writing-plans`, then
  `subagent-driven-development` (or `executing-plans` without subagents), then
  `finishing-a-development-branch`. Save the plan to
  `docs/superpowers/plans/YYYY-MM-DD-<feature>.md` (repo, git-tracked;
  superpowers respects this user plan-location preference).
- **Bug / regression →** `systematic-debugging` (reproduce with a failing test
  first → fix → verify). No brainstorm, no plan doc — the failing test *is* the
  spec. Finish via `finishing-a-development-branch`.
- Either way, its gate stays its gate: tests pass + review clean +
  `verification-before-completion`. Don't add ceremony it already enforces.

**Frontend changes — verify in a real browser via the Playwright MCP.** Unit
tests passing is NOT evidence a UI change actually works. When the task touches
rendered UI (components, pages, styles, routing, forms), the
`verification-before-completion` gate must include browser evidence gathered
with the **Playwright MCP** (`mcp__playwright__browser_*` — agent browser
control, not a test runner):
- Start the dev server, then `browser_navigate` to its URL and drive the actual
  change — `browser_click`, `browser_type`, `browser_fill_form`,
  `browser_snapshot` (accessibility tree), `browser_take_screenshot`.
- Confirm the change *renders and behaves* as intended; the snapshot/screenshot
  is the concrete evidence the gate needs — including for a one-off tweak.
- Record it in the phase note (step 3): *"FE verified ✅ — screenshot at …"*.
  No browser evidence → the FE change is not "done".

### 2B. Research / Ops mode — hypothesis & go/no-go loop
Use when there is no git repo, plan doc, or branch to finish (experiments,
benchmarks, evaluating ideas, cloud/infra operations, research spikes). Do
**not** invent a code-shaped plan doc or invoke `finishing-a-development-branch`.
1. **Hypothesis & go/no-go gate (BEFORE running):** write down the hypothesis,
   the probe/experiment or ops action, and the **measurable go/no-go gate** in
   the experiment log (`updates/YYYY-MM-DD-experiment-log.md`, linked from
   `brief.md`).
2. **Probe / run:** execute the experiment, benchmark, or ops procedure. Keep
   large raw output out of the conversation (`ctx_*` / `duckdb-analysis` / log
   files).
3. **Measure:** record the observed metrics, evidence, and anomalies against
   the pre-stated gate.
4. **Log:** append the result as a dated flow progress note in `updates/`.
5. **Decide:** explicitly record **go**, **drop**, or **revise** (and the next
   hypothesis if revising).
6. **KB sweep:** finish with `flow done <slug>` to sweep the durable lesson into
   `~/.flow/kb/`.

### 3. Mark the trail — flow seams (non-invasive, during step 2)
Two lightweight **file writes** (not CLI — there is no `flow note`/`flow kb`).
Get paths from `flow show task <slug>`; don't reconstruct them.
- **After the plan or experiment log exists:** add `**Plan:** docs/superpowers/plans/…md`
  (build) or `**Experiment log:** updates/YYYY-MM-DD-experiment-log.md`
  (research/ops) to the brief, and write
  `~/.flow/tasks/<slug>/updates/YYYY-MM-DD-plan-written.md` (or initial log entry).
- **As each task/phase gate or experiment completes:** append
  `~/.flow/tasks/<slug>/updates/YYYY-MM-DD-<phase>.md` — concise summary
  (*"<phase> ✅ tests green, review clean — <what shipped>"* or experiment
  outcome + decision). These + the plan's `- [ ]` checkboxes / experiment log
  entries let a parked task resume cleanly. Park freely.

### 4. Close & compound — flow (turn the flywheel)
After `finishing-a-development-branch` merges/PRs the work (build mode) or the
final go/drop decision is logged (research/ops mode):
- `flow done <slug>` — sweeps the session transcript into the KB (decisions,
  conventions, what worked or failed). **Requires the step-1 bind**; if the task
  was never truly worked, `flow archive <slug>` instead.
- The sweep is automatic "lessons forward" — no manual step. If something is
  durable but the sweep might miss it, edit the relevant `~/.flow/kb/*.md`
  (`user`/`org`/`products`/`processes`/`business`) yourself. KB is **global, not
  task-scoped** — durable facts only, never ephemeral progress (that's `updates/`).

---

## Amplifiers (use flow's deeper features when they fit)
- **Recurring build or experiment shape → flow playbook.** If a shape repeats
  (same spec/experiment skeleton, same gates), save it as a `flow add playbook`
  so future runs replay the disciplined recipe as a fresh `flow run playbook`
  session.
- **Ongoing upkeep → flow owner.** For "keep repo X green" style outcomes, a
  flow owner can tick autonomously and run a superpowers debug/fix cycle each
  tick.
- **High-stakes escalation (optional).** Add extra reviewers (opencode / GLM via
  litellm) through superpowers' `requesting-code-review`. Not a mandatory gate —
  superpowers already reviews.

## Guardrails
- Don't micromanage superpowers' phases in build mode — it owns the HOW. flow
  touches only the edges (bind, trail, close).
- Don't force a code-shaped plan doc or `finishing-a-development-branch` onto
  research/ops tasks.
- Don't duplicate the plan or experiment log into the brief, or status into the
  plan/log.
- Notes/KB are files you Write, not commands. Don't run `flow add task --help`
  (it creates a task named "help"); for usage run `flow` or `flow <cmd>` bare.
- Evidence before "done" — show test + review output (build) or measured
  results against the pre-stated go/no-go gate (research/ops).
- Blocked? Set the flow task `waiting_on` and stop; don't guess.
- LSP silent? A plugin only declares *how* to launch its server — the server
  binary must be on the PATH Claude Code inherits, and CC must be **restarted**
  (not `--resume`d) after enabling a plugin. If defs/diagnostics are dead, check
  `command -v <server>` (e.g. gopls lives in `~/go/bin`, which must be on PATH).
  The session-start hook warns when an enabled LSP's binary is missing.
- CLAUDE.md / direct user instructions override this skill.
