
process ADD_PHASED_GT_TO_TSV {

    tag "${meta.id}"
    label 'process_single'

    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'docker://quay.io/biocontainers/bcftools:1.20--h8b25389_0' :
        'quay.io/biocontainers/bcftools:1.20--h8b25389_0' }"

    input:
    tuple val(meta), path(tsv), path(vcfs)

    output:
    tuple val(meta), path("*.phased.tsv"), emit: tsv

    script:
    def vcf_files = vcfs.collect { vcf -> vcf.name }.join(' ')

    """
    # Extract variant IDs and phased genotypes from Beagle VCFs.
    for VCF in ${vcf_files}; do

        bcftools query \\
            -f '%CHROM\\t%POS\\t%REF\\t%ALT[\\t%GT]\\n' \\
            \${VCF}

    done > phased_gt.txt


    # Add phased genotypes to the annotated TSV.
    awk -F '\\t' -v OFS='\\t' '

        # Store phased genotypes using variant IDs as keys.
        NR == FNR {
            variant = \$1 "_" \$2 "_" \$3 "_" \$4
            sub(/^chr/, "", variant)
            phased_gt[variant] = \$5
            next
        }

        # Find the variant_id column and add the phased_GT header.
        FNR == 1 {

            for (i = 1; i <= NF; i++) {

                if (\$i == "variant_id") {
                    variant_col = i
                }
            }

            print \$0, "phased_GT"
            next
        }

        # Match each TSV variant with its phased genotype.
        {
            variant = \$variant_col
            sub(/^chr/, "", variant)

            gt = phased_gt[variant]

            # Assign NA if the variant is not found in the phased VCFs.
            if (gt == "") {
                gt = "NA"
            }

            print \$0, gt
        }

    ' phased_gt.txt ${tsv} > ${meta.id}.phased.tsv
    """
}
