process SAMTOOLS_MAPQ_FILTER {
    tag "${meta.id}"
    label 'process_low'

    conda "${moduleDir}/environment.yml"
    container "${workflow.containerEngine in ['singularity', 'apptainer'] && !task.ext.singularity_pull_docker_container
        ? 'https://community-cr-prod.seqera.io/docker/registry/v2/blobs/sha256/87/87660348a4d032cc08d6ac8101ff9d4d27164300d39c9472043bb5001f9ba801/data'
        : 'community.wave.seqera.io/library/htslib_samtools:1.25--704fb80d75745bd4'}"

    input:
    tuple val(meta), path(bam)
    path canonical_bed, stageAs: 'canonical_bed/*'
    path blacklist_bed, stageAs: 'blacklist_bed/*'
    path ta_repeats_bed, stageAs: 'ta_repeats_bed/*'

    output:
    tuple val(meta), path("${prefix}_mapqfilter.bam")                                         , emit: bam
    tuple val(meta), path("${prefix}_mapqfilter.bam.bai")                                     , emit: bai
    tuple val(meta), path("${prefix}_mapqfilter.bam"), path("${prefix}_mapqfilter.bam.bai")   , emit: bam_bai
    tuple val("${task.process}"), val('samtools'), eval("(samtools --version 2>&1 || true) | sed '1!d;s/^.*samtools //'"), emit: versions_samtools, topic: versions

    script:
    def args = task.ext.args ?: ''
    prefix = task.ext.prefix ?: "${meta.id}"
    def canonical_opt   = canonical_bed  ? " -L \"${canonical_bed}\"" : ''
    def blacklist_pipe  = blacklist_bed  ? " \\\n        | samtools view -@ ${task.cpus} -u -L \"${blacklist_bed}\" -U - -o /dev/null -" : ''
    def ta_repeats_pipe = ta_repeats_bed ? " \\\n        | samtools view -@ ${task.cpus} -u -L \"${ta_repeats_bed}\" -U - -o /dev/null -" : ''
    """
    samtools view -@ ${task.cpus} -u ${args}${canonical_opt} "${bam}"${blacklist_pipe}${ta_repeats_pipe} \\
        | samtools sort -n -@ ${task.cpus} -u - \\
        | samtools fixmate -@ ${task.cpus} -u - - \\
        | samtools view -@ ${task.cpus} -u -f 2 - \\
        | samtools sort -@ ${task.cpus} -o "${prefix}_mapqfilter.bam" -

    samtools index -@ ${task.cpus} "${prefix}_mapqfilter.bam"
    """

    stub:
    prefix = task.ext.prefix ?: "${meta.id}"
    """
    touch "${prefix}_mapqfilter.bam"
    touch "${prefix}_mapqfilter.bam.bai"
    """
}

