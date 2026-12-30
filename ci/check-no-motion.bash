#!/bin/bash

# This script checks that no script that the CI runs can move a robot, as part of the CI.
# It fails on any 'roslaunch' that does more than resolve files, list nodes, or dump parameters, with '--files', '--nodes', or '--dump-params', and on any 'rosrun', 'rostopic pub', 'rosservice call', or 'rosbag play'.
# On ROS 2, it fails on any 'ros2 launch' that does more than show its arguments or print its description, with '--show-args', '--show-arguments', '-s', '--print', '--print-description', or '-p', and on any 'ros2 run', 'ros2 topic pub', 'ros2 service call', 'ros2 action send_goal', 'ros2 bag play', 'ros2 lifecycle set', 'ros2 param set', or 'ros2 control' that switches a controller or sets the state of a controller or of the hardware.
# It also fails on the bringup of a real robot by OpenRoSDE itself, with 'openrosde bringup', 'BRINGUP-ROS-ROBOT.bash', or the 'bringup-ros-robot.bash' of a platform or a setup.
# A 'roslaunch' or a 'ros2 launch' may still start the launch files of simulations, when the allowlist of its folder, 'allowed-simulation-launches.txt', with one launch file name per line, names every launch file of the command, such as 'sim_world_gazebo.launch' or 'sim_world_gazebo.launch.xml'.
# It reads every file of the given folders, apart from itself and the allowlists, leaves out the comment lines, and splits every other line into the commands that ';', '&', '|', and the parentheses and backquotes of a subshell separate.
# It joins a line that ends with a backslash with the next one, under the number of the first, and reads a command without its quotes.
# It reads the commas of a list on one line, such as '["ros2", "topic", "pub"]' in Python, as spaces, and refuses a launch in such a list even with an option that starts no node.
# A command counts after a path, such as '/opt/ros/noetic/bin/roslaunch', and an option or a launch file in a trailing comment, such as '# see --files', does not count.
# The short options of 'ros2 launch' count for it alone, since 'roslaunch -p' names the port of a master that it starts.
# It reads text only, so a program that the scripts call, such as a Python node, is left to the review of the folder that holds it, and to the containers of the CI, which have no network when a check runs.
#
# Usage: bash ./ci/check-no-motion.bash <dir> [<dir> ...]
#
# <dir>: Folder of scripts that the CI runs, such as 'ci' of the core or of an extension.
#        A folder that does not exist is skipped, so that a pattern such as 'extensions/*/ci' that matches no folder passes.

################################################################################

# Resolve the path of this script, which names every command it looks for, so that it skips itself.
OPENROSDE_NO_MOTION_SCRIPT_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"

# Name the patterns of the commands, as whole words that a path may precede, of the options of 'roslaunch' and of 'ros2 launch' that start no node, and of the launch files of ROS 1 and ROS 2.
OPENROSDE_WORD_START_PATTERN='(^|[^[:alnum:]_.-])'
OPENROSDE_WORD_END_PATTERN='([^[:alnum:]_.-]|$)'
OPENROSDE_MOVING_COMMAND_PATTERN="${OPENROSDE_WORD_START_PATTERN}(rosrun|rostopic[[:space:]]+pub|rosservice[[:space:]]+call|rosbag[[:space:]]+play|ros2[[:space:]]+(run|topic[[:space:]]+pub|service[[:space:]]+call|action[[:space:]]+send_goal|bag[[:space:]]+play|lifecycle[[:space:]]+set|param[[:space:]]+set|control[[:space:]]+(switch_controllers|set_controller_state|set_hardware_component_state))|openrosde([[:space:]]+(--json|--(project|layout)[[:space:]]+[^[:space:]]+))*[[:space:]]+bringup|(BRINGUP-ROS-ROBOT|bringup-ros-robot)\\.bash)${OPENROSDE_WORD_END_PATTERN}"
OPENROSDE_ROSLAUNCH_PATTERN="${OPENROSDE_WORD_START_PATTERN}roslaunch${OPENROSDE_WORD_END_PATTERN}"
OPENROSDE_ROS2_LAUNCH_PATTERN="${OPENROSDE_WORD_START_PATTERN}ros2[[:space:]]+launch${OPENROSDE_WORD_END_PATTERN}"
OPENROSDE_SAFE_OPTION_PATTERN='[[:space:]]--(files|nodes|dump-params)([[:space:]=]|$)'
OPENROSDE_ROS2_SAFE_OPTION_PATTERN='[[:space:]](--show-args|--show-arguments|-s|--print|--print-description|-p)([[:space:]=]|$)'
OPENROSDE_LAUNCH_FILE_PATTERN="([^[:space:]\"':/]+(\\.launch(\\.(xml|py|yaml))?|_launch\\.(xml|py|yaml)))([[:space:]\"';)]|$)"

################################################################################

# Require a folder, since a check of no file at all would pass.
if [[ "$#" -lt 1 ]]; then
  echo "Error: No folder given. Usage: bash ./ci/check-no-motion.bash <dir> [<dir> ...]"
  exit 1
fi

# Check every command of every file of every folder, and report each command that could move a robot.
OPENROSDE_MOTION_REPORT=""
OPENROSDE_CHECKED_FILE_COUNT=0
for OPENROSDE_CHECKED_DIR in "$@"; do
  if [ ! -d "${OPENROSDE_CHECKED_DIR}" ]; then
    echo "Skipping '${OPENROSDE_CHECKED_DIR}', which is not a folder."
    continue
  fi

  # Read the launch files of simulations that the folder allows.
  OPENROSDE_ALLOWED_LAUNCH_FILES=""
  if [ -f "${OPENROSDE_CHECKED_DIR%/}/allowed-simulation-launches.txt" ]; then
    OPENROSDE_ALLOWED_LAUNCH_FILES="$(grep -v -e '^#' -e '^ *$' "${OPENROSDE_CHECKED_DIR%/}/allowed-simulation-launches.txt" | awk '{ print $1 }')"
  fi

  while IFS= read -r -d '' OPENROSDE_CHECKED_FILE; do
    if [ "$(cd "$(dirname "${OPENROSDE_CHECKED_FILE}")" && pwd)/$(basename "${OPENROSDE_CHECKED_FILE}")" = "${OPENROSDE_NO_MOTION_SCRIPT_FILE}" ] || [ "$(basename "${OPENROSDE_CHECKED_FILE}")" = "allowed-simulation-launches.txt" ]; then
      continue
    fi
    OPENROSDE_CHECKED_FILE_COUNT=$((OPENROSDE_CHECKED_FILE_COUNT + 1))
    OPENROSDE_READ_LINE_NUMBER=0
    while IFS= read -r OPENROSDE_CHECKED_LINE || [ -n "${OPENROSDE_CHECKED_LINE}" ]; do
      OPENROSDE_READ_LINE_NUMBER=$((OPENROSDE_READ_LINE_NUMBER + 1))
      OPENROSDE_LINE_NUMBER=${OPENROSDE_READ_LINE_NUMBER}
      # Join the lines of one command, while a comment ends with its line, whatever its last character.
      while [[ "${OPENROSDE_CHECKED_LINE}" == *\\ ]] && ! [[ "${OPENROSDE_CHECKED_LINE}" =~ ^[[:space:]]*# ]] && { IFS= read -r OPENROSDE_NEXT_LINE || [ -n "${OPENROSDE_NEXT_LINE}" ]; }; do
        OPENROSDE_READ_LINE_NUMBER=$((OPENROSDE_READ_LINE_NUMBER + 1))
        OPENROSDE_CHECKED_LINE="${OPENROSDE_CHECKED_LINE%\\}${OPENROSDE_NEXT_LINE}"
      done
      if [[ "${OPENROSDE_CHECKED_LINE}" =~ ^[[:space:]]*# ]]; then
        continue
      fi
      # Split the line into its commands, then check each one, with the options and the launch file of 'roslaunch' or 'ros2 launch' read before any trailing comment.
      OPENROSDE_CHECKED_COMMANDS="${OPENROSDE_CHECKED_LINE//[;&|()\`]/$'\n'}"
      while IFS= read -r OPENROSDE_CHECKED_COMMAND; do
        OPENROSDE_MOVING_COMMAND=""
        OPENROSDE_LAUNCH_COMMAND=""
        OPENROSDE_CHECKED_OPTIONS="${OPENROSDE_CHECKED_COMMAND%%[[:space:]]#*}"
        OPENROSDE_UNQUOTED_COMMAND="${OPENROSDE_CHECKED_COMMAND//[\"\']/}"
        OPENROSDE_UNQUOTED_COMMAND="${OPENROSDE_UNQUOTED_COMMAND//,/ }"
        if [[ "${OPENROSDE_UNQUOTED_COMMAND}" =~ ${OPENROSDE_MOVING_COMMAND_PATTERN} ]]; then
          OPENROSDE_MOVING_COMMAND="${BASH_REMATCH[2]}"
        elif [[ "${OPENROSDE_UNQUOTED_COMMAND}" =~ ${OPENROSDE_ROSLAUNCH_PATTERN} ]] && ! [[ "${OPENROSDE_CHECKED_OPTIONS}" =~ ${OPENROSDE_SAFE_OPTION_PATTERN} ]]; then
          OPENROSDE_LAUNCH_COMMAND="roslaunch"
        elif [[ "${OPENROSDE_UNQUOTED_COMMAND}" =~ ${OPENROSDE_ROS2_LAUNCH_PATTERN} ]] && ! [[ "${OPENROSDE_CHECKED_OPTIONS}" =~ ${OPENROSDE_ROS2_SAFE_OPTION_PATTERN} ]]; then
          OPENROSDE_LAUNCH_COMMAND="ros2 launch"
        fi
        # Allow a launch command only when it names at least one launch file and the allowlist names every one, since 'roslaunch' and 'ros2 launch' start every launch file they are given.
        if [ -n "${OPENROSDE_LAUNCH_COMMAND}" ]; then
          OPENROSDE_LAUNCH_FILE_COUNT=0
          OPENROSDE_UNREAD_OPTIONS="${OPENROSDE_CHECKED_OPTIONS}"
          while [[ "${OPENROSDE_UNREAD_OPTIONS}" =~ ${OPENROSDE_LAUNCH_FILE_PATTERN} ]]; do
            OPENROSDE_LAUNCH_FILE_COUNT=$((OPENROSDE_LAUNCH_FILE_COUNT + 1))
            if [ -z "${OPENROSDE_ALLOWED_LAUNCH_FILES}" ] || ! printf '%s\n' "${OPENROSDE_ALLOWED_LAUNCH_FILES}" | grep -q -x -F -e "${BASH_REMATCH[1]}"; then
              OPENROSDE_MOVING_COMMAND="${OPENROSDE_LAUNCH_COMMAND}"
            fi
            OPENROSDE_UNREAD_OPTIONS="${OPENROSDE_UNREAD_OPTIONS#*"${BASH_REMATCH[1]}"}"
          done
          if [ "${OPENROSDE_LAUNCH_FILE_COUNT}" -eq 0 ]; then
            OPENROSDE_MOVING_COMMAND="${OPENROSDE_LAUNCH_COMMAND}"
          fi
        fi
        if [ -n "${OPENROSDE_MOVING_COMMAND}" ]; then
          OPENROSDE_MOTION_REPORT="${OPENROSDE_MOTION_REPORT}"$'\n'"  - ${OPENROSDE_CHECKED_FILE}:${OPENROSDE_LINE_NUMBER}: '${OPENROSDE_MOVING_COMMAND}' in: $(echo "${OPENROSDE_CHECKED_COMMAND}" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
        fi
      done <<< "${OPENROSDE_CHECKED_COMMANDS}"
    done < "${OPENROSDE_CHECKED_FILE}"
  done < <(find "${OPENROSDE_CHECKED_DIR}" -type f ! -path '*/.git/*' -print0 | sort -z)
done

################################################################################

# Report the result, and fail if any command could move a robot.
echo "Checked ${OPENROSDE_CHECKED_FILE_COUNT} files for commands that could move a robot."
if [ -n "${OPENROSDE_MOTION_REPORT}" ]; then
  echo "These commands could start a node or move a robot, and only 'roslaunch' or 'ros2 launch' of a simulation that 'allowed-simulation-launches.txt' of its folder names may:${OPENROSDE_MOTION_REPORT}"
  exit 1
fi
