//
// Align chrM reads to one chrM reference (called twice: normal and shifted)
// (PARROT: BWA_CHRM -> MERGEBAMALIGNMENT_CHRM -> MARKDUPLICATES_CHRM -> SORTSAM_CHRM)
//

include { BWA_MEM                 as BWA_MEM_MT                 } from '../../../modules/nf-core/bwa/mem/main'
include { GATK4_MERGEBAMALIGNMENT as GATK4_MERGEBAMALIGNMENT_MT } from '../../../modules/nf-core/gatk4/mergebamalignment/main'
include { PICARD_MARKDUPLICATES   as PICARD_MARKDUPLICATES_MT   } from '../../../modules/nf-core/picard/markduplicates/main'
include { PICARD_SORTSAM          as PICARD_SORTSAM_MT          } from '../../../modules/nf-core/picard/sortsam/main'
include { SAMTOOLS_INDEX          as SAMTOOLS_INDEX_MT          } from '../../../modules/nf-core/samtools/index/main'

workflow ALIGN_MT {
    take:
        ch_fastq     // channel: [mandatory] [ val(meta), [ path(reads) ] ]
        ch_ubam      // channel: [mandatory] [ val(meta), path(bam) ]  unmapped, queryname-sorted
        ch_bwa_index // channel: [mandatory] [ val(meta), path(index) ]
        ch_fasta     // channel: [mandatory] [ val(meta), path(fasta) ]
        ch_fai       // channel: [mandatory] [ val(meta), path(fai) ]
        ch_dict      // channel: [mandatory] [ val(meta), path(dict) ]

    main:
        ch_versions = Channel.empty()

        // sort_bam = false: MergeBamAlignment works from the unsorted aligner output
        BWA_MEM_MT ( ch_fastq, ch_bwa_index, ch_fasta, false )
        ch_versions = ch_versions.mix(BWA_MEM_MT.out.versions.first())

        // Restores read groups / original tags from the unmapped BAM
        GATK4_MERGEBAMALIGNMENT_MT (
            BWA_MEM_MT.out.bam.join(ch_ubam, failOnMismatch: true, failOnDuplicate: true),
            ch_fasta,
            ch_dict
        )
        ch_versions = ch_versions.mix(GATK4_MERGEBAMALIGNMENT_MT.out.versions.first())

        PICARD_MARKDUPLICATES_MT ( GATK4_MERGEBAMALIGNMENT_MT.out.bam, ch_fasta, ch_fai )
        ch_versions = ch_versions.mix(PICARD_MARKDUPLICATES_MT.out.versions.first())

        PICARD_SORTSAM_MT ( PICARD_MARKDUPLICATES_MT.out.bam, 'coordinate' )
        ch_versions = ch_versions.mix(PICARD_SORTSAM_MT.out.versions.first())

        SAMTOOLS_INDEX_MT ( PICARD_SORTSAM_MT.out.bam )
        ch_versions = ch_versions.mix(SAMTOOLS_INDEX_MT.out.versions.first())

        ch_bam_bai = PICARD_SORTSAM_MT.out.bam
            .join(SAMTOOLS_INDEX_MT.out.bai, failOnMismatch: true, failOnDuplicate: true)

    emit:
        bam_bai          = ch_bam_bai                           // channel: [ val(meta), path(bam), path(bai) ]
        markdup_metrics  = PICARD_MARKDUPLICATES_MT.out.metrics // channel: [ val(meta), path(metrics) ]
        versions         = ch_versions                          // channel: [ path(versions.yml) ]
}
