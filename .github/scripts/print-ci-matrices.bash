#!/bin/bash

# This script prints the matrices of the jobs of the CI, as lines of 'GITHUB_OUTPUT': one image job per platform, one test job per setup, and the test jobs of the core alone on ROS 1 and on ROS 2, with the check of the robot model through a 'rosbridge' that fragments.
# The platforms and the setups are found by name, in the core and in the extensions that 'ci/clone-extensions.bash' cloned, as 'scripts/list-robot-platforms.bash' and 'scripts/list-robot-setups.bash' list them, so adding one changes nothing here.
# It prints three lines:
#   platforms=<array>: one JSON object per image job of a platform, with 'job', 'platform', 'root', the folder that holds the platform, 'base', its base image, and 'sources', the folders that define its base image.
#   tests=<array>: one JSON object per test job, with 'job', 'setup', 'model-args', and the 'platform', 'root', and 'base' of the platform it runs, which are empty for the core alone.
#   platform-images=<names>: the platform images that the publish job publishes, separated by spaces.
# When 'OPENROSDE_CI_EXTENSION_OVERRIDE' names an extension to test at another version, the matrices hold only the setups that activate that extension, with the extensions of 'OPENROSDE_CI_EXTRA_EXTENSIONS' added to those they list, and only their platforms.
# 'OPENROSDE_CI_SETUPS' then keeps the setups that it names alone, separated by spaces, by their names of today or of before 'ros1' and 'ros2', and one that does not activate the extension fails the script rather than being left out in silence.
# It fails on any value with a character other than letters, digits, and '_.,/ -', since the workflows pass every value on to the scripts of the CI.
#
# Usage: bash ./.github/scripts/print-ci-matrices.bash

# Let ShellCheck pass over the files that this script sources, whose paths depend on the platform.
# shellcheck disable=SC1090,SC1091

################################################################################

# Resolve the repository root directory relative to this script.
OPENROSDE_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

# Refuse a variable of the pipeline whose value does not match its format, given as a regular expression and in words, since the scripts source it.
function openrosde-ci-check-variable-format () {
  if ! [[ "${!1}" =~ $2 ]]; then
    echo "Error: '$1' $3, but it is '${!1}'." >&2
    exit 1
  fi
}
openrosde-ci-check-variable-format OPENROSDE_CI_EXTENSION_OVERRIDE '^([A-Za-z0-9_.-]+=[A-Za-z0-9][A-Za-z0-9._/-]*@[0-9a-f]{40})?$' "must read '<name>=<branch>@<commit>', with the full hash of the commit"
openrosde-ci-check-variable-format OPENROSDE_CI_EXTRA_EXTENSIONS '^[A-Za-z0-9_. -]*$' "may hold only folder names separated by spaces"
openrosde-ci-check-variable-format OPENROSDE_CI_SETUPS '^[A-Za-z0-9_. -]*$' "may hold only names of setups separated by spaces"

# List the platforms and the setups, found by name, and fail when a listing fails, such as for a template that declares its setup with quotes, which would otherwise drop out of the pipeline.
OPENROSDE_CI_PLATFORM_NAMES="$(bash "${OPENROSDE_ROOT_DIR}/scripts/list-robot-platforms.bash")" || {
  echo "Error: 'scripts/list-robot-platforms.bash' failed, so the pipeline would leave out a platform." >&2
  exit 1
}
OPENROSDE_CI_SETUP_NAMES="$(bash "${OPENROSDE_ROOT_DIR}/scripts/list-robot-setups.bash")" || {
  echo "Error: 'scripts/list-robot-setups.bash' failed, so the pipeline would leave out a setup." >&2
  exit 1
}

# Name the folder of the extension to test at another version, if any.
OPENROSDE_CI_OVERRIDE_DIR=""
if [ -n "${OPENROSDE_CI_EXTENSION_OVERRIDE}" ]; then
  OPENROSDE_CI_OVERRIDE_DIR="${OPENROSDE_ROOT_DIR}/extensions/${OPENROSDE_CI_EXTENSION_OVERRIDE%%=*}"
fi

# Print the base image of the ROS of a platform, 'openrosde-base-ros1' or 'openrosde-base-ros2', as the loader names it from the template of the platform.
function openrosde-ci-describe-platform-base () {
  (
    source "${OPENROSDE_ROOT_DIR}/.env"
    source "${OPENROSDE_ROOT_DIR}/scripts/load-extension-paths.bash" "${OPENROSDE_ROOT_DIR}"
    source "$(openrosde-find-extension-file "env/$1.env")"
    source "${OPENROSDE_ROOT_DIR}/scripts/load-extension-paths.bash" "${OPENROSDE_ROOT_DIR}"
    echo "${OPENROSDE_BASE_IMAGE_NAME}"
  )
}

# Print the platform of a setup, the folder that holds the platform, and the active folders of the setup, one per line, as the loader resolves them with the extensions of 'OPENROSDE_CI_EXTRA_EXTENSIONS' added.
function openrosde-ci-describe-setup () {
  (
    source "${OPENROSDE_ROOT_DIR}/.env"
    source "${OPENROSDE_ROOT_DIR}/scripts/load-extension-paths.bash" "${OPENROSDE_ROOT_DIR}"
    source "$(openrosde-find-extension-file "env/$1.env")"
    OPENROSDE_ROBOT_EXTENSIONS="${OPENROSDE_ROBOT_EXTENSIONS} ${OPENROSDE_CI_EXTRA_EXTENSIONS}"
    source "${OPENROSDE_ROOT_DIR}/scripts/load-extension-paths.bash" "${OPENROSDE_ROOT_DIR}"
    echo "${OPENROSDE_ROBOT_PLATFORM}"
    echo "${OPENROSDE_ROBOT_PLATFORM_ROOT_DIR}"
    printf '%s\n' "${OPENROSDE_ACTIVE_ROOT_DIRS[@]}"
  )
}

# Load the functions of the loader, which find the folder of a platform and translate an old name.
source "${OPENROSDE_ROOT_DIR}/scripts/load-extension-paths.bash" "${OPENROSDE_ROOT_DIR}"

################################################################################

# Keep every setup, or only those that activate the extension of the override, and the platforms they run.
OPENROSDE_CI_TESTED_SETUPS=""
OPENROSDE_CI_TESTED_PLATFORMS=""
for OPENROSDE_CI_SETUP_NAME in ${OPENROSDE_CI_SETUP_NAMES}; do
  OPENROSDE_CI_SETUP_DESCRIPTION="$(openrosde-ci-describe-setup "${OPENROSDE_CI_SETUP_NAME}")"
  OPENROSDE_CI_SETUP_PLATFORM="$(echo "${OPENROSDE_CI_SETUP_DESCRIPTION}" | sed -n 1p)"
  if ! echo "${OPENROSDE_CI_PLATFORM_NAMES}" | grep -qxF -e "${OPENROSDE_CI_SETUP_PLATFORM}"; then
    echo "Error: The setup '${OPENROSDE_CI_SETUP_NAME}' runs the platform '${OPENROSDE_CI_SETUP_PLATFORM}', which neither the core nor a cloned extension declares." >&2
    exit 1
  fi
  if [ -n "${OPENROSDE_CI_OVERRIDE_DIR}" ] && ! echo "${OPENROSDE_CI_SETUP_DESCRIPTION}" | sed 1,2d | grep -q -x -F -e "${OPENROSDE_CI_OVERRIDE_DIR}" && ! echo "${OPENROSDE_CI_SETUP_DESCRIPTION}" | sed 1,2d | grep -q -F -e "${OPENROSDE_CI_OVERRIDE_DIR}/"; then
    continue
  fi
  OPENROSDE_CI_TESTED_SETUPS="${OPENROSDE_CI_TESTED_SETUPS}${OPENROSDE_CI_SETUP_NAME} ${OPENROSDE_CI_SETUP_PLATFORM}"$'\n'
done
if [ -n "${OPENROSDE_CI_OVERRIDE_DIR}" ]; then
  if [ -z "${OPENROSDE_CI_TESTED_SETUPS}" ]; then
    echo "Error: No setup activates the extension '${OPENROSDE_CI_EXTENSION_OVERRIDE%%=*}' of 'OPENROSDE_CI_EXTENSION_OVERRIDE', so nothing would test it: name it in 'OPENROSDE_CI_EXTRA_EXTENSIONS' to add it to every setup." >&2
    exit 1
  fi
  # Keep only the setups that 'OPENROSDE_CI_SETUPS' names, if any.
  if [ -n "${OPENROSDE_CI_SETUPS}" ]; then
    OPENROSDE_CI_KEPT_SETUPS=""
    for OPENROSDE_CI_SETUP_NAME in ${OPENROSDE_CI_SETUPS}; do
      OPENROSDE_CI_SETUP_NAME="$(openrosde-translate-requested-name "${OPENROSDE_CI_SETUP_NAME}")"
      if ! OPENROSDE_CI_KEPT_SETUP="$(printf '%s' "${OPENROSDE_CI_TESTED_SETUPS}" | awk -v name="${OPENROSDE_CI_SETUP_NAME}" '$1 == name { print; found = 1 } END { exit !found }')"; then
        echo "Error: No setup of the core or of a cloned extension that activates '${OPENROSDE_CI_EXTENSION_OVERRIDE%%=*}' is named '${OPENROSDE_CI_SETUP_NAME}', which 'OPENROSDE_CI_SETUPS' names." >&2
        exit 1
      fi
      OPENROSDE_CI_KEPT_SETUPS="${OPENROSDE_CI_KEPT_SETUPS}${OPENROSDE_CI_KEPT_SETUP}"$'\n'
    done
    OPENROSDE_CI_TESTED_SETUPS="$(printf '%s' "${OPENROSDE_CI_KEPT_SETUPS}" | sort -u)"$'\n'
  fi
  OPENROSDE_CI_TESTED_PLATFORMS="$(printf '%s' "${OPENROSDE_CI_TESTED_SETUPS}" | awk '{ print $2 }' | sort -u)"
else
  OPENROSDE_CI_TESTED_PLATFORMS="${OPENROSDE_CI_PLATFORM_NAMES}"
fi

################################################################################

# Print one JSON object from pairs of a key and a value, and fail on a value with a character that the workflows do not pass on, which also needs no escape in JSON.
function openrosde-ci-print-json-object () {
  local OPENROSDE_CI_JSON_OBJECT=""
  while [ "$#" -gt 0 ]; do
    if ! [[ "$2" =~ ^[A-Za-z0-9_.,/\ -]*$ ]]; then
      echo "Error: The value '$2' of '$1' holds a character that the workflows do not pass on." >&2
      return 1
    fi
    OPENROSDE_CI_JSON_OBJECT="${OPENROSDE_CI_JSON_OBJECT}${OPENROSDE_CI_JSON_OBJECT:+,}\"$1\":\"$2\""
    shift 2
  done
  echo "{${OPENROSDE_CI_JSON_OBJECT}}"
}

# Print the folder that holds a platform, given from the repository root, or '.' for the core.
function openrosde-ci-print-platform-root () {
  local OPENROSDE_CI_PLATFORM_ROOT_DIR
  OPENROSDE_CI_PLATFORM_ROOT_DIR="$(openrosde-find-platform-root-dir "$1")"
  OPENROSDE_CI_PLATFORM_ROOT_DIR="${OPENROSDE_CI_PLATFORM_ROOT_DIR#"${OPENROSDE_ROOT_DIR}"}"
  OPENROSDE_CI_PLATFORM_ROOT_DIR="${OPENROSDE_CI_PLATFORM_ROOT_DIR#/}"
  if [ -z "${OPENROSDE_CI_PLATFORM_ROOT_DIR}" ]; then
    OPENROSDE_CI_PLATFORM_ROOT_DIR="."
  fi
  echo "${OPENROSDE_CI_PLATFORM_ROOT_DIR}"
}

# List the image job of every platform, built from the folder that holds it on the base image of the ROS that its template declares.
# The sources of a base image are its folder and 'docker/openrosde-base', whose helper scripts and converter of robot meshes both base images copy.
OPENROSDE_CI_PLATFORM_JOBS=""
OPENROSDE_CI_PLATFORM_IMAGES=""
for OPENROSDE_PLATFORM_NAME in ${OPENROSDE_CI_TESTED_PLATFORMS}; do
  OPENROSDE_CI_PLATFORM_BASE_IMAGE="$(openrosde-ci-describe-platform-base "${OPENROSDE_PLATFORM_NAME}")"
  if [ -z "${OPENROSDE_CI_PLATFORM_BASE_IMAGE}" ]; then
    echo "Error: The template of the platform '${OPENROSDE_PLATFORM_NAME}' declares no ROS that OpenRoSDE runs, since 'OPENROSDE_ROS_VERSION' must be '1' or '2'." >&2
    exit 1
  fi
  OPENROSDE_CI_JOB="$(openrosde-ci-print-json-object \
    job "build-${OPENROSDE_PLATFORM_NAME}-image-job" \
    platform "${OPENROSDE_PLATFORM_NAME}" \
    root "$(openrosde-ci-print-platform-root "${OPENROSDE_PLATFORM_NAME}")" \
    base "${OPENROSDE_CI_PLATFORM_BASE_IMAGE}" \
    sources "docker/${OPENROSDE_CI_PLATFORM_BASE_IMAGE},docker/openrosde-base")" || exit 1
  OPENROSDE_CI_PLATFORM_JOBS="${OPENROSDE_CI_PLATFORM_JOBS}${OPENROSDE_CI_PLATFORM_JOBS:+,}${OPENROSDE_CI_JOB}"
  OPENROSDE_CI_PLATFORM_IMAGES="${OPENROSDE_CI_PLATFORM_IMAGES}${OPENROSDE_CI_PLATFORM_IMAGES:+ }${OPENROSDE_PLATFORM_NAME}-devel"
done

# Add a test job to the list, given its name, its setup, the arguments of the check of the robot model, and its platform, if any.
OPENROSDE_CI_TEST_JOBS=""
function openrosde-ci-add-test-job () {
  local OPENROSDE_CI_JOB OPENROSDE_CI_JOB_ROOT="" OPENROSDE_CI_JOB_BASE=""
  if [ -n "$4" ]; then
    OPENROSDE_CI_JOB_ROOT="$(openrosde-ci-print-platform-root "$4")"
    OPENROSDE_CI_JOB_BASE="$(openrosde-ci-describe-platform-base "$4")"
  fi
  OPENROSDE_CI_JOB="$(openrosde-ci-print-json-object job "$1" setup "$2" model-args "$3" platform "$4" root "${OPENROSDE_CI_JOB_ROOT}" base "${OPENROSDE_CI_JOB_BASE}")" || exit 1
  OPENROSDE_CI_TEST_JOBS="${OPENROSDE_CI_TEST_JOBS}${OPENROSDE_CI_TEST_JOBS:+,}${OPENROSDE_CI_JOB}"
}

# List the test job of every setup.
while read -r OPENROSDE_CI_SETUP_NAME OPENROSDE_CI_SETUP_PLATFORM; do
  if [ -n "${OPENROSDE_CI_SETUP_NAME}" ]; then
    openrosde-ci-add-test-job "test-${OPENROSDE_CI_SETUP_NAME}-workspaces-job" "${OPENROSDE_CI_SETUP_NAME}" "" "${OPENROSDE_CI_SETUP_PLATFORM}"
  fi
done <<< "${OPENROSDE_CI_TESTED_SETUPS}"

# List the test jobs of the core alone, with no platform, in the base images of ROS 1 and ROS 2, unless one extension is tested at another version.
# The job 'robot-model-fragments-job' tests the core alone on ROS 2 again, with the robot model fetched through a 'rosbridge' that splits every message above 1,000,000 bytes into 'fragment' messages, which a client reassembles.
if [ -z "${OPENROSDE_CI_OVERRIDE_DIR}" ]; then
  openrosde-ci-add-test-job test-core-ros1-workspaces-job openrosde-ros1 "" ""
  openrosde-ci-add-test-job test-core-ros2-workspaces-job openrosde-ros2 "" ""
  openrosde-ci-add-test-job robot-model-fragments-job openrosde-ros2 --fragments ""
fi

# Print the matrices once every job is listed, so that a failure above prints none.
echo "platforms=[${OPENROSDE_CI_PLATFORM_JOBS}]"
echo "tests=[${OPENROSDE_CI_TEST_JOBS}]"
echo "platform-images=${OPENROSDE_CI_PLATFORM_IMAGES}"
