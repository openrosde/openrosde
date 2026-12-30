#!/bin/bash

# This test suite checks 'scripts/update-git-submodules.bash' and 'scripts/apply-submodule-patches.bash' with the real 'git', on a repository made for the test with a patched submodule: that the patches apply once, and that a file that differs, a patch that no longer fits, an update that Git refuses, and a file that a removed patch left behind are reported.
#
# Usage: bash ./tests/run.bash test-submodule-patches

################################################################################

source "${OPENROSDE_TEST_SOURCE_DIR}/tests/load-test-helpers.bash"
openrosde-test-create-copy
rm -f "${OPENROSDE_TEST_STUB_DIR}/git"
export GIT_AUTHOR_NAME=tester GIT_AUTHOR_EMAIL=tester@example.com GIT_COMMITTER_NAME=tester GIT_COMMITTER_EMAIL=tester@example.com
git config --global protocol.file.allow always
git config --global --add safe.directory '*'

# Create an extension whose submodule 'driver' gets two patches of the same file.
OPENROSDE_TEST_DRIVER_REPOSITORY="${OPENROSDE_TEST_WORK_DIR}/driver"
OPENROSDE_TEST_LAB_DIR="${OPENROSDE_TEST_ROOT_DIR}/extensions/my-lab"
OPENROSDE_TEST_DRIVER_DIR="${OPENROSDE_TEST_LAB_DIR}/ros1/lab_catkin_ws/src/driver"
git init -q "${OPENROSDE_TEST_DRIVER_REPOSITORY}"
printf '%s\n' "speed 1" "" "" "" "" "" "" "" "gain 1" > "${OPENROSDE_TEST_DRIVER_REPOSITORY}/driver.txt"
git -C "${OPENROSDE_TEST_DRIVER_REPOSITORY}" add . && git -C "${OPENROSDE_TEST_DRIVER_REPOSITORY}" commit -q -m "first"
git init -q "${OPENROSDE_TEST_LAB_DIR}"
git -C "${OPENROSDE_TEST_LAB_DIR}" submodule add -q "${OPENROSDE_TEST_DRIVER_REPOSITORY}" ros1/lab_catkin_ws/src/driver 2> /dev/null
mkdir -p "${OPENROSDE_TEST_LAB_DIR}/patches/ros1/lab_catkin_ws/src/driver"
sed -i 's/speed 1/speed 2/' "${OPENROSDE_TEST_DRIVER_DIR}/driver.txt"
git -C "${OPENROSDE_TEST_DRIVER_DIR}" diff > "${OPENROSDE_TEST_LAB_DIR}/patches/ros1/lab_catkin_ws/src/driver/0001-raise-driver-speed.patch"
git -C "${OPENROSDE_TEST_DRIVER_DIR}" checkout -q -- driver.txt
sed -i 's/gain 1/gain 2/' "${OPENROSDE_TEST_DRIVER_DIR}/driver.txt"
git -C "${OPENROSDE_TEST_DRIVER_DIR}" diff > "${OPENROSDE_TEST_LAB_DIR}/patches/ros1/lab_catkin_ws/src/driver/0002-raise-driver-gain.patch"
git -C "${OPENROSDE_TEST_DRIVER_DIR}" checkout -q -- driver.txt
git -C "${OPENROSDE_TEST_LAB_DIR}" add . && git -C "${OPENROSDE_TEST_LAB_DIR}" commit -q -m "first"

# Print the values of the patched file on one line.
function openrosde-test-print-driver () {
  grep . "${OPENROSDE_TEST_DRIVER_DIR}/driver.txt" | paste -s -d ' ' -
}

################################################################################

# Check the patches on the pinned version, once with a relative path, as the workflow of an extension gives it, and again.
openrosde-test-run bash ./scripts/apply-submodule-patches.bash "${OPENROSDE_TEST_LAB_DIR#"${OPENROSDE_TEST_ROOT_DIR}/"}" --strict
openrosde-test-check "applies every patch of a submodule" "0 speed 2 gain 2" "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-driver)"
openrosde-test-run bash ./scripts/apply-submodule-patches.bash "${OPENROSDE_TEST_LAB_DIR}" --strict
openrosde-test-check "changes nothing the second time" "0 speed 2 gain 2" "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-driver)"
openrosde-test-check "hides the patched file from 'git status'" "" "$(git -C "${OPENROSDE_TEST_DRIVER_DIR}" status --porcelain)"

# Check a file that a person changed, which only the CI refuses.
sed -i 's/gain 2/gain 3/' "${OPENROSDE_TEST_DRIVER_DIR}/driver.txt"
openrosde-test-run bash ./scripts/apply-submodule-patches.bash "${OPENROSDE_TEST_LAB_DIR}"
openrosde-test-check "warns about a file that differs, and leaves it as it is" \
  "$(printf '%s\n' "0 speed 2 gain 3" "Warning: These files of 'ros1/lab_catkin_ws/src/driver' differ from the pinned version with its patches:" "  - driver.txt")" \
  "$(echo "${OPENROSDE_TEST_EXIT_CODE} $(openrosde-test-print-driver)"; echo "${OPENROSDE_TEST_OUTPUT}" | grep -A 1 '^Warning')"
openrosde-test-run bash ./scripts/apply-submodule-patches.bash "${OPENROSDE_TEST_LAB_DIR}" --strict
openrosde-test-check "fails on it with '--strict'" "1" "${OPENROSDE_TEST_EXIT_CODE}"
sed -i 's/gain 3/gain 2/' "${OPENROSDE_TEST_DRIVER_DIR}/driver.txt"

################################################################################

# Check a new pin whose version changes the patched file, which Git refuses to overwrite.
printf '%s\n' "speed 5" "" "" "" "" "" "" "" "gain 1" > "${OPENROSDE_TEST_DRIVER_REPOSITORY}/driver.txt"
git -C "${OPENROSDE_TEST_DRIVER_REPOSITORY}" commit -q -a -m "second"
git -C "${OPENROSDE_TEST_DRIVER_DIR}" fetch -q
git -C "${OPENROSDE_TEST_LAB_DIR}" update-index --cacheinfo "160000,$(git -C "${OPENROSDE_TEST_DRIVER_REPOSITORY}" rev-parse HEAD),ros1/lab_catkin_ws/src/driver"
git -C "${OPENROSDE_TEST_LAB_DIR}" commit -q -m "second"
git init -q "${OPENROSDE_TEST_ROOT_DIR}"
openrosde-test-run bash ./scripts/update-git-submodules.bash
openrosde-test-check "fails when Git does not update a patched submodule, and names its repository" \
  "1 Error: The Git submodules of '${OPENROSDE_TEST_LAB_DIR}' did not update, so they may hold an older version than the repository expects." \
  "${OPENROSDE_TEST_EXIT_CODE} $(echo "${OPENROSDE_TEST_OUTPUT}" | grep '^Error: The Git submodules')"

# Check the same pin once the patched file is cleared, as the message says, where the first patch does not fit any more.
git -C "${OPENROSDE_TEST_DRIVER_DIR}" update-index --no-skip-worktree driver.txt
git -C "${OPENROSDE_TEST_DRIVER_DIR}" checkout -q -- driver.txt
openrosde-test-run bash ./scripts/update-git-submodules.bash
openrosde-test-check "fails on a patch that does not fit the pinned version any more, and names it" \
  "1 Error: The patch '0001-raise-driver-speed.patch' does not fit the version of 'ros1/lab_catkin_ws/src/driver' that is checked out." \
  "${OPENROSDE_TEST_EXIT_CODE} $(echo "${OPENROSDE_TEST_OUTPUT}" | grep '^Error: The patch')"

################################################################################

# Check a repository that drops its patches, whose files Git would hide with their old content for ever.
rm "${OPENROSDE_TEST_LAB_DIR}/patches/ros1/lab_catkin_ws/src/driver/"*.patch
git -C "${OPENROSDE_TEST_DRIVER_DIR}" update-index --no-skip-worktree driver.txt
openrosde-test-run bash ./scripts/update-git-submodules.bash
openrosde-test-check "warns about no file while Git shows every file of a submodule" "0 0" "${OPENROSDE_TEST_EXIT_CODE} $(echo "${OPENROSDE_TEST_OUTPUT}" | grep -c '^Warning')"
git -C "${OPENROSDE_TEST_DRIVER_DIR}" update-index --skip-worktree driver.txt
openrosde-test-run bash ./scripts/update-git-submodules.bash
openrosde-test-check "warns about a file that Git hides and that no patch covers any more" \
  "$(printf '%s\n' "0" "Warning: Git hides these files of '${OPENROSDE_TEST_LAB_DIR}/ros1/lab_catkin_ws/src/driver', which no patch covers any more, so they may keep the content of an earlier version:" "  - driver.txt")" \
  "$(echo "${OPENROSDE_TEST_EXIT_CODE}"; echo "${OPENROSDE_TEST_OUTPUT}" | grep -A 1 '^Warning')"

################################################################################

openrosde-test-remove-copy
openrosde-test-finish-suite
