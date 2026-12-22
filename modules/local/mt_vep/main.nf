process MT_VEP {
    tag "$meta.id"
    label 'process_medium'

    // chrM VEP exactly as PARROT-FJD VEP_CHRM (same options; plugins and databases added only when given).
    // Uses Ensembl's VEP image of the same release as the cache (params.vep_cache_version), e.g. release_112.0.
    // All annotation files are staged into the task folder and referred to by file name (vep_args).
    // Reads the chrM VCF, cache, chrM reference and annotation files; writes only its output in the task work directory.
    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        "docker://docker.io/ensemblorg/ensembl-vep:release_${params.vep_cache_version}.0" :
        "docker.io/ensemblorg/ensembl-vep:release_${params.vep_cache_version}.0" }"

    input:
    tuple val(meta), path(vcf), path(tbi), path(sample_info_vcf), path(sample_info_tbi)
    path  cache                        // VEP cache folder (contains e.g. homo_sapiens_refseq/112_GRCh38)
    tuple val(meta2), path(fasta)      // chrM FASTA
    tuple val(meta3), path(fai)        // its .fai
    path  annotation_files             // plugin data, plugin folder, custom databases (staged; may be empty)
    val   vep_args                     // --plugin / --custom / --dir_plugins options, using the staged file names

    output:
    tuple val(meta), path("*.vep.tsv"), emit: tsv
    path "versions.yml"               , emit: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def prefix = task.ext.prefix ?: "${meta.id}"
    def refseq = params.refseq_cache ? '--refseq' : ''
    """
    vep \\
        --cache --offline --dir_cache \${PWD}/${cache} --cache_version ${params.vep_cache_version} \\
        ${refseq} --species ${params.species} --assembly ${params.assembly} --force_overwrite --use_transcript_ref \\
        --distance 0 --verbose --fork ${task.cpus} --tab --format vcf --no_stats \\
        --fasta ${fasta} \\
        --input_file ${vcf} \\
        --output_file ${prefix}.vep.tsv \\
        --appris --canonical --ccds \\
        --check_existing --canonical --numbers --hgvs --biotype --regulatory --symbol --protein \\
        --sift p --allele_number --variant_class --pubmed \\
        --polyphen p --tsl --uniprot \\
        ${vep_args} \\
        --custom ${sample_info_vcf},SAMPLE,vcf,exact,0,AD_REF,AD_ALT,AF,DP,filter

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        ensemblvep: \$(vep --help 2>&1 | grep 'ensembl-vep *:' | sed 's/.*: *//')
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    printf "## ENSEMBL VARIANT EFFECT PREDICTOR stub\\n#Uploaded_variation\\tLocation\\tAllele\\n" > ${prefix}.vep.tsv

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        ensemblvep: stub
    END_VERSIONS
    """
}
