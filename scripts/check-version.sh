#!/usr/bin/env bash
# Check that a package version matches the format of its release stage.
#
# Usage: scripts/check-version.sh <development|release> <version>
#   development  X.X.X.XXXX  (pull requests into develop)
#   release      X.X.X       (pull requests into release/X.X.X, TEST, PROD)
#
# Exits 0 when the version matches, 1 when it does not, 2 on bad usage.
set -euo pipefail

readonly DEVELOPMENT_PATTERN='^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$'
readonly RELEASE_PATTERN='^[0-9]+\.[0-9]+\.[0-9]+$'

main() {
  if [[ "$#" -ne 2 ]]; then
    echo "Usage: $0 <development|release> <version>" >&2
    exit 2
  fi
  local stage="$1"
  local version="$2"
  local pattern
  local format

  case "$stage" in
    development)
      pattern="$DEVELOPMENT_PATTERN"
      format='X.X.X.XXXX'
      ;;
    release)
      pattern="$RELEASE_PATTERN"
      format='X.X.X'
      ;;
    *)
      echo "Unknown release stage '${stage}' (expected development or release)" >&2
      exit 2
      ;;
  esac

  if [[ ! "$version" =~ $pattern ]]; then
    echo "Invalid version '${version}': ${stage} requires the ${format} format" >&2
    exit 1
  fi
  echo "Version '${version}' is a valid ${stage} version."
}

main "$@"
