/*
 * Generates normalized BigWig coverage tracks from an indexed BAM using deepTools bamCoverage.
 *
 * Reference:
 * https://deeptools.readthedocs.io/en/develop/content/tools/bamCoverage.html
 */
process DEEPTOOLS_BAM_BW {
    tag "${meta.id}"
    label 'process_medium'

    conda "${moduleDir}/environment.yml"
    container "${workflow.containerEngine in ['singularity', 'apptainer'] && !task.ext.singularity_pull_docker_container
        ? 'https://community-cr-prod.seqera.io/docker/registry/v2/blobs/sha256/aa/aa2a707745965f561e777fdce54f18881d0e53a12c1b3a29ba1b2a6f2112f099/data'
        : 'community.wave.seqera.io/library/deeptools_samtools:22ef5f45259c4336'}"

    input:
    tuple val(meta), path(bam), path(bai)

    output:
    tuple val(meta), path("${prefix}.bw"), emit: bigwig
    tuple val("${task.process}"), val('deeptools'), eval("(MPLCONFIGDIR=\${TMPDIR:-/tmp} bamCoverage --version 2>&1 || true) | sed -n 's/^bamCoverage //p' | head -n 1"), emit: versions_deeptools, topic: versions

    script:
    def args = task.ext.args ?: ''
    prefix = task.ext.prefix ?: "${meta.id}"
    """
    export MPLCONFIGDIR="\${TMPDIR:-/tmp}"
    bamCoverage -b "${bam}" -p ${task.cpus} ${args} -o "${prefix}.bw"
    """

    stub:
    prefix = task.ext.prefix ?: "${meta.id}"
    """
    touch "${prefix}.bw"
    """
}

