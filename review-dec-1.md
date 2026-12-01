# Code Review: CUT&RUN Upstream Pipeline (`Cut_And_Run_Nextflow`)

**Date:** 2026-12-01  
**Reviewer:** Seqera AI (`seqera ai` CLI v1.14.0)  
**Target Standard:** Nextflow `>=25.10.4` & nf-core / CUT&RUN Best Practices

## Executive Summary

The pipeline parses cleanly: `nextflow lint` (Nextflow 26.10) reported 19 files with no syntax errors. The real problems are in runtime correctness, I/O efficiency, portability, and operational reliability rather than syntax. The highest-impact issues are:

- **Silent no-ops on missing inputs:** Several missing or unset inputs cause steps to be skipped silently while the pipeline still reports success.
- **Publish-directory race condition:** The Dropbox staging process reads directly from `outdir` while Nextflow may still be copying published files in the background, and before `pipeline_info/` reports are written.
- **Uncompressed SAM round-tripping:** Uncompressed SAM files are written between steps and published to `results/`, multiplying disk footprint by ~5–6× per sample.
- **Unrecoverable LSF resource limits:** No `time` directives or attempt-scaled retries are configured, so jobs hitting LSF wall-time limits retry with identical resources and fail again.
- **Hardcoded config include & documentation drift:** `nextflow.config` unconditionally includes `${launchDir}/config/experiment.config`, breaking portability, while `README.md` and `docs/Example_Run/stage_dropbox.sh` describe an obsolete directory layout and module set.

---

## 🔴 Critical

### C1. Missing inputs make steps quietly do nothing
- **Where:**
  - `main.nf:26-28, 80-95`
  - `lib/utils.nf` (`resolvePairedFastq`, `resolveInputFiles`, `resolveBamBai`)
  - `workflows/cutandrun_base.nf:176-193`
- **What goes wrong:**
  - Every `channel.fromPath` and `channel.fromFilePairs` call omits `checkIfExists: true`.
  - `params.input_fastq` defaults to `null` (`nextflow.config:41-42`); when unset, `ch_raw_reads` becomes `channel.empty()`.
  - `main.nf:26` validates `params.fastq_dir`, but `params.fastq_dir` is never used to discover inputs. The startup check passes, nothing runs, and the workflow still exits with **success**.
  - The same silent-skip bug occurs for:
    - `run_homer_ucsc_bw = true` with `run_homer_tag_dir = false`: there is no fallback channel for existing tag directories, so `HOMER_UCSC_BW` receives `channel.empty()` and never runs.
    - `run_trimmed_fastqc = true` or `run_bowtie2_align = true` with `run_trimmomatic = false` and `input_trimmed_fastq = null`.
    - Any disabled upstream step whose expected fallback folder under `outdir` is empty or misnamed.
- **Recommended Fix:**
  - Pass `checkIfExists: true` to every `fromPath` / `fromFilePairs` call that an active step depends on.
  - Fail fast at startup whenever an enabled step lacks an active producer or explicit fallback input, e.g.:
    ```groovy
    if (params.run_homer_ucsc_bw && !params.run_homer_tag_dir) {
        error("params.run_homer_ucsc_bw = true requires params.run_homer_tag_dir = true (or an explicit existing tag directory input).")
    }
    ```
  - Either require `params.input_fastq` explicitly or derive its default from `params.fastq_dir` (`"${params.fastq_dir}/*_R{1,2}_*.f*q.gz"`), matching the README.

### C2. The Dropbox upload reads `outdir` while Nextflow may still be copying files there
- **Where:**
  - `workflows/cutandrun_base.nf:282-308`
  - `modules/local/rclone/stage_dropbox/main.nf`
  - `bin/stage_results_dropbox.sh`
- **What goes wrong:**
  - Nextflow publishes files to `publishDir` asynchronously in the background. Nextflow documentation explicitly warns against downstream processes reading from published directories.
  - The `ch_stage_barrier` (`.collect()` across output channels) only waits for upstream tasks to emit outputs into `work/`, not for asynchronous `publishDir` copies to finish. `rclone` can therefore upload incomplete or missing directories.
  - `pipeline_info/` artifacts (`execution_report`, `execution_timeline`, `execution_trace`, `pipeline_dag`) are generated at **workflow completion**, after `RCLONE_STAGE_DROPBOX` has already finished — so it uploads either nothing or stale reports from a previous run.
  - `cache false` forces a full re-upload on every `-resume`.
  - The process reads `${outdir}` directly from the host filesystem instead of staged process inputs, which only works under `executor = 'local'` and breaks on Seqera Platform or cloud executors.
- **Recommended Fix:**
  - Remove `RCLONE_STAGE_DROPBOX` from the workflow DAG. Trigger syncing after Nextflow exits via an external post-run step (e.g., in `run.sh` or `docs/Example_Run/stage_dropbox.sh` after updating its directory list) or a post-execution hook.

### C3. `nextflow.config` unconditionally requires `${launchDir}/config/experiment.config`
- **Where:** `nextflow.config:89`
- **What goes wrong:**
  - Any invocation from a directory without `config/experiment.config` fails during config parsing. This breaks `nextflow config` from the repo root, CI checks, Seqera Platform launches, and stub runs from other directories.
  - `docs/Example_Run/run.sh:8` also passes `-c config/experiment.config`, loading the same file twice and making config precedence harder to reason about.
- **Recommended Fix:**
  - Delete `includeConfig "${launchDir}/config/experiment.config"` from `nextflow.config` and rely strictly on `-c` / `-params-file`.
  - Declare `outdir = null` (and all other parameters) explicitly in `nextflow.config`'s `params {}` block.

---

## 🟠 High

### H1. Uncompressed SAM files flow between steps and are published
- **Where:**
  - `modules/local/bowtie2/main.nf:15, 32`
  - `modules/local/samtools/main.nf:14, 21-25`
  - `modules/local/deeptools/main.nf:29`
  - `conf/modules.config:59-64, 82-87`
- **What goes wrong:**
  - Each sample round-trips through uncompressed SAM twice: SAM (`BOWTIE2_ALIGN`) → BAM (`PICARD_DEDUP`) → SAM (`SAMTOOLS_MAPQ_FILTER`) → BAM (`DEEPTOOLS_BAM_BW`).
  - Both uncompressed SAMs are published with `mode: 'copy'`, consuming ~5–6× the BAM size per sample across `work/` and `results/`.
  - `picard SortSam` also incurs unnecessary I/O parsing plain-text SAM.
- **Recommended Fix:**
  - Pipe Bowtie2 directly to `samtools sort`: `bowtie2 ... | samtools sort -@ ${task.cpus} -o "${prefix}.sorted.bam"` (the `BOWTIE2_ALIGN` container already includes `samtools`).
  - Output BAM directly from `SAMTOOLS_MAPQ_FILTER` (`samtools view -b -@ ${task.cpus} -q ${mapq} ... -o "${prefix}_mapqfilter.bam"`) and index it.
  - HOMER `makeTagDirectory` accepts BAM files natively.
  - Avoid publishing large intermediate alignments, or use `mode: 'link'` where supported.

### H2. Resource settings cannot handle LSF wall-time or memory limits
- **Where:** `conf/base.config:9-47`
- **What goes wrong:**
  - No `time` directive is defined anywhere.
  - All labels except `process_high` submit to the `short` queue, including `BOWTIE2_ALIGN` and `PICARD_DEDUP`.
  - Exit status `140` (LSF run-time limit) triggers a retry (`maxRetries = 1`) with **identical** `memory`, `time`, and `queue`, guaranteeing the retry fails the same way.
  - No `resourceLimits` guard is set.
  - `cpus = '4'` (and label `cpus`) are strings rather than integers.
  - The `error_retry` label is defined (`conf/base.config:44-47`) but never applied to any process.
- **Recommended Fix:**
  - Define `time` per label and scale `memory` and `time` dynamically with `task.attempt` (e.g., `memory = { 32.GB * task.attempt }`, `time = { 4.h * task.attempt }`) with `maxRetries = 2`.
  - Add `resourceLimits = [ cpus: 32, memory: 256.GB, time: 72.h ]`.
  - Select LSF queue dynamically from `task.time` (e.g., `queue = { task.time > 4.h ? 'long' : 'short' }`).
  - Verify whether UMass LSF accounts memory per-job or per-core and configure `executor.perJobMemLimit` / `perTaskReserve` accordingly.

### H3. Missing `chrom_sizes` file is silently ignored until late failure
- **Where:**
  - `lib/utils.nf:90-96` (`resolveChromSizes`)
  - `modules/local/homer/ucsc_bw/main.nf:37`
- **What goes wrong:**
  - If `params.chrom_sizes` does not exist, `resolveChromSizes` silently returns `[]`. `bedGraphToBigWig` then receives an empty argument and fails only after HOMER `makeUCSCfile` has already finished running.
- **Recommended Fix:**
  - Validate with `file(params.chrom_sizes, checkIfExists: true)` at workflow startup whenever `params.run_homer_ucsc_bw` is enabled.

### H4. `docker` profile mounts a relative path
- **Where:** `nextflow.config:107`
- **What goes wrong:**
  - `-v '${params.fastq_dir}:${params.fastq_dir}'` with the example `fastq_dir = "data/fastq"` expands to `-v 'data/fastq:data/fastq'`. Docker rejects relative bind-mount sources (interpreting them as named volumes).
- **Recommended Fix:**
  - Resolve to an absolute path (`file(params.fastq_dir).toAbsolutePath()`), or drop the manual `-v` mount and rely on Nextflow staging (`stageInMode = 'copy'` or `'link'`).

### H5. Picard 2.5.0 is a decade out of date
- **Where:**
  - `modules/local/picard/environment.yml:6`
  - `modules/local/picard/main.nf:8`
- **What goes wrong:**
  - Picard `2.5.0` (2016) requires Java 8 and misses ~10 years of `MarkDuplicates` correctness fixes and performance improvements.
- **Recommended Fix:**
  - Upgrade to a current Picard 3.x release (or replace with `samtools sort` + `samtools markdup`).

### H6. Bowtie2 index glob can match sibling indexes and align to the wrong reference
- **Where:**
  - `lib/utils.nf:78-89` (`resolveBowtie2Index`)
  - `modules/local/bowtie2/main.nf:24`
- **What goes wrong:**
  - `files("${index_param}*.bt2*")` matches any sibling prefix sharing the same stem (e.g., `ce11_ws245_rRNA.*.bt2`). Inside the process, `find -L ./ -name "*.rev.1.bt2*" | head -n 1` arbitrarily picks the first match, which can silently align reads to the wrong index.
- **Recommended Fix:**
  - Glob specifically `${index_param}.{1,2,3,4,rev.1,rev.2}.bt2{,l}` and pass `index_meta.id` as the Bowtie2 `-x` prefix instead of re-discovering it with `find | head -n 1`.

### H7. `README.md` and `docs/Example_Run/stage_dropbox.sh` describe an obsolete pipeline layout
- **Where:**
  - `README.md:44-63, 71-74, 85-104, 200-220, 265-283`
  - `docs/Example_Run/stage_dropbox.sh:9-12, 82-101`
- **What's out of date in `README.md`:**
  - References deleted/renamed processes and toggles: `INDEX_BAM`, `HOMER_UCSC`, `UCSC_BEDGRAPHTOBIGWIG`, `run_index_bam`, `run_homer_ucsc`, `run_ucsc_bigwig`.
  - References old filenames (`_bowtieoutput.sam`, `_PicardDedup.bam`), removed `publish_*` parameters, and deleted `modules.json`.
  - Documents an outdated output tree (`06_index_bam`, `08_bigwig/{deepTools,UCSC}`) instead of the current `conf/modules.config` layout (`06_bam_stats`, `07_homer/ucsc_bw`, `08_deeptools/{bam_index,bw}`).
  - Lists step toggles as defaulting to `true`, whereas `nextflow.config` defaults all of them to `false`.
  - Advertises a "0-Byte Placeholder Guard" that does not exist in code, and documents `input_align_sam` as a parameter when it is hardcoded in `main.nf:63-67`.
  - Omits `MULTIQC_ALL`, `SAMTOOLS_BAM_STATS`, `RCLONE_STAGE_DROPBOX`, `bamcoverage_bin_size`, and `multiqc_config`.
- **What's out of date in `docs/Example_Run/stage_dropbox.sh`:**
  - Still syncs `06_index_bam` and `08_bigwig`. Its `[[ -d ]]` guards silently skip uploading BAMs and BigWigs without warning, and it omits `multiqc_all_report.html`.

---

## 🟡 Medium

### Pipeline Structure & Workflow Logic

1. **Reading published outputs from `outdir` as fallback inputs** (`main.nf:63-95`)
   - Shares the async-publish race condition with C2.
   - Copied files get fresh timestamps on shared HPC filesystems, invalidating `-resume` caches.
   - Any stray file in `outdir` not listed in `samplesheet.csv` causes `buildMeta` to abort the run.
   - **Fix:** Accept explicit `--input_*` override parameters instead of hardcoding `outdir` globs, and set `process.cache = 'lenient'` for NFS/GPFS filesystems.

2. **Final analysis-ready BAM is coupled to deepTools BigWig generation** (`modules/local/deeptools/main.nf:29-31`)
   - The final sorted/indexed BAM is only produced inside `DEEPTOOLS_BAM_BW` and published under `08_deeptools/bam_index`. Disabling `run_deeptools_bam_bw` produces no final BAM at all.
   - The file header comment (`"Indexes a BAM file using samtools index."`) is also stale.
   - **Fix:** Separate BAM conversion/indexing into its own dedicated module.

3. **Processes read global `params.*` directly** (`modules/local/picard/main.nf:21-22`, `bowtie2/main.nf:21`, `trimmomatic/main.nf:22-23`, `samtools/main.nf:18`, `deeptools/main.nf:26`, `rclone/stage_dropbox/main.nf:2`)
   - Violates DSL2 module isolation and duplicates defaults across three locations (`nextflow.config`, `conf/modules.config`, and each module).
   - `PICARD_DEDUP` ignores `task.ext.args` completely for `VALIDATION_STRINGENCY` and `REMOVE_DUPLICATES`.
   - **Fix:** Pass all tool options exclusively via `task.ext.args` / `task.ext.args2` configured in `conf/modules.config` or explicit process inputs.

4. **Process substitution `2> >(tee ... >&2)` can truncate logs** (`modules/local/bowtie2/main.nf:33`, `modules/local/trimmomatic/main.nf:57`)
   - Bash does not wait for process-substitution subshells before exiting, so the task can finish before `tee` flushes to disk, causing MultiQC to parse truncated logs.
   - **Fix:** Redirect synchronously (`2> "${prefix}_bowtie2.log"; cat "${prefix}_bowtie2.log" >&2`).

5. **`LC_COLLATE=C sort` is overridden if `LC_ALL` is set in the container** (`modules/local/homer/ucsc_bw/main.nf:30`)
   - `LC_ALL` takes precedence over `LC_COLLATE`, which can break the lexicographical sort order required by `bedGraphToBigWig`.
   - **Fix:** Use `LC_ALL=C sort -T . -S 2G -k1,1 -k2,2n`.

6. **`bedGraphToBigWig` can fail on intervals extending past chromosome ends** (`modules/local/homer/ucsc_bw/main.nf:34-38`)
   - HOMER fragment extension can emit coordinates beyond chromosome lengths in `chrom.sizes`, causing `bedGraphToBigWig` to error out.
   - **Fix:** Run `bedClip` against `${chrom_sizes}` prior to `bedGraphToBigWig`.

7. **FASTQ pairing fragility on multi-chunk lanes** (`lib/utils.nf:98-105`, `resolvePairedFastq`)
   - Using `*_R{1,2}_*` without `size: 2` can misgroup multi-chunk files (e.g., `_R1_001` and `_R1_002`).
   - **Fix:** Specify `size: 2` in `fromFilePairs` and validate that each tuple contains one R1 and one R2 file.

8. **Incomplete samplesheet & parameter validation** (`lib/utils.nf:8-48`)
   - `control_id` is never validated against `sample_id`s in the sheet and is unused downstream.
   - Rows with an empty `sample_id` are silently skipped (`lib/utils.nf:19-21`).
   - No `nextflow_schema.json` / `nf-schema` plugin is used for parameter type checking and `--help` generation.

### Containers & Conda

9. **Conda `environment.yml` and container image versions drift**
   - `samtools` and `samtools/stats`: `environment.yml` pins `samtools=1.21`, while the container uses `htslib_samtools:1.25`.
   - `HOMER_TAG_DIR`: container is a heavy `bioconductor-deseq2_bioconductor-edger_homer_samtools_pruned` image, while `environment.yml` only lists `homer=4.11` and `samtools=1.21`.
   - `BOWTIE2_ALIGN`: container includes `pigz` and `htslib` absent from `environment.yml`.

10. **Unnecessary `gocryptfs` dependency in `HOMER_UCSC_BW`** (`modules/local/homer/ucsc_bw/environment.yml:9`, `main.nf:8`)
    - Includes `conda-forge::gocryptfs=2.6.1` (an encrypted FUSE filesystem tool) with no purpose in this process. Remove it and rebuild the container.

11. **Missing `conda` profile and `singularity.cacheDir`** (`nextflow.config`)
    - Every module ships an `environment.yml`, yet no `conda` profile exists.
    - No `singularity.cacheDir` is configured, causing containers to be re-downloaded for every experiment run directory.

### CUT&RUN-Specific Bioinformatics Concerns

12. **Bowtie2 alignment parameters** (`nextflow.config:54`)
    - `-X 500` clips di- and tri-nucleosome fragments (H3K27me3 fragments frequently exceed 500 bp).
    - Missing `--no-mixed --no-discordant` (and standard `-I 10 -X 700` used by the Henikoff protocol and `nf-core/cutandrun`).

13. **MAPQ filtering leaves orphaned mates** (`modules/local/samtools/main.nf:21-25`)
    - Filtering with `-q 10` without `-f 2` (proper pairs) retains singleton reads whose mate failed MAPQ filtering, biasing fragment-level quantification.

14. **`bamCoverage` missing fragment extension and exclusions** (`modules/local/deeptools/main.nf:31`)
    - Runs without `--extendReads`, measuring read-end coverage rather than paired-end fragment coverage.
    - No blacklist region filtering or `chrM` exclusion option is provided.

15. **Unconditional duplicate removal** (`nextflow.config:58`)
    - `picard_remove_duplicates = true` removes duplicates across all samples. In CUT&RUN, MNase cleavage creates recurrent fragment endpoints that represent true biological signal; `nf-core/cutandrun` defaults to removing duplicates only on IgG/control samples (or marking without removing on target samples).

16. **Standard CUT&RUN features not yet implemented**
    - No spike-in (*E. coli* / yeast) alignment and normalization, and no fragment-length filtering (e.g., `<120 bp` for transcription factors vs. `>150 bp` for nucleosomes; `docs/process_map.md` notes this is not currently used).

---

## 🟢 Low

### Code Hygiene & Minor Bugs

17. **Misleading `optional: true` on `HOMER_UCSC_BW` bedGraph output** (`modules/local/homer/ucsc_bw/main.nf:16`): If `${prefix}.ucsc.bedGraph.gz` is missing, `gzip -dc` on line 27 fails the task before outputs are evaluated.
18. **Hardcoded / masked software versions:** `HOMER_TAG_DIR` and `HOMER_UCSC_BW` hardcode `val('4.11')` and `val('482')`. Using `|| true` or `|| echo '0.39'` in `eval(...)` masks broken tool invocations with empty or fabricated versions.
19. **Dead code & unused variables:**
    - `ext.args2 = ''` for `HOMER_TAG_DIR` (`conf/modules.config:107`) is never read.
    - `ch_existing_bedgraph` (`main.nf:87`, `workflows/cutandrun_base.nf:36, 185`) is never consumed.
    - The `versions_file` branch in `workflows/cutandrun_base.nf:254, 269` is dead code since all modules emit version tuples.
20. **Version collation bugs:** `tool_versions.unique().sort()` (`workflows/cutandrun_base.nf:264`) mutates the list in place; `software_mqc_versions.yml` is neither formatted as a MultiQC custom-content YAML nor passed into `MULTIQC_ALL`.
21. **MultiQC sample-name collision** (`assets/multiqc_config.yaml:11`): Stripping `_paired` in `extra_fn_clean_exts` makes raw and trimmed FastQC sample names identical, causing columns in the General Stats table to collide.
22. **Unreachable Trimmomatic adapter fallback** (`modules/local/trimmomatic/main.nf:42-48`): Because `adapters` is validated with `checkIfExists: true` before staging, the `find /usr/local/share ...` fallback is unreachable.
23. **Permissive Trimmomatic defaults** (`nextflow.config:49-50`): `MINLEN:10` and `ILLUMINACLIP` `minAdapterLength=1` (`2:25:7:1:true`) are unusually permissive; `MINLEN:20`–`25` is more standard.
24. **Redundant / overly broad Dropbox sync rules** (`bin/stage_results_dropbox.sh:45-46, 50-51`): `02_multiqc` is synced twice (`*.html` then `**/*`), and `**/*` on `07_homer` and `08_deeptools` uploads full tag directories and large BAM files.
25. **Global process-name validation disabled** (`nextflow.config:129`): Setting `nextflow.enable.configProcessNamesValidation = false` by default silences typos in `conf/modules.config` selectors.

### Modern Nextflow (`>=25.10`) Style

26. **Adopt modern Nextflow 25.10+ idioms:**
    - Use a workflow `onComplete:` block instead of `workflow.onComplete = { ... }` (`main.nf:118`).
    - Migrate from `publishDir` in `conf/modules.config` to Nextflow's workflow `publish:` / `output {}` block.
    - Pass configuration values explicitly into `CUTANDRUN_BASE` instead of referencing `params.*` inside the subworkflow.
    - Move `lib/utils.nf` out of `lib/` (which Nextflow reserves for auto-loaded Groovy classes, not `.nf` scripts included via `include { ... }`).

### Repository, Testing & Documentation Housekeeping

27. **Duplicated test script & missing test suite:** `test.nf` contains a diverged copy of `lib/utils.nf` (missing duplicate checks, returning an empty map) and uses deprecated `nextflow.enable.dsl = 2`. There is no `nf-test` suite, no `test` profile, and no CI workflow.
28. **Stub runs are not portable:** `main.nf:77` requires the UMass Bowtie2 index path to exist even during `-stub-run`, breaking the README's stub-run instructions off-cluster.
29. **Minor repo/example issues:**
    - `manifest.homePage` (`nextflow.config:160`) points to the downstream `Cut_And_Run_Analysis` repo instead of this repository.
    - `docs/Example_Run/results/` is committed despite `results/` being in `.gitignore`, and its trace file is empty.
    - `docs/Example_Run/run.sh:8` passes `-N ""` when `email` is unset.
    - Typo `"deault"` in `docs/Example_Run/config/experiment.config:79`.

---

## Recommended Remediation Priority

1. **C1 & C3:** Make missing inputs fail fast (`checkIfExists: true`, startup dependency checks) and remove the hardcoded `includeConfig "${launchDir}/config/experiment.config"`.
2. **C2:** Remove `RCLONE_STAGE_DROPBOX` from the workflow DAG and run Dropbox staging after Nextflow exits.
3. **H1:** Eliminate uncompressed SAM round-trips by piping `bowtie2` to `samtools sort` and keeping BAM throughout.
4. **H2:** Add `time` directives, `task.attempt`-scaled `memory`/`time`, `resourceLimits`, and dynamic LSF queue selection.
5. **H3–H6:** Validate `chrom_sizes` upfront, fix Docker relative bind mount, tighten Bowtie2 index globbing, and upgrade Picard 2.5.0.
6. **H7:** Rewrite `README.md` and update `docs/Example_Run/stage_dropbox.sh` to match the current `conf/modules.config` layout.
