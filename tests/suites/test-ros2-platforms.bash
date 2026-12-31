#!/bin/bash

# This suite checks the platforms on ROS 2 beside those on ROS 1, with every call to Docker and to ROS stubbed, so that no check builds an image, starts a container, or starts a node.
# It covers what the loader resolves for a platform that declares 'OPENROSDE_ROS_VERSION=2' and for a platform on ROS 1 of the same extension, the refusal of another version, the base image that the build reads, the scripts of the container on ROS 2, the launch check, the check that no script moves a robot with the commands of ROS 2, the matrices of the CI, and the test of the core alone and of a setup on ROS 2.
# It uses the extension 'openrosde-platform-foo', which holds the platform 'foo' on ROS 1 and the platform 'foo-ros2' on ROS 2, as a platform repository may hold both.
#
# Usage: bash ./tests/run.bash test-ros2-platforms

################################################################################

# Load the helpers and create the scratch copy.
source "${OPENROSDE_TEST_SOURCE_DIR}/tests/load-test-helpers.bash"
openrosde-test-create-copy
OPENROSDE_TEST_FOO_DIR="extensions/openrosde-platform-foo"
OPENROSDE_TEST_REGISTRY="registry.example.com/acme/openrosde"

# Create the platform 'foo' on ROS 1 and the platform 'foo-ros2' on ROS 2 in one extension, each with its template, image, overlay, workspace, and panes, and a shell configuration that names the launch package of 'foo-ros2'.
openrosde-test-create-extension openrosde-platform-foo
openrosde-test-write-platform-template "${OPENROSDE_TEST_FOO_DIR}" foo
openrosde-test-write-platform-template "${OPENROSDE_TEST_FOO_DIR}" foo-ros2
printf '%s\n' "OPENROSDE_ROS_VERSION=2" "OPENROSDE_ROS_DISTRO=lyrical" >> "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/env/foo-ros2.env"
for OPENROSDE_TEST_PLATFORM_NAME in foo foo-ros2; do
  openrosde-test-write-file "${OPENROSDE_TEST_FOO_DIR}/docker/${OPENROSDE_TEST_PLATFORM_NAME}-devel/Dockerfile" "FROM scratch"
  openrosde-test-write-file "${OPENROSDE_TEST_FOO_DIR}/docker/docker-compose-${OPENROSDE_TEST_PLATFORM_NAME}.yaml" "services: {}"
done
mkdir -p "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/ros1/foo_catkin_ws/src" "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/ros2/foo_colcon_ws/src"
openrosde-test-write-file "${OPENROSDE_TEST_FOO_DIR}/tmux/foo.panes" "default-gazebo  robot  foo_bringup_default_gazebo.launch"
openrosde-test-write-file "${OPENROSDE_TEST_FOO_DIR}/tmux/foo-ros2.panes" \
  "default-gazebo     robot  foo_bringup_default_gazebo.launch.xml" \
  "default-realworld  robot  foo_rviz_default.launch.py use_sim_time:=false" \
  "*                  extra  shell"
openrosde-test-write-file "${OPENROSDE_TEST_FOO_DIR}/scripts/foo-ros2/initialize-bash-shell.bash" "OPENROSDE_LAUNCH_PACKAGE=openrosde_foo_launch"

# Replace the stub of 'colcon', which logs its call with the folder it runs in.
cat > "${OPENROSDE_TEST_STUB_DIR}/colcon" <<'EOF'
#!/bin/bash
echo "colcon $* in ${PWD} with MAKEFLAGS=${MAKEFLAGS}" >> "${OPENROSDE_TEST_COMMAND_LOG}"
if [ -n "${OPENROSDE_TEST_FAILING_CALL}" ] && [[ "colcon $*" == *"${OPENROSDE_TEST_FAILING_CALL}"* ]]; then
  exit 1
fi
exit 0
EOF

# Replace the stub of 'docker', which logs the base image and the distribution that a call of Docker Compose reads, and lists the network 'bridge' of a container until it is disconnected.
cat > "${OPENROSDE_TEST_STUB_DIR}/docker" <<'EOF'
#!/bin/bash
echo "docker $*" >> "${OPENROSDE_TEST_COMMAND_LOG}"
case "$*" in
  "compose "*)
    echo "compose reads ${OPENROSDE_BASE_IMAGE_NAME} ${OPENROSDE_ROS_DISTRO}" >> "${OPENROSDE_TEST_COMMAND_LOG}"
    ;;
  "inspect --format {{ range "*)
    echo "bridge "
    ;;
  "inspect --format {{ len "*)
    grep -q '^docker network disconnect ' "${OPENROSDE_TEST_COMMAND_LOG}" && echo 0 || echo 1
    ;;
esac
if [ -n "${OPENROSDE_TEST_FAILING_CALL}" ] && [[ "$*" == *"${OPENROSDE_TEST_FAILING_CALL}"* ]]; then
  exit 1
fi
exit 0
EOF

# Print the base image and the workspace folders that the loader names for the selected setup.
function openrosde-test-print-ros-names () {
  (
    cd "${OPENROSDE_TEST_ROOT_DIR}" || exit 1
    source ./scripts/load-openrosde-env.bash test > /dev/null 2>&1
    echo "ros: ${OPENROSDE_ROS_VERSION} ${OPENROSDE_ROS_DISTRO} ${OPENROSDE_BASE_IMAGE_NAME} ${OPENROSDE_ROS_WORKSPACE_FOLDER} ${OPENROSDE_ROS_WORKSPACE_SUFFIX}"
  )
}

################################################################################

# Check what the loader resolves for the platform on ROS 2 and for the platform on ROS 1 of the same extension.
openrosde-test-select-template "${OPENROSDE_TEST_FOO_DIR}/env/foo-ros2.env"
openrosde-test-check "resolves the colcon workspaces, the base image of ROS 2, and the panes and the overlay of the platform on ROS 2 alone" \
  "$(printf '%s\n' \
    "ros: 2 lyrical openrosde-base-ros2 ros2 colcon_ws" \
    "workspaces: ./ros2/openrosde_colcon_ws ./${OPENROSDE_TEST_FOO_DIR}/ros2/foo_colcon_ws ./ros2/user_colcon_ws" \
    "overlays: ./${OPENROSDE_TEST_FOO_DIR}/docker/docker-compose-foo-ros2.yaml" \
    "panes: ./${OPENROSDE_TEST_FOO_DIR}/tmux/foo-ros2.panes ./tmux/openrosde-ros2.panes" \
    "platform-dockerfile: docker/foo-ros2-devel/Dockerfile")" \
  "$(openrosde-test-print-ros-names; openrosde-test-print-paths | grep -E '^(workspaces|overlays|panes|platform-dockerfile):')"
openrosde-test-select-template "${OPENROSDE_TEST_FOO_DIR}/env/foo.env"
openrosde-test-check "resolves the Catkin workspaces, the base image of ROS 1, and the panes and the overlay of the platform on ROS 1 of the same extension, as before" \
  "$(printf '%s\n' \
    "ros: 1 noetic openrosde-base-ros1 ros1 catkin_ws" \
    "workspaces: ./ros1/openrosde_catkin_ws ./${OPENROSDE_TEST_FOO_DIR}/ros1/foo_catkin_ws ./ros1/user_catkin_ws" \
    "overlays: ./${OPENROSDE_TEST_FOO_DIR}/docker/docker-compose-foo.yaml" \
    "panes: ./${OPENROSDE_TEST_FOO_DIR}/tmux/foo.panes ./tmux/openrosde-ros1.panes")" \
  "$(openrosde-test-print-ros-names; openrosde-test-print-paths | grep -E '^(workspaces|overlays|panes):')"

# Check that an entry script refuses a version of ROS other than '1' or '2' before calling Docker.
echo "OPENROSDE_ROS_VERSION=3" >> "${OPENROSDE_TEST_ROOT_DIR}/.env.custom"
openrosde-test-run bash ./BUILD-DOCKER-IMAGE.bash test
openrosde-test-check "refuses another version of ROS before calling Docker" \
  "$(printf '%s\n' "status 1" "0 Docker calls" "Error: 'OPENROSDE_ROS_VERSION' is '3' in '.env' or '.env.custom', but it must be '1' for ROS 1 or '2' for ROS 2.")" \
  "$(echo "status ${OPENROSDE_TEST_EXIT_CODE}"; echo "$(openrosde-test-print-calls | grep -c '^docker ') Docker calls"; echo "${OPENROSDE_TEST_OUTPUT}" | grep '^Error:')"

# Check that the build reads the base image of ROS 2 and its distribution, and names it when its pull fails.
openrosde-test-select-template "${OPENROSDE_TEST_FOO_DIR}/env/foo-ros2.env"
openrosde-test-run bash ./BUILD-DOCKER-IMAGE.bash local
openrosde-test-check "builds the base image of ROS 2 for a platform on ROS 2, with its distribution" \
  "compose reads openrosde-base-ros2 lyrical" \
  "$(openrosde-test-print-calls | grep '^compose reads' | sort -u)"
echo "OPENROSDE_DOCKER_BUILD_FALLBACK=false" >> "${OPENROSDE_TEST_ROOT_DIR}/.env.custom"
OPENROSDE_TEST_FAILING_CALL="pull openrosde-base" openrosde-test-run bash ./BUILD-DOCKER-IMAGE.bash test
openrosde-test-check "names the base image of ROS 2 when its pull fails" \
  "Error: The pull of 'ghcr.io/openrosde/openrosde-base-ros2:dev' failed, and 'OPENROSDE_DOCKER_BUILD_FALLBACK=false' does not build it locally." \
  "$(echo "${OPENROSDE_TEST_OUTPUT}" | grep '^Error:')"
openrosde-test-select-template "${OPENROSDE_TEST_FOO_DIR}/env/foo-ros2.env"

################################################################################

# Check the scripts of the container on ROS 2, which run with the settings exported as in a shell of the container.
OPENROSDE_TEST_CONTAINER_SHELL='set -a; source ./.env; source ./.env.custom; set +a; export OPENROSDE_CONTAINER_ROOT_DIR="${PWD}";'
mkdir -p "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/ros2/foo_colcon_ws/install/old" "${OPENROSDE_TEST_ROOT_DIR}/ros2/openrosde_colcon_ws/log"
echo "OPENROSDE_BUILD_JOBS=4" >> "${OPENROSDE_TEST_ROOT_DIR}/.env.custom"
openrosde-test-run bash -c "${OPENROSDE_TEST_CONTAINER_SHELL} bash ./docker/openrosde-base/scripts/reset-ros-workspaces.bash"
openrosde-test-check "resets the colcon workspaces of the distribution of ROS 2: updates 'rosdep' for it, removes their spaces, initializes nothing, and builds each in order with the jobs of 'OPENROSDE_BUILD_JOBS'" \
  "$(printf '%s\n' "status 0" "rosdep update --rosdistro lyrical" \
    "colcon build --parallel-workers 4 in ./ros2/openrosde_colcon_ws with MAKEFLAGS=-j4 -l4" \
    "colcon build --parallel-workers 4 in ./${OPENROSDE_TEST_FOO_DIR}/ros2/foo_colcon_ws with MAKEFLAGS=-j4 -l4" \
    "colcon build --parallel-workers 4 in ./ros2/user_colcon_ws with MAKEFLAGS=-j4 -l4" \
    "removed spaces" "0 Catkin calls")" \
  "$(echo "status ${OPENROSDE_TEST_EXIT_CODE}"; openrosde-test-print-calls | grep -E '^(rosdep|colcon) '
    [ ! -e "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/ros2/foo_colcon_ws/install" ] && [ ! -e "${OPENROSDE_TEST_ROOT_DIR}/ros2/openrosde_colcon_ws/log" ] && echo "removed spaces"
    echo "$(openrosde-test-print-calls | grep -c -E '^catkin') Catkin calls")"
OPENROSDE_TEST_FAILING_CALL="colcon" openrosde-test-run bash -c "${OPENROSDE_TEST_CONTAINER_SHELL} bash ./docker/openrosde-base/scripts/build-ros-workspaces.bash"
openrosde-test-check "fails and names the workspaces that 'colcon build' fails to build" \
  "$(printf '%s\n' "status 1" "Failed to build the ROS workspaces: ./ros2/openrosde_colcon_ws ./${OPENROSDE_TEST_FOO_DIR}/ros2/foo_colcon_ws ./ros2/user_colcon_ws")" \
  "$(echo "status ${OPENROSDE_TEST_EXIT_CODE}"; echo "${OPENROSDE_TEST_OUTPUT}" | grep '^Failed to build' | sed "s#${OPENROSDE_TEST_ROOT_DIR}#.#g")"
cat > "${OPENROSDE_TEST_STUB_DIR}/colcon" <<'EOF'
#!/bin/bash
[ -n "${OPENROSDE_TEST_FAILING_CALL}" ] && exit 1
mkdir -p install && echo "echo sourced ${PWD}/install/setup.bash" > install/setup.bash
exit 0
EOF
openrosde-test-run bash -c "${OPENROSDE_TEST_CONTAINER_SHELL} source ./docker/openrosde-base/scripts/source-ros-workspaces.bash"
openrosde-test-check "sources nothing from a colcon workspace that has not been built" \
  "0 sourced" \
  "$(echo "${OPENROSDE_TEST_OUTPUT}" | grep -c '^sourced') sourced"
openrosde-test-run bash -c "${OPENROSDE_TEST_CONTAINER_SHELL} source ./docker/openrosde-base/scripts/build-ros-workspaces.bash > /dev/null; source ./docker/openrosde-base/scripts/source-ros-workspaces.bash"
openrosde-test-check "sources the install space of every colcon workspace in order" \
  "$(printf '%s\n' "sourced ./ros2/openrosde_colcon_ws/install/setup.bash" "sourced ./${OPENROSDE_TEST_FOO_DIR}/ros2/foo_colcon_ws/install/setup.bash" "sourced ./ros2/user_colcon_ws/install/setup.bash")" \
  "$(echo "${OPENROSDE_TEST_OUTPUT}" | grep '^sourced' | sed "s#${OPENROSDE_TEST_ROOT_DIR}#.#g")"
rm -rf "${OPENROSDE_TEST_ROOT_DIR}"/ros2/*/install "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}"/ros2/*/install
openrosde-test-run bash -c "${OPENROSDE_TEST_CONTAINER_SHELL} timeout 3 bash ./docker/openrosde-base/scripts/run-ros-launch-repeatedly.bash openrosde_foo_launch:foo_bringup_default_gazebo.launch.xml gui:=false <<< l"
openrosde-test-check "runs a launch file with 'ros2 launch' on ROS 2" \
  "ros2 launch openrosde_foo_launch foo_bringup_default_gazebo.launch.xml gui:=false" \
  "$(openrosde-test-print-calls | grep -E '^(ros2|roslaunch) ' | sort -u)"

# Check that a launch argument with quotes and spaces, here two in a row, reaches 'ros2 launch' in one piece, through the shell of the container.
openrosde-test-run bash ./RUN-DOCKER-CONTAINER.bash test openrosde_foo_launch:foo_bringup_default_gazebo.launch.xml "names:=['left',  'right']"
OPENROSDE_TEST_LAUNCH_WORDS="$(openrosde-test-print-calls | grep '^docker exec .*run-ros-launch-repeatedly.bash' | tail -n 1 | sed 's/.*run-ros-launch-repeatedly.bash //')"
openrosde-test-run bash -c "${OPENROSDE_TEST_CONTAINER_SHELL} timeout 3 bash ./docker/openrosde-base/scripts/run-ros-launch-repeatedly.bash ${OPENROSDE_TEST_LAUNCH_WORDS} <<< l"
openrosde-test-check "passes a launch argument with quotes and spaces in one piece" \
  "ros2 launch openrosde_foo_launch foo_bringup_default_gazebo.launch.xml names:=['left',  'right']" \
  "$(openrosde-test-print-calls | grep -E '^(ros2|roslaunch) ' | sort -u)"

# Check the network settings of the container shell on ROS 2, local by default, then remote with the robot as a static peer.
OPENROSDE_TEST_SHELL_REPORT=""
for OPENROSDE_TEST_MASTER_HOSTNAME in localhost foo-robot.local; do
  echo "OPENROSDE_ROS_REMOTE_HOSTNAME=${OPENROSDE_TEST_MASTER_HOSTNAME}" >> "${OPENROSDE_TEST_ROOT_DIR}/.env.custom"
  openrosde-test-run bash -c 'export OPENROSDE_CONTAINER_ROOT_DIR="${PWD}" OPENROSDE_DOCKER_IMAGE_VERSION=def5678; source ./docker/openrosde-base/scripts/initialize-bash-shell.bash > /dev/null 2>&1; echo "${ROS_DOMAIN_ID} ${ROS_AUTOMATIC_DISCOVERY_RANGE} ${ROS_STATIC_PEERS} ${ROS_MASTER_URI} ${ROS_PACKAGE_PATH} ${OPENROSDE_LAUNCH_PACKAGE}"'
  OPENROSDE_TEST_SHELL_REPORT="${OPENROSDE_TEST_SHELL_REPORT}${OPENROSDE_TEST_MASTER_HOSTNAME}: ${OPENROSDE_TEST_OUTPUT}"$'\n'
done
openrosde-test-check "sets the domain and the discovery of ROS 2, no master and no package path of ROS 1, and the launch package that the platform names" \
  "$(printf '%s\n' "localhost: 0 LOCALHOST    openrosde_foo_launch" "foo-robot.local: 0 SUBNET foo-robot.local   openrosde_foo_launch")" \
  "${OPENROSDE_TEST_SHELL_REPORT%$'\n'}"
openrosde-test-run bash -c 'export OPENROSDE_CONTAINER_ROOT_DIR="${PWD}" OPENROSDE_DOCKER_IMAGE_VERSION=def5678; source ./docker/openrosde-base/scripts/initialize-bash-shell.bash 2>&1 | grep "^  Sourcing the ROS distribution"'
openrosde-test-check "sources the distribution of ROS 2 that the platform declares" \
  "  Sourcing the ROS distribution from '/opt/ros/lyrical/setup.bash'." \
  "${OPENROSDE_TEST_OUTPUT}"
openrosde-test-select-template "${OPENROSDE_TEST_FOO_DIR}/env/foo.env"
openrosde-test-run bash -c 'export OPENROSDE_CONTAINER_ROOT_DIR="${PWD}" OPENROSDE_DOCKER_IMAGE_VERSION=def5678; source ./docker/openrosde-base/scripts/initialize-bash-shell.bash > /dev/null 2>&1; echo "${ROS_MASTER_URI} ${ROS_AUTOMATIC_DISCOVERY_RANGE}|${ROS_PACKAGE_PATH}"'
openrosde-test-check "keeps the master and the package path of ROS 1 for the platform on ROS 1" \
  "http://localhost:11311 |:${OPENROSDE_TEST_ROOT_DIR}/ros1/openrosde_catkin_ws/src/:${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/ros1/foo_catkin_ws/src/:${OPENROSDE_TEST_ROOT_DIR}/ros1/user_catkin_ws/src/" \
  "${OPENROSDE_TEST_OUTPUT}"
openrosde-test-select-template "${OPENROSDE_TEST_FOO_DIR}/env/foo-ros2.env"

################################################################################

# Check the launch entry points of the platform on ROS 2, with a stand-in for the script that resolves them, which needs ROS 2.
openrosde-test-write-file ci/resolve-launch-file.py \
  "import os, sys" \
  "call = ' '.join(['resolve', *sys.argv[1:]])" \
  "print(call, file=open(os.environ['OPENROSDE_TEST_COMMAND_LOG'], 'a'))" \
  "failing_call = os.environ.get('OPENROSDE_TEST_FAILING_CALL')" \
  "print('Error: no such file' if failing_call and failing_call in call else '3 programs')" \
  "sys.exit(1 if failing_call and failing_call in call else 0)"
openrosde-test-run env OPENROSDE_CONTAINER_ROOT_DIR="${OPENROSDE_TEST_ROOT_DIR}" bash ./ci/check-launch-files.bash foo-ros2
openrosde-test-check "resolves every entry point of the platform and of the core on ROS 2, in the launch package of the platform, with no 'roslaunch'" \
  "$(printf '%s\n' "status 0" "Checked 6 launch entry points of 'foo-ros2'." "Left out the node names of the 2 layouts of 'foo-ros2', since two nodes of one name do not stop each other on ROS 2." \
    "resolve openrosde_foo_launch foo_bringup_default_gazebo.launch.xml" \
    "resolve openrosde_foo_launch foo_rviz_default.launch.py use_sim_time:=false" \
    "resolve openrosde_launch flexbe_webui_default.launch.xml" "resolve openrosde_launch rosbridge_server_default.launch.xml" \
    "resolve openrosde_launch rqt_suite_default.launch.xml" \
    "resolve openrosde_user_launch user_example_default.launch.xml" \
    "0 roslaunch calls")" \
  "$(echo "status ${OPENROSDE_TEST_EXIT_CODE}"; echo "${OPENROSDE_TEST_OUTPUT}" | grep -E '^(Error|Checked|Left out)'; openrosde-test-print-calls | grep '^resolve ' | sort; echo "$(openrosde-test-print-calls | grep -c '^roslaunch') roslaunch calls")"
OPENROSDE_TEST_FAILING_CALL="foo_rviz_default" openrosde-test-run env OPENROSDE_CONTAINER_ROOT_DIR="${OPENROSDE_TEST_ROOT_DIR}" bash ./ci/check-launch-files.bash foo-ros2
openrosde-test-check "fails when an entry point does not resolve on ROS 2, and says why" \
  "$(printf '%s\n' "status 1" "Error: no such file" "  - openrosde_foo_launch foo_rviz_default.launch.py use_sim_time:=false")" \
  "$(echo "status ${OPENROSDE_TEST_EXIT_CODE}"; echo "${OPENROSDE_TEST_OUTPUT}" | grep -E '^(Error|  - )')"

################################################################################

# Check a robot whose name holds a '-', which the name of its workspace and of its launch package cannot hold.
openrosde-test-write-platform-template "${OPENROSDE_TEST_FOO_DIR}" foo-bar-ros2
printf '%s\n' "OPENROSDE_ROS_VERSION=2" "OPENROSDE_ROS_DISTRO=lyrical" >> "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/env/foo-bar-ros2.env"
openrosde-test-write-file "${OPENROSDE_TEST_FOO_DIR}/tmux/foo-bar-ros2.panes" "default-simulation  robot  foo_bar_bringup_default_simulation.launch.xml"
mkdir -p "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/ros2/foo_bar_colcon_ws/src" "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/ros2/abc_colcon_ws/src"
openrosde-test-select-template "${OPENROSDE_TEST_FOO_DIR}/env/foo-bar-ros2.env"
openrosde-test-run env OPENROSDE_CONTAINER_ROOT_DIR="${OPENROSDE_TEST_ROOT_DIR}" bash ./ci/check-launch-files.bash foo-bar-ros2
openrosde-test-check "names the workspace and the launch package of a robot whose name holds a '-' with '_', in the launch check and in a shell of the container" \
  "$(printf '%s\n' "status 0" "resolve openrosde_foo_bar_launch foo_bar_bringup_default_simulation.launch.xml" \
    "workspaces: ./ros2/openrosde_colcon_ws ./${OPENROSDE_TEST_FOO_DIR}/ros2/foo_bar_colcon_ws ./${OPENROSDE_TEST_FOO_DIR}/ros2/abc_colcon_ws ./${OPENROSDE_TEST_FOO_DIR}/ros2/foo_colcon_ws ./ros2/user_colcon_ws" \
    "openrosde_foo_bar_launch")" \
  "$(echo "status ${OPENROSDE_TEST_EXIT_CODE}"; openrosde-test-print-calls | grep '^resolve .*foo_bar'; openrosde-test-print-paths | grep '^workspaces:'
    openrosde-test-run bash -c 'export OPENROSDE_CONTAINER_ROOT_DIR="${PWD}" OPENROSDE_DOCKER_IMAGE_VERSION=def5678; source ./docker/openrosde-base/scripts/initialize-bash-shell.bash > /dev/null 2>&1; echo "${OPENROSDE_LAUNCH_PACKAGE}"'; echo "${OPENROSDE_TEST_OUTPUT}")"
rm -r "${OPENROSDE_TEST_ROOT_DIR:?}/${OPENROSDE_TEST_FOO_DIR}/env/foo-bar-ros2.env" "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/tmux/foo-bar-ros2.panes" "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/ros2/foo_bar_colcon_ws" "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/ros2/abc_colcon_ws"
openrosde-test-select-template "${OPENROSDE_TEST_FOO_DIR}/env/foo-ros2.env"

################################################################################

# Check the panes of the core alone on ROS 2, which hold no FlexBE App, since no release of it exists for ROS 2 Lyrical.
cp "${OPENROSDE_TEST_ROOT_DIR}/.env.custom" "${OPENROSDE_TEST_WORK_DIR}/env.custom.before"
openrosde-test-write-file .env.custom "OPENROSDE_ROBOT_PLATFORM=" "OPENROSDE_ROBOT_SETUP=" "OPENROSDE_ROBOT_EXTENSIONS="
grep -E '^OPENROSDE_ROS_(VERSION|DISTRO)=' "${OPENROSDE_TEST_ROOT_DIR}/env/openrosde-ros2.env" >> "${OPENROSDE_TEST_ROOT_DIR}/.env.custom"
openrosde-test-run env OPENROSDE_CONTAINER_ROOT_DIR="${OPENROSDE_TEST_ROOT_DIR}" bash ./ci/check-launch-files.bash openrosde-ros2
openrosde-test-check "checks the panes of the core alone on ROS 2, with no platform" \
  "$(printf '%s\n' "status 0" "Checked 4 launch entry points of 'openrosde-ros2'." \
    "resolve openrosde_launch flexbe_webui_default.launch.xml" "resolve openrosde_launch rosbridge_server_default.launch.xml" \
    "resolve openrosde_launch rqt_suite_default.launch.xml" \
    "resolve openrosde_user_launch user_example_default.launch.xml")" \
  "$(echo "status ${OPENROSDE_TEST_EXIT_CODE}"; echo "${OPENROSDE_TEST_OUTPUT}" | grep -E '^(Error|Checked)'; openrosde-test-print-calls | grep '^resolve ' | sort)"
cp "${OPENROSDE_TEST_WORK_DIR}/env.custom.before" "${OPENROSDE_TEST_ROOT_DIR}/.env.custom"

################################################################################

# Check the commands of ROS 2 that could move a robot in a folder of scripts, with launch files of simulations of ROS 2 allowed.
openrosde-test-write-file ci-ros2/check-in-container.bash \
  "#!/bin/bash" \
  "# A comment may name ros2 run and ros2 launch freely." \
  "ros2 launch --show-args acme_bringup robot.launch.py" \
  "ros2 launch -s acme_bringup robot.launch.py" \
  "ros2 launch acme_bringup robot.launch.xml --print" \
  "ros2 launch acme_sim sim_world_gazebo.launch.xml gui:=false &" \
  "ros2 launch rosbridge_server rosbridge_websocket_launch.xml max_message_size:=1000000" \
  "ros2 launch acme_bringup robot.launch.py" \
  "/opt/ros/lyrical/bin/ros2 launch acme_bringup robot_launch.py" \
  "cd /tmp && ros2 run acme_tools move_arm" \
  "ros2 topic pub /cmd_vel geometry_msgs/msg/Twist '{}'" \
  "echo done; ros2 service call /reset std_srvs/srv/Empty" \
  "ros2 action send_goal /arm/follow_joint_trajectory control_msgs/action/FollowJointTrajectory '{}'" \
  "ros2 bag play moves.mcap" \
  "ros2 lifecycle set /driver activate" \
  "ros2 topic echo /joint_states" \
  "ros2 service list --no-daemon" \
  "roslaunch -p 11312 acme_bringup robot.launch" \
  "ros2 launch acme_bringup robot.launch.py # see --show-args" \
  "ros2 topic \\" \
  "  pub /cmd_vel geometry_msgs/msg/Twist '{}'" \
  "\"ros2\" topic pub /cmd_vel geometry_msgs/msg/Twist '{}'" \
  "ros2 param set /driver speed 1.0" \
  "ros2 control switch_controllers --activate arm_controller" \
  "ros2 control list_controllers"
openrosde-test-write-file ci-ros2/allowed-simulation-launches.txt "# Simulations of the tests." "sim_world_gazebo.launch.xml" "rosbridge_websocket_launch.xml"
openrosde-test-run bash ./ci/check-no-motion.bash ci-ros2
openrosde-test-check "fails on every command of ROS 2 that could move a robot, and on a short option of 'roslaunch', and allows the options that start no node and the simulations of the allowlist" \
  "$(printf '%s\n' "status 1" "Checked 1 files for commands that could move a robot." \
    "  - ci-ros2/check-in-container.bash:8: 'ros2 launch' in: ros2 launch acme_bringup robot.launch.py" \
    "  - ci-ros2/check-in-container.bash:9: 'ros2 launch' in: /opt/ros/lyrical/bin/ros2 launch acme_bringup robot_launch.py" \
    "  - ci-ros2/check-in-container.bash:10: 'ros2 run' in: ros2 run acme_tools move_arm" \
    "  - ci-ros2/check-in-container.bash:11: 'ros2 topic pub' in: ros2 topic pub /cmd_vel geometry_msgs/msg/Twist '{}'" \
    "  - ci-ros2/check-in-container.bash:12: 'ros2 service call' in: ros2 service call /reset std_srvs/srv/Empty" \
    "  - ci-ros2/check-in-container.bash:13: 'ros2 action send_goal' in: ros2 action send_goal /arm/follow_joint_trajectory control_msgs/action/FollowJointTrajectory '{}'" \
    "  - ci-ros2/check-in-container.bash:14: 'ros2 bag play' in: ros2 bag play moves.mcap" \
    "  - ci-ros2/check-in-container.bash:15: 'ros2 lifecycle set' in: ros2 lifecycle set /driver activate" \
    "  - ci-ros2/check-in-container.bash:18: 'roslaunch' in: roslaunch -p 11312 acme_bringup robot.launch" \
    "  - ci-ros2/check-in-container.bash:19: 'ros2 launch' in: ros2 launch acme_bringup robot.launch.py # see --show-args" \
    "  - ci-ros2/check-in-container.bash:20: 'ros2 topic   pub' in: ros2 topic   pub /cmd_vel geometry_msgs/msg/Twist '{}'" \
    "  - ci-ros2/check-in-container.bash:22: 'ros2 topic pub' in: \"ros2\" topic pub /cmd_vel geometry_msgs/msg/Twist '{}'" \
    "  - ci-ros2/check-in-container.bash:23: 'ros2 param set' in: ros2 param set /driver speed 1.0" \
    "  - ci-ros2/check-in-container.bash:24: 'ros2 control switch_controllers' in: ros2 control switch_controllers --activate arm_controller")" \
  "$(echo "status ${OPENROSDE_TEST_EXIT_CODE}"; echo "${OPENROSDE_TEST_OUTPUT}" | grep -E "^(Checked|  - )")"

################################################################################

# Check the matrices of the CI: the image of a platform on ROS 2 builds on the base image of ROS 2, and the core alone is tested on both.
openrosde-test-run bash ./.github/scripts/print-ci-matrices.bash
openrosde-test-check "builds the image of a platform on the base image of its ROS, with the sources of that image" \
  "$(printf '%s\n' "status 0" \
    "{\"job\":\"build-foo-image-job\",\"platform\":\"foo\",\"root\":\"${OPENROSDE_TEST_FOO_DIR}\",\"base\":\"openrosde-base-ros1\",\"sources\":\"docker/openrosde-base-ros1,docker/openrosde-base\"}" \
    "{\"job\":\"build-foo-ros2-image-job\",\"platform\":\"foo-ros2\",\"root\":\"${OPENROSDE_TEST_FOO_DIR}\",\"base\":\"openrosde-base-ros2\",\"sources\":\"docker/openrosde-base-ros2,docker/openrosde-base\"}")" \
  "$(echo "status ${OPENROSDE_TEST_EXIT_CODE}"; echo "${OPENROSDE_TEST_OUTPUT}" | sed -n 's/^platforms=//p' | grep -o '{"job":"build-foo[^}]*}')"
openrosde-test-check "tests the core alone on ROS 2 twice, once through a 'rosbridge' that fragments" \
  "$(printf '%s\n' \
    '{"job":"test-core-ros2-workspaces-job","setup":"openrosde-ros2","model-args":"","platform":"","root":"","base":""}' \
    '{"job":"robot-model-fragments-job","setup":"openrosde-ros2","model-args":"--fragments","platform":"","root":"","base":""}')" \
  "$(echo "${OPENROSDE_TEST_OUTPUT}" | sed -n 's/^tests=//p' | grep -o '{"job":"[^"]*","setup":"openrosde-ros2"[^}]*}')"

################################################################################

# Check the test of the core alone on ROS 2 and of a setup on ROS 2, whose calls of Docker the stub logs.
export CI=true OPENROSDE_CI_IMAGE_REGISTRY="${OPENROSDE_TEST_REGISTRY}" OPENROSDE_CI_IMAGE_TAG=pipeline-7
unset JOB_CPUS
rm -f "${OPENROSDE_TEST_ROOT_DIR}/.env.custom"
OPENROSDE_CI_ROBOT_MODEL_ARGS=--fragments openrosde-test-run bash ./ci/test-ros-workspaces.bash openrosde-ros2
openrosde-test-check "tests the core alone on ROS 2 in the user overlay on the base image of ROS 2, gives the meshes of its distribution their GLBs before building, and passes the arguments of the robot model check" \
  "$(printf '%s\n' "status 0" "OPENROSDE_ROBOT_PLATFORM=" "OPENROSDE_ROBOT_SETUP=" "OPENROSDE_ROBOT_EXTENSIONS=" "OPENROSDE_ROS_VERSION=2" "OPENROSDE_ROS_DISTRO=lyrical" \
    "Testing the core alone on ROS 2, with no platform and no extension." \
    "overlay on ${OPENROSDE_TEST_REGISTRY}/openrosde-base-ros2:pipeline-7 with lyrical" \
    "openrosde-local/openrosde-ros2/user-devel:latest sleep infinity" \
    "glbs of lyrical" "reset" "check-robot-model.bash --fragments")" \
  "$(echo "status ${OPENROSDE_TEST_EXIT_CODE}"; grep '^OPENROSDE_RO' "${OPENROSDE_TEST_ROOT_DIR}/.env.custom"; echo "${OPENROSDE_TEST_OUTPUT}" | grep '^Testing'
    openrosde-test-print-calls | sed -n 's#^docker build .*OPENROSDE_PLATFORM_IMAGE=\([^ ]*\) .*OPENROSDE_ROS_DISTRO=\([^ ]*\) -f ./docker/user-devel/Dockerfile .*#overlay on \1 with \2#p'
    openrosde-test-print-calls | grep '^docker create ' | grep -o '[^ ]* sleep infinity$'
    openrosde-test-print-calls | sed -n -e "s#^docker exec openrosde-ci-openrosde-ros2 /opt/mesh2glb/.* /opt/ros/\([a-z]*\)/share .*#glbs of \1#p" -e 's#^docker exec openrosde-ci-openrosde-ros2 bash -c source .*reset-ros-workspaces.bash$#reset#p' -e 's#^docker exec openrosde-ci-openrosde-ros2 bash /root/OpenRoSDE/ci/\(check-robot-model.bash.*\)$#\1#p')"
rm -f "${OPENROSDE_TEST_ROOT_DIR}/.env.custom"
OPENROSDE_TEST_FAILING_CALL="reset-ros-workspaces" openrosde-test-run bash ./ci/test-ros-workspaces.bash foo-ros2
openrosde-test-check "tests a setup on ROS 2 in the image of its platform, and keeps the logs of 'colcon build' of every workspace when it fails" \
  "$(printf '%s\n' "status 1" "${OPENROSDE_TEST_REGISTRY}/foo-ros2-devel:pipeline-7 sleep infinity" \
    "docker cp openrosde-ci-foo-ros2:/root/OpenRoSDE/ros2/openrosde_colcon_ws/log ci-logs/ros2/openrosde_colcon_ws/" \
    "docker cp openrosde-ci-foo-ros2:/root/OpenRoSDE/${OPENROSDE_TEST_FOO_DIR}/ros2/foo_colcon_ws/log ci-logs/${OPENROSDE_TEST_FOO_DIR}/ros2/foo_colcon_ws/" \
    "docker cp openrosde-ci-foo-ros2:/root/OpenRoSDE/ros2/user_colcon_ws/log ci-logs/ros2/user_colcon_ws/")" \
  "$(echo "status ${OPENROSDE_TEST_EXIT_CODE}"; openrosde-test-print-calls | grep '^docker create ' | grep -o '[^ ]* sleep infinity$'; openrosde-test-print-calls | grep '^docker cp openrosde-ci')"
rm -rf "${OPENROSDE_TEST_ROOT_DIR}/ci-logs"

################################################################################

# Remove the scratch copy and report the result.
openrosde-test-remove-copy
openrosde-test-finish-suite
