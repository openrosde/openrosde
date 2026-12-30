#!/usr/bin/env python3

"""Check that every FlexBE behavior of the workspaces under a folder loads on ROS 2, without starting any.

For each manifest that a package with the export 'flexbe_behaviors' installs, it imports the behavior, creates it with the default value of its parameters, and builds its state machine, as FlexBE does before it starts one.
It then checks that every transition leads to a state or to an outcome, and that a state of the machine, or its first userdata, gives every input that a state reads.

Usage: check-flexbe-behaviors.py <workspaces-dir>

<workspaces-dir>: Folder that holds the workspaces to check, such as '/root/OpenRoSDE', so that the behaviors of ROS itself stay out.
"""

import importlib
import pathlib
import sys
import traceback
import xml.etree.ElementTree as ElementTree

import rclpy
from ament_index_python.packages import get_packages_with_prefixes
from flexbe_core import OperatableStateMachine


def list_manifests(workspaces_dir):
    """Yield the manifest of every behavior that a package under the folder installs."""
    for package, prefix in sorted(get_packages_with_prefixes().items()):
        prefix_dir = pathlib.Path(prefix)
        if not prefix_dir.is_relative_to(workspaces_dir):
            continue
        package_file = prefix_dir / "share" / package / "package.xml"
        if ElementTree.parse(package_file).find("export/flexbe_behaviors") is None:
            continue
        manifests = sorted((prefix_dir / "lib" / package / "manifest").rglob("*.xml"))
        if not manifests:
            raise LookupError("The package '%s' exports behaviors but installs no manifest into 'lib/%s/manifest/'." % (package, package))
        yield from manifests


def check_state_machine(state_machine, path):
    """Check the transitions and the inputs of a state machine and of every one inside it, and return how many states they hold."""
    state_machine.assert_consistent_transitions()
    states = [state_machine[label] for label in state_machine]
    remappings = {state.name: state_machine._remappings[state.name] for state in states}
    given_keys = set(state_machine.input_keys)
    for state in states:
        given_keys |= {remappings[state.name].get(key, key) for key in state.output_keys}
    count = 0
    for state in states:
        read_keys = {remappings[state.name].get(key, key) for key in state.input_keys}
        missing_keys = sorted(key for key in read_keys if key not in given_keys and key not in state_machine.userdata)
        if missing_keys:
            raise LookupError("The state '%s/%s' reads '%s', which nothing gives." % (path, state.name, "', '".join(missing_keys)))
        count += check_state_machine(state, path + "/" + state.name) if isinstance(state, OperatableStateMachine) else 1
    return count


def main():
    workspaces_dir = pathlib.Path(sys.argv[1]).resolve()
    rclpy.init()
    node = rclpy.create_node("openrosde_ci_flexbe_behaviors")
    failures = []
    count = 0
    for manifest in list_manifests(workspaces_dir):
        behavior_tag = ElementTree.parse(manifest).getroot()
        executable = behavior_tag.find("executable")
        count += 1
        try:
            behavior = getattr(importlib.import_module(executable.get("package_path")), executable.get("class"))(node)
            if behavior.name != behavior_tag.get("name"):
                raise LookupError("The manifest names it '%s'." % behavior_tag.get("name"))
            state_count = check_state_machine(behavior.create(), "")
            print("The behavior '%s' loads, with %d states." % (behavior.name, state_count))
        except Exception:  # pylint: disable=broad-except
            traceback.print_exc()
            failures.append(behavior_tag.get("name"))
    node.destroy_node()
    rclpy.shutdown()
    if failures:
        print("Error: These FlexBE behaviors do not load: '%s'." % "', '".join(failures))
        return 1
    if count == 0:
        print("Error: No FlexBE behavior was found in '%s'." % workspaces_dir)
        return 1
    print("Checked %d FlexBE behaviors." % count)
    return 0


if __name__ == "__main__":
    sys.exit(main())
