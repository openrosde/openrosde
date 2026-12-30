#!/usr/bin/env python3

"""Check that a FlexBE state follows its goal, cancels it, and gives it up when the action server died.

It serves the action '/openrosde_ci/count' in a process of its own, whose goals only wait, and sends goals through 'ActionGoal' of 'openrosde_flexbe_states', as the states of the platforms do.
Nothing moves.

Usage: python3 ./ci/check-flexbe-goals.py
"""

import os
import subprocess
import sys
import threading
import time

import rclpy
from example_interfaces.action import Fibonacci
from flexbe_core.proxy import initialize_proxies
from openrosde_flexbe_states.action_goal import ActionGoal
from rclpy.action import ActionServer, CancelResponse
from rclpy.callback_groups import ReentrantCallbackGroup
from rclpy.executors import MultiThreadedExecutor

ACTION = "/openrosde_ci/count"

# Seconds that a step may take beyond the time that it needs.
MARGIN = 5.0

# Seconds after which ROS notices that a process died without a word.
LEASE_TIME = 20.0


def serve():
    """Serve the action, whose goals last as many seconds as they ask for."""
    rclpy.init()
    node = rclpy.create_node("openrosde_ci_flexbe_goals_server")

    def wait_for_end(goal):
        end = time.monotonic() + goal.request.order
        while time.monotonic() < end:
            if goal.is_cancel_requested:
                goal.canceled()
                return Fibonacci.Result()
            time.sleep(0.02)
        goal.succeed()
        return Fibonacci.Result()

    ActionServer(node, Fibonacci, ACTION, wait_for_end, cancel_callback=lambda _: CancelResponse.ACCEPT, callback_group=ReentrantCallbackGroup())
    executor = MultiThreadedExecutor(num_threads=4)
    executor.add_node(node)
    executor.spin()


def start_server(client_node):
    """Start the server, and wait until its action is there."""
    server = subprocess.Popen([sys.executable, __file__, "--serve"])
    end = time.monotonic() + 30
    while time.monotonic() < end and not client_node.count_publishers(ACTION + "/_action/status"):
        time.sleep(0.05)
    return server


def follow(goal, seconds, limit):
    """Send a goal of some seconds as a state does, and return how long it ran, or nothing when it did not end in time."""
    goal.start()
    start = time.monotonic()
    while not goal.is_ready():
        time.sleep(0.05)
    goal.send(Fibonacci.Goal(order=seconds))
    while goal.is_running():
        if time.monotonic() - start > limit:
            return None
        time.sleep(0.05)
    return time.monotonic() - start


def main():
    rclpy.init()
    node = rclpy.create_node("openrosde_ci_flexbe_goals")
    executor = MultiThreadedExecutor(num_threads=4)
    executor.add_node(node)
    threading.Thread(target=executor.spin, daemon=True).start()
    initialize_proxies(node)
    failures = 0

    def report(is_right, text):
        nonlocal failures
        print("  %s  %s" % ("ok  " if is_right else "FAIL", text), flush=True)
        failures += not is_right

    server = start_server(node)
    try:
        # Two states of a behavior share the client of their action, so check with two goals.
        first, second = ActionGoal(ACTION, Fibonacci), ActionGoal(ACTION, Fibonacci)
        seconds = follow(first, 1, 1 + MARGIN)
        report(seconds is not None and first.has_succeeded(), "follows a goal until the server reaches it")

        follow(first, 60, 1)
        first.cancel()
        seconds = follow(second, 1, 1 + 2 * MARGIN)
        report(seconds is not None and seconds < 1 + MARGIN and second.has_succeeded(), "cancels a goal, and sends the next one once it has ended")

        # A server that ends in order ends its goals too, so only one that dies leaves a goal behind.
        threading.Timer(1, server.kill).start()
        seconds = follow(first, 60, 1 + LEASE_TIME + ActionGoal.LOST_SERVER_TIMEOUT + MARGIN)
        report(seconds is not None and not first.has_succeeded(), "gives up a goal whose server died (%s)" % ("never" if seconds is None else "%.1f s after" % (seconds - 1)))
        first.cancel()

        server.wait()
        server = start_server(node)
        seconds = follow(second, 1, 1 + 2 * MARGIN)
        report(seconds is not None and second.has_succeeded(), "reaches the next goal once the server is back")
    finally:
        server.kill()
    print("The check of the goals of FlexBE passed." if not failures else "The check of the goals of FlexBE failed %d times." % failures, flush=True)
    # The threads of the executor still run, and nothing is left to save.
    os._exit(1 if failures else 0)


if __name__ == "__main__":
    serve() if sys.argv[1:] == ["--serve"] else main()
