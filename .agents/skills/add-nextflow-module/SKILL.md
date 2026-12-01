---
name: add-nextflow-module
description: >-
  End-to-end checklist for adding or refactoring a DSL2 module in Cut_And_Run_Nextflow.
  Use whenever creating a new process under modules/local/, changing module inputs/outputs,
  or modifying publish paths and step toggles.
---

# Add / Refactor Nextflow DSL2 Module (`Cut_And_Run_Nextflow`)

## 1. Specify Before Coding
State the process name, inputs/outputs, step toggle (`params.run_<step>`), fallback behavior when upstream steps are disabled, published directory under `${params.outdir}`, and container strategy. Confirm with the user before editing.

## 2. Create / Update the Module (`modules/local/<tool>/`)
- `environment.yml`: Pin exact `conda-forge` / `bioconda` package versions matching the container 1:1.
- `main.nf`:
  - Set `tag "${meta.id}"` and appropriate resource `label` (`process_single`, `process_low`, `process_medium`, `process_high`).
  - **Never read `params.*` inside the process.** Use `task.ext.args`, `task.ext.args2`, `task.ext.prefix`, or explicit `input:` channels.
  - Emit tool version(s) to the `versions` topic channel (`topic: versions`).
  - Write logs synchronously (`2> "${prefix}_tool.log"; cat "${prefix}_tool.log" >&2`) rather than `2> >(tee ...)`.
  - Keep intermediate alignments in BAM (never uncompressed SAM).
  - Include a `stub:` block that creates every declared output file/directory.

## 3. Configure Module & Publishing (`conf/modules.config`)
- Wire `ext.args` / `ext.args2` from `params.*` closures.
- Set `publishDir` using `mode: params.publish_dir_mode` (defaults to `'link'`).

## 4. Wire Parameters, Validation & DAG
- `nextflow.config`: Declare `run_<step> = false` and any tool parameters in `params {}`.
- `main.nf`:
  - Include `params.run_<step>` in `any_step_enabled` and the startup `log.info` banner.
  - Validate required upstream toggles or resolve fallback inputs with `checkIfExists: true` ONLY when an active step needs them.
- `workflows/cutandrun_base.nf`: Import the module, wire channels, and emit outputs.

## 5. Sync Docs & Example Run
- `README.md`: Update Pipeline Overview table, Mermaid DAG, Repository Structure, Step Toggles table, and Output Directory Structure.
- `docs/Example_Run/config/experiment.config`: Add the new `run_<step>` toggle and any new parameters.
- `docs/Example_Run/stage_dropbox.sh`: Add or update `sync_dir` entries if outputs should be staged to Dropbox (keep Bash 3.2+ safe under `set -euo pipefail`).

## 6. Verification Gate
Run all applicable checks and report exact results:
```bash
nextflow lint .
nextflow config -flat
/bin/bash -n docs/Example_Run/stage_dropbox.sh
```
