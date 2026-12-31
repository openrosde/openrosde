#!/bin/bash

# This script initializes the Docker container at startup by starting required services and keeping the container running in the background.
# It is referenced in 'docker-compose.yaml' and invoked when the container is (re)started.
#
# Usage: bash initialize-docker-container.bash

################################################################################

# Start the D-Bus daemon.
service dbus start

################################################################################

# Refresh the ROS repository key of ROS 1 to prevent signature verification errors on older images, while the images of ROS 2 take theirs from the package 'ros2-apt-source'.
# A network without internet, such as the one of a robot, delays the start by a few seconds at most, and an incomplete download never replaces the key.
if [ -d /opt/ros/noetic ]; then
  curl -fsSL --connect-timeout 5 --max-time 20 https://raw.githubusercontent.com/ros/rosdistro/master/ros.asc -o /usr/share/keyrings/ros-archive-keyring.asc.new \
    && mv -f /usr/share/keyrings/ros-archive-keyring.asc.new /usr/share/keyrings/ros-archive-keyring.asc
fi

################################################################################

# Keep the Docker container running in the background.
# https://stackoverflow.com/questions/30209776/docker-container-will-automatically-stop-after-docker-run-d
tail -f /dev/null
