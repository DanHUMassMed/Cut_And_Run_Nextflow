/*
 * Computes paired-end insert size distribution metrics and histogram PDF
 * using Picard CollectInsertSizeMetrics.
 *
 * Reference:
 * https://gatk.broadinstitute.org/hc/en-us/articles/360037055772-CollectInsertSizeMetrics-Picard
 */
process PICARD_COLLECTINSERTSIZEMETRICS {
    tag "${meta.id}"
    label 'process_low'

    conda "${moduleDir}/environment.yml"
    container "${workflow.containerEngine in ['singularity', 'apptainer'] && !task.ext.singularity_pull_docker_container
        ? 'oras://community.wave.seqera.io/library/picard_r-base:31331480fa350a5f'
        : 'community.wave.seqera.io/library/picard_r-base:845de8da2749b1b2'}"

    input:
    tuple val(meta), path(bam)

    output:
    tuple val(meta), path("${prefix}_insert_size_metrics.txt")  , emit: metrics
    tuple val(meta), path("${prefix}_insert_size_histogram.pdf"), emit: histogram, optional: true
    tuple val(meta), path("${prefix}_insert_size.log")          , emit: log
    tuple val("${task.process}"), val('picard'), eval("(picard CollectInsertSizeMetrics --version 2>&1 || true) | sed -n 's/.*Version://p' | head -n 1"), emit: versions_picard, topic: versions

    script:
    prefix        = task.ext.prefix ?: "${meta.id}"
    def args      = task.ext.args ?: ''
    def avail_mem = task.memory ? (task.memory.mega * 0.8).intValue() : 4096
    """
    mkdir -p tmp_picard

    if ! picard -Xmx${avail_mem}M CollectInsertSizeMetrics \\
        --INPUT "${bam}" \\
        --OUTPUT "${prefix}_insert_size_metrics.txt" \\
        --Histogram_FILE "${prefix}_insert_size_histogram.pdf" \\
        --TMP_DIR tmp_picard \\
        ${args} \\
        2> "${prefix}_insert_size.log"; then
        cat "${prefix}_insert_size.log" >&2
        rm -rf tmp_picard
        exit 1
    fi

    cat "${prefix}_insert_size.log" >&2
    rm -rf tmp_picard
    """

    stub:
    prefix = task.ext.prefix ?: "${meta.id}"
    """
    touch "${prefix}_insert_size_metrics.txt"
    touch "${prefix}_insert_size_histogram.pdf"
    touch "${prefix}_insert_size.log"
    """
}
