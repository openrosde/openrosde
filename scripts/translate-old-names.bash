#!/bin/bash

# This script translates the names that OpenRoSDE used before 'ros1' and 'ros2' named what belongs to one version of ROS, so that a '.env.custom', a setup, or an extension written before keeps working on ROS 1.
# An old name never comes to mean ROS 2, since the same command would then start another driver on a real robot.
# Everything that knows an old name is in this file, which leaves OpenRoSDE with the next major release.
# It is sourced by 'scripts/load-env-custom.bash' and 'scripts/load-extension-paths.bash', which the entry scripts and every shell of the container source in turn.
#
# Usage: source ./scripts/translate-old-names.bash

################################################################################

# Print the name of today of a platform or a setup: '<name>-ros1' when no template declares '<name>' and one declares '<name>-ros1', or else '<name>'.
# It reads the names that 'scripts/load-extension-paths.bash' collects from the templates.
function openrosde-translate-platform-name () {
  local OPENROSDE_DECLARED_NAMES="${OPENROSDE_DECLARED_PLATFORM_NAMES}${OPENROSDE_DECLARED_SETUP_NAMES}"
  if [ -n "$1" ] && [[ "${OPENROSDE_DECLARED_NAMES}" != *" $1 "* ]] && [[ "${OPENROSDE_DECLARED_NAMES}" == *" $1-ros1 "* ]]; then
    echo "$1-ros1"
  else
    echo "$1"
  fi
}

# Print the name of today of a platform or a setup given on the command line, with a warning when it changed.
function openrosde-translate-requested-name () {
  local OPENROSDE_NEW_REQUESTED_NAME
  OPENROSDE_NEW_REQUESTED_NAME="$(openrosde-translate-platform-name "$1")"
  if [ "${OPENROSDE_NEW_REQUESTED_NAME}" != "$1" ]; then
    echo "Warning: '$1' is now named '${OPENROSDE_NEW_REQUESTED_NAME}', so use that name before the next major release of OpenRoSDE." >&2
  fi
  echo "${OPENROSDE_NEW_REQUESTED_NAME}"
}

# Translate the selected platform and setup.
function openrosde-translate-selected-names () {
  local OPENROSDE_NEW_PLATFORM_NAME
  OPENROSDE_NEW_PLATFORM_NAME="$(openrosde-translate-platform-name "${OPENROSDE_ROBOT_PLATFORM}")"
  if [ "${OPENROSDE_NEW_PLATFORM_NAME}" != "${OPENROSDE_ROBOT_PLATFORM}" ]; then
    echo "Warning: The platform '${OPENROSDE_ROBOT_PLATFORM}' is now named '${OPENROSDE_NEW_PLATFORM_NAME}', so select it by that name before the next major release of OpenRoSDE." >&2
    OPENROSDE_ROBOT_PLATFORM="${OPENROSDE_NEW_PLATFORM_NAME}"
  fi
  OPENROSDE_ROBOT_SETUP="$(openrosde-translate-platform-name "${OPENROSDE_ROBOT_SETUP}")"
}

# Print the folder where an extension kept its Catkin workspaces, 'ros' on ROS 1, or the folder of today on ROS 2, whose workspaces are then listed once.
function openrosde-print-old-workspace-folder () {
  if [ "${OPENROSDE_ROS_VERSION}" = "1" ]; then
    echo "ros"
  else
    echo ".no-old-workspace-folder"
  fi
}

# Tell whether a workspace is one that an update left in 'ros/', which nothing may source any more, since the build of before would bring its old packages back over those of today.
# 'git pull' removes the tracked files of a workspace that moved to 'ros1/', but leaves its build, its submodules, and what a person added.
# The core keeps no workspace in 'ros/' at all, while an extension keeps one there until it moves it, so there the twin in 'ros1/' tells.
function openrosde-is-left-workspace () {
  local OPENROSDE_WORKSPACE_ROOT_DIR="${1%/ros/*}"
  [[ "${1%/*}" == */ros ]] && { [ "${OPENROSDE_WORKSPACE_ROOT_DIR}" = "${OPENROSDE_LOOKUP_ROOT_DIR}" ] || [ -d "${OPENROSDE_WORKSPACE_ROOT_DIR}/ros1/${1##*/}" ] || [ ! -d "$1/src" ]; }
}

# Name every workspace that an update left in 'ros/' of the core and of the active extensions, since it may hold packages of a person.
function openrosde-report-left-workspaces () {
  local OPENROSDE_WORKSPACE_ROOT_DIR OPENROSDE_LEFT_WORKSPACE_DIR
  for OPENROSDE_WORKSPACE_ROOT_DIR in "${OPENROSDE_ACTIVE_ROOT_DIRS[@]}"; do
    for OPENROSDE_LEFT_WORKSPACE_DIR in "${OPENROSDE_WORKSPACE_ROOT_DIR}/$(openrosde-print-old-workspace-folder)"/*_catkin_ws; do
      if [ -d "${OPENROSDE_LEFT_WORKSPACE_DIR}" ] && openrosde-is-left-workspace "${OPENROSDE_LEFT_WORKSPACE_DIR}"; then
        echo "Warning: '${OPENROSDE_LEFT_WORKSPACE_DIR#"${OPENROSDE_LOOKUP_ROOT_DIR}"/}' is left from before the workspaces moved to 'ros1/' and is not used any more, so move what you added there to 'ros1/${OPENROSDE_LEFT_WORKSPACE_DIR##*/}', then delete it." >&2
      fi
    done
  done
}

# Pair the name of before of every renamed setting with its name of today.
OPENROSDE_OLD_SETTING_PAIRS="OPENROSDE_ROS_MASTER_HOSTNAME:OPENROSDE_ROS_REMOTE_HOSTNAME OPENROSDE_ROS_CLIENT_IP:OPENROSDE_ROS1_CLIENT_IP OPENROSDE_ROS_DOMAIN_ID:OPENROSDE_ROS2_DOMAIN_ID"

# Print the name of today of a setting, which may still start with 'SDE_', from before the SDE became OpenRoSDE.
function openrosde-translate-setting-name () {
  local OPENROSDE_NAME_PAIR OPENROSDE_SETTING_NAME="$1"
  if [[ "${OPENROSDE_SETTING_NAME}" == SDE_* ]]; then
    OPENROSDE_SETTING_NAME="OPENROSDE_${OPENROSDE_SETTING_NAME#SDE_}"
  fi
  for OPENROSDE_NAME_PAIR in ${OPENROSDE_OLD_SETTING_PAIRS}; do
    if [ "${OPENROSDE_NAME_PAIR%%:*}" = "${OPENROSDE_SETTING_NAME}" ]; then
      OPENROSDE_SETTING_NAME="${OPENROSDE_NAME_PAIR#*:}"
    fi
  done
  echo "${OPENROSDE_SETTING_NAME}"
}

# Forget the old settings before a file is read, and remember the values of today, so that both tell afterwards what the file sets, also in a condition or through another file.
function openrosde-forget-old-settings () {
  local OPENROSDE_NAME_PAIR OPENROSDE_NEW_NAME
  OPENROSDE_VALUES_BEFORE=""
  for OPENROSDE_NAME_PAIR in ${OPENROSDE_OLD_SETTING_PAIRS}; do
    OPENROSDE_NEW_NAME="${OPENROSDE_NAME_PAIR#*:}"
    unset "${OPENROSDE_NAME_PAIR%%:*}"
    OPENROSDE_VALUES_BEFORE="${OPENROSDE_VALUES_BEFORE}|${OPENROSDE_NEW_NAME}=${!OPENROSDE_NEW_NAME}|"
  done
}

# Copy the value of every old setting that a file sets to the setting of today, unless the file sets that one too, whether its names start with 'OPENROSDE_' or still with 'SDE_', which 'scripts/load-env-custom.bash' reads first.
function openrosde-translate-old-settings () {
  local OPENROSDE_NAME_PAIR OPENROSDE_OLD_NAME OPENROSDE_NEW_NAME
  local OPENROSDE_SETTING_START='^[[:space:]]*(export[[:space:]]+)?(OPENROSDE|SDE)_'
  for OPENROSDE_NAME_PAIR in ${OPENROSDE_OLD_SETTING_PAIRS}; do
    OPENROSDE_OLD_NAME="${OPENROSDE_NAME_PAIR%%:*}"
    OPENROSDE_NEW_NAME="${OPENROSDE_NAME_PAIR#*:}"
    if [ -n "${!OPENROSDE_OLD_NAME+set}" ] && [[ "${OPENROSDE_VALUES_BEFORE}" == *"|${OPENROSDE_NEW_NAME}=${!OPENROSDE_NEW_NAME}|"* ]] && ! grep -qE "${OPENROSDE_SETTING_START}${OPENROSDE_NEW_NAME#OPENROSDE_}=" "$1"; then
      printf -v "${OPENROSDE_NEW_NAME}" '%s' "${!OPENROSDE_OLD_NAME}"
      echo "Warning: '$1' still sets '${OPENROSDE_OLD_NAME}', which is now named '${OPENROSDE_NEW_NAME}', so rename it before the next major release of OpenRoSDE." >&2
    fi
  done
  unset OPENROSDE_VALUES_BEFORE
}

# Give every old setting the value of the setting of today, once all are read, for a script of an extension that still reads the old one.
function openrosde-fill-old-settings () {
  local OPENROSDE_NAME_PAIR OPENROSDE_NEW_NAME
  for OPENROSDE_NAME_PAIR in ${OPENROSDE_OLD_SETTING_PAIRS}; do
    OPENROSDE_NEW_NAME="${OPENROSDE_NAME_PAIR#*:}"
    printf -v "${OPENROSDE_NAME_PAIR%%:*}" '%s' "${!OPENROSDE_NEW_NAME}"
  done
}

################################################################################

# Keep the shell commands of the container that were named after Catkin, although they build the workspaces of ROS 2 too, each with a warning that gives its name of today.
function openrosde-warn-old-command () {
  echo "Warning: '$1' is now named '$2', so use that name before the next major release of OpenRoSDE." >&2
}
function openrosde-source-catkin-workspaces () { openrosde-warn-old-command openrosde-source-catkin-workspaces openrosde-source-ros-workspaces; openrosde-source-ros-workspaces "$@"; }
function openrosde-build-catkin-workspaces () { openrosde-warn-old-command openrosde-build-catkin-workspaces openrosde-build-ros-workspaces; openrosde-build-ros-workspaces "$@"; }
function openrosde-reset-catkin-workspaces () { openrosde-warn-old-command openrosde-reset-catkin-workspaces openrosde-reset-ros-workspaces; openrosde-reset-ros-workspaces "$@"; }
