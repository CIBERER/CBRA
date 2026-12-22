//
// Annotate the chrM SNVs/indels as PARROT-FJD (FORMAT2INFO_CHRM -> VEP_CHRM -> PVM_CHRM), TSV report only.
//
// Annotation files come from parameters; each is optional and only used when given:
//   - chrM databases: the 8 PARROT files, looked for by name in params.mt_annotation_dir
//   - VEP plugins / custom databases: same parameter names as the lab's nuclear VEP config
//     (plugins_dir, dbscSNV, loFtool, exACpLI, dbNSFP, maxEntScan, CADD_SNVS, CADD_INDELS, kaviar, cCRS_DB,
//      dENOVO_DB, clinvar, cSVS, mutscore, maf_FJD_COHORT, spliceAI_SNV, spliceAI_INDEL, revel)
//   - gene files for the report: dbNSFP_gene, omim, region_dict, domino, tissue_expression, gene_panels
// Every file is staged into the task folders (read through links) and referred to by its file name only.
//

include { MT_FORMAT2INFO } from '../../../modules/local/mt_format2info/main'
include { MT_VEP         } from '../../../modules/local/mt_vep/main'
include { MT_POSTVEP     } from '../../../modules/local/mt_postvep/main'

// Parameters that may only be defined in a user's config (shared with the nuclear VEP setup): null if absent or empty
def optional_param(String name) {
    return (params.containsKey(name) && params[name]) ? params[name].toString() : null
}

// chrM databases (PARROT): file name in mt_annotation_dir -> VEP --custom options after the file
def mt_databases() {
    return [
        ['polymorphisms.vcf.gz',                                       'Mitomap_GenBank,vcf,exact,0,AC,AF'],
        ['GenomeLoci_Mitomap_linearized.bed.gz',                       'Mitomap_genomeloci,bed'],
        ['disease.vcf.gz',                                             'Mitomap_disease,vcf,exact,0,aachange,Disease,DiseaseStatus,HGFL'],
        ['mitotip_vep.vcf.gz',                                         'MitoTip,vcf,exact,0,MitoTIP_Score,MitoTIP_Quartile,MitoTIP_Count,MitoTIP_Percentage,MitoTIP_Status'],
        ['gnomad.genomes.v3.1.sites.chrM.vcf.bgz',                     'gnomAD_full,vcf,exact,0,hap_defining_variant'],
        ['gnomad.genomes.v3.1.sites.chrM.reduced_annotations.vcf.gz',  'gnomAD,vcf,exact,0,AC_hom,AC_het,AF_hom,AF_het,AN,max_observed_heteroplasmy,FILTER'],
        ['MitImpact_db_3.1.3.vcf.gz',                                  'MitImpact,vcf,exact,0,HGVS,Functional_effect_general,Functional_effect_detailed,PolyPhen2,SIFT,SIFT4G,VEST_pvalue,VEST,VEST_FDR,Mitoclass1,SNPDryad,FATHMM,AlphaMissense,CADD_score,CADD_phred_score,CADD,PROVEAN,MutationAssessor,EFIN_SP,EFIN_HD,MLC,PANTHER,CAROL,Condel,APOGEE1_score,APOGEE1,APOGEE2_score,APOGEE2,PhastCons_100V,PhyloP_100V,PhyloP_470Way,PhastCons_470Way,HelixMTdb_AC_hom,HelixMTdb_AF_hom,HelixMTdb_AC_het,HelixMTdb_AF_het,HelixMTdb_mean_ARF,HelixMTdb_max_ARF,ToMMo_54KJPN_AC,ToMMo_54KJPN_AF,ToMMo_54KJPN_AN'],
        ['t-APOGEE_2024.0.1.vcf.gz',                                   'tRNA_APOGEE,vcf,exact,0,t-APOGEE_unbiased_score']
    ]
}

workflow ANNOTATE_MT_SNVS {
    take:
        ch_vcf_tbi        // channel: [mandatory] [ val(meta), path(vcf), path(tbi) ]  final chrM VCF
        ch_mt_fasta       // channel: [mandatory] [ val(meta), path(fasta) ]           chrM FASTA
        ch_mt_fai         // channel: [mandatory] [ val(meta), path(fai) ]
        ch_vep_cache      // channel: [mandatory] [ path(cache) ]                      VEP cache folder

    main:
        ch_versions = Channel.empty()

        //
        // Annotation files and VEP options (PARROT VEP_CHRM order), from the parameters that are set
        //
        def staged   = []      // files/folders to stage into the VEP task
        def vep_args = []      // VEP options, referring to the staged files by name

        // stage a file (and its .tbi when present); return the name VEP will see
        def stage = { String path, boolean with_index ->
            def f = file(path, checkIfExists: true)
            staged << f
            if (with_index) {
                def index = file("${path}.tbi")
                if (index.exists()) { staged << index }
            }
            return f.name
        }

        def plugins_used = ['dbscSNV', 'loFtool', 'exACpLI', 'dbNSFP', 'maxEntScan', 'CADD_SNVS'].findAll { optional_param(it) }
        if (plugins_used && !optional_param('plugins_dir')) {
            error "Mitochondrial annotation: VEP plugins requested (${plugins_used.join(', ')}) but no --plugins_dir with the VEP plugin code was given."
        }
        if (optional_param('plugins_dir'))    { vep_args << "--dir_plugins ./${stage(optional_param('plugins_dir'), false)}" }
        if (optional_param('dbscSNV'))        { vep_args << "--plugin dbscSNV,${stage(optional_param('dbscSNV'), true)}" }
        if (optional_param('loFtool'))        { vep_args << "--plugin LoFtool,${stage(optional_param('loFtool'), false)}" }
        if (optional_param('exACpLI'))        { vep_args << "--plugin pLI,${stage(optional_param('exACpLI'), false)}" }
        if (optional_param('dbNSFP'))         {
            vep_args << "--plugin dbNSFP,${stage(optional_param('dbNSFP'), true)}," +
                "LRT_pred,M-CAP_pred,MetaLR_pred,MetaSVM_pred,MutationAssessor_pred,MutationTaster_pred,PROVEAN_pred," +
                "FATHMM_pred,MetaRNN_pred,PrimateAI_pred,DEOGEN2_pred,BayesDel_addAF_pred,BayesDel_noAF_pred,ClinPred_pred," +
                "LIST-S2_pred,Aloft_pred,fathmm-MKL_coding_pred,fathmm-XF_coding_pred,Polyphen2_HDIV_pred,Polyphen2_HVAR_pred," +
                "phyloP470way_mammalian,phastCons470way_mammalian,GERP++_RS,Interpro_domain,GTEx_V8_eQTL_gene,GTEx_V8_eQTL_tissue"
        }
        if (optional_param('maxEntScan'))     { vep_args << "--plugin MaxEntScan,${stage(optional_param('maxEntScan'), false)}" }
        if (optional_param('CADD_INDELS') && optional_param('CADD_SNVS')) {
            vep_args << "--plugin CADD,${stage(optional_param('CADD_INDELS'), true)},${stage(optional_param('CADD_SNVS'), true)}"
        }
        if (optional_param('kaviar'))         { vep_args << "--custom ${stage(optional_param('kaviar'), true)},kaviar,vcf,exact,0,AF,AC,AN" }
        if (optional_param('cCRS_DB'))        { vep_args << "--custom ${stage(optional_param('cCRS_DB'), true)},gnomAD_exomes_CCR,bed,overlap,0" }
        if (optional_param('dENOVO_DB'))      { vep_args << "--custom ${stage(optional_param('dENOVO_DB'), true)},denovoVariants,vcf,exact,0,SAMPLE_CT" }
        if (optional_param('clinvar'))        { vep_args << "--custom ${stage(optional_param('clinvar'), true)},ClinVar,vcf,exact,0,CLNSIG,CLNREVSTAT,CLNDN,CLNSIGCONF" }
        if (optional_param('cSVS'))           { vep_args << "--custom ${stage(optional_param('cSVS'), true)},CSVS,vcf,exact,0,AF,AC" }
        if (optional_param('mutscore'))       { vep_args << "--custom ${stage(optional_param('mutscore'), true)},Mut,vcf,exact,0,Score" }
        if (optional_param('maf_FJD_COHORT')) { vep_args << "--custom ${stage(optional_param('maf_FJD_COHORT'), true)},FJD_MAF,vcf,exact,0,AF,AC,AF_DS_irdt,AC_DS_irdt,AF_P_eyeg,AC_P_eyeg" }
        if (optional_param('spliceAI_SNV'))   { vep_args << "--custom ${stage(optional_param('spliceAI_SNV'), true)},SpliceAI_SNV,vcf,exact,0,SpliceAI" }
        if (optional_param('spliceAI_INDEL')) { vep_args << "--custom ${stage(optional_param('spliceAI_INDEL'), true)},SpliceAI_INDEL,vcf,exact,0,SpliceAI" }
        if (optional_param('revel'))          { vep_args << "--custom ${stage(optional_param('revel'), true)},REVEL,vcf,exact,0,Score" }

        // chrM databases found in mt_annotation_dir
        def mt_dir = optional_param('mt_annotation_dir')
        def mt_found = []
        if (mt_dir) {
            if (!file(mt_dir).isDirectory()) { error "Mitochondrial annotation: --mt_annotation_dir ${mt_dir} is not a folder." }
            mt_databases().each { name, options ->
                if (file("${mt_dir}/${name}").exists()) {
                    vep_args << "--custom ${stage("${mt_dir}/${name}", true)},${options}"
                    mt_found << name
                }
            }
        }
        log.info "Mitochondrial annotation: ${mt_found.size()} of 8 chrM databases found" +
            (mt_found.size() < 8 ? " (missing ones are left empty in the report)" : "") +
            "; ${vep_args.count { it.startsWith('--plugin') }} VEP plugins, ${vep_args.count { it.startsWith('--custom') }} custom databases."

        //
        // 1. Sample fields into INFO (PARROT FORMAT2INFO_CHRM)
        //
        MT_FORMAT2INFO ( ch_vcf_tbi )
        ch_versions = ch_versions.mix(MT_FORMAT2INFO.out.versions.first())

        //
        // 2. VEP (PARROT VEP_CHRM)
        //
        MT_VEP (
            ch_vcf_tbi.join(MT_FORMAT2INFO.out.vcf_tbi, failOnMismatch: true, failOnDuplicate: true),
            ch_vep_cache,
            ch_mt_fasta,
            ch_mt_fai,
            staged,
            vep_args.join(' ')
        )
        ch_versions = ch_versions.mix(MT_VEP.out.versions.first())

        //
        // 3. Report (PARROT PVM_CHRM), TSV only
        //
        def gene_file = { String name -> optional_param(name) ? file(optional_param(name), checkIfExists: true) : [] }
        def ucsc_assembly = [GRCh38: 'hg38', GRCh37: 'hg19'][params.assembly] ?: params.assembly

        MT_POSTVEP (
            MT_VEP.out.tsv,
            gene_file('dbNSFP_gene'),
            gene_file('omim'),
            gene_file('region_dict'),
            gene_file('domino'),
            gene_file('tissue_expression'),
            gene_file('gene_panels'),
            ucsc_assembly
        )
        ch_versions = ch_versions.mix(MT_POSTVEP.out.versions.first())

    emit:
        tsv      = MT_POSTVEP.out.tsv     // channel: [ val(meta), path(tsv) ]
        vep_tsv  = MT_VEP.out.tsv         // channel: [ val(meta), path(tsv) ]
        versions = ch_versions            // channel: [ path(versions.yml) ]
}
