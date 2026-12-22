//
// Mitochondrial (chrM) SNV/indel calling: the single entry point used from workflows/snvs.nf
//   PREPARE_MT_REFERENCES -> ALIGN_MITOCHONDRIA -> CALL_MT_SNVS
//

include { PREPARE_MT_REFERENCES } from '../prepare_mt_references/main'
include { ALIGN_MITOCHONDRIA    } from '../align_mitochondria/main'
include { CALL_MT_SNVS          } from '../call_mt_snvs/main'
include { MT_COVERAGE_AT_EVERY_BASE } from '../../../modules/local/mt_coverage_at_every_base/main'
include { ANNOTATE_MT_SNVS      } from '../annotate_mt_snvs/main'

workflow MITOCHONDRIAL_VCF {
    take:
        ch_bam_bai             // channel: [mandatory] [ val(meta), path(bam), path(bai) ]  genome BAM
        ch_fasta               // channel: [mandatory] [ val(meta), path(fasta) ]          genome FASTA
        ch_fai                 // channel: [mandatory] [ val(meta), path(fai) ]
        ch_refdict             // channel: [mandatory] [ val(meta), path(dict) ]
        val_mt_fasta           // string:  [optional]  params.mt_fasta
        val_mt_blacklist       // string:  [optional]  params.mt_blacklist
        val_mt_blacklist_index // string:  [optional]  params.mt_blacklist_index
        ch_vep_cache           // channel: [optional]  [ path(cache) ]  VEP cache (empty when params.skip_mt_annotation)

    main:
        ch_versions = Channel.empty()

        PREPARE_MT_REFERENCES ( ch_fasta, ch_fai, val_mt_fasta )
        ch_versions = ch_versions.mix(PREPARE_MT_REFERENCES.out.versions)

        ALIGN_MITOCHONDRIA (
            ch_bam_bai,
            ch_fasta,
            ch_fai,
            ch_refdict,
            PREPARE_MT_REFERENCES.out.mt_fasta,
            PREPARE_MT_REFERENCES.out.mt_fai,
            PREPARE_MT_REFERENCES.out.mt_dict,
            PREPARE_MT_REFERENCES.out.mt_bwa_index,
            PREPARE_MT_REFERENCES.out.mtshift_fasta,
            PREPARE_MT_REFERENCES.out.mtshift_fai,
            PREPARE_MT_REFERENCES.out.mtshift_dict,
            PREPARE_MT_REFERENCES.out.mtshift_bwa_index
        )
        ch_versions = ch_versions.mix(ALIGN_MITOCHONDRIA.out.versions)

        ch_blacklist       = val_mt_blacklist       ? Channel.fromPath(val_mt_blacklist, checkIfExists: true).collect()       : Channel.value([])
        ch_blacklist_index = val_mt_blacklist_index ? Channel.fromPath(val_mt_blacklist_index, checkIfExists: true).collect() : Channel.value([])

        CALL_MT_SNVS (
            ALIGN_MITOCHONDRIA.out.mt_bam_bai,
            ALIGN_MITOCHONDRIA.out.mtshift_bam_bai,
            PREPARE_MT_REFERENCES.out.mt_fasta,
            PREPARE_MT_REFERENCES.out.mt_fai,
            PREPARE_MT_REFERENCES.out.mt_dict,
            PREPARE_MT_REFERENCES.out.mt_intervals,
            PREPARE_MT_REFERENCES.out.mtshift_fasta,
            PREPARE_MT_REFERENCES.out.mtshift_fai,
            PREPARE_MT_REFERENCES.out.mtshift_dict,
            PREPARE_MT_REFERENCES.out.mtshift_intervals,
            PREPARE_MT_REFERENCES.out.mtshift_backchain,
            ch_blacklist,
            ch_blacklist_index,
            val_mt_blacklist ? true : false
        )
        ch_versions = ch_versions.mix(CALL_MT_SNVS.out.versions)

        // GATK CoverageAtEveryBase: per-base coverage over all of chrM
        MT_COVERAGE_AT_EVERY_BASE (
            ALIGN_MITOCHONDRIA.out.mt_bam_bai
                .join(ALIGN_MITOCHONDRIA.out.mtshift_bam_bai, failOnMismatch: true, failOnDuplicate: true),
            PREPARE_MT_REFERENCES.out.mt_fasta,
            PREPARE_MT_REFERENCES.out.mt_fai,
            PREPARE_MT_REFERENCES.out.mt_dict,
            PREPARE_MT_REFERENCES.out.mtshift_fasta,
            PREPARE_MT_REFERENCES.out.mtshift_fai,
            PREPARE_MT_REFERENCES.out.mtshift_dict,
            PREPARE_MT_REFERENCES.out.mt_non_control_interval_list,
            PREPARE_MT_REFERENCES.out.mtshift_control_interval_list
        )
        ch_versions = ch_versions.mix(MT_COVERAGE_AT_EVERY_BASE.out.versions.first())

        // Annotation as PARROT (FORMAT2INFO -> VEP -> report), unless --skip_mt_annotation
        ch_annotation = Channel.empty()
        if (!params.skip_mt_annotation) {
            ANNOTATE_MT_SNVS (
                CALL_MT_SNVS.out.vcf,
                PREPARE_MT_REFERENCES.out.mt_fasta,
                PREPARE_MT_REFERENCES.out.mt_fai,
                ch_vep_cache
            )
            ch_versions = ch_versions.mix(ANNOTATE_MT_SNVS.out.versions)
            ch_annotation = ANNOTATE_MT_SNVS.out.tsv
        }

    emit:
        vcf             = CALL_MT_SNVS.out.vcf                 // channel: [ val(meta), path(vcf), path(tbi) ]
        mt_bam_bai      = ALIGN_MITOCHONDRIA.out.mt_bam_bai    // channel: [ val(meta), path(bam), path(bai) ]
        wgs_metrics     = ALIGN_MITOCHONDRIA.out.wgs_metrics   // channel: [ val(meta), path(metrics) ]
        theoretical_sensitivity = ALIGN_MITOCHONDRIA.out.theoretical_sensitivity // channel: [ val(meta), path(txt) ]
        per_base_coverage = MT_COVERAGE_AT_EVERY_BASE.out.table // channel: [ val(meta), path(tsv) ]
        annotation      = ch_annotation                         // channel: [ val(meta), path(tsv) ]
        markdup_metrics = ALIGN_MITOCHONDRIA.out.markdup_metrics // channel: [ val(meta), path(metrics) ]
        haplocheck      = CALL_MT_SNVS.out.haplocheck          // channel: [ val(meta), path(txt) ]
        contamination   = CALL_MT_SNVS.out.contamination       // channel: [ val(meta), path(tsv) ]
        versions        = ch_versions                          // channel: [ path(versions.yml) ]
}
