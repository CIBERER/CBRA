process HAPLOCHECK_CONTAMINATION {
    tag "$meta.id"
    label 'process_single'

    // same image as nf-core/haplocheck (busybox: awk, sed, grep)
    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'https://depot.galaxyproject.org/singularity/haplocheck:1.3.3--h4a94de4_0':
        'biocontainers/haplocheck:1.3.3--h4a94de4_0' }"

    input:
    tuple val(meta), path(haplocheck_raw)   // <prefix>.raw.txt from nf-core HAPLOCHECK (--raw)

    output:
    tuple val(meta), path("*.contamination_estimate.txt"), emit: estimate  // single number, for FilterMutectCalls --contamination-estimate
    tuple val(meta), path("*.haplocheck_summary.tsv")    , emit: summary   // status, haplogroups, heteroplasmy levels, estimate
    path "versions.yml"                                  , emit: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def prefix = task.ext.prefix ?: "${meta.id}"
    // Same rule as PARROT FILTER_MUTECT_CALLS_CONTAMINATION:
    //   status == YES -> (major level == 0 ? minor level : 1 - major level); otherwise 0
    """
    sed 's/"//g' ${haplocheck_raw} > noquotes.txt

    header=\$(grep -m1 "^Sample" noquotes.txt)
    for check in "2:Contamination Status" "8:Major Heteroplasmy Level" "9:Minor Heteroplasmy Level" "10:Major Haplogroup" "12:Minor Haplogroup"; do
        col=\${check%%:*}
        name=\${check#*:}
        found=\$(echo "\$header" | awk -F '\\t' -v c=\$col '{print \$c}')
        if [ "\$found" != "\$name" ]; then
            echo "Bad haplocheck file format: column \$col is '\$found', expected '\$name'" >&2
            exit 1
        fi
    done

    grep -v "^Sample" noquotes.txt | head -n 1 | awk -F '\\t' -v OFS='\\t' -v id="${meta.id}" '
        BEGIN { found = 0 }
        {
            found = 1
            status = \$2; major = \$8; minor = \$9; major_hg = \$10; minor_hg = \$12
            if (status == "YES") { est = (major + 0 == 0) ? minor + 0 : 1 - major } else { est = 0 }
            printf "%.6f\\n", est > "${prefix}.contamination_estimate.txt"
            print "sample", "contamination_status", "major_haplogroup", "minor_haplogroup", "major_heteroplasmy", "minor_heteroplasmy", "contamination_estimate" > "${prefix}.haplocheck_summary.tsv"
            print id, status, major_hg, minor_hg, major, minor, sprintf("%.6f", est) >> "${prefix}.haplocheck_summary.tsv"
        }
        END {
            if (!found) {
                print "0" > "${prefix}.contamination_estimate.txt"
                print "sample", "contamination_status", "major_haplogroup", "minor_haplogroup", "major_heteroplasmy", "minor_heteroplasmy", "contamination_estimate" > "${prefix}.haplocheck_summary.tsv"
                print id, "NA", "NA", "NA", "NA", "NA", "0" >> "${prefix}.haplocheck_summary.tsv"
            }
        }'

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        haplocheck: \$(echo \$(haplocheck --version 2>&1) | sed 's/.*\\([0-9].[0-9].[0-9]\\).*/\\1/' )
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    echo "0.000000" > ${prefix}.contamination_estimate.txt
    printf "sample\\tcontamination_status\\tmajor_haplogroup\\tminor_haplogroup\\tmajor_heteroplasmy\\tminor_heteroplasmy\\tcontamination_estimate\\n${meta.id}\\tNO\\tNA\\tNA\\tNA\\tNA\\t0.000000\\n" > ${prefix}.haplocheck_summary.tsv

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        haplocheck: 1.3.3
    END_VERSIONS
    """
}
