#!/usr/bin/env python3

"""Resolve a launch file of ROS 2 with its arguments, as a start of it would, without starting anything.

The option '--show-args' of ROS 2 reads the arguments of a launch file alone: it hides an include that fails to load, and it never looks at the values that a pane passes.
This script visits every action of the launch file in order instead, with its conditions, its groups, and its includes, and checks:
- that every included launch file exists and loads,
- that every argument without a default has a value, and that every value is one of the choices of its argument,
- that every program exists that a node or a process would run,
- and that the launch file declares every argument given, since ROS 2 ignores an unknown one, such as a misspelled one, without a word.
It runs no node, no process, and no timer, and it visits what an event handler or a timer would start later as if its time had come.

Usage: resolve-launch-file.py <package> <launch-file> [<arg:=value> ...]
"""

import os
import shutil
import sys

from launch import LaunchContext
from launch.actions import DeclareLaunchArgument
from launch.actions import EmitEvent
from launch.actions import ExecuteLocal
from launch.actions import IncludeLaunchDescription
from launch.actions import OpaqueCoroutine
from launch.actions import RegisterEventHandler
from launch.actions import TimerAction
from launch.actions import UnregisterEventHandler
from launch.launch_description_sources import AnyLaunchDescriptionSource
from launch.utilities import perform_substitutions
from launch_ros.actions import LifecycleTransition
from launch_ros.actions import LoadComposableNodes
from ros2launch.api import get_share_file_path_from_package
from ros2launch.api.api import parse_launch_arguments

# Actions that act on a running system, so none of them is executed.
SKIPPED_ACTIONS = (EmitEvent, LifecycleTransition, LoadComposableNodes, OpaqueCoroutine, UnregisterEventHandler)

# Actions that start others later, whose own actions are visited at once.
DELAYED_ACTIONS = (RegisterEventHandler, TimerAction)


class LaunchFileResolver:
    def __init__(self, arguments):
        self.context = LaunchContext(argv=arguments, noninteractive=True)
        self.declared_names = set()
        self.program_count = 0

    def check_program(self, action):
        """Resolve the program of a node or of a process, which raises an exception for a missing package or executable."""
        program = perform_substitutions(self.context, action.cmd[0]).split(" ")[0]
        if not (os.path.isfile(program) if os.sep in program else shutil.which(program)):
            raise RuntimeError(f"the program '{program}' does not exist")
        self.program_count += 1

    def visit(self, entity):
        condition = getattr(entity, "condition", None)
        if condition is not None and not condition.evaluate(self.context):
            return
        if isinstance(entity, SKIPPED_ACTIONS):
            return
        if isinstance(entity, ExecuteLocal):
            self.check_program(entity)
            return
        if isinstance(entity, DELAYED_ACTIONS):
            for _, sub_entities in entity.describe_conditional_sub_entities():
                self.visit_all(sub_entities)
            return
        if isinstance(entity, DeclareLaunchArgument):
            self.declared_names.add(entity.name)
        self.visit_all(entity.visit(self.context))

    def visit_all(self, entities):
        for entity in entities or ():
            self.visit(entity)


def main():
    if len(sys.argv) < 3:
        print("Usage: resolve-launch-file.py <package> <launch-file> [<arg:=value> ...]")
        return 2
    package, file_name, arguments = sys.argv[1], sys.argv[2], sys.argv[3:]
    try:
        given_arguments = parse_launch_arguments(arguments)
        source = AnyLaunchDescriptionSource(get_share_file_path_from_package(package_name=package, file_name=file_name))
        resolver = LaunchFileResolver(arguments)
        resolver.visit(IncludeLaunchDescription(source, launch_arguments=given_arguments))
        # Take the arguments behind a condition that does not hold here too.
        declared_names = resolver.declared_names | {argument.name for argument in source.get_launch_description(resolver.context).get_launch_arguments()}
        unknown_names = [name for name, _ in given_arguments if name not in declared_names]
        if unknown_names:
            raise RuntimeError("it declares no argument '" + "', '".join(unknown_names) + "', so ROS 2 would ignore the value")
    except Exception as error:  # Any failure of a launch file, of an include, or of a substitution, whatever its type.
        print(f"Error: '{package} {file_name}' does not resolve: {type(error).__name__}: {error}")
        return 1
    print(f"{resolver.program_count} program" + ("" if resolver.program_count == 1 else "s"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
