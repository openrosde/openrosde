#!/usr/bin/env python3
"""Check that the goal watchdog cancels the goals of a client that goes silent, and no other goal.

It serves the action '/openrosde_ci/count' itself, whose goals only wait until they are canceled, and plays the client that publishes the heartbeat, first as a node, then through 'rosbridge', with its goal, a slow service, and its heartbeat on one connection.

Usage: python3 ./ci/check-goal-watchdog.py, after 'goal_watchdog_default.launch.xml' started for that action and 'rosbridge_server_default.launch.xml' beside it, as 'ci/check-goal-watchdog.bash' does.
"""
import asyncio
import json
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
from std_srvs.srv import Trigger
from tornado import websocket

ACTION = "/openrosde_ci/count"
HEARTBEAT = "/goal_watchdog/heartbeat"
SLOW_SERVICE = "/openrosde_ci/wait"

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
        self.running_goals = 0
        self.slow_service = self.create_service(Trigger, SLOW_SERVICE, self.wait_for_nothing, callback_group=group)

    def wait_for_cancel(self, goal):
        self.running_goals += 1
        while not (goal.is_cancel_requested or self.is_ending):
            time.sleep(0.02)
        if goal.is_cancel_requested:
            goal.canceled()
        else:
            goal.abort()
        self.running_goals -= 1
        return Fibonacci.Result()

    def wait_for_nothing(self, _, response):
        """Answer after the timeout of the watchdog, as a slow service does."""
        time.sleep(TIMEOUT + MARGIN)
        response.success = True
        return response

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

        asyncio.run(self.run_through_rosbridge())

    async def connect(self):
        """Connect to 'rosbridge', which may still start."""
        for _ in range(60):
            try:
                return await websocket.websocket_connect("ws://localhost:9090")
            except OSError:
                await asyncio.sleep(0.5)
        raise RuntimeError("'rosbridge' does not answer on port 9090.")

    async def run_through_rosbridge(self):
        """Drive as an application does, whose goal and slow service must not hold back its heartbeat."""
        connection = await self.connect()

        async def send(op, **fields):
            await connection.write_message(json.dumps({"op": op, **fields}))

        async def wait_for_goals(count, seconds):
            start = time.monotonic()
            while self.running_goals != count and time.monotonic() - start < seconds:
                await asyncio.sleep(0.01)
            return time.monotonic() - start if self.running_goals == count else None

        await send("advertise", topic=HEARTBEAT, type="std_msgs/msg/Bool")
        await asyncio.sleep(1)
        await send("send_action_goal", id="goal", action=ACTION, action_type="example_interfaces/action/Fibonacci", args={"order": 1})
        await send("publish", topic=HEARTBEAT, msg={"data": True})  # The watchdog watches this client from now on, so a heartbeat that the service holds back shows.
        await send("call_service", id="service", service=SLOW_SERVICE, type="std_srvs/srv/Trigger")
        is_started = await wait_for_goals(1, 5) is not None
        for _ in range(round((TIMEOUT + 2 * MARGIN) * 10)):
            await send("publish", topic=HEARTBEAT, msg={"data": True})
            await asyncio.sleep(0.1)
        self.report(is_started and self.running_goals == 1, "leaves the goal of a client of 'rosbridge' running while its heartbeat comes on the same connection, beside a slow service")
        connection.close()
        seconds = await wait_for_goals(0, TIMEOUT + MARGIN)
        self.report(is_started and seconds is not None, f"cancels the goal once that client loses its connection ({'never' if seconds is None else f'{seconds:.1f} s'} after)")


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
