process BOWTIE2_ALIGN {
    tag "${meta.id}"
    label 'process_medium'

    conda "${moduleDir}/environment.yml"
    container "${workflow.containerEngine in ['singularity', 'apptainer'] && !task.ext.singularity_pull_docker_container
        ? 'https://community-cr-prod.seqera.io/docker/registry/v2/blobs/sha256/d4/d4990a9e13c1aad32d60f19e0ced204f2f1e231fe856290ce75713505a1bfe44/data'
        : 'community.wave.seqera.io/library/bowtie2_htslib_samtools_pigz:dbd18842ad7cb278'}"

    input:
    tuple val(meta), path(reads)
    tuple val(index_meta), path(index)

    output:
    tuple val(meta), path("${prefix}_align.sorted.bam"), emit: bam
    tuple val(meta), path("${prefix}_bowtie2.log")     , emit: log
    tuple val("${task.process}"), val('bowtie2'), eval("(bowtie2 --version 2>&1 || true) | sed -n 's/.*bowtie2-align-s version //p'"), emit: versions_bowtie2, topic: versions
    tuple val("${task.process}"), val('samtools'), eval("(samtools --version 2>&1 || true) | sed '1!d;s/^.*samtools //'"), emit: versions_samtools, topic: versions


    script:
    def args = task.ext.args ?: ''
    prefix = task.ext.prefix ?: "${meta.id}"
    """
    INDEX="${index_meta.id}"
    if [[ ! -e "\${INDEX}.rev.1.bt2" && ! -e "\${INDEX}.rev.1.bt2l" ]]; then
        echo "ERROR: Bowtie2 index '\${INDEX}' not found in staged work directory" >&2
        exit 1
    fi

    bowtie2 -q \\
        --rg-id "${prefix}" \\
        --rg "SM:${prefix}" \\
        --rg "LB:${prefix}" \\
        --rg "PL:ILLUMINA" \\
        ${args} \\
        -p ${task.cpus} \\
        -x "\${INDEX}" \\
        -1 "${reads[0]}" -2 "${reads[1]}" \\
        2> "${prefix}_bowtie2.log" \\
        | samtools sort -@ ${task.cpus} -o "${prefix}_align.sorted.bam" -

    cat "${prefix}_bowtie2.log" >&2
    """

    stub:
    prefix = task.ext.prefix ?: "${meta.id}"
    """
    touch "${prefix}_align.sorted.bam"
    touch "${prefix}_bowtie2.log"
    """
}

