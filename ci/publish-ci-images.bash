#!/bin/bash

# This script publishes the images of the pipeline under the name of its branch, 'dev' or 'main', or of its release tag, 'vX.Y.Z', by retagging them on the registry without downloading them.
# It never replaces the images of a release once all of them are published, while a run that stopped halfway may publish the rest.
# Nothing removes the tags of the runs, 'pipeline-<run-id>', from the registry yet.
#
# Usage: bash ./ci/publish-ci-images.bash <tag> <image-name> [<image-name> ...]
#
# <tag>:        Tag to publish, 'dev', 'main', or a release 'vX.Y.Z', such as 'v3.0.0'.
# <image-name>: Names of the images under '${OPENROSDE_CI_REGISTRY_IMAGE}', such as 'openrosde-base-ros1' and 'ur5e-ros1-devel'.

################################################################################

# Refuse any tag other than 'dev', 'main', and a release 'vX.Y.Z', which are the only ones the registry keeps.
if [ "$1" != "dev" ] && [ "$1" != "main" ] && ! [[ "$1" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Error: Only 'dev', 'main', and a release 'vX.Y.Z' are published, not '$1'."
  exit 1
fi

################################################################################

# Refuse a release whose images are all published already, which a run started again would otherwise replace with images of another build.
if [[ "$1" = v* ]]; then
  OPENROSDE_CI_RELEASE_IS_PUBLISHED=true
  for OPENROSDE_CI_IMAGE_NAME in "${@:2}"; do
    docker buildx imagetools inspect "${OPENROSDE_CI_REGISTRY_IMAGE}/${OPENROSDE_CI_IMAGE_NAME}:$1" > /dev/null 2>&1 || OPENROSDE_CI_RELEASE_IS_PUBLISHED=false
  done
  if [ "${OPENROSDE_CI_RELEASE_IS_PUBLISHED}" = "true" ]; then
    echo "Error: The images of the release '$1' are published already, and a release never changes."
    exit 1
  fi
fi

# Retag every image of the pipeline.
for OPENROSDE_CI_IMAGE_NAME in "${@:2}"; do
  echo "Publishing '${OPENROSDE_CI_REGISTRY_IMAGE}/${OPENROSDE_CI_IMAGE_NAME}:$1'..."
  docker buildx imagetools create \
    --tag "${OPENROSDE_CI_REGISTRY_IMAGE}/${OPENROSDE_CI_IMAGE_NAME}:$1" \
    "${OPENROSDE_CI_REGISTRY_IMAGE}/${OPENROSDE_CI_IMAGE_NAME}:pipeline-${OPENROSDE_CI_RUN_ID}" || exit 1
done
