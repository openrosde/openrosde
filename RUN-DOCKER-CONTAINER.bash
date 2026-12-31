#!/bin/bash

# This script runs a Docker container instance with a name based on [docker-project].
#
# Usage: bash ./RUN-DOCKER-CONTAINER.bash [docker-project] [ros-launch] [launch-args...]
#
# [docker-project]: Used to name the Docker container and create multiple instances if needed.
#                   Default value is '$USER'.
# [ros-launch]:     Used to automatically preload a ROS launch file when entering the Docker container for convenience.
#                   Format is '[<package>:]<filename>.launch', or '[<package>:]<filename>.launch.xml' or '[<package>:]<filename>.launch.py' for a platform on ROS 2.
#                   Use '--no-exec' to start the container without entering it.
# [launch-args...]: Optional 'arg:=value' tokens forwarded to 'roslaunch', or to 'ros2 launch' on ROS 2, after the launch file.
#                   They override a launch file argument without modifying the launch file itself
#                   (e.g., 'bash ./RUN-DOCKER-CONTAINER.bash myproject my_robot_launch:my_robot_bringup_default_realworld.launch robot_ip:=192.0.2.10').
#
# It stops with the exit code of Docker Compose when the container does not start.
# While a 'tmux' session of 'RUN-TMUX-SESSION.bash' or a launch file runs in the container, it enters the container as it is, without the settings changed since.

################################################################################

# Load the OpenRoSDE environment variables.
source ./scripts/load-openrosde-env.bash "$1"

# Load the function that tells whether a launch file runs in a container.
source ./scripts/find-running-launches.bash

################################################################################

# Stop and remove any OpenRoSDE container from a different platform under the same Docker project.
# This allows switching platforms by simply changing '.env.custom' without manual cleanup.
# Uses 'docker compose down' to properly clean up the Docker Compose project state.
# The labels of Docker Compose match the project exactly, where the end of a name would take 'my-test' for 'test'.
OPENROSDE_OTHER_CONTAINERS=$(docker ps -a --filter "label=com.docker.compose.project=${OPENROSDE_DOCKER_PROJECT}" --filter "label=com.docker.compose.service=openrosde" --format "{{.Names}}" | grep -vxF "${OPENROSDE_DOCKER_CONTAINER}")
if [ -n "${OPENROSDE_OTHER_CONTAINERS}" ]; then
  # Refuse while the 'tmux' session of such a container runs, or a launch file outside it, which may drive a real robot and would end with the container.
  for OPENROSDE_OTHER_CONTAINER in ${OPENROSDE_OTHER_CONTAINERS}; do
    if tmux has-session -t "=${OPENROSDE_OTHER_CONTAINER%-1}" > /dev/null 2>&1; then
      echo "Error: The 'tmux' session '${OPENROSDE_OTHER_CONTAINER%-1}' of another platform still runs, and starting '${OPENROSDE_ROBOT_PLATFORM}' would stop its container '${OPENROSDE_OTHER_CONTAINER}'." >&2
      echo "Select its platform again and close it with './openrosde close --project ${OPENROSDE_DOCKER_PROJECT}' first, or start this platform under another project name." >&2
      echo "For a session from before an update of OpenRoSDE, attach to it with \"tmux attach -t '=${OPENROSDE_OTHER_CONTAINER%-1}'\", stop its launch files with 'Ctrl+C', and end it with \"tmux kill-session -t '=${OPENROSDE_OTHER_CONTAINER%-1}'\"." >&2
      exit 1
    fi
    if openrosde-container-runs-launch-file "${OPENROSDE_OTHER_CONTAINER}"; then
      echo "Error: A launch file still runs in the container '${OPENROSDE_OTHER_CONTAINER}' of another platform, and starting '${OPENROSDE_ROBOT_PLATFORM}' would stop it." >&2
      openrosde-print-launch-stop-advice "${OPENROSDE_OTHER_CONTAINER}" >&2
      echo "You can also start this platform under another project name." >&2
      exit 1
    fi
  done
  echo "Switching platform: stopping previous container(s)..."
  docker compose -p ${OPENROSDE_DOCKER_PROJECT} -f ./docker/docker-compose.yaml down 2>/dev/null
fi

################################################################################

# Build the list of Docker Compose files.
OPENROSDE_COMPOSE_FILES=(-f ./docker/docker-compose.yaml)

# Add the overlay of the platform, then the overlays of the active extensions and the setup, in the order 'scripts/load-extension-paths.bash' lists them.
# Relative paths in an overlay are resolved against './docker/' of the core, as Docker Compose resolves them against the first file.
for OPENROSDE_COMPOSE_OVERLAY_FILE in "${OPENROSDE_COMPOSE_OVERLAY_FILES[@]}"; do
  OPENROSDE_COMPOSE_FILES+=(-f "${OPENROSDE_COMPOSE_OVERLAY_FILE}")
done

# Add the user overlay (always present, ships with OpenRoSDE).
OPENROSDE_COMPOSE_FILES+=(-f ./docker/docker-compose-user.yaml)

# Add the overlay of the GPU that the host has.
if [ -e /proc/driver/nvidia/version ]; then
  # Native Nvidia GPU detected: enable GPU acceleration via Nvidia Container Toolkit.
  OPENROSDE_COMPOSE_FILES+=(-f ./docker/docker-compose-nvidia.yaml)
elif [ -e /dev/dxg ]; then
  # WSL 2 GPU detected: enable GPU-accelerated rendering via the WSLg D3D12 Mesa driver.
  OPENROSDE_COMPOSE_FILES+=(-f ./docker/docker-compose-wsl.yaml)
fi

# Run the Docker container in the background.
# Any change of './docker/docker-compose*.yaml', of a setting, of an image, or of 'DISPLAY' over SSH makes Docker Compose recreate the container, which ends every program in it.
# So a running container is entered as it is while its 'tmux' session runs, whose panes would all close otherwise, or while a launch file runs in it, such as the driver of a real robot in another terminal.
OPENROSDE_RUNNING_SESSION_NAME="openrosde-${OPENROSDE_ROBOT_PLATFORM}-${OPENROSDE_DOCKER_PROJECT}"
if tmux has-session -t "=${OPENROSDE_RUNNING_SESSION_NAME}" > /dev/null 2>&1 && [ "$(docker inspect --format '{{.State.Running}}' "${OPENROSDE_DOCKER_CONTAINER}" 2>/dev/null)" = "true" ]; then
  # Refuse a setup other than the one that the session runs, as 'RUN-TMUX-SESSION.bash' does, since a new shell reads the settings selected now, such as the address of another robot.
  OPENROSDE_RUNNING_SESSION_SETUP="$(tmux show-options -v -t "=${OPENROSDE_RUNNING_SESSION_NAME}:" @openrosde-setup 2>/dev/null)"
  if [ -n "${OPENROSDE_RUNNING_SESSION_SETUP}" ] && [ "${OPENROSDE_ROBOT_SETUP}" != "${OPENROSDE_RUNNING_SESSION_SETUP}" ]; then
    echo "Error: The 'tmux' session '${OPENROSDE_RUNNING_SESSION_NAME}' runs the setup '${OPENROSDE_RUNNING_SESSION_SETUP}' in the container '${OPENROSDE_DOCKER_CONTAINER}', not '${OPENROSDE_ROBOT_SETUP}'." >&2
    echo "Close it with './openrosde close --project ${OPENROSDE_DOCKER_PROJECT}' first, or select its setup again with 'bash ./SWITCH-ROBOT-SETUP.bash ${OPENROSDE_RUNNING_SESSION_SETUP}'." >&2
    exit 1
  fi
  echo "Entering the running container '${OPENROSDE_DOCKER_CONTAINER}' of the 'tmux' session, which takes changed settings once the session is closed and started again."
elif openrosde-container-runs-launch-file "${OPENROSDE_DOCKER_CONTAINER}"; then
  echo "Entering the running container '${OPENROSDE_DOCKER_CONTAINER}' of a launch file, which takes changed settings once the launch file is stopped and this script runs again."
else
  OPENROSDE_CONTAINER_EXIT_CODE=0
  docker compose -p ${OPENROSDE_DOCKER_PROJECT} "${OPENROSDE_COMPOSE_FILES[@]}" up -d openrosde || OPENROSDE_CONTAINER_EXIT_CODE=$?
  if [ "${OPENROSDE_CONTAINER_EXIT_CODE}" -ne 0 ]; then
    echo "Error: The container '${OPENROSDE_DOCKER_CONTAINER}' did not start, and Docker Compose ended with the exit code ${OPENROSDE_CONTAINER_EXIT_CODE}." >&2
    exit "${OPENROSDE_CONTAINER_EXIT_CODE}"
  fi
fi

################################################################################

# Configure the known host names with '/etc/hosts' in the Docker container.

if [ -n "${OPENROSDE_ROBOT_HOSTNAME}" ]; then
  OPENROSDE_ROBOT_RESOLVED_HOSTNAME=${OPENROSDE_ROBOT_HOSTNAME}
  echo "Now resolving local host name '${OPENROSDE_ROBOT_RESOLVED_HOSTNAME}'..."
  OPENROSDE_ROBOT_IP=$(avahi-resolve -4 --name ${OPENROSDE_ROBOT_RESOLVED_HOSTNAME} | cut -f 2)
  if ! command -v avahi-resolve > /dev/null 2>&1; then
    echo "Failed to execute 'avahi-resolve'. You may need to install 'avahi-utils'."
  elif [ ! -z "${OPENROSDE_ROBOT_IP}" ]; then
    echo "Successfully resolved host name '${OPENROSDE_ROBOT_RESOLVED_HOSTNAME}' as '${OPENROSDE_ROBOT_IP}': '/etc/hosts' in the container is automatically updated."
    # Leave the file alone when it already names the robot so, since every pane of a session runs this script at about the same time.
    docker exec -i ${OPENROSDE_DOCKER_CONTAINER} bash <<EOF
grep -qxF '${OPENROSDE_ROBOT_IP} ${OPENROSDE_ROBOT_RESOLVED_HOSTNAME}' /etc/hosts && exit 0;
sed -n -e '/^[^#[:space:]]*[[:space:]]\+${OPENROSDE_ROBOT_RESOLVED_HOSTNAME}\$/!p' /etc/hosts > /etc/hosts.tmp;
echo '${OPENROSDE_ROBOT_IP} ${OPENROSDE_ROBOT_RESOLVED_HOSTNAME}' >> /etc/hosts.tmp
cp /etc/hosts.tmp /etc/hosts;
EOF
  else
    echo "Failed to resolve host name '${OPENROSDE_ROBOT_RESOLVED_HOSTNAME}': '/etc/hosts' in the container was not automatically updated."
  fi
fi

################################################################################

# Display GUIs through X Server by granting access to the user 'root' of this machine, as whom the programs of the container run, and to no other user.
xhost +SI:localuser:root

################################################################################

# Pass the 'tmux' session into the shell of the container in the first pane of a session, whose environment alone 'RUN-TMUX-SESSION.bash' gives 'OPENROSDE_TMUX_SESSION_NAME' and 'OPENROSDE_TMUX_SESSION_LAYOUT'.
# That shell prints the splash of 'scripts/print-tmux-splash.bash' right before the prompt of the pane, after the output that it clears when it starts, with the Docker project and the container, and plain when 'NO_COLOR' is set.
OPENROSDE_DOCKER_EXEC_OPTIONS=()
if [ -n "${OPENROSDE_TMUX_SESSION_NAME}" ]; then
  OPENROSDE_DOCKER_EXEC_OPTIONS+=(--env "OPENROSDE_TMUX_SESSION_NAME=${OPENROSDE_TMUX_SESSION_NAME}" --env "OPENROSDE_TMUX_SESSION_LAYOUT=${OPENROSDE_TMUX_SESSION_LAYOUT}")
  OPENROSDE_DOCKER_EXEC_OPTIONS+=(--env "OPENROSDE_DOCKER_PROJECT=${OPENROSDE_DOCKER_PROJECT}" --env "OPENROSDE_DOCKER_CONTAINER=${OPENROSDE_DOCKER_CONTAINER}")
  if [ -n "${NO_COLOR}" ]; then
    OPENROSDE_DOCKER_EXEC_OPTIONS+=(--env "NO_COLOR=${NO_COLOR}")
  fi
fi

# Pass the file where the pane of a session records the state of its launch file, which 'RUN-TMUX-SESSION.bash' names from the root of the repository, which the container mounts.
if [ -n "${OPENROSDE_PANE_STATE_FILE}" ]; then
  OPENROSDE_DOCKER_EXEC_OPTIONS+=(--env "OPENROSDE_PANE_STATE_FILE=${OPENROSDE_CONTAINER_ROOT_DIR}/${OPENROSDE_PANE_STATE_FILE}")
fi

# Name the 'tmux' session in the environment of every shell that a pane opens, which tells 'docker/openrosde-base/scripts/end-session-shells.bash' the shells that the session leaves when it closes.
if [ -n "${TMUX}" ]; then
  OPENROSDE_DOCKER_EXEC_OPTIONS+=(--env "OPENROSDE_PANE_SESSION=$(tmux display-message -p -t "${TMUX_PANE}" '#{session_name}')")
fi

################################################################################

# Enter the Docker container with a Bash shell (with or without preloading a custom [ros-launch] file).
# Skip entering the container if '--no-exec' is passed as the second argument.
if [ "$2" = "--no-exec" ]; then
  exit 0
elif [ -z "$2" ]; then
  docker exec -i -t "${OPENROSDE_DOCKER_EXEC_OPTIONS[@]}" ${OPENROSDE_DOCKER_CONTAINER} bash
else
  # Quote the launch file and its arguments again for the shell of the container, so that a value with spaces or quotes arrives as it is.
  OPENROSDE_LAUNCH_COMMAND="$(printf ' %q' "${@:2}")"
  docker exec -i -t "${OPENROSDE_DOCKER_EXEC_OPTIONS[@]}" ${OPENROSDE_DOCKER_CONTAINER} bash -i -c "source ${OPENROSDE_CONTAINER_ROOT_DIR}/docker/openrosde-base/scripts/run-ros-launch-repeatedly.bash${OPENROSDE_LAUNCH_COMMAND}"
fi
