#!/usr/bin/env bash
# Wrapper script to launch the CUT&RUN Nextflow pipeline for this experiment.
# Defaults to `-resume` so retries and newly enabled steps reuse cached work.
# Options:
#   --fresh, --no-resume  Omit `-resume` to force a clean run from scratch.
#   [nextflow args...]    Any other arguments are forwarded directly to Nextflow.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${SCRIPT_DIR}"

email="$(sed -nE "s/^[[:space:]]*email[[:space:]]*=[[:space:]]*[\"']([^\"']+)[\"'].*/\1/p" config/experiment.config | head -n 1)"

# Default to -resume; pass --no-resume or --fresh to force a clean run
resume_flag=(-resume)
args=()
if [[ $# -gt 0 ]]; then
    for arg in "$@"; do
        case "${arg}" in
            --no-resume|--fresh) resume_flag=() ;;
            *) args+=("${arg}") ;;
        esac
    done
fi

nextflow -c config/experiment.config run ../Cut_And_Run_Nextflow \
    ${resume_flag[@]+"${resume_flag[@]}"} \
    -N "${email}" \
    ${args[@]+"${args[@]}"}
