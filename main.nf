#!/usr/bin/env nextflow
/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    CUT&RUN Upstream Base Pipeline (HPC)
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

include { CUTANDRUN_BASE } from './workflows/cutandrun_base'
include {
    loadSamplesheetMap;
    resolveBowtie2Index;
    resolveChromSizes;
    resolveOptionalBed;
    resolvePairedFastq;
    resolveInputFiles;
    resolveBamBai;
    resolvePipelineVersion;
    writePipelineProvenance;
} from './lib/utils'

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    MAIN WORKFLOW Entrypoint
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

workflow {

    if (!params.experiment || !params.fastq_dir || !params.outdir || !params.samplesheet) {
        error("params.experiment, params.fastq_dir, params.outdir, and params.samplesheet must be set in config/experiment.config.")
    }

    def any_step_enabled = [
        params.run_raw_fastqc,
        params.run_trimmomatic,
        params.run_trimmed_fastqc,
        params.run_bowtie2_align,
        params.run_picard_dedup,
        params.run_mapq_filter,
        params.run_deeptools_bam_bw,
        params.run_bam_stats,
        params.run_picard_insert_size,
        params.run_homer_tag_dir,
        params.run_homer_ucsc_bw,
        params.run_bedtools_fragments,
        params.run_multiqc_all
    ].any()

    if (!any_step_enabled) {
        error("No pipeline steps are enabled. Set at least one params.run_* toggle to true.")
    }

    if (params.run_homer_ucsc_bw && !params.run_homer_tag_dir) {
        error("params.run_homer_ucsc_bw = true requires params.run_homer_tag_dir = true (no existing tag directory fallback is configured).")
    }

    def input_fastq_glob         = params.input_fastq ?: "${params.fastq_dir}/*_R{1,2}_*.f*q.gz"
    def input_trimmed_fastq_glob = params.input_trimmed_fastq ?: "${params.outdir}/01_trim/*_R{1,2}*_paired.fq.gz"
    def pipeline_version_info    = resolvePipelineVersion(workflow.projectDir, workflow.manifest.version)
    def version_display          = pipeline_version_info.git_short_commit
        ? "${pipeline_version_info.display_version} (${pipeline_version_info.git_short_commit})"
        : pipeline_version_info.display_version

    log.info """\
    ========================================================================
     C U T & R U N   U P S T R E A M   B A S E   P I P E L I N E
    ========================================================================
     pipeline_version           : ${version_display}
     experiment                 : ${params.experiment}
     fastq_dir                  : ${params.fastq_dir}
     input_fastq                : ${input_fastq_glob}
     outdir                     : ${params.outdir}
     samplesheet                : ${params.samplesheet}
     bowtie2_index              : ${params.bowtie2_index}
     chrom_sizes                : ${params.chrom_sizes}
     canonical_chrom_bed        : ${params.canonical_chrom_bed ?: 'none'}
     blacklist_bed              : ${params.blacklist_bed ?: 'none'}
     ta_repeats_bed             : ${params.ta_repeats_bed ?: 'none'}
     ----------------------------------------------------------------------
     Active Step Toggles:
       fastqc_raw               : ${params.run_raw_fastqc}
       trimmomatic              : ${params.run_trimmomatic}
       fastqc_trimmed           : ${params.run_trimmed_fastqc}
       bowtie2_align            : ${params.run_bowtie2_align}
       picard_dedup             : ${params.run_picard_dedup}
       samtools_mapq_filter     : ${params.run_mapq_filter}
       deeptools_bam_bw         : ${params.run_deeptools_bam_bw}
       bam_stats                : ${params.run_bam_stats}
       picard_insert_size       : ${params.run_picard_insert_size}
       homer_tagdir             : ${params.run_homer_tag_dir}
       homer_ucsc_bw            : ${params.run_homer_ucsc_bw}
       bedtools_fragments       : ${params.run_bedtools_fragments}
       multiqc_all              : ${params.run_multiqc_all}
    ========================================================================
    """.stripIndent()

    def input_align_bam = "${params.outdir}/03_align/*_align.sorted.bam"
    def input_dedup_bam = "${params.outdir}/04_dedup/*_dedup.bam"
    def input_mapq_bam  = "${params.outdir}/05_mapq_filter/*_mapqfilter.bam"
    def input_bedgraph  = "${params.outdir}/07_homer/ucsc_bw/*.ucsc.bedGraph.gz"

    //
    // Load and validate required sample metadata from samplesheet.csv
    //
    def samplesheet_map = loadSamplesheetMap(params.samplesheet)

    if (pipeline_version_info.git_dirty) {
        log.warn "Pipeline repository has uncommitted changes (${pipeline_version_info.git_describe}). Tag a clean release for full reproducibility."
    } else if (!pipeline_version_info.git_tag && pipeline_version_info.git_commit) {
        log.warn "Pipeline repository is not checked out on an exact git tag (${pipeline_version_info.git_describe})."
    }

    writePipelineProvenance(
        params.outdir,
        params.trace_report_suffix,
        pipeline_version_info,
        workflow,
        params
    )

    //
    // Resolve reference files for alignment, region filtering, and BigWig conversion
    //
    def ch_bowtie2_index       = params.run_bowtie2_align ? resolveBowtie2Index(params.bowtie2_index) : []
    def ch_chrom_sizes         = (params.run_homer_ucsc_bw || params.run_bedtools_fragments) ? resolveChromSizes(params.chrom_sizes) : []
    def ch_canonical_chrom_bed = params.run_mapq_filter   ? resolveOptionalBed(params.canonical_chrom_bed, 'params.canonical_chrom_bed') : []
    def ch_blacklist_bed       = params.run_mapq_filter   ? resolveOptionalBed(params.blacklist_bed, 'params.blacklist_bed') : []
    def ch_ta_repeats_bed      = params.run_mapq_filter   ? resolveOptionalBed(params.ta_repeats_bed, 'params.ta_repeats_bed') : []

    //
    // Resolve required input and fallback channels (fail fast if an active step's inputs are missing)
    //
    def needs_raw_reads        = params.run_raw_fastqc || params.run_trimmomatic
    def needs_existing_trimmed = (params.run_trimmed_fastqc || params.run_bowtie2_align) && !params.run_trimmomatic
    def needs_existing_align   = params.run_picard_dedup && !params.run_bowtie2_align
    def needs_existing_dedup   = params.run_mapq_filter && !params.run_picard_dedup
    def needs_existing_mapq    = (params.run_deeptools_bam_bw || params.run_bam_stats || params.run_picard_insert_size || params.run_homer_tag_dir || params.run_bedtools_fragments) && !params.run_mapq_filter

    def ch_raw_reads             = needs_raw_reads        ? resolvePairedFastq(input_fastq_glob, samplesheet_map, [], true) : channel.empty()
    def ch_existing_trimmed      = needs_existing_trimmed ? resolvePairedFastq(input_trimmed_fastq_glob, samplesheet_map, ['.paired.trim', '_paired'], true) : channel.empty()
    def ch_existing_align_bam    = needs_existing_align   ? resolveInputFiles(input_align_bam, samplesheet_map, ['_align.sorted.bam', '_align.bam', '.bam'], true) : channel.empty()
    def ch_existing_dedup_bam    = needs_existing_dedup   ? resolveInputFiles(input_dedup_bam, samplesheet_map, ['_dedup.bam', '.bam'], true) : channel.empty()
    def ch_existing_mapq_bam_bai = needs_existing_mapq    ? resolveBamBai(input_mapq_bam, samplesheet_map, ['_mapqfilter.bam', '.bam'], true) : channel.empty()
    def ch_existing_bedgraph     = resolveInputFiles(input_bedgraph, samplesheet_map, ['.ucsc.bedGraph.gz', '.bedGraph.gz', '.bedGraph'], false)

    // Existing QC files for MULTIQC_ALL when individual upstream steps are skipped
    def ch_existing_raw_fastqc_zip     = (params.run_multiqc_all && !params.run_raw_fastqc)     ? channel.fromPath("${params.outdir}/02_fastqc/original/*.zip") : channel.empty()
    def ch_existing_trimmomatic_log    = (params.run_multiqc_all && !params.run_trimmomatic)    ? channel.fromPath("${params.outdir}/01_trim/*_trimmomatic.log") : channel.empty()
    def ch_existing_trimmed_fastqc_zip = (params.run_multiqc_all && !params.run_trimmed_fastqc) ? channel.fromPath("${params.outdir}/02_fastqc/trimmed/*.zip") : channel.empty()
    def ch_existing_bowtie2_log        = (params.run_multiqc_all && !params.run_bowtie2_align)  ? channel.fromPath("${params.outdir}/03_align/*_bowtie2.log") : channel.empty()
    def ch_existing_dedup_metrics      = (params.run_multiqc_all && !params.run_picard_dedup)       ? channel.fromPath("${params.outdir}/04_dedup/*_dup.txt") : channel.empty()
    def ch_existing_bam_stats          = (params.run_multiqc_all && !params.run_bam_stats)          ? channel.fromPath("${params.outdir}/06_bam_stats/*.{flagstat,idxstats,stats}") : channel.empty()
    def ch_existing_insert_size_metrics = (params.run_multiqc_all && !params.run_picard_insert_size) ? channel.fromPath("${params.outdir}/06_bam_stats/picard_insert_size/*_insert_size_metrics.txt") : channel.empty()

    //
    // WORKFLOW: Run CUTANDRUN_BASE
    //
    CUTANDRUN_BASE(
        ch_raw_reads,
        ch_existing_trimmed,
        ch_existing_align_bam,
        ch_existing_dedup_bam,
        ch_existing_mapq_bam_bai,
        ch_existing_bedgraph,
        ch_existing_raw_fastqc_zip,
        ch_existing_trimmomatic_log,
        ch_existing_trimmed_fastqc_zip,
        ch_existing_bowtie2_log,
        ch_existing_dedup_metrics,
        ch_existing_bam_stats,
        ch_existing_insert_size_metrics,
        ch_bowtie2_index,
        ch_chrom_sizes,
        ch_canonical_chrom_bed,
        ch_blacklist_bed,
        ch_ta_repeats_bed,
        pipeline_version_info
    )

    workflow.onComplete = {
        if (workflow.success) {
            log.info "\nUpstream base pipeline completed successfully! Results available in: ${params.outdir}\n"
        } else {
            log.warn "\nUpstream base pipeline completed with errors. Check the logs for details.\n"
        }
    }
}
