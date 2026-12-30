#!/bin/bash

# This script applies patch files from 'patches/' to Git submodules after initialization.
# The directory structure under 'patches/' mirrors the submodule path in the repository.
# Patch files are named with a numbered prefix and three kebab-case words starting with a verb.
# After applying each patch, all files touched by it are marked 'skip-worktree' so they do not appear as tracked changes in 'git status' or VS Code's source control panel.
# It then compares every patched file with the pinned version plus all its patches, warns about a file that differs, such as one that a person changed, and ends with the exit code 1 when a patch does not fit the pinned version any more.
#
# Usage: bash ./scripts/apply-submodule-patches.bash <repository-root-dir> [--strict]
#
# <repository-root-dir>: Root directory of the repository whose 'patches/' apply to its own Git submodules, the core or an extension cloned into 'extensions/', or of a part of an extension in 'extensions/<extension>/parts/'.
# [--strict]: Ends with the exit code 1 for a file that differs and for a missing submodule too, as in the CI, where nobody changes the files.
#
# To create a patch: make changes in the submodule, run 'git diff > <patch-file>'.
# Then reset the submodule with 'git checkout .'.

################################################################################

# Resolve the root directory of the repository and its patches, as an absolute path, since Git reads each patch from inside its submodule.
OPENROSDE_REPOSITORY_ROOT_DIR="$(cd -- "${1:?Name the root directory of a repository.}" > /dev/null && pwd)" || exit 1
OPENROSDE_PATCHES_DIR="${OPENROSDE_REPOSITORY_ROOT_DIR}/patches"

# Skip the repository if it has no patches.
if [ ! -d "${OPENROSDE_PATCHES_DIR}" ]; then
  exit 0
fi

################################################################################

# Apply all patch files found in the 'patches/' directory tree.
find "${OPENROSDE_PATCHES_DIR}" -name '*.patch' -type f | sort | while read OPENROSDE_PATCH_FILE; do
  # Derive the submodule path from the patch file's parent directory relative to 'patches/'.
  OPENROSDE_SUBMODULE_PATH=$(dirname "${OPENROSDE_PATCH_FILE#${OPENROSDE_PATCHES_DIR}/}")
  OPENROSDE_PATCH_BASENAME=$(basename "${OPENROSDE_PATCH_FILE}")

  # Verify that the submodule directory exists.
  if [ ! -d "${OPENROSDE_REPOSITORY_ROOT_DIR}/${OPENROSDE_SUBMODULE_PATH}" ]; then
    echo "Warning: Submodule directory '${OPENROSDE_SUBMODULE_PATH}' not found, skipping '${OPENROSDE_PATCH_BASENAME}'."
    continue
  fi

  # Apply the patch (skip if already applied).
  echo "Applying patch '${OPENROSDE_PATCH_BASENAME}' to '${OPENROSDE_SUBMODULE_PATH}'..."
  if git -C "${OPENROSDE_REPOSITORY_ROOT_DIR}/${OPENROSDE_SUBMODULE_PATH}" apply --check "${OPENROSDE_PATCH_FILE}" 2>/dev/null; then
    git -C "${OPENROSDE_REPOSITORY_ROOT_DIR}/${OPENROSDE_SUBMODULE_PATH}" apply "${OPENROSDE_PATCH_FILE}"
    echo "Successfully applied '${OPENROSDE_PATCH_BASENAME}'."
  else
    echo "Patch '${OPENROSDE_PATCH_BASENAME}' is in place already, unless an error below says otherwise."
  fi

  # Mark all files touched by this patch as 'skip-worktree' so that patched files do not appear as tracked changes in VS Code or 'git status' output.
  git -C "${OPENROSDE_REPOSITORY_ROOT_DIR}/${OPENROSDE_SUBMODULE_PATH}" apply --numstat "${OPENROSDE_PATCH_FILE}" 2>/dev/null \
    | awk '{print $3}' \
    | xargs git -C "${OPENROSDE_REPOSITORY_ROOT_DIR}/${OPENROSDE_SUBMODULE_PATH}" update-index --skip-worktree 2>/dev/null
done

################################################################################

# Compare the patched files of each submodule with its checked out version plus all its patches, which a temporary index holds.
OPENROSDE_PATCHES_EXIT_CODE=0
while read -r OPENROSDE_PATCHED_DIR; do
  OPENROSDE_SUBMODULE_PATH="${OPENROSDE_PATCHED_DIR#"${OPENROSDE_PATCHES_DIR}"/}"
  OPENROSDE_SUBMODULE_DIR="${OPENROSDE_REPOSITORY_ROOT_DIR}/${OPENROSDE_SUBMODULE_PATH}"
  if ! [ -e "${OPENROSDE_SUBMODULE_DIR}/.git" ]; then
    if [ "$2" = "--strict" ]; then
      echo "Error: '${OPENROSDE_SUBMODULE_PATH}' is no checked out Git submodule, so its patches do not apply." >&2
      OPENROSDE_PATCHES_EXIT_CODE=1
    fi
    continue
  fi
  OPENROSDE_EXPECTED_INDEX_FILE="$(mktemp)"
  GIT_INDEX_FILE="${OPENROSDE_EXPECTED_INDEX_FILE}" git -C "${OPENROSDE_SUBMODULE_DIR}" read-tree HEAD
  OPENROSDE_PATCHED_FILES=()
  OPENROSDE_PATCHES_FIT=true
  while read -r OPENROSDE_PATCH_FILE; do
    if ! GIT_INDEX_FILE="${OPENROSDE_EXPECTED_INDEX_FILE}" git -C "${OPENROSDE_SUBMODULE_DIR}" apply --cached --whitespace=nowarn "${OPENROSDE_PATCH_FILE}"; then
      echo "Error: The patch '$(basename "${OPENROSDE_PATCH_FILE}")' does not fit the version of '${OPENROSDE_SUBMODULE_PATH}' that is checked out." >&2
      OPENROSDE_PATCHES_FIT=false
      OPENROSDE_PATCHES_EXIT_CODE=1
      break
    fi
    while IFS=$'\t' read -r _ _ OPENROSDE_PATCHED_FILE; do
      OPENROSDE_PATCHED_FILES+=("${OPENROSDE_PATCHED_FILE}")
    done < <(git -C "${OPENROSDE_SUBMODULE_DIR}" apply --numstat "${OPENROSDE_PATCH_FILE}")
  done < <(find "${OPENROSDE_PATCHED_DIR}" -maxdepth 1 -name '*.patch' -type f | sort)
  if [ "${OPENROSDE_PATCHES_FIT}" = "true" ]; then
    GIT_INDEX_FILE="${OPENROSDE_EXPECTED_INDEX_FILE}" git -C "${OPENROSDE_SUBMODULE_DIR}" update-index -q --refresh > /dev/null
    OPENROSDE_DIFFERENT_FILES="$(GIT_INDEX_FILE="${OPENROSDE_EXPECTED_INDEX_FILE}" git -C "${OPENROSDE_SUBMODULE_DIR}" diff --name-only -- "${OPENROSDE_PATCHED_FILES[@]}")"
    if [ -n "${OPENROSDE_DIFFERENT_FILES}" ]; then
      echo "Warning: These files of '${OPENROSDE_SUBMODULE_PATH}' differ from the pinned version with its patches:" >&2
      echo "${OPENROSDE_DIFFERENT_FILES}" | sed 's/^/  - /' >&2
      if [ "$2" = "--strict" ]; then
        OPENROSDE_PATCHES_EXIT_CODE=1
      else
        echo "Ignore this when you changed them yourself. Otherwise, clear each with 'git -C <submodule> update-index --no-skip-worktree <file>' and 'git -C <submodule> checkout -- <file>', then run 'bash ./scripts/update-git-submodules.bash' again." >&2
      fi
    fi
  fi
  rm -f "${OPENROSDE_EXPECTED_INDEX_FILE}"
done < <(find "${OPENROSDE_PATCHES_DIR}" -name '*.patch' -type f -exec dirname {} \; | sort -u)
exit "${OPENROSDE_PATCHES_EXIT_CODE}"
