# Agentic Engineering SDLC for Nextflow Pipelines

> *"It's the transition from writing code to expressing intent, and trusting intelligent systems to translate that intent into working software."*
> — *The New SDLC With Vibe Coding* (Google, May 2026)

This guide describes how to set up and operate a **Nextflow DSL2** project using **Agentic Engineering**—the disciplined end of the AI-assisted development spectrum. It translates the principles of context engineering, harness engineering, verification-as-contract, and conductor/orchestrator workflows into a repeatable Nextflow blueprint modeled on `Cut_And_Run_Nextflow`.

---

## 1. Why Nextflow Projects Need Agentic Engineering (Not Vibe Coding)

AI-assisted development sits on a spectrum:

| Dimension | Vibe Coding | Agentic Engineering |
| :--- | :--- | :--- |
| **Intent** | Ad-hoc natural language prompts | Explicit specs, constraints, and acceptance criteria |
| **Context** | Raw file dumps repeated every turn | Tiered static rules (`GEMINI.md`/`AGENTS.md`) + dynamic skills |
| **Verification** | *"It looks right"* | Deterministic checks (`nextflow lint`, `nextflow config`, `bash -n`, `-stub-run`) + live registry verification |
| **Human role** | Copy-pasting errors back into chat | Defining intent, architecture, biological judgment, and guardrails |
| **Best for** | Throwaway scripts, quick spikes | Production bioinformatics pipelines |

In a Nextflow HPC pipeline, **80% of the code is boilerplate** (channel wiring, module scaffolding, `publishDir` rules, doc tables), while the **remaining 20%** carries high scientific and operational risk:
- Silent no-ops when a glob matches zero files without `checkIfExists: true`
- Uncompressed SAM round-trips multiplying disk usage by 5–6×
- Ephemeral `wave.seqera.io/wt/<token>` URLs expiring mid-project
- LSF memory accounting (per-core vs. per-job) or queue wall-time limits failing retries
- Subtle biological bugs (e.g., MAPQ filtering leaving orphaned singletons without `fixmate` + `-f 2`)

**Agentic Engineering** solves this with the equation:

$$\text{Agent} = \text{Model} + \text{Harness}$$

You don't rely on clever prompts or hope the model remembers your cluster rules. You build a **versioned harness**—context files, skills, verification gates, and review tools—that turns high-level intent into verified, reproducible pipeline code.

---

## 2. The 3-Tier Context Architecture

Every token in a static rule file is paid on **every turn of every session**. Bloated static rules waste tokens and dilute signal; missing static rules cause repeated mistakes. Treat the boundary between **static** and **dynamic** context as a first-class architectural decision:

```text
Tier 1 — Global Static Context (always loaded across ALL projects, ultra-lean ~2–3 KB)
  ~/.gemini/GEMINI.md          (Antigravity / Gemini CLI)
  ~/.claude/CLAUDE.md          (Claude Code, if used)
  └── Universal, stack-agnostic SDLC discipline, scope control, verification contract,
      harness evolution, and response protocol.

Tier 2 — Project Static Context (always loaded per repo, versioned in Git, ~4–8 KB)
  <project-root>/AGENTS.md
  └── Repo-specific HPC/executor invariants, DSL2 guardrails, prototyping vs. production
      boundaries, human approval gates, dynamic skill routing, and Definition of Done.

Tier 3 — Dynamic Context / Skills (loaded ON DEMAND only when a task matches)
  Global skills:   ~/.agents/skills/<skill>/SKILL.md  (symlinked to ~/.gemini/config/skills/)
  Global plugins:  ~/.gemini/config/plugins/<plugin>/
  Project skills:  <project-root>/.agents/skills/<skill>/SKILL.md
  └── Multi-step procedural runbooks (Wave container builds, adding a DSL2 module,
      Seqera AI audits, Python/React stack rules).
```

---

## 3. Step 1: Audit & Slim Your Parent `GEMINI.md` / `CLAUDE.md`

Before configuring a Nextflow repository, inspect your global instruction file (`~/.gemini/GEMINI.md` for Antigravity/Gemini, or `~/.claude/CLAUDE.md` for Claude Code).

### What to Look For in an Audit
1. **Stack leakage in global static context:** If your global `GEMINI.md` contains rules for Python (`uv`, `pydantic`, `Makefile`) or frontend stacks (`Vite`, `React`, `MUI`), those rules are injected into *every turn* of your Nextflow sessions—burning tokens and contradicting the repo.
2. **Stale or competing root files:** Check `${HOME}/AGENTS.md`, `${HOME}/GEMINI.md`, or old tool configs. Antigravity walks up from CWD only to the `.git` repository root and loads global rules from `~/.gemini/GEMINI.md`—files at `${HOME}/AGENTS.md` or `~/.agents/AGENTS.md` are ignored inside git repos and only create confusion.
3. **Cross-agent alignment:** `<project-root>/AGENTS.md` is natively read by Antigravity, OpenCode, Codex, and `seqera ai`. If you also occasionally use another global driver (e.g., OpenCode reading `~/.config/opencode/AGENTS.md` or Claude Code reading `~/.claude/CLAUDE.md`), symlink it to your single global source of truth rather than duplicating rules.

### How to Refactor Global Rules
- **Move stack-specific rules out of `GEMINI.md` into dynamic skills** under `~/.agents/skills/` (symlinked into `~/.gemini/config/skills/`):
  - e.g., `python-backend-solid/SKILL.md` and `vite-react-mui/SKILL.md`
  - Nothing is lost—those rules activate automatically whenever you open a Python or React repo, and cost zero tokens in Nextflow repos.
- **Keep `~/.gemini/GEMINI.md` universal (~2–3 KB)** with six core principles:
  1. **Spec before code** — proportional to task risk.
  2. **Scope discipline** — smallest coherent change; extend existing patterns; flag out-of-scope improvements separately.
  3. **Prototyping vs. production** — isolate spikes; require deterministic verification + human review before merging/running in production.
  4. **Architecture & clean boundaries** — favor simple, modular designs; apply SOLID where it improves maintainability and avoid premature abstraction.
  5. **Verification is the contract** — explicitly distinguish checks that passed, failed, were skipped, or could not be run; verify external packages/tags/APIs against live sources.
  6. **Harness evolution** — turn recurring or non-obvious failure modes into concise 1-line guardrails in `AGENTS.md` or a skill (avoiding one-off bloat and duplication).

---

## 4. Step 2: Create the Project Harness (`<project-root>/AGENTS.md`)

Place `AGENTS.md` at the **repository root** and commit it to Git. Antigravity automatically discovers and loads it on startup as an `always_on` workspace rule for the entire repository, and external agents like `seqera ai` read it as well.

### Recommended Structure (Target: 4–8 KB, well under the 24 KB cap)

```markdown
# AGENTS.md — `<pipeline-name>`

## 1. Project Overview & Work Modes
- Pipeline purpose, Nextflow minimum version (`>=25.10.4`), target cluster/executor.
- Code vs. experiment state separation (e.g., external run dirs passing `-c config/experiment.config`).
- **Work Mode Boundary:**
  - *Exploration / Prototyping* (`test.nf`, scratch scripts, spike branches): fast iteration.
  - *Production Pipeline* (`main.nf`, `workflows/`, `modules/`, `conf/`, `lib/`, `docs/Example_Run/`):
    full Agentic Engineering discipline — spec, verification, and human approval.

## 2. Intentional SDLC Protocol
1. **Specify & Align:** State goal, edge cases, acceptance criteria, and affected files before multi-file edits.
2. **Implement within Guardrails:** Follow all cluster, DSL2, and container invariants below.
3. **Verify (Output + Trajectory):** Run deterministic checks and verify external container/package URIs live.
4. **Review & Sync:** First-pass review with `seqera ai` / `code-reviewer`; sync `README.md` and example configs.
5. **Harness Maintenance:** Add a 1-line guardrail whenever a recurring failure mode or cluster gotcha is caught.

### Human vs. Agent Ownership
- **Requires explicit human approval:** Biological/algorithmic defaults, DAG/architecture changes,
  persistent Wave `--freeze` builds, new external dependencies.
- **Autonomous execution (once scoped):** Isolated bug fixes, linting, config checks, doc/script sync, audits.

## 3. Cluster & Runtime Invariants
- Executor memory semantics (e.g., LSF per-core: `perJobMemLimit = false`, `perTaskReserve = false`).
- Queue wall-time limits and attempt-scaled retry policy (`time`, `memory`, `maxRetries`, `resourceLimits`).
- Container engine defaults and cache directory (`NXF_SINGULARITY_CACHEDIR` / `${HOME}/.singularity`).
- Conda execution policy (e.g., `environment.yml` used solely as 1:1 specs for Wave container builds).
- Publishing mode (`link` vs. `copy`) and post-run staging boundaries (never read `publishDir` inside the DAG).

## 4. Pipeline, DSL2 & Container Guardrails
- Data-format invariants (e.g., BAM-only alignment chain, synchronous log writing).
- Strict module isolation: never read `params.*` inside `modules/local/*`; use `task.ext.args`.
- Fail-fast inputs: all `run_*` toggles default to `false`; resolve active inputs/fallbacks with `checkIfExists: true`.
- Permanent container URIs only (`community.wave.seqera.io/library/...` or verified Biocontainers; never `wave.seqera.io/wt/`).
- Shell script portability (Bash 3.2+ safe under `set -euo pipefail`).

## 5. Dynamic Skill & Tool Routing
| Task | Skill / Tool |
| :--- | :--- |
| Nextflow best-practices & bioinformatics audit | `seqera-cli-agent` (`seqera ai --headless "..."`) |
| Building / updating containers & `environment.yml` | `wave-container-freeze` (`.agents/skills/wave-container-freeze`) |
| Adding or refactoring a DSL2 module | `add-nextflow-module` (`.agents/skills/add-nextflow-module`) |
| Multi-file feature / refactor planning | `spec-driven-development` (or `/plan`) |
| Pre-merge code review | `code-review-and-quality` / `code-reviewer` subagent |
| Root-cause debugging | `debugging-and-error-recovery` |
| Commit message formatting | `git-commit-formatter` |

## 6. Definition of Done (Required Verification)
- `nextflow lint .` (0 errors)
- `nextflow config -flat` (plus `-profile local` / `-profile docker` when profiles change)
- `/bin/bash -n <script>` for modified shell scripts
- Live HTTP 200 / Wave `succeeded: true` check for any new or updated container URI
```

---

## 5. Step 3: Build Repo-Local Dynamic Skills (`<project>/.agents/skills/`)

Keep `AGENTS.md` focused on **invariants and rules** (*what must always be true*). Move **multi-step procedural runbooks** (*how to perform a recurring workflow*) into `<project-root>/.agents/skills/<skill-name>/SKILL.md`.

### When to Create a Repo-Local Skill
- **Do create** when a multi-step procedure is unique to this pipeline, error-prone if done from memory, and would add 40+ lines of noise to `AGENTS.md`.
- **Do NOT create** for general capabilities already covered by global skills/plugins (`seqera-cli-agent`, `spec-driven-development`, `code-review-and-quality`, `test-driven-development`, `git-commit-formatter`).

### Skill Structure & Frontmatter
```text
<project-root>/
├── AGENTS.md
└── .agents/
    └── skills/
        ├── wave-container-freeze/
        │   └── SKILL.md
        └── add-nextflow-module/
            └── SKILL.md
```

Every `SKILL.md` starts with YAML frontmatter. The `description` is the trigger—Antigravity loads only `name` + `description` at startup and reads the full file **only** when a task matches:

```yaml
---
name: wave-container-freeze
description: >-
  Build and verify permanent Biocontainers or frozen Wave community containers
  (Docker + Singularity ORAS SIF) for pipeline modules. Use whenever adding a
  new tool, upgrading a tool version, or fixing container/environment.yml drift.
---
```

### High-Value Nextflow Repo Skills (Proven in `Cut_And_Run_Nextflow`)
1. **`wave-container-freeze`** — Encodes the exact sequence: check Quay.io active tags → verify HTTP 200 on Galaxy Singularity depot → for multi-tool images, dry-run Wave's `/v1alpha2/container` API (`type: "CONDA"`, `freeze: true`) for both Docker and `"format": "sif"` → get human confirmation → submit & poll until `succeeded: true` → update `main.nf` (rejecting any ephemeral `wave.seqera.io/wt/` URL) → `nextflow lint`.
2. **`add-nextflow-module`** — Encodes the end-to-end DSL2 checklist: specify first → create `modules/local/<tool>/{environment.yml,main.nf}` (no `params.*`, `versions` topic emit, `stub:`) → wire `conf/modules.config` → add toggle + fail-fast fallback in `main.nf` & `workflows/` → sync `README.md` + `docs/Example_Run/` → run verification gate.
3. *(Add later only when earned)* **`hpc-triage`** — Codify cluster-specific debugging once real production runs reveal recurring scheduler/container patterns.

---

## 6. Step 4: Conducting & Orchestrating Development Through Intent

With the harness in place, your daily role shifts from typing Groovy/Bash syntax to moving fluidly between two modes depending on task risk and ambiguity:

```text
                    High Ambiguity / Scientific Trade-off
                                     │
         ┌───────────────────────────┴───────────────────────────┐
         ▼                                                       ▼
  CONDUCTOR MODE                                         ORCHESTRATOR MODE
  (Hands-on, real-time, step-by-step)                    (Goal-driven, delegated)
  • Novel pipeline architecture / DAG changes            • Best-practices audits (seqera ai)
  • Biological parameter choices (Bowtie2, MAPQ, dedup)  • Well-scoped bug fixes & refactors
  • Ambiguous edge cases ("the 20% problem")             • Module isolation / config cleanup
  • Interactive debugging on unfamiliar cluster quirks   • Docs & example-run synchronization
```

### How to Express Intent Effectively

Give the agent **intent, constraints, and acceptance criteria** rather than keystroke-level instructions—and ask for an explanation *before* edits whenever a trade-off is uncertain.

| Weak ("Vibe") Prompt | Strong (Intent-Driven) Prompt |
| :--- | :--- |
| *"Fix the bowtie2 index bug"* | *"Review H6 (Bowtie2 index glob). We cannot assume the user knows the exact file prefix—they may pass either a directory or a prefix. Explain the safest approach before editing."* |
| *"Update LSF config"* | *"Fix H2 in `conf/base.config`: use `time = { 4.h * task.attempt }` with `maxRetries = 2`. Note that UMass LSF accounts memory per-core and the `short` queue has an 8-hour limit. Verify with `nextflow config` for both default and `-profile local`."* |
| *"Check if the pipeline is good"* | *"Use the `seqera ai` skill to critically review the codebase against Nextflow `>=25.10` and CUT&RUN best practices, organized by severity with file/line references, and write the report to `review-dec-1.md`."* |
| *"Upgrade Picard"* | *"Upgrade Picard from 2.5.0 to a verified 3.x Biocontainer (both Quay.io Docker and Galaxy Singularity HTTP 200), update `environment.yml` and CLI flags, and run `nextflow lint`."* |

### Orchestrating Multi-Agent Reviews & Verification
1. **Independent first-pass review:** Delegate Nextflow/bioinformatics audits to `seqera ai --headless` (domain specialist) or the `code-reviewer` subagent (fresh context) *before* human review.
2. **Verify both Output and Trajectory:**
   - **Output check:** Did `nextflow lint .`, `nextflow config -flat`, and `/bin/bash -n` pass?
   - **Trajectory check:** Did the agent actually test live registries instead of guessing container tags? Did it distinguish checks that passed vs. could not be run locally (e.g., LSF job submission)?
3. **Challenge agent claims:** When an agent flags a high-severity issue that contradicts your runtime experience (e.g., *"relative `fastq_dir` breaks Docker"* when you run Singularity, or *"Singularity re-downloads containers"* when your HPC sets `NXF_SINGULARITY_CACHEDIR`), ask it to verify against the resolved config (`nextflow config -flat`). Concrete evidence prevents wrong fixes.

### The Harness Feedback Flywheel (Compounding Quality)
Every time a real failure mode is uncovered during review or execution, **upgrade the harness** with a concise 1-line rule so neither you nor any future agent hits it again. Examples captured during `Cut_And_Run_Nextflow` hardening:

| Failure Mode Discovered | Permanent Guardrail Added |
| :--- | :--- |
| `nextflow.config` unconditionally included `${launchDir}/config/experiment.config` | `AGENTS.md`: Never `includeConfig` experiment state; always pass `-c config/experiment.config`. |
| In-workflow `rclone` raced with async `publishDir` and missed `pipeline_info/` | `AGENTS.md`: Dropbox staging is post-run only; never add upload processes to the DAG. |
| `seqera containers build --freeze` returned expiring `wave.seqera.io/wt/` URLs | `.agents/skills/wave-container-freeze`: Always use Wave `/v1alpha2/container` with `freeze: true` and reject `wt/` URLs. |
| Bash 3.2 `set -u` crashed on empty `"${filter_args[@]}"` in `stage_dropbox.sh` | `AGENTS.md`: Guard empty array/`"$@"` expansions with `if [[ $# -gt 0 ]]` in Bash 3.2+ scripts. |
| `docker.runOptions` GString expanded `-v '${params.fastq_dir}:...'` to `-v 'null:null'` | `AGENTS.md`: Keep `docker.runOptions = '-u $(id -u):$(id -g)'`; no manual `-v` mounts on `params`. |

---

## 7. New Nextflow Project Bootstrap Checklist

Use this checklist whenever initializing a new Nextflow pipeline repository:

- [ ] **Audit global rules (`~/.gemini/GEMINI.md` / `~/.claude/CLAUDE.md`):** Confirm it contains only stack-agnostic SDLC & response directives (<3 KB) and no leaking Python/React/other-stack rules.
- [ ] **Verify global skills:** Confirm `seqera-cli-agent` and core SDLC skills (`spec-driven-development`, `code-review-and-quality`, `debugging-and-error-recovery`) are installed and discoverable.
- [ ] **Create `<project-root>/AGENTS.md`:** Define work mode boundary (prototyping vs. production), human approval gates, HPC/executor invariants, DSL2 module isolation, fail-fast input rules, dynamic skill routing table, and Definition of Done.
- [ ] **Create `<project-root>/.agents/skills/`:** Add `wave-container-freeze` and `add-nextflow-module` (tailored to your pipeline's directory layout and publish conventions).
- [ ] **Separate code from run state:** Create a `docs/Example_Run/` template (`config/experiment.config`, `config/samplesheet.csv`, `run.sh`) and pass experiment configs strictly via `-c`.
- [ ] **Baseline lint & config check:** Run `nextflow lint .` and `nextflow config -flat` (across all profiles) before writing feature code.
- [ ] **Establish the review loop:** Run `seqera ai --headless` at major milestones, capture findings in a dated review report, fix in priority order (Critical → High → Medium), and promote recurring lessons into `AGENTS.md`.
