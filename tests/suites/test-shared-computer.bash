#!/bin/bash

# This suite checks that the entry scripts report every failure, lose no setting of the user, and stay within their own Docker project on a computer that several people or projects share.
# It covers a build that fails at each step, a container that does not start, the settings of '.env.custom' that a switch keeps or saves, the match of the containers of a project, the partition of Gazebo, the layout of a running session, the panes that enter a running container without starting it, and the processes that 'kill-ros-nodes.bash' stops.
# It runs the real 'tmux', while 'docker' is stubbed.
#
# Usage: bash ./tests/run.bash test-shared-computer

################################################################################

# Load the helpers and create the scratch copy, with a platform 'rover' of the core, a platform 'crawler' on ROS 2, and a setup of a lab.
source "${OPENROSDE_TEST_SOURCE_DIR}/tests/load-test-helpers.bash"
openrosde-test-create-copy
openrosde-test-write-core-platform rover
openrosde-test-write-core-platform crawler
printf '%s\n' "OPENROSDE_ROS_VERSION=2" "OPENROSDE_ROS_DISTRO=lyrical" "OPENROSDE_CRAWLER_ADDRESS=192.0.2.1" >> "${OPENROSDE_TEST_ROOT_DIR}/env/crawler.env"
openrosde-test-create-extension my-lab
openrosde-test-write-setup-template extensions/my-lab my-lab-rover-bench rover ""
openrosde-test-write-file scripts/generate-mesh-glbs.bash 'docker run converter "$@"'
OPENROSDE_TEST_ENV_CUSTOM="${OPENROSDE_TEST_ROOT_DIR}/.env.custom"

# Print the files that a switch saved, one per line.
function openrosde-test-print-saved-files () {
  (cd "${OPENROSDE_TEST_ROOT_DIR}" && ls -d .env.custom.* 2>/dev/null)
}

################################################################################

# Check that a build stops at the step that fails, with its exit code and its name.
openrosde-test-select-template env/rover.env
OPENROSDE_TEST_BUILD_REPORT=""
for OPENROSDE_TEST_FAILING_STEP in "build openrosde-base" "build openrosde-platform" "yaml build openrosde" "docker run converter"; do
  if [ "${OPENROSDE_TEST_FAILING_STEP}" = "yaml build openrosde" ]; then
    # The user overlay is the service 'openrosde' itself, whose name starts the names of the other two, so its stub fails on the whole call.
    sed -i 's/^if \[ -n "\${OPENROSDE_TEST_FAILING_CALL}" \]/[[ "${OPENROSDE_TEST_STUB_CALL}" == *" build openrosde" ]] \&\& exit 7\n&/' "${OPENROSDE_TEST_STUB_DIR}/docker"
    OPENROSDE_TEST_FAILING_CALL="" openrosde-test-run bash ./BUILD-DOCKER-IMAGE.bash local
    openrosde-test-add-stub docker
  else
    OPENROSDE_TEST_FAILING_CALL="${OPENROSDE_TEST_FAILING_STEP}" openrosde-test-run bash ./BUILD-DOCKER-IMAGE.bash local
  fi
  OPENROSDE_TEST_BUILD_REPORT="${OPENROSDE_TEST_BUILD_REPORT}${OPENROSDE_TEST_EXIT_CODE} $(echo "${OPENROSDE_TEST_OUTPUT}" | grep '^Error') $(openrosde-test-print-calls | grep -cE '^docker (compose .* build|run) ') steps"$'\n'
done
openrosde-test-check "stops at the first step of the build that fails, with its name and its exit code" \
  "$(printf '%s\n' \
    "1 Error: The build of the base image failed with the exit code 1. 1 steps" \
    "1 Error: The build of the platform image failed with the exit code 1. 2 steps" \
    "7 Error: The build of the user overlay failed with the exit code 7. 3 steps" \
    "1 Error: The build of the GLB files of the robot meshes failed with the exit code 1. 4 steps")" \
  "${OPENROSDE_TEST_BUILD_REPORT%$'\n'}"
openrosde-test-run bash ./BUILD-DOCKER-IMAGE.bash local
openrosde-test-check "succeeds when every step does" "0" "${OPENROSDE_TEST_EXIT_CODE}"
openrosde-test-check "looks for the container of the project by its whole name" \
  'docker ps -aq --filter name=^openrosde-rover-local-1$' \
  "$(openrosde-test-print-calls | grep '^docker ps')"

################################################################################

# Check a container that does not start.
OPENROSDE_TEST_FAILING_CALL="up -d openrosde" openrosde-test-run bash ./RUN-DOCKER-CONTAINER.bash test
openrosde-test-check "fails when the container does not start, and enters none" \
  "1 Error: The container 'openrosde-rover-test-1' did not start, and Docker Compose ended with the exit code 1. 0 entered" \
  "${OPENROSDE_TEST_EXIT_CODE} $(echo "${OPENROSDE_TEST_OUTPUT}" | grep '^Error') $(openrosde-test-print-calls | grep -c '^docker exec') entered"
openrosde-test-run bash ./RUN-DOCKER-CONTAINER.bash test
openrosde-test-check "looks for the other containers of the project by the labels of Docker Compose" \
  'docker ps -a --filter label=com.docker.compose.project=test --filter label=com.docker.compose.service=openrosde --format {{.Names}}' \
  "$(openrosde-test-print-calls | grep '^docker ps')"

# Check the partition of Gazebo, one per machine and project unless a setting names it.
function openrosde-test-print-partition () {
  (cd "${OPENROSDE_TEST_ROOT_DIR}" && source ./scripts/load-openrosde-env.bash "$1" > /dev/null 2>&1 && echo "${OPENROSDE_GZ_PARTITION}")
}
OPENROSDE_TEST_PARTITIONS="$(openrosde-test-print-partition one; openrosde-test-print-partition two; echo "OPENROSDE_GZ_PARTITION=shared" >> "${OPENROSDE_TEST_ENV_CUSTOM}"; openrosde-test-print-partition one)"
openrosde-test-check "gives each project of each machine its own partition of Gazebo, unless a setting names one" \
  "$(printf '%s\n' "$(uname -n)-one" "$(uname -n)-two" "shared")" \
  "${OPENROSDE_TEST_PARTITIONS}"

################################################################################

# Check the settings of the user through a series of switches.
rm -f "${OPENROSDE_TEST_ENV_CUSTOM}"
openrosde-test-run bash ./SWITCH-ROBOT-PLATFORM.bash crawler
openrosde-test-run bash ./SWITCH-ROBOT-PLATFORM.bash rover
openrosde-test-check "copies the template alone, and saves nothing, when a person changed nothing" \
  "0 same " \
  "${OPENROSDE_TEST_EXIT_CODE} $(cmp -s "${OPENROSDE_TEST_ROOT_DIR}/env/rover.env" "${OPENROSDE_TEST_ENV_CUSTOM}" && echo same) $(openrosde-test-print-saved-files)"
openrosde-test-run bash ./SWITCH-ROBOT-PLATFORM.bash crawler
sed -i 's/^OPENROSDE_CRAWLER_ADDRESS=.*/OPENROSDE_CRAWLER_ADDRESS=192.0.2.77/' "${OPENROSDE_TEST_ENV_CUSTOM}"
printf '%s\n' "OPENROSDE_BUILD_JOBS=4" "export MY_LAB_NOTE='two words'" "OPENROSDE_USER_TEXT=\"first line" "second line\"" >> "${OPENROSDE_TEST_ENV_CUSTOM}"
cp "${OPENROSDE_TEST_ENV_CUSTOM}" "${OPENROSDE_TEST_WORK_DIR}/changed.env"
openrosde-test-run bash ./SWITCH-ROBOT-PLATFORM.bash rover
openrosde-test-check "keeps the settings that belong to no setup, and saves the file that holds the others" \
  "$(printf '%s\n' "0 saved" \
    "Your previous settings are saved in '.env.custom.crawler', since the new setup does not take 'OPENROSDE_CRAWLER_ADDRESS', 'OPENROSDE_USER_TEXT'." \
    "Your settings stay in '.env.custom': 'OPENROSDE_BUILD_JOBS', 'MY_LAB_NOTE'." \
    "# Settings of the user, which 'SWITCH-ROBOT-SETUP.bash' keeps from one setup to the next." \
    "OPENROSDE_BUILD_JOBS=4" "export MY_LAB_NOTE='two words'")" \
  "$(echo "${OPENROSDE_TEST_EXIT_CODE} $(cmp -s "${OPENROSDE_TEST_WORK_DIR}/changed.env" "${OPENROSDE_TEST_ENV_CUSTOM}.crawler" && echo saved)"; echo "${OPENROSDE_TEST_OUTPUT}" | grep '^Your '; tail -n 3 "${OPENROSDE_TEST_ENV_CUSTOM}")"
openrosde-test-run bash ./SWITCH-ROBOT-SETUP.bash my-lab-rover-bench
openrosde-test-check "keeps them once through the next switch, and saves nothing again" \
  "$(printf '%s\n' ".env.custom.crawler" "1 title, 1 jobs, setup my-lab-rover-bench")" \
  "$(openrosde-test-print-saved-files; echo "$(grep -c '^# Settings of the user' "${OPENROSDE_TEST_ENV_CUSTOM}") title, $(grep -c '^OPENROSDE_BUILD_JOBS=4$' "${OPENROSDE_TEST_ENV_CUSTOM}") jobs, setup $(sed -n 's/^OPENROSDE_ROBOT_SETUP=//p' "${OPENROSDE_TEST_ENV_CUSTOM}")")"
openrosde-test-run bash ./SWITCH-ROBOT-PLATFORM.bash crawler
sed -i 's/^OPENROSDE_CRAWLER_ADDRESS=.*/OPENROSDE_CRAWLER_ADDRESS=192.0.2.88/' "${OPENROSDE_TEST_ENV_CUSTOM}"
openrosde-test-run bash ./SWITCH-ROBOT-PLATFORM.bash rover
openrosde-test-check "never overwrites a file that it saved before" \
  "$(printf '%s\n' ".env.custom.crawler 192.0.2.77" ".env.custom.crawler.2 192.0.2.88")" \
  "$(for OPENROSDE_TEST_SAVED_FILE in $(openrosde-test-print-saved-files); do echo "${OPENROSDE_TEST_SAVED_FILE} $(sed -n 's/^OPENROSDE_CRAWLER_ADDRESS=//p' "${OPENROSDE_TEST_ROOT_DIR}/${OPENROSDE_TEST_SAVED_FILE}")"; done)"

# Check a setting of the previous setup that a person wrote below the settings of the user.
openrosde-test-run bash ./SWITCH-ROBOT-PLATFORM.bash crawler
rm -f "${OPENROSDE_TEST_ENV_CUSTOM}".*
echo "OPENROSDE_CRAWLER_ADDRESS=192.0.2.55" >> "${OPENROSDE_TEST_ENV_CUSTOM}"
openrosde-test-run bash ./SWITCH-ROBOT-PLATFORM.bash rover
openrosde-test-check "saves the file when a setting below those of the user goes" \
  "$(printf '%s\n' ".env.custom.crawler 192.0.2.55" "Your previous settings are saved in '.env.custom.crawler', since the new setup does not take 'OPENROSDE_CRAWLER_ADDRESS'.")" \
  "$(echo "$(openrosde-test-print-saved-files) $(sed -n 's/^OPENROSDE_CRAWLER_ADDRESS=//p' "${OPENROSDE_TEST_ENV_CUSTOM}.crawler" | tail -n 1)"; echo "${OPENROSDE_TEST_OUTPUT}" | grep '^Your previous')"

# Check the address of a device, which no template sets and which stays beside its robot.
rm -f "${OPENROSDE_TEST_ENV_CUSTOM}".*
echo "OPENROSDE_GRIPPER_BOX_IP=192.0.2.44" >> "${OPENROSDE_TEST_ENV_CUSTOM}"
openrosde-test-run bash ./SWITCH-ROBOT-PLATFORM.bash rover
openrosde-test-check "keeps the address of a device when the setup is switched to itself" \
  "192.0.2.44, saved ''" \
  "$(sed -n 's/^OPENROSDE_GRIPPER_BOX_IP=//p' "${OPENROSDE_TEST_ENV_CUSTOM}"), saved '$(openrosde-test-print-saved-files)'"
openrosde-test-run bash ./SWITCH-ROBOT-PLATFORM.bash crawler
openrosde-test-check "never moves the address of a device to another robot, and saves the file that holds it" \
  "$(printf '%s\n' "'' in the new file, 192.0.2.44 in .env.custom.rover" "Your previous settings are saved in '.env.custom.rover', since the new setup does not take 'OPENROSDE_GRIPPER_BOX_IP'.")" \
  "$(echo "'$(sed -n 's/^OPENROSDE_GRIPPER_BOX_IP=//p' "${OPENROSDE_TEST_ENV_CUSTOM}")' in the new file, $(sed -n 's/^OPENROSDE_GRIPPER_BOX_IP=//p' "${OPENROSDE_TEST_ENV_CUSTOM}.rover") in $(openrosde-test-print-saved-files)"; echo "${OPENROSDE_TEST_OUTPUT}" | grep '^Your previous')"

# Check a file that holds settings of the user alone, and relies on the setup of '.env'.
cp "${OPENROSDE_TEST_ROOT_DIR}/.env" "${OPENROSDE_TEST_WORK_DIR}/env.before"
sed -i -E 's/^(OPENROSDE_ROBOT_(PLATFORM|SETUP))=.*/\1=crawler/' "${OPENROSDE_TEST_ROOT_DIR}/.env"
openrosde-test-write-file .env.custom "OPENROSDE_BUILD_JOBS=3"
rm -f "${OPENROSDE_TEST_ENV_CUSTOM}".*
openrosde-test-run bash ./SWITCH-ROBOT-PLATFORM.bash rover
openrosde-test-check "keeps the settings of the user from a file that names no setup" \
  "OPENROSDE_BUILD_JOBS=3" \
  "$(tail -n 1 "${OPENROSDE_TEST_ENV_CUSTOM}")"
cp "${OPENROSDE_TEST_WORK_DIR}/env.before" "${OPENROSDE_TEST_ROOT_DIR}/.env"

# Check a file from before 'ros1' and 'ros2', whose renamed setting must not move the address of a robot to another robot.
openrosde-test-write-file .env.custom "OPENROSDE_ROBOT_PLATFORM=crawler" "OPENROSDE_ROS_MASTER_HOSTNAME=crawler.local" "SDE_QUIET=true"
rm -f "${OPENROSDE_TEST_ENV_CUSTOM}".*
openrosde-test-run bash ./SWITCH-ROBOT-PLATFORM.bash rover
openrosde-test-check "translates the old name of a setting before it decides whether the setting stays" \
  "$(printf '%s\n' ".env.custom.crawler" "OPENROSDE_ROS_REMOTE_HOSTNAME=localhost" "OPENROSDE_QUIET=true")" \
  "$(openrosde-test-print-saved-files; grep -E 'HOSTNAME=.+|QUIET' "${OPENROSDE_TEST_ENV_CUSTOM}")"

# Check a file whose setup is no longer cloned.
openrosde-test-write-file .env.custom "OPENROSDE_ROBOT_PLATFORM=gone" "OPENROSDE_ROBOT_SETUP=gone" "OPENROSDE_GONE_ADDRESS=192.0.2.99"
openrosde-test-run bash ./SWITCH-ROBOT-PLATFORM.bash rover
openrosde-test-check "saves the whole file and keeps no setting when the template of the previous setup is gone" \
  "same 192.0.2.99" \
  "$(cmp -s "${OPENROSDE_TEST_ROOT_DIR}/env/rover.env" "${OPENROSDE_TEST_ENV_CUSTOM}" && echo same) $(sed -n 's/^OPENROSDE_GONE_ADDRESS=//p' "${OPENROSDE_TEST_ENV_CUSTOM}.gone")"

################################################################################

# Check the sessions, with a 'tmux' server of the suite alone, whose panes stay open once their command has exited.
export TMUX_TMPDIR="${OPENROSDE_TEST_WORK_DIR}/tmux"
export TERM=xterm
unset TMUX NO_COLOR
mkdir -p "${TMUX_TMPDIR}"
echo "set -g remain-on-exit on" >> "${HOME}/.tmux.conf"
openrosde-test-select-template env/rover.env
OPENROSDE_TEST_FAILING_CALL="up -d openrosde" openrosde-test-run bash ./RUN-TMUX-SESSION.bash test default-gazebo
openrosde-test-check "opens no session when the container does not start, and shows why" \
  "$(printf '%s\n' "1 no session" \
    "Error: The container 'openrosde-rover-test-1' did not start, and Docker Compose ended with the exit code 1." \
    "Error: The 'tmux' session does not open, since its container did not start.")" \
  "$(echo "${OPENROSDE_TEST_EXIT_CODE} $(tmux has-session -t "=openrosde-rover-test" 2>/dev/null || echo "no session")"; echo "${OPENROSDE_TEST_OUTPUT}" | grep '^Error')"
openrosde-test-run bash ./RUN-TMUX-SESSION.bash test default-gazebo-typo
openrosde-test-check "refuses a layout that no pane file names, and starts no container" \
  "$(printf '%s\n' "1 0 started" "Error: The setup 'rover' has no layout 'default-gazebo-typo'." "Available layouts:" "  - default-gazebo" "  - default-realworld")" \
  "$(echo "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-calls | grep -c ' up -d ') started"; echo "${OPENROSDE_TEST_OUTPUT}" | sed -n '/^Error/,$p')"

# Answer that the container runs, as 'docker inspect' does once it is started, so that the panes enter it as it is.
sed -i 's/^case /[ "$1" = "inspect" ] \&\& echo true\n&/' "${OPENROSDE_TEST_STUB_DIR}/docker"
openrosde-test-run bash ./RUN-TMUX-SESSION.bash test default-gazebo
OPENROSDE_TEST_WAIT_COUNT=0
while [ "${OPENROSDE_TEST_WAIT_COUNT}" -lt 100 ] && tmux list-panes -a -F '#{pane_dead} #{pane_start_command}' | grep -q '^0 .'; do
  command -p sleep 0.1
  OPENROSDE_TEST_WAIT_COUNT=$((OPENROSDE_TEST_WAIT_COUNT + 1))
done
OPENROSDE_TEST_ENTERED_COUNT="$(openrosde-test-print-calls | grep -c '^docker exec ')"
openrosde-test-check "starts the container once for the session, and never again from a pane" \
  "1 started, entered by every pane" \
  "$(openrosde-test-print-calls | grep -c ' up -d ') started, $([ "${OPENROSDE_TEST_ENTERED_COUNT}" -gt 1 ] && [ "${OPENROSDE_TEST_ENTERED_COUNT}" = "$(tmux list-panes -s -t "=openrosde-rover-test" -F '#{pane_start_command}' | grep -c RUN-DOCKER-CONTAINER)" ] && echo "entered by every pane")"
openrosde-test-run bash ./RUN-DOCKER-CONTAINER.bash test
openrosde-test-check "enters the container of a running session as it is from another terminal, and says so" \
  "0 started, Entering the running container 'openrosde-rover-test-1'" \
  "$(openrosde-test-print-calls | grep -c ' up -d ') started, $(echo "${OPENROSDE_TEST_OUTPUT}" | grep -o "^Entering the running container 'openrosde-rover-test-1'")"
openrosde-test-run bash ./RUN-TMUX-SESSION.bash test default-realworld
openrosde-test-check "refuses another layout than the one that the session runs, and says how to close it" \
  "$(printf '%s\n' "1" "Error: The 'tmux' session 'openrosde-rover-test' already runs the layout 'default-gazebo', not 'default-realworld'." \
    "Attach to it with 'bash ./RUN-TMUX-SESSION.bash test', or close it with './openrosde close --project test' first.")" \
  "$(echo "${OPENROSDE_TEST_EXIT_CODE}"; echo "${OPENROSDE_TEST_OUTPUT}" | sed -n '/^Error/,$p')"
openrosde-test-run bash ./RUN-TMUX-SESSION.bash test
openrosde-test-check "attaches to the session when no layout is asked for" \
  "0 Attaching to the running 'tmux' session" \
  "${OPENROSDE_TEST_EXIT_CODE} $(echo "${OPENROSDE_TEST_OUTPUT}" | grep -o "^Attaching to the running 'tmux' session")"
openrosde-test-check "leaves the settings of the setup out of the environment of the 'tmux' server" \
  "0" \
  "$(tmux show-environment -g | grep -c '^OPENROSDE_ROBOT_')"
openrosde-test-write-setup-template . other-rover rover ""
openrosde-test-select-template env/other-rover.env
openrosde-test-run bash ./RUN-TMUX-SESSION.bash test default-gazebo
openrosde-test-check "refuses another setup of the same platform than the one that the session runs" \
  "$(printf '%s\n' "1" "Error: The 'tmux' session 'openrosde-rover-test' already runs the setup 'rover', not 'other-rover'." \
    "Close it with './openrosde close --project test' first, or select its setup again with 'bash ./SWITCH-ROBOT-SETUP.bash rover'.")" \
  "$(echo "${OPENROSDE_TEST_EXIT_CODE}"; echo "${OPENROSDE_TEST_OUTPUT}" | sed -n '/^Error/,$p')"
openrosde-test-run bash ./RUN-DOCKER-CONTAINER.bash test
openrosde-test-check "enters no container of a session with another setup, whose shell would take the settings of the one selected now" \
  "$(printf '%s\n' "1, 0 entered" "Error: The 'tmux' session 'openrosde-rover-test' runs the setup 'rover' in the container 'openrosde-rover-test-1', not 'other-rover'." \
    "Close it with './openrosde close --project test' first, or select its setup again with 'bash ./SWITCH-ROBOT-SETUP.bash rover'.")" \
  "$(echo "${OPENROSDE_TEST_EXIT_CODE}, $(openrosde-test-print-calls | grep -c '^docker exec ') entered"; echo "${OPENROSDE_TEST_OUTPUT}" | sed -n '/^Error/,$p')"
rm -f "${OPENROSDE_TEST_ROOT_DIR}/env/other-rover.env"

# Check that nothing stops the container of a running session, neither the start of another platform nor a build.
sed -i 's/^case /[ "$1" = "ps" ] \&\& echo openrosde-rover-test-1\n&/' "${OPENROSDE_TEST_STUB_DIR}/docker"
openrosde-test-select-template env/crawler.env
openrosde-test-run bash ./RUN-DOCKER-CONTAINER.bash test --no-exec
openrosde-test-check "refuses to start another platform while a session runs under the same project" \
  "$(printf '%s\n' "1 0 calls" "Error: The 'tmux' session 'openrosde-rover-test' of another platform still runs, and starting 'crawler' would stop its container 'openrosde-rover-test-1'.")" \
  "$(echo "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-calls | grep -cE ' (down|up)( |$)') calls"; echo "${OPENROSDE_TEST_OUTPUT}" | grep '^Error')"
openrosde-test-select-template env/rover.env
openrosde-test-run bash ./BUILD-DOCKER-IMAGE.bash test
openrosde-test-check "refuses to build while a session runs in the container" \
  "$(printf '%s\n' "1 0 calls" "Error: The 'tmux' session 'openrosde-rover-test' still runs, and a build would stop its container.")" \
  "$(echo "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-calls | grep -cE '^docker (stop|rm|compose)') calls"; echo "${OPENROSDE_TEST_OUTPUT}" | grep '^Error')"
tmux kill-server > /dev/null 2>&1
openrosde-test-run bash ./BUILD-DOCKER-IMAGE.bash test
openrosde-test-check "builds once the session is closed, and removes the container after the images are built" \
  "0 build stop rm" \
  "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-calls | sed -n -e 's/^docker compose .* build openrosde$/build/p' -e 's/^docker \(stop\|rm\) .*/\1/p' | paste -s -d ' ' -)"
OPENROSDE_TEST_FAILING_CALL=" build openrosde" openrosde-test-run bash ./BUILD-DOCKER-IMAGE.bash test
openrosde-test-check "leaves the container as it was when an image does not build" \
  "1 0 calls" \
  "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-calls | grep -cE '^docker (stop|rm) ') calls"

# Check that nothing stops a launch file that runs in the container outside a session, as 'docker top' lists it, while a prompt or an editor is no launch file.
OPENROSDE_TEST_PROCESS_LIST="${OPENROSDE_TEST_WORK_DIR}/container-processes"
export OPENROSDE_TEST_PROCESS_LIST
sed -i 's/^case /[ "$1" = "top" ] \&\& cat "${OPENROSDE_TEST_PROCESS_LIST}"\n&/' "${OPENROSDE_TEST_STUB_DIR}/docker"
OPENROSDE_TEST_LAUNCH_REPORT=""
while read -r OPENROSDE_TEST_PROCESS; do
  printf '%s\n' "    PID    PGID COMMAND" "    101     101 tail -f /dev/null" "   4102    4000 ${OPENROSDE_TEST_PROCESS}" > "${OPENROSDE_TEST_PROCESS_LIST}"
  openrosde-test-run bash ./RUN-DOCKER-CONTAINER.bash test
  OPENROSDE_TEST_LAUNCH_REPORT="${OPENROSDE_TEST_LAUNCH_REPORT}$(openrosde-test-print-calls | grep -c ' up -d ') started: ${OPENROSDE_TEST_PROCESS}"$'\n'
done <<'EOF'
/usr/bin/python3 /opt/ros/noetic/bin/roslaunch rover_launch rover.launch
/usr/bin/python3 /opt/ros/lyrical/bin/ros2 launch rover_launch rover.launch.xml
/usr/bin/python3 /opt/ros/lyrical/bin/ros2 topic list
bash -i -c source /root/OpenRoSDE/docker/openrosde-base/scripts/run-ros-launch-repeatedly.bash rover.launch
vim roslaunch notes.txt
EOF
openrosde-test-check "enters the container as it is while a launch file runs in it, and only then" \
  "$(printf '%s\n' "0 started: /usr/bin/python3 /opt/ros/noetic/bin/roslaunch rover_launch rover.launch" \
    "0 started: /usr/bin/python3 /opt/ros/lyrical/bin/ros2 launch rover_launch rover.launch.xml" \
    "1 started: /usr/bin/python3 /opt/ros/lyrical/bin/ros2 topic list" \
    "1 started: bash -i -c source /root/OpenRoSDE/docker/openrosde-base/scripts/run-ros-launch-repeatedly.bash rover.launch" \
    "1 started: vim roslaunch notes.txt")" \
  "${OPENROSDE_TEST_LAUNCH_REPORT%$'\n'}"
printf '%s\n' "    PID    PGID COMMAND" "   4102    4000 /usr/bin/python3 /opt/ros/noetic/bin/roslaunch rover_launch rover.launch" > "${OPENROSDE_TEST_PROCESS_LIST}"
openrosde-test-run bash ./BUILD-DOCKER-IMAGE.bash test
openrosde-test-check "refuses to build while a launch file runs in the container" \
  "$(printf '%s\n' "1 0 calls" "Error: A launch file still runs in the container 'openrosde-rover-test-1', and a build would stop it.")" \
  "$(echo "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-calls | grep -cE '^docker (stop|rm|compose)') calls"; echo "${OPENROSDE_TEST_OUTPUT}" | grep '^Error')"
openrosde-test-check-contains "says how to stop it with its nodes once its terminal is gone" "'docker exec openrosde-rover-test-1 kill -INT -- -4000'" "${OPENROSDE_TEST_OUTPUT}"
openrosde-test-select-template env/crawler.env
openrosde-test-run bash ./RUN-DOCKER-CONTAINER.bash test --no-exec
openrosde-test-check "refuses to start another platform while a launch file runs under the same project" \
  "$(printf '%s\n' "1 0 calls" "Error: A launch file still runs in the container 'openrosde-rover-test-1' of another platform, and starting 'crawler' would stop it.")" \
  "$(echo "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-calls | grep -cE ' (down|up)( |$)') calls"; echo "${OPENROSDE_TEST_OUTPUT}" | grep '^Error')"
openrosde-test-select-template env/rover.env
openrosde-test-add-stub docker

################################################################################

# Check the scripts that report a step of theirs that fails.
OPENROSDE_TEST_FAILING_CALL="service chrony restart" openrosde-test-run bash ./RESTART-CHRONY-SERVICE.bash test
openrosde-test-check "fails when the clock service does not restart" \
  "1 Error: The Chrony service did not restart on the host machine." \
  "${OPENROSDE_TEST_EXIT_CODE} $(echo "${OPENROSDE_TEST_OUTPUT}" | grep '^Error')"
OPENROSDE_TEST_FAILING_CALL="submodule update" openrosde-test-run bash ./SWITCH-ROBOT-PLATFORM.bash rover
openrosde-test-check "fails a switch whose Git submodules do not update, and names the setup that is now selected" \
  "1 Error: The setup is now 'rover', but the Git submodules are not up to date, as the messages above explain." \
  "${OPENROSDE_TEST_EXIT_CODE} $(echo "${OPENROSDE_TEST_OUTPUT}" | grep '^Error: The setup')"

################################################################################

# Check the processes that 'kill-ros-nodes.bash' stops, in a fake process list: 'pgrep' prints every process that matches, 'readlink' gives the processes 1xx the mount namespace of this container and the others that of another one, and 'kill' takes a process off the list and logs it.
OPENROSDE_TEST_PROCESS_FILE="${OPENROSDE_TEST_WORK_DIR}/processes"
export OPENROSDE_TEST_PROCESS_FILE
cat > "${OPENROSDE_TEST_STUB_DIR}/pgrep" <<'EOF'
#!/bin/bash
if [ "$1" = "-P" ]; then
  grep -E "^[0-9]+ child of $2 " "${OPENROSDE_TEST_PROCESS_FILE}" | cut -d ' ' -f 1
else
  grep -e "${*: -1}" "${OPENROSDE_TEST_PROCESS_FILE}" | cut -d ' ' -f 1
fi
EOF
cat > "${OPENROSDE_TEST_STUB_DIR}/readlink" <<'EOF'
#!/bin/bash
case "$1" in
  /proc/self/* | /proc/1??/*) echo "mnt:[1]" ;;
  *) echo "mnt:[2]" ;;
esac
EOF
cat > "${OPENROSDE_TEST_STUB_DIR}/python3" <<'EOF'
#!/bin/bash
[ "$(basename "$1")" = "list-container-nodes.py" ] && printf '%s\n' "105 /started_by_rosrun" "- /robot_driver" "- /robot_state_publisher"
EOF
chmod +x "${OPENROSDE_TEST_STUB_DIR}"/{pgrep,readlink,python3}
function openrosde-test-print-stopped-processes () {
  openrosde-test-run env OPENROSDE_ROS_VERSION="$1" OPENROSDE_CONTAINER_ROOT_DIR="${OPENROSDE_TEST_ROOT_DIR}" bash -c '
    kill () { echo "kill $2 $3" >> "${OPENROSDE_TEST_COMMAND_LOG}"; [ "$3" = "102" ] && [ "$2" != "KILL" ] || sed -i "/^$3 /d" "${OPENROSDE_TEST_PROCESS_FILE}"; }
    source ./docker/openrosde-base/scripts/kill-ros-nodes.bash'
  openrosde-test-print-calls | grep -E '^(kill|ros2|rosnode|killall|pkill) '
}
printf '%s\n' "101 python3 /opt/ros/noetic/bin/roslaunch foo bar.launch" "102 /opt/ros/noetic/lib/foo/node __name:=stubborn" "103 python3 /opt/ros/noetic/bin/roscore" "104 python3 /opt/ros/noetic/bin/rosmaster --core" "105 /opt/ros/noetic/lib/foo/node" "106 bash -c source run-ros-launch-repeatedly.bash foo.launch" \
  "201 python3 /opt/ros/noetic/bin/roslaunch other other.launch" "202 /opt/ros/noetic/lib/foo/node __name:=other" "204 python3 /opt/ros/noetic/bin/rosmaster --core" > "${OPENROSDE_TEST_PROCESS_FILE}"
OPENROSDE_TEST_STOPPED_PROCESSES="$(openrosde-test-print-stopped-processes 1)"
openrosde-test-check "stops the launch files, the nodes, and the master of this container alone on ROS 1, and kills a node that does not stop" \
  "$(printf '%s\n' "kill INT 101" "kill INT 102" "kill KILL 102" "kill INT 105" "kill INT 103" "kill KILL 104")" \
  "${OPENROSDE_TEST_STOPPED_PROCESSES}"
openrosde-test-print-stopped-processes 1 > /dev/null
openrosde-test-check "names the nodes of a robot, and leaves them alone" \
  "These nodes keep running, since they belong to another container or another computer, such as a robot: /robot_driver /robot_state_publisher" \
  "$(echo "${OPENROSDE_TEST_OUTPUT}" | grep '^These nodes')"
printf '%s\n' "111 python3 /opt/ros/lyrical/bin/ros2 launch foo bar.launch.xml" "112 /opt/ros/lyrical/lib/foo/node --ros-args -r __node:=foo" "113 /opt/ros/lyrical/opt/gz_sim_vendor/libexec/gz/sim10/gz-sim-main -r world.sdf" "115 python3 /opt/ros/lyrical/bin/ros2 run foo node" "116 child of 115 /opt/ros/lyrical/lib/foo/node" "114 python3 -c from ros2cli.daemon.daemonize import main; main() --name ros2-daemon" \
  "211 python3 /opt/ros/lyrical/bin/ros2 launch other other.launch.xml" "213 gz sim -r other.sdf" "215 python3 /opt/ros/lyrical/bin/ros2 run other node" "216 child of 215 /opt/ros/lyrical/lib/other/node" > "${OPENROSDE_TEST_PROCESS_FILE}"
openrosde-test-check "stops the launch files, the nodes, the simulations, and the daemon of this container alone on ROS 2" \
  "$(printf '%s\n' "kill INT 111" "kill INT 116" "kill TERM 112" "kill TERM 113" "kill TERM 114")" \
  "$(openrosde-test-print-stopped-processes 2)"

################################################################################

# Remove the scratch copy and report the result.
openrosde-test-remove-copy
openrosde-test-finish-suite
