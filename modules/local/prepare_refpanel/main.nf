
process PREPARE_REFPANEL {

    tag "reference panel"
    label 'process_single'

    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'docker://quay.io/biocontainers/bcftools:1.20--h8b25389_0' :
        'quay.io/biocontainers/bcftools:1.20--h8b25389_0' }"

    input:
    path refpanel

    output:
    path "chr*.vcf.gz", emit: vcfs
    path "chr*.vcf.gz.tbi", emit: tbis

    script:
    """
    # Index the reference panel.
    bcftools index -t -f ${refpanel}

    # Split the reference panel into chromosomes 1 to 22.
    for CHR in {1..22}; do

        bcftools view -r chr\${CHR} -Oz -o chr\${CHR}.vcf.gz ${refpanel}

        # Index each chromosome-specific VCF.
        bcftools index -t chr\${CHR}.vcf.gz

    done
    """
}
