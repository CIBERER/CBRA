process EXTRACT_MT_FASTA {
    tag "$meta.id"
    label 'process_single'

    // Read-only extraction of the mitochondrial contig from the genome FASTA.
    // No index is used or created: the FASTA is only read, and the only file
    // written is the chrM FASTA in the task work directory.
    container "${ workflow.containerEngine == 'singularity' && !task.ext.singularity_pull_docker_container ?
        'https://depot.galaxyproject.org/singularity/samtools:1.21--h50ea8bc_0' :
        'biocontainers/samtools:1.21--h50ea8bc_0' }"

    input:
    tuple val(meta), path(fasta)
    val mito_name

    output:
    tuple val(meta), path("*_mt.fa"), emit: fa
    path "versions.yml"             , emit: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def prefix = task.ext.prefix ?: "${meta.id}"
    def reader = fasta.name.endsWith('.gz') ? "gzip -dc ${fasta}" : "cat ${fasta}"
    """
    ${reader} | awk -v contig="${mito_name}" '
        /^>/ { if (found && keep) exit; name = substr(\$1, 2); keep = (name == contig); if (keep) found = 1 }
        keep { print }
        END  { if (!found) exit 1 }
    ' > ${prefix}_mt.fa || true

    if ! grep -q "^>${mito_name}\\b" ${prefix}_mt.fa; then
        echo "Contig '${mito_name}' not found in ${fasta}. Set --mito_name to the mitochondrial contig name (e.g. chrM or MT)." >&2
        exit 1
    fi

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        samtools: \$(samtools --version 2>&1 | head -n1 | sed 's/^samtools //')
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    printf ">${mito_name}\\nGATCACAGGT\\n" > ${prefix}_mt.fa

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        samtools: stub
    END_VERSIONS
    """
}
