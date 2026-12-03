#!/usr/bin/env bash
# ==============================================================================
# On-Demand Release Tagger for Cut_And_Run_Nextflow
# ==============================================================================
# Validates working tree and Nextflow syntax, syncs manifest.version in
# nextflow.config, creates an annotated SemVer git tag, and optionally pushes.
#
# Usage:
#   .agents/skills/tag-release/scripts/tag_release.sh <version> "<message>" [--push] [--dry-run]
#
# Examples:
#   .agents/skills/tag-release/scripts/tag_release.sh v1.0.0 "Initial HPC release" --dry-run
#   .agents/skills/tag-release/scripts/tag_release.sh v1.0.0 "Initial HPC release"
#   .agents/skills/tag-release/scripts/tag_release.sh 1.1.0 "Add provenance snapshots" --push
# ==============================================================================

set -euo pipefail

usage() {
    echo "Usage: $0 <version> \"<message>\" [--push] [--dry-run]" >&2
    exit 1
}

if [[ $# -lt 2 ]]; then
    usage
fi

RAW_VERSION="$1"
MESSAGE="$2"
shift 2

PUSH=false
DRY_RUN=false

if [[ $# -gt 0 ]]; then
    for arg in "$@"; do
        case "${arg}" in
            --push)    PUSH=true ;;
            --dry-run) DRY_RUN=true ;;
            -h|--help) usage ;;
            *)
                echo "Error: Unknown option '${arg}'" >&2
                usage
                ;;
        esac
    done
fi

MANIFEST_VERSION="${RAW_VERSION#v}"
TAG="v${MANIFEST_VERSION}"

if [[ ! "${MANIFEST_VERSION}" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
    echo "Error: Version '${RAW_VERSION}' is not valid SemVer (expected e.g. v1.0.0 or 1.0.0)." >&2
    exit 1
fi

if [[ -z "${MESSAGE}" ]]; then
    echo "Error: Release message cannot be empty." >&2
    exit 1
fi

REPO_ROOT="$(git rev-parse --show-toplevel)"
cd "${REPO_ROOT}"

# 1. Verify clean working tree
if [[ -n "$(git status --porcelain)" ]]; then
    echo "Error: Working tree is not clean. Commit or stash changes before tagging." >&2
    git status -sb >&2
    exit 1
fi

# 2. Verify tag does not already exist
if git rev-parse -q --verify "refs/tags/${TAG}" >/dev/null; then
    echo "Error: Tag '${TAG}' already exists." >&2
    exit 1
fi

# 3. Verify Nextflow syntax before tagging
if command -v nextflow >/dev/null 2>&1; then
    echo "-> Running nextflow lint ."
    nextflow lint .
else
    echo "Warning: nextflow not found in PATH; skipping nextflow lint." >&2
fi

# 4. Check and sync manifest.version in nextflow.config
CURRENT_MANIFEST="$(sed -nE "s/^[[:space:]]*version[[:space:]]*=[[:space:]]*'([^']+)'.*/\1/p" nextflow.config | head -n 1)"
NEEDS_BUMP=false
if [[ "${CURRENT_MANIFEST}" != "${MANIFEST_VERSION}" ]]; then
    NEEDS_BUMP=true
fi

echo "========================================================================"
echo " Release Tag Plan"
echo "------------------------------------------------------------------------"
echo " Branch           : $(git rev-parse --abbrev-ref HEAD)"
echo " HEAD Commit      : $(git rev-parse --short HEAD)"
echo " Manifest Version : ${CURRENT_MANIFEST:-<unset>} -> ${MANIFEST_VERSION}"
echo " Git Tag          : ${TAG}"
echo " Message          : ${MESSAGE}"
echo " Push to origin   : ${PUSH}"
echo " Dry Run          : ${DRY_RUN}"
echo "========================================================================"

if [[ "${DRY_RUN}" == "true" ]]; then
    if [[ "${NEEDS_BUMP}" == "true" ]]; then
        echo "[dry-run] Would update manifest.version in nextflow.config to '${MANIFEST_VERSION}' and commit."
    fi
    echo "[dry-run] Would create annotated tag: git tag -a \"${TAG}\" -m \"${MESSAGE}\""
    if [[ "${PUSH}" == "true" ]]; then
        echo "[dry-run] Would push: git push origin HEAD --follow-tags"
    fi
    exit 0
fi

if [[ "${NEEDS_BUMP}" == "true" ]]; then
    tmp_cfg="$(mktemp)"
    awk -v ver="${MANIFEST_VERSION}" '
        BEGIN { updated = 0 }
        !updated && /^[[:space:]]*version[[:space:]]*=[[:space:]]*'\''[^'\'']*'\''/ {
            sub(/'\''[^'\'']*'\''/, "'\''" ver "'\''")
            updated = 1
        }
        { print }
        END {
            if (!updated) {
                exit 2
            }
        }
    ' nextflow.config > "${tmp_cfg}"
    mv "${tmp_cfg}" nextflow.config
    git add nextflow.config
    git commit -m "chore(release): bump manifest.version to ${MANIFEST_VERSION}"
fi

git tag -a "${TAG}" -m "${MESSAGE}"
echo "-> Created annotated tag ${TAG} at $(git rev-parse --short HEAD)"

if [[ "${PUSH}" == "true" ]]; then
    git push origin HEAD --follow-tags
    echo "-> Pushed branch and tag ${TAG} to origin"
else
    echo "-> Tag created locally. Push when ready with:"
    echo "   git push origin HEAD --follow-tags"
fi
