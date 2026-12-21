process MT_COLLECTWGSMETRICS {
    tag "$meta.id"
    label 'process_single'

    // chrM coverage metrics exactly as GATK's MitochondriaPipeline (AlignAndCall.wdl, task CollectWgsMetrics)
    // and PARROT (COLLECTWGSMETRICTS): metrics file + theoretical sensitivity file.
    // Reads the chrM BAM and the chrM reference; writes only its two output files in the task work directory.
    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'https://depot.galaxyproject.org/singularity/picard:3.3.0--hdfd78af_0' :
        'biocontainers/picard:3.3.0--hdfd78af_0' }"

    input:
    tuple val(meta), path(bam), path(bai)
    tuple val(meta2), path(fasta)
    tuple val(meta3), path(fai)

    output:
    tuple val(meta), path("*.wgs_metrics.txt")          , emit: metrics
    tuple val(meta), path("*.theoretical_sensitivity.txt"), emit: theoretical_sensitivity
    path "versions.yml"                                 , emit: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def args   = task.ext.args ?: ''
    def prefix = task.ext.prefix ?: "${meta.id}"
    def avail_mem = 3072
    if (!task.memory) {
        log.info '[MT_COLLECTWGSMETRICS] Available memory not known - defaulting to 3GB. Specify process memory requirements to change this.'
    } else {
        avail_mem = (task.memory.mega*0.8).intValue()
    }
    """
    picard \\
        -Xmx${avail_mem}M \\
        CollectWgsMetrics \\
        --INPUT ${bam} \\
        --REFERENCE_SEQUENCE ${fasta} \\
        --OUTPUT ${prefix}.wgs_metrics.txt \\
        --THEORETICAL_SENSITIVITY_OUTPUT ${prefix}.theoretical_sensitivity.txt \\
        --TMP_DIR . \\
        ${args}

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        picard: \$(picard CollectWgsMetrics --version 2>&1 | grep -o 'Version.*' | cut -f2- -d:)
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    touch ${prefix}.wgs_metrics.txt
    touch ${prefix}.theoretical_sensitivity.txt

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        picard: stub
    END_VERSIONS
    """
}
