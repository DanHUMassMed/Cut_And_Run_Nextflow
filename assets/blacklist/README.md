# Bundled Region-Filter BED Assets

Gzip-compressed (`pigz -9`) genomic region BED files for optional filtering in Step 05 (`SAMTOOLS_MAPQ_FILTER`). `samtools view -L` (htslib >= 1.3; pinned to 1.25 in this pipeline) reads `.bed.gz` files natively without runtime decompression.

## Available Files

- **ENCODE v2 Blacklists** (`params.blacklist_bed`, excluded):
  - `ce10-blacklist.v2.bed.gz`
  - `ce11-blacklist.v2.bed.gz`
  - `dm3-blacklist.v2.bed.gz`
  - `dm6-blacklist.v2.bed.gz`
  - `hg19-blacklist.v2.bed.gz`
  - `hg38-blacklist.v2.bed.gz`
  - `mm10-blacklist.v2.bed.gz`
- **Canonical Chromosomes** (`params.canonical_chrom_bed`, retained):
  - `hg19.canonical.chrom.bed.gz`
  - `hg38.canonical.chrom.bed.gz`
  - `mm9.canonical.chrom.bed.gz`
  - `mm10.canonical.chrom.bed.gz`
- **TA-Repeat Regions** (`params.ta_repeats_bed`, excluded):
  - `hg19_TA_repeat.bed.gz`
  - `hg38_TA_repeat.bed.gz`
  - `mm9_TA_repeat.bed.gz`
  - `mm10_TA_repeat.bed.gz`

## Usage in `config/experiment.config`

All three parameters default to `null` in `nextflow.config` so a genome-specific filter is never applied by accident. Enable the files matching your alignment genome:

```groovy
params {
    canonical_chrom_bed = "${projectDir}/assets/blacklist/hg19.canonical.chrom.bed.gz"
    blacklist_bed       = "${projectDir}/assets/blacklist/hg19-blacklist.v2.bed.gz"
    ta_repeats_bed      = "${projectDir}/assets/blacklist/hg19_TA_repeat.bed.gz"
}
```
