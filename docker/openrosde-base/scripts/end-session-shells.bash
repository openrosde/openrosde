#!/bin/bash

# This script ends the shells of a 'tmux' session that closes, which would stay in the container, since the end of 'docker exec' on the host does not end the shell that it opened there.
# It only ends a shell whose environment names the session in 'OPENROSDE_PANE_SESSION', as 'RUN-DOCKER-CONTAINER.bash' passes it, and that runs no other program, so that whatever a person started there goes on.
# It is run in the container by 'openrosde close', once every launch file has stopped.
#
# Usage: bash end-session-shells.bash <session>

################################################################################

if [ -z "$1" ]; then
  echo "Usage: bash end-session-shells.bash <session>"
  exit 1
fi

# Leave every shell alone on a kernel that does not name the children of a process.
if [ ! -r "/proc/$$/task/$$/children" ]; then
  exit 0
fi

# Tell whether the process given as argument is a shell at its prompt, by its command line, rather than Bash with a script of a person, which has no child either while it waits.
function openrosde-is-prompt-shell () {
  local OPENROSDE_SHELL_ARGS=()
  mapfile -d '' -t OPENROSDE_SHELL_ARGS 2>/dev/null < "/proc/$1/cmdline"
  case "${OPENROSDE_SHELL_ARGS[*]:1}" in
    "" | "-i" | "-l" | "--login") return 0 ;;
    "-i -c source "*"/docker/openrosde-base/scripts/run-ros-launch-repeatedly.bash"*) return 0 ;;
  esac
  return 1
}

# Print the process ID of every shell of the session given as argument that has no child, where the container may share the processes of the host.
function openrosde-print-idle-shells () {
  local OPENROSDE_PROCESS_DIR OPENROSDE_PROCESS_CHILDREN
  for OPENROSDE_PROCESS_DIR in /proc/[0-9]*; do
    if [ "$(cat "${OPENROSDE_PROCESS_DIR}/comm" 2>/dev/null)" != "bash" ] || ! grep -qzxF -- "OPENROSDE_PANE_SESSION=$1" "${OPENROSDE_PROCESS_DIR}/environ" 2>/dev/null || ! openrosde-is-prompt-shell "${OPENROSDE_PROCESS_DIR#/proc/}"; then
      continue
    fi
    OPENROSDE_PROCESS_CHILDREN="$(cat "${OPENROSDE_PROCESS_DIR}"/task/*/children 2>/dev/null)"
    if [ -z "${OPENROSDE_PROCESS_CHILDREN// }" ] && [ "${OPENROSDE_PROCESS_DIR#/proc/}" != "$$" ] && [ "${OPENROSDE_PROCESS_DIR#/proc/}" != "${BASHPID}" ]; then
      echo "${OPENROSDE_PROCESS_DIR#/proc/}"
    fi
  done
}

# End the shells as a closed terminal does, a child shell before the shell that opened it.
for OPENROSDE_ATTEMPT in 1 2 3 4 5; do
  OPENROSDE_IDLE_SHELLS="$(openrosde-print-idle-shells "$1")"
  if [ -z "${OPENROSDE_IDLE_SHELLS}" ]; then
    break
  fi
  kill -HUP ${OPENROSDE_IDLE_SHELLS} 2>/dev/null
  sleep 0.2
done
