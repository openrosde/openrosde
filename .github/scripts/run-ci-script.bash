#!/bin/bash

# This script runs a script of 'ci/' in a job of GitHub Actions, with the variables that the scripts read set from those of GitHub Actions, so that the scripts themselves know no CI system.
# The registry of the images is 'OPENROSDE_CI_REGISTRY_IMAGE', which the workflow sets in one place, such as 'ghcr.io/openrosde', and a run pushes its images as 'pipeline-<run-id>', which every attempt of the run shares.
# The branch or tag of the run is slugged into lowercase letters, digits, and dashes, and the message of its commit is read from the checkout, so that 'ci/build-ci-image.bash' tags and reuses the images.
# 'OPENROSDE_CI_IMAGE_REGISTRY' and 'OPENROSDE_CI_IMAGE_TAG', where the test jobs read the images, keep a value that the workflow sets, and default to the images of the run.
#
# Usage: bash ./.github/scripts/run-ci-script.bash <script> [<argument> ...]
#
# <script>:   Script of 'ci/' to run, such as './ci/build-ci-image.bash'.
# <argument>: Arguments of that script.

################################################################################

# Check that this runs in a job of GitHub Actions, with the registry named.
if [ -z "${GITHUB_RUN_ID}" ] || [ -z "${OPENROSDE_CI_REGISTRY_IMAGE}" ]; then
  echo "Error: This script runs in a job of GitHub Actions, with 'OPENROSDE_CI_REGISTRY_IMAGE' set to the registry of the images, such as 'ghcr.io/openrosde'."
  exit 1
fi
if [ ! -f "$1" ]; then
  echo "Error: The script '$1' does not exist."
  exit 1
fi

################################################################################

# Set the variables that the scripts of 'ci/' read.
export OPENROSDE_CI_REGISTRY_IMAGE
export OPENROSDE_CI_RUN_ID="${GITHUB_RUN_ID}"
export OPENROSDE_CI_COMMIT_SHA="${GITHUB_SHA}"
export OPENROSDE_CI_REPOSITORY_URL="${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}"
OPENROSDE_CI_REF_SLUG="$(echo "${GITHUB_REF_NAME}" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9]/-/g' | cut -c1-63 | sed -e 's/^-*//' -e 's/-*$//')"
export OPENROSDE_CI_REF_SLUG
OPENROSDE_CI_COMMIT_MESSAGE="$(git log -n 1 --pretty=format:%B HEAD 2> /dev/null)"
export OPENROSDE_CI_COMMIT_MESSAGE

# Read the images of the run, unless the workflow names others.
export OPENROSDE_CI_IMAGE_REGISTRY="${OPENROSDE_CI_IMAGE_REGISTRY:-${OPENROSDE_CI_REGISTRY_IMAGE}}"
export OPENROSDE_CI_IMAGE_TAG="${OPENROSDE_CI_IMAGE_TAG:-pipeline-${OPENROSDE_CI_RUN_ID}}"

################################################################################

# Run the script with its arguments.
exec bash "$@"
