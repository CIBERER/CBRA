process BS_COPY {
    tag "${sample} (${workinggroup})"
    label 'process_single'


    input:
    val  sample       // one sample name (one line of controlsamples.txt)
    val  baseuser     // prefix to the bs binary, e.g. "/home/user/bin/" ("" = bs from PATH)
    val  workinggroup // BaseSpace working group, e.g. "FJD" or "personal" -> bs -c FJD ...
    path datasets     // datasets.txt from BS_CHECK (Id,Name)

    output:
    tuple val(meta), path("${sample}_R{1,2}.fastq.gz"), emit: reads
    path "versions.yml"                                , emit: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    meta   = [ id: sample, single_end: false ]
    def bs_bin = "${baseuser ?: ''}bs"
    def bs     = "${bs_bin} -c ${workinggroup}"
    """
    set -euo pipefail

    grep -E ",${sample}(_|\$)" ${datasets} | cut -d "," -f 1 | while read id; do
        echo "\${id}"
        ${bs} download dataset -i "\${id}" --extension="fastq.gz"
    done

    cat *_R1*fastq.gz > ${sample}_R1.fastq.gz
    cat *_R2*fastq.gz > ${sample}_R2.fastq.gz

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        bs: \$(${bs_bin} --version 2>&1 | head -n 1 | sed 's/^bs version: //; s/ .*//')
    END_VERSIONS
    """

    stub:
    meta = [ id: sample, single_end: false ]
    """
    echo "" | gzip > ${sample}_R1.fastq.gz
    echo "" | gzip > ${sample}_R2.fastq.gz
    printf '"%s":\n    bs: stub\n' "${task.process}" > versions.yml
    """
}
