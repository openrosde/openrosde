#!/bin/bash

# This script defines the functions that read the panes of a 'tmux' session from the pane files 'tmux/<name>.panes' of the setup or else the platform, of the active extensions, and of the core.
# It is sourced by 'RUN-TMUX-SESSION.bash', which opens the panes, and by 'openrosde', which lists them, so that both read the same.
#
# Usage: source ./scripts/load-session-panes.bash
#
# The script reads 'OPENROSDE_TMUX_PANES_FILES' and 'OPENROSDE_TMUX_STANDARD_WINDOWS' of 'scripts/load-extension-paths.bash', and defines:
# - 'openrosde-list-session-layouts': prints the layouts that the pane files name, one per line, in alphabetical order.
# - 'openrosde-list-session-panes <layout>': prints the panes of a layout, one per line, as '<pane><tab><window><tab><launch><tab><pane-file>'.
#   '<pane>' is the window with the number of the pane in it, such as 'robot.1', and '<launch>' is a launch file with its arguments, or 'shell', or 'host'.
#   The panes of the standard windows come first, in the standard order of the windows, then those of the other windows, in the order the pane files declare them.

################################################################################

# Print the layouts that the pane files name, apart from '*', which stands for every layout.
function openrosde-list-session-layouts () {
  awk '
    /^[[:space:]]*(#|$)/ { next }
    { count = split($1, names, ","); for (i = 1; i <= count; i++) { if (names[i] != "*") { print names[i] } } }' "${OPENROSDE_TMUX_PANES_FILES[@]}" | sort -u
}

# Print the panes of a layout, window after window.
function openrosde-list-session-panes () {
  awk -v layout="$1" -v standard_windows="${OPENROSDE_TMUX_STANDARD_WINDOWS}" '
    # Skip blank lines, comments, and the panes of other layouts.
    /^[[:space:]]*(#|$)/ { next }
    $1 != "*" && index("," $1 ",", "," layout ",") == 0 { next }
    {
      launch = $0
      sub(/^[[:space:]]*[^[:space:]]+[[:space:]]+[^[:space:]]+[[:space:]]*/, "", launch)
      sub(/[[:space:]]+$/, "", launch)
      if (!($2 in pane_count)) { window_order[++window_count] = $2 }
      pane_count[$2]++
      panes[$2] = panes[$2] $2 "." pane_count[$2] "\t" $2 "\t" launch "\t" FILENAME "\n"
    }
    END {
      standard_count = split(standard_windows, names, " ")
      for (i = 1; i <= standard_count; i++) { if (names[i] in panes) { printf "%s", panes[names[i]]; is_printed[names[i]] = 1 } }
      for (i = 1; i <= window_count; i++) { if (!(window_order[i] in is_printed)) { printf "%s", panes[window_order[i]] } }
    }' "${OPENROSDE_TMUX_PANES_FILES[@]}"
}
