#!/bin/bash

# This suite checks the names that OpenRoSDE used before 'ros1' and 'ros2' named what belongs to one version of ROS, which 'scripts/translate-old-names.bash' accepts until the next major release: the platforms, the setups, the settings, the shell commands, and the folder of the Catkin workspaces.
# It uses the platforms 'foo-ros1' and 'foo-ros2' of one extension, the platform 'bar-ros2' that has no version on ROS 1, and a setup written before the new names.
#
# Usage: bash ./tests/run.bash test-old-names

################################################################################

# Load the helpers and create the scratch copy.
source "${OPENROSDE_TEST_SOURCE_DIR}/tests/load-test-helpers.bash"
openrosde-test-create-copy
mkdir -p "${OPENROSDE_TEST_ROOT_DIR}/.git"
OPENROSDE_TEST_FOO_DIR="extensions/openrosde-platform-foo"
OPENROSDE_TEST_LAB_DIR="extensions/my-lab"

# Create the platform 'foo' on both versions of ROS, and the platform 'bar' on ROS 2 alone.
openrosde-test-create-extension openrosde-platform-foo
for OPENROSDE_TEST_PLATFORM_NAME in foo-ros1 foo-ros2 bar-ros2; do
  openrosde-test-write-platform-template "${OPENROSDE_TEST_FOO_DIR}" "${OPENROSDE_TEST_PLATFORM_NAME}"
  if [[ "${OPENROSDE_TEST_PLATFORM_NAME}" == *-ros2 ]]; then
    printf '%s\n' "OPENROSDE_ROS_VERSION=2" "OPENROSDE_ROS_DISTRO=lyrical" >> "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/env/${OPENROSDE_TEST_PLATFORM_NAME}.env"
  fi
done
mkdir -p "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/ros1/foo_catkin_ws/src" "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/ros2/foo_colcon_ws/src"

# Create a setup written before the new names, which runs the platform 'foo' and keeps its workspace in 'ros/'.
openrosde-test-create-extension my-lab
openrosde-test-write-setup-template "${OPENROSDE_TEST_LAB_DIR}" my-lab-foo-bench foo ""
mkdir -p "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_LAB_DIR}/ros/my_lab_catkin_ws/src"

################################################################################

# Check the switch to a platform and to a setup by the old name, which selects ROS 1, with a warning.
for OPENROSDE_TEST_SWITCH_SCRIPT in SWITCH-ROBOT-PLATFORM.bash SWITCH-ROBOT-SETUP.bash; do
  openrosde-test-run bash "./${OPENROSDE_TEST_SWITCH_SCRIPT}" foo
  openrosde-test-check "switches from the old name to the platform on ROS 1 with '${OPENROSDE_TEST_SWITCH_SCRIPT}'" \
    "0 same" \
    "${OPENROSDE_TEST_EXIT_CODE} $(cmp -s "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/env/foo-ros1.env" "${OPENROSDE_TEST_ROOT_DIR}/.env.custom" && echo same)"
  openrosde-test-check "warns once about the old name with '${OPENROSDE_TEST_SWITCH_SCRIPT}'" \
    "1" \
    "$(echo "${OPENROSDE_TEST_OUTPUT}" | grep -cxF "Warning: 'foo' is now named 'foo-ros1', so use that name before the next major release of OpenRoSDE.")"
done
openrosde-test-run bash ./SWITCH-ROBOT-PLATFORM.bash foo-ros2
openrosde-test-check "switches to a name of today without a warning" \
  "0 same 0" \
  "${OPENROSDE_TEST_EXIT_CODE} $(cmp -s "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/env/foo-ros2.env" "${OPENROSDE_TEST_ROOT_DIR}/.env.custom" && echo same) $(echo "${OPENROSDE_TEST_OUTPUT}" | grep -c "is now named")"

# Check that a name without a version never selects ROS 2, even when the robot has no platform on ROS 1.
openrosde-test-run bash ./SWITCH-ROBOT-PLATFORM.bash bar
openrosde-test-check "refuses the name of a robot that runs on ROS 2 alone, and keeps the selected platform" \
  "$(printf '%s\n' "status 1 same" "Error: Platform 'bar' not found.")" \
  "$(echo "status ${OPENROSDE_TEST_EXIT_CODE} $(cmp -s "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/env/foo-ros2.env" "${OPENROSDE_TEST_ROOT_DIR}/.env.custom" && echo same)"; echo "${OPENROSDE_TEST_OUTPUT}" | grep '^Error')"

################################################################################

# Check a setup written before the new names, which still runs on ROS 1 with its workspace in 'ros/'.
openrosde-test-run bash ./SWITCH-ROBOT-SETUP.bash my-lab-foo-bench
openrosde-test-check "switches to a setup that calls its platform by the old name" \
  "0" \
  "${OPENROSDE_TEST_EXIT_CODE}"
openrosde-test-check "resolves the platform, the setup, and the workspaces of that setup, with 'ros/' after 'ros1/'" \
  "$(printf '%s\n' "platform: foo-ros1" "setup: my-lab-foo-bench" "workspaces: ./ros1/openrosde_catkin_ws ./${OPENROSDE_TEST_FOO_DIR}/ros1/foo_catkin_ws ./${OPENROSDE_TEST_LAB_DIR}/ros/my_lab_catkin_ws ./ros1/user_catkin_ws")" \
  "$(openrosde-test-print-paths | grep -E '^(platform|setup|workspaces):')"

# Check that a setup whose template still uses an old setting name takes the new address of that template, when it is selected again.
OPENROSDE_TEST_LAB_TEMPLATE="${OPENROSDE_TEST_LAB_DIR}/env/my-lab-foo-bench.env"
cp "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_LAB_TEMPLATE}" "${OPENROSDE_TEST_WORK_DIR}/lab-template.env"
for OPENROSDE_TEST_ROBOT_HOSTNAME in old-robot.local new-robot.local; do
  { grep -v '^OPENROSDE_ROS_REMOTE_HOSTNAME=' "${OPENROSDE_TEST_WORK_DIR}/lab-template.env"; echo "OPENROSDE_ROS_MASTER_HOSTNAME=${OPENROSDE_TEST_ROBOT_HOSTNAME}"; } > "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_LAB_TEMPLATE}"
  openrosde-test-run bash ./SWITCH-ROBOT-SETUP.bash my-lab-foo-bench
done
openrosde-test-check "takes the new address of a template that still uses the old name, and keeps none of before" \
  "0 new-robot.local" \
  "${OPENROSDE_TEST_EXIT_CODE} $(sed -n 's/^OPENROSDE_ROS_\(MASTER\|REMOTE\)_HOSTNAME=//p' "${OPENROSDE_TEST_ROOT_DIR}/.env.custom" | paste -s -d ' ' -)"
mv "${OPENROSDE_TEST_WORK_DIR}/lab-template.env" "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_LAB_TEMPLATE}"
rm -f "${OPENROSDE_TEST_ROOT_DIR}/.env.custom.my-lab-foo-bench"
openrosde-test-run bash ./SWITCH-ROBOT-SETUP.bash my-lab-foo-bench

# Check a platform written before the new layout, whose own workspace in 'ros/' is still built before its other one.
mkdir -p "${OPENROSDE_TEST_ROOT_DIR}/extensions/openrosde-platform-qux/ros/a_tools_catkin_ws/src" "${OPENROSDE_TEST_ROOT_DIR}/extensions/openrosde-platform-qux/ros/qux_catkin_ws/src"
openrosde-test-create-extension openrosde-platform-qux
openrosde-test-write-platform-template extensions/openrosde-platform-qux qux
openrosde-test-select-template extensions/openrosde-platform-qux/env/qux.env
openrosde-test-check "builds the workspace of a platform in 'ros/' first, and each workspace once" \
  "./ros1/openrosde_catkin_ws ./extensions/openrosde-platform-qux/ros/qux_catkin_ws ./extensions/openrosde-platform-qux/ros/a_tools_catkin_ws ./ros1/user_catkin_ws" \
  "$(openrosde-test-print-path workspaces)"
rm -rf "${OPENROSDE_TEST_ROOT_DIR}/extensions/openrosde-platform-qux"

# Check the workspaces that an update leaves in 'ros/', with a build of before and the packages of a person, which are named and never sourced over those of 'ros1/'.
openrosde-test-select-template "${OPENROSDE_TEST_LAB_DIR}/env/my-lab-foo-bench.env"
mkdir -p "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/ros/foo_catkin_ws/src/driver" "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/ros/tools_catkin_ws/build" "${OPENROSDE_TEST_ROOT_DIR}/ros/user_catkin_ws/src/my_package"
openrosde-test-check "leaves out the workspaces that an update left in 'ros/'" \
  "./ros1/openrosde_catkin_ws ./${OPENROSDE_TEST_FOO_DIR}/ros1/foo_catkin_ws ./${OPENROSDE_TEST_LAB_DIR}/ros/my_lab_catkin_ws ./ros1/user_catkin_ws" \
  "$(openrosde-test-print-path workspaces 2> /dev/null)"
openrosde-test-run bash -c 'source ./scripts/load-openrosde-env.bash test 2>&1 > /dev/null | grep "is left from before"'
openrosde-test-check "names each of them, with where the packages of a person go" \
  "$(printf "Warning: '%s' is left from before the workspaces moved to 'ros1/' and is not used any more, so move what you added there to 'ros1/%s', then delete it.\n" \
    ros/user_catkin_ws user_catkin_ws "${OPENROSDE_TEST_FOO_DIR}/ros/foo_catkin_ws" foo_catkin_ws "${OPENROSDE_TEST_FOO_DIR}/ros/tools_catkin_ws" tools_catkin_ws)" \
  "${OPENROSDE_TEST_OUTPUT}"
rm -rf "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/ros" "${OPENROSDE_TEST_ROOT_DIR}/ros"

# Check an extension at an older version, whose workspace is in 'ros/' while a build of a newer version stays in 'ros1/' without packages.
mv "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/ros1" "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/ros"
mkdir -p "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/ros1/foo_catkin_ws/devel"
openrosde-test-check "takes the workspace with packages in 'ros/' over a build that stays in 'ros1/'" \
  "./ros1/openrosde_catkin_ws ./${OPENROSDE_TEST_FOO_DIR}/ros/foo_catkin_ws ./${OPENROSDE_TEST_LAB_DIR}/ros/my_lab_catkin_ws ./ros1/user_catkin_ws" \
  "$(openrosde-test-print-path workspaces 2> /dev/null)"
rm -r "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/ros1"
mv "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/ros" "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_FOO_DIR}/ros1"

# Check a device whose overlay and panes still hold the old name of a platform, which are taken for that platform on ROS 1 alone.
openrosde-test-create-extension openrosde-device-baz
openrosde-test-write-file extensions/openrosde-device-baz/docker/docker-compose-foo.yaml "services: {}"
openrosde-test-write-file extensions/openrosde-device-baz/tmux/foo.panes "*  extra  shell"
OPENROSDE_TEST_DEVICE_REPORT=""
for OPENROSDE_TEST_PLATFORM_NAME in foo-ros1 foo-ros2 bar-ros2; do
  openrosde-test-select-template "${OPENROSDE_TEST_FOO_DIR}/env/${OPENROSDE_TEST_PLATFORM_NAME}.env"
  echo "OPENROSDE_ROBOT_EXTENSIONS=openrosde-device-baz" >> "${OPENROSDE_TEST_ROOT_DIR}/.env.custom"
  OPENROSDE_TEST_DEVICE_REPORT="${OPENROSDE_TEST_DEVICE_REPORT}${OPENROSDE_TEST_PLATFORM_NAME}: $(openrosde-test-print-paths | grep -E '^(overlays|panes):' | grep -o 'openrosde-device-baz/[^ ]*' | tr '\n' ' ')"$'\n'
done
openrosde-test-check "takes the files of a device named after the old name of a platform for that platform on ROS 1 alone" \
  "$(printf '%s\n' "foo-ros1: openrosde-device-baz/docker/docker-compose-foo.yaml openrosde-device-baz/tmux/foo.panes " "foo-ros2: " "bar-ros2: ")" \
  "${OPENROSDE_TEST_DEVICE_REPORT%$'\n'}"
rm -rf "${OPENROSDE_TEST_ROOT_DIR}/extensions/openrosde-device-baz"

################################################################################

# Check the settings of a '.env.custom' written before the new names, which keep their values under the names of today.
openrosde-test-write-file .env.custom \
  "OPENROSDE_ROBOT_PLATFORM=foo" \
  "OPENROSDE_ROBOT_SETUP=foo" \
  "OPENROSDE_ROS_MASTER_HOSTNAME=foo-robot.local" \
  "OPENROSDE_ROS_CLIENT_IP=192.0.2.10" \
  "OPENROSDE_ROS_DOMAIN_ID=30"
openrosde-test-run bash -c 'source ./scripts/load-openrosde-env.bash test 2> warnings.txt > /dev/null; echo "${OPENROSDE_ROBOT_PLATFORM} ${OPENROSDE_ROS_REMOTE_HOSTNAME} ${OPENROSDE_ROS1_CLIENT_IP} ${OPENROSDE_ROS2_DOMAIN_ID}"; grep -c "is now named" warnings.txt'
openrosde-test-check "reads the old settings under their names of today, with one warning for each and one for the platform" \
  "$(printf '%s\n' "foo-ros1 foo-robot.local 192.0.2.10 30" "4")" \
  "${OPENROSDE_TEST_OUTPUT}"
sed -i -e 's/^OPENROSDE_/SDE_/' -e 's/^SDE_ROS_CLIENT_IP/export &/' "${OPENROSDE_TEST_ROOT_DIR}/.env.custom"
openrosde-test-run bash -c 'source ./scripts/load-openrosde-env.bash test > /dev/null 2>&1; echo "${OPENROSDE_ROBOT_PLATFORM} ${OPENROSDE_ROS_REMOTE_HOSTNAME} ${OPENROSDE_ROS1_CLIENT_IP} ${OPENROSDE_ROS2_DOMAIN_ID}"'
openrosde-test-check "reads them too when their names still start with 'SDE_', with 'export' or without" \
  "foo-ros1 foo-robot.local 192.0.2.10 30" \
  "${OPENROSDE_TEST_OUTPUT}"
echo "OPENROSDE_ROS_REMOTE_HOSTNAME=localhost" >> "${OPENROSDE_TEST_ROOT_DIR}/.env.custom"
openrosde-test-run bash -c 'source ./scripts/load-openrosde-env.bash test > /dev/null 2>&1; echo "${OPENROSDE_ROS_REMOTE_HOSTNAME}"'
openrosde-test-check "prefers the setting of today when a file sets both" \
  "localhost" \
  "${OPENROSDE_TEST_OUTPUT}"

# Check old settings that a plain line does not show, in a condition or in another file that '.env.custom' reads, and one in a condition that does not hold.
for OPENROSDE_TEST_OLD_PREFIX in OPENROSDE SDE; do
  openrosde-test-write-file .env.custom "OPENROSDE_ROBOT_PLATFORM=foo-ros1" "OPENROSDE_ROBOT_SETUP=foo-ros1" "if true; then" "  ${OPENROSDE_TEST_OLD_PREFIX}_ROS_MASTER_HOSTNAME=foo-robot.local" "fi" "if false; then" "  ${OPENROSDE_TEST_OLD_PREFIX}_ROS_DOMAIN_ID=30" "fi" "source ./robot-address.env"
  openrosde-test-write-file robot-address.env "OPENROSDE_ROS_CLIENT_IP=192.0.2.10"
  openrosde-test-run bash -c 'source ./scripts/load-openrosde-env.bash test > /dev/null 2>&1; echo "${OPENROSDE_ROS_REMOTE_HOSTNAME} ${OPENROSDE_ROS1_CLIENT_IP} ${OPENROSDE_ROS2_DOMAIN_ID}"'
  openrosde-test-check "reads the old settings '${OPENROSDE_TEST_OLD_PREFIX}_*' in a condition and in another file, and none that is not reached" "foo-robot.local 192.0.2.10 0" "${OPENROSDE_TEST_OUTPUT}"
done
rm "${OPENROSDE_TEST_ROOT_DIR}/robot-address.env"
openrosde-test-write-file .env.custom "OPENROSDE_ROBOT_PLATFORM=foo-ros1" "OPENROSDE_ROBOT_SETUP=foo-ros1" "OPENROSDE_ROS_MASTER_HOSTNAME=foo-robot.local" "if false; then" "  OPENROSDE_ROS_REMOTE_HOSTNAME=lab-robot.local" "fi"
openrosde-test-run bash -c 'source ./scripts/load-openrosde-env.bash test > /dev/null 2>&1; echo "${OPENROSDE_ROS_REMOTE_HOSTNAME}"'
openrosde-test-check "keeps an old setting beside the one of today in a condition that does not hold" "foo-robot.local" "${OPENROSDE_TEST_OUTPUT}"

# Follow the advice about the names of before 'OPENROSDE_*', which then repairs a setting in a condition too.
openrosde-test-write-file .env.custom "OPENROSDE_ROBOT_PLATFORM=foo-ros1" "OPENROSDE_ROBOT_SETUP=foo-ros1" "if true; then" "  export SDE_ROS_REMOTE_HOSTNAME=foo-robot.local" "fi"
openrosde-test-run bash -c 'eval "$(source ./scripts/load-openrosde-env.bash test 2>&1 > /dev/null | sed -n "s/^Rename them for good with: //p")"; source ./scripts/load-openrosde-env.bash test 2>&1 > /dev/null; grep ROS_REMOTE .env.custom'
openrosde-test-check "ends the warning about the names 'SDE_*' once its advice is followed" "  export OPENROSDE_ROS_REMOTE_HOSTNAME=foo-robot.local" "${OPENROSDE_TEST_OUTPUT}"

# Check a script of an extension that still reads the old settings, which hold the values of today, with '.env.custom' or without.
openrosde-test-write-file .env.custom "OPENROSDE_ROBOT_PLATFORM=foo-ros1" "OPENROSDE_ROBOT_SETUP=foo-ros1" "OPENROSDE_ROS_REMOTE_HOSTNAME=foo-robot.local" "OPENROSDE_ROS2_DOMAIN_ID=30"
openrosde-test-run bash -c 'source ./scripts/load-openrosde-env.bash test 2> warnings.txt > /dev/null; echo "${OPENROSDE_ROS_MASTER_HOSTNAME} ${OPENROSDE_ROS_DOMAIN_ID}"; cat warnings.txt; rm warnings.txt .env.custom; source ./.env; source ./scripts/load-env-custom.bash .; echo "${OPENROSDE_ROS_MASTER_HOSTNAME} ${OPENROSDE_ROS_DOMAIN_ID}"'
openrosde-test-check "gives the old settings the values of today, without a warning" \
  "$(printf '%s\n' "foo-robot.local 30" "localhost 0")" \
  "${OPENROSDE_TEST_OUTPUT}"

################################################################################

# Check the shell commands of the container by their old names, which call the commands of today with a warning.
openrosde-test-select-template "${OPENROSDE_TEST_FOO_DIR}/env/foo-ros1.env"
for OPENROSDE_TEST_COMMAND_VERB in source build reset; do
  openrosde-test-run bash -c 'export OPENROSDE_CONTAINER_ROOT_DIR="${PWD}" OPENROSDE_DOCKER_IMAGE_VERSION=def5678; source ./docker/openrosde-base/scripts/initialize-bash-shell.bash > /dev/null 2>&1; eval "openrosde-$1-ros-workspaces () { echo \"ran $1\"; }"; "openrosde-$1-catkin-workspaces"' test "${OPENROSDE_TEST_COMMAND_VERB}"
  openrosde-test-check "runs 'openrosde-${OPENROSDE_TEST_COMMAND_VERB}-ros-workspaces' by its old name" \
    "$(printf '%s\n' "Warning: 'openrosde-${OPENROSDE_TEST_COMMAND_VERB}-catkin-workspaces' is now named 'openrosde-${OPENROSDE_TEST_COMMAND_VERB}-ros-workspaces', so use that name before the next major release of OpenRoSDE." "ran ${OPENROSDE_TEST_COMMAND_VERB}")" \
    "${OPENROSDE_TEST_OUTPUT}"
done

################################################################################

# Remove the scratch copy and print the result.
openrosde-test-remove-copy
openrosde-test-finish-suite
