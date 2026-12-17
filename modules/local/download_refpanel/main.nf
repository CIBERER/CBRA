process DOWNLOAD_REFPANEL {

    tag "chr${chr}"
    label 'process_long'

    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'docker://quay.io/biocontainers/bcftools:1.20--h8b25389_0' :
        'quay.io/biocontainers/bcftools:1.20--h8b25389_0' }"

    input:
    val chr

    output:
    path "*.vcf.gz", emit: vcfs
    path "*.vcf.gz.tbi", emit: tbis

    script:
    def refpanel_url = 'https://ftp.1000genomes.ebi.ac.uk/vol1/ftp/data_collections/1000G_2504_high_coverage/working/20220422_3202_phased_SNV_INDEL_SV/'

    """
    set -e

    FILE="1kGP_high_coverage_Illumina.chr${chr}.filtered.SNV_INDEL_SV_phased_panel.vcf.gz"

    # Download the reference VCF for this chromosome.
    wget -nv -O "\${FILE}" "${refpanel_url}\${FILE}"

    # Check the VCF integrity and download it again if corrupted.
    gzip -t "\${FILE}" || {
        echo "WARNING: Corrupted VCF for chr${chr}. Downloading again..." >&2
        wget -nv -O "\${FILE}" "${refpanel_url}\${FILE}"
        gzip -t "\${FILE}"
    }

    # Download the corresponding VCF index.
    wget -nv -O "\${FILE}.tbi" "${refpanel_url}\${FILE}.tbi"
    """
}
