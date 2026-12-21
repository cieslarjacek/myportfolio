#!/usr/bin/env bash
# Verify the attestations of a container image and print its digest.
#
# Usage: scripts/verify-image.sh <registry>/<owner>/<name>:<tag>
#
# Resolves the tag to the digest it points to now, then checks with
# "gh attestation verify" that this digest has a SLSA build provenance and a
# CycloneDX SBOM attestation, both signed by this repository's CD workflow.
# Prints only the digest on stdout, so callers can deploy or copy exactly the
# verified image; progress goes to stderr.
#
# Needs: docker buildx (logged in to the registry), gh with GH_TOKEN, and
# GITHUB_REPOSITORY (owner/name), as set in GitHub Actions.
set -euo pipefail

readonly SIGNER_WORKFLOW_PATH=".github/workflows/cd.yaml"
readonly SBOM_PREDICATE_TYPE="https://cyclonedx.org/bom"
readonly DIGEST_PATTERN='^sha256:[0-9a-f]{64}$'

# Prints the index digest that an image reference points to in the registry.
resolve_digest() {
  local image_ref="$1"
  docker buildx imagetools inspect "$image_ref" | awk '/^Digest:/ {print $2; exit}'
}

main() {
  if [[ "$#" -ne 1 ]]; then
    echo "Usage: $0 <registry>/<owner>/<name>:<tag>" >&2
    exit 2
  fi
  local image_ref="$1"
  local repository="${image_ref%:*}"
  local digest
  : "${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is not set}"

  digest=$(resolve_digest "$image_ref")
  if [[ ! "$digest" =~ $DIGEST_PATTERN ]]; then
    echo "Image not found or no digest: ${image_ref}" >&2
    exit 1
  fi
  echo "${image_ref} is ${digest}" >&2

  local signer_workflow="${GITHUB_REPOSITORY}/${SIGNER_WORKFLOW_PATH}"
  echo "Verifying build provenance..." >&2
  gh attestation verify "oci://${repository}@${digest}" \
    --repo "$GITHUB_REPOSITORY" \
    --signer-workflow "$signer_workflow" >&2
  echo "Verifying SBOM..." >&2
  gh attestation verify "oci://${repository}@${digest}" \
    --repo "$GITHUB_REPOSITORY" \
    --signer-workflow "$signer_workflow" \
    --predicate-type "$SBOM_PREDICATE_TYPE" >&2

  echo "$digest"
}

main "$@"
