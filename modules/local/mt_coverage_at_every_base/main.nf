process MT_COVERAGE_AT_EVERY_BASE {
    tag "$meta.id"
    label 'process_single'

    // Per-base chrM coverage exactly as GATK's MitochondriaPipeline (MitochondriaPipeline.wdl, task CoverageAtEveryBase):
    //   CollectHsMetrics on the normal chrM BAM over the non-control region (576-16024),
    //   CollectHsMetrics on the shifted chrM BAM over the control region (chrM:8025-9144 on the 8000-shifted chrM),
    //   shift the control-region positions back (GATK: x < 8570 ? x + 8000 : x - 8569) and stitch
    //   beginning (1-575) + non-control region (576-16024) + end (16025-16569) into one table.
    // Reads the two chrM BAMs, references and interval lists; writes only its output files in the task work directory.
    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'https://depot.galaxyproject.org/singularity/picard:3.3.0--hdfd78af_0' :
        'biocontainers/picard:3.3.0--hdfd78af_0' }"

    input:
    tuple val(meta), path(bam), path(bai), path(shift_bam), path(shift_bai)
    tuple val(meta2), path(fasta)
    tuple val(meta3), path(fai)
    tuple val(meta4), path(dict)
    tuple val(meta5), path(shift_fasta)
    tuple val(meta6), path(shift_fai)
    tuple val(meta7), path(shift_dict)
    path non_control_interval_list
    path control_shifted_interval_list

    output:
    tuple val(meta), path("*.per_base_coverage.tsv"), emit: table
    path "versions.yml"                             , emit: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def prefix = task.ext.prefix ?: "${meta.id}"
    def avail_mem = 3072
    if (!task.memory) {
        log.info '[MT_COVERAGE_AT_EVERY_BASE] Available memory not known - defaulting to 3GB. Specify process memory requirements to change this.'
    } else {
        avail_mem = (task.memory.mega*0.8).intValue()
    }
    """
    picard \\
        -Xmx${avail_mem}M \\
        CollectHsMetrics \\
        --INPUT ${bam} \\
        --REFERENCE_SEQUENCE ${fasta} \\
        --PER_BASE_COVERAGE non_control_region.tsv \\
        --OUTPUT non_control_region.metrics \\
        --TARGET_INTERVALS ${non_control_interval_list} \\
        --BAIT_INTERVALS ${non_control_interval_list} \\
        --COVERAGE_CAP 20000 \\
        --SAMPLE_SIZE 1 \\
        --TMP_DIR .

    picard \\
        -Xmx${avail_mem}M \\
        CollectHsMetrics \\
        --INPUT ${shift_bam} \\
        --REFERENCE_SEQUENCE ${shift_fasta} \\
        --PER_BASE_COVERAGE control_region_shifted.tsv \\
        --OUTPUT control_region_shifted.metrics \\
        --TARGET_INTERVALS ${control_shifted_interval_list} \\
        --BAIT_INTERVALS ${control_shifted_interval_list} \\
        --COVERAGE_CAP 20000 \\
        --SAMPLE_SIZE 1 \\
        --TMP_DIR .

    mt_stitch_per_base_coverage.sh non_control_region.tsv control_region_shifted.tsv > ${prefix}.per_base_coverage.tsv

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        picard: \$(picard CollectHsMetrics --version 2>&1 | grep -o 'Version.*' | cut -f2- -d:)
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    printf "chrom\\tpos\\ttarget\\tcoverage\\n" > ${prefix}.per_base_coverage.tsv

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        picard: stub
    END_VERSIONS
    """
}
