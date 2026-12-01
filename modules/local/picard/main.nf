process PICARD_DEDUP {
    tag "${meta.id}"
    label 'process_medium'

    conda "${moduleDir}/environment.yml"
    container "${workflow.containerEngine in ['singularity', 'apptainer'] && !task.ext.singularity_pull_docker_container
        ? 'https://depot.galaxyproject.org/singularity/picard:3.5.0--hdfd78af_1'
        : 'quay.io/biocontainers/picard:3.5.0--hdfd78af_1'}"

    input:
    tuple val(meta), path(bam)

    output:
    tuple val(meta), path("${prefix}_dedup.bam"), emit: bam
    tuple val(meta), path("${prefix}_dup.txt")  , emit: metrics
    tuple val("${task.process}"), val('picard'), eval("(picard MarkDuplicates --version 2>&1 || true) | sed -n 's/.*Version://p' | head -n 1"), emit: versions_picard, topic: versions


    script:
    prefix = task.ext.prefix ?: "${meta.id}"
    def args = task.ext.args ?: ''
    def stringency = params.picard_validation_stringency ?: 'LENIENT'
    def remove_dups = params.picard_remove_duplicates != null ? params.picard_remove_duplicates : true
    def avail_mem = task.memory ? (task.memory.mega * 0.8).intValue() : 4096
    """
    mkdir -p tmp_picard

    picard -Xmx${avail_mem}M MarkDuplicates \\
        --INPUT "${bam}" \\
        --OUTPUT "${prefix}_dedup.bam" \\
        --VALIDATION_STRINGENCY ${stringency} \\
        --TMP_DIR tmp_picard \\
        --METRICS_FILE "${prefix}_dup.txt" \\
        --REMOVE_DUPLICATES ${remove_dups} \\
        ${args}

    rm -rf tmp_picard
    """

    stub:
    prefix = task.ext.prefix ?: "${meta.id}"
    """
    touch "${prefix}_dedup.bam"
    touch "${prefix}_dup.txt"
    """
}

