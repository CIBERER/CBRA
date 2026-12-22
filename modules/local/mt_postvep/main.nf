process MT_POSTVEP {
    tag "$meta.id"
    label 'process_single'

    // chrM report as PARROT-FJD PVM_CHRM (resources/usr/bin/mt_postvep.R, a port of PARROT's post-VEP_CHRM_modification.R), TSV only.
    // Same image as CBRA's SNV post-VEP step. Reads the VEP table and the optional gene files;
    // writes only the report in the task work directory.
    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'docker://docker.io/yolandabq/post_vep:v1' :
        'docker.io/yolandabq/post_vep:v1' }"

    input:
    tuple val(meta), path(vep_tsv)
    path dbnsfp_gene
    path omim
    path region_dict
    path domino
    path tissue_expression
    path gene_panels
    val  assembly                      // UCSC name, e.g. hg38 (used in the output name)

    output:
    tuple val(meta), path("*.CHRM.SNV.INDEL.annotated.tsv"), emit: tsv
    path "versions.yml"                                     , emit: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def prefix = task.ext.prefix ?: "${meta.id}"
    def gene_files = [
        dbnsfp_gene       ? "--dbNSFPgene ${dbnsfp_gene}"       : '',
        region_dict       ? "--regiondict ${region_dict}"       : '',
        domino            ? "--domino ${domino}"                : '',
        tissue_expression ? "--expression ${tissue_expression}" : '',
        omim              ? "--omim ${omim}"                    : '',
        gene_panels       ? "--panels ${gene_panels}"           : ''
    ].findAll { it }.join(' ')
    """
    header_row=\$(head -n 1000 ${vep_tsv} | grep -n "#Uploaded_variation" | sed 's/:.*//')

    mt_postvep.R \\
        --input ${vep_tsv} \\
        --output ${prefix}.${assembly}.CHRM.SNV.INDEL.annotated.tsv \\
        --numheader \${header_row} \\
        ${gene_files}

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        r-base: \$(Rscript --version 2>&1 | sed 's/^.*version //; s/ .*\$//')
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    touch ${prefix}.${assembly}.CHRM.SNV.INDEL.annotated.tsv

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        r-base: stub
    END_VERSIONS
    """
}
