#!/bin/bash

# This script checks that every FlexBE behavior of a setup on ROS 2 loads, and that its states follow and give up their goals as they should, inside the test container of the setup, with no network.
# It runs 'ci/check-flexbe-behaviors.py', which builds the state machine of each behavior and starts none of them, then 'ci/check-flexbe-goals.py' and 'ci/check-moveit-state.py', which send goals to actions of their own, so nothing moves.
# On ROS 1 it does nothing, since the FlexBE App checks a behavior there.
#
# Usage: bash ./ci/check-flexbe-behaviors.bash

################################################################################

# Load the settings and the workspaces, as a shell of the container does, and keep the nodes on this machine.
source "${OPENROSDE_CONTAINER_ROOT_DIR}/scripts/load-openrosde-settings.bash" "${OPENROSDE_CONTAINER_ROOT_DIR}"
if [ "${OPENROSDE_ROS_VERSION}" != "2" ]; then
  exit 0
fi
source /opt/ros/${OPENROSDE_ROS_DISTRO}/setup.bash
source "${OPENROSDE_CONTAINER_ROOT_DIR}/docker/openrosde-base/scripts/source-ros-workspaces.bash" > /dev/null
export ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST ROS_DOMAIN_ID="${OPENROSDE_ROS2_DOMAIN_ID}"
unset ROS_STATIC_PEERS

################################################################################

# Load the behaviors of the workspaces, then check the goals of their states.
OPENROSDE_CI_EXIT_CODE=0
timeout 300 python3 "${OPENROSDE_CONTAINER_ROOT_DIR}/ci/check-flexbe-behaviors.py" "${OPENROSDE_CONTAINER_ROOT_DIR}" || OPENROSDE_CI_EXIT_CODE=1
timeout 120 python3 "${OPENROSDE_CONTAINER_ROOT_DIR}/ci/check-flexbe-goals.py" || OPENROSDE_CI_EXIT_CODE=1
timeout 120 python3 "${OPENROSDE_CONTAINER_ROOT_DIR}/ci/check-moveit-state.py" || OPENROSDE_CI_EXIT_CODE=1
exit ${OPENROSDE_CI_EXIT_CODE}
