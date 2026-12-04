# CUT&RUN Upstream Base Pipeline (`cutandrun-base`)

[![Nextflow](https://img.shields.io/badge/nextflow%20DSL2-%E2%89%A525.10.4-23aa62.svg)](https://www.nextflow.io/)
[![run with docker](https://img.shields.io/badge/run%20with-docker-0db7ed?labelColor=000000&logo=docker)](https://www.docker.com/)
[![run with singularity](https://img.shields.io/badge/run%20with-singularity-1d355c.svg?labelColor=000000)](https://sylabs.io/docs/)
[![Executor: LSF](https://img.shields.io/badge/executor-LSF%20%7C%20local-blue)](https://www.nextflow.io/docs/latest/executor.html#lsf)

A modular **Nextflow DSL2** pipeline for upstream **CUT&RUN** paired-end sequencing processing—from raw FASTQ quality control and adapter trimming through Bowtie2 alignment to sorted BAM, duplicate removal, MAPQ filtering and indexing, BAM QC statistics, HOMER tag directories, normalized BigWig track generation, and unified MultiQC reporting.

Designed for **UMass Chan HPC (IBM Spectrum LSF)** with containerized execution via **Singularity** and **Docker**, engineered to feed directly into the downstream [Cut_And_Run_Analysis](https://github.com/DanHUMassMed/Cut_And_Run_Analysis) peak-calling and motif discovery pipeline.

---

## Table of Contents

- [Pipeline Overview](#pipeline-overview)
- [Workflow Architecture](#workflow-architecture)
- [Key Features](#key-features)
- [Repository Structure](#repository-structure)
- [Requirements & Execution Profiles](#requirements--execution-profiles)
- [Quick Start](#quick-start)
- [Configuration Reference](#configuration-reference)
  - [Core Paths & Inputs](#core-paths--inputs)
  - [Step Toggles & Intermediate Fallbacks](#step-toggles--intermediate-fallbacks)
  - [Reference & Tool Parameters](#reference--tool-parameters)
  - [Samplesheet Format](#samplesheet-format)
- [Output Directory Structure](#output-directory-structure)
- [Post-Run Dropbox Staging](#post-run-dropbox-staging)
- [Testing & Stub Runs](#testing--stub-runs)
- [Authors & Citation](#authors--citation)

---

## Pipeline Overview

| Step | Process | Tool(s) | Published Directory | Description |
| :--- | :--- | :--- | :--- | :--- |
| **00** | `FASTQC_RAW` & `MULTIQC_RAW` | FastQC (`0.12.1`), MultiQC (`1.35`) | `02_fastqc/original`, `02_multiqc` | Raw paired-end FASTQ quality control and MultiQC report (`multiqc_original_report.html`) |
| **01** | `TRIMMOMATIC` | Trimmomatic PE (`0.39`) | `01_trim` | Paired-end Illumina adapter (`TruSeq3-PE-2.fa`) and sliding-window quality trimming |
| **02** | `FASTQC_TRIMMED` & `MULTIQC_TRIMMED` | FastQC (`0.12.1`), MultiQC (`1.35`) | `02_fastqc/trimmed`, `02_multiqc` | Post-trimming FASTQ quality control and MultiQC report (`multiqc_trimmed_report.html`) |
| **03** | `BOWTIE2_ALIGN` | Bowtie2 (`2.5.4`), Samtools | `03_align` | Paired-end alignment piped directly into `samtools sort` (`*_align.sorted.bam`) |
| **04** | `PICARD_DEDUP` | Picard (`3.5.0`) | `04_dedup` | Duplicate marking/removal (`MarkDuplicates`) on coordinate-sorted BAMs (`*_dedup.bam`, `*_dup.txt`) |
| **05** | `SAMTOOLS_MAPQ_FILTER` | Samtools | `05_mapq_filter` | MAPQ filtering (`samtools view -f 2 -q 10`), optional canonical-chromosome/blacklist/TA-repeat BED filtering, mate-pair repair (`fixmate`), and BAM indexing (`*_mapqfilter.bam`, `*_mapqfilter.bam.bai`) |
| **06** | `DEEPTOOLS_BAM_BW` | deepTools (`3.5.5`) | `08_deeptools/bw` | Normalized BigWig signal track generation via `bamCoverage` (`*.bw`) |
| **06b** | `SAMTOOLS_BAM_STATS` | Samtools | `06_bam_stats` | Alignment, chromosome, and insert-size statistics (`*.flagstat`, `*.idxstats`, `*.stats`) |
| **06c** | `PICARD_COLLECTINSERTSIZEMETRICS` | Picard (`3.5.0`), R (`4.4.3`) | `06_bam_stats/picard_insert_size` | Paired-end insert size distribution metrics and histogram PDF (`*_insert_size_metrics.txt`, `*_insert_size_histogram.pdf`) |
| **07** | `HOMER_TAG_DIR` | HOMER (`4.11`), Samtools | `07_homer/tag_dir` | HOMER tag directory creation (`makeTagDirectory`) directly from MAPQ-filtered BAMs |
| **08** | `HOMER_UCSC_BW` | HOMER (`4.11`), UCSC `bedGraphToBigWig` (`482`) | `07_homer/ucsc_bw` | Normalized UCSC `.ucsc.bedGraph.gz` and coordinate-sorted `.bw` BigWig track generation |
| **08b** | `BEDTOOLS_FRAGMENTS_BEDGRAPH` | BEDTools (`2.31.1`), Samtools (`1.25`) | `09_bedtools_fragments` | Paired-end fragment BED (`*.fragments.bed`) and raw 4-column `genomecov -bg` bedGraph (`*.fragments.bedgraph`) for SEACR peak calling |
| **09** | `MULTIQC_ALL` | MultiQC (`1.35`) | `02_multiqc` | Unified QC report combining FastQC, Trimmomatic, Bowtie2, Picard, and Samtools (`multiqc_all_report.html`) |

---

## Workflow Architecture

```mermaid
flowchart TD
    FQ["Raw Paired-End FASTQs<br/>(*_R{1,2}_*.f*q.gz)"] --> S00["Step 00: FASTQC_RAW & MULTIQC_RAW<br/>(02_fastqc/original & 02_multiqc)"]
    FQ --> S01["Step 01: TRIMMOMATIC<br/>(01_trim/*_paired.fq.gz & *_trimmomatic.log)"]
    S01 --> S02["Step 02: FASTQC_TRIMMED & MULTIQC_TRIMMED<br/>(02_fastqc/trimmed & 02_multiqc)"]
    S01 --> S03["Step 03: BOWTIE2_ALIGN<br/>(03_align/*_align.sorted.bam & *_bowtie2.log)"]
    BT2[("Bowtie2 Index")] --> S03
    S03 --> S04["Step 04: PICARD_DEDUP<br/>(04_dedup/*_dedup.bam & *_dup.txt)"]
    S04 --> S05["Step 05: SAMTOOLS_MAPQ_FILTER<br/>(05_mapq_filter/*_mapqfilter.bam & .bai)"]
    S05 --> S06["Step 06: DEEPTOOLS_BAM_BW<br/>(08_deeptools/bw/*.bw)"]
    S05 --> S06b["Step 06b: SAMTOOLS_BAM_STATS<br/>(06_bam_stats/*.flagstat, .idxstats, .stats)"]
    S05 --> S06c["Step 06c: PICARD_COLLECTINSERTSIZEMETRICS<br/>(06_bam_stats/picard_insert_size/*_insert_size_metrics.txt & .pdf)"]
    S05 --> S07["Step 07: HOMER_TAG_DIR<br/>(07_homer/tag_dir/&lt;sample&gt;/)"]
    S07 --> S08["Step 08: HOMER_UCSC_BW<br/>(07_homer/ucsc_bw/*.bw & *.ucsc.bedGraph.gz)"]
    S05 --> S08b["Step 08b: BEDTOOLS_FRAGMENTS_BEDGRAPH<br/>(09_bedtools_fragments/*.fragments.bed & .bedgraph)"]
    CS[("chrom.sizes")] --> S08
    CS --> S08b
    S00 & S01 & S02 & S03 & S04 & S06b & S06c --> S09["Step 09: MULTIQC_ALL<br/>(02_multiqc/multiqc_all_report.html)"]
```

---

## Key Features

- **BAM-Only Alignment Chain:** Bowtie2 pipes directly into `samtools sort`, Picard deduplicates sorted BAMs directly, and `SAMTOOLS_MAPQ_FILTER` produces indexed BAMs consumed by deepTools, `samtools` stats, and HOMER—eliminating uncompressed SAM intermediates.
- **Per-Step Toggles with Fail-Fast Fallbacks:** Every processing stage (`run_raw_fastqc` through `run_multiqc_all`) defaults to `false` in `nextflow.config` and is enabled per experiment via `-c config/experiment.config`. When an upstream step is disabled, downstream steps automatically resolve pre-existing outputs from `${params.outdir}` with `checkIfExists: true` and fail fast if required inputs are missing.
- **Hard-Linked Publishing by Default:** `publish_dir_mode = 'link'` avoids duplicating large files across `work/` and `results/` on shared HPC filesystems (overrideable with `--publish_dir_mode copy` across filesystems).
- **UMass LSF Resource Scaling:** Configured for per-core LSF memory accounting (`perJobMemLimit = false`, `perTaskReserve = false`), attempt-scaled `memory` and `time` (`4.h * task.attempt`, `maxRetries = 2`), automatic routing from `short` (≤8h) to `long` (>8h), and upper `resourceLimits`.
- **Built-in Provenance & Telemetry:** Generates Nextflow execution timeline, report, trace, DAG, and collated tool versions (`software_mqc_versions.yml`) in `results/<experiment>/pipeline_info/`.

---

## Repository Structure

```text
Cut_And_Run_Nextflow/
├── main.nf                         # Pipeline entrypoint, validation & channel resolution
├── nextflow.config                 # Global default parameters, profiles, and reporting config
├── lib/
│   └── utils.nf                    # Samplesheet parsing, reference & input channel resolvers
├── workflows/
│   └── cutandrun_base.nf           # Primary DSL2 workflow wiring Steps 00–09
├── conf/
│   ├── base.config                 # UMass LSF executor defaults, retry scaling & process labels
│   └── modules.config              # Per-module ext.args and publishDir rules
├── assets/
│   ├── adapters/
│   │   └── TruSeq3-PE-2.fa         # Bundled Illumina TruSeq3 paired-end adapter sequences
│   └── multiqc_config.yaml         # MultiQC unified report configuration
├── modules/
│   └── local/
│       ├── fastqc/                 # Step 00 & 02: FastQC
│       ├── multiqc/                # Step 00, 02 & 09: MultiQC
│       ├── trimmomatic/            # Step 01: Trimmomatic PE adapter trimming
│       ├── bowtie2/                # Step 03: Bowtie2 alignment piped to samtools sort
│       ├── picard/                 # Step 04: Picard 3.5.0 MarkDuplicates
│       │   └── collectinsertsizemetrics/ # Step 06c: Picard 3.5.0 CollectInsertSizeMetrics + R histogram
│       ├── samtools/               # Step 05: MAPQ filtering & BAM indexing
│       │   └── stats/              # Step 06b: samtools flagstat, idxstats & stats
│       ├── deeptools/              # Step 06: deepTools bamCoverage BigWig generation
│       ├── homer/
│       │   ├── tag_dir/            # Step 07: HOMER makeTagDirectory
│       │   └── ucsc_bw/            # Step 08: HOMER makeUCSCfile & UCSC bedGraphToBigWig
│       └── bedtools/
│           └── fragments_bedgraph/ # Step 08b: BEDTools PE fragment BED & SEACR raw bedGraph
└── docs/
    └── Example_Run/                # Template experiment directory (run.sh, stage_dropbox.sh, config/)
```

---

## Requirements & Execution Profiles

- **Nextflow:** `>= 25.10.4`
- **Java:** `>= 17`
- **Compute Environment:** Default configuration targets an **IBM Spectrum LSF** cluster (`executor = 'lsf'`) with **Singularity** enabled by default. Use `-profile` to match your environment:

| Profile | Container Engine | Executor | Description |
| :--- | :--- | :--- | :--- |
| *(default)* | Singularity (`autoMounts = true`) | `lsf` | Default HPC execution using Singularity containers on LSF (`short` ≤8h / `long` >8h) |
| `singularity` | Singularity | `lsf` | Explicit Singularity container profile |
| `docker` | Docker | `lsf` / `local` | Runs processes in Docker containers with `-u $(id -u):$(id -g)` |
| `local` | Host PATH | `local` | Disables Singularity/Docker and runs processes locally on the host machine |
| `debug` | Inherited | Inherited | Enables hash dumping, prints `$HOSTNAME`, disables cleanup, and validates process names |

> [!TIP]
> Profiles can be combined with commas, e.g. `-profile local,docker` when running on a workstation without LSF.

---

## Quick Start

### 1. Create an Experiment Run Directory

Copy the template in [`docs/Example_Run`](docs/Example_Run) to set up a clean working directory for your experiment:

```bash
mkdir -p Experiment_Cut_Run_103026/Pipeline_Run
cp -r Cut_And_Run_Nextflow/docs/Example_Run/* Experiment_Cut_Run_103026/Pipeline_Run/
cd Experiment_Cut_Run_103026/Pipeline_Run
```

Your experiment directory will look like:

```text
Pipeline_Run/
├── config/
│   ├── experiment.config   # Experiment paths, step toggles, and tool parameters
│   └── samplesheet.csv     # Required sample metadata mapping
├── data/
│   └── fastq/              # Place or symlink raw *_R1_*.fastq.gz and *_R2_*.fastq.gz here
├── run.sh                  # Wrapper script invoking Nextflow with -c config/experiment.config
└── stage_dropbox.sh        # Post-run script to sync results to Dropbox via rclone
```

### 2. Configure `config/experiment.config`

Edit `config/experiment.config` to set your experiment name, FASTQ directory, output path, and active `run_*` step toggles:

```groovy
params {
    email      = "your.name@umassmed.edu"
    experiment = "cut_run103026"
    fastq_dir  = "data/fastq"
    outdir     = "${launchDir}/results/${params.experiment}"
}
```

### 3. Run the Pipeline

Use `run.sh` (or call `nextflow` directly with `-c config/experiment.config`):

```bash
# Run on HPC with default Singularity + LSF settings (uses -resume by default)
./run.sh

# Force a clean run without -resume
./run.sh --fresh

# Or invoke Nextflow directly
nextflow -c config/experiment.config run /path/to/Cut_And_Run_Nextflow -resume
```

---

## Configuration Reference

### Core Paths & Inputs

| Parameter | Default | Description |
| :--- | :--- | :--- |
| `params.experiment` | `null` *(required)* | Unique experiment identifier (e.g., `"cut_run103026"`) |
| `params.fastq_dir` | `null` *(required)* | Directory containing raw paired-end FASTQ files |
| `params.outdir` | `null` *(required)* | Output directory for published results (e.g., `"${launchDir}/results/${params.experiment}"`) |
| `params.samplesheet` | `"${launchDir}/config/samplesheet.csv"` *(required)* | Required CSV mapping `sample_id` to sample metadata |
| `params.email` | `null` | Notification email passed to `-N` by `run.sh` |
| `params.rclone_remote` | `null` | Remote Dropbox path read by post-run `stage_dropbox.sh` |
| `params.publish_dir_mode` | `'link'` | Nextflow `publishDir` mode (`'link'`, `'copy'`, `'symlink'`) |
| `params.multiqc_config` | `"${projectDir}/assets/multiqc_config.yaml"` | MultiQC configuration file used by `MULTIQC_ALL` |

### Step Toggles & Intermediate Fallbacks

All step toggles default to `false` in `nextflow.config` (and are enabled in [`docs/Example_Run/config/experiment.config`](docs/Example_Run/config/experiment.config)). When an upstream step is disabled and a downstream step requires its outputs, the pipeline resolves existing files from the fallback glob below and fails immediately if none are found:

| Step Toggle | Default | Upstream Producer | Fallback Glob (when producer is `false`) |
| :--- | :--- | :--- | :--- |
| `run_raw_fastqc` | `false` | — | `params.input_fastq` or `"${params.fastq_dir}/*_R{1,2}_*.f*q.gz"` |
| `run_trimmomatic` | `false` | — | `params.input_fastq` or `"${params.fastq_dir}/*_R{1,2}_*.f*q.gz"` |
| `run_trimmed_fastqc` | `false` | `run_trimmomatic` | `params.input_trimmed_fastq` or `"${params.outdir}/01_trim/*_R{1,2}*_paired.fq.gz"` |
| `run_bowtie2_align` | `false` | `run_trimmomatic` | `params.input_trimmed_fastq` or `"${params.outdir}/01_trim/*_R{1,2}*_paired.fq.gz"` |
| `run_picard_dedup` | `false` | `run_bowtie2_align` | `"${params.outdir}/03_align/*_align.sorted.bam"` |
| `run_mapq_filter` | `false` | `run_picard_dedup` | `"${params.outdir}/04_dedup/*_dedup.bam"` |
| `run_deeptools_bam_bw` | `false` | `run_mapq_filter` | `"${params.outdir}/05_mapq_filter/*_mapqfilter.bam"` (+ `.bai`) |
| `run_bam_stats` | `false` | `run_mapq_filter` | `"${params.outdir}/05_mapq_filter/*_mapqfilter.bam"` (+ `.bai`) |
| `run_picard_insert_size` | `false` | `run_mapq_filter` | `"${params.outdir}/05_mapq_filter/*_mapqfilter.bam"` (+ `.bai`) |
| `run_homer_tag_dir` | `false` | `run_mapq_filter` | `"${params.outdir}/05_mapq_filter/*_mapqfilter.bam"` (+ `.bai`) |
| `run_homer_ucsc_bw` | `false` | `run_homer_tag_dir` | *(None — requires `run_homer_tag_dir = true`)* |
| `run_bedtools_fragments` | `false` | `run_mapq_filter` | `"${params.outdir}/05_mapq_filter/*_mapqfilter.bam"` (+ `.bai`) |
| `run_multiqc_all` | `false` | Live QC steps | Existing QC files under `01_trim/`, `02_fastqc/`, `03_align/`, `04_dedup/`, `06_bam_stats/` |

### Reference & Tool Parameters

| Parameter | Default | Description |
| :--- | :--- | :--- |
| `trimmomatic_adapters` | `"${projectDir}/assets/adapters/TruSeq3-PE-2.fa"` | FASTA file of Illumina adapters for Trimmomatic `ILLUMINACLIP` |
| `trimmomatic_illuminaclip` | `"2:25:7:1:true"` | Trimmomatic `ILLUMINACLIP` seed mismatches, palindrome/simple clip thresholds |
| `trimmomatic_args` | `"SLIDINGWINDOW:4:10 TRAILING:3 MINLEN:10"` | Additional Trimmomatic quality trimming steps |
| `bowtie2_index` | `"/share/data/umw_biocore/genome_data/c_elegans/ce11_ws245/ce11_ws245"` | Path prefix or single-index directory for Bowtie2 reference index |
| `bowtie2_args` | `"--very-sensitive -N 0 -X 500"` | Bowtie2 alignment flags |
| `picard_validation_stringency` | `"LENIENT"` | Picard `MarkDuplicates` `--VALIDATION_STRINGENCY` setting |
| `picard_remove_duplicates` | `true` | Picard `MarkDuplicates` `--REMOVE_DUPLICATES` boolean flag |
| `picard_insert_size_min_pct` | `0.5` | Picard `CollectInsertSizeMetrics` `--MINIMUM_PCT` threshold |
| `mapq_threshold` | `10` | Minimum MAPQ score retained by `samtools view -f 2 -q` |
| `canonical_chrom_bed` | `null` | Optional BED/BED.GZ file of canonical chromosomes to retain (`samtools view -L`) before mate-pair repair; bundled genomes available in `${projectDir}/assets/blacklist/` |
| `blacklist_bed` | `null` | Optional BED/BED.GZ file of genomic blacklist regions to exclude (`samtools view -L ... -U -`) before mate-pair repair; bundled genomes available in `${projectDir}/assets/blacklist/` |
| `ta_repeats_bed` | `null` | Optional BED/BED.GZ file of TA-repeat regions to exclude (`samtools view -L ... -U -`) before mate-pair repair; bundled genomes available in `${projectDir}/assets/blacklist/` |
| `bamcoverage_norm` | `"RPKM"` | Normalization method passed to `bamCoverage --normalizeUsing` |
| `bamcoverage_bin_size` | `10` | Bin size in bp passed to `bamCoverage --binSize` |
| `chrom_sizes` | `"/share/data/umw_biocore/genome_data/c_elegans/ce11_ws245/ce11_ws245.chrom.sizes"` | Tab-delimited chromosome sizes file for `bedGraphToBigWig` and `bedtools genomecov` |
| `fragment_max_length` | `1000` | Maximum paired-end fragment length (bp) retained by `BEDTOOLS_FRAGMENTS_BEDGRAPH` |

### Samplesheet Format

`config/samplesheet.csv` is **required** and validated at pipeline startup. Every input sample must have a unique `sample_id` row matching its FASTQ filename prefix; missing/empty samplesheets, duplicate `sample_id` entries, or unlisted samples terminate the run with a validation error.

```csv
sample_id,sample_name,condition,target,replicate,control_id
L9254-0001-0001_S141_L004,EV_INT_H3K4me3,EV_INT_H3K4me3,H3K4me3,1,L9254-0001-0003_S143_L004
L9254-0001-0002_S142_L004,EV_INT_H3K27me3,EV_INT_H3K27me3,H3K27me3,1,L9254-0001-0003_S143_L004
L9254-0001-0003_S143_L004,EV_INT_IgG,EV_INT_IgG,IgG,1,
```

---

## Output Directory Structure

All outputs are written under `${params.outdir}` (typically `results/<experiment>/`):

```text
results/<experiment>/
├── 01_trim/
│   ├── <sample>_R{1,2}_001_paired.fq.gz        # Trimmed paired-end FASTQ reads
│   └── <sample>_trimmomatic.log                # Trimmomatic trimming summary log
├── 02_fastqc/
│   ├── original/                               # FastQC HTML & ZIP reports on raw reads
│   └── trimmed/                                # FastQC HTML & ZIP reports on trimmed reads
├── 02_multiqc/
│   ├── multiqc_original_report.html            # Aggregated MultiQC report (raw reads)
│   ├── multiqc_trimmed_report.html             # Aggregated MultiQC report (trimmed reads)
│   └── multiqc_all_report.html                 # Unified MultiQC report across all QC steps
├── 03_align/
│   ├── <sample>_align.sorted.bam               # Coordinate-sorted Bowtie2 alignment BAM
│   └── <sample>_bowtie2.log                    # Bowtie2 alignment summary log
├── 04_dedup/
│   ├── <sample>_dup.txt                        # Picard MarkDuplicates metrics
│   └── <sample>_dedup.bam                      # Coordinate-sorted deduplicated BAM
├── 05_mapq_filter/
│   ├── <sample>_mapqfilter.bam                 # Final sorted, deduplicated, MAPQ-filtered BAM
│   └── <sample>_mapqfilter.bam.bai             # BAM index
├── 06_bam_stats/
│   ├── <sample>.flagstat                       # samtools flagstat output
│   ├── <sample>.idxstats                       # samtools idxstats output
│   ├── <sample>.stats                          # samtools stats output
│   └── picard_insert_size/
│       ├── <sample>_insert_size_metrics.txt    # Picard CollectInsertSizeMetrics table
│       ├── <sample>_insert_size_histogram.pdf  # Picard insert size histogram PDF
│       └── <sample>_insert_size.log            # Picard CollectInsertSizeMetrics log
├── 07_homer/
│   ├── tag_dir/
│   │   └── <sample>/                           # HOMER tag directory
│   └── ucsc_bw/
│       ├── <sample>.ucsc.bedGraph.gz           # HOMER UCSC normalized bedGraph track
│       └── <sample>.bw                         # UCSC bedGraphToBigWig track
├── 08_deeptools/
│   └── bw/
│       └── <sample>.bw                         # deepTools bamCoverage normalized BigWig track
├── 09_bedtools_fragments/
│   ├── <sample>.fragments.bed                  # Filtered, sorted paired-end fragment BED
│   └── <sample>.fragments.bedgraph             # Raw 4-column fragment coverage bedGraph (SEACR-ready)
└── pipeline_info/
    ├── execution_report_<timestamp>.html       # Nextflow execution resource & status report
    ├── execution_timeline_<timestamp>.html     # Nextflow process execution timeline
    ├── execution_trace_<timestamp>.txt         # Tab-separated task trace log
    ├── pipeline_dag_<timestamp>.html           # Interactive workflow DAG visualization
    └── software_mqc_versions.yml               # Collated tool versions across all steps
```

---

## Post-Run Dropbox Staging

Dropbox staging is intentionally executed **after** Nextflow exits (not inside the workflow DAG) so all asynchronous `publishDir` operations and `pipeline_info/` reports are complete before syncing.

From your experiment directory:

```bash
# Preview what will be copied
./stage_dropbox.sh --dry-run

# Sync QC logs, MultiQC reports, indexed BAMs, BAM stats, HOMER outputs, BigWigs, and pipeline_info
./stage_dropbox.sh
```

`stage_dropbox.sh` reads `experiment`, `outdir`, and `rclone_remote` from `config/experiment.config` and skips large intermediate FASTQs and pre-filter BAMs.

---

## Testing & Stub Runs

Every module includes a `stub:` block to verify channel wiring, sample parsing, step toggles, and output publishing without executing heavy bioinformatics tools:

```bash
nextflow -c config/experiment.config run /path/to/Cut_And_Run_Nextflow -profile local -stub-run
```

To inspect resolved configuration values prior to submitting jobs:

```bash
nextflow -c config/experiment.config config /path/to/Cut_And_Run_Nextflow
```

---

## Authors & Citation

- **Author & Maintainer:** Dan Higgins (`@DanHUMassMed`) — UMass Chan Medical School (`daniel.higgins@umassmed.edu`)
- **Downstream Analysis Pipeline:** [DanHUMassMed/Cut_And_Run_Analysis](https://github.com/DanHUMassMed/Cut_And_Run_Analysis)
