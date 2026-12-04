/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    IMPORT LOCAL MODULES
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/
include { FASTQC as FASTQC_RAW       } from '../modules/local/fastqc/main'
include { MULTIQC as MULTIQC_RAW     } from '../modules/local/multiqc/main'
include { TRIMMOMATIC                } from '../modules/local/trimmomatic/main'
include { FASTQC as FASTQC_TRIMMED   } from '../modules/local/fastqc/main'
include { MULTIQC as MULTIQC_TRIMMED } from '../modules/local/multiqc/main'
include { BOWTIE2_ALIGN              } from '../modules/local/bowtie2/main'
include { PICARD_DEDUP               } from '../modules/local/picard/main'
include { SAMTOOLS_MAPQ_FILTER       } from '../modules/local/samtools/main'
include { DEEPTOOLS_BAM_BW                } from '../modules/local/deeptools/main'
include { SAMTOOLS_BAM_STATS              } from '../modules/local/samtools/stats/main'
include { PICARD_COLLECTINSERTSIZEMETRICS } from '../modules/local/picard/collectinsertsizemetrics/main'
include { HOMER_TAG_DIR                   } from '../modules/local/homer/tag_dir/main'
include { HOMER_UCSC_BW               } from '../modules/local/homer/ucsc_bw/main'
include { BEDTOOLS_FRAGMENTS_BEDGRAPH } from '../modules/local/bedtools/fragments_bedgraph/main'
include { MULTIQC as MULTIQC_ALL      } from '../modules/local/multiqc/main'

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    RUN MAIN WORKFLOW
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

workflow CUTANDRUN_BASE {

    take:
    ch_raw_reads                   // channel: [ val(meta), [ path(r1), path(r2) ] ]
    ch_existing_trimmed            // channel: [ val(meta), [ path(r1), path(r2) ] ]
    ch_existing_align_bam          // channel: [ val(meta), path(bam) ]
    ch_existing_dedup_bam          // channel: [ val(meta), path(bam) ]
    ch_existing_mapq_bam_bai       // channel: [ val(meta), path(bam), path(bai) ]
    ch_existing_bedgraph           // channel: [ val(meta), path(bedgraph) ]
    ch_existing_raw_fastqc_zip     // channel: path(zip)
    ch_existing_trimmomatic_log    // channel: path(log)
    ch_existing_trimmed_fastqc_zip // channel: path(zip)
    ch_existing_bowtie2_log        // channel: path(log)
    ch_existing_dedup_metrics       // channel: path(txt)
    ch_existing_bam_stats           // channel: path(stats)
    ch_existing_insert_size_metrics // channel: path(txt)
    ch_bowtie2_index                // value:   [ val(meta2), path(index_files) ]
    ch_chrom_sizes                 // value:   path(chrom_sizes)
    ch_canonical_chrom_bed         // value:   optional path(canonical_chrom_bed) or []
    ch_blacklist_bed               // value:   optional path(blacklist_bed) or []
    ch_ta_repeats_bed              // value:   optional path(ta_repeats_bed) or []
    pipeline_version_info          // val:     map of pipeline version / git metadata

    main:

    def ch_upstream_versions = channel.empty()

    def workflow_ver_str = pipeline_version_info.git_short_commit && !pipeline_version_info.display_version.contains(pipeline_version_info.git_short_commit)
        ? "${pipeline_version_info.display_version} (${pipeline_version_info.git_short_commit})"
        : pipeline_version_info.display_version
    def workflow_version_yml = """\
Workflow:
  ${workflow.manifest.name}: ${workflow_ver_str}
  Nextflow: ${workflow.nextflow.version}"""

    //
    // Step 00: Raw Read QC (FastQC + MultiQC on incoming raw FASTQ pairs)
    //
    def ch_raw_fastqc_html = channel.empty()
    def ch_raw_fastqc_zip  = channel.empty()
    def ch_raw_multiqc     = channel.empty()

    if (params.run_raw_fastqc) {
        FASTQC_RAW(ch_raw_reads)
        ch_raw_fastqc_html   = FASTQC_RAW.out.html
        ch_raw_fastqc_zip    = FASTQC_RAW.out.zip
        ch_upstream_versions = ch_upstream_versions.mix(FASTQC_RAW.out.versions_fastqc)

        def ch_raw_multiqc_in = ch_raw_fastqc_zip
            .map { _meta, zips -> zips }
            .flatten()
            .collect()
            .map { files -> [ [ id: 'multiqc_original_report' ], files ] }

        MULTIQC_RAW(ch_raw_multiqc_in, [])
        ch_raw_multiqc = MULTIQC_RAW.out.report
    }

    //
    // Step 01: Adapter Trimming with Trimmomatic PE
    //
    def ch_trimmed_reads   = ch_existing_trimmed
    def ch_trimmomatic_log = channel.empty()

    if (params.run_trimmomatic) {
        TRIMMOMATIC(
            ch_raw_reads,
            file(params.trimmomatic_adapters, checkIfExists: true)
        )
        ch_trimmed_reads     = TRIMMOMATIC.out.paired_reads
        ch_trimmomatic_log   = TRIMMOMATIC.out.log
        ch_upstream_versions = ch_upstream_versions.mix(TRIMMOMATIC.out.versions_trimmomatic)
    }

    //
    // Step 02: Trimmed Read QC (FastQC + MultiQC on trimmed paired FASTQ outputs)
    //
    def ch_trimmed_fastqc_html = channel.empty()
    def ch_trimmed_fastqc_zip  = channel.empty()
    def ch_trimmed_multiqc     = channel.empty()

    if (params.run_trimmed_fastqc) {
        FASTQC_TRIMMED(ch_trimmed_reads)
        ch_trimmed_fastqc_html = FASTQC_TRIMMED.out.html
        ch_trimmed_fastqc_zip  = FASTQC_TRIMMED.out.zip
        ch_upstream_versions   = ch_upstream_versions.mix(FASTQC_TRIMMED.out.versions_fastqc)

        def ch_trimmed_multiqc_in = ch_trimmed_fastqc_zip
            .map { _meta, zips -> zips }
            .flatten()
            .collect()
            .map { files -> [ [ id: 'multiqc_trimmed_report' ], files ] }

        MULTIQC_TRIMMED(ch_trimmed_multiqc_in, [])
        ch_trimmed_multiqc = MULTIQC_TRIMMED.out.report
    }

    //
    // Step 03: Paired-End Genome Alignment with Bowtie2 (piped to samtools sort BAM)
    //
    def ch_align_bam   = ch_existing_align_bam
    def ch_bowtie2_log = channel.empty()

    if (params.run_bowtie2_align) {
        BOWTIE2_ALIGN(
            ch_trimmed_reads,
            ch_bowtie2_index
        )
        ch_align_bam         = BOWTIE2_ALIGN.out.bam
        ch_bowtie2_log       = BOWTIE2_ALIGN.out.log
        ch_upstream_versions = ch_upstream_versions.mix(
            BOWTIE2_ALIGN.out.versions_bowtie2,
            BOWTIE2_ALIGN.out.versions_samtools
        )
    }

    //
    // Step 04: Duplicate Removal with Picard MarkDuplicates (on coordinate-sorted BAM)
    //
    def ch_dedup_bam     = ch_existing_dedup_bam
    def ch_dedup_metrics = channel.empty()

    if (params.run_picard_dedup) {
        PICARD_DEDUP(ch_align_bam)
        ch_dedup_bam         = PICARD_DEDUP.out.bam
        ch_dedup_metrics     = PICARD_DEDUP.out.metrics
        ch_upstream_versions = ch_upstream_versions.mix(PICARD_DEDUP.out.versions_picard)
    }

    //
    // Step 05: Low-Quality Read Filtering (MAPQ >= params.mapq_threshold) & BAM Indexing
    //
    def ch_mapq_bam_bai = ch_existing_mapq_bam_bai
    def ch_mapq_bam     = ch_existing_mapq_bam_bai.map { meta, bam, _bai -> [ meta, bam ] }

    if (params.run_mapq_filter) {
        SAMTOOLS_MAPQ_FILTER(
            ch_dedup_bam,
            ch_canonical_chrom_bed,
            ch_blacklist_bed,
            ch_ta_repeats_bed
        )
        ch_mapq_bam_bai      = SAMTOOLS_MAPQ_FILTER.out.bam_bai
        ch_mapq_bam          = SAMTOOLS_MAPQ_FILTER.out.bam
        ch_upstream_versions = ch_upstream_versions.mix(SAMTOOLS_MAPQ_FILTER.out.versions_samtools)
    }

    //
    // Step 06: deepTools Normalized BigWig Generation (from indexed MAPQ-filtered BAM)
    //
    def ch_rpkm_bw = channel.empty()

    if (params.run_deeptools_bam_bw) {
        DEEPTOOLS_BAM_BW(ch_mapq_bam_bai)
        ch_rpkm_bw           = DEEPTOOLS_BAM_BW.out.bigwig
        ch_upstream_versions = ch_upstream_versions.mix(DEEPTOOLS_BAM_BW.out.versions_deeptools)
    }

    //
    // Step 06b: BAM Alignment, Chromosome, & Insert-Size Stats (samtools)
    //
    def ch_bam_flagstat = channel.empty()
    def ch_bam_idxstats = channel.empty()
    def ch_bam_stats    = channel.empty()

    if (params.run_bam_stats) {
        SAMTOOLS_BAM_STATS(ch_mapq_bam_bai)
        ch_bam_flagstat      = SAMTOOLS_BAM_STATS.out.flagstat
        ch_bam_idxstats      = SAMTOOLS_BAM_STATS.out.idxstats
        ch_bam_stats         = SAMTOOLS_BAM_STATS.out.stats
        ch_upstream_versions = ch_upstream_versions.mix(SAMTOOLS_BAM_STATS.out.versions_samtools)
    }

    //
    // Step 06c: Picard Insert Size Distribution Metrics & Histogram (from MAPQ-filtered BAM)
    //
    def ch_insert_size_metrics   = channel.empty()
    def ch_insert_size_histogram = channel.empty()
    def ch_insert_size_log       = channel.empty()

    if (params.run_picard_insert_size) {
        PICARD_COLLECTINSERTSIZEMETRICS(ch_mapq_bam)
        ch_insert_size_metrics   = PICARD_COLLECTINSERTSIZEMETRICS.out.metrics
        ch_insert_size_histogram = PICARD_COLLECTINSERTSIZEMETRICS.out.histogram
        ch_insert_size_log       = PICARD_COLLECTINSERTSIZEMETRICS.out.log
        ch_upstream_versions     = ch_upstream_versions.mix(PICARD_COLLECTINSERTSIZEMETRICS.out.versions_picard)
    }

    //
    // Step 07: HOMER Tag Directory (directly from BAM)
    //
    def ch_tagdir = channel.empty()

    if (params.run_homer_tag_dir) {
        HOMER_TAG_DIR(ch_mapq_bam)
        ch_tagdir            = HOMER_TAG_DIR.out.tagdir
        ch_upstream_versions = ch_upstream_versions.mix(HOMER_TAG_DIR.out.versions_homer)
    }

    //
    // Step 08: HOMER UCSC bedGraph & BigWig Generation
    //
    def ch_ucsc_bw  = channel.empty()
    def ch_bedgraph = ch_existing_bedgraph

    if (params.run_homer_ucsc_bw) {
        HOMER_UCSC_BW(
            ch_tagdir,
            ch_chrom_sizes
        )
        ch_ucsc_bw           = HOMER_UCSC_BW.out.bigwig
        ch_bedgraph          = HOMER_UCSC_BW.out.bedgraph
        ch_upstream_versions = ch_upstream_versions.mix(
            HOMER_UCSC_BW.out.versions_homer,
            HOMER_UCSC_BW.out.versions_ucsc
        )
    }

    //
    // Step 08b: BEDTools Paired-End Fragment BED & SEACR-Ready Raw bedGraph
    //
    def ch_fragments_bed      = channel.empty()
    def ch_fragments_bedgraph = channel.empty()

    if (params.run_bedtools_fragments) {
        BEDTOOLS_FRAGMENTS_BEDGRAPH(
            ch_mapq_bam,
            ch_chrom_sizes
        )
        ch_fragments_bed      = BEDTOOLS_FRAGMENTS_BEDGRAPH.out.fragments_bed
        ch_fragments_bedgraph = BEDTOOLS_FRAGMENTS_BEDGRAPH.out.bedgraph
        ch_upstream_versions  = ch_upstream_versions.mix(
            BEDTOOLS_FRAGMENTS_BEDGRAPH.out.versions_bedtools,
            BEDTOOLS_FRAGMENTS_BEDGRAPH.out.versions_samtools
        )
    }

    //
    // Step 09: Unified MultiQC Report (FastQC + Trimmomatic + Bowtie2 + Picard + Samtools)
    //
    def ch_multiqc_all = channel.empty()

    if (params.run_multiqc_all) {
        def ch_mqc_raw_fastqc = params.run_raw_fastqc
            ? ch_raw_fastqc_zip.map { _meta, zips -> zips }.flatten()
            : ch_existing_raw_fastqc_zip

        def ch_mqc_trimmomatic = params.run_trimmomatic
            ? ch_trimmomatic_log.map { _meta, log -> log }
            : ch_existing_trimmomatic_log

        def ch_mqc_trimmed_fastqc = params.run_trimmed_fastqc
            ? ch_trimmed_fastqc_zip.map { _meta, zips -> zips }.flatten()
            : ch_existing_trimmed_fastqc_zip

        def ch_mqc_bowtie2 = params.run_bowtie2_align
            ? ch_bowtie2_log.map { _meta, log -> log }
            : ch_existing_bowtie2_log

        def ch_mqc_picard = params.run_picard_dedup
            ? ch_dedup_metrics.map { _meta, txt -> txt }
            : ch_existing_dedup_metrics

        def ch_mqc_samtools = params.run_bam_stats
            ? ch_bam_flagstat
                .mix(ch_bam_idxstats, ch_bam_stats)
                .map { _meta, stat_file -> stat_file }
            : ch_existing_bam_stats

        def ch_mqc_insert_size = params.run_picard_insert_size
            ? ch_insert_size_metrics.map { _meta, txt -> txt }
            : ch_existing_insert_size_metrics

        def ch_mqc_versions = ch_upstream_versions
            .distinct()
            .map { process, tool, version ->
                [ process[process.lastIndexOf(':') + 1..-1], "  ${tool}: ${version}" ]
            }
            .groupTuple(by: 0)
            .map { process, tool_versions ->
                tool_versions.unique().sort()
                "${process}:\n${tool_versions.join('\n')}"
            }
            .mix(channel.of(workflow_version_yml))
            .collectFile(
                name: 'software_mqc_versions.yml',
                sort: true,
                newLine: true
            )

        def ch_mqc_qc_files = ch_mqc_raw_fastqc
            .mix(
                ch_mqc_trimmomatic,
                ch_mqc_trimmed_fastqc,
                ch_mqc_bowtie2,
                ch_mqc_picard,
                ch_mqc_samtools,
                ch_mqc_insert_size
            )
            .flatten()
            .collect()
            .ifEmpty { error("params.run_multiqc_all = true, but no QC input files were produced or found in ${params.outdir}.") }

        def ch_multiqc_all_in = ch_mqc_qc_files
            .map { files -> [ files ] }
            .combine(ch_mqc_versions)
            .map { files, versions_file -> [ [ id: 'multiqc_all_report' ], files + [ versions_file ] ] }

        def ch_multiqc_config = params.multiqc_config
            ? file(params.multiqc_config, checkIfExists: true)
            : []

        MULTIQC_ALL(ch_multiqc_all_in, ch_multiqc_config)
        ch_multiqc_all = MULTIQC_ALL.out.report
    }

    //
    // Collate software versions from Nextflow topic channel
    //
    def topic_versions = channel.topic("versions")
        .distinct()
        .branch { entry ->
            versions_file: entry instanceof Path
            versions_tuple: true
        }

    def topic_versions_string = topic_versions.versions_tuple
        .map { process, tool, version ->
            [ process[process.lastIndexOf(':') + 1..-1], "  ${tool}: ${version}" ]
        }
        .groupTuple(by: 0)
        .map { process, tool_versions ->
            tool_versions.unique().sort()
            "${process}:\n${tool_versions.join('\n')}"
        }

    def ch_collated_versions = topic_versions_string
        .mix(
            topic_versions.versions_file.map { version_file -> version_file.text },
            channel.of(workflow_version_yml)
        )
        .collectFile(
            storeDir: "${params.outdir}/pipeline_info",
            name: 'software_mqc_versions.yml',
            sort: true,
            newLine: true
        )

    emit:
    raw_fastqc_html     = ch_raw_fastqc_html
    raw_multiqc         = ch_raw_multiqc
    trimmed_reads       = ch_trimmed_reads
    trimmomatic_log     = ch_trimmomatic_log
    trimmed_fastqc_html = ch_trimmed_fastqc_html
    trimmed_multiqc     = ch_trimmed_multiqc
    align_bam           = ch_align_bam
    bowtie2_log         = ch_bowtie2_log
    dedup_bam           = ch_dedup_bam
    dedup_metrics       = ch_dedup_metrics
    mapq_bam            = ch_mapq_bam
    mapq_bam_bai        = ch_mapq_bam_bai
    rpkm_bw             = ch_rpkm_bw
    bam_flagstat          = ch_bam_flagstat
    bam_idxstats          = ch_bam_idxstats
    bam_stats             = ch_bam_stats
    insert_size_metrics   = ch_insert_size_metrics
    insert_size_histogram = ch_insert_size_histogram
    insert_size_log       = ch_insert_size_log
    tagdir              = ch_tagdir
    bedgraph            = ch_bedgraph
    ucsc_bw             = ch_ucsc_bw
    fragments_bed       = ch_fragments_bed
    fragments_bedgraph  = ch_fragments_bedgraph
    multiqc_all         = ch_multiqc_all
    versions            = ch_collated_versions
}
