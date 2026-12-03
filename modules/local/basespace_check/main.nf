// Port of PARROT-FJD BS_CHECK_GUR.
//
// Outputs:
//   controlsamples.txt  -> samples that will be DOWNLOADED and MAPPED
//   samples2analyce.txt -> samples whose results are REPORTED
//   datasets.txt        -> BaseSpace dataset Id,Name of the last appsession
//
// Behaviour (same as PARROT "C" logic, but driven by CBRA flags):
//   samples given + cnv_mode  -> download ALL project samples (CNV controls), report only the given ones
//   samples given, no cnv     -> download and report only the given samples
//   no samples                -> download and report ALL project samples

process BS_CHECK {
    tag "${project} (${workinggroup})"
    label 'process_single'


    input:
    val  project    // BaseSpace project name
    val  baseuser   // prefix to the bs binary, e.g. "/home/user/bin/" ("" = use bs from PATH)
    val  workinggroup // BaseSpace working group / config name, e.g. "FJD" or "personal" -> bs -c FJD ...
    path samples    // txt, one sample per line, or [] if not given
    val  cnv_mode   // true when CNV calling (svs + wes) is requested

    output:
    path "projects.txt"        , emit: bsprojects
    path "controlsamples.txt"  , emit: controlsamples
    path "samples2analyce.txt" , emit: samples2analyce
    path "datasets.txt"        , emit: datasets
    path "versions.yml"        , emit: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def bs_bin = "${baseuser ?: ''}bs"
    // every bs call uses the working group: <baseuser>bs -c <workinggroup> <command>
    def bs     = "${bs_bin} -c ${workinggroup}"
    def samples_file = samples ? "${samples}" : ""
    """
    set -euo pipefail

    # 1. List all projects in the BaseSpace account and check the project exists (exact match)
    ${bs} list projects -f csv -F Name > projects.txt
    if ! grep -Fxq "${project}" projects.txt; then
        >&2 echo "ERROR: Project '${project}' does not exist in BaseSpace"
        exit 1
    fi

    # 2. All biosamples in the project (drop the csv header line if bs prints one)
    ${bs} list biosample --sort-by=BioSampleName -f csv -F BioSampleName --project-name="${project}" \\
        | grep -vx "BioSampleName" | sort -u > all_samples.txt

    # 3. Decide which samples are downloaded (controlsamples) and which are reported (samples2analyce)
    if [ -n "${samples_file}" ]; then
        : > samples2analyce.txt
        while read -r sample; do
            [ -z "\${sample}" ] && continue
            if grep -Fxq "\${sample}" all_samples.txt; then
                echo "\${sample}" >> samples2analyce.txt
            else
                >&2 echo "ERROR: Sample '\${sample}' does not exist in the project '${project}'"
                exit 1
            fi
        done < "${samples_file}"

        if [ "${cnv_mode}" == "true" ]; then
            # CNV calling: every sample in the project is needed as control
            cp all_samples.txt controlsamples.txt
        else
            # SNV only: download just the requested samples
            cp samples2analyce.txt controlsamples.txt
        fi
    else
        # No samples given: download and report the whole project
        cp all_samples.txt controlsamples.txt
        cp all_samples.txt samples2analyce.txt
    fi

    # 4. Datasets of the LAST appsession (assumed to be the basecalling/demultiplexing one)
    appsession_id=\$(${bs} list appsession -f csv -F Id --project-name "${project}" | tail -n 1)
    ${bs} appsession property get -i "\${appsession_id}" --property-name="Output.Datasets" -f csv -F Id -F Name > datasets.txt
    # Old runs (before 21/05/2025) may need:  ... | grep "_L" | grep -v "Undetermined" > datasets.txt

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        bs: \$(${bs_bin} --version 2>&1 | head -n 1 | sed 's/^bs version: //; s/ .*//')
    END_VERSIONS
    """

    stub:
    """
    echo "${project}" > projects.txt
    printf "SAMPLE1\\nSAMPLE2\\nSAMPLE3\\n" > controlsamples.txt
    printf "SAMPLE1\\n" > samples2analyce.txt
    printf "Id,Name\\n111,SAMPLE1\\n222,SAMPLE2\\n333,SAMPLE3\\n" > datasets.txt
    printf '"%s":\n    bs: stub\n' "${task.process}" > versions.yml
    """
}
