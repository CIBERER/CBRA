//
// Call chrM SNVs/indels with Mutect2 (mitochondria mode) following PARROT / GATK best-practice order:
//   Mutect2 (normal + shifted) -> lift shifted calls back -> merge VCFs + merge stats
//   -> FilterMutectCalls + blacklist -> split multiallelics + PASS only -> Haplocheck
//   -> FilterMutectCalls (on the step-3 output) with contamination estimate + blacklist
//   -> split multiallelics (final)
// Same steps, order and arguments as GATK's MitochondriaPipeline / AlignAndCall WDL.
//

include { GATK4_MUTECT2                  as GATK4_MUTECT2_MT                          } from '../../../modules/nf-core/gatk4/mutect2/main'
include { GATK4_MUTECT2                  as GATK4_MUTECT2_MT_SHIFT                    } from '../../../modules/nf-core/gatk4/mutect2/main'
include { PICARD_LIFTOVERVCF             as PICARD_LIFTOVERVCF_MT                     } from '../../../modules/nf-core/picard/liftovervcf/main'
include { GATK4_MERGEVCFS                as GATK4_MERGEVCFS_MT                        } from '../../../modules/nf-core/gatk4/mergevcfs/main'
include { GATK4_MERGEMUTECTSTATS         as GATK4_MERGEMUTECTSTATS_MT                 } from '../../../modules/nf-core/gatk4/mergemutectstats/main'
include { GATK4_FILTERMUTECTCALLS        as GATK4_FILTERMUTECTCALLS_MT_INITIAL        } from '../../../modules/nf-core/gatk4/filtermutectcalls/main'
include { GATK4_FILTERMUTECTCALLS        as GATK4_FILTERMUTECTCALLS_MT_CONTAMINATION  } from '../../../modules/nf-core/gatk4/filtermutectcalls/main'
include { MT_BLACKLIST_FILTER            as MT_BLACKLIST_FILTER_INITIAL               } from '../../../modules/local/mt_blacklist_filter/main'
include { MT_BLACKLIST_FILTER            as MT_BLACKLIST_FILTER_CONTAMINATION         } from '../../../modules/local/mt_blacklist_filter/main'
include { GATK4_LEFTALIGNANDTRIMVARIANTS as GATK4_SPLITMULTIALLELICS_MT_INITIAL       } from '../../../modules/nf-core/gatk4/leftalignandtrimvariants/main'
include { GATK4_LEFTALIGNANDTRIMVARIANTS as GATK4_SPLITMULTIALLELICS_MT_FINAL         } from '../../../modules/nf-core/gatk4/leftalignandtrimvariants/main'
include { GATK4_SELECTVARIANTS           as GATK4_SELECTVARIANTS_MT_PASS              } from '../../../modules/nf-core/gatk4/selectvariants/main'
include { HAPLOCHECK                     as HAPLOCHECK_MT                             } from '../../../modules/nf-core/haplocheck/main'
include { HAPLOCHECK_CONTAMINATION                                                    } from '../../../modules/local/haplocheck_contamination/main'

workflow CALL_MT_SNVS {
    take:
        ch_mt_bam_bai         // channel: [mandatory] [ val(meta), path(bam), path(bai) ]
        ch_mtshift_bam_bai    // channel: [mandatory] [ val(meta), path(bam), path(bai) ]
        ch_mt_fasta           // channel: [mandatory] [ val(meta), path(fasta) ]
        ch_mt_fai             // channel: [mandatory] [ val(meta), path(fai) ]
        ch_mt_dict            // channel: [mandatory] [ val(meta), path(dict) ]
        ch_mt_intervals       // channel: [mandatory] [ path(intervals) ]
        ch_mtshift_fasta      // channel: [mandatory] [ val(meta), path(fasta) ]
        ch_mtshift_fai        // channel: [mandatory] [ val(meta), path(fai) ]
        ch_mtshift_dict       // channel: [mandatory] [ val(meta), path(dict) ]
        ch_mtshift_intervals  // channel: [mandatory] [ path(intervals) ]
        ch_mtshift_backchain  // channel: [mandatory] [ val(meta), path(chain) ]
        ch_blacklist          // channel: [optional]  [ path(bed) ]
        ch_blacklist_index    // channel: [optional]  [ path(idx) ]
        val_use_blacklist     // boolean: mask blacklisted sites (params.mt_blacklist given)

    main:
        ch_versions = Channel.empty()

        //
        // 1. Mutect2 on each reference, each restricted to its half of chrM
        //
        GATK4_MUTECT2_MT (
            ch_mt_bam_bai.combine(ch_mt_intervals),
            ch_mt_fasta, ch_mt_fai, ch_mt_dict,
            [], [], [], []
        )
        ch_versions = ch_versions.mix(GATK4_MUTECT2_MT.out.versions.first())

        GATK4_MUTECT2_MT_SHIFT (
            ch_mtshift_bam_bai.combine(ch_mtshift_intervals),
            ch_mtshift_fasta, ch_mtshift_fai, ch_mtshift_dict,
            [], [], [], []
        )
        ch_versions = ch_versions.mix(GATK4_MUTECT2_MT_SHIFT.out.versions.first())

        //
        // 2. Lift shifted calls back to chrM coordinates and merge with the normal calls
        //
        PICARD_LIFTOVERVCF_MT ( GATK4_MUTECT2_MT_SHIFT.out.vcf, ch_mt_dict, ch_mt_fasta, ch_mtshift_backchain )
        ch_versions = ch_versions.mix(PICARD_LIFTOVERVCF_MT.out.versions.first())

        ch_vcfs_to_merge = GATK4_MUTECT2_MT.out.vcf
            .join(PICARD_LIFTOVERVCF_MT.out.vcf_lifted, failOnMismatch: true, failOnDuplicate: true)
            .map { meta, vcf, vcf_lifted -> [ meta, [ vcf, vcf_lifted ] ] }

        GATK4_MERGEVCFS_MT ( ch_vcfs_to_merge, ch_mt_dict )
        ch_versions = ch_versions.mix(GATK4_MERGEVCFS_MT.out.versions.first())

        ch_stats_to_merge = GATK4_MUTECT2_MT.out.stats
            .join(GATK4_MUTECT2_MT_SHIFT.out.stats, failOnMismatch: true, failOnDuplicate: true)
            .map { meta, stats, stats_shift -> [ meta, [ stats, stats_shift ] ] }

        GATK4_MERGEMUTECTSTATS_MT ( ch_stats_to_merge )
        ch_versions = ch_versions.mix(GATK4_MERGEMUTECTSTATS_MT.out.versions.first())

        // [ meta, vcf, tbi, stats ] of the raw merged calls, input of the initial filtering
        ch_merged_vcf_stats = GATK4_MERGEVCFS_MT.out.vcf
            .join(GATK4_MERGEVCFS_MT.out.tbi, failOnMismatch: true, failOnDuplicate: true)
            .join(GATK4_MERGEMUTECTSTATS_MT.out.stats, failOnMismatch: true, failOnDuplicate: true)

        //
        // 3. Initial filtering (no contamination estimate yet) + blacklist mask
        //
        GATK4_FILTERMUTECTCALLS_MT_INITIAL (
            ch_merged_vcf_stats.map { meta, vcf, tbi, stats -> [ meta, vcf, tbi, stats, [], [], [], [] ] },
            ch_mt_fasta, ch_mt_fai, ch_mt_dict
        )
        ch_versions = ch_versions.mix(GATK4_FILTERMUTECTCALLS_MT_INITIAL.out.versions.first())

        ch_initial_filtered = GATK4_FILTERMUTECTCALLS_MT_INITIAL.out.vcf
            .join(GATK4_FILTERMUTECTCALLS_MT_INITIAL.out.tbi, failOnMismatch: true, failOnDuplicate: true)

        if (val_use_blacklist) {
            MT_BLACKLIST_FILTER_INITIAL ( ch_initial_filtered, ch_blacklist, ch_blacklist_index )
            ch_versions = ch_versions.mix(MT_BLACKLIST_FILTER_INITIAL.out.versions.first())
            ch_initial_filtered = MT_BLACKLIST_FILTER_INITIAL.out.vcf
                .join(MT_BLACKLIST_FILTER_INITIAL.out.tbi, failOnMismatch: true, failOnDuplicate: true)
        }

        //
        // 4. Split multiallelics and keep PASS only -> input for Haplocheck
        //
        GATK4_SPLITMULTIALLELICS_MT_INITIAL (
            ch_initial_filtered.map { meta, vcf, tbi -> [ meta, vcf, tbi, [] ] },
            ch_mt_fasta.map { _meta, fasta -> fasta },
            ch_mt_fai.map   { _meta, fai   -> fai   },
            ch_mt_dict.map  { _meta, dict  -> dict  }
        )
        ch_versions = ch_versions.mix(GATK4_SPLITMULTIALLELICS_MT_INITIAL.out.versions.first())

        GATK4_SELECTVARIANTS_MT_PASS (
            GATK4_SPLITMULTIALLELICS_MT_INITIAL.out.vcf
                .join(GATK4_SPLITMULTIALLELICS_MT_INITIAL.out.tbi, failOnMismatch: true, failOnDuplicate: true)
                .map { meta, vcf, tbi -> [ meta, vcf, tbi, [] ] }
        )
        ch_versions = ch_versions.mix(GATK4_SELECTVARIANTS_MT_PASS.out.versions.first())

        //
        // 5. Haplocheck -> contamination estimate (same rule as PARROT)
        //
        HAPLOCHECK_MT ( GATK4_SELECTVARIANTS_MT_PASS.out.vcf )
        ch_versions = ch_versions.mix(HAPLOCHECK_MT.out.versions.first())

        HAPLOCHECK_CONTAMINATION ( HAPLOCHECK_MT.out.txt )
        ch_versions = ch_versions.mix(HAPLOCHECK_CONTAMINATION.out.versions.first())

        ch_contamination = HAPLOCHECK_CONTAMINATION.out.estimate
            .map { meta, estimate_file -> [ meta, estimate_file.text.trim() ] }

        //
        // 6. Re-filter the initially filtered calls (output of step 3, as GATK's FilterContamination
        //    uses InitialFilter.filtered_vcf) with the merged stats and the contamination estimate,
        //    then apply the blacklist mask again
        //
        GATK4_FILTERMUTECTCALLS_MT_CONTAMINATION (
            ch_initial_filtered
                .join(GATK4_MERGEMUTECTSTATS_MT.out.stats, failOnMismatch: true, failOnDuplicate: true)
                .join(ch_contamination, failOnMismatch: true, failOnDuplicate: true)
                .map { meta, vcf, tbi, stats, estimate -> [ meta, vcf, tbi, stats, [], [], [], estimate ] },
            ch_mt_fasta, ch_mt_fai, ch_mt_dict
        )
        ch_versions = ch_versions.mix(GATK4_FILTERMUTECTCALLS_MT_CONTAMINATION.out.versions.first())

        ch_final_filtered = GATK4_FILTERMUTECTCALLS_MT_CONTAMINATION.out.vcf
            .join(GATK4_FILTERMUTECTCALLS_MT_CONTAMINATION.out.tbi, failOnMismatch: true, failOnDuplicate: true)

        if (val_use_blacklist) {
            MT_BLACKLIST_FILTER_CONTAMINATION ( ch_final_filtered, ch_blacklist, ch_blacklist_index )
            ch_versions = ch_versions.mix(MT_BLACKLIST_FILTER_CONTAMINATION.out.versions.first())
            ch_final_filtered = MT_BLACKLIST_FILTER_CONTAMINATION.out.vcf
                .join(MT_BLACKLIST_FILTER_CONTAMINATION.out.tbi, failOnMismatch: true, failOnDuplicate: true)
        }

        //
        // 7. Split multiallelics (all FILTER values kept) -> final chrM VCF
        //
        GATK4_SPLITMULTIALLELICS_MT_FINAL (
            ch_final_filtered.map { meta, vcf, tbi -> [ meta, vcf, tbi, [] ] },
            ch_mt_fasta.map { _meta, fasta -> fasta },
            ch_mt_fai.map   { _meta, fai   -> fai   },
            ch_mt_dict.map  { _meta, dict  -> dict  }
        )
        ch_versions = ch_versions.mix(GATK4_SPLITMULTIALLELICS_MT_FINAL.out.versions.first())

        ch_vcf_tbi = GATK4_SPLITMULTIALLELICS_MT_FINAL.out.vcf
            .join(GATK4_SPLITMULTIALLELICS_MT_FINAL.out.tbi, failOnMismatch: true, failOnDuplicate: true)

    emit:
        vcf                = ch_vcf_tbi                               // channel: [ val(meta), path(vcf), path(tbi) ]
        haplocheck         = HAPLOCHECK_MT.out.txt                    // channel: [ val(meta), path(txt) ]
        contamination      = HAPLOCHECK_CONTAMINATION.out.summary     // channel: [ val(meta), path(tsv) ]
        filtering_stats    = GATK4_FILTERMUTECTCALLS_MT_CONTAMINATION.out.stats // channel: [ val(meta), path(tsv) ]
        versions           = ch_versions                              // channel: [ path(versions.yml) ]
}
