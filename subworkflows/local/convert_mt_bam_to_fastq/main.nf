//
// Extract chrM reads from the genome BAM and turn them back into unmapped BAM + FASTQ
// (PARROT: PRINTREADS_CHRM -> REVERTSAM -> SAMTOFASTQ)
//

include { GATK4_PRINTREADS as GATK4_PRINTREADS_MT } from '../../../modules/nf-core/gatk4/printreads/main'
include { GATK4_REVERTSAM  as GATK4_REVERTSAM_MT  } from '../../../modules/nf-core/gatk4/revertsam/main'
include { GATK4_SAMTOFASTQ as GATK4_SAMTOFASTQ_MT } from '../../../modules/nf-core/gatk4/samtofastq/main'

workflow CONVERT_MT_BAM_TO_FASTQ {
    take:
        ch_bam_bai      // channel: [mandatory] [ val(meta), path(bam), path(bai) ]
        ch_genome_fasta // channel: [mandatory] [ val(meta), path(fasta) ]
        ch_genome_fai   // channel: [mandatory] [ val(meta), path(fai) ]
        ch_genome_dict  // channel: [mandatory] [ val(meta), path(dict) ]

    main:
        ch_versions = Channel.empty()

        // Outputs a BAM containing only chrM reads (and their mates)
        GATK4_PRINTREADS_MT ( ch_bam_bai, ch_genome_fasta, ch_genome_fai, ch_genome_dict )
        ch_versions = ch_versions.mix(GATK4_PRINTREADS_MT.out.versions.first())

        // Removes alignment information -> queryname-sorted unmapped BAM
        GATK4_REVERTSAM_MT ( GATK4_PRINTREADS_MT.out.bam )
        ch_versions = ch_versions.mix(GATK4_REVERTSAM_MT.out.versions.first())

        // Unmapped BAM -> FASTQ (R1/R2)
        GATK4_SAMTOFASTQ_MT ( GATK4_REVERTSAM_MT.out.bam )
        ch_versions = ch_versions.mix(GATK4_SAMTOFASTQ_MT.out.versions.first())

    emit:
        fastq    = GATK4_SAMTOFASTQ_MT.out.fastq // channel: [ val(meta), [ path(fastq) ] ]
        ubam     = GATK4_REVERTSAM_MT.out.bam    // channel: [ val(meta), path(bam) ]
        versions = ch_versions                   // channel: [ path(versions.yml) ]
}
