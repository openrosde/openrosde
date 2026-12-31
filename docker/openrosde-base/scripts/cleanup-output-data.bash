#!/bin/bash

# This script deletes files and data output at runtime to clean up the environment between experiment trials.
#
# Usage: bash cleanup-output-data.bash

################################################################################

# Print message when there is no data to clean up.
echo "No output data requires clean-up at the moment."

################################################################################

# Delete all output data inside the 'package' package.
# OPENROSDE_ROBOT_PLATFORM_ROS_WS="${OPENROSDE_ROBOT_PLATFORM_ROOT_DIR}/${OPENROSDE_ROS_WORKSPACE_FOLDER}/${OPENROSDE_ROBOT_PACKAGE_NAME}_${OPENROSDE_ROS_WORKSPACE_SUFFIX}"
# rm -r ${OPENROSDE_ROBOT_PLATFORM_ROS_WS}/src/package/data/output/*
