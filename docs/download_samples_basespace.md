# CBRA: Downloading samples from BaseSpace

## Introduction

As an alternative to the samplesheet (`--input`), CBRA can download the FASTQ files directly from an Illumina BaseSpace project. The download is part of the same execution: once the FASTQ files are downloaded, the rest of the pipeline (FASTQC, mapping, SNV calling, CNV calling, annotation...) runs automatically, with no need to create a samplesheet by hand.

This functionality is based on the `BS_CHECK_GUR` and `BS_COPY_GUR` processes of [PARROT-FJD](https://github.com/TBLabFJD/PARROT-FJD).

```bash
--basespace_project '[BaseSpace project name]' --basespace_workinggroup '[working group]'
```

## Requirements

### BaseSpace CLI (`bs`)

The [BaseSpace Sequence Hub CLI](https://developer.basespace.illumina.com/docs/content/documentation/cli/cli-overview) (`bs`) must be installed on the machine where the processes run. The BaseSpace processes do not use a container: they call `bs` directly. Two options:

- `bs` is available in the `PATH`: no extra parameter is needed.
- `bs` is installed in a specific folder: indicate that folder with `--baseuser` (ending with `/`), e.g. `--baseuser /home/user/bin/`. The pipeline runs `<baseuser>bs`.

### Working group authentication

Every call to BaseSpace is done as:

```bash
<baseuser>bs -c <basespace_workinggroup> <command>
```

`-c` selects the BaseSpace configuration (credentials) of the working group, stored in `~/.basespace/<basespace_workinggroup>.cfg`. That file must exist for the working group you use. It is created once with:

```bash
bs auth -c FJD          # e.g. for the FJD working group
bs auth -c personal     # e.g. for a personal account
```

You can check that it works with:

```bash
bs -c FJD list projects
```

### Internet access

The BaseSpace processes (`BS_CHECK` and `BS_COPY`) need internet access to reach BaseSpace. If the pipeline sends the tasks to a cluster (e.g. SLURM), make sure that the compute nodes used can reach BaseSpace. You can check it with:

```bash
srun -A <account> -p <partition> -c 1 --mem=1G -t 00:05:00 --pty bs -c FJD list projects
```

### Mapping

BaseSpace only provides FASTQ files, so the download always requires the mapping step (`--mapping`).

## Parameters

| Parameter | Required | Description |
|---|---|---|
| `--basespace_project` | Yes | Name of the BaseSpace project. When set, the FASTQ files are downloaded from BaseSpace and `--input` is not needed. |
| `--basespace_workinggroup` | Yes | BaseSpace working group, used as `bs -c <workinggroup>` in every call (e.g. `FJD`, `personal`). |
| `--basespace_samples` | No | Text file with one sample name per line. If not given, all the samples of the project are used. |
| `--baseuser` | No | Folder where the `bs` binary is installed, ending with `/` (e.g. `/home/user/bin/`). If not given, `bs` from the `PATH` is used. |
| `--samples_cnvs` | No | Text file with the samples whose CNVs are reported. If not given and `--basespace_samples` is used, the samples of `--basespace_samples` are reported. |

Example of `--basespace_samples` file (one sample per line, the names must be exactly the BaseSpace biosample names):

```txt title="samples_basespace.txt"
18-1035-WES024
26-6669-WES024
18-4206-WES024
```

> [!NOTE]
> The sample names must match the BaseSpace biosample names exactly. If the file was edited on Windows, remove the `\r` characters (`sed -i 's/\r$//' samples_basespace.txt`), otherwise the samples will not be found.

## Which samples are downloaded and reported

CNV calling in WES needs a cohort of samples sequenced together to be used as controls. For this reason, when CNV calling is requested (`--svs --ngs_type wes`), all the samples of the project are downloaded and mapped, even if only some samples were requested with `--basespace_samples`. The results are only reported for the requested samples.

| Analysis | `--basespace_samples` | Downloaded and mapped | SNVs called for | CNVs reported for |
|---|---|---|---|---|
| SNVs only | yes | requested samples | requested samples | — |
| CNVs only (`--svs --ngs_type wes`) | yes | **all samples of the project** | — | requested samples |
| SNVs + CNVs | yes | **all samples of the project** | requested samples | requested samples |
| Any | no | all samples of the project | all samples | all samples |

## How it works

1. **`BS_CHECK`** (one task per run)
   - Lists the projects of the working group and checks that `--basespace_project` exists (exact name).
   - Lists all the biosamples of the project and checks that every sample of `--basespace_samples` exists (exact name).
   - Decides which samples are downloaded (`controlsamples.txt`) and which are reported (`samples2analyce.txt`), following the table above.
   - Gets the datasets (`Id,Name`) of the **last appsession** of the project (`datasets.txt`). The last appsession is assumed to be the basecalling/demultiplexing one.
2. **`BS_COPY`** (one task per sample in `controlsamples.txt`)
   - Selects the datasets of the sample from `datasets.txt` (dataset name equal to the sample name or starting with `<sample>_`).
   - Downloads them with `bs -c <workinggroup> download dataset`.
   - Merges all the lanes into `<sample>_R1.fastq.gz` and `<sample>_R2.fastq.gz`.
   - The download is retried up to 3 times; if it still fails, the pipeline stops (a missing sample would change the CNV control cohort).
3. The downloaded reads go directly to FASTQC and mapping, and the rest of the pipeline continues as with a samplesheet.

## Running the pipeline

### SNVs for some samples of a project

```bash
nextflow run CIBERER/CBRA \
   -profile singularity \
   --basespace_project WES024-13-11-2026 \
   --basespace_workinggroup FJD \
   --basespace_samples samples_basespace.txt \
   --baseuser /home/user/bin/ \
   --mapping --variant_calling --run_gatk --annotation \
   --genome GRCh38 \
   --outdir results
```

### CNVs for some samples of a project (all the project is used as controls)

```bash
nextflow run CIBERER/CBRA \
   -profile singularity \
   --basespace_project WES024-13-11-2026 \
   --basespace_workinggroup FJD \
   --basespace_samples samples_basespace.txt \
   --mapping \
   --svs --ngs_type wes --intervals capture.bed \
   --genome GRCh38 \
   --outdir results
```

### Whole project, SNVs and CNVs

```bash
nextflow run CIBERER/CBRA \
   -profile singularity \
   --basespace_project WES024-13-11-2026 \
   --basespace_workinggroup FJD \
   --mapping --variant_calling --run_gatk --annotation \
   --svs --ngs_type wes --intervals capture.bed \
   --genome GRCh38 \
   --outdir results
```

> [!WARNING]
> On the command line the parameters are written as `--param value` (or `--param=value`, with no spaces). `--param = value` does not work: Nextflow takes `=` as the value.

### Using a configuration file

The parameters that do not change between runs (e.g. `--baseuser` and `--basespace_workinggroup`) can be kept in a custom configuration file passed with `-c`. In a configuration file, text values must be quoted:

```groovy title="basespace.config"
params {
    baseuser               = "/home/user/bin/"
    basespace_workinggroup = "FJD"
}
```

```bash
nextflow run CIBERER/CBRA -profile singularity -c basespace.config \
   --basespace_project WES024-13-11-2026 \
   --basespace_samples samples_basespace.txt \
   --mapping --outdir results
```

The parameters given on the command line have priority over the ones in the configuration files.

> [!NOTE]
> Do not set `basespace_project` in the pipeline `nextflow.config`: when it has a value, the pipeline always downloads from BaseSpace and ignores `--input`.

## Output files

```
<outdir>/basespace/
├── projects.txt                  # projects available in the working group
├── controlsamples.txt            # samples downloaded and mapped
├── samples2analyce.txt           # samples whose results are reported
├── datasets.txt                  # BaseSpace datasets (Id,Name) of the last appsession
├── samplesheet_basespace.csv     # CBRA samplesheet with the downloaded FASTQ files
└── fastq/
    ├── <sample>_R1.fastq.gz      # all lanes merged
    └── <sample>_R2.fastq.gz
```

The FASTQ files are copied to `<outdir>` (`publish_dir_mode`), so they are kept after the `work` directory is removed. For big projects (e.g. CNV runs, where the whole project is downloaded) take into account the disk space needed: each FASTQ file is stored both in `work` and in `<outdir>`.

### Re-running without downloading again

`samplesheet_basespace.csv` is a regular CBRA samplesheet pointing to the downloaded FASTQ files:

```csv title="samplesheet_basespace.csv"
sample,fastq_1,fastq_2
18-1035-WES024,<outdir>/basespace/fastq/18-1035-WES024_R1.fastq.gz,<outdir>/basespace/fastq/18-1035-WES024_R2.fastq.gz
18-4206-WES024,<outdir>/basespace/fastq/18-4206-WES024_R1.fastq.gz,<outdir>/basespace/fastq/18-4206-WES024_R2.fastq.gz
26-6669-WES024,<outdir>/basespace/fastq/26-6669-WES024_R1.fastq.gz,<outdir>/basespace/fastq/26-6669-WES024_R2.fastq.gz
```

It can be used to run the pipeline again without downloading from BaseSpace:

```bash
nextflow run CIBERER/CBRA -profile singularity \
   --input <outdir>/basespace/samplesheet_basespace.csv \
   --samples_cnvs <outdir>/basespace/samples2analyce.txt \
   ...
```

> [!NOTE]
> If the BaseSpace run included control samples for CNV calling, the samplesheet contains all of them. For an SNV-only re-run, keep only the rows of the samples you want to analyse.

## Limitations

- Only paired-end data is supported (`<sample>_R1.fastq.gz` and `<sample>_R2.fastq.gz`).
- The datasets are taken from the **last appsession** of the project. If another application was run on the project after the demultiplexing, the datasets may not be the right ones.
- Trio analysis (`--trio_analysis`) is not supported with BaseSpace input, as BaseSpace does not provide the family/pedigree information.
- When control samples are downloaded for CNV calling, SNV calling is restricted to the requested samples, but other steps that use the mapped BAM files (e.g. ExpansionHunter, mosdepth) run for all the downloaded samples.

## Troubleshooting

| Error | Cause / solution |
|---|---|
| `Project '<name>' does not exist in BaseSpace` | The project name must be exact. Check it with `bs -c <workinggroup> list projects`, and check that the project belongs to that working group. |
| `Sample '<name>' does not exist in the project` | The sample name must be the exact biosample name. Check it with `bs -c <workinggroup> list biosample --project-name <project>`, and check the file for `\r` characters or extra spaces. |
| `BS_COPY` fails for a sample | No dataset of the last appsession matches the sample name. Check `<outdir>/basespace/datasets.txt`. |
| Authentication / config errors | `~/.basespace/<workinggroup>.cfg` does not exist or has expired: run `bs auth -c <workinggroup>`. |
| Timeouts / connection errors | The node running the task has no internet access (see [Internet access](#internet-access)). |
| `--basespace_project requires --basespace_workinggroup` | Add `--basespace_workinggroup`. |
| `--basespace_project downloads FASTQ files, so --mapping must be enabled` | Add `--mapping`. |

The files of each task (`.command.sh`, `.command.err`, `.command.out`) are in the task folder inside `work/`, which is shown in the Nextflow log when a process fails.
