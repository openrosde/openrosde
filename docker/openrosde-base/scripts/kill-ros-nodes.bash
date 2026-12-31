#!/bin/bash

# This script stops every ROS process of this Docker container: the launch files, the nodes, 'roscore', and 'rosmaster' on ROS 1, or the launch files, the nodes, the simulations of Gazebo, and the ROS 2 daemon on ROS 2.
# The container shares the process list and the network of its host, so the script tells the processes of this container by their mount namespace, and leaves alone those of another container, of the host, and of the computer of a robot.
# On ROS 1, it names the nodes that it leaves alone, since the ROS master of a robot lists them too.
#
# Usage: bash kill-ros-nodes.bash

################################################################################

# Print the processes of this container whose command line matches a regular expression, one ID per line, apart from this shell.
function openrosde-list-container-processes () {
  local OPENROSDE_PROCESS_ID
  for OPENROSDE_PROCESS_ID in $(pgrep -f -- "$1"); do
    if [ "${OPENROSDE_PROCESS_ID}" != "$$" ] && [ "$(readlink "/proc/${OPENROSDE_PROCESS_ID}/ns/mnt")" = "$(readlink /proc/self/ns/mnt)" ]; then
      echo "${OPENROSDE_PROCESS_ID}"
    fi
  done
}

# Send a signal to the processes of this container whose command line matches a regular expression, wait up to the given number of seconds until they are gone, then kill those left.
function openrosde-stop-container-processes () {
  local OPENROSDE_PROCESS_ID OPENROSDE_WAIT_COUNT=0
  for OPENROSDE_PROCESS_ID in $(openrosde-list-container-processes "$2"); do
    kill -s "$1" "${OPENROSDE_PROCESS_ID}" 2>/dev/null
  done
  while [ "${OPENROSDE_WAIT_COUNT}" -lt "$(($3 * 2))" ] && [ -n "$(openrosde-list-container-processes "$2")" ]; do
    sleep 0.5
    OPENROSDE_WAIT_COUNT=$((OPENROSDE_WAIT_COUNT + 1))
  done
  for OPENROSDE_PROCESS_ID in $(openrosde-list-container-processes "$2"); do
    kill -s KILL "${OPENROSDE_PROCESS_ID}" 2>/dev/null
  done
}

################################################################################

if [ "${OPENROSDE_ROS_VERSION}" = "2" ]; then
  # Interrupt every 'ros2 launch', which stops the nodes it started, and the node of every 'ros2 run', which passes no signal on.
  openrosde-stop-container-processes INT "ros2 launch" 15
  for OPENROSDE_RUN_PROCESS_ID in $(openrosde-list-container-processes "ros2 run"); do
    for OPENROSDE_NODE_PROCESS_ID in $(pgrep -P "${OPENROSDE_RUN_PROCESS_ID}"); do
      kill -s INT "${OPENROSDE_NODE_PROCESS_ID}" 2>/dev/null
    done
  done

  # Stop every node left, which runs with '--ros-args', then Gazebo, whose process is 'gz sim' or 'gz-sim-main', and the daemon.
  openrosde-stop-container-processes TERM "--ros-args" 5
  openrosde-stop-container-processes TERM "gz[ -]sim" 5
  openrosde-stop-container-processes TERM "ros2-daemon" 5
else
  # Interrupt every 'roslaunch', which stops the nodes it started, then every node left, which 'roslaunch' starts with '__name:='.
  # A node that is interrupted leaves the ROS master, which may be the one of a robot, while a node that is killed stays listed there.
  openrosde-stop-container-processes INT "bin/roslaunch" 20
  openrosde-stop-container-processes INT "__name:=" 5

  # Stop the nodes that 'rosrun' started, which only the ROS master knows, and name those of other containers and computers.
  OPENROSDE_LEFT_NODE_NAMES=""
  while read -r OPENROSDE_NODE_PROCESS_ID OPENROSDE_NODE_NAME; do
    if [ "${OPENROSDE_NODE_PROCESS_ID}" = "-" ]; then
      OPENROSDE_LEFT_NODE_NAMES="${OPENROSDE_LEFT_NODE_NAMES} ${OPENROSDE_NODE_NAME}"
    elif [ -n "${OPENROSDE_NODE_PROCESS_ID}" ]; then
      kill -s INT "${OPENROSDE_NODE_PROCESS_ID}" 2>/dev/null
    fi
  done < <(python3 "${OPENROSDE_CONTAINER_ROOT_DIR}/docker/openrosde-base/scripts/list-container-nodes.py")
  if [ -n "${OPENROSDE_LEFT_NODE_NAMES}" ]; then
    echo "These nodes keep running, since they belong to another container or another computer, such as a robot:${OPENROSDE_LEFT_NODE_NAMES}"
    echo "Stop one of them with 'rosnode kill <node>', only when you know what it does."
  fi

  # Interrupt 'roscore', which stops 'rosmaster' and the node 'rosout' that it starts again whenever it ends, then kill what is left of them.
  openrosde-stop-container-processes INT "bin/roscore" 10
  openrosde-stop-container-processes KILL "bin/rosmaster" 1
  openrosde-stop-container-processes KILL "__name:=rosout" 1
fi
