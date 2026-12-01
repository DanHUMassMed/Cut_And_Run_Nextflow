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
    resolvePairedFastq;
    resolveInputFiles;
    resolveBamBai;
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
        params.run_homer_tag_dir,
        params.run_homer_ucsc_bw,
        params.run_multiqc_all,
        params.run_stage_results_dropbox
    ].any()

    if (!any_step_enabled) {
        error("No pipeline steps are enabled. Set at least one params.run_* toggle to true.")
    }

    if (params.run_homer_ucsc_bw && !params.run_homer_tag_dir) {
        error("params.run_homer_ucsc_bw = true requires params.run_homer_tag_dir = true (no existing tag directory fallback is configured).")
    }

    if (params.run_stage_results_dropbox && !params.rclone_remote) {
        error("params.rclone_remote must be set when params.run_stage_results_dropbox = true.")
    }

    def input_fastq_glob         = params.input_fastq ?: "${params.fastq_dir}/*_R{1,2}_*.f*q.gz"
    def input_trimmed_fastq_glob = params.input_trimmed_fastq ?: "${params.outdir}/01_trim/*_R{1,2}*_paired.fq.gz"

    log.info """\
    ========================================================================
     C U T & R U N   U P S T R E A M   B A S E   P I P E L I N E
    ========================================================================
     experiment                 : ${params.experiment}
     fastq_dir                  : ${params.fastq_dir}
     input_fastq                : ${input_fastq_glob}
     outdir                     : ${params.outdir}
     samplesheet                : ${params.samplesheet}
     bowtie2_index              : ${params.bowtie2_index}
     chrom_sizes                : ${params.chrom_sizes}
     rclone_remote              : ${params.rclone_remote}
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
       homer_tagdir             : ${params.run_homer_tag_dir}
       homer_ucsc_bw            : ${params.run_homer_ucsc_bw}
       multiqc_all              : ${params.run_multiqc_all}
       stage_results_dropbox    : ${params.run_stage_results_dropbox}
    ========================================================================
    """.stripIndent()

    def input_align_sam = "${params.outdir}/03_align/*_align.sam"
    def input_dedup_bam = "${params.outdir}/04_dedup/*_dedup.bam"
    def input_mapq_sam  = "${params.outdir}/05_mapq_filter/*_mapqfilter.sam"
    def input_bam_bai   = "${params.outdir}/08_deeptools/bam_index/*.bam"
    def input_bedgraph  = "${params.outdir}/07_homer/ucsc_bw/*.ucsc.bedGraph.gz"

    //
    // Load and validate required sample metadata from samplesheet.csv
    //
    def samplesheet_map = loadSamplesheetMap(params.samplesheet)

    //
    // Resolve reference files for alignment and BigWig conversion
    //
    def ch_bowtie2_index       = params.run_bowtie2_align ? resolveBowtie2Index(params.bowtie2_index) : []
    def ch_chrom_sizes         = resolveChromSizes(params.chrom_sizes)

    //
    // Resolve required input and fallback channels (fail fast if an active step's inputs are missing)
    //
    def needs_raw_reads        = params.run_raw_fastqc || params.run_trimmomatic
    def needs_existing_trimmed = (params.run_trimmed_fastqc || params.run_bowtie2_align) && !params.run_trimmomatic
    def needs_existing_align   = params.run_picard_dedup && !params.run_bowtie2_align
    def needs_existing_dedup   = params.run_mapq_filter && !params.run_picard_dedup
    def needs_existing_mapq    = (params.run_deeptools_bam_bw || params.run_homer_tag_dir) && !params.run_mapq_filter
    def needs_existing_bam_bai = params.run_bam_stats && !params.run_deeptools_bam_bw

    def ch_raw_reads           = needs_raw_reads        ? resolvePairedFastq(input_fastq_glob, samplesheet_map, [], true) : channel.empty()
    def ch_existing_trimmed    = needs_existing_trimmed ? resolvePairedFastq(input_trimmed_fastq_glob, samplesheet_map, ['.paired.trim', '_paired'], true) : channel.empty()
    def ch_existing_align_sam  = needs_existing_align   ? resolveInputFiles(input_align_sam, samplesheet_map, ['_align.sam'], true) : channel.empty()
    def ch_existing_dedup_bam  = needs_existing_dedup   ? resolveInputFiles(input_dedup_bam, samplesheet_map, ['_dedup.bam', '.bam'], true) : channel.empty()
    def ch_existing_mapq_sam   = needs_existing_mapq    ? resolveInputFiles(input_mapq_sam, samplesheet_map, ['_mapqfilter.sam', '.sam'], true) : channel.empty()
    def ch_existing_bam_bai    = needs_existing_bam_bai ? resolveBamBai(input_bam_bai, samplesheet_map, true) : channel.empty()
    def ch_existing_bedgraph   = resolveInputFiles(input_bedgraph, samplesheet_map, ['.ucsc.bedGraph.gz', '.bedGraph.gz', '.bedGraph'], false)

    // Existing QC files for MULTIQC_ALL when individual upstream steps are skipped
    def ch_existing_raw_fastqc_zip     = (params.run_multiqc_all && !params.run_raw_fastqc)     ? channel.fromPath("${params.outdir}/02_fastqc/original/*.zip") : channel.empty()
    def ch_existing_trimmomatic_log    = (params.run_multiqc_all && !params.run_trimmomatic)    ? channel.fromPath("${params.outdir}/01_trim/*_trimmomatic.log") : channel.empty()
    def ch_existing_trimmed_fastqc_zip = (params.run_multiqc_all && !params.run_trimmed_fastqc) ? channel.fromPath("${params.outdir}/02_fastqc/trimmed/*.zip") : channel.empty()
    def ch_existing_bowtie2_log        = (params.run_multiqc_all && !params.run_bowtie2_align)  ? channel.fromPath("${params.outdir}/03_align/*_bowtie2.log") : channel.empty()
    def ch_existing_dedup_metrics      = (params.run_multiqc_all && !params.run_picard_dedup)   ? channel.fromPath("${params.outdir}/04_dedup/*_dup.txt") : channel.empty()
    def ch_existing_bam_stats          = (params.run_multiqc_all && !params.run_bam_stats)      ? channel.fromPath("${params.outdir}/06_bam_stats/*.{flagstat,idxstats,stats}") : channel.empty()

    //
    // WORKFLOW: Run CUTANDRUN_BASE
    //
    CUTANDRUN_BASE(
        ch_raw_reads,
        ch_existing_trimmed,
        ch_existing_align_sam,
        ch_existing_dedup_bam,
        ch_existing_mapq_sam,
        ch_existing_bam_bai,
        ch_existing_bedgraph,
        ch_existing_raw_fastqc_zip,
        ch_existing_trimmomatic_log,
        ch_existing_trimmed_fastqc_zip,
        ch_existing_bowtie2_log,
        ch_existing_dedup_metrics,
        ch_existing_bam_stats,
        ch_bowtie2_index,
        ch_chrom_sizes
    )

    workflow.onComplete = {
        if (workflow.success) {
            log.info "\nUpstream base pipeline completed successfully! Results available in: ${params.outdir}\n"
        } else {
            log.warn "\nUpstream base pipeline completed with errors. Check the logs for details.\n"
        }
    }
}
