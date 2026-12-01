---
name: wave-container-freeze
description: >-
  Build and verify permanent Biocontainers or frozen Wave community containers
  (Docker + Singularity ORAS SIF) for Cut_And_Run_Nextflow modules. Use whenever
  adding a new tool, upgrading a tool version, or fixing container/environment.yml drift.
---

# Wave & Biocontainers Build Runbook (`Cut_And_Run_Nextflow`)

## Hard Rules
- **Permanent URIs only:** Use `community.wave.seqera.io/library/...` (Docker + `oras://` Singularity SIF) or verified `quay.io/biocontainers/...` + `https://depot.galaxyproject.org/singularity/...`.
- **Never commit ephemeral URLs:** Reject any `wave.seqera.io/wt/<token>/...` URL (tokens expire).
- **Confirm before freezing:** Always get explicit user confirmation before submitting persistent Wave `freeze: true` builds.
- **1:1 `environment.yml` parity:** Keep `modules/local/<tool>/environment.yml` exact — it is the specification for rebuilding Wave containers.

## Option A: Single-Tool Biocontainer (Preferred When Only One Tool Is Needed)
1. Check latest active tag on Quay.io:
   ```bash
   curl -s "https://quay.io/api/v1/repository/biocontainers/<tool>/tag/?limit=5&onlyActiveTags=true" \
     | python3 -c "import sys, json; print('\n'.join(t['name'] for t in json.load(sys.stdin)['tags']))"
   ```
2. Verify the matching Galaxy Singularity depot image returns `HTTP 200`:
   ```bash
   curl -sI "https://depot.galaxyproject.org/singularity/<tool>:<tag>" | head -n 5
   ```
3. Update `modules/local/<tool>/environment.yml` and `modules/local/<tool>/main.nf`.

## Option B: Multi-Tool Frozen Wave Community Container
1. Edit `modules/local/<tool>/environment.yml` with exact channel-qualified versions (e.g., `bioconda::homer=4.11`).
2. **Dry-run first** against Wave's `/v1alpha2/container` API (`type: "CONDA"`, `freeze: true`, `dryRun: true`) for both Docker and Singularity (`"format": "sif"`):
   ```bash
   curl -s -X POST "https://wave.seqera.io/v1alpha2/container" \
     -H "Content-Type: application/json" \
     -d '{"packages":{"type":"CONDA","entries":["bioconda::tool1=x.y","bioconda::tool2=a.b"],"channels":["conda-forge","bioconda"]},"containerPlatform":"linux/amd64","freeze":true,"dryRun":true}'
   ```
   *(Repeat with `"format":"sif"` for the Singularity `oras://` image.)*
3. **Ask the user to confirm** the exact package list and target `community.wave.seqera.io/library/...` URIs.
4. Submit the real build (`"dryRun": false` / omit `dryRun`) for both Docker and `"format": "sif"`.
5. Poll build status until `DONE` / `succeeded: true`:
   ```bash
   curl -s "https://wave.seqera.io/v1alpha2/container/<requestId>/status"
   ```
6. Update `modules/local/<tool>/main.nf`:
   ```groovy
   container "${workflow.containerEngine in ['singularity', 'apptainer'] && !task.ext.singularity_pull_docker_container
       ? 'oras://community.wave.seqera.io/library/<image>:<sif_hash>'
       : 'community.wave.seqera.io/library/<image>:<docker_hash>'}"
   ```
7. Verify with `nextflow lint modules/local/<tool>/main.nf`.
