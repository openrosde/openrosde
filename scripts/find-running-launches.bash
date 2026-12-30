#!/bin/bash

# This script tells whether a launch file runs in a Docker container, such as the driver of a real robot, which would end with the container.
# It covers what the 'tmux' sessions do not show: a launch file that 'RUN-DOCKER-CONTAINER.bash' started in a terminal, one started in a shell of the container, and one that 'tmux kill-session' left there.
# It is sourced by 'RUN-DOCKER-CONTAINER.bash' and by 'BUILD-DOCKER-IMAGE.bash' before they stop, remove, or recreate a container.
#
# Usage: source ./scripts/find-running-launches.bash

################################################################################

# Tell whether 'roslaunch' or 'ros2 launch' runs in the container given as argument, as 'is_launch_command' of 'cli/openrosde_cli/state.py' reads a command line.
# A container that does not run, or that does not exist, holds none.
function openrosde-container-runs-launch-file () {
  docker top "$1" -eo pid,args 2>/dev/null | grep -qE '^ *[0-9]+ +(([^ ]*/)?(python[0-9.]*|bash|sh) +)?([^ ]*/)?(roslaunch|ros2 +launch)( |$)'
}
