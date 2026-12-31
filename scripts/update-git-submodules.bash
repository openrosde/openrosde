#!/bin/bash

# This script updates all Git submodules and applies any pending patch files, in the core, in every extension cloned into 'extensions/', and in every part of an extension in 'extensions/<extension>/parts/'.
# It is called by 'SETUP-DEVEL-MACHINE.bash' on initial setup and by 'SWITCH-ROBOT-SETUP.bash' on every switch of a setup or a platform.
# It goes on with the other repositories when one fails, and then ends with the exit code 1.
# It also warns about a file of a submodule that an earlier version of a repository patched and that no patch covers any more, since Git hides such a file and keeps its old content.
#
# Usage: bash ./scripts/update-git-submodules.bash

################################################################################

# Resolve the OpenRoSDE root directory.
OPENROSDE_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Warn about the files of the Git submodules of a repository, given as argument, that 'scripts/apply-submodule-patches.bash' once hid from Git and that no patch of the repository or of its parts covers any more.
function openrosde-warn-about-hidden-files () {
  local OPENROSDE_SUBMODULE_PATH OPENROSDE_PATCHES_DIR OPENROSDE_HIDDEN_FILES
  while read -r OPENROSDE_SUBMODULE_PATH; do
    OPENROSDE_HIDDEN_FILES="$(git -C "$1/${OPENROSDE_SUBMODULE_PATH}" ls-files -v | sed -n 's/^S //p' | sort)"
    if [ -z "${OPENROSDE_HIDDEN_FILES}" ]; then
      continue
    fi
    OPENROSDE_PATCHES_DIR="$1/patches/${OPENROSDE_SUBMODULE_PATH}"
    if [[ "${OPENROSDE_SUBMODULE_PATH}" =~ ^(parts/[^/]+)/(.*)$ ]]; then
      OPENROSDE_PATCHES_DIR="$1/${BASH_REMATCH[1]}/patches/${BASH_REMATCH[2]}"
    fi
    OPENROSDE_HIDDEN_FILES="$(comm -23 <(echo "${OPENROSDE_HIDDEN_FILES}") <(find "${OPENROSDE_PATCHES_DIR}" -maxdepth 1 -name '*.patch' -type f -exec git -C "$1/${OPENROSDE_SUBMODULE_PATH}" apply --numstat {} \; 2>/dev/null | cut -f 3 | sort -u))"
    if [ -n "${OPENROSDE_HIDDEN_FILES}" ]; then
      echo "Warning: Git hides these files of '$1/${OPENROSDE_SUBMODULE_PATH}', which no patch covers any more, so they may keep the content of an earlier version:" >&2
      echo "${OPENROSDE_HIDDEN_FILES}" | sed 's/^/  - /' >&2
      echo "Clear each with 'git -C <submodule> update-index --no-skip-worktree <file>' and 'git -C <submodule> checkout -- <file>', unless you hid it yourself." >&2
    fi
  done < <(git -C "$1" submodule --quiet foreach --recursive 'echo "${displaypath}"')
}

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
    openrosde-warn-about-hidden-files "${OPENROSDE_REPOSITORY_ROOT_DIR}"
  fi
done
exit "${OPENROSDE_UPDATE_EXIT_CODE}"
