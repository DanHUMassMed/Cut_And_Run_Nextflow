/*
 * Converts paired-end MAPQ-filtered BAM to filtered, sorted fragment BED and
 * raw (unnormalized) 4-column bedGraph for SEACR peak calling and fragment analysis.
 *
 * References:
 * - https://bedtools.readthedocs.io/en/latest/content/tools/bamtobed.html
 * - https://bedtools.readthedocs.io/en/latest/content/tools/genomecov.html
 */
process BEDTOOLS_FRAGMENTS_BEDGRAPH {
    tag "${meta.id}"
    label 'process_low'

    conda "${moduleDir}/environment.yml"
    container "${workflow.containerEngine in ['singularity', 'apptainer'] && !task.ext.singularity_pull_docker_container
        ? 'oras://community.wave.seqera.io/library/bedtools_samtools:4e29a2a2cf906dc7'
        : 'community.wave.seqera.io/library/bedtools_samtools:9e73a3cde6eb5bf7'}"

    input:
    tuple val(meta), path(bam)
    path chrom_sizes

    output:
    tuple val(meta), path("${prefix}.fragments.bed")      , emit: fragments_bed
    tuple val(meta), path("${prefix}.fragments.bedgraph") , emit: bedgraph
    tuple val("${task.process}"), val('bedtools'), eval("(bedtools --version 2>&1 || true) | sed '1!d;s/^bedtools v//'"), emit: versions_bedtools, topic: versions
    tuple val("${task.process}"), val('samtools'), eval("(samtools --version 2>&1 || true) | sed '1!d;s/^.*samtools //'"), emit: versions_samtools, topic: versions

    script:
    def args         = task.ext.args ?: ''
    def max_frag_len = task.ext.max_fragment_length ?: 1000
    prefix           = task.ext.prefix ?: "${meta.id}"
    """
    samtools sort -n -@ ${task.cpus} -u "${bam}" \\
        | bedtools bamtobed -bedpe -i stdin \\
        | awk -v max_len="${max_frag_len}" 'BEGIN { OFS = "\\t" } \$1 != "." && \$1 == \$4 && (\$6 - \$2) > 0 && (\$6 - \$2) < max_len { print \$1, \$2, \$6 }' \\
        | LC_COLLATE=C sort -T . -k1,1 -k2,2n -k3,3n \\
        > "${prefix}.fragments.bed"

    bedtools genomecov \\
        -bg \\
        ${args} \\
        -i "${prefix}.fragments.bed" \\
        -g "${chrom_sizes}" \\
        > "${prefix}.fragments.bedgraph"
    """

    stub:
    prefix = task.ext.prefix ?: "${meta.id}"
    """
    touch "${prefix}.fragments.bed"
    touch "${prefix}.fragments.bedgraph"
    """
}
