#!/bin/bash

# This suite checks the command 'openrosde' and the dashboard on real 'tmux' sessions of the fake platform 'rover', whose panes run the real 'run-ros-launch-repeatedly.bash' in this container, while 'docker exec' and 'roslaunch' are stand-ins that need neither Docker nor ROS.
# It covers the state of every launch file from its prompt to its end, the keys that start and stop it, the refusal to start what can reach a real robot without a person, the answers in JSON, the exit codes, the screen of the dashboard, its keys, and what it draws in the tabs, the borders, and the status bar.
#
# Usage: bash ./tests/run.bash test-command-line

################################################################################

# Load the helpers and create the scratch copy.
source "${OPENROSDE_TEST_SOURCE_DIR}/tests/load-test-helpers.bash"
openrosde-test-create-copy

# Create the platform 'rover', whose settings point the container to the scratch copy, as the mount of the repository does.
openrosde-test-create-extension openrosde-platform-rover
openrosde-test-write-platform-template extensions/openrosde-platform-rover rover
sed -i "s#^OPENROSDE_CONTAINER_ROOT_DIR=.*#OPENROSDE_CONTAINER_ROOT_DIR=${OPENROSDE_TEST_ROOT_DIR}#" "${OPENROSDE_TEST_ROOT_DIR}/extensions/openrosde-platform-rover/env/rover.env"
openrosde-test-write-file extensions/openrosde-platform-rover/tmux/rover.panes \
  "default-gazebo     robot  rover_launch:rover_bringup_default_gazebo.launch gui:=false" \
  "default-gazebo     robot  rover_launch:rover_moveit_default.launch" \
  "default-gazebo     robot  rover_launch:rover_broken_default.launch" \
  "default-realworld  robot  rover_launch:rover_bringup_default_realworld.launch"
openrosde-test-write-file extensions/openrosde-platform-rover/scripts/rover/bringup-ros-robot.bash "ssh rover \$1"

# Replace Docker with a stand-in whose container always runs, and which runs the command of 'docker exec' here, with the variables of its options.
cat > "${OPENROSDE_TEST_STUB_DIR}/docker" <<'EOF_STUB'
#!/bin/bash
echo "docker $*" >> "${OPENROSDE_TEST_COMMAND_LOG}"
case "$1 $2" in
  "info "*) echo "29.0.0" ;;
  "ps "*) if [[ "$*" = *"project=second"* ]]; then echo "openrosde-rover-second-1"; else echo "openrosde-rover-test-1"; fi ;;
  "inspect --format") if [ "$3" = "{{.State.Running}}" ]; then echo true; elif [ "$3" = "{{.Id}}" ]; then cat "${OPENROSDE_TEST_COMMAND_LOG%/*}/container-id" 2> /dev/null; else echo "running|2026-10-12T00:00:00Z|sha256:one|$(cat "${OPENROSDE_TEST_COMMAND_LOG%/*}/container-id" 2> /dev/null)"; fi ;;
  "image inspect") if [ "${5##*/}" = "lamp-devel:latest" ] && [ -f "${OPENROSDE_TEST_COMMAND_LOG%/*}/old-image" ]; then echo "sha256:two"; else echo "sha256:one"; fi ;;
  "compose "*)
    [ ! -f "${OPENROSDE_TEST_COMMAND_LOG%/*}/slow-container" ] || command -p sleep 1
    if [ -f "${OPENROSDE_TEST_COMMAND_LOG%/*}/failing-container" ]; then
      echo "Error response from daemon: could not select device driver" >&2
      exit 1
    fi
    ;;
  "exec "*)
    shift
    while [ "${1:0:1}" = "-" ]; do
      if [ "$1" = "--env" ]; then
        export "${2?}"
        shift
      fi
      shift
    done
    shift
    exec "$@"
    ;;
esac
EOF_STUB

# Replace 'roslaunch' with a stand-in that prints the lines of its nodes: one that runs until 'Ctrl+C', one that loses a node, and one that fails.
# With the file 'late-failure', the last one takes a second to fail, as 'ros2 launch' does without its package.
# With the file 'dying-launch', its required node dies at once and the others take five seconds to stop.
# With the file 'silent-launch', it hangs after the first 'Ctrl+C' without a line, and ends with the second.
cat > "${OPENROSDE_TEST_STUB_DIR}/roslaunch" <<'EOF_STUB'
#!/bin/bash
echo "roslaunch $*" >> "${OPENROSDE_TEST_COMMAND_LOG}"
trap 'echo "[driver-1] killing on exit"; exit 0' INT
[ ! -f "${OPENROSDE_TEST_COMMAND_LOG%/*}/silent-launch" ] || trap 'trap "exit 0" INT' INT
echo $'\e[1mprocess[driver-1]: started with pid [101]\e[0m'
echo "Press ^C to quit."
echo "To quit, press ^C"
if [ -f "${OPENROSDE_TEST_COMMAND_LOG%/*}/dying-launch" ]; then
  echo "REQUIRED process [driver-1] has died!"
  command -p sleep 5
  exit 0
fi
case "$2" in
  *broken*) [ ! -f "${OPENROSDE_TEST_COMMAND_LOG%/*}/late-failure" ] || command -p sleep 1; echo "The robot 'rover' is missing." ; exit 3 ;;
  *moveit*) echo $'\e[31m[planner-2] process has died [pid 102, exit code -6, cmd /opt/planner].\e[0m' ;;
esac
while true; do
  command -p sleep 0.1
done
EOF_STUB
printf '%s\n' "function remote_mode { :; }" "function local_mode { :; }" > "${HOME}/.bashrc"

# Run a 'tmux' server of the suite alone.
export TMUX_TMPDIR="${OPENROSDE_TEST_WORK_DIR}/tmux"
export TERM=xterm-256color LC_ALL=C.UTF-8
unset TMUX NO_COLOR
mkdir -p "${TMUX_TMPDIR}"

# Print a value of the last answer in JSON, from a Python expression on 'answer'.
function openrosde-test-print-json () {
  echo "${OPENROSDE_TEST_OUTPUT}" | python3 -c "import json, sys; answer = json.load(sys.stdin); print($1)" 2>&1
}

# Print the state of every pane with a launch file, one line '<pane> <state> <mode>' per pane, in the project 'test' or the one given as argument.
function openrosde-test-print-states () {
  (cd "${OPENROSDE_TEST_ROOT_DIR}" && bash ./openrosde status --project "${1:-test}" --json) \
    | python3 -c "import json, sys; [print(pane['pane'], pane['state'], pane['mode']) for pane in json.load(sys.stdin)['data']['panes'] if pane['kind'] == 'launch']"
}

# Wait up to ten seconds until a command prints a text, and print what it printed last.
# 'command -p' runs the real 'sleep' rather than its stub.
function openrosde-test-wait-for-text () {
  local OPENROSDE_TEST_WAIT_COUNT=0 OPENROSDE_TEST_WAIT_OUTPUT=""
  while [ "${OPENROSDE_TEST_WAIT_COUNT}" -lt 50 ]; do
    OPENROSDE_TEST_WAIT_OUTPUT="$("${@:2}" 2>&1)"
    if [[ "${OPENROSDE_TEST_WAIT_OUTPUT}" == *"$1"* ]]; then
      break
    fi
    command -p sleep 0.2
    OPENROSDE_TEST_WAIT_COUNT=$((OPENROSDE_TEST_WAIT_COUNT + 1))
  done
  echo "${OPENROSDE_TEST_WAIT_OUTPUT}"
}

################################################################################

# Check the commands without a selected platform, and the wrong usages.
rm -f "${OPENROSDE_TEST_ROOT_DIR}/.env.custom"
openrosde-test-run bash ./openrosde list setups
openrosde-test-check "lists the setups without a selected platform" "0 rover" "${OPENROSDE_TEST_EXIT_CODE} $(echo "${OPENROSDE_TEST_OUTPUT}" | grep -x rover)"
openrosde-test-run bash ./openrosde fly
openrosde-test-check "refuses an unknown command" "2 Error: 'openrosde' has no command 'fly', and 'openrosde help' lists them." "${OPENROSDE_TEST_EXIT_CODE} ${OPENROSDE_TEST_OUTPUT}"
openrosde-test-run bash ./openrosde list robots --json
openrosde-test-check "answers a wrong usage in JSON" "2 False 2" "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-json "answer['ok'], answer['error']['code']" | tr -d '(,)')"
openrosde-test-write-file .env.custom "OPENROSDE_ROBOT_PLATFORM=absent" "OPENROSDE_ROBOT_SETUP=absent"
openrosde-test-run bash ./openrosde status --json
openrosde-test-check "answers with the exit code 3 when the selected platform is not cloned" "3 3" "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-json "answer['error']['code']")"

# Check the commands that call the entry scripts.
openrosde-test-run bash ./openrosde switch rover
openrosde-test-check "switches the setup" "0 OPENROSDE_ROBOT_SETUP=rover" "${OPENROSDE_TEST_EXIT_CODE} $(grep '^OPENROSDE_ROBOT_SETUP=' "${OPENROSDE_TEST_ROOT_DIR}/.env.custom")"
openrosde-test-run bash -c "bash ./openrosde switch absent --json 2> /dev/null"
openrosde-test-check "answers a failed script in JSON" "1 False 1" "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-json "answer['ok'], answer['error']['code']" | tr -d '(,)')"
openrosde-test-check "names the error of the script in that answer" "Error: Setup 'absent'" "$(openrosde-test-print-json "answer['error']['message']" | grep -o "^Error: Setup 'absent'")"
openrosde-test-run bash -c "bash ./openrosde switch absent --json 2>&1 > /dev/null"
openrosde-test-check "keeps the output of the script on the standard error" "1 1" "$(echo "${OPENROSDE_TEST_OUTPUT}" | grep -c "^Error: Setup 'absent'") $(echo "${OPENROSDE_TEST_OUTPUT}" | grep -c '^Available setups:')"
for OPENROSDE_TEST_WRONG_USAGE in "start --json" "status extra --json" "logs robot.1 --lines 0 --json" "logs robot.1 --lines -5 --json" "status --json --project"; do
  openrosde-test-run bash ./openrosde ${OPENROSDE_TEST_WRONG_USAGE}
  openrosde-test-check "answers 'openrosde ${OPENROSDE_TEST_WRONG_USAGE}' in JSON, as a wrong usage" "2 False 2" "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-json "answer['ok'], answer['error']['code']" | tr -d '(,)')"
done
openrosde-test-run bash ./openrosde list layouts
openrosde-test-check "lists the layouts" "$(printf '%s\n' default-gazebo default-realworld)" "${OPENROSDE_TEST_OUTPUT}"
openrosde-test-run bash ./openrosde list layouts --json
openrosde-test-check "names the layouts that run in simulation in JSON" "['default-gazebo']" "$(openrosde-test-print-json "answer['data']['simulation_layouts']")"
openrosde-test-run bash ./openrosde list launches --layout default-realworld
openrosde-test-check "lists the launch files of a layout with their panes" "1.1   rover_launch:rover_bringup_default_realworld.launch" "$(echo "${OPENROSDE_TEST_OUTPUT}" | head -n 1)"
openrosde-test-run bash ./openrosde list launches --layout nowhere
openrosde-test-check "refuses an unknown layout" "2" "${OPENROSDE_TEST_EXIT_CODE}"

################################################################################

# Check that no program starts what reaches the computer of a real robot, and that a person answers in a terminal.
openrosde-test-run bash ./openrosde bringup
openrosde-test-check "asks for the host name of the bringup" "2" "${OPENROSDE_TEST_EXIT_CODE}"
openrosde-test-run bash ./openrosde bringup rover.local
openrosde-test-check "refuses the bringup of a real robot without a person" "5 0" "${OPENROSDE_TEST_EXIT_CODE} $(grep -c '^ssh ' "${OPENROSDE_TEST_COMMAND_LOG}")"
openrosde-test-run bash ./openrosde bringup rover.local --json
openrosde-test-check "refuses the bringup in JSON" "5 5" "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-json "answer['error']['code']")"
openrosde-test-run script -qec "bash -c 'bash ./openrosde bringup rover.local <<< yes'" /dev/null
openrosde-test-check "refuses an answer that comes from no terminal" "5 0" "${OPENROSDE_TEST_EXIT_CODE} $(grep -c '^ssh ' "${OPENROSDE_TEST_COMMAND_LOG}")"
openrosde-test-run bash -c "(command -p sleep 1; echo no) | script -qec 'bash ./openrosde bringup rover.local' /dev/null"
openrosde-test-check "refuses the bringup when the person does not answer 'yes'" "0" "$(grep -c '^ssh ' "${OPENROSDE_TEST_COMMAND_LOG}")"
openrosde-test-run bash -c "(command -p sleep 1; echo yes) | script -qec 'bash ./openrosde bringup rover.local' /dev/null"
openrosde-test-check "runs the bringup script once the person answers 'yes'" "ssh rover rover.local" "$(grep '^ssh ' "${OPENROSDE_TEST_COMMAND_LOG}")"
openrosde-test-run bash ./openrosde restart-chrony
openrosde-test-check "restarts the clock service of the host alone when the platform has no Chrony script" "0 sudo service chrony restart" "${OPENROSDE_TEST_EXIT_CODE} $(grep -m 1 '^sudo ' "${OPENROSDE_TEST_COMMAND_LOG}")"
openrosde-test-write-file extensions/openrosde-platform-rover/scripts/rover/restart-chrony-service.bash "ssh rover chrony"
openrosde-test-run bash ./openrosde restart-chrony
openrosde-test-check "refuses to reach the clock of a real robot without a person" "5 0" "${OPENROSDE_TEST_EXIT_CODE} $(grep -c '^ssh ' "${OPENROSDE_TEST_COMMAND_LOG}")"
openrosde-test-write-file SETUP-DEVEL-MACHINE.bash "echo The machine is ready."
openrosde-test-run bash ./openrosde setup-machine
openrosde-test-check "sets up the machine with its script" "0 The machine is ready." "${OPENROSDE_TEST_EXIT_CODE} ${OPENROSDE_TEST_OUTPUT}"
openrosde-test-run bash ./openrosde enter --json
openrosde-test-check "refuses to open a shell with an answer in JSON" "2 2" "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-json "answer['error']['code']")"

# Check the project that a user name gives, and the quiet mode of a caller, which '.env' must not undo.
openrosde-test-run env USER=First.Last bash ./openrosde status --json
openrosde-test-check "names the container after a user whose name Docker refuses" "openrosde-rover-first-last-1" "$(openrosde-test-print-json "answer['data']['container']['name']")"
openrosde-test-run bash ./openrosde status --project First.Last --json
openrosde-test-check "names it so for a project given by hand too" "openrosde-rover-first-last-1" "$(openrosde-test-print-json "answer['data']['container']['name']")"
openrosde-test-run env OPENROSDE_QUIET=true bash ./RUN-DOCKER-CONTAINER.bash test --no-exec
openrosde-test-check "keeps the quiet mode of the caller" "0 0" "${OPENROSDE_TEST_EXIT_CODE} $(echo "${OPENROSDE_TEST_OUTPUT}" | grep -c 'OPENROSDE_ROBOT_PLATFORM=')"

# Check the state without a session, then open the simulation without attaching to it.
openrosde-test-run bash ./openrosde status --project test --json
openrosde-test-check "answers the state of a closed session" "0 1 status closed []" "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-json "answer['schema'], answer['command'], answer['data']['session']['state'], answer['data']['panes']" | tr -d "(,)'")"
openrosde-test-run bash ./openrosde start robot.1 --project test
openrosde-test-check "says that no session runs" "1 Error: No session runs for the project 'test'." "${OPENROSDE_TEST_EXIT_CODE} ${OPENROSDE_TEST_OUTPUT}"
openrosde-test-run bash ./openrosde run default-realworld --project test
openrosde-test-check "refuses a layout without its option, and opens nothing" "2 Error: 'openrosde run' does not take 'default-realworld', and 'openrosde help' lists what it takes. 0" "${OPENROSDE_TEST_EXIT_CODE} ${OPENROSDE_TEST_OUTPUT} $(tmux list-sessions 2>/dev/null | wc -l)"
openrosde-test-run bash ./openrosde build --locla --project test
openrosde-test-check "refuses a misspelled option" "2 0" "${OPENROSDE_TEST_EXIT_CODE} $(grep -c '^docker compose' "${OPENROSDE_TEST_COMMAND_LOG}")"
openrosde-test-run bash ./openrosde run --project other --json
openrosde-test-check "leaves the container of another platform to a person in JSON" "5 5 0" "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-json "answer['error']['code']") $(grep -c '^docker compose' "${OPENROSDE_TEST_COMMAND_LOG}")"
openrosde-test-run bash ./openrosde run --detach --project test
openrosde-test-check "opens the session without attaching to it" "0 openrosde-rover-test" "${OPENROSDE_TEST_EXIT_CODE} $(tmux list-sessions -F '#{session_name}')"
openrosde-test-check "shows every launch file at its prompt" \
  "$(printf '%s\n' "robot.1 waiting None" "robot.2 waiting None" "robot.3 waiting None" "tools.1 waiting None" "tools.2 waiting None" "tools.3 waiting None" "user.1 waiting None")" \
  "$(openrosde-test-wait-for-text "$(printf '%s\n' "robot.1 waiting None" "robot.2 waiting None" "robot.3 waiting None" "tools.1 waiting None" "tools.2 waiting None" "tools.3 waiting None" "user.1 waiting None")" openrosde-test-print-states)"

# Start launch files in their panes, and stop one.
openrosde-test-run bash ./openrosde start rover_bringup_default_gazebo.launch --project test
openrosde-test-check "starts a launch file by its name, as local" "0 Pane 1.1 is running as local." "${OPENROSDE_TEST_EXIT_CODE} ${OPENROSDE_TEST_OUTPUT}"
openrosde-test-check "starts it with the arguments of its pane" "roslaunch rover_launch rover_bringup_default_gazebo.launch gui:=false" "$(grep '^roslaunch ' "${OPENROSDE_TEST_COMMAND_LOG}")"
openrosde-test-run bash ./openrosde start robot.1 --project test --json
openrosde-test-check "leaves a launch file that runs as it is" "0 running 1" "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-json "answer['data']['state'], answer['data']['run_count']" | tr -d "(,)'")"
openrosde-test-run bash ./openrosde start robot.2 --project test
openrosde-test-check "marks a launch file that lost a node as degraded" "robot.2 degraded local" "$(openrosde-test-wait-for-text "robot.2 degraded" openrosde-test-print-states | grep '^robot.2')"
openrosde-test-run bash ./openrosde start robot.3 --project test
openrosde-test-check "marks a launch file that ended with an error as failed" "robot.3 failed local" "$(openrosde-test-wait-for-text "robot.3 failed" openrosde-test-print-states | grep '^robot.3')"
touch "${OPENROSDE_TEST_WORK_DIR}/late-failure"
openrosde-test-run bash ./openrosde start rover_broken_default --project test
rm "${OPENROSDE_TEST_WORK_DIR}/late-failure"
openrosde-test-check "says that a launch file failed a second after its start, by its name without the extension" "1 Error: Pane 1.3 started and failed at once, and 'openrosde logs 1.3' shows why." "${OPENROSDE_TEST_EXIT_CODE} ${OPENROSDE_TEST_OUTPUT}"
openrosde-test-run bash ./openrosde status --project test
openrosde-test-check "warns about the node that died and the launch file that failed" \
  "$(printf '%s\n' "Error: Pane 1.2 runs without planner-2, which ended with the exit code -6." "Error: Pane 1.3 failed with the exit code 3.")" \
  "$(echo "${OPENROSDE_TEST_OUTPUT}" | grep '^Error')"
openrosde-test-run bash ./openrosde logs 1.3 --project test
openrosde-test-check "prints the log of a launch file without its colors" "$(printf '%s\n' "process[driver-1]: started with pid [101]" "The robot 'rover' is missing." "Ended with the exit code 3 after")" "$(echo "${OPENROSDE_TEST_OUTPUT}" | sed -n -e '/^process/p' -e '/^The robot/p' -e 's/^ \(Ended .* after\) .*/\1/p')"
openrosde-test-check "takes a '^C' in a sentence of a node for no Ctrl+C" "robot.1 running local" "$(openrosde-test-print-states | grep '^robot.1')"
tmux send-keys -t "=openrosde-rover-test:robot.1" l
openrosde-test-run bash ./openrosde stop robot.1 --project test
openrosde-test-check "stops a launch file with Ctrl+C, and returns to its prompt" "0 Pane 1.1 is finished as local." "${OPENROSDE_TEST_EXIT_CODE} ${OPENROSDE_TEST_OUTPUT}"
openrosde-test-check "says in the pane that a person stopped it" "Stopped after" "$(tmux capture-pane -p -t "=openrosde-rover-test:robot.1" | grep -o 'Stopped after' | tail -n 1)"
openrosde-test-check "keeps the prompt of a pane off its edge" "0 lines at the edge" "$(tmux capture-pane -p -t "=openrosde-rover-test:robot.1" | grep -cE "^(Run '|'[rlc]' to )") lines at the edge"
command -p sleep 0.5
openrosde-test-check "drops a key pressed while the launch file ran, rather than start it again" "robot.1 finished local" "$(openrosde-test-print-states | grep '^robot.1')"
tmux resize-pane -Z -t "=openrosde-rover-test:robot.1"
command -p sleep 1.5
tmux resize-pane -Z -t "=openrosde-rover-test:robot.1"
command -p sleep 2.5
openrosde-test-check "keeps the first and the last row of a pane empty at its prompt, also once its size has changed" "0 texts in 2 rows" \
  "$(tmux capture-pane -p -t "=openrosde-rover-test:robot.1" | sed -n '1p;$p' | grep -c .) texts in $(tmux capture-pane -p -t "=openrosde-rover-test:robot.1" | sed -n '1p;$p' | wc -l) rows"
openrosde-test-run bash ./openrosde restart robot.2 --project test
openrosde-test-check "restarts a launch file" "0 robot.2 2" "${OPENROSDE_TEST_EXIT_CODE} robot.2 $(sed -n 's/.*"run_count": \([0-9]*\).*/\1/p' "${OPENROSDE_TEST_ROOT_DIR}/.openrosde/sessions/openrosde-rover-test/panes/robot.2.json")"
openrosde-test-check "keeps the log of the previous run" "1" "$(grep -c "process has died" "${OPENROSDE_TEST_ROOT_DIR}/.openrosde/sessions/openrosde-rover-test/logs/robot.2.previous.log")"

# Refuse what can reach a real robot: the remote mode, and the window of the user, whose launch file can hold anything.
openrosde-test-run bash ./openrosde start robot.1 --remote --project test --json
openrosde-test-check "refuses a start in the remote mode without a person" "5 5" "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-json "answer['error']['code']")"
openrosde-test-run bash ./openrosde start user.1 --project test
openrosde-test-check "refuses a start in the window of the user without a person" "5" "${OPENROSDE_TEST_EXIT_CODE}"
tmux rename-window -t "=openrosde-rover-test:user" mine
openrosde-test-run bash ./openrosde start user.1 --project test
openrosde-test-check "refuses it too once a person has renamed the window" "5" "${OPENROSDE_TEST_EXIT_CODE}"
tmux rename-window -t "=openrosde-rover-test:mine" user
openrosde-test-check "leaves both at their prompt" "$(printf '%s\n' "robot.1 finished local" "user.1 waiting None")" "$(openrosde-test-print-states | grep -e '^robot.1' -e '^user.1')"

# Refuse a start beside a launch file of the same session that a person started, since it may drive a real robot.
tmux send-keys -t "=openrosde-rover-test:user.1" l
openrosde-test-wait-for-text "user.1 running" openrosde-test-print-states > /dev/null
openrosde-test-run bash ./openrosde start robot.1 --project test
openrosde-test-check "refuses a start beside the running launch file of the user" "5 robot.1 finished local" "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-states | grep '^robot.1')"
openrosde-test-run bash ./openrosde start robot.1 --project test
openrosde-test-check "names that launch file as the reason, and not the simulation" "Error: Pane 1.1 is a simulation, but another launch file of its session may drive a real robot, so only a person beside the robot may start it." "$(echo "${OPENROSDE_TEST_OUTPUT}" | grep '^Error')"
openrosde-test-run bash ./openrosde stop user.1 --project test

# Refuse a start beside a launch file in the shell of a pane, which the state of that pane does not show.
tmux send-keys -t "=openrosde-rover-test:tools.2" c
openrosde-test-wait-for-text "tools.2 shell" openrosde-test-print-states > /dev/null
tmux send-keys -t "=openrosde-rover-test:tools.2" "bash ${OPENROSDE_TEST_STUB_DIR}/roslaunch rover_launch rover_bringup_default_realworld.launch" Enter
openrosde-test-wait-for-text "To quit, press" tmux capture-pane -p -t "=openrosde-rover-test:tools.2" > /dev/null
openrosde-test-run bash ./openrosde start robot.1 --project test
openrosde-test-check "refuses a start beside a launch file in the shell of a pane" "5 robot.1 finished local" "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-states | grep '^robot.1')"
tmux send-keys -t "=openrosde-rover-test:tools.2" C-c
command -p sleep 0.5
tmux send-keys -t "=openrosde-rover-test:tools.2" "exit" Enter
openrosde-test-wait-for-text "tools.2 waiting" openrosde-test-print-states > /dev/null

# Refuse a start beside a launch file that no session shows, such as the driver of a robot that runs on after 'tmux kill-session'.
bash "${OPENROSDE_TEST_STUB_DIR}/roslaunch" rover_launch rover_bringup_default_realworld.launch > /dev/null 2>&1 &
OPENROSDE_TEST_LAUNCH_ID=$!
command -p sleep 0.5
openrosde-test-run bash ./openrosde start robot.1 --project test
openrosde-test-check "refuses a start in a simulation beside a launch file outside the sessions" "5 robot.1 finished local" "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-states | grep '^robot.1')"
openrosde-test-run bash ./openrosde restart robot.1 --project test
openrosde-test-check "names the process of that launch file as the reason" "5 Error: Pane 1.1 is a simulation, but a launch file outside the sessions may drive a real robot, process ${OPENROSDE_TEST_LAUNCH_ID}, so only a person beside the robot may start it." "${OPENROSDE_TEST_EXIT_CODE} $(echo "${OPENROSDE_TEST_OUTPUT}" | grep '^Error')"
openrosde-test-run bash ./openrosde status --project test --json
openrosde-test-check "names its process, and leaves out the launch files of the panes" "[${OPENROSDE_TEST_LAUNCH_ID}] launch_outside" "$(openrosde-test-print-json "answer['data']['outside_launches'], *[warning['code'] for warning in answer['warnings'] if 'launch' in warning['code']]" | tr -d "(,)'")"
openrosde-test-run bash -c "bash ./openrosde run --project test --json 2> /dev/null"
openrosde-test-check "leaves a session beside it to a person in JSON" "5 True" "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-json "'the process ${OPENROSDE_TEST_LAUNCH_ID},' in answer['error']['message']")"
kill -9 "${OPENROSDE_TEST_LAUNCH_ID}"
wait "${OPENROSDE_TEST_LAUNCH_ID}" 2> /dev/null

# Name another 'rosbridge' on this machine, which holds the port that the one of this session needs.
bash "${OPENROSDE_TEST_STUB_DIR}/roslaunch" openrosde_launch rosbridge_server_default.launch > /dev/null 2>&1 &
OPENROSDE_TEST_LAUNCH_ID=$!
command -p sleep 0.5
openrosde-test-run bash ./openrosde status --project test --json
openrosde-test-check "names the process of another 'rosbridge' on this machine" "[${OPENROSDE_TEST_LAUNCH_ID}] True" "$(openrosde-test-print-json "answer['data']['ros']['rosbridge']['other_launches'], 'port_taken' in [warning['code'] for warning in answer['warnings']]" | tr -d '(),')"
kill -9 "${OPENROSDE_TEST_LAUNCH_ID}"
wait "${OPENROSDE_TEST_LAUNCH_ID}" 2> /dev/null

# See a launch file whose pane is gone while it runs on, such as after 'tmux kill-pane', here by a pane that loses its name, and neither start beside it nor close the session over it.
OPENROSDE_TEST_LOST_ID="$(tmux list-panes -s -t "=openrosde-rover-test" -F '#{pane_id} #{@openrosde-pane}' | sed -n 's/ robot.2$//p')"
tmux set-option -p -u -t "${OPENROSDE_TEST_LOST_ID}" @openrosde-pane
openrosde-test-run bash ./openrosde status --project test --json
OPENROSDE_TEST_LAUNCH_ID="$(openrosde-test-print-json "*answer['data']['outside_launches']")"
openrosde-test-check "names the process of a launch file whose pane is gone" "roslaunch rover_launch rover_moveit_default.launch" "$(tr '\0' ' ' 2> /dev/null < "/proc/${OPENROSDE_TEST_LAUNCH_ID}/cmdline" | grep -o 'roslaunch.*launch')"
openrosde-test-run bash ./openrosde start robot.1 --project test
openrosde-test-check "refuses a start beside it" "5 robot.1 finished local" "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-states | grep '^robot.1')"
openrosde-test-run bash ./openrosde close --project test
openrosde-test-check "keeps the session open while it runs, and says how to stop it" \
  "1 Error: The launch file 'rover_moveit_default.launch' runs on without its pane, so stop it with 'docker exec openrosde-rover-test-1 kill -INT -- -$(cut -d ' ' -f 5 "/proc/${OPENROSDE_TEST_LAUNCH_ID}/stat")' first. openrosde-rover-test" \
  "${OPENROSDE_TEST_EXIT_CODE} ${OPENROSDE_TEST_OUTPUT} $(tmux list-sessions -F '#{session_name}')"
OPENROSDE_TEST_LOST_ERROR="${OPENROSDE_TEST_OUTPUT}"
openrosde-test-run bash ./openrosde stop robot.2 --project test
openrosde-test-check "says so to a stop of its pane too" "1 ${OPENROSDE_TEST_LOST_ERROR}" "${OPENROSDE_TEST_EXIT_CODE} ${OPENROSDE_TEST_OUTPUT}"
openrosde-test-run bash ./openrosde stop rover_launch:rover_moveit_default.launch --project test
openrosde-test-check "says so to its name with the package too" "1 ${OPENROSDE_TEST_LOST_ERROR}" "${OPENROSDE_TEST_EXIT_CODE} ${OPENROSDE_TEST_OUTPUT}"
tmux send-keys -t "=openrosde-rover-test:0" Q
openrosde-test-wait-for-text "Type 'yes'" tmux capture-pane -p -t "=openrosde-rover-test:0" > /dev/null
tmux send-keys -t "=openrosde-rover-test:0" yes Enter
openrosde-test-check-contains "keeps the dashboard with the reason when the key 'Q' cannot close the session" "The launch file 'rover_moveit_default.launch' runs on without its pane" "$(openrosde-test-wait-for-text "runs on without its pane" tmux capture-pane -p -t "=openrosde-rover-test:0")"
tmux set-option -p -t "${OPENROSDE_TEST_LOST_ID}" @openrosde-pane robot.2
openrosde-test-wait-for-text "! Degraded" tmux capture-pane -p -t "=openrosde-rover-test:0" > /dev/null
tmux send-keys -t "=openrosde-rover-test:0" j j
openrosde-test-wait-for-text ">             1.3" tmux capture-pane -p -t "=openrosde-rover-test:0" > /dev/null
tmux set-option -p -u -t "${OPENROSDE_TEST_LOST_ID}" @openrosde-pane
command -p sleep 2
openrosde-test-check "keeps the selected pane when one before it goes" "> 1.3" "$(tmux capture-pane -p -t "=openrosde-rover-test:0" | grep -oE '^> +[0-9.]+' | tr -s ' ')"
tmux set-option -p -t "${OPENROSDE_TEST_LOST_ID}" @openrosde-pane robot.2
openrosde-test-wait-for-text "! Degraded" tmux capture-pane -p -t "=openrosde-rover-test:0" > /dev/null
tmux send-keys -t "=openrosde-rover-test:0" k k

# Take a state file without all of its facts for none, rather than fail or start.
OPENROSDE_TEST_STATE_FILE="${OPENROSDE_TEST_ROOT_DIR}/.openrosde/sessions/openrosde-rover-test/panes/tools.1.json"
cp "${OPENROSDE_TEST_STATE_FILE}" "${OPENROSDE_TEST_WORK_DIR}/tools.1.json"
for OPENROSDE_TEST_STATE_TEXT in '{"state": "waiting"}' '[1]' '{'; do
  echo "${OPENROSDE_TEST_STATE_TEXT}" > "${OPENROSDE_TEST_STATE_FILE}"
  openrosde-test-run bash ./openrosde start tools.1 --project test
  openrosde-test-check "starts nothing in a pane whose state file reads '${OPENROSDE_TEST_STATE_TEXT}'" "1 Error: Pane 2.1 is starting, so it cannot start." "${OPENROSDE_TEST_EXIT_CODE} ${OPENROSDE_TEST_OUTPUT}"
done

# Wait for a pane that has just opened, rather than refuse to start its launch file.
(command -p sleep 2; cp "${OPENROSDE_TEST_WORK_DIR}/tools.1.json" "${OPENROSDE_TEST_STATE_FILE}") &
openrosde-test-run bash ./openrosde start tools.1 --project test
openrosde-test-check "waits for the prompt of a pane that has just opened" "0 Pane 2.1 is running as local." "${OPENROSDE_TEST_EXIT_CODE} ${OPENROSDE_TEST_OUTPUT}"
openrosde-test-run bash ./openrosde stop tools.1 --project test
cp "${OPENROSDE_TEST_WORK_DIR}/tools.1.json" "${OPENROSDE_TEST_STATE_FILE}"

################################################################################

# Check the dashboard as text, in the size of a small terminal.
openrosde-test-run bash ./openrosde dashboard --once --size 80x23 --project test
openrosde-test-check "fits the dashboard in 80 columns by 23 lines" "23 lines, 80 columns at most" "$(echo "${OPENROSDE_TEST_OUTPUT}" | wc -l) lines, $(echo "${OPENROSDE_TEST_OUTPUT}" | wc -L) columns at most"
openrosde-test-check "draws a line per pane, with a mark and a word for its state" \
  "$(printf '%s\n' "  1.1   ✓ Finished" "  1.2   ! Degraded" "  1.3   ✗ Failed" "  2.1   ◌ Waiting")" \
  "$(echo "${OPENROSDE_TEST_OUTPUT}" | grep -oE '^  [0-9]\.[0-9] +. [A-Z][a-z]+' | head -n 4)"
openrosde-test-run env LC_ALL=C bash ./openrosde dashboard --once --project test
openrosde-test-check "draws the dashboard in ASCII in a terminal without UTF-8" "0" "$(echo "${OPENROSDE_TEST_OUTPUT}" | LC_ALL=C grep -c '[^ -~]')"

openrosde-test-run bash ./openrosde dashboard --once --size 120x40 --project test
openrosde-test-check "keeps the panes of one window together, with an empty line before those of the next one, where all of them fit" \
  "$(printf '%s\n' "              1.3" "" "  2 Tools     2.1")" \
  "$(echo "${OPENROSDE_TEST_OUTPUT}" | grep -A 2 '^ *1\.3 ' | cut -c 1-17)"
openrosde-test-check "draws the logo beside the facts in a large terminal" "▗▟██████▙    Robot      rover / default-gazebo" "$(echo "${OPENROSDE_TEST_OUTPUT}" | grep -o '▗▟██████▙ .*gazebo')"
openrosde-test-check "keeps the text off the edge of the terminal, with an empty line above it where there is room" \
  "0 texts at the edge, the first line empty" \
  "$(echo "${OPENROSDE_TEST_OUTPUT}" | grep -c '^[A-Za-z!]') texts at the edge, the first line $(echo "${OPENROSDE_TEST_OUTPUT}" | head -n 1 | grep -q . || echo empty)"
openrosde-test-run bash ./openrosde dashboard --once --size 80x40 --project test
openrosde-test-check "leaves the logo out of a narrow terminal, and names the setup beside OpenRoSDE" "0 lines of the logo, OpenRoSDE  rover / default-gazebo" \
  "$(echo "${OPENROSDE_TEST_OUTPUT}" | grep -c '█') lines of the logo, $(echo "${OPENROSDE_TEST_OUTPUT}" | grep -o 'OpenRoSDE .*gazebo')"
openrosde-test-check "marks the selected launch file in the purple accent, like the current pane and tab" \
  "$(printf '\e[1;38;5;255;48;5;61m> 1.1')" \
  "$(PYTHONPATH="${OPENROSDE_TEST_ROOT_DIR}/cli" python3 -B -c "from openrosde_cli.dashboard import Style, describe_pane; print(describe_pane({'pane': 'robot.1', 'number': '1.1', 'kind': 'launch', 'state': 'waiting', 'file': 'rover.launch', 'mode': None}, Style(256, True), 60, True))" | cut -d ' ' -f 1,2)"

# Check what the dashboard of the window 0 draws in the tabs, the title bars, and the status bar.
openrosde-test-check "marks a tab with the worst state of its panes" " ✗" "$(openrosde-test-wait-for-text "✗" tmux show-options -w -v -t "=openrosde-rover-test:robot" @openrosde-mark)"
openrosde-test-check "titles a pane with its state" "! Degraded, local fg=colour215" "$(openrosde-test-wait-for-text "Degraded" tmux show-options -p -v -t "=openrosde-rover-test:robot.2" @openrosde-state) $(tmux show-options -p -v -t "=openrosde-rover-test:robot.2" @openrosde-state-style)"
openrosde-test-check "sums up the launch files in the status bar" "#[fg=colour71] Running: 1 #[default]#[fg=colour203] Failed: 2 #[default]" "$(openrosde-test-wait-for-text "Running: 1 #[default]#[fg=colour203] Failed: 2" tmux show-options -v -t "=openrosde-rover-test:" @openrosde-summary)"

# Drive the dashboard with the keys of a person.
tmux send-keys -t "=openrosde-rover-test:0" l
openrosde-test-check "starts the selected launch file with the key 'l'" "robot.1 running local" "$(openrosde-test-wait-for-text "robot.1 running" openrosde-test-print-states | grep '^robot.1')"
tmux send-keys -t "=openrosde-rover-test:0" s
openrosde-test-check "stops it with the key 's'" "robot.1 finished local" "$(openrosde-test-wait-for-text "robot.1 finished" openrosde-test-print-states | grep '^robot.1')"
echo "The end of the run before." >> "${OPENROSDE_TEST_ROOT_DIR}/.openrosde/sessions/openrosde-rover-test/logs/robot.1.log"
for _ in 1 2; do
  tmux respawn-pane -k -t "=openrosde-rover-test:robot.1"
  openrosde-test-wait-for-text "robot.1 waiting" openrosde-test-print-states > /dev/null
done
tmux send-keys -t "=openrosde-rover-test:0" l
openrosde-test-wait-for-text "robot.1 running" openrosde-test-print-states > /dev/null
tmux send-keys -t "=openrosde-rover-test:0" s
openrosde-test-check "keeps the log of the run before in a pane that opened again twice" "1" "$(grep -c "The end of the run before." "${OPENROSDE_TEST_ROOT_DIR}/.openrosde/sessions/openrosde-rover-test/logs/robot.1.previous.log")"
openrosde-test-check "stops the first run of a pane that opened again, like the first run before" "robot.1 finished local" "$(openrosde-test-wait-for-text "robot.1 finished" openrosde-test-print-states | grep '^robot.1')"
touch "${OPENROSDE_TEST_WORK_DIR}/silent-launch"
tmux send-keys -t "=openrosde-rover-test:0" l
openrosde-test-wait-for-text "robot.1 running" openrosde-test-print-states > /dev/null
rm "${OPENROSDE_TEST_WORK_DIR}/silent-launch"
tmux send-keys -t "=openrosde-rover-test:0" s
openrosde-test-wait-for-text "Pane 1.1 stops." tmux capture-pane -p -t "=openrosde-rover-test:0" > /dev/null
tmux send-keys -t "=openrosde-rover-test:0" s
openrosde-test-check-contains "asks before a second Ctrl+C for a launch file that hangs after the first one without a line" "Type 'yes' to press Ctrl+C once more" "$(openrosde-test-wait-for-text "once more" tmux capture-pane -p -t "=openrosde-rover-test:0")"
tmux send-keys -t "=openrosde-rover-test:0" yes Enter
openrosde-test-check "stops it with the second one" "robot.1 finished local" "$(openrosde-test-wait-for-text "robot.1 finished" openrosde-test-print-states | grep '^robot.1')"
touch "${OPENROSDE_TEST_WORK_DIR}/silent-launch"
tmux send-keys -t "=openrosde-rover-test:0" l
openrosde-test-wait-for-text "robot.1 running" openrosde-test-print-states > /dev/null
rm "${OPENROSDE_TEST_WORK_DIR}/silent-launch"
openrosde-test-run timeout -s INT 2 bash ./openrosde stop robot.1 --project test
openrosde-test-check "says what may still run when a person interrupts the stop" "Error: 'openrosde stop' was interrupted, so what it started or stopped may still run, which 'openrosde status' shows." "$(echo "${OPENROSDE_TEST_OUTPUT}" | sed '/^$/d')"
openrosde-test-check "shows a launch file that hangs after Ctrl+C as stopping" "robot.1 stopping local" "$(openrosde-test-print-states | grep '^robot.1')"
tmux send-keys -t "=openrosde-rover-test:robot.1" C-c
openrosde-test-wait-for-text "robot.1 finished" openrosde-test-print-states > /dev/null
tmux send-keys -t "=openrosde-rover-test:0" r
openrosde-test-check-contains "asks for a person before a start as remote" "Type 'yes' if a person is beside the robot now" "$(openrosde-test-wait-for-text "Type 'yes'" tmux capture-pane -p -t "=openrosde-rover-test:0")"
openrosde-test-check-contains "says why it asks" "Pane 1.1 can reach a real robot as remote." "$(tmux capture-pane -p -t "=openrosde-rover-test:0")"
tmux send-keys -t "=openrosde-rover-test:0" y Enter
openrosde-test-check-contains "starts nothing without the whole word" "Pane 1.1 stays as it is." "$(openrosde-test-wait-for-text "stays as it is" tmux capture-pane -p -t "=openrosde-rover-test:0")"
openrosde-test-check "keeps the launch file at its prompt" "robot.1 finished local" "$(openrosde-test-print-states | grep '^robot.1')"
tmux send-keys -t "=openrosde-rover-test:0" q
openrosde-test-check "removes what it drew when it ends" "" "$(command -p sleep 1; tmux show-options -q -t "=openrosde-rover-test:" @openrosde-summary; tmux show-options -q -w -t "=openrosde-rover-test:robot" @openrosde-mark; tmux list-windows -t "=openrosde-rover-test" -F '#{window_index}' | grep -x 0)"

################################################################################

# Close the session, then check that the layout of the real robot starts nothing without a person, nor does a simulation beside it.
openrosde-test-run bash ./openrosde close --project test --json
openrosde-test-check "stops every launch file and closes the session" "0 robot.2" "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-json "*answer['data']['stopped']")"
openrosde-test-check "leaves no session" "" "$(tmux list-sessions 2>/dev/null)"
openrosde-test-run bash ./openrosde run --detach --project robot --layout default-realworld
openrosde-test-run bash ./openrosde run --detach --project test
openrosde-test-wait-for-text "user.1 waiting" openrosde-test-print-states > /dev/null
openrosde-test-run bash ./openrosde start robot.1 --project robot
openrosde-test-check "refuses a start in the layout of the real robot without a person, and starts nothing" "5 0" "${OPENROSDE_TEST_EXIT_CODE} $(grep -c '^roslaunch ' "${OPENROSDE_TEST_COMMAND_LOG}")"
openrosde-test-run bash ./openrosde start robot.1 --project test
openrosde-test-check "refuses a start in a simulation while a session of the real robot is open on this machine, and starts nothing" "5 0" "${OPENROSDE_TEST_EXIT_CODE} $(grep -c '^roslaunch ' "${OPENROSDE_TEST_COMMAND_LOG}")"
openrosde-test-check-contains "says 'REAL ROBOT' in the dashboard" "REAL ROBOT" "$(cd "${OPENROSDE_TEST_ROOT_DIR}" && bash ./openrosde dashboard --once --project robot | head -n 1)"
openrosde-test-run bash ./openrosde close --project robot

# Refuse a start beside a launch file that a person started as remote in the simulation of another session.
openrosde-test-run bash ./openrosde run --detach --project second --layout default-gazebo
openrosde-test-wait-for-text "user.1 waiting" openrosde-test-print-states second > /dev/null
tmux send-keys -t "=openrosde-rover-second:robot.1" r
openrosde-test-check "starts as remote with the key 'r' in the simulation of another session" "robot.1 running remote" "$(openrosde-test-wait-for-text "robot.1 running" openrosde-test-print-states second | grep '^robot.1')"
openrosde-test-run bash ./openrosde start robot.1 --project test
openrosde-test-check "refuses a start in a simulation beside it" "5 Error: Pane 1.1 is a simulation, but another session on this machine may drive a real robot, so only a person beside the robot may start it." "${OPENROSDE_TEST_EXIT_CODE} $(echo "${OPENROSDE_TEST_OUTPUT}" | grep '^Error')"
openrosde-test-run bash ./openrosde close --project second
openrosde-test-run bash ./openrosde start robot.1 --project test
openrosde-test-check "starts there once the other session is closed" "0 Pane 1.1 is running as local." "${OPENROSDE_TEST_EXIT_CODE} ${OPENROSDE_TEST_OUTPUT}"
openrosde-test-run bash ./openrosde close --project test

# Name a launch file that runs on in the container after 'tmux kill-session', without a session and in a new one, whose panes write their own states over the one of before.
head -n 1 /proc/self/cgroup > "${OPENROSDE_TEST_WORK_DIR}/container-id"
mkfifo "${OPENROSDE_TEST_WORK_DIR}/lost-keys"
exec 6<> "${OPENROSDE_TEST_WORK_DIR}/lost-keys"
OPENROSDE_PANE_STATE_FILE="${OPENROSDE_TEST_WORK_DIR}/lost.json" setsid bash -c "source ${HOME}/.bashrc; source ${OPENROSDE_TEST_ROOT_DIR}/docker/openrosde-base/scripts/run-ros-launch-repeatedly.bash rover_launch:rover_bringup_default_gazebo.launch gui:=false" <&6 > /dev/null 2>&1 &
OPENROSDE_TEST_SCRIPT_ID=$!
printf l >&6
command -p sleep 1
OPENROSDE_TEST_LOST_ERROR="1 Error: The launch file 'rover_bringup_default_gazebo.launch' runs on without its pane, so stop it with 'docker exec openrosde-rover-test-1 kill -INT -- -$(cut -d ' ' -f 5 "/proc/${OPENROSDE_TEST_SCRIPT_ID}/stat")' first."
openrosde-test-run bash ./openrosde close --project test
openrosde-test-check "names a launch file that runs on without a session" "${OPENROSDE_TEST_LOST_ERROR}" "${OPENROSDE_TEST_EXIT_CODE} ${OPENROSDE_TEST_OUTPUT}"
openrosde-test-check-contains "warns about it in the dashboard without a session" "A launch file runs outside the sessions" "$(cd "${OPENROSDE_TEST_ROOT_DIR}" && bash ./openrosde dashboard --once --project test)"
openrosde-test-run bash ./openrosde run --detach --project test
openrosde-test-wait-for-text "user.1 waiting" openrosde-test-print-states > /dev/null
for OPENROSDE_TEST_COMMAND in "stop robot.1" close; do
  openrosde-test-run bash ./openrosde ${OPENROSDE_TEST_COMMAND} --project test
  openrosde-test-check "names it to 'openrosde ${OPENROSDE_TEST_COMMAND}' in a new session" "${OPENROSDE_TEST_LOST_ERROR}" "${OPENROSDE_TEST_EXIT_CODE} ${OPENROSDE_TEST_OUTPUT}"
done
kill -9 -- "-$(cut -d ' ' -f 5 "/proc/${OPENROSDE_TEST_SCRIPT_ID}/stat")"
exec 6>&-
rm "${OPENROSDE_TEST_WORK_DIR}/container-id"
command -p sleep 0.5
openrosde-test-run bash ./openrosde close --project test
openrosde-test-check "closes the session once it has ended" "0" "${OPENROSDE_TEST_EXIT_CODE}"

# Leave a launch file in the terminal of a person alone, which is no pane of a session.
head -n 1 /proc/self/cgroup > "${OPENROSDE_TEST_WORK_DIR}/container-id"
exec 6<> "${OPENROSDE_TEST_WORK_DIR}/lost-keys"
setsid bash -c "source ${HOME}/.bashrc; source ${OPENROSDE_TEST_ROOT_DIR}/docker/openrosde-base/scripts/run-ros-launch-repeatedly.bash rover_launch:rover_moveit_default.launch" <&6 > /dev/null 2>&1 &
OPENROSDE_TEST_SCRIPT_ID=$!
printf l >&6
command -p sleep 1
openrosde-test-run bash ./openrosde close --project test
OPENROSDE_TEST_LAUNCH_ID="$(cd "${OPENROSDE_TEST_ROOT_DIR}" && bash ./openrosde status --project test --json | python3 -c "import json, sys; print(*json.load(sys.stdin)['data']['outside_launches'])")"
openrosde-test-check-contains "sees that launch file" "rover_moveit_default.launch" "$(tr '\0' ' ' 2> /dev/null < "/proc/${OPENROSDE_TEST_LAUNCH_ID}/cmdline")"
openrosde-test-check "says that there is nothing to close beside a launch file in the terminal of a person" "0 No session runs for the project 'test', so nothing was closed." "${OPENROSDE_TEST_EXIT_CODE} ${OPENROSDE_TEST_OUTPUT}"
openrosde-test-run bash ./openrosde run --detach --project test
openrosde-test-wait-for-text "user.1 waiting" openrosde-test-print-states > /dev/null
openrosde-test-run bash ./openrosde stop robot.2 --project test
openrosde-test-check "stops nothing in the pane of the same launch file" "0 Pane 1.2 is waiting." "${OPENROSDE_TEST_EXIT_CODE} ${OPENROSDE_TEST_OUTPUT}"
openrosde-test-run bash ./openrosde close --project test
openrosde-test-check "closes the session beside it, and lets it run" "0 ${OPENROSDE_TEST_LAUNCH_ID}" \
  "${OPENROSDE_TEST_EXIT_CODE} $(cd "${OPENROSDE_TEST_ROOT_DIR}" && bash ./openrosde status --project test --json | python3 -c "import json, sys; print(*json.load(sys.stdin)['data']['outside_launches'])")"
kill -9 -- "-$(cut -d ' ' -f 5 "/proc/${OPENROSDE_TEST_SCRIPT_ID}/stat")"
exec 6>&-
rm "${OPENROSDE_TEST_WORK_DIR}/container-id"
command -p sleep 0.5

# Lose the selected pane a moment before a key, and start a launch file whose required node dies at once.
openrosde-test-run bash ./openrosde run --detach --project test
openrosde-test-wait-for-text "user.1 waiting" openrosde-test-print-states > /dev/null
openrosde-test-wait-for-text "> 1 Robot     1.1" tmux capture-pane -p -t "=openrosde-rover-test:0" > /dev/null
tmux send-keys -t "=openrosde-rover-test:0" j
openrosde-test-wait-for-text ">             1.2" tmux capture-pane -p -t "=openrosde-rover-test:0" > /dev/null
tmux kill-pane -t "$(tmux list-panes -s -t "=openrosde-rover-test" -F '#{pane_id} #{@openrosde-pane}' | sed -n 's/ robot.2$//p')"
openrosde-test-wait-for-text ">             1.3" tmux capture-pane -p -t "=openrosde-rover-test:0" > /dev/null
tmux send-keys -t "=openrosde-rover-test:0" l
openrosde-test-check-contains "says that the selected pane is gone" "The selected pane is gone, so nothing was done." "$(openrosde-test-wait-for-text "is gone" tmux capture-pane -p -t "=openrosde-rover-test:0")"
openrosde-test-check "starts nothing in the pane that took its place" "robot.3 waiting None" "$(openrosde-test-print-states | grep '^robot.3')"
touch "${OPENROSDE_TEST_WORK_DIR}/dying-launch"
openrosde-test-run bash ./openrosde start robot.3 --project test
openrosde-test-check "says that a launch file whose required node dies at once has failed" "1 Error: Pane 1.3 started and failed at once, and 'openrosde logs 1.3' shows why." "${OPENROSDE_TEST_EXIT_CODE} ${OPENROSDE_TEST_OUTPUT}"
rm "${OPENROSDE_TEST_WORK_DIR}/dying-launch"
openrosde-test-run bash ./openrosde close --project test

# Interrupt a run between the start of its session and its last pane, which leaves no session that a later run would take for a whole one.
(cd "${OPENROSDE_TEST_ROOT_DIR}" && exec bash ./RUN-TMUX-SESSION.bash test default-gazebo --detach) > /dev/null 2>&1 &
OPENROSDE_TEST_RUN_ID=$!
while kill -0 "${OPENROSDE_TEST_RUN_ID}" 2> /dev/null && ! tmux has-session -t "=openrosde-rover-test" 2> /dev/null; do command -p sleep 0.02; done
command -p sleep 0.1
kill -TERM "${OPENROSDE_TEST_RUN_ID}"
OPENROSDE_TEST_EXIT_CODE=0
wait "${OPENROSDE_TEST_RUN_ID}" 2> /dev/null || OPENROSDE_TEST_EXIT_CODE=$?
openrosde-test-check "leaves no session when a run is interrupted" "130 0" "${OPENROSDE_TEST_EXIT_CODE} $(tmux list-sessions 2> /dev/null | grep -c .)"

# Name what Docker Compose says when the container does not start, since the answer in JSON is all that a program reads.
touch "${OPENROSDE_TEST_WORK_DIR}/failing-container"
openrosde-test-run bash -c "bash ./openrosde run --project test --json 2> /dev/null"
rm "${OPENROSDE_TEST_WORK_DIR}/failing-container"
openrosde-test-check "says in JSON why the container did not start" "1 Error: The 'tmux' session does not open, since its container did not start. The output before it says: Error response from daemon: could not select device driver Error: The container 'openrosde-rover-test-1' did not start, and Docker Compose ended with the exit code 1." "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-json "answer['error']['message']")"

# Open the simulation and the real robot at the same time, while the container starts slowly, and check that one session opens, with the panes of its own layout alone.
touch "${OPENROSDE_TEST_WORK_DIR}/slow-container"
openrosde-test-run bash -c "bash ./openrosde run --detach --project test --layout default-gazebo > /dev/null 2>&1 & bash ./openrosde run --detach --project test --layout default-realworld > /dev/null 2>&1; echo \$?; wait \$!; echo \$?"
rm "${OPENROSDE_TEST_WORK_DIR}/slow-container"
openrosde-test-check "opens one session out of two runs at the same time" "0 1" "$(echo "${OPENROSDE_TEST_OUTPUT}" | sort | paste -s -d ' ' -)"
OPENROSDE_TEST_SESSION_LAYOUT="$(tmux show-options -v -t "=openrosde-rover-test:" @openrosde-layout)"
openrosde-test-check "gives it the panes of its own layout alone" "rover_launch:rover_bringup_${OPENROSDE_TEST_SESSION_LAYOUT/-/_}.launch" "$(tmux list-panes -s -t "=openrosde-rover-test" -F '#{@openrosde-launch}' | grep bringup | cut -d' ' -f1)"
openrosde-test-run bash ./openrosde close --project test

################################################################################

# Check that a platform without Gazebo opens the simulation that it names by default, where a launch file starts without a person.
openrosde-test-write-file extensions/openrosde-platform-rover/tmux/rover.panes \
  "default-simulation robot  rover_launch:rover_bringup_default_simulation.launch" \
  "default-realworld  robot  rover_launch:rover_bringup_default_realworld.launch"
openrosde-test-run bash ./openrosde list launches
openrosde-test-check "lists the simulation of a platform without Gazebo by default" "1.1   rover_launch:rover_bringup_default_simulation.launch" "$(echo "${OPENROSDE_TEST_OUTPUT}" | head -n 1)"
openrosde-test-run bash ./openrosde run --detach --project test
openrosde-test-check "opens it by default" "default-simulation" "$(tmux show-options -v -t "=openrosde-rover-test:" @openrosde-layout)"
openrosde-test-wait-for-text "user.1 waiting" openrosde-test-print-states > /dev/null
openrosde-test-run bash ./openrosde start robot.1 --project test
openrosde-test-check "starts a launch file of a stand-in without a person" "0 Pane 1.1 is running as local." "${OPENROSDE_TEST_EXIT_CODE} ${OPENROSDE_TEST_OUTPUT}"

# Check the session in a terminal of 80 columns, which another 'tmux' server gives, where every tab, the state of a pane, and the end of a warning stay visible.
tmux -L outer -f /dev/null new-session -d -x 80 -y 24 "env -u TMUX tmux -u attach-session -t '=openrosde-rover-test:0'"
openrosde-test-check "shows every tab and the sum of the launch files in 80 columns" "Dashboard Robot Tools User Host Running: 1" \
  "$(openrosde-test-wait-for-text "Running: 1" tmux -L outer capture-pane -p | tail -n 1 | grep -oE 'Dashboard|Robot|Tools|User|Host|Running: 1|Help' | paste -s -d ' ' -)"
openrosde-test-check-contains "shows the whole line of the keys in 80 columns" "? Help" "$(openrosde-test-wait-for-text "? Help" bash -c "tmux -L outer capture-pane -p | tail -n 2")"
tmux select-window -t "=openrosde-rover-test:tools"
openrosde-test-check-contains "shows the state of a pane before its launch file" "2.2  ◌ Waiting" "$(openrosde-test-wait-for-text "2.2  ◌ Waiting" tmux -L outer capture-pane -p)"
tmux -L outer kill-server
bash "${OPENROSDE_TEST_STUB_DIR}/roslaunch" openrosde_launch rosbridge_server_default.launch > /dev/null 2>&1 &
OPENROSDE_TEST_LAUNCH_ID=$!
command -p sleep 0.5
openrosde-test-check-contains "names the process at the end of a long warning in 80 columns" "process ${OPENROSDE_TEST_LAUNCH_ID}." "$(cd "${OPENROSDE_TEST_ROOT_DIR}" && bash ./openrosde dashboard --once --project test)"
kill -9 "${OPENROSDE_TEST_LAUNCH_ID}"
wait "${OPENROSDE_TEST_LAUNCH_ID}" 2> /dev/null
openrosde-test-run bash ./openrosde close --project test

# Check that neither the launch file of a real robot in the layout of a simulation starts without a person, nor any launch file of a platform whose panes name no layout.
openrosde-test-write-file extensions/openrosde-platform-rover/tmux/rover.panes "default-gazebo  robot  rover_launch:rover_bringup_default_realworld.launch"
openrosde-test-run bash ./openrosde run --detach --project test
openrosde-test-wait-for-text "user.1 waiting" openrosde-test-print-states > /dev/null
openrosde-test-run bash ./openrosde start robot.1 --project test
openrosde-test-check "refuses the launch file of a real robot in the layout of a simulation" "5 0" "${OPENROSDE_TEST_EXIT_CODE} $(grep -c '^roslaunch ' "${OPENROSDE_TEST_COMMAND_LOG}")"
openrosde-test-run bash ./openrosde close --project test
openrosde-test-write-file extensions/openrosde-platform-rover/tmux/rover.panes "*  robot  rover_launch:rover_bringup.launch"
openrosde-test-run bash ./openrosde list layouts --json
openrosde-test-check "names the one layout of a platform that names none, as no simulation" "['default'] []" "$(openrosde-test-print-json "answer['data']['layouts'], answer['data']['simulation_layouts']" | sed -e 's/^(//' -e 's/)$//' -e 's/\], /] /')"
openrosde-test-run bash ./openrosde run --detach --project test --layout default-gazebo
openrosde-test-check "refuses a simulation that the platform does not name" "1" "${OPENROSDE_TEST_EXIT_CODE}"
openrosde-test-run bash ./openrosde run --detach --project test
openrosde-test-wait-for-text "user.1 waiting" openrosde-test-print-states > /dev/null
openrosde-test-run bash ./openrosde start robot.1 --project test
openrosde-test-check "opens its one layout, and starts nothing there without a person" "default 5 0" "$(tmux show-options -v -t "=openrosde-rover-test:" @openrosde-layout) ${OPENROSDE_TEST_EXIT_CODE} $(grep -c '^roslaunch ' "${OPENROSDE_TEST_COMMAND_LOG}")"

# Check that the scripts and the command take the same layouts for a simulation, and that no other name passes for one.
OPENROSDE_TEST_LAYOUT_NAMES="default-gazebo lab-gazebo default-mujoco default-simulation default-realworld gazebo simulation default-gazebo-realworld default-simulations default_simulation lab-demo"
openrosde-test-check "takes only the layouts named after a simulator for a simulation, in the scripts" \
  "default-gazebo lab-gazebo default-mujoco default-simulation" \
  "$(source "${OPENROSDE_TEST_ROOT_DIR}/scripts/load-session-panes.bash"; for OPENROSDE_TEST_LAYOUT_NAME in ${OPENROSDE_TEST_LAYOUT_NAMES}; do openrosde-is-simulation-layout "${OPENROSDE_TEST_LAYOUT_NAME}" && echo "${OPENROSDE_TEST_LAYOUT_NAME}"; done | paste -s -d ' ' -)"
openrosde-test-check "takes the same layouts for a simulation in the command" \
  "default-gazebo lab-gazebo default-mujoco default-simulation" \
  "$(PYTHONPATH="${OPENROSDE_TEST_ROOT_DIR}/cli" python3 -c "import sys; from openrosde_cli.state import is_simulation; print(*filter(is_simulation, sys.argv[1:]))" ${OPENROSDE_TEST_LAYOUT_NAMES})"

################################################################################

# Check that the doctor names an extension that is not cloned, and one whose layer the image lacks since it was added after the build.
openrosde-test-create-extension openrosde-device-lamp
openrosde-test-write-file extensions/openrosde-device-lamp/docker/lamp-devel/Dockerfile "FROM scratch"
echo 'OPENROSDE_ROBOT_EXTENSIONS="openrosde-device-lamp openrosde-device-absent"' >> "${OPENROSDE_TEST_ROOT_DIR}/.env.custom"
openrosde-test-run bash -c "bash ./openrosde doctor --project test --json 2> /dev/null"
openrosde-test-check "names an extension that is not cloned, with the command that clones it" "4 ok error bash ./SWITCH-ROBOT-SETUP.bash rover" \
  "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-json "' '.join([check['state'] for check in answer['data']['checks'] if check['name'] == 'extension'] + [check['fix'] for check in answer['data']['checks'] if check['name'] == 'extension' and check['fix']])")"
openrosde-test-check "finds the layer of an extension in the image" "ok" "$(openrosde-test-print-json "[check['state'] for check in answer['data']['checks'] if check['name'] == 'extension_image'][0]")"
touch "${OPENROSDE_TEST_COMMAND_LOG%/*}/old-image"
openrosde-test-run bash -c "bash ./openrosde doctor --project test --json 2> /dev/null"
openrosde-test-check "names an extension whose layer the image lacks" "warning bash ./BUILD-DOCKER-IMAGE.bash" "$(openrosde-test-print-json "[check['state'] + ' ' + check['fix'] for check in answer['data']['checks'] if check['name'] == 'extension_image'][0]")"

# Check that the doctor asks for the tool that looks up a host name only when the setup names its robot by one.
OPENROSDE_TEST_HOSTNAME_CHECKS="$(openrosde-test-print-json "[check['name'] for check in answer['data']['checks']].count('avahi-resolve')")"
echo 'OPENROSDE_ROBOT_HOSTNAME=rover.local' >> "${OPENROSDE_TEST_ROOT_DIR}/.env.custom"
openrosde-test-run bash -c "bash ./openrosde doctor --project test --json 2> /dev/null"
openrosde-test-check "asks for 'avahi-resolve' only with a host name of the robot" "0 1" "${OPENROSDE_TEST_HOSTNAME_CHECKS} $(openrosde-test-print-json "[check['name'] for check in answer['data']['checks']].count('avahi-resolve')")"

################################################################################

# Check that the end of a session ends its idle shells in the container alone, and leaves a shell that runs a program or a script that waits, or that belongs to another session.
mkfifo "${OPENROSDE_TEST_WORK_DIR}/keys"
exec 7<> "${OPENROSDE_TEST_WORK_DIR}/keys"
OPENROSDE_PANE_SESSION=openrosde-rover-test bash -i <&7 > /dev/null 2>&1 &
OPENROSDE_TEST_IDLE_ID=$!
OPENROSDE_PANE_SESSION=openrosde-rover-test bash -c "read; true" <&7 2> /dev/null &
OPENROSDE_TEST_SCRIPT_ID=$!
OPENROSDE_PANE_SESSION=openrosde-rover-test bash -c "command -p sleep 30; true" 2> /dev/null &
OPENROSDE_TEST_BUSY_ID=$!
OPENROSDE_PANE_SESSION=openrosde-rover-other bash -i <&7 > /dev/null 2>&1 &
OPENROSDE_TEST_OTHER_ID=$!
command -p sleep 0.5
openrosde-test-run bash ./docker/openrosde-base/scripts/end-session-shells.bash openrosde-rover-test
command -p sleep 0.5
openrosde-test-check "ends the idle shells of a closed session alone" "0 script busy other" \
  "${OPENROSDE_TEST_EXIT_CODE}$(kill -0 "${OPENROSDE_TEST_IDLE_ID}" 2> /dev/null && echo " idle")$(kill -0 "${OPENROSDE_TEST_SCRIPT_ID}" 2> /dev/null && echo " script")$(kill -0 "${OPENROSDE_TEST_BUSY_ID}" 2> /dev/null && echo " busy")$(kill -0 "${OPENROSDE_TEST_OTHER_ID}" 2> /dev/null && echo " other")"
kill -9 "${OPENROSDE_TEST_SCRIPT_ID}" "${OPENROSDE_TEST_BUSY_ID}" "${OPENROSDE_TEST_OTHER_ID}" 2> /dev/null

# Check that a script that 'tmux kill-session' left behind does not overwrite the state that the script of a new session wrote in the same file.
OPENROSDE_TEST_STATE_FILE="${OPENROSDE_TEST_WORK_DIR}/left/panes/robot.1.json"
mkdir -p "${OPENROSDE_TEST_STATE_FILE%/*}"
OPENROSDE_PANE_STATE_FILE="${OPENROSDE_TEST_STATE_FILE}" bash -c "source '${HOME}/.bashrc'; source '${OPENROSDE_TEST_ROOT_DIR}/docker/openrosde-base/scripts/run-ros-launch-repeatedly.bash' rover_launch:rover_bringup_default_gazebo.launch" <&7 > "${OPENROSDE_TEST_WORK_DIR}/left/output" 2>&1 &
OPENROSDE_TEST_SCRIPT_ID=$!
printf l >&7
openrosde-test-check "writes the state of its launch file" '"state": "running"' "$(openrosde-test-wait-for-text '"state": "running"' cat "${OPENROSDE_TEST_STATE_FILE}" | grep -o '"state": "[a-z]*"')"
OPENROSDE_TEST_LAUNCH_ID="$(cat "/proc/${OPENROSDE_TEST_SCRIPT_ID}/task/${OPENROSDE_TEST_SCRIPT_ID}/children")"
echo '{"state": "running", "process_id": 1, "process_start": 1}' > "${OPENROSDE_TEST_STATE_FILE}"
kill -9 ${OPENROSDE_TEST_LAUNCH_ID}
openrosde-test-wait-for-text "Ended with the exit code 137" cat "${OPENROSDE_TEST_WORK_DIR}/left/output" > /dev/null
command -p sleep 0.5
openrosde-test-check "leaves that file to the script of a new session once its launch file has ended" '1 {"state": "running", "process_id": 1, "process_start": 1}' "$(grep -c '^ Ended with' "${OPENROSDE_TEST_WORK_DIR}/left/output") $(cat "${OPENROSDE_TEST_STATE_FILE}")"
kill -9 "${OPENROSDE_TEST_SCRIPT_ID}" 2> /dev/null
exec 7>&-

# Check that the server of Gazebo on ROS 2, which outlives its launch file, counts as a simulator that is left.
openrosde-test-check "knows the servers of Gazebo by their command lines" "True True True False" \
  "$(PYTHONPATH="${OPENROSDE_TEST_ROOT_DIR}/cli" python3 -c "from openrosde_cli.state import SIMULATOR_PATTERN; print(*(bool(SIMULATOR_PATTERN.search(line)) for line in ('/opt/ros/lyrical/opt/gz_sim_vendor/libexec/gz/sim/gz-sim-main -s -r empty.sdf', 'gzserver world', 'ruby /usr/bin/gz sim -s', 'vim gz-sim-main.md')))")"

################################################################################

# Stop the 'tmux' server of the suite with its panes, remove the scratch copy, and report the result.
tmux kill-server > /dev/null 2>&1
command -p sleep 1
openrosde-test-remove-copy
openrosde-test-finish-suite
