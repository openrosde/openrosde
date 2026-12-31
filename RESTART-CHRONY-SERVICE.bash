#!/bin/bash

# This script resyncs the host and robot clocks via Chrony.
# Docker containers use the host clock, so their time is accurate if the host clock is.
# The robot side lives in the Chrony script of the active setup or platform, 'scripts/<setup>/restart-chrony-service.bash' or 'scripts/<platform>/restart-chrony-service.bash', if it has one.
#
# Usage: bash ./RESTART-CHRONY-SERVICE.bash [docker-project]
#
# [docker-project]: Used to resolve the OpenRoSDE environment variables.
#                   Default value is '$USER'.

################################################################################

# Load the OpenRoSDE environment variables.
source ./scripts/load-openrosde-env.bash "$1"

################################################################################

# Restart the Chrony service on the host machine.

echo "Restarting the Chrony service on the host machine (password required)..."

if ! sudo service chrony restart; then
  echo "Error: The Chrony service did not restart on the host machine." >&2
  exit 1
fi
echo "Waiting for 5 seconds to ensure the Chrony service restarts..."
sleep 5
echo "Checking Chrony service status..."
sudo systemctl status --no-pager chrony
chronyc sources

echo "Chrony service restarted on the host machine."

################################################################################

# Run the Chrony script of the setup, or else of the platform, in the core or in an extension, if either has one.
OPENROSDE_CHRONY_SCRIPT_PATH="$(openrosde-find-setup-file "scripts/%s/restart-chrony-service.bash")"
if [ -n "${OPENROSDE_CHRONY_SCRIPT_PATH}" ]; then
  bash "${OPENROSDE_CHRONY_SCRIPT_PATH}"
else
  echo "No robot Chrony restart is configured for the '${OPENROSDE_ROBOT_PLATFORM}' platform."
fi
