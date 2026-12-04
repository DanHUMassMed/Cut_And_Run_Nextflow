/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    UTILITY FUNCTIONS
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/


def loadSamplesheetMap(samplesheet_path) {
    if (!samplesheet_path) {
        error "params.samplesheet must be set in config/experiment.config."
    }
    def sheet_file = file(samplesheet_path)
    if (!sheet_file.exists()) {
        error "Samplesheet file not found: ${samplesheet_path}"
    }

    def meta_map = [:]
    sheet_file.splitCsv(header: true, strip: true).each { row ->
        if (!row.sample_id) {
            return
        }
        if (meta_map.containsKey(row.sample_id)) {
            error "Duplicate sample_id '${row.sample_id}' found in samplesheet: ${samplesheet_path}"
        }
        def replicate_num = 1
        if (row.replicate) {
            try {
                replicate_num = row.replicate.toInteger()
            } catch (NumberFormatException _ignored) {
                error "Invalid non-integer replicate '${row.replicate}' for sample_id '${row.sample_id}' in samplesheet: ${samplesheet_path}"
            }
        }
        meta_map[row.sample_id] = [
            id         : row.sample_id,
            single_end : false,
            sample_name: row.sample_name ?: row.sample_id,
            condition  : row.condition ?: (row.sample_name ?: 'default'),
            target     : row.target ?: 'default',
            replicate  : replicate_num,
            control_id : row.control_id ?: null
        ]
    }

    if (meta_map.isEmpty()) {
        error "Samplesheet '${samplesheet_path}' contains no valid rows with a 'sample_id' column."
    }
    return meta_map
}
/*
 * Extracts the sample ID by removing a matching suffix, 
 * falling back to the filename without its extension.
 */
def extractSampleId(input, suffixes = []) {
    def name = input instanceof Path
        ? input.getName()
        : input.toString()

    def matched_suffix = suffixes.find { suffix -> name.endsWith(suffix) }

    if (matched_suffix) {
        return name.substring(0, name.length() - matched_suffix.length())
    }

    return input instanceof Path
        ? input.getBaseName()
        : name
}


def buildMeta(sample_id, samplesheet_map) {
    if (!samplesheet_map.containsKey(sample_id)) {
        error "Sample ID '${sample_id}' not found in samplesheet. Available IDs: ${samplesheet_map.keySet().sort().join(', ')}"
    }

    return samplesheet_map[sample_id]
}

def resolveBowtie2Index(index_param) {
    if (!index_param) {
        error "params.bowtie2_index must be set when params.run_bowtie2_align = true."
    }

    def idx_path = file(index_param)
    def prefix_path

    if (idx_path.isDirectory()) {
        def rev_files = files("${idx_path}/*.rev.1.bt2*")
        if (!rev_files) {
            error "No Bowtie2 index files (*.rev.1.bt2 / *.rev.1.bt2l) found in directory: ${index_param}"
        }
        if (rev_files.size() > 1) {
            def prefixes = rev_files.collect { f -> f.name.replaceFirst(/\.rev\.1\.bt2l?$/, '') }.sort()
            error "Multiple Bowtie2 indexes found in directory '${index_param}': ${prefixes.join(', ')}. Specify the full index prefix instead (e.g. '${idx_path}/${prefixes[0]}')."
        }
        def prefix_name = rev_files[0].name.replaceFirst(/\.rev\.1\.bt2l?$/, '')
        prefix_path = "${idx_path}/${prefix_name}"
    } else {
        prefix_path = index_param.toString().replaceFirst(/\.$/, '')
    }

    def bt2_files = files("${prefix_path}.*.bt2*")
    if (!bt2_files) {
        error "No Bowtie2 index files found for prefix: ${prefix_path} (expected ${prefix_path}.*.bt2 or .bt2l)"
    }

    def rev_matches = bt2_files.findAll { f -> f.name ==~ /.*\.rev\.1\.bt2l?$/ }
    if (rev_matches.size() != 1) {
        error "Expected exactly 1 Bowtie2 index for prefix '${prefix_path}', found ${rev_matches.size()}: ${rev_matches*.name.join(', ')}"
    }

    def resolved_prefix = rev_matches[0].name.replaceFirst(/\.rev\.1\.bt2l?$/, '')
    return [
        [ id: resolved_prefix ],
        bt2_files
    ]
}
def resolveChromSizes(chrom_sizes_param) {
    if (!chrom_sizes_param) {
        error "params.chrom_sizes must be set when params.run_homer_ucsc_bw = true or params.run_bedtools_fragments = true."
    }
    return file(chrom_sizes_param, checkIfExists: true)
}

def resolveOptionalBed(bed_param, param_name) {
    if (!bed_param) {
        return []
    }
    def bed_file = file(bed_param, checkIfExists: true)
    if (bed_file.isDirectory()) {
        error "${param_name} must be a BED file, not a directory: ${bed_param}"
    }
    return bed_file
}

def resolvePairedFastq(pattern, samplesheet_map, suffixes = [], check_if_exists = true) {
    channel
        .fromFilePairs(pattern, checkIfExists: check_if_exists)
        .map { pair_id, reads ->
            def sample_id = suffixes ? extractSampleId(pair_id, suffixes) : pair_id
            [ buildMeta(sample_id, samplesheet_map), reads ]
        }
}

def resolveInputFiles(pattern, samplesheet_map, suffixes, check_if_exists = true) {
    channel
        .fromPath(pattern, checkIfExists: check_if_exists)
        .map { file ->
            def sample_id = extractSampleId(file, suffixes)
            [ buildMeta(sample_id, samplesheet_map), file ]
        }
}

def resolveBamBai(pattern, samplesheet_map, suffixes = ['.bam'], check_if_exists = true) {
    channel
        .fromPath(pattern, checkIfExists: check_if_exists)
        .map { bam ->
            def sample_id = extractSampleId(bam, suffixes)
            def bai = file("${bam}.bai", checkIfExists: true)
            [ buildMeta(sample_id, samplesheet_map), bam, bai ]
        }
}

def runGitCommand(project_dir, List<String> git_args) {
    try {
        def cmd = ['git', '-C', project_dir.toString()] + git_args
        def pb = new ProcessBuilder(cmd)
        pb.redirectErrorStream(false)
        def proc = pb.start()
        def stdout = proc.inputStream.getText('UTF-8').trim()
        proc.errorStream.getText('UTF-8')
        def exit_code = proc.waitFor()
        return (exit_code == 0 && stdout) ? stdout : null
    } catch (Exception _ignored) {
        return null
    }
}

def resolvePipelineVersion(project_dir, manifest_version) {
    def git_tag          = runGitCommand(project_dir, ['describe', '--tags', '--exact-match'])
    def git_describe     = runGitCommand(project_dir, ['describe', '--tags', '--always', '--dirty'])
    def git_commit       = runGitCommand(project_dir, ['rev-parse', 'HEAD'])
    def git_short_commit = runGitCommand(project_dir, ['rev-parse', '--short', 'HEAD'])
    def git_branch       = runGitCommand(project_dir, ['rev-parse', '--abbrev-ref', 'HEAD'])
    def git_status       = runGitCommand(project_dir, ['status', '--porcelain'])
    def git_dirty        = git_status != null && !git_status.isEmpty()

    def resolved_manifest = manifest_version ?: 'unknown'
    def display_version   = git_tag ?: (git_describe ?: resolved_manifest)

    return [
        manifest_version : resolved_manifest,
        git_tag          : git_tag,
        git_describe     : git_describe,
        git_commit       : git_commit,
        git_short_commit : git_short_commit,
        git_branch       : git_branch,
        git_dirty        : git_dirty,
        display_version  : display_version
    ]
}

def sha256File(file_path) {
    if (!file_path) {
        return null
    }
    try {
        def f = file(file_path)
        if (!f.exists() || f.isDirectory()) {
            return null
        }
        def digest = java.security.MessageDigest.getInstance('SHA-256')
        digest.update(f.bytes)
        return digest.digest().collect { b -> String.format('%02x', b) }.join('')
    } catch (Exception _ignored) {
        return null
    }
}

def yamlQuote(val) {
    if (val == null) {
        return 'null'
    }
    def s = val.toString().replace('\\', '\\\\').replace('"', '\\"')
    return "\"${s}\""
}

def sanitizeForJson(obj) {
    if (obj instanceof Map) {
        def out = [:]
        obj.keySet().sort().each { k ->
            out[k.toString()] = sanitizeForJson(obj[k])
        }
        return out
    }
    if (obj instanceof Collection) {
        return obj.collect { item -> sanitizeForJson(item) }
    }
    if (obj instanceof Number || obj instanceof Boolean || obj == null) {
        return obj
    }
    return obj.toString()
}

def writePipelineProvenance(outdir, suffix, version_info, workflow_obj, params_map) {
    def info_dir = new File("${outdir}/pipeline_info")
    info_dir.mkdirs()

    def tracked_files = [
        samplesheet          : params_map.samplesheet,
        chrom_sizes          : params_map.chrom_sizes,
        canonical_chrom_bed  : params_map.canonical_chrom_bed,
        blacklist_bed        : params_map.blacklist_bed,
        ta_repeats_bed       : params_map.ta_repeats_bed,
        trimmomatic_adapters : params_map.trimmomatic_adapters,
        multiqc_config       : params_map.multiqc_config
    ]

    def checksum_lines = []
    tracked_files.each { label, path_val ->
        def hash = sha256File(path_val)
        checksum_lines << "  ${label}:"
        checksum_lines << "    path: ${yamlQuote(path_val)}"
        checksum_lines << "    sha256: ${yamlQuote(hash)}"
    }

    def provenance_yaml = """\
pipeline:
  name: ${yamlQuote(workflow_obj.manifest.name)}
  manifest_version: ${yamlQuote(version_info.manifest_version)}
  git_tag: ${yamlQuote(version_info.git_tag)}
  git_describe: ${yamlQuote(version_info.git_describe)}
  git_commit: ${yamlQuote(version_info.git_commit)}
  git_branch: ${yamlQuote(version_info.git_branch)}
  git_dirty: ${version_info.git_dirty}
execution:
  run_name: ${yamlQuote(workflow_obj.runName)}
  session_id: ${yamlQuote(workflow_obj.sessionId)}
  nextflow_version: ${yamlQuote(workflow_obj.nextflow.version)}
  nextflow_build: ${yamlQuote(workflow_obj.nextflow.build)}
  profile: ${yamlQuote(workflow_obj.profile)}
  container_engine: ${yamlQuote(workflow_obj.containerEngine)}
  launch_dir: ${yamlQuote(workflow_obj.launchDir)}
  project_dir: ${yamlQuote(workflow_obj.projectDir)}
  work_dir: ${yamlQuote(workflow_obj.workDir)}
  command_line: ${yamlQuote(workflow_obj.commandLine)}
  started_at: ${yamlQuote(workflow_obj.start)}
input_checksums_sha256:
${checksum_lines.join('\n')}
"""

    new File(info_dir, "pipeline_version_${suffix}.yml").setText(provenance_yaml, 'UTF-8')

    def safe_params = sanitizeForJson(params_map)
    def params_json = groovy.json.JsonOutput.prettyPrint(groovy.json.JsonOutput.toJson(safe_params)) + '\n'
    new File(info_dir, "params_${suffix}.json").setText(params_json, 'UTF-8')

    if (params_map.samplesheet) {
        def src_sheet = file(params_map.samplesheet)
        if (src_sheet.exists() && !src_sheet.isDirectory()) {
            new File(info_dir, "samplesheet_${suffix}.csv").setText(src_sheet.text, 'UTF-8')
        }
    }
}
