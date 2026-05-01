#!/bin/bash
set -euo pipefail

for com_file in *.com; do
    [ -e "$com_file" ] || {
        echo "No .com files found."
        exit 1
    }

    sbatch --job-name="${com_file%.com}" ~/modeling_scripts/subg16.sbatch "$com_file"
done
