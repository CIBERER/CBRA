process MT_FORMAT2INFO {
    tag "$meta.id"
    label 'process_single'

    // Port of PARROT-FJD FORMAT2INFO_CHRM: copies the sample's AD (as AD_REF / AD_ALT), AF and FILTER into INFO,
    // so VEP can report them (--custom ...,SAMPLE,vcf,exact,0,AD_REF,AD_ALT,AF,DP,filter).
    // The awk program is PARROT's, unchanged; CBRA's chrM VCF is bgzipped, so it is read with bgzip -dc.
    // Reads the chrM VCF; writes only its output files in the task work directory.
    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'https://depot.galaxyproject.org/singularity/bcftools:1.20--h8b25389_0':
        'biocontainers/bcftools:1.20--h8b25389_0' }"

    input:
    tuple val(meta), path(vcf), path(tbi)

    output:
    tuple val(meta), path("*.vcf_to_annotate.vcf.gz"), path("*.vcf_to_annotate.vcf.gz.tbi"), emit: vcf_tbi
    path "versions.yml"                                                                , emit: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    bgzip -dc ${vcf} | \\
    awk 'BEGIN {FS="\t"; OFS="\t"} {
                if (\$0 ~ /^##/) {
                        print \$0
                    }    
                    else if (\$0 ~ /^#CHROM/) {
                        # Add the new ##INFO=<ID=filter> line before the #CHROM line
                        print "##INFO=<ID=AD_REF,Number=1,Type=String,Description=\"AD ref\">"
                        print "##INFO=<ID=AD_ALT,Number=1,Type=String,Description=\"AD alt\">"
                        print "##INFO=<ID=filter,Number=.,Type=String,Description=\"filter flag\">"
                        print \$1,\$2,\$3,\$4,\$5,\$6,\$7,\$8
                    } else {
                    # Extract fields
                    chrom = \$1
                    pos = \$2
                    id = \$3
                    ref = \$4
                    alt = \$5
                    qual = \$6
                    filter = \$7
                    info = \$8
                    format = \$9
                    sample = \$10
    
                    # Split FORMAT and sample fields
                    split(format, format_fields, ":")
                    split(sample, sample_fields, ":")
    
                    # Create a dictionary to map FORMAT fields to sample values
                    for (i in format_fields) {
                        format_dict[format_fields[i]] = sample_fields[i]
                    }
    
                    # Extract desired fields
                    ad = format_dict["AD"]
                    af = format_dict["AF"]
    
    
                    # Split AD into AD_REF and AD_ALT
                    split(ad, ad_values, ",")
                    ad_ref = ad_values[1]
                    ad_alt = ad_values[2]
    
                    # Append new fields to INFO
                    new_info = info ";AD_REF=" ad_ref ";AD_ALT=" ad_alt ";AF=" af ";filter=" filter
    
                    # Print the transformed line
                    print chrom, pos, id, ref, alt, qual, filter, new_info
                }
            }' > ${prefix}.vcf_to_annotate.vcf
    bgzip ${prefix}.vcf_to_annotate.vcf
    tabix -p vcf ${prefix}.vcf_to_annotate.vcf.gz

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        bcftools: \$(bcftools --version 2>&1 | head -n1 | sed 's/^.*bcftools //; s/ .*\$//')
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    echo "" | gzip > ${prefix}.vcf_to_annotate.vcf.gz
    touch ${prefix}.vcf_to_annotate.vcf.gz.tbi

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        bcftools: stub
    END_VERSIONS
    """
}
