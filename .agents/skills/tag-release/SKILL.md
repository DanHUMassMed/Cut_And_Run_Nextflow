---
name: tag-release
description: >-
  On-demand SemVer release tagging workflow for Cut_And_Run_Nextflow.
  Use whenever the user asks to tag a release, bump manifest.version, or cut a
  reproducible pipeline version for HPC runs.
---

# Tag a Release (`Cut_And_Run_Nextflow`)

Use this skill whenever the user asks to tag the repository (e.g., "tag v1.0.0", "cut a release", "bump version and tag").

## 1. Pre-flight Checks
- Confirm the desired SemVer version (`vMAJOR.MINOR.PATCH`) and a concise release message.
- Ensure the working tree is clean (`git status -sb`) and you are on the intended branch (`main`).
- Check existing tags (`git tag --sort=-v:refname | head -n 10`) to confirm the next version number.

## 2. Run the Tagging Script
The bundled script `.agents/skills/tag-release/scripts/tag_release.sh` handles:
1. SemVer validation and clean-tree verification
2. `nextflow lint .` verification gate
3. Syncing `manifest.version` in `nextflow.config` (and committing the bump if needed)
4. Creating an annotated tag (`git tag -a vX.Y.Z -m "..."`)
5. Optionally pushing branch + tag when `--push` is passed

### Preview first (recommended)
```bash
.agents/skills/tag-release/scripts/tag_release.sh v1.0.0 "Initial production release" --dry-run
```

### Create local annotated tag
```bash
.agents/skills/tag-release/scripts/tag_release.sh v1.0.0 "Initial production release"
```

### Create and push tag to `origin` (only when the user asks to push)
```bash
.agents/skills/tag-release/scripts/tag_release.sh v1.0.0 "Initial production release" --push
```

## 3. Post-Tag HPC Sync Reminder
After pushing a tag, remind the user they can pin the HPC checkout to that exact release before running `./run.sh`:
```bash
git -C /path/to/Cut_And_Run_Nextflow fetch --tags
git -C /path/to/Cut_And_Run_Nextflow checkout v1.0.0
```
Each run then records `git_tag: "v1.0.0"` and the commit SHA in `${params.outdir}/pipeline_info/pipeline_version_*.yml` and `software_mqc_versions.yml`.
