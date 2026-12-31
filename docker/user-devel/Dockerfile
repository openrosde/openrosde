# General guidelines and recommendations for writing 'Dockerfile':
# https://docs.docker.com/engine/userguide/eng-image/dockerfile_best-practices/

################################################################################

# Inherit from the platform-specific OpenRoSDE image which provides the platform tools, or from the last Docker layer of the active extensions on top of it.
# The 'OPENROSDE_ROBOT_PLATFORM' and 'OPENROSDE_PLATFORM_IMAGE' build arguments are injected from the OpenRoSDE environment.
ARG OPENROSDE_ROBOT_PLATFORM
ARG OPENROSDE_PLATFORM_IMAGE=ghcr.io/openrosde/${OPENROSDE_ROBOT_PLATFORM}-devel:main
FROM ${OPENROSDE_PLATFORM_IMAGE}

################################################################################

# Install user-defined system dependencies.
# Add your own 'apt-get install' or 'pip3 install' commands here.
# Example:
#
# RUN apt-get update && apt-get install -y --no-install-recommends \
#   my-package-1 \
#   my-package-2 \
#   && apt-get clean && rm -rf /var/lib/apt/lists/*
#
# RUN pip3 install \
#   my-python-package==1.0.0
#
# The 'pip3' example above is for a platform on ROS 1.
# The image of a platform on ROS 2 holds no 'pip3', and Ubuntu 26.04 lets it install into the system with '--break-system-packages' only, so prefer an Ubuntu package there, such as 'python3-my-package'.
# Example on ROS 2:
#
# RUN apt-get update && apt-get install -y --no-install-recommends \
#   python3-pip \
#   && apt-get clean && rm -rf /var/lib/apt/lists/*
#
# RUN pip3 install --break-system-packages \
#   my-python-package==1.0.0

################################################################################

# Convert every COLLADA, STL, and OBJ mesh installed in the images into a GLB beside it, for the file service of 'rosbridge_server_default.launch', as 'docs/robot-models.md' describes.
# The converter comes with the base image, in '/opt/mesh2glb'.
# This layer is built locally only, so the GLBs of meshes that may not be redistributed are never published.
# The meshes of the workspaces get theirs from 'scripts/generate-mesh-glbs.bash', since the workspaces are mounted at run time.
# The distribution of ROS of the platform image names the folder of its installed packages, '/opt/ros/<distribution>/share'.
ARG OPENROSDE_ROS_DISTRO=noetic
RUN /opt/mesh2glb/.venv/bin/python -I /opt/mesh2glb/generate-mesh-glbs.py --jobs "$(nproc)" "/opt/ros/${OPENROSDE_ROS_DISTRO}/share" > /dev/null

################################################################################

# Embed the commit hash of this Dockerfile for traceability.
# 'OPENROSDE_DOCKER_IMAGE_VERSION' keeps the commit of the platform image, which the shell of the container prints and compares with the Dockerfile of the platform.
ARG OPENROSDE_DOCKERFILE_COMMIT_SHORT_SHA
