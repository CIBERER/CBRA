//
// Build every chrM reference file the mitochondrial workflow needs, from the genome FASTA
// (raredisease PREPARE_REFERENCES, MT part). PARROT expects these files pre-built; here
// they are computed on the fly (a 16.5 kb contig takes seconds), unless --mt_fasta is given.
//

include { EXTRACT_MT_FASTA                                                        } from '../../../modules/local/extract_mt_fasta/main'
include { SAMTOOLS_FAIDX as SAMTOOLS_FAIDX_MT                                      } from '../../../modules/nf-core/samtools/faidx/main'
include { PICARD_CREATESEQUENCEDICTIONARY as PICARD_CREATESEQUENCEDICTIONARY_MT   } from '../../../modules/nf-core/picard/createsequencedictionary/main'
include { GATK4_SHIFTFASTA as GATK4_SHIFTFASTA_MT                                  } from '../../../modules/nf-core/gatk4/shiftfasta/main'
include { BWA_INDEX as BWA_INDEX_MT                                                } from '../../../modules/nf-core/bwa/index/main'
include { BWA_INDEX as BWA_INDEX_MT_SHIFT                                          } from '../../../modules/nf-core/bwa/index/main'
include { MT_CALLING_INTERVALS                                                    } from '../../../modules/local/mt_calling_intervals/main'

workflow PREPARE_MT_REFERENCES {
    take:
        ch_genome_fasta // channel: [mandatory] [ val(meta), path(fasta) ]
        ch_genome_fai   // channel: [mandatory] [ val(meta), path(fai) ]
        val_mt_fasta    // string:  [optional]  path to a chrM-only FASTA (params.mt_fasta)

    main:
        ch_versions = Channel.empty()

        // chrM FASTA: user-provided or extracted from the genome FASTA (params.mito_name)
        if (val_mt_fasta) {
            ch_mt_fasta = Channel.fromPath(val_mt_fasta, checkIfExists: true)
                .map { fasta -> [ [id: fasta.baseName], fasta ] }
                .collect()
        } else {
            // read-only: the genome FASTA is only read, no index is used or created
            EXTRACT_MT_FASTA ( ch_genome_fasta, params.mito_name )
            // meta.id must equal the FASTA basename so that the .dict created below sits next to it
            ch_mt_fasta = EXTRACT_MT_FASTA.out.fa
                .map { _meta, fasta -> [ [id: fasta.baseName], fasta ] }
                .collect()
            ch_versions = ch_versions.mix(EXTRACT_MT_FASTA.out.versions)
        }

        SAMTOOLS_FAIDX_MT ( ch_mt_fasta, [[:], []] )
        ch_mt_fai = SAMTOOLS_FAIDX_MT.out.fai.collect()
        ch_versions = ch_versions.mix(SAMTOOLS_FAIDX_MT.out.versions)

        PICARD_CREATESEQUENCEDICTIONARY_MT ( ch_mt_fasta )
        ch_mt_dict = PICARD_CREATESEQUENCEDICTIONARY_MT.out.reference_dict.collect()
        ch_versions = ch_versions.mix(PICARD_CREATESEQUENCEDICTIONARY_MT.out.versions)

        BWA_INDEX_MT ( ch_mt_fasta )
        ch_mt_bwa_index = BWA_INDEX_MT.out.index.collect()
        ch_versions = ch_versions.mix(BWA_INDEX_MT.out.versions)

        // Shifted chrM (control region moved to the middle) and shift-back chain
        GATK4_SHIFTFASTA_MT ( ch_mt_fasta, ch_mt_fai, ch_mt_dict )
        ch_versions = ch_versions.mix(GATK4_SHIFTFASTA_MT.out.versions)

        ch_mtshift_fasta     = GATK4_SHIFTFASTA_MT.out.shift_fa.collect()
        ch_mtshift_fai       = GATK4_SHIFTFASTA_MT.out.shift_fai.collect()
        ch_mtshift_dict      = GATK4_SHIFTFASTA_MT.out.dict.collect()
        ch_mtshift_backchain = GATK4_SHIFTFASTA_MT.out.shift_back_chain.collect()

        // GATK best-practice calling intervals (as PARROT): non-control region on the normal
        // chrM (576-16024), control region on the shifted chrM; checks chrM is rCRS (16569 bp)
        MT_CALLING_INTERVALS ( ch_mt_fai, ch_mt_dict, ch_mtshift_dict )
        ch_versions = ch_versions.mix(MT_CALLING_INTERVALS.out.versions)

        ch_mt_intervals      = MT_CALLING_INTERVALS.out.intervals.map { _meta, file -> file }
        ch_mtshift_intervals = MT_CALLING_INTERVALS.out.shift_intervals.map { _meta, file -> file }
        ch_mt_non_control_interval_list     = MT_CALLING_INTERVALS.out.non_control_interval_list.map { _meta, file -> file }
        ch_mtshift_control_interval_list    = MT_CALLING_INTERVALS.out.control_shifted_interval_list.map { _meta, file -> file }

        BWA_INDEX_MT_SHIFT ( ch_mtshift_fasta )
        ch_mtshift_bwa_index = BWA_INDEX_MT_SHIFT.out.index.collect()
        ch_versions = ch_versions.mix(BWA_INDEX_MT_SHIFT.out.versions)

    emit:
        mt_fasta           = ch_mt_fasta           // channel: [ val(meta), path(fasta) ]
        mt_fai             = ch_mt_fai             // channel: [ val(meta), path(fai) ]
        mt_dict            = ch_mt_dict            // channel: [ val(meta), path(dict) ]
        mt_bwa_index       = ch_mt_bwa_index       // channel: [ val(meta), path(index) ]
        mt_intervals       = ch_mt_intervals       // channel: [ path(intervals) ]
        mtshift_fasta      = ch_mtshift_fasta      // channel: [ val(meta), path(fasta) ]
        mtshift_fai        = ch_mtshift_fai        // channel: [ val(meta), path(fai) ]
        mtshift_dict       = ch_mtshift_dict       // channel: [ val(meta), path(dict) ]
        mtshift_bwa_index  = ch_mtshift_bwa_index  // channel: [ val(meta), path(index) ]
        mtshift_backchain  = ch_mtshift_backchain  // channel: [ val(meta), path(chain) ]
        mtshift_intervals  = ch_mtshift_intervals  // channel: [ path(intervals) ]
        mt_non_control_interval_list  = ch_mt_non_control_interval_list   // channel: [ path(interval_list) ]
        mtshift_control_interval_list = ch_mtshift_control_interval_list  // channel: [ path(interval_list) ]
        versions           = ch_versions           // channel: [ path(versions.yml) ]
}
