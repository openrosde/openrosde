#!/bin/bash

# This script lists the robot setups that OpenRoSDE finds by name, in the core, in every extension cloned into 'extensions/', and in every part of an extension in 'extensions/<extension>/parts/', one per line, in alphabetical order.
# A setup named '<setup>' is found when its environment template 'env/<setup>.env' declares 'OPENROSDE_ROBOT_SETUP=<setup>' alone on its line.
# The template of every platform is its default setup, named after the platform, so a template that declares 'OPENROSDE_ROBOT_PLATFORM=<setup>' is listed too.
# The user overlay template 'env/user.env' declares neither, so it is never listed.
# A setup that several templates declare is listed once, with a warning that names the template OpenRoSDE uses, the first one in the order of the core, then of every extension followed by its parts.
# A template whose 'OPENROSDE_ROBOT_SETUP=' or 'OPENROSDE_ROBOT_PLATFORM=' line is quoted, indented, or carries a trailing comment is reported with an error, since OpenRoSDE reads those lines as they are, and the script then ends with a failure status.
#
# Usage: bash ./scripts/list-robot-setups.bash

################################################################################

# List the setups with the script that reads every environment template.
exec bash "$(dirname "${BASH_SOURCE[0]}")/list-declared-names.bash" setup
