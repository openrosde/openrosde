#!/bin/bash

# This script writes '.env.custom' from the template of a setup, and loses no setting that a person wrote in the '.env.custom' of before.
# 1. A setting that neither the template of the previous setup nor the new template sets belongs to the person rather than to a robot, such as 'OPENROSDE_BUILD_JOBS', so it stays, at the end of the new '.env.custom'.
# 2. A setting of the previous setup that a person changed, such as the address of its robot, never moves to another robot, so the whole file is saved as '.env.custom.<previous setup>' first.
# 3. An address that no template sets, such as 'OPENROSDE_ONROBOT_COMPUTE_BOX_IP' of a gripper, belongs to a machine beside the robot, so it stays only when the setup is switched to itself.
# A file that holds nothing but its template and the settings that stay is not saved, and a saved file is never overwritten by another one, which takes the next free name, '.env.custom.<previous setup>.2'.
# It is run by 'SWITCH-ROBOT-SETUP.bash'.
#
# Usage: bash ./scripts/write-env-custom.bash <template>
#
# <template>: Path of the environment template of the new setup, such as 'env/<setup>.env' of an extension.

################################################################################

# Resolve the repository root directory relative to this script.
OPENROSDE_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OPENROSDE_NEW_TEMPLATE_FILE="$1"
OPENROSDE_CUSTOM_ENV_FILE="${OPENROSDE_ROOT_DIR}/.env.custom"

# Validate the required argument.
if [ ! -f "${OPENROSDE_NEW_TEMPLATE_FILE}" ]; then
  echo "Usage: bash ./scripts/write-env-custom.bash <template>" >&2
  exit 1
fi

# Copy the template alone when there is no '.env.custom' yet.
if [ ! -f "${OPENROSDE_CUSTOM_ENV_FILE}" ]; then
  cp "${OPENROSDE_NEW_TEMPLATE_FILE}" "${OPENROSDE_CUSTOM_ENV_FILE}"
  exit $?
fi

################################################################################

# Name the line that opens the settings kept by a switch, below which this script writes them.
OPENROSDE_KEPT_SETTINGS_TITLE="# Settings of the user, which 'SWITCH-ROBOT-SETUP.bash' keeps from one setup to the next."

# Print the names that a file sets, one per line, in the order of the file.
function openrosde-print-setting-names () {
  sed -nE 's/^(export[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*)=.*/\2/p' "$1" | awk '!seen[$0]++'
}

# Print the names of today of the settings that a file sets, all on one line between spaces, since the template of an extension may still use the names of before.
function openrosde-print-current-names () {
  local OPENROSDE_SETTING_NAME
  for OPENROSDE_SETTING_NAME in $(openrosde-print-setting-names "$1"); do
    printf ' %s ' "$(openrosde-translate-setting-name "${OPENROSDE_SETTING_NAME}")"
  done
}

# Print the last line of a file that sets a name, which is the one that counts.
function openrosde-print-setting-line () {
  grep -E "^(export[[:space:]]+)?$2=" "$1" | tail -n 1
}

# Print a file without the settings kept by an earlier switch, and without the blank lines and the separators that end it.
function openrosde-print-setup-lines () {
  awk -v title="${OPENROSDE_KEPT_SETTINGS_TITLE}" '
    $0 == title { exit }
    /^#*$/ { pending = pending $0 "\n"; next }
    { printf "%s%s\n", pending, $0; pending = "" }' "$1"
}

################################################################################

# Find the template of the previous setup, which '.env.custom' names, or its platform in a file from before the setups existed, or else '.env', for a file that holds settings of the person alone.
source "${OPENROSDE_ROOT_DIR}/scripts/translate-old-names.bash"
source "${OPENROSDE_ROOT_DIR}/scripts/load-extension-paths.bash" "${OPENROSDE_ROOT_DIR}"
OPENROSDE_OLD_SETUP_NAME="$(unset OPENROSDE_ROBOT_SETUP OPENROSDE_ROBOT_PLATFORM; source "${OPENROSDE_ROOT_DIR}/scripts/load-env-custom.bash" "${OPENROSDE_ROOT_DIR}" > /dev/null 2>&1; echo "${OPENROSDE_ROBOT_SETUP:-${OPENROSDE_ROBOT_PLATFORM}}")"
OPENROSDE_OLD_SETUP_NAME="${OPENROSDE_OLD_SETUP_NAME:-$(unset OPENROSDE_ROBOT_SETUP; source "${OPENROSDE_ROOT_DIR}/.env" > /dev/null 2>&1; echo "${OPENROSDE_ROBOT_SETUP}")}"
OPENROSDE_OLD_SETUP_NAME="$(openrosde-translate-platform-name "${OPENROSDE_OLD_SETUP_NAME}")"
OPENROSDE_OLD_TEMPLATE_FILE="$(openrosde-find-extension-file "env/${OPENROSDE_OLD_SETUP_NAME}.env")"
if [ ! -f "${OPENROSDE_OLD_TEMPLATE_FILE}" ]; then
  OPENROSDE_OLD_TEMPLATE_FILE=/dev/null
fi

# Sort the settings of '.env.custom' into those that stay and those that only the saved file holds.
# Nothing stays when the template of the previous setup is gone, since nothing tells its settings from those of the person, nor when the value spans several lines.
OPENROSDE_OLD_TEMPLATE_NAMES="$(openrosde-print-current-names "${OPENROSDE_OLD_TEMPLATE_FILE}")"
OPENROSDE_NEW_TEMPLATE_NAMES="$(openrosde-print-current-names "${OPENROSDE_NEW_TEMPLATE_FILE}")"
OPENROSDE_KEPT_SETTING_LINES=()
OPENROSDE_KEPT_SETTING_NAMES=""
OPENROSDE_LEFT_SETTING_NAMES=""
for OPENROSDE_SETTING_NAME in $(openrosde-print-setting-names "${OPENROSDE_CUSTOM_ENV_FILE}"); do
  OPENROSDE_SETTING_LINE="$(openrosde-print-setting-line "${OPENROSDE_CUSTOM_ENV_FILE}" "${OPENROSDE_SETTING_NAME}")"
  OPENROSDE_NEW_SETTING_NAME="$(openrosde-translate-setting-name "${OPENROSDE_SETTING_NAME}")"
  if [ "${OPENROSDE_OLD_TEMPLATE_FILE}" != "/dev/null" ] \
    && [[ "${OPENROSDE_OLD_TEMPLATE_NAMES}" != *" ${OPENROSDE_NEW_SETTING_NAME} "* ]] \
    && [[ "${OPENROSDE_NEW_TEMPLATE_NAMES}" != *" ${OPENROSDE_NEW_SETTING_NAME} "* ]] \
    && { [ "${OPENROSDE_OLD_TEMPLATE_FILE}" = "${OPENROSDE_NEW_TEMPLATE_FILE}" ] || ! [[ "${OPENROSDE_NEW_SETTING_NAME}" =~ _(IP|ADDRESS|HOSTNAME)$ ]]; } \
    && [[ "${OPENROSDE_SETTING_LINE}" != *\\ ]] && bash -n <<< "${OPENROSDE_SETTING_LINE}" 2>/dev/null; then
    OPENROSDE_SETTING_PREFIX=""
    if [[ "${OPENROSDE_SETTING_LINE}" == export[[:space:]]* ]]; then
      OPENROSDE_SETTING_PREFIX="export "
    fi
    OPENROSDE_KEPT_SETTING_LINES+=("${OPENROSDE_SETTING_PREFIX}${OPENROSDE_NEW_SETTING_NAME}=${OPENROSDE_SETTING_LINE#*=}")
    OPENROSDE_KEPT_SETTING_NAMES="${OPENROSDE_KEPT_SETTING_NAMES}, '${OPENROSDE_NEW_SETTING_NAME}'"
  elif [ "${OPENROSDE_SETTING_LINE}" != "$(openrosde-print-setting-line "${OPENROSDE_OLD_TEMPLATE_FILE}" "${OPENROSDE_SETTING_NAME}")" ]; then
    OPENROSDE_LEFT_SETTING_NAMES="${OPENROSDE_LEFT_SETTING_NAMES}, '${OPENROSDE_SETTING_NAME}'"
  fi
done

################################################################################

# Save the '.env.custom' of before when it holds a setting that the new one loses, or when a person changed it, unless a file saved earlier already holds the same.
if [ -n "${OPENROSDE_LEFT_SETTING_NAMES}" ] || [ "$(openrosde-print-setup-lines "${OPENROSDE_CUSTOM_ENV_FILE}")" != "$(openrosde-print-setup-lines "${OPENROSDE_OLD_TEMPLATE_FILE}")" ]; then
  OPENROSDE_SAVED_ENV_FILE="${OPENROSDE_CUSTOM_ENV_FILE}.${OPENROSDE_OLD_SETUP_NAME:-unknown}"
  OPENROSDE_SAVED_FILE_NUMBER=1
  while [ -e "${OPENROSDE_SAVED_ENV_FILE}" ] && ! cmp -s "${OPENROSDE_CUSTOM_ENV_FILE}" "${OPENROSDE_SAVED_ENV_FILE}"; do
    OPENROSDE_SAVED_FILE_NUMBER=$((OPENROSDE_SAVED_FILE_NUMBER + 1))
    OPENROSDE_SAVED_ENV_FILE="${OPENROSDE_CUSTOM_ENV_FILE}.${OPENROSDE_OLD_SETUP_NAME:-unknown}.${OPENROSDE_SAVED_FILE_NUMBER}"
  done
  if [ ! -e "${OPENROSDE_SAVED_ENV_FILE}" ]; then
    cp -p "${OPENROSDE_CUSTOM_ENV_FILE}" "${OPENROSDE_SAVED_ENV_FILE}" || exit 1
  fi
  echo "Your previous settings are saved in '$(basename "${OPENROSDE_SAVED_ENV_FILE}")'${OPENROSDE_LEFT_SETTING_NAMES:+, since the new setup does not take${OPENROSDE_LEFT_SETTING_NAMES#,}}."
fi

# Write the template, then the settings that stay.
cp "${OPENROSDE_NEW_TEMPLATE_FILE}" "${OPENROSDE_CUSTOM_ENV_FILE}" || exit 1
if [ "${#OPENROSDE_KEPT_SETTING_LINES[@]}" -gt 0 ]; then
  printf '%s\n' "" "################################################################################" "" "${OPENROSDE_KEPT_SETTINGS_TITLE}" "${OPENROSDE_KEPT_SETTING_LINES[@]}" >> "${OPENROSDE_CUSTOM_ENV_FILE}" || exit 1
  echo "Your settings stay in '.env.custom': ${OPENROSDE_KEPT_SETTING_NAMES#, }."
fi
