#!/bin/bash

# This script checks that the goal watchdog of the core cancels the goals of a client that goes silent, and no other goal, inside the test container of a setup on ROS 2, with no network.
# It starts 'goal_watchdog_default.launch.xml' of the core, which only ever cancels goals, for an action that 'ci/check-goal-watchdog.py' serves itself and that moves nothing, and 'rosbridge_server_default.launch.xml', which starts no robot node.
# Everything it starts stops when it ends.
#
# Usage: bash ./ci/check-goal-watchdog.bash

################################################################################

# Load the settings and the workspaces, as a shell of the container does, and keep the nodes on this machine.
source "${OPENROSDE_CONTAINER_ROOT_DIR}/scripts/load-openrosde-settings.bash" "${OPENROSDE_CONTAINER_ROOT_DIR}"
if [ "${OPENROSDE_ROS_VERSION}" != "2" ]; then
  echo "Left out the check of the goal watchdog, which exists on ROS 2 alone."
  exit 0
fi
source /opt/ros/${OPENROSDE_ROS_DISTRO}/setup.bash
source "${OPENROSDE_CONTAINER_ROOT_DIR}/docker/openrosde-base/scripts/source-ros-workspaces.bash" > /dev/null
export ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST ROS_DOMAIN_ID="${OPENROSDE_ROS2_DOMAIN_ID}"
unset ROS_STATIC_PEERS

# Stop the whole process group of each 'ros2 launch' when this script ends, interrupted first, then killed.
function openrosde-ci-stop-launches () {
  local PID
  for PID in "${OPENROSDE_CI_LAUNCH_PIDS[@]}"; do kill -INT -- "-${PID}" > /dev/null 2>&1; done
  for PID in "${OPENROSDE_CI_LAUNCH_PIDS[@]}"; do
    for OPENROSDE_CI_WAIT_SECOND in $(seq 1 15); do kill -0 -- "-${PID}" > /dev/null 2>&1 || break; sleep 1; done
    kill -KILL -- "-${PID}" > /dev/null 2>&1
  done
}

# Start the watchdog for the action of the check and 'rosbridge', then run the check.
OPENROSDE_CI_LAUNCH_PIDS=()
trap openrosde-ci-stop-launches EXIT
setsid ros2 launch openrosde_launch goal_watchdog_default.launch.xml "actions:=['/openrosde_ci/count']" timeout:=1.0 < /dev/null > /tmp/openrosde-ci-goal-watchdog.log 2>&1 &
OPENROSDE_CI_LAUNCH_PIDS+=($!)
setsid ros2 launch openrosde_launch rosbridge_server_default.launch.xml < /dev/null > /tmp/openrosde-ci-goal-watchdog-rosbridge.log 2>&1 &
OPENROSDE_CI_LAUNCH_PIDS+=($!)
timeout 120 python3 "${OPENROSDE_CONTAINER_ROOT_DIR}/ci/check-goal-watchdog.py"
OPENROSDE_CI_EXIT_CODE=$?
if [ "${OPENROSDE_CI_EXIT_CODE}" -ne 0 ]; then
  echo "The log of 'goal_watchdog_default.launch.xml' ends with:"
  tail -n 40 /tmp/openrosde-ci-goal-watchdog.log
  echo "The log of 'rosbridge_server_default.launch.xml' ends with:"
  tail -n 40 /tmp/openrosde-ci-goal-watchdog-rosbridge.log
fi
exit ${OPENROSDE_CI_EXIT_CODE}
