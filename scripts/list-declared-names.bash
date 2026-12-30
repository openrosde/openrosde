#!/bin/bash

# This script lists the platforms or the setups that the environment templates declare, one per line, in alphabetical order, for 'scripts/list-robot-platforms.bash' and 'scripts/list-robot-setups.bash', which say what each list holds.
# It reads the templates in the core, in every extension cloned into 'extensions/', and in every part of an extension in 'extensions/<extension>/parts/'.
# A name is found when its environment template 'env/<name>.env' declares it with one of the variables of the list, such as 'OPENROSDE_ROBOT_PLATFORM=<name>', alone on its line.
# A name that several templates declare is listed once, with a warning that names the template OpenRoSDE uses, the first one in the order of the core, then of every extension followed by its parts.
# A template that writes one of these lines with quotes, an indent, or a trailing comment is reported with an error, since OpenRoSDE reads the line as it is, and the script then ends with a failure status.
#
# Usage: bash ./scripts/list-declared-names.bash <platform|setup>

################################################################################

# Select the variables that declare a name of the list, since the template of every platform is also its default setup.
case "${1:-}" in
  platform)
    OPENROSDE_LISTING_LABEL="Platform"
    OPENROSDE_LISTING_VARIABLES="OPENROSDE_ROBOT_PLATFORM"
    OPENROSDE_LISTING_VARIABLES_TEXT="'OPENROSDE_ROBOT_PLATFORM'"
    OPENROSDE_LISTING_FORMS_TEXT="'OPENROSDE_ROBOT_PLATFORM=<platform>'"
    ;;
  setup)
    OPENROSDE_LISTING_LABEL="Setup"
    OPENROSDE_LISTING_VARIABLES="OPENROSDE_ROBOT_SETUP|OPENROSDE_ROBOT_PLATFORM"
    OPENROSDE_LISTING_VARIABLES_TEXT="'OPENROSDE_ROBOT_SETUP' or 'OPENROSDE_ROBOT_PLATFORM'"
    OPENROSDE_LISTING_FORMS_TEXT="'OPENROSDE_ROBOT_SETUP=<setup>' or 'OPENROSDE_ROBOT_PLATFORM=<platform>'"
    ;;
  *)
    echo "Usage: bash ./scripts/list-declared-names.bash <platform|setup>" >&2
    exit 1
    ;;
esac

# Resolve the repository root directory relative to this script.
OPENROSDE_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

################################################################################

# List the environment templates in the order OpenRoSDE looks them up: the core first, then every cloned extension, each followed by its parts.
OPENROSDE_ENV_FILES=("${OPENROSDE_ROOT_DIR}"/env/*.env)
for OPENROSDE_EXTENSION_ROOT_DIR in "${OPENROSDE_ROOT_DIR}"/extensions/*/; do
  OPENROSDE_ENV_FILES+=("${OPENROSDE_EXTENSION_ROOT_DIR}"env/*.env "${OPENROSDE_EXTENSION_ROOT_DIR}"parts/*/env/*.env)
done

# Collect every name with its template, from the first template that declares it, with a warning for every later one.
# Report every line of these variables that is not written as '<variable>=<name>' alone on its line.
OPENROSDE_DECLARED_ENV_FILES=""
OPENROSDE_LISTING_EXIT_CODE=0
for OPENROSDE_ENV_FILE in "${OPENROSDE_ENV_FILES[@]}"; do
  if [ ! -f "${OPENROSDE_ENV_FILE}" ]; then
    continue
  fi
  OPENROSDE_DECLARED_NAME="$(basename "${OPENROSDE_ENV_FILE}" .env)"
  OPENROSDE_UNREADABLE_LINE_NUMBERS="$(grep -nE '^[[:space:]]*(export[[:space:]]+)?('"${OPENROSDE_LISTING_VARIABLES}"')=' "${OPENROSDE_ENV_FILE}" | grep -vE '^[0-9]+:('"${OPENROSDE_LISTING_VARIABLES}"')=[A-Za-z0-9_.-]*$' | cut -d: -f1 | tr '\n' ' ')"
  if [ -n "${OPENROSDE_UNREADABLE_LINE_NUMBERS}" ]; then
    echo "Error: '${OPENROSDE_ENV_FILE#${OPENROSDE_ROOT_DIR}/}' declares ${OPENROSDE_LISTING_VARIABLES_TEXT} on line ${OPENROSDE_UNREADABLE_LINE_NUMBERS% } with quotes, spaces, or a trailing comment, which OpenRoSDE does not read: write it as ${OPENROSDE_LISTING_FORMS_TEXT} alone on its line." >&2
    OPENROSDE_LISTING_EXIT_CODE=1
  fi
  if grep -E "^(${OPENROSDE_LISTING_VARIABLES})=" "${OPENROSDE_ENV_FILE}" | cut -d= -f2- | grep -qxF "${OPENROSDE_DECLARED_NAME}"; then
    OPENROSDE_FIRST_ENV_FILE="$(printf '%s' "${OPENROSDE_DECLARED_ENV_FILES}" | awk -v name="${OPENROSDE_DECLARED_NAME}" '$1 == name { print substr($0, length(name) + 2); exit }')"
    if [ -n "${OPENROSDE_FIRST_ENV_FILE}" ]; then
      echo "Warning: ${OPENROSDE_LISTING_LABEL} '${OPENROSDE_DECLARED_NAME}' is declared by '${OPENROSDE_FIRST_ENV_FILE#${OPENROSDE_ROOT_DIR}/}' and by '${OPENROSDE_ENV_FILE#${OPENROSDE_ROOT_DIR}/}', and OpenRoSDE uses the first." >&2
    else
      OPENROSDE_DECLARED_ENV_FILES="${OPENROSDE_DECLARED_ENV_FILES}${OPENROSDE_DECLARED_NAME} ${OPENROSDE_ENV_FILE}"$'\n'
    fi
  fi
done

################################################################################

# Print the names in alphabetical order.
printf '%s' "${OPENROSDE_DECLARED_ENV_FILES}" | cut -d' ' -f1 | sort
exit ${OPENROSDE_LISTING_EXIT_CODE}
