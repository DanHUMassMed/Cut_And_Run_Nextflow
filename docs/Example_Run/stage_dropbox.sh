#!/usr/bin/env bash
# ==============================================================================
# Stage Downstream CUT&RUN Results to Dropbox via rclone (Post-Run)
# ==============================================================================
# Run this script AFTER Nextflow exits so all asynchronous publishDir copies
# and pipeline_info/ execution reports are completely written to disk.
#
# Reads `experiment`, `outdir` (optional), and `rclone_remote` from
# config/experiment.config and copies QC logs, reports, and downstream outputs:
#   - 01_trim/                (*_trimmomatic.log)
#   - 02_multiqc/             (multiqc_*.html summary reports)
#   - 03_align/               (*_bowtie2.log)
#   - 04_dedup/               (*_dup.txt Picard duplication metrics)
#   - 05_mapq_filter/         (*_mapqfilter.bam & *.bai — sorted, deduped, MAPQ-filtered)
#   - 06_bam_stats/           (*.flagstat, *.idxstats, *.stats, & picard_insert_size/*_insert_size_{metrics.txt,histogram.pdf,log})
#   - 07_homer/               (tag_dir/<sample>/ & ucsc_bw/*.bw, *.ucsc.bedGraph.gz)
#   - 08_deeptools/bw/        (*.bw deepTools normalized BigWig tracks)
#   - 09_bedtools_fragments/  (*.fragments.bed & *.fragments.bedgraph for SEACR / fragment analysis)
#   - pipeline_info/          (Nextflow report, timeline, trace, DAG, version/provenance, params & samplesheet snapshots)
#
# Skipped (large intermediate or redundant files):
#   - 01_trim/*.fq.gz         (trimmed FASTQs)
#   - 02_fastqc/              (individual FastQC files; superseded by MultiQC)
#   - 03_align/*.bam          (raw Bowtie2 sorted BAMs)
#   - 04_dedup/*.bam          (pre-MAPQ-filter BAMs)
#
# Usage:
#   ./stage_dropbox.sh [extra rclone flags, e.g. --dry-run]
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${SCRIPT_DIR}"

if ! command -v rclone >/dev/null 2>&1; then
    echo "Error: rclone not found in PATH." >&2
    exit 1
fi

CONFIG_FILE="config/experiment.config"
if [[ ! -f "${CONFIG_FILE}" ]]; then
    echo "Error: Configuration file not found at ${CONFIG_FILE}" >&2
    exit 1
fi

EXPERIMENT="$(sed -nE "s/^[[:space:]]*experiment[[:space:]]*=[[:space:]]*[\"']([^\"']+)[\"'].*/\1/p" "${CONFIG_FILE}" | head -n 1)"
RAW_OUTDIR="$(sed -nE "s/^[[:space:]]*outdir[[:space:]]*=[[:space:]]*[\"']([^\"']+)[\"'].*/\1/p" "${CONFIG_FILE}" | head -n 1)"
RAW_REMOTE="$(sed -nE "s/^[[:space:]]*rclone_remote[[:space:]]*=[[:space:]]*[\"']([^\"']+)[\"'].*/\1/p" "${CONFIG_FILE}" | head -n 1)"

if [[ -z "${EXPERIMENT}" ]]; then
    echo "Error: Could not parse 'experiment' from ${CONFIG_FILE}" >&2
    exit 1
fi

# Resolve ${launchDir} and ${params.experiment} placeholders if present
if [[ -n "${RAW_OUTDIR}" ]]; then
    RESULTS_DIR="${RAW_OUTDIR//\$\{launchDir\}/${SCRIPT_DIR}}"
    RESULTS_DIR="${RESULTS_DIR//\$\{params.experiment\}/${EXPERIMENT}}"
else
    RESULTS_DIR="${SCRIPT_DIR}/results/${EXPERIMENT}"
fi

if [[ -n "${RAW_REMOTE}" ]]; then
    REMOTE_DIR="${RAW_REMOTE//\$\{params.experiment\}/${EXPERIMENT}}"
else
    REMOTE_DIR="remote:Walker_lab_shared/Bioinformatics_parent/${EXPERIMENT}"
fi

if [[ ! -d "${RESULTS_DIR}" ]]; then
    echo "Error: Results directory not found at ${RESULTS_DIR}" >&2
    exit 1
fi

RCLONE_FLAGS=(-P --transfers 4 --checkers 8)
if [[ $# -gt 0 ]]; then
    RCLONE_FLAGS+=("$@")
fi

sync_dir() {
    local subdir="$1"
    local label="$2"
    shift 2

    if [[ -d "${RESULTS_DIR}/${subdir}" ]]; then
        echo "-> Copying ${subdir} (${label})..."
        if [[ $# -gt 0 ]]; then
            rclone copy "${RCLONE_FLAGS[@]}" \
                "${RESULTS_DIR}/${subdir}" "${REMOTE_DIR}/${subdir}/" \
                "$@"
        else
            rclone copy "${RCLONE_FLAGS[@]}" \
                "${RESULTS_DIR}/${subdir}" "${REMOTE_DIR}/${subdir}/"
        fi
    else
        echo "-> Skipping ${subdir} (directory not found)"
    fi
}

echo "========================================================================"
echo " Staging CUT&RUN Results to Dropbox"
echo "------------------------------------------------------------------------"
echo " Experiment  : ${EXPERIMENT}"
echo " Local Path  : ${RESULTS_DIR}"
echo " Remote Path : ${REMOTE_DIR}"
echo "========================================================================"

# 1. Trimmomatic & Bowtie2 QC logs (skip large FASTQ/SAM files)
sync_dir "01_trim"  "Trimmomatic logs" --include "*_trimmomatic.log"
sync_dir "03_align" "Bowtie2 logs"     --include "*_bowtie2.log"

# 2. MultiQC summary HTML reports (raw, trimmed, and unified multiqc_all)
sync_dir "02_multiqc" "MultiQC HTML reports" --include "/*.html"

# 3. Picard duplication metrics (*_dup.txt for library complexity / QC)
sync_dir "04_dedup" "Picard duplication metrics" --include "*_dup.txt"

# 4. Samtools BAM alignment, chromosome, & insert-size stats + Picard CollectInsertSizeMetrics
sync_dir "06_bam_stats" "samtools flagstat/idxstats/stats" \
    --include "*.flagstat" \
    --include "*.idxstats" \
    --include "*.stats"
sync_dir "06_bam_stats/picard_insert_size" "Picard CollectInsertSizeMetrics" \
    --include "*_insert_size_metrics.txt" \
    --include "*_insert_size_histogram.pdf" \
    --include "*_insert_size.log"

# 5. HOMER tag directories & UCSC bedGraph/BigWig tracks
sync_dir "07_homer" "HOMER tag_dir/ and ucsc_bw/"

# 6. Coordinate-sorted, deduplicated, MAPQ-filtered BAMs, BAIs, & deepTools BigWigs
sync_dir "05_mapq_filter" "indexed MAPQ-filtered BAMs" \
    --include "*.bam" \
    --include "*.bam.bai"
sync_dir "08_deeptools/bw" "deepTools BigWigs" \
    --include "*.bw"

# 6b. BEDTools paired-end fragment BEDs & SEACR-ready raw bedGraphs
sync_dir "09_bedtools_fragments" "BEDTools fragment BEDs & SEACR bedGraphs" \
    --include "*.fragments.bed" \
    --include "*.fragments.bedgraph"

# 7. Pipeline execution telemetry, version provenance, params/samplesheet snapshots, & software versions
sync_dir "pipeline_info" "Nextflow reports, version provenance & software versions"

echo "========================================================================"
echo " Dropbox staging complete: ${REMOTE_DIR}"
echo "========================================================================"
