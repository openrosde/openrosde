#!/bin/bash

# This script switches the active robot setup by copying its environment template to '.env.custom', after cloning the repositories the setup needs.
# A setup is an environment template 'env/<setup>.env' that declares 'OPENROSDE_ROBOT_SETUP=<setup>', in the core, in an extension cloned into 'extensions/', or in a part of an extension in 'extensions/<extension>/parts/'.
# The template of every platform is its default setup, named after the platform.
# If 'env/<setup>.repos' lies beside the template, 'vcs import' of 'vcstool' clones the repositories it lists into 'extensions/', skipping those already cloned, with a warning for every clone whose 'origin' points to another repository than the file, over HTTPS and SSH alike.
# The settings that a person added to '.env.custom' and that belong to no setup stay in it, and a file that a person changed otherwise is saved beside it first, as 'scripts/write-env-custom.bash' describes.
# The switch fails, and leaves the setup unchanged, when the platform of the setup or any name of its 'OPENROSDE_ROBOT_EXTENSIONS' does not resolve once the repositories are cloned.
# A setup may pin the version of the core it was tested with, 'OPENROSDE_CORE_VERSION=<tag or branch>', and the switch then warns when the core is checked out at another version, with the command that checks out the pinned one.
#
# Usage: bash ./SWITCH-ROBOT-SETUP.bash <robot-setup>
#
# <robot-setup>: The target robot setup to switch to.
#                Available setups are found by name, as 'scripts/list-robot-setups.bash' lists them.

################################################################################

# Resolve the repository root directory relative to this script.
OPENROSDE_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Resolve where the files named after a setup or a platform live, in the core or in 'extensions/'.
source "${OPENROSDE_ROOT_DIR}/scripts/load-extension-paths.bash" "${OPENROSDE_ROOT_DIR}"

# Print the host and the path of a Git URL, without its scheme, user, port, or trailing '.git', so that 'git@<host>:<path>.git', 'ssh://git@<host>/<path>', and 'https://<host>/<path>.git' compare equal.
function openrosde-normalize-repository-url () {
  echo "$1" | sed -E \
    -e 's#^[a-zA-Z][a-zA-Z0-9+.-]*://##' \
    -e 's#^[^@/]*@##' \
    -e 's#^([^/:]+):[0-9]*/#\1/#' \
    -e 's#^([^/:]+):#\1/#' \
    -e 's#/+$##' \
    -e 's#\.git$##' \
    | tr '[:upper:]' '[:lower:]'
}

# List the available setups, found by name.
OPENROSDE_AVAILABLE_SETUP_NAMES="$(bash "${OPENROSDE_ROOT_DIR}/scripts/list-robot-setups.bash")"

# Validate the required argument.
if [ -z "$1" ]; then
  echo "Usage: bash ./SWITCH-ROBOT-SETUP.bash <robot-setup>"
  echo ""
  echo "Available setups:"
  for OPENROSDE_SETUP_NAME in ${OPENROSDE_AVAILABLE_SETUP_NAMES}; do
    echo "  - ${OPENROSDE_SETUP_NAME}"
  done
  exit 1
fi

################################################################################

# Take a setup by its name of before 'ros1' and 'ros2' too, such as 'ur5e' for 'ur5e-ros1', until the next major release.
set -- "$(openrosde-translate-requested-name "$1")"

# Verify the setup is one of the available setups.
if ! echo "${OPENROSDE_AVAILABLE_SETUP_NAMES}" | grep -qxF "$1"; then
  echo "Error: Setup '$1' not found."
  echo "Clone the extension that holds it into 'extensions/' first, as 'docs/extensions.md' explains."
  echo ""
  echo "Available setups:"
  for OPENROSDE_SETUP_NAME in ${OPENROSDE_AVAILABLE_SETUP_NAMES}; do
    echo "  - ${OPENROSDE_SETUP_NAME}"
  done
  exit 1
fi

################################################################################

# Clone the repositories that the setup lists in 'env/<setup>.repos' (if any) into 'extensions/', skipping those already cloned.
# https://github.com/dirk-thomas/vcstool
OPENROSDE_SETUP_ENV_FILE="$(openrosde-find-extension-file "env/$1.env")"
OPENROSDE_SETUP_REPOS_FILE="${OPENROSDE_SETUP_ENV_FILE%.env}.repos"
if [ -f "${OPENROSDE_SETUP_REPOS_FILE}" ]; then
  if ! command -v vcs > /dev/null 2>&1; then
    echo "Error: Setup '$1' lists its repositories in '${OPENROSDE_SETUP_REPOS_FILE#${OPENROSDE_ROOT_DIR}/}', which needs 'vcs' from 'vcstool'."
    echo "Install it with 'sudo apt-get install vcstool', as 'SETUP-DEVEL-MACHINE.bash' does."
    exit 1
  fi

  # Warn about every repository already cloned from another repository than the one the file lists, which 'vcs import --skip-existing' leaves at its old version, and print a command that would point it to the URL of the file.
  # A clone over SSH of the repository that the file lists over HTTPS, or the reverse, is the same repository, so it raises no warning.
  while read -r OPENROSDE_REPOSITORY_NAME OPENROSDE_REPOSITORY_URL; do
    OPENROSDE_REPOSITORY_DIR="${OPENROSDE_ROOT_DIR}/extensions/${OPENROSDE_REPOSITORY_NAME}"
    if [ -e "${OPENROSDE_REPOSITORY_DIR}/.git" ]; then
      OPENROSDE_REPOSITORY_ORIGIN_URL="$(git -C "${OPENROSDE_REPOSITORY_DIR}" remote get-url origin 2>/dev/null)"
      if [ -n "${OPENROSDE_REPOSITORY_ORIGIN_URL}" ] && [ "$(openrosde-normalize-repository-url "${OPENROSDE_REPOSITORY_ORIGIN_URL}")" != "$(openrosde-normalize-repository-url "${OPENROSDE_REPOSITORY_URL}")" ]; then
        echo "Warning: 'extensions/${OPENROSDE_REPOSITORY_NAME}/' is cloned from '${OPENROSDE_REPOSITORY_ORIGIN_URL}' rather than from '${OPENROSDE_REPOSITORY_URL}', which '${OPENROSDE_SETUP_REPOS_FILE#${OPENROSDE_ROOT_DIR}/}' lists, so 'vcs import' leaves it as it is."
        echo "If the clone should follow the file, point it there, over SSH instead if you clone over SSH, with: git -C '${OPENROSDE_REPOSITORY_DIR}' remote set-url origin '${OPENROSDE_REPOSITORY_URL}'"
      fi
    fi
  done < <(awk '/^  [^ #][^:]*:[[:space:]]*$/ { name = $1; sub(/:$/, "", name) } /^    url:/ { url = $2; gsub(/^["\047]|["\047]$/, "", url); print name, url }' "${OPENROSDE_SETUP_REPOS_FILE}")

  echo "Cloning the repositories of '$1' that are missing from 'extensions/'..."
  mkdir -p "${OPENROSDE_ROOT_DIR}/extensions"
  if ! vcs import --skip-existing --input "${OPENROSDE_SETUP_REPOS_FILE}" "${OPENROSDE_ROOT_DIR}/extensions"; then
    echo "Error: 'vcs import' failed, so the setup stays unchanged."
    exit 1
  fi
fi

################################################################################

# Check that the platform of the setup and every name of its 'OPENROSDE_ROBOT_EXTENSIONS' resolve, now that its repositories are cloned, so that a missing one fails here rather than later in Docker Compose or Catkin.
# The platform may still have its name of before 'ros1' and 'ros2', which the loader translates from the templates of the repositories, so it reads them again now that they are all cloned.
source "${OPENROSDE_ROOT_DIR}/scripts/load-extension-paths.bash" "${OPENROSDE_ROOT_DIR}"
OPENROSDE_SETUP_PLATFORM_NAME="$(source "${OPENROSDE_SETUP_ENV_FILE}" > /dev/null 2>&1; echo "${OPENROSDE_ROBOT_PLATFORM}")"
OPENROSDE_SETUP_PLATFORM_NAME="$(openrosde-translate-platform-name "${OPENROSDE_SETUP_PLATFORM_NAME}")"
OPENROSDE_SETUP_EXTENSION_NAMES="$(source "${OPENROSDE_SETUP_ENV_FILE}" > /dev/null 2>&1; echo "${OPENROSDE_ROBOT_EXTENSIONS}")"
if ! bash "${OPENROSDE_ROOT_DIR}/scripts/list-robot-platforms.bash" 2>/dev/null | grep -qxF "${OPENROSDE_SETUP_PLATFORM_NAME}"; then
  echo "Error: Platform '${OPENROSDE_SETUP_PLATFORM_NAME}' of setup '$1' is not found, so the setup stays unchanged."
  echo "Clone the extension that holds it into 'extensions/', or list it in 'env/$1.repos', as 'docs/extensions.md' explains."
  exit 1
fi
OPENROSDE_UNRESOLVED_EXTENSION_NAMES=""
for OPENROSDE_EXTENSION_NAME in ${OPENROSDE_SETUP_EXTENSION_NAMES}; do
  if ! openrosde-find-extension-root "${OPENROSDE_EXTENSION_NAME}" > /dev/null; then
    OPENROSDE_UNRESOLVED_EXTENSION_NAMES="${OPENROSDE_UNRESOLVED_EXTENSION_NAMES} '${OPENROSDE_EXTENSION_NAME}'"
  fi
done
if [ -n "${OPENROSDE_UNRESOLVED_EXTENSION_NAMES}" ]; then
  echo "Error: Extensions${OPENROSDE_UNRESOLVED_EXTENSION_NAMES} of setup '$1' do not resolve, so the setup stays unchanged."
  echo "Clone each into 'extensions/', or list it in 'env/$1.repos', as 'docs/extensions.md' explains."
  exit 1
fi

# Check that the setup runs the ROS of its platform, since a setup takes no setting from the template of its platform, and '.env' selects ROS 1 for a template that names none.
function openrosde-print-ros-version () {
  (source "${OPENROSDE_ROOT_DIR}/.env"; source "$1"; echo "ROS ${OPENROSDE_ROS_VERSION} '${OPENROSDE_ROS_DISTRO}'") 2>/dev/null | tail -n 1
}
OPENROSDE_PLATFORM_ENV_FILE="$(openrosde-find-extension-file "env/${OPENROSDE_SETUP_PLATFORM_NAME}.env")"
if [ -f "${OPENROSDE_PLATFORM_ENV_FILE}" ] && [ "$(openrosde-print-ros-version "${OPENROSDE_SETUP_ENV_FILE}")" != "$(openrosde-print-ros-version "${OPENROSDE_PLATFORM_ENV_FILE}")" ]; then
  echo "Error: Setup '$1' selects $(openrosde-print-ros-version "${OPENROSDE_SETUP_ENV_FILE}"), but its platform '${OPENROSDE_SETUP_PLATFORM_NAME}' runs $(openrosde-print-ros-version "${OPENROSDE_PLATFORM_ENV_FILE}"), so the setup stays unchanged."
  echo "Start its template from a copy of '${OPENROSDE_PLATFORM_ENV_FILE#${OPENROSDE_ROOT_DIR}/}', since a setup takes no setting from its platform, as 'docs/extensions.md' explains."
  exit 1
fi

################################################################################

# Copy the setup template to '.env.custom', and keep the settings of the user.
if ! bash "${OPENROSDE_ROOT_DIR}/scripts/write-env-custom.bash" "${OPENROSDE_SETUP_ENV_FILE}"; then
  echo "Error: '.env.custom' could not be written, so the setup stays unchanged." >&2
  exit 1
fi
echo "Switched to '$1' setup."

################################################################################

# Update Git submodules and apply patches to ensure the workspace is in sync.
OPENROSDE_SWITCH_EXIT_CODE=0
if ! bash "${OPENROSDE_ROOT_DIR}/scripts/update-git-submodules.bash"; then
  echo "Error: The setup is now '$1', but the Git submodules are not up to date, as the messages above explain." >&2
  OPENROSDE_SWITCH_EXIT_CODE=1
fi

################################################################################

# Warn when the setup pins the core at a version, 'OPENROSDE_CORE_VERSION', that is neither a tag of the checked out commit nor the checked out branch, and print the command that checks it out.
# The switch itself still succeeds, since the setup may well run on another version, and the warning comes last so that it stays in view.
OPENROSDE_SETUP_CORE_VERSION="$(source "${OPENROSDE_SETUP_ENV_FILE}" > /dev/null 2>&1; echo "${OPENROSDE_CORE_VERSION}")"
if [ -n "${OPENROSDE_SETUP_CORE_VERSION}" ]; then
  OPENROSDE_CHECKED_OUT_CORE_VERSIONS="$(git -C "${OPENROSDE_ROOT_DIR}" tag --points-at HEAD 2>/dev/null; git -C "${OPENROSDE_ROOT_DIR}" rev-parse --abbrev-ref HEAD 2>/dev/null)"
  if ! echo "${OPENROSDE_CHECKED_OUT_CORE_VERSIONS}" | grep -qxF "${OPENROSDE_SETUP_CORE_VERSION}"; then
    echo "Warning: Setup '$1' pins the core at '${OPENROSDE_SETUP_CORE_VERSION}', but the core is checked out at '$(git -C "${OPENROSDE_ROOT_DIR}" describe --tags --always HEAD 2>/dev/null)'."
    echo "Check out the pinned version, then switch again, with: git -C '${OPENROSDE_ROOT_DIR}' checkout '${OPENROSDE_SETUP_CORE_VERSION}' && bash '${OPENROSDE_ROOT_DIR}/SWITCH-ROBOT-SETUP.bash' '$1'"
  fi
fi
exit "${OPENROSDE_SWITCH_EXIT_CODE}"
