#!/bin/bash

# This script generates a Docker image with the relevant settings for the [docker-project].
#
# Usage: bash ./BUILD-DOCKER-IMAGE.bash [docker-project]
#
# [docker-project]: Used to name the Docker container and control the build strategy.
#                   Special values:
#                   - 'local': Build current platform image with cache (fast iteration on local machine).
#                   Otherwise, try to pull from registry, fall back to build with cache if pull fails, as far as 'OPENROSDE_DOCKER_BUILD_FALLBACK' allows.
#                   Default value is '$USER'.
#
# It stops at the first image that fails to build, with the exit code of that build, and then leaves the container as it was.
# It refuses while a 'tmux' session or a launch file runs in the container, which it stops and removes once the images are built.

################################################################################

# Load the OpenRoSDE environment variables.
source ./scripts/load-openrosde-env.bash "$1"

# Load the function that tells whether a launch file runs in a container.
source ./scripts/find-running-launches.bash

# Check that 'OPENROSDE_DOCKER_BUILD_FALLBACK' names which images may be built when their pull fails, before anything is stopped or pulled.
if [ "${OPENROSDE_DOCKER_BUILD_FALLBACK}" != "true" ] && [ "${OPENROSDE_DOCKER_BUILD_FALLBACK}" != "platform" ] && [ "${OPENROSDE_DOCKER_BUILD_FALLBACK}" != "false" ]; then
  echo "Error: 'OPENROSDE_DOCKER_BUILD_FALLBACK' is '${OPENROSDE_DOCKER_BUILD_FALLBACK}', but it must be 'true', 'platform', or 'false'."
  exit 1
fi

# Run one step of the build, named by the first argument, and stop with its exit code when it fails, so that no program takes a failed build for a success.
function openrosde-run-build-step () {
  local OPENROSDE_BUILD_STEP_EXIT_CODE=0
  "${@:2}" || OPENROSDE_BUILD_STEP_EXIT_CODE=$?
  if [ "${OPENROSDE_BUILD_STEP_EXIT_CODE}" -ne 0 ]; then
    echo "Error: The build of $1 failed with the exit code ${OPENROSDE_BUILD_STEP_EXIT_CODE}." >&2
    exit "${OPENROSDE_BUILD_STEP_EXIT_CODE}"
  fi
}

################################################################################

# Refuse while the 'tmux' session of the container runs, or a launch file outside it, which may drive a real robot and would end with the container.
function openrosde-refuse-running-container () {
  if tmux has-session -t "=${OPENROSDE_DOCKER_CONTAINER%-1}" > /dev/null 2>&1; then
    echo "Error: The 'tmux' session '${OPENROSDE_DOCKER_CONTAINER%-1}' still runs, and a build would stop its container." >&2
    echo "Close it with './openrosde close --project ${OPENROSDE_DOCKER_PROJECT}' first." >&2
    exit 1
  fi
  if openrosde-container-runs-launch-file "${OPENROSDE_DOCKER_CONTAINER}"; then
    echo "Error: A launch file still runs in the container '${OPENROSDE_DOCKER_CONTAINER}', and a build would stop it." >&2
    openrosde-print-launch-stop-advice "${OPENROSDE_DOCKER_CONTAINER}" >&2
    exit 1
  fi
}
openrosde-refuse-running-container

################################################################################

# Determine build strategy based on the Docker project name.
# - 'local': Build current platform image with cache (fast iteration on local machine).
# Otherwise, try to pull from registry, fall back to build with cache if pull fails, as far as 'OPENROSDE_DOCKER_BUILD_FALLBACK' allows.
# The CI builds and publishes the base and platform images itself, as '.github/workflows/ci.yml' describes.
# The Docker layers of the active extensions are built locally on top of the platform image by 'scripts/build-extension-layers.bash', and the script stops if one fails.
if [[ "${OPENROSDE_DOCKER_PROJECT}" == "local" ]]; then
  # Build current platform, extension, and user images with cache (fast rebuild for local development).
  openrosde-run-build-step "the base image" docker compose -p ${OPENROSDE_DOCKER_PROJECT} -f ./docker/docker-compose.yaml build openrosde-base
  openrosde-run-build-step "the platform image" docker compose -p ${OPENROSDE_DOCKER_PROJECT} -f ./docker/docker-compose.yaml build openrosde-platform
  source ./scripts/build-extension-layers.bash "${OPENROSDE_DOCKER_REGISTRY}/${OPENROSDE_ROBOT_PLATFORM}-devel:${OPENROSDE_DOCKER_IMAGE_TAG}" || exit 1
  openrosde-run-build-step "the user overlay" docker compose -p ${OPENROSDE_DOCKER_PROJECT} -f ./docker/docker-compose.yaml build openrosde
else
  # The registry of the public project needs no login, so the images are pulled anonymously.
  # Try to pull from registry, fall back to build with cache if pull fails: the base image only with 'OPENROSDE_DOCKER_BUILD_FALLBACK=true', and the platform image with 'true' or 'platform'.
  # Otherwise a failed pull stops the script, so that a CI job fails rather than building the base image for hours.
  docker compose -p ${OPENROSDE_DOCKER_PROJECT} -f ./docker/docker-compose.yaml pull openrosde-base
  if [[ "$?" -ne "0" ]]; then
    if [ "${OPENROSDE_DOCKER_BUILD_FALLBACK}" != "true" ]; then
      echo "Error: The pull of '${OPENROSDE_DOCKER_REGISTRY}/${OPENROSDE_BASE_IMAGE_NAME}:${OPENROSDE_DOCKER_IMAGE_TAG}' failed, and 'OPENROSDE_DOCKER_BUILD_FALLBACK=${OPENROSDE_DOCKER_BUILD_FALLBACK}' does not build it locally."
      exit 1
    fi
    openrosde-run-build-step "the base image" docker compose -p ${OPENROSDE_DOCKER_PROJECT} -f ./docker/docker-compose.yaml build openrosde-base
  fi
  docker compose -p ${OPENROSDE_DOCKER_PROJECT} -f ./docker/docker-compose.yaml pull openrosde-platform
  if [[ "$?" -ne "0" ]]; then
    if [ "${OPENROSDE_DOCKER_BUILD_FALLBACK}" = "false" ]; then
      echo "Error: The pull of '${OPENROSDE_DOCKER_REGISTRY}/${OPENROSDE_ROBOT_PLATFORM}-devel:${OPENROSDE_DOCKER_IMAGE_TAG}' failed, and 'OPENROSDE_DOCKER_BUILD_FALLBACK=false' does not build it locally."
      exit 1
    fi
    openrosde-run-build-step "the platform image" docker compose -p ${OPENROSDE_DOCKER_PROJECT} -f ./docker/docker-compose.yaml build openrosde-platform
  fi
  # Always build the Docker layers of the active extensions and the user overlay ('openrosde' service) locally on top of the platform image.
  source ./scripts/build-extension-layers.bash "${OPENROSDE_DOCKER_REGISTRY}/${OPENROSDE_ROBOT_PLATFORM}-devel:${OPENROSDE_DOCKER_IMAGE_TAG}" || exit 1
  openrosde-run-build-step "the user overlay" docker compose -p ${OPENROSDE_DOCKER_PROJECT} -f ./docker/docker-compose.yaml build openrosde
fi

################################################################################

# Stop and remove the Docker container if it exists already, matched by its whole name, since Docker matches any part of a name otherwise.
# This comes after the builds, so that a pull or a build that fails leaves the container and what was installed in it, and checks again what runs in it, since a build may take long.
OPENROSDE_EXISTING_DOCKER_CONTAINER_ID=$(docker ps -aq --filter "name=^${OPENROSDE_DOCKER_CONTAINER}$")
if [ ! -z "${OPENROSDE_EXISTING_DOCKER_CONTAINER_ID}" ]; then
  openrosde-refuse-running-container
  echo "Stop the container ${OPENROSDE_DOCKER_CONTAINER} with ID: ${OPENROSDE_EXISTING_DOCKER_CONTAINER_ID}."
  docker stop ${OPENROSDE_EXISTING_DOCKER_CONTAINER_ID}
  echo "Remove the container ${OPENROSDE_DOCKER_CONTAINER} with ID: ${OPENROSDE_EXISTING_DOCKER_CONTAINER_ID}."
  docker rm ${OPENROSDE_EXISTING_DOCKER_CONTAINER_ID}
fi

################################################################################

# Give every mesh of the workspaces its GLB with the converter of the base image, for the file service that serves the robot model to clients of 'rosbridge', as 'docs/robot-models.md' describes.
# The meshes installed in the images got theirs when the user overlay was built.
openrosde-run-build-step "the GLB files of the robot meshes" bash ./scripts/generate-mesh-glbs.bash "${OPENROSDE_DOCKER_REGISTRY}/${OPENROSDE_BASE_IMAGE_NAME}:${OPENROSDE_DOCKER_IMAGE_TAG}"
