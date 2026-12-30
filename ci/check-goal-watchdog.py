#!/usr/bin/env python3
"""Check that the goal watchdog cancels the goals of a client that goes silent, and no other goal.

It serves the action '/openrosde_ci/count' itself, whose goals only wait until they are canceled, and plays the client of 'rosbridge' that publishes the heartbeat.

Usage: python3 ./ci/check-goal-watchdog.py, after 'goal_watchdog_default.launch.xml' started for that action, as 'ci/check-goal-watchdog.bash' does.
"""
import sys
import threading
import time

import rclpy
from action_msgs.msg import GoalStatus
from example_interfaces.action import Fibonacci
from rclpy.action import ActionClient, ActionServer, CancelResponse
from rclpy.callback_groups import ReentrantCallbackGroup
from rclpy.executors import MultiThreadedExecutor
from rclpy.node import Node
from std_msgs.msg import Bool

ACTION = "/openrosde_ci/count"
HEARTBEAT = "/goal_watchdog/heartbeat"

# Seconds without a heartbeat after which the watchdog cancels, as 'ci/check-goal-watchdog.bash' sets it, and seconds that it may take beyond them.
TIMEOUT = 1.0
MARGIN = 1.0


class Check(Node):
    def __init__(self):
        super().__init__("openrosde_ci_goal_watchdog_check")
        group = ReentrantCallbackGroup()
        self.failures = 0
        self.is_ending = False
        self.server = ActionServer(self, Fibonacci, ACTION, self.wait_for_cancel, cancel_callback=lambda _: CancelResponse.ACCEPT, callback_group=group)
        self.client = ActionClient(self, Fibonacci, ACTION, callback_group=group)
        self.heartbeat = self.create_publisher(Bool, HEARTBEAT, 10)

    def wait_for_cancel(self, goal):
        while not (goal.is_cancel_requested or self.is_ending):
            time.sleep(0.02)
        if goal.is_cancel_requested:
            goal.canceled()
        else:
            goal.abort()
        return Fibonacci.Result()

    def report(self, is_right, text):
        print(f"  {'ok  ' if is_right else 'FAIL'}  {text}", flush=True)
        self.failures += not is_right

    def start_goal(self):
        """Send a goal, and return the future of its result."""
        accepted = self.client.send_goal_async(Fibonacci.Goal())
        self.wait(accepted, 5)
        self.goal_handle = accepted.result()
        return self.goal_handle.get_result_async()

    @staticmethod
    def wait(future, seconds):
        """Wait for a future, and return the seconds it took, or nothing when it did not end in time."""
        start = time.monotonic()
        while time.monotonic() - start < seconds:
            if future.done():
                return time.monotonic() - start
            time.sleep(0.01)
        return None

    def beat(self, seconds):
        """Publish the heartbeat of a client whose robot moves, ten times per second."""
        for _ in range(round(seconds * 10)):
            self.heartbeat.publish(Bool(data=True))
            time.sleep(0.1)

    def run(self):
        self.client.wait_for_server(10)
        start = time.monotonic()
        while self.heartbeat.get_subscription_count() == 0 and time.monotonic() - start < 30:
            time.sleep(0.1)
        self.report(self.heartbeat.get_subscription_count() == 1, f"listens on '{HEARTBEAT}'")

        result = self.start_goal()
        self.report(self.wait(result, TIMEOUT + 2 * MARGIN) is None, "leaves alone the goal of a client that never publishes the heartbeat")
        self.beat(TIMEOUT + 2 * MARGIN)
        self.report(not result.done(), "leaves the goal running while the heartbeat comes")
        seconds = self.wait(result, TIMEOUT + MARGIN)
        is_canceled = seconds is not None and result.result().status == GoalStatus.STATUS_CANCELED
        self.report(is_canceled and seconds > TIMEOUT / 2, f"cancels the goal once the heartbeat stops ({'never' if seconds is None else f'{seconds:.1f} s'} after the last one)")

        result = self.start_goal()
        self.beat(TIMEOUT)
        self.heartbeat.publish(Bool(data=False))
        self.report(self.wait(result, TIMEOUT + 2 * MARGIN) is None, "leaves a goal alone after a client that said it was done")

        self.beat(TIMEOUT)
        seconds = self.wait(result, TIMEOUT + MARGIN)
        self.report(seconds is not None, "cancels again for a client that comes back and goes silent again")
        if seconds is None:
            self.wait(self.goal_handle.cancel_goal_async(), 5)


def main():
    rclpy.init()
    check = Check()
    executor = MultiThreadedExecutor(num_threads=4)
    executor.add_node(check)
    threading.Thread(target=executor.spin, daemon=True).start()
    try:
        check.run()
    finally:
        check.is_ending = True
    print("The check of the goal watchdog passed." if not check.failures else f"The check of the goal watchdog failed {check.failures} times.")
    rclpy.try_shutdown()
    return 1 if check.failures else 0


if __name__ == "__main__":
    sys.exit(main())
