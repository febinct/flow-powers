# flow-powers — integration design

Combine **[flow](https://github.com/Facets-cloud/flow)** (cross-session memory +
task manager) with **[superpowers](https://github.com/obra/superpowers)**
(in-session dev methodology) into one workflow — the best of each, no forking.

## The core idea: a compounding flywheel, not a pipeline

Neither tool is missing a *step*. They're missing each other's *nature*:

- **superpowers** is a disciplined but **amnesiac** executor. It brainstorms →
  plans → builds (subagent-reviewed, TDD, verified) → finishes, at a quality one
  session can't match by hand — then forgets all of it at session end.
- **flow** is **memory + judgment**. It decides what/why, tracks status across
  days, and — the killer feature — `flow done` **sweeps the finished session's
  transcript into a KB that auto-injects into every future session.**

Chain them and the output is a flywheel:

```
   flow KB (auto-injected)  ──►  superpowers brainstorm starts WARM
            ▲                                   │
            │                                   ▼
   flow done sweeps the           plan → subagent-reviewed gated build
   transcript into the KB   ◄──   → finish
```

Each disciplined build permanently upgrades the "team-member": the KB gets
richer, so the next brainstorm is sharper. **That compounding is the product** —
not any single linear pass. Design decisions below all serve keeping the
flywheel turning.

## Two modes: Build vs. Research/Ops

Not every bound flow task is a git-repo build. Running benchmarks, evaluating
ideas against a measurable gate, operating cloud resources, and research spikes
have no git repo, no plan doc, and no branch to finish. Forcing the build loop
onto them causes the agent to either invent a code-shaped plan or drop the loop
altogether — losing the flow half of the flywheel (binding, notes, KB).

flow-powers therefore supports **two inner loops** sharing the same flow outer
loop:

| Concern | **Build mode** | **Research / Ops mode** |
|---|---|---|
| Applies when | `mode:build` tag, or `work_dir` is inside a git repo | `mode:research` / `mode:ops` tag, or `work_dir` is not a git repo |
| Ambiguous `work_dir` | Ask once at bind time, then tag with `mode:build` or `mode:research` |
| *What / why* + status + memory | **flow** (`brief.md`, `updates/`, `~/.flow/kb/*.md`) | **flow** (`brief.md`, `updates/`, `~/.flow/kb/*.md`) |
| *How* — canonical artefact | Plan doc (`docs/superpowers/plans/YYYY-MM-DD-<feature>.md`, git-tracked) | Experiment log in `updates/` (`updates/YYYY-MM-DD-experiment-log.md`) |
| Inner loop | **superpowers** (`brainstorming` → `writing-plans` → gated build → `finishing-a-development-branch`) | `hypothesis` → `probe/experiment` (pre-stated go/no-go gate) → `measure` → `log` → `decide` (go/drop/revise) |
| Gate | Tests pass + review clean + `verification-before-completion` (+ Playwright MCP for UI) | Measured evidence against the go/no-go gate written *before* running |

`hooks/session-start` inspects the bound task's tags and `work_dir` and names
the applicable mode directly, rather than pushing the build loop everywhere.

## Division of labor (don't blur the two)

**In build mode, superpowers owns the HOW end to end.** Its skills already are
the methodology; flow-powers does **not** re-invent or micromanage its phases.
flow touches only the *edges* — bind at the start, mark the trail at gates,
close at the end.

The one rule against drift: **plan doc (build) or experiment log in `updates/`
(research/ops) = canonical for HOW**; **flow brief = canonical for WHY +
status** and links to it. Never duplicate either into the other.

## The seams (where flow touches superpowers — only the edges)

| # | Seam | What happens | Mechanism |
|---|---|---|---|
| 1 | **Bind & load** | `flow do --here <task>` binds the session and auto-injects brief + KB → superpowers `brainstorming` starts warm | CLI (mandatory) |
| 2 | **Plan artifact** | `writing-plans` → `docs/superpowers/plans/…md`; brief gets a `**Plan:** …` link | file write |
| 3 | **Gate trail** | as superpowers clears each task/phase gate → append `updates/YYYY-MM-DD-<phase>.md` (one line) | file write |
| 4 | **Close & compound** | `finishing-a-development-branch` → `flow done` sweeps transcript into KB → next brainstorm is smarter | CLI |

> **Verified by dogfooding.** flow gates the whole task lifecycle on `flow do`:
> a task can't go `in-progress` and can't be `flow done`-closed without a bound
> session. **Seam 1 binding is the spine, not a convenience.** Notes and KB are
> **file writes** — there is no `flow note` or `flow kb` subcommand.

## Why the work-atom already lines up

- superpowers task right-sizing: *"the smallest unit that carries its own test
  cycle and is worth a fresh reviewer's gate."*
- flow task/update model: a unit of work with its own brief + progress notes.

Both define the same atom. flow-powers just makes superpowers' gate (tests +
review) leave a flow trail — no reconciliation needed. And the plan's `- [ ]`
checkboxes double as flow's resumable phase state.

## Amplifiers (flow features worth reaching for)

- **Playbooks** — when a build *shape* recurs, save it as a flow playbook; each
  run replays the disciplined superpowers recipe as a fresh, reproducible
  session. Turns a one-off good build into a repeatable one.
- **Owners** — for standing outcomes ("keep repo X green"), a flow owner ticks
  autonomously and can run a superpowers debug/fix cycle each tick.
- **Lessons are automatic.** "Carry lessons forward" is not a manual step — the
  `flow done` sweep does it. Only hand-edit `kb/*.md` for a durable fact the
  sweep might miss. KB is **global, not task-scoped** — durable facts only.

## What this is NOT

- Not a fork or a merged binary. All four upstreams (flow, superpowers,
  context-mode, claude-code-lsps) stay as pinned submodules under `vendor/` for
  reference; the runtime targets your **installed** copies, not the vendored ones.
- Not a re-implementation of either. It's a thin orchestrator that binds flow's
  memory to superpowers' discipline at four edges — and otherwise gets out of
  the way.

## Session-limit mitigation

superpowers' subagent-heavy verification can burn a session in ~15–20 min. The
mitigation is structural: every gate writes a flow note and the plan encodes
state as `- [ ]` checkboxes, so a fresh `flow do <task>` resumes mid-plan
cleanly. Park-and-resume is a feature, not a failure — and it's exactly what
flow was built for.
