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
        error "params.chrom_sizes must be set when params.run_homer_ucsc_bw = true."
    }
    return file(chrom_sizes_param, checkIfExists: true)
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