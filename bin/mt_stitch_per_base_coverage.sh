#!/usr/bin/env bash
# Stitch GATK's two per-base chrM coverage tables into one, in chrM order (GATK MitochondriaPipeline, CoverageAtEveryBase).
#
# Usage: mt_stitch_per_base_coverage.sh non_control_region.tsv control_region_shifted.tsv > per_base_coverage.tsv
#
#   non_control_region.tsv     : Picard PER_BASE_COVERAGE on the normal chrM, positions 576-16024
#   control_region_shifted.tsv : Picard PER_BASE_COVERAGE on the 8000-shifted chrM, positions 8025-9144
#
# Control-region positions are shifted back as GATK does:  x < 8570 ? x + 8000 : x - 8569
# Output: header, then 1-575 (from the shifted table), 576-16024, then 16025-16569 (from the shifted table).
# Reads the two input files only and writes to standard output.
set -euo pipefail

non_control="$1"
control_shifted="$2"

header=$(head -n 1 "$non_control")
pos_col=$(printf '%s\n' "$header" | tr '\t' '\n' | grep -n -x 'pos' | cut -d: -f1)
if [ -z "$pos_col" ]; then
    echo "No 'pos' column in $non_control" >&2
    exit 1
fi
if [ "$(head -n 1 "$control_shifted")" != "$header" ]; then
    echo "The two coverage tables have different headers" >&2
    exit 1
fi

printf '%s\n' "$header"

# beginning of chrM (1-575), from the shifted table
awk -F '\t' -v OFS='\t' -v p="$pos_col" 'NR > 1 { x = $p + 0; $p = (x < 8570) ? x + 8000 : x - 8569; if ($p + 0 < 8000) print }' "$control_shifted"

# non-control region (576-16024)
awk 'NR > 1' "$non_control"

# end of chrM (16025-16569), from the shifted table
awk -F '\t' -v OFS='\t' -v p="$pos_col" 'NR > 1 { x = $p + 0; $p = (x < 8570) ? x + 8000 : x - 8569; if ($p + 0 > 8000) print }' "$control_shifted"
