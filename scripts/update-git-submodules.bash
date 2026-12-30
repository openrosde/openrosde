#!/bin/bash

# This script updates all Git submodules and applies any pending patch files, in the core, in every extension cloned into 'extensions/', and in every part of an extension in 'extensions/<extension>/parts/'.
# It is called by 'SETUP-DEVEL-MACHINE.bash' on initial setup and by 'SWITCH-ROBOT-SETUP.bash' on every switch of a setup or a platform.
# It goes on with the other repositories when one fails, and then ends with the exit code 1.
#
# Usage: bash ./scripts/update-git-submodules.bash

################################################################################

# Resolve the OpenRoSDE root directory.
OPENROSDE_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

################################################################################

# Download and initialize all the Git submodules recursively, in the core and in every cloned extension.
# https://git-scm.com/book/en/v2/Git-Tools-Submodules
# Then apply the patches of each repository to its own Git submodules (if any).
# The Git submodules of a part belong to the repository of its extension, while each part keeps its own 'patches/', which mirror the paths of its submodules from the folder of the part.
OPENROSDE_UPDATE_EXIT_CODE=0
for OPENROSDE_REPOSITORY_ROOT_DIR in "${OPENROSDE_ROOT_DIR}" "${OPENROSDE_ROOT_DIR}"/extensions/*; do
  if [ -e "${OPENROSDE_REPOSITORY_ROOT_DIR}/.git" ]; then
    if ! git -C "${OPENROSDE_REPOSITORY_ROOT_DIR}" submodule update --init --recursive; then
      echo "Error: The Git submodules of '${OPENROSDE_REPOSITORY_ROOT_DIR}' did not update, so they may hold an older version than the repository expects." >&2
      echo "When Git names local changes in a patched file, clear them with 'git -C <submodule> update-index --no-skip-worktree <file>' and 'git -C <submodule> checkout -- <file>', then run 'bash ./scripts/update-git-submodules.bash' again." >&2
      OPENROSDE_UPDATE_EXIT_CODE=1
    fi
    bash "${OPENROSDE_ROOT_DIR}/scripts/apply-submodule-patches.bash" "${OPENROSDE_REPOSITORY_ROOT_DIR}" || OPENROSDE_UPDATE_EXIT_CODE=1
    for OPENROSDE_PART_ROOT_DIR in "${OPENROSDE_REPOSITORY_ROOT_DIR}"/parts/*; do
      if [ -d "${OPENROSDE_PART_ROOT_DIR}/patches" ]; then
        bash "${OPENROSDE_ROOT_DIR}/scripts/apply-submodule-patches.bash" "${OPENROSDE_PART_ROOT_DIR}" || OPENROSDE_UPDATE_EXIT_CODE=1
      fi
    done
  fi
done
exit "${OPENROSDE_UPDATE_EXIT_CODE}"
