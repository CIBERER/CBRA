process MT_CALLING_INTERVALS {
    tag "$meta.id"
    label 'process_single'

    // Writes the two GATK best-practice chrM calling intervals:
    //   normal chrM : 576-16024           (everything except the control region / D-loop)
    //   shifted chrM: the control region (16025-16569 + 1-575) in shifted coordinates
    // Only reads the chrM .fai; only writes the two small interval files in the task work directory.
    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'https://depot.galaxyproject.org/singularity/samtools:1.21--h50ea8bc_0' :
        'biocontainers/samtools:1.21--h50ea8bc_0' }"

    input:
    tuple val(meta), path(mt_fai)   // .fai of the chrM-only FASTA

    output:
    tuple val(meta), path("*.mt.intervals")        , emit: intervals
    tuple val(meta), path("*.mt_shifted.intervals"), emit: shift_intervals
    path "versions.yml"                            , emit: versions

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

    # GATK ShiftFasta default (no --shift-offset-list): shift by half the contig length,
    # so original position p is at  p - offset  (p > offset)  or  p + len - offset  (p <= offset)
    offset=\$(( len / 2 ))
    shift_start=\$(( 16025 - offset ))
    shift_end=\$(( 575 + len - offset ))

    echo "\${name}:576-16024"                     > ${prefix}.mt.intervals
    echo "\${name}:\${shift_start}-\${shift_end}" > ${prefix}.mt_shifted.intervals

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        samtools: \$(samtools --version 2>&1 | head -n1 | sed 's/^samtools //')
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    echo "chrM:576-16024" > ${prefix}.mt.intervals
    echo "chrM:7741-8860" > ${prefix}.mt_shifted.intervals

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        samtools: stub
    END_VERSIONS
    """
}
