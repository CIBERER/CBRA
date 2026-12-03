// EXAMPLE ONLY - new CBRA subworkflow.
// BaseSpace replacement for INPUT_CHECK when --basespace_project is used.
//
// emits:
//   reads           [ meta, [R1, R2] ]   same shape as INPUT_CHECK.out.reads
//   samples2analyce path                 samples to REPORT (use as CNV samples2analyce + SNV filter)
//   samplesheet     path                 sample,fastq_1,fastq_2 CSV pointing to the published fastqs
//                                        (record of what was downloaded; NOT needed to run, the reads channel
//                                         goes straight into the rest of CBRA in the same run)

include { BS_CHECK } from '../../../modules/local/basespace_check/main'
include { BS_COPY  } from '../../../modules/local/basespace_copy/main'

workflow BASESPACE_INPUT {
    take:
    project     // val : BaseSpace project name
    baseuser    // val : prefix of the bs binary ("" = bs from PATH)
    workinggroup // val : BaseSpace working group, used as `bs -c <workinggroup>`
    samples     // path: txt with samples, or []
    cnv_mode    // val : true if CNV calling needs all samples as controls

    main:
    ch_versions = Channel.empty()

    BS_CHECK ( project, baseuser, workinggroup, samples, cnv_mode )
    ch_versions = ch_versions.mix(BS_CHECK.out.versions)

    // One item per sample to download
    ch_samples2download = BS_CHECK.out.controlsamples
        .splitText()
        .map { it.trim() }
        .filter { it }

    // datasets.txt must be a value channel so it is reused for every sample
    BS_COPY (
        ch_samples2download,
        baseuser,
        workinggroup,
        BS_CHECK.out.datasets.first()
    )
    ch_versions = ch_versions.mix(BS_COPY.out.versions.first())

    // Build the CBRA samplesheet from what was downloaded (paths = published location, see conf/modules.config)
    ch_samplesheet = BS_COPY.out.reads
        .map { meta, reads ->
            def fq_dir = "${params.outdir}/basespace/fastq"
            "${meta.id},${fq_dir}/${reads[0].name},${fq_dir}/${reads[1].name}"
        }
        .collectFile(
            name     : 'samplesheet_basespace.csv',
            seed     : 'sample,fastq_1,fastq_2',
            newLine  : true,
            sort     : true,
            storeDir : "${params.outdir}/basespace"
        )

    emit:
    reads           = BS_COPY.out.reads              // channel: [ val(meta), [ R1, R2 ] ]
    samples2analyce = BS_CHECK.out.samples2analyce   // channel: path(samples2analyce.txt)
    controlsamples  = BS_CHECK.out.controlsamples    // channel: path(controlsamples.txt)
    samplesheet     = ch_samplesheet                 // channel: path(samplesheet_basespace.csv)
    versions        = ch_versions
}
