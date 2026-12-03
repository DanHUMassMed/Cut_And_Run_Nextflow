# AGENTS.md — `Cut_And_Run_Nextflow`

Project-specific rules, invariants, and intentional SDLC harness for Antigravity and CLI agents working in this repository.

## 1. Project Overview & Work Modes

- **Pipeline:** `cutandrun-base` — modular Nextflow DSL2 (`>=25.10.4`) upstream CUT&RUN paired-end pipeline for **UMass Chan HPC (IBM Spectrum LSF + Singularity)**, feeding downstream `Cut_And_Run_Analysis`.
- **Separation of code and experiment state:** This repo is read-only pipeline code. Experiment runs live in external directories copied from `docs/Example_Run/` and pass `-c config/experiment.config`. Never re-add `includeConfig "${launchDir}/config/experiment.config"` to `nextflow.config`.
- **Work Mode Boundary (Prototyping vs. Production):**
  - *Exploration / Prototyping* (`test.nf`, scratch scripts, spike branches): fast iteration, minimal ceremony.
  - *Production Pipeline* (`main.nf`, `workflows/`, `modules/local/`, `conf/`, `lib/`, `docs/Example_Run/`): full Agentic Engineering discipline — explicit spec/intent, deterministic verification, and human approval.

## 2. Intentional SDLC Protocol

1. **Specify & Align (before multi-file or behavioral changes):** State the goal, edge cases, acceptance criteria, and files to touch. Confirm architectural or scientific trade-offs before editing.
2. **Implement within Guardrails:** Follow all cluster, DSL2, and container invariants below.
3. **Verify (Output + Trajectory):** Run all applicable deterministic checks (Section 6) and verify external dependencies (container tags, Bioconda versions, CLI flags) against live sources—never guess or fabricate them. Report exact commands and outcomes.
4. **Review & Sync:** Use `seqera ai` or `code-reviewer` for first-pass review on substantial changes, keep `README.md` and `docs/Example_Run/` in sync, and present concise diffs + evidence for human sign-off.
5. **Harness Maintenance:** Treat this file as versioned code. Whenever a recurring failure mode or cluster/tool gotcha is caught, propose a concise 1-line guardrail here so it never repeats.

### Human vs. Agent Ownership
- **Requires explicit human approval:** Biological/CUT&RUN defaults (`bowtie2_args`, `mapq_threshold`, `picard_remove_duplicates`, `trimmomatic_args`, `bamcoverage_norm`, `bamcoverage_bin_size`), DAG/architecture changes, persistent Wave `--freeze` builds, new external dependencies.
- **Autonomous execution (once scoped):** Isolated bug fixes, linting/formatting, config verification, doc/script sync, read-only audits.

## 3. Cluster & Runtime Invariants (UMass HPC)

- **LSF per-core memory:** Keep `executor.$lsf.perJobMemLimit = false` and `executor.$lsf.perTaskReserve = false` in `conf/base.config`. Never scope LSF settings globally in a way that overrides `-profile local`.
- **LSF queues & retries:** `short` queue limit is **8 hours**. Keep `time = { 4.h * task.attempt }`, attempt-scaled `memory`, `maxRetries = 2`, `queue = { task.time > 8.h ? 'long' : 'short' }`, and `resourceLimits`.
- **Singularity cache:** `singularity.cacheDir` defaults to `NXF_SINGULARITY_CACHEDIR` or `${HOME}/.singularity` (`/home/daniel.higgins-umw/.singularity` on UMass HPC). Do not hardcode user-specific paths.
- **No `conda` profile:** Conda is not used for execution; `modules/local/*/environment.yml` files exist as 1:1 specifications for Wave container builds.
- **Publishing & Dropbox:** Default `publish_dir_mode = 'link'` (hard links on shared filesystems; overrideable to `'copy'`). Dropbox staging (`docs/Example_Run/stage_dropbox.sh`) is **post-run only**—never add `rclone`/Dropbox processes to the Nextflow DAG.

## 4. Pipeline, DSL2 & Container Guardrails

- **BAM-only alignment chain:** No uncompressed SAM intermediates (`BOWTIE2_ALIGN` pipes to `samtools sort` and writes `${prefix}_bowtie2.log` synchronously before `cat >&2`; `PICARD_DEDUP` 3.5.0 runs `MarkDuplicates` on sorted BAM; `SAMTOOLS_MAPQ_FILTER` streams `view` → `sort -n` → `fixmate` → `view -f 2` → `sort` → `index`; `DEEPTOOLS_BAM_BW`, `SAMTOOLS_BAM_STATS`, and `HOMER_TAG_DIR` consume the filtered BAM/BAI in parallel).
- **Strict module isolation:** Processes under `modules/local/` must **never** read `params.*` directly. Pass tool options via `task.ext.args` / `task.ext.args2` in `conf/modules.config` or explicit `input:` channels.
- **Fail fast on inputs & toggles:** All `params.run_*` toggles default to `false`. Resolve input/fallback channels only when an active step requires them, always with `checkIfExists: true`. Validate required references (`bowtie2_index`, `chrom_sizes`) and step dependencies at startup.
- **Bowtie2 index resolution:** `resolveBowtie2Index` in `lib/utils.nf` must support both directory and prefix paths, require the literal `.` separator (`"${prefix_path}.*.bt2*"`), and fail fast if 0 or >1 indexes match.
- **Docker profile:** Keep `docker.runOptions = '-u $(id -u):$(id -g)'` (no manual `-v` bind mounts on relative or late-bound `params`).
- **Permanent container URIs only:** Use `community.wave.seqera.io/library/...` (Docker + `oras://` SIF) or verified `quay.io/biocontainers` + `depot.galaxyproject.org/singularity` URIs. Never commit ephemeral `wave.seqera.io/wt/<token>/...` URLs.
- **Shell script portability:** Scripts in `docs/Example_Run/` must work on Bash 3.2+ under `set -euo pipefail` (guard empty array/`"$@"` expansions with `if [[ $# -gt 0 ]]`).

## 5. Dynamic Skill & Tool Routing

Load specialized procedures on demand rather than duplicating them here:

| Task | Skill / Tool |
| :--- | :--- |
| Nextflow best-practices & bioinformatics audit | `seqera-cli-agent` (`seqera ai --headless "..."`) |
| Building / updating containers & `environment.yml` | `wave-container-freeze` (`.agents/skills/wave-container-freeze`) |
| Adding or refactoring a DSL2 module | `add-nextflow-module` (`.agents/skills/add-nextflow-module`) |
| Cutting a SemVer release tag | `tag-release` (`.agents/skills/tag-release`) |
| Multi-file feature / refactor planning | `spec-driven-development` (or `/plan`) |
| Pre-merge code review | `code-review-and-quality` / `code-reviewer` subagent |
| Root-cause debugging | `debugging-and-error-recovery` |
| High-stakes / irreversible logic check | `doubt-driven-development` |
| Commit message formatting | `git-commit-formatter` |

## 6. Definition of Done (Required Verification)

Run all applicable checks before completing changes and report exact commands + outcomes:
- **Nextflow syntax & lint:** `nextflow lint .` (or modified `.nf` / `.config` files).
- **Config resolution** (after editing `nextflow.config` or `conf/*.config`): `nextflow config -flat` (plus `-profile local` / `-profile docker` when profiles or executor settings change).
- **Shell scripts** (after editing `docs/Example_Run/*.sh`): `/bin/bash -n <script>`.
- **Containers / packages:** Verify HTTP 200 on Quay.io / Galaxy depot or `succeeded: true` on Wave build status.
