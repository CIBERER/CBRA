# CBRA: Mitochondrial (chrM) variant calling and annotation

## Overview

With `--run_mitochondrial`, CBRA detects SNVs and small indels in the mitochondrial genome (chrM), measures chrM coverage, estimates contamination and annotates the variants. It follows [GATK's mitochondrial best practices](https://github.com/broadinstitute/gatk/tree/master/scripts/mitochondria_m2_wdl) (the same steps, order and arguments as GATK's `MitochondriaPipeline` WDL) and reproduces the mitochondrial workflow of [PARROT-FJD](https://github.com/TBLabFJD/PARROT-FJD), including its annotation. The code is organised as in [nf-core/raredisease](https://github.com/nf-core/raredisease).

The mitochondrial genome is circular, but the reference stores it as a line, cut inside the non-coding control region (D-loop). Reads that cross that cut align badly, so calls near both ends of the line are unreliable. The workflow therefore aligns and calls twice: on the normal chrM and on a copy of chrM **shifted by 8000 bases** (so the control region sits in the middle), and joins both:

- normal chrM: calls `chrM:576-16024` (everything except the control region)
- shifted chrM: calls the control region (`chrM:8025-9144` on the shifted copy = `chrM:16025-16569` + `chrM:1-575`), then lifts the calls back to normal coordinates

Variants are called with **Mutect2 in mitochondria mode**, which reports each variant's **heteroplasmy** (allele fraction, `AF`), from very low levels up to homoplasmic (AF ≈ 1).

### Steps

| # | Step | Tools |
|---|---|---|
| 1 | Build the chrM references from `--fasta`: chrM FASTA, index, dictionary, BWA index; shifted chrM (+8000 bases), shift-back chain; calling intervals | awk, samtools, Picard, GATK ShiftFasta, BWA |
| 2 | Extract the chrM reads from the sample BAM and convert them back to unaligned reads | GATK PrintReads, RevertSam, SamToFastq |
| 3 | Align to the normal and to the shifted chrM; merge with the unaligned reads, mark duplicates, sort, index | BWA-MEM, GATK MergeBamAlignment, Picard MarkDuplicates, SortSam, samtools |
| 4 | Coverage metrics | Picard CollectWgsMetrics |
| 5 | Call variants on each reference (its half of chrM) | GATK Mutect2 `--mitochondria-mode` |
| 6 | Lift the shifted calls back; merge the VCFs and the Mutect2 statistics | Picard LiftoverVcf, GATK MergeVcfs, MergeMutectStats |
| 7 | Initial filtering, then (optional) mask blacklisted sites | GATK FilterMutectCalls, VariantFiltration |
| 8 | Split multiallelic sites, keep PASS, estimate contamination | GATK LeftAlignAndTrimVariants, SelectVariants, Haplocheck |
| 9 | Filter again with the contamination estimate, then (optional) mask blacklisted sites | GATK FilterMutectCalls, VariantFiltration |
| 10 | Split multiallelic sites → final VCF | GATK LeftAlignAndTrimVariants |
| 11 | Per-base coverage over all of chrM | Picard CollectHsMetrics + stitching (as GATK `CoverageAtEveryBase`) |
| 12 | Annotation (optional, on by default): sample fields into INFO, VEP, report | awk, Ensembl VEP, R |

Step 12 can be skipped with `--skip_mt_annotation` (see [Annotation](#annotation)).

## Running it

The mitochondrial workflow is switched on with **`--run_mitochondrial`**. It works from:

- **BAM files** (the usual case): give the BAMs in the samplesheet and do **not** use `--mapping`:

  ```csv
  sample,bam,bai
  SAMPLE1,/path/to/SAMPLE1.bam,/path/to/SAMPLE1.bam.bai
  SAMPLE2,/path/to/SAMPLE2.bam,/path/to/SAMPLE2.bam.bai
  ```

- **FASTQ files**: with `--mapping`, it uses the BAMs produced by CBRA's mapping.

It can run on its own (only `--run_mitochondrial`) or together with the other CBRA steps (`--variant_calling`, `--annotation`, …). Each sample is processed separately.

Example:

```bash
nextflow run CIBERER/CBRA \
  -profile singularity \
  -params-file params.yaml \
  --input samplesheet.csv \
  --ngs_type wgs \
  --run_mitochondrial \
  --outdir results
```

with a `params.yaml` like:

```yaml
fasta: '/path/to/hg38.fa'
fai: '/path/to/hg38.fa.fai'
# optional
refdict: '/path/to/hg38.dict'
mt_blacklist: '/path/to/blacklist_sites.hg38.chrM.bed'
mt_blacklist_index: '/path/to/blacklist_sites.hg38.chrM.bed.idx'
# annotation (see below)
vep_cache_path: '/path/to/vep_cache'
vep_cache_version: 112
mt_annotation_dir: '/path/to/chrM_annotation/'
```

## Requirements

### Reference genome

| Parameter | Required | Notes |
|---|---|---|
| `--fasta` | yes | **Uncompressed** genome FASTA (`.fa` / `.fasta`), the same genome the BAMs were aligned to. A bgzipped FASTA (`.fa.gz`) does not work: GATK needs its `.gzi` index, which CBRA's GATK steps do not receive. |
| `--fai` | yes | `samtools faidx` index of that same FASTA. CBRA does not create it, and without it the chrM steps do not start. |
| `--refdict` | no | Sequence dictionary (`.dict`). Built from the FASTA if not given. |

The mitochondrial contig must be the standard human chrM (**rCRS, 16,569 bp**, as in GRCh38/hg38). The workflow checks this and stops with a clear message otherwise, because GATK's calling intervals and the shift are defined on rCRS.

To make an uncompressed copy of a bgzipped reference (in a folder of your own):

```bash
zcat hg38.fa.gz > hg38.fa
samtools faidx hg38.fa
```

### BAM files

- coordinate-sorted and indexed
- with read groups that include a sample name (`@RG ... SM:`), which Mutect2 needs
- aligned to the same genome as `--fasta`
- paired-end reads (the workflow was tested with paired-end WES data)

Check them with:

```bash
samtools view -H SAMPLE1.bam | grep '^@RG'                 # read groups with SM:
samtools idxstats SAMPLE1.bam | grep -w -E 'chrM|MT'        # name of the chrM contig and its reads
```

If the contig is called `MT` instead of `chrM`, add `--mito_name MT`.

**WES**: chrM is not targeted in exomes, so its reads are off-target and coverage is much lower than in WGS (see `metrics/*.wgs_metrics.txt`). Off-target reads can also include NUMTs (copies of mtDNA in the nuclear genome), which can look like low-level heteroplasmy or contamination.

### Blacklist (optional)

GATK's best practices mask a short list of chrM positions that produce recurrent false calls (mainly the poly-C stretch around 302–316). Variants there stay in the VCF but get `blacklisted_site` in FILTER, so they are no longer PASS. In CBRA the blacklist is **optional**: without it the workflow runs the same and prints a warning, and those sites are not flagged.

The blacklist is part of the Broad Institute's public hg38 resource bundle (`gs://gcp-public-data--broad-references/hg38/v0/chrM/`), file `blacklist_sites.hg38.chrM.bed` and its index `blacklist_sites.hg38.chrM.bed.idx`. They can be downloaded with `gsutil` or over HTTPS:

```bash
wget https://storage.googleapis.com/gcp-public-data--broad-references/hg38/v0/chrM/blacklist_sites.hg38.chrM.bed
wget https://storage.googleapis.com/gcp-public-data--broad-references/hg38/v0/chrM/blacklist_sites.hg38.chrM.bed.idx
```

and given with `--mt_blacklist` (and `--mt_blacklist_index`; if the index is not given, it is built inside the work folder).

## Parameters

| Parameter | Default | Description |
|---|---|---|
| `--run_mitochondrial` | `false` | Run the mitochondrial workflow |
| `--mito_name` | `chrM` | Name of the mitochondrial contig in the FASTA and BAMs (`chrM` or `MT`) |
| `--mt_fasta` | none | Optional chrM-only FASTA; otherwise chrM is extracted from `--fasta` |
| `--mt_blacklist` | none | Optional BED of blacklisted chrM sites |
| `--mt_blacklist_index` | none | Optional `.idx` of the blacklist |
| `--skip_mt_annotation` | `false` | Do not annotate (VCF, metrics and contamination only) |
| `--mt_annotation_dir` | none | Folder with the chrM annotation databases (see [Annotation](#annotation)) |
| `--vep_cache_path` | none | VEP cache folder; if not given, CBRA downloads the cache (shared with `--annotation`) |
| `--vep_cache_version` | `113` | VEP cache version; must match the cache in `--vep_cache_path` (e.g. `112` for a `112_GRCh38` cache). The chrM VEP step uses Ensembl's VEP image of the same release. |
| `--refseq_cache` | `true` | Use the RefSeq cache (`--refseq`) |

## Annotation

Unless `--skip_mt_annotation` is given, the final chrM VCF is annotated as in PARROT-FJD, in three steps:

1. **Sample fields into INFO** (`MT_FORMAT2INFO`): the sample's read counts (`AD` → `AD_REF`, `AD_ALT`), allele fraction (`AF`) and `FILTER` are copied into INFO, so VEP can report them.
2. **VEP** (`MT_VEP`): Ensembl VEP (official image `ensemblorg/ensembl-vep:release_<vep_cache_version>.0`) with PARROT's options: `--refseq` (with `--refseq_cache`), `--distance 0`, `--use_transcript_ref`, `--appris --canonical --ccds --check_existing --numbers --hgvs --biotype --regulatory --symbol --protein --sift p --polyphen p --allele_number --variant_class --pubmed --tsl --uniprot`, plus the plugins and databases below that are given.
3. **Report** (`MT_POSTVEP`): one row per variant, transcript and MITOMAP gene locus, with the sample fields, VEP consequences, chrM databases, predictors and gene information. Genes are matched by **MITOMAP gene locus** (e.g. `MT-TL1`) rather than VEP's gene symbol. GT is set from the allele fraction (`AF ≥ 0.95` → `1/1`, otherwise `0/1`). No population-frequency filter is applied, so common (haplogroup) variants are kept. The report has the same 103 columns as PARROT's.

### chrM databases (`--mt_annotation_dir`)

The folder is searched for these files (each with its `.tbi` index next to it). Any file not found is skipped and its columns are left empty.

| File | Annotation |
|---|---|
| `polymorphisms.vcf.gz` | [MITOMAP](https://www.mitomap.org) GenBank frequencies (AC, AF) |
| `disease.vcf.gz` | MITOMAP disease, disease status and amino-acid change |
| `GenomeLoci_Mitomap_linearized.bed.gz` | MITOMAP gene/locus of each position |
| `mitotip_vep.vcf.gz` | MitoTIP scores for tRNA variants (MITOMAP) |
| `gnomad.genomes.v3.1.sites.chrM.vcf.bgz` | [gnomAD v3.1](https://gnomad.broadinstitute.org) chrM: haplogroup-defining variants |
| `gnomad.genomes.v3.1.sites.chrM.reduced_annotations.vcf.gz` | gnomAD v3.1 chrM: hom/het counts and frequencies, maximum observed heteroplasmy, FILTER |
| `MitImpact_db_3.1.3.vcf.gz` | [MitImpact](https://mitimpact.css-mendel.it) 3.1.3: ~40 pathogenicity predictors (APOGEE, PolyPhen2, SIFT, CADD, AlphaMissense, …), HelixMTdb and ToMMo frequencies |
| `t-APOGEE_2024.0.1.vcf.gz` | t-APOGEE pathogenicity for tRNA variants |

These files are not distributed with CBRA. They are obtained from each resource and converted to bgzipped, tabix-indexed VCF/BED files.

### VEP plugins and other databases (optional)

The same parameters used for CBRA's nuclear annotation configs are read, if set: `plugins_dir` (VEP plugin code; needed if any plugin is used), `dbscSNV`, `loFtool`, `exACpLI`, `dbNSFP`, `maxEntScan`, `CADD_SNVS` + `CADD_INDELS`, `kaviar`, `cCRS_DB`, `dENOVO_DB`, `clinvar`, `cSVS`, `mutscore`, `maf_FJD_COHORT`, `spliceAI_SNV`, `spliceAI_INDEL`, `revel`. Gene files for the report: `dbNSFP_gene`, `omim`, `region_dict`, `domino`, `tissue_expression`, `gene_panels`. Each `.gz` database needs its `.tbi` next to it.

All annotation files are staged into the task folders and passed to VEP by file name, so they can be anywhere the pipeline can read. At the start of the run the log reports what was found, e.g.:

```
Mitochondrial annotation: 8 of 8 chrM databases found; 6 VEP plugins, 18 custom databases.
```

### Without local annotation files

If no `--vep_cache_path` is given, CBRA downloads the VEP cache for `--vep_cache_version` (tens of GB; once per run unless the downloaded cache is reused with `--vep_cache_path`). Without chrM databases or plugins, the report is still produced with the same columns: VEP's own annotation is filled in and the database columns stay empty; the gene locus falls back to VEP's gene symbol.

### Skipping the annotation

```bash
--run_mitochondrial --skip_mt_annotation
```

produces the VCF, metrics and contamination results without annotation, and does not need (or download) a VEP cache.

## Output

All under `--outdir`:

```
mitochondria/
├── alignment/
│   ├── <sample>.chrM.sorted.bam            chrM reads realigned to the chrM reference (duplicates marked)
│   └── <sample>.chrM.sorted.bam.bai
├── vcf/
│   ├── <sample>.chrM.final.vcf.gz          final chrM variants (all FILTER values kept; multiallelics split)
│   └── <sample>.chrM.final.vcf.gz.tbi
├── haplocheck/
│   ├── <sample>.chrM.haplocheck.raw.txt    Haplocheck result
│   ├── <sample>.chrM.haplocheck.html       Haplocheck report
│   └── <sample>.chrM.haplocheck_summary.tsv   contamination status, major/minor haplogroups, heteroplasmy levels, estimate used for filtering
├── metrics/
│   ├── <sample>.chrM.wgs_metrics.txt                     chrM coverage (Picard CollectWgsMetrics)
│   ├── <sample>.chrM.theoretical_sensitivity.txt         theoretical sensitivity (CollectWgsMetrics)
│   ├── <sample>.chrM.per_base_coverage.tsv               coverage at every chrM position, 1-16569
│   ├── <sample>.chrM.dedupped.MarkDuplicates.metrics.txt duplicate metrics
│   └── <sample>.chrM.contamination_mutect_filtered.vcf.gz.filteringStats.tsv   Mutect2 filtering statistics
└── annotation/
    └── <sample>.hg38.CHRM.SNV.INDEL.annotated.tsv        annotated report (unless --skip_mt_annotation)

reference_files/mitochondria/              chrM references built by the workflow (named after --fasta, e.g. hg38_mt.*)
├── <genome>_mt.fa / .fa.fai / .dict       chrM FASTA, index, dictionary
├── <genome>_mt_shift.fasta / .fasta.fai / .dict   chrM shifted by 8000 bases
├── <genome>_mt_shift.back_chain           chain to lift calls from shifted to normal coordinates
├── <genome>_mt.mt.intervals / .mt_shifted.intervals                              calling intervals
├── <genome>_mt.non_control_region.interval_list / .control_region_shifted.interval_list   same, as Picard interval lists
├── bwa/                                    BWA index of the chrM FASTA
└── shifted/bwa/                            BWA index of the shifted chrM FASTA
```

### The final VCF

- `FILTER`: `PASS`, or the reasons a variant was filtered (e.g. `weak_evidence`, `strand_bias`, `contamination`, `blacklisted_site`). Filtered variants are kept in the file.
- `FORMAT/AF`: allele fraction (heteroplasmy level) of the variant in the sample; `FORMAT/AD`: reads supporting reference and alternative; `FORMAT/DP`: depth.
- Multiallelic sites are split into one line per alternative allele.

### Contamination

Haplocheck looks for a second mitochondrial haplogroup in the sample. If it reports contamination, its estimate is passed to the second FilterMutectCalls round, which then flags variants whose allele fraction could be explained by the contamination (`contamination` in FILTER). Low estimates (around 1% or below), especially in WES, can also come from NUMTs or background noise; compare with other samples of the same batch before acting on them.

## Validation

On a WES sample processed with both pipelines, CBRA's mitochondrial workflow reproduced PARROT-FJD exactly: the same 220 variants with identical FILTER values and allele fractions, and an identical annotation report (321 rows, 103 columns, all values equal).
