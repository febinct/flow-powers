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

## Division of labor (don't blur the two)

| Concern | Owner | Lives at |
|---|---|---|
| *What / why* + status + cross-session memory | **flow** | `~/.flow/tasks/<slug>/brief.md`, `updates/`, `~/.flow/kb/*.md` |
| *How* — spec, plan, execution, verification | **superpowers** | its skill chain + `docs/superpowers/plans/YYYY-MM-DD-<feature>.md` (repo, git-tracked) |

**superpowers owns the HOW end to end.** Its skills already are the methodology;
flow-powers does **not** re-invent or micromanage its phases. flow touches only
the *edges* — bind at the start, mark the trail at gates, close at the end.

The one rule against drift: **plan doc = canonical for HOW**; **flow brief =
canonical for WHY + status** and links to the plan. Never duplicate either into
the other.

## The seams (where flow touches superpowers — only the edges)

| # | Seam | What happens | Mechanism |
|---|---|---|---|
| 1 | **Bind & load** | `flow do --here <task>` binds the session and auto-injects brief + KB → superpowers `brainstorming` starts warm | CLI (mandatory) |
| 2 | **Plan artifact** | `writing-plans` → `docs/superpowers/plans/…md`; brief gets a `**Plan:** …` link | file write |
| 3 | **Gate trail + KB checkpoint** | as superpowers clears each task/phase gate → append `updates/YYYY-MM-DD-<phase>.md` (one line) + run `hooks/kb-checkpoint <slug>` | file write + helper |
| 4 | **Close & compound** | Finished tasks: `flow done` sweeps transcript into KB. Long-lived tasks: mid-session KB checkpoints (gates, PreCompact, weekly review) keep the KB current without closing | CLI + `hooks/kb-checkpoint` |

> **Verified by dogfooding.** flow gates the whole task lifecycle on `flow do`:
> a task can't go `in-progress` and can't be `flow done`-closed without a bound
> session. **Seam 1 binding is the spine, not a convenience.** Notes and KB are
> **file writes** — there is no `flow note` or `flow kb` subcommand.

## Long-lived tasks (first-class case)

Some tasks are long-lived workstreams — multi-week migrations, ongoing platform
ops, evolving research tracks — that stay `in-progress` for weeks and rarely or
never hit `flow done`. If the KB sweep runs **only** at `flow done`, those
tasks (often the richest source of durable lessons) contribute nothing to the
KB, and users end up maintaining ad-hoc side KBs outside flow.

flow-powers therefore treats **long-lived tasks** as a first-class case so the
KB flywheel does not depend on `flow done`:

1. **Phase-gate KB checkpoint** — right next to each progress note, call
   `hooks/kb-checkpoint <slug>`. Once `Facets-cloud/flow#137` lands (`flow
   checkpoint --kb` / `flow kb-checkpoint`), it runs flow's mid-session KB
   sweep directly; until then, it prints a structured checklist to distill
   durable facts into `~/.flow/kb/*.md` without closing the task.
2. **PreCompact hook** (see #2) — run the mid-session KB checkpoint before
   in-session context compaction drops earlier lessons.
3. **Weekly review** — `hooks/kb-checkpoint --weekly [--days 7] [--run]`
   scans every task `in-progress` for at least `N` days (default 7, override
   via `--days` or `FLOW_POWERS_LONG_LIVED_DAYS`) or tagged `long-lived`, and
   sweeps (or lists for review) their durable lessons into `~/.flow/kb/`. Can
   be run manually or scheduled autonomously via a `flow owner`.
4. **Ambient nudge** — `hooks/session-start` adds a one-line reminder when a
   bound session is on a long-lived `in-progress` task (`>= N` days or tagged
   `long-lived`).

KB stays **global, not task-scoped** — durable facts only (`user`, `org`,
`products`, `processes`, `business`), never ephemeral progress (that stays in
`updates/`).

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
- **Owners** — for standing outcomes ("keep repo X green", or weekly KB reviews
  via `hooks/kb-checkpoint --weekly --run`), a flow owner ticks autonomously on
  a schedule.
- **Automatic + checkpointed lessons.** `flow done` sweeps finished tasks into
  the KB automatically; mid-session KB checkpoints (`hooks/kb-checkpoint`,
  phase gates, PreCompact, weekly review) cover long-lived tasks that stay open.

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
