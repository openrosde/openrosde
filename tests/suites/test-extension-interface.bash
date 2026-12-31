#!/bin/bash

# This suite checks the interface that the core gives to an extension, the table of 'docs/extensions.md', so that a renamed argument, command, launch file, or script fails here rather than in an extension.
# It checks that the file of the second column exists and holds every name of the first column, and starts nothing.
#
# Usage: bash ./tests/run.bash test-extension-interface

################################################################################

# Load the helpers, with no scratch copy, since the suite only reads files of the repository, those of the workspaces included.
source "${OPENROSDE_TEST_SOURCE_DIR}/tests/load-test-helpers.bash"

# Read the rows of the table, as '<names>|<file>', with the names separated by spaces.
OPENROSDE_TEST_INTERFACE_ROWS="$(sed -n '/^## 🤝 Interface of the Core$/,/^## [^🤝]/p' "${OPENROSDE_TEST_SOURCE_DIR}/docs/extensions.md" \
  | sed -n -E 's/^\| (`[^|]*`) \| `([^`|]*)` \| .*$/\1|\2/p' | tr -d '`,')"
openrosde-test-check "finds the table of the interface in the guide" \
  "a table" \
  "$([ "$(echo "${OPENROSDE_TEST_INTERFACE_ROWS}" | grep -c '|')" -gt 10 ] && echo "a table")"

################################################################################

# Check each row: the file exists and holds every name as a word of its own.
while IFS='|' read -r OPENROSDE_TEST_INTERFACE_NAMES OPENROSDE_TEST_INTERFACE_FILE; do
  OPENROSDE_TEST_MISSING_NAMES=""
  for OPENROSDE_TEST_INTERFACE_NAME in ${OPENROSDE_TEST_INTERFACE_NAMES}; do
    if ! grep -qE "(^|[^A-Za-z0-9_-])${OPENROSDE_TEST_INTERFACE_NAME//./\\.}([^A-Za-z0-9_-]|$)" "${OPENROSDE_TEST_SOURCE_DIR}/${OPENROSDE_TEST_INTERFACE_FILE}" 2>/dev/null; then
      OPENROSDE_TEST_MISSING_NAMES="${OPENROSDE_TEST_MISSING_NAMES} ${OPENROSDE_TEST_INTERFACE_NAME}"
    fi
  done
  openrosde-test-check "finds '${OPENROSDE_TEST_INTERFACE_NAMES}' in '${OPENROSDE_TEST_INTERFACE_FILE}'" "" "${OPENROSDE_TEST_MISSING_NAMES}"
done <<< "${OPENROSDE_TEST_INTERFACE_ROWS}"

################################################################################

# Print the result.
openrosde-test-finish-suite
