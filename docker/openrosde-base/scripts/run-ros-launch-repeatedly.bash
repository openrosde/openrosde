#!/bin/bash

# This script runs a ROS launch file, with 'roslaunch' on ROS 1 or 'ros2 launch' on ROS 2, and prompts the user to select the execution mode (remote, local, or child shell).
# It is used by the panes of the 'tmux' sessions to conveniently preload launch files, and returns to its prompt when a launch file ends or when 'Ctrl+C' stops it.
# When 'OPENROSDE_PANE_STATE_FILE' names a file, it writes there what the pane does, as JSON, which the dashboard and the 'openrosde' command read on the host, and keeps the log of the current run and of the previous one in the folder 'logs/' beside its folder.
#
# Usage: bash run-ros-launch-repeatedly.bash <launch-file> [launch-args...]
#
# <launch-file>:    The ROS launch file to run (e.g., 'example_roslaunch_file.launch', or 'example_launch_file.launch.xml' on ROS 2).
#                   Optionally, specify the ROS package with the 'package:file.launch' format.
#                   If no package is specified, the 'OPENROSDE_LAUNCH_PACKAGE' environment variable is used.
# [launch-args...]: Optional 'arg:=value' tokens forwarded to 'roslaunch' or 'ros2 launch' as is.
#                   They override a launch file argument without modifying the launch file itself
#                   (e.g., 'run-ros-launch-repeatedly.bash my_robot_launch:my_robot_bringup_default_realworld.launch robot_ip:=192.0.2.10').

################################################################################

# Parse the optional 'package:file.launch' format from the first argument.
if [[ "$1" == *":"* ]]; then
  OPENROSDE_LAUNCH_PACKAGE="${1%%:*}"
  OPENROSDE_LAUNCH_FILE="${1#*:}"
else
  OPENROSDE_LAUNCH_FILE=$1
fi

# Forward the remaining arguments to 'roslaunch' or 'ros2 launch' (e.g., 'robot_ip:=192.0.2.10').
OPENROSDE_LAUNCH_ARGS=("${@:2}")

if [ -z "${OPENROSDE_LAUNCH_FILE}" ]; then
  echo "No launch file is specified."
  exit 1
fi

################################################################################

# Print a string as JSON, with its quotes, its backslashes, and its control characters escaped.
function openrosde-print-json-string () {
  local OPENROSDE_JSON_TEXT="$1"
  OPENROSDE_JSON_TEXT="${OPENROSDE_JSON_TEXT//\\/\\\\}"
  OPENROSDE_JSON_TEXT="${OPENROSDE_JSON_TEXT//\"/\\\"}"
  OPENROSDE_JSON_TEXT="${OPENROSDE_JSON_TEXT//$'\n'/\\n}"
  OPENROSDE_JSON_TEXT="${OPENROSDE_JSON_TEXT//$'\t'/\\t}"
  printf '"%s"' "${OPENROSDE_JSON_TEXT//[[:cntrl:]]/}"
}

# Write the state given as argument to 'OPENROSDE_PANE_STATE_FILE', with the last run of the launch file: 'waiting' before the first one, 'running', 'finished', 'failed', or 'shell'.
# The process ID, which the container shares with the host, and the start time of the process let a reader tell that this script is gone, even once another process takes its ID.
# The file is written beside itself first, so that a reader never sees half of it.
# A script that 'tmux kill-session' left behind leaves the file to the script of the new session, which has the same name, rather than hide what that one runs.
function openrosde-write-pane-state () {
  local OPENROSDE_LAUNCH_ARG OPENROSDE_ARGS_JSON="" OPENROSDE_MODE_JSON=null OPENROSDE_PROCESS_STAT=""
  if [ -z "${OPENROSDE_PANE_STATE_FILE}" ]; then
    return 0
  fi
  if [ "${OPENROSDE_PANE_STATE_WRITTEN}" = "true" ] && [ -f "${OPENROSDE_PANE_STATE_FILE}" ] && ! grep -qF "\"process_id\": $$," "${OPENROSDE_PANE_STATE_FILE}"; then
    return 0
  fi
  OPENROSDE_PANE_STATE_WRITTEN=true
  for OPENROSDE_LAUNCH_ARG in "${OPENROSDE_LAUNCH_ARGS[@]}"; do
    OPENROSDE_ARGS_JSON="${OPENROSDE_ARGS_JSON}${OPENROSDE_ARGS_JSON:+, }$(openrosde-print-json-string "${OPENROSDE_LAUNCH_ARG}")"
  done
  if [ -n "${OPENROSDE_LAUNCH_MODE}" ]; then
    OPENROSDE_MODE_JSON="$(openrosde-print-json-string "${OPENROSDE_LAUNCH_MODE}")"
  fi
  read -r OPENROSDE_PROCESS_STAT 2>/dev/null < "/proc/$$/stat"
  OPENROSDE_PROCESS_STAT="${OPENROSDE_PROCESS_STAT##*) }"
  cat > "${OPENROSDE_PANE_STATE_FILE}.new" <<EOF && mv -f "${OPENROSDE_PANE_STATE_FILE}.new" "${OPENROSDE_PANE_STATE_FILE}"
{
  "package": $(openrosde-print-json-string "${OPENROSDE_LAUNCH_PACKAGE}"),
  "file": $(openrosde-print-json-string "${OPENROSDE_LAUNCH_FILE}"),
  "arguments": [${OPENROSDE_ARGS_JSON}],
  "state": "$1",
  "mode": ${OPENROSDE_MODE_JSON},
  "run_count": ${OPENROSDE_RUN_COUNT},
  "started_at": ${OPENROSDE_RUN_START_TIME:-null},
  "ended_at": ${OPENROSDE_RUN_END_TIME:-null},
  "exit_code": ${OPENROSDE_RUN_EXIT_CODE:-null},
  "interrupted": ${OPENROSDE_RUN_INTERRUPTED},
  "process_id": $$,
  "process_start": $(echo "${OPENROSDE_PROCESS_STAT}" | awk '{ print ($20 == "" ? "null" : $20) }')
}
EOF
}

# Start the log of a new run, and keep the one of the previous run beside it.
# 'tmux' appends the output of the pane to the log, so the log is emptied in place rather than replaced.
# A pane that opened again finds the last run of the script before it in the log, as the state that this one left tells, and copies it at once, since the pane may open once more before its next run.
OPENROSDE_PANE_LOG_FILE=""
if [ -n "${OPENROSDE_PANE_STATE_FILE}" ]; then
  OPENROSDE_PANE_LOG_FILE="$(dirname "$(dirname "${OPENROSDE_PANE_STATE_FILE}")")/logs/$(basename "${OPENROSDE_PANE_STATE_FILE}" .json).log"
  if [ -f "${OPENROSDE_PANE_LOG_FILE}" ] && grep -q '"run_count": [1-9]' "${OPENROSDE_PANE_STATE_FILE}" 2> /dev/null; then
    cp "${OPENROSDE_PANE_LOG_FILE}" "${OPENROSDE_PANE_LOG_FILE%.log}.previous.log"
  fi
fi
function openrosde-start-pane-log () {
  if [ -f "${OPENROSDE_PANE_LOG_FILE}" ]; then
    if [ "${OPENROSDE_RUN_COUNT}" -gt 1 ]; then
      cp "${OPENROSDE_PANE_LOG_FILE}" "${OPENROSDE_PANE_LOG_FILE%.log}.previous.log"
    fi
    : > "${OPENROSDE_PANE_LOG_FILE}"
  fi
}

################################################################################

# Keep the first row of a pane of a session empty, so that its text never touches the title above it, since 'tmux' has no padding for a pane, while the line of the cursor keeps the last row empty.
# The scroll region of the terminal starts at the second row, and 'tmux' still keeps every line that scrolls off in the history of the pane, unlike a terminal outside a session, which so keeps its whole height.
# The region ends at the last row without naming it, since the size that this script reads can be older than the one of the pane, and a line below the region would overwrite the one before it.
# 'tmux' gives a pane its whole height back when its size changes, so the prompt asks for the empty row again, while a launch file that runs goes on over the whole height.
OPENROSDE_PANE_ROW_KEPT=false
trap 'OPENROSDE_PANE_ROW_KEPT=false' WINCH
function openrosde-keep-pane-row () {
  if [ -n "${OPENROSDE_PANE_LOG_FILE}" ] && [ -t 1 ] && [ "${OPENROSDE_PANE_ROW_KEPT}" = "false" ]; then
    OPENROSDE_PANE_ROW_KEPT=true
    # Free a row below the text, move the text down by one row, and scroll only from the second row on.
    printf '\eD\e[A\e[s\e[r\e[H\e[L\e[2r\e[u\e[B'
  fi
}
function openrosde-release-pane-row () {
  if [ "${OPENROSDE_PANE_ROW_KEPT}" = "true" ]; then
    printf '\e[s\e[r\e[u'
    OPENROSDE_PANE_ROW_KEPT=false
  fi
}

################################################################################

# Remember 'Ctrl+C' rather than end with it, so that it stops the launch file alone and the pane stays open.
# The launch file runs in the process group of this script, without job control, so that both receive the key.
# The state file stays with this script, so that no program that it starts writes there.
export -n OPENROSDE_PANE_STATE_FILE
OPENROSDE_PANE_STATE_WRITTEN=false
OPENROSDE_LAUNCH_MODE=""
OPENROSDE_RUN_COUNT=0
OPENROSDE_RUN_START_TIME=""
OPENROSDE_RUN_END_TIME=""
OPENROSDE_RUN_EXIT_CODE=""
OPENROSDE_RUN_INTERRUPTED=false
OPENROSDE_PROMPT_STATE=waiting
set +m
trap 'OPENROSDE_LAUNCH_INTERRUPTED=true' INT

# The prompt and the other messages of this script stand one column off the edge of the pane, like the splash.
OPENROSDE_PROMPT_START=$'\e[4m\e[1m'
OPENROSDE_PROMPT_END=$'\e[0m'
OPENROSDE_KEY_START=$'\e[7m'
OPENROSDE_KEY_END=$'\e[0m'${OPENROSDE_PROMPT_START}
OPENROSDE_PROMPT=""
for OPENROSDE_PROMPT_LINE in \
  "Run '${OPENROSDE_LAUNCH_FILE}${OPENROSDE_LAUNCH_ARGS[*]:+ ${OPENROSDE_LAUNCH_ARGS[*]}}'? Press:" \
  "'${OPENROSDE_KEY_START}r${OPENROSDE_KEY_END}' to run as remote," \
  "'${OPENROSDE_KEY_START}l${OPENROSDE_KEY_END}' to run as local," \
  "'${OPENROSDE_KEY_START}c${OPENROSDE_KEY_END}' to enter a child shell."; do
  OPENROSDE_PROMPT="${OPENROSDE_PROMPT} ${OPENROSDE_PROMPT_START}${OPENROSDE_PROMPT_LINE}${OPENROSDE_PROMPT_END}"$'\n'
done

while true; do
  openrosde-write-pane-state "${OPENROSDE_PROMPT_STATE}"
  # Wait for a key one second at a time, since Bash holds the trap of a new size back until the end of 'read', which returns 142 when the second is over.
  OPENROSDE_PROMPT_TEXT="${OPENROSDE_PROMPT}"
  while true; do
    openrosde-keep-pane-row
    OPENROSDE_READ_EXIT_CODE=0
    read -n 1 -s -t 1 -p "${OPENROSDE_PROMPT_TEXT}" input || OPENROSDE_READ_EXIT_CODE=$?
    if [ "${OPENROSDE_READ_EXIT_CODE}" -ne 142 ]; then
      break;
    fi
    OPENROSDE_PROMPT_TEXT=""
  done
  if [ "${OPENROSDE_READ_EXIT_CODE}" -gt 128 ]; then
    # 'Ctrl+C' at the prompt shows the prompt again.
    echo ""
    continue;
  elif [ "${OPENROSDE_READ_EXIT_CODE}" -ne 0 ]; then
    # The terminal is gone, so no key can come any more.
    break;
  fi
  if [ "${input}" = "r" ]; then
    OPENROSDE_LAUNCH_MODE=remote
    remote_mode;
  elif [ "${input}" = "l" ]; then
    OPENROSDE_LAUNCH_MODE=local
    local_mode;
  elif [ "${input}" = "c" ]; then
    openrosde-release-pane-row
    cat <<EOF

 Starting a new shell process.
 You will return to the above prompt when you exit from this shell.
 Note: The new process does not inherit the mode ('remote_mode' or 'local_mode') from the previously executed 'roslaunch' process.

EOF
    openrosde-write-pane-state shell
    bash -i
    continue;
  else
    continue;
  fi;

  # Run the launch file, and record its start and its end.
  # 'Ctrl+Z' is ignored meanwhile, since it would suspend the launch file with no way to resume it.
  OPENROSDE_RUN_COUNT=$((OPENROSDE_RUN_COUNT + 1))
  OPENROSDE_RUN_START_TIME="$(date +%s)"
  OPENROSDE_RUN_END_TIME=""
  OPENROSDE_RUN_EXIT_CODE=""
  OPENROSDE_RUN_INTERRUPTED=false
  openrosde-keep-pane-row
  openrosde-start-pane-log
  openrosde-write-pane-state running
  trap '' TSTP
  OPENROSDE_LAUNCH_EXIT_CODE=0
  OPENROSDE_LAUNCH_INTERRUPTED=false
  if [ "${OPENROSDE_ROS_VERSION}" = "2" ]; then
    ros2 launch ${OPENROSDE_LAUNCH_PACKAGE} ${OPENROSDE_LAUNCH_FILE} "${OPENROSDE_LAUNCH_ARGS[@]}" || OPENROSDE_LAUNCH_EXIT_CODE=$?
  else
    roslaunch ${OPENROSDE_LAUNCH_PACKAGE} ${OPENROSDE_LAUNCH_FILE} "${OPENROSDE_LAUNCH_ARGS[@]}" || OPENROSDE_LAUNCH_EXIT_CODE=$?
  fi
  trap - TSTP
  OPENROSDE_RUN_EXIT_CODE="${OPENROSDE_LAUNCH_EXIT_CODE}"
  # Bash runs its trap only when 'Ctrl+C' itself ends the command, while 'roslaunch' and 'ros2 launch' catch the key and end on their own, so look in the log for the '^C' that the terminal shows too, at the start of a line or right before the next line of the launch file, unlike a '^C' in a sentence of a node.
  if [ -f "${OPENROSDE_PANE_LOG_FILE}" ] && LC_ALL=C sed $'s/\e\\[[0-9;?]*[A-Za-z]//g' "${OPENROSDE_PANE_LOG_FILE}" | LC_ALL=C grep -aqE $'(^|\r)\\^C([^ .,;:\'")]|$)|\\^C\\['; then
    OPENROSDE_LAUNCH_INTERRUPTED=true
  fi
  OPENROSDE_RUN_INTERRUPTED="${OPENROSDE_LAUNCH_INTERRUPTED}"
  OPENROSDE_RUN_END_TIME="$(date +%s)"

  # Drop the keys pressed while the launch file ran, which would otherwise start it again at once, such as the driver of a real robot.
  while read -r -s -n 1 -t 0.01; do :; done

  # Tell a run that 'Ctrl+C' stopped, whatever its exit code, from one that failed, and say so above the prompt.
  OPENROSDE_RUN_DURATION=$((OPENROSDE_RUN_END_TIME - OPENROSDE_RUN_START_TIME))
  printf -v OPENROSDE_RUN_DURATION '%d:%02d:%02d' "$((OPENROSDE_RUN_DURATION / 3600))" "$((OPENROSDE_RUN_DURATION / 60 % 60))" "$((OPENROSDE_RUN_DURATION % 60))"
  if [ "${OPENROSDE_RUN_INTERRUPTED}" = "true" ]; then
    OPENROSDE_PROMPT_STATE=finished
    echo " Stopped after ${OPENROSDE_RUN_DURATION}, last run as ${OPENROSDE_LAUNCH_MODE}."
  else
    if [ "${OPENROSDE_RUN_EXIT_CODE}" -eq 0 ]; then
      OPENROSDE_PROMPT_STATE=finished
    else
      OPENROSDE_PROMPT_STATE=failed
    fi
    echo " Ended with the exit code ${OPENROSDE_RUN_EXIT_CODE} after ${OPENROSDE_RUN_DURATION}, last run as ${OPENROSDE_LAUNCH_MODE}."
  fi
  echo "" # Display an empty line.
done
trap - INT WINCH

cat <<EOF

 Starting a new shell process.
 Note: The new process does not inherit the mode ('remote_mode' or 'local_mode') from the previously executed 'roslaunch' process.

EOF

exec bash -i
