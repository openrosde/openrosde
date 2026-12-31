# General guidelines and recommendations for writing 'Dockerfile':
# https://docs.docker.com/engine/userguide/eng-image/dockerfile_best-practices/

################################################################################

# Pull the Ubuntu 20.04 (Focal Fossa) parent Docker image with CUDA/cuDNN support from the official Nvidia registry.
# https://hub.docker.com/r/nvidia/cuda/
FROM nvidia/cuda:11.2.2-cudnn8-devel-ubuntu20.04

################################################################################

# Set up the time zone to avoid using 'DEBIAN_FRONTEND=noninteractive' inside 'Dockerfile' (best practice).
# This removes the interactive installation of 'tzdata' included in 'ros-noetic-desktop-full'.
ARG TIMEZONE="Asia/Tokyo"
RUN echo ${TIMEZONE} > /etc/timezone \
  && ln -s /usr/share/zoneinfo/${TIMEZONE} /etc/localtime

# Install 'tzdata' without interaction.
RUN apt-get update && apt-get install -y --no-install-recommends \
  tzdata \
  && apt-get clean && rm -rf /var/lib/apt/lists/*

################################################################################

# Set up Python 3 with Setuptools for ROS-based development.

# Gather the Python 3 tools from the Ubuntu repositories.
RUN apt-get update && apt-get install -y --no-install-recommends \
  python3-pip \
  python3-setuptools \
  && apt-get clean && rm -rf /var/lib/apt/lists/*

# Upgrade Python Pip.
RUN pip3 install --upgrade pip

# Redirect 'python' shebangs to 'python3' for compatibility with older ROS packages.
RUN apt-get update && apt-get install -y --no-install-recommends \
  python-is-python3 \
  && apt-get clean && rm -rf /var/lib/apt/lists/*

################################################################################

# Install ROS Noetic Ninjemys (LTS).
# http://wiki.ros.org/noetic/Installation/Ubuntu

# Install tools required for the ROS installation.
RUN apt-get update && apt-get install -y --no-install-recommends \
  curl \
  && apt-get clean && rm -rf /var/lib/apt/lists/*

# Add the ROS repository key.
# https://wiki.ros.org/noetic/Installation/Ubuntu
RUN curl -fsSL https://raw.githubusercontent.com/ros/rosdistro/master/ros.asc -o /usr/share/keyrings/ros-archive-keyring.asc

# Add the ROS repository to the sources list.
RUN echo "deb [signed-by=/usr/share/keyrings/ros-archive-keyring.asc] http://packages.ros.org/ros/ubuntu focal main" > /etc/apt/sources.list.d/ros-latest.list

# Install the recommended ROS 'desktop' packages and developer tools.
RUN apt-get update && apt-get install -y --no-install-recommends \
  ros-noetic-desktop-full \
  python3-catkin-tools \
  python3-rosdep \
  && apt-get clean && rm -rf /var/lib/apt/lists/*

# Initialize 'rosdep'.
# http://wiki.ros.org/rosdep
RUN rosdep init

################################################################################

# Install the FlexBE App dependencies.
# https://github.com/FlexBE/flexbe_app

# Gather the FlexBE App dependencies from the Ubuntu repositories.
RUN apt-get update && apt-get install -y --no-install-recommends \
  libxtst-dev \
  libcanberra-gtk3-module \
  upower \
  && apt-get clean && rm -rf /var/lib/apt/lists/*

################################################################################

# Install miscellaneous ROS packages/tools.
RUN apt-get update && apt-get install -y --no-install-recommends \
  ros-noetic-moveit \
  ros-noetic-moveit-servo \
  ros-noetic-rosbridge-suite \
  && apt-get clean && rm -rf /var/lib/apt/lists/*

################################################################################

# Install miscellaneous Ubuntu packages/tools.
RUN apt-get update && apt-get install -y --no-install-recommends \
  git \
  iproute2 \
  iputils-ping \
  mesa-utils \
  nano \
  net-tools \
  psmisc \
  unzip \
  wget \
  wmctrl \
  x11-apps \
  && apt-get clean && rm -rf /var/lib/apt/lists/*

################################################################################

# Build the file service of ROS#, which serves the meshes of the robot description to clients of 'rosbridge', such as Coarobo Viewport and Coarobo Sightline.
# https://github.com/siemens/ros-sharp/tree/2.3.1/ROS%20Packages/ROS1/file_server
# No ROS distribution releases it, so it is built from the release '2.3.1', checked by commit, with the patches of 'docker/openrosde-base-ros1/patches/ros-sharp/'.
# It installs into '/opt/ros/noetic' like a package of the distribution, with the flags that 'bloom' passes for a binary package, so no setup script changes.
ARG OPENROSDE_ROS_SHARP_VERSION=2.3.1
ARG OPENROSDE_ROS_SHARP_COMMIT=9e2644e1b201605417308e8d1a67cdd6b012b31c
COPY ./docker/openrosde-base-ros1/patches/ros-sharp/ /tmp/ros-sharp-patches/
RUN git clone --quiet --depth 1 --filter=blob:none --no-checkout --branch ${OPENROSDE_ROS_SHARP_VERSION} https://github.com/siemens/ros-sharp.git /tmp/ros-sharp \
  && test "$(git -C /tmp/ros-sharp rev-parse HEAD)" = "${OPENROSDE_ROS_SHARP_COMMIT}" \
  && git -C /tmp/ros-sharp checkout --quiet HEAD -- "ROS Packages/ROS1/file_server" LICENSE.md \
  && cp -R "/tmp/ros-sharp/ROS Packages/ROS1/file_server" /tmp/file_server \
  && cd /tmp/file_server \
  && for OPENROSDE_PATCH in /tmp/ros-sharp-patches/*.patch; do git apply "${OPENROSDE_PATCH}" || exit 1; done \
  && mkdir build && cd build \
  && . /opt/ros/noetic/setup.sh \
  && cmake .. -DCMAKE_BUILD_TYPE=Release -DCATKIN_BUILD_BINARY_PACKAGE=1 -DCMAKE_INSTALL_PREFIX=/opt/ros/noetic -DCMAKE_PREFIX_PATH=/opt/ros/noetic \
  && make -j"$(nproc)" && make install \
  && cp /tmp/ros-sharp/LICENSE.md /opt/ros/noetic/share/file_server/LICENSE.md \
  && cd / && rm -rf /tmp/ros-sharp /tmp/file_server /tmp/ros-sharp-patches

################################################################################

# Install the converter of robot meshes, which gives every mesh its GLB for the file service above, as 'docs/robot-models.md' describes.
# Both base images hold the same one in '/opt/mesh2glb', with a Python and libraries of its own, since it needs a newer Python than the one of Ubuntu 20.04, all pinned by 'pyproject.toml' and 'uv.lock'.
# uv only serves this step, so it is mounted from its own image, pinned by digest, and stays out of this one.
# https://docs.astral.sh/uv/guides/integration/docker/
COPY ./docker/openrosde-base/mesh2glb/. /opt/mesh2glb/
RUN --mount=from=ghcr.io/astral-sh/uv:0.14.0@sha256:63f073253f2826c7776cfd6072c08003422c4ada0ed87c7edc734ad2358f2c7f,source=/uv,target=/usr/local/bin/uv \
  UV_PYTHON_INSTALL_DIR=/opt/mesh2glb/python UV_NO_CACHE=1 uv sync --project /opt/mesh2glb --locked --managed-python

################################################################################

# Install miscellaneous Python 3 packages/tools.
# RUN pip3 install \
#   TODO \
#   TODO

################################################################################

# Set up the Bash shell environment.

# Define the working directory.
WORKDIR /root/

# Set the OpenRoSDE root directory inside the container.
ARG OPENROSDE_CONTAINER_ROOT_DIR=/root/OpenRoSDE
ENV OPENROSDE_CONTAINER_ROOT_DIR=${OPENROSDE_CONTAINER_ROOT_DIR}

# Copy the helper scripts to the working directory.
COPY ./docker/openrosde-base/scripts/. ${OPENROSDE_CONTAINER_ROOT_DIR}/docker/openrosde-base/scripts/
RUN chmod -R +x ${OPENROSDE_CONTAINER_ROOT_DIR}/docker/openrosde-base/scripts/*

# Setup the Bash shell environment with '/root/.bashrc'.
RUN echo "source ${OPENROSDE_CONTAINER_ROOT_DIR}/docker/openrosde-base/scripts/initialize-bash-shell.bash" >> /root/.bashrc

# Force color prompt in terminal.
RUN sed -i 's/#force_color_prompt=yes/force_color_prompt=yes/' /root/.bashrc

# Pass variables for version traceability.
ARG OPENROSDE_DOCKERFILE_COMMIT_SHORT_SHA
ENV OPENROSDE_DOCKER_IMAGE_VERSION=${OPENROSDE_DOCKERFILE_COMMIT_SHORT_SHA}

# Add the OpenRoSDE root directory to the safe Git repository list.
RUN git config --global --add safe.directory ${OPENROSDE_CONTAINER_ROOT_DIR}

# Overwrite the entry point of the parent image.
ENTRYPOINT []

# Enter the container with a Bash shell.
CMD ["/bin/bash"]
