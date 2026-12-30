#!/bin/bash

# This script tells whether a launch file runs in a Docker container, such as the driver of a real robot, which would end with the container.
# It covers what the 'tmux' sessions do not show: a launch file that 'RUN-DOCKER-CONTAINER.bash' started in a terminal, one started in a shell of the container, and one that 'tmux kill-session' left there.
# It is sourced by 'RUN-DOCKER-CONTAINER.bash' and by 'BUILD-DOCKER-IMAGE.bash' before they stop, remove, or recreate a container.
#
# Usage: source ./scripts/find-running-launches.bash

################################################################################

# Print the process ID of every 'roslaunch' and 'ros2 launch' in the container given as argument, one per line, as 'is_launch_command' of 'cli/openrosde_cli/state.py' reads a command line.
# A container that does not run, or that does not exist, holds none.
function openrosde-print-launch-processes () {
  docker top "$1" -eo pid,args 2>/dev/null | grep -E '^ *[0-9]+ +(([^ ]*/)?(python[0-9.]*|bash|sh) +)?([^ ]*/)?(roslaunch|ros2 +launch)( |$)' | awk '{ print $1 }'
}

# Tell whether a launch file runs in the container given as argument.
function openrosde-container-runs-launch-file () {
  [ -n "$(openrosde-print-launch-processes "$1")" ]
}

# Say how to stop the launch files of the container given as argument, whose terminal may be gone, while the container shares its process IDs with the host.
function openrosde-print-launch-stop-advice () {
  echo "Stop it with 'Ctrl+C' in its terminal first, or with 'docker exec $1 kill -INT $(openrosde-print-launch-processes "$1" | paste -s -d ' ' -)' when that terminal is gone."
  echo "Then run 'docker exec $1 bash -ic openrosde-kill-ros-nodes' for what a simulation leaves behind."
}
