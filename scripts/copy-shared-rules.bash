#!/bin/bash

# This script copies the shared rules of OpenRoSDE from the core into the clones of the other OpenRoSDE repositories, so that every repository carries the same text.
# The core holds each block once, between two marker lines: the Shared Conventions of 'AGENTS.md', between '<!-- shared-conventions:start -->' and '<!-- shared-conventions:end -->', and the Shared Workflow of 'CONTRIBUTING.md', between '<!-- shared-workflow:start -->' and '<!-- shared-workflow:end -->'.
# A copy stands between the same marker lines, which a page in MDX writes as '{/* shared-workflow:start */}' and '{/* shared-workflow:end */}', since MDX reads no HTML comment.
# The script looks at 'AGENTS.md' of every clone, which must carry the Shared Conventions, and at its 'CONTRIBUTING.md' and its 'docs/project/contributing.md', which must carry the Shared Workflow where the clone holds them.
# Without an option, it only compares: it writes nothing, and ends with a failure status when a copy differs or lacks its markers, or when a clone has no 'AGENTS.md'.
# With '--write', it replaces the lines between the markers of every copy that differs, and keeps the marker lines and every other line as they are.
# It never adds a block to a file without its markers, since only a person can choose its place, never stages, and never commits.
# It changes nothing when it runs again on copies that it has updated.
#
# Usage: bash ./scripts/copy-shared-rules.bash [--write] [repository-dir ...]
#
# [--write]: Updates the copies that differ, instead of only comparing them.
# [repository-dir]: Root directory of a clone to compare or to update.
#                   Default is every clone named '.github', 'openrosde-*', or 'openrois-adapter-*' beside the core and every clone named 'openrosde-*' in 'extensions/'.

################################################################################

# Resolve the repository root directory relative to this script.
OPENROSDE_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Read the option and the clones from the arguments.
OPENROSDE_RULE_WRITE_WANTED=false
OPENROSDE_RULE_CLONE_DIRS=()
for OPENROSDE_RULE_SCRIPT_ARGUMENT in "$@"; do
  case "${OPENROSDE_RULE_SCRIPT_ARGUMENT}" in
    --write)
      OPENROSDE_RULE_WRITE_WANTED=true
      ;;
    -*)
      echo "Usage: bash ./scripts/copy-shared-rules.bash [--write] [repository-dir ...]" >&2
      exit 1
      ;;
    *)
      OPENROSDE_RULE_CLONE_DIRS+=("${OPENROSDE_RULE_SCRIPT_ARGUMENT}")
      ;;
  esac
done

# Print the line numbers of the start marker and of the end marker of a block in a file, separated by a space.
# Fail unless each marker stands alone on one line, exactly once, with the start before the end.
function openrosde-find-rule-markers () {
  local OPENROSDE_RULE_START_LINE OPENROSDE_RULE_END_LINE
  OPENROSDE_RULE_START_LINE="$(grep -n -x -F -e "<!-- $2:start -->" -e "{/* $2:start */}" "$1" | cut -d: -f1)"
  OPENROSDE_RULE_END_LINE="$(grep -n -x -F -e "<!-- $2:end -->" -e "{/* $2:end */}" "$1" | cut -d: -f1)"
  if [[ ! "${OPENROSDE_RULE_START_LINE}" =~ ^[0-9]+$ ]] || [[ ! "${OPENROSDE_RULE_END_LINE}" =~ ^[0-9]+$ ]]; then
    return 1
  fi
  if [ "${OPENROSDE_RULE_START_LINE}" -ge "${OPENROSDE_RULE_END_LINE}" ]; then
    return 1
  fi
  echo "${OPENROSDE_RULE_START_LINE} ${OPENROSDE_RULE_END_LINE}"
}

# Print the lines of a file between two line numbers, without those two lines.
function openrosde-print-rule-block () {
  awk -v start="$2" -v end="$3" 'NR > start && NR < end' "$1"
}

# Compare the copy of a block in a file with the block of the core, and update the copy with '--write'.
# Fail when the copy lacks its markers, or when it differs and '--write' is not given.
function openrosde-copy-rule-block () {
  local OPENROSDE_RULE_COPY_FILE="$1"
  local OPENROSDE_RULE_BLOCK_NAME="$2"
  local OPENROSDE_RULE_SOURCE_FILE="$3"
  local OPENROSDE_RULE_COPY_NAME="${OPENROSDE_RULE_COPY_FILE#"${OPENROSDE_ROOT_DIR}/"}"
  local OPENROSDE_RULE_SOURCE_MARKERS OPENROSDE_RULE_COPY_MARKERS OPENROSDE_RULE_UPDATED_FILE
  OPENROSDE_RULE_SOURCE_MARKERS="$(openrosde-find-rule-markers "${OPENROSDE_RULE_SOURCE_FILE}" "${OPENROSDE_RULE_BLOCK_NAME}")" || return 1
  if ! OPENROSDE_RULE_COPY_MARKERS="$(openrosde-find-rule-markers "${OPENROSDE_RULE_COPY_FILE}" "${OPENROSDE_RULE_BLOCK_NAME}")"; then
    echo "Error: '${OPENROSDE_RULE_COPY_NAME}' lacks the markers of '${OPENROSDE_RULE_BLOCK_NAME}', each alone on its line, once, and in order." >&2
    return 1
  fi

  # Leave a copy that already holds the lines of the core.
  if cmp -s \
    <(openrosde-print-rule-block "${OPENROSDE_RULE_SOURCE_FILE}" "${OPENROSDE_RULE_SOURCE_MARKERS% *}" "${OPENROSDE_RULE_SOURCE_MARKERS#* }") \
    <(openrosde-print-rule-block "${OPENROSDE_RULE_COPY_FILE}" "${OPENROSDE_RULE_COPY_MARKERS% *}" "${OPENROSDE_RULE_COPY_MARKERS#* }"); then
    echo "Identical: '${OPENROSDE_RULE_COPY_NAME}'."
    return 0
  fi
  if [ "${OPENROSDE_RULE_WRITE_WANTED}" != "true" ]; then
    echo "Error: '${OPENROSDE_RULE_COPY_NAME}' differs from the core between the markers of '${OPENROSDE_RULE_BLOCK_NAME}'." >&2
    return 1
  fi

  # Write the lines of the copy up to its start marker, the lines of the core, then the lines of the copy from its end marker, and keep the file and its permissions.
  OPENROSDE_RULE_UPDATED_FILE="$(mktemp)" || return 1
  {
    head -n "${OPENROSDE_RULE_COPY_MARKERS% *}" "${OPENROSDE_RULE_COPY_FILE}"
    openrosde-print-rule-block "${OPENROSDE_RULE_SOURCE_FILE}" "${OPENROSDE_RULE_SOURCE_MARKERS% *}" "${OPENROSDE_RULE_SOURCE_MARKERS#* }"
    tail -n "+${OPENROSDE_RULE_COPY_MARKERS#* }" "${OPENROSDE_RULE_COPY_FILE}"
  } > "${OPENROSDE_RULE_UPDATED_FILE}"
  cat "${OPENROSDE_RULE_UPDATED_FILE}" > "${OPENROSDE_RULE_COPY_FILE}"
  rm -f "${OPENROSDE_RULE_UPDATED_FILE}"
  echo "Updated: '${OPENROSDE_RULE_COPY_NAME}'."
}

################################################################################

# Verify that the core holds both blocks, each between its markers and with at least one line.
for OPENROSDE_RULE_SOURCE_PAIR in "AGENTS.md shared-conventions" "CONTRIBUTING.md shared-workflow"; do
  OPENROSDE_RULE_SOURCE_MARKERS="$(openrosde-find-rule-markers "${OPENROSDE_ROOT_DIR}/${OPENROSDE_RULE_SOURCE_PAIR% *}" "${OPENROSDE_RULE_SOURCE_PAIR#* }")"
  if [ -z "${OPENROSDE_RULE_SOURCE_MARKERS}" ] || [ "$((${OPENROSDE_RULE_SOURCE_MARKERS#* } - ${OPENROSDE_RULE_SOURCE_MARKERS% *}))" -lt 2 ]; then
    echo "Error: '${OPENROSDE_RULE_SOURCE_PAIR% *}' of the core must hold the block '${OPENROSDE_RULE_SOURCE_PAIR#* }' between its markers, each alone on its line, once, and in order." >&2
    exit 1
  fi
done

# List the clones of the OpenRoSDE repositories beside the core and in 'extensions/', apart from the core itself, unless the arguments name the clones.
if [ "${#OPENROSDE_RULE_CLONE_DIRS[@]}" -eq 0 ]; then
  for OPENROSDE_RULE_CANDIDATE_DIR in "${OPENROSDE_ROOT_DIR}/../.github" "${OPENROSDE_ROOT_DIR}"/../openrosde-* "${OPENROSDE_ROOT_DIR}"/../openrois-adapter-* "${OPENROSDE_ROOT_DIR}"/extensions/openrosde-*; do
    if [ -e "${OPENROSDE_RULE_CANDIDATE_DIR}/.git" ] && [ ! "${OPENROSDE_RULE_CANDIDATE_DIR}" -ef "${OPENROSDE_ROOT_DIR}" ]; then
      OPENROSDE_RULE_CLONE_DIRS+=("${OPENROSDE_RULE_CANDIDATE_DIR}")
    fi
  done
fi
if [ "${#OPENROSDE_RULE_CLONE_DIRS[@]}" -eq 0 ]; then
  echo "Error: No clone named '.github', 'openrosde-*', or 'openrois-adapter-*' beside the core, and none named 'openrosde-*' in 'extensions/'." >&2
  exit 1
fi

################################################################################

# Compare or update the Shared Conventions of every clone, and its Shared Workflow in the files that carry it, and count the copies that fail.
OPENROSDE_RULE_FAILURE_COUNT=0
for OPENROSDE_RULE_CLONE_DIR in "${OPENROSDE_RULE_CLONE_DIRS[@]}"; do
  OPENROSDE_RULE_CLONE_DIR="${OPENROSDE_RULE_CLONE_DIR%/}"
  if [ ! -d "${OPENROSDE_RULE_CLONE_DIR}" ]; then
    echo "Error: '${OPENROSDE_RULE_CLONE_DIR#"${OPENROSDE_ROOT_DIR}/"}' is not a folder." >&2
    OPENROSDE_RULE_FAILURE_COUNT=$((OPENROSDE_RULE_FAILURE_COUNT + 1))
    continue
  fi
  if [ ! -f "${OPENROSDE_RULE_CLONE_DIR}/AGENTS.md" ]; then
    echo "Error: '${OPENROSDE_RULE_CLONE_DIR#"${OPENROSDE_ROOT_DIR}/"}' has no 'AGENTS.md'." >&2
    OPENROSDE_RULE_FAILURE_COUNT=$((OPENROSDE_RULE_FAILURE_COUNT + 1))
  elif ! openrosde-copy-rule-block "${OPENROSDE_RULE_CLONE_DIR}/AGENTS.md" shared-conventions "${OPENROSDE_ROOT_DIR}/AGENTS.md"; then
    OPENROSDE_RULE_FAILURE_COUNT=$((OPENROSDE_RULE_FAILURE_COUNT + 1))
  fi
  for OPENROSDE_RULE_WORKFLOW_PATH in CONTRIBUTING.md docs/project/contributing.md; do
    if [ -f "${OPENROSDE_RULE_CLONE_DIR}/${OPENROSDE_RULE_WORKFLOW_PATH}" ] && ! openrosde-copy-rule-block "${OPENROSDE_RULE_CLONE_DIR}/${OPENROSDE_RULE_WORKFLOW_PATH}" shared-workflow "${OPENROSDE_ROOT_DIR}/CONTRIBUTING.md"; then
      OPENROSDE_RULE_FAILURE_COUNT=$((OPENROSDE_RULE_FAILURE_COUNT + 1))
    fi
  done
done

# Report the result, and fail when a copy differs, lacks its markers, or is missing.
if [ "${OPENROSDE_RULE_FAILURE_COUNT}" -gt 0 ]; then
  echo "Error: Copies that differ, lack their markers, or are missing: ${OPENROSDE_RULE_FAILURE_COUNT}, in ${#OPENROSDE_RULE_CLONE_DIRS[@]} clones checked, and '--write' updates those that only differ." >&2
  exit 1
fi
echo "Every copy holds the shared rules of the core, in ${#OPENROSDE_RULE_CLONE_DIRS[@]} clones checked."
