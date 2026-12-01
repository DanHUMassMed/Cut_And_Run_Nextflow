process HOMER_TAG_DIR {
    tag "${meta.id}"
    label 'process_medium'

    conda "${moduleDir}/environment.yml"
    container "${workflow.containerEngine in ['singularity', 'apptainer'] && !task.ext.singularity_pull_docker_container
        ? 'oras://community.wave.seqera.io/library/homer_samtools:34b7356e5415fe4b'
        : 'community.wave.seqera.io/library/homer_samtools:71a70a4ebb402f82'}"

    input:
    tuple val(meta), path(bam)

    output:
    tuple val(meta), path("tag_dir/${prefix}")             , emit: tagdir
    tuple val("${task.process}"), val('homer'), val('4.11'), emit: versions_homer, topic: versions

    script:
    def args = task.ext.args ?: ''
    prefix = task.ext.prefix ?: "${meta.id}"
    """
    mkdir -p "tag_dir"
    makeTagDirectory "tag_dir/${prefix}" ${args} "${bam}"
    """

    stub:
    prefix = task.ext.prefix ?: "${meta.id}"
    """
    mkdir -p "tag_dir/${prefix}"
    touch "tag_dir/${prefix}/tagInfo.txt"
    touch "tag_dir/${prefix}/tagLengthDistribution.txt"
    """
}

