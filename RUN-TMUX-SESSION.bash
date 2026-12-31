#!/bin/bash

# This script runs multiple terminals in a 'tmux' session, with one window per group of panes that the platform, the active extensions, the setup, and the core declare.
# Each part declares its panes in 'tmux/<name>.panes', one per line: '<layouts> <window> <launch-file> [<arg:=value> ...]'.
# The panes of a setup, 'tmux/<setup>.panes', replace those of its platform, 'tmux/<platform>.panes'.
# '<layouts>' is '*' or a comma-separated list of layouts, the word 'shell' opens a shell inside the Docker container, and the word 'host' opens a shell on the Ubuntu development machine.
# Every other pane runs 'RUN-DOCKER-CONTAINER.bash' with its launch file, which waits for a key before it launches anything.
# The windows open as tabs numbered from 1 in the standard order that 'scripts/load-extension-paths.bash' names in 'OPENROSDE_TMUX_STANDARD_WINDOWS', whatever order the pane files declare them in, and a window outside them opens after them with a warning.
# The first pane that enters the container prints the splash of 'scripts/print-tmux-splash.bash' right before its prompt, and the status bar names the session and points to 'openrosde-help', with options of this session alone.
# The window 'dashboard', which holds the number 0, shows the state of every launch file on one screen, and draws it in the title bars of the panes, in the tabs, and in the status bar.
# If the session already runs, the script attaches to it instead of starting a second one.
#
# Usage: bash ./RUN-TMUX-SESSION.bash [docker-project] [session-layout] [--detach]
#
# [docker-project]: Used to name the Docker container and the 'tmux' session, and create multiple instances if needed.
#                   Default value is '$USER'.
# [session-layout]: Used to select the panes of a layout, such as 'default-gazebo' or 'default-realworld'.
#                   Default value is 'default-gazebo', or the simulation that a platform without Gazebo names, such as 'default-simulation'.
# [--detach]:       Opens the session without attaching to it, as the third argument.

################################################################################

# Load the OpenRoSDE environment variables.
source ./scripts/load-openrosde-env.bash "$1"
source ./scripts/load-session-panes.bash

if ! command -v tmux > /dev/null 2>&1; then
  echo "Error: The session needs 'tmux', which 'bash ./SETUP-DEVEL-MACHINE.bash' installs." >&2
  exit 1
fi

################################################################################

# Name the 'tmux' session after the Docker container, so that one session runs per container.
OPENROSDE_TMUX_SESSION_NAME="openrosde-${OPENROSDE_ROBOT_PLATFORM}-${OPENROSDE_DOCKER_PROJECT}"

# Attach to the session if it already runs, or switch to it from inside another 'tmux' session, unless '--detach' is passed as the third argument.
OPENROSDE_TMUX_DETACH_OPTION="$3"
function openrosde-attach-tmux-session () {
  if [ "${OPENROSDE_TMUX_DETACH_OPTION}" = "--detach" ]; then
    echo "The 'tmux' session '${OPENROSDE_TMUX_SESSION_NAME}' runs, and 'bash ./RUN-TMUX-SESSION.bash ${OPENROSDE_DOCKER_PROJECT}' attaches to it."
  elif [ -n "${TMUX}" ]; then
    tmux switch-client -t "=${OPENROSDE_TMUX_SESSION_NAME}"
  else
    tmux attach-session -t "=${OPENROSDE_TMUX_SESSION_NAME}"
  fi
}

# Open the dashboard as the window 0 of the session, unless it runs already, and leave it out on a machine without Python 3, where the rest of the session works the same.
# The command keeps the window open only while the dashboard runs, so a person closes it with 'q' and opens it again by running this script.
# A dashboard that opens again takes the look of its tab from the last window of the session.
function openrosde-open-session-dashboard () {
  local OPENROSDE_WINDOW_OPTION OPENROSDE_WINDOW_OPTION_VALUE
  if tmux list-windows -t "=${OPENROSDE_TMUX_SESSION_NAME}" -F '#{window_index}' | grep -qx 0; then
    return 0
  elif ! command -v python3 > /dev/null 2>&1; then
    echo "Note: The session opens without its dashboard, which needs 'python3' on this machine." >&2
    return 0
  fi
  tmux new-window -d -t "=${OPENROSDE_TMUX_SESSION_NAME}:0" -n dashboard -c "${OPENROSDE_ROOT_DIR}" "bash ./openrosde dashboard --project ${OPENROSDE_DOCKER_PROJECT} --publish"
  tmux set-option -w -t "=${OPENROSDE_TMUX_SESSION_NAME}:0" @openrosde-tab Dashboard > /dev/null
  for OPENROSDE_WINDOW_OPTION in window-status-format window-status-current-format window-status-style window-status-current-style; do
    OPENROSDE_WINDOW_OPTION_VALUE="$(tmux show-options -w -v -t "=${OPENROSDE_TMUX_SESSION_NAME}:$" "${OPENROSDE_WINDOW_OPTION}")"
    if [ -n "${OPENROSDE_WINDOW_OPTION_VALUE}" ]; then
      tmux set-option -w -t "=${OPENROSDE_TMUX_SESSION_NAME}:0" "${OPENROSDE_WINDOW_OPTION}" "${OPENROSDE_WINDOW_OPTION_VALUE}" > /dev/null
    fi
  done
}

if tmux has-session -t "=${OPENROSDE_TMUX_SESSION_NAME}" 2>/dev/null; then
  # Refuse a setup other than the one that the session runs, such as another unit of the same platform, whose launch files would drive another robot than the one selected now.
  OPENROSDE_RUNNING_SESSION_SETUP="$(tmux show-options -v -t "=${OPENROSDE_TMUX_SESSION_NAME}:" @openrosde-setup 2>/dev/null)"
  if [ -n "${OPENROSDE_RUNNING_SESSION_SETUP}" ] && [ "${OPENROSDE_ROBOT_SETUP}" != "${OPENROSDE_RUNNING_SESSION_SETUP}" ]; then
    echo "Error: The 'tmux' session '${OPENROSDE_TMUX_SESSION_NAME}' already runs the setup '${OPENROSDE_RUNNING_SESSION_SETUP}', not '${OPENROSDE_ROBOT_SETUP}'." >&2
    echo "Close it with './openrosde close --project ${OPENROSDE_DOCKER_PROJECT}' first, or select its setup again with 'bash ./SWITCH-ROBOT-SETUP.bash ${OPENROSDE_RUNNING_SESSION_SETUP}'." >&2
    exit 1
  fi
  # Refuse a layout other than the one that the session runs, since attaching would show, for example, the real robot to someone who asked for the simulation.
  OPENROSDE_RUNNING_SESSION_LAYOUT="$(tmux show-options -v -t "=${OPENROSDE_TMUX_SESSION_NAME}:" @openrosde-layout 2>/dev/null)"
  if [ -n "$2" ] && [ -n "${OPENROSDE_RUNNING_SESSION_LAYOUT}" ] && [ "$2" != "${OPENROSDE_RUNNING_SESSION_LAYOUT}" ]; then
    echo "Error: The 'tmux' session '${OPENROSDE_TMUX_SESSION_NAME}' already runs the layout '${OPENROSDE_RUNNING_SESSION_LAYOUT}', not '$2'." >&2
    echo "Attach to it with 'bash ./RUN-TMUX-SESSION.bash ${OPENROSDE_DOCKER_PROJECT}', or close it with './openrosde close --project ${OPENROSDE_DOCKER_PROJECT}' first." >&2
    exit 1
  fi
  echo "Attaching to the running 'tmux' session '${OPENROSDE_TMUX_SESSION_NAME}' (close it with './openrosde close --project ${OPENROSDE_DOCKER_PROJECT}' to start it again)."
  openrosde-open-session-dashboard
  openrosde-attach-tmux-session
  exit 0
fi

################################################################################

# Resolve the session layout (defaults to the simulation of the setup, 'default-gazebo' for most).
OPENROSDE_TMUX_SESSION_LAYOUT=$2
if [ -z "${OPENROSDE_TMUX_SESSION_LAYOUT}" ]; then
  OPENROSDE_TMUX_SESSION_LAYOUT="$(openrosde-print-default-layout)"
fi

# Refuse a layout that no pane file names, such as a misspelled one, which would open only the panes that every layout shares.
OPENROSDE_KNOWN_LAYOUT_NAMES="$(openrosde-list-session-layouts)"
if ! echo "${OPENROSDE_KNOWN_LAYOUT_NAMES}" | grep -qxF -- "${OPENROSDE_TMUX_SESSION_LAYOUT}"; then
  echo "Error: The setup '${OPENROSDE_ROBOT_SETUP}' has no layout '${OPENROSDE_TMUX_SESSION_LAYOUT}'." >&2
  echo "Available layouts:" >&2
  echo "${OPENROSDE_KNOWN_LAYOUT_NAMES}" | sed 's/^/  - /' >&2
  exit 1
fi

################################################################################

# Pre-start the Docker container before creating the session, and stop with the output of the start when it fails, since every pane would fail the same way.
# This avoids race conditions when multiple panes run 'RUN-DOCKER-CONTAINER.bash' simultaneously.
OPENROSDE_CONTAINER_EXIT_CODE=0
OPENROSDE_CONTAINER_OUTPUT="$(OPENROSDE_QUIET=true bash ./RUN-DOCKER-CONTAINER.bash "${OPENROSDE_DOCKER_PROJECT}" --no-exec 2>&1)" || OPENROSDE_CONTAINER_EXIT_CODE=$?
if [ "${OPENROSDE_CONTAINER_EXIT_CODE}" -ne 0 ]; then
  echo "${OPENROSDE_CONTAINER_OUTPUT}" >&2
  echo "Error: The 'tmux' session does not open, since its container did not start." >&2
  exit "${OPENROSDE_CONTAINER_EXIT_CODE}"
fi

################################################################################

# Create the session together with its setup and its layout, which a later run compares with those that it asks for, and number its windows from 1, so that the tabs read from 1.
# 'tmux' gives a name to one session alone, so of two runs at the same time one stops here, rather than add its panes to the session of the other, such as those of a real robot to a simulation.
# The first window only keeps the session open until the panes of the layout are there, and its name holds a space, which no window of a pane file can.
# Leave the settings of this setup out of the environment of the 'tmux' server, which would hand them to every session that it opens later, such as the address of a device to the setup of another robot.
# The session starts at the size of the terminal, so that the first pane prints a help that fits, or large enough for the splits when the terminal is small or missing, and fits the terminal once attached.
read -r OPENROSDE_TERMINAL_LINE_COUNT OPENROSDE_TERMINAL_COLUMN_COUNT < <(stty size 2> /dev/null)
if [ "${OPENROSDE_TERMINAL_COLUMN_COUNT:-0}" -lt 120 ] || [ "${OPENROSDE_TERMINAL_LINE_COUNT:-0}" -lt 40 ]; then
  OPENROSDE_TERMINAL_COLUMN_COUNT=240
  OPENROSDE_TERMINAL_LINE_COUNT=64
fi
OPENROSDE_FIRST_WINDOW_ID="$(
  for OPENROSDE_VARIABLE_NAME in $(compgen -e OPENROSDE_); do export -n "${OPENROSDE_VARIABLE_NAME}"; done
  tmux new-session -d -P -F '#{window_id}' -s "${OPENROSDE_TMUX_SESSION_NAME}" -n "opening session" -c "${OPENROSDE_ROOT_DIR}" -x "${OPENROSDE_TERMINAL_COLUMN_COUNT}" -y "${OPENROSDE_TERMINAL_LINE_COUNT}" cat \; \
    set-option -t "=${OPENROSDE_TMUX_SESSION_NAME}:" @openrosde-setup "${OPENROSDE_ROBOT_SETUP}" \; \
    set-option -t "=${OPENROSDE_TMUX_SESSION_NAME}:" @openrosde-layout "${OPENROSDE_TMUX_SESSION_LAYOUT}" \; \
    set-option -t "=${OPENROSDE_TMUX_SESSION_NAME}:" base-index 1
)"
if [ -z "${OPENROSDE_FIRST_WINDOW_ID}" ]; then
  echo "Error: 'tmux' did not open the session '${OPENROSDE_TMUX_SESSION_NAME}', such as when another run has just opened it, and 'bash ./RUN-TMUX-SESSION.bash ${OPENROSDE_DOCKER_PROJECT}' attaches to it then." >&2
  exit 1
fi

# Close the session again when this run is interrupted before all of its panes are there, since a later run would take it for a whole one.
function openrosde-close-partial-session () {
  tmux kill-session -t "=${OPENROSDE_TMUX_SESSION_NAME}" 2> /dev/null
  echo "Error: This run was interrupted, so the 'tmux' session '${OPENROSDE_TMUX_SESSION_NAME}' does not open." >&2
  exit 130
}
trap openrosde-close-partial-session HUP INT TERM

################################################################################

# Prepare the folder where the panes record the state and the log of their launch files, which the container reaches through its mount of the repository, and remove the states of an earlier session.
OPENROSDE_SESSION_DIR=".openrosde/sessions/${OPENROSDE_TMUX_SESSION_NAME}"
mkdir -p "${OPENROSDE_SESSION_DIR}/panes" "${OPENROSDE_SESSION_DIR}/logs"
rm -f "${OPENROSDE_SESSION_DIR}/panes"/*.json "${OPENROSDE_SESSION_DIR}/panes"/*.json.new

################################################################################

# Open the panes of the selected layout, window after window in that order: a window on the first pane of each window, then a split for every further pane, in the order of the pane files.
# The first pane that enters the container gets the name and the layout of the session in its environment, and 'NO_COLOR' when it is set here, which 'RUN-DOCKER-CONTAINER.bash' passes to the shell of the container, so that the shell prints the splash right before the prompt of the pane, after the output that it clears when it starts.
OPENROSDE_SPLASH_PANE_ENV=" OPENROSDE_TMUX_SESSION_NAME=${OPENROSDE_TMUX_SESSION_NAME} OPENROSDE_TMUX_SESSION_LAYOUT=${OPENROSDE_TMUX_SESSION_LAYOUT}"
if [ -n "${NO_COLOR}" ]; then
  OPENROSDE_SPLASH_PANE_ENV="${OPENROSDE_SPLASH_PANE_ENV} NO_COLOR=1"
fi
OPENROSDE_SPLASH_PANE_PENDING=true
OPENROSDE_STANDARD_WINDOW_LIST="$(printf "'%s', " ${OPENROSDE_TMUX_STANDARD_WINDOWS})"
OPENROSDE_STANDARD_WINDOW_LIST="${OPENROSDE_STANDARD_WINDOW_LIST%, }"
OPENROSDE_STANDARD_WINDOW_LIST="${OPENROSDE_STANDARD_WINDOW_LIST%, *}, and ${OPENROSDE_STANDARD_WINDOW_LIST##*, }"
while IFS=$'\t' read -r OPENROSDE_PANE_NAME OPENROSDE_PANE_NUMBER OPENROSDE_PANE_WINDOW OPENROSDE_PANE_LAUNCH OPENROSDE_TMUX_PANES_FILE; do
  # Report a window outside the standard windows with its first pane.
  if [[ " ${OPENROSDE_TMUX_STANDARD_WINDOWS} " != *" ${OPENROSDE_PANE_WINDOW} "* ]] && [ "${OPENROSDE_PANE_NAME}" = "${OPENROSDE_PANE_WINDOW}.1" ]; then
    echo "Warning: The window '${OPENROSDE_PANE_WINDOW}' of '${OPENROSDE_TMUX_PANES_FILE#"${OPENROSDE_ROOT_DIR}"/}' is none of the standard windows ${OPENROSDE_STANDARD_WINDOW_LIST}, so it opens after them." >&2
  fi

  # Derive the command of the pane: the shell of the host, a shell in the container, or a launch file in the container, which records its state.
  OPENROSDE_PANE_ENV=""
  case "${OPENROSDE_PANE_LAUNCH}" in
    host)
      OPENROSDE_PANE_COMMAND=""
      ;;
    shell)
      OPENROSDE_PANE_COMMAND="bash ./RUN-DOCKER-CONTAINER.bash ${OPENROSDE_DOCKER_PROJECT}"
      ;;
    *)
      OPENROSDE_PANE_COMMAND="bash ./RUN-DOCKER-CONTAINER.bash ${OPENROSDE_DOCKER_PROJECT} ${OPENROSDE_PANE_LAUNCH}"
      OPENROSDE_PANE_ENV=" OPENROSDE_PANE_STATE_FILE=${OPENROSDE_SESSION_DIR}/panes/${OPENROSDE_PANE_NAME}.json"
      ;;
  esac
  if [ "${OPENROSDE_SPLASH_PANE_PENDING}" = "true" ] && [ -n "${OPENROSDE_PANE_COMMAND}" ]; then
    OPENROSDE_PANE_ENV="${OPENROSDE_SPLASH_PANE_ENV}${OPENROSDE_PANE_ENV}"
    OPENROSDE_SPLASH_PANE_PENDING=false
  fi
  OPENROSDE_PANE_COMMAND="${OPENROSDE_PANE_ENV:+env${OPENROSDE_PANE_ENV} }${OPENROSDE_PANE_COMMAND}"

  # Open the pane in a new window, or in a split of its window.
  if [ "${OPENROSDE_PANE_NAME}" = "${OPENROSDE_PANE_WINDOW}.1" ]; then
    OPENROSDE_PANE_ID="$(tmux new-window -P -F '#{pane_id}' -t "=${OPENROSDE_TMUX_SESSION_NAME}:" -n "${OPENROSDE_PANE_WINDOW}" -c "${OPENROSDE_ROOT_DIR}" ${OPENROSDE_PANE_COMMAND:+"${OPENROSDE_PANE_COMMAND}"})"
  else
    OPENROSDE_PANE_ID="$(tmux split-window -P -F '#{pane_id}' -t "=${OPENROSDE_TMUX_SESSION_NAME}:${OPENROSDE_PANE_WINDOW}" -c "${OPENROSDE_ROOT_DIR}" ${OPENROSDE_PANE_COMMAND:+"${OPENROSDE_PANE_COMMAND}"})"
    tmux select-layout -t "=${OPENROSDE_TMUX_SESSION_NAME}:${OPENROSDE_PANE_WINDOW}" tiled > /dev/null
  fi

  # Name and number the pane and name its launch file, which the dashboard reads, and give its title bar the launch file without its package, which keeps the title short.
  case "${OPENROSDE_PANE_LAUNCH}" in
    host)
      OPENROSDE_PANE_TITLE="Shell of this machine"
      ;;
    shell)
      OPENROSDE_PANE_TITLE="Shell in the container"
      ;;
    *)
      OPENROSDE_PANE_TITLE="${OPENROSDE_PANE_LAUNCH#"${OPENROSDE_PANE_LAUNCH%%[: ]*}":}"
      ;;
  esac
  tmux set-option -p -t "${OPENROSDE_PANE_ID}" @openrosde-pane "${OPENROSDE_PANE_NAME}" > /dev/null
  tmux set-option -p -t "${OPENROSDE_PANE_ID}" @openrosde-number "${OPENROSDE_PANE_NUMBER}" > /dev/null
  tmux set-option -p -t "${OPENROSDE_PANE_ID}" @openrosde-launch "${OPENROSDE_PANE_LAUNCH}" > /dev/null
  tmux set-option -p -t "${OPENROSDE_PANE_ID}" @openrosde-title "${OPENROSDE_PANE_TITLE}" > /dev/null

  # Log the output of a pane with a launch file, and keep the pane open with its last lines once its command ends, such as when the container stops, so that the dashboard can open it again.
  if [ "${OPENROSDE_PANE_LAUNCH}" != "host" ] && [ "${OPENROSDE_PANE_LAUNCH}" != "shell" ]; then
    tmux set-option -p -t "${OPENROSDE_PANE_ID}" remain-on-exit on > /dev/null
    : > "${OPENROSDE_SESSION_DIR}/logs/${OPENROSDE_PANE_NAME}.log"
    tmux pipe-pane -t "${OPENROSDE_PANE_ID}" "cat >> '${OPENROSDE_ROOT_DIR}/${OPENROSDE_SESSION_DIR}/logs/${OPENROSDE_PANE_NAME}.log'"
  fi
done < <(openrosde-list-session-panes "${OPENROSDE_TMUX_SESSION_LAYOUT}")

# Close the first window, and number the others from 1 again, whatever number it held.
tmux kill-window -t "${OPENROSDE_FIRST_WINDOW_ID}"
tmux move-window -r -t "=${OPENROSDE_TMUX_SESSION_NAME}:"

################################################################################

# Turn the mouse on, so that a click selects a pane or a window and the wheel scrolls.
tmux set-option -t "=${OPENROSDE_TMUX_SESSION_NAME}:" mouse on > /dev/null

# Title the terminal 'OpenRoSDE (<session>)', which 'maximize-app-window.bash' matches to give the focus back after a GUI opens.
tmux set-option -t "=${OPENROSDE_TMUX_SESSION_NAME}:" set-titles on > /dev/null
tmux set-option -t "=${OPENROSDE_TMUX_SESSION_NAME}:" set-titles-string "OpenRoSDE (#{session_name})" > /dev/null

################################################################################

# Give the session its status bar, with the options of this session and of its windows alone, never a global option or a key binding, which would change the other sessions of the 'tmux' server.
# The left side names OpenRoSDE, the setup, which is the platform for its default setup, and the layout, the middle holds the tabs, named after the windows with a capital letter, as every label is, and the right side says when the layout is no simulation, so that it may drive a real robot, sums up the launch files, and points to 'openrosde-help'.
# The dashboard sets the options whose name starts with '@openrosde-', the summary of the session, the mark of each tab, and the state of each pane, and removes them when it ends, so that no old state stays on the screen.
# The bar takes the purple accent of OpenRoSDE, which 'tmux' maps to the colors of each terminal, unless 'NO_COLOR' is set or the terminal has fewer than 8 colors, where it stays plain, with the current tab in reverse video.
# The accent as a background always marks what is current or selected: the tab, the pane, the row of the dashboard, and what 'tmux' itself selects, such as a copied text or an entry of its menus and lists, which it draws in yellow otherwise.
# https://no-color.org/
OPENROSDE_STATUS_ROBOT_TEXT="${OPENROSDE_ROBOT_SETUP//#/##} / ${OPENROSDE_TMUX_SESSION_LAYOUT//#/##}"
OPENROSDE_REAL_ROBOT_TEXT=""
if ! openrosde-is-simulation-layout "${OPENROSDE_TMUX_SESSION_LAYOUT}"; then
  OPENROSDE_REAL_ROBOT_TEXT="REAL ROBOT"
fi
# A terminal of less than 120 columns leaves out the setup, which the dashboard names too, and the help, so that every tab stays visible.
OPENROSDE_STATUS_WIDE_START='#{?#{e|<:#{client_width},120},,'
OPENROSDE_STATUS_COLOR_COUNT="$(tput colors 2>/dev/null)"
if [ -z "${NO_COLOR}" ] && [[ "${OPENROSDE_STATUS_COLOR_COUNT}" =~ ^[0-9]+$ ]] && [ "${OPENROSDE_STATUS_COLOR_COUNT}" -ge 8 ]; then
  OPENROSDE_STATUS_BAR_STYLE="fg=colour250,bg=colour235"
  OPENROSDE_STATUS_LEFT_TEXT="#[fg=colour255,bg=colour61,bold] OpenRoSDE #[fg=colour105,bg=colour235,nobold]${OPENROSDE_STATUS_WIDE_START} ${OPENROSDE_STATUS_ROBOT_TEXT} }"
  OPENROSDE_STATUS_RIGHT_TEXT="${OPENROSDE_REAL_ROBOT_TEXT:+#[fg=colour172,bold] ${OPENROSDE_REAL_ROBOT_TEXT} #[nobold]}#{@openrosde-summary}${OPENROSDE_STATUS_WIDE_START}#[fg=colour245] Help: #[fg=colour105]openrosde-help }"
  OPENROSDE_STATUS_TAB_STYLE="fg=colour250,bg=colour235"
  OPENROSDE_STATUS_CURRENT_TAB_STYLE="fg=colour255,bg=colour61,bold"
  OPENROSDE_SELECTION_STYLE="fg=colour255,bg=colour61"
  OPENROSDE_MATCH_STYLE="fg=colour255,bg=colour238"
  # The title of a pane has a background as wide as its text, in the accent for the current pane and gray for the others, since a title without one reads like one more line of a log, and the line between the panes shows beside it.
  OPENROSDE_PANE_BORDER_STYLE="fg=colour244"
  OPENROSDE_PANE_CURRENT_BORDER_STYLE="fg=colour105"
  OPENROSDE_PANE_TITLE_FORMAT="#{?pane_active,#[fg=colour255#,bg=colour61],#[fg=colour255#,bg=colour238]} #[bold]#{@openrosde-number}#[nobold]  #{?pane_active,,#[#{@openrosde-state-style}]}#{@openrosde-state}  #{?pane_active,,#[fg=colour250]}#{@openrosde-title} "
else
  OPENROSDE_STATUS_BAR_STYLE="default"
  OPENROSDE_STATUS_LEFT_TEXT="#[bold] OpenRoSDE #[nobold]${OPENROSDE_STATUS_WIDE_START} ${OPENROSDE_STATUS_ROBOT_TEXT} }"
  OPENROSDE_STATUS_RIGHT_TEXT="${OPENROSDE_REAL_ROBOT_TEXT:+#[bold] ${OPENROSDE_REAL_ROBOT_TEXT} #[nobold]}#{@openrosde-summary}${OPENROSDE_STATUS_WIDE_START} Help: openrosde-help }"
  OPENROSDE_STATUS_TAB_STYLE="default"
  OPENROSDE_STATUS_CURRENT_TAB_STYLE="reverse"
  OPENROSDE_SELECTION_STYLE="reverse"
  OPENROSDE_MATCH_STYLE="underscore"
  OPENROSDE_PANE_BORDER_STYLE="default"
  OPENROSDE_PANE_CURRENT_BORDER_STYLE="bold"
  OPENROSDE_PANE_TITLE_FORMAT="#[reverse]#{?pane_active,>, }#{@openrosde-number}  #{@openrosde-state}  #{@openrosde-title} "
fi

# Set the options of the session: the bar at the bottom, its sides, and the tabs in the middle.
tmux set-option -t "=${OPENROSDE_TMUX_SESSION_NAME}:" status on > /dev/null
tmux set-option -t "=${OPENROSDE_TMUX_SESSION_NAME}:" status-position bottom > /dev/null
tmux set-option -t "=${OPENROSDE_TMUX_SESSION_NAME}:" status-justify centre > /dev/null
tmux set-option -t "=${OPENROSDE_TMUX_SESSION_NAME}:" status-style "${OPENROSDE_STATUS_BAR_STYLE}" > /dev/null
tmux set-option -t "=${OPENROSDE_TMUX_SESSION_NAME}:" status-left "${OPENROSDE_STATUS_LEFT_TEXT}" > /dev/null
tmux set-option -t "=${OPENROSDE_TMUX_SESSION_NAME}:" status-left-length 80 > /dev/null
tmux set-option -t "=${OPENROSDE_TMUX_SESSION_NAME}:" status-right "${OPENROSDE_STATUS_RIGHT_TEXT}" > /dev/null
tmux set-option -t "=${OPENROSDE_TMUX_SESSION_NAME}:" status-right-length 80 > /dev/null

# Give the messages and the questions of 'tmux', which cover the bar, the style of a selection.
tmux set-option -t "=${OPENROSDE_TMUX_SESSION_NAME}:" message-style "${OPENROSDE_SELECTION_STYLE}" > /dev/null

# Open the dashboard before the options of the windows, which give it a tab like the others.
openrosde-open-session-dashboard

# Set the options of every window of the session, which draw its tab: its number, its name, and the mark of the state of its launch files, with a 'Z' while a pane is zoomed.
for OPENROSDE_SESSION_WINDOW_ID in $(tmux list-windows -t "=${OPENROSDE_TMUX_SESSION_NAME}" -F '#{window_id}'); do
  OPENROSDE_SESSION_WINDOW_NAME="$(tmux display-message -p -t "${OPENROSDE_SESSION_WINDOW_ID}" '#{window_name}')"
  tmux set-option -w -t "${OPENROSDE_SESSION_WINDOW_ID}" @openrosde-tab "${OPENROSDE_SESSION_WINDOW_NAME^}" > /dev/null
  tmux set-option -w -t "${OPENROSDE_SESSION_WINDOW_ID}" window-status-format " #I #{@openrosde-tab}#{@openrosde-mark}#{?window_zoomed_flag, Z,} " > /dev/null
  tmux set-option -w -t "${OPENROSDE_SESSION_WINDOW_ID}" window-status-current-format " #I #{@openrosde-tab}#{@openrosde-mark}#{?window_zoomed_flag, Z,} " > /dev/null
  tmux set-option -w -t "${OPENROSDE_SESSION_WINDOW_ID}" window-status-style "${OPENROSDE_STATUS_TAB_STYLE}" > /dev/null
  tmux set-option -w -t "${OPENROSDE_SESSION_WINDOW_ID}" window-status-current-style "${OPENROSDE_STATUS_CURRENT_TAB_STYLE}" > /dev/null
  # Draw what a person selects in the accent: a text, an entry of a list, the current match of a search beside the others, and an entry of the menu of the right mouse button, whose style needs 'tmux' 3.4.
  tmux set-option -w -t "${OPENROSDE_SESSION_WINDOW_ID}" mode-style "${OPENROSDE_SELECTION_STYLE}" > /dev/null
  tmux set-option -q -w -t "${OPENROSDE_SESSION_WINDOW_ID}" copy-mode-current-match-style "${OPENROSDE_SELECTION_STYLE}" > /dev/null
  tmux set-option -q -w -t "${OPENROSDE_SESSION_WINDOW_ID}" copy-mode-match-style "${OPENROSDE_MATCH_STYLE}" > /dev/null
  tmux set-option -q -w -t "${OPENROSDE_SESSION_WINDOW_ID}" menu-selected-style "${OPENROSDE_SELECTION_STYLE}" > /dev/null
  # Title every pane with its number, its state, and its launch file, which a narrow pane cuts first, and number the panes from 1, so that 'tmux' names them the same, apart from the window of the dashboard.
  # The heavy lines between the panes need 'tmux' 3.2, and an older one keeps its thin lines.
  if [ "$(tmux display-message -p -t "${OPENROSDE_SESSION_WINDOW_ID}" '#{window_index}')" != "0" ]; then
    tmux set-option -w -t "${OPENROSDE_SESSION_WINDOW_ID}" pane-base-index 1 > /dev/null
    tmux set-option -w -t "${OPENROSDE_SESSION_WINDOW_ID}" pane-border-status top > /dev/null
    tmux set-option -w -t "${OPENROSDE_SESSION_WINDOW_ID}" pane-border-format "${OPENROSDE_PANE_TITLE_FORMAT}" > /dev/null
    tmux set-option -q -w -t "${OPENROSDE_SESSION_WINDOW_ID}" pane-border-lines heavy > /dev/null
    tmux set-option -w -t "${OPENROSDE_SESSION_WINDOW_ID}" pane-border-style "${OPENROSDE_PANE_BORDER_STYLE}" > /dev/null
    tmux set-option -w -t "${OPENROSDE_SESSION_WINDOW_ID}" pane-active-border-style "${OPENROSDE_PANE_CURRENT_BORDER_STYLE}" > /dev/null
  fi
done

################################################################################

# Show the first window, which is the dashboard, and attach to the session, which is whole now.
trap - HUP INT TERM
tmux select-window -t "=${OPENROSDE_TMUX_SESSION_NAME}:^"
openrosde-attach-tmux-session
