#!/usr/bin/env python3

"""Check that a FlexBE state follows its goal, cancels it, and gives it up when its action server is gone.

It serves two actions of its own, whose goals only wait, each in a process that it can stop, and sends goals through 'ActionGoal' of 'openrosde_flexbe_states', as the states of the platforms do.
Nothing moves.

Usage: python3 ./ci/check-flexbe-goals.py
"""

import os
import signal
import subprocess
import sys
import threading
import time

import rclpy
from example_interfaces.action import Fibonacci
from flexbe_core.core.ros_state import RosState
from openrosde_flexbe_states.action_goal import ActionGoal
from rclpy.action import ActionServer, CancelResponse
from rclpy.callback_groups import ReentrantCallbackGroup
from rclpy.executors import MultiThreadedExecutor

# Action whose server dies, and action whose server falls silent, as one on a robot whose network is gone.
ACTION = "/openrosde_ci/count"
SILENT_ACTION = "/openrosde_ci/count_silently"

# Seconds of a goal that only a cancel ends, and of one whose first cancel the server refuses.
ENDLESS = 90
STUBBORN = 91

# Seconds that a step may take beyond the time that it needs.
MARGIN = 5.0

# Seconds after which ROS notices that a process died without a word.
LEASE_TIME = 20.0


def serve(action):
    """Serve an action, whose goals last as many seconds as they ask for."""
    rclpy.init()
    node = rclpy.create_node("openrosde_ci_flexbe_goals_server")
    refused_goals = set()

    def wait_for_end(goal):
        end = time.monotonic() + goal.request.order
        while time.monotonic() < end:
            if goal.is_cancel_requested:
                goal.canceled()
                return Fibonacci.Result()
            time.sleep(0.02)
        goal.succeed()
        return Fibonacci.Result()

    def answer_cancel(goal):
        if goal.request.order == STUBBORN and bytes(goal.goal_id.uuid) not in refused_goals:
            refused_goals.add(bytes(goal.goal_id.uuid))
            return CancelResponse.REJECT
        return CancelResponse.ACCEPT

    ActionServer(node, Fibonacci, action, wait_for_end, cancel_callback=answer_cancel, callback_group=ReentrantCallbackGroup())
    executor = MultiThreadedExecutor(num_threads=6)
    executor.add_node(node)
    executor.spin()


def wait_until(condition, limit):
    """Wait until a condition holds, and return the seconds that it took, or nothing when it did not hold in time."""
    start = time.monotonic()
    while not condition():
        if time.monotonic() - start > limit:
            return None
        time.sleep(0.05)
    return time.monotonic() - start


def start_server(client_node, action):
    """Start the server of an action, and wait until it is there."""
    servers = client_node.count_publishers(action + "/_action/status")
    server = subprocess.Popen([sys.executable, __file__, "--serve", action])
    wait_until(lambda: client_node.count_publishers(action + "/_action/status") > servers, 30)
    return server


def send(goal, seconds):
    """Send a goal of some seconds, as a state does, and return how long it had to wait for the one before."""
    goal.start()
    waited = wait_until(goal.is_ready, 60)
    goal.send(Fibonacci.Goal(order=seconds))
    return waited


def main():
    rclpy.init()
    node = rclpy.create_node("openrosde_ci_flexbe_goals")
    executor = MultiThreadedExecutor(num_threads=4)
    executor.add_node(node)
    threading.Thread(target=executor.spin, daemon=True).start()
    RosState.initialize_ros(node)
    failures = 0

    def report(is_right, text, seconds=None):
        nonlocal failures
        print("  %s  %s%s" % ("ok  " if is_right else "FAIL", text, "" if seconds is None else " (%.1f s)" % seconds), flush=True)
        failures += not is_right

    def ends(goal, limit):
        return wait_until(lambda: not goal.is_running(), limit)

    servers = [start_server(node, ACTION), start_server(node, SILENT_ACTION)]
    try:
        first, second, silent = ActionGoal(ACTION, Fibonacci), ActionGoal(ACTION, Fibonacci), ActionGoal(SILENT_ACTION, Fibonacci)

        # Two states that run in parallel each follow their own goal.
        send(first, 3)
        send(second, 1)
        seconds = ends(second, 1 + MARGIN)
        report(seconds is not None and second.has_succeeded() and first.is_running(), "follows the goals of two states in parallel, and ends the shorter one first", seconds)
        ends(first, 3 + MARGIN)
        report(first.has_succeeded(), "follows a goal until the server reaches it")

        send(first, ENDLESS)
        wait_until(lambda: first.get_status_string() == "ACCEPTED", MARGIN)
        first.cancel()
        seconds = send(second, 1)
        report(first.get_status_string() == "CANCELED" and seconds < ActionGoal.PREVIOUS_GOAL_TIMEOUT, "sends the next goal once the canceled one has ended", seconds)
        ends(second, 1 + MARGIN)

        send(first, ENDLESS)
        first.cancel()
        seconds = send(second, 1)
        report(first.get_status_string() == "CANCELED" and seconds < ActionGoal.PREVIOUS_GOAL_TIMEOUT, "cancels a goal that the server had not accepted yet", seconds)
        ends(second, 1 + MARGIN)

        # A state that waits for the action since long before the cancel still waits for the end of the canceled goal.
        send(first, STUBBORN)
        wait_until(lambda: first.get_status_string() == "ACCEPTED", MARGIN)
        second.start()
        second._start_time -= 2 * ActionGoal.PREVIOUS_GOAL_TIMEOUT  # pylint: disable=protected-access
        first.cancel()
        seconds = wait_until(second.is_ready, MARGIN)
        report(first.get_status_string() == "CANCELED", "waits for the end of a canceled goal however long the state has waited already", seconds)

        send(first, STUBBORN)
        wait_until(lambda: first.get_status_string() == "ACCEPTED", MARGIN)
        first.cancel()
        seconds = send(second, 1)
        report(first.get_status_string() == "CANCELED" and seconds > ActionGoal.CANCEL_PERIOD / 2, "cancels a goal again when the server refused it", seconds)
        ends(second, 1 + MARGIN)

        # A server that ends in order ends its goals too, so only one that dies or falls silent leaves a goal behind.
        # The new server is there long before ROS notices that the old one died.
        send(first, ENDLESS)
        send(silent, ENDLESS)
        wait_until(lambda: first.get_status_string() == silent.get_status_string() == "ACCEPTED", MARGIN)
        servers[0].kill()
        servers[1].send_signal(signal.SIGSTOP)
        servers[0].wait()
        servers.append(start_server(node, ACTION))
        limit = LEASE_TIME + ActionGoal.LOST_SERVER_TIMEOUT + MARGIN
        seconds = wait_until(lambda: not first.is_running() and not silent.is_running(), limit)
        report(first.get_status_string() == "LOST", "gives up a goal whose server died, although a new one is there", seconds)
        report(silent.get_status_string() == "LOST", "gives up a goal whose server fell silent", seconds)
        first.cancel()
        silent.cancel()
        waited = send(second, 1)
        ends(second, 1 + MARGIN)
        report(second.has_succeeded(), "reaches the next goal of the new server", waited)

        servers[1].send_signal(signal.SIGCONT)
        # Its answer to the cancel tells that the goal ends, while the result itself can be lost before both sides have found each other again.
        silent_goal = silent._goal  # pylint: disable=protected-access
        seconds = wait_until(lambda: not silent_goal.needs_cancel(), 4 * MARGIN)
        report(seconds is not None, "cancels the goal given up once its server is back", seconds)
    finally:
        for server in servers:
            server.kill()
    print("The check of the goals of FlexBE passed." if not failures else "The check of the goals of FlexBE failed %d times." % failures, flush=True)
    # The threads of the executor still run, and nothing is left to save.
    os._exit(1 if failures else 0)


if __name__ == "__main__":
    serve(sys.argv[2]) if sys.argv[1:2] == ["--serve"] else main()
