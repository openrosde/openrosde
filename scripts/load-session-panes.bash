#!/bin/bash

# This script defines the functions that read the panes of a 'tmux' session from the pane files 'tmux/<name>.panes' of the setup or else the platform, of the active extensions, and of the core.
# It is sourced by 'RUN-TMUX-SESSION.bash', which opens the panes, and by 'openrosde', which lists them, so that both read the same.
#
# Usage: source ./scripts/load-session-panes.bash
#
# The script reads 'OPENROSDE_TMUX_PANES_FILES' and 'OPENROSDE_TMUX_STANDARD_WINDOWS' of 'scripts/load-extension-paths.bash', and defines:
# - 'OPENROSDE_SIMULATOR_NAMES': names the simulators, of which one ends the name of every layout that runs in simulation.
# - 'openrosde-is-simulation-layout <layout>': succeeds when the name of a layout says that it runs in simulation, where any other layout may drive a real robot.
# - 'openrosde-list-session-layouts': prints the layouts that the pane files name, one per line, in alphabetical order, or 'default' when they name none.
# - 'openrosde-print-default-layout': prints the layout that a session opens when none is named.
# - 'openrosde-list-session-panes <layout>': prints the panes of a layout, one per line, as '<pane><tab><number><tab><window><tab><launch><tab><pane-file>'.
#   '<pane>' is the window with the number of the pane in it, such as 'robot.1', which names its files, '<number>' is what a person reads, the number of its tab and that of the pane, such as '1.1', and '<launch>' is a launch file with its arguments, or 'shell', or 'host'.
#   The panes of the standard windows come first, in the standard order of the windows, then those of the other windows, in the order the pane files declare them.

################################################################################

# Name the simulators, in the order in which a session prefers their default layout: Gazebo, MuJoCo, and a stand-in that answers in place of the robot, for a robot without a simulation.
# A layout counts as a simulation by its name alone, so name a layout after a simulator only when none of its launch files can reach a real robot.
# 'cli/openrosde_cli/state.py' holds the same names, since the command 'openrosde' starts a simulation without a person.
OPENROSDE_SIMULATOR_NAMES="gazebo mujoco simulation"

# Tell whether a layout runs in simulation, by the name of a simulator at the end of its name.
function openrosde-is-simulation-layout () {
  local OPENROSDE_SIMULATOR_NAME
  for OPENROSDE_SIMULATOR_NAME in ${OPENROSDE_SIMULATOR_NAMES}; do
    if [[ "$1" == *-"${OPENROSDE_SIMULATOR_NAME}" ]]; then
      return 0
    fi
  done
  return 1
}

# Print the layouts that the pane files name, apart from '*', which stands for every layout.
# Pane files that name none have the one layout 'default', which counts as no simulation, since nothing says that their launch files leave a real robot alone.
function openrosde-list-session-layouts () {
  awk '
    /^[[:space:]]*(#|$)/ { next }
    { count = split($1, names, ","); for (i = 1; i <= count; i++) { if (names[i] != "*") { print names[i]; is_named = 1 } } }
    END { if (!is_named) { print "default" } }' "${OPENROSDE_TMUX_PANES_FILES[@]}" | sort -u
}

# Print the first layout 'default-<simulator>' that the pane files name, the layout 'default' of pane files that name no layout, or else 'default-gazebo'.
function openrosde-print-default-layout () {
  local OPENROSDE_KNOWN_LAYOUTS OPENROSDE_SIMULATOR_NAME
  OPENROSDE_KNOWN_LAYOUTS="$(openrosde-list-session-layouts)"
  for OPENROSDE_SIMULATOR_NAME in ${OPENROSDE_SIMULATOR_NAMES}; do
    if echo "${OPENROSDE_KNOWN_LAYOUTS}" | grep -qxF -- "default-${OPENROSDE_SIMULATOR_NAME}"; then
      echo "default-${OPENROSDE_SIMULATOR_NAME}"
      return 0
    fi
  done
  if [ "${OPENROSDE_KNOWN_LAYOUTS}" = "default" ]; then
    echo "default"
  else
    echo "default-gazebo"
  fi
}

# Print the panes of a layout, window after window.
function openrosde-list-session-panes () {
  awk -v layout="$1" -v standard_windows="${OPENROSDE_TMUX_STANDARD_WINDOWS}" '
    # Print the panes of a window, which takes the next number.
    function print_window(window, i) {
      window_number++
      for (i = 1; i <= pane_count[window]; i++) { printf "%s.%d\t%d.%d\t%s\t%s\n", window, i, window_number, i, window, panes[window, i] }
    }
    # Skip blank lines, comments, and the panes of other layouts.
    /^[[:space:]]*(#|$)/ { next }
    $1 != "*" && index("," $1 ",", "," layout ",") == 0 { next }
    {
      launch = $0
      sub(/^[[:space:]]*[^[:space:]]+[[:space:]]+[^[:space:]]+[[:space:]]*/, "", launch)
      sub(/[[:space:]]+$/, "", launch)
      if (!($2 in pane_count)) { window_order[++window_count] = $2 }
      panes[$2, ++pane_count[$2]] = launch "\t" FILENAME
    }
    END {
      standard_count = split(standard_windows, names, " ")
      for (i = 1; i <= standard_count; i++) { if (names[i] in pane_count) { print_window(names[i]); is_printed[names[i]] = 1 } }
      for (i = 1; i <= window_count; i++) { if (!(window_order[i] in is_printed)) { print_window(window_order[i]) } }
    }' "${OPENROSDE_TMUX_PANES_FILES[@]}"
}
