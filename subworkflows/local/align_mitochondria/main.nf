//
// Extract chrM reads and realign them to the normal and the shifted chrM references,
// then collect chrM coverage metrics (PARROT order, raredisease structure)
//

include { CONVERT_MT_BAM_TO_FASTQ                                  } from '../convert_mt_bam_to_fastq/main'
include { ALIGN_MT                                                 } from '../align_mt/main'
include { ALIGN_MT as ALIGN_MT_SHIFT                               } from '../align_mt/main'
include { MT_COLLECTWGSMETRICS                                     } from '../../../modules/local/mt_collectwgsmetrics/main'

workflow ALIGN_MITOCHONDRIA {
    take:
        ch_genome_bam_bai     // channel: [mandatory] [ val(meta), path(bam), path(bai) ]
        ch_genome_fasta       // channel: [mandatory] [ val(meta), path(fasta) ]
        ch_genome_fai         // channel: [mandatory] [ val(meta), path(fai) ]
        ch_genome_dict        // channel: [mandatory] [ val(meta), path(dict) ]
        ch_mt_fasta           // channel: [mandatory] [ val(meta), path(fasta) ]
        ch_mt_fai             // channel: [mandatory] [ val(meta), path(fai) ]
        ch_mt_dict            // channel: [mandatory] [ val(meta), path(dict) ]
        ch_mt_bwa_index       // channel: [mandatory] [ val(meta), path(index) ]
        ch_mtshift_fasta      // channel: [mandatory] [ val(meta), path(fasta) ]
        ch_mtshift_fai        // channel: [mandatory] [ val(meta), path(fai) ]
        ch_mtshift_dict       // channel: [mandatory] [ val(meta), path(dict) ]
        ch_mtshift_bwa_index  // channel: [mandatory] [ val(meta), path(index) ]

    main:
        ch_versions = Channel.empty()

        CONVERT_MT_BAM_TO_FASTQ ( ch_genome_bam_bai, ch_genome_fasta, ch_genome_fai, ch_genome_dict )
        ch_versions = ch_versions.mix(CONVERT_MT_BAM_TO_FASTQ.out.versions)

        ALIGN_MT (
            CONVERT_MT_BAM_TO_FASTQ.out.fastq,
            CONVERT_MT_BAM_TO_FASTQ.out.ubam,
            ch_mt_bwa_index,
            ch_mt_fasta,
            ch_mt_fai,
            ch_mt_dict
        )
        ch_versions = ch_versions.mix(ALIGN_MT.out.versions)

        ALIGN_MT_SHIFT (
            CONVERT_MT_BAM_TO_FASTQ.out.fastq,
            CONVERT_MT_BAM_TO_FASTQ.out.ubam,
            ch_mtshift_bwa_index,
            ch_mtshift_fasta,
            ch_mtshift_fai,
            ch_mtshift_dict
        )
        ch_versions = ch_versions.mix(ALIGN_MT_SHIFT.out.versions)

        // GATK CollectWgsMetrics / PARROT COLLECTWGSMETRICTS on the non-shifted chrM BAM
        MT_COLLECTWGSMETRICS ( ALIGN_MT.out.bam_bai, ch_mt_fasta, ch_mt_fai )
        ch_versions = ch_versions.mix(MT_COLLECTWGSMETRICS.out.versions.first())

    emit:
        mt_bam_bai       = ALIGN_MT.out.bam_bai                    // channel: [ val(meta), path(bam), path(bai) ]
        mtshift_bam_bai  = ALIGN_MT_SHIFT.out.bam_bai              // channel: [ val(meta), path(bam), path(bai) ]
        wgs_metrics      = MT_COLLECTWGSMETRICS.out.metrics        // channel: [ val(meta), path(metrics) ]
        theoretical_sensitivity = MT_COLLECTWGSMETRICS.out.theoretical_sensitivity // channel: [ val(meta), path(txt) ]
        markdup_metrics  = ALIGN_MT.out.markdup_metrics            // channel: [ val(meta), path(metrics) ]
        versions         = ch_versions                             // channel: [ path(versions.yml) ]
}
