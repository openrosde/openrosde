#!/bin/bash

# This script lists the robot platforms that OpenRoSDE finds by name, in the core, in every extension cloned into 'extensions/', and in every part of an extension in 'extensions/<extension>/parts/', one per line, in alphabetical order.
# A platform named '<platform>' is found when its environment template 'env/<platform>.env' declares 'OPENROSDE_ROBOT_PLATFORM=<platform>' alone on its line.
# The user overlay template 'env/user.env' declares no platform, so it is never listed.
# A platform that several templates declare is listed once, with a warning that names the template OpenRoSDE uses, the first one in the order of the core, then of every extension followed by its parts.
# A template whose 'OPENROSDE_ROBOT_PLATFORM=' line is quoted, indented, or carries a trailing comment is reported with an error, since OpenRoSDE reads that line as it is, and the script then ends with a failure status.
#
# Usage: bash ./scripts/list-robot-platforms.bash

################################################################################

# List the platforms with the script that reads every environment template.
exec bash "$(dirname "${BASH_SOURCE[0]}")/list-declared-names.bash" platform
