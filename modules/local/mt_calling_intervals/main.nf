process MT_CALLING_INTERVALS {
    tag "$meta.id"
    label 'process_single'

    // Writes the two GATK best-practice chrM calling intervals:
    //   normal chrM : 576-16024           (everything except the control region / D-loop)
    //   shifted chrM: the control region (16025-16569 + 1-575) = chrM:8025-9144 on the 8000-shifted chrM
    // Also writes both regions as Picard interval lists (for the per-base coverage step).
    // Only reads the chrM .fai and the two .dict files; only writes small text files in the task work directory.
    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'https://depot.galaxyproject.org/singularity/samtools:1.21--h50ea8bc_0' :
        'biocontainers/samtools:1.21--h50ea8bc_0' }"

    input:
    tuple val(meta), path(mt_fai)           // .fai of the chrM-only FASTA
    tuple val(meta2), path(mt_dict)         // .dict of the chrM-only FASTA
    tuple val(meta3), path(mtshift_dict)    // .dict of the shifted chrM FASTA

    output:
    tuple val(meta), path("*.mt.intervals")                         , emit: intervals
    tuple val(meta), path("*.mt_shifted.intervals")                 , emit: shift_intervals
    tuple val(meta), path("*.non_control_region.interval_list")     , emit: non_control_interval_list
    tuple val(meta), path("*.control_region_shifted.interval_list") , emit: control_shifted_interval_list
    path "versions.yml"                                             , emit: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    n_contigs=\$(grep -c . ${mt_fai})
    if [ "\$n_contigs" -ne 1 ]; then
        echo "Expected exactly one contig in ${mt_fai}, found \$n_contigs" >&2
        exit 1
    fi

    name=\$(cut -f1 ${mt_fai})
    len=\$(cut -f2 ${mt_fai})

    # GATK best-practice intervals are defined on the rCRS mitochondrial genome (16569 bp, as in hg38 chrM)
    if [ "\$len" -ne 16569 ]; then
        echo "Mitochondrial contig '\$name' is \$len bp, expected 16569 (rCRS). The GATK calling intervals (576-16024 / control region) only apply to rCRS." >&2
        exit 1
    fi

    # The shifted chrM is made with GATK ShiftFasta --shift-offset-list 8000 (GATK best practice),
    # so original position p is at  p - 8000  (p > 8000)  or  p + len - 8000  (p <= 8000)
    offset=8000
    shift_start=\$(( 16025 - offset ))
    shift_end=\$(( 575 + len - offset ))

    # with rCRS and an 8000 shift this must be GATK's chrM:8025-9144
    if [ "\$shift_start" -ne 8025 ] || [ "\$shift_end" -ne 9144 ]; then
        echo "Unexpected shifted control region \${shift_start}-\${shift_end} (expected 8025-9144)" >&2
        exit 1
    fi

    echo "\${name}:576-16024"                     > ${prefix}.mt.intervals
    echo "\${name}:\${shift_start}-\${shift_end}" > ${prefix}.mt_shifted.intervals

    # Same regions as Picard interval lists (GATK: non_control_region.chrM.interval_list and
    # control_region_shifted.chrM.interval_list), each with the header of its own reference
    grep '^@' ${mt_dict}      > ${prefix}.non_control_region.interval_list
    printf '%s\\t576\\t16024\\t+\\tnon_control_region\\n' "\${name}" >> ${prefix}.non_control_region.interval_list
    grep '^@' ${mtshift_dict} > ${prefix}.control_region_shifted.interval_list
    printf '%s\\t%s\\t%s\\t+\\tcontrol_region_shifted\\n' "\${name}" "\${shift_start}" "\${shift_end}" >> ${prefix}.control_region_shifted.interval_list

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        samtools: \$(samtools --version 2>&1 | head -n1 | sed 's/^samtools //')
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    echo "chrM:576-16024" > ${prefix}.mt.intervals
    echo "chrM:8025-9144" > ${prefix}.mt_shifted.intervals
    touch ${prefix}.non_control_region.interval_list
    touch ${prefix}.control_region_shifted.interval_list

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        samtools: stub
    END_VERSIONS
    """
}
